#!/bin/bash
set -euo pipefail
cd /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
export WW_TEST_EVIDENCE_DIR="$PWD/build/guest-leaderboard-release-r2/replay12/tests"
./run_tests.sh runner_pacing_calibration runner_progression runner_repeat_play cloud_save_reconcile runner_daily_challenge runner_route_sequences runner_guidance runner_obstacle runner_stream_staging runner_repeat_menu runner_inrun_art > build/guest-leaderboard-release-r2/replay12/godot-tests.log 2>&1
 tail -12 build/guest-leaderboard-release-r2/replay12/godot-tests.log
