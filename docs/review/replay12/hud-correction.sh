#!/bin/bash
set -euo pipefail
cd /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
export WW_TEST_EVIDENCE_DIR="/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/replay12/hud-tests"
./run_tests.sh runner_inrun_art > /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/replay12/hud-correction-tests.log 2>&1
tail -5 /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/replay12/hud-correction-tests.log
python3 tools/qa/gallery_iteration.py plan --dir /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/replay12/final-gallery
python3 tools/qa/chrome_reference_export.py prepare /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/replay12/hud-correction
python3 tools/qa/chrome_reference_export.py --silent --reuse-imports-from /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/replay12 build /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/replay12/hud-correction > /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/replay12/hud-correction-build.log 2>&1
