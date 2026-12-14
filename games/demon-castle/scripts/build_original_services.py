#!/usr/bin/env python3
"""Regenerate source NPC records and place their references in rooms_walk."""
from __future__ import annotations

import argparse
from copy import deepcopy
import json
import re
from collections import defaultdict, deque
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / "godot/data"
SERVICES = DATA / "original_services.json"
ROOMS = DATA / "rooms_walk.json"
SOURCE = ROOT / "reference/scene-events.json"

SPECIAL = {
    (4, 0): "task", (4, 1): "task", (11, 0): "task", (15, 1): "task",
    (22, 0): "magic", (23, 0): "enhance", (23, 1): "enhance",
    (25, 4): "gift", (25, 6): "task", (29, 0): "teleport", (29, 1): "gift",
    (31, 2): "task", (39, 1): "gift", (39, 2): "prayer",
    (44, 0): "gift", (45, 0): "magic", (45, 4): "gift",
    (46, 0): "gift", (46, 2): "synthesis", (46, 3): "exchange",
    (49, 0): "gift", (51, 6): "prayer", (51, 11): "prayer", (51, 13): "gift",
    (51, 14): "prayer", (51, 16): "teleport", (51, 17): "gift", (51, 18): "gift",
    (40, 4): "gift", (53, 0): "gift", (103, 0): "magic", (104, 3): "gift", (105, 1): "magic",
    (113, 0): "task", (113, 1): "task",
}
COSTS = {2: 0, 31: 50, 32: 150, 53: 300}
BUTTONS = {
    "save": "保存", "heal": "回复", "heal-save": "存档与回复",
    "gift": "领取", "task": "确认", "magic": "学习", "teleport": "传送",
}
OP_HIDDEN = {"if", "end", "control", "delay", "psound", "show", "clear", "backward",
             "map", "dsprite", "asprite", "play", "prepay", "payment", "equip",
             "screen", "black", "choose", "amission", "smission", "random"}


def contents(path):
    return json.loads(path.read_text())


def write(path, obj):
    path.write_text(json.dumps(obj, ensure_ascii=False, indent=2) + "\n")


def commands(raw):
    return [
        {"op": c["op"], "args": c["args"][1:], "guards": c.get("guards", []), "raw": c["raw"]}
        for c in raw if c["op"] not in OP_HIDDEN
    ]


def free_start(row, title, choice=-1, **extra):
    return {"label": title, "action": "script", "choice": choice, **extra}


def get_options(scene, p, service):
    n = p["index"]
    if (scene, n) == (103, 0):
        return [free_start(p, f"{label} · 20000 G", i) for i, label in enumerate(("回复术", "水晶墙", "祝福"))]
    if (scene, n) == (46, 3):
        return [free_start(p, f"{label}宝石 ×5", i) for i, label in enumerate("红黄蓝绿紫黑")]
    if service == "heal-save":
        cost = COSTS[scene]
        ops = [
            {"label": "保存", "action": "save"},
            {"label": f"回复 · {cost} G" if cost else "回复", "action": "heal", "cost": cost},
        ]
        if scene != 2:
            target = {31: 8, 32: 104, 53: 106}[scene]
            ops.append({"label": "传送", "action": "teleport", "scene": target, "cost": 0})
        return ops
    if service in ("shop", "prayer", "dialogue"):
        return []
    choices = []
    for c in p["commands"]:
        if c["op"] == "choose" and not any(g.startswith("choice=") for g in c.get("guards", [])):
            choices = c["args"][-1].split("|")
            break
    if choices:
        if scene == 22 or scene == 45:
            labels = [f"{label} · 消耗对应魔法书" for label in choices]
        elif scene == 23:
            labels = [f"{label} · 水晶石 + 500 G" for label in choices]
        elif (scene, n) == (46, 2):
            labels = [f"{label} · 配方材料 + 10000 G" if i < 2 else label for i,label in enumerate(choices)]
        else:
            labels = choices
        return [free_start(p, label, i) for i, label in enumerate(labels)
                if label and label not in ("取消", "离开")]
    return [free_start(p, BUTTONS.get(service, "确认"))]


def sprite_page(scene, sprite, service):
    """Map sprite IDs (one-based in script commands) to the visible event page."""
    page = {}
    for cmd in scene["script"]["commands"]:
        args = cmd["args"]
        if len(args) < 2 or args[1] != str(sprite["index"] + 1):
            continue
        if cmd["op"] == "msprite" and len(args) >= 4:
            page["position"] = [int(args[2]), int(args[3])]
        if cmd["op"] == "dsprite" or (cmd["op"] == "show" and args[2:] == ["0"]):
            guard = re.fullmatch(r"(!?)event\[(\d+)\]", "&".join(cmd["guards"]))
            if guard:
                page["show_if_event" if guard[1] else "hide_if_event"] = int(guard[2])
    # A book is a temporary map tile, not an attribute of sprite art 42.
    # Match both halves of the swap. This includes the alchemy book (art 30)
    # but excludes gifts found by searching static shelves and furniture.
    if service == "gift":
        cell = ["0", str(sprite["x"]), str(sprite["y"])]
        for cmd in scene["script"]["commands"]:
            if cmd["op"] != "map" or cmd["args"][1:4] != cell:
                continue
            guard = re.fullmatch(r"!event\[(\d+)\]", "&".join(cmd["guards"]))
            if guard and any(
                c["op"] == "map" and c["args"][1:4] == cell and c["guards"] == cmd["guards"]
                and (cmd["args"][4], c["args"][4]) in {("109", "55"), ("60", "65")}
                for c in sprite["commands"]
            ):
                page.update(book_tile=int(cmd["args"][4]), hide_if_event=int(guard[1]))
    if service in ("shop", "prayer") and int(sprite["sprite"]) == 30:
        # The service command belongs to the front of the counter. Its fairy
        # has no commands and stands two tiles behind that interaction.
        for actor in scene["sprites"]:
            if (int(actor["sprite"]), actor["x"], actor["y"]) == (19, sprite["x"], sprite["y"] - 2):
                page.update(visual_tile=[actor["x"], actor["y"]], visual_art=19)
    # Playtest override: omit the roaming blue hint fairy, not the later story NPCs.
    if scene["scene"] in (50, 105) and int(sprite["sprite"]) == 17 and (sprite["x"], sprite["y"]) == (13, 10):
        page["hidden"] = True
    return page


def compile_services(source, service_data):
    shops = service_data["shops"]
    prayers = service_data["prayers"]
    service_data["mapping_notes"] = {
        "original_items": "使用 DataDB.original_item_target；未映射库存不静默替代。",
        "shops": "按场景和独立店铺引用选择商品；不回退到全局商品并集。",
        "payment": "运营商付费门槛改为免费确认，保留正常游戏金币和材料代价。",
    }
    shops_by = {}
    for key in ("orig-104", "orig-105", "orig-106"):
        service_data["rooms"].pop(key, None)
    service_data["rooms"]["orig-50"].pop("notes", None)
    service_data["rooms"]["orig-50"]["shop_refs_by_scene"] = {
        str(n): [k for k, v in shops.items() if v["source_scene"] == n]
        for n in (50, 104, 105, 106, 107)
    }
    for room in service_data["rooms"].values():
        room.pop("shop_interactables", None)
    for ref, shop in shops.items():
        shops_by[(shop["source_scene"], shop["source_ref"].rsplit(":", 1)[0])] = ref
    for p in shops["scene-26-main"]["stock"]:
        p["limit"] = 1
    stone = prayers["scene-39-stone-oracle"]
    stone["enabled"] = True
    stone.pop("unavailable_reason", None)
    stone["consume_original_items"] = stone["requires_original_items"]
    npcs, entry, victories, unlocks = {}, {}, {}, {}
    for s in source["scenes"]:
        scene = s["scene"]
        scene_id = str(scene)
        if scene in (7, 25, 42, 107):
            entry[scene_id] = commands(s["script"]["commands"])
        for raw in s["hotspots"]:
            if any(c["op"] == "smission" for c in raw["commands"]) and any(c["op"] == "fight" for c in raw["commands"]):
                victories[f"{scene}:{raw['source_ref']}"] = commands(raw["commands"])
        for p in s["sprites"]:
            art = int(p["sprite"])
            raw = p["commands"]
            ops = {c["op"] for c in raw}
            if not raw:
                continue
            pair = (scene, p["index"])
            shop_ref = shops_by.get((scene, p["source_ref"]))
            if shop_ref:
                svc = "shop"
            elif pair in SPECIAL:
                svc = SPECIAL[pair]
            elif scene in COSTS and art == 18 and "state" in ops:
                svc = "heal-save"
            elif scene in (50,104,105,106,107) and "state" in ops:
                svc = "heal"
            elif art == 18 and "asave" in ops:
                svc = "save"
            elif art in (17,18,19,20,12,15,16) or p.get("name") in ("怪爷爷", "天使", "芭芭拉", "海伦", "辛普"):
                if "fight" in ops:
                    continue
                if "money" in ops or "item" in ops or "aplayer" in ops:
                    svc = "gift"
                else:
                    svc = "dialogue"
            else:
                continue
            npc_id = f"npc-s{scene:03d}-{p['index']:02d}"
            src_text = [c["raw"].split(" ", 3)[-1] for c in raw if c["op"]=="say"
                        and not c["raw"].split(" ", 3)[-1].isdigit()]
            label = p.get("name") or {
                "save": "存档精灵", "heal": "光柱", "heal-save": "绿精灵",
                "shop": "商店精灵", "prayer": "祈祷祭坛", "magic": "魔法精灵",
                "synthesis": "精灵王", "exchange": "宝石精灵", "enhance": "炼金精灵",
                "teleport": "传送装置", "task": "调查", "gift": "调查",
            }.get(svc, "小精灵")
            model = {
                "id": npc_id, "source": "reference/scene-events.json",
                "scene": scene, "sprite_index":p["index"], "source_ref":p["source_ref"],
                "source_tile": [p["x"], p["y"]], "art": art, "label": label,
                "lines": list(dict.fromkeys(src_text)), "service": svc,
                "cost": 500 if svc == "enhance" else 10000 if svc == "synthesis" else
                        20000 if scene == 103 and svc == "magic" else COSTS.get(scene, 0) if svc == "heal-save" else 0,
                "shop_ref": shop_ref or "",
                "prayer_refs": [k for k,v in prayers.items() if v.get("source_ref","").startswith(p["source_ref"]+":")
                    and k.startswith(f"scene-{scene}-")],
                "options": get_options(scene,p,svc), "commands": commands(raw),
            }
            model.update(sprite_page(s, p, svc))
            if pair in ((2, 0), (25, 6)):
                # The remaining page has dialogue but no further item transfer.
                model["dialogue_after_event"] = 112 if scene == 2 else 80
            if pair == (11, 0):
                model["hide_if_event"] = 97  # the switch has only its !event[97] page
            if pair == (15, 1):
                model["options"][1]["action"] = "decline"
            if pair == (39, 2):
                model["prayer_refs"] = ["scene-39-stone-oracle"]
            if pair in {(29, 1), (39, 1), (44, 0), (46, 0), (49, 0), (51, 13),
                        (51, 16), (51, 17), (51, 18), (53, 0), (104, 3), (113, 0), (113, 1)}:
                model["once"] = True
            if pair == (31, 2):
                model["requires_event"] = 36
                model["once"] = True
            if pair == (51, 14):
                model["requires_event"] = 114
            if pair == (105, 1):
                model["once"] = True
            # Legacy guards represent free operator entitlement, not earned progress.
            if pair in {(39, 1), (51, 13), (51, 17), (51, 18), (104, 3)}:
                model["free_payment"] = True
            npcs[npc_id] = model
    service_data.update(npcs=npcs, entry_scripts=entry, victory_scripts=victories, unlock_scripts=unlocks)
    return service_data


def place(doc, services):
    """One placement per NPC per candidate room; runtime filters by scene."""
    scenes = defaultdict(list)
    for npc in services["npcs"].values():
        scenes[npc["scene"]].append(npc)
    ref_chests = contents(DATA/"original_chests.json")["rooms"]
    for rid, room in doc["rooms"].items():
        # Only source-backed actors may offer services. Old room-level
        # healer/altar placeholders otherwise survive in scenes without an NPC.
        base = [v for v in room.get("interactables", [])
                if v.get("type") not in {"npc", "heal_npc", "prayer", "shop", "synthesis"}]
        assigned = [npc for n in room["source_scenes"] for npc in scenes[n]]
        if any(p["scene"] == 113 and p["service"] == "task" for p in assigned):
            base = [v for v in base if not v.get("chest", {}).get("id", "").startswith("time-gate-chest-")]
        room["interactables"] = base
        if rid == "orig-74":
            battle_sources = {
                "time-gate-dread-lord-1": (113, "sprite:4"),
                "time-gate-dread-lord-2": (113, "sprite:5"),
                "time-gate-dread-lord-3": (113, "sprite:3"),
                "time-gate-dread-lord-4": (113, "sprite:6"),
                "time-gate-dread-lord-5": (113, "sprite:7"),
                "time-gate-dragon-knight": (115, "hotspot:1"),
            }
            for interactable in room.get("interactables", []):
                source = battle_sources.get(str(interactable.get("id", "")))
                if source is not None:
                    interactable["originalSourceScene"] = source[0]
                    interactable["source_ref"] = source[1]
            event = room.get("event", {})
            if event:
                event["originalSourceScene"] = 114
                event["source_ref"] = "hotspot:1"
        if not assigned:
            continue
        grid = room["solid"]
        starts = tuple(room["spawn_tile"])
        exits = set()
        for ex in room.get("exits", []):
            if isinstance(ex.get("tile"),list):
                exits.add(tuple(ex["tile"]))
            for v in ex.get("tiles",[]):
                if isinstance(v, list):
                    exits.add(tuple(v))
        block = {tuple(v.get("tile", [])) for v in base} | exits | {starts}
        source_chests = {
            (int(v.get("originalSourceScene", -1)), tuple(v.get("tile", []))): v
            for v in ref_chests.get(rid, [])
        }
        walk = {(x,y) for y,row in enumerate(grid) for x,v in enumerate(row) if v=="0"}
        neighbors = ((1,0),(0,1),(-1,0),(0,-1))
        reachable = {starts}
        queue = deque(reachable)
        while queue:
            x,y=queue.popleft()
            for dx,dy in neighbors:
                t=(x+dx,y+dy)
                if t in walk and t not in reachable:
                    queue.append(t); reachable.add(t)
        reachable &= walk
        if not reachable:
            reachable=walk
        used=defaultdict(set)
        for npc in assigned:
            original=tuple(npc.get("position", npc["source_tile"]))
            scene_chests = {
                tile for scene, tile in source_chests if scene == int(npc["scene"])
            }
            ch=source_chests.get((int(npc["scene"]), original),{})
            own_chest = str(ch.get("id", "")).startswith(f"orig-chest-{npc['scene']}-") \
                and npc["service"] in ("gift", "task")
            available = reachable - block - used[npc["scene"]] - (scene_chests - ({original} if own_chest else set()))
            adjacent=any((original[0]+dx,original[1]+dy) in reachable for dx,dy in neighbors)
            # Leave the only crossing open. The guide still faces the bridge.
            if rid == "clock-bridge" and npc["id"] == "npc-s011-01" and (32, 8) in available:
                tile = (32, 8)
            elif (original not in block and original not in used[npc["scene"]] and (original not in scene_chests or own_chest)
                  and adjacent and 0<=original[1]<len(grid) and 0<=original[0]<len(grid[original[1]])):
                tile=original
            elif available:
                tile=min(available,key=lambda t:(abs(t[0]-original[0])+abs(t[1]-original[1]),t[1],t[0]))
            else:
                raise ValueError(f"No reachable original NPC position: {rid} {npc['id']}")
            used[npc["scene"]].add(tile)
            base.append({"type":"npc","id":npc["id"],"label":npc["label"],"tile":list(tile),
                         "scene":npc["scene"],"source_ref":npc["source_ref"],"art":npc["art"],
                         "service":npc["service"],"source":"original_services"})
            if "book_tile" in npc:
                base[-1]["book_tile"] = npc["book_tile"]
            if "visual_tile" in npc:
                base[-1].update(visual_tile=npc["visual_tile"], visual_art=npc["visual_art"])
    return doc


def main():
    p=argparse.ArgumentParser()
    p.add_argument("--place", action="store_true")
    p.add_argument("--check", action="store_true")
    args=p.parse_args()
    old=contents(SERVICES)
    updated=compile_services(contents(SOURCE),deepcopy(old))
    if args.check:
        if updated != old:
            raise SystemExit("original_services.json is out of date")
    else:
        write(SERVICES,updated)
    if args.place:
        old_rooms = contents(ROOMS)
        rooms=place(contents(ROOMS),updated)
        if args.check:
            if rooms != old_rooms:
                raise SystemExit("rooms_walk.json NPC placements are out of date")
        else:
            write(ROOMS, rooms)
    print(f"{len(updated['npcs'])} original NPC records, {len(updated['shops'])} shops")


if __name__ == "__main__":
    main()
