import { sendSesEmail } from './ses.js';

const DAY_MS = 24 * 60 * 60 * 1000;
const WELCOME_DELAY_MS = 48 * 60 * 60 * 1000;
const DIGEST_MIN_AFTER_WELCOME_MS = 5 * DAY_MS;
const DIGEST_CADENCE_MS = (7 * 24 - 1) * 60 * 60 * 1000; // 167h avoids daily cron boundary drift.
const DEFAULT_BATCH_LIMIT = 20;
const SAFE_EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const SAFE_TOKEN = /^[a-f0-9]{64}$/;
const DRIP_FROM_NAME = 'Mike from Waddle Wars';
const PLAY_URL = 'https://play.waddlewars.io/?utm_source=email&utm_medium=email';
const DAILY_TRAIL_URL = 'https://waddlewars.io/daily-trail.html?utm_source=email&utm_medium=email';
const LEADERBOARD_URL = 'https://waddlewars.io/leaderboard.html?utm_source=email&utm_medium=email';
const APP_STORE_URL = 'https://apps.apple.com/us/app/waddle-wars-penguin-panic/id6818416048';
const GOOGLE_PLAY_URL = 'https://play.google.com/store/apps/details?id=com.blubberandbyte.waddlewars';
const APP_STORE_BADGE_URL = 'https://waddlewars.io/email-app-store-badge.png';
const GOOGLE_PLAY_BADGE_URL = 'https://waddlewars.io/email-google-play-badge.png';
const LOGO_URL = 'https://waddlewars.io/apple-touch-icon.png';
const BANNER_URL = 'https://waddlewars.io/oauth-feature.png';
const FONT_STACK = "Inter,-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Helvetica,Arial,sans-serif";
const DAILY_TRAIL_VARIANTS = [
  {
    name: 'Ridge Trail',
    biome: 'Daylight',
    cue: 'jump the ridges for bonus fish',
    tip: 'Time your jumps off the daylight crests to grab the high fish arcs and keep your speed up.',
  },
  {
    name: 'Switchback Trail',
    biome: 'Dusk',
    cue: 'follow the fish between lanes',
    tip: 'Follow the fish arcs early on the dusk turns so the barriers never pin you into an outside lane.',
  },
  {
    name: 'Ramp Trail',
    biome: 'Aurora',
    cue: 'launch off ramps for bonus fish',
    tip: 'Hit the aurora ramps square in the lane to clear hazards cleanly and scoop the airborne fish.',
  },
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

function escapeHtml(value) {
  return String(value).replace(/[&<>"']/g, ch => ({
    '&': '&amp;',
    '<': '&lt;',
    '>': '&gt;',
    '"': '&quot;',
    "'": '&#39;',
  }[ch]));
}

function sanitizeDisplayName(raw) {
  const cleaned = String(raw || 'Penguin').replace(/[\r\n]+/g, ' ').trim().slice(0, 24);
  return cleaned || 'Penguin';
}

function rankBadgeColor(rank) {
  if (rank === 1) return '#ffd978';
  if (rank === 2) return '#d9ecff';
  if (rank === 3) return '#f3be91';
  return '#8fe0ff';
}

export function buildDigestEmail(topEntries, unsubUrl, mailingAddress, now = new Date()) {
  const trail = dailyTrailForDate(now);
  const topFive = topEntries.slice(0, 5);
  const cutoffEntry = topEntries.length >= 6 ? topEntries[Math.min(topEntries.length, 10) - 1] : null;
  const cutoffRank = cutoffEntry
    ? (Number.isInteger(cutoffEntry?.rank) && cutoffEntry.rank > 0 ? cutoffEntry.rank : Math.min(topEntries.length, 10))
    : null;
  const cutoffScore = cutoffEntry ? Number(cutoffEntry.value || 0).toLocaleString('en-US') : null;

  const formattedRows = topFive.map((entry, idx) => {
    const rank = Number.isInteger(entry?.rank) && entry.rank > 0 ? entry.rank : idx + 1;
    const name = sanitizeDisplayName(entry?.name);
    const score = Number(entry?.value || 0).toLocaleString('en-US');
    return { rank, name, score };
  });

  const boardLines = formattedRows.map(r => `#${r.rank} ${r.name} - ${r.score} pts`);
  const cutoffText = cutoffEntry
    ? `Top ${cutoffRank} cutoff right now: ${cutoffScore} pts. Think you can beat it?`
    : 'Post a Waddle Run score to climb onto the live global board.';

  const subject = `Today's Daily Trail: ${trail.name} + Waddle Run top scores`;
  const preheader = `1,200 m in ${trail.biome} with unlimited tries, Daily Play Streak bonus fish, and ${cutoffEntry ? `${cutoffScore} pts to crack the global Top ${cutoffRank}` : 'live global Waddle Run rankings'}.`;

  const boardRowsHtml = formattedRows.map((row, idx) => {
    const borderTop = idx === 0 ? '' : 'border-top:1px solid #163a57;';
    const rankColor = rankBadgeColor(row.rank);
    const safeName = escapeHtml(row.name);
    const safeScore = escapeHtml(row.score);
    return `<tr>
                      <td style="${borderTop}padding:10px 6px 10px 12px;font-family:${FONT_STACK};font-size:13px;line-height:19px;color:${rankColor};font-weight:900;width:30px;white-space:nowrap;">#${row.rank}</td>
                      <td style="${borderTop}padding:10px 6px;font-family:${FONT_STACK};font-size:13px;line-height:19px;color:#f4f9ff;font-weight:700;word-break:break-word;">${safeName}</td>
                      <td align="right" style="${borderTop}padding:10px 12px 10px 6px;font-family:${FONT_STACK};font-size:13px;line-height:19px;color:#b8f0ff;font-weight:800;white-space:nowrap;font-variant-numeric:tabular-nums;">${safeScore} pts</td>
                    </tr>`;
  }).join('\n');

  const safeTrailName = escapeHtml(trail.name);
  const safeTrailBiomeUpper = escapeHtml(trail.biome.toUpperCase());
  const safeTrailTip = escapeHtml(trail.tip);
  const safePreheader = escapeHtml(preheader);
  const safeCutoffText = escapeHtml(cutoffText);
  const safePlayUrl = escapeHtml(PLAY_URL);
  const safeDailyTrailUrl = escapeHtml(DAILY_TRAIL_URL);
  const safeLeaderboardUrl = escapeHtml(LEADERBOARD_URL);
  const safeMailingAddress = escapeHtml(mailingAddress);
  const safeUnsubUrl = escapeHtml(unsubUrl);

  const html = `<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <meta name="color-scheme" content="light dark">
  <meta name="supported-color-schemes" content="light dark">
  <title>${escapeHtml(subject)}</title>
  <style>:root{color-scheme:light dark;supported-color-schemes:light dark;}</style>
</head>
<body style="margin:0;padding:0;background-color:#071725;background-image:linear-gradient(#071725,#071725);font-family:${FONT_STACK};color:#f4f9ff;">
  <div style="display:none;max-height:0;overflow:hidden;opacity:0;mso-hide:all;">${safePreheader}</div>
  <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" bgcolor="#071725" style="background-color:#071725;background-image:linear-gradient(#071725,#071725);width:100%;">
    <tr>
      <td align="center" style="padding:18px 6px;">
        <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" bgcolor="#0e2a42" style="width:100%;max-width:584px;background-color:#0e2a42;background-image:linear-gradient(#0e2a42,#0e2a42);border:1px solid #1e4d73;border-radius:20px;border-collapse:separate;overflow:hidden;">
          <tr>
            <td style="padding:20px 14px;">
              <!-- Brand Header -->
              <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="width:100%;margin-bottom:18px;">
                <tr>
                  <td valign="middle" style="padding:0;">
                    <table role="presentation" cellpadding="0" cellspacing="0" border="0">
                      <tr>
                        <td valign="middle" style="padding-right:8px;">
                          <a href="${safePlayUrl}" style="text-decoration:none;"><img src="${LOGO_URL}" width="36" height="36" alt="Waddle Wars" style="display:block;width:36px;height:36px;border-radius:9px;border:0;"></a>
                        </td>
                        <td valign="middle" style="font-family:${FONT_STACK};font-size:15px;line-height:20px;font-weight:900;letter-spacing:-0.03em;color:#f4f9ff;white-space:nowrap;">WADDLE WARS</td>
                      </tr>
                    </table>
                  </td>
                  <td align="right" valign="middle" style="padding:0;">
                    <span style="display:inline-block;background-color:#081c2c;background-image:linear-gradient(#081c2c,#081c2c);border:1px solid #29638f;color:#8fe0ff;font-family:${FONT_STACK};font-size:10px;line-height:13px;letter-spacing:0.06em;padding:5px 8px;border-radius:999px;font-weight:800;white-space:nowrap;">PENGUIN CLUB</span>
                  </td>
                </tr>
              </table>

              <!-- Hero Banner -->
              <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="width:100%;margin-bottom:22px;">
                <tr>
                  <td style="padding:0;">
                    <a href="${safePlayUrl}" style="display:block;text-decoration:none;">
                      <img src="${BANNER_URL}" width="554" alt="Waddle Wars penguin sprinting across the arctic basecamp" style="display:block;width:100%;max-width:554px;height:auto;border-radius:14px;border:0;">
                    </a>
                  </td>
                </tr>
              </table>

              <!-- Today's Challenge -->
              <p style="margin:0 0 6px 0;font-family:${FONT_STACK};font-size:12px;line-height:16px;letter-spacing:0.14em;font-weight:800;color:#8fe0ff;">TODAY'S DAILY TRAIL &middot; ${safeTrailBiomeUpper} &middot; 1,200 M</p>
              <h1 style="margin:0 0 10px 0;font-family:${FONT_STACK};font-size:28px;line-height:34px;font-weight:900;letter-spacing:-0.02em;color:#ffffff;">${safeTrailName}</h1>
              <p style="margin:0 0 16px 0;font-family:${FONT_STACK};font-size:15px;line-height:23px;color:#d6e7f4;">Today's 1,200 m course runs static hazards with unlimited tries until midnight UTC. ${safeTrailTip}</p>

              <!-- Daily Play Streak Box -->
              <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" bgcolor="#081c2c" style="width:100%;background-color:#081c2c;background-image:linear-gradient(#081c2c,#081c2c);border:1px solid #1c4768;border-radius:12px;border-collapse:separate;margin-bottom:20px;">
                <tr>
                  <td style="padding:12px 15px;font-family:${FONT_STACK};font-size:13px;line-height:19px;color:#c9dfee;">
                    <strong style="color:#a8eaff;">Daily Play Streak:</strong> Finish one run today for 25 to 150 bonus fish, plus custom penguin trails at 14 and 30 days.
                  </td>
                </tr>
              </table>

              <!-- Primary CTA -->
              <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="width:100%;margin-bottom:26px;">
                <tr>
                  <td align="center" style="padding:0 0 10px 0;">
                    <table role="presentation" cellpadding="0" cellspacing="0" border="0">
                      <tr>
                        <td align="center" bgcolor="#a8eaff" style="background-color:#a8eaff;background-image:linear-gradient(#a8eaff,#a8eaff);border-radius:12px;">
                          <a href="${safePlayUrl}" style="display:inline-block;padding:14px 26px;font-family:${FONT_STACK};font-size:15px;line-height:20px;font-weight:900;color:#062037;text-decoration:none;border-radius:12px;">Play ${safeTrailName} &rarr;</a>
                        </td>
                      </tr>
                    </table>
                  </td>
                </tr>
                <tr>
                  <td align="center" style="padding:0;">
                    <a href="${safeDailyTrailUrl}" style="font-family:${FONT_STACK};font-size:13px;line-height:18px;font-weight:700;color:#8fe0ff;text-decoration:underline;">Route preview &amp; streak rewards</a>
                  </td>
                </tr>
              </table>

              <!-- Live Waddle Run Scoreboard -->
              <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" bgcolor="#081c2c" style="width:100%;background-color:#081c2c;background-image:linear-gradient(#081c2c,#081c2c);border:1px solid #1c4768;border-radius:16px;border-collapse:separate;overflow:hidden;margin-bottom:22px;">
                <tr>
                  <td colspan="3" style="padding:12px 12px 9px 12px;border-bottom:1px solid #1c4768;">
                    <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="width:100%;">
                      <tr>
                        <td style="font-family:${FONT_STACK};font-size:12px;line-height:16px;letter-spacing:0.12em;font-weight:800;color:#8fe0ff;">WADDLE RUN TOP 5</td>
                        <td align="right" style="font-family:${FONT_STACK};font-size:12px;line-height:16px;font-weight:700;">
                          <a href="${safeLeaderboardUrl}" style="color:#b8f0ff;text-decoration:none;">Full Top 10 &rarr;</a>
                        </td>
                      </tr>
                    </table>
                  </td>
                </tr>
                ${boardRowsHtml}
                <tr>
                  <td colspan="3" bgcolor="#0c263b" style="background-color:#0c263b;background-image:linear-gradient(#0c263b,#0c263b);border-top:1px solid #1c4768;padding:11px 12px;font-family:${FONT_STACK};font-size:13px;line-height:19px;color:#d6e7f4;text-align:center;">
                    ${safeCutoffText}
                  </td>
                </tr>
              </table>

              <!-- Play Anywhere Strip -->
              <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="width:100%;margin-bottom:22px;">
                <tr>
                  <td align="center" style="padding:0 0 10px 0;font-family:${FONT_STACK};font-size:11px;line-height:14px;letter-spacing:0.14em;font-weight:800;color:#8aa7bc;">GET THE MOBILE APP</td>
                </tr>
                <tr>
                  <td align="center" style="padding:0;font-size:0;line-height:0;">
                    <a href="${APP_STORE_URL}" style="display:inline-block;vertical-align:middle;margin:4px 4px;text-decoration:none;"><img src="${APP_STORE_BADGE_URL}" width="120" height="40" alt="Download on the App Store" style="display:block;width:120px;height:40px;border:0;"></a>
                    <a href="${GOOGLE_PLAY_URL}" style="display:inline-block;vertical-align:middle;margin:4px 4px;text-decoration:none;"><img src="${GOOGLE_PLAY_BADGE_URL}" width="134" height="40" alt="Get it on Google Play" style="display:block;width:134px;height:40px;border:0;"></a>
                  </td>
                </tr>
                <tr>
                  <td align="center" style="padding:10px 0 0 0;">
                    <a href="${safePlayUrl}" style="font-family:${FONT_STACK};font-size:12px;line-height:17px;font-weight:700;color:#8fe0ff;text-decoration:underline;">Or play instantly in your browser</a>
                  </td>
                </tr>
              </table>

              <!-- Personal Sign-Off -->
              <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="width:100%;border-top:1px solid #1c4768;">
                <tr>
                  <td style="padding:18px 0 0 0;font-family:${FONT_STACK};font-size:14px;line-height:22px;color:#d6e7f4;">
                    <p style="margin:0 0 12px 0;">Got an idea for a new obstacle or penguin trail? Hit reply and tell me. I read every note.</p>
                    <p style="margin:0;color:#ffffff;font-weight:700;">Mike<br><span style="color:#8fe0ff;font-weight:600;">Waddle Wars</span></p>
                  </td>
                </tr>
              </table>
            </td>
          </tr>
        </table>

        <!-- CAN-SPAM Footer -->
        <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="width:100%;max-width:584px;">
          <tr>
            <td align="center" style="padding:18px 16px 6px 16px;font-family:${FONT_STACK};font-size:12px;line-height:19px;color:#8aa7bc;">
              Ninja Consulting LLC (Waddle Wars)<br>
              ${safeMailingAddress}<br>
              <a href="${safeUnsubUrl}" style="color:#8fe0ff;text-decoration:underline;">Unsubscribe</a>
            </td>
          </tr>
        </table>
      </td>
    </tr>
  </table>
</body>
</html>`;

  const text = [
    `Today's Daily Trail: ${trail.name} (${trail.biome}, 1,200 m)`,
    '',
    `Today's 1,200 m course runs static hazards with unlimited tries until midnight UTC. ${trail.tip}`,
    'Daily Play Streak: Finish one run today for 25 to 150 bonus fish, plus custom penguin trails at 14 and 30 days.',
    '',
    `Play ${trail.name}: ${PLAY_URL}`,
    `Route preview & streak rewards: ${DAILY_TRAIL_URL}`,
    '',
    'Waddle Run Top 5:',
    ...boardLines,
    '',
    cutoffText,
    `Full Top 10: ${LEADERBOARD_URL}`,
    '',
    'Play anywhere:',
    `- Browser: ${PLAY_URL}`,
    `- iOS App Store: ${APP_STORE_URL}`,
    `- Google Play: ${GOOGLE_PLAY_URL}`,
    '',
    'Got an idea for a new obstacle or penguin trail? Hit reply and tell me. I read every note.',
    '',
    'Mike',
    'Waddle Wars',
    '',
    '---',
    'Ninja Consulting LLC (Waddle Wars)',
    mailingAddress,
    `Unsubscribe: ${unsubUrl}`,
  ].join('\n');

  return { subject, text, html };
}

async function fetchWeeklyTopScores(env) {
  if (!env.LEADERBOARD) return [];
  try {
    const response = await env.LEADERBOARD.fetch(
      'https://waddle-wars-leaderboard.ninjaconsultingllc.workers.dev/api/leaderboard?mode=runner&course=runner&limit=10',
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
      .slice(0, 10);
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
              html: message.html,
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
