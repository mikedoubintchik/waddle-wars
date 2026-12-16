# Local Test Store preview in iOS Simulator WebKit

Wait for the coordinator's successful Simulator Safari probe of
`http://127.0.0.1:54620/` before building or installing. For that probe and the
rest of QA, use an existing iOS 27.x device selected by the coordinator. The
launcher stops if that device or runtime is missing; it downloads nothing. Run
only one simulator or emulator at a time. Keep the local RevenueCat server available.

```sh
: "${WW_DEVICE:?Set WW_DEVICE to the task's iOS 27.x simulator UUID}"
python3 tools/dev/ios_simulator.py --device "$WW_DEVICE" bootstatus || exit 1
python3 tools/dev/ios_simulator.py --device "$WW_DEVICE" openurl http://127.0.0.1:54620/
```

This host loads the exact existing local preview shell and its current Godot
Web export. It adds no scripts, purchase handling, SDK, account, entitlement,
save data, rendering settings or loader-policy override. Existing shell A/B
account controls, official RevenueCat JS Test Store popup, shared CommerceClient,
and authoritative local backend remain responsible for purchases and restores.
It uses a separate persistent WebKit container and bundle ID
`com.blubberandbyte.waddlewars.revenuecatwebdev`; the native Godot test app and
its saved data remain separate.

The Swift source deliberately refuses non-Debug or non-Simulator compilation.
Navigation stays at the exact loopback origin; existing page CSP permits the
RevenueCat HTTPS service calls. Local HTTP is declared with the local-network
ATS key plus an exact `127.0.0.1` exception. No broad arbitrary-load setting.

## After Safari succeeds

From repository root, choose a previously nonexistent output directory:

```sh
python3 tools/dev/ios_simulator.py --device "$WW_DEVICE" check || exit 1
python3 tools/dev/ios_webview_host/build.py \
  build/ios-revenuecat-webview-host/output-v2
```

This compiles a small UIKit/WebKit executable using the already installed Xcode
Simulator SDK and ad-hoc signs it. No Xcode project, package installation,
Capacitor setup, native RevenueCat dependency or Godot rebuild is involved.
The build receipt records the command, source hash, app hashes and Simulator
platform check. It never installs or launches anything.

Only after a platform handoff, use the already chosen task simulator. Preserve
existing devices and app data; do not erase or uninstall either native test app:

```sh
python3 tools/dev/ios_simulator.py --device "$WW_DEVICE" install \
  build/ios-revenuecat-webview-host/output-v2/WaddleRevenueCatWebView.app
python3 tools/dev/ios_simulator.py --device "$WW_DEVICE" launch \
  com.blubberandbyte.waddlewars.revenuecatwebdev
```

Launch requires that the coordinator has already booted the selected device.
Inspect an original screenshot before UI actions. Test actual Shop purchase
popup, cancel/failure/success if an unowned product remains, clear-local-cache
then the actual Shop Restore Purchases button, earned-fish preservation, outfit
equip, actual Waddle Run movement and Pause. Record the preview's actual build
ID/PCK hash with screenshots; this host follows the server's current immutable
export and does not pin a prior build. Do not infer purchases from visual QA
outfit fixtures. No auto-reset/refund/new-customer code is provided.

## Evidence limits and existing pattern

Success would cover **iOS Simulator WebKit + Godot Web + RevenueCat JS Test
Store**, using the same shared commerce logic as desktop web. It would not prove
native Godot, RevenueCat Swift SDK, Apple StoreKit sandbox, physical iOS graphics
or production purchases. The previous native Godot software-OpenGL cold-load
failure remains unresolved and its receipts remain valid. WKWebView may still
expose WebGL memory, touch-layout, or loader issues; Safari success is the first
gate, and host behavior still needs actual verification.

Chancey already selects `@revenuecat/purchases-js` for native builds configured
with `test_` keys inside its Capacitor WebView:
`/Users/ninja/Work/chancey/chancey-app/src/services/purchasesService.ts:166`.
Its platform-routing test confirms no native SDK configuration for that case:
`purchasesService.test.ts:197`. Daily iOS workflow uses the existing development
server through the guarded `npm run cap:run:ios` in its package scripts.

Waddle already has everything below the container:

- `tools/dev/shell.mjs`: local config bootstrap, same-origin game iframe and A/B context.
- `tools/dev/revenuecat_context.gd`: local identity/transport; inherits shared CommerceClient.
- `web/commerce/revenuecat_bridge.mjs`: official JS configure/purchase/customer-info operations.
- `tools/dev/web_preview.py`: RevenueCat-only CSP, loopback server, immutable exports.
- `export_presets.cfg:135`: Web threads disabled; no SharedArrayBuffer requirement.

Apple references: [WKWebView](https://developer.apple.com/documentation/webkit/wkwebview),
[local network ATS](https://developer.apple.com/documentation/bundleresources/information-property-list/nsapptransportsecurity/nsallowslocalnetworking).

The byte-identical Swift host was compiled and signed for ARM64 iOS Simulator
with SDK 26.5. Its original build and receipt remain under
`build/ios-revenuecat-webview-host/output-v1/`. The helper and Swift sources here
are the durable copies; `build.py` locates `Host.swift` beside itself, so the
command above works from this location. Choose a new output directory for each
build. Compilation alone does not establish gameplay or purchase acceptance;
record those outcomes separately against the actual served Web build.
