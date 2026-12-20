extends Node
## Verifies Daily Play Streak, milestone trail unlocks, CloudSaveReconciler signature
## compatibility, NewsletterClient / NewsletterPromptPolicy, and UI integration.

const DailyTrail := preload("res://scripts/runner/runner_daily_challenge.gd")
const Reconciler := preload("res://scripts/save/cloud_save_reconciler.gd")
const FeedbackFormScript := preload("res://scripts/ui/feedback_form.gd")
const SettingsPremiumScript := preload("res://scripts/ui/settings_premium.gd")
const MainMenuScript := preload("res://scripts/ui/main_menu_premium.gd")
const NewsletterTransport := preload("res://scripts/network/newsletter_client.gd")
const NewsletterPolicy := preload("res://scripts/utilities/newsletter_prompt_policy.gd")
const NewsletterUI := preload("res://scripts/ui/newsletter_signup.gd")
const ShareCard := preload("res://scripts/network/share_manager.gd")
const ReminderPolicy := preload("res://scripts/utilities/streak_reminder_policy.gd")
const ReminderPromptUI := preload("res://scripts/ui/streak_reminder_prompt.gd")


class NativeReminderMock:
	extends Node
	signal notification_permission_updated(status: String)
	var status: String = "not_determined"
	var request_count: int = 0
	var schedule_calls: Array[Dictionary] = []
	var cancel_count: int = 0

	func notification_permission_status() -> String:
		return status

	func notificationPermissionStatus() -> String:
		return status

	func request_notification_permission() -> bool:
		request_count += 1
		return true

	func requestNotificationPermission() -> bool:
		request_count += 1
		return true

	func schedule_streak_reminder(hour: int, minute: int, skip_today: bool, title: String, body: String) -> bool:
		schedule_calls.append({
			"platform": "ios", "hour": hour, "minute": minute,
			"skip_today": skip_today, "title": title, "body": body,
		})
		return true

	func scheduleStreakReminder(hour: int, minute: int, skip_today: bool, title: String, body: String) -> bool:
		schedule_calls.append({
			"platform": "android", "hour": hour, "minute": minute,
			"skip_today": skip_today, "title": title, "body": body,
		})
		return true

	func cancel_streak_reminder() -> void:
		cancel_count += 1

	func cancelStreakReminder() -> void:
		cancel_count += 1

var _checks := 0
var _failures := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	LeaderboardClient.set_process(false)
	var original_window_size := get_window().size
	var original_touch := GameConfig.force_touch
	get_window().size = Vector2i(1600, 900)
	GameConfig.force_touch = false
	SaveManager.reset_all()
	SettingsManager.set_setting("online", "newsletter_status", "")
	SettingsManager.set_setting("engagement", "streak_reminders", false)
	SettingsManager.set_setting("engagement", "streak_reminder_state", {})
	ReminderPolicy.reset_test_overrides()

	_test_play_streak_progression_and_guards()
	_test_milestone_trail_gating()
	_test_reconciler_compatibility()
	_test_newsletter_client_and_policy()
	_test_share_card_formatting_and_dispatch()
	await _test_streak_reminder_gating_and_prompt()
	await _test_ui_integrations()

	LayoutProfile.forced_insets = Vector4.ZERO
	GameConfig.force_touch = original_touch
	get_window().size = original_window_size
	SaveManager.reset_all()
	SettingsManager.set_setting("online", "newsletter_status", "")
	SettingsManager.set_setting("engagement", "streak_reminders", false)
	SettingsManager.set_setting("engagement", "streak_reminder_state", {})
	ReminderPolicy.reset_test_overrides()
	print("[play-streak-newsletter] DONE: %d/%d passed" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures else 0)


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		push_error("[play-streak-newsletter] FAIL " + label)


func _test_play_streak_progression_and_guards() -> void:
	var save: Dictionary = SaveManager.default_save()
	var s0 := DailyTrail.play_streak_summary(save, "2026-12-01")
	_check(int(s0.current) == 0 and int(s0.next_day) == 1 and int(s0.today_reward_fish) == 25,
		"fresh save shows Day 1 (+25 fish) available")
	_check(not bool(s0.played_today) and not bool(s0.clock_blocked),
		"fresh save is neither played_today nor clock_blocked")

	var expected_daily := [25, 40, 60, 80, 100, 125, 150, 150]
	for idx in range(expected_daily.size()):
		var day := "2026-12-%02d" % (idx + 1)
		var res := DailyTrail.record_play_streak(save, day)
		_check(bool(res.awarded) and int(res.current) == idx + 1 and int(res.daily_fish) == expected_daily[idx],
			"day %d awards %d daily fish" % [idx + 1, expected_daily[idx]])
		_check(String(res.reward_id) == "play_streak:%s" % day, "unique daily reward id")
		if idx + 1 == 7:
			_check(int(res.milestone_fish) == 200 and (res.milestones_unlocked as Array).size() == 1,
				"day 7 unlocks 200 bonus fish milestone")
		else:
			_check(int(res.milestone_fish) == 0, "non-milestone day awards 0 milestone fish")
		save[DailyTrail.PLAY_STREAK_SAVE_KEY] = res.state

	# Same-day anti-replay
	var replay := DailyTrail.record_play_streak(save, "2026-12-08")
	_check(not bool(replay.awarded) and not bool(replay.clock_blocked) and int(replay.current) == 8 and int(replay.daily_fish) == 0,
		"same-day replay awards zero fish and keeps current streak")

	# Backward clock jump does not reward or destroy streak
	var back := DailyTrail.record_play_streak(save, "2026-12-06")
	_check(not bool(back.awarded) and bool(back.clock_blocked) and int(back.current) == 8,
		"backward device clock jump is ignored without breaking streak")

	# Advance to Day 14 -> unlocks Frost Comet Trail + 350 fish
	for day_num in range(9, 15):
		var step := DailyTrail.record_play_streak(save, "2026-12-%02d" % day_num)
		save[DailyTrail.PLAY_STREAK_SAVE_KEY] = step.state
		if day_num == 14:
			var unlocked: Array = step.milestones_unlocked
			_check(int(step.current) == 14 and int(step.milestone_fish) == 350 and unlocked.size() == 1
					and String(unlocked[0].get("cosmetic_id", "")) == "trail_frost_comet",
				"day 14 unlocks trail_frost_comet and +350 milestone fish")

	# Advance to Day 30 -> unlocks Starlight Crown Trail (trail_royal_aurora) + 600 fish
	for day_num in range(15, 31):
		var step := DailyTrail.record_play_streak(save, "2026-12-%02d" % day_num)
		save[DailyTrail.PLAY_STREAK_SAVE_KEY] = step.state
		if day_num == 30:
			var unlocked: Array = step.milestones_unlocked
			_check(int(step.current) == 30 and int(step.milestone_fish) == 600 and unlocked.size() == 1
					and String(unlocked[0].get("cosmetic_id", "")) == "trail_royal_aurora",
				"day 30 unlocks trail_royal_aurora and +600 milestone fish")

	# Missed day resets current to 1 while retaining best=30 and prior claimed_milestones
	var after_gap := DailyTrail.record_play_streak(save, "2027-01-02")
	_check(bool(after_gap.awarded) and int(after_gap.current) == 1 and int(after_gap.best) == 30
			and int(after_gap.daily_fish) == 25 and int(after_gap.milestone_fish) == 0,
		"gap resets current streak to 1, preserves best=30")

	# Reach Day 7 a second time: milestone already claimed once, never double-granted
	save[DailyTrail.PLAY_STREAK_SAVE_KEY] = after_gap.state
	for day_num in range(3, 9):
		var repeat_step := DailyTrail.record_play_streak(save, "2027-01-%02d" % day_num)
		save[DailyTrail.PLAY_STREAK_SAVE_KEY] = repeat_step.state
		if day_num == 8:
			_check(int(repeat_step.current) == 7 and int(repeat_step.milestone_fish) == 0,
				"day 7 milestone is never re-granted after streak reset")


func _test_milestone_trail_gating() -> void:
	SaveManager.reset_all()
	Progression.add_fish(5000, "streak_test_wallet")
	var frost := CosmeticsDB.get_item("trail_frost_comet")
	var aurora := CosmeticsDB.get_item("trail_royal_aurora")
	_check(String(frost.get("unlock_source", "")) == "streak_milestone" and int(frost.get("streak_days", 0)) == 14,
		"trail_frost_comet metadata marks 14-day streak unlock")
	_check(String(aurora.get("unlock_source", "")) == "streak_milestone" and int(aurora.get("streak_days", 0)) == 30,
		"trail_royal_aurora metadata marks 30-day streak unlock")
	_check(not Progression.is_cosmetic_unlocked("trail_frost_comet"), "frost comet starts locked")
	_check(not Progression.try_unlock_cosmetic("trail_frost_comet"), "shop cannot buy locked 14-day milestone trail")
	var bundle_ids: Array[String] = ["trail_royal_aurora"]
	_check(not Progression.try_unlock_cosmetics(bundle_ids, 0), "shop bundle cannot unlock locked 30-day trail")

	var target := CosmeticTarget.summary()
	var target_id := String(target.get("target_id", ""))
	_check(target_id != "trail_frost_comet" and target_id != "trail_royal_aurora",
		"CosmeticTarget never picks streak_milestone trails as buyable goal")

	_check(Progression.grant_cosmetic_unlock("trail_frost_comet"), "milestone grant unlocks frost comet trail")
	_check(Progression.is_cosmetic_unlocked("trail_frost_comet"), "frost comet persists unlocked")
	_check(not Progression.grant_cosmetic_unlock("trail_frost_comet"), "duplicate milestone grant returns false")


func _test_reconciler_compatibility() -> void:
	var plain := SaveManager.default_save()
	plain["fish_total"] = 100
	var with_streak := plain.duplicate(true)
	with_streak[DailyTrail.PLAY_STREAK_SAVE_KEY] = {
		"current": 14,
		"best": 20,
		"last_day": "2026-12-14",
		"last_rewarded_day": "2026-12-14",
		"claimed_milestones": [7, 14],
		"total_days": 20,
	}
	_check(Reconciler._signature(plain) == Reconciler._signature(with_streak) and Reconciler._signature(with_streak).length() == 64,
		"CloudSaveReconciler._signature ignores runner_play_streak for legacy hash parity")

	var merged := DailyTrail.merge_play_streak(
		{"current": 5, "best": 12, "last_day": "2026-12-05", "last_rewarded_day": "2026-12-05", "claimed_milestones": [7], "total_days": 12},
		{"current": 14, "best": 14, "last_day": "2026-12-14", "last_rewarded_day": "2026-12-14", "claimed_milestones": [14], "total_days": 14}
	)
	_check(int(merged.current) == 14 and int(merged.best) == 14 and String(merged.last_day) == "2026-12-14",
		"merge_play_streak keeps newer last_day current streak and max best")
	_check(7 in merged.claimed_milestones and 14 in merged.claimed_milestones,
		"merge_play_streak unions claimed_milestones")


func _test_newsletter_client_and_policy() -> void:
	_check(not NewsletterTransport.validation_error("", true).is_empty(), "empty email rejected")
	_check(not NewsletterTransport.validation_error("not-an-email", true).is_empty(), "malformed email rejected")
	_check(not NewsletterTransport.validation_error("player@example.com", false).is_empty(), "unchecked consent rejected")
	_check(NewsletterTransport.validation_error("player@example.com", true).is_empty(), "valid email + consent passes")

	var captured := {}
	var results := []
	var client := NewsletterTransport.new()
	add_child(client)
	client.completed.connect(func(ok: bool, msg: String) -> void:
		results.append({"ok": ok, "msg": msg}))
	client.request_override = func(url: String, headers: PackedStringArray, body: String) -> Dictionary:
		captured["url"] = url
		captured["headers"] = headers
		captured["body"] = body
		return {"code": 200, "body": {"ok": true, "message": "Check your inbox to confirm!"}}
	client.submit("  penguin@example.com ", true)
	_check(String(captured.get("url", "")) == NewsletterTransport.ENDPOINT, "posts to subscribe endpoint")
	var parsed_body: Variant = JSON.parse_string(String(captured.get("body", "{}")))
	_check(parsed_body is Dictionary and String(parsed_body.get("email", "")) == "penguin@example.com"
			and parsed_body.get("consent", false) == true
			and String(parsed_body.get("source", "")) in ["ios", "android", "web_app"],
		"payload includes trimmed email, consent=true, platform source")
	var headers: PackedStringArray = captured.get("headers", PackedStringArray())
	_check("Origin: https://play.waddlewars.io" in headers, "non-web native request attaches Origin header")
	_check(results.size() == 1 and bool(results[0].ok) and not client.busy, "200 response emits completed(true)")

	client.request_override = func(_url: String, _headers: PackedStringArray, _body: String) -> Dictionary:
		return {"code": 429, "body": {"error": "rate limit"}}
	client.submit("penguin@example.com", true)
	_check(results.size() == 2 and not bool(results[1].ok) and String(results[1].msg).contains("Too many"),
		"429 emits friendly rate-limit failure")
	client.queue_free()

	SettingsManager.set_setting("online", "newsletter_status", "")
	_check(not NewsletterPolicy.should_offer(0, "", false, false, true),
		"zero completed runs never offers newsletter even with personal best flag")
	_check(not NewsletterPolicy.should_offer(1, "", false, false, false),
		"run 1 without personal best waits until run 2 or first personal best")
	_check(NewsletterPolicy.should_offer(1, "", false, false, true),
		"first personal best on run 1 offers Penguin Club updates right away")
	_check(NewsletterPolicy.should_offer(2, "", false, false, false),
		"2nd completed endless run offers Penguin Club updates when unset")
	_check(not NewsletterPolicy.should_offer(2, "", true, false, true),
		"suppressed on review prompt turn")
	_check(not NewsletterPolicy.should_offer(2, "", false, true, true),
		"suppressed on daily trail run")
	NewsletterPolicy.dismiss()
	_check(NewsletterPolicy.status() == "dismissed"
			and not NewsletterPolicy.should_offer(10, NewsletterPolicy.status(), false, false, true),
		"dismissal persists one-time suppression")
	NewsletterPolicy.mark_joined()
	_check(NewsletterPolicy.status() == "subscribed_pending"
			and not NewsletterPolicy.should_offer(10, NewsletterPolicy.status(), false, false, true),
		"mark_joined persists subscribed_pending and never re-offers")


func _test_share_card_formatting_and_dispatch() -> void:
	var expected_daily := "🐧 Waddle Wars Daily Trail — 1240m · 38 🐟 — Streak Day 5\nBeat my score: https://play.waddlewars.io/?challenge_dist=1240&challenge_mode=daily&challenge_day=2026-12-17&utm_source=share&utm_medium=daily_trail"
	var actual_daily := ShareCard.compose_daily_trail_card(1240.4, 38, 5, "2026-12-17")
	_check(actual_daily == expected_daily, "Daily Trail Wordle-style share card matches deep-link + UTM contract")

	var no_streak_daily := ShareCard.compose_daily_trail_card(450.0, 12, 0, "2026-12-17")
	_check(no_streak_daily == "🐧 Waddle Wars Daily Trail — 450m · 12 🐟\nBeat my score: https://play.waddlewars.io/?challenge_dist=450&challenge_mode=daily&challenge_day=2026-12-17&utm_source=share&utm_medium=daily_trail",
		"Daily Trail share card omits Streak Day clause when streak is 0")

	var zero_daily := ShareCard.compose_daily_trail_card(0.0, 0, 0)
	_check(zero_daily == "🐧 Waddle Wars Daily Trail — 0m · 0 🐟\nBeat my score: https://play.waddlewars.io/?utm_source=share&utm_medium=daily_trail",
		"Daily Trail share card falls back to base UTM URL when distance is 0")

	var daily_summary := {
		"distance": 1200.0, "fish": 44, "score": 3100,
		"run_mode": {"id": "daily", "date": "2026-12-16", "completed": true},
		"play_streak": {"current": 9},
	}
	_check(ShareCard.compose_runner_share_card(daily_summary) ==
			"🐧 Waddle Wars Daily Trail — 1200m · 44 🐟 — Streak Day 9\nBeat my score: https://play.waddlewars.io/?challenge_dist=1200&challenge_mode=daily&challenge_day=2026-12-16&utm_source=share&utm_medium=daily_trail",
		"compose_runner_share_card formats daily summary with deep link cleanly")

	var endless_summary := {
		"distance": 362.8, "fish": 19, "score": 1038,
		"run_mode": {"id": "endless"},
		"play_streak": {"current": 3},
	}
	_check(ShareCard.compose_runner_share_card(endless_summary) ==
			"🐧 Waddle Wars — 1038 pts · 363m · 19 🐟 — Streak Day 3\nBeat my score: https://play.waddlewars.io/?challenge_score=1038&challenge_mode=runner&utm_source=share&utm_medium=runner",
		"compose_runner_share_card formats endless run summary with deep link cleanly")

	var host := Control.new()
	add_child(host)
	var method := ShareCard.share_with_toast(host, expected_daily)
	_check(method == ShareCard.Method.CLIPBOARD, "headless/desktop share_with_toast uses clipboard fallback cleanly")
	host.queue_free()


func _test_streak_reminder_gating_and_prompt() -> void:
	var mock := NativeReminderMock.new()
	add_child(mock)
	var save := SaveManager.default_save()
	var today := DailyTrail.local_day()
	var streak_step := DailyTrail.record_play_streak(save, today)
	save[DailyTrail.PLAY_STREAK_SAVE_KEY] = streak_step.state

	# Web / desktop graceful no-op
	ReminderPolicy.reset_test_overrides()
	ReminderPolicy._platform_override = "web"
	_check(not ReminderPolicy.is_supported()
			and not ReminderPolicy.should_offer_prompt(3, "", false, false, false, 1, 3),
		"Web gracefully suppresses streak reminder prompts")
	_check(ReminderPolicy.apply_user_toggle(true, save) == "unsupported_saved" and mock.request_count == 0,
		"Web Settings toggle saves preference without native permission calls")

	ReminderPolicy._platform_override = "desktop"
	_check(not ReminderPolicy.is_supported() and ReminderPolicy.apply_user_toggle(false, save) == "disabled"
			and mock.cancel_count == 0,
		"Desktop Settings toggle safely no-ops native notification APIs")

	# iOS session 1 guard: NEVER request permission on first launch
	SettingsManager.set_setting("engagement", "streak_reminders", false)
	SettingsManager.set_setting("engagement", "streak_reminder_state", {})
	ReminderPolicy.reset_test_overrides()
	ReminderPolicy._platform_override = "ios"
	ReminderPolicy._native_override = mock
	var s1 := ReminderPolicy.note_session_started(true, save)
	_check(s1 == 1 and mock.request_count == 0 and mock.schedule_calls.is_empty(),
		"Session 1 launch NEVER requests notification permission or schedules unconsented alerts")
	_check(not ReminderPolicy.can_request_permission(s1, false),
		"Passive first launch cannot request notification permission")
	_check(not ReminderPolicy.should_offer_prompt(s1, "", false, false, false, 1, 2),
		"Streak reminder prompt blocked on session 1")

	# Session 2 passive launch still never auto-requests permission
	var s2 := ReminderPolicy.note_session_started(true, save)
	_check(s2 == 2 and mock.request_count == 0,
		"Session 2 passive launch never auto-requests OS notification permission")
	_check(ReminderPolicy.should_offer_prompt(s2, "", false, false, false, 1, 2),
		"Session 2 post-run / Daily Streak becomes eligible when unprompted and no modal collision")
	_check(not ReminderPolicy.should_offer_prompt(s2, "", false, true, false, 1, 2),
		"Streak reminder prompt yields to store review sheet")
	_check(not ReminderPolicy.should_offer_prompt(s2, "", false, false, true, 1, 2),
		"Streak reminder prompt yields to Penguin Club nudge")

	# Dismissing post-run prompt suppresses future offers without touching native permission
	var prompt_vp := SubViewport.new()
	prompt_vp.size = Vector2i(1080, 1920)
	prompt_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(prompt_vp)
	var modal := ReminderPromptUI.open_nudge(prompt_vp, {"play_streak": {"current": 4}})
	await get_tree().process_frame
	var no_btn := modal.find_child("StreakReminderPromptDismiss", true, false) as Button
	_check(no_btn != null, "StreakReminderPrompt mounts NO THANKS button")
	no_btn.pressed.emit()
	await get_tree().process_frame
	_check(ReminderPolicy.prompt_status() == "dismissed" and mock.request_count == 0
			and not ReminderPolicy.should_offer_prompt(5, ReminderPolicy.prompt_status(), false, false, false, 4, 10),
		"Dismissing StreakReminderPrompt persists suppression with zero OS prompt")
	prompt_vp.queue_free()

	# Explicit opt-in triggers OS permission once and schedules next-day pre-midnight reminder when granted
	SettingsManager.set_setting("engagement", "streak_reminder_state", {"sessions": 2, "prompt_status": ""})
	var plan := ReminderPolicy.compute_reminder_plan(save, today)
	_check(int(plan.hour) == 20 and int(plan.minute) == 0 and bool(plan.skip_today) == true
			and int(plan.streak_current) == 1,
		"Played-today streak reminder schedules next-day 8:00 PM pre-midnight window")
	var opt_res := ReminderPolicy.opt_in_from_prompt(save)
	_check(opt_res == "awaiting_permission" and mock.request_count == 1 and mock.schedule_calls.is_empty(),
		"Opt-in asks OS notification permission only on explicit user action")
	mock.status = "authorized"
	mock.emit_signal("notification_permission_updated", "authorized")
	_check(mock.schedule_calls.size() == 1 and String(mock.schedule_calls[0].platform) == "ios"
			and bool(mock.schedule_calls[0].skip_today) == true,
		"Granting OS permission schedules iOS pre-midnight streak reminder")

	# Explicit disable cancels local notifications cleanly
	var off_res := ReminderPolicy.apply_user_toggle(false, save)
	_check(off_res == "disabled" and not ReminderPolicy.is_enabled() and mock.cancel_count == 1,
		"Disabling Streak Reminders cancels pending local notifications")

	# OS denied state prevents toggle remaining falsely active
	mock.status = "denied"
	var denied_res := ReminderPolicy.apply_user_toggle(true, save)
	_check(denied_res == "denied" and not ReminderPolicy.is_enabled(),
		"Denied OS permission leaves toggle off cleanly without false active state")

	# Android camelCase path verification
	ReminderPolicy._platform_override = "android"
	mock.status = "authorized"
	mock.schedule_calls.clear()
	mock.cancel_count = 0
	var android_res := ReminderPolicy.apply_user_toggle(true, save)
	_check(android_res == "scheduled" and mock.schedule_calls.size() == 1
			and String(mock.schedule_calls[0].platform) == "android",
		"Android authorized opt-in schedules local AlarmManager reminder")
	ReminderPolicy.apply_user_toggle(false, save)
	_check(mock.cancel_count == 1, "Android opt-out cancels AlarmManager reminder")

	ReminderPolicy.reset_test_overrides()
	mock.queue_free()


func _test_ui_integrations() -> void:
	SettingsManager.set_setting("online", "newsletter_status", "")
	# 1. NewsletterSignup card & nudge modal
	var card := NewsletterUI.build_card(true, 1.0, false)
	add_child(card)
	await get_tree().process_frame
	var email_input := card.find_child("NewsletterEmailInput", true, false) as LineEdit
	var consent_box := card.find_child("NewsletterConsentCheck", true, false) as CheckBox
	var join_btn := card.find_child("NewsletterJoinButton", true, false) as Button
	var status_lbl := card.find_child("NewsletterStatusLabel", true, false) as Label
	var card_client := card.find_child("NewsletterClient", true, false) as NewsletterTransport
	_check(email_input != null and email_input.text.is_empty(), "email input never prefilled")
	_check(consent_box != null and not consent_box.button_pressed, "consent checkbox defaults unchecked")
	var sent := {"count": 0}
	card_client.request_override = func(_u: String, _h: PackedStringArray, _b: String) -> Dictionary:
		sent["count"] = int(sent["count"]) + 1
		return {"code": 200, "body": {"ok": true, "message": "Confirmation email sent!"}}
	join_btn.pressed.emit()
	_check(int(sent["count"]) == 0 and status_lbl.visible, "clicking Join without email/consent shows validation error without request")
	email_input.text = "player@example.com"
	consent_box.button_pressed = true
	join_btn.pressed.emit()
	_check(int(sent["count"]) == 1 and NewsletterPolicy.status() == "subscribed_pending"
			and join_btn.text == "CONFIRMATION SENT" and join_btn.disabled,
		"valid signup submits, disables button, and records subscribed_pending")
	card.queue_free()

	SettingsManager.set_setting("online", "newsletter_status", "")
	var nudge_vp := SubViewport.new()
	nudge_vp.size = Vector2i(1080, 1920)
	nudge_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(nudge_vp)
	var nudge := NewsletterUI.open_nudge(nudge_vp)
	await get_tree().process_frame
	var nudge_join := nudge.find_child("NewsletterNudgeJoin", true, false) as Button
	var nudge_dismiss := nudge.find_child("NewsletterNudgeDismiss", true, false) as Button
	_check(nudge_join != null and nudge_dismiss != null, "one-time nudge mounts No Thanks and Join actions")
	nudge_join.pressed.emit()
	await get_tree().process_frame
	_check(nudge.find_child("NewsletterSignupCard", true, false) != null, "clicking Join expands inline opt-in form")
	var nudge_close := nudge.find_child("NewsletterNudgeClose", true, false) as Button
	nudge_close.pressed.emit()
	await get_tree().process_frame
	_check(NewsletterPolicy.status() == "dismissed", "closing unjoined nudge persists dismissal")
	nudge_vp.queue_free()

	# 2. Home screen streak badge + ladder popover
	var home_vp := SubViewport.new()
	home_vp.size = Vector2i(1280, 720)
	home_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(home_vp)
	SaveManager.data[DailyTrail.PLAY_STREAK_SAVE_KEY] = {
		"current": 20, "best": 20,
		"last_day": DailyTrail.local_day(), "last_rewarded_day": DailyTrail.local_day(),
		"claimed_milestones": [7, 14], "total_days": 20,
	}
	var menu: Control = MainMenuScript.new()
	home_vp.add_child(menu)
	await get_tree().process_frame
	await get_tree().process_frame
	var streak_btn := menu.find_child("HomeStreakBadge", true, false) as Button
	var streak_flame := menu.find_child("HomeStreakFlame", true, false) as TextureRect
	var streak_count := menu.find_child("HomeStreakCount", true, false) as Label
	_check(streak_btn != null and streak_btn.visible and streak_count != null and streak_count.text == "DAY 20",
		"Home screen displays DAY 20 streak badge")
	_check(streak_flame != null and streak_btn.custom_minimum_size.x >= streak_count.get_combined_minimum_size().x + streak_flame.custom_minimum_size.x,
		"HomeStreakBadge pill encloses flame icon and streak label")
	streak_btn.pressed.emit()
	await get_tree().process_frame
	_check(menu.find_child("HomeStreakPopover", true, false) != null, "clicking HomeStreakBadge opens streak ladder popover")
	home_vp.queue_free()

	# 3. Results card streak row
	var hud_vp := SubViewport.new()
	hud_vp.size = Vector2i(1920, 1080)
	hud_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(hud_vp)
	var hud := RunnerHUD.new()
	hud_vp.add_child(hud)
	hud.setup()
	hud.show_game_over({
		"distance": 420.0,
		"fish": 40,
		"score": 1200,
		"best": 1200,
		"play_streak": {
			"current": 14,
			"best": 14,
			"awarded": true,
			"daily_fish": 150,
			"milestone_fish": 250,
			"total_fish": 400,
			"unlocked_labels": ["Day 14: +250 Fish & Frost Comet Trail"],
			"next_milestone": {"day": 30, "days_remaining": 16, "label": "Starlight Crown Trail"},
		},
	})
	await get_tree().process_frame
	await get_tree().process_frame
	var results_row := hud.find_child("ResultsStreakRow", true, false) as Label
	_check(results_row != null and results_row.visible and results_row.text.contains("DAY 14 STREAK")
			and results_row.text.contains("+400 FISH"),
		"Results card renders streak bonus and milestone reward row")
	hud_vp.queue_free()

	# 4. Settings -> Account mounts Penguin Club newsletter card
	var settings_vp := SubViewport.new()
	settings_vp.size = Vector2i(1280, 720)
	settings_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(settings_vp)
	var settings: Control = SettingsPremiumScript.new()
	settings_vp.add_child(settings)
	await get_tree().process_frame
	settings._active = "online"
	settings._rebuild()
	await get_tree().process_frame
	_check(settings.find_child("NewsletterSignupCard", true, false) != null,
		"Settings screen mounts optional NewsletterSignupCard")
	var reminder_card := settings.find_child("StreakReminderCard", true, false) as Control
	var reminder_toggle := settings.find_child("Settings_engagement_streak_reminders", true, false) as Button
	_check(reminder_card != null and reminder_toggle != null,
		"Settings Account tab mounts Daily Streak Reminders toggle")
	reminder_toggle.button_pressed = true
	_check(bool(SettingsManager.get_setting("engagement", "streak_reminders")),
		"Settings Streak Reminders toggle updates engagement setting")
	reminder_toggle.button_pressed = false
	_check(not bool(SettingsManager.get_setting("engagement", "streak_reminders")),
		"Settings Streak Reminders toggle turns off cleanly")
	settings_vp.queue_free()

	# 5. Feedback Thank You reveals FeedbackNewsletterCard when not yet subscribed
	SettingsManager.set_setting("online", "newsletter_status", "")
	var fb_vp := SubViewport.new()
	fb_vp.size = Vector2i(1280, 720)
	fb_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(fb_vp)
	var form := FeedbackFormScript.new()
	form.open(fb_vp)
	await get_tree().process_frame
	form._completed(true, "Sent! Thank you.")
	await get_tree().process_frame
	var fb_card := form.find_child("FeedbackNewsletterCard", true, false) as Control
	_check(fb_card != null and fb_card.visible, "Feedback Thank You card displays optional newsletter signup")
	fb_vp.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
