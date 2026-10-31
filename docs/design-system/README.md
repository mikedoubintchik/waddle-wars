# Waddle Wars Expedition UI — design system v1

Owner approved the current menu/results polish and icy Daily Trail heading on
2026-10-23. This system makes those references and the implemented game share
their source assets, typography, colors and material recipes. It does not
redesign other screens or authorize a release.

## Source of truth

- [system.json](system.json) records source bindings, semantic roles, asset crops,
  exact hashes, safe content insets and approved reference evidence.
- Existing Godot helpers remain the runtime authority. The reference kit reads
  their actual values; there is no second hand-maintained runtime token layer.
- [kit.py](../../tools/design_system/kit.py) exports the bindings and validates
  source/asset drift. [build_guide.py](../../tools/design_system/build_guide.py)
  creates the reusable visual guide from the same kit.
- Latest accepted actual game evidence lives in
  `/Users/ninja/Fun/waddle-wars/qa_shots/daily-ice-heading-20261022`; existing menu/HUD examples live in
  `/Users/ninja/Fun/waddle-wars/qa_shots/typography-polish-20261022`. These are local working copies;
  preservation in Drive remains governed by the visual archive policy.

The visual guide is `/Users/ninja/Fun/waddle-wars/qa_shots/design-system-20261023/guide/index.html`.
Reference specimens are labeled separately from actual game screenshots.
Their layout demonstration is not a pixel-identical Godot renderer.

## Design language

**Warm expedition UI over a cold world.** Pale ivory surfaces, navy lettering,
restrained snow caps, blue section labels and a coral primary action. Keep the
painted texture, soft dimensional edge and irregular snow. Avoid generic white
rectangles, oversized pill cards, flat tiny headings or a second snowy container
around every row.

**Page titles:** use the saved Settings/Controls family: pale blue ice faces,
dark navy backing and an uneven snow cap. Daily Trail has its own matching
asset; subsequent arc corrections require saved comparison evidence. Reuse existing title art. A legacy isolated cutout is not an
approved style reference merely because its filename includes the page name.
Match the approved wordmark's arch as well as its material: compare the center rise,
curved letter baseline and end-letter tilt at equal cap height. Longer words must
retain that same arc character; a straight baseline is not an equivalent match.
Retain native semantic/accessibility text beneath decorative title art.

**Existing title variants:** Missions and Penguins use bold navy lettering on an
ivory navigation header in their approved full-page references. Wooden expedition
signs and the snowy navy Paused status also retain their existing material. These
are intentional variants, not placeholders to replace with ice art. Match the
page's approved original before applying the floating ice-wordmark family.

**Surfaces:** choose a material by purpose. Snow cards group one major section;
plain warm insets hold values or compact rows. Actions may be capsules. A card
must keep moderate fixed corners as it grows taller, using the existing
`RunnerHUDSurface`/`PaintedMenuSurface` recipes rather than stretching a pill.
Keep labels inside the opaque ivory interior, away from snow, rim and shadow.

**Background:** Results title, score and actions float over the scene. Do not
restore a giant parent slab. Preserve readable local surfaces behind functional
text; scenic art is not a substitute for a contrast-safe text background.

## Typography and color roles

| Role | Font / treatment | Use |
| --- | --- | --- |
| Page wordmark | Approved ice artwork + live accessible name | Major menu identity |
| Section heading | Lilita One, blue | Daily Score, Next Goal, metric labels |
| Objective/value | Lilita One, navy | Score, counts, challenge/action wording |
| Help/body | Atkinson Hyperlegible Next, navy | Explanatory copy and longer instructions |
| Compact gameplay instruction | Lilita One, navy | Short approved Results guidance |
| Progress/support | Lilita One, muted blue-navy | Across Runs and earned progress |
| Primary action | Lilita One, pale ivory on coral material | Play / Retry |
| Secondary action | Lilita One, navy on ivory material | Base Camp / Back |
| Record receipt | Lilita One, warm brown on pale gold | New personal/daily best |

The manifest exports exact current colors from code, including navy `INK`,
ivory, coral states, Results heading blue and record colors. Read the exported
tokens instead of copying hex values into new reference scripts.

Sizes in the reference kit are **output pixels**. Game helpers often use logical
canvas units and per-screen scaling; do not paste reference sizes into Godot
without applying that screen's scale. Dense HUD and menu layouts are distinct
variants. Current Results tests enforce physical readability floors. Reference
role minima and safe insets are authoring constraints, not claims that every
legacy game page already uses a universal type ramp.

Text must fit at its approved readable size. Wrap or simplify the content before
shrinking it. Never clip a heading, use tiny plain text to squeeze a layout, or
add fake extra spacing inside words. Keep digits, units and icon/count groups
optically aligned using glyph ink bounds, not just transparent sprite boxes.

## Reusable components

| Component | Runtime authority | Reference contract |
| --- | --- | --- |
| Icy page heading | `ExpeditionMenuStyle.title_texture`; Daily Results title helper | Exact art/crop, native aspect, intact snow and shadow |
| Snow card | `RunnerHUDArt.hud_panel`; Results snow face | Fixed corner recipe, safe opaque interior |
| Primary / secondary action | `ExpeditionMenuStyle.material_box` and `illustrated_action` | Native material, live label, centered icon/text group |
| Score / statistic | Results score and stat grid helpers | Blue label, navy value, compact warm inset |
| Fish receipt | `RunnerHUDArt.sprite("fish")`; Results optical alignment | Same collectible artwork, visible fish and numeral aligned |
| Next objective | Results challenge panel / in-run mission stack | One heading, one objective, scope, count and progress |
| Phone guidance | `GuidanceArt.gesture` | Existing gesture atlas; swipe up/down/sideways |
| Desktop guidance | Live binding labels / native keycaps | Actual configured key, never a baked default key |

Decorative art may be a raster. Functional text, scores, progress, prices,
button semantics and input remain live UI. Do not bake an entire reference page
into the game. A reference composition must preserve the material and hierarchy
while admitting live data and localization.

## Responsive layout and interaction

- Review at 360×780 and 430×932 phone output plus 1280×720 desktop. Include actual
  safe-area insets, the record badge, one completed goal and the next objective.
- Daily failure and success fit common phone sizes without scrolling. Retry sits
  immediately below score. Exceptional short layouts use a whole-page fallback;
  do not put an independently scrolling details container beneath fixed actions.
- Measure card height plus actual margins, safe areas and sibling spacing.
  A guessed padding allowance caused the earlier thin scrollbar regression.
- Touch uses gestures; desktop uses actual keyboard bindings. A swipe or press
  triggers the timed slide; do not reintroduce instructions implying unlimited
  hold-to-slide behavior.
- Preserve native focus/hover/pressed/disabled behavior and hit targets when
  changing art. Do not communicate completion, failure or selection by color alone.
- Contrast checks cover declared text/background pairs and authored reference
  samples. They do not certify the entire game or replace device/input QA.

## Create or change a reference

1. Read this system and select a component/material family in `system.json`.
2. Start from its saved approved full-page example and exact asset bytes. Keep
   source names/hashes in the reference receipt. Never use a rejected image as
   the next style source.
3. Use the shared kit for fonts, colors, materials and content bounds. Keep
   existing wordmarks. Generate new art only when the requested asset is missing;
   use [reference-brief.md](reference-brief.md) with the actual approved images.
4. Inspect the full original beside the implementation at equal output width.
   Check snow/radius, hierarchy, font weight/color, line breaks, icon ink
   alignment, safe insets and scroll. Record fixture-data or composition differences.
5. Keep approved originals and rejected attempts. A passing geometry check does
   not constitute visual acceptance. Never silently refresh hashes to pass drift.

## Implement in game

Use existing helpers rather than making a new style per screen:

```gdscript
heading.add_theme_font_override("font", ExpeditionMenuStyle.display_font())
body.add_theme_font_override("font", UITheme.ui_font())
panel.add_theme_stylebox_override("panel",
    RunnerHUDArt.hud_panel("card", horizontal_padding, top_padding, bottom_padding))
gesture.texture = GuidanceArt.gesture_texture("up")
```

Use the manifest's source bindings to locate the current per-screen role color
or crop. Preserve semantic labels when replacing glyphs with wordmark artwork.
This v1 documents and binds the existing implementation; wholesale migration
of every older menu into a new API is outside this delivery.

## Validation and change control

From the implementation checkout, use Python 3 with Pillow installed (the
bundled Codex Python already includes it):

```sh
DESIGN_PYTHON=/Users/ninja/.cache/codex-runtimes/codex-primary-runtime/dependencies/python/bin/python3
"$DESIGN_PYTHON" tools/design_system/kit.py check
"$DESIGN_PYTHON" tools/design_system/kit.py export-tokens --output /tmp/waddle-design-tokens.json
"$DESIGN_PYTHON" -m unittest discover -s tools/design_system -p 'test_*.py'
```

Render the guide into a fresh output directory for a new revision; preserve the
accepted guide and any rejected comparison:

```sh
"$DESIGN_PYTHON" tools/design_system/build_guide.py --output qa_shots/design-system-NEXT/guide
```

Inspect the native-size specimen and reference/current originals. The output
`receipt.json` saves the generator invocation, source hash and evidence hashes.
Always run the pin check before rendering references.

Changes to a bound source or asset must fail the pin check. Review the new source,
update the intended binding/asset hash explicitly, regenerate affected references
and compare against the game. Do not automatically accept a changed palette,
crop or full-page reference because it builds successfully.

Documentation/reference-only work reuses accepted game captures when runtime
hashes match. Visible runtime edits still require the repository's turn-start
snapshot, affected local checks, final capture plan, visual review and archive
gates. This system does not weaken any release or preservation requirement.

## Current challenge HUD component targets — October 26, 2026

[challenge-hud.json](challenge-hud.json) pins native painted surfaces and Lilita font for the current three-objective HUD. Generate with `tools/design_system/build_challenge_hud_reference.py` inside the storage batch wrapper. Navy heading, reduced top inset, no visible Across runs; progress still accumulates. Single semantic avalanche bar supersedes old hearts/numeric-gap references.

Latest component references and desktop/phone comparisons: `qa_shots/guest-leaderboard-20261024/challenge-style12/comparison/index.html`. Full schematic backdrops/positions are illustrative, not approved world/layout replacements. Actual full-page captures remain in `originals/desktop/runner_hud.jpg` and `originals/mobile/runner_hud.jpg`. Older inherited gallery reference imagery is historical for these superseded components.

## Runner hazard artwork

[Hazard bindings](hazards.json) link the large/small ice and seal reference to the actual transparent atlas. Use the reference-derived artwork for the fixed runner camera; do not substitute procedural approximations without side-by-side review. Collision geometry remains independent.
