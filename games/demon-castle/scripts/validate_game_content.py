from __future__ import annotations

import argparse
import json
from collections import deque
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[1]
GODOT = ROOT / "godot"
DATA_PATH = GODOT / "data" / "game_data.json"
WALK_PATH = GODOT / "data" / "rooms_walk.json"
AUDIO_MANIFEST_PATH = GODOT / "assets" / "audio" / "audio_manifest.json"
START_ROOM = "gate-approach"
REQUIRED_TARGETS = ("orig-38", "orig-55", "orig-66", "library-seal")
EXPECTED_BOSS_EVENTS = {
    "library-seal": "iceApostle",
    "orig-38": "fireApostle",
    "orig-55": "williamFallen",
    "orig-66": "dracula",
}
SEMANTIC_TRACK_IDS = {
    "title",
    "battle",
    "boss",
    "victory",
    "battle_alt",
    "gate",
    "time_gate",
    "sorrow",
    "clocktower",
    "catacomb",
    "safe",
    "sanctuary",
    "explore",
    "final_maze",
    "graveyard",
    "dracula",
    "ending",
    "intro",
    "prologue",
}


class Report:
    def __init__(self) -> None:
        self.errors: list[str] = []
        self.warnings: list[str] = []
        self.info: list[str] = []

    def error(self, message: str) -> None:
        self.errors.append(message)

    def warn(self, message: str) -> None:
        self.warnings.append(message)

    def note(self, message: str) -> None:
        self.info.append(message)


def load_json(path: Path) -> dict[str, Any]:
    with path.open("r", encoding="utf-8") as handle:
        payload = json.load(handle)
    if not isinstance(payload, dict):
        raise ValueError(f"{path} must contain a JSON object")
    return payload


def res_path(value: str) -> Path | None:
    if not isinstance(value, str) or not value.startswith("res://"):
        return None
    return GODOT / value.removeprefix("res://")


def is_walkable(room: dict[str, Any], tile: tuple[int, int]) -> bool:
    width = int(room.get("width", 0))
    height = int(room.get("height", 0))
    x, y = tile
    if x < 0 or y < 0 or x >= width or y >= height:
        return False
    solid = room.get("solid", [])
    if not isinstance(solid, list) or y >= len(solid):
        return False
    row = str(solid[y])
    return x < len(row) and row[x] != "1"


def tile_pair(value: Any) -> tuple[int, int] | None:
    if not isinstance(value, list) or len(value) < 2:
        return None
    try:
        return int(value[0]), int(value[1])
    except (TypeError, ValueError):
        return None


def largest_walkable_component(room: dict[str, Any]) -> set[tuple[int, int]]:
    width = int(room.get("width", 0))
    height = int(room.get("height", 0))
    seen: set[tuple[int, int]] = set()
    best: set[tuple[int, int]] = set()
    for y in range(height):
        for x in range(width):
            start = (x, y)
            if start in seen or not is_walkable(room, start):
                continue
            component: set[tuple[int, int]] = set()
            queue: deque[tuple[int, int]] = deque([start])
            seen.add(start)
            while queue:
                current = queue.popleft()
                component.add(current)
                cx, cy = current
                for nx, ny in ((cx + 1, cy), (cx - 1, cy), (cx, cy + 1), (cx, cy - 1)):
                    neighbor = (nx, ny)
                    if neighbor in seen or not is_walkable(room, neighbor):
                        continue
                    seen.add(neighbor)
                    queue.append(neighbor)
            if len(component) > len(best):
                best = component
    return best


def audio_ids(manifest: dict[str, Any]) -> set[str]:
    result: set[str] = set()
    for group in ("music", "sfx"):
        entries = manifest.get(group, {})
        if isinstance(entries, dict):
            result.update(str(key) for key in entries)
        elif isinstance(entries, list):
            for entry in entries:
                if isinstance(entry, dict) and "id" in entry:
                    result.add(str(entry["id"]))
    return result


def validate_room_shape(
    room_id: str,
    room: dict[str, Any],
    all_rooms: dict[str, Any],
    report: Report,
) -> set[tuple[int, int]]:
    width = int(room.get("width", 0))
    height = int(room.get("height", 0))
    tile_size = int(room.get("tile_size", 0))
    if width <= 0 or height <= 0:
        report.error(f"{room_id}: invalid dimensions {width}x{height}")
        return set()
    if tile_size <= 0:
        report.error(f"{room_id}: invalid tile_size {tile_size}")

    solid = room.get("solid", [])
    if not isinstance(solid, list) or len(solid) != height:
        report.error(f"{room_id}: solid row count does not match height")
        return set()
    for y, row in enumerate(solid):
        if not isinstance(row, str) or len(row) != width:
            report.error(f"{room_id}: solid row {y} has wrong width")
        elif set(row) - {"0", "1"}:
            report.error(f"{room_id}: solid row {y} contains invalid characters")

    component = largest_walkable_component(room)
    if not component:
        report.error(f"{room_id}: has no walkable component")
        return component

    spawn = tile_pair(room.get("spawn_tile"))
    if spawn is None:
        report.error(f"{room_id}: missing spawn_tile")
    elif not is_walkable(room, spawn):
        report.error(f"{room_id}: spawn tile {spawn} is blocked")
    elif spawn not in component:
        report.error(f"{room_id}: spawn tile {spawn} is outside the main component")

    background = str(room.get("background", ""))
    background_path = res_path(background)
    if background_path is None or not background_path.exists():
        report.error(f"{room_id}: missing background {background!r}")

    exits = room.get("exits", [])
    if not isinstance(exits, list):
        report.error(f"{room_id}: exits is not an array")
        return component
    used_exit_tiles: set[tuple[int, int]] = set()
    for index, raw_exit in enumerate(exits):
        if not isinstance(raw_exit, dict):
            report.error(f"{room_id}: exit {index} is not an object")
            continue
        target = str(raw_exit.get("room", ""))
        if target not in all_rooms:
            report.error(f"{room_id}: exit {index} targets unknown room {target!r}")
            continue
        exit_tile = tile_pair(raw_exit.get("tile"))
        if exit_tile is None:
            report.error(f"{room_id}: exit {index} has invalid tile")
        else:
            if exit_tile in used_exit_tiles:
                report.warn(f"{room_id}: multiple exits share tile {exit_tile}")
            used_exit_tiles.add(exit_tile)
            if not is_walkable(room, exit_tile):
                report.error(f"{room_id}: exit {index} tile {exit_tile} is blocked")
            elif exit_tile not in component:
                report.error(
                    f"{room_id}: exit {index} tile {exit_tile} is outside the main component"
                )
        spawn_tile = tile_pair(raw_exit.get("spawn_tile"))
        if spawn_tile is None:
            report.error(f"{room_id}: exit {index} has invalid spawn_tile")
        elif not is_walkable(room, spawn_tile) or spawn_tile not in component:
            report.error(
                f"{room_id}: exit {index} spawn_tile {spawn_tile} is not safely walkable"
            )
        if not str(raw_exit.get("direction", "")).strip():
            report.warn(f"{room_id}: exit {index} has no direction")
    return component


def validate_interactables(room_id: str, room: dict[str, Any], report: Report) -> None:
    for index, raw_item in enumerate(room.get("interactables", []) or []):
        if not isinstance(raw_item, dict):
            report.error(f"{room_id}: interactable {index} is not an object")
            continue
        tile = tile_pair(raw_item.get("tile"))
        if tile is None or not is_walkable(room, tile):
            report.error(f"{room_id}: interactable {index} tile is missing or blocked")
    event_tile = room.get("event_tile")
    if event_tile is not None:
        tile = tile_pair(event_tile)
        if tile is None or not is_walkable(room, tile):
            report.error(f"{room_id}: event_tile is missing or blocked")


def validate_references(
    data: dict[str, Any],
    walk_rooms: dict[str, Any],
    report: Report,
) -> None:
    rooms = data.get("rooms", {})
    encounters = data.get("encounters", {})
    enemies = data.get("enemies", {})
    items = data.get("items", {})
    equipment = data.get("equipment", {})
    story = data.get("story", {})
    cutscenes = story.get("cutscenes", {})
    audio_manifest = load_json(AUDIO_MANIFEST_PATH) if AUDIO_MANIFEST_PATH.exists() else {}
    known_audio_ids = audio_ids(audio_manifest)

    for room_id, room in rooms.items():
        if room_id not in walk_rooms:
            report.error(f"{room_id}: room metadata exists but walk data is missing")
        for encounter_id in room.get("encounters", []) or []:
            if str(encounter_id) not in encounters:
                report.error(f"{room_id}: unknown encounter {encounter_id!r}")
        event = room.get("event", {})
        if isinstance(event, dict) and event:
            encounter_id = str(event.get("encounter", ""))
            if encounter_id and encounter_id not in encounters:
                report.error(f"{room_id}: boss encounter {encounter_id!r} is undefined")
            for key in ("pre", "post"):
                cutscene_id = str(event.get(key, ""))
                if cutscene_id and cutscene_id not in cutscenes:
                    report.error(
                        f"{room_id}: boss {key} cutscene {cutscene_id!r} is undefined"
                    )
            reward = event.get("reward", {})
            if isinstance(reward, dict):
                for item_id in reward.get("items", {}):
                    if item_id not in items:
                        report.warn(f"{room_id}: boss reward item {item_id!r} is undefined")
                for equipment_id in reward.get("equipment", []) or []:
                    if equipment_id not in equipment:
                        report.warn(
                            f"{room_id}: boss reward equipment {equipment_id!r} is undefined"
                        )
        on_enter = str(room.get("onEnter", ""))
        if on_enter and on_enter not in cutscenes:
            report.error(f"{room_id}: onEnter cutscene {on_enter!r} is undefined")
        music = str(room.get("music", ""))
        if music:
            if music not in known_audio_ids and music not in SEMANTIC_TRACK_IDS:
                report.error(f"{room_id}: music id {music!r} is not in the audio manifest")

    for room_id, expected_event_id in EXPECTED_BOSS_EVENTS.items():
        event_value = rooms.get(room_id, {}).get("event", {})
        event_id = str(event_value.get("id", "")) if isinstance(event_value, dict) else ""
        if event_id != expected_event_id:
            report.error(
                f"{room_id}: expected boss event {expected_event_id!r}, found {event_id!r}"
            )

    for encounter_id, encounter in encounters.items():
        for enemy_id in encounter.get("enemies", []) or []:
            if str(enemy_id) not in enemies:
                report.error(f"{encounter_id}: unknown enemy {enemy_id!r}")

    for enemy_id, enemy_def in enemies.items():
        sprite_id = str(enemy_def.get("sprite_id", enemy_id)) if isinstance(enemy_def, dict) else str(enemy_id)
        art = GODOT / "assets" / "enemies" / f"{sprite_id}.png"
        if not art.exists():
            report.error(f"enemy {enemy_id}: missing art {art}")

    for cutscene_id, scene in cutscenes.items():
        if not isinstance(scene, dict):
            report.error(f"cutscene {cutscene_id}: not an object")
            continue
        for effect in scene.get("effects", []) or []:
            if not isinstance(effect, dict):
                continue
            if effect.get("type") == "item" and str(effect.get("id", "")) not in items:
                report.warn(f"cutscene {cutscene_id}: unknown item effect {effect.get('id')}")
            if (
                effect.get("type") == "equipment"
                and str(effect.get("id", "")) not in equipment
            ):
                report.warn(
                    f"cutscene {cutscene_id}: unknown equipment effect {effect.get('id')}"
                )
            if (
                effect.get("type") == "recruit"
                and str(effect.get("id", "")) not in data.get("characters", {})
            ):
                report.error(f"cutscene {cutscene_id}: unknown recruit {effect.get('id')}")


def reachable_rooms(
    start: str,
    all_rooms: dict[str, Any],
    report: Report,
) -> dict[str, str]:
    if start not in all_rooms:
        report.error(f"start room {start!r} does not exist")
        return {}
    parents: dict[str, str] = {start: ""}
    queue: deque[str] = deque([start])
    while queue:
        room_id = queue.popleft()
        room = all_rooms[room_id]
        for raw_exit in room.get("exits", []) or []:
            if not isinstance(raw_exit, dict):
                continue
            target = str(raw_exit.get("room", ""))
            if target in all_rooms and target not in parents:
                parents[target] = room_id
                queue.append(target)
    return parents


def path_to(target: str, parents: dict[str, str]) -> list[str]:
    if target not in parents:
        return []
    path = [target]
    while path[-1] != START_ROOM:
        previous = parents.get(path[-1], "")
        if not previous:
            break
        path.append(previous)
    path.reverse()
    return path


def main() -> int:
    parser = argparse.ArgumentParser(description="Validate Godot game content integrity.")
    parser.add_argument("--strict", action="store_true", help="Treat warnings as errors.")
    args = parser.parse_args()
    report = Report()
    data = load_json(DATA_PATH)
    walk = load_json(WALK_PATH)
    all_rooms = walk.get("rooms", {})
    if not isinstance(all_rooms, dict):
        report.error("rooms_walk.json rooms field is not an object")
        all_rooms = {}
    metadata_rooms = data.get("rooms", {})

    for room_id, room in all_rooms.items():
        if not isinstance(room, dict):
            report.error(f"{room_id}: room entry is not an object")
            continue
        validate_room_shape(room_id, room, all_rooms, report)
        validate_interactables(room_id, room, report)

    validate_references(data, all_rooms, report)

    parents = reachable_rooms(START_ROOM, all_rooms, report)
    unreachable = sorted(room_id for room_id in all_rooms if room_id not in parents)
    for room_id in unreachable:
        if bool(all_rooms[room_id].get("unreachableByDesign", False)):
            report.note(f"{room_id}: unreachable by original-route design")
        else:
            report.warn(f"{room_id}: unreachable from {START_ROOM}")

    for target in REQUIRED_TARGETS:
        path = path_to(target, parents)
        if path:
            report.note(f"reachable {target}: " + " -> ".join(path))
        else:
            report.error(f"required target {target} is unreachable from {START_ROOM}")

    report.note(
        f"rooms metadata={len(metadata_rooms)} walk={len(all_rooms)} "
        f"reachable={len(parents)} unreachable={len(unreachable)}"
    )

    for message in report.info:
        print(f"INFO  {message}")
    for message in report.warnings:
        print(f"WARN  {message}")
    for message in report.errors:
        print(f"ERROR {message}")
    print(
        f"VALIDATION {'FAILED' if report.errors else 'OK'} "
        f"errors={len(report.errors)} warnings={len(report.warnings)}"
    )
    if report.errors or (args.strict and report.warnings):
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
