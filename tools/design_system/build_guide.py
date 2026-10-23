"""Build a source-bound Waddle Wars visual guide. Never edits game runtime."""
from __future__ import annotations

import argparse
import hashlib
import html
import json
from pathlib import Path
import os

from PIL import Image, ImageDraw, ImageOps

from kit import Kit, DesignError


def sha(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def css_color(rgba: tuple[int, ...]) -> str:
    return '#' + ''.join(f'{v:02x}' for v in rgba[:3])


def paste_contained(canvas: Image.Image, art: Image.Image, box: tuple[int, int, int, int]) -> None:
    x0, y0, x1, y1 = box
    fit = ImageOps.contain(art.convert('RGBA'), (x1-x0, y1-y0), Image.Resampling.LANCZOS)
    canvas.alpha_composite(fit, (x0+(x1-x0-fit.width)//2, y0+(y1-y0-fit.height)//2))


def specimen(kit: Kit, target: Path) -> None:
    """Component specimen; text, paint, fonts and art all come from Kit."""
    canvas = Image.new('RGBA', (1440, 1270), kit.color('flat_ivory'))
    draw = ImageDraw.Draw(canvas)
    ivory = kit.color('ivory')
    ink = kit.color('ink')
    muted = kit.color('muted')
    blue = kit.color('blue')
    inset = kit.color('inset')
    radius = int(kit.values['radius_row'])
    draw.rounded_rectangle((30, 26, 1410, 1244), radius=radius, fill=ivory)
    kit.draw_text(canvas, 'WADDLE WARS / EXPEDITION UI', (75, 59, 1370, 112), 'value', 44)
    kit.draw_text(canvas, 'SOURCE-BOUND COMPONENT SPECIMEN', (76, 118, 1340, 158), 'heading', 24)

    # These are exact runtime title crops, placed at comparable cap height.
    draw.rounded_rectangle((65, 180, 690, 380), radius=radius, fill=inset)
    draw.rounded_rectangle((750, 180, 1375, 380), radius=radius, fill=inset)
    paste_contained(canvas, kit.asset('settings_title'), (84, 213, 669, 328))
    paste_contained(canvas, kit.asset('daily_title'), (770, 213, 1355, 328))
    kit.draw_text(canvas, 'APPROVED SETTINGS ASSET', (84, 335, 669, 363), 'caption', 18)
    kit.draw_text(canvas, 'IMPLEMENTED DAILY TRAIL ASSET', (770, 335, 1355, 363), 'caption', 18)

    # Nine-sliced surface and live type: text placed inside the returned safe area.
    kit.component(canvas, (65, 411, 1375, 611), 'snow_card', [
        {'box': (105, 460, 915, 499), 'text': 'NEXT OBJECTIVE', 'role': 'heading', 'size': 28},
        {'box': (105, 507, 975, 550), 'text': 'JUMP OVER 15 OBSTACLES', 'role': 'value', 'size': 36},
        {'box': (1105, 510, 1324, 548), 'text': '0 / 15', 'role': 'progress', 'size': 29, 'align': 'right'},
    ])
    kit.draw_text(canvas, 'SNOW CARD / QUIET EDGE / CLEAR INNER INSET', (82, 620, 1350, 656), 'caption', 22)

    # Actual shipped button art, not a new button recipe.
    kit.component(canvas, (65, 694, 660, 840), 'primary_action', [
        {'box': (130, 758, 605, 810), 'text': 'RETRY TRAIL', 'role': 'primary_action', 'size': 38, 'align': 'center'},
    ])
    kit.component(canvas, (780, 694, 1375, 840), 'secondary_action', [
        {'box': (840, 740, 1315, 790), 'text': 'BASE CAMP', 'role': 'secondary_action', 'size': 38, 'align': 'center'},
    ])
    # Token swatches; intentionally do not invent a second palette.
    swatches = [('NAVY', ink), ('BLUE', blue), ('CORAL', kit.color('coral')),
                ('GOLD', kit.color('gold')), ('HELPER', muted), ('INSET', inset)]
    for i, (name, color) in enumerate(swatches):
        x = 82 + i*215
        draw.rounded_rectangle((x, 880, x+165, 935), radius=radius, fill=color)
        kit.draw_text(canvas, name, (x, 945, x+180, 977), 'caption', 17, check_contrast=False)
    kit.draw_text(canvas, 'COLLECT / MOVE', (82, 1003, 1350, 1034), 'heading', 22)
    draw.rounded_rectangle((70, 1044, 1370, 1199), radius=radius, fill=inset)
    paste_contained(canvas, kit.asset('fish'), (93, 1060, 323, 1144))
    kit.draw_text(canvas, '+25 FISH', (93, 1151, 323, 1182), 'value', 24, align='center')
    for label, asset_id, x0 in [('LANES', 'gesture_both', 405),
                                ('JUMP', 'gesture_up', 735), ('SLIDE', 'gesture_down', 1060)]:
        paste_contained(canvas, kit.asset(asset_id), (x0, 1055, x0+220, 1147))
        kit.draw_text(canvas, label, (x0, 1150, x0+220, 1183), 'caption', 19, align='center')
    kit.draw_text(canvas, 'PILLOW REFERENCE SPECIMEN · NOT A GAME CAPTURE',
                  (83, 1210, 1350, 1237), 'caption', 16)
    target.parent.mkdir(parents=True, exist_ok=True)
    canvas.convert('RGB').save(target, optimize=True)


def evidence(kit: Kit, guide_dir: Path) -> list[dict]:
    rows = []
    for key, spec in kit.manifest['evidence'].items():
        source = kit.root / spec['path']
        if not source.is_file() or sha(source) != spec['sha256']:
            raise DesignError(f'Evidence missing or changed: {key}')
        rows.append({'id': key, 'kind': spec['kind'], 'path': spec['path'],
                     'sha256': spec['sha256'], 'href': os.path.relpath(source, guide_dir)})
    return rows


def guide_html(kit: Kit, rows: list[dict], specimen_name: str, guide_dir: Path) -> str:
    palette = [(name, css_color(kit.color(name))) for name in
               ('ink', 'blue', 'coral', 'gold', 'ivory', 'flat_ivory', 'inset', 'secondary_ink')]
    palette_cards = ''.join(
        f'<div class="swatch"><i style="background:{value}"></i><b>{html.escape(name)}</b><code>{value}</code></div>'
        for name, value in palette)
    by_id = {row['id']: row for row in rows}
    def pair(ref: str, actual: str, title: str) -> str:
        a,b = by_id[ref],by_id[actual]
        with Image.open(kit.root / a['path']) as ref_image, Image.open(kit.root / b['path']) as actual_image:
            rw,rh = ref_image.size
            aw,ah = actual_image.size
        if rw > aw or rh > ah:
            raise DesignError(f'Reference cannot fit actual viewport at same source scale: {ref}')
        source_width = 100 * rw / aw
        stage = f'aspect-ratio:{aw}/{ah}'
        ref_kind = 'Full-screen reference' if (rw,rh)==(aw,ah) else 'Component reference at matching source-pixel scale'
        return f'''<article class="pair"><h3>{html.escape(title)}</h3><div class="compare">
          <figure><div class="pixel-stage" style="{stage}"><a href="{html.escape(a['href'])}"><img style="width:{source_width:.6f}%" src="{html.escape(a['href'])}" alt="Saved {html.escape(title)} reference"></a></div><figcaption>{ref_kind} · saved design reference</figcaption></figure>
          <figure><div class="pixel-stage" style="{stage}"><a href="{html.escape(b['href'])}"><img style="width:100%" src="{html.escape(b['href'])}" alt="Actual {html.escape(title)} Chrome QA simulation"></a></div><figcaption>Full-screen actual Chrome QA simulation</figcaption></figure>
          </div></article>'''
    pairs = ''.join((pair('results_reference','results_actual','Daily Trail result'),
                     pair('home_reference','home_actual','Home objective'),
                     pair('hud_reference','hud_actual','In-run objective')))
    evidence_rows = ''.join(
        f'<tr><td>{html.escape(row["id"])}</td><td>{html.escape(row["kind"].replace("_"," "))}</td>'
        f'<td><a href="{html.escape(row["href"])}">{html.escape(row["path"])}</a></td>'
        f'<td><code>{row["sha256"][:12]}</code></td></tr>' for row in rows)
    font_display = os.path.relpath(kit.font_paths['display'], guide_dir)
    font_helper = os.path.relpath(kit.font_paths['helper'], guide_dir)
    roles = kit.manifest['roles']
    role_rows = ''.join(
        f'<tr><th>{html.escape(key.replace("_"," "))}</th><td>{html.escape(spec["font"])}</td>'
        f'<td>{spec["min_size_px"]}px</td><td>{kit.check()["contrast"][key]:.2f}:1</td></tr>'
        for key,spec in roles.items())
    root_css = ';'.join(f'--{name.replace("_","-")}:{value}' for name,value in palette)
    spaces = [round(kit.values[k]) for k in ('space_small','space_medium','space_large')]
    touch = round(kit.values['touch_min'])
    return f'''<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Waddle Wars · Expedition UI guide</title><style>
@font-face{{font-family:Lilita;src:url("{html.escape(font_display)}")}}
@font-face{{font-family:Atkinson;src:url("{html.escape(font_helper)}")}}
:root{{{root_css};--radius:{round(kit.values['radius_row'])}px}}
*{{box-sizing:border-box}}body{{margin:0;background:var(--flat-ivory);color:var(--ink);font:17px/1.5 Atkinson,system-ui,sans-serif}}
main{{max-width:1280px;margin:auto;padding:26px clamp(16px,4vw,48px) 90px}}
header{{background:var(--ink);color:var(--ivory);border-radius:var(--radius);padding:30px 38px;margin-bottom:24px}}
h1,h2,h3,.tag{{font-family:Lilita,sans-serif;line-height:1.08;margin:0}}h1{{font-size:clamp(38px,5vw,64px)}}h2{{font-size:34px;margin:0 0 16px}}h3{{font-size:25px;margin:0 0 14px}}
header p{{max-width:750px;margin:15px 0 0}}section{{background:var(--ivory);border-radius:var(--radius);padding:26px;margin:22px 0;box-shadow:0 2px 9px #10294d18}}
p{{margin:8px 0 14px}}.tag{{color:var(--blue);font-size:17px;letter-spacing:.04em;margin-bottom:9px}}.small{{font-size:14px;color:var(--secondary-ink)}}
.hero{{width:100%;display:block;border-radius:var(--radius)}}.grid{{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:18px}}
.swatches{{display:grid;grid-template-columns:repeat(4,1fr);gap:12px}}.swatch{{border:1px solid #bcc8cd;border-radius:var(--radius);padding:10px;display:grid;gap:4px}}.swatch i{{height:48px;border:1px solid #9db6bf;border-radius:calc(var(--radius)/2)}}.swatch b{{font-family:Lilita;font-size:18px}}code{{font:12px/1.5 ui-monospace,monospace;overflow-wrap:anywhere}}
.compare{{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:12px}}figure{{margin:0;min-width:0}}.pixel-stage{{width:min(100%,430px);background:var(--inset);border-radius:var(--radius);overflow:hidden}}.pixel-stage img{{display:block;height:auto;max-width:none;max-height:none}}figcaption{{font-size:14px;margin-top:5px;color:var(--secondary-ink)}}.pair{{padding:16px;background:var(--flat-ivory);border-radius:var(--radius)}}.pair+.pair{{margin-top:16px}}
table{{width:100%;border-collapse:collapse;font-size:15px;table-layout:fixed}}td,th{{text-align:left;border-bottom:1px solid #c7d4da;padding:8px 6px;vertical-align:top;overflow-wrap:anywhere}}table a{{overflow-wrap:anywhere}}a{{color:var(--blue)}}.rule{{border-left:5px solid var(--coral);padding-left:15px;margin:17px 0}}.cols{{display:grid;grid-template-columns:1fr 1fr;gap:18px}}.control{{border-radius:var(--radius);padding:16px;background:var(--flat-ivory)}}.control h3{{color:var(--blue)}}.control li{{margin:6px 0}}
@media(max-width:760px){{.grid,.cols,.swatches{{grid-template-columns:1fr 1fr}}.compare{{grid-template-columns:1fr 1fr}}section{{padding:16px}}td:nth-child(3){{max-width:200px}}}}
@media(max-width:500px){{.grid,.cols,.swatches{{grid-template-columns:1fr}}.compare{{grid-template-columns:1fr 1fr}}table{{font-size:12px}}}}
</style></head><body><main>
<header><div class="tag" style="color:var(--ivory)">APPROVED VISUAL LANGUAGE · 2026-10-23</div><h1>Waddle Wars<br>Expedition UI</h1><p>One source-bound guide for new reference images and in-game polish. Art, type, colors, dimensions and evidence point back to approved game files.</p><p class="small" style="color:var(--ivory)">Runtime baseline <code>{kit.manifest['runtime_baseline']}</code> · Manifest <code>{sha(kit.manifest_path)[:16]}</code></p></header>
<section><div class="tag">01 / COMPONENT SPECIMEN</div><h2>Keep the game’s hand-painted character</h2><img class="hero" src="{specimen_name}" alt="Source-bound specimen of title art, snowy card, actions and colors"><p class="small">Pillow composition from pinned runtime assets and font. Reference specimen, not a Godot or device capture. Preserve aspect ratio for title and gesture artwork; match layout in engine and verify final frames.</p></section>
<section><div class="tag">02 / TYPE & COLOR</div><h2>Strong hierarchy, calm helper copy</h2><div class="grid"><div><h3>Icy page titles</h3><p>Use existing SETTINGS and DAILY TRAIL painted title assets as the family. Never synthesize a new ice alphabet from an unrelated title. Compare equal cap height and use approved style-match board.</p><a href="{html.escape(by_id['style_match']['href'])}">Inspect approved Settings / Daily match</a></div><div><h3>Live type</h3><p><b>Lilita</b>: page and section headings, score, objectives, rewards, actions and record receipts. <b>Atkinson</b>: short explanatory body copy. The display face carries hierarchy; helper text stays concise and inside its surface.</p></div></div><div class="swatches">{palette_cards}</div><p class="small">Palette and spacing generated from pinned runtime values. Space tokens: {spaces[0]} / {spaces[1]} / {spaces[2]} logical units; minimum touch target {touch} logical units. Reference-authoring text floors below are output pixels, not a claim about every device.</p><table><thead><tr><th>Role</th><th>Face</th><th>Reference floor</th><th>Token contrast</th></tr></thead><tbody>{role_rows}</tbody></table></section>
<section><div class="tag">03 / SURFACES & ACTIONS</div><h2>Painted edges, useful insets</h2><div class="cols"><div class="control"><h3>Snowy card</h3><p>Use shipped HUD card crop and its bound nine-slice recipe. Put ink inside the safe cream inset. Keep snow edging small and corners moderate; avoid a giant pill or a stretched backing slab.</p></div><div class="control"><h3>Plain inset</h3><p>Use the warm inset face for a score/value within a card. It supports legibility; it does not become an extra page-sized panel. Align fish icon, reward, and next goal on one clear grid.</p></div><div class="control"><h3>Coral primary</h3><p>Retry/Play action uses shipped coral painted capsule and clear Lilita label. Preserve at least the bound touch target. Keep primary adjacent to result, never buried under long receipts.</p></div><div class="control"><h3>Ivory secondary</h3><p>Base Camp uses shipped ivory painted capsule. Secondary is visually quiet but full-sized and readable. Avoid piling extra rectangular frames on painted art.</p></div></div></section>
<section><div class="tag">04 / CONTROLS COPY</div><h2>Say what the input does</h2><div class="cols"><div class="control"><h3>Phone · gestures</h3><ul><li>Swipe left/right: one lane per swipe.</li><li>Swipe up or tap: jump over low obstacles and gaps.</li><li>Swipe down: brief timed slide under overhead barriers. In air, fall faster then slide.</li></ul></div><div class="control"><h3>Desktop · keys</h3><ul><li>Show bound left/right keys: one lane per press.</li><li>Show bound Jump key: clear low obstacles and gaps.</li><li>Show bound Slide key: brief timed slide; do not promise indefinite hold.</li></ul><p class="small">Keycaps must read current binding, not hard-coded letters/arrows.</p></div></div><p class="rule">Challenges count obstacle clears: “JUMP OVER 15 OBSTACLES” and “SLIDE UNDER 8 BARRIERS.” A jump or slide in empty space does not earn a clear. Keep this distinction in objective and tutorial wording.</p></section>
<section><div class="tag">05 / COMPOSITION RULES</div><h2>One glance, no overflow</h2><p>Result: painted icy page title over snowy scene → score → Retry / Base Camp → compact stats → one-line failure hint, fish reward and next objective. No outer ivory slab. Home: Daily Trail and Next Objective have strong type and restrained snow rim. In-run HUD: compact goal, visible progress, no hidden edge text.</p><p>Check 430px and 360px phones plus desktop. Use the painted surface safe inset, preserve physical text size, and keep the full screen on one page. Any new reference must sit beside the same-size current screen; inspect full uncropped originals to catch scrolling and missing content.</p></section>
<section><div class="tag">06 / REFERENCE ↔ GAME</div><h2>Side-by-side evidence</h2><p class="small">Left: saved code-native design reference. Right: final Chrome QA simulation. Both use the same source-pixel scale inside an equal viewport; component references occupy their true fraction of that viewport. These are not physical-device evidence; state/data may differ. Open either original for full-resolution inspection.</p>{pairs}</section>
<section><div class="tag">07 / PROVENANCE</div><h2>Inspect exact sources</h2><p>Generator verifies SHA-256 of each cited image, font and runtime file before writing. Manifest is the authoritative map; this guide does not replace game code or approval gates.</p><p><a href="{html.escape(os.path.relpath(kit.manifest_path,guide_dir))}">Open design-system manifest</a></p><table><thead><tr><th>ID</th><th>Type</th><th>Original</th><th>SHA-256 prefix</th></tr></thead><tbody>{evidence_rows}</tbody></table></section>
</main></body></html>'''


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', type=Path, default=Path(__file__).resolve().parents[2])
    parser.add_argument('--output', type=Path, default=Path('qa_shots/design-system-20261023/guide'),
                        help='Guide directory relative to project root, or an absolute path')
    args = parser.parse_args()
    kit = Kit(args.root)
    guide_dir = args.output if args.output.is_absolute() else kit.root / args.output
    guide_dir.mkdir(parents=True, exist_ok=True)
    rows = evidence(kit, guide_dir)
    board = guide_dir / 'system-specimen.png'
    specimen(kit, board)
    page = guide_dir / 'index.html'
    page.write_text(guide_html(kit, rows, board.name, guide_dir), encoding='utf-8')
    receipt = {
        'status': 'reference-guide-generated', 'runtime_baseline': kit.manifest['runtime_baseline'],
        'manifest_sha256': sha(kit.manifest_path), 'kit_check': kit.check(),
        'generator': {'path': 'tools/design_system/build_guide.py', 'sha256': sha(Path(__file__)),
                      'invocation': ['python3', 'tools/design_system/build_guide.py', '--root', str(kit.root),
                                     '--output', str(args.output)]},
        'evidence': rows,
        'outputs': {p.name: {'sha256': sha(p), 'bytes': p.stat().st_size} for p in (board, page)},
        'limitations': 'Pillow specimen and Chrome QA evidence; no Godot pixel parity or physical-device acceptance claim.',
    }
    (guide_dir / 'receipt.json').write_text(json.dumps(receipt, indent=2) + '\n', encoding='utf-8')
    print(json.dumps({'page': str(page), 'board': str(board), 'outputs': receipt['outputs']}, indent=2))


if __name__ == '__main__':
    main()
