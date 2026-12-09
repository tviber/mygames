#!/usr/bin/env python3
"""Probe wide SC2 battle DUR without modifying a source ROM or user save.

This is evidence for an extension, not an installed extension. The real battle
adjuster executes unchanged on isolated actor/context fixtures. Native battle
exit executes its exact original ceil/divide/setter block with a return-only
instruction at the block end. It intentionally demonstrates native u8 loss.
"""
from pathlib import Path
import hashlib
import json
import struct
import tempfile

from verify_sc2_font_runtime import RuntimeProbe
from verify_sc3_forging_runtime import ArmProgram

ROOT = Path(__file__).resolve().parent.parent
BOOT, SEEDS = 0x01D00000, 0x01800000
ROOT_RAM, ACTOR, CONTEXT = 0x02001000, 0x02004000, 0x02020000
MAGIC = 0xD0999ABC


def callers(rom, targets):
    found = {address: [] for address in targets}
    for at in range(0, 0x91000, 2):
        first, second = struct.unpack_from('<HH', rom, at)
        if first & 0xF800 != 0xF000 or second & 0xF800 != 0xF800:
            continue
        hi = first & 0x7FF
        if hi & 0x400:
            hi -= 0x800
        target = 0x08000000 + at + 4 + (hi << 12) + ((second & 0x7FF) << 1)
        if target in found:
            found[target].append(at)
    return {hex(key): [hex(value) for value in values] for key, values in found.items()}


def main():
    source = (ROOT / '.tools/sc2-original.gba').read_bytes()
    rows = []
    for maximum in (25500, 25600, 51100, 99900):
        for current, change in ((maximum, 100), (maximum, 2037), (maximum-1750, -900), (maximum-50, -500), (maximum, 0)):
            rows.append(dict(current_fixed100=current, max_fixed100=maximum, consume_fixed100=change))
    rows += [dict(current_fixed100=1, max_fixed100=99900, consume_fixed100=0),
             dict(current_fixed100=25501, max_fixed100=99900, consume_fixed100=1),
             dict(current_fixed100=25601, max_fixed100=99900, consume_fixed100=1),
             dict(current_fixed100=99900, max_fixed100=99900, consume_fixed100=99900)]
    rom = bytearray(source)
    rom.extend(bytes(BOOT + 0x8000 - len(rom)))
    struct.pack_into('<H', rom, 0x4F746, 0x4750)  # bx r10 after unmodified DUR commit
    cursor = SEEDS
    for row in rows:
        rom[cursor:cursor+12] = struct.pack('<3I', row['current_fixed100'], row['max_fixed100'], row['consume_fixed100'] & 0xFFFFFFFF)
        cursor += 12
    a = ArmProgram()
    a.literal(13, 0x03007C00)

    def store(address, value):
        a.literal(0, value)
        a.literal(1, address)
        a.emit(0xE5810000)

    def call(address, *arguments):
        for register, value in enumerate(arguments):
            a.literal(register, value)
        a.call(address)

    for address, value in ((0x0300646C, 0x02031000), (0x03006474, 0x02032000), (0x030066A0, 0x02033000)):
        store(address, value)
    for address in (0x0807186C, 0x08053D1C, 0x0806F8B8):
        call(address)
    call(0x0806FA60, 0)
    call(0x08071CC0, 0, 255)
    for address, value in ((0x030066D8, CONTEXT), (0x030066D4, 0x02030000),
                           (0x030066F8, 0x08499D98), (CONTEXT + 0x18BC, 0x00050000)):
        store(address, value)
    a.literal(4, 0x08000000 + SEEDS)
    a.literal(5, 0x02000000)
    a.literal(6, len(rows))
    case_loop = len(a.words)
    a.emit(0xE92D0070)  # push descriptor/output/count
    a.literal(0, ACTOR + 0xB8)
    a.emit(0xE5941000)
    a.emit(0xE5801000)
    a.emit(0xE5941004)
    a.emit(0xE5801004)
    a.emit(0xE5941008)
    a.literal(0, ACTOR)
    a.call(0x0803623C)
    a.literal(0, ACTOR + 0xB8)
    a.emit(0xE5901000)
    a.emit(0xE5851000)
    a.emit(0xE5901004)
    a.emit(0xE5851004)
    a.literal(0, ACTOR + 0x100)
    a.emit(0xE5901000)
    a.emit(0xE5851008)
    # Same registers as original4F72A: sb=actor+5C, r8=weapon offset, r4=bag slot.
    a.emit(0xE1A0B005)
    a.literal(9, ACTOR + 0x5C)
    a.literal(8, 0)
    a.literal(4, 0)
    a.literal(12, 0x0804F72B)
    a.emit(0xE28FE004)
    a.emit(0xE1A0A00E)
    a.emit(0xE12FFF1C)
    call(0x080724B4, 0)
    a.emit(0xE58B000C)
    a.emit(0xE8BD0070)
    a.emit(0xE284400C)
    a.emit(0xE2855010)
    a.emit(0xE2566001)
    a.branch(case_loop, 1)
    a.literal(0, MAGIC)
    a.emit(0xE5850000)
    a.emit(0xEAFFFFFE)
    program = a.finish()
    rom[BOOT:BOOT + len(program)] = program
    struct.pack_into('<I', rom, 0, 0xEA000000 | ((BOOT - 8) >> 2))
    with tempfile.TemporaryDirectory(prefix='sc2-dur-extension-') as directory:
        probe = RuntimeProbe(ROOT / 'godot/native/bin/mgba_libretro.dylib', Path(directory))
        try:
            output = probe.read_results(bytes(rom), len(rows)*16+4, frames=120)
        finally:
            probe.close()
    assert struct.unpack_from('<I', output, len(rows)*16)[0] == MAGIC, 'Original DUR functions did not finish'
    for index, row in enumerate(rows):
        current, maximum, previous, persistent = struct.unpack_from('<4I', output, index*16)
        expected = min(row['max_fixed100'], row['current_fixed100'] - row['consume_fixed100'])
        if expected <= 0:
            # Original break callback protects1DUR in this explicit status5 fixture.
            expected = 100
            row['break_fixture_note'] = 'Original45744 context status5 safeguard; this is not a live destruction test.'
        expected_native = min(255, (expected+99)//100)
        row.update(observed_current_fixed100=current, observed_max_fixed100=maximum,
                   observed_previous_fixed100=previous, observed_native_current=persistent,
                   full_current_after_original_rounding=(current+99)//100,
                   pass_battle=current == expected and maximum == row['max_fixed100'],
                   pass_expected_native_loss=persistent == expected_native)
    passed = sum(row['pass_battle'] and row['pass_expected_native_loss'] for row in rows)
    report = dict(result='PASS' if passed == len(rows) else 'FAIL', passed=passed, count=len(rows),
                  source_sha256=hashlib.sha256(source).hexdigest(), cases=rows,
                  evidence={name: dict(address=hex(0x08000000+begin), raw_hex=source[begin:end].hex()) for name, begin, end in [
                      ('battle_load_u8_then_multiply100', 0x2B3D8, 0x2B3FA),
                      ('battle_adjust_s32', 0x3623C, 0x362A8),
                      ('battle_adjust_clamp', 0x362FC, 0x36326),
                      ('battle_art_cost_check_u32', 0x350BE, 0x350E2),
                      ('battle_commit_ceil_and_setter', 0x4F72A, 0x4F746),
                      ('native_current_setter_clamps_u8_max', 0x71C74, 0x71CC0)]},
                  original_callers=callers(source, (0x080724B4, 0x080724D0, 0x08072540, 0x08071C74, 0x08071CC0, 0x0804F6D4, 0x0803623C)),
                  conclusions=['SC2 current/max battle DUR uses 32-bit fixed100 and correctly consumes/repairs values through99900.',
                               'Native battle exit ceil(current/100) passes through setter71C74, which clamps against u8 maximum; this loses highDUR.',
                               'A complete extension must preserve high bits through construction, clear/reuse, repair, recalculation, battle entry, battle exit, getters and source sidecar sync.',
                               'Weapon+11 is an alignment-padding candidate; no authorization to reuse is asserted by this probe.'])
    (ROOT / 'analysis/sc2_dur_extension_verification.json').write_text(json.dumps(report, ensure_ascii=False, indent=2)+'\n')
    print(f"SC2_DUR_EXTENSION_PROBE_{report['result']} cases={passed}/{len(rows)}")
    if passed != len(rows):
        print([row for row in rows if not row['pass_battle'] or not row['pass_expected_native_loss']])
        raise SystemExit(1)


if __name__ == '__main__':
    main()
