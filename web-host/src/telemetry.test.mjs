import test from 'node:test';
import assert from 'node:assert/strict';
import worker from './worker.js';

function fixture() {
  const points = [], legacyPoints = [], cohorts = [], surfaceCohorts = [];
  const env = {
    SITE: { head: async () => ({ size: 1 }) },
    GAME_EVENTS: { writeDataPoint: point => legacyPoints.push(point) },
    ANALYTICS_ENABLED: 'true',
    ANALYTICS_DB: {
      prepare: sql => ({bind: (...args) => ({run: async () => {
        if (sql.startsWith('INSERT INTO analytics_installations')) { cohorts.push({sql,args}); return; }
        if (sql.startsWith('INSERT INTO analytics_surface_installations')) { surfaceCohorts.push({sql,args}); return; }
        points.push(Object.fromEntries(sql.match(/\(([^)]+)\)/)[1].split(',').map((key,index)=>[key,args[index]])));
      }})}),
      batch: async statements => Promise.all(statements.map(statement => statement.run())),
    },
    ANALYTICS_LIMITER: { limit: async () => ({ success: true }) },
  };
  const send = (body, options = {}) => worker.fetch(new Request('https://waddlewars.io/api/telemetry', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', Origin: 'https://play.waddlewars.io', ...options.headers },
    body: typeof body === 'string' ? body : JSON.stringify(body),
  }), env);
  return { env, points, legacyPoints, cohorts, surfaceCohorts, send };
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

test('runtime diagnostic categories are stored only as fixed web game values', async () => {
  const f=fixture();
  const runtime={...valid(),event:'client_error',surface:'web_app',code:'runtime',reason:'runtime_exception_pre_menu_game'};
  assert.equal((await f.send(runtime)).status,204);
  assert.equal(f.points[0].code,'runtime');
  assert.equal(f.points[0].reason,'runtime_exception_pre_menu_game');
  // Existing published clients omit reason; keep their events ingestible.
  assert.equal((await f.send({...runtime,event_id:'2'.repeat(32),reason:undefined})).status,204);
  for (const bad of [
    {...runtime,event_id:'c'.repeat(32),reason:'private exception at https://example.com'},
    {...runtime,event_id:'d'.repeat(32),reason:'runtime_exception_pre_menu_private'},
    {...runtime,event_id:'e'.repeat(32),surface:'website'},
    {...runtime,event_id:'f'.repeat(32),platform:'ios',surface:'ios'},
    {...runtime,event_id:'1'.repeat(32),event:'app_open'},
  ]) assert.equal((await f.send(bad)).status,400);
  assert.equal(f.points.length,2);
});

for (const platform of ['ios', 'android']) {
  for (const consent of ['anonymous', 'retention', 'required']) {
    test(`native ${platform}/${consent} accepts no-Origin events, excludes QA, and stores bounded diagnostics`, async () => {
      const f = fixture();
      const native = {...valid(), event:'client_error', code:'scene_load', reason:'timeout', duration_ms:15000,
        platform, consent, build:`native-${platform}-51-production-fa31dd547710`,
        ...(consent !== 'anonymous' ? {install_id:'d'.repeat(32)} : {})};
      const send = body => worker.fetch(new Request('https://waddlewars.io/api/telemetry', {
        method:'POST', headers:{'Content-Type':'application/json'}, body:JSON.stringify(body),
      }), f.env);
      assert.equal((await send({...native, environment:'qa'})).status, 204);
      assert.deepEqual(f.points, []);
      assert.deepEqual(f.cohorts, []);
      assert.deepEqual(f.surfaceCohorts, []);
      assert.equal((await send(native)).status, 204);
      assert.equal(f.points.length, 1);
      const row = f.points[0];
      for (const field of ['platform','build','consent','code','reason','duration_ms']) assert.equal(row[field], native[field]);
      assert.equal(row.install_id, native.install_id ?? null);
      assert.equal(row.surface, platform, 'legacy native platform provides a known surface');
      if (consent !== 'anonymous') {
        assert.equal(f.cohorts.length, 1);
        assert.equal(f.surfaceCohorts.length, 1);
        for (const cohort of [...f.cohorts,...f.surfaceCohorts]) {
          assert.deepEqual(cohort.args, [native.event_id]);
          assert.match(cohort.sql, /FROM analytics_events/);
          assert.match(cohort.sql, /WHERE event_id = \? AND consent IN \('retention','required'\)/);
          assert.match(cohort.sql, /last_seen = MAX\(last_seen,excluded.last_seen\)/);
        }
        assert.match(f.cohorts[0].sql, /ON CONFLICT\(platform,install_id\)/);
        assert.match(f.surfaceCohorts[0].sql, /ON CONFLICT\(surface,install_id\)/);
        assert.match(f.surfaceCohorts[0].sql, /surface IS NOT NULL/);
      } else {
        assert.deepEqual(f.cohorts, []);
        assert.deepEqual(f.surfaceCohorts, []);
      }
      assert.equal((await send({...native, reason:'private exception'})).status, 400);
      assert.equal((await send({...native, duration_ms:86400001})).status, 400);
      f.env.ANALYTICS_LIMITER.limit = async () => ({success:false});
      assert.equal((await send(native)).status, 429);
      delete f.env.ANALYTICS_DB;
      assert.equal((await send(native)).status, 503);
      assert.equal(f.points.length, 1);
    });
  }
}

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

test('loader diagnostic categories are bounded to web_app loader failures and legacy reason-less loader stays valid', async () => {
  const f = fixture();
  const baseLoader = { ...valid(), event: 'client_error', surface: 'web_app', code: 'loader' };
  const reasons = [
    'loader_missing_webgl2',
    'loader_missing_feature',
    'loader_download',
    'loader_wasm',
    'loader_fs',
    'loader_start',
    'loader_unknown',
  ];
  for (const [i, reason] of reasons.entries()) {
    const res = await f.send({ ...baseLoader, event_id: String(i + 1).repeat(32), reason, duration_ms: 9218 });
    assert.equal(res.status, 204, reason);
  }
  assert.equal((await f.send({ ...baseLoader, event_id: '8'.repeat(32) })).status, 204);
  for (const bad of [
    { ...baseLoader, event_id: '9'.repeat(32), reason: 'arbitrary loader detail' },
    { ...baseLoader, event_id: 'a'.repeat(31) + '1', code: 'runtime', reason: 'loader_wasm' },
    { ...baseLoader, event_id: 'a'.repeat(31) + '2', surface: 'website', reason: 'loader_wasm' },
    { ...baseLoader, event_id: 'a'.repeat(31) + '3', platform: 'ios', surface: 'ios', reason: 'loader_wasm' },
  ]) {
    assert.equal((await f.send(bad)).status, 400, JSON.stringify(bad));
  }
  assert.equal(f.points.length, reasons.length + 1);
});

test('loader_stage milestones are strictly bounded to web_app and rejected on other events or surfaces', async () => {
  const f = fixture();
  const baseStage = { ...valid(), event: 'loader_stage', surface: 'web_app', consent: 'required', install_id: 'e'.repeat(32) };
  const stages = [
    'loader_p25',
    'loader_p50',
    'loader_p75',
    'loader_download_done',
    'loader_engine_start',
    'loader_stall',
    'loader_download_stall',
    'loader_engine_stall',
  ];
  for (const [i, reason] of stages.entries()) {
    const res = await f.send({ ...baseStage, event_id: String(i + 1).repeat(32), reason, duration_ms: 1000 * (i + 1) });
    assert.equal(res.status, 204, reason);
  }
  assert.equal((await f.send({ ...valid(), event_id: 'f'.repeat(32), surface: 'web_app', source: 'share', medium: 'other' })).status, 204);
  for (const bad of [
    { ...baseStage, event_id: '9'.repeat(32), reason: undefined },
    { ...baseStage, event_id: 'a'.repeat(31) + '1', reason: 'loader_wasm' },
    { ...baseStage, event_id: 'a'.repeat(31) + '2', reason: 'arbitrary_stage' },
    { ...baseStage, event_id: 'a'.repeat(31) + '3', surface: 'website', reason: 'loader_p25' },
    { ...baseStage, event_id: 'a'.repeat(31) + '4', platform: 'ios', surface: 'ios', reason: 'loader_p25' },
    { ...baseStage, event_id: 'a'.repeat(31) + '5', event: 'app_open', reason: 'loader_p25' },
  ]) {
    assert.equal((await f.send(bad)).status, 400, JSON.stringify(bad));
  }
  assert.equal(f.points.length, stages.length + 1);
});

test('known crawlers are silently excluded without storing D1 rows, and CORS preflight is cached 24h', async () => {
  const f = fixture();
  const preflight = await worker.fetch(new Request('https://waddlewars.io/api/telemetry', {
    method: 'OPTIONS',
    headers: { Origin: 'https://play.waddlewars.io' },
  }), f.env);
  assert.equal(preflight.status, 204);
  assert.equal(preflight.headers.get('Access-Control-Max-Age'), '86400');

  for (const [i, ua] of [
    'Mozilla/5.0 (compatible; Googlebot/2.1; +http://www.google.com/bot.html)',
    'Mozilla/5.0 (compatible; bingbot/2.0; +http://www.bing.com/bingbot.htm)',
  ].entries()) {
    const res = await f.send(
      { ...valid(), event_id: String(i + 1).repeat(32), surface: 'web_app', consent: 'required', install_id: 'e'.repeat(32) },
      { headers: { 'User-Agent': ua } },
    );
    assert.equal(res.status, 204);
    assert.equal(res.headers.get('Access-Control-Max-Age'), '86400');
  }
  assert.equal(f.points.length, 0);
  assert.equal(f.cohorts.length, 0);
  assert.equal(f.surfaceCohorts.length, 0);

  const human = await f.send(
    { ...valid(), event_id: '9'.repeat(32), surface: 'web_app', consent: 'required', install_id: 'e'.repeat(32) },
    { headers: { 'User-Agent': 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)' } },
  );
  assert.equal(human.status, 204);
  assert.equal(f.points.length, 1);
  assert.equal(f.cohorts.length, 1);
  assert.equal(f.surfaceCohorts.length, 1);
});
