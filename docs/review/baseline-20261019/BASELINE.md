# Reconciled implementation baseline — October 19, 2026

**Complete: 100%.** Use `/Users/ninja/.codex/worktrees/shop-local-purchases/waddle-wars` for the next iteration. Primary folder retains canonical orchestration documents and historical evidence. Both dirty checkouts remain intact. No next-iteration game runtime edits have started.

## Decision and preserved work

All **550** original cross-checkout differences have [recorded dispositions](source-dispositions.json). Selected source includes the released game, newer reviewed character assets, tooling, and tests. Seven accepted primary Infra files were carried forward, restoring the October 15 monitoring fix. Two missing preservation receipts were copied exactly. Two historical animation-reference recipes now have exact source-only copies under `art_src/reviewed_penguin_reference/`; ignored originals remain intact.

The [15-path integration delta](integration-delta.json) contains hosting source/tests/docs, coordination pointers, preservation receipts, and recipe copies. Game runtime stayed byte-identical. No source files were deleted.

## Distinct source identities

| Scope | Files | SHA-256 fingerprint |
| --- | ---: | --- |
| Broader reconciled source | 5,090 | `6e2fc5067803229329c48ba12fc39ad5574e5ea3d51c7fe235c4b98f9fc8b132` |
| Accepted game/gallery scope | 1,282 | `ef62fcb531cbc501436bc5b14cedad8ad5ec7924e72f069d4e5979aa046324bc` |
| Native build 46 release inputs | 1,968 | `51135583830cb6065bb74ccf583a75aa3f468c6281b54383fc5a1285954a185e` |

[Exact pin and evidence hashes](reconciled-baseline.json). [Broader source inventory](reconciled-source.json). The pin has a byte-identical copy in the selected checkout. Scope exclusions are explicit; HEAD `dcb6fb79a39726d3f73eac5e20d9114ab1124cfe` alone cannot recover this dirty baseline. Inventories identify content; they are not source backups.

## Verification

- Hosting suite: **29 passed, zero failed/skipped/cancelled**. [Execution log](hosting-tests.log).
- All 1,282 game files match accepted October 17 source; all 1,968 native release inputs match the frozen build 46 receipt.
- Recipe copies match original bytes and pinned extractor hashes; syntax and referenced model hash verified. No Blender regeneration performed.
- [Independent review](independent-review.md): no blocking defects. [Runtime audit](runtime-audit.md); [asset/tool audit](assets-audit.md).
- [Final pin review](final-pin-review.md): all 5,090 source entries, 15 integration paths, 17 evidence hashes, and mirrored receipt independently rechecked; zero drift.
- Latest accepted gallery base: selected checkout's `qa_shots/android-web-hotfix-parity-20261017/gallery/manifest.json`, 67 pages / 134 accepted / zero pending / zero fresh. All 536 local image dependencies present. It reuses dated accepted captures; no new gallery was generated.

This acceptance covers source reconciliation and the hosting integration. No new full game build/test pass, device performance study, live-store check, billing verification, Drive readback, push, or deployment is claimed.

## Delegation and cleanup

Existing **Wadde Wars Work**, **Waddle Wars Cleanup**, and **Infra** returned bounded handoffs. Three sub-agents audited runtime, assets/tooling, and the integration independently. Assignments complete; no runtime writer remains assigned. Existing Apple monitor and public build 44 review queue preserved.

[Cleanup preflight](cleanup-preflight.txt): **60.63 GiB free**, platform reserves satisfied, no scoped build/export process or listener at observation. Shared full QA restore has **19,609 incoming links** and remains in place. Current evidence and warm caches retained. **No deletion performed**; later retirement still requires fresh archive/readback, CURRENT, and dependency checks.

## Resume from here

Read [current checkpoint](../../ACTIVE_STATE.md), recheck actual source against the pin, assign files, then take the required turn-start gallery snapshot before visible edits. Next bounded package is runner controls/help and optional first-run guidance within [First ten minutes + Founder Pack](../../NEXT_ITERATION.md). Human playtests and actual platform billing remain open validation needs.
