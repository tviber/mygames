#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
case_id= report= screenshots= gui=0
while (($#)); do
  case "$1" in
    --case) case_id="${2:?missing case}"; shift 2 ;;
    --report) report="${2:?missing path}"; shift 2 ;;
    --screenshots) screenshots="${2:?missing directory}"; shift 2 ;;
    --gui) gui=1; shift ;;
    -h|--help)
      echo "Usage: scripts/playtest-agent.sh [--case ID|furnace|left-hall|hut|ice-prison|gallery-library|feedback] [--report FILE] [--gui [--screenshots DIR]]"
      echo "Runs fixture-start keyboard replays in an isolated save profile. Prints PLAYTEST_RESULT <JSON>; exits 1 on a failed route. GODOT selects Godot 4."
      exit 0 ;;
    *) printf 'Unknown argument: %s\n' "$1" >&2; exit 2 ;;
  esac
done
if [[ -n "$screenshots" && "$gui" != 1 ]]; then
  echo "--screenshots requires --gui" >&2
  exit 2
fi
report=${report:-"$PWD/playtest-agent.json"}
case "$report" in /*) ;; *) report="$PWD/$report";; esac
mkdir -p "$(dirname "$report")"
if [[ -n "$screenshots" ]]; then
  mkdir -p "$screenshots"
  screenshots=$(cd "$screenshots" && pwd -P)
fi
export DC_PLAYTEST_CASE="$case_id" DC_PLAYTEST_REPORT="$report" DC_PLAYTEST_SCREENSHOT="$screenshots"
project="$root/godot"
# shellcheck source=playtest-common.sh
source "$root/scripts/playtest-common.sh"
playtest_init
playtest_import >&2
if [[ "$gui" == 1 ]]; then
  playtest_run 90 --path "$test_project" res://tests/playtest/agent_routes.tscn
else
  playtest_run 90 --headless --path "$test_project" res://tests/playtest/agent_routes.tscn
fi
