#!/bin/bash
set -euo pipefail
cd /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
O=/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/hazards12
for state in SAFE CLOSING CRITICAL; do
 /Users/ninja/.cache/codex-runtimes/codex-primary-runtime/dependencies/python/bin/python3 tools/design_system/build_challenge_hud_reference.py --source-root "$PWD" --output "$O/references/$state" --danger-state "$state"
done
python3 tools/qa/chrome_reference_export.py serve "$O/export-r3" --port 54618 > "$O/server.log" 2>&1 &
SERVER=$!
trap 'kill "$SERVER" 2>/dev/null || true' EXIT
while [ ! -f "$O/final-visual-finished" ]; do sleep 2; done
