#!/bin/bash
set -euo pipefail
A=/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
D=/Users/ninja/Fun/waddle-wars/docs/review/graphics12-release
B=$A/build/guest-leaderboard-release-r2/graphics12
cd "$A"
/Users/ninja/.cache/codex-runtimes/codex-primary-runtime/dependencies/python/bin/python3 "$D/sheets.py"
while [ ! -f "$D/visual-accepted" ]; do sleep 1; done
/Users/ninja/.cache/codex-runtimes/codex-primary-runtime/dependencies/python/bin/python3 tools/qa/gallery_iteration.py build --dir "$B/gallery-work" --acceptance "$B/gallery-work/accepted-captures.json"
/Users/ninja/.cache/codex-runtimes/codex-primary-runtime/dependencies/python/bin/python3 tools/qa/gallery_iteration.py delivery-delta --dir "$B/gallery-work"
export WW_WRANGLER=/Users/ninja/Fun/waddle-wars/leaderboard/node_modules/.bin/wrangler
"$WW_WRANGLER" r2 object get waddle-wars-web/index.html --remote --config web-host/wrangler.toml --file "$D/root-before.html" > "$D/root-fetch.log" 2>&1
shasum -a 256 "$D/root-before.html" | cut -d' ' -f1 > "$D/expected-root.txt"
python3 tools/release/publish_web_candidate.py stage "$B/package" > "$D/stage.log" 2>&1
while [ ! -f "$D/browser.json" ]; do sleep 1; done
