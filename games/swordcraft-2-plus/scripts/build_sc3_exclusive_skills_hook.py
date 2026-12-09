#!/usr/bin/env python3
"""Build the verified first block of SC3-exclusive buff skills for SC2.

SC3 art 37 (defense up) and art 38 (attack up) occupy the two remaining blank
native art records, 26 and 27. They start through the normal SC2 R/B command
path. A bounded damage-stage hook applies the original SC3 multiplier to normal
weapon damage dealt or received by the verified active player.

This is an incremental manifest over the installed font and art42/43 resource
skill blobs. It never writes the supplied ROM or save files.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import struct
from pathlib import Path

from build_sc3_skill_hooks import compile_text, thumb_trampoline, thumb_veneer
from extract_sc2_database import ART_STRIDE, ART_TABLE_OFFSET, ROOT, load_rom
from extract_sc3_skill_actions import ROM_BASE, sha

SOURCE_IDS = (37, 38)
TARGET_IDS = (26, 27)
NAMES = {37: "防御强化", 38: "攻击强化"}
COST = 15
STATE_MAGIC = 0x3242  # "B2" marker in the two-byte actor state header.
STATE_TICKS = 1200
STATE_OFFSET = 0x110
ART_NAMES = ROOT / "analysis/sc2_font_extension.json"
RESOURCE_MANIFEST = ROOT / "analysis/sc3_resource_skills_hook.json"


def assembly(base: int, resource_base: int) -> str:
    absolute = ROM_BASE + base
    return f""".syntax unified
.cpu arm7tdmi
.arm
.text
.org 0x200
.global buff_init
buff_init:
    ldmia sp!, {{r3}}
    stmdb sp!, {{r4-r6,lr}}
    mov r4,r2
    mov r0,r4
    mov r1,#0
    ldr ip,=0x0803a099
    mov lr,pc
    bx ip
    mov r0,r4
    bl activate_status
    b buff_init_cleanup
.ltorg
buff_init_cleanup:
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
.global buff_update
buff_update:
    ldmia sp!, {{r3}}
    stmdb sp!, {{r0-r3,r5-r7,lr}}
    mov r7,r5
    mov r0,r7
    bl expire_status
    ldrb r4,[r7,#2]
    cmp r4,#3
    movhs r4,#0
    addlo r4,r4,#1
    strb r4,[r7,#2]
    ldmia sp!, {{r0-r3,r5-r7,lr}}
    ldr ip,=0x08042a65
    bx ip
.ltorg
.org 0x400
.global damage_stage_wrapper
damage_stage_wrapper:
    ldmia sp!, {{r3}}
    stmdb sp!, {{r0-r5,r7-r12,lr}}
    mov r0,r7
    bl lookup_status
    mov r2,r0
    mov r1,r6
    mov r0,r7
    bl apply_damage_status
    mov r6,r0
    mov r0,r8
    bl lookup_status
    mov r2,r0
    mov r1,r6
    mov r0,r8
    bl apply_damage_status
    mov r6,r0
    ldmia sp!, {{r0-r5,r7-r12,lr}}
    ldr ip,=0x{absolute + 0x700 + 1:08x}
    bx ip
.ltorg
.org 0x500
.global lookup_status
lookup_status:
    stmdb sp!, {{r4,lr}}
    mov r4,r0
    ldr r1,=0x030066d8
    ldr r1,[r1]
    cmp r1,#0
    beq lookup_none
    ldr r2,=0x55c
    add r2,r1,r2
    cmp r4,r2
    bne lookup_none
    ldrb r2,[r1,#9]
    cmp r2,#2
    bne lookup_none
    ldr r3,=0x110
    ldrh r2,[r4,r3]
    ldr r3,=0x3242
    cmp r2,r3
    bne lookup_none
    ldrb r0,[r4,#0x112]
    cmp r0,#1
    blo lookup_clear
    cmp r0,#2
    bhi lookup_clear
    ldrh r2,[r1,#4]
    ldr r3,=0x114
    ldrh r3,[r4,r3]
    sub r2,r2,r3
    ldr r3,=0xffff
    and r2,r2,r3
    ldr r3,=1200
    cmp r2,r3
    bhs lookup_clear
    ldmia sp!, {{r4,lr}}
    bx lr
lookup_clear:
    mov r1,#0
    str r1,[r4,#0x110]
    ldr r2,=0x114
    strh r1,[r4,r2]
lookup_none:
    mov r0,#0
    ldmia sp!, {{r4,lr}}
    bx lr
.ltorg
.org 0x600
.global expire_status
expire_status:
    stmdb sp!, {{r4,lr}}
    mov r4,r0
    bl lookup_status
    add r0,r0,#0
    ldmia sp!, {{r4,lr}}
    bx lr
.ltorg
.org 0x680
.global apply_damage_status
apply_damage_status:
    /* r2=status, r1=damage. Preserve SC3's signed normalization for /2. */
    cmp r2,#1
    beq apply_damage_double
    cmp r2,#2
    beq apply_damage_half
    mov r0,r1
    bx lr
apply_damage_double:
    mov r0,r1,lsl #1
    bx lr
apply_damage_half:
    mov r0,r1,lsr #31
    add r0,r1,r0
    mov r0,r0,asr #1
    bx lr
.ltorg
.org 0x800
.global activate_status
activate_status:
    stmdb sp!, {{r4-r6,lr}}
    mov r4,r0
    /* The generic SC2 art handler still owns the native animation/cost path.
       Store state only when the dispatch actor is the gated battle player. */
    ldr r1,=0x030066d8
    ldr r1,[r1]
    cmp r1,#0
    beq activate_reject
    ldr r2,=0x55c
    add r2,r1,r2
    cmp r4,r2
    bne activate_reject
    ldrb r2,[r1,#9]
    cmp r2,#2
    bne activate_reject
    ldr r1,[r4,#8]
    tst r1,#0x20000000
    bne activate_reject
    ldr r1,[r4,#0xa0]
    cmp r1,#0
    ble activate_reject
    ldr r2,=0x106
    ldrh r0,[r4,r2]
    cmp r0,#26
    moveq r2,#2
    beq activate_store
    cmp r0,#27
    moveq r2,#1
    bne activate_reject
activate_store:
    ldr r0,=0x3242
    strb r2,[r4,#0x112]
    ldr r2,=0x110
    strh r0,[r4,r2]
    mov r0,#0
    strb r0,[r4,#0x113]
    ldr r0,=0x030066d8
    ldr r0,[r0]
    ldrh r0,[r0,#4]
    ldr r2,=0x114
    strh r0,[r4,r2]
    mov r0,#1
    ldmia sp!, {{r4-r6,lr}}
    bx lr
activate_reject:
    mov r0,#0
    ldmia sp!, {{r4-r6,lr}}
    bx lr
.ltorg
.org 0x900
.global buff_gate
buff_gate:
    ldmia sp!, {{r3}}
    stmdb sp!, {{r0-r4,lr}}
    mov r4,r0
    ldr r1,=0x106
    ldrh r1,[r4,r1]
    cmp r1,#26
    beq buff_gate_own
    cmp r1,#27
    beq buff_gate_own
    cmp r1,#28
    beq buff_gate_dur
    cmp r1,#29
    beq buff_gate_hp
    b buff_gate_original
buff_gate_own:
    mov r0,r4
    bl buff_preconditions
    b buff_gate_result
buff_gate_dur:
    mov r0,r4
    ldr ip,=0x{ROM_BASE + resource_base + 0xa00 + 1:08x}
    mov lr,pc
    bx ip
    b buff_gate_result
buff_gate_hp:
    mov r0,r4
    ldr ip,=0x{ROM_BASE + resource_base + 0x500 + 1:08x}
    mov lr,pc
    bx ip
buff_gate_result:
    cmp r0,#1
    beq buff_gate_accept
    ldmia sp!, {{r0-r4,lr}}
    mvn r0,#0
    bx lr
buff_gate_accept:
    ldmia sp!, {{r0-r4,lr}}
    mov r0,#0
    bx lr
buff_gate_original:
    ldmia sp!, {{r0-r4,lr}}
    ldr ip,=0x{ROM_BASE + resource_base + 0x900 + 1:08x}
    bx ip
.ltorg
.org 0xa00
.global buff_preconditions
buff_preconditions:
    ldr r1,=0x030066d8
    ldr r1,[r1]
    ldr r2,=0x03000000
    cmp r1,r2
    bne buff_reject
    ldr r2,=0x55c
    add r2,r1,r2
    cmp r0,r2
    bne buff_reject
    ldrb r2,[r1,#9]
    cmp r2,#2
    bne buff_reject
    ldr r1,[r0,#8]
    tst r1,#0x20000000
    bne buff_reject
    ldr r1,[r0,#0xa0]
    cmp r1,#0
    ble buff_reject
    ldrb r1,[r0,#0x117]
    cmp r1,#2
    bhi buff_reject
    add r1,r1,r1,lsl #1
    add r1,r0,r1,lsl #3
    ldrh r2,[r1,#0xb4]
    cmp r2,#200
    bhs buff_reject
    ldr r2,[r1,#0xb8]
    cmp r2,#0
    beq buff_reject
    mov r0,#1
    bx lr
buff_reject:
    mov r0,#0
    bx lr
.ltorg
"""


def _translated_name(font: dict, art_id: int) -> bytes:
    row = next(value for value in font["names"]["arts"] if int(value["sc3_id"]) == art_id)
    return bytes.fromhex(row["encoded_hex"])


def build(original: bytes, font: dict, resource: dict, base: int | None = None) -> dict:
    if sha(original) != resource["base_sha256"]:
        raise ValueError("The audited SC2 source ROM hash does not match")
    if int(resource["append_base"]) + int(resource["append_bytes"]) != int(font["append_base"]) + int(font["append_bytes"]) + int(resource["append_bytes"]):
        raise ValueError("Resource-skill blob is not the immediate child of the font extension")
    if base is None:
        base = int(resource["append_base"]) + int(resource["append_bytes"])
    if base % 4 or int(resource["append_base"]) + int(resource["append_bytes"]) != base:
        raise ValueError("Exclusive-skill blob must append immediately after resource skills")

    resource_blob = bytes.fromhex(resource["append_hex"])
    parent = bytearray(original)
    parent.extend(bytes(int(font["append_base"]) - len(parent)))
    parent.extend(bytes.fromhex(font["append_hex"]))
    parent.extend(resource_blob)
    for change in list(font["writes"]) + list(resource["writes"]):
        at = int(change["offset"])
        before = bytes.fromhex(change["before"])
        after = bytes.fromhex(change["after"])
        if parent[at:at + len(before)] != before:
            raise ValueError(f"Parent write precondition differs at {at:#x}")
        parent[at:at + len(after)] = after

    data, symbols = compile_text(assembly(base, int(resource["append_base"])))
    data = bytearray(data)
    data.extend(bytes(0xE00 - len(data)))

    init_table = list(struct.unpack_from("<30I", resource_blob, 0))
    update_table = list(struct.unpack_from("<30I", resource_blob, 0x80))
    assert init_table[28] == ROM_BASE + int(resource["append_base"]) + 0x100
    assert update_table[28] == ROM_BASE + int(resource["append_base"]) + 0x140
    for native_id in TARGET_IDS:
        init_table[native_id] = ROM_BASE + base + 0x100
        update_table[native_id] = ROM_BASE + base + 0x120
    struct.pack_into("<30I", data, 0, *init_table)
    struct.pack_into("<30I", data, 0x80, *update_table)
    data[0x100:0x10C] = thumb_veneer(ROM_BASE + base + symbols["buff_init"])
    data[0x120:0x12C] = thumb_veneer(ROM_BASE + base + symbols["buff_update"])
    data[0x140:0x14C] = thumb_veneer(ROM_BASE + base + symbols["damage_stage_wrapper"])
    data[0x160:0x16C] = thumb_veneer(ROM_BASE + base + symbols["buff_gate"])

    original_damage = original[0x37C84:0x37C90]
    expected_damage = "5446a179012008408a460028"
    if original_damage.hex() != expected_damage:
        raise ValueError("Normal damage-stage prologue differs from the audited ROM")
    moved = thumb_trampoline(original_damage, ROM_BASE + 0x37C90, ROM_BASE + base + 0x700)
    data[0x700:0x700 + len(moved)] = moved

    def write(offset: int, after: bytes, name: str) -> dict:
        return {
            "kind": "exclusive_skill_hook",
            "name": name,
            "offset": offset,
            "before": bytes(parent[offset:offset + len(after)]).hex(),
            "after": after.hex(),
        }

    writes = [
        write(0x42754, struct.pack("<I", ROM_BASE + base), "init_dispatch_table"),
        write(0x42934, struct.pack("<I", ROM_BASE + base + 0x80), "update_dispatch_table"),
        write(0x37C84, thumb_veneer(ROM_BASE + base + symbols["damage_stage_wrapper"]), "normal_damage_stage"),
        write(0x3C784, thumb_veneer(ROM_BASE + base + symbols["buff_gate"]), "special_eligibility"),
    ]
    blank = bytes.fromhex(
        "000000000000000000000000000000000000001fffffff0004000000000000000000000000000000000000000000000000000000000000000000000000000000"
    )
    records = []
    for source_id, native_id in zip(SOURCE_IDS, TARGET_IDS):
        offset = ART_TABLE_OFFSET + native_id * ART_STRIDE
        assert original[offset:offset + ART_STRIDE] == blank
        record = bytearray(blank)
        record[:18] = _translated_name(font, source_id)
        record[0x12] = 8
        record[0x17] = COST
        writes.append(write(offset, bytes(record), f"blank_slot{native_id}_sc3_{source_id}"))
        records.append({
            "source_sc3_id": source_id,
            "target_sc2_id": native_id,
            "name": NAMES[source_id],
            "dur_cost": COST,
            "effect": "normal weapon damage dealt and received multiplied by 2" if source_id == 38
                      else "normal weapon damage dealt and received divided by 2",
            "state": {"actor_offset": STATE_OFFSET, "magic": STATE_MAGIC, "ticks": STATE_TICKS},
        })

    verified = {
        "parent_resource_manifest_sha256": hashlib.sha256(RESOURCE_MANIFEST.read_bytes()).hexdigest(),
        "resource_blob_sha256": resource["append_sha256"],
        "native_dispatch_ids": list(range(30)),
        "blank_art_records": [26, 27],
        "original_normal_damage_prologue": original_damage.hex(),
    }
    return {
        "schema_version": 1,
        "status": "production candidate; install over the font + resource-skill blobs",
        "base_sha256": sha(original),
        "source_sc3_ids": list(SOURCE_IDS),
        "target_sc2_ids": list(TARGET_IDS),
        "append_base": base,
        "append_bytes": len(data),
        "append_hex": data.hex(),
        "append_sha256": sha(bytes(data)),
        "writes": writes,
        "symbols": {key: ROM_BASE + base + value for key, value in symbols.items() if not key.startswith("$")},
        "skills": records,
        "state_lifetime": {
            "ticks": STATE_TICKS,
            "clock": "battle context +0x04",
            "replacement": "another supported buff replaces the current status, matching SC3's single temporary-status byte",
            "expiration": "checked at art update and damage-stage; actor bytes +0xD0..+0xDF are cleared on expiry or invalid player/battle identity",
        },
        "preserved": [
            "original art IDs 0..25 and resource skills 28/29",
            "native R/B command selection, eligibility, cost and art cleanup",
            "enemy actors are unchanged because state lookup compares the exact active player actor",
            "story, maps, event scripts, weapons and save format are not changed",
        ],
        "limits": [
            "37/38 only; SC3 35, 36, 39, 40 and 41 remain unimplemented",
            "normal-weapon damage stage only; projectile and non-weapon damage stay neutral as in the SC3 status use site",
            "player state uses audited SC2 actor bytes +0xD0..+0xDF and must remain covered by actor reinitialization and live regression tests",
            "natural story acquisition is not claimed; live tests use an isolated ordinary weapon art fixture",
        ],
        "verification": verified,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--rom", type=Path, default=ROOT / ".tools/sc2-original.gba")
    parser.add_argument("--font", type=Path, default=ART_NAMES)
    parser.add_argument("--resource", type=Path, default=RESOURCE_MANIFEST)
    parser.add_argument("--base", type=lambda value: int(value, 0))
    parser.add_argument("--out", type=Path, default=ROOT / "analysis/sc3_exclusive_skills_hook.json")
    args = parser.parse_args()
    manifest = build(
        load_rom(args.rom),
        json.loads(args.font.read_text(encoding="utf-8")),
        json.loads(args.resource.read_text(encoding="utf-8")),
        args.base,
    )
    args.out.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(
        f"SC3_EXCLUSIVE_SKILLS_CANDIDATE skills={len(manifest['skills'])} "
        f"base={manifest['append_base']:#x} bytes={manifest['append_bytes']} "
        f"writes={len(manifest['writes'])} blob_sha={manifest['append_sha256']} installed=false"
    )


if __name__ == "__main__":
    main()
