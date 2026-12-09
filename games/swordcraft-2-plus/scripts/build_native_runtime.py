#!/usr/bin/env python3
"""Reproduce the macOS ARM64 Godot/libretro host without touching either ROM."""
from __future__ import annotations

import hashlib
import io
import platform
import subprocess
import sys
import tarfile
import urllib.request
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TOOLS = ROOT / '.tools'
NATIVE = ROOT / 'godot/native'
CPP_URL = 'https://github.com/godotengine/godot-cpp/archive/refs/tags/godot-4.4-stable.tar.gz'
CPP_SHA = '472c6e7f3f7a9d576f21e2c57d16390b46d238f98e69a47d84730e943f5c5506'
CORE_URL = 'https://buildbot.libretro.com/nightly/apple/osx/arm64/latest/mgba_libretro.dylib.zip'
CORE_SHA = '66cceab1b4b0f818e2a9076afb8a60143ba6cfa3a279e8369f03f225c281d254'


def download(url: str) -> bytes:
    request = urllib.request.Request(url, headers={'User-Agent': 'SwordcraftLocalBuild/1.0'})
    with urllib.request.urlopen(request, timeout=45) as response:
        return response.read()


def verify(data: bytes, expected: str, label: str):
    actual = hashlib.sha256(data).hexdigest()
    if actual != expected:
        raise ValueError(f'{label} SHA256 changed: {actual}; review the dependency before updating the pinned hash')


def main():
    if platform.system() != 'Darwin' or platform.machine() != 'arm64':
        raise SystemExit('This checked build supports macOS ARM64. Add and validate a target-specific host/core before using another platform.')
    TOOLS.mkdir(exist_ok=True)
    cpp = TOOLS / 'godot-cpp-godot-4.4-stable'
    if not cpp.exists():
        archive = download(CPP_URL)
        verify(archive, CPP_SHA, 'godot-cpp')
        with tarfile.open(fileobj=io.BytesIO(archive), mode='r:gz') as tar:
            tar.extractall(TOOLS, filter='data')
    core = NATIVE / 'bin/mgba_libretro.dylib'
    if not core.exists():
        archive = download(CORE_URL)
        with zipfile.ZipFile(io.BytesIO(archive)) as zip_file:
            member = next(n for n in zip_file.namelist() if n.endswith('.dylib'))
            payload = zip_file.read(member)
        verify(payload, CORE_SHA, 'mGBA libretro core')
        core.parent.mkdir(parents=True, exist_ok=True)
        core.write_bytes(payload)
    verify(core.read_bytes(), CORE_SHA, 'mGBA libretro core')
    venv = TOOLS / 'build-env'
    if not (venv / 'bin/python').exists():
        subprocess.run([sys.executable, '-m', 'venv', str(venv)], check=True)
    scons = venv / 'bin/scons'
    if not scons.exists():
        subprocess.run([str(venv / 'bin/pip'), 'install', 'scons==4.11.1'], check=True)
    subprocess.run([str(scons), 'platform=macos', 'arch=arm64', 'target=template_debug',
                    'build_profile=build_profile.json', '-j8'], cwd=NATIVE, check=True)
    host = NATIVE / 'bin/libswordcraft.macos.template_debug.arm64.dylib'
    subprocess.run(['codesign', '--force', '--sign', '-', str(host)], check=True)
    subprocess.run([sys.executable, str(ROOT / 'scripts/build_sc3_patch.py')], check=True)
    print('NATIVE_RUNTIME_BUILD_PASS')


if __name__ == '__main__':
    main()
