from pathlib import Path
from PIL import Image,ImageDraw,ImageFont
import html
O=Path("/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/qa_shots/guest-leaderboard-20261024/hazard-footprint12")
H=O.parent/"hazard-grounding12"
D=O/"comparison";D.mkdir(exist_ok=True)
font=ImageFont.truetype("/System/Library/Fonts/Supplemental/Arial Bold.ttf",24)
def pair(name,items,crop=None,width=800):
    rendered=[]
    for label,path in items:
        im=Image.open(path).convert("RGB")
        if crop: im=im.crop(crop)
        im.resize((width,round(im.height*width/im.width)))
        im=im.resize((width,round(im.height*width/im.width)))
        panel=Image.new("RGB",(width,im.height+52),"#edf6fa");panel.paste(im,(0,52));ImageDraw.Draw(panel).text((16,14),label,fill="#18384e",font=font);rendered.append(panel)
    out=Image.new("RGB",(width*len(rendered),max(x.height for x in rendered)),"#edf6fa")
    for i,im in enumerate(rendered):out.paste(im,(i*width,0))
    out.save(D/(name+".jpg"),quality=94)
pair("ice-contact",[("Previous · detached oval",H/"originals/desktop/runner_ice_grounding.jpg"),("Corrected · contact band",O/"originals/desktop/runner_ice_grounding.jpg")],(690,410,910,530),600)
pair("seals-both-directions",[("Moving left ←",O/"originals/desktop/runner_seal_left.jpg"),("Moving right →",O/"originals/desktop/runner_seal_right.jpg")],(540,355,1060,555),650)
pair("seal-size",[("Previous · less than one lane",H/"originals/desktop/runner_seal_left.jpg"),("Corrected · approximately two lanes",O/"originals/desktop/runner_seal_left.jpg")],(500,320,1100,560),650)
rows=[]
for orientation in ["desktop","mobile"]:
    for route in ["runner_ice","runner_ice_grounding","runner_seal_left","runner_seal_right"]:
        path=O/"originals"/orientation/(route+".jpg")
        rows.append(f'<h2>{orientation} · {route}</h2><a href="{path}"><img src="{path}"></a>')
(D/"index.html").write_text('<!doctype html><meta charset="utf-8"><title>Ground contact and seal directions</title><style>body{font:18px system-ui;background:#eaf4fa;color:#17384d;margin:28px}img{max-width:100%;height:auto}h2{margin-top:30px}</style><h1>Ground contact and seal directions</h1><p>Actual browser QA. Seal placement uses opposite initial phases at the same distance, with production movement/art/colliders. Touch-emulated phone; not physical-device evidence. Original captures retained. No deployment.</p><h2>Iceberg · previous / corrected</h2><img src="ice-contact.jpg"><h2>Seal scale · previous / corrected</h2><img src="seal-size.jpg"><h2>Seals · both travel directions</h2><img src="seals-both-directions.jpg">'+''.join(rows))
