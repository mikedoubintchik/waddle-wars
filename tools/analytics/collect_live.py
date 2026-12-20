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
import subprocess
import time
import tomllib
import urllib.error
import urllib.parse
import urllib.request
from zoneinfo import ZoneInfo

ACCOUNT = '592217b354c4f0813d17c0818429ef93'
ZONE = '411f07fbcdee4a001764b7b6f6428e75'
DB = 'e1a8c064-8970-4691-bba7-6e9345411a38'
APP = 'com.blubberandbyte.waddlewars'
APPLE_APP = '6818416048'
PLAY_BUCKET = 'pubsite_prod_9132521315692749104'
NATIVE_CAMPAIGN = 'ww_native_pilot'
SECRETS = Path.home() / 'Library/Application Support/WaddleWarsSecrets/release'
WEBSITE_QA_ID_FILE = Path(__file__).resolve().parents[2] / 'docs/review/analytics-surface-production-20261102/production-test-identities.json'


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
            config = tomllib.loads(path.read_text())
            token = config.get('oauth_token')
            if token:
                expiry = config.get('expiration_time')
                if expiry:
                    expires_at = dt.datetime.fromisoformat(expiry.replace('Z', '+00:00'))
                    if expires_at.tzinfo is None:
                        raise RuntimeError('Cloudflare OAuth expiry unreadable')
                    if expires_at <= dt.datetime.now(dt.timezone.utc) + dt.timedelta(minutes=5):
                        wrangler = Path(__file__).resolve().parents[2] / 'leaderboard/node_modules/.bin/wrangler'
                        if not wrangler.exists():
                            raise RuntimeError('Cloudflare OAuth expired; Wrangler unavailable')
                        try:
                            subprocess.run([str(wrangler), 'whoami'], check=True, stdin=subprocess.DEVNULL,
                                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                                           timeout=30, env={**os.environ, 'CI': '1'})
                        except (subprocess.CalledProcessError, subprocess.TimeoutExpired):
                            raise RuntimeError('Cloudflare OAuth refresh failed') from None
                        config = tomllib.loads(path.read_text())
                        token = config.get('oauth_token')
                        expiry = config.get('expiration_time')
                        if not token or not expiry or dt.datetime.fromisoformat(expiry.replace('Z', '+00:00')) <= dt.datetime.now(dt.timezone.utc):
                            raise RuntimeError('Cloudflare OAuth refresh did not renew token')
                return token
    raise RuntimeError('Cloudflare credential unavailable')


def cloudflare_stamp(value):
    if isinstance(value, dt.datetime):
        return value.astimezone(dt.timezone.utc).isoformat(timespec='milliseconds').replace('+00:00', 'Z')
    return str(value) + 'T00:00:00Z'


def website_day(start, end):
    query = '''{viewer {zones(filter:{zoneTag:"%s"}) {httpRequestsAdaptiveGroups(limit:100,filter:{datetime_geq:"%s",datetime_lt:"%s",requestSource:"eyeball"}) {count dimensions {date clientRequestHTTPHost} sum {visits}}}}}''' % (ZONE, cloudflare_stamp(start), cloudflare_stamp(end))
    response = request('https://api.cloudflare.com/client/v4/graphql', cloudflare_token(), {'query': query})
    if response.get('errors'):
        if any('rate limit' in str(error.get('message', '')).lower() for error in response['errors']):
            raise RuntimeError('Cloudflare GraphQL rate limit')
        raise RuntimeError('Cloudflare GraphQL rejected query')
    rows = response['data']['viewer']['zones'][0]['httpRequestsAdaptiveGroups']
    if len(rows) >= 100:
        raise RuntimeError('Cloudflare result may be truncated')
    return {'rows': rows, 'definition': 'Cloudflare estimated edge visits/requests; includes bots and QA, not people. Separate website hosts from play host.'}


def website_traffic_24h(end=None):
    end = end or dt.datetime.now(dt.timezone.utc)
    if end.tzinfo is None or end.utcoffset() is None:
        raise ValueError('A timezone-aware reporting instant is required')
    start = end - dt.timedelta(hours=24)
    rows = website_day(start, end)['rows']
    hosts = {'waddlewars.io': 0, 'www.waddlewars.io': 0, 'play.waddlewars.io': 0}
    for row in rows:
        host = row.get('dimensions', {}).get('clientRequestHTTPHost')
        if host in hosts:
            hosts[host] += row.get('sum', {}).get('visits', 0)
    return {'window': {'start_inclusive': cloudflare_stamp(start), 'end_exclusive': cloudflare_stamp(end),
                       'local_start': start.astimezone(ZoneInfo('America/New_York')).isoformat(),
                       'local_end': end.astimezone(ZoneInfo('America/New_York')).isoformat()},
            'marketing_edge_visits': hosts['waddlewars.io'] + hosts['www.waddlewars.io'],
            'play_edge_visits': hosts['play.waddlewars.io'], 'visits_by_host': hosts,
            'definition': 'Estimated edge visits; includes bots and QA, not people. Marketing apex/www and play host remain separate. Cross-host visits may overlap.'}


def _qa_identities(qa, single_key, list_key):
    """Return deduplicated operator installation IDs from single and list keys."""
    seen = set()
    ids = []
    single = qa.get(single_key)
    if isinstance(single, str) and single and single not in seen:
        seen.add(single)
        ids.append(single)
    for item in qa.get(list_key) or []:
        if isinstance(item, str) and item and item not in seen:
            seen.add(item)
            ids.append(item)
    return ids


def _install_exclusion(column, ids):
    if not ids:
        return ''
    placeholders = ','.join('?' for _ in ids)
    return f' AND ({column} IS NULL OR {column} NOT IN ({placeholders}))'


def _d1_query(sql, params, error_message='D1 query rejected'):
    response = request(f'https://api.cloudflare.com/client/v4/accounts/{ACCOUNT}/d1/database/{DB}/query',
                       cloudflare_token(), {'sql': sql, 'params': params})
    if not response.get('success') or any(not result.get('success') for result in response.get('result', [])):
        raise RuntimeError(error_message)
    return response['result'][0]['results']


def website_actions_24h(end=None):
    end = end or dt.datetime.now(dt.timezone.utc)
    if end.tzinfo is None or end.utcoffset() is None:
        raise ValueError('A timezone-aware reporting instant is required')
    start = end - dt.timedelta(hours=24)
    qa = json.loads(WEBSITE_QA_ID_FILE.read_text()) if WEBSITE_QA_ID_FILE.exists() else {}
    operators = _qa_identities(qa, 'website', 'website_ids')
    exclusion = _install_exclusion('install_id', operators)
    sql = '''WITH per_session AS (
        SELECT session_id,
          SUM(CASE WHEN event='website_visit' THEN 1 ELSE 0 END) visits,
          SUM(CASE WHEN event='cta_click' AND destination='app_store' THEN 1 ELSE 0 END) app_store_clicks,
          SUM(CASE WHEN event='cta_click' AND destination='google_play' THEN 1 ELSE 0 END) google_play_clicks,
          SUM(CASE WHEN event='cta_click' AND destination='play_browser' THEN 1 ELSE 0 END) play_browser_clicks
        FROM analytics_events WHERE environment='production' AND surface='website'
        AND received_at >= ? AND received_at < ?''' + exclusion + '''
        AND event IN ('website_visit','cta_click') GROUP BY session_id
    ) SELECT COALESCE(SUM(visits),0) tracked_site_visits,
        COUNT(CASE WHEN visits>0 THEN 1 END) visit_sessions,
        COUNT(CASE WHEN visits>0 AND app_store_clicks+google_play_clicks+play_browser_clicks>0 THEN 1 END) clicked_visit_sessions,
        COALESCE(SUM(app_store_clicks),0) app_store_clicks,
        COALESCE(SUM(google_play_clicks),0) google_play_clicks,
        COALESCE(SUM(play_browser_clicks),0) play_browser_clicks FROM per_session'''
    params = [cloudflare_stamp(start), cloudflare_stamp(end)] + operators
    response = request(f'https://api.cloudflare.com/client/v4/accounts/{ACCOUNT}/d1/database/{DB}/query',
                       cloudflare_token(), {'sql': sql, 'params': params})
    if not response.get('success') or any(not result.get('success') for result in response.get('result', [])):
        raise RuntimeError('D1 website actions query rejected')
    row = response['result'][0]['results'][0]
    clicks = {'app_store': row['app_store_clicks'], 'google_play': row['google_play_clicks'],
              'play_browser': row['play_browser_clicks']}
    visit_sessions = row['visit_sessions']
    return {'window': {'start_inclusive': cloudflare_stamp(start), 'end_exclusive': cloudflare_stamp(end),
                       'local_start': start.astimezone(ZoneInfo('America/New_York')).isoformat(),
                       'local_end': end.astimezone(ZoneInfo('America/New_York')).isoformat()},
            'tracked_site_visits': row['tracked_site_visits'], 'visit_sessions': visit_sessions,
            'clicked_visit_sessions': row['clicked_visit_sessions'],
            'cta_click_through_rate': row['clicked_visit_sessions']/visit_sessions if visit_sessions else None,
            'outbound_clicks': clicks, 'known_operator_excluded': bool(operators),
            'definition': 'Tracked page visits, outbound CTA clicks, and same-session click-through among tracked visit sessions. Clicks show intent, not confirmed browser plays or store installs; other QA may remain.'}


def website_to_game_24h(end=None):
    """Count ordered, token-matched website clicks, game starts, and first runs."""
    end = end or dt.datetime.now(dt.timezone.utc)
    if end.tzinfo is None or end.utcoffset() is None:
        raise ValueError('A timezone-aware reporting instant is required')
    start = end - dt.timedelta(hours=24)
    qa = json.loads(WEBSITE_QA_ID_FILE.read_text()) if WEBSITE_QA_ID_FILE.exists() else {}
    site_ops = _qa_identities(qa, 'website', 'website_ids')
    game_ops = _qa_identities(qa, 'web_app', 'web_app_ids')
    site_exclusion = _install_exclusion('c.install_id', site_ops)
    game_exclusion = _install_exclusion('g.install_id', game_ops)
    run_exclusion = _install_exclusion('r.install_id', game_ops)
    sql = '''WITH clicks AS (
      SELECT c.referral_id, MIN(c.received_at) click_at, MIN(c.source) source,
        MIN(c.medium) medium, MIN(c.campaign) campaign
      FROM analytics_events c WHERE c.environment='production' AND c.surface='website'
        AND c.event='cta_click' AND c.destination='play_browser' AND c.referral_id IS NOT NULL
        AND c.received_at >= ? AND c.received_at < ?''' + site_exclusion + '''
      GROUP BY c.referral_id
    ), qualified AS (
      SELECT c.source, c.medium,
        EXISTS (SELECT 1 FROM analytics_events g WHERE g.referral_id=c.referral_id
          AND g.environment='production' AND g.surface='web_app' AND g.event='session_start'
          AND g.source=c.source AND COALESCE(g.medium,'')=COALESCE(c.medium,'')
          AND COALESCE(g.campaign,'')=COALESCE(c.campaign,'')
          AND g.received_at >= c.click_at
          AND g.received_at < strftime('%Y-%m-%dT%H:%M:%fZ',c.click_at,'+30 minutes')
          AND g.received_at < ?''' + game_exclusion + ''') started,
        EXISTS (SELECT 1 FROM analytics_events g JOIN analytics_events r
          ON r.referral_id=g.referral_id AND r.session_id=g.session_id
          AND r.install_id=g.install_id AND r.environment='production'
          AND r.surface='web_app' AND r.event='run_start'
          AND r.received_at >= g.received_at AND r.received_at < ?''' + run_exclusion + '''
          WHERE g.referral_id=c.referral_id AND g.environment='production'
          AND g.surface='web_app' AND g.event='session_start'
          AND g.source=c.source AND COALESCE(g.medium,'')=COALESCE(c.medium,'')
          AND COALESCE(g.campaign,'')=COALESCE(c.campaign,'')
          AND g.received_at >= c.click_at
          AND g.received_at < strftime('%Y-%m-%dT%H:%M:%fZ',c.click_at,'+30 minutes')
          AND g.received_at < ?''' + game_exclusion + ''') ran
      FROM clicks c
    ) SELECT COALESCE(source,'unknown') source, COALESCE(medium,'unknown') medium,
        COUNT(*) tokenized_clicks, SUM(started) matched_game_starts,
        SUM(ran) matched_first_runs FROM qualified GROUP BY source,medium ORDER BY tokenized_clicks DESC,source,medium'''
    params = (
        [cloudflare_stamp(start), cloudflare_stamp(end)] + site_ops
        + [cloudflare_stamp(end)] + game_ops
        + [cloudflare_stamp(end)] + game_ops
        + [cloudflare_stamp(end)] + game_ops
    )
    response = request(f'https://api.cloudflare.com/client/v4/accounts/{ACCOUNT}/d1/database/{DB}/query',
                       cloudflare_token(), {'sql': sql, 'params': params})
    if not response.get('success') or any(not result.get('success') for result in response.get('result', [])):
        raise RuntimeError('D1 website-to-game query rejected')
    rows = response['result'][0]['results']
    clicks = sum(row['tokenized_clicks'] for row in rows)
    starts = sum(row['matched_game_starts'] for row in rows)
    runs = sum(row['matched_first_runs'] for row in rows)
    return {'window': {'start_inclusive': cloudflare_stamp(start), 'end_exclusive': cloudflare_stamp(end),
                       'local_start': start.astimezone(ZoneInfo('America/New_York')).isoformat(),
                       'local_end': end.astimezone(ZoneInfo('America/New_York')).isoformat()},
            'tokenized_browser_clicks': clicks, 'matched_game_starts': starts,
            'matched_first_runs': runs,
            'click_to_game_start_rate': starts/clicks if clicks else None,
            'click_to_first_run_rate': runs/clicks if clicks else None,
            'sources': rows, 'known_operator_excluded': bool(site_ops and game_ops),
            'definition': 'Observed short-lived click-token matches: website browser CTA, then game session start, then run start in the same game session within 30 minutes. Client events are not independently verified customers. Store clicks and installs are separate.'}


def web_acquisition_24h(end=None):
    """Aggregate 24h production web acquisition by landing page, source, and edge country."""
    end = end or dt.datetime.now(dt.timezone.utc)
    if end.tzinfo is None or end.utcoffset() is None:
        raise ValueError('A timezone-aware reporting instant is required')
    start = end - dt.timedelta(hours=24)
    qa = json.loads(WEBSITE_QA_ID_FILE.read_text()) if WEBSITE_QA_ID_FILE.exists() else {}
    site_ops = _qa_identities(qa, 'website', 'website_ids')
    game_ops = _qa_identities(qa, 'web_app', 'web_app_ids')
    web_ops = list(dict.fromkeys(site_ops + game_ops))
    site_exclusion = _install_exclusion('install_id', site_ops)
    web_exclusion = _install_exclusion('install_id', web_ops)
    window_params = [cloudflare_stamp(start), cloudflare_stamp(end)]

    page_sql = (
        "SELECT COALESCE(build, 'unknown') build,"
        " SUM(CASE WHEN event='website_visit' THEN 1 ELSE 0 END) website_visits,"
        " SUM(CASE WHEN event='cta_click' THEN 1 ELSE 0 END) cta_clicks,"
        " COUNT(DISTINCT CASE WHEN event='website_visit' THEN session_id END) visit_sessions"
        " FROM analytics_events WHERE environment='production' AND surface='website'"
        " AND received_at >= ? AND received_at < ?" + site_exclusion +
        " AND event IN ('website_visit','cta_click')"
        " GROUP BY COALESCE(build, 'unknown') ORDER BY website_visits DESC, cta_clicks DESC, build"
    )
    by_page = _d1_query(page_sql, window_params + site_ops, 'D1 web acquisition by_page query rejected')

    breakdowns = {}
    for field in ('source', 'country'):
        sql = (
            f"SELECT COALESCE({field}, 'unknown') {field},"
            " COUNT(*) events,"
            " COUNT(DISTINCT session_id) sessions,"
            " SUM(CASE WHEN surface='website' AND event='website_visit' THEN 1 ELSE 0 END) website_visits,"
            " SUM(CASE WHEN surface='website' AND event='cta_click' THEN 1 ELSE 0 END) cta_clicks,"
            " COUNT(DISTINCT CASE WHEN surface='web_app' THEN session_id END) web_app_sessions"
            " FROM analytics_events WHERE environment='production' AND surface IN ('website','web_app')"
            " AND received_at >= ? AND received_at < ?" + web_exclusion +
            f" GROUP BY COALESCE({field}, 'unknown') ORDER BY sessions DESC, events DESC, {field}"
        )
        breakdowns[field] = _d1_query(sql, window_params + web_ops, f'D1 web acquisition by_{field} query rejected')

    totals_sql = (
        "SELECT"
        " COUNT(*) events,"
        " COUNT(DISTINCT session_id) sessions,"
        " SUM(CASE WHEN surface='website' AND event='website_visit' THEN 1 ELSE 0 END) website_visits,"
        " SUM(CASE WHEN surface='website' AND event='cta_click' THEN 1 ELSE 0 END) cta_clicks,"
        " COUNT(DISTINCT CASE WHEN surface='web_app' THEN session_id END) web_app_sessions"
        " FROM analytics_events WHERE environment='production' AND surface IN ('website','web_app')"
        " AND received_at >= ? AND received_at < ?" + web_exclusion
    )
    totals_rows = _d1_query(totals_sql, window_params + web_ops, 'D1 web acquisition totals query rejected')
    totals = totals_rows[0] if totals_rows else {
        'events': 0, 'sessions': 0, 'website_visits': 0, 'cta_clicks': 0, 'web_app_sessions': 0,
    }

    return {
        'window': {
            'start_inclusive': cloudflare_stamp(start),
            'end_exclusive': cloudflare_stamp(end),
            'local_start': start.astimezone(ZoneInfo('America/New_York')).isoformat(),
            'local_end': end.astimezone(ZoneInfo('America/New_York')).isoformat(),
        },
        'totals': totals,
        'by_page': by_page,
        'by_source': breakdowns['source'],
        'by_country': breakdowns['country'],
        'known_operator_excluded': bool(web_ops),
        'definition': '24h production web acquisition across website and web_app surfaces (overall distinct totals plus landing build, attribution source, and coarse edge country; QA and known operator IDs excluded). Counts reflect tracked events/sessions, not unique people; a session spanning multiple countries may appear in more than one by_country row.',
    }


def website(start, end):
    # A seven-date query with a bounded row limit uses less GraphQL budget
    # than seven separate calls. Read recent chunks first under rate limits.
    rows = []
    failures = []
    cursor = end
    while cursor > start:
        chunk_start = max(start, cursor - dt.timedelta(days=7))
        try:
            result = website_day(chunk_start, cursor)
            rows.extend(result['rows'])
        except RuntimeError as error:
            days = [chunk_start + dt.timedelta(days=offset) for offset in range((cursor-chunk_start).days)]
            failures.extend({'date': str(day), 'error': str(error)} for day in days)
            if str(error) in ('HTTP 429', 'Cloudflare GraphQL rate limit'):
                older_days = [start + dt.timedelta(days=offset) for offset in range((chunk_start-start).days)]
                failures.extend({'date': str(day), 'error': str(error)} for day in older_days)
                break
        cursor = chunk_start
    rows.sort(key=lambda row: row.get('dimensions', {}).get('date', row.get('day', '')))
    failures.sort(key=lambda failure: failure['date'])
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
    result['caveat'] = 'OS_PUBLIC is an OS cohort, not proof of production track. Native builds 1.2.1+ use required first-party product measurement (earlier builds retain optional settings).'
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


def google_store_file(base, token, name, start, end):
    response = request(base + '?' + urllib.parse.urlencode({'prefix': name}), token)
    item = next((item for item in response.get('items', []) if item['name'] == name), None)
    if item is None:
        return None
    data = download(base + '/' + urllib.parse.quote(name, safe='') + '?alt=media', token)
    rows = report_rows(data)
    if any(row.get('Package name', row.get('Package Name')) != APP for row in rows):
        raise RuntimeError('Unexpected package in Google report')
    in_window = [row for row in rows if str(start) <= row['Date'] < str(end)]
    return {'name': name, 'updated': item.get('updated'), 'latest_date': max((r['Date'] for r in rows), default=None),
            'latest_in_window_date': max((r['Date'] for r in in_window), default=None),
            'rows': in_window}


def store_report_error(error):
    # Never expose URLs, private credential paths, or downloaded data in errors.
    return str(error) if isinstance(error, RuntimeError) else type(error).__name__


def campaign_conversion_counts(metric, observations, source_coverage, latest_source_date, latest_processing_date=None):
    """Count only disclosed rows from one store breakdown. An absent day stays unknown."""
    daily = {}
    incomplete_days = set()
    for day, raw_count in observations:
        if day and isinstance(raw_count, str) and raw_count.isascii() and raw_count.isdecimal():
            daily[day] = daily.get(day, 0) + int(raw_count)
        else:
            incomplete_days.add(day)
    for day in incomplete_days:
        daily.pop(day, None)

    if source_coverage in ('unavailable', 'report_unavailable'):
        coverage = 'unavailable'
    elif incomplete_days or source_coverage == 'partial':
        coverage = 'partial'
    else:
        coverage = 'reported_rows' if daily else 'no_reportable_rows'
    return {'metric': metric, 'coverage': coverage, 'daily': dict(sorted(daily.items())),
            'reported_count': sum(daily.values()) if coverage == 'reported_rows' else None,
            'latest_reported_date': max(daily, default=None), 'latest_source_date': latest_source_date,
            'latest_processing_date': latest_processing_date}


def android_store(start, end):
    # Bulk storage permission propagation is independent of vitals. Use the
    # existing account credential whose Waddle report access was verified.
    token = signed_token('google-play-reporting', 'https://www.googleapis.com/auth/devstorage.read_only')
    base = f'https://storage.googleapis.com/storage/v1/b/{PLAY_BUCKET}/o'
    months = sorted({(start + dt.timedelta(days=i)).strftime('%Y%m') for i in range((end-start).days)})
    files = []
    missing_files = []
    file_errors = {}
    names = [name for month in months for name in [
        f'stats/installs/installs_{APP}_{month}_overview.csv',
        f'stats/installs/installs_{APP}_{month}_country.csv',
        f'stats/store_performance/store_performance_{APP}_{month}_country.csv']]
    for name in names:
        try:
            report = google_store_file(base, token, name, start, end)
            if report is None:
                missing_files.append(name)
                continue
            files.append(report)
        except Exception as error:
            if isinstance(error, RuntimeError) and 'Unexpected package' in str(error):
                raise
            file_errors[name] = store_report_error(error)
    campaign = {'source': 'chatgpt', 'campaign': NATIVE_CAMPAIGN, 'files': [], 'missing_months': [], 'errors': {},
                'definition': 'Separate traffic-source breakdown, never additive with country totals. Google may delay, suppress or group small campaigns under Other. Missing rows do not establish zero installs. Acquisitions do not establish first gameplay.'}
    for month in months:
        name = f'stats/store_performance/store_performance_{APP}_{month}_traffic_source.csv'
        try:
            report = google_store_file(base, token, name, start, end)
            if report is None:
                campaign['missing_months'].append(month)
                continue
            report['rows'] = [row for row in report['rows']
                              if row['UTM source'] == campaign['source'] and row['UTM campaign'] == NATIVE_CAMPAIGN]
            campaign['files'].append(report)
        except Exception as error:
            campaign['errors'][month] = store_report_error(error)
    if campaign['errors'] or campaign['missing_months']:
        campaign['coverage'] = 'partial' if campaign['files'] else 'unavailable'
    elif any(report['rows'] for report in campaign['files']):
        campaign['coverage'] = 'reported_campaign_rows'
    else:
        campaign['coverage'] = 'no_reportable_campaign_rows'
    campaign_files = campaign['files']
    campaign['conversions'] = campaign_conversion_counts(
        'store_listing_acquisitions',
        ((row.get('Date'), row.get('Store listing acquisitions')) for report in campaign_files for row in report['rows']),
        campaign['coverage'], max((f['latest_date'] for f in campaign_files if f.get('latest_date')), default=None))
    if file_errors:
        coverage = 'partial' if files else 'unavailable'
    elif any(f['rows'] for f in files):
        coverage = 'reported_rows'
    else:
        coverage = 'no_reportable_rows_not_zero_installs'
    return {'files': files, 'missing_files': missing_files, 'file_errors': file_errors, 'native_campaign': campaign, 'coverage': coverage,
            'definition': 'Google Play monthly install overview, country installs, and store-performance country breakdown, daily rows. Typically lags 3–7 days. Installed audience is a snapshot, not DAU; do not sum audience across dates. Store visitors/acquisitions are not people across dates; preserve source definitions and do not combine alternate breakdowns. No production-track claim from this export.'}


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


def apple_daily_partitions(base, report_id, token, start, end):
    instances = []
    latest_processing = None
    url = base + f'analyticsReports/{report_id}/instances?' + urllib.parse.urlencode({'filter[granularity]': 'DAILY', 'limit': 100})
    for instance in apple_pages(url, token):
        processing = instance['attributes']['processingDate']
        if latest_processing is None or processing > latest_processing:
            latest_processing = processing
        if processing < str(start):
            continue
        rows = []
        for segment in apple_pages(base + f"analyticsReportInstances/{instance['id']}/segments", token):
            attr = segment['attributes']
            data = download(attr['url'])  # Never send the Apple API bearer token to a signed segment URL.
            if attr.get('sizeInBytes') is not None and len(data) != attr['sizeInBytes']:
                raise RuntimeError('Apple segment size mismatch')
            if attr.get('checksum') and hashlib.md5(data).hexdigest() != attr['checksum']:
                raise RuntimeError('Apple segment checksum mismatch')
            rows.extend(report_rows(data, '\t'))
        instances.append((processing, rows))
    return latest_apple_dates(instances, start, end), latest_processing


def apple(start, end):
    token = signed_token('apple-analytics')
    base = 'https://api.appstoreconnect.apple.com/v1/'
    requests = list(apple_pages(base + f'apps/{APPLE_APP}/analyticsReportRequests', token))
    active = [r for r in requests if r['attributes'].get('accessType') == 'ONGOING' and not r['attributes'].get('stoppedDueToInactivity')]
    result = {'ongoing_request_ids': [r['id'] for r in active], 'reports': {},
              'coverage': 'awaiting_first_reports' if active else 'ongoing_request_missing_or_stopped',
              'definition': 'Apple standard daily reports. New requests take 1–2 days. Sessions/crashes are opted-in and privacy-thresholded, not all users. Latest processing-date partition replaces earlier data. Never sum Unique Devices/Unique Counts across rows. Recent dates may be incomplete (downloads 2 days, usage 5 days). Missing rows are not zero.'}
    # Keep the existing public report keys; Apple returns distinct standard/detailed report names.
    standard_names = {
        'App Store Downloads': ('App Downloads Standard', 'App Store Downloads Standard', 'App Store Downloads'),
        'App Store Discovery and Engagement': ('App Store Discovery and Engagement Standard', 'App Store Discovery and Engagement'),
        'App Sessions': ('App Sessions Standard', 'App Sessions'),
        'App Crashes': ('App Crashes', 'App Crashes Standard'),
    }
    report_ids = {}
    for req in active:
        for report in apple_pages(base + f"analyticsReportRequests/{req['id']}/reports", token):
            report_ids[report['attributes']['name']] = report['id']
    for key, aliases in standard_names.items():
        report_id = next((report_ids[name] for name in aliases if name in report_ids), None)
        if report_id:
            result['reports'][key], _ = apple_daily_partitions(base, report_id, token, start, end)
    if any(result['reports'].values()):
        result['coverage'] = 'reported_rows'
    elif result['reports']:
        result['coverage'] = 'no_reportable_rows_not_zero_activity'
    campaign = {'campaign': NATIVE_CAMPAIGN, 'reports': {},
                'definition': 'Separate campaign-token subset of detailed Apple reports; never add to standard totals. Privacy thresholds and reporting lag can withhold rows. Use Download Type to distinguish first-time downloads from updates and redownloads. Downloads do not establish first gameplay.'}
    for name in ('App Downloads Detailed', 'App Store Discovery and Engagement Detailed'):
        if name not in report_ids:
            campaign['reports'][name] = {'coverage': 'report_unavailable'}
            continue
        try:
            partitions, processing = apple_daily_partitions(base, report_ids[name], token, start, end)
            days = {}
            for day, partition in partitions.items():
                rows = [row for row in partition['rows'] if row['Campaign'] == NATIVE_CAMPAIGN]
                if rows:
                    # Preserve metrics and their dimensions without exposing third-party referrer names.
                    public_rows = [{key: value for key, value in row.items() if key != 'Source Info'} for row in rows]
                    days[day] = {'processing_date': partition['processing_date'], 'rows': public_rows}
            campaign['reports'][name] = {'coverage': 'reported_campaign_rows' if days else 'no_reportable_campaign_rows',
                                         'latest_processing_date': processing, 'latest_source_date': max(partitions, default=None),
                                         'days': days}
        except Exception as error:
            campaign['reports'][name] = {'coverage': 'unavailable', 'error': store_report_error(error)}
    downloads = campaign['reports']['App Downloads Detailed']
    first_time_counts = []
    for day, partition in downloads.get('days', {}).items():
        for row in partition['rows']:
            download_type = (row.get('Download Type') or '').strip().casefold()
            if download_type == 'first-time download':
                first_time_counts.append((day, row.get('Counts')))
            elif not download_type:
                first_time_counts.append((day, None))
    campaign['conversions'] = campaign_conversion_counts(
        'first_time_downloads', first_time_counts, downloads['coverage'],
        downloads.get('latest_source_date'), downloads.get('latest_processing_date'))
    result['native_campaign'] = campaign
    return result


def web_funnel_30d(end=None):
    """Operator-excluded 30-day web_app funnel including loader_stage breakdown."""
    end = end or dt.datetime.now(dt.timezone.utc)
    if end.tzinfo is None or end.utcoffset() is None:
        raise ValueError('A timezone-aware reporting instant is required')
    start = end - dt.timedelta(days=30)
    qa = json.loads(WEBSITE_QA_ID_FILE.read_text()) if WEBSITE_QA_ID_FILE.exists() else {}
    game_ops = _qa_identities(qa, 'web_app', 'web_app_ids')
    exclusion = _install_exclusion('install_id', game_ops)
    sql = '''SELECT session_id, install_id, build, event, source, code, reason, duration_ms, received_at
      FROM analytics_events
      WHERE environment='production' AND surface='web_app'
        AND received_at >= ? AND received_at < ?''' + exclusion + '''
      ORDER BY received_at ASC'''
    rows = _d1_query(sql, [cloudflare_stamp(start), cloudflare_stamp(end)] + game_ops, 'D1 web funnel query rejected')
    by_session = {}
    for row in rows:
        sid = row.get('session_id')
        if not sid:
            continue
        by_session.setdefault(sid, []).append(row)

    def summarize(session_map):
        menu_ready = 0
        load_starts = 0
        run_installs = set()
        run_end_installs = set()
        err_sessions = 0
        err_reasons = {}
        stage_counts = {}
        silent_drops = 0
        by_source = {}
        for events in session_map.values():
            names = {e['event'] for e in events}
            src = events[0].get('source') or 'unknown'
            bucket = by_source.setdefault(src, {'sessions': 0, 'load_starts': 0, 'menu_ready': 0, 'run_start_installs': set(), 'error_sessions': 0})
            bucket['sessions'] += 1
            if 'load_start' in names:
                load_starts += 1
                bucket['load_starts'] += 1
            if 'menu_ready' in names:
                menu_ready += 1
                bucket['menu_ready'] += 1
            for e in events:
                if e['event'] == 'run_start' and e.get('install_id'):
                    run_installs.add(e['install_id'])
                    bucket['run_start_installs'].add(e['install_id'])
                if e['event'] == 'run_end' and e.get('install_id'):
                    run_end_installs.add(e['install_id'])
                if e['event'] == 'loader_stage' and e.get('reason'):
                    stage_counts[e['reason']] = stage_counts.get(e['reason'], 0) + 1
            errs = [e for e in events if e['event'] == 'client_error']
            if errs:
                err_sessions += 1
                bucket['error_sessions'] += 1
                reason_key = errs[0].get('reason') or f"{errs[0].get('code') or 'unknown'}:null"
                err_reasons[reason_key] = err_reasons.get(reason_key, 0) + 1
            elif 'menu_ready' not in names:
                silent_drops += 1
        return {
            'sessions': len(session_map),
            'load_starts': load_starts,
            'menu_ready': menu_ready,
            'run_start_installs': len(run_installs),
            'run_end_installs': len(run_end_installs),
            'error_sessions': err_sessions,
            'silent_pre_menu_drops': silent_drops,
            'error_breakdown': dict(sorted(err_reasons.items())),
            'loader_stage_counts': dict(sorted(stage_counts.items())),
            'by_source': {
                k: {
                    'sessions': v['sessions'],
                    'load_starts': v['load_starts'],
                    'menu_ready': v['menu_ready'],
                    'run_start_installs': len(v['run_start_installs']),
                    'error_sessions': v['error_sessions'],
                } for k, v in sorted(by_source.items())
            },
        }

    latest_build = max((evs[0].get('build') or '' for evs in by_session.values()), default=None) or None
    latest_sessions = {sid: evs for sid, evs in by_session.items() if latest_build and evs[0].get('build') == latest_build}
    return {
        'window': {
            'start_inclusive': cloudflare_stamp(start),
            'end_exclusive': cloudflare_stamp(end),
            'local_start': start.astimezone(ZoneInfo('America/New_York')).isoformat(),
            'local_end': end.astimezone(ZoneInfo('America/New_York')).isoformat(),
        },
        'known_operator_excluded': bool(game_ops),
        'overall': summarize(by_session),
        'latest_build_id': latest_build,
        'latest_build': summarize(latest_sessions) if latest_build else None,
        'definition': 'Operator-excluded production web_app 30-day funnel from D1 analytics_events. Excludes all web_app_ids from production-test-identities.json.',
    }


def collect(start, end):
    if start >= end or end > dt.datetime.now(dt.timezone.utc).date() or (end-start).days > 31:
        raise ValueError('Use 1–31 completed UTC dates; end is exclusive')
    observed_at = dt.datetime.now(dt.timezone.utc)
    output = {'observed_at': observed_at.isoformat(), 'start': str(start), 'end_exclusive': str(end), 'sources': {}}
    for name, function in [('audience_24h', lambda start, end: audience_snapshot(observed_at)),
                           ('website_traffic_24h', lambda start, end: website_traffic_24h(observed_at)),
                           ('website_actions_24h', lambda start, end: website_actions_24h(observed_at)),
                           ('website_to_game_24h', lambda start, end: website_to_game_24h(observed_at)),
                           ('web_acquisition_24h', lambda start, end: web_acquisition_24h(observed_at)),
                           ('web_funnel_30d', lambda start, end: web_funnel_30d(observed_at)),
                           ('website', website), ('gameplay_web_ios_android', gameplay),
                           ('android_vitals', android), ('android_store', android_store), ('ios_store', apple)]:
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
