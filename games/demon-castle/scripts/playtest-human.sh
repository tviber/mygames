#!/usr/bin/env bash
set -euo pipefail
base="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
project="$base/godot"
source "$base/scripts/playtest-common.sh"
verify=0
if [[ "${1:-}" == --verify ]] && [[ $# == 1 ]]; then
    verify=1
elif [[ $# != 0 ]]; then
    echo "Usage: $0 [--verify]" >&2; exit 2
fi
playtest_init
playtest_import
captures="$(mktemp -d "${TMPDIR:-/tmp}/dc-human-captures.XXXXXXXX")"
export DEMON_CASTLE_PLAYTEST_CAPTURE_DIR="$(cd "$captures" && pwd -P)"
printf 'F8 screenshots/context: %s\nKeys: F7 room picker · F8 evidence · F9 scripted fights/剧情\n' "$DEMON_CASTLE_PLAYTEST_CAPTURE_DIR"
if [[ "$verify" == 1 ]]; then
    export DEMON_CASTLE_PLAYTEST_VERIFY=1
    playtest_run 60 --headless --path "$test_project" res://dev/human_playtest.tscn
else
    unset DEMON_CASTLE_PLAYTEST_VERIFY
    "$game" --path "$test_project" res://dev/human_playtest.tscn
fi
