#!/bin/bash
set -euo pipefail
cd /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
D=/Users/ninja/Fun/waddle-wars/docs/review/graphics12-release
B=$PWD/build/guest-leaderboard-release-r2/graphics12
export WW_WRANGLER=/Users/ninja/Fun/waddle-wars/leaderboard/node_modules/.bin/wrangler
python3 tools/release/publish_web_candidate.py promote "$B/package" --browser-receipt "$D/browser.json" --gallery "$B/gallery-work" --expected-root "$(cat "$D/expected-root.txt")" > "$D/promote.log" 2>&1
curl --fail --silent --show-error 'https://play.waddlewars.io/?release_check=web-20261030-296b4bf86b36' -o "$D/public-root.html"
python3 - <<'CHECK'
import json,hashlib
from pathlib import Path
D=Path('/Users/ninja/Fun/waddle-wars/docs/review/graphics12-release');m=json.load(open('build/guest-leaderboard-release-r2/graphics12/package/candidate-artifacts.json'));actual=hashlib.sha256((D/'public-root.html').read_bytes()).hexdigest();assert actual==m['files']['index.html']['sha256'];print('Public production root verified:',m['build_id'])
CHECK
