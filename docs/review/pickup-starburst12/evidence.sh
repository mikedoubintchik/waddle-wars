#!/bin/bash
set -euo pipefail
cd /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
/Users/ninja/.cache/codex-runtimes/codex-primary-runtime/dependencies/python/bin/python3 /Users/ninja/Fun/waddle-wars/docs/review/pickup-starburst12/motion.py
/Users/ninja/.cache/codex-runtimes/codex-primary-runtime/dependencies/python/bin/python3 /Users/ninja/Fun/waddle-wars/docs/review/pickup-starburst12/compare.py
/Users/ninja/.cache/codex-runtimes/codex-primary-runtime/dependencies/python/bin/python3 tools/qa/gallery_iteration.py review --dir qa_shots/guest-leaderboard-20261024/pickup-starburst12 --export qa_shots/guest-leaderboard-20261024/pickup-starburst12/export
