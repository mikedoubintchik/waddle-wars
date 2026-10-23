# Shared RevenueCat commerce

`scripts/commerce/commerce_client.gd` owns purchase, restore, account changes,
server reconciliation and the paid cosmetic overlay on every platform.
`revenuecat_adapter.gd` uses the same JSON request/response protocol with the web
SDK or a native `WaddleRevenueCat` singleton. Provider callbacks do not grant
items. Only an authenticated backend RevenueCat readback can change the paid
cache. Fish and earned cosmetics stay separate.

The existing free native release remains unchanged. No RevenueCat binaries,
keys, plugin registration or capability flags are installed in its exports.
Existing WaddleStoreKit authentication remains intact.

## Protocol

Web: `WaddleRevenueCat.dispatch(requestJSON, callback)`; callback gets one JSON
string. Native: singleton `dispatch(requestJSON)` emits `completed(responseJSON)`.
Every request includes `request_id` and `operation`. Responses include matching
`request_id`, boolean `ok`, optional `error`, and optional boolean `cancelled`.

- `configure`: `config` has `api_key`, account-bound `app_user_id`, `offering_id`,
  and `products` mapping game catalogue IDs to provider product IDs.
- `offerings`: returns `prices` mapping known catalogue IDs to SDK-localized price.
- `purchase`: takes catalogue `product_id`; the SDK displays its payment UI.
- `restore` / `customer_info`: refresh SDK state; game grants still require server.

Build settings select `commerce/provider="revenuecat"`. Test Store additionally
requires `commerce/revenuecat_test_mode=true` and an isolated save identity.
Backend endpoints are `/revenuecat/config` and `/revenuecat/reconcile`, through
CommerceClient's existing authenticated transport. SDK configuration must return
the authenticated game user's exact ID. Use platform public SDK keys only;
secret RevenueCat API keys must never reach game configuration.

## Apple SDK bridge

The Swift package pins official RevenueCat 5.95.0, including its revision in
`Package.resolved`. It calls actual `Purchases.configure`, `logIn`, `offerings`,
`purchase(package:)`, `restorePurchases` and `customerInfo` APIs. The adjacent
Objective-C++ plugin exposes Godot's shared protocol.

Build into a new directory outside runtime sources, using generated headers for
the exact Godot 4.7.1 engine:

```sh
python3 tools/release/build_ios_revenuecat.py \
  --godot-source /absolute/godot-4.7.1-source \
  --variant simulator --architecture arm64 --mode debug \
  /absolute/new/WaddleRevenueCat-debug
```

For an isolated candidate, build its needed debug/release variants and put both
libraries, the `.gdip`, and `RevenueCat_RevenueCat.bundle` in its own
`ios/plugins/WaddleRevenueCat/`. Match engine architecture and enable the plugin
only in that candidate's export preset. Godot's multi-target plugin loader
expects both archive filenames; never substitute a debug binary for a release
binary or a simulator library for a device library. The RevenueCat resource
bundle is required in the app bundle, including its privacy manifest.

Test Store requires a **debug** app and source-built debug SDK. Neither this
bridge nor its build helper enables RevenueCat's dangerous release override.
TestFlight uses platform Apple keys with Apple sandbox, not a Test Store key.
Native accounts and commerce capabilities, authenticated backend setup and actual
simulator/device purchase acceptance remain required before a native launch.

## Android SDK bridge

The Kotlin library pins official RevenueCat 10.27.1 and Godot 4.7.1 compile APIs.
Build `native/android/WaddleRevenueCat` with JDK17+, Android SDK36 and Gradle8.11.1:

```sh
gradle --no-daemon --max-workers=2 -p native/android/WaddleRevenueCat assembleDebug assembleRelease
```

Prefer a copied project under ignored build storage. Copy `addon/` to the isolated
candidate's `addons/WaddleRevenueCat/`, then copy each resulting AAR to
`bin/debug/WaddleRevenueCat-debug.aar` and `bin/release/WaddleRevenueCat-release.aar`.
Enable that addon only in the candidate. Its export plugin includes the exact
RevenueCat Maven dependency, because an AAR does not bundle its dependencies.
Keep the purchase activity's launch mode `standard` or `singleTop`.

For a RevenueCat candidate, exclude the legacy `GodotGooglePlayBilling` export
addon: it pins a different Play Billing major version and must not override
RevenueCat's dependency. Keep the legacy source and production export unchanged.
Native Test Store keys require a debuggable app; Play test tracks require the
platform Google key and a licensed sandbox tester.

## Isolated native identity and backend

`tools/dev/revenuecat_native_context.gd` overrides only identity and HTTP transport.
It requires a debug native export, the exact isolated save identity and an explicit
Test Store setting. It bootstraps the same A/B accounts from the local server and
holds its short-lived bearer only in memory. It does not implement a second
purchase, restore or grant path.

After assembling both native plugin artifact variants, prepare a separate project:

```sh
python3 tools/dev/prepare_revenuecat_native.py --platform android \
  --plugin /absolute/prepared/WaddleRevenueCat-addon \
  --api-base http://10.0.2.2:54620 --account A /absolute/new/native-rc-test
```

For iOS use `--platform ios`, `--api-base http://127.0.0.1:54620`, the prepared iOS
plugin directory and `--ios-team` with the existing public team ID. The helper
does not build or install an app. Its generated bundle ID has `.revenuecatdev` to
preserve the installed game. Match the preserved iOS auth plugin's architecture
to the simulator engine before linking; do not link its existing device archive
into a simulator app. Enable local cleartext networking only in this debug app.
Android additionally requires explicit emulator-host allowance on the loopback
test backend. No public interface, production resource or live payment is enabled.

Compilation proves SDK API/link integration only. It does not prove native
purchase UI, server reconciliation on device, store sandbox acceptance, or release
readiness. Record those separately; never promote browser Test Store success to
physical-device or App Store/Play verification.

Sources: [Test Store](https://www.revenuecat.com/docs/test-and-launch/sandbox/test-store),
[Apple SDK](https://www.revenuecat.com/docs/getting-started/installation/ios),
[Android SDK](https://www.revenuecat.com/docs/getting-started/installation/android).
