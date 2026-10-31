#!/bin/bash
set -euo pipefail
cd /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
python3 tools/qa/gallery_iteration.py plan --dir /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/challenge-style12
python3 tools/qa/chrome_reference_export.py prepare /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/challenge-style12/export
python3 tools/qa/chrome_reference_export.py --silent --reuse-imports-from /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/avalanche12/export-r3 build /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/challenge-style12/export > /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/challenge-style12/build.log 2>&1
mkdir -p /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/challenge-style12/export/project/tests
for case_name in runner_inrun_art runner_repeat_play_ui; do
 cp "tests/${case_name}_test.gd" "tests/${case_name}_test.tscn" /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/challenge-style12/export/project/tests/
 godot --headless --path /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/challenge-style12/export/project "res://tests/${case_name}_test.tscn" > "/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/challenge-style12/${case_name}.log" 2>&1
 if rg 'SCRIPT ERROR|^ERROR:|FAIL|[1-9][0-9]* failed' "/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/challenge-style12/${case_name}.log" | rg -v '^ERROR: [0-9]+ resources still in use at exit \(run with --verbose for details\)\.$'; then exit 1; fi
 tail -4 "/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/challenge-style12/${case_name}.log"
done
