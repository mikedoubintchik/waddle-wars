#!/bin/bash
set -euo pipefail
cd /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
PY=/Users/ninja/.cache/codex-runtimes/codex-primary-runtime/dependencies/python/bin/python3
O=qa_shots/guest-leaderboard-20261024/hazard-grounding12
"$PY" /Users/ninja/Fun/waddle-wars/docs/review/hazard-grounding12/comparisons.py
"$PY" tools/qa/gallery_iteration.py review --dir "$O" --export "$O/export-final"
