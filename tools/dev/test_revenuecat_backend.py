import copy
import importlib.util
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import tempfile
import threading
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location('revenuecat_backend', Path(__file__).with_name('revenuecat_backend.py'))
rc = importlib.util.module_from_spec(spec)
spec.loader.exec_module(rc)

TEST_KEY = 'test_fixture_public_key'
ORIGIN = 'http://127.0.0.1:54620'
DATE = '2026-10-13T12:00:00Z'


def customer(user, owned=()):
    return {'request_date': DATE, 'subscriber': {
        'original_app_user_id': user,
        'entitlements': {p: {'product_identifier': rc.PRODUCTS[p],
                             'expires_date': None, 'purchase_date': DATE} for p in owned},
        'non_subscriptions': {rc.PRODUCTS[p]: [{'id': p + '-transaction', 'store': 'test_store',
                                               'is_sandbox': True, 'purchase_date': DATE}]
                              for p in owned}}}


class BackendTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.identity = Path(self.temp.name) / 'identities.json'
        self.requests = []
        self.ownership = {}

        def fetcher(url, headers, timeout):
            self.requests.append((url, headers, timeout))
            user = url.rsplit('/', 1)[1]
            return customer(user, self.ownership.get(user, []))

        self.backend = rc.RevenueCatBackend(api_key=TEST_KEY, identity_path=self.identity,
                                           allowed_origins=[ORIGIN], fetcher=fetcher)
        self.config = {}
        for account in ('A', 'B'):
            status, value = self.call('GET', '/revenuecat/config?account=' + account)
            self.assertEqual(status, 200)
            self.config[account] = value

    def call(self, method, path, account=None, body=None, extra=None):
        headers = {'Host': '127.0.0.1:54620', 'Origin': ORIGIN}
        if account:
            headers.update(Authorization='Bearer ' + self.config[account]['session_token'])
        if extra:
            headers.update(extra)
        return self.backend.handle(method, path, headers, body)

    def test_namespace_survives_restart_but_capabilities_do_not(self):
        reopened = rc.RevenueCatBackend(api_key=TEST_KEY, identity_path=self.identity,
                                        allowed_origins=[ORIGIN])
        _, after = reopened.handle('GET', '/revenuecat/config', {'Host': '127.0.0.1:54620'})
        before = self.config['A']
        self.assertEqual(after['app_user_id'], before['app_user_id'])
        self.assertNotEqual(after['session_token'], before['session_token'])
        self.assertNotEqual(self.config['A']['app_user_id'], self.config['B']['app_user_id'])
        text = self.identity.read_text()
        self.assertNotIn(TEST_KEY, text)
        self.assertNotIn(before['session_token'], text)
        self.assertEqual(reopened.handle('GET', '/commerce/catalog', {
            'Host': '127.0.0.1:54620', 'Authorization': 'Bearer ' + before['session_token']})[0], 401)

    def test_bad_identity_file_is_preserved_not_reset(self):
        self.identity.write_text('{bad')
        with self.assertRaisesRegex(ValueError, 'preserved'):
            rc.RevenueCatBackend(api_key=TEST_KEY, identity_path=self.identity, allowed_origins=[ORIGIN])
        self.assertEqual(self.identity.read_text(), '{bad')

    def test_only_public_test_keys_and_loopback_origins(self):
        for key in (None, '', 'sk_private_secret', 'appl_production', 'goog_production', 'rcb_live', 'test_bad\n'):
            with self.subTest(key=key), self.assertRaises(ValueError):
                rc.validate_test_key(key)
        for origin in ('https://example.com', 'http://0.0.0.0:54620', 'http://localhost',
                       'http://user@127.0.0.1:54620', ORIGIN + '/path'):
            with self.subTest(origin=origin), self.assertRaises(ValueError):
                rc.RevenueCatBackend(api_key=TEST_KEY, identity_path=self.identity, allowed_origins=[origin])

    def test_ignored_config_alias_and_environment(self):
        path = Path(self.temp.name) / 'config.json'
        path.write_text(json.dumps({'api_key': TEST_KEY, 'offering_id': 'test_cosmetics'}))
        with patch.dict(os.environ, {}, clear=True):
            self.assertEqual(rc.load_test_key(path), TEST_KEY)
        with patch.dict(os.environ, {'WW_REVENUECAT_TEST_KEY': 'sk_never_expose'}):
            with self.assertRaises(ValueError) as error:
                rc.load_test_key(path)
            self.assertNotIn('sk_never_expose', str(error.exception))

    def test_cross_origin_dns_rebinding_and_cross_site_bootstrap_rejected(self):
        for extra in ({'Origin': 'https://hostile.example'}, {'Origin': 'null'},
                      {'Host': 'hostile.example:54620'}, {'Sec-Fetch-Site': 'cross-site'},
                      {'Origin': 'http://127.0.0.1:9999'}):
            with self.subTest(extra=extra):
                self.assertEqual(self.call('GET', '/revenuecat/config', extra=extra)[0], 403)
        self.assertEqual(self.requests, [])

    def test_android_emulator_host_is_disabled_by_default(self):
        headers = {'Host': '10.0.2.2:54620'}
        self.assertEqual(self.backend.handle('GET', '/revenuecat/config', headers)[0], 403)
        headers['Authorization'] = 'Bearer ' + self.config['A']['session_token']
        self.assertEqual(self.backend.handle('GET', '/commerce/entitlements', headers)[0], 403)
        self.assertEqual(self.requests, [])

    def test_android_emulator_opt_in_allows_one_native_host_without_broadening_origins(self):
        backend = rc.RevenueCatBackend(api_key=TEST_KEY, identity_path=self.identity,
                                      allowed_origins=[ORIGIN], allow_android_emulator=True,
                                      fetcher=self.backend._fetcher)
        headers = {'Host': '10.0.2.2:54620'}
        status, config = backend.handle('GET', '/revenuecat/config?account=B', headers)
        self.assertEqual(status, 200)
        self.assertEqual(config['app_user_id'], self.config['B']['app_user_id'])
        self.assertEqual(backend.handle('GET', '/commerce/entitlements', headers)[0], 401)
        headers['Authorization'] = 'Bearer ' + config['session_token']
        status, payload = backend.handle('GET', '/commerce/entitlements', headers)
        self.assertEqual(status, 200)
        self.assertEqual(payload['user_id'], self.config['B']['app_user_id'])
        self.assertEqual(backend.handle('GET', '/commerce/entitlements', {
            **headers, 'X-Waddle-Test-Account': 'A'})[0], 401)
        for extra in ({'Host': '10.0.2.2:54621'}, {'Host': '10.0.2.3:54620'},
                      {'Host': '0.0.0.0:54620'}, {'Host': '192.168.1.2:54620'},
                      {'Host': '10.0.2.2.evil.test:54620'}, {'Host': '10.0.2.2'},
                      {'Origin': ORIGIN}, {'Origin': 'http://10.0.2.2:54620'},
                      {'Origin': 'null'}, {'Sec-Fetch-Site': 'cross-site'}):
            with self.subTest(extra=extra):
                self.assertEqual(backend.handle('GET', '/revenuecat/config', {**headers, **extra})[0], 403)
        # The existing browser origin remains valid, and no extra provider calls ran.
        self.assertEqual(backend.handle('GET', '/revenuecat/config', {
            'Host': '127.0.0.1:54620', 'Origin': ORIGIN})[0], 200)
        self.assertEqual(len(self.requests), 1)

    def test_android_emulator_configuration_is_explicit_and_port_bound(self):
        for enabled, origins in ((True, [ORIGIN, 'http://localhost:54621']),
                                 ('true', [ORIGIN]), (1, [ORIGIN])):
            with self.subTest(enabled=enabled, origins=origins), self.assertRaises(ValueError):
                rc.RevenueCatBackend(api_key=TEST_KEY, identity_path=self.identity,
                                    allowed_origins=origins, allow_android_emulator=enabled)
        backend = rc.RevenueCatBackend(api_key=TEST_KEY, identity_path=self.identity,
                                      allowed_origins=['http://127.0.0.1:54621'], allow_android_emulator=True)
        self.assertEqual(backend.handle('GET', '/revenuecat/config', {'Host': '10.0.2.2:54621'})[0], 200)
        self.assertEqual(backend.handle('GET', '/revenuecat/config', {'Host': '10.0.2.2:54620'})[0], 403)

    def test_token_binds_account_and_optional_epoch(self):
        self.assertEqual(self.call('GET', '/commerce/entitlements')[0], 401)
        self.assertEqual(self.call('GET', '/commerce/entitlements', 'A', extra={'X-Waddle-Test-Account': 'B'})[0], 401)
        self.assertEqual(self.call('GET', '/commerce/entitlements', 'A', extra={'X-Waddle-Test-Epoch': '-1'})[0], 401)
        self.assertEqual(self.call('GET', '/commerce/entitlements', extra={'Authorization': 'Bearer ü'})[0], 401)
        self.assertEqual(self.requests, [])

    def test_bootstrap_and_authenticated_config_have_same_contract(self):
        status, config = self.call('GET', '/api/commerce/revenuecat/config', 'B')
        self.assertEqual(status, 200)
        self.assertNotIn('session_token', config)
        self.assertEqual(config['app_user_id'], self.config['B']['app_user_id'])
        self.assertEqual(config['products'], rc.PRODUCTS)
        self.assertEqual(config['offering_id'], 'test_cosmetics')
        self.assertEqual(self.call('GET', '/revenuecat/config?account=C')[0], 400)
        self.assertEqual(self.call('GET', '/revenuecat/config?account=A&account=B')[0], 400)

    def test_catalog_is_shared_and_not_a_stripe_checkout(self):
        status, catalog = self.call('GET', '/commerce/catalog', 'A')
        self.assertEqual(status, 200)
        self.assertTrue(catalog['revenuecat_configured'])
        self.assertFalse(catalog['web_checkout_configured'])
        self.assertEqual({p['id'] for p in catalog['products']}, set(rc.PRODUCTS))
        self.assertEqual(self.requests, [])

    def test_ownership_reconciles_only_current_provider_snapshot_per_account(self):
        user_a = self.config['A']['app_user_id']
        self.ownership[user_a] = ['cozy_expedition']
        for route, method in (('/commerce/entitlements', 'GET'),
                              ('/commerce/revenuecat/reconcile', 'POST'), ('/revenuecat/reconcile', 'POST')):
            status, owned = self.call(method, route, 'A', {} if method == 'POST' else None)
            self.assertEqual(status, 200)
            self.assertEqual(owned['product_ids'], ['cozy_expedition'])
            self.assertEqual(owned['user_id'], user_a)
        self.assertEqual(self.call('GET', '/commerce/entitlements', 'B')[1]['product_ids'], [])
        self.ownership[user_a] = []  # Provider refund/revocation; no local ledger survives.
        self.assertEqual(self.call('GET', '/commerce/entitlements', 'A')[1]['product_ids'], [])
        self.assertEqual(len(self.requests), 5)
        for url, headers, timeout in self.requests:
            self.assertTrue(url.startswith(rc.API_BASE + 'ww-rc-test-'))
            self.assertEqual(headers['Authorization'], 'Bearer ' + TEST_KEY)
            self.assertEqual(timeout, 15)
        self.assertNotIn('cozy_expedition', self.identity.read_text())

    def test_client_supplied_grants_and_arbitrary_identity_cannot_authorize(self):
        for body in ({'product_ids': ['cozy_expedition']}, {'customer_info': {}},
                     {'app_user_id': self.config['B']['app_user_id']}, {'product_id': 'unknown'},
                     {'product_id': []}, {'product_id': {}}, []):
            with self.subTest(body=body):
                self.assertEqual(self.call('POST', '/commerce/revenuecat/reconcile', 'A', body)[0], 400)
        self.assertEqual(self.requests, [])

    def test_provider_failures_never_return_empty_authoritative_grants_or_leak_details(self):
        def failed(*_):
            raise RuntimeError('provider request key=' + TEST_KEY)
        self.backend._fetcher = failed
        status, payload = self.call('GET', '/commerce/entitlements', 'A')
        self.assertEqual(status, 502)
        self.assertEqual(payload, {'error': 'revenuecat_unavailable'})
        self.assertNotIn(TEST_KEY, json.dumps(payload))

    def test_test_store_receipt_is_required_and_product_identity_must_match(self):
        user = self.config['A']['app_user_id']
        valid = customer(user, ['cozy_expedition'])
        variants = []
        for field, value in (('store', 'app_store'), ('is_sandbox', False),
                             ('refunded_at', DATE), ('purchase_date', '2026-10-12T00:00:00Z')):
            item = copy.deepcopy(valid)
            item['subscriber']['non_subscriptions']['test.cozy_expedition'][0][field] = value
            variants.append(item)
        wrong_user = copy.deepcopy(valid); wrong_user['subscriber']['original_app_user_id'] = self.config['B']['app_user_id']
        variants.append(wrong_user)
        wrong_product = copy.deepcopy(valid); wrong_product['subscriber']['entitlements']['cozy_expedition']['product_identifier'] = 'com.real.product'
        variants.append(wrong_product)
        for payload in variants:
            with self.subTest(payload=payload), self.assertRaises(rc.ProviderError):
                rc.normalize_customer(payload, user)

    def test_expired_entitlements_and_unknown_grants_do_not_unlock(self):
        payload = customer('user', ['cozy_expedition'])
        payload['subscriber']['entitlements']['cozy_expedition']['expires_date'] = '2000-01-01T00:00:00Z'
        payload['subscriber']['entitlements']['arbitrary_cosmetic'] = {'product_identifier': 'unsafe'}
        self.assertEqual(rc.normalize_customer(payload, 'user')['product_ids'], [])


class ProviderHTTPTests(unittest.TestCase):
    def test_actual_http_transport_reads_snapshot_and_refuses_redirects(self):
        requests = []
        class Provider(BaseHTTPRequestHandler):
            def log_message(self, *_):
                pass

            def do_GET(self):
                requests.append((self.path, self.headers.get('Authorization')))
                if self.path.endswith('/redirect'):
                    self.send_response(302)
                    self.send_header('Location', '/should-not-follow')
                    self.end_headers()
                    return
                if self.path.endswith('/denied'):
                    self.send_response(401); self.end_headers(); return
                data = json.dumps(customer('http-user', ['cozy_expedition'])).encode()
                self.send_response(200)
                self.send_header('Content-Type', 'application/json')
                self.send_header('Content-Length', str(len(data)))
                self.end_headers(); self.wfile.write(data)

        server = ThreadingHTTPServer(('127.0.0.1', 0), Provider)
        thread = threading.Thread(target=server.serve_forever, daemon=True); thread.start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        base = f'http://127.0.0.1:{server.server_port}'
        headers = {'Authorization': 'Bearer ' + TEST_KEY}
        payload = rc._fetch_customer(base + '/v1/subscribers/http-user', headers, 2)
        self.assertEqual(rc.normalize_customer(payload, 'http-user')['product_ids'], ['cozy_expedition'])
        with self.assertRaisesRegex(rc.ProviderError, 'revenuecat_unavailable'):
            rc._fetch_customer(base + '/redirect', headers, 2)
        with self.assertRaisesRegex(rc.ProviderError, 'revenuecat_key_rejected'):
            rc._fetch_customer(base + '/denied', headers, 2)
        self.assertEqual(len(requests), 3)
        self.assertTrue(all(auth == 'Bearer ' + TEST_KEY for _, auth in requests))


if __name__ == '__main__':
    unittest.main()
