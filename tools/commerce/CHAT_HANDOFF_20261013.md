# Chat cleanup and local shop continuation — 2026-10-13

The owner requested archiving the penguin, main, and release chats after preserving their work, then continuing shop work so purchases can be tested locally. The intended cleanup was organizational. **Codex unexpectedly removed the managed penguin worktree during chat archival, including its ignored QA evidence. Source work is preserved, but recovery of the ignored evidence is incomplete.** See the recovery section below. Local purchase testing does not establish real App Store or Google Play purchase readiness.

## Chats and source of truth

| Chat | ID | Role |
| --- | --- | --- |
| Wadde Wars Penguin | `01a12d09-d5ea-7952-8a60-3670fc421c94` | Prior penguin and integrated gameplay work; archived October 13 |
| Waddle Wars Main | `01a114ca-398e-71d3-abf4-04f82bde0f5b` | Prior game, shop, and custom product page work; archived October 13 |
| Waddle Wars Release | `01a10e8d-4326-7813-a0f4-67cc5f75cc79` | Prior store and rating follow-up; archived October 13 |
| Set up local purchase testing | `01a135c6-bb55-70c2-b6eb-68b19bab6966` | Continuing chat; owns shop work and cleanup |

The continuing chat coordinator confirmed successful archival responses for all three chats on October 13. The preservation receipt does not itself change chat state. These titles were read from Codex on October 13; “Wadde” is the existing penguin chat title.

- Continue in `/Users/ninja/.codex/worktrees/shop-local-purchases/waddle-wars`.
- Starting commit: `dcb6fb79a39726d3f73eac5e20d9114ab1124cfe`; tree `00ed9e0feaae93eb4cd192a2a387ae27a048a9d5`.
- Existing integration: [PR #1](https://github.com/mikedoubintchik/waddle-wars/pull/1), branch `codex/main-penguin-integration`. Preserve this integration; cleanup does not request merging or updating its PR.
- Preserve original dirty main checkout: `/Users/ninja/Fun/waddle-wars`, HEAD `737a1c81b45308cd2a57e8063a059bb56ad36f31`.
- Former integrated penguin checkout: `/Users/ninja/.codex/worktrees/penguin-visual-strategy/waddle-wars`, HEAD `dcb6fb79a39726d3f73eac5e20d9114ab1124cfe`. Codex removed this checkout after archival. Its source remains in Git and the new shop checkout; its ignored evidence is not fully preserved.

## Preservation evidence

October 13 audit compared every main tracked/nonignored path with the integrated checkout. At that audit, all **4,626 paths existed** in integration: **4,571 byte-identical**, **55 different**, **zero missing**. The dirty subset contains **3,982 files**: **3,928 byte-identical**, **54 different**, totaling **2,246,916,822 bytes**. Dirty tracked files account for 21,217,410 bytes; nonignored untracked files account for 2,225,699,412 bytes.

The 55 differences comprise 50 source/text files and five generated Python caches. Of the 50 source/text paths, 49 are dirty in main; `.gitattributes` is unchanged in main but differs in integration. At the pre-archive audit, hashes of all 49 divergences recorded by the prior integration inclusion audit matched both workspaces. The additional source difference is `tests/dusk_warmup_raster_test.gd`, already present in the committed integration.

The pre-archive audit confirmed release/shop directories were byte-identical: `tools/release` (284 paths), `tools/commerce` (12), `scripts/commerce` (12), `native` (9), `apple-verifier` (12), and `ios/plugins/WaddleStoreKit` (4). These are path counts, not test counts. Thirty-three main files were present in integration but deliberately untracked there: generated Swift intermediates, Python caches, duplicate Drive ZIPs, and generated Worker bundles.

Local recovery evidence lives in:

`/Users/ninja/.codex/worktrees/shop-local-purchases/waddle-wars/qa_shots/shop-local-20261013/preservation/`

- `receipt.json`: counts, identities, preservation scope, before/after verification.
- `main-integration-sha256.jsonl`: all 4,626 paths, main/integration SHA-256 hashes, main status, byte size, and integration tracking status.
- `main-exact-versions/`: all 50 differing main source/text versions, **995,432 bytes**, cloned and individually hash-verified.
- `main-working-tree.patch`, `main-index.patch`, `integration-working-tree.patch`, `integration-index.patch`: binary-capable diffs without staging or resetting anything.
- `*-refs.txt`, `*-status.txt`, `*-head.txt`: original Git identity and workspace state.
- Copies of the previous `final-inclusion-audit.json`, `prepush-receipt.json`, and gallery `build-receipt.json`.

Original main and integration HEAD, index, refs, and status hashes matched before and after the initial preservation copy. This is a compact recovery package, not a standalone copy of all files or Git LFS objects. Large duplicate bundles and ignored evidence were deliberately left in their original workspaces. At that audit, main `qa_shots` held approximately **16.07 GB**, and integrated `qa_shots` held **33,040,357,482 bytes (~33.04 GB)**. The later automatic worktree removal invalidated the assumption that both directories would remain available.

## Automatic archive removal and partial evidence recovery

Codex desktop logs record `archive-cleanup` for worktree `325955a74dc61d7d09de58104cc6c995110e0148` starting October 13 at **15:08:46 UTC**, followed by successful forced Git worktree removal at **15:09:16 UTC**. Its snapshot ref, `refs/codex/snapshots/325955a74dc61d7d09de58104cc6c995110e0148`, resolves to the existing integration commit. That snapshot includes only `qa_shots/.gdignore` under `qa_shots`; restoring it cannot recover the ignored files. Trash was empty and the APFS user-data volume had no local snapshots. No duplicate latest full gallery was found in the searched local locations.

Durable partial recovery is now outside managed worktrees:

`/Users/ninja/Fun/waddle-wars/qa_shots/penguin-archive-recovery-20261013/`

- The complete archived penguin rollout was APFS-cloned and SHA-256 verified: **244,238,823 bytes**.
- All **424 image data URL references** in that rollout were accounted for. **253 complete image occurrences** yielded **213 unique complete images**, **86,194,991 bytes**, decoded without modification. **171 truncated summary references** yielded **169 unique text fragments**, **5,091,048 bytes**, retained as text rather than presented as complete images.
- Nine directly related Penguin child-agent rollouts were additionally APFS-cloned and SHA-256 verified: **495,833,759 bytes**. Their **557 complete image occurrences** contain **411 unique images**, of which **301 images / 190,993,269 bytes** are additional to the primary rollout after deduplication.
- Combined recovery contains **514 unique complete images / 277,188,260 bytes**, plus the primary rollout’s **169 text fragments**. All **514 images passed format validation and SHA-256 verification**; **981 total references** are accounted for across the ten preserved rollouts. No original image bytes were altered.
- `image-provenance.jsonl` and `child-image-provenance.jsonl` map each occurrence to its rollout line, event timestamp/type, JSON location, available tool-call identity, content hash, and recovered file. `recovery-receipt.json` distinguishes primary, child, and combined totals and records limitations.
- Final read-only source check verified all **4,626 original main paths** still match their preservation hashes, with zero changed or missing original source paths.
- The full compact preservation package was copied into `preservation/`. Immutable shop baseline `source-start.json`, `base-source.json`, `iteration.json`, and `dependencies.json` were copied into `gallery-baseline/`.

These are historical images displayed in the conversation. They may have been resized by the original tool and are **not verified replacements for the original capture files**. No screenshots were regenerated. The complete original ignored QA directory, capture sidecars, logs, accepted-capture records, generated builds, and latest gallery assets remain incompletely recovered. Do not claim all prior evidence is preserved or silently promote the recovered images to accepted originals.

## Integrated gameplay and visual baseline

The starting integration combines main development with the reviewed rear runner penguin, waddle/jump/slide animations, and DAY water. Default Emperor rear rendering uses the new asset; other species, accessories, menus, podium/front views, and explicit front-facing catches retain established rendering. This does not certify a complete new character package.

Prior integration validation is documented in `docs/review/combined-integration-validation.md` and the preserved pre-push receipt. It reports 171 effective headless groups, 1,428 Python cases, and the specified host/native checks. Counts overlap. The DUSK diagnostic has a known incomplete coverage limit; real purchases and signed store builds were outside that validation. These are historical results, not proof that later shop changes pass.

Latest accepted full gallery before removal (path no longer exists):

`/Users/ninja/.codex/worktrees/penguin-visual-strategy/waddle-wars/qa_shots/combined-feature-20261012/gallery-iteration/gallery/manifest.json`

It contained **67 pages, 134 accepted desktop/mobile views, zero pending**, built October 12 at 20:44:29 UTC. Its manifest SHA-256 was `20f4922ebe61635c2f0d6c1e9af714fbb90c0f43bd8207fe2cb6726a075a24e7`. The build receipt survives in the recovery package; the exact manifest and full accepted originals were not recovered. This was agent visual acceptance, with Chrome phone simulation and silent/offline QA, not human art approval or physical-device purchase evidence. Older accepted 134-view gallery iteration 14 remains in main at `qa_shots/menu-reference-review-20261009-iteration14/gallery/manifest.json`; it is October 9 evidence, not the missing October 12 gallery.

A targeted read of the preserved Penguin rollout and nine directly related child rollouts found **no verified remote destination for the missing October 12 full gallery**. Latest Studio references point to `http://127.0.0.1:60253/`. The identifiable [Drive collection](https://drive.google.com/drive/folders/13rlP9cywa7sa9Iv0TXBQigCG2UP-8K3A) is explicitly **Iteration 10 / October 8, 63 pages and 126 views**; links for iterations 7–9 and reference assets are also historical. The [Waddle Wars Drive folder](https://drive.google.com/drive/folders/18lT4uEqvuSJcB34y9Lm6iTWjS_FTUgey) and [Final Imagegen Assets](https://drive.google.com/drive/folders/1ZA3qt4iYqbsKra5ysViKoqXatZR5NPVv) are possible older asset sources, not evidence that the exact latest gallery is backed up. Remote contents were not freshly inspected. See `remote-gallery-reference-audit.json` in the durable recovery package.

Use the repository's `tools/qa/gallery_iteration.md` workflow: one turn-start snapshot before runtime edits, all edits/checks before final capture, source freeze, planned affected desktop/mobile matrix, explicit review/acceptance, then build and delivery delta. Keep original evidence and dated unaffected pages. Root owns browser/export coordination; use Chrome and Dummy audio for game QA.

## Shop direction and unfinished work

Read `tools/commerce/MONETIZATION_DIRECTION.md`, `tools/commerce/PRODUCTION_READINESS.md`, and `art_src/commerce/founder_pack_asset_brief.md` before changing monetization.

- Intended lead offer: **$1.99 USD permanent Founder Penguin Pack** with a visibly distinct penguin, matching gear, and golden trail.
- Apple draft: `founder_penguin`, product record `6821740411`, non-consumable. Google Play draft: `com.blubberandbyte.waddlewars.founder_penguin`, `standard` Buy option. Store drafts are not purchase acceptance.
- Founder artwork remains concept/source material. The runtime still contains the older bundle offers; Founder has not been integrated and accepted in-game. Local simulation of existing offers must be labeled as simulation and must not be reported as Founder delivery or store readiness.
- Preserve existing player saves. Local purchase tests need isolated test data and no real charge. Store sandbox purchase/restore verification remains a separate gate.
- The continuing chat implemented the opt-in copied-project local adapter and controls. Run `python3 tools/dev/web_preview.py --local-purchases` from the shop checkout, then open `http://127.0.0.1:54620/`. Select a bundle, press Buy, then Continue to payment, and explicitly complete or cancel the test purchase in the panel. The three existing draft bundles are available; Founder remains unfinished.
- October 13 local verification: **11 Python + 16 Node + 43 Godot assertions passed**, no skips. Real Chrome verified explicit successful purchase, persistence after reload, restore, account separation, refund, mobile confirmation/cancellation, and final reset. Desktop viewport was 1470×992; mobile used 430×932 with touch emulation before startup. These are browser simulations, not physical-device/store purchase tests.
- Final dev build `1791904901197645000`, preview source fingerprint `19ecf846e503c4815dac50621d9dfa4800322a3100b26a4abc7f99634edf6dad`, PCK SHA-256 `9bc20183c1c89208b9e3c9581eacc41d8c6ad1676c3fc9983d23d282b38b4aac`. Build is silent and offline; known Dummy audio sample warnings do not establish sound validation.
- Production runtime snapshot remained byte-identical to turn start: `9b49dc48440803acb239e5de3b255bcceac1df7798897fbbe2cf33309a1ab48d`, zero changed runtime paths. The gallery `plan`, `build`, and `delivery-delta` commands are blocked by the deleted October 12 base manifest. Supplemental dev-preview screenshots were inspected separately; no replacement baseline, fresh production gallery acceptance, publication, push, or remote CI was claimed.
- Current shop source versions, binary-capable patch, hashes, build metadata, test logs, and inspected desktop/mobile screenshots are backed up outside managed worktrees at `/Users/ninja/Fun/waddle-wars/qa_shots/shop-local-20261013-delivery/`. See `receipt.json` there. Full historical QA preservation remains incomplete as described above.

## Protected release follow-up

### Gallery recovery follow-up — October 13

The owner requested recovery before further shop work, then clarified that bulk QA history is not important. Shop work is paused and its local preview server has been stopped. No additional shop code or tests were changed during recovery.

A second recovery pass identified **all 34 original October 12 contact sheets**, each matching its historical SHA-256: **67 routes × desktop/mobile = 134 views**, with no missing or duplicated route views. These preserve the complete comparison-sheet overview, not every full-resolution original. Three metadata files were also restored with original hashes; four older, explicitly unapproved body-shape PNGs and three associated metadata files were recovered from Git.

The browsable **Recovered Waddle Wars Studio** is at `http://127.0.0.1:60253/`, served from `/Users/ninja/Fun/waddle-wars/qa_shots/penguin-archive-recovery-20261013/recovered-gallery/`. It contains 514 unchanged archived images, the 34 verified latest contact sheets, Penguin/water study collections, and a byte-identical dated October 9 full-gallery fallback. Local integrity and Chrome navigation/image-loading checks passed. No screenshots were regenerated, no historical approvals were inferred, and this viewer is not a replacement accepted baseline for incremental production QA.

The exact October 12 manifest, complete acceptance records, original Studio package, and all full-resolution frames remain incompletely recovered. See durable `recovery-receipt.json` (schema 3), `second-pass-log-recovery/assessment.json`, and `browser-verification/receipt.json`. Shop remains paused pending the owner's next direction.

The following facts come from the latest main/release chat handoffs and existing release documents; they were not freshly rechecked against live stores by the preservation audit.

- Apple iOS **1.0 build 44** was **Waiting for Review** on October 12. Submission: `64649d84-8de0-468b-ac2f-e67fbef8a0b8`; app: `6818416048`. The owner explicitly chose to preserve the review queue. **Do not withdraw or resubmit version 1.0 to add marketing pages.**
- After iOS 1.0 approval, submit the prepared **Waddle Run - Avalanche Chase** and **Penguin Wardrobe - Earned Looks** custom product pages, then verify their submission state. Each has saved English (U.S.) copy and five iPhone plus five iPad screenshots; Wardrobe uses wardrobe-first order. Exact page/version IDs and receipts are in `tools/commerce/APPLE_CUSTOM_PAGES_20261011.md`.
- **Founder Penguin Pack - Future**, page `e6995148-2258-4120-9048-83b338550202`, remains hidden with no media. Keep hidden until the real in-game pack, purchase/restore behavior, and actual screenshots pass acceptance.
- ESRB/IARC decided October 12: U.S./Canada **Everyone / Mild Fantasy Violence**. Rating-check action is complete. The first public U.S. Play check still showed **Everyone 10+ / Fantasy Violence**; storefront propagation remains pending. This decision does not change Play's separate 13+ target audience or Apple's 13+ rating.
- Play screenshot order was published October 10 and verified October 11, branded menu first. No repeated screenshot checks needed. Preserve the existing Play developer address.

Existing automation **`check-waddle-wars-launch-reviews`** runs daily at **12:00 PM America/New_York**. On October 13 the coordinator updated it and verified the saved target as continuing chat `01a135c6-bb55-70c2-b6eb-68b19bab6966`. It remains **ACTIVE**, with the daily noon schedule and prompt preserved. Preserve its meaningful-change-only notification intent and follow-up scope: Apple availability, custom page submission/approval, and Play rating propagation. Do not create a duplicate automation or turn its unchanged checks into game-test reruns.


## Drive preservation completed — October 13, 2026

All 1,327 recoverable visual/archive paths preserved with exact Drive byte readback and successful offline restore. Eight new bundles and 73 reused Drive originals; no archive media added to Git. Catalogue: complete dated October 9 67-page/134-view gallery; exact October 12 34 contact sheets. Penguin references, Blender sources, embedded waddle/jump/slide clips, and stepped reference animatics preserved. Missing October12 full-resolution originals and historical gameplay review movies remain explicitly marked missing.

Drive folder: https://drive.google.com/drive/folders/1V7ycQVQfm1BnPgstLSaC7qvKf8WhLVDu
CURRENT: https://drive.google.com/file/d/15NZqD-aE3Uf1nxr6cKJl4oHjBovpK_Qg/view
Receipt: docs/review/visual-archive/2026-10-13.json
Local restored gallery: http://127.0.0.1:60253/

Shop implementation and previous 70-check receipt remain intact. After Drive preservation completed, the existing no-charge preview was restarted at http://127.0.0.1:54620/ with --local-purchases. All 13 tools/dev files still match the prior validated source hashes; the cached build reports isolated local saves, disabled real auth and remote connections, no build error, and local_purchase_testing=true. No purchase code changed during this storage task. The archive preservation gate in AGENTS.md applies before future chat/worktree cleanup.
