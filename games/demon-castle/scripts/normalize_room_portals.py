#!/usr/bin/env python3
"""Normalize room doors into a single self-consistent portal contract.

The runtime used to consume hand-written ``exits`` fields (tile / spawn_tile /
direction / arrival_tile) that drifted apart from each other: doors pointed at
walls, arrivals dropped players far away from the return door, and some rooms
gained exits to rooms they never connected to.  This script rebuilds those
fields from geometry so the door network is internally consistent, and
``validate_game_content.py`` enforces the same contract on every run.

Contract for one exit ``A -tile-> B``:

* ``tile`` is walkable and part of the room's main floor (the component that
  contains ``spawn_tile``); the player must be able to step on it.
* ``spawn_tile`` is a walkable tile orthogonally adjacent to ``tile``.
* ``direction`` is exactly the step ``spawn_tile -> tile`` (north/south/east/
  west).  The runtime derives the same value, the stored field only stays for
  data readability.
* ``arrival_tile`` is the ``spawn_tile`` of the reverse exit ``B -> A``, so the
  player lands right in front of the door they can take back.  Exits that are
  explicitly ``one_way`` keep a walkable arrival tile inside the target room.
* every exit either has a reverse exit or carries ``one_way: true``.

Usage:
    python3 scripts/normalize_room_portals.py --check
    python3 scripts/normalize_room_portals.py --fix
"""

from __future__ import annotations

import argparse
import json
import sys
from collections import deque
from pathlib import Path
from typing import Any, Iterable

ROOT = Path(__file__).resolve().parents[1]
ROOM_PATH = ROOT / "godot" / "data" / "rooms_walk.json"
SCENES_PATH = ROOT / "reference" / "scene-events.json"

STEP_VECTORS = {
    "north": (0, -1),
    "south": (0, 1),
    "east": (1, 0),
    "west": (-1, 0),
}
DIRECTION_ORDER = ("north", "south", "east", "west")

# Connections that must stay one-way.  They are either one-way in the original
# game (drops from a ledge) or share a single physical door tile that the
# original resolves through scene state, which the remake cannot represent.
FORCE_ONE_WAY = {
    ("orig-3", "throne-hall"),
    ("orig-3", "orig-41"),
    ("gate-hall", "orig-65"),
    ("library-seal", "orig-50"),
    ("orig-32", "orig-50"),
    ("orig-38", "orig-50"),
    ("orig-53", "orig-50"),
    ("orig-66", "gate-approach"),
    ("clock-bridge", "orig-50"),
    ("orig-42", "orig-50"),
    ("orig-61", "orig-65"),
    ("orig-63", "orig-61"),
    ("orig-72", "orig-74"),
}

# Doors that the original has but the remake never wired.  (from_room, to_room,
# door tile, inside tile, label on this side, label on the far side).
EXTRA_DOORS = [
    ("clock-sanctum", "library-atrium", (7, 5), (7, 6), "前往忆之中央圆厅"),
    ("library-atrium", "clock-sanctum", (14, 17), (14, 16), "返回熄灭的炉座"),
]

# Connections with no original door at all; the previous hand edit invented
# them and they made the "walk down from the furnace" step leave the room
# through the wrong door.
REMOVED_PAIRS = {("clock-bridge", "clock-sanctum")}


def tile_of(value: Any) -> tuple[int, int] | None:
    if isinstance(value, (list, tuple)) and len(value) == 2:
        try:
            return (int(value[0]), int(value[1]))
        except (TypeError, ValueError):
            return None
    return None


def json_tile(tile: tuple[int, int]) -> list[int]:
    return [tile[0], tile[1]]


def is_walkable(room: dict[str, Any], tile: tuple[int, int]) -> bool:
    width = int(room.get("width", 0))
    height = int(room.get("height", 0))
    if not (0 <= tile[0] < width and 0 <= tile[1] < height):
        return False
    solid = room.get("solid", [])
    if not isinstance(solid, list) or tile[1] >= len(solid):
        return False
    row = str(solid[tile[1]])
    return tile[0] < len(row) and row[tile[0]] != "1"


def walkable_component(room: dict[str, Any], start: tuple[int, int]) -> set[tuple[int, int]]:
    if not is_walkable(room, start):
        return set()
    seen = {start}
    queue: deque[tuple[int, int]] = deque([start])
    while queue:
        x, y = queue.popleft()
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            neighbor = (x + dx, y + dy)
            if neighbor in seen or not is_walkable(room, neighbor):
                continue
            seen.add(neighbor)
            queue.append(neighbor)
    return seen


def reachable_tiles(
    room: dict[str, Any],
    start: tuple[int, int],
    blocked: set[tuple[int, int]],
) -> set[tuple[int, int]]:
    """Walkable tiles reachable from ``start`` without crossing ``blocked``."""
    if start in blocked or not is_walkable(room, start):
        return set()
    seen = {start}
    queue: deque[tuple[int, int]] = deque([start])
    while queue:
        x, y = queue.popleft()
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            neighbor = (x + dx, y + dy)
            if neighbor in seen or neighbor in blocked:
                continue
            if not is_walkable(room, neighbor):
                continue
            seen.add(neighbor)
            queue.append(neighbor)
    return seen


def main_floor(room: dict[str, Any]) -> set[tuple[int, int]]:
    spawn = tile_of(room.get("spawn_tile"))
    if spawn is not None:
        component = walkable_component(room, spawn)
        if component:
            return component
    best: set[tuple[int, int]] = set()
    width = int(room.get("width", 0))
    height = int(room.get("height", 0))
    for y in range(height):
        for x in range(width):
            component = walkable_component(room, (x, y))
            if len(component) > len(best):
                best = component
    return best


def step_direction(tile: tuple[int, int], spawn: tuple[int, int]) -> str:
    dx = tile[0] - spawn[0]
    dy = tile[1] - spawn[1]
    if abs(dx) >= abs(dy):
        return "east" if dx > 0 else "west"
    return "south" if dy > 0 else "north"


def adjacent_walkable(room: dict[str, Any], tile: tuple[int, int]) -> list[tuple[int, int]]:
    result: list[tuple[int, int]] = []
    for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
        neighbor = (tile[0] + dx, tile[1] + dy)
        if is_walkable(room, neighbor):
            result.append(neighbor)
    return result


def distance(a: tuple[int, int], b: tuple[int, int]) -> int:
    return abs(a[0] - b[0]) + abs(a[1] - b[1])


def trigger_tiles(room: dict[str, Any]) -> set[tuple[int, int]]:
    result: set[tuple[int, int]] = set()
    for raw_exit in room.get("exits", []) or []:
        if not isinstance(raw_exit, dict):
            continue
        tile = tile_of(raw_exit.get("tile"))
        if tile is not None:
            result.add(tile)
        for extra in raw_exit.get("tiles", []) or []:
            extra_tile = tile_of(extra)
            if extra_tile is not None:
                result.add(extra_tile)
    return result


def used_spawns(room: dict[str, Any], ignore: dict[str, Any] | None = None) -> set[tuple[int, int]]:
    result: set[tuple[int, int]] = set()
    for raw_exit in room.get("exits", []) or []:
        if not isinstance(raw_exit, dict) or raw_exit is ignore:
            continue
        spawn = tile_of(raw_exit.get("spawn_tile"))
        if spawn is not None:
            result.add(spawn)
    return result


def nearest_valid_tile(
    room: dict[str, Any],
    desired: tuple[int, int] | None,
    avoid: set[tuple[int, int]],
    floor: set[tuple[int, int]],
) -> tuple[int, int] | None:
    if desired is not None and desired in floor and desired not in avoid:
        return desired
    if not floor:
        return None
    anchor = desired or next(iter(floor))
    for tile in sorted(floor, key=lambda t: (distance(t, anchor), t[1], t[0])):
        if tile not in avoid:
            return tile
    return None


def choose_spawn(
    room: dict[str, Any],
    tile: tuple[int, int],
    avoid: set[tuple[int, int]],
    floor: set[tuple[int, int]],
    fallback: tuple[int, int] | None = None,
) -> tuple[int, int]:
    candidates = [n for n in adjacent_walkable(room, tile) if n != tile]
    if candidates:
        room_spawn = tile_of(room.get("spawn_tile")) or fallback or tile
        fresh = [n for n in candidates if n not in avoid] or candidates
        fresh.sort(key=lambda n: (distance(n, room_spawn), n[1], n[0]))
        return fresh[0]
    # Degenerate door tile with no walkable neighbour: fall back to the
    # closest walkable tile that is not the door itself.
    if fallback is not None and fallback in floor and fallback != tile:
        return fallback
    ordered = sorted(floor, key=lambda t: (distance(t, tile), t[1], t[0]))
    for candidate in ordered:
        if candidate != tile:
            return candidate
    return tile


def pick_door(
    room: dict[str, Any],
    preferred: Iterable[tuple[int, int] | None],
    avoid: set[tuple[int, int]],
    floor: set[tuple[int, int]],
) -> tuple[int, int] | None:
    for candidate in preferred:
        if candidate is None:
            continue
        if candidate in floor and candidate not in avoid:
            return candidate
    anchor = next((c for c in preferred if c is not None), None)
    return nearest_valid_tile(room, anchor, avoid, floor)


def preferred_reverse_tiles(room: dict[str, Any], other: str) -> list[tuple[int, int]]:
    """Best original evidence for the door in ``room`` that leads back to ``other``."""
    result: list[tuple[int, int]] = []
    for raw_transition in room.get("transitions", []) or []:
        if not isinstance(raw_transition, dict):
            continue
        if str(raw_transition.get("target_room", "")) != other:
            continue
        for key in ("source_door_tile", "source_door_raw_tile"):
            tile = tile_of(raw_transition.get(key))
            if tile is not None:
                result.append(tile)
    for group in room.get("door_groups", []) or []:
        if not isinstance(group, dict):
            continue
        if other not in (group.get("target_rooms") or []):
            continue
        tile = tile_of(group.get("tile"))
        if tile is not None:
            result.append(tile)
    return result


def load_original_scenes() -> dict[int, dict[str, Any]]:
    if not SCENES_PATH.exists():
        return {}
    data = json.loads(SCENES_PATH.read_text(encoding="utf-8"))
    scenes = data.get("scenes", [])
    if not isinstance(scenes, list):
        return {}
    return {
        int(scene["scene"]): scene
        for scene in scenes
        if isinstance(scene, dict) and "scene" in scene
    }


def original_perpendicular_span(
    room: dict[str, Any],
    exit_data: dict[str, Any],
    scenes: dict[int, dict[str, Any]],
    axis: int,
) -> tuple[int, int] | None:
    """Width of the original doorway, measured perpendicular to the exit step.

    ``reference/scene-events.json`` records the physical hotspot cells that fire
    a transition.  Their x (for north/south doors) or y (for east/west doors)
    range is the real doorway width; projecting that range onto the door row
    gives every tile the player can step on, without hand-listing any room.
    """
    tile = tile_of(exit_data.get("tile"))
    if tile is None or not scenes:
        return None
    target = str(exit_data.get("room", ""))
    refs = [exit_data, *exit_data.get("originalRoutes", [])]
    exact_coords = [
        tile_of(coord)
        for ref in refs
        for transition in scenes.get(ref.get("originalSourceScene"), {}).get("transitions", [])
        if transition.get("command_ref") == ref.get("originalCommand")
        for coord in (transition.get("source", {}).get("coords") or [])
    ]
    # A traced width comes from this exact door, never from a different doorway
    # on the same map simply because it happens to lead to the same room.
    if exact_coords:
        axis_values = [coord[axis] for coord in exact_coords if coord is not None]
        if axis_values and distance(tile, min((coord for coord in exact_coords if coord is not None), key=lambda coord: distance(tile, coord))) <= 6:
            return min(axis_values), max(axis_values)
    values: list[int] = []
    for raw_transition in room.get("transitions", []) or []:
        if not isinstance(raw_transition, dict):
            continue
        if str(raw_transition.get("target_room", "")) != target:
            continue
        scene = scenes.get(int(raw_transition.get("source_scene", -1)))
        if not isinstance(scene, dict):
            continue
        if int(scene.get("map", -1)) != int(room.get("source_map", -2)):
            continue
        for raw in scene.get("transitions", []) or []:
            if not isinstance(raw, dict):
                continue
            if raw.get("target_scene") != raw_transition.get("target_scene"):
                continue
            coords = (raw.get("source") or {}).get("coords")
            if not isinstance(coords, list):
                continue
            for coord in coords:
                candidate = tile_of(coord)
                if candidate is None:
                    continue
                # Hotspots of another doorway (or a hand-moved door on the far
                # side of the map) must not widen this one.
                if distance(candidate, tile) > 6:
                    continue
                value = candidate[axis]
                values.append(value)
    if not values:
        return None
    return min(values), max(values)


def derive_trigger_tiles(
    room: dict[str, Any],
    exit_data: dict[str, Any],
    scenes: dict[int, dict[str, Any]],
    floor: set[tuple[int, int]],
    occupied: set[tuple[int, int]],
) -> list[tuple[int, int]] | None:
    tile = tile_of(exit_data.get("tile"))
    spawn = tile_of(exit_data.get("spawn_tile"))
    if tile is None or spawn is None:
        return None
    axis = 0 if abs(tile[1] - spawn[1]) >= abs(tile[0] - spawn[0]) else 1
    span = original_perpendicular_span(room, exit_data, scenes, axis)
    if span is None:
        return None
    accepted = {tile}
    for step in (-1, 1):
        value = tile[axis] + step
        while span[0] <= value <= span[1]:
            candidate = (value, tile[1]) if axis == 0 else (tile[0], value)
            if candidate == spawn or candidate in occupied or candidate not in floor:
                break
            accepted.add(candidate)
            value += step
    if len(accepted) <= 1:
        return None
    return sorted(accepted, key=lambda t: (t[1], t[0]))


def exit_label(room: dict[str, Any], target_name: str, reverse: bool) -> str:
    prefix = "返回" if reverse else "前往"
    return prefix + target_name


def door_sort_key(exit_data: dict[str, Any]) -> tuple[int, int, int, str]:
    tile = tile_of(exit_data.get("tile")) or (0, 0)
    direction = normalize_direction_name(str(exit_data.get("direction", "")))
    order = DIRECTION_ORDER.index(direction) if direction in DIRECTION_ORDER else 0
    return (order, tile[1], tile[0], str(exit_data.get("room", "")))


def normalize_direction_name(value: str) -> str:
    mapping = {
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
    return mapping.get(value.strip().lower(), "")


def portal_destinations(exit_data: dict[str, Any]) -> set[str]:
    targets = {str(exit_data.get("room", ""))}
    targets.update(str(variant.get("room", "")) for variant in exit_data.get("originalRoutes", []))
    return targets - {""}


def build_reverse_index(
    exits_by_room: dict[str, list[dict[str, Any]]],
) -> dict[tuple[str, str], dict[str, Any]]:
    index: dict[tuple[str, str], dict[str, Any]] = {}
    for room_id, exits in exits_by_room.items():
        for exit_data in exits:
            for target in portal_destinations(exit_data):
                index.setdefault((room_id, target), exit_data)
    return index


def normalize(fix: bool) -> list[str]:
    data = json.loads(ROOM_PATH.read_text(encoding="utf-8"))
    rooms: dict[str, dict[str, Any]] = data.get("rooms", {})
    floors = {room_id: main_floor(room) for room_id, room in rooms.items()}
    problems: list[str] = []
    order_hint: dict[str, list[dict[str, Any]]] = {}

    for room_id, room in rooms.items():
        floor = floors[room_id]
        room_spawn = tile_of(room.get("spawn_tile")) or (0, 0)
        exits = [dict(e) for e in room.get("exits", []) if isinstance(e, dict)]
        # Trigger footprints are rebuilt later; only the primary door tiles are
        # authoritative while spawns are being repaired.
        for exit_data_raw in exits:
            exit_data_raw.pop("tiles", None)
        avoid_tiles = {
            tile
            for tile in (
                tile_of(exit_data_raw.get("tile")) for exit_data_raw in exits
            )
            if tile is not None
        }
        repaired: list[dict[str, Any]] = []
        used_spawn: set[tuple[int, int]] = set()
        for raw_exit in exits:
            exit_data = dict(raw_exit)
            target = str(exit_data.get("room", ""))
            if not target:
                problems.append(f"{room_id}: exit without target room")
                continue
            # Multi-tile doorways made accidental transitions trivial: the
            # approach tile was itself a trigger.  One door tile plus its
            # inside tile is enough.
            exit_data.pop("tiles", None)
            tile = tile_of(exit_data.get("tile"))
            spawn = tile_of(exit_data.get("spawn_tile"))
            if tile is None or tile not in floor:
                tile = nearest_valid_tile(room, tile or room_spawn, avoid_tiles - {tile}, floor)
                if tile is None:
                    problems.append(f"{room_id}: exit -> {target} has no usable door tile")
                    continue
                exit_data["tile"] = json_tile(tile)
            if (
                spawn is None
                or spawn == tile
                or spawn not in floor
                or distance(spawn, tile) != 1
                or spawn in avoid_tiles
            ):
                spawn = choose_spawn(
                    room, tile, used_spawn | avoid_tiles, floor, room_spawn
                )
                exit_data["spawn_tile"] = json_tile(spawn)
            used_spawn.add(spawn)
            exit_data["direction"] = step_direction(tile, spawn)
            repaired.append(exit_data)
        room["exits"] = repaired
        order_hint[room_id] = [str(e.get("room", "")) for e in repaired]

    # Drop invented connections before reciprocity is repaired.
    for room_id, room in rooms.items():
        kept: list[dict[str, Any]] = []
        for exit_data in room.get("exits", []):
            target = str(exit_data.get("room", ""))
            pair = (room_id, target) if (room_id, target) in REMOVED_PAIRS else (target, room_id)
            if pair in REMOVED_PAIRS:
                continue
            kept.append(exit_data)
        room["exits"] = kept

    exits_by_room = {room_id: room.get("exits", []) for room_id, room in rooms.items()}
    reverse_index = build_reverse_index(exits_by_room)

    def has_reverse(room_id: str, target: str) -> bool:
        return (target, room_id) in reverse_index

    # Explicit doors the original has but the remake never represented.
    for from_room, to_room, tile, spawn, label in EXTRA_DOORS:
        if from_room not in rooms or to_room not in rooms:
            problems.append(f"extra door references unknown room {from_room} -> {to_room}")
            continue
        if has_reverse(from_room, to_room):
            continue
        room = rooms[from_room]
        floor = floors[from_room]
        avoid = trigger_tiles(room)
        chosen_tile = pick_door(room, [tile], avoid, floor)
        if chosen_tile is None:
            problems.append(f"{from_room}: no usable tile for extra door -> {to_room}")
            continue
        chosen_spawn = spawn if spawn in adjacent_walkable(room, chosen_tile) else choose_spawn(
            room, chosen_tile, used_spawns(room), floor, tile_of(room.get("spawn_tile"))
        )
        exit_data = {
            "room": to_room,
            "label": label,
            "tile": json_tile(chosen_tile),
            "spawn_tile": json_tile(chosen_spawn),
            "direction": step_direction(chosen_tile, chosen_spawn),
        }
        room.setdefault("exits", []).append(exit_data)
        reverse_index[(from_room, to_room)] = exit_data
        problems.append(f"added door {from_room} -> {to_room} at {chosen_tile}")

    # Add the missing return door for every two-way connection.
    for room_id in list(rooms.keys()):
        room = rooms[room_id]
        for exit_data in list(room.get("exits", [])):
            target = str(exit_data.get("room", ""))
            if has_reverse(room_id, target):
                continue
            if (room_id, target) in FORCE_ONE_WAY:
                exit_data["one_way"] = True
                continue
            target_room = rooms.get(target)
            if target_room is None:
                continue
            floor = floors[target]
            avoid = trigger_tiles(target_room)
            candidate = pick_door(target_room, preferred_reverse_tiles(target_room, room_id), avoid, floor)
            if candidate is None or candidate in avoid:
                exit_data["one_way"] = True
                problems.append(
                    f"{room_id} -> {target}: kept one-way (no usable return door in {target})"
                )
                continue
            spawn = choose_spawn(
                target_room,
                candidate,
                used_spawns(target_room),
                floor,
                tile_of(target_room.get("spawn_tile")),
            )
            reverse_exit = {
                "room": room_id,
                "label": exit_label(target_room, str(room.get("name", room_id)), True),
                "tile": json_tile(candidate),
                "spawn_tile": json_tile(spawn),
                "direction": step_direction(candidate, spawn),
            }
            target_room.setdefault("exits", []).append(reverse_exit)
            reverse_index[(target, room_id)] = reverse_exit
            problems.append(
                f"added return door {target} -> {room_id} at {candidate} (inside {spawn})"
            )

    # Derive the full trigger footprint of every doorway from the original
    # hotspot width: a four-tile arch must fire from all four tiles.  This is
    # data-driven (scene-events.json), never a per-room hard-coded list.
    #
    # Doors can share a corridor (a scripted exit nested behind a real door),
    # and a walk-on trigger is solid for every other exit.  A widened footprint
    # is therefore only kept while it leaves every other door walkable; when
    # the full width would fence another exit off, the doorway falls back to
    # its single primary tile instead of creating an unreachable door.
    scenes = load_original_scenes()
    for room_id, room in rooms.items():
        floor = floors[room_id]
        exits = room.get("exits", [])
        room_spawn = tile_of(room.get("spawn_tile")) or (0, 0)
        primary = {
            tile_of(exit.get("tile"))
            for exit in exits
            if tile_of(exit.get("tile")) is not None
        }
        spawns = {
            tile_of(exit.get("spawn_tile"))
            for exit in exits
            if tile_of(exit.get("spawn_tile")) is not None
        }
        taken: set[tuple[int, int]] = set()
        primary_by_exit: dict[int, tuple[int, int]] = {}
        triggers: dict[int, set[tuple[int, int]]] = {}
        # Fixed order keeps repeats of --fix byte-identical: widening one door
        # first can change how far its neighbour may widen.
        ordered_exits = sorted(exits, key=door_sort_key)
        exit_order = [id(exit_data) for exit_data in ordered_exits]
        for index, exit_data in enumerate(ordered_exits):
            own = tile_of(exit_data.get("tile"))
            own_spawn = tile_of(exit_data.get("spawn_tile"))
            if own is None:
                continue
            others = ((primary | spawns) - {own, own_spawn}) | taken
            width_tiles = derive_trigger_tiles(room, exit_data, scenes, floor, others)
            accepted = set(width_tiles) if width_tiles else {own}
            primary_by_exit[id(exit_data)] = own
            triggers[id(exit_data)] = accepted
            taken |= accepted

        def shrink_occluded() -> bool:
            """Widen nothing that fences another exit off.

            Walk-on triggers are solid for unrelated exits, so a doorway that
            grew across a shared corridor can hide a nested door.  Whenever a
            door can no longer be reached, reset the widened door(s) that block
            it to their single primary tile.  Only shrinking ever happens, so
            the loop terminates; single-tile doors are the pre-existing
            baseline that always stays walkable.
            """
            changed = False
            for blocker in list(triggers):
                others = set().union(
                    *(
                        tiles
                        for other, tiles in triggers.items()
                        if other != blocker
                    )
                )
                reachable = reachable_tiles(room, room_spawn, others)
                if reachable & triggers[blocker]:
                    continue
                for candidate in exit_order:
                    if candidate == blocker:
                        continue
                    extra = triggers[candidate] - {primary_by_exit[candidate]}
                    if not extra:
                        continue
                    trial = set().union(
                        *(
                            ({primary_by_exit[other]} if other == candidate else tiles)
                            for other, tiles in triggers.items()
                            if other != blocker
                        )
                    )
                    if reachable_tiles(room, room_spawn, trial) & triggers[blocker]:
                        triggers[candidate] = {primary_by_exit[candidate]}
                        changed = True
                        break
                else:
                    for other, tiles in list(triggers.items()):
                        if other == blocker:
                            continue
                        if tiles - {primary_by_exit[other]}:
                            triggers[other] = {primary_by_exit[other]}
                            changed = True
            return changed

        while shrink_occluded():
            pass

        for exit_data in exits:
            accepted = triggers.get(id(exit_data))
            if not accepted:
                continue
            if len(accepted) > 1:
                exit_data["tiles"] = [
                    json_tile(tile) for tile in sorted(accepted, key=lambda t: (t[1], t[0]))
                ]
            else:
                exit_data.pop("tiles", None)

    # Mark / unmark one-way flags and recompute arrival tiles.
    for room_id, room in rooms.items():
        for exit_data in room.get("exits", []):
            target = str(exit_data.get("room", ""))
            back = reverse_index.get((target, room_id))
            if back is None:
                exit_data["one_way"] = True
                arrival = tile_of(exit_data.get("arrival_tile"))
                target_room = rooms.get(target)
                if target_room is not None:
                    floor = floors[target]
                    if arrival is None or arrival not in floor or arrival in trigger_tiles(target_room):
                        arrival = nearest_valid_tile(
                            target_room,
                            arrival or tile_of(target_room.get("spawn_tile")),
                            trigger_tiles(target_room),
                            floor,
                        )
                    if arrival is not None:
                        exit_data["arrival_tile"] = json_tile(arrival)
            else:
                exit_data.pop("one_way", None)
                expected = tile_of(exit_data.get("arrival_tile"))
                candidates = [
                    candidate for candidate in rooms[target].get("exits", [])
                    if room_id in portal_destinations(candidate)
                ]
                # One logical target can have more than one return doorway.
                # Keep an already valid explicit correspondence between them.
                best = min(candidates, key=lambda candidate: distance(
                    tile_of(candidate["spawn_tile"]), expected
                )) if expected is not None else back
                exit_data["arrival_tile"] = list(best["spawn_tile"])

    for room_id, room in rooms.items():
        exits = room.get("exits", [])
        rank = {name: index for index, name in enumerate(order_hint.get(room_id, []))}
        exits.sort(
            key=lambda e: (
                door_sort_key(e)[0],
                door_sort_key(e)[1],
                door_sort_key(e)[2],
                rank.get(str(e.get("room", "")), len(rank)),
            )
        )

    if fix:
        ROOM_PATH.write_text(
            json.dumps(data, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )
    return problems


def check() -> list[str]:
    data = json.loads(ROOM_PATH.read_text(encoding="utf-8"))
    rooms: dict[str, dict[str, Any]] = data.get("rooms", {})
    problems: list[str] = []
    floors = {room_id: main_floor(room) for room_id, room in rooms.items()}
    for room_id, room in rooms.items():
        floor = floors[room_id]
        seen_tiles: set[tuple[int, int]] = set()
        for index, exit_data in enumerate(room.get("exits", []) or []):
            target = str(exit_data.get("room", ""))
            target_room = rooms.get(target)
            if target_room is None:
                problems.append(f"{room_id}: exit {index} targets unknown room {target!r}")
                continue
            tile = tile_of(exit_data.get("tile"))
            spawn = tile_of(exit_data.get("spawn_tile"))
            if tile is None or tile not in floor:
                problems.append(f"{room_id} -> {target}: door tile {tile} is not on the main floor")
                continue
            if tile in seen_tiles:
                problems.append(f"{room_id} -> {target}: duplicate door tile {tile}")
            seen_tiles.add(tile)
            if spawn is None or spawn not in floor or distance(tile, spawn) != 1:
                problems.append(f"{room_id} -> {target}: spawn_tile {spawn} is not next to {tile}")
                continue
            width_tiles: list[tuple[int, int]] = []
            raw_width = exit_data.get("tiles")
            if raw_width is not None:
                if not isinstance(raw_width, list):
                    problems.append(f"{room_id} -> {target}: tiles must be a list")
                else:
                    for raw_tile in raw_width:
                        width_tile = tile_of(raw_tile)
                        if width_tile is None or width_tile not in floor:
                            problems.append(
                                f"{room_id} -> {target}: trigger tile {raw_tile} is not on the main floor"
                            )
                            continue
                        if width_tile == spawn:
                            problems.append(
                                f"{room_id} -> {target}: trigger tile {width_tile} is the spawn tile"
                            )
                        if width_tile in width_tiles:
                            problems.append(
                                f"{room_id} -> {target}: duplicate trigger tile {width_tile}"
                            )
                        width_tiles.append(width_tile)
                    if tile not in width_tiles:
                        problems.append(
                            f"{room_id} -> {target}: trigger tiles must include the door tile {tile}"
                        )
            for width_tile in width_tiles:
                if width_tile in seen_tiles and width_tile != tile:
                    problems.append(
                        f"{room_id} -> {target}: trigger tile {width_tile} is shared with another exit"
                    )
                seen_tiles.add(width_tile)
            expected_direction = step_direction(tile, spawn)
            stored_direction = normalize_direction_name(str(exit_data.get("direction", "")))
            if stored_direction != expected_direction:
                problems.append(
                    f"{room_id} -> {target}: direction {stored_direction!r} should be "
                    f"{expected_direction!r} (step {spawn} -> {tile})"
                )
            back = [
                e
                for e in target_room.get("exits", []) or []
                if isinstance(e, dict) and room_id in portal_destinations(e)
            ]
            if not back:
                if not bool(exit_data.get("one_way", False)):
                    problems.append(f"{room_id} -> {target}: missing return exit and not marked one_way")
                else:
                    arrival = tile_of(exit_data.get("arrival_tile"))
                    if arrival is None or not is_walkable(target_room, arrival):
                        problems.append(
                            f"{room_id} -> {target}: one-way arrival {arrival} is not walkable"
                        )
                continue
            if bool(exit_data.get("one_way", False)):
                problems.append(f"{room_id} -> {target}: marked one_way but has a return exit")
                continue
            arrival = tile_of(exit_data.get("arrival_tile"))
            expected_arrivals = {tile_of(candidate.get("spawn_tile")) for candidate in back}
            if arrival not in expected_arrivals:
                problems.append(
                    f"{room_id} -> {target}: arrival {arrival} should be the return spawn "
                    f"{sorted(expected_arrivals)}"
                )
            if arrival is not None and arrival in trigger_tiles(target_room):
                problems.append(f"{room_id} -> {target}: arrival {arrival} lands on a door tile")
    return problems


def main() -> int:
    parser = argparse.ArgumentParser(description="Normalize room door connections.")
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--check", action="store_true", help="report contract violations")
    group.add_argument("--fix", action="store_true", help="repair rooms_walk.json")
    args = parser.parse_args()
    if args.check:
        problems = check()
        for problem in problems:
            print(problem)
        print(f"PORTAL CHECK {'OK' if not problems else 'FAILED'} ({len(problems)} problems)")
        return 0 if not problems else 1
    problems = normalize(fix=True)
    for problem in problems:
        print(problem)
    print("PORTAL NORMALIZE DONE")
    return 0


if __name__ == "__main__":
    sys.exit(main())
