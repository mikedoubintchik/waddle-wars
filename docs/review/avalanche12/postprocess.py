from pathlib import Path
import json
from PIL import Image,ImageOps,ImageDraw
r=Path('/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/avalanche12');c=r/'comparison';c.mkdir(exist_ok=True)
base=r.parent/'replay12/final-gallery/gallery'
for orient in ['desktop','mobile']:
 files=sorted((r/'originals'/orient).glob('*.jpg'));w=400 if orient=='desktop' else 215;h=225 if orient=='desktop' else 466
 sheet=Image.new('RGB',(w*4,(h+25)*4),'#eaf3f5');draw=ImageDraw.Draw(sheet)
 for i,p in enumerate(files):
  im=Image.open(p);im.thumbnail((w,h));x=(i%4)*w;y=(i//4)*(h+25);sheet.paste(im,(x,y+25));draw.text((x+5,y+5),p.stem,fill='#12324c')
 sheet.save(c/(orient+'-overview.jpg'),quality=90)
 ref=Image.open(base/'references'/f'{orient}-runner_hud.png');actual=Image.open(r/'originals'/orient/'runner_hud.jpg');height=932 if orient=='mobile' else 600
 imgs=[]
 for im in [ref,actual]:imgs.append(im.resize((round(im.width*height/im.height),height)))
 pair=Image.new('RGB',(sum(im.width for im in imgs),height+40),'#eaf3f5');d=ImageDraw.Draw(pair);x=0
 for im,label in zip(imgs,['Existing design reference (older hearts/gap)','Current v1.2: three challenges / one danger display']):pair.paste(im,(x,40));d.text((x+8,10),label,fill='#12324c');x+=im.width
 pair.save(c/(orient+'-hud-comparison.jpg'),quality=94)
 frames=json.loads((r/'motion'/orient/'frames.json').read_text());chosen=[min(frames,key=lambda f:abs(f['state']['runner']['catch_elapsed']-t)) for t in [.6,1.2,1.8,2.25]]
 sw=640 if orient=='desktop' else 215;sh=360 if orient=='desktop' else 466
 strip=Image.new('RGB',(sw*4,sh+30),'#eaf3f5');d=ImageDraw.Draw(strip)
 for i,f in enumerate(chosen):
  im=Image.open(r/'motion'/orient/f['file']).resize((sw,sh));strip.paste(im,(i*sw,30));d.text((i*sw+5,8),f"Catch {f['state']['runner']['catch_elapsed']:.2f}s",fill='#12324c')
 strip.save(c/(orient+'-catch-sequence.jpg'),quality=94)
 ims=[Image.open(r/'motion'/orient/f['file']).convert('RGB') for f in frames]
 for im in ims:im.thumbnail((800,932))
 ims[0].save(r/'motion'/f'{orient}-catch.gif',save_all=True,append_images=ims[1:],duration=100,loop=0)
(c/'index.html').write_text('<!doctype html><meta charset="utf-8"><title>v1.2 Avalanche + challenges</title><style>body{background:#eaf3f5;color:#12324c;font:18px system-ui;margin:24px}img{max-width:100%;display:block;margin:16px 0}a{color:#126285}</style><h1>v1.2 Avalanche + challenges</h1><p>Actual isolated Chrome QA, desktop and touch-emulated phone. Existing design references retain older hearts/gap; current danger design intentionally replaces those. No deployment.</p>'+''.join(f'<h2>{o}</h2><img src="{o}-hud-comparison.jpg"><img src="{o}-catch-sequence.jpg"><a href="../motion/{o}-catch.gif">Catch motion preview</a>' for o in ['desktop','mobile']))
