// Static host for the web export, backed by R2.
import { handleFeedback } from './feedback.js';
import { handleNewsletter } from './newsletter.js';
import { runNewsletterDrip } from './newsletter_drip.js';
import { handleAnalytics, purgeExpiredAnalytics } from './analytics.js';
//
// Why not Cloudflare Pages: Pages rejects any file over 25 MiB and the Godot
// WASM blob is ~38 MiB. R2 has no such limit, so the build lives in a bucket
// and this Worker serves it with the headers the engine needs.
//
// Cross-origin isolation (COOP/COEP) is required for SharedArrayBuffer. This
// build is single-threaded so it runs without them, but sending them keeps
// the door open for a threaded export and costs nothing.

const CONTENT_TYPES = {
  html: 'text/html; charset=utf-8',
  css: 'text/css; charset=utf-8',
  js: 'text/javascript; charset=utf-8',
  wasm: 'application/wasm',
  png: 'image/png',
  ico: 'image/x-icon',
  json: 'application/json',
  xml: 'application/xml; charset=utf-8',
  pck: 'application/octet-stream',
  // Chrome will not treat a page as installable unless its manifest arrives
  // with this exact type, so the extension has to be known here as well as in
  // the upload script.
  webmanifest: 'application/manifest+json',
  webp: 'image/webp',
  avif: 'image/avif',
  svg: 'image/svg+xml',
  txt: 'text/plain; charset=utf-8',
};
const R2_KEY_MAX_BYTES = 1024;
const keyEncoder = new TextEncoder();
const APEX_ONLY_HTML_PATHS = new Set([
  '/oauth-privacy.html',
  '/leaderboard.html',
  '/daily-trail.html',
  '/waddle-challenge/index.html',
  '/offline-no-ads-runner.html',
  '/offline-flight-games.html',
  '/browser-penguin-runner.html',
  '/free-browser-arcade-runner.html',
  '/native/privacy.html',
  '/native/support.html',
  '/native/delete-data.html',
]);

// Release directories bind public game bytes to a unique build identity. Their
// assets may stay local across visits; the mutable entry document still selects
// the current release. Publication must never replace bytes at a release URL.
// Keep the allowlist narrow: no HTML, APIs, manifests with private metadata, or
// arbitrary nested paths inherit the long-lived game-asset policy.
function cacheControl(key) {
  if (/^shared\/outfits\/[0-9a-f]{64}\.webp$/.test(key)) {
    return 'public, max-age=31536000, immutable';
  }
  if (/^releases\/[A-Za-z0-9_-]+\/[A-Za-z0-9_.-]+\.(?:wasm|pck|js|css|png|webp|avif|ico|svg|webmanifest)$/.test(key)) {
    return 'public, max-age=31536000, immutable';
  }
  if (/^app-store-badge-[0-9a-f]{8}\.svg$/.test(key)) return 'public, max-age=31536000, immutable';
  if (/^oauth-feature(?:-720)?-[0-9a-f]{8}\.(?:avif|webp)$/.test(key)) return 'public, max-age=31536000, immutable';
  if (key.endsWith('.png')) return 'public, max-age=86400';
  // The entry document names the versioned pack URL, so holding a stale copy
  // of it pins the whole build. It is 15 KB; never cache it.
  if (key === 'index.html') return 'no-store';
  if (key === 'analytics.js') return 'public, max-age=300, stale-while-revalidate=3600';
  return 'public, max-age=0, must-revalidate';
}

function seoHeaders(headers, key) {
  if (key === 'index.html') headers.set('Link', '<https://play.waddlewars.io/>; rel="canonical"');
  if (key === 'leaderboard.html') headers.set('Link', '<https://waddlewars.io/leaderboard.html>; rel="canonical"');
  if (key === 'daily-trail.html') headers.set('Link', '<https://waddlewars.io/daily-trail.html>; rel="canonical"');
  if (key === 'web-challenge/index.html') headers.set('Link', '<https://waddlewars.io/waddle-challenge/index.html>; rel="canonical"');
  if (key === 'offline-no-ads-runner.html') headers.set('Link', '<https://waddlewars.io/offline-no-ads-runner.html>; rel="canonical"');
  if (key === 'offline-flight-games.html') headers.set('Link', '<https://waddlewars.io/offline-flight-games.html>; rel="canonical"');
  if (key === 'browser-penguin-runner.html') headers.set('Link', '<https://waddlewars.io/browser-penguin-runner.html>; rel="canonical"');
  if (key === 'free-browser-arcade-runner.html') headers.set('Link', '<https://waddlewars.io/free-browser-arcade-runner.html>; rel="canonical"');
  if (/^releases\/[a-zA-Z0-9_-]+\/index\.html$/.test(key)) headers.set('X-Robots-Tag', 'noindex');
}

const PLAY_PAGE_TITLE = 'Play Waddle Wars Free in Browser | Penguin Avalanche Runner';
const PLAY_PAGE_DESCRIPTION = 'Play Waddle Wars free in your browser with no download, sign-up, or ads. Steer across lanes, jump hazards, and compete on Daily Trail and global leaderboards.';
const PLAY_PAGE_URL = 'https://play.waddlewars.io/';
const PLAY_SHARE_IMAGE = 'https://waddlewars.io/share.png';
const PLAY_JSON_LD = JSON.stringify({
  '@context': 'https://schema.org',
  '@graph': [
    {
      '@type': 'Organization',
      '@id': 'https://waddlewars.io/#publisher',
      name: 'Ninja Consulting LLC',
      url: 'https://waddlewars.io/',
      logo: 'https://waddlewars.io/icon-512.png',
    },
    {
      '@type': 'WebSite',
      '@id': 'https://waddlewars.io/#website',
      name: 'Waddle Wars',
      url: 'https://waddlewars.io/',
      publisher: { '@id': 'https://waddlewars.io/#publisher' },
    },
    {
      '@type': 'WebPage',
      '@id': 'https://play.waddlewars.io/#webpage',
      url: PLAY_PAGE_URL,
      name: PLAY_PAGE_TITLE,
      description: PLAY_PAGE_DESCRIPTION,
      isPartOf: { '@id': 'https://waddlewars.io/#website' },
      about: { '@id': 'https://waddlewars.io/#game' },
    },
    {
      '@type': ['VideoGame', 'WebApplication'],
      '@id': 'https://waddlewars.io/#game',
      name: 'Waddle Wars',
      description: PLAY_PAGE_DESCRIPTION,
      url: PLAY_PAGE_URL,
      image: PLAY_SHARE_IMAGE,
      applicationCategory: 'GameApplication',
      genre: ['Endless Runner', 'Arcade'],
      operatingSystem: 'Web browser, iOS, Android',
      gamePlatform: ['Web browser', 'iOS', 'Android'],
      offers: {
        '@type': 'Offer',
        price: '0',
        priceCurrency: 'USD',
        availability: 'https://schema.org/InStock',
      },
      publisher: { '@id': 'https://waddlewars.io/#publisher' },
    },
  ],
});
const PLAY_HEAD_INJECTION = [
  `<meta name="description" content="${PLAY_PAGE_DESCRIPTION}">`,
  `<link rel="canonical" href="${PLAY_PAGE_URL}">`,
  '<meta property="og:type" content="website">',
  '<meta property="og:site_name" content="Waddle Wars">',
  `<meta property="og:title" content="${PLAY_PAGE_TITLE}">`,
  `<meta property="og:description" content="${PLAY_PAGE_DESCRIPTION}">`,
  `<meta property="og:url" content="${PLAY_PAGE_URL}">`,
  `<meta property="og:image" content="${PLAY_SHARE_IMAGE}">`,
  '<meta name="twitter:card" content="summary_large_image">',
  `<meta name="twitter:title" content="${PLAY_PAGE_TITLE}">`,
  `<meta name="twitter:description" content="${PLAY_PAGE_DESCRIPTION}">`,
  `<meta name="twitter:image" content="${PLAY_SHARE_IMAGE}">`,
  `<script type="application/ld+json">${PLAY_JSON_LD}</script>`,
  '<style>#canvas{position:relative;z-index:1}#status{z-index:2}#ww-about{position:fixed;inset:0;z-index:0;pointer-events:none;overflow:hidden;background:#0d1729;color:#c4d7e6;padding:24px;font-family:system-ui,-apple-system,sans-serif;line-height:1.5;font-size:15px;box-sizing:border-box}#ww-about a{color:#7fd4ff;pointer-events:none}</style>',
].join('\n');
const PLAY_BODY_INJECTION = [
  '<main id="ww-about">',
  '<h1>Waddle Wars: Free Browser Penguin Runner</h1>',
  '<p>Outrun the avalanche right in your browser with no download, sign-up, or ads. Play Waddle Wars instantly on Chromebook, desktop, or mobile. Jump rocks, slide under branches, grab fish, and chase high scores across Waddle Run, the daily seeded Daily Trail, and Time Trials. Use arrow keys or WASD on keyboard, swipe on touch screens, or plug in a gamepad to steer across lanes and beat global leaderboard times.</p>',
  '<nav aria-label="Waddle Wars links"><a href="https://waddlewars.io/">Home</a> | <a href="https://waddlewars.io/leaderboard.html">Leaderboard</a> | <a href="https://waddlewars.io/daily-trail.html">Daily Trail</a> | <a href="https://waddlewars.io/browser-penguin-runner.html">Browser Guide</a> | <a href="https://waddlewars.io/native/privacy.html">Privacy</a></nav>',
  '</main>',
].join('\n');

function enrichPlayIndexHtml(rawHtml) {
  if (typeof rawHtml !== 'string' || !rawHtml.includes('</head>') || !rawHtml.includes('</body>')) {
    return rawHtml;
  }
  if (rawHtml.includes('id="ww-about"')) return rawHtml;
  const headCloseIdx = rawHtml.indexOf('</head>');
  let head = rawHtml.slice(0, headCloseIdx);
  let rest = rawHtml.slice(headCloseIdx);
  head = head
    .replace(/<title>\s*Waddle Wars\s*<\/title>/i, () => `<title>${PLAY_PAGE_TITLE}</title>`)
    .replace(/<meta\b[^>]*\bname\s*=\s*['"]description['"][^>]*>\s*/gi, '')
    .replace(/<meta\b[^>]*\bproperty\s*=\s*['"]og:(?:type|site_name|title|description|url|image)['"][^>]*>\s*/gi, '')
    .replace(/<meta\b[^>]*\bname\s*=\s*['"]twitter:(?:card|title|description|image)['"][^>]*>\s*/gi, '')
    .replace(/<link\b[^>]*\brel\s*=\s*['"]canonical['"][^>]*>\s*/gi, '');
  const bodyMatch = /<body[^>]*>/i.exec(rest);
  if (!bodyMatch) return rawHtml;
  const bodyInsertIdx = bodyMatch.index + bodyMatch[0].length;
  rest = rest.slice(0, bodyInsertIdx) + '\n' + PLAY_BODY_INJECTION + rest.slice(bodyInsertIdx);
  return `${head}${PLAY_HEAD_INJECTION}\n${rest}`;
}

function withSeoEtag(httpEtag) {
  if (typeof httpEtag !== 'string' || !httpEtag) return httpEtag;
  return httpEtag.endsWith('"') ? `${httpEtag.slice(0, -1)}-seo1"` : `${httpEtag}-seo1`;
}

function ifNoneMatchHits(headerValue, etag) {
  if (!headerValue || !etag) return false;
  const stripWeak = (value) => value.trim().replace(/^W\//i, '');
  const target = stripWeak(etag);
  return headerValue.split(',').some((candidate) => {
    const token = candidate.trim();
    return token === '*' || stripWeak(token) === target;
  });
}

async function readStaticObject(bucket, operation, key, options) {
  const started = Date.now();
  try {
    return await bucket.get(key, options);
  } catch (error) {
    const match = typeof error?.message === 'string' && /^R2 GET failed: \((\d{5})\)(?:\s|$)/.exec(error.message);
    console.error('web: storage_read_failed', {
      operation,
      elapsed_ms: Math.max(0, Date.now() - started),
      error_kind: match ? 'provider_error' : 'unclassified',
      provider_code: match ? Number(match[1]) : null,
    });
    // Preserve Cloudflare's exception signal and original stack.
    throw error;
  }
}

// A release pack can exceed Wrangler's per-object upload limit. Immutable
// parts are joined as a stream at the origin; the browser receives the exact
// original PCK, with no extra client allocation or change to Godot's loader.
async function splitPack(request, env, key) {
  if (!/^releases\/[a-zA-Z0-9_-]+\/index\.pck$/.test(key)) return null;
  const manifest = await readStaticObject(env.SITE, 'pack_manifest', `${key}.parts.json`, { onlyIf: request.headers });
  if (manifest === null) return null;
  const headers = new Headers({
    'Content-Type': 'application/octet-stream',
    'Cache-Control': cacheControl(key),
    'Cross-Origin-Opener-Policy': 'same-origin',
    'Cross-Origin-Embedder-Policy': 'require-corp',
    'Cross-Origin-Resource-Policy': 'cross-origin',
    etag: manifest.httpEtag,
  });
  if (!manifest.body) return new Response(null, { status: 304, headers });
  if (manifest.size > 8192) return new Response('Invalid pack manifest', { status: 502 });
  let spec;
  try { spec = await new Response(manifest.body).json(); }
  catch { return new Response('Invalid pack manifest', { status: 502 }); }
  if (!spec || typeof spec !== 'object' || spec.version !== 1 || !Array.isArray(spec.parts) || spec.parts.length < 1 || spec.parts.length > 16
      || !Number.isSafeInteger(spec.bytes) || spec.bytes < 1
      || !/^[0-9a-f]{64}$/.test(spec.sha256 || '')
      || spec.parts.some((p, i) => !p || p.key !== `${key}.part${i}` || !Number.isSafeInteger(p.bytes)
          || p.bytes < 1 || p.bytes > 100 * 1024 * 1024)
      || spec.parts.reduce((sum, p) => sum + p.bytes, 0) !== spec.bytes) {
    return new Response('Invalid pack manifest', { status: 502 });
  }
  headers.set('Content-Length', String(spec.bytes));
  if (request.method === 'HEAD') return new Response(null, { headers });
  let index = 0, reader = null, remaining = 0, cancelled = false, cancelReason;
  let nextPartPromise = null;
  const startNextPart = () => {
    if (nextPartPromise === null && !cancelled && index < spec.parts.length) {
      nextPartPromise = readStaticObject(env.SITE, 'pack_part', spec.parts[index].key);
    }
  };
  const body = new ReadableStream({
    async pull(controller) {
      try {
        while (true) {
          if (reader === null) {
            if (index === spec.parts.length) { controller.close(); return; }
            const part = spec.parts[index++];
            const pending = nextPartPromise || readStaticObject(env.SITE, 'pack_part', part.key);
            nextPartPromise = null;
            const object = await pending;
            if (cancelled) { if (object?.body) await object.body.cancel(cancelReason); return; }
            if (!object?.body || object.size !== part.bytes) throw new Error('Incomplete release pack');
            reader = object.body.getReader(); remaining = part.bytes;
            startNextPart();
          }
          const next = await reader.read();
          if (cancelled) return;
          if (next.done) {
            reader.releaseLock(); reader = null;
            if (remaining !== 0) throw new Error('Truncated release pack');
            continue;
          }
          remaining -= next.value.byteLength;
          if (remaining < 0) throw new Error('Oversized release pack part');
          controller.enqueue(next.value);
          return;
        }
      } catch (error) {
        if (nextPartPromise) {
          const inflight = nextPartPromise;
          nextPartPromise = null;
          inflight.then((obj) => obj?.body?.cancel?.()).catch(() => {});
        }
        if (reader) await reader.cancel().catch(() => {});
        if (!cancelled) controller.error(error);
      }
    },
    async cancel(reason) {
      cancelled = true; cancelReason = reason;
      if (nextPartPromise) {
        const inflight = nextPartPromise;
        nextPartPromise = null;
        await inflight.then((obj) => obj?.body?.cancel?.(reason)).catch(() => {});
      }
      if (reader) await reader.cancel(reason);
    },
  });
  // Workers derives Content-Length from the stream type. Preserve accurate
  // download progress without buffering the pack in memory.
  const output = typeof FixedLengthStream === 'function'
    ? body.pipeThrough(new FixedLengthStream(spec.bytes)) : body;
  return new Response(output, { headers });
}

export default {
  async scheduled(event, env) {
    if (event.cron === "0 12 * * *") {
      await purgeExpiredAnalytics(env);
      try {
        await runNewsletterDrip(env);
      } catch {
        console.error('newsletter: drip_run_failed');
      }
      return;
    }
    // One small probe every five minutes checks both delivery and the public
    // leaderboard's database query. Use a service binding: global fetch to the
    // same-account workers.dev hostname fails at the edge with error 1042.
    // Alert rules watch these fixed error codes.
    try {
      const [home, game] = await Promise.all([
        env.SITE.head('oauth-home.html'), env.SITE.head('index.html'),
      ]);
      if (!home || !game) console.error('monitor: web_entries_unavailable');
    } catch { console.error('monitor: web_r2_unavailable'); }
    if (!env.LEADERBOARD) {
      console.error('monitor: leaderboard_unavailable', { reason: 'binding_missing' });
      return;
    }
    try {
      const response = await env.LEADERBOARD.fetch('https://waddle-wars-leaderboard.ninjaconsultingllc.workers.dev/api/leaderboard?mode=runner&course=runner&limit=1', {
        headers: { 'User-Agent': 'WaddleWarsHealth/1' },
        signal: AbortSignal.timeout(8000),
      });
      if (!response.ok) {
        console.error('monitor: leaderboard_unavailable', { reason: 'http_status', status: response.status });
        await response.body?.cancel();
      } else {
        let body;
        try { body = await response.json(); }
        catch {
          console.error('monitor: leaderboard_unavailable', { reason: 'invalid_json' });
          return;
        }
        if (!Array.isArray(body?.entries)) {
          console.error('monitor: leaderboard_unavailable', { reason: 'invalid_entries' });
        }
      }
    } catch { console.error('monitor: leaderboard_unavailable', { reason: 'fetch_failed' }); }
  },
  async fetch(request, env, ctx) {
    const url = new URL(request.url);
    if (url.hostname === 'www.waddlewars.io') {
      url.hostname = 'waddlewars.io';
      return Response.redirect(url.toString(), 308);
    }
    if (url.hostname === 'waddlewars.io' || url.hostname === 'play.waddlewars.io') {
      if (url.pathname === '/leaderboard') {
        return Response.redirect(`https://waddlewars.io/leaderboard.html${url.search}`, 308);
      }
      if (url.pathname === '/daily-trail') {
        return Response.redirect(`https://waddlewars.io/daily-trail.html${url.search}`, 308);
      }
      if (url.pathname === '/waddle-challenge' || url.pathname === '/waddle-challenge/') {
        return Response.redirect(`https://waddlewars.io/waddle-challenge/index.html${url.search}`, 308);
      }
    }
    if (url.hostname === 'waddlewars.io') {
      if (url.pathname === '/oauth-home.html') {
        return Response.redirect(`https://waddlewars.io/${url.search}`, 308);
      }
      if (url.pathname === '/index.html') {
        return Response.redirect(`https://play.waddlewars.io/${url.search}`, 308);
      }
    } else if (url.hostname === 'play.waddlewars.io') {
      if (url.pathname === '/index.html') {
        return Response.redirect(`https://play.waddlewars.io/${url.search}`, 308);
      }
      if (url.pathname === '/oauth-home.html') {
        return Response.redirect(`https://waddlewars.io/${url.search}`, 308);
      }
      if (APEX_ONLY_HTML_PATHS.has(url.pathname)) {
        return Response.redirect(`https://waddlewars.io${url.pathname}${url.search}`, 308);
      }
    }
    if (url.pathname === '/api/feedback') {
      if (url.hostname !== 'waddlewars.io') return new Response('Not found', { status: 404 });
      return handleFeedback(request, env);
    }
    if (url.pathname.startsWith('/api/newsletter/')) {
      if (url.hostname !== 'waddlewars.io') return new Response('Not found', { status: 404 });
      return handleNewsletter(request, env);
    }
    if (url.pathname === '/api/analytics') {
      if (url.hostname !== 'waddlewars.io') return new Response('Not found', { status: 404 });
      // Legacy unconsented counters are retired, never mixed into v1 data.
      return new Response(null, { status: 410, headers: { 'Cache-Control': 'no-store' } });
    }
    if (url.pathname === '/api/telemetry') {
      if (url.hostname !== 'waddlewars.io') return new Response('Not found', { status: 404 });
      return handleAnalytics(request, env);
    }
    if (url.pathname === '/api/health') {
      if (request.method !== 'GET' && request.method !== 'HEAD') return new Response(null, { status: 405 });
      try {
        const [home, game] = await Promise.all([
          env.SITE.head('oauth-home.html'), env.SITE.head('index.html'),
        ]);
        if (!home || !game) throw new Error('missing entry document');
        return new Response(request.method === 'HEAD' ? null : '{"ok":true}', {
          headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' },
        });
      } catch {
        console.error('web health check failed: R2 entry document unavailable');
        return new Response(request.method === 'HEAD' ? null : '{"ok":false}', {
          status: 503, headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' },
        });
      }
    }
    let key;
    try {
      key = decodeURIComponent(url.pathname.replace(/^\/+/, ''));
    } catch {
      return new Response('Invalid path encoding', { status: 400 });
    }
    // The new apex is a readable public home for visitors and OAuth review.
    // The game remains at play.waddlewars.io and the legacy hostname.
    if (key === '' && url.hostname === 'waddlewars.io') {
      key = 'oauth-home.html';
    } else if (key === '' || key.endsWith('/')) {
      key += 'index.html';
    }
    if (key.startsWith('waddle-challenge/')) {
      key = `web-challenge/${key.slice('waddle-challenge/'.length)}`;
    }
    if (keyEncoder.encode(key).byteLength > R2_KEY_MAX_BYTES) {
      return new Response('Path too long', { status: 414 });
    }

    // Answer the conditional request without a body when the client already
    // holds this exact object. This is what makes must-revalidate cheap: a
    // reload costs one small round trip instead of the whole WASM + pck.
    const cachePolicy = cacheControl(key);
    const cacheableEdge = (request.method === 'GET' || request.method === 'HEAD')
      && cachePolicy.includes('immutable')
      && !request.headers.has('Range')
      && !request.headers.has('If-None-Match');
    const edgeCache = cacheableEdge && typeof caches !== 'undefined' && caches?.default ? caches.default : null;
    if (edgeCache) {
      const cached = await edgeCache.match(request);
      if (cached) return cached;
    }
    const isPlayIndex = key === 'index.html' && (request.method === 'GET' || request.method === 'HEAD');
    const object = await readStaticObject(
      env.SITE,
      'asset',
      key,
      isPlayIndex ? undefined : { onlyIf: request.headers },
    );
    if (object === null) {
      const pack = await splitPack(request, env, key);
      if (pack) return pack;
      return new Response('Not found', { status: 404 });
    }
    const ext0 = key.split('.').pop().toLowerCase();
    if (!('body' in object) || object.body === undefined) {
      const notModified = new Headers();
      notModified.set('Cache-Control', cachePolicy);
      notModified.set('Cross-Origin-Opener-Policy', 'same-origin');
      notModified.set('Cross-Origin-Embedder-Policy', 'require-corp');
      notModified.set('Cross-Origin-Resource-Policy', 'cross-origin');
      seoHeaders(notModified, key);
      notModified.set('etag', object.httpEtag);
      return new Response(null, { status: 304, headers: notModified });
    }

    const ext = ext0;
    const headers = new Headers();
    headers.set('Content-Type', CONTENT_TYPES[ext] || 'application/octet-stream');
    headers.set('Cache-Control', cachePolicy);
    headers.set('Cross-Origin-Opener-Policy', 'same-origin');
    headers.set('Cross-Origin-Embedder-Policy', 'require-corp');
    headers.set('Cross-Origin-Resource-Policy', 'cross-origin');
    seoHeaders(headers, key);
    if (isPlayIndex) {
      const rawHtml = typeof object.text === 'function'
        ? await object.text()
        : await new Response(object.body).text();
      const enriched = enrichPlayIndexHtml(rawHtml);
      const wasEnriched = enriched !== rawHtml;
      const effectiveEtag = wasEnriched ? withSeoEtag(object.httpEtag) : object.httpEtag;
      if (effectiveEtag) headers.set('etag', effectiveEtag);
      if (ifNoneMatchHits(request.headers.get('If-None-Match'), effectiveEtag)) {
        return new Response(null, { status: 304, headers });
      }
      const bytes = keyEncoder.encode(enriched);
      headers.set('Content-Length', String(bytes.byteLength));
      return new Response(request.method === 'HEAD' ? null : bytes, { headers });
    }
    headers.set('etag', object.httpEtag);
    if (typeof object.size === 'number' && Number.isSafeInteger(object.size) && object.size >= 0) {
      headers.set('Content-Length', String(object.size));
    }
    const response = new Response(object.body, { headers });
    if (edgeCache && request.method === 'GET' && typeof object.size === 'number' && object.size <= 50 * 1024 * 1024) {
      const putPromise = edgeCache.put(request, response.clone()).catch(() => {});
      if (ctx && typeof ctx.waitUntil === 'function') ctx.waitUntil(putPromise);
    }
    return response;
  },
};
