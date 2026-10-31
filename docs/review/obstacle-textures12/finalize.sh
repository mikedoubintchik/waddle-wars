#!/bin/bash
set -euo pipefail
cd /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
O="$PWD/qa_shots/guest-leaderboard-20261024/obstacle-textures12"
PY=/Users/ninja/.cache/codex-runtimes/codex-primary-runtime/dependencies/python/bin/python3
"$PY" /Users/ninja/Fun/waddle-wars/docs/review/obstacle-textures12/compare.py
"$PY" tools/qa/gallery_iteration.py review --dir "$O" --export "$O/export-r4"
