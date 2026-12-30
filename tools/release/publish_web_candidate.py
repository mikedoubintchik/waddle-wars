#!/usr/bin/env python3
"""Stage a verified immutable Web build; promote only with browser/gallery receipts."""
from pathlib import Path, PurePosixPath
from urllib.parse import quote
import argparse
import concurrent.futures
import datetime
import hashlib
import http.client
import json
import mimetypes
import os
import re
import ssl
import subprocess
import threading
import time
import tomllib

import native_release as release_channels

ROOT = Path(__file__).resolve().parents[2]
WRANGLER = ROOT / 'leaderboard/node_modules/.bin/wrangler'
CONFIG = ROOT / 'web-host/wrangler.toml'
PLAY_HOST = 'play.waddlewars.io'
R2_API_HOST = 'api.cloudflare.com'
R2_BUCKET = 'waddle-wars-web'
SHARED_OUTFIT_PREFIX = 'shared/outfits/'
SHARED_OUTFIT_NAME_RE = re.compile(r'^body_[a-z0-9_]+\.webp$')
SHA256_RE = re.compile(r'^[0-9a-f]{64}$')
PREFLIGHT_WORKERS = 16
UPLOAD_WORKERS = 12
HTTP_RETRY_ATTEMPTS = 3
HTTP_RETRY_STATUSES = frozenset({429, 500, 502, 503, 504})
HTTP_BACKOFF_BASE = 0.5
READ_CHUNK_BYTES = 1024 * 1024

_TLS_CONTEXT = ssl.create_default_context()
_THREAD_LOCAL = threading.local()
_OPEN_CONNS_LOCK = threading.Lock()
_OPEN_CONNS = []


def sha(p):
    with p.open('rb') as f:
        return hashlib.file_digest(f, 'sha256').hexdigest()


def run(args, log):
    log.parent.mkdir(parents=True, exist_ok=True)
    p = subprocess.run([str(x) for x in args], cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    log.write_bytes(p.stdout)
    if p.returncode:
        raise RuntimeError(f'Command failed; inspect {log}')


def wrangler_executable():
    override = os.environ.get('WW_WRANGLER')
    if override is None:
        return WRANGLER
    path = Path(override)
    if not path.is_absolute() or not path.is_file() or not os.access(path, os.X_OK):
        raise ValueError('WW_WRANGLER must name an absolute executable file')
    return path


def _is_valid_shared_outfit_key(name, row):
    digest = row.get('sha256', '')
    return (
        bool(SHARED_OUTFIT_NAME_RE.fullmatch(name))
        and isinstance(digest, str)
        and bool(SHA256_RE.fullmatch(digest))
        and row.get('key') == f'{SHARED_OUTFIT_PREFIX}{digest}.webp'
    )


def validate_manifest(build, manifest):
    """Check the complete tree before any remote write, including nested files."""
    build_id = manifest['build_id']
    if not re.fullmatch(r'[A-Za-z0-9._-]{1,64}', build_id) or build_id in ('.', '..'):
        raise ValueError('Invalid build identifier')
    prefix = f'releases/{build_id}/'
    if manifest['prefix'] != prefix:
        raise ValueError('Release prefix does not match build identity')
    files = manifest['files']
    seen_keys = {}
    for name, row in files.items():
        relative = PurePosixPath(name)
        valid_key = row.get('key') == prefix + name or _is_valid_shared_outfit_key(name, row)
        if (not name or relative.is_absolute() or relative.as_posix() != name
                or any(part in ('.', '..') for part in relative.parts) or '\\' in name
                or not valid_key):
            raise ValueError(f'Unsafe release object path: {name}')
        key = row['key']
        prev_sha = seen_keys.get(key)
        if prev_sha is not None and (not key.startswith(SHARED_OUTFIT_PREFIX) or prev_sha != row['sha256']):
            raise ValueError(f'Unsafe release object path: {name}')
        seen_keys[key] = row['sha256']
        path = build / name
        if (path.is_symlink() or not path.is_file()
                or not path.resolve().is_relative_to(build.resolve())):
            raise ValueError(f'Missing or unsafe release file: {name}')
        if path.stat().st_size != row['bytes'] or sha(path) != row['sha256']:
            raise ValueError(f'Release file changed: {name}')
    actual = set()
    for path in build.rglob('*'):
        if path.is_symlink():
            raise ValueError(f'Symlink in release artifacts: {path}')
        if path.is_file():
            actual.add(path.relative_to(build).as_posix())
    if actual != set(files):
        raise ValueError('Release inventory does not match complete artifact tree')
    uploads = manifest['upload_names']
    if len(uploads) != len(set(uploads)):
        raise ValueError('Upload inventory must not contain duplicates')
    split_pack = 'index.pck.parts.json' in files
    expected_uploads = set(files) - ({'index.pck'} if split_pack else set())
    if set(uploads) != expected_uploads:
        raise ValueError('Upload inventory must include every artifact' + (' except reassembled index.pck' if split_pack else ''))
    if not {'index.html', 'index.pck'} <= set(files):
        raise ValueError('Release entrypoint or pack manifest missing')
    if not split_pack and files['index.pck']['bytes'] > 100 * 1024 * 1024:
        raise ValueError('Single-object pack exceeds 100 MiB upload limit')


def validate_public_leaderboard_candidate(candidate, manifest):
    """Both immutable staging and root promotion publish production-hosted bytes.

    Historical manifests remain readable by validate_manifest, but cannot be
    silently classified or written through a new publication operation.
    """
    required = {*release_channels.leaderboard_release_fields('production'), 'project_release_sha256'}
    if not required.issubset(manifest):
        raise ValueError('Production Web publication requires a complete explicit leaderboard channel binding')
    release_channels.verify_leaderboard_distribution(manifest, 'public_release')
    project = candidate / 'project'
    settings = project / 'project.godot'
    if (settings.is_symlink() or not settings.is_file()
            or not settings.resolve().is_relative_to(candidate.resolve())
            or not isinstance(manifest['project_release_sha256'], str)
            or not re.fullmatch(r'[0-9a-f]{64}', manifest['project_release_sha256'])
            or sha(settings) != manifest['project_release_sha256']):
        raise ValueError('Prepared production project differs from channel-bound candidate manifest')
    release_channels.verify_leaderboard_environment_binding(project, manifest, expected='production')


def _open_https_connection(host, timeout=30):
    return http.client.HTTPSConnection(host, port=443, timeout=timeout, context=_TLS_CONTEXT)


def _get_thread_conn(host, timeout=30):
    conns = getattr(_THREAD_LOCAL, 'conns', None)
    if conns is None:
        conns = {}
        _THREAD_LOCAL.conns = conns
    conn = conns.get(host)
    if conn is None:
        conn = _open_https_connection(host, timeout=timeout)
        conns[host] = conn
        with _OPEN_CONNS_LOCK:
            _OPEN_CONNS.append(conn)
    else:
        conn.timeout = timeout
    return conn


def _reset_thread_conn(host):
    conns = getattr(_THREAD_LOCAL, 'conns', None)
    if not conns:
        return
    conn = conns.pop(host, None)
    if conn is not None:
        try:
            conn.close()
        except Exception:
            pass


def close_thread_connections():
    with _OPEN_CONNS_LOCK:
        conns = list(_OPEN_CONNS)
        _OPEN_CONNS.clear()
    for conn in conns:
        try:
            conn.close()
        except Exception:
            pass
    if hasattr(_THREAD_LOCAL, 'conns'):
        _THREAD_LOCAL.conns.clear()


def _parse_iso_utc(raw):
    if not isinstance(raw, str) or not raw.strip():
        return None
    text = raw.strip()
    if text.endswith('Z'):
        text = text[:-1] + '+00:00'
    try:
        dt = datetime.datetime.fromisoformat(text)
    except ValueError:
        return None
    if dt.tzinfo is None:
        dt = dt.replace(tzinfo=datetime.timezone.utc)
    return dt.astimezone(datetime.timezone.utc)


def _read_account_id(config_path=CONFIG):
    try:
        text = Path(config_path).read_text(encoding='utf-8')
    except OSError:
        return ''
    match = re.search(r'^\s*account_id\s*=\s*"([0-9a-f]{32})"', text, re.M)
    return match.group(1) if match else ''


def _wrangler_config_candidates():
    home = Path.home()
    candidates = [home / 'Library/Preferences/.wrangler/config/default.toml']
    xdg = os.environ.get('XDG_CONFIG_HOME')
    if xdg:
        candidates.append(Path(xdg) / '.wrangler/config/default.toml')
    candidates.append(home / '.config/.wrangler/config/default.toml')
    return candidates


def resolve_r2_api_auth(config_path=CONFIG):
    """Return (account_id, bearer_token, source) when valid direct R2 REST auth exists."""
    account_id = _read_account_id(config_path)
    if not account_id:
        return None
    env_token = (os.environ.get('CLOUDFLARE_API_TOKEN') or '').strip()
    if env_token:
        return (account_id, env_token, 'env')
    now = datetime.datetime.now(datetime.timezone.utc)
    min_expiry = now + datetime.timedelta(seconds=60)
    for cfg in _wrangler_config_candidates():
        if not cfg.is_file():
            continue
        try:
            parsed = tomllib.loads(cfg.read_text(encoding='utf-8'))
        except (OSError, tomllib.TOMLDecodeError):
            continue
        token = parsed.get('oauth_token')
        if not isinstance(token, str) or not token.strip():
            continue
        exp_raw = parsed.get('expiration_time')
        if exp_raw is not None:
            exp = _parse_iso_utc(exp_raw)
            if exp is None or exp <= min_expiry:
                continue
        return (account_id, token.strip(), 'wrangler_oauth')
    return None


def _drain_response(resp):
    try:
        while resp.read(READ_CHUNK_BYTES):
            pass
    except Exception:
        pass


def _is_transient_transport_error(exc):
    return isinstance(exc, (
        http.client.HTTPException,
        ConnectionError,
        TimeoutError,
        ssl.SSLError,
        OSError,
    ))


def _stream_verify_get(key, expected_bytes, expected_sha256, *, allow_404=False, error_prefix='Release readback'):
    """Stream HTTPS GET from play.waddlewars.io into SHA-256 without redirects or temp files."""
    path = '/' + quote(key, safe='/')
    headers = {
        'Accept': '*/*',
        'Accept-Encoding': 'identity',
        'Cache-Control': 'no-cache',
        'Connection': 'keep-alive',
        'User-Agent': 'WaddleWarsReleaseVerify/1.0',
    }
    last_err = None
    for attempt in range(1, HTTP_RETRY_ATTEMPTS + 1):
        try:
            conn = _get_thread_conn(PLAY_HOST, timeout=120)
            conn.request('GET', path, headers=headers)
            resp = conn.getresponse()
            status = resp.status
            if allow_404 and status == 404:
                _drain_response(resp)
                return False
            if status in HTTP_RETRY_STATUSES and attempt < HTTP_RETRY_ATTEMPTS:
                _drain_response(resp)
                time.sleep(HTTP_BACKOFF_BASE * (3 ** (attempt - 1)))
                continue
            if status != 200:
                _drain_response(resp)
                if 300 <= status < 400:
                    _reset_thread_conn(PLAY_HOST)
                raise RuntimeError(f'{error_prefix} transport or HTTP response failed (HTTP {status})')
            hasher = hashlib.sha256()
            size = 0
            while True:
                remaining = expected_bytes + 1 - size
                chunk = resp.read(min(READ_CHUNK_BYTES, remaining))
                if not chunk:
                    break
                size += len(chunk)
                if size > expected_bytes:
                    _reset_thread_conn(PLAY_HOST)
                    raise ValueError('Immutable release object differs: ' + key)
                hasher.update(chunk)
            if size != expected_bytes or hasher.hexdigest() != expected_sha256:
                raise ValueError('Immutable release object differs: ' + key)
            return True
        except ValueError:
            raise
        except RuntimeError:
            raise
        except Exception as exc:
            _reset_thread_conn(PLAY_HOST)
            if _is_transient_transport_error(exc) and attempt < HTTP_RETRY_ATTEMPTS:
                last_err = exc
                time.sleep(HTTP_BACKOFF_BASE * (3 ** (attempt - 1)))
                continue
            raise RuntimeError(f'{error_prefix} transport or HTTP response failed: {type(exc).__name__}') from exc
    raise RuntimeError(f'{error_prefix} transport failed: {type(last_err).__name__}')


def _head_status(key):
    """Issue zero-redirect HTTPS HEAD to play.waddlewars.io with transient retry."""
    path = '/' + quote(key, safe='/')
    headers = {
        'Accept': '*/*',
        'Accept-Encoding': 'identity',
        'Cache-Control': 'no-cache',
        'Connection': 'keep-alive',
        'User-Agent': 'WaddleWarsReleaseVerify/1.0',
    }
    for attempt in range(1, HTTP_RETRY_ATTEMPTS + 1):
        try:
            conn = _get_thread_conn(PLAY_HOST, timeout=30)
            conn.request('HEAD', path, headers=headers)
            resp = conn.getresponse()
            status = resp.status
            _drain_response(resp)
            if status in HTTP_RETRY_STATUSES and attempt < HTTP_RETRY_ATTEMPTS:
                time.sleep(HTTP_BACKOFF_BASE * (3 ** (attempt - 1)))
                continue
            if 300 <= status < 400:
                _reset_thread_conn(PLAY_HOST)
            return status
        except Exception as exc:
            _reset_thread_conn(PLAY_HOST)
            if _is_transient_transport_error(exc) and attempt < HTTP_RETRY_ATTEMPTS:
                time.sleep(HTTP_BACKOFF_BASE * (3 ** (attempt - 1)))
                continue
            raise RuntimeError(f'Release preflight transport failed: {type(exc).__name__}') from exc
    raise RuntimeError('Release preflight transport failed')


def verify_existing_release_object(row):
    """Return True only for a byte-identical existing object; 404 permits creation.

    Preflight every key before uploading any. Uses persistent HTTPS connections
    with streamed SHA-256 readback rather than trusting ETags (multipart ETags
    need not be content hashes). Zero redirects are followed.
    """
    status = _head_status(row['key'])
    if status == 404:
        return False
    if status != 200:
        raise RuntimeError(f'Unexpected release preflight response (HTTP {status})')
    return _stream_verify_get(
        row['key'],
        row['bytes'],
        row['sha256'],
        allow_404=False,
        error_prefix='Release readback',
    )


def _r2_rest_put(auth, key, file_path, mime, expected_bytes):
    """Upload one object directly via Cloudflare R2 REST API over persistent TLS.

    Returns (status_code, ok_or_auth_fallback) where 'auth_fallback' signals 401/403
    so caller can fall back cleanly to wrangler CLI without logging secrets.
    """
    account_id, token, _source = auth
    path = f'/client/v4/accounts/{account_id}/r2/buckets/{R2_BUCKET}/objects/{quote(key, safe="/")}'
    headers = {
        'Authorization': f'Bearer {token}',
        'Content-Type': mime,
        'Content-Length': str(expected_bytes),
        'Connection': 'keep-alive',
    }
    for attempt in range(1, HTTP_RETRY_ATTEMPTS + 1):
        try:
            conn = _get_thread_conn(R2_API_HOST, timeout=180)
            with file_path.open('rb') as stream:
                conn.request('PUT', path, body=stream, headers=headers)
            resp = conn.getresponse()
            status = resp.status
            body = resp.read(65536)
            if status in (401, 403):
                return (status, 'auth_fallback')
            if status in HTTP_RETRY_STATUSES and attempt < HTTP_RETRY_ATTEMPTS:
                _reset_thread_conn(R2_API_HOST)
                time.sleep(HTTP_BACKOFF_BASE * (3 ** (attempt - 1)))
                continue
            if status not in (200, 201):
                raise RuntimeError(f'R2 REST upload failed (HTTP {status})')
            if body:
                try:
                    parsed = json.loads(body.decode('utf-8'))
                except (UnicodeDecodeError, json.JSONDecodeError):
                    parsed = None
                if isinstance(parsed, dict) and parsed.get('success') is False:
                    raise RuntimeError(f'R2 REST upload rejected (HTTP {status})')
            return (status, 'ok')
        except RuntimeError:
            raise
        except Exception as exc:
            _reset_thread_conn(R2_API_HOST)
            if _is_transient_transport_error(exc) and attempt < HTTP_RETRY_ATTEMPTS:
                time.sleep(HTTP_BACKOFF_BASE * (3 ** (attempt - 1)))
                continue
            raise RuntimeError(f'R2 REST upload transport failed: {type(exc).__name__}') from exc
    raise RuntimeError('R2 REST upload transport failed')


def _mime_for_name(name):
    return (
        {
            'wasm': 'application/wasm',
            'js': 'application/javascript',
            'pck': 'application/octet-stream',
            'webp': 'image/webp',
        }.get(name.rsplit('.', 1)[-1])
        or mimetypes.guess_type(name)[0]
        or 'application/octet-stream'
    )


def _write_log(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding='utf-8')


def publish(candidate, mode, browser_receipt=None, gallery=None, expected_root=None):
    manifest_path = candidate / 'candidate-artifacts.json'
    manifest_sha256 = sha(manifest_path)
    manifest = json.loads(manifest_path.read_text())
    validate_public_leaderboard_candidate(candidate, manifest)
    build = candidate / 'build'
    logs = candidate / 'deployment'
    logs.mkdir(exist_ok=True)
    assert manifest['normal_audio'] and not manifest['qa_bridge'] and manifest['pack_reassembly_verified']
    validate_manifest(build, manifest)
    wrangler_bin = wrangler_executable()
    r2 = [wrangler_bin, 'r2', 'object']
    if mode == 'stage':
        split_pack = 'index.pck.parts.json' in manifest['files']
        files = manifest['files']
        # Deduplicate preflight checks by remote key (e.g. CAS shared outfits).
        unique_key_rows = {}
        for name, row in files.items():
            unique_key_rows.setdefault(row['key'], row)

        try:
            with concurrent.futures.ThreadPoolExecutor(max_workers=PREFLIGHT_WORKERS) as pool:
                key_futures = {
                    key: pool.submit(verify_existing_release_object, row)
                    for key, row in unique_key_rows.items()
                }
                existing_by_key = {key: fut.result() for key, fut in key_futures.items()}
            existing = {name: existing_by_key[files[name]['key']] for name in files}

            auth = resolve_r2_api_auth(CONFIG)
            auth_lock = threading.Lock()
            use_rest_api = auth is not None
            # Group upload_names by remote key so duplicate CAS keys never race PUTs.
            upload_groups = {}
            for name in manifest['upload_names']:
                upload_groups.setdefault(files[name]['key'], []).append(name)

            def process_key(group_names):
                nonlocal use_rest_api
                primary = group_names[0]
                row = files[primary]
                key = row['key']
                mime = _mime_for_name(primary)
                if not existing_by_key[key]:
                    uploaded_via_rest = False
                    with auth_lock:
                        try_rest = use_rest_api
                    if try_rest:
                        status, outcome = _r2_rest_put(auth, key, build / primary, mime, row['bytes'])
                        if outcome == 'ok':
                            uploaded_via_rest = True
                            msg = f'Uploaded via Cloudflare R2 REST API (HTTP {status}, {row["bytes"]} bytes, content-type={mime}).\n'
                            for name in group_names:
                                _write_log(logs / (name + '.upload.log'), msg)
                        else:
                            with auth_lock:
                                use_rest_api = False
                    if not uploaded_via_rest:
                        primary_log = logs / (primary + '.upload.log')
                        run(
                            r2 + ['put', f'{R2_BUCKET}/{key}', '--remote', '--config', CONFIG,
                                  '--file', build / primary, '--content-type', mime],
                            primary_log,
                        )
                        if len(group_names) > 1:
                            copied = primary_log.read_text(encoding='utf-8', errors='replace')
                            for name in group_names[1:]:
                                _write_log(logs / (name + '.upload.log'), copied)
                    try:
                        _stream_verify_get(
                            key,
                            row['bytes'],
                            row['sha256'],
                            allow_404=False,
                            error_prefix='Release readback',
                        )
                    except ValueError as exc:
                        raise AssertionError(f'Remote mismatch: {primary}') from exc
                    verify_msg = (
                        f'Verified uploaded object via HTTPS SHA-256 readback '
                        f'(HTTP 200, {row["bytes"]} bytes, sha256={row["sha256"]}).\n'
                    )
                else:
                    reuse_msg = 'Reused byte-verified immutable release object; no overwrite.\n'
                    for name in group_names:
                        _write_log(logs / (name + '.upload.log'), reuse_msg)
                    verify_msg = (
                        f'Verified existing immutable object via HTTPS SHA-256 preflight '
                        f'(HTTP 200, {row["bytes"]} bytes, sha256={row["sha256"]}).\n'
                    )
                for name in group_names:
                    _write_log(logs / (name + '.verify.log'), verify_msg)

            with concurrent.futures.ThreadPoolExecutor(max_workers=UPLOAD_WORKERS) as pool:
                futures = [pool.submit(process_key, group) for group in upload_groups.values()]
                for fut in concurrent.futures.as_completed(futures):
                    fut.result()

            pack_row = files['index.pck']
            if split_pack:
                try:
                    _stream_verify_get(
                        manifest['prefix'] + 'index.pck',
                        pack_row['bytes'],
                        pack_row['sha256'],
                        allow_404=False,
                        error_prefix='Pack verification',
                    )
                except ValueError as exc:
                    raise AssertionError('Remote mismatch: index.pck') from exc
                _write_log(
                    logs / 'pack-verify.log',
                    f'Verified reassembled pack via HTTPS SHA-256 readback '
                    f'(HTTP 200, {pack_row["bytes"]} bytes, sha256={pack_row["sha256"]}).\n',
                )
            else:
                _write_log(
                    logs / 'pack-verify.log',
                    f'Verified single-object pack via HTTPS SHA-256 readback '
                    f'(HTTP 200, {pack_row["bytes"]} bytes, sha256={pack_row["sha256"]}).\n',
                )
        finally:
            close_thread_connections()

        assert sha(manifest_path) == manifest_sha256, 'Candidate manifest changed during staging'
        validate_public_leaderboard_candidate(candidate, manifest)
        receipt = {
            'build_id': manifest['build_id'],
            'manifest_sha256': manifest_sha256,
            'pack_sha256': files['index.pck']['sha256'],
            'all_assets_verified': True,
            'utc': datetime.datetime.now(datetime.timezone.utc).isoformat(),
        }
        (logs / 'verified.json').write_text(json.dumps(receipt, indent=2) + '\n')
        print('Staged and verified: https://play.waddlewars.io/' + manifest['prefix'] + 'index.html?sound=off')
    else:
        assert browser_receipt and gallery and expected_root, 'Promotion requires browser, gallery, and expected root receipts'
        verification = json.loads((logs / 'verified.json').read_text())
        assert verification['build_id'] == manifest['build_id'] and verification['all_assets_verified']
        assert verification.get('manifest_sha256') == manifest_sha256, 'Candidate differs from staged manifest'
        assert verification['pack_sha256'] == manifest['files']['index.pck']['sha256']
        browser = json.loads(browser_receipt.read_text())
        assert browser['build_id'] == manifest['build_id'] and browser['accepted']
        request = json.loads((gallery / 'capture-request.json').read_text())
        assert request['end_fingerprint'] == manifest['source_fingerprint'], 'Candidate and gallery sources differ'
        # Revalidate gallery sources/captures immediately before live promotion.
        run([
            '/Users/ninja/.cache/codex-runtimes/codex-primary-runtime/dependencies/python/bin/python3',
            'tools/qa/gallery_iteration.py', 'delivery-delta', '--dir', gallery,
        ], logs / 'gallery-revalidation.log')
        before = logs / 'root-before-switch.html'
        after = logs / 'root-after-switch.html'
        run(r2 + ['get', f'{R2_BUCKET}/index.html', '--remote', '--config', CONFIG, '--file', before], logs / 'root-precheck.log')
        assert sha(before) == expected_root, 'Production changed since precheck; inspect before replacing'
        assert sha(manifest_path) == manifest_sha256, 'Candidate manifest changed before promotion'
        assert sha(build / 'index.html') == manifest['files']['index.html']['sha256'], 'Candidate entrypoint changed before promotion'
        validate_public_leaderboard_candidate(candidate, manifest)
        run(
            r2 + ['put', f'{R2_BUCKET}/index.html', '--remote', '--config', CONFIG,
                  '--file', build / 'index.html', '--content-type', 'text/html; charset=utf-8'],
            logs / 'root-promote.log',
        )
        run(r2 + ['get', f'{R2_BUCKET}/index.html', '--remote', '--config', CONFIG, '--file', after], logs / 'root-readback.log')
        assert sha(after) == manifest['files']['index.html']['sha256']
        (logs / 'promoted.json').write_text(json.dumps({
            'build_id': manifest['build_id'],
            'manifest_sha256': manifest_sha256,
            'root_sha256': sha(after),
            'rollback_sha256': sha(before),
            'utc': datetime.datetime.now(datetime.timezone.utc).isoformat(),
        }, indent=2) + '\n')
        print('Production root switched and verified: ' + manifest['build_id'])


if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('mode', choices=['stage', 'promote'])
    p.add_argument('candidate', type=Path)
    p.add_argument('--browser-receipt', type=Path)
    p.add_argument('--gallery', type=Path)
    p.add_argument('--expected-root')
    a = p.parse_args()
    publish(a.candidate.resolve(), a.mode, a.browser_receipt, a.gallery, a.expected_root)
