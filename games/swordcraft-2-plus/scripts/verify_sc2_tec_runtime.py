#!/usr/bin/env python3
"""Run the original SC2 TEC getter, setter and battle path in disposable mGBA.

The bootstrap and the two return-only slice exits exist in a temporary image;
neither a source ROM nor a user save is written. The source arithmetic and
native accessors execute unchanged, including battle load, cap and commit.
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
ROOT_RAM, ENTITY = 0x02001000, 0x02030000
MAGIC = 0x7EC02222


def main():
    source = (ROOT / '.tools/sc2-original.gba').read_bytes()
    rom = bytearray(source)
    rom.extend(bytes(BOOT + 0x8000 - len(rom)))
    # Return to the ARM bootstrap only after each exact original basic block.
    for end in (0x2B418, 0x30320, 0x4F75C):
        struct.pack_into('<H', rom, end, 0x4750)  # bx r10
    rows = []
    for weapon in (0, 40, 80, 120, 160):
        for action in (0, 1, 2, 3, 4, 5, 6, 10, 15, 22):
            rows.append(dict(weapon_id=weapon, action=action, actor_id=0, flags=0, tec=17, tenths_override=-1))
    for changes in (dict(tec=-1), dict(tec=0), dict(tec=254, tenths_override=2549), dict(tec=255),
                    dict(tec=300), dict(actor_id=1), dict(actor_id=2), dict(actor_id=3), dict(flags=0x8000)):
        row = dict(weapon_id=0, action=0, actor_id=0, flags=0, tec=17, tenths_override=-1)
        row.update(changes)
        rows.append(row)
    cursor, descriptors = SEEDS, []
    for row in rows:
        seed = bytearray(0x400)
        seed[0], seed[0x317] = row['actor_id'], row['action']
        struct.pack_into('<I', seed, 8, row['flags'])
        struct.pack_into('<HH', seed, 0xB4, row['weapon_id'], row['weapon_id'])
        descriptors.append((0x08000000 + cursor, row['tec'] & 0xFFFFFFFF, row['tenths_override'] & 0xFFFFFFFF))
        rom[cursor:cursor + len(seed)] = seed
        cursor += len(seed)
    descriptor_address = 0x08000000 + cursor
    for row in descriptors:
        rom[cursor:cursor+12] = struct.pack('<3I', *row)
        cursor += 12
    a = ArmProgram()
    a.literal(13, 0x03007D00)

    def store(address, value):
        a.literal(0, value)
        a.literal(1, address)
        a.emit(0xE5810000)

    def slice_call(address):
        a.literal(12, address | 1)
        a.emit(0xE28FE004)  # lr = ARM instruction after bx
        a.emit(0xE1A0A00E)  # r10 = lr across native Thumb BL instructions
        a.emit(0xE12FFF1C)

    for address, value in ((0x0300646C, 0x02002000), (0x03006474, 0x02002400), (0x030066A0, 0x02002800)):
        store(address, value)
    for address in (0x0807186C, 0x08053D1C, 0x0806F8B8):
        a.call(address)
    a.literal(0, 0)
    a.call(0x0806FA60)
    a.literal(11, descriptor_address)
    a.literal(4, 0x02000000)  # output pointer, saved around slice register needs
    a.literal(6, len(rows))
    case_loop = len(a.words)
    a.emit(0xE92D0850)  # push r4,r6,r11
    a.emit(0xE59B7000)
    a.literal(8, 0x100)
    a.literal(9, ENTITY)
    copy_loop = len(a.words)
    a.emit(0xE4970004)
    a.emit(0xE4890004)
    a.emit(0xE2588001)
    a.branch(copy_loop, 1)
    a.literal(0, 0)
    a.emit(0xE59B1004)
    a.call(0x08071CF8)
    a.literal(0, 0)
    a.call(0x0807255C)
    a.emit(0xE5840000)  # getter result
    a.literal(5, 0)  # inventory slot
    a.literal(6, ENTITY + 0xB4)
    slice_call(0x0802B3FA)
    a.literal(0, ENTITY + 0xC0)
    a.emit(0xE5901000)  # original snapshot + live tenths
    a.emit(0xE5841004)
    a.emit(0xE59B0008)
    a.literal(1, 0xFFFFFFFF)
    a.emit(0xE1500001)
    skip_override = len(a.words)
    a.emit(0)
    a.literal(1, ENTITY + 0xC2)
    a.emit(0xE1C100B0)
    a.words[skip_override] = 0x0A000000 | ((len(a.words) - skip_override - 2) & 0xFFFFFF)
    a.literal(0, ENTITY)
    a.call(0x080394F4)
    a.emit(0xE5840008)  # exact native callback delta, in tenths
    a.literal(7, ENTITY)
    slice_call(0x080302F0)
    a.literal(0, ENTITY + 0xC0)
    a.emit(0xE5901000)
    a.emit(0xE584100C)
    a.emit(0xE1A0B004)  # preserve output across r4=inventory slot
    a.literal(4, 0)
    a.literal(5, ENTITY + 0xB4)
    slice_call(0x0804F746)
    a.literal(0, 0)
    a.call(0x0807255C)
    a.emit(0xE58B0010)
    a.emit(0xE8BD0850)
    a.emit(0xE2844014)
    a.emit(0xE28BB00C)
    a.emit(0xE2566001)
    a.branch(case_loop, 1)
    a.literal(0, MAGIC)
    a.emit(0xE5840000)
    a.emit(0xEAFFFFFE)
    program = a.finish()
    rom[BOOT:BOOT + len(program)] = program
    struct.pack_into('<I', rom, 0, 0xEA000000 | ((BOOT - 8) >> 2))
    with tempfile.TemporaryDirectory(prefix='sc2-tec-probe-') as path:
        probe = RuntimeProbe(ROOT / 'godot/native/bin/mgba_libretro.dylib', Path(path))
        try:
            output = probe.read_results(bytes(rom), len(rows) * 20 + 4, frames=120)
        finally:
            probe.close()
    assert struct.unpack_from('<I', output, len(rows) * 20)[0] == MAGIC, 'Original TEC routines did not return'
    for index, row in enumerate(rows):
        getter, load, gain, accumulated, committed = struct.unpack_from('<5I', output, index * 20)
        start = max(0, min(255, row['tec']))
        before = row['tenths_override'] if row['tenths_override'] >= 0 else start * 10
        expected = min(2550, before + gain)
        row.update(native_getter=getter, battle_load_snapshot=load & 0xFFFF,
                   battle_load_tenths=load >> 16, gain_tenths=gain,
                   accumulated_tenths=accumulated >> 16, committed_tec=committed)
        row['pass'] = getter == start and (load & 0xFFFF) == start and load >> 16 == start * 10 and accumulated >> 16 == expected and committed == expected // 10
        if row['actor_id'] in (1, 3) or row['flags'] & 0x8000:
            row['pass'] &= gain == 0
    passed = sum(row['pass'] for row in rows)
    report = dict(source_sc2_sha256=hashlib.sha256(source).hexdigest(), result='PASS' if passed == len(rows) else 'FAIL', passed=passed, cases=rows,
                  method='Original native functions and exact original battle blocks executed in temporary mGBA ARM bootstrap; only end-of-block return instructions replaced.',
                  evidence={name: dict(address=hex(0x08000000 + start), end_exclusive=hex(0x08000000 + end), raw_hex=source[start:end].hex()) for name, start, end in [
                      ('getter', 0x7255C, 0x72578), ('setter', 0x71CF8, 0x71D30),
                      ('battle_load', 0x2B3FA, 0x2B418), ('gain_callback', 0x394F4, 0x39548),
                      ('hit_award', 0x302EA, 0x30320), ('battle_commit', 0x4F746, 0x4F75C)]},
                  conclusions=['SC2 persistent weapon+5 is TEC: getter/setter, battle load and commit use the same byte.',
                               'SC2 battle stores initial TEC at weapon+0xC and live tenths at+0xE; commit truncates tenths/10.',
                               'Actual native collision callback394F4 derives gain from action descriptor byte4/2 (255 defaults5); capped live TEC2550.',
                               'SC3 uses hundredths and a different target/damage/quality-dependent calculator. Native SC2 growth can be a disclosed fusion policy, not claimed exact SC3 growth.'])
    (ROOT / 'analysis/sc2_tec_runtime_verification.json').write_text(json.dumps(report, ensure_ascii=False, indent=2) + '\n')
    print(f"SC2_TEC_RUNTIME_{report['result']} cases={passed}/{len(rows)}")
    print('native gains tenths:', sorted(set(row['gain_tenths'] for row in rows)))
    if passed != len(rows):
        print([row for row in rows if not row['pass']])
        raise SystemExit(1)


if __name__ == '__main__':
    main()
