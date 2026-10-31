#!/bin/bash
set -euo pipefail
cd /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
python3 tools/qa/chrome_reference_export.py prepare /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/build/guest-leaderboard-release-r2/replay12/export
python3 tools/qa/chrome_reference_export.py --silent build /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/build/guest-leaderboard-release-r2/replay12/export > /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/build/guest-leaderboard-release-r2/replay12/export-build.log 2>&1
