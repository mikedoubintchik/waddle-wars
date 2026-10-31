#!/bin/bash
set -euo pipefail
cd /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
O=/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/hazard-grounding12
bash /Users/ninja/Fun/waddle-wars/docs/review/hazard-grounding12/checks.sh
if [ -d "$O/originals" ]; then mv "$O/originals" "$O/rejected-r1-originals"; fi
python3 tools/qa/chrome_reference_export.py serve "$O/export-final" --port 54618 > "$O/server.log" 2>&1 &
SERVER=$!
trap 'kill "$SERVER" 2>/dev/null || true' EXIT
while [ ! -f "$O/final-visual-finished" ]; do sleep 2; done
