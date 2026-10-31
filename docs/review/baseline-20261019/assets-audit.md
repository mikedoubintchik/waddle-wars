# Asset, tool, and test baseline audit — 2026-10-19

Scope: read-only comparison of `/Users/ninja/Fun/waddle-wars` (primary) and
`/Users/ninja/.codex/worktrees/shop-local-purchases/waddle-wars` (released
worktree). Covered `assets/`, `art_src/`, `addons/`, `native/`, `tools/`,
`tests/`, root run scripts, manifests, ignore rules, and installed iOS plugin
receipt. No builds, imports, tests, browsers, network, cleanup, or Git mutations.
This report is the only file written by this audit.

## Recommendation

Retain the released worktree's scoped source set wholesale as the candidate
baseline. No primary-only implementation source, asset, test, or authored input
was found in these directories. Do not overlay primary's older tools, tests,
source manifests, shader, or ignore rules. Root coordination/document overlays
are a separate coordinator audit.

The existing released worktree contains the inspected inputs for ordinary
runtime development. It is not a hermetic clean-machine build package, and its
ignored QA directory contains two exact historical recipes needed to regenerate
independent pose-test oracles. Preserve those recipes before isolating or
retiring work; details below. No fresh build/reproduction certification claimed.

## Inventory evidence

- Excluding `node_modules`, `__pycache__`, and `.DS_Store`: primary has 4,119
  files in the six scoped directories; released worktree has 4,523. Five are
  primary-only; 409 are released-only. File comparisons used SHA-256, not mtime.
- All five primary-only files are
  `art_src/ui/drive_archive_20261007/Waddle-Wars-Imagegen-Assets-20261007*.zip`:
  full delivery ZIP plus four parts, 402,114,233 bytes total. They are archive
  bundles, not required runtime/build inputs. Released `.gitignore` explicitly
  excludes these bundles.
- Full ZIP inspected: 212 of 216 entries match current released paths exactly;
  `ASSET_INDEX.csv` matches the retained file under the archive directory;
  one prompt differs only in trailing whitespace; two licenses are older
  versions of retained, expanded license files. This is source comparison,
  not Drive byte-readback evidence or authorization to delete any archive.
- Primary-only `tools/art/node_modules/gltf-validator` is a local dependency
  installation. Both trees retain identical package and lock files pinning
  `gltf-validator` 2.0.0-dev.3.10. Released checkout lacks this installation;
  `tools/art/README.md` documents `npm ci --prefix tools/art` when authoring
  exports need it. Normal Godot builds do not invoke it.
- Primary-only root `WaddleStoreKit-1.abi.json` is an empty generated
  `NO_MODULE` ABI description; released ignore rules exclude this compiler
  side output. No source overlay needed.
- Nine root capture/performance/QA run scripts match byte-for-byte.
  `run_tests.sh` differs and released version contains newer tests and setup.
- Billing wrapper and font-license differences are trailing whitespace only.
  Four changed prompt files also differ only in trailing whitespace. No
  primary source advantage found in these differences.

## Asset and source completeness

- Both trees: zero Git LFS pointer stubs across `assets`, `art_src`, `addons`,
  and `native`. Released scoped directories contain no file symlinks.
- Released `assets` import sidecars: every declared `source_file` exists.
  `runner_penguin_v1.glb.import` retains its exact source path, lossless animation
  settings, and `scripts/characters/runner_penguin_post_import.gd` binding.
- All 61 local paths inspected in `art_src/runner/source_manifest.json` and
  all 31 in `assets/art/art_manifest.json` exist. All inspected hash pairs
  match: 29 generic source hashes, 10 named source/output/builder/binding hashes,
  and 29 runtime asset hashes. This narrow hash audit is not the art validator.
- Released source manifest adds one authored runner package and 13 explicit
  source-only study records; primary has neither. Keep these and their schema
  changes together with released `tools/art/validate_art.py`.
- Runtime penguin GLB and `art_src/characters/penguin_motion_v1/candidate.glb`
  are byte-identical: 4,064,376 bytes,
  `206632fc655b49dc590caa621b01f2ce83ccd3108ff4a4c82787e0e8a016eef2`.
  Motion source `.blend`, builder, and referenced frame also match recorded
  hashes. Runtime manifest points to this source package.
- Surface rebuild chain is present, including blockout GLB `94f30dc8…`,
  surface-v1 GLB `b21ca532…`, surface-v3 GLB `c895c19f…`, material PNGs and
  prompts, Blender sources, and reference frame. Crucially, durable
  `art_src/characters/penguin_rear_surface_v3/build_inputs/preserved_normals_c380.glb`
  exists and matches
  `c380a0f91dd2149936f9dd6bb5de9a8fb4e2a6631090a8e27e731d47a1a01dc5`.
  Its README/provenance explicitly retain a rejected historical candidate only
  as unchanged-normal/tangent input, not as approved art.
- Surface-v3 metadata retains a historical builder hash; current builder hash
  differs after the durable input-path repair. Adjacent build-input README
  explicitly explains why historical receipts were not regenerated. This
  mismatch alone does not establish missing source or altered delivered GLB.
- Runtime promotion scope documented in
  `tools/art/runtime_promotions/README.md`: reviewed rear runner and DAY water;
  legacy/fallback sources intentionally remain for front/podium, variants, and
  historical review. Do not remove or overwrite old-looking art by filename.
  `runner_day_water_v6.json` and pre-promotion fixtures retain replay provenance.

## Tool/test/native set to preserve

Released-only files include reviewed penguin bake scripts and pose fixtures,
runner tests, surface/motion authoring and import tools, gallery/Studio and
water-review tooling, local commerce/native simulator helpers, and RevenueCat
bridges. These are coherent additions; primary lacks them. Keep updated
`run_tests.sh`, gallery tooling/assets, and revised tests together.

Native legacy StoreKit source is present in both trees. Installed
`ios/plugins/WaddleStoreKit` files are byte-identical across checkouts; all six
source hashes and three artifact hashes match its local build receipt. Android
billing debug/release AARs and install receipt exist. This verifies retained
inputs, not new device authentication, billing, signing, or release acceptance.

RevenueCat source is additional candidate tooling, not proof of activation in
the free native release. `native/REVENUECAT.md` preserves that distinction.
Swift package pins 5.95.0 and revision
`95ad250230efa7fc3e811c158ed264832aed2e79`; Android pins RevenueCat 10.27.1,
Godot 4.7.1 APIs, AGP 8.9.1, and Kotlin 2.1.20. Required platform-specific
binaries/resource bundles are generated separately. No need to copy generated
RevenueCat binaries from primary; no such primary-only source advantage found.

## Explicit reproducibility limits

1. **Historical pose-oracle recipe retention:** both extractors under
   `tests/fixtures/reviewed_waddle_v3` and `reviewed_waddle_v6` require a
   hash-locked original `--reference` recipe. Those exact files are absent
   from both coordinator source inventories. They currently exist only at:
   - `qa_shots/penguin-waddle-reference-20261016/v3/render_reference.py`,
     11,602 bytes, SHA-256
     `1989c9d7b27ead1c1e96106de2cd49ffefd7d868f8d5712c6baa27b4eeac2083`.
   - `qa_shots/penguin-waddle-reference-20261016/v6/render_reference.py`,
     11,263 bytes, SHA-256
     `0631036064378b8bca939f30f82bfeb83393a6e6f950bf856fbbce2a97933a9d`.
   Actual bytes verified against extractor pins. The generated
   `approved_poses.json` files, extraction scripts, runtime bake recipes, and
   runtime animation data remain in source, so ordinary builds/tests do not
   need to regenerate the oracle. Exact independent oracle reconstruction
   still requires those ignored recipes. Preserve via the visual archive gate
   or deliberately add small source-only copies in a separately authorized
   integration. Do not silently substitute the runtime bake as test oracle.
   Evidence: `2026-10-17-waddle-reference-selection-B.json` and
   `2026-10-17-waddle-reference-v6-ready.json` under `docs/review/visual-archive`.
2. **External toolchains/dependencies:** Godot and export templates, Blender
   5.2.0 for art rebuilds, Node/Python, and native platform SDKs/Gradle/Xcode
   remain external prerequisites. Native builders require exact Godot source
   commit `a13da4feb8d8aefc283c3763d33a2f170a18d541` plus generated headers.
   Scripts document these inputs; this audit did not inspect or certify the
   installed tools. NumPy availability affects explicit test skips in
   `run_tests.sh`; a passing full gate must resolve those skips.
3. **Evidence restoration is separate:** Studio documentation records missing
   original October 12 review media. Runtime asset completeness does not repair
   those historical evidence gaps. No archive/CURRENT or Drive status verified.
4. **No execution proof:** local suites, art validation, clean imports, builds,
   fresh native linking, and bit-for-bit source regeneration were intentionally
   not run. This audit establishes source presence and inspected hash parity,
   not a local-validation receipt for push or release.

Audit complete: 100% of assigned read-only comparison; no runtime files changed.

## Minimal source-only retention handoff

Coordinator requested a proposed fix for limit 1 after this audit. No copy or
recipe change was made by this specialist. Retain the two original recipes
byte-for-byte as flat files under
`art_src/characters/reviewed_penguin_reference_recipes/`, named
`render_reference_v3.py` and `render_reference_v6.py`, plus a README recording
original paths/hashes and the following commands. Flat placement preserves
their unmodified `Path(__file__).resolve().parents[3]` root calculation.
Always supply explicit model/output paths; do not edit recipe bytes.

Inspected dependency closure: stdlib plus Blender `bpy`, `mathutils`, and NumPy;
sole file input is the already retained `runner_penguin_v1.glb`. GLB has three
embedded images and no external image/buffer URI. Recipes use no sibling
modules, source images, videos, encode scripts, or hidden filesystem inputs.
Extraction imports recipe functions without calling its rendering `main()`.

From the selected repository root, future coordinated reproduction can use:

```sh
blender --background --factory-startup \
  --python tests/fixtures/reviewed_waddle_v6/extract_reference.py -- \
  --reference art_src/characters/reviewed_penguin_reference_recipes/render_reference_v6.py \
  --model assets/art/characters/runner_penguin_v1.glb \
  --output /ABSOLUTE/NEW/SCRATCH/approved_poses_v6.json
```

Use the corresponding `v3` paths for Draft 3. Requires Blender 5.2.0. Compare
fresh scratch output to retained oracle bytes before making any replacement:

- V3 `tests/fixtures/reviewed_waddle_v3/approved_poses.json`: 102,135 bytes,
  `ce333f0696da195108cec8df8c42abb47a76b17e1476b1b4b1d6f1c98e8ca521`.
- V6 `tests/fixtures/reviewed_waddle_v6/approved_poses.json`: 102,305 bytes,
  `3adf9f399ebdcae7b38360c7c861bc35a5255d5d4a9da9aaea8691e0d9ca1182`.

Existing test execution reads retained oracle JSON directly. Explicit extractor
CLI overrides mean no runtime or test-file change is needed for this retention
fix. These commands were reviewed only, not executed.
