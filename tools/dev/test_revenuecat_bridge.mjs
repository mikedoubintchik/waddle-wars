import test from 'node:test';
import assert from 'node:assert/strict';
import { createRevenueCatBridge } from '../../web/commerce/revenuecat_bridge.mjs';

const PRODUCTS = { cozy_expedition: 'test.cozy_expedition', research_crew: 'test.research_crew', aurora_celebration: 'test.aurora_celebration' };
const config = (user = 'account-A') => ({ api_key: 'test_public_fixture', app_user_id: user,
  offering_id: 'test_cosmetics', products: { ...PRODUCTS } });
const deferred = () => { let resolve, reject; const promise = new Promise((a, b) => { resolve = a; reject = b; }); return { promise, resolve, reject }; };

function fixture() {
  const calls = [];
  let user;
  const customerInfo = { entitlements: { active: { cozy_expedition: { isActive: true } } } };
  const packages = Object.entries(PRODUCTS).map(([identifier, product]) => ({ identifier,
    product: { identifier: product, currentPrice: { formattedPrice: '$2.99 TEST' } } }));
  const sdk = {
    getAppUserId: () => user,
    async changeUser(next) { calls.push(['changeUser', next]); user = next; },
    invalidateOfferingsCache() { calls.push(['invalidate']); },
    async getOfferings() { calls.push(['offerings', user]); return { all: { test_cosmetics: { availablePackages: packages } } }; },
    async purchase({ rcPackage }) { calls.push(['purchase', user, rcPackage]); return { customerInfo }; },
    async getCustomerInfo() { calls.push(['customer_info', user]); return customerInfo; }
  };
  const bridge = createRevenueCatBridge({
    Purchases: { configure(value) { calls.push(['configure', value]); user = value.appUserId; return sdk; } },
    ErrorCode: { UserCancelledError: 'cancelled-by-user' }
  });
  let sequence = 0;
  const dispatch = (operation, extra = {}) => new Promise((resolve, reject) => {
    const request_id = String(++sequence);
    bridge.dispatch(JSON.stringify({ request_id, operation, ...extra }), raw => {
      try {
        const response = JSON.parse(raw);
        assert.equal(response.request_id, request_id);
        resolve(response);
      } catch (error) { reject(error); }
    });
  });
  return { bridge, sdk, calls, packages, customerInfo, dispatch,
    async ready(next = config()) { assert.equal((await dispatch('configure', { config: next })).ok, true); assert.equal((await dispatch('offerings')).ok, true); }
  };
}

test('configuration and offerings never purchase, and unconfigured operations fail closed', async () => {
  const f = fixture();
  assert.equal((await f.dispatch('purchase', { product_id: 'cozy_expedition' })).ok, false);
  assert.deepEqual(f.calls, []);
  const next = config();
  assert.equal((await f.dispatch('configure', { config: next })).ok, true);
  next.products.cozy_expedition = 'mutated-after-config';
  const products = await f.dispatch('offerings');
  assert.deepEqual(products.prices, Object.fromEntries(Object.keys(PRODUCTS).map(id => [id, '$2.99 TEST'])));
  assert.equal(f.calls.filter(c => c[0] === 'purchase').length, 0);
  assert.equal(products.customer_info, undefined);
});

test('purchase forwards exactly the SDK package mapped to the game product', async () => {
  const f = fixture(); await f.ready();
  const result = await f.dispatch('purchase', { product_id: 'research_crew', price: 1, customer_info: { forged: true } });
  assert.equal(result.ok, true);
  assert.deepEqual(result.customer_info, f.customerInfo);
  assert.equal(result.product_ids, undefined); // Adapter returns evidence, never authoritative grants.
  const call = f.calls.find(c => c[0] === 'purchase');
  assert.equal(call[1], 'account-A');
  assert.equal(call[2], f.packages[1]);
  for (const product_id of ['unmapped', 'toString', '__proto__'])
    assert.equal((await f.dispatch('purchase', { product_id })).ok, false);
  assert.equal(f.calls.filter(c => c[0] === 'purchase').length, 1);
});

test('cancellation is distinguished and releases the in-flight gate', async () => {
  const f = fixture(); await f.ready();
  const original = f.sdk.purchase;
  f.sdk.purchase = async () => { throw { errorCode: 'cancelled-by-user', privateDetail: 'not returned' }; };
  const result = await f.dispatch('purchase', { product_id: 'cozy_expedition' });
  assert.equal(result.ok, false);
  assert.equal(result.cancelled, true);
  assert.equal(result.error, 'purchase_cancelled');
  assert.equal(result.customer_info, undefined);
  assert.equal(result.privateDetail, undefined);
  f.sdk.purchase = original;
  assert.equal((await f.dispatch('purchase', { product_id: 'cozy_expedition' })).ok, true);
});

test('duplicate purchases and account switches cannot run during an unresolved purchase', async () => {
  const f = fixture(); await f.ready();
  const pending = deferred();
  f.sdk.purchase = async value => { f.calls.push(['pending_purchase', value]); return pending.promise; };
  const first = f.dispatch('purchase', { product_id: 'cozy_expedition' });
  await Promise.resolve();
  const duplicate = await f.dispatch('purchase', { product_id: 'cozy_expedition' });
  const swap = await f.dispatch('configure', { config: config('account-B') });
  assert.equal(duplicate.error, 'purchase_busy');
  assert.equal(swap.error, 'purchase_busy');
  assert.equal(f.calls.filter(c => c[0] === 'pending_purchase').length, 1);
  assert.equal(f.calls.filter(c => c[0] === 'changeUser').length, 0);
  pending.resolve({ customerInfo: f.customerInfo });
  assert.equal((await first).ok, true);
  assert.equal((await f.dispatch('restore')).ok, true);
});

test('switching accounts updates SDK identity and requires offerings for the new account', async () => {
  const f = fixture(); await f.ready();
  assert.equal((await f.dispatch('configure', { config: config('account-B') })).ok, true);
  assert.equal((await f.dispatch('purchase', { product_id: 'cozy_expedition' })).ok, false);
  await f.dispatch('offerings');
  await f.dispatch('purchase', { product_id: 'cozy_expedition' });
  assert.equal(f.calls.filter(c => c[0] === 'configure').length, 1);
  assert.deepEqual(f.calls.find(c => c[0] === 'changeUser'), ['changeUser', 'account-B']);
  assert.equal(f.calls.find(c => c[0] === 'purchase')[1], 'account-B');
});

test('API-key swap requires reload and never reconfigures the initialized SDK', async () => {
  const f = fixture(); await f.ready();
  const changed = { ...config(), api_key: 'test_different_project' };
  assert.equal((await f.dispatch('configure', { config: changed })).ok, false);
  assert.equal(f.calls.filter(c => c[0] === 'configure').length, 1);
  assert.equal(f.calls.filter(c => c[0] === 'purchase').length, 0);
});

test('incomplete or mismatched offering refresh invalidates previous purchase packages', async () => {
  for (const failure of ['missing-product', 'wrong-product', 'missing-offering', 'network']) {
    const f = fixture(); await f.ready();
    f.sdk.getOfferings = async () => {
      if (failure === 'network') throw Error('private provider response');
      if (failure === 'missing-offering') return { all: {} };
      const packages = structuredClone(f.packages);
      if (failure === 'missing-product') packages.pop();
      else packages[0].product.identifier = 'test.wrong-product';
      return { all: { test_cosmetics: { availablePackages: packages } } };
    };
    const result = await f.dispatch('offerings');
    assert.equal(result.ok, false, failure);
    assert.equal(result.prices, undefined, failure);
    assert.equal((await f.dispatch('purchase', { product_id: 'cozy_expedition' })).ok, false, failure);
    assert.equal(f.calls.filter(c => c[0] === 'purchase').length, 0, failure);
  }
});

test('failed account switch invalidates old packages before future purchases', async () => {
  const f = fixture(); await f.ready();
  f.sdk.changeUser = async () => { throw Error('account change failed'); };
  assert.equal((await f.dispatch('configure', { config: config('account-B') })).ok, false);
  assert.equal((await f.dispatch('purchase', { product_id: 'cozy_expedition' })).ok, false);
  assert.equal(f.calls.filter(c => c[0] === 'purchase').length, 0);
});

test('web restore fetches current customer information every time without purchasing', async () => {
  const f = fixture(); await f.ready();
  assert.deepEqual((await f.dispatch('restore')).customer_info, f.customerInfo);
  const revoked = { entitlements: { active: {} } };
  f.sdk.getCustomerInfo = async () => { f.calls.push(['customer_info', 'revoked']); return revoked; };
  assert.deepEqual((await f.dispatch('restore')).customer_info, revoked);
  assert.deepEqual((await f.dispatch('customer_info')).customer_info, revoked);
  assert.equal(f.calls.filter(c => c[0] === 'customer_info').length, 3);
  assert.equal(f.calls.filter(c => c[0] === 'purchase').length, 0);
});

test('malformed JSON and null requests return bounded errors then permit valid work', async () => {
  const f = fixture();
  for (const raw of ['{', 'null', '[]', '42']) {
    const result = await new Promise(resolve => {
      const timeout = setTimeout(() => resolve({ missing_callback: true }), 100);
      f.bridge.dispatch(raw, reply => { clearTimeout(timeout); resolve(JSON.parse(reply)); });
    });
    assert.equal(result.ok, false, raw);
    assert.equal(result.missing_callback, undefined, raw);
  }
  assert.equal((await f.dispatch('configure', { config: config() })).ok, true);
});
