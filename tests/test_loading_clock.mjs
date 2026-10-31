// Test the production loading clock with browser events, no engine or network.
import {readFileSync} from 'node:fs';
import {runInNewContext} from 'node:vm';
import assert from 'node:assert/strict';
import test from 'node:test';

const source = readFileSync(new URL('../scripts/utilities/scene_router.gd', import.meta.url), 'utf8');
const match = source.match(/const BROWSER_LOADING_CLOCK_JS\s*(?::=|=)\s*"""([\s\S]*?)"""/);
assert.ok(match, 'production browser loading clock constant exists');
const script = match[1];

function fixture(hidden = false) {
  let now = 1000;
  const listeners = new Map();
  const addEventListener = (name, callback) => {
    const rows = listeners.get(name) ?? [];
    rows.push(callback);
    listeners.set(name, rows);
  };
  const document = {hidden, addEventListener};
  const window = {addEventListener};
  const context = {window, document, performance: {now: () => now}, Math};
  const install = () => runInNewContext(script, context);
  install();
  const emit = name => { for (const callback of listeners.get(name) ?? []) callback(); };
  return {
    advance(ms) { now += ms; },
    visibility(value) { document.hidden = value; emit('visibilitychange'); },
    emit, install, listeners,
    hiddenMillis: () => window.WaddleLoadingClock.hiddenMillis(),
  };
}

test('hidden interval survives complete absence of engine reads', () => {
  const f = fixture();
  f.advance(5000);
  f.visibility(true);
  f.advance(131000);
  f.visibility(false);
  f.advance(1000);
  assert.equal(f.hiddenMillis(), 131000);
  assert.equal(f.hiddenMillis(), 131000, 'read is cumulative, not destructive');
});

test('initially hidden page and repeated samples count each millisecond once', () => {
  const f = fixture(true);
  f.advance(10000);
  assert.equal(f.hiddenMillis(), 10000);
  assert.equal(f.hiddenMillis(), 10000);
  f.advance(20000);
  assert.equal(f.hiddenMillis(), 30000);
  f.visibility(false);
  f.advance(5000);
  assert.equal(f.hiddenMillis(), 30000);
  f.visibility(true);
  f.advance(7000);
  f.visibility(true);
  f.advance(3000);
  f.visibility(false);
  f.visibility(false);
  assert.equal(f.hiddenMillis(), 40000);
});

test('installation is idempotent and preserves accrued hidden time', () => {
  const f = fixture();
  f.visibility(true);
  f.advance(1234);
  f.install();
  f.advance(4321);
  f.visibility(false);
  assert.equal(f.listeners.get('visibilitychange').length, 1);
  assert.equal(f.hiddenMillis(), 5555);
  f.install();
  assert.equal(f.hiddenMillis(), 5555);
});

test('visible blur does not suspend loading budget', () => {
  const f = fixture();
  f.emit('blur');
  f.advance(131000);
  f.emit('focus');
  assert.equal(f.hiddenMillis(), 0);
  f.visibility(false);
  assert.equal(f.hiddenMillis(), 0);
});
