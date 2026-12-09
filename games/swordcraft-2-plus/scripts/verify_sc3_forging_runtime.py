#!/usr/bin/env python3
"""Reproduce SC3 workshop golden cases in the bundled original mGBA core.

Uses only the Python standard library and project extraction modules. All
bootstrap ROM bytes and callback save directories are disposable/in-memory.
Run ``python3 scripts/extract_sc3_forging.py --verify-runtime`` to update the
evidence JSON. The source ROM and SRAM are never opened for writing.
"""
from __future__ import annotations

from dataclasses import asdict, replace
import itertools
from pathlib import Path
import struct
import tempfile

from extract_sc3_forging import (WeaponInstance, STAT_KEYS, clamp_stats, dismantle,
                                 apply_enhancement, matching_recipes, recalculate, reforge,
                                 remove_enhancement, sha, sharpen, sharpen_points)
from verify_sc2_font_runtime import RuntimeProbe


BOOT = 0x01D00000
SEEDS = 0x01800000
ROM_BASE = 0x08000000
ROOT_RAM = 0x02030000
SEED_SIZE = 0x1400
RESULT_SIZE = 212
MAGIC = 0xFACE1234


def pack_instance(instance: WeaponInstance) -> bytes:
    data = bytearray(28)
    data[:8] = bytes((instance.flags, instance.weapon_id, instance.effect_id, instance.art_id,
                      *instance.slots, instance.tec))
    struct.pack_into("<3h", data, 8, *instance.displayed[:3])
    struct.pack_into("<3h", data, 14, *instance.persistent[:3])
    struct.pack_into("<3H", data, 20, instance.current_dur, instance.displayed[3], instance.persistent[3])
    data[26:28] = bytes((instance.quality_flag, instance.byte_1b))
    return bytes(data)


def unpack_instance(data: bytes) -> WeaponInstance:
    return WeaponInstance(weapon_id=data[1], persistent=(*struct.unpack_from("<3h", data, 14), struct.unpack_from("<H", data, 24)[0]),
                          displayed=(*struct.unpack_from("<3h", data, 8), struct.unpack_from("<H", data, 22)[0]),
                          current_dur=struct.unpack_from("<H", data, 20)[0], slots=tuple(data[4:7]), tec=data[7],
                          art_id=data[3], effect_id=data[2], quality_flag=data[26], flags=data[0], byte_1b=data[27])


def seed(instance: WeaponInstance | None = None) -> bytearray:
    data = bytearray(SEED_SIZE)
    data[0x46:0x4A] = b"\xff" * 4  # equipped weapons, accessory
    for i in range(30):
        data[0xE4 + i * 28 + 1] = 255
    if instance is not None:
        data[0xE4:0x100] = pack_instance(instance)
    # Original menu getter: *0x03006B04 -> VM; VM+4 -> work; VM+34 =0.
    struct.pack_into("<I", data, 0x1004, ROOT_RAM + 0x1100)
    return data


def make_cases(report: dict) -> list[dict]:
    deltas = {m["id"]: tuple(m["deltas"][key] for key in STAT_KEYS) for m in report["materials"]}
    weapons = {w["id"]: w for w in report["weapons"]}
    cases = []

    def add(name, data, calls, expected=None, inventory=None, candidates=None):
        row = {"name": name, "seed": bytes(data), "calls": calls}
        if expected is not None:
            row["expected_instance_hex"] = pack_instance(expected).hex()
        if inventory is not None:
            row["expected_inventory"] = inventory
        if candidates is not None:
            row["expected_candidates"] = candidates
        cases.append(row)

    for quality in (False, True):
        for wi, weapon in weapons.items():
            initial = tuple(weapon["alternate_quality_initial_stats" if quality else "normal_initial_stats"][key] for key in STAT_KEYS)
            expected = WeaponInstance(wi, initial, initial, initial[3],
                                      art_id=weapon["default_art_id_30"], effect_id=weapon["default_effect_id_2F"],
                                      quality_flag=int(quality), flags=int(wi >= 240))
            add(f"constructor:{wi}:quality{int(quality)}", seed(), [(0x15918 if quality else 0x15854, wi, 0, 0, 0)], expected)

    for item_id in deltas:
        for base in ((100, 80, 5, 100), (0, 999, -128, 1)):
            instance = WeaponInstance(0, base, (9, 9, 9, 9), 1, slots=(item_id, 255, 255), tec=100)
            add(f"recalculate:{item_id}:{base}", seed(instance), [(0x15E3C, 0, 0, 0, 0)], recalculate(instance, deltas))
    for slots in ((129, 139, 145), (145, 139, 129), (143, 143, 144), (133, 146, 143)):
        base = (0, 999, -128, 1)
        instance = WeaponInstance(0, base, base, 1, slots=slots)
        add(f"recalculate:ordered:{slots}", seed(instance), [(0x15E3C, 0, 0, 0, 0)], recalculate(instance, deltas))

    # Test exact fixed-point interpolation at endpoints and intermediate values.
    for level in range(10):
        for tec in (0, 1, 127, 128, 253, 254, 255):
            values = (997, 333, -23 if tec % 2 else 17, 201)
            instance = WeaponInstance(40, values, values, 120, slots=(100, 134, 255),
                                      tec=tec, art_id=22, effect_id=24)
            data = seed(instance)
            data[2 + 1] = level  # axe class3 -> zero-based1
            add(f"dismantle:level{level}:tec{tec}", data, [(0x15AA4, 0, 0, 0, 0)], dismantle(instance, 3, level))

    for slots, counts in itertools.product(((134, 135, 136), (134, 134, 134), (255, 255, 255)), ((0, 0, 0), (98, 99, 97), (99, 99, 99))):
        original = WeaponInstance(0, (999, 0, -128, 1), (0, 0, 0, 1), 500,
                                  slots=slots, tec=255, art_id=15, effect_id=28)
        original = recalculate(original, deltas)
        inventory = dict(zip((134, 135, 136), counts))
        data = seed(original)
        for i, n in inventory.items():
            data[0x44A + i] = n
        expected, returned = remove_enhancement(original, inventory, deltas)
        add(f"remove:{slots}:{counts}", data, [(0x15D34, 0, 0, 0, 0)], expected, returned)

    for slots in ((100, 100, 101), (133, 143, 146), (136, 136, 136), (129, 139, 145)):
        for old_slots in ((255, 255, 255), (slots[0], 255, 255)):
            original = WeaponInstance(0, (998, 1, -127, 1), (998, 1, -127, 1), 1,
                                      slots=old_slots, tec=123, art_id=0, effect_id=255)
            inventory = {i: 9 for i in slots}
            data = seed(original)
            for i, n in inventory.items():
                data[0x44A + i] = n
            expected, deducted = apply_enhancement(original, slots, 4, inventory, deltas, art_id=0, effect_id=1)
            calls = [(0x180F0, 0, index, item_id, 0) for index, item_id in enumerate(slots)]
            calls += [(0x180D4, 0, 0, 0, 0), (0x180B8, 0, 1, 0, 0), (0x15E3C, 0, 0, 0, 0)]
            calls += [(0x17EA0, 0, expected.displayed[3], 0, 0)]
            calls += [(0x18338, i, n, 0, 0) for i, n in deducted.items()]
            add(f"enhance_setter_sequence:{old_slots}:{slots}", data, calls, expected, deducted)

    for weapon_class in range(2, 8):
        for quality, guardian in itertools.product((False, True), (False, True)):
            wi = (weapon_class - 2) * 40 + 5
            weapon = weapons[wi]
            blank = WeaponInstance(240 + weapon_class - 2, (0, 0, 0, 0), (101, 51, 5, 77), 0, tec=45, flags=1)
            data = seed(blank)
            data[0x64] = 0 if guardian else 255
            struct.pack_into("<HH", data, 0x110C, wi, 0)
            struct.pack_into("<HH", data, 0x1110, 0, int(quality))
            # Recipe0x16 is the actual ore ID; prevent underflow in source call.
            ore_id = weapon["raw_hex"]
            ore_id = bytes.fromhex(ore_id)[0x16] + 49
            data[0x44A + ore_id] = 3
            add(f"reforge:class{weapon_class}:quality{int(quality)}:guardian{int(guardian)}", data,
                [(0x8770C, 0, 0, 0, 0)], reforge(blank, weapon, alternate_quality=quality, guardian_present=guardian))

    for level in range(3, 10):
        points = sharpen_points(level)
        allocation = (points, 0, 0, 0) if level % 2 else (0, 0, 0, points)
        original = WeaponInstance(0, (997, 80, -128, 996), (997, 80, -128, 996), 200,
                                  slots=(139, 143, 255), tec=255, art_id=15, effect_id=28)
        expected = sharpen(original, level, allocation, deltas)
        # Execute the exact setters called by menu0x850EA before recalc.
        setters = (0x17F64, 0x17FA4, 0x17FE4, 0x1802C)
        calls = [(setters[i], 0, original.persistent[i] + allocation[i] * (2, 3, 1, 5)[i], 0, 0) for i in range(4)]
        calls += [(0x15E3C, 0, 0, 0, 0), (0x17F2C, 0, 0, 0, 0)]
        add(f"sharpen:level{level}:{allocation}", seed(original), calls, expected)

    selections = ((100, 255, 255), (100, 100, 255), (101, 100, 100), (121, 120, 255),
                  (120, 120, 120), (138, 121, 121), (138, 134, 134), (135, 134, 124),
                  (102, 102, 103), (143, 143, 144), (140, 140, 140), (146, 255, 255),
                  (130, 131, 132), (141, 141, 142))
    for kind, function in (("arts", 0x6333C), ("effects", 0x635DC)):
        for index, slots in enumerate(selections):
            weapon_class = 2 + index % 6
            wi = (weapon_class - 2) * 40
            data = seed()
            data[0x1200:0x1203] = bytes(slots)
            expected = matching_recipes(slots, report[kind], weapon_class if kind == "arts" else None)
            add(f"recipes:{kind}:class{weapon_class}:{slots}", data,
                [(function, ROOT_RAM + 0x1220, ROOT_RAM + 0x1260, ROOT_RAM + 0x1200, wi)], candidates=expected)
    return cases


class ArmProgram:
    def __init__(self):
        self.words, self.literals, self.loads = [], [], []

    def emit(self, value):
        self.words.append(value)

    def literal(self, register, value):
        self.loads.append((len(self.words), register, len(self.literals)))
        self.words.append(0)
        self.literals.append(value)

    def branch(self, target, condition=14):
        self.emit(condition << 28 | 0x0A000000 | ((target - len(self.words) - 2) & 0xFFFFFF))

    def call(self, address):
        self.literal(7, address | 1)
        self.emit(0xE28FE000)  # add lr,pc,#0
        self.emit(0xE12FFF17)  # bx r7

    def copy_words(self, source, count):
        self.literal(7, source)
        self.literal(8, count)
        loop = len(self.words)
        self.emit(0xE4970004)  # ldr r0,[r7],#4
        self.emit(0xE4850004)  # str r0,[r5],#4
        self.emit(0xE2588001)  # subs r8,r8,#1
        self.branch(loop, 1)

    def finish(self):
        byte_count = len(self.words) * 4
        for instruction, register, index in self.loads:
            delta = byte_count + index * 4 - (instruction * 4 + 8)
            if not 0 <= delta <= 4095:
                raise ValueError("ARM literal out of range")
            self.words[instruction] = 0xE59F0000 | register << 12 | delta
        return struct.pack(f"<{len(self.words)+len(self.literals)}I", *(self.words + self.literals))


def build_probe_rom(original: bytes, cases: list[dict]) -> bytes:
    if len(cases) * RESULT_SIZE + 4 >= ROOT_RAM - 0x02000000:
        raise ValueError("Golden cases would overlap bootstrap EWRAM inputs")
    rom = bytearray(original)
    cursor, descriptors = SEEDS, []
    for case in cases:
        seed_pointer = cursor + ROM_BASE
        rom[cursor:cursor + SEED_SIZE] = case["seed"]
        cursor += SEED_SIZE
        call_pointer = cursor + ROM_BASE
        for function, a0, a1, a2, a3 in case["calls"]:
            rom[cursor:cursor + 20] = struct.pack("<5I", ROM_BASE + function | 1, a0 & 0xFFFFFFFF, a1 & 0xFFFFFFFF, a2 & 0xFFFFFFFF, a3 & 0xFFFFFFFF)
            cursor += 20
        descriptors.append((seed_pointer, SEED_SIZE // 4, call_pointer, len(case["calls"])))
    descriptor_pointer = cursor + ROM_BASE
    for row in descriptors:
        rom[cursor:cursor + 16] = struct.pack("<4I", *row)
        cursor += 16
    if cursor >= BOOT:
        raise ValueError("Disposable seed data would overlap ARM program")
    a = ArmProgram()
    a.literal(13, 0x03007E00)
    a.literal(0, ROOT_RAM)
    a.literal(1, 0x03006994)
    a.emit(0xE5810000)  # str r0,[r1]
    a.literal(0, ROOT_RAM + 0x1000)
    a.literal(1, 0x03006B04)
    a.emit(0xE5810000)
    a.call(0x080637C4)
    a.literal(4, descriptor_pointer)
    a.literal(5, 0x02000000)
    a.literal(6, len(cases))
    case_loop = len(a.words)
    a.emit(0xE5947000)  # ldr r7,[r4] seed
    a.emit(0xE5948004)  # ldr r8,[r4,#4] words
    a.literal(9, ROOT_RAM)
    copy_loop = len(a.words)
    a.emit(0xE4970004)  # ldr r0,[r7],#4
    a.emit(0xE4890004)  # str r0,[r9],#4
    a.emit(0xE2588001)
    a.branch(copy_loop, 1)
    a.emit(0xE594B008)  # ldr r11,[r4,#8] calls
    a.emit(0xE594800C)  # ldr r8,[r4,#12] count
    call_loop = len(a.words)
    a.emit(0xE59B7000)  # ldr r7,[r11]
    a.emit(0xE28B9004)  # add r9,r11,#4
    a.emit(0xE899000F)  # ldmia r9,{r0-r3}
    a.emit(0xE28FE000)
    a.emit(0xE12FFF17)
    a.emit(0xE28BB014)  # add r11,#20
    a.emit(0xE2588001)
    a.branch(call_loop, 1)
    a.emit(0xE4850004)  # returnedr0
    a.copy_words(ROOT_RAM + 0xE4, 7)
    a.copy_words(ROOT_RAM + 0x4AC, 13)
    a.copy_words(ROOT_RAM + 0x1220, 32)
    a.emit(0xE2844010)  # add descriptor,#16
    a.emit(0xE2566001)
    a.branch(case_loop, 1)
    a.literal(0, MAGIC)
    a.emit(0xE5850000)
    a.emit(0xEAFFFFFE)
    program = a.finish()
    rom[BOOT:BOOT + len(program)] = program
    rom[:4] = struct.pack("<I", 0xEA000000 | ((BOOT - 8) >> 2))
    return bytes(rom)


def verify_runtime(rom: bytes, report: dict, core: Path) -> dict:
    cases = make_cases(report)
    disposable = build_probe_rom(rom, cases)
    with tempfile.TemporaryDirectory(prefix="sc3-forging-probe-", dir="/tmp") as directory:
        runtime = RuntimeProbe(core, Path(directory))
        try:
            output = runtime.read_results(disposable, len(cases) * RESULT_SIZE + 4, frames=600)
        finally:
            runtime.close()
    completed = struct.unpack_from("<I", output, len(cases) * RESULT_SIZE)[0]
    if completed != MAGIC:
        raise RuntimeError(f"SC3 ARM bootstrap did not finish: magic{completed:#x}")
    failures, golden = [], []
    for index, case in enumerate(cases):
        block = output[index * RESULT_SIZE:(index + 1) * RESULT_SIZE]
        returned = struct.unpack_from("<I", block)[0]
        observed = block[4:32]
        result = {"name": case["name"], "calls": [[hex(f), *args] for f, *args in case["calls"]], "result": "PASS"}
        if "expected_instance_hex" in case:
            result["expected_instance_hex"] = case["expected_instance_hex"]
            result["observed_instance_hex"] = observed.hex()
            if observed.hex() != case["expected_instance_hex"]:
                result["result"] = "FAIL"
                result["observed_instance"] = asdict(unpack_instance(observed))
                result["expected_instance"] = asdict(unpack_instance(bytes.fromhex(case["expected_instance_hex"])))
        if "expected_inventory" in case:
            result["expected_inventory"] = case["expected_inventory"]
            result["observed_inventory"] = {i: block[34 + i - 100] for i in case["expected_inventory"]}
            if result["expected_inventory"] != result["observed_inventory"]:
                result["result"] = "FAIL"
        if "expected_candidates" in case:
            result["expected_candidates"] = case["expected_candidates"]
            result["observed_candidates"] = [{"id": block[84 + j], "recipe_variant": block[148 + j]} for j in range(returned)]
            if result["expected_candidates"] != result["observed_candidates"]:
                result["result"] = "FAIL"
        if result["result"] != "PASS":
            failures.append(result)
        golden.append(result)
    verification = {"result": "PASS" if not failures else "FAIL", "cases": len(cases), "passed": len(cases) - len(failures),
                    "failed": len(failures), "method": "Unmodified SC3 Thumb routines executed by bundled mGBA ARM7TDMI core, called by disposable in-memory ARM bootstrap; seed and expected reference outputs compared byte-for-byte.",
                    "source_rom_sha256": sha(rom), "core_sha256": sha(core.read_bytes()),
                    "bootstrap_rom_sha256": sha(disposable), "completed_magic": hex(completed), "frames": 600,
                    "scope": "Constructors, original recalc, removal including inventory, dismantling, reforge, actual setter sequences used by enhancement/sharpen, and art/effect recipe resolver.",
                    "limitations": "No story/minigame UI was skipped into the normal runtime; this tests pure RAM inputs against original CPU functions. Does not prove a new cross-game host/companion implementation by itself.",
                    "reproduction_command": "python3 games/swordcraft-2-plus/scripts/extract_sc3_forging.py --verify-runtime", "golden_cases": golden}
    result_path = Path(__file__).resolve().parent.parent / "analysis/sc3_forging_runtime_verification.json"
    result_path.write_text(__import__("json").dumps(verification, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    if failures:
        raise RuntimeError(f"SC3 forging reference mismatch: {len(failures)}/{len(cases)}; see {result_path}")
    print(f"RUNTIME_SC3_FORGING_PASS {len(cases)}/{len(cases)} original-ROM cases")
    return {k: v for k, v in verification.items() if k != "golden_cases"} | {"golden_cases_file": "analysis/sc3_forging_runtime_verification.json"}
