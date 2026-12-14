#!/usr/bin/env bash
# Full-flow simulator. Never mix assisted and natural runs or reuse checkpoints.
set -euo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
project="$root/godot"
mode=${1:-}
if [[ "$mode" != natural && "$mode" != assist ]] || [[ $# -gt 3 ]]; then
    echo "Usage: $0 natural|assist [output directory] [real-time budget seconds]" >&2
    exit 2
fi
seconds=${3:-240}
if [[ ! "$seconds" =~ ^[1-9][0-9]{1,3}$ ]] || (( seconds > 3600 )); then
    echo "Budget must be 10–3600 seconds." >&2
    exit 2
fi
if [[ $# -ge 2 ]]; then
    mkdir -p "$2"
    parent=$(cd "$2" && pwd -P)
else
    parent=${TMPDIR:-/tmp}
fi
out=$(mktemp -d "$parent/dc-$mode.XXXXXXXX")
out=$(cd "$out" && pwd -P)
source "$root/scripts/playtest-common.sh"
playtest_init
playtest_import
playtest_verify_profile
export SIM_SEED=20261214 SIM_TIME_SCALE=60 SIM_MAX_SECONDS="$seconds"
export SIM_REPORT_PATH="$out/report.json" SIM_ASSIST=0
if [[ "$mode" == assist ]]; then export SIM_ASSIST=1; fi
unset SIM_MAX_PHASE SIM_STATE_IN SIM_STATE_OUT SIM_ROSTER SIM_SWEEP
printf 'PLAYTEST_PROGRESSION mode=%s seed=%s build=%s log=%s\n' \
    "$mode" "$SIM_SEED" "$DEMON_CASTLE_PLAYTEST_BUILD" "$out/simulator.log"
status=0
playtest_run "$((seconds + 25))" --headless --path "$test_project" \
    res://tests/manual/full_flow_sim.tscn >"$out/simulator.log" 2>&1 || status=$?
python3 - "$out" "$mode" "$status" "$SIM_SEED" "$DEMON_CASTLE_PLAYTEST_BUILD" <<'PY'
import json
import sys
from pathlib import Path

directory, mode, status, seed, build = sys.argv[1:]
out = Path(directory)
report_path = out / "report.json"
try:
    report = json.loads(report_path.read_text())
except (OSError, ValueError):
    print(f"No usable simulator report (engine exit {status}); inspect {out / 'simulator.log'}", file=sys.stderr)
    raise SystemExit(2)
assumptions = report["assumptions"]
valid = report["assist"] == (mode == "assist") and not report["started_from_state"]
passed = (valid and status == "0" and report["status"] == "completed" and report["chapter"] >= 9
          and "timeGateDukeDefeated" in report["flags"] and report["step_timeouts"] == 0
          and not (mode == "natural" and assumptions))
summary = dict(mode=mode, passed=passed, build=build, seed=int(seed), simulator_status=report["status"],
               last_phase=report["phase_key"], visited_rooms=report["visited_room_count"], engine_exit=int(status),
               assumptions=len(assumptions), report=str(report_path))
(out / "summary.json").write_text(json.dumps(summary, ensure_ascii=False, indent=2) + "\n")
print("PLAYTEST_PROGRESSION_RESULT " + json.dumps(summary, ensure_ascii=False), flush=True)
raise SystemExit(0 if passed else 1)
PY
