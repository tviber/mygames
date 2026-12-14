#!/usr/bin/env bash
# Source from a playtest launcher. The installed game/project is never renamed.
playtest_init() {
    game=${GODOT:-godot}
    command -v "$game" >/dev/null || { echo "Godot not found: $game (set GODOT to the executable)" >&2; return 2; }
    profile=$(mktemp -d "${TMPDIR:-/tmp}/dc-playtest.XXXXXXXX")
    profile=$(cd "$profile" && pwd -P)
    test_project="$profile/project"
    # Unique project name isolates macOS (which does not use XDG for user://).
    local prefix=${1:-DCPlaytest} data_root
    case "$prefix" in DCPlaytest|DCRegression) ;; *) rm -rf -- "$profile"; return 2 ;; esac
    local name="$prefix-${profile##*.}"
    case "$(uname -s)" in
        Darwin) data_root="$HOME/Library/Application Support/Godot/app_userdata" ;;
        Linux) data_root="$profile/data/godot/app_userdata" ;;
        *) echo "Playtest launchers currently support macOS and Linux." >&2; rm -rf -- "$profile"; return 2 ;;
    esac
    test_user_dir="$data_root/$name"
    if [[ -e "$test_user_dir" || -L "$test_user_dir" ]]; then
        echo "Refusing to reuse an existing Godot profile." >&2
        rm -rf -- "$profile"; return 2
    fi
    export XDG_CACHE_HOME="$profile/cache" XDG_CONFIG_HOME="$profile/config" XDG_DATA_HOME="$profile/data"
    export DEMON_CASTLE_PLAYTEST_USER_DIR="$test_user_dir"
    export DEMON_CASTLE_TEST_PROFILE="$name"
    # Use the random directory as this process's cleanup boundary. On macOS
    # only clean the separately allocated, unique profile path, never its parent.
    trap 'rm -rf -- "$profile" "$test_user_dir"' EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    mkdir -p "$XDG_CACHE_HOME" "$XDG_CONFIG_HOME" "$XDG_DATA_HOME"
    local root
    root=$(dirname "$project")
    if [[ -z "${DEMON_CASTLE_PLAYTEST_BUILD:-}" ]]; then
        DEMON_CASTLE_PLAYTEST_BUILD=$(git -C "$root" rev-parse --verify HEAD 2>/dev/null || printf unknown)
        if git -C "$root" rev-parse --is-inside-work-tree >/dev/null 2>&1 &&
           [[ -n "$(git -C "$root" status --porcelain -- "$root")" ]]; then
            DEMON_CASTLE_PLAYTEST_BUILD+=" (working tree modified)"
        fi
    fi
    export DEMON_CASTLE_PLAYTEST_BUILD
    python3 - "$project" "$test_project" "$name" <<'PY'
import re
import sys
from pathlib import Path
from shutil import copytree, ignore_patterns

source, target = map(Path, sys.argv[1:3])
name = sys.argv[3]
settings = (source / "project.godot").read_text(encoding="utf-8")
settings, count = re.subn(r"(?m)^config/name=.*$", f'config/name="{name}"', settings)
if count != 1 or re.search(r"(?m)^config/use_custom_user_dir\s*=\s*true", settings):
    raise SystemExit("Unable to isolate Godot user data: unexpected project settings")
copytree(source, target, ignore=ignore_patterns(".godot", ".git", "build", ".DS_Store"))
# Reuse local derived assets when available, not editor state or saves.
# The mandatory --import still validates the source assets in the copy.
cache = source / ".godot/imported"
if cache.is_dir():
    copytree(cache, target / ".godot/imported", ignore=ignore_patterns("*.tmp"))
(target / "project.godot").write_text(settings, encoding="utf-8")
PY
}

# Bound external engine processes independently of in-game timeouts. A parse
# failure can prevent the test's own timer from ever running.
playtest_run() {
    local seconds=$1; shift
    python3 - "$seconds" "$game" "$@" <<'PY'
import subprocess
import sys
try:
    result = subprocess.run(sys.argv[2:], timeout=int(sys.argv[1]), check=False)
except subprocess.TimeoutExpired:
    print(f"Godot timed out after {sys.argv[1]} seconds", file=sys.stderr)
    sys.exit(124)
sys.exit(result.returncode if result.returncode >= 0 else 128 - result.returncode)
PY
}

playtest_import() {
    local log="$profile/import.log"
    if ! playtest_run 600 --headless --path "$test_project" --import >"$log" 2>&1; then
        cat "$log" >&2
        return 2
    fi
    # Cold imports in this project can load the theme before its font cache
    # exists. Repeat once, then reject actual script-load/parse errors.
    if grep -Eq 'SCRIPT ERROR: Parse Error|Failed to load script|ERROR:.*[Ff]ont|ERROR:.*theme' "$log"; then
        if ! playtest_run 120 --headless --path "$test_project" --import >"$log" 2>&1 ||
           grep -Eq 'SCRIPT ERROR: Parse Error|Failed to load script|ERROR:.*[Ff]ont|ERROR:.*theme' "$log"; then
            cat "$log" >&2
            return 2
        fi
    fi
}

playtest_verify_profile() {
    local probe="$test_project/.playtest_profile_check.gd"
    cat >"$probe" <<'GDSCRIPT'
extends SceneTree
func _initialize() -> void:
    var expected := OS.get_environment("DEMON_CASTLE_PLAYTEST_USER_DIR")
    var actual := OS.get_user_data_dir()
    if expected.is_empty() or actual.simplify_path() != expected.simplify_path():
        printerr("Refusing to write saves: Godot did not select the isolated user data directory")
        quit(2)
    else:
        quit()
GDSCRIPT
    local status=0
    playtest_run 30 --headless --path "$test_project" --script "$probe" || status=$?
    rm -f -- "$probe"
    return "$status"
}
