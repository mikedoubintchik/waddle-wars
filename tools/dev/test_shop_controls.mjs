import test from 'node:test';
import assert from 'node:assert/strict';
import { createShopControls, readShopState, sendShopCommand } from './shop_controls.mjs';

function runtime(overrides = {}) {
  return {
    __wwShopCommands: [],
    __wwShopState: {
      enabled: true, mode: 'local', status: 'Ready', account: 'A', outcome: 'success', fish: 125,
      products: [{ id: 'bundle', name: 'Test Bundle', price: '$2.99', owned: false, ledger_state: 'none' }],
      checkout: {}, pending: [], grant_count: 0, ...overrides
    }
  };
}

test('purchase commands require build opt-in and an enabled local runtime', () => {
  const game = runtime();
  assert.equal(sendShopCommand(game, false, { action: 'add_fish' }), false);
  assert.equal(sendShopCommand(game, 'true', { action: 'add_fish' }), false);
  game.__wwShopState.enabled = false;
  assert.equal(sendShopCommand(game, true, { action: 'add_fish' }), false);
  assert.deepEqual(game.__wwShopCommands, []);
});

test('commands are sanitized and unavailable product actions are rejected', () => {
  const game = runtime();
  for (const command of [
    { action: 'buy', product_id: 'bundle' }, { action: 'set_account', account: 'live' },
    { action: 'set_outcome', outcome: 'charge' }, { action: 'navigate', page: 'https://checkout.example' },
    { action: 'add_fish', amount: -1 }, { action: 'add_fish', amount: Infinity },
    { action: 'refund', product_id: 'bundle' }, { action: 'resolve_pending', product_id: 'unknown' },
    { action: 'complete_checkout' }, { action: 'cancel_checkout' }
  ]) assert.equal(sendShopCommand(game, true, command), false);
  assert.equal(sendShopCommand(game, true, { action: 'set_account', account: 'B', url: 'ignored' }), true);
  assert.equal(sendShopCommand(game, true, { action: 'add_fish' }), true);
  assert.deepEqual(game.__wwShopCommands, [{ action: 'set_account', account: 'B' }, { action: 'add_fish', amount: 10000 }]);
});

test('checkout requires current confirmation id and does not mutate ownership', () => {
  const game = runtime({ checkout: { product_id: 'bundle', name: 'Test Bundle', price: '$2.99', stage: 'confirm', checkout_id: 7 } });
  const before = structuredClone(game.__wwShopState);
  assert.equal(sendShopCommand(game, true, { action: 'complete_checkout', checkout_id: 6 }), false);
  assert.equal(sendShopCommand(game, true, { action: 'complete_checkout', checkout_id: 7 }), true);
  assert.deepEqual(game.__wwShopCommands, [{ action: 'complete_checkout', checkout_id: 7 }]);
  assert.deepEqual(game.__wwShopState, before);
});

test('pending and owned products permit only their applicable operations', () => {
  const game = runtime({ pending: [{ checkout_id: 'pending-1', product_id: 'bundle', name: 'Test Bundle' }] });
  assert.equal(sendShopCommand(game, true, { action: 'resolve_pending', product_id: 'bundle', account: 'A' }), true);
  assert.equal(sendShopCommand(game, true, { action: 'refund', product_id: 'bundle', account: 'A' }), false);
  game.__wwShopState.products[0].owned = true;
  assert.equal(sendShopCommand(game, true, { action: 'refund', product_id: 'bundle', account: 'A' }), true);
  for (const outcome of ['success', 'cancel', 'pending', 'failure']) assert.equal(sendShopCommand(game, true, { action: 'set_outcome', outcome }), true);
  for (const action of ['restore', 'reset_purchases']) assert.equal(sendShopCommand(game, true, { action, account: 'A' }), true);
});

test('first valid action initializes the bridge queue without changing the game state', () => {
  const game = runtime();
  delete game.__wwShopCommands;
  const before = structuredClone(game.__wwShopState);
  assert.equal(sendShopCommand(game, false, { action: 'restore', account: 'A' }), false);
  assert.equal(game.__wwShopCommands, undefined);
  assert.equal(sendShopCommand(game, true, { action: 'restore', account: 'A' }), true);
  assert.deepEqual(game.__wwShopCommands, [{ action: 'restore', account: 'A' }]);
  assert.deepEqual(game.__wwShopState, before);
});

test('queue remains bounded if game stops consuming commands', () => {
  const game = runtime();
  for (let i = 0; i < 32; i++) assert.equal(sendShopCommand(game, true, { action: 'navigate', page: 'shop' }), true);
  assert.equal(sendShopCommand(game, true, { action: 'navigate', page: 'shop' }), false);
  assert.equal(game.__wwShopCommands.length, 32);
});

test('invalid bridge state cannot manufacture a checkout', () => {
  assert.equal(readShopState({}), null);
  const game = runtime({ products: null, checkout: { product_id: 'unknown', stage: 'confirm' }, fish: NaN });
  const state = readShopState(game);
  assert.equal(state.checkout, null);
  assert.equal(state.fish, 0);
  assert.deepEqual(state.products, []);
});

// Minimal DOM exercises user-visible state transitions without launching a game.
function testDocument() {
  const document = { activeElement: null };
  class Element {
    constructor(tag) { this.tagName = tag; this.children = []; this.events = {}; this.attributes = {}; this.hidden = false; }
    set textContent(value) { this.text = value; this.children = []; }
    get textContent() { return this.text || this.children.map(child => child.textContent).join(''); }
    append(...children) { this.children.push(...children); }
    replaceChildren(...children) { this.children = children; }
    setAttribute(key, value) { this.attributes[key] = value; }
    addEventListener(event, handler) { this.events[event] = handler; }
    querySelectorAll(selector) { return this.children.flatMap(child => [ ...(selector.split(',').includes(child.tagName) ? [child] : []), ...child.querySelectorAll(selector)]); }
    focus() { document.activeElement = this; }
    click() { if (!this.disabled) this.events.click?.(); }
  }
  document.createElement = tag => new Element(tag);
  return document;
}

test('panel is hidden outside local mode; rendering confirmation never grants or queues purchase', () => {
  const document = testDocument(), container = document.createElement('aside'), game = runtime();
  const controls = createShopControls({ container, getRuntime: () => game, document });
  assert.equal(container.hidden, true);
  controls.setEnabled(false); controls.refresh();
  assert.equal(container.hidden, true);
  controls.setEnabled(true);
  assert.equal(container.hidden, false);
  const before = structuredClone(game.__wwShopState);
  game.__wwShopState.checkout = { product_id: 'bundle', name: 'Test Bundle', price: '$2.99', stage: 'confirm', checkout_id: 'checkout-1' };
  controls.refresh();
  assert.deepEqual(game.__wwShopCommands, []);
  assert.equal(game.__wwShopState.products[0].owned, before.products[0].owned);
  assert.equal(game.__wwShopState.grant_count, before.grant_count);
  assert.equal(container.querySelectorAll('section')[0].hidden, false);
  const complete = container.querySelectorAll('button').find(button => button.textContent === 'Complete test purchase');
  complete.click(); complete.click();
  assert.deepEqual(game.__wwShopCommands, [{ action: 'complete_checkout', checkout_id: 'checkout-1' }]);
  controls.setEnabled(false);
  assert.equal(container.hidden, true);
});

test('cancel uses displayed checkout id, and controls become disabled while game reloads', () => {
  const document = testDocument(), container = document.createElement('aside');
  let game = runtime({ checkout: { product_id: 'bundle', name: 'Test Bundle', price: '$2.99', stage: 'confirm', checkout_id: 42 } });
  const controls = createShopControls({ container, getRuntime: () => game, document });
  controls.setEnabled(true);
  container.querySelectorAll('button').find(button => button.textContent === 'Cancel').click();
  assert.deepEqual(game.__wwShopCommands, [{ action: 'cancel_checkout', checkout_id: 42 }]);
  game = null; controls.refresh();
  assert.equal(container.querySelectorAll('section')[0].hidden, true);
  assert.ok(container.querySelectorAll('button,select').every(element => element.disabled));
});

test('purchase-history actions bind rendered account during an unprocessed account switch', () => {
  const document = testDocument(), container = document.createElement('aside');
  const game = runtime({ products: [
    { id: 'owned', name: 'Owned bundle', price: '$2.99', owned: true, ledger_state: 'active' },
    { id: 'pending', name: 'Pending bundle', price: '$3.99', owned: false, ledger_state: 'pending' }
  ] });
  const controls = createShopControls({ container, getRuntime: () => game, document });
  controls.setEnabled(true);
  const account = container.querySelectorAll('select')[0];
  account.value = 'B'; account.events.change();
  const historyButtons = ['Refund', 'Resolve pending', 'Restore purchases'].map(label =>
    container.querySelectorAll('button').find(button => button.textContent === label));
  historyButtons.forEach(button => button.click());
  assert.deepEqual(game.__wwShopCommands, [
    { action: 'set_account', account: 'B' },
    { action: 'refund', product_id: 'owned', account: 'A' },
    { action: 'resolve_pending', product_id: 'pending', account: 'A' },
    { action: 'restore', account: 'A' }
  ]);
  // The adapter rejects queued A commands after processing the switch to B.
  // If bridge state changes before the shell refreshes, shell rejects them too.
  game.__wwShopCommands = [];
  game.__wwShopState.account = 'B';
  historyButtons.forEach(button => button.click());
  assert.deepEqual(game.__wwShopCommands, []);
  controls.refresh();
  container.querySelectorAll('button').find(button => button.textContent === 'Restore purchases').click();
  assert.deepEqual(game.__wwShopCommands, [{ action: 'restore', account: 'B' }]);
});

test('account-specific commands reject missing or mismatched account', () => {
  const game = runtime({ pending: ['bundle'] });
  game.__wwShopState.products[0].owned = true;
  for (const action of ['refund', 'resolve_pending', 'restore']) {
    assert.equal(sendShopCommand(game, true, { action, product_id: 'bundle' }), false);
    assert.equal(sendShopCommand(game, true, { action, product_id: 'bundle', account: 'B' }), false);
  }
  assert.deepEqual(game.__wwShopCommands, []);
});
