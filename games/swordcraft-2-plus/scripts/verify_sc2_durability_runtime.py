#!/usr/bin/env python3
"""Exercise SC2 weapon DUR construction/recalculation without changing any ROM.

The original Thumb functions run in temporary in-memory ARM bootstrap images.
Only this script's evidence JSON is written; no user save or ROM is modified.
"""
from __future__ import annotations

import hashlib
import json
from pathlib import Path
import struct
import tempfile

from verify_sc2_font_runtime import RuntimeProbe
from verify_sc3_forging_runtime import ArmProgram

ROOT = Path(__file__).resolve().parent.parent
BOOT = 0x01F00000
ROOT_RAM = 0x02001000
ROOT_SIZE = 0x5B8
RESULT_RAM = 0x02020000
RESULT_STRIDE = 0x600
WEAPON_TABLE = 0x499D98
MAGIC = 0xD012AB1E


def crc16(data: bytes) -> int:
    crc = 0xFFFF
    for value in data:
        crc ^= value
        for _ in range(8):
            crc = (crc >> 1) ^ (0x8408 if crc & 1 else 0)
    return crc & 0xFFFF


def execute(original: bytes, core_path: Path, static_edit: tuple[int, int] | None = None) -> list[dict]:
    rom = bytearray(original)
    if static_edit:
        offset, value = static_edit
        if offset == 0x18:
            struct.pack_into("<H", rom, WEAPON_TABLE + offset, value)
        else:
            rom[WEAPON_TABLE + offset] = value
    rom.extend(bytes(BOOT + 0x4000 - len(rom)))
    a = ArmProgram()
    a.literal(13, 0x03007F00)

    def store(address: int, value: int, byte: bool = False):
        a.literal(0, value)
        a.literal(1, address)
        a.emit(0xE5C10000 if byte else 0xE5810000)

    def call(address: int, *args: int):
        for register, value in enumerate(args):
            a.literal(register, value)
        a.call(address)

    labels = []

    def snapshot(label: str):
        call(0x08072BE0)
        a.literal(5, RESULT_RAM + len(labels) * RESULT_STRIDE)
        a.copy_words(ROOT_RAM, ROOT_SIZE // 4)
        a.copy_words(0x03006768, 1)
        labels.append(label)

    for address, value in [(0x0300646C, 0x02002000), (0x03006474, 0x02002400), (0x030066A0, 0x02002800)]:
        store(address, value)
    call(0x0807186C)
    call(0x08053D1C)
    call(0x0806F8B8)
    call(0x0806FA60, 0)
    snapshot("constructor")
    record = ROOT_RAM + 0xA8
    for offset, value in [(2, 31), (3, 200), (4, 77)]:
        store(record + offset, value, True)
    snapshot("edit_current31_max200_base77")
    call(0x0806FCC4, 0)
    snapshot("recalculate_base77")
    store(record + 4, 0, True)
    call(0x0806FCC4, 0)
    snapshot("recalculate_base0")
    for offset, value in [(2, 200), (3, 200), (4, 77)]:
        store(record + offset, value, True)
    call(0x0806FCC4, 0)
    snapshot("recalculate_current200_base77")
    store(RESULT_RAM + len(labels) * RESULT_STRIDE, MAGIC)
    a.emit(0xEAFFFFFE)
    program = a.finish()
    rom[BOOT:BOOT + len(program)] = program
    rom[:4] = struct.pack("<I", 0xEA000000 | ((BOOT - 8) >> 2))
    with tempfile.TemporaryDirectory(prefix="sc2-durability-") as directory:
        probe = RuntimeProbe(core_path, Path(directory))
        try:
            output = probe.read_results(bytes(rom), 0x20000 + len(labels) * RESULT_STRIDE + 4, frames=60)
        finally:
            probe.close()
    assert struct.unpack_from("<I", output, 0x20000 + len(labels) * RESULT_STRIDE)[0] == MAGIC
    results = []
    for index, label in enumerate(labels):
        offset = 0x20000 + index * RESULT_STRIDE
        root = output[offset:offset + ROOT_SIZE]
        record = root[0xA8:0xC0]
        native_crc = struct.unpack_from("<H", output, offset + ROOT_SIZE)[0]
        results.append({"name": label, "instance_hex": record.hex(),
                        "current_max_base": list(record[2:5]),
                        "native_crc": native_crc, "python_crc": crc16(root),
                        "crc_matches": native_crc == crc16(root)})
    return results


def main() -> None:
    original = (ROOT / ".tools/sc2-original.gba").read_bytes()
    core = ROOT / "godot/native/bin/mgba_libretro.dylib"
    variants = [None, (0x18, 511), (0x20, 73)]
    results = [{"static_edit": list(edit) if edit else None,
                "snapshots": execute(original, core, edit)} for edit in variants]
    expected_static = [original[WEAPON_TABLE + 0x20], original[WEAPON_TABLE + 0x20], 73]
    for result, initial in zip(results, expected_static):
        observations = result["snapshots"]
        expected = [[initial] * 3, [31, 200, 77], [31, 77, 77], [31, 0, 0], [200, 77, 77]]
        for row, values in zip(observations, expected):
            row["expected_current_max_base"] = values
            row["pass"] = row["current_max_base"] == values and row["crc_matches"]
    passed = sum(row["pass"] for result in results for row in result["snapshots"])
    report = {"result": "PASS" if passed == 15 else "FAIL", "passed": passed, "cases": 15,
              "source_sha256": hashlib.sha256(original).hexdigest(),
              "method": "Original SC2 constructor 0806FA60, recalc 0806FCC4 and CRC 08072BE0 executed in mGBA; temporary bootstrap images only.",
              "conclusions": ["Initial DUR reads u8 static weapon record+0x20; changing u16+0x18 does not change DUR.",
                              "Native recalc sets instance max(+3) from base(+4) plus native material deltas. Effective-only DUR is overwritten.",
                              "Base DUR0 gives max0. Native recalc does not clamp or restore current(+2), including current>max.",
                              "Root CRC covers1464 bytes; reflected0x8408 initFFFF matches the original routine."],
              "variants": results}
    path = ROOT / "analysis/sc2_durability_runtime_verification.json"
    path.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n")
    print(f"SC2_DURABILITY_RUNTIME_{report['result']} {passed}/15")
    if passed != 15:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
