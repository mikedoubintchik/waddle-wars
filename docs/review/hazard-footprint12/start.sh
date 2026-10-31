#!/bin/bash
set -euo pipefail
cd /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
python3 tools/qa/gallery_iteration.py start --dir /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/hazard-footprint12 --base qa_shots/guest-leaderboard-20261024/hazard-grounding12/gallery/manifest.json --label hazard-footprint12
