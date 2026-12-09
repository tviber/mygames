#!/usr/bin/env python3
"""Replay HP conversion through a real original SC2 battle and normal R/B input.

The initial first-battle state was obtained through normal play. A documented
test fixture replaces its event hammer with an ordinary sword and art29 in the
isolated emulator's RAM; it does NOT claim these were naturally acquired. No
CPU PC injection, user state/ROM/SRAM write, or altered battle loop is used.
"""
from __future__ import annotations

import argparse
import ctypes as C
import hashlib
import json
import struct
import tempfile
from pathlib import Path

from probe_sc2_battle_state import BattleProbe, ROOT

ACTOR = 0x0300055C
INPUT_STEPS = [(0, 1), (1 << 11, 1), (0, 2), (1, 2), (0, 20)]


def apply_candidate(rom, manifest):
    result = bytearray(rom)
    start = manifest["append_base"]
    blob = bytes.fromhex(manifest["append_hex"])
    assert hashlib.sha256(blob).hexdigest() == manifest["append_sha256"]
    assert len(result) <= start
    result.extend(bytes(start - len(result)))
    result.extend(blob)
    for change in manifest["writes"]:
        at = change["offset"]
        before, after = bytes.fromhex(change["before"]), bytes.fromhex(change["after"])
        assert result[at:at + len(before)] == before, f"Candidate before bytes differ at {at:#x}"
        result[at:at + len(after)] = after
    return bytes(result)


def fixture_write(probe, address, value, fmt):
    """Test-fixture writes are permitted only in emulated RAM, never ROM/save."""
    data = struct.pack(fmt, value)
    assert 0x03000000 <= address < 0x03002000
    for start, pointer, offset, length in probe.memory_maps:
        if pointer and start <= address and address + len(data) <= start + length:
            C.memmove(pointer + offset + address - start, data, len(data))
            return
    raise RuntimeError(f"No RAM mapping for fixture {address:#x}")


def save_image(probe, path):
    from PIL import Image
    raw, width, height, pitch = probe.last_video
    if pitch < width * 4:
        raw = b"".join(raw[y * pitch:y * pitch + width * 2] for y in range(height))
        image = Image.frombytes("RGB", (width, height), raw, "raw", "BGR;16")
    else:
        raw = b"".join(raw[y * pitch:y * pitch + width * 4] for y in range(height))
        image = Image.frombytes("RGBA", (width, height), raw, "raw", "BGRA").convert("RGB")
    image.resize((width * 3, height * 3), Image.Resampling.NEAREST).save(path)


def replay(rom, state, core, name, hp=20, dur=10000, weapon=0, art=29, screenshots=None):
    with tempfile.TemporaryDirectory(prefix="sc3-hp-live-") as directory:
        probe = BattleProbe(core, Path(directory))
        try:
            probe.read_results(rom, 4, 1)
            probe.restore(state)
            original = probe.sample()
            assert original["context"] == "0x03000000"
            assert original["battle_stage_u16"] == 5 and original["lifecycle"] == 2
            assert original["actor"]["flags"] == "0x00000000" and original["actor"]["command_slot"] == 0
            assert any(task["type"] == 3 and task["opcode"] == "0x0101" for task in original["active_script_tasks"])
            edits = [(ACTOR + 0xB4, weapon, "<H"), (ACTOR + 0xB8, dur, "<I"), (ACTOR + 0xBC, 10000, "<I"),
                     (ACTOR + 0xC8, art, "<B"), (ACTOR + 0x106, art, "<H"), (ACTOR + 0xA0, hp, "<I")]
            for address, value, fmt in edits:
                fixture_write(probe, address, value, fmt)
            samples = [probe.sample()]
            after_heal = None
            for buttons, frames in INPUT_STEPS:
                probe.buttons = buttons
                for _ in range(frames):
                    probe.core.retro_run()
                    probe.frame += 1
                    samples.append(probe.sample())
                    if probe.frame == 7:
                        after_heal = probe.serialize()
                    if screenshots and probe.frame in (4, 7, 9):
                        save_image(probe, screenshots / f"{name}-frame{probe.frame:02d}.png")
            restored_samples = []
            if name == "hp40_once":
                probe.restore(after_heal)
                probe.buttons = 0
                for _ in range(12):
                    probe.core.retro_run()
                    restored_samples.append(probe.sample()["actor"])
                assert all(row["hp"] == 63 and row["weapons"][0]["dur"] == 8000 for row in restored_samples)
            return {"case": name, "fixture": [{"address": hex(a), "value": v, "format": f} for a, v, f in edits],
                    "original": original, "samples": samples,
                    "savestate_after_heal_replay": restored_samples}
        finally:
            probe.close()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--rom", type=Path, required=True, help="Matching ROM used for the original battle state")
    parser.add_argument("--state", type=Path, required=True, help="Real active-battle state; no state is overwritten")
    parser.add_argument("--candidate", type=Path, default=ROOT / "analysis/sc3_hp_conversion_hook.json")
    parser.add_argument("--installed-rom", type=Path, help="Already merged primary ROM; verify the candidate bytes in place before replay")
    parser.add_argument("--out", type=Path, default=ROOT / "analysis/sc3_hp_conversion_live.json")
    parser.add_argument("--screenshots", type=Path, default=ROOT / "analysis/sc3_hp_conversion_live")
    args = parser.parse_args()
    args.screenshots.mkdir(parents=True, exist_ok=True)
    manifest_bytes = args.candidate.read_bytes()
    manifest = json.loads(manifest_bytes)
    original_rom, state = args.rom.read_bytes(), args.state.read_bytes()
    if args.installed_rom:
        rom = args.installed_rom.read_bytes()
        start = int(manifest["append_base"])
        assert rom[start:start + int(manifest["append_bytes"])].hex() == manifest["append_hex"]
        for change in manifest["writes"]:
            at = int(change["offset"])
            after = bytes.fromhex(change["after"])
            assert rom[at:at + len(after)] == after
    else:
        rom = apply_candidate(original_rom, manifest)
    core = ROOT / "godot/native/bin/mgba_libretro.dylib"
    cases = []
    for name, hp, dur, weapon in [("hp40_once", 20, 10000, 0), ("clamp", 99, 10000, 0),
                                  ("full_hp", 108, 10000, 0), ("exact_cost_rejected", 20, 2000, 0),
                                  ("insufficient_dur", 20, 1999, 0), ("event_hammer_rejected", 20, 10000, 205)]:
        case = replay(rom, state, core, name, hp, dur, weapon, screenshots=args.screenshots if name == "hp40_once" else None)
        rows = [sample["actor"] for sample in case["samples"]]
        assert rows[4]["command_slot"] == 1, f"Native R selector did not choose29: {name}"
        if name in ("hp40_once", "clamp"):
            expected = min(108, hp + 108 * 40 // 100)
            assert rows[5]["weapons"][0]["dur"] == dur - 2000
            assert rows[7]["hp"] == expected
            assert rows[9]["flags"] == "0x00000000" and rows[9]["command_slot"] == 0
            assert all(row["weapons"][0]["dur"] == dur - 2000 for row in rows[5:])
            assert all(row["hp"] == expected for row in rows[7:])
        else:
            assert all(row["weapons"][0]["dur"] == dur for row in rows)
            assert all(not (int(row["flags"], 16) & 0x8000) for row in rows)
        case["result"] = "PASS"
        cases.append(case)
    # Existing art0 follows precisely the same state/action/cost sequence with
    # or without the new bounded dispatch tables and gate wrapper.
    baseline = replay(original_rom, state, core, "original_art0", art=0)
    neutral = replay(rom, state, core, "candidate_art0", art=0)
    assert [row["actor"] for row in baseline["samples"]] == [row["actor"] for row in neutral["samples"]]
    result = {"result": "PASS", "candidate_manifest_sha256": hashlib.sha256(manifest_bytes).hexdigest(),
              "candidate_blob_sha256": manifest["append_sha256"], "original_rom_sha256": hashlib.sha256(original_rom).hexdigest(),
              "candidate_rom_sha256": hashlib.sha256(rom).hexdigest(), "state_sha256": hashlib.sha256(state).hexdigest(),
              "installed_primary_rom": bool(args.installed_rom),
              "core_sha256": hashlib.sha256(core.read_bytes()).hexdigest(),
              "method": "Real original first battle reached through play; isolated documented ordinary-sword/art29 fixture; R chooses native skill, B invokes original input/init/cost/update/cleanup; no CPU injection",
              "fixture_limit": "Natural acquisition and ordinary weapon animation setup are separate integration tests. Event hammer205 was replaced in isolated RAM only.",
              "input_steps_libretro": INPUT_STEPS, "cases": cases,
              "native_art0_unchanged": True, "no_user_rom_sram_state_written": True}
    args.out.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
    print(f"SC3_HP_LIVE_PASS cases={len(cases)} r_select=true cost20=true cleanup=true save_reload_once=true original_art0_unchanged=true")


if __name__ == "__main__":
    main()
