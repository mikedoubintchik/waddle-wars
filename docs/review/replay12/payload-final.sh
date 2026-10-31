#!/bin/bash
set -euo pipefail
cd /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
WW12_PYTHON=/Users/ninja/.cache/codex-runtimes/codex-primary-runtime/dependencies/python/bin/python3
WW12_OUT=build/guest-leaderboard-release-r2/replay12
test -f "$WW12_OUT/base-ui-import-profile.json"
"$WW12_PYTHON" tools/art/ui_texture_imports.py prepare --root "$PWD" --pack build/guest-leaderboard-release-r2/run-loading/candidate/build/index.pck --output "$WW12_OUT/payload-final" --scope payload12 --quality 0.99 > "$WW12_OUT/payload-final-prepare.log"
/Applications/Godot.app/Contents/MacOS/Godot --headless --editor --import --audio-driver Dummy --path "$WW12_OUT/payload-final/project" > "$WW12_OUT/payload-final-import.log" 2>&1
/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path "$WW12_OUT/payload-final/project" --script res://decode.gd > "$WW12_OUT/payload-final-decode.log" 2>&1
"$WW12_PYTHON" tools/art/ui_texture_imports.py analyze --output "$WW12_OUT/payload-final" > "$WW12_OUT/payload-final-analysis.log"
"$WW12_PYTHON" tools/art/ui_texture_imports.py profile --root "$PWD" --output "$WW12_OUT/payload-final" --base-profile "$WW12_OUT/base-ui-import-profile.json" --base-profile-sha256 a3d8cea19b997b00383695642cec5a2434079f2cdb7a02c5db2469c2b4835874 > "$WW12_OUT/payload-final-profile.log"
cat "$WW12_OUT/payload-final-profile.log"
