#!/bin/bash
set -euo pipefail
cd /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
export WW_TEST_EVIDENCE_DIR="/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/avalanche12/tests"
./run_tests.sh runner_inrun_art runner_repeat_play_ui runner_guidance_hud runner_retry_hud runner_catch_pose runner_end_fidelity runner_end_save runner_death_boundary runner_covered_world > /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/avalanche12/checks.log 2>&1
tail -22 /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/avalanche12/checks.log
