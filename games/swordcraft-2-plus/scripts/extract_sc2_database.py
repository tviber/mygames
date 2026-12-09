#!/usr/bin/env python3
"""Read-only extraction of the local BSKJ ROM's actual fixed-width tables.

This never writes godot/data or patches the ROM.  Chinese fan-translation
glyphs occupy reassigned Shift-JIS code points: ``text_cp932_diagnostic`` is
deliberately labelled diagnostic and raw bytes are retained as authority.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import struct
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ITEM_TABLE_OFFSET = 0x495F18
ITEM_STRIDE = 0x50
ITEM_COUNT = 200
WEAPON_TABLE_OFFSET = 0x499D98
WEAPON_STRIDE = 0x50
WEAPON_COUNT = 200
WEAPON_SPECIAL_COUNT = 12
MAGIC_TABLE_OFFSET = 0x49DFD8
MAGIC_STRIDE = 0x3C
MAGIC_COUNT = 40
ART_TABLE_OFFSET = 0x49E938
ART_STRIDE = 0x40
ART_COUNT = 30  # 26 named arts, then four blank records.
AFFIX_TABLE_OFFSET = 0x49F0B8
AFFIX_STRIDE = 0x40
AFFIX_COUNT = 23


def load_rom(path: Path | None = None) -> bytes:
    path = path or next((ROOT / "original").glob("*铸剑物语+2*.zip"))
    if path.suffix.lower() == ".zip":
        with zipfile.ZipFile(path) as archive:
            names = [name for name in archive.namelist() if name.lower().endswith(".gba")]
            if len(names) != 1:
                raise ValueError("Expected exactly one .gba in ROM archive")
            return archive.read(names[0])
    return path.read_bytes()


def text_field(raw: bytes) -> dict:
    text = raw.split(b"\x00", 1)[0]
    return {"raw_hex": raw.hex(), "text_cp932_diagnostic": text.decode("cp932", errors="replace")}


def common_record(rom: bytes, address: int, stride: int, index: int) -> tuple[bytes, dict]:
    raw = rom[address : address + stride]
    if len(raw) != stride:
        raise ValueError(f"Truncated record at {address:#x}")
    return raw, {
        "id": index,
        "rom_offset": f"0x{address:08X}",
        "raw_hex": raw.hex(),
        "name": text_field(raw[:0x12]),
    }


def extract_database(rom: bytes) -> dict:
    if rom[0xAC:0xB0] != b"BSKJ":
        raise ValueError("Expected the BSKJ Swordcraft Story 2 ROM")
    # The game's own initialization routine installs these exact table addresses.
    for pointer_at, expected in ((0x53D40, ITEM_TABLE_OFFSET), (0x53D48, WEAPON_TABLE_OFFSET),
                                 (0x53D50, AFFIX_TABLE_OFFSET), (0x53D58, ART_TABLE_OFFSET),
                                 (0x53D60, MAGIC_TABLE_OFFSET)):
        actual = struct.unpack_from("<I", rom, pointer_at)[0]
        if actual != 0x08000000 + expected:
            raise ValueError(f"Unexpected table pointer at {pointer_at:#x}: {actual:#x}")

    weapons = []
    for index in range(WEAPON_COUNT + WEAPON_SPECIAL_COUNT):
        address = WEAPON_TABLE_OFFSET + index * WEAPON_STRIDE
        raw, record = common_record(rom, address, WEAPON_STRIDE, index)
        atk, defense, agl = struct.unpack_from("<HHh", raw, 0x1A)
        dur = raw[0x20]
        record.update({
            "weapon_type": raw[0x12],
            "record_id": raw[0x13],
            "material_index": raw[0x14],
            "dur": dur, "atk": atk, "def": defense, "agl": agl,
            "unresolved_fields": {f"0x{at:02X}": raw[at] for at in [0x15, 0x16, 0x17, 0x18, 0x19, *range(0x21, 0x28)]},
            "description": text_field(raw[0x28:]),
            "is_regular_weapon": index < WEAPON_COUNT,
            "special_record_note": "Do not overwrite molds or scripted transformed weapons" if index >= WEAPON_COUNT else None,
        })
        weapons.append(record)

    items = []
    for index in range(ITEM_COUNT):
        address = ITEM_TABLE_OFFSET + index * ITEM_STRIDE
        raw, record = common_record(rom, address, ITEM_STRIDE, index)
        hp, dur, atk, defense, agl = struct.unpack_from("<5h", raw, 0x20)
        buy, sell = struct.unpack_from("<II", raw, 0x18)
        record.update({
            "category": raw[0x12], "icon_id": raw[0x13],
            "flags_14_hex": raw[0x14:0x18].hex(),
            "buy_price": buy, "sell_price": sell,
            "hp_recovery_or_material_field_20": hp,
            "dur_recovery_or_material_field_22": dur,
            "atk_or_material_field_24": atk,
            "def_or_material_field_26": defense,
            "agl_or_material_field_28": agl,
            "description": text_field(raw[0x2A:]),
            "is_story_item": index >= 150,
            "is_named": any(raw[:0x12]),
        })
        if raw[0x12] == 3:
            record["accessory_stats"] = {"atk": atk, "def": defense, "agl": agl}
        if index in [0, 1, 2, 3, 4, 5, 18, 19, 20, 23, 24, 31, 32, 34, 35, 36, 37, 38, 39, 40, 41]:
            record["hp_recovery"] = hp
        if index in [6, 7, 8, 21, 22]:
            record["dur_recovery"] = dur
        items.append(record)

    magic = []
    for index in range(MAGIC_COUNT):
        raw, record = common_record(rom, MAGIC_TABLE_OFFSET + index * MAGIC_STRIDE, MAGIC_STRIDE, index)
        record.update({"effect_id": raw[0x12], "unresolved_flags_hex": raw[0x13:0x16].hex(),
                       "description": text_field(raw[0x16:])})
        magic.append(record)

    def extract_arts(address: int, count: int) -> list[dict]:
        records = []
        for index in range(count):
            raw, record = common_record(rom, address + index * ART_STRIDE, ART_STRIDE, index)
            record.update({
                "is_named": any(raw[:0x12]),
                "unresolved_fields_12_to_19_hex": raw[0x12:0x1A].hex(),
                "field_12_u8": raw[0x12], "field_13_u8": raw[0x13],
                "field_14_16_u8": list(raw[0x14:0x17]),
                "field_17_u8": raw[0x17], "field_18_u16": struct.unpack_from("<H", raw, 0x18)[0],
                "description": text_field(raw[0x1A:]),
            })
            records.append(record)
        return records

    return {
        "rom": {"game_code": "BSKJ", "size": len(rom), "sha256": hashlib.sha256(rom).hexdigest()},
        "text_decoding": "Raw text bytes are authoritative. cp932 diagnostic strings are NOT correct Chinese decoding for this patched ROM.",
        "evidence": {
            "table_pointer_initializer": "ROM 0x00053D1C..0x00053D62 installs item,weapon,affix,art,magic table bases at IWRAM 0x030066F4/66F8/66FC/66F0/6700",
            "item_signed_accessors": "ROM 0x00053E24..0x00053EAA accesses signed16 offsets +0x20/+0x22/+0x24/+0x26/+0x28 via LDRSH",
            "weapon_stat_accessors": "DUR:08054030 reads record+20 u8, constructor0806FA60 stores at instance+2/+3/+4 (15 native CPU cases in sc2_durability_runtime_verification.json). ATK/DEF/AGL at+1A/+1C/+1E. Getter08053FCC reads+18 u16, semantics unresolved;053FC8 is a literal pool, not a getter.",
            "preservation": "IDs, type bytes, story items, special weapons, effect opcodes and event resources must be preserved unless independently verified.",
        },
        "layouts": {
            "items": {"base": f"0x{ITEM_TABLE_OFFSET:08X}", "stride": ITEM_STRIDE, "count": ITEM_COUNT,
                      "ranges": {"common": [0, 49], "materials": [50, 99], "accessories": [100, 149], "story": [150, 199]},
                      "fields": {"name": [0, 18], "category": [18, 1], "icon_id": [19, 1], "buy_price": [24, "u32le"],
                                 "sell_price": [28, "u32le"], "hp_recovery": [32, "s16le"], "dur_recovery": [34, "s16le"],
                                 "atk": [36, "s16le"], "def": [38, "s16le"], "agl": [40, "s16le"], "description": [42, 38]}},
            "weapons": {"base": f"0x{WEAPON_TABLE_OFFSET:08X}", "stride": WEAPON_STRIDE,
                        "regular_count": WEAPON_COUNT, "special_count": WEAPON_SPECIAL_COUNT,
                        "fields": {"name": [0, 18], "type": [18, "u8"], "record_id": [19, "u8"], "material_index": [20, "u8"],
                                   "dur": [32, "u8"], "atk": [26, "u16le"], "def": [28, "u16le"], "agl": [30, "s16le"], "description": [40, 40]}},
            "magic": {"base": f"0x{MAGIC_TABLE_OFFSET:08X}", "stride": MAGIC_STRIDE, "count": MAGIC_COUNT,
                      "warning": "Names/effect references only; no verified MP cost or power field in these records."},
            "arts": {"base": f"0x{ART_TABLE_OFFSET:08X}", "stride": ART_STRIDE, "count": ART_COUNT,
                     "warning": "Fields beyond name/description have not been verified by runtime trace; never equate similarly numbered skills between games."},
            "affixes": {"base": f"0x{AFFIX_TABLE_OFFSET:08X}", "stride": AFFIX_STRIDE, "count": AFFIX_COUNT},
        },
        "weapons": weapons,
        "items": items,
        "magic": magic,
        "arts": extract_arts(ART_TABLE_OFFSET, ART_COUNT),
        "affixes": extract_arts(AFFIX_TABLE_OFFSET, AFFIX_COUNT),
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("rom", nargs="?", type=Path)
    parser.add_argument("--out", type=Path, default=ROOT / "analysis" / "sc2_database.json")
    args = parser.parse_args()
    data = extract_database(load_rom(args.rom))
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"Extracted {WEAPON_COUNT} regular weapons, {ITEM_COUNT} items, {MAGIC_COUNT} magic references, {ART_COUNT} art records and {AFFIX_COUNT} affixes to {args.out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
