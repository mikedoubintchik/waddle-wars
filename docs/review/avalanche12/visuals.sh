#!/bin/bash
set -euo pipefail
cd /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
python3 tools/qa/chrome_reference_export.py serve /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/avalanche12/export-r2 --port 54616 > /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/avalanche12/server.log 2>&1 &
server_pid=$!
trap 'kill "$server_pid" 2>/dev/null || true' EXIT
python3 - <<'WAIT'
import time
from pathlib import Path
p=Path('/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/avalanche12/visual-done')
end=time.monotonic()+600
while not p.exists() and time.monotonic()<end: time.sleep(1)
if not p.exists(): raise SystemExit('Visual budget reached; pending evidence retained')
WAIT
