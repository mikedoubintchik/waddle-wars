// Platform adapter only. CommerceClient owns purchase state and verified grants.
export function createRevenueCatBridge({ Purchases, ErrorCode }) {
  let client = null, config = null, configuredKey = null, packages = {}, inFlight = false;
  async function configure(next) {
    if (!next || typeof next.api_key !== 'string' || !next.app_user_id || !next.offering_id || !next.products)
      throw new Error('invalid_configuration');
    if (configuredKey && next.api_key !== configuredKey) throw new Error('reload_required');
    config = null;
    packages = {};
    if (!client) {
      client = Purchases.configure({ apiKey: next.api_key, appUserId: next.app_user_id });
      configuredKey = next.api_key;
    }
    else if (client.getAppUserId() !== next.app_user_id) await client.changeUser(next.app_user_id);
    config = { ...next, products: { ...next.products } };
    packages = {};
    return {};
  }
  async function offerings() {
    packages = {};
    client.invalidateOfferingsCache?.();
    const result = await client.getOfferings();
    const offering = result.all[config.offering_id];
    if (!offering) throw new Error('offering_unavailable');
    const prices = {}, found = {};
    for (const [id, productID] of Object.entries(config.products)) {
      const pkg = offering.availablePackages.find(p => p.identifier === id && p.product.identifier === productID);
      if (pkg?.product.currentPrice?.formattedPrice) {
        found[id] = pkg;
        prices[id] = pkg.product.currentPrice.formattedPrice;
      }
    }
    if (Object.keys(found).length !== Object.keys(config.products).length) throw new Error('products_unavailable');
    packages = found;
    return { prices };
  }
  async function operation(request) {
    if (request.operation === 'configure') return configure(request.config);
    if (!client || !config) throw new Error('not_configured');
    if (request.operation === 'offerings') return offerings();
    if (request.operation === 'purchase') {
      const pkg = Object.hasOwn(packages, request.product_id) ? packages[request.product_id] : null;
      if (!pkg) throw new Error('product_unavailable');
      const result = await client.purchase({ rcPackage: pkg });
      return { customer_info: result.customerInfo };
    }
    // Web restores account ownership by fetching RevenueCat. Native adapters
    // additionally ask Apple/Google to restore store transactions.
    if (request.operation === 'restore' || request.operation === 'customer_info')
      return { customer_info: await client.getCustomerInfo() };
    throw new Error('unsupported_operation');
  }
  return {
    dispatch(raw, callback) {
      let request;
      try { request = JSON.parse(raw); } catch { callback(JSON.stringify({ ok: false, error: 'invalid_request' })); return; }
      if (!request || typeof request !== 'object' || Array.isArray(request) || typeof request.request_id !== 'string' || typeof request.operation !== 'string') {
        callback(JSON.stringify({ ok: false, error: 'invalid_request' })); return;
      }
      const reply = payload => callback(JSON.stringify({ request_id: request.request_id, ...payload }));
      if (inFlight) { reply({ ok: false, error: 'purchase_busy' }); return; }
      inFlight = true;
      Promise.resolve().then(() => operation(request)).then(
        result => { inFlight = false; reply({ ok: true, ...result }); },
        error => {
          inFlight = false;
          const cancelled = error?.errorCode === ErrorCode.UserCancelledError;
          reply({ ok: false, cancelled, error: cancelled ? 'purchase_cancelled' : 'revenuecat_unavailable' });
        }
      );
    }
  };
}
