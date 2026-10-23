# iOS Simulator software raster profile

This opt-in Debug profile addresses the Simulator's software OpenGL raster cost.
It does not enable Metal, represent physical-device performance, or establish a
successful cold start merely by preparing the project. Preserve native timing,
input and visual evidence for the exact candidate that is tested.

Prepare a **new copied candidate**, using the existing genuine ARM64 Simulator
plugin and public Apple team ID:

```sh
python3 tools/dev/prepare_revenuecat_native.py \
  --platform ios --plugin "$WW_SIMULATOR_PLUGIN" --ios-team "$WW_APPLE_TEAM" \
  --api-base http://127.0.0.1:54620 \
  --ios-simulator-profile software-raster \
  --ios-simulator-raster-scale 0.25 \
  build/revenuecat-native/ios-simulator-raster-candidate
```

The allowed raster factors are `0.25` (default) and `0.5`. Both Canvas and 3D
render at the reduced root-target resolution, then present to the original
window. Logical layout, Window stretch and input coordinates remain unchanged.
Rounded target dimensions determine the effective transform on each axis.

The helper also applies two existing public settings: `display/shadow_quality`
and `display/msaa` become `off`. These persist only in the isolated test save;
removing the helper does not reset that save. While active, the profile keeps
those two settings off. The quality preset, particles, 3D scale, assets and
shader source remain unchanged. Expect reduced raster sharpness, absent dynamic
shadows and no MSAA. Record those limitations with native acceptance.
The Simulator still uses software GLES and may render slowly; this profile is
not a claim of physical-device graphics or frame-rate parity. The default stays
at `0.25` for cold-loading headroom. Half resolution remains an explicit option,
not the recommended default.

After the first valid raster application, one `[simulator_raster] activated`
JSON log records the profile, requested scale, actual backing/target dimensions,
and applied shadow/MSAA values. Subsequent frames and resizes do not repeat it.

Activation requires iOS Debug, `SIMULATOR_UDID`, the exact profile marker,
RevenueCat Test Store mode, the isolated custom save, Compatibility renderer,
and a nonembedded `canvas_items`/`expand` root Window. The production router
retains its 30-second inactivity and 120-second total deadlines. Default
preparation and the older `software-gl` option are separate and unchanged.

Focused preparation checks:

```sh
python3 -m unittest discover -s tools/dev -p test_prepare_revenuecat_native.py -v
```

`test_ios_simulator_raster_profile.tscn` is the focused headless contract. Run it
in a minimal copied project containing that scene and its two scripts, with
custom save name prefixed `waddle-simulator-raster-contract-`. It checks guards,
coordinate math, resize, pause, restoration and permitted settings calls using
a fake settings node and captured RenderingServer writes. It cannot validate
native pixels, touch delivery or cold-start speed. Those require the actual
Simulator with unchanged deadlines; no rebilling is needed for this profile.
