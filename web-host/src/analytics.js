// Privacy-bounded first-party analytics. No raw URLs, IP addresses, account IDs,
// receipt bodies, or arbitrary properties enter storage.
const EVENTS = new Set(['website_visit', 'load_start', 'loader_stage', 'menu_ready', 'app_open', 'session_start', 'session_end', 'run_start', 'run_end', 'tutorial_start', 'tutorial_complete', 'replay', 'client_error', 'cta_click', 'shop_view', 'purchase_attempt', 'purchase_cancel', 'purchase_failure', 'purchase_verification_pending']);
const RUNTIME_REASONS = new Set(['exception', 'rejection'].flatMap(kind =>
  ['pre_menu', 'post_menu'].flatMap(phase =>
    ['analytics', 'game', 'third_party', 'unknown'].map(bucket => `runtime_${kind}_${phase}_${bucket}`))));
const LOADER_REASONS = new Set([
  'loader_missing_webgl2',
  'loader_missing_feature',
  'loader_download',
  'loader_wasm',
  'loader_fs',
  'loader_start',
  'loader_unknown',
]);
const LOADER_STAGES = new Set([
  'loader_p25',
  'loader_p50',
  'loader_p75',
  'loader_download_done',
  'loader_engine_start',
  'loader_stall',
  'loader_download_stall',
  'loader_engine_stall',
]);
const CRAWLER_UA = /\b(?:googlebot|adsbot-google|mediapartners-google|google-inspectiontool|bingbot|msnbot|applebot|duckduckbot|baiduspider|yandexbot|slurp|petalbot|semrushbot|ahrefsbot|gptbot|oai-searchbot|claudebot|perplexitybot|bytespider|facebookexternalhit|twitterbot|linkedinbot)\b/i;
// The legacy wire key is named consent. 'required' denotes publisher policy,
// not a player permission grant; older consented client modes remain supported.
const ENUMS = {
  surface: ['website', 'web_app', 'ios', 'android'],
  platform: ['web', 'ios', 'android'], environment: ['production', 'qa'], consent: ['anonymous', 'retention', 'required'],
  mode: ['runner', 'race', 'quick_race', 'grand_prix', 'time_trial', 'tutorial', 'endless', 'unknown'],
  medium: ['organic', 'social', 'email', 'referral', 'cpc', 'other'],
  source: ['direct', 'google', 'bing', 'duckduckgo', 'reddit', 'youtube', 'tiktok', 'instagram', 'facebook', 'discord', 'x', 'threads', 'pinterest', 'hackernews', 'producthunt', 'itch', 'crazygames', 'poki', 'minireview', 'appraven', 'email', 'share', 'other'],
  placement: ['hero', 'footer', 'menu', 'results', 'shop', 'other'],
  destination: ['play_browser', 'app_store', 'google_play', 'other'],
  reason: ['completed', 'death', 'quit', 'restart', 'background', 'timeout', 'unknown', ...RUNTIME_REASONS, ...LOADER_REASONS, ...LOADER_STAGES],
  code: ['loader', 'scene_load', 'network', 'runtime', 'payment', 'cancelled', 'unknown'],
};
const ID = /^(?:[a-f0-9]{32}|[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12})$/;
const validId = value => typeof value === 'string' && ID.test(value);
const TOKEN = /^[a-zA-Z0-9._-]{1,64}$/;
const ORIGINS = new Set(['https://waddlewars.io', 'https://play.waddlewars.io', 'https://waddlewars.ninjaconsulting.ai']);
const OPTIONAL = ['surface', 'install_id', 'run_id', 'mode', 'source', 'medium', 'campaign', 'placement', 'destination', 'duration_ms', 'distance', 'score', 'fish', 'reason', 'code', 'product', 'referral_id'];
const REQUIRED = ['v', 'event', 'event_id', 'session_id', 'consent', 'platform', 'build', 'environment'];
const KEYS = new Set([...REQUIRED, ...OPTIONAL]);
const registry = (value) => new Set(String(value || '').split(',').map(x => x.trim()).filter(Boolean));

export function validateEvent(body, env = {}) {
  if (!body || typeof body !== 'object' || Array.isArray(body) || Object.keys(body).some(k => !KEYS.has(k)) || REQUIRED.some(k => body[k] === undefined)) return false;
  if (body.v !== 1 || !EVENTS.has(body.event) || !validId(body.event_id) || !validId(body.session_id) || typeof body.build !== 'string' || !TOKEN.test(body.build)) return false;
  for (const [key, values] of Object.entries(ENUMS)) if (body[key] !== undefined && !values.includes(body[key])) return false;
  if (body.surface !== undefined && (body.platform === 'web'
      ? !['website', 'web_app'].includes(body.surface) : body.surface !== body.platform)) return false;
  if (body.event === 'website_visit' && body.surface !== 'website') return false;
  if (['retention', 'required'].includes(body.consent) ? !validId(body.install_id) : body.install_id !== undefined) return false;
  if (body.run_id !== undefined && !validId(body.run_id)) return false;
  if (body.referral_id !== undefined && (!validId(body.referral_id) ||
      !(body.surface === 'website' && body.event === 'cta_click' && body.destination === 'play_browser') &&
      !(body.surface === 'web_app' && body.platform === 'web' && ['session_start', 'run_start'].includes(body.event)))) return false;
  for (const key of ['campaign', 'product']) if (body[key] !== undefined && (typeof body[key] !== 'string' || !TOKEN.test(body[key]) || !registry(env[key === 'campaign' ? 'ANALYTICS_CAMPAIGNS' : 'ANALYTICS_PRODUCTS']).has(body[key]))) return false;
  for (const [key, max] of [['duration_ms', 86400000], ['distance', 1000000000], ['score', 1000000000], ['fish', 1000000000]]) {
    if (body[key] !== undefined && (typeof body[key] !== 'number' || !Number.isFinite(body[key]) || body[key] < 0 || body[key] > max || (key !== 'distance' && !Number.isInteger(body[key])))) return false;
  }
  if (body.event !== 'run_end' && ['distance','score','fish'].some(key => body[key] !== undefined)) return false;
  if (body.event === 'client_error' && !body.code) return false;
  if (RUNTIME_REASONS.has(body.reason) && !(body.event === 'client_error' && body.code === 'runtime' && body.platform === 'web' && body.surface === 'web_app')) return false;
  if (LOADER_REASONS.has(body.reason) && !(body.event === 'client_error' && body.code === 'loader' && body.platform === 'web' && body.surface === 'web_app')) return false;
  if (body.event === 'loader_stage' && !(body.platform === 'web' && body.surface === 'web_app' && LOADER_STAGES.has(body.reason))) return false;
  if (LOADER_STAGES.has(body.reason) && body.event !== 'loader_stage') return false;
  if (body.event === 'purchase_verification_pending' && (!body.product || (body.code !== undefined && !['payment', 'network', 'unknown'].includes(body.code)))) return false;
  if (['run_start', 'run_end', 'replay'].includes(body.event) && !body.run_id) return false;
  if (body.event === 'run_end' && (body.duration_ms === undefined || !body.reason)) return false;
  if (body.event === 'cta_click' && (!body.destination || !body.placement)) return false;
  return true;
}

function response(status, origin) {
  const headers = { 'Cache-Control': 'no-store' };
  if (origin && ORIGINS.has(origin)) Object.assign(headers, { 'Access-Control-Allow-Origin': origin, 'Access-Control-Allow-Methods': 'POST, OPTIONS', 'Access-Control-Allow-Headers': 'Content-Type', 'Access-Control-Max-Age': '86400', Vary: 'Origin' });
  return new Response(null, { status, headers });
}

async function boundedBody(request) {
  const reader = request.body?.getReader();
  if (!reader) return '';
  const chunks = []; let length = 0;
  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    length += value.byteLength;
    if (length > 2048) { await reader.cancel(); throw new RangeError('Body too large'); }
    chunks.push(value);
  }
  const bytes = new Uint8Array(length); let offset = 0;
  for (const chunk of chunks) { bytes.set(chunk, offset); offset += chunk.byteLength; }
  return new TextDecoder('utf-8', { fatal: true }).decode(bytes);
}

function edgeCountry(request, surface) {
  if (surface !== 'website' && surface !== 'web_app') return null;
  const raw = String(request.cf?.country || request.headers.get('CF-IPCountry') || '').trim().toUpperCase();
  return /^[A-Z]{2}$/.test(raw) && raw !== 'XX' && raw !== 'T1' ? raw : null;
}

const EVENT_COLUMNS = ['event_id', 'received_at', 'event', 'session_id', 'install_id', 'consent', 'platform', 'build', 'environment', 'run_id', 'mode', 'source', 'medium', 'campaign', 'placement', 'destination', 'duration_ms', 'distance', 'score', 'fish', 'reason', 'code', 'product', 'surface', 'referral_id', 'country'];
export async function handleAnalytics(request, env) {
  const origin = request.headers.get('Origin');
  if (origin && !ORIGINS.has(origin)) return response(403);
  if (request.method === 'OPTIONS') return response(origin ? 204 : 403, origin);
  if (request.method !== 'POST') return response(405, origin);
  if (!request.headers.get('Content-Type')?.toLowerCase().startsWith('application/json')) return response(415, origin);
  if (Number(request.headers.get('Content-Length') || 0) > 2048) return response(413, origin);
  if (env.ANALYTICS_ENABLED !== 'true' || !env.ANALYTICS_DB || !env.ANALYTICS_LIMITER) return response(503, origin);
  try {
    const limit = await env.ANALYTICS_LIMITER.limit({ key: request.headers.get('CF-Connecting-IP') || 'unknown' });
    if (!limit.success) return response(429, origin);
  } catch { return response(503, origin); }
  let body;
  try {
    const text = await boundedBody(request);
    body = JSON.parse(text);
  } catch (error) { return response(error instanceof RangeError ? 413 : 400, origin); }
  if (!validateEvent(body, env)) return response(400, origin);
  // QA is deliberately not persisted in any measurement mode.
  if (body.environment === 'qa') return response(204, origin);
  // Exclude known search/social crawlers without storing User-Agent strings.
  if (CRAWLER_UA.test(request.headers.get('User-Agent') || '')) return response(204, origin);
  // Old native clients identify their surface through platform. Old web clients
  // may represent either website or game: leave that history explicitly unknown.
  const surface = body.surface ?? (body.platform === 'web' ? null : body.platform);
  const row = { ...body, surface, country: edgeCountry(request, surface), received_at: new Date().toISOString() };
  try {
    const insert = env.ANALYTICS_DB.prepare(`INSERT OR IGNORE INTO analytics_events (${EVENT_COLUMNS.join(',')}) VALUES (${EVENT_COLUMNS.map(() => '?').join(',')})`).bind(...EVENT_COLUMNS.map(k => row[k] ?? null));
    if (['retention', 'required'].includes(body.consent)) {
      // Use persisted event time so retries never move cohort/activity dates.
      const cohort = env.ANALYTICS_DB.prepare(`INSERT INTO analytics_installations (platform,install_id,first_seen,last_seen)
        SELECT platform,install_id,received_at,received_at FROM analytics_events WHERE event_id = ? AND consent IN ('retention','required')
        ON CONFLICT(platform,install_id) DO UPDATE SET last_seen = MAX(last_seen,excluded.last_seen)`).bind(body.event_id);
      const surfaceCohort = env.ANALYTICS_DB.prepare(`INSERT INTO analytics_surface_installations (surface,install_id,first_seen,last_seen)
        SELECT surface,install_id,received_at,received_at FROM analytics_events
        WHERE event_id = ? AND consent IN ('retention','required') AND surface IS NOT NULL
        ON CONFLICT(surface,install_id) DO UPDATE SET last_seen = MAX(last_seen,excluded.last_seen)`).bind(body.event_id);
      await env.ANALYTICS_DB.batch([insert, cohort, surfaceCohort]);
    } else await insert.run();
  } catch { return response(503, origin); }
  return response(204, origin);
}

// Trusted server integration only: invoke after receipt/provider notification
// verification. This function is never exposed through the public router.
// event_id must be a SHA-256 digest of provider + transaction + outcome, keeping
// raw store transaction IDs out of analytics while deduplicating notifications.
const COMMERCE_PLATFORMS = {apple:'ios',google:'android',stripe:'web',revenuecat_apple:'ios',revenuecat_google:'android',revenuecat_web:'web'};
function commerceRow(env, event) {
  const keys = ['event_id', 'outcome', 'provider', 'product', 'amount_minor', 'currency', 'platform', 'build'];
  const moneyValid = event && ((event.amount_minor === null && event.currency === null) ||
    (Number.isSafeInteger(event.amount_minor) && event.amount_minor >= 0 && event.amount_minor <= 1e9 && typeof event.currency === 'string' && /^[A-Z]{3}$/.test(event.currency)));
  if (!event || Object.keys(event).some(k => !keys.includes(k)) || keys.some(k => event[k] === undefined) ||
      typeof event.event_id !== 'string' || !/^[a-f0-9]{64}$/.test(event.event_id) ||
      !['purchase_verified', 'refund'].includes(event.outcome) || !Object.hasOwn(COMMERCE_PLATFORMS,event.provider) ||
      !registry(env.ANALYTICS_PRODUCTS).has(event.product) || !moneyValid ||
      typeof event.build !== 'string' || !TOKEN.test(event.build) || COMMERCE_PLATFORMS[event.provider] !== event.platform) throw new TypeError('Invalid verified commerce event');
  return [event.event_id, new Date().toISOString(), event.outcome, event.provider, event.product, event.amount_minor, event.currency, event.platform, event.build];
}
const COMMERCE_INSERT = 'INSERT OR IGNORE INTO analytics_commerce (event_id,received_at,outcome,provider,product,amount_minor,currency,platform,build) VALUES (?,?,?,?,?,?,?,?,?)';
export async function recordVerifiedCommerce(env, event) {
  const row = commerceRow(env,event);
  if (env.ANALYTICS_ENABLED !== 'true' || !env.ANALYTICS_DB) return false;
  await env.ANALYTICS_DB.prepare(COMMERCE_INSERT).bind(...row).run();
  return true;
}
export async function recordVerifiedCommerceBatch(env, events) {
  if (!Array.isArray(events) || events.length > 1024) throw new TypeError('Invalid commerce batch');
  const rows = events.map(event => commerceRow(env,event));
  if (env.ANALYTICS_ENABLED !== 'true' || !env.ANALYTICS_DB) return false;
  // Bounded D1 batches avoid one subrequest per historical transaction.
  for (let offset=0; offset<rows.length; offset+=50) {
    await env.ANALYTICS_DB.batch(rows.slice(offset,offset+50).map(row=>env.ANALYTICS_DB.prepare(COMMERCE_INSERT).bind(...row)));
  }
  return true;
}

export async function purgeExpiredAnalytics(env) {
  if (!env.ANALYTICS_DB) return;
  // All pseudonymous event data, including installation IDs, expires after 35
  // days. Server revenue records contain no player ID and expire after 400 days.
  await env.ANALYTICS_DB.batch([
    env.ANALYTICS_DB.prepare("DELETE FROM analytics_events WHERE received_at < strftime('%Y-%m-%dT%H:%M:%fZ','now','-35 days')"),
    env.ANALYTICS_DB.prepare("DELETE FROM analytics_installations WHERE last_seen < strftime('%Y-%m-%dT%H:%M:%fZ','now','-90 days')"),
    env.ANALYTICS_DB.prepare("DELETE FROM analytics_surface_installations WHERE last_seen < strftime('%Y-%m-%dT%H:%M:%fZ','now','-90 days')"),
    env.ANALYTICS_DB.prepare("DELETE FROM analytics_commerce WHERE received_at < strftime('%Y-%m-%dT%H:%M:%fZ','now','-400 days')"),
  ]);
}
