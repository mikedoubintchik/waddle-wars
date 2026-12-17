import { sendSesEmail } from './ses.js';

const DAY_MS = 24 * 60 * 60 * 1000;
const WELCOME_DELAY_MS = 48 * 60 * 60 * 1000;
const DIGEST_MIN_AFTER_WELCOME_MS = 5 * DAY_MS;
const DIGEST_CADENCE_MS = (7 * 24 - 1) * 60 * 60 * 1000; // 167h avoids daily cron boundary drift.
const DEFAULT_BATCH_LIMIT = 20;
const SAFE_EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const SAFE_TOKEN = /^[a-f0-9]{64}$/;
const DRIP_FROM_NAME = 'Mike from Waddle Wars';
const DAILY_TRAIL_VARIANTS = [
  { name: 'Ridge Trail', biome: 'Daylight', cue: 'jump the ridges for bonus fish' },
  { name: 'Switchback Trail', biome: 'Dusk', cue: 'follow the fish between lanes' },
  { name: 'Ramp Trail', biome: 'Aurora', cue: 'launch off ramps for bonus fish' },
];

function dailyTrailForDate(date) {
  const utcDayStart = Date.UTC(date.getUTCFullYear(), date.getUTCMonth(), date.getUTCDate());
  const day = new Date(utcDayStart).toISOString().slice(0, 10);
  const epochDay = Math.floor(utcDayStart / DAY_MS);
  const variant = DAILY_TRAIL_VARIANTS[((epochDay % 3) + 3) % 3];
  return { day, ...variant };
}

/** Strictly fail-closed unless commercial drip is enabled with a physical mailing address. */
export function canSendCommercialDrip(env) {
  if (!env || env.NEWSLETTER_DRIP_ENABLED !== 'true') {
    return { ok: false, reason: 'disabled' };
  }
  const address = typeof env.NEWSLETTER_MAILING_ADDRESS === 'string'
    ? env.NEWSLETTER_MAILING_ADDRESS.trim()
    : '';
  if (!address) {
    return { ok: false, reason: 'missing_mailing_address' };
  }
  if (!env.ANALYTICS_DB || !env.AWS_ACCESS_KEY_ID || !env.AWS_SECRET_ACCESS_KEY) {
    return { ok: false, reason: 'missing_bindings' };
  }
  return { ok: true, mailingAddress: address };
}

function unsubscribeUrl(token) {
  return `https://waddlewars.io/api/newsletter/unsubscribe?token=${token}`;
}

function listUnsubscribeHeaders(unsubUrl) {
  return [
    { Name: 'List-Unsubscribe', Value: `<${unsubUrl}>` },
    { Name: 'List-Unsubscribe-Post', Value: 'List-Unsubscribe=One-Click' },
  ];
}

function buildWelcomeEmail(unsubUrl, mailingAddress) {
  return {
    subject: "How's Waddle Wars treating you?",
    text: [
      'Hey! Thanks for joining the Penguin Club.',
      '',
      "Quick question while your first runs are still fresh: how is Waddle Wars feeling so far? I'd love to hear what you're enjoying, one thing you wish we'd add or change, or if anything lagged or felt off on your device.",
      '',
      'Just hit reply. I read every note myself, and player ideas drive what we build and fix next.',
      '',
      'Jump back in:',
      '- Play in your browser: https://play.waddlewars.io/',
      "- Today's Daily Trail: https://waddlewars.io/daily-trail.html",
      '- Global leaderboard: https://waddlewars.io/leaderboard.html',
      '',
      'Thanks for playing,',
      'Mike',
      'Waddle Wars',
      '',
      '---',
      'Ninja Consulting LLC (Waddle Wars)',
      mailingAddress,
      `Unsubscribe: ${unsubUrl}`,
    ].join('\n'),
  };
}

function sanitizeDisplayName(raw) {
  const cleaned = String(raw || 'Penguin').replace(/[\r\n]+/g, ' ').trim().slice(0, 24);
  return cleaned || 'Penguin';
}

function buildDigestEmail(topEntries, unsubUrl, mailingAddress, now = new Date()) {
  const trail = dailyTrailForDate(now);
  const boardLines = topEntries.map((entry, idx) => {
    const rank = Number.isInteger(entry?.rank) && entry.rank > 0 ? entry.rank : idx + 1;
    const score = Number(entry?.value || 0).toLocaleString('en-US');
    return `#${rank} ${sanitizeDisplayName(entry?.name)} - ${score} pts`;
  });
  return {
    subject: `Today's Daily Trail (${trail.name}) & Waddle Wars top scores`,
    text: [
      "Hey! Here's your weekly Waddle Wars check-in.",
      '',
      `Today's Daily Trail (${trail.day}) is ${trail.name} in ${trail.biome}, a 1,200 m route where you ${trail.cue} with unlimited tries before the daily reset.`,
      '',
      'Current all-time top 5 in Waddle Run:',
      ...boardLines,
      '',
      'Jump back in:',
      '- Play in your browser: https://play.waddlewars.io/',
      "- Preview today's Daily Trail: https://waddlewars.io/daily-trail.html",
      '- Full global leaderboard: https://waddlewars.io/leaderboard.html',
      '',
      "Got an idea for a new obstacle, penguin trail, or mode you'd love to see next? Just hit reply and tell me.",
      '',
      'Thanks for playing,',
      'Mike',
      'Waddle Wars',
      '',
      '---',
      'Ninja Consulting LLC (Waddle Wars)',
      mailingAddress,
      `Unsubscribe: ${unsubUrl}`,
    ].join('\n'),
  };
}

async function fetchWeeklyTopScores(env) {
  if (!env.LEADERBOARD) return [];
  try {
    const response = await env.LEADERBOARD.fetch(
      'https://waddle-wars-leaderboard.ninjaconsultingllc.workers.dev/api/leaderboard?mode=runner&course=runner&limit=5',
      {
        headers: { 'User-Agent': 'WaddleWarsDigest/1' },
        signal: AbortSignal.timeout(8000),
      },
    );
    if (!response.ok) {
      await response.body?.cancel();
      return [];
    }
    const body = await response.json();
    if (!Array.isArray(body?.entries)) return [];
    return body.entries
      .filter(row => row && Number.isFinite(Number(row.value)) && Number(row.value) > 0)
      .slice(0, 5);
  } catch {
    return [];
  }
}

function isEligibleRow(row) {
  return Boolean(
    row &&
    typeof row.email_hash === 'string' &&
    typeof row.email === 'string' &&
    row.email.length <= 254 &&
    SAFE_EMAIL.test(row.email) &&
    typeof row.unsubscribe_token === 'string' &&
    SAFE_TOKEN.test(row.unsubscribe_token) &&
    (!row.status || row.status === 'subscribed') &&
    !row.unsubscribed_at
  );
}

/** Run one bounded daily drip batch: Day-2 welcome/feedback + weekly top-scores digest. */
export async function runNewsletterDrip(env, options = {}) {
  const guard = canSendCommercialDrip(env);
  if (!guard.ok) {
    return { ran: false, reason: guard.reason, welcomeSent: 0, digestSent: 0, errors: 0 };
  }

  const now = options.now instanceof Date ? options.now : new Date(options.now ?? Date.now());
  const nowMs = now.getTime();
  const nowIso = now.toISOString();
  const batchLimit = Math.max(1, Math.min(Number(options.batchLimit || DEFAULT_BATCH_LIMIT), 50));
  const replyTo = env.FEEDBACK_TO_EMAIL || 'support@waddlewars.io';

  const welcomeCutoff = new Date(nowMs - WELCOME_DELAY_MS).toISOString();
  const digestWelcomeCutoff = new Date(nowMs - DIGEST_MIN_AFTER_WELCOME_MS).toISOString();
  const digestCadenceCutoff = new Date(nowMs - DIGEST_CADENCE_MS).toISOString();

  let welcomeSent = 0;
  let digestSent = 0;
  let errors = 0;
  let digestSkippedReason = null;

  const welcomeResult = await env.ANALYTICS_DB.prepare(
    `SELECT email_hash, email, status, unsubscribe_token, confirmed_at, unsubscribed_at
     FROM newsletter_subscribers
     WHERE status = 'subscribed'
       AND unsubscribed_at IS NULL
       AND confirmed_at IS NOT NULL
       AND confirmed_at <= ?
       AND welcome_sent_at IS NULL
     ORDER BY confirmed_at ASC
     LIMIT ?`
  ).bind(welcomeCutoff, batchLimit).all();

  const welcomeRows = Array.isArray(welcomeResult?.results) ? welcomeResult.results : [];
  for (const row of welcomeRows) {
    if (!isEligibleRow(row)) continue;
    const unsubUrl = unsubscribeUrl(row.unsubscribe_token);
    const message = buildWelcomeEmail(unsubUrl, guard.mailingAddress);
    try {
      await sendSesEmail(env, {
        to: row.email,
        replyTo,
        fromName: DRIP_FROM_NAME,
        subject: message.subject,
        text: message.text,
        headers: listUnsubscribeHeaders(unsubUrl),
      });
      await env.ANALYTICS_DB.prepare(
        `UPDATE newsletter_subscribers
         SET welcome_sent_at = ?, updated_at = ?
         WHERE email_hash = ? AND status = 'subscribed' AND unsubscribed_at IS NULL`
      ).bind(nowIso, nowIso, row.email_hash).run();
      welcomeSent++;
    } catch {
      errors++;
    }
  }

  const remainingSlots = batchLimit - welcomeRows.length;
  if (remainingSlots > 0) {
    const digestResult = await env.ANALYTICS_DB.prepare(
      `SELECT email_hash, email, status, unsubscribe_token, confirmed_at, welcome_sent_at, last_digest_at, unsubscribed_at
       FROM newsletter_subscribers
       WHERE status = 'subscribed'
         AND unsubscribed_at IS NULL
         AND confirmed_at IS NOT NULL
         AND welcome_sent_at IS NOT NULL
         AND welcome_sent_at <= ?
         AND (last_digest_at IS NULL OR last_digest_at <= ?)
       ORDER BY COALESCE(last_digest_at, confirmed_at) ASC
       LIMIT ?`
    ).bind(digestWelcomeCutoff, digestCadenceCutoff, remainingSlots).all();

    const digestRows = Array.isArray(digestResult?.results) ? digestResult.results : [];
    if (digestRows.length > 0) {
      const topEntries = await fetchWeeklyTopScores(env);
      if (topEntries.length === 0) {
        digestSkippedReason = 'leaderboard_unavailable';
      } else {
        for (const row of digestRows) {
          if (!isEligibleRow(row)) continue;
          const unsubUrl = unsubscribeUrl(row.unsubscribe_token);
          const message = buildDigestEmail(topEntries, unsubUrl, guard.mailingAddress, now);
          try {
            await sendSesEmail(env, {
              to: row.email,
              replyTo,
              fromName: DRIP_FROM_NAME,
              subject: message.subject,
              text: message.text,
              headers: listUnsubscribeHeaders(unsubUrl),
            });
            await env.ANALYTICS_DB.prepare(
              `UPDATE newsletter_subscribers
               SET last_digest_at = ?, updated_at = ?
               WHERE email_hash = ? AND status = 'subscribed' AND unsubscribed_at IS NULL`
            ).bind(nowIso, nowIso, row.email_hash).run();
            digestSent++;
          } catch {
            errors++;
          }
        }
      }
    }
  }

  return {
    ran: true,
    welcomeSent,
    digestSent,
    errors,
    ...(digestSkippedReason ? { digestSkippedReason } : {}),
  };
}
