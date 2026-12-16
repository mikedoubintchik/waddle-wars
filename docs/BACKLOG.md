# Waddle Wars product backlog

October 20, 2026. Owner accepted the latest visible repeat-play/UI correction and requested this backlog. **Owner selected B03, B02, B04 and B07 for implementation on October20; that finite queue is now100% locally verified (6/6), with25 suites/4,565 assertions,134 accepted gallery views and24 supplemental states. All other items remain proposals.** Completed work remains closed. Founder motion approval, billing and release remain separate.

## Recommendation

Make the next iteration about **“one more run”**: understandable failures and a personal record to chase, three memorable route sequences, and a chosen earned reward. Test the current accepted build with people while preparing that bounded slice. Spend graphics work on readable action and one memorable route moment; keep paid content deferred.

These are product hypotheses from source inspection, not measured retention improvements. We have verified implementation and screenshots; we have not established whether people voluntarily return. A short playtest can change the order below.

## What already exists

- Correct phone/keyboard instructions, optional guidance, readable GO/objective, one next mission, retry and actual reward receipts: complete and locally verified.
- Three attainable cumulative starter boards: 600m/20fish/5jumps; 1200m/40fish/6slides; 1800m/60fish/18lane changes, with proven-channel fallbacks. Do not rebuild these.
- Four runner biomes, ten obstacle patterns, power-ups, near misses, increasing difficulty and seeded track generation. Biome appearances change; obstacle rules largely repeat.
- The first four 36m chunks are open; the next eight use a safer introductory pattern pool. Preserve this existing warm-up. Later cave/night weighting already varies the mix.
- Existing destination discovery, personal records, eight achievement families with four tiers each, XP and fish-earnable equipment. New work should make these useful rather than add parallel currencies or another achievement system.
- A deterministic 360m DAY showcase exists for internal QA, not ordinary player progression. It is not a ready-to-ship beginner route.
- Existing daily-challenge code targets legacy racing courses. Bringing a daily to Waddle Run requires runner integration and distinct records.
- Current telemetry sends anonymous web aggregate counters without player IDs. It cannot establish distinct-player retention or native retention.

## Recommended next iteration: “One more run”

**Authorized product scope:** B03 + B02 + B04 + B07, in owner-selected order. **External evidence:** B01 + B05 remain participant/device needs. B06 and B08–B10 stay outside this queue.

1. Observe the accepted build with new players when participants are available. Preserve that build as the comparison baseline.
2. Add honest failure context and a readable personal-distance target. Give players one specific thing to try on the next attempt, respecting actual touch or rebound keyboard inputs.
3. Prototype three short risk/reward sequences after the existing warm-up, plus a chosen earned-item target. Reuse current mechanics, progress and rewards; add no permanent in-run panel. Keep route changes isolated until observations support adoption.
4. Finish local checks, phone/desktop reference comparison and relevant device evidence. Review one cohesive candidate.
5. Compare actual player behavior and reported stop reasons. Keep, revise or reject the prototype; do not automatically expand into new biomes or a paid pack. B07 is now an explicitly selected runner daily, with separate records and no streak penalties or bonus currency.

Selected local work is complete; [final acceptance](review/iteration-20261020/one-more-run-local-acceptance.json) and [24 reference comparisons](../qa_shots/owner-review-one-more-run-20261020/index.html) are saved. Human repeat-play and physical-device evidence remain pending. Continuation pauses; no unrelated feature automatically starts.

Sizing below is relative implementation complexity, including relevant checks and visual review: **S** = focused change; **M** = several connected systems/screens; **L** = new mode or substantial integration. These are not elapsed-time estimates. Human/device availability is separate.

## Ranked backlog

### B01 — Watch the first session and the voluntary return

**Priority:** next iteration, evidence lane. **Size:** S preparation + human sessions. **Suggested owner:** coordinator / gameplay reviewer.

Find out where people stop and whether they want another run. Reuse the prepared 6–8 new-player study, updated to the October 20 accepted build. Observe first failure, comprehension of the next goal, voluntary retries and stop reasons. A later optional follow-up can record whether they returned before being contacted; do not call a scheduled research visit organic retention.

**Done:** exact ordinary-play build/device/input recorded; all interventions and failures reported; actual voluntary retries and stated reasons captured; at most two supported corrections selected. A small formative sample is not a D1/D7 or conversion estimate.

**Dependency:** owner-provided access to participants and real devices. No recruiting messages sent or participant data collected by creating this backlog. Historical study source pins are superseded for this new study; prepare new pins before execution.

### B02 — Three memorable risk/reward sequences

**Status:** selected scope complete locally on October20; human/device evidence remains separate.

**Priority:** next iteration, first gameplay prototype. **Size:** M. **Suggested owner:** gameplay specialist.

Build three short arrangements after the existing warm-up: a safer lower-reward lane versus an optional richer jump, slide or ramp line. Reuse existing geometry and obstacle vocabulary. Keep the accepted opening/guidance intact; vary safe arrangements on retry so learning remains useful without memorizing one mandatory script.

**Done locally:** explicit route data; seed-repeatable layout; traversable patterns and seams at intended speeds; fish paths match safe actions; no reward/difficulty regression; touch/keyboard and reduced-motion review. The 360m showcase is a source of building blocks, not a substitute for beginner pacing.

**Player acceptance:** players can describe the choices, attribute failures correctly and distinguish attempts. Compare against the accepted build before adopting a new default. Target duration follows actual running speed and observations, not stale source comments.

**Dependency:** selected prototype scope; B01 informs tuning. A new obstacle or biome is outside this first slice.

### B03 — Understand the loss; chase a personal record

**Priority:** next iteration. **Size:** M. **Suggested owner:** gameplay + HUD specialist, one integration owner.

Explain the actual final damaging obstacle and one relevant action in Results: “Hit a low barrier — swipe up to jump,” with the real keyboard binding on desktop. Contact code knows the hazard kind but currently does not carry it through the damage event. Preserve the avalanche catch presentation; distinguish the collision cause from that animation.

Turn “beat my best” into something visible: a subtle marker at the best distance captured before the run starts, a single celebration on crossing it, and an honest Results comparison. Example: “Your best: 860m” followed by “42m farther.” This extends existing records; the accepted personal-best badge stays.

**Done:** shield/invulnerable contacts never become a loss cause; unknown/QA-forced endings stay unknown; retry clears context; rebound keys honored. No fabricated target for a fresh save; distance stays distinct from score; exact ties do not become records; current-run stat updates do not move the target; one crossing event per run; retry/reload/cloud cases preserve records; marker never hides obstacles or duplicates the existing mission panel.

**Dependency:** existing record model and HUD. No leaderboard or score-formula change.

### B04 — Let players choose an earned reward to work toward

**Priority:** next iteration. **Size:** M. **Suggested owner:** progression/menu specialist.

In the wardrobe, choose one existing fish-priced item as “Saving for.” Show its real preview and remaining fish on the menu and Results. Example: “Cozy Beanie — 80 fish to go.” Keep Retry primary; claiming/equipping remains an explicit choice.

**Done:** actual wallet/cost/ownership used; spending elsewhere updates the gap; already-owned/all-owned states handled; target survives reload; existing owners keep everything; no automatic purchase, duplicate reward, new currency or price change. Displayed appearance must match actual in-run appearance.

**Dependency:** existing fish economy and catalogue. Test whether players care about these earned items; abandon the feature if the collection itself has no appeal. This is not evidence for selling character packs.

### B05 — Verify action feel on physical phones

**Priority:** next iteration, evidence lane and release gate. **Size:** M + device access. **Suggested owner:** device QA / gameplay specialist.

Check swipe reliability, accidental actions, readable hazards, pause/resume, thermal slowdown and sustained frame pacing during actual runs. Prioritize the weakest intended supported phone alongside a representative iPhone and desktop keyboard. Existing browser simulations cannot answer these questions.

**Done:** named devices/OS/build/settings and agreed frame-time/input budgets; sustained-run traces and observed input failures; any reproducible blocker corrected locally; no motion, reduced-motion or text clipping regressions. Missing hardware is a named gap, not a simulated pass.

**Dependency:** physical devices and builds. Follow repository export/storage gates. Do not optimize speculative bottlenecks or change rendering architecture without traces.

### B06 — Bridge starter boards into later mastery

**Priority:** next only if sessions reveal a stall; otherwise later. **Size:** M. **Suggested owner:** progression specialist.

Inspect actual player progress through boards 4–8. Later boards can draw much longer targets from the existing pool. Adjust only a demonstrated bottleneck and explain an upcoming supported mechanic. The accepted first three boards stay closed.

**Done:** recorded novice/competent cases progress without unsupported goals; cumulative progress and existing completions preserved; no duplicate grants across reload/cloud merge; each pacing change tied to an observed stall.

**Dependency:** B01 evidence. Source suggests a possible step up, not proven frustration. This conditional item can replace B02 or B04 in the next slice; it does not automatically expand the slice.

### B07 — A runner-native daily trail

**Priority:** next, only after the core replay slice. **Size:** L. **Suggested owner:** gameplay + save specialist.

Offer one shared seeded Waddle Run course with a personal daily best. Unlimited retries; no punishment for missing a day. Start with existing patterns and normal rules. Treat rewards as a separate economy decision; do not import the legacy streak bonus automatically.

**Done:** versioned seed/rules identity; identical layouts for the same challenge; explicit day-boundary/offline/clock behavior; distinct challenge records; standard endless scores protected; any reward exactly once; menu/result clarity verified.

**Dependency:** B02 and evidence that players want repeat challenges. Legacy race DailyChallenge is reference code, not the implementation. Online ranked competition needs additional integrity work.

### B08 — One free expedition worth finishing

**Priority:** later, strongest new-content hypothesis. **Size:** L. **Suggested owner:** gameplay + environment art.

Prototype a short, finite adventure such as reaching an abandoned research camp: an introduction, escalating obstacle section and visible finish. Use existing biome art and add at most one distinctive interaction/set piece. Test one complete route before a campaign or catalogue of levels.

**Done:** understandable objective, finish and restart; distinct route/scoring identity; safe save/retry behavior; one new interaction taught through play; reference and runtime agree; players can explain what makes it different and whether they want another expedition.

**Dependency:** B01/B02/B05 evidence. Free sample first. Existing endless biomes remain available; paid gating is not part of the prototype.

### B09 — Measure real repeat play, with an explicit privacy decision

**Priority:** decision before scaling content or acquisition; can move earlier once human evidence supports it. **Size:** M. **Suggested owner:** coordinator + data/infra specialist.

Define what we need to learn before selecting instrumentation: distinct players starting a second run, returning on a later day, reaching a reward and encountering failures. Existing aggregate run counts cannot supply those answers.

**Done for design:** metric definitions, cohort/date/platform rules, minimum fields, retention/deletion policy and required disclosures documented. **Done for implementation, only if separately authorized:** correct event delivery/deduplication and reporting tested across approved platforms; observations distinguished from missing data.

**Dependency:** explicit analytics/privacy scope. No IDs, SDK, native collection or disclosure changes authorized here. Manual study evidence remains useful while this decision is deferred.

### B10 — Revisit payment around demonstrated value

**Priority:** deferred. **Size:** S decision, then separately sized integration. **Suggested owner:** coordinator / commerce.

If players repeatedly ask for more expeditions and use the free sample, evaluate a permanent adventure purchase or a one-time full-game unlock. Compare the value proposition with the cost of making and supporting it. Do not assume either will sell.

**Decision gate:** observed repeat use and concrete requests for more play; one finished sample; honest offer-comprehension research. Stated interest is not conversion. Pricing, paid activation and production scope require their own decisions.

**Later integration gate:** paid-only acquisition, localized store prices, preview, ownership/equip/save, pending/error/cancel, restore/revocation, account behavior, physical devices and actual Apple/Google billing. Existing commerce groundwork is reusable; Founder storefront remains incomplete.

**Founder:** keep authored assets and historical drafts preserved; no further pack work until it has a clear place in the product. “Looks good” on the latest UI does not close separate Founder motion approval.

### B11 — Replace seals with polar bears

**Status:** owner-requested backlog item, October 22; not part of the current implementation. **Size:** M. **Suggested owner:** character art + gameplay visual review.

Create approved polar-bear reference images first: readable silhouette, face, color/material, motion poses and scale against the penguin in actual runner scenes. Then replace seal appearances only after side-by-side reference/runtime review at desktop and phone sizes. Check obstacle recognition, collision readability, animation, performance and accessibility contrast; keep gameplay rules unchanged unless a separate review shows a need.

**Done:** saved originals and provenance; consistent in-game model/animation matching the approved reference; desktop/phone captures compared side by side; required local checks and physical-device evidence for release. No art generation or runtime replacement is authorized by adding this item.

### B12 — Check first-load delay and lane-change hitches

**Status:** November 27 loader recovery and covered runner preparation fixes deployed and verified on the public Web game. The original playtest's in-run hitches, real cold-download timing, and the size of the initial pack remain open. **Priority:** triage with B01/B05. **Suggested owner:** coordinator / performance reviewer. [Production verification](review/browser-loading-20261127/production-receipt.json).

One unpaid browser playtester reported slow loading and two brief hitches while sliding between lanes. Device, network and timing were not supplied. Reproduce on the current public build, measure load stages and frame/input timing, and ask for device details only if the tester replies. Keep load delay separate from in-run stutter. Do not infer a widespread regression from one report.

**Done for triage:** named build, device/browser/network, measured load and frame traces or a documented nonreproduction; one scoped correction only if evidence supports it. [Exact feedback and reply](marketing/playtest-feedback-20261110.json).

### B13 — Recheck first impression and Results score hierarchy

**Status:** new playtest signal, November 10; design review candidate, not an authorized redesign. **Priority:** triage with B01/B03. **Suggested owner:** UI/art reviewer.

The same playtester said the initial poster and end screen felt AI generated, the high score did not stand out, and letter shadows made text less crisp. Review the actual current menu/poster and Results screens at phone and desktop sizes. Test whether a larger central score, reduced text shadow and more coherent art treatment improve first-read clarity without obscuring existing failure, mission and retry information. Preserve the current accepted layout as the comparison baseline.

**Done for triage:** current screenshots and one or two candidate comparisons with the tester's exact observations mapped to visible elements; accept a change only after readability and existing Results content are checked. [Exact feedback and reply](marketing/playtest-feedback-20261110.json).

### B14 — Measure swipe response and soften lane motion

**Status:** closed for perceived lag November 12. Owner played corrected local iPhone build54 and reported “I don't feel the lag.” This confirms the feel check, not measured event-to-visible-frame latency. **Suggested owner:** gameplay/performance reviewer if a new regression is reported.

Player perceived roughly 500 ms or more between jump/slide command and response, sometimes hitting icebergs, and described side-to-side movement as abrupt and jarring. Treat this as a perceived delay estimate, not measured latency. Keep it separate from B12's browser loading and two isolated frame hitches. Previous runner code fired a gesture on threshold crossing (4.5% of the short screen edge) only within a 0.42 s window and moved lanes over 0.16 s with a fast-start ease-out; neither fact alone proved the cause. Capture input event, command acceptance, simulation response and first visible-frame times on the reported device/build, plus frame pacing during an ordinary run. A lane-motion correction must retain prompt dodge response and fair hazard collisions; compare the same obstacle timing and motion before/after.

**Done for triage:** device/build and input method identified; one reproducible measured trace or documented nonreproduction; one bounded correction only if supported, with same-path latency and collision checks. The player's identity and private chat screenshots are intentionally not copied into the repository.

**November 11 local finding:** the 0.42 s swipe cutoff silently discarded deliberate drags; a real viewport-dispatch regression reproduced it after 0.55 s. Lane easing covered more than half a lane in the first 50 ms. Both checks went red, then green after removing the cutoff and softening the fast-start curve while retaining the 0.16 s lane-change duration. Platform, slide and route checks passed (330/59/527). A phone-size Chrome capture then exposed camera lag that nearly clipped the penguin mid-lane-change. The portrait framing test went red at0.850 screen width; faster lateral camera follow passed111/111 camera-motion and1330/1330 composition checks. [Focused browser comparison](review/controls-feel-20261111/comparison.html) includes before/after phone frames, desktop current/reference, and a slow0.55s swipe accepted before finger release. This establishes code-level/browser-simulated correction, not the tester's actual iPhone latency. One same-build field trace or human replay remains before B14 can fully close.

**Android emulator diagnostic:** Public build53 on the host-GPU emulator showed a jump by the next0.2-second sampled frame after a110ms ADB swipe; SurfaceFlinger p95 presentation interval was18.07ms across126 samples. The first software-rendered emulator attempt was too slow for timing. The tested package predates the local B14 fix, and the slide swipe occurred after a collision, so neither corrected native latency nor slide response is closed. [Receipt](review/controls-feel-20261111/android-emulator-profile.json).

**Follow-up profile:** A fresh public Android53 run reproduced a silent slow-swipe failure: DOWN,600ms hold,500px downward MOVE,UP did not slide, while a short upward control jumped. The local correction's matching browser candidate accepted a550ms slow drag before release in44.59ms of CDP observation and reported SLIDE. [Profile](review/controls-feel-20261111/lag-profile-20261111.json). Native corrected-source timing and the tester's iPhone path remain unverified; storage/preservation currently prevents a safe new native build.

**Platform follow-up:** owner identified tester platform as iPhone app; tester build remains unknown. Paired owner iPhone has public1.2.1/build53. Owner directed simulator rather than phone replay. Existing iPhone15 Pro Max simulator only has stale build47 and its software-rendering path is known to be slow; one bounded launch showed slow startup. It was shut down without erasing state. Neither that simulator nor a fresh software-rendered simulator build can establish the reported physical-iPhone 500ms latency. Retain the local correction and seek one same-build human replay or measured physical trace when the next native candidate is ready.

**November12 owner phone QA:** Local staging-bound1.2.1/build54 containing B14 fix was development-signed, installed over public53 without uninstall, read back and launched on owner's iPhone. [Install receipt](review/controls-feel-20261112/device-install-receipt.json). Owner then played and reported no perceived lag. B14 is5/5 for the bounded correction and owner feel check; instrumented native latency and the original tester's exact build remain unknown. No store publication.

### B15 — Review avalanche payoff and pickup variety after controls

**Status:** focused review complete November 11; no new runtime change justified. **Priority:** revisit only after same-build repeat-play evidence. **Suggested owner:** gameplay/art reviewer.

Player wanted a more animated, dramatic avalanche game-over and more varied temporary powers, mentioning invisibility. First compare current catch sequence and existing shield, magnet and score multiplier against actual playtest comprehension and excitement. Improve the catch's visible payoff if the current sequence reads weakly; test any new ability against obstacle readability, fairness and the economy before adding it. No new power-up, broad visual pass or release is authorized by this entry.

**November11 focused correction:** The first actual render showed a rectangular powder strip and visible gap; it was rejected. Final r6 moves the existing full-width painted snow over the lower body while the approved rear-view penguin lifts, then fills the screen. Desktop and phone actual QA frames passed76/76 each and were compared with saved reference and rejected images in [the visual review](review/avalanche-response-20261111/comparison.html). Catch/end/snow checks pass70/223/70. Owner visual review remains; no continuous recording, device or release claim. No new power is justified by the playtest yet; ask which existing pickup players seek after controls and catch are clear. [Current checkpoint](ACTIVE_STATE.md).

### B16 — Ship queued newsletter copy simplification & Home streak pill polish

**Status:** implemented and locally verified on `main` December 8; awaiting the next scheduled Web (`1.2.6`) / native (`1.2.6`) release cut.

- **Simplified in-game Penguin Club newsletter copy** (`scripts/ui/newsletter_signup.gd`, `scripts/network/newsletter_client.gd`): removed `13+` / `16+` age-threshold phrasing to match the 9+ game rating and simplified the message to "no spam, ever — unsubscribe anytime" (`./run_tests.sh play_streak_and_newsletter` passed `72/72`). Queued for next Web (`1.2.6`) and native (`1.2.6`).
- **Home streak badge frosted pill width polish** (`scripts/ui/main_menu_premium.gd`, `_sync_streak_badge_size()`): ensures the snow-topped cream pill wraps both the flame icon and streak label across desktop and portrait phone. Already live on Web `1.2.2`; queued on `main` for native `1.2.6`.

## Explicitly outside the next iteration

New biome catalogue, multiplayer, battle pass, subscriptions, streak pressure, ads, paid revives, fish sales, more cosmetic variants, broad UI redesign, and paid acquisition. They add substantial work before we know which part people want more of. Voluntary challenge sharing can follow B07/B08 once links can reproduce the same versioned experience. Revisit only with evidence and owner selection.

No cleanup task is added: storage cleanup remains below 15 GB only. Stop task-owned processes after work; preserve sources and unarchived media.

## Source and decision evidence

Implementation checkout: `/Users/ninja/.codex/worktrees/shop-local-purchases/waddle-wars`. Last accepted runtime `3cb84882c4fedfae0301ea6c40bc524dbb163aa9904d1c7b412555da2b89e2b8`; scoped source/diff `f16081d46b259533211064ca0d7101b64da9e2dda9d11aa90117b34094c700f4`. All 25 frozen final-delivery inputs matched during planning. No new engine, gallery or gameplay test run was needed for this document.

- [Local acceptance](review/iteration-20261020/repeat-play-local-acceptance.json) and [current checkpoint](ACTIVE_STATE.md).
- [Prepared historical study](review/iteration-20261019/q1-first-session-study.md), to be repinned before new execution.
- Runtime `scripts/runner/runner_track.gd`: ten patterns, four appearance bands, seed-based generation and isolated 360m showcase. `runner_config.gd`: speed and 1,800m biome length.
- Runtime `scripts/runner/runner_game.gd`: near-miss/ramp feedback, biome discovery and record submission. `scripts/progression/progression.gd`: records, fish, ownership and achievement progress.
- Runtime `scripts/runner/runner_player.gd:557`: hazard context at collision; `scripts/ui/runner_hud.gd:2837`: existing Results and unused comparison-footer slot. New explanatory feedback must preserve the accepted layout.
- Runtime `scripts/runner/runner_missions.gd:659`: later selection/proficiency gates; `runner_mission_pacing.gd:12`: accepted starter-board boundary.
- Runtime `scripts/progression/achievements_db.gd`, `cosmetics_db.gd`, `daily_challenge.gd`: existing tiers, earned catalogue and legacy race daily.
- Runtime `scripts/utilities/telemetry.gd`: web-only anonymous aggregate events and native disclosure gate.
- Research method: [Steve Bromley’s playtest guide](https://gamesuserresearch.com/how-to-run-a-games-user-research-playtest/) supports focused research questions, observation and unbiased questioning. The proposed scope/order is our project-specific judgment.
- Device verification: [Android Frame Pacing documentation](https://developer.android.com/games/sdk/frame-pacing/) explains why correct presentation timing matters; it does not establish our game's measured performance or require adopting a new library.

## Backlog governance

Canonical backlog owner: coordinator. Current state: **planning complete; all B01–B10 proposed, none dispatched for implementation**. Current completed iteration remains 100% locally verified; no whole-game progress percentage or retention lift claimed. Continuation heartbeat remains paused. Selecting the next scope should create a finite queue with exact owners and acceptance evidence, not activate the entire backlog.
