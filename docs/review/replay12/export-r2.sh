#!/bin/bash
set -euo pipefail
cd /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
python3 tools/qa/chrome_reference_export.py prepare /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/replay12
python3 tools/qa/chrome_reference_export.py --silent build /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/replay12 > /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/replay12-build.log 2>&1
