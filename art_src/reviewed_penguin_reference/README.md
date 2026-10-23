# Reviewed penguin reference recipes

Exact source-only copies preserved during the October 19, 2026 baseline
reconciliation. These are the original independent Draft 3 and Draft 6 reference
recipes, not copies of the runtime animation bake. Their hashes match the pins
in `tests/fixtures/reviewed_waddle_v3/extract_reference.py` and the V6 equivalent.
See `provenance.json` for original locations, sizes, and hashes.

Original ignored QA copies remain intact. No animation image, video, source
model, approved pose oracle, or runtime animation was regenerated. This source
preservation does not establish fresh visual acceptance or a Drive archive.
Draft 3 is historical; current accepted faster gait is based on Draft 6.

## Independent oracle reconstruction

Requires Blender **5.2.0**, its Python modules `bpy`, `numpy`, and `mathutils`,
and the retained model `assets/art/characters/runner_penguin_v1.glb` with SHA-256
`206632fc655b49dc590caa621b01f2ce83ccd3108ff4a4c82787e0e8a016eef2`.
The recipes reference no other asset input. The oracle extractor requires
explicit reference, model, and output paths and verifies the exact pins.

From the repository root, after obtaining the coordinator's serialized
import/export ownership, use the installed Blender 5.2.0 executable:

```sh
blender --background --python tests/fixtures/reviewed_waddle_v6/extract_reference.py -- \
  --reference "$PWD/art_src/reviewed_penguin_reference/v6/render_reference.py" \
  --model "$PWD/assets/art/characters/runner_penguin_v1.glb" \
  --output "$PWD/qa_shots/reference-oracle-rebuild/v6-approved_poses.json"
```

For the historical V3 oracle, change both `v6` path segments to `v3` and choose
a separate output. Compare the new output with the retained approved oracle;
do not overwrite historical acceptance fixtures without investigating any
difference. The preservation pass verified source bytes and Python syntax only;
it did not execute Blender or certify deterministic regeneration.

If rendering the original recipe directly, always give explicit `--model` and
`--output` arguments so new images stay in an ignored QA working directory.
Coordinate any captures with the one-final-pass visual workflow.
