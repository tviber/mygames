#!/usr/bin/env python3
"""
Extracts authentic original GBA CG4 sprites & portraits directly from the
Summon Night: Swordcraft Story 2 (BSKJ) ROM into godot/assets/characters/ and godot/assets/enemies/
using integer nearest-neighbor scaling (zero blur, faithful GBA pixel art).
"""

from __future__ import annotations

import struct
import zipfile
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
ORIGINAL = ROOT / "original"
ASSETS = ROOT / "archive" / "godot-prototype" / "assets"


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


def rgb555(v: int, transparent: bool) -> tuple[int, int, int, int]:
    return (
        ((v & 31) * 255) // 31,
        (((v >> 5) & 31) * 255) // 31,
        (((v >> 10) & 31) * 255) // 31,
        0 if transparent else 255,
    )


def decode_cg4(raw: bytes, tw: int = 8):
    if len(raw) < 0x30 or raw[:4] != b"CG4 ":
        return None
    ts, ps, tc, pc, toff, poff = struct.unpack_from("<6I", raw, 0x14)
    if toff < 0x2C or toff + ts > len(raw) or poff < 0x2C or poff + ps > len(raw) or ps < 32:
        return None
    nt = min(tc, ts // 32)
    if nt <= 0:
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
    return img, nt, pc


def crop_and_scale(sheet: Image.Image, crop_box: tuple[int, int, int, int], target_size: int = 96, add_shadow: bool = True) -> Image.Image:
    cropped = sheet.crop(crop_box)
    bbox = cropped.getbbox()
    if bbox:
        cropped = cropped.crop(bbox)
    # Integer nearest-neighbor scale up to fit cleanly
    scale = max(1, min((target_size - 8) // max(1, cropped.width), (target_size - 12) // max(1, cropped.height)))
    scaled = cropped.resize((cropped.width * scale, cropped.height * scale), Image.Resampling.NEAREST)
    canvas = Image.new("RGBA", (target_size, target_size), (0, 0, 0, 0))
    if add_shadow:
        d = ImageDraw.Draw(canvas)
        sw = min(target_size - 16, scaled.width)
        cx = target_size // 2
        d.ellipse([cx - sw // 2, target_size - 14, cx + sw // 2, target_size - 3], fill=(10, 8, 16, 145))
    ox = (target_size - scaled.width) // 2
    oy = target_size - 8 - scaled.height
    canvas.paste(scaled, (ox, max(2, oy)), scaled)
    return canvas


def main() -> int:
    raise SystemExit("Archived prototype generator: disabled because its inferred maps, roles or stats are not original-game evidence. Use the read-only audit extractors and build_sc3_patch.py instead.")
    zips = list(ORIGINAL.glob("*铸剑物语+2*.zip"))
    if not zips:
        raise FileNotFoundError("BSKJ ROM zip not found in original/")
    with zipfile.ZipFile(zips[0]) as zf:
        gba = [m for m in zf.namelist() if m.lower().endswith(".gba")][0]
        rom = zf.read(gba)

    sheets_tw8: list[Image.Image] = []
    sheets_tw4: list[Image.Image] = []
    off = 0x1000
    while off + 8 < len(rom):
        if rom[off] == 0x10:
            res = decompress_lz77_10(rom, off)
            if res:
                raw, clen = res
                if raw[:4] == b"CG4 ":
                    dec8 = decode_cg4(raw, tw=8)
                    dec4 = decode_cg4(raw, tw=4)
                    if dec8 and dec4:
                        im8, nt, pc = dec8
                        if 48 <= nt <= 144 and pc == 16:
                            sheets_tw8.append(im8)
                            sheets_tw4.append(dec4[0])
                off = ((off + clen + 3) // 4) * 4
                continue
        off += 4

    assert len(sheets_tw8) >= 110, f"Expected >=110 16-color CG4 sheets, got {len(sheets_tw8)}"

    # Characters & 4 Guardians (64px-wide bust portraits use tw=8)
    char_map = {
        "hero.png": (8, (0, 0, 64, 80), 96, False),                  # 艾奇
        "hero_female.png": (9, (0, 0, 64, 80), 96, False),           # 艾尔
        "npc_master.png": (11, (0, 0, 64, 80), 96, False),           # 贝尔格
        "npc_guide.png": (16, (0, 0, 64, 80), 96, False),            # 琳丽
        "npc_igzeld.png": (14, (0, 0, 64, 80), 96, False),           # 黑骑士伊格泽尔德
        "guardian_kuuya.png": (18, (0, 0, 64, 96), 96, False),       # 龙牙
        "guardian_dinah.png": (17, (0, 0, 64, 80), 96, False),       # 莱奇
        "guardian_kilphis.png": (14, (0, 0, 64, 80), 96, False),     # 蒂娜/魔人系
        "guardian_rasho.png": (12, (0, 0, 64, 64), 96, False),       # 阿诺
    }
    for fname, (idx, box, sz, shadow) in char_map.items():
        crop_and_scale(sheets_tw8[idx], box, sz, shadow).save(ASSETS / "characters" / fname)

    # Enemies & Bosses (32x32 GBA OBJ sprites use tw=4 for full-body intact rendering!)
    enemy_map = {
        "slime_knight.png": (102, (0, 0, 32, 32), 88, True),         # 水栖魔物
        "goblin_smith.png": (99, (0, 0, 32, 32), 88, True),          # 哥布林锻兵
        "shadow_wolf.png": (96, (0, 0, 32, 32), 88, True),           # 暗影魔狼
        "clock_sentinel.png": (94, (0, 0, 32, 32), 88, True),        # 遗迹魔械哨兵
        "flame_lizard.png": (93, (0, 0, 32, 32), 88, True),          # 炎蜥战士
        "boss_vanguard_knight.png": (36, (0, 0, 32, 32), 108, True), # 重甲蓝骑士·巴尔克
        "boss_iron_crusher.png": (40, (0, 0, 32, 32), 108, True),    # 狂战锻造师·加尔德
        "boss_thunder_mech.png": (98, (0, 0, 32, 32), 108, True),    # 苍雷机偶·拉古纳
        "boss_gourai_blade.png": (65, (0, 0, 32, 32), 112, True),    # 魔剑化身·格雷亚姆之影
    }
    for fname, (idx, box, sz, shadow) in enemy_map.items():
        crop_and_scale(sheets_tw4[idx], box, sz, shadow).save(ASSETS / "enemies" / fname)

    print(f"Synced {len(char_map)} original GBA character portraits & {len(enemy_map)} original GBA enemy/boss sprites into godot/assets/.")
    return 0


if __name__ == "__main__":
    raise SystemExit("Historical prototype tool disabled; it must not rewrite active game assets.")
