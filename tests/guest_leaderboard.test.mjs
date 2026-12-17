import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { DatabaseSync } from 'node:sqlite';
import worker from '../leaderboard/src/worker.js';

const schema = readFileSync(new URL('../leaderboard/schema.sql', import.meta.url), 'utf8');
const migration = readFileSync(new URL('../leaderboard/migrations/0010_guest_leaderboard.sql', import.meta.url), 'utf8');
const digest = (text) => createHash('sha256').update(text).digest('hex');
const IP = '203.0.113.19';

class D1 {
  constructor() { this.db = new DatabaseSync(':memory:'); this.db.exec(schema); }
  prepare(sql) {
    const make = (values = []) => {
      const statement = this.db.prepare(sql);
      statement.setAllowUnknownNamedParameters(true);
      const parameters = Object.fromEntries(values.map((value, i) => [String(i + 1), value]));
      const execute = async (method) => {
        if (/^\s*INSERT INTO scores\b/.test(sql) && this.beforeScoreWrite) {
          const interleave = this.beforeScoreWrite;
          this.beforeScoreWrite = null;
          await interleave();
        }
        return statement[method](parameters);
      };
      return { bind: (...bound) => make(bound), first: async () => await execute('get') || null,
        all: async () => ({ results: await execute('all') }), run: () => execute('run') };
    };
    return make();
  }
  async batch(statements) {
    this.db.exec('BEGIN');
    try {
      const results = [];
      for (const statement of statements) results.push(await statement.run());
      this.db.exec('COMMIT');
      return results;
    } catch (error) { this.db.exec('ROLLBACK'); throw error; }
  }
}

async function fixture(run) {
  const DB = new D1();
  const keys = [];
  const env = { DB, GUEST_RATE_LIMITER: { limit: async ({ key }) => {
    keys.push(key); return { success: true };
  } } };
  const call = (path, { method = 'GET', token, body, ip = IP, extra = {} } = {}) => worker.fetch(
    new Request(`https://worker.example${path}`, { method, headers: {
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
      ...(ip ? { 'CF-Connecting-IP': ip } : {}), 'Content-Type': 'application/json',
    }, ...(body !== undefined ? { body: JSON.stringify(body) } : {}) }), { ...env, ...extra });
  const register = async (body = {}) => {
    const response = await call('/api/guests', { method: 'POST', body });
    assert.equal(response.status, 201);
    assert.equal(response.headers.get('Cache-Control'), 'no-store');
    return response.json();
  };
  const submit = (guest, body = {}) => call('/api/scores', { method: 'POST', token: guest.token,
    body: { mode: 'runner', course: 'runner', value: 5000, ...body } });
  try { await run({ env, DB: DB.db, call, register, submit, keys }); }
  finally { DB.db.close(); }
}

test('register issues random credentials and stable generated name; only hash stored', async () => {
  await fixture(async ({ DB, register, keys }) => {
    const one = await register({ name: 'Chosen private name', guest_id: 'account', token: 'injected' });
    const two = await register();
    assert.deepEqual(Object.keys(one).sort(), ['guest_id', 'name', 'token']);
    assert.match(one.token, /^wwg_[0-9a-f]{64}$/);
    assert.match(one.guest_id, /^guest_[0-9a-f]{32}$/);
    assert.match(one.name, /^[A-Z][a-z]+[A-Z][a-z]+$/);
    assert.ok(one.name.length <= 20, `expected <= 20 chars, got ${one.name}`);
    assert.doesNotMatch(one.name, /^Penguin-[0-9A-F]{12}$/);
    assert.match(two.name, /^[A-Z][a-z]+[A-Z][a-z]+$/);
    assert.ok(two.name.length <= 20, `expected <= 20 chars, got ${two.name}`);
    assert.notEqual(one.token, two.token);
    assert.notEqual(one.guest_id, two.guest_id);
    assert.notEqual(one.name, two.name);
    const row = DB.prepare('SELECT * FROM leaderboard_guests WHERE guest_id = ?').get(one.guest_id);
    assert.equal(row.name, one.name);
    assert.equal(row.token_sha256, digest(one.token));
    assert.equal(JSON.stringify(row).includes(one.token), false);
    assert.equal(DB.prepare('SELECT COUNT(*) n FROM profiles').get().n, 0);
    assert.equal(DB.prepare('SELECT COUNT(*) n FROM saves').get().n, 0);
    assert.equal(keys[0], `guest:register:${digest(`waddle-wars:guest-rate:v1:${IP}`)}`);
    assert.equal(keys.some((key) => key.includes(IP)), false);
  });
});

test('register avoids collisions in leaderboard_guests and scores using clean offsets then 2-digit suffix', async () => {
  await fixture(async ({ DB, register }) => {
    const originalGetRandomValues = crypto.getRandomValues.bind(crypto);
    let counter = 0;
    crypto.getRandomValues = (typedArray) => {
      counter += 1;
      typedArray.fill(0);
      if (typedArray.length === 32) {
        typedArray[0] = (counter >> 8) & 0xff;
        typedArray[1] = counter & 0xff;
      } else if (typedArray.length === 16) {
        typedArray[14] = (counter >> 8) & 0xff;
        typedArray[15] = counter & 0xff;
      }
      return typedArray;
    };
    try {
      const first = await register();
      assert.match(first.name, /^[A-Z][a-z]+[A-Z][a-z]+$/);
      assert.ok(first.name.length <= 20);
      // Force the next clean candidate to collide via scores (custom player name)
      const secondProbe = await register();
      assert.match(secondProbe.name, /^[A-Z][a-z]+[A-Z][a-z]+$/);
      assert.notEqual(secondProbe.name, first.name);
      // Simulate a custom score row occupying what a later probe would take
      DB.prepare('DELETE FROM leaderboard_guests WHERE guest_id = ?').run(secondProbe.guest_id);
      DB.prepare('INSERT INTO scores (user_id,name,mode,course,value) VALUES (?,?,?,?,?)')
        .run('custom-clerk-player', secondProbe.name, 'runner', 'runner', 1200);
      const third = await register();
      assert.notEqual(third.name, first.name);
      assert.notEqual(third.name, secondProbe.name);
      assert.match(third.name, /^[A-Z][a-z]+[A-Z][a-z]+$/);
      // Exhaust all 32 clean two-word probes to verify 2-digit suffix fallback (10..99, <= 20 chars)
      for (let i = 0; i < 29; i += 1) {
        const nextGuest = await register();
        assert.match(nextGuest.name, /^[A-Z][a-z]+[A-Z][a-z]+$/);
      }
      const suffixed = await register();
      assert.match(suffixed.name, /^[A-Z][a-z]+[A-Z][a-z]+[1-9][0-9]$/);
      assert.ok(suffixed.name.length <= 20, `expected <= 20 chars, got ${suffixed.name}`);
      assert.equal(suffixed.name, `${first.name}10`);
    } finally {
      crypto.getRandomValues = originalGetRandomValues;
    }
  });
});

test('registration and score writes fail closed on missing/failing limiter or absent trusted IP', async () => {
  await fixture(async ({ DB, register, call, env }) => {
    for (const [extra, error] of [
      [{ GUEST_RATE_LIMITER: undefined }, 'guest_rate_limiter_unavailable'],
      [{ GUEST_RATE_LIMITER: { limit: async () => { throw new Error('unavailable'); } } }, 'guest_rate_limiter_unavailable'],
      [{ GUEST_RATE_LIMITER: { limit: async () => ({}) } }, 'guest_rate_limiter_unavailable'],
    ]) {
      const response = await call('/api/guests', { method: 'POST', extra });
      assert.equal(response.status, 503);
      assert.deepEqual(await response.json(), { error });
    }
    const noIp = await call('/api/guests', { method: 'POST', ip: null });
    assert.equal(noIp.status, 503);
    assert.deepEqual(await noIp.json(), { error: 'guest_ip_unavailable' });
    assert.equal(DB.prepare('SELECT COUNT(*) n FROM leaderboard_guests').get().n, 0);
    const guest = await register();
    delete env.GUEST_RATE_LIMITER;
    const score = await call('/api/scores', { method: 'POST', token: guest.token,
      body: { mode: 'runner', course: 'runner', value: 100 } });
    assert.equal(score.status, 503);
    assert.equal(DB.prepare('SELECT COUNT(*) n FROM scores').get().n, 0);
  });
});

test('rate-limited registration and score writes create no records', async () => {
  await fixture(async ({ DB, register, call, env, submit }) => {
    const guest = await register();
    env.GUEST_RATE_LIMITER = { limit: async () => ({ success: false }) };
    for (const response of [await call('/api/guests', { method: 'POST' }), await submit(guest)]) {
      assert.equal(response.status, 429);
      assert.deepEqual(await response.json(), { error: 'guest_rate_limited' });
    }
    assert.equal(DB.prepare('SELECT COUNT(*) n FROM leaderboard_guests').get().n, 1);
    assert.equal(DB.prepare('SELECT COUNT(*) n FROM scores').get().n, 0);
  });
});

test('guest posts only to Waddle Run; immutable generated name, best and tie timestamp preserved', async () => {
  await fixture(async ({ DB, register, submit }) => {
    const guest = await register();
    const response = await submit(guest, { name: 'Injected', value: 7000 });
    assert.equal(response.status, 200);
    assert.deepEqual(await response.json(), { ok: true, improved: true, best: 7000, rank: 1, name: guest.name });
    const owner = `guest:${guest.guest_id}`;
    DB.prepare('UPDATE scores SET created_at = ? WHERE user_id = ?').run('2000-01-01', owner);
    const worse = await submit(guest, { name: 'Changed', value: 100 });
    assert.equal((await worse.json()).improved, false);
    const row = DB.prepare('SELECT name, value, created_at FROM scores WHERE user_id = ?').get(owner);
    assert.deepEqual({ ...row }, { name: guest.name, value: 7000, created_at: '2000-01-01' });
    assert.equal(DB.prepare('SELECT COUNT(*) n FROM profiles').get().n, 0);
    for (const body of [{ mode: 'time', course: 'glacier', value: 20000 },
      { mode: 'endless', course: 'endless' }, { mode: 'daily', course: 'daily' },
      { mode: 'runner', course: 'daily' }]) assert.equal((await submit(guest, body)).status, 400);
    for (const value of [0, -1, 1.5, '7000', true, null, 1_000_000_001]) {
      assert.equal((await submit(guest, { value })).status, 400);
    }
  });
});

test('guest me and shared legacy rankings expose no guest IDs, tokens, or hashes', async () => {
  await fixture(async ({ DB, register, submit, call }) => {
    const guest = await register();
    await submit(guest);
    DB.prepare('INSERT INTO scores (user_id,name,mode,course,value) VALUES (?,?,?,?,?)')
      .run('legacy-clerk-player', 'Legacy Penguin', 'runner', 'runner', 9000);
    const path = '/api/leaderboard?mode=runner&course=runner';
    const own = await (await call(path, { token: guest.token })).json();
    assert.deepEqual(own.me, { rank: 2, value: 5000 });
    assert.deepEqual(own.entries.map((row) => row.is_me), [false, true]);
    const publicBoard = await (await call(path)).json();
    assert.equal(publicBoard.me, null);
    assert.equal(publicBoard.entries.some((row) => row.is_me), false);
    for (const value of [guest.guest_id, guest.token, digest(guest.token), 'legacy-clerk-player']) {
      assert.equal(JSON.stringify(own).includes(value), false);
    }
    for (const row of own.entries) assert.deepEqual(Object.keys(row).sort(), ['is_me', 'name', 'rank', 'value']);
  });
});

test('malformed, unknown and cross-database guest credentials cannot submit or identify a player', async () => {
  await fixture(async ({ call, register, env }) => {
    for (const token of ['wwg_bad', `wwg_${'1'.repeat(64)}`]) {
      for (const [path, method, body] of [['/api/leaderboard?mode=runner&course=runner', 'GET'],
        ['/api/scores', 'POST', { mode: 'runner', course: 'runner', value: 50 }]]) {
        const response = await call(path, { method, body, token });
        assert.equal(response.status, 401);
        assert.deepEqual(await response.json(), { error: 'guest_token_invalid' });
      }
    }
    const guest = await register();
    const isolated = new D1();
    try {
      const response = await call('/api/leaderboard?mode=runner&course=runner',
        { token: guest.token, extra: { ...env, DB: isolated } });
      assert.equal(response.status, 401);
    } finally { isolated.db.close(); }
  });
});

test('guest tokens never authorize enabled private profiles, cloud saves, account deletion, or commerce', async () => {
  await fixture(async ({ DB, register, call, env }) => {
    const guest = await register();
    Object.assign(env, { ACCOUNT_DELETION_ENABLED: 'true',
      ACCOUNT_DELETION_LIMITER: { limit: async () => ({ success: true }) },
      CLERK_ISSUER: 'https://synthetic-guests.clerk.accounts.dev', CLERK_SECRET_KEY: 'synthetic-unused',
      COMMERCE_ENABLED: 'true', COMMERCE_MODE: 'test' });
    DB.prepare('INSERT INTO profiles (user_id,name) VALUES (?,?)').run('legacy-player', 'Private chosen handle');
    DB.prepare('INSERT INTO saves (user_id,data) VALUES (?,?)').run('legacy-player', '{"fish":250}');
    for (const [path, method, body] of [['/api/profile', 'GET'], ['/api/profile', 'POST', { name: 'Injected' }],
      ['/api/save', 'GET'], ['/api/save', 'PUT', { fish: 1 }],
      ['/api/account/delete', 'POST', { confirm: 'DELETE_ACCOUNT' }],
      ['/api/account/deletion', 'GET'], ['/api/commerce/entitlements', 'GET']]) {
      const response = await call(path, { method, body, token: guest.token });
      assert.equal(response.status, 401, `${method} ${path}`);
      assert.deepEqual(await response.json(), { error: 'unauthorized' });
    }
    assert.deepEqual({ ...DB.prepare('SELECT * FROM profiles').get() },
      { user_id: 'legacy-player', name: 'Private chosen handle' });
    assert.equal(DB.prepare('SELECT data FROM saves').get().data, '{"fish":250}');
    assert.equal(DB.prepare('SELECT COUNT(*) n FROM account_retirements').get().n, 0);
  });
});

test('own deletion is atomic, cannot target another guest, and rejects retired credential', async () => {
  await fixture(async ({ DB, register, submit, call }) => {
    const one = await register();
    const two = await register();
    await submit(one); await submit(two);
    const response = await call('/api/guests/me', { method: 'DELETE', token: one.token,
      body: { guest_id: two.guest_id } });
    assert.equal(response.status, 200);
    assert.deepEqual(await response.json(), { ok: true });
    assert.equal(DB.prepare('SELECT COUNT(*) n FROM leaderboard_guests').get().n, 1);
    assert.equal(DB.prepare('SELECT guest_id FROM leaderboard_guests').get().guest_id, two.guest_id);
    assert.equal(DB.prepare('SELECT user_id FROM scores').get().user_id, `guest:${two.guest_id}`);
    assert.equal((await submit(one)).status, 401);
    assert.equal((await call('/api/guests/me', { method: 'DELETE' })).status, 401);
  });
});

test('in-flight score cannot recreate records after guest deletion', async () => {
  await fixture(async ({ DB, env, register, submit, call }) => {
    const guest = await register();
    await submit(guest);
    env.DB.beforeScoreWrite = async () => {
      assert.equal((await call('/api/guests/me', { method: 'DELETE', token: guest.token })).status, 200);
    };
    assert.equal((await submit(guest, { value: 9000 })).status, 401);
    assert.equal(DB.prepare('SELECT COUNT(*) n FROM scores').get().n, 0);
    assert.equal(DB.prepare('SELECT COUNT(*) n FROM leaderboard_guests').get().n, 0);
  });
});

test('failed guest deletion rolls back its score removal and retains usable credential', async () => {
  await fixture(async ({ DB, register, submit, call }) => {
    const guest = await register();
    await submit(guest);
    DB.exec("CREATE TRIGGER fail_guest_delete BEFORE DELETE ON leaderboard_guests BEGIN SELECT RAISE(ABORT, 'synthetic failure'); END");
    const response = await call('/api/guests/me', { method: 'DELETE', token: guest.token });
    assert.equal(response.status, 500);
    assert.deepEqual(await response.json(), { error: 'internal' });
    assert.equal(DB.prepare('SELECT COUNT(*) n FROM leaderboard_guests').get().n, 1);
    assert.equal(DB.prepare('SELECT COUNT(*) n FROM scores').get().n, 1);
    assert.equal((await submit(guest, { value: 9000 })).status, 200);
  });
});

test('additive migration is repeatable and preserves existing scores/profiles/cloud data', () => {
  const DB = new DatabaseSync(':memory:');
  try {
    DB.exec(schema);
    DB.exec('DROP TABLE leaderboard_guests');
    DB.exec("INSERT INTO scores VALUES ('legacy','Safe name','runner','runner',1000,'2001-01-01')");
    DB.exec("INSERT INTO profiles VALUES ('legacy','Safe name')");
    DB.exec("INSERT INTO saves VALUES ('legacy','{\"fish\":250}','2001-01-01')");
    const before = ['scores', 'profiles', 'saves'].map((table) => DB.prepare(`SELECT * FROM ${table}`).all());
    DB.exec(migration); DB.exec(migration);
    const after = ['scores', 'profiles', 'saves'].map((table) => DB.prepare(`SELECT * FROM ${table}`).all());
    assert.deepEqual(after, before);
    assert.equal(DB.prepare('SELECT COUNT(*) n FROM leaderboard_guests').get().n, 0);
  } finally { DB.close(); }
});
