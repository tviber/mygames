#!/usr/bin/env python3
"""Read-only SC2/SC3 ore-rank compatibility audit; never writes a patch or ROM."""

from __future__ import annotations

import hashlib
import json
import struct
from pathlib import Path

from extract_gba_rom import load_rom_bytes
from extract_sc2_database import ROOT
from extract_sc3_database import decode_sc3_str


def audit(sc2: bytes, sc3: bytes, font: dict) -> dict:
    names = {record["sc3_id"]: record for record in font["names"]["items"]}
    weapons = []
    for index in range(200):
        offset2, offset3 = 0x499D98 + index * 0x50, 0xBC1E9C + index * 0x58
        raw2, raw3 = sc2[offset2:offset2 + 0x50], sc3[offset3:offset3 + 0x58]
        rank, ore_id = index % 40, 50 + index % 40
        assert raw2[0x12] == index // 40 and raw3[0x12] == index // 40 + 2
        assert raw2[0x14] == rank and raw2[0x24] == ore_id
        assert raw3[0x14] == index and raw3[0x16] == rank + 1 and raw3[0x17] == ore_id
        weapons.append({"weapon_id": index, "class_index": index // 40, "material_rank_zero_based": rank,
                        "sc2_weapon_record": offset2, "sc2_rank_field_14": raw2[0x14],
                        "sc2_recipe_ore_field_24": raw2[0x24], "sc3_weapon_record": offset3,
                        "sc3_rank_field_16": raw3[0x16], "sc3_recipe_ore_field_17": raw3[0x17]})
    ores = []
    for index in range(40):
        item_id = 50 + index
        offset2, offset3 = 0x495F18 + item_id * 0x50, 0xBBCA9C + item_id * 0x54
        raw2, raw3 = sc2[offset2:offset2 + 0x50], sc3[offset3:offset3 + 0x54]
        assert raw2[0x12] == raw3[0x12] == 4
        assert raw2[0x14:0x18] == raw3[0x14:0x18] == bytes(4)
        buy2, sell2 = struct.unpack_from("<II", raw2, 0x18)
        buy3, sell3 = struct.unpack_from("<II", raw3, 0x18)
        assert buy2 == buy3 == 0
        name = names[item_id]
        assert not name["truncated"]
        ores.append({"sc2_id": item_id, "sc3_id": item_id, "material_rank_zero_based": index,
                     "sc3_name_diagnostic": decode_sc3_str(raw3[:16]), "encoded_sc2_name_hex": name["encoded_hex"],
                     "sc2_record_offset": offset2, "sc3_record_offset": offset3,
                     "sc2_name_raw_hex": raw2[:18].hex(), "sc3_name_raw_hex": raw3[:16].hex(),
                     "sc2_raw_hex": raw2.hex(), "sc3_raw_hex": raw3.hex(),
                     "category": 4, "sc2_flags_14_to_17_hex": raw2[0x14:0x18].hex(),
                     "sc3_flags_14_to_17_hex": raw3[0x14:0x18].hex(),
                     "sc2_buy_price": buy2, "sc3_buy_price": buy3,
                     "sc2_sell_price": sell2, "sc3_sell_price": sell3,
                     "sc2_material_fields_20_to_29_hex": raw2[0x20:0x2A].hex(),
                     "sc3_material_fields_20_to_2B_hex": raw3[0x20:0x2C].hex(),
                     "approved_fields": {"name_glyphs": [0, 18], "sell_price": [0x1C, 4]},
                     "preserve": ["SC2 item ID and category", "icon", "flags/handler bytes", "buy price=0",
                                  "SC2 ore effects and attributes at +0x20..+0x29", "description",
                                  "event grants and inventory quantity", "recipe unlocking and acquisition timing"]})
    for item_id in range(90, 100):
        raw2 = sc2[0x495F18 + item_id * 80:0x495F18 + (item_id + 1) * 80]
        assert raw2[:18] == bytes(18) and raw2[0x12] == 4
    def code_evidence(rom: bytes, start: int, end: int, meaning: str) -> dict:
        return {"rom_offset": f"0x{start:08X}", "length": end - start,
                "raw_hex": rom[start:end].hex(), "meaning": meaning}
    return {
        "source_sc2_sha256": hashlib.sha256(sc2).hexdigest(),
        "source_sc3_sha256": hashlib.sha256(sc3).hexdigest(),
        "verdict": "Approve only SC3 exact names and source sell prices for SC2 item50..89 mapped to identical SC3 IDs; preserve ore effects and recipe/plot behavior.",
        "summary": {"ore_records": 40, "weapon_rank_links_checked": 200, "category_in_both_games": 4,
                    "sc2_named_ore_range": [50, 89], "sc2_empty_material_placeholder_range": [90, 99],
                    "story_item_range_preserved": [150, 199], "all_buy_prices_zero_in_both_games": True,
                    "new_shop_buy_prices_or_stock": False, "four_ore_categories_found": False,
                    "ore_category_note": "There is one item category4, 40 recipe ranks; no evidence for four distinct ore classes."},
        "evidence": {
            "sc2_recipe_material_accessor": code_evidence(sc2, 0x5404C, 0x54064, "weapon stride80; add0x24 then LDRB; literal IWRAM0x030066F8 points to weapon table"),
            "sc2_forge_recipe_comparison": code_evidence(sc2, 0x57850, 0x57882, "For sword IDs0..39, call recipe getter0x5404C then compare its itemID to selected material; other classes repeat over their40IDs."),
            "sc2_ore_selection_menu": code_evidence(sc2, 0x56DA2, 0x56E38, "Starts itemID50, checks inventory0x725EC, fetches item name0x53D64; loops through99; stores selected itemID."),
            "sc2_item_category_accessor": code_evidence(sc2, 0x53D94, 0x53DAC, "item stride80 reads category+0x12"),
            "sc2_item_sell_price_accessor": code_evidence(sc2, 0x53E0C, 0x53E24, "item stride80 reads u32+0x1C; shop paths0x6B808/0x6B86C call this accessor"),
            "sc2_item_buy_price_accessor": code_evidence(sc2, 0x53DF4, 0x53E0C, "item stride80 reads u32+0x18; all40ores have0, so do not invent buying prices"),
        },
        "ores": ores, "weapon_rank_links": weapons,
        "safety_boundaries": [
            "SC2 recipe material is weapon+0x24, not merely the correlated rank byte+0x14; all200 regular weapons match SC3+0x17 by rank.",
            "Do not copy SC3 item material stats into SC2: SC3 uses signed bytes+0x24..+0x27 while SC2 uses different signed16 material fields.",
            "Do not change item50..89 IDs, category, flags, stock, event operands, drop tables or recipe-unlock flags.",
            "Ordinary ore IDs can participate in story/tutorial forging. This audit does not claim there are no such story references; retaining IDs/handlers/events preserves them.",
            "Changing a material display name does not rewrite hardcoded ore names embedded in narrative text. Those remain the original dialogue.",
            "Higher SC3 sell prices alter gold economy; that is the explicit data fusion, not an invented price curve.",
        ],
        "reproduction_command": "python3 games/swordcraft-2-plus/scripts/extract_sc3_ores.py",
    }


def main() -> None:
    sc2, _ = load_rom_bytes(next((ROOT / "original").glob("*铸剑物语+2*.zip")))
    sc3, _ = load_rom_bytes(next((ROOT / "original").glob("*起源*.zip")))
    font = json.loads((ROOT / "analysis/sc2_font_extension.json").read_text())
    output = audit(sc2, sc3, font)
    (ROOT / "analysis/sc3_ores_compatibility.json").write_text(json.dumps(output, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print("SC3_ORE_AUDIT_PASS 40 ore records; 200 recipe links; names and sell prices only; category/flags/effects/events preserved")


if __name__ == "__main__":
    main()
