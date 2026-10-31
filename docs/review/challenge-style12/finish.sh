#!/bin/bash
set -euo pipefail
P=/Users/ninja/.cache/codex-runtimes/codex-primary-runtime/dependencies/python/bin/python3
$P /Users/ninja/Fun/waddle-wars/docs/review/challenge-style12/finish.py
$P tools/qa/gallery_iteration.py build --dir qa_shots/guest-leaderboard-20261024/challenge-style12 --acceptance /Users/ninja/Fun/waddle-wars/docs/review/challenge-style12/visual-acceptance.json
$P tools/qa/gallery_iteration.py delivery-delta --dir qa_shots/guest-leaderboard-20261024/challenge-style12
