#!/bin/bash
set -euo pipefail
cd /Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars
O=qa_shots/guest-leaderboard-20261024/distance-units12
PY=/Users/ninja/.cache/codex-runtimes/codex-primary-runtime/dependencies/python/bin/python3
"$PY" - <<'PY'
from PIL import Image,ImageDraw
from pathlib import Path
O=Path('qa_shots/guest-leaderboard-20261024/distance-units12')
(O/'comparison').mkdir(exist_ok=True)
for mode in ['desktop','mobile']:
 w,h=(400,225) if mode=='desktop' else (215,466)
 sheet=Image.new('RGB',(w*5,h*2+44),'#edf6fa'); d=ImageDraw.Draw(sheet)
 for i,route in enumerate(['runner_hud','runner_ice','avalanche_pressure_one','avalanche_pressure_two','avalanche_pressure_expired']):
  for j,folder in enumerate([O.parent/'seal-jump12',O]):
   im=Image.open(folder/'originals'/mode/(route+'.jpg')).resize((w,h));sheet.paste(im,(i*w,j*(h+22)+22));d.text((i*w+3,j*(h+22)+3),('Prior ' if j==0 else 'Current ')+route,fill='black')
 sheet.save(O/'comparison'/(mode+'-review.jpg'))
# One cropped verification image; originals preserved.
im=Image.open(O/'originals/desktop/runner_distance_km.jpg');im.crop((570,45,1030,195)).save(O/'comparison/distance-km.jpg')
(O/'comparison/index.html').write_text('<!doctype html><title>Stable distance units</title><h1>Distance switches once at1000m</h1><p>QA metric fixture1120m; real shipping formatter. Phone touch emulation; not deployed.</p><img src="distance-km.jpg"><p><a href="../gallery/index.html">Reference/current gallery</a></p><img width=800 src="../originals/desktop/runner_distance_km.jpg"><img width=430 src="../originals/mobile/runner_distance_km.jpg">')
PY
"$PY" tools/qa/gallery_iteration.py review --dir "$O" --export "$O/export"
while [ ! -f "$O/review-approved" ]; do sleep 2; done
/bin/bash /Users/ninja/Fun/waddle-wars/docs/review/distance-units12/gallery.sh
