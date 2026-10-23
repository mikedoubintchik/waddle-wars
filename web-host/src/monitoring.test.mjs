import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import worker from './worker.js';

function probe(t, fetchResponse, site = { head: async () => ({ size: 1 }) }) {
  const errors = [];
  const requests = [];
  t.mock.method(console, 'error', (...args) => errors.push(args));
  t.mock.method(globalThis, 'fetch', () => { assert.fail('probe must use its service binding, not global fetch'); });
  const leaderboard = { fetch: async (...args) => {
    requests.push(args);
    if (fetchResponse instanceof Error) throw fetchResponse;
    return fetchResponse;
  } };
  return { errors, requests, run: () => worker.scheduled({}, { SITE: site, LEADERBOARD: leaderboard }) };
}

test('deployed configuration binds the production leaderboard service', () => {
  const config = readFileSync(new URL('../wrangler.toml', import.meta.url), 'utf8');
  assert.match(config, /\[\[services\]\]\s+binding = "LEADERBOARD"\s+service = "waddle-wars-leaderboard"/,
    'The cron needs an explicit binding; global fetch reproduces HTTP 404 / error 1042');
});

test('scheduled probe checks both entry documents and the D1-backed leaderboard through its binding', async t => {
  const keys = [];
  const p = probe(t, Response.json({ entries: [] }), {
    head: async key => { keys.push(key); return { size: 1 }; },
  });
  await p.run();
  assert.deepEqual(keys, ['oauth-home.html', 'index.html']);
  assert.deepEqual(p.errors, []);
  assert.equal(p.requests.length, 1);
  const [url, options] = p.requests[0];
  assert.equal(url, 'https://waddle-wars-leaderboard.ninjaconsultingllc.workers.dev/api/leaderboard?mode=runner&course=runner&limit=1');
  assert.equal(options.headers['User-Agent'], 'WaddleWarsHealth/1');
  assert.ok(options.signal instanceof AbortSignal);
  assert.equal(options.signal.aborted, false);
});

test('missing service binding alerts instead of silently skipping the database check', async t => {
  const p = probe(t, Response.json({ entries: [] }));
  await worker.scheduled({}, { SITE: { head: async () => ({ size: 1 }) } });
  assert.deepEqual(p.errors, [['monitor: leaderboard_unavailable', { reason: 'binding_missing' }]]);
  assert.equal(p.requests.length, 0);
});

test('edge errors retain the alert code and HTTP status without logging response contents', async t => {
  const p = probe(t, new Response('error code: 1042\nprivate upstream response', { status: 404 }));
  await p.run();
  assert.deepEqual(p.errors, [['monitor: leaderboard_unavailable', { reason: 'http_status', status: 404 }]]);
});

test('invalid JSON remains an alert with a distinct safe reason', async t => {
  const p = probe(t, new Response('private non-JSON response'));
  await p.run();
  assert.deepEqual(p.errors, [['monitor: leaderboard_unavailable', { reason: 'invalid_json' }]]);
});

test('HTTP success without leaderboard entries remains an alert', async t => {
  for (const body of [null, {}, { entries: {} }]) {
    const p = probe(t, Response.json(body));
    await p.run();
    assert.deepEqual(p.errors, [['monitor: leaderboard_unavailable', { reason: 'invalid_entries' }]]);
    t.mock.restoreAll();
  }
});

test('network exceptions and timeouts do not leak error details into logs', async t => {
  for (const failure of [new Error('private connection details'), new DOMException('private timeout details', 'TimeoutError')]) {
    const p = probe(t, failure);
    await p.run();
    assert.deepEqual(p.errors, [['monitor: leaderboard_unavailable', { reason: 'fetch_failed' }]]);
    t.mock.restoreAll();
  }
});

test('missing R2 entries still alert and do not skip the leaderboard check', async t => {
  const p = probe(t, Response.json({ entries: [] }), { head: async () => null });
  await p.run();
  assert.deepEqual(p.errors, [['monitor: web_entries_unavailable']]);
  assert.equal(p.requests.length, 1);
});

test('R2 exceptions and leaderboard failures produce independent alerts', async t => {
  const p = probe(t, new Response('unavailable', { status: 503 }), {
    head: async () => { throw new Error('private R2 details'); },
  });
  await p.run();
  assert.deepEqual(p.errors, [
    ['monitor: web_r2_unavailable'],
    ['monitor: leaderboard_unavailable', { reason: 'http_status', status: 503 }],
  ]);
});
