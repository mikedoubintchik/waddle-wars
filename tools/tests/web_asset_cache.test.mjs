import test from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import fs from 'node:fs';
const source=fs.readFileSync(new URL('../../web/asset_cache.js',import.meta.url),'utf8');
const origin='https://play.waddlewars.io', a='web-20261026-0123456789ab', b='web-20261027-0123456789ab', c='web-20261028-0123456789ab';
const url=id=>`${origin}/releases/${id}/index.pck`;
const response=(text='PACK',headers={})=>new Response(text,{headers:{'Content-Length':String(text.length),'Content-Type':'application/octet-stream',...headers}});
function harness({storage=new Map(),failure,fetcher,putter}={}){
 let calls=[];
 const caches={keys:async()=>[...storage.keys()],delete:async k=>storage.delete(k),open:async name=>{
  if(failure==='open')throw Error('denied');
  if(failure==='hang')return new Promise(()=>{});
  if(!storage.has(name))storage.set(name,new Map());const entries=storage.get(name);
  return {match:async k=>entries.get(k)?.clone(),delete:async k=>entries.delete(k),put:async(k,r)=>{if(putter)return putter(k,r,entries);if(failure==='quota')throw Error('quota');const bytes=await r.arrayBuffer();entries.set(k,new Response(bytes,{headers:r.headers}));}};
 }};
 const window={location:{origin},document:{baseURI:`${origin}/releases/${a}/`},caches,setTimeout,clearTimeout,fetch:async(...args)=>{calls.push(args);return fetcher?fetcher(...args):response();}};
 const context={window,URL,Headers,Response,ReadableStream,Set,console};vm.runInNewContext(source,context);
 return {window,calls,storage,api:window.WaddleAssetCache,context};
}
async function get(h,key=url(a),init){const r=await h.window.fetch(key,init);const text=await r.text();await h.api.settled();return text;}
test('cold then warm reuse exact bytes without network; relative URLs resolve release base',async()=>{
 const h=harness();assert.equal(await get(h,'index.pck'),'PACK');assert.equal(await get(h),'PACK');assert.equal(h.calls.length,1);assert.equal(h.api.snapshot().hits,1);
});
test('new page reuses persisted cache, new release never serves old bytes',async()=>{
 const storage=new Map();await get(harness({storage}));const next=harness({storage,fetcher:()=>response('NEW!')});assert.equal(await get(next),'PACK');assert.equal(next.calls.length,0);assert.equal(await get(next,url(b)),'NEW!');assert.equal(next.calls.length,1);
});
test('keep current plus one fallback; preserve unrelated player cache',async()=>{
 const h=harness();h.storage.set('player-save',new Map());for(const id of [a,b,c])await get(h,url(id));assert.equal(h.storage.size,3);assert.ok(h.storage.has('player-save'));assert.ok(!h.storage.has('ww-game-pack-v1-'+a));
});
test('API, cross-origin, query, unversioned, authorization, range and mutations bypass',async()=>{
 const h=harness();for(const [u,i] of [[origin+'/api/telemetry'],[origin+'/index.pck'],[url(a)+'?x=1'],[url(a).replace(origin,'https://other.test')],[url(a),{method:'POST'}],[url(a),{headers:{Authorization:'Bearer test'}}],[url(a),{headers:{Range:'bytes=0-3'}}],[url(a),{cache:'no-store'}],[url(a),{cache:'reload'}]])await get(h,u,i);
 assert.equal(h.storage.size,0);assert.equal(h.calls.length,9);
});
test('denied storage and quota preserve successful download',async()=>{
 for(const failure of ['open','quota']){const h=harness({failure});assert.equal(await get(h),'PACK');assert.ok(h.api.snapshot().failures>0);assert.equal(h.api.snapshot().writes,0);}
});
test('stalled storage lookup times out to network',async()=>{const h=harness({failure:'hang'});assert.equal(await get(h),'PACK');assert.equal(h.calls.length,1);});
test('HTTP errors, wrong MIME, missing size and compressed packs are never committed',async()=>{
 for(const factory of [()=>new Response('bad',{status:503}),()=>response('HTML',{'Content-Type':'text/html'}),()=>new Response('PACK'),()=>response('PACK',{'Content-Encoding':'gzip'})]){const h=harness({fetcher:factory});await get(h);assert.equal(h.api.snapshot().writes,0);}
});
test('truncated network body cannot commit cache; original remains caller responsibility',async()=>{
 const h=harness({fetcher:()=>response('BAD',{'Content-Length':'4'})});assert.equal(await get(h),'BAD');assert.equal(h.api.snapshot().writes,0);assert.equal(h.api.snapshot().failures,1);
});
test('invalid stored response evicted, network repairs entry',async()=>{
 const h=harness();await get(h);h.storage.get('ww-game-pack-v1-'+a).set(url(a),new Response('bad',{headers:{'Content-Type':'text/html'}}));assert.equal(await get(h),'PACK');assert.equal(h.calls.length,2);assert.equal(h.api.snapshot().writes,2);
});
test('network rejection propagates and cannot poison later load',async()=>{
 let fail=true;const h=harness({fetcher:()=>{if(fail)throw Error('offline');return response();}});await assert.rejects(get(h),/offline/);fail=false;assert.equal(await get(h),'PACK');
});
test('missing Cache API degrades to original fetch',async()=>{const h=harness();delete h.window.caches;assert.equal(await get(h),'PACK');assert.equal(h.storage.size,0);});
test('installation idempotent; does not nest wrappers',()=>{const h=harness(),f=h.window.fetch;vm.runInNewContext(source,h.context);assert.equal(h.window.fetch,f);});

test('non-consuming cache sink cannot buffer full pack or stall original',async()=>{
 let produced=0,cachedResponse;
 const chunkBytes=1024*1024,totalChunks=20;
 const h=harness({putter:async(k,r)=>{cachedResponse=r;return new Promise(()=>{});},fetcher:()=>new Response(new ReadableStream({pull(c){if(produced===totalChunks){c.close();return;}produced++;c.enqueue(new Uint8Array(chunkBytes));}}),{headers:{'Content-Length':String(chunkBytes*totalChunks),'Content-Type':'application/octet-stream'}})});
 const downloaded=await (await h.window.fetch(url(a))).arrayBuffer();await h.api.settled();
 assert.equal(downloaded.byteLength,chunkBytes*totalChunks);assert.equal(produced,totalChunks);
 assert.ok(h.api.snapshot().maxCacheQueuedBytes<=16*1024*1024);assert.equal(h.api.snapshot().maxCacheQueuedBytes,16*1024*1024);
 assert.equal(h.api.snapshot().pending,0);assert.equal(h.api.snapshot().writes,0);assert.equal(h.api.snapshot().failures,1);
 await assert.rejects(cachedResponse.arrayBuffer(),/Cache sink too slow/);
});
test('aborted init and Request signals preserve original fetch cancellation even with warm cache',async()=>{
 const h=harness({fetcher:(input,init)=>{const signal=init?.signal || input?.signal;if(signal?.aborted)throw signal.reason;return response();}});
 await get(h);const controller=new AbortController();controller.abort(new Error('cancelled'));
 await assert.rejects(h.window.fetch(url(a),{signal:controller.signal}),/cancelled/);
 await assert.rejects(h.window.fetch(new Request(url(a),{signal:controller.signal})),/cancelled/);
 assert.equal(h.api.snapshot().hits,0);assert.equal(h.calls.length,3);
});
test('caller cancellation stops source and rejects partial cache write',async()=>{
 let cancelled=false;
 const h=harness({fetcher:()=>new Response(new ReadableStream({pull(c){c.enqueue(new Uint8Array(4));},cancel(){cancelled=true;}}),{headers:{'Content-Length':'64','Content-Type':'application/octet-stream'}})});
 const r=await h.window.fetch(url(a)),reader=r.body.getReader();await reader.read();await reader.cancel('stop');await h.api.settled();
 assert.equal(cancelled,true);assert.equal(h.api.snapshot().writes,0);assert.equal(h.api.snapshot().pending,0);
});

test('synchronous Cache.put rejection cannot block successful main response',async()=>{
 const h=harness();h.window.caches.open=async()=>({match:async()=>undefined,put(){throw Error('quota');}});
 assert.equal(await get(h),'PACK');assert.equal(h.api.snapshot().pending,0);assert.equal(h.api.snapshot().writes,0);assert.equal(h.api.snapshot().failures,1);
});
test('caches versioned index.wasm with application/wasm MIME and bypasses wrong MIME',async()=>{
 const wasmUrl=`${origin}/releases/${a}/index.wasm`;
 const h=harness({fetcher:u=>String(u).endsWith('.wasm')?new Response('WASM',{headers:{'Content-Length':'4','Content-Type':'application/wasm'}}):response()});
 assert.equal(await get(h,wasmUrl),'WASM');
 assert.equal(await get(h,wasmUrl),'WASM');
 assert.equal(h.calls.length,1);assert.equal(h.api.snapshot().hits,1);assert.equal(h.api.snapshot().writes,1);
 const bad=harness({fetcher:()=>new Response('HTML',{headers:{'Content-Length':'4','Content-Type':'text/html'}})});
 await get(bad,wasmUrl);
 assert.equal(bad.api.snapshot().writes,0);
});
test('application/wasm permits up to 48 MiB cache lag while still bounding stalled sinks',async()=>{
 const wasmUrl=`${origin}/releases/${a}/index.wasm`,chunkBytes=1024*1024;
 let drainWasm;
 const okChunks=20;let okProduced=0;
 const ok=harness({putter:async(k,r)=>{await new Promise(res=>{drainWasm=res;});await r.arrayBuffer();},fetcher:()=>new Response(new ReadableStream({pull(c){if(okProduced===okChunks){drainWasm();c.close();return;}okProduced++;c.enqueue(new Uint8Array(chunkBytes));}}),{headers:{'Content-Length':String(chunkBytes*okChunks),'Content-Type':'application/wasm'}})});
 const okBuf=await (await ok.window.fetch(wasmUrl)).arrayBuffer();await ok.api.settled();
 assert.equal(okBuf.byteLength,chunkBytes*okChunks);
 assert.equal(ok.api.snapshot().writes,1);
 assert.equal(ok.api.snapshot().failures,0);

 let slowProduced=0,slowCached;
 const slowChunks=50;
 const slow=harness({putter:async(k,r)=>{slowCached=r;return new Promise(()=>{});},fetcher:()=>new Response(new ReadableStream({pull(c){if(slowProduced===slowChunks){c.close();return;}slowProduced++;c.enqueue(new Uint8Array(chunkBytes));}}),{headers:{'Content-Length':String(chunkBytes*slowChunks),'Content-Type':'application/wasm'}})});
 const slowBuf=await (await slow.window.fetch(wasmUrl)).arrayBuffer();await slow.api.settled();
 assert.equal(slowBuf.byteLength,chunkBytes*slowChunks);
 assert.equal(slow.api.snapshot().maxCacheQueuedBytes,48*1024*1024);
 assert.equal(slow.api.snapshot().writes,0);
 assert.equal(slow.api.snapshot().failures,1);
 await assert.rejects(slowCached.arrayBuffer(),/Cache sink too slow/);
});
test('caches edge-compressed index.wasm (zstd, no Content-Length) after magic-byte check and strips Content-Encoding',async()=>{
 const wasmUrl=`${origin}/releases/${a}/index.wasm`;
 const wasmBytes=new Uint8Array([0x00,0x61,0x73,0x6d,0x01,0x00,0x00,0x00]);
 const h=harness({fetcher:()=>new Response(wasmBytes,{headers:{'Content-Type':'application/wasm','Content-Encoding':'zstd'}})});
 const first=new Uint8Array(await (await h.window.fetch(wasmUrl)).arrayBuffer());await h.api.settled();
 assert.deepEqual(first,wasmBytes);
 assert.equal(h.api.snapshot().writes,1);
 assert.equal(h.api.snapshot().failures,0);
 const stored=h.storage.get('ww-game-pack-v1-'+a).get(wasmUrl);
 assert.equal(stored.headers.get('Content-Encoding'),null);
 assert.equal(stored.headers.get('Content-Length'),null);
 assert.equal(stored.headers.get('X-WW-Decoded-Cache'),'1');
 const second=new Uint8Array(await (await h.window.fetch(wasmUrl)).arrayBuffer());await h.api.settled();
 assert.deepEqual(second,wasmBytes);
 assert.equal(h.calls.length,1);
 assert.equal(h.api.snapshot().hits,1);

 // Corrupt non-WASM payload with zstd header must be rejected before cache commit
 const bad=harness({fetcher:()=>new Response(new Uint8Array([0x3c,0x68,0x74,0x6d]),{headers:{'Content-Type':'application/wasm','Content-Encoding':'zstd'}})});
 await (await bad.window.fetch(wasmUrl)).arrayBuffer();await bad.api.settled();
 assert.equal(bad.api.snapshot().writes,0);
 assert.equal(bad.api.snapshot().failures,1);
});
