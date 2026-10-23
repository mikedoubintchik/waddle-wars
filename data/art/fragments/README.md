# Art manifest fragments

Parallel art streams write reviewable fragments here. Each JSON file has
exactly these arrays:

```json
{
  "runtime_assets": [],
  "source_exports": [],
  "generated_assets": [],
  "concepts": []
}
```

Rules:

- Use stable, globally unique IDs and one runtime entry per shipped file.
- Runtime paths stay below `res://assets/art/` and must include the exact
  SHA-256, source export ID, license, groups, kind, and
  an explicit boolean `production_ready`. Unapproved review fragments keep
  `false`; only approved central catalog entries may use `true`.
- Blender exports record their canonical `.blend` source, exact source hash,
  collection, output, class, geometry limits, transforms, sockets, and clips.
- Generated images record the exact source image, prompt record, generator
  disclosure, date, dimensions, hash, and license.
- Shared texture/material files point to the source export that canonically
  owns their packed inputs. The runner DAY kit uses
  `runner_day_deck_kerb_v1` as that atlas anchor.
- Never set `production_ready` before rendered visual review, import checks,
  gameplay integration, and applicable performance gates pass.

Validate the complete authoring inventory without changing central manifests:

```bash
python3 tools/art/validate_art.py --review-fragments
```

This mode checks every registered file, hash, license, source link, declared budget,
and orphan, while permitting `production_ready: false` only for additional
review-fragment entries. It reports the unresolved review count and explicitly
does not establish release readiness. A false entry in the central catalog is
still an error.

The strict release gate remains:

```bash
python3 tools/art/validate_art.py
```

It validates the full central-plus-fragment authoring inventory, including all
hashes, provenance, licenses, declared budgets and orphans. Every central entry
must remain production ready. Every additional fragment asset must be ready
unless it belongs to the exact preserved QA-only scope in
`data/art/release_scope.json`. The scope currently covers 127 assets from the
unused shared hero backend, debug-only runner DAY preview, and deferred race
Glacier/item-cache families, plus 34 superseded UI resources and seven hidden
race UI resources. Racing remains hidden in the runner-first MVP;
explicit release guards reject its navigation, state/reward mutations and lazy
asset requests (including race results) while preserving local debug/editor QA and existing saves. It does not
approve those assets or exempt any source/provenance checks. UI accessors also
reject obsolete/deferred resources before cache hits and choose shipped background
fallbacks. The full 41-entry UI set is exact and covered by the negative fixture.

Scope exceptions require exact exclusions in all saved and generated native
export presets, byte-pinned guarded lazy callers, and no unreviewed dependency
edge or eager preload. The ordinary release build cannot enable that hero
backend even if its old QA opt-in flag is set. Any guard/source/scope drift fails
closed. Keep all preserved QA media and fragments in the source checkout.

Source validation alone is not proof of exported exclusion. Before publication,
check every actual release PCK with `--release-pack PATH` (repeat per PCK), and
pass the complete APK/AAB file inventory to
`tools/art/release_scope.py:verify_release_package_entries`. These checks reject
excluded originals, `.import`/`.remap` files, imported platform variants, and
converted `.godot/exported` scene/resource payloads, even without a remap file.
`SOURCE_SCOPE_ONLY` explicitly means this artifact gate is still pending.
Never copy review fragments into production merely to make a command pass.

Check merge conflicts and inventory counts without changing central manifests:

```bash
python3 tools/art/merge_art_fragments.py
```

After every stream is frozen and reviewed, merge atomically:

```bash
python3 tools/art/merge_art_fragments.py --apply
```

The apply command validates both merged manifests and restores their previous
contents on any failure. Keep fragments after merge as provenance records.
Exact excluded QA records remain in those preserved fragments instead of the
central runtime catalog; all other unapproved entries still fail validation.

The rear runner penguin uses a prepared `authored_packages` source entry with
the separate `runner_character` contract: at most 15,000 triangles, one surface,
15 bones, four skin influences, and `jump`, `slide`, `waddle` clips. Its custom
builder writes the GLB directly; it is not a generic named-collection export.
The package binds the Blender source, custom builder, runtime GLB and JSON
binding by hash. The JSON binding is registered with the `metadata` runtime
kind. Front/podium art remains incomplete (`front_ready: false`), and fragment
entries remain `production_ready: false` pending applicable release gates.
The existing shared-character geometry, 23-clip and accessory-socket contract
is unchanged.

Historical Blender iterations are recorded separately in `study_sources`.
These entries verify path, hash and license while remaining source-only. They
do not create runtime exports or grant approval to rejected/archived studies.
