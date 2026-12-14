#!/usr/bin/env bash
# Isolate save files from the play profile and from other regression runs.
set -euo pipefail
project=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
profile=$(mktemp -d)
trap 'rm -rf "$profile"' EXIT
export XDG_CACHE_HOME="$profile/cache"
export XDG_CONFIG_HOME="$profile/config"
export XDG_DATA_HOME="$profile/data"
export DEMON_CASTLE_TEST_PROFILE="$profile"
mkdir -p "$XDG_CACHE_HOME" "$XDG_CONFIG_HOME" "$XDG_DATA_HOME"
game=${GODOT:-godot}
"$game" --headless --path "$project" --import
"$game" --headless --path "$project" res://tests/issue_2_regression.tscn
