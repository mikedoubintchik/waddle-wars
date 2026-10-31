#!/bin/bash
set -euo pipefail
cd /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
export WW_TEST_EVIDENCE_DIR="$PWD/build/guest-leaderboard-release-r2/replay12/tests-r3"
./run_tests.sh runner_progression runner_repeat_play cloud_save_reconcile runner_guidance > build/guest-leaderboard-release-r2/replay12/godot-corrections.log 2>&1
 tail -12 build/guest-leaderboard-release-r2/replay12/godot-corrections.log
