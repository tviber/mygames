#!/usr/bin/env python3
"""Prepare a byte-checked SC2 font extension for exact SC3 item/weapon/art names.

No input ROM is written.  Original assigned lookup entries and all originally
addressable glyph bytes are copied unchanged.  New code points must be zero in
the original lookup and absent from SC2 executable/static data and every
decompressed Chinese PSI3 script.  The output is an incremental patch manifest.
"""

from __future__ import annotations

import argparse
import collections
import hashlib
import json
import struct
from pathlib import Path

from extract_gba_rom import load_rom_bytes
from extract_sc2_events import lz77
from extract_sc3_database import decode_sc3_str


ROOT = Path(__file__).resolve().parent.parent
SC2_SHA = "eddcaaf0709ffe0228bbf9b74547fca83dac39bea8b68799ff3335912ca6746b"
SC3_SHA = "faacf52d72af812774b7db0ef21b108b1a57b4f09ae74a0d0c8c1000ceb614b0"
LOW2, HIGH2, HIGH_END2 = 0x478768, 0x47B5E8, 0x47C5A8
LOW3, HIGH3 = 0xB6D624, 0xB704A4
FONT2_HEADER, FONT2 = 0xF56320, 0xF5633C
FONT3, FONT3_COUNT = 0x1FBB800, 2947
FONT_ARCHIVE, FONT_ARCHIVE_ENTRY = 0x8EECC0, 0x8EECD8
SCRIPT_ARCHIVE = 0xA75550


def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def align(value: int, size: int = 16) -> int:
    return (value + size - 1) // size * size


def location(code: int, low: int = LOW2, high: int = HIGH2) -> int:
    lead, trail = code >> 8, code & 255
    return (low if lead <= 0x9F else high) + ((lead - (0x81 if lead <= 0x9F else 0xE0)) * 192 + trail - 0x40) * 2


def valid_sc2_codes():
    for lead in [*range(0x81, 0xA0), *range(0xE0, 0xEB)]:
        for trail in range(0x40, 0xFD):
            if trail != 0x7F:
                code = lead << 8 | trail
                if lead <= 0x9F or location(code) + 2 <= HIGH_END2:
                    yield code


def sc3_glyph_as_sc2(sc3: bytes, glyph_index: int) -> bytes:
    """Emulate patched ARM reader at SC3 ROM 0x14D6000 exactly.

    The patch reads four 8x8 bitplanes from 32B into sixteen two-byte rows.
    Every name glyph fits in 12x12; reject any lost pixels rather than cropping.
    """
    if not 0 <= glyph_index < FONT3_COUNT:
        raise ValueError(f"SC3 glyph index outside patched font: {glyph_index}")
    raw = sc3[FONT3 + glyph_index * 32:FONT3 + (glyph_index + 1) * 32]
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
    if any(normalized[y] != b"\0\0" for y in range(12, 16)) or any(row[1] & 15 for row in normalized[:12]):
        raise ValueError(f"SC3 glyph {glyph_index} exceeds 12x12; cannot losslessly use SC2 font")
    return b"".join(normalized[:12])


def parse_name(raw: bytes) -> list[int]:
    raw = raw.split(b"\0", 1)[0]
    result, cursor = [], 0
    while cursor < len(raw):
        if raw[cursor] < 0x80:
            raise ValueError("Unexpected ASCII/control byte in source fixed-width name")
        if cursor + 1 >= len(raw):
            raise ValueError("Incomplete double-byte character in source name")
        result.append(raw[cursor] << 8 | raw[cursor + 1])
        cursor += 2
    return result


def source_names(sc3: bytes) -> list[dict]:
    records = []
    for kind, base, stride, count, length in [("weapons", 0xBC1E9C, 0x58, 240, 16),
                                              ("items", 0xBBCA9C, 0x54, 256, 16),
                                              ("arts", 0xBC81DC, 0x44, 57, 18)]:
        for index in range(count):
            offset = base + index * stride
            raw = sc3[offset:offset + length]
            codes = parse_name(raw)
            records.append({"kind": kind, "sc3_id": index, "source_offset": offset,
                            "source_raw_hex": raw.hex(), "display_name_diagnostic": decode_sc3_str(raw),
                            "source_codes": codes})
    return records


def original_text_usage(sc2: bytes) -> tuple[set[int], dict]:
    # Scan whole executable/static region, including fixed tables, names and UI.
    # Scan every byte alignment, not only strings recognized by a VM decoder.
    sources = [sc2[:0x4ACB90]]
    script_sizes = []
    count, version, shift = struct.unpack_from("<HHI", sc2, SCRIPT_ARCHIVE)
    assert (count, version, shift) == (2551, 1, 4)
    for script_id in range(count):
        units, size = struct.unpack_from("<II", sc2, SCRIPT_ARCHIVE + 8 + script_id * 8)
        if size:
            raw, _ = lz77(sc2, SCRIPT_ARCHIVE + units * 16)
            assert raw[:4] == b"PSI3"
            sources.append(raw)
            script_sizes.append(len(raw))
    used = set()
    for raw in sources:
        used.update((raw[i] << 8) | raw[i + 1] for i in range(len(raw) - 1))
    return used, {"executable_and_static_region": [0, 0x4ACB90],
                  "decompressed_chinese_psi3_scripts": len(script_sizes),
                  "decompressed_script_bytes": sum(script_sizes),
                  "method": "Every adjacent byte pair at both alignments across the entire selected ranges; no dependency on dialogue opcode recognition",
                  "excluded_from_text_usage": "Compressed graphics/audio random bytes are not interpreted as encoded text",
                  "all_original_assigned_lookup_entries_preserved": True}


def generate_extension(sc2: bytes, sc3: bytes, append_base: int | None = None) -> dict:
    if sha(sc2) != SC2_SHA or sha(sc3) != SC3_SHA:
        raise ValueError("Font descriptors are specific to the supplied, SHA-256 checked translations")
    if sc2[0x4778:0x477C] != struct.pack("<I", 0x08000000 + LOW2) or sc2[0x47B0:0x47B4] != struct.pack("<I", 0x08000000 + HIGH2):
        raise ValueError("SC2 glyph reader literal pointers changed")
    if sc2[FONT2_HEADER:FONT2_HEADER + 4] != b"BIT\0":
        raise ValueError("SC2 translated font header changed")
    append_base = align(len(sc2)) if append_base is None else append_base
    if append_base < len(sc2) or append_base % 16:
        raise ValueError("append_base must be 16-byte aligned and beyond the entire original ROM")
    low = bytearray(sc2[LOW2:HIGH2])
    high = bytearray(sc2[HIGH2:HIGH_END2])
    max_original_glyph = max(struct.unpack(f"<{len(low) // 2}H", low) + struct.unpack(f"<{len(high) // 2}H", high))
    # The patched font's old BIT length is stale.  Preserve every glyph byte
    # addressable by either original lookup table, including unused entries.
    original_glyph_bytes = sc2[FONT2:FONT2 + max_original_glyph * 24]
    assert len(original_glyph_bytes) == max_original_glyph * 24
    glyph_data = bytearray(original_glyph_bytes)
    used_pairs, usage_evidence = original_text_usage(sc2)
    available_codes = [code for code in valid_sc2_codes()
                       if struct.unpack_from("<H", sc2, location(code))[0] == 0 and code not in used_pairs]
    usage_evidence["available_zero_lookup_and_absent_codes"] = len(available_codes)
    glyph_to_codes = collections.defaultdict(list)
    for code in valid_sc2_codes():
        index = struct.unpack_from("<H", sc2, location(code))[0] - 1
        if 0 <= index < max_original_glyph:
            glyph = bytes(glyph_data[index * 24:(index + 1) * 24])
            if any(glyph):
                glyph_to_codes[glyph].append((code, index))
    names = source_names(sc3)
    needed = sorted({code for record in names for code in record["source_codes"]})
    mappings, new_glyphs, assigned = {}, [], []
    for source_code in needed:
        source_index = struct.unpack_from("<H", sc3, location(source_code, LOW3, HIGH3))[0] - 1
        glyph = sc3_glyph_as_sc2(sc3, source_index)
        existing = glyph_to_codes.get(glyph, [])
        if existing:
            # Equal bits are sufficient: the runtime renders the same glyph.
            target_code, target_index = min(existing)
            method = "exact_original_glyph_bits"
        else:
            if not available_codes:
                raise ValueError("No provably unreferenced, unassigned SC2 code points remain")
            target_code = available_codes.pop(0)
            target_index = len(glyph_data) // 24
            glyph_data.extend(glyph)
            table = low if target_code >> 8 <= 0x9F else high
            original_table = LOW2 if target_code >> 8 <= 0x9F else HIGH2
            relative = location(target_code) - original_table
            assert table[relative:relative + 2] == b"\0\0"
            struct.pack_into("<H", table, relative, target_index + 1)
            assigned.append({"code": f"{target_code:04X}", "old_lookup": 0, "new_lookup": target_index + 1,
                             "absent_from_original_text_scan": True})
            glyph_to_codes[glyph].append((target_code, target_index))
            new_glyphs.append({"glyph_index": target_index, "source_sc3_glyph_index": source_index,
                               "source_sc3_font_offset": FONT3 + source_index * 32,
                               "source_32byte_hex": sc3[FONT3 + source_index * 32:FONT3 + (source_index + 1) * 32].hex(),
                               "sc2_24byte_hex": glyph.hex(), "glyph_sha256": sha(glyph)})
            method = "added_lossless_glyph_to_previously_unassigned_code"
        mappings[f"{source_code:04X}"] = {"sc2_code": f"{target_code:04X}", "sc3_glyph_index": source_index,
                                              "sc2_glyph_index": target_index, "glyph_sha256": sha(glyph), "method": method}
    # Reuse mappings between distinct SC3 codes with identical bitmaps is safe.
    low_base, high_base = append_base, append_base + align(len(low))
    font_base = high_base + align(len(high))
    font_header = bytearray(sc2[FONT2_HEADER:FONT2])
    struct.pack_into("<I", font_header, 0x18, len(glyph_data))
    font = font_header + glyph_data
    font_size = align(len(font))
    appended = bytearray(font_base - append_base + font_size)
    appended[:len(low)] = low
    appended[high_base - append_base:high_base - append_base + len(high)] = high
    appended[font_base - append_base:font_base - append_base + len(font)] = font
    if append_base + len(appended) > 0x02000000:
        raise ValueError("Extended GBA ROM would exceed 32 MiB address space")
    writes = []
    def write(offset: int, after: bytes, field: str):
        writes.append({"offset": offset, "before": sc2[offset:offset + len(after)].hex(),
                       "after": after.hex(), "kind": "font_extension", "field": field})
    write(0x4778, struct.pack("<I", low_base + 0x08000000), "low_lookup_pointer")
    write(0x47B0, struct.pack("<I", high_base + 0x08000000), "high_lookup_pointer")
    write(FONT_ARCHIVE_ENTRY, struct.pack("<II", (font_base - FONT_ARCHIVE) // 16, font_size // 16), "font_archive_offset_and_size")
    encoded_names = {"weapons": [], "items": [], "arts": []}
    for record in names:
        codes = record.pop("source_codes")
        encoded = b"".join(bytes.fromhex(mappings[f"{code:04X}"]["sc2_code"]) for code in codes)
        # A SC2 name is18B including NUL.  Only truncate at character boundaries.
        kept = encoded[:16]
        entry = {**record, "encoded_hex": (kept + bytes(18 - len(kept))).hex(),
                 "encoded_unpadded_hex": kept.hex(), "full_encoded_hex": encoded.hex(),
                 "source_character_count": len(codes), "stored_character_count": len(kept) // 2,
                 "truncated": len(kept) != len(encoded), "nul_terminated": True,
                 "truncation_note": "SC2 18-byte name field supports at most eight complete double-byte characters plus NUL" if len(kept) != len(encoded) else None}
        encoded_names[record["kind"]].append(entry)
    # Prove assigned original glyph/table cells were preserved in the new copies.
    for original, expanded in [(sc2[LOW2:HIGH2], low), (sc2[HIGH2:HIGH_END2], high)]:
        for offset in range(0, len(original), 2):
            if original[offset:offset + 2] != b"\0\0":
                assert original[offset:offset + 2] == expanded[offset:offset + 2]
    assert glyph_data[:len(original_glyph_bytes)] == original_glyph_bytes
    expanded = bytearray(sc2)
    expanded.extend(bytes(append_base - len(expanded)))
    expanded.extend(appended)
    for item in writes:
        offset, before, after = item["offset"], bytes.fromhex(item["before"]), bytes.fromhex(item["after"])
        assert expanded[offset:offset + len(before)] == before
        expanded[offset:offset + len(after)] = after
    # Runtime-equivalent lookup and bitmap equality for every exported name.
    for source_code, mapping in mappings.items():
        target = int(mapping["sc2_code"], 16)
        table = low_base if target >> 8 <= 0x9F else high_base
        relative = location(target) - (LOW2 if target >> 8 <= 0x9F else HIGH2)
        index = struct.unpack_from("<H", expanded, table + relative)[0] - 1
        after_glyph = expanded[font_base + 0x1C + index * 24:font_base + 0x1C + (index + 1) * 24]
        assert sha(after_glyph) == mapping["glyph_sha256"]
    return {"base_sha256": SC2_SHA, "source_sc3_sha256": SC3_SHA, "expanded_sha256": sha(expanded),
            "append_base": append_base, "append_bytes": len(appended), "append_hex": appended.hex(),
            "writes": writes, "names": encoded_names, "code_map": mappings,
            "new_glyphs": new_glyphs, "new_lookup_assignments": assigned,
            "original_text_usage_evidence": usage_evidence,
            "layout": {"source_sc2_font_header": FONT2_HEADER, "source_sc2_glyph_base": FONT2,
                       "source_sc3_glyph_base": FONT3, "source_sc3_glyph_stride": 32,
                       "target_glyph_stride": 24, "low_lookup_base": low_base, "high_lookup_base": high_base,
                       "font_header_base": font_base, "font_glyph_base": font_base + 0x1C,
                       "original_addressable_glyph_count": max_original_glyph,
                       "extended_glyph_count": len(glyph_data) // 24},
            "validation": {"original_assigned_lookup_entries_unchanged": True,
                           "all_original_addressable_glyph_bytes_unchanged": True,
                           "all_new_code_points_absent_from_original_text_scan": True,
                           "all_name_glyphs_equal_source_sc3_bits": True,
                           "source_to_target_glyph_conversion_loses_no_pixels": True,
                           "names_counts": {kind: len(records) for kind, records in encoded_names.items()},
                           "truncated_names": sum(record["truncated"] for records in encoded_names.values() for record in records),
                           "font_only_changes_original_bytes_at": [item["offset"] for item in writes]},
            "limits": ["This extends fonts and transcodes names; it does not implement SC3 bow combat, item handlers, or art action code",
                       "Original text scan covers all executable/static ROM bytes before the first resource archive and all972 Chinese PSI3 scripts; unknown dynamic text construction is not exhaustively proven",
                       "display_name_diagnostic comes from the existing SC3 text decoder; raw source bytes and exact glyph bits are authoritative"]}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sc2", type=Path)
    parser.add_argument("--sc3", type=Path)
    parser.add_argument("--append-base", type=lambda value: int(value, 0))
    parser.add_argument("--out", type=Path, default=ROOT / "analysis" / "sc2_font_extension.json")
    args = parser.parse_args()
    sc2_path = args.sc2 or next((ROOT / "original").glob("*铸剑物语+2*.zip"))
    sc3_path = args.sc3 or next((ROOT / "original").glob("*起源*.zip"))
    sc2, _ = load_rom_bytes(sc2_path)
    sc3, _ = load_rom_bytes(sc3_path)
    manifest = generate_extension(sc2, sc3, args.append_base)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"FONT_EXTENSION_PASS new_glyphs={len(manifest['new_glyphs'])} names=553 append={manifest['append_bytes']} "
          f"truncated={manifest['validation']['truncated_names']} original_glyphs_preserved={manifest['layout']['original_addressable_glyph_count']}")


if __name__ == "__main__":
    main()
