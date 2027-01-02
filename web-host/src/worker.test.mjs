import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import worker from './worker.js';

const WEB_DIR = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../web');

function splitFixture(overrides = {}) {
  const key = 'releases/web-fixture/index.pck';
  const spec = { version: 1, bytes: 7, sha256: 'a'.repeat(64),
    parts: [{ key: `${key}.part0`, bytes: 3 }, { key: `${key}.part1`, bytes: 4 }], ...overrides };
  const calls = [];
  const env = { SITE: { get: async (name, options) => {
    calls.push(name);
    if (name === key) return null;
    if (name === `${key}.parts.json`) {
      if (options?.onlyIf?.get('If-None-Match') === '"manifest"') return { httpEtag: '"manifest"' };
      return { body: new Response(JSON.stringify(spec)).body, size: 300, httpEtag: '"manifest"' };
    }
    const text = name.endsWith('part0') ? 'abc' : 'defg';
    return { body: new Response(text).body, size: text.length };
  } } };
  return { key, spec, calls, env, request: new Request(`https://play.waddlewars.io/${key}`) };
}

test('large release packs stream ordered bytes without client-side assembly', async () => {
  const f = splitFixture();
  const response = await worker.fetch(f.request, f.env);
  assert.equal(response.headers.get('Content-Length'), '7');
  assert.equal(response.headers.get('Cache-Control'), 'public, max-age=31536000, immutable');
  assert.equal(response.headers.get('Content-Type'), 'application/octet-stream');
  assert.equal(response.headers.get('Cross-Origin-Embedder-Policy'), 'require-corp');
  assert.equal(await response.text(), 'abcdefg');
  assert.deepEqual(f.calls, [f.key, `${f.key}.parts.json`, `${f.key}.part0`, `${f.key}.part1`]);
});

test('large pack HEAD and revalidation do not fetch any parts', async () => {
  for (const conditional of [false, true]) {
    const f = splitFixture();
    const response = await worker.fetch(new Request(f.request, conditional
      ? { headers: { 'If-None-Match': '"manifest"' } } : { method: 'HEAD' }), f.env);
    assert.equal(response.status, conditional ? 304 : 200);
    assert.equal(response.headers.get('Cache-Control'), 'public, max-age=31536000, immutable');
    assert.equal(await response.text(), '');
    assert.equal(f.calls.length, 2);
  }
});

test('storage exceptions identify the failed read without copying request or error text into the log', async t => {
  const logs = [];
  t.mock.method(console, 'error', (...args) => logs.push(args));
  const error = new Error('R2 GET failed: (10001) private storage detail');
  const staticRequest = new Request('https://waddlewars.io/example?private=value');
  await assert.rejects(worker.fetch(staticRequest, {
    SITE: { get: async () => { throw error; } },
  }), thrown => thrown === error);

  for (const operation of ['pack_manifest', 'pack_part']) {
    const fixture = splitFixture();
    const get = fixture.env.SITE.get;
    fixture.env.SITE.get = (key, options) => {
      const failingKey = operation === 'pack_manifest' ? `${fixture.key}.parts.json` : `${fixture.key}.part0`;
      if (key === failingKey) throw error;
      return get(key, options);
    };
    const request = async () => (await worker.fetch(fixture.request, fixture.env)).arrayBuffer();
    await assert.rejects(request, thrown => thrown === error);
  }

  assert.equal(logs.length, 3);
  for (const [index, operation] of ['asset', 'pack_manifest', 'pack_part'].entries()) {
    const [message, { elapsed_ms, ...fields }] = logs[index];
    assert.equal(message, 'web: storage_read_failed');
    assert.ok(Number.isInteger(elapsed_ms) && elapsed_ms >= 0);
    assert.deepEqual(fields, { operation, error_kind: 'provider_error', provider_code: 10001 });
  }
});

test('pack manifests cannot cross release paths or declare invalid byte counts', async () => {
  for (const spec of [{ parts: [{ key: 'private/file', bytes: 7 }] }, { bytes: 8 },
    { parts: [] }, { sha256: 'invalid' }, { version: 2 },
    { parts: [{ key: 'releases/web-fixture/index.pck.part0', bytes: -1 }] }]) {
    const f = splitFixture(spec);
    assert.equal((await worker.fetch(f.request, f.env)).status, 502);
    assert.equal(f.calls.length, 2);
  }
});

test('missing or truncated pack parts fail the stream instead of returning corrupt success', async () => {
  for (const broken of [null, { body: new Response('ab').body, size: 3 },
    { body: new Response('abcd').body, size: 3 }]) {
    const f = splitFixture();
    const get = f.env.SITE.get;
    f.env.SITE.get = async (key, options) => key === `${f.key}.part0` ? broken : get(key, options);
    const response = await worker.fetch(f.request, f.env);
    await assert.rejects(response.arrayBuffer(), /release pack/);
  }
});

test('closing a download while R2 lookup is pending cancels the arriving part', async () => {
  const f = splitFixture();
  const original = f.env.SITE.get;
  let resolvePart, lookedUp;
  const pending = new Promise(resolve => { resolvePart = resolve; });
  const entered = new Promise(resolve => { lookedUp = resolve; });
  let upstreamCancelled = 0;
  f.env.SITE.get = async (key, options) => {
    if (key === `${f.key}.part0`) { lookedUp(); return pending; }
    return original(key, options);
  };
  const response = await worker.fetch(f.request, f.env);
  await entered;
  await response.body.cancel('tab closed');
  const body = new ReadableStream({ cancel(reason) {
    assert.equal(reason, 'tab closed'); upstreamCancelled++;
  } });
  resolvePart({ body, size: 3 });
  for (let i = 0; i < 10 && upstreamCancelled === 0; i++) await Promise.resolve();
  assert.equal(upstreamCancelled, 1);
  assert.equal(body.locked, false);
  assert.equal(f.calls.includes(`${f.key}.part1`), false);
});

test('public home, game aliases, and canonical redirect keep their routes', async () => {
  const keys = [];
  const env = { SITE: { get: async key => {
    keys.push(key);
    return { body: 'test asset', httpEtag: '"fixture"' };
  } } };
  for (const host of ['waddlewars.io', 'play.waddlewars.io', 'waddlewars.ninjaconsulting.ai']) {
    const response = await worker.fetch(new Request(`https://${host}/`), env);
    assert.equal(response.status, 200);
    assert.equal(response.headers.get('Content-Type'), 'text/html; charset=utf-8');
  }
  assert.deepEqual(keys, ['oauth-home.html', 'index.html', 'index.html']);
  const redirect = await worker.fetch(new Request('https://www.waddlewars.io/native/privacy.html'), env);
  assert.equal(redirect.status, 308);
  assert.equal(redirect.headers.get('Location'), 'https://waddlewars.io/native/privacy.html');
});

test('static host keeps MIME, cache, isolation and conditional responses', async () => {
  const env = { SITE: { get: async () => ({ body: 'fixture', httpEtag: '"fixture"' }) } };
  for (const [name, mime] of Object.entries({ 'app.css': 'text/css; charset=utf-8',
    'favicon.ico': 'image/x-icon', 'sitemap.xml': 'application/xml; charset=utf-8',
    'loader.webp': 'image/webp', 'oauth-feature-6828d07a.avif': 'image/avif',
    'app-store-badge-1234abcd.svg': 'image/svg+xml', 'plain.svg': 'image/svg+xml',
    'index.wasm': 'application/wasm' })) {
    const response = await worker.fetch(new Request(`https://play.waddlewars.io/${name}`), env);
    assert.equal(response.headers.get('Content-Type'), mime);
    assert.equal(response.headers.get('Cross-Origin-Opener-Policy'), 'same-origin');
    assert.equal(response.headers.get('Cross-Origin-Embedder-Policy'), 'require-corp');
  }
  const index = await worker.fetch(new Request('https://play.waddlewars.io/'), env);
  const hero = await worker.fetch(new Request('https://waddlewars.io/oauth-feature-6828d07a.avif'), env);
  assert.equal(hero.headers.get('Cache-Control'), 'public, max-age=31536000, immutable');
  for (const [name, cache] of [
    ['app-store-badge-1234abcd.svg', 'public, max-age=31536000, immutable'],
    ['plain.svg', 'public, max-age=0, must-revalidate'],
    ['app-store-badge-1234abc.svg', 'public, max-age=0, must-revalidate'],
    ['nested/app-store-badge-1234abcd.svg', 'public, max-age=0, must-revalidate'],
  ]) {
    const request = new Request(`https://waddlewars.io/${name}`);
    assert.equal((await worker.fetch(request, env)).headers.get('Cache-Control'), cache, name);
    const revalidated = await worker.fetch(new Request(request, {
      headers: { 'If-None-Match': '"fixture"' },
    }), { SITE: { get: async () => ({ httpEtag: '"fixture"' }) } });
    assert.equal(revalidated.status, 304, name);
    assert.equal(revalidated.headers.get('Cache-Control'), cache, name);
    assert.equal(await revalidated.text(), '', name);
  }
  assert.equal(index.headers.get('Cache-Control'), 'no-store');
  assert.equal(index.headers.get('Link'), '<https://play.waddlewars.io/>; rel="canonical"');
  const staged = await worker.fetch(new Request('https://play.waddlewars.io/releases/web-test/index.html'), env);
  assert.equal(staged.headers.get('X-Robots-Tag'), 'noindex');
  const conditional = await worker.fetch(new Request('https://play.waddlewars.io/index.pck',
    { headers: { 'If-None-Match': '"fixture"' } }), { SITE: { get: async () => ({ httpEtag: '"fixture"' }) } });
  assert.equal(conditional.status, 304);
  const missing = await worker.fetch(new Request('https://play.waddlewars.io/missing'), { SITE: { get: async () => null } });
  assert.equal(missing.status, 404);
});

test('invalid asset paths return client errors before querying storage', async () => {
  const paths = [
    ['a'.repeat(1025), 414],
    [encodeURIComponent('é'.repeat(513)), 414],
    ['a'.repeat(1024) + '/', 414],
    ['broken%ZZ', 400],
  ];
  const env = { SITE: { get: async () => assert.fail('Invalid path reached R2') } };
  for (const [path, status] of paths) {
    const response = await worker.fetch(new Request(`https://play.waddlewars.io/${path}`), env);
    assert.equal(response.status, status);
  }

  let key;
  const validPath = 'é'.repeat(512);
  const response = await worker.fetch(new Request(`https://play.waddlewars.io/${encodeURIComponent(validPath)}`), {
    SITE: { get: async value => { key = value; return null; } },
  });
  assert.equal(response.status, 404);
  assert.equal(key, validPath);
});

test('versioned public game assets stay immutable on GET, HEAD and conditional responses', async () => {
  const immutable = 'public, max-age=31536000, immutable';
  for (const name of ['index.wasm', 'index.pck', 'index.js', 'app.css', 'index.png',
    'loader.webp', 'hero.avif', 'favicon.ico', 'icon.svg', 'manifest.webmanifest']) {
    for (const method of ['GET', 'HEAD']) {
      const request = new Request(`https://play.waddlewars.io/releases/web-20261026-abcdef123456/${name}`, { method });
      const response = await worker.fetch(request, { SITE: { get: async () => ({ body: 'asset', httpEtag: '"asset"', size: 5 }) } });
      assert.equal(response.status, 200, `${method} ${name}`);
      assert.equal(response.headers.get('Cache-Control'), immutable, `${method} ${name}`);
      assert.equal(response.headers.get('Content-Length'), '5', `${method} ${name} Content-Length`);
      const unchanged = await worker.fetch(new Request(request, {
        headers: { 'If-None-Match': '"asset"' },
      }), { SITE: { get: async () => ({ httpEtag: '"asset"' }) } });
      assert.equal(unchanged.status, 304);
      assert.equal(unchanged.headers.get('Cache-Control'), immutable);
      assert.equal(await unchanged.text(), '');
    }
  }
});

test('immutable game policy excludes entrypoints, mutable assets, metadata and nested paths', async () => {
  const env = { SITE: { get: async () => ({ body: 'asset', httpEtag: '"asset"' }) } };
  const revalidate = 'public, max-age=0, must-revalidate';
  for (const [path, cache] of [
    ['/', 'no-store'],
    ['index.pck', revalidate], ['index.wasm', revalidate], ['index.js', revalidate],
    ['releases/web-fixture/index.html', revalidate],
    ['releases/web-fixture/index.pck.parts.json', revalidate],
    ['releases/web-fixture/index.pck.part0', revalidate],
    ['releases/web-fixture/api/profile.json', revalidate],
    ['releases/web-fixture/private/secret.js', revalidate],
    ['releases/web-fixture/auth', revalidate],
  ]) {
    const url = `https://play.waddlewars.io/${path.replace(/^\//, '')}`;
    const response = await worker.fetch(new Request(url), env);
    assert.equal(response.headers.get('Cache-Control'), cache, path);
  }
  const directEntry = await worker.fetch(new Request('https://waddlewars.ninjaconsulting.ai/index.html'), env);
  assert.equal(directEntry.headers.get('Cache-Control'), 'no-store', 'legacy host index.html');
});

test('legacy CTA endpoint is retired on apex and never records without v1 consent', async () => {
  const points = [];
  const env = { CTA_CLICKS: { writeDataPoint: point => points.push(point) },
    CTA_LIMITER: { limit: async () => ({ success: true }) } };
  for (const body of [{event:'google_play',placement:'hero'},{event:'play_browser',placement:'hero'},{event:'made_up'}]) {
    const response = await worker.fetch(new Request('https://waddlewars.io/api/analytics', {
      method:'POST',headers:{Origin:'https://waddlewars.io','Content-Type':'application/json'},body:JSON.stringify(body)
    }),env);
    assert.equal(response.status,410);assert.equal(response.headers.get('Cache-Control'),'no-store');
  }
  assert.equal((await worker.fetch(new Request('https://play.waddlewars.io/api/analytics'),env)).status,404);
  assert.deepEqual(points,[]);
});

test('feedback is routed only on apex and accepts game preflight without touching R2', async () => {
  const request = new Request('https://waddlewars.io/api/feedback', {
    method: 'OPTIONS', headers: { Origin: 'https://play.waddlewars.io' },
  });
  const response = await worker.fetch(request, {});
  assert.equal(response.status, 204);
  assert.equal(response.headers.get('Access-Control-Allow-Origin'), 'https://play.waddlewars.io');
  assert.equal((await worker.fetch(new Request('https://play.waddlewars.io/api/feedback'), {})).status, 404);
  const invalid = await worker.fetch(new Request('https://waddlewars.io/api/feedback', {
    method: 'POST', headers: { Origin: 'https://play.waddlewars.io', 'Content-Type': 'application/json' },
    body: '{"category":"bug","message":"short"}',
  }), {});
  assert.equal(invalid.status, 400);
  assert.equal(invalid.headers.get('Access-Control-Allow-Origin'), 'https://play.waddlewars.io');
});

test('newsletter endpoint serves only apex origin and validates opt-in', async () => {
  assert.equal((await worker.fetch(new Request('https://play.waddlewars.io/api/newsletter/subscribe'), {})).status, 404);
  const res = await worker.fetch(new Request('https://waddlewars.io/api/newsletter/subscribe', {
    method: 'POST',
    headers: { Origin: 'https://waddlewars.io', 'Content-Type': 'application/json' },
    body: JSON.stringify({ email: 'player@example.com', consent: false }),
  }), {});
  assert.equal(res.status, 400);
  assert.equal(res.headers.get('Access-Control-Allow-Origin'), 'https://waddlewars.io');
});

test('duplicate alternate HTML routes redirect 308 permanently to canonical URLs without hitting R2', async () => {
  const noR2Env = { SITE: { get: async () => assert.fail('Alternate redirect hit R2') } };
  const cases = [
    ['https://waddlewars.io/oauth-home.html', 'https://waddlewars.io/'],
    ['https://waddlewars.io/oauth-home.html?ref=1', 'https://waddlewars.io/?ref=1'],
    ['https://waddlewars.io/index.html?ww_ref=abc', 'https://play.waddlewars.io/?ww_ref=abc'],
    ['https://play.waddlewars.io/index.html?ww_ref=abc', 'https://play.waddlewars.io/?ww_ref=abc'],
    ['https://play.waddlewars.io/oauth-home.html', 'https://waddlewars.io/'],
    ['https://play.waddlewars.io/oauth-privacy.html', 'https://waddlewars.io/oauth-privacy.html'],
    ['https://play.waddlewars.io/native/privacy.html', 'https://waddlewars.io/native/privacy.html'],
    ['https://play.waddlewars.io/native/support.html', 'https://waddlewars.io/native/support.html'],
    ['https://play.waddlewars.io/native/delete-data.html?from=app', 'https://waddlewars.io/native/delete-data.html?from=app'],
    ['https://play.waddlewars.io/leaderboard.html', 'https://waddlewars.io/leaderboard.html'],
    ['https://play.waddlewars.io/daily-trail.html?utm_source=reddit', 'https://waddlewars.io/daily-trail.html?utm_source=reddit'],
    ['https://play.waddlewars.io/offline-no-ads-runner.html', 'https://waddlewars.io/offline-no-ads-runner.html'],
    ['https://play.waddlewars.io/offline-flight-games.html?utm_source=google', 'https://waddlewars.io/offline-flight-games.html?utm_source=google'],
    ['https://play.waddlewars.io/browser-penguin-runner.html', 'https://waddlewars.io/browser-penguin-runner.html'],
    ['https://play.waddlewars.io/free-browser-arcade-runner.html?utm_source=google', 'https://waddlewars.io/free-browser-arcade-runner.html?utm_source=google'],
    ['https://waddlewars.io/leaderboard', 'https://waddlewars.io/leaderboard.html'],
    ['https://play.waddlewars.io/leaderboard?mode=runner', 'https://waddlewars.io/leaderboard.html?mode=runner'],
    ['https://waddlewars.io/daily-trail', 'https://waddlewars.io/daily-trail.html'],
    ['https://play.waddlewars.io/daily-trail', 'https://waddlewars.io/daily-trail.html'],
    ['https://waddlewars.io/waddle-challenge', 'https://waddlewars.io/waddle-challenge/index.html'],
    ['https://waddlewars.io/waddle-challenge/', 'https://waddlewars.io/waddle-challenge/index.html'],
    ['https://play.waddlewars.io/waddle-challenge/index.html?seed=42', 'https://waddlewars.io/waddle-challenge/index.html?seed=42'],
  ];
  for (const [sourceUrl, expectedLocation] of cases) {
    const res = await worker.fetch(new Request(sourceUrl), noR2Env);
    assert.equal(res.status, 308, sourceUrl);
    assert.equal(res.headers.get('Location'), expectedLocation, sourceUrl);
  }
  const okEnv = { SITE: { get: async () => ({ body: 'ok', httpEtag: '"fixture"' }) } };
  for (const [canonicalUrl, expectedLink] of [
    ['https://waddlewars.io/oauth-privacy.html', null],
    ['https://waddlewars.io/native/privacy.html', null],
    ['https://waddlewars.io/leaderboard.html', '<https://waddlewars.io/leaderboard.html>; rel="canonical"'],
    ['https://waddlewars.io/daily-trail.html', '<https://waddlewars.io/daily-trail.html>; rel="canonical"'],
    ['https://waddlewars.io/waddle-challenge/index.html', '<https://waddlewars.io/waddle-challenge/index.html>; rel="canonical"'],
    ['https://waddlewars.io/offline-no-ads-runner.html', '<https://waddlewars.io/offline-no-ads-runner.html>; rel="canonical"'],
    ['https://waddlewars.io/offline-flight-games.html', '<https://waddlewars.io/offline-flight-games.html>; rel="canonical"'],
    ['https://waddlewars.io/browser-penguin-runner.html', '<https://waddlewars.io/browser-penguin-runner.html>; rel="canonical"'],
    ['https://waddlewars.io/free-browser-arcade-runner.html', '<https://waddlewars.io/free-browser-arcade-runner.html>; rel="canonical"'],
    ['https://play.waddlewars.io/', '<https://play.waddlewars.io/>; rel="canonical"'],
  ]) {
    const res = await worker.fetch(new Request(canonicalUrl), okEnv);
    assert.equal(res.status, 200, canonicalUrl);
    assert.equal(res.headers.get('Link'), expectedLink, canonicalUrl);
  }
});

test('SEO landing pages keep valid schema, build attribution, sitemap entries, and clean copy', () => {
  const sitemap = fs.readFileSync(path.join(WEB_DIR, 'sitemap.xml'), 'utf8');
  const pages = [
    ['offline-flight-games.html', 'offline-flight-games-v1'],
    ['free-browser-arcade-runner.html', 'free-browser-arcade-runner-v1'],
  ];
  const titles = new Set();
  for (const [filename, expectedBuild] of pages) {
    const canonical = `https://waddlewars.io/${filename}`;
    assert.ok(sitemap.includes(`<loc>${canonical}</loc>`), `${filename} missing from sitemap.xml`);
    const html = fs.readFileSync(path.join(WEB_DIR, filename), 'utf8');
    assert.ok(html.includes(`<link rel="canonical" href="${canonical}">`), `${filename} canonical mismatch`);
    assert.ok(html.includes(`build: '${expectedBuild}'`), `${filename} build attribution token mismatch`);
    assert.ok(!html.includes('\u2014'), `${filename} contains forbidden em-dash`);
    const scrubbed = html.replaceAll('id=com.blubberandbyte.waddlewars', '');
    assert.ok(!scrubbed.toLowerCase().includes('blubberandbyte'), `${filename} leaks blubberandbyte outside Play URL`);
    const titleMatch = html.match(/<title>([^<]+)<\/title>/);
    assert.ok(titleMatch && !titles.has(titleMatch[1]), `${filename} duplicate or missing title`);
    titles.add(titleMatch[1]);
    const ldMatch = html.match(/<script type="application\/ld\+json">(.+?)<\/script>/s);
    assert.ok(ldMatch, `${filename} missing JSON-LD`);
    const ld = JSON.parse(ldMatch[1]);
    const graph = Array.isArray(ld['@graph']) ? ld['@graph'] : [];
    const iosNode = graph.find(node => node['@id'] === 'https://waddlewars.io/#ios-game');
    assert.ok(iosNode && Array.isArray(iosNode['@type']) && iosNode['@type'].includes('VideoGame'), `${filename} missing #ios-game VideoGame schema`);
    const webNode = graph.find(node => node['@id'] === 'https://waddlewars.io/#game');
    assert.ok(webNode && Array.isArray(webNode['@type']) && webNode['@type'].includes('VideoGame'), `${filename} missing #game VideoGame schema`);
  }
});

test('play.waddlewars.io index.html serves crawlable metadata, overview HTML, accurate Content-Length, and -seo1 ETag', async () => {
  const godotShell = [
    '<!DOCTYPE html>',
    '<html lang="en">',
    '<head>',
    '<base href="/releases/web-20261222-812a77fc05d9/">',
    '<meta charset="utf-8">',
    '<title>Waddle Wars</title>',
    "<meta name='description' content='Old description'>",
    "<meta property='og:title' content='Waddle Wars'>",
    "<meta property='og:description' content='Old og description'>",
    "<meta property='og:type' content='website'>",
    "<meta property='og:url' content='https://play.waddlewars.io/'>",
    "<meta property='og:image' content='https://play.waddlewars.io/share.png'>",
    "<meta name='twitter:card' content='summary_large_image'>",
    '</head>',
    '<body data-shell="godot">',
    '<canvas id="canvas"></canvas>',
    '<div id="status"></div>',
    '<script>const note = "café";</script>',
    '</body>',
    '</html>',
  ].join('\n');

  const seenOptions = [];
  const env = {
    SITE: {
      get: async (key, options) => {
        seenOptions.push({ key, hasOnlyIf: Boolean(options?.onlyIf) });
        return {
          body: godotShell,
          text: async () => godotShell,
          size: Buffer.byteLength(godotShell, 'utf8'),
          httpEtag: '"raw-etag"',
        };
      },
    },
  };

  const getRes = await worker.fetch(new Request('https://play.waddlewars.io/'), env);
  assert.equal(getRes.status, 200);
  assert.equal(getRes.headers.get('Content-Type'), 'text/html; charset=utf-8');
  assert.equal(getRes.headers.get('Cache-Control'), 'no-store');
  assert.equal(getRes.headers.get('Link'), '<https://play.waddlewars.io/>; rel="canonical"');
  assert.equal(getRes.headers.get('etag'), '"raw-etag-seo1"');

  const html = await getRes.text();
  const expectedBytes = Buffer.byteLength(html, 'utf8');
  assert.equal(Number(getRes.headers.get('Content-Length')), expectedBytes);
  assert.ok(html.includes('<base href="/releases/web-20261222-812a77fc05d9/">'));
  assert.ok(html.includes('<body data-shell="godot">'));
  assert.ok(html.includes('<title>Play Waddle Wars Free in Browser | Penguin Avalanche Runner</title>'));
  assert.equal((html.match(/<meta\b[^>]*name\s*=\s*['"]description['"]/gi) || []).length, 1);
  assert.equal((html.match(/<meta\b[^>]*property\s*=\s*['"]og:title['"]/gi) || []).length, 1);
  assert.equal((html.match(/<link\b[^>]*rel\s*=\s*['"]canonical['"]/gi) || []).length, 1);
  assert.ok(html.includes('<link rel="canonical" href="https://play.waddlewars.io/">'));
  assert.ok(html.includes('<meta property="og:image" content="https://waddlewars.io/share.png">'));
  assert.ok(html.includes('<meta name="twitter:card" content="summary_large_image">'));
  assert.ok(html.includes('<meta name="twitter:image" content="https://waddlewars.io/share.png">'));
  assert.ok(!html.includes('\u2014'), 'Enriched HTML must not contain em-dashes');
  assert.ok(!html.toLowerCase().includes('blubberandbyte'), 'Enriched HTML must not mention blubberandbyte');

  const ldMatch = html.match(/<script type="application\/ld\+json">(.+?)<\/script>/s);
  assert.ok(ldMatch, 'Missing JSON-LD');
  const ld = JSON.parse(ldMatch[1]);
  const graph = ld['@graph'];
  assert.ok(graph.some(n => n['@type'] === 'Organization' && n.name === 'Ninja Consulting LLC'));
  assert.ok(graph.some(n => n['@type'] === 'WebSite' && n['@id'] === 'https://waddlewars.io/#website'));
  assert.ok(graph.some(n => n['@type'] === 'WebPage' && n['@id'] === 'https://play.waddlewars.io/#webpage'));
  assert.ok(graph.some(n => Array.isArray(n['@type']) && n['@type'].includes('VideoGame') && n['@type'].includes('WebApplication') && n.url === 'https://play.waddlewars.io/'));

  const bodyMatch = html.match(/<body[^>]*>([\s\S]*?)<\/body>/i);
  assert.ok(bodyMatch);
  const visibleText = bodyMatch[1]
    .replace(/<script[\s\S]*?<\/script>/gi, ' ')
    .replace(/<style[\s\S]*?<\/style>/gi, ' ')
    .replace(/<[^>]+>/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();
  assert.ok(visibleText.length > 300, `Expected >300 visible chars, got ${visibleText.length}`);
  for (const href of [
    'https://waddlewars.io/',
    'https://waddlewars.io/leaderboard.html',
    'https://waddlewars.io/daily-trail.html',
    'https://waddlewars.io/browser-penguin-runner.html',
    'https://waddlewars.io/native/privacy.html',
  ]) {
    assert.ok(html.includes(`href="${href}"`), `Missing absolute link ${href}`);
  }
  assert.ok(html.includes('#canvas{position:relative;z-index:1}'));
  assert.ok(html.includes('#status{z-index:2}'));
  assert.ok(html.includes('#ww-about{position:fixed;inset:0;z-index:0;pointer-events:none;'));

  const headRes = await worker.fetch(new Request('https://play.waddlewars.io/', { method: 'HEAD' }), env);
  assert.equal(headRes.status, 200);
  assert.equal(Number(headRes.headers.get('Content-Length')), expectedBytes);
  assert.equal(headRes.headers.get('etag'), '"raw-etag-seo1"');
  assert.equal(await headRes.text(), '');

  const staleRes = await worker.fetch(new Request('https://play.waddlewars.io/', {
    headers: { 'If-None-Match': '"raw-etag"' },
  }), env);
  assert.equal(staleRes.status, 200);
  assert.equal(staleRes.headers.get('etag'), '"raw-etag-seo1"');
  assert.ok((await staleRes.text()).includes('id="ww-about"'));

  const notModRes = await worker.fetch(new Request('https://play.waddlewars.io/', {
    headers: { 'If-None-Match': '"raw-etag-seo1"' },
  }), env);
  assert.equal(notModRes.status, 304);
  assert.equal(notModRes.headers.get('etag'), '"raw-etag-seo1"');
  assert.equal(notModRes.headers.get('Cache-Control'), 'no-store');
  assert.equal(notModRes.headers.get('Link'), '<https://play.waddlewars.io/>; rel="canonical"');
  assert.equal(await notModRes.text(), '');

  assert.ok(seenOptions.every(entry => entry.key === 'index.html' && entry.hasOnlyIf === false));
});

test('waddle-challenge route maps cleanly to web-challenge R2 keys', async () => {
  const seenKeys = [];
  const env = {
    SITE: {
      get: async (key) => {
        seenKeys.push(key);
        return { body: 'ok', httpEtag: '"challenge"' };
      },
    },
  };
  const htmlRes = await worker.fetch(new Request('https://waddlewars.io/waddle-challenge/index.html'), env);
  assert.equal(htmlRes.status, 200);
  assert.equal(htmlRes.headers.get('Link'), '<https://waddlewars.io/waddle-challenge/index.html>; rel="canonical"');
  const jsRes = await worker.fetch(new Request('https://waddlewars.io/waddle-challenge/challenge.js'), env);
  assert.equal(jsRes.status, 200);
  assert.deepEqual(seenKeys, ['web-challenge/index.html', 'web-challenge/challenge.js']);
});
