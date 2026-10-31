#!/bin/bash
set -euo pipefail
cd /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
export WW_TEST_EVIDENCE_DIR="$PWD/build/guest-leaderboard-release-r2/replay12/tests-r4"
./run_tests.sh runner_progression > build/guest-leaderboard-release-r2/replay12/godot-progression-final.log 2>&1
 tail -12 build/guest-leaderboard-release-r2/replay12/godot-progression-final.log

python3 tools/qa/gallery_iteration.py plan --dir /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/build/guest-leaderboard-release-r2/replay12/integration-gallery
python3 tools/qa/chrome_reference_export.py prepare /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/build/guest-leaderboard-release-r2/replay12/export
python3 tools/qa/chrome_reference_export.py --silent build /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/build/guest-leaderboard-release-r2/replay12/export > /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/build/guest-leaderboard-release-r2/replay12/export-build.log 2>&1
