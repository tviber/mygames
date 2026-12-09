#!/usr/bin/env python3
"""Read genuine SC3 art/action records, dispatch tables and effect evidence.

No ROM, game save, native host, runtime menu or patch manifest is modified.
Use --probe to also execute original SC3 Thumb effects inside temporary mGBA
bootstrap ROMs and the adapted SC2 ARM resource-effect function.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import struct
import subprocess
import tempfile
from pathlib import Path

from extract_sc2_database import ROOT, load_rom
from extract_sc3_database import load_sc3_rom, decode_sc3_str

ART_BASE = 0xBC81DC
ART_STRIDE = 0x44
ACTION_BASE = 0xB803A8
INIT_DISPATCH = 0x55FE8
UPDATE_DISPATCH = 0x56344
INIT_TABLE = 0x5601C
UPDATE_TABLE = 0x5637C
BOOT = 0x1F00000
ROM_BASE = 0x08000000


def sha(data):
    return hashlib.sha256(data).hexdigest()


def offset(value):
    return f"0x{value:08X}"


def bl_target(rom, at):
    first, second = struct.unpack_from("<HH", rom, at)
    if first & 0xF800 != 0xF000 or second & 0xF800 != 0xF800:
        return None
    delta = ((first & 0x7FF) << 12) | ((second & 0x7FF) << 1)
    if delta & 0x400000:
        delta -= 0x800000
    return at + 4 + delta


def dispatch_handler(rom, table, index):
    wrapper = struct.unpack_from("<I", rom, table + index * 4)[0] - ROM_BASE
    calls = [(at, bl_target(rom, at)) for at in range(wrapper, wrapper + 12, 2)]
    calls = [(at, target) for at, target in calls if target is not None]
    return {"wrapper_rom_offset": offset(wrapper),
            "handler_rom_offset": offset(calls[0][1]) if calls else None,
            "callsite_rom_offset": offset(calls[0][0]) if calls else None}


def action_record(rom, weapon_subtype, action_id):
    at = ACTION_BASE + weapon_subtype * 53 * 24 + action_id * 24
    raw = rom[at:at + 24]
    return {"weapon_animation_subtype": weapon_subtype, "action_id": action_id,
            "rom_offset": offset(at), "raw_hex": raw.hex(),
            "animation_id": raw[0], "animation_variant": raw[1],
            "parameter_u16_02": struct.unpack_from("<H", raw, 2)[0],
            "attack_dur_factor_u8_04": raw[4], "defense_dur_factor_u8_05": raw[5],
            "parameter_u16_08": struct.unpack_from("<H", raw, 8)[0],
            "parameter_u16_0A": struct.unpack_from("<H", raw, 10)[0],
            "parameter_u8_0C": raw[12], "hit_start_animation_frame_0D": raw[13],
            "flags_u32_14": struct.unpack_from("<I", raw, 20)[0],
            "unresolved_fields": [6, 7, 14, 15, 16, 17, 18, 19],
            "note": "24B action format, weapon-subtype53-action rows; FF means default/absent in multiple fields, not uniformly zero."}


INIT_ACTION = {**{n: 30 + n % 3 for n in range(15)},
               **{n: 33 for n in range(15, 19)}, **{n: 36 for n in (19, 20)},
               21: 37, 22: 37, 23: 38, 24: 39, 25: 40, 26: 41,
               27: 42, 28: 43, 29: 44, 30: 9, 31: 9, 32: 46,
               33: 47, 34: 48, **{n: 0 for n in range(35, 44)}}
WEAPON_SUBTYPES = {"sword": [1, 2, 3], "axe": [4, 5], "spear": [6, 7],
                   "knuckle": [8, 9], "drill": [10, 11], "bow": [12, 13]}
SHARED_SC2 = {15: 0, 16: 1, 17: 2, 18: 3, 19: 4, 20: 5, 25: 17, 30: 23}


def extract(sc2, sc3):
    assert sc2[0xAC:0xB0] == b"BSKJ" and sc3[0xAC:0xB0] == b"B3CJ"
    assert struct.unpack_from("<I", sc3, 0x63800)[0] == ROM_BASE + ART_BASE
    arts = []
    for art_id in range(57):
        at = ART_BASE + art_id * ART_STRIDE
        raw = sc3[at:at + ART_STRIDE]
        recipes = []
        for sequence in (raw[0x16:0x19], raw[0x19:0x1C]):
            recipes.append([{"sc3_item_id": item_id,
                             "rom_offset": offset(0xBBCA9C + item_id * 0x54),
                             "name_diagnostic": decode_sc3_str(sc3[0xBBCA9C + item_id * 0x54:0xBBCA9C + item_id * 0x54 + 18])}
                            for item_id in sequence if item_id != 255])
        art = {"id": art_id, "rom_offset": offset(at), "raw_hex": raw.hex(),
               "name_diagnostic": decode_sc3_str(raw[:18]), "name_raw_hex": raw[:18].hex(),
               "description_diagnostic": decode_sc3_str(raw[28:]), "description_raw_hex": raw[28:].hex(),
               "type": raw[18], "weapon_mask": raw[19], "dur_cost": raw[20],
               "weapons": [name for index, name in enumerate(WEAPON_SUBTYPES) if raw[19] & (1 << index)],
               "recipes": recipes, "recipe_raw_hex": raw[22:28].hex(),
               "battle_input": {"kind": "selected_active_art_command", "slot": 1,
                                "source": "ROM42688 reads actor+166 selected slot, 48CA4 fetches art, 42710 calls55FE8. Recipe bytes are NOT battle button sequences."},
               "acquisition": {"recipe_alternatives_verified": True,
                               "learning_and_story_gate": "not yet decoded; do not claim automatic unlock"},
               "source_player_usable": art_id < 44, "same_semantic_sc2_id": SHARED_SC2.get(art_id)}
        if art_id <= 54:
            art["init"] = dispatch_handler(sc3, INIT_TABLE, art_id)
            art["update"] = dispatch_handler(sc3, UPDATE_TABLE, art_id)
        if art_id in INIT_ACTION:
            action = INIT_ACTION[art_id]
            art["launch_action_id"] = action
            art["weapon_action_records"] = [action_record(sc3, subtype, action)
                                             for name in art["weapons"]
                                             for subtype in WEAPON_SUBTYPES[name]]
        if art_id < 15:
            art["effect"] = {"kind": "elemental_projectile", "element": ["thunder", "fire", "water", "wind", "light"][art_id // 3],
                             "tier": art_id % 3 + 1, "projectile_id": 50 + art_id,
                             "spawn": "ROM396A4 ->3D960; source updater56678/56780/56884 calls projectileID50..64, actor, artID",
                             "projectile_sprite_stride": 64, "projectile_limit_per_side": 1,
                             "unknown": ["complete hit/element coefficients", "projectile graphics relocation", "per-frame collision and lifetime"]}
            art["port_status"] = "new projectile handlers/records required; raw ARM copy incompatible"
        elif art_id in (35, 37, 38, 39, 40, 41):
            status_id = {35: 6, 37: 2, 38: 1, 39: 3, 40: 4, 41: 5}[art_id]
            details = {35: "next successful damage calculation *15/10 then status cleared; status timer0",
                       37: "outgoing damage /2; incoming damage /2",
                       38: "outgoing damage *2; incoming damage *2",
                       39: "movement fixed-point speed +128; alternate speed derived value +75",
                       40: "ordinary attack DUR0; defense DUR*2; active art cost remains separate",
                       41: "defense DUR0; ordinary attack DUR*2; active art cost remains separate"}[art_id]
            art["effect"] = {"kind": "temporary_status", "status_id": status_id, "duration_ticks": 0 if art_id == 35 else 1200,
                             "duration_basis": "ROM39054 mov150 <<3 =1200 for status1..5; status6 returns0 (next-hit consume). Setter498D8 stores +6E, type at+6C",
                             "semantics": details, "coexistence": "single temporary-status slot; new status replaces old",
                             "evidence": ["ROM58BEC..58BF0", "ROM58C68..58C94", "ROM35788..357CA", "ROM35DFE..35E40", "ROM36BD0..36BE0", "ROM36CFE..36D0E", "ROM37C8A..37C96", "ROM37EAC..37EBA"],
                             "unknown": ["status timer update freeze conditions", "exact graphics duration alignment"]}
            art["port_status"] = "SC2 damage/DUR/speed hooks required; separate original support-magic buffs not identical"
        elif art_id == 36:
            art["effect"] = {"kind": "forward_dash", "travel_per_update_fixed8": 1280,
                             "travel_updates": 30, "total_pixels_if_unobstructed": 150,
                             "evidence": "ROM57C72..57CB6: facing492E0, actor+188 +/-0x500, +B0 count30; original collision still applies",
                             "unknown": ["SC2 collision compatibility", "sprite trail asset"]}
            art["port_status"] = "distinct real movement; SC2 idle/motion/collision integration required"
        elif art_id == 42:
            art["effect"] = {"kind": "transfer_selected_weapon_dur", "semantics": "q=ceil(selectedDURfixed100/100); 2 equipped weapons -> other +=q*100; 3 -> others +=floor(q/2)*100; clamp each maximum; selected DUR consumed next phase",
                             "requires_equipped_weapons": [2, 3], "evidence": "ROM57D50..57E70 then57E92..57EAE",
                             "description_discrepancy": "ROM display text says average distribution, but code transfers all selected weapon DUR; preserve code behavior."}
            art["port_status"] = "adapted ARM function delivered; original SC3 golden probe available"
        elif art_id == 43:
            art["effect"] = {"kind": "dur_to_hp", "healing_max_hp_percent": 40,
                             "rounding": "floor(maxHP*40/100), then clamp currentHP to max",
                             "source_dur_cost": 20, "evidence": "ROM57E72..57E88; 42D68 rejects fullHP; normal cost path42738..42748"}
            art["port_status"] = "adapted ARM function delivered; original SC3 golden probe available"
        else:
            art["effect"] = {"kind": "weapon_action" if art_id < 44 else "guardian_or_enemy_art",
                             "hit_damage_displacement_status": "not yet completely decoded; raw handlers/action records retained"}
            art["port_status"] = "SC2 semantic counterpart" if art_id in SHARED_SC2 else "distinct action still requires verified transplant"
        arts.append(art)
    return {"schema_version": 1, "source_sc2_sha256": sha(sc2), "source_sc3_sha256": sha(sc3),
            "scope": "Read-only reverse engineering. Handler index is complete for57 art records. Concrete effect portability varies per record and is explicit.",
            "layouts": {"sc3_arts": {"base": offset(ART_BASE), "stride": 68, "count": 57,
                                      "cost": "u8+14 (63D5C LDRB)", "recipes": ["3u8+16", "3u8+19"]},
                        "sc3_weapon_action": {"base": offset(ACTION_BASE), "stride": 24,
                                               "actions_per_weapon_subtype": 53, "weapon_subtypes": WEAPON_SUBTYPES}},
            "abi": {"sc3": {"actor_id_u16": 0, "phase_u16": 4, "flags_u32": 8,
                               "temporary_status_u8": 108, "temporary_status_timer_u16": 110,
                               "current_hp_u32": 244, "max_hp_u32": 248, "weapons_base": 264,
                               "weapons_stride": 24, "weapon_dur_relative": 4, "weapon_maxdur_relative": 8,
                               "selected_weapon_u8": 376, "selected_command_slot_u8": 358,
                               "selected_command_base": 346, "backing_actor_data_ptr": 388},
                    "sc2": {"actor_id_u8": 0, "phase_u8": 2, "flags_u32": 8,
                               "current_hp_u32": 160, "max_hp_u32": 164, "weapons_base": 180,
                               "weapons_stride": 24, "weapon_dur_relative": 4, "weapon_maxdur_relative": 8,
                               "selected_weapon_u8": 279, "active_art_u16": 262,
                               "hp_adjust_thumb": "0x0803609D", "dur_adjust_thumb": "0x0803623D",
                               "divide_thumb": "0x0808E37D (Thumb returns MOVpc,lr; cannot call directly from ARM)", "battle_context_pointer": "0x030066D8", "player_offset": 1372}},
            "dispatch_evidence": {"sc3_init": offset(INIT_DISPATCH), "sc3_init_table": offset(INIT_TABLE),
                                   "sc3_update": offset(UPDATE_DISPATCH), "sc3_update_table": offset(UPDATE_TABLE),
                                   "sc2_init": "0x0004273C", "sc2_update": "0x00042914",
                                   "sc2_dispatch_limit": "IDs0..24; both dispatch checks and action/cost handling need extension. Data-only57-slot table is insufficient."},
            "known_corrections_to_prior_audit": ["cost is u8, not u16", "recipes+16..1B are materials, not controller input", "status duration150<<3=1200 ticks, not720"],
            "port_interface": {"arm_source": "scripts/sc3_skill_effects_arm.S", "function": "sc3_resource_skill",
                               "arguments": ["r0=valid SC2 battle player actor", "r1=SC3 art ID42 or43"],
                               "return": "r0=1 applied,0 rejected", "caller_requirements": ["battle is active and player idle/alive", "weapon mask and DUR cost check against source art", "acquisition/recipe validated by companion inventory", "deduct ID43 cost after success", "call inside original battle update, not arbitrary host PC injection"],
                               "implementation_note": "ARM candidate does actual HP/DUR effects using original SC2 setters. It is not installed by this extractor."},
            "arts": arts}


def compile_arm_blob():
    """Compile with Apple clang and read .text from the resulting ELF32 object."""
    with tempfile.TemporaryDirectory(prefix="sc3-arm-build-") as directory:
        obj = Path(directory) / "skill.o"
        subprocess.run(["clang", "--target=armv4t-none-eabi", "-c", str(ROOT / "scripts/sc3_skill_effects_arm.S"), "-o", str(obj)], check=True, capture_output=True)
        elf = obj.read_bytes()
    assert elf[:5] == b"\x7fELF\x01"
    section_offset = struct.unpack_from("<I", elf, 32)[0]
    entry_size, count, names_id = struct.unpack_from("<HHH", elf, 46)
    sections = [struct.unpack_from("<10I", elf, section_offset + i * entry_size) for i in range(count)]
    names_header = sections[names_id]
    names = elf[names_header[4]:names_header[4] + names_header[5]]
    text_header = next(h for h in sections if names[h[0]:].split(b"\0", 1)[0] == b".text")
    text = bytearray(elf[text_header[4]:text_header[4] + text_header[5]])
    text_index = sections.index(text_header)
    for header in sections:
        name = names[header[0]:].split(b"\0", 1)[0]
        if name != b".rel.text":
            continue
        symbol_table = sections[header[6]]
        for at in range(header[4], header[4] + header[5], 8):
            instruction_offset, info = struct.unpack_from("<II", elf, at)
            symbol_id, relocation_type = info >> 8, info & 255
            symbol = struct.unpack_from("<IIIBBH", elf, symbol_table[4] + symbol_id * symbol_table[9])
            if relocation_type != 28 or symbol[5] != text_index:  # R_ARM_CALL, local section
                raise ValueError("ARM blob contains a nonlocal unresolved relocation")
            word = struct.unpack_from("<I", text, instruction_offset)[0]
            delta = symbol[1] - instruction_offset - 8
            struct.pack_into("<I", text, instruction_offset, word & 0xFF000000 | ((delta >> 2) & 0xFFFFFF))
    return bytes(text)


class ArmProgram:
    def __init__(self):
        self.words, self.literals, self.references = [], [], []

    def literal(self, register, value):
        self.references.append((len(self.words), register, len(self.literals)))
        self.words.append(0)
        self.literals.append(value)

    def mov(self, register, value):
        assert 0 <= value < 256
        self.words.append(0xE3A00000 | register << 12 | value)

    def store(self, register, base, displacement=0):
        self.words.append(0xE5800000 | base << 16 | register << 12 | displacement)

    def call(self, address):
        self.literal(3, address)
        self.words.extend([0xE28FE000, 0xE12FFF13])

    def copy(self, source, target, count):
        assert count % 4 == 0
        self.literal(0, source)
        self.literal(1, target)
        self.literal(2, count // 4)
        loop = len(self.words)
        self.words.extend([0xE4903004, 0xE4813004, 0xE2522001])
        branch = len(self.words)
        self.words.append(0x1A000000 | ((loop - branch - 2) & 0xFFFFFF))

    def finish(self):
        self.literal(0, 0xFEEDCAFE)
        self.literal(1, 0x02000000)
        self.store(0, 1)
        self.words.append(0xEAFFFFFE)
        for at, register, index in self.references:
            displacement = (len(self.words) + index) * 4 - at * 4 - 8
            assert 0 <= displacement <= 4095
            self.words[at] = 0xE59F0000 | register << 12 | displacement
        return struct.pack(f"<{len(self.words) + len(self.literals)}I", *(self.words + self.literals))


def runtime_execute(rom, program, core_path, frames=3):
    from verify_sc2_font_runtime import RuntimeProbe
    rom[BOOT:BOOT + len(program)] = program
    struct.pack_into("<I", rom, 0, 0xEA000000 | ((BOOT - 8) >> 2))
    with tempfile.TemporaryDirectory(prefix="sc3-skill-probe-") as directory:
        probe = RuntimeProbe(core_path, Path(directory))
        try:
            raw = probe.read_results(bytes(rom), 0x10000, frames)
        finally:
            probe.close()
    if struct.unpack_from("<I", raw)[0] != 0xFEEDCAFE:
        raise RuntimeError("Original skill effect bootstrap did not complete: " + raw[:80].hex())
    return raw


RESOURCE_CASES = [
    (42, [10101, 3000, 4000], [20000] * 3, [0, 1, 2], 100, 501),
    (42, [10101, 19000, 0], [20000] * 3, [0, 1, 255], 100, 501),
    (42, [0, 3000, 4000], [20000] * 3, [0, 1, 2], 100, 501),
    (42, [150, 9000, 0], [10000] * 3, [0, 1, 255], 100, 501),
    (43, [10000] * 3, [20000] * 3, [0, 1, 2], 100, 501),
    (43, [10000] * 3, [20000] * 3, [0, 1, 2], 450, 501),
]


def probe_original(sc3, core_path):
    rom = bytearray(sc3)
    arm = ArmProgram()
    arm.literal(13, 0x03007F00)
    for address, value in [(0x03006AC0, 0x02020000), (0x02030000, 0xFFFF),
                           (0x03006AE4, 0x08000000 + 0xBC1E9C)]:
        arm.literal(0, value)
        arm.literal(1, address)
        arm.store(0, 1)
    cases = []
    for index, (skill, durs, maximums, ids, hp, maxhp) in enumerate(RESOURCE_CASES):
        actor = 0x02001000 + index * 0x400
        actor_data = bytearray(0x400)
        struct.pack_into("<H", actor_data, 4, 1)
        struct.pack_into("<I", actor_data, 0x184, 0x02030000)
        struct.pack_into("<II", actor_data, 0xF4, hp, maxhp)
        for i in range(3):
            struct.pack_into("<H", actor_data, 0x108 + i * 24, ids[i])
            struct.pack_into("<II", actor_data, 0x10C + i * 24, durs[i], maximums[i])
        source = BOOT + 0x8000 + index * 0x400
        rom[source:source + 0x400] = actor_data
        arm.copy(ROM_BASE + source, actor, 0x400)
        arm.literal(0, actor)
        arm.mov(1, 0)
        arm.mov(2, skill)
        arm.call(0x08057D09)
        cases.append({"skill_id": skill, "actor": actor, "input_dur": durs,
                      "maximum_dur": maximums, "weapon_ids": ids, "input_hp": hp, "max_hp": maxhp})
    # Golden original accessors: all temporary statuses have same timer1200.
    for status in range(1, 7):
        arm.mov(0, 0)
        arm.mov(1, status)
        arm.call(0x08039021)
        arm.literal(1, 0x02000020 + status * 4)
        arm.store(0, 1)
    raw = runtime_execute(rom, arm.finish(), core_path)
    for case in cases:
        at = case["actor"] - 0x02000000
        case["actual_phase"] = struct.unpack_from("<H", raw, at + 4)[0]
        case["actual_dur_after_phase1"] = [struct.unpack_from("<I", raw, at + 0x10C + i * 24)[0] for i in range(3)]
        case["actual_hp"] = struct.unpack_from("<I", raw, at + 0xF4)[0]
        skill, durs, ids = case["skill_id"], case["input_dur"], case["weapon_ids"]
        expected_dur = durs[:]
        if skill == 42:
            q = (durs[0] + 99) // 100
            amount = q * 100 if ids[2] == 255 else q // 2 * 100
            for i in (1, 2):
                if ids[i] != 255:
                    expected_dur[i] = min(expected_dur[i] + amount, case["maximum_dur"][i])
        expected_hp = min(case["max_hp"], case["input_hp"] + case["max_hp"] * 40 // 100) if skill == 43 else case["input_hp"]
        assert case["actual_dur_after_phase1"] == expected_dur and case["actual_hp"] == expected_hp
        case["result"] = "PASS"
    timers = {str(i): struct.unpack_from("<I", raw, 0x20 + i * 4)[0] for i in range(1, 7)}
    assert timers == {"1": 1200, "2": 1200, "3": 1200, "4": 1200, "5": 1200, "6": 0}, timers
    return {"result": "PASS", "method": "Temporary ARM bootstrap invokes unmodified SC3 Thumb57D08 phase1 and39020 status-duration getter; no user save or ROM written",
            "resource_cases": cases, "status_timer_original_function_results": timers,
            "phase_note": "ID42 selected DUR deduction occurs phase2, tested separately by adapted SC2 function; original phase1 deliberately leaves source DUR unchanged."}


def probe_adapted(sc2, blob, core_path):
    rom = bytearray(sc2)
    rom.extend(bytes(0x2000000 - len(rom)))
    stub = BOOT + 0x4000
    rom[stub:stub + len(blob)] = blob
    arm = ArmProgram()
    arm.literal(13, 0x03007F00)
    # SC2 HP/DUR setters need their original global-context and variable-table pointers.
    for address, value in [(0x030066D8, 0x02020000), (0x030066D4, 0x02030000),
                           (0x0300646C, 0x02031000), (0x03006474, 0x02032000),
                           (0x030066F8, 0x08499D98), (0x020218BC, 0x00050000)]:
        arm.literal(0, value)
        arm.literal(1, address)
        arm.store(0, 1)
    # Original break callback45744 consults battle cutscene status: >1 keeps a1DUR safeguard.
    # Stub leaves original break behavior intact; probes compare transfer/heal, and separately
    # report selected DUR after the setter because fake battle contexts are not full combat.
    cases = []
    for index, (skill, durs, maximums, ids, hp, maxhp) in enumerate(RESOURCE_CASES):
        actor = 0x02001000 + index * 0x400
        data = bytearray(0x400)
        struct.pack_into("<II", data, 0xA0, hp, maxhp)
        for i in range(3):
            struct.pack_into("<H", data, 0xB4 + i * 24, ids[i])
            struct.pack_into("<II", data, 0xB8 + i * 24, durs[i], maximums[i])
        source = BOOT + 0x8000 + index * 0x400
        rom[source:source + 0x400] = data
        arm.copy(ROM_BASE + source, actor, 0x400)
        arm.literal(0, index + 1)
        arm.literal(1, 0x02000004)
        arm.store(0, 1)
        arm.literal(0, actor)
        arm.mov(1, skill)
        arm.call(ROM_BASE + stub)
        arm.literal(1, 0x02000040 + index * 4)
        arm.store(0, 1)
        cases.append({"skill_id": skill, "actor": actor, "input_dur": durs,
                      "maximum_dur": maximums, "weapon_ids": ids, "input_hp": hp, "max_hp": maxhp})
    raw = runtime_execute(rom, arm.finish(), core_path)
    for index, case in enumerate(cases):
        at = case["actor"] - 0x02000000
        case["return"] = struct.unpack_from("<I", raw, 0x40 + index * 4)[0]
        case["actual_dur"] = [struct.unpack_from("<I", raw, at + 0xB8 + i * 24)[0] for i in range(3)]
        case["actual_hp"] = struct.unpack_from("<I", raw, at + 0xA0)[0]
    return {"result": "OBSERVED", "method": "Execute adapted ARM function with original SC2 setters in mGBA; sandbox actor structs, no user save written",
            "cases": cases, "stub_sha256": sha(blob), "stub_bytes": len(blob),
            "limit": "Dummy battle global state is not a real live battle; original weapon-break callback behavior requires live-battle playtest."}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--probe", action="store_true")
    parser.add_argument("--output", type=Path, default=ROOT / "analysis/sc3_skill_actions.json")
    args = parser.parse_args()
    sc2, sc3 = load_rom(), load_sc3_rom()
    result = extract(sc2, sc3)
    if args.probe:
        core = ROOT / "godot/native/bin/mgba_libretro.dylib"
        blob = compile_arm_blob()
        result["arm_artifact"] = {"hex": blob.hex(), "sha256": sha(blob), "bytes": len(blob),
                                  "source_sha256": sha((ROOT / "scripts/sc3_skill_effects_arm.S").read_bytes()),
                                  "abi": "ARMv4T r0 SC2actor*,r1 SC3id42/43; returnsr0success; no external relocations"}
        result["golden_original_runtime"] = probe_original(sc3, core)
        result["adapted_runtime"] = probe_adapted(sc2, blob, core)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
    print(f"Extracted{len(result['arts'])} arts,44player skills; original effects:{result.get('golden_original_runtime',{}).get('result','not run')}; {args.output}")


if __name__ == "__main__":
    main()
