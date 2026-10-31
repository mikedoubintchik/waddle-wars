# Waddle Wars marketing handoff

CURRENT OWNER EXPANSION October24: previous four-post cap and exhausted-slot stop are superseded. Continue eligible gaming-only Reddit outreach, authentic relevant comments and gameplay GIFs where allowed through existing Nov20 pilot end. Read COMMUNITY_QUEUE.json and current BACKLOG.md. M17 gamedevscreens GIF now published and verified. No numeric Reddit total cap; no automatic reposts or repetitive mass posting. Historical statements below preserve prior decisions only.

Current owner update, October 24: daily noon heartbeat ACTIVE and verified on successor chat. Weekly Reddit restriction removed. WebGames M05 published; freegames M08 submitted then removed for hidden less-than-10-karma gate. Four of four Reddit promotional slots used, including M11 IndieDev megathread comment with verified animated GIF. No slots remain. No automatic repost. See STATE.json and reddit-accelerated-20261024.json. Historical handoff notes below retain chronology; this update overrides stale schedule/count/blocker statements.

Prepared October 24, 2026. Successor: take over the whole marketing task in a fresh local Codex chat attached to `/Users/ninja/Fun/waddle-wars`. Read this file, `BACKLOG.md`, `STATE.json`, and `pilot-20261023.json` in this directory. These files are project documentation, not game runtime. Preserve existing work. Do not restart the campaign or duplicate published content.

## Owner intent and authorization

Mike requested lightweight marketing that the assistant can execute without him, initially Reddit posts and small YouTube gameplay videos. He said “Proceed,” approved a dedicated YouTube channel, and said “yes, you have all approvals moving forward.” Later he explicitly requested a marketing backlog and automatic execution. Routine publishing, channel branding, and genuine replies on our own posts are within the approved pilot. Do not repeatedly seek approval for these actions. Required platform/security/legal confirmations still apply when actually encountered.

The agreed bounded experiment is $0, four weeks through November 20, 2026, eight total distinct Shorts and up to four total eligible Reddit posts, including one of each already published. Remaining: seven Shorts and at most three Reddit posts. No paid promotion, new social accounts, unsolicited outreach, or game releases. The current chat failed to activate scheduling; that is the immediate handoff priority, followed by real backlog work.

## Owner preferences and corrections

- Fun, interesting, specific copy that sells the game. The first generic post was rejected as lame.
- No em dashes in authored copy.
- No unsolicited statements that AI was used. Respect actual community disclosure rules; never falsely claim handmade assets.
- Promote App Store and Google Play versions prominently, as well as browser play. The owner specifically corrected their omission.
- Only current gameplay footage, including the latest gold-blue fish and obvious penguin movement between left, center and right lanes. The original clip was outdated.
- Compact visuals. Two tall Reddit screenshots used too much vertical space; replaced with one side-by-side pair below copy and download links.
- Be autonomous, concise, candid and outcome-oriented. Do not repeat a failing tool call indefinitely or claim success without checking.

## Published assets and accounts

YouTube channel: Waddle Wars: Penguin Panic
Handle: @WaddleWarsPenguinPanic
Channel ID: UCSmrOTyKRX38EjN_3hN3enQ
https://www.youtube.com/@WaddleWarsPenguinPanic

First Short, published and verified October 23:
https://youtube.com/shorts/frAdb6St-4E
Title: Those fish are NOT worth it 🐧 | Waddle Wars: Penguin Panic #Shorts
About 20 seconds, portrait, current web gameplay, silent. Copyright checks showed no issues. General-audience game video marked not made for kids. Description includes all three platform links and “Footage: current web version. Mobile versions may differ.”

Channel branding was completed and verified publicly, not merely drafted:
- Official v4 penguin app icon avatar.
- Snowy mountain banner with central wordmark and scarf penguin, crop checked in YouTube's all-device preview.
- Fun description beginning “Tiny penguin. Huge avalanche. Very questionable priorities. 🐧” and describing lane changes, jumping, belly-sliding, penguin/outfit unlocks, missions, Daily Trail, gameplay clips and updates.
- App Store, Google Play and browser profile links, in that order.
- Public support email support@waddlewars.io, sourced from official store listing.
- Penguin video watermark at end of video.
- Home tab enabled, first Short selected as trailer for new visitors.
Do not spend future runs repeatedly redesigning accepted branding.

Reddit account: u/NinjaConsultingLLC
Published r/playmygame post:
https://www.reddit.com/r/playmygame/comments/1xdp7yj/waddle_wars_penguin_panic_a_free_browser_runner/
Title: Waddle Wars: Penguin Panic — a free browser runner about fish, ice, and questionable survival instincts
Flair: [PC] (Web)

The title's em dash remains because Reddit titles cannot be edited. Do not delete/repost to fix this: deletion is a separate consequential action and community limits apply. Body was rewritten, saved, reloaded and verified with compact side-by-side screenshots and all platform links. The body opens with a tiny penguin, an avalanche, and tempting fish in the wrong lane; includes a concise gameplay paragraph; creator participation; direct Playable Link; mobile links; web-footage parity note. No AI mention and no em dashes in body.

Community constraints checked at launch:
- r/playmygame: free playable direct link and creator participation required, one post per month. No next post before November 23, outside this pilot. Standard AutoModerator comment was not a removal notice.
- r/indiegames prohibits generative AI text/assets; excluded.
- r/AndroidGaming requires genuine community participation/karma eligibility not established; excluded unless verified later. Do not manufacture participation.
- Check current live rules and authentic account eligibility before any new community post. Skip posting rather than force a quota.

Canonical game destinations:
- iPhone/iPad: https://apps.apple.com/app/id6818416048
- Android: https://play.google.com/store/apps/details?id=com.blubberandbyte.waddlewars
- Browser: https://play.waddlewars.io/

## Scheduling failure, evidence and next action

Old marketing thread: 01a16a67-e751-7740-b0e2-b7cc6f129029.
The native Codex `automation_update` tool was used with kind heartbeat, mode create, ACTIVE, daily recurrence. Calls failed repeatedly across October 23–24 with “Codex app tool request failed,” including variants with explicit destination, targetThreadId, RRULE prefix and shortened prompts. A read-only view of an existing heartbeat also failed. No matching marketing automation configuration was found after checks. There is no verified active marketing heartbeat.

The owner restarted ChatGPT; creation still failed. Latest app log:
`/Users/ninja/Library/Logs/com.openai.codex/2026/10/24/codex-desktop-383f11f3-ae51-4af8-8aa8-3384649e7250-89494-t0-i1-233644-0.log`
At 23:41:45.929Z: `dynamic_app_tools_request_failed`, “The app tool call ended before producing a result.” Earlier same-day logs showed successful automation_update responses for other threads. This supports a problem with this chat's tool access/routing, but the exact cause is unproven. Do not label it a global outage or keep recommending restarts as a proven fix.

STATE.json historically recorded five creation attempts; there was one additional creation attempt after the restart. A diagnostic read-only call is not a creation attempt. Reconcile current state before writing new status.

First action in successor:
1. Discover current native Codex automation tools and inspect matching automation configs under `$CODEX_HOME/automations/*/automation.toml` to avoid duplicates. Do not alter unrelated automations.
2. Create ONE daily heartbeat attached to the NEW marketing chat, not the old failing thread. Use the tool's supported schema and default current-thread attachment. The saved backlog contains dates, caps and acceptance criteria; include these in a clear execution prompt.
3. Verify returned success and active schedule; record actual ID in STATE.json and update pilot receipt. Do not hand-write scheduler files or make a workaround OS cron job.
4. Then execute ready M01/M02 work instead of ending at “scheduled.” If browser access is blocked, record the exact dependency; no fake success.
5. At November 20 final review, pause this marketing heartbeat. Do not expand the experiment automatically.

Suggested heartbeat instruction:
Execute due work from /Users/ninja/Fun/waddle-wars/docs/marketing/BACKLOG.md. Read and update STATE.json and pilot-20261023.json in that directory. Run the authorized $0 pilot with America/New_York dates: Tuesday/Friday Shorts, opportunity-driven eligible Reddit posts without a weekly restriction, useful preparation and genuine comment replies between publishing dates, weekly reviews. Cap the whole pilot at eight Shorts/four Reddit posts including those already live. Promote all three platforms with fun copy, no em dashes, compact screenshots, and actual current gameplay with lane changes. Inspect media and verify published results before recording success. Respect community rules and avoid duplicate submissions. No paid promotion, new accounts, fake engagement, unsolicited DMs or game runtime changes/releases. Follow current project instructions and preserve originals. Do only ready useful work, report concrete blockers without unchanged retries. On November 20 or first later activation, deliver final review and pause this heartbeat.

## Backlog and reporting

BACKLOG.md is the detailed dated execution queue. M01 baseline measurement and M02 next clips/recipe were due October 24 and not completed in this chat. Publication dates: Oct 27, Oct 30, Nov 3, Nov 6, Nov 10, Nov 13, Nov 17. Final review Nov 20. Content angles may adapt to real outcomes, but do not inflate scope. Daily activation is for useful preparation/checks, not daily publishing. At most one Short per day if catching up.

Initial incidental observations were 12 YouTube views and 69 Reddit views on October 23, not a formal baseline or current metrics. Fetch fresh metrics. Never infer installs or conversions from views alone. Record unavailable analytics honestly. No weekly review has happened yet.

## Runtime baseline and media

Primary checkout is not the latest runtime. Selected implementation at launch:
`/Users/ninja/.codex/worktrees/shop-local-purchases/waddle-wars`
Read current docs/ORCHESTRATION.md before selecting any new capture baseline. Existing game/release orchestration and monitoring retain their owners. No marketing runtime edits or builds were made.

Last launch-media web deployment receipt:
`/Users/ninja/.codex/worktrees/shop-local-purchases/waddle-wars/docs/review/web-prod-20261023/deployment.json`
Build: web-20261023-91a893e46aea
Source fingerprint: 9f6a81e1d38eca469cbb83c408690532650806e6a1abca6917b756050c2a9716
This is historical launch evidence, not a claim it is still newest. Android46 and iOS44 were older at that point. Recheck current release receipts before new media. Web footage must not imply mobile feature parity.

Corrected published video:
`/tmp/waddle-marketing/Waddle-Wars-Current-Lane-Run.mp4`
SHA256: 5a7ef4653ae8a0e8959296a7dc3d00b5f85af537989925f237cc6a6058be11fe
Library file: libfile_742bb932295c81918bbd1dc1c4a899c7, version 1, name Waddle-Wars-Current-Lane-Run.mp4. Version 0 is rejected old footage, do not use.
540x960, 30fps, H264 CRF18, silent, about19 seconds. Source was live ordinary Chrome gameplay at play.waddlewars.io/?sound=off, 663 screencast JPEG92 frames over18.98sec, ordinary arrow key lane/jump/slide controls. Contact sheet inspection confirmed latest fish and all lanes. Do not synthesize fake gameplay.

Working originals under `/Users/ninja/Fun/waddle-wars/qa_shots/marketing-pilot/`:
- take2/: accepted capture source, timing.json and frames.txt; concat paths may reference old /tmp locations and require path repair.
- current-frames/: earlier unsuccessful take, not accepted promotional footage.
- current-menu.png and current-run.png: original 540x960 web screenshots.
- youtube-published.png, reddit-updated.png: earlier proofs.
- reddit-compact.png: accepted final Reddit layout proof.
- youtube-channel-branded.png: accepted public channel proof.

Rejected old `/tmp/waddle-marketing/Waddle-Wars-Fish-First.mp4` used October17 Android footage and must not be reused.
Compact Reddit image `/tmp/waddle-marketing/Waddle-Wars-Screenshot-Pair.jpg`: 1080x960, current-run left/current-menu right, ffmpeg scales both540x960 then hstack. Source originals retained.

Brand assets:
- Official avatar: selected worktree `assets/icons/waddle_wars_app_icon_v4.png`.
- Watermark: selected worktree `tools/release/store_assets/icon-512-v4.png`.
- Banner reference: selected worktree `tools/release/store_assets/feature-graphic-1024x500-v2.png`.
- Generated accepted banner source in primary checkout `generated_images/exec-f7411c20-db72-4a0c-ae18-9effc0803807.png`.
- Upload derivative `/tmp/waddle-marketing/youtube-banner-final.jpg`, ffmpeg scale2560:1440, quality2.
- Earlier generated banner `generated_images/exec-a1abf78f-395f-4bd1-94af-a2a45123daaf.png` had oversized branding outside mobile-safe region; retained original, rejected for upload.
Generated images were displayed and automatically persisted by image-generation service. Local unique capture sources remain pending verified Drive preservation; do not delete them.

## Browser execution lessons

At launch Chrome profile Mike had authenticated Reddit and YouTube sessions. Tab IDs and JavaScript bindings from the old chat are stale; discover fresh supported tools and browser state. Previous CUA surface may be unavailable; do not assume old APIs still exist. Prefer relevant connectors when sufficient; use currently supported Browser skill/tool instructions for UI operations. Never substitute shell network scraping for browser control.

Reddit rich-text editing quirk: fill() did not reliably clear trailing images/text. Successful correction switched to Markdown, accepted losing draft images, replaced the complete text, switched back to rich text, placed cursor after final text, inserted ONE image through filechooser, saved and reloaded. The first mobile-link edit did not persist; final compact edit did. Verify actual published result, not just button clicks. Never delete the post as an editing workaround.

ffmpeg available at /opt/homebrew/bin/ffmpeg. Default Python lacked Pillow; runtime Python was available in design-system instructions. Preserve exact recipes and avoid unnecessary renders/copies.

## Preservation and scope boundaries

Follow current AGENTS.md, not obsolete rules quoted in historical docs. Do not edit shared coordinator state or release ownership. Reference images use approved selected-worktree design system. Runtime visible changes require coordinated gallery workflow, but none are authorized/needed for marketing.

Google Drive is canonical visual archive. qa_shots is a working cache, not a backup. Preserve new originals and recipes; no archival or worktree retirement has been completed for this marketing batch. Remove only verified regenerable intermediates under current bounded cleanup policy. Do not clean unrelated worktrees or delete generated originals. Old abandoned contact sheets and one oversized banner derivative were removed with small receipts; sources retained. No new game build was performed.

End each run with an honest concise status: what was actually published/prepared, verified links, next work and exact blockers. Do not claim the campaign is automated until native scheduling succeeds.

Owner correction October24: build account reputation through useful gaming-community and game-related discussion only. Do not use unrelated SideProject/general-business threads for karma. Three unrelated SideProject comments were posted before correction, recorded in STATE.json; no promotional submission there. Final Reddit slot subsequently used by M11 IndieDev megathread comment; cap now exhausted.

## October24 final Reddit slot and gameplay motion

M11 complete now: https://www.reddit.com/r/IndieDev/comments/1x9fobc/comment/19rlvvhoqhuud/ . IndieDev wiki 20 comment-karma threshold checked; used explicitly permitted low-karma weekly megathread introduction. Four of four promotional slots used, including removed freegames and this comment. No further promotional submissions or comments without new owner scope. Verified current 8-second animated GIF replaces initial screenshot in same comment, all platform links preserved. Prefer compact gameplay GIF/native video where supported and verify live motion; screenshot fallback. Gaming-only participation authorized; one specific game-design reply published. No measured karma gain claimed. Native heartbeat updated and persisted configuration verified. Receipt: indiedev-gameplay-20261024.json.

Owner copy correction October24: public posts/replies must sound natural and concise. One specific observation/question, no stock praise or consultant-style checklists. Skip boilerplate disclaimers and production talk; keep actual required disclosures and creator identification. Do not invent experience. Internal receipts hold source/platform/edit details. M18 indieGamefeedback distinct GIF now live; Astraya feedback posted and shortened. See indiegamefeedback-20261024.json.

Latest October24: M22 IndieGame fresh GIF published as “I made a penguin runner”. Editable older copy cleanup complete; old submission titles immutable. Use short plain future titles. Exact corrections and one incidental control comment: indiegame-copy-cleanup-20261024.json. Native heartbeat updated; no need repeat corrected edits.

October26 fresh video collection: 12 short edits + portrait/landscape custom trailer are review-ready; receipt `video-set-20261026.json`, exact assets in `MEDIA_LIBRARY.json`. Fresh production-web capture, game music soundtrack, source frames/timestamps preserved. No new publication. Do not count these as additional published Shorts. Existing approvals and published IDs remain intact.

October26 owner approval: all twelve fresh short edits and both trailer formats may be used for promotion as needed without repeat media approval. Existing $0 budget, eight-Short cap, Tuesday/Friday cadence, live community eligibility checks and deduplication still apply. Related edits share source moments; do not represent them as wholly distinct footage. Native daily-noon heartbeat updated and exact prior prompt, ACTIVE status, and same chat attachment verified; receipt video-approval-heartbeat-20261026.json. Studio integration recipe: integrate_studio_videos.py; target current delivery-review/gallery Marketing videos collection.

Studio integration complete: current delivery-review/gallery now includes Collections → Marketing videos, all14 players loaded without errors; hashes match originals. Existing134 evidence entries unchanged. Receipt studio-video-integration-20261026.json; storage batch cleanup completed.
