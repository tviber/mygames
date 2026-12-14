#!/usr/bin/env bash
# Fast content and existing behavior checks; not the source-input replay.
set -euo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
project="$root/godot"
if [[ $# -ne 0 ]]; then
    echo "Usage: GODOT=/path/to/godot $0" >&2
    exit 2
fi
cd "$root"
python3 scripts/validate_game_content.py --strict
python3 scripts/normalize_room_portals.py --check
python3 scripts/build_missions.py --check
python3 scripts/build_original_chests.py --check
python3 scripts/build_original_equipment.py --check
python3 scripts/build_original_services.py --check --place
python3 scripts/build_battle_backgrounds.py --check
python3 scripts/validate_original_portals.py
source "$root/scripts/playtest-common.sh"
playtest_init DCRegression
playtest_import
playtest_verify_profile
count=0
failed=0
while read -r scene marker; do
    log="$profile/${scene##*/}.log"
    if ! playtest_run 120 --headless --path "$test_project" "res://$scene.tscn" >"$log" 2>&1 ||
       ! grep -Eq "^${marker}([[:space:]]|$)" "$log" ||
       grep -Eq '^SCRIPT ERROR:' "$log"; then
        echo "FAIL: $scene" >&2
        cat "$log" >&2
        failed=$((failed + 1))
        continue
    fi
    grep -E "^${marker}([[:space:]]|$)" "$log"
    count=$((count + 1))
done <<'CASES'
tests/integration_smoke INTEGRATION_OK
tests/battle_feedback_smoke BATTLE_FEEDBACK_OK
tests/fairy_shutter_smoke FAIRY_SHUTTER_SMOKE_OK
tests/skill_fx_smoke SKILL_FX_OK
tests/skill_fx_integration SKILL_FX_INTEGRATION_OK
tests/portal_traverse_smoke PORTAL_TRAVERSE_OK
tests/roam_contact_smoke ROAM_CONTACT_OK
tests/stage_walk_smoke STAGE_WALK_OK
tests/save_robustness_probe SAVE_ROBUSTNESS_OK
scenes/exploration/smoke_test SMOKE_OK
tests/original_items_smoke ORIGINAL_ITEMS_OK
tests/issue_2_regression ISSUE_2_REGRESSION_OK
CASES
if (( failed != 0 )); then
    printf 'PLAYTEST_SUITE_FAIL passed=%s failed=%s\n' "$count" "$failed" >&2
    exit 1
fi
printf 'PLAYTEST_SUITE_OK scenes=%s\n' "$count"
