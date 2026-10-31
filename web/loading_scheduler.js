/* Loading-only background progress for Godot's RAF-driven web main loop.
 * Browsers can throttle or freeze timers too: this is best effort, not a
 * background execution guarantee. SceneRouter keeps gameplay covered/paused
 * until a real foreground presentation. No visibility or draw events are faked.
 */
(function (w) {
  'use strict';
  if (w.WaddleLoadingScheduler || !w.document ||
      typeof w.requestAnimationFrame !== 'function' ||
      typeof w.cancelAnimationFrame !== 'function') return;
  const doc = w.document;
  const nativeRequest = w.requestAnimationFrame.bind(w);
  const nativeCancel = w.cancelAnimationFrame.bind(w);
  const pending = new Map();
  const INTERVAL_MS = 100;
  let loading = false;
  let pageHidden = false;
  const lostContexts = new Set();
  let backgroundCallbacks = 0;
  let nativeCallbacks = 0;
  const allowed = () => loading && doc.hidden && !pageHidden && lostContexts.size === 0;

  function clearTimer(row) {
    if (row.timer !== null) w.clearTimeout(row.timer);
    row.timer = null;
  }
  function deliver(row, timestamp, background) {
    // A cancelled native callback can already be queued. Identity plus map
    // removal makes native/timer races and callback reentrancy exactly once.
    if (pending.get(row.id) !== row) return;
    pending.delete(row.id);
    clearTimer(row);
    if (background) {
      nativeCancel(row.id);
      backgroundCallbacks++;
    } else nativeCallbacks++;
    row.callback.call(w, timestamp);
  }
  function arm(row) {
    if (!allowed() || row.timer !== null) return;
    const timer = w.setTimeout(function () {
      if (row.timer !== timer) return;
      row.timer = null;
      if (pending.get(row.id) !== row || !allowed()) return;
      deliver(row, w.performance.now(), true);
    }, INTERVAL_MS);
    row.timer = timer;
  }
  function reconcile() {
    for (const row of pending.values()) {
      if (allowed()) arm(row);
      else clearTimer(row);
    }
  }
  w.requestAnimationFrame = function (callback) {
    // Retain the browser's callback validation and numeric request ID contract.
    if (typeof callback !== 'function') return nativeRequest(callback);
    const row = { id: null, callback, timer: null };
    row.id = nativeRequest(timestamp => deliver(row, timestamp, false));
    pending.set(row.id, row);
    arm(row);
    return row.id;
  };
  w.cancelAnimationFrame = function (id) {
    const row = pending.get(id);
    if (row) {
      pending.delete(id);
      clearTimer(row);
    }
    nativeCancel(id);
  };
  doc.addEventListener('visibilitychange', reconcile);
  // Context events do not bubble; capture sees canvas context loss. A loss in
  // any canvas conservatively suspends fallback until that context is restored.
  doc.addEventListener('webglcontextlost', event => {
    lostContexts.add(event.target);
    reconcile();
  }, true);
  doc.addEventListener('webglcontextrestored', event => {
    lostContexts.delete(event.target);
    reconcile();
  }, true);
  w.addEventListener('pagehide', () => { pageHidden = true; reconcile(); });
  w.addEventListener('pageshow', () => { pageHidden = false; reconcile(); });
  w.WaddleLoadingScheduler = Object.freeze({
    setLoading(value) { loading = value === true; reconcile(); },
    isHidden() { return Boolean(doc.hidden || pageHidden); },
    snapshot() {
      return { loading, hidden: Boolean(doc.hidden), pageHidden,
        contextLost: lostContexts.size > 0, pending: pending.size,
        backgroundCallbacks, nativeCallbacks, intervalMs: INTERVAL_MS };
    }
  });
})(window);
