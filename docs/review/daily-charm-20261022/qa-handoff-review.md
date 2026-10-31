# WW-20261022-QA-HANDOFF-r1

Status: recommendation complete; implementation not authorized by this assignment. Coordinator acceptance pending.

## Scope and inspected identity

Checkout: `/Users/ninja/.codex/worktrees/shop-local-purchases/waddle-wars`.
Coordinator supplied runtime baseline: `a60505bc2cea67231a6c22ef2d3cbcc202eae5b803662c76e3cebc1a042b7e9c`, with zero turn-start drift. This read-only review did not recompute the whole runtime fingerprint or certify current runtime parity. Only this report was written.

Inspected files and SHA-256:

- `run_tests.sh`: `8d051d41e3cded0952151ad987bbda7d36b474115bddced20751d09acbe56052`.
- `tools/qa/chrome_reference_export.py`: `349f142dc5b76ab34d9db3a7d555177949b272cccabbd21d47667cd56676d991`.
- `tools/qa/gallery_iteration.md`: `5344b1c422447d3b5bbc22d5a02872f0dcaffd30ecb0c35d50cbeee046279d45`.

Also read primary `docs/ORCHESTRATION.md` for the existing handoff contract. No engines, builds, browser, live actions, automation changes, cleanup, test execution, or dispatches performed. Actual new test counts: 0 pass / 0 fail / 0 skip; no test result inferred from static inspection.

## Finding

`run_tests.sh:30` already unions filters, so affected cases can share one isolated import. At lines 242–305 it deliberately omits `.godot` and always runs serialized `--import`, even for filtered or host-only selections. Lines 310 onward independently validate freshly discovered runner classes. Its EXIT trap at line 184 deletes the temporary project, ensuring the next invocation starts cold. This is an intentional fresh-clone regression check, not an accidental redundant command that can simply be removed.

`chrome_reference_export.py:57–144` already validates an extremely narrow UI change set, engine identity, source/settings/profile/preset provenance, imported source/destination checksums, and exact payload membership. It copies only `.godot/imported`, using independent copy-on-write files on macOS. At lines 253–318 it still runs normal serial import, fresh export and pack checks. Therefore export cache reuse does not remove or explain the test runner's independent cold import. The supplied 739 assets / 4.844 seconds export result and approximately three-minute test cold-import cost are coordinator observations, not measurements rerun here.

## ONE recommended optimization

Add an explicit **local UI iteration test-import seed** mode to `run_tests.sh`. Reuse only verified `.godot/imported` asset payloads from a prior successful native test preparation. Keep a new isolated project and user directory for every invocation, then run the existing serial `--import`, fresh class discovery, class-cache assertion, fixtures and diagnostics unchanged. Default invocation remains cold. No test-result caching, class-cache copying, test omission, or warm-cache release certification.

Smallest implementation scope: `run_tests.sh`, one dedicated `tools/qa/test_import_seed.py` helper, its focused `tools/qa/test_test_import_seed.py` unit tests, and a short lane/invalidation section in `tools/qa/gallery_iteration.md`. Do not broaden or weaken the already-working Web exporter. Its Web-transformed project/profile is not a native test seed. Mirror its strict asset validation in the narrow helper; do not call its Web-specific `import_seed_plan` against the test snapshot.

Proposed entry point: explicit `WW_TEST_IMPORT_SEED=/absolute/path/to/verified-seed ./run_tests.sh FILTER...`; emit `lane=local-ui-iteration` in evidence. Require nonempty filters and fail if explicitly requested warm mode is used for an unfiltered release run. The existing no-environment-variable path remains the cold gate. Compatibility mismatch falls back to cold before copying and records the reason; corruption or copy/readback failure after copying aborts that invocation rather than testing a partial cache.

### Exact reuse and invalidation rules

1. Seed must have a versioned manifest, successful serial-import/restoration receipt, error-free import diagnostics, and an exact Godot executable SHA-256 plus version. No legacy engine-version-only exception for this new mode. Include host OS/architecture and import scheduling helper hash in the key. Any mismatch, missing provenance or unsupported manifest version means cold import.
2. Hash the complete actual isolated snapshot: all copied `art_src`, `assets`, `data`, `scenes`, `scripts`, `tests`, `tools`, `addons`, backend fixture sources/config, bridge files, `.gitattributes`, export presets and project settings, including additions/deletions and ignored/untracked copied inputs. Only changes to `scripts/ui/main_menu_premium.gd` and `scripts/ui/runner_hud.gd` may reuse this first version. Unknown or any other changed input means cold import, including custom import scripts/dependencies, fixture changes and tool changes. Do not use Git HEAD, file timestamps or gallery scope as the test cache identity.
3. Normalize only the two generated custom-user-directory entries inserted by the test harness when comparing project settings. Pin the normalization recipe/harness hash and verify exact isolated identity separately. Any other project-setting change invalidates. The current run retains its new user directory; seed contains no save data.
4. All `.import` sidecar paths and bytes must match exactly; bind every imported source to the current source hash and Godot source MD5. Validate every `dest_files` payload and destination MD5 plus SHA-256, allowing only regular files directly under `.godot/imported`. Missing/extra/unknown files, symlinks, traversal, external dependencies or incomplete import records invalidate. Require exact cache membership and SHA readback after copy.
5. Cache contains only imported asset files/checksums plus its small provenance manifest. Never retain/copy global script class cache, UID/editor cache, shader/runtime state, project overrides, test results or `user://`. Fresh serial import and existing runner class-cache check always execute. No Web seed, candidate-only art export or platform-crossed cache reuse.
6. Capture the candidate seed immediately after successful import/class validation, before fixtures can mutate the isolated project. Publish its manifest atomically only after selected tests finish successfully with no failures or skips; failed/interrupted preparation never becomes a reusable seed. Keep the source seed immutable and independently copy files. Retain one useful test seed, respecting existing storage policy; do not trigger cache retirement or directory scans merely because a successor exists.
7. A changed UI script still invalidates affected behavior/visual evidence. Warm imports reuse assets, never prior passing test results. Concurrent source drift requires a new snapshot; record initial/final snapshot hashes, resolved filters, selected counts, seed/fallback, copied hashes, reimport count and import elapsed time. Serialize package import/export ownership through coordinator as today.

### Small acceptance experiment

Use one frozen candidate. Run the same affected filter union cold, then warm; preserve both import and per-fixture logs. Require identical selected case/assertion counts and all pass, fresh runner-class proof and isolated save reset, zero unexpected diagnostics, intact source/seed hashes, and a measured reduction in import time. Test fail-closed boundaries without Godot through synthetic files: engine/helper/settings/source/asset/sidecar drift, added/deleted/unknown files, corrupt checksums, traversal/symlinks, wrong platform, interrupted publication, independent copies and unfiltered warm invocation. A subsequent full cold gate must still exercise fresh-clone loading. Do not promise the export's 4.844-second timing for native tests; actual warm-test benefit remains unmeasured.

## UI-only checks versus release gates

For this UI iteration, batch affected behavior fixtures once after final edits, run checks for changed QA helpers, freeze sources, and use the gallery's final dependency matrix. Capture changed interactions first, with desktop/mobile startup configured correctly, inspect originals against references, then record explicit acceptance. Exact source/export/PCK/capture bindings and delivery-delta checks still apply; unknown runtime dependencies require full catalogue refresh. Reuse unchanged accepted views with their original dates. Passing bounds/geometry or browser touch emulation does not prove visual fidelity or physical-device behavior.

These are local iteration checks. Filtered `run_tests.sh`, warm-import timing, headless-only runs, `art_review_integrity --review-fragments`, and a gallery preview do not establish release readiness. In particular `run_tests.sh:488` explicitly separates review-fragment integrity from strict production `python3 tools/art/validate_art.py`. Window-required fixtures can report SKIP while the script exits zero; the summary says ALL EXECUTED CHECKS PASSED, not ALL PASSED. Skips and absent optional fixtures remain gaps.

Before any future push/PR/remote test, enumerate the actual applicable workflows/path filters and their complete local equivalents; run all required cold/import, unit/integration/window/browser/platform/pack/art gates for that candidate and environment. Preserve exact source fingerprint and pass/fail/skip receipt; changes invalidate affected results. This assignment did not inspect or execute a full release workflow, native purchase/restore, physical-device test or final publication check, and cannot certify those gates. No new release action is implied.

## Completion-driven two-way handoff

1. Coordinator dispatches WW-20261022-QA-HANDOFF-r1 once, naming baseline, sole writable report and exclusions. Worker returns completion in its final response with assignment/revision, result, report path/SHA, inspected inputs, recommendation and gaps. No callback message, additional worker or ACK turn.
2. Coordinator calls `wait_threads` on the worker thread with its saved cursor and at most 60 seconds per wait; completion/needs-attention returns immediately. Work independently between waits. Persist `afterCursor` in the coordinator-owned ledger. The five-minute continuation is a recovery backstop, not a prerequisite to collect an already-finished result.
3. Coordinator reads the returned artifact once and records one disposition: accepted, a specific material correction under this assignment/revision, or blocked with the exact unblock event. Accepted completion closes the assignment without messaging the worker. No repeated status pings, ACK-only replies, redispatch or stale-result reprocessing.
4. If correction is material, send one bounded follow-up naming the missing evidence/criterion and changed scope; collect the corrected final via the same cursor mechanism. Worker completion is not coordinator acceptance, and neither expands release authorization.

Recommendation delivered; implementation and measured test-import speedup remain unperformed. Cleanup: none; no task-owned process/server/device created.
