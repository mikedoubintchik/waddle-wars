#!/usr/bin/env python3
"""Read existing Test Store customers and save an allowlisted ownership snapshot.

Uses the same authoritative GET and normalization as the local backend. No SDK
purchase, restore, identity creation, update, reset or refund operation exists.
Credentials and original identity/provider responses stay in memory only.
"""
from __future__ import annotations

import argparse
import datetime as dt
import hashlib
import json
import os
from pathlib import Path
import re
import sys
import urllib.parse

from revenuecat_backend import (
    API_BASE, PRODUCTS, ProviderError, _date, _fetch_customer, load_test_key,
    normalize_customer,
)


def existing_identities(path):
    """Read only; deliberately never call the backend's create-if-absent helper."""
    try:
        value = json.loads(Path(path).read_text())
        accounts = value['accounts']
        if (value['version'] != 1 or set(accounts) != {'A', 'B'}
                or len(set(accounts.values())) != 2
                or not all(isinstance(v, str) and re.fullmatch(r'ww-rc-test-[a-f0-9]{32}', v)
                           for v in accounts.values())):
            raise ValueError()
        return accounts
    except (OSError, ValueError, KeyError, TypeError):
        raise ValueError('existing_identity_file_required') from None


def identity_hash(identity):
    return hashlib.sha256(identity.encode()).hexdigest()


def _timestamp(value):
    return _date(value).isoformat() if value is not None else None


def safe_customer(payload, identity):
    verified = normalize_customer(payload, identity)
    subscriber = payload['subscriber']
    entitlements = []
    transactions = []
    for product, store_product in PRODUCTS.items():
        raw = subscriber['entitlements'].get(product)
        if raw is not None:
            # The shared normalizer rejects invalid active entitlements. Keep
            # fixed catalog labels even for historical/inactive observations.
            entitlements.append({
                'product_id': product,
                'owned': product in verified['product_ids'],
                'store_product_matches_catalog': raw.get('product_identifier') == store_product,
                'purchase_date': _timestamp(raw.get('purchase_date')),
                'expires_date': _timestamp(raw.get('expires_date')),
            })
        entries = subscriber['non_subscriptions'].get(store_product, [])
        if not isinstance(entries, list):
            raise ProviderError('revenuecat_response_invalid')
        for transaction in entries:
            if not isinstance(transaction, dict):
                raise ProviderError('revenuecat_response_invalid')
            transactions.append({
                'product_id': product,
                'store': 'test_store' if transaction.get('store') == 'test_store' else 'other',
                'is_sandbox': transaction.get('is_sandbox') is True,
                'purchase_date': _timestamp(transaction.get('purchase_date')),
                'refunded_at': _timestamp(transaction.get('refunded_at')),
                'has_transaction_id': bool(transaction.get('id')),
            })
    return {
        'identity_sha256': identity_hash(identity),
        'original_identity_matches': True,
        'owned_product_ids': verified['product_ids'],
        'verified_at': verified['verified_at'],
        'entitlements': entitlements,
        'transactions': transactions,
        'unknown_entitlement_count': len(set(subscriber['entitlements']) - set(PRODUCTS)),
        'unknown_transaction_product_count': len(set(subscriber['non_subscriptions']) - set(PRODUCTS.values())),
    }


def snapshot(key, identities, *, fetcher=_fetch_customer, baseline=None):
    if baseline is not None:
        for account, identity in identities.items():
            if baseline.get('accounts', {}).get(account, {}).get('identity_sha256') != identity_hash(identity):
                raise ValueError('baseline_identity_mismatch')
    result = {'schema': 1, 'provider': 'revenuecat', 'mode': 'test',
              'operation': 'GET existing v1 subscribers',
              'requested_at': dt.datetime.now(dt.timezone.utc).isoformat(), 'accounts': {}}
    for account in ('A', 'B'):
        identity = identities[account]
        payload = fetcher(API_BASE + urllib.parse.quote(identity, safe=''),
                          {'Authorization': 'Bearer ' + key, 'Accept': 'application/json'}, 15)
        result['accounts'][account] = safe_customer(payload, identity)
    result['completed_at'] = dt.datetime.now(dt.timezone.utc).isoformat()
    if baseline is not None:
        result['changes_from_baseline'] = {}
        for account in ('A', 'B'):
            prior = set(baseline['accounts'][account]['owned_product_ids'])
            current = set(result['accounts'][account]['owned_product_ids'])
            result['changes_from_baseline'][account] = {
                'added': sorted(current - prior), 'removed': sorted(prior - current)}
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--config', type=Path, required=True)
    parser.add_argument('--identities', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True, help='New secret-free JSON path; never overwritten')
    parser.add_argument('--baseline', type=Path, help='Optional earlier snapshot; requires the same hashed identities')
    args = parser.parse_args()
    try:
        if args.output.exists():
            raise ValueError('output_already_exists')
        baseline_bytes = args.baseline.read_bytes() if args.baseline else None
        baseline = json.loads(baseline_bytes) if baseline_bytes is not None else None
        document = snapshot(load_test_key(args.config), existing_identities(args.identities), baseline=baseline)
        if baseline_bytes is not None:
            document['baseline_sha256'] = hashlib.sha256(baseline_bytes).hexdigest()
        args.output.parent.mkdir(parents=True, exist_ok=True)
        fd = os.open(args.output, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600)
        with os.fdopen(fd, 'w') as stream:
            json.dump(document, stream, indent=2)
            stream.write('\n')
        print(json.dumps({'saved': str(args.output), 'accounts': {
            a: row['owned_product_ids'] for a, row in document['accounts'].items()}}))
        return 0
    except (OSError, ValueError, KeyError, TypeError, ProviderError):
        # Raw exceptions can contain paths, URLs or response data. Never print
        # credentials, identities, provider bodies or exception tracebacks.
        print('RevenueCat read-only verification failed; no successful snapshot saved.', file=sys.stderr)
        return 1


if __name__ == '__main__':
    raise SystemExit(main())
