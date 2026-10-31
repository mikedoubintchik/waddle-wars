# Live local Web preview

## RevenueCat Test Store

The local shop uses the same `CommerceClient` purchase/restore flow as native and web builds, with the official RevenueCat Web SDK and a loopback identity/transport adapter. The server independently re-reads RevenueCat before granting known cosmetics. No local purchase ledger grants ownership.

```sh
npm ci --prefix tools/commerce/web-sdk
python3 tools/dev/web_preview.py --revenuecat
```

Open **http://127.0.0.1:54620/**. The banner says **RevenueCat Test Store · no charges**. Existing Test Store public key is stored outside Git at `build/revenuecat-local/config.json` (`api_key`), or supplied through `WW_REVENUECAT_TEST_KEY`. Production and secret keys are rejected.

1. Buy a bundle in Shop. RevenueCat opens its product popup; choose successful, cancelled, or failed test purchase.
2. Check ownership and Wardrobe unlocks.
3. Under **Test details**, clear only the local purchase cache, then press **Restore purchases**. Ownership is fetched from RevenueCat again.
4. Switch test account A/B to verify account separation; reload or restart the preview to verify persistence. Account IDs persist in ignored `build/revenuecat-local/identities.json`; session tokens stay in memory.

Local saves use `waddle-wars-revenuecat-local`, separate from real players and the offline simulator. Existing free launch releases stay gated. Web restore fetches account ownership; native adapters also ask the platform store to restore transactions. Actual Apple/Google sandbox acceptance remains a separate native-device check.

For an Android emulator candidate, start the same server with an explicit host allowance:

```sh
python3 tools/dev/web_preview.py --revenuecat --revenuecat-android-emulator
```

The native emulator uses `http://10.0.2.2:54620`; Chrome continues using `http://127.0.0.1:54620/`. The flag is off by default, accepts only the configured port and native requests without an Origin header, and keeps the server bound to `127.0.0.1`. It does not enable LAN access or additional browser origins. See [native setup](../../native/REVENUECAT.md) for the copied test candidate and SDK adapters.

Helper/server-code edits require a server restart. Each new publication records `served_html_sha256` from the final HTML bytes alongside the source fingerprint and PCK hash. A restart can reuse an unchanged existing build; verify a fresh publication when testing an exporter or receipt change.

Checks: `python3 -m unittest discover -s tools/dev -p "test_*.py"` and `node --test tools/dev/test_revenuecat_bridge.mjs tools/dev/test_revenuecat_controls.mjs`.

## Native in-game Test Store controls

`tools/dev/revenuecat_native_context.gd` supplies identity, HTTP transport and
debug-only test setup/diagnostics around the shared client.
It requires a debug native export, the exact isolated save identity and an explicit
Test Store setting. It bootstraps the same A/B accounts from the local server and
holds its short-lived bearer only in memory. It does not implement a second
purchase, restore or grant path.

The native app shows a collapsed **Test Store · no charges** chip. Expand it to
select test account A/B or clear the current account's local purchase cache.
These setup actions are disabled while commerce is busy; stale account actions
and old asynchronous identity responses are rejected. Cache clearing preserves
the other account, fish, earned cosmetics and equipped selections. It keeps the
SDK ready and does not contact the provider, delete provider purchases or grant
anything. Collapse the chip to use the normal game.

Native acceptance sequence:

1. Open **MORE → SHOP**. Wait for localized prices and a ready account, then use
   the paid bundle **Buy** action and the actual RevenueCat Test Store popup.
   The fish **VIEW BUNDLE** action is a separate earned-currency path.
2. Check the purchased cosmetics in **PENGUINS** (Wardrobe). A successful SDK
   callback alone is insufficient; ownership must follow server reconciliation.
3. Return to Shop, expand the chip and clear the current account's local purchase
   cache. Check the paid ownership indicators clear while fish/earned items stay.
   Collapse the chip, then press the Shop's **RESTORE PURCHASES**. This invokes
   the same native SDK restore and authoritative backend used by the shared client.
4. Select the other test account and verify its own ownership. Switching accounts
   performs a normal store refresh/reconciliation; opening Shop or relaunching can
   also reconcile. Neither event alone proves the explicit Restore button worked.

The app writes bounded, scalar-only diagnostics automatically to
`user://revenuecat-native-test-evidence.json` and lines prefixed
`[ww-native-commerce]`. These record time/sequence, A/B label, SDK operations,
readiness, paid ownership and earned-state counts/hash. They omit tokens, API
keys, real account IDs, provider payloads and receipts. Collect this allowlisted
channel instead of archiving unfiltered SDK logs. Evidence from Test Store in a
simulator/emulator does not establish Apple/Google sandbox or physical-device
acceptance.

Focused fixture: `tests/revenuecat_native_context_test.tscn`, run headless in a
copied project with `application/config/use_custom_user_dir=true` and a unique
`application/config/custom_user_dir_name` beginning
`waddle-revenuecat-native-contract-`. It rejects ordinary player save locations.
Import the copied project first; use `--headless --audio-driver Dummy --path`
with that copy for both import and the test scene. The fixture supplies SDK/HTTP
results; it checks cache preservation, actual shared Restore dispatch, identity
races, collapsed controls and credential-free diagnostics, not provider UI.

For an authoritative before/after ownership check, use the read-only helper:

```sh
python3 tools/dev/check_revenuecat_provider.py \
  --config build/revenuecat-local/config.json \
  --identities build/revenuecat-local/identities.json \
  --baseline qa_shots/revenuecat-native-ingame-20261013/provider/baseline.json \
  --output qa_shots/revenuecat-native-ingame-20261013/provider/after.json
```

Omit `--baseline` for the first snapshot. Output must be new. The helper only
GETs the existing A/B customers, uses the backend's authoritative entitlement
validation, and saves allowlisted metadata with hashed identities. It never
creates identity files or sends purchases, resets or refunds. The baseline
option checks identity continuity before any GET and records added/removed
ownership. Provider readback supplements the actual in-game evidence; it does
not establish which UI action occurred.

## Offline purchase simulator (optional)

From this checkout, run:

```sh
python3 tools/dev/web_preview.py --local-purchases
```

Open **http://127.0.0.1:54620/** in Chrome. The banner must say **Local purchase
testing · no charges**. The shop uses the existing three draft bundles with
explicit TEST prices. The proposed $1.99 Founder Penguin Pack is not yet an
accepted runtime product.

1. Select a bundle in the game and press **Buy**, then **Continue to payment**.
2. Confirm or cancel in the local test panel. No real payment page opens.
3. Expand **Test controls** to choose success, cancellation, pending, or failure
   for the next confirmation; resolve pending payments, refund purchases, switch
   between test accounts A/B, restore ownership, or add earned fish.
4. Check unlocked items in Wardrobe. Reload to check persistence. Restore clears
   the current account's purchase cache and recovers it from the separate local
   ledger. Reset purchases clears both accounts' simulated purchases while
   retaining fish and fish-earned cosmetics.

The optional adapter is installed only in the copied development project. It
uses `waddle-wars-shop-local` save data and `build/shop-local`; normal preview
and real player saves remain separate. Real authentication and remote API
bridges are removed before startup, and the copied page blocks remote
connections. Production sources and store sales settings remain unchanged.
This verifies local game behavior, not Apple/Google/Stripe billing, receipts,
provider refunds, or store readiness. Keep the page open briefly after a change
so the browser can persist its local storage.

Controls and export checks:

```sh
python3 -m unittest discover -s tools/dev -p 'test_*.py'
node --test tools/dev/test_web_lifecycle.mjs tools/dev/test_shop_controls.mjs
python3 tools/dev/check_local_commerce.py
```

## Standard preview

Run from the repository:

```sh
python3 tools/dev/web_preview.py
```

Open **http://127.0.0.1:54620/** in one Chrome tab. Root coordinates browser use.
The development game is always silent (`--audio-driver Dummy`); production audio
settings and preset remain unchanged. The dedicated `waddle-wars-web-dev` save
identity persists between builds. Existing QA and production saves are not copied.

Changes to scripts, scenes, assets, data, Web boot assets, project configuration or
export presets trigger a debounced cached release export. This is automatic Web
rebuild/restart, not Godot in-place hot swapping: an active run returns to the last menu after a code change.
Menu page, Settings section and wardrobe category restore where supported.

Only complete successful builds publish. Compile failures leave the current game
running; the status strip points to logs. Changes during export discard stale output
and build again. One build process runs at a time. Old game receives `requestQuit`;
the wrapper waits for Godot `onExit` (after engine cleanup), removes its iframe, then
starts one new frame. A20-second teardown timeout blocks automatic replacement and
shows a Retry button, rather than starting overlapping engines. A stuck/crashed tab
may require closing it before reopening the URL. Cleanup does not force Chrome GC.

`build/dev-web/server.json` records PID/URL. `status.json`, `current.json` and
`build-*.log` record actual outcomes. Build directories are immutable and retained
for the local session; stop server before deleting `build/dev-web` to reclaim space.
Do not delete that directory while a preview is loading. Ctrl-C stops the server;
close preview tab to stop its game. For a coordinated multi-file edit, create `build/dev-web/hold-builds` to keep
serving the last working game without rebuilding partial edits. Remove that marker
to resume automatic rebuilds. Helper/server-code edits require restarting the
server. Override port/cache/workspace via `--help`.

Focused checks:

```sh
python3 -m unittest discover -s tools/dev -p 'test_*.py'
node --test tools/dev/test_web_lifecycle.mjs
```

Chrome acceptance: leave dev tab on wardrobe category, edit a source, observe
building→stopping→loading→ready and category restoration. `window.__wwDev.history`
must show exit/removal before the next frame creation; DOM has exactly one iframe.
Introduce and then repair a compile error: current game stays usable, repaired
build publishes. Observe browser/renderer memory across several rebuilds; unit
tests prove lifecycle ordering, not browser memory reclamation.

## Actual Chrome verification —2026-10-08

One comment-triggered refresh completed: quit14:20:15.546UTC →exit16.136 →frame removed16.383 →new frame16.956 →started20.785. One iframe observed. Renderer physical footprint was about953MiB before,1399MiB at8seconds,928MiB at16seconds, then about990MiB while menus were explored. This demonstrates teardown ordering and recovery during one refresh, not universal leak-free behavior. User navigation changed during the trial, so Hats-category persistence was not independently verified. Exact scalar receipt: `build/dev-web/checks/chrome-refresh-receipt.json`.
