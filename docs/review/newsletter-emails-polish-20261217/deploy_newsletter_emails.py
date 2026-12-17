"""Deploy updated web-host Worker (signup confirmation & weekly digest polish) via build_batch.py and verify public probes."""

import json
import os
from pathlib import Path
import runpy
import subprocess
import sys
import time
import urllib.error
import urllib.request
import uuid

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
OUTPUT = ROOT / 'build/web-worker'
PRIOR_RECEIPT = ROOT / 'docs/review/newsletter-welcome-polish-20261217/production-receipt.json'
NEWSLETTER_DEPLOY = runpy.run_path(str(ROOT / 'docs/review/newsletter-in-game-20261207/deploy_web_worker.py'))
BACKEND = NEWSLETTER_DEPLOY['BACKEND']
require = BACKEND['require']
sha = BACKEND['sha']
read_snapshot = NEWSLETTER_DEPLOY['read_snapshot']
receipt = HERE / 'production-receipt.json'
WRANGLER = ROOT / 'leaderboard/node_modules/.bin/wrangler'
ESBUILD = ROOT / 'leaderboard/node_modules/.bin/esbuild'
CONFIG = ROOT / 'web-host/wrangler.toml'

sys.path.insert(0, str(ROOT / 'tools/analytics'))
from collect_live import cloudflare_token


def fetch_raw(url):
    req = urllib.request.Request(url, method='GET', headers={'User-Agent': 'Mozilla/5.0'})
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

    apex_code, apex_data = fetch_raw('https://waddlewars.io/')
    checks['apex_home'] = {
        'url': 'https://waddlewars.io/',
        'status': apex_code,
        'bytes': len(apex_data),
        'passed': apex_code == 200 and len(apex_data) > 0,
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
        'web-host/src/newsletter.test.mjs',
        'web-host/src/newsletter_drip.test.mjs',
    ]
    sources = {name: sha((ROOT / name).read_bytes()) for name in tracked}
    for unchanged in (
        'web-host/src/worker.js',
        'web-host/src/ses.js',
        'web-host/src/feedback.js',
        'web-host/src/analytics.js',
    ):
        require(sources[unchanged] == prior['sources'][unchanged], f'Unrelated source drift: {unchanged}')

    env = dict(os.environ, CI='true', WRANGLER_SEND_METRICS='false', PYTHONDONTWRITEBYTECODE='1')
    tests = sorted(str(path) for folder in ('src', 'tests') for path in (ROOT / 'web-host' / folder).glob('*.test.mjs'))
    check = subprocess.run(['node', '--test', '--test-reporter=tap', *tests],
                           cwd=ROOT, env=env, capture_output=True, text=True)
    counts = [line for line in check.stdout.splitlines() if line.startswith(('# pass ', '# fail ', '# skipped '))]
    require(check.returncode == 0 and '# fail 0' in counts and '# skipped 0' in counts
            and any(line.startswith('# pass ') and int(line.split()[2]) >= 80 for line in counts),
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
                and after['schema'] == before['schema']
                and after['schema_sha256'] == before['schema_sha256']
                and live['worker.js'] == script_bytes
                and all(live_map[k] == built_map[k] for k in source_map_fields), 'Deployment readback differs')
        record.update(status='worker_verified', after=after)
        BACKEND['write'](receipt, record)

        checks = {}
        for pause in (0, 5, 10):
            if pause:
                time.sleep(pause)
            checks = public_checks()
            if all(item['passed'] for item in checks.values()):
                break
        record['public_checks'] = checks
        require(all(item['passed'] for item in checks.values()), 'Public probe readback incomplete')

        record.update(status='production_verified', checked_utc=BACKEND['stamp']())
        BACKEND['write'](receipt, record)
        print('Production confirmation & weekly digest Worker and public probes verified:', after['version'])
    except Exception as error:
        record.update(status='release_requires_reconciliation', error_type=type(error).__name__,
                      error_detail=str(error), http_status=getattr(error, 'code', None))
        BACKEND['write'](receipt, record)
        raise


if __name__ == '__main__':
    main()
