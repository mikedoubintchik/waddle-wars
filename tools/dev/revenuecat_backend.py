"""Loopback-only RevenueCat Test Store entitlement reconciliation.

The browser runs the real RevenueCat SDK purchase flow. This module only reads
RevenueCat's v1 Customer Info API and returns the game's existing product_ids
contract. It never manufactures ownership, purchases, refunds, or restore data.

Integration: RevenueCatBackend(api_key=..., identity_path=..., allowed_origins=...)
then handle(method, path, headers, body) -> (HTTP status, JSON object), or None
for an unrelated route. The HTTP owner must bind loopback, send no CORS headers,
and return Cache-Control: no-store. Identity/config files belong in ignored build/.

Official API: https://www.revenuecat.com/docs/api-v1/customers
Public SDK keys can read Customer Info; no secret RevenueCat key is needed here.
"""
from __future__ import annotations

import datetime as dt
import hmac
import json
import os
from pathlib import Path
import re
import secrets
import tempfile
import threading
import urllib.error
import urllib.parse
import urllib.request
import uuid


ROOT = Path(__file__).resolve().parents[2]
API_BASE = 'https://api.revenuecat.com/v1/subscribers/'
PRODUCTS = {name: 'test.' + name for name in (
    'cozy_expedition', 'research_crew', 'aurora_celebration')}
MAX_RESPONSE_BYTES = 1_048_576
_IDENTITY_LOCK = threading.Lock()


def validate_test_key(value):
    if not isinstance(value, str) or not re.fullmatch(r'test_[A-Za-z0-9_-]{8,200}', value):
        raise ValueError('A RevenueCat Test Store public SDK key (test_ prefix) is required')
    return value


def load_test_key(config_path=None):
    """Read a public test key without logging or accepting production/secret keys."""
    value = os.environ.get('WW_REVENUECAT_TEST_KEY')
    if not value and config_path is not None:
        try:
            config = json.loads(Path(config_path).read_text())
            value = config.get('test_store_api_key', config.get('api_key'))
        except (OSError, ValueError, AttributeError):
            raise ValueError('RevenueCat local config must contain test_store_api_key') from None
    return validate_test_key(value)


class ProviderError(Exception):
    """Fixed error code only: provider responses, URLs and keys never escape."""


def _fetch_customer(url, headers, timeout):
    request = urllib.request.Request(url, headers=headers, method='GET')
    # Never follow an unexpected redirect with the SDK authorization header.
    class NoRedirect(urllib.request.HTTPRedirectHandler):
        def redirect_request(self, req, fp, code, msg, hdrs, newurl):
            return None
    try:
        with urllib.request.build_opener(NoRedirect).open(request, timeout=timeout) as response:
            data = response.read(MAX_RESPONSE_BYTES + 1)
            if len(data) > MAX_RESPONSE_BYTES:
                raise ProviderError('revenuecat_response_invalid')
            return json.loads(data)
    except urllib.error.HTTPError as error:
        code = error.code
        error.close()
        raise ProviderError('revenuecat_key_rejected' if code in (401, 403)
                            else 'revenuecat_unavailable') from None
    except (OSError, ValueError):
        raise ProviderError('revenuecat_unavailable') from None


def _date(value):
    if not isinstance(value, str):
        raise ProviderError('revenuecat_response_invalid')
    try:
        value = dt.datetime.fromisoformat(value.replace('Z', '+00:00'))
        if value.tzinfo is None:
            raise ValueError()
        return value
    except ValueError:
        raise ProviderError('revenuecat_response_invalid') from None


def normalize_customer(payload, app_user_id, now=None):
    """Only known lifetime entitlements backed by matching Test Store receipts."""
    now = now or dt.datetime.now(dt.timezone.utc)
    if not isinstance(payload, dict) or not isinstance(payload.get('subscriber'), dict):
        raise ProviderError('revenuecat_response_invalid')
    subscriber = payload['subscriber']
    if subscriber.get('original_app_user_id') != app_user_id:
        # These local identities never alias. Refuse a merged/different account.
        raise ProviderError('revenuecat_identity_mismatch')
    entitlements = subscriber.get('entitlements')
    transactions = subscriber.get('non_subscriptions')
    if not isinstance(entitlements, dict) or not isinstance(transactions, dict):
        raise ProviderError('revenuecat_response_invalid')
    _date(payload.get('request_date'))
    owned = []
    for entitlement_id, store_product in PRODUCTS.items():
        if entitlement_id not in entitlements:
            continue
        entitlement = entitlements[entitlement_id]
        if not isinstance(entitlement, dict) or 'expires_date' not in entitlement:
            raise ProviderError('revenuecat_response_invalid')
        expires = entitlement['expires_date']
        if expires is not None:
            if _date(expires) <= now:
                continue
            # Current catalog contains permanent bundles, never subscriptions.
            raise ProviderError('revenuecat_product_mismatch')
        if entitlement.get('product_identifier') != store_product:
            raise ProviderError('revenuecat_product_mismatch')
        purchased = _date(entitlement.get('purchase_date'))
        entries = transactions.get(store_product)
        if not isinstance(entries, list):
            raise ProviderError('revenuecat_response_invalid')
        matched = False
        for transaction in entries:
            if not isinstance(transaction, dict):
                raise ProviderError('revenuecat_response_invalid')
            if (transaction.get('store') == 'test_store'
                    and transaction.get('is_sandbox') is True
                    and transaction.get('id')
                    and transaction.get('refunded_at') is None
                    and _date(transaction.get('purchase_date')) == purchased):
                matched = True
        if not matched:
            raise ProviderError('revenuecat_test_receipt_missing')
        owned.append(entitlement_id)
    return {'product_ids': sorted(owned), 'verified_at': payload['request_date'],
            'user_id': app_user_id, 'provider': 'revenuecat', 'mode': 'test'}


def _identities(path):
    path = Path(path)
    with _IDENTITY_LOCK:
        if not path.exists():
            path.parent.mkdir(parents=True, exist_ok=True)
            value = {'version': 1, 'namespace': uuid.uuid4().hex,
                     'accounts': {a: 'ww-rc-test-' + uuid.uuid4().hex for a in ('A', 'B')}}
            fd, temp = tempfile.mkstemp(prefix='.revenuecat-identities-', dir=path.parent)
            try:
                with os.fdopen(fd, 'w') as stream:
                    json.dump(value, stream, indent=2)
                    stream.write('\n')
                    stream.flush()
                    os.fsync(stream.fileno())
                # Exclusive publication: another process's namespace wins safely.
                try:
                    os.link(temp, path)
                except FileExistsError:
                    pass
            finally:
                os.unlink(temp)
        try:
            value = json.loads(path.read_text())
            if (value['version'] != 1
                    or not re.fullmatch('[a-f0-9]{32}', value['namespace'])
                    or set(value['accounts']) != {'A', 'B'}
                    or len(set(value['accounts'].values())) != 2
                    or not all(re.fullmatch(r'ww-rc-test-[a-f0-9]{32}', x)
                               for x in value['accounts'].values())):
                raise ValueError()
        except (OSError, ValueError, KeyError, TypeError):
            raise ValueError('Invalid RevenueCat preview identities; existing file was preserved') from None
        return value['accounts']


class RevenueCatBackend:
    def __init__(self, *, api_key, identity_path, allowed_origins,
                 catalog_path=None, fetcher=None, allow_android_emulator=False):
        self._api_key = validate_test_key(api_key)
        self._origins = set(allowed_origins)
        if not self._origins:
            raise ValueError('At least one exact loopback origin is required')
        self._hosts = set()
        ports = set()
        for origin in self._origins:
            parsed = urllib.parse.urlsplit(origin)
            if (parsed.scheme != 'http' or parsed.hostname not in ('127.0.0.1', 'localhost', '::1')
                    or not parsed.port or parsed.username or parsed.password
                    or parsed.path or parsed.query or parsed.fragment):
                raise ValueError('Only exact http loopback origins with explicit ports are allowed')
            self._hosts.add(parsed.netloc)
            ports.add(parsed.port)
        if not isinstance(allow_android_emulator, bool):
            raise ValueError('Android emulator access requires an explicit boolean opt-in')
        self._android_emulator_host = None
        if allow_android_emulator:
            if len(ports) != 1:
                raise ValueError('Android emulator access requires one exact preview port')
            # Android's emulator maps this one address to the host's loopback.
            # Do not turn it into a browser origin or change the server binding.
            self._android_emulator_host = '10.0.2.2:' + str(next(iter(ports)))
            self._hosts.add(self._android_emulator_host)
        self._accounts = _identities(identity_path)
        self._tokens = {account: secrets.token_urlsafe(32) for account in self._accounts}
        self.session_epoch = secrets.randbelow(2**31 - 1) + 1
        self._fetcher = fetcher or _fetch_customer
        source = Path(catalog_path) if catalog_path else ROOT / 'data/commerce/catalog.json'
        catalog = json.loads(source.read_text())
        self._products = [p for p in catalog['products'] if p['id'] in PRODUCTS]
        if sorted(p['id'] for p in self._products) != sorted(PRODUCTS):
            raise ValueError('RevenueCat test catalog must contain the three known cosmetic bundles')

    def _config(self, account, *, bootstrap=False):
        result = {'provider': 'revenuecat', 'mode': 'test', 'api_key': self._api_key,
                  'offering_id': 'test_cosmetics', 'products': dict(PRODUCTS),
                  'account': account, 'app_user_id': self._accounts[account],
                  'user_id': self._accounts[account], 'session_epoch': self.session_epoch}
        if bootstrap:
            result['session_token'] = self._tokens[account]
        return result

    def _account(self, headers):
        authorization = headers.get('authorization', '')
        for account, token in self._tokens.items():
            if hmac.compare_digest(authorization.encode(), ('Bearer ' + token).encode()):
                supplied = headers.get('x-waddle-test-account')
                epoch = headers.get('x-waddle-test-epoch')
                if supplied is not None and supplied != account:
                    return None
                if epoch is not None and epoch != str(self.session_epoch):
                    return None
                return account
        return None

    def handle(self, method, path, headers, body=None):
        parsed = urllib.parse.urlsplit(path)
        route = parsed.path
        if route.startswith('/api/commerce/'):
            route = route[len('/api'):]
        if not (route.startswith('/commerce/') or route.startswith('/revenuecat/')):
            return None
        headers = {str(k).lower(): str(v) for k, v in headers.items()}
        if (headers.get('host') not in self._hosts
                or ('origin' in headers and headers['origin'] not in self._origins)
                or (headers.get('host') == self._android_emulator_host and 'origin' in headers)
                or headers.get('sec-fetch-site') == 'cross-site'):
            return 403, {'error': 'local_origin_required'}
        method = method.upper()
        # Bootstrap only exposes this process's test identity capability. No CORS.
        if route == '/revenuecat/config' and method == 'GET':
            query = urllib.parse.parse_qs(parsed.query, keep_blank_values=True)
            values = query.get('account', ['A'])
            if len(values) != 1 or values[0] not in self._accounts:
                return 400, {'error': 'invalid_test_account'}
            return 200, self._config(values[0], bootstrap=True)
        account = self._account(headers)
        if account is None:
            return 401, {'error': 'local_session_required'}
        if route == '/commerce/revenuecat/config' and method == 'GET':
            return 200, self._config(account)
        if route == '/commerce/catalog' and method == 'GET':
            return 200, {'provider': 'revenuecat', 'mode': 'test', 'revenuecat_configured': True,
                         'web_checkout_configured': False, 'products': self._products}
        if ((route == '/commerce/entitlements' and method == 'GET')
                or (route in ('/commerce/revenuecat/reconcile', '/revenuecat/reconcile')
                    and method == 'POST')):
            if body is not None and (not isinstance(body, dict)
                    or any(key != 'product_id' for key in body)
                    or ('product_id' in body and (not isinstance(body['product_id'], str)
                                                 or body['product_id'] not in PRODUCTS))):
                return 400, {'error': 'invalid_reconciliation_request'}
            user_id = self._accounts[account]
            url = API_BASE + urllib.parse.quote(user_id, safe='')
            try:
                payload = self._fetcher(url, {'Authorization': 'Bearer ' + self._api_key,
                                             'Accept': 'application/json'}, 15)
                result = normalize_customer(payload, user_id)
                result['session_epoch'] = self.session_epoch
                return 200, result
            except ProviderError as error:
                return 502, {'error': str(error)}
            except Exception:
                return 502, {'error': 'revenuecat_unavailable'}
        return 404, {'error': 'local_route_unavailable'}
