# Runtime dependencies

- **mGBA libretro core**, version `0.11-199-0756cfb`, unmodified; Mozilla Public License 2.0. The downloaded
  ARM64 binary is pinned by SHA-256 in `scripts/build_native_runtime.py`.
  Sources: https://github.com/mgba-emu/mgba and
  https://github.com/libretro/mgba . Build distribution:
  https://buildbot.libretro.com/nightly/apple/osx/arm64/latest/mgba_libretro.dylib.zip .
  License: `MGBA-LICENSE.txt`.
- **godot-cpp**, tag `godot-4.4-stable`, MIT license. The source archive hash is
  pinned by the same build script; it is downloaded into ignored `.tools/` and
  compiled into the host. Source: https://github.com/godotengine/godot-cpp .
  License: `GODOT-CPP-LICENSE.txt`.
- **libretro API header**, from RetroArch tag `v1.20.0`; its permissive license
  is included at the top of `libretro.h`. Source:
  https://github.com/libretro/RetroArch/blob/v1.20.0/libretro-common/include/libretro.h .

No game ROM is part of the host or downloaded by its setup. It reads the two
user-supplied archives under `original/`. Patches are stored as byte writes and
applied to a memory copy, with the original ROM checksum verified first.
