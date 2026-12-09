#!/usr/bin/env python3
"""Generate auditable SC2 skill hooks with guest-read-only fusion metadata.

No input ROM is written. This emits a separate candidate manifest for the main
patch builder. Host must own the metadata page, timer, battle gate and sidecar
save lifecycle. Example:
  uv run --with pillow python3 games/swordcraft-2-plus/scripts/build_sc3_skill_hooks.py \
      --state-address 0x09ff0000 --probe
"""
from __future__ import annotations

import argparse
import json
import struct
import subprocess
import tempfile
from pathlib import Path

from extract_sc2_database import ROOT, load_rom
from extract_sc3_skill_actions import ArmProgram, ROM_BASE, BOOT, runtime_execute, sha

MAGIC = 0x46334353  # little-endian 'SC3F'
DEFAULT_BASE = 0x1FD0000
HOOKS = {"attack_dur": (0x383C8, 0x000, 0x600),
         "defense_dur": (0x38584, 0x100, 0x680),
         "normal_damage_stage": (0x37C84, 0x200, 0x700)}


def compile_text(source):
    with tempfile.TemporaryDirectory(prefix="sc3-hook-compile-") as directory:
        assembly = Path(directory) / "hooks.S"
        obj = Path(directory) / "hooks.o"
        assembly.write_text(source)
        subprocess.run(["clang", "--target=armv4t-none-eabi", "-c", str(assembly), "-o", str(obj)], check=True, capture_output=True)
        elf = obj.read_bytes()
    section_offset = struct.unpack_from("<I", elf, 32)[0]
    entry_size, count, names_id = struct.unpack_from("<HHH", elf, 46)
    sections = [struct.unpack_from("<10I", elf, section_offset + i * entry_size) for i in range(count)]
    names_header = sections[names_id]
    names = elf[names_header[4]:names_header[4] + names_header[5]]
    text_header = next(h for h in sections if names[h[0]:].split(b"\0", 1)[0] == b".text")
    text = bytearray(elf[text_header[4]:text_header[4] + text_header[5]])
    text_index = sections.index(text_header)
    symbols = {}
    for section in sections:
        if section[1] != 2:  # SHT_SYMTAB
            continue
        string_header = sections[section[6]]
        strings = elf[string_header[4]:string_header[4] + string_header[5]]
        for at in range(section[4], section[4] + section[5], section[9]):
            name, value, _, _, _, shndx = struct.unpack_from("<IIIBBH", elf, at)
            if shndx == text_index:
                symbols[strings[name:].split(b"\0", 1)[0].decode()] = value
    for header in sections:
        if names[header[0]:].split(b"\0", 1)[0] != b".rel.text":
            continue
        symbol_table = sections[header[6]]
        for at in range(header[4], header[4] + header[5], 8):
            instruction_offset, info = struct.unpack_from("<II", elf, at)
            symbol_id, kind = info >> 8, info & 255
            symbol = struct.unpack_from("<IIIBBH", elf, symbol_table[4] + symbol_id * symbol_table[9])
            if kind != 28 or symbol[5] != text_index:
                raise ValueError("Unresolved nonlocal ARM relocation")
            word = struct.unpack_from("<I", text, instruction_offset)[0]
            delta = symbol[1] - instruction_offset - 8
            struct.pack_into("<I", text, instruction_offset, word & 0xFF000000 | ((delta >> 2) & 0xFFFFFF))
    return bytes(text), symbols


def assembly(state, base):
    # All hook veneers preserve r3. ARM wrappers pop that saved word before
    # touching any arguments, and the original Thumb prologues run in trampolines.
    return f""".syntax unified
.cpu arm7tdmi
.arm
.text
.org 0x000
.global attack_dur_wrapper
attack_dur_wrapper:
    ldmia sp!, {{r3}}
    stmdb sp!, {{r4-r6,lr}}
    mov r4,r0
    ldr ip,=0x{ROM_BASE+base+0x600+1:08x}
    mov lr,pc
    bx ip
    mov r5,r0
    mov r0,r4
    bl lookup_status
    cmp r0,#4
    moveq r5,#0
    cmp r0,#5
    moveq r5,r5,lsl #1
    mov r0,r5
    ldmia sp!, {{r4-r6,lr}}
    bx lr
.ltorg
.org 0x100
.global defense_dur_wrapper
defense_dur_wrapper:
    ldmia sp!, {{r3}}
    stmdb sp!, {{r4-r6,lr}}
    mov r4,r1
    ldr ip,=0x{ROM_BASE+base+0x680+1:08x}
    mov lr,pc
    bx ip
    mov r5,r0
    mov r0,r4
    bl lookup_status
    cmp r0,#5
    moveq r5,#0
    cmp r0,#4
    moveq r5,r5,lsl #1
    mov r0,r5
    ldmia sp!, {{r4-r6,lr}}
    bx lr
.ltorg
.org 0x200
.global normal_damage_stage_wrapper
normal_damage_stage_wrapper:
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
    ldr ip,=0x{ROM_BASE+base+0x700+1:08x}
    bx ip
.ltorg
.org 0x300
.global lookup_status
lookup_status:
    ldr r1,=0x{state:08x}
    ldr r2,[r1]
    ldr r3,=0x{MAGIC:08x}
    cmp r2,r3
    bne lookup_none
    ldr r2,[r1,#4]
    cmp r0,r2
    bne lookup_none
    ldr r2,[r1,#12]
    cmp r2,#0
    beq lookup_none
    ldr r0,[r1,#8]
    cmp r0,#5
    bhi lookup_none
    bx lr
lookup_none:
    mov r0,#0
    bx lr
.ltorg
.org 0x380
.global apply_damage_status
apply_damage_status:
    cmp r2,#1
    moveq r1,r1,lsl #1
    cmp r2,#2
    mov r0,r1,lsr #31
    addeq r1,r1,r0
    moveq r1,r1,asr #1
    mov r0,r1
    bx lr
.org 0x3c0
.global apply_dur_status
apply_dur_status:
    /* r3=0 ordinary attack,1 defense; r2=status,r1=inputDUR. */
    cmp r3,#0
    bne dur_defense
    cmp r2,#4
    moveq r1,#0
    cmp r2,#5
    moveq r1,r1,lsl #1
    b dur_return
dur_defense:
    cmp r2,#5
    moveq r1,#0
    cmp r2,#4
    moveq r1,r1,lsl #1
dur_return:
    mov r0,r1
    bx lr
.org 0x440
.global next_hit_status_value
next_hit_status_value:
    /* Pure value only. Caller must atomically consume source35 state.
       Production hooks deliberately never install status6 without that ack. */
    cmp r2,#6
    moveq r0,r1,lsl #4
    subeq r0,r0,r1
    bxeq lr
    mov r0,r1,lsl #1
    mov r0,r1
    bx lr
.ltorg
.org 0x600
"""


def thumb_veneer(address):
    # push{r3}; ldr r3,[pc,#4]; bx r3; nop; .word ARMaddress
    return struct.pack("<4HI", 0xB408, 0x4B01, 0x4718, 0x46C0, address)


def thumb_trampoline(original, return_address, cpu_address):
    # Copy original 12B, then preserve r3 and jump using r12 (AAPCS scratch).
    # None of these instructions sets flags; needed by the37C90 BEQ continuation.
    end = struct.pack("<6H", 0xB408, 0x4B02, 0x469C, 0xBC08, 0x4760, 0x46C0)
    return original + end + struct.pack("<I", return_address | 1)


def build(rom, state, base):
    if base & 3 or state & 3:
        raise ValueError("ARM code and metadata address must be4-byte aligned")
    if not 0x08000000 <= state <= 0x09FFF000:
        raise ValueError("Metadata must reside in an explicitly configured appended ROM page")
    if state - ROM_BASE < len(rom):
        raise ValueError("Metadata must not overlap original ROM")
    blob, symbols = compile_text(assembly(state, base))
    blob = bytearray(blob)
    blob.extend(bytes(0x800 - len(blob)))
    writes = []
    for name, (at, entry, trampoline) in HOOKS.items():
        original = rom[at:at + 12]
        if len(original) != 12:
            raise ValueError("Truncated original hook")
        # These fixed source-version prologues contain no PC-relative instruction.
        expected = {"attack_dur": "f0b5474680b4051c0f1c2878",
                    "defense_dur": "f0b557464e464546e0b481b0",
                    "normal_damage_stage": "5446a179012008408a460028"}[name]
        assert original.hex() == expected, (name, original.hex())
        moved = thumb_trampoline(original, ROM_BASE + at + 12, ROM_BASE + base + trampoline)
        blob[trampoline:trampoline + len(moved)] = moved
        writes.append({"kind": "skill_hook", "name": name, "offset": at,
                       "before": original.hex(), "after": thumb_veneer(ROM_BASE + base + entry).hex(),
                       "wrapper_offset": base + entry, "trampoline_offset": base + trampoline,
                       "semantics": "preserve original calculation; apply verified SC3 status at stated stage"})
    if base < len(rom) or base + len(blob) > state - ROM_BASE:
        raise ValueError("Appended code overlaps source ROM or metadata")
    return {"schema_version": 1, "base_sha256": sha(rom),
            "status": "candidate generated; install only after host metadata ownership and battle gate are configured",
            "append_base": base, "append_bytes": len(blob), "append_hex": bytes(blob).hex(), "append_sha256": sha(blob),
            "writes": writes, "symbols": {k: ROM_BASE + base + v for k, v in symbols.items() if not k.startswith("$")},
            "metadata": {"cpu_address": state, "rom_offset": state - ROM_BASE, "page_bytes": 4096,
                         "guest_access": "read-only; no ARM store to metadata or game-state page",
                         "fields": {"magic_u32": [0, MAGIC], "active_player_u32": [4, "SC2 battle actor CPU address"],
                                    "temporary_status_u32": [8, "0off,1ATK,2DEF,3speed,4attackDUR,5defenseDUR"],
                                    "remaining_battle_ticks_u32": [12, "host decrements exactly once per active battle tick"],
                                    "source_art_id_u32": [16, "37..41"], "generation_u32": [20, "host sidecar sequence"]},
                         "host_requirements": ["writeonly dedicated configured appended ROMpage", "metadata magic0 when original mode/nonbattle/title/menu/failed actor validation", "copy full page atomically before frame", "timer andstatus held in companion savebundle", "clear on battle end/load/mode switch", "only bind current verified player,never enemy"]},
            "production_effects": {"37": "normal weapon damage/received normal weapon damage /2",
                                   "38": "normal weapon damage/received normal weapon damage *2",
                                   "40": "attackDUR0,defenseDUR*2", "41": "defenseDUR0,attackDUR*2"},
            "audited_unmodified": [{"entry": "0x0003873C", "reason": "SC3 equivalent projectile damage36408 only consumes next-hit status6; source37/38 do not affect that path"},
                                   {"entry": "0x00037B58", "reason": "entry preserved; buff inserted after its action coefficient at37C84"}],
            "pending": ["source35 next-hit consume needs guest-to-host ack before safe installation", "source39 movement hook", "resource42/43 safe battle command queue", "15elemental projectiles and other distinct action handlers"],
            "source_evidence": {"buffs": ["SC3 ROM357A4..357CA", "SC3 ROM35E1C..35E40"],
                                "DUR": ["SC3 ROM36BD0..36BE0", "SC3 ROM36CFE..36D0E"],
                                "timer": "SC3 original39020 returns1200forstatus1..5; audited in sc3_skill_actions.json"},
            "assembly_sha256": sha(assembly(state, base).encode())}


def fixture_rom(rom, calls, state, metadata_status):
    image = bytearray(rom)
    image.extend(bytes(0x2000000 - len(image)))
    arm = ArmProgram()
    arm.literal(13, 0x03007F00)
    # Isolated fake context, not a claim that these pages are free in real game.
    for address, value in [(0x030066D8, 0x02020000), (0x030066E0, 0x02030000),
                           (0x0300646C, 0x02031000), (0x03006474, 0x02032000),
                           (0x030066F8, 0x08499D98), (0x030066F4, 0x08495F18),
                           (0x030066F0, 0x0849E938), (0x020218BC, 0x00050000)]:
        arm.literal(0, value)
        arm.literal(1, address)
        arm.store(0, 1)
    for index in range(2):
        data = bytearray(0x400)
        data[0] = 0 if index == 0 else 4
        data[0x118] = 255
        data[0x117] = 0
        struct.pack_into("<II", data, 0xA0, 2000, 2000)
        for i in range(5):
            struct.pack_into("<h", data, 0x70 + i * 2, 201 if index == 0 else 101)
            struct.pack_into("<h", data, 0x7A + i * 2, 101)
            struct.pack_into("<h", data, 0x84 + i * 2, 101)
        for i in range(3):
            struct.pack_into("<H", data, 0xB4 + i * 24, i)
            struct.pack_into("<II", data, 0xB8 + i * 24, 100000, 100000)
            struct.pack_into("<h", data, 0xC0 + i * 24, 100)
            data[0xC5 + i * 24] = 255
        data[0x12F] = 0
        source = BOOT + 0x8000 + index * 0x400
        image[source:source + 0x400] = data
        arm.copy(ROM_BASE + source, 0x02001000 + index * 0x400, 0x400)
    for index, (address, r0, r1, r2, r3, extra) in enumerate(calls):
        arm.literal(0, r0)
        arm.literal(1, r1)
        arm.literal(2, r2)
        arm.literal(3, r3)
        if extra is not None:
            arm.literal(12, extra)
            arm.words.append(0xE52DC004)  # str r12,[sp,#-4]!
        # Preserve r3 argument (ArmProgram.call usesr3 as target scratch).
        arm.literal(12, address)
        arm.words.extend([0xE28FE000, 0xE12FFF1C])
        if extra is not None:
            arm.words.append(0xE28DD004)
        arm.literal(1, 0x02000100 + index * 4)
        arm.store(0, 1)
    meta_offset = state - ROM_BASE
    struct.pack_into("<6I", image, meta_offset, MAGIC, 0x02001000, metadata_status, 1200, 0, 1)
    return image, arm.finish()


def probe(manifest, rom):
    state = manifest["metadata"]["cpu_address"]
    core = ROOT / "godot/native/bin/mgba_libretro.dylib"
    calls = [(0x080383C9, 0x02001000, 0x02001400, 0, 0, None),
             (0x08038585, 0x02001400, 0x02001000, 0, 0, None),
             (0x08037B59, 0x02001000, 0x02001400, 1, 0, None),
             (0x08037B59, 0x02001400, 0x02001000, 1, 0, None),
             (0x0803873D, 0x02001000, 0x02001400, 1, 1, 1)]
    image, program = fixture_rom(rom, calls, state, 0)
    baseline = runtime_execute(image, program, core)
    original_values = list(struct.unpack_from("<5I", baseline, 0x100))
    results = []
    for status in (0, 1, 2, 4, 5):
        image, program = fixture_rom(rom, calls, state, status)
        at = manifest["append_base"]
        blob = bytes.fromhex(manifest["append_hex"])
        image[at:at + len(blob)] = blob
        for write in manifest["writes"]:
            image[write["offset"]:write["offset"] + 12] = bytes.fromhex(write["after"])
        raw = runtime_execute(image, program, core)
        values = list(struct.unpack_from("<5I", raw, 0x100))
        if status == 0:
            assert values == original_values, ("neutral hooks changed original functions", values, original_values)
        if status == 4:
            assert values[0] == 0 and values[1] == original_values[1] * 2
        if status == 5:
            assert values[0] == original_values[0] * 2 and values[1] == 0
        assert values[4] == original_values[4], "Unmodified projectile route changed"
        results.append({"status": status, "return_values": values})
    return {"result": "PASS", "method": "mGBA temporary32MiB bootstraps invoke original4functions on identical sandbox actors; neutral hooks must match all5baseline calls byte-for-byte; status4/5 attack/defDUR checks; projectile path unchanged",
            "functions": ["383C8attackDUR", "38584defDUR", "37B58attack-out", "37B58attack-in", "3873Cprojectile"],
            "baseline_values": original_values, "status_cases": results,
            "core_sha256": sha(core.read_bytes()), "limit": "Sandbox function-level proof; host battle gate, live collision and menu activation still need playtest."}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--state-address", type=lambda v: int(v, 0), required=True)
    parser.add_argument("--append-base", type=lambda v: int(v, 0), default=DEFAULT_BASE)
    parser.add_argument("--probe", action="store_true")
    parser.add_argument("--output", type=Path, default=ROOT / "analysis/sc3_skill_hooks.json")
    args = parser.parse_args()
    rom = load_rom()
    manifest = build(rom, args.state_address, args.append_base)
    if args.probe:
        manifest["runtime_verification"] = probe(manifest, rom)
    args.output.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n")
    print(f"Generated{len(manifest['writes'])} exact hooks,{manifest['append_bytes']}bytes; runtime:{manifest.get('runtime_verification',{}).get('result','not run')};{args.output}")


if __name__ == "__main__":
    main()
