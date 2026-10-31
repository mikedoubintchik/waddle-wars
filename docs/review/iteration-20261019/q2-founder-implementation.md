# WW-Q2-FOUNDER-DESIGN-r1

Status: scoping complete; one local candidate proposed. No runtime edits, tests,
engine/import/export, browser, network, Git mutations or generated art performed.
Coordinator acceptance and exclusive implementation grant remain next steps.

## Candidate

Implement **Founder Penguin + Founder Scarf + Golden Ice Trail** on the accepted
reviewed runner body. Keep Emperor species anatomy, original GLB, skeleton,
approved 2× cadence and all gameplay unchanged. This is an appearance variant,
not a new species or new locomotion system.

Inspected actual source portrait and trail pixels, not just filenames/prompts.
Portrait has deep glacier-blue feathers, localized teal highlights, gold ears,
white face/belly and a silver forked/crescent-like forehead mark. Its frontal
happy face is concept art. Trail is a transparent curved pale-blue ribbon with
gold borders and three bright glints. Both existing concepts are usable; no
extra variants or image generation warranted.

Exact matching equipment: **one scarf**, `scarf_founder`. Reuse existing
`scarf_red` collar, two fitted tails, reviewed fitting and existing cloth motion.
Main fabric pale ice blue `b8e3ef`; narrow gold `e7bd59` bands at tail ends. Keep
knit roughness and restrained existing motion. No hat or goggles: forehead mark
and gold ears stay unobscured. New material recipe only, no new garment silhouette.
Semantic identifiers for this candidate: appearance `founder_v1`, scarf
`scarf_founder`, trail `trail_founder`; these are presentation identifiers, not
paid entitlements or store product IDs.

Body palette starting recipe: blue pigment `174f89`, restrained teal `29818b`
variation within the existing dark-feather mask; silver mark `dce5e9`. Preserve
original feather luminance detail, gold, ivory, orange and entire foot charts.
These are implementation constants to verify against the supplied original,
not claims of measured exact portrait color matching.

## Actual seams and smallest implementation scope

All implementation paths below are relative to
`/Users/ninja/.codex/worktrees/shop-local-purchases/waddle-wars`.
Primary checkout contains older runtime and must not supply runtime copies.

Coordinator requested an **isolated review candidate first**. This is viable:
existing public runtime setup and per-instance material overrides provide the
needed seam. No shared renderer, gameplay, catalog, ordinary wardrobe UI or save
file needs editing. Proposed exclusive worker grant:

| New path | Work |
| --- | --- |
| `tools/qa/founder_candidate.gd` | Source-bound candidate helper. Build Emperor HERO look with existing `scarf_red` geometry; call actual `PenguinVisual.setup_runner_look()`. Apply per-instance Founder body/scarf materials, clone current Aurora emitter/draw resources and replace its texture with exact Founder particle. Record semantic Founder IDs separately from underlying Emperor/scarf_red/Aurora recipe IDs. Expose explicit snapshots and teardown; never invoke Progression/Commerce/save APIs. |
| `tools/qa/founder_candidate_preview.gd` | Preview viewport hosting the same actual runtime visual and helper. Accept camera/environment from frozen runner; support approved rear/chase/quarter only, waddle/jump/slide sampling and truthful ready/error. Coordinator mounts it inside wardrobe preview container only in gated QA export. |
| `art_src/commerce/founder_candidate_v1.json` | Immutable single-candidate recipe/binding: source GLB and renderer/gait/apparel/trail/helper hashes, palette, silver-mask parameters, image hashes, semantic IDs, original geometry IDs, camera provenance, candidate-only status and unresolved front limitation. |
| `tests/founder_candidate_test.gd` and `tests/founder_candidate_test.tscn` | Actual imported rig/source/material/cache/physics/save-isolation/preview-parity tests; isolated profile required. No screenshot capture. |

Existing concept files remain unchanged. QA export copies exact existing
`art_src/commerce/trail_founder_particle_game_v1.webp` into its temporary
`qa_founder/` package with Aurora-equivalent transparent256px/mipmap import
settings; the original PNG and WebP remain preserved. Portrait stays external
reference, not a promoted product image. No new generated image or shared
runtime asset is needed for this review candidate.

Body helper follows the existing Little Blue discriminator and source-preserving
albedo cache discipline, but lives entirely in the review package. Shallow-copy
imported StandardMaterial3D per instance, retain normal/MR resources, use a copied
image for recolor, cache by source resource plus exact recipe hash. For scarf,
reuse `PenguinApparel.recipe("scarf_red", true)` mesh/fit/moving-mesh resources;
replace only attached instances' materials with icy-blue/gold knit recipe. Keep
scarf tail object type and its existing motion. For trail, call
`TrailEffect.create("trail_aurora")`, duplicate draw mesh/material before changing
texture, relabel candidate metadata, and keep amount/lifetime/fade/velocity/
quality/motion behavior exact. Never modify shared recipe/material caches or
source texture objects.

This is a faithful **runtime renderer candidate**, not production ownership
integration: same source geometry, sockets, pose driver, gait and trail emitter;
only material/texture selection is supplied by a QA helper. After owner approval,
move this tested recipe into normal presentation/catalog seams in a separately
scoped Q3 integration. Do not claim restore/reinstall/refund/equip behavior from
these review fixtures.

Preview should match accepted chase/quarter presentation: use
`RunnerCameraComposition` measurements and the frozen run camera transform/FOV
provided by the QA host, with matching lighting/environment. Camera-angle
comparison must use identical coordinates, not compensate a discrepancy by
scaling the body. Wardrobe stage may fit its bounds around this actual viewport;
no full360° turntable on a rear-only model. If future product UI needs a thumbnail,
render this same runtime look after final verification; do not composite clothing
over the concept portrait or generate another finished illustration catalogue.

### Front/crescent limitation — unresolved, visible in acceptance

`penguin_visual.gd:1410` explicitly keeps a procedural front-facing catch fallback:
the reviewed model has **no authored face**. `setup_runner_look()` is deliberately
separate from front menu/race presentation. Current wardrobe actually uses
`customize_premium.gd` → `wardrobe_outfit_preview.gd`, not the older live
`wardrobe_preview.gd`/`wardrobe_penguin_visual.gd`. Simply tinting an old live
wardrobe rig would therefore both miss the active page and introduce another
different body.

Smallest non-topology crescent option: an albedo-only mark on the existing head
cap, restricted to `continuous_body_head` atlas chart `[8,8,632,1016]` in
bottom-left UV coordinates. Determine the upper forward scalp texels from the
existing mesh POSITION/UV data and source chart mapping; apply a narrow symmetric
silver crescent mask there. Do not guess a whole-atlas pixel rectangle, recolor
eyes/feet/gold, add floating geometry, or add a fake face. Keep exact mask
parameters and changed-texel count in snapshot/test evidence. This can support
top/quarter views; it **cannot** reproduce the portrait's eyes/beak/face or prove
front-facing product fidelity. If mask cannot be located reliably without
broader art work, record crescent unavailable and stop that subfeature; do not
claim it done. Parent explicitly excluded head topology replacement.

Front/catch palette remains an explicit integration gap. A future accepted
appearance needs a coherent front fallback before sales. This bounded candidate
can provide honest rear/quarter wardrobe/run/motion evidence now; its preview
must not claim complete portrait fidelity or release readiness.

## Gated preview, no economy edits

Keep all current runtime files byte unchanged, including `CosmeticsDB.ITEMS`,
fish costs and `data/commerce/catalog.json`. Current Progression treats cost0
items as owned and rejects unknown IDs. Do not insert hidden cost0 Founder
entries, negative prices, or a fabricated entitlement to make preview work.

QA helper starts with explicit existing Emperor/scarf_red presentation config,
then applies only the instance-local materials/emitter described above. Harness
uses the real player's existing visual before movement. It does not need real or
synthetic purchase ownership. Reapply presentation after a real Retry creates a
new player; restore original visual/emitter on route exit/error/stop. Record save
and wallet equality before/after. A dedicated test `RunnerGame` subclass may
override existing `_player_visual_config()` to exercise normal setup and real
Retry, as existing trail tests do; production runner remains untouched.

Coordinator-owned QA integration, separate grant:

- `tools/qa/chrome_reference_bridge.gd` and
  `tests/chrome_reference_bridge_test.gd`: gated `founder_wardrobe` plus
  `founder_run`, `founder_jump`, `founder_slide`, `founder_lean_left`,
  `founder_lean_right` routes. Attach live preview inside existing wardrobe stage;
  hide ordinary illustration only in that QA route. Expose source hashes,
  semantic appearance/gear/trail IDs, underlying geometry recipe IDs and
  restoration evidence. The helper can be installed only in prepared QA export
  rather than added to the normal game autoload configuration.
- Existing QA export preparer: copy listed helper scripts/binding and exact
  trail image into candidate package; enforce localhost/token/offline/isolated
  profile gates and source binding. No production build preset changes.
- `tools/qa/gallery_dependencies.json`: bind candidate routes to runtime and
  QA-helper sources. Ordinary runtime remains unchanged; supplemental candidate
  frames are still new required evidence. Unknown dependencies require
  conservative refresh. Do not invalidate unchanged gallery pages merely to
  generate another iteration.
- Coordinator's actual catalogue path (not assumed
  `tools/qa/ui_gallery_catalog.json`, absent in implementation checkout): add
  supplemental routes with concept/prior references and honest acceptance
  labels; preserve all67 existing pages and dated evidence.
- `run_tests.sh` only if coordinator elects to register new test; otherwise use
  established isolated-project wrapper. Import-generated `.uid`/`.import`
  sidecars belong to coordinator's serialized import pass.

## Meaningful verification to implement and execute later

One new `tests/founder_candidate_test.gd` + `.tscn`; existing assertions do not
need weakening or expected cache-count changes because ordinary catalogs stay
unchanged:

1. Actual imported GLB/material test: Founder changes expected charcoal/head-cap
   texels only; normals, MR, foot/gold/ivory regions and source materials remain
   exact. Reapplying helper reuses candidate cache; remove/recreate restores exact
   Emperor source without leaks. Independent ordinary Emperor/Little Blue
   instances remain byte/resource-equivalent while Founder exists.
2. Same helper/config produces same preview/run appearance, source-model SHA,
   gear materials, underlying geometry recipe IDs and trail texture. Missing
   reviewed renderer or source mismatch must show unavailable/error, never an
   unrelated placeholder that looks accepted.
3. Compare Founder versus Emperor collider, gameplay transforms, speed/hits,
   actual approved gait bone poses/clip speed at identical samples. Run/jump/
   slide/lean change no gameplay attributes, save data, wallet or normal unlocks.
4. Founder scarf keeps exact reviewed scarf mesh/fit/moving-mesh resources and
   existing tail transitions; inspect clearance at sampled poses and removal.
   Ordinary `_recipes` / `_reviewed_recipes` materials stay unchanged.
5. Founder trail uses promoted exact image bytes, alpha/mips, existing ribbon
   geometry, neutral fade and quality budgets. Countdown/stopped/dead do not
   emit; real movement does; Retry creates one fresh emitter. Repeated preview
   creation/teardown never retains emission or grows candidate caches. Existing
   Aurora emitter/material/texture stays exact beside it.
6. Explicit negative gate: Founder absent from commerce catalog and ordinary
   category lists; ordinary fish prices/unlocks unchanged; no purchase/restore
   call generated. QA routes unavailable without current localhost/token/
   offline/isolated-profile gates. Prepared package rejects wrong source binding.

Root should run new test plus QA bridge tests and relevant existing reviewed
rig/variant/gait, apparel and trail checks for the actual reused resources. Reuse
accepted Q1 results when source/environment is unchanged; no whole Q1 rerun or
480-outfit regeneration solely for this isolated candidate. Confirm actual
registered labels before invoking; some reviewed tests need explicit registration
or existing isolated engine wrapper. All listed checks are proposed: **zero tests
executed by this worker**. Existing Q1 renderer skips remain integration gaps.

## Final motion/visual recipe

Use existing turn snapshot
`qa_shots/founder-commerce-20261019/source-start.json`; no second start snapshot.
Complete edits/tests, freeze, then one final `gallery_iteration.py plan` and
capture phase, owned by coordinator. Same sources/build for all candidate views.

Review actual run camera and one rear-quarter inspection camera, at desktop and
430×932 phone backing dimensions. Show Emperor baseline beside Founder using
identical lighting and frame phase, plus separately labeled original concept.
For each viewport: idle/countdown2s, approved waddle4s, complete real jump,
slide2s, left/right lane changes, stop/pause, hit/death/catch and real Retry.
Retain short original motion recording and phase stills; inspect scarf clearance,
source body silhouette, silver location, gold/ice trail color, hazard separation,
emission stop/restart and frame-time observations. Capture mobile low/high
particles where performance budget is in question. Product preview and wardrobe
inset must show that same candidate, never the front concept as if runtime.

Do not use `motion_candidate_browser.gd` to swap an unrelated rig: its historical
candidate override would obscure proof that accepted runtime/gait is unchanged.
Existing fit routes and live reviewed snapshot are the right foundation.

Owner's motion approval and physical-phone performance/readability remain
external. No new human-study evidence supports route/pacing edits. No store
activation, native billing claim, privacy change, archive/CURRENT mutation or
release authorization implied.

## Source pin and cleanup

Scoped read identity (26 files, sorted `path + NUL + sha256 + newline`):
`18c8fe832ef0bdf0ffd5823bc52e81dc9b1dfbe219cfc8b20c73d93349fd0da5`.
All15 inspected runtime files present in turn-start snapshot match exactly;
remaining11 source/helper/test files are outside that snapshot scope. No unexplained
runtime drift found in this inspected set; this is not a repeat whole-tree audit.

| Source | SHA256 |
| --- | --- |
| `art_src/commerce/founder_pack_asset_brief.md` | `3001ea2fa9597b2aefc02d85e4decea6aaa0026a74f638beddc7fc27eccf38ef` |
| `art_src/commerce/founder_penguin_portrait_source_v1.png` | `3741b029871fd41170678bc5ca38d9fcc16915016c39e8b28cb72a853081d40e` |
| `art_src/commerce/founder_penguin_portrait_game_v1.webp` | `62a3fea3ccc5bef83160142ff03b0dadffdd1ae6b58e837fbbd8d04949fc6a79` |
| `art_src/commerce/founder_trail_particle_source_v1.png` | `3fbd1a4a37afe90892b155f1f97d026c06e1a6968bcfe76c08c4652da153a56f` |
| `art_src/commerce/trail_founder_particle_game_v1.webp` | `f368afa5b0b3a9eb3a936cd666ab69b350aab4eb189e85d60343bd89a571d173` |
| `tools/commerce/MONETIZATION_DIRECTION.md` | `6cf8eed19168364513e5fc993462dbfa25e9d8852f164288caef594cadfe37a0` |
| `scripts/art/character_look.gd` | `cd73df13e4811fba6fa5a88e887524363046d0b55e4af9056cc1cdf1304a5d33` |
| `scripts/characters/reviewed_penguin_variants.gd` | `65fceaf0840558ffeb5341a29278f77a47640a1c69e169d9c306d02433a6cdcd` |
| `scripts/characters/reviewed_runner_penguin.gd` | `edaa8f11101556f9e4789d61d3b9b577ad812577b6eba19f35bde704e02a7af6` |
| `scripts/characters/reviewed_penguin_gait.gd` | `8b23fdff943797d6bf36561fb8d0513c3a68ac0ccfeab82ca89231f02562653c` |
| `scripts/characters/penguin_apparel.gd` | `ba2197a9ac299128e9f002129f5f9d3edb79c369ed174a1e6d0da7962011f3d3` |
| `scripts/characters/penguin_visual.gd` | `b8e5f97cf3c45c8154f3adbc7e4ac1fda9a93106885c8d06723f988754d86a7e` |
| `scripts/characters/trail_effect.gd` | `89d004bff2d6af871e8c19cccf245d9b12d9215c806bfe74719cc2666846e232` |
| `scripts/ui/customize_premium.gd` | `11ee6ffb23a43e5ae0f17977f6abeb503b82859bb7d33bb6e9908b78c4cdd543` |
| `scripts/ui/wardrobe_outfit_preview.gd` | `d61ea4eb221ae343757a56b0cdc9c9a04288a508543193f72e0cbfca0d3aafa9` |
| `scripts/runner/runner_player.gd` | `272cd813e83510866204f48befd7c1f7b5f5c4fe48dcbf834af21e17f11da178` |
| `scripts/runner/runner_game.gd` | `ca90add7c5fc16450739f272e3cf36872d897e0d6bd404ea0503241f59d35971` |
| `scripts/progression/cosmetics_db.gd` | `6f3684f8fe68113acd2f4719d7864bdbc2ac24011301851caab581aa0889828f` |
| `scripts/progression/progression.gd` | `4fdbb0e427376f6734f5d3c7d3f4a08afca810a2a5e59bb5cdcce07384e3aafc` |
| `data/commerce/catalog.json` | `43f8e00f15cfb80c54ae73a72fc2c56a64f38d99ddcd483716ef2d8682948684` |
| `assets/art/characters/runner_penguin_v1.glb` | `206632fc655b49dc590caa621b01f2ce83ccd3108ff4a4c82787e0e8a016eef2` |
| `tools/qa/chrome_reference_bridge.gd` | `0c14edc02ca8abf04dcd8716d6677311aa7d97debe2f8af69a70c84845dab78f` |
| `tests/reviewed_penguin_variants_test.gd` | `8b9cb036c4288e45153e72ad54ef3db5516c8b4604ce887d5b798e45cd1bdd3a` |
| `tests/runner_apparel_test.gd` | `c3f1457103c4dec5497e1ed84adc6ca03575a6c825bc1b37edb3cc0db399e172` |
| `tests/cosmetic_trail_test.gd` | `6401898a6727f3a56840a7cfd3f2c5d19c515549b7171b1cd3ae9d19c83b566c` |
| `run_tests.sh` | `aa21e977fdbe7ec0ddd16c9dd8d09330a926e47a77b2a88b29bddb0166f714df` |

Only this report written. No temporary files/processes/devices/tabs created; no
cleanup remains. Q2 scoping100%; implementation/visual/owner acceptance unstarted.
