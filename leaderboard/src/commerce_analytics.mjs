// Called only after verified provider data has passed commerce's durable
// entitlement checks. Public/client purchase callbacks never call this module.
import { recordVerifiedCommerce, recordVerifiedCommerceBatch } from '../../web-host/src/analytics.js';
import { sha256 } from './commerce_providers.mjs';

export async function recordCommerceOutcome(env, provider, transactionId, productId, state, amountMinor = null, currency = null) {
  if (env.COMMERCE_MODE !== 'live' || env.ANALYTICS_ENABLED !== 'true' || !env.ANALYTICS_DB) return false;
  if ((env.ANALYTICS_COMMERCE_SOURCE || 'direct') !== 'direct') return false;
  if (!['apple', 'google', 'stripe'].includes(provider) || !['active', 'refunded'].includes(state)) return false;
  // RevenueCat and direct native IDs cannot currently be reconciled. Only the
  // direct verification paths feed these counters; do not sum SDK callbacks.
  const outcome = state === 'active' ? 'purchase_verified' : 'refund';
  try {
    const eventId = await sha256(`${provider}\0${transactionId}\0${outcome}`);
    return await recordVerifiedCommerce(env, {
      event_id: eventId, outcome, provider, product: productId,
      amount_minor: amountMinor, currency,
      platform: {apple:'ios',google:'android',stripe:'web'}[provider],
      build: env.ANALYTICS_BUILD || 'commerce-server-unversioned',
    });
  } catch {
    // Analytics must not block fulfillment/refunds. No receipt, user ID, raw
    // transaction, or exception text is logged. Reports declare best effort.
    console.error('analytics: commerce_write_failed');
    return false;
  }
}

// Input is exclusively the accepted, server-read RevenueCat snapshot. Absent
// entitlement is not proof of refund; only explicit validated refunded_at is.
export async function recordRevenueCatOutcomes(env, transactions) {
  if (env.COMMERCE_MODE !== 'live' || env.ANALYTICS_ENABLED !== 'true' || !env.ANALYTICS_DB || env.ANALYTICS_COMMERCE_SOURCE !== 'revenuecat') return false;
  const stores = {app_store:['revenuecat_apple','ios'],play_store:['revenuecat_google','android'],rc_billing:['revenuecat_web','web']};
  try {
    if (!Array.isArray(transactions) || transactions.length > 512) return false;
    const events = [];
    for (const item of transactions) {
      if (!Object.hasOwn(stores,item.store)) continue;
      const [provider,platform] = stores[item.store];
      for (const outcome of item.refunded ? ['purchase_verified','refund'] : ['purchase_verified']) {
        events.push({event_id:await sha256(`${provider}\0${item.key}\0${outcome}`),outcome,provider,product:item.product_id,
          amount_minor:null,currency:null,platform,build:env.ANALYTICS_BUILD || 'commerce-server-unversioned'});
      }
    }
    return await recordVerifiedCommerceBatch(env,events);
  } catch {
    console.error('analytics: commerce_write_failed');
    return false;
  }
}
