from __future__ import annotations

import argparse
import json
import struct
from collections import deque
from pathlib import Path

import cv2
import numpy as np
from PIL import Image, ImageDraw, ImageEnhance, ImageFilter

ROOT = Path(__file__).resolve().parents[1]
MAP_DIR = ROOT / "original" / "mapdata"
ATLAS_DIR = ROOT / "original" / "mappic"
SPRITE_DIR = ROOT / "original" / "sprite"
OUT = ROOT / "godot"
ASSET_MAP_DIR = OUT / "assets" / "maps"
TILESET_DIR = ASSET_MAP_DIR / "tilesets"
FULLROOM_DIR = ASSET_MAP_DIR / "fullroom"
ASSET_WALK_DIR = OUT / "assets" / "characters" / "walk"
PREVIEW_DIR = ROOT / "analysis" / "godot-map-previews"
ROUTE_PLAN_PATH = ROOT / "analysis" / "route-plan.json"
ROOM_MAP_MANIFEST_PATH = OUT / "data" / "room_map_manifest.json"

TILE_SCALE = 4
TILE_SIZE = 16 * TILE_SCALE

def load_route_plan() -> dict:
    if not ROUTE_PLAN_PATH.exists():
        raise FileNotFoundError(
            f"Missing {ROUTE_PLAN_PATH}; run `python scripts/build_original_route.py` first"
        )
    return json.loads(ROUTE_PLAN_PATH.read_text(encoding="utf-8"))


def manifest_room_entries(payload: dict) -> dict:
    if isinstance(payload.get("rooms"), dict):
        return payload["rooms"]
    if isinstance(payload.get("room_map"), dict):
        return payload["room_map"]
    return {
        str(room_id): value
        for room_id, value in payload.items()
        if isinstance(value, dict)
    }


def manifest_source(value) -> tuple[int, int] | None:
    if isinstance(value, (list, tuple)) and len(value) >= 2:
        return int(value[0]), int(value[1])
    if not isinstance(value, dict):
        return None
    map_id = value.get("source_map", value.get("map_id"))
    atlas_id = value.get("atlas_id")
    if map_id is None or atlas_id is None:
        return None
    return int(map_id), int(atlas_id)


def load_room_sources(plan: dict) -> dict[str, tuple[int, int]]:
    sources = {
        str(room_id): (int(room["source_map"]), int(room["atlas_id"]))
        for room_id, room in plan["rooms"].items()
    }
    if ROOM_MAP_MANIFEST_PATH.exists():
        manifest = json.loads(ROOM_MAP_MANIFEST_PATH.read_text(encoding="utf-8"))
        for room_id, value in manifest_room_entries(manifest).items():
            source = manifest_source(value)
            if source is not None:
                sources[str(room_id)] = source
    return sources


ROUTE_PLAN = load_route_plan()
ROUTE_ROOMS: dict[str, dict] = ROUTE_PLAN["rooms"]
ROOM_MAPS = load_room_sources(ROUTE_PLAN)

WALK_SPRITES = {
    "kong": 1,
    "helen": 2,
    "william": 3,
    "simpe": 4,
    "barbara": 5,
    "asura": 6,
}

DIRECTION_TARGET = {
    "north": (0, -1),
    "up": (0, -1),
    "south": (0, 1),
    "down": (0, 1),
    "west": (-1, 0),
    "left": (-1, 0),
    "east": (1, 0),
    "right": (1, 0),
}


def read_map(map_id: int):
    data = (MAP_DIR / f"{map_id}.map").read_bytes()
    width, height = struct.unpack(">ii", data[:8])
    floor = data[8]
    lower = data[9 : 9 + width * height]
    solid = data[9 + width * height : 9 + width * height * 2]
    return width, height, floor, lower, solid


def brighten(image: Image.Image) -> Image.Image:
    alpha = image.getchannel("A") if image.mode == "RGBA" else None
    image = image.convert("RGB")
    image = ImageEnhance.Brightness(image).enhance(1.04)
    image = ImageEnhance.Contrast(image).enhance(1.01)
    image = ImageEnhance.Color(image).enhance(1.04)
    warm = Image.new("RGB", image.size, (255, 248, 232))
    graded = Image.blend(image, warm, 0.012)
    pixels = np.asarray(graded).astype(np.float32)
    luminance = pixels.mean(axis=2)
    shadow_weight = np.clip((54.0 - luminance) / 54.0, 0.0, 1.0)[:, :, None]
    shadow_weight *= 0.7
    navy = np.array([52.0, 64.0, 92.0], dtype=np.float32)
    pixels = pixels * (1.0 - shadow_weight) + navy * shadow_weight
    graded = Image.fromarray(
        np.clip(pixels, 0, 255).astype(np.uint8),
        mode="RGB",
    )
    if alpha is None:
        return graded
    return Image.merge("RGBA", (*graded.split(), alpha))


def defringe_tile_borders(atlas: Image.Image, inset: int = 2) -> Image.Image:
    """Remove the dark cell outlines the image model baked into some tiles."""
    cleaned = atlas.copy()
    cols = atlas.width // TILE_SIZE
    rows = atlas.height // TILE_SIZE
    for tile_id in range(cols * rows):
        sx = (tile_id % cols) * TILE_SIZE
        sy = (tile_id // cols) * TILE_SIZE
        tile = atlas.crop((sx, sy, sx + TILE_SIZE, sy + TILE_SIZE)).convert("RGBA")
        pixels = np.asarray(tile).astype(np.float32)
        alpha = pixels[:, :, 3]
        luminance = pixels[:, :, :3].mean(axis=2)
        border_mask = np.zeros((TILE_SIZE, TILE_SIZE), dtype=bool)
        border_mask[:2, :] = True
        border_mask[-2:, :] = True
        border_mask[:, :2] = True
        border_mask[:, -2:] = True
        center_mask = np.zeros((TILE_SIZE, TILE_SIZE), dtype=bool)
        center_mask[8:-8, 8:-8] = True
        if not np.any(alpha > 8):
            continue
        opaque_border = border_mask & (alpha > 200)
        opaque_center = center_mask & (alpha > 200)
        if np.count_nonzero(opaque_border) < 40 or np.count_nonzero(opaque_center) < 100:
            continue
        border_dark_ratio = float(
            np.count_nonzero((luminance < 34.0) & opaque_border)
        ) / float(np.count_nonzero(opaque_border))
        border_luminance = float(np.mean(luminance[opaque_border]))
        center_luminance = float(np.mean(luminance[opaque_center]))
        if border_dark_ratio < 0.72 or center_luminance < border_luminance + 24.0:
            continue
        inner = tile.crop(
            (inset, inset, TILE_SIZE - inset, TILE_SIZE - inset)
        ).resize((TILE_SIZE, TILE_SIZE), Image.Resampling.LANCZOS)
        cleaned.paste(inner, (sx, sy))
    return cleaned


def heal_repeated_tile_seams(
    image: Image.Image,
    lower: bytes,
    width: int,
    height: int,
    band: int = 7,
) -> Image.Image:
    """Soften the visible cut where the same AI-redrawn tile repeats."""
    arr = np.asarray(image).astype(np.float32)
    if band <= 0:
        return image

    for y in range(height):
        for x in range(1, width):
            if lower[y * width + x] != lower[y * width + x - 1]:
                continue
            boundary = x * TILE_SIZE
            if boundary - band - 1 < 0 or boundary + band + 1 >= image.width:
                continue
            left_profile = arr[:, boundary - band - 1]
            right_profile = arr[:, boundary + band]
            for offset in range(-band, band):
                target_x = boundary + offset
                weight = float(offset + band + 0.5) / float(band * 2.0)
                blended = (
                    left_profile[:, :3] * (1.0 - weight)
                    + right_profile[:, :3] * weight
                )
                original = arr[:, target_x, :3]
                arr[:, target_x, :3] = original * 0.34 + blended * 0.66
                if target_x >= boundary - band + 2 and target_x < boundary + band - 2:
                    arr[:, target_x, 3] = np.maximum(
                        arr[:, target_x, 3],
                        left_profile[:, 3] * (1.0 - weight)
                        + right_profile[:, 3] * weight,
                    )

    for y in range(1, height):
        for x in range(width):
            if lower[y * width + x] != lower[(y - 1) * width + x]:
                continue
            boundary = y * TILE_SIZE
            if boundary - band - 1 < 0 or boundary + band + 1 >= image.height:
                continue
            top_profile = arr[boundary - band - 1, :]
            bottom_profile = arr[boundary + band, :]
            for offset in range(-band, band):
                target_y = boundary + offset
                weight = float(offset + band + 0.5) / float(band * 2.0)
                blended = (
                    top_profile[:, :3] * (1.0 - weight)
                    + bottom_profile[:, :3] * weight
                )
                original = arr[target_y, :, :3]
                arr[target_y, :, :3] = original * 0.34 + blended * 0.66
                if target_y >= boundary - band + 2 and target_y < boundary + band - 2:
                    arr[target_y, :, 3] = np.maximum(
                        arr[target_y, :, 3],
                        top_profile[:, 3] * (1.0 - weight)
                        + bottom_profile[:, 3] * weight,
                    )

    return Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), mode="RGBA")


def finish_map(image: Image.Image) -> Image.Image:
    alpha = image.getchannel("A")
    graded = image.convert("RGB")
    graded = ImageEnhance.Brightness(graded).enhance(1.018)
    graded = ImageEnhance.Contrast(graded).enhance(1.025)
    graded = ImageEnhance.Color(graded).enhance(1.045)
    graded = graded.filter(
        ImageFilter.UnsharpMask(radius=1.25, percent=52, threshold=3)
    )
    return Image.merge("RGBA", (*graded.split(), alpha))


def source_void_tiles(atlas_id: int) -> set[int]:
    source = Image.open(ATLAS_DIR / f"{atlas_id}.png").convert("RGBA")
    void_tiles: set[int] = set()
    for row in range(source.height // 16):
        for column in range(8):
            tile = source.crop(
                (column * 16, row * 16, column * 16 + 16, row * 16 + 16)
            )
            pixels = np.asarray(tile).astype(np.float32)
            opaque = pixels[:, :, 3] > 8
            if not np.any(opaque):
                continue
            if float(np.mean(opaque)) > 0.98 and float(np.mean(pixels[:, :, :3][opaque])) < 4.0:
                void_tiles.add(row * 8 + column)
    return void_tiles


def ambient_background(
    size: tuple[int, int],
    atlas: Image.Image,
    void_tiles: set[int],
) -> Image.Image:
    width, height = size
    pixels = np.asarray(atlas).astype(np.float32)
    cols = atlas.width // TILE_SIZE
    samples = []
    for tile_id in range(cols * (atlas.height // TILE_SIZE)):
        if tile_id in void_tiles:
            continue
        y = (tile_id // cols) * TILE_SIZE
        x = (tile_id % cols) * TILE_SIZE
        cell = pixels[y : y + TILE_SIZE, x : x + TILE_SIZE]
        opaque = cell[:, :, 3] > 8
        if np.any(opaque):
            samples.append(cell[:, :, :3][opaque])
    palette = np.concatenate(samples, axis=0)
    base = np.median(palette, axis=0)
    base = base * 0.74 + np.array([255.0, 247.0, 230.0]) * 0.26
    base *= max(1.0, 148.0 / max(float(base.mean()), 1.0))

    y = np.linspace(0.0, 1.0, height, dtype=np.float32)[:, None, None]
    x = np.linspace(0.0, 1.0, width, dtype=np.float32)[None, :, None]
    gradient = 0.95 + 0.08 * (1.0 - y) + 0.025 * np.sin(x * np.pi)
    distance = np.sqrt((x - 0.5) ** 2 * 1.4 + (y - 0.5) ** 2)
    glow = np.exp(-(distance**2) / 0.12) * 9.0

    rng = np.random.default_rng(atlas.width * 17 + atlas.height)
    small_h = max(4, height // 160 + 2)
    small_w = max(4, width // 160 + 2)
    noise = rng.normal(0.0, 1.0, (small_h, small_w)).astype(np.float32)
    noise = cv2.resize(noise, (width, height), interpolation=cv2.INTER_CUBIC)
    noise = np.clip(noise, -2.2, 2.2)[:, :, None] * 4.2
    atmosphere = base[None, None, :] * gradient + glow + noise
    atmosphere = np.clip(atmosphere, 0, 255).astype(np.uint8)
    return Image.fromarray(atmosphere, mode="RGB").convert("RGBA")


def render_map(map_id: int, atlas_id: int) -> tuple[Image.Image, list[list[bool]], list[list[int]]]:
    width, height, _, lower, collision = read_map(map_id)
    atlas_path = TILESET_DIR / f"atlas-{atlas_id}.png"
    if not atlas_path.exists():
        raise FileNotFoundError(
            f"Missing corrected atlas {atlas_path}; run "
            "`python scripts/art-godot/generate-map-atlases.py --skip-generate` first"
        )
    atlas = Image.open(atlas_path).convert("RGBA")
    if atlas.width % TILE_SIZE or atlas.height % TILE_SIZE:
        raise ValueError(f"{atlas_path} is not aligned to {TILE_SIZE}px tiles")
    cols = atlas.width // TILE_SIZE
    void_tiles = source_void_tiles(atlas_id)
    image = ambient_background((width * TILE_SIZE, height * TILE_SIZE), atlas, void_tiles)
    for y in range(height):
        for x in range(width):
            tile = lower[y * width + x]
            if tile in void_tiles:
                continue
            sx = (tile % cols) * TILE_SIZE
            sy = (tile // cols) * TILE_SIZE
            tile_image = atlas.crop(
                (sx, sy, sx + TILE_SIZE, sy + TILE_SIZE)
            )
            if not tile_image.getchannel("A").getbbox():
                continue
            image.alpha_composite(tile_image, (x * TILE_SIZE, y * TILE_SIZE))
    image = finish_map(image)
    blocked = [
        [
            collision[y * width + x] != 0 or lower[y * width + x] == 0
            for x in range(width)
        ]
        for y in range(height)
    ]
    return (
        image,
        blocked,
        [list(lower[y * width : (y + 1) * width]) for y in range(height)],
    )


def passable_cells(blocked: list[list[bool]]) -> list[tuple[int, int]]:
    return [
        (x, y)
        for y, row in enumerate(blocked)
        for x, is_blocked in enumerate(row)
        if not is_blocked
    ]


def largest_component(blocked: list[list[bool]]) -> set[tuple[int, int]]:
    height = len(blocked)
    width = len(blocked[0])
    seen: set[tuple[int, int]] = set()
    best: set[tuple[int, int]] = set()
    for cell in passable_cells(blocked):
        if cell in seen:
            continue
        component: set[tuple[int, int]] = set()
        queue = deque([cell])
        seen.add(cell)
        while queue:
            x, y = queue.popleft()
            component.add((x, y))
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                nx, ny = x + dx, y + dy
                if (
                    0 <= nx < width
                    and 0 <= ny < height
                    and (nx, ny) not in seen
                    and not blocked[ny][nx]
                ):
                    seen.add((nx, ny))
                    queue.append((nx, ny))
        if len(component) > len(best):
            best = component
    return best


def centered_cell(component: set[tuple[int, int]], blocked: list[list[bool]]):
    width = len(blocked[0])
    height = len(blocked)
    cx = (width - 1) / 2
    cy = (height - 1) / 2
    return min(component, key=lambda c: (abs(c[0] - cx) + abs(c[1] - cy), c[1], c[0]))


def pick_exit_cell(
    component: set[tuple[int, int]],
    blocked: list[list[bool]],
    direction: str,
    used: set[tuple[int, int]],
):
    width = len(blocked[0])
    height = len(blocked)
    cx = (width - 1) / 2
    cy = (height - 1) / 2
    dx, dy = DIRECTION_TARGET.get(direction, (0, 0))

    def edge_distance(cell):
        x, y = cell
        if dy < 0:
            return y
        if dy > 0:
            return height - 1 - y
        if dx < 0:
            return x
        if dx > 0:
            return width - 1 - x
        return 0

    def score(cell):
        x, y = cell
        along = abs(y - cy) if dx else abs(x - cx)
        reuse_penalty = 1000 if cell in used else 0
        return (reuse_penalty, edge_distance(cell) * 4 + along, cell[1], cell[0])

    return min(component, key=score)


def pick_marker_cell(
    component: set[tuple[int, int]],
    blocked: list[list[bool]],
    used: set[tuple[int, int]],
    offset_x: float = 0.0,
    offset_y: float = 0.0,
):
    width = len(blocked[0])
    height = len(blocked)
    tx = (width - 1) / 2 + offset_x * width
    ty = (height - 1) / 2 + offset_y * height

    def score(cell):
        x, y = cell
        distance = abs(x - tx) + abs(y - ty)
        near_exit = min(
            (abs(x - ex) + abs(y - ey) for ex, ey in used),
            default=0,
        )
        penalty = 0 if near_exit >= 3 else (3 - near_exit) * 40
        return (distance + penalty, y, x)

    return min(component, key=score)


def inner_spawn(cell: tuple[int, int], component: set[tuple[int, int]], blocked):
    x, y = cell
    width = len(blocked[0])
    height = len(blocked)
    cx = (width - 1) / 2
    cy = (height - 1) / 2
    options = []
    for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
        candidate = (x + dx, y + dy)
        if candidate in component:
            options.append(candidate)
    if not options:
        return cell
    return min(options, key=lambda c: (abs(c[0] - cx) + abs(c[1] - cy), c[1], c[0]))


def build_room(room: dict, generate_assets: bool) -> dict:
    room_id = str(room["id"])
    if room_id not in ROOM_MAPS:
        raise KeyError(f"Room {room_id} is absent from route-plan map coverage")
    map_id, atlas_id = ROOM_MAPS[room_id]
    width, height, _, lower, collision = read_map(map_id)
    blocked = [
        [
            collision[y * width + x] != 0 or lower[y * width + x] == 0
            for x in range(width)
        ]
        for y in range(height)
    ]
    component = largest_component(blocked)

    ASSET_MAP_DIR.mkdir(parents=True, exist_ok=True)
    fullroom_path = FULLROOM_DIR / f"{room_id}.webp"
    if fullroom_path.exists():
        background_path = f"res://assets/maps/fullroom/{room_id}.webp"
        for suffix in (".png", ".png.import", ".webp", ".webp.import"):
            (ASSET_MAP_DIR / f"{room_id}{suffix}").unlink(missing_ok=True)
    elif generate_assets:
        for suffix in (".png", ".png.import", ".webp", ".webp.import"):
            (ASSET_MAP_DIR / f"{room_id}{suffix}").unlink(missing_ok=True)
        image, _, _ = render_map(map_id, atlas_id)
        image.save(
            ASSET_MAP_DIR / f"{room_id}.webp",
            format="WEBP",
            quality=91,
            method=6,
        )
        background_path = f"res://assets/maps/{room_id}.webp"
    else:
        background_path = f"res://assets/maps/{room_id}.webp"
    spawn = centered_cell(component, blocked) if component else (0, 0)
    spawn_value = room.get("spawn_tile", [])
    if isinstance(spawn_value, list) and len(spawn_value) >= 2:
        candidate = (int(spawn_value[0]), int(spawn_value[1]))
        if (
            0 <= candidate[0] < width
            and 0 <= candidate[1] < height
            and not blocked[candidate[1]][candidate[0]]
        ):
            spawn = candidate
    used: set[tuple[int, int]] = set()
    exits = []
    for raw_exit in room.get("exits", []):
        exit_data = dict(raw_exit)
        tile_value = exit_data.get("tile", [])
        tile = None
        if isinstance(tile_value, list) and len(tile_value) >= 2:
            try:
                candidate = (int(tile_value[0]), int(tile_value[1]))
                if (
                    0 <= candidate[0] < width
                    and 0 <= candidate[1] < height
                    and not blocked[candidate[1]][candidate[0]]
                    and candidate in component
                ):
                    tile = candidate
            except (TypeError, ValueError):
                tile = None
        if tile is None or tile in used:
            tile = pick_exit_cell(
                component,
                blocked,
                str(exit_data.get("direction", "")),
                used,
            )
        used.add(tile)
        spawn_value = exit_data.get("spawn_tile", [])
        spawn_exit = None
        if isinstance(spawn_value, list) and len(spawn_value) >= 2:
            try:
                candidate = (int(spawn_value[0]), int(spawn_value[1]))
                if (
                    0 <= candidate[0] < width
                    and 0 <= candidate[1] < height
                    and not blocked[candidate[1]][candidate[0]]
                    and candidate in component
                ):
                    spawn_exit = candidate
            except (TypeError, ValueError):
                spawn_exit = None
        if spawn_exit is None:
            spawn_exit = inner_spawn(tile, component, blocked)
        exit_data["tile"] = [tile[0], tile[1]]
        exit_data["spawn_tile"] = [spawn_exit[0], spawn_exit[1]]
        exits.append(exit_data)

    interactables = []
    if room.get("shop"):
        tile = pick_marker_cell(component, blocked, used, -0.18, -0.12)
        used.add(tile)
        interactables.append({"type": "shop", "tile": list(tile), "label": "渡鸦商人"})
    if room.get("prayer"):
        tile = pick_marker_cell(component, blocked, used, 0.18, -0.12)
        used.add(tile)
        interactables.append({"type": "prayer", "tile": list(tile), "label": "祈祷与传送"})
    if room.get("search"):
        tile = pick_marker_cell(component, blocked, used, -0.18, 0.16)
        used.add(tile)
        interactables.append(
            {
                "type": "search",
                "tile": list(tile),
                "search": room["search"],
            }
        )

    event = room.get("event")
    event_tile = None
    if event:
        tile = pick_marker_cell(component, blocked, used, 0.18, 0.12)
        used.add(tile)
        event_tile = list(tile)

    return {
        **room,
        "map_id": map_id,
        "source_map": map_id,
        "atlas_id": atlas_id,
        "background": background_path,
        "width": width,
        "height": height,
        "tile_size": TILE_SIZE,
        "solid": ["".join("1" if value else "0" for value in row) for row in blocked],
        "spawn_tile": list(spawn),
        "exits": exits,
        "interactables": interactables,
        "event_tile": event_tile,
    }


def build_walk_sprites():
    ASSET_WALK_DIR.mkdir(parents=True, exist_ok=True)
    manifest = {}
    for character_id, sprite_id in WALK_SPRITES.items():
        source = Image.open(SPRITE_DIR / f"{sprite_id}.png").convert("RGBA")
        source = source.resize(
            (source.width * TILE_SCALE, source.height * TILE_SCALE),
            Image.Resampling.NEAREST,
        )
        source = ImageEnhance.Color(source).enhance(1.15)
        alpha = source.getchannel("A")
        rgb = brighten(source.convert("RGB"))
        enhanced = Image.merge("RGBA", (*rgb.split(), alpha))
        target = ASSET_WALK_DIR / f"{character_id}.png"
        enhanced.save(target, optimize=True)
        manifest[character_id] = {
            "path": f"res://assets/characters/walk/{character_id}.png",
            "frame_width": 18 * TILE_SCALE,
            "frame_height": 30 * TILE_SCALE,
            "columns": 3,
            "rows": 4,
            "row_order": ["up", "left", "down", "right"],
        }
    (ASSET_WALK_DIR / "walk_frames.json").write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2),
        encoding="utf-8",
    )


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--rooms",
        default="",
        help="Comma-separated room IDs to (re)build; all rooms are emitted in rooms_walk.json",
    )
    args = parser.parse_args()
    selected = {value.strip() for value in args.rooms.split(",") if value.strip()}
    unknown = selected.difference(ROUTE_ROOMS)
    if unknown:
        raise SystemExit(f"Unknown --rooms entries: {', '.join(sorted(unknown))}")

    game_data = json.loads((OUT / "data" / "game_data.json").read_text(encoding="utf-8"))
    game_rooms = game_data.get("rooms", {})
    room_order = ROUTE_PLAN.get("room_order", list(ROUTE_ROOMS))
    walk_rooms = {}
    for room_id in room_order:
        route_room = dict(ROUTE_ROOMS[room_id])
        merged_room = {**route_room, **game_rooms.get(room_id, {})}
        if room_id in game_rooms:
            # game_data.json is the story source of truth.  route-plan.json
            # predates boss migration and may still carry the old event/search
            # fields for curated rooms; do not resurrect them when the curated
            # room deliberately removed them.
            curated_room = game_rooms[room_id]
            for optional_key in ("event", "search", "onEnter", "onEnterFlag"):
                if optional_key not in curated_room:
                    merged_room.pop(optional_key, None)
        generate_assets = not selected or room_id in selected
        walk_rooms[room_id] = build_room(merged_room, generate_assets)

    manifest = {
        "source": "Route plan + structure-preserving full-room HD backgrounds; corrected 8x16 atlas fallback",
        "tile_size": TILE_SIZE,
        "rooms": walk_rooms,
    }
    (OUT / "data" / "rooms_walk.json").write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2),
        encoding="utf-8",
    )
    build_walk_sprites()

    PREVIEW_DIR.mkdir(parents=True, exist_ok=True)
    thumbs = []
    for room_id, room in walk_rooms.items():
        preview_path = OUT / str(room["background"]).removeprefix("res://")
        if preview_path.exists():
            preview = Image.open(preview_path).convert("RGBA")
        else:
            preview = Image.new("RGBA", (360, 260), (246, 239, 224, 255))
            preview_draw = ImageDraw.Draw(preview)
            preview_draw.text((16, 112), f"missing: {room_id}", fill=(96, 70, 48))
        preview.thumbnail((360, 260), Image.Resampling.LANCZOS)
        background = Image.new("RGBA", preview.size, (249, 242, 225, 255))
        background.alpha_composite(preview)
        preview = background.convert("RGB")
        thumbs.append((room_id, preview.copy()))
    cell_w, cell_h = 376, 292
    cols = 5
    rows = (len(thumbs) + cols - 1) // cols
    sheet = Image.new("RGB", (cell_w * cols, cell_h * rows), (252, 246, 229))
    draw = ImageDraw.Draw(sheet)
    for index, (room_id, image) in enumerate(thumbs):
        x = (index % cols) * cell_w
        y = (index // cols) * cell_h
        sheet.paste(image, (x + 8, y + 22))
        draw.text((x + 8, y + 5), room_id, fill=(70, 48, 32))
    sheet.save(PREVIEW_DIR / "all-rooms.png")
    fullroom_count = sum(
        str(room["background"]).startswith("res://assets/maps/fullroom/")
        for room in walk_rooms.values()
    )
    missing_backgrounds = [
        room_id
        for room_id, room in walk_rooms.items()
        if not (OUT / str(room["background"]).removeprefix("res://")).exists()
    ]
    coverage = {
        "room_count": len(walk_rooms),
        "fullroom_count": fullroom_count,
        "atlas_fallback_count": len(walk_rooms) - fullroom_count,
        "generated_this_run": sorted(selected) if selected else "all",
        "missing_backgrounds": missing_backgrounds,
    }
    (PREVIEW_DIR / "build-coverage.json").write_text(
        json.dumps(coverage, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    print(
        f"built {len(walk_rooms)} walkable rooms "
        f"(fullroom={fullroom_count}, atlas={len(walk_rooms) - fullroom_count})"
    )
    if missing_backgrounds:
        print(f"missing backgrounds: {', '.join(missing_backgrounds)}")


if __name__ == "__main__":
    main()
