#!/bin/bash
set -euo pipefail
cd /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/build/guest-leaderboard-release-r2/graphics12/source
python3 -m unittest discover -s tools/release -p 'test_*.py' -q > /Users/ninja/Fun/waddle-wars/docs/review/native12-release/release-tests-r2.log 2>&1
