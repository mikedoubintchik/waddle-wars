# Q1 runner input and guidance implementation handoff

Assignment: **WW-Q1-BRIEF-r1**. Revision: **r1**, October 19, 2026. Status: brief complete; no implementation or execution validation performed by this assignment.

## Source and boundary

Implement only in `/Users/ninja/.codex/worktrees/shop-local-purchases/waddle-wars`. Observed branch `codex/shop-local-purchases`, HEAD `dcb6fb79a39726d3f73eac5e20d9114ab1124cfe`. Dirty source identity is the coordinator's accepted pin, not HEAD: game/gallery scope `ef62fcb531cbc501436bc5b14cedad8ad5ec7924e72f069d4e5979aa046324bc`. This brief accepts the completed reconciliation; it does not re-audit that inventory. Read selected `AGENTS.md` plus primary `ACTIVE_STATE.md`, `ORCHESTRATION.md`, and `NEXT_ITERATION.md` before implementation.

First coherent slice: truthful runner help, a consistent public input gate, and optional three-action guidance during ordinary running. No new mode, tutorial course, reward, difficulty adjustment, route generation, mission target, or animation change. `RunnerConfig`, `RunnerTrack`, `RunnerMissions`, `Progression`, character/render files, race `TutorialManager`, and `project.godot` need no intended edits.

## Observed implementation seams

- `scripts/runner/runner_touch.gd:95–125`: dominant-axis horizontal swipe changes one lane; swipe up or tap jumps; swipe down slides. Swipe gestures begin within the safe rect, fire once after threshold, and expire after 0.42 seconds; stationary tap release has no duration cutoff. Touch is instantiated only when `SettingsManager.touch_controls_enabled()` is true (`runner_game.gd:262`).
- `scripts/runner/runner_player.gd:215–291`: keyboard/gamepad uses `steer_left`, `steer_right`, `jump`, `slide`. Lanes respond to a fresh press, not continuous hold. Actual default keys: Left/A, Right/D, Up/Space, Down/S/Shift. Slide can be held on keyboard/gamepad; touch slide is timed. Jump cancels a slide; downward input while airborne fast-falls and starts slide on landing. Display current bindings through `SettingsManager.describe_action_binding()`, never baked default labels.
- **Input gate asymmetry:** `slide()` rejects disabled/dead input; `move_lane()` and `jump()` do not. Touch directly invokes these public methods, including before countdown ends. `jump()` can change DEAD back to JUMP. Add the same gate to lane/jump, and discard gestures spanning inactive/active transitions. This is source evidence; no fresh runtime reproduction was run here.
- Successful actions already emit `lane_changed`, `jumped`, `slid`; edge-lane no-ops and repeated airborne jumps emit none. `slid` fires when fast-fall actually lands, not when requested. `_connect_player()` reconnects each retry. Mission consumers already own those signals: observe them without synthesizing, duplicating, or withholding events.
- `runner_game.gd:638` `_enter_running(retry)` is the activation boundary. `restart()` resets and replaces the player synchronously, sets countdown to zero, and immediately re-enters running. Preserve that contract. `_toggle_pause()` cancels touch before pausing. `_on_death()` banks one complete result; existing pause restart/exit does not bank unfinished fish/score. Guidance must not call run-ending/reward methods.
- `controls_menu.gd:20`, `:33`, `:446`, `:589` exposes race verbs, shove/item rows and button/screen-half touch instructions. `settings_menu.gd:1108` also describes race-only sensitivity, tilt, slide-toggle and button-size controls. `Game.mode` initially defaults to QUICK_RACE even in runner-only MVP; mode detection based only on that value would leave main-menu help wrong.
- `SaveManager.default_save()` contains race `tutorial_complete`, not runner guidance. Unknown save fields persist locally, but cloud reconciliation chooses local unknown values; a new guide state needs explicit monotonic merge rules. Existing `gameplay/tutorial_prompts` preference can hide guidance. Do not reuse race completion.

## Proposed exclusive ownership and exact edits

One gameplay writer owns the following candidate together. Coordinator reserves/integrates shared UI/save/harness files and serializes them against Q2/Q3. No overlapping writers in `runner_game.gd`, `runner_hud.gd`, or save code.

1. **`scripts/ui/controls_menu.gd`, `scripts/ui/settings_menu.gd`:** use runner context when `not GameConfig.RACE_VISIBLE_IN_MVP` or `Game.mode == Game.Mode.RUNNER`; retain existing race presentation otherwise. Runner binding rows: Change Lane Left/Right, Jump, Slide, Pause. Keep shared InputMap/remapping storage intact. Touch rows: Swipe left/right; Swipe up or tap; Swipe down; Pause icon. Explain held keyboard slide versus timed swipe, with a short fast-fall hint if space permits. Hide race-only settings in runner context rather than claiming they affect swipes; keep touch enablement and update its explanation. Reword Tutorial Prompts for opening-run guidance. Preserve rebind/reset/conflict/accessibility behavior. No settings redesign.
2. **`scripts/runner/runner_player.gd`, `scripts/runner/runner_touch.gd`:** guard `jump()` and `move_lane()` for disabled input/DEAD like `slide()`; reject/cancel touch tracking when input is inactive. Cancel any gesture at `_enter_running`, death and existing pause/retry boundaries so a countdown touch cannot release into GO. Preserve recognized gesture thresholds, lane timing, held slide and fast-fall semantics.
3. **New `scripts/runner/runner_guidance.gd`:** small testable state/copy helper, not a second game controller. Own lane → jump → slide progression and current binding-aware instructions. One successful current-step signal advances one step; out-of-order actions do not pre-complete later steps. No timers, distance thresholds, automatic moves, XP, fish or mission grants. Guidance plays during the ordinary run and can continue after death/retry.
4. **`scripts/runner/runner_game.gd`:** initialize guidance before first activity at `_enter_running(false)`; connect the real successful signals alongside existing mission consumers, requiring `running`, active input and not dead. Retry keeps persisted next step and starts immediately; reconnect only new player. Hide guidance during pause/loading/results; restore unchanged step on resume. Honor `gameplay/tutorial_prompts` at entry and live settings changes. Refresh binding-derived text after settings/rebind return. Do not replace `_on_death()` or its transaction boundary.
5. **`scripts/ui/runner_hud.gd`:** one compact safe-area guidance card with current action, explicit progress (1/3…3/3), brief action-confirmed feedback and a clearly labeled Skip button. Reuse existing HUD style; keep hazard view, avalanche meter, pause and mission rows readable. Informational portions ignore input. Skip owns/consumes its complete touch/emulated mouse stream so it cannot also jump, including release after the card hides (follow existing `RunnerHUD.PauseButton` ownership pattern). Reduced motion gets static feedback. Keep existing countdown objective “Stay ahead of the avalanche.” After guidance, use first unfinished existing mission row as next objective; preserve its numeric progress and “Across runs” scope. No invented early reward.
6. **`scripts/save/save_manager.gd`, `scripts/save/cloud_save_reconciler.gd`:** add distinct `runner_guidance` state, e.g. `{started: false, step: 0, skipped: false}`, with sanitized step 0–3; step 3 means completed. New profile starts once; pre-existing runner activity (`stats.runner_distance_total`/`runner_best_distance` or `runner_high_score`) with no started guide must not auto-enroll a returning player. Persist started state before ordinary activity; checkpoint actual step/Skip using existing dirty/save APIs, without reward writes. Skip/completion survive restart/reload; incomplete guidance resumes next step. Preference off hides/suspends, does not falsely mark complete or skipped. Explicitly merge `started`/`skipped` with OR and step with max; extend reconciliation coverage checks so cloud adoption cannot regress terminal or partial state. Do not modify race `tutorial_complete`, wallet, entitlement or mission-board merge policies.
7. **Tests:** add `tests/runner_guidance_test.gd` and matching `.tscn`; register one `runner_guidance` case in `run_tests.sh`. Extend `tests/runner_platform_tests.gd` for real dispatch/gating/Skip touch ownership; `tests/runner_retry_hud_test.gd` for immediate retry and prompt continuity; `tests/cloud_save_reconcile_test.gd` for monotonic guide merge; `tests/utility_frontend_test.gd` for truthful runner rows/settings and rebind labels. Existing `runner_slide_test.gd`, `runner_end_save_test.gd`, progression and pacing cases remain regression gates, not relaxed expectations.

## Acceptance cases

1. Fresh save, touch and keyboard: correct current instructions; lane/jump/slide confirmed only by successful actions. Edge no-op, duplicate jump/slide refresh, disabled input, countdown and dead player cannot falsely advance guide or mission counters. Held keyboard slide, swipe timer and fast-fall remain correct.
2. Skip at each step persists, grants nothing, consumes its own gesture, and does not resume after retry/reload. Completed guide never auto-replays. Interrupted guide resumes next step; a returning pre-feature save sees no onboarding. Race tutorial flag is unchanged.
3. Pause/settings/rebind/resume preserves state and displays current binding. Touch begun before pause/countdown/death cannot fire afterward. Skip/Resume button touches cannot become gameplay. Inactive preference hides prompts and can reveal the same pending step when re-enabled.
4. Natural death/repeated death, result retry, pause restart, base-camp exit and reload retain their existing reward/save contracts. Retry enters running within its existing synchronous callback; guide adds no modal or countdown. Fish/XP/score/mission totals match equivalent actions without guidance. Cloud merge in both directions cannot regress step/completion/skip or alter balances.
5. Desktop and mobile safe-area layouts show actionable help and unobscured hazards. Existing mission targets 8,000m/300 fish/40 jumps, 1,800m biome length and approved gait remain unchanged. Human first-session validation stays explicitly pending.

## Exact local verification commands

Run from the selected checkout. These are proposed commands, **not passes from this brief**. `run_tests.sh` builds an isolated temporary project/user directory and cleans it on exit; do not run save-mutating scenes directly against the real project identity. Its filter is a substring, not a regex or list. Each invocation imports once, so run serially and coordinate with any export/import owner.

```sh
cd /Users/ninja/.codex/worktrees/shop-local-purchases/waddle-wars
./run_tests.sh runner_guidance
./run_tests.sh runner_platform_tests
./run_tests.sh runner_retry_hud
./run_tests.sh runner_slide
./run_tests.sh runner_end_save
./run_tests.sh runner_progression
./run_tests.sh runner_pacing_calibration
./run_tests.sh cloud_save_reconcile
./run_tests.sh utility_frontend_test
```

Use the new case first, rerun affected focused cases after corrections, then one final `./run_tests.sh` after all candidate changes freeze to avoid repeated imports for a settled candidate. Retain exact case/pass/skip counts and evidence path emitted under `qa_shots/tests/`. Focused passes do not satisfy a later mandatory pre-push gate; inspect applicable workflows at that time. No push or remote CI is part of this handoff.

Coordinator owns visual execution. Reuse this user turn's immutable start snapshot if already taken; otherwise take it **before any visible runtime edit** with the accepted base. Example if no start exists:

```sh
python3 tools/qa/gallery_iteration.py start \
  --dir qa_shots/first-ten-minutes-20261019 \
  --base qa_shots/android-web-hotfix-parity-20261017/gallery/manifest.json \
  --label first-ten-minutes-20261019
```

Only after the entire turn's candidate edits and checks finish, run `python3 tools/qa/gallery_iteration.py plan --dir qa_shots/first-ten-minutes-20261019` (or the already assigned directory). Follow its complete desktop/mobile matrix, then documented review/explicit acceptance/build/delivery-delta sequence. New unclassified runtime dependency means conservative full-catalogue fallback until the coordinator supplies an evidenced mapping. Do not omit the new guidance UI merely because existing catalogue routes were authored before it; add bounded capture state coverage for pending/confirmed/skip/next objective. No intermediate screenshots or export undertaken by this assignment.

## Blockers and cleanup

No source-inspection blocker. Implementation needs coordinator's explicit file reservations; shared cloud-save code may overlap Q3. Proposed new guide file also needs honest final gallery dependency/capture treatment. Human study, physical-device behavior/performance and owner motion approval remain outside this brief and cannot be inferred from local tests.

Only this Markdown file was created. No runtime/test/config files edited; no engine, imports, builds, test execution, browser, capture, automation, network, Git mutation, media cleanup or temporary process started. No cleanup outstanding.
