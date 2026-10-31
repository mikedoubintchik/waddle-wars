import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import { mkdtempSync, readFileSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { spawnSync } from 'node:child_process';
import { createRequire } from 'node:module';
import { createStagingWorker, verifyStagingAccess } from '../leaderboard/src/staging_access.mjs';

const secret = '31'.repeat(32); // Test fixture only; never deployed.
const now = 1_800_000_000;
const b64 = (bytes) => Buffer.from(bytes).toString('base64url');
const token = (payload, key = secret) => {
  const unsigned = `wwt1.${b64(JSON.stringify(payload))}`;
  return `${unsigned}.${b64(createHmac('sha256', Buffer.from(key, 'hex')).update(unsigned).digest())}`;
};
const payload = (changes = {}) => ({ aud: 'waddle-wars-staging-v2', exp: now + 14 * 86400,
  iat: now, nonce: 'a1'.repeat(16), ...changes });

test('signed short-lived access verifies exact audience, expiry and canonical token', async () => {
  const good = token(payload());
  assert.deepEqual(await verifyStagingAccess(good, secret, now),
    { ok: true, expires_at: now + 14 * 86400 });
  for (const bad of [good.replace(/.$/, 'x'), token(payload({ aud: 'production' })),
    token(payload({ exp: now })), token(payload({ iat: now + 61 })),
    token(payload({ exp: now + 31 * 86400 })), token(payload({ nonce: 'not-random' })),
    `${good}.extra`, 'wwt1.invalid', null]) {
    assert.equal((await verifyStagingAccess(bad, secret, now)).ok, false);
  }
  assert.deepEqual(await verifyStagingAccess(good, '', now), { ok: false, unavailable: true });
});

test('staging wrapper blocks every board mutation/read before base Worker, preserves health/CORS', async () => {
  const realNow = Math.floor(Date.now() / 1000);
  const current = token(payload({ iat: realNow, exp: realNow + 86400 }));
  const calls = [];
  const worker = createStagingWorker({ fetch: async (request) => {
    calls.push([request.method, new URL(request.url).pathname]);
    return new Response('{"ok":true}', { headers: { 'Content-Type': 'application/json' } });
  } });
  const env = { STAGING_TEST_ACCESS_SECRET: secret };
  const request = (path, method = 'GET', code = null) => new Request(`https://stage.example${path}`,
    { method, headers: code ? { 'X-WW-Test-Access': code } : undefined });
  const boardPaths = [['/api/leaderboard?mode=runner&course=runner', 'GET'],
    ['/api/scores', 'POST'], ['/api/guests', 'POST'], ['/api/guests/me', 'DELETE']];
  for (const [path, method] of boardPaths) {
    const missing = await worker.fetch(request(path, method), env);
    assert.equal(missing.status, 401);
    assert.deepEqual(await missing.json(), { error: 'test_access_invalid' });
    const valid = await worker.fetch(request(path, method, current), env);
    assert.equal(valid.status, 200);
    assert.match(valid.headers.get('Access-Control-Allow-Headers'), /X-WW-Test-Access/);
  }
  assert.deepEqual(calls, boardPaths.map(([path, method]) => [method, path.split('?')[0]]));
  const validation = await worker.fetch(request('/api/test-access', 'GET', current), env);
  assert.deepEqual(await validation.json(), { ok: true, expires_at: realNow + 86400 });
  assert.equal((await worker.fetch(request('/api/test-access'), env)).status, 401);
  assert.equal((await worker.fetch(request('/api/health'), env)).status, 200);
  assert.equal((await worker.fetch(request('/api/profile', 'POST', current), env)).status, 404);
  assert.equal((await worker.fetch(request('/api/save', 'GET', current), env)).status, 404);
  assert.equal((await worker.fetch(request('/api/scores', 'OPTIONS'), env)).status, 204);
  assert.deepEqual(calls, boardPaths.map(([path, method]) => [method, path.split('?')[0]]));
  const unavailable = await worker.fetch(request('/api/scores', 'POST', current), {});
  assert.equal(unavailable.status, 503);
  assert.deepEqual(await unavailable.json(), { error: 'test_access_unavailable' });
});

test('Python mint CLI and Worker verification share protocol; secret/code never printed', async () => {
  const directory = mkdtempSync(join(tmpdir(), 'ww-staging-access-'));
  try {
  const secretPath = join(directory, 'secret.hex');
  const output = join(directory, 'test-code.txt');
  writeFileSync(secretPath, `${secret}\n`, { mode: 0o600 });
  const command = spawnSync('python3', ['tools/release/mint_staging_access.py',
    '--secret-file', secretPath, '--output', output, '--days', '14'],
  { cwd: new URL('..', import.meta.url), encoding: 'utf8' });
  assert.equal(command.status, 0, command.stderr);
  const minted = readFileSync(output, 'utf8').trim();
  assert.match(minted, /^wwt1\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/);
  assert.equal(command.stdout.includes(minted), false);
  assert.equal(statSync(output).mode & 0o777, 0o600);
  const response = await verifyStagingAccess(minted, secret);
  assert.equal(response.ok, true);
  assert.equal(response.expires_at, JSON.parse(command.stdout).expires_at);
  const repeat = spawnSync('python3', ['tools/release/mint_staging_access.py',
    '--secret-file', secretPath, '--output', output],
  { cwd: new URL('..', import.meta.url), encoding: 'utf8' });
  assert.notEqual(repeat.status, 0, 'Existing code file must never be overwritten');
  } finally { rmSync(directory, { recursive: true, force: true }); }
});

if (process.env.WW_STAGING_V2_BUNDLE) {
  test('exact prepared bundle guards real workerd + D1 guest lifecycle', async () => {
    const require = createRequire(import.meta.url);
    const { Miniflare, convertV4MiniflareOptions } = require(process.env.WW_MINIFLARE_MODULE);
    const script = readFileSync(process.env.WW_STAGING_V2_BUNDLE, 'utf8');
    const realNow = Math.floor(Date.now() / 1000);
    const current = token(payload({ iat: realNow, exp: realNow + 86400 }));
    const options = convertV4MiniflareOptions({ modules: true, script,
      compatibilityDate: '2026-08-01', cf: false,
      d1Databases: { DB: 'staging-v2-test' }, d1Persist: false,
      bindings: { STAGING_TEST_ACCESS_SECRET: secret },
      ratelimits: { GUEST_RATE_LIMITER: { namespace_id: '11990003',
        simple: { limit: 60, period: 60 } } },
      outboundService: async () => { throw new Error('External request forbidden'); },
    });
    options.telemetry = { enabled: false };
    const mf = new Miniflare(options);
    try {
      const DB = await mf.getD1Database('DB');
      const sql = (path) => readFileSync(new URL(path, import.meta.url), 'utf8')
        .replace(/--[^\n]*/g, '').replace(/\s+/g, ' ');
      await DB.exec(sql('../leaderboard/schema.sql'));
      await DB.exec(sql('../leaderboard/migrations/0010_guest_leaderboard.sql'));
      const call = (path, { method = 'GET', testCode = current, guest = '', body } = {}) =>
        mf.dispatchFetch(`https://stage-v2.example.invalid${path}`, { method,
          headers: { 'CF-Connecting-IP': '203.0.113.91', 'Content-Type': 'application/json',
            ...(testCode ? { 'X-WW-Test-Access': testCode } : {}),
            ...(guest ? { Authorization: `Bearer ${guest}` } : {}) },
          ...(body ? { body: JSON.stringify(body) } : {}) });
      assert.equal((await call('/api/leaderboard?mode=runner&course=runner', { testCode: '' })).status, 401);
      const validation = await call('/api/test-access');
      assert.equal(validation.status, 200);
      assert.equal((await validation.json()).expires_at, realNow + 86400);
      const register = await call('/api/guests', { method: 'POST', body: {} });
      assert.equal(register.status, 201);
      const guest = await register.json();
      const score = await call('/api/scores', { method: 'POST', guest: guest.token,
        body: { mode: 'runner', course: 'runner', value: 921 } });
      assert.equal(score.status, 200);
      const board = await call('/api/leaderboard?mode=runner&course=runner', { guest: guest.token });
      assert.equal(board.status, 200);
      assert.equal((await board.json()).entries[0].value, 921);
      assert.equal((await call('/api/profile', { guest: guest.token })).status, 404);
      assert.equal((await call('/api/guests/me', { method: 'DELETE', guest: guest.token })).status, 200);
      const empty = await call('/api/leaderboard?mode=runner&course=runner');
      assert.equal((await empty.json()).entries.length, 0);
    } finally { await mf.dispose(); }
  });
}
