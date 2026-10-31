#!/bin/bash
set -euo pipefail
cd /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
export WW_WRANGLER=/Users/ninja/Fun/waddle-wars/leaderboard/node_modules/.bin/wrangler
C=/Users/ninja/Fun/waddle-wars/docs/review/challenge-style12-release
D=/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/build/guest-leaderboard-release-r2/challenge-style12
python3 - <<'META'
from pathlib import Path
import shutil
source=Path('qa_shots/guest-leaderboard-20261024/challenge-style12').resolve();dest=Path('build/guest-leaderboard-release-r2/challenge-style12/release-gallery');dest.mkdir()
for n in ['iteration.json','source-start.json','base-source.json','dependencies.json','capture-request.json','build-receipt.json']:
 shutil.copy2(source/n,dest/n)
for n in ['plans','gallery']:(dest/n).symlink_to(source/n,target_is_directory=True)
META
python3 tools/release/publish_web_candidate.py promote "$D" --browser-receipt "$C/browser.json" --gallery "$D/release-gallery" --expected-root "$(cat "$C/expected-root.txt")" > "$C/promote.log" 2>&1
