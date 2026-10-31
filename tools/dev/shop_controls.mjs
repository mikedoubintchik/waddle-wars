// Development shell only. These commands never invoke a payment provider.
const OUTCOMES = new Set(['success', 'cancel', 'pending', 'failure']);
const SIMPLE_ACTIONS = new Set(['restore', 'reset_purchases', 'cancel_checkout', 'complete_checkout']);

export function readShopState(runtime) {
  const raw = runtime?.__wwShopState;
  if (!raw || raw.enabled !== true) return null;
  const products = Array.isArray(raw.products) ? raw.products.filter(p => p && typeof p.id === 'string').map(p => ({
    id: p.id, name: String(p.name || p.id), price: String(p.price ?? ''),
    owned: p.owned === true, ledger_state: String(p.ledger_state || 'none')
  })) : [];
  const pending = Array.isArray(raw.pending)
    ? raw.pending.map(entry => typeof entry === 'string' ? entry : entry?.product_id).filter(id => typeof id === 'string') : [];
  const checkout = raw.checkout?.stage === 'confirm' && products.some(p => p.id === raw.checkout.product_id)
    ? { product_id: raw.checkout.product_id, checkout_id: raw.checkout.checkout_id, name: String(raw.checkout.name || ''), price: String(raw.checkout.price ?? ''), stage: 'confirm' }
    : null;
  return {
    enabled: true, mode: String(raw.mode || ''), status: String(raw.status || 'Ready'),
    account: raw.account === 'B' ? 'B' : 'A', outcome: OUTCOMES.has(raw.outcome) ? raw.outcome : 'success',
    fish: Number.isFinite(raw.fish) ? raw.fish : 0,
    grant_count: Number.isFinite(raw.grant_count) ? raw.grant_count : 0,
    products, pending, checkout
  };
}

export function validateShopCommand(command, state) {
  if (!command || !state) return null;
  const { action } = command;
  if (action === 'set_account' && ['A', 'B'].includes(command.account)) return { action, account: command.account };
  if (action === 'set_outcome' && OUTCOMES.has(command.outcome)) return { action, outcome: command.outcome };
  if (action === 'navigate' && ['shop', 'wardrobe'].includes(command.page)) return { action, page: command.page };
  if (action === 'add_fish') {
    const amount = command.amount ?? 10000;
    return Number.isInteger(amount) && amount > 0 && amount <= 100000 ? { action, amount } : null;
  }
  if (action === 'refund' || action === 'resolve_pending') {
    if (command.account !== state.account) return null;
    const product = state.products.find(p => p.id === command.product_id);
    if (!product) return null;
    if (action === 'refund' && !product.owned && product.ledger_state !== 'active') return null;
    if (action === 'resolve_pending' && !state.pending.includes(product.id) && product.ledger_state !== 'pending') return null;
    return { action, product_id: product.id, account: command.account };
  }
  if (SIMPLE_ACTIONS.has(action)) {
    if (action === 'restore') return command.account === state.account ? { action, account: command.account } : null;
    if (action === 'complete_checkout' || action === 'cancel_checkout') {
      if (!state.checkout || !['string', 'number'].includes(typeof command.checkout_id) || command.checkout_id !== state.checkout.checkout_id) return null;
      return { action, checkout_id: command.checkout_id };
    }
    return { action };
  }
  return null;
}

export function sendShopCommand(runtime, buildEnabled, command) {
  if (buildEnabled !== true) return false;
  const validated = validateShopCommand(command, readShopState(runtime));
  if (!validated) return false;
  if (runtime.__wwShopCommands === undefined) runtime.__wwShopCommands = [];
  // Bound queued clicks while the game is loading or paused.
  if (!Array.isArray(runtime.__wwShopCommands) || runtime.__wwShopCommands.length >= 32) return false;
  runtime.__wwShopCommands.push(validated);
  return true;
}

export function createShopControls({ container, getRuntime, document = globalThis.document }) {
  let buildEnabled = false, previousView = '', checkoutKey = '', displayedCheckout = null, displayedAccount = null;
  const node = (tag, className, text) => {
    const element = document.createElement(tag);
    if (className) element.className = className;
    if (text !== undefined) element.textContent = text;
    return element;
  };
  const command = value => {
    if (sendShopCommand(getRuntime(), buildEnabled, value)) {
      message.textContent = 'Applying test action…';
      if (value.action === 'complete_checkout' || value.action === 'cancel_checkout') {
        complete.disabled = cancel.disabled = true;
      }
    } else {
      message.textContent = 'Game not ready for this action. Wait for the local build.';
    }
  };
  const button = (text, value, className = '') => {
    const element = node('button', className, text);
    element.type = 'button';
    element.addEventListener('click', () => command(typeof value === 'function' ? value() : value));
    return element;
  };
  const title = node('strong', '', 'Local purchase testing · no charges');
  const summary = node('span', 'shop-test-summary', 'Waiting for local game…');
  const heading = node('div', 'shop-test-heading');
  const nav = node('div', 'shop-test-nav');
  nav.setAttribute('aria-label', 'Game navigation');
  nav.append(button('Shop', { action: 'navigate', page: 'shop' }), button('Wardrobe', { action: 'navigate', page: 'wardrobe' }));
  heading.append(title, summary, nav);

  const checkout = node('section', 'shop-test-checkout');
  checkout.hidden = true;
  checkout.setAttribute('aria-label', 'Confirm test purchase');
  const checkoutDescription = node('strong');
  const checkoutNote = node('span', '', 'Test purchase only. No card or payment provider.');
  const complete = button('Complete test purchase', () => ({ action: 'complete_checkout', checkout_id: displayedCheckout?.checkout_id }));
  const cancel = button('Cancel', () => ({ action: 'cancel_checkout', checkout_id: displayedCheckout?.checkout_id }), 'shop-test-secondary');
  checkout.append(checkoutDescription, checkoutNote, complete, cancel);

  const details = node('details', 'shop-test-details');
  details.append(node('summary', '', 'Test controls and purchase history'));
  const controls = node('div', 'shop-test-actions');
  const select = (labelText, choices, onChange) => {
    const label = node('label', 'shop-test-field', labelText);
    const input = node('select');
    for (const [value, text] of choices) {
      const option = node('option', '', text); option.value = value; input.append(option);
    }
    input.addEventListener('change', () => onChange(input.value));
    label.append(input); controls.append(label); return input;
  };
  const account = select('Test account', [['A', 'Account A'], ['B', 'Account B']], value => command({ action: 'set_account', account: value }));
  const outcome = select('Next purchase result', [['success', 'Success'], ['cancel', 'Cancel'], ['pending', 'Pending'], ['failure', 'Failure']], value => command({ action: 'set_outcome', outcome: value }));
  controls.append(
    button('Add 10,000 fish', { action: 'add_fish', amount: 10000 }),
    button('Restore purchases', () => ({ action: 'restore', account: displayedAccount })),
    button('Reset test purchases', { action: 'reset_purchases' }, 'shop-test-secondary')
  );
  const help = node('p', 'shop-test-help', 'Three draft test offers; Founder Pack unavailable. Restore clears the local ownership cache and reloads test purchases. Reset clears test purchases for both accounts; earned items and fish remain.');
  const ledger = node('ul', 'shop-test-ledger');
  ledger.setAttribute('aria-label', 'Test purchase history');
  details.append(controls, help, ledger);
  const message = node('p', 'shop-test-message', 'Waiting for local game…');
  message.setAttribute('role', 'status');
  message.setAttribute('aria-live', 'polite');
  container.replaceChildren(heading, checkout, details, message);
  container.hidden = true;

  function refresh() {
    if (!buildEnabled) return;
    const state = readShopState(getRuntime());
    const view = JSON.stringify(state);
    if (view === previousView) return;
    previousView = view;
    container.querySelectorAll('button,select').forEach(element => { element.disabled = !state; });
    if (!state) {
      summary.textContent = 'Waiting for local game…';
      message.textContent = 'Purchase controls become available when the local game is ready.';
      checkout.hidden = true;
      displayedCheckout = null;
      displayedAccount = null;
      return;
    }
    summary.textContent = `Account ${state.account} · ${state.fish.toLocaleString()} fish · ${state.grant_count} total purchase grants`;
    if (document.activeElement !== account) account.value = state.account;
    if (document.activeElement !== outcome) outcome.value = state.outcome;
    message.textContent = state.status;
    displayedCheckout = state.checkout;
    displayedAccount = state.account;
    checkout.hidden = !state.checkout;
    if (state.checkout) {
      checkoutDescription.textContent = `${state.checkout.name} · ${state.checkout.price}`;
      // Never dispatch on render: opening checkout only displays a confirmation.
      const nextKey = `${state.account}:${state.checkout.product_id}:${state.checkout.checkout_id}`;
      if (checkoutKey !== nextKey) complete.focus({ preventScroll: true });
      checkoutKey = nextKey;
    } else checkoutKey = '';
    ledger.replaceChildren();
    for (const product of state.products) {
      const item = node('li');
      const stateLabel = product.ledger_state === 'none' && product.owned ? 'owned' : product.ledger_state;
      item.append(node('span', '', `${product.name} · ${product.price} · ${stateLabel}`));
      if (product.owned || product.ledger_state === 'active') item.append(button('Refund', { action: 'refund', product_id: product.id, account: state.account }));
      if (state.pending.includes(product.id) || product.ledger_state === 'pending') item.append(button('Resolve pending', { action: 'resolve_pending', product_id: product.id, account: state.account }));
      ledger.append(item);
    }
  }
  return {
    setEnabled(enabled) {
      const next = enabled === true;
      if (next === buildEnabled) return;
      buildEnabled = next; container.hidden = !next; previousView = ''; checkoutKey = '';
      if (next) refresh();
    },
    refresh
  };
}
