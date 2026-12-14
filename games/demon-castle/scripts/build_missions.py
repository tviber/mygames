#!/usr/bin/env python3
"""Build ``godot/data/missions.json`` from ``reference/scene-events.json``.

The original game drives its quest log with two scene-script opcodes:

* ``amission <id> <text>``  -- registers the mission description text.
* ``smission <id> <state>`` -- sets the mission state (1 = 进行中, 2 = 已完成).

Every mission command lives in one of three places inside a scene:

* ``scenes[].script.commands``      (entry script, ``source_ref`` = ``entry``)
* ``scenes[].sprites[].commands``  (``source_ref`` = ``sprite:<index>``)
* ``scenes[].hotspots[].commands`` (``source_ref`` = ``hotspot:<index>``)

``scenes[].entry_commands`` mirrors ``scenes[].script.commands`` and is
ignored on purpose so every command is counted exactly once.

The script is deterministic: identical inputs always produce a byte-identical
``missions.json`` (no timestamps, stable ordering, no set iteration).

Usage::

    python3 scripts/build_missions.py            # write the json
    python3 scripts/build_missions.py --check    # verify it is up to date
    python3 scripts/build_missions.py --print    # print a compact table
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path
from typing import Any, Iterable

ROOT = Path(__file__).resolve().parents[1]
SOURCE_JSON = ROOT / "reference" / "scene-events.json"
ROOMS_JSON = ROOT / "godot" / "data" / "rooms_walk.json"
OUTPUT_JSON = ROOT / "godot" / "data" / "missions.json"

SCHEMA_VERSION = "missions/v1"
MISSION_OPS = ("amission", "smission")
STATE_LABELS = {"0": "未开启（原作菜单显示 ???）", "1": "进行中", "2": "已完成"}
BRIEF_LENGTH = 30

EVENT_RE = re.compile(r"^event\[(\d+)\]$")
ITEM_RE = re.compile(r"^item\[(\d+),(-?\d+)\]$")
MONEY_RE = re.compile(r"^money<(-?\d+)$")
EQUAL_RE = re.compile(r"^(choice|pay|result|random|verify)=(-?\d+)$")
NEW_MISSION_BANNER = "(新任务开启"


# ---------------------------------------------------------------------------
# loading helpers
# ---------------------------------------------------------------------------


def load_json(path: Path) -> Any:
    with path.open("r", encoding="utf-8") as handle:
        return json.load(handle)


def iter_rooms(rooms_doc: Any) -> Iterable[tuple[str, dict]]:
    """Yield ``(room_id, room_dict)`` from rooms_walk.json (dict or list)."""
    rooms = rooms_doc.get("rooms") if isinstance(rooms_doc, dict) else rooms_doc
    if isinstance(rooms, dict):
        for room_id, room in rooms.items():
            if isinstance(room, dict):
                yield str(room_id), room
    elif isinstance(rooms, list):
        for room in rooms:
            if isinstance(room, dict) and "id" in room:
                yield str(room["id"]), room


def build_scene_room_map(rooms_doc: Any) -> dict[int, list[str]]:
    """scene number -> sorted list of room ids whose ``source_scenes`` hold it."""
    mapping: dict[int, list[str]] = {}
    for room_id, room in iter_rooms(rooms_doc):
        for scene in room.get("source_scenes") or []:
            try:
                scene_number = int(scene)
            except (TypeError, ValueError):
                continue
            bucket = mapping.setdefault(scene_number, [])
            if room_id not in bucket:
                bucket.append(room_id)
    for bucket in mapping.values():
        bucket.sort()
    return mapping


# ---------------------------------------------------------------------------
# command blocks
# ---------------------------------------------------------------------------


def iter_blocks(scene: dict) -> Iterable[dict]:
    """Yield the three command blocks of a scene in a stable order."""
    script = scene.get("script") or {}
    yield {
        "kind": "entry",
        "source_ref": str(script.get("source_ref") or "entry"),
        "sprite_index": None,
        "hotspot_index": None,
        "sprite_name": None,
        "sprite_art": None,
        "coords": None,
        "commands": list(script.get("commands") or []),
    }
    for sprite in scene.get("sprites") or []:
        yield {
            "kind": "sprite",
            "source_ref": str(sprite.get("source_ref") or f"sprite:{sprite.get('index')}"),
            "sprite_index": sprite.get("index"),
            "hotspot_index": None,
            "sprite_name": sprite.get("name"),
            "sprite_art": sprite.get("sprite"),
            "coords": None,
            "commands": list(sprite.get("commands") or []),
        }
    for hotspot in scene.get("hotspots") or []:
        yield {
            "kind": "hotspot",
            "source_ref": str(hotspot.get("source_ref") or f"hotspot:{hotspot.get('index')}"),
            "sprite_index": None,
            "hotspot_index": hotspot.get("index"),
            "sprite_name": None,
            "sprite_art": None,
            "coords": hotspot.get("coords"),
            "commands": list(hotspot.get("commands") or []),
        }


def parse_guard(raw: str) -> dict:
    """Parse one guard expression (``a&b``) into structured terms."""
    terms: list[dict] = []
    for part in str(raw).split("&"):
        token = part.strip()
        if not token:
            continue
        negated = token.startswith("!")
        body = token[1:] if negated else token
        match = EVENT_RE.fullmatch(body)
        if match:
            terms.append({"type": "event", "id": int(match.group(1)), "negated": negated})
            continue
        match = ITEM_RE.fullmatch(body)
        if match:
            terms.append(
                {
                    "type": "item",
                    "id": int(match.group(1)),
                    "count": int(match.group(2)),
                    "negated": negated,
                }
            )
            continue
        match = MONEY_RE.fullmatch(body)
        if match:
            terms.append({"type": "money_lt", "amount": int(match.group(1)), "negated": negated})
            continue
        match = EQUAL_RE.fullmatch(body)
        if match:
            terms.append(
                {"type": match.group(1), "value": int(match.group(2)), "negated": negated}
            )
            continue
        terms.append({"type": "unknown", "raw": token, "negated": negated})
    return {"raw": str(raw), "terms": terms}


def guard_items(guards: Iterable[str]) -> list[int]:
    found: list[int] = []
    for guard in guards:
        for term in parse_guard(guard)["terms"]:
            if term["type"] == "item" and not term["negated"] and term["id"] not in found:
                found.append(term["id"])
    return sorted(found)


def guard_events(guards: Iterable[str]) -> tuple[list[int], list[int]]:
    """Return ``(required_event_ids, forbidden_event_ids)``."""
    required: list[int] = []
    forbidden: list[int] = []
    for guard in guards:
        for term in parse_guard(guard)["terms"]:
            if term["type"] != "event":
                continue
            bucket = forbidden if term["negated"] else required
            if term["id"] not in bucket:
                bucket.append(term["id"])
    return sorted(required), sorted(forbidden)


def guard_choices(guards: Iterable[str]) -> list[int]:
    found: list[int] = []
    for guard in guards:
        for term in parse_guard(guard)["terms"]:
            if term["type"] == "choice" and term["value"] not in found:
                found.append(term["value"])
    return sorted(found)


def block_signature(block: dict) -> tuple:
    """Signature used to detect duplicated sprite/hotspot scripts."""
    return tuple(
        (str(command.get("raw")), tuple(command.get("guards") or []))
        for command in block["commands"]
    )


def make_entry(
    scene: dict,
    block: dict,
    command: dict,
    room_map: dict[int, list[str]],
) -> dict:
    guards = [str(value) for value in (command.get("guards") or [])]
    guard_key = tuple(guards)
    sets_events: list[int] = []
    banner = False
    for other in block["commands"]:
        other_guards = tuple(str(value) for value in (other.get("guards") or []))
        if other_guards != guard_key:
            continue
        if other.get("op") == "trigger":
            args = other.get("args") or []
            if len(args) > 1:
                try:
                    event_id = int(args[1])
                except (TypeError, ValueError):
                    continue
                if event_id not in sets_events:
                    sets_events.append(event_id)
        raw = str(other.get("raw") or "")
        if other.get("op") == "info" and NEW_MISSION_BANNER in raw:
            banner = True

    scene_number = int(scene["scene"])
    entry: dict[str, Any] = {
        "scene": scene_number,
        "scene_name": scene.get("name"),
        "source_ref": block["source_ref"],
        "kind": block["kind"],
        "sprite_index": block["sprite_index"],
        "hotspot_index": block["hotspot_index"],
        "command_index": command.get("index"),
        "raw": str(command.get("raw") or ""),
        "guards": guards,
        "guards_parsed": [parse_guard(guard) for guard in guards],
        "room_ids": list(room_map.get(scene_number, [])),
    }
    if block["kind"] == "sprite":
        entry["sprite_name"] = block["sprite_name"]
        entry["sprite_art"] = block["sprite_art"]
    if block["kind"] == "hotspot":
        entry["coords"] = block["coords"]
    if command.get("op") == "smission":
        args = command.get("args") or []
        try:
            entry["state"] = int(args[2])
        except (IndexError, TypeError, ValueError):
            entry["state"] = None
    entry["sets_events"] = sets_events
    entry["new_mission_banner"] = banner
    return entry


def mission_text(command: dict) -> str:
    args = command.get("args") or []
    return " ".join(str(value) for value in args[2:]).strip()


def mission_id_of(command: dict) -> str | None:
    args = command.get("args") or []
    if len(args) < 2:
        return None
    try:
        return str(int(args[1]))
    except (TypeError, ValueError):
        return None


# ---------------------------------------------------------------------------
# notes
# ---------------------------------------------------------------------------


def build_notes(
    mission: dict,
    duplicate_blocks: list[tuple[int, list[str]]],
    room_map: dict[int, list[str]],
    unparsed: list[str],
) -> str:
    notes: list[str] = []
    grants = mission["grants"]
    completes = mission["completes"]
    starts = [entry for entry in completes if entry.get("state") == 1]
    finishes = [entry for entry in completes if entry.get("state") == 2]

    if not grants:
        notes.append("原作没有 amission 指令，任务文本缺失（仅由 smission 驱动）")
    elif len(mission["texts"]) > 1:
        notes.append(f"同一 id 有 {len(mission['texts'])} 条 amission 文本，text 取第一条")
    if not completes:
        notes.append("原作没有 smission 指令，任务状态不会变化")
    if not starts:
        notes.append("没有 smission <id> 1，任务不会进入进行中")
    if not finishes:
        notes.append("没有 smission <id> 2，任务在原作中不会变为已完成")
    if len(starts) > 1:
        notes.append(f"有 {len(starts)} 处开启指令（同一任务多处可激活）")
    if len(finishes) > 1:
        notes.append(f"有 {len(finishes)} 处完成指令（任一触发即完成）")

    scenes = sorted({entry["scene"] for entry in grants + completes})
    if len(scenes) == 1 and grants and completes:
        notes.append("开启与完成都发生在同一场景")

    for scene_number in scenes:
        if scene_number not in room_map:
            notes.append(f"scene {scene_number} 在 rooms_walk.json 中没有对应房间")

    duplicated = [
        f"scene {scene}（{', '.join(refs)}）" for scene, refs in duplicate_blocks
    ]
    if duplicated:
        notes.append("重复触发点（脚本完全相同的多个精灵/热点）：" + "、".join(duplicated))

    items = sorted({item for entry in grants + completes for item in guard_items(entry["guards"])})
    if items:
        notes.append("触发需要持有原作道具 id：" + "、".join(str(item) for item in items))
    required: list[int] = []
    forbidden: list[int] = []
    choices: list[int] = []
    for entry in grants + completes:
        req, forb = guard_events(entry["guards"])
        for value in req:
            if value not in required:
                required.append(value)
        for value in forb:
            if value not in forbidden:
                forbidden.append(value)
        for value in guard_choices(entry["guards"]):
            if value not in choices:
                choices.append(value)
    if required:
        notes.append("需要事件旗标已置位：" + "、".join(f"event[{v}]" for v in sorted(required)))
    if forbidden:
        notes.append("需要事件旗标未置位：" + "、".join(f"event[{v}]" for v in sorted(forbidden)))
    if choices:
        notes.append("需在 choose 中选择第 " + "、".join(str(v) for v in sorted(choices)) + " 项")

    if unparsed:
        notes.append("存在无法解析的 guards：" + "、".join(sorted(set(unparsed))))

    return "；".join(notes)


# ---------------------------------------------------------------------------
# main build
# ---------------------------------------------------------------------------


def build_missions(source_doc: dict, room_map: dict[int, list[str]]) -> dict:
    scenes = sorted(source_doc.get("scenes") or [], key=lambda item: int(item["scene"]))

    missions: dict[str, dict] = {}
    duplicate_refs: dict[str, dict[tuple, list[str]]] = {}
    unparsed_by_mission: dict[str, list[str]] = {}
    amission_count = 0
    smission_count = 0

    for scene in scenes:
        for block in iter_blocks(scene):
            signature = block_signature(block)
            for command in block["commands"]:
                op = command.get("op")
                if op not in MISSION_OPS:
                    continue
                mission_id = mission_id_of(command)
                if mission_id is None:
                    continue
                if op == "amission":
                    amission_count += 1
                else:
                    smission_count += 1

                mission = missions.setdefault(
                    mission_id,
                    {
                        "id": mission_id,
                        "text": "",
                        "texts": [],
                        "grants": [],
                        "completes": [],
                    },
                )
                entry = make_entry(scene, block, command, room_map)
                if op == "amission":
                    text = mission_text(command)
                    if text and text not in mission["texts"]:
                        mission["texts"].append(text)
                    mission["grants"].append(entry)
                else:
                    mission["completes"].append(entry)

                if block["kind"] != "entry":
                    key = (int(scene["scene"]), signature)
                    refs = duplicate_refs.setdefault(mission_id, {}).setdefault(key, [])
                    if block["source_ref"] not in refs:
                        refs.append(block["source_ref"])

                for guard in entry["guards"]:
                    for term in parse_guard(guard)["terms"]:
                        if term["type"] == "unknown":
                            unparsed_by_mission.setdefault(mission_id, []).append(guard)

    ordered_ids = sorted(missions, key=lambda value: int(value))
    expected_ids = [str(int(value)) for value in (source_doc.get("summary") or {}).get("mission_ids", [])]

    payload_missions: dict[str, dict] = {}
    for order, mission_id in enumerate(ordered_ids, start=1):
        mission = missions[mission_id]
        grants = mission["grants"]
        completes = mission["completes"]
        texts = mission["texts"]
        scenes_used = sorted({entry["scene"] for entry in grants + completes})
        room_ids = sorted({room for entry in grants + completes for room in entry["room_ids"]})
        start_scenes = sorted({e["scene"] for e in completes if e.get("state") == 1})
        finish_scenes = sorted({e["scene"] for e in completes if e.get("state") == 2})

        record: dict[str, Any] = {
            "id": mission_id,
            "order": order,
            "text": texts[0] if texts else "",
            "texts": texts,
            "grants": grants,
            "completes": completes,
            "grant_scenes": sorted({entry["scene"] for entry in grants}),
            "start_scenes": start_scenes,
            "finish_scenes": finish_scenes,
            "room_ids": room_ids,
        }
        duplicate_blocks = sorted(
            (scene_number, refs)
            for (scene_number, _signature), refs in duplicate_refs.get(mission_id, {}).items()
            if len(refs) > 1
        )
        record["notes"] = build_notes(
            record,
            duplicate_blocks,
            room_map,
            unparsed_by_mission.get(mission_id, []),
        )
        payload_missions[mission_id] = record

    missing = [value for value in expected_ids if value not in payload_missions]
    extra = [value for value in ordered_ids if value not in expected_ids]
    scenes_without_room = sorted(
        {
            scene_number
            for mission in payload_missions.values()
            for scene_number in mission["grant_scenes"] + mission["start_scenes"] + mission["finish_scenes"]
            if scene_number not in room_map
        }
    )

    summary = {
        "mission_count": len(payload_missions),
        "expected_mission_ids": expected_ids,
        "missing_mission_ids": missing,
        "extra_mission_ids": extra,
        "amission_command_count": amission_count,
        "smission_command_count": smission_count,
        "missions_without_grant": [i for i in ordered_ids if not payload_missions[i]["grants"]],
        "missions_without_start": [i for i in ordered_ids if not payload_missions[i]["start_scenes"]],
        "missions_without_finish": [i for i in ordered_ids if not payload_missions[i]["finish_scenes"]],
        "scenes_without_room": scenes_without_room,
        "unparsed_guards": sorted(
            {guard for guards in unparsed_by_mission.values() for guard in guards}
        ),
        "briefs": {
            mission_id: payload_missions[mission_id]["text"][:BRIEF_LENGTH]
            for mission_id in ordered_ids
        },
        "notes": (
            "全部 amission 文本都在 scene 125（新游戏开场）entry 脚本里注册且无 guards，"
            "任务实际激活由 smission <id> 1 触发；状态 0=未开启（原作菜单显示 ???）。"
            "scene 名取自 scene-events.json 的 name 字段（首个 info 文本），"
            "房间名以 rooms_walk.json 的 original_name 为准。"
        ),
    }

    return {
        "schema_version": SCHEMA_VERSION,
        "source": "reference/scene-events.json",
        "rooms_source": "godot/data/rooms_walk.json",
        "states": STATE_LABELS,
        "order": ordered_ids,
        "missions": payload_missions,
        "summary": summary,
    }


def render(payload: dict) -> str:
    return json.dumps(payload, ensure_ascii=False, indent=2) + "\n"


def print_table(payload: dict) -> None:
    for mission_id in payload["order"]:
        mission = payload["missions"][mission_id]
        grants = ",".join(str(value) for value in mission["grant_scenes"]) or "-"
        starts = ",".join(str(value) for value in mission["start_scenes"]) or "-"
        finishes = ",".join(str(value) for value in mission["finish_scenes"]) or "-"
        print(
            f"{mission_id:>3} | {mission['text'][:BRIEF_LENGTH]:<30} | "
            f"grant {grants:<4} | start {starts:<6} | finish {finishes:<6} | "
            f"rooms {','.join(mission['room_ids']) or '-'}"
        )


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="verify the json is up to date")
    parser.add_argument("--print", dest="show", action="store_true", help="print a compact table")
    args = parser.parse_args()

    source_doc = load_json(SOURCE_JSON)
    room_map = build_scene_room_map(load_json(ROOMS_JSON)) if ROOMS_JSON.exists() else {}
    payload = build_missions(source_doc, room_map)
    text = render(payload)

    if args.show:
        print_table(payload)

    if args.check:
        if not OUTPUT_JSON.exists():
            print(f"missing {OUTPUT_JSON}", file=sys.stderr)
            return 1
        current = OUTPUT_JSON.read_text(encoding="utf-8")
        if current != text:
            print(f"{OUTPUT_JSON} is out of date", file=sys.stderr)
            return 1
        print(f"{OUTPUT_JSON} is up to date")
        return 0

    OUTPUT_JSON.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT_JSON.write_text(text, encoding="utf-8")
    summary = payload["summary"]
    print(
        f"wrote {OUTPUT_JSON.relative_to(ROOT)}: {summary['mission_count']} missions "
        f"(amission {summary['amission_command_count']}, smission {summary['smission_command_count']}), "
        f"missing {summary['missing_mission_ids'] or 'none'}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
