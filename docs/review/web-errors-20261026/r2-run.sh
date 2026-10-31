#!/bin/bash
set -euo pipefail
cd /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
OUT="$PWD/qa_shots/guest-leaderboard-20261024/loading-reliability"
mkdir -p "$OUT/tests" "$OUT/tmp"
node --test tests/test_loading_clock.mjs tools/tests/web_analytics.test.mjs web-host/src/telemetry.test.mjs > "$OUT/node-tests.log" 2>&1
node tools/test_web_shell_behaviour.mjs > "$OUT/shell-tests.log" 2>&1
python3 tools/sync_web_analytics.py --check
if ! TMPDIR="$OUT/tmp" WW_TEST_EVIDENCE_DIR="$OUT/tests" WW_TEST_IMPORT_TIMEOUT=240 GODOT=/Applications/Godot.app/Contents/MacOS/Godot bash run_tests.sh telemetry scene_router_recovery scene_router_presentation > "$OUT/godot-tests.log" 2>&1; then
  tail -65 "$OUT/godot-tests.log"
  exit 1
fi
tail -18 "$OUT/godot-tests.log"
tail -8 "$OUT/node-tests.log"
