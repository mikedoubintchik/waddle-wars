#!/bin/bash
set -euo pipefail
cd /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
python3 tools/qa/gallery_iteration.py plan --dir /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/avalanche12
python3 tools/qa/chrome_reference_export.py prepare /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/avalanche12/export-r3
python3 tools/qa/chrome_reference_export.py --silent --reuse-imports-from /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/avalanche12/export-r2 build /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/avalanche12/export-r3 > /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/avalanche12/export-r3.log 2>&1

# Reuse this batch's freshly imported isolated QA project for the two corrected
# fixtures. No second asset import; QA project has its own user-data identity.
mkdir -p qa_shots/guest-leaderboard-20261024/avalanche12/export-r3/project/tests
for case_name in runner_inrun_art runner_retry_hud runner_repeat_play_ui runner_guidance_hud; do
  cp "tests/${case_name}_test.gd" "tests/${case_name}_test.tscn" qa_shots/guest-leaderboard-20261024/avalanche12/export-r3/project/tests/
  godot --headless --path qa_shots/guest-leaderboard-20261024/avalanche12/export-r3/project "res://tests/${case_name}_test.tscn" > "qa_shots/guest-leaderboard-20261024/avalanche12/${case_name}-corrected.log" 2>&1
  if rg 'SCRIPT ERROR|^ERROR:|FAIL|[1-9][0-9]* failed' "qa_shots/guest-leaderboard-20261024/avalanche12/${case_name}-corrected.log" | rg -v '^ERROR: [0-9]+ resources still in use at exit \(run with --verbose for details\)\.$'; then exit 1; fi
  tail -4 "qa_shots/guest-leaderboard-20261024/avalanche12/${case_name}-corrected.log"
done
