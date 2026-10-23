import test from 'node:test';
import assert from 'node:assert/strict';
import worker from './worker.js';

function fixture() {
  const points = [], legacyPoints = [];
  const env = {
    SITE: { head: async () => ({ size: 1 }) },
    GAME_EVENTS: { writeDataPoint: point => legacyPoints.push(point) },
    ANALYTICS_ENABLED: 'true',
    ANALYTICS_DB: { prepare: sql => ({bind: (...args) => ({run: async () => points.push(Object.fromEntries(sql.match(/\(([^)]+)\)/)[1].split(',').map((key,index)=>[key,args[index]])))})}) },
    ANALYTICS_LIMITER: { limit: async () => ({ success: true }) },
  };
  const send = (body, options = {}) => worker.fetch(new Request('https://waddlewars.io/api/telemetry', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', Origin: 'https://play.waddlewars.io', ...options.headers },
    body: typeof body === 'string' ? body : JSON.stringify(body),
  }), env);
  return { env, points, legacyPoints, send };
}

const valid = () => ({v:1,event:'app_open',event_id:'a'.repeat(32),session_id:'b'.repeat(32),consent:'anonymous',platform:'web',build:'release-1',environment:'production'});

test('consented gameplay events write bounded v1 fields without populating legacy counters', async () => {
  const f = fixture();
  const response = await f.send({ ...valid(),event: 'run_end',run_id:'c'.repeat(32),duration_ms:5000,reason:'death',
    distance: 245, score: 1460, fish: 32 });
  assert.equal(response.status, 204);
  assert.equal(response.headers.get('Access-Control-Allow-Origin'), 'https://play.waddlewars.io');
  assert.equal(f.points.length,1); assert.equal(f.points[0].event,'run_end');
  assert.equal(f.points[0].distance,245); assert.equal(f.points[0].install_id,null);
  assert.deepEqual(f.legacyPoints,[]);
  assert.equal((await f.send({event:'app_open',platform:'web',build:'old'})).status,400);
});

test('event endpoint rejects identity, free text, invalid totals, and foreign browser origins', async () => {
  const f = fixture();
  const base = valid();
  for (const payload of [
    { ...base, user_id: '123' }, { ...base, score: -1 },
    { ...base, code: 'arbitrary' }, { ...base, build: 'x'.repeat(65) },
    { ...base, event: 'made_up' }, { ...base, distance: 5 },
    { ...base, event: 'client_error', code: 'private stack trace' },
  ]) assert.equal((await f.send(payload)).status, 400);
  assert.equal((await f.send(base, { headers: { Origin: 'https://evil.example' } })).status, 403);
  assert.equal((await f.send('x'.repeat(2049))).status, 413);
  assert.deepEqual(f.points, []);
});

test('endpoint accepts native requests without Origin, honors rate limit, and checks bindings', async () => {
  const f = fixture();
  const native = {...valid(),event:'run_start',run_id:'c'.repeat(32),platform:'ios'};
  assert.equal((await worker.fetch(new Request('https://waddlewars.io/api/telemetry', {
    method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(native),
  }), f.env)).status, 204);
  f.env.ANALYTICS_LIMITER.limit = async () => ({ success: false });
  assert.equal((await f.send(native)).status, 429);
  delete f.env.ANALYTICS_DB;
  assert.equal((await f.send(native)).status, 503);
  assert.equal(f.points.length, 1);
});

test('health requires both public entry documents in R2', async () => {
  const f = fixture();
  const request = new Request('https://play.waddlewars.io/api/health');
  assert.deepEqual(await (await worker.fetch(request, f.env)).json(), { ok: true });
  f.env.SITE.head = async key => key === 'index.html' ? null : { size: 1 };
  const old = console.error;
  console.error = () => {};
  try { assert.equal((await worker.fetch(request, f.env)).status, 503); }
  finally { console.error = old; }
});

test('scheduled monitor checks web entries and bound leaderboard query', async () => {
  const f = fixture();
  const originalError = console.error;
  const calls = [], errors = [];
  f.env.LEADERBOARD = { fetch: async url => {
    calls.push(url);
    return new Response(JSON.stringify({ entries: [] }), { status: 200 });
  } };
  console.error = message => errors.push(message);
  try {
    await worker.scheduled({}, f.env);
    assert.equal(calls.length, 1);
    assert.match(calls[0], /\/api\/leaderboard\?mode=runner/);
    assert.deepEqual(errors, []);
    f.env.SITE.head = async () => null;
    f.env.LEADERBOARD.fetch = async () => new Response('{}', { status: 503 });
    await worker.scheduled({}, f.env);
    assert.deepEqual(errors, ['monitor: web_entries_unavailable', 'monitor: leaderboard_unavailable']);
  } finally { console.error = originalError; }
});
