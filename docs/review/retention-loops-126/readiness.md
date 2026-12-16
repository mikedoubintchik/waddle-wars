# Retention & Viral Loops Readiness Packet — Unified 1.2.6 (Web 1.2.6 / Native 1.2.6 Build 59)

Status: **Locally verified; staged pending release sign-off** (no App Store, Google Play, or live web deployment performed).

---

## 1. Delivered Changes

### A. One-Tap Daily Trail & Post-Run Share Card (`Share Run`)
- **Post-run UI (`scripts/ui/runner_hud.gd`)**: Added `ResultsShareButton` (`SHARE RUN`) inside the post-run recap card (`ResultsRunRecap`), passing desktop and mobile layout geometry constraints (`runner_results_rows`: `78/78`, `runner_end_fidelity`: `223/223`, `runner_feedback_hud`: `531/531`).
- **Share Card Formatting & Web Dispatch (`scripts/network/share_manager.gd`)**:
  - `ShareManager.compose_daily_trail_card(distance_m, fish, streak_day)` generates:
    `🐧 Waddle Wars Daily Trail — <distance>m · <fish> 🐟 — Streak Day <N>\nBeat my score: https://play.waddlewars.io/?utm_source=share&utm_medium=daily_trail`
    (Omits `— Streak Day <N>` cleanly when streak day is `0`.)
  - `ShareManager.compose_runner_share_card(summary)` dispatches Daily Trail runs with `?utm_source=share&utm_medium=daily_trail` and endless Waddle Run results with `?utm_source=share&utm_medium=runner`.
  - Web clipboard path writes via `navigator.clipboard.writeText` with a `document.execCommand("copy")` + `DisplayServer.clipboard_set` fallback and shows a `"Copied!"` confirmation toast (`Method.CLIPBOARD`), while mobile Web with `navigator.share` invokes the browser share sheet.
- **Native Share Sheets**:
  - **iOS (`native/ios/WaddleStoreKit/WWMeasurementDialog.swift`, `waddle_storekit.mm`)**: `WWShareBridge.present(from:text:)` presents `UIActivityViewController` on the main actor (with centered popover anchor on iPad) via `WaddleStoreKit.share_text`. Zero IDFA/ATT changes.
  - **Android (`native/android/WaddlePlatform/.../WaddlePlatform.kt`)**: `WaddlePlatform.shareText(text)` launches `Intent(Intent.ACTION_SEND)` chooser on the UI thread.
- **Allowlist-Conformant Funnel Analytics (`scripts/utilities/telemetry.gd`)**:
  - `Telemetry.share_clicked(mode_id, placement, is_daily)` records `cta_click` with `{placement: "results", destination: "other", medium: "social", mode: "runner"}` (no unallowlisted `campaign`, no personal strings), verified `true` directly against `web-host/src/analytics.js` `validateEvent`.

### B. Earlier Optional Penguin Club Updates Prompt
- **`scripts/utilities/newsletter_prompt_policy.gd` & `scripts/runner/runner_game.gd`**:
  - Reduced `NewsletterPromptPolicy.MIN_COMPLETED_RUNS` from `6` to `2`.
  - Updated `NewsletterPromptPolicy.should_offer(...)` to trigger on a player's **first personal best** (`runs_finished >= 1 and is_new_best`) OR **2nd completed run** (`runs_finished >= 2`).
  - Remains strictly optional, unchecked by default, non-blocking, suppressed on Daily Trail runs and review-prompt turns, and permanently suppressed after `"dismissed"` or `"subscribed_pending"`.
- **Settings Account Placement (`scripts/ui/settings_premium.gd`)**:
  - Positioned `NewsletterSignupCard` and `StreakReminderCard` cleanly below support links inside Account (`online`), preserving first-view visibility of identity, privacy disclosure, and support (`settings_tabs_reference`: `1497/1497`).

### C. Opt-In Local Daily Play Streak Reminders (iOS & Android)
- **Native iOS (`native/ios/WaddleStoreKit/`)**:
  - Added `UserNotifications.framework` to `WaddleStoreKit.gdip` (no `aps-environment`, no remote push, no Info.plist tracking keys).
  - Added `WWStreakReminderPolicy` + `WWStreakReminderBridge` (`UNUserNotificationCenter`) scheduling local `UNCalendarNotificationTrigger` reminders at `20:00` local time (`waddlewars.daily_streak_reminder` + optional +1 day follow-up), skipping today when `skipToday == true` (player already completed a run today), plus `notification_permission_status`, `request_notification_permission`, `cancel_streak_reminder`, and `notification_permission_updated` signal.
- **Native Android (`native/android/WaddlePlatform/`)**:
  - Added `StreakReminderScheduler` and `StreakReminderReceiver` (`Notification.Builder` + `NotificationChannel("waddle_streak_reminders")`, `AlarmManager.setAndAllowWhileIdle` — no `SCHEDULE_EXACT_ALARM` / `USE_EXACT_ALARM`).
  - Added `POST_NOTIFICATIONS` (runtime API 33+ request via `Activity.requestPermissions` + `onMainRequestPermissionsResult`) and `RECEIVE_BOOT_COMPLETED` / `MY_PACKAGE_REPLACED` receiver in `AndroidManifest.xml` to re-arm enabled local reminders cleanly after reboot or app update without over-notifying on a day already played.
- **GDScript Policy, Privacy Guard & UI (`scripts/utilities/streak_reminder_policy.gd`, `scripts/ui/streak_reminder_prompt.gd`, `scripts/ui/settings_premium.gd`, `scripts/save/settings_manager.gd`, `scripts/ui/main_menu_premium.gd`, `scripts/runner/runner_game.gd`)**:
  - **First-launch privacy guard**: Notification permission is **never** requested on first launch (`sessions == 1`) or passively at startup. OS permission is requested only when the player explicitly taps `REMIND ME` on a session >= 2 post-run / Daily Streak prompt (`StreakReminderPrompt`) or explicitly toggles **Daily Streak Reminders** ON in Settings -> Account.
  - Web and desktop platforms return `is_supported() == false` and gracefully no-op native permission/scheduler APIs while saving user toggle preferences cleanly.
  - Completing a run while opted in refreshes the schedule (`skipToday = true`) so players who already played today are reminded tomorrow before midnight instead of later the same night.

---

## 2. Staged Release Notes

### Web 1.2.6
- **One-Tap Share Run Card**: Share your Daily Trail distance, fish haul, streak day, and trackable challenge link straight from the post-run recap with instant clipboard copy confirmation (`Copied!`).
- **Earlier Optional Penguin Club Signup**: Players can optionally subscribe to Penguin Club updates after their first personal best or 2nd completed run (always dismissible and never blocking play).
- **Settings Layout Polish**: Keeps Support and Privacy clearly visible up front in Account settings alongside Penguin Club and Streak Preferences.

### iOS & Android 1.2.6 (Build 59)
- **Native Share Run Sheet**: Added one-tap `Share Run` button on post-run and Daily Trail summaries using the native iOS share sheet (`UIActivityViewController`) and Android share chooser (`Intent.ACTION_SEND`).
- **Opt-In Local Play Streak Reminders**: Choose whether to receive an on-device evening reminder before midnight if your daily streak is still waiting—manageable anytime in Settings -> Account. Permission is never requested on first launch.
- **Earlier Optional Penguin Club Prompt**: Optional newsletter opt-in now appears after your first personal best or 2nd completed run (still unchecked, dismissible, and one-time).

---

## 3. Store Privacy & Data Safety Delta Checklist (1.2.6 Build 59)

### Apple App Store Privacy Nutrition Label Delta
- **Delta**: **No new data types collected, linked to user identity, or used for tracking.**
- **Local Notifications (`UNUserNotificationCenter`)**: Uses purely local on-device scheduling (`UserNotifications.framework`). No APNs device token is requested or transmitted to any server (`aps-environment` remains absent).
- **ATT / IDFA**: Zero changes to App Tracking Transparency (`NSUserTrackingUsageDescription`), Tenjin SDK gating, or device ad tracking rules.
- **Share Sheet (`UIActivityViewController`)**: User-initiated OS share sheet only; shared text is generated locally and never transmitted to backend services unless the player completes a system share action in an app they pick.
- **Share Telemetry**: Uses existing anonymous `cta_click` schema (`placement: "results"`, `destination: "other"`, `medium: "social"`, `mode: "runner"`) with no PII, emails, or account IDs.

### Google Play Data Safety & Permissions Delta
- **Data Safety Delta**: **Zero new off-device data collection or third-party data sharing.** Local notification settings and scheduled timestamps remain strictly on-device in app-private `SharedPreferences` (`waddle_streak_reminder`).
- **Android Manifest Permissions Delta (`native/android/WaddlePlatform/src/main/AndroidManifest.xml`)**:
  - `android.permission.POST_NOTIFICATIONS`: Requested at runtime on Android 13+ (API 33+) **only** after explicit player opt-in (Settings toggle or session >= 2 Streak Reminder prompt). Never requested on first launch.
  - `android.permission.RECEIVE_BOOT_COMPLETED`: Used exclusively by `StreakReminderReceiver` (`android:exported="false"`) to re-register an already opted-in inexact local alarm across reboot/update.
  - `SCHEDULE_EXACT_ALARM` / `USE_EXACT_ALARM`: **Not used** (uses inexact `AlarmManager.setAndAllowWhileIdle`). Play Console Alarms & Reminders exact-alarm declaration is **not** required.

---

## 4. Verification Receipts (Observed Locally After Final Edits)

### Official Godot Isolated Suite (`./run_tests.sh`, 22 Selected Suites)
Command:
`WW_TEST_IMPORT_TIMEOUT=1800 ./run_tests.sh play_streak_and_newsletter runner_results_rows runner_end_fidelity runner_feedback_hud telemetry settings_tabs_reference settings_account_reference runner_daily_challenge unit_tests mobile_install_attribution runner_one_more_run one_more_run_bridge chrome_reference_bridge runner_progression runner_repeat_play runner_repeat_play_ui runner_repeat_menu runner_retry_hud runner_guidance_hud runner_feedback leaderboard_post_action feedback_form`

Outcome: **`RESULT: ALL PASSED` (`0` failures, exit `0`, 14m1s)**:
- `play_streak_and_newsletter`: `101/101 passed` (Daily Trail share card formatting & UTM link, earlier newsletter triggers at 1st PB / 2nd run, session-1 permission guard, session >= 2 prompt UI, iOS/Android scheduler/cancel mocks, Web/desktop no-op, Settings toggle)
- `runner_results_rows`: `78 passed, 0 failed` (Share Run mounted, enclosed in `ResultsRunRecap`, signal connected across phone & desktop sizes)
- `runner_end_fidelity`: `223 passed, 0 failed` (all portrait/desktop/rotated results layouts fit within bounds)
- `runner_feedback_hud`: `531 passed, 0 failed` (all desktop and simulated iPhone safe-area portrait layouts pass without unexpected scrollbars)
- `settings_tabs_reference`: `1497/1497 passed`
- `settings_account_reference`: `682/682 passed`
- `telemetry`: `72 checks, 0 failures` (includes schema-conformant `share_clicked` `cta_click` payload assertions)
- `runner_daily_challenge`: `73 checks, 0 failures`
- `unit_tests`: `129 passed, 0 failed, 0 skipped` (includes `SettingsManager.default_settings()` `"engagement"` schema check)
- `feedback_form`: `316 passed, 0 failed`
- `leaderboard_post_action`: `219 passed, 0 failed`
- `runner_guidance_hud`: `320 passed, 0 failed`
- `runner_feedback`: `44 passed, 0 failed`
- `chrome_reference_bridge`: `608 passed, 0 failed`
- `runner_progression`: `326 passed, 0 failed`
- `runner_repeat_menu`: `251 passed, 0 failed`
- `runner_retry_hud`: `79 passed, 0 failed`
- `mobile_install_attribution`, `runner_one_more_run`, `one_more_run_bridge`, `runner_repeat_play`, `runner_repeat_play_ui`: `PASS`

Additional direct / unfiltered suite notes:
- `review_prompt_policy_test.tscn` (`godot --headless`): `22/22 passed`.
- An earlier unfiltered `./run_tests.sh` run observed pre-existing failures outside retention/layout edits (`art_review_integrity` unregistered trail sprites, `art_tool_tests` / `test_native_release.py` `scripts/runner/runner_game.gd` SHA guard in `data/art/release_scope.json` which was already mismatched against dirty `main`, `native_offline_mvp`, `utility_frontend_test`, `founder_candidate`, `founder_candidate_browser`, `equipment_art`, `cosmetic_target_ui`, `runner_end_save`, `runner_reference_pose`, `runner_web_probe_collector`, `account_retirement_backend`).

### Native iOS & Android Compilation + Web Analytics Contract
- **iOS Swift & Objective-C++ (`native/ios/WaddleStoreKit/`)**:
  - `swiftc` (`arm64-apple-ios15.0` device SDK, `arm64-apple-ios15.0-simulator`, `x86_64-apple-ios15.0-simulator`) with `-emit-objc-header`: compiled cleanly (`WWShareBridge`, `WWStreakReminderPolicy`, `WWStreakReminderBridge`).
  - `clang++` (`arm64-apple-ios15.0` against generated `WaddleStoreKit-Swift.h` and minimal `/tmp` Godot C++ header shims): compiled `waddle_storekit.mm` cleanly with zero errors/warnings on new bindings (`IOS_OBJCPP_AND_SWIFT_ZERO_WARNING_OK`).
  - `auth_policy_test.swift` + `WWAuthenticationPolicy.swift`: `36 authentication policy checks passed`.
  - `tools/release/test_ios_billing_builder.py`: `19/19 passed`.
- **Android Kotlin (`native/android/WaddlePlatform/`)**:
  - `kotlinc` (`-jvm-target 17` against `android-36/android.jar`, Godot 4.7.1 `classes.jar` from `android_source.zip`, and `/tmp` Play Review interface shim since Maven `.aar` cache was not present offline): compiled `WaddlePlatform.kt`, `StreakReminderScheduler.kt`, and `StreakReminderReceiver.kt` cleanly (`ANDROID_KOTLIN_ALL_OK`).
  - `StreakReminderScheduler.computeNextTriggerMillis` JVM unit test: `4/4` trigger/clamping checks passed (`ANDROID_REMINDER_SCHEDULER_UNIT_4_OF_4_OK`).
  - Manifest/GDIP policy check: confirmed `POST_NOTIFICATIONS` + `RECEIVE_BOOT_COMPLETED`, absence of `SCHEDULE_EXACT_ALARM` / `USE_EXACT_ALARM`, and `UserNotifications.framework` without `aps-environment` or tracking keys.
- **Web Analytics Allowlist (`web-host/src/analytics.js`)**:
  - Direct Node `validateEvent` check of emitted `share_clicked` `cta_click` payload returned `true`.
  - `node --test tools/tests/web_analytics.test.mjs`: `31/31 passed`.

---

## 5. Pre-Release Handoff Notes Before Store / Web Publish
1. Rebuild native plugin binaries before exporting signed release builds:
   - Rebuild `WaddleStoreKit` `.a` archives + `waddle_build_receipt.json` using `tools/release/build_ios_billing.py` against pinned Godot `4.7.1` headers (`install_ios_billing.py`), since `WWMeasurementDialog.swift`, `waddle_storekit.h`, `waddle_storekit.mm`, and `WaddleStoreKit.gdip` were updated.
   - Rebuild `addons/WaddlePlatform/bin/{debug,release}/WaddlePlatform-*.aar` via Gradle from `native/android/WaddlePlatform/`.
2. Reseal `data/art/release_scope.json` (guarded `scripts/runner/runner_game.gd` SHA256) and `tools/release/native_release.py` policy/art checks alongside the web/marketing threads prior to candidate export.
3. Device smoke test on iOS & Android (`1.2.6 (59)`): verify **no notification permission dialog appears on first launch**, confirm permission prompt triggers only on explicit opt-in (`REMIND ME` on session >= 2 or Settings toggle), verify `Share Run` opens OS share sheet, and confirm scheduled local notification fires on-device without remote push entitlement.
