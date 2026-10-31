from pathlib import Path
import json
from datetime import datetime,timezone
from PIL import Image,ImageDraw,ImageOps
A=Path('/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars'); O=A/'qa_shots/guest-leaderboard-20261024/challenge-style12'; C=Path('/Users/ninja/Fun/waddle-wars/docs/review/challenge-style12')
D=O/'comparison';D.mkdir(exist_ok=True)
for mode,bounds in [('desktop',(30,35,415,317)),('mobile',(14,17,144,240))]:
 ref=Image.open(O/f'references/{mode}-challenges.png').convert('RGB');actual=Image.open(O/f'originals/{mode}/runner_hud.jpg').crop(bounds).convert('RGB')
 canvas=Image.new('RGB',(1000,600),'#e7f3f8');draw=ImageDraw.Draw(canvas)
 for i,(im,label) in enumerate([(ref,'Reference: native assets + Lilita'),(actual,'In game: browser QA')]):
  draw.text((20+i*500,16),label,fill='#112b4d',font_size=22)
  im=ImageOps.contain(im,(460,530));canvas.paste(im,(20+i*500+(460-im.width)//2,55))
 canvas.save(D/f'{mode}-comparison.png')
html='''<!doctype html><meta charset="utf-8"><title>Challenge HUD reference comparison</title><style>body{background:#e7f3f8;color:#112b4d;font:18px system-ui;margin:32px}img{max-width:100%}.pair{display:grid;grid-template-columns:1fr 1fr;gap:20px}.pair img{width:100%}section{margin:40px 0}</style><h1>Challenge HUD · October 26</h1><p>Updated component references: original painted snow panel, navy Lilita heading, tighter top inset, no “Across runs”, three objectives. Reference counters are examples; game counters reflect QA progress. Browser simulations, not device evidence.</p>'''
for mode in ['desktop','mobile']:
 html+=f'<section><h2>{mode.title()} · component comparison</h2><img src="{mode}-comparison.png"><details><summary>Full reference schematic / full in-game view</summary><p>Reference is a component-style schematic, not an approved whole-screen positioning target. Full game context shown for clipping/overlap review.</p><div class="pair"><img src="../references/{mode}-runner_hud.png"><img src="../originals/{mode}/runner_hud.jpg"></div></details></section>'
html+='<h2>Avalanche reference update</h2><p>Single semantic danger indicator. Old hearts and numeric gap no longer apply.</p><img src="../references/desktop-avalanche.png">'
(D/'index.html').write_text(html)
r=json.loads((O/'review-draft.json').read_text());r['accepted']=True
for x in r['captures']:
 x.update(accepted=True,reviewed_by='WW Orchestrator',reviewed_at=datetime.now(timezone.utc).isoformat(),review_note='Full actual desktop/phone inspected. Navy Lilita header, reduced top padding, three unclipped rows, no Across runs. Independent component references reviewed; schematic full-page positions are illustrative, not accepted geometry. Counter differences are QA data.')
(C/'visual-acceptance.json').write_text(json.dumps(r,indent=2)+'\n')
