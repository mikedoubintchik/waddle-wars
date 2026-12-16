# Native Test Store simulator runs

Run **one emulator or simulator at a time**. Keep the loopback RevenueCat server
running; wait for an explicit platform handoff before starting the next device.
Use the actual game Shop, Restore Purchases, Wardrobe and Waddle Run controls.
The debug panel only selects test accounts and clears the local purchase cache.

## Android build and install

Prepare a copied debug candidate with `prepare_revenuecat_native.py`, using the
existing prepared native plugin and `http://10.0.2.2:54620`. See
[native setup](../../native/REVENUECAT.md). Synchronize the current shared scripts
and debug context into that candidate before exporting. Preserve earlier APKs
and their receipts; select a new output filename for each revision.

The current candidate lives at
`build/revenuecat-native/android-test-candidate-verified`. Its generated
`android/build/gradle.properties` uses these resource limits:

```properties
org.gradle.workers.max=1
org.gradle.jvmargs=-Xmx2048m
org.gradle.daemon=false
```

Run from the repository root, with the existing Godot Android SDK/JDK/debug-key
configuration. Keep full exporter output in ignored `build/` storage. Monitor
free disk space and stop the owned build if it falls below 2 GiB.

```sh
WW_CANDIDATE="$PWD/build/revenuecat-native/android-test-candidate-verified"
WW_APK="$PWD/build/revenuecat-native/official-context-final/waddle-revenuecat-test-final.apk"

/Applications/Godot.app/Contents/MacOS/Godot --headless --audio-driver Dummy \
  --path "$WW_CANDIDATE" --export-debug Android "$WW_APK"

"$HOME/Library/Android/sdk/build-tools/36.1.0/apksigner" verify --verbose --print-certs "$WW_APK"
"$HOME/Library/Android/sdk/build-tools/36.1.0/zipalign" -c -P 16 -v 4 "$WW_APK"
shasum -a 256 "$WW_APK"

"$HOME/Library/Android/sdk/platform-tools/adb" -s emulator-5554 \
  install --no-incremental -r "$WW_APK"
```

`--no-incremental` selects the verified streamed install route; `-r` preserves
the existing isolated app data. Before launch, read `pm path` for
`com.blubberandbyte.waddlewars.revenuecatdev`, then run device `sha256sum` on its
returned `base.apk` path. Require equality with the local APK hash.

**Never replace a compiled APK asset alone.** Godot Android exports include
`assets/assets.sparsepck`, which records resource lengths and hashes. An earlier
manual refresh replaced a 2,942-byte compiled context with 10,111 bytes while
retaining the old index. Godot consequently read only 2,942 bytes and failed
Zstd token decompression, despite valid ZIP contents and APK signing. The
official exporter regenerated both the script and sparse index. Exact proof:
`qa_shots/revenuecat-native-ingame-20261013/android/sparse-pack-cause-verification.json`.

## Android device lifecycle

The task AVD is `WaddleWarsPlayBillingQA_20261011`; retain its userdata. Its
configured RAM is 2 GB. The following host-GPU command avoids the earlier
CPU-only SwiftShader configuration. Verify the actual graphics driver in the
private engine log, and record any display-size override in the run receipt.

```sh
"$HOME/Library/Android/sdk/emulator/emulator" \
  -avd WaddleWarsPlayBillingQA_20261011 -port 5554 -memory 2048 -cores 4 \
  -gpu host -no-audio -no-snapshot-load -no-snapshot-save
```

After `adb -s emulator-5554 shell getprop sys.boot_completed` returns `1`, verify
the AVD name with `adb -s emulator-5554 emu avd name`. The normal app launcher is:

```sh
"$HOME/Library/Android/sdk/platform-tools/adb" -s emulator-5554 shell am start -W \
  -n com.blubberandbyte.waddlewars.revenuecatdev/com.godot.game.GodotAppLauncher
```

The user explicitly authorized CLI emulator controls for this task. Inspect an
original screenshot before each input. Use `adb exec-out screencap -p` for
unaltered frames and `adb shell input` for the visible game's controls. Preserve
the official RevenueCat popup before choosing its test result. Test account B
uses Cozy Expedition; account A holds the web/iOS purchases.

Keep raw app logs private under ignored `build/`. Archive only the strict
`[ww-native-commerce]` scalar channel and sanitized, necessary error evidence;
never archive API keys, bearer sessions or provider response payloads. Capture
the actual SDK restore event after clearing local paid cache while already in
Shop. Preserve earned fish/cosmetics throughout the test.

Finish with `adb -s emulator-5554 emu kill`, then confirm both the device and its
owned emulator PID are gone before handing the machine to iOS. This retains the
installed app and userdata. If display size/density was overridden for the run,
record the values and reset those overrides before stopping.

## Verified Android reference run

The accepted Android APK is
`build/revenuecat-native/official-context-final/waddle-revenuecat-test-final.apk`
(SHA256 `c94787029f6fd49c600805402a9da24f947f91b7640f05cc9b2eb83246df990c`).
Its native debug context is
`a0b5c29e5ac70f8fafed348a4d96ef4993fe764c32bf6633b75c402ec72df7ec`;
the shared SDK adapter is
`ebba52d71e335227852df8cd485e13c0ef5c8b89db4d45acd2444bd6f6b5056c`.
The debug account panel hides during RunnerGame, including pause and results,
so normal game controls remain visible. Android Java singleton method discovery
uses `has_java_method("dispatch")`; Apple retains normal method discovery.

Actual Shop tests passed cancel and failure without grants, Cozy purchase,
local purchase-cache clear followed by the real Restore Purchases button,
account isolation, all three Cozy cosmetics equipped, and a moving run with
normal Pause. At the recorded baseline, A owns all three packs and B owns Cozy
only; subsequent Test Store transactions can change that state. Do not infer
ownership from an earlier receipt or reset provider/customer data automatically.

The emulator's first cold run reached the existing loading recovery after
127.926 seconds, with 76/144 initial visuals completed. One ordinary Retry
presented gameplay after 67.326 seconds. A new process, retaining the app's
shader cache and unchanged graphics settings, presented gameplay in 24.088
seconds and reached 426 metres before the visible Pause button was used.
This validates the retained-cache local workflow; it does not establish reliable
fresh-device cold startup. No timeout or renderer settings were weakened.

Exact source, APK, provider, scalar-event, original image/video and load-timing
bindings live in
`qa_shots/revenuecat-native-ingame-20261013/android/android-native-e2e-receipt.json`.
The emulator was then stopped with its installed app, userdata and shader cache
retained before the iOS handoff. Never start both devices together.

## iOS simulator build and install

For current simulator QA, start at repository root and use only the task's
existing iOS 27.x device. If it or the runtime is unavailable, stop rather than
switching devices or downloading a runtime.

```sh
: "${WW_DEVICE:?Set WW_DEVICE to the task's iOS 27.x simulator UUID}"
python3 tools/dev/ios_simulator.py --device "$WW_DEVICE" check || exit 1
```

The installed Godot 4.7.1 iOS template contained an x86_64 simulator engine,
despite its framework metadata advertising ARM64. The prior iOS simulator test
required ARM64. Build genuine ARM64 simulator archives from unmodified
Godot commit `a13da4feb8d8aefc283c3763d33a2f170a18d541`; never relabel another
architecture, a device binary, or a Release binary as Debug.

The existing isolated source and SCons environment are under
`build/revenuecat-native/godot-ios-simulator-source` and `ios-engine-tools`.
The historical successful build used Xcode 26.6, iPhoneSimulator SDK 26.5 and one worker:

```sh
WW_ROOT="$PWD"
cd "$WW_ROOT/build/revenuecat-native/godot-ios-simulator-source"
"$WW_ROOT/build/revenuecat-native/ios-engine-tools/bin/python" -B -m SCons \
  platform=ios target=template_debug arch=arm64 simulator=yes production=no \
  dev_build=no dev_mode=no debug_symbols=no threads=yes precision=single lto=none -j1
cd "$WW_ROOT"

python3 tools/dev/package_ios_revenuecat_simulator.py \
  --engine-bin build/revenuecat-native/godot-ios-simulator-source/bin \
  --base-template "$HOME/Library/Application Support/Godot/export_templates/4.7.1.stable/ios.zip" \
  build/revenuecat-native/ios-simulator-debug-template.zip
```

Choose a new template destination if it already exists. The helper verifies
every archive platform record and advertises only the real ARM64 simulator
Debug engine and camera archives. Stock `template_debug` defaults to `-O2`;
`production=no` does not mean an unoptimized engine.

Build RevenueCat separately with `tools/release/build_ios_revenuecat.py`, using
`--variant simulator --architecture arm64 --mode debug` and then `--mode release`
into separate new destinations. The helper passes the genuine Debug Swift
configuration required by RevenueCat Test Store; retain its resource bundle
and assemble the plugin as described in `native/REVENUECAT.md`.

Use `prepare_revenuecat_native.py --platform ios` with that plugin,
`--api-base http://127.0.0.1:54620`, test account A, and the existing public team
ID. Only in the copied candidate, select the custom simulator Debug template,
disable the device-only `WaddleStoreKit` plugin, and enable local networking in
Info.plist. Preserve production auth and export settings in the source project.
Use the isolated `.revenuecatdev` bundle and custom test save directory. Copy the
current shared adapter and native debug context before every official export.

The current copied candidate is `build/revenuecat-native/ios-test-candidate-ingame`.
Use a new export/output directory for each revision and preserve prior receipts:

```sh
WW_IOS="$PWD/build/revenuecat-native/ios-test-candidate-ingame"
mkdir -p "$WW_IOS/build/ios-final"
/opt/homebrew/bin/godot --headless --audio-driver Dummy --path "$WW_IOS" \
  --export-debug 'iOS RevenueCat Local Test' "$WW_IOS/build/ios-final/WaddleRevenueCatTest.zip"
xcodebuild -project "$WW_IOS/build/ios-final/WaddleRevenueCatTest.xcodeproj" \
  -scheme WaddleRevenueCatTest -configuration Debug -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath "$WW_IOS/build/xcode-derived-final" -jobs 1 \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO ARCHS=arm64 ONLY_ACTIVE_ARCH=YES build
```

Verify the resulting app executable is ARM64/IOSSIMULATOR and its RevenueCat
resource bundle exists. Use `python3 tools/dev/ios_simulator.py --device "$WW_DEVICE"`
with `bootstatus`, `install <app-path>`, and `launch <bundle-id>`. `install`
replaces only the isolated bundle while preserving userdata. Never erase the
simulator. Record the app tree hashes, device UUID/runtime/model, source hashes
and observed UI results. Use the same launcher with `screenshot <output-path>`
for original screenshots. Point the authorized local Maestro driver at the same
validated UUID; do not auto-detect devices. Use `shutdown` before handing the
machine to Android.

The stock iOS simulator engine explicitly disables Metal/Vulkan and uses
OpenGL Compatibility. A 1206×2622 run timed out. A subsequent sample on the recovery screen
found its main thread inside `RasterizerSceneGLES3::_draw_sky` and Apple's
`GLRendererFloat` software rasterizer; a later covered-load sample found canvas
software rasterization. These identify observed rendering hot paths, not proof
of the exact timeout cause, a commerce failure, or a shader compiler deadlock. Preserve the normal
loading watchdog; record any normal graphics settings or smaller supported
simulator used for a subsequent run.

## Optional iOS software-GL simulator profile

The stock Apple simulator's software OpenGL path may exceed the normal loading
budget while completed shader/geometry work continues. An explicit preparation
option creates a reproducible simulator accommodation:

```sh
python3 tools/dev/prepare_revenuecat_native.py --platform ios \
  --plugin "$WW_IOS_PLUGIN" --ios-team "$WW_IOS_TEAM" \
  --api-base http://127.0.0.1:54620 --account A \
  --ios-simulator-profile software-gl \
  build/revenuecat-native/ios-test-candidate-software-gl
```

Use an existing compiled simulator plugin and public team ID for those variables.
Then follow the genuine ARM64 Simulator Debug export/install recipe above. The
default preparation stays unchanged; Android rejects this option before writing.
The generated receipt records exact helper hashes and starts with
`native_profile_verified=false`; compilation is not runtime acceptance.

This profile preserves the tested half-resolution helper bytes: main viewport
3D scale 0.5 with bilinear scaling, native-resolution UI, original geometry and
all shared purchase code. The copied SceneRouter subclasses the production
script and overrides only completed-work deadline renewal. Covered Waddle Run
gets a 300-second total cap; other routes retain 120 seconds. Initial and
unchanged-work inactivity remain 30 seconds. Recovery, actual draws, clocks,
progress, manual Retry and gameplay remain inherited. A blocked synchronous
draw cannot be interrupted; the watchdog checks when processing resumes.

Activation requires iOS Debug inside a simulator, isolated custom test userdata,
RevenueCat Test Store, and the exact explicit render/loading profiles. Device,
release and default preparations retain production loader behavior. The copied
project enforces custom-userdata isolation; the loader independently checks it.
Never claim this profile validates production startup speed or physical-device
graphics/performance. Preserve original timeout receipts and bind any successful
native run to this accommodation, its actual cold time and exact app/helper hashes.

## Acceptance

Signing, installation and compilation are separate from runtime acceptance.
Record the exact APK hash, frozen source fingerprint, device settings, cancel
and failure without grants, successful purchase, explicit SDK restore, account
isolation, relaunch persistence, equipped paid cosmetics and visible gameplay.
Keep earlier failed-build receipts clearly marked as failed.
