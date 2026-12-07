from __future__ import annotations

import argparse
import ast
import json
import math
import struct
import sys
from collections import Counter, defaultdict, deque
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Iterable


ROOT = Path(__file__).resolve().parents[1]
SCENE_JSON = ROOT / "analysis" / "original-scenes.json"
SCENE_DIR = ROOT / "original" / "scene"
MAP_DIR = ROOT / "original" / "mapdata"
GAME_DATA = ROOT / "godot" / "data" / "game_data.json"
MAP_BUILDER = ROOT / "scripts" / "build_godot_maps.py"
DEFAULT_OUTPUT = ROOT / "analysis" / "route-plan.json"
DEFAULT_REPORT = ROOT / "analysis" / "route-plan-report.md"
DEFAULT_LOG = ROOT / "analysis" / "route-plan.log"

DIRECTION_ORDER = ("north", "east", "south", "west")
DIRECTION_ID = {name: index for index, name in enumerate(DIRECTION_ORDER)}
OPPOSITE_DIRECTION = {
    "north": "south",
    "east": "west",
    "south": "north",
    "west": "east",
}

EXISTING_ROOM_MAPS_FALLBACK = {
    "gate-approach": (1, 1),
    "gate-bailey": (2, 1),
    "gate-hall": (7, 1),
    "catacomb-stairs": (13, 3),
    "catacomb-cistern": (14, 3),
    "catacomb-ossuary": (15, 3),
    "catacomb-vault": (16, 3),
    "catacomb-chapel": (17, 3),
    "catacomb-sanctum": (19, 3),
    "clock-stairs": (9, 2),
    "clock-gears": (8, 2),
    "clock-bell": (10, 2),
    "clock-bridge": (11, 2),
    "clock-sanctum": (12, 2),
    "gallery-approach": (22, 5),
    "gallery-mirror-hall": (23, 5),
    "gallery-rest": (24, 5),
    "gallery-portrait-hall": (25, 5),
    "gallery-sanctum": (26, 5),
    "library-atrium": (27, 3),
    "library-stacks": (28, 3),
    "library-archive": (29, 3),
    "library-observatory": (30, 3),
    "library-seal": (31, 3),
    "throne-antechamber": (60, 2),
    "throne-hall": (4, 2),
}

MIDI_TRACKS = {
    "0.mid": "title",
    "1.mid": "battle",
    "2.mid": "boss",
    "3.mid": "victory",
    "4.mid": "battle_alt",
    "10.mid": "gate",
    "11.mid": "time_gate",
    "12.mid": "sorrow",
    "13.mid": "clocktower",
    "14.mid": "catacomb",
    "15.mid": "safe",
    "16.mid": "explore",
    "17.mid": "final_maze",
    "18.mid": "graveyard",
    "19.mid": "dracula",
    "20.mid": "ending",
    "21.mid": "intro",
}

AREA_TRACKS = {
    "gate": "gate",
    "graveyard": "graveyard",
    "castle": "gate",
    "clocktower": "clocktower",
    "sanctuary": "safe",
    "huts": "safe",
    "catacomb": "catacomb",
    "maze": "final_maze",
    "timegate": "time_gate",
    "variants": "sorrow",
}

LEGACY_AREA_TRACKS = {
    "gate": "gate",
    "catacomb": "catacomb",
    "clocktower": "clocktower",
    "gallery": "explore",
    "library": "sorrow",
    "throne": "final_maze",
}

AUDIO_AREAS = {
    "gate": "gate",
    "graveyard": "graveyard",
    "castle": "castle",
    "clocktower": "clocktower",
    "sanctuary": "sanctuary",
    "huts": "memory",
    "catacomb": "catacomb",
    "maze": "maze",
    "timegate": "timegate",
    "variants": "arcane",
}

CHAPTERS = {
    1: "Entrance & Graveyard",
    2: "Bloodmoon Castle",
    3: "Ashen Clocktower",
    4: "Sanctuary",
    5: "Huts of Memory",
    6: "Sunken Catacombs",
    7: "Final Maze",
    8: "Unreferenced Variants",
    9: "Time Gate",
}

ROOM_ENDINGS = (
    "室",
    "厅",
    "廊",
    "殿",
    "墓",
    "屋",
    "牢",
    "门",
    "庭",
    "场",
    "间",
    "馆",
    "塔",
    "路",
    "道",
    "院",
    "台",
    "堂",
    "阁",
    "楼",
    "地",
    "口",
    "层",
    "左",
    "右",
)

STATUS_PREFIXES = (
    "(",
    "（",
    "获得",
    "找到",
    "使用",
    "关闭",
    "开启",
    "打开",
    "学会",
    "学习",
    "拿出",
    "奖励",
    "发现",
    "轰",
)

STATUS_TOKENS = (
    "任务",
    "金币",
    "银币",
    "药瓶",
    "药水",
    "钥匙",
    "技能",
    "魔法书",
    "果实",
    "宝石",
    "铠甲",
    "戒指",
    "项链",
    "加入队伍",
    "分身术",
    "宝箱",
    "开关",
    "地图",
    "菜单",
    "确认键",
    "回复",
    "照耀",
    "强化中",
)

SAFE_NAME_TOKENS = ("祈祷室", "教堂", "休息室", "忆之小屋", "神秘小屋")


@dataclass(frozen=True)
class MapInfo:
    map_id: int
    width: int
    height: int
    floor: int
    lower: bytes
    trailing_bytes: int
    blocked: tuple[tuple[bool, ...], ...]
    components: tuple[frozenset[tuple[int, int]], ...]
    largest: frozenset[tuple[int, int]]


def load_json(path: Path) -> Any:
    return json.loads(path.read_text(encoding="utf-8"))


def load_existing_room_maps() -> dict[str, tuple[int, int]]:
    if MAP_BUILDER.exists():
        tree = ast.parse(MAP_BUILDER.read_text(encoding="utf-8"))
        for node in tree.body:
            if not isinstance(node, ast.Assign):
                continue
            if not any(isinstance(target, ast.Name) and target.id == "ROOM_MAPS" for target in node.targets):
                continue
            value = ast.literal_eval(node.value)
            if isinstance(value, dict):
                return {
                    str(room_id): (int(map_id), int(atlas_id))
                    for room_id, (map_id, atlas_id) in value.items()
                }
    return dict(EXISTING_ROOM_MAPS_FALLBACK)


def build_components(
    blocked: list[list[bool]],
) -> tuple[frozenset[tuple[int, int]], ...]:
    height = len(blocked)
    width = len(blocked[0])
    walkable = {
        (x, y)
        for y in range(height)
        for x in range(width)
        if not blocked[y][x]
    }
    seen: set[tuple[int, int]] = set()
    components: list[frozenset[tuple[int, int]]] = []
    for start in sorted(walkable, key=lambda cell: (cell[1], cell[0])):
        if start in seen:
            continue
        queue: deque[tuple[int, int]] = deque([start])
        seen.add(start)
        cells: set[tuple[int, int]] = set()
        while queue:
            x, y = queue.popleft()
            cells.add((x, y))
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                candidate = (x + dx, y + dy)
                if (
                    candidate in walkable
                    and candidate not in seen
                ):
                    seen.add(candidate)
                    queue.append(candidate)
        components.append(frozenset(cells))
    components.sort(key=len, reverse=True)
    return tuple(components)


def load_map(map_id: int) -> MapInfo:
    path = MAP_DIR / f"{map_id}.map"
    data = path.read_bytes()
    if len(data) < 9:
        raise ValueError(f"map {map_id}: file is too short")
    width, height = struct.unpack(">ii", data[:8])
    if width <= 0 or height <= 0:
        raise ValueError(f"map {map_id}: invalid dimensions {width}x{height}")
    expected = 9 + width * height * 2
    if len(data) < expected:
        raise ValueError(f"map {map_id}: expected at least {expected} bytes, got {len(data)}")
    floor = data[8]
    lower = data[9 : 9 + width * height]
    solid = data[9 + width * height : 9 + width * height * 2]
    blocked_list = [
        [
            solid[y * width + x] != 0 or lower[y * width + x] == 0
            for x in range(width)
        ]
        for y in range(height)
    ]
    components = build_components(blocked_list)
    if not components:
        raise ValueError(f"map {map_id}: no walkable cells")
    return MapInfo(
        map_id=map_id,
        width=width,
        height=height,
        floor=floor,
        lower=lower,
        trailing_bytes=len(data) - expected,
        blocked=tuple(tuple(row) for row in blocked_list),
        components=components,
        largest=components[0],
    )


def nearest_component_cell(
    tile: tuple[int, int],
    component: frozenset[tuple[int, int]] | set[tuple[int, int]],
) -> tuple[tuple[int, int], int]:
    if tile in component:
        return tile, 0
    x, y = tile
    best = min(
        component,
        key=lambda cell: (
            abs(cell[0] - x) + abs(cell[1] - y),
            cell[1],
            cell[0],
        ),
    )
    distance = abs(best[0] - x) + abs(best[1] - y)
    return best, distance


def centered_cell(
    component: frozenset[tuple[int, int]],
    width: int,
    height: int,
) -> tuple[int, int]:
    center_x = (width - 1) / 2
    center_y = (height - 1) / 2
    return min(
        component,
        key=lambda cell: (
            abs(cell[0] - center_x) + abs(cell[1] - center_y),
            cell[1],
            cell[0],
        ),
    )


def inner_spawn(
    door: tuple[int, int],
    component: frozenset[tuple[int, int]],
    width: int,
    height: int,
) -> tuple[int, int]:
    center_x = (width - 1) / 2
    center_y = (height - 1) / 2
    candidates = [
        (door[0] + dx, door[1] + dy)
        for dx, dy in ((0, -1), (1, 0), (0, 1), (-1, 0))
        if (door[0] + dx, door[1] + dy) in component
    ]
    if not candidates:
        return door
    return min(
        candidates,
        key=lambda cell: (
            abs(cell[0] - center_x) + abs(cell[1] - center_y),
            cell[1],
            cell[0],
        ),
    )


def normalized_offset(
    tile: tuple[int, int],
    width: int,
    height: int,
) -> tuple[float, float]:
    x, y = tile
    half_width = max((width - 1) / 2, 1.0)
    half_height = max((height - 1) / 2, 1.0)
    return (
        (x - (width - 1) / 2) / half_width,
        (y - (height - 1) / 2) / half_height,
    )


def side_of_tile(tile: tuple[int, int], width: int, height: int) -> str:
    dx, dy = normalized_offset(tile, width, height)
    if abs(dx) >= abs(dy):
        if dx > 0:
            return "east"
        if dx < 0:
            return "west"
        return "north"
    return "south" if dy > 0 else "north"


def edge_distance(tile: tuple[int, int], width: int, height: int) -> int:
    x, y = tile
    return min(x, width - 1 - x, y, height - 1 - y)


def opposite_alignment(
    tile_in_a: tuple[int, int],
    map_a: MapInfo,
    tile_in_b: tuple[int, int],
    map_b: MapInfo,
) -> float:
    ax, ay = normalized_offset(tile_in_a, map_a.width, map_a.height)
    bx, by = normalized_offset(tile_in_b, map_b.width, map_b.height)
    return ax * (-bx) + ay * (-by)


def pick_edge_cell(
    component: frozenset[tuple[int, int]],
    direction: str,
    target_tile: tuple[int, int],
) -> tuple[int, int]:
    target_x, target_y = target_tile
    if direction == "north":
        key = lambda cell: (cell[1], abs(cell[0] - target_x), cell[0])
    elif direction == "south":
        key = lambda cell: (-cell[1], abs(cell[0] - target_x), cell[0])
    elif direction == "east":
        key = lambda cell: (-cell[0], abs(cell[1] - target_y), cell[1])
    else:
        key = lambda cell: (cell[0], abs(cell[1] - target_y), cell[1])
    return min(component, key=key)


def tile_ok(
    tile: tuple[int, int],
    map_info: MapInfo,
) -> bool:
    x, y = tile
    if x < 0 or y < 0 or x >= map_info.width or y >= map_info.height:
        return False
    return not map_info.blocked[y][x]


def repair_tile(
    tile: tuple[int, int],
    map_info: MapInfo,
) -> tuple[tuple[int, int], dict[str, Any] | None]:
    in_bounds = (
        0 <= tile[0] < map_info.width
        and 0 <= tile[1] < map_info.height
    )
    walkable = in_bounds and tile_ok(tile, map_info)
    on_largest = tile in map_info.largest
    if on_largest:
        return tile, None
    repaired, distance = nearest_component_cell(tile, map_info.largest)
    return repaired, {
        "raw": [tile[0], tile[1]],
        "repaired": [repaired[0], repaired[1]],
        "manhattan_distance": distance,
        "raw_in_bounds": in_bounds,
        "raw_walkable": walkable,
        "raw_on_largest_component": on_largest,
    }


def room_name_score(name: str) -> int | None:
    value = " ".join(name.split())
    if not value or len(value) > 24:
        return None
    if value.startswith(STATUS_PREFIXES):
        return None
    if any(token in value for token in STATUS_TOKENS):
        return None
    score = 0
    if value.endswith(ROOM_ENDINGS):
        score += 30
    if "之" in value:
        score += 3
    if len(value) <= 12:
        score += 10
    if any(mark in value for mark in (".", "．", "，", ",", ":", "：", ";")):
        score -= 8
    return score


def recover_room_name(scenes: list[dict[str, Any]]) -> tuple[str | None, str]:
    candidates: list[tuple[int, int, int, str]] = []
    for scene in sorted(scenes, key=lambda item: item["scene"]):
        for index, name in enumerate(scene.get("names", [])):
            score = room_name_score(name)
            if score is not None:
                candidates.append((-score, scene["scene"], index, name))
    if not candidates:
        return None, "fallback"
    candidates.sort()
    return candidates[0][3], "original-scene"


def classify_room(
    primary_scene: int | None,
    map_id: int,
    scene_count: int,
) -> tuple[int, str, str]:
    if scene_count == 0:
        if 101 <= map_id <= 107:
            return 8, "variants", "unreferenced"
        return 9, "timegate", "unreferenced"
    assert primary_scene is not None
    if primary_scene <= 3:
        return 1, ("gate" if primary_scene <= 2 else "graveyard"), "scene-range"
    if 4 <= primary_scene <= 31 or 42 <= primary_scene <= 49:
        return 2, "castle", "scene-range"
    if 32 <= primary_scene <= 38:
        return 3, "clocktower", "scene-range"
    if 39 <= primary_scene <= 41:
        return 4, "sanctuary", "scene-range"
    if 50 <= primary_scene <= 51:
        return 5, "huts", "scene-range"
    if 52 <= primary_scene <= 55:
        return 6, "catacomb", "scene-range"
    if 60 <= primary_scene <= 93:
        return 7, "maze", "scene-range"
    if 101 <= primary_scene <= 107:
        return 8, "variants", "scene-range"
    if 108 <= primary_scene <= 115:
        return 9, "timegate", "scene-range"
    if primary_scene >= 120:
        return 2, "castle", "alternate-scene"
    return 2, "castle", "fallback"


def infer_atlas_id(
    map_info: MapInfo,
    style_centroids: dict[int, Counter[int]],
) -> tuple[int, float]:
    candidate = Counter(map_info.lower)
    candidate_norm = math.sqrt(sum(value * value for value in candidate.values()))
    scores: list[tuple[float, int]] = []
    for style in sorted(style_centroids):
        centroid = style_centroids[style]
        centroid_norm = math.sqrt(sum(value * value for value in centroid.values()))
        keys = set(candidate) | set(centroid)
        dot = sum(candidate[key] * centroid[key] for key in keys)
        denominator = candidate_norm * centroid_norm
        score = dot / denominator if denominator else 0.0
        scores.append((score, style))
    scores.sort(key=lambda item: (-item[0], item[1]))
    return scores[0][1], scores[0][0]


def safe_room_from_name(name: str) -> bool:
    return any(token in name for token in SAFE_NAME_TOKENS)


def direction_from_raw(raw_direction: int) -> str:
    return DIRECTION_ORDER[raw_direction % 4]


def transition_id(record: dict[str, Any]) -> str:
    return (
        f"t{record['sequence']:03d}:"
        f"m{record['source_map']:03d}:"
        f"s{record['source_scene']:03d}->"
        f"s{record['target_scene']:03d}:"
        f"{record['target_tile'][0]},{record['target_tile'][1]}"
    )


def scene_path(
    scenes: dict[int, dict[str, Any]],
    start_scene: int,
    target_scene: int,
) -> list[tuple[int, int, int, int, int, int]]:
    parents: dict[int, tuple[int, tuple[int, int, int, int, int, int]] | None] = {
        start_scene: None
    }
    queue: deque[int] = deque([start_scene])
    found = False
    while queue:
        current = queue.popleft()
        if current == target_scene:
            found = True
            break
        for index, transition in enumerate(scenes[current]["transitions"]):
            target, target_x, target_y, raw_direction = transition
            if target not in parents:
                parents[target] = (
                    current,
                    (current, target, target_x, target_y, raw_direction, index),
                )
                queue.append(target)
    if not found:
        raise ValueError(f"no scene path from {start_scene} to {target_scene}")
    path: list[tuple[int, int, int, int, int, int]] = []
    cursor = target_scene
    while parents[cursor] is not None:
        parent_scene, edge = parents[cursor]
        path.append(edge)
        cursor = parent_scene
    path.reverse()
    return path


def reachable_scenes(
    scenes: dict[int, dict[str, Any]],
    start_scene: int,
) -> set[int]:
    seen = {start_scene}
    queue: deque[int] = deque([start_scene])
    while queue:
        current = queue.popleft()
        for transition in scenes[current]["transitions"]:
            target = transition[0]
            if target not in seen:
                seen.add(target)
                queue.append(target)
    return seen


def record_scene_path(
    records: Iterable[dict[str, Any]],
    start_scene: int,
    target_scene: int,
) -> list[dict[str, Any]] | None:
    graph: dict[int, list[dict[str, Any]]] = defaultdict(list)
    for record in records:
        for source_scene in record["source_scenes"]:
            graph[source_scene].append(record)

    parents: dict[int, tuple[int, dict[str, Any]] | None] = {
        start_scene: None
    }
    queue: deque[int] = deque([start_scene])
    while queue:
        current = queue.popleft()
        if current == target_scene:
            break
        for record in graph.get(current, []):
            target = int(record["target_scene"])
            if target not in parents:
                parents[target] = (current, record)
                queue.append(target)

    if target_scene not in parents:
        return None

    path: list[dict[str, Any]] = []
    cursor = target_scene
    while parents[cursor] is not None:
        parent, record = parents[cursor]
        path.append(record)
        cursor = parent
    path.reverse()
    return path


def first_occurrence(values: Iterable[str]) -> list[str]:
    seen: set[str] = set()
    result: list[str] = []
    for value in values:
        if value in seen:
            continue
        seen.add(value)
        result.append(value)
    return result


def json_tile(tile: tuple[int, int]) -> list[int]:
    return [tile[0], tile[1]]


def build_plan() -> tuple[dict[str, Any], dict[str, Any]]:
    scenes_list = load_json(SCENE_JSON)
    if not isinstance(scenes_list, list) or not scenes_list:
        raise ValueError("original-scenes.json must contain a non-empty list")
    scenes = {int(scene["scene"]): scene for scene in scenes_list}
    if len(scenes) != len(scenes_list):
        raise ValueError("original-scenes.json contains duplicate scene IDs")

    raw_scene_ids = {
        int(path.stem)
        for path in SCENE_DIR.glob("*.sce")
        if path.stem.isdigit()
    }
    if raw_scene_ids != set(scenes):
        raise ValueError(
            "original-scenes.json does not match original/scene/*.sce: "
            f"missing={sorted(raw_scene_ids - set(scenes))} "
            f"extra={sorted(set(scenes) - raw_scene_ids)}"
        )
    for scene_id, scene in scenes.items():
        raw = (SCENE_DIR / f"{scene_id}.sce").read_bytes()
        if len(raw) < 2 or raw[0] != scene["style"] or raw[1] != scene["map"]:
            raise ValueError(f"scene {scene_id}: parsed header does not match raw file")
        for transition in scene["transitions"]:
            if transition[0] not in scenes:
                raise ValueError(
                    f"scene {scene_id}: transition targets missing scene {transition[0]}"
                )

    map_ids = sorted(int(path.stem) for path in MAP_DIR.glob("*.map"))
    maps = {map_id: load_map(map_id) for map_id in map_ids}
    if not maps:
        raise ValueError("no original map files found")

    game_data = load_json(GAME_DATA)
    existing_rooms = game_data.get("rooms", {})
    existing_room_maps = load_existing_room_maps()
    map_to_existing_room: dict[int, str] = {}
    for room_id, (map_id, atlas_id) in sorted(existing_room_maps.items()):
        if room_id not in existing_rooms:
            raise ValueError(f"ROOM_MAPS references missing game room {room_id}")
        if map_id in map_to_existing_room:
            raise ValueError(
                f"map {map_id} is assigned to both "
                f"{map_to_existing_room[map_id]} and {room_id}"
            )
        map_to_existing_room[map_id] = room_id
        if atlas_id not in {1, 2, 3, 4, 5}:
            raise ValueError(f"{room_id}: invalid atlas ID {atlas_id}")

    scenes_by_map: dict[int, list[dict[str, Any]]] = defaultdict(list)
    for scene in scenes.values():
        scenes_by_map[int(scene["map"])].append(scene)
    for map_id, map_scenes in scenes_by_map.items():
        if map_id not in maps:
            raise ValueError(f"scene references missing map file {map_id}")
        styles = {int(scene["style"]) for scene in map_scenes}
        if len(styles) != 1:
            raise ValueError(f"map {map_id}: inconsistent scene styles {sorted(styles)}")

    style_centroids: dict[int, Counter[int]] = defaultdict(Counter)
    for map_id, map_scenes in scenes_by_map.items():
        style = int(map_scenes[0]["style"])
        style_centroids[style].update(Counter(maps[map_id].lower))

    room_ids: dict[int, str] = {}
    for map_id in map_ids:
        room_ids[map_id] = map_to_existing_room.get(map_id, f"orig-{map_id}")

    if len(set(room_ids.values())) != len(room_ids):
        raise ValueError("room ID collision while assigning map rooms")

    primary_scene_by_map: dict[int, int] = {}
    for map_id, map_scenes in scenes_by_map.items():
        primary_scene_by_map[map_id] = min(int(scene["scene"]) for scene in map_scenes)

    raw_edges: list[dict[str, Any]] = []
    for scene in sorted(scenes.values(), key=lambda item: int(item["scene"])):
        source_scene = int(scene["scene"])
        source_map = int(scene["map"])
        for index, transition in enumerate(scene["transitions"]):
            target_scene, target_x, target_y, raw_direction = (
                int(transition[0]),
                int(transition[1]),
                int(transition[2]),
                int(transition[3]),
            )
            raw_edges.append(
                {
                    "source_scene": source_scene,
                    "source_map": source_map,
                    "target_scene": target_scene,
                    "target_map": int(scenes[target_scene]["map"]),
                    "target_tile": (target_x, target_y),
                    "raw_direction": raw_direction,
                    "scene_transition_index": index,
                }
            )

    grouped_edges: dict[tuple[int, int, int, int, int], list[dict[str, Any]]] = defaultdict(list)
    for edge in raw_edges:
        key = (
            edge["source_map"],
            edge["target_scene"],
            edge["target_map"],
            edge["target_tile"][0],
            edge["target_tile"][1],
        )
        grouped_edges[key].append(edge)

    deduped: list[dict[str, Any]] = []
    for sequence, (key, group) in enumerate(
        sorted(
            grouped_edges.items(),
            key=lambda item: (
                item[0][0],
                item[0][1],
                item[0][3],
                item[0][4],
                min(edge["source_scene"] for edge in item[1]),
            ),
        ),
        start=1,
    ):
        group.sort(key=lambda edge: (edge["source_scene"], edge["scene_transition_index"]))
        primary = group[0]
        record = {
            "sequence": sequence,
            "source_map": key[0],
            "target_scene": key[1],
            "target_map": key[2],
            "target_tile": (key[3], key[4]),
            "source_scene": primary["source_scene"],
            "source_scenes": sorted({edge["source_scene"] for edge in group}),
            "source_scene_indices": [
                [edge["source_scene"], edge["scene_transition_index"]]
                for edge in group
            ],
            "raw_directions": sorted({edge["raw_direction"] for edge in group}),
            "duplicate_count": len(group),
        }
        record["id"] = transition_id(record)
        deduped.append(record)

    by_map: dict[int, MapInfo] = maps
    reverse_candidates: dict[tuple[int, int], list[dict[str, Any]]] = defaultdict(list)
    for record in deduped:
        reverse_candidates[(record["source_map"], record["target_map"])].append(record)

    arrival_repairs: list[dict[str, Any]] = []
    source_door_repairs: list[dict[str, Any]] = []
    reciprocal_counts = Counter()
    fallback_transitions: list[dict[str, Any]] = []

    for record in deduped:
        source_map = record["source_map"]
        target_map = record["target_map"]
        source_info = by_map[source_map]
        target_info = by_map[target_map]
        raw_target_tile = record["target_tile"]
        arrival_tile, arrival_repair = repair_tile(raw_target_tile, target_info)
        if arrival_repair is not None:
            arrival_repairs.append(
                {
                    "transition_id": record["id"],
                    "target_map": target_map,
                    **arrival_repair,
                }
            )
        record["arrival_tile"] = arrival_tile
        record["arrival_repair"] = arrival_repair

        candidates = [
            candidate
            for candidate in reverse_candidates.get((target_map, source_map), [])
            if candidate is not record
        ]
        exact_candidates = [
            candidate
            for candidate in candidates
            if candidate["target_scene"] == record["source_scene"]
        ]
        candidate_pool = exact_candidates if exact_candidates else candidates
        if candidate_pool:
            chosen = min(
                candidate_pool,
                key=lambda candidate: (
                    -opposite_alignment(
                        candidate["target_tile"],
                        source_info,
                        raw_target_tile,
                        target_info,
                    ),
                    candidate["target_scene"],
                    candidate["target_tile"][1],
                    candidate["target_tile"][0],
                    candidate["id"],
                ),
            )
            reciprocal_scope = (
                "exact-scene"
                if chosen["target_scene"] == record["source_scene"]
                else "map-room"
            )
            raw_source_door = chosen["target_tile"]
            source_door, door_repair = repair_tile(raw_source_door, source_info)
            if door_repair is not None:
                source_door_repairs.append(
                    {
                        "transition_id": record["id"],
                        "source_map": source_map,
                        "reciprocal_transition_id": chosen["id"],
                        **door_repair,
                    }
                )
            record["reciprocal_scope"] = reciprocal_scope
            record["reciprocal_transition_id"] = chosen["id"]
            record["reciprocal_raw_tile"] = json_tile(raw_source_door)
            record["source_door_tile"] = source_door
            record["source_door_raw_tile"] = json_tile(raw_source_door)
            record["source_door_repair"] = door_repair
            direction = side_of_tile(source_door, source_info.width, source_info.height)
            record["direction"] = direction
            record["direction_source"] = "reciprocal-door-geometry"
            reciprocal_counts[reciprocal_scope] += 1
        else:
            raw_target_side = side_of_tile(
                raw_target_tile,
                target_info.width,
                target_info.height,
            )
            edge_limit = max(
                2,
                int(min(target_info.width, target_info.height) * 0.25),
            )
            if edge_distance(raw_target_tile, target_info.width, target_info.height) <= edge_limit:
                direction = OPPOSITE_DIRECTION[raw_target_side]
                direction_source = "target-edge-opposite"
            else:
                direction = direction_from_raw(record["raw_directions"][0])
                direction_source = "original-direction"
            source_door = pick_edge_cell(
                source_info.largest,
                direction,
                raw_target_tile,
            )
            record["reciprocal_scope"] = "none"
            record["reciprocal_transition_id"] = None
            record["reciprocal_raw_tile"] = None
            record["source_door_tile"] = source_door
            record["source_door_raw_tile"] = json_tile(source_door)
            record["source_door_repair"] = None
            record["direction"] = direction
            record["direction_source"] = direction_source
            fallback_transitions.append(record)

        record["direction_id"] = DIRECTION_ID[record["direction"]]
        record["raw_direction_names"] = [
            direction_from_raw(value) for value in record["raw_directions"]
        ]

    start_scene = 1
    target_scene = 93
    path = scene_path(scenes, start_scene, target_scene)
    path_keys = {
        (edge[0], edge[1], edge[2], edge[3])
        for edge in path
    }
    reachable = reachable_scenes(scenes, start_scene)

    by_source_scene_and_target: dict[
        tuple[int, int, int, int],
        dict[str, Any],
    ] = {}
    for record in deduped:
        for source_scene in record["source_scenes"]:
            key = (
                source_scene,
                record["target_scene"],
                record["target_tile"][0],
                record["target_tile"][1],
            )
            by_source_scene_and_target[key] = record

    door_groups: dict[tuple[str, int, int], list[dict[str, Any]]] = defaultdict(list)
    for record in deduped:
        door_groups[
            (
                room_ids[record["source_map"]],
                record["source_door_tile"][0],
                record["source_door_tile"][1],
            )
        ].append(record)

    def preferred_transition(record: dict[str, Any]) -> tuple[Any, ...]:
        source_scene = int(record["source_scene"])
        debug_penalty = 1 if source_scene >= 120 else 0
        variant_penalty = 1 if 101 <= source_scene <= 107 else 0
        reachable_penalty = 0 if source_scene in reachable else 1
        return (
            reachable_penalty,
            debug_penalty,
            variant_penalty,
            source_scene,
            record["target_scene"],
            record["target_tile"][1],
            record["target_tile"][0],
            record["id"],
        )

    group_objects: list[dict[str, Any]] = []
    canonical_by_group: dict[tuple[str, int, int], dict[str, Any]] = {}
    for group_key, group in sorted(
        door_groups.items(),
        key=lambda item: (
            map_ids.index(next(
                map_id for map_id, room_id in room_ids.items()
                if room_id == item[0][0]
            )),
            item[0][2],
            item[0][1],
        ),
    ):
        path_matches = [
            record
            for record in group
            if any(
                (source_scene, record["target_scene"], record["target_tile"][0], record["target_tile"][1])
                in path_keys
                for source_scene in record["source_scenes"]
            )
        ]
        if path_matches:
            canonical = min(path_matches, key=preferred_transition)
            canonical_reason = "mainline-shortest-path"
        else:
            canonical = min(group, key=preferred_transition)
            canonical_reason = "preferred-scene"
        canonical_by_group[group_key] = canonical
        target_rooms = sorted({room_ids[record["target_map"]] for record in group})
        arrival_tiles = sorted(
            {
                (record["arrival_tile"][0], record["arrival_tile"][1])
                for record in group
            }
        )
        group_id = f"{group_key[0]}:door:{group_key[1]},{group_key[2]}"
        for record in group:
            record["door_group_id"] = group_id
            record["is_canonical"] = record is canonical
            record["canonical_reason"] = canonical_reason if record is canonical else None
        group_objects.append(
            {
                "id": group_id,
                "room": group_key[0],
                "tile": [group_key[1], group_key[2]],
                "direction": canonical["direction"],
                "transition_ids": sorted(record["id"] for record in group),
                "variant_count": len(group),
                "target_rooms": target_rooms,
                "ambiguous_target_rooms": len(target_rooms) > 1,
                "arrival_tiles": [list(tile) for tile in arrival_tiles],
                "canonical_transition_id": canonical["id"],
                "canonical_reason": canonical_reason,
            }
        )

    group_by_id = {group["id"]: group for group in group_objects}
    canonical_path_records = record_scene_path(
        (record for record in deduped if record["is_canonical"]),
        start_scene,
        target_scene,
    )
    canonical_scene_path = (
        None
        if canonical_path_records is None
        else [start_scene]
        + [int(record["target_scene"]) for record in canonical_path_records]
    )

    room_records: dict[str, dict[str, Any]] = {}
    for map_id in map_ids:
        room_id = room_ids[map_id]
        map_info = maps[map_id]
        map_scenes = sorted(scenes_by_map.get(map_id, []), key=lambda item: item["scene"])
        primary_scene = primary_scene_by_map.get(map_id)
        chapter, area, chapter_source = classify_room(
            primary_scene,
            map_id,
            len(map_scenes),
        )
        if map_scenes:
            atlas_id = int(map_scenes[0]["style"])
            atlas_source = "scene"
            atlas_confidence = 1.0
        else:
            atlas_id, atlas_confidence = infer_atlas_id(map_info, style_centroids)
            atlas_source = "inferred-from-tile-distribution"
        if 108 <= map_id <= 111:
            atlas_id = 2
            atlas_source = "timegate-range-style2"
            atlas_confidence = 1.0

        original_name, name_source = recover_room_name(map_scenes)
        existing = existing_rooms.get(room_id, {})
        if existing:
            name = str(existing.get("name") or original_name or f"Map {map_id}")
            name_source = "existing-game-data"
        else:
            name = original_name or f"Map {map_id}"
            if original_name is None:
                name_source = "fallback" if map_scenes else "unreferenced"

        safe = bool(existing.get("safe", False)) if existing else False
        prayer = bool(existing.get("prayer", False)) if existing else False
        if not existing and safe_room_from_name(name):
            safe = True
            prayer = True

        source_music: list[str] = []
        for scene in map_scenes:
            for music in scene.get("music", []):
                if music and music not in source_music:
                    source_music.append(music)
        if existing:
            if existing.get("music"):
                music = str(existing["music"])
                music_source = "existing-game-data"
            elif safe or prayer:
                music = "safe"
                music_source = "legacy-safe-room"
            elif existing.get("area") in LEGACY_AREA_TRACKS:
                music = LEGACY_AREA_TRACKS[str(existing["area"])]
                music_source = "legacy-area"
            else:
                music = AREA_TRACKS.get(area, "explore")
                music_source = "semantic-area-fallback"
        elif safe or prayer:
            music = "safe"
            music_source = "safe-room"
        else:
            music = ""
            for midi in source_music:
                if midi in MIDI_TRACKS:
                    music = MIDI_TRACKS[midi]
                    music_source = "original-midi"
                    break
            if not music:
                music = AREA_TRACKS.get(area, "explore")
                music_source = "semantic-area-fallback"

        if existing:
            audio_area = str(existing.get("area", AUDIO_AREAS.get(area, area)))
        else:
            audio_area = AUDIO_AREAS.get(area, area)

        spawn = centered_cell(map_info.largest, map_info.width, map_info.height)
        spawn_repair = None
        if spawn not in map_info.largest:
            spawn, spawn_repair = repair_tile(spawn, map_info)

        room_transitions = [
            record for record in deduped if record["source_map"] == map_id
        ]
        room_transitions.sort(
            key=lambda record: (
                record["source_door_tile"][1],
                record["source_door_tile"][0],
                record["target_scene"],
                record["target_tile"][1],
                record["target_tile"][0],
            )
        )
        room_groups = [
            group for group in group_objects if group["room"] == room_id
        ]

        exits: list[dict[str, Any]] = []
        for group in room_groups:
            canonical = next(
                record
                for record in room_transitions
                if record["id"] == group["canonical_transition_id"]
            )
            target_room = room_ids[canonical["target_map"]]
            target_name = str(
                existing_rooms.get(target_room, {}).get("name")
                or recover_room_name(scenes_by_map.get(canonical["target_map"], []))[0]
                or target_room
            )
            legacy_exit = None
            for raw_exit in existing.get("exits", []):
                if not isinstance(raw_exit, dict):
                    continue
                if str(raw_exit.get("room", "")) != target_room:
                    continue
                if str(raw_exit.get("direction", "")) == canonical["direction"]:
                    legacy_exit = raw_exit
                    break
                if legacy_exit is None:
                    legacy_exit = raw_exit
            exit_data: dict[str, Any] = {
                "room": target_room,
                "label": (
                    str(legacy_exit.get("label"))
                    if legacy_exit and legacy_exit.get("label")
                    else f"前往{target_name}"
                ),
                "direction": canonical["direction"],
                "tile": json_tile(canonical["source_door_tile"]),
                "spawn_tile": json_tile(
                    inner_spawn(
                        canonical["source_door_tile"],
                        map_info.largest,
                        map_info.width,
                        map_info.height,
                    )
                ),
                "target_tile": json_tile(canonical["target_tile"]),
                "arrival_tile": json_tile(canonical["arrival_tile"]),
                "target_scene": canonical["target_scene"],
                "source_scenes": canonical["source_scenes"],
                "transition_id": canonical["id"],
                "door_group_id": group["id"],
                "variant_count": group["variant_count"],
                "target_rooms": group["target_rooms"],
                "ambiguous_target_rooms": group["ambiguous_target_rooms"],
                "canonical_reason": group["canonical_reason"],
            }
            if legacy_exit:
                for key in ("requires", "lockedMessage"):
                    if key in legacy_exit:
                        exit_data[key] = legacy_exit[key]
            exits.append(exit_data)
        exits.sort(
            key=lambda exit_data: (
                DIRECTION_ORDER.index(exit_data["direction"]),
                exit_data["tile"][1],
                exit_data["tile"][0],
                exit_data["room"],
            )
        )

        room_record: dict[str, Any] = {
            "id": room_id,
            "source_map": map_id,
            "atlas_id": atlas_id,
            "atlas_id_source": atlas_source,
            "atlas_confidence": round(atlas_confidence, 4),
            "name": name,
            "name_source": name_source,
            "original_name": original_name,
            "chapter": chapter,
            "chapter_name": CHAPTERS[chapter],
            "chapter_source": chapter_source,
            "area": area,
            "audio_area": audio_area,
            "legacy_area": existing.get("area") if existing else None,
            "music": music,
            "music_source": music_source,
            "original_music": source_music,
            "source_scenes": [int(scene["scene"]) for scene in map_scenes],
            "primary_scene": primary_scene,
            "scene_count": len(map_scenes),
            "width": map_info.width,
            "height": map_info.height,
            "source_floor": map_info.floor,
            "walkable_tiles": sum(len(component) for component in map_info.components),
            "component_count": len(map_info.components),
            "largest_component_tiles": len(map_info.largest),
            "spawn_tile": json_tile(spawn),
            "spawn_repair": spawn_repair,
            "safe": safe,
            "prayer": prayer,
            "shop": bool(existing.get("shop", False)) if existing else False,
            "exits": exits,
            "transitions": [],
            "door_groups": room_groups,
        }
        if existing:
            for key in (
                "subtitle",
                "bg",
                "description",
                "danger",
                "search",
                "event",
                "encounters",
                "onEnter",
                "onEnterFlag",
                "world_map",
            ):
                if key == "world_map":
                    if "map" in existing:
                        room_record["world_map"] = existing["map"]
                elif key in existing:
                    room_record[key] = existing[key]
            if "map" in existing:
                room_record["world_map"] = existing["map"]
            if existing.get("exits"):
                room_record["legacy_exits"] = existing["exits"]
        else:
            room_record["subtitle"] = None
            room_record["bg"] = None
            room_record["description"] = None
            room_record["danger"] = 0.0
            room_record["search"] = None
            room_record["event"] = None
            room_record["encounters"] = []
            room_record["world_map"] = None

        for record in room_transitions:
            room_record["transitions"].append(
                {
                    "id": record["id"],
                    "source_scene": record["source_scene"],
                    "source_scenes": record["source_scenes"],
                    "source_scene_indices": record["source_scene_indices"],
                    "target_scene": record["target_scene"],
                    "target_room": room_ids[record["target_map"]],
                    "target_map": record["target_map"],
                    "target_tile": json_tile(record["target_tile"]),
                    "arrival_tile": json_tile(record["arrival_tile"]),
                    "arrival_repair": record["arrival_repair"],
                    "source_door_tile": json_tile(record["source_door_tile"]),
                    "source_door_raw_tile": record["source_door_raw_tile"],
                    "source_door_repair": record["source_door_repair"],
                    "direction": record["direction"],
                    "direction_id": record["direction_id"],
                    "direction_source": record["direction_source"],
                    "raw_directions": record["raw_directions"],
                    "raw_direction_names": record["raw_direction_names"],
                    "reciprocal_scope": record["reciprocal_scope"],
                    "reciprocal_transition_id": record["reciprocal_transition_id"],
                    "reciprocal_raw_tile": record["reciprocal_raw_tile"],
                    "door_group_id": record["door_group_id"],
                    "is_canonical": record["is_canonical"],
                    "canonical_reason": record["canonical_reason"],
                    "duplicate_count": record["duplicate_count"],
                }
            )

        room_records[room_id] = room_record

    reachable_room_ids = {
        room_ids[int(scene["map"])]
        for scene in scenes.values()
        if int(scene["scene"]) in reachable
    }
    unreachable_room_ids = sorted(set(room_records) - reachable_room_ids)
    unreachable_rooms: list[dict[str, Any]] = []
    for room_id in unreachable_room_ids:
        room = room_records[room_id]
        source_map = int(room["source_map"])
        if room["scene_count"] == 0:
            reason = (
                "No .sce file references this map file; there is no route entry point."
            )
        elif source_map == 3:
            reason = (
                "Scene 3 is never targeted by any scene transition from the "
                "start-reachable scene graph."
            )
        else:
            scene_ids = sorted(set(room["source_scenes"]) - reachable)
            reason = (
                "All source scenes are outside the start-reachable scene graph: "
                f"{scene_ids}."
            )
        unreachable_rooms.append(
            {
                "id": room_id,
                "source_map": source_map,
                "source_scenes": room["source_scenes"],
                "reason": reason,
            }
        )

    test_steps: list[dict[str, Any]] = []
    for source_scene, target_scene_id, target_x, target_y, raw_direction, index in path:
        key = (source_scene, target_scene_id, target_x, target_y)
        record = by_source_scene_and_target.get(key)
        if record is None:
            raise ValueError(f"test path edge is not represented: {key}")
        test_steps.append(
            {
                "from_scene": source_scene,
                "to_scene": target_scene_id,
                "source_map": int(scenes[source_scene]["map"]),
                "target_map": int(scenes[target_scene_id]["map"]),
                "from_room": room_ids[int(scenes[source_scene]["map"])],
                "to_room": room_ids[int(scenes[target_scene_id]["map"])],
                "source_transition_index": index,
                "target_tile": [target_x, target_y],
                "arrival_tile": json_tile(record["arrival_tile"]),
                "source_door_tile": json_tile(record["source_door_tile"]),
                "direction": record["direction"],
                "raw_direction": raw_direction,
                "reciprocal_scope": record["reciprocal_scope"],
                "transition_id": record["id"],
                "is_canonical": bool(record["is_canonical"]),
                "door_group_id": record["door_group_id"],
                "canonical_transition_id": group_by_id[
                    record["door_group_id"]
                ]["canonical_transition_id"],
            }
        )

    scene_path_ids = [start_scene] + [edge[1] for edge in path]
    full_room_path = [
        room_ids[int(scenes[scene_id]["map"])]
        for scene_id in scene_path_ids
    ]
    condensed_room_path: list[str] = []
    for room_id in full_room_path:
        if not condensed_room_path or condensed_room_path[-1] != room_id:
            condensed_room_path.append(room_id)
    unique_room_path = first_occurrence(full_room_path)
    noncanonical_path_steps = [
        step for step in test_steps if not step["is_canonical"]
    ]
    canonical_room_path = (
        None
        if canonical_scene_path is None
        else [
            room_ids[int(scenes[scene_id]["map"])]
            for scene_id in canonical_scene_path
        ]
    )

    unreachable_scene_ids = sorted(set(scenes) - reachable)
    unreachable_scenes: list[dict[str, Any]] = []
    for scene_id in unreachable_scene_ids:
        incoming = sum(
            1
            for source in scenes.values()
            for transition in source["transitions"]
            if transition[0] == scene_id
        )
        reason = (
            "No incoming transition from the start-reachable scene graph."
            if incoming == 0
            else "Incoming transitions are only from other unreachable scenes."
        )
        unreachable_scenes.append(
            {
                "scene": scene_id,
                "map": int(scenes[scene_id]["map"]),
                "incoming": incoming,
                "reason": reason,
            }
        )

    all_room_ids = set(room_records)
    represented_raw_edges: set[tuple[int, int, int, int, int]] = set()
    for record in deduped:
        for source_scene in record["source_scenes"]:
            represented_raw_edges.add(
                (
                    source_scene,
                    record["target_scene"],
                    record["target_tile"][0],
                    record["target_tile"][1],
                    1,
                )
            )
    expected_raw_edges = {
        (
            edge["source_scene"],
            edge["target_scene"],
            edge["target_tile"][0],
            edge["target_tile"][1],
            1,
        )
        for edge in raw_edges
    }

    missing_target_rooms: list[dict[str, Any]] = []
    for record in deduped:
        target_room = room_ids[record["target_map"]]
        if target_room not in all_room_ids:
            missing_target_rooms.append(
                {
                    "transition_id": record["id"],
                    "target_map": record["target_map"],
                }
            )

    disconnected_exits: list[dict[str, Any]] = []
    for room_id, room in room_records.items():
        map_info = maps[int(room["source_map"])]
        for exit_data in room["exits"]:
            if tuple(exit_data["tile"]) not in map_info.largest:
                disconnected_exits.append(
                    {
                        "room": room_id,
                        "tile": exit_data["tile"],
                        "target_room": exit_data["room"],
                    }
                )
            if tuple(exit_data["spawn_tile"]) not in map_info.largest:
                disconnected_exits.append(
                    {
                        "room": room_id,
                        "tile": exit_data["spawn_tile"],
                        "kind": "spawn_tile",
                        "target_room": exit_data["room"],
                    }
                )
    for record in deduped:
        if tuple(record["source_door_tile"]) not in maps[record["source_map"]].largest:
            disconnected_exits.append(
                {
                    "transition_id": record["id"],
                    "kind": "source_door_tile",
                    "room": room_ids[record["source_map"]],
                    "tile": json_tile(record["source_door_tile"]),
                }
            )
        if tuple(record["arrival_tile"]) not in maps[record["target_map"]].largest:
            disconnected_exits.append(
                {
                    "transition_id": record["id"],
                    "kind": "arrival_tile",
                    "room": room_ids[record["target_map"]],
                    "tile": json_tile(record["arrival_tile"]),
                }
            )

    physical_exits = sum(len(room["exits"]) for room in room_records.values())
    ambiguous_groups = [
        group for group in group_objects if group["ambiguous_target_rooms"]
    ]
    reciprocal_transition_count = (
        reciprocal_counts["exact-scene"] + reciprocal_counts["map-room"]
    )

    map_coverage = {
        "required_map_ids": map_ids,
        "covered_map_ids": sorted(int(room["source_map"]) for room in room_records.values()),
        "scene_referenced_map_ids": sorted(scenes_by_map),
        "unreferenced_map_ids": sorted(set(map_ids) - set(scenes_by_map)),
        "scene_target_map_ids": sorted(
            {
                int(scenes[transition[0]]["map"])
                for scene in scenes.values()
                for transition in scene["transitions"]
            }
        ),
        "scene_maps_not_targeted_by_any_scene": sorted(
            set(scenes_by_map)
            - {
                int(scenes[transition[0]]["map"])
                for scene in scenes.values()
                for transition in scene["transitions"]
            }
        ),
        "missing_rooms": sorted(set(map_ids) - set(int(room["source_map"]) for room in room_records.values())),
        "coverage": f"{len(room_records)}/{len(map_ids)}",
    }

    anomalies: list[dict[str, Any]] = []
    if map_coverage["unreferenced_map_ids"]:
        anomalies.append(
            {
                "code": "unreferenced-maps",
                "severity": "warning",
                "message": (
                    "These map files have no .sce reference and therefore no "
                    "original-route entry point."
                ),
                "map_ids": map_coverage["unreferenced_map_ids"],
            }
        )
    if map_coverage["scene_maps_not_targeted_by_any_scene"]:
        anomalies.append(
            {
                "code": "orphan-scene-map",
                "severity": "warning",
                "message": (
                    "Map 3 is reached only by scene 3, but no scene transition "
                    "targets scene 3 from the start-reachable graph."
                ),
                "map_ids": map_coverage["scene_maps_not_targeted_by_any_scene"],
            }
        )
    if ambiguous_groups:
        anomalies.append(
            {
                "code": "ambiguous-collapsed-doors",
                "severity": "warning",
                "message": (
                    "Collapsing scene variants that share a map produces multiple "
                    "logical targets on the same physical door. Every variant is "
                    "retained in transitions; one canonical exit is provided for "
                    "the current room engine."
                ),
                "door_group_ids": [group["id"] for group in ambiguous_groups],
                "count": len(ambiguous_groups),
            }
        )
    anomalies.append(
        {
            "code": "component-repairs",
            "severity": "info",
            "message": (
                "Original target/doorway coordinates often sit in smaller walkable "
                "islands. Tiles were repaired to the nearest largest-component cell."
            ),
            "arrival_repairs": len(arrival_repairs),
            "source_door_repairs": len(source_door_repairs),
        }
    )
    anomalies.append(
        {
            "code": "scene-vs-map-numbering",
            "severity": "info",
            "message": (
                "The source material uses scene IDs 101-115 for variants/time-gate "
                "content, while original/mapdata only contains map files 101-111. "
                "Map 70-74 are time-gate maps reached by scenes 108-115, not final-maze "
                "maps; final-maze scenes reuse maps 60-66."
            ),
        }
    )
    if 4 in map_ids and "throne-hall" in room_records:
        anomalies.append(
            {
                "code": "legacy-map4-collision",
                "severity": "info",
                "message": (
                    "The existing room map assigns map 4 to throne-hall, while the "
                    "original scene 4 is a graveyard/transition scene. The existing "
                    "room ID and curated game fields are preserved as instructed."
                ),
            }
        )

    scene_room_map = {
        str(scene_id): room_ids[int(scene["map"])]
        for scene_id, scene in sorted(scenes.items())
    }
    map_room_map = {
        str(map_id): room_ids[map_id]
        for map_id in map_ids
    }

    summary = {
        "map_files": len(map_ids),
        "map_coverage": map_coverage["coverage"],
        "room_count": len(room_records),
        "existing_room_count": len(existing_room_maps),
        "new_room_count": len(room_records) - len(existing_room_maps),
        "scene_count": len(scenes),
        "scene_referenced_map_count": len(scenes_by_map),
        "unreferenced_map_count": len(map_coverage["unreferenced_map_ids"]),
        "raw_scene_transition_count": len(raw_edges),
        "deduped_transition_count": len(deduped),
        "duplicate_scene_transition_count": len(raw_edges) - len(deduped),
        "physical_exit_count": physical_exits,
        "door_group_count": len(group_objects),
        "ambiguous_door_group_count": len(ambiguous_groups),
        "reciprocal_transition_count": reciprocal_transition_count,
        "reciprocal_exact_scene_count": reciprocal_counts["exact-scene"],
        "reciprocal_map_room_count": reciprocal_counts["map-room"],
        "fallback_transition_count": len(fallback_transitions),
        "arrival_repair_count": len(arrival_repairs),
        "source_door_repair_count": len(source_door_repairs),
        "disconnected_exit_count": len(disconnected_exits),
        "disconnected_exits": disconnected_exits,
        "unreachable_room_count": len(unreachable_rooms),
        "unreachable_rooms": unreachable_rooms,
        "unreachable_scene_count": len(unreachable_scenes),
        "unreachable_scenes": unreachable_scenes,
        "reachable_room_count": len(reachable_room_ids & set(room_records)),
        "reachable_scene_count": len(reachable),
        "safe_room_ids": sorted(
            room_id for room_id, room in room_records.items() if room["safe"]
        ),
        "prayer_room_ids": sorted(
            room_id for room_id, room in room_records.items() if room["prayer"]
        ),
        "shop_room_ids": sorted(
            room_id for room_id, room in room_records.items() if room["shop"]
        ),
        "test_path": {
            "start_scene": start_scene,
            "target_scene": target_scene,
            "start_room": room_ids[1],
            "target_room": room_ids[int(scenes[target_scene]["map"])],
            "scene_path": scene_path_ids,
            "room_path": condensed_room_path,
            "full_room_path": full_room_path,
            "condensed_room_path": condensed_room_path,
            "unique_room_path": unique_room_path,
            "all_steps_canonical": all(
                step["is_canonical"] for step in test_steps
            ),
            "noncanonical_path_steps": noncanonical_path_steps,
            "canonical_path_found": canonical_scene_path is not None,
            "canonical_scene_path": canonical_scene_path,
            "canonical_room_path": canonical_room_path,
            "steps": test_steps,
        },
        "missing_target_rooms": missing_target_rooms,
        "missing_represented_raw_edges": sorted(expected_raw_edges - represented_raw_edges),
        "unrepresented_raw_edge_count": len(expected_raw_edges - represented_raw_edges),
    }

    plan = {
        "schema_version": 1,
        "generator": "scripts/build_original_route.py",
        "source": {
            "scenes": "analysis/original-scenes.json",
            "scene_scripts": "original/scene/*.sce",
            "map_files": "original/mapdata/*.map",
            "existing_game_data": "godot/data/game_data.json",
            "map_builder": "scripts/build_godot_maps.py",
        },
        "summary": summary,
        "map_coverage": map_coverage,
        "map_room_map": map_room_map,
        "scene_room_map": scene_room_map,
        "anomalies": anomalies,
        "room_order": [room_id for room_id in (room_ids[map_id] for map_id in map_ids)],
        "rooms": room_records,
        "validation": {
            "errors": [],
            "warnings": [
                anomaly["message"]
                for anomaly in anomalies
                if anomaly["severity"] == "warning"
            ],
        },
    }

    validation_errors = validate_plan(plan, maps, scenes, room_ids, raw_edges)
    plan["validation"]["errors"] = validation_errors
    plan["validation"]["ok"] = not validation_errors
    plan["summary"]["validation_ok"] = not validation_errors
    return plan, {
        "arrival_repairs": arrival_repairs,
        "source_door_repairs": source_door_repairs,
        "fallback_transitions": fallback_transitions,
        "ambiguous_groups": ambiguous_groups,
        "group_objects": group_objects,
        "unreachable_scenes": unreachable_scenes,
        "maps": maps,
        "scenes": scenes,
    }


def validate_plan(
    plan: dict[str, Any],
    maps: dict[int, MapInfo],
    scenes: dict[int, dict[str, Any]],
    room_ids: dict[int, str],
    raw_edges: list[dict[str, Any]],
) -> list[str]:
    errors: list[str] = []
    rooms = plan["rooms"]
    summary = plan["summary"]
    map_coverage = plan["map_coverage"]

    if len(rooms) != len(maps):
        errors.append(f"room count {len(rooms)} does not match map count {len(maps)}")
    if len({int(room["source_map"]) for room in rooms.values()}) != len(maps):
        errors.append("room source_map coverage is not one-to-one")
    if map_coverage["missing_rooms"]:
        errors.append(f"missing room maps: {map_coverage['missing_rooms']}")
    if summary["unrepresented_raw_edge_count"] != 0:
        errors.append(
            f"unrepresented raw scene edges: {summary['unrepresented_raw_edge_count']}"
        )
    if summary["missing_target_rooms"]:
        errors.append("some transitions target missing rooms")
    expected_scene_room_map = {
        str(scene_id): room_ids[int(scene["map"])]
        for scene_id, scene in sorted(scenes.items())
    }
    if plan.get("scene_room_map") != expected_scene_room_map:
        errors.append("scene_room_map does not cover every scene correctly")
    expected_map_room_map = {
        str(map_id): room_ids[map_id]
        for map_id in sorted(maps)
    }
    if plan.get("map_room_map") != expected_map_room_map:
        errors.append("map_room_map does not cover every map correctly")

    for room_id, room in rooms.items():
        map_info = maps[int(room["source_map"])]
        if room["id"] != room_id:
            errors.append(f"{room_id}: id field mismatch")
        if room["width"] != map_info.width or room["height"] != map_info.height:
            errors.append(f"{room_id}: dimensions do not match map file")
        if room["atlas_id"] not in {1, 2, 3, 4, 5}:
            errors.append(f"{room_id}: invalid atlas_id")
        if tuple(room["spawn_tile"]) not in map_info.largest:
            errors.append(f"{room_id}: spawn_tile is not on the largest component")
        for exit_data in room["exits"]:
            if tuple(exit_data["tile"]) not in map_info.largest:
                errors.append(f"{room_id}: exit tile {exit_data['tile']} is disconnected")
            if tuple(exit_data["spawn_tile"]) not in map_info.largest:
                errors.append(f"{room_id}: exit spawn_tile {exit_data['spawn_tile']} is disconnected")
            target_room = rooms.get(str(exit_data["room"]))
            if target_room is None:
                errors.append(f"{room_id}: exit targets missing room {exit_data['room']}")
                continue
            target_map = maps[int(target_room["source_map"])]
            if tuple(exit_data["arrival_tile"]) not in target_map.largest:
                errors.append(
                    f"{room_id}: arrival_tile {exit_data['arrival_tile']} "
                    f"is not on the target room's largest component"
                )
        for transition in room["transitions"]:
            if tuple(transition["source_door_tile"]) not in map_info.largest:
                errors.append(f"{room_id}: transition source door is disconnected")
            target_room = rooms.get(str(transition["target_room"]))
            if target_room is None:
                errors.append(f"{room_id}: transition targets missing room")
                continue
            target_map = maps[int(target_room["source_map"])]
            if tuple(transition["arrival_tile"]) not in target_map.largest:
                errors.append(f"{room_id}: transition arrival is disconnected")

    test_path = summary["test_path"]
    for step in test_path["steps"]:
        source_room = rooms.get(str(step["from_room"]))
        target_room = rooms.get(str(step["to_room"]))
        if source_room is None or target_room is None:
            errors.append(
                f"{step['transition_id']}: test path references a missing room"
            )
            continue
        source_map_id = int(step["source_map"])
        target_map_id = int(step["target_map"])
        if int(source_room["source_map"]) != source_map_id:
            errors.append(
                f"{step['transition_id']}: source_map does not match source room"
            )
        if int(target_room["source_map"]) != target_map_id:
            errors.append(
                f"{step['transition_id']}: target_map does not match target room"
            )
        if tuple(step["source_door_tile"]) not in maps[source_map_id].largest:
            errors.append(
                f"{step['transition_id']}: logical path source door "
                "is not on the largest component"
            )
        if tuple(step["arrival_tile"]) not in maps[target_map_id].largest:
            errors.append(
                f"{step['transition_id']}: logical path arrival "
                "is not on the largest component"
            )

    actual_all_canonical = all(
        step["is_canonical"] for step in test_path["steps"]
    )
    if bool(test_path["all_steps_canonical"]) != actual_all_canonical:
        errors.append("all_steps_canonical does not match the logical path steps")
    unique_path = test_path["unique_room_path"]
    if len(unique_path) != len(set(unique_path)):
        errors.append("unique_room_path contains repeated rooms")

    if summary["disconnected_exit_count"] != 0:
        errors.append(
            f"{summary['disconnected_exit_count']} disconnected exits remain after repair"
        )
    return errors


def build_report(
    plan: dict[str, Any],
    extras: dict[str, Any],
) -> str:
    summary = plan["summary"]
    ambiguous = extras["ambiguous_groups"]
    repair_samples = extras["source_door_repairs"] + extras["arrival_repairs"]
    repair_samples.sort(
        key=lambda item: item.get("manhattan_distance", 0),
        reverse=True,
    )
    lines: list[str] = [
        "# Original Route Plan",
        "",
        "## Coverage",
        "",
        f"- Maps: `{summary['map_files']}` files, `{summary['room_count']}` rooms, coverage `{summary['map_coverage']}`.",
        f"- Scenes: `{summary['scene_count']}` parsed scenes, `{summary['scene_referenced_map_count']}` referenced maps, `{summary['unreferenced_map_count']}` unreferenced map files.",
        f"- Lookup tables: `scene_room_map` covers all `{summary['scene_count']}` scenes; `map_room_map` covers all `{summary['map_files']}` maps.",
        f"- Existing rooms preserved: `{summary['existing_room_count']}`; new map rooms: `{summary['new_room_count']}`.",
        f"- Original scene transitions: `{summary['raw_scene_transition_count']}`; after required scene/map/tile dedupe: `{summary['deduped_transition_count']}`.",
        f"- Physical doors/canonical exits: `{summary['physical_exit_count']}`; reciprocal source doors: `{summary['reciprocal_transition_count']}` "
        f"(`{summary['reciprocal_exact_scene_count']}` exact scene, `{summary['reciprocal_map_room_count']}` map-room); fallbacks: `{summary['fallback_transition_count']}`.",
        f"- Reachable rooms from scene 1 / map 1: `{summary['reachable_room_count']}`; unreachable rooms: `{summary['unreachable_room_count']}`.",
        f"- Component repairs: `{summary['source_door_repair_count']}` source doors and `{summary['arrival_repair_count']}` arrivals; disconnected exits after repair: `{summary['disconnected_exit_count']}`.",
        f"- Validation: `{'OK' if plan['validation']['ok'] else 'FAILED'}`; unrepresented raw scene edges: `{summary['unrepresented_raw_edge_count']}`.",
        "",
        "## Unreachable Rooms",
        "",
    ]
    if summary["unreachable_rooms"]:
        for item in summary["unreachable_rooms"]:
            lines.append(f"- `{item['id']}` (map {item['source_map']}): {item['reason']}")
    else:
        lines.append("- None.")
    lines.extend(["", "## Test Path To Ending", ""])
    test_path = summary["test_path"]
    lines.append(
        f"- Logical scene path ({len(test_path['scene_path'])}): "
        f"`{' -> '.join(str(value) for value in test_path['scene_path'])}`"
    )
    lines.append(
        f"- Full room path ({len(test_path['full_room_path'])}): "
        f"`{' -> '.join(test_path['full_room_path'])}`"
    )
    lines.append(
        f"- Condensed room path ({len(test_path['condensed_room_path'])}): "
        f"`{' -> '.join(test_path['condensed_room_path'])}`"
    )
    lines.append(
        f"- Unique room sequence (first occurrence, {len(test_path['unique_room_path'])}): "
        f"`{' -> '.join(test_path['unique_room_path'])}`"
    )
    lines.append(
        f"- All logical path steps use canonical exits: "
        f"`{test_path['all_steps_canonical']}`."
    )
    if test_path["noncanonical_path_steps"]:
        for step in test_path["noncanonical_path_steps"]:
            lines.append(
                f"- Noncanonical logical step `{step['transition_id']}` "
                f"(`scene {step['from_scene']} -> scene {step['to_scene']}`): "
                f"door group `{step['door_group_id']}` selects canonical "
                f"`{step['canonical_transition_id']}`; the logical transition remains "
                "in `transitions` for scene-state fidelity."
            )
    if test_path["canonical_path_found"]:
        lines.append(
            f"- Canonical-only scene path: "
            f"`{' -> '.join(str(value) for value in test_path['canonical_scene_path'])}`."
        )
    else:
        lines.append(
            "- Canonical-only scene route to ending: `none`. The canonical "
            "physical-door projection cannot preserve every final-maze scene-state "
            "target, so the logical route necessarily contains the noncanonical "
            "step(s) listed above."
        )
    lines.extend(["", "## Anomalies", ""])
    for anomaly in plan["anomalies"]:
        lines.append(f"- **{anomaly['code']}**: {anomaly['message']}")
    if ambiguous:
        lines.append(
            f"- `{len(ambiguous)}` collapsed physical doors have more than one logical target room. "
            "See `summary.ambiguous_door_group_count` and the room `door_groups` for variants."
        )
        for group in ambiguous:
            lines.append(
                f"  - `{group['id']}` -> {', '.join(group['target_rooms'])} "
                f"({group['variant_count']} variants; canonical "
                f"`{group['canonical_transition_id']}`)"
            )
    if repair_samples:
        lines.extend(["", "### Largest-Component Repairs", ""])
        for item in repair_samples[:12]:
            lines.append(
                f"- `{item.get('transition_id', item.get('source_map', ''))}`: "
                f"{item['raw']} -> {item['repaired']} (distance {item['manhattan_distance']}, "
                f"raw walkable={item['raw_walkable']})"
            )
        if len(repair_samples) > 12:
            lines.append(f"- ... {len(repair_samples) - 12} more in `route-plan.json`.")
    lines.extend(
        [
            "",
            "## Merge Recommendation",
            "",
            "1. Merge `rooms` from `analysis/route-plan.json` into `godot/data/game_data.json`; all 78 room IDs are deterministic and the 26 existing IDs are retained.",
            "2. Use each room's `exits` array for the current exploration engine. It contains one canonical exit per physical door and preserves legacy labels/requirements where a matching existing exit exists.",
            "3. Replace the hard-coded 26-entry `ROOM_MAPS` literal in `scripts/build_godot_maps.py` with a mapping built from every route-plan room: `{room['id']: (room['source_map'], room['atlas_id'])}`. The plan's `map_room_map` and `scene_room_map` are the authoritative lookup tables.",
            "4. In `build_room`, replace the `pick_exit_cell` and `inner_spawn` calls with the supplied `exit['tile']` and `exit['spawn_tile']` after a largest-component check. Preserve `target_tile`, `arrival_tile`, and `door_group_id` in `rooms_walk.json` so the runtime can target the exact door and retain ambiguity metadata.",
            "5. For the 26 existing rooms, keep `legacy_area` as the `game_data` UI area unless the area definitions are expanded. For new rooms, add area definitions for `audio_area` (or map `variants` to `arcane`) and use the supplied `music` track IDs.",
            "6. Update `prayerRooms` from `summary.prayer_room_ids`; carry `search`, `event`, `shop`, `safe`, `prayer`, `encounters`, and `onEnter` fields only for rooms where they appear.",
            "7. The current Godot reciprocal-arrival helper can pick the wrong spawn when two rooms have multiple physical doors. Prefer the chosen exit's `arrival_tile` (falling back to the reciprocal spawn) when the runtime is updated; the plan includes both values.",
            "8. Keep all `transitions` for final-maze scene-state fidelity. `summary.test_path` contains a noncanonical logical step (`t160:m060:s064->s075:9,16`) and no canonical-only scene route reaches the ending; the canonical `exits` are therefore a current-engine fallback, not a replacement for stateful maze transitions.",
            "9. Treat `orig-101` through `orig-111` and `orig-3` as unreachable in the original route plan; they are retained as rooms/assets but must not be wired as normal start-reachable doors.",
            "",
            "Regenerate and validate with:",
            "",
            "```powershell",
            "python scripts/build_original_route.py",
            "```",
            "",
        ]
    )
    return "\n".join(lines)


def main() -> int:
    parser = argparse.ArgumentParser(description="Build the original map-room route plan.")
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT)
    parser.add_argument("--report", type=Path, default=DEFAULT_REPORT)
    parser.add_argument("--log", type=Path, default=DEFAULT_LOG)
    args = parser.parse_args()

    plan, extras = build_plan()
    report = build_report(plan, extras)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(
        json.dumps(plan, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    args.report.write_text(report + "\n", encoding="utf-8")

    summary = plan["summary"]
    log_lines = [
        "original route build",
        f"maps={summary['map_coverage']} rooms={summary['room_count']}",
        f"scenes={summary['scene_count']} raw_transitions={summary['raw_scene_transition_count']} deduped={summary['deduped_transition_count']}",
        f"physical_exits={summary['physical_exit_count']} reciprocal={summary['reciprocal_transition_count']} fallback={summary['fallback_transition_count']}",
        f"reachable_rooms={summary['reachable_room_count']} unreachable_rooms={summary['unreachable_room_count']}",
        f"arrival_repairs={summary['arrival_repair_count']} source_door_repairs={summary['source_door_repair_count']}",
        f"disconnected_exits={summary['disconnected_exit_count']} validation={'ok' if plan['validation']['ok'] else 'failed'}",
    ]
    if plan["validation"]["errors"]:
        log_lines.append("errors:")
        log_lines.extend(f"  {error}" for error in plan["validation"]["errors"])
    args.log.write_text("\n".join(log_lines) + "\n", encoding="utf-8")

    print("\n".join(log_lines))
    return 0 if plan["validation"]["ok"] else 1


if __name__ == "__main__":
    sys.exit(main())
