#!/usr/bin/env python3
"""
Asset & Audio Generation Pipeline for Summon Night: Swordcraft Story 2+ (Godot 4.7.2).
Generates:
  - 1:1 collision-aligned pixel-art room maps from godot/data/rooms.json
  - Characters, 4 Guardian Beasts, 8 Enemies/Bosses, Roamer sprite
  - 6 Weapon class icons (Sword, Axe, Spear, Knuckle, Drill, Bow)
  - High-visibility in-world props (Forge, Chest, Fountain, Save Crystal, Shop, Bed)
  - Synthesized WAV sound effects (swing, hit, parry, break, forge, magic, chest, ui_click)
  - Visual QA audit sheets: analysis/hitbox_audit.png & analysis/rooms_overview.png
"""

from __future__ import annotations

import json
import math
import struct
import wave
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
GODOT = ROOT / "archive" / "godot-prototype"
DATA = GODOT / "data"
ASSETS = GODOT / "assets"
ANALYSIS = ROOT / "analysis"


THEME_PALETTES = {
    "smithery": {
        "wall": (52, 36, 32),
        "wall_hi": (84, 56, 46),
        "floor_a": (92, 66, 48),
        "floor_b": (82, 58, 42),
        "pillar": (62, 42, 36),
        "accent": (224, 152, 68),
    },
    "town": {
        "wall": (62, 66, 82),
        "wall_hi": (96, 102, 124),
        "floor_a": (118, 114, 102),
        "floor_b": (108, 104, 92),
        "pillar": (78, 72, 68),
        "accent": (212, 175, 90),
    },
    "ruins_moss": {
        "wall": (34, 48, 44),
        "wall_hi": (56, 78, 68),
        "floor_a": (66, 82, 72),
        "floor_b": (58, 74, 64),
        "pillar": (42, 60, 50),
        "accent": (118, 198, 132),
    },
    "ruins_iron": {
        "wall": (40, 44, 56),
        "wall_hi": (66, 72, 92),
        "floor_a": (72, 76, 88),
        "floor_b": (64, 68, 80),
        "pillar": (50, 54, 68),
        "accent": (180, 140, 88),
    },
    "ruins_lava": {
        "wall": (54, 28, 28),
        "wall_hi": (88, 44, 38),
        "floor_a": (76, 52, 48),
        "floor_b": (66, 44, 40),
        "pillar": (62, 34, 30),
        "accent": (255, 118, 56),
    },
    "ruins_thunder": {
        "wall": (32, 36, 62),
        "wall_hi": (56, 64, 108),
        "floor_a": (58, 66, 98),
        "floor_b": (50, 58, 88),
        "pillar": (42, 48, 80),
        "accent": (122, 196, 255),
    },
    "altar": {
        "wall": (38, 22, 48),
        "wall_hi": (72, 42, 92),
        "floor_a": (56, 38, 70),
        "floor_b": (48, 32, 62),
        "pillar": (46, 28, 60),
        "accent": (232, 186, 92),
    },
}


def draw_room_map(room: dict, tile_size: int) -> Image.Image:
    cols, rows = room["cols"], room["rows"]
    w, h = cols * tile_size, rows * tile_size
    pal = THEME_PALETTES.get(room.get("theme", "ruins_iron"), THEME_PALETTES["ruins_iron"])
    img = Image.new("RGBA", (w, h), (*pal["wall"], 255))
    d = ImageDraw.Draw(img)

    # 1. Floor interior (1..cols-2, 1..rows-2)
    for y in range(rows):
        for x in range(cols):
            x0, y0 = x * tile_size, y * tile_size
            x1, y1 = x0 + tile_size - 1, y0 + tile_size - 1
            is_border = x == 0 or y == 0 or x == cols - 1 or y == rows - 1
            if is_border:
                d.rectangle([x0, y0, x1, y1], fill=pal["wall"])
                d.rectangle([x0 + 2, y0 + 2, x1 - 2, y0 + 10], fill=pal["wall_hi"])
                d.line([x0, y1, x1, y1], fill=(20, 16, 24))
            else:
                base = pal["floor_a"] if (x + y) % 2 == 0 else pal["floor_b"]
                d.rectangle([x0, y0, x1, y1], fill=base)
                # Subtle stone tile bevel
                d.rectangle([x0 + 1, y0 + 1, x1 - 1, y1 - 1], outline=(base[0] - 8, base[1] - 8, base[2] - 8))
                if (x * 7 + y * 13) % 11 == 0:
                    d.rectangle([x0 + 10, y0 + 14, x0 + 16, y0 + 18], fill=pal["wall_hi"])

    # 2. Blocked interior obstacles (pillars, forge counters, statues) - 1:1 with blocked_rects
    for rect in room.get("blocked_rects", []):
        bx, by, bw, bh = rect
        x0, y0 = bx * tile_size, by * tile_size
        x1, y1 = (bx + bw) * tile_size - 1, (by + bh) * tile_size - 1
        d.rectangle([x0 + 3, y0 + 3, x1 - 3, y1 - 3], fill=pal["pillar"], outline=pal["accent"], width=2)
        d.rectangle([x0 + 8, y0 + 8, x1 - 8, y0 + 18], fill=pal["wall_hi"])
        # Inner emblem
        cx, cy = (x0 + x1) // 2, (y0 + y1) // 2
        d.polygon([(cx, cy - 10), (cx + 10, cy), (cx, cy + 10), (cx - 10, cy)], fill=pal["accent"])

    # 3. Multi-tile doorways / exits with glowing floor runes
    for ex in room.get("exits", []):
        for tx, ty in ex["tiles"]:
            x0, y0 = tx * tile_size, ty * tile_size
            x1, y1 = x0 + tile_size - 1, y0 + tile_size - 1
            d.rectangle([x0 + 4, y0 + 4, x1 - 4, y1 - 4], fill=(pal["accent"][0] // 2, pal["accent"][1] // 2, pal["accent"][2] // 2, 220), outline=pal["accent"], width=2)
            # Arrow chevrons
            cx, cy = (x0 + x1) // 2, (y0 + y1) // 2
            d.ellipse([cx - 6, cy - 6, cx + 6, cy + 6], fill=pal["accent"])

    # 4. Crisp inner gold border frame along interior perimeter
    d.rectangle(
        [tile_size - 2, tile_size - 2, (cols - 1) * tile_size + 1, (rows - 1) * tile_size + 1],
        outline=pal["accent"],
        width=2,
    )
    return img


def draw_character_sprite(primary: tuple, secondary: tuple, accent: tuple, style: str = "hero", size: int = 64) -> Image.Image:
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    # Ground shadow
    d.ellipse([14, 52, 50, 61], fill=(10, 8, 16, 150))
    # Boots / Legs
    d.rectangle([20, 44, 28, 56], fill=(42, 34, 48))
    d.rectangle([36, 44, 44, 56], fill=(42, 34, 48))
    # Torso / Tunic
    d.rounded_rectangle([16, 24, 48, 46], radius=6, fill=primary, outline=(24, 18, 28), width=2)
    d.rectangle([26, 26, 38, 44], fill=secondary)
    # Belt
    d.rectangle([17, 38, 47, 42], fill=accent)
    # Head
    if style == "dragon":
        d.ellipse([18, 8, 46, 30], fill=primary, outline=(24, 18, 28), width=2)
        d.polygon([(16, 12), (24, 4), (26, 14)], fill=accent)
        d.polygon([(48, 12), (40, 4), (38, 14)], fill=accent)
    elif style == "oni":
        d.ellipse([18, 9, 46, 31], fill=(246, 214, 186), outline=(24, 18, 28), width=2)
        d.polygon([(20, 10), (24, 2), (28, 11)], fill=accent)
        d.polygon([(44, 10), (40, 2), (36, 11)], fill=accent)
    elif style == "mecha":
        d.rounded_rectangle([18, 9, 46, 30], radius=5, fill=secondary, outline=accent, width=2)
        d.rectangle([22, 16, 42, 22], fill=accent)
    else:
        d.ellipse([19, 9, 45, 31], fill=(248, 216, 188), outline=(24, 18, 28), width=2)
        # Hair / headband
        d.pieslice([17, 6, 47, 26], 180, 360, fill=secondary)
        d.rectangle([19, 13, 45, 16], fill=accent)
    # Eyes
    if style != "mecha":
        d.rectangle([25, 19, 28, 23], fill=(26, 20, 36))
        d.rectangle([36, 19, 39, 23], fill=(26, 20, 36))
    # Weapon/hammer hint on side
    if style == "hero":
        d.rectangle([48, 20, 53, 44], fill=(190, 204, 224), outline=(30, 30, 42))
        d.rectangle([45, 38, 56, 42], fill=accent)
    return img


def draw_enemy_sprite(primary: tuple, secondary: tuple, accent: tuple, is_boss: bool = False) -> Image.Image:
    size = 96 if is_boss else 72
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    cx = size // 2
    # Shadow
    d.ellipse([size // 6, size - 16, size - size // 6, size - 4], fill=(10, 6, 14, 165))
    # Armored body
    d.rounded_rectangle([size // 5, size // 3, size - size // 5, size - 14], radius=10, fill=primary, outline=(18, 12, 24), width=3)
    # Pauldrons
    d.ellipse([size // 8, size // 3 - 4, size // 3 + 4, size // 2 + 4], fill=secondary, outline=accent, width=2)
    d.ellipse([size - size // 3 - 4, size // 3 - 4, size - size // 8, size // 2 + 4], fill=secondary, outline=accent, width=2)
    # Helm / Head
    d.ellipse([cx - size // 5, size // 8, cx + size // 5, size // 2 - 4], fill=secondary, outline=(18, 12, 24), width=2)
    # Glowing eyes
    d.rectangle([cx - 10, size // 4 + 2, cx - 3, size // 4 + 7], fill=accent)
    d.rectangle([cx + 3, size // 4 + 2, cx + 10, size // 4 + 7], fill=accent)
    # Boss horns / crown
    if is_boss:
        d.polygon([(cx - 18, 18), (cx - 28, 4), (cx - 8, 14)], fill=accent)
        d.polygon([(cx + 18, 18), (cx + 28, 4), (cx + 8, 14)], fill=accent)
    # Held enemy weapon on left side (facing player)
    d.rectangle([8, size // 4, 18, size - 22], fill=(210, 218, 232), outline=(28, 22, 34), width=2)
    d.rectangle([4, size // 2 + 4, 22, size // 2 + 10], fill=accent)
    return img


def draw_weapon_icon(kind: str, color_hex: str) -> Image.Image:
    rgb = tuple(int(color_hex.lstrip("#")[i : i + 2], 16) for i in (0, 2, 4))
    img = Image.new("RGBA", (64, 64), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([2, 2, 61, 61], radius=10, fill=(20, 16, 28, 230), outline=(212, 175, 90, 220), width=2)
    if kind == "sword":
        d.polygon([(16, 48), (46, 12), (52, 18), (22, 54)], fill=rgb, outline=(245, 245, 255))
        d.line([(12, 42), (24, 54)], fill=(212, 175, 90), width=4)
    elif kind == "axe":
        d.line([(16, 52), (48, 16)], fill=(168, 118, 72), width=5)
        d.pieslice([26, 10, 56, 40], -35, 115, fill=rgb, outline=(245, 245, 255))
    elif kind == "spear":
        d.line([(12, 54), (44, 22)], fill=(182, 134, 84), width=4)
        d.polygon([(40, 26), (54, 10), (48, 28)], fill=rgb, outline=(245, 245, 255))
    elif kind == "knuckle":
        d.rounded_rectangle([14, 22, 50, 46], radius=8, fill=rgb, outline=(245, 245, 255), width=2)
        for sx in (20, 28, 36, 44):
            d.polygon([(sx, 22), (sx + 3, 14), (sx + 6, 22)], fill=(245, 236, 200))
    elif kind == "drill":
        d.polygon([(14, 48), (52, 12), (30, 52)], fill=rgb, outline=(245, 245, 255))
        d.line([(24, 40), (36, 42)], fill=(255, 235, 180), width=3)
        d.line([(32, 30), (42, 32)], fill=(255, 235, 180), width=3)
    elif kind == "bow":
        d.arc([12, 10, 48, 54], 270, 90, fill=rgb, width=5)
        d.line([(30, 12), (30, 52)], fill=(240, 240, 240), width=2)
        d.line([(14, 32), (52, 32)], fill=(245, 215, 110), width=3)
        d.polygon([(52, 32), (44, 27), (44, 37)], fill=(245, 215, 110))
    return img


def draw_prop_sprite(kind: str) -> Image.Image:
    img = Image.new("RGBA", (64, 64), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    # Soft aura + shadow
    d.ellipse([6, 44, 58, 60], fill=(12, 10, 18, 155))
    if kind == "chest":
        d.rounded_rectangle([8, 18, 56, 50], radius=5, fill=(138, 84, 38), outline=(232, 190, 88), width=3)
        d.line([(8, 31), (56, 31)], fill=(232, 190, 88), width=3)
        d.rectangle([28, 27, 36, 37], fill=(250, 220, 120))
    elif kind == "forge":
        d.rounded_rectangle([8, 22, 56, 52], radius=6, fill=(72, 68, 78), outline=(240, 148, 66), width=3)
        d.polygon([(18, 24), (32, 6), (46, 24)], fill=(255, 120, 42))
        d.polygon([(24, 24), (32, 12), (40, 24)], fill=(255, 224, 108))
    elif kind == "heal":
        d.ellipse([10, 16, 54, 52], fill=(42, 126, 178), outline=(146, 232, 255), width=3)
        d.ellipse([20, 24, 44, 42], fill=(132, 236, 255))
    elif kind == "save":
        d.polygon([(32, 6), (50, 30), (32, 54), (14, 30)], fill=(122, 176, 255), outline=(236, 246, 255), width=2)
    elif kind == "shop":
        d.rectangle([10, 24, 54, 52], fill=(116, 78, 48), outline=(224, 184, 92), width=2)
        d.polygon([(6, 24), (32, 8), (58, 24)], fill=(186, 58, 58), outline=(242, 212, 136))
    elif kind == "night_talk":
        d.rounded_rectangle([8, 24, 56, 50], radius=6, fill=(68, 56, 112), outline=(222, 194, 118), width=2)
        d.ellipse([38, 10, 52, 24], fill=(250, 226, 128))
    return img


def write_wav(path: Path, freq_start: float, freq_end: float, duration: float, volume: float = 0.35, wave_type: str = "square"):
    sr = 22050
    n_samples = int(sr * duration)
    with wave.open(str(path), "w") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(sr)
        frames = bytearray()
        for i in range(n_samples):
            t = i / sr
            ratio = i / max(1, n_samples - 1)
            freq = freq_start + (freq_end - freq_start) * ratio
            env = (1.0 - ratio) ** 1.4
            phase = 2.0 * math.pi * freq * t
            if wave_type == "square":
                s = 1.0 if math.sin(phase) >= 0 else -1.0
            elif wave_type == "noise":
                s = math.sin(i * 12.9898) * 43758.5453
                s = (s - math.floor(s)) * 2.0 - 1.0
            else:
                s = math.sin(phase)
            val = int(max(-32767, min(32767, s * env * volume * 32767)))
            frames += struct.pack("<h", val)
        wf.writeframes(bytes(frames))


def generate_hitbox_audit(weapons_data: dict):
    ANALYSIS.mkdir(parents=True, exist_ok=True)
    classes = list(weapons_data["weapon_classes"].values())
    w, h = 960, 420
    img = Image.new("RGBA", (w, h), (16, 14, 24, 255))
    d = ImageDraw.Draw(img)
    for idx, wc in enumerate(classes):
        col = idx % 3
        row = idx // 3
        ox = col * 320 + 70
        oy = row * 210 + 150
        d.rectangle([col * 320 + 8, row * 210 + 8, (col + 1) * 320 - 8, (row + 1) * 210 - 8], outline=(60, 56, 78))
        # Ground line
        d.line([(col * 320 + 16, oy), ((col + 1) * 320 - 16, oy)], fill=(100, 96, 120), width=2)
        # Hero hurtbox (blue)
        d.rectangle([ox - 20, oy - 64, ox + 20, oy], fill=(64, 130, 220, 120), outline=(120, 190, 255), width=2)
        # Weapon hitbox (red/gold)
        hb = wc["hitbox"]
        d.rectangle([ox + hb["x"], oy + hb["y"], ox + hb["x"] + hb["w"], oy + hb["y"] + hb["h"]], fill=(235, 76, 76, 120), outline=(255, 200, 90), width=2)
    img.save(ANALYSIS / "hitbox_audit.png")


def main() -> int:
    raise SystemExit("Archived prototype generator: disabled because its inferred maps, roles or stats are not original-game evidence. Use the read-only audit extractors and build_sc3_patch.py instead.")
    rooms_data = json.loads((DATA / "rooms.json").read_text(encoding="utf-8"))
    weapons_data = json.loads((DATA / "weapons.json").read_text(encoding="utf-8"))
    enemies_data = json.loads((DATA / "enemies.json").read_text(encoding="utf-8"))

    tile_size = rooms_data["tile_size"]
    for rid, room in rooms_data["rooms"].items():
        m_img = draw_room_map(room, tile_size)
        m_img.save(ASSETS / "maps" / f"{rid}.png")

    # Characters & 4 Guardians
    draw_character_sprite((56, 114, 196), (218, 72, 68), (236, 198, 92), "hero").save(ASSETS / "characters" / "hero.png")
    draw_character_sprite((112, 74, 52), (76, 72, 82), (220, 170, 82), "human").save(ASSETS / "characters" / "npc_master.png")
    draw_character_sprite((52, 126, 98), (38, 66, 74), (216, 186, 102), "human").save(ASSETS / "characters" / "npc_guide.png")
    draw_character_sprite((214, 82, 54), (242, 168, 78), (255, 224, 116), "dragon").save(ASSETS / "characters" / "guardian_kuuya.png")
    draw_character_sprite((214, 168, 48), (146, 56, 56), (255, 232, 120), "oni").save(ASSETS / "characters" / "guardian_dinah.png")
    draw_character_sprite((96, 68, 168), (54, 44, 96), (148, 224, 255), "human").save(ASSETS / "characters" / "guardian_kilphis.png")
    draw_character_sprite((66, 174, 196), (186, 214, 230), (246, 214, 118), "mecha").save(ASSETS / "characters" / "guardian_rasho.png")

    # Enemies & Bosses
    enemy_palettes = {
        "slime_knight": ((66, 164, 216), (48, 112, 168), (182, 240, 255)),
        "goblin_smith": ((86, 138, 72), (124, 82, 56), (244, 182, 78)),
        "shadow_wolf": ((72, 62, 108), (44, 38, 72), (222, 118, 255)),
        "clock_sentinel": ((148, 132, 92), (96, 86, 66), (120, 222, 255)),
        "flame_lizard": ((196, 68, 44), (132, 42, 34), (255, 206, 84)),
        "boss_vanguard_knight": ((86, 104, 146), (52, 62, 92), (244, 198, 86)),
        "boss_iron_crusher": ((156, 54, 52), (82, 34, 42), (255, 218, 92)),
        "boss_gourai_blade": ((94, 42, 136), (48, 22, 76), (255, 96, 138)),
    }
    for eid, edata in enemies_data["enemies"].items():
        p1, p2, acc = enemy_palettes[eid]
        draw_enemy_sprite(p1, p2, acc, is_boss=edata["is_boss"]).save(ASSETS / "enemies" / f"{eid}.png")

    # Roamer overworld sprite
    roamer = Image.new("RGBA", (56, 56), (0, 0, 0, 0))
    rd = ImageDraw.Draw(roamer)
    rd.ellipse([10, 40, 46, 52], fill=(10, 6, 16, 160))
    rd.ellipse([10, 12, 46, 46], fill=(56, 30, 74), outline=(228, 98, 116), width=2)
    rd.ellipse([18, 22, 25, 29], fill=(255, 214, 92))
    rd.ellipse([31, 22, 38, 29], fill=(255, 214, 92))
    roamer.save(ASSETS / "enemies" / "roamer.png")

    # 6 Weapons
    for cid, wclass in weapons_data["weapon_classes"].items():
        draw_weapon_icon(cid, wclass["accent_color"]).save(ASSETS / "weapons" / f"{cid}.png")

    # Props
    for pkind in ("chest", "forge", "heal", "save", "shop", "night_talk"):
        draw_prop_sprite(pkind).save(ASSETS / "props" / f"{pkind}.png")

    # Audio SFX
    write_wav(ASSETS / "audio" / "swing.wav", 520, 180, 0.12, 0.25, "square")
    write_wav(ASSETS / "audio" / "hit.wav", 240, 80, 0.14, 0.35, "noise")
    write_wav(ASSETS / "audio" / "parry.wav", 980, 1480, 0.18, 0.35, "sine")
    write_wav(ASSETS / "audio" / "break.wav", 680, 110, 0.32, 0.42, "noise")
    write_wav(ASSETS / "audio" / "forge.wav", 860, 620, 0.24, 0.32, "sine")
    write_wav(ASSETS / "audio" / "magic.wav", 440, 920, 0.28, 0.30, "sine")
    write_wav(ASSETS / "audio" / "chest.wav", 523, 1046, 0.22, 0.28, "sine")
    write_wav(ASSETS / "audio" / "ui_click.wav", 740, 880, 0.06, 0.20, "sine")

    # Visual QA Hitbox Audit
    generate_hitbox_audit(weapons_data)
    print("Generated all maps, sprites, icons, audio SFX, and hitbox audit successfully.")
    return 0


if __name__ == "__main__":
    raise SystemExit("Historical prototype tool disabled; it must not regenerate active game assets.")
