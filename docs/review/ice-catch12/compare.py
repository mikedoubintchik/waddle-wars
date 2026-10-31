from pathlib import Path
from PIL import Image, ImageOps, ImageDraw, ImageFont
import json
A=Path('/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars')
O=A/'qa_shots/guest-leaderboard-20261024/ice-catch12'
B=A/'qa_shots/guest-leaderboard-20261024/pickup-starburst12'
C=O/'comparison';C.mkdir(exist_ok=True)
font=ImageFont.truetype('/System/Library/Fonts/Helvetica.ttc',24)
rows=[]
for route,title in [('runner_hud','Ice and shoulder snow'),('avalanche_catch_lift','Visible upright avalanche lift'),('avalanche_catch','Snow cover')]:
 for orientation in ['desktop','mobile']:
  current=O/'originals'/orientation/(route+'.jpg')
  if not current.exists():continue
  before_route='avalanche_catch' if route=='avalanche_catch_lift' else route
  before=B/'originals'/orientation/(before_route+'.jpg')
  sheet=Image.new('RGB',(1400,850 if orientation=='desktop' else 1550),'#e5f3f9');draw=ImageDraw.Draw(sheet)
  for col,path in enumerate([before,current]):
   im=Image.open(path);fit=ImageOps.contain(im,(680,sheet.height-80));sheet.paste(fit,(col*700+(700-fit.width)//2,70));draw.text((col*700+15,15),('Prior accepted' if col==0 else 'Current actual')+' '+orientation,font=font,fill='#153854')
  filename=route+'-'+orientation+'.jpg';sheet.save(C/filename,quality=94)
  rows.append('<h2>'+title+' · '+orientation+'</h2><img src="'+filename+'">')
(C/'index.html').write_text('<!doctype html><meta charset="utf-8"><title>Ice, snow and avalanche lift</title><style>body{background:#e5f3f9;color:#153854;font:18px system-ui;margin:30px}img{max-width:100%}</style><h1>Prior accepted design / current game</h1><p>Actual desktop and Chrome phone touch emulation. Same design and model; course placement and animation sampling may differ. Prior catch was sampled at1.8s; new lift view at0.9s shows the added lift before cover. Front view deferred by owner. Moving clips use actual engine playback after releasing QA staging. No deployment.</p><h2>Actual avalanche motion</h2><img src="../motion/catch.gif"><h2>Ice and snow in motion</h2><img src="../motion/weather.gif">'+''.join(rows))
for key in ['catch','weather']:
 folder=O/'motion'/key;entries=json.loads((folder/'frames.json').read_text());frames=[]
 for row in entries:
  im=Image.open(folder/row['file']);im.thumbnail((960,540));frames.append(im.copy())
 durations=[max(40,min(1000,entries[i+1]['timestamp_ms']-x['timestamp_ms'])) if i+1<len(entries) else 200 for i,x in enumerate(entries)]
 frames[0].save(O/'motion'/(key+'.gif'),save_all=True,append_images=frames[1:],duration=durations,loop=0,optimize=False)
print(C/'index.html')
