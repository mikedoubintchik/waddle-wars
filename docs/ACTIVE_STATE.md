# Waddle Wars — current checkpoint

Updated October30,2026. Coordinator: WW Orchestrator.

## One authoritative checkout

All new work uses `/Users/ninja/Fun/waddle-wars` on `main`. Main now contains the accepted game and completed supporting tools. Consolidation is complete. Resume approved work here; parked analytics needs a separate integration assignment.

Chats represent roles, not permanent copies of the project. Coordinator assigns one writer per file. Use a temporary worktree only for genuinely overlapping edits, with a named owner and integration target. After integration: validate, preserve required evidence, remove the temporary checkout. Do not restart accepted work or create builds in parked branches.

Unfinished analytics is preserved separately on `codex/parked-analytics-20261030`. Original source snapshots: `codex/preserve-main-20261030` and `codex/preserve-analytics-20261030`. These preserve original dirty and untracked source; they are not releases.

## Current releases

- Web1.2.0: `web-20261030-296b4bf86b36`; accepted source `15c451276e3ad2975e3aab404dd5fbb3a1954da2c30d267a0403b8d2bad4d194`. All1,319 runtime hashes match in main. Frozen source/package now `build/guest-leaderboard-release-r2/graphics12`. [Release receipt](review/graphics12-release/receipt.json).
- Native1.2.0 build52 submitted to both stores. Last verified Apple status WAITING_FOR_REVIEW, AFTER_APPROVAL; Google production committed with review requested. No claim of current public availability without fresh store evidence. [Native receipt](review/native12-release/receipt.json).
- Signed Android SHA `f8ec3f703bdd57035b2470e4a492a500b46096749900b33456931bd94b504841`; iOS `9f5483a9c0ce9c78c3aee2a67c22725f2658bdbbda04e774eda167e6c25ea2be`.
- Prior web `web-20261027-b3b378171249` retained as rollback. Source-bound328platform/231graphics checks and32changed/102retained views remain prior release evidence, not newly rerun tests.

## Retention and relocation

Shop checkout retired. Analytics checkout retired after source/evidence validation. Its retained build/QA folders moved into the same relative paths under main, preserving original filesystem objects. Historical receipts retain original paths: translate the old analytics checkout prefix to main when locating retained files. Do not edit sealed historical plans; create a new sealed plan for future batches. Shared retention registry and live references are rebound separately.

Every build/QA batch must finish automatic bounded cleanup before another batch. Preserve current output, one useful fallback, warm cache, shared restore, signed releases, signing material and required evidence. Owner approved obsolete40s/50–51 cleanup; old whole-folder50/51 hold is superseded. Device retirement retains recipes, not old app-state backups.

## Active scope and next step

Consolidation validation and retirement are complete. 951 local checks passed (720 release,49 storage,157 browser/backend,4 reporting,21 collector), zero failures/skips; three wrapper synchronization checks passed. Analytics expansion remains parked; no new release or provider migration is authorized. Daily performance reporting continues from main; Apple monitor unchanged.

[Earlier checkpoint and completed history](coordination-history/checkpoint-before-main-consolidation-20261030.md). Detailed consolidation receipt: `/Users/ninja/.codex/archive-receipts/waddle-wars/main-consolidation-20261030/`.
