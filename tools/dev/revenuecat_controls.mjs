export function createRevenueCatControls({ container, getRuntime,
  compactViewport = globalThis.matchMedia?.('(max-width: 600px), (max-height: 600px)') }) {
  let enabled = false;
  const commands = (action, extra = {}) => {
    const win = getRuntime();
    if (!win?.__wwShopState?.enabled) return;
    (win.__wwShopCommands ||= []).push({ action, ...extra });
  };
  container.innerHTML = `<details class="revenuecat-disclosure" data-rc-disclosure>
    <summary>Test Store · no charges</summary><div class="revenuecat-disclosure-content">
    <div class="shop-test-heading"><strong>RevenueCat Test Store · no charges</strong>
    <label>Test account <select aria-label="RevenueCat test account"><option>A</option><option>B</option></select></label>
    <span class="shop-test-summary" data-rc-owned>Connecting…</span><nav class="shop-test-nav">
    <button data-action="shop">Shop</button><button data-action="wardrobe">Wardrobe</button>
    <button data-action="restore">Restore purchases</button></nav></div>
    <details class="shop-test-details"><summary>Test details</summary>
    <p class="shop-test-help">Purchases use RevenueCat's test popup. Clear the local purchase cache, then Restore to verify ownership returns from RevenueCat.</p>
    <button data-action="clear_purchase_cache">Clear local purchase cache</button>
    <p class="shop-test-help" data-rc-id></p></details><p class="shop-test-message" role="status" data-rc-status>Connecting to RevenueCat…</p>
    </div></details>`;
  const disclosure = container.querySelector('[data-rc-disclosure]');
  // Native details remains keyboard/touch accessible. Polling never resets the
  // user's choice; only crossing the mobile breakpoint changes the default.
  disclosure.open = !compactViewport?.matches;
  compactViewport?.addEventListener('change', event => { disclosure.open = !event.matches; });
  const select = container.querySelector('select');
  select.value = new URL(location.href).searchParams.get('account') === 'B' ? 'B' : 'A';
  select.onchange = () => { const next = new URL(location.href); next.searchParams.set('account', select.value); location.href = next; };
  container.addEventListener('click', e => {
    const action = e.target.closest('button')?.dataset.action;
    if (action === 'shop' || action === 'wardrobe') commands('navigate', { page: action });
    else if (action) commands(action);
  });
  return {
    setEnabled(value) { enabled = value; container.hidden = !value; },
    refresh() {
      if (!enabled) return;
      const state = getRuntime()?.__wwShopState;
      if (!state) return;
      container.querySelector('[data-rc-owned]').textContent = `${state.owned_products?.length || 0} packs owned · ${state.store_available ? 'Connected' : 'Connecting'}`;
      container.querySelector('[data-rc-status]').textContent = state.status || 'Ready';
      container.querySelector('[data-rc-id]').textContent = `RevenueCat test customer: ${state.app_user_id || 'connecting'}`;
      for (const button of container.querySelectorAll('button')) button.disabled = Boolean(state.busy);
      select.disabled = Boolean(state.busy);
    }
  };
}
