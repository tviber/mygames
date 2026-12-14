#!/usr/bin/env python3
"""Generate original-faithful chest interactables from scene-events.json.

In the source game a chest is a sprite (sprite 30) sitting on top of a map
tile.  It starts closed; interacting deletes the sprite (`dsprite`) and grants
the loot.  The map tile underneath is the "opened chest" art (map tile 18).

The Godot remake baked the *opened* tile into the fullroom backgrounds but
never placed the closed chest sprite on top.  This script rebuilds the chest
layer as `chest` interactables so every chest is closed at first and becomes
open (with loot) on interaction, using the exact positions and loot from the
original scene events.

Output: godot/data/original_chests.json
"""
from __future__ import annotations

import argparse
import json
import re
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[1]
SCENE_EVENTS = ROOT / "reference" / "scene-events.json"
ROOMS_WALK = ROOT / "godot" / "data" / "rooms_walk.json"
GAME_DATA = ROOT / "godot" / "data" / "game_data.json"
OUTPUT = ROOT / "godot" / "data" / "original_chests.json"

# Original consumable item id -> remake item id.  Only ids that actually appear
# as chest loot in the scene events are listed; other ids map through
# `originalItemId` on items/equipment below.
ITEM_ID_MAP: dict[int, str] = {
    6: "potion",          # 红色药瓶
    7: "hi-potion",       # 红色大药瓶
    8: "ether",           # 蓝色药瓶
    9: "hi-ether",        # 蓝色大药瓶
    10: "revive-candle",  # 绿色药瓶
    11: "holy-water",     # 金色药瓶 (closest: full heal)
    12: "life-fruit",     # 生命果实
    13: "magic-fruit",    # 魔法果实
    14: "power-fruit",    # 力量果实
    15: "wisdom-fruit",   # 智慧果实
    16: "speed-fruit",    # 速度果实
    17: "courage-fruit",  # 勇气果实
    27: "orig-book-27",   # 炎之魔法书
    28: "orig-book-28",   # 冰之魔法书
    29: "orig-book-29",   # 雷之魔法书
    30: "orig-book-30",   # 光之魔法书
    39: "blood-rose",     # 炼金之书
}

# Non-loot sprite-30 objects that merely mention 找到/获得 but are not chests
# are filtered out by requiring item/money gain commands.  The "sealed chest"
# variants (payment to learn a skill) are real chests; their skill payment is
# intentionally dropped so the chest is openable in the free remake, keeping
# the actual loot.


def original_id_to_item(oid: int, remap: dict[int, str]) -> str | None:
    if oid in ITEM_ID_MAP:
        return ITEM_ID_MAP[oid]
    return remap.get(oid)


def parse_commands(sprite: dict[str, Any]) -> tuple[dict[str, Any], list[str], int, str]:
    """Return (loot, labels, trigger, locked_message) for a chest sprite."""
    commands = [str(c.get("raw", "")) for c in sprite.get("commands", [])]
    loot: dict[str, Any] = {"items": {}, "equipment": [], "gold": 0}
    labels: list[str] = []
    trigger = ""

    for raw in commands:
        m = re.match(r"item\s+(\d+)\s+(-?\d+)", raw)
        if m:
            oid, qty = int(m.group(1)), int(m.group(2))
            if qty > 0:
                labels.append("item:%d:%d" % (oid, qty))
            continue
        m = re.match(r"money\s+(-?\d+)", raw)
        if m:
            amount = int(m.group(1))
            if amount > 0:
                loot["gold"] += amount
            continue
        m = re.match(r"trigger\s+(\d+)", raw)
        if m:
            # Sealed chests have an early `trigger 116` for the paywall skill;
            # the last trigger belongs to the actual loot, which is the one we
            # want to record as this chest's opened flag.
            trigger = "orig-chest-trigger-%s" % m.group(1)
            continue
        if raw.startswith("info ") and ("找到" in raw or "获得" in raw):
            labels.append(raw[5:].strip("()（"))

    if loot["gold"] == 0:
        loot.pop("gold")
    if not loot["equipment"]:
        loot.pop("equipment")
    return loot, labels, trigger


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true", help="Only verify the generated file is current")
    args = parser.parse_args()

    events = json.loads(SCENE_EVENTS.read_text(encoding="utf-8"))
    rooms_doc = json.loads(ROOMS_WALK.read_text(encoding="utf-8"))
    rooms = rooms_doc["rooms"] if "rooms" in rooms_doc else rooms_doc
    game_data = json.loads(GAME_DATA.read_text(encoding="utf-8"))

    # original item id -> remake id
    remap: dict[int, str] = {}
    for item_id, item in game_data.get("items", {}).items():
        if "originalItemId" in item:
            remap[int(item["originalItemId"])] = item_id
    for equip_id, equip in game_data.get("equipment", {}).items():
        if "originalItemId" in equip:
            remap[int(equip["originalItemId"])] = equip_id

    # scene number -> list of room ids that use it
    scene_to_rooms: dict[int, list[str]] = {}
    for room_id, room in rooms.items():
        for scene in room.get("source_scenes", []):
            scene_to_rooms.setdefault(int(scene), []).append(room_id)

    generated: dict[str, list[dict[str, Any]]] = {}
    unresolved: list[tuple[int, int]] = []

    for scene in events.get("scenes", []):
        scene_no = int(scene["scene"])
        target_rooms = scene_to_rooms.get(scene_no, [])
        if not target_rooms:
            continue
        for sprite in scene.get("sprites", []):
            if str(sprite.get("sprite")) != "30":
                continue
            commands = [str(c.get("raw", "")) for c in sprite.get("commands", [])]
            joined = " ".join(commands)
            if not (("找到" in joined or "获得" in joined) and ("item " in joined or "money " in joined)):
                continue
            # Prayer/gambling altars are not chests; the remake handles its
            # prayer service separately.  Sealed chests ("learn skill" paywall)
            # ARE real chests: the paywall is intentionally dropped so they are
            # openable in the free remake, keeping their original loot/trigger.
            if "祈祷" in joined:
                continue
            loot, labels, trigger = parse_commands(sprite)
            resolved_loot: dict[str, Any] = {"items": {}, "equipment": [], "gold": loot.get("gold", 0)}
            for label in labels:
                m = re.match(r"item:(\d+):(\d+)", label)
                if not m:
                    continue
                oid, qty = int(m.group(1)), int(m.group(2))
                mapped = original_id_to_item(oid, remap)
                if mapped is None:
                    unresolved.append((scene_no, oid))
                    continue
                if mapped in game_data.get("equipment", {}):
                    resolved_loot["equipment"].append(mapped)
                else:
                    resolved_loot["items"][mapped] = resolved_loot["items"].get(mapped, 0) + qty
            if not resolved_loot["items"]:
                resolved_loot.pop("items")
            if not resolved_loot["equipment"]:
                resolved_loot.pop("equipment")
            if resolved_loot.get("gold", 0) == 0:
                resolved_loot.pop("gold")
            if not resolved_loot:
                continue

            description_labels = [l for l in labels if not l.startswith("item:")]
            description = "".join(description_labels)
            description = description.replace("(", "").replace(")", "")
            description = description.replace("（", "").replace("）", "")
            # sprite 30 is a sheet whose frame index lives in binary_fields[3]:
            # frame 1 = red/gold closed chest, frame 3 = dark purple chest.
            # Every other frame index on a loot chest falls back to variant 1.
            binary_fields = sprite.get("binary_fields", [])
            frame = int(binary_fields[3]) if len(binary_fields) > 3 else 1
            variant = "3" if frame == 3 else "1"
            for room_id in target_rooms:
                room = rooms[room_id]
                tile = [int(sprite.get("x", -1)), int(sprite.get("y", -1))]
                if tile[0] < 0 or tile[1] < 0:
                    continue
                if tile[0] >= int(room.get("width", 0)) or tile[1] >= int(room.get("height", 0)):
                    continue
                chest_id = "orig-chest-%d-%d-%d" % (scene_no, tile[0], tile[1])
                entry: dict[str, Any] = {
                    "id": chest_id,
                    "tile": tile,
                    "label": description or "开启宝箱",
                    "variant": variant,
                    "loot": resolved_loot,
                    # Use a per-chest id as the opened flag.  The source-game
                    # trigger ids are shared between chests (e.g. scene 113's
                    # two final chests both end on trigger 101), so using them
                    # directly would open two chests at once.
                    "flag": chest_id,
                }
                if trigger:
                    entry["trigger"] = trigger
                generated.setdefault(room_id, []).append(entry)

    # Deduplicate by (room, tile), preferring the entry with the richest loot.
    for room_id in generated:
        best: dict[tuple[int, int], dict[str, Any]] = {}
        for entry in generated[room_id]:
            key = (entry["tile"][0], entry["tile"][1])
            prev = best.get(key)
            if prev is None or len(json.dumps(entry["loot"])) > len(json.dumps(prev["loot"])):
                best[key] = entry
        generated[room_id] = [best[k] for k in sorted(best)]

    payload = {
        "source": "reference/scene-events.json (sprites with sprite=30 and loot commands)",
        "note": (
            "Chests start closed. Interacting grants the original loot and sets "
            "a per-chest opened flag (the chest id), revealing the opened-chest "
            "tile baked into the background. variant 1 = red/gold chest, "
            "variant 3 = dark purple chest."
        ),
        "rooms": generated,
    }
    text = json.dumps(payload, ensure_ascii=False, indent=2) + "\n"

    if args.check:
        if not OUTPUT.exists() or OUTPUT.read_text(encoding="utf-8") != text:
            raise SystemExit("original_chests.json is stale; run without --check")
        print("CHEST CHECK OK")
        return

    OUTPUT.write_text(text, encoding="utf-8")
    total = sum(len(v) for v in generated.values())
    print("wrote %s: %d chests in %d rooms" % (OUTPUT.relative_to(ROOT), total, len(generated)))
    if unresolved:
        print("WARNING unresolved item ids:", sorted(set(unresolved)))


if __name__ == "__main__":
    main()
