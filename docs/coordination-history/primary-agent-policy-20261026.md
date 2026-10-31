# Release validation budget — owner update October 24

Browser-first validation, maximum 5–10 minutes per frozen candidate. This owner instruction supersedes broader release-only manual/gallery/device repetition below.

- Main regression path: existing automated Godot fixtures and browser harness. Budget up to five minutes; select checks by changed behavior and reuse exact unchanged component/source-bound passing receipts.
- Owner further clarified shared Godot gameplay/UI can be accepted across platforms using representative screen sizes; do not repeat shared behavior on every device. Native-only integrations remain separately scoped.
- Native smoke: up to five additional minutes, only changed native boundaries (boot/package identity, platform SDK/auth, consent/network delivery, billing when changed). Android emulator sufficient. Personal iPhone checks only for a changed iOS-specific risk that browser/simulator evidence cannot cover; no routine full gameplay replay.
- Do not refresh the full gallery for a platform/config-only release without a demonstrated visual dependency. Actual UI changes retain focused desktop/phone reference comparisons. Shared unknown visual dependencies must be resolved during development, not expanded into a release-day catalogue campaign.
- At ten minutes stop validation and report pass or the exact failure/gap. Never label timed-out/skipped checks passed. Fix a reproducible failure separately; run only affected checks on its next candidate. No repeated identical installation attempts, environment repair loops, or new framework adoption inside the release gate.
- Keep build/sign/upload/store-processing time separately visible; do not disguise it as validation or promise a total release duration from the validation budget. Check emulator/storage/signing readiness before a release; reuse stable prepared environments.
- Required local checks remain applicable; move deterministic regression work into development automation and reuse valid evidence. A required unverified gap blocks release and is named, rather than silently waived to meet the clock.
- Record candidate identity, elapsed validation time, actual check results, reused evidence, native rationale and blockers in one compact receipt. Delegate bounded independent analysis/checks with exclusive ownership and one completion handoff; no status ping-pong.

Detox documentation targets React Native; this Godot game keeps its existing browser/Godot automation. Evaluate a native adapter only as separately scoped work supported by a real unmet native need.

# Project coordination

The owner designated **Waddle Wars Orchestrator** as this project's coordinating
chat on 2026-10-19. Read [coordination state](docs/ORCHESTRATION.md) before assigning
work or choosing an implementation baseline. The current iteration proposal is
[First ten minutes + Founder Pack](docs/NEXT_ITERATION.md); it is a plan, not
release authorization. Existing release monitoring retains its recorded owner.
The primary checkout and latest released worktree differ: do not infer current
runtime from Git HEAD, README, or the historical BUILD_STATUS.md headline.

# Shared design system

For reference images or in-game UI, use the
[approved design system](/Users/ninja/.codex/worktrees/shop-local-purchases/waddle-wars/docs/design-system/README.md)
in the selected implementation checkout. Its pinned catalog binds references
to existing Godot style helpers, exact fonts, native assets and approved full-page
evidence. Do not infer a new style from legacy/rejected cutouts or copy this
primary checkout's older runtime into the implementation checkout.
Compare full reference/current views side by side before visual acceptance.

# Incremental visual QA

For work that can change visible game pages, use **one snapshot at the start of the user turn**, before editing runtime files. Accumulate all work/checks for that request. **Capture frames only once all work is complete at the end of the entire turn**, never after each internal sub-iteration or partial fix.

1. Run `tools/qa/gallery_iteration.py start` with the latest accepted gallery as the base. It hashes runtime files, including untracked files; Git HEAD is not the baseline in this dirty workspace.
2. Finish all edits and local checks, freeze sources, then run final `plan`. Intermediate `plan` calls are metadata-only and do not authorize captures. Use its desktop/mobile capture matrix. Unknown runtime dependencies require a conservative full-catalogue refresh; do not silently exclude them.
3. Capture the requested views through the coordinated silent Chrome workflow. Run `review`, inspect originals against references, then record explicit acceptance. Failed or missing views remain pending.
4. Run `build` and `delivery-delta`. Keep the full left page list, dated older evidence, and the This turn view. Publish only changed files after verification; update any current pointer last.

Exact commands, source scope, acceptance rules and tests: [incremental gallery guide](tools/qa/gallery_iteration.md).
Do not regenerate unchanged screenshots or references merely to obtain a new iteration number. Coordinate browser/export ownership; these tools never start an engine or browser.

# Durable visual archive

Google Drive is the canonical archive for the full 67-page gallery, Penguin references, and animation review media. `qa_shots/` is an ignored local working cache, not a backup. Commit only small archive manifests, hashes, verified Drive IDs, and preservation receipts under `docs/review/visual-archive/`; keep gallery media out of Git. Existing runtime assets and source history remain unchanged.

Before archiving a chat with an attached worktree, archiving/removing a worktree, or cleaning visual evidence, complete the [visual archive preservation gate](tools/qa/visual_archive.md): preserve available originals and animation sources/recipes, verify uploaded bytes by readback, publish `CURRENT` last, and verify that pointer. Missing originals, incomplete animations, and recovered display images must keep honest labels. Never assume chat or Git archival preserves ignored media.

# Build storage hygiene

## Executable build/QA cleanup gate — owner update October 25

All build preparation, import/export, signing/verification batches and persistent
QA captures must run through `tools/storage/build_batch.py run --plan <sealed-plan> -- <command>`.
Read [executable retention workflow](tools/storage/README.md). Producer owns plan,
Drive preservation and cleanup; never ask owner to prepare cleanup paperwork.
One outer batch owns all phases and their exact `owned_outputs`; do not clean
between export/sign/verify. Raw Godot or Python API calls use the same wrapper.
Successful command alone is not batch completion: automatic cleanup must finish
and produce its actual-space receipt. Failed/interrupted/pending cleanup blocks
another batch until targeted resume/reconciliation; never bypass/delete state.
Keep current + one useful fallback/platform, one warm cache, shared full restore,
active source/worktrees and canonical signed releases. Retire whole verified
superseded batches; missing Drive proof is work to finish before another batch,
not permission to accumulate more. Cache-only receipts must name remaining whole
batches; signed-release exemptions cover exact artifacts/receipts, not all stale
source/cache folders around them. New tools must register output paths and join
this gate. No age-based deletion, new full backup, or release/device retirement.


Owner clarification, 2026-10-24: **retire whole superseded batch folders, not just their import caches.** Preserve distinct historical source snapshots, unsigned packages and QA originals in the verified Drive archive, reuse already verified objects, then retire the complete inactive folder once its dependencies and replacement are checked. Move useful small logs, receipts and recipes outside retired folders. A cache-only pass is partial cleanup: name any remaining whole batches and the exact preservation blocker. Do not leave archive-ready batches indefinitely pending or create replacement local backups. Report actual free space gained in human-readable GB/MB, separately from logical file sizes.

Owner update, 2026-10-23: **finish every successful build or QA batch with a bounded cleanup of that batch and its verified superseded outputs, regardless of free space.** Before creating files, identify the current output, one useful fallback per platform, reusable warm cache and shared QA restore. Reuse stable working locations; do not create dated duplicate restores or archive staging sets. After the replacement passes its applicable checks, inspect only those known batch paths for running builds, open files, release references and cross-worktree dependencies. Remove inactive, proven regenerable intermediates and exact duplicates with verified retained sources. Never remove active outputs, worktrees, uncommitted work, signing material, canonical signed releases, or unpreserved source/evidence. Preserve exact paths and recipes in a small receipt; measure actual available space before and after.

Do the cheap cleanup first. Reuse content hashes, prior successful raw-readback receipts and fresh provider identity/size/change checks for unchanged archived payloads; upload/read back only new unique evidence. Publish and verify `CURRENT` last before retiring archived QA copies. Do not delay already-verified duplicate retirement while preparing unrelated unique archives, and do not create replacement full backups, restores or downloads for cleanup. Changed or unproven content stays local with an explicit pending reason.

Fast path for a properly archived batch: the producing agent writes a small, sealed retirement receipt while the batch is still known and inactive. Bind exact paths, file hashes/bytes and local identity/change stamps (device, inode, size, mtime_ns and ctime_ns), exclusions, retained dependencies, verified Drive IDs/readback receipts and published index/CURRENT identities. The immediate cleanup reuses this proof: check only that listed paths and identity stamps are unchanged, no new files appeared in the named batch, and no active consumer/live reference needs them. Use a cheap archive-availability/identity check once per batch when needed; do not re-download payloads, rehash unchanged full trees, repeat a full restore, or scan unrelated worktrees on every cleanup. Delete only the receipt's explicit eligible paths and record actual free space. A missing receipt, changed file, unknown new path or changed dependency falls back to targeted verification of that item; it does not trigger rebuilding the entire archive. Receipt reuse is evidence, not an assumption that a dated folder was uploaded.

The **15 GB (15,000,000,000 bytes)** threshold now governs unsolicited broad cleanup scans and device retirement, not the bounded cleanup at batch completion. At or above it, skip broad cleanup-driven inventories/recovery; below it, reclaim a bounded set of proven regenerable caches first and stop broad recovery once restored, unless the owner explicitly requests more. Keep one useful warm cache per platform, the existing 10 GiB Android / 6 GiB Web minimum build reserves, and serialized package import/export. A successful build does not authorize device retirement or removal of release archives.

Preserve source snapshots/recipes, save data (except retired test-device state governed below), signed release artifacts, QA originals, and logs/receipts. Delete source copies or packed-file duplicates only after verifying every removed byte has a retained source. Import caches require retained non-LFS source files and import settings; retain orphaned or unproven cache entries. Unique visual media requires the visual archive preservation gate and verified Google Drive readback before deletion. Record cleanup paths, byte counts, preservation checks, and resulting free space.

# QA restore and test-device retention

Keep one shared full local QA restore plus current working evidence and any still-unpreserved unique files. After a successor QA batch is validated and its new originals, final evidence and recipes are verified in Drive, promptly retire superseded duplicate restore/object/download/readback/staging sets; do not wait for low disk space. Reuse the shared restore and archive inventory rather than rematerializing historical copies. Complete the preservation gate, verify `CURRENT`, check live dependencies and validate the retained catalogue before deletion. Use `tools/qa/retire_visual_cache.py`; follow the [batch-completion retention workflow](tools/qa/visual_archive.md#local-retention-cleanup-after-completed-batches). Never delete pending/unknown uploads or unpreserved unique files.

Reuse current QA emulators/simulators instead of creating dated duplicates. Retire replaced devices only when the cleanup trigger is met or the owner explicitly requests retirement, after replacement testing; retain active test configurations and required runtimes. Keep recreation recipes (device type, OS/system image, configuration and creation commands). Do not create or retain old app-state backups, saves, userdata images or snapshots unless the user explicitly asks; otherwise discard that state during authorized device retirement. Preserve current active-device data and required QA evidence. See [test device retention](tools/qa/visual_archive.md#test-device-retention).

## Android device acceptance — owner update October 24, 2026

Android emulator verification is sufficient for current and future releases. Do not request a physical Android phone or block release on its absence. Use the existing emulator and authorized ADB CLI workflow. Label evidence as emulator evidence; preserve signing, package, consent/network and actual billing gates where applicable. This supersedes earlier Android physical-device requirements.

## Store access — owner update October 24, 2026

Use CLI/API/Fastlane for Apple and Google store operations wherever supported. Reuse scoped credentials without exposing them. Browser login is a fallback for required unsupported actions or initial credential setup, not the default release workflow.
