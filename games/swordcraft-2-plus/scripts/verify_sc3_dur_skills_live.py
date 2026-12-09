#!/usr/bin/env python3
"""Verify SC3 art 40/41 through real SC2 battle input and native R/B commands."""
from __future__ import annotations

import argparse
import hashlib
import json
import struct
import tempfile
from pathlib import Path

from probe_sc2_battle_state import BattleProbe, ROOT
from verify_sc3_dur_skills import apply_frontend
from verify_sc3_hp_conversion_live import ACTOR, fixture_write, save_image

INPUT_STEPS = [(0, 1), (1 << 11, 1), (0, 2), (1, 2), (0, 12)]


def compact(probe: BattleProbe) -> dict:
    sample = probe.sample()
    return {
        "frame": probe.frame,
        "tick": sample.get("tick"),
        "lifecycle": sample.get("lifecycle"),
        "stage": sample.get("battle_stage_u16"),
        "actor": sample.get("actor"),
        "state": {
            "magic": struct.unpack_from("<H", probe.read(ACTOR + 0x110, 2))[0],
            "status": probe.read(ACTOR + 0x112, 1)[0],
            "reserved": probe.read(ACTOR + 0x113, 1)[0],
            "start_tick": struct.unpack_from("<H", probe.read(ACTOR + 0x114, 2))[0],
        },
        "enemy_state_magic": struct.unpack_from("<H", probe.read(ACTOR + 0x120 + 0x110, 2))[0],
    }


def run_case(
    image: bytes,
    state: bytes,
    core: Path,
    art_id: int,
    screenshots: Path | None = None,
) -> dict:
    expected_status = 4 if art_id == 30 else 5
    with tempfile.TemporaryDirectory(prefix="sc3-dur-live-") as directory:
        probe = BattleProbe(core, Path(directory))
        try:
            probe.read_results(image, 4, 1)
            probe.restore(state)
            original = probe.sample()
            assert original["context"] == "0x03000000"
            assert original["lifecycle"] == 2 and original["battle_stage_u16"] == 5
            assert any(
                task["type"] == 3 and task["opcode"] == "0x0101"
                for task in original["active_script_tasks"]
            )
            edits = [
                (ACTOR + 0xB4, 0, "<H"),
                (ACTOR + 0xB8, 10000, "<I"),
                (ACTOR + 0xBC, 10000, "<I"),
                (ACTOR + 0xC8, art_id, "<B"),
                (ACTOR + 0x106, art_id, "<H"),
                (ACTOR + 0x117, 0, "<B"),
                (ACTOR + 0x110, 0, "<I"),
                (ACTOR + 0x114, 0, "<H"),
            ]
            for address, value, fmt in edits:
                fixture_write(probe, address, value, fmt)
            rows = [compact(probe)]
            for buttons, frames in INPUT_STEPS:
                probe.buttons = buttons
                for _ in range(frames):
                    probe.core.retro_run()
                    probe.frame += 1
                    rows.append(compact(probe))
                    if screenshots and probe.frame in (4, 6, 7, 8):
                        save_image(probe, screenshots / f"{art_id}-frame{probe.frame:03d}.png")
            actor_rows = [row["actor"] for row in rows]
            assert actor_rows[4]["command_slot"] == 1, (
                "Native R did not select the relocated art slot",
                art_id,
                actor_rows,
            )
            active = [row for row in rows if row["state"]["magic"] == 0x3242]
            assert active, json.dumps(
                [
                    {
                        "frame": row["frame"],
                        "phase": row["actor"]["phase"],
                        "flags": row["actor"]["flags"],
                        "art": row["actor"]["art"],
                        "command_slot": row["actor"]["command_slot"],
                        "state": row["state"],
                    }
                    for row in rows
                ],
                ensure_ascii=False,
            )
            assert all(row["state"]["status"] == expected_status for row in active)
            assert all(row["state"]["start_tick"] > 0 for row in active)
            assert all(
                row["enemy_state_magic"] == rows[0]["enemy_state_magic"]
                for row in rows
            ), "Player status write changed the adjacent actor record"
            assert any(
                int(row["actor"]["flags"], 16) & 0x8000
                for row in rows[5:]
            ), "Native art animation did not start"
            assert actor_rows[-1]["command_slot"] == 0, actor_rows[-4:]
            transitions = []
            previous = None
            for row in rows:
                key = (
                    row["actor"]["phase"],
                    row["actor"]["flags"],
                    row["state"]["magic"],
                    row["state"]["status"],
                    row["actor"]["command_slot"],
                )
                if key != previous:
                    transitions.append(row)
                    previous = key
            return {
                "result": "PASS",
                "art_id": art_id,
                "source_sc3_id": 40 if art_id == 30 else 41,
                "fixture_edits": [
                    {"address": hex(address), "value": value, "format": fmt}
                    for address, value, fmt in edits
                ],
                "original": original,
                "transitions": transitions,
                "native_r_select": True,
                "native_b_activate": True,
                "player_only": True,
                "final_state": rows[-1]["state"],
            }
        finally:
            probe.close()


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--rom", type=Path, required=True)
    parser.add_argument("--state", type=Path, required=True)
    parser.add_argument("--font", type=Path, default=ROOT / "analysis/sc2_font_extension.json")
    parser.add_argument("--resource", type=Path, default=ROOT / "analysis/sc3_resource_skills_hook.json")
    parser.add_argument("--parent", type=Path, default=ROOT / "analysis/sc3_exclusive_skills_hook.json")
    parser.add_argument("--candidate", type=Path, default=ROOT / "analysis/sc3_dur_skills_hook.json")
    parser.add_argument("--core", type=Path, default=ROOT / "godot/native/bin/mgba_libretro.dylib")
    parser.add_argument("--out", type=Path, default=ROOT / "analysis/sc3_dur_skills_live.json")
    parser.add_argument("--screenshots", type=Path, default=ROOT / "analysis/sc3_dur_skills_live")
    args = parser.parse_args()
    args.screenshots.mkdir(parents=True, exist_ok=True)
    original = args.rom.read_bytes()
    font = json.loads(args.font.read_text(encoding="utf-8"))
    resource = json.loads(args.resource.read_text(encoding="utf-8"))
    parent = json.loads(args.parent.read_text(encoding="utf-8"))
    candidate_raw = args.candidate.read_bytes()
    candidate = json.loads(candidate_raw)
    state = args.state.read_bytes()
    image = apply_frontend(original, font, resource, parent, candidate)
    cases = [
        run_case(image, state, args.core, 30, args.screenshots),
        run_case(image, state, args.core, 31, None),
    ]
    report = {
        "result": "PASS",
        "method": "Real first-battle state, documented ordinary-weapon fixture, native R/B input, no CPU injection",
        "fixture_limit": "Natural art40/41 acquisition and equipment progression remain unverified",
        "source_rom_sha256": hashlib.sha256(original).hexdigest(),
        "state_sha256": hashlib.sha256(state).hexdigest(),
        "candidate_manifest_sha256": hashlib.sha256(candidate_raw).hexdigest(),
        "candidate_blob_sha256": candidate["append_sha256"],
        "candidate_rom_sha256": hashlib.sha256(image).hexdigest(),
        "input_steps_libretro": INPUT_STEPS,
        "cases": cases,
        "no_user_rom_sram_state_written": True,
    }
    args.out.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print("SC3_DUR_LIVE_PASS skills=2 native_R_B=true player_only=true cleanup_checked=true")


if __name__ == "__main__":
    raise SystemExit(main())
