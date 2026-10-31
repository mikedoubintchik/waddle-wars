import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import { DatabaseSync } from 'node:sqlite';
import { handleCommerce } from '../leaderboard/src/commerce.mjs';
import { PRODUCTS } from '../leaderboard/src/commerce_catalog.mjs';

class D1 {
  constructor({ revenuecat = true } = {}) {
    this.db = new DatabaseSync(':memory:');
    this.db.exec('PRAGMA foreign_keys=ON');
    this.db.exec(readFileSync(new URL('../leaderboard/schema.sql', import.meta.url), 'utf8'));
    for (const name of readdirSync(new URL('../leaderboard/migrations/', import.meta.url)).filter(n => n.endsWith('.sql')).sort()) {
      if (!revenuecat && name === '0009_revenuecat.sql') continue;
      this.db.exec(readFileSync(new URL(`../leaderboard/migrations/${name}`, import.meta.url), 'utf8'));
    }
  }
  prepare(sql) {
    const make = (values = []) => {
      const statement = this.db.prepare(sql);
      statement.setAllowUnknownNamedParameters(true);
      const parameters = Object.fromEntries(values.map((v, i) => [String(i + 1), v]));
      return { bind: (...args) => make(args), first: async () => statement.get(parameters) || null,
        all: async () => ({ results: statement.all(parameters) }), run: async () => statement.run(parameters) };
    };
    return make();
  }
  async batch(statements) {
    this.db.exec('BEGIN');
    try { const result = []; for (const statement of statements) result.push(await statement.run());
      this.db.exec('COMMIT'); return result;
    } catch (e) { this.db.exec('ROLLBACK'); throw e; }
  }
}
const USER = 'clerk_live:player-one';
const KEY = 'sk_fixture_server_read_only';
const at = Date.now();
const purchaseDate = new Date(at - 60000).toISOString();
const iso = ms => new Date(ms).toISOString();
const json = data => Response.json(data);
function env(extra = {}) {
  return { DB: new D1(), COMMERCE_ENABLED: 'true', COMMERCE_MODE: 'test', COMMERCE_ALLOWED_ORIGINS: 'https://game.example',
    REVENUECAT_ENABLED: 'true', REVENUECAT_SALES_ENABLED: 'true', REVENUECAT_SECRET_KEY: KEY,
    REVENUECAT_CONFIG_JSON: JSON.stringify({ offering_id: 'fixture_only',
      platforms: Object.fromEntries(['apple', 'google', 'web'].map(p => [p, { store: 'test_store', api_key: 'test_fixture_public_key' }])),
      products: PRODUCTS.map(p => ({ product_id: p.id, entitlement_id: p.id, store_products: { test_store: p.id } })) }), ...extra };
}
function snapshot(owned = [PRODUCTS[0].id], time = at, user = USER) {
  return { request_date_ms: time, request_date: iso(time), subscriber: { original_app_user_id: user,
    entitlements: Object.fromEntries(owned.map(id => [id, { product_identifier: id, purchase_date: purchaseDate,
      expires_date: null, grace_period_expires_date: null }])),
    non_subscriptions: Object.fromEntries(owned.map(id => [id, [{ id: `txn_${id}`, store: 'test_store', is_sandbox: true, purchase_date: purchaseDate }]])), subscriptions: {} } };
}
function request(path, body, { user = USER, auth = true, origin = null, method = body === undefined ? 'GET' : 'POST' } = {}) {
  return new Request(`https://worker.example/api/commerce/${path}`, { method,
    headers: { ...(auth ? { Authorization: `Bearer ${user}` } : {}), ...(origin ? { Origin: origin } : {}),
      ...(body !== undefined ? { 'Content-Type': 'application/json' } : {}) },
    ...(body !== undefined ? { body: typeof body === 'string' ? body : JSON.stringify(body) } : {}) });
}
const authenticate = async (_env, req) => req.headers.has('Authorization') ? { sub: req.headers.get('Authorization').slice(7) } : null;
const call = (e, payload = snapshot(), body = {}, options = {}) => handleCommerce(request('revenuecat/reconcile', body, options), e, authenticate,
  { fetcher: typeof payload === 'function' ? payload : async () => json(payload) });
const stored = e => e.DB.db.prepare('SELECT accepted_at,snapshot_hash,product_ids_json FROM commerce_revenuecat_snapshots WHERE user_id=?').get(USER);
const owns = async e => (await (await handleCommerce(request('entitlements'), e, authenticate)).json()).product_ids;

// Every fixture initializes an empty local SQLite DB with all actual migrations.
test('config requires explicit platform, authenticated active subject, and returns only selected public key', async () => {
  const e = env();
  for (const platform of ['apple', 'google', 'web']) {
    const r = await handleCommerce(request(`revenuecat/config?platform=${platform}`), e, authenticate);
    assert.equal(r.status, 200); const b = await r.json();
    assert.equal(b.platform, platform); assert.equal(b.app_user_id, USER); assert.equal(b.api_key, 'test_fixture_public_key');
    assert.equal(JSON.stringify(b).includes(KEY), false); assert.deepEqual(Object.keys(b.products).sort(), PRODUCTS.map(p => p.id).sort());
  }
  for (const path of ['revenuecat/config', 'revenuecat/config?platform=ios', 'revenuecat/config?platform=web&platform=apple']) {
    assert.equal((await handleCommerce(request(path), e, authenticate)).status, 400);
  }
  assert.equal((await handleCommerce(request('revenuecat/config?platform=web', undefined, { auth: false }), e, authenticate)).status, 401);
});

test('sales gate blocks SDK configuration but does not block authoritative restore/revocation', async () => {
  const e = env({ REVENUECAT_SALES_ENABLED: 'false' });
  assert.equal((await handleCommerce(request('revenuecat/config?platform=web'), e, authenticate)).status, 503);
  assert.equal((await call(e)).status, 200); assert.deepEqual(await owns(e), [PRODUCTS[0].id]);
  assert.equal((await call(e, snapshot([], at + 1))).status, 200); assert.deepEqual(await owns(e), []);
});

test('additive migration preserves existing financial rows and missing migration never publishes partial entitlements', async () => {
  const e = env({ DB: new D1({ revenuecat: false }), REVENUECAT_ENABLED: 'false' });
  e.DB.db.prepare("INSERT INTO commerce_purchases(provider,transaction_id,user_id,product_id,state) VALUES ('apple','existing',?,?,'active')").run(USER, PRODUCTS[1].id);
  assert.equal((await handleCommerce(request('entitlements'), e, authenticate)).status, 503);
  e.DB.db.exec(readFileSync(new URL('../leaderboard/migrations/0009_revenuecat.sql', import.meta.url), 'utf8'));
  assert.deepEqual(await owns(e), [PRODUCTS[1].id]);
  assert.equal(e.DB.db.prepare('SELECT count(*) n FROM commerce_purchases').get().n, 1);
});

test('platform sandbox keys select exact SDK and verified platform store transactions grant', async () => {
  const e = env(), c = JSON.parse(e.REVENUECAT_CONFIG_JSON);
  c.platforms = { apple: { store: 'app_store', api_key: 'appl_fixture_platform_key' },
    google: { store: 'play_store', api_key: 'goog_fixture_platform_key' },
    web: { store: 'rc_billing', api_key: 'rcb_sb_fixture_platform_key' } };
  for (const item of c.products) item.store_products = Object.fromEntries(['app_store', 'play_store', 'rc_billing'].map(s => [s, item.product_id]));
  e.REVENUECAT_CONFIG_JSON = JSON.stringify(c);
  for (const [platform, sdk] of Object.entries(c.platforms)) {
    const r = await handleCommerce(request(`revenuecat/config?platform=${platform}`), e, authenticate);
    assert.equal(r.status, 200); assert.equal((await r.json()).api_key, sdk.api_key);
  }
  const p = snapshot(); p.subscriber.non_subscriptions[PRODUCTS[0].id][0].store = 'app_store';
  assert.equal((await call(e, p)).status, 200);
});

test('test-mode snapshots never become live-mode ownership', async () => {
  const e = env(); await call(e); assert.deepEqual(await owns(e), [PRODUCTS[0].id]);
  e.COMMERCE_MODE = 'live'; assert.deepEqual(await owns(e), []);
  e.COMMERCE_MODE = 'test'; assert.deepEqual(await owns(e), [PRODUCTS[0].id]);
});

test('server selects encoded authenticated subject, secret bearer, no redirect/cache/platform side effects', async () => {
  const e = env(); let count = 0;
  const r = await call(e, async (url, init) => {
    count++; assert.equal(url, `https://api.revenuecat.com/v1/subscribers/${encodeURIComponent(USER)}`);
    assert.equal(init.headers.Authorization, `Bearer ${KEY}`); assert.equal(init.headers['X-Platform'], undefined);
    assert.equal(init.redirect, 'error'); assert.equal(init.cache, 'no-store'); assert.ok(init.signal instanceof AbortSignal);
    return json(snapshot());
  }, { product_id: PRODUCTS[0].id });
  assert.equal(r.status, 200); assert.equal(count, 1);
  assert.deepEqual((await r.json()).product_ids, [PRODUCTS[0].id]);
});

test('complete snapshot removes refunded RC entitlement while preserving other provider and earned ownership', async () => {
  const e = env();
  e.DB.db.prepare("INSERT INTO commerce_purchases(provider,transaction_id,user_id,product_id,state) VALUES ('stripe','cs_owned',?,?,'active')").run(USER, PRODUCTS[1].id);
  e.DB.db.prepare('INSERT INTO saves(user_id,data) VALUES (?,?)').run(USER, '{"earned":["hat_beanie"],"fish":123}');
  assert.equal((await call(e)).status, 200);
  assert.deepEqual(await owns(e), [PRODUCTS[0].id, PRODUCTS[1].id].sort());
  const revoked = snapshot([], at + 1);
  revoked.subscriber.non_subscriptions = snapshot().subscriber.non_subscriptions; // history alone is never a grant
  assert.equal((await call(e, revoked)).status, 200);
  assert.deepEqual(await owns(e), [PRODUCTS[1].id]);
  assert.equal(e.DB.db.prepare('SELECT data FROM saves').get().data, '{"earned":["hat_beanie"],"fish":123}');
  assert.equal(e.DB.db.prepare('SELECT count(*) n FROM commerce_revenuecat_transactions').get().n, 1);
});

test('duplicate snapshot is idempotent, decreasing/equal-time-conflicting snapshots cannot resurrect revoked access', async () => {
  const e = env(); assert.equal((await call(e)).status, 200);
  const first = stored(e); assert.equal((await call(e)).status, 200); assert.deepEqual(stored(e), first);
  assert.equal((await call(e, snapshot([], at + 2))).status, 200);
  for (const time of [at, at + 2]) assert.equal((await call(e, snapshot(undefined, time))).status, 409);
  assert.deepEqual(await owns(e), []);
  assert.equal(e.DB.db.prepare('SELECT count(*) n FROM commerce_revenuecat_transactions').get().n, 1);
});

test('older in-flight grant cannot override newer completed revocation', async () => {
  const e = env(); await call(e);
  let release, entered; const ready = new Promise(resolve => { entered = resolve; });
  const old = call(e, async () => { entered(); return new Promise(resolve => { release = () => resolve(json(snapshot(undefined, at + 1))); }); });
  await ready;
  assert.equal((await call(e, snapshot([], at + 2))).status, 200);
  release(); assert.equal((await old).status, 409); assert.deepEqual(await owns(e), []);
});

test('newer failed read still fences an older in-flight response, retaining prior trusted snapshot', async () => {
  const e = env(); await call(e); const before = stored(e);
  let release, entered; const ready = new Promise(resolve => { entered = resolve; });
  const old = call(e, async () => { entered(); return new Promise(resolve => { release = () => resolve(json(snapshot([], at + 1))); }); });
  await ready;
  assert.equal((await call(e, async () => new Response('', { status: 503 }))).status, 502);
  release(); assert.equal((await old).status, 409); assert.deepEqual(stored(e), before);
});

test('transaction ownership cannot be relinked to another authenticated subject; publication rolls back', async () => {
  const e = env(); await call(e);
  const r = await call(e, snapshot(undefined, at + 1, 'player-two'), {}, { user: 'player-two' });
  assert.equal(r.status, 409); assert.deepEqual(await owns(e), [PRODUCTS[0].id]);
  assert.equal(e.DB.db.prepare("SELECT product_ids_json FROM commerce_revenuecat_snapshots WHERE user_id='player-two'").get().product_ids_json, '[]');
});

const corruptions = {
  missing_entitlements: p => { delete p.subscriber.entitlements; },
  missing_history: p => { delete p.subscriber.non_subscriptions; },
  missing_subscriptions: p => { delete p.subscriber.subscriptions; },
  foreign_identity: p => { p.subscriber.original_app_user_id = 'another-user'; },
  anonymous_alias: p => { p.subscriber.original_app_user_id = '$RCAnonymousID:abc'; },
  unknown_entitlement: p => { p.subscriber.entitlements.unknown = p.subscriber.entitlements[PRODUCTS[0].id]; },
  unknown_product: p => { p.subscriber.non_subscriptions.unknown = p.subscriber.non_subscriptions[PRODUCTS[0].id]; },
  wrong_product: p => { p.subscriber.entitlements[PRODUCTS[0].id].product_identifier = PRODUCTS[1].id; },
  wrong_store: p => { p.subscriber.non_subscriptions[PRODUCTS[0].id][0].store = 'promotional'; },
  mixed_environment: p => { p.subscriber.non_subscriptions[PRODUCTS[0].id][0].is_sandbox = false; },
  missing_sandbox: p => { delete p.subscriber.non_subscriptions[PRODUCTS[0].id][0].is_sandbox; },
  missing_transaction: p => { p.subscriber.non_subscriptions = {}; },
  duplicate_transaction: p => { p.subscriber.non_subscriptions[PRODUCTS[0].id].push(p.subscriber.non_subscriptions[PRODUCTS[0].id][0]); },
  numeric_transaction_id: p => { p.subscriber.non_subscriptions[PRODUCTS[0].id][0].id = 123; },
  transaction_date_mismatch: p => { p.subscriber.non_subscriptions[PRODUCTS[0].id][0].purchase_date = iso(at - 10000); },
  refunded_transaction_with_active_entitlement: p => { p.subscriber.non_subscriptions[PRODUCTS[0].id][0].refunded_at = iso(at); },
  subscription: p => { p.subscriber.subscriptions[PRODUCTS[0].id] = {}; },
  missing_expiry: p => { delete p.subscriber.entitlements[PRODUCTS[0].id].expires_date; },
  future_expiry: p => { p.subscriber.entitlements[PRODUCTS[0].id].expires_date = iso(at + 10000); },
  grace_period: p => { p.subscriber.entitlements[PRODUCTS[0].id].grace_period_expires_date = iso(at + 10000); },
  invalid_calendar: p => { p.subscriber.entitlements[PRODUCTS[0].id].purchase_date = '2026-02-30T00:00:00Z'; },
  stale_provider_timestamp: p => { p.request_date_ms = at - 600001; p.request_date = iso(p.request_date_ms); },
  future_provider_timestamp: p => { p.request_date_ms = at + 600001; p.request_date = iso(p.request_date_ms); },
  inconsistent_timestamp: p => { p.request_date = iso(at - 5000); },
  pagination: p => { p.next_page = 'more'; },
  partial: p => { p.has_more = true; },
};
for (const [name, corrupt] of Object.entries(corruptions)) test(`invalid ${name} never erases trusted ownership`, async () => {
  const e = env(); await call(e); const before = stored(e), bad = snapshot(undefined, at + 1); corrupt(bad);
  const r = await call(e, bad); assert.equal(r.status, 502); assert.deepEqual(stored(e), before); assert.deepEqual(await owns(e), [PRODUCTS[0].id]);
  assert.equal((await r.text()).includes(KEY), false);
});

test('known expired entitlement revokes its RC grant', async () => {
  const e = env(); await call(e); const p = snapshot(undefined, at + 1);
  p.subscriber.entitlements[PRODUCTS[0].id].expires_date = iso(at);
  assert.equal((await call(e, p)).status, 200); assert.deepEqual(await owns(e), []);
});

test('untrusted client fields and unknown expected products never contact RevenueCat', async () => {
  const e = env(); let called = false;
  for (const body of [{ user_id: USER }, { product_ids: [PRODUCTS[0].id] }, { customer_info: snapshot() }, { mode: 'live' }, { product_id: 'founder_invented' }, '[]']) {
    assert.equal((await call(e, async () => { called = true; throw Error('must not call'); }, body)).status, 400);
  }
  assert.equal(called, false);
});

test('unauthenticated, bad-origin, disabled and retired requests never contact upstream', async () => {
  let called = false; const provider = async () => { called = true; throw Error('unexpected'); };
  const e = env();
  assert.equal((await call(e, provider, {}, { auth: false })).status, 401);
  assert.equal((await call(e, provider, {}, { origin: 'https://evil.example' })).status, 403);
  assert.equal((await call(env({ COMMERCE_ENABLED: 'false' }), provider)).status, 503);
  e.DB.db.prepare('INSERT INTO account_retirements(user_id) VALUES (?)').run(USER);
  assert.equal((await call(e, provider)).status, 403); assert.equal(called, false);
});

test('account retirement while upstream read is pending fences publication', async () => {
  const e = env();
  const r = await call(e, async () => { e.DB.db.prepare('INSERT INTO account_retirements(user_id) VALUES (?)').run(USER); return json(snapshot()); });
  assert.equal(r.status, 403);
  assert.equal(e.DB.db.prepare('SELECT product_ids_json FROM commerce_revenuecat_snapshots').get().product_ids_json, '[]');
  assert.throws(() => e.DB.db.prepare("UPDATE commerce_revenuecat_snapshots SET product_ids_json='[]'").run(), /account_retired/);
  assert.throws(() => e.DB.db.prepare("INSERT INTO commerce_revenuecat_transactions VALUES ('hash',?,'cozy_expedition','test')").run(USER), /account_retired/);
});

test('retirement racing atomic batch rolls back grants and transaction claims', async () => {
  const e = env(), original = e.DB.batch.bind(e.DB);
  e.DB.batch = async statements => { e.DB.db.prepare('INSERT INTO account_retirements(user_id) VALUES (?)').run(USER); return original(statements); };
  assert.equal((await call(e)).status, 403);
  assert.equal(e.DB.db.prepare('SELECT count(*) n FROM commerce_revenuecat_transactions').get().n, 0);
});

test('configuration mapping changes cannot silently revoke or remap existing verified snapshots', async () => {
  const e = env(); await call(e); const before = stored(e), config = JSON.parse(e.REVENUECAT_CONFIG_JSON);
  config.products = config.products.slice(1); e.REVENUECAT_CONFIG_JSON = JSON.stringify(config);
  assert.equal((await call(e, snapshot([]))).status, 409); assert.deepEqual(stored(e), before);
});

test('changed provider credential cannot erase ownership via another project empty-customer response', async () => {
  const e = env(); await call(e); const before = stored(e); let upstream = 0;
  e.REVENUECAT_SECRET_KEY = 'sk_another_project_fixture';
  const r = await call(e, async () => { upstream++; return json(snapshot([], at + 1)); });
  assert.equal(r.status, 409); assert.equal(upstream, 0); assert.deepEqual(stored(e), before);
});

test('disabled or removed adapter flag preserves already verified aggregate entitlements', async () => {
  const e = env(); await call(e); const before = stored(e);
  e.REVENUECAT_ENABLED = 'false';
  assert.deepEqual(await owns(e), [PRODUCTS[0].id]); assert.equal((await call(e)).status, 503);
  delete e.REVENUECAT_ENABLED;
  assert.deepEqual(await owns(e), [PRODUCTS[0].id]); assert.deepEqual(stored(e), before);
});

test('decoded compressed JSON is bounded without comparing encoded Content-Length', async () => {
  const e = env();
  assert.equal((await call(e, async () => new Response(JSON.stringify(snapshot()), { headers: {
    'Content-Type': 'application/json', 'Content-Encoding': 'gzip', 'Content-Length': '100',
  } }))).status, 200);
  assert.deepEqual(await owns(e), [PRODUCTS[0].id]);
});

test('secret SDK keys, platform/key mismatch, ambiguous mappings and live legacy bundles fail closed', async () => {
  for (const change of [
    c => { c.platforms.apple.api_key = KEY; },
    c => { c.platforms.apple = { store: 'play_store', api_key: 'goog_fixture_public_key' }; },
    c => { c.products.push(c.products[0]); },
    c => { c.products[1].store_products.test_store = c.products[0].store_products.test_store; },
    c => { c.platforms.web = { store: 'rc_billing', api_key: 'rcb_live_key_in_test' }; },
  ]) {
    const e = env(), config = JSON.parse(e.REVENUECAT_CONFIG_JSON); change(config); e.REVENUECAT_CONFIG_JSON = JSON.stringify(config);
    assert.equal((await handleCommerce(request('revenuecat/config?platform=apple'), e, authenticate)).status, 503);
  }
  assert.equal((await call(env({ COMMERCE_MODE: 'live' }))).status, 503);
});

for (const [name, provider] of Object.entries({
  non200: async () => new Response('', { status: 404 }),
  unauthorized: async () => new Response(KEY, { status: 401 }),
  redirect: async () => Response.redirect('https://evil.example'),
  wrong_mime: async () => new Response('{}', { headers: { 'Content-Type': 'text/html' } }),
  truncated_json: async () => new Response('{"subscriber":', { headers: { 'Content-Type': 'application/json' } }),
  truncated_length: async () => new Response(JSON.stringify(snapshot()), { headers: { 'Content-Type': 'application/json', 'Content-Length': '999999' } }),
  oversized: async () => new Response(' '.repeat(262145), { headers: { 'Content-Type': 'application/json' } }),
  network: async () => { throw Error(KEY); },
})) test(`upstream ${name} preserves prior verified ownership without secret disclosure`, async () => {
  const e = env(); await call(e); const before = stored(e), r = await call(e, provider);
  assert.equal(r.status, 502); assert.deepEqual(stored(e), before); assert.equal((await r.text()).includes(KEY), false);
});

test('eight-second deadline also covers a stalled response body', { timeout: 12000 }, async () => {
  const e = env(); await call(e); const before = stored(e);
  const r = await call(e, async (_url, init) => new Response(new ReadableStream({
    start(controller) { init.signal.addEventListener('abort', () => controller.error(new Error('fixture timeout'))); },
  }), { headers: { 'Content-Type': 'application/json' } }));
  assert.equal(r.status, 502); assert.deepEqual(stored(e), before);
});
