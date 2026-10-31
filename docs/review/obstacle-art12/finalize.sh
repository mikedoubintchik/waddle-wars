#!/bin/bash
set -euo pipefail
cd /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
P=/Users/ninja/.cache/codex-runtimes/codex-primary-runtime/dependencies/python/bin/python3
O=$PWD/qa_shots/guest-leaderboard-20261024/obstacle-art12
"$P" /Users/ninja/Fun/waddle-wars/docs/review/obstacle-art12/compare.py
"$P" tools/qa/gallery_iteration.py review --dir "$O" --export "$O/export-r2"
