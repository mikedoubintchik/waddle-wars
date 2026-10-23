import { recordRevenueCatOutcomes } from './commerce_analytics.mjs';
// CustomerInfo from clients is never purchase authority. Only bounded server
// reads can publish a complete snapshot; request generations fence local races.
import { productById } from './commerce_catalog.mjs';
import { CommerceError, boundedText, sha256 } from './commerce_providers.mjs';
import { requireActiveSubject, isSubjectRetired } from './account_lifecycle.mjs';

const STORES = new Set(['app_store', 'play_store', 'rc_billing', 'test_store']);
const PLATFORMS = { apple: ['app_store', 'appl_'], google: ['play_store', 'goog_'], web: ['rc_billing', 'rcb_'] };
const TEST_PRODUCTS = new Set(['cozy_expedition', 'research_crew', 'aurora_celebration']);
const ID = /^[A-Za-z0-9_.:@/-]{1,256}$/;
const validId = value => typeof value === 'string' && ID.test(value);
const object = value => value !== null && typeof value === 'object' && !Array.isArray(value);
const invalid = () => { throw new CommerceError('revenuecat_response_invalid', 502); };

function configuration(env) {
  if (env.REVENUECAT_ENABLED !== 'true' || !['test', 'live'].includes(env.COMMERCE_MODE) ||
      !/^sk_[A-Za-z0-9_-]{8,256}$/.test(env.REVENUECAT_SECRET_KEY || '')) {
    throw new CommerceError('revenuecat_unconfigured', 503);
  }
  let value;
  try { value = JSON.parse(env.REVENUECAT_CONFIG_JSON); } catch { throw new CommerceError('revenuecat_unconfigured', 503); }
  const bad = () => { throw new CommerceError('revenuecat_unconfigured', 503); };
  if (!object(value) || !validId(value.offering_id) || !object(value.platforms) ||
      !Array.isArray(value.products) || !value.products.length || value.products.length > 32) bad();
  const entitlements = new Map(), storeProducts = new Map(), products = new Map();
  for (const item of value.products) {
    if (!object(item) || !productById(item.product_id) || products.has(item.product_id) ||
        !validId(item.entitlement_id) || entitlements.has(item.entitlement_id) ||
        !object(item.store_products) || !Object.keys(item.store_products).length ||
        (env.COMMERCE_MODE === 'live' && TEST_PRODUCTS.has(item.product_id))) bad();
    for (const [store, id] of Object.entries(item.store_products)) {
      if (!STORES.has(store) || !validId(id) || (env.COMMERCE_MODE === 'live' && store === 'test_store')) bad();
      // RevenueCat v1 keys non_subscriptions by product, not store. Ambiguous
      // cross-platform identifiers may refer only to the same internal item.
      if (storeProducts.has(id) && storeProducts.get(id).product_id !== item.product_id) bad();
      storeProducts.set(id, item);
    }
    products.set(item.product_id, item); entitlements.set(item.entitlement_id, item);
  }
  if (!Object.keys(value.platforms).length) bad();
  for (const [platform, sdk] of Object.entries(value.platforms)) {
    if (!Object.hasOwn(PLATFORMS, platform) || !object(sdk) || !STORES.has(sdk.store)) bad();
    const [store, prefix] = PLATFORMS[platform];
    const testStore = sdk.store === 'test_store';
    if ((testStore && env.COMMERCE_MODE !== 'test') || (!testStore && sdk.store !== store) ||
        typeof sdk.api_key !== 'string' || sdk.api_key.length > 256 ||
        !new RegExp(`^${testStore ? 'test_' : prefix}[A-Za-z0-9_-]{8,}$`).test(sdk.api_key) ||
        !value.products.some(item => Object.hasOwn(item.store_products, sdk.store))) bad();
    if (platform === 'web' && !testStore &&
        sdk.api_key.startsWith('rcb_sb_') !== (env.COMMERCE_MODE === 'test')) bad();
  }
  return { ...value, products, entitlements, storeProducts, mode: env.COMMERCE_MODE };
}

export function revenueCatPublicConfig(env, userId, platform) {
  if (!Object.hasOwn(PLATFORMS, platform || '')) throw new CommerceError('invalid_platform');
  const config = configuration(env), sdk = config.platforms[platform];
  if (!sdk || env.REVENUECAT_SALES_ENABLED !== 'true') throw new CommerceError('revenuecat_sales_unavailable', 503);
  const products = Object.fromEntries([...config.products.values()]
    .filter(item => Object.hasOwn(item.store_products, sdk.store))
    .map(item => [item.product_id, item.store_products[sdk.store]]));
  return { provider: 'revenuecat', mode: config.mode, app_user_id: userId, platform,
    api_key: sdk.api_key, offering_id: config.offering_id, products };
}

function date(value) {
  if (typeof value !== 'string' || !/^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d{1,3})?Z$/.test(value)) invalid();
  const ms = Date.parse(value);
  if (!Number.isSafeInteger(ms) || ms < 0 || new Date(ms).toISOString().slice(0, 19) !== value.slice(0, 19)) invalid();
  return ms;
}

function dictionary(value, limit) {
  if (!object(value) || Object.keys(value).length > limit) invalid();
  return value;
}

function normalize(payload, userId, config, now) {
  if (!object(payload) || !Number.isSafeInteger(payload.request_date_ms) ||
      Math.abs(now - payload.request_date_ms) > 300000 ||
      Math.abs(date(payload.request_date) - payload.request_date_ms) > 999 ||
      !object(payload.subscriber) || payload.next_page != null || payload.has_more === true) invalid();
  const subscriber = payload.subscriber;
  // Deliberately no anonymous/alias migration or transfer policy. Configure the
  // SDK with authenticated custom ID before any purchase; never accept aliases.
  if (subscriber.original_app_user_id !== userId) throw new CommerceError('revenuecat_identity_mismatch', 502);
  const rights = dictionary(subscriber.entitlements, 32);
  const purchases = dictionary(subscriber.non_subscriptions, 64);
  const subscriptions = dictionary(subscriber.subscriptions, 0);
  if (Object.keys(subscriptions).length || subscriber.next_page != null || subscriber.has_more === true) invalid();
  const transactions = new Map(), ids = new Set(), analyticsTransactions = [];
  let count = 0;
  for (const [storeId, entries] of Object.entries(purchases)) {
    const product = config.storeProducts.get(storeId);
    if (!product || !Array.isArray(entries) || !entries.length || entries.length > 256) invalid();
    for (const entry of entries) {
      if (++count > 512 || !object(entry) || !validId(entry.id) ||
          !STORES.has(entry.store) || product.store_products[entry.store] !== storeId ||
          typeof entry.is_sandbox !== 'boolean' || entry.is_sandbox !== (config.mode === 'test') ||
          (entry.store === 'test_store' && config.mode !== 'test')) invalid();
      const purchasedAt = date(entry.purchase_date);
      if (purchasedAt > payload.request_date_ms) invalid();
      // Non-subscription refunds need not expose refunded_at in v1. If supplied,
      // validate it; entitlement status remains the authority for removal.
      if (entry.refunded_at != null && date(entry.refunded_at) < purchasedAt) invalid();
      const key = `${config.mode}:${entry.store}:${entry.id}`;
      if (ids.has(key)) invalid();
      ids.add(key);
      analyticsTransactions.push({key,store:entry.store,product_id:product.product_id,refunded:entry.refunded_at != null});
      const list = transactions.get(storeId) || [];
      list.push({ ...entry, purchasedAt, product_id: product.product_id, key });
      transactions.set(storeId, list);
    }
  }
  const active = [], claims = [];
  for (const [entitlementId, entitlement] of Object.entries(rights)) {
    const product = config.entitlements.get(entitlementId);
    if (!product || !object(entitlement) || !Object.hasOwn(entitlement, 'expires_date') ||
        !Object.hasOwn(entitlement, 'grace_period_expires_date') ||
        !Object.values(product.store_products).includes(entitlement.product_identifier)) invalid();
    const purchasedAt = date(entitlement.purchase_date);
    if (purchasedAt > payload.request_date_ms) invalid();
    if (entitlement.grace_period_expires_date !== null) invalid();
    if (entitlement.expires_date !== null) {
      if (date(entitlement.expires_date) > payload.request_date_ms) invalid();
      continue; // Expired known entitlement is authoritative absence of access.
    }
    const matches = (transactions.get(entitlement.product_identifier) || [])
      .filter(entry => entry.purchasedAt === purchasedAt && entry.refunded_at == null);
    if (!matches.length) invalid();
    active.push(product.product_id); claims.push(...matches.map(entry => ({ key: entry.key, product_id: product.product_id })));
  }
  if (claims.length > 64) invalid(); // Keep one D1 atomic batch below 100 statements.
  return { at: payload.request_date_ms, product_ids: active.sort(), analytics_transactions: analyticsTransactions,
    transactions: claims.sort((a, b) => a.key.localeCompare(b.key)) };
}

async function readCustomer(env, userId, fetcher) {
  // A timeout covers both fetch headers AND streaming body; don't log failures.
  const controller = new AbortController();
  let timeout;
  const expired = new Promise((_, reject) => {
    timeout = setTimeout(() => { controller.abort(); reject(new CommerceError('revenuecat_unavailable', 502)); }, 8000);
  });
  try {
    return await Promise.race([expired, (async () => {
      const response = await fetcher(`https://api.revenuecat.com/v1/subscribers/${encodeURIComponent(userId)}`, {
        method: 'GET', redirect: 'error', cache: 'no-store', signal: controller.signal,
        headers: { Authorization: `Bearer ${env.REVENUECAT_SECRET_KEY}`, Accept: 'application/json' },
      });
      if (![200, 201].includes(response.status) || response.redirected ||
          !/^application\/json(?:\s*;|$)/i.test(response.headers.get('Content-Type') || '')) {
        await response.body?.cancel(); throw new CommerceError('revenuecat_unavailable', 502);
      }
      const raw = await boundedText(response, 262144);
      const encoding = response.headers.get('Content-Encoding');
      if ((!encoding || encoding.toLowerCase() === 'identity') && response.headers.has('Content-Length') &&
          Number(response.headers.get('Content-Length')) !== new TextEncoder().encode(raw).length) invalid();
      return JSON.parse(raw);
    })()]);
  } catch (error) {
    if (error instanceof CommerceError && error.code === 'revenuecat_response_invalid') throw error;
    throw new CommerceError('revenuecat_unavailable', 502);
  } finally { clearTimeout(timeout); }
}

export async function revenueCatProductIds(env, userId) {
  // Reads retain previously verified rights even while adapter/sales are off.
  // Migration 0009 is required before deploying this router, including disabled
  // deployments. DB failures fail the entire entitlement response, never omit RC.
  const row = await env.DB.prepare('SELECT product_ids_json FROM commerce_revenuecat_snapshots WHERE user_id = ?1 AND mode = ?2')
    .bind(userId, env.COMMERCE_MODE).first();
  return row ? JSON.parse(row.product_ids_json) : [];
}

export async function reconcileRevenueCat(env, userId, body, { fetcher = fetch, now = Date.now } = {}) {
  // The sole accepted client field is an expected catalog item; never CustomerInfo,
  // user IDs, receipt data, grant arrays, timestamps, or environment assertions.
  if (!object(body) || Object.keys(body).some(key => key !== 'product_id') ||
      (Object.hasOwn(body, 'product_id') && !productById(body.product_id))) throw new CommerceError('invalid_reconciliation');
  const config = configuration(env);
  if (body.product_id && !config.products.has(body.product_id)) throw new CommerceError('unknown_product');
  // v1 has no project ID in CustomerInfo. Pin a one-way credential identity as
  // well as mappings: switching projects or rotating keys requires deliberate
  // verified rebind, rather than treating a new project's empty user as refund.
  const configHash = await sha256(JSON.stringify({ credential: await sha256(env.REVENUECAT_SECRET_KEY),
    products: [...config.products.values()].sort((a,b) => a.product_id.localeCompare(b.product_id)) }));
  await requireActiveSubject(env, userId);
  let reservation;
  try { reservation = await env.DB.prepare(`INSERT INTO commerce_revenuecat_snapshots(user_id, mode, config_hash, request_seq)
    VALUES (?1, ?2, ?3, 1) ON CONFLICT(user_id, mode) DO UPDATE SET request_seq = request_seq + 1
    WHERE config_hash = excluded.config_hash AND request_seq < 9007199254740991
    RETURNING request_seq`).bind(userId, config.mode, configHash).first(); }
  catch {
    if (await isSubjectRetired(env, userId)) throw new CommerceError('account_retired', 403);
    throw new CommerceError('revenuecat_unavailable', 503);
  }
  if (!reservation) throw new CommerceError('revenuecat_configuration_changed', 409);
  const snapshot = normalize(await readCustomer(env, userId, fetcher), userId, config, now());
  await requireActiveSubject(env, userId);
  const digest = await sha256(JSON.stringify({ product_ids: snapshot.product_ids, transactions: snapshot.transactions }));
  const transactions = await Promise.all(snapshot.transactions.map(async item => ({ ...item, hash: await sha256(item.key) })));
  const seq = reservation.request_seq;
  const statements = [env.DB.prepare(`UPDATE commerce_revenuecat_snapshots SET accepted_at = ?4,
      snapshot_hash = ?5, product_ids_json = ?6 WHERE user_id = ?1 AND mode = ?2 AND request_seq = ?3
      AND (accepted_at < ?4 OR (accepted_at = ?4 AND snapshot_hash = ?5))
      AND NOT EXISTS(SELECT 1 FROM account_retirements WHERE user_id = ?1)`)
    .bind(userId, config.mode, seq, snapshot.at, digest, JSON.stringify(snapshot.product_ids))];
  for (const item of transactions) statements.push(env.DB.prepare(`INSERT INTO commerce_revenuecat_transactions(transaction_hash, user_id, product_id, mode)
    SELECT ?1, ?2, ?3, ?4 WHERE EXISTS(SELECT 1 FROM commerce_revenuecat_snapshots
      WHERE user_id = ?2 AND mode = ?4 AND request_seq = ?5 AND accepted_at = ?6 AND snapshot_hash = ?7)
    ON CONFLICT(transaction_hash) DO NOTHING`).bind(item.hash, userId, item.product_id, config.mode, seq, snapshot.at, digest));
  try { await env.DB.batch(statements); }
  catch {
    if (await isSubjectRetired(env, userId)) throw new CommerceError('account_retired', 403);
    throw new CommerceError('revenuecat_snapshot_conflict', 409);
  }
  await requireActiveSubject(env, userId);
  const saved = await env.DB.prepare(`SELECT request_seq, accepted_at, snapshot_hash FROM commerce_revenuecat_snapshots
    WHERE user_id = ?1 AND mode = ?2`).bind(userId, config.mode).first();
  if (!saved || saved.request_seq !== seq || saved.accepted_at !== snapshot.at || saved.snapshot_hash !== digest) {
    throw new CommerceError('revenuecat_snapshot_superseded', 409);
  }
  await recordRevenueCatOutcomes(env, snapshot.analytics_transactions);
}
