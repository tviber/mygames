#!/usr/bin/env python3
"""Generate a separate SC3 resource-skills candidate; never edit the main patch.

Replaces the HP-only candidate as one unit (same five dispatch/gate writes,
slot29 data, plus slot28 data). Do not apply both candidate blobs together.
"""
from __future__ import annotations
import argparse
import json
import struct
from pathlib import Path
from build_sc3_hp_conversion_hook import build as build_hp, assembly as hp_assembly
from build_sc3_skill_hooks import compile_text, thumb_veneer
from extract_sc2_database import ROOT, load_rom, ART_TABLE_OFFSET, ART_STRIDE
from extract_sc3_skill_actions import ROM_BASE, sha


def assembly(base):
    source = hp_assembly(base).replace(
        '    cmp r1,#29\n    bne gate_original\n    bl hp_preconditions',
        '    cmp r1,#28\n    beq gate_dur\n    cmp r1,#29\n    bne gate_original\n    bl hp_preconditions\n    b gate_result\ngate_dur:\n    bl dur_preconditions\ngate_result:')
    return source + r'''
.org 0xa00
.global dur_preconditions
dur_preconditions:
    ldr r1,=0x030066d8
    ldr r1,[r1]
    ldr r2,=0x03000000
    cmp r1,r2
    bne dur_reject
    ldr r2,=0x55c
    add r2,r1,r2
    cmp r0,r2
    bne dur_reject
    ldrb r2,[r1,#9]
    cmp r2,#2
    bne dur_reject
    ldr r1,[r0,#8]
    tst r1,#0x20000000
    bne dur_reject
    ldr r1,[r0,#0xa0]
    cmp r1,#0
    ble dur_reject
    ldrb r1,[r0,#0x117]
    cmp r1,#2
    bhi dur_reject
    add r1,r1,r1,lsl #1
    add r1,r0,r1,lsl #3
    ldrh r2,[r1,#0xb4]
    cmp r2,#200
    bhs dur_reject
    ldr r2,[r1,#0xb8]
    cmp r2,#0
    ble dur_reject
    mov r1,#0
    mov r2,#0
    mov ip,r0
count_regular:
    ldrh r3,[ip,#0xb4]
    cmp r3,#200
    addlo r2,r2,#1
    add ip,ip,#24
    add r1,r1,#1
    cmp r1,#3
    blo count_regular
    cmp r2,#2
    bhs .Lbreak_preconditions
dur_reject:
    mov r0,#0
    bx lr
.ltorg
.org 0xb00
.global dur_update
dur_update:
    ldmia sp!, {r3}
    stmdb sp!, {r0-r3,r5-r7,lr}
    mov r7,r5
    ldrb r4,[r7,#2]
    cmp r4,#2
    bne dur_advance
    /* Transfer + original break are one native update, so a protected break
       cannot duplicate DUR between independently serialized phases. */
    mov r0,r7
    bl dur_preconditions
    cmp r0,#1
    moveq r0,r7
    bne dur_abort
    bl transfer_once
    mov r0,#3
    strb r0,[r7,#2]
    ldrb r1,[r7,#0x117]
    add r1,r1,r1,lsl #1
    add r1,r7,r1,lsl #3
    ldr r1,[r1,#0xb8]
    mov r0,r7
    ldr ip,=0x0803623d
    mov lr,pc
    bx ip
    mov r4,#1
    b dur_return
dur_abort:
    mov r4,#0
    b dur_return
dur_advance:
    cmp r4,#3
    movhs r4,#0
    addlo r4,r4,#1
    strb r4,[r7,#2]
dur_return:
    ldmia sp!, {r0-r3,r5-r7,lr}
    ldr ip,=0x08042a65
    bx ip
.ltorg
.org 0xc00
.global transfer_once
transfer_once:
    stmdb sp!, {r4-r9,lr}
    mov r4,r0
    ldrb r5,[r4,#0x117]
    add r6,r5,r5,lsl #1
    add r6,r4,r6,lsl #3
    ldr r9,[r6,#0xb8]
    mov r7,#0
    mov r8,#0
transfer_count:
    add r0,r8,r8,lsl #1
    add r0,r4,r0,lsl #3
    ldrh r0,[r0,#0xb4]
    cmp r0,#200
    addlo r7,r7,#1
    add r8,r8,#1
    cmp r8,#3
    blo transfer_count
    add r0,r9,#99
    bl divide100
    cmp r7,#3
    moveq r0,r0,lsr #1
    mov r1,#100
    mul r7,r0,r1
    mov r8,#0
transfer_loop:
    cmp r8,r5
    beq transfer_next
    add r0,r8,r8,lsl #1
    add r0,r4,r0,lsl #3
    ldrh r1,[r0,#0xb4]
    cmp r1,#200
    bhs transfer_next
    ldr r1,[r0,#0xb8]
    add r1,r1,r7
    ldr r2,[r0,#0xbc]
    cmp r1,r2
    movgt r1,r2
    str r1,[r0,#0xb8]
transfer_next:
    add r8,r8,#1
    cmp r8,#3
    blo transfer_loop
    ldmia sp!, {r4-r9,lr}
    bx lr
.ltorg
.org 0xd00
.global break_preconditions
break_preconditions:
.Lbreak_preconditions:
    stmdb sp!, {r4,lr}
    mov r4,r0
    ldr r1,=0x03000000
    ldr r2,=0x18be
    ldrb r2,[r1,r2]
    cmp r2,#1
    bhi break_reject
    ldr r2,=0x404
    ldrb r2,[r1,r2]
    cmp r2,#19
    bhi break_reject
    ldr r2,=0x440
    ldrb r2,[r1,r2]
    cmp r2,#19
    bhi break_reject
    ldr r0,=0x1ac
    ldr ip,=0x080252dd
    mov lr,pc
    bx ip
    cmp r0,#1
    beq break_reject
    mov r0,#1
    b break_done
break_reject:
    mov r0,#0
break_done:
    ldmia sp!, {r4,lr}
    bx lr
.ltorg
'''


def build(original, font, base=None):
    if base is None:
        base = (font['append_base'] + font['append_bytes'] + 15) & ~15
    hp = build_hp(original, font, base)
    data, symbols = compile_text(assembly(base))
    blob = bytearray(data)
    blob.extend(bytes(0xe00 - len(blob)))
    # Keep dispatch tables/Thumb veneers and original gate trampoline from the
    # independently checked HP candidate; replace only art28 entries and gate.
    hp_blob = bytes.fromhex(hp['append_hex'])
    blob[:0x200] = hp_blob[:0x200]
    blob[0x900:0x920] = hp_blob[0x900:0x920]
    struct.pack_into('<I', blob, 28 * 4, ROM_BASE + base + 0x100)
    struct.pack_into('<I', blob, 0x80 + 28 * 4, ROM_BASE + base + 0x140)
    blob[0x140:0x14c] = thumb_veneer(ROM_BASE + base + symbols['dur_update'])
    at = ART_TABLE_OFFSET + 28 * ART_STRIDE
    blank = original[at:at + ART_STRIDE]
    assert blank.hex() == hp['slot_audit']['original_record29_hex']
    record = bytearray(blank)
    record[:18] = bytes.fromhex(next(row for row in font['names']['arts'] if row['sc3_id'] == 42)['encoded_hex'])
    record[0x12] = 8
    record[0x17] = 0
    assert not [i for i in range(212) if original[0x499d98 + i * 0x50 + 0x26] == 28]
    hp['writes'].append({'kind':'resource_skills_candidate','name':'blank_slot28_dur_transfer',
                         'offset':at,'before':blank.hex(),'after':record.hex()})
    hp.update({'status':'separate uninstalled combined resource-skills candidate; see live probe report',
               'source_sc3_ids':[42,43], 'target_sc2_ids':[28,29],
               'append_bytes':len(blob),'append_hex':blob.hex(),'append_sha256':sha(blob),
               'symbols':{k:ROM_BASE+base+v for k,v in symbols.items() if not k.startswith('$')},
               'supersedes':{'candidate':'sc3_hp_conversion_hook.json','rule':'Replace the entire HP-only blob and six writes with this blob and seven writes; never stack both.',
                 'hp_blob_at_same_base_sha256':hp['append_sha256'],
                 'same_original_writes':['init_dispatch_bound','update_dispatch_bound','init_dispatch_table','update_dispatch_table','special_eligibility','blank_slot29_hp_conversion'],
                 'added_original_write':'blank_slot28_dur_transfer'},
               'semantics':{'42':'phase2 transfers ceil(selected_fixed100/100) DUR to one recipient or floor(ceil/2) to each of two, clamped, and invokes original DUR setter/break in the same native update; guarded before selection and before applying',
                            '43':'same verified HP-only handler: floor(maxHP*40/100), native cost20, native cleanup'},
               'preserved':['original ID0..24 dispatch','ID25..27 default dispatch','original command input and costs','original DUR break safeguards and animation','story/map/event bytecode'],
               'limits':['candidate only; parent must independently verify and merge','ordinary weapon acquisition/setup fixture must be stated in live tests','protected break sequences/event safeguard reject DUR transfer; phase1 transfer is delayed to phase2 to make transfer and break atomic within one native update','stand animation adaptation; SC3 effects graphics not transplanted']})
    hp.pop('source_sc3_id',None); hp.pop('target_sc2_id',None)
    return hp


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--rom',type=Path,default=ROOT/'.tools/sc2-original.gba')
    p.add_argument('--font',type=Path,default=ROOT/'analysis/sc2_font_extension.json')
    p.add_argument('--base','--append-base',dest='base',type=lambda v:int(v,0))
    p.add_argument('--out',type=Path,default=ROOT/'analysis/sc3_resource_skills_hook.json')
    args=p.parse_args()
    manifest=build(load_rom(args.rom),json.loads(args.font.read_text()),args.base)
    args.out.write_text(json.dumps(manifest,ensure_ascii=False,indent=2)+'\n')
    print(f"SC3_RESOURCE_SKILLS_CANDIDATE base={manifest['append_base']:#x} bytes={manifest['append_bytes']} writes={len(manifest['writes'])} blob_sha={manifest['append_sha256']} installed=false")
if __name__=='__main__': main()
