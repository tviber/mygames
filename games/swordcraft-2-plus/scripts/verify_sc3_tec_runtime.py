#!/usr/bin/env python3
"""Verify source SC3 TEC gain and accumulation with disposable ARM probes.

This does not inject a hook or alter source ROM/save files. Event mapping into
SC2 remains a separate requirement: raw hit/durability changes aren't evidence
of an equivalent SC3 hit callback.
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
ENTITY = 0x02030000
MAGIC = 0x7EC1234


def main():
    source = (ROOT / '.tools/sc3-original.gba').read_bytes()
    rows = []
    for weapon in (0, 40, 80, 120, 160, 200):
        for confirmed in (0, 1):
            rows.append(dict(weapon_id=weapon, hit_mode=confirmed, damage=10, tec_hundredths=0,
                             effect=255, quality=0, flags=0, counter=0))
    for changes in [dict(damage=0), dict(damage=1), dict(tec_hundredths=25499), dict(tec_hundredths=25500),
                    dict(effect=28), dict(quality=1), dict(flags=0x8000), dict(weapon_id=246),
                    dict(counter=1), dict(counter=254)]:
        row = dict(weapon_id=0, hit_mode=1, damage=10, tec_hundredths=0, effect=255, quality=0, flags=0, counter=0)
        row.update(changes)
        rows.append(row)
    rom = bytearray(source)
    cursor = SEEDS
    descriptors = []
    for row in rows:
        seed = bytearray(0x400)
        # Player entity0 resolves original action table flags. Weapon class/type
        # is read by the original action getter from the source weapon record.
        struct.pack_into('<I', seed, 8, row['flags'])
        struct.pack_into('<HH', seed, 0x108, row['weapon_id'], row['weapon_id'])
        struct.pack_into('<I', seed, 0x110, 10000)
        struct.pack_into('<H', seed, 0x114, row['tec_hundredths'])
        seed[0x117], seed[0x11E] = row['effect'], row['quality']
        seed[0xB8] = row['counter']
        descriptors.append((0x08000000 + cursor, row['hit_mode'], row['damage']))
        rom[cursor:cursor+len(seed)] = seed
        cursor += len(seed)
    descriptors_address = 0x08000000 + cursor
    for row in descriptors:
        rom[cursor:cursor+12] = struct.pack('<3I', *row)
        cursor += 12
    a = ArmProgram()
    a.literal(13, 0x03007E00)
    a.call(0x080637C4)
    a.literal(4, descriptors_address)
    a.literal(5, 0x02000000)
    a.literal(6, len(rows))
    case_loop = len(a.words)
    a.emit(0xE5947000)
    a.literal(8, 0x100)
    a.literal(9, ENTITY)
    copy_loop = len(a.words)
    a.emit(0xE4970004)
    a.emit(0xE4890004)
    a.emit(0xE2588001)
    a.branch(copy_loop, 1)
    a.literal(0, ENTITY)
    a.literal(1, 0)
    a.emit(0xE5942004)
    a.emit(0xE5943008)
    a.call(0x08038464)
    a.emit(0xE4850004)
    a.emit(0xE1A01000) # r1 = gain
    a.literal(0, ENTITY)
    a.call(0x08049988)
    a.copy_words(ENTITY+0x108, 6)
    a.copy_words(ENTITY+0xB8, 1)
    a.emit(0xE284400C)
    a.emit(0xE2566001)
    a.branch(case_loop, 1)
    a.literal(0, MAGIC)
    a.emit(0xE5850000)
    a.emit(0xEAFFFFFE)
    program = a.finish()
    rom[BOOT:BOOT+len(program)] = program
    struct.pack_into('<I', rom, 0, 0xEA000000 | ((BOOT-8)>>2))
    with tempfile.TemporaryDirectory(prefix='sc3-tec-probe-') as path:
        probe = RuntimeProbe(ROOT/'godot/native/bin/mgba_libretro.dylib', Path(path))
        try:
            output = probe.read_results(bytes(rom), len(rows)*32+4, frames=120)
        finally:
            probe.close()
    assert struct.unpack_from('<I', output, len(rows)*32)[0] == MAGIC, 'Original TEC routines did not return'
    for index, row in enumerate(rows):
        block = output[index*32:index*32+32]
        row['observed_gain_hundredths'] = struct.unpack_from('<I', block)[0]
        row['observed_tec_hundredths'] = struct.unpack_from('<H', block, 16)[0]
        row['observed_counter_byte_B8'] = block[28]
        row['observed_bonus_byte_BA'] = block[30]
        row['expected_accumulated'] = min(25500, row['tec_hundredths']+row['observed_gain_hundredths'])
        row['pass_accumulator'] = row['observed_tec_hundredths'] == row['expected_accumulated']
    checks = [all(r['pass_accumulator'] for r in rows), all(r['observed_gain_hundredths']==0 for r in rows if r['damage']<2 or r['flags']&0x8000 or r['weapon_id']==246)]
    report = dict(source_sc3_sha256=hashlib.sha256(source).hexdigest(), result='PASS' if all(checks) else 'FAIL', cases=rows,
        evidence={name: dict(address=hex(0x08000000+start), end_exclusive=hex(0x08000000+end), raw_hex=source[start:end].hex()) for name,start,end in [
            ('tec_getter',0x18840,0x1885C),('tec_setter',0x17F2C,0x17F64),('battle_gain',0x38464,0x38620),
            ('battle_accumulator',0x34B74,0x34BD8),('award_wrapper',0x31344,0x31360),('battle_commit',0x5F9C6,0x5F9DC),
            ('battle_load',0x3EE84,0x3EE94)]},
        interpretation=['Persistent TEC is an unsigned byte at SC3 weapon+7; setter clamps0..255.',
            'Battle stores TEC in hundredths at entity+0x114+equipped-slot*0x18; accumulator caps25500.',
            'Source calculator depends on attack table multiplier, confirmation mode, damage>1, relative levels, bonuses, quality and effect28.',
            'Original battle commit truncates battleTEC/100 before writing persistent TEC; do not grant one TEC per frame or durability decrement.',
            'No SC2 event mapping or production growth hook is enabled by this probe.'])
    (ROOT/'analysis/sc3_tec_runtime_verification.json').write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n')
    print('SC3_TEC_RUNTIME_'+report['result'], 'cases='+str(len(rows)))
    for row in rows: print(row)
    if not all(checks): raise SystemExit(1)

if __name__=='__main__': main()
