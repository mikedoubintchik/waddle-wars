#!/bin/bash
set -euo pipefail
cd /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
O=$PWD/qa_shots/guest-leaderboard-20261024/world-pickups12
python3 tools/qa/chrome_reference_export.py --silent prepare "$O/export-sea"
python3 tools/qa/chrome_reference_export.py --silent build "$O/export-sea" --reuse-imports-from "$O/export-r2" > "$O/sea-build.log" 2>&1
