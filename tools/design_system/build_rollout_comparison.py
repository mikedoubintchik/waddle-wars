"""Pair frozen design targets with final Waddle Wars browser QA originals.

Planning writes requirements only. Build refuses missing captures or unverified
component crops; it never substitutes older gallery images for final originals.
"""
from __future__ import annotations

import argparse
import hashlib
import html
import json
import os
from pathlib import Path

from PIL import Image, ImageDraw

from kit import Kit


def sha(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def specs(receipt: dict) -> dict[str, dict]:
    result = {}
    for name, meta in receipt['outputs'].items():
        if not name.startswith('menu-'):
            route, size = name.rsplit('-', 1)
            width = size.removesuffix('.png')
            if width not in ('360', '430'):
                raise ValueError(f'Unexpected target: {name}')
            folder = 'supplemental/phone360' if width == '360' else 'originals/mobile'
            result[name] = {'capture': f'{folder}/{route}.jpg', 'route': route,
                            'orientation': 'phone360' if width == '360' else 'mobile',
                            'viewport': [360, 780] if width == '360' else [430, 932],
                            'component': False}
            continue
        route = meta['route']
        orientation = meta['orientation']
        if name == 'menu-wardrobe-status-empty-430.png':
            capture = 'originals/mobile/customize.jpg'
        elif name == 'menu-wardrobe-status-select-430.png':
            capture = 'originals/mobile/equipment_hat_beanie.jpg'
        elif name == 'menu-wardrobe-status-progress-430.png':
            capture = 'supplemental/mobile/wardrobe_goal_pinned.jpg'
        elif name == 'menu-wardrobe-status-named-430.png':
            capture = 'supplemental/mobile/wardrobe_goal_elsewhere.jpg'
        else:
            folder = 'originals/desktop' if orientation == 'desktop' else 'originals/mobile'
            capture = f'{folder}/{route}.jpg'
        result[name] = {'capture': capture, 'route': route,
                        'orientation': orientation,
                        'viewport': [1280, 720] if orientation == 'desktop' else [430, 932],
                        'component': True,
                        'baseline_crop_hint_pixels': meta['baseline_crop_hint_pixels'],
                        'full_reference': meta['full_reference'],
                        'dynamic_state': ('pinned' if 'status-progress' in name else
                                          'elsewhere' if 'status-named' in name else None)}
    if len(result) != 29:
        raise ValueError(f'Frozen reference set has {len(result)} targets; expected 29')
    return result


def read_crops(path: Path) -> dict[str, list[int]]:
    if not path.exists():
        return {}
    data = json.loads(path.read_text())
    if not isinstance(data, dict):
        raise ValueError('Final crop file must be a target-to-[x0,y0,x1,y1] mapping')
    return data


def verify_sources(refs: Path, receipt: dict) -> None:
    for name, meta in receipt['outputs'].items():
        path = refs / name
        if not path.is_file() or sha(path) != meta['sha256']:
            raise ValueError(f'Frozen reference missing or changed: {path}')
    frozen_manifest = refs / 'source-system-v1.json'
    if sha(frozen_manifest) != receipt['source_manifest_sha256']:
        raise ValueError('Frozen design manifest changed')


def verify_actual(path: Path, expected: list[int], dynamic: str | None,
                  expected_source: str) -> dict:
    with Image.open(path) as image:
        size = list(image.size)
    if size != expected:
        raise ValueError(f'Capture wrong size: {path} {size} != {expected}')
    item = {'path': str(path), 'sha256': sha(path), 'size': size}
    sidecar = path.with_suffix('.json')
    if not sidecar.exists():
        raise ValueError(f'Capture needs source-identity sidecar: {sidecar}')
    data = json.loads(sidecar.read_text())
    source = data.get('build', {}).get('source_fingerprint')
    if source != expected_source:
        raise ValueError(f'Capture source mismatch: {sidecar}: {source} != {expected_source}')
    item['sidecar'] = {'path': str(sidecar), 'sha256': sha(sidecar),
                       'source_fingerprint': source, 'route': data.get('route'),
                       'capture_utc': data.get('capture_utc')}
    if dynamic:
        if not data.get('route') or not data.get('state_predicate'):
            raise ValueError(f'Dynamic capture lacks route/state predicate: {sidecar}')
        item['sidecar']['state_predicate'] = data['state_predicate']
    return item


def crop_tuple(crop: list[int], size: list[int]) -> tuple[int, int, int, int]:
    if not isinstance(crop, list) or len(crop) != 4 or not all(isinstance(v, int) for v in crop):
        raise ValueError(f'Invalid final crop: {crop}')
    x0, y0, x1, y1 = crop
    if not (0 <= x0 < x1 <= size[0] and 0 <= y0 < y1 <= size[1]):
        raise ValueError(f'Crop outside original: {crop}, viewport {size}')
    return x0, y0, x1, y1


def rel(from_dir: Path, target: Path) -> str:
    return os.path.relpath(target, from_dir).replace(os.sep, '/')


def fig(url: str, caption: str, width: int, height: int, crop: tuple[int,int,int,int] | None = None) -> str:
    if crop:
        x0,y0,x1,y1=crop
        shown=f'<div class="crop" style="width:{x1-x0}px;height:{y1-y0}px">' \
              f'<img src="{html.escape(url)}" width="{width}" height="{height}" ' \
              f'style="left:-{x0}px;top:-{y0}px"></div>'
    else:
        shown=f'<img src="{html.escape(url)}" width="{width}" height="{height}">'
    return f'<figure><figcaption>{html.escape(caption)}</figcaption>{shown}</figure>'


def make_html(out: Path, refs: Path, capture_root: Path, receipt: dict,
              mapping: dict[str, dict], captures: dict[str, dict], crops: dict[str, tuple]) -> None:
    cards=[]
    for name, spec in mapping.items():
        ref=refs/name
        actual=capture_root/spec['capture']
        rw,rh=receipt['outputs'][name]['size']
        aw,ah=spec['viewport']
        ref_url=rel(out,ref)
        actual_url=rel(out,actual)
        if spec['component']:
            x0,y0,x1,y1=crops[name]
            items=[fig(actual_url, f'In-game preview · full {aw}×{ah} view', aw, ah),
                   fig(actual_url, f'Actual crop · native {x1-x0}×{y1-y0} pixels', aw, ah,
                       crops[name]),
                   fig(ref_url, f'Saved reference · {rw}×{rh} pixels', rw, rh)]
            legacy=spec['full_reference']
            extras=f'<a href="{html.escape(rel(out,Path(legacy)))}">Earlier illustrated full-page reference</a>'
        else:
            items=[fig(actual_url, f'In-game preview · {aw}×{ah}', aw, ah),
                   fig(ref_url, f'Saved reference · {rw}×{rh}', rw, rh)]
            extras=''
        state=spec.get('dynamic_state')
        state_label=f' · {state} goal' if state else ''
        cards.append('<section id="'+html.escape(name.removesuffix('.png'))+'">'
                     '<h2>'+html.escape(spec['route'].replace('_',' ').title()+state_label)+'</h2>'
                     '<div class="pair">'+''.join(items)+'</div>'
                     '<p class="links"><a href="'+html.escape(actual_url)+'">Full in-game preview</a> · '
                     '<a href="'+html.escape(ref_url)+'">Saved reference</a>'+
                     (' · '+extras if extras else '')+'</p></section>')
    page='''<!doctype html><html lang="en"><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1"><title>Waddle Wars · UI rollout comparison</title>
<style>body{margin:0;background:#e7f3fb;color:#102d4f;font:16px system-ui,sans-serif}
header{padding:24px 30px;background:#102d4f;color:#fff}h1{margin:0 0 8px;font-size:28px}
header p{margin:0;max-width:80ch;line-height:1.45}nav{padding:12px 30px;background:#fff}
nav a{display:inline-block;margin:4px 10px 4px 0;color:#126d9d}section{padding:26px 30px;border-bottom:3px solid #c8e2f1}
h2{margin:0 0 12px}.pair{display:flex;align-items:flex-start;gap:20px;overflow:auto;padding-bottom:12px}
figure{margin:0;flex:none}figcaption{background:#fff3d5;padding:9px 12px;font-weight:700;max-width:1280px}
figure>img{display:block;max-width:none;height:auto}.crop{position:relative;overflow:hidden;background:#fff}
.crop img{position:absolute;max-width:none}.links{margin:6px 0}.links a{color:#126d9d}</style>
<header><h1>UI rollout · visual comparison</h1><p>Each pair shows the full in-game preview beside its saved reference. Component pairs also show an actual crop. Images retain their original pixel scale; layout and sample data may differ. Browser previews are not device or release proof.</p></header>
<nav>'''+''.join('<a href="#'+html.escape(n.removesuffix('.png'))+'">'+html.escape(n.removesuffix('.png').replace('_',' '))+'</a>' for n in mapping)+'''</nav>'''+''.join(cards)+'</html>'
    (out/'index.html').write_text(page)


def featured_board(out: Path, name: str, refs: Path, capture_root: Path,
                   receipt: dict, mapping: dict[str,dict], crops: dict[str,tuple], kit: Kit,
                   actual_label: str = 'IN-GAME PREVIEW') -> Path:
    spec=mapping[name]
    actual=Image.open(capture_root/spec['capture']).convert('RGB')
    reference=Image.open(refs/name).convert('RGB')
    gap=20; title_h=58
    if spec['component']:
        crop=actual.crop(crops[name]);right_w=max(reference.width,crop.width)
        total_h=max(actual.height,crop.height+gap+reference.height)+title_h+24
        board=Image.new('RGB',(actual.width+right_w+gap+40,total_h),(231,243,251))
        board.paste(actual,(20,title_h))
        board.paste(crop,(actual.width+gap+20,title_h))
        board.paste(reference,(actual.width+gap+20,title_h+crop.height+gap))
        right_label='actual crop / saved reference'
    else:
        board=Image.new('RGB',(actual.width+reference.width+gap+40,max(actual.height,reference.height)+title_h+24),(231,243,251))
        board.paste(actual,(20,title_h));board.paste(reference,(actual.width+gap+20,title_h))
        right_label='saved reference'
    d=ImageDraw.Draw(board)
    font=kit.font('display',22)
    d.text((20,18),actual_label,font=font,fill=(16,45,79))
    d.text((actual.width+gap+20,18),right_label.upper(),font=font,fill=(16,45,79))
    path=out/f'{name.removesuffix(".png")}-side-by-side.png'
    board.save(path,optimize=True)
    return path


def main() -> None:
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root',type=Path,default=Path(__file__).resolve().parents[2])
    parser.add_argument('--captures-root',type=Path)
    parser.add_argument('--references',type=Path)
    parser.add_argument('--output',type=Path)
    parser.add_argument('--crops',type=Path)
    parser.add_argument('--source-fingerprint',help='Exact frozen runtime fingerprint required for final assembly')
    parser.add_argument('--plan',action='store_true',help='Write requirements only; no comparison or acceptance')
    parser.add_argument('--preview-target',action='append',default=[],
                        help='Build a source-verified partial board; never writes final comparison receipt')
    args=parser.parse_args()
    root=args.root.resolve()
    cap=(args.captures_root or root/'qa_shots/design-system-rollout-20261023').resolve()
    refs=(args.references or root/'qa_shots/design-system-rollout-20261023/references').resolve()
    out=(args.output or root/'qa_shots/design-system-rollout-20261023/comparison').resolve()
    crop_file=(args.crops or out/'crops-final.json').resolve()
    receipt=json.loads((refs/'receipt.json').read_text())
    verify_sources(refs,receipt)
    mapping=specs(receipt)
    crops=read_crops(crop_file)
    missing_images=sorted({s['capture'] for s in mapping.values() if not (cap/s['capture']).is_file()})
    missing_crops=sorted(n for n,s in mapping.items() if s['component'] and n not in crops)
    requirements={'schema':1,'reference_receipt_sha256':sha(refs/'receipt.json'),
                  'capture_root':str(cap),'target_count':len(mapping),'captures':mapping,
                  'missing_images':missing_images,'missing_verified_crops':missing_crops,
                  'status':'plan-only; no final comparison or acceptance'}
    out.mkdir(parents=True,exist_ok=True)
    if args.plan:
        (out/'requirements.json').write_text(json.dumps(requirements,indent=2)+'\n')
        print(json.dumps({'targets':len(mapping),'missing_images':len(missing_images),
                          'missing_crops':len(missing_crops),'requirements':str(out/'requirements.json')}))
        return
    if args.preview_target:
        if not args.source_fingerprint or len(args.source_fingerprint) != 64:
            raise ValueError('Partial previews require exact --source-fingerprint (64 hex characters)')
        try: int(args.source_fingerprint, 16)
        except ValueError as exc: raise ValueError('Invalid source fingerprint') from exc
        selected = list(dict.fromkeys(args.preview_target))
        preview = out/'partial-preview'/f'source-{args.source_fingerprint[:12]}'
        preview.mkdir(parents=True,exist_ok=True)
        kit=Kit(root/'build/daily-ice-heading-20261022/export-final-r4/project',refs/'source-system-v1.json')
        records={}
        for name in selected:
            if name not in mapping:
                raise ValueError(f'Unknown frozen target: {name}')
            spec=mapping[name]
            actual=cap/spec['capture']
            if not actual.is_file():
                raise ValueError(f'Partial preview capture missing: {actual}')
            record=verify_actual(actual,spec['viewport'],spec.get('dynamic_state'),args.source_fingerprint)
            target_crops={}
            if spec['component']:
                if name not in crops:
                    raise ValueError(f'Partial component crop not measured: {name}')
                target_crops[name]=crop_tuple(crops[name],spec['viewport'])
            board=featured_board(preview,name,refs,cap,receipt,mapping,target_crops,kit,
                                 actual_label='IN-GAME PREVIEW')
            records[name]={'capture':record,'reference_sha256':receipt['outputs'][name]['sha256'],
                           'board':str(board),'board_sha256':sha(board)}
        partial={'schema':1,'status':'partial preview only; final catalogue and visual acceptance pending',
                 'source_fingerprint':args.source_fingerprint,'targets':records,
                 'reference_kind':'code-native design target using frozen approved art and fonts',
                 'capture_kind':'Chrome browser QA simulation',
                 'remaining_final_capture_paths':missing_images,
                 'remaining_final_crop_targets':missing_crops}
        (preview/'receipt.json').write_text(json.dumps(partial,indent=2)+'\n')
        print(json.dumps({'preview_boards':len(records),'receipt':str(preview/'receipt.json')}))
        return
    if missing_images or missing_crops:
        raise ValueError(f'Final captures/crops incomplete: {len(missing_images)} images, {len(missing_crops)} crops. Run --plan.')
    if not args.source_fingerprint or len(args.source_fingerprint) != 64:
        raise ValueError('Final assembly requires exact --source-fingerprint (64 hex characters)')
    try: int(args.source_fingerprint,16)
    except ValueError as exc: raise ValueError('Invalid source fingerprint') from exc
    verified={};final_crops={}
    for name,spec in mapping.items():
        path=cap/spec['capture']
        verified[name]=verify_actual(path,spec['viewport'],spec.get('dynamic_state'),args.source_fingerprint)
        if spec['component']:
            final_crops[name]=crop_tuple(crops[name],spec['viewport'])
    make_html(out,refs,cap,receipt,mapping,verified,final_crops)
    kit=Kit(root/'build/daily-ice-heading-20261022/export-final-r4/project',refs/'source-system-v1.json')
    featured=[featured_board(out,n,refs,cap,receipt,mapping,final_crops,kit)
              for n in ('settings_gameplay-430.png','menu-missions-reward-430.png')]
    final={'schema':1,'status':'assembled, visual acceptance by coordinator pending',
           'source_fingerprint':args.source_fingerprint,
           'reference_receipt_sha256':sha(refs/'receipt.json'),
           'reference_kind':'code-native design target using frozen approved art and fonts',
           'capture_kind':'Chrome browser QA simulation',
           'reference_targets':{name:{'sha256':receipt['outputs'][name]['sha256'],
                                      'size':receipt['outputs'][name]['size']}
                                for name in mapping},
           'final_crops_sha256':sha(crop_file),'targets':verified,
           'html_sha256':sha(out/'index.html'),
           'featured_boards':{p.name:sha(p) for p in featured},
           'limitations':['Browser QA simulation only; not physical-device evidence.',
                          'All capture source identities match this frozen candidate; inspect fixture state before visual acceptance.']}
    (out/'receipt.json').write_text(json.dumps(final,indent=2)+'\n')
    print(json.dumps({'targets':len(mapping),'html':str(out/'index.html'),'featured':len(featured)}))


if __name__=='__main__':
    main()
