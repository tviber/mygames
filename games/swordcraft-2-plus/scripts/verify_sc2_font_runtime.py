#!/usr/bin/env python3
"""Verify every extended name glyph through the original SC2 reader in mGBA.

Usage (Python standard library only):
    python3 games/swordcraft-2-plus/scripts/verify_sc2_font_runtime.py

Reads the local original ROM, the font manifest, and the bundled libretro core.
Builds a temporary ARM bootstrap entirely in memory, invokes the original Thumb
glyph reader for each mapped source code, and compares the returned 24 bytes to
the SC3 source bitmap hash.  It writes only the JSON result under analysis/;
the core's system/save directory is an isolated temporary directory.
"""

from __future__ import annotations

import argparse
import ctypes as C
import hashlib
import json
import struct
import tempfile
from pathlib import Path

from extract_gba_rom import load_rom_bytes


ROOT = Path(__file__).resolve().parent.parent
BOOTSTRAP_OFFSET = 0x01F00000
GBA_ROM_BASE = 0x08000000
EWRAM_BASE = 0x02000000
COMPLETED_MAGIC = 0xFEEDCAFE


def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def bootstrap(font_address: int, table_address: int, count: int) -> bytes:
    """Assemble the small ARMv4T routine without external assembler packages.

    PC-relative literal loads and the conditional branch are resolved below;
    the remaining words are fixed ARMv4 instructions, documented in place.
    The original Thumb reader returns through BX, so LR is an ARM address.
    """
    words, literals, loads = [], [], []

    def literal(register: int, value: int) -> None:
        loads.append((len(words), register, len(literals)))
        words.append(0)
        literals.append(value)

    literal(13, 0x03007F00)                # ldr sp, =IWRAM stack
    literal(0, font_address)               # ldr r0, =relocated glyph base
    literal(1, 0x03003004)                 # font pointer used by SC2 reader
    words.append(0xE5810000)               # str r0, [r1]
    literal(4, table_address)              # ldr r4, =requested code list
    words.append(0xE3A05402)               # mov r5, #0x02000000
    literal(6, count)                      # ldr r6, =code count
    loop = len(words)
    words.append(0xE0D400B2)               # ldrh r0, [r4], #2
    literal(3, 0x0800474D)                 # original Thumb glyph reader
    words.append(0xE28FE000)               # add lr, pc, #0 -> after BX
    words.append(0xE12FFF13)               # bx r3
    words.append(0xE4850004)               # str r0, [r5], #4 (glyph pointer)
    words.append(0xE890038E)               # ldmia r0, {r1,r2,r3,r7,r8,r9}
    words.append(0xE8A5038E)               # stmia r5!, same six words
    words.append(0xE2566001)               # subs r6, r6, #1
    branch = len(words)
    words.append(0x1A000000 | ((loop - branch - 2) & 0xFFFFFF))
    literal(0, COMPLETED_MAGIC)
    words.append(0xE5850000)               # str r0, [r5]
    words.append(0xEAFFFFFE)               # b . (execution complete)
    code_bytes = len(words) * 4
    for instruction_index, register, literal_index in loads:
        displacement = code_bytes + literal_index * 4 - (instruction_index * 4 + 8)
        if not 0 <= displacement <= 4095:
            raise ValueError("Bootstrap literal is outside ARMv4 PC-relative load range")
        words[instruction_index] = 0xE59F0000 | register << 12 | displacement
    return struct.pack(f"<{len(words) + len(literals)}I", *(words + literals))


class GameInfo(C.Structure):
    _fields_ = [("path", C.c_char_p), ("data", C.c_void_p), ("size", C.c_size_t), ("meta", C.c_char_p)]


class MemoryDescriptor(C.Structure):
    _fields_ = [("flags", C.c_uint64), ("ptr", C.c_void_p), ("offset", C.c_size_t),
                ("start", C.c_size_t), ("select", C.c_size_t), ("disconnect", C.c_size_t),
                ("length", C.c_size_t), ("addrspace", C.c_char_p)]


class MemoryMap(C.Structure):
    _fields_ = [("descriptors", C.POINTER(MemoryDescriptor)), ("count", C.c_uint)]


class RuntimeProbe:
    def __init__(self, core_path: Path, temporary_directory: Path):
        self.core = C.CDLL(str(core_path.resolve()))
        self.directory = str(temporary_directory).encode()
        self.memory_maps = []
        self.callback_errors = []
        self.initialized = False
        self.loaded = False

        @C.CFUNCTYPE(C.c_bool, C.c_uint, C.c_void_p)
        def environment(command, data):
            try:
                if command in (9, 31):  # system/save directory
                    C.cast(data, C.POINTER(C.c_char_p))[0] = self.directory
                    return True
                if command == 10:  # pixel format is not used by this probe
                    return C.cast(data, C.POINTER(C.c_uint))[0] <= 2
                if command in (18, 32, 35, 53):
                    return True
                if command in (36, 0x10000 | 36):  # RETRO_ENVIRONMENT_SET_MEMORY_MAPS
                    memory_map = C.cast(data, C.POINTER(MemoryMap)).contents
                    self.memory_maps = []
                    for index in range(memory_map.count):
                        descriptor = memory_map.descriptors[index]
                        self.memory_maps.append((descriptor.start, descriptor.ptr, descriptor.offset, descriptor.length))
                    return True
                return False
            except Exception as error:
                self.callback_errors.append(str(error))
                return False

        @C.CFUNCTYPE(None, C.c_void_p, C.c_uint, C.c_uint, C.c_size_t)
        def video(_data, _width, _height, _pitch):
            pass

        @C.CFUNCTYPE(None, C.c_int16, C.c_int16)
        def audio(_left, _right):
            pass

        @C.CFUNCTYPE(C.c_size_t, C.POINTER(C.c_int16), C.c_size_t)
        def audio_batch(_data, frames):
            return frames

        @C.CFUNCTYPE(None)
        def poll():
            pass

        @C.CFUNCTYPE(C.c_int16, C.c_uint, C.c_uint, C.c_uint, C.c_uint)
        def input_state(_port, _device, _index, _id):
            return 0

        # ctypes callbacks must remain strongly referenced until retro_deinit.
        self.callbacks = [environment, video, audio, audio_batch, poll, input_state]
        for name, callback in zip(("environment", "video_refresh", "audio_sample", "audio_sample_batch", "input_poll", "input_state"), self.callbacks):
            function = getattr(self.core, "retro_set_" + name)
            function.argtypes = [type(callback)]
            function.restype = None
            function(callback)
        self.core.retro_init.argtypes = []
        self.core.retro_init.restype = None
        self.core.retro_load_game.argtypes = [C.POINTER(GameInfo)]
        self.core.retro_load_game.restype = C.c_bool
        self.core.retro_run.argtypes = []
        self.core.retro_run.restype = None
        self.core.retro_get_memory_data.argtypes = [C.c_uint]
        self.core.retro_get_memory_data.restype = C.c_void_p
        self.core.retro_get_memory_size.argtypes = [C.c_uint]
        self.core.retro_get_memory_size.restype = C.c_size_t
        self.core.retro_unload_game.argtypes = []
        self.core.retro_unload_game.restype = None
        self.core.retro_deinit.argtypes = []
        self.core.retro_deinit.restype = None

    def read_results(self, rom: bytes, size: int, frames: int) -> bytes:
        self.core.retro_init()
        self.initialized = True
        # The buffer and path remain alive throughout the libretro session.
        self.rom_buffer = C.create_string_buffer(rom)
        self.game_path = self.directory + b"/font-probe.gba"
        info = GameInfo(self.game_path, C.cast(self.rom_buffer, C.c_void_p), len(rom), None)
        if not self.core.retro_load_game(C.byref(info)):
            raise RuntimeError("mGBA rejected the temporary bootstrap ROM")
        self.loaded = True
        for _ in range(frames):
            self.core.retro_run()
        if self.callback_errors:
            raise RuntimeError("libretro environment callback failed: " + "; ".join(self.callback_errors))
        for start, pointer, offset, length in self.memory_maps:
            if start == EWRAM_BASE and pointer and length >= size:
                return C.string_at(pointer + offset, size)
        pointer = self.core.retro_get_memory_data(2)  # RETRO_MEMORY_SYSTEM_RAM
        length = self.core.retro_get_memory_size(2)
        if pointer and length >= size:
            return C.string_at(pointer, size)
        raise RuntimeError("mGBA did not expose a large enough EWRAM memory descriptor")

    def close(self) -> None:
        if self.loaded:
            self.core.retro_unload_game()
            self.loaded = False
        if self.initialized:
            self.core.retro_deinit()
            self.initialized = False


def verify(rom_path: Path, manifest_path: Path, core_path: Path, frames: int = 3) -> dict:
    original, _ = load_rom_bytes(rom_path)
    manifest_bytes = manifest_path.read_bytes()
    manifest = json.loads(manifest_bytes)
    if sha(original) != manifest["base_sha256"]:
        raise ValueError("Original ROM SHA-256 does not match font manifest")
    rom = bytearray(original)
    if manifest["append_base"] < len(rom):
        raise ValueError("Manifest append region overlaps the original ROM")
    rom.extend(bytes(manifest["append_base"] - len(rom)))
    rom.extend(bytes.fromhex(manifest["append_hex"]))
    for change in manifest["writes"]:
        offset, before, after = change["offset"], bytes.fromhex(change["before"]), bytes.fromhex(change["after"])
        if rom[offset:offset + len(before)] != before:
            raise ValueError(f"Original-byte assertion failed at ROM {offset:#x}")
        rom[offset:offset + len(after)] = after
    if sha(rom) != manifest["expanded_sha256"]:
        raise ValueError("Font-only expanded ROM does not match manifest SHA-256")
    if len(rom) > BOOTSTRAP_OFFSET:
        raise ValueError("Temporary bootstrap region would overlap the font-expanded ROM")
    results = list(manifest["code_map"].values())
    table_offset = BOOTSTRAP_OFFSET + 0x1000
    program = bootstrap(manifest["layout"]["font_glyph_base"] + GBA_ROM_BASE,
                        table_offset + GBA_ROM_BASE, len(results))
    rom.extend(bytes(table_offset + len(results) * 2 - len(rom)))
    rom[BOOTSTRAP_OFFSET:BOOTSTRAP_OFFSET + len(program)] = program
    for index, mapping in enumerate(results):
        # The CPU loads the pair as little-endian u16: the original reader
        # expects the encoded lead byte in its low byte, as in real game text.
        rom[table_offset + index * 2:table_offset + index * 2 + 2] = bytes.fromhex(mapping["sc2_code"])
    rom[:4] = struct.pack("<I", 0xEA000000 | ((BOOTSTRAP_OFFSET - 8) >> 2))
    with tempfile.TemporaryDirectory(prefix="sc2-font-probe-", dir="/tmp") as directory:
        runtime = RuntimeProbe(core_path, Path(directory))
        try:
            raw = runtime.read_results(bytes(rom), len(results) * 28 + 4, frames)
        finally:
            runtime.close()
    magic = struct.unpack_from("<I", raw, len(results) * 28)[0]
    if magic != COMPLETED_MAGIC:
        raise RuntimeError(f"Original glyph reader bootstrap did not finish: {magic:#x}")
    failures = []
    for index, mapping in enumerate(results):
        pointer = struct.unpack_from("<I", raw, index * 28)[0]
        glyph = raw[index * 28 + 4:index * 28 + 28]
        if sha(glyph) != mapping["glyph_sha256"]:
            failures.append({"code": mapping["sc2_code"], "pointer": f"0x{pointer:08X}"})
    if failures:
        raise RuntimeError(f"Runtime glyph mismatch: {failures}")
    return {"result": "PASS", "method": "Temporary ARM bootstrap calls the unmodified original Thumb glyph reader at CPU0x0800474C for every mapped source-name code; copy its returned24B glyph to EWRAM and compare bitmap SHA against SC3 source. No user ROM or SRAM written.",
            "core_sha256": sha(core_path.read_bytes()), "base_rom_sha256": sha(original),
            "font_expanded_sha256": manifest["expanded_sha256"],
            "mapped_source_codes_tested": len(results), "mapped_source_codes_passed": len(results),
            "new_glyph_count": len(manifest["new_glyphs"]), "completed_magic": hex(magic),
            "frames": frames, "font_manifest_sha256": sha(manifest_bytes),
            "reproduction_command": "python3 games/swordcraft-2-plus/scripts/verify_sc2_font_runtime.py",
            "dependencies": "Python standard library and bundled native mGBA libretro core"}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--rom", type=Path)
    parser.add_argument("--manifest", type=Path, default=ROOT / "analysis/sc2_font_extension.json")
    parser.add_argument("--core", type=Path, default=ROOT / "godot/native/bin/mgba_libretro.dylib")
    parser.add_argument("--frames", type=int, default=3)
    parser.add_argument("--out", type=Path, default=ROOT / "analysis/sc2_font_runtime_verification.json")
    args = parser.parse_args()
    if not 1 <= args.frames <= 120:
        parser.error("--frames must be between1 and120")
    rom_path = args.rom or next((ROOT / "original").glob("*铸剑物语+2*.zip"))
    report = verify(rom_path, args.manifest, args.core, args.frames)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    count = report["mapped_source_codes_tested"]
    print(f"RUNTIME_FONT_PASS {count}/{count} glyphs; {report['new_glyph_count']} added glyphs; original SC2 reader; {args.frames} frames")


if __name__ == "__main__":
    main()
