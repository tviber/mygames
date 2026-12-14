#!/usr/bin/env bash
# Isolate save files from the play profile and from other regression runs.
set -euo pipefail
project=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
profile=$(mktemp -d)
profile=$(cd "$profile" && pwd -P)
test_prefix=${2:-DCRegression}
test_name="$test_prefix-$(date +%s)-$$"
test_project="$profile/project"
case "$(uname -s)" in
	Darwin)
		user_data_root=$(python3 -c 'import os; print(os.path.join(os.path.expanduser("~"), "Library", "Application Support", "Godot", "app_userdata"))')
		;;
	*)
		user_data_root="$profile/data/godot/app_userdata"
		;;
esac
test_user_dir="$user_data_root/$test_name"
cleanup() {
	rm -rf "$profile" "$test_user_dir"
}
trap cleanup EXIT
export XDG_CACHE_HOME="$profile/cache"
export XDG_CONFIG_HOME="$profile/config"
export XDG_DATA_HOME="$profile/data"
export DEMON_CASTLE_TEST_PROFILE="$test_name"
mkdir -p "$XDG_CACHE_HOME" "$XDG_CONFIG_HOME" "$XDG_DATA_HOME"
mkdir -p "$test_project"
rsync -a --exclude=.git --exclude=.godot "$project/" "$test_project/"
python3 - "$project/project.godot" "$test_project/project.godot" "$test_name" <<'PY'
import re
import sys
from pathlib import Path

source, target, name = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3]
text = source.read_text()
text, count = re.subn(r'^config/name=.*$', f'config/name="{name}"', text, count=1, flags=re.M)
if count != 1:
    raise SystemExit("could not isolate Godot project user data")
target.write_text(text)
PY
game=${GODOT:-godot}
scene=${1:-res://tests/issue_2_regression.tscn}
"$game" --headless --path "$test_project" --import
"$game" --headless --path "$test_project" "$scene"
