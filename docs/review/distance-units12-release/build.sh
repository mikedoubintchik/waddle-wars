#!/bin/bash
set -euo pipefail
cd /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
python3 tools/release/prepare_web_release.py /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/build/guest-leaderboard-release-r2/distance-units12 > /Users/ninja/Fun/waddle-wars/docs/review/distance-units12-release/build.log 2>&1
