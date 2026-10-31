#!/bin/bash
set -euo pipefail
cd /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
cp tests/runner_feedback_hud_test.* qa_shots/guest-leaderboard-20261024/distance-units12/export/project/tests/
godot --headless --path qa_shots/guest-leaderboard-20261024/distance-units12/export/project res://tests/runner_feedback_hud_test.tscn > /Users/ninja/Fun/waddle-wars/docs/review/distance-units12-release/hud-gate.log 2>&1
rg 'DONE:|FAIL' /Users/ninja/Fun/waddle-wars/docs/review/distance-units12-release/hud-gate.log
