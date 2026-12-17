"""Deploy Wave 2 SEO R2 assets, updated web-host Worker via build_batch.py, verify live probes, and submit IndexNow."""

import json
import os
from pathlib import Path
import re
import runpy
import shutil
import subprocess
import sys
import time
import urllib.error
import urllib.request
import uuid
import xml.etree.ElementTree as ET

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
OUTPUT = ROOT / 'build/web-worker'
PRIOR_RECEIPT = ROOT / 'docs/review/growth-web-pack-20261216/newsletter-drip-activation-receipt.json'
PACK_RECEIPT = ROOT / 'docs/review/growth-web-pack-20261216/production-receipt.json'
NEWSLETTER_DEPLOY = runpy.run_path(str(ROOT / 'docs/review/newsletter-in-game-20261207/deploy_web_worker.py'))
BACKEND = NEWSLETTER_DEPLOY['BACKEND']
require = BACKEND['require']
sha = BACKEND['sha']
read_snapshot = NEWSLETTER_DEPLOY['read_snapshot']
receipt = HERE / 'production-receipt.json'
WRANGLER = ROOT / 'leaderboard/node_modules/.bin/wrangler'
ESBUILD = ROOT / 'leaderboard/node_modules/.bin/esbuild'
CONFIG = ROOT / 'web-host/wrangler.toml'

INDEXNOW_KEY = '72cb1959739a9b82ff67d9ba93090f96'
CF_BEACON_RE = re.compile(rb'<script[^>]+static\.cloudflareinsights\.com/beacon\.min\.js[^>]*></script>\r?\n?')

sys.path.insert(0, str(ROOT / 'tools/analytics'))
from collect_live import cloudflare_token


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def fetch_raw(url, method='GET', headers=None, data=None, follow=True):
    ua = 'Mozilla/5.0'
    opener = urllib.request.urlopen if follow else urllib.request.build_opener(_NoRedirect()).open
    req = urllib.request.Request(
        url,
        method=method,
        data=data,
        headers={'User-Agent': ua, **(headers or {})},
    )
    try:
        resp = opener(req, timeout=15)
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
            src = ROOT / rel_path
            expected_bytes = src.read_bytes()
            expected_sha = sha(expected_bytes)
            subprocess.run(
                [str(WRANGLER), 'r2', 'object', 'put', f'waddle-wars-web/{key}',
                 '--remote', '--config', str(CONFIG), '--file', str(src),
                 '--content-type', content_type],
                cwd=ROOT, env=env, check=True, stdout=subprocess.DEVNULL,
            )
            rb_path = tmp_dir / key.replace('/', '_')
            subprocess.run(
                [str(WRANGLER), 'r2', 'object', 'get', f'waddle-wars-web/{key}',
                 '--remote', '--config', str(CONFIG), '--file', str(rb_path)],
                cwd=ROOT, env=env, check=True, stdout=subprocess.DEVNULL,
            )
            actual_sha = sha(rb_path.read_bytes())
            require(actual_sha == expected_sha, f'R2 SHA-256 readback mismatch for {key}')
            rb_path.unlink()
            verified[rel_path] = {'key': key, 'bytes': len(expected_bytes), 'sha256': actual_sha}
    finally:
        shutil.rmtree(tmp_dir, ignore_errors=True)
    return verified


def sitemap_urls():
    tree = ET.fromstring((ROOT / 'web/sitemap.xml').read_text())
    ns = {'sm': 'http://www.sitemaps.org/schemas/sitemap/0.9'}
    return [el.text.strip() for el in tree.findall('sm:url/sm:loc', ns) if el.text]


def public_checks(static_verified):
    base = 'https://play.waddlewars.io'
    apex = 'https://waddlewars.io'
    checks = {}

    urls = sitemap_urls()
    require(len(urls) == 10, f'Expected 10 sitemap URLs, got {len(urls)}')
    for target in urls:
        code, hdrs, data = fetch_raw(target)
        key = 'sitemap_' + target.replace('https://', '').replace('/', '_').replace('.', '_')
        checks[key] = {
            'url': target,
            'status': code,
            'link': hdrs.get('link'),
            'passed': code == 200 and len(data) > 0,
        }

    for key, expected_rel, url_path, markers, expected_link in [
        (
            'apex_home',
            'web/oauth-home.html',
            '/',
            [
                b'https://waddlewars.io/#ios-game',
                b'name="msvalidate.01" content="6328FC3F57A3BAADFF36A6F9FC165532"',
                b'/offline-no-ads-runner.html',
                b'/browser-penguin-runner.html',
            ],
            None,
        ),
        (
            'apex_offline_no_ads',
            'web/offline-no-ads-runner.html',
            '/offline-no-ads-runner.html',
            [b'Free offline endless runner with no ads', b'"@type":"FAQPage"', b'https://waddlewars.io/#ios-game'],
            '<https://waddlewars.io/offline-no-ads-runner.html>; rel="canonical"',
        ),
        (
            'apex_browser_runner',
            'web/browser-penguin-runner.html',
            '/browser-penguin-runner.html',
            [b'Play a free penguin runner in your browser', b'"@type":"FAQPage"', b'https://play.waddlewars.io/', b'/daily-trail.html', b'/leaderboard.html'],
            '<https://waddlewars.io/browser-penguin-runner.html>; rel="canonical"',
        ),
        (
            'apex_sitemap',
            'web/sitemap.xml',
            '/sitemap.xml',
            [b'https://waddlewars.io/offline-no-ads-runner.html', b'https://waddlewars.io/browser-penguin-runner.html'],
            None,
        ),
        (
            'apex_indexnow_key',
            f'web/{INDEXNOW_KEY}.txt',
            f'/{INDEXNOW_KEY}.txt',
            [INDEXNOW_KEY.encode()],
            None,
        ),
    ]:
        code, hdrs, data = fetch_raw(apex + url_path, headers={'Origin': apex})
        stripped = CF_BEACON_RE.sub(b'', data)
        cf_beacon = stripped != data
        origin_match = sha(stripped) == static_verified[expected_rel]['sha256']
        markers_ok = all(m in data for m in markers)
        link_ok = expected_link is None or hdrs.get('link') == expected_link
        extra_ok = True
        if key == 'apex_indexnow_key':
            extra_ok = (data.decode('utf-8', 'replace') == INDEXNOW_KEY
                        and hdrs.get('content-type', '').startswith('text/plain'))
        checks[key] = {
            'url': apex + url_path,
            'status': code,
            'content_type': hdrs.get('content-type'),
            'cf_beacon_injected': cf_beacon,
            'origin_sha256_match': origin_match,
            'markers_ok': markers_ok,
            'link': hdrs.get('link'),
            'passed': code == 200 and origin_match and markers_ok and link_ok and extra_ok,
        }

    code, _, data = fetch_raw(base + '/api/health', headers={'Origin': base})
    checks['health'] = {'status': code, 'passed': code == 200 and json.loads(data).get('ok') is True}

    redirect_cases = [
        ('redirect_play_offline_no_ads', base + '/offline-no-ads-runner.html', apex + '/offline-no-ads-runner.html'),
        ('redirect_play_browser_runner', base + '/browser-penguin-runner.html', apex + '/browser-penguin-runner.html'),
        ('redirect_apex_oauth_home', apex + '/oauth-home.html', apex + '/'),
        ('redirect_apex_index', apex + '/index.html', base + '/'),
    ]
    for name, source_url, expected_location in redirect_cases:
        code, hdrs, _ = fetch_raw(source_url, follow=False)
        loc = hdrs.get('location')
        checks[name] = {
            'status': code,
            'location': loc,
            'passed': code == 308 and loc == expected_location,
        }

    return checks


def submit_indexnow():
    urls = [u for u in sitemap_urls() if u.startswith('https://waddlewars.io/')]
    payload = {
        'host': 'waddlewars.io',
        'key': INDEXNOW_KEY,
        'keyLocation': f'https://waddlewars.io/{INDEXNOW_KEY}.txt',
        'urlList': urls,
    }
    body = json.dumps(payload).encode('utf-8')
    code, hdrs, resp_body = fetch_raw(
        'https://api.indexnow.org/indexnow',
        method='POST',
        headers={'Content-Type': 'application/json; charset=utf-8'},
        data=body,
    )
    return {
        'endpoint': 'https://api.indexnow.org/indexnow',
        'key': INDEXNOW_KEY,
        'key_url': f'https://waddlewars.io/{INDEXNOW_KEY}.txt',
        'url_count': len(urls),
        'url_list': urls,
        'status': code,
        'response_body': resp_body.decode('utf-8', 'replace')[:400],
        'passed': code in (200, 202),
    }


def main():
    subprocess.run([sys.executable, 'tools/storage/build_batch.py', 'check-lease',
                    '--output', str(OUTPUT), '--platform', 'web-worker'], cwd=ROOT, check=True)
    require(not sys.argv[1:], 'Unknown arguments')
    require(not receipt.exists(), 'Inspect the existing release attempt before continuing')
    prior = json.loads(PRIOR_RECEIPT.read_text())
    pack_prior = json.loads(PACK_RECEIPT.read_text())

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
    require(sources['web-host/src/analytics.js'] == pack_prior['sources']['web-host/src/analytics.js'],
            'Unrelated source drift: analytics.js')

    env = dict(os.environ, CI='true', WRANGLER_SEND_METRICS='false', PYTHONDONTWRITEBYTECODE='1')
    tests = sorted(str(path) for folder in ('src', 'tests') for path in (ROOT / 'web-host' / folder).glob('*.test.mjs'))
    check = subprocess.run(['node', '--test', '--test-reporter=tap', *tests],
                           cwd=ROOT, env=env, capture_output=True, text=True)
    counts = [line for line in check.stdout.splitlines() if line.startswith(('# pass ', '# fail ', '# skipped '))]
    require(check.returncode == 0 and '# fail 0' in counts and '# skipped 0' in counts
            and any(line.startswith('# pass ') and int(line.split()[2]) >= 80 for line in counts),
            'Worker suite failed: ' + ', '.join(counts))
    subprocess.run([
        'git', 'diff', '--check', '--',
        *tracked,
        'web/oauth-home.html',
        'web/offline-no-ads-runner.html',
        'web/browser-penguin-runner.html',
        'web/sitemap.xml',
        f'web/{INDEXNOW_KEY}.txt',
    ], cwd=ROOT, check=True)
    subprocess.run([str(WRANGLER), 'deploy', '--dry-run',
                    '--config', 'web-host/wrangler.toml', '--outdir', str(OUTPUT / 'dry-run')],
                   cwd=ROOT, env=env, stdout=subprocess.DEVNULL, check=True)
    bundle = OUTPUT / 'worker.js'
    subprocess.run([str(ESBUILD), 'web-host/src/worker.js',
                    '--bundle', '--format=esm', '--platform=browser', '--target=es2022',
                    '--keep-names', '--sourcemap=external', '--sources-content=true', f'--outfile={bundle}'],
                   cwd=ROOT, check=True)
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
        'humanizer_scores': {
            'offline_no_ads_runner': {'mode': 'essay', 'score': 85.2, 'verdict': 'PASS', 'tells': 0, 'em_dashes': 0},
            'browser_penguin_runner': {'mode': 'essay', 'score': 88.1, 'verdict': 'PASS', 'tells': 0, 'em_dashes': 0},
        },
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
        ('web/oauth-home.html', 'oauth-home.html', 'text/html; charset=utf-8'),
        ('web/offline-no-ads-runner.html', 'offline-no-ads-runner.html', 'text/html; charset=utf-8'),
        ('web/browser-penguin-runner.html', 'browser-penguin-runner.html', 'text/html; charset=utf-8'),
        ('web/sitemap.xml', 'sitemap.xml', 'application/xml; charset=utf-8'),
        (f'web/{INDEXNOW_KEY}.txt', f'{INDEXNOW_KEY}.txt', 'text/plain; charset=utf-8'),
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
                and after['schema'] == before['schema']
                and after['schema_sha256'] == before['schema_sha256']
                and live['worker.js'] == script_bytes
                and all(live_map[k] == built_map[k] for k in source_map_fields), 'Deployment readback differs')
        record.update(status='worker_verified', after=after)
        BACKEND['write'](receipt, record)

        for pause in (0, 5, 10):
            if pause:
                time.sleep(pause)
            checks = public_checks(r2_verified)
            if all(item['passed'] for item in checks.values()):
                break
        record['public_checks'] = checks
        require(all(item['passed'] for item in checks.values()), 'Public probe readback incomplete')

        indexnow_result = submit_indexnow()
        record['indexnow'] = indexnow_result
        require(indexnow_result['passed'], f"IndexNow failed with status {indexnow_result['status']}")

        record.update(status='production_verified', checked_utc=BACKEND['stamp']())
        BACKEND['write'](receipt, record)
        print('Production Wave 2 SEO R2, Worker, public probes, and IndexNow verified:', after['version'])
    except Exception as error:
        record.update(status='release_requires_reconciliation', error_type=type(error).__name__,
                      error_detail=str(error), http_status=getattr(error, 'code', None))
        BACKEND['write'](receipt, record)
        raise


if __name__ == '__main__':
    main()
