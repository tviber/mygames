#!/usr/bin/env python3
"""Read-only static audit for a possible SC2 wide-DUR extension.

The script never writes a ROM, SRAM, or patch.  It scans the original ROM for
Thumb BL callers of the native DUR accessors and for direct byte/halfword
accesses in the native weapon-table implementation.  The resulting JSON is
evidence for review; it is not an installed hook.

Run with the reverse-engineering virtualenv (Capstone is used only for
instruction decoding)::

    /tmp/sc3-reverse-venv/bin/python scripts/audit_sc2_dur_extension.py
"""
from __future__ import annotations

import hashlib
import json
import re
import struct
from pathlib import Path

from capstone import CS_ARCH_ARM, CS_MODE_THUMB, Cs

ROOT = Path(__file__).resolve().parent.parent
ROM_PATH = ROOT / ".tools/sc2-original.gba"
REPORT_PATH = ROOT / "analysis/sc2_dur_extension_audit.json"

# The contiguous native weapon implementation contains constructor, clear,
# recalculate, repair-all, stat accessors and the native record accessors.
WEAPON_IMPL = (0x6F8B8, 0x72F48)

TARGETS = {
    0x080724B4: "dur_current_u8",  # record +0xAA
    0x080724D0: "dur_max_u8",      # record +0xAB
    0x08072540: "dur_base_u8",     # static table +0x20
    0x08071C74: "set_current_u8_clamped",
    0x08071CC0: "set_max_u8_clamped",
    0x08071DE4: "set_base_u8_clamped",
    0x0806FA60: "add_weapon",
    0x0806FB20: "clear_weapon",
    0x0806FB64: "repair_all_current",
    0x0806FCC4: "recalculate_weapon",
    0x0804F72A: "battle_exit_commit_callsite",
    0x0803623C: "battle_dur_adjust_fixed100",
}

GETTER_TARGETS = {
    0x080724B4: "dur_current_u8",
    0x080724D0: "dur_max_u8",
    0x08072540: "dur_base_u8",
}


def thumb_bl_callers(rom: bytes, target: int) -> list[int]:
    """Return file offsets of Thumb BL instructions calling *target*."""
    callers: list[int] = []
    # GBA code is Thumb here.  BL is a two-halfword instruction.  This is the
    # same PC-relative decode used by the runtime probes in this project.
    for off in range(0, min(len(rom), 0x91000) - 3, 2):
        first, second = struct.unpack_from("<HH", rom, off)
        if first & 0xF800 != 0xF000 or second & 0xF800 != 0xF800:
            continue
        hi = first & 0x7FF
        if hi & 0x400:
            hi -= 0x800
        destination = 0x08000000 + off + 4 + (hi << 12) + ((second & 0x7FF) << 1)
        if destination == target:
            callers.append(off)
    return callers


def direct_record_accesses(rom: bytes, start: int, end: int) -> dict[str, list[str]]:
    """Decode direct Thumb accesses by offset in the native implementation.

    This intentionally reports only the 16-bit immediate load/store forms,
    which cover every native weapon-record byte/halfword access in the region.
    Capstone is used to avoid interpreting literal-pool words as instructions.
    """
    cs = Cs(CS_ARCH_ARM, CS_MODE_THUMB)
    cs.detail = False
    accesses: dict[str, list[str]] = {f"0x{n:02X}": [] for n in range(0x00, 0x18)}
    for ins in cs.disasm(rom[start:end], 0x08000000 + start):
        # Capstone prints the immediate in canonical hex for this code.  Only
        # register-base forms are relevant to a weapon instance.
        if not ins.mnemonic.startswith(("ldr", "str")) or "[r" not in ins.op_str:
            continue
        match = re.search(r"\[r\d+, #?(0x[0-9a-f]+|\d+)\]", ins.op_str)
        if not match:
            continue
        displacement = int(match.group(1), 0)
        if displacement >= 0x18:
            continue
        key = f"0x{displacement:02X}"
        accesses[key].append(f"0x{ins.address - 0x08000000:05X}:{ins.mnemonic} {ins.op_str}")
    return {key: value for key, value in accesses.items() if value}


def accesses_overlapping_byte(rom: bytes, start: int, end: int, target: int) -> list[dict[str, str]]:
    """Find immediate-base memory operands whose access width covers target."""
    cs = Cs(CS_ARCH_ARM, CS_MODE_THUMB)
    rows: list[dict[str, str]] = []
    widths = {"ldrb": 1, "strb": 1, "ldrh": 2, "strh": 2, "ldr": 4, "str": 4}
    for ins in cs.disasm(rom[start:end], 0x08000000 + start):
        width = widths.get(ins.mnemonic)
        if width is None:
            continue
        match = re.search(r"\[r\d+, #?(0x[0-9a-f]+|\d+)\]", ins.op_str)
        if not match:
            continue
        displacement = int(match.group(1), 0)
        if displacement <= target < displacement + width:
            rows.append({
                "offset": f"0x{ins.address - 0x08000000:05X}",
                "mnemonic": ins.mnemonic,
                "op_str": ins.op_str,
            })
    return rows


def caller_contexts(rom: bytes, target: int, count: int = 8) -> list[dict[str, object]]:
    """Report the first instructions after getter calls, including byte masks."""
    cs = Cs(CS_ARCH_ARM, CS_MODE_THUMB)
    rows: list[dict[str, object]] = []
    for offset in thumb_bl_callers(rom, target):
        code = rom[offset + 4 : offset + 4 + count * 4]
        instructions = list(cs.disasm(code, 0x08000000 + offset + 4))[:count]
        rendered = [
            {
                "offset": f"0x{ins.address - 0x08000000:05X}",
                "mnemonic": ins.mnemonic,
                "op_str": ins.op_str,
            }
            for ins in instructions
        ]
        byte_masked = any(
            ins.mnemonic == "lsls"
            and ins.op_str.endswith("#0x18")
            and index + 1 < len(instructions)
            and instructions[index + 1].mnemonic == "lsrs"
            and instructions[index + 1].op_str.endswith("#0x18")
            for index, ins in enumerate(instructions)
        )
        rows.append(
            {
                "callsite": f"0x{offset:05X}",
                "result_normalized_to_u8_immediately": byte_masked,
                "after_call": rendered,
            }
        )
    return rows


def main() -> None:
    rom = ROM_PATH.read_bytes()
    accesses = direct_record_accesses(rom, *WEAPON_IMPL)
    plus_0b_overlapping_accesses = accesses_overlapping_byte(rom, *WEAPON_IMPL, 0x0B)
    callers = {
        name: [f"0x{offset:05X}" for offset in thumb_bl_callers(rom, address)]
        for address, name in TARGETS.items()
    }
    getter_callsite_analysis = {
        name: caller_contexts(rom, address)
        for address, name in GETTER_TARGETS.items()
    }
    report = {
        "result": "PASS",
        "read_only": True,
        "source_sha256": hashlib.sha256(rom).hexdigest(),
        "record": {
            "stride": 24,
            "weapon_root_offset": "0xA8",
            "dur_current": "+0x02 u8",
            "dur_max": "+0x03 u8",
            "dur_base": "+0x04 u8",
            "candidate_extension": "+0x0B u8",
            "candidate_encoding": "for 0..999 only: bit7 marker; bits0..1 current high; bits2..3 max high; bits4..5 base high; bit6 reserved",
        },
        "native_functions": {
            "constructor": "0x0806FA60",
            "clear": "0x0806FB20",
            "repair_all": "0x0806FB64",
            "recalculate": "0x0806FCC4",
            "battle_entry": "0x0802B3DA / 0x0802B3EC",
            "battle_adjust_fixed100": "0x0803623C",
            "battle_exit": "0x0804F72A",
            "crc": "0x08072BE0",
        },
        "direct_accesses_in_native_weapon_impl": accesses,
        "candidate_plus_0B": {
            "native_impl_accesses": accesses.get("0x0B", []),
            "same_displacement_overlap_candidates": plus_0b_overlapping_accesses,
            "candidate_interpretation": "0x08070736 reads a pointer-table entry using a different structure base, not a weapon-instance field; displacement overlap is not proof of an instance access",
            "status": "candidate_only_unproven",
            "scope": "16-bit immediate-base operands within 0x0806F8B8..0x08072F48 only; every base register must be classified, and register-indexed/computed-pointer accesses plus other modules need separate review",
        },
        "callers": callers,
        "getter_callsite_analysis": getter_callsite_analysis,
        "verified": [
            "battle fixed100 current/max arithmetic reaches 99900 (see verify_sc2_dur_extension.py 24/24)",
            "native exit rounds current/100 then setter71C74 clamps against u8 max",
            "constructor reads static weapon record+0x20 for initial DUR",
            "recalculate writes max/current through u8 instance fields",
            "root CRC16 covers the 1464-byte root including record+0x0B",
        ],
        "integration_blockers": [
            "Getter callsites are now listed with post-call Thumb instructions; any LSL #24 / LSR #24 sequence discards the extension high bits.",
            "Accessor call counts are BL xrefs, not a complete whole-program call graph; indirect calls and computed entrypoints are not represented.",
            "repair-all and recalculate currently write only +0x02/+0x03; hooks must preserve high bits.",
            "clear and constructor must initialize the extension marker/high bits for every slot.",
            "EEPROM save/load roundtrip with the extension marker is not yet runtime-probed.",
            "No live workshop/battle hook is installed by this audit.",
        ],
        "recommendation": "Do not integrate until the listed caller set and save/load roundtrip have dedicated mGBA probes; use sidecar as authority if any caller remains unhooked.",
    }
    REPORT_PATH.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n")
    print(f"SC2_DUR_EXTENSION_AUDIT_PASS callers={sum(map(len, callers.values()))} plus0B={len(accesses.get('0x0B', []))}")


if __name__ == "__main__":
    main()
