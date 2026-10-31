#!/bin/bash
set -euo pipefail
cd /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
O="$PWD/qa_shots/guest-leaderboard-20261024/obstacle-textures12"
python3 tools/qa/chrome_reference_export.py serve "$O/export-r4" --port 54616 > "$O/server.log" 2>&1 &
server_pid=$!
trap 'kill "$server_pid" 2>/dev/null || true' EXIT
while [ ! -f "$O/visual-r4-done" ]; do sleep 1; done
