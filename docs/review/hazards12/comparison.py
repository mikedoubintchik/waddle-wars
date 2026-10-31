from pathlib import Path
from PIL import Image,ImageDraw,ImageFont
import json,html
A=Path('/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars')
O=A/'qa_shots/guest-leaderboard-20261024/hazards12'
C=O/'comparison';C.mkdir(exist_ok=True)
f=ImageFont.truetype('/System/Library/Fonts/Supplemental/Arial Bold.ttf',24)
def pair(name,left,right,lc,rc):
 imgs=[Image.open(left).convert('RGB'),Image.open(right).convert('RGB')]
 width=850
 resized=[im.resize((width,round(im.height*width/im.width))) for im in imgs]
 out=Image.new('RGB',(1724,max(im.height for im in resized)+65),'#e5f1f5');d=ImageDraw.Draw(out)
 for i,(im,label) in enumerate(zip(resized,[lc,rc])):
  d.text((i*874+12,16),label,font=f,fill='#163850');out.paste(im,(i*874,60))
 out.save(C/name,quality=94)
 return name
ref=A/'art_src/runner/hazards/hazards_reference_v2.png'
actual=O/'originals/desktop/hazard_reference.jpg'
# Presentation crop only: originals and full-view comparison retained separately.
r=Image.open(ref);r.crop((0,100,r.width,710)).save(C/'reference-strip.png')
r=Image.open(actual);r.crop((60,280,1510,570)).save(C/'actual-strip.png')
pair('hazards.jpg',C/'reference-strip.png',C/'actual-strip.png','Generated design reference','Actual reference-derived art · QA stage')
pair('hazards-full.jpg',ref,actual,'Generated design reference · original','Actual stage · full uncropped viewport')
rows=[]
for name,rb,ab in [('Large ice',(25,125,885,685),(75,285,510,565)),('Small ice',(900,345,1380,680),(700,425,900,565)),('Seal',(1390,410,1980,685),(1135,390,1500,560))]:
 safe=name.lower().replace(' ','-')
 Image.open(ref).crop(rb).save(C/(safe+'-reference.png'))
 Image.open(actual).crop(ab).save(C/(safe+'-actual.png'))
 pair(safe+'.jpg',C/(safe+'-reference.png'),C/(safe+'-actual.png'),name+' · reference',name+' · actual rendered artwork')
 rows.append(Image.open(C/(safe+'.jpg')).convert('RGB'))
grid=Image.new('RGB',(1724,sum(i.height for i in rows)),'#e5f1f5');offset=0
for row in rows:grid.paste(row,(0,offset));offset+=row.height
grid.save(C/'hazards.jpg',quality=94)

for orient in ['desktop','mobile']:
 for route in ['runner_hud','runner_ice','runner_seal','avalanche_pressure_one','avalanche_pressure_two','avalanche_pressure_expired']:
  if not (O/f'originals/{orient}/{route}.jpg').exists():continue
  if route in ['runner_hud','avalanche_pressure_one','avalanche_pressure_two']:
   state={'runner_hud':'SAFE','avalanche_pressure_one':'CLOSING','avalanche_pressure_two':'CRITICAL'}[route]
   im=Image.open(O/f'originals/{orient}/{route}.jpg')
   crop=(500,745,1105,865) if orient=='desktop' else (70,830,360,900)
   im.crop(crop).save(C/f'{orient}-{state}-actual.png')
   pair(f'{orient}-{state}.jpg',O/f'references/{state}/{orient}-avalanche.png',C/f'{orient}-{state}-actual.png','Native-asset component reference',f'Actual {orient} · {state}')
sections=['<h1>Ice, seals and avalanche danger</h1><p>Generated art reference beside actual production artwork. Neutral stage is QA-only. Full gameplay screenshots below use real game rendering; phone is browser touch emulation. Camera-facing 2.5D artwork preserves the painted reference; gameplay collision and timing stay unchanged. This is a fixed-camera treatment, not a fully rotatable sculpt.</p>']
for n in ['hazards.jpg','hazards-full.jpg','desktop-SAFE.jpg','desktop-CLOSING.jpg','desktop-CRITICAL.jpg','mobile-SAFE.jpg','mobile-CLOSING.jpg','mobile-CRITICAL.jpg']:
 if (C/n).exists():sections.append(f'<img src="{n}" alt="{n}">')
sections.append('<h2>Actual gameplay · uncropped desktop and phone</h2>')
for route in ['runner_ice','runner_hud','avalanche_pressure_one','avalanche_pressure_two','avalanche_pressure_expired']:
 sections.append(f'<h3>{route}</h3><div class="pair"><img src="../originals/desktop/{route}.jpg"><img class="phone" src="../originals/mobile/{route}.jpg"></div>')
(C/'index.html').write_text('<!doctype html><meta charset="utf-8"><title>Hazards and danger · reference comparison</title><style>body{margin:24px;background:#e5f1f5;color:#163850;font:18px system-ui}img{max-width:100%;display:block;margin:18px 0}.pair{display:flex;align-items:start;gap:20px}.pair img{width:70%}.pair .phone{width:25%}p{max-width:1100px}</style>'+''.join(sections))
