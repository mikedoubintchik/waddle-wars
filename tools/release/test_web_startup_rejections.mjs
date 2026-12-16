/* Drive the generated loader's real startGame entry point with synthetic I/O. */
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const input = readFileSync(process.argv[2], 'utf8');
const start = input.indexOf('\nconst Features =');
assert.ok(input.startsWith('var Godot=') && start > 0, 'Expected generated Emscripten runtime and loader');
const loader = input.slice(start);

function openLoader(scenario) {
  const requests = { wasm: 0, pack: 0 };
  const wasmCalls = { streaming: 0, buffered: 0 };
  let engineCalls = 0;
  let copiedPack;
  class Canvas { tabIndex = 0; }
  const context = {
    window: {}, document: { getElementsByTagName: () => [new Canvas()] },
    HTMLCanvasElement: Canvas, navigator: { language: 'en-US' },
    console, Response, ReadableStream, ArrayBuffer, performance,
    requestAnimationFrame() {},
    setTimeout(callback) { setImmediate(callback); },
    async fetch(path) {
      if (path.endsWith('.wasm')) {
        requests.wasm++;
        if (scenario === 'fetch-fails') throw new TypeError('synthetic network failure');
        if ((['wasm-interrupted', 'wasm-no-stream-interrupted'].includes(scenario) && requests.wasm === 1) ||
            scenario === 'wasm-recovery-fails') {
          let started = false;
          return new Response(new ReadableStream({
            pull(controller) {
              if (started) controller.error(new TypeError('synthetic interrupted WASM response'));
              else {
                started = true;
                controller.enqueue(Uint8Array.of(9));
              }
            },
          }));
        }
        return new Response(Uint8Array.of(1, 2, 3));
      }
      assert.match(path, /\.pck$/);
      requests.pack++;
      if (scenario === 'pack-interrupted' && requests.pack === 1) {
        let started = false;
        return new Response(new ReadableStream({
          pull(controller) {
            if (!started) {
              started = true;
              controller.enqueue(Uint8Array.of(9));
            } else {
              controller.error(new TypeError('synthetic interrupted response'));
            }
          },
        }));
      }
      return new Response(Uint8Array.of(4, 5, 6));
    },
    WebAssembly: {
      instantiateStreaming: ['wasm-fallback-fails', 'wasm-no-stream-interrupted'].includes(scenario)
          ? undefined : async (response) => {
        wasmCalls.streaming++;
        if (scenario === 'wasm-streaming-unsupported') throw new TypeError('synthetic unsupported streaming');
        await (await response).arrayBuffer();
        if (scenario === 'wasm-fails') throw new WebAssembly.CompileError('synthetic compile failure');
        if (scenario === 'wasm-streaming-typeerror') throw new TypeError('synthetic streaming rejection');
        return { instance: {}, module: {} };
      },
      async instantiate(buffer) {
        wasmCalls.buffered++;
        assert.deepEqual([...new Uint8Array(buffer)], [1, 2, 3]);
        if (scenario === 'wasm-fallback-fails') throw new WebAssembly.CompileError('synthetic fallback failure');
        return { instance: {}, module: {} };
      },
    },
    Godot(settings) {
      return new Promise(resolve => {
        settings.instantiateWasm({}, () => resolve({
          async initFS() {
            if (scenario === 'init-fs-fails') throw new Error('synthetic filesystem failure');
          },
          initConfig() {},
          copyToFS(_path, buffer) { copiedPack = [...new Uint8Array(buffer)]; },
          callMain() { engineCalls++; },
        }));
      });
    },
  };
  vm.runInNewContext(loader, context, { filename: 'generated-web-loader.js' });
  return {
    run: () => new context.window.Engine({ executable: 'index' }).startGame(),
    metrics: () => ({ requests, wasmCalls, engineCalls, copiedPack }),
  };
}

const results = [];
for (const scenario of ['healthy', 'fetch-fails', 'pack-interrupted', 'wasm-interrupted',
  'wasm-streaming-typeerror', 'wasm-streaming-unsupported', 'wasm-no-stream-interrupted',
  'wasm-recovery-fails', 'wasm-fails', 'wasm-fallback-fails', 'init-fs-fails']) {
  const boot = openLoader(scenario);
  const unhandled = [];
  const observe = reason => unhandled.push(String(reason?.message));
  process.on('unhandledRejection', observe);
  let timer;
  const outcome = await Promise.race([
    boot.run().then(() => 'started', error => error.message),
    new Promise(resolve => { timer = setTimeout(() => resolve('stalled'), 120); }),
  ]);
  clearTimeout(timer);
  await new Promise(resolve => setImmediate(resolve));
  process.off('unhandledRejection', observe);
  results.push({ scenario, outcome, unhandled, ...boot.metrics() });
}
console.log(JSON.stringify(results, null, 2));
const expected = {
  healthy: 'started',
  'fetch-fails': 'synthetic network failure',
  'pack-interrupted': 'started',
  'wasm-interrupted': 'started',
  'wasm-streaming-typeerror': 'started',
  'wasm-streaming-unsupported': 'started',
  'wasm-no-stream-interrupted': 'started',
  'wasm-recovery-fails': 'synthetic interrupted WASM response',
  'wasm-fails': 'synthetic compile failure',
  'wasm-fallback-fails': 'synthetic fallback failure',
  'init-fs-fails': 'synthetic filesystem failure',
};
for (const row of results) {
  assert.equal(row.outcome, expected[row.scenario], row.scenario);
  assert.deepEqual(row.unhandled, [], row.scenario);
  assert.equal(row.engineCalls, row.outcome === 'started' ? 1 : 0, row.scenario);
  if (row.outcome === 'started') assert.deepEqual(row.copiedPack, [4,5,6]);
  if (row.scenario === 'pack-interrupted') assert.equal(row.requests.pack, 2);
  if (row.scenario === 'fetch-fails') assert.equal(row.requests.wasm, 4);
  if (['wasm-interrupted', 'wasm-streaming-typeerror'].includes(row.scenario)) {
    assert.equal(row.requests.wasm, 2, row.scenario);
    assert.deepEqual(row.wasmCalls, { streaming: 1, buffered: 1 }, row.scenario);
  }
  if (['healthy', 'wasm-fails'].includes(row.scenario)) {
    assert.equal(row.requests.wasm, 1, row.scenario);
    assert.deepEqual(row.wasmCalls, { streaming: 1, buffered: 0 }, row.scenario);
  }
  if (row.scenario === 'wasm-streaming-unsupported') {
    assert.equal(row.requests.wasm, 1, row.scenario);
    assert.deepEqual(row.wasmCalls, { streaming: 1, buffered: 1 }, row.scenario);
  }
  if (row.scenario === 'wasm-no-stream-interrupted') {
    assert.equal(row.requests.wasm, 2, row.scenario);
    assert.deepEqual(row.wasmCalls, { streaming: 0, buffered: 1 }, row.scenario);
  }
  if (row.scenario === 'wasm-recovery-fails') assert.equal(row.requests.wasm, 5);
}
