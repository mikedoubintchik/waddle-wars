#!/usr/bin/env python3
"""Read-only aggregate coverage collector. Never exports player identifiers or secrets."""
import argparse
import base64
import csv
import datetime as dt
import gzip
import hashlib
import io
import json
import os
from pathlib import Path
import time
import tomllib
import urllib.error
import urllib.parse
import urllib.request

ACCOUNT = '592217b354c4f0813d17c0818429ef93'
ZONE = '411f07fbcdee4a001764b7b6f6428e75'
DB = 'e1a8c064-8970-4691-bba7-6e9345411a38'
APP = 'com.blubberandbyte.waddlewars'
APPLE_APP = '6818416048'
PLAY_BUCKET = 'pubsite_prod_9132521315692749104'
SECRETS = Path.home() / 'Library/Application Support/WaddleWarsSecrets/release'


def request(url, token=None, data=None, form=False):
    raw = None if data is None else (urllib.parse.urlencode(data).encode() if form else json.dumps(data).encode())
    headers = {'Content-Type': 'application/x-www-form-urlencoded' if form else 'application/json'}
    if token:
        headers['Authorization'] = 'Bearer ' + token
    try:
        with urllib.request.urlopen(urllib.request.Request(url, data=raw, headers=headers), timeout=30) as response:
            return json.load(response)
    except urllib.error.HTTPError as error:
        # Provider bodies can contain identifiers. Keep only status, not body/token.
        raise RuntimeError('HTTP ' + str(error.code)) from None


def b64(value):
    return base64.urlsafe_b64encode(value).rstrip(b'=')


def signed_token(provider, scope='https://www.googleapis.com/auth/playdeveloperreporting'):
    from cryptography.hazmat.primitives import serialization, hashes
    from cryptography.hazmat.primitives.asymmetric import padding, ec, utils
    now = int(time.time())
    credential_files = {'apple-analytics': 'apple-analytics.json', 'google-play': 'google-play-release.json',
                        'google-play-reporting': 'google-play-reporting.json'}
    config = json.loads((SECRETS / credential_files[provider]).read_text())
    is_google = provider in ('google-play', 'google-play-reporting')
    if is_google:
        header = {'alg': 'RS256', 'typ': 'JWT'}
        body = {'iss': config['client_email'], 'scope': scope,
                'aud': config['token_uri'], 'iat': now, 'exp': now + 600}
        key = serialization.load_pem_private_key(config['private_key'].encode(), None)
    else:
        header = {'alg': 'ES256', 'kid': config['key_id'], 'typ': 'JWT'}
        body = {'iss': config['issuer_id'], 'iat': now, 'exp': now + 600, 'aud': 'appstoreconnect-v1'}
        key = serialization.load_pem_private_key(Path(config['key_filepath']).read_bytes(), None)
    message = b64(json.dumps(header).encode()) + b'.' + b64(json.dumps(body).encode())
    if is_google:
        signature = key.sign(message, padding.PKCS1v15(), hashes.SHA256())
    else:
        r, s = utils.decode_dss_signature(key.sign(message, ec.ECDSA(hashes.SHA256())))
        signature = r.to_bytes(32, 'big') + s.to_bytes(32, 'big')
    jwt = (message + b'.' + b64(signature)).decode()
    if is_google:
        return request(config['token_uri'], data={'grant_type': 'urn:ietf:params:oauth:grant-type:jwt-bearer', 'assertion': jwt}, form=True)['access_token']
    return jwt


def cloudflare_token():
    if os.environ.get('CLOUDFLARE_API_TOKEN'):
        return os.environ['CLOUDFLARE_API_TOKEN']
    for relative in ['.config/.wrangler/config/default.toml', 'Library/Preferences/.wrangler/config/default.toml']:
        path = Path.home() / relative
        if path.exists():
            token = tomllib.loads(path.read_text()).get('oauth_token')
            if token:
                return token
    raise RuntimeError('Cloudflare credential unavailable')


def website_day(start, end):
    query = '''{viewer {zones(filter:{zoneTag:"%s"}) {httpRequestsAdaptiveGroups(limit:1000,filter:{datetime_geq:"%sT00:00:00Z",datetime_lt:"%sT00:00:00Z",requestSource:"eyeball"}) {count dimensions {date clientRequestHTTPHost} sum {visits}}}}}''' % (ZONE, start, end)
    response = request('https://api.cloudflare.com/client/v4/graphql', cloudflare_token(), {'query': query})
    if response.get('errors'):
        raise RuntimeError('Cloudflare GraphQL rejected query')
    rows = response['data']['viewer']['zones'][0]['httpRequestsAdaptiveGroups']
    if len(rows) >= 1000:
        raise RuntimeError('Cloudflare result may be truncated')
    return {'rows': rows, 'definition': 'Cloudflare estimated edge visits/requests; includes bots and QA, not people. Separate website hosts from play host.'}


def website(start, end):
    # Daily requests respect the free-plan query interval and keep date coverage explicit.
    rows = []
    failures = []
    day = start
    while day < end:
        try:
            result = website_day(day, day + dt.timedelta(days=1))
            rows.extend(result['rows'])
        except RuntimeError as error:
            failures.append({'date': str(day), 'error': str(error)})
        day += dt.timedelta(days=1)
    return {'status': ('unavailable' if len(failures) == (end-start).days else 'partial') if failures else 'accessible',
            'rows': rows, 'unavailable_dates': failures,
            'definition': 'Cloudflare estimated edge visits/requests; includes bots and QA, not people. Separate website hosts from play host. Unavailable dates are missing, never zero.'}


def gameplay(start, end):
    sql = '''SELECT substr(received_at,1,10) day,platform,build,event,code,reason,
        count(*) events,count(DISTINCT session_id) sessions FROM analytics_events
        WHERE received_at >= ? AND received_at < ? GROUP BY 1,2,3,4,5,6 ORDER BY 1,2,3,4'''
    response = request(f'https://api.cloudflare.com/client/v4/accounts/{ACCOUNT}/d1/database/{DB}/query', cloudflare_token(), {'sql': sql, 'params': [str(start), str(end)]})
    if not response.get('success'):
        raise RuntimeError('D1 query rejected')
    return {'rows': response['result'][0]['results'], 'definition': 'Consented telemetry only; raw aggregates include QA. Missing platform rows do not mean zero users. Do not sum distinct sessions across event groups.'}


def audience_snapshot(end=None):
    from audience import readout
    def query(sql, params):
        response = request(f'https://api.cloudflare.com/client/v4/accounts/{ACCOUNT}/d1/database/{DB}/query', cloudflare_token(), {'sql': sql, 'params': params})
        if not response.get('success') or any(not part.get('success') for part in response.get('result', [])):
            raise RuntimeError('D1 audience query rejected')
        return response['result'][0]['results']
    return readout(query, end or dt.datetime.now(dt.timezone.utc))


def android(start, end):
    token = signed_token('google-play')
    base = f'https://playdeveloperreporting.googleapis.com/v1beta1/apps/{APP}/'
    result = {}
    for name, metric in [('crashRateMetricSet', 'crashRate'), ('anrRateMetricSet', 'anrRate')]:
        metadata = request(base + name, token)
        freshness = next((x['latestEndTime'] for x in metadata.get('freshnessInfo', {}).get('freshnesses', []) if x['aggregationPeriod'] == 'DAILY'), None)
        entry = {'freshness': freshness, 'rows': [], 'timezone': 'America/Los_Angeles'}
        if freshness:
            available_end = min(end, dt.date(freshness['year'], freshness['month'], freshness['day']))
            if available_end > start:
                def date_object(d):
                    return {'year': d.year, 'month': d.month, 'day': d.day, 'timeZone': {'id': 'America/Los_Angeles'}}
                payload = {'timelineSpec': {'aggregationPeriod': 'DAILY', 'startTime': date_object(start), 'endTime': date_object(available_end)}, 'metrics': [metric, 'distinctUsers'], 'dimensions': ['versionCode'], 'pageSize': 1000}
                while True:
                    response = request(base + name + ':query', token, payload)
                    entry['rows'].extend(response.get('rows', []))
                    if not response.get('nextPageToken'):
                        break
                    payload['pageToken'] = response['nextPageToken']
                entry['queried_end_exclusive'] = str(available_end)
        entry['coverage'] = 'reported_rows' if entry['rows'] else 'no_reportable_rows_not_zero_crashes'
        result[name] = entry
    result['caveat'] = 'OS_PUBLIC is an OS cohort, not proof of production track. Native gameplay consent defaults Off.'
    return result


def download(url, token=None):
    if urllib.parse.urlparse(url).scheme != 'https':
        raise RuntimeError('Non-HTTPS report URL rejected')
    headers = {'Authorization': 'Bearer ' + token} if token else {}
    try:
        with urllib.request.urlopen(urllib.request.Request(url, headers=headers), timeout=60) as response:
            data = response.read(32 * 1024 * 1024 + 1)
        if len(data) > 32 * 1024 * 1024:
            raise RuntimeError('Report exceeds bounded download size')
        return data
    except urllib.error.HTTPError as error:
        raise RuntimeError('HTTP ' + str(error.code)) from None


def report_rows(data, delimiter=','):
    if data.startswith(b'\x1f\x8b'):
        data = gzip.decompress(data)
    encoding = 'utf-16' if data.startswith((b'\xff\xfe', b'\xfe\xff')) else 'utf-8-sig'
    return list(csv.DictReader(io.StringIO(data.decode(encoding)), delimiter=delimiter))


def android_store(start, end):
    # Bulk storage permission propagation is independent of vitals. Use the
    # existing account credential whose Waddle report access was verified.
    token = signed_token('google-play-reporting', 'https://www.googleapis.com/auth/devstorage.read_only')
    base = f'https://storage.googleapis.com/storage/v1/b/{PLAY_BUCKET}/o'
    months = sorted({(start + dt.timedelta(days=i)).strftime('%Y%m') for i in range((end-start).days)})
    files = []
    names = [name for month in months for name in [
        f'stats/installs/installs_{APP}_{month}_overview.csv',
        f'stats/store_performance/store_performance_{APP}_{month}_country.csv']]
    for name in names:
        # One breakdown per report; never combine country and traffic-source totals.
        url = base + '?' + urllib.parse.urlencode({'prefix': name})
        response = request(url, token)
        for item in response.get('items', []):
            if item['name'] != name:
                continue
            data = download(base + '/' + urllib.parse.quote(name, safe='') + '?alt=media', token)
            rows = report_rows(data)
            selected = [row for row in rows if str(start) <= row.get('Date', '') < str(end)]
            if any(row.get('Package name', row.get('Package Name')) != APP for row in selected):
                raise RuntimeError('Unexpected package in Google report')
            files.append({'name': name, 'updated': item.get('updated'), 'latest_date': max((r.get('Date', '') for r in rows), default=None), 'rows': selected})
    return {'files': files, 'coverage': 'reported_rows' if any(f['rows'] for f in files) else 'no_reportable_rows_not_zero_installs',
            'definition': 'Google Play monthly install overview and store-performance country breakdown, daily rows. Typically lags 3–7 days. Installed audience is a snapshot, not DAU; do not sum audience across dates. Store visitors/acquisitions are not people across dates; preserve source definitions and do not combine alternate breakdowns. No production-track claim from this export.'}


def apple_pages(url, token):
    seen = set()
    while url:
        if not url.startswith('https://api.appstoreconnect.apple.com/v1/') or url in seen:
            raise RuntimeError('Invalid Apple pagination URL')
        seen.add(url)
        if len(seen) > 100:
            raise RuntimeError('Apple pagination exceeded bound')
        response = request(url, token)
        yield from response.get('data', [])
        url = response.get('links', {}).get('next')


def latest_apple_dates(instances, start, end):
    """Replace each event-date partition on correction; never add two instances."""
    selected = {}
    for processing_date, rows in sorted(instances, key=lambda x: x[0]):
        partitions = {}
        for row in rows:
            day = row.get('Date', '')
            if str(start) <= day < str(end):
                if row.get('App Apple Identifier') != APPLE_APP:
                    raise RuntimeError('Unexpected app in Apple report')
                partitions.setdefault(day, []).append(row)
        for day, values in partitions.items():
            selected[day] = {'processing_date': processing_date, 'rows': values}
    return selected


def apple(start, end):
    token = signed_token('apple-analytics')
    base = 'https://api.appstoreconnect.apple.com/v1/'
    requests = list(apple_pages(base + f'apps/{APPLE_APP}/analyticsReportRequests', token))
    active = [r for r in requests if r['attributes'].get('accessType') == 'ONGOING' and not r['attributes'].get('stoppedDueToInactivity')]
    result = {'ongoing_request_ids': [r['id'] for r in active], 'reports': {},
              'coverage': 'awaiting_first_reports' if active else 'ongoing_request_missing_or_stopped',
              'definition': 'Apple standard daily reports. New requests take 1–2 days. Sessions/crashes are opted-in and privacy-thresholded, not all users. Latest processing-date partition replaces earlier data. Never sum Unique Devices/Unique Counts across rows. Recent dates may be incomplete (downloads 2 days, usage 5 days). Missing rows are not zero.'}
    wanted = {'App Store Downloads', 'App Store Discovery and Engagement', 'App Sessions', 'App Crashes'}
    for req in active:
        for report in apple_pages(base + f"analyticsReportRequests/{req['id']}/reports", token):
            name = report['attributes']['name']
            if name not in wanted:
                continue
            instances = []
            url = base + f"analyticsReports/{report['id']}/instances?" + urllib.parse.urlencode({'filter[granularity]': 'DAILY', 'limit': 100})
            for instance in apple_pages(url, token):
                processing = instance['attributes']['processingDate']
                if processing < str(start):
                    continue
                rows = []
                for segment in apple_pages(base + f"analyticsReportInstances/{instance['id']}/segments", token):
                    attr = segment['attributes']
                    data = download(attr['url'])  # Signed report URL; never send the Apple API bearer token.
                    if attr.get('sizeInBytes') is not None and len(data) != attr['sizeInBytes']:
                        raise RuntimeError('Apple segment size mismatch')
                    if attr.get('checksum') and hashlib.md5(data).hexdigest() != attr['checksum']:
                        raise RuntimeError('Apple segment checksum mismatch')
                    rows.extend(report_rows(data, '\t'))
                instances.append((processing, rows))
            result['reports'][name] = latest_apple_dates(instances, start, end)
    if any(result['reports'].values()):
        result['coverage'] = 'reported_rows'
    elif result['reports']:
        result['coverage'] = 'no_reportable_rows_not_zero_activity'
    return result


def collect(start, end):
    if start >= end or end > dt.datetime.now(dt.timezone.utc).date() or (end-start).days > 31:
        raise ValueError('Use 1–31 completed UTC dates; end is exclusive')
    output = {'observed_at': dt.datetime.now(dt.timezone.utc).isoformat(), 'start': str(start), 'end_exclusive': str(end), 'sources': {}}
    for name, function in [('audience_24h', lambda start, end: audience_snapshot()), ('website', website), ('gameplay_web_ios_android', gameplay), ('android_vitals', android), ('android_store', android_store), ('ios_store', apple)]:
        try:
            output['sources'][name] = {'status': 'accessible', **function(start, end)}
        except Exception as error:
            # Do not leak credential paths, tokens, or provider response bodies.
            message = str(error) if isinstance(error, RuntimeError) else type(error).__name__
            output['sources'][name] = {'status': 'unavailable', 'error': message}
    return output


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--start', type=dt.date.fromisoformat)
    parser.add_argument('--end', type=dt.date.fromisoformat, default=dt.datetime.now(dt.timezone.utc).date())
    args = parser.parse_args()
    print(json.dumps(collect(args.start or args.end-dt.timedelta(days=7), args.end), indent=2))
