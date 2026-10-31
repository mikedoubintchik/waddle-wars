#!/usr/bin/env python3
"""Update the selected unmodified Pocock skills; explicit, repo-local, fail on drift."""
import argparse, hashlib, json, shutil, subprocess, tempfile, urllib.request
from pathlib import Path

REPO = 'mattpocock/skills'
SKILLS = {
    'diagnosing-bugs': 'skills/engineering/diagnosing-bugs',
    'tdd': 'skills/engineering/tdd',
    'handoff': 'skills/productivity/handoff',
    'grill-me': 'skills/productivity/grill-me',
    'grilling': 'skills/productivity/grilling',
    'codebase-design': 'skills/engineering/codebase-design',
}
ROOTS = [Path('/Users/ninja/Fun/waddle-wars'), Path('/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars')]
HERE = Path(__file__).resolve().parent
MANIFEST = HERE / 'upstream-skills.json'
INSTALLER = Path('/Users/ninja/.codex/skills/.system/skill-installer/scripts/install-skill-from-github.py')

def api(path):
    with urllib.request.urlopen('https://api.github.com/repos/' + REPO + '/' + path) as response:
        return json.load(response)

def inventory(root):
    return {str(p.relative_to(root)): hashlib.sha256(p.read_bytes()).hexdigest()
            for name in SKILLS for p in sorted((root / name).rglob('*')) if p.is_file()}

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--ref', required=True, help='Commit SHA or main; resolves to immutable SHA before download')
    parser.add_argument('--apply', action='store_true', help='Replace verified unmodified installed copies')
    args = parser.parse_args()
    old = json.loads(MANIFEST.read_text())
    for root in ROOTS:
        if inventory(root / '.agents/skills') != old['files']:
            raise SystemExit('Local skill changes found at ' + str(root) + '; inspect before updating.')
    revision = api('commits/' + args.ref)['sha']
    with tempfile.TemporaryDirectory(prefix='ww-pocock-update-') as temporary:
        stage = Path(temporary)
        subprocess.run(['python3', str(INSTALLER), '--repo', REPO, '--ref', revision,
                        '--path', *SKILLS.values(), '--dest', str(stage)], check=True)
        tree = {entry['path']: entry['sha'] for entry in api('git/trees/' + revision + '?recursive=1')['tree']
                if entry['type'] == 'blob'}
        for name, upstream in SKILLS.items():
            expected = {path[len(upstream)+1:] for path in tree if path.startswith(upstream + '/')}
            actual = {str(p.relative_to(stage / name)) for p in (stage / name).rglob('*') if p.is_file()}
            if actual != expected:
                raise SystemExit('Upstream membership mismatch: ' + name)
            for rel in actual:
                data = (stage / name / rel).read_bytes()
                digest = hashlib.sha1(b'blob ' + str(len(data)).encode() + b'\0' + data).hexdigest()
                if digest != tree[upstream + '/' + rel]:
                    raise SystemExit('Upstream byte mismatch: ' + name + '/' + rel)
        new_files = inventory(stage)
        changed = [path for path in set(old['files']) | set(new_files)
                   if old['files'].get(path) != new_files.get(path)]
        print(json.dumps({'from': old['revision'], 'to': revision, 'changed_files': sorted(changed), 'apply': args.apply}, indent=2))
        if not args.apply:
            return
        license_bytes = urllib.request.urlopen('https://raw.githubusercontent.com/' + REPO + '/' + revision + '/LICENSE').read()
        for root in ROOTS:
            for name in SKILLS:
                target = root / '.agents/skills' / name
                shutil.rmtree(target)
                shutil.copytree(stage / name, target)
            (root / '.agents/skills/LICENSE.pocock').write_bytes(license_bytes)
            if inventory(root / '.agents/skills') != new_files:
                raise SystemExit('Installed verification failed at ' + str(root))
        MANIFEST.write_text(json.dumps({**old, 'revision': revision, 'files': new_files}, indent=2) + '\n')

if __name__ == '__main__':
    main()
