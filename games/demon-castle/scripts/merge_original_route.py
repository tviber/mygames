from __future__ import annotations

import argparse
import copy
import json
import shutil
from collections import deque
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[1]
GAME_PATH = ROOT / "godot" / "data" / "game_data.json"
WALK_PATH = ROOT / "godot" / "data" / "rooms_walk.json"
ROUTE_PATH = ROOT / "analysis" / "route-plan.json"
EVENTS_PATH = ROOT / "analysis" / "scene-events.json"
MANIFEST_PATH = ROOT / "godot" / "data" / "room_map_manifest.json"
BACKUP_PATH = ROOT / "analysis" / "game_data.before-route-merge.json"
REPORT_PATH = ROOT / "analysis" / "route-merge-report.md"

FINAL_MAZE_CHAPTER = 7
POSTGAME_CHAPTER = 8
TIMEGATE_CHAPTER = 9

AREA_DEFS: dict[str, dict[str, Any]] = {
    "castle": {
        "id": "castle",
        "name": "血月城堡",
        "english": "THE CRIMSON CASTLE",
        "numeral": "II",
        "description": "被血月照亮的巨大城堡，石廊、沙龙与藏书塔层层相叠。",
        "accent": "#c96a4a",
    },
    "graveyard": {
        "id": "graveyard",
        "name": "忘川墓园",
        "english": "THE GRAVEYARD",
        "numeral": "I",
        "description": "白色墓碑与旧礼拜堂散落在月色下，安静却并不空无一人。",
        "accent": "#6d8da8",
    },
    "sanctuary": {
        "id": "sanctuary",
        "name": "圣者礼拜堂",
        "english": "THE SANCTUARY",
        "numeral": "IV",
        "description": "彩窗与圣光仍然眷顾的石造圣所，是旅人少有的喘息之地。",
        "accent": "#e0b968",
    },
    "huts": {
        "id": "huts",
        "name": "记忆小屋",
        "english": "THE HUTS OF MEMORY",
        "numeral": "V",
        "description": "森林边缘的木屋与灯火，收留着不愿被血月带走的名字。",
        "accent": "#88a562",
    },
    "maze": {
        "id": "maze",
        "name": "无尽回廊",
        "english": "THE ENDLESS MAZE",
        "numeral": "VII",
        "description": "空间在镜面与门扉之间折叠，脚下的路比看上去更长。",
        "accent": "#7b6bc4",
    },
    "timegate": {
        "id": "timegate",
        "name": "时之回廊",
        "english": "THE TIME GATE",
        "numeral": "IX",
        "description": "被星光与符文切开的回廊，通往不属于此刻的房间。",
        "accent": "#54b8c7",
    },
    "variants": {
        "id": "variants",
        "name": "试炼之间",
        "english": "THE TRIAL CHAMBERS",
        "numeral": "VIII",
        "description": "原版遗留的试炼地图，只有在血月落幕后才会显露。",
        "accent": "#8a9bb8",
    },
}

AREA_ENCOUNTERS: dict[str, list[str]] = {
    "gate": ["gate-patrol", "gate-gargoyle"],
    "graveyard": ["graveyard-patrol", "gate-gargoyle"],
    "castle": ["castle-watch", "castle-mirrors", "castle-ember"],
    "clocktower": ["clock-ember", "clock-guard", "clock-mixed"],
    "gallery": ["gallery-mirrors", "gallery-wraiths"],
    "library": ["library-void", "library-abyss"],
    "sanctuary": ["sanctuary-echoes", "clock-guard"],
    "huts": ["huts-memory", "gallery-wraiths"],
    "catacomb": ["catacomb-bones", "catacomb-wraith", "catacomb-depths"],
    "maze": ["maze-phantoms", "throne-void", "library-void"],
    "timegate": ["timegate-echoes", "throne-void"],
    "variants": ["variants-trial", "library-abyss"],
}

NEW_ENCOUNTERS: dict[str, dict[str, Any]] = {
    "graveyard-patrol": {
        "id": "graveyard-patrol",
        "name": "墓园巡夜",
        "subtitle": "旧墓碑之间传来甲胄相碰的轻响。",
        "enemies": ["bone-knight", "bone-knight"],
    },
    "castle-watch": {
        "id": "castle-watch",
        "name": "城堡巡夜",
        "subtitle": "烛火照不到的廊柱后，守夜者已经等候多时。",
        "enemies": ["bone-knight", "gargoyle"],
    },
    "castle-mirrors": {
        "id": "castle-mirrors",
        "name": "镜中的访客",
        "subtitle": "镜面先一步映出了你的动作，却没有映出你的影子。",
        "enemies": ["mirror-knight", "wraith"],
    },
    "castle-ember": {
        "id": "castle-ember",
        "name": "炉火余烬",
        "subtitle": "熄灭的壁炉重新燃起，灰烬中站起带翼的轮廓。",
        "enemies": ["ember-gargoyle", "bone-knight"],
    },
    "sanctuary-echoes": {
        "id": "sanctuary-echoes",
        "name": "圣堂回声",
        "subtitle": "祈祷声在穹顶下反复回荡，渐渐变成了别的声音。",
        "enemies": ["abyss-wraith", "mirror-knight"],
    },
    "huts-memory": {
        "id": "huts-memory",
        "name": "灯火旧梦",
        "subtitle": "窗纸上的影子并不属于屋里的任何一个人。",
        "enemies": ["wraith", "abyss-wraith"],
    },
    "maze-phantoms": {
        "id": "maze-phantoms",
        "name": "回廊幻影",
        "subtitle": "同一个拐角已经走过三次，第四次却站着新的东西。",
        "enemies": ["abyss-wraith", "mirror-knight"],
    },
    "timegate-echoes": {
        "id": "timegate-echoes",
        "name": "时之残响",
        "subtitle": "不属于此地的战斗被符文重新播放。",
        "enemies": ["abyss-wraith", "abyss-wraith"],
    },
    "variants-trial": {
        "id": "variants-trial",
        "name": "试炼守门人",
        "subtitle": "被遗忘的房间里，守门人仍在执行早已结束的试炼。",
        "enemies": ["mirror-knight", "ember-gargoyle"],
    },
}

SEARCH_LOOT: dict[str, dict[str, Any]] = {
    "orig-40": {
        "id": "sanctuary-offering",
        "label": "查看圣堂的供物",
        "description": "祭坛边留着朝圣者未能带走的药品，像是专门为后来者准备的。",
        "loot": {"items": {"hi-potion": 2, "ether": 2}},
    },
    "orig-50": {
        "id": "memory-hut-chest",
        "label": "打开记忆屋的旧箱",
        "description": "箱盖内侧刻着几个早已褪色的名字，里面放着干净的换洗衣物与一枚护符。",
        "loot": {"equipment": ["relic-moon"], "items": {"hi-ether": 2}},
    },
    "orig-55": {
        "id": "william-tomb",
        "label": "查看威廉的墓志",
        "description": "石棺旁放着一件叠得整齐的旧披风，仿佛主人只是暂时离开。",
        "loot": {"equipment": ["armor-william-redeemed"], "items": {"revive-candle": 1}},
    },
    "orig-74": {
        "id": "final-time-chest",
        "label": "开启时之尽头的宝箱",
        "description": "箱中同时放着数件不属于同一时代的宝物，最上方是一封没有署名的信。",
        "loot": {
            "equipment": [
                "weapon-kong-moon",
                "weapon-helen-aurora",
                "armor-barbara-eden",
                "relic-clockheart",
            ],
            "items": {"hi-potion": 5, "hi-ether": 3, "revive-candle": 2},
            "gold": 2400,
        },
    },
}

SHOP_ROOMS = {"orig-39", "orig-46", "orig-50", "orig-51", "orig-104", "orig-105", "orig-106"}
SAFE_PRAYER_ROOMS = {"orig-39", "orig-40", "orig-41", "orig-50", "orig-51"}

MANUAL_ROUTE_EXITS: dict[str, list[dict[str, Any]]] = {
    "throne-antechamber": [
        {
            "room": "orig-64",
            "label": "踏入隐藏的镜门",
            "direction": "north",
            "tile": [9, 7],
            "spawn_tile": [9, 8],
            "target_tile": [1, 15],
            "arrival_tile": [1, 15],
            "target_scene": 80,
            "door_group_id": "manual:throne-antechamber:mirror-gate",
        }
    ]
}


def load_json(path: Path) -> dict[str, Any]:
    with path.open("r", encoding="utf-8") as handle:
        payload = json.load(handle)
    if not isinstance(payload, dict):
        raise ValueError(f"{path} does not contain a JSON object")
    return payload


def chapter_of(route_rooms: dict[str, Any], room_id: str) -> int:
    room = route_rooms.get(room_id, {})
    return int(room.get("chapter", 0) or 0)


def gate_for_exit(
    source_id: str,
    target_id: str,
    route_rooms: dict[str, Any],
) -> tuple[dict[str, Any] | None, str]:
    source_chapter = chapter_of(route_rooms, source_id)
    target_chapter = chapter_of(route_rooms, target_id)
    if target_chapter == FINAL_MAZE_CHAPTER and source_chapter != FINAL_MAZE_CHAPTER:
        return (
            {"flags": ["sigilIce", "sigilFire"]},
            "霜与火的圣印尚未共鸣，门后的回廊仍沉在血月之下。",
        )
    if target_chapter >= POSTGAME_CHAPTER and source_chapter < POSTGAME_CHAPTER:
        return (
            {"flags": ["draculaDefeated"]},
            "血月未落，这扇门还不属于此刻。",
        )
    return None, ""


def route_exit_payload(
    source_id: str,
    exit_data: dict[str, Any],
    route_rooms: dict[str, Any],
    preserve_requirement: bool,
) -> dict[str, Any]:
    target_id = str(exit_data.get("room", ""))
    payload: dict[str, Any] = {
        "room": target_id,
        "label": str(exit_data.get("label", "")),
        "direction": str(exit_data.get("direction", "")),
        "tile": list(exit_data.get("tile", [])),
        "spawn_tile": list(exit_data.get("spawn_tile", [])),
        "arrival_tile": list(exit_data.get("arrival_tile", [])),
        "target_tile": list(exit_data.get("target_tile", [])),
        "target_scene": exit_data.get("target_scene"),
        "door_group_id": str(exit_data.get("door_group_id", "")),
    }
    requirement = copy.deepcopy(exit_data.get("requires")) if preserve_requirement else None
    locked_message = str(exit_data.get("lockedMessage", ""))
    gate_requirement, gate_message = gate_for_exit(source_id, target_id, route_rooms)
    if requirement and gate_requirement:
        flags = list(requirement.get("flags", []))
        for flag in gate_requirement.get("flags", []):
            if flag not in flags:
                flags.append(flag)
        requirement = {"flags": flags}
    elif gate_requirement:
        requirement = gate_requirement
        locked_message = gate_message
    if requirement:
        payload["requires"] = requirement
        if locked_message:
            payload["lockedMessage"] = locked_message
    return payload


def append_unique_exit(exits: list[dict[str, Any]], payload: dict[str, Any]) -> bool:
    target = str(payload.get("room", ""))
    for existing in exits:
        if str(existing.get("room", "")) == target:
            return False
    exits.append(payload)
    return True


def tile_key(value: Any) -> tuple[int, int] | None:
    if not isinstance(value, list) or len(value) < 2:
        return None
    try:
        return int(value[0]), int(value[1])
    except (TypeError, ValueError):
        return None


def main() -> int:
    parser = argparse.ArgumentParser(description="Merge the original 78-map route into game_data.json.")
    parser.add_argument("--dry-run", action="store_true", help="Validate and report without writing.")
    args = parser.parse_args()

    game = load_json(GAME_PATH)
    route = load_json(ROUTE_PATH)
    route_rooms: dict[str, Any] = route.get("rooms", {})
    walk = load_json(WALK_PATH) if WALK_PATH.exists() else {}
    walk_rooms: dict[str, Any] = walk.get("rooms", {})

    old_rooms: dict[str, Any] = game.get("rooms", {})
    old_ids = set(old_rooms)
    route_ids = set(route_rooms)
    new_ids = route_ids - old_ids
    intentional_unreachable = {
        str(entry.get("id", ""))
        for entry in route.get("summary", {}).get("unreachable_rooms", [])
        if isinstance(entry, dict) and entry.get("id")
    }
    missing_route = old_ids - route_ids
    if missing_route:
        raise RuntimeError(f"Existing rooms absent from route plan: {sorted(missing_route)}")

    if not args.dry_run and not BACKUP_PATH.exists():
        shutil.copyfile(GAME_PATH, BACKUP_PATH)

    merged_game = copy.deepcopy(game)
    areas = merged_game.setdefault("areas", {})
    for area_id, definition in AREA_DEFS.items():
        areas.setdefault(area_id, definition)

    encounters = merged_game.setdefault("encounters", {})
    for encounter_id, definition in NEW_ENCOUNTERS.items():
        encounters.setdefault(encounter_id, definition)

    merged_rooms: dict[str, Any] = {}
    added_exits: list[tuple[str, str, str]] = []
    metadata_errors: list[str] = []

    for room_id in route.get("room_order", []):
        if room_id not in route_rooms:
            continue
        route_room = route_rooms[room_id]
        is_new = room_id in new_ids
        if is_new:
            chapter = int(route_room.get("chapter", 0) or 0)
            area = str(route_room.get("area") or route_room.get("audio_area") or "castle")
            if area not in areas:
                area = "castle"
            spawn = list(route_room.get("spawn_tile", [0, 0]))
            safe = room_id in SAFE_PRAYER_ROOMS
            danger = 0.0 if safe else min(0.6, 0.1 + chapter * 0.045)
            room_name = route_room.get("name") or route_room.get("original_name") or f"原版地图 {route_room.get('source_map')}"
            description = str(areas.get(area, {}).get("description", "被血月遗忘的一角。"))
            if route_room.get("chapter_name"):
                description = f"{description} 原版区域：{route_room.get('chapter_name')}。"
            room: dict[str, Any] = {
                "id": room_id,
                "area": area,
                "name": room_name,
                "subtitle": f"原版地图 {route_room.get('source_map')} · 第 {chapter} 章",
                "description": description,
                "danger": danger,
                "exits": [],
                "map": {
                    "x": spawn[0] if len(spawn) > 0 else 0,
                    "y": spawn[1] if len(spawn) > 1 else 0,
                    "floor": chapter,
                },
                "map_id": int(route_room.get("source_map", 0)),
                "atlas_id": int(route_room.get("atlas_id", 0)),
                "spawn_tile": spawn,
                "chapter": chapter,
                "safe": safe,
                "prayer": room_id in SAFE_PRAYER_ROOMS,
                "shop": room_id in SHOP_ROOMS,
                "encounters": [] if safe else list(AREA_ENCOUNTERS.get(area, ["castle-watch"])),
                "music": str(route_room.get("music", "")),
            }
            if room_id in SEARCH_LOOT:
                room["search"] = copy.deepcopy(SEARCH_LOOT[room_id])
            if room_id in intentional_unreachable:
                room["unreachableByDesign"] = True
        else:
            room = copy.deepcopy(old_rooms[room_id])
            if room_id.startswith("orig-"):
                extension_area = str(route_room.get("area") or route_room.get("audio_area") or "castle")
                if extension_area in areas:
                    room["area"] = extension_area
                if route_room.get("music"):
                    room["music"] = str(route_room.get("music"))
                if route_room.get("spawn_tile"):
                    room["spawn_tile"] = list(route_room["spawn_tile"])
            old_walk_room = walk_rooms.get(room_id, {})
            old_walk_exits = {
                str(entry.get("room", "")): entry
                for entry in old_walk_room.get("exits", [])
                if isinstance(entry, dict)
            }
            current_exits: list[dict[str, Any]] = []
            for raw_exit in room.get("exits", []):
                if not isinstance(raw_exit, dict):
                    continue
                exit_data = copy.deepcopy(raw_exit)
                target = str(exit_data.get("room", ""))
                walk_exit = old_walk_exits.get(target, {})
                if "tile" not in exit_data and walk_exit.get("tile"):
                    exit_data["tile"] = list(walk_exit["tile"])
                if "spawn_tile" not in exit_data and walk_exit.get("spawn_tile"):
                    exit_data["spawn_tile"] = list(walk_exit["spawn_tile"])
                current_exits.append(exit_data)
            room["exits"] = current_exits
            room["map_id"] = int(route_room.get("source_map", room.get("map_id", 0)))
            room["atlas_id"] = int(route_room.get("atlas_id", room.get("atlas_id", 0)))
            if walk_rooms.get(room_id, {}).get("spawn_tile"):
                room["spawn_tile"] = list(walk_rooms[room_id]["spawn_tile"])
            room["chapter"] = int(route_room.get("chapter", room.get("chapter", 0)) or 0)
            if room_id in intentional_unreachable:
                room["unreachableByDesign"] = True

        existing_targets = {
            str(entry.get("room", ""))
            for entry in room.get("exits", [])
            if isinstance(entry, dict)
        }
        for route_exit in route_room.get("exits", []):
            if not isinstance(route_exit, dict):
                continue
            target_id = str(route_exit.get("room", ""))
            if not target_id or target_id not in route_rooms:
                metadata_errors.append(f"{room_id}: route exit targets missing room {target_id!r}")
                continue
            if not is_new and target_id not in new_ids:
                continue
            payload = route_exit_payload(room_id, route_exit, route_rooms, preserve_requirement=not is_new)
            if append_unique_exit(room["exits"], payload):
                added_exits.append((room_id, target_id, str(payload.get("door_group_id", ""))))
            existing_targets.add(target_id)
        for manual_exit in MANUAL_ROUTE_EXITS.get(room_id, []):
            payload = route_exit_payload(room_id, manual_exit, route_rooms, preserve_requirement=False)
            if append_unique_exit(room["exits"], payload):
                added_exits.append((room_id, str(payload.get("room", "")), str(payload.get("door_group_id", ""))))

        merged_rooms[room_id] = room

    extras = [room_id for room_id in old_ids if room_id not in merged_rooms]
    for room_id in extras:
        merged_rooms[room_id] = copy.deepcopy(old_rooms[room_id])

    merged_game["rooms"] = merged_rooms
    merged_game["prayerRooms"] = sorted(
        room_id for room_id, room in merged_rooms.items() if bool(room.get("prayer"))
    )
    merged_game["routePlan"] = {
        "source": "analysis/route-plan.json",
        "roomOrder": list(route.get("room_order", [])),
        "totalOriginalMaps": int(route.get("summary", {}).get("map_files", 0) or 0),
        "mainlineRoomCount": len(old_ids),
    }

    by_target: dict[str, set[str]] = {}
    for source, target, _door in added_exits:
        by_target.setdefault(target, set()).add(source)

    manifest = {
        "source": "analysis/route-plan.json",
        "generatedBy": "scripts/merge_original_route.py",
        "roomOrder": list(route.get("room_order", [])),
        "rooms": {
            room_id: {
                "source_map": int(route_rooms[room_id].get("source_map", 0)),
                "atlas_id": int(route_rooms[room_id].get("atlas_id", 0)),
                "chapter": int(route_rooms[room_id].get("chapter", 0) or 0),
                "area": str(route_rooms[room_id].get("area") or route_rooms[room_id].get("audio_area") or "castle"),
            }
            for room_id in route.get("room_order", [])
            if room_id in route_rooms
        },
    }

    traversal = build_reachability(merged_rooms, "gate-approach")
    unreachable = sorted(set(merged_rooms) - traversal)
    intentional = sorted(room_id for room_id in unreachable if merged_rooms[room_id].get("unreachableByDesign"))
    accidental = sorted(set(unreachable) - set(intentional))

    report_lines = [
        "# Original Route Merge",
        "",
        f"- Existing curated rooms: `{len(old_ids)}`",
        f"- Original route rooms: `{len(route_ids)}`",
        f"- Newly added rooms: `{len(new_ids)}`",
        f"- Merged room total: `{len(merged_rooms)}`",
        f"- Added route exits from curated rooms: `{len(added_exits)}`",
        f"- Reachable from `gate-approach`: `{len(traversal)}`",
        f"- Intentionally unreachable (original/route artefacts): `{len(intentional)}`",
        f"- Accidental unreachable: `{len(accidental)}`",
        f"- Metadata errors: `{len(metadata_errors)}`",
        "",
        "## New Room Entrances",
        "",
    ]
    for target in sorted(by_target):
        report_lines.append(f"- `{target}` <- " + ", ".join(f"`{source}`" for source in sorted(by_target[target])))
    report_lines.extend(["", "## Unreachable", ""])
    for room_id in unreachable:
        kind = "intentional" if merged_rooms[room_id].get("unreachableByDesign") else "ACCIDENTAL"
        report_lines.append(f"- `{room_id}`: {kind}")
    report_lines.extend(["", "## Checks", ""])
    if metadata_errors:
        report_lines.extend(f"- ERROR {message}" for message in metadata_errors)
    else:
        report_lines.append("- All route exits resolve to merged rooms.")
    if accidental:
        report_lines.append("- Some rooms are unexpectedly unreachable; inspect before shipping.")
    else:
        report_lines.append("- No accidental unreachable rooms.")
    report_lines.append("")

    if not args.dry_run:
        GAME_PATH.write_text(json.dumps(merged_game, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        MANIFEST_PATH.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    REPORT_PATH.write_text("\n".join(report_lines), encoding="utf-8")

    print(f"rooms={len(merged_rooms)} new={len(new_ids)} added_exits={len(added_exits)}")
    print(f"reachable={len(traversal)} unreachable={len(unreachable)} intentional={len(intentional)} accidental={len(accidental)}")
    if metadata_errors:
        for message in metadata_errors:
            print(f"ERROR {message}")
        return 1
    if accidental:
        for room_id in accidental:
            print(f"WARN accidental unreachable: {room_id}")
    print(f"report={REPORT_PATH.relative_to(ROOT)}")
    return 0


def build_reachability(rooms: dict[str, Any], start: str) -> set[str]:
    if start not in rooms:
        return set()
    seen = {start}
    queue: deque[str] = deque([start])
    while queue:
        room_id = queue.popleft()
        for raw_exit in rooms[room_id].get("exits", []):
            if not isinstance(raw_exit, dict):
                continue
            target = str(raw_exit.get("room", ""))
            if target in rooms and target not in seen:
                seen.add(target)
                queue.append(target)
    return seen


if __name__ == "__main__":
    raise SystemExit(main())
