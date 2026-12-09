#!/usr/bin/env python3
"""Extract real PSI3 script IDs, call edges and the ROM's chapter/event index.

No reconstructed dialogue is installed in the game. Calls and state operations
are pattern observations, not a complete VM disassembly or a chronological sort.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import struct
from pathlib import Path

from extract_sc2_database import ROOT, load_rom

ARCHIVE = 0xA75550


def lz77(rom: bytes, start: int) -> tuple[bytes, int]:
    if rom[start] != 0x10:
        raise ValueError(f"Not GBA LZ77 at {start:#x}")
    length = int.from_bytes(rom[start + 1:start + 4], "little")
    if not 16 <= length <= 0x400000:
        raise ValueError("Invalid output length")
    out = bytearray()
    cursor = start + 4
    while len(out) < length:
        flags = rom[cursor]
        cursor += 1
        for bit in range(8):
            if len(out) >= length:
                break
            if flags & (0x80 >> bit):
                value = int.from_bytes(rom[cursor:cursor + 2], "big")
                cursor += 2
                count = (value >> 12) + 3
                back = (value & 0xFFF) + 1
                if back > len(out):
                    raise ValueError("Invalid back-reference")
                for _ in range(count):
                    if len(out) >= length:
                        break
                    out.append(out[-back])
            else:
                out.append(rom[cursor])
                cursor += 1
    return bytes(out), cursor - start


def ctext(raw: bytes, start: int) -> tuple[bytes, int] | None:
    end = raw.find(b"\x00\x00", start)
    if end < start or end > start + 1200:
        return None
    data = raw[start:end]
    if not data or any(value < 0x20 for value in data):
        return None
    return data, end + 2


def inspect_script(raw: bytes) -> dict:
    calls, flag_sets, bulk_sets, conditions, text = [], [], [], [], []
    for at in range(16, len(raw) - 7, 2):
        opcode = struct.unpack_from("<H", raw, at)[0]
        if opcode in (5, 6) and raw[at + 2:at + 4] == b"\x01\x00":
            target = struct.unpack_from("<I", raw, at + 4)[0]
            if target < 2551:
                calls.append({"decompressed_offset": f"0x{at:04X}", "opcode": f"0x{opcode:04X}", "target_script_id": target})
        if opcode == 0x4A1 and at + 20 <= len(raw) and raw[at+2:at+4] == b"\x01\x00" and raw[at+8:at+10] == b"\x01\x00" and raw[at+14:at+16] == b"\x01\x00":
            first = struct.unpack_from("<I", raw, at+4)[0]
            last = struct.unpack_from("<I", raw, at+10)[0]
            value = struct.unpack_from("<I", raw, at+16)[0]
            if first <= last <= 0x1000 and value <= 1:
                bulk_sets.append({"decompressed_offset": f"0x{at:04X}", "first_variable": f"0x{first:04X}", "last_variable": f"0x{last:04X}", "value": value})
        if opcode == 1 and at + 12 <= len(raw) and raw[at + 2:at + 4] in (b"\x02\x00", b"\x03\x00") and raw[at + 6:at + 8] == b"\x01\x00":
            kind, variable = struct.unpack_from("<HH", raw, at + 2)
            value = struct.unpack_from("<I", raw, at + 8)[0]
            # 0x120+ denotes event state flags in the verified chapter debug menu.
            if 0x120 <= variable <= 0x240 and value <= 128:
                flag_sets.append({"decompressed_offset": f"0x{at:04X}", "variable": f"0x{variable:04X}", "value": value, "variable_kind": kind})
        if opcode == 2 and at + 18 <= len(raw) and raw[at + 4:at + 6] == b"\x03\x00" and raw[at + 8:at + 10] == b"\x01\x00":
            var = struct.unpack_from("<H", raw, at + 6)[0]
            value = struct.unpack_from("<H", raw, at + 10)[0]
            if 0x120 <= var <= 0x240 and value <= 128:
                conditions.append({"decompressed_offset": f"0x{at:04X}", "branch_target": f"0x{struct.unpack_from('<H', raw, at+2)[0] + 16:04X}", "variable": f"0x{var:04X}", "value": value, "note": "Conditional semantics require VM/runtime validation; this preserves the exact operands."})
        if opcode in (0x306, 0x30D, 0x361):
            result = ctext(raw, at + 2)
            if result:
                data, _ = result
                text.append({"decompressed_offset": f"0x{at:04X}", "opcode": f"0x{opcode:04X}", "raw_hex": data.hex(), "cp932_diagnostic": data.decode("cp932", errors="replace")})
    return {"calls_observed": calls, "event_variable_writes_observed": flag_sets, "event_range_writes_observed": bulk_sets,
            "event_conditions_observed": conditions, "text_operands": text}


def parse_debug_chapters(scripts: dict[int, bytes]) -> list[dict]:
    events = []
    digits = str.maketrans("０１２３４５６７８９ＥＸ", "0123456789EX")
    for sid in [2, 3]:
        raw = scripts[sid]
        chapter = None
        menu_kind = "chapter_index"
        for at in range(16, len(raw) - 6, 2):
            opcode = struct.unpack_from("<H", raw, at)[0]
            if opcode == 0x30D:
                result = ctext(raw, at + 2)
                if result:
                    label = result[0].decode("cp932").translate(digits)
                    match = re.fullmatch(r"(\d+)話選択", label)
                    if match:
                        chapter = int(match[1])
                        menu_kind = "character_route" if chapter == 10 else "chapter_event"
                    elif "EX" in label:
                        chapter = "EX"
                        menu_kind = "chapter_event"
                    elif label == "エンディング":
                        chapter = "ending"
                        menu_kind = "ending_route"
            if opcode != 0x30E:
                continue
            result = ctext(raw, at + 4)
            if not result:
                continue
            label = result[0].decode("cp932", errors="replace").translate(digits)
            if chapter is None or not (re.match(r"E\d", label) or menu_kind in ("character_route", "ending_route")):
                continue
            if label in ("次", "次へ", "戻る"):
                continue
            target = struct.unpack_from("<H", raw, at + 2)[0] + 16
            # Each debug event branch sets state, then changes script (opcode5).
            end = target
            while end < min(len(raw) - 8, target + 240):
                if raw[end:end + 4] == b"\x05\x00\x01\x00":
                    end += 8
                    break
                end += 2
            part = raw[target:end]
            observed = inspect_script(b"\0" * 16 + part)
            for group in ("calls_observed", "event_variable_writes_observed", "event_range_writes_observed"):
                for record in observed[group]:
                    record["decompressed_offset"] = f"0x{int(record['decompressed_offset'],16) - 16 + target:04X}"
            events.append({
                "chapter": chapter,
                "event_label": label,
                "entry_kind": menu_kind,
                "debug_script_id": sid,
                "menu_offset": f"0x{at:04X}",
                "branch_offset": f"0x{target:04X}",
                "setup_hex": part.hex(),
                "scene_script_ids": [edge["target_script_id"] for edge in observed["calls_observed"] if edge["opcode"] == "0x0005"],
                "state_writes": observed["event_variable_writes_observed"],
                "state_range_writes": observed["event_range_writes_observed"],
                "evidence_level": "ROM developer chapter/event menu; not a runtime playthrough",
            })
    return events


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("rom", nargs="?", type=Path)
    parser.add_argument("--out", type=Path, default=ROOT / "analysis" / "sc2_events")
    args = parser.parse_args()
    rom = load_rom(args.rom)
    count, version, shift = struct.unpack_from("<HHI", rom, ARCHIVE)
    if (count, version, shift) != (2551, 1, 4):
        raise ValueError("Unrecognized PSI archive")
    args.out.mkdir(parents=True, exist_ok=True)
    scripts, slots, records = {}, [], []
    offsets_to_ids = {}
    for sid in range(count):
        unit, size = struct.unpack_from("<II", rom, ARCHIVE + 8 + sid * 8)
        start = ARCHIVE + (unit << shift)
        slots.append({"script_id": sid, "table_entry_offset": f"0x{ARCHIVE+8+sid*8:08X}", "rom_offset": f"0x{start:08X}", "stored_size": size << shift})
        if not size:
            continue
        raw, consumed = lz77(rom, start)
        if raw[:4] != b"PSI3":
            raise ValueError(f"Non-PSI3 script {sid}")
        if len(raw) != struct.unpack_from("<I", raw, 4)[0]:
            raise ValueError(f"Bad PSI3 length {sid}")
        scripts[sid] = raw
        offsets_to_ids[start] = sid
        record = slots[-1].copy()
        record.update({"decompressed_size": len(raw), "lz77_consumed": consumed,
                       "decompressed_sha256": hashlib.sha256(raw).hexdigest(), **inspect_script(raw)})
        records.append(record)

    # Preserve original Japanese text as an independent decoding reference. The
    # patch moved each resource in order; map only when payload count agrees.
    original = []
    cursor = 0xA7A510
    while cursor < 0xC011B0:
        if rom[cursor] == 0x10:
            try:
                raw, consumed = lz77(rom, cursor)
            except (ValueError, IndexError):
                cursor += 16
                continue
            if raw[:4] == b"PSI3":
                original.append((cursor, raw))
                cursor = (cursor + consumed + 15) // 16 * 16
                continue
        cursor += 16
    original_map_valid = len(original) == len(records)
    if original_map_valid:
        for record, (start, raw) in zip(records, original):
            record["original_japanese_rom_offset"] = f"0x{start:08X}"
            record["original_japanese_decompressed_sha256"] = hashlib.sha256(raw).hexdigest()
            record["original_japanese_text_operands"] = inspect_script(raw)["text_operands"]

    events = parse_debug_chapters(scripts)
    metadata = {
        "source_sha256": hashlib.sha256(rom).hexdigest(),
        "archive": {"rom_offset": f"0x{ARCHIVE:08X}", "slot_count": count, "version": version, "offset_unit_shift": shift,
                    "runtime_pointer_reference": "ROM 0x00003DCC contains 0x08A75550"},
        "nonempty_script_count": len(records), "japanese_script_count": len(original),
        "japanese_order_mapping_valid": original_map_valid,
        "debug_event_entry_count": len(events),
        "method": "Read relocated archive by script ID; inspect embedded developer chapter/event menu; retain call/state operand byte offsets.",
        "limits": ["This is not a complete PSI3 VM interpreter.", "Call edges are control-flow evidence, not global player chronology.",
                   "State operation patterns can coincide with embedded operands; candidates must be checked in surrounding bytes.",
                   "cp932 diagnostic strings are not a decoded Chinese transcript; original Japanese operands and raw bytes are retained.",
                   "No automatic assertion of every trigger coordinate, choice condition, item grant or ending route."],
    }
    for name, data in [("manifest.json", metadata), ("archive_slots.json", slots), ("scripts.json", records), ("chapter_events.json", events)]:
        (args.out / name).write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    # Raw script bytecode is kept for the opening controller and its directly
    # referenced dialogue branches, so offsets in the audit are reviewable.
    raw_dir = args.out / "opening_bytecode"
    raw_dir.mkdir(exist_ok=True)
    for sid in [0, 1, 2, 3, *range(401, 421), *range(1101, 1135)]:
        if sid in scripts:
            (raw_dir / f"script_{sid:04d}.bin").write_bytes(scripts[sid])
    print(json.dumps(metadata, ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
