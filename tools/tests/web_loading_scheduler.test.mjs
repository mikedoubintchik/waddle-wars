import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
const source = fs.readFileSync(new URL('../../web/loading_scheduler.js', import.meta.url), 'utf8');
function harness(hidden = false) {
  let sequence = 0, clock = 0;
  const raf = new Map(), timers = new Map(), cancelled = [], listeners = new Map();
  function events(scope) {
    return {
      addEventListener(name, callback) {
        const key = scope + name;
        if (!listeners.has(key)) listeners.set(key, []);
        listeners.get(key).push(callback);
      }
    };
  }
  const window = {
    ...events('window:'), document: { ...events('doc:'), hidden },
    performance: { now: () => clock },
    requestAnimationFrame(callback) {
      if (typeof callback !== 'function') throw new TypeError('callback');
      const id = ++sequence; raf.set(id, callback); return id;
    },
    cancelAnimationFrame(id) { cancelled.push(id); raf.delete(id); },
    setTimeout(callback, delay) {
      const id = ++sequence; timers.set(id, { callback, delay }); return id;
    },
    clearTimeout(id) { timers.delete(id); }
  };
  const context = { window, Map, Set, Object, Boolean };
  vm.runInNewContext(source, context);
  const fire = (scope, name, event = {}) => {
    for (const fn of listeners.get(scope + ':' + name) || []) fn(event);
  };
  return { window, api: window.WaddleLoadingScheduler, raf, timers, cancelled,
    reload: () => vm.runInNewContext(source, context),
    hidden(value) { window.document.hidden = value; fire('doc', 'visibilitychange'); },
    event: fire,
    frame(id, timestamp = ++clock) { const cb = raf.get(id); raf.delete(id); cb(timestamp); },
    tick() { clock += 100; const batch = [...timers.values()]; timers.clear(); for (const t of batch) t.callback(); }
  };
}
test('visible and inactive requests retain native RAF timestamps and IDs', () => {
  for (const hidden of [false, true]) {
    const h = harness(hidden), got = [];
    const id = h.window.requestAnimationFrame(t => got.push(t));
    assert.ok(h.raf.has(id)); assert.equal(h.timers.size, 0);
    h.frame(id, 42); assert.deepEqual(got, [42]); assert.equal(h.api.snapshot().pending, 0);
  }
});
test('loading while visible uses only native RAF', () => {
  const h = harness(); h.api.setLoading(true);
  const id = h.window.requestAnimationFrame(() => {});
  assert.equal(h.timers.size, 0); h.frame(id);
  assert.equal(h.api.snapshot().nativeCallbacks, 1);
});
test('hidden loading schedules bounded fallback and passes performance timestamp', () => {
  const h = harness(true), got = []; h.api.setLoading(true);
  const id = h.window.requestAnimationFrame(t => got.push(t));
  assert.equal([...h.timers.values()][0].delay, 100);
  h.tick(); assert.deepEqual(got, [100]); assert.ok(h.cancelled.includes(id));
  assert.equal(h.api.snapshot().backgroundCallbacks, 1); assert.equal(h.api.snapshot().pending, 0);
});
test('visibility transition arms requests already awaiting native RAF', () => {
  const h = harness(); h.api.setLoading(true); let count = 0;
  h.window.requestAnimationFrame(() => count++); h.hidden(true);
  assert.equal(h.timers.size, 1); h.tick(); assert.equal(count, 1);
});
test('enabling loading arms existing hidden requests; repeated enable does not duplicate', () => {
  const h = harness(true); h.window.requestAnimationFrame(() => {});
  h.api.setLoading(true); h.api.setLoading(true); assert.equal(h.timers.size, 1);
});
test('timer winning race suppresses already queued native callback', () => {
  const h = harness(true); h.api.setLoading(true); let count = 0;
  const id = h.window.requestAnimationFrame(() => count++), queued = h.raf.get(id);
  h.tick(); queued(120); assert.equal(count, 1);
});
test('native winning race suppresses already queued timer callback', () => {
  const h = harness(true); h.api.setLoading(true); let count = 0;
  const id = h.window.requestAnimationFrame(() => count++), queued = [...h.timers.values()][0].callback;
  h.frame(id); queued(); assert.equal(count, 1); assert.equal(h.timers.size, 0);
});
test('cancellation removes both paths including queued callbacks', () => {
  const h = harness(true); h.api.setLoading(true); let count = 0;
  const id = h.window.requestAnimationFrame(() => count++), native = h.raf.get(id), timer = [...h.timers.values()][0].callback;
  h.window.cancelAnimationFrame(id); native(2); timer();
  assert.equal(count, 0); assert.equal(h.timers.size, 0); assert.equal(h.api.snapshot().pending, 0);
});
test('visible return cancels timer but retains native foreground delivery', () => {
  const h = harness(true); h.api.setLoading(true); let count = 0;
  const id = h.window.requestAnimationFrame(() => count++), queued = [...h.timers.values()][0].callback;
  h.hidden(false); queued(); assert.equal(count, 0); assert.equal(h.timers.size, 0);
  h.frame(id); assert.equal(count, 1);
});
test('completion/recovery disables pending and future hidden fallback', () => {
  const h = harness(true); h.api.setLoading(true); let count = 0;
  const id = h.window.requestAnimationFrame(() => count++), queued = [...h.timers.values()][0].callback;
  h.api.setLoading(false); queued(); h.window.requestAnimationFrame(() => count++);
  assert.equal(count, 0); assert.equal(h.timers.size, 0); h.frame(id); assert.equal(count, 1);
});
test('pagehide stops fallback and pageshow restores only active loading', () => {
  const h = harness(true); h.api.setLoading(true); h.window.requestAnimationFrame(() => {});
  h.event('window', 'pagehide'); assert.equal(h.timers.size, 0); assert.equal(h.api.isHidden(), true);
  h.event('window', 'pageshow'); assert.equal(h.timers.size, 1);
  h.api.setLoading(false); h.event('window', 'pagehide'); h.event('window', 'pageshow');
  assert.equal(h.timers.size, 0);
});
test('context loss suspends until every lost context is restored', () => {
  const h = harness(true), a = {}, b = {}; h.api.setLoading(true); h.window.requestAnimationFrame(() => {});
  h.event('doc', 'webglcontextlost', { target: a }); h.event('doc', 'webglcontextlost', { target: b });
  assert.equal(h.timers.size, 0); h.event('doc', 'webglcontextrestored', { target: a });
  assert.equal(h.timers.size, 0); h.event('doc', 'webglcontextrestored', { target: b });
  assert.equal(h.timers.size, 1);
});
test('recursive engine request advances once per timer without synchronous recursion', () => {
  const h = harness(true); h.api.setLoading(true); let count = 0;
  const callback = () => { count++; h.window.requestAnimationFrame(callback); };
  h.window.requestAnimationFrame(callback); h.tick(); assert.equal(count, 1); assert.equal(h.timers.size, 1);
  h.tick(); assert.equal(count, 2); assert.equal(h.api.snapshot().pending, 1);
});
test('installation idempotent and invalid callbacks preserve native validation', () => {
  const h = harness(true), original = h.window.requestAnimationFrame;
  h.reload(); assert.equal(h.window.requestAnimationFrame, original);
  assert.throws(() => h.window.requestAnimationFrame(null), TypeError);
  h.window.cancelAnimationFrame(999); assert.ok(h.cancelled.includes(999));
});
test('stale timer after stop and restart cannot double-deliver', () => {
  const h = harness(true); h.api.setLoading(true); let count = 0;
  const id = h.window.requestAnimationFrame(() => count++), stale = [...h.timers.values()][0].callback;
  h.api.setLoading(false); h.api.setLoading(true); stale();
  assert.equal(count, 0); assert.equal(h.timers.size, 1); h.tick();
  assert.equal(count, 1); assert.equal(h.api.snapshot().pending, 0); assert.ok(h.cancelled.includes(id));
});

test('callbacks retain Window receiver for native and fallback delivery', () => {
  for (const hidden of [false, true]) {
    const h = harness(hidden); h.api.setLoading(true); let receiver;
    const id = h.window.requestAnimationFrame(function () { receiver = this; });
    if (hidden) h.tick(); else h.frame(id);
    assert.equal(receiver, h.window);
  }
});
