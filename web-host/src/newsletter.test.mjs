import test from 'node:test';
import assert from 'node:assert/strict';
import { webcrypto } from 'node:crypto';
import { handleNewsletter } from './newsletter.js';

globalThis.crypto ??= webcrypto;

function memoryDb() {
  const rows = new Map();
  return {
    rows,
    prepare(sql) {
      return {
        bind(...args) {
          return {
            async first() {
              if (sql.includes('WHERE email_hash = ?')) return rows.get(args[0]) ?? null;
              if (sql.includes('WHERE confirm_token = ?')) {
                return [...rows.values()].find(r => r.confirm_token === args[0]) ?? null;
              }
              if (sql.includes('WHERE unsubscribe_token = ?')) {
                return [...rows.values()].find(r => r.unsubscribe_token === args[0]) ?? null;
              }
              throw new Error('Unexpected SQL first(): ' + sql);
            },
            async run() {
              if (sql.includes('INSERT INTO newsletter_subscribers')) {
                const [email_hash, email, source, confirm_token, unsubscribe_token, created_at, updated_at] = args;
                const existing = rows.get(email_hash);
                rows.set(email_hash, {
                  email_hash,
                  email,
                  status: 'pending',
                  source,
                  confirm_token,
                  unsubscribe_token: existing?.unsubscribe_token ?? unsubscribe_token,
                  created_at: existing?.created_at ?? created_at,
                  confirmed_at: null,
                  unsubscribed_at: null,
                  updated_at,
                });
                return { success: true };
              }
              if (sql.includes("status = 'subscribed'")) {
                const [confirmed_at, updated_at, email_hash] = args;
                const row = rows.get(email_hash);
                if (row) Object.assign(row, { status: 'subscribed', confirmed_at, unsubscribed_at: null, updated_at });
                return { success: true };
              }
              if (sql.includes("status = 'unsubscribed'")) {
                const [unsubscribed_at, updated_at, email_hash] = args;
                const row = rows.get(email_hash);
                if (row) Object.assign(row, { status: 'unsubscribed', unsubscribed_at, updated_at });
                return { success: true };
              }
              throw new Error('Unexpected SQL run(): ' + sql);
            },
          };
        },
      };
    },
  };
}

function makeEnv(overrides = {}) {
  return {
    ANALYTICS_DB: memoryDb(),
    FEEDBACK_LIMITER: { limit: async () => ({ success: true }) },
    AWS_ACCESS_KEY_ID: 'test-key',
    AWS_SECRET_ACCESS_KEY: 'test-secret',
    AWS_REGION: 'us-east-1',
    SES_FROM_EMAIL: 'support@waddlewars.io',
    FEEDBACK_TO_EMAIL: 'support@waddlewars.io',
    ...overrides,
  };
}

function subscribeReq(body, origin = 'https://waddlewars.io', method = 'POST') {
  return new Request('https://waddlewars.io/api/newsletter/subscribe', {
    method,
    headers: {
      ...(origin ? { Origin: origin } : {}),
      ...(method === 'POST' ? { 'Content-Type': 'application/json' } : {}),
    },
    ...(method === 'POST' ? { body: JSON.stringify(body) } : {}),
  });
}

test('CORS preflight allows production origins and rejects others', async () => {
  const ok = await handleNewsletter(subscribeReq(null, 'https://play.waddlewars.io', 'OPTIONS'), makeEnv());
  assert.equal(ok.status, 204);
  assert.equal(ok.headers.get('Access-Control-Allow-Origin'), 'https://play.waddlewars.io');

  const bad = await handleNewsletter(subscribeReq(null, 'https://evil.example', 'OPTIONS'), makeEnv());
  assert.equal(bad.status, 403);
});

test('subscribe rejects missing or false explicit opt-in consent and invalid emails', async () => {
  const env = makeEnv();
  for (const body of [
    { email: 'player@example.com' },
    { email: 'player@example.com', consent: false },
    { email: 'player@example.com', consent: 'true' },
    { email: 'not-an-email', consent: true },
  ]) {
    const res = await handleNewsletter(subscribeReq(body), env);
    assert.equal(res.status, 400);
    assert.equal(env.ANALYTICS_DB.rows.size, 0);
  }
});

test('honeypot returns silent success without writing D1 or sending mail', async () => {
  const env = makeEnv();
  let fetchCalled = false;
  const originalFetch = globalThis.fetch;
  globalThis.fetch = async () => { fetchCalled = true; return new Response('{}', { status: 200 }); };
  try {
    const res = await handleNewsletter(subscribeReq({
      email: 'bot@example.com', consent: true, website: 'https://spam.example',
    }), env);
    assert.equal(res.status, 200);
    assert.equal(env.ANALYTICS_DB.rows.size, 0);
    assert.equal(fetchCalled, false);
  } finally {
    globalThis.fetch = originalFetch;
  }
});

test('subscribe -> confirm -> unsubscribe -> resubscribe lifecycle works end-to-end with SES', async () => {
  const env = makeEnv();
  const sentEmails = [];
  const originalFetch = globalThis.fetch;
  globalThis.fetch = async (url, opts) => {
    sentEmails.push({ url, body: JSON.parse(opts.body) });
    return new Response('{}', { status: 200 });
  };
  try {
    // 1. Initial subscribe creates pending row + sends double opt-in SES email
    const subRes = await handleNewsletter(subscribeReq({
      email: '  Player@Example.COM ', consent: true, source: 'website',
    }), env);
    assert.equal(subRes.status, 200);
    assert.equal(sentEmails.length, 1);
    assert.equal(sentEmails[0].body.FromEmailAddress, 'Mike from Waddle Wars <support@waddlewars.io>');
    assert.equal(sentEmails[0].body.Content.Simple.Subject.Data, 'Confirm your Penguin Club signup');
    assert.deepEqual(sentEmails[0].body.Destination.ToAddresses, ['player@example.com']);
    const [row] = [...env.ANALYTICS_DB.rows.values()];
    assert.equal(row.status, 'pending');
    assert.equal(row.email, 'player@example.com');
    const emailText = sentEmails[0].body.Content.Simple.Body.Text.Data;
    assert.ok(emailText.includes(row.confirm_token));
    assert.equal(emailText.includes(row.unsubscribe_token), false);
    assert.ok(emailText.includes('See you on the ice,\nMike\nWaddle Wars'));

    // 2. Confirm token transitions subscriber to subscribed
    const confRes = await handleNewsletter(
      new Request(`https://waddlewars.io/api/newsletter/confirm?token=${row.confirm_token}`), env);
    assert.equal(confRes.status, 200);
    const confHtml = await confRes.text();
    assert.match(confHtml, /You are in the Penguin Club!/);
    assert.match(confHtml, /weekly Daily Trail and leaderboard check-ins/);
    assert.equal(row.status, 'subscribed');

    // 3. Re-subscribing an active subscriber returns generic 200 without sending duplicate mail
    const dupRes = await handleNewsletter(subscribeReq({
      email: 'player@example.com', consent: true,
    }), env);
    assert.equal(dupRes.status, 200);
    assert.equal(sentEmails.length, 1);

    // 4. Unsubscribe works via POST (one-click) and GET
    const postUnsub = await handleNewsletter(
      new Request(`https://waddlewars.io/api/newsletter/unsubscribe?token=${row.unsubscribe_token}`, { method: 'POST' }), env);
    assert.equal(postUnsub.status, 200);
    assert.equal(row.status, 'unsubscribed');

    const getUnsub = await handleNewsletter(
      new Request(`https://waddlewars.io/api/newsletter/unsubscribe?token=${row.unsubscribe_token}`), env);
    assert.equal(getUnsub.status, 200);
    assert.match(await getUnsub.text(), /You have been unsubscribed/);

    // 5. Re-subscribing after unsubscribe rotates confirm_token and sends a new confirmation email
    const prevToken = row.confirm_token;
    const resubRes = await handleNewsletter(subscribeReq({
      email: 'player@example.com', consent: true, source: 'ios',
    }), env);
    assert.equal(resubRes.status, 200);
    assert.equal(sentEmails.length, 2);
    const updatedRow = [...env.ANALYTICS_DB.rows.values()][0];
    assert.equal(updatedRow.status, 'pending');
    assert.equal(updatedRow.source, 'ios');
    assert.notEqual(updatedRow.confirm_token, prevToken);
  } finally {
    globalThis.fetch = originalFetch;
  }
});

test('rate limit returns 429 and bad tokens return 404', async () => {
  const limitedEnv = makeEnv({ FEEDBACK_LIMITER: { limit: async () => ({ success: false }) } });
  const limited = await handleNewsletter(subscribeReq({ email: 'a@example.com', consent: true }), limitedEnv);
  assert.equal(limited.status, 429);

  const env = makeEnv();
  assert.equal((await handleNewsletter(new Request('https://waddlewars.io/api/newsletter/confirm?token=bad'), env)).status, 404);
  assert.equal((await handleNewsletter(new Request(`https://waddlewars.io/api/newsletter/confirm?token=${'f'.repeat(64)}`), env)).status, 404);
  assert.equal((await handleNewsletter(new Request(`https://waddlewars.io/api/newsletter/unsubscribe?token=${'e'.repeat(64)}`), env)).status, 404);
});

test('outbound confirmation email includes trimmed NEWSLETTER_MAILING_ADDRESS when set and omits it otherwise', async () => {
  const sentBodies = [];
  const originalFetch = globalThis.fetch;
  globalThis.fetch = async (_url, opts) => {
    sentBodies.push(JSON.parse(opts.body).Content.Simple.Body.Text.Data);
    return new Response('{}', { status: 200 });
  };
  try {
    const withAddress = makeEnv({ NEWSLETTER_MAILING_ADDRESS: '  123 Iceberg Way, Testville, FL 33000  ' });
    const res1 = await handleNewsletter(subscribeReq({ email: 'addr@example.com', consent: true }), withAddress);
    assert.equal(res1.status, 200);

    const withoutAddress = makeEnv();
    const res2 = await handleNewsletter(subscribeReq({ email: 'noaddr@example.com', consent: true }), withoutAddress);
    assert.equal(res2.status, 200);

    assert.equal(sentBodies.length, 2);
    assert.ok(sentBodies[0].endsWith('---\nNinja Consulting LLC (Waddle Wars)\n123 Iceberg Way, Testville, FL 33000'));
    assert.ok(sentBodies[1].endsWith('---\nNinja Consulting LLC (Waddle Wars)'));
  } finally {
    globalThis.fetch = originalFetch;
  }
});

test('in-game ios, android, and web_app sources work with play.waddlewars.io origin', async () => {
  const originalFetch = globalThis.fetch;
  const sent = [];
  globalThis.fetch = async (_url, opts) => {
    sent.push(JSON.parse(opts.body));
    return new Response('{}', { status: 200 });
  };
  try {
    for (const source of ['ios', 'android', 'web_app']) {
      const env = makeEnv();
      const res = await handleNewsletter(
        subscribeReq({ email: `${source}@example.com`, consent: true, source }, 'https://play.waddlewars.io'),
        env,
      );
      assert.equal(res.status, 200);
      assert.equal(res.headers.get('Access-Control-Allow-Origin'), 'https://play.waddlewars.io');
      const [row] = [...env.ANALYTICS_DB.rows.values()];
      assert.equal(row.source, source);
      assert.equal(row.status, 'pending');
    }
    assert.equal(sent.length, 3);
  } finally {
    globalThis.fetch = originalFetch;
  }
});
