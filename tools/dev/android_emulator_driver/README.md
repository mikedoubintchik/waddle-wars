# Local Android Emulator Metal workaround

On this Apple Silicon Mac, Android Emulator 36.5.11's gfxstream forces MoltenVK argument buffers off. The full game then exceeds the discrete Metal sampler limit. This small, opt-in host interposer keeps argument buffers enabled for this emulator process. It does not edit the SDK, APK, game, renderer settings, purchases or saves.

This is a local diagnostic workaround for an upstream driver limitation, **not official emulator support or production/physical-device certification**. Upstream disables this feature for bug 364055067. Keep the workaround explicit and review actual game rendering after emulator/driver updates.

## Start the existing test emulator

From the repository root, with the current emulator stopped normally:

```sh
python3 tools/dev/android_emulator_driver/launch.py \
  --enable-metal-argument-buffers --avd WaddleWarsPlayBillingQA_20261011
```

The launcher compiles and tests the small helper if necessary, then starts the existing AVD with the accepted local flags: host GPU, no snapshot load/save, no boot animation/audio, 2,048 MiB RAM and four cores. It refuses when an emulator already runs, and holds a per-user lock against a second launcher. A manual launch outside this tool can still race the process check; do not run competing launch commands.

It launches only the emulator. It does not start the game or backend, install an APK, create an AVD, wipe app data, reset purchases, switch renderer or silently fall back. Keep the separately configured native Test Store backend running as needed. Ctrl-C/termination signals forward to the owned emulator process group; its exit status is preserved.

### Show the existing AVD inside Android Studio

Open Android Studio's **Running Devices** tool window and keep **Settings > Tools > Emulator > Launch in the Running Devices tool window** enabled. With the current emulator stopped normally, launch:

```sh
python3 tools/dev/android_emulator_driver/launch.py \
  --enable-metal-argument-buffers --avd WaddleWarsPlayBillingQA_20261011 --embedded
```

`--embedded` adds only `-qt-hide-window -grpc-use-token -idle-grpc-timeout 300`, the [documented Android Studio embedding flags](https://developer.android.com/studio/run/emulator-commandline). Studio discovers same-user running emulator registrations and identifies embedded emulators by `-qt-hide-window` ([EmulatorId](https://android.googlesource.com/platform/tools/adt/idea/+/230c5f73deca7c6a8b637212a0367e5327e0d7de/streaming/src/com/android/tools/idea/streaming/emulator/EmulatorId.kt#37), [RunningEmulatorCatalog](https://android.googlesource.com/platform/tools/adt/idea/+/230c5f73deca7c6a8b637212a0367e5327e0d7de/streaming/src/com/android/tools/idea/streaming/emulator/RunningEmulatorCatalog.kt#307)). Token authentication stays enabled. The graphics workaround remains scoped to the emulator child process; Studio needs no injected environment. Omitting `--embedded` preserves the standalone window. These flags apply at startup, so a running standalone emulator must be stopped normally before switching modes. Keep Studio open to connect before the 300-second idle timeout.

Confirm the actual AVD appears in Running Devices and verify the MoltenVK log below. The documented attach mechanism and mocked launcher tests do not establish successful rendering on this machine.

`--sdk` may select another installed SDK, and `--output` may select another ignored directory beneath this repository's `build/`. Only macOS ARM64 is supported by this helper. Existing `ANDROID_USER_HOME`/`ANDROID_AVD_HOME` are respected. The launcher rejects an inherited `DYLD_INSERT_LIBRARIES` rather than combining unknown injected libraries.

## Verify the driver

Command-local environment is exactly:

- `WW_EMULATOR_METAL_ARGUMENT_BUFFERS=1`
- `ANDROID_EMUGL_VERBOSE=1`
- `DYLD_INSERT_LIBRARIES=<generated helper path>`

Require the actual MoltenVK log to say `Descriptor sets binding resources using Metal3 argument buffers` (or Metal argument buffers), then verify the real game has no shader/resource errors or missing/corrupt graphics. Environment values or fixture tests alone do not prove effective GPU behavior. To reverse the workaround, stop the emulator normally and launch without this tool; no SDK restoration is necessary. Never put injection variables in a shell profile or global configuration.

## Rebuild and check without starting an emulator

```sh
python3 tools/dev/android_emulator_driver/build.py
python3 -m unittest discover -s tools/dev/android_emulator_driver -p 'test_*.py' -v
```

The exact reviewed C source only changes `setenv("MVK_CONFIG_USE_METAL_ARGUMENT_BUFFERS", "0", overwrite)` to value `1` when opt-in is exactly `1`. All other requests and libc overwrite/error semantics pass through unchanged. It produces no logs. Seventy-five C fixture checks cover the opt-in and forwarding boundaries; launcher tests mock all process starts.

Generated binaries and receipts stay under ignored `build/`. Historical accepted dylib/APK hashes and native evidence live in the dated QA preservation supplement; rebuilding may produce a different dylib hash because the Mach-O install name contains its output path. The source hash, build receipt and new actual runtime checks establish that new artifact's provenance. The historical native acceptance does not automatically accept later driver versions.
