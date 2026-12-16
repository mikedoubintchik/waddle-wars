# Visual archive in Google Drive

Google Drive is the canonical archive for the full 67-page catalogue, desktop/mobile comparisons, Penguin design references, and animation review media. Keep a usable full catalogue and a separate Penguin collection. A local Studio or `qa_shots/` directory is an ignored working cache; neither a Git snapshot nor an archived chat proves its media is preserved.

Commit small machine-readable inventories and receipts under `docs/review/visual-archive/`. Store verified Drive file/folder IDs and links, logical paths, SHA-256 hashes, byte sizes, dates, evidence status, and known gaps there. Detailed inventories may use JSONL; short context may use Markdown. Keep binary media, encoded media blobs, generated gallery copies, ZIP bundles, and downloaded caches out of that directory and out of Git. The narrow ignore rules protect this metadata directory; do not bypass them with force-add.

Existing runtime assets, authored sources required by the build, and Git history stay in place. This storage convention does not authorize removing tracked art or rewriting history. New archive media belongs in Drive, with local preparation under `qa_shots/`.

## Inventory and evidence labels

Preserve available original bytes before packaging. Include gallery HTML/scripts and manifests, references, original desktop/mobile captures, accepted capture records, sidecars, and any derived comparison/contact sheets needed to browse the collection. Keep raw private sidecars in a restricted archive location; public gallery copies remain sanitized. Do not widen existing sharing to make verification easier.

Every file record identifies its role, source or original path when known, capture/view date when known, original SHA-256 and size, destination Drive ID, and readback result. Distinguish the time an image was viewed in chat from its capture time. Record unknown values as unknown; never invent timestamps or Drive IDs. A pending upload has no verified destination ID.

Preserve missing or partial evidence honestly:

- **Original verified:** recovered/uploaded bytes match a recorded original hash.
- **Archived display:** exact bytes recovered from a conversation image; identity with the original full-resolution capture is unverified.
- **Historical fallback:** intact older evidence retains its original date and review limits.
- **Recipe only / incomplete / missing:** required media or dependencies are absent; describe the exact gap.

A contact sheet can preserve overview evidence without restoring its individual full-resolution frames. Recovery, copying, upload, or packaging creates no new capture, visual acceptance, production promotion, or device-test result. Preserve existing acceptance only when its original record and bound media can be verified.

## Animation preservation

Archive each available animation as its original video/GIF bytes or complete original frame sequence plus frame order, frame rate, timing, and loop metadata. Include the relevant source model/rig/clips, material and texture dependencies, source hashes or immutable source revision, and the scripts/configuration used to generate or review it. Store the recipe and tool versions needed to reproduce the work separately from the original rendered evidence.

Keep reference animation, candidate animation, and production gameplay evidence labeled by role. A few recovered stills do not establish a complete animation. If a clip or sequence is missing, retain available sources and recipes with an explicit `recipe only` or `incomplete` status. Any later regenerated preview is a new dated derivative; it must not replace or impersonate the original review bytes.

## Preservation gate before archival or cleanup

Apply this sequence before archiving a chat with an attached worktree, archiving/removing a worktree, or deleting local visual evidence. Treat chat archival as potentially removing the attached checkout and its ignored files.

1. Inventory the available gallery, references, animation media, and required sources. Resolve links into a self-contained archive. Record missing items and their known hashes; preserve the available subset without calling missing media complete. Snapshot the local inventory hashes before upload.
2. Upload original bytes to a dated Drive collection. Reuse a previously verified Drive object only when its identity and exact SHA-256 match. Preserve dated predecessors and sharing. Do not convert binary evidence into native Docs or silently transcode it.
3. Read back every newly uploaded file's bytes and verify SHA-256 and size against the frozen local inventory. Verify referenced reused objects are accessible and remain bound to their recorded byte identity. An upload response, folder listing, thumbnail, preview, or filename match is not sufficient. If byte readback is unavailable, mark that object unverified and keep the local copy.
4. Verify the archived manifest, full catalogue links, both view orientations, and Penguin collection dependencies. Record which animation sequences are complete and which remain missing or recipe-only. Store a small receipt with the verified IDs, hashes, counts, known gaps, and readback time outside the worktree being removed; keep its repository copy in `docs/review/visual-archive/`.
5. Update the Drive `CURRENT` pointer only after the available archive and its manifest are verified. Point it to the exact dated collection and manifest hash, retaining any partial-recovery status and known gaps. Read back `CURRENT` and verify both its target and manifest identity. Do not promote an incomplete recovery to a complete or newly accepted gallery.
6. Only after this gate succeeds may local working copies be retired. Preserve any file whose upload or readback is pending. If a step fails, leave `CURRENT` unchanged, keep the worktree/evidence, and report the specific pending object or check. Code/source preservation and any applicable repository release checks remain separate requirements.

For incremental gallery delivery, use the existing [delivery delta](gallery_iteration.md#limited-delivery) to avoid redundant uploads, then supplement it with preservation-only inputs such as raw sidecars and animation sources. A browser package's small presentation inventory is not automatically the full source archive.

The final verified Drive destination and file IDs come from the actual upload/readback receipt. No example or historical link in these guides establishes the current archive location.

<a id="local-retention-mandatory-successor-cleanup"></a>

<a id="local-retention-space-triggered-cleanup"></a>

## Local retention: cleanup after completed batches

Owner clarification, 2026-10-24: close the **whole superseded batch**, including historical project copies, unsigned packages and QA folders. Cache-only deletion is partial work. The producer identifies current/fallback outputs and seals the retirement inventory; the archive writer preserves new unique bytes, reuses prior proof for unchanged bytes, publishes/verifies `CURRENT` last and retires eligible complete folders. Move useful small logs, receipts and recipes outside retired roots. Record a specific blocker for each remaining batch; do not treat missing preservation as a permanent exemption or make another local backup. Report measured available-space changes in GB/MB; logical removed bytes are a separate metric. Active work, signed releases and device state retain their existing protections.

Keep **one shared, usable full local restore**, plus the current request's working evidence. Dated history belongs in Drive. Do not create another complete local restore just to increment an iteration or republish unchanged evidence. Reuse the shared restore and content-addressed archived objects.

Owner update, 2026-10-23: **successful build/QA batch completion triggers bounded cleanup of known outputs and their verified predecessors, regardless of free space.** Identify retained current outputs, at most one useful fallback when needed, one warm cache per platform and the shared full restore before creating a successor. The owner removed any requirement to keep a previous native build on November 12; `fallback: []` is valid. Reuse stable locations; do not make dated duplicate full restores. Once replacement checks pass, retire inactive regenerable intermediates and byte-proven duplicates from those explicit paths. Clean already-preserved duplicates first; do not hold that work behind archiving unrelated unique files. Preserve active worktrees, uncommitted work, current test outputs, signing material, canonical signed releases, source snapshots/recipes, saves outside retired test devices and unique unpreserved evidence.

For QA media or historical source/packed copies, reuse content hashes and prior raw-readback receipts with fresh provider identity/size/change checks for unchanged transports; upload and raw-readback only new unique bytes. Keep an exact alias/hash manifest and recreation instructions, complete the preservation gate, publish/verify `CURRENT` last, and validate the retained catalogue before deletion. Reuse the existing verified full restore; do not create replacement full backups, downloads, object caches or restoration staging merely to perform cleanup. Keep small receipts, exact Drive IDs/hashes and restore recipes. Pending/unknown uploads or changed objects remain local with an explicit pending reason. Never use age alone as proof of obsolescence.

Fast path for a properly archived batch: the producing agent writes a small, sealed retirement receipt while the batch is still known and inactive. Bind exact paths, file hashes/bytes and local identity/change stamps (device, inode, size, mtime_ns and ctime_ns), exclusions, retained dependencies, verified Drive IDs/readback receipts and published index/CURRENT identities. The immediate cleanup reuses this proof: check only that listed paths and identity stamps are unchanged, no new files appeared in the named batch, and no active consumer/live reference needs them. Use a cheap archive-availability/identity check once per batch when needed; do not re-download payloads, rehash unchanged full trees, repeat a full restore, or scan unrelated worktrees on every cleanup. Delete only the receipt's explicit eligible paths and record actual free space. A missing receipt, changed file, unknown new path or changed dependency falls back to targeted verification of that item; it does not trigger rebuilding the entire archive. Receipt reuse is evidence, not an assumption that a dated folder was uploaded.

The **15 GB free (15,000,000,000 bytes)** threshold applies to unsolicited broad cleanup scans/recovery and device retirement, not routine bounded cleanup after a batch. At or above it, skip broad cleanup-driven scans. Below it, reclaim a bounded set of proven regenerable caches first and stop broad recovery once restored unless the owner explicitly requested more. Do not create a separate cleanup monitor. Batch success does not authorize deleting release archives or retiring devices. Retired test-device state follows the recipe-only default below.

Before retirement, check current gallery entrypoints, incoming symlinks, active servers and other worktrees. Rebind live dependencies only to byte-identical retained files and validate affected galleries. Do not move the shared restore while other worktrees link to it. The current shared restore is recorded in the latest storage-retention receipt under `docs/review/visual-archive/`.

Use `retire_visual_cache.py` for explicit whole-root retirement. It defaults to a dry run, accepts only directories below the chosen workspace's `qa_shots/`, requires an index-bound completed preservation receipt and exact `CURRENT` readback, checks incoming symlink dependencies, and refuses every file absent from verified archive objects/chunks or a separately verified audit ZIP. Its `--receipt` must live outside retired roots. Supply all related QA/worktree roots with repeated `--dependency-root`; inspect active servers and textual entrypoints separately. Add `--apply` only after reviewing the plan. Newly created files or changed hashes stop retirement; it never recursively force-deletes leftovers.

Run `python3 tools/qa/retire_visual_cache.py --help` for required paths. Bind `--index-sha256` to the published index, use the completed gate receipt's current pointer identity, and retain the frozen plan/deletion receipt. Verify the retained catalogue again and record actual available disk space after cleanup. Logical removed bytes are not physical space savings on APFS.

Offline destructive-boundary checks: `python3 tools/qa/test_retire_visual_cache.py -v`.

## Test device retention

Reuse named QA devices; do not create dated duplicates per build. Keep the active Android billing device and any distinct actively used Android configuration, one current small iPhone, one large iPhone and one useful iPad profile. Additional devices require a concrete current testing need. Keep only runtimes/system images required by retained devices or an explicit compatibility test.

Only when the cleanup trigger is met or the owner explicitly requests device retirement, retire superseded devices after replacement testing using `avdmanager` or `simctl`. Check running processes and current test notes first. Keep recreation recipes: exact device type, OS/runtime or Android system-image package, configuration and creation commands. Verify those recipes remain usable before removal. **Do not create or retain old app-state backups, saves, userdata images or snapshots unless the user explicitly asks.** During otherwise authorized device retirement, discard that old state without creating a backup or seeking another confirmation. Preserve current active-device data and required QA evidence separately; this default does not authorize removing unrelated user files or production data. If the user requests an app-state backup, verify its bytes and keep it in restricted storage outside disposable QA caches; do not publish account/session data as gallery evidence. Record retained devices, removed IDs, recipe paths, any explicitly requested backup paths, runtime dependencies and actual free space. Do not start devices just to perform storage cleanup.

## Restore a local preview from Drive

The Drive snapshot includes a portable `restore-tools/README.md` and `restore_from_drive_downloads.py`. Prefer that entrypoint when restoring its downloaded ZIP bundles: it verifies the index-bound metadata, whole bundles, declared regular-file members, and original object bytes before calling the materializer below. Its README gives the exact download layout and gallery entry path. The portable scripts require no repository checkout, network access, credentials, or extra packages.

Use the connected Google Drive tools to read the verified archive index and fetch its exact file IDs. Download the inventory and each required content-addressed ZIP bundle; verify every bundle's SHA-256 and size against the index before extracting anything. Bundles are capped at 60 MB and store original objects as `objects/<sha256>`. Also fetch every reused original listed in the index from its existing Drive ID/folder. Those files may not be duplicated in a new bundle; omitting them leaves the restore incomplete.

Place the verified object bytes in a local ignored cache, with each file named by its lowercase SHA-256 and no extension. When unpacking a verified bundle, accept only regular files named `objects/<64 lowercase hex characters>` that the inventory declares; reject traversal, symlink entries, unknown entries, and conflicting object bytes. Flatten that known `objects/` prefix into the cache. The restore helper does not download, authenticate, or extract ZIP files.

The restore manifest is JSON with integer `schema: 1` and a nonempty `files` list. Each file requires `logical_path`, `sha256`, and integer `bytes`; additional provenance/Drive fields are preserved in the downloaded manifest but are not needed for materialization. Multiple logical paths can refer to one identical object. All expected objects, including reused Drive originals, must be available before restoring.

From the repository root, after obtaining the actual manifest and object cache:

```sh
python3 tools/qa/restore_visual_archive.py \
  --manifest qa_shots/drive-restore/archive-manifest.json \
  --objects qa_shots/drive-restore/objects \
  --output qa_shots/drive-restore/restored
```

These are local destination examples, not a claim that a download already exists. The output parent must exist; the output itself must be empty or absent. The helper verifies all object hashes/sizes before writing, rejects unsafe or duplicate paths and symlinks, preserves original bytes, and stages the complete result before replacing the empty destination. It prints a hash-bound restore receipt and does not change capture/review status. A missing original, damaged object, or populated destination fails instead of producing a misleading partial gallery.

Serve the restored directory containing the gallery's `index.html`, as identified by the manifest's logical paths, using a local server bound to `127.0.0.1`. Reuse the existing Studio server when appropriate; do not launch an engine to view static evidence. Check the catalogue, both orientations, Penguin collection, media links, and preserved missing/incomplete labels before handing off the preview. Keep download caches and restored media ignored; only a small receipt belongs in Git.

Offline helper checks:

```sh
python3 tools/qa/test_restore_visual_archive.py -v
```
