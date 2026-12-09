#!/usr/bin/env python3
"""Read genuine SC3 arts and audit compatible SC2 skill-cost transplants.

This only emits evidence JSON. It never copies effect IDs, recipes, masks or
learning flags between the different engine versions.
"""

from __future__ import annotations

import hashlib
import json
import struct

from extract_sc2_database import ROOT, load_rom, ART_TABLE_OFFSET as SC2_BASE
from extract_sc3_database import load_sc3_rom, decode_sc3_str

SC3_BASE = 0xBC81DC
SC3_STRIDE = 0x44
SC3_COUNT = 57

# Only exact repeated-hit semantics are safe to map without inventing a move.
# The three projectile/throw/spinning lookalikes below are deliberately not mapped.
APPROVED = [
    (0, 15, "二连击", "连续2次攻击", 6, 5),
    (1, 16, "三连击", "连续3次攻击", 9, 10),
    (2, 17, "四连击", "连续4次攻击", 12, 15),
    (3, 18, "五连击", "连续5次攻击", 15, 20),
    (4, 19, "三连移动击", "绕到对手前后连续3次攻击", 10, 10),
    (5, 20, "五连移动击", "绕到对手前后连续5次攻击", 20, 20),
    (17, 25, "百裂拳", "向正前方进行多次拳击", 20, 20),
    (23, 30, "武器破坏", "攻击降低敌方武器耐久", 5, 5),
]


def main() -> int:
    sc2, sc3 = load_rom(), load_sc3_rom()
    if struct.unpack_from("<I", sc3, 0x63800)[0] != 0x08000000 + SC3_BASE:
        raise ValueError("Unrecognized SC3 arts table pointer")
    arts = []
    for index in range(SC3_COUNT):
        address = SC3_BASE + index * SC3_STRIDE
        raw = sc3[address:address + SC3_STRIDE]
        arts.append({
            "id": index, "rom_offset": f"0x{address:08X}", "raw_hex": raw.hex(),
            "name": decode_sc3_str(raw[:18]), "name_raw_hex": raw[:18].hex(),
            "description": decode_sc3_str(raw[28:]), "description_raw_hex": raw[28:].hex(),
            "type_byte_12": raw[18], "weapon_mask_13": raw[19],
            "cost_dur_u16": struct.unpack_from("<H", raw, 20)[0],
            "combination_bytes_16_to_1B_hex": raw[22:28].hex(),
        })

    # Stable human labels are normalized transcriptions of same counted moves,
    # not a replacement font decoder and not invented ability names.
    mapping = []
    for sc2_id, sc3_id, name, semantics, old_cost, new_cost in APPROVED:
        target = SC2_BASE + sc2_id * 0x40
        raw2 = sc2[target:target + 0x40]
        source = arts[sc3_id]
        if raw2[0x17] != old_cost or source["cost_dur_u16"] != new_cost:
            raise ValueError(f"Unexpected cost at SC2 {sc2_id} / SC3 {sc3_id}")
        mapping.append({
            "sc2_art_id": sc2_id, "sc3_art_id": sc3_id,
            "name": name, "semantic_match": semantics,
            "sc2_record_offset": f"0x{target:08X}", "sc3_record_offset": source["rom_offset"],
            "sc2_raw_hex": raw2.hex(), "sc3_raw_hex": source["raw_hex"],
            "sc2_name_raw_hex": raw2[:18].hex(), "sc3_name_raw_hex": source["name_raw_hex"],
            "sc2_name_cp932_diagnostic": raw2[:18].split(b"\0", 1)[0].decode("cp932", errors="replace"),
            "sc3_source_description": source["description"],
            "old_cost_dur": old_cost, "new_cost_dur": new_cost,
            "source_cost_offset": f"0x{SC3_BASE+sc3_id*SC3_STRIDE+0x14:08X}",
            "target_cost_offset": f"0x{target+0x17:08X}",
            "source_format": "u16le", "target_format": "u8",
            "allowed_patch_byte_count": 1,
            "changes_value": old_cost != new_cost,
            "preserve": ["SC2 effect implementation", "SC2 weapon mask", "SC2 recipe/combination bytes", "SC2 learning flags and event grants"],
        })

    output = {
        "source_sc2_sha256": hashlib.sha256(sc2).hexdigest(),
        "source_sc3_sha256": hashlib.sha256(sc3).hexdigest(),
        "layouts": {"sc3_arts": {"base": f"0x{SC3_BASE:08X}", "stride": SC3_STRIDE, "count": SC3_COUNT,
                                   "fields": {"name": [0, 18], "type": [18, "u8"], "weapon_mask": [19, "u8"], "dur_cost": [20, "u16le"], "combinations": [22, 6], "description": [28, 40]}}},
        "evidence": {
            "sc3_table_initializer": "ROM0x00063800=0x08BC81DC installs SC3 art base at IWRAM0x03006AEC",
            "sc3_cost_accessor": {"function": "ROM0x00063D5C", "instruction": "record stride68; LDRH +0x14", "raw_hex": sc3[0x63D5C:0x63D74].hex()},
            "sc3_cost_battle_use": {"callsite": "ROM0x00037F78", "raw_hex": sc3[0x37F68:0x37FAC].hex()},
            "sc2_cost_accessor": {"function": "ROM0x000541D8", "instruction": "record stride64; LDRB +0x17", "raw_hex": sc2[0x541D8:0x541EC].hex()},
            "sc2_cost_function": {"function": "ROM0x00039498", "cost_accessor_callsite": "ROM0x000394AC", "raw_hex": sc2[0x39498:0x394FE].hex()},
            "sc2_battle_cost_check": {"callsite": "ROM0x000350CE", "instruction_context": "Calls cost function; multiplies by100 fixed-point; compares current weapon DUR", "raw_hex": sc2[0x350BE:0x35100].hex()},
            "sc2_battle_cost_deduction": {"callsite": "ROM0x0003BB82", "instruction_context": "Calls cost function; multiplies by100; calls weapon DUR adjustment routine", "raw_hex": sc2[0x3BB72:0x3BBA4].hex()},
            "sc2_menu_cost_display_callsites": ["ROM0x0007EF60", "ROM0x0008532C", "ROM0x000880AC", "ROM0x00088590"],
        },
        "approved_cost_mappings": mapping,
        "observed_but_not_approved": [
            {"sc2_id": 6, "sc3_id": 21, "reason": "真空/剑风方向相似，但SC2 weapon mask0x15、SC3 mask0x01，效果与可用武器差异未实测，不能宣布同构。"},
            {"sc2_id": 7, "sc3_id": 22, "reason": "冲击波描述近似，但SC2 mask0x0A、SC3 mask0x02，未验证动作范围/碰撞，不迁消耗。"},
            {"sc2_id": 8, "sc3_id": 24, "reason": "二代投掷是投武器，三代文案是投掷对手，语义不同。"},
            {"sc2_id": 18, "sc3_id": 26, "reason": "二代高速回转向前钻击，三代大旋风描述是龙卷风；不能只看旋转两字映射。"},
            {"sc2_id": 9, "sc3_id": 34, "reason": "浮空和怒气爆发相似但范围/动作未验证，保持原数据。"},
        ],
        "limits": "This is skill DUR-cost fusion for verified semantic counterparts. It does not port SC3 action bytecode, new bow actions, spell effects, unlock timing or every SC3 art.",
        "text_note": "SC3 names use existing project custom font map; suspect custom glyphs in other records remain diagnostic. Approved names are unambiguous counted moves/known shared actions.",
        "sc3_arts": arts,
    }
    path = ROOT / "analysis" / "sc3_arts_compatibility.json"
    path.write_text(json.dumps(output, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"Extracted {SC3_COUNT} SC3 art slots; {len(mapping)} semantic cost mappings ({sum(m['changes_value'] for m in mapping)} changed costs): {path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
