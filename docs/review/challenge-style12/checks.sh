#!/bin/bash
set -euo pipefail
cd /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
mkdir -p /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/challenge-style12/export/project/tests
for case_name in runner_inrun_art runner_repeat_play_ui; do
 cp "tests/${case_name}_test.gd" "tests/${case_name}_test.tscn" /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/challenge-style12/export/project/tests/
 godot --headless --path /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/challenge-style12/export/project "res://tests/${case_name}_test.tscn" > "/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/challenge-style12/${case_name}.log" 2>&1
 if rg 'SCRIPT ERROR|^ERROR:|FAIL|[1-9][0-9]* failed' "/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/challenge-style12/${case_name}.log" | rg -v '^ERROR: [0-9]+ resources still in use at exit \(run with --verbose for details\)\.$'; then exit 1; fi
 tail -4 "/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/challenge-style12/${case_name}.log"
done

/Users/ninja/.cache/codex-runtimes/codex-primary-runtime/dependencies/python/bin/python3 tools/design_system/build_challenge_hud_reference.py --source-root qa_shots/guest-leaderboard-20261024/challenge-style12/export/project --output qa_shots/guest-leaderboard-20261024/challenge-style12/references
