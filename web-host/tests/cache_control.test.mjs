import test from 'node:test';
import assert from 'node:assert/strict';
import worker from '../src/worker.js';

function makeEnv(objects) {
  return {
    SITE: {
      async get(key) {
        if (!objects.has(key)) return null;
        const body = objects.get(key);
        return {
          body,
          size: body.byteLength,
          httpEtag: `"etag-${key}"`,
          text: async () => new TextDecoder().decode(body),
        };
      },
    },
  };
}

test('content-addressed shared outfits get immutable 1-year caching and isolation headers', async () => {
  const hash = 'a'.repeat(64);
  const key = `shared/outfits/${hash}.webp`;
  const env = makeEnv(new Map([[key, new Uint8Array([1, 2, 3])]]));
  const res = await worker.fetch(new Request(`https://play.waddlewars.io/${key}`), env);
  assert.equal(res.status, 200);
  assert.equal(res.headers.get('Content-Type'), 'image/webp');
  assert.equal(res.headers.get('Cache-Control'), 'public, max-age=31536000, immutable');
  assert.equal(res.headers.get('Cross-Origin-Opener-Policy'), 'same-origin');
  assert.equal(res.headers.get('Cross-Origin-Embedder-Policy'), 'require-corp');
  assert.equal(res.headers.get('Cross-Origin-Resource-Policy'), 'cross-origin');
});

test('non-matching shared paths do not inherit immutable caching', async () => {
  const badKeys = [
    `shared/outfits/${'A'.repeat(64)}.webp`,
    `shared/outfits/${'a'.repeat(63)}.webp`,
    `shared/outfits/${'a'.repeat(65)}.webp`,
    `shared/outfits/${'a'.repeat(64)}.html`,
    `shared/outfits/${'a'.repeat(64)}.json`,
    `shared/outfits/nested/${'a'.repeat(64)}.webp`,
    `shared/other/${'a'.repeat(64)}.webp`,
  ];
  const env = makeEnv(new Map(badKeys.map((k) => [k, new Uint8Array([1])])));
  for (const key of badKeys) {
    const res = await worker.fetch(new Request(`https://play.waddlewars.io/${key}`), env);
    assert.equal(res.status, 200, key);
    assert.equal(res.headers.get('Cache-Control'), 'public, max-age=0, must-revalidate', key);
  }
});

test('existing release assets and root index cache policies remain unchanged', async () => {
  const relKey = 'releases/web-20261230-abc123/index.wasm';
  const env = makeEnv(new Map([
    [relKey, new Uint8Array([0, 97, 115, 109])],
    ['index.html', new TextEncoder().encode('<html><head><title>Waddle Wars</title></head><body></body></html>')],
  ]));
  const relRes = await worker.fetch(new Request(`https://play.waddlewars.io/${relKey}`), env);
  assert.equal(relRes.status, 200);
  assert.equal(relRes.headers.get('Cache-Control'), 'public, max-age=31536000, immutable');
  const rootRes = await worker.fetch(new Request('https://play.waddlewars.io/'), env);
  assert.equal(rootRes.status, 200);
  assert.equal(rootRes.headers.get('Cache-Control'), 'no-store');
});
