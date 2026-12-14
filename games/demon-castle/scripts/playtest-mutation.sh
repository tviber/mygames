#!/usr/bin/env bash
# Prove the real-input replay catches a former bug, without touching this checkout.
set -euo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
if [[ $# -gt 1 ]]; then
    echo "Usage: $0 [directory for clean and mutant receipts]" >&2
    exit 2
fi
if [[ $# -eq 1 ]]; then
    mkdir -p "$1"
    parent=$(cd "$1" && pwd -P)
else
    parent=${TMPDIR:-/tmp}
fi
out=$(mktemp -d "$parent/dc-mutation-reports.XXXXXXXX")
scratch=$(mktemp -d "${TMPDIR:-/tmp}/dc-mutant.XXXXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
case_id=ice-prison-no-throne-seal
"$root/scripts/playtest-agent.sh" --case "$case_id" --report "$out/clean.json"

# Copy the current work, not a hard-coded upstream state. Never mutate the
# golden expectations or the base checkout. Limit the patch to one room.
python3 - "$root" "$scratch" <<'PY'
import re
import sys
from pathlib import Path
from shutil import copytree, ignore_patterns

source, copy = map(Path, sys.argv[1:])
for dirname in ("godot", "scripts"):
    copytree(source / dirname, copy / dirname, ignore=ignore_patterns(".godot", ".git", "build"))
cache = source / ".godot/imported"
if cache.is_dir():
    copytree(cache, copy / "godot/.godot/imported", ignore=ignore_patterns("*.tmp"))
path = copy / "godot/data/rooms_walk.json"
content = path.read_text(encoding="utf-8")
found = re.compile(r'(?m)^(\s*)"id": "library-seal",$')
content, count = found.subn(
    r'\g<0>\n\1"onEnter": "throne-seal",\n\1"onEnterFlag": "throneSealSeen",', content
)
if count != 1:
    raise SystemExit("Unable to mutate the one Ice Prison room")
path.write_text(content, encoding="utf-8")
PY
status=0
DEMON_CASTLE_PLAYTEST_BUILD="mutation: Ice Prison starts throne-seal" \
    "$scratch/scripts/playtest-agent.sh" --case "$case_id" --report "$out/mutant.json" || status=$?
python3 - "$out" "$status" "$case_id" <<'PY'
import json
import sys
from pathlib import Path

directory = Path(sys.argv[1])
status, case_id = int(sys.argv[2]), sys.argv[3]
clean = json.loads((directory / "clean.json").read_text())
mutant = json.loads((directory / "mutant.json").read_text())
assert clean["passed"] and clean["executed_count"] == 1, "Control run must pass exactly one route"
assert status == 1 and not mutant["passed"] and mutant["executed_count"] == 1, "Mutant did not fail as a route assertion"
case = mutant["coverage"][0]
assert case["id"] == case_id and not case["passed"] and case["steps"], "Mutant must fail after live input, not during setup"
step = case["steps"][0]
assert step["input"] == "down" and not step["passed"] and step["overlay"] == "cutscene", step
assert step["actual"][:2] == ["library-seal", 31], step
print(f"PLAYTEST_MUTATION_OK receipts={directory}")
PY
