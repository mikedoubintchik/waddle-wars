# Marketing recording recipe

Verified October 24, 2026. Marketing owner: chat 01a1705d-77f7-71f2-8a6c-4334569bfdf0.

## Baseline

Current web release: `web-20261024-55941c393525`, runtime fingerprint `1981bc85b58a0c14c433ac1997fa6ea2689992048b7eaea4cb0a97909700382f`. Authority: analytics-funnel checkout `docs/review/analytics-release-20261024/production-browser-acceptance.json` and primary `docs/ACTIVE_STATE.md`. The production build receipt precedes publication; browser acceptance confirms production-root boot. Recheck before each new capture. Do not use old primary runtime or old published clip for new distinct Shorts.

## Capture and encode

1. Discover Chrome tabs through supported computer control. Preserve an active owner run; use a separate capture tab when necessary. Load https://play.waddlewars.io/?sound=off and wait for actual menu, then run.
2. Portrait capture: 540x960, device scale 1. Use tab CDP capability only for documented emulation and Page screencast. JPEG quality 92. Acknowledge every Page.screencastFrame, preserve original bytes and metadata.timestamp. Ordinary controls use supported tab.pressKey(null, 'Left'/'Right'/'Up'/'Down'). Raw Input.dispatchKeyEvent is unsupported in current tool.
3. Wait for loading to finish before footage. Record distinct real runs, all lanes, fish and obstacle interaction. Never inject scores, modify game state, or manufacture close calls.
4. Save frames and timing incrementally, not only when a long call ends. Current 22-second recording loop exceeded a 30-second tool timeout and reset session. Use bounded chunks with incremental timing flush; prove stable capture before another full run. A burst of nine inputs produced only 1.16 seconds, insufficient.
5. Build ffmpeg concat list from timestamp deltas with absolute retained frame paths. Encode `/opt/homebrew/bin/ffmpeg -f concat -safe 0 -i frames-stable.txt -an -vf fps=30 -c:v libx264 -crf 18 -pix_fmt yuv420p -movflags +faststart output.mp4`. Do not accelerate irregular source timing to fake fluent motion.
6. Inspect decoded opening, ending and motion throughout: no load screen, freezes, obsolete UI or bad crop; 12–25 seconds preferred. Actual close-call footage required before escape wording. Record original and MP4 hashes, deployment, duration, acceptance and public URL only after verification.
7. Stop screencast, clear temporary metrics override, close own capture tab. Keep owner tabs. Preserve originals for verified Drive archival; do not delete pending evidence.

## Retained launch source

All 663 launch frames exist under `/Users/ninja/Fun/waddle-wars/qa_shots/marketing-pilot/take2/`. `frames-stable.txt` repairs obsolete /tmp references without modifying original timing.json or frames.txt. This reconstructs historical launch media only, not a new Short. Published SHA256 remains `5a7ef4653ae8a0e8959296a7dc3d00b5f85af537989925f237cc6a6058be11fe`.

## Next two clips

M03, October 27: **One more fish is a terrible idea 🐧 | Waddle Wars #Shorts**. Open on a visible fish line and immediate lane change. Show cost of temptation in the real run. Caption option: “One more fish. What could go wrong?”

M04, October 30: **That was WAY too close 🐧 | Waddle Wars #Shorts**. Requires a real avoided obstacle or avalanche recovery. Open immediately before danger, keep escape readable. Caption option: “Tiny feet. Terrible timing.” If footage does not show escape, change hook truthfully instead of inventing it.

Both descriptions include iPhone/iPad https://apps.apple.com/app/id6818416048, Android https://play.google.com/store/apps/details?id=com.blubberandbyte.waddlewars and browser https://play.waddlewars.io/. Include “Footage: current web version. Mobile versions may differ.”

These are prepared briefs, not accepted clips. No additional upload/publication occurred.

## Verified recovery and final outputs

October24 continuation completed M02; see clips-ready-20261024.json. Nonblocking event reads in batches of3 and incremental timing avoided capture timeout. Successful18.4-second call captured second distinct run. Persistent helper kept earlier bindings, so both takes reside in take-fish-r2/timing.ndjson; exact split and retained hashes in receipt. Future helpers must pass a state object explicitly. Final first clip excludes late choppy segments and contains one visible cut; second also contains one cut. No fabricated speed or outcome. `finish_clips.py` and retained concat/filter files reproduce finals after regenerating intermediate source encodes.
