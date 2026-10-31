from pathlib import Path
from PIL import Image
import json
O=Path('/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/pickup-starburst12')
for key in ['magnet','shield','double']:
 rows=json.loads((O/'motion'/key/'frames.json').read_text())
 frames=[Image.open(O/'motion'/key/r['file']).crop((650,310,950,570)).resize((600,520)) for r in rows]
 durations=[max(40,min(1000,rows[i+1]['timestamp_ms']-r['timestamp_ms'])) if i+1<len(rows) else 200 for i,r in enumerate(rows)]
 frames[0].save(O/'motion'/(key+'.gif'),save_all=True,append_images=frames[1:],duration=durations,loop=0,optimize=False)
 print(key,len(frames),sum(durations))

from PIL import ImageDraw, ImageFont
keys=['magnet','shield','double']
labels=['Fish magnet','Shield','Double score']
sets=[json.loads((O/'motion'/k/'frames.json').read_text()) for k in keys]
combined=[]
for i in range(min(len(rows) for rows in sets)):
 frame=Image.new('RGB',(1200,390),'#e5f3f9');draw=ImageDraw.Draw(frame)
 for col,key in enumerate(keys):
  source=Image.open(O/'motion'/key/sets[col][i]['file']).crop((650,310,950,570)).resize((400,347))
  frame.paste(source,(col*400,43));draw.text((col*400+15,10),labels[col],font=ImageFont.truetype('/System/Library/Fonts/Helvetica.ttc',22),fill='#153854')
 combined.append(frame)
combined[0].save(O/'motion/powerups.gif',save_all=True,append_images=combined[1:],duration=160,loop=0,optimize=False)
