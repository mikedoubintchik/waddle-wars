#!/bin/sh
set -eu
TASK_ROOT=/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
TASK_PY=/Users/ninja/.cache/codex-runtimes/codex-primary-runtime/dependencies/python/bin/python3
mkdir -p "$TASK_ROOT/build/analytics-reporting"
cd "$TASK_ROOT/tools/analytics"
PYTHONDONTWRITEBYTECODE=1 "$TASK_PY" -m unittest test_collect_live -v
PYTHONDONTWRITEBYTECODE=1 "$TASK_PY" collect_live.py --start 2026-10-23 --end 2026-10-29 > "$TASK_ROOT/build/analytics-reporting/provider-readback.json"
"$TASK_PY" - <<'PY'
import json
from pathlib import Path
p=Path('/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/build/analytics-reporting/provider-readback.json')
d=json.loads(p.read_text())
for k,v in d['sources'].items():
 print(k,v['status'],v.get('error',''),len(v.get('rows',[])))
for name in ('website','gameplay_web_ios_android','android_vitals','ios_store'):
 assert d['sources'][name]['status']=='accessible',name
assert d['sources']['ios_store']['ongoing_request_ids']
print('Live source access checks: website, gameplay, Android vitals, Apple reporting passed. Google bulk status reported separately.')
PY
