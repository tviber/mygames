#!/usr/bin/env python3
"""Validate the generated SC2 timeline ledger without inventing missing data."""

from __future__ import annotations

import json
from pathlib import Path

import build_sc2_timeline_ledger as builder


def main() -> int:
    timeline = json.loads(builder.TIMELINE_PATH.read_text(encoding="utf-8"))
    maps = json.loads(builder.MAP_BINDINGS_PATH.read_text(encoding="utf-8"))
    source_events = json.loads((builder.EVENTS / "chapter_events.json").read_text(encoding="utf-8"))
    source_scripts = json.loads((builder.EVENTS / "scripts.json").read_text(encoding="utf-8"))

    assert timeline["schema_version"] == 2
    assert timeline["stats"]["event_entries"] == len(source_events) == len(timeline["events"])
    assert len({event["event_id"] for event in timeline["events"]}) == len(source_events)
    assert len({script["script_id"] for script in source_scripts}) == timeline["source"]["nonempty_script_count"]
    assert timeline["stats"]["checkpoint_flows"] == len(timeline["checkpoint_flows"]) == len(timeline["chapters"])
    assert timeline["stats"]["checkpoint_entries"] == len(source_events)
    assert sum(len(flow["checkpoints"]) for flow in timeline["checkpoint_flows"]) == len(source_events)
    for chapter, flow in zip(timeline["chapters"], timeline["checkpoint_flows"]):
        assert chapter["chapter"] == flow["chapter"]
        assert [entry["event_label"] for entry in flow["checkpoints"]] == chapter["source_menu_order"]
        assert all(checkpoint["normal_trigger_status"] == "unresolved" for checkpoint in flow["checkpoints"])

    script_ids = {script["script_id"] for script in source_scripts}
    for event in timeline["events"]:
        assert all(script_id in script_ids for script_id in event["scene_script_ids"])
        assert event["entry"]["trigger"] is None
        assert event["prerequisites"]["runtime_flag_expression"] is None
        assert event["choices"] is None
        assert event["outcomes"] is None
        assert event["transitions"]["next_event_ids"] == []

    route = timeline["known_routes"][0]
    assert route["status"] == "partial_verified"
    assert route["steps"][0]["step_id"] == "opening/new_game"
    assert route["steps"][-1]["step_id"] == "opening/sealed_gate_confrontation"
    assert any(step.get("evidence_confidence") == "inferred from two adjacent dialogue boundaries; exact combat callback unresolved" for step in route["steps"])

    assert maps["validation"]["all_maps_passed"] is True
    assert maps["validation"]["resource_pointer_scan"]["resources_with_references"] == {
        "md:162": ["0x00EFF290"]
    }
    assert len(maps["maps"]) == 201
    assert len(timeline["scene_scripts"]) == len(maps["scene_inventory"])
    for map_record in maps["maps"]:
        binding = map_record["room_binding"]
        assert binding["room_id"] is None
        assert binding["scene_script_ids"] == []
        assert binding["spawn_points"] is None
        assert binding["exits"] is None
        assert binding["npc_placements"] is None
    for scene in maps["scene_inventory"]:
        assert scene["map_binding"]["map_resource_ids"] == []
        assert scene["map_binding"]["entry_coordinates"] is None
        assert scene["map_binding"]["exits"] is None

    expected_timeline = builder.build_timeline()
    expected_maps = builder.build_map_bindings(expected_timeline)
    assert timeline == expected_timeline
    assert maps == expected_maps

    print(
        "SC2_TIMELINE_LEDGER_PASS "
        f"events={len(timeline['events'])} "
        f"scenes={len(timeline['scene_scripts'])} "
        f"maps={len(maps['maps'])} "
        f"opening_steps={len(route['steps'])} "
        f"checkpoints={timeline['stats']['checkpoint_entries']} "
        "unresolved_fields_null=true"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
