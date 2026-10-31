from pathlib import Path
from PIL import Image, ImageDraw, ImageFont
O=Path('/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/seal-jump12')
D=O/'comparison';D.mkdir(exist_ok=True)
font=ImageFont.truetype('/System/Library/Fonts/Supplemental/Arial Bold.ttf',22)
def pair(name,items,crop=None,width=650):
 panels=[]
 for label,path in items:
  im=Image.open(path).convert('RGB')
  if crop:im=im.crop(crop)
  im=im.resize((width,round(im.height*width/im.width)))
  panel=Image.new('RGB',(width,im.height+50),'#edf6fa');panel.paste(im,(0,50));ImageDraw.Draw(panel).text((14,13),label,fill='#18384e',font=font);panels.append(panel)
 out=Image.new('RGB',(width*len(panels),max(im.height for im in panels)),'#edf6fa')
 for i,im in enumerate(panels):out.paste(im,(i*width,0))
 out.save(D/(name+'.jpg'),quality=94)
pair('size-before-after',[('Rejected · 6 m wide',O.parent/'hazard-footprint12/originals/desktop/runner_seal_left.jpg'),('Corrected · 3 m wide',O/'originals/desktop/runner_seal_left.jpg')],(500,320,1100,560))
pair('directions',[('Moving left',O/'originals/desktop/runner_seal_left.jpg'),('Moving right',O/'originals/desktop/runner_seal_right.jpg')],(500,320,1100,560))
pair('jump-desktop-phone',[('Desktop · actual jump',O/'originals/desktop/runner_seal_jump.jpg'),('Phone · actual jump',O/'originals/mobile/runner_seal_jump.jpg')],width=650)
rows=''
for orientation in ['desktop','mobile']:
 for route in ['runner_seal_left','runner_seal_right','runner_seal_jump']:
  rows+=f'<h2>{orientation} · {route}</h2><img src="../originals/{orientation}/{route}.jpg">'
reference='/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/art_src/runner/hazards/hazards_reference_v2.png'
(D/'index.html').write_text('<!doctype html><meta charset="utf-8"><title>Seal scale and jump</title><style>body{font:18px system-ui;background:#eaf4fa;color:#17384d;margin:28px}img{max-width:100%;height:auto}.pair{display:grid;grid-template-columns:1fr 1fr;gap:16px}</style><h1>Seal scale and jump clearance</h1><p>Same reference-derived artwork; undistorted3m card and1.25m collider. Browser QA with synthetic encounter placement, real jump input/movement. Phone is touch emulation. Not deployed.</p><h2>Same camera crop · before / after</h2><img src="size-before-after.jpg"><h2>Both directions</h2><img src="directions.jpg"><h2>Saved reference / current in game</h2><div class="pair"><img src="'+reference+'"><img src="../originals/desktop/runner_seal_left.jpg"></div><h2>Actual jump</h2><img src="jump-desktop-phone.jpg">'+rows)
