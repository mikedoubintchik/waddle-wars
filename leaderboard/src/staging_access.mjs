// Only the new staging-v2 Worker imports this module. Public and legacy
// staging Workers keep their existing bytes and routes.
const AUDIENCE = 'waddle-wars-staging-v2';
const MAX_AGE_SECONDS = 30 * 24 * 60 * 60;
const HEADER = 'X-WW-Test-Access';
const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, POST, DELETE, OPTIONS',
  'Access-Control-Allow-Headers': 'Authorization, Content-Type, X-WW-Test-Access',
  'Access-Control-Max-Age': '600',
};

function reply(body, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS, 'Cache-Control': 'no-store', 'Content-Type': 'application/json' },
  });
}

function decodeBase64Url(value) {
  if (!/^[A-Za-z0-9_-]+$/.test(value) || value.length > 256) return null;
  try {
    const base64 = value.replace(/-/g, '+').replace(/_/g, '/');
    const decoded = atob(base64 + '='.repeat((4 - base64.length % 4) % 4));
    const bytes = Uint8Array.from(decoded, (char) => char.charCodeAt(0));
    const canonical = btoa(String.fromCharCode(...bytes)).replace(/=/g, '')
      .replace(/\+/g, '-').replace(/\//g, '_');
    return canonical === value ? bytes : null;
  } catch { return null; }
}

export async function verifyStagingAccess(token, secret, now = Math.floor(Date.now() / 1000)) {
  if (typeof secret !== 'string' || !/^[0-9a-f]{64}$/.test(secret)) {
    return { ok: false, unavailable: true };
  }
  if (typeof token !== 'string' || token.length > 512) return { ok: false };
  const parts = /^wwt1\.([A-Za-z0-9_-]+)\.([A-Za-z0-9_-]+)$/.exec(token);
  if (!parts) return { ok: false };
  const payloadBytes = decodeBase64Url(parts[1]);
  const signature = decodeBase64Url(parts[2]);
  if (!payloadBytes || !signature || signature.length !== 32) return { ok: false };
  let payload;
  try { payload = JSON.parse(new TextDecoder('utf-8', { fatal: true }).decode(payloadBytes)); }
  catch { return { ok: false }; }
  if (!payload || Array.isArray(payload) || typeof payload !== 'object' ||
      Object.keys(payload).sort().join(',') !== 'aud,exp,iat,nonce' ||
      payload.aud !== AUDIENCE || !Number.isSafeInteger(payload.iat) ||
      !Number.isSafeInteger(payload.exp) ||
      typeof payload.nonce !== 'string' || !/^[0-9a-f]{32}$/.test(payload.nonce) ||
      !Number.isSafeInteger(now) || payload.iat > now + 60 || payload.exp <= now ||
      payload.exp <= payload.iat || payload.exp - payload.iat > MAX_AGE_SECONDS) {
    return { ok: false };
  }
  try {
    const keyBytes = Uint8Array.from(secret.match(/../g), (hex) => parseInt(hex, 16));
    const key = await crypto.subtle.importKey('raw', keyBytes,
      { name: 'HMAC', hash: 'SHA-256' }, false, ['verify']);
    const valid = await crypto.subtle.verify('HMAC', key, signature,
      new TextEncoder().encode(`wwt1.${parts[1]}`));
    return valid ? { ok: true, expires_at: payload.exp } : { ok: false };
  } catch { return { ok: false, unavailable: true }; }
}

function allowedRoute(path, method) {
  return (path === '/api/leaderboard' && method === 'GET') ||
    (path === '/api/scores' && method === 'POST') ||
    (path === '/api/guests' && method === 'POST') ||
    (path === '/api/guests/me' && method === 'DELETE');
}

function addCors(response) {
  const headers = new Headers(response.headers);
  for (const [key, value] of Object.entries(CORS)) headers.set(key, value);
  return new Response(response.body, { status: response.status, statusText: response.statusText, headers });
}

export function createStagingWorker(base) {
  return {
    async fetch(request, env, context) {
      const url = new URL(request.url);
      if (request.method === 'OPTIONS') {
        return new Response(null, { status: 204, headers: CORS });
      }
      if (url.pathname === '/api/health' && request.method === 'GET') {
        return reply({ ok: true, environment: 'staging-v2' });
      }
      const validate = url.pathname === '/api/test-access' && request.method === 'GET';
      if (!validate && !allowedRoute(url.pathname, request.method)) return reply({ error: 'not found' }, 404);
      const access = await verifyStagingAccess(request.headers.get(HEADER), env.STAGING_TEST_ACCESS_SECRET);
      if (!access.ok) return reply({ error: access.unavailable ? 'test_access_unavailable' : 'test_access_invalid' },
        access.unavailable ? 503 : 401);
      if (validate) return reply({ ok: true, expires_at: access.expires_at });
      return addCors(await base.fetch(request, env, context));
    },
  };
}
