"""Deploy waddle-wars-web Worker (loader_stage support) and R2 analytics.js, preserving live bindings/secrets/crons."""

import json
import os
from pathlib import Path
import runpy
import sqlite3
import subprocess
import sys
import time
import urllib.error
import urllib.request
import uuid

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
OUTPUT = ROOT / 'build/web-worker'
PRIOR_RECEIPT = ROOT / 'docs/review/analytics-upgrade-20261217/production-receipt.json'
NEWSLETTER_DEPLOY = runpy.run_path(str(ROOT / 'docs/review/newsletter-in-game-20261207/deploy_web_worker.py'))
BACKEND = NEWSLETTER_DEPLOY['BACKEND']
require = BACKEND['require']
sha = BACKEND['sha']
receipt = HERE / 'worker-production-receipt.json'
WRANGLER = ROOT / 'leaderboard/node_modules/.bin/wrangler'
ESBUILD = ROOT / 'leaderboard/node_modules/.bin/esbuild'
CONFIG = ROOT / 'web-host/wrangler.toml'

ANALYTICS_MIGRATIONS = [
    '0001_analytics.sql',
    '0002_analytics_surface.sql',
    '0003_analytics_required.sql',
    '0004_analytics_referral.sql',
    '0007_analytics_country.sql',
]

R2_UPLOADS = [
    ('web/analytics.js', 'analytics.js', 'text/javascript; charset=utf-8'),
]

sys.path.insert(0, str(ROOT / 'tools/analytics'))
from collect_live import cloudflare_token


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
            con.executescript((ROOT / 'web-host/migrations' / name).read_text())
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
        return resp.code, resp.read()


def public_checks():
    checks = {}

    health_code, health_data = fetch_raw('https://play.waddlewars.io/api/health')
    health_ok = False
    if health_code == 200:
        try:
            health_ok = json.loads(health_data).get('ok') is True
        except Exception:
            health_ok = False
    checks['health'] = {'url': 'https://play.waddlewars.io/api/health', 'status': health_code, 'passed': health_ok}

    js_code, js_data = fetch_raw('https://waddlewars.io/analytics.js')
    js_text = js_data.decode('utf-8', errors='replace')
    checks['analytics_js'] = {
        'url': 'https://waddlewars.io/analytics.js',
        'status': js_code,
        'passed': js_code == 200 and 'loaderStage' in js_text and 'markAppOpen' in js_text,
    }

    base_event = {
        'v': 1,
        'event': 'loader_stage',
        'event_id': uuid.uuid4().hex,
        'session_id': uuid.uuid4().hex,
        'install_id': uuid.uuid4().hex,
        'consent': 'required',
        'platform': 'web',
        'surface': 'web_app',
        'build': 'qa-probe-v1',
        'environment': 'qa',
        'reason': 'loader_p25',
    }
    tel_headers = {'Origin': 'https://play.waddlewars.io', 'Content-Type': 'application/json'}
    ok_code, _ = fetch_raw(
        'https://waddlewars.io/api/telemetry',
        method='POST',
        headers=tel_headers,
        data=json.dumps(base_event).encode(),
    )
    checks['telemetry_loader_stage_qa'] = {
        'url': 'https://waddlewars.io/api/telemetry',
        'status': ok_code,
        'passed': ok_code == 204,
    }

    bad_event = dict(base_event, event_id=uuid.uuid4().hex, reason='bad_stage')
    bad_code, _ = fetch_raw(
        'https://waddlewars.io/api/telemetry',
        method='POST',
        headers=tel_headers,
        data=json.dumps(bad_event).encode(),
    )
    checks['telemetry_rejects_bad_stage'] = {
        'url': 'https://waddlewars.io/api/telemetry',
        'status': bad_code,
        'passed': bad_code == 400,
    }

    return checks


def main():
    subprocess.run(
        [sys.executable, 'tools/storage/build_batch.py', 'check-lease',
         '--output', str(OUTPUT), '--platform', 'web-worker'],
        cwd=ROOT, check=True,
    )
    require(not sys.argv[1:], 'Unknown arguments')
    require(not receipt.exists(), 'Inspect the existing release attempt before continuing')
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
    sources = {name: sha((ROOT / name).read_bytes()) for name in tracked}
    for unchanged in (
        'web-host/src/worker.js',
        'web-host/src/ses.js',
        'web-host/src/feedback.js',
        'web-host/src/newsletter.js',
        'web-host/src/newsletter_drip.js',
    ):
        require(sources[unchanged] == prior['sources'][unchanged], f'Unrelated source drift: {unchanged}')

    env = dict(os.environ, CI='true', WRANGLER_SEND_METRICS='false', PYTHONDONTWRITEBYTECODE='1')
    tests = sorted(str(path) for folder in ('src', 'tests') for path in (ROOT / 'web-host' / folder).glob('*.test.mjs'))
    check = subprocess.run(['node', '--test', '--test-reporter=tap', *tests],
                           cwd=ROOT, env=env, capture_output=True, text=True)
    counts = [line for line in check.stdout.splitlines() if line.startswith(('# pass ', '# fail ', '# skipped '))]
    require(check.returncode == 0 and '# fail 0' in counts and '# skipped 0' in counts
            and any(line.startswith('# pass ') and int(line.split()[2]) >= 83 for line in counts),
            'Worker suite failed: ' + ', '.join(counts))
    subprocess.run(['git', 'diff', '--check', '--', *tracked], cwd=ROOT, check=True)
    subprocess.run(
        [str(WRANGLER), 'deploy', '--dry-run', '--config', str(CONFIG), '--outdir', str(OUTPUT / 'dry-run')],
        cwd=ROOT, env=env, stdout=subprocess.DEVNULL, check=True,
    )
    bundle = OUTPUT / 'worker.js'
    subprocess.run(
        [str(ESBUILD), 'web-host/src/worker.js',
         '--bundle', '--format=esm', '--platform=browser', '--target=es2022',
         '--keep-names', '--sourcemap=external', '--sources-content=true', f'--outfile={bundle}'],
        cwd=ROOT, check=True,
    )
    subprocess.run(['node', '--check', str(bundle)], check=True)
    map_bytes = bundle.with_suffix('.js.map').read_bytes()
    script_bytes = bundle.read_bytes()
    built_map = json.loads(map_bytes)
    source_map_fields = ('version', 'sources', 'sourcesContent', 'names', 'mappings')
    bundled = {Path(p).name: sha(text.encode()) for p, text in zip(built_map['sources'], built_map['sourcesContent'])}
    require(bundled == {Path(k).name: v for k, v in sources.items() if k.endswith('.js')}, 'Candidate source drift')
    require(sources == {name: sha((ROOT / name).read_bytes()) for name in sources}, 'Source changed after validation')

    commit_sha = subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=ROOT, text=True).strip()

    client = BACKEND['Client']()
    client.token = cloudflare_token()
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

    try:
        # 1. Deploy Worker preserving all live bindings, secrets, env vars, and cron schedules.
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

        # 2. Upload updated analytics.js to R2 bucket waddle-wars-web (--remote).
        r2_results = {}
        for local_rel, remote_key, content_type in R2_UPLOADS:
            local_path = ROOT / local_rel
            subprocess.run(
                [str(WRANGLER), 'r2', 'object', 'put', f'waddle-wars-web/{remote_key}',
                 '--file', str(local_path), '--content-type', content_type, '--remote'],
                cwd=ROOT, env=env, check=True, stdout=subprocess.DEVNULL,
            )
            r2_results[remote_key] = {'sha256': sha(local_path.read_bytes()), 'content_type': content_type}
        record['r2_uploads'] = r2_results
        record.update(status='r2_uploaded')
        BACKEND['write'](receipt, record)

        # 3. Verify live production endpoints.
        checks = {}
        for pause in (0, 5, 10):
            if pause:
                time.sleep(pause)
            checks = public_checks()
            if all(item['passed'] for item in checks.values()):
                break
        record['public_checks'] = checks
        require(all(item['passed'] for item in checks.values()),
                'Public probe readback incomplete: ' + json.dumps(checks))

        record.update(status='production_verified', checked_utc=BACKEND['stamp']())
        BACKEND['write'](receipt, record)
        print('Production waddle-wars-web Worker + analytics.js verified:', after['version'])
    except Exception as error:
        record.update(status='release_requires_reconciliation', error_type=type(error).__name__,
                      error_detail=str(error), http_status=getattr(error, 'code', None))
        BACKEND['write'](receipt, record)
        raise


if __name__ == '__main__':
    main()
