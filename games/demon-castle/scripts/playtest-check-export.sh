#!/usr/bin/env bash
# Inspect an actual Godot release data export (not an executable/APK).
set -euo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
project="$root/godot"
if [[ $# -gt 1 ]]; then
    echo "Usage: $0 [Godot export preset, default: Windows Desktop]" >&2
    exit 2
fi
preset=${1:-Windows Desktop}
source "$root/scripts/playtest-common.sh"
playtest_init
playtest_import
# Godot stages every ZIP at a fixed name in its temp directory.
mkdir -p "$profile/export-tmp"
if ! TMPDIR="$profile/export-tmp" TEMP="$profile/export-tmp" TMP="$profile/export-tmp" \
    playtest_run 150 --headless --path "$test_project" --export-pack "$preset" "$profile/release.zip" >"$profile/export.log" 2>&1; then
    cat "$profile/export.log" >&2
    exit 1
fi
python3 - "$profile/release.zip" "$preset" <<'PY'
import sys
from zipfile import ZipFile

with ZipFile(sys.argv[1]) as archive:
    names = {name.removeprefix("res://").lstrip("/") for name in archive.namelist()}
# Imported/compiled files may live under .godot and have different suffixes.
bad = sorted(name for name in names if name.startswith(("dev/", "tests/"))
             or any(marker in name for marker in ("human_playtest", "agent_routes")))
assert not bad, f"Playtest files present in release pack: {bad}"
assert "scenes/main.tscn" in names or "scenes/main.tscn.remap" in names, "Pack is missing the main scene"
assert "data/rooms_walk.json" in names, "Pack is missing room data"
print(f"PLAYTEST_EXPORT_OK preset={sys.argv[2]} files={len(names)}")
PY
