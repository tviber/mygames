#!/usr/bin/env python3
"""Verify SC3 37/38 state lifetime, player isolation and damage arithmetic."""
from __future__ import annotations

import argparse
import hashlib
import json
import struct
from pathlib import Path

from build_sc3_exclusive_skills_hook import STATE_MAGIC, STATE_TICKS
from extract_sc2_database import ROOT, load_rom
from extract_sc3_skill_actions import ArmProgram, BOOT, ROM_BASE, runtime_execute

CONTEXT = 0x02000000
PLAYER = CONTEXT + 0x55C
ENEMY = 0x02001000
BASE_CONTEXT = 0x03000000


def apply_parent_and_candidate(original: bytes, font: dict, resource: dict, candidate: dict) -> bytes:
    image = bytearray(original)
    image.extend(bytes(int(font["append_base"]) - len(image)))
    image.extend(bytes.fromhex(font["append_hex"]))
    image.extend(bytes.fromhex(resource["append_hex"]))
    for change in list(font["writes"]) + list(resource["writes"]):
        before = bytes.fromhex(change["before"])
        after = bytes.fromhex(change["after"])
        at = int(change["offset"])
        assert image[at:at + len(before)] == before, f"Parent write differs at {at:#x}"
        image[at:at + len(after)] = after
    assert len(image) <= int(candidate["append_base"])
    image.extend(bytes(int(candidate["append_base"]) - len(image)))
    image.extend(bytes.fromhex(candidate["append_hex"]))
    for change in candidate["writes"]:
        before = bytes.fromhex(change["before"])
        after = bytes.fromhex(change["after"])
        at = int(change["offset"])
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

    store(0x030066D8, CONTEXT)
    store(CONTEXT + 4, 500)
    store(CONTEXT + 8, 0x00000200)
    for address, value in [
        (PLAYER + 8, 0), (PLAYER + 0xA0, 100), (PLAYER + 0x104, 0x001A0000),
        (ENEMY + 8, 0), (ENEMY + 0xA0, 100), (ENEMY + 0x104, 0x001B0000),
    ]:
        store(address, value)

    results = []
    operations = [
        ("activate_defense", manifest["symbols"]["activate_status"], PLAYER, 0x02000100),
        ("lookup_defense", manifest["symbols"]["lookup_status"], PLAYER, 0x02000104),
        ("damage_defense_half", manifest["symbols"]["apply_damage_status"], 2, 0x02000108, 91),
        ("damage_attack_double", manifest["symbols"]["apply_damage_status"], 1, 0x0200010C, 182),
        ("enemy_isolated", manifest["symbols"]["lookup_status"], ENEMY, 0x02000110),
    ]
    # The first two calls return through r0. The damage calls need r2=status.
    call(operations[0][1], operations[0][2])
    save(0, operations[0][3])
    arm.literal(0, PLAYER + 0x110)
    arm.words.append(0xE1D010B0)
    arm.literal(2, 0x02000150)
    arm.store(1, 2)
    arm.literal(0, PLAYER + 0x112)
    arm.words.append(0xE5D01000)
    arm.literal(2, 0x02000154)
    arm.store(1, 2)
    arm.literal(0, PLAYER + 0x114)
    arm.words.append(0xE1D010B0)
    arm.literal(2, 0x02000158)
    arm.store(1, 2)
    arm.literal(0, CONTEXT + 8)
    arm.words.append(0xE5901000)
    arm.literal(2, 0x0200015C)
    arm.store(1, 2)
    call(operations[1][1], operations[1][2])
    save(0, operations[1][3])
    arm.literal(0, 0)
    arm.literal(1, 91)
    arm.literal(2, 2)
    arm.call(operations[2][1])
    save(0, operations[2][3])
    arm.literal(0, 0)
    arm.literal(1, 182)
    arm.literal(2, 1)
    arm.call(operations[3][1])
    save(0, operations[3][3])
    call(operations[4][1], operations[4][2])
    save(0, operations[4][3])
    results.extend(operations)

    # Status replacement follows SC3's single temporary-status byte.
    store(PLAYER + 0x104, 0x001B0000)
    call(manifest["symbols"]["activate_status"], PLAYER)
    save(0, 0x02000114)
    call(manifest["symbols"]["lookup_status"], PLAYER)
    save(0, 0x02000118)
    results.extend([
        ("activate_attack", None, None, 0x02000114),
        ("lookup_attack", None, None, 0x02000118),
        ("activation_state_0", None, None, 0x02000150),
        ("activation_state_1", None, None, 0x02000154),
        ("activation_state_2", None, None, 0x02000158),
        ("context_lifecycle_word", None, None, 0x0200015C),
    ])

    # 1199 elapsed ticks remain active; 1200 expires and clears the actor state.
    store(CONTEXT + 4, 500 + STATE_TICKS - 1)
    call(manifest["symbols"]["lookup_status"], PLAYER)
    save(0, 0x0200011C)
    store(CONTEXT + 4, 500 + STATE_TICKS)
    call(manifest["symbols"]["lookup_status"], PLAYER)
    save(0, 0x02000120)
    for index, address in enumerate([0x110, 0x112, 0x114, 0x116]):
        arm.literal(0, PLAYER + address)
        # Read through an ARM load into r1 and store into probe output.
        arm.words.append(0xE5901000)
        arm.literal(2, 0x02000130 + index * 4)
        arm.store(1, 2)
    results.extend([
        ("last_valid_tick", None, None, 0x0200011C),
        ("expired_tick", None, None, 0x02000120),
        ("expired_state_word_0", None, None, 0x02000130),
        ("expired_state_word_1", None, None, 0x02000134),
        ("expired_state_word_2", None, None, 0x02000138),
        ("expired_state_word_3", None, None, 0x0200013C),
    ])

    # Invalid lifecycle and a dead player cannot start a new status.
    store(CONTEXT + 8, 0x00000100)
    call(manifest["symbols"]["activate_status"], PLAYER)
    save(0, 0x02000140)
    store(CONTEXT + 8, 0x00000200)
    store(PLAYER + 0xA0, 0)
    call(manifest["symbols"]["activate_status"], PLAYER)
    save(0, 0x02000144)
    results.extend([
        ("invalid_lifecycle_rejected", None, None, 0x02000140),
        ("dead_player_rejected", None, None, 0x02000144),
    ])

    executable = bytearray(image)
    executable.extend(bytes(0x02000000 - len(executable)))
    raw = runtime_execute(executable, arm.finish(), core)
    values = {name: struct.unpack_from("<I", raw, address - 0x02000000)[0] for name, _, _, address, *_ in results}
    assert values["activate_defense"] == 1, values
    assert values["lookup_defense"] == 2, values
    assert values["damage_defense_half"] == 45, values
    assert values["damage_attack_double"] == 364
    assert values["enemy_isolated"] == 0
    assert values["activate_attack"] == 1
    assert values["lookup_attack"] == 1
    assert values["last_valid_tick"] == 1
    assert values["expired_tick"] == 0
    for key in ["expired_state_word_0", "expired_state_word_1", "expired_state_word_2", "expired_state_word_3"]:
        assert values[key] == 0, (key, values[key])
    assert values["invalid_lifecycle_rejected"] == 0
    assert values["dead_player_rejected"] == 0
    assert struct.unpack_from("<I", raw, PLAYER - 0x02000000 + 0x110)[0] == 0
    assert struct.unpack_from("<I", raw, ENEMY - 0x02000000 + 0x110)[0] == 0
    return {
        "result": "PASS",
        "method": "isolated mGBA ARM bootstrap calls the installed candidate functions",
        "state_magic": f"0x{STATE_MAGIC:08x}",
        "duration_ticks": STATE_TICKS,
        "values": values,
        "player_isolation": True,
        "expiry_clears_actor_state": True,
        "live_battle": False,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--rom", type=Path, default=ROOT / ".tools/sc2-original.gba")
    parser.add_argument("--font", type=Path, default=ROOT / "analysis/sc2_font_extension.json")
    parser.add_argument("--resource", type=Path, default=ROOT / "analysis/sc3_resource_skills_hook.json")
    parser.add_argument("--candidate", type=Path, default=ROOT / "analysis/sc3_exclusive_skills_hook.json")
    parser.add_argument("--core", type=Path, default=ROOT / "godot/native/bin/mgba_libretro.dylib")
    parser.add_argument("--out", type=Path, default=ROOT / "analysis/sc3_exclusive_skills_isolated.json")
    args = parser.parse_args()
    original = load_rom(args.rom)
    font = json.loads(args.font.read_text(encoding="utf-8"))
    resource = json.loads(args.resource.read_text(encoding="utf-8"))
    candidate_bytes = args.candidate.read_bytes()
    candidate = json.loads(candidate_bytes)
    image = apply_parent_and_candidate(original, font, resource, candidate)
    result = probe(image, candidate, args.core)
    result.update({
        "source_rom_sha256": hashlib.sha256(original).hexdigest(),
        "candidate_manifest_sha256": hashlib.sha256(candidate_bytes).hexdigest(),
        "candidate_blob_sha256": candidate["append_sha256"],
        "candidate_rom_sha256": hashlib.sha256(image).hexdigest(),
    })
    args.out.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print("SC3_EXCLUSIVE_ISOLATED_PASS skills=2 player_only=true expiry=true damage_math=true")


if __name__ == "__main__":
    main()
