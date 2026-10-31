import json
from pathlib import Path
import tempfile
import unittest

from check_revenuecat_provider import existing_identities, identity_hash, snapshot


class ProviderReadbackTest(unittest.TestCase):
    identities = {'A': 'ww-rc-test-' + 'a' * 32, 'B': 'ww-rc-test-' + 'b' * 32}

    def fetch(self, url, headers, timeout):
        self.assertEqual(timeout, 15)
        self.assertEqual(headers['Authorization'], 'Bearer test_fixture_secret')
        identity = url.rsplit('/', 1)[-1]
        product = 'cozy_expedition'
        return {'request_date': '2026-10-13T18:00:00Z', 'subscriber': {
            'original_app_user_id': identity,
            'attributes': {'secret': 'must-never-escape'},
            'entitlements': {product: {'product_identifier': 'test.' + product,
                                      'expires_date': None, 'purchase_date': '2026-10-12T18:00:00Z'}},
            'non_subscriptions': {'test.' + product: [{'id': 'private-provider-id',
                'store': 'test_store', 'is_sandbox': True,
                'purchase_date': '2026-10-12T18:00:00Z', 'refunded_at': None}]}}}

    def test_redaction_and_authoritative_markers(self):
        document = snapshot('test_fixture_secret', self.identities, fetcher=self.fetch)
        encoded = json.dumps(document)
        for private in [*self.identities.values(), 'test_fixture_secret', 'must-never-escape', 'private-provider-id']:
            self.assertNotIn(private, encoded)
        for account in ('A', 'B'):
            row = document['accounts'][account]
            self.assertEqual(row['owned_product_ids'], ['cozy_expedition'])
            self.assertEqual(row['identity_sha256'], identity_hash(self.identities[account]))
            self.assertTrue(row['transactions'][0]['is_sandbox'])
            self.assertEqual(row['transactions'][0]['store'], 'test_store')

    def test_baseline_change_and_identity_fence(self):
        baseline = snapshot('test_fixture_secret', self.identities, fetcher=self.fetch)
        baseline['accounts']['B']['owned_product_ids'] = []
        after = snapshot('test_fixture_secret', self.identities, fetcher=self.fetch, baseline=baseline)
        self.assertEqual(after['changes_from_baseline']['B'], {'added': ['cozy_expedition'], 'removed': []})
        baseline['accounts']['B']['identity_sha256'] = 'wrong'
        with self.assertRaisesRegex(ValueError, 'baseline_identity_mismatch'):
            snapshot('test_fixture_secret', self.identities, fetcher=lambda *args: self.fail('unexpected GET'), baseline=baseline)

    def test_missing_identity_file_never_created(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'identities.json'
            with self.assertRaisesRegex(ValueError, 'existing_identity_file_required'):
                existing_identities(path)
            self.assertFalse(path.exists())


if __name__ == '__main__':
    unittest.main()
