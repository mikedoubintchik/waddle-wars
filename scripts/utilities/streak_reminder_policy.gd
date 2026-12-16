class_name StreakReminderPolicy
extends RefCounted
## Opt-in device-local daily play streak reminders (iOS & Android only).
## Uses on-device notification schedulers only; Web and desktop gracefully no-op.
## Permission is NEVER requested on launch: only after explicit player opt-in
## from Settings or a session >= 2 post-run / Daily Streak prompt.

const DailyTrail = preload("res://scripts/runner/runner_daily_challenge.gd")

const SETTING_SECTION := "engagement"
const ENABLED_KEY := "streak_reminders"
const STATE_KEY := "streak_reminder_state"
const DEFAULT_HOUR := 20
const DEFAULT_MINUTE := 0
const MIN_PROMPT_SESSIONS := 2

static var _native_override: Object = null
static var _platform_override: String = ""
static var _session_recorded_this_boot := false
static var _connected_native_id: int = 0
static var _applying_internal := false
static var _pending_save_data: Dictionary = {}


static func reset_test_overrides() -> void:
	_native_override = null
	_platform_override = ""
	_session_recorded_this_boot = false
	_connected_native_id = 0
	_applying_internal = false
	_pending_save_data = {}


static func is_supported() -> bool:
	return _platform() in ["ios", "android"]


static func is_enabled() -> bool:
	return bool(SettingsManager.get_setting(SETTING_SECTION, ENABLED_KEY))


static func state() -> Dictionary:
	var raw: Variant = SettingsManager.get_setting(SETTING_SECTION, STATE_KEY)
	var src: Dictionary = raw if raw is Dictionary else {}
	var prompt := String(src.get("prompt_status", ""))
	if prompt not in ["", "accepted", "dismissed"]:
		prompt = ""
	return {
		"sessions": maxi(int(src.get("sessions", 0)), 0),
		"prompt_status": prompt,
		"last_scheduled_day": String(src.get("last_scheduled_day", "")),
	}


static func session_count() -> int:
	return int(state().get("sessions", 0))


static func prompt_status() -> String:
	return String(state().get("prompt_status", ""))


## Called once per app launch from the front menu (never asks notification permission).
static func note_session_started(force_in_tests: bool = false, save_data: Dictionary = {}) -> int:
	if GameConfig.is_headless() and not force_in_tests:
		return session_count()
	if _session_recorded_this_boot and not force_in_tests:
		return session_count()
	_session_recorded_this_boot = true
	var next := state()
	next["sessions"] = int(next.get("sessions", 0)) + 1
	SettingsManager.set_setting(SETTING_SECTION, STATE_KEY, next)
	if is_supported() and is_enabled() and permission_status() == "authorized":
		sync_schedule(save_data)
	return int(next["sessions"])


static func can_request_permission(sessions: int, user_initiated: bool) -> bool:
	if not is_supported():
		return false
	return user_initiated or sessions >= MIN_PROMPT_SESSIONS


static func should_offer_prompt(sessions: int, current_prompt_status: String, enabled: bool,
		review_requested: bool, newsletter_offered: bool,
		streak_current: int = 0, runs_finished: int = 0) -> bool:
	if not is_supported():
		return false
	if enabled or not current_prompt_status.is_empty():
		return false
	if review_requested or newsletter_offered:
		return false
	if sessions < MIN_PROMPT_SESSIONS:
		return false
	return runs_finished >= 1 or streak_current >= 1


static func dismiss_prompt() -> void:
	var next := state()
	if String(next.get("prompt_status", "")).is_empty():
		next["prompt_status"] = "dismissed"
		SettingsManager.set_setting(SETTING_SECTION, STATE_KEY, next)


static func permission_status() -> String:
	if not is_supported():
		return "unsupported"
	var native := _native()
	if native == null:
		return "unsupported"
	var method := "notification_permission_status" if _platform() == "ios" else "notificationPermissionStatus"
	if not native.has_method(method):
		return "unsupported"
	var status := String(native.call(method))
	return status if status in ["authorized", "denied", "not_determined"] else "unsupported"


static func compute_reminder_plan(save_data: Dictionary, today_day: String = "") -> Dictionary:
	var day := today_day if not today_day.is_empty() else DailyTrail.local_day()
	var summary := DailyTrail.play_streak_summary(save_data, day)
	var current := int(summary.get("current", 0))
	var played_today := bool(summary.get("played_today", false))
	var title := "Keep your Day %d streak alive!" % current if current > 0 else "Daily Trail awaits!"
	var body := "One quick waddle before midnight takes your streak to Day %d." % (current + 1) \
		if current > 0 else "Jump into Waddle Wars before midnight to start your Daily Streak!"
	return {
		"hour": DEFAULT_HOUR,
		"minute": DEFAULT_MINUTE,
		"skip_today": played_today,
		"title": title,
		"body": body,
		"streak_current": current,
		"day": day,
	}


static func opt_in_from_prompt(save_data: Dictionary = {}) -> String:
	return apply_user_toggle(true, save_data)


## Applies explicit player opt-in/opt-out from Settings or Streak Prompt.
## Returns: "scheduled" | "awaiting_permission" | "denied" | "disabled" | "unsupported_saved".
static func apply_user_toggle(enabled: bool, save_data: Dictionary = {}) -> String:
	if _applying_internal:
		return "disabled"
	_applying_internal = true
	SettingsManager.set_setting(SETTING_SECTION, ENABLED_KEY, enabled)
	var next := state()
	if not enabled:
		if String(next.get("prompt_status", "")).is_empty():
			next["prompt_status"] = "dismissed"
			SettingsManager.set_setting(SETTING_SECTION, STATE_KEY, next)
		cancel()
		_applying_internal = false
		return "disabled"

	next["prompt_status"] = "accepted"
	SettingsManager.set_setting(SETTING_SECTION, STATE_KEY, next)
	if not is_supported():
		_applying_internal = false
		return "unsupported_saved"

	var native := _native()
	if native == null:
		_applying_internal = false
		return "unsupported_saved"
	_ensure_signal_connected(native)
	var status := permission_status()
	if status == "authorized":
		sync_schedule(save_data)
		_applying_internal = false
		return "scheduled"
	if status == "denied":
		SettingsManager.set_setting(SETTING_SECTION, ENABLED_KEY, false)
		_pending_save_data = {}
		_applying_internal = false
		return "denied"

	_pending_save_data = save_data.duplicate()
	var req_method := "request_notification_permission" if _platform() == "ios" else "requestNotificationPermission"
	_applying_internal = false
	if native.has_method(req_method):
		native.call(req_method)
	return "scheduled" if permission_status() == "authorized" and is_enabled() else "awaiting_permission"


static func sync_schedule(save_data: Dictionary = {}) -> bool:
	if not is_supported() or not is_enabled():
		return false
	if permission_status() != "authorized":
		return false
	var native := _native()
	if native == null:
		return false
	var effective_save := save_data if not save_data.is_empty() else SaveManager.data
	var plan := compute_reminder_plan(effective_save)
	var method := "schedule_streak_reminder" if _platform() == "ios" else "scheduleStreakReminder"
	if not native.has_method(method):
		return false
	var ok := bool(native.call(
		method,
		int(plan["hour"]),
		int(plan["minute"]),
		bool(plan["skip_today"]),
		String(plan["title"]),
		String(plan["body"])
	))
	if ok:
		var next := state()
		next["last_scheduled_day"] = String(plan["day"])
		SettingsManager.set_setting(SETTING_SECTION, STATE_KEY, next)
	return ok


static func refresh_if_enabled(save_data: Dictionary = {}) -> bool:
	if not is_enabled():
		return false
	return sync_schedule(save_data)


static func cancel() -> void:
	if not is_supported():
		return
	var native := _native()
	if native == null:
		return
	var method := "cancel_streak_reminder" if _platform() == "ios" else "cancelStreakReminder"
	if native.has_method(method):
		native.call(method)


static func status_caption() -> String:
	if not is_supported():
		return "Mobile only · Local daily reminders run on iOS and Android."
	var status := permission_status()
	if status == "denied":
		return "Blocked in device Settings · Enable notifications there to receive reminders."
	if is_enabled():
		if status == "authorized":
			return "On · Daily reminder before midnight (8:00 PM local)."
		return "Waiting for device notification permission."
	return "Off · Optional on-device reminder at 8:00 PM if you have not played yet."


static func _platform() -> String:
	if not _platform_override.is_empty():
		return _platform_override
	if OS.has_feature("ios"):
		return "ios"
	if OS.has_feature("android"):
		return "android"
	if OS.has_feature("web"):
		return "web"
	return "desktop"


static func _native() -> Object:
	if _native_override != null:
		return _native_override
	var plat := _platform()
	if plat == "ios" and Engine.has_singleton("WaddleStoreKit"):
		return Engine.get_singleton("WaddleStoreKit")
	if plat == "android" and Engine.has_singleton("WaddlePlatform"):
		return Engine.get_singleton("WaddlePlatform")
	return null


static func _ensure_signal_connected(native: Object) -> void:
	var instance_id := native.get_instance_id()
	if _connected_native_id == instance_id:
		return
	if native.has_signal("notification_permission_updated"):
		var cb: Callable = _on_permission_updated
		if not native.is_connected("notification_permission_updated", cb):
			native.connect("notification_permission_updated", cb)
		_connected_native_id = instance_id


static func _on_permission_updated(status: String) -> void:
	if _applying_internal:
		return
	var target_save := _pending_save_data if not _pending_save_data.is_empty() else SaveManager.data
	_pending_save_data = {}
	if status == "authorized":
		if is_enabled():
			sync_schedule(target_save)
	elif status == "denied":
		_applying_internal = true
		SettingsManager.set_setting(SETTING_SECTION, ENABLED_KEY, false)
		_applying_internal = false
