#!/bin/bash
set -euo pipefail
cd /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
C=/Users/ninja/Fun/waddle-wars/docs/review/challenge-style12-release
D=/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/build/guest-leaderboard-release-r2/challenge-style12
export WW_WRANGLER=/Users/ninja/Fun/waddle-wars/leaderboard/node_modules/.bin/wrangler
python3 tools/release/publish_web_candidate.py stage "$D" > "$C/stage.log" 2>&1
python3 - <<'PY'
from pathlib import Path
import time
p=Path('/Users/ninja/Fun/waddle-wars/docs/review/challenge-style12-release/browser.json');end=time.monotonic()+600
while not p.exists() and time.monotonic()<end:time.sleep(1)
if not p.exists():raise SystemExit('Browser acceptance pending')
PY
python3 tools/release/publish_web_candidate.py promote "$D" --browser-receipt "$C/browser.json" --gallery qa_shots/guest-leaderboard-20261024/challenge-style12 --expected-root "$(cat "$C/expected-root.txt")" > "$C/promote.log" 2>&1
