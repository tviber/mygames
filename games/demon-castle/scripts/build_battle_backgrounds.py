#!/usr/bin/env python3
"""Trace battle backdrops to the original scene/fighter tables."""
import argparse
import json
from collections import defaultdict
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
MAPS = range(101, 112)
# Per-frame cuts retain the top architecture and enough foreground for the sprites.
CROP_TOP = {101: 0, 102: 0, 103: 8, 104: 0, 105: 28, 106: 8,
            107: 0, 108: 0, 109: 35, 110: 12, 111: 0}


def load(path):
    return json.loads((ROOT / path).read_text())


def build():
    rosters = load("godot/data/game_data.json")
    rooms = load("godot/data/rooms_walk.json")["rooms"]
    scenes = load("reference/scene-events.json")["scenes"]
    ids = {key: item.get("originalFighterId") for key, item in rosters["enemies"].items()}
    uses = defaultdict(set)
    scene_index = {}
    for room_id, room in rooms.items():
        if re.fullmatch(r"orig-10[1-9]|orig-11[01]", room_id):
            continue
        for encounter in room.get("encounters", []) + [room.get("event", {}).get("encounter")]:
            if encounter:
                uses[encounter].add(room_id)
        for point in room.get("interactables", []):
            if point.get("encounter"):
                uses[point["encounter"]].add(room_id)

    for scene in scenes:
        choices = []
        for fight in scene.get("fights", []):
            choices.append({
                "kind": "fight", "scene": scene["scene"], "source_map": scene["map"],
                "ref": fight["command_ref"], "battle_map_id": fight["battle_background"],
                "enemies": sorted(e["id"] for e in fight["enemies"]),
            })
        random = scene.get("random_encounter")
        if random:
            choices.append({
                "kind": "random", "scene": scene["scene"], "source_map": scene["map"],
                "ref": "random_encounter", "battle_map_id": random["battle_background"],
                "enemies": sorted(random["possible_enemy_ids"]),
            })
        if choices:
            scene_index[str(scene["scene"])] = choices

    records = [choice for choices in scene_index.values() for choice in choices]
    encounters, unmapped = {}, {}
    areas = defaultdict(lambda: defaultdict(set))

    def match(enemy_ids, map_id, kinds):
        if not enemy_ids or None in enemy_ids:
            return []
        results = []
        for kind in kinds:
            for c in records:
                if c["kind"] != kind or (map_id is not None and c["source_map"] != map_id):
                    continue
                if kind == "fight" and sorted(enemy_ids) == c["enemies"]:
                    results.append(c)
                elif kind == "random" and set(enemy_ids) <= set(c["enemies"]):
                    results.append(c)
            if results:
                return results
        return results

    def collapse(candidates):
        maps = {c["battle_map_id"] for c in candidates}
        if len(maps) != 1 or not maps <= set(MAPS):
            return {}
        return {"battle_map_id": maps.pop(), "evidence": candidates}

    for room_id, room in rooms.items():
        area = room.get("area", "")
        if not area:
            continue
        for choice in records:
            if choice["kind"] == "random" and choice["source_map"] == room["source_map"]:
                areas[area][choice["battle_map_id"]].add(choice["scene"])

    for key, encounter in rosters["encounters"].items():
        enemies = [ids.get(e) for e in encounter.get("enemies", [])]
        room_ids = set(uses[key])
        embedded_map = re.match(r"orig-map-(\d+)-", key)
        if embedded_map:
            room_ids.update(rid for rid, room in rooms.items() if room["source_map"] == int(embedded_map[1])
                            and not re.fullmatch(r"orig-10[1-9]|orig-11[01]", rid))
        per_room = {}
        local_candidates = []
        for room_id in sorted(room_ids):
            options = match(enemies, rooms[room_id]["source_map"], ["fight", "random"])
            local_candidates.extend(options)
            if exact := collapse(options):
                per_room[room_id] = exact
        # Only use a globally exact scripted formation as wildcard if local
        # evidence is absent. A coincidental enemy in a different random table
        # is not enough evidence to place an unassigned encounter.
        global_candidates = local_candidates or match(enemies, None, ["fight"])
        default = collapse(global_candidates)
        encounters[key] = {"original_enemy_ids": enemies, "rooms": per_room, **default}
        if not default or len(per_room) != len(room_ids):
            unmapped[key] = {
                "fallback": "options.background, then runtime area's legacy backdrop",
                "reason": ("one or more runtime enemies has no original fighter ID" if None in enemies else
                           "source candidates disagree across scenes" if global_candidates and not default else
                           "no source fight/roster explicitly matches every known room"),
                "rooms_without_match": sorted(room_ids - per_room.keys()),
            }

    return {
        "source": {
            "scene_snapshot": "reference/scene-events.json",
            "assets": {str(n): {"image": f"reference/battle/raw-{n}.png",
                               "crop": [0, CROP_TOP[n], 960, 540], "output": [1920, 1080]}
                       for n in MAPS},
        },
        "scenes": scene_index,
        "encounters": encounters,
        "areas": {area: {str(n): sorted(seen) for n, seen in sorted(maps.items())}
                  for area, maps in sorted(areas.items())},
        "unmapped": unmapped,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--render", action="store_true", help="also generate 11 WebP images with Pillow")
    args = parser.parse_args()
    expected = build()
    out = ROOT / "godot/data/battle_backgrounds.json"
    text = json.dumps(expected, ensure_ascii=False, indent=2) + "\n"
    if args.check:
        assert out.read_text() == text, "battle background mapping must be regenerated"
        assert all((ROOT / f"godot/assets/backgrounds/battle-{n}.webp").is_file() for n in MAPS)
    else:
        out.write_text(text)
    if args.render:
        from PIL import Image
        for n in MAPS:
            top = CROP_TOP[n]
            image = Image.open(ROOT / f"reference/battle/raw-{n}.png")
            assert image.size == (960, 1088)
            image = image.crop((0, top, 960, top + 540)).resize((1920, 1080), Image.Resampling.NEAREST)
            image.save(ROOT / f"godot/assets/backgrounds/battle-{n}.webp", lossless=True)
    print(f"{len(expected['encounters'])} encounters, {len(expected['unmapped'])} with documented fallback")


if __name__ == "__main__":
    main()
