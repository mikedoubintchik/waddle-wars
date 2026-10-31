#!/bin/bash
set -euo pipefail
P=/Users/ninja/.cache/codex-runtimes/codex-primary-runtime/dependencies/python/bin/python3
$P tools/design_system/build_challenge_hud_reference.py --source-root qa_shots/guest-leaderboard-20261024/challenge-style12/export/project --output qa_shots/guest-leaderboard-20261024/challenge-style12/references
$P /Users/ninja/Fun/waddle-wars/docs/review/challenge-style12/finish.py
