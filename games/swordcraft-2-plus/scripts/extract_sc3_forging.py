#!/usr/bin/env python3
"""Extract SC3 workshop rules from the local ROM, with executable references.

No game, ROM, SRAM, native host or patch files are changed.  Default extraction
uses the Python standard library plus the project's existing text decoder.
``--verify-runtime`` additionally executes original Thumb functions in the
bundled mGBA libretro core using an in-memory, disposable ARM bootstrap.
"""

from __future__ import annotations

import argparse
from collections import Counter
from dataclasses import dataclass, replace
import hashlib
import json
from pathlib import Path
import struct

from extract_sc3_database import decode_sc3_str, load_sc3_rom


ROOT = Path(__file__).resolve().parent.parent
ITEM_BASE, ITEM_STRIDE = 0xBBCA9C, 0x54
WEAPON_BASE, WEAPON_STRIDE = 0xBC1E9C, 0x58
ART_BASE, EFFECT_BASE, RECIPE_STRIDE = 0xBC81DC, 0xBC9100, 0x44
STAT_KEYS = ("atk", "def", "agl", "dur")
LOW_PERCENT = (0, 0, 5, 5, 10, 10, 15, 15, 20, 20)
HIGH_PERCENT = (0, 5, 10, 15, 20, 25, 30, 35, 40, 45)
FULL_TEC_PERCENT = (5, 10, 15, 20, 25, 30, 35, 40, 45, 50)


def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def signed16(value: int) -> int:
    return ((value + 0x8000) & 0xFFFF) - 0x8000


def trunc_div(numerator: int, denominator: int) -> int:
    """ARM signed integer division truncates toward zero, unlike Python //."""
    return (-1 if numerator < 0 else 1) * (abs(numerator) // denominator)


def clamp_stats(values) -> tuple[int, int, int, int]:
    lower = (0, 0, -128, 1)
    return tuple(max(lower[i], min(999, signed16(int(v)))) for i, v in enumerate(values))


def slot_limit(forge_level: int) -> int:
    """Original menu gates: level 1, 2 and 4 unlock slots 1, 2 and 3."""
    if not 0 <= forge_level <= 9:
        raise ValueError("SC3 forge level must be 0..9")
    return 0 if forge_level == 0 else 1 if forge_level == 1 else 2 if forge_level < 4 else 3


def sharpen_points(forge_level: int) -> int:
    if not 0 <= forge_level <= 9:
        raise ValueError("SC3 forge level must be 0..9")
    return 0 if forge_level < 3 else 1 if forge_level <= 6 else forge_level - 5


def inheritance_rate_q12(forge_level: int, tec: int) -> int:
    """Return percentage *4096, matching ROM0x15B2A..15BFC exactly."""
    if not 0 <= forge_level <= 9 or not 0 <= tec <= 255:
        raise ValueError("SC3 forge level must be 0..9 and TEC 0..255")
    if tec == 255:
        return FULL_TEC_PERCENT[forge_level] << 12
    start, end = LOW_PERCENT[forge_level] << 12, HIGH_PERCENT[forge_level] << 12
    fraction = (tec << 12) // 254
    return start + trunc_div((end - start) * fraction, 4096)


@dataclass(frozen=True)
class WeaponInstance:
    weapon_id: int
    persistent: tuple[int, int, int, int]
    displayed: tuple[int, int, int, int]
    current_dur: int
    slots: tuple[int, int, int] = (255, 255, 255)
    tec: int = 0
    art_id: int = 255
    effect_id: int = 255
    quality_flag: int = 0
    flags: int = 0
    byte_1b: int = 0


def recalculate(instance: WeaponInstance, material_deltas: dict[int, tuple[int, int, int, int]]) -> WeaponInstance:
    """ROM0x15E3C: clamp base, then add/clamp each occupied slot in order.

    This deliberately does not refill current DUR.  The menu fills it only when
    applying enhancement, and clamps it downward when removing enhancement.
    """
    stats = clamp_stats(instance.persistent)
    for item_id in instance.slots:
        if item_id != 255:
            if item_id not in material_deltas:
                raise ValueError(f"No source-ROM delta record for material {item_id}")
            stats = clamp_stats(a + b for a, b in zip(stats, material_deltas[item_id]))
    return replace(instance, displayed=stats)


def apply_enhancement(instance: WeaponInstance, slots: tuple[int, int, int], forge_level: int,
                      inventory: dict[int, int], material_deltas: dict[int, tuple[int, int, int, int]],
                      art_id: int = 255, effect_id: int = 255) -> tuple[WeaponInstance, dict[int, int]]:
    """Apply valid new slots. Caller must choose a ROM-recipe-valid art/effect.

    Existing occupied slots are retained, as in the original slot menu.  The
    original new-slot inventory deduction is one per occupied newly supplied
    slot.  No gold is charged by this transaction.
    """
    if len(slots) != 3 or sum(v != 255 for v in slots) > slot_limit(forge_level):
        raise ValueError("Selected slots exceed the SC3 forge-level limit")
    needs = Counter()
    for before, after in zip(instance.slots, slots):
        if before != 255 and before != after:
            raise ValueError("Occupied slots require the separate enhancement-removal operation")
        if before == 255 and after != 255:
            if after not in material_deltas:
                raise ValueError("Invalid SC3 enhancement material")
            needs[after] += 1
    if any(inventory.get(i, 0) < n for i, n in needs.items()):
        raise ValueError("Insufficient SC3 enhancement material inventory")
    quantities = dict(inventory)
    for i, n in needs.items():
        quantities[i] = quantities.get(i, 0) - n
    result = recalculate(replace(instance, slots=tuple(slots), art_id=art_id, effect_id=effect_id), material_deltas)
    return replace(result, current_dur=result.displayed[3]), quantities


def remove_enhancement(instance: WeaponInstance, inventory: dict[int, int],
                       material_deltas: dict[int, tuple[int, int, int, int]]) -> tuple[WeaponInstance, dict[int, int]]:
    """ROM0x15D34: refund one per slot, capped99, clear art/effect/TEC."""
    quantities = dict(inventory)
    for item_id in instance.slots:
        if item_id != 255:
            quantities[item_id] = min(99, quantities.get(item_id, 0) + 1)
    result = recalculate(replace(instance, slots=(255, 255, 255), art_id=255, effect_id=255, tec=0), material_deltas)
    return replace(result, current_dur=min(result.current_dur, result.displayed[3])), quantities


def dismantle(instance: WeaponInstance, weapon_class: int, forge_level: int) -> WeaponInstance:
    """ROM0x15AA4: replace with class blank240..245 and inherit displayed stats.

    Attached materials are consumed; they are refunded only by the different
    enhancement-removal operation.  The source function does not refill DUR.
    """
    if not 2 <= weapon_class <= 7:
        raise ValueError("SC3 weapon class must be 2..7")
    rate = inheritance_rate_q12(forge_level, instance.tec)
    inherited = [trunc_div(v * rate, 100 << 12) for v in instance.displayed]
    inherited[2] = max(0, inherited[2])
    displayed = clamp_stats(inherited)
    keep_effects = instance.tec == 255 and forge_level >= 5
    return WeaponInstance(weapon_id=240 + weapon_class - 2, persistent=(0, 0, 0, 0),
                          displayed=displayed, current_dur=0, tec=0,
                          art_id=instance.art_id if keep_effects else 255,
                          effect_id=instance.effect_id if keep_effects else 255, flags=1)


def sharpen(instance: WeaponInstance, forge_level: int, allocation: tuple[int, int, int, int],
            material_deltas: dict[int, tuple[int, int, int, int]]) -> WeaponInstance:
    """SC3 強刃: allocate 1..4 points, multiplier ATK2 DEF3 AGL1 DUR5; TEC=0."""
    if instance.tec != 255 or any(n < 0 for n in allocation) or sum(allocation) != sharpen_points(forge_level) or not sum(allocation):
        raise ValueError("Sharpen requires TEC255 and exact unlocked point allocation")
    permanent = list(instance.persistent)
    # The original DUR persistent setter allows zero; recalc enforces DUR>=1.
    lower = (0, 0, -128, 0)
    for n, factor in enumerate((2, 3, 1, 5)):
        permanent[n] = max(lower[n], min(999, signed16(permanent[n] + allocation[n] * factor)))
    return recalculate(replace(instance, persistent=tuple(permanent), tec=0), material_deltas)


def reforge(blank: WeaponInstance, weapon: dict, *, alternate_quality: bool = False,
            guardian_present: bool = True) -> WeaponInstance:
    """ROM0x8770C: combine a class blank's displayed stats and new recipe.

    The UI chooses one of the old/new art and effect candidates afterwards.
    Here the default recipe choices are returned; callers can offer the carried
    blank choices too. Ore consumption is one source recipe ore, outside this
    pure per-instance operation. The original code permits only same-class
    blanks. The unusual no-guardian path halves positive combined stats.
    """
    if blank.weapon_id != 240 + int(weapon["weapon_class"]) - 2:
        raise ValueError("Reforge requires a same-class SC3 blank")
    initial = weapon["alternate_quality_initial_stats" if alternate_quality else "normal_initial_stats"]
    combined = [signed16(blank.displayed[i] + initial[key]) for i, key in enumerate(STAT_KEYS)]
    if not guardian_present:
        combined = [trunc_div(v, 2) if v > 0 else v for v in combined]
    persistent = tuple(max((0, 0, -128, 0)[i], min(999, v)) for i, v in enumerate(combined))
    return WeaponInstance(weapon_id=weapon["id"], persistent=persistent, displayed=clamp_stats(combined),
                          current_dur=max(1, min(999, combined[3])), tec=blank.tec,
                          art_id=weapon["default_art_id_30"], effect_id=weapon["default_effect_id_2F"],
                          quality_flag=int(alternate_quality), flags=0)


def matching_recipes(slots, recipe_records: list[dict], weapon_class: int | None = None) -> list[dict]:
    """ROM0x6333C/635DC: multiset inclusion, at most one recipe per result.

    Recipe0 is preferred over recipe1, even if both match.  Arts additionally
    require the corresponding weapon-class bit.  All-empty input produces [];
    the original C routine's sentinel return value for it is255, not count0.
    """
    selected = Counter(v for v in slots if v != 255)
    if not selected:
        return []
    matches = []
    for row in recipe_records:
        if weapon_class is not None and not (row["weapon_mask"] & (1 << (weapon_class - 2))):
            continue
        for variant, raw in enumerate(row["recipes"]):
            requirements = Counter(v for v in raw if v != 255)
            if requirements and all(selected[v] >= count for v, count in requirements.items()):
                matches.append({"id": row["id"], "recipe_variant": variant})
                break
    return matches


def extract(rom: bytes) -> dict:
    if rom[0xAC:0xB0] != b"B3CJ" or struct.unpack_from("<I", rom, 0x637F0)[0] != 0x08000000 + WEAPON_BASE:
        raise ValueError("Unrecognized SC3 ROM / data-table layout")
    if tuple(rom[0xB8018C:0xB80196]) != LOW_PERCENT or tuple(rom[0xB80196:0xB801A0]) != HIGH_PERCENT or tuple(rom[0xB801A0:0xB801AA]) != FULL_TEC_PERCENT:
        raise ValueError("SC3 inheritance table original-byte assertion failed")
    materials = []
    for item_id in range(100, 148):
        offset = ITEM_BASE + item_id * ITEM_STRIDE
        raw = rom[offset:offset + ITEM_STRIDE]
        if raw[0x12] != 5:
            raise ValueError("Unexpected material category")
        materials.append({"id": item_id, "rom_offset": offset, "rom_offset_hex": hex(offset),
                          "name": decode_sc3_str(raw[:18]), "name_raw_hex": raw[:18].hex(),
                          "description": decode_sc3_str(raw[0x2C:]), "description_raw_hex": raw[0x2C:].hex(),
                          "raw_hex": raw.hex(), "category": raw[0x12], "icon_index_13": raw[0x13],
                          "buy_price": struct.unpack_from("<I", raw, 0x18)[0],
                          "sell_price": struct.unpack_from("<I", raw, 0x1C)[0],
                          "deltas": dict(zip(STAT_KEYS, struct.unpack_from("<bbbb", raw, 0x24)))})
    weapons = []
    for weapon_id in range(246):
        offset = WEAPON_BASE + weapon_id * WEAPON_STRIDE
        raw = rom[offset:offset + WEAPON_STRIDE]
        weapons.append({"id": weapon_id, "name": decode_sc3_str(raw[:18]), "name_raw_hex": raw[:18].hex(),
                        "rom_offset": offset, "raw_hex": raw.hex(), "weapon_class": raw[0x12],
                        "recipe_rank_16": raw[0x16], "ore_item_id": 49 + raw[0x16] if raw[0x16] else None,
                        "ore_quantity": 1 if raw[0x16] else 0,
                        "normal_initial_stats": dict(zip(STAT_KEYS, struct.unpack_from("<HHhH", raw, 0x1C))),
                        "alternate_quality_initial_stats": dict(zip(STAT_KEYS, struct.unpack_from("<HHhH", raw, 0x24))),
                        "forge_xp_2C": raw[0x2C], "forge_level_requirement_2D": raw[0x2D],
                        "forge_xp_base_2E": raw[0x2E], "default_effect_id_2F": raw[0x2F],
                        "default_art_id_30": raw[0x30], "flag_31": struct.unpack_from("<b", raw, 0x31)[0]})
    recipe_sets = {}
    for kind, base, count in (("arts", ART_BASE, 57), ("effects", EFFECT_BASE, 40)):
        records = []
        for index in range(count):
            offset = base + index * RECIPE_STRIDE
            raw = rom[offset:offset + RECIPE_STRIDE]
            row = {"id": index, "name": decode_sc3_str(raw[:18]), "name_raw_hex": raw[:18].hex(),
                   "description": decode_sc3_str(raw[0x1C:]), "description_raw_hex": raw[0x1C:].hex(),
                   "rom_offset": offset, "raw_hex": raw.hex(),
                   "recipes": [list(raw[0x16:0x19]), list(raw[0x19:0x1C])]}
            if kind == "arts":
                row["weapon_mask"] = raw[0x13]
            records.append(row)
        recipe_sets[kind] = records
    evidence_ranges = {
        "table_initializer": (0x637C4, 0x6380C), "material_delta_readers": (0x638F8, 0x63968),
        "normal_constructor": (0x15854, 0x15918), "alternate_quality_constructor": (0x15918, 0x159E0),
        "dismantle": (0x15AA4, 0x15D34), "remove_enhancement": (0x15D34, 0x15E3C),
        "recalculate": (0x15E3C, 0x16070), "instance_getters": (0x18728, 0x18908),
        "inheritance_tables": (0xB8018C, 0xB801AA), "forge_xp_thresholds": (0xB80178, 0xB8018C),
        "art_recipe_candidates": (0x6333C, 0x635DC), "effect_recipe_candidates": (0x635DC, 0x637C4),
        "enhance_slot_gates": (0x86B68, 0x86BA4), "enhance_apply": (0x85B00, 0x85BA6),
        "sharpen_point_limit": (0x87A14, 0x87A56), "sharpen_apply": (0x850EA, 0x8516A),
        "reforge": (0x8770C, 0x879D8), "forge_xp_award_conditions": (0x856C6, 0x8570A),
        "sharpen_tec_gate": (0x7E734, 0x7E764), "remove_enhancement_level_gate": (0x7E610, 0x7E684),
    }
    evidence = {key: {"offset": start, "end_exclusive": end, "raw_hex": rom[start:end].hex(), "sha256": sha(rom[start:end])}
                for key, (start, end) in evidence_ranges.items()}
    return {"schema_version": 1, "source_sc3_sha256": sha(rom), "source_game_code": "B3CJ",
            "source_rom_bytes": len(rom), "materials": materials, "weapons": weapons, **recipe_sets,
            "rules": {
                "stat_order": list(STAT_KEYS), "global_stat_upper_bound": 999,
                "stat_lower_bounds": [0, 0, -128, 1],
                "recalculate": "Clamp persistent ATK/DEF/AGL/DUR first, then add each occupied material signed8 delta in slot order, clamping after EACH slot. No percentage or +N level curve.",
                "slots_by_forge_level": [slot_limit(i) for i in range(10)],
                "slot_gate_evidence": "ROM0x86B80: selector slot1 requires forge_level>1; slot2 requires forge_level>3. Enhancement class menu requires forge_level>0 at ROM0x84DE8.",
                "enhancement": {"quantity_per_new_slot": 1, "refill_current_dur": True, "tec_preserved": True,
                                "eligible_instance": "occupied normal weapon with flags bit0 clear; blank240..245 or empty255 excluded by original class-list filters0x16928",
                                "gold_delta": 0, "gold_evidence_scope": "Apply path0x85B00..85BA0 deducts material counts only; no gold transaction. This does not claim every unrelated crafting operation is free."},
                "enhancement_removal": {"original_label": "强化解除", "function": "0x08015D34", "refund_each_occupied_slot": 1,
                                        "forge_level_min": 6,
                                        "inventory_cap": 99, "clear_slots": True, "clear_art_and_effect": True, "reset_tec": 0,
                                        "preserve_weapon_and_persistent_stats": True, "current_dur": "min(old current DUR, new displayed DUR)", "gold_delta": 0},
                "dismantle": {"original_label": "解体", "function": "0x08015AA4", "blank_ids_by_class_2_to_7": list(range(240, 246)),
                              "low_percent_table": list(LOW_PERCENT), "high_percent_table": list(HIGH_PERCENT), "full_tec_percent_table": list(FULL_TEC_PERCENT),
                              "tec_range": [0, 255], "full_tec": 255, "nonfull_divisor": 254,
                              "rate_q12": "if TEC==255: full[level]<<12; otherwise lowQ12 + trunc((highQ12-lowQ12)*floor((TEC<<12)/254)/4096)",
                              "inheritance": "trunc(displayed_stat * rateQ12 / 409600), AGL negative contribution becomes0. Blank displayed stats clamp [0,0,-128,1]..999.",
                              "inherited_added_to_blank_displayed_only": True, "blank_persistent_stats": [0, 0, 0, 0],
                              "keep_art_and_effect_when": {"forge_level_min": 5, "tec_equal": 255},
                              "refund_materials": False, "reset_tec": 0, "current_dur_on_blank": 0, "gold_refund": 0},
                "sharpen": {"original_label": "强刃", "required_tec": 255, "reset_tec": 0,
                            "forge_level_min": 3,
                            "points_by_forge_level": [sharpen_points(i) for i in range(10)],
                            "per_point_deltas": [2, 3, 1, 5], "persistent_stat_change": True, "refill_current_dur": False,
                            "warning": "This is a separate SC3 action, not an enhancement +N level."},
                "reforge": {"function": "0x0808770C", "consume_same_class_blank": True, "source_ore_quantity": 1,
                            "formula": "same-class blank displayed stats + selected weapon constructor initial stats. Persist result to both displayed and persistent fields, refill current DUR, preserve blank TEC, clear material slots.",
                            "alternate_quality": "constructor0x15918 instead of0x15854; quality_flag1A=1. Obtaining this outcome is a separate minigame roll; do not silently award it.",
                            "no_guardian_0xFF": "Combined positive stats truncate /2 before setter clamping; other stats remain unchanged.",
                            "art_effect_choices": "Existing blank and newly forged weapon art/effect are separate menu candidates, duplicate IDs collapse. Player chooses at most one each.",
                            "scope": "Pure reforge reference models stats and default new recipe art/effect, not the animation or minigame."},
                "recipes": {"variants_per_result": 2, "materials_per_variant": 3, "empty_material": 255,
                            "matching": "Sorted multiset inclusion, not set inclusion. First matching variant wins; arts also require weapon mask bit(class-2).",
                            "empty_input_original_return_sentinel": 255, "effect_count": 40, "art_count": 57,
                            "selection": "The menu offers candidate choices including existing art/effect. Matching a recipe does not automatically apply every candidate."},
                "weapon_stats_24_to_2A": "Alternate-quality initial stats consumed by constructor0x15918 (quality_flag1A=1), NOT a per-weapon enhancement cap.",
                "forge_xp_thresholds": list(struct.unpack_from("<10H", rom, 0xB80178)),
                "forge_xp_awards": {"condition": "award only when class forge_level < selected weapon record+2D requirement",
                                    "new_forge": "record+2E", "dismantle_or_sharpen_or_remove": "floor(record+2E/2)",
                                    "enhance": "floor(record+2E/2) * newly inserted material count",
                                    "evidence": "ROM0x856C6..85706 (new),0x85860..858A4 (dismantle),0x85984..859C6 (sharpen),0x859F8..85A3A (remove),0x8601C..8609E (enhance). XP display/commit0x8A1B4..8A248; class XP stored u16 root+4A+class*2; level root+2+class.",
                                    "integration": "SC2 existing forge-level mapped0..9 is not evidence of SC3 earned XP. Avoid auto-incrementing just for using the companion workshop."},
                "source_material_buy_price_all_zero": all(m["buy_price"] == 0 for m in materials),
            },
            "instance_layout": {"root_pointer_iwram": "0x03006994", "array_offset": 0xE4, "stride": 0x1C, "capacity": 30,
                                "fields": {"00": "flags", "01": "weapon_id", "02": "effect_id", "03": "art_id", "04_to_06": "material slots",
                                           "07": "TEC u8", "08_0A_0C": "displayed ATK/DEF/AGL i16", "0E_10_12": "persistent ATK/DEF/AGL i16",
                                           "14": "current DUR u16", "16": "displayed max DUR u16", "18": "persistent DUR u16", "1A": "alternate-quality flag", "1B": "opaque byte"}},
            "evidence": evidence,
            "integration_limits": [
                "SC2 inventory IDs100..147 are other categories. Never write SC3 material IDs directly into SC2 item/quantity/effect slots.",
                "A companion inventory keyed by source_sc3_id100..147 can preserve quantities0..99. It needs a separately disclosed acquisition policy; this extraction does not invent SC3 drops or shops.",
                "buy_price0 is the exact stored field, not a license to invent purchase prices or claim shop availability.",
                "Source art/effect IDs and recipes are real, but effect execution must be separately ported; a native SC2 ID with the same number is not equivalent.",
                "Source text is diagnostic through the old custom decoder; raw name/description glyph bytes remain authoritative. Some custom Chinese characters are incompletely decoded.",
            ]}


def export_name_images(rom: bytes, report: dict, directory: Path) -> None:
    """Render exact12px original-name glyph bits; decoded Unicode is optional."""
    from PIL import Image, ImageDraw
    from build_sc2_font_extension import LOW3, HIGH3, location, parse_name, sc3_glyph_as_sc2

    all_images = []
    for kind in ("materials", "weapons", "arts", "effects"):
        target = directory / kind
        target.mkdir(parents=True, exist_ok=True)
        for row in report[kind]:
            codes = parse_name(bytes.fromhex(row["name_raw_hex"]))
            indices = [struct.unpack_from("<H", rom, location(code, LOW3, HIGH3))[0] - 1 for code in codes]
            bitmaps = [sc3_glyph_as_sc2(rom, index) for index in indices]
            image = Image.new("RGBA", (max(1, len(codes) * 12), 12), (0, 0, 0, 0))
            for column, bitmap in enumerate(bitmaps):
                for y in range(12):
                    pixels = bitmap[y * 2] << 8 | bitmap[y * 2 + 1]
                    for x in range(12):
                        if pixels & (0x8000 >> x):
                            image.putpixel((column * 12 + x, y), (36, 30, 22, 255))
            path = target / f"{row['id']:03d}.png"
            image.save(path)
            row["name_image"] = str(path.relative_to(ROOT))
            row["name_image_size"] = list(image.size)
            row["name_source_glyph_indices"] = indices
            row["name_source_glyph_sha256"] = [sha(bitmap) for bitmap in bitmaps]
            all_images.append((kind, row["id"], image))
    sheet = Image.new("RGB", (640, ((len(all_images) + 2) // 3) * 32), (235, 225, 203))
    draw = ImageDraw.Draw(sheet)
    for i, (kind, record_id, image) in enumerate(all_images):
        x, y = (i % 3) * 212, (i // 3) * 32
        draw.text((x + 2, y + 2), f"{kind[:3]}{record_id:03d}", fill=(80, 65, 40))
        sheet.paste(image.resize((image.width, image.height), Image.Resampling.NEAREST), (x + 56, y + 5), image)
    sheet.save(directory / "contact_sheet.png")
    report["name_image_evidence"] = {"count": len(all_images), "contact_sheet": str((directory / "contact_sheet.png").relative_to(ROOT)),
                                     "method": "Source double-byte name codes -> original SC3 lookup -> original patched-font bitplanes -> lossless12x12 glyph bitmap. Diagnostic Unicode is not used to draw names.",
                                     "font_offset": "0x01FBB800", "lookup_offsets": ["0x00B6D624", "0x00B704A4"],
                                     "source_font_count": 2947, "display_hint": "Use nearest filtering and integer scale. Transparent native12px images preserve exact source glyph shapes."}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, default=ROOT / "analysis/sc3_forging_rules.json")
    parser.add_argument("--verify-runtime", action="store_true")
    parser.add_argument("--core", type=Path, default=ROOT / "godot/native/bin/mgba_libretro.dylib")
    args = parser.parse_args()
    rom = load_sc3_rom()
    report = extract(rom)
    export_name_images(rom, report, ROOT / "analysis/sc3_forging_names")
    if args.verify_runtime:
        from verify_sc3_forging_runtime import verify_runtime
        report["runtime_verification"] = verify_runtime(rom, report, args.core)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"SC3_FORGING_EXTRACTED materials={len(report['materials'])} weapons={len(report['weapons'])} arts={len(report['arts'])} effects={len(report['effects'])}: {args.out}")


if __name__ == "__main__":
    main()
