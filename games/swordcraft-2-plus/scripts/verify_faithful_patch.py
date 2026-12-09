#!/usr/bin/env python3
"""Independent byte-domain audit for the local SC2 + SC3 patch manifests.

This tool deliberately does not import build_sc3_patch.py or
build_sc2_font_extension.py. It verifies their output artifacts against ROM
bytes, independently defined offsets, allowed data fields, event scripts and
the nested original resource inventory. It never writes a ROM or SRAM.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import struct
import zipfile
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SC2_SHA = "eddcaaf0709ffe0228bbf9b74547fca83dac39bea8b68799ff3335912ca6746b"
SC3_SHA = "faacf52d72af812774b7db0ef21b108b1a57b4f09ae74a0d0c8c1000ceb614b0"
SC2_WEAPON = 0x499D98
SC2_ITEM = 0x495F18
SC2_ART = 0x49E938
SC2_WEAPON_STRIDE = SC2_ITEM_STRIDE = 0x50
SC2_ART_STRIDE = 0x40
SC3_WEAPON = 0xBC1E9C
SC3_ITEM = 0xBBCA9C
SC3_ART = 0xBC81DC
SC3_WEAPON_STRIDE = 0x58
SC3_ITEM_STRIDE = 0x54
SC3_ART_STRIDE = 0x44
FONT_ARCHIVE = 0x8EECC0
FONT_ENTRY = FONT_ARCHIVE + 0x18
FONT_LOW_LITERAL = 0x4778
FONT_HIGH_LITERAL = 0x47B0
SCRIPT_ARCHIVE = 0xA75550
SCRIPT_SLOTS = 2551

# Explicit source/target schema for the approved data transfer. This verifier
# does not infer the patcher's intended target domains from patch entries.
CONSUMABLE_SOURCE_IDS = {
    0: 0, 1: 1, 2: 2, 3: 3, 4: 4, 5: 6, 6: 7, 7: 8, 8: 9,
    18: 14, 19: 15, 20: 16, 21: 19, 22: 20, 23: 21, 24: 22,
    31: 26, 32: 27, 41: 18,
}
ART_COSTS = {0: (15, 5), 1: (16, 10), 2: (17, 15), 3: (18, 20),
             4: (19, 10), 5: (20, 20), 17: (25, 20), 23: (30, 5)}
RESOURCE_SKILLS_SHA256 = "19e8a0498ebeaa09d8b87020b8768ca946508ea3971fbab002389c11bf54d895"
RESOURCE_SKILLS_BLOB_SHA256 = "20b95e3ac5d97a005698ce155793117c6024f59efd519e433e0ebe16127a50b0"
RESOURCE_SKILLS_LIVE_SHA256 = "8ed26894538a710bac4863aae13e8bd9fad0033d14eeeefc8bccce4499a105de"
RESOURCE_SKILLS_LIVE = ROOT / "analysis/sc3_resource_skills_live.json"
EXCLUSIVE_SKILLS_SHA256 = "7f552f977654e25a2f9d8c2f617a523dad1c6643f0853f0a2e70f2c9b2c63e31"
EXCLUSIVE_SKILLS_BLOB_SHA256 = "c6eda3da30742b2aca621f65cf473a6166a5079d8c1729997de08632aa944b14"
EXCLUSIVE_SKILLS_ISOLATED_SHA256 = "b3ac1105e4dddcf3facfd0bea9e40c75feb596fa56d26bca07f888c85b369333"
EXCLUSIVE_SKILLS_LIVE_SHA256 = "e1dcea6f512bf57cb78a72db230b80b4a167baf6577180026a12e41126040434"
EXCLUSIVE_SKILLS_ISOLATED = ROOT / "analysis/sc3_exclusive_skills_isolated.json"
EXCLUSIVE_SKILLS_LIVE = ROOT / "analysis/sc3_exclusive_skills_live.json"
RESOURCE_SKILL_SLOTS = {42: SC2_ART + 28 * SC2_ART_STRIDE, 43: SC2_ART + 29 * SC2_ART_STRIDE}
EXCLUSIVE_SKILL_SLOTS = {37: SC2_ART + 26 * SC2_ART_STRIDE, 38: SC2_ART + 27 * SC2_ART_STRIDE}
RESOURCE_SKILL_WRITES = {
    "init_dispatch_bound": (0x42742, bytes.fromhex("182b"), bytes.fromhex("1d2b")),
    "update_dispatch_bound": (0x42924, bytes.fromhex("182a"), bytes.fromhex("1d2a")),
    "init_dispatch_table": (0x42754, bytes.fromhex("58270408"), None),
    "update_dispatch_table": (0x42934, bytes.fromhex("38290408"), None),
    "special_eligibility": (0x3C784, bytes.fromhex("f0b5051c8b21490068180078"), None),
    "blank_slot29_hp_conversion": (RESOURCE_SKILL_SLOTS[43], bytes.fromhex(
        "000000000000000000000000000000000000001fffffff0004000000000000000000000000000000000000000000000000000000000000000000000000000000"), None),
    "blank_slot28_dur_transfer": (RESOURCE_SKILL_SLOTS[42], bytes.fromhex(
        "000000000000000000000000000000000000001fffffff0004000000000000000000000000000000000000000000000000000000000000000000000000000000"), None),
}
EXCLUSIVE_SKILL_WRITES = {
    "init_dispatch_table": (0x42754, bytes.fromhex("58270408"), None),
    "update_dispatch_table": (0x42934, bytes.fromhex("38290408"), None),
    "normal_damage_stage": (0x37C84, bytes.fromhex("5446a179012008408a460028"), None),
    "special_eligibility": (0x3C784, bytes.fromhex("f0b5051c8b21490068180078"), None),
    "blank_slot26_sc3_37": (EXCLUSIVE_SKILL_SLOTS[37], bytes.fromhex(
        "000000000000000000000000000000000000001fffffff0004000000000000000000000000000000000000000000000000000000000000000000000000000000"), None),
    "blank_slot27_sc3_38": (EXCLUSIVE_SKILL_SLOTS[38], bytes.fromhex(
        "000000000000000000000000000000000000001fffffff0004000000000000000000000000000000000000000000000000000000000000000000000000000000"), None),
}


def check(ok: bool, message: str) -> None:
    if not ok:
        raise AssertionError(message)


def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sc3_glyph_to_sc2_bytes(raw: bytes) -> bytes:
    """Mirror the GBA Thumb bitplane reader's lossless 12x12 glyph conversion."""
    rows, cursor, inner, outer = [], 0, 0, 0
    for _ in range(8):
        rows.append(raw[cursor] | raw[cursor + 2] << 8)
        cursor += 8
        rows.append(raw[cursor] | raw[cursor + 2] << 8)
        cursor -= 7
        inner += 1
        if inner == 2:
            cursor += 2
            inner = 0
            outer += 1
            if outer == 2:
                cursor += 8
                outer = 0
    normalized = [bytes((value & 255, value >> 8)) for value in rows]
    check(not any(normalized[y] != b"\0\0" for y in range(12, 16)), "glyph bitmap exceeds 12 rows")
    check(not any(row[1] & 15 for row in normalized[:12]), "glyph bitmap exceeds 12 columns")
    return b"".join(normalized[:12])


def read_local_rom(path: Path | None, code: bytes, expected_sha: str) -> bytes:
    candidates: list[bytes] = []
    paths = [path] if path else sorted((ROOT / "original").iterdir())
    for candidate in paths:
        if candidate is None:
            continue
        if candidate.suffix.lower() == ".zip":
            with zipfile.ZipFile(candidate) as archive:
                candidates.extend(archive.read(n) for n in archive.namelist() if n.lower().endswith(".gba"))
        elif candidate.suffix.lower() == ".gba":
            candidates.append(candidate.read_bytes())
    for rom in candidates:
        if len(rom) > 0xB0 and rom[0xAC:0xB0] == code:
            check(sha(rom) == expected_sha, f"{code.decode()} ROM hash mismatch")
            return rom
    raise FileNotFoundError(f"No local {code.decode()} ROM matched the expected cartridge code")


def allowed_target(change: dict, base: bytes, sc3: bytes, font: dict | None, name_index: dict) -> tuple[int, bytes]:
    """Validate one manifest write against independently enumerated field domains."""
    offset = int(change["offset"])
    after = bytes.fromhex(change["after"])
    kind, field, entry = change.get("kind"), change.get("field"), int(change.get("entry", -1))
    source_offset = int(change.get("source_offset", -1))

    if field == "name_glyphs":
        check(font is not None, "translated names require an independently verified font manifest")
        mapping = name_index.get((kind, entry))
        check(mapping is not None, f"name missing from source/target mapping: {kind}/{entry}")
        check(offset == mapping["target_offset"] and source_offset == mapping["source_offset"]
              and len(after) == 18 and after == mapping["encoded"],
              f"name write differs from exact mapped source/target record {kind}/{entry}")
        return offset, after

    if kind == "weapon":
        check(0 <= entry < 200, f"weapon entry out of range: {entry}")
        target = SC2_WEAPON + entry * SC2_WEAPON_STRIDE
        source = SC3_WEAPON + entry * SC3_WEAPON_STRIDE
        fields = {"dur": (0x20, 1, source + 0x22, "<B"), "atk": (0x1A, 2, source + 0x1C, "<H"),
                  "def": (0x1C, 2, source + 0x1E, "<H"), "agl": (0x1E, 2, source + 0x20, "<h")}
        check(field in fields, f"unknown weapon field {field}")
        rel, size, source_expected, fmt = fields[field]
        check(source_offset == source_expected, f"weapon source pointer differs for entry {entry}:{field}")
        check(offset == target + rel and len(after) == size, f"weapon write outside approved field {entry}:{field}")
        source_fmt = "<H" if field == "dur" else fmt
        check(struct.unpack(fmt, after)[0] == struct.unpack_from(source_fmt, sc3, source_expected)[0], f"weapon source value differs {entry}:{field}")
        check(base[target + 0x12] == entry // 40 and sc3[source + 0x12] == entry // 40 + 2, f"weapon class mismatch {entry}")
        return offset, after

    if kind == "consumable":
        check(entry in CONSUMABLE_SOURCE_IDS, f"unapproved consumable target {entry}")
        source_id = CONSUMABLE_SOURCE_IDS[entry]
        target, source = SC2_ITEM + entry * SC2_ITEM_STRIDE, SC3_ITEM + source_id * SC3_ITEM_STRIDE
        fields = {"buy_price": (0x18, 4, "<I"), "sell_price": (0x1C, 4, "<I"),
                  "heal_hp": (0x20, 2, "<h"), "restore_dur": (0x22, 2, "<h")}
        check(field in fields, f"unknown consumable field {field}")
        rel, size, fmt = fields[field]
        check(offset == target + rel and len(after) == size, f"consumable write outside approved field {entry}:{field}")
        check(source_offset == source + rel, f"consumable source pointer differs {entry}:{field}")
        check(base[target + 0x12] in (0, 1) and sc3[source + 0x12] in (0, 1, 2), f"consumable category mismatch {entry}")
        check(base[target + 0x14] in (2, 3) and sc3[source + 0x14] in (2, 3), f"consumable handler mismatch {entry}")
        check(after == sc3[source + rel:source + rel + size], f"consumable value differs from source {entry}:{field}")
        return offset, after

    if kind == "ore":
        check(50 <= entry < 90, f"unapproved ore target {entry}")
        target, source = SC2_ITEM + entry * SC2_ITEM_STRIDE, SC3_ITEM + entry * SC3_ITEM_STRIDE
        check(field == "sell_price", f"unapproved ore field {field}; only name/sell price may change")
        check(offset == target + 0x1C and source_offset == source + 0x1C and len(after) == 4,
              f"ore write outside exact sale-price field {entry}")
        check(base[target + 0x12] == sc3[source + 0x12] == 4, f"ore category mismatch {entry}")
        check(base[target + 0x14:target + 0x18] == sc3[source + 0x14:source + 0x18] == bytes(4),
              f"ore handler/flags differ {entry}")
        check(after == sc3[source + 0x1C:source + 0x20], f"ore sale price differs from source {entry}")
        return offset, after

    if kind == "accessory":
        check(100 <= entry < 145, f"unapproved accessory target {entry}")
        source_id = entry + 50
        target, source = SC2_ITEM + entry * SC2_ITEM_STRIDE, SC3_ITEM + source_id * SC3_ITEM_STRIDE
        if field == "sell_price":
            rel, size, source_rel = 0x1C, 4, 0x1C
        else:
            stats = {"atk": (0x24, 0x24), "def": (0x26, 0x25), "agl": (0x28, 0x26)}
            check(field in stats, f"unknown accessory field {field}")
            rel, source_rel = stats[field]
            size = 2
        check(base[target + 0x12] == 3 and sc3[source + 0x12] == 3, f"accessory type mismatch {entry}")
        check(offset == target + rel and len(after) == size, f"accessory write outside approved field {entry}:{field}")
        check(source_offset == source + source_rel, f"accessory source pointer differs {entry}:{field}")
        if field == "sell_price":
            expected = sc3[source + source_rel:source + source_rel + size]
        else:
            expected = struct.pack("<h", struct.unpack_from("<b", sc3, source + source_rel)[0])
        check(after == expected, f"accessory value differs from source {entry}:{field}")
        return offset, after

    if kind == "skill_cost":
        check(entry in ART_COSTS, f"unapproved skill entry {entry}")
        source_id, source_cost = ART_COSTS[entry]
        target = SC2_ART + entry * SC2_ART_STRIDE + 0x17
        source = SC3_ART + source_id * SC3_ART_STRIDE + 0x14
        check(offset == target and source_offset == source and len(after) == 1, f"skill cost write outside approved field {entry}")
        check(after[0] == source_cost and struct.unpack_from("<H", sc3, source)[0] == source_cost,
              f"skill cost source mismatch {entry}")
        return offset, after

    if kind == "font_extension":
        check(font is not None, "font extension write requires --font-manifest")
        check(entry == -1, "font extension literal entry must be -1")
        fields = {"low_lookup_pointer": FONT_LOW_LITERAL, "high_lookup_pointer": FONT_HIGH_LITERAL,
                  "font_archive_offset_and_size": FONT_ENTRY}
        check(field in fields and offset == fields[field], f"unapproved font extension literal {field}@{offset:#x}")
        layout = font["layout"]
        if field == "low_lookup_pointer":
            expected = struct.pack("<I", 0x08000000 + layout["low_lookup_base"])
        elif field == "high_lookup_pointer":
            expected = struct.pack("<I", 0x08000000 + layout["high_lookup_base"])
        else:
            font_size = ((0x1C + layout["extended_glyph_count"] * 24 + 15) // 16) * 16
            expected = struct.pack("<II", (layout["font_header_base"] - FONT_ARCHIVE) // 16, font_size // 16)
        check(after == expected, f"font literal does not match append layout: {field}")
        return offset, after

    if kind == "exclusive_skill_hook":
        name = field
        if name in EXCLUSIVE_SKILL_WRITES:
            expected_offset, expected_before, expected_after = EXCLUSIVE_SKILL_WRITES[name]
            check(entry == -1, "SC3 37/38 hook entry must be -1")
            check(offset == expected_offset and bytes.fromhex(change["before"]) == expected_before,
                  f"SC3 37/38 hook moved/changed original bytes: {name}")
            check(len(after) == len(expected_before), f"SC3 37/38 hook has wrong write width: {name}")
            check(font is not None, "SC3 37/38 hook requires the reviewed font append")
            exclusive_base = 0x1126390
            expected = {
                "init_dispatch_table": struct.pack("<I", 0x08000000 + exclusive_base),
                "update_dispatch_table": struct.pack("<I", 0x08000000 + exclusive_base + 0x80),
            }
            if name in expected:
                check(after == expected[name], f"SC3 37/38 dispatch pointer differs: {name}")
            elif name == "normal_damage_stage":
                check(after == bytes.fromhex("08b4014b1847c046") + struct.pack("<I", 0x08000000 + exclusive_base + 0x400),
                      "SC3 37/38 normal damage veneer differs")
            elif name == "special_eligibility":
                check(after == bytes.fromhex("08b4014b1847c046") + struct.pack("<I", 0x08000000 + exclusive_base + 0x900),
                      "SC3 37/38 eligibility veneer differs")
            elif name in ("blank_slot26_sc3_37", "blank_slot27_sc3_38"):
                art_id, native_id = (37, 26) if name == "blank_slot26_sc3_37" else (38, 27)
                check(offset == SC2_ART + native_id * SC2_ART_STRIDE, f"SC3 art{art_id} slot offset differs")
                check(after[:18] == _translated_art_name(font, art_id), f"SC3 art{art_id} translated name differs")
                check(after[0x12] == 8 and after[0x17] == 15, f"SC3 art{art_id} kind/cost differs")
                check(all(after[index] == expected_before[index] for index in range(len(after))
                          if index not in set(range(18)) | {0x12, 0x17}),
                      f"SC3 art{art_id} slot changes bytes outside the approved record fields")
            else:
                check(expected_after is not None and after == expected_after,
                      f"SC3 37/38 hook opcode differs: {name}")
            return offset, after

        check(entry == -1 and name in RESOURCE_SKILL_WRITES, f"unapproved exclusive skill hook {name}")
        expected_offset, expected_before, expected_after = RESOURCE_SKILL_WRITES[name]
        check(offset == expected_offset and bytes.fromhex(change["before"]) == expected_before,
              f"exclusive skill hook moved/changed original bytes: {name}")
        check(len(after) == len(expected_before), f"exclusive skill hook has wrong write width: {name}")
        if expected_after is not None:
            check(after == expected_after, f"exclusive skill hook opcode differs: {name}")
        else:
            check(font is not None, "exclusive skill hook requires the reviewed font append")
            hook_base = int(font["append_base"]) + int(font["append_bytes"])
            if name == "init_dispatch_table":
                check(after == struct.pack("<I", 0x08000000 + hook_base), "init table pointer differs")
            elif name == "update_dispatch_table":
                check(after == struct.pack("<I", 0x08000000 + hook_base + 0x80), "update table pointer differs")
            elif name == "special_eligibility":
                target = struct.unpack_from("<I", after, 8)[0]
                check(after[:8] == bytes.fromhex("08b4014b1847c046") and target == 0x08000000 + hook_base + 0x400,
                      "Resource skill eligibility veneer does not target the appended bounded hook")
            elif name in ("blank_slot28_dur_transfer", "blank_slot29_hp_conversion"):
                art_id = 42 if name == "blank_slot28_dur_transfer" else 43
                cost = 0 if art_id == 42 else 20
                check(after[:18] == _translated_art_name(font, art_id) and after[0x12] == 8 and after[0x17] == cost,
                      f"skill slot for art{art_id} must contain its translated name, kind8 and cost{cost}")
                check(all(after[index] == expected_before[index] for index in range(len(after))
                          if index not in set(range(18)) | {0x12, 0x17}),
                      "exclusive skill slot changes data beyond name, skill kind and verified cost")
        return offset, after

    check(False, f"unknown patch kind or field: {kind}/{field}")


def _translated_art_name(font: dict, art_id: int) -> bytes:
    for record in font["names"]["arts"]:
        if int(record["sc3_id"]) == art_id:
            return bytes.fromhex(record["encoded_hex"])
    raise AssertionError(f"SC3 art{art_id} name missing from verified font manifest")


def verify_font_manifest(base: bytes, sc3: bytes, font: dict) -> tuple[bytearray, dict]:
    check(font.get("base_sha256") == SC2_SHA, "font extension base hash mismatch")
    append_base, append_len = int(font["append_base"]), int(font["append_bytes"])
    append = bytes.fromhex(font["append_hex"])
    check(len(append) == append_len, "font append hex length mismatch")
    check(append_base == (len(base) + 15) // 16 * 16, "font append base is not the aligned original ROM end")
    check(append_base + append_len <= 0x02000000, "font extension exceeds GBA 32MiB address space")
    expanded = bytearray(base + bytes(append_base - len(base)) + append)
    touched: set[int] = set()
    for write in font.get("writes", []):
        at = int(write["offset"])
        before, after = bytes.fromhex(write["before"]), bytes.fromhex(write["after"])
        check(write.get("kind") == "font_extension", "non-font write in font manifest")
        check(at >= 0 and at + len(before) <= len(base) and len(before) == len(after), "font literal out of range")
        check(base[at:at + len(before)] == before, f"font literal before mismatch {at:#x}")
        for address in range(at, at + len(after)):
            check(address not in touched, f"overlapping font literal {address:#x}")
            touched.add(address)
        expanded[at:at + len(after)] = after
    check(len(font.get("writes", [])) == 3, "expected exactly two lookup literals and one font archive entry")
    check(sha(expanded) == font["expanded_sha256"], "font-only expanded SHA256 mismatch")
    layout = font["layout"]
    check(layout["low_lookup_base"] == append_base, "low table must begin at append base")
    low_len = 0x47B5E8 - 0x478768
    high_len = 0x47C5A8 - 0x47B5E8
    check(layout["high_lookup_base"] == append_base + low_len, "high lookup table placement mismatch")
    check(layout["font_header_base"] == append_base + low_len + high_len, "font placement mismatch")
    check(layout["font_glyph_base"] == layout["font_header_base"] + 0x1C, "font glyph base mismatch")
    # The appended archive tables/fonts are exact copies/extensions of original
    # ROM data. This checks original glyphs and every previously assigned cell.
    low_new = expanded[layout["low_lookup_base"]:layout["low_lookup_base"] + low_len]
    high_new = expanded[layout["high_lookup_base"]:layout["high_lookup_base"] + high_len]
    low_old, high_old = base[0x478768:0x47B5E8], base[0x47B5E8:0x47C5A8]
    assigned = {int(row["code"], 16) for row in font["new_lookup_assignments"]}
    check(len(assigned) == len(font["new_lookup_assignments"]), "duplicate new lookup assignment")

    def lookup_location(code: int) -> tuple[bytes, bytes, int]:
        lead, trail = code >> 8, code & 255
        table_base, original_base = (layout["low_lookup_base"], 0x478768) if lead <= 0x9F else (layout["high_lookup_base"], 0x47B5E8)
        idx = ((lead - (0x81 if lead <= 0x9F else 0xE0)) * 192 + trail - 0x40) * 2
        actual_table = low_new if lead <= 0x9F else high_new
        original_table = low_old if lead <= 0x9F else high_old
        return actual_table, original_table, idx

    for code in range(0x10000):
        lead, trail = code >> 8, code & 255
        if not (0x81 <= lead <= 0x9F or 0xE0 <= lead <= 0xEA) or not (0x40 <= trail <= 0xFC and trail != 0x7F):
            continue
        actual_table, original_table, idx = lookup_location(code)
        if idx + 2 > len(actual_table):
            continue
        old, new = original_table[idx:idx + 2], actual_table[idx:idx + 2]
        if old != b"\0\0":
            check(new == old, f"assigned original lookup entry altered for {code:04X}")
        elif code not in assigned:
            check(new == b"\0\0", f"unallocated code changed at {code:04X}")

    max_original = int(layout["original_addressable_glyph_count"])
    original_glyph_bytes = base[0xF5633C:0xF5633C + max_original * 24]
    font_header = base[0xF56320:0xF5633C]
    check(len(original_glyph_bytes) == max_original * 24, "truncated original SC2 font")
    check(expanded[layout["font_glyph_base"]:layout["font_glyph_base"] + len(original_glyph_bytes)] == original_glyph_bytes,
          "original addressable SC2 glyph bytes changed")
    header = expanded[layout["font_header_base"]:layout["font_header_base"] + 0x1C]
    check(header[:0x18] == font_header[:0x18], "font header mismatch")
    # This BIT header field stores bitmap payload byte length, not glyph count.
    check(struct.unpack_from("<I", header, 0x18)[0] == layout["extended_glyph_count"] * 24,
          "font glyph payload byte length mismatch")
    check(sha(bytes(expanded[layout["font_glyph_base"]:layout["font_glyph_base"] + int(layout["extended_glyph_count"]) * 24]))
          == sha(original_glyph_bytes + b"".join(bytes.fromhex(g["sc2_24byte_hex"]) for g in font["new_glyphs"])),
          "new glyph append payload mismatch")
    for glyph in font["new_glyphs"]:
        index = int(glyph["glyph_index"])
        raw = bytes.fromhex(glyph["sc2_24byte_hex"])
        actual = expanded[layout["font_glyph_base"] + index * 24:layout["font_glyph_base"] + (index + 1) * 24]
        check(actual == raw and sha(actual) == glyph["glyph_sha256"], f"new glyph mismatch {index}")
        source_offset = int(glyph["source_sc3_font_offset"])
        source = bytes.fromhex(glyph["source_32byte_hex"])
        check(source == sc3[source_offset:source_offset + 32], f"SC3 source bitmap mismatch for glyph {index}")
        check(sc3_glyph_to_sc2_bytes(source) == raw, f"independent Thumb glyph conversion mismatch for glyph {index}")
    for source_code, mapping in font["code_map"].items():
        code = int(mapping["sc2_code"], 16)
        table, _, idx = lookup_location(code)
        glyph_index = struct.unpack_from("<H", table, idx)[0] - 1
        check(glyph_index == int(mapping["sc2_glyph_index"]), f"lookup wrong for source code {source_code}")
        glyph = expanded[layout["font_glyph_base"] + glyph_index * 24:layout["font_glyph_base"] + (glyph_index + 1) * 24]
        check(sha(glyph) == mapping["glyph_sha256"], f"mapped glyph differs for {source_code}")
        source_index = int(mapping["sc3_glyph_index"])
        source_offset = int(layout["source_sc3_glyph_base"]) + source_index * int(layout["source_sc3_glyph_stride"])
        expected = sc3_glyph_to_sc2_bytes(sc3[source_offset:source_offset + 32])
        check(glyph == expected, f"mapped glyph bits differ from independently read SC3 source code {source_code}")

    name_rows = {}
    for group, records in font["names"].items():
        for name in records:
            kind, entry = group, int(name["sc3_id"])
            raw_source = bytes.fromhex(name["source_raw_hex"])
            if group == "weapons":
                source_base, stride, field_bytes = SC3_WEAPON, SC3_WEAPON_STRIDE, 16
            elif group == "items":
                source_base, stride, field_bytes = SC3_ITEM, SC3_ITEM_STRIDE, 16
            elif group == "arts":
                source_base, stride, field_bytes = SC3_ART, SC3_ART_STRIDE, 18
            else:
                raise AssertionError(f"unknown font source name group {group}")
            source_offset = source_base + entry * stride
            check(int(name["source_offset"]) == source_offset, f"font name source offset mismatch {group}/{entry}")
            check(raw_source == sc3[source_offset:source_offset + field_bytes], f"font name source bytes mismatch {group}/{entry}")
            encoded = bytes.fromhex(name["encoded_hex"])
            check(len(encoded) == 18 and b"\0\0" in encoded, f"name must be 18B and NUL padded: {group}/{entry}")
            check(not name["truncated"] and name["stored_character_count"] == name["source_character_count"],
                  f"truncated name: {group}/{entry}")
            # Re-encode every original Shift-JIS pair via source->target code map.
            source = bytes.fromhex(name["source_raw_hex"])
            source = source.split(b"\0", 1)[0]
            check(len(source) % 2 == 0, f"odd source name byte length: {group}/{entry}")
            target_codes = []
            for i in range(0, len(source), 2):
                source_code = f"{source[i] << 8 | source[i+1]:04X}"
                check(source_code in font["code_map"], f"name source code missing from map {source_code}")
                target_codes.append(bytes.fromhex(font["code_map"][source_code]["sc2_code"]))
            transcribed = b"".join(target_codes)
            check(encoded[:len(transcribed)] == transcribed and encoded[len(transcribed):] == bytes(18-len(transcribed)),
                  f"encoded name differs from code map {group}/{entry}")
            name_rows[(group, entry)] = name
    check(sum(map(len, font["names"].values())) == 553, "expected 553 translated names")
    check(len(font["code_map"]) == 488, "expected 488 mapped source code points")
    check(len(font["new_glyphs"]) == 184, "expected 184 new glyphs")
    runtime_evidence_path = ROOT / "analysis/sc2_font_runtime_verification.json"
    if runtime_evidence_path.exists():
        runtime_evidence = json.loads(runtime_evidence_path.read_text(encoding="utf-8"))
        check(int(runtime_evidence["mapped_source_codes_tested"]) == len(font["code_map"]), "runtime test codepoint coverage mismatch")
        check(int(runtime_evidence["new_glyph_count"]) == len(font["new_glyphs"]), "runtime test new-glyph coverage mismatch")
        check(runtime_evidence["font_manifest_sha256"] == sha((json.dumps(font, ensure_ascii=False, indent=2) + "\n").encode()),
              "runtime test was performed against a different font manifest snapshot")
    return expanded, {"name_rows": name_rows, "append_base": append_base, "append_bytes": append_len,
                      "new_glyphs": len(font["new_glyphs"]), "name_count": sum(map(len, font["names"].values()))}


def verify(args: argparse.Namespace) -> dict:
    base = read_local_rom(args.rom, b"BSKJ", SC2_SHA)
    sc3 = read_local_rom(args.sc3, b"B3CJ", SC3_SHA)
    patch = json.loads(args.patch.read_text(encoding="utf-8"))
    check(patch.get("base_sha256") == SC2_SHA, "patch base SHA mismatch")
    font = json.loads(args.font_manifest.read_text(encoding="utf-8")) if args.font_manifest else None
    if font:
        font_only, font_info = verify_font_manifest(base, sc3, font)
        check(patch.get("append_base") == font["append_base"], "main patch font append base mismatch")
        main_append = bytes.fromhex(patch.get("append_hex", ""))
        font_append = bytes.fromhex(font["append_hex"])
        check(main_append[:len(font_append)] == font_append, "main patch font append prefix differs from independently checked font manifest")
        check(patch.get("append_bytes") == len(main_append), "main patch append length mismatch")
        hook_manifest_path = ROOT / "analysis/sc3_resource_skills_hook.json"
        hook_manifest_raw = hook_manifest_path.read_bytes()
        check(sha(hook_manifest_raw) == RESOURCE_SKILLS_SHA256, "reviewed resource skill hook manifest snapshot changed")
        hook = json.loads(hook_manifest_raw)
        hook_blob = bytes.fromhex(hook["append_hex"])
        check(sha(hook_blob) == RESOURCE_SKILLS_BLOB_SHA256 and hook["append_sha256"] == RESOURCE_SKILLS_BLOB_SHA256,
              "reviewed resource skill hook blob hash mismatch")
        check(hook["append_base"] == font["append_base"] + font["append_bytes"], "resource skill hook is not immediately after the font extension")
        exclusive_path = ROOT / "analysis/sc3_exclusive_skills_hook.json"
        exclusive_raw = exclusive_path.read_bytes()
        check(sha(exclusive_raw) == EXCLUSIVE_SKILLS_SHA256, "reviewed SC3 37/38 manifest snapshot changed")
        exclusive_manifest = json.loads(exclusive_raw)
        exclusive_blob = bytes.fromhex(exclusive_manifest["append_hex"])
        check(sha(exclusive_blob) == EXCLUSIVE_SKILLS_BLOB_SHA256
              and exclusive_manifest["append_sha256"] == EXCLUSIVE_SKILLS_BLOB_SHA256,
              "reviewed SC3 37/38 blob hash mismatch")
        check(exclusive_manifest["append_base"] == hook["append_base"] + hook["append_bytes"],
              "SC3 37/38 blob is not immediately after art42/43")
        check(main_append[len(font_append):len(font_append) + len(hook_blob)] == hook_blob,
              "main patch hook append differs from reviewed art42/43 blob")
        check(main_append[len(font_append) + len(hook_blob):] == exclusive_blob,
              "main patch tail differs from reviewed SC3 37/38 blob")
        live = json.loads(RESOURCE_SKILLS_LIVE.read_text(encoding="utf-8"))
        check(sha(RESOURCE_SKILLS_LIVE.read_bytes()) == RESOURCE_SKILLS_LIVE_SHA256,
              "resource skill live evidence snapshot changed")
        check(live.get("result") == "PASS" and live.get("candidate_manifest_sha256") == RESOURCE_SKILLS_SHA256
              and live.get("candidate_blob_sha256") == RESOURCE_SKILLS_BLOB_SHA256
              and len(live.get("dur_cases", [])) == 8 and len(live.get("hp_regression_cases", [])) == 6
              and all(case.get("result") == "PASS" for case in live["dur_cases"] + live["hp_regression_cases"]),
              "resource skill hook lacks 8 DUR and 6 HP real battle cases")
        check(live.get("native_art0_unchanged") and live.get("no_user_rom_sram_state_written"),
              "resource skill hook baseline/safety evidence incomplete")
        exclusive_isolated = json.loads(EXCLUSIVE_SKILLS_ISOLATED.read_text(encoding="utf-8"))
        exclusive_live = json.loads(EXCLUSIVE_SKILLS_LIVE.read_text(encoding="utf-8"))
        check(sha(EXCLUSIVE_SKILLS_ISOLATED.read_bytes()) == EXCLUSIVE_SKILLS_ISOLATED_SHA256,
              "SC3 37/38 isolated evidence snapshot changed")
        check(sha(EXCLUSIVE_SKILLS_LIVE.read_bytes()) == EXCLUSIVE_SKILLS_LIVE_SHA256,
              "SC3 37/38 live evidence snapshot changed")
        check(exclusive_isolated.get("result") == "PASS"
              and exclusive_isolated.get("candidate_manifest_sha256") == EXCLUSIVE_SKILLS_SHA256
              and exclusive_isolated.get("candidate_blob_sha256") == EXCLUSIVE_SKILLS_BLOB_SHA256
              and exclusive_isolated.get("player_isolation")
              and exclusive_isolated.get("expiry_clears_actor_state"),
              "SC3 37/38 isolated state/isolation evidence is incomplete")
        check(exclusive_live.get("result") == "PASS"
              and exclusive_live.get("candidate_manifest_sha256") == EXCLUSIVE_SKILLS_SHA256
              and exclusive_live.get("candidate_blob_sha256") == EXCLUSIVE_SKILLS_BLOB_SHA256
              and [case.get("source_sc3_id") for case in exclusive_live.get("cases", [])] == [37, 38]
              and all(case.get("result") == "PASS" and case.get("native_r_select")
                      and case.get("native_b_activate") and case.get("player_only")
                      for case in exclusive_live.get("cases", [])),
              "SC3 37/38 live native R/B evidence is incomplete")
        check(patch.get("exclusive_skill_append", {}).get("manifest_sha256") == RESOURCE_SKILLS_SHA256,
              "main patch exclusive-skill snapshot mismatch")
        children = patch.get("exclusive_skill_append", {}).get("children", [])
        check(len(children) == 1
              and children[0].get("source_sc3_ids") == [37, 38]
              and children[0].get("target_sc2_ids") == [26, 27]
              and children[0].get("manifest_sha256") == EXCLUSIVE_SKILLS_SHA256
              and children[0].get("blob_sha256") == EXCLUSIVE_SKILLS_BLOB_SHA256
              and children[0].get("isolated_evidence_sha256") == EXCLUSIVE_SKILLS_ISOLATED_SHA256
              and children[0].get("live_evidence_sha256") == EXCLUSIVE_SKILLS_LIVE_SHA256,
              "main patch SC3 37/38 child snapshot mismatch")
    else:
        font_only, font_info = bytearray(base), None
        check(not patch.get("append_bytes", 0) and not patch.get("append_hex"), "font append requires --font-manifest")
    name_rows = font_info.pop("name_rows") if font_info else {}
    name_index = {}
    if font:
        group_by_kind = {"weapon": "weapons", "consumable": "items", "accessory": "items", "ore": "items", "skill_cost": "arts"}
        records_by_kind = {"weapon": patch.get("weapons", []), "consumable": patch.get("consumables", []),
                           "accessory": patch.get("accessories", []), "ore": patch.get("ores", []), "skill_cost": patch.get("skills", [])}
        base_by_kind = {"weapon": SC2_WEAPON, "consumable": SC2_ITEM, "accessory": SC2_ITEM, "ore": SC2_ITEM, "skill_cost": SC2_ART}
        stride_by_kind = {"weapon": SC2_WEAPON_STRIDE, "consumable": SC2_ITEM_STRIDE,
                          "accessory": SC2_ITEM_STRIDE, "ore": SC2_ITEM_STRIDE, "skill_cost": SC2_ART_STRIDE}
        for kind, records in records_by_kind.items():
            group = group_by_kind[kind]
            for record in records:
                target_id, source_id = int(record["sc2_id"]), int(record["sc3_id"])
                if kind == "ore":
                    check(50 <= target_id < 90 and target_id == source_id,
                          f"ore metadata maps an unapproved source/target {target_id}->{source_id}")
                    check((kind, target_id) not in name_index, f"duplicate ore metadata {target_id}")
                source_name = name_rows.get((group, source_id))
                check(source_name is not None, f"name not present in font manifest: {kind}/{target_id}->{source_id}")
                name_index[(kind, target_id)] = {
                    "target_offset": base_by_kind[kind] + target_id * stride_by_kind[kind],
                    "source_offset": int(source_name["source_offset"]),
                    "encoded": bytes.fromhex(source_name["encoded_hex"]),
                }
    writes = patch.get("writes", [])
    touched = set()
    merged = bytearray(base)
    if font:
        merged.extend(bytes(font["append_base"] - len(base)))
        merged.extend(bytes.fromhex(patch["append_hex"]))
    kinds = Counter()
    for write in writes:
        offset, after = allowed_target(write, base, sc3, font, name_index)
        before = bytes.fromhex(write["before"])
        check(offset >= 0 and offset + len(before) <= len(base), f"write outside original ROM at {offset:#x}")
        check(len(before) == len(after) and base[offset:offset + len(before)] == before,
              f"before bytes mismatch at {offset:#x}")
        for address in range(offset, offset + len(after)):
            check(address not in touched, f"duplicate/overlapping patch writes at {address:#x}")
            touched.add(address)
        merged[offset:offset + len(after)] = after
        kinds[write["kind"]] += 1

    check(sha(merged) == patch["patched_sha256"], "ROM patch final SHA mismatch")
    # All bytes changed within the original base image must be explained by one
    # manifest write; font append bytes are outside its base extent.
    changed = {i for i, (a, b) in enumerate(zip(base, merged[:len(base)])) if a != b}
    check(changed.issubset(touched), "actual changed byte set differs from the explicit patch write set")

    weapon_ids = {int(record["sc2_id"]) for record in patch["weapons"]}
    item_ids = {int(record["sc2_id"]) for record in patch["consumables"]}
    accessory_ids = {int(record["sc2_id"]) for record in patch["accessories"]}
    skill_ids = {int(record["sc2_id"]) for record in patch["skills"]}
    ore_ids = {int(record["sc2_id"]) for record in patch.get("ores", [])}
    check(weapon_ids == set(range(200)), "expected exactly 200 weapon stat targets")
    for entry in range(200):
        target = SC2_WEAPON + entry * SC2_WEAPON_STRIDE
        source = SC3_WEAPON + entry * SC3_WEAPON_STRIDE
        check(merged[target + 0x18:target + 0x1A] == base[target + 0x18:target + 0x1A],
              f"non-DUR weapon parameter+18 changed {entry}")
        check(merged[target + 0x20] == struct.unpack_from("<H", sc3, source + 0x22)[0],
              f"native constructor DUR differs from SC3 initial DUR {entry}")
    check(item_ids == set(CONSUMABLE_SOURCE_IDS), "consumable manifest mapping differs from reviewed map")
    check(accessory_ids == set(range(100, 145)), "expected exactly45 accessories")
    check(skill_ids == set(ART_COSTS), "skill mapping IDs differ from approved semantic map")
    exclusive = patch.get("exclusive_skills", [])
    check([(row.get("source_sc3_id"), row.get("target_sc2_id")) for row in exclusive] ==
          [(42, 28), (43, 29), (37, 26), (38, 27)],
          "expected reviewed SC3 art42/43/37/38 -> native SC2 slots28/29/26/27 mappings")
    check(all(row.get("manifest_sha256") in (RESOURCE_SKILLS_SHA256, EXCLUSIVE_SKILLS_SHA256)
              and row.get("blob_sha256") in (RESOURCE_SKILLS_BLOB_SHA256, EXCLUSIVE_SKILLS_BLOB_SHA256)
              for row in exclusive),
          "exclusive-skill evidence hashes differ")
    hook_writes = [w for w in writes if w.get("kind") == "exclusive_skill_hook"]
    expected_hook_names = (set(RESOURCE_SKILL_WRITES) - {"init_dispatch_table", "update_dispatch_table", "special_eligibility"})
    expected_hook_names |= set(EXCLUSIVE_SKILL_WRITES)
    check({w.get("field") for w in hook_writes} == expected_hook_names and len(hook_writes) == 10,
          "expected ten reviewed final hook/slot writes with parent overlaps collapsed")
    check(ore_ids == set(range(50, 90)) and len(patch.get("ores", [])) == 40, "expected exactly40 ore records50..89")
    check(patch.get("implemented", {}).get("ores") == 40, "implemented ore count mismatch")
    for record in patch["ores"]:
        entry = int(record["sc2_id"])
        check(int(record["sc3_id"]) == entry, f"ore source ID differs {entry}")
        target, source = SC2_ITEM + entry * SC2_ITEM_STRIDE, SC3_ITEM + entry * SC3_ITEM_STRIDE
        check(int(record["target_offset"]) == target and int(record["source_offset"]) == source,
              f"ore metadata table offsets differ {entry}")
        check(int(record["material_rank"]) == entry - 50, f"ore rank metadata differs {entry}")
        check(base[target + 0x12] == sc3[source + 0x12] == 4, f"ore category metadata differs {entry}")
        check(base[target + 0x12:target + 0x1C] == merged[target + 0x12:target + 0x1C],
              f"ore category/icon/flags/buy price changed {entry}")
        check(base[target + 0x20:target + SC2_ITEM_STRIDE] == merged[target + 0x20:target + SC2_ITEM_STRIDE],
              f"ore material effects/description changed {entry}")
        check(struct.unpack_from("<I", base, target + 0x18)[0] == struct.unpack_from("<I", sc3, source + 0x18)[0] == 0,
              f"ore buy price must remain zero {entry}")
        check(int(record["sell_price"]) == struct.unpack_from("<I", sc3, source + 0x1C)[0]
              == struct.unpack_from("<I", merged, target + 0x1C)[0], f"ore sale price metadata/value mismatch {entry}")
        check(int(record["original_sell_price"]) == struct.unpack_from("<I", base, target + 0x1C)[0],
              f"ore original sale price metadata mismatch {entry}")
        if font:
            expected_name = name_index[("ore", entry)]["encoded"]
            check(merged[target:target + 18] == expected_name and record["sc3_name_encoded_hex"] == expected_name.hex(),
                  f"ore encoded name metadata/final ROM mismatch {entry}")
        for weapon_class in range(5):
            weapon = weapon_class * 40 + entry - 50
            check(base[SC2_WEAPON + weapon * SC2_WEAPON_STRIDE + 0x24] == entry
                  and merged[SC2_WEAPON + weapon * SC2_WEAPON_STRIDE + 0x24] == entry
                  and sc3[SC3_WEAPON + weapon * SC3_WEAPON_STRIDE + 0x17] == entry,
                  f"ore recipe correspondence/preservation differs {entry}/{weapon}")
    if font:
        check(patch.get("append_base") == (len(base) + 15) // 16 * 16, "patch font append not aligned after original ROM")
        check(patch.get("append_bytes") == len(bytes.fromhex(patch.get("append_hex", ""))), "patch append hex/length mismatch")
        check(len(patch["append_hex"]) % 2 == 0, "patch append is not whole bytes")
        check(patch.get("font_extension", {}).get("new_glyph_count") == font_info["new_glyphs"], "main patch/font glyph count mismatch")
        check(patch.get("font_extension", {}).get("validation", {}).get("truncated_names") == 0,
              "font extension contains truncated names")
        expected_name_writes = {"weapon": 200, "consumable": 18, "accessory": 45, "ore": 40, "skill_cost": 8}
        actual_name_writes = Counter(w["kind"] for w in writes if w.get("field") == "name_glyphs")
        for kind, count in expected_name_writes.items():
            check(actual_name_writes[kind] == count, f"expected {count} {kind} name writes")

    # The independently extracted resources/scripting are snapshots of the
    # supplied unmodified ROM. Compare stored bytes in final ROM, even if font
    # extension expands it. Original entries remain at their original offsets.
    event_dir = args.events_dir
    slots = json.loads((event_dir / "archive_slots.json").read_text(encoding="utf-8"))
    scripts_unchanged = 0
    for slot in slots:
        length = int(slot["stored_size"])
        if not length:
            continue
        offset = int(slot["rom_offset"], 16)
        check(base[offset:offset + length] == merged[offset:offset + length], f"PSI3 script bytes changed at {offset:#x}")
        scripts_unchanged += 1
    resource_index = json.loads(args.resources.read_text(encoding="utf-8"))
    resource_count = 0
    resource_kinds = Counter()
    classified_kinds = {"CG4", "ANP", "SC4", "SCA", "PLA", "CG8", "SC8", "HAP", "PSI3", "PAL", "MD"}
    structural_counts = Counter()
    unclassified_count = 0
    unclassified_sample = []
    for archive in resource_index["archives"]:
        for entry in archive["entries"]:
            offset, length = int(entry["rom_offset"], 16), int(entry["stored_size_bytes"])
            check(base[offset:offset + length] == merged[offset:offset + length], f"indexed resource changed at {offset:#x}")
            resource_count += 1
            kind = str(entry["kind"])
            if kind in classified_kinds:
                resource_kinds[kind] += 1
            elif kind in ("archive", "empty"):
                structural_counts[kind] += 1
            else:
                unclassified_count += 1
                if len(unclassified_sample) < 5:
                    unclassified_sample.append({"rom_offset": f"0x{offset:08X}", "stored_size_bytes": length,
                                                "header_hex": str(entry.get("header_hex", ""))[:32]})

    check(len(base) <= len(merged) <= 0x02000000, "expanded ROM length outside base or GBA32MiB")
    check(merged[:len(base)] != base or font is not None or patch.get("writes"), "no patch was applied")
    check(merged[0x498DF8:0x499D98] == base[0x498DF8:0x499D98], "story items 150..199 changed")
    check(merged[0x49DC18:0x49DFD8] == base[0x49DC18:0x49DFD8], "weapon molds/special forms changed")
    check(merged[SC2_ITEM + 90 * SC2_ITEM_STRIDE:SC2_ITEM + 100 * SC2_ITEM_STRIDE]
          == base[SC2_ITEM + 90 * SC2_ITEM_STRIDE:SC2_ITEM + 100 * SC2_ITEM_STRIDE], "empty material slots90..99 changed")
    # Engine code must only change if the font extension includes precisely the
    # two explicit lookup pointer literals. The contents at all other code PCs
    # are verified through the changed-byte allowlist above.
    allowed_code = set(range(FONT_LOW_LITERAL, FONT_LOW_LITERAL + 4)) | set(range(FONT_HIGH_LITERAL, FONT_HIGH_LITERAL + 4))
    for name in ("init_dispatch_bound", "update_dispatch_bound", "init_dispatch_table", "update_dispatch_table", "special_eligibility"):
        at, _, _ = RESOURCE_SKILL_WRITES[name]
        allowed_code.update(range(at, at + len(RESOURCE_SKILL_WRITES[name][1])))
    for at, before, _ in EXCLUSIVE_SKILL_WRITES.values():
        allowed_code.update(range(at, at + len(before)))
    non_font_change = [at for at in changed if at < 0x8F000 and at not in allowed_code]
    check(not non_font_change, f"unexpected execution-code changes at {non_font_change[:8]}")
    check(patch.get("changed_bytes") == len(changed), "patch changed_bytes count mismatch")
    return {
        "status": "PASS",
        "base_sha256": SC2_SHA,
        "source_sc3_sha256": SC3_SHA,
        "patched_sha256": sha(merged),
        "expected_primary_sha256": patch["patched_sha256"],
        "font_extension": font_info,
        "runtime_font_evidence": json.loads((ROOT / "analysis/sc2_font_runtime_verification.json").read_text(encoding="utf-8"))
        if font and (ROOT / "analysis/sc2_font_runtime_verification.json").exists() else None,
        "rom_base_bytes": len(base),
        "expanded_rom_bytes": len(merged),
        "changed_original_bytes": len(changed),
        "write_counts": dict(kinds),
        "nonempty_psi3_scripts_checked": scripts_unchanged,
        "indexed_resource_entries_checked": resource_count,
        "indexed_resource_kind_counts": dict(sorted(resource_kinds.items())),
        "indexed_structural_entry_counts": dict(structural_counts),
        "unclassified_entry_count": unclassified_count,
        "unclassified_entry_samples": unclassified_sample,
        "protected_story_items_and_weapon_specials": True,
        "ore_name_and_sale_price_records_checked": len(ore_ids),
        "ore_effects_handlers_recipe_links_and_empty_slots_preserved": True,
        "exclusive_skills_installed": [
            {"sc3_id": 42, "sc2_id": 28, "live_cases": 8},
            {"sc3_id": 43, "sc2_id": 29, "live_cases": 6},
            {"sc3_id": 37, "sc2_id": 26, "live_cases": 1},
            {"sc3_id": 38, "sc2_id": 27, "live_cases": 1},
        ],
        "execution_code_changes": sorted(at for at in changed if at < 0x8F000),
        "limitations": "Resource byte protection depends on the checked inventory and does not include unindexed/unclassified payloads. Gameplay semantics of added names/handlers are outside this byte audit.",
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--rom", type=Path, help="local raw/ZIP SC2 ROM; defaults to original/")
    parser.add_argument("--sc3", type=Path, help="local raw/ZIP SC3 ROM; defaults to original/")
    parser.add_argument("--patch", type=Path, default=ROOT / "godot/data/sc3_patch.json")
    parser.add_argument("--font-manifest", type=Path, default=ROOT / "analysis/sc2_font_extension.json",
                        help="analysis/sc2_font_extension.json; defaults to this local manifest")
    parser.add_argument("--resources", type=Path, default=ROOT / "analysis/sc2_resource_audit/archive_inventory.json")
    parser.add_argument("--events-dir", type=Path, default=ROOT / "analysis/sc2_events")
    parser.add_argument("--out", type=Path, default=ROOT / "analysis/faithful_patch_verification.json")
    args = parser.parse_args()
    report = verify(args)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(report, ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
