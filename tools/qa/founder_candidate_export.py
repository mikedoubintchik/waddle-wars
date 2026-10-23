"""Source-bound, candidate-only Founder presentation package; no engine/browser work."""
from __future__ import annotations
import hashlib
import json
from pathlib import Path
import re
import shutil

BINDING = 'art_src/commerce/founder_candidate_v1.json'
TRAIL = 'art_src/commerce/trail_founder_particle_game_v1.webp'
IMPORTER = 'assets/art/characters/runner_penguin_v1.glb.import'
SCRIPTS = ('tools/qa/founder_candidate.gd', 'tools/qa/founder_candidate_preview.gd', 'tools/qa/founder_candidate_browser.gd')
REQUIRED = {SCRIPTS[0], TRAIL, 'assets/art/characters/runner_penguin_v1.glb',
    'scripts/characters/reviewed_runner_penguin.gd', 'scripts/characters/reviewed_penguin_gait.gd',
    'scripts/characters/penguin_visual.gd', 'scripts/characters/penguin_apparel.gd',
    'scripts/characters/trail_effect.gd', 'scripts/runner/runner_player.gd', 'scripts/runner/runner_game.gd'}

def sha(path): return hashlib.sha256(Path(path).read_bytes()).hexdigest()
def require(value, message):
    if not value: raise ValueError(message)
def safe(path):
    require(isinstance(path, str) and bool(path), 'Unsafe Founder source path')
    p = Path(path)
    require(not p.is_absolute() and '..' not in p.parts and '\\' not in path, 'Unsafe Founder source path')
    return p

def import_policy(path):
    """Read effective Godot importer values, excluding generated cache identity."""
    sections = {}; section = None; pending = None; value_lines = []
    for raw in Path(path).read_text().splitlines():
        line = raw.strip()
        if not line or line.startswith(';'): continue
        if pending is None and line.startswith('[') and line.endswith(']'):
            section = line[1:-1]; sections.setdefault(section, {}); continue
        if pending is None:
            require(section is not None and '=' in line, 'Malformed Founder importer')
            pending, value = line.split('=', 1); value_lines = [value]
        else: value_lines.append(line)
        try: parsed = json.loads('\n'.join(value_lines))
        except json.JSONDecodeError: continue
        require(pending not in sections[section], 'Duplicate Founder importer setting: '+pending)
        sections[section][pending] = parsed; pending = None
    require(pending is None, 'Incomplete Founder importer setting')
    require(all(k in sections for k in ['remap','deps','params']), 'Incomplete Founder importer policy')
    normalized = {'remap':{k:sections['remap'].get(k) for k in ['importer','importer_version','type']},
        'deps':{'source_file':sections['deps'].get('source_file')},'params':sections['params']}
    require(normalized['remap'] == {'importer':'scene','importer_version':1,'type':'PackedScene'} and
        normalized['deps']['source_file'] == 'res://assets/art/characters/runner_penguin_v1.glb', 'Unexpected Founder importer identity')
    require(normalized['params'] and 'import_script/path' in normalized['params'], 'Missing Founder importer params')
    return normalized

def policy_digest(policy):
    return hashlib.sha256(json.dumps(policy, sort_keys=True, separators=(',',':')).encode()).hexdigest()

def verify_import_policy(root, binding):
    receipt = binding.get('import_policy', {})
    require(receipt.get('path') == IMPORTER and isinstance(receipt.get('normalized'), dict), 'Missing Founder import policy binding')
    require(policy_digest(receipt['normalized']) == receipt.get('sha256'), 'Founder import policy digest differs')
    require(import_policy(Path(root)/IMPORTER) == receipt['normalized'], 'Founder effective importer policy changed')
    target = receipt['normalized']['params']['import_script/path']
    require(isinstance(target,str) and target.startswith('res://') and target[6:] in binding['source_sha256'], 'Founder import script must be source-bound')

def validate_source(root):
    root = Path(root)
    binding = json.loads((root/BINDING).read_text())
    require(binding.get('schema') == 1 and binding.get('id') == 'founder_candidate_v1', 'Unknown Founder binding')
    require(binding.get('candidate_only') is True and binding.get('production_ready') is False, 'Founder must remain candidate-only')
    require(binding.get('appearance_id') == 'founder_v1', 'Wrong Founder appearance')
    require(binding.get('semantic_ids') == {'body':'body_founder','scarf':'scarf_founder','trail':'trail_founder'}, 'Wrong Founder semantic IDs')
    require(binding.get('recipe_ids') == {'species':'emperor','scarf':'scarf_red','trail':'trail_aurora'}, 'Wrong Founder geometry recipe IDs')
    sources = binding.get('source_sha256', {})
    require(isinstance(sources, dict) and REQUIRED <= set(sources), 'Incomplete Founder source binding')
    for relative, expected in sources.items():
        path = root/safe(relative)
        require(isinstance(expected, str) and re.fullmatch(r'[a-f0-9]{64}', expected), 'Malformed Founder hash')
        require(path.is_file() and sha(path) == expected, 'Founder source changed: '+relative)
    require(binding.get('trail', {}).get('source') == TRAIL and binding['trail'].get('sha256') == sources[TRAIL], 'Founder trail binding differs')
    verify_import_policy(root, binding)
    for relative in SCRIPTS: require((root/relative).is_file(), 'Missing Founder host: '+relative)
    return binding

def install(root, project):
    root, project = Path(root), Path(project)
    binding = validate_source(root)
    config = project/'project.godot'
    text = config.read_text()
    require('ChromeReferenceQA="*res://_qa_local/chrome_reference_bridge.gd"' in text and 'route_token="' in text and 'waddle-chrome-reference-' in text, 'Founder requires isolated reference export')
    require('FounderCandidateQA=' not in text, 'Founder already installed')
    for relative, expected in binding['source_sha256'].items():
        if relative.startswith(('scripts/', 'assets/', 'data/', 'scenes/')):
            require((project/relative).is_file() and sha(project/relative) == expected, 'Prepared Founder runtime differs: '+relative)
    verify_import_policy(project, binding)
    for relative in SCRIPTS:
        target = project/relative
        require(not target.exists(), 'Candidate destination already exists: '+relative)
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(root/relative, target)
    package = project/'qa_founder'; package.mkdir()
    shutil.copy2(root/BINDING, package/'founder_candidate_v1.json')
    shutil.copy2(root/TRAIL, package/'trail_founder_particle_game_v1.webp')
    # Import policy matches Aurora's transparent lossless mipmapped particle.
    importer = '[remap]\nimporter="texture"\ntype="CompressedTexture2D"\n\n[deps]\nsource_file="res://qa_founder/trail_founder_particle_game_v1.webp"\n\n[params]\ncompress/mode=0\nmipmaps/generate=true\nprocess/fix_alpha_border=true\nprocess/premult_alpha=false\nprocess/size_limit=0\ndetect_3d/compress_to=1\n'
    (package/'trail_founder_particle_game_v1.webp.import').write_text(importer)
    config.write_text(text.replace('[qa]', 'FounderCandidateQA="*res://tools/qa/founder_candidate_browser.gd"\n\n[qa]', 1).replace('[qa]', '[qa]\nfounder_candidate_enabled=true', 1))
    preset = project/'export_presets.cfg'; old = preset.read_text()
    require('_qa_local/*.js"' in old, 'QA include filter missing')
    preset.write_text(old.replace('_qa_local/*.js"', '_qa_local/*.js,qa_founder/*.json"', 1))
    files = {p:sha(project/p) for p in (*SCRIPTS, 'qa_founder/founder_candidate_v1.json', 'qa_founder/trail_founder_particle_game_v1.webp')}
    return {'id':'founder_candidate_v1','candidate_only':True,'gallery_eligible':False,'production_ready':False,
        'human_motion_approval':False,'front_catch_fidelity':'unresolved','physical_phone_evidence':False,
        'binding':binding,'binding_sha256':sha(root/BINDING),'files':files,
        'source_host_sha256':{p:sha(root/p) for p in SCRIPTS},
        'source_fingerprint':hashlib.sha256(json.dumps(binding['source_sha256'],sort_keys=True).encode()).hexdigest(),
        'import_policy':{'compress/mode':0,'mipmaps/generate':True,'process/fix_alpha_border':True,'process/premult_alpha':False,'process/size_limit':0,'detect_3d/compress_to':1}}

def verify_prepared(project, receipt):
    project = Path(project)
    require(receipt.get('id') == 'founder_candidate_v1' and receipt.get('candidate_only') is True and receipt.get('gallery_eligible') is False and receipt.get('production_ready') is False and receipt.get('human_motion_approval') is False, 'Founder candidate exclusion changed')
    require(set(receipt.get('files', {})) == set(SCRIPTS) | {'qa_founder/founder_candidate_v1.json', 'qa_founder/trail_founder_particle_game_v1.webp'}, 'Incomplete Founder prepared file binding')
    for relative, expected in receipt['files'].items():
        require(sha(project/safe(relative)) == expected, 'Prepared Founder file changed: '+relative)
    require(json.loads((project/'qa_founder/founder_candidate_v1.json').read_text()) == receipt['binding'], 'Founder prepared binding differs')
    require(receipt['files']['qa_founder/founder_candidate_v1.json'] == receipt['binding_sha256'], 'Founder binding hash differs')
    for relative, expected in receipt['binding']['source_sha256'].items():
        safe(relative)
        if relative.startswith(('scripts/', 'assets/', 'data/', 'scenes/')):
            require(sha(project/relative) == expected, 'Prepared Founder runtime changed: '+relative)
    require(sha(project/SCRIPTS[0]) == receipt['binding']['source_sha256'][SCRIPTS[0]], 'Founder helper differs from binding')
    verify_import_policy(project, receipt['binding'])
    importer = (project/'qa_founder/trail_founder_particle_game_v1.webp.import').read_text()
    for key, expected in receipt['import_policy'].items():
        value = str(expected).lower() if isinstance(expected, bool) else str(expected)
        require(re.findall(r'^'+re.escape(key)+r'=(.+)$', importer, re.M) == [value], 'Founder particle import policy changed: '+key)
    return True
