#!/bin/bash
set -euo pipefail
cd /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
O=qa_shots/guest-leaderboard-20261024/seal-jump12
PY=/Users/ninja/.cache/codex-runtimes/codex-primary-runtime/dependencies/python/bin/python3
"$PY" - <<'PY'
from PIL import Image,ImageDraw
from pathlib import Path
O=Path('qa_shots/guest-leaderboard-20261024/seal-jump12')
for mode in ['desktop','mobile']:
 w,h=(400,225) if mode=='desktop' else (215,466)
 sheet=Image.new('RGB',(w*5,h*2+44),'#edf6fa'); d=ImageDraw.Draw(sheet)
 for i,route in enumerate(['runner_hud','runner_ice','avalanche_pressure_one','avalanche_pressure_two','avalanche_pressure_expired']):
  for j,folder in enumerate([O.parent/'hazard-footprint12',O]):
   im=Image.open(folder/'originals'/mode/(route+'.jpg')).resize((w,h));sheet.paste(im,(i*w,j*(h+22)+22));d.text((i*w+3,j*(h+22)+3),('Prior ' if j==0 else 'Current ')+route,fill='black')
 sheet.save(O/'comparison'/(mode+'-review.jpg'))
PY
while [ ! -f "$O/review-approved" ]; do sleep 2; done
/bin/bash /Users/ninja/Fun/waddle-wars/docs/review/seal-jump12/gallery.sh
