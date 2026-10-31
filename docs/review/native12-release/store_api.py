#!/usr/bin/env python3
"""Release API auth/transport. No CLI mutation; --smoke performs two GETs.

apple() is compatible with apple_media_upload.py. Coordinator may import
apple_api(path, method='GET', body=None) and google_api(path, ...).
Bodies may be JSON objects or bytes (bundle upload). No retries for mutations.
Never persist/print tokens, credential objects, or raw provider error bodies.
"""
import base64
import json
from pathlib import Path
import time
import urllib.error
import urllib.parse
import urllib.request

SECRETS = Path.home() / 'Library/Application Support/WaddleWarsSecrets/release'
APPLE_APP = '6818416048'
PACKAGE = 'com.blubberandbyte.waddlewars'
APPLE_ORIGIN = 'https://api.appstoreconnect.apple.com'
GOOGLE_ORIGIN = 'https://androidpublisher.googleapis.com'
GOOGLE_SCOPE = 'https://www.googleapis.com/auth/androidpublisher'


class ApiError(RuntimeError):
    def __init__(self, status=None):
        self.status = status
        super().__init__(f'API HTTP {status}; reconcile before retry' if status else
                         'API transport outcome unknown; reconcile before retry')


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def _request(url, *, token=None, method='GET', body=None,
             content_type='application/json', timeout=120):
    raw = body if isinstance(body, bytes) or body is None else json.dumps(body).encode()
    headers = {'Content-Type': content_type}
    if token:
        headers['Authorization'] = 'Bearer ' + token
    req = urllib.request.Request(url, data=raw, headers=headers, method=method)
    try:
        with urllib.request.build_opener(NoRedirect()).open(req, timeout=timeout) as response:
            data = response.read()
            return json.loads(data) if data else {}
    except urllib.error.HTTPError as error:
        raise ApiError(error.code) from None
    except (urllib.error.URLError, TimeoutError, OSError):
        raise ApiError() from None


def _b64(value):
    return base64.urlsafe_b64encode(value).rstrip(b'=')


def _signed(config, google=False):
    from cryptography.hazmat.primitives import serialization, hashes
    from cryptography.hazmat.primitives.asymmetric import padding, ec, utils
    now = int(time.time())
    if google:
        header = {'alg': 'RS256', 'typ': 'JWT'}
        claims = {'iss': config['client_email'], 'scope': GOOGLE_SCOPE,
                  'aud': 'https://oauth2.googleapis.com/token', 'iat': now, 'exp': now + 600}
        key = serialization.load_pem_private_key(config['private_key'].encode(), None)
    else:
        if str(config['app_id']) != APPLE_APP or config['bundle_id'] != PACKAGE:
            raise ValueError('Apple credential app identity mismatch')
        header = {'alg': 'ES256', 'kid': config['key_id'], 'typ': 'JWT'}
        claims = {'iss': config['issuer_id'], 'iat': now, 'exp': now + 600,
                  'aud': 'appstoreconnect-v1'}
        key = serialization.load_pem_private_key(Path(config['key_filepath']).read_bytes(), None)
    message = _b64(json.dumps(header).encode()) + b'.' + _b64(json.dumps(claims).encode())
    if google:
        signature = key.sign(message, padding.PKCS1v15(), hashes.SHA256())
    else:
        r, s = utils.decode_dss_signature(key.sign(message, ec.ECDSA(hashes.SHA256())))
        signature = r.to_bytes(32, 'big') + s.to_bytes(32, 'big')
    return (message + b'.' + _b64(signature)).decode()


def apple():
    return _signed(json.loads((SECRETS / 'apple-release.json').read_text()))


def google():
    config = json.loads((SECRETS / 'google-play-release.json').read_text())
    if config['token_uri'] != 'https://oauth2.googleapis.com/token':
        raise ValueError('Unexpected Google token endpoint')
    data = urllib.parse.urlencode({'grant_type': 'urn:ietf:params:oauth:grant-type:jwt-bearer',
                                   'assertion': _signed(config, google=True)}).encode()
    return _request(config['token_uri'], method='POST', body=data,
                    content_type='application/x-www-form-urlencoded')['access_token']


def _url(path, origin):
    url = path if path.startswith('https://') else origin + path
    parsed = urllib.parse.urlsplit(url)
    if parsed.scheme != 'https' or parsed.netloc != urllib.parse.urlsplit(origin).netloc or parsed.fragment:
        raise ValueError('Refusing credentials outside expected API origin')
    return url


def apple_api(path, method='GET', body=None, timeout=120):
    return _request(_url(path, APPLE_ORIGIN), token=apple(), method=method, body=body, timeout=timeout)


def google_api(path, method='GET', body=None, content_type='application/json', timeout=300):
    url = _url(path, GOOGLE_ORIGIN)
    route = urllib.parse.urlsplit(url).path
    allowed = (f'/androidpublisher/v3/applications/{PACKAGE}/',
               f'/upload/androidpublisher/v3/applications/{PACKAGE}/')
    if not route.startswith(allowed):
        raise ValueError('Google release requests restricted to Waddle Wars')
    return _request(url, token=google(), method=method, body=body,
                    content_type=content_type, timeout=timeout)


def smoke():
    app = apple_api('/v1/apps/' + APPLE_APP)['data']
    if app['id'] != APPLE_APP or app['attributes']['bundleId'] != PACKAGE:
        raise ValueError('Unexpected Apple app identity')
    generated = google_api(f'/androidpublisher/v3/applications/{PACKAGE}/generatedApks/51')
    return {'apple': {'app_id': app['id'], 'bundle_id': app['attributes']['bundleId'], 'GET': 'passed'},
            'google': {'package': PACKAGE, 'version_code': 51, 'generated_apk_groups': len(generated.get('generatedApks', [])), 'GET': 'passed'},
            'mutations': 'none; only OAuth token exchange and GET API requests'}


if __name__ == '__main__':
    import sys
    if sys.argv[1:] != ['--smoke']:
        raise SystemExit('Only --smoke supported; import functions for coordinator-controlled actions')
    print(json.dumps(smoke(), indent=2))
