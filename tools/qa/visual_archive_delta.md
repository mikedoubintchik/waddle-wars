# Incremental Studio preservation

`plan_visual_archive_delta.py` prepares local, immutable metadata and lossless ZIPs. It has no network, authentication, upload, or `CURRENT` capability. Use the existing [Drive state tracker](drive_snapshot_state.md) for upload/readback coordination and the existing portable restore kit for download verification. The [visual archive preservation gate](visual_archive.md) still applies.

The full restore manifest carries every predecessor logical path forward unchanged, then adds the current site and explicitly supplied evidence. The initial site's default entry is `studio/index.html`. For a successor, use a new dated logical prefix and pass `--studio-entrypoint` with its HTML path; never reuse an inherited logical path. Identical bytes share one object even when many aliases need them. The full portable bundle plan references old bundles plus new bundles. **Only `delta-upload-plan.json` describes uploads**: it contains new ZIPs and the two new metadata documents. Never upload the old bundles again merely because they appear in the full restore plan.

Objects are reused only from a SHA-bound `content_readback_verified` predecessor index and a complete local object cache whose bytes are rechecked. The new index retains each prior Drive ID and its original verification evidence. It does not claim that an inherited readback just happened again. New objects remain pending until their own exact remote readback passes. Every original stays whole inside a standalone ZIP capped at 60,000,000 bytes; oversized originals fail instead of being silently split or transcoded.

## Freeze the final inputs

Finish capture review, explicit acceptance, gallery build, delivery delta, Studio packaging, and final browser checks first. Include the complete Studio tree: its 67-page comparisons, references, current captures, dated history, Penguin media, compiled model viewer, license, and viewer build receipt. Preserve the iteration's source snapshots, capture/acceptance records, plans, original sidecars, and export/build receipts. Add purchase evidence separately.

Existing committed runtime assets stay in Git; do not duplicate the runtime asset tree, full export project, PCK, or WASM here. The source snapshot already binds those bytes. Add individual changed source-text files with `--file` when needed for uncommitted work. Preserve code independently before removing a worktree. Raw evidence can contain private local/session context; retain current private Drive sharing and serve only the restored `studio/` directory.

From the Shop worktree, after the final paths exist:

```sh
ARCHIVE_BASE=/Users/ninja/Fun/waddle-wars/qa_shots/drive-preservation-20261013
STUDIO_TURN="$PWD/qa_shots/revenuecat-studio-20261013"
STUDIO_DELTA=/Users/ninja/Fun/waddle-wars/qa_shots/drive-studio-final-20261013

python3 tools/qa/build_waddle_studio.py --validate-only \
  --output "$STUDIO_TURN/studio/site"

python3 tools/qa/plan_visual_archive_delta.py prepare \
  --base-index "$ARCHIVE_BASE/public-metadata/archive-index.json" \
  --base-index-sha256 2d00322eccc2a8477c4bfed7034ea928aa8eb8a20a174a3b28a5fed061f23c37 \
  --base-objects "$ARCHIVE_BASE/readback-objects" \
  --snapshot-id waddle-studio-final-20261013 \
  --tree "studio=$STUDIO_TURN/studio/site" \
  --tree "evidence/gallery-iteration=$STUDIO_TURN/gallery-iteration" \
  --tree "evidence/purchase-e2e=$STUDIO_TURN/purchase-e2e" \
  --tree "evidence/independent-review=$STUDIO_TURN/independent-review" \
  --tree "source/changed-files=$STUDIO_TURN/source-change-preservation" \
  --file "evidence/frozen-export/manifest.json=$STUDIO_TURN/frozen-export/manifest.json" \
  --file "evidence/frozen-export/build.json=$STUDIO_TURN/frozen-export/build.json" \
  --file "evidence/frozen-export/web-pack-memory.json=$STUDIO_TURN/frozen-export/web-pack-memory.json" \
  --file "evidence/frozen-export/web-import-profile-pack.json=$STUDIO_TURN/frozen-export/web-import-profile-pack.json" \
  --file "evidence/frozen-export/qa-auth-isolation.json=$STUDIO_TURN/frozen-export/qa-auth-isolation.json" \
  --tree "source/studio-ui=$PWD/tools/qa/studio_assets" \
  --file "source/tools/build_waddle_studio.py=$PWD/tools/qa/build_waddle_studio.py" \
  --file "source/studio-viewer/viewer.mjs=$PWD/tools/qa/studio_viewer/viewer.mjs" \
  --file "source/studio-viewer/build.mjs=$PWD/tools/qa/studio_viewer/build.mjs" \
  --file "source/studio-viewer/package.json=$PWD/tools/qa/studio_viewer/package.json" \
  --file "source/studio-viewer/package-lock.json=$PWD/tools/qa/studio_viewer/package-lock.json" \
  --exclude 'evidence/gallery-iteration/gallery/*' \
  --exclude 'evidence/*/project/*' \
  --exclude 'evidence/*/node_modules/*' \
  --exclude 'evidence/*/.godot/*' \
  --exclude 'evidence/*/__pycache__/*' \
  --exclude 'evidence/*.pck' \
  --exclude 'evidence/*.wasm' \
  --output "$STUDIO_DELTA"
```

These exact predecessor paths/hash identify the verified October 13 recovery snapshot. For a later update, pass that update's verified index hash and cache instead. The final destination must be new or empty. Inspect `delta-plan-receipt.json`, especially `excluded_paths`, and confirm export/build receipts and source snapshots are present in `upload-file-manifest.json`. Exclusion patterns match complete logical paths, including nested directories. If the export layout has other full-project directories, explicitly exclude them; never exclude an entire export folder when it also holds the required receipts. If any input changes, prepare a new destination and snapshot ID instead of editing the frozen manifest.

For example, a later native-test Studio adds `--tree "studio-native-ingame-20261013=$NATIVE_TURN/studio/site"` and `--studio-entrypoint studio-native-ingame-20261013/index.html`, replacing the example's `--tree studio=...`. The entrypoint must be a safe relative `.html` file included in the complete restore manifest. Directories, missing/excluded files, URL escapes, queries, fragments, absolute paths and traversal are rejected. Finalization checks it again. The archive index and local plan receipt record the selected path; use that path when serving and validating the restored successor.

## Upload content, then publish its exact index

Set `STUDIO_DRIVE_FOLDER_ID` to the actual dated destination returned by connected Drive. Initialize the existing state helper:

```sh
python3 tools/qa/drive_snapshot_state.py init \
  --plan "$STUDIO_DELTA/delta-upload-plan.json" \
  --state "$STUDIO_DELTA/delta-upload-state.json" \
  --folder-id "$STUDIO_DRIVE_FOLDER_ID"
```

Root uploads only those jobs, preserving each returned ID immediately. Use the tracker’s `verify-local`, `attempt`, `uploaded`, and `verified` steps. Read back every new ZIP and metadata document as raw bytes; retain downloaded ZIPs in `$STUDIO_DELTA/readback-bundles`. Keep the prior verified bundles and reused originals accessible at their original IDs. Reconcile an uncertain upload rather than retrying blindly.

Once every delta job is verified:

```sh
python3 tools/qa/plan_visual_archive_delta.py finalize \
  --directory "$STUDIO_DELTA" \
  --state "$STUDIO_DELTA/delta-upload-state.json" \
  --readback-bundles "$STUDIO_DELTA/readback-bundles"

python3 tools/qa/drive_snapshot_state.py init \
  --plan "$STUDIO_DELTA/index-upload-plan.json" \
  --state "$STUDIO_DELTA/index-upload-state.json" \
  --folder-id "$STUDIO_DRIVE_FOLDER_ID"
```

Finalization independently rechecks retained ZIP readback bytes and member hashes. It writes `archive-index.json` once, binding the full manifest and portable plan hashes, inherited IDs, and all new verified IDs. It also creates the separate index upload plan. Upload/read back that exact index using the second state. Seal/read back the index state's receipt using the existing tracker. A verified content state alone is **not** permission to update `CURRENT`: the index itself and the complete restore still need verification.

## Restore before CURRENT

The existing portable `restore_from_drive_downloads.py` works unchanged: download the exact new index-bound `bundle-plan.json` and `upload-file-manifest.json`, obtain all full-plan ZIPs by their verified IDs, and retain the 73 original reused Drive objects (or whatever the successor index declares). The new full plan includes the predecessor bundles, even though only delta bundles were uploaded. Combine downloaded old and new ZIPs in one directory. The object cache uses bare SHA-256 names.

```sh
python3 "$ARCHIVE_BASE/restore-tools/restore_from_drive_downloads.py" \
  --index "$STUDIO_DELTA/downloaded-metadata/archive-index.json" \
  --bundles "$STUDIO_DELTA/all-readback-bundles" \
  --objects "$STUDIO_DELTA/restore-objects" \
  --output "$STUDIO_DELTA/restored"

python3 tools/qa/build_waddle_studio.py --validate-only \
  --output "$STUDIO_DELTA/restored/studio"
```

The restored current entry is the index's `entrypoints.studio` (`studio/index.html` by default); `gallery/index.html` remains the predecessor recovery browser. Point `--validate-only --output` at the selected Studio's parent directory. Verify current 67-page/orientation coverage, media/clip dependencies, and evidence labels. Preserve a receipt for the exact index/manifest hashes and restore checks. The readable guide or a new restore kit should point to that selected entrypoint; the old kit's scripts remain compatible. If publishing a new kit, upload/read back its exact bytes too.

Only then update/read back `CURRENT`, binding the immutable new index Drive ID and SHA-256. Retain previous snapshots and honest missing-history labels. Do not alter the index after publishing it; improvements belong to another immutable delta.

Local checks:

```sh
python3 tools/qa/test_plan_visual_archive_delta.py -v
python3 tools/qa/test_drive_snapshot_state.py -q
python3 tools/qa/test_restore_visual_archive.py -q
```
