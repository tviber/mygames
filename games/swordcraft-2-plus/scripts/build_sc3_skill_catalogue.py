#!/usr/bin/env python3
"""Build companion preparation metadata and exact source glyphs; no ROM edits."""
from __future__ import annotations

import hashlib
import json
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]


def build() -> dict:
    source_path = ROOT / "analysis/sc3_skill_actions.json"
    source = json.loads(source_path.read_text())
    forging = json.loads((ROOT / "analysis/sc3_forging_rules.json").read_text())
    names = {row["id"]: row for row in forging["arts"]}
    target = ROOT / "godot/assets/sc3_skill_names"
    target.mkdir(parents=True, exist_ok=True)
    rows = []
    for art in source["arts"]:
        if not art["source_player_usable"]:
            continue
        name = names[art["id"]]
        assert art["name_raw_hex"] == name["name_raw_hex"]
        # Preserve the authoritative glyph mask; use the host menu's light ink.
        # The older Unicode decoder is diagnostic and never draws the name.
        with Image.open(ROOT / name["name_image"]) as original:
            original = original.convert("RGBA")
            image = Image.new("RGBA", original.size, (236, 232, 219, 0))
            image.putalpha(original.getchannel("A"))
            image.save(target / f"{art['id']:03d}.png")
        rows.append({
            "id": art["id"],
            "name_diagnostic": art["name_diagnostic"],
            "name_texture": f"res://assets/sc3_skill_names/{art['id']:03d}.png",
            "name_raw_hex": art["name_raw_hex"],
            "weapon_mask": art["weapon_mask"],
            "weapons": art["weapons"],
            "dur_cost": art["dur_cost"],
            "recipes": [[part["sc3_item_id"] for part in recipe] for recipe in art["recipes"] if recipe],
            "effect_kind": art["effect"]["kind"],
            "same_semantic_sc2_id": art["same_semantic_sc2_id"],
            "source_player_usable": True,
            "battle_ready": False,
            "acquisition_verified": False,
        })
    assert len(rows) == 44 and [row["id"] for row in rows] == list(range(44))
    return {
        "schema_version": 1,
        "source_sc2_sha256": source["source_sc2_sha256"],
        "source_sc3_sha256": source["source_sc3_sha256"],
        "evidence_sha256": hashlib.sha256(source_path.read_bytes()).hexdigest(),
        "status": "companion preparation only; no skill activation or automatic acquisition",
        "arts": rows,
    }


if __name__ == "__main__":
    result = build()
    output = ROOT / "godot/data/sc3_skill_catalogue.json"
    output.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
    print(f"SC3_SKILL_CATALOGUE_READY arts={len(result['arts'])} output={output}")
