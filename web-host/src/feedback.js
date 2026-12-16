import { ALLOWED_ORIGINS, sendSesEmail } from './ses.js';

const encoder = new TextEncoder();
const CATEGORIES = new Set(['bug', 'idea', 'other']);

function json(body, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' },
  });
}

function validEmail(value) {
  return value.length <= 254 && /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(value);
}

export async function handleFeedback(request, env) {
  const origin = request.headers.get('Origin');
  if (!ALLOWED_ORIGINS.has(origin)) {
    return json({ error: 'Invalid origin' }, 403);
  }
  // Native clients send the game origin explicitly. Browser clients supply it
  // themselves. Origin is a browser boundary, not a substitute for rate limits.
  const response = request.method === 'OPTIONS'
    ? new Response(null, { status: 204 })
    : await submitFeedback(request, env);
  response.headers.set('Access-Control-Allow-Origin', origin);
  response.headers.set('Access-Control-Allow-Methods', 'POST, OPTIONS');
  response.headers.set('Access-Control-Allow-Headers', 'Content-Type');
  response.headers.set('Vary', 'Origin');
  return response;
}

async function submitFeedback(request, env) {
  if (request.method !== 'POST') return json({ error: 'Method not allowed' }, 405);
  if (!request.headers.get('Content-Type')?.toLowerCase().startsWith('application/json')) {
    return json({ error: 'Expected JSON' }, 415);
  }
  const declaredSize = Number(request.headers.get('Content-Length') || 0);
  if (declaredSize > 12000) return json({ error: 'Feedback too long' }, 413);
  let data;
  try {
    const raw = await request.text();
    if (encoder.encode(raw).length > 12000) return json({ error: 'Feedback too long' }, 413);
    data = JSON.parse(raw);
  } catch {
    return json({ error: 'Invalid JSON' }, 400);
  }
  if (!data || typeof data !== 'object' || Array.isArray(data)) {
    return json({ error: 'Invalid feedback' }, 400);
  }
  // Hidden field catches simple bots without revealing which check fired.
  if (data.website) return json({ ok: true });
  const category = data.category;
  const message = typeof data.message === 'string' ? data.message.trim() : '';
  const email = typeof data.email === 'string' ? data.email.trim() : '';
  const context = typeof data.context === 'string' ? data.context.trim() : '';
  if (!CATEGORIES.has(category) || message.length < 10 || message.length > 2000 ||
      context.length > 160 || /[\r\n]/.test(context) || (email && !validEmail(email))) {
    return json({ error: 'Check category, message, and email' }, 400);
  }
  if (!env.FEEDBACK_LIMITER || !env.AWS_ACCESS_KEY_ID || !env.AWS_SECRET_ACCESS_KEY) {
    return json({ error: 'Feedback unavailable. Please email support.' }, 503);
  }
  const ip = request.headers.get('CF-Connecting-IP') || 'unknown';
  const { success } = await env.FEEDBACK_LIMITER.limit({ key: `feedback:${ip}` });
  if (!success) return json({ error: 'Too many messages. Try again later.' }, 429);
  try {
    await sendSesEmail(env, {
      to: env.FEEDBACK_TO_EMAIL || 'support@waddlewars.io',
      replyTo: email || undefined,
      subject: `Waddle Wars feedback: ${category}`,
      text: [
        `Category: ${category}`,
        `Reply email: ${email || 'Not provided'}`,
        ...(context ? [`Game: ${context}`] : []),
        '',
        message,
      ].join('\n'),
    });
  } catch {
    return json({ error: 'Could not send feedback. Please email support.' }, 502);
  }
  return json({ ok: true });
}
