#!/usr/bin/env python3
"""Prepare/build/serve a fresh localhost-only production-wrapper QA export.

Never opens a browser. Never edits production project/presets or old exports.
prepare must be called only after the coordinator freezes runtime sources.
"""
from __future__ import annotations
import argparse
import datetime as dt
import functools
import hashlib
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import importlib.util
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
import time
import uuid

ROOT = Path(__file__).resolve().parents[2]
GODOT = '/Applications/Godot.app/Contents/MacOS/Godot'
offline_spec = importlib.util.spec_from_file_location('qa_offline', ROOT/'tools/qa/chrome_reference_offline.py')
offline = importlib.util.module_from_spec(offline_spec)
offline_spec.loader.exec_module(offline)
spec = importlib.util.spec_from_file_location('web_perf_helpers', ROOT/'tools/qa/runner_web_perf.py')
helpers = importlib.util.module_from_spec(spec)
spec.loader.exec_module(helpers)
import_profile_spec = importlib.util.spec_from_file_location('web_import_profile', ROOT/'tools/release/web_import_profile.py')
import_profile = importlib.util.module_from_spec(import_profile_spec)
import_profile_spec.loader.exec_module(import_profile)
memory_spec = importlib.util.spec_from_file_location('web_pack_memory', ROOT/'tools/release/web_pack_memory.py')
pack_memory = importlib.util.module_from_spec(memory_spec)
memory_spec.loader.exec_module(pack_memory)
serial_import_path = ROOT/'tools/release/serial_import.py'
serial_import_spec = importlib.util.spec_from_file_location('qa_serial_import', serial_import_path)
serial_import = importlib.util.module_from_spec(serial_import_spec)
serial_import_spec.loader.exec_module(serial_import)

def sha(path): return hashlib.sha256(path.read_bytes()).hexdigest()
def write(path, value): path.write_text(json.dumps(value, indent=2)+'\n')
def now(): return dt.datetime.now(dt.timezone.utc).isoformat()
def inventory(project):
    return {str(p.relative_to(project)):sha(p) for p in sorted(project.rglob('*'))
            if p.is_file() and '.godot' not in p.parts and not p.name.endswith('.import')}

def import_settings(project):
    return {p.relative_to(project).as_posix(): sha(p) for p in sorted(project.rglob('*.import'))
            if '.godot' not in p.parts}

def engine_identity(godot):
    return {'version': subprocess.check_output([godot, '--version'], text=True).strip(),
            'executable_sha256': sha(Path(godot).resolve())}

def import_seed_plan(out, seed, engine):
    """Read-only proof for the deliberately narrow UI-only warm-cache case.

    Everything except the explicitly reviewed UI scripts must have identical source
    bytes. This includes custom import scripts and their dependencies. Unknown
    engine/importer/settings/source changes take the normal fresh-import path.
    """
    project, old = out/'project', seed/'project'
    manifest = json.loads((out/'manifest.json').read_text())
    previous = json.loads((seed/'manifest.json').read_text())
    built = json.loads((seed/'build.json').read_text())
    def check(ok, reason):
        if not ok: raise ValueError(reason)
    check(out.resolve() != seed.resolve(), 'Seed must be a separate retained export')
    check(built['source_fingerprint'] == previous['source_fingerprint'], 'Seed source identity mismatch')
    for record in (manifest, previous):
        check(not any(k in record for k in ('hero_candidate','hero_shape','hero_motion','runner_color_review','founder_candidate')),
              'Candidate-only exports do not support import reuse')
        check(hashlib.sha256(json.dumps(record['source_sha256'],sort_keys=True).encode()).hexdigest() == record['source_fingerprint'],
              'Source manifest fingerprint mismatch')
    check(built.get('serial_import', {}).get('restored') is True and built['serial_import'].get('exit_code') == 0,
          'Seed import did not finish and restore settings')
    check(sha(seed/'web/index.pck') == built['files']['index.pck']['sha256'], 'Seed pack identity mismatch')
    if 'engine' in built:
        check(built['engine'] == engine, 'Engine binary/version changed')
    else:
        # Older retained exports record official build identity in both logs.
        for label in ('import', 'export'):
            first = (seed/f'{label}.log').read_text().splitlines()[0]
            check(first == f"Godot Engine v{engine['version']} - https://godotengine.org",
                  'Seed engine version/commit missing or changed')
        check('.official.' in engine['version'], 'Legacy seed requires exact official engine build')
    check(manifest['web_import_profile'] == previous['web_import_profile'], 'Web import profile changed')
    check(manifest['source_preset_sha256'] == previous['source_preset_sha256'], 'Export preset changed')
    allowed = {'scripts/ui/main_menu_premium.gd', 'scripts/ui/runner_hud.gd',
               'scripts/ui/customize_premium.gd', 'scripts/ui/wardrobe_selection_surface.gd'}
    current_inputs, old_inputs = manifest['source_sha256'], previous['source_sha256']
    changes = sorted(p for p in current_inputs.keys() | old_inputs.keys() if current_inputs.get(p) != old_inputs.get(p))
    check(set(changes) <= allowed, 'Changed input outside reviewed UI-only cache scope: '+', '.join(set(changes)-allowed))
    check(all((old/p).is_file() and sha(old/p) == h for p,h in previous['export_input_sha256'].items()), 'Seed source bytes changed')
    check(import_settings(project) == import_settings(old), 'Asset import settings changed')
    check(not (project/'.godot/imported').exists(), 'Destination cache already exists')
    files = {}
    for sidecar in sorted(project.rglob('*.import')):
        relative = sidecar.relative_to(project).as_posix()
        check(not sidecar.is_symlink() and not (old/relative).is_symlink(), 'Symlink import settings unsupported')
        source = sidecar.with_suffix(''); name = source.relative_to(project).as_posix()
        check(name in current_inputs and sha(source) == current_inputs[name], 'Unbound imported source: '+name)
        text = sidecar.read_text()
        match = re.search(r'^dest_files=\[(.*?)\]', text, re.M | re.S)
        check(match is not None, 'Import destination inventory missing: '+name)
        destinations = re.findall(r'"res://([^"]+)"', match[1])
        check(bool(destinations), 'Import destinations missing: '+name)
        md5_name = source.name+'-'+hashlib.md5(('res://'+name).encode()).hexdigest()+'.md5'
        checksum = old/'.godot/imported'/md5_name
        check(checksum.is_file() and not checksum.is_symlink(), 'Import checksum missing: '+name)
        values = dict(re.findall(r'(source_md5|dest_md5)="([a-f0-9]{32})"', checksum.read_text()))
        check(values.get('source_md5') == hashlib.md5(source.read_bytes()).hexdigest(), 'Imported source checksum mismatch: '+name)
        combined = hashlib.md5()
        for destination in destinations:
            path = Path(destination)
            check(path.parent == Path('.godot/imported') and '..' not in path.parts, 'Unsafe import destination')
            payload = old/path
            check(payload.is_file() and not payload.is_symlink(), 'Imported payload missing: '+destination)
            combined.update(payload.read_bytes()); files[path.name] = sha(payload)
        check(values.get('dest_md5') == combined.hexdigest(), 'Imported payload checksum mismatch: '+name)
        files[md5_name] = sha(checksum)
    check(bool(files), 'No proven import cache')
    check({p.name for p in (old/'.godot/imported').iterdir()} == set(files), 'Seed cache contains unknown files')
    return {'seed':str(seed.resolve()), 'seed_build_sha256':sha(seed/'build.json'), 'engine':engine,
            'changed_ui_sources':changes, 'asset_count':len(import_settings(project)), 'files':files,
            'cache_bytes':sum((old/'.godot/imported'/name).stat().st_size for name in files)}

def reuse_import_cache(out, seed, engine):
    """Compatibility failures fall back before copying; copy failures stop build."""
    if (out/'project/.godot/imported').exists():
        raise ValueError('Destination imports already exist; prepare a fresh isolated export')
    try:
        receipt = import_seed_plan(out, seed, engine)
    except (OSError, ValueError, KeyError, TypeError) as exc:
        return {'status':'fresh-import-fallback', 'seed':str(seed), 'reason':str(exc)}
    source, target = seed/'project/.godot/imported', out/'project/.godot/imported'
    target.parent.mkdir(exist_ok=True)
    if sys.platform == 'darwin':
        subprocess.run(['cp', '-cR', str(source), str(target)], check=True)
    else:
        shutil.copytree(source,target)
    assert {p.name:sha(p) for p in target.iterdir()} == receipt['files'], 'Copied import bytes changed'
    return {'status':'reused-verified-imports', **receipt}

def prepare(out, hero_candidate_runtime=False, hero_shape_package=None, hero_motion_package=None, runner_color_review=False, founder_candidate=False):
    if sum([bool(hero_candidate_runtime), hero_shape_package is not None, hero_motion_package is not None, bool(founder_candidate)]) > 1:
        raise ValueError('Choose one isolated candidate contract: runtime, shape/surface or motion')
    founder_module = None
    if founder_candidate:
        founder_spec = importlib.util.spec_from_file_location('founder_candidate_export', ROOT/'tools/qa/founder_candidate_export.py')
        founder_module = importlib.util.module_from_spec(founder_spec)
        founder_spec.loader.exec_module(founder_module)
        founder_module.validate_source(ROOT)
    color_module = None
    if runner_color_review:
        if hero_motion_package is None:
            raise ValueError('--runner-color-review requires --hero-motion-package; never shipping gallery evidence')
        color_spec = importlib.util.spec_from_file_location('runner_color_candidate', ROOT/'tools/qa/runner_color_candidate.py')
        color_module = importlib.util.module_from_spec(color_spec)
        color_spec.loader.exec_module(color_module)
        color_module.validate_source(ROOT)
    shape_module = None
    if hero_shape_package is not None:
        shape_spec = importlib.util.spec_from_file_location('shape_candidate_export', ROOT/'tools/qa/shape_candidate_export.py')
        shape_module = importlib.util.module_from_spec(shape_spec)
        shape_spec.loader.exec_module(shape_module)
        shape_module.validate_package(hero_shape_package)
    motion_module = None
    if hero_motion_package is not None:
        motion_spec = importlib.util.spec_from_file_location('motion_candidate_export', ROOT/'tools/qa/motion_candidate_export.py')
        motion_module = importlib.util.module_from_spec(motion_spec)
        motion_spec.loader.exec_module(motion_module)
        motion_module.validate_package(hero_motion_package)
    out.mkdir(parents=True, exist_ok=False)
    project = out/'project'; project.mkdir()
    for name in ('assets','data','scenes','scripts'):
        # macOS copy-on-write keeps independent mutable snapshot bytes.
        subprocess.run(['cp','-cR',str(ROOT/name),str(project/name)], check=True)
    shutil.copy2(ROOT/'project.godot', project/'project.godot')
    import_receipt = import_profile.apply_to_project(project, project/'data/web/ui_import_profile.json')
    source = inventory(project)
    preset_source = (ROOT/'export_presets.cfg').read_text()
    sections = helpers._preset_sections(preset_source)
    preset = '[preset.0]\n'+sections['preset.4']+'\n[preset.0.options]\n'+sections['preset.4.options']
    assert 'name="Web"' in preset and 'script_export_mode=2' in preset
    assert 'tests/*,qa_shots/*,art_src/*' in preset
    assert 'html/custom_html_shell=""' in preset
    preset = preset.replace('include_filter="data/wardrobe/*.json,data/commerce/*.json"',
        'include_filter="data/wardrobe/*.json,data/commerce/*.json,_qa_local/*.js"',1)
    (out/'source-export-presets.cfg').write_text(preset_source)
    (project/'export_presets.cfg').write_text(preset)
    token = uuid.uuid4().hex
    identity = 'waddle-chrome-reference-'+uuid.uuid4().hex
    text = (project/'project.godot').read_text()
    text = re.sub(r'^config/name="[^"]*"$', 'config/name="'+identity+'"\nconfig/use_custom_user_dir=true\nconfig/custom_user_dir_name="'+identity+'"', text, flags=re.M)
    text = text.replace('[display]', 'ChromeReferenceQA="*res://_qa_local/chrome_reference_bridge.gd"\n\n[qa]\nroute_token="'+token+'"\n\n[display]', 1)
    (project/'project.godot').write_text(text)
    local = project/'_qa_local'; local.mkdir()
    for suffix in ('gd','js'):
        shutil.copy2(ROOT/f'tools/qa/chrome_reference_bridge.{suffix}', local/f'chrome_reference_bridge.{suffix}')
    (out/'web').mkdir()
    head = helpers._quoted_multiline_option(sections['preset.4.options'], 'html/head_include')
    (out/'production-head.html').write_text(head)
    manifest = {'prepared_utc':now(), 'source_sha256':source,
        'source_fingerprint':hashlib.sha256(json.dumps(source,sort_keys=True).encode()).hexdigest(),
        'source_preset_sha256':sha(ROOT/'export_presets.cfg'),
        'production_head_sha256':sha(out/'production-head.html'),
        'serial_import_tool_sha256':sha(serial_import_path),
        'release_scope_tool_sha256':sha(ROOT/'tools/art/release_scope.py'),
        'web_import_profile':import_receipt,
        'export_input_sha256':inventory(project), 'qa_token':token,'user_identity':identity,
        'production_exclusions_and_script_mode_preserved':True, 'production_audio':'WebAudio; mute Chrome site in UI',
        'differences':['Fresh isolated localhost origin and user data; no real save copied.',
            'QA-only autoload and explicit _qa_local/*.js include in copied project, activated only by localhost and exact query token.',
            'On-demand scalar diagnostics and named real UI routing/still staging; synthetic states labeled.',
            'No quality, resolution, touch or governor override. Root sets browser viewport before navigation.',
            'Optional qa_device=iphone15promax emulates measured safe-area geometry only; capture sidecars explicitly label it. This is not physical iPhone evidence.',
            'Current production head retained as immutable input; served visual-QA HTML replaces auth/API bridges with offline stubs and adds a same-origin connection fence.',
            'Clerk/session restoration, all remote API calls and remote frames disabled for synthetic visual QA; production scripts/PCK unchanged. Auth/commerce/feedback network behavior is not accepted by these captures.',
            'No deployed CDN/HTTPS environment; release exclusions/script mode retained.']}
    manifest['differences'].append('Serial editor import only in isolated project; exact prepared settings restored before export. See serial-import.json for temporary/restored hashes.')
    if color_module is not None:
        manifest['runner_color_review'] = color_module.install(ROOT, project)
        manifest['differences'].append('Unpromoted DAY color candidate '+manifest['runner_color_review']['id']+': '+manifest['runner_color_review']['scope']+' Exact settings and source/prepared hashes are recorded in runner_color_review. Excluded from shipping gallery evidence.')
        manifest['export_input_sha256'] = inventory(project)
    if hero_candidate_runtime:
        candidate_spec = importlib.util.spec_from_file_location('hero_candidate_export', ROOT/'tools/qa/hero_candidate_export.py')
        candidate_module = importlib.util.module_from_spec(candidate_spec)
        candidate_spec.loader.exec_module(candidate_module)
        manifest['hero_candidate'] = candidate_module.install(ROOT, project)
        (out/'hero-review-controls.html').write_text(candidate_module.review_controls())
        manifest['differences'].append('Canonical authored integration fixture replaces only copied wrapper/model; QA opt-in active only in isolated browser. Camera-only front/side previews inspect same actual runner instance. This export is not shipping-gallery evidence.')
        manifest['export_input_sha256'] = inventory(project)
    if shape_module is not None:
        manifest['hero_shape'] = shape_module.install(ROOT, project, hero_shape_package)
        (out/'shape-review-controls.html').write_text(shape_module.review_controls())
        manifest['differences'].append(('Unrigged tail/flipper review: localized geometry and map changes; body and feet protected against b21. Actual imported PBR maps and lossless mip storage; animation/front review pending.' if manifest['hero_shape']['binding']['gate'] == 'rear-surface-v2' else 'Unrigged rear surface review: unchanged V9 geometry uses its actual imported PBR maps; source-preserving import mipmaps. Animation/front review pending.' if manifest['hero_shape']['binding']['gate'] == 'rear-surface-v1' else 'Gate 1 only: new unrigged plain-color geometry; animation/material detail pending.') + ' Replaces the hidden player visual after the real runner freezes. Normal rear camera/course/lighting preserved; optional rear detail changes only camera. Excluded from shipping gallery evidence.')
        manifest['export_input_sha256'] = inventory(project)
    if motion_module is not None:
        manifest['hero_motion'] = motion_module.install(ROOT, project, hero_motion_package)
        (out/'motion-review-controls.html').write_text(motion_module.review_controls())
        manifest['differences'].append('Rear motion candidate with accepted c895 rest geometry/material maps, a new skeleton and actual imported waddle/jump/slide clips. Normal gameplay camera/course retained; optional rear detail is labeled. Front/final integration pending; excluded from shipping gallery evidence.')
        manifest['export_input_sha256'] = inventory(project)
    if founder_module is not None:
        manifest['founder_candidate'] = founder_module.install(ROOT, project)
        manifest['differences'].append('Founder candidate-only instance materials/scarf/trail on actual approved runner and wardrobe inset. No runtime source, rig, physics, catalog or save implementation changes. Front/catch fidelity, owner motion approval and physical phone evidence unresolved. Never shipping-gallery evidence.')
        manifest['export_input_sha256'] = inventory(project)
    manifest['prepared_import_sha256'] = import_settings(project)
    write(out/'manifest.json',manifest)
    print(json.dumps({'prepared':str(out),'source_fingerprint':manifest['source_fingerprint']}))

def build(out, godot, silent=False, reuse_imports_from=None):
    manifest=json.loads((out/'manifest.json').read_text()); project=out/'project'; web=out/'web'
    assert inventory(project)==manifest['export_input_sha256'], 'Prepared source changed'
    assert sha(serial_import_path)==manifest.get('serial_import_tool_sha256'), 'Serial import tool changed; prepare a fresh candidate'
    assert sha(ROOT/'tools/art/release_scope.py')==manifest.get('release_scope_tool_sha256'), 'Release scope tool changed; prepare a fresh candidate'
    assert not (out/'build.json').exists(), 'Use fresh output; prior build must remain intact'
    assert import_profile.apply_to_project(project, project/'data/web/ui_import_profile.json') == manifest['web_import_profile'], 'Prepared Web import profile changed'
    assert import_settings(project) == manifest.get('prepared_import_sha256', import_settings(project)), 'Prepared import settings changed'
    if 'runner_color_review' in manifest:
        color = manifest['runner_color_review']
        assert 'hero_motion' in manifest and color.get('gallery_eligible') is False and color.get('human_approval') is False, 'Color review requires unpromoted motion candidate'
        assert color['binding_path'] == '_qa_local/runner_color_binding.json', 'Unexpected color binding path'
        binding = project/color['binding_path']
        assert sha(binding) == color['binding_sha256'], 'Prepared color binding changed'
        assert json.loads(binding.read_text()) == {k:v for k,v in color.items() if k != 'binding_sha256'}, 'Prepared color receipt differs from manifest'
        for relative, hashes in color['files'].items():
            assert relative in manifest['source_sha256'] and not Path(relative).is_absolute() and '..' not in Path(relative).parts, 'Unexpected color source path'
            assert manifest['source_sha256'][relative] == hashes['source_sha256'], 'Color source hash differs from original snapshot'
            assert sha(project/relative) == hashes['prepared_sha256'], 'Prepared color source changed: '+relative
    if 'hero_shape' in manifest:
        assert sha(project/'qa_shape/candidate.glb.import') == manifest['hero_shape']['binding']['importer_sha256'], 'Prepared shape importer changed'
        assert sha(out/'shape-review-controls.html') == manifest['hero_shape']['controls_sha256'], 'Prepared shape controls changed'
        assert sha(project/'_qa_local/shape_candidate_browser.gd') == manifest['hero_shape']['helper_sha256'], 'Prepared shape helper changed'
        assert sha(project/'qa_shape/candidate_binding.json') == manifest['hero_shape']['binding_sha256'], 'Prepared shape binding changed'
    if 'hero_motion' in manifest:
        motion = manifest['hero_motion']
        assert sha(project/'qa_motion/candidate.glb.import') == motion['binding']['importer_sha256'], 'Prepared motion importer changed'
        assert sha(out/'motion-review-controls.html') == motion['controls_sha256'], 'Prepared motion controls changed'
        assert sha(project/'_qa_local/motion_candidate_browser.gd') == motion['helper_sha256'], 'Prepared motion helper changed'
        assert sha(project/'qa_motion/candidate_binding.json') == motion['binding_sha256'], 'Prepared motion binding changed'
    if 'founder_candidate' in manifest:
        assert silent, 'Founder visual review requires --silent'
        founder_spec = importlib.util.spec_from_file_location('founder_candidate_export', ROOT/'tools/qa/founder_candidate_export.py')
        founder_module = importlib.util.module_from_spec(founder_spec)
        founder_spec.loader.exec_module(founder_module)
        founder_module.verify_prepared(project, manifest['founder_candidate'])
    engine = engine_identity(godot)
    if reuse_imports_from is not None:
        reuse = reuse_import_cache(out, Path(reuse_imports_from).resolve(), engine)
        write(out/'import-cache-reuse.json',reuse)
        manifest['import_cache_reuse'] = {k:v for k,v in reuse.items() if k != 'files'}
        manifest['import_cache_reuse']['receipt_sha256'] = sha(out/'import-cache-reuse.json')
        write(out/'manifest.json',manifest)
    # --import waits for completion; serial scheduling avoids this host's
    # observed native font-worker crash. Restore exact settings before export.
    for label,args in [('import',['--import']),('export',['--export-release','Web',str(web/'index.html')])]:
        started = time.monotonic()
        command=[godot,'--headless','--audio-driver','Dummy','--path',str(project),*args]
        with (out/f'{label}.log').open('x') as log:
            if label=='import':
                with serial_import.isolated_serial_import(project,ROOT,out/'serial-import.json') as import_record:
                    result=subprocess.run(command,stdout=log,stderr=subprocess.STDOUT,timeout=600)
                    import_record['exit_code']=result.returncode
            else:
                result=subprocess.run(command,stdout=log,stderr=subprocess.STDOUT,timeout=300)
        text=(out/f'{label}.log').read_text()
        if result.returncode or 'SCRIPT ERROR:' in text or '\nERROR:' in text:
            raise SystemExit(f'{label} failed; see preserved log')
        if label=='import':
            restored=json.loads((out/'serial-import.json').read_text())
            assert restored['restored'] and restored['tool_sha256']==manifest['serial_import_tool_sha256'], 'Serial import provenance changed'
            manifest['serial_import']={'receipt_sha256':sha(out/'serial-import.json'), **restored}
            manifest['import_observation'] = {'elapsed_seconds':round(time.monotonic()-started,3),
                'reimport_asset_steps':sum(int(n) for n in re.findall(r'Started \(Re\)Importing Assets \((\d+) steps\)',text))}
            write(out/'manifest.json',manifest)
    pack_profile = import_profile.verify_pack(web/'index.pck', project/'data/web/ui_import_profile.json', release_scope_root=ROOT)
    write(out/'web-import-profile-pack.json', pack_profile)
    memory_receipt = pack_memory.apply(web/'index.js')
    write(out/'web-pack-memory.json', memory_receipt)
    html=(web/'index.html').read_text(); (out/'standard-exported-index.html').write_text(html)
    assert (out/'production-head.html').read_text() in html
    needle='const engine = new Engine(GODOT_CONFIG);'; assert html.count(needle)==1
    if silent:
        html=html.replace(needle, 'GODOT_CONFIG.args = [...(GODOT_CONFIG.args || []), "--audio-driver", "Dummy"];\n'+needle, 1)
        manifest['runtime_audio_override']='Dummy requested for silent visual QA; no audio acceptance'
        write(out/'manifest.json', manifest)
    scalar=(ROOT/'tools/qa/memory_scalar_helper.js').read_text()
    # The watchdog is QA-only and never inspects a browser tab/process itself.
    watchdog='''
      (() => {
        const q = new URLSearchParams(location.search);
        if (!['127.0.0.1','localhost','[::1]'].includes(location.hostname) || !q.get('qa_token')) return;
        const until = performance.now() + 30 * 60 * 1000;
        async function check() {
          if (performance.now() > until) return;
          try {
            const r = await fetch(new URL('qa-stop?token=' + encodeURIComponent(q.get('qa_token')), location.href), {cache:'no-store'});
            const s = await r.json();
            if (s.stop) { engine.requestQuit(); window.__wwQAStopped = s; return; }
          } catch (_) {}
          setTimeout(check, 3000);
        }
        setTimeout(check, 3000);
      })();
'''
    build_metadata={'source_fingerprint':manifest['source_fingerprint'],
        'production_head_sha256':manifest['production_head_sha256'],
        'pack_sha256':sha(web/'index.pck'),'wasm_sha256':sha(web/'index.wasm'),
        'engine_js_sha256':sha(web/'index.js'), 'runtime_audio_driver':'Dummy' if silent else 'WebAudio',
        'qa_auth_isolation':'offline_visual_qa'}
    if 'hero_candidate' in manifest:
        build_metadata['hero_candidate'] = manifest['hero_candidate']
    if 'hero_shape' in manifest:
        build_metadata['hero_shape'] = manifest['hero_shape']
    if 'hero_motion' in manifest:
        build_metadata['hero_motion'] = manifest['hero_motion']
    if 'runner_color_review' in manifest:
        build_metadata['runner_color_review'] = manifest['runner_color_review']
    if 'founder_candidate' in manifest:
        build_metadata['founder_candidate'] = manifest['founder_candidate']
    html=html.replace(needle,needle+'\nwindow.__wwQABuild = '+json.dumps(build_metadata)+';\n'+scalar+watchdog,1)
    html, isolation = offline.install(html)
    if 'hero_candidate' in manifest:
        controls = out/'hero-review-controls.html'
        assert sha(controls) == manifest['hero_candidate']['controls_sha256'], 'Prepared candidate controls changed'
        assert html.count('</body>') == 1
        html = html.replace('</body>', controls.read_text()+'\n</body>', 1)
    if 'hero_shape' in manifest:
        assert html.count('</body>') == 1
        html = html.replace('</body>', (out/'shape-review-controls.html').read_text()+'\n</body>', 1)
    if 'hero_motion' in manifest:
        assert html.count('</body>') == 1
        html = html.replace('</body>', (out/'motion-review-controls.html').read_text()+'\n</body>', 1)
    write(out/'qa-auth-isolation.json', isolation)
    manifest['qa_auth_isolation'] = isolation
    write(out/'manifest.json', manifest)
    (web/'index.html').write_text(html)
    (out/'qa-stop.json').write_text('{"stop": false}\n')
    (web/'qa-stop').symlink_to(out/'qa-stop.json')
    for pattern in ['share.png','manifest.webmanifest','icon-*.png','favicon-*','favicon.ico','apple-touch-icon.png','loader-*-v3.webp']:
        for p in (ROOT/'web').glob(pattern): shutil.copy2(p,web/p.name)
    (web/'control.html').write_text('<!doctype html><title>Waddle QA blank control</title><p>Blank control. No game runtime.</p>')
    assert sha(serial_import_path)==manifest['serial_import_tool_sha256'], 'Serial import tool changed during build'
    write(out/'build.json',{'built_utc':now(),'source_fingerprint':manifest['source_fingerprint'],
        'engine':engine, 'import_observation':manifest['import_observation'],
        **({'import_cache_reuse':manifest['import_cache_reuse']} if 'import_cache_reuse' in manifest else {}),
        'production_head_unchanged':False,'production_head_input_preserved':True,
        'qa_auth_isolation':'offline_visual_qa',
        'production_exclusions_and_script_mode_preserved':True,
        'web_import_profile':pack_profile,
        'web_pack_memory':memory_receipt,
        'serial_import':manifest['serial_import'],
        'files':{p.name:{'bytes':p.stat().st_size,'sha256':sha(p)} for p in sorted(web.iterdir()) if p.is_file() and p.name!='qa-stop'},
        **({'founder_candidate':manifest['founder_candidate']} if 'founder_candidate' in manifest else {}),
        'no_final_browser_acceptance':True,'audio':'Dummy for silent visual QA' if silent else 'No Dummy runtime arguments; normal WebAudio, mute site through browser UI'})
    print(json.dumps({'built':str(out),'pack_bytes':(web/'index.pck').stat().st_size}))

def serve(out,port):
    manifest=json.loads((out/'manifest.json').read_text())
    class Handler(SimpleHTTPRequestHandler):
        def end_headers(self):
            self.send_header('Cross-Origin-Opener-Policy','same-origin')
            self.send_header('Cross-Origin-Embedder-Policy','require-corp')
            self.send_header('Cross-Origin-Resource-Policy','cross-origin')
            self.send_header('Cache-Control','no-store')
            super().end_headers()
        def do_GET(self):
            from urllib.parse import urlsplit,parse_qs
            u=urlsplit(self.path)
            if u.path=='/qa-stop':
                if parse_qs(u.query).get('token') != [manifest['qa_token']]:
                    self.send_error(403);return
                data=(out/'qa-stop.json').read_bytes() if (out/'qa-stop.json').exists() else b'{"stop":false}'
                self.send_response(200);self.send_header('Content-Type','application/json');self.send_header('Content-Length',str(len(data)));self.end_headers();self.wfile.write(data);return
            return super().do_GET()
        def log_message(self,fmt,*args): pass
    url=f'http://127.0.0.1:{port}/index.html?qa_token={manifest["qa_token"]}&qa_route=main_menu'
    write(out/'server.json',{'url':url,'blank':f'http://127.0.0.1:{port}/control.html','port':port})
    print(url,flush=True)
    ThreadingHTTPServer(('127.0.0.1',port),functools.partial(Handler,directory=str(out/'web'))).serve_forever()

if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__); p.add_argument('mode',choices=['prepare','build','serve']);p.add_argument('out',type=Path);p.add_argument('--godot',default=GODOT);p.add_argument('--port',type=int,default=54616)
    p.add_argument('--silent', action='store_true', help='Use Dummy audio in visual-only QA export')
    p.add_argument('--reuse-imports-from', type=Path, help='Build: use verified retained imports for UI-only edits; mismatches use fresh import')
    p.add_argument('--hero-candidate-runtime', action='store_true', help='Prepare isolated canonical authored fixture with actual runtime material; not a shipping gallery export')
    p.add_argument('--hero-shape-package', type=Path, help='Prepare isolated unrigged rear-shape or rear-surface package; imported material retained, animation/front review pending')
    p.add_argument('--hero-motion-package', type=Path, help='Prepare isolated rear motion candidate with actual imported skeleton, waddle/jump/slide clips and accepted material maps')
    p.add_argument('--runner-color-review', action='store_true', help='Opt in to unpromoted DAY lighting/ice/water recipe; requires --hero-motion-package and never supplies shipping gallery evidence')
    p.add_argument('--founder-candidate', action='store_true', help='Isolated actual-runtime Founder appearance candidate; never shipping gallery evidence')
    a=p.parse_args();out=a.out.resolve()
    if a.mode in ('prepare','build'):
        import runpy as _batch_runpy
        _batch_runpy.run_path(str(Path(__file__).resolve().parents[1] / 'storage/build_batch.py'))['guarded_cli'](out, 'qa')
    if a.mode=='prepare':prepare(out,a.hero_candidate_runtime,a.hero_shape_package,a.hero_motion_package,a.runner_color_review,a.founder_candidate)
    elif a.mode=='build':build(out,a.godot,a.silent,a.reuse_imports_from)
    else:serve(out,a.port)
