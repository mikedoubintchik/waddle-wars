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

- **Native `1.2.5` build `58` (Live on Both Stores — Daily Play Streak + Optional Penguin Club Updates):**
  - Adds Daily Play Streak (`Days 1–7+` fish bonuses + Day 7/14/30 milestone rewards including `Frost Comet Trail` and `Starlight Crown Trail`) and optional compliant double-opt-in Penguin Club updates signup (`Settings → Account`, after feedback, dismissible 1-time prompt after 6 runs); previous `1.2.4` build `57` receipts live in [review/release124-b57-20261201/](review/release124-b57-20261201/).
  - **Android (LIVE on Google Play):** Signed AAB (`sha256: 22a718e0...`, `ad_id_permission_absent: true`), headless emulator smoke passed (`pid 4119`), published to Google Play `production` (`RELEASE_LIFECYCLE_STATE_PUBLISHED` / `completed`), Data Safety updated (`PSL_EMAIL -> PSL_DEVELOPER_COMMUNICATIONS = true`), and local `android-release125-production-b58` folder cleanly retired (`android-58-retire-receipt.json`).
  - **iOS (LIVE on Apple App Store):** Signed IPA (`sha256: 492d6e4d...`, Xcode `27.2`, `tracking_usage_absent: true`, `tenjin_settings_absent: true`) approved and released (`READY_FOR_SALE`, version `eb5efddf-9e56-488f-990e-8aadb8f779e5`, `AFTER_APPROVAL`, `review_id: 2a3b49db-6fbb-44df-91e1-d768d09b422a`), App Privacy updated (`Email Address` adds `Developer's Advertising or Marketing`, `tracking = false`), and local `ios-release125-production-b58` folder cleanly retired (`ios-58-retire-receipt.json`, `26.55 GB` free). Note: `HomeStreakBadge` frosted pill width polish shipped in Web `1.2.2` and is queued on `main` for native `1.2.6`.
  - Receipts: [review/release125-b58-20261208/](review/release125-b58-20261208/) · [retire-b58/](review/release125-b58-20261208/retire-b58/) · [review/newsletter-in-game-20261207/](review/newsletter-in-game-20261207/).
- **Website & Worker (Live — Newsletter Double Opt-In, Simplified Copy & Canonical 308 Redirects Verified):**
  - Removed the age/consent checkbox and age-threshold wording from `waddlewars.io/#updates` (`web/oauth-home.html` now promises "No spam, ever", keeping double opt-in); synced `web/oauth-privacy.html` and `web/native/privacy.html` (removed `13+`/`16+` wording, kept parent/guardian removal right), and verified all public URLs live ([website-updates-receipt.json](review/release125-b58-20261208/website-updates-receipt.json)).
  - Worker `0c860b2f-c2ae-4be9-9641-0aa91e4463cb` (74 Worker tests passing, deployed via `build/web-worker`) serves double-opt-in AWS SES confirmation emails (`support@waddlewars.io`) plus 308 permanent redirects across duplicate alternate HTML paths (`/oauth-home.html`, `/index.html`, and apex privacy/support/delete paths on `play.waddlewars.io`), verified by all 15 live probes ([web-worker-seo-canonicals-20261210](review/web-worker-seo-canonicals-20261210/production-receipt.json); prior newsletter Worker deploy [worker-production-receipt.json](review/newsletter-in-game-20261207/worker-production-receipt.json)).
- **Web `1.2.2` Live (`web-20261208-3ce1b0fa9edc` on `play.waddlewars.io`):**
  - Public `play.waddlewars.io` root now serves `web-20261208-3ce1b0fa9edc` (`93.4 MB`, `501` files verified, `root_sha256: 8418d1d7bd3b2a14359ebe43565922587a17e38a267237cebf13eecc6423e77d`, `rollback_sha256: a279014c454688549f1a3c2f54cf239318b9a24d3f7754a4ace6de5b4b691848`; `build/web-fallback-ui-20261206` retained as `fallback`). Live Chrome Beta desktop (`1440x900` cold + warm reload) and portrait phone (`390x844x2` touch reload) verified with `0` console errors; 14-view visual gallery accepted (`134/134` views across 67 pages, `0` pending) — see [web-production-receipt.json](review/release125-b58-20261208/web-production-receipt.json).
  - Archived all 13 November marketing/QA folders (`11,495` files + `3` internal `qa-stop` symlinks; `3,501` reused hashes + `1,419` new objects across 33 readback-verified ZIPs) to private Drive folder `17HFkGvZ3C8lXEH2oNlzWLYH8iXFc9NrB` ([qa-nov-retire-20261208.json](review/visual-archive/qa-nov-retire-20261208.json)), updated `CURRENT.md` (`15NZqD-aE3Uf1nxr6cKJl4oHjBovpK_Qg`), and cleanly retired all 13 local folders (`web-qa-build-r2-cleanup.json`, `+2.08 GB` reclaimed).
  - Prior Web receipts: [web-fallback-ui-20261206](review/web-fallback-ui-20261206/production-receipt.json) · [web-worker-newsletter-20261207](review/web-worker-newsletter-20261207/production-receipt.json) · [mailing-address-receipt](review/web-worker-newsletter-20261207/mailing-address-receipt.json) · [web-perf-waves-20261201](review/web-perf-waves-20261201/production-receipt.json).
- **Store Availability & Email:** App Store live in 173 eligible territories (Afghanistan/Morocco excluded by `CANNOT_SELL_CONTESTS`). DMARC/SPF/DKIM verified for auth/noreply email ([mail-delivery-20261102](review/mail-delivery-20261102/applied-fix-receipt.json)).

---

## Active Retention, Cleanup & Reporting Rules

- **Automatic Bounded Cleanup:** Every build/QA batch must run bounded cleanup before the next batch, preserving active output, warm cache, signing credentials, and required evidence.
- **No Released Native Fallbacks Needed (Owner Policy, Nov 24):** Retire local native build generations (including signed binaries) once their store release is verified (`tools/storage/README.md`). Worker-only releases use independently tracked `build/web-worker` (still requiring build lock & validation).
- **Relocated Legacy Evidence:** Retired `analytics` / `shop` checkouts live at matching relative paths under `main`; retired Nov 2/9 web evidence lives under `qa_shots/retained-web-build-evidence-20261120`; retired Nov 27 loading/r1 evidence lives at `build/retired-loading-prod-evidence` and `build/retired-startup-trim-r1-evidence`. Do not edit sealed historical plans.
- **Operator Traffic Exclusions:** Always exclude operator QA install IDs recorded in `review/analytics-surface-production-20261102/production-test-identities.json` and `review/analytics-native-production-20261102/{android,ios}-operator-identities.json` from customer KPI reports.

---

## Open Follow-Ups

1. **Track remaining WIP / Backlog:** See [BACKLOG.md](BACKLOG.md) for current gameplay/art items (B14 controls feel & B15 avalanche art, plus current runner/art WIP on `main`).
2. **Queued Release Follow-Ups (`B16`) & Post-Review Cleanup:**
   - Simplified in-game Penguin Club copy (`scripts/ui/newsletter_signup.gd`, `scripts/network/newsletter_client.gd`, `./run_tests.sh play_streak_and_newsletter` `72/72` passed) — verified on `main`, queued for next Web (`1.2.3`) and native (`1.2.6`) releases.
   - `HomeStreakBadge` frosted pill width polish (`scripts/ui/main_menu_premium.gd`) — already live in Web `1.2.2`, queued on `main` for native `1.2.6`.
   - Both `1.2.5 (58)` local native release folders are retired. Private `NEWSLETTER_MAILING_ADDRESS` (virtual mailbox) and `NEWSLETTER_DRIP_ENABLED=true` are now configured live on Cloudflare Worker `waddle-wars-web` (`dc277f59-290b-4eb9-bc93-45499f87f9e8`, [newsletter-drip-activation-receipt.json](review/growth-web-pack-20261216/newsletter-drip-activation-receipt.json)); Google Search Console (`sc-domain:waddlewars.io`) audited with all 6 sitemap URLs indexed.
3. **Web Performance, Growth Workstreams & Monitoring:**
   - Daily **12:00 PM ET** strictly read-only performance timer runs in `5abd14d1` (`TIMERS.md`); daily **1:00 PM ET** **Growth Engine** timer runs in `0771c7b1` (`TIMERS.md`, owns `docs/GROWTH_LOG.md` + daily `qa_shots/marketing-pilot/evidence/YYYY-MM-DD/`; Dec 16 owner override: daily video clip generation and itch.io dropped, focus strictly on SEO, email drip, and `1.2.6` Share/Streak conversion).
   - **Active Growth & Release Threads (Launched Dec 16, Disjoint File Ownership):**
     - `e5e55c22` (`Release 1.2.6`): Packaging, reconciling Git/release gates, verifying, and shipping unified **Web `1.2.6`** + **Native `1.2.6 (build 59)`** (`docs/review/retention-loops-126/readiness.md`) end-to-end to production/stores per Dec 16 owner green light (`70f70945` archived).
     - `aca5e614` (`web/*`, `web-host/*`, `tools/marketing/*`, `docs/review/portal-launch-20261216/`): shipped live SEO `/leaderboard.html` + `/daily-trail.html`, CAN-SPAM-gated SES drip (`0006_newsletter_drip.sql` + `newsletter_drip.js`, now enabled privately via Worker secrets), itch.io HTML5 ZIP / Poki-CrazyGames pack audit, and `capture_short_clip.py`.
     - `fb56daa6` (`scripts/*`, `native/*`, `tests/*`, `scenes/*`, `docs/review/retention-loops-126/`): completed local retention & viral loops (`Web 1.2.3` / `Native 1.2.6 (59)`), handed off to `70f70945` for release.
