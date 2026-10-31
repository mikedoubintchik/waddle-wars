from PIL import Image,ImageOps,ImageDraw
from pathlib import Path
import json
A=Path('/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars');B=A/'build/guest-leaderboard-release-r2/graphics12';G=B/'gallery-work';O=A/'qa_shots/guest-leaderboard-20261024/graphics-release12';base=Path(json.loads((G/'iteration.json').read_text())['base_manifest']);rows=json.loads(base.read_text())['entries'];routes=json.loads((G/'capture-request.json').read_text())['affected_routes'];(G/'review-sheets').mkdir(exist_ok=True)
for orient in ['desktop','mobile']:
 for start in range(0,len(routes),4):
  w,h=(1400,1700) if orient=='desktop' else (1200,2000); canvas=Image.new('RGB',(w,h),'#eef6fa');draw=ImageDraw.Draw(canvas)
  for i,r in enumerate(routes[start:start+4]):
   row=next(x for x in rows if x['id']==r and x['orientation']==orient);y=i*(h//4);draw.text((8,y+3),r+' | reference / current',fill='black')
   for j,path in enumerate([base.parent/row['reference'],O/'originals'/orient/(r+'.jpg')]):
    img=ImageOps.contain(Image.open(path).convert('RGB'),(w//2-16,h//4-28));canvas.paste(img,(j*w//2+(w//2-img.width)//2,y+25))
  canvas.save(G/'review-sheets'/f'{orient}-{start//4}.jpg',quality=94)
