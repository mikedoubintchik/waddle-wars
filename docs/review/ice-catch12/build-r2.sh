#!/bin/bash
set -euo pipefail
cd /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
O=$PWD/qa_shots/guest-leaderboard-20261024/ice-catch12
mkdir -p "$O/export/project/tests/fixtures/art"
cp tests/fixtures/art/runner_day_kit_catalog.json "$O/export/project/tests/fixtures/art/"
for n in runner_world_pickups runner_catch_pose runner_platform_tests; do
 stem="${n}_test"
 if [ "$n" = runner_platform_tests ]; then stem="$n"; fi
 cp "tests/${stem}.gd" "tests/${stem}.tscn" "$O/export/project/tests/"
 godot --headless --path "$O/export/project" "res://tests/${stem}.tscn" > "$O/${n}.log" 2>&1
 if rg 'SCRIPT ERROR|^ERROR:|FAIL|[1-9][0-9]* failed' "$O/${n}.log" | rg -v '^ERROR: [0-9]+ resources still in use at exit \(run with --verbose for details\)\.$'; then exit 1; fi
 tail -4 "$O/${n}.log"
done

python3 tools/qa/gallery_iteration.py plan --dir "$O"
python3 tools/qa/chrome_reference_export.py --silent prepare "$O/export-r2"
python3 tools/qa/chrome_reference_export.py --silent build "$O/export-r2" > "$O/build.log" 2>&1
