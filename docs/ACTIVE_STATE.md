# Waddle Wars — Current Checkpoint

*Updated: December 16, 2026 | Coordinator: WW Orchestrator*  
*Full historical checkpoints archived in [active-state-archive-2026-12-01.md](coordination-history/active-state-archive-2026-12-01.md) and [checkpoint-before-main-consolidation-20261030.md](coordination-history/checkpoint-before-main-consolidation-20261030.md).*

> **Living State Rule (`<15 KB` cap):** Overwrite current release state and open blockers in place. Move superseded release/QA checkpoints into `docs/coordination-history/` instead of appending indefinitely.

---

## One Authoritative Checkout

- All active work uses `/Users/ninja/Fun/waddle-wars` on `main` (single writer per file; temporary worktrees only for overlapping edits, removed after integration).
- Parked/preserved reference branches (not releases): `codex/parked-analytics-20261030`, `codex/preserve-main-20261030`, `codex/preserve-analytics-20261030`.

---

## Current Releases & Submissions

- **Unified Version `1.2.6` (Shipped Across Web + Submitted on Both Mobile Stores — `2026-12-16`):**
  - Unifies `GAME_VERSION` (`1.2.6`) across Web, Android (`build 59`), and iOS (`build 59`); includes `Share Run` native/web share summary on Results, optional on-device Daily Streak reminders (`Settings → Account → Daily Streak Reminders`, off by default, zero Session-1 prompt), simplified Penguin Club copy (`Settings → Account` + Results/Feedback), `HomeStreakBadge` pill polish, Daily Trail leaderboard fixes, and `RunnerGame.restart()` post-run modal cleanup (`fa879e0`).
  - **Web `1.2.6` (LIVE at `https://play.waddlewars.io/` — `web-20261216-f9f81748978a`):** Root `index.html` promoted and verified (`root_sha256: 33d4a2ef9a772440ecc5f8aaa23ee862d8e7018ca2af55e441087bd35cb131e`, `rollback_sha256: 8418d1d7bd3b2a14359ebe43565922587a17e38a267237cebf13eecc6423e77d`, HTTP 200 with COOP/COEP). All `134/134` gallery views across `67` pages validated (`0` errors, post-run nudge modal cleanly unoccluded), live Chrome Beta desktop (`1440x900` cold + warm reload) and touch phone (`390x844x2` + live 3D run) verified with zero errors; superseded `build/web-release122-20261208` and `build/web-fallback-ui-20261206` retired with Drive archive proof (`1OwvK6zG-lvzcVN8ouGo8f_7rWoLyJd6v`, `+0.71 GB` reclaimed) — see [web-production-receipt.json](review/release126-b59-20261216/web-production-receipt.json).
  - **Android `1.2.6` build `59` (Google Play `production` — `IN_REVIEW`):** Signed AAB (`sha256: f4811a8a...`, `WaddlePlatform` AAR rebuilt, `POST_NOTIFICATIONS` + `RECEIVE_BOOT_COMPLETED`, `SCHEDULE_EXACT_ALARM`/`USE_EXACT_ALARM`/`AD_ID` absent, `tenjin_settings_absent: true`), headless `WaddleWarsTenjin55` emulator smoke passed (`pid 3631`, rendered home UI verified, `session1_zero_notification_prompt: true`), uploaded and committed to `production` track (`RELEASE_LIFECYCLE_STATE_IN_REVIEW`, `1.2.5 (58)` currently `RELEASE_LIFECYCLE_STATE_PUBLISHED`). Local `android-release126-production-b59` stays retained until Play reports `RELEASE_LIFECYCLE_STATE_PUBLISHED` — see [android-submitted.json](review/release126-b59-20261216/android-submitted.json).
  - **iOS `1.2.6` build `59` (Apple App Store — `WAITING_FOR_REVIEW`, `AFTER_APPROVAL`):** Signed IPA (`sha256: 638159c1...`, Xcode `27.2`, `WaddleStoreKit` + `UserNotifications.framework` linked with `share_text` / `schedule_streak_reminder`, `tracking_usage_absent: true`, `aps-environment` absent, `tenjin_settings_absent: true`), App Privacy UI audited compliant (`11` collected data types, zero tracking), uploaded and linked (`apple_build 47629906-56ac-4a35-a1de-0f5d2ba07693`), and submitted for review (`version_id: 9910f0fe-d290-4f9a-ba33-f255f6f426a2`, `review_id: e6299f97-2587-48c7-9597-55e2b6dbd29b`, `AFTER_APPROVAL`). Local `ios-release126-production-b59` stays retained until Apple releases publicly — see [ios-submission.json](review/release126-b59-20261216/ios-submission.json).
  - Prior `1.2.5 (58)` / Web `1.2.2` receipts live in [review/release125-b58-20261208/](review/release125-b58-20261208/) (both `b58` native folders retired); prior Nov archive in `17HFkGvZ3C8lXEH2oNlzWLYH8iXFc9NrB`.
- **Website & Worker (Live — Newsletter Double Opt-In, Simplified Copy & Canonical 308 Redirects Verified):**
  - `waddlewars.io/#updates`, `web/oauth-privacy.html`, `web/native/privacy.html`, `/leaderboard.html`, and `/daily-trail.html` live; Worker (`0c860b2f-c2ae-4be9-9641-0aa91e4463cb`) and private SES newsletter drip (`NEWSLETTER_DRIP_ENABLED=true` on `waddle-wars-web`, `dc277f59-290b-4eb9-bc93-45499f87f9e8`, [newsletter-drip-activation-receipt.json](review/growth-web-pack-20261216/newsletter-drip-activation-receipt.json)) active; 6 sitemap URLs indexed in Search Console.
- **Store Availability & Email:** App Store live in 173 eligible territories (Afghanistan/Morocco excluded by `CANNOT_SELL_CONTESTS`). DMARC/SPF/DKIM verified ([mail-delivery-20261102](review/mail-delivery-20261102/applied-fix-receipt.json)).
---

## Active Retention, Cleanup & Reporting Rules

- **Automatic Bounded Cleanup:** Every build/QA batch must run bounded cleanup before the next batch, preserving active output, warm cache, signing credentials, and required evidence.
- **No Released Native Fallbacks Needed (Owner Policy, Nov 24):** Retire local native build generations (including signed binaries) once their store release is verified (`tools/storage/README.md`). Worker-only releases use independently tracked `build/web-worker` (still requiring build lock & validation).
- **Relocated Legacy Evidence:** Retired `analytics` / `shop` checkouts live at matching relative paths under `main`; retired Nov 2/9 web evidence lives under `qa_shots/retained-web-build-evidence-20261120`; retired Nov 27 loading/r1 evidence lives at `build/retired-loading-prod-evidence` and `build/retired-startup-trim-r1-evidence`. Do not edit sealed historical plans.
- **Operator Traffic Exclusions:** Always exclude operator QA install IDs recorded in `review/analytics-surface-production-20261102/production-test-identities.json` and `review/analytics-native-production-20261102/{android,ios}-operator-identities.json` from customer KPI reports.

---

## Open Follow-Ups

1. **Retire `1.2.6 (b59)` native build folders after public store release:** Once Google Play flips `1.2.6 (59)` from `RELEASE_LIFECYCLE_STATE_IN_REVIEW` to `RELEASE_LIFECYCLE_STATE_PUBLISHED` and Apple releases `1.2.6 (59)` (`AFTER_APPROVAL`), retire `/Users/ninja/Library/Application Support/WaddleWarsLaunchCandidates/{android,ios}-release126-production-b59` via `tools/storage/build_batch.py retire-native`.
2. **Track remaining WIP / Backlog:** See [BACKLOG.md](BACKLOG.md) for current gameplay/art items (B14 controls feel & B15 avalanche art, plus current runner/art WIP on `main`).
3. **Web Performance, Growth Workstreams & Monitoring:**
   - Daily **12:00 PM ET** strictly read-only performance timer runs in `5abd14d1` (`TIMERS.md`); daily **1:00 PM ET** **Growth Engine** timer runs in `0771c7b1` (`TIMERS.md`, owns `docs/GROWTH_LOG.md` + daily `qa_shots/marketing-pilot/evidence/YYYY-MM-DD/`; Dec 16 owner override: daily video clip generation and itch.io dropped, focus strictly on SEO, email drip, and `1.2.6` Share/Streak conversion).
   - **Active Growth & Release Threads (Launched Dec 16, Disjoint File Ownership):**
     - `e5e55c22` (`Release 1.2.6`): Unified Web `1.2.6` live at `play.waddlewars.io`; Android `1.2.6 (59)` submitted (`IN_REVIEW`); iOS `1.2.6 (59)` submitted (`WAITING_FOR_REVIEW`, `AFTER_APPROVAL`); all receipts in [review/release126-b59-20261216/](review/release126-b59-20261216/).
     - `aca5e614` (`web/*`, `web-host/*`, `tools/marketing/*`, `docs/review/portal-launch-20261216/`): shipped live SEO `/leaderboard.html` + `/daily-trail.html`, CAN-SPAM-gated SES drip (`0006_newsletter_drip.sql` + `newsletter_drip.js`, now enabled privately via Worker secrets), itch.io HTML5 ZIP / Poki-CrazyGames pack audit, and `capture_short_clip.py`.
