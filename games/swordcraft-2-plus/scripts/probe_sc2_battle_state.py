#!/usr/bin/env python3
"""Read SC2 lifecycle/actor fields during isolated savestate replays.

No user ROM or save is changed. Output is diagnostic evidence, not an authorization
gate. Use --steps '0:60,256:1,0:60' for libretro button-mask:frame-count replay.
Optional --state-out saves a NEW temporary probe state, never the input state.
"""
from __future__ import annotations

import argparse
import ctypes as C
import hashlib
import json
import struct
import tempfile
from pathlib import Path

from verify_sc2_font_runtime import ROOT, RuntimeProbe


class BattleProbe(RuntimeProbe):
    def __init__(self, core_path, directory):
        super().__init__(core_path, directory)
        self.buttons = 0
        self.frame = 0
        self.last_video = None

        @C.CFUNCTYPE(C.c_int16, C.c_uint, C.c_uint, C.c_uint, C.c_uint)
        def inputs(_port, _device, _index, button):
            return (self.buttons >> button) & 1 if button < 16 else 0

        @C.CFUNCTYPE(None, C.c_void_p, C.c_uint, C.c_uint, C.c_size_t)
        def video(data, width, height, pitch):
            if data:
                self.last_video = (C.string_at(data, pitch * height), width, height, pitch)

        self.core.retro_set_input_state(inputs)
        self.core.retro_set_video_refresh(video)
        self.callbacks.extend([inputs, video])
        self.core.retro_unserialize.argtypes = [C.c_void_p, C.c_size_t]
        self.core.retro_unserialize.restype = C.c_bool
        self.core.retro_serialize_size.argtypes = []
        self.core.retro_serialize_size.restype = C.c_size_t
        self.core.retro_serialize.argtypes = [C.c_void_p, C.c_size_t]
        self.core.retro_serialize.restype = C.c_bool

    def restore(self, state: bytes):
        if state.startswith(b"SC3STATE1"):
            length = struct.unpack_from("<I", state, 9)[0]
            metadata = json.loads(state[13:13 + length])
            state = state[13 + length:]
            if hashlib.sha256(state).hexdigest() != metadata["native_sha256"]:
                raise RuntimeError("Isolated savestate bundle checksum failed")
        data = C.create_string_buffer(state)
        if not self.core.retro_unserialize(data, len(state)):
            raise RuntimeError("mGBA refused the supplied isolated savestate")

    def serialize(self):
        size = self.core.retro_serialize_size()
        data = C.create_string_buffer(size)
        if not self.core.retro_serialize(data, size):
            raise RuntimeError("mGBA could not serialize the isolated replay")
        return data.raw

    def read(self, address: int, size: int):
        for start, pointer, offset, length in self.memory_maps:
            if pointer and start <= address and address + size <= start + length:
                return C.string_at(pointer + offset + address - start, size)
        raise ValueError(f"Unmapped probe address {address:#x}+{size:#x}")

    def u32(self, address):
        return struct.unpack("<I", self.read(address, 4))[0]

    def sample(self):
        context = self.u32(0x030066D8)
        values = {"frame": self.frame, "buttons": self.buttons,
                  "context": f"0x{context:08x}",
                  "battle_stage_u16": struct.unpack("<H", self.read(0x030066B0, 2))[0],
                  "script_task": f"0x{self.u32(0x03006464):08x}",
                  "iwram_28d0": self.read(0x030028D0, 64).hex(),
                  "iwram_66b0": self.read(0x030066B0, 48).hex()}
        values["active_script_tasks"] = []
        for group in range(2):
            group_address = 0x03006480 + 0x10C * group
            group_bytes = self.read(group_address, 0x10C)
            for slot in range(8):
                if group_bytes[0] & (1 << slot):
                    task_bytes = group_bytes[0x2C + 0x1C * slot:0x48 + 0x1C * slot]
                    values["active_script_tasks"].append({"group": group, "slot": slot,
                        "address": f"0x{group_address + 0x2C + 0x1C * slot:08x}", "type": task_bytes[0],
                        "opcode": f"0x{struct.unpack_from('<H', task_bytes,2)[0]:04x}", "bytes": task_bytes.hex()})
        task = self.u32(0x03006464)
        if 0x02000000 <= task <= 0x0203FFE0 or 0x03000000 <= task <= 0x03007FE0:
            values["script_task_bytes"] = self.read(task, 32).hex()
        if not (0x02000000 <= context <= 0x0203E000 or 0x03000000 <= context <= 0x03006000):
            values["actor"] = None
            return values
        raw = self.read(context, 0x1A00)
        actor = raw[0x55C:0x55C + 0x130]
        values.update({"context_prefix": raw[:32].hex(), "lifecycle": raw[9], "enemy_count": raw[8],
                       "tick": struct.unpack_from("<I", raw, 4)[0],
                       "actor": {"address": f"0x{context + 0x55C:08x}", "id": actor[0], "phase": actor[2],
                                 "flags": f"0x{struct.unpack_from('<I',actor,8)[0]:08x}",
                                 "command_timer": struct.unpack_from("<H",actor,0x24)[0],
                                 "hp": struct.unpack_from("<I",actor,0xA0)[0],
                                 "max_hp": struct.unpack_from("<I",actor,0xA4)[0],
                                 "selected_weapon": actor[0x117], "command_slot": actor[0x116],
                                 "art": struct.unpack_from("<H",actor,0x106)[0],
                                 "weapons": [{"id": struct.unpack_from("<H",actor,0xB4+24*i)[0],
                                              "dur": struct.unpack_from("<I",actor,0xB8+24*i)[0],
                                              "max_dur": struct.unpack_from("<I",actor,0xBC+24*i)[0]} for i in range(3)]}})
        return values


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--rom", type=Path, default=ROOT / ".tools/sc2-original.gba")
    parser.add_argument("--state", type=Path)
    parser.add_argument("--core", type=Path, default=ROOT / "godot/native/bin/mgba_libretro.dylib")
    parser.add_argument("--steps", default="0:120")
    parser.add_argument("--sample-every", type=int, default=30)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--state-out", type=Path)
    parser.add_argument("--screenshot", type=Path, help="Optional PNG; requires Pillow")
    args = parser.parse_args()
    if args.state_out and args.state and args.state_out.resolve() == args.state.resolve():
        parser.error("--state-out must not overwrite the input state")
    rom = args.rom.read_bytes()
    with tempfile.TemporaryDirectory(prefix="sc2-battle-read-probe-") as temp:
        runtime = BattleProbe(args.core, Path(temp))
        try:
            runtime.read_results(rom, 4, 1)
            if args.state:
                runtime.restore(args.state.read_bytes())
            samples = [runtime.sample()]
            for step in args.steps.split(","):
                mask, frames = (int(v, 0) for v in step.split(":"))
                runtime.buttons = mask
                for _ in range(frames):
                    runtime.core.retro_run()
                    runtime.frame += 1
                    if runtime.frame % args.sample_every == 0:
                        samples.append(runtime.sample())
                samples.append(runtime.sample())
            if args.state_out:
                args.state_out.parent.mkdir(parents=True, exist_ok=True)
                args.state_out.write_bytes(runtime.serialize())
            if args.screenshot and runtime.last_video:
                from PIL import Image
                pixels, width, height, pitch = runtime.last_video
                # mGBA's default libretro build uses RGB565 with row padding.
                if pitch < width * 4:
                    pixels = b"".join(pixels[row * pitch:row * pitch + width * 2] for row in range(height))
                    image = Image.frombytes("RGB", (width, height), pixels, "raw", "BGR;16")
                else:
                    pixels = b"".join(pixels[row * pitch:row * pitch + width * 4] for row in range(height))
                    image = Image.frombytes("RGBA", (width, height), pixels, "raw", "BGRA").convert("RGB")
                args.screenshot.parent.mkdir(parents=True, exist_ok=True)
                image.resize((width * 3, height * 3), Image.Resampling.NEAREST).save(args.screenshot)
        finally:
            runtime.close()
    report = {"rom_sha256": hashlib.sha256(rom).hexdigest(), "input_state": str(args.state),
              "steps": args.steps, "evidence_only": True, "samples": samples}
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(report, indent=2) + "\n")
    print(json.dumps({"result": "OBSERVED", "samples": len(samples), "out": str(args.out), "last": samples[-1]}))


if __name__ == "__main__":
    main()
