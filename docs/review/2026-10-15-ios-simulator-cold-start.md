# iOS Simulator cold-start verification — October 15, 2026

Three native Simulator launches reached actual Waddle Run gameplay. Each showed
three increasing distance samples with build complete, loading cover removed,
runner active and no recovery. The reboot run used the actual WADDLE RUN button;
Pause and Resume also worked through native input.

| Scenario | Loading cover removed after route request | Runner started after route request | Result |
|---|---:|---:|---|
| Fresh isolated app data | 79.4s | 132.4s | Passed |
| Force-stop and relaunch | 100.5s | 157.6s | Passed |
| Simulator reboot + real menu tap | 82.6s | 135.3s | Passed |

## Fix and limits

Logs and CPU samples identified Apple's software GLES rasterizer spending real
time on geometry and Canvas draws. Separately, final visual/HUD/contact/sky work
finished without updating the loading progress counter. The router also ignored
the last counter once `build_finished` became true. The narrow fix records those
actual completions and observes the last milestone. The existing 30s inactivity,
120s absolute loading limit and recovery latch remain intact.

The verified copied Debug candidate uses explicit `software-raster` preparation:
188×334 rendering presented in the 750×1334 Simulator window, with existing shadow
and MSAA settings off. Logical 800×1422 layout and native touch coordinates remain
unchanged. Quality preset and particles remain high. These settings affect only
the isolated Simulator Test Store candidate; production configuration is unchanged.

This verifies **launch reliability with that Simulator profile**, not full-quality
Simulator performance. Game rendering remains slow (roughly 4–5 seconds per frame
in the initial movement samples), and screenshots visibly lose sharpness. Full-quality
Simulator startup and playable frame rate are not accepted. No physical-device,
purchase/restore or outfit-fit acceptance is added by this task.

One exact stock iOS unsupported-mouse display-server diagnostic occurs at startup.
It also occurs in the unchanged baseline. It remains counted in every report;
these are not zero-error logs. No recovery or other blocking error occurred in
the three accepted launches. The first run used fresh isolated app data; host
driver caches were not erased. Later runs retained app data.

## Local verification and evidence

32 Python test cases and 576 headless assertions passed, with no failures or skips.
The final-phase regression failed before the readiness predicate fix and passed
afterward. Candidate import, official standalone PCK export and signature verification
passed. The preserved ARM64 IOSSIMULATOR Debug engine retained its Mach-O code UUID
when the new standalone PCK and isolated bundle identifier were signed.

- Native acceptance: `qa_shots/ios-simulator-coldstart-20261015/evidence/acceptance.json`
- Original final frames: `native-game-running.png`, `native-paused.png`, `native-resumed.png` in that evidence directory.
- Reproducible preparation: `tools/dev/ios-simulator-software-raster.md`.
- Log analyzer: `tools/dev/analyze_ios_native_run.py` (exact reviewed diagnostic requires explicit opt-in).
- Candidate bundle: `com.blubberandbyte.waddlewars.revenuecatdev.iosfinal20261015`.
- PCK SHA256: `051394a8ac8a236d7a2a6fb12a72c7ddae495224bd7178e1e82e76e93ea23bb2`.
- Final gallery source plan: `7e4eb0065187bd54a6a2b5a5bb1b9e11c5120bd5c2db80ca46a8d6e3d22884e3`.

The dated 67-page web catalogue remains preserved and unchanged; its conservative
134-view refresh is pending. This iOS-only request did not promote old web images
to current captures. A dated supplemental Drive receipt is recorded separately at
`docs/review/visual-archive/2026-10-15-ios-simulator-coldstart.json`; the full-gallery
CURRENT pointer and all predecessor media remain untouched.
