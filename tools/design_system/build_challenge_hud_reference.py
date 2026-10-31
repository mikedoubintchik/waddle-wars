"""Independent full-view HUD design targets; not game captures or world-art parity.
Run inside the coordinator's storage batch. Uses original painted assets, never
an edited runtime/reference screenshot. All input assets are hash-pinned.
"""
from __future__ import annotations
import argparse
import hashlib
import json
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont, ImageOps
from kit import Kit, DesignError


def digest(p):
    return hashlib.sha256(Path(p).read_bytes()).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source-root', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--spec', type=Path, default=Path(__file__).resolve().parents[2]/'docs/design-system/challenge-hud.json')
    parser.add_argument('--danger-state', choices=['SAFE','CLOSING','CRITICAL'], default='SAFE')
    args = parser.parse_args()
    spec = json.loads(args.spec.read_text())
    inputs = {}
    for name, asset in spec['inputs'].items():
        p = args.source_root/asset['path']
        if digest(p) != asset['sha256']:
            raise DesignError(f'Pinned source drift: {name}: {p}')
        inputs[name] = p
    atlas = Image.open(inputs['surfaces']).convert('RGBA')
    icons = Image.open(inputs['icons']).convert('RGBA')
    args.output.mkdir(parents=True, exist_ok=True)
    outputs = {}
    for mode, layout in spec['views'].items():
        w,h = layout['size']
        c = Image.new('RGBA', (w,h), '#a7d6ec')
        scale = layout['scale']
        def box(b): return tuple(round(v) for v in b)
        def panel(b, region='card', capsule=False):
            x,y,r,t = Kit._box(c,b); ww,hh=r-x,t-y
            a,b0,aw,ah = spec['regions'][region]
            src = atlas.crop((a,b0,a+aw,b0+ah))
            radius = min(hh/2,ww/2) if capsule else min(42*scale,min(ww,hh)*.08)
            sx = [0,ah/2,aw-ah/2,aw] if capsule else [0,aw*.18,aw*.82,aw]
            sy = [0,ah] if capsule else [0,ah*.2,ah*.8,ah]
            dx = [0,radius,ww-radius,ww]
            dy = [0,hh] if capsule else [0,radius,hh-radius,hh]
            for iy in range(len(sy)-1):
                for ix in range(3):
                    dst=box((dx[ix],dy[iy],dx[ix+1],dy[iy+1]))
                    if dst[2]<=dst[0] or dst[3]<=dst[1]: continue
                    art=src.crop(box((sx[ix],sy[iy],sx[ix+1],sy[iy+1]))).resize((dst[2]-dst[0],dst[3]-dst[1]),Image.Resampling.LANCZOS)
                    c.alpha_composite(art,(x+dst[0],y+dst[1]))
        def text(label,b,size,align='left',color='#112b4d'):
            x,y,r,t=Kit._box(c,b)
            f=ImageFont.truetype(str(inputs['display_font']),round(size))
            d=ImageDraw.Draw(c); ink=d.textbbox((0,0),label,font=f)
            tw,th=ink[2]-ink[0],ink[3]-ink[1]
            if tw>r-x or th>t-y: raise DesignError(f'{mode}: text overflow {label}: {tw}x{th}, {b}')
            xx=x if align=='left' else r-tw if align=='right' else (x+r-tw)/2
            d.text((xx-ink[0],(y+t-th)/2-ink[1]),label,font=f,fill=color)
        def icon(name,b):
            a,y,ww,hh=spec['icon_regions'][name]
            art=ImageOps.contain(icons.crop((a,y,a+ww,y+hh)),(round(b[2]-b[0]),round(b[3]-b[1])),Image.Resampling.LANCZOS)
            c.alpha_composite(art,(round((b[0]+b[2]-art.width)/2),round((b[1]+b[3]-art.height)/2)))
        x,y,r,t=layout['challenges']; panel((x,y,r,t))
        metrics=layout['challenge_metrics']; pad=metrics['pad']; fs=metrics['title']; cs=metrics['count']; line=metrics['line']
        text('CHALLENGES',(x+pad,y+pad,r-pad,y+pad+metrics['heading_line']),metrics['heading'])
        yy=y+pad+metrics['heading_line']+metrics['heading_gap']
        for title,count,fraction in spec['rows']:
            title_font=ImageFont.truetype(str(inputs['display_font']),round(fs))
            count_font=ImageFont.truetype(str(inputs['display_font']),round(cs))
            def ink_width(label,font):
                ink=font.getbbox(label);return ink[2]-ink[0]
            count_width=ink_width(count,count_font)+1
            inline=ink_width(title,title_font)+count_width+metrics['gap'] <= r-x-2*pad
            available=r-x-2*pad-(count_width+metrics['gap'] if inline else 0)
            lines=[];current=''
            for word in title.split():
                trial=(current+' '+word).strip()
                if current and ink_width(trial,title_font)>available:
                    lines.append(current);current=word
                else: current=trial
            lines.append(current)
            for j,label in enumerate(lines):
                text(label,(x+pad,yy+j*line,x+pad+available,yy+(j+1)*line),fs)
            count_y=yy if inline else yy+len(lines)*line
            text(count,(r-pad-count_width,count_y,r-pad,count_y+line),cs,'right')
            by=max(yy+len(lines)*line,count_y+line)+metrics['bar_gap'];bh=metrics['bar_height']
            if by+bh > t-metrics['bottom']:
                raise DesignError(f'{mode}: challenge rows exceed safe panel bottom')
            d=ImageDraw.Draw(c)
            d.rounded_rectangle(box((x+pad,by,r-pad,by+bh)),radius=bh/2,fill='#c1c8cc')
            if fraction>0: d.rounded_rectangle(box((x+pad,by,x+pad+(r-x-2*pad)*fraction,by+bh)),radius=bh/2,fill='#49b844')
            yy=by+bh+metrics['row_gap']
        x,y,r,t=layout['score']; panel((x,y,r,t),'gauge',True); mid=(x+r)/2
        ImageDraw.Draw(c).line((mid,y+14*scale,mid,t-14*scale),fill='#c8d8db',width=1)
        for label,value,l,rr in [('DISTANCE','60 m',x,mid),('SCORE','361',mid,r)]:
            text(value,(l+12*scale,y+18*scale,rr-12*scale,y+75*scale),58*scale,'center')
            text(label,(l+12*scale,y+79*scale,rr-12*scale,t-15*scale),22*scale,'center')
        x,y,r,t=layout['fish']; panel((x,y,r,t),'chip',True); icon('fish',(x+10*scale,y+8*scale,x+54*scale,t-8*scale)); text('13',(x+58*scale,y,r-12*scale,t),32*scale,'center')
        x,y,r,t=layout['multiplier']; panel((x,y,r,t),'chip',True); text('x1',(x,y,r,t),32*scale,'center')
        x,y,r,t=layout['pause']; panel((x,y,r,t),'powerup',True); icon('pause',(x+16*scale,y+14*scale,r-16*scale,t-14*scale))
        x,y,r,t=layout['avalanche']; panel((x,y,r,t),'gauge',True)
        text('AVALANCHE DANGER',(x+35*scale,y+18*scale,r-35*scale,y+47*scale),26*scale)
        text(args.danger_state,(x+35*scale,y+18*scale,r-35*scale,y+47*scale),26*scale,'right')
        fraction, fill = {'SAFE': (.08, '#42c8d0'), 'CLOSING': (.52, '#ffc14d'), 'CRITICAL': (.78, '#ff6654')}[args.danger_state]
        d=ImageDraw.Draw(c); track=(x+35*scale,y+57*scale,r-35*scale,t-22*scale)
        d.rounded_rectangle(box(track),radius=6*scale,fill='#c1c8cc')
        d.rounded_rectangle(box((track[0],track[1],track[0]+(track[2]-track[0])*fraction,track[3])),radius=6*scale,fill=fill)
        out=args.output/f'{mode}-runner_hud.png';c.convert('RGB').save(out)
        outputs[mode]={'path':str(out),'sha256':digest(out),'size':[w,h]}
        for part in ('challenges', 'avalanche'):
            component=args.output/f'{mode}-{part}.png'
            c.crop(tuple(layout[part])).convert('RGB').save(component)
            outputs[mode][part]={'path':str(component),'sha256':digest(component)}
    (args.output/'reference-receipt.json').write_text(json.dumps({'kind':spec['kind'],'spec_sha256':digest(args.spec),'inputs':spec['inputs'],'outputs':outputs,'limitations':spec['limitations']},indent=2)+'\n')

if __name__ == '__main__': main()
