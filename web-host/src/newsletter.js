import { ALLOWED_ORIGINS, sendSesEmail, sha256Hex } from './ses.js';

const encoder = new TextEncoder();
const SOURCES = new Set(['website', 'web_app', 'ios', 'android']);
const HEX_TOKEN = /^[a-f0-9]{64}$/;
const PENDING_MSG = 'Check your inbox to confirm your signup.';
const NEWSLETTER_FROM_NAME = 'Mike from Waddle Wars';

function json(body, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' },
  });
}

function escapeHtml(text) {
  return String(text).replace(/[&<>"']/g, ch => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[ch]));
}

function htmlPage(title, heading, copy, status = 200, actionHref = 'https://waddlewars.io/', actionLabel = 'Back to Waddle Wars', extraHtml = '') {
  const html = `<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <meta name="robots" content="noindex">
  <title>${escapeHtml(title)} — Waddle Wars</title>
  <style>
    :root{color-scheme:dark;font-family:Inter,ui-sans-serif,-apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif;color:#f4f9ff;background:#071725}
    *{box-sizing:border-box}body{margin:0;min-height:100vh;display:grid;place-items:center;padding:24px;background:radial-gradient(ellipse at 50% -10%,#16486d 0,#071725 65%)}
    .card{width:min(100%,500px);padding:34px 28px;border:1px solid #b6e6ff35;border-radius:22px;background:#0e2a42;box-shadow:0 24px 64px #0007;text-align:center}
    .kicker{margin:0 0 10px;color:#8fe0ff;font-size:.76rem;letter-spacing:.18em;font-weight:900;text-transform:uppercase}
    h1{margin:0 0 12px;font-size:clamp(1.6rem,4vw,2.1rem);line-height:1.15}
    p{margin:0 0 22px;color:#c4d7e6;line-height:1.6}
    .btn{display:inline-flex;align-items:center;justify-content:center;min-height:46px;padding:0 22px;border-radius:999px;background:#a8eaff;color:#062037;font-weight:800;text-decoration:none}
    .sub{margin-top:16px;font-size:.86rem;color:#91adbf}
    .sub a{color:#9ad8f7}
  </style>
</head>
<body>
  <main class="card">
    <p class="kicker">Waddle Wars</p>
    <h1>${escapeHtml(heading)}</h1>
    <p>${escapeHtml(copy)}</p>
    <a class="btn" href="${escapeHtml(actionHref)}">${escapeHtml(actionLabel)}</a>
    ${extraHtml}
  </main>
</body>
</html>`;
  return new Response(html, {
    status,
    headers: { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store' },
  });
}

function validEmail(value) {
  return value.length <= 254 && /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(value);
}

function randomHexToken() {
  const bytes = new Uint8Array(32);
  crypto.getRandomValues(bytes);
  return Array.from(bytes, b => b.toString(16).padStart(2, '0')).join('');
}

function withCors(response, origin) {
  if (origin && ALLOWED_ORIGINS.has(origin)) {
    response.headers.set('Access-Control-Allow-Origin', origin);
    response.headers.set('Access-Control-Allow-Methods', 'POST, OPTIONS');
    response.headers.set('Access-Control-Allow-Headers', 'Content-Type');
    response.headers.set('Access-Control-Max-Age', '86400');
    response.headers.set('Vary', 'Origin');
  }
  return response;
}

/** Handle /api/newsletter/subscribe, /api/newsletter/confirm, and /api/newsletter/unsubscribe. */
export async function handleNewsletter(request, env) {
  const url = new URL(request.url);
  if (url.pathname === '/api/newsletter/confirm') return handleConfirm(request, url, env);
  if (url.pathname === '/api/newsletter/unsubscribe') return handleUnsubscribe(request, url, env);
  if (url.pathname !== '/api/newsletter/subscribe') return new Response('Not found', { status: 404 });

  const origin = request.headers.get('Origin');
  // Native iOS/Android clients send https://play.waddlewars.io explicitly (matching /api/feedback).
  if (!ALLOWED_ORIGINS.has(origin)) return json({ error: 'Invalid origin' }, 403);
  if (request.method === 'OPTIONS') return withCors(new Response(null, { status: 204 }), origin);
  return withCors(await handleSubscribe(request, env), origin);
}

async function handleSubscribe(request, env) {
  if (request.method !== 'POST') return json({ error: 'Method not allowed' }, 405);
  if (!request.headers.get('Content-Type')?.toLowerCase().startsWith('application/json')) {
    return json({ error: 'Expected JSON' }, 415);
  }
  const declaredSize = Number(request.headers.get('Content-Length') || 0);
  if (declaredSize > 2048) return json({ error: 'Request too large' }, 413);
  let data;
  try {
    const raw = await request.text();
    if (encoder.encode(raw).length > 2048) return json({ error: 'Request too large' }, 413);
    data = JSON.parse(raw);
  } catch {
    return json({ error: 'Invalid JSON' }, 400);
  }
  if (!data || typeof data !== 'object' || Array.isArray(data)) {
    return json({ error: 'Invalid request' }, 400);
  }
  if (data.website) return json({ ok: true, message: PENDING_MSG });
  if (data.consent !== true) {
    return json({ error: 'Please check the opt-in box to join updates.' }, 400);
  }
  const email = typeof data.email === 'string' ? data.email.trim().toLowerCase() : '';
  if (!validEmail(email)) {
    return json({ error: 'Please enter a valid email address.' }, 400);
  }
  const source = SOURCES.has(data.source) ? data.source : 'website';
  if (!env.ANALYTICS_DB || !env.FEEDBACK_LIMITER || !env.AWS_ACCESS_KEY_ID || !env.AWS_SECRET_ACCESS_KEY) {
    return json({ error: 'Updates signup unavailable. Try again later.' }, 503);
  }
  const ip = request.headers.get('CF-Connecting-IP') || 'unknown';
  try {
    const limit = await env.FEEDBACK_LIMITER.limit({ key: `newsletter:${ip}` });
    if (!limit.success) return json({ error: 'Too many attempts. Try again later.' }, 429);
  } catch {
    return json({ error: 'Updates signup unavailable. Try again later.' }, 503);
  }

  const emailHash = await sha256Hex(email);
  const now = new Date().toISOString();
  let confirmToken = randomHexToken();
  let unsubscribeToken = randomHexToken();
  try {
    const existing = await env.ANALYTICS_DB.prepare(
      'SELECT status, unsubscribe_token, created_at FROM newsletter_subscribers WHERE email_hash = ?'
    ).bind(emailHash).first();
    // Avoid confirming subscription status or sending duplicate mail to active subscribers.
    if (existing?.status === 'subscribed') {
      return json({ ok: true, message: PENDING_MSG });
    }
    if (existing?.unsubscribe_token) unsubscribeToken = existing.unsubscribe_token;
    const createdAt = existing?.created_at || now;
    await env.ANALYTICS_DB.prepare(`
      INSERT INTO newsletter_subscribers
        (email_hash, email, status, source, confirm_token, unsubscribe_token, created_at, confirmed_at, unsubscribed_at, updated_at)
      VALUES (?, ?, 'pending', ?, ?, ?, ?, NULL, NULL, ?)
      ON CONFLICT(email_hash) DO UPDATE SET
        email = excluded.email,
        status = 'pending',
        source = excluded.source,
        confirm_token = excluded.confirm_token,
        unsubscribe_token = excluded.unsubscribe_token,
        confirmed_at = NULL,
        unsubscribed_at = NULL,
        updated_at = excluded.updated_at
    `).bind(emailHash, email, source, confirmToken, unsubscribeToken, createdAt, now).run();
  } catch {
    return json({ error: 'Could not save signup. Try again later.' }, 503);
  }

  const confirmUrl = `https://waddlewars.io/api/newsletter/confirm?token=${confirmToken}`;
  const addressLine = typeof env.NEWSLETTER_MAILING_ADDRESS === 'string' && env.NEWSLETTER_MAILING_ADDRESS.trim()
    ? `\n${env.NEWSLETTER_MAILING_ADDRESS.trim()}` : '';
  try {
    await sendSesEmail(env, {
      to: email,
      replyTo: env.FEEDBACK_TO_EMAIL || 'support@waddlewars.io',
      fromName: NEWSLETTER_FROM_NAME,
      subject: 'Confirm your Penguin Club signup',
      text: [
        'Hey! Thanks for signing up for the Penguin Club.',
        '',
        'Click below to confirm your email and get occasional Waddle Wars dev notes, weekly Daily Trail and leaderboard check-ins, and short player polls:',
        confirmUrl,
        '',
        "If you didn't request this, just ignore this email and you won't hear from us.",
        '',
        'See you on the ice,',
        'Mike',
        'Waddle Wars',
        '',
        '---',
        `Ninja Consulting LLC (Waddle Wars)${addressLine}`,
      ].join('\n'),
    });
  } catch {
    return json({ error: 'Could not send confirmation email. Please try again.' }, 502);
  }
  return json({ ok: true, message: PENDING_MSG });
}

async function handleConfirm(request, url, env) {
  if (request.method !== 'GET') return new Response('Method not allowed', { status: 405 });
  const token = url.searchParams.get('token') || '';
  if (!HEX_TOKEN.test(token)) {
    return htmlPage('Invalid link', 'Link expired or invalid',
      'That confirmation link is not valid. Please request a fresh signup link from Waddle Wars or waddlewars.io.', 404);
  }
  if (!env.ANALYTICS_DB) {
    return htmlPage('Unavailable', 'Temporarily unavailable', 'Please try confirming again in a moment.', 503);
  }
  try {
    const row = await env.ANALYTICS_DB.prepare(
      'SELECT email_hash, status, unsubscribe_token FROM newsletter_subscribers WHERE confirm_token = ?'
    ).bind(token).first();
    if (!row) {
      return htmlPage('Invalid link', 'Link expired or invalid',
        'That confirmation link is not valid anymore. You can sign up again from Waddle Wars or waddlewars.io.', 404);
    }
    if (row.status !== 'subscribed') {
      const now = new Date().toISOString();
      await env.ANALYTICS_DB.prepare(
        "UPDATE newsletter_subscribers SET status = 'subscribed', confirmed_at = ?, unsubscribed_at = NULL, updated_at = ? WHERE email_hash = ?"
      ).bind(now, now, row.email_hash).run();
    }
    const unsubUrl = `https://waddlewars.io/api/newsletter/unsubscribe?token=${row.unsubscribe_token}`;
    return htmlPage(
      'Confirmed',
      'You are in the Penguin Club!',
      'Your email is confirmed for Penguin Club updates, weekly Daily Trail and leaderboard check-ins, and occasional feedback polls. Reply anytime with ideas!',
      200,
      'https://play.waddlewars.io/',
      'Play Waddle Wars',
      `<p class="sub">Changed your mind? <a href="${escapeHtml(unsubUrl)}">Unsubscribe anytime</a>.</p>`,
    );
  } catch {
    return htmlPage('Error', 'Something went wrong', 'Please try confirming again in a moment.', 503);
  }
}

async function handleUnsubscribe(request, url, env) {
  if (request.method !== 'GET' && request.method !== 'POST') {
    return new Response('Method not allowed', { status: 405 });
  }
  const token = url.searchParams.get('token') || '';
  if (!HEX_TOKEN.test(token)) {
    return htmlPage('Invalid link', 'Unsubscribe link not found',
      'That unsubscribe link is not valid. Email support@waddlewars.io if you need help.', 404);
  }
  if (!env.ANALYTICS_DB) {
    return htmlPage('Unavailable', 'Temporarily unavailable', 'Please try again in a moment.', 503);
  }
  try {
    const row = await env.ANALYTICS_DB.prepare(
      'SELECT email_hash FROM newsletter_subscribers WHERE unsubscribe_token = ?'
    ).bind(token).first();
    if (!row) {
      return htmlPage('Not found', 'Unsubscribe link not found',
        'That unsubscribe link was not recognized. Email support@waddlewars.io if you need help.', 404);
    }
    const now = new Date().toISOString();
    await env.ANALYTICS_DB.prepare(
      "UPDATE newsletter_subscribers SET status = 'unsubscribed', unsubscribed_at = ?, updated_at = ? WHERE email_hash = ?"
    ).bind(now, now, row.email_hash).run();
    if (request.method === 'POST') {
      return new Response('Unsubscribed', { status: 200, headers: { 'Cache-Control': 'no-store' } });
    }
    return htmlPage(
      'Unsubscribed',
      'You have been unsubscribed',
      'You will not receive any further Waddle Wars newsletter updates.',
      200,
    );
  } catch {
    return htmlPage('Error', 'Something went wrong', 'Please try again in a moment.', 503);
  }
}
