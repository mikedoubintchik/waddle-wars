#!/bin/bash
set -euo pipefail
cd /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
O=$PWD/qa_shots/guest-leaderboard-20261024/obstacle-textures12
python3 tools/qa/gallery_iteration.py plan --dir "$O"
python3 tools/qa/chrome_reference_export.py --silent prepare "$O/export-r3"
python3 tools/qa/chrome_reference_export.py --silent build "$O/export-r3" > "$O/build-r2.log" 2>&1
mkdir -p "$O/export-r3/project/tests/fixtures/art"
cp tests/fixtures/art/runner_day_kit_catalog.json "$O/export-r3/project/tests/fixtures/art/"
for n in runner_world_pickups runner_slide runner_powerup_countdown runner_stream_staging; do
 cp "tests/${n}_test.gd" "tests/${n}_test.tscn" "$O/export-r3/project/tests/"
 godot --headless --path "$O/export-r3/project" "res://tests/${n}_test.tscn" > "$O/${n}.log" 2>&1
 if rg 'SCRIPT ERROR|^ERROR:|FAIL|[1-9][0-9]* failed' "$O/${n}.log" | rg -v '^ERROR: [0-9]+ resources still in use at exit \(run with --verbose for details\)\.$'; then exit 1; fi
 tail -4 "$O/${n}.log"
done
