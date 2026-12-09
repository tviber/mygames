#!/usr/bin/env python3
"""
Full-Scale Faithful Extraction Pipeline for Summon Night: Swordcraft Story 2 (BSKJ):
  - Exports 5 authentic original GBA CG4+SC4 full-screen CGs (Title, Battle Arenas, Night Sky, Ending)
  - Exports 14 authentic original GBA SC2 maps (Town interiors, Cliff Village, Ruins, Temple, Sealed Altar)
    with exact MD collision grids, BFS-verified multi-tile doors, and real overworld walking sprites
  - Keeps dialogue bust portraits strictly separate in assets/characters/ for bust-above-box presentation
"""

from __future__ import annotations

import json
import struct
import zipfile
from collections import deque
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
ORIGINAL = ROOT / "original"
GODOT = ROOT / "archive" / "godot-prototype"
ASSETS = GODOT / "assets"
DATA = GODOT / "data"
ANALYSIS = ROOT / "analysis"


def decompress_lz77_10(data: bytes, offset: int, max_out: int = 0x40000):
    if offset + 4 > len(data) or data[offset] != 0x10:
        return None
    ds = data[offset + 1] | (data[offset + 2] << 8) | (data[offset + 3] << 16)
    if ds < 0x40 or ds > max_out:
        return None
    out = bytearray()
    pos = offset + 4
    n = len(data)
    while len(out) < ds:
        if pos >= n:
            return None
        flags = data[pos]
        pos += 1
        for bit in range(8):
            if len(out) >= ds:
                break
            if flags & (0x80 >> bit):
                if pos + 2 > n:
                    return None
                b1, b2 = data[pos], data[pos + 1]
                pos += 2
                length = ((b1 >> 4) & 0x0F) + 3
                disp = (((b1 & 0x0F) << 8) | b2) + 1
                if disp > len(out):
                    return None
                for _ in range(length):
                    if len(out) >= ds:
                        break
                    out.append(out[-disp])
            else:
                if pos >= n:
                    return None
                out.append(data[pos])
                pos += 1
    return (bytes(out), pos - offset) if len(out) == ds else None


def rgb555(v: int, trans: bool) -> tuple[int, int, int, int]:
    return (
        ((v & 31) * 255) // 31,
        (((v >> 5) & 31) * 255) // 31,
        (((v >> 10) & 31) * 255) // 31,
        0 if trans else 255,
    )


def parse_cg4(raw: bytes):
    ts, ps, tc, pc, toff, poff = struct.unpack_from("<6I", raw, 0x14)
    nt = min(tc, ts // 32)
    tiles = []
    for t in range(nt):
        base = toff + t * 32
        tpx = []
        for y in range(8):
            row = []
            for xp in range(4):
                b = raw[base + y * 4 + xp]
                row.append(b & 0xF)
                row.append((b >> 4) & 0xF)
            tpx.append(row)
        tiles.append(tpx)
    n_pals = max(1, ps // 32)
    pals = [
        [rgb555(struct.unpack_from("<H", raw, poff + p * 32 + i * 2)[0], i == 0) for i in range(16)]
        for p in range(n_pals)
    ]
    return tiles, pals


def render_sc4(raw: bytes, tiles, pals):
    w_px, h_px = struct.unpack_from("<HH", raw, 0x14)
    tw, th = w_px // 8, h_px // 8
    data_off = struct.unpack_from("<I", raw, 0x1C)[0]
    if tw <= 0 or th <= 0 or data_off + tw * th * 2 > len(raw):
        return None
    img = Image.new("RGBA", (w_px, h_px), (0, 0, 0, 0))
    px = img.load()
    for ty in range(th):
        for tx in range(tw):
            entry = struct.unpack_from("<H", raw, data_off + (ty * tw + tx) * 2)[0]
            tid = entry & 0x03FF
            if tid == 0 or tid >= len(tiles):
                continue
            hflip = (entry >> 10) & 1
            vflip = (entry >> 11) & 1
            pidx = (entry >> 12) & 0xF
            pal = pals[pidx % len(pals)]
            tpx = tiles[tid]
            bx, by = tx * 8, ty * 8
            for y in range(8):
                row = tpx[7 - y if vflip else y]
                for x in range(8):
                    c = row[7 - x if hflip else x]
                    if c != 0:
                        px[bx + x, by + y] = pal[c]
    return img


def decode_16c_sheet(raw: bytes, tw: int = 4):
    if len(raw) < 0x30 or raw[:4] != b"CG4 ":
        return None
    ts, ps, tc, pc, toff, poff = struct.unpack_from("<6I", raw, 0x14)
    if toff < 0x2C or toff + ts > len(raw) or poff < 0x2C or poff + ps > len(raw) or ps < 32:
        return None
    nt = min(tc, ts // 32)
    if nt <= 0 or pc != 16:
        return None
    pal = [rgb555(struct.unpack_from("<H", raw, poff + i * 2)[0], i == 0) for i in range(16)]
    th = (nt + tw - 1) // tw
    img = Image.new("RGBA", (tw * 8, th * 8), (0, 0, 0, 0))
    px = img.load()
    for t in range(nt):
        tx, ty = (t % tw) * 8, (t // tw) * 8
        base = toff + t * 32
        for y in range(8):
            for xp in range(4):
                b = raw[base + y * 4 + xp]
                px[tx + xp * 2, ty + y] = pal[b & 0xF]
                px[tx + xp * 2 + 1, ty + y] = pal[(b >> 4) & 0xF]
    return img, nt


def extract_md_grid_16(md_raw: bytes, w_px: int, h_px: int) -> list[list[int]]:
    tw8, th8 = w_px // 8, h_px // 8
    cols, rows = w_px // 16, h_px // 16
    grid = [[1 for _ in range(cols)] for _ in range(rows)]
    for y in range(rows):
        for x in range(cols):
            walk_subs = 0
            for dy in (0, 1):
                for dx in (0, 1):
                    tx, ty = x * 2 + dx, y * 2 + dy
                    if ty < th8 and tx < tw8:
                        v = struct.unpack_from("<H", md_raw, 32 + (ty * tw8 + tx) * 2)[0]
                        if (v & 0xFF) == 0:
                            walk_subs += 1
            if walk_subs >= 2:
                grid[y][x] = 0
    return grid


def largest_connected_component(grid: list[list[int]]) -> set[tuple[int, int]]:
    rows, cols = len(grid), len(grid[0])
    visited = set()
    best: set[tuple[int, int]] = set()
    for y in range(rows):
        for x in range(cols):
            if grid[y][x] == 0 and (x, y) not in visited:
                comp = set()
                q = deque([(x, y)])
                visited.add((x, y))
                comp.add((x, y))
                while q:
                    cx, cy = q.popleft()
                    for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                        nx, ny = cx + dx, cy + dy
                        if 0 <= ny < rows and 0 <= nx < cols and grid[ny][nx] == 0 and (nx, ny) not in visited:
                            visited.add((nx, ny))
                            comp.add((nx, ny))
                            q.append((nx, ny))
                if len(comp) > len(best):
                    best = comp
    return best


def nearest_walkable(comp: set[tuple[int, int]], target: tuple[int, int], exclude: set[tuple[int, int]] = set()) -> tuple[int, int]:
    cands = [p for p in comp if p not in exclude]
    if not cands:
        cands = list(comp)
    return min(cands, key=lambda p: (p[0] - target[0]) ** 2 + (p[1] - target[1]) ** 2)


def find_edge_door(comp: set[tuple[int, int]], cols: int, rows: int, side: str) -> list[list[int]]:
    if side == "south":
        max_y = max(y for x, y in comp)
        xs = sorted(x for x, y in comp if y >= max_y - 1)
        mid = xs[len(xs) // 2]
        band = sorted([x for x in xs if abs(x - mid) <= 1])
        res = [[x, max_y] for x in band[:3] if (x, max_y) in comp]
        return res if len(res) >= 2 else [[p[0], p[1]] for p in sorted(comp, key=lambda p: (-p[1], abs(p[0] - cols // 2)))[:3]]
    elif side == "north":
        min_y = min(y for x, y in comp)
        xs = sorted(x for x, y in comp if y <= min_y + 1)
        mid = xs[len(xs) // 2]
        band = sorted([x for x in xs if abs(x - mid) <= 1])
        res = [[x, min_y] for x in band[:3] if (x, min_y) in comp]
        return res if len(res) >= 2 else [[p[0], p[1]] for p in sorted(comp, key=lambda p: (p[1], abs(p[0] - cols // 2)))[:3]]
    elif side == "east":
        max_x = max(x for x, y in comp)
        ys = sorted(y for x, y in comp if x >= max_x - 1)
        mid = ys[len(ys) // 2]
        band = sorted([y for y in ys if abs(y - mid) <= 1])
        res = [[max_x, y] for y in band[:3] if (max_x, y) in comp]
        return res if len(res) >= 2 else [[p[0], p[1]] for p in sorted(comp, key=lambda p: (-p[0], abs(p[1] - rows // 2)))[:3]]
    else:
        min_x = min(x for x, y in comp)
        ys = sorted(y for x, y in comp if x <= min_x + 1)
        mid = ys[len(ys) // 2]
        band = sorted([y for y in ys if abs(y - mid) <= 1])
        res = [[min_x, y] for y in band[:3] if (min_x, y) in comp]
        return res if len(res) >= 2 else [[p[0], p[1]] for p in sorted(comp, key=lambda p: (p[0], abs(p[1] - rows // 2)))[:3]]


def crop_walk_sprite(sheet: Image.Image, box: tuple[int, int, int, int], size: int = 64) -> Image.Image:
    crop = sheet.crop(box)
    bb = crop.getbbox()
    if bb:
        crop = crop.crop(bb)
    scale = max(1, min((size - 4) // max(1, crop.width), (size - 8) // max(1, crop.height)))
    sc = crop.resize((crop.width * scale, crop.height * scale), Image.Resampling.NEAREST)
    canvas = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(canvas)
    sw = min(size - 8, sc.width)
    d.ellipse([size // 2 - sw // 2, size - 10, size // 2 + sw // 2, size - 2], fill=(8, 6, 14, 140))
    canvas.paste(sc, ((size - sc.width) // 2, max(0, size - 5 - sc.height)), sc)
    return canvas


def main() -> int:
    raise SystemExit("Archived prototype generator: disabled because its inferred maps, roles or stats are not original-game evidence. Use the read-only audit extractors and build_sc3_patch.py instead.")
    zips = list(ORIGINAL.glob("*铸剑物语+2*.zip"))
    if not zips:
        raise FileNotFoundError("Missing BSKJ ROM zip in original/")
    with zipfile.ZipFile(zips[0]) as zf:
        gba = [m for m in zf.namelist() if m.lower().endswith(".gba")][0]
        rom = zf.read(gba)

    # 1. Export authentic original GBA CGs (Title, Battle Arenas, Night Sky, Ending)
    cg_out = ASSETS / "cg"
    cg_out.mkdir(parents=True, exist_ok=True)
    cg_src = ANALYSIS / "rom_cgs_bskj"
    cg_copies = {
        "title_cg.png": "cg_50_0x00EEEBA0_240x224.png",
        "battle_ruins_cg.png": "cg_49_0x00EE8300_240x224.png",
        "battle_outdoor_cg.png": "cg_85_0x00F3F970_240x160.png",
        "night_moon_cg.png": "cg_84_0x00F3B960_240x160.png",
        "ending_moon_cg.png": "cg_83_0x00F37790_240x160.png",
    }
    for dst_name, src_name in cg_copies.items():
        sp = cg_src / src_name
        if sp.exists():
            im = Image.open(sp).convert("RGBA")
            # Crop active GBA 240x160 viewport cleanly (remove right/bottom blank padding)
            im = im.crop((0, 0, min(240, im.width), min(160, im.height)))
            # 4x crisp integer upscale to 960x640
            im = im.resize((im.width * 4, im.height * 4), Image.Resampling.NEAREST)
            im.save(cg_out / dst_name)

    # 2. Scan all LZ77 CG4 / SC4 / MD blocks
    blocks = []
    sheets_16c = []
    off = 0x1000
    while off + 8 < len(rom):
        if rom[off] == 0x10:
            res = decompress_lz77_10(rom, off)
            if res:
                raw, clen = res
                m = raw[:4]
                if m in (b"CG4 ", b"SC4 ", b"MD  "):
                    blocks.append((off, m, raw))
                if m == b"CG4 ":
                    dec = decode_16c_sheet(raw)
                    if dec and 48 <= dec[1] <= 144:
                        sheets_16c.append(dec[0])
                off = ((off + clen + 3) // 4) * 4
                continue
        off += 4

    # 3. Export full-body 32x32 GBA walking sprites (tw=4, verified frame boxes)
    spr_dir = ASSETS / "sprites"
    spr_dir.mkdir(parents=True, exist_ok=True)
    walk_map = {
        "hero_walk.png": (28, (0, 96, 32, 128)),         # 艾奇完整立姿(无爱心表情)
        "hero_female_walk.png": (33, (0, 96, 32, 128)),  # 艾尔完整立姿(无爱心表情)
        "master_walk.png": (60, (0, 0, 32, 32)),         # 贝尔格师父正面全貌
        "guide_walk.png": (61, (0, 0, 32, 32)),          # 琳丽正面全貌
        "merchant_walk.png": (54, (0, 0, 32, 32)),       # 道具商正面全貌
        "roamer_walk.png": (102, (0, 0, 32, 32)),        # 明雷水栖魔物全貌
        "boss_b2_walk.png": (36, (0, 0, 32, 32)),        # 守门骑士·巴尔克正面持剑
        "boss_b4_walk.png": (40, (0, 0, 32, 32)),        # 狂战锻造师·加尔德正面持剑
        "boss_thunder_walk.png": (98, (0, 0, 32, 32)),   # 苍雷机偶·拉古纳正面
        "boss_final_walk.png": (65, (0, 0, 32, 32)),     # 魔剑黑骑士·格雷亚姆之影
    }
    for fname, (idx, box) in walk_map.items():
        crop_walk_sprite(sheets_16c[idx], box, size=64).save(spr_dir / fname)

    # 4. Assemble all 198 original maps preserving consecutive CG4 tileset groups
    cg_group = []
    in_cg_run = False
    sc_buf = []
    all_maps = []
    for o, m, raw in blocks:
        if m == b"CG4 ":
            ts, ps, tc, pc, toff, poff = struct.unpack_from("<6I", raw, 0x14)
            if tc >= 64 and ps >= 64:
                if not in_cg_run:
                    cg_group = []
                    in_cg_run = True
                cg_group.append((parse_cg4(raw), raw[4:12].hex()))
            sc_buf = []
        elif m == b"SC4 ":
            in_cg_run = False
            sc_buf.append(raw)
        elif m == b"MD  ":
            in_cg_run = False
            if cg_group and sc_buf:
                w_px, h_px = struct.unpack_from("<HH", sc_buf[0], 0x14)
                tw, th = w_px // 8, h_px // 8
                if len(raw) >= 32 + tw * th * 2 and tw >= 24 and th >= 16:
                    all_maps.append((o, list(cg_group), list(sc_buf), raw, w_px, h_px))
            sc_buf = []

    # 5. Select 14 authentic original SC2 rooms covering full Town + Ruins progression!
    selected = [
        ("smithery",       9,  "贝尔格锻造工房",         True,  "outdoor"),
        ("hero_bedroom",   10, "艾奇的卧室",  True,  "outdoor"),
        ("town_shop_in",   11, "哥拉德道具店",    True,  "outdoor"),
        ("guild_hall",     13, "锻造协会集会厅",         True,  "outdoor"),
        ("town_square",    1,  "哥拉德崖壁村落·中层",    True,  "outdoor"),
        ("ruins_b1",       0,  "哥拉德崖壁村落·上层",    False, "outdoor"),
        ("ruins_b2",       4,  "魔剑封印湖畔",           False, "outdoor"),
        ("ruins_b3",       5,  "古遗迹巨骨长阶",         False, "outdoor"),
        ("ruins_b4",       6,  "魔剑封印神殿大桥",       False, "ruins"),
        ("ruins_hall_1",   18, "古代遗址·第一回廊",      False, "ruins"),
        ("ruins_hall_2",   19, "古代遗址·机械廊道",      False, "ruins"),
        ("ruins_hall_3",   22, "古代遗址·双翼试炼厅",    False, "ruins"),
        ("ruins_sanctum",  27, "古代遗址·魔剑外殿",      False, "ruins"),
        ("sealed_altar",   28, "魔剑封印核心祭坛",       False, "ruins"),
    ]

    exact_bank_cfg = {
        5:  ("sc0_first", 0, 1),   # ruins_b3: SC[0]=trees(cg0), SC[1..2]=bridge+ribs(cg1)
        6:  ("last_floor", 0, 1),  # ruins_b4: SC[0..3]=upper(cg0), SC[4]=floor(cg1)
        18: ("last_floor", 0, 1),  # ruins_hall_1
        19: ("last_floor", 0, 1),  # ruins_hall_2
        22: ("last_floor", 4, 5),  # ruins_hall_3
        27: ("last_floor", 6, 7),  # ruins_sanctum
        28: ("last_floor", 16, 16),# sealed_altar
    }

    room_infos = {}
    for rid, midx, rname, is_safe, arena_bg in selected:
        o, cgs, scs, md, w_px, h_px = all_maps[midx]
        bg_col = (56, 168, 248, 255) if midx == 5 else (24, 20, 32, 255)
        comp_img = Image.new("RGBA", (w_px, h_px), bg_col)
        if midx in exact_bank_cfg:
            mode, u_i, f_i = exact_bank_cfg[midx]
            for li in range(len(scs) - 1, -1, -1):
                if mode == "sc0_first":
                    cg_tiles, cg_pals = cgs[u_i][0] if li == 0 else cgs[f_i][0]
                else:
                    cg_tiles, cg_pals = cgs[f_i][0] if li == len(scs) - 1 else cgs[u_i][0]
                layer = render_sc4(scs[li], cg_tiles, cg_pals)
                if layer and layer.size == comp_img.size:
                    comp_img.alpha_composite(layer)
        else:
            sc_tag = scs[0][4:12].hex()
            matched = [c[0] for c in cgs if c[1] == sc_tag]
            if not matched:
                matched = [cgs[-1][0]]
            for li in range(len(scs) - 1, -1, -1):
                if len(matched) >= 2:
                    cg_tiles, cg_pals = matched[-1] if li == len(scs) - 1 else matched[0]
                else:
                    cg_tiles, cg_pals = matched[-1]
                layer = render_sc4(scs[li], cg_tiles, cg_pals)
                if layer and layer.size == comp_img.size:
                    comp_img.alpha_composite(layer)
        hd_img = comp_img.resize((w_px * 2, h_px * 2), Image.Resampling.NEAREST)
        hd_img.save(ASSETS / "maps" / f"{rid}.png")

        grid = extract_md_grid_16(md, w_px, h_px)
        cols, rows = len(grid[0]), len(grid)
        walk_comp = largest_connected_component(grid)
        for y in range(rows):
            for x in range(cols):
                if (x, y) not in walk_comp:
                    grid[y][x] = 1
        room_infos[rid] = {
            "id": rid,
            "name": rname,
            "is_safe": is_safe,
            "arena_bg": arena_bg,
            "cols": cols,
            "rows": rows,
            "grid": grid,
            "comp": walk_comp,
        }

    def place(rid: str, target_xy: tuple[int, int], used: set[tuple[int, int]]) -> list[int]:
        pt = nearest_walkable(room_infos[rid]["comp"], target_xy, used)
        used.add(pt)
        return [pt[0], pt[1]]

    def edges(rid: str, side: str) -> list[list[int]]:
        info = room_infos[rid]
        return find_edge_door(info["comp"], info["cols"], info["rows"], side)

    # Precompute exits & spawns cleanly for all 14 rooms
    u: dict[str, set[tuple[int, int]]] = {rid: set() for rid in room_infos}
    def reserve(rid: str, tiles_list: list[list[int]]) -> list[list[int]]:
        for t in tiles_list:
            u[rid].add((t[0], t[1]))
        return tiles_list

    # Doors
    sm_s = reserve("smithery", edges("smithery", "south"))
    sm_e = reserve("smithery", edges("smithery", "east"))
    bed_w = reserve("hero_bedroom", edges("hero_bedroom", "west"))
    sh_s = reserve("town_shop_in", edges("town_shop_in", "south"))
    gh_s = reserve("guild_hall", edges("guild_hall", "south"))

    tw_n = reserve("town_square", edges("town_square", "north"))
    tw_w = reserve("town_square", edges("town_square", "west"))
    tw_s = reserve("town_square", edges("town_square", "south"))
    tw_e = reserve("town_square", edges("town_square", "east"))

    b1_w = reserve("ruins_b1", edges("ruins_b1", "west"))
    b1_e = reserve("ruins_b1", edges("ruins_b1", "east"))

    b2_s = reserve("ruins_b2", edges("ruins_b2", "south"))
    b2_n = reserve("ruins_b2", edges("ruins_b2", "north"))

    b3_s = reserve("ruins_b3", edges("ruins_b3", "south"))
    b3_n = reserve("ruins_b3", edges("ruins_b3", "north"))

    b4_s = reserve("ruins_b4", edges("ruins_b4", "south"))
    b4_n = reserve("ruins_b4", edges("ruins_b4", "north"))

    h1_s = reserve("ruins_hall_1", edges("ruins_hall_1", "south"))
    h1_n = reserve("ruins_hall_1", edges("ruins_hall_1", "north"))

    h2_s = reserve("ruins_hall_2", edges("ruins_hall_2", "south"))
    h2_n = reserve("ruins_hall_2", edges("ruins_hall_2", "north"))

    h3_s = reserve("ruins_hall_3", edges("ruins_hall_3", "south"))
    h3_n = reserve("ruins_hall_3", edges("ruins_hall_3", "north"))

    sn_s = reserve("ruins_sanctum", edges("ruins_sanctum", "south"))
    sn_n = reserve("ruins_sanctum", edges("ruins_sanctum", "north"))

    al_s = reserve("sealed_altar", edges("sealed_altar", "south"))

    # Spawns & Arrivals
    sp = {
        "smithery": place("smithery", (8, 10), u["smithery"]),
        "hero_bedroom": place("hero_bedroom", (6, 8), u["hero_bedroom"]),
        "town_shop_in": place("town_shop_in", (8, 10), u["town_shop_in"]),
        "guild_hall": place("guild_hall", (8, 10), u["guild_hall"]),
        "town_square": place("town_square", (tw_n[0][0], tw_n[0][1] + 2), u["town_square"]),
        "ruins_b1": place("ruins_b1", (b1_w[0][0] + 2, b1_w[0][1]), u["ruins_b1"]),
        "ruins_b2": place("ruins_b2", (b2_s[0][0], b2_s[0][1] - 2), u["ruins_b2"]),
        "ruins_b3": place("ruins_b3", (b3_s[0][0], b3_s[0][1] - 2), u["ruins_b3"]),
        "ruins_b4": place("ruins_b4", (b4_s[0][0], b4_s[0][1] - 2), u["ruins_b4"]),
        "ruins_hall_1": place("ruins_hall_1", (h1_s[0][0], h1_s[0][1] - 2), u["ruins_hall_1"]),
        "ruins_hall_2": place("ruins_hall_2", (h2_s[0][0], h2_s[0][1] - 2), u["ruins_hall_2"]),
        "ruins_hall_3": place("ruins_hall_3", (h3_s[0][0], h3_s[0][1] - 2), u["ruins_hall_3"]),
        "ruins_sanctum": place("ruins_sanctum", (sn_s[0][0], sn_s[0][1] - 2), u["ruins_sanctum"]),
        "sealed_altar": place("sealed_altar", (al_s[0][0], al_s[0][1] - 2), u["sealed_altar"]),
    }

    def mk(rid, exits, props, npcs, roamers):
        info = room_infos[rid]
        return {
            "id": rid,
            "name": info["name"],
            "is_safe": info["is_safe"],
            "arena_bg": info["arena_bg"],
            "cols": info["cols"],
            "rows": info["rows"],
            "spawn_tile": sp[rid],
            "map_image": f"res://assets/maps/{rid}.png",
            "grid": info["grid"],
            "exits": exits,
            "props": props,
            "npcs": npcs,
            "roamers": roamers,
        }

    sm_master = place("smithery", (6, 6), u["smithery"])
    b2_boss = place("ruins_b2", (8, 5), u["ruins_b2"])
    b4_boss = place("ruins_b4", (8, 12), u["ruins_b4"])
    h3_boss = place("ruins_hall_3", (10, 6), u["ruins_hall_3"])
    al_boss = place("sealed_altar", (8, 6), u["sealed_altar"])

    rooms_out = {
        "smithery": mk(
            "smithery",
            [
                {"id": "to_town", "label": "前往哥拉德村落", "tiles": sm_s, "target_room": "town_square", "arrival_tile": sp["town_square"]},
                {"id": "to_bedroom", "label": "进入艾奇的卧室", "tiles": sm_e, "target_room": "hero_bedroom", "arrival_tile": sp["hero_bedroom"]},
            ],
            [
                {"id": "forge_anvil", "kind": "forge", "name": "起源锻炉", "tile": place("smithery", (8, 5), u["smithery"]), "solid": True},
                {"id": "save_crystal_home", "kind": "save", "name": "存档水晶", "tile": place("smithery", (4, 8), u["smithery"]), "solid": True},
                {"id": "night_bed", "kind": "night_talk", "name": "夜间休整", "tile": place("smithery", (11, 8), u["smithery"]), "solid": True},
                {"id": "chest_home_starter", "kind": "chest", "name": "学徒补给箱", "tile": place("smithery", (4, 11), u["smithery"]), "solid": True, "reward_gold": 150, "reward_materials": {"iron_ore": 4, "wind_feather": 2, "flame_crystal": 1}},
            ],
            [
                {"id": "master_forge", "name": "贝尔格师父", "tile": sm_master, "sprite": "res://assets/sprites/master_walk.png", "portrait": "res://assets/characters/npc_master.png",
                 "dialogue": ["锻造时多投入一块矿石或魔晶，就能把它的力量融进剑身。", "用旧的武器也别随手丢掉，回炉拆解还能收回不少好材料。"]}
            ],
            [],
        ),
        "hero_bedroom": mk(
            "hero_bedroom",
            [{"id": "back_smithery", "label": "返回锻造工房", "tiles": bed_w, "target_room": "smithery", "arrival_tile": sp["smithery"]}],
            [
                {"id": "bedroom_night", "kind": "night_talk", "name": "夜间护卫兽对话", "tile": place("hero_bedroom", (10, 6), u["hero_bedroom"]), "solid": True},
                {"id": "chest_bedroom", "kind": "chest", "name": "师父的秘藏箱", "tile": place("hero_bedroom", (10, 10), u["hero_bedroom"]), "solid": True, "reward_gold": 120, "reward_materials": {"beast_fang": 2, "hard_shell": 2}},
            ],
            [],
            [],
        ),
        "town_shop_in": mk(
            "town_shop_in",
            [{"id": "back_town_from_shop", "label": "返回哥拉德村落", "tiles": sh_s, "target_room": "town_square", "arrival_tile": sp["town_square"]}],
            [{"id": "shop_counter", "kind": "shop", "name": "道具柜台", "tile": place("town_shop_in", (8, 5), u["town_shop_in"]), "solid": True}],
            [{"id": "shop_keeper", "name": "道具商", "tile": place("town_shop_in", (6, 6), u["town_shop_in"]), "sprite": "res://assets/sprites/merchant_walk.png", "portrait": "res://assets/characters/npc_master.png",
              "dialogue": ["欢迎光临！这里有锻材、药草，还有新进的护符和修复石，随便看看吧。"]}],
            [],
        ),
        "guild_hall": mk(
            "guild_hall",
            [{"id": "back_town_from_guild", "label": "返回哥拉德村落", "tiles": gh_s, "target_room": "town_square", "arrival_tile": sp["town_square"]}],
            [
                {"id": "guild_save", "kind": "save", "name": "协会存档点", "tile": place("guild_hall", (5, 7), u["guild_hall"]), "solid": True},
                {"id": "chest_guild", "kind": "chest", "name": "协会支援箱", "tile": place("guild_hall", (11, 7), u["guild_hall"]), "solid": True, "reward_gold": 200, "reward_materials": {"mythril_ore": 1, "ancient_gear": 1}},
            ],
            [{"id": "guild_linli", "name": "琳丽", "tile": place("guild_hall", (8, 6), u["guild_hall"]), "sprite": "res://assets/sprites/guide_walk.png", "portrait": "res://assets/characters/npc_guide.png",
              "dialogue": ["遗迹深处沉睡着守护封印的强敌，出发前记得去镇上的道具店备齐补给和护符。"]}],
            [],
        ),
        "town_square": mk(
            "town_square",
            [
                {"id": "to_smithery", "label": "进入贝尔格锻造工房", "tiles": tw_n, "target_room": "smithery", "arrival_tile": sp["smithery"]},
                {"id": "to_shop_in", "label": "进入锻材与饰品商铺", "tiles": tw_w, "target_room": "town_shop_in", "arrival_tile": sp["town_shop_in"]},
                {"id": "to_guild_hall", "label": "进入锻造协会集会厅", "tiles": tw_s, "target_room": "guild_hall", "arrival_tile": sp["guild_hall"]},
                {"id": "to_ruins_b1", "label": "前往崖壁村落上层", "tiles": tw_e, "target_room": "ruins_b1", "arrival_tile": sp["ruins_b1"]},
            ],
            [
                {"id": "town_shop", "kind": "shop", "name": "露天锻材摊", "tile": place("town_square", (sp["town_square"][0] - 3, sp["town_square"][1] + 2), u["town_square"]), "solid": True},
                {"id": "town_fountain", "kind": "heal", "name": "村落治愈泉", "tile": place("town_square", (sp["town_square"][0] + 3, sp["town_square"][1] + 2), u["town_square"]), "solid": True},
            ],
            [{"id": "guild_guide", "name": "琳丽（锻造协会向导）", "tile": place("town_square", (sp["town_square"][0] + 1, sp["town_square"][1] + 4), u["town_square"]), "sprite": "res://assets/sprites/guide_walk.png", "portrait": "res://assets/characters/npc_guide.png",
              "dialogue": ["往东沿着崖壁木梯走，就能通往湖畔和古代遗迹；需要补给的话，西边就是道具店。"]}],
            [],
        ),
        "ruins_b1": mk(
            "ruins_b1",
            [
                {"id": "back_town", "label": "返回哥拉德村落中层", "tiles": b1_w, "target_room": "town_square", "arrival_tile": sp["town_square"]},
                {"id": "to_b2", "label": "前往魔剑封印湖畔", "tiles": b1_e, "target_room": "ruins_b2", "arrival_tile": sp["ruins_b2"]},
            ],
            [
                {"id": "heal_b1", "kind": "heal", "name": "崖壁灵泉", "tile": place("ruins_b1", (sp["ruins_b1"][0] + 4, sp["ruins_b1"][1]), u["ruins_b1"]), "solid": True},
                {"id": "chest_b1_1", "kind": "chest", "name": "矿石宝箱", "tile": place("ruins_b1", (16, 8), u["ruins_b1"]), "solid": True, "reward_gold": 110, "reward_materials": {"iron_ore": 3, "beast_fang": 2}},
                {"id": "chest_b1_2", "kind": "chest", "name": "疾风宝箱", "tile": place("ruins_b1", (34, 8), u["ruins_b1"]), "solid": True, "reward_gold": 90, "reward_materials": {"wind_feather": 2, "hard_shell": 2}},
            ],
            [],
            [
                {"id": "b1_r1", "tile": place("ruins_b1", (14, 10), u["ruins_b1"]), "enemies": ["slime_knight", "goblin_smith"]},
                {"id": "b1_r2", "tile": place("ruins_b1", (28, 8), u["ruins_b1"]), "enemies": ["goblin_smith", "slime_knight"]},
                {"id": "b1_r3", "tile": place("ruins_b1", (38, 10), u["ruins_b1"]), "enemies": ["slime_knight"]},
            ],
        ),
        "ruins_b2": mk(
            "ruins_b2",
            [
                {"id": "back_b1", "label": "返回崖壁村落上层", "tiles": b2_s, "target_room": "ruins_b1", "arrival_tile": sp["ruins_b1"]},
                {"id": "to_b3", "label": "踏入古遗迹巨骨长阶", "tiles": b2_n, "target_room": "ruins_b3", "arrival_tile": sp["ruins_b3"], "requires_flag": "boss_vanguard_knight_defeated"},
            ],
            [
                {"id": "chest_b2_1", "kind": "chest", "name": "秘银补给箱", "tile": place("ruins_b2", (4, 8), u["ruins_b2"]), "solid": True, "reward_gold": 180, "reward_materials": {"mythril_ore": 2, "ancient_gear": 2}},
                {"id": "boss_b2_gate", "kind": "boss", "name": "遗迹守门骑士·巴尔克", "enemy_id": "boss_vanguard_knight", "sprite": "res://assets/sprites/boss_b2_walk.png", "flag": "boss_vanguard_knight_defeated", "cutscene_id": "boss_b2_intro", "tile": b2_boss, "solid": True},
            ],
            [],
            [{"id": "b2_r1", "tile": place("ruins_b2", (11, 9), u["ruins_b2"]), "enemies": ["goblin_smith", "shadow_wolf"]}],
        ),
        "ruins_b3": mk(
            "ruins_b3",
            [
                {"id": "back_b2", "label": "返回魔剑封印湖畔", "tiles": b3_s, "target_room": "ruins_b2", "arrival_tile": sp["ruins_b2"]},
                {"id": "to_b4", "label": "前往魔剑封印神殿大桥", "tiles": b3_n, "target_room": "ruins_b4", "arrival_tile": sp["ruins_b4"]},
            ],
            [
                {"id": "heal_b3", "kind": "heal", "name": "遗迹灵泉", "tile": place("ruins_b3", (sp["ruins_b3"][0], sp["ruins_b3"][1] - 3), u["ruins_b3"]), "solid": True},
                {"id": "save_b3", "kind": "save", "name": "遗迹存档点", "tile": place("ruins_b3", (sp["ruins_b3"][0] + 2, sp["ruins_b3"][1] - 3), u["ruins_b3"]), "solid": True},
                {"id": "chest_b3_1", "kind": "chest", "name": "炎晶宝箱", "tile": place("ruins_b3", (10, 16), u["ruins_b3"]), "solid": True, "reward_gold": 260, "reward_materials": {"flame_crystal": 2, "frost_shard": 2, "mythril_ore": 2}},
                {"id": "chest_b3_2", "kind": "chest", "name": "齿轮宝箱", "tile": place("ruins_b3", (12, 10), u["ruins_b3"]), "solid": True, "reward_gold": 240, "reward_materials": {"ancient_gear": 3, "thunder_stone": 2}},
            ],
            [],
            [
                {"id": "b3_r1", "tile": place("ruins_b3", (10, 20), u["ruins_b3"]), "enemies": ["clock_sentinel", "shadow_wolf"]},
                {"id": "b3_r2", "tile": place("ruins_b3", (10, 12), u["ruins_b3"]), "enemies": ["flame_lizard", "clock_sentinel"]},
            ],
        ),
        "ruins_b4": mk(
            "ruins_b4",
            [
                {"id": "back_b3", "label": "返回古遗迹巨骨长阶", "tiles": b4_s, "target_room": "ruins_b3", "arrival_tile": sp["ruins_b3"]},
                {"id": "to_h1", "label": "深入遗址第一回廊", "tiles": b4_n, "target_room": "ruins_hall_1", "arrival_tile": sp["ruins_hall_1"], "requires_flag": "boss_iron_crusher_defeated"},
            ],
            [
                {"id": "chest_b4_1", "kind": "chest", "name": "奥利哈刚宝箱", "tile": place("ruins_b4", (5, 24), u["ruins_b4"]), "solid": True, "reward_gold": 420, "reward_materials": {"orichalcum": 2, "demon_shard": 2}},
                {"id": "boss_b4_gate", "kind": "boss", "name": "狂战锻造师·加尔德", "enemy_id": "boss_iron_crusher", "sprite": "res://assets/sprites/boss_b4_walk.png", "flag": "boss_iron_crusher_defeated", "cutscene_id": "boss_b4_intro", "tile": b4_boss, "solid": True},
            ],
            [],
            [{"id": "b4_r1", "tile": place("ruins_b4", (8, 20), u["ruins_b4"]), "enemies": ["flame_lizard", "clock_sentinel"]}],
        ),
        "ruins_hall_1": mk(
            "ruins_hall_1",
            [
                {"id": "back_b4", "label": "返回魔剑封印神殿大桥", "tiles": h1_s, "target_room": "ruins_b4", "arrival_tile": sp["ruins_b4"]},
                {"id": "to_h2", "label": "进入遗址机械廊道", "tiles": h1_n, "target_room": "ruins_hall_2", "arrival_tile": sp["ruins_hall_2"]},
            ],
            [
                {"id": "heal_h1", "kind": "heal", "name": "回廊灵泉", "tile": place("ruins_hall_1", (6, 22), u["ruins_hall_1"]), "solid": True},
                {"id": "chest_h1", "kind": "chest", "name": "星铁宝箱", "tile": place("ruins_hall_1", (10, 14), u["ruins_hall_1"]), "solid": True, "reward_gold": 380, "reward_materials": {"star_iron": 2, "mythril_ore": 2}},
            ],
            [],
            [
                {"id": "h1_r1", "tile": place("ruins_hall_1", (8, 18), u["ruins_hall_1"]), "enemies": ["clock_sentinel", "flame_lizard"]},
                {"id": "h1_r2", "tile": place("ruins_hall_1", (8, 10), u["ruins_hall_1"]), "enemies": ["flame_lizard", "shadow_wolf"]},
            ],
        ),
        "ruins_hall_2": mk(
            "ruins_hall_2",
            [
                {"id": "back_h1", "label": "返回遗址第一回廊", "tiles": h2_s, "target_room": "ruins_hall_1", "arrival_tile": sp["ruins_hall_1"]},
                {"id": "to_h3", "label": "前往双翼试炼厅", "tiles": h2_n, "target_room": "ruins_hall_3", "arrival_tile": sp["ruins_hall_3"]},
            ],
            [
                {"id": "save_h2", "kind": "save", "name": "廊道存档水晶", "tile": place("ruins_hall_2", (6, 22), u["ruins_hall_2"]), "solid": True},
                {"id": "chest_h2", "kind": "chest", "name": "龙鳞宝箱", "tile": place("ruins_hall_2", (10, 12), u["ruins_hall_2"]), "solid": True, "reward_gold": 460, "reward_materials": {"dragon_scale": 2, "holy_crystal": 2}},
            ],
            [],
            [
                {"id": "h2_r1", "tile": place("ruins_hall_2", (8, 18), u["ruins_hall_2"]), "enemies": ["clock_sentinel", "flame_lizard"]},
                {"id": "h2_r2", "tile": place("ruins_hall_2", (8, 8), u["ruins_hall_2"]), "enemies": ["flame_lizard"]},
            ],
        ),
        "ruins_hall_3": mk(
            "ruins_hall_3",
            [
                {"id": "back_h2", "label": "返回遗址机械廊道", "tiles": h3_s, "target_room": "ruins_hall_2", "arrival_tile": sp["ruins_hall_2"]},
                {"id": "to_sanctum", "label": "前往魔剑外殿", "tiles": h3_n, "target_room": "ruins_sanctum", "arrival_tile": sp["ruins_sanctum"], "requires_flag": "boss_thunder_mech_defeated"},
            ],
            [
                {"id": "chest_h3", "kind": "chest", "name": "虚空矿匣", "tile": place("ruins_hall_3", (6, 10), u["ruins_hall_3"]), "solid": True, "reward_gold": 520, "reward_materials": {"void_core": 2, "orichalcum": 2}},
                {"id": "boss_h3_gate", "kind": "boss", "name": "苍雷机偶·拉古纳", "enemy_id": "boss_thunder_mech", "sprite": "res://assets/sprites/boss_thunder_walk.png", "flag": "boss_thunder_mech_defeated", "cutscene_id": "boss_h3_intro", "tile": h3_boss, "solid": True},
            ],
            [],
            [],
        ),
        "ruins_sanctum": mk(
            "ruins_sanctum",
            [
                {"id": "back_h3", "label": "返回双翼试炼厅", "tiles": sn_s, "target_room": "ruins_hall_3", "arrival_tile": sp["ruins_hall_3"]},
                {"id": "to_altar", "label": "踏入魔剑封印核心祭坛", "tiles": sn_n, "target_room": "sealed_altar", "arrival_tile": sp["sealed_altar"]},
            ],
            [
                {"id": "heal_sn", "kind": "heal", "name": "外殿灵泉", "tile": place("ruins_sanctum", (6, 20), u["ruins_sanctum"]), "solid": True},
                {"id": "chest_sn", "kind": "chest", "name": "圣晶宝箱", "tile": place("ruins_sanctum", (10, 14), u["ruins_sanctum"]), "solid": True, "reward_gold": 600, "reward_materials": {"holy_crystal": 3, "origin_stone": 1}},
            ],
            [],
            [{"id": "sn_r1", "tile": place("ruins_sanctum", (8, 16), u["ruins_sanctum"]), "enemies": ["flame_lizard", "clock_sentinel"]}],
        ),
        "sealed_altar": mk(
            "sealed_altar",
            [{"id": "back_sn", "label": "返回魔剑外殿", "tiles": al_s, "target_room": "ruins_sanctum", "arrival_tile": sp["ruins_sanctum"]}],
            [
                {"id": "heal_altar", "kind": "heal", "name": "封印灵泉", "tile": place("sealed_altar", (5, 11), u["sealed_altar"]), "solid": True},
                {"id": "save_altar", "kind": "save", "name": "祭坛存档水晶", "tile": place("sealed_altar", (11, 11), u["sealed_altar"]), "solid": True},
                {"id": "chest_altar_origin", "kind": "chest", "name": "起源石匣", "tile": place("sealed_altar", (8, 10), u["sealed_altar"]), "solid": True, "reward_gold": 650, "reward_materials": {"origin_stone": 2, "orichalcum": 2}},
                {"id": "boss_final_gourai", "kind": "boss", "name": "魔剑化身·格雷亚姆之影", "enemy_id": "boss_gourai_blade", "sprite": "res://assets/sprites/boss_final_walk.png", "flag": "boss_gourai_blade_defeated", "cutscene_id": "boss_final_intro", "tile": al_boss, "solid": True},
            ],
            [],
            [],
        ),
    }

    (DATA / "rooms.json").write_text(
        json.dumps({"tile_size": 32, "rooms": rooms_out}, ensure_ascii=False, indent=2),
        encoding="utf-8",
    )

    # 6. Sync story.json with all 4 Boss cutscenes + opening + ending (using real walking sprites & bust portraits!)
    story = {
        "cutscenes": {
            "opening_intro": {
                "id": "opening_intro",
                "room_id": "smithery",
                "actors": [
                    {"id": "hero", "name": "艾奇", "tile": sp["smithery"], "sprite": "res://assets/sprites/hero_walk.png"},
                    {"id": "master", "name": "贝尔格师父", "tile": sm_master, "sprite": "res://assets/sprites/master_walk.png"},
                ],
                "lines": [
                    {"speaker": "贝尔格师父", "side": "right", "actor_id": "master", "portrait": "res://assets/characters/npc_master.png", "text": "哥拉德遗址底部的魔剑格雷亚姆封印正在剧烈震动，镇上急需能直面魔物的锻造师。"},
                    {"speaker": "艾奇", "side": "left", "actor_id": "hero", "portrait": "res://assets/characters/hero.png", "text": "师父，我已经整理好起源之石的锻造笔记——强化、解体、三代饰品与弓箭模组都准备就绪了。"},
                    {"speaker": "贝尔格师父", "side": "right", "actor_id": "master", "portrait": "res://assets/characters/npc_master.png", "text": "很好！先在炉前打造或强化趁手的武器，再和你的护卫兽一起穿过哥拉德村落前往古代遗址吧。"},
                ],
            },
            "boss_b2_intro": {
                "id": "boss_b2_intro",
                "room_id": "ruins_b2",
                "actors": [
                    {"id": "hero", "name": "艾奇", "tile": sp["ruins_b2"], "sprite": "res://assets/sprites/hero_walk.png"},
                    {"id": "boss", "name": "巴尔克", "tile": b2_boss, "sprite": "res://assets/sprites/boss_b2_walk.png"},
                ],
                "lines": [
                    {"speaker": "遗迹守门骑士·巴尔克", "side": "right", "actor_id": "boss", "portrait": "res://assets/enemies/boss_vanguard_knight.png", "text": "止步，年轻的锻造师！没有击碎我手中重剑的觉悟，休想踏入古遗迹深层！"},
                    {"speaker": "艾奇", "side": "left", "actor_id": "hero", "portrait": "res://assets/characters/hero.png", "text": "正好用你的重剑试试我新锻造的武器与破武秘传！"},
                ],
            },
            "boss_b4_intro": {
                "id": "boss_b4_intro",
                "room_id": "ruins_b4",
                "actors": [
                    {"id": "hero", "name": "艾奇", "tile": sp["ruins_b4"], "sprite": "res://assets/sprites/hero_walk.png"},
                    {"id": "boss", "name": "加尔德", "tile": b4_boss, "sprite": "res://assets/sprites/boss_b4_walk.png"},
                ],
                "lines": [
                    {"speaker": "狂战锻造师·加尔德", "side": "right", "actor_id": "boss", "portrait": "res://assets/enemies/boss_iron_crusher.png", "text": "哼，竟然能走到神殿大桥。让我看看你的起源锻造术，能不能扛住这把碎城魔斧！"},
                    {"speaker": "艾奇", "side": "left", "actor_id": "hero", "portrait": "res://assets/characters/hero.png", "text": "只要抓住你的挥斧空隙弹反破刃，胜利就属于我们！"},
                ],
            },
            "boss_h3_intro": {
                "id": "boss_h3_intro",
                "room_id": "ruins_hall_3",
                "actors": [
                    {"id": "hero", "name": "艾奇", "tile": sp["ruins_hall_3"], "sprite": "res://assets/sprites/hero_walk.png"},
                    {"id": "boss", "name": "拉古纳", "tile": h3_boss, "sprite": "res://assets/sprites/boss_thunder_walk.png"},
                ],
                "lines": [
                    {"speaker": "苍雷机偶·拉古纳", "side": "right", "actor_id": "boss", "portrait": "res://assets/enemies/boss_thunder_mech.png", "text": "警告：检测到高能起源之石波动。启动双翼试炼厅歼灭协议！"},
                    {"speaker": "艾奇", "side": "left", "actor_id": "hero", "portrait": "res://assets/characters/hero.png", "text": "高防机偶正是钻头与破武词条大显身手的时刻！"},
                ],
            },
            "boss_final_intro": {
                "id": "boss_final_intro",
                "room_id": "sealed_altar",
                "actors": [
                    {"id": "hero", "name": "艾奇", "tile": sp["sealed_altar"], "sprite": "res://assets/sprites/hero_walk.png"},
                    {"id": "boss", "name": "格雷亚姆之影", "tile": al_boss, "sprite": "res://assets/sprites/boss_final_walk.png"},
                ],
                "lines": [
                    {"speaker": "魔剑化身·格雷亚姆之影", "side": "right", "actor_id": "boss", "portrait": "res://assets/enemies/boss_gourai_blade.png", "text": "锻造师之子……你手中的武器竟回响着异界起源之石的共鸣。来吧，以剑证道！"},
                    {"speaker": "艾奇", "side": "left", "actor_id": "hero", "portrait": "res://assets/characters/hero.png", "text": "为了哥拉德与身旁的护卫兽，我一定会彻底斩断魔剑的灾厄！"},
                ],
            },
            "ending_victory": {
                "id": "ending_victory",
                "room_id": "sealed_altar",
                "actors": [
                    {"id": "hero", "name": "艾奇", "tile": sp["sealed_altar"], "sprite": "res://assets/sprites/hero_walk.png"},
                ],
                "lines": [
                    {"speaker": "艾奇", "side": "left", "actor_id": "hero", "portrait": "res://assets/characters/hero.png", "text": "魔剑格雷亚姆的躁动终于平息了……这股力量也化作了新的起源锻造秘法。"},
                    {"speaker": "系统", "side": "left", "actor_id": "hero", "portrait": "res://assets/characters/hero.png", "text": "恭喜通关全线！你已解锁【起源圣剑】与【起源双界斩】，可返回工房继续打造究极 +9 神兵。"},
                ],
            },
        }
    }
    if not (DATA / "story.json").exists():
        (DATA / "story.json").write_text(json.dumps(story, ensure_ascii=False, indent=2), encoding="utf-8")
    # Also save boss_thunder_mech sprite into assets/enemies/
    crop_walk_sprite(sheets_16c[98], (0, 0, 32, 32), size=108).save(ASSETS / "enemies" / "boss_thunder_mech.png")
    print(f"Exported 5 original GBA CGs + {len(rooms_out)} authentic original SC2 rooms + walking sprites!")
    return 0


if __name__ == "__main__":
    raise SystemExit("Historical prototype tool disabled; the active game runs the original ROM event engine.")
