from __future__ import annotations

import argparse
import base64
import importlib.util
import io
import json
import struct
import sys
import time
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path

import requests
from PIL import Image, ImageEnhance, ImageFilter


ROOT = Path(__file__).resolve().parents[2]
MAP_DIR = ROOT / "original" / "mapdata"
SOURCE_ATLAS_DIR = ROOT / "original" / "mappic"
GAME_DATA_PATH = ROOT / "godot" / "data" / "game_data.json"
WORK_DIR = ROOT / "analysis" / "map-art"
REF_DIR = WORK_DIR / "fullroom-refs"
RAW_DIR = WORK_DIR / "fullroom-raw"
OUTPUT_DIR = ROOT / "godot" / "assets" / "maps" / "fullroom"
REPORT_PATH = WORK_DIR / "fullroom-generation.json"

ENDPOINT = "http://127.0.0.1:3425/v1/images/edits"
MODEL = "gptfree-pool/gpt-image-2.6-flare"
TILE_PIXELS = 64

AREA_STYLE = {
    "gate": (
        "bright creamy ivory limestone, sapphire and cobalt-blue marble, turquoise glazed accents, "
        "warm gold filigree and amber lantern light"
    ),
    "catacomb": (
        "luminous warm ivory crypt masonry, honey-gold candlelight, jewel-blue tiled floors, "
        "deep ruby carpet and clean pale stone highlights"
    ),
    "clocktower": (
        "pale blue-gray stone, sapphire glass, polished brass clockwork, warm gold gears "
        "and crimson carpet runners"
    ),
    "gallery": (
        "bright amethyst and silver marble, moonlit sapphire glass, antique gold filigree "
        "and jewel-toned crimson accents"
    ),
    "library": (
        "warm honey-oak shelves, ivory stone, turquoise and emerald glass, amber reading light "
        "and rich red carpet"
    ),
    "throne": (
        "royal blue and ivory marble, crimson carpet, ornate gold trim and luminous sapphire windows"
    ),
    "castle": (
        "sunlit royal castle masonry in warm ivory and honey limestone, sapphire-blue and "
        "crimson carpet, polished antique-gold trim, jewel-toned stained glass and amber torchlight"
    ),
    "timegate": (
        "luminous timegate architecture in pale blue-gray and ivory stone, sapphire and turquoise "
        "crystal inlays, polished brass rings, clockwork filigree and warm amber magical light"
    ),
    "maze": (
        "bright amethyst and silver palace marble, sapphire glazed tile inlays, emerald and gold "
        "filigree, crimson carpet runners and clear magical lantern light"
    ),
    "variants": (
        "pale blue-gray castle stone with ivory highlights, sapphire glass, worn crimson carpet, "
        "antique gold ornament and soft amber torchlight"
    ),
    "sanctuary": (
        "luminous pearl-ivory sanctuary masonry, sapphire and turquoise stained glass, delicate "
        "gold filigree, crimson carpet and warm candlelight"
    ),
    "huts": (
        "warm cedar-and-ivory village-castle interior, sapphire and amethyst glazed tiles, emerald "
        "stained glass, crimson rugs, carved gold accents and amber lantern light"
    ),
    "graveyard": (
        "bright moonlit ivory graveyard masonry, clean sapphire and violet shadow-stone, silver "
        "filigree, mossy emerald accents, ruby candlelight and lucid blue-white moonlight"
    ),
}

BASE_PROMPT = (
    "High-fidelity material unification and detail pass of this exact top-down JRPG castle room map. "
    "This is an enhancement of the supplied map, not a redesign. The supplied map is the absolute "
    "structural blueprint. Preserve the exact room silhouette, wall thickness and placement, every "
    "door and stair opening, pillars, statues, platforms, carpet boundaries, colored floor regions "
    "and the complete walkable path shape. Do not invent, move, add or remove any architecture or "
    "change the shape of any colored floor area. Preserve the meaning of every material: blue "
    "patterned carpet must remain blue carpet and must never become water, add waves, reflections "
    "or outdoor scenery. Remove the visible 16x16 tile stamping, 64-pixel square grid, repeated "
    "modular floor cells and hard tile seams by repainting each floor and wall region as a cohesive "
    "continuous hand-painted surface. Preserve intentional large-scale borders, medallions, stairs "
    "and carpet shapes, but merge the repetitive small square stamps along plain walking paths into "
    "smooth material. Render a bright Japanese anime-fantasy JRPG interior in {style}, with luminous "
    "clean highlights, crisp readable shapes and a friendly classic RPG mood, never grimdark or "
    "murky. Replace any flat pure-black void inside the image with deep sapphire shadow-stone that "
    "keeps the same boundary. Strict top-down orthographic game map view. No characters, creatures, "
    "labels, numbers, text, UI, frame or watermark. Keep the artwork full-bleed to all four image "
    "edges with the same composition as the reference. Do not leave any flat, untextured gray, "
    "white or black placeholder rectangle. Every dark hole, stairwell or void inside the room must "
    "become finished deep-sapphire shadow-stone with subtle masonry texture, and every other "
    "surface must receive finished hand-painted material."
)


def load_build_module():
    path = ROOT / "scripts" / "build_godot_maps.py"
    spec = importlib.util.spec_from_file_location("build_godot_maps", path)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"Could not load {path}")
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return module


BUILD = load_build_module()


def read_map(map_id: int):
    data = (MAP_DIR / f"{map_id}.map").read_bytes()
    width, height = struct.unpack(">ii", data[:8])
    lower = data[9 : 9 + width * height]
    return width, height, lower


def compose_original_map(map_id: int, atlas_id: int) -> Image.Image:
    width, height, lower = read_map(map_id)
    atlas = Image.open(SOURCE_ATLAS_DIR / f"{atlas_id}.png").convert("RGBA")
    columns = atlas.width // 16
    image = Image.new("RGBA", (width * 16, height * 16), (0, 0, 0, 0))
    for y in range(height):
        for x in range(width):
            tile_id = lower[y * width + x]
            sx = (tile_id % columns) * 16
            sy = (tile_id // columns) * 16
            tile = atlas.crop((sx, sy, sx + 16, sy + 16))
            image.alpha_composite(tile, (x * 16, y * 16))
    flattened = Image.new("RGBA", image.size, (36, 39, 48, 255))
    flattened.alpha_composite(image)
    return flattened.convert("RGB")


def request_size(width_tiles: int, height_tiles: int) -> tuple[int, int]:
    aspect = width_tiles / float(height_tiles)
    longest = 1536
    shortest_min = 512
    if aspect >= 1.0:
        width = longest
        height = max(shortest_min, round((width / aspect) / 8) * 8)
    else:
        height = longest
        width = max(shortest_min, round((height * aspect) / 8) * 8)
    return width, height


def build_reference(
    room_id: str, map_id: int, atlas_id: int
) -> tuple[Path, tuple[int, int], tuple[int, int]]:
    source_rgba, _, _ = BUILD.render_map(map_id, atlas_id)
    flattened = Image.new("RGBA", source_rgba.size, (246, 239, 224, 255))
    flattened.alpha_composite(source_rgba)
    source = flattened.convert("RGB")
    width, height = source.size
    scale = min(1536 / float(width), 1536 / float(height))
    reference_size = (
        max(256, round(width * scale / 8) * 8),
        max(256, round(height * scale / 8) * 8),
    )
    reference = source.resize(reference_size, Image.Resampling.LANCZOS)
    REF_DIR.mkdir(parents=True, exist_ok=True)
    path = REF_DIR / f"{room_id}.png"
    reference.save(path, optimize=True)
    return path, (width, height), reference_size


def decode_response(payload: dict) -> bytes:
    item = (payload.get("data") or [{}])[0]
    if item.get("b64_json"):
        return base64.b64decode(item["b64_json"])
    if item.get("url"):
        response = requests.get(item["url"], timeout=180)
        response.raise_for_status()
        return response.content
    raise RuntimeError("Image response contained neither b64_json nor url")


RETRYABLE_STATUS = {408, 425, 429, 500, 502, 503, 504, 524}


def request_generation(
    reference_path: Path,
    prompt: str,
    size: tuple[int, int],
    attempts: int,
) -> dict:
    last_error: Exception | None = None
    for attempt in range(1, attempts + 1):
        try:
            with reference_path.open("rb") as image_file:
                response = requests.post(
                    ENDPOINT,
                    headers={
                        "Authorization": "Bearer magpie",
                        "x-openai-actor-authorization": "magpie",
                    },
                    files={
                        "image": (reference_path.name, image_file, "image/png")
                    },
                    data={
                        "model": MODEL,
                        "prompt": prompt,
                        "size": f"{size[0]}x{size[1]}",
                        "quality": "high",
                        "n": "1",
                        "output_format": "png",
                    },
                    timeout=900,
                )
            response.raise_for_status()
            return response.json()
        except requests.RequestException as error:
            last_error = error
            status = getattr(error.response, "status_code", None)
            retryable = status in RETRYABLE_STATUS or isinstance(
                error, (requests.ConnectionError, requests.Timeout)
            )
            if not retryable or attempt >= attempts:
                raise
            delay = min(60, 10 * attempt)
            print(
                f"{reference_path.stem}: request attempt {attempt}/{attempts} "
                f"failed ({status or type(error).__name__}); retrying in {delay}s",
                flush=True,
            )
            time.sleep(delay)
    assert last_error is not None
    raise last_error


def generate_room(
    room: dict, atlas_id: int, force: bool, attempts: int
) -> dict:
    room_id = str(room["id"])
    map_id = int(BUILD.ROOM_MAPS[room_id][0])
    output_path = RAW_DIR / f"{room_id}.png"
    response_path = RAW_DIR / f"{room_id}-response.json"
    if output_path.exists() and output_path.stat().st_size > 4096 and not force:
        print(f"{room_id}: reuse raw generation", flush=True)
        return {
            "room": room_id,
            "map_id": map_id,
            "atlas_id": atlas_id,
            "raw": str(output_path.relative_to(ROOT)),
        }

    reference_path, map_pixels, reference_size = build_reference(room_id, map_id, atlas_id)
    width_tiles = map_pixels[0] // 16
    height_tiles = map_pixels[1] // 16
    size = request_size(width_tiles, height_tiles)
    prompt = BASE_PROMPT.format(
        style=AREA_STYLE.get(str(room.get("area", "")), AREA_STYLE["gate"])
    )
    payload = request_generation(reference_path, prompt, size, attempts)
    image_bytes = decode_response(payload)
    if len(image_bytes) < 4096:
        raise RuntimeError(f"{room_id}: suspiciously small payload {len(image_bytes)} bytes")
    RAW_DIR.mkdir(parents=True, exist_ok=True)
    output_path.write_bytes(image_bytes)
    response_path.write_text(json.dumps(payload), encoding="utf-8")
    with Image.open(io.BytesIO(image_bytes)) as image:
        raw_size = image.size
    print(
        f"{room_id}: generated {raw_size[0]}x{raw_size[1]} from "
        f"{reference_size[0]}x{reference_size[1]} reference -> {output_path.relative_to(ROOT)}",
        flush=True,
    )
    return {
        "room": room_id,
        "map_id": map_id,
        "atlas_id": atlas_id,
        "raw": str(output_path.relative_to(ROOT)),
        "reference": str(reference_path.relative_to(ROOT)),
        "reference_size": list(reference_size),
        "requested_size": list(size),
        "raw_size": list(raw_size),
    }


def process_room(room_id: str, map_id: int, raw_path: Path) -> dict:
    width, height, _ = read_map(map_id)
    raw = Image.open(raw_path).convert("RGB")
    target_size = (width * TILE_PIXELS, height * TILE_PIXELS)
    source_aspect = target_size[0] / float(target_size[1])
    raw_aspect = raw.width / float(raw.height)
    if abs(source_aspect - raw_aspect) > 0.01:
        if raw_aspect > source_aspect:
            crop_width = round(raw.height * source_aspect)
            left = (raw.width - crop_width) // 2
            raw = raw.crop((left, 0, left + crop_width, raw.height))
        else:
            crop_height = round(raw.width / source_aspect)
            top = (raw.height - crop_height) // 2
            raw = raw.crop((0, top, raw.width, top + crop_height))
    image = raw.resize(target_size, Image.Resampling.LANCZOS)
    image = ImageEnhance.Brightness(image).enhance(1.015)
    image = ImageEnhance.Contrast(image).enhance(1.025)
    image = ImageEnhance.Color(image).enhance(1.035)
    image = image.filter(ImageFilter.UnsharpMask(radius=1.2, percent=48, threshold=3))
    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)
    target = OUTPUT_DIR / f"{room_id}.webp"
    image.save(target, format="WEBP", quality=92, method=6)
    return {
        "room": room_id,
        "map_id": map_id,
        "output": str(target.relative_to(ROOT)),
        "output_size": list(target_size),
        "bytes": target.stat().st_size,
    }


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--force", action="store_true")
    parser.add_argument("--concurrency", type=int, default=2)
    parser.add_argument("--attempts", type=int, default=3)
    parser.add_argument("--only", default="")
    parser.add_argument("--skip-generate", action="store_true")
    args = parser.parse_args()

    WORK_DIR.mkdir(parents=True, exist_ok=True)
    RAW_DIR.mkdir(parents=True, exist_ok=True)
    game_data = json.loads(GAME_DATA_PATH.read_text(encoding="utf-8"))
    game_rooms = game_data.get("rooms", {})
    only = {value for value in args.only.split(",") if value}
    unknown = only.difference(BUILD.ROUTE_ROOMS)
    if unknown:
        raise SystemExit(f"Unknown --only entries: {', '.join(sorted(unknown))}")
    room_order = BUILD.ROUTE_PLAN.get("room_order", list(BUILD.ROUTE_ROOMS))
    rooms = []
    for room_id in room_order:
        if only and room_id not in only:
            continue
        route_room = dict(BUILD.ROUTE_ROOMS[room_id])
        rooms.append({**game_rooms.get(room_id, {}), **route_room})
    if not rooms:
        raise SystemExit("No matching rooms in route plan")

    raw_results: dict[str, dict] = {}
    if not args.skip_generate:
        with ThreadPoolExecutor(max_workers=max(1, min(3, args.concurrency))) as executor:
            futures = {
                executor.submit(
                    generate_room,
                    room,
                    int(BUILD.ROOM_MAPS[str(room["id"])][1]),
                    args.force,
                    max(1, args.attempts),
                ): str(room["id"])
                for room in rooms
            }
            for future in as_completed(futures):
                room_id = futures[future]
                raw_results[room_id] = future.result()
    else:
        for room in rooms:
            room_id = str(room["id"])
            raw_results[room_id] = {
                "room": room_id,
                "map_id": int(BUILD.ROOM_MAPS[room_id][0]),
                "atlas_id": int(BUILD.ROOM_MAPS[room_id][1]),
            }

    processed = []
    for room in rooms:
        room_id = str(room["id"])
        map_id = int(BUILD.ROOM_MAPS[room_id][0])
        raw_path = RAW_DIR / f"{room_id}.png"
        if not raw_path.exists():
            raise FileNotFoundError(raw_path)
        result = {
            **raw_results.get(room_id, {}),
            **process_room(room_id, map_id, raw_path),
        }
        processed.append(result)
        print(
            f"{room_id}: processed {result['output_size'][0]}x{result['output_size'][1]} "
            f"({result['bytes'] / 1024:.0f} KiB)",
            flush=True,
        )
    room_order_index = {
        room_id: index for index, room_id in enumerate(room_order)
    }
    previous_rooms = []
    if REPORT_PATH.exists():
        previous_report = json.loads(REPORT_PATH.read_text(encoding="utf-8"))
        previous_rooms = previous_report.get("rooms", [])
    merged_rooms = {
        str(room["room"]): room
        for room in previous_rooms
        if str(room.get("room", "")) in BUILD.ROUTE_ROOMS
    }
    merged_rooms.update({str(room["room"]): room for room in processed})
    report_rooms = sorted(
        merged_rooms.values(),
        key=lambda room: room_order_index.get(str(room["room"]), len(room_order)),
    )
    report = {
        "generated_at": time.strftime("%Y-%m-%dT%H:%M:%S%z"),
        "model": MODEL,
        "rooms": report_rooms,
    }
    REPORT_PATH.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"processed {len(processed)} full-room backgrounds; {REPORT_PATH.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
