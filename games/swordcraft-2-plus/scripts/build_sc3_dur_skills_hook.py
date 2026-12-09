#!/usr/bin/env python3
"""Build SC3 art 40/41 attack/defense DUR skills for the native SC2 battle.

The audited SC2 art table contains 30 records followed immediately by unrelated
data.  This child patch relocates the table, appends native slots 30/31, extends
the two dispatch bounds, and routes the original attack/defense DUR calculations
through player-only wrappers.

The input ROM and save files are never written.  This is a candidate generator;
production installation is performed only after the isolated and live battle
verifiers pass.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import struct
from pathlib import Path

from build_sc3_exclusive_skills_hook import (
    STATE_MAGIC,
    STATE_TICKS,
    thumb_trampoline,
    thumb_veneer,
)
from build_sc3_skill_hooks import compile_text
from extract_sc2_database import ART_STRIDE, ART_TABLE_OFFSET, ROOT, load_rom
from extract_sc3_skill_actions import ROM_BASE, sha

SOURCE_IDS = (40, 41)
TARGET_IDS = (30, 31)
NAMES = {40: "保护攻击DUR", 41: "保护防御DUR"}
COST = 15
FONT_MANIFEST = ROOT / "analysis/sc2_font_extension.json"
RESOURCE_MANIFEST = ROOT / "analysis/sc3_resource_skills_hook.json"
PARENT_MANIFEST = ROOT / "analysis/sc3_exclusive_skills_hook.json"
ART_TABLE_POINTER = 0x53D58
ART_TABLE_POINTER_BEFORE = struct.pack("<I", ROM_BASE + ART_TABLE_OFFSET)
ORIGINAL_ATTACK_DUR = bytes.fromhex("f0b5474680b4051c0f1c2878")
ORIGINAL_DEFENSE_DUR = bytes.fromhex("f0b557464e464546e0b481b0")


def assembly(base: int, parent_base: int) -> str:
    absolute = ROM_BASE + base
    parent = ROM_BASE + parent_base
    return f""".syntax unified
.cpu arm7tdmi
.arm
.text
.org 0x200
.global dur_init
dur_init:
    ldmia sp!, {{r3}}
    stmdb sp!, {{r4-r6,lr}}
    mov r4,r2
    mov r0,r4
    mov r1,#0
    ldr ip,=0x0803a099
    mov lr,pc
    bx ip
    mov r0,r4
    bl activate_dur_status
    b dur_init_cleanup
.ltorg
dur_init_cleanup:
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
.global dur_update
dur_update:
    ldmia sp!, {{r3}}
    stmdb sp!, {{r0-r3,r5-r7,lr}}
    mov r7,r5
    mov r0,r7
    bl expire_dur_status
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
.global attack_dur_wrapper
attack_dur_wrapper:
    ldmia sp!, {{r3}}
    stmdb sp!, {{r4-r6,lr}}
    mov r4,r0
    ldr ip,=0x{absolute + 0xb00 + 1:08x}
    mov lr,pc
    bx ip
    mov r5,r0
    mov r0,r4
    bl lookup_dur_status
    cmp r0,#4
    moveq r5,#0
    cmp r0,#5
    moveq r5,r5,lsl #1
    mov r0,r5
    ldmia sp!, {{r4-r6,lr}}
    bx lr
.ltorg
.org 0x500
.global defense_dur_wrapper
defense_dur_wrapper:
    ldmia sp!, {{r3}}
    stmdb sp!, {{r4-r6,lr}}
    mov r4,r1
    ldr ip,=0x{absolute + 0xb20 + 1:08x}
    mov lr,pc
    bx ip
    mov r5,r0
    mov r0,r4
    bl lookup_dur_status
    cmp r0,#5
    moveq r5,#0
    cmp r0,#4
    moveq r5,r5,lsl #1
    mov r0,r5
    ldmia sp!, {{r4-r6,lr}}
    bx lr
.ltorg
.org 0x600
.global lookup_dur_status
lookup_dur_status:
    stmdb sp!, {{r4,lr}}
    mov r4,r0
    ldr r1,=0x030066d8
    ldr r1,[r1]
    cmp r1,#0
    beq lookup_dur_none
    ldr r2,=0x55c
    add r2,r1,r2
    cmp r4,r2
    bne lookup_dur_none
    ldrb r2,[r1,#9]
    cmp r2,#2
    bne lookup_dur_none
    ldr r2,=0x110
    ldrh r2,[r4,r2]
    ldr r3,=0x{STATE_MAGIC:08x}
    cmp r2,r3
    bne lookup_dur_none
    ldrb r0,[r4,#0x112]
    cmp r0,#4
    blo lookup_dur_clear
    cmp r0,#5
    bhi lookup_dur_clear
    ldrh r2,[r1,#4]
    ldr r3,=0x114
    ldrh r3,[r4,r3]
    sub r2,r2,r3
    ldr r3,=0xffff
    and r2,r2,r3
    ldr r3,=1200
    cmp r2,r3
    bhs lookup_dur_clear
    ldmia sp!, {{r4,lr}}
    bx lr
lookup_dur_clear:
    mov r1,#0
    str r1,[r4,#0x110]
    mov r2,#0x114
    strh r1,[r4,r2]
lookup_dur_none:
    mov r0,#0
    ldmia sp!, {{r4,lr}}
    bx lr
.ltorg
.org 0x700
.global expire_dur_status
expire_dur_status:
    stmdb sp!, {{r4,lr}}
    mov r4,r0
    bl lookup_dur_status
    add r0,r0,#0
    ldmia sp!, {{r4,lr}}
    bx lr
.ltorg
.org 0x780
.global activate_dur_status
activate_dur_status:
    stmdb sp!, {{r4-r6,lr}}
    mov r4,r0
    ldr r1,=0x030066d8
    ldr r1,[r1]
    cmp r1,#0
    beq activate_dur_reject
    ldr r2,=0x55c
    add r2,r1,r2
    cmp r4,r2
    bne activate_dur_reject
    ldrb r2,[r1,#9]
    cmp r2,#2
    bne activate_dur_reject
    ldr r1,[r4,#8]
    tst r1,#0x20000000
    bne activate_dur_reject
    ldr r1,[r4,#0xa0]
    cmp r1,#0
    ble activate_dur_reject
    ldr r2,=0x106
    ldrh r0,[r4,r2]
    cmp r0,#30
    moveq r2,#4
    beq activate_dur_store
    cmp r0,#31
    moveq r2,#5
    bne activate_dur_reject
activate_dur_store:
    ldr r0,=0x{STATE_MAGIC:08x}
    strb r2,[r4,#0x112]
    mov r2,#0x110
    strh r0,[r4,r2]
    mov r0,#0
    strb r0,[r4,#0x113]
    ldr r0,=0x030066d8
    ldr r0,[r0]
    ldrh r0,[r0,#4]
    mov r2,#0x114
    strh r0,[r4,r2]
    mov r0,#1
    ldmia sp!, {{r4-r6,lr}}
    bx lr
activate_dur_reject:
    mov r0,#0
    ldmia sp!, {{r4-r6,lr}}
    bx lr
.ltorg
.org 0x900
.global dur_gate
dur_gate:
    ldmia sp!, {{r3}}
    stmdb sp!, {{r0-r4,lr}}
    mov r4,r0
    ldr r1,=0x106
    ldrh r1,[r4,r1]
    cmp r1,#30
    beq dur_gate_own
    cmp r1,#31
    beq dur_gate_own
    ldmia sp!, {{r0-r4,lr}}
    ldr ip,=0x{parent + 0x900 + 1:08x}
    bx ip
dur_gate_own:
    mov r0,r4
    ldr ip,=0x{parent + 0xa00 + 1:08x}
    mov lr,pc
    bx ip
    cmp r0,#1
    beq dur_gate_accept
    ldmia sp!, {{r0-r4,lr}}
    mvn r0,#0
    bx lr
dur_gate_accept:
    ldmia sp!, {{r0-r4,lr}}
    mov r0,#0
    bx lr
.ltorg
"""


def translated_name(font: dict, art_id: int) -> bytes:
    row = next(value for value in font["names"]["arts"] if int(value["sc3_id"]) == art_id)
    return bytes.fromhex(row["encoded_hex"])


def apply_parents(original: bytes, font: dict, resource: dict, parent: dict) -> bytearray:
    image = bytearray(original)
    image.extend(bytes(int(font["append_base"]) - len(image)))
    image.extend(bytes.fromhex(font["append_hex"]))
    image.extend(bytes.fromhex(resource["append_hex"]))
    image.extend(bytes.fromhex(parent["append_hex"]))
    for change in list(font["writes"]) + list(resource["writes"]) + list(parent["writes"]):
        at = int(change["offset"])
        before = bytes.fromhex(change["before"])
        after = bytes.fromhex(change["after"])
        if image[at:at + len(before)] != before:
            raise ValueError(f"Parent write precondition differs at {at:#x}")
        image[at:at + len(after)] = after
    return image


def build(original: bytes, font: dict, resource: dict, parent: dict, base: int | None = None) -> dict:
    if sha(original) != parent["base_sha256"]:
        raise ValueError("The audited SC2 source ROM hash does not match")
    parent_base = int(parent["append_base"])
    if parent_base != int(resource["append_base"]) + int(resource["append_bytes"]):
        raise ValueError("SC3 37/38 blob is not immediately after art42/43")
    if base is None:
        base = parent_base + int(parent["append_bytes"])
    if base != parent_base + int(parent["append_bytes"]) or base % 4:
        raise ValueError("DUR child must append immediately after the SC3 37/38 blob")

    parent_image = apply_parents(original, font, resource, parent)
    code, symbols = compile_text(assembly(base, parent_base))
    data = bytearray(0x1800)
    data[:len(code)] = code

    parent_blob = bytes.fromhex(parent["append_hex"])
    init_table = list(struct.unpack_from("<30I", parent_blob, 0))
    update_table = list(struct.unpack_from("<30I", parent_blob, 0x80))
    init_table.extend([ROM_BASE + base + 0x100] * 2)
    update_table.extend([ROM_BASE + base + 0x120] * 2)
    struct.pack_into("<32I", data, 0, *init_table)
    struct.pack_into("<32I", data, 0x80, *update_table)

    for offset, symbol in [
        (0x100, "dur_init"),
        (0x120, "dur_update"),
        (0x140, "attack_dur_wrapper"),
        (0x160, "defense_dur_wrapper"),
        (0x180, "dur_gate"),
    ]:
        data[offset:offset + 12] = thumb_veneer(ROM_BASE + base + int(symbols[symbol]))

    attack_moved = thumb_trampoline(
        original[0x383C8:0x383D4],
        ROM_BASE + 0x383D4,
        ROM_BASE + base + 0xB00,
    )
    defense_moved = thumb_trampoline(
        original[0x38584:0x38590],
        ROM_BASE + 0x38590,
        ROM_BASE + base + 0xB20,
    )
    data[0xB00:0xB00 + len(attack_moved)] = attack_moved
    data[0xB20:0xB20 + len(defense_moved)] = defense_moved

    art_base = 0x1000
    original_records = parent_image[ART_TABLE_OFFSET:ART_TABLE_OFFSET + 30 * ART_STRIDE]
    data[art_base:art_base + len(original_records)] = original_records
    blank = bytes.fromhex(
        "000000000000000000000000000000000000001fffffff0004000000000000000000000000000000000000000000000000000000000000000000000000000000"
    )
    for index, source_id in enumerate(SOURCE_IDS):
        record = bytearray(blank)
        record[:18] = translated_name(font, source_id)
        record[0x12] = 8
        record[0x17] = COST
        offset = art_base + (30 + index) * ART_STRIDE
        data[offset:offset + ART_STRIDE] = record

    def write(offset: int, after: bytes, name: str) -> dict:
        return {
            "kind": "dur_skill_hook",
            "name": name,
            "offset": offset,
            "before": bytes(parent_image[offset:offset + len(after)]).hex(),
            "after": after.hex(),
        }

    writes = [
        write(0x42742, bytes.fromhex("1f2b"), "init_dispatch_bound"),
        write(0x42924, bytes.fromhex("1f2a"), "update_dispatch_bound"),
        write(0x42754, struct.pack("<I", ROM_BASE + base), "init_dispatch_table"),
        write(0x42934, struct.pack("<I", ROM_BASE + base + 0x80), "update_dispatch_table"),
        write(0x3C784, data[0x180:0x18C], "special_eligibility"),
        write(0x383C8, data[0x140:0x14C], "attack_dur_stage"),
        write(0x38584, data[0x160:0x16C], "defense_dur_stage"),
        write(ART_TABLE_POINTER, struct.pack("<I", ROM_BASE + base + art_base), "art_table_relocation"),
    ]
    if bytes(parent_image[0x383C8:0x383D4]) != ORIGINAL_ATTACK_DUR:
        raise ValueError("Attack DUR prologue differs from the audited ROM")
    if bytes(parent_image[0x38584:0x38590]) != ORIGINAL_DEFENSE_DUR:
        raise ValueError("Defense DUR prologue differs from the audited ROM")
    if bytes(parent_image[ART_TABLE_POINTER:ART_TABLE_POINTER + 4]) != ART_TABLE_POINTER_BEFORE:
        raise ValueError("Native art-table pointer differs from the audited ROM")

    return {
        "schema_version": 1,
        "status": "production candidate; install only after isolated and live native input verification",
        "base_sha256": sha(original),
        "parent_exclusive_manifest_sha256": sha(PARENT_MANIFEST.read_bytes()),
        "parent_exclusive_blob_sha256": parent["append_sha256"],
        "source_sc3_ids": list(SOURCE_IDS),
        "target_sc2_ids": list(TARGET_IDS),
        "append_base": base,
        "append_bytes": len(data),
        "append_hex": bytes(data).hex(),
        "append_sha256": sha(bytes(data)),
        "writes": writes,
        "symbols": {
            key: ROM_BASE + base + value
            for key, value in symbols.items()
            if not key.startswith("$")
        },
        "art_table": {
            "relocated_base": base + art_base,
            "pointer_rom_offset": ART_TABLE_POINTER,
            "records": 32,
            "preserved_records": "0..29 including the installed SC3 26..29 records",
        },
        "skills": [
            {
                "source_sc3_id": source_id,
                "target_sc2_id": target_id,
                "name": NAMES[source_id],
                "dur_cost": COST,
                "effect": (
                    "ordinary attack cost becomes 0; defense cost doubles"
                    if source_id == 40
                    else "defense cost becomes 0; ordinary attack cost doubles"
                ),
                "state": {
                    "actor_offset": 0x110,
                    "magic": STATE_MAGIC,
                    "ticks": STATE_TICKS,
                },
            }
            for source_id, target_id in zip(SOURCE_IDS, TARGET_IDS)
        ],
        "limits": [
            "natural story acquisition is not implemented",
            "the relocated art table preserves all 30 original records and extends the two dispatch bounds to ID31",
            "only ordinary attack/defense DUR calculations are changed; active-art cost remains the native pre-activation cost",
            "bow records and bow action code remain absent",
        ],
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--rom", type=Path, default=ROOT / ".tools/sc2-original.gba")
    parser.add_argument("--font", type=Path, default=FONT_MANIFEST)
    parser.add_argument("--resource", type=Path, default=RESOURCE_MANIFEST)
    parser.add_argument("--parent", type=Path, default=PARENT_MANIFEST)
    parser.add_argument("--base", type=lambda value: int(value, 0))
    parser.add_argument("--out", type=Path, default=ROOT / "analysis/sc3_dur_skills_hook.json")
    args = parser.parse_args()
    manifest = build(
        load_rom(args.rom),
        json.loads(args.font.read_text(encoding="utf-8")),
        json.loads(args.resource.read_text(encoding="utf-8")),
        json.loads(args.parent.read_text(encoding="utf-8")),
        args.base,
    )
    args.out.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(
        f"SC3_DUR_SKILLS_CANDIDATE skills={len(manifest['skills'])} "
        f"base={manifest['append_base']:#x} bytes={manifest['append_bytes']} "
        f"writes={len(manifest['writes'])} blob_sha={manifest['append_sha256']} installed=false"
    )


if __name__ == "__main__":
    raise SystemExit(main())
