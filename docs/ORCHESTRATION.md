# Authoritative checkout — owner update October30

All current work uses `/Users/ninja/Fun/waddle-wars` on `main`. This supersedes historical analytics-funnel source selection below. Chats are roles; one writer per file. Temporary worktrees require a concrete overlap, named owner and integration target; integrate → validate → preserve evidence → remove. Coordinator owns integration/build/archive operations. Parked analytics lives on `codex/parked-analytics-20261030`, not a permanent checkout. Read ACTIVE_STATE for current release and relocation map.

# Current-state reading — owner update October26

Read ACTIVE_STATE.md and current HANDOFFS.json first. Completed history lives in docs/coordination-history and is loaded only for a named dependency. Update current state in place instead of prepending completed turn narratives. Four repo-local skills supply bounded diagnosis, risk-based TDD, handoff and grill workflows. The owner requested clear concise prose with decisions/evidence/tradeoffs; no forced compressed fragments. This is a packaging/communication simplification, not a waiver of any validation, preservation or authorization gate.

# Release validation budget — owner update October 24

Browser-first validation, maximum 5–10 minutes per frozen candidate. This owner instruction supersedes broader release-only manual/gallery/device repetition below.

- Main regression path: existing automated Godot fixtures and browser harness. Budget up to five minutes; select checks by changed behavior and reuse exact unchanged component/source-bound passing receipts.
- Native smoke: up to five additional minutes, only changed native boundaries (boot/package identity, platform SDK/auth, consent/network delivery, billing when changed). Android emulator sufficient. Personal iPhone checks only for a changed iOS-specific risk that browser/simulator evidence cannot cover; no routine full gameplay replay.
- Do not refresh the full gallery for a platform/config-only release without a demonstrated visual dependency. Actual UI changes retain focused desktop/phone reference comparisons. Shared unknown visual dependencies must be resolved during development, not expanded into a release-day catalogue campaign.
- At ten minutes stop validation and report pass or the exact failure/gap. Never label timed-out/skipped checks passed. Fix a reproducible failure separately; run only affected checks on its next candidate. No repeated identical installation attempts, environment repair loops, or new framework adoption inside the release gate.
- Keep build/sign/upload/store-processing time separately visible; do not disguise it as validation or promise a total release duration from the validation budget. Check emulator/storage/signing readiness before a release; reuse stable prepared environments.
- Required local checks remain applicable; move deterministic regression work into development automation and reuse valid evidence. A required unverified gap blocks release and is named, rather than silently waived to meet the clock.
- Record candidate identity, elapsed validation time, actual check results, reused evidence, native rationale and blockers in one compact receipt. Delegate bounded independent analysis/checks with exclusive ownership and one completion handoff; no status ping-pong.

Detox documentation targets React Native; this Godot game keeps its existing browser/Godot automation. Evaluate a native adapter only as separately scoped work supported by a real unmet native need.

## App Store release option — owner update October 25

For the next iOS App Store version, select `releaseType: AFTER_APPROVAL`
("Automatically release this version") when creating or preparing the version.
Before submission, read back the exact version/build and confirm `AFTER_APPROVAL`;
do not carry forward the old `MANUAL` setting. Override only if the owner
explicitly requests manual or scheduled release for that version. Automatic
release follows Apple approval; it does not authorize submitting an unapproved
candidate, changing store disclosures, or activating paid purchases.

## Next version — owner update October 26

Loading-reliability and coverage work targets **1.2.0**. The analytics-funnel
implementation project's `config/version` is now 1.2.0. Prepare subsequent
Android/iOS candidates with explicit `--version 1.2.0` and a fresh store build
number greater than 51; do not reuse released 1.1.0 packages or alter their
receipts. Verify package and store metadata agree before upload. Future iOS
submission still uses `AFTER_APPROVAL`. Local source versioning does not mean
a 1.2.0 binary has been built, uploaded, submitted, or released.

# Waddle Wars coordination

Established October 19, 2026, America/New_York.

## Owner and scope

- Coordinating chat: **Waddle Wars Orchestrator**, `01a15589-e26c-72e3-b957-36a1a08d3772`, in the Waddle Wars project.
- Owner request: set up this chat to orchestrate the project and plan the next iteration. Owner wants progress on gameplay, graphics, and monetization together.
- Owner approved hybrid delegation, cleanup/checkpoint upkeep, and source reconciliation on October 19. Current deliverable is a verified implementation baseline before the [next iteration](NEXT_ITERATION.md). Release actions remain separate.
- Coordinator owns prioritization, bounded work assignments, integration, verification, and concise milestone reporting. Specialists may inspect in parallel; editing assignments must name their checkout, files, dependencies, and acceptance evidence.
- Before changing shared files, assign one writer. Coordinator owns shared configuration/catalog integration, the browser/export/review session, and archive/CURRENT mutations. Only one package import/export runs at a time.
- Preserve user changes. Do not reset, stash, clean, copy entire checkouts, or assume an ordinary clean worktree created from HEAD includes the current game.

## Existing chats and bounded sub-agents

Use a hybrid model. Preserve established chats for durable domain context; use sub-agents for specific implementation, investigation, and independent review tasks. Do not create duplicate domain chats merely to parallelize a sprint.

Inspected October 19; current dispatches are tracked in ACTIVE_STATE.md:
- **Wadde Wars Work** (`01a135c6-bb55-70c2-b6eb-68b19bab6966`): existing launch-review monitor and release history.
- **Waddle Wars Cleanup** (`01a14b9c-0389-7471-88ab-66406715dd6b`): storage/preservation work; latest work also covered explicitly requested cleanup outside this repository. Future Waddle assignments must specify their bounds.
- **Infra** (`01a14111-b362-7991-abf6-d17a34551855`): Cloudflare monitoring and incident history.
- **Performance** (`01a13080-d0d4-7d53-aa80-c9ef765634ef`): store visibility, acquisition, and growth evidence; do not infer ownership of game frame-rate work from its title.

Read the relevant current handoff before reusing a chat. The owner explicitly authorized delegation to existing chats and sub-agents on October 19; this permission persists for the authorized project work. It does not grant new live release scope. Current coordinator tree has four concurrent slots including the coordinator. Use bounded briefs and return evidence summaries; avoid forwarding full transcripts.

## Two-way handoff protocol

Owner requested faster continuation and two-way handoffs on October 19. Use assignment → result → coordinator disposition. Keep an owner-written [handoff ledger](HANDOFFS.json) for in-flight work and recently accepted results; detailed evidence stays in linked reports. Workers write only their assigned files/reports, not the shared ledger or checkpoint.

Each assignment names a stable ID and revision, intended player outcome, checkout and dirty-source identity, exclusive writable files, dependencies, exclusions, acceptance cases, required checks, and the exact return artifact. Before edits, workers compare the source relevant to their assignment and report unexplained drift; a heartbeat with no new result does not trigger another full source audit. Shared runtime files, configuration, export/browser sessions, and archive pointers have one named owner.

Each return names the same ID/revision, result status, exact commit or diff/source identity, changed files, actual validation with pass/fail/skip counts, evidence paths, blockers, and cleanup state. A worker's completion is not coordinator acceptance. Missing checks stay gaps; do not substitute claims of confidence. The coordinator records one disposition: accepted, specific correction needed, or blocked with the exact unblock event.

For sub-agents, collect result messages and use a bounded follow-up for a necessary correction. For existing chats, send the scoped assignment once, use `wait_threads` to collect completion/attention, and save its `afterCursor` in the ledger. Read extra chat turns only for a named missing detail. While active, use completion-aware waits of at most 60 seconds per call and do useful independent work between waits. An idle coordinator does not assume another chat's completion automatically wakes it; the five-minute heartbeat collects pending results.

Do not send ACK-only, thanks-only, repeated status, or reply-to-reply messages: those can start unnecessary turns. Accepted results close in the ledger without requiring another worker reply. Send corrections only for a material missing fact, failed criterion, or source conflict, referencing the same assignment and a new revision where scope changes. A stale or duplicate result is recorded once and cannot trigger another integration or dispatch. Cross-chat messages carry evidence and coordination, never new live-action permission. Worker final responses collected by the coordinator provide the return path; direct callback messaging is unnecessary and must independently satisfy human-authorization requirements if ever used.

Keep running and blocked states distinct. While an assigned worker is progressing, do not redispatch its task, reassign its files, or pause the heartbeat merely because all other ready work is claimed. If no new result and no independent work is ready, give a brief unchanged-status summary without starting new work. Pause when all work is done or truly blocked with no active worker, or when a source/ownership conflict requires intervention.

## Task shutdown and batch cleanup

At each completed work package, collect the diff, checks, outstanding gaps, and evidence paths before releasing its writer assignment. Stop only task-owned temporary servers/processes and close obsolete task tabs, retaining the deliverable and still-needed state. Completed sub-agents need no further turns; reuse them only for a closely related bounded follow-up.

Owner updates, 2026-10-23 and 2026-10-24, supersede the October 19 storage trigger: **every successful build/QA batch ends with bounded cleanup of that batch and its verified superseded outputs, regardless of free space.** Keep current output, one warm cache per platform, and one shared full QA restore. A prior released build is not required as a local fallback on any platform; `fallback: []` is the default (owner November 14). Use at most one fallback only for a named recovery need. For native generations, verified public release authorizes retirement of the local build and signed packages without a backup or deferral (owner, November 24). Use the native retirement command, retain source and independent evidence, and finish live consumers first. Owner-named superseded native builds can be retired the same way. Other old registered outputs require verified preservation or a batch-scoped retention deferral. Retire whole obsolete batch folders after checking dependencies; a cache-only pass is partial work. Reuse sealed retirement receipts for unchanged archived batches instead of repeating full hashes/downloads/restores. Keep useful small logs, receipts and recipes outside retired folders; name exact blockers for pending batches. Follow [build/QA retention](../tools/qa/visual_archive.md#local-retention-cleanup-after-completed-batches).

The **15 GB free (15,000,000,000 bytes)** threshold governs unsolicited broad cleanup inventories/recovery and device retirement. At or above it, skip those broad scans; below it, reclaim a bounded set of proven regenerable caches first and stop broad recovery once restored unless the owner explicitly requested more. Cheap free-space checks around builds remain; no separate cleanup monitor. Preserve signed artifacts, current saves, required logs, source recipes and unproven caches. Existing 10 GiB Android / 6 GiB Web build reserves remain. Batch success does not authorize release-archive removal or device retirement. Report actual available-space changes in GB/MB, separately from logical folder sizes.

Worktree or visual-cache retirement requires the repository preservation gate first: frozen inventory, verified Drive byte readback, verified CURRENT, live-dependency checks, then dry-run/review/apply through the retention tool. Keep one shared usable full QA restore plus current evidence. Preserve pending/unknown uploads and unique originals. Replaced test devices retain recreation recipes; current active-device data stays intact. Record paths, bytes, receipts, and measured free space.

Build/QA commands must use the [executable batch retention gate](../tools/storage/README.md); compiler success alone is not batch completion. Pending cleanup must be reconciled before another batch. Producers own exact output plans and preservation proof, never the owner.

The coordinator serializes cleanup with builds, captures, and archive publication. A specialist cleanup chat can own a bounded cleanup pass when authorized; it must not race another writer. Chat archival and worktree removal are separate actions, and chat archival does not preserve ignored QA media.

## Owner-visible progress

Owner requested on October 19: every coordinator turn ends with a concise summary so progress is visible. This replaces the earlier empty/quiet response convention, including heartbeat turns. State completed work, verified package progress, current work or blocker, and next concrete step. Keep percentages tied to verified milestones; distinguish local implementation from human/device/billing approval. If nothing material changed, one brief status line is enough.

For visible game changes, embed one or two relevant existing verified screenshots using absolute paths; link original motion evidence when helpful. Label QA-only Founder previews, prior evidence and browser simulations honestly. Prefer the latest relevant accepted evidence. Do not repeat unchanged screenshots each heartbeat or trigger new captures solely for reporting. Source ownership, visual freeze/capture, archive, release and churn gates remain intact.

Owner review visibility update, October 19: surface each newly review-ready feature or meaningful decision promptly in this chat once its evidence is accepted. Do not bury available work in percentages, checkpoint files or archive reports, and do not wait for the owner to ask what exists. Use **Ready to review** or **Needs your decision**, describe the player-facing change, embed the relevant existing screenshots or original motion preview, and state the exact decision or next step plus remaining work. Record surfaced evidence and outstanding owner decisions in ACTIVE_STATE.md/HANDOFFS.json. Keep QA-only previews, browser simulations and actual device/billing evidence distinct. This is a reporting preference, not permission to release or activate purchases. Do not resend unchanged media or create a new notification monitor.

## Context and restart discipline

Keep [ACTIVE_STATE.md](ACTIVE_STATE.md) compact and current at meaningful milestones. It contains objective, authorized versus proposed scope, decisions, selected source identity, task owners, verification state, blockers, and next action. Detailed plans, logs, images, and receipts stay in linked files. Update the current checkpoint instead of appending an ever-growing history.

Delegate deep investigations and request short findings with exact evidence paths. Read narrow tool outputs and relevant thread turns; do not import entire histories when a scoped handoff suffices. Fresh independent reviews should receive the candidate and acceptance criteria, with only necessary decision context.

After automatic compaction or a handoff, reread AGENTS.md, this checkpoint, and relevant receipts; verify the actual checkout before editing. Compaction is not evidence preservation and cannot guarantee decision quality. Repeatedly reopening settled decisions, citing superseded receipts, or missing explicit constraints triggers a pause to re-anchor in saved state and verify with an independent review.

At a clean milestone, if accumulated context is obstructing work, prepare a concise successor brief and recommend a fresh coordinator chat. Create it only when the user requests it. Start from the current checkpoint and necessary sources; a full-history fork is not the context-reset method. Preserve old chat/evidence until the successor has the required state and any archival gate is satisfied.

## Bounded continuation without a Goal

On October 19 the owner asked the coordinator to keep working without further prompts and without creating a Goal, specifically to avoid wasted churn. Continue local implementation of the finite current iteration, using the queue in NEXT_ITERATION.md. Release, paid activation, privacy changes, review-queue changes, and additional external messages retain their existing authorization boundaries.

Use one heartbeat attached to this coordinator chat as a continuation backstop. Owner rejected daily continuation because workers normally finish in 5–30 minutes; the selected cadence is now **every five minutes**. Completion-aware handoffs during an active turn handle work sooner. Do not duplicate or modify the existing Apple launch monitor. The heartbeat uses the same checkpoint and selected dirty checkout; it does not create another project checkout or domain chat.

At each activation, read ACTIVE_STATE.md and the finite queue, then select one ready outcome with a concrete artifact and acceptance criteria. Continue its implementation, necessary review, local checks, required visual work, conditional storage cleanup, and checkpoint update. Related independent work can be delegated under existing permission. A completed package is not a reason to wait for another user prompt during an active implementation turn; continue ready authorized work when practical. A schedule is a recovery mechanism after a turn ends, not a reason to defer ready work during it.

Churn controls:
- Do not add backlog items, broaden scope, reopen accepted decisions, generate more art variants, or repeat audits merely to remain busy. New ideas go in a short deferred list for the owner.
- Reuse passing evidence for unchanged relevant source and environment. Rerun affected checks after changes, real failures, stale evidence, or a named unresolved concern. Review each candidate once; corrections receive focused re-review.
- Stop dependent work when a blocker is established. A second attempt requires a materially different approach supported by new evidence. Record attempts and the exact unblock event in the checkpoint; no repeated blind retries across scheduled runs.
- Human first-session studies, owner Founder motion approval, physical-device results, and actual Apple/Google billing remain external gates. Simulated/local tests cannot satisfy them. Continue other independent ready work, then pause when none remains.
- On completion, no ready authorized work and no active assigned worker, unexplained source drift, or conflicting ownership, pause only this continuation heartbeat using its automation ID. Notify once with the outcome or precise unblock request. The owner authorizes these automatic pauses; resume requires new owner direction or an explicitly authorized unblock trigger.
- After every turn, including scheduled continuation turns, give the owner a short summary. For unchanged state, use one brief status line; do not create new work, repeat audits or recapture screens to fill the summary. Never spin, repeatedly poll, or create a Goal to continue.

Each handoff records package ID, owner, source/diff identity, meaningful progress, actual validation, known gaps, and next action. Recheck the selected source against its latest recorded candidate identity before edits; after authorized changes, record the successor identity rather than mistaking expected drift from the original baseline for an error. All existing visual, storage, archive, and pre-push gates still apply.

## Process improvement

Process learning follows [bounded process improvement](PROCESS_IMPROVEMENT.md), loaded only for a triggered review or relevant capability check. Record small handoff observations; do not recursively launch meta-work. Keep at most one reversible experiment, use fixed before/after cases, and respect the shared fifteen-minute weekly automatic-maintenance budget. This policy cannot change permissions, model defaults, acceptance, or release gates. [Process state](PROCESS_STATE.json) records triggers, evidence, and trial status.

## Reconciled source baseline

The primary project folder is `/Users/ninja/Fun/waddle-wars`. It is substantially dirty and contains newer copied release receipts alongside older runtime files.

The selected implementation baseline, reconciled and independently reviewed October 19, resides in the existing worktree:

`/Users/ninja/.codex/worktrees/shop-local-purchases/waddle-wars`

Its branch is `codex/shop-local-purchases`; observed HEAD is `dcb6fb79a39726d3f73eac5e20d9114ab1124cfe`. Primary checkout HEAD is `737a1c81b45308cd2a57e8063a059bb56ad36f31`. **Neither HEAD alone identifies the dirty runtime.**

Full inventories classified all 550 cross-checkout differences. The selected 1,282-file game scope matches accepted October 17 source; all 1,968 native build 46 inputs also match. Seven accepted primary Infra files were carried forward and passed all 29 hosting tests. Two preservation receipts and exact historical animation recipes were preserved. Broader final source inventory contains 5,090 files. See [baseline decision](review/baseline-20261019/BASELINE.md) and [exact pin](review/baseline-20261019/reconciled-baseline.json) for distinct scopes, hashes, integration delta, and review evidence.

Existing Work chat confirmed no conflicting runtime writer during reconciliation. Before new edits, inspect current ownership and recheck pinned content; establish one writer per file group. Preserve both checkouts and pending evidence until preservation/retirement requirements are met. Inventories identify dirty source; they are not backups. Primary coordination documents remain authoritative and are linked from the selected checkout's AGENTS.md.

## Dated release facts

- October 17: Android 1.1.0 (46) recorded live at 100% rollout. [Receipt](review/visual-archive/2026-10-17-android46-production-publication.json).
- October 17: latest inspected web hotfix is `web-20261017-30e5770f23ec`, source fingerprint `ef62fcb531cbc501436bc5b14cedad8ad5ec7924e72f069d4e5979aa046324bc`. [Receipt](review/visual-archive/2026-10-17-web-keyboard-avalanche-leaderboard-hotfix.json).
- October 19: public iOS 1.0 (44) still `WAITING_FOR_REVIEW`; iOS 1.1.0 (46) internal TestFlight is separate. Existing review queue preserved. [Review check](review/visual-archive/2026-10-19-launch-review-check.json).
- October 19: Apple support escalation case `103001910214` recorded. [Receipt](review/visual-archive/2026-10-19-apple-review-escalation.json).
- Existing launch monitor remains attached to **Wadde Wars Work**, `01a135c6-bb55-70c2-b6eb-68b19bab6966`. Do not duplicate, retarget, or change it merely because this coordinating chat exists. Cross-chat messages and new live changes need appropriate user authorization.

These are dated source receipts inspected during planning, not fresh store or production checks performed by this chat.

## Delivery contract

1. Work brief: intended player outcome, source baseline, file owner, scope limits, required checks, and dependencies.
2. Return one cohesive handoff: exact diff/commit plus dirty-source identity, changed files, actual local results, visual evidence, known gaps. Progress percentages describe verified milestones of the named task, not an invented whole-game completion score.
3. Inspect actual workflows/path filters before any push/PR/remote run. Complete applicable local checks with equivalent settings; missing services, skips, or ongoing runs are gaps. Follow the owner's mandatory pre-push gate.
4. For visible runtime changes, use one turn-start gallery snapshot. Freeze all sources after edits/checks, then perform the final capture matrix once. Unknown dependencies require full refresh. See [incremental gallery guide](../tools/qa/gallery_iteration.md).
5. Latest accepted local gallery base: `/Users/ninja/.codex/worktrees/shop-local-purchases/waddle-wars/qa_shots/repeat-play-20261020/gallery/manifest.json`. 67 pages /134 accepted views /zero pending, plus12 supplemental states;4,008 relevant assertions passed. Owner accepted the shown correction on October20. Latest receipt: `docs/review/iteration-20261020/repeat-play-local-acceptance.json`. The [new backlog](BACKLOG.md) is proposed, not an implementation queue. Founder animated art/store integration remains incomplete and deferred. New media Drive upload pending; canonical CURRENT unchanged.
6. Keep archived and live evidence separate. Google Drive remains canonical; local accepted captures may be newer than archived CURRENT. Follow [preservation and retention rules](../tools/qa/visual_archive.md) before deleting or archiving evidence/worktrees.
7. Builds require storage reserves and serialized import/export. Each successful build/QA batch needs a bounded cleanup receipt naming current/fallback outputs, retired whole folders or exact pending preservation blockers, and measured free space. Broad cleanup still follows the separate threshold or an explicit owner request. Production publication, paid-offer activation, review changes, and user communications are distinct actions; this plan does not authorize them.

## Baseline verification boundary (historical)

Planning audits covered gameplay, graphics, and monetization. Reconciliation then used three existing-chat handoffs plus runtime, asset/tool, and independent-review sub-agents. Source parity, exact preservation copies, and the 29-test hosting suite passed. No game runtime changed; no new game build, fresh gallery, live purchase, deployment, or archive mutation was performed. Historical README, BUILD_STATUS.md, and October 7 handoff remain intact and must not override newer scoped evidence.
