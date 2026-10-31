#!/bin/bash
set -euo pipefail
cd /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
O=$PWD/qa_shots/guest-leaderboard-20261024/ice-catch12
python3 - <<'CHECK'
from pathlib import Path
import subprocess
A=Path.cwd();O=A/'qa_shots/guest-leaderboard-20261024/ice-catch12';p=O/'export/project/scripts/runner/runner_game.gd';current=p.read_bytes();prior=(A/'qa_shots/guest-leaderboard-20261024/ramp-motion12/export/project/scripts/runner/runner_game.gd').read_bytes()
try:
 p.write_bytes(prior)
 with (O/'runner_platform_baseline.log').open('w') as log:
  result=subprocess.run(['godot','--headless','--path',str(O/'export/project'),'res://tests/runner_platform_tests.tscn'],stdout=log,stderr=subprocess.STDOUT)
 actual=[line for line in (O/'runner_platform_tests.log').read_text().splitlines() if '[runner_platform] FAIL' in line]
 baseline=[line for line in (O/'runner_platform_baseline.log').read_text().splitlines() if '[runner_platform] FAIL' in line]
 assert actual==baseline and len(baseline)==3,(actual,baseline)
 print('Identical3 unrelated touch fixture failures reproduce with prior game source; no release approval claimed.')
finally:p.write_bytes(current)
CHECK
python3 tools/qa/gallery_iteration.py plan --dir "$O"
python3 tools/qa/chrome_reference_export.py --silent prepare "$O/export-r2"
python3 tools/qa/chrome_reference_export.py --silent build "$O/export-r2" > "$O/build.log" 2>&1
