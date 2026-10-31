#!/bin/bash
set -euo pipefail
cd /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
python3 tools/qa/gallery_iteration.py start --dir /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/avalanche12 --base qa_shots/guest-leaderboard-20261024/replay12/final-gallery/gallery/manifest.json --label avalanche12
