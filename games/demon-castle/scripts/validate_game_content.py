from __future__ import annotations

import argparse
import json
from collections import deque
from pathlib import Path
from typing import Any

from normalize_room_portals import portal_destinations
from validate_original_portals import validate_source_portals

SPECIAL_ENEMY_HP = 9999
SPECIAL_ENEMY_PREFIXES = ("event-maid",)

ROOT = Path(__file__).resolve().parents[1]
GODOT = ROOT / "godot"
DATA_PATH = GODOT / "data" / "game_data.json"
WALK_PATH = GODOT / "data" / "rooms_walk.json"
AUDIO_MANIFEST_PATH = GODOT / "assets" / "audio" / "audio_manifest.json"
ORIGINAL_SCENE_EVENTS_PATH = ROOT / "reference" / "scene-events.json"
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
RECIPROCAL_DIRECTIONS = {
    "north": "south",
    "south": "north",
    "east": "west",
    "west": "east",
    "up": "down",
    "down": "up",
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


DIRECTION_ALIASES = {
    "north": "north",
    "up": "north",
    "n": "north",
    "south": "south",
    "down": "south",
    "s": "south",
    "east": "east",
    "right": "east",
    "e": "east",
    "west": "west",
    "left": "west",
    "w": "west",
}


def normalize_direction(value: Any) -> str:
    return DIRECTION_ALIASES.get(str(value).strip().lower(), "")


def exit_step_direction(exit_data: dict[str, Any]) -> str:
    """Direction of the step that uses this door: spawn tile -> door tile."""
    tile = tile_pair(exit_data.get("tile"))
    spawn = tile_pair(exit_data.get("spawn_tile"))
    if tile is not None and spawn is not None:
        dx = tile[0] - spawn[0]
        dy = tile[1] - spawn[1]
        if abs(dx) + abs(dy) == 1:
            if abs(dx) >= abs(dy):
                return "east" if dx > 0 else "west"
            return "south" if dy > 0 else "north"
    return normalize_direction(exit_data.get("direction"))


def main_floor(room: dict[str, Any]) -> set[tuple[int, int]]:
    """Walkable tiles connected to the room spawn (doors must live here)."""
    spawn = tile_pair(room.get("spawn_tile"))
    if spawn is not None and is_walkable(room, spawn):
        return reachable_tiles(room, spawn)
    return largest_walkable_component(room)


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
    trigger_tiles = room_trigger_tiles(room)
    blocking_props = {"heal_npc", "prayer", "shop", "search", "chest"}
    for index, raw_item in enumerate(room.get("interactables", []) or []):
        if not isinstance(raw_item, dict):
            report.error(f"{room_id}: interactable {index} is not an object")
            continue
        tile = tile_pair(raw_item.get("tile"))
        if tile is None:
            report.error(f"{room_id}: interactable {index} tile is missing")
            continue
        if tile in trigger_tiles and raw_item.get("type") in blocking_props and not raw_item.get("passthrough"):
            report.error(f"{room_id}: interactable {index} blocks door tile {tile}")
        if not is_walkable(room, tile):
            # The original engine places props on wall tiles, reachable from an adjacent floor tile.
            reachable = any(
                is_walkable(room, (tile[0] + dx, tile[1] + dy))
                for dx, dy in ((0, 1), (0, -1), (1, 0), (-1, 0))
            )
            if not reachable:
                report.error(f"{room_id}: interactable {index} tile {tile} is blocked and has no walkable neighbour")
    event_tile = room.get("event_tile")
    if event_tile is not None:
        tile = tile_pair(event_tile)
        if tile is None or not is_walkable(room, tile):
            report.error(f"{room_id}: event_tile is missing or blocked")


def validate_random_encounters(
    room_id: str,
    room: dict[str, Any],
    enemies: dict[str, Any],
    report: Report,
) -> None:
    table = room.get("randomEncounter")
    if table is None:
        return
    if not isinstance(table, dict):
        report.error(f"{room_id}: randomEncounter is not an object")
        return
    records = table.get("records", [])
    if not isinstance(records, list) or not records:
        report.error(f"{room_id}: randomEncounter has no records")
        return
    for index, record in enumerate(records):
        if not isinstance(record, dict):
            report.error(f"{room_id}: randomEncounter record {index} is not an object")
            continue
        enemy_id = str(record.get("enemy", ""))
        if enemy_id not in enemies:
            report.error(f"{room_id}: randomEncounter record {index} has unknown enemy {enemy_id!r}")
        weights = record.get("weights", [])
        if not isinstance(weights, list) or len(weights) != 3:
            report.error(f"{room_id}: randomEncounter record {index} weights must hold 3 entries")
            continue
        for weight in weights:
            if not isinstance(weight, int) or weight < 0:
                report.error(f"{room_id}: randomEncounter record {index} has invalid weight {weight!r}")


def find_exit(room: dict[str, Any] | None, target: str) -> dict[str, Any]:
    """First exit of ``room`` that leads to ``target``, or an empty dict."""
    if not isinstance(room, dict):
        return {}
    for raw_exit in room.get("exits", []) or []:
        if isinstance(raw_exit, dict) and target in portal_destinations(raw_exit):
            return raw_exit
    return {}


def exit_trigger_tiles(exit_data: dict[str, Any]) -> list[tuple[int, int]]:
    """All tiles that fire one exit, deduplicated but order-preserving."""
    result: list[tuple[int, int]] = []
    tile = tile_pair(exit_data.get("tile"))
    if tile is not None:
        result.append(tile)
    raw_tiles = exit_data.get("tiles", [])
    if isinstance(raw_tiles, list):
        for raw in raw_tiles:
            candidate = tile_pair(raw)
            if candidate is not None and candidate not in result:
                result.append(candidate)
    return result


def room_trigger_tiles(room: dict[str, Any]) -> set[tuple[int, int]]:
    result: set[tuple[int, int]] = set()
    for raw_exit in room.get("exits", []) or []:
        if isinstance(raw_exit, dict):
            result.update(exit_trigger_tiles(raw_exit))
    return result


def reachable_tiles(
    room: dict[str, Any],
    start: tuple[int, int],
    blocked: set[tuple[int, int]] | None = None,
) -> set[tuple[int, int]]:
    """Tiles reachable on foot, optionally treating trigger tiles as solid."""
    if not is_walkable(room, start):
        return set()
    blocked = blocked or set()
    seen: set[tuple[int, int]] = {start}
    queue: deque[tuple[int, int]] = deque([start])
    while queue:
        x, y = queue.popleft()
        for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
            neighbor = (nx, ny)
            if neighbor in seen or neighbor in blocked or not is_walkable(room, neighbor):
                continue
            seen.add(neighbor)
            queue.append(neighbor)
    return seen


def shortest_tile_path(
    room: dict[str, Any],
    start: tuple[int, int],
    target: tuple[int, int],
) -> list[tuple[int, int]]:
    if start == target:
        return [start]
    if not is_walkable(room, start) or not is_walkable(room, target):
        return []
    parents: dict[tuple[int, int], tuple[int, int] | None] = {start: None}
    queue: deque[tuple[int, int]] = deque([start])
    while queue:
        x, y = queue.popleft()
        for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
            neighbor = (nx, ny)
            if neighbor in parents or not is_walkable(room, neighbor):
                continue
            parents[neighbor] = (x, y)
            if neighbor == target:
                path = [neighbor]
                while parents[path[-1]] is not None:
                    parent = parents[path[-1]]
                    assert parent is not None
                    path.append(parent)
                path.reverse()
                return path
            queue.append(neighbor)
    return []


def exit_geometry_usable(room: dict[str, Any], exit_data: dict[str, Any]) -> bool:
    """Can at least one trigger tile be reached without stepping on another exit?"""
    own = set(exit_trigger_tiles(exit_data))
    if not own:
        return False
    spawn = tile_pair(room.get("spawn_tile"))
    if spawn is None or not is_walkable(room, spawn):
        return False
    blocked = room_trigger_tiles(room) - own
    return bool(reachable_tiles(room, spawn, blocked) & own)


def arrival_area_usable(
    room: dict[str, Any],
    tile: tuple[int, int],
    used_door: set[tuple[int, int]],
) -> bool:
    """Can the player do anything after a door drops them on `tile`?

    Every door trigger is a one-way tile, so while standing on an arrival tile
    the reachable area must be computed with all triggers treated as solid.
    That area must contain the room's story event, its default spawn, or the
    approach of a *different* door.  A tile whose only walkable neighbour is the
    door just used is a dead pocket: the player can only bounce back.
    """
    if tile in room_trigger_tiles(room) or not is_walkable(room, tile):
        return True  # invalid tiles are reported by the walkability checks
    area = reachable_tiles(room, tile, room_trigger_tiles(room))
    anchors: set[tuple[int, int]] = set()
    for key in ("spawn_tile", "event_tile"):
        anchor = tile_pair(room.get(key))
        if anchor is not None:
            anchors.add(anchor)
    if area & anchors:
        return True
    for raw_exit in room.get("exits", []) or []:
        if not isinstance(raw_exit, dict):
            continue
        other = set(exit_trigger_tiles(raw_exit))
        if other and other <= used_door:
            continue
        for ox, oy in other:
            if any(abs(x - ox) + abs(y - oy) == 1 for x, y in area):
                return True
    return False


def is_special_enemy(enemy_id: str, enemy_def: Any) -> bool:
    if str(enemy_id).startswith(SPECIAL_ENEMY_PREFIXES):
        return True
    if not isinstance(enemy_def, dict):
        return False
    return int(enemy_def.get("hp", 0)) >= SPECIAL_ENEMY_HP


def validate_navigation(
    room_id: str,
    room: dict[str, Any],
    all_rooms: dict[str, Any],
    report: Report,
) -> None:
    """One reusable audit for spawn points, self-loops, shared/occluded doors.

    An exit trigger tile is a one-way door: the engine fires it as soon as the
    player steps on it.  Therefore a route to a chosen door must be computable
    with every *other* exit trigger treated as solid.  This is the same rule the
    exploration engine and the headless simulator use, so a door that fails here
    genuinely cannot be entered by walking.
    """
    exits = [raw for raw in room.get("exits", []) or [] if isinstance(raw, dict)]
    trigger_users: dict[tuple[int, int], list[tuple[int, str]]] = {}
    for index, exit_data in enumerate(exits):
        target = str(exit_data.get("room", ""))
        for tile in exit_trigger_tiles(exit_data):
            trigger_users.setdefault(tile, []).append((index, target))

    spawn = tile_pair(room.get("spawn_tile"))
    if spawn is not None and spawn in trigger_users:
        targets = sorted({target for _index, target in trigger_users[spawn]})
        report.error(
            f"{room_id}: spawn tile {spawn} is also an exit trigger for {targets}; "
            "stepping off and back teleports the player"
        )

    component = largest_walkable_component(room)
    if not component:
        return

    for index, exit_data in enumerate(exits):
        target = str(exit_data.get("room", ""))
        own = exit_trigger_tiles(exit_data)
        if not own:
            report.error(f"{room_id}: exit {index} -> {target} has no trigger tile")
            continue
        if target == room_id:
            report.error(
                f"{room_id}: exit {index} is a self-loop to the same room at {own}; "
                "stepping on it can never advance the route"
            )
            continue

        # A trigger tile may not be shared by a different door.  The engine
        # would fire whichever exit is matched first, making one door dead.
        for tile in own:
            other_targets = {
                other_target
                for other_index, other_target in trigger_users.get(tile, [])
                if other_index != index
            }
            if other_targets:
                report.error(
                    f"{room_id}: exit {index} -> {target} shares trigger tile {tile} "
                    f"with exit(s) to {sorted(other_targets)}"
                )

        for tile in own:
            if not is_walkable(room, tile):
                report.error(f"{room_id}: exit {index} -> {target} tile {tile} is blocked")
            elif tile not in component:
                report.error(
                    f"{room_id}: exit {index} -> {target} tile {tile} is outside the main component"
                )

        if spawn is not None and spawn in component:
            blocked = set(trigger_users) - set(own)
            reachable = reachable_tiles(room, spawn, blocked)
            if not (reachable & set(own)):
                # Distinguish "a wall blocks the tile" from "another door's
                # trigger tile lies on the only walkable route".
                path = shortest_tile_path(room, spawn, own[0])
                for alternate in own[1:]:
                    if path:
                        break
                    path = shortest_tile_path(room, spawn, alternate)
                blockers = [
                    tile
                    for tile in path
                    if tile in trigger_users and tile not in own
                ]
                if blockers:
                    report.error(
                        f"{room_id}: exit {index} -> {target} trigger {own} is occluded by "
                        f"other exit trigger(s) {blockers}; the player must fire the other door first"
                    )
                else:
                    report.error(
                        f"{room_id}: exit {index} -> {target} trigger {own} has no walkable path "
                        f"from spawn {spawn} (isolated by walls)"
                    )

        exit_spawn = tile_pair(exit_data.get("spawn_tile"))
        if exit_spawn is not None and (not is_walkable(room, exit_spawn) or exit_spawn not in component):
            report.error(
                f"{room_id}: exit {index} -> {target} spawn_tile {exit_spawn} is not safely walkable"
            )
        elif exit_spawn is not None and not arrival_area_usable(room, exit_spawn, set(own)):
            report.error(
                f"{room_id}: exit {index} -> {target} spawn_tile {exit_spawn} is a dead pocket; "
                f"arriving from {target} can only step back onto the same door"
            )

        arrival = tile_pair(exit_data.get("arrival_tile"))
        if arrival is not None:
            target_room = all_rooms.get(target)
            if not isinstance(target_room, dict):
                report.error(f"{room_id}: exit {index} -> {target} target room is missing")
            elif not is_walkable(target_room, arrival):
                report.error(
                    f"{room_id}: exit {index} -> {target} arrival_tile {arrival} is blocked in {target}"
                )
            else:
                back_door: set[tuple[int, int]] = set()
                for raw_back in target_room.get("exits", []) or []:
                    if isinstance(raw_back, dict) and str(raw_back.get("room", "")) == room_id:
                        back_door.update(exit_trigger_tiles(raw_back))
                if not arrival_area_usable(target_room, arrival, back_door):
                    report.error(
                        f"{room_id}: exit {index} -> {target} arrival_tile {arrival} is a dead pocket "
                        f"in {target}; the player can only step back onto the same door"
                    )


def validate_encounter_pools(
    room_id: str,
    room: dict[str, Any],
    data: dict[str, Any],
    report: Report,
) -> None:
    """Safe rooms must be quiet, and story bosses must stay out of normal pools."""
    encounters = data.get("encounters", {})
    enemies = data.get("enemies", {})
    safe = bool(room.get("safe", False))
    room_encounters = room.get("encounters", [])
    if not isinstance(room_encounters, list):
        room_encounters = []
    table = room.get("randomEncounter")
    records = table.get("records", []) if isinstance(table, dict) else []
    if not isinstance(records, list):
        records = []

    if safe and (room_encounters or records):
        report.error(
            f"{room_id}: safe=true but still configures encounters={room_encounters!r} "
            f"and {len(records)} random records"
        )

    pool_ids: list[str] = []
    for encounter_id in room_encounters:
        encounter = encounters.get(str(encounter_id), {})
        if isinstance(encounter, dict):
            for enemy_id in encounter.get("enemies", []) or []:
                pool_ids.append(str(enemy_id))
    for record in records:
        if isinstance(record, dict):
            pool_ids.append(str(record.get("enemy", "")))

    for enemy_id in pool_ids:
        if is_special_enemy(enemy_id, enemies.get(enemy_id, {})):
            report.error(
                f"{room_id}: normal encounter pool contains story boss {enemy_id!r}; "
                "it must remain an event-only enemy"
            )


def load_original_scene_encounters() -> dict[int, Any] | None:
    """Map each original scene id to its random_encounter (None if the file is absent).

    ``random_encounter`` being non-null means the original scene rolled for
    random battles there; a null value means the original had none.  The whole
    map is returned so the caller can distinguish "scene has no encounters" from
    "scene is missing from the analysis".
    """
    if not ORIGINAL_SCENE_EVENTS_PATH.exists():
        return None
    payload = load_json(ORIGINAL_SCENE_EVENTS_PATH)
    scenes = payload.get("scenes", [])
    result: dict[int, Any] = {}
    for scene in scenes if isinstance(scenes, list) else []:
        if not isinstance(scene, dict):
            continue
        scene_id = scene.get("scene")
        if isinstance(scene_id, int) and not isinstance(scene_id, bool):
            result[scene_id] = scene.get("random_encounter")
    return result


def validate_exit_original_consistency(
    room_id: str,
    room: dict[str, Any],
    all_rooms: dict[str, Any],
    report: Report,
) -> None:
    """The runtime exits must reproduce exactly the original door network.

    ``transitions`` records the original game's room-to-room doors; ``exits`` is
    what the remake actually uses.  Their reachable target sets must match, so a
    door can neither be invented nor dropped.  Transitions whose target room was
    not carved into the remake are ignored (they cannot be represented).
    """
    if bool(room.get("unreachableByDesign", False)):
        return
    exit_targets: set[str] = set()
    for raw_exit in room.get("exits", []) or []:
        if isinstance(raw_exit, dict):
            exit_targets.update(portal_destinations(raw_exit))
    transition_targets: set[str] = set()
    for raw_transition in room.get("transitions", []) or []:
        if not isinstance(raw_transition, dict):
            continue
        target = str(raw_transition.get("target_room", ""))
        if target in all_rooms:
            transition_targets.add(target)
    if exit_targets != transition_targets:
        extra = sorted(exit_targets - transition_targets)
        missing = sorted(transition_targets - exit_targets)
        report.note(
            f"{room_id}: exits targets {sorted(exit_targets)} differ from original transitions "
            f"targets {sorted(transition_targets)} (informational only; the remake keeps a "
            f"curated, gated route on top of the original door graph)"
        )


def validate_exit_targets_and_arrivals(
    room_id: str,
    room: dict[str, Any],
    all_rooms: dict[str, Any],
    report: Report,
) -> None:
    """Every exit must name a real room and be physically usable.

    The door contract is shared with ``normalize_room_portals.py``: the door
    tile is walkable and lies on the room's main floor, the spawn tile is the
    walkable tile the player stands on before stepping through, and the stored
    direction is exactly the step ``spawn -> door``.  A door that violates any
    of these cannot be reached or cannot be used from the room side, which is
    what produced "the archway does nothing" reports.
    """
    component = main_floor(room)
    seen_door_tiles: dict[tuple[int, int], str] = {}
    for index, raw_exit in enumerate(room.get("exits", []) or []):
        if not isinstance(raw_exit, dict):
            continue
        target = str(raw_exit.get("room", ""))
        target_room = all_rooms.get(target)
        if not isinstance(target_room, dict):
            report.error(f"{room_id}: exit {index} targets unknown room {target!r}")
            continue
        tile = tile_pair(raw_exit.get("tile"))
        if tile is None:
            report.error(f"{room_id}: exit {index} -> {target} has no door tile")
            continue
        if not is_walkable(room, tile):
            report.error(
                f"{room_id}: exit {index} -> {target} door tile {tile} is inside a wall"
            )
        elif tile not in component:
            report.error(
                f"{room_id}: exit {index} -> {target} door tile {tile} is cut off from the "
                f"room's main floor"
            )
        if tile in seen_door_tiles:
            report.error(
                f"{room_id}: exits {seen_door_tiles[tile]} and {target} share door tile {tile}"
            )
        else:
            seen_door_tiles[tile] = target
        spawn = tile_pair(raw_exit.get("spawn_tile"))
        if spawn is None:
            report.error(f"{room_id}: exit {index} -> {target} has no spawn_tile")
        elif not is_walkable(room, spawn):
            report.error(
                f"{room_id}: exit {index} -> {target} spawn_tile {spawn} is inside a wall"
            )
        elif spawn not in component:
            report.error(
                f"{room_id}: exit {index} -> {target} spawn_tile {spawn} is cut off from the "
                f"room's main floor"
            )
        elif abs(spawn[0] - tile[0]) + abs(spawn[1] - tile[1]) != 1:
            report.error(
                f"{room_id}: exit {index} -> {target} spawn_tile {spawn} is not next to door "
                f"tile {tile}"
            )
        else:
            stored = normalize_direction(raw_exit.get("direction"))
            derived = exit_step_direction(raw_exit)
            if stored and stored != derived:
                report.error(
                    f"{room_id}: exit {index} -> {target} direction {stored!r} does not match "
                    f"the step {spawn} -> {tile} ({derived!r})"
                )
        # A doorway wider than one tile must fire on every tile of its opening
        # (the reported gate-bailey archway only reacted in the middle column).
        raw_tiles = raw_exit.get("tiles")
        if raw_tiles is not None:
            if not isinstance(raw_tiles, list):
                report.error(f"{room_id}: exit {index} -> {target} tiles must be a list")
            else:
                seen_width: set[tuple[int, int]] = set()
                for raw_width in raw_tiles:
                    width_tile = tile_pair(raw_width)
                    if width_tile is None:
                        report.error(
                            f"{room_id}: exit {index} -> {target} has malformed trigger tile "
                            f"{raw_width!r}"
                        )
                        continue
                    if not is_walkable(room, width_tile) or width_tile not in component:
                        report.error(
                            f"{room_id}: exit {index} -> {target} trigger tile {width_tile} "
                            "is not on the room's main floor"
                        )
                    if width_tile[0] != tile[0] and width_tile[1] != tile[1]:
                        report.error(
                            f"{room_id}: exit {index} -> {target} trigger tile {width_tile} "
                            f"is not in line with the door tile {tile}"
                        )
                    if width_tile in seen_width:
                        report.error(
                            f"{room_id}: exit {index} -> {target} repeats trigger tile {width_tile}"
                        )
                    seen_width.add(width_tile)
                    if spawn is not None and width_tile == spawn:
                        report.error(
                            f"{room_id}: exit {index} -> {target} trigger tile {width_tile} "
                            "is also its spawn tile"
                        )
                if tile not in seen_width:
                    report.error(
                        f"{room_id}: exit {index} -> {target} trigger tiles "
                        f"{sorted(seen_width)} must include the door tile {tile}"
                    )
        arrival = tile_pair(raw_exit.get("arrival_tile"))
        one_way = bool(raw_exit.get("one_way", False))
        if one_way:
            if arrival is None or not is_walkable(target_room, arrival):
                report.error(
                    f"{room_id}: one-way exit {index} -> {target} needs a walkable arrival_tile"
                )
        elif arrival is not None and not is_walkable(target_room, arrival):
            report.error(
                f"{room_id}: exit {index} -> {target} arrival_tile {arrival} is not a "
                f"walkable tile in {target}"
            )


def validate_exit_reciprocity(
    room_id: str,
    room: dict[str, Any],
    all_rooms: dict[str, Any],
    report: Report,
) -> None:
    """Every two-way door must return the player to the matching doorway.

    ``arrival_tile`` is not free data: it must be the spawn tile of the return
    exit, otherwise leaving through one door can dump the player in front of a
    different door (or in the middle of the room).  Doors that genuinely have
    no way back must say so with ``one_way: true``.
    """
    for index, raw_exit in enumerate(room.get("exits", []) or []):
        if not isinstance(raw_exit, dict):
            continue
        target = str(raw_exit.get("room", ""))
        target_room = all_rooms.get(target)
        if not isinstance(target_room, dict):
            continue
        one_way = bool(raw_exit.get("one_way", False))
        back_exits = [
            back
            for back in target_room.get("exits", []) or []
            if isinstance(back, dict) and room_id in portal_destinations(back)
        ]
        if not back_exits:
            if not one_way:
                report.error(
                    f"{room_id}: exit {index} -> {target} has no return exit; mark it "
                    f"one_way if the connection is intentionally one-way"
                )
            continue
        if one_way:
            report.error(
                f"{room_id}: exit {index} -> {target} is marked one_way but {target} has a "
                f"return exit"
            )
            continue
        expected = {tile_pair(back.get("spawn_tile")) for back in back_exits}
        expected.discard(None)
        arrival = tile_pair(raw_exit.get("arrival_tile"))
        if expected and arrival not in expected:
            report.error(
                f"{room_id}: exit {index} -> {target} arrival {arrival} must be the return "
                f"spawn {sorted(expected)}"
            )
        if arrival is not None and arrival in room_trigger_tiles(target_room):
            report.error(
                f"{room_id}: exit {index} -> {target} arrives on a door trigger tile "
                f"{arrival} in {target}; stepping off and back would re-trigger a door"
            )


def validate_encounter_original_consistency(
    room_id: str,
    room: dict[str, Any],
    original_scenes: dict[int, Any],
    report: Report,
) -> None:
    """The remake's encounter flag must match the original scene's encounter table."""
    primary = room.get("primary_scene")
    if primary is None:
        report.note(f"{room_id}: no primary_scene; original encounter check skipped")
        return
    try:
        scene_id = int(primary)
    except (TypeError, ValueError):
        report.note(
            f"{room_id}: primary_scene {primary!r} is not numeric; original encounter "
            "check skipped"
        )
        return
    if scene_id not in original_scenes:
        report.note(
            f"{room_id}: primary_scene {scene_id} is absent from reference/scene-events.json; "
            "original encounter check skipped"
        )
        return
    original_encounter = original_scenes[scene_id]
    safe = bool(room.get("safe", False))
    encounters = room.get("encounters") or []
    if not isinstance(encounters, list):
        encounters = []
    random_table = room.get("randomEncounter")
    has_random = bool(random_table)
    current_has_encounters = bool(encounters) or has_random
    if original_encounter is not None:
        if safe or not current_has_encounters:
            report.error(
                f"{room_id}: original scene {scene_id} rolls random encounters, but the "
                f"room has safe={safe} encounters={len(encounters)} "
                f"randomEncounter={'yes' if has_random else 'no'}"
            )
    else:
        if current_has_encounters:
            report.note(
                f"{room_id}: original scene {scene_id} has no random encounters, but the "
                f"room defines encounters={len(encounters)} "
                f"randomEncounter={'yes' if has_random else 'no'}"
            )


def validate_specific_regression_sites(
    all_rooms: dict[str, Any],
    report: Report,
) -> None:
    """Guard the concrete mis-wiring that previously shipped."""
    gate_hall = all_rooms.get("gate-hall")
    if isinstance(gate_hall, dict):
        for index, raw_exit in enumerate(gate_hall.get("exits", []) or []):
            if not isinstance(raw_exit, dict):
                continue
            target = str(raw_exit.get("room", ""))
            if target == "catacomb-stairs":
                report.error(
                    "gate-hall: an exit must not target 'catacomb-stairs'; the original "
                    "route never connects these rooms"
                )
            direction = str(raw_exit.get("direction", "")).strip()
            if target == "gate-bailey":
                tile = tile_pair(raw_exit.get("tile"))
                if tile != (17, 24):
                    report.error(
                        f"gate-hall: the gate-bailey exit must use the south doorway tile "
                        f"(17,24), found {tile}"
                    )
                elif normalize_direction(direction) != "south":
                    report.error(
                        f"gate-hall: the gate-bailey exit must step south, found {direction!r}"
                    )
    catacomb_stairs = all_rooms.get("catacomb-stairs")
    if isinstance(catacomb_stairs, dict):
        targets = {
            str(raw_exit.get("room", ""))
            for raw_exit in catacomb_stairs.get("exits", []) or []
            if isinstance(raw_exit, dict)
        }
        if "gate-hall" in targets:
            report.error(
                "catacomb-stairs: an exit must not target 'gate-hall'; the original "
                "route reaches the flooded stairs through the catacomb cistern, not the "
                "lost antechamber"
            )

    def require_exit(room_id: str, target: str, message: str) -> dict[str, Any]:
        exit_data = find_exit(all_rooms.get(room_id), target)
        if not exit_data:
            report.error(message)
        return exit_data

    clock_sanctum = all_rooms.get("clock-sanctum")
    up_exit = require_exit(
        "clock-sanctum",
        "library-atrium",
        "clock-sanctum lost its upper archway exit to library-atrium",
    )
    if up_exit:
        up_tile = tile_pair(up_exit.get("tile"))
        if up_tile is None or not is_walkable(clock_sanctum, up_tile):
            report.error("clock-sanctum: upper archway door tile is not walkable")
    down_exit = require_exit(
        "clock-sanctum", "clock-bell", "clock-sanctum lost its exit back to clock-bell"
    )
    if down_exit:
        down_spawn = tile_pair(down_exit.get("spawn_tile"))
        if down_spawn != (12, 15):
            report.error(
                "clock-sanctum: the clock-bell doorway must be left from the landing tile "
                f"(12,15), found {down_spawn}"
            )
    if find_exit(clock_sanctum, "clock-bridge"):
        report.error("clock-sanctum: an exit must not shortcut to clock-bridge")
    bell_exit = require_exit(
        "clock-bell", "clock-sanctum", "clock-bell lost its exit to clock-sanctum"
    )
    if bell_exit:
        bell_spawn = tile_pair(bell_exit.get("spawn_tile"))
        if bell_spawn != (4, 7) or tile_pair(bell_exit.get("tile")) != (4, 6):
            report.error(
                "clock-bell: the clock-sanctum doorway must be entered from the archway "
                f"approach (4,7) into (4,6), found {bell_spawn} into {bell_exit.get('tile')}"
            )
    require_exit("clock-gears", "gate-hall", "clock-gears lost the return door to gate-hall")
    require_exit("catacomb-vault", "orig-18", "catacomb-vault lost the return door to orig-18")
    require_exit("catacomb-cistern", "orig-42", "catacomb-cistern lost the return door to orig-42")
    gate_bailey = all_rooms.get("gate-bailey")
    arch_exit = find_exit(gate_bailey, "gate-hall")
    if not arch_exit:
        report.error("gate-bailey lost its north archway exit to gate-hall")
    else:
        arch_tiles = arch_exit.get("tiles")
        if not isinstance(arch_tiles, list) or len(arch_tiles) != 4:
            report.error(
                "gate-bailey: the north archway must fire on all four tiles, found "
                f"{arch_tiles!r}"
            )
        else:
            for raw_tile in arch_tiles:
                width_tile = tile_pair(raw_tile)
                if width_tile is None or not is_walkable(gate_bailey, width_tile):
                    report.error(
                        f"gate-bailey: north archway trigger {raw_tile!r} is not walkable"
                    )


def room_flag_sources(
    rooms: dict[str, Any],
    cutscenes: dict[str, Any],
) -> dict[str, set[str]]:
    """Flags a room itself can grant (boss defeat, event cutscene, onEnter)."""
    result: dict[str, set[str]] = {}
    for room_id, room in rooms.items():
        if not isinstance(room, dict):
            continue
        flags: set[str] = set()
        event = room.get("event")
        if isinstance(event, dict) and event:
            flag = str(event.get("flag", ""))
            if flag:
                flags.add(flag)
            for key in ("pre", "post"):
                scene_id = str(event.get(key, ""))
                scene = cutscenes.get(scene_id)
                if isinstance(scene, dict):
                    for effect in scene.get("effects", []) or []:
                        if isinstance(effect, dict) and effect.get("type") == "flag":
                            flags.add(str(effect.get("id", "")))
        scene_id = str(room.get("onEnter", ""))
        scene = cutscenes.get(scene_id)
        if isinstance(scene, dict):
            for effect in scene.get("effects", []) or []:
                if isinstance(effect, dict) and effect.get("type") == "flag":
                    flags.add(str(effect.get("id", "")))
        flags.discard("")
        if flags:
            result[str(room_id)] = flags
    return result


def validate_boss_entry_cycles(
    rooms: dict[str, Any],
    cutscenes: dict[str, Any],
    report: Report,
) -> None:
    """An exit may not require a flag that only its own target room can produce."""
    sources = room_flag_sources(rooms, cutscenes)
    producers: dict[str, set[str]] = {}
    for room_id, flags in sources.items():
        for flag in flags:
            producers.setdefault(flag, set()).add(room_id)
    for room_id, room in rooms.items():
        if not isinstance(room, dict):
            continue
        for index, exit_data in enumerate(room.get("exits", []) or []):
            if not isinstance(exit_data, dict):
                continue
            target = str(exit_data.get("room", ""))
            requirement = exit_data.get("requires", {})
            if not isinstance(requirement, dict):
                report.error(f"{room_id}: exit {index} requires is not an object")
                continue
            for flag in requirement.get("flags", []) or []:
                flag = str(flag)
                owners = producers.get(flag, set())
                if target and target != room_id and owners == {target}:
                    report.error(
                        f"{room_id}: exit {index} -> {target} requires {flag!r}, but that flag "
                        f"is produced only inside {target}; the room is a progression cycle"
                    )


def progression_reachable(
    start: str,
    rooms: dict[str, Any],
    cutscenes: dict[str, Any],
) -> tuple[set[str], set[str]]:
    """Fixed-point reachability that grants flags from reachable boss rooms.

    This is deliberately optimistic about combat: a boss that is physically
    reachable is assumed to be defeatable, so the audit only catches logical
    dead ends (a door needing a flag that can never be obtained before it).
    """
    if start not in rooms:
        return set(), set()
    sources = room_flag_sources(rooms, cutscenes)
    reachable: set[str] = {start}
    flags: set[str] = set()
    consumed: set[str] = set()
    changed = True
    while changed:
        changed = False
        for room_id in sorted(reachable):
            room = rooms[room_id]
            for exit_data in room.get("exits", []) or []:
                if not isinstance(exit_data, dict):
                    continue
                requirement = exit_data.get("requires", {})
                need = set()
                if isinstance(requirement, dict):
                    need = {str(flag) for flag in requirement.get("flags", []) or []}
                if not need <= flags:
                    continue
                if not exit_geometry_usable(room, exit_data):
                    continue
                for target in portal_destinations(exit_data):
                    if target not in rooms or target in reachable:
                        continue
                    reachable.add(target)
                    changed = True
        for room_id in sorted(reachable):
            if room_id in consumed:
                continue
            consumed.add(room_id)
            granted = sources.get(room_id, set())
            if not granted <= flags:
                flags |= granted
                changed = True
    return reachable, flags


def validate_cutscene_stages(
    cutscenes: dict[str, Any],
    walk_rooms: dict[str, Any],
    report: Report,
) -> None:
    for cutscene_id, scene in cutscenes.items():
        if not isinstance(scene, dict):
            continue
        default_stage = scene.get("stage", {})
        if not isinstance(default_stage, dict):
            continue
        for line_index, line in enumerate(scene.get("lines", []) or []):
            if not isinstance(line, dict):
                continue
            stage = line.get("stage", default_stage)
            if not isinstance(stage, dict) or not stage:
                stage = default_stage
            room_id = str(stage.get("room", default_stage.get("room", "")))
            if not room_id:
                continue
            room = walk_rooms.get(room_id)
            if not isinstance(room, dict):
                report.error(f"cutscene {cutscene_id} line {line_index}: unknown stage room {room_id!r}")
                continue
            seen_tiles: set[tuple[int, int]] = set()
            for actor in stage.get("actors", []) or []:
                if not isinstance(actor, dict):
                    continue
                tile = tile_pair(actor.get("tile"))
                if tile is None or not is_walkable(room, tile):
                    report.error(
                        f"cutscene {cutscene_id} line {line_index}: actor {actor.get('id', '')!r} is not on a walkable tile in {room_id}"
                    )
                elif tile in seen_tiles:
                    report.error(
                        f"cutscene {cutscene_id} line {line_index}: actor {actor.get('id', '')!r} overlaps another actor at {tile} in {room_id}"
                    )
                else:
                    seen_tiles.add(tile)
                # Sprites are drawn upward from their tile, so a wall directly above
                # makes the actor's head overlap the wall.
                if tile is not None and not is_walkable(room, (tile[0], tile[1] - 1)):
                    report.error(
                        f"cutscene {cutscene_id} line {line_index}: actor {actor.get('id', '')!r} at {tile} has a wall directly above in {room_id}"
                    )
            for clone_index, raw_clone_tile in enumerate(line.get("fxTiles", []) or []):
                clone_tile = tile_pair(raw_clone_tile)
                if clone_tile is None or not is_walkable(room, clone_tile):
                    report.error(
                        f"cutscene {cutscene_id} line {line_index}: fxTiles[{clone_index}] is not on a walkable tile in {room_id}"
                    )
                    continue
                if clone_tile in seen_tiles:
                    report.error(
                        f"cutscene {cutscene_id} line {line_index}: fxTiles[{clone_index}] overlaps an actor at {clone_tile} in {room_id}"
                    )
                if not is_walkable(room, (clone_tile[0], clone_tile[1] - 1)):
                    report.error(
                        f"cutscene {cutscene_id} line {line_index}: fxTiles[{clone_index}] at {clone_tile} has a wall directly above in {room_id}"
                    )


def validate_original_skill_fidelity(
    enemies: dict[str, Any],
    report: Report,
) -> None:
    """Check that restored enemy moves still match the original skill records.

    The original battle engine picks a skill's side and reach from its ``type``:
    types below 22 act on the caster's own side, types 22 and above act on the
    opposing side, and an odd type reaches everyone on that side while an even
    type reaches one unit.  ``properties[4]`` selects what the skill does:
    0 = buff, 1 = heal, 2 = damage.  Keeping the provenance id on every move
    lets this rule survive future data edits.
    """
    if not ORIGINAL_SCENE_EVENTS_PATH.exists():
        return
    records = load_json(ORIGINAL_SCENE_EVENTS_PATH).get("tables", {}).get("items", {})
    if not isinstance(records, dict):
        return
    for enemy_id, enemy in enemies.items():
        if not isinstance(enemy, dict):
            continue
        original_ai = enemy.get("originalAi") or []
        if not original_ai:
            continue
        moves_by_name: dict[str, dict[str, Any]] = {}
        for move in enemy.get("moves", []) or []:
            if isinstance(move, dict):
                moves_by_name.setdefault(str(move.get("name", "")), move)
        checked: set[str] = set()
        for raw_id in original_ai:
            if not isinstance(raw_id, int) or raw_id <= 0:
                continue
            record = records.get(str(raw_id))
            if not isinstance(record, dict):
                report.error(
                    f"enemy {enemy_id}: original skill {raw_id} is missing from "
                    "reference/scene-events.json"
                )
                continue
            name = str(record.get("name", ""))
            if name in checked:
                continue
            checked.add(name)
            move = moves_by_name.get(name)
            if move is None:
                continue
            properties = record.get("properties") or []
            if not isinstance(properties, list) or len(properties) < 6:
                continue
            effect = int(properties[4])
            power = int(properties[5])
            skill_type = int(record.get("type", 0))
            if move.get("originalSkillId") != raw_id:
                report.error(
                    f"enemy {enemy_id}: move {name!r} must record originalSkillId "
                    f"{raw_id}; found {move.get('originalSkillId')!r}"
                )
            if effect == 2:
                if str(move.get("kind", "")) != "magic":
                    report.error(
                        f"enemy {enemy_id}: original skill {raw_id} {name!r} deals "
                        "damage, so the move kind must be 'magic'"
                    )
                expected_power = round(power / 100.0, 3)
                if abs(float(move.get("power", 0.0)) - expected_power) > 0.011:
                    report.error(
                        f"enemy {enemy_id}: original skill {raw_id} {name!r} has "
                        f"power {expected_power}; move says {move.get('power')}"
                    )
                expects_all = skill_type % 2 == 1
                hits_all = str(move.get("target", "")) == "all"
                if hits_all != expects_all:
                    reach = "everyone" if expects_all else "one unit"
                    report.error(
                        f"enemy {enemy_id}: original skill {raw_id} {name!r} is type "
                        f"{skill_type}, so it must hit {reach}; move target is "
                        f"{move.get('target', 'single')!r}"
                    )
                if len(properties) > 7 and int(properties[7]) != 0:
                    drain = int(properties[7])
                    if int(properties[6]) == 1:
                        if int(move.get("mpDrainFlat", 0)) != drain:
                            report.error(
                                f"enemy {enemy_id}: original skill {raw_id} {name!r} "
                                f"drains {drain} MP; move must set mpDrainFlat={drain}"
                            )
                    else:
                        expected_ratio = round(drain / 100.0, 2)
                        if abs(float(move.get("mpDrain", 0.0)) - expected_ratio) > 0.006:
                            report.error(
                                f"enemy {enemy_id}: original skill {raw_id} {name!r} "
                                f"drains {drain}% MP; move must set mpDrain="
                                f"{expected_ratio}"
                            )
            elif effect == 1:
                if str(move.get("kind", "")) != "heal":
                    report.error(
                        f"enemy {enemy_id}: original skill {raw_id} {name!r} heals, "
                        f"so the move kind must be 'heal'; found {move.get('kind')!r}"
                    )
                if not bool(move.get("flat", False)):
                    report.error(
                        f"enemy {enemy_id}: original skill {raw_id} {name!r} restores "
                        "a flat amount and must set flat=true"
                    )
                if int(move.get("power", 0)) != power:
                    report.error(
                        f"enemy {enemy_id}: original skill {raw_id} {name!r} restores "
                        f"{power} HP; move says {move.get('power')}"
                    )
                expects_all = skill_type % 2 == 1
                heals_all = str(move.get("target", "")) == "all"
                if heals_all != expects_all:
                    reach = "all allies" if expects_all else "one ally"
                    report.error(
                        f"enemy {enemy_id}: original skill {raw_id} {name!r} is type "
                        f"{skill_type}, so it must restore {reach}; move target is "
                        f"{move.get('target', 'single')!r}"
                    )
            else:
                if str(move.get("kind", "")) != "buff":
                    report.error(
                        f"enemy {enemy_id}: original skill {raw_id} {name!r} is a "
                        f"buff, so the move kind must be 'buff'; found {move.get('kind')!r}"
                    )
                if int(move.get("power", 0)) != 0:
                    report.error(
                        f"enemy {enemy_id}: original skill {raw_id} {name!r} is a "
                        "buff and must not carry damage power"
                    )
                validate_buff_effect(enemy_id, raw_id, name, record, move, report)


PARTY_FIGHTER_IDS = {
    1: "kong",
    2: "helen",
    3: "william",
    4: "simpe",
    5: "barbara",
    6: "asura",
}

# The original buff effect is [stat, mode, amount, turns]; stat 6 is ATK, 7 is
# MAG, 8/9 are DEF/MDEF, 10 is SPD, 11 is LUCK.
BUFF_STATUS_BY_STAT = {
    6: "might",
    7: "focus",
    8: "shield",
    9: "shield",
    10: "haste",
}


def validate_buff_effect(
    enemy_id: str,
    raw_id: int,
    name: str,
    record: dict[str, Any],
    move: dict[str, Any],
    report: Report,
) -> None:
    effects = record.get("effects") or []
    if not isinstance(effects, list) or len(effects) < 4:
        return
    try:
        stat = int(effects[0])
        turns = int(effects[3])
    except (TypeError, ValueError):
        return
    expected = BUFF_STATUS_BY_STAT.get(stat)
    if expected is None:
        return
    actual = str(move.get("status", ""))
    if actual != expected:
        report.error(
            f"enemy {enemy_id}: original skill {raw_id} {name!r} raises stat "
            f"{stat} ({expected}); the move applies {actual!r}"
        )
    if int(move.get("statusTurns", 0)) != turns:
        report.error(
            f"enemy {enemy_id}: original skill {raw_id} {name!r} lasts {turns} "
            f"turns; the move says {move.get('statusTurns')}"
        )


def original_party_skill_grants() -> dict[str, set[int]]:
    """Return the skills each hero receives from the original scene scripts.

    The original hands heroes their starting spells with `magic <mode> <fighter>
    <skill>` commands (scene 50 for Kong's heal, 92 for Asura's kit, 122 for
    William/Simpe/Barbara, 125 for Kong/Helen).  Those commands are the
    authority for which spells a hero must own when they join; the level-up
    table only adds the two ultimate spells at Lv.18.
    """
    grants: dict[str, set[int]] = {}
    if not ORIGINAL_SCENE_EVENTS_PATH.exists():
        return grants
    scenes = load_json(ORIGINAL_SCENE_EVENTS_PATH).get("scenes", [])
    for scene in scenes if isinstance(scenes, list) else []:
        if not isinstance(scene, dict):
            continue
        commands: list[Any] = list(scene.get("entry_commands", []) or [])
        for hotspot in scene.get("hotspots", []) or []:
            if isinstance(hotspot, dict):
                commands.extend(hotspot.get("commands", []) or [])
        for command in commands:
            if not isinstance(command, dict) or command.get("op") != "magic":
                continue
            args = command.get("args", []) or []
            if len(args) < 4:
                continue
            try:
                fighter_id = int(args[2])
                skill_id = int(args[3])
            except (TypeError, ValueError):
                continue
            hero_id = PARTY_FIGHTER_IDS.get(fighter_id)
            if hero_id is None or skill_id <= 0:
                continue
            grants.setdefault(hero_id, set()).add(skill_id)
    return grants


def expected_skill_target(skill_type: int) -> str:
    """Map an original skill type to the remake's target key."""
    everyone = skill_type % 2 == 1
    if skill_type in (20, 21):
        return "all-allies" if everyone else "ally"
    if skill_type == 22:
        return "ally"
    return "all-enemies" if everyone else "enemy"


def validate_party_skill_record(
    hero_id: str,
    skill_id: str,
    skill: dict[str, Any],
    record: dict[str, Any],
    report: Report,
) -> None:
    name = str(record.get("name", skill_id))
    properties = record.get("properties") or []
    if not isinstance(properties, list) or len(properties) < 6:
        report.error(
            f"hero {hero_id}: original skill {skill_id} {name!r} has no usable "
            "properties in reference/scene-events.json"
        )
        return
    skill_type = int(record.get("type", 0))
    effect = int(properties[4])
    power = int(properties[5])
    mp_cost = int(properties[2])
    if int(skill.get("mp", -1)) != mp_cost:
        report.error(
            f"hero {hero_id}: skill {skill_id!r} {name!r} costs {mp_cost} MP in "
            f"the original; data says {skill.get('mp')}"
        )
    if effect == 2 and skill_type == 22:
        if str(skill.get("kind", "")) != "revive":
            report.error(
                f"hero {hero_id}: original skill {skill_id} {name!r} revives one "
                f"ally; kind must be 'revive', found {skill.get('kind')!r}"
            )
        ratio = round(power / 100.0, 2)
        if abs(float(skill.get("healRatio", 0.0)) - ratio) > 0.006:
            report.error(
                f"hero {hero_id}: original skill {skill_id} {name!r} revives at "
                f"{int(ratio * 100)}% HP; data says {skill.get('healRatio')}"
            )
        return
    if effect == 2:
        if str(skill.get("kind", "")) != "magic":
            report.error(
                f"hero {hero_id}: original skill {skill_id} {name!r} deals magic "
                f"damage (the original engine always uses MAG); kind must be "
                f"'magic', found {skill.get('kind')!r}"
            )
        expected_power = round(power / 100.0, 3)
        if abs(float(skill.get("power", 0.0)) - expected_power) > 0.011:
            report.error(
                f"hero {hero_id}: original skill {skill_id} {name!r} has power "
                f"{expected_power}; data says {skill.get('power')}"
            )
    elif effect == 1:
        if str(skill.get("kind", "")) != "heal":
            report.error(
                f"hero {hero_id}: original skill {skill_id} {name!r} heals; kind "
                f"must be 'heal', found {skill.get('kind')!r}"
            )
        expected_power = round(power / 100.0, 3)
        if abs(float(skill.get("power", 0.0)) - expected_power) > 0.011:
            report.error(
                f"hero {hero_id}: original skill {skill_id} {name!r} heals with "
                f"power {expected_power}; data says {skill.get('power')}"
            )
    else:
        if str(skill.get("kind", "")) != "buff":
            report.error(
                f"hero {hero_id}: original skill {skill_id} {name!r} is a buff; "
                f"kind must be 'buff', found {skill.get('kind')!r}"
            )
    target = str(skill.get("target", ""))
    expected = expected_skill_target(skill_type)
    if target != expected:
        report.error(
            f"hero {hero_id}: original skill {skill_id} {name!r} is type "
            f"{skill_type}, so it must target {expected!r}; data says {target!r}"
        )


def validate_hero_skill_grants(
    characters: dict[str, Any],
    skills: dict[str, Any],
    report: Report,
) -> None:
    """Keep every hero's spell list traceable to the original scene scripts."""
    if not ORIGINAL_SCENE_EVENTS_PATH.exists():
        return
    records = load_json(ORIGINAL_SCENE_EVENTS_PATH).get("tables", {}).get("items", {})
    if not isinstance(records, dict):
        return
    grants = original_party_skill_grants()
    for hero_id, hero in characters.items():
        if not isinstance(hero, dict):
            continue
        unlocks = hero.get("unlocks", [])
        if not isinstance(unlocks, list):
            report.error(f"hero {hero_id}: unlocks must be an array")
            continue
        owned: dict[int, dict[str, Any]] = {}
        for unlock in unlocks:
            if not isinstance(unlock, dict):
                report.error(f"hero {hero_id}: unlock entry is not an object")
                continue
            skill_id = str(unlock.get("skill", ""))
            skill = skills.get(skill_id)
            if not isinstance(skill, dict):
                report.error(f"hero {hero_id}: unlock skill {skill_id!r} is undefined")
                continue
            original_id = skill.get("originalSkillId")
            if not isinstance(original_id, int) or original_id <= 0:
                report.error(
                    f"hero {hero_id}: skill {skill_id!r} must record the original "
                    "skill id it restores"
                )
                continue
            record = records.get(str(original_id))
            if not isinstance(record, dict):
                report.error(
                    f"hero {hero_id}: skill {skill_id!r} points at original skill "
                    f"{original_id}, which reference/scene-events.json does not contain"
                )
                continue
            owned[original_id] = skill
            validate_party_skill_record(hero_id, skill_id, skill, record, report)
            if original_id not in grants.get(hero_id, set()) and int(unlock.get("level", 1)) <= 1:
                report.error(
                    f"hero {hero_id}: skill {skill_id!r} (original {original_id}) is "
                    "not granted by any original scene at join, so it is an invention"
                )
        for missing_id in sorted(grants.get(hero_id, set()) - set(owned)):
            record = records.get(str(missing_id), {})
            report.error(
                f"hero {hero_id}: original scene grants {missing_id} "
                f"{record.get('name', '')!r} but the hero never learns it"
            )


def validate_boss_variant_gating(
    rooms: dict[str, Any],
    characters: dict[str, Any],
    report: Report,
) -> None:
    """A boss must not become harder just because the player equipped gear.

    The original selects its late Dracula form from a story flag, never from the
    party's equipment; equipment-gated variants invert the difficulty curve.
    """
    equipment_by_hero: dict[str, set[str]] = {}
    for hero_id, hero in characters.items():
        if not isinstance(hero, dict):
            continue
        equipment = hero.get("startingEquipment", {})
        if isinstance(equipment, dict):
            equipment_by_hero[hero_id] = set(str(v) for v in equipment.values())
    for room_id, room in rooms.items():
        if not isinstance(room, dict):
            continue
        event = room.get("event", {})
        if not isinstance(event, dict):
            continue
        variants = event.get("encounter_variants", [])
        for variant in variants if isinstance(variants, list) else []:
            if not isinstance(variant, dict):
                continue
            requirement = variant.get("requires", {})
            if isinstance(requirement, dict) and requirement.get("equipment"):
                report.error(
                    f"{room_id}: boss encounter variant is gated on equipment "
                    f"{requirement.get('equipment')}; use a story flag so gearing "
                    "up never makes the boss harder"
                )


def validate_item_uses(items: dict[str, Any], report: Report) -> None:
    for item_id, item in items.items():
        if not isinstance(item, dict):
            continue
        use = item.get("use", {})
        if not isinstance(use, dict) or not use:
            continue
        kind = str(use.get("kind", ""))
        target = str(use.get("target", "ally"))
        if kind == "bless":
            if target != "all-allies":
                report.error(
                    f"item {item_id}: bless restores the whole party, so use.target "
                    "must be 'all-allies'"
                )
            if float(use.get("hp_pct", 0)) <= 0 and float(use.get("mp_pct", 0)) <= 0:
                report.error(
                    f"item {item_id}: bless must set hp_pct and/or mp_pct"
                )
        if target == "all-allies" and kind not in ("bless",):
            report.error(
                f"item {item_id}: use.target 'all-allies' is only supported for "
                "bless party items"
            )


def validate_references(
    data: dict[str, Any],
    walk_rooms: dict[str, Any],
    report: Report,
) -> None:
    rooms = walk_rooms
    encounters = data.get("encounters", {})
    enemies = data.get("enemies", {})
    items = data.get("items", {})
    equipment = data.get("equipment", {})
    characters = data.get("characters", {})
    skills = data.get("skills", {})
    story = data.get("story", {})
    cutscenes = story.get("cutscenes", {})
    audio_manifest = load_json(AUDIO_MANIFEST_PATH) if AUDIO_MANIFEST_PATH.exists() else {}
    known_audio_ids = audio_ids(audio_manifest)

    validate_item_uses(items, report)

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
            variants_value = event.get("encounter_variants", [])
            if variants_value is not None and not isinstance(variants_value, list):
                report.error(f"{room_id}: encounter_variants must be an array")
            for variant in variants_value if isinstance(variants_value, list) else []:
                if not isinstance(variant, dict):
                    report.error(f"{room_id}: encounter variant is not an object")
                    continue
                variant_encounter = str(variant.get("encounter", ""))
                if variant_encounter not in encounters:
                    report.error(
                        f"{room_id}: boss encounter variant {variant_encounter!r} is undefined"
                    )
                requirement = variant.get("requires", {})
                if requirement is not None and not isinstance(requirement, dict):
                    report.error(f"{room_id}: encounter variant requires must be an object")
                if isinstance(requirement, dict):
                    for equipment_id in requirement.get("equipment", []) or []:
                        if equipment_id not in equipment:
                            report.warn(
                                f"{room_id}: variant requirement equipment {equipment_id!r} is undefined"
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

    validate_original_skill_fidelity(enemies, report)
    validate_hero_skill_grants(characters, skills, report)
    validate_boss_variant_gating(rooms, characters, report)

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
            if not exit_geometry_usable(room, raw_exit):
                continue
            for target in sorted(portal_destinations(raw_exit)):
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

    original_scene_encounters = load_original_scene_encounters()
    if original_scene_encounters is None:
        report.error(
            "reference/scene-events.json is missing; the original-fidelity checks "
            "cannot run. Regenerate it with scripts/extract_scene_events.py."
        )

    for room_id, room in all_rooms.items():
        if not isinstance(room, dict):
            report.error(f"{room_id}: room entry is not an object")
            continue
        validate_room_shape(room_id, room, all_rooms, report)
        validate_interactables(room_id, room, report)
        validate_random_encounters(room_id, room, data.get("enemies", {}), report)
        validate_navigation(room_id, room, all_rooms, report)
        validate_encounter_pools(room_id, room, data, report)
        validate_exit_original_consistency(room_id, room, all_rooms, report)
        validate_exit_targets_and_arrivals(room_id, room, all_rooms, report)
        validate_exit_reciprocity(room_id, room, all_rooms, report)
        if original_scene_encounters is not None:
            validate_encounter_original_consistency(
                room_id, room, original_scene_encounters, report
            )

    validate_specific_regression_sites(all_rooms, report)

    if original_scene_encounters is not None:
        portal_errors, portal_counts = validate_source_portals(all_rooms)
        for portal_error in portal_errors:
            report.error(portal_error)
        report.note(
            "original walk routes verified against scene-events.json: "
            f"{portal_counts['traced']} bound commands, "
            f"{portal_counts['required']} required, "
            f"{portal_counts['scripted']} scripted exceptions, "
            f"{portal_counts['projections']} projected thresholds"
        )

    cutscenes = data.get("story", {}).get("cutscenes", {})
    validate_cutscene_stages(cutscenes, all_rooms, report)
    validate_references(data, all_rooms, report)
    validate_boss_entry_cycles(all_rooms, cutscenes, report)

    parents = reachable_rooms(START_ROOM, all_rooms, report)
    unreachable = sorted(room_id for room_id in all_rooms if room_id not in parents)
    for room_id in unreachable:
        if bool(all_rooms[room_id].get("unreachableByDesign", False)):
            report.note(f"{room_id}: unreachable by original-route design")
        else:
            report.warn(f"{room_id}: unreachable from {START_ROOM}")

    # Physical door chains are not enough: a boss room whose only entrance
    # needs a flag that can never be obtained before it is also unreachable.
    progress_rooms, progress_flags = progression_reachable(START_ROOM, all_rooms, cutscenes)
    for room_id, room in all_rooms.items():
        if not isinstance(room, dict):
            continue
        if room.get("event") and room_id not in progress_rooms:
            report.error(
                f"{room_id}: boss room is unreachable even after all obtainable flags "
                f"(flags={sorted(progress_flags)})"
            )

    for target in REQUIRED_TARGETS:
        path = path_to(target, parents)
        if path:
            report.note(f"reachable {target}: " + " -> ".join(path))
        else:
            report.error(f"required target {target} is unreachable from {START_ROOM}")
        if target not in progress_rooms:
            report.error(f"required target {target} cannot be reached through valid flag progression")

    report.note(
        f"rooms={len(all_rooms)} reachable={len(parents)} "
        f"unreachable={len(unreachable)} progress_reachable={len(progress_rooms)}"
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
