#!/bin/bash
set -euo pipefail
cd /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
/Users/ninja/.cache/codex-runtimes/codex-primary-runtime/dependencies/python/bin/python3 tools/qa/gallery_iteration.py build --dir qa_shots/guest-leaderboard-20261024/avalanche12 --acceptance /Users/ninja/Fun/waddle-wars/docs/review/avalanche12/visual-acceptance.json
/Users/ninja/.cache/codex-runtimes/codex-primary-runtime/dependencies/python/bin/python3 tools/qa/gallery_iteration.py delivery-delta --dir qa_shots/guest-leaderboard-20261024/avalanche12
