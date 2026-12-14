#!/usr/bin/env python3
"""Cross-check traced walking doors against the original scene dump, not room copies."""

from __future__ import annotations

import json
from pathlib import Path
from typing import Any

from normalize_room_portals import distance, main_floor, tile_of, trigger_tiles

ROOT = Path(__file__).resolve().parents[1]
SNAPSHOT = ROOT / "reference" / "scene-events.json"

# These used to be absent or routed to the wrong map in the remake. Treat a
# removed binding as an error, not as a reduction in the sample denominator.
REQUIRED_REFS = {
    6: ("hotspot:1:0",),
    8: ("hotspot:2:0", "hotspot:3:0", "hotspot:4:0", "hotspot:5:1",
        "hotspot:5:5", "hotspot:5:8"),
    9: ("hotspot:1:0", "hotspot:2:0", "hotspot:3:0"),
    10: ("hotspot:3:0",),
    11: ("hotspot:0:0",),
    12: ("hotspot:0:0",),
    13: ("hotspot:0:0",),
    14: ("hotspot:0:0",),
    15: ("hotspot:0:0",),
    16: ("hotspot:0:0", "hotspot:1:0"),
    17: ("hotspot:0:0",),
    22: ("hotspot:1:0",),
    23: ("hotspot:0:0",),
    24: ("hotspot:1:0",),
    25: ("hotspot:0:0",),
    28: ("hotspot:1:0", "hotspot:2:0"),
    29: ("hotspot:0:0",),
    30: ("hotspot:0:0", "hotspot:1:0"),
    31: ("hotspot:0:0",),
    32: ("hotspot:0:0",),
    42: ("hotspot:1:0", "hotspot:8:0"),
    43: ("hotspot:0:0", "hotspot:1:0"),
    44: ("hotspot:0:0", "hotspot:2:0"),
    52: ("hotspot:1:0",),
    53: ("hotspot:0:0",),
    66: ("hotspot:3:0",),
    76: ("hotspot:1:0",),
    77: ("hotspot:0:0",),
    101: ("hotspot:0:0",),
    104: ("hotspot:0:0",),
    106: ("hotspot:0:0",),
    114: ("hotspot:0:0",),
    115: ("hotspot:0:0",),
}

# These are not automatic walking exits. Do not manufacture return doors.
SCRIPTED_REFS = {
    (29, "sprite:0:4"): "选择传送至炼金室",
    (31, "sprite:2:20"): "救援完成后前往忆之小屋",
    (31, "sprite:5:16"): "服务选项选择传送",
    (32, "sprite:2:17"): "服务选项选择传送",
    (53, "sprite:2:17"): "绿精灵传送至忆之小屋，北门返回地下墓穴一层",
}

# Exact deviations where the threshold is culled by the current artwork/mask.
# A future remaster of those two maps should fix the real art and remove this.
PROJECTED_THRESHOLDS = {
    (10, "hotspot:5:0"): ((39, 11), "东廊末端可走格止于第 39 列，原热点在第 47 列"),
    (25, "hotspot:1:0"): ((18, 7), "北壁原热点被遮挡，入口落在藏书馆北侧可达格"),
}


def validate_source_portals(
    rooms: dict[str, Any],
    snapshot: Path = SNAPSHOT,
) -> tuple[list[str], dict[str, int]]:
    source = json.loads(snapshot.read_text(encoding="utf-8"))
    by_scene = {scene["scene"]: scene for scene in source["scenes"]}
    refs = {
        (scene_id, command["command_ref"]): command
        for scene_id, scene in by_scene.items()
        for command in scene.get("transitions", [])
    }
    scene_rooms = {
        scene: room_id
        for room_id, room in rooms.items()
        for scene in room.get("source_scenes", [])
    }
    floors = {room_id: main_floor(room) for room_id, room in rooms.items()}
    trigger_cells = {room_id: trigger_tiles(room) for room_id, room in rooms.items()}
    problems: list[str] = []
    checked: set[tuple[int, str]] = set()
    for room_id, room in rooms.items():
        for doorway in room["exits"]:
            tile = tile_of(doorway.get("tile"))
            for link in (doorway, *doorway.get("originalRoutes", [])):
                ref = link.get("originalCommand")
                if not ref:
                    continue
                scene_id = link.get("originalSourceScene")
                source_key = (scene_id, ref)
                original = refs.get(source_key)
                if original is None:
                    problems.append(f"{room_id}: source transition {source_key} does not exist")
                    continue
                checked.add(source_key)
                target = link.get("room")
                target_scene = original["target_scene"]
                if scene_rooms.get(scene_id) != room_id or scene_rooms.get(target_scene) != target:
                    problems.append(f"{room_id}: {source_key} does not walk to {target!r} in snapshot")
                if link.get("originalTargetScene") != target_scene:
                    problems.append(f"{room_id}: {source_key} target scene must be {target_scene}")
                if link.get("guards", []) != original.get("guards", []):
                    problems.append(f"{room_id}: {source_key} guard order differs from snapshot")
                hotspot = original["source"]
                coords = [tuple(coord) for coord in hotspot.get("coords") or []]
                if hotspot["kind"] != "hotspot" or not coords:
                    problems.append(f"{room_id}: {source_key} is scripted, not a floor hotspot")
                    continue
                if source_key in PROJECTED_THRESHOLDS:
                    expected, _ = PROJECTED_THRESHOLDS[source_key]
                    if tile != expected:
                        problems.append(f"{room_id}: {source_key} moved from documented projection {expected}")
                elif tile is None or min(distance(tile, original_tile) for original_tile in coords) > 1:
                    problems.append(f"{room_id}: {source_key} door {tile} is not at original threshold {coords}")
                arrival = tile_of(link.get("arrival_tile"))
                if target not in floors or arrival not in floors[target] or arrival in trigger_cells[target]:
                    problems.append(f"{room_id}: {source_key} arrival {arrival} is not a safe interior tile")
    required = {(scene, ref) for scene, commands in REQUIRED_REFS.items() for ref in commands}
    for source_key in sorted(required - checked):
        problems.append(f"required original walk portal missing: {source_key}")
    for source_key, reason in SCRIPTED_REFS.items():
        original = refs.get(source_key)
        if original is None or original["source"]["kind"] not in ("entry", "sprite"):
            problems.append(f"scripted exception {source_key} ({reason}) has changed in the source")
        if source_key in checked:
            problems.append(f"scripted exception {source_key} ({reason}) became a walking door")
    return problems, {
        "traced": len(checked),
        "snapshot": len(refs),
        "required": len(required),
        "scripted": len(SCRIPTED_REFS),
        "projections": len(PROJECTED_THRESHOLDS),
    }


if __name__ == "__main__":
    rooms = json.loads((ROOT / "godot" / "data" / "rooms_walk.json").read_text())["rooms"]
    errors, counts = validate_source_portals(rooms)
    for error in errors:
        print(error)
    print("ORIGINAL PORTALS " + ("FAILED" if errors else "OK"), counts)
    raise SystemExit(bool(errors))
