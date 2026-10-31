#!/bin/bash
set -euo pipefail
A=/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
B=$A/qa_shots/guest-leaderboard-20261024/graphics-release12
S=$A/build/guest-leaderboard-release-r2/graphics12/source
mkdir -p "$B"
cd "$S"
python3 tools/qa/chrome_reference_export.py --silent prepare "$B/qa-export"
python3 tools/qa/chrome_reference_export.py --silent build "$B/qa-export" > "$B/qa-build.log" 2>&1
python3 tools/qa/chrome_reference_export.py serve "$B/qa-export" --port 54616 > "$B/server.log" 2>&1 &
pid=$!
trap 'kill "$pid" 2>/dev/null || true' EXIT
while [ ! -f "$B/visual-done" ]; do sleep 1; done
