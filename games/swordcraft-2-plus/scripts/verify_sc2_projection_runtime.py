#!/usr/bin/env python3
"""Verify the native projection against SC2's own recalc/equipment routines.

Runs temporary ARM bootstraps in mGBA and exports golden roots for the Godot
bridge test. No source ROM, EEPROM, or user state is written.
"""
from __future__ import annotations

import json
from pathlib import Path
import struct
import tempfile

from verify_sc2_font_runtime import RuntimeProbe, sha
from verify_sc3_forging_runtime import ArmProgram
from verify_sc2_durability_runtime import crc16

ROOT = Path(__file__).resolve().parent.parent
RAM = 0x02001000
SIZE = 0x5B8
BOOT = 0x1F00000


def run(rom: bytes, source_id: int, stats: list[int], durability: int, accessory: int) -> dict:
    code = ArmProgram()
    code.literal(13, 0x03007F00)

    def store(address, value, width=4):
        code.literal(0, value & 0xFFFFFFFF)
        code.literal(1, address)
        code.emit({4: 0xE5810000, 2: 0xE1C100B0, 1: 0xE5C10000}[width])

    def call(address, *args):
        for register, value in enumerate(args):
            code.literal(register, value)
        code.call(address)

    def snapshot(offset):
        code.literal(5, 0x02020000 + offset)
        code.copy_words(RAM, SIZE // 4)

    for address, value in [(0x0300646C, 0x02002000), (0x03006474, 0x02002400), (0x030066A0, 0x02002800)]:
        store(address, value)
    call(0x0807186C)
    call(0x08053D1C)
    call(0x0806F8B8)
    call(0x0806FA60, 0)
    for offset, value in [(0x1E, 53), (0x28, 31), (0x32, 17)]:
        store(RAM + offset, value, 2)
    for index, weapon in enumerate([0, 255, 255]):
        store(RAM + 0x34 + index, weapon, 1)
    store(RAM + 0x37, accessory, 1)
    call(0x08070354)
    snapshot(0)

    native_id = source_id if source_id < 200 else source_id - 40
    rec = RAM + 0xA8
    for offset, value in [(0, int(source_id >= 240)), (1, native_id), (2, durability), (3, stats[3]), (4, stats[3]),
                          (6, 255), (7, 255), (8, 255), (9, 255), (10, 255)]:
        store(rec + offset, value, 1)
    for index in range(3):
        store(rec + 12 + index * 2, stats[index], 2)
        store(rec + 18 + index * 2, stats[index], 2)
    if source_id >= 240:
        store(RAM + 0x34, 255, 1)
    call(0x0806FCC4, 0)
    call(0x08070354)
    call(0x08072BE0)
    snapshot(0x600)
    code.literal(5, 0x02020C00)
    code.copy_words(0x03006768, 1)
    store(0x02020C04, 0xB12D6E00)
    code.emit(0xEAFFFFFE)
    program = code.finish()
    patched = bytearray(rom)
    patched.extend(bytes(BOOT + len(program) - len(patched)))
    patched[BOOT:] = program
    patched[:4] = struct.pack("<I", 0xEA000000 | ((BOOT - 8) >> 2))
    with tempfile.TemporaryDirectory(prefix="sc2-projection-") as directory:
        probe = RuntimeProbe(ROOT / "godot/native/bin/mgba_libretro.dylib", Path(directory))
        try:
            data = probe.read_results(bytes(patched), 0x20C08, 8)
        finally:
            probe.close()
    assert struct.unpack_from("<I", data, 0x20C04)[0] == 0xB12D6E00
    before, after = data[0x20000:0x20000 + SIZE], data[0x20600:0x20600 + SIZE]
    crc = struct.unpack_from("<H", data, 0x20C00)[0]
    assert crc16(after) == crc
    assert list(after[0xAA:0xAD]) == [durability, stats[3], stats[3]]
    assert list(struct.unpack_from("<3h", after, 0xB4)) == stats[:3]
    return {"source_id": source_id, "stats": stats, "current_dur": durability,
            "accessory_id": accessory, "before_hex": before.hex(), "after_hex": after.hex(), "crc": crc}


def main():
    original = (ROOT / ".tools/sc2-original.gba").read_bytes()
    manifest = json.loads((ROOT / "godot/data/sc3_patch.json").read_text())
    patched = bytearray(original)
    patched.extend(bytes(manifest["append_base"] - len(patched)))
    patched.extend(bytes.fromhex(manifest["append_hex"]))
    for change in manifest["writes"]:
        at = change["offset"]
        before, after = bytes.fromhex(change["before"]), bytes.fromhex(change["after"])
        assert patched[at:at + len(before)] == before
        patched[at:at + len(after)] = after
    assert sha(patched) == manifest["patched_sha256"]
    cases = []
    for weapon_id, stats, dur in [(0, [147, 83, -23, 177], 31), (40, [999, 999, 999, 255], 255),
                                  (199, [0, 0, -128, 1], 0), (240, [17, 12, 0, 23], 0)]:
        for accessory in [255, 100, 144]:
            cases.append(run(patched, weapon_id, stats, dur, accessory))
    fixture = {"schema": 1, "patched_sha256": manifest["patched_sha256"], "cases": cases}
    dest = ROOT / "godot/tests/fixtures/sc2_inventory_projection.json"
    dest.parent.mkdir(parents=True, exist_ok=True)
    dest.write_text(json.dumps(fixture, indent=2) + "\n")
    report = {"result": "PASS", "cases": len(cases), "patched_sha256": manifest["patched_sha256"],
              "method": "Original0806FCC4 weapon recalc,08070354 equipment cache rebuild,08072BE0 CRC, in isolated mGBA ARM bootstrap.",
              "scope": "Representable SC3 stats and same-class blank; not proof of a safe live menu gate.",
              "fixture": str(dest.relative_to(ROOT))}
    (ROOT / "analysis/sc2_projection_runtime_verification.json").write_text(json.dumps(report, indent=2) + "\n")
    print(f"SC2_PROJECTION_NATIVE_PASS {len(cases)}/{len(cases)}")


if __name__ == "__main__":
    main()
