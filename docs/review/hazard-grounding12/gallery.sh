#!/bin/bash
set -euo pipefail
cd /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
O=qa_shots/guest-leaderboard-20261024/hazard-grounding12
PY=/Users/ninja/.cache/codex-runtimes/codex-primary-runtime/dependencies/python/bin/python3
"$PY" tools/qa/gallery_iteration.py build --dir "$O" --acceptance /Users/ninja/Fun/waddle-wars/docs/review/hazard-grounding12/visual-acceptance.json
"$PY" tools/qa/gallery_iteration.py delivery-delta --dir "$O"
