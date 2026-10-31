#!/bin/bash
set -euo pipefail
cd /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
export WW_WRANGLER=/Users/ninja/Fun/waddle-wars/leaderboard/node_modules/.bin/wrangler
"$WW_WRANGLER" r2 object get waddle-wars-web/index.html --remote --config web-host/wrangler.toml --file /Users/ninja/Fun/waddle-wars/docs/review/distance-units12-release/root-before.html > /Users/ninja/Fun/waddle-wars/docs/review/distance-units12-release/root-fetch.log 2>&1
shasum -a 256 /Users/ninja/Fun/waddle-wars/docs/review/distance-units12-release/root-before.html | cut -d ' ' -f1 > /Users/ninja/Fun/waddle-wars/docs/review/distance-units12-release/expected-root.txt
python3 tools/release/publish_web_candidate.py stage /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/build/guest-leaderboard-release-r2/distance-units12 > /Users/ninja/Fun/waddle-wars/docs/review/distance-units12-release/stage.log 2>&1
while [ ! -f /Users/ninja/Fun/waddle-wars/docs/review/distance-units12-release/browser.json ]; do sleep 2; done
