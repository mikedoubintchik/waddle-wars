# Build/QA completion includes cleanup

The old policy was prose: build commands returned success without running a
retention operation. Candidate-local Gradle homes, immutable source/template
copies, exported packs and dated QA originals consequently accumulated between
manual cleanup passes. Do not fix this by deleting old signed release folders.

`build_batch.py` now owns the outer build/QA lifecycle. It takes a cross-checkout
lock, checks build reserves and a sealed retirement plan, runs the complete
prepare/build/sign/verify or QA command, then executes the bounded cleanup.
It returns success only after writing the measured cleanup receipt. Native
export, signing and verification remain one batch; no cleanup runs between them.

## Producer workflow

1. Choose one current output and at most one useful fallback for this platform,
   one warm cache, and the existing shared full QA restore. List every exact
   output directory the child tools will write in `owned_outputs`. Put related
   phases inside that current batch. `current[0]` must itself be an exact
   `owned_outputs` destination (for example `.../pickup-gold12`, never its
   `.../guest-leaderboard-20261024` collection parent). Declare all destinations
   needed by that generation up front. Later phases may select a subset, but
   cannot expand ownership to another generation. Reuse stable working locations; do not make
   dated restore, readback, download or archive-staging copies.
2. Identify superseded whole folders and dependencies while they are known.
   Preserve new distinct originals/source/unsigned packages in Drive, reuse
   verified objects, and finish the existing preservation/CURRENT gate. A new
   gallery's `delivery-delta` is not a Drive preservation receipt. Keep signed
   releases, signing material, worktrees, active source and current evidence.
3. Write and seal the plan below. Sealing hashes the exact eligible files once.
   Execution checks membership and device/inode/mode/size/mtime/ctime stamps;
   unchanged payloads are not rehashed or downloaded. Changed content requires
   targeted verification, not a fresh full restore. One cheap fresh provider
   identity check per archived batch replaces another media readback.
4. Run the entire successful replacement and applicable checks inside `run`.
   Cleanup runs automatically afterward. Do not invoke a compiler/exporter and
   promise to clean up in another turn. A first batch may have no superseded
   folders, but later registered outputs cannot be silently omitted. Cache-only
   work cannot exempt an entire old signed batch from source/QA preservation.
5. Inspect the compact cleanup result: actual GB gained/free, exact retired
   paths, retained current/fallback/warm/shared restore and recreation recipe.
   Useful small logs/receipts/recipes are moved beside the cleanup receipt.

```sh
python3 tools/storage/build_batch.py seal --plan /absolute/retention-plan.json \
  --output /absolute/sealed-plan.json
python3 tools/storage/build_batch.py run --plan /absolute/sealed-plan.json -- \
  /absolute/build-and-validate-script
```

The producer prepares this plan as part of normal work; do not ask the owner to
write it. The script can invoke Fastlane, CLI/API helpers or raw Godot. Existing
release authorization and local validation gates still apply. This wrapper does
not authorize deployment, upload, publication, device retirement or release
archive removal.

Example plan (replace every path; paths are absolute, directories are explicit):

```json
{
  "schema": 1,
  "batch_id": "web-next",
  "platform": "web",
  "recipe": "Exact source/export/template pins and build/check commands in linked receipt.",
  "source_roots": ["/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars"],
  "managed_roots": ["/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/build"],
  "current": ["/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/build/web-next"],
  "owned_outputs": ["/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/build/web-next"],
  "fallback": ["/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/build/web-current"],
  "warm_cache": "/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/.godot",
  "shared_restore": "/Users/ninja/Fun/waddle-wars/qa_shots/q4-preservation-20261019-r1/validated-new-subtrees/studio-q4-20261019-r1",
  "protected": [],
  "dependency_roots": ["/absolute/known-consuming-batch"],
  "live_reference_files": ["/absolute/current-output-index.json"],
  "retire": [{
    "root": "/Users/ninja/.codex/worktrees/analytics-funnel/waddle-wars/build/web-obsolete",
    "proof": "drive_archive",
    "index": "/absolute/verified-archive-index.json",
    "gate_receipt": "/absolute/completed-preservation-gate.json",
    "current_readback": "/absolute/verified-CURRENT.md",
    "provider_check": "/absolute/fresh-provider-check.json"
  }],
  "receipt": "/absolute/durable-receipts/web-next-cleanup.json"
}
```

`source_roots` must be actual Git checkout roots. Managed paths are only their
exact `build/`, `qa_shots/` or the canonical `WaddleWarsLaunchCandidates` directory.
`owned_outputs` are exact child-tool destination directories within current;
undeclared destinations fail before preparation/export. `warm_cache` may be a
future path within current; otherwise it must already exist. Keep plan,
archive proofs, CURRENT readback and cleanup receipts outside retired paths.

Supported proof modes:

- `drive_archive`: the existing content-readback-verified object index,
  completed preservation gate/shared restore, matching published CURRENT
  readback and fresh provider identity check. Every eligible file must match an
  archived original hash/byte count. New unique data requires real Drive raw
  readback under `tools/qa/visual_archive.md` before sealing. This tool does not
  upload files or manufacture archive proofs.
- `local_duplicate`: `retained_root` has every eligible file byte-identical at
  the same relative path. Retained copy lives outside all retired trees.
- `gradle_cache`: only exact `<candidate>/gradle-user/caches` or
  `<candidate>/gradle-user/wrapper/dists`, with `candidate` pointing to a
  successful Android build. Pins retained receipt, Gradle wrapper JAR/properties,
  build.gradle and settings.gradle. Keeps source, packages and settings, so
  normal Gradle invocation recreates these caches. An inactive fallback cache
  may be retired while retaining its source/package. Never retire selected warm
  cache. Godot orphan caches and Xcode intermediates with dSYMs are not blanket
  eligible; use existing targeted source/import proof or archive them first.

Fresh provider-check JSON is a producer observation, not an assumption:

```json
{
  "status": "unchanged_provider_identity_verified",
  "checked_utc": "2026-10-25T12:00:00+00:00",
  "index_sha256": "exact verified index hash",
  "current_sha256": "exact published CURRENT readback hash"
}
```

The producer must inspect current provider IDs/size/change identities for the
required transports and CURRENT before writing that observation. Link detailed
provider responses/readback receipts in the producer's preservation gate. This
is the same trusted-operator proof boundary as `retire_visual_cache.py`; the
wrapper itself does not query Google Drive. Provider observation expires after
24 hours; refresh only its cheap identity check if a batch is interrupted.

A historical signed batch can use `retained_releases` with exact `batch`,
`artifact`, `reason` and optional small `records` paths. This preserves only
canonical signed artifact/receipt paths. Every other remaining file in that
registered old batch must have an explicit retirement; otherwise the next build
is refused. It is never an exemption to retain an entire stale source/cache tree.

## Interruption and failure

```sh
python3 tools/storage/build_batch.py resume --plan /absolute/sealed-plan.json
```

A failed build preserves both generations and blocks the next run until its
failure is inspected and reconciled with `resume`. If preparation failed before
creating current, reconciliation still works: no successor-dependent deletion
runs, all existing failed/pending output paths remain tracked for the next plan.
That receipt says `build_failed_outputs_preserved`, never cleanup complete.

A successful build with interrupted cleanup records each intended unlink/move
in a small append-only journal before performing it. Resume checks the sealed
inventory plus completed operations and continues without another backup or
full payload hash pass. Unknown new files, changed retained copies, open files,
linked consumers or live release references stop cleanup. All intermediate
states block another batch. Never delete state.json or weaken a guard to bypass
pending cleanup; reconcile its exact receipt and named paths.

State/lock is shared across all three checkouts at
`~/Library/Application Support/WaddleWarsBuildRetention/`. The wrapper guards
normal CLI entrypoints, including isolated Android signing Python. Read-only
inspect/help/serve commands and normal unit tests remain available. Python
library callers, new helper scripts and raw Godot commands must be orchestrated
inside the same wrapper and register their exact outputs; arbitrary shell or
third-party compiler invocations cannot be universally intercepted.

Frontend evidence now uses the planned current batch's `frontend-evidence` and
`import-failure` paths instead of new random persistent evidence directories.
List those paths in `owned_outputs`. Runner Web QA `prepare` requires `--out`.
Capture scripts require planned outputs; set explicit `out=`/`output=` where
supported. Temporary fixture cleanup traps remain in place. Existing old
receipts/tool hash pins are historical: do not silently repin/rebuild signed
packages because cleanup tooling changed.

Two legacy QA creators previously retained unmanaged `/tmp` projects indefinitely.
Hero atlas now keeps its isolated project inside its tracked QA batch. Dusk
raster uses one batch-owned source snapshot as its working project, eliminating
the second full project copy. Neither change deletes an existing old project.
Current/fallback Android, iOS, Web and accepted QA roots are registered at rollout;
bootstrap only records retained receipts and does not claim a cleanup run.

## Generation boundary enforcement (October 30)

A current/fallback parent no longer covers registered child generations. Each
registered generation must be retained at its exact root, explicitly retired
with sealed proof, or covered by the existing owner-authorized retention
exception. The registry carries the original destination list through current
and fallback transitions. A third generation must dispose of the superseded
fallback before its command starts; missing preservation blocks the producer.

Old umbrella plans are historical receipts, not reusable plans. Do not edit
them or reset shared state to bypass a rejection. Prepare a new leaf-scoped
plan and reconcile any legacy parent registry entry against the completed
cleanup receipt and exact still-live children. Unknown legacy ownership fails
closed; signed/current dependencies remain protected. Owner exceptions for
native 50/51 remain valid and unchanged.

The producer performs preservation once while superseded outputs are known:
reuse verified objects, upload/read back new bytes, publish CURRENT, then seal
the explicit retirement. Normal execution checks unchanged file identities,
membership, active dependencies and provider identity; it does not repeat payload
uploads, downloads or hashing. A time cutoff may select receipt-backed candidates,
but never establishes preservation or authorizes deleting a current generation.
