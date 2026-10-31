#!/bin/bash
set -euo pipefail
cd /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
O=$PWD/qa_shots/guest-leaderboard-20261024/world-pickups12
python3 tools/qa/chrome_reference_export.py serve "$O/export-sea" --port 54618 > "$O/server.log" 2>&1 &
SERVER=$!
trap 'kill "$SERVER" 2>/dev/null || true' EXIT
while [ ! -f "$O/sea-visual-finished" ]; do sleep 2; done
