/* Public immutable Godot packs only. Saves, APIs and unversioned URLs never enter here. */
(function (root) {
  'use strict';
  if (!root || root.WaddleAssetCache || !root.fetch) return;
  var original = root.fetch.bind(root), prefix = 'ww-game-pack-v1-';
  var maxBytes = 300 * 1024 * 1024, maxCacheLag = 16 * 1024 * 1024, pending = new Set();
  var stats = {hits:0, misses:0, writes:0, failures:0, maxCacheQueuedBytes:0};
  function bounded(promise) {
    return new Promise(function (resolve, reject) {
      var timer = root.setTimeout(function () { reject(new Error('Cache lookup timeout')); }, 1000);
      Promise.resolve(promise).then(function (value) { root.clearTimeout(timer); resolve(value); }, function (error) { root.clearTimeout(timer); reject(error); });
    });
  }
  function identify(input, init) {
    try {
      var request = typeof input === 'string' || input instanceof URL ? null : input;
      var url = new URL(request ? request.url : String(input), root.document.baseURI);
      var method = (init && init.method) || (request && request.method) || 'GET';
      var headers = new Headers((init && init.headers) || (request && request.headers) || undefined);
      var mode = (init && init.cache) || (request && request.cache);
      // Preserve native fetch cancellation, including an already-aborted signal.
      if ((init && init.signal) || (request && request.signal)) return null;
      var match = url.pathname.match(/^\/releases\/(web-[0-9]{8}-[a-f0-9]{12})\/index\.(pck|wasm)$/);
      if (url.origin !== root.location.origin || !match || url.search || url.hash || url.username || url.password || method !== 'GET' || headers.has('range') || headers.has('authorization') || mode === 'no-store' || mode === 'reload') return null;
      return {url:url.href, name:prefix + match[1], mime:match[2] === 'wasm' ? 'application/wasm' : 'application/octet-stream'};
    } catch (_) { return null; }
  }
  function length(response) {
    var value = Number(response.headers.get('Content-Length'));
    return Number.isSafeInteger(value) && value > 0 && value <= maxBytes ? value : 0;
  }
  function valid(response, expectedMime, forWrite) {
    if (!response || response.status !== 200 || response.redirected) return false;
    var mime = (response.headers.get('Content-Type') || '').split(';')[0].trim();
    if (mime !== (expectedMime || 'application/octet-stream')) return false;
    var enc = (response.headers.get('Content-Encoding') || '').trim();
    if (!enc) {
      return length(response) > 0 || (!forWrite && response.headers.get('X-WW-Decoded-Cache') === '1');
    }
    // Cloudflare edge-compresses application/wasm with zstd/br/gzip and omits
    // Content-Length. Allow caching the decoded WASM stream after validating magic bytes.
    return Boolean(forWrite && expectedMime === 'application/wasm' && /^(zstd|br|gzip)$/i.test(enc));
  }
  function remember(cache, key, response) {
    var enc = (response.headers.get('Content-Encoding') || '').trim();
    var expected = enc ? 0 : length(response), count = 0, active = true, cacheController;
    var storeHeaders = new Headers(response.headers);
    if (enc) {
      storeHeaders.delete('Content-Encoding');
      storeHeaders.delete('Content-Length');
      storeHeaders.set('X-WW-Decoded-Cache', '1');
    }
    var checkMagic = expected === 0 && key.mime === 'application/wasm';
    var magicBytes = [0x00, 0x61, 0x73, 0x6d], magicSeen = 0;
    var lagLimit = key.mime === 'application/wasm' ? 48 * 1024 * 1024 : maxCacheLag;
    var reader = response.body.getReader(), failWrite;
    var aborted = new Promise(function (_, reject) { failWrite = reject; });
    function stopCache(error) {
      if (!active) return;
      active = false;
      cacheController.error(error);
      failWrite(error);
    }
    // Do not use Response.clone(): its tee can buffer a whole 187 MB pack when
    // disk is slower than the game. Keep 16 MiB cap for PCK and 48 MiB for WASM.
    var cacheBody = new ReadableStream({
      start:function (controller) { cacheController = controller; },
      cancel:function (reason) { stopCache(reason || new Error('Cache consumer cancelled')); }
    }, {highWaterMark:lagLimit, size:function (chunk) { return chunk.byteLength; }});
    var body = new ReadableStream({
      async pull(controller) {
        try {
          var next = await reader.read();
          if (next.done) {
            if (active) {
              if (expected > 0 ? count !== expected : (count === 0 || (checkMagic && magicSeen < 4))) {
                stopCache(new Error('Truncated game pack'));
              } else { active = false; cacheController.close(); }
            }
            reader.releaseLock();
            controller.close();
            return;
          }
          count += next.value.byteLength;
          if (active) {
            if (checkMagic && magicSeen < 4) {
              for (var i = 0; i < next.value.byteLength && magicSeen < 4; i++, magicSeen++) {
                if (next.value[i] !== magicBytes[magicSeen]) {
                  stopCache(new Error('Invalid wasm header'));
                  break;
                }
              }
            }
            if (!active) { /* aborted above */ }
            else if (count > (expected > 0 ? expected : maxBytes)) stopCache(new Error('Oversized game pack'));
            else if (cacheController.desiredSize < next.value.byteLength) stopCache(new Error('Cache sink too slow'));
            else {
              cacheController.enqueue(next.value);
              stats.maxCacheQueuedBytes = Math.max(stats.maxCacheQueuedBytes, lagLimit - cacheController.desiredSize);
            }
          }
          controller.enqueue(next.value);
        } catch (error) {
          stopCache(error);
          controller.error(error);
        }
      },
      cancel:function (reason) {
        stopCache(reason || new Error('Download cancelled'));
        return reader.cancel(reason);
      }
    }, {highWaterMark:0});
    var work = Promise.race([
      Promise.resolve().then(function () { return cache.put(key.url, new Response(cacheBody, {status:200, headers:storeHeaders})); }),
      aborted
    ]).then(async function () {
      stats.writes++;
      // Keep this release plus one fallback. Never touch unrelated origin caches.
      var names = (await root.caches.keys()).filter(function (name) { return name.startsWith(prefix) && name !== key.name; });
      await Promise.all(names.slice(0, -1).map(function (name) { return root.caches.delete(name); }));
    }).catch(function (error) { stopCache(error); stats.failures++; });
    pending.add(work);
    work.then(function () { pending.delete(work); });
    return new Response(body, {status:response.status, statusText:response.statusText, headers:response.headers});
  }
  root.fetch = async function (input, init) {
    var key = identify(input, init), cache = null;
    if (!key || !root.caches || typeof ReadableStream === 'undefined') return original(input, init);
    try {
      var lookup = await bounded((async function () {
        var opened = await root.caches.open(key.name);
        return { cache: opened, hit: await opened.match(key.url) };
      })());
      cache = lookup.cache;
      if (valid(lookup.hit, key.mime, false)) { stats.hits++; return lookup.hit; }
      if (lookup.hit) await bounded(cache.delete(key.url));
    } catch (_) { stats.failures++; cache = null; }
    stats.misses++;
    var response = await original(input, init); // Preserve real network errors; never fake success.
    if (cache && valid(response, key.mime, true)) {
      return remember(cache, key, response);
    }
    return response;
  };
  root.WaddleAssetCache = {
    snapshot:function () { return Object.assign({pending:pending.size}, stats); },
    settled:function () { return Promise.all(Array.from(pending)); }
  };
})(typeof window === 'undefined' ? null : window);
