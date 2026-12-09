#!/usr/bin/env python3
"""Build an UNINSTALLED native-command HP conversion candidate for SC2.

ID29 occupies an existing blank 64-byte data slot. New bounded dispatch tables
preserve all 25 original entries; the normal SC2 command caller still performs
the cost deduction. There is no host mailbox, ROM metadata, or CPU injection.
Only manifests/evidence are written. --probe runs isolated mGBA bootstraps.
"""
from __future__ import annotations

import argparse
import json
import struct
from pathlib import Path

from build_sc3_skill_hooks import compile_text, thumb_veneer, thumb_trampoline
from extract_sc2_database import ROOT, load_rom, ART_TABLE_OFFSET, ART_STRIDE
from extract_sc3_skill_actions import ArmProgram, ROM_BASE, BOOT, runtime_execute, sha

BASE = 0x01FC0000
SC2_SHA = "eddcaaf0709ffe0228bbf9b74547fca83dac39bea8b68799ff3335912ca6746b"


def assembly(base):
    absolute = ROM_BASE + base
    return f""".syntax unified
.cpu arm7tdmi
.arm
.text
.org 0x200
.global hp_init
hp_init:
    ldmia sp!, {{r3}}
    stmdb sp!, {{r4-r6,lr}}
    mov r4,r2
    mov r0,r4
    mov r1,#0
    ldr ip,=0x0803a099
    mov lr,pc
    bx ip
    mov r0,#0
    strb r0,[r4,#2]
    ldr r0,[r4,#8]
    bic r0,r0,#12
    orr r0,r0,#0x8000
    orr r0,r0,#0x40
    str r0,[r4,#8]
    ldmia sp!, {{r4-r6,lr}}
    ldr ip,=0x08042883
    bx ip
.ltorg
.org 0x300
.global hp_update
hp_update:
    ldmia sp!, {{r3}}
    stmdb sp!, {{r0-r3,r5-r7,lr}}
    mov r7,r5
    ldrb r4,[r7,#2]
    cmp r4,#1
    bne hp_advance
    mov r0,r7
    bl heal_once
hp_advance:
    cmp r4,#3
    movhs r4,#0
    addlo r4,r4,#1
    strb r4,[r7,#2]
    ldmia sp!, {{r0-r3,r5-r7,lr}}
    ldr ip,=0x08042a65
    bx ip
.ltorg
.org 0x400
.global hp_gate
hp_gate:
    ldmia sp!, {{r3}}
    stmdb sp!, {{r0-r4,lr}}
    mov r4,r0
    add r1,r4,#0x100
    ldrh r1,[r1,#6]
    cmp r1,#29
    bne gate_original
    bl hp_preconditions
    cmp r0,#1
    beq gate_original
    ldmia sp!, {{r0-r4,lr}}
    mvn r0,#0
    bx lr
gate_original:
    ldmia sp!, {{r0-r4,lr}}
    ldr ip,=0x{absolute + 0x900 + 1:08x}
    bx ip
.ltorg
.org 0x500
.global hp_preconditions
hp_preconditions:
    /* r0=actor. This extra gate runs only inside original Special eligibility.
       It is not an authorization to call arbitrary battle functions. */
    ldr r1,=0x030066d8
    ldr r1,[r1]
    ldr r2,=0x03000000
    cmp r1,r2
    bne hp_reject
    ldr r2,=0x55c
    add r2,r1,r2
    cmp r0,r2
    bne hp_reject
    ldrb r2,[r1,#9]
    cmp r2,#2
    bne hp_reject
    ldr r1,[r0,#8]
    tst r1,#0x20000000
    bne hp_reject
    ldr r1,[r0,#0xa0]
    cmp r1,#0
    ble hp_reject
    ldr r2,[r0,#0xa4]
    cmp r1,r2
    bge hp_reject
    ldrb r1,[r0,#0x117]
    cmp r1,#2
    bhi hp_reject
    add r1,r1,r1,lsl #1
    add r1,r0,r1,lsl #3
    ldrh r1,[r1,#0xb4]
    cmp r1,#200
    bhs hp_reject
    mov r0,#1
    bx lr
hp_reject:
    mov r0,#0
    bx lr
.ltorg
.org 0x600
.global heal_once
heal_once:
    stmdb sp!, {{r4,lr}}
    mov r4,r0
    ldr r0,[r4,#0xa4]
    add r0,r0,r0,lsl #2
    mov r0,r0,lsl #3
    bl divide100
    rsb r1,r0,#0
    mov r0,r4
    ldr ip,=0x0803609d
    mov lr,pc
    bx ip
    ldmia sp!, {{r4,lr}}
    bx lr
divide100:
    mov r1,#0
    mov r2,#0
    mov r3,#32
divide_bit:
    movs r0,r0,lsl #1
    adc r1,r1,r1
    cmp r1,#100
    subhs r1,r1,#100
    adc r2,r2,r2
    subs r3,r3,#1
    bne divide_bit
    mov r0,r2
    bx lr
.ltorg
"""


def build(original, font, base=BASE):
    if sha(original) != SC2_SHA:
        raise ValueError("This candidate only supports the audited supplied SC2 SHA")
    assert base % 4 == 0 and len(original) <= base < 0x1FE0000
    data, symbols = compile_text(assembly(base))
    data = bytearray(data)
    data.extend(bytes(0xA00 - len(data)))
    start_table = list(struct.unpack_from("<25I", original, 0x42758)) + [0x08042882] * 4 + [ROM_BASE + base + 0x100]
    update_table = list(struct.unpack_from("<25I", original, 0x42938)) + [0x08042A64] * 4 + [ROM_BASE + base + 0x120]
    struct.pack_into("<30I", data, 0, *start_table)
    struct.pack_into("<30I", data, 0x80, *update_table)
    data[0x100:0x10C] = thumb_veneer(ROM_BASE + base + symbols["hp_init"])
    data[0x120:0x12C] = thumb_veneer(ROM_BASE + base + symbols["hp_update"])
    original_gate = original[0x3C784:0x3C790]
    assert original_gate.hex() == "f0b5051c8b21490068180078"
    trampoline = thumb_trampoline(original_gate, 0x0803C790, ROM_BASE + base + 0x900)
    data[0x900:0x900 + len(trampoline)] = trampoline
    writes = []

    def write(offset, replacement, name):
        writes.append({"kind": "hp_conversion_candidate", "name": name, "offset": offset,
                       "before": original[offset:offset + len(replacement)].hex(), "after": replacement.hex()})

    assert original[0x42742:0x42744] == b"\x18\x2b"
    assert original[0x42924:0x42926] == b"\x18\x2a"
    write(0x42742, b"\x1d\x2b", "init_dispatch_bound")
    write(0x42924, b"\x1d\x2a", "update_dispatch_bound")
    write(0x42754, struct.pack("<I", ROM_BASE + base), "init_dispatch_table")
    write(0x42934, struct.pack("<I", ROM_BASE + base + 0x80), "update_dispatch_table")
    write(0x3C784, thumb_veneer(ROM_BASE + base + symbols["hp_gate"]), "special_eligibility")
    record_at = ART_TABLE_OFFSET + 29 * ART_STRIDE
    expected_blank = bytes.fromhex("000000000000000000000000000000000000001fffffff0004000000000000000000000000000000000000000000000000000000000000000000000000000000")
    assert original[record_at:record_at + ART_STRIDE] == expected_blank
    record = bytearray(expected_blank)
    name = next(value for value in font["names"]["arts"] if value["sc3_id"] == 43)
    record[:18] = bytes.fromhex(name["encoded_hex"])
    record[0x12] = 8
    record[0x17] = 20
    write(record_at, bytes(record), "blank_slot29_hp_conversion")
    native_weapon_art29 = [i for i in range(212) if original[0x499D98 + i * 0x50 + 0x26] == 29]
    assert not native_weapon_art29
    return {"schema_version": 1, "status": "candidate: isolated function probes; real battle gate and rendering required before install",
            "base_sha256": SC2_SHA, "source_sc3_id": 43, "target_sc2_id": 29,
            "append_base": base, "append_bytes": len(data), "append_hex": data.hex(), "append_sha256": sha(data),
            "writes": writes, "symbols": {k: ROM_BASE + base + v for k, v in symbols.items() if not k.startswith("$")},
            "preserved": ["original ID0..24 dispatch entries", "ID25..28 default dispatch branches", "native command input and DUR deduction",
                          "story/map/script/player plot state"],
            "slot_audit": {"record_count": 30, "original_record29_hex": expected_blank.hex(),
                           "static_weapon_default29_references": native_weapon_art29,
                           "getter": "08054174/188/1D8 use (u8 ID)*64; slot29 stays inside original30-record table",
                           "limit": "No original static weapon uses29 and no original dispatcher handles29. Dynamic event grants still need full event-reference audit."},
            "limits": ["requires existing audited SC3 font extension for exact name glyphs", "native graphics adaptation uses stand animation; SC3 effect graphic not transplanted",
                       "native accessory discount remains SC2 semantics", "only exposes skill after a legitimate companion weapon receives SC3 art43",
                       "not installed by this generator; no user ROM or SRAM changed"]}


def probe(original, manifest, core):
    image = bytearray(original)
    image.extend(bytes(0x2000000 - len(image)))
    base = manifest["append_base"]
    image[base:base + manifest["append_bytes"]] = bytes.fromhex(manifest["append_hex"])
    for change in manifest["writes"]:
        at = change["offset"]
        after = bytes.fromhex(change["after"])
        image[at:at + len(after)] = after
    code = ArmProgram()
    code.literal(13, 0x03007F00)
    def store(address, value):
        code.literal(0, value)
        code.literal(1, address)
        code.store(0, 1)
    def call(address, *values):
        for register, value in enumerate(values):
            code.literal(register, value)
        code.call(address)
    # Original setter's non-player branch avoids any incomplete UI state; these
    # are numerical function tests and explicitly not a live battle test.
    store(0x030066D8, 0x02020000)
    store(0x030066F0, ROM_BASE + ART_TABLE_OFFSET)
    cases = []
    for index, (hp, maximum) in enumerate([(100, 501), (450, 501), (500, 500)]):
        actor = 0x02001000 + index * 0x400
        data = bytearray(0x400)
        data[2] = 1
        struct.pack_into("<II", data, 0xA0, hp, maximum)
        source = BOOT + 0x8000 + index * 0x400
        image[source:source + len(data)] = data
        code.copy(ROM_BASE + source, actor, len(data))
        call(manifest["symbols"]["heal_once"], actor)
        cases.append({"input_hp": hp, "max_hp": maximum, "actor": actor})
    for index, native_id in enumerate([0, 24, 25, 26, 27, 28, 29]):
        call(0x080541D9, native_id)
        store_address = 0x02000040 + index * 4
        code.literal(1, store_address)
        code.store(0, 1)
    # Test the actual candidate precondition function separately from the
    # original gate, which needs initialized actors/queues from a real battle.
    actor = 0x0300055C
    store(0x030066D8, 0x03000000)
    store(0x03000008, 0x00000201)
    for address, value in [(actor + 8, 0), (actor + 0xA0, 100), (actor + 0xA4, 501),
                           (actor + 0xB4, 0), (actor + 0x114, 0)]:
        store(address, value)
    preconditions = []
    for label, address, value in [("eligible", actor + 0xA0, 100), ("full_hp", actor + 0xA0, 501),
                                  ("dead", actor + 0xA0, 0), ("empty_weapon", actor + 0xB4, 255)]:
        store(address, value)
        if label == "empty_weapon":
            store(actor + 0xA0, 100)
        call(manifest["symbols"]["hp_preconditions"], actor)
        code.literal(1, 0x02000080 + len(preconditions) * 4)
        code.store(0, 1)
        preconditions.append(label)
    raw = runtime_execute(image, code.finish(), core)
    for case in cases:
        case["hp_after"] = struct.unpack_from("<I", raw, case["actor"] - 0x02000000 + 0xA0)[0]
        assert case["hp_after"] == min(case["max_hp"], case["input_hp"] + case["max_hp"] * 40 // 100)
    costs = list(struct.unpack_from("<7I", raw, 0x40))
    assert costs == [6, 100, 20, 0, 0, 0, 20]
    actual = list(struct.unpack_from("<4I", raw, 0x80))
    assert actual == [1, 0, 0, 0]
    return {"result": "PASS", "method": "isolated mGBA ARM bootstrap executes candidate heal through original SC2 HP setter and original native cost getter",
            "healing_cases": cases, "original_cost_getter": costs, "gate_cases": dict(zip(preconditions, actual)),
            "live_battle": False, "no_user_files_written": True}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--rom", type=Path, default=ROOT / ".tools/sc2-original.gba")
    parser.add_argument("--font", type=Path, default=ROOT / "analysis/sc2_font_extension.json")
    parser.add_argument("--out", type=Path, default=ROOT / "analysis/sc3_hp_conversion_hook.json")
    parser.add_argument("--append-base", type=lambda text: int(text, 0), default=BASE)
    parser.add_argument("--probe", action="store_true")
    args = parser.parse_args()
    original = load_rom(args.rom)
    manifest = build(original, json.loads(args.font.read_text()), args.append_base)
    if args.probe:
        manifest["isolated_probe"] = probe(original, manifest, ROOT / "godot/native/bin/mgba_libretro.dylib")
    args.out.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n")
    print(f"SC3_HP_CONVERSION_CANDIDATE bytes={manifest['append_bytes']} writes={len(manifest['writes'])} installed=false probe={manifest.get('isolated_probe', {}).get('result', 'not run')}")


if __name__ == "__main__":
    main()
