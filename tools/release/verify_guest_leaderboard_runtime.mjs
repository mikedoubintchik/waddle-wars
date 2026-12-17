// Real workerd + two isolated local D1 databases. No installation or network.
// node tools/release/verify_guest_leaderboard_runtime.mjs [RECEIPT] [CACHED_NODE_MODULES] [PREBUNDLED_WORKER]
import assert from 'node:assert/strict';
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { createRequire } from 'node:module';
import { resolve, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '../..');
const receiptPath = resolve(process.argv[2] || `${root}/docs/review/guest-leaderboard-20261024/backend-runtime.json`);
const modules = process.argv[3] || '/Users/ninja/.npm/_npx/32026684e21afda6/node_modules';
const preparedWorker = process.argv[4] ? resolve(process.argv[4]) : null;
const require = createRequire(import.meta.url);
const { Miniflare, convertV4MiniflareOptions } = require(resolve(modules, 'miniflare'));
const { build } = require(resolve(modules, 'esbuild'));
const sha = (bytes) => createHash('sha256').update(bytes).digest('hex');
const inputs = ['leaderboard/src/worker.js', 'leaderboard/src/guest_leaderboard.mjs',
  'leaderboard/schema.sql', 'leaderboard/migrations/0010_guest_leaderboard.sql'];
if (preparedWorker) inputs.push(preparedWorker);
const sourceHashes = () => Object.fromEntries(inputs.map((path) => [path, sha(readFileSync(resolve(root, path)))]));
const before = sourceHashes();
const started = Date.now();
const checks = [];
const instances = [];
let outboundAttempts = 0;
let bundleHash;
let failure;
let timer;

const schema = readFileSync(resolve(root, 'leaderboard/schema.sql'), 'utf8');
const migration = readFileSync(resolve(root, 'leaderboard/migrations/0010_guest_leaderboard.sql'), 'utf8');
const executableSql = (source) => source.replace(/--[^\n]*/g, '').replace(/\s+/g, ' ');

async function run() {
  const bundle = preparedWorker ? null : await build({ absWorkingDir: root, entryPoints: ['leaderboard/src/worker.js'],
    bundle: true, write: false, format: 'esm', platform: 'neutral', target: 'es2022', logLevel: 'silent' });
  const script = preparedWorker ? readFileSync(preparedWorker, 'utf8') : bundle.outputFiles[0].text;
  bundleHash = sha(script);
  const environments = [];
  for (const [index, name] of ['staging-isolated', 'production-isolated'].entries()) {
    const options = { modules: true, script, compatibilityDate: '2026-08-01', cf: false,
      d1Databases: { DB: `guest-runtime-${name}` }, d1Persist: false,
      ratelimits: { GUEST_RATE_LIMITER: { namespace_id: String(11990001 + index),
        simple: { limit: 60, period: 60 } } },
      outboundService: async () => { outboundAttempts += 1; throw new Error('External requests forbidden'); },
    };
    // The supplied cached beta is Miniflare 5; use its shipped v4 option adapter.
    const currentOptions = convertV4MiniflareOptions ? convertV4MiniflareOptions(options) : options;
    if (convertV4MiniflareOptions) currentOptions.telemetry = { enabled: false };
    const mf = new Miniflare(currentOptions);
    instances.push(mf);
    const DB = await mf.getD1Database('DB');
    await DB.exec(executableSql(schema));
    await DB.exec(executableSql(migration));
    await DB.exec(executableSql(migration));
    const api = (path, { method = 'GET', token, body } = {}) => mf.dispatchFetch(
      `https://guest-runtime.example.invalid${path}`, { method, headers: {
        'CF-Connecting-IP': `203.0.113.${20 + index}`, 'Content-Type': 'application/json',
        ...(token ? { Authorization: `Bearer ${token}` } : {}),
      }, ...(body !== undefined ? { body: JSON.stringify(body) } : {}) });
    const register = async () => {
      const response = await api('/api/guests', { method: 'POST', body: { name: 'Ignored name' } });
      assert.equal(response.status, 201, `${name} registration`);
      assert.equal(response.headers.get('Cache-Control'), 'no-store');
      const guest = await response.json();
      assert.match(guest.token, /^wwg_[0-9a-f]{64}$/);
      assert.match(guest.name, /^[A-Z][a-z]+[A-Z][a-z]+(?:[1-9][0-9])?$/);
      assert.ok(guest.name.length <= 20, `expected <= 20 chars, got ${guest.name}`);
      assert.doesNotMatch(guest.name, /^Penguin-[0-9A-F]{12}$/);
      const stored = await DB.prepare('SELECT token_sha256, name FROM leaderboard_guests WHERE guest_id = ?')
        .bind(guest.guest_id).first();
      assert.equal(stored.token_sha256, sha(guest.token));
      assert.equal(stored.name, guest.name);
      return guest;
    };
    const score = (guest, value = 12345, extra = {}) => api('/api/scores', {
      method: 'POST', token: guest.token,
      body: { mode: 'runner', course: 'runner', value, name: 'Ignored override', ...extra },
    });
    environments.push({ name, DB, api, register, score });
  }
  checks.push('two isolated D1 databases, repeatable migration and real 60/60 rate-limit bindings');
  const [stage, production] = environments;
  const guest = await stage.register();
  checks.push('real guest registration: CSPRNG credential, generated name, stored SHA256, no-store');
  const posted = await stage.score(guest);
  assert.equal(posted.status, 200);
  assert.deepEqual(await posted.json(), { ok: true, improved: true, best: 12345, rank: 1, name: guest.name });
  const replay = await stage.score(guest, 1);
  assert.equal(replay.status, 200);
  assert.equal((await replay.json()).best, 12345);
  checks.push('score submission ignores name override and preserves personal best');
  const boardPath = '/api/leaderboard?mode=runner&course=runner';
  const ownResponse = await stage.api(boardPath, { token: guest.token });
  assert.equal(ownResponse.status, 200);
  const own = await ownResponse.json();
  assert.deepEqual(own.me, { rank: 1, value: 12345 });
  assert.deepEqual(own.entries, [{ rank: 1, name: guest.name, value: 12345, is_me: true }]);
  const publicBoard = await (await stage.api(boardPath)).json();
  assert.equal(publicBoard.me, null);
  assert.equal(publicBoard.entries[0].is_me, false);
  for (const hidden of [guest.guest_id, guest.token, sha(guest.token)]) {
    assert.equal(JSON.stringify(publicBoard).includes(hidden), false);
  }
  checks.push('shared board and guest ownership without credential/identifier disclosure');
  for (const response of [await production.api(boardPath, { token: guest.token }),
    await production.score(guest)]) {
    assert.equal(response.status, 401);
    assert.deepEqual(await response.json(), { error: 'guest_token_invalid' });
  }
  assert.equal((await production.DB.prepare('SELECT COUNT(*) n FROM scores').first()).n, 0);
  const separateGuest = await production.register();
  assert.notEqual(separateGuest.guest_id, guest.guest_id);
  assert.equal((await production.score(separateGuest, 9000)).status, 200);
  assert.equal((await stage.DB.prepare('SELECT COUNT(*) n FROM scores').first()).n, 1);
  checks.push('staging credential rejected in isolated production; independent registration and score work');
  assert.equal((await stage.score(guest, 100, { mode: 'daily', course: 'daily' })).status, 400);
  assert.equal((await stage.score(guest, 100, { mode: 'endless', course: 'endless' })).status, 400);
  assert.equal((await stage.api('/api/profile', { token: guest.token })).status, 401);
  assert.equal((await stage.api('/api/save', { token: guest.token })).status, 401);
  checks.push('guest remains Waddle-Run-only and cannot access private profile/cloud routes');
  assert.equal((await stage.api('/api/guests/me', { method: 'DELETE', token: guest.token })).status, 200);
  assert.equal((await stage.score(guest)).status, 401);
  assert.equal((await stage.DB.prepare('SELECT COUNT(*) n FROM scores').first()).n, 0);
  assert.equal((await stage.DB.prepare('SELECT COUNT(*) n FROM leaderboard_guests').first()).n, 0);
  assert.equal((await production.DB.prepare('SELECT COUNT(*) n FROM scores').first()).n, 1);
  checks.push('guest deletion removes credential/scores, rejects resurrection, preserves other environment');
  const racingGuest = await stage.register();
  assert.equal((await stage.score(racingGuest, 4000)).status, 200);
  const [racingPost, deletion] = await Promise.all([stage.score(racingGuest, 8000),
    stage.api('/api/guests/me', { method: 'DELETE', token: racingGuest.token })]);
  assert.ok([200, 401].includes(racingPost.status));
  assert.equal(deletion.status, 200);
  assert.equal((await stage.DB.prepare('SELECT COUNT(*) n FROM scores').first()).n, 0);
  assert.equal((await stage.DB.prepare('SELECT COUNT(*) n FROM leaderboard_guests').first()).n, 0);
  checks.push('concurrent real-D1 score/delete leaves no resurrected score or guest');
  assert.equal(outboundAttempts, 0);
  assert.deepEqual(sourceHashes(), before, 'source changed during validation');
}

try {
  await Promise.race([run(), new Promise((_, reject) => {
    timer = setTimeout(() => reject(new Error('270-second validation budget exceeded')), 270_000);
  })]);
} catch (error) {
  failure = { name: error.name, message: error.message };
} finally {
  clearTimeout(timer);
  const disposed = await Promise.allSettled(instances.map((instance) => instance.dispose()));
  if (disposed.some((result) => result.status === 'rejected')) {
    failure ||= { name: 'CleanupError', message: 'Local workerd disposal failed' };
  }
  const receipt = { assignment: 'WW-GUEST-BACKEND r2', status: failure ? 'failed' : 'passed',
    source_sha256: before, bundled_worker_sha256: bundleHash, prepared_worker: preparedWorker,
    runtime: 'Cached Miniflare/workerd; two ephemeral local D1 databases',
    rate_limit: { limit: 60, period: 60, namespaces: ['11990001', '11990002'], local_only: true },
    passed: checks.length, failed: failure ? 1 : 0, skipped: 0,
    checks, failure: failure || null, elapsed_seconds: (Date.now() - started) / 1000,
    outbound_attempts: outboundAttempts, production_requests: 0, production_writes: 0,
    cleanup: 'Both local workerd instances disposed; no persistent D1 or bundled output requested',
    limitations: ['Local rate-limit binding exercised; not production configuration or threshold-load proof',
      'Concurrent race observed once; deterministic deleted-between-auth-and-write coverage remains in Node suite'] };
  mkdirSync(dirname(receiptPath), { recursive: true });
  writeFileSync(receiptPath, JSON.stringify(receipt, null, 2) + '\n');
  console.log(JSON.stringify({ status: receipt.status, passed: receipt.passed, failed: receipt.failed,
    skipped: 0, elapsed_seconds: receipt.elapsed_seconds, receipt: receiptPath,
    ...(failure ? { failure } : {}) }));
  if (failure) process.exitCode = 1;
}
