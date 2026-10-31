#!/bin/bash
set -euo pipefail
cd /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
python3 tools/qa/chrome_reference_export.py serve /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/avalanche12/export-r3 --port 54616 > /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/avalanche12/server.log 2>&1 &
server_pid=$!
trap 'kill "$server_pid" 2>/dev/null || true' EXIT
python3 - <<'WAIT'
import time
from pathlib import Path
p=Path('/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/avalanche12/final-visual-done')
end=time.monotonic()+600
while not p.exists() and time.monotonic()<end: time.sleep(1)
if not p.exists(): raise SystemExit('Visual budget reached; pending evidence retained')
WAIT
python3 tools/qa/gallery_iteration.py review --dir qa_shots/guest-leaderboard-20261024/avalanche12 --export qa_shots/guest-leaderboard-20261024/avalanche12/export-r3
/Users/ninja/.cache/codex-runtimes/codex-primary-runtime/dependencies/python/bin/python3 /Users/ninja/Fun/waddle-wars/docs/review/avalanche12/postprocess.py
