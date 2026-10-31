from pathlib import Path
from PIL import Image, ImageOps, ImageDraw, ImageFont
import html, json
A=Path('/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars')
O=A/'qa_shots/guest-leaderboard-20261024/pickup-motion12'
R=Path('/Users/ninja/Fun/waddle-wars/docs/design-references/world-pickups-20261028')
C=O/'comparison'; C.mkdir(exist_ok=True)
font=ImageFont.truetype('/System/Library/Fonts/Helvetica.ttc',22)
world=Image.open(R/'world-reference-v1.png');powers=Image.open(R/'powerups-reference-v1.png')
rows=[]
for key,title,index,ref in [('ramp','One-lane launch ramp',1,world),('magnet','Fish magnet',0,powers),('shield','Shield',1,powers),('double','Double score',2,powers)]:
 route='runner_world_'+key
 region=ref.crop((int(index*ref.width/3),0,int((index+1)*ref.width/3),ref.height))
 region.save(C/(key+'-reference.png'))
 actual=Image.open(O/'originals/desktop'/f'{route}.jpg')
 # Derived evidence crops only. Raw originals remain byte-identical and linked.
 box={'ramp':(690,350,910,545),'barrier':(450,350,1150,520),'magnet':(690,350,910,545),'shield':(690,350,910,545),'double':(690,350,910,545),'sea':(200,305,425,410)}[key]
 crop=actual.crop(box);crop.save(C/(key+'-detail.jpg'),quality=94)
 sheet=Image.new('RGB',(1200,700),'#e5f3f9');draw=ImageDraw.Draw(sheet)
 draw.text((20,14),title+' — approved reference / actual game detail',font=font,fill='#153854')
 # Reference board's upper hero panel, preserving aspect; exclude captions.
 hero=region.crop((0,100,region.width,490)) if ref is world else region.crop((0,100,region.width,480))
 for im,bounds in [(hero,(20,60,560,600)),(crop,(610,60,570,600))]:
  fit=ImageOps.contain(im,(bounds[2],bounds[3]));sheet.paste(fit,(bounds[0]+(bounds[2]-fit.width)//2,bounds[1]+(bounds[3]-fit.height)//2))
 sheet.save(C/(key+'-side-by-side.jpg'),quality=94)
 rows.append(f'<section id="{key}"><h2>{title}</h2><img class="compare" src="{key}-side-by-side.jpg"><div class="views"><figure><figcaption>Actual desktop — QA placement fixture</figcaption><img src="../originals/desktop/{route}.jpg"></figure><figure><figcaption>Actual phone — browser touch emulation</figcaption><img class="phone" src="../originals/mobile/{route}.jpg"></figure></div><details><summary>Full approved reference</summary><img class="ref" src="{key}-reference.png"></details></section>')
(C/'index.html').write_text('''<!doctype html><meta charset="utf-8"><title>Waddle Wars · World artwork comparison</title><style>body{margin:0;background:#e5f3f9;color:#153854;font:18px system-ui}main{max-width:1400px;margin:auto;padding:24px}h1{font-size:30px}nav{position:sticky;top:0;background:#fff8ec;padding:12px;z-index:1}a{color:#096ca0;margin-right:18px}section{margin:32px 0;padding:20px;background:#fffaf0;border-radius:18px}img{max-width:100%;height:auto}.compare{width:100%}.views{display:grid;grid-template-columns:2fr 1fr;gap:12px}figure{margin:0}.phone{max-height:720px}.ref{max-width:560px}figcaption{padding:12px 0}@media(max-width:700px){.views{display:block}}</style><main><h1>Approved references ↔ actual game</h1><p>Reference artwork and real browser renders. Controlled placement uses production meshes/materials, player and camera. Phone is touch emulation. Ramp fits one lane; barrier clearance follows standing/sliding geometry, correcting the concept's oversized opening. Power-ups use real production bob, colored aura and orbiting sparkles. Motion clips below keep the course fixed to show the effects clearly. Ramp artwork fills more of one lane; launch collider unchanged. No deployment.</p><nav>'''+''.join(f'<a href="#{k}">{k}</a>' for k in ['ramp','magnet','shield','double'])+'</nav>'+''.join(rows)+'<h2>Actual animation samples</h2><p>Live production pickup presentation; fixed QA course. Sampled Chrome frames, not an illustration animation.</p>'+''.join('<figure><figcaption>'+k+'</figcaption><img src="../motion/'+k+'.gif"></figure>' for k in ['magnet','shield','double'])+'</main>')
print(C/'index.html')

for orientation in ['desktop','mobile']:
 files=sorted((O/'originals'/orientation).glob('*.jpg'))
 cols=4 if orientation=='desktop' else 6
 width,height=(400,255) if orientation=='desktop' else (220,500)
 sheet=Image.new('RGB',(cols*width,((len(files)+cols-1)//cols)*height),'#dcebf1')
 draw=ImageDraw.Draw(sheet)
 for i,f in enumerate(files):
  im=Image.open(f);fit=ImageOps.contain(im,(width-8,height-30));x=(i%cols)*width;y=(i//cols)*height
  sheet.paste(fit,(x+(width-fit.width)//2,y+28));draw.text((x+5,y+4),f.stem,font=ImageFont.truetype('/System/Library/Fonts/Helvetica.ttc',13),fill='#16344b')
 sheet.save(C/(orientation+'-overview.jpg'),quality=92)

# Honest before/after: identical crop and scale, same eight-metre QA placement.
old=A/'qa_shots/guest-leaderboard-20261024/obstacle-art12/originals/desktop/runner_world_ramp.jpg'
sheet=Image.new('RGB',(1000,460),'#e5f3f9');draw=ImageDraw.Draw(sheet)
for i,(path,label) in enumerate([(old,'Before'),(O/'originals/desktop/runner_world_ramp.jpg','Now — unchanged launch trigger')]):
 im=Image.open(path).crop((665,335,935,535));im=ImageOps.contain(im,(480,380));sheet.paste(im,(i*500+(500-im.width)//2,65));draw.text((i*500+15,15),label,font=font,fill='#153854')
sheet.save(C/'ramp-before-after.jpg',quality=94)
