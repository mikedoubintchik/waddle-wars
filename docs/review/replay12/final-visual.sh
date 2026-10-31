#!/bin/bash
set -euo pipefail
cd /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
python3 tools/qa/gallery_iteration.py start --dir /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/replay12/final-gallery --base build/guest-leaderboard-release-r2/run-loading/release-gallery/gallery/manifest.json --label replay12-final-focused --dependencies /Users/ninja/Fun/waddle-wars/docs/review/replay12/scoped-dependencies.json
python3 tools/qa/gallery_iteration.py plan --dir /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/replay12/final-gallery
python3 tools/qa/chrome_reference_export.py serve /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/replay12 --port 54616 > /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/replay12/final-server.log 2>&1 &
server_pid=$!
trap 'kill "$server_pid" 2>/dev/null || true' EXIT
python3 - <<'WAIT'
import time
from pathlib import Path
p=Path('/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/replay12/final-visual-done')
end=time.monotonic()+600
while not p.exists() and time.monotonic()<end: time.sleep(1)
if not p.exists(): raise SystemExit('Visual budget reached; pending evidence retained')
WAIT
