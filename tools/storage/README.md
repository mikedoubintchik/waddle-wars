# Lean Build, Storage & Cleanup Guide

*Owner approved December 20, 2026.* Replaces the earlier sealed-plan, hash-journal, and mandatory Drive-backup workflow with one simple build lock and automatic cleanup.

## Everyday commands

**Run a serialized build or QA export (auto-cleans `--retire` only if the command exits `0`):**

```sh
python3 tools/storage/build_batch.py exec \
  --platform web \
  --current /Users/ninja/Fun/waddle-wars/build/web-current \
  --retire /Users/ninja/Fun/waddle-wars/build/web-old \
  --receipt /Users/ninja/Fun/waddle-wars/docs/review/<topic>/release-receipt.json \
  -- <build-command>
```

- Supported `--platform` values: `android`, `ios`, `web`, `web-worker`, `qa`, `sdk`.
- Add `--allow-output <dir>` if the command writes to an extra managed directory.
- On a failed command, `--retire` folders are kept untouched and the lock is released immediately (no deadlocked `resume` state).
- Free-space reserve enforced up front: `10 GB` for `android`, `6 GB` for `web` / `web-worker`.

**Retire a native release folder after public store approval:**

```sh
python3 tools/storage/build_batch.py retire-native --plan /absolute/path/to/plan.json
```

**Reconcile deleted paths from the lock registry:**

```sh
python3 tools/storage/build_batch.py prune-registry
```

## Rules

1. **One active build folder per platform:** Keep 1 current working folder per platform (plus any native submission still waiting on store review). Overwrite in place or pass `--retire` on the next build.
2. **Delete once publicly live:** Retire local Android/iOS build folders (including signed IPA/AAB packages and caches) once Google Play or App Store confirms public release. The stores and Cloudflare hold shipped builds; no local fallback copy is required.
3. **Zero cloud backups for disposable builds or routine QA:** Git versions code and art. Never hash, upload, or re-download disposable builds, intermediate caches, or routine QA screenshots to Google Drive. Reserve Drive for final marketing/store masters and legal/business records.
4. **No sideways duplicate folders or stashed ZIPs:** Never copy old builds into `retired-*-evidence` folders, and never store `.zip`, `.aab`, `.ipa`, `.pck`, or multi-megabyte hash dumps inside `docs/review/`. Keep release receipts small (`< 20 KB`: version, commit, checksum, live verification).
5. **Protected paths:** Never auto-delete `.git`, signing credentials (`.jks`, `.keystore`, `.p12`, `.p8`, `.pem`, `.key`, `.mobileprovision`), active device saves, `qa_shots/marketing-pilot/` (owned by the daily Growth Engine), or the small `docs/design-system/` reference captures (`qa_shots/design-system-*`, `daily-ice-heading-20261022`, `typography-polish-20261022`, `daily-ui-refinement-20261022`).

## Legacy compatibility

Existing release scripts under `tools/release/` and `tools/qa/` still call `build_batch.py`'s `require_lease()`, which accepts both `exec` (lean mode) and legacy `run --plan` leases. Do not create new sealed plans for routine work.
