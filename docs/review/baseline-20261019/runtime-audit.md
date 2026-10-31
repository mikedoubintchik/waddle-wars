# Runtime baseline audit — 2026-10-19

Read-only comparison completed. Only this report was written. No runtime edits, builds, tests, browser/device actions, cleanup, Git mutations, or remote writes.

**Conclusion:** use the exact dirty release worktree runtime as the integration source. Within the assigned text-runtime scope, no primary-only newer/useful change needs porting. Primary has 22 older/different files and lacks 16 release files; 355 files match. Replacing release runtime with primary versions would remove accepted work. This finding does not classify primary-only tooling, documentation, or assets outside this scope.

## Source identity

- Primary (`P`): `/Users/ninja/Fun/waddle-wars`, HEAD `737a1c81b45308cd2a57e8063a059bb56ad36f31`, dirty.
- Release worktree (`R`): `/Users/ninja/.codex/worktrees/shop-local-purchases/waddle-wars`, HEAD `dcb6fb79a39726d3f73eac5e20d9114ab1124cfe`, dirty.
- Assigned comparison: all text files under `scripts/`, `scenes/`, `data/`, `shaders/`, plus `project.godot` and `export_presets.cfg`, including untracked files and `.uid` sidecars. P has 377 files; R has 393. No scene differences, no primary-only files.
- Independently recomputed full gallery SCOPE, exactly following `tools/qa/gallery_iteration.py` exclusions: R has 1,282 files and fingerprint `ef62fcb531cbc501436bc5b14cedad8ad5ec7924e72f069d4e5979aa046324bc`; P has 1,249 files and fingerprint `588fd7b3c245de1f5e591f5fbb67477491cdeffddf573445a15e418b673dca98`.
- R has **zero differences** against the accepted October 17 source manifest and web hotfix release receipt. P differs in 59 paths across full gallery SCOPE. No unexplained post-release runtime drift exists in R within that scope.
- Full hashes are retained in this directory's `primary-runtime.json` and `release_worktree-runtime.json`. Those inventories include asset/addon/native/web differences outside the bounded text comparison below.

## Latest accepted gallery

Latest local accepted manifest is newer than the pointer currently recorded in `ACTIVE_STATE.md`/`ORCHESTRATION.md`:

`R/qa_shots/android-web-hotfix-parity-20261017/gallery/manifest.json`

- Generated `2026-10-17T20:44:50.816896+00:00`.
- Plan `d20fe87c51a029d86b4b168e142cc524341e928c2f59ddaed2cb6f0003d90a55`.
- 67 pages, 134 accepted entries, zero pending, zero fresh captures. Counts checked from actual entries.
- Manifest SHA-256 `8c93da9bfd02acbbd41ffd907c8ae70fe7765e65cfc628c4a2a2adfdf43cb448`.
- Source manifest: `R/qa_shots/android-web-hotfix-parity-20261017/plans/d20fe87c51a029d86b4b168e142cc524341e928c2f59ddaed2cb6f0003d90a55/source-end.json`.
- Source manifest SHA-256 `6f2845c6f12215e411aee4c6ebf4954eb48765a6fcaea449258554da63e863cf`, matching the gallery's recorded `sources.source_end_sha256`; captured `2026-10-17T20:41:42.050830+00:00`.
- Its file map equals the earlier web-hotfix source map exactly. Fingerprint remains `ef62fcb531cbc501436bc5b14cedad8ad5ec7924e72f069d4e5979aa046324bc`.

Latest fresh capture collection remains `R/qa_shots/browser-input-avalanche-leaderboard-20261017/gallery/manifest.json`, generated `2026-10-17T06:19:14.771782+00:00`: six fresh views, 128 verified reused views. Its source manifest is `plans/f131f8b8e18f6a1efbf2c40c49ec8371088c93cb2c541de3dd8ded788640229b/source-end.json`. The later Android gallery reuses this accepted evidence; it is not a second fresh browser capture pass.

`R/docs/review/visual-archive/2026-10-17-android-web-hotfix-parity.json` explicitly binds the same fingerprint to Android 1.1.0 (46). `2026-10-17-android46-production-publication.json` binds publication to the same signed AAB hash (`df1895d9f59a7a45c1c2267850d1e8f137dc3f7bc4f12a4075cebee922f1d15e`). These are dated receipts, not fresh live-store verification.

## Every differing text path

Disposition is **retain R** in every row. `M` means present in both but different; `A` means missing in P. Evidence keys follow the table. No conclusion depends on filesystem modification time.

| Path | Kind | What primary would lose / provenance |
|---|---|---|
| `data/art/course_profiles/runner_day.tres` | M | Reviewed DAY sky and reduced sun energy; R exactly matches integration commit C. |
| `data/art/fragments/README.md` | M | Runner-character authored-package contract and historical-study provenance; R matches C. |
| `data/art/fragments/runner_painted_v1.json` | M | Correct reviewed water shader hash; R matches C. |
| `data/art/fragments/runner_penguin_v1.json` | A | Reviewed rear character package binding; R matches C. |
| `data/art/runner_penguin_waddle_v3.tres` | A | Earlier gait resource preserved in R. Historical, not current gait selection; G6 loads v6. |
| `data/art/runner_penguin_waddle_v6.tres` | A | Approved draft-6 gait animation resource; W. |
| `export_presets.cfg` | M | Web experimental virtual keyboard enabled; K. P matches pre-hotfix C. |
| `project.godot` | M | Version 1.1.0, Android frame-pacing workaround, Android-specific mobile renderer instead of broad mobile Compatibility override; N/V. P matches C. |
| `scripts/characters/penguin_apparel.gd` | M | Reviewed-model apparel fits, knit fabric, outward mesh winding, idle scarf transform reset; O. P matches C. |
| `scripts/characters/penguin_visual.gd` | M | Reviewed runner backend, pose/motion/socket integration, species support; C/O/W. No primary-only behavior improvement found. |
| `scripts/characters/reviewed_penguin_gait.gd` | A | Draft-6 gait installation and slide legs; W, loads `runner_penguin_waddle_v6.tres`. |
| `scripts/characters/reviewed_penguin_gait.gd.uid` | A | Gait resource identifier; accepted source inventory. |
| `scripts/characters/reviewed_penguin_variants.gd` | A | Emperor/Little Blue/Rockhopper/Macaroni reviewed-model variants; O. |
| `scripts/characters/reviewed_penguin_variants.gd.uid` | A | Variant resource identifier; accepted source inventory. |
| `scripts/characters/reviewed_runner_penguin.gd` | A | Reviewed model, fitted accessories, gait cadence multiplier 2.0, floor and pose behavior; C/O/W. Approved SHA `edaa8f11101556f9e4789d61d3b9b577ad812577b6eba19f35bde704e02a7af6`. |
| `scripts/characters/reviewed_runner_penguin.gd.uid` | A | Reviewed renderer identifier; R matches C. |
| `scripts/characters/runner_penguin_post_import.gd` | A | Imported animation-track contract checks; R matches C. Referenced by the GLB import recipe. |
| `scripts/characters/runner_penguin_post_import.gd.uid` | A | Importer identifier; R matches C. |
| `scripts/characters/runner_surface_post_import.gd` | A | Shared surface post-import processing; R matches C; parent of penguin importer. |
| `scripts/characters/runner_surface_post_import.gd.uid` | A | Surface importer identifier; R matches C. |
| `scripts/commerce/commerce_client.gd` | M | Opt-in RevenueCat configure/offerings/purchase/restore, server reconciliation, identity-generation isolation; Q. P matches C. Production remains provider-gated. |
| `scripts/commerce/premium_cosmetic_shop.gd` | M | Layout-only body ignores mouse events so Back remains clickable; N explicitly records final rebuild for this fix. P matches C. |
| `scripts/commerce/revenuecat_adapter.gd` | A | Shared native/browser SDK request bridge and bounded callbacks; Q/N. |
| `scripts/commerce/revenuecat_adapter.gd.uid` | A | Adapter identifier; accepted source inventory. |
| `scripts/runner/runner_camera_composition.gd` | M | Reviewed-runner bounds used for camera height; R matches C. |
| `scripts/runner/runner_chaser.gd` | M | Visible running powder banks, flow animation, stronger early chase presentation, catch handoff/contact, reduced-motion handling; K. P matches C. |
| `scripts/runner/runner_game.gd` | M | Reviewed rear catch framing/model, DAY water parameters, iOS/native staged warmup and counted setup milestones; C/N/L/V. Primary omissions are earlier implementations, not later fixes. |
| `scripts/runner/runner_painted_sea.gd` | M | Reviewed DAY water tint, haze, crests, detail and tile parameters; R matches C. |
| `scripts/runner/runner_player.gd` | M | Reviewed renderer setup and floor synchronization, including countdown; R matches C. |
| `scripts/runner/runner_track.gd` | M | Reviewed DAY sky/sun and brighter cyan ice; R matches C. |
| `scripts/shaders/runner_powder_flow.gdshader` | A | Warmed flowing powder shader used by chaser; K. |
| `scripts/ui/account_name_prompt.gd` | M | Explicit default virtual keyboard for player-name field; K. P matches C. |
| `scripts/ui/customize_premium.gd` | M | Portrait card fit and deferred mask updates using instance IDs to avoid freed-node captures; R matches C. |
| `scripts/ui/leaderboard_premium.gd` | M | Full remote score rows even when names appear on podium; portrait spacing/footer fit; K. P matches C. |
| `scripts/ui/settings_premium.gd` | M | Trailing whitespace only; R matches C. No functional primary improvement. |
| `scripts/utilities/game_config.gd` | M | Version 1.1.0; V. P matches C. |
| `scripts/utilities/initial_visual_warmup.gd` | M | iOS isolated geometry batches with ancestor visibility handling; N. P matches C. |
| `scripts/utilities/scene_router.gd` | M | Detect real completed runner setup stages even when ready just flipped, preventing false stalled-load detection; L. P matches C. |

## Dated provenance

Paths below are relative to R. Hash identity was used when stating a file matches C; code differences were inspected for all 22 modified files.

- **C — committed integration:** `dcb6fb79a39726d3f73eac5e20d9114ab1124cfe`, October 12, 2026, `feat: integrate gameplay and reviewed runner art`. Commit message explicitly records reviewed rear model, animation clips, DAY water, and preserved front/accessory behavior. Current R copies of 15 differing paths exactly equal this commit; another 11 P paths exactly equal that commit and have later R revisions.
- **O — fitted outfits/variants:** `docs/review/visual-archive/2026-10-13-final-outfit-native-studio-publication.json`; frozen `qa_shots/revenuecat-native-ingame-20261013/gallery-iteration/plans/775eb02d66b0a361643cef465c312f0bcccf96ef1918e37a55e14df88215891f/source-end.json` binds current `penguin_visual.gd`; October 13 23:29 source snapshot `qa_shots/android-native-coldstart-20261014/gallery-iteration/base-source.json` binds current apparel/variants.
- **Q — RevenueCat:** `docs/review/visual-archive/2026-10-13-native-webkit-local-delivery.json` and native scoped receipt N. SDK Test Store acceptance does not establish StoreKit/Google production billing.
- **N — native iOS fixes:** `docs/review/visual-archive/2026-10-14-native-ios-scoped-acceptance.json` and `2026-10-14-native-ios-source-preservation.json`; frozen plan `qa_shots/ios-native-coldstart-20261014/gallery-iteration/plans/b23604122fa2519e8731c51a8c124c2cd5d8010f142136d1529ef0873bbeb635/source-end.json`. The receipt specifically identifies final Shop hit-testing change and preserved commerce behavior. Project renderer config is subsequently carried by V/current accepted source.
- **L — loading watchdog:** `docs/review/visual-archive/2026-10-15-ios-simulator-coldstart.json`; current router exact hash appears in `qa_shots/ios-simulator-coldstart-20261015/gallery-iteration/plans/7e4eb0065187bd54a6a2b5a5bb1b9e11c5120bd5c2db80ca46a8d6e3d22884e3/source-end.json`, captured October 15 14:56 UTC.
- **W — approved faster gait:** `docs/review/visual-archive/2026-10-17-selected-waddle-B-faster-game-candidate.json`, followed by `2026-10-17-faster-waddle-deployment-approval.json` at 02:33 UTC. Owner approved draft 6 B and doubled starting animation cadence. Earlier A/v3 resources remain historical. Release receipts V/K retain the approved renderer hash.
- **V — version/native configuration and rear catch:** `docs/review/visual-archive/2026-10-17-web-android-110-release.json`; accepted plan `qa_shots/avalanche-reference-fix-20261016/plans/c69dce6d7c16c302a7935c9431b3f46053c389fbeef15e4daf6504c6abc70ac8/source-end.json` binds current project/game version and runner-game code. Superseded only by K's enumerated hotfix paths.
- **K — keyboard/avalanche/leaderboard hotfix:** `docs/review/visual-archive/2026-10-17-web-keyboard-avalanche-leaderboard-hotfix.json`, recorded 06:21 UTC; enumerates export preset, chaser, powder shader, name prompt, and leaderboard changes, accepted gallery, public web build `web-20261017-30e5770f23ec`, and exact source fingerprint. Later Android parity/publication receipts bind the same source.

## Remaining boundaries

1. This establishes source identity and reconciliation disposition, not a new build or regression pass. Existing receipts contain their own skips and device/performance limitations.
2. Gallery SCOPE excludes `.import`, `.godot`, authoring sources, tooling, and several packaging inputs. Integration must also preserve the relevant imported-resource recipes, assets and native/web companions identified by the wider inventory. A clean branch from R HEAD alone still omits accepted dirty/untracked work.
3. Current accepted gallery metadata is verified here; fresh visual review, complete media-byte validation, Drive CURRENT verification, and archive cleanup were not performed or authorized in this assignment.
4. `runner_penguin_waddle_v3.tres` is retained history. Do not select it over v6 or delete it during baseline reconciliation. Original approval flags/metadata remain unchanged; runtime inclusion is not permission to broaden art or paid-offer approval.
5. Runtime baseline does not settle production RevenueCat integration, physical store billing, first-session UX, device performance, or current App Store review status. These remain separate work packages.

Audit completion: **100% of assigned read-only runtime comparison**. Runtime source edits required for this reconciliation: none until the coordinator integrates the selected baseline.
