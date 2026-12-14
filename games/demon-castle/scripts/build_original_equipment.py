#!/usr/bin/env python3
"""Synchronize remake equipment properties with the original item table."""
from __future__ import annotations

import argparse
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "reference/scene-events.json"
OUTPUT = ROOT / "godot/data/game_data.json"

CLASSES = {
    0: [],
    1: ["kong", "william", "simpe", "barbara"],
    2: ["helen"],
    3: ["asura"],
}
STATS = {2: "hp", 4: "mp", 6: "atk", 7: "mag", 8: "def", 9: "mdef",
         10: "spd", 11: "crit", 12: "dodge", 13: "flee"}
ELEMENTS = {14: "fire", 15: "ice", 16: "lightning", 17: "holy"}
SLOTS = {10: "weapon", 11: "armor", 12: "relic"}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    source = json.loads(SOURCE.read_text(encoding="utf-8"))["tables"]
    old = OUTPUT.read_text(encoding="utf-8")
    data = json.loads(old)
    originals = {}
    for kind in ("items", "equipment"):
        for item_id, item in data[kind].items():
            if "originalItemId" not in item:
                continue
            original = int(item["originalItemId"])
            if original in originals:
                raise SystemExit(f"Duplicate originalItemId {original}: {originals[original]} / {item_id}")
            originals[original] = item_id

    for item_id, piece in data["equipment"].items():
        row = source["items"][str(piece["originalItemId"])]
        props = row["properties"]
        if len(props) < 3 or (len(props) - 3) % 3:
            raise SystemExit(f"Malformed equipment properties: {item_id}")
        wielder_class = props[1]
        bonus = {}
        elements = []
        for i in range(3, len(props), 3):
            attr, kind, value = props[i:i + 3]
            if kind == 4 and attr in ELEMENTS:
                if value:
                    elements.append(ELEMENTS[attr])
            elif kind in (1, 2) and attr in STATS:
                stat = STATS[attr] + ("_pct" if kind == 2 else "")
                bonus[stat] = value
            else:
                raise SystemExit(f"Unknown equipment attribute triple: {item_id} {props[i:i + 3]}")
        piece.update(
            name=row["name"], description=row["description"], price=row["price"],
            slot=SLOTS[row["type"]], wielderClass=wielder_class,
            allowed=CLASSES[wielder_class], bonus=bonus,
        )
        if elements:
            piece["elements"] = elements
        else:
            piece.pop("elements", None)

    for hero_id, hero in data["characters"].items():
        fighter = next(row for row in source["fighters"].values() if row["name"] == hero["name"])
        hero["wielderClass"] = fighter["values"][1]
        for slot, item_id in hero["startingEquipment"].items():
            piece = data["equipment"][item_id]
            if piece["slot"] != slot or (piece["allowed"] and hero_id not in piece["allowed"]):
                raise SystemExit(f"Invalid starting equipment: {hero_id} {slot} {item_id}")

    new = json.dumps(data, ensure_ascii=False, indent=2) + "\n"
    if args.check:
        if new != old:
            raise SystemExit("game_data.json equipment is stale; run without --check")
        print(f"EQUIPMENT CHECK OK ({len(data['equipment'])} equipment records)")
    elif new != old:
        OUTPUT.write_text(new, encoding="utf-8")


if __name__ == "__main__":
    main()
