#!/usr/bin/env python3
"""Build an evidence-led SC2 player timeline and map binding ledger.

The source JSON is extracted from the user's BSKJ ROM. This tool does not
invent missing room names, trigger coordinates, choices, or next-event links.
It exposes the developer event index separately from the smaller portion of
the opening route that is supported by script calls, state writes, and a
recorded runtime observation.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import struct
from pathlib import Path
from typing import Any


ROOT = Path(__file__).resolve().parent.parent
EVENTS = ROOT / "analysis" / "sc2_events"
TIMELINE_PATH = EVENTS / "player_timeline.json"
MAP_BINDINGS_PATH = EVENTS / "map_bindings.json"
MARKDOWN_PATH = EVENTS / "TIMELINE.md"
CHECKPOINTS_PATH = EVENTS / "CHECKPOINT_FLOW.md"
ROM_PATH = ROOT / ".tools" / "sc2-original.gba"


OPENING_STEPS = [
    {
        "step_id": "opening/new_game",
        "player_phase": "新游戏开场；龙牙约定后出发去封印之门",
        "chapter": 0,
        "event_labels": ["E00", "E01"],
        "scene_script_ids": [406],
        "dialogue_script_ids": [1101],
        "required_runtime_conditions": [
            {"variable": "0x0120", "value": 0, "confidence": "script-byte operand"},
        ],
        "state_effects": [
            {"script_id": 1, "offset": "0x0164", "first": "0x0120", "last": "0x01A0", "value": 0},
            {"script_id": 406, "offset": "0x043C", "variable": "0x0120", "value": 1},
        ],
        "transitions": ["opening/first_dialogue"],
        "external_interaction": None,
        "repeatable": False,
        "evidence": [
            {"kind": "boot-script call", "script_id": 1, "offset": "0x0180", "target": 406},
            {"kind": "scene call", "script_id": 406, "offset": "0x0448", "target": 1101},
        ],
    },
    {
        "step_id": "opening/first_dialogue",
        "player_phase": "继续龙牙的约定对话，前往高乌／ゴウラ之门",
        "chapter": 0,
        "event_labels": ["E00", "E01"],
        "scene_script_ids": [406],
        "dialogue_script_ids": [1102],
        "required_runtime_conditions": [
            {"variable": "0x0120", "value": 1, "confidence": "script-byte operand"},
        ],
        "state_effects": [
            {"script_id": 406, "offset": "0x052E", "variable": "0x0121", "value": 1},
        ],
        "transitions": ["opening/old_home_encounter"],
        "external_interaction": None,
        "repeatable": False,
        "evidence": [
            {"kind": "scene call", "script_id": 406, "offset": "0x0526", "target": 1102},
            {"kind": "state write", "script_id": 406, "offset": "0x052E", "variable": "0x0121", "value": 1},
        ],
    },
    {
        "step_id": "opening/old_home_encounter",
        "player_phase": "听见声音后转身前往主角旧居，发现受伤召唤兽与袭击者",
        "chapter": 0,
        "event_labels": ["E02"],
        "scene_script_ids": [408],
        "dialogue_script_ids": [1103],
        "required_runtime_conditions": [
            {"variable": "0x0120", "value": 1, "confidence": "scene-controller operand"},
            {"variable": "0x0121", "value": 1, "confidence": "scene-controller operand"},
        ],
        "state_effects": [],
        "transitions": ["opening/rescue_battle"],
        "external_interaction": "Player movement from the sealed gate toward the old home.",
        "repeatable": False,
        "evidence": [
            {"kind": "chapter debug checkpoint", "scene_script_id": 408, "state_range": "0x0120..0x0121"},
            {"kind": "scene call", "script_id": 408, "offset": "0x0808", "target": 1103},
        ],
    },
    {
        "step_id": "opening/rescue_battle",
        "player_phase": "救助受伤召唤兽的事件战斗",
        "chapter": 0,
        "event_labels": ["E03～08"],
        "scene_script_ids": [408],
        "dialogue_script_ids": [],
        "required_runtime_conditions": [],
        "state_effects": [],
        "transitions": ["opening/rescue_aftermath"],
        "external_interaction": "Event battle between dialogue 1103's alarm and dialogue 1104's safety check.",
        "repeatable": False,
        "evidence": [
            {"kind": "narrative boundary", "script_ids": [1103, 1104], "note": "The battle trigger byte has not been isolated."},
        ],
        "evidence_confidence": "inferred from two adjacent dialogue boundaries; exact combat callback unresolved",
    },
    {
        "step_id": "opening/rescue_aftermath",
        "player_phase": "战斗结束后询问安危，讨论锻造师与锤子",
        "chapter": 0,
        "event_labels": ["E03～08"],
        "scene_script_ids": [408],
        "dialogue_script_ids": [1104],
        "required_runtime_conditions": [
            {"variable": "0x0123", "value": 0, "confidence": "scene-controller operand"},
        ],
        "state_effects": [
            {"script_id": 408, "offset": "0x0504", "variable": "0x0123", "value": 1},
        ],
        "transitions": ["opening/guardian_identity_choice"],
        "external_interaction": "Event battle completion.",
        "repeatable": False,
        "evidence": [
            {"kind": "scene call", "script_id": 408, "offset": "0x0524", "target": 1104},
            {"kind": "state write", "script_id": 408, "offset": "0x0504", "variable": "0x0123", "value": 1},
        ],
    },
    {
        "step_id": "opening/guardian_identity_choice",
        "player_phase": "询问召唤兽来历；按所选护卫兽进入四条分支之一",
        "chapter": 0,
        "event_labels": ["E03～08"],
        "scene_script_ids": [408],
        "dialogue_script_ids": [1105, 1106, 1107, 1108],
        "required_runtime_conditions": [
            {"variable": "0x0041", "value": None, "confidence": "selection variable; exact option labels unresolved"},
        ],
        "state_effects": [],
        "transitions": ["opening/name_exchange_and_home"],
        "external_interaction": "Exactly one of the four guardian branches.",
        "repeatable": False,
        "evidence": [
            {"kind": "scene branch calls", "script_id": 408, "offsets": ["0x053C", "0x0558", "0x0574", "0x0590"], "targets": [1105, 1106, 1107, 1108]},
        ],
    },
    {
        "step_id": "opening/name_exchange_and_home",
        "player_phase": "龙牙报告结界要石，双方介绍姓名，一起回家",
        "chapter": 0,
        "event_labels": ["E09"],
        "scene_script_ids": [408],
        "dialogue_script_ids": [1109, 1110],
        "required_runtime_conditions": [
            {"variable": "0x0122", "value": 1, "confidence": "scene-controller operand"},
            {"variable": "0x0123", "value": 1, "confidence": "scene-controller operand"},
        ],
        "state_effects": [
            {"script_id": 408, "offset": "0x0654", "variable": "0x0124", "value": 1},
        ],
        "transitions": ["opening/treatment"],
        "external_interaction": None,
        "repeatable": False,
        "evidence": [
            {"kind": "scene call", "script_id": 408, "offset": "0x059C", "target": 1109},
            {"kind": "scene call", "script_id": 408, "offset": "0x0674", "target": 1110},
            {"kind": "state write", "script_id": 408, "offset": "0x0654", "variable": "0x0124", "value": 1},
        ],
    },
    {
        "step_id": "opening/treatment",
        "player_phase": "伙伴接受治疗／维护，奥尔卡与塔坦参与",
        "chapter": 0,
        "event_labels": ["E10～13"],
        "scene_script_ids": [411],
        "dialogue_script_ids": [1111, 1112, 1113, 1114],
        "required_runtime_conditions": [
            {"variable": "0x0124", "value": 1, "confidence": "scene-controller operand"},
        ],
        "state_effects": [
            {"script_id": 411, "offset": "0x03B4", "variable": "0x0125", "value": 1},
        ],
        "transitions": ["opening/workshop_introduction"],
        "external_interaction": "One guardian-specific dialogue branch.",
        "repeatable": False,
        "evidence": [
            {"kind": "scene branch calls", "script_id": 411, "offsets": ["0x03D0", "0x03EC", "0x0408", "0x0424"], "targets": [1111, 1112, 1113, 1114]},
            {"kind": "state write", "script_id": 411, "offset": "0x03B4", "variable": "0x0125", "value": 1},
        ],
    },
    {
        "step_id": "opening/workshop_introduction",
        "player_phase": "贝尔格介绍工房，提议建立搭档关系；伙伴按路线表达抗拒或顾虑",
        "chapter": 0,
        "event_labels": ["E14～19"],
        "scene_script_ids": [413],
        "dialogue_script_ids": [1115, 1116, 1117, 1118, 1119, 1120],
        "required_runtime_conditions": [
            {"variable": "0x0125", "value": 1, "confidence": "scene-controller operand"},
        ],
        "state_effects": [
            {"script_id": 413, "offset": "0x0D68", "variable": "0x0126", "value": 1},
        ],
        "transitions": ["opening/oath_plaza"],
        "external_interaction": "The chosen guardian selects one of four middle branches.",
        "repeatable": False,
        "evidence": [
            {"kind": "scene calls", "script_id": 413, "calls": [[1115, "0x0D74"], [1116, "0x0D8C"], [1117, "0x0DA8"], [1118, "0x0DC4"], [1119, "0x0DE0"], [1120, "0x0DEC"]]},
            {"kind": "state write", "script_id": 413, "offset": "0x0D68", "variable": "0x0126", "value": 1},
        ],
    },
    {
        "step_id": "opening/oath_plaza",
        "player_phase": "前往石碑前广场，村长讲话后认可伙伴关系",
        "chapter": 0,
        "event_labels": ["E20～21"],
        "scene_script_ids": [404],
        "dialogue_script_ids": [1121, 1122, 1162],
        "required_runtime_conditions": [
            {"variable": "0x0127", "value": 1, "confidence": "scene-controller operand"},
        ],
        "state_effects": [
            {"script_id": 404, "offset": "0x0C30", "variable": "0x0180", "value": 1},
            {"script_id": 404, "offset": "0x0C8A", "variable": "0x017F", "value": 1},
        ],
        "transitions": ["opening/forge_tutorial"],
        "external_interaction": "Player talks to the chief and nearby characters; exact coordinates unresolved.",
        "repeatable": False,
        "evidence": [
            {"kind": "scene call", "script_id": 404, "offset": "0x0D84", "target": 1121},
            {"kind": "scene call", "script_id": 404, "offset": "0x0C3C", "target": 1122},
            {"kind": "scene call", "script_id": 404, "offset": "0x0C96", "target": 1162},
        ],
    },
    {
        "step_id": "opening/forge_tutorial",
        "player_phase": "回工房学习锻造、完成锤击练习并制作第一把武器",
        "chapter": 0,
        "event_labels": ["E22", "E23", "E24"],
        "scene_script_ids": [413],
        "dialogue_script_ids": [1123, 1124, 1125],
        "required_runtime_conditions": [
            {"variable": "0x0128", "value": 1, "confidence": "scene-controller operand"},
            {"variable": "0x0129", "value": 1, "confidence": "scene-controller intermediate operand"},
            {"variable": "0x012A", "value": 1, "confidence": "scene-controller intermediate operand"},
        ],
        "state_effects": [
            {"script_id": 413, "offset": "0x0E48", "variable": "0x0129", "value": 1},
            {"script_id": 413, "offset": "0x0B48", "variable": "0x012A", "value": 1},
            {"script_id": 413, "offset": "0x0BC8", "variable": "0x012B", "value": 1},
        ],
        "transitions": ["opening/night_conversation"],
        "external_interaction": "Interactive forge tutorial between dialogue 1123, 1124, and 1125.",
        "repeatable": False,
        "evidence": [
            {"kind": "scene calls", "script_id": 413, "calls": [[1123, "0x0E54"], [1124, "0x0B54"], [1125, "0x0BD4"]]},
            {"kind": "state writes", "script_id": 413, "offsets": ["0x0E48", "0x0B48", "0x0BC8"]},
        ],
    },
    {
        "step_id": "opening/night_conversation",
        "player_phase": "伙伴提议散步，回到初遇地点，谈旧居与主角父亲",
        "chapter": 0,
        "event_labels": ["E25～28"],
        "scene_script_ids": [413, 408],
        "dialogue_script_ids": [1161, 1126, 1127, 1128, 1129],
        "required_runtime_conditions": [
            {"variable": "0x012B", "value": 1, "confidence": "scene-controller operand"},
        ],
        "state_effects": [
            {"script_id": 413, "offset": "0x0C5E", "variable": "0x0132", "value": 1},
        ],
        "transitions": ["opening/next_day_preparation"],
        "external_interaction": "The chosen guardian selects one of four night-talk branches.",
        "repeatable": False,
        "evidence": [
            {"kind": "scene call", "script_id": 413, "offset": "0x0C6A", "target": 1161},
            {"kind": "scene branch calls", "script_id": 408, "offsets": ["0x0704", "0x0720", "0x073C", "0x0758"], "targets": [1126, 1127, 1128, 1129]},
        ],
    },
    {
        "step_id": "opening/next_day_preparation",
        "player_phase": "次日准备带伙伴进入封印；提醒取钱和装备",
        "chapter": 0,
        "event_labels": ["E29"],
        "scene_script_ids": [413],
        "dialogue_script_ids": [1130],
        "required_runtime_conditions": [],
        "state_effects": [
            {"script_id": 413, "offset": "0x0CFE", "variable": "0x012D", "value": 1},
        ],
        "transitions": ["opening/meet_dragon_fang"],
        "external_interaction": None,
        "repeatable": False,
        "evidence": [
            {"kind": "scene call", "script_id": 413, "offset": "0x0D0A", "target": 1130},
            {"kind": "state write", "script_id": 413, "offset": "0x0CFE", "variable": "0x012D", "value": 1},
        ],
    },
    {
        "step_id": "opening/meet_dragon_fang",
        "player_phase": "去龙牙家会合，再到封印门口",
        "chapter": 0,
        "event_labels": ["E31", "E32"],
        "scene_script_ids": [402, 407],
        "dialogue_script_ids": [1132, 1133],
        "required_runtime_conditions": [
            {"variable": "0x012D", "value": 1, "confidence": "scene-controller operand"},
            {"variable": "0x012E", "value": 1, "confidence": "scene-controller intermediate operand"},
        ],
        "state_effects": [
            {"script_id": 402, "offset": "0x03F4", "variable": "0x012E", "value": 1},
            {"script_id": 407, "offset": "0x019E", "variable": "0x012F", "value": 1},
        ],
        "transitions": ["opening/sealed_gate_confrontation"],
        "external_interaction": "Move from Dragon Fang's home to the sealed gate.",
        "repeatable": False,
        "evidence": [
            {"kind": "scene call", "script_id": 402, "offset": "0x0400", "target": 1132},
            {"kind": "scene call", "script_id": 407, "offset": "0x01AA", "target": 1133},
        ],
    },
    {
        "step_id": "opening/sealed_gate_confrontation",
        "player_phase": "盖多挟持伙伴并要求解开封印；召唤敌人；贝尔格介入受伤",
        "chapter": 0,
        "event_labels": ["E33", "E34"],
        "scene_script_ids": [316],
        "dialogue_script_ids": [1134, 1135],
        "required_runtime_conditions": [
            {"variable": "0x012F", "value": 1, "confidence": "scene-controller prerequisite"},
        ],
        "state_effects": [
            {"script_id": 316, "offset": "0x11B8", "variable": "0x0130", "value": 1},
            {"script_id": 316, "offset": "0x1252", "variable": "0x0131", "value": 1},
        ],
        "transitions": [],
        "external_interaction": "Chapter 0 assault and at least one combat sequence; exact battle callback and post-battle successor unresolved.",
        "repeatable": False,
        "evidence": [
            {"kind": "scene call", "script_id": 316, "offset": "0x11C4", "target": 1134},
            {"kind": "scene call", "script_id": 316, "offset": "0x125E", "target": 1135},
            {"kind": "scene call", "script_id": 316, "offset": "0x1294", "target": 1200, "opcode": "0x0005"},
        ],
    },
]


def read_json(path: Path) -> Any:
    return json.loads(path.read_text(encoding="utf-8"))


def write_json(path: Path, value: Any) -> str:
    text = json.dumps(value, ensure_ascii=False, indent=2, sort_keys=False) + "\n"
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8")
    return text


def chapter_key(value: Any) -> tuple[int, int | str]:
    if isinstance(value, int):
        return (0, value)
    if value == "EX":
        return (1, 0)
    if value == "ending":
        return (2, 0)
    return (3, str(value))


def make_scene_observation(script: dict, calls: list[int] | None = None) -> dict:
    call_rows = []
    call_set = set(calls) if calls is not None else None
    for call in script["calls_observed"]:
        target = call["target_script_id"]
        if call_set is not None and target not in call_set:
            continue
        call_rows.append(call)
    return {
        "script_id": script["script_id"],
        "rom_offset": script["rom_offset"],
        "decompressed_sha256": script["decompressed_sha256"],
        "observed_calls": call_rows,
        "event_variable_writes": script["event_variable_writes_observed"],
        "event_range_writes": script["event_range_writes_observed"],
        "event_conditions": script["event_conditions_observed"],
        "interpretation": "Operand observations only; branch applicability requires VM execution or a recorded runtime trace.",
    }


def checkpoint_cutoff(entry: dict) -> int | None:
    """Return the furthest verified event-state flag in a debug checkpoint."""
    values = []
    for write in entry.get("state_range_writes", []):
        first = int(str(write["first_variable"]), 16)
        last = int(str(write["last_variable"]), 16)
        # The chapter checkpoint is the range beginning at 0x0120. Other
        # ranges in the same setup (for example 0x017F..0x0180) toggle
        # chapter-local aids and must not mask the event progression.
        if first == 0x0120 and 0x0120 <= last <= 0x01FF:
            values.append(last)
    return max(values) if values else None


def checkpoint_role(chapter: Any, entry: dict, cutoff: int | None, previous_cutoff: int | None) -> str:
    label = str(entry["event_label"])
    if chapter == "ending":
        return "ending_route"
    if chapter == 10:
        return "character_route"
    if "未使用" in label:
        return "declared_unused"
    if "通常会話" in label:
        return "optional_common_conversation"
    if label.startswith(("E6", "E9")):
        return "alternate_or_postgame_candidate"
    if cutoff is not None and previous_cutoff == cutoff:
        return "same_checkpoint_as_previous"
    return "primary_sequence"


def build_checkpoint_flows(chapter_entries: list[dict], chapters: list[dict]) -> list[dict]:
    flows = []
    for chapter in chapters:
        chapter_id = chapter["chapter"]
        entries = [entry for entry in chapter_entries if entry["chapter"] == chapter_id]
        checkpoints = []
        previous_cutoff = None
        for menu_position, entry in enumerate(entries):
            cutoff = checkpoint_cutoff(entry)
            role = checkpoint_role(chapter_id, entry, cutoff, previous_cutoff)
            checkpoints.append({
                "menu_position": menu_position,
                "event_id": f"{chapter_id}:{entry['event_label']}",
                "event_label": entry["event_label"],
                "scene_script_ids": entry["scene_script_ids"],
                "checkpoint_state_writes": {
                    "variable_writes": entry["state_writes"],
                    "range_writes": entry["state_range_writes"],
                    "furthest_event_flag": f"0x{cutoff:04X}" if cutoff is not None else None,
                },
                "route_role": role,
                "normal_trigger_status": "unresolved",
                "evidence_level": "developer-menu-index",
            })
            if cutoff is not None:
                previous_cutoff = cutoff
        primary_cutoffs = [
            int(checkpoint["checkpoint_state_writes"]["furthest_event_flag"], 16)
            for checkpoint in checkpoints
            if checkpoint["route_role"] == "primary_sequence"
            and checkpoint["checkpoint_state_writes"]["furthest_event_flag"] is not None
        ]
        flows.append({
            "chapter": chapter_id,
            "display_label": chapter["display_label"],
            "status": "checkpoint_index_only",
            "ordering_basis": (
                "Developer chapter menu order, with monotonic saved event-state flag cutoffs "
                "retained as corroboration. Normal world triggers, choices, combat callbacks "
                "and return points remain unresolved."
            ),
            "primary_sequence_monotonic": all(
                left <= right for left, right in zip(primary_cutoffs, primary_cutoffs[1:])
            ),
            "checkpoints": checkpoints,
        })
    return flows


def build_timeline() -> dict:
    manifest = read_json(EVENTS / "manifest.json")
    chapter_entries = read_json(EVENTS / "chapter_events.json")
    scripts = {item["script_id"]: item for item in read_json(EVENTS / "scripts.json")}
    resources = read_json(ROOT / "analysis" / "sc2_resource_audit" / "inventory.json")
    maps = read_json(ROOT / "analysis" / "sc2_resource_audit" / "maps.json")["maps"]

    chapter_order = sorted({entry["chapter"] for entry in chapter_entries}, key=chapter_key)
    chapters = []
    for chapter in chapter_order:
        values = [entry for entry in chapter_entries if entry["chapter"] == chapter]
        if isinstance(chapter, int):
            display = f"第{chapter}话"
        elif chapter == "EX":
            display = "EX"
        else:
            display = "结局"
        chapters.append({
            "chapter": chapter,
            "display_label": display,
            "event_count": len(values),
            "source_menu_order": [entry["event_label"] for entry in values],
            "player_route_status": "opening_partial_only" if chapter == 0 else "not_reconstructed",
            "checkpoint_flow_status": "complete_event_index_available",
        })

    events = []
    for menu_index, entry in enumerate(chapter_entries):
        chapter = entry["chapter"]
        event_id = f"{chapter}:{entry['event_label']}"
        events.append({
            "event_id": event_id,
            "chapter": chapter,
            "event_label": entry["event_label"],
            "entry_kind": entry["entry_kind"],
            "source_menu_index": menu_index,
            "debug_menu": {
                "script_id": entry["debug_script_id"],
                "menu_offset": entry["menu_offset"],
                "branch_offset": entry["branch_offset"],
            },
            "scene_script_ids": entry["scene_script_ids"],
            "entry": {
                "trigger": None,
                "coordinates": None,
                "interaction_target": None,
                "status": "unresolved",
            },
            "prerequisites": {
                "runtime_flag_expression": None,
                "debug_checkpoint_injected_state": {
                    "variable_writes": entry["state_writes"],
                    "range_writes": entry["state_range_writes"],
                    "is_not_a_proven_player_prerequisite": True,
                },
                "status": "unresolved",
            },
            "choices": None,
            "combat": {
                "required": None,
                "callback_script_id": None,
                "victory_successor": None,
                "defeat_successor": None,
                "status": "unresolved",
            },
            "outcomes": None,
            "transitions": {
                "next_event_ids": [],
                "return_point": None,
                "status": "unresolved",
            },
            "scene_observation_refs": [
                {"script_id": script_id, "timeline_section": "scene_scripts"}
                for script_id in entry["scene_script_ids"]
            ],
            "evidence_level": "developer-menu-index",
            "unresolved": [
                "world trigger coordinates and interaction target",
                "runtime prerequisites and choice branches",
                "combat callback and win/loss successors",
                "return point and subsequent event",
            ],
        })

    scene_script_ids = sorted({sid for entry in chapter_entries for sid in entry["scene_script_ids"]})
    scene_inventory = []
    for script_id in scene_script_ids:
        script = scripts[script_id]
        chapter_refs = []
        for entry in chapter_entries:
            if script_id in entry["scene_script_ids"]:
                chapter_refs.append({
                    "event_id": f"{entry['chapter']}:{entry['event_label']}",
                    "chapter": entry["chapter"],
                    "event_label": entry["event_label"],
                })
        scene_inventory.append({
            **make_scene_observation(script),
            "event_entries": chapter_refs,
        })

    opening = {
        "route_id": "sc2/chapter-0/opening",
        "label": "第0话开场至封印门袭击",
        "status": "partial_verified",
        "ordering_basis": [
            "verified boot and scene call edges",
            "scene condition operands",
            "state writes",
            "recorded runtime movement through the bridge scene",
        ],
        "scope_limits": [
            "The rescue battle callback byte is not isolated.",
            "World-space trigger coordinates and NPC interaction rectangles remain unresolved.",
            "The route stops at the E33/E34 sealed-gate confrontation because battle outcomes and successors are unresolved.",
            "Branches are mutually exclusive where one guardian-specific dialogue is selected.",
        ],
        "steps": OPENING_STEPS,
    }

    checkpoint_flows = build_checkpoint_flows(chapter_entries, chapters)

    top = {
        "schema_version": 2,
        "generator": "scripts/build_sc2_timeline_ledger.py",
        "source": {
            "rom_sha256": manifest["source_sha256"],
            "psi3_archive": manifest["archive"],
            "nonempty_script_count": manifest["nonempty_script_count"],
            "debug_event_entry_count": manifest["debug_event_entry_count"],
        },
        "scope": "Evidence ledger for the BSKJ SC2 ROM. This is not a complete PSI3 VM or a claim of full-story playthrough.",
        "ordering_policy": {
            "developer_menu_index": "Preserved for navigation only; never treated as player chronology.",
            "chapter_checkpoint_flow": (
                "Groups all developer entries by chapter and preserves their menu order. "
                "Increasing event-state checkpoint cutoffs are retained as supporting evidence, "
                "but do not substitute for an observed normal-world trigger."
            ),
            "script_call_offset": "Preserved as bytecode evidence; never treated as a scene-wide chronological order.",
            "next_event_ids": "Remain empty until a runtime condition or recorded trace proves the edge.",
        },
        "evidence_levels": {
            "rom-bytecode": "An operand, call, or state write directly observed in decompressed PSI3 bytes.",
            "developer-menu-index": "A real developer event entry, without proof of its normal player trigger.",
            "runtime-observed": "Confirmed in a recorded mGBA playthrough.",
            "inferred-boundary": "Supported by adjacent evidence but the exact callback remains unknown.",
        },
        "stats": {
            "chapters": len(chapters),
            "event_entries": len(events),
            "scene_scripts": len(scene_inventory),
            "maps": len(maps),
            "resource_inventory_entries": len(resources["resources"]),
            "checkpoint_flows": len(checkpoint_flows),
            "checkpoint_entries": sum(len(flow["checkpoints"]) for flow in checkpoint_flows),
        },
        "chapters": chapters,
        "events": events,
        "scene_scripts": scene_inventory,
        "checkpoint_flows": checkpoint_flows,
        "known_routes": [opening],
    }
    return top


def build_map_bindings(timeline: dict) -> dict:
    maps_source = read_json(ROOT / "analysis" / "sc2_resource_audit" / "maps.json")
    scene_source = read_json(EVENTS / "chapter_events.json")
    scene_ids = sorted({sid for item in scene_source for sid in item["scene_script_ids"]})
    rom = ROM_PATH.read_bytes()
    rom_sha256 = hashlib.sha256(rom).hexdigest()
    if rom_sha256 != maps_source["source_rom_sha256"]:
        raise ValueError("Local SC2 ROM does not match the audited map resource hash")

    pointer_refs = {}
    for map_record in maps_source["maps"]:
        resource_id = f"md:{map_record['md_index']:03d}"
        needle = struct.pack("<I", int(map_record["rom_offset"], 16) + 0x08000000)
        offsets = []
        cursor = 0
        while True:
            found = rom.find(needle, cursor)
            if found < 0:
                break
            offsets.append(found)
            cursor = found + 1
        pointer_refs[resource_id] = [f"0x{offset:08X}" for offset in offsets]

    map_resources = []
    for map_record in maps_source["maps"]:
        resource_id = f"md:{map_record['md_index']:03d}"
        map_resources.append({
            "resource_id": resource_id,
            "md_index": map_record["md_index"],
            "rom_offset": map_record["rom_offset"],
            "decompressed_sha256": map_record["decompressed_sha256"],
            "native_cell_pixels": map_record["native_cell_pixels"],
            "columns": map_record["columns"],
            "rows": map_record["rows"],
            "native_size": [map_record["native_width"], map_record["native_height"]],
            "preview_file": map_record["preview_file"],
            "storage_adjacency_only": {
                "preceding_sc4_offsets": map_record["immediately_preceding_sc4_offsets"],
                "preceding_cg4_run_offsets": map_record["preceding_cg4_run_offsets"],
                "used_as_binding_evidence": False,
            },
            "direct_cpu_pointer_references": {
                "rom_offsets": pointer_refs[resource_id],
                "interpretation": "A pointer-shaped ROM reference is diagnostic only; it does not prove a room descriptor or runtime use.",
            },
            "room_binding": {
                "room_id": None,
                "room_name": None,
                "scene_script_ids": [],
                "spawn_points": None,
                "exits": None,
                "npc_placements": None,
                "status": "unresolved",
            },
            "raw_attributes": {
                "semantics": map_record["attribute_semantics"],
                "values": map_record["values"],
                "attributes_file": map_record["attributes_file"],
            },
        })

    return {
        "schema_version": 1,
        "generator": "scripts/build_sc2_timeline_ledger.py",
        "source": {
            "rom_sha256": rom_sha256,
            "map_archive": "0x00C099C0",
            "map_count": len(map_resources),
            "scene_script_ids_from_event_index": scene_ids,
        },
        "scope": "Lossless map-resource and scene-reference ledger. Room descriptors, exits, NPC IDs, and scene-to-map bindings remain unresolved.",
        "validation": {
            "map_magic": "MD  ",
            "native_cell_pixels": 8,
            "md_header_rule": "columns at 0x10, rows at 0x11, dataBytes at 0x12, dataOffset at 0x14",
            "all_maps_passed": all(
                map_record["data_bytes"] == map_record["columns"] * map_record["rows"] * 2
                for map_record in maps_source["maps"]
            ),
            "resource_pointer_scan": {
                "searched": "ROM for little-endian 0x08000000 + MD ROM offset",
                "resources_with_references": {
                    resource_id: offsets
                    for resource_id, offsets in pointer_refs.items()
                    if offsets
                },
                "result": "Pointer-shaped references are diagnostic only and are insufficient to establish room descriptors.",
            },
        },
        "scene_inventory": [
            {
                "script_id": item["script_id"],
                "event_entries": item["event_entries"],
                "rom_offset": item["rom_offset"],
                "map_binding": {
                    "map_resource_ids": [],
                    "entry_coordinates": None,
                    "exits": None,
                    "status": "unresolved",
                },
            }
            for item in timeline["scene_scripts"]
        ],
        "maps": map_resources,
        "known_results": {
            "map_binary_data_preserved": True,
            "map_dimensions_decoded": True,
            "map_names_decoded": False,
            "room_ids_decoded": False,
            "scene_to_map_bindings_decoded": False,
            "exits_decoded": False,
            "npc_identity_bindings_decoded": False,
        },
    }


def render_markdown(timeline: dict, map_bindings: dict) -> str:
    stats = timeline["stats"]
    lines = [
        "# 《铸剑物语2》玩家时间线与地图台账",
        "",
        "本文件由 `scripts/build_sc2_timeline_ledger.py` 从 BSKJ ROM 解包产物生成。它区分真实 ROM 操作数、开发章节菜单入口、运行观察和推断边界。事件编号与字节偏移只用于导航，不作为玩家顺序。",
        "",
        "## 当前覆盖",
        "",
        f"- 章节／路线组：**{stats['chapters']}**",
        f"- 开发事件入口：**{stats['event_entries']}**",
        f"- 被事件入口引用的场景脚本：**{stats['scene_scripts']}**",
        f"- MD 地图资源：**{stats['maps']}**",
        f"- 已记录场景到地图绑定：**0**",
        f"- 章节检查点链：**{stats['checkpoint_flows']} 组 / {stats['checkpoint_entries']} 个入口**",
        "",
        "机器可读文件：",
        "",
        "- `player_timeline.json`：逐入口证据、全篇章节检查点链、尚未解析字段与第 0 话已知顺序。",
        "- `CHECKPOINT_FLOW.md`：第 0～12 话、EX 与结局的逐章检查点入口；只记录 ROM 能证明的顺序，不猜世界触发。",
        "- `map_bindings.json`：全部 MD 资源、场景引用与未解析绑定。",
        "- `player_timeline.schema.json`：时间线结构约束。",
        "",
        "## 已建立顺序的第 0 话开场",
        "",
        "| 阶段 | 场景 | 剧情脚本 | 玩家可见流程 | 下一次跳转 |",
        "|---|---|---|---|---|",
    ]
    for step in timeline["known_routes"][0]["steps"]:
        scenes = ", ".join(str(value) for value in step["scene_script_ids"]) or "—"
        dialogue = ", ".join(str(value) for value in step["dialogue_script_ids"]) or "事件战斗"
        next_steps = ", ".join(f"`{value}`" for value in step["transitions"]) or "未解析"
        phase = step["player_phase"].replace("|", "／")
        lines.append(f"| `{step['step_id']}` | {scenes} | {dialogue} | {phase} | {next_steps} |")
    pointer_resources = map_bindings["validation"]["resource_pointer_scan"]["resources_with_references"]
    pointer_summary = ", ".join(
        f"{resource_id}（{len(offsets)} 处）" for resource_id, offsets in pointer_resources.items()
    ) or "无"
    lines.extend([
        "",
        "这一路线只覆盖到第 0 话封印门袭击。救助战斗的具体回调、全部世界坐标触发、胜败后继与返村点仍为空值，不能在独立引擎里用相邻脚本号填空。",
        "",
        "## 全篇章节检查点链",
        "",
        "下表把第 0～12 话、EX 与结局的全部开发事件入口按章节保留顺序。`→` 之间的先后由章节菜单顺序和递增的事件状态检查点共同支持；`E60/E90+`、通常会话、未使用项、第 10 话角色路线和结局另标为分支候选。世界坐标触发、选择条件、战斗回调与返村点仍未解码，详见 [CHECKPOINT_FLOW.md](CHECKPOINT_FLOW.md)。",
        "",
        "| 章节 | 入口链 | 主序列状态单调 |",
        "|---|---|---|",
    ])
    for flow in timeline["checkpoint_flows"]:
        labels = " → ".join(
            f"`{checkpoint['event_label']}`" for checkpoint in flow["checkpoints"]
        )
        lines.append(
            f"| {flow['display_label']} | {labels} | "
            f"{'是' if flow['primary_sequence_monotonic'] else '否（含独立分支）'} |"
        )
    lines.extend([
        "",
        "## 全篇入口状态",
        "",
        "| 章节 | 入口数 | 玩家路线状态 |",
        "|---|---:|---|",
    ])
    status_labels = {
        "opening_partial_only": "仅第 0 话开场部分建立",
        "not_reconstructed": "已有入口，尚未重建玩家顺序",
    }
    for chapter in timeline["chapters"]:
        lines.append(
            f"| {chapter['display_label']} | {chapter['event_count']} | "
            f"{status_labels.get(chapter['player_route_status'], chapter['player_route_status'])} |"
        )
    lines.extend([
        "",
        "## 地图结论",
        "",
        "- 201 份 `MD  ` 资源的尺寸和逐格 u16 属性值已无损保留。",
        "- 资源前后的 CG4／SC4 只是存储邻接，不能作为房间图层或出口证据。",
        f"- 直接扫描 `0x08000000 + MD offset` 指针命中：{pointer_summary}；这仍不足以还原房间描述符。",
        "- 房间 ID、名称、入口坐标、出口事件、NPC 身份和场景到地图的绑定必须继续通过运行时追踪／描述符解码确认。",
        "",
        "这些数据的作用是防止后续 agent 再把资源序号、图片外观或事件菜单顺序冒充原作玩家流程；它还不是完整 PSI3 VM。",
    ])
    return "\n".join(lines) + "\n"


def render_checkpoint_markdown(timeline: dict) -> str:
    lines = [
        "# 《铸剑物语2》全篇事件检查点链",
        "",
        "本文件由 `scripts/build_sc2_timeline_ledger.py` 生成。它整理 ROM 开发章节事件菜单中的全部 301 个入口，并把每章入口顺序与保存状态检查点放在一起，供按玩家路线重建时核对。",
        "",
        "这里的顺序证据有两项：开发菜单中的章节内排列，以及多数主事件逐项递增的 `0x0120..` 事件状态范围。它仍不能单独证明正常游玩中的世界坐标、对话选择、战斗胜负、返回点和场景到地图绑定；这些字段保持未解析，不能按资源邻接或脚本编号补猜。",
        "",
        "## 角色路线与结局",
        "",
        "- 第 10 话按护卫兽、奥尔卡、塔坦、リンリ、ガブリオ、ニーニャ六条入口组织，不应串成一条主序。",
        "- 结局含工作人员名单与六类角色结局，均为互相独立的入口。",
        "- `E60`、`E90` 以后等项目保留为支线、终局或开发检查点候选；在没有运行时证据前不强行并入普通主线。",
        "",
    ]
    role_labels = {
        "primary_sequence": "主序列检查点",
        "same_checkpoint_as_previous": "与上一项共用检查点",
        "optional_common_conversation": "通常会话",
        "declared_unused": "菜单标注未使用",
        "alternate_or_postgame_candidate": "E60／E90+ 候选分支",
        "character_route": "角色路线",
        "ending_route": "结局路线",
    }
    for flow in timeline["checkpoint_flows"]:
        lines.extend([
            f"## {flow['display_label']}",
            "",
            f"- 状态：`{flow['status']}`",
            f"- 主序列检查点单调：**{'是' if flow['primary_sequence_monotonic'] else '否（含独立分支或重复检查点）'}**",
            "",
            "| # | 入口 | 场景脚本 | 状态检查点 | 归类 |",
            "|---:|---|---|---|---|",
        ])
        for checkpoint in flow["checkpoints"]:
            scenes = ", ".join(str(value) for value in checkpoint["scene_script_ids"]) or "未引用"
            furthest = checkpoint["checkpoint_state_writes"]["furthest_event_flag"] or "未写事件范围"
            lines.append(
                f"| {checkpoint['menu_position'] + 1} | `{checkpoint['event_label']}` | "
                f"{scenes} | `{furthest}` | {role_labels[checkpoint['route_role']]} |"
            )
        lines.append("")
    lines.extend([
        "## 仍待运行时确认",
        "",
        "- 每个入口的正常地图、坐标与交互对象。",
        "- 选择分支、道具／角色条件以及重复进入行为。",
        "- 战斗脚本、胜败后继与返村／夜间阶段。",
        "- 201 份 MD 地图资源到事件场景、出生点和出口的绑定。",
        "",
    ])
    return "\n".join(lines)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="fail if generated artifacts are stale")
    args = parser.parse_args()

    timeline = build_timeline()
    map_bindings = build_map_bindings(timeline)
    outputs = {
        TIMELINE_PATH: json.dumps(timeline, ensure_ascii=False, indent=2) + "\n",
        MAP_BINDINGS_PATH: json.dumps(map_bindings, ensure_ascii=False, indent=2) + "\n",
        MARKDOWN_PATH: render_markdown(timeline, map_bindings),
        CHECKPOINTS_PATH: render_checkpoint_markdown(timeline),
    }
    if args.check:
        stale = []
        for path, expected in outputs.items():
            if not path.exists() or path.read_text(encoding="utf-8") != expected:
                stale.append(str(path.relative_to(ROOT)))
        if stale:
            raise SystemExit("TLD_STALE " + " ".join(stale))
        print(
            "TLD_CHECK_PASS "
            f"events={len(timeline['events'])} "
            f"scenes={len(timeline['scene_scripts'])} "
            f"maps={len(map_bindings['maps'])} "
            f"checkpoints={timeline['stats']['checkpoint_entries']}"
        )
        return 0

    for path, content in outputs.items():
        path.write_text(content, encoding="utf-8")
    digest = hashlib.sha256(outputs[TIMELINE_PATH].encode("utf-8")).hexdigest()
    print(
        "TLD_BUILD_PASS "
        f"events={len(timeline['events'])} "
        f"scenes={len(timeline['scene_scripts'])} "
        f"maps={len(map_bindings['maps'])} "
        f"checkpoints={timeline['stats']['checkpoint_entries']} "
        f"timeline_sha256={digest}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
