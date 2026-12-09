#!/usr/bin/env python3
"""
Phase 0 & Phase 3 Strict Content, Connectivity, Hitbox & Balance Validator
for Summon Night: Swordcraft Story 2+ (Godot 4.7.2).

Usage:
  python3 scripts/validate_game_content.py --strict
"""

from __future__ import annotations

import argparse
import json
from collections import deque
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GODOT = ROOT / "archive" / "godot-prototype"
DATA = GODOT / "data"


def load_json(name: str) -> dict:
    return json.loads((DATA / name).read_text(encoding="utf-8"))


def res_to_path(res_uri: str) -> Path:
    assert res_uri.startswith("res://"), f"Invalid res path: {res_uri}"
    return GODOT / res_uri[len("res://") :]


def build_room_grid(room: dict) -> list[list[int]]:
    if "grid" in room:
        return [[int(v) for v in row] for row in room["grid"]]
    cols, rows = room["cols"], room["rows"]
    grid = [[0 for _ in range(cols)] for _ in range(rows)]
    for x in range(cols):
        grid[0][x] = 1
        grid[rows - 1][x] = 1
    for y in range(rows):
        grid[y][0] = 1
        grid[y][cols - 1] = 1
    for bx, by, bw, bh in room.get("blocked_rects", []):
        for y in range(by, by + bh):
            for x in range(bx, bx + bw):
                if 0 <= y < rows and 0 <= x < cols:
                    grid[y][x] = 1
    return grid


def bfs_reachable(grid: list[list[int]], start: tuple[int, int]) -> set[tuple[int, int]]:
    rows, cols = len(grid), len(grid[0])
    sx, sy = start
    if not (0 <= sy < rows and 0 <= sx < cols) or grid[sy][sx] != 0:
        return set()
    q = deque([(sx, sy)])
    seen = {(sx, sy)}
    while q:
        x, y = q.popleft()
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            nx, ny = x + dx, y + dy
            if 0 <= ny < rows and 0 <= nx < cols and grid[ny][nx] == 0 and (nx, ny) not in seen:
                seen.add((nx, ny))
                q.append((nx, ny))
    return seen


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--strict", action="store_true")
    args = parser.parse_args()

    errors: list[str] = []
    warnings: list[str] = []

    weapons = load_json("weapons.json")
    forge = load_json("forge_system.json")
    guardians = load_json("guardians.json")
    enemies = load_json("enemies.json")
    rooms = load_json("rooms.json")
    story = load_json("story.json")

    # 1. Weapon classes (must cover all 6: sword, axe, spear, knuckle, drill, bow) & Hitbox check
    expected_classes = {"sword", "axe", "spear", "knuckle", "drill", "bow"}
    actual_classes = set(weapons["weapon_classes"].keys())
    if actual_classes != expected_classes:
        errors.append(f"Missing weapon classes: {expected_classes - actual_classes}")

    for cid, wc in weapons["weapon_classes"].items():
        hb = wc.get("hitbox", {})
        if hb.get("w", 0) <= 0 or hb.get("h", 0) <= 0:
            errors.append(f"Weapon class {cid} has invalid hitbox: {hb}")
        for k in ("startup_s", "active_s", "recovery_s", "weapon_break_mult"):
            if wc.get(k, 0) <= 0:
                errors.append(f"Weapon class {cid} invalid {k}: {wc.get(k)}")

    # 2. Recipes -> materials, secret_arts, icons
    recipe_ids = set()
    for r in weapons["recipes"]:
        recipe_ids.add(r["id"])
        if r["weapon_class"] not in actual_classes:
            errors.append(f"Recipe {r['id']} references unknown class {r['weapon_class']}")
        if r["secret_art_id"] not in forge["secret_arts"]:
            errors.append(f"Recipe {r['id']} references unknown secret art {r['secret_art_id']}")
        for mid, qty in r["materials"].items():
            if mid not in forge["materials"] or qty <= 0:
                errors.append(f"Recipe {r['id']} invalid material {mid}={qty}")
        if not res_to_path(r["icon"]).exists():
            errors.append(f"Missing weapon icon: {r['icon']}")

    # 3. 3rd-gen Enhance curve monotonic check & affixes
    prev_atk = 0
    for step in forge["enhance_curve"]:
        if step["atk_add"] <= prev_atk:
            errors.append(f"Enhance curve not monotonic at +{step['level']}")
        prev_atk = step["atk_add"]
        if step["material_id"] not in forge["materials"]:
            errors.append(f"Enhance +{step['level']} unknown material {step['material_id']}")
    for mid, mdata in forge["materials"].items():
        if mdata["affix_id"] not in forge["affixes"]:
            errors.append(f"Material {mid} references unknown affix {mdata['affix_id']}")

    # 4. Guardians check (4 iconic guardians)
    if len(guardians["guardians"]) != 4:
        errors.append(f"Expected 4 guardians, found {len(guardians['guardians'])}")
    for g in guardians["guardians"]:
        if not res_to_path(g["portrait"]).exists():
            errors.append(f"Missing guardian portrait: {g['portrait']}")

    # 5. Enemies & Boss balance check
    for eid, ed in enemies["enemies"].items():
        if not res_to_path(ed["sprite"]).exists():
            errors.append(f"Missing enemy sprite: {ed['sprite']}")
        if ed["weapon_dur"] <= 0:
            errors.append(f"Enemy {eid} invalid weapon_dur")
        for drop in ed.get("drops", []):
            if drop["item"] not in forge["materials"]:
                errors.append(f"Enemy {eid} invalid drop {drop['item']}")
        if ed.get("break_drop_material") and ed["break_drop_material"] not in forge["materials"]:
            errors.append(f"Enemy {eid} invalid break_drop_material")
        if ed.get("break_secret_art") and ed["break_secret_art"] not in forge["secret_arts"]:
            errors.append(f"Enemy {eid} invalid break_secret_art")
        if ed.get("unlock_recipe") and ed["unlock_recipe"] not in recipe_ids:
            errors.append(f"Enemy {eid} invalid unlock_recipe")
        # Sanity TTK balance check against tier-appropriate weapon
        tier_atk = {1: 30, 2: 56, 3: 88}[ed["tier"]]
        est_dmg = max(8, tier_atk - ed["def"] * 0.5)
        hits_to_kill = ed["hp"] / est_dmg
        if ed["is_boss"] and not (12 <= hits_to_kill <= 40):
            warnings.append(f"Boss {eid} estimated hits_to_kill={hits_to_kill:.1f} outside 12..40")

    # 6. Rooms BFS connectivity, multi-tile doors, props & roamer placement
    room_map = rooms["rooms"]
    for rid, room in room_map.items():
        if not res_to_path(room["map_image"]).exists():
            errors.append(f"Missing map image: {room['map_image']}")
        grid = build_room_grid(room)
        spawn = tuple(room["spawn_tile"])
        reachable = bfs_reachable(grid, spawn)
        if not reachable:
            errors.append(f"Room {rid} spawn_tile {spawn} is blocked!")
            continue

        # Multi-tile exits & target room arrival check
        for ex in room.get("exits", []):
            if len(ex["tiles"]) < 2:
                errors.append(f"Room {rid} exit {ex['id']} must be multi-tile (>=2 tiles)")
            for tx, ty in ex["tiles"]:
                if (tx, ty) not in reachable:
                    errors.append(f"Room {rid} exit {ex['id']} tile {(tx, ty)} not reachable from spawn")
            target_id = ex["target_room"]
            if target_id not in room_map:
                errors.append(f"Room {rid} exit {ex['id']} unknown target_room {target_id}")
            else:
                tgrid = build_room_grid(room_map[target_id])
                treach = bfs_reachable(tgrid, tuple(room_map[target_id]["spawn_tile"]))
                if tuple(ex["arrival_tile"]) not in treach:
                    errors.append(f"Room {rid} exit {ex['id']} arrival_tile {ex['arrival_tile']} unreachable in {target_id}")

        # Props, NPCs, Roamers must be inside reachable interior
        for prop in room.get("props", []):
            pt = tuple(prop["tile"])
            if pt not in reachable:
                errors.append(f"Room {rid} prop {prop['id']} at {pt} not in walkable interior")
        for npc in room.get("npcs", []):
            nt = tuple(npc["tile"])
            if nt not in reachable:
                errors.append(f"Room {rid} npc {npc['id']} at {nt} not in walkable interior")
            if not res_to_path(npc["sprite"]).exists():
                errors.append(f"Missing NPC sprite: {npc['sprite']}")
        for rm in room.get("roamers", []):
            rt = tuple(rm["tile"])
            if rt not in reachable:
                errors.append(f"Room {rid} roamer {rm['id']} at {rt} not in walkable interior")
            for eid in rm["enemies"]:
                if eid not in enemies["enemies"]:
                    errors.append(f"Room {rid} roamer {rm['id']} unknown enemy {eid}")

    # 7. Story cutscenes in-world actor standing check
    for cid, cs in story["cutscenes"].items():
        rid = cs["room_id"]
        if rid not in room_map:
            errors.append(f"Cutscene {cid} unknown room {rid}")
            continue
        grid = build_room_grid(room_map[rid])
        reach = bfs_reachable(grid, tuple(room_map[rid]["spawn_tile"]))
        for actor in cs.get("actors", []):
            if tuple(actor["tile"]) not in reach:
                errors.append(f"Cutscene {cid} actor {actor['id']} stands on blocked tile {actor['tile']}")
            if not res_to_path(actor["sprite"]).exists():
                errors.append(f"Missing cutscene actor sprite: {actor['sprite']}")

    # 8. Core props & audio files existence
    for pkind in ("chest", "forge", "heal", "save", "shop", "night_talk"):
        if not (GODOT / "assets" / "props" / f"{pkind}.png").exists():
            errors.append(f"Missing prop texture: {pkind}.png")
    for sfx in ("swing", "hit", "parry", "break", "forge", "magic", "chest", "ui_click"):
        if not (GODOT / "assets" / "audio" / f"{sfx}.wav").exists():
            errors.append(f"Missing SFX: {sfx}.wav")

    if errors or (args.strict and warnings):
        for e in errors:
            print(f"[ERROR] {e}")
        for w in warnings:
            print(f"[WARN]  {w}")
        print(f"VALIDATION FAILED errors={len(errors)} warnings={len(warnings)}")
        return 1

    print(f"VALIDATION OK errors={len(errors)} warnings={len(warnings)} rooms={len(room_map)} recipes={len(recipe_ids)} enemies={len(enemies['enemies'])}")
    return 0


if __name__ == "__main__":
    raise SystemExit("Historical prototype validator disabled; it does not validate the ROM-hosted active game.")
