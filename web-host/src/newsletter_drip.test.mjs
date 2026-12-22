import test from 'node:test';
import assert from 'node:assert/strict';
import { webcrypto } from 'node:crypto';
import { spawnSync } from 'node:child_process';
import { buildDigestEmail, canSendCommercialDrip, runNewsletterDrip } from './newsletter_drip.js';
import worker from './worker.js';

globalThis.crypto ??= webcrypto;

function dripDb(initialRows = []) {
  const rows = new Map(initialRows.map(r => [r.email_hash, { ...r }]));
  const queries = [];
  return {
    rows,
    queries,
    async batch(stmts) {
      for (const s of stmts) if (s?.run) await s.run();
    },
    prepare(sql) {
      return {
        bind(...args) {
          return {
            async run() {
              queries.push({ sql, args });
              if (sql.includes('SET welcome_sent_at = ?')) {
                const [welcomeSentAt, updatedAt, emailHash] = args;
                const row = rows.get(emailHash);
                if (row && row.status === 'subscribed' && !row.unsubscribed_at) {
                  row.welcome_sent_at = welcomeSentAt;
                  row.updated_at = updatedAt;
                }
              } else if (sql.includes('SET last_digest_at = ?')) {
                const [lastDigestAt, updatedAt, emailHash] = args;
                const row = rows.get(emailHash);
                if (row && row.status === 'subscribed' && !row.unsubscribed_at) {
                  row.last_digest_at = lastDigestAt;
                  row.updated_at = updatedAt;
                }
              }
              return { success: true };
            },
            async all() {
              queries.push({ sql, args });
              if (sql.includes('AND welcome_sent_at IS NULL')) {
                const [cutoff, limit] = args;
                const results = [...rows.values()]
                  .filter(r => r.status === 'subscribed' && !r.unsubscribed_at && r.confirmed_at && r.confirmed_at <= cutoff && !r.welcome_sent_at)
                  .sort((a, b) => a.confirmed_at.localeCompare(b.confirmed_at))
                  .slice(0, limit);
                return { results };
              }
              if (sql.includes('AND welcome_sent_at IS NOT NULL')) {
                const [welcomeCutoff, cadenceCutoff, limit] = args;
                const results = [...rows.values()]
                  .filter(r =>
                    r.status === 'subscribed' &&
                    !r.unsubscribed_at &&
                    r.confirmed_at &&
                    r.welcome_sent_at &&
                    r.welcome_sent_at <= welcomeCutoff &&
                    (!r.last_digest_at || r.last_digest_at <= cadenceCutoff))
                  .sort((a, b) => (a.last_digest_at || a.confirmed_at).localeCompare(b.last_digest_at || b.confirmed_at))
                  .slice(0, limit);
                return { results };
              }
              throw new Error('Unexpected SQL all(): ' + sql);
            },
          };
        },
      };
    },
  };
}

function subscriber(id, overrides = {}) {
  return {
    email_hash: id.repeat(64).slice(0, 64),
    email: `player-${id}@example.com`,
    status: 'subscribed',
    source: 'website',
    confirm_token: 'c'.repeat(63) + id,
    unsubscribe_token: 'a'.repeat(63) + id,
    created_at: '2026-12-01T12:00:00.000Z',
    confirmed_at: '2026-12-01T12:00:00.000Z',
    unsubscribed_at: null,
    updated_at: '2026-12-01T12:00:00.000Z',
    welcome_sent_at: null,
    last_digest_at: null,
    ...overrides,
  };
}

function makeEnv(overrides = {}) {
  return {
    ANALYTICS_DB: dripDb(),
    AWS_ACCESS_KEY_ID: 'test-key',
    AWS_SECRET_ACCESS_KEY: 'test-secret',
    AWS_REGION: 'us-east-1',
    SES_FROM_EMAIL: 'support@waddlewars.io',
    FEEDBACK_TO_EMAIL: 'support@waddlewars.io',
    NEWSLETTER_DRIP_ENABLED: 'true',
    NEWSLETTER_MAILING_ADDRESS: '123 Iceberg Way, Suite 100, Raleigh, NC 27601',
    LEADERBOARD: {
      fetch: async () => Response.json({
        mode: 'runner',
        course: 'runner',
        entries: [
          { rank: 1, name: 'GUAPI', value: 79455 },
          { rank: 2, name: 'Penguini2', value: 62531 },
        ],
      }),
    },
    ...overrides,
  };
}

test('fail-closed CAN-SPAM guard blocks sending unless flag is "true" and physical address is non-empty', async t => {
  let dbPrepared = false;
  let fetchCalled = false;
  t.mock.method(globalThis, 'fetch', () => {
    fetchCalled = true;
    return new Response('{}', { status: 200 });
  });

  const guardDb = {
    prepare() {
      dbPrepared = true;
      throw new Error('DB must not be queried when guard fails closed');
    },
  };

  for (const badEnv of [
    {},
    makeEnv({ ANALYTICS_DB: guardDb, NEWSLETTER_DRIP_ENABLED: undefined }),
    makeEnv({ ANALYTICS_DB: guardDb, NEWSLETTER_DRIP_ENABLED: 'false' }),
    makeEnv({ ANALYTICS_DB: guardDb, NEWSLETTER_DRIP_ENABLED: '1' }),
    makeEnv({ ANALYTICS_DB: guardDb, NEWSLETTER_DRIP_ENABLED: true }),
    makeEnv({ ANALYTICS_DB: guardDb, NEWSLETTER_MAILING_ADDRESS: undefined }),
    makeEnv({ ANALYTICS_DB: guardDb, NEWSLETTER_MAILING_ADDRESS: '' }),
    makeEnv({ ANALYTICS_DB: guardDb, NEWSLETTER_MAILING_ADDRESS: '   \n\t  ' }),
    makeEnv({ ANALYTICS_DB: guardDb, AWS_ACCESS_KEY_ID: '' }),
    makeEnv({ ANALYTICS_DB: guardDb, AWS_SECRET_ACCESS_KEY: '' }),
  ]) {
    assert.equal(canSendCommercialDrip(badEnv).ok, false);
    const result = await runNewsletterDrip(badEnv);
    assert.equal(result.ran, false);
    assert.equal(result.welcomeSent, 0);
    assert.equal(result.digestSent, 0);
  }
  assert.equal(dbPrepared, false);
  assert.equal(fetchCalled, false);
});

test('Day-2 welcome sends at >=48h only to active subscribed rows with RFC 8058 headers and mailing address', async t => {
  const now = new Date('2026-12-16T12:00:00.000Z');
  const db = dripDb([
    subscriber('1', { confirmed_at: '2026-12-14T11:59:59.000Z' }), // eligible (>48h)
    subscriber('2', { confirmed_at: '2026-12-14T12:00:01.000Z' }), // too recent (<48h)
    subscriber('3', { confirmed_at: '2026-12-10T12:00:00.000Z', welcome_sent_at: '2026-12-12T12:00:00.000Z', last_digest_at: '2026-12-15T12:00:00.000Z' }), // already welcomed & recent digest
    subscriber('4', { status: 'unsubscribed', unsubscribed_at: '2026-12-12T00:00:00.000Z', confirmed_at: '2026-12-01T12:00:00.000Z' }),
    subscriber('5', { status: 'pending', confirmed_at: null }),
    subscriber('6', { status: 'subscribed', unsubscribed_at: '2026-12-15T00:00:00.000Z', confirmed_at: '2026-12-01T12:00:00.000Z' }),
  ]);

  const sent = [];
  t.mock.method(globalThis, 'fetch', async (url, opts) => {
    sent.push({ url, body: JSON.parse(opts.body) });
    return new Response('{}', { status: 200 });
  });

  const env = makeEnv({ ANALYTICS_DB: db });
  const res = await runNewsletterDrip(env, { now });
  assert.deepEqual(res, { ran: true, welcomeSent: 1, digestSent: 0, errors: 0 });
  assert.equal(sent.length, 1);

  const email = sent[0].body;
  assert.equal(email.FromEmailAddress, 'Mike from Waddle Wars <support@waddlewars.io>');
  assert.deepEqual(email.Destination.ToAddresses, ['player-1@example.com']);
  assert.equal(email.Content.Simple.Subject.Data, "How's Waddle Wars treating you?");
  assert.equal(email.Content.Simple.Body.Html, undefined);
  const body = email.Content.Simple.Body.Text.Data;
  assert.ok(body.includes('https://play.waddlewars.io/'));
  assert.ok(body.includes('Thanks for playing,\nMike\nWaddle Wars'));
  assert.ok(body.includes('123 Iceberg Way, Suite 100, Raleigh, NC 27601'));
  const row1 = db.rows.get('1'.repeat(64));
  assert.ok(body.includes(`Unsubscribe: https://waddlewars.io/api/newsletter/unsubscribe?token=${row1.unsubscribe_token}`));
  assert.deepEqual(email.Content.Simple.Headers, [
    { Name: 'List-Unsubscribe', Value: `<https://waddlewars.io/api/newsletter/unsubscribe?token=${row1.unsubscribe_token}>` },
    { Name: 'List-Unsubscribe-Post', Value: 'List-Unsubscribe=One-Click' },
  ]);
  assert.equal(row1.welcome_sent_at, now.toISOString());

  // Running again immediately sends nothing duplicate.
  const second = await runNewsletterDrip(env, { now });
  assert.deepEqual(second, { ran: true, welcomeSent: 0, digestSent: 0, errors: 0 });
});

test('weekly top-scores digest respects 5-day post-welcome gap, 7-day cadence, and leaderboard binding', async t => {
  const now = new Date('2026-12-16T12:00:00.000Z');
  const db = dripDb([
    // Eligible first digest: welcomed 6 days ago, no digest yet.
    subscriber('a', { confirmed_at: '2026-12-08T12:00:00.000Z', welcome_sent_at: '2026-12-10T12:00:00.000Z' }),
    // Too soon after welcome (3 days ago).
    subscriber('b', { confirmed_at: '2026-12-11T12:00:00.000Z', welcome_sent_at: '2026-12-13T12:00:00.000Z' }),
    // Digest sent 5 days ago -> skip.
    subscriber('c', { confirmed_at: '2026-12-01T12:00:00.000Z', welcome_sent_at: '2026-12-03T12:00:00.000Z', last_digest_at: '2026-12-11T12:00:00.000Z' }),
    // Digest sent 7 days ago -> eligible!
    subscriber('d', { confirmed_at: '2026-12-01T12:00:00.000Z', welcome_sent_at: '2026-12-03T12:00:00.000Z', last_digest_at: '2026-12-09T12:00:05.000Z' }),
    // Unsubscribed -> never sent.
    subscriber('e', { status: 'unsubscribed', confirmed_at: '2026-12-01T12:00:00.000Z', welcome_sent_at: '2026-12-03T12:00:00.000Z', unsubscribed_at: '2026-12-15T00:00:00.000Z' }),
  ]);

  const sent = [];
  const lbCalls = [];
  t.mock.method(globalThis, 'fetch', async (url, opts) => {
    assert.ok(String(url).includes('amazonaws.com/v2/email/outbound-emails'), 'Leaderboard must use service binding');
    sent.push(JSON.parse(opts.body));
    return new Response('{}', { status: 200 });
  });

  const env = makeEnv({
    ANALYTICS_DB: db,
    LEADERBOARD: {
      fetch: async (url) => {
        lbCalls.push(url);
        return Response.json({
          entries: [
            { rank: 1, name: 'GUAPI\nInjected', value: 78172 },
            { rank: 2, name: 'Penguini2', value: 62531 },
          ],
        });
      },
    },
  });

  const res = await runNewsletterDrip(env, { now });
  assert.deepEqual(res, { ran: true, welcomeSent: 0, digestSent: 2, errors: 0 });
  assert.equal(lbCalls.length, 1);
  assert.ok(lbCalls[0].includes('limit=10'));
  assert.deepEqual(sent.map(s => s.Destination.ToAddresses[0]).sort(), ['player-a@example.com', 'player-d@example.com']);
  for (const mail of sent) {
    assert.equal(mail.FromEmailAddress, 'Mike from Waddle Wars <support@waddlewars.io>');
    assert.equal(mail.Content.Simple.Subject.Data, "Today's Daily Trail: Switchback Trail + Waddle Run top scores");
    const body = mail.Content.Simple.Body.Text.Data;
    const html = mail.Content.Simple.Body.Html.Data;
    assert.ok(body.includes("Today's Daily Trail: Switchback Trail (Dusk, 1,200 m)"));
    assert.ok(body.includes('Waddle Run Top 5:'));
    assert.ok(body.includes('#1 GUAPI Injected - 78,172 pts'));
    assert.ok(body.includes('#2 Penguini2 - 62,531 pts'));
    assert.ok(body.includes('Mike\nWaddle Wars'));
    assert.ok(body.includes('123 Iceberg Way, Suite 100, Raleigh, NC 27601'));
    assert.ok(body.includes('Unsubscribe: https://waddlewars.io/api/newsletter/unsubscribe?token='));
    assert.ok(!body.includes('utm_campaign'));
    assert.ok(html.includes('https://waddlewars.io/apple-touch-icon.png'));
    assert.ok(html.includes('https://waddlewars.io/oauth-feature.png'));
    assert.ok(html.includes('https://waddlewars.io/email-app-store-badge.png'));
    assert.ok(html.includes('https://waddlewars.io/email-google-play-badge.png'));
    assert.ok(!/\.svg\b/i.test(html));
    assert.ok(!html.includes('utm_campaign'));
    assert.ok(html.includes('https://play.waddlewars.io/?utm_source=email&amp;utm_medium=email'));
    assert.ok(html.includes('123 Iceberg Way, Suite 100, Raleigh, NC 27601'));
    assert.ok(html.includes('https://waddlewars.io/api/newsletter/unsubscribe?token='));
    assert.ok(html.includes('Post a Waddle Run score to climb onto the live global board.'));
    assert.ok(!/[—–]/.test(body));
    assert.ok(!/[—–]/.test(html));
    assert.equal(mail.Content.Simple.Headers[1].Value, 'List-Unsubscribe=One-Click');
  }
  assert.equal(db.rows.get('a'.repeat(64)).last_digest_at, now.toISOString());
  assert.equal(db.rows.get('d'.repeat(64)).last_digest_at, now.toISOString());
  assert.equal(db.rows.get('b'.repeat(64)).last_digest_at, null);
});

test('buildDigestEmail renders top 5 only, shows #10 cutoff callout, and escapes malicious names', () => {
  const entries = [
    { rank: 1, name: '<script>alert()</script>', value: 79455 },
    { rank: 2, name: '<img src=x onerror=1>&"\'', value: 78172 },
    { rank: 3, name: 'Penguini2', value: 62531 },
    { rank: 4, name: 'SnugglyBlizzard', value: 29140 },
    { rank: 5, name: 'SnappyGlider', value: 28099 },
    { rank: 6, name: 'ShouldNotShow6', value: 27609 },
    { rank: 7, name: 'ShouldNotShow7', value: 23473 },
    { rank: 8, name: 'ShouldNotShow8', value: 20219 },
    { rank: 9, name: 'ShouldNotShow9', value: 19362 },
    { rank: 10, name: 'SparklyGlider', value: 16591 },
  ];
  const unsub = 'https://waddlewars.io/api/newsletter/unsubscribe?token=' + 'f'.repeat(64);
  const addr = '123 Iceberg Way <Suite>, Raleigh & NC "27601"';
  const mail = buildDigestEmail(entries, unsub, addr, new Date('2026-12-22T12:00:00.000Z'));

  assert.equal(mail.subject, "Today's Daily Trail: Switchback Trail + Waddle Run top scores");
  assert.ok(mail.text.includes('Top 10 cutoff right now: 16,591 pts. Think you can beat it?'));
  assert.ok(!mail.text.includes('ShouldNotShow6'));
  assert.ok(!mail.text.includes('SparklyGlider'));

  assert.ok(mail.html.includes('Top 10 cutoff right now: 16,591 pts. Think you can beat it?'));
  assert.ok(!mail.html.includes('ShouldNotShow6'));
  assert.ok(!mail.html.includes('SparklyGlider'));
  assert.ok(!mail.html.includes('<script>'));
  assert.ok(!mail.html.includes('<img src=x'));
  assert.ok(mail.html.includes('&lt;script&gt;alert()&lt;/script&gt;'));
  assert.ok(mail.html.includes('&lt;img src=x onerror=1&gt;&amp;&quot;&#39;'));
  assert.ok(mail.html.includes('123 Iceberg Way &lt;Suite&gt;, Raleigh &amp; NC &quot;27601&quot;'));
  assert.ok(!mail.html.includes('2026-12-22'));
  assert.ok(!mail.text.includes('2026-12-22'));
  assert.ok(!/\.svg\b/i.test(mail.html));
  assert.ok(!/\.webp\b/i.test(mail.html));
  assert.ok(!mail.html.includes('utm_campaign'));
  assert.ok(!/[—–]/.test(mail.subject));
  assert.ok(!/[—–]/.test(mail.text));
  assert.ok(!/[—–]/.test(mail.html));
});

test('digest skips gracefully when leaderboard fails or returns empty, and SES errors do not mark sent', async t => {
  const now = new Date('2026-12-16T12:00:00.000Z');
  const db = dripDb([
    subscriber('1', { confirmed_at: '2026-12-10T12:00:00.000Z' }),
    subscriber('2', { confirmed_at: '2026-12-01T12:00:00.000Z', welcome_sent_at: '2026-12-03T12:00:00.000Z' }),
  ]);

  t.mock.method(globalThis, 'fetch', async () => new Response('fail', { status: 502 }));
  const env = makeEnv({
    ANALYTICS_DB: db,
    LEADERBOARD: { fetch: async () => new Response('err', { status: 503 }) },
  });

  const res = await runNewsletterDrip(env, { now });
  assert.equal(res.ran, true);
  assert.equal(res.welcomeSent, 0);
  assert.equal(res.digestSent, 0);
  assert.equal(res.errors, 1);
  assert.equal(res.digestSkippedReason, 'leaderboard_unavailable');
  assert.equal(db.rows.get('1'.repeat(64)).welcome_sent_at, null);
  assert.equal(db.rows.get('2'.repeat(64)).last_digest_at, null);
});

test('worker 0 12 * * * cron triggers analytics purge and newsletter drip', async t => {
  const db = dripDb([subscriber('9', { confirmed_at: '2026-12-01T12:00:00.000Z' })]);
  let sentCount = 0;
  t.mock.method(globalThis, 'fetch', async () => {
    sentCount++;
    return new Response('{}', { status: 200 });
  });
  const env = makeEnv({ ANALYTICS_DB: db });
  await worker.scheduled({ cron: '0 12 * * *' }, env);
  assert.equal(sentCount, 1);
  assert.ok(db.rows.get('9'.repeat(64)).welcome_sent_at);
});

test('SQLite migration 0005 + 0006 executes welcome_sent_at and last_digest_at queries cleanly', () => {
  const m5 = new URL('../migrations/0005_newsletter.sql', import.meta.url).pathname;
  const m6 = new URL('../migrations/0006_newsletter_drip.sql', import.meta.url).pathname;
  const py = `import sqlite3, sys
c = sqlite3.connect(':memory:')
c.executescript(open(sys.argv[1]).read())
c.executescript(open(sys.argv[2]).read())
c.execute("""INSERT INTO newsletter_subscribers
  (email_hash, email, status, source, confirm_token, unsubscribe_token, created_at, confirmed_at, updated_at)
  VALUES ('h1', 'p@example.com', 'subscribed', 'website', 'c1', 'u1', '2026-12-01T12:00:00Z', '2026-12-01T12:00:00Z', '2026-12-01T12:00:00Z')""")
rows = c.execute("""SELECT email_hash FROM newsletter_subscribers
  WHERE status='subscribed' AND unsubscribed_at IS NULL AND confirmed_at IS NOT NULL
    AND confirmed_at <= '2026-12-14T12:00:00Z' AND welcome_sent_at IS NULL LIMIT 20""").fetchall()
assert rows == [('h1',)]
c.execute("UPDATE newsletter_subscribers SET welcome_sent_at='2026-12-03T12:00:00Z' WHERE email_hash='h1'")
drows = c.execute("""SELECT email_hash FROM newsletter_subscribers
  WHERE status='subscribed' AND unsubscribed_at IS NULL AND confirmed_at IS NOT NULL
    AND welcome_sent_at IS NOT NULL AND welcome_sent_at <= '2026-12-11T12:00:00Z'
    AND (last_digest_at IS NULL OR last_digest_at <= '2026-12-09T13:00:00Z') LIMIT 20""").fetchall()
assert drows == [('h1',)]
`;
  const result = spawnSync('python3', ['-c', py, m5, m6], { encoding: 'utf8' });
  assert.equal(result.status, 0, result.stderr);
});
