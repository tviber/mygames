#!/usr/bin/env python3
"""Verify SC3 40/41 DUR-state arithmetic, player isolation and expiry."""
from __future__ import annotations

import argparse
import hashlib
import json
import struct
from pathlib import Path

from build_sc3_dur_skills_hook import STATE_MAGIC, STATE_TICKS
from extract_sc2_database import ROOT, load_rom
from extract_sc3_skill_actions import ArmProgram, BOOT, ROM_BASE, runtime_execute

CONTEXT = 0x02000000
PLAYER = CONTEXT + 0x55C
ENEMY = 0x02001000
BASE_CONTEXT = 0x03000000


def apply_frontend(
    original: bytes,
    font: dict,
    resource: dict,
    parent: dict,
    candidate: dict,
) -> bytes:
    image = bytearray(original)
    image.extend(bytes(int(font["append_base"]) - len(image)))
    image.extend(bytes.fromhex(font["append_hex"]))
    image.extend(bytes.fromhex(resource["append_hex"]))
    image.extend(bytes.fromhex(parent["append_hex"]))
    for change in list(font["writes"]) + list(resource["writes"]) + list(parent["writes"]):
        at = int(change["offset"])
        before = bytes.fromhex(change["before"])
        after = bytes.fromhex(change["after"])
        assert image[at:at + len(before)] == before, f"Frontend write differs at {at:#x}"
        image[at:at + len(after)] = after
    assert len(image) <= int(candidate["append_base"])
    image.extend(bytes(int(candidate["append_base"]) - len(image)))
    image.extend(bytes.fromhex(candidate["append_hex"]))
    for change in candidate["writes"]:
        at = int(change["offset"])
        before = bytes.fromhex(change["before"])
        after = bytes.fromhex(change["after"])
        assert image[at:at + len(before)] == before, f"Candidate write differs at {at:#x}"
        image[at:at + len(after)] = after
    return bytes(image)


def probe(image: bytes, manifest: dict, core: Path) -> dict:
    arm = ArmProgram()
    arm.literal(13, 0x03007F00)

    def store(address: int, value: int) -> None:
        arm.literal(0, value)
        arm.literal(1, address)
        arm.store(0, 1)

    def call(address: int, argument: int = 0) -> None:
        arm.literal(0, argument)
        arm.call(address)

    def save(argument: int, address: int) -> None:
        arm.literal(1, address)
        arm.store(0, 1)

    def store_half(address: int, value: int) -> None:
        arm.literal(0, value)
        arm.literal(1, address)
        arm.words.append(0xE1C100B0)  # strh r0,[r1]

    def call_dur(address: int, actor: int, result_address: int, r3_value: int = 0) -> None:
        arm.literal(0, actor)
        arm.literal(1, actor)
        arm.literal(2, 0)
        arm.literal(12, r3_value)
        arm.words.append(0xE52DC004)  # str r12,[sp,#-4]!
        arm.literal(12, address)
        arm.words.extend([0xE28FE000, 0xE12FFF1C])
        arm.words.append(0xE49DC004)  # ldr r12,[sp],#4
        save(0, result_address)

    store(0x030066D8, CONTEXT)
    for address, value in [
        (0x030066E0, 0x02030000),
        (0x0300646C, 0x02031000),
        (0x03006474, 0x02032000),
        (0x030066F8, ROM_BASE + 0x499D98),
        (0x030066F4, ROM_BASE + 0x495F18),
        (0x030066F0, ROM_BASE + int(manifest["art_table"]["relocated_base"])),
        (0x020218BC, 0x00050000),
        (CONTEXT + 4, 500),
        (CONTEXT + 8, 0x00000200),
    ]:
        store(address, value)
    fixtures = []
    for index, actor in enumerate((PLAYER, ENEMY)):
        data = bytearray(0x400)
        data[0] = 0 if index == 0 else 4
        data[0x118] = 255
        data[0x117] = 0
        struct.pack_into("<II", data, 0xA0, 2000, 2000)
        for weapon in range(3):
            struct.pack_into("<H", data, 0xB4 + weapon * 24, weapon)
            struct.pack_into("<II", data, 0xB8 + weapon * 24, 100000, 100000)
            struct.pack_into("<h", data, 0xC0 + weapon * 24, 100)
            data[0xC5 + weapon * 24] = 255
        for stat in range(5):
            struct.pack_into("<h", data, 0x70 + stat * 2, 201 if index == 0 else 101)
            struct.pack_into("<h", data, 0x7A + stat * 2, 101)
            struct.pack_into("<h", data, 0x84 + stat * 2, 101)
        data[0x12F] = 0
        source = BOOT + 0xF000 + index * 0x400
        fixtures.append((source, bytes(data)))
        arm.copy(ROM_BASE + source, actor, 0x400)

    symbols = manifest["symbols"]
    call_dur(symbols["attack_dur_wrapper"], PLAYER, 0x02000100)
    call_dur(symbols["defense_dur_wrapper"], PLAYER, 0x02000104)

    # Activate art40 (attackDUR) and verify the exact native slot mapping.
    store_half(PLAYER + 0x106, 30)
    call(symbols["activate_dur_status"], PLAYER)
    save(0, 0x02000108)
    call(symbols["lookup_dur_status"], PLAYER)
    save(0, 0x0200010C)

    call_dur(symbols["attack_dur_wrapper"], PLAYER, 0x02000110)
    call_dur(symbols["defense_dur_wrapper"], PLAYER, 0x02000114)

    # Art41 replaces art40 in the single SC3 temporary-status slot.
    store_half(PLAYER + 0x106, 31)
    call(symbols["activate_dur_status"], PLAYER)
    save(0, 0x02000118)
    call(symbols["lookup_dur_status"], PLAYER)
    save(0, 0x0200011C)
    call_dur(symbols["attack_dur_wrapper"], PLAYER, 0x02000120)
    call_dur(symbols["defense_dur_wrapper"], PLAYER, 0x02000124)

    # 1199 elapsed ticks remain active; 1200 expire and clear actor state.
    store(CONTEXT + 4, 500 + STATE_TICKS - 1)
    call(symbols["lookup_dur_status"], PLAYER)
    save(0, 0x02000128)
    store(CONTEXT + 4, 500 + STATE_TICKS)
    call(symbols["lookup_dur_status"], PLAYER)
    save(0, 0x0200012C)
    for index, offset in enumerate((0x110, 0x112, 0x114, 0x116)):
        arm.literal(0, PLAYER + offset)
        arm.words.append(0xE5901000)
        arm.literal(2, 0x02000130 + index * 4)
        arm.store(1, 2)

    # Adjacent enemy state cannot affect the player wrappers.
    store(ENEMY + 0x110, STATE_MAGIC)
    store_half(ENEMY + 0x112, 4)
    store(CONTEXT + 4, 500)
    call_dur(symbols["attack_dur_wrapper"], PLAYER, 0x02000140)
    call_dur(symbols["defense_dur_wrapper"], PLAYER, 0x02000144)

    executable = bytearray(image)
    executable.extend(bytes(0x02000000 - len(executable)))
    for source, data in fixtures:
        executable[source:source + len(data)] = data
    raw = runtime_execute(executable, arm.finish(), core)

    def value(address: int) -> int:
        return struct.unpack_from("<I", raw, address - 0x02000000)[0]

    values = {f"0x{address:08X}": value(address) for address in (
        0x02000100, 0x02000104, 0x02000108, 0x0200010C,
        0x02000110, 0x02000114, 0x02000118, 0x0200011C,
        0x02000120, 0x02000124, 0x02000128, 0x0200012C,
        0x02000130, 0x02000134, 0x02000138, 0x0200013C,
        0x02000140, 0x02000144,
    )}
    assert value(0x02000100) == 50, values
    assert value(0x02000104) == 36, values
    assert value(0x02000108) == 1 and value(0x0200010C) == 4, values
    assert value(0x02000110) == 0 and value(0x02000114) == 72, values
    assert value(0x02000118) == 1 and value(0x0200011C) == 5, values
    assert value(0x02000120) == 100 and value(0x02000124) == 0, values
    assert value(0x02000128) == 5 and value(0x0200012C) == 0, values
    for address in (0x02000130, 0x02000134, 0x02000138, 0x0200013C):
        assert value(address) == 0, (address, values)
    assert value(0x02000140) == 50 and value(0x02000144) == 36, values
    enemy_state_word = struct.unpack_from("<I", raw, ENEMY - 0x02000000 + 0x110)[0]
    assert enemy_state_word == (STATE_MAGIC | (4 << 16)), (hex(enemy_state_word), values)
    return {
        "result": "PASS",
        "method": "isolated mGBA ARM bootstrap calls the installed SC2 native DUR functions through the SC3 wrappers",
        "state_magic": f"0x{STATE_MAGIC:08x}",
        "duration_ticks": STATE_TICKS,
        "values": values,
        "baseline_attack_dur": 50,
        "baseline_defense_dur": 36,
        "art40_attack_dur": 0,
        "art40_defense_dur": 72,
        "art41_attack_dur": 100,
        "art41_defense_dur": 0,
        "player_isolation": True,
        "expiry_clears_actor_state": True,
        "enemy_state_preserved": True,
        "live_battle": False,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--rom", type=Path, default=ROOT / ".tools/sc2-original.gba")
    parser.add_argument("--font", type=Path, default=ROOT / "analysis/sc2_font_extension.json")
    parser.add_argument("--resource", type=Path, default=ROOT / "analysis/sc3_resource_skills_hook.json")
    parser.add_argument("--parent", type=Path, default=ROOT / "analysis/sc3_exclusive_skills_hook.json")
    parser.add_argument("--candidate", type=Path, default=ROOT / "analysis/sc3_dur_skills_hook.json")
    parser.add_argument("--core", type=Path, default=ROOT / "godot/native/bin/mgba_libretro.dylib")
    parser.add_argument("--out", type=Path, default=ROOT / "analysis/sc3_dur_skills_isolated.json")
    args = parser.parse_args()
    original = load_rom(args.rom)
    font = json.loads(args.font.read_text(encoding="utf-8"))
    resource = json.loads(args.resource.read_text(encoding="utf-8"))
    parent = json.loads(args.parent.read_text(encoding="utf-8"))
    candidate_raw = args.candidate.read_bytes()
    candidate = json.loads(candidate_raw)
    image = apply_frontend(original, font, resource, parent, candidate)
    result = probe(image, candidate, args.core)
    result.update(
        {
            "source_rom_sha256": hashlib.sha256(original).hexdigest(),
            "candidate_manifest_sha256": hashlib.sha256(candidate_raw).hexdigest(),
            "candidate_blob_sha256": candidate["append_sha256"],
            "candidate_rom_sha256": hashlib.sha256(image).hexdigest(),
        }
    )
    args.out.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print("SC3_DUR_ISOLATED_PASS skills=2 player_only=true expiry=true dur_math=true")


if __name__ == "__main__":
    raise SystemExit(main())
