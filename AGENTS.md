# Waddle Wars agent entrypoint

## Start here

Read the canonical [current checkpoint](/Users/ninja/Fun/waddle-wars/docs/ACTIVE_STATE.md), then only the referenced evidence needed for the task. Current runtime and canonical coordination are both in `/Users/ninja/Fun/waddle-wars` on `main`. Analytics drafts are parked on `codex/parked-analytics-20261030`. Preserve dirty/untracked source. Never infer the deployed build from Git HEAD.

## Working and communication

- Follow the approved finite queue. One writer per file; coordinator owns integration and serialized build/browser/archive operations. Use [live handoffs](/Users/ninja/Fun/waddle-wars/docs/HANDOFFS.json); read historical records only for a named dependency. Do not restart accepted work.
- Keep current state short and update it in place; link detailed receipts and archive completed history. No duplicate PRD, task tree or status ledger.
- Owner update October26: concise, natural sentences; answer the question first. Avoid forced fragments, dense compressed logs, filler and repeated plans. Show useful rationale: decision, evidence, tradeoff and uncertainty. Do not provide private chain-of-thought or a running internal monologue.
- When reporting a result from another chat or sub-agent to the owner, translate it into plain language. Lead with the outcome, then give the next step or blocker. Keep raw handoff IDs, hashes and tool details in the checkpoint or receipt unless they explain a decision.
- Progress updates describe meaningful results or blockers. Final summaries state what changed, actual validation, remaining work and next step. Use verified milestone percentages when useful; never inflate progress with elapsed time. Embed relevant existing verified screenshots for visual work; do not recapture solely for status.
- Use unchanged upstream Pocock skills selectively: `diagnosing-bugs` for bugs/performance; `tdd` for risky behavior; `handoff` for context transfer; `grill-me`/`grilling` for consequential decisions. `codebase-design` is a supporting dependency, not a required architecture exercise. [Pinned source and updater](/Users/ninja/Fun/waddle-wars/docs/review/harness-simplification/upstream-skills.json).
- Owner-specific overrides to upstream skills: TDD is risk-based, not mandatory for wording/layout edits. Existing approved scope authorizes selecting routine test boundaries without another interview; use existing meaningful checks and batch compatible fixtures. Required release gates still apply.
- Grill defaults to 1–3 consequential questions per round, normally at most two rounds. Inspect available facts yourself; continue independent authorized work. Do not reopen settled decisions unless the owner asks; already-authorized implementation needs no fresh final approval. Ask deeper only for a concrete unresolved dependency or explicit owner request.
- Handoffs reference canonical current state and evidence instead of duplicating them; coordinator maintains ACTIVE_STATE/HANDOFFS. Concise decision/evidence/tradeoff summaries take precedence over prescribed verbose templates, forced terminology or private reasoning traces. These local overrides remain separate from upstream files so updates can be inherited without maintaining forks.

## Invariants and conditional workflows

- Before assigning workers: read [coordination rules](/Users/ninja/Fun/waddle-wars/docs/ORCHESTRATION.md). One scoped assignment/result/disposition; no status ping-pong. Cross-chat messages never grant release authority.
- Runtime/UI work: use the selected checkout's `docs/design-system/README.md`. One turn-start gallery source snapshot before edits; final captures after all edits/checks. Compare full reference/current desktop/phone views. Read `tools/qa/gallery_iteration.md`; unknown dependencies remain conservative.
- Routine marketing evidence: Owner November2: routine marketing screenshots, publication proofs and small receipts are exempt from build_batch.py and QA-generation cleanup gates. Save them directly under qa_shots/marketing-pilot/evidence/YYYY-MM-DD/. Preserve existing files. Never block otherwise authorized marketing on unrelated QA folder retention. This exception does not waive build/export/signing, large gameplay capture/render, deletion, release or publication-verification requirements.
- Build/import/export/sign/verification or other persistent captures: use `tools/storage/build_batch.py run --plan <sealed-plan> -- <command>` and read `tools/storage/README.md`. Automatic bounded cleanup must complete; failed/pending cleanup blocks another batch. Preserve current/warm cache/shared restore and unpreserved evidence. Use `fallback: []` by default. Retire local iOS/Android build folders after verified public release, including signed packages and build caches, using `build_batch.py retire-native`. A duplicate or archived copy of the build is unnecessary. Keep signing credentials, source and independent release/QA evidence outside the retired folder. An owner-named superseded native build can use the same cleanup. Other outputs retain their normal preservation rules. 15GB triggers broad cleanup, not batch cleanup.
- Before deleting visual evidence or retiring worktrees: read `tools/qa/visual_archive.md`; verified Drive preservation and CURRENT are required. Never delete unique unpreserved evidence or active device data.
- Local iOS simulator QA uses only installed, available iOS 27.x devices. Use `tools/dev/ios_simulator.py` with the task's explicit UUID before simulator operations, including external test drivers. If missing, stop; do not download runtimes, create devices, or fall back. This does not change customer iOS support.
- Release: browser/Godot first, representative screen sizes, 5–10 minute frozen-candidate validation budget. Required unverified gaps block release. Build/upload time is separate. Native checks only changed native boundaries; Android emulator sufficient, no routine personal iPhone replay.
- Before push/PR/remote CI: enumerate actual workflow gates and finish applicable local equivalents. No speculative paid-CI debugging, bypass flags or treating skipped checks as passed.
- Use CLI/API/Fastlane for store operations; browser only when needed. Keep explicit release, billing, privacy and financial boundaries. Next native version1.2.0, build greater than51; iOS release option AFTER_APPROVAL. Do not alter the Apple monitor or global permissions/models/schedules.

## Full preserved policy

The linked policy is binding reference, not retired guidance. Read relevant sections before the operation when the summary above is insufficient. New owner instructions take precedence. Historical cleanup text must be interpreted with the later owner updates preserved there.

[Full project policy](/Users/ninja/Fun/waddle-wars/docs/coordination-history/primary-agent-policy-20261026.md)

## Checkout lifecycle — owner approved October30

Use main as the authoritative checkout. Chats are roles, not permanent worktrees. Coordinator owns integration and serialized build/archive operations; one writer per file. Use temporary worktrees only for overlapping edits, naming owner, files and integration target. Integrate, validate, preserve required evidence, then remove the worktree. Never build from parked analytics by default. Retain original source preservation refs; no duplicate state ledger.
