#!/bin/bash
set -euo pipefail
cd /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
O=$PWD/qa_shots/guest-leaderboard-20261024/world-pickups12
cp tests/runner_world_pickups_test.gd "$O/export/project/tests/"
godot --headless --path "$O/export/project" res://tests/runner_world_pickups_test.tscn > "$O/runner_world_pickups_final.log" 2>&1
if rg "SCRIPT ERROR|FAIL" "$O/runner_world_pickups_final.log"; then exit 1; fi
python3 tools/qa/chrome_reference_export.py serve "$O/export" --port 54618 > "$O/server.log" 2>&1 &
SERVER=$!
trap 'kill "$SERVER" 2>/dev/null || true' EXIT
while [ ! -f "$O/visual-final-finished" ]; do sleep 2; done
