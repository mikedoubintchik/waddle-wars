#!/bin/bash
set -euo pipefail
cd /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
export GALLERY_PYTHON=/Users/ninja/.cache/codex-runtimes/codex-primary-runtime/dependencies/python/bin/python3
O="$PWD/qa_shots/guest-leaderboard-20261024/obstacle-textures12"
"$GALLERY_PYTHON" tools/qa/gallery_iteration.py build --dir "$O" --acceptance "$O/accepted-captures.json"
"$GALLERY_PYTHON" tools/qa/gallery_iteration.py delivery-delta --dir "$O"
