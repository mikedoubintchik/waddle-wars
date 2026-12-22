"""Deploy visual weekly Penguin Club digest Worker + badge PNGs from a clean worktree, preserving live bindings/secrets/crons."""

import json
import os
from pathlib import Path
import runpy
import shutil
import sqlite3
import subprocess
import sys
import time
import urllib.error
import urllib.request
import uuid

HERE = Path(__file__).resolve().parent
MAIN_ROOT = HERE.parents[2]
SOURCE_ROOT = Path(os.environ.get('WW_DEPLOY_SOURCE_ROOT', str(MAIN_ROOT))).resolve()
OUTPUT = MAIN_ROOT / 'build/web-worker'
PRIOR_RECEIPT = MAIN_ROOT / 'docs/review/growth-web-seo-20261222/production-receipt.json'
NEWSLETTER_DEPLOY = runpy.run_path(str(MAIN_ROOT / 'docs/review/newsletter-in-game-20261207/deploy_web_worker.py'))
BACKEND = NEWSLETTER_DEPLOY['BACKEND']
require = BACKEND['require']
sha = BACKEND['sha']
receipt = HERE / 'production-receipt.json'
WRANGLER = MAIN_ROOT / 'leaderboard/node_modules/.bin/wrangler'
ESBUILD = MAIN_ROOT / 'leaderboard/node_modules/.bin/esbuild'
CONFIG = SOURCE_ROOT / 'web-host/wrangler.toml'

ANALYTICS_MIGRATIONS = [
    '0001_analytics.sql',
    '0002_analytics_surface.sql',
    '0003_analytics_required.sql',
    '0004_analytics_referral.sql',
    '0007_analytics_country.sql',
]


def analytics_schema(client):
    rows = client.query(
        "SELECT type,name,tbl_name,sql FROM sqlite_master "
        "WHERE name LIKE 'analytics_%' OR tbl_name LIKE 'analytics_%'"
    )
    actual = BACKEND['normalized_schema'](rows)
    con = sqlite3.connect(':memory:')
    con.row_factory = sqlite3.Row
    try:
        for level, name in enumerate(ANALYTICS_MIGRATIONS, 1):
            con.executescript((SOURCE_ROOT / 'web-host/migrations' / name).read_text())
            expected = BACKEND['normalized_schema']([
                dict(r) for r in con.execute(
                    "SELECT type,name,tbl_name,sql FROM sqlite_master "
                    "WHERE name LIKE 'analytics_%' OR tbl_name LIKE 'analytics_%'"
                )
            ])
            if actual == expected:
                return level, sha(actual)
    finally:
        con.close()
    raise RuntimeError('Live analytics schema differs from migrations; inspect before deploy')


def read_snapshot(client, allowed_triggers):
    level, schema_hash = analytics_schema(client)
    x = client.worker('/settings')
    x['bindings'] = sorted(x['bindings'], key=lambda b: b['name'])
    require(len({b['name'] for b in x['bindings']}) == len(x['bindings']), 'Duplicate bindings')
    bindings = {b['name']: b for b in x['bindings']}
    require(bindings['ANALYTICS_ENABLED'] == {'name': 'ANALYTICS_ENABLED', 'type': 'plain_text', 'text': 'true'},
            'Collection flag not enabled')
    require(bindings['ANALYTICS_DB'].get('id') == BACKEND['DB'], 'Unexpected analytics DB')
    require(bindings['NEWSLETTER_DRIP_ENABLED'].get('type') == 'secret_text', 'Newsletter drip secret missing')
    require(bindings['NEWSLETTER_MAILING_ADDRESS'].get('type') == 'secret_text', 'Newsletter address secret missing')
    require(x.get('placement') == {} and x.get('tags') == [] and x.get('tail_consumers') == []
            and x.get('usage_model') == 'standard', 'Non-default settings need explicit preservation review')
    trig = (x.get('annotations') or {}).get('workers/triggered_by')
    require(trig in allowed_triggers and set(x.get('annotations') or {}) == {'workers/triggered_by'},
            f'Unexpected worker annotations: {x.get("annotations")}')
    stripped = dict(x, annotations={'workers/triggered_by': 'upload'})
    return {
        'version': BACKEND['version'](client),
        'settings_sha256': sha(x),
        'settings_normalized_sha256': sha(stripped),
        'schedules_sha256': sha(client.worker('/schedules')),
        'schema': level,
        'schema_sha256': schema_hash,
    }, x


def fetch_raw(url, method='GET', headers=None, data=None):
    req = urllib.request.Request(
        url,
        method=method,
        data=data,
        headers={'User-Agent': 'Mozilla/5.0', **(headers or {})},
    )
    try:
        resp = urllib.request.urlopen(req, timeout=15)
    except urllib.error.HTTPError as err:
        resp = err
    with resp:
        return resp.code, {k.lower(): v for k, v in resp.headers.items()}, resp.read()


def r2_upload_and_verify(env, static_assets):
    verified = {}
    tmp_dir = OUTPUT / 'r2-readback'
    tmp_dir.mkdir(parents=True, exist_ok=True)
    try:
        for rel_path, key, content_type in static_assets:
            src = SOURCE_ROOT / rel_path
            expected_bytes = src.read_bytes()
            expected_sha = sha(expected_bytes)
            subprocess.run(
                [str(WRANGLER), 'r2', 'object', 'put', f'waddle-wars-web/{key}',
                 '--remote', '--config', str(CONFIG), '--file', str(src),
                 '--content-type', content_type],
                cwd=SOURCE_ROOT, env=env, check=True, stdout=subprocess.DEVNULL,
            )
            rb_path = tmp_dir / key.replace('/', '_')
            subprocess.run(
                [str(WRANGLER), 'r2', 'object', 'get', f'waddle-wars-web/{key}',
                 '--remote', '--config', str(CONFIG), '--file', str(rb_path)],
                cwd=SOURCE_ROOT, env=env, check=True, stdout=subprocess.DEVNULL,
            )
            actual_sha = sha(rb_path.read_bytes())
            require(actual_sha == expected_sha, f'R2 SHA-256 readback mismatch for {key}')
            rb_path.unlink()
            verified[rel_path] = {'key': key, 'bytes': len(expected_bytes), 'sha256': actual_sha}
    finally:
        shutil.rmtree(tmp_dir, ignore_errors=True)
    return verified


def public_checks(static_verified):
    base = 'https://play.waddlewars.io'
    apex = 'https://waddlewars.io'
    checks = {}

    code, _, data = fetch_raw(base + '/api/health', headers={'Origin': base})
    checks['health'] = {'status': code, 'passed': code == 200 and json.loads(data).get('ok') is True}

    code, _, data = fetch_raw(apex + '/', headers={'Origin': apex})
    checks['apex_home'] = {'status': code, 'bytes': len(data), 'passed': code == 200 and len(data) > 0}

    for key, rel_path, url_path in [
        ('app_store_badge_png', 'web/email-app-store-badge.png', '/email-app-store-badge.png'),
        ('google_play_badge_png', 'web/email-google-play-badge.png', '/email-google-play-badge.png'),
    ]:
        code, hdrs, data = fetch_raw(apex + url_path)
        sha_match = sha(data) == static_verified[rel_path]['sha256']
        ct_ok = hdrs.get('content-type', '').startswith('image/png')
        checks[key] = {'status': code, 'content_type': hdrs.get('content-type'), 'sha_match': sha_match, 'passed': code == 200 and ct_ok and sha_match}

    code, hdrs, _ = fetch_raw(apex + '/api/newsletter/subscribe', method='OPTIONS', headers={'Origin': base})
    checks['newsletter_options'] = {
        'status': code,
        'allow_origin': hdrs.get('access-control-allow-origin'),
        'passed': code == 204 and hdrs.get('access-control-allow-origin') == base,
    }

    code, _, data = fetch_raw(
        apex + '/api/newsletter/subscribe',
        method='POST',
        headers={'Origin': base, 'Content-Type': 'application/json'},
        data=json.dumps({'email': 'probe@example.com', 'consent': False, 'source': 'ios'}).encode(),
    )
    checks['newsletter_rejects_no_consent'] = {'status': code, 'passed': code == 400}

    code, _, _ = fetch_raw(apex + '/api/newsletter/confirm?token=invalid')
    checks['newsletter_confirm_invalid_token'] = {'status': code, 'passed': code == 404}

    return checks


def main():
    subprocess.run([sys.executable, 'tools/storage/build_batch.py', 'check-lease',
                    '--output', str(OUTPUT), '--platform', 'web-worker'], cwd=MAIN_ROOT, check=True)
    require(not sys.argv[1:], 'Unknown arguments')
    require(not receipt.exists(), 'Inspect the existing release attempt before continuing')
    dirty = subprocess.check_output(['git', 'status', '--short'], cwd=SOURCE_ROOT, text=True).strip()
    require(not dirty, f'Deploy source root is not clean: {SOURCE_ROOT}')
    prior = json.loads(PRIOR_RECEIPT.read_text())

    tracked = [
        'web-host/src/worker.js',
        'web-host/src/ses.js',
        'web-host/src/feedback.js',
        'web-host/src/analytics.js',
        'web-host/src/newsletter.js',
        'web-host/src/newsletter_drip.js',
        'web-host/src/worker.test.mjs',
        'web-host/src/telemetry.test.mjs',
        'web-host/src/newsletter.test.mjs',
        'web-host/src/newsletter_drip.test.mjs',
    ]
    sources = {name: sha((SOURCE_ROOT / name).read_bytes()) for name in tracked}
    for unchanged in (
        'web-host/src/worker.js',
        'web-host/src/feedback.js',
        'web-host/src/analytics.js',
        'web-host/src/newsletter.js',
        'web-host/src/worker.test.mjs',
        'web-host/src/telemetry.test.mjs',
        'web-host/src/newsletter.test.mjs',
    ):
        require(sources[unchanged] == prior['sources'][unchanged], f'Unrelated source drift: {unchanged}')

    env = dict(os.environ, CI='true', WRANGLER_SEND_METRICS='false', PYTHONDONTWRITEBYTECODE='1')
    env.pop('CLOUDFLARE_API_TOKEN', None)
    tests = sorted(str(path) for folder in ('src', 'tests') for path in (SOURCE_ROOT / 'web-host' / folder).glob('*.test.mjs'))
    check = subprocess.run(['node', '--test', '--test-reporter=tap', *tests],
                           cwd=SOURCE_ROOT, env=env, capture_output=True, text=True)
    counts = [line for line in check.stdout.splitlines() if line.startswith(('# pass ', '# fail ', '# skipped '))]
    require(check.returncode == 0 and '# fail 0' in counts and '# skipped 0' in counts
            and any(line.startswith('# pass ') and int(line.split()[2]) >= 85 for line in counts),
            'Worker suite failed: ' + ', '.join(counts))
    subprocess.run([str(WRANGLER), 'deploy', '--dry-run',
                    '--config', str(CONFIG), '--outdir', str(OUTPUT / 'dry-run')],
                   cwd=SOURCE_ROOT, env=env, stdout=subprocess.DEVNULL, check=True)
    bundle = OUTPUT / 'worker.js'
    subprocess.run([str(ESBUILD), str(SOURCE_ROOT / 'web-host/src/worker.js'),
                    '--bundle', '--format=esm', '--platform=browser', '--target=es2022',
                    '--keep-names', '--sourcemap=external', '--sources-content=true', f'--outfile={bundle}'],
                   cwd=SOURCE_ROOT, check=True)
    subprocess.run(['node', '--check', str(bundle)], check=True)
    map_bytes = bundle.with_suffix('.js.map').read_bytes()
    script_bytes = bundle.read_bytes()
    built_map = json.loads(map_bytes)
    source_map_fields = ('version', 'sources', 'sourcesContent', 'names', 'mappings')
    bundled = {Path(p).name: sha(text.encode()) for p, text in zip(built_map['sources'], built_map['sourcesContent'])}
    require(bundled == {Path(k).name: v for k, v in sources.items() if k.endswith('.js')}, 'Candidate source drift')
    require(sources == {name: sha((SOURCE_ROOT / name).read_bytes()) for name in sources}, 'Source changed after validation')

    commit_sha = subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=SOURCE_ROOT, text=True).strip()

    client = BACKEND['Client']()
    before, settings = read_snapshot(client, {'secret', 'upload'})
    for key in ('version', 'settings_normalized_sha256', 'schedules_sha256', 'schema', 'schema_sha256'):
        require(before[key] == prior['after'][key],
                f'Live {key} changed since prior deploy: {before[key]} != {prior["after"][key]}')
    require(before['schema'] == 5, f'Expected live schema 5, got {before["schema"]}')
    deployed = client.modules()
    require(set(deployed) == {'worker.js', 'worker.js.map'}
            and sha(deployed['worker.js']) == prior['bundle_sha256'], 'Unexpected live bundle')
    require(BACKEND['version'](client) == before['version'], 'Live Worker changed before upload')

    pass_count = next(int(line.split()[2]) for line in counts if line.startswith('# pass '))
    record = {
        'status': 'publication_started',
        'requested_utc': BACKEND['stamp'](),
        'commit_sha': commit_sha,
        'before': before,
        'bundle_sha256': sha(script_bytes),
        'sources': sources,
        'local_validation': {
            'worker_tests_passed': pass_count,
            'failed': 0,
            'skipped': 0,
            'dry_run': True,
            'bundle_syntax': True,
        },
    }
    BACKEND['write'](receipt, record)

    static_assets = [
        ('web/email-app-store-badge.png', 'email-app-store-badge.png', 'image/png'),
        ('web/email-google-play-badge.png', 'email-google-play-badge.png', 'image/png'),
    ]

    try:
        r2_verified = r2_upload_and_verify(env, static_assets)
        record['r2_verified'] = r2_verified
        BACKEND['write'](receipt, record)

        parts = [('metadata', 'application/json', json.dumps(BACKEND['metadata'](settings)).encode()),
                 ('worker.js', 'application/javascript+module', script_bytes),
                 ('worker.js.map', 'application/source-map', map_bytes)]
        boundary = 'ww-' + uuid.uuid4().hex
        payload = b''.join((f'--{boundary}\r\nContent-Disposition: form-data; name="{name}"; filename="{name}"\r\n'
                            f'Content-Type: {kind}\r\n\r\n').encode() + value + b'\r\n'
                           for name, kind, value in parts) + f'--{boundary}--\r\n'.encode()
        client.api('/workers/scripts/' + BACKEND['WORKER'] + '?bindings_inherit=strict',
                   'PUT', payload, 'multipart/form-data; boundary=' + boundary)
        after, _ = read_snapshot(client, {'upload'})
        live = client.modules()
        live_map = json.loads(live['worker.js.map'])
        require(after['version'] != before['version']
                and after['settings_normalized_sha256'] == before['settings_normalized_sha256']
                and after['schedules_sha256'] == before['schedules_sha256']
                and after['schema'] == 5
                and live['worker.js'] == script_bytes
                and all(live_map[k] == built_map[k] for k in source_map_fields), 'Deployment readback differs')
        record.update(status='worker_verified', after=after)
        BACKEND['write'](receipt, record)

        checks = {}
        for pause in (0, 5, 10):
            if pause:
                time.sleep(pause)
            checks = public_checks(r2_verified)
            if all(item['passed'] for item in checks.values()):
                break
        record['public_checks'] = checks
        require(all(item['passed'] for item in checks.values()),
                'Public probe readback incomplete: ' + json.dumps(checks))

        record.update(status='production_verified', checked_utc=BACKEND['stamp']())
        BACKEND['write'](receipt, record)
        print('Production visual weekly digest Worker + badge PNGs verified:', after['version'])
    except Exception as error:
        record.update(status='release_requires_reconciliation', error_type=type(error).__name__,
                      error_detail=str(error), http_status=getattr(error, 'code', None))
        BACKEND['write'](receipt, record)
        raise


if __name__ == '__main__':
    main()
