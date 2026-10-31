import test from 'node:test';
import assert from 'node:assert/strict';
import { createRevenueCatControls } from './revenuecat_controls.mjs';

// Narrow DOM fixture: simulate browser click/disabled semantics and inspect only
// public controls behavior. No engine, browser, SDK, or provider network traffic.
function fixture(t, href = 'http://127.0.0.1:54620/?account=A', compact = false) {
  const previous = Object.getOwnPropertyDescriptor(globalThis, 'location');
  let currentURL = href;
  Object.defineProperty(globalThis, 'location', { configurable: true, value: {
    get href() { return currentURL; }, set href(value) { currentURL = String(value); }
  } });
  t.after(() => {
    if (previous) Object.defineProperty(globalThis, 'location', previous);
    else delete globalThis.location;
  });
  const nodes = new Map();
  const select = { value: '', disabled: false };
  nodes.set('select', select);
  const disclosure = { open: false };
  nodes.set('[data-rc-disclosure]', disclosure);
  for (const name of ['owned', 'status', 'id']) nodes.set(`[data-rc-${name}]`, { textContent: '' });
  const buttons = [];
  const listeners = {};
  const container = {
    hidden: true,
    set innerHTML(value) {
      this.markup = value;
      for (const [, action] of value.matchAll(/<button data-action="([^"]+)">/g)) {
        const button = { dataset: { action }, disabled: false };
        button.closest = selector => selector === 'button' ? button : null;
        buttons.push(button);
      }
    },
    querySelector: selector => nodes.get(selector),
    querySelectorAll: selector => selector === 'button' ? buttons : [],
    addEventListener: (event, handler) => { listeners[event] = handler; }
  };
  let runtime = { __wwShopCommands: [], __wwShopState: {
    enabled: true, provider: 'revenuecat', account: 'A', app_user_id: 'test-customer-A',
    busy: false, store_available: true, owned_products: ['cozy_expedition'], status: 'Ready'
  } };
  let viewportListener;
  const compactViewport = { matches: compact,
    addEventListener(event, listener) { assert.equal(event, 'change'); viewportListener = listener; } };
  const controls = createRevenueCatControls({ container, getRuntime: () => runtime, compactViewport });
  return {
    controls, container, nodes, select, buttons, disclosure,
    resize(compact) { compactViewport.matches = compact; viewportListener({ matches: compact }); },
    get runtime() { return runtime; }, set runtime(value) { runtime = value; },
    click(action) {
      const button = buttons.find(item => item.dataset.action === action);
      assert.ok(button, `missing ${action} button`);
      if (!container.hidden && disclosure.open && !button.disabled) listeners.click({ target: button });
    },
    changeAccount(account) {
      if (!container.hidden && disclosure.open && !select.disabled) { select.value = account; select.onchange(); }
    },
    get url() { return new URL(currentURL); }
  };
}

test('enabling and polling only render provider state; no purchase or ownership mutation', t => {
  const f = fixture(t);
  const before = structuredClone(f.runtime);
  f.controls.setEnabled(true);
  for (let i = 0; i < 8; i++) f.controls.refresh();
  assert.deepEqual(f.runtime, before);
  assert.match(f.container.markup, /RevenueCat Test Store · no charges/);
  assert.equal(f.nodes.get('[data-rc-owned]').textContent, '1 packs owned · Connected');
  assert.equal(f.nodes.get('[data-rc-id]').textContent, 'RevenueCat test customer: test-customer-A');
  assert.deepEqual(f.buttons.map(button => button.dataset.action), ['shop', 'wardrobe', 'restore', 'clear_purchase_cache']);
  f.controls.setEnabled(false);
  f.click('restore');
  assert.deepEqual(f.runtime.__wwShopCommands, []);
});

test('mobile starts collapsed; expanding preserves account, restore and cache actions', t => {
  const f = fixture(t, 'http://127.0.0.1:54620/?account=B', true);
  f.controls.setEnabled(true); f.controls.refresh();
  assert.equal(f.disclosure.open, false);
  assert.match(f.container.markup, /<summary>Test Store · no charges<\/summary>/);
  f.click('restore'); f.changeAccount('A');
  assert.deepEqual(f.runtime.__wwShopCommands, []);
  assert.equal(f.url.searchParams.get('account'), 'B');
  f.disclosure.open = true; // Native <details> activation, no game action.
  for (let i = 0; i < 8; i++) f.controls.refresh();
  assert.equal(f.disclosure.open, true);
  assert.deepEqual(f.runtime.__wwShopCommands, []);
  f.click('clear_purchase_cache'); f.click('restore');
  assert.deepEqual(f.runtime.__wwShopCommands, [{ action: 'clear_purchase_cache' }, { action: 'restore' }]);
  f.changeAccount('A');
  assert.equal(f.url.searchParams.get('account'), 'A');
});

test('desktop stays expanded; responsive transition changes only disclosure state', t => {
  const f = fixture(t);
  f.controls.setEnabled(true); f.controls.refresh();
  assert.equal(f.disclosure.open, true);
  const before = structuredClone(f.runtime);
  f.resize(true);
  assert.equal(f.disclosure.open, false);
  f.disclosure.open = true;
  f.controls.setEnabled(true); f.controls.refresh();
  assert.equal(f.disclosure.open, true);
  f.resize(false);
  assert.equal(f.disclosure.open, true);
  f.resize(true);
  assert.equal(f.disclosure.open, false);
  assert.deepEqual(f.runtime, before);
});

test('mobile disclosure can close during a busy operation without cancelling or reloading', t => {
  const f = fixture(t, undefined, true);
  f.controls.setEnabled(true);
  f.disclosure.open = true;
  f.runtime.__wwShopState.busy = true;
  f.controls.refresh();
  const before = structuredClone(f.runtime);
  f.disclosure.open = false;
  f.controls.refresh();
  assert.equal(f.disclosure.open, false);
  assert.deepEqual(f.runtime, before);
  assert.equal(f.url.searchParams.get('account'), 'A');
});

test('explicit navigation, restore and cache clear queue only commands on current iframe', t => {
  const f = fixture(t);
  f.controls.setEnabled(true); f.controls.refresh();
  const old = f.runtime;
  for (const action of ['shop', 'wardrobe', 'restore', 'clear_purchase_cache']) f.click(action);
  assert.deepEqual(old.__wwShopCommands, [
    { action: 'navigate', page: 'shop' }, { action: 'navigate', page: 'wardrobe' },
    { action: 'restore' }, { action: 'clear_purchase_cache' }
  ]);
  const oldState = structuredClone(old.__wwShopState);
  f.runtime = { __wwShopState: { ...old.__wwShopState, app_user_id: 'test-customer-B', account: 'B' } };
  f.click('restore');
  assert.deepEqual(f.runtime.__wwShopCommands, [{ action: 'restore' }]);
  assert.equal(old.__wwShopCommands.length, 4);
  assert.deepEqual(old.__wwShopState, oldState);
});

test('busy state disables actions and account navigation until operation completes', t => {
  const f = fixture(t);
  f.controls.setEnabled(true);
  f.runtime.__wwShopState.busy = true;
  f.controls.refresh();
  assert.ok(f.buttons.every(button => button.disabled));
  assert.equal(f.select.disabled, true);
  f.click('restore'); f.click('clear_purchase_cache'); f.changeAccount('B');
  assert.deepEqual(f.runtime.__wwShopCommands, []);
  assert.equal(f.url.searchParams.get('account'), 'A');
  f.runtime.__wwShopState.busy = false;
  f.controls.refresh(); f.click('restore');
  assert.ok(f.buttons.every(button => !button.disabled));
  assert.equal(f.select.disabled, false);
  assert.deepEqual(f.runtime.__wwShopCommands, [{ action: 'restore' }]);
});

test('account selection reloads URL preserving route and query; never changes active SDK identity', t => {
  const f = fixture(t, 'http://127.0.0.1:54620/?account=B&qa_token=fixture#qa_route=cosmetic_shop');
  assert.equal(f.select.value, 'B');
  f.controls.setEnabled(true);
  const before = structuredClone(f.runtime);
  f.changeAccount('A');
  assert.equal(f.url.origin, 'http://127.0.0.1:54620');
  assert.equal(f.url.searchParams.get('account'), 'A');
  assert.equal(f.url.searchParams.get('qa_token'), 'fixture');
  assert.equal(f.url.hash, '#qa_route=cosmetic_shop');
  assert.deepEqual(f.runtime, before);
});

test('missing or disabled runtime never queues commands and status stays plain text', t => {
  const f = fixture(t, 'http://127.0.0.1:54620/?account=unknown');
  assert.equal(f.select.value, 'A');
  f.controls.setEnabled(true);
  const game = f.runtime;
  f.runtime = null; f.click('restore'); f.controls.refresh();
  f.runtime = {}; f.click('restore');
  assert.equal(f.runtime.__wwShopCommands, undefined);
  f.runtime = game; game.__wwShopState.enabled = false; f.click('restore');
  assert.deepEqual(game.__wwShopCommands, []);
  game.__wwShopState.status = '<img src=x onerror=grant()>\nProvider unavailable';
  const markup = f.container.markup;
  f.controls.refresh();
  assert.equal(f.nodes.get('[data-rc-status]').textContent, game.__wwShopState.status);
  assert.equal(f.container.markup, markup);
});
