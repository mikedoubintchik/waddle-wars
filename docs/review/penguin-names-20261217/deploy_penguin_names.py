#!/usr/bin/env python3
"""Build, verify, and deploy scoped guest penguin-name update onto live Worker."""

import argparse
import copy
import datetime
import email
import email.policy
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
import uuid

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
ACCOUNT = '592217b354c4f0813d17c0818429ef93'
WORKER = 'waddle-wars-leaderboard'
API = f'https://api.cloudflare.com/client/v4/accounts/{ACCOUNT}'
EXPECTED_LIVE_VERSION = '1fd56959-0179-43ba-a8d7-ddbb79bb5444'
EXPECTED_LIVE_SHA256 = '8c1fcc4861dfe4c2e9c6877bbf51b54e52d1e67df696ddab3a60ad8612f575fa'
EXPECTED_BINDINGS = {
    'ACCOUNT_DELETION_LIMITER',
    'CLERK_ISSUER',
    'CLERK_SECRET_KEY',
    'COMMERCE_AUTH_LIMITER',
    'DB',
    'GUEST_RATE_LIMITER',
    'NATIVE_ACCOUNTS_ENABLED',
    'NATIVE_CLERK_ISSUER',
    'NATIVE_CLERK_SECRET_KEY',
}
CACHED_MINIFLARE_MODULES = '/Users/ninja/.npm/_npx/32026684e21afda6/node_modules'

sys.path.insert(0, str(ROOT / 'tools/analytics'))
from collect_live import cloudflare_token


def require(cond, msg):
    if not cond:
        raise RuntimeError(msg)


def sha(data):
    if not isinstance(data, bytes):
        data = json.dumps(data, sort_keys=True, separators=(',', ':')).encode('utf-8')
    return hashlib.sha256(data).hexdigest()


def stamp():
    return datetime.datetime.now(datetime.timezone.utc).isoformat()


def write_json(path, obj):
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open('w') as f:
        json.dump(obj, f, indent=2)
        f.write('\n')
        f.flush()
        os.fsync(f.fileno())


def replace_once(text, old, new, label):
    count = text.count(old)
    require(count == 1, f'Expected 1 occurrence for {label}, found {count}')
    return text.replace(old, new, 1)


class CFClient:
    def __init__(self, token):
        self.token = token

    def raw(self, path, method='GET', payload=None, ctype='application/json'):
        if isinstance(payload, (dict, list)):
            payload = json.dumps(payload).encode('utf-8')
        req = urllib.request.Request(
            API + path,
            data=payload,
            method=method,
            headers={
                'Authorization': f'Bearer {self.token}',
                'Content-Type': ctype,
                'User-Agent': 'Mozilla/5.0',
            },
        )
        with urllib.request.urlopen(req, timeout=60) as r:
            return r.read(), r.headers.get('Content-Type', '')

    def api(self, path, method='GET', payload=None, ctype='application/json'):
        raw, _ = self.raw(path, method, payload, ctype)
        parsed = json.loads(raw)
        require(parsed.get('success') is True, f'Cloudflare API failure on {path}')
        return parsed['result']

    def worker(self, suffix):
        return self.api(f'/workers/scripts/{WORKER}{suffix}')

    def modules(self):
        body, ctype = self.raw(f'/workers/scripts/{WORKER}/content/v2')
        msg = email.message_from_bytes(
            f'Content-Type: {ctype}\r\nMIME-Version: 1.0\r\n\r\n'.encode('utf-8') + body,
            policy=email.policy.default,
        )
        require(msg.is_multipart(), 'Expected multipart Worker modules')
        return {
            (p.get_filename() or p.get_param('name', header='content-disposition')): p.get_payload(decode=True)
            for p in msg.iter_parts()
        }


def active_version(client):
    dep = client.worker('/deployments')
    rows = dep.get('deployments', []) if isinstance(dep, dict) else dep
    require(rows and len(rows[0]['versions']) == 1 and rows[0]['versions'][0]['percentage'] == 100,
            'Split or missing deployment')
    ver = rows[0]['versions'][0]['version_id']
    vers = client.worker('/versions')
    items = vers.get('items', vers.get('versions', [])) if isinstance(vers, dict) else vers
    require(items and items[0]['id'] == ver, 'Unpublished latest version; inheritance unsafe')
    return ver


def snapshot(client):
    s = client.worker('/settings')
    s['bindings'] = sorted(s['bindings'], key=lambda b: b['name'])
    schedules = client.worker('/schedules')
    return {
        'version': active_version(client),
        'settings_sha256': sha(s),
        'schedules_sha256': sha(schedules),
    }, s


def build_metadata(settings):
    meta = {}
    for key in ('compatibility_date', 'compatibility_flags', 'logpush', 'observability'):
        if settings.get(key) is not None:
            meta[key] = copy.deepcopy(settings[key])
    bindings = []
    for b in settings.get('bindings', []):
        if b.get('type') == 'secret_text':
            continue
        bindings.append(copy.deepcopy(b))
    meta.update(
        main_module='worker.js',
        keep_bindings=['secret_text'],
        bindings=bindings,
    )
    return meta


def build_guest_iife():
    guest = (ROOT / 'leaderboard/src/guest_leaderboard.mjs').read_text()
    import_line = "import { CommerceError, sha256 } from './commerce_providers.mjs';"
    guest_body = replace_once(guest, import_line, '', 'guest import line')
    require(re.search(r'^import\b', guest_body, re.M) is None, 'Guest module gained unreviewed dependencies')
    names = ['registerGuest', 'guestScoreIdentity', 'deleteGuest']
    require(re.findall(r'^export async function (\w+)', guest_body, re.M) == names,
            'Unexpected guest module exports')
    guest_body = guest_body.replace('export async function ', 'async function ')
    return (
        'var { registerGuest, guestScoreIdentity, deleteGuest } = /* @__PURE__ */ (() => {\n'
        + guest_body
        + '\nreturn { registerGuest, guestScoreIdentity, deleteGuest };\n})();'
    )


def patch_live_worker(live_src):
    src = live_src.replace('\r\n', '\n')
    src = src.removesuffix('//# sourceMappingURL=worker.js.map\n').removesuffix('//# sourceMappingURL=worker.js.map')

    start_marker = 'var { registerGuest, guestScoreIdentity, deleteGuest } = /* @__PURE__ */ (() => {'
    end_marker = '  return { registerGuest: registerGuest2, guestScoreIdentity: guestScoreIdentity2, deleteGuest: deleteGuest2 };\n})();'
    start = src.index(start_marker)
    end = src.index(end_marker, start) + len(end_marker)
    old_block = src[start:end]
    new_block = build_guest_iife()
    patched = replace_once(src, old_block, new_block, 'guest IIFE block')

    restored = replace_once(patched, new_block, old_block, 'inverse guest IIFE block')
    require(restored == src, 'Unapproved edit outside guest IIFE block')
    for forbidden in ['handleCommerce', 'commerce_purchases', 'COMMERCE_APPLE_SALES_ENABLED', 'reconcileRevenueCat']:
        require(forbidden not in patched, f'Forbidden unreleased reference leaked: {forbidden}')
    return patched


def build_and_verify(live_bytes, runtime_receipt_path):
    patched_src = patch_live_worker(live_bytes.decode('utf-8'))
    tmp_dir = Path(tempfile.mkdtemp(prefix='ww-penguin-names-'))
    try:
        patched_file = tmp_dir / 'worker_patched.js'
        bundle = tmp_dir / 'worker.js'
        patched_file.write_text(patched_src)
        subprocess.run([
            str(ROOT / 'leaderboard/node_modules/.bin/esbuild'),
            str(patched_file),
            '--bundle', '--format=esm', '--platform=browser', '--target=es2022',
            '--keep-names', '--sourcemap=external', '--sources-content=true',
            f'--outfile={bundle}',
        ], cwd=ROOT, check=True)
        subprocess.run(['node', '--check', str(bundle)], check=True)
        subprocess.run([
            'node',
            str(ROOT / 'tools/release/verify_guest_leaderboard_runtime.mjs'),
            str(runtime_receipt_path),
            CACHED_MINIFLARE_MODULES,
            str(bundle),
        ], cwd=ROOT, check=True)
        script_bytes = bundle.read_bytes()
        map_bytes = bundle.with_suffix('.js.map').read_bytes()
        return script_bytes, map_bytes
    finally:
        shutil.rmtree(tmp_dir, ignore_errors=True)


def public_checks():
    base = 'https://waddle-wars-leaderboard.ninjaconsultingllc.workers.dev'

    def fetch_url(full_url):
        req = urllib.request.Request(
            full_url,
            headers={'User-Agent': 'Mozilla/5.0', 'Origin': 'https://play.waddlewars.io'},
        )
        try:
            resp = urllib.request.urlopen(req, timeout=15)
        except urllib.error.HTTPError as err:
            resp = err
        with resp:
            return resp.code, {k.lower(): v for k, v in resp.headers.items()}, resp.read()

    code, _, data = fetch_url(base + '/api/health')
    health = {'status': code, 'passed': code == 200 and json.loads(data).get('ok') is True}
    code2, hdrs2, data2 = fetch_url(base + '/api/leaderboard?mode=runner&course=runner&limit=50')
    parsed2 = json.loads(data2) if code2 == 200 else {}
    board = {
        'status': code2,
        'cache_control': hdrs2.get('cache-control', ''),
        'entry_count': len(parsed2.get('entries', [])),
        'passed': code2 == 200 and isinstance(parsed2.get('entries'), list),
    }
    return {'health': health, 'leaderboard_runner': board}


def ensure_clean_pushed_scoped_git():
    scoped = [
        'leaderboard/src/guest_leaderboard.mjs',
        'tests/guest_leaderboard.test.mjs',
        'tools/release/verify_guest_leaderboard_runtime.mjs',
        'tools/release/test_prepare_guest_leaderboard_release.py',
        'tools/release/backfill_penguin_names.py',
    ]
    st = subprocess.run(['git', 'status', '--porcelain', '--', *scoped], cwd=ROOT, capture_output=True, text=True, check=True)
    require(st.stdout.strip() == '', f'Scoped files have uncommitted changes:\n{st.stdout}')
    head = subprocess.run(['git', 'rev-parse', 'HEAD'], cwd=ROOT, capture_output=True, text=True, check=True).stdout.strip()
    remote = subprocess.run(['git', 'rev-parse', 'origin/main'], cwd=ROOT, capture_output=True, text=True, check=True).stdout.strip()
    require(head == remote, f'HEAD ({head}) is not pushed to origin/main ({remote})')
    return head


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--prepare-only', action='store_true')
    parser.add_argument('--deploy', action='store_true')
    args = parser.parse_args()
    require(args.prepare_only != args.deploy, 'Specify exactly one of --prepare-only or --deploy')

    client = CFClient(cloudflare_token())
    before, settings = snapshot(client)
    require(before['version'] == EXPECTED_LIVE_VERSION, f'Unexpected live version: {before["version"]}')
    require({b['name'] for b in settings['bindings']} == EXPECTED_BINDINGS, 'Unexpected live bindings')
    modules = client.modules()
    require(set(modules) == {'worker.js', 'worker.js.map'}, f'Unexpected live modules: {set(modules)}')
    require(sha(modules['worker.js']) == EXPECTED_LIVE_SHA256, 'Unexpected live worker.js sha256')

    runtime_receipt = HERE / 'runtime-candidate.json'
    script_bytes, map_bytes = build_and_verify(modules['worker.js'], runtime_receipt)
    bundle_sha = sha(script_bytes)

    if args.prepare_only:
        print(json.dumps({
            'status': 'prepared_and_verified',
            'baseline_version': before['version'],
            'baseline_sha256': EXPECTED_LIVE_SHA256,
            'candidate_bundle_sha256': bundle_sha,
            'runtime_receipt': str(runtime_receipt),
        }, indent=2))
        return

    head_sha = ensure_clean_pushed_scoped_git()
    meta = build_metadata(settings)
    deploy_receipt = HERE / 'deploy-receipt.json'
    record = {
        'status': 'publication_started',
        'requested_utc': stamp(),
        'git_commit': head_sha,
        'rollback_version_id': before['version'],
        'before': before,
        'guest_source_sha256': sha((ROOT / 'leaderboard/src/guest_leaderboard.mjs').read_bytes()),
        'bundle_sha256': bundle_sha,
        'runtime_receipt': str(runtime_receipt.relative_to(ROOT)),
    }
    write_json(deploy_receipt, record)

    parts = [
        ('metadata', 'application/json', json.dumps(meta).encode('utf-8')),
        ('worker.js', 'application/javascript+module', script_bytes),
        ('worker.js.map', 'application/source-map', map_bytes),
    ]
    boundary = 'ww-lb-' + uuid.uuid4().hex
    payload = b''.join(
        f'--{boundary}\r\nContent-Disposition: form-data; name="{n}"; filename="{n}"\r\nContent-Type: {k}\r\n\r\n'.encode('utf-8')
        + v + b'\r\n'
        for n, k, v in parts
    ) + f'--{boundary}--\r\n'.encode('utf-8')

    client.api(f'/workers/scripts/{WORKER}?bindings_inherit=strict', 'PUT', payload, f'multipart/form-data; boundary={boundary}')
    after, after_settings = snapshot(client)
    live = client.modules()
    require(after['version'] != before['version'], 'Version did not advance')
    normalized_after_settings = dict(after_settings, annotations=settings.get('annotations', {}))
    require(sha(normalized_after_settings) == before['settings_sha256'], 'Functional settings/bindings drifted across upload')
    require(after['schedules_sha256'] == before['schedules_sha256'], 'Schedules drifted across upload')
    require(live['worker.js'] == script_bytes, 'Uploaded worker.js readback differs')

    checks = {}
    for pause in (0, 5, 10):
        if pause:
            time.sleep(pause)
        checks = public_checks()
        if all(c['passed'] for c in checks.values()):
            break
    require(all(c['passed'] for c in checks.values()), f'Public probes failed: {checks}')
    record.update(
        status='deployed_read_verified',
        version_id=after['version'],
        after=after,
        public_checks=checks,
        bindings_preserved=[b['name'] for b in after_settings['bindings']],
        checked_utc=stamp(),
    )
    write_json(deploy_receipt, record)
    print(json.dumps({
        'status': record['status'],
        'version_id': record['version_id'],
        'rollback_version_id': record['rollback_version_id'],
        'bundle_sha256': record['bundle_sha256'],
        'public_checks': checks,
    }, indent=2))


if __name__ == '__main__':
    main()
