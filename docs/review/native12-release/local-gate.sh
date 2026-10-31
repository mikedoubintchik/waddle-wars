#!/bin/bash
set -euo pipefail
cd /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/build/guest-leaderboard-release-r2/graphics12/source
D=/Users/ninja/Fun/waddle-wars/docs/review/native12-release
python3 tools/release/signing_preflight.py --identity-sha1 FDD4551BC510B9A31794CDA660864E324B883712 > "$D/apple-signing-preflight.json"
python3 tools/release/android_signing_preflight.py > "$D/android-signing-preflight.json"
python3 -m unittest discover -s tools/release -p 'test_*.py' -q > "$D/release-tests.log" 2>&1
