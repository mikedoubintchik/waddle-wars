extends Node
## Bounded publisher-required product analytics. No account IDs, names or receipts.
## The legacy wire key "consent" carries "required", not asserted player consent.
## Web delivery is shared with the loader; native delivery remains release-gated.
signal consent_changed(value: String)

const ENDPOINT := "https://waddlewars.io/api/telemetry"
const ID_PATH := "user://analytics-install-id.txt"
const MAX_QUEUE := 64
const MAX_ATTEMPTS := 5
const MODES := ["runner", "race", "quick_race", "grand_prix", "time_trial", "tutorial", "endless", "unknown"]
const REASONS := ["completed", "death", "quit", "restart", "background", "timeout", "unknown"]

var _consent := ""
var _consent_initialized := false
var _web_consent_callback: JavaScriptObject
var _web_consent_bridge: JavaScriptObject
var _install_id := ""
var _session_id := ""
var _session_started := 0
var _run_id := ""
var _run_mode := "unknown"
var _run_started := 0
var _runs := 0
var _menu_seen := false
var _queue: Array[Dictionary] = []
var _request: HTTPRequest
var _timer: Timer
var _inflight := false
var _retry_at := 0
var _boot_started := Time.get_ticks_msec()
var _background_started := -1
var _session_paused_ms := 0
var _run_paused_ms := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_request = HTTPRequest.new()
	_request.timeout = 10.0
	add_child(_request)
	_request.request_completed.connect(_completed)
	_timer = Timer.new()
	_timer.wait_time = 1.0
	_timer.timeout.connect(_flush)
	add_child(_timer)
	_timer.start()
	if OS.has_feature("web") and not GameConfig.is_portal_build():
		JavaScriptBridge.eval("window.WaddleAnalytics && window.WaddleAnalytics.setBuild(%s);" % JSON.stringify(GameConfig.BUILD_ID))
		JavaScriptBridge.eval("window.WaddleAnalytics && window.WaddleAnalytics.loaderStage && window.WaddleAnalytics.loaderStage('loader_engine_start');")
		JavaScriptBridge.eval("window.WaddleAnalytics && window.WaddleAnalytics.markAppOpen && window.WaddleAnalytics.markAppOpen();")
		var browser_consent: Variant = JavaScriptBridge.eval("window.WaddleAnalytics ? window.WaddleAnalytics.getContext().consent : null")
		if browser_consent is String and browser_consent == "required":
			SettingsManager.set_setting("online", "analytics", browser_consent)
	SettingsManager.setting_changed.connect(_setting_changed)
	set_consent(String(SettingsManager.get_setting("online", "analytics")))
	if OS.has_feature("web") and not GameConfig.is_portal_build():
		_web_consent_bridge = JavaScriptBridge.get_interface("WaddleAnalytics")
		if _web_consent_bridge != null:
			_web_consent_callback = JavaScriptBridge.create_callback(_on_web_consent_changed)
			_web_consent_bridge.onConsentChange(_web_consent_callback)


func _setting_changed(key: String, value: Variant) -> void:
	if key == "online/analytics":
		set_consent(String(value))


func _on_web_consent_changed(arguments: Array) -> void:
	if arguments.size() != 1 or not arguments[0] is String:
		return
	_apply_browser_consent(String(arguments[0]))


func _apply_browser_consent(value: String) -> void:
	if value != "required":
		return
	if _settings_consent() != value:
		_write_settings_consent(value)
	# The settings signal normally applies this synchronously. The explicit
	# check also repairs stale local state without repeating a consent reset.
	if _consent != value or not _consent_initialized:
		set_consent(value)


func _settings_consent() -> String:
	return String(SettingsManager.get_setting("online", "analytics"))


func _write_settings_consent(value: String) -> void:
	SettingsManager.set_setting("online", "analytics", value)


func set_consent(value: String) -> void:
	value = "required"  # Policy, never an inferred player permission.
	if value == _consent and _consent_initialized:
		return
	_consent_initialized = true
	_consent = value
	_queue.clear()
	if _request != null:
		_request.cancel_request()
	_inflight = false
	_session_id = ""
	# Policy initialization clears any active run. Never send its old start or attach
	# a later end to a different policy/session identity. The next run starts fresh.
	_run_id = ""
	_runs = 0
	_install_id = ""
	if not _is_qa() and not OS.has_feature("web") and _native_enabled():
		_install_id = FileAccess.get_file_as_string(ID_PATH).strip_edges() if FileAccess.file_exists(ID_PATH) else ""
		if not _valid_id(_install_id):
			_install_id = _new_id()
			var file := FileAccess.open(ID_PATH, FileAccess.WRITE)
			if file != null:
				file.store_string(_install_id)
	if OS.has_feature("web") and not _is_qa():
		JavaScriptBridge.eval("window.WaddleAnalytics && window.WaddleAnalytics.setConsent(%s);" % JSON.stringify(value))
	_start_session()
	if _menu_seen:
		_emit_menu_ready()
	consent_changed.emit(value)


func _start_session() -> void:
	if not _can_collect():
		return
	_session_id = _new_id()
	_session_started = Time.get_ticks_msec()
	_session_paused_ms = 0
	_background_started = -1
	# Browser collector owns app/session starts, preserving loader-to-game IDs.
	if not OS.has_feature("web"):
		if not _menu_seen:
			_record("load_start")
		_record("session_start")
		_record("app_open")


func menu_ready() -> void:
	if _menu_seen:
		return
	_menu_seen = true
	_emit_menu_ready(true)


func _emit_menu_ready(initial_ready: bool = false) -> void:
	var fields: Dictionary = {}
	if initial_ready and not OS.has_feature("web"):
		fields["duration_ms"] = clampi(Time.get_ticks_msec() - _boot_started, 0, 86400000)
	_record("menu_ready", fields)


func run_started(mode: String = "unknown") -> void:
	if not _run_id.is_empty():
		run_ended("restart")
	_run_id = _new_id()
	_run_mode = mode if mode in MODES else "unknown"
	_run_started = Time.get_ticks_msec()
	_run_paused_ms = 0
	if _runs > 0:
		_record("replay", {"run_id": _run_id, "mode": _run_mode})
	_runs += 1
	_record("run_start", {"run_id": _run_id, "mode": _run_mode})
	if _run_mode == "tutorial":
		_record("tutorial_start", {"run_id": _run_id, "mode": _run_mode})


func run_ended(reason: String = "unknown", distance: float = 0.0, score: int = 0, fish: int = 0, active_duration_ms: int = -1) -> void:
	if _run_id.is_empty():
		return
	var fields := {"run_id": _run_id, "mode": _run_mode,
		"reason": reason if reason in REASONS else "unknown",
		"duration_ms": clampi(active_duration_ms, 0, 86400000) if active_duration_ms >= 0 else _active_duration(_run_started, _run_paused_ms),
		"distance": clampf(distance, 0, 1000000000),
		"score": clampi(score, 0, 1000000000), "fish": clampi(fish, 0, 1000000000)}
	_record("run_end", fields)
	if _run_mode == "tutorial" and reason == "completed":
		_record("tutorial_complete", {"run_id": _run_id, "mode": "tutorial", "duration_ms": fields.duration_ms})
	_run_id = ""


func client_error(code: String, reason: String = "unknown", active_duration_ms: int = -1) -> void:
	var fields := {"code": code if code in ["loader", "scene_load", "network", "runtime", "payment", "cancelled"] else "unknown",
		"reason": reason if reason in ["timeout", "unknown"] else "unknown"}
	if active_duration_ms >= 0:
		fields["duration_ms"] = clampi(active_duration_ms, 0, 86400000)
	_record("client_error", fields)


## Intent/failure only. Verified purchases/refunds must come from the server.
func commerce_event(event: String, product: String) -> bool:
	if event not in ["shop_view", "purchase_attempt", "purchase_cancel", "purchase_failure", "purchase_verification_pending"]:
		return false
	if product.length() > 64 or product.is_empty():
		return false
	for character: String in product:
		if character not in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-":
			return false
	return _record(event, {"product": product})


## Funnel event for Share Run / challenge buttons. Conforms strictly to the
## Worker allowlist (`cta_click` with allowlisted destination, placement, medium).
func share_clicked(mode_id: String = "runner", placement: String = "results", is_daily: bool = false) -> bool:
	var safe_placement := placement if placement in ["hero", "footer", "menu", "results", "shop", "other"] else "other"
	var safe_mode := "runner" if is_daily else (mode_id if mode_id in MODES else "runner")
	return _record("cta_click", {
		"placement": safe_placement,
		"destination": "other",
		"medium": "social",
		"mode": safe_mode,
	})


func _can_collect() -> bool:
	if GameConfig.is_portal_build():
		return false
	return _consent == "required" and not _is_qa() and (OS.has_feature("web") or _native_enabled())


func _native_enabled() -> bool:
	return _platform_name() in ["ios", "android"] and bool(ProjectSettings.get_setting("analytics/native_enabled", false))


func _platform_name() -> String:
	if OS.has_feature("ios"):
		return "ios"
	if OS.has_feature("android"):
		return "android"
	return "web" if OS.has_feature("web") else "unknown"


func _is_qa() -> bool:
	if OS.is_debug_build() or GameConfig.is_headless() or GameConfig.BUILD_ID == "dev" or OS.has_feature("editor"):
		return true
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--qa") or argument.begins_with("--test") or argument.begins_with("--capture"):
			return true
	if _is_native_test_environment():
		return true
	if OS.has_feature("web"):
		return bool(JavaScriptBridge.eval("Boolean(window.WaddleAnalytics && window.WaddleAnalytics.isQA && window.WaddleAnalytics.isQA())"))
	return false


func _platform_singleton() -> Object:
	if Engine.has_singleton("WaddlePlatform"):
		return Engine.get_singleton("WaddlePlatform")
	return null


func _allow_emulator_telemetry() -> bool:
	return "--allow-emulator-telemetry" in OS.get_cmdline_user_args()


func _is_emulator_model_name(model_name: String) -> bool:
	var lower := model_name.to_lower()
	for marker: String in ["sdk_gphone", "android sdk built for", "google_sdk", "emulator", "genymotion"]:
		if lower.contains(marker):
			return true
	return false


func _is_native_test_environment() -> bool:
	if OS.has_feature("simulator"):
		return true
	if OS.get_environment("WADDLE_QA") == "1":
		return true
	if _platform_name() == "android":
		var native := _platform_singleton()
		if native != null:
			if native.has_method("isTestLab") and bool(native.call("isTestLab")):
				return true
			if not _allow_emulator_telemetry() and native.has_method("isEmulator") and bool(native.call("isEmulator")):
				return true
		if not _allow_emulator_telemetry() and _is_emulator_model_name(OS.get_model_name()):
			return true
	return false


func _record(event: String, fields: Dictionary = {}) -> bool:
	if not _can_collect():
		return false
	if OS.has_feature("web"):
		return bool(JavaScriptBridge.eval("Boolean(window.WaddleAnalytics && window.WaddleAnalytics.track(%s,%s));" % [JSON.stringify(event), JSON.stringify(fields)]))
	if _queue.size() >= MAX_QUEUE or _session_id.is_empty():
		return false
	var payload := {"v": 1, "event": event, "event_id": _new_id(), "session_id": _session_id,
		"consent": _consent, "platform": _platform_name(),
		"build": GameConfig.BUILD_ID, "environment": "production"}
	if _consent == "required":
		payload["install_id"] = _install_id
	payload.merge(fields)
	_queue.append({"payload": payload, "attempts": 0})
	_flush()
	return true


func _flush() -> void:
	if _inflight or _queue.is_empty() or not _can_collect() or Time.get_ticks_msec() < _retry_at:
		return
	_inflight = true
	_queue[0].attempts += 1
	var err := _submit_request(_queue[0].payload)
	if err != OK:
		_completed(HTTPRequest.RESULT_CANT_CONNECT, 0, PackedStringArray(), PackedByteArray())


func _submit_request(payload: Dictionary) -> Error:
	if _request == null:
		return ERR_UNCONFIGURED
	return _request.request(ENDPOINT, ["Content-Type: application/json"], HTTPClient.METHOD_POST, JSON.stringify(payload))


func _completed(result: int, status: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	_inflight = false
	if _queue.is_empty():
		return
	var attempts := int(_queue[0].attempts)
	if (result == HTTPRequest.RESULT_SUCCESS and status >= 200 and status < 300) or (status >= 400 and status < 500 and status != 429) or attempts >= MAX_ATTEMPTS:
		_queue.pop_front()
	if result == HTTPRequest.RESULT_SUCCESS and status >= 200 and status < 300:
		_retry_at = 0
		_flush.call_deferred()
	else:
		_retry_at = Time.get_ticks_msec() + mini(30000, 1000 * (1 << attempts))


func collection_available() -> bool:
	return OS.has_feature("web") or _native_enabled()


func _forget_install_id() -> void:
	if FileAccess.file_exists(ID_PATH):
		DirAccess.remove_absolute(ID_PATH)


func _pause_clock(now: int) -> void:
	if _background_started < 0:
		_background_started = now


func _resume_clock(now: int) -> void:
	if _background_started >= 0:
		var paused := maxi(0, now - _background_started)
		_session_paused_ms += paused
		if not _run_id.is_empty():
			_run_paused_ms += paused
		_background_started = -1


func _active_duration(start: int, paused: int) -> int:
	var pending := maxi(0, Time.get_ticks_msec() - _background_started) if _background_started >= 0 else 0
	return clampi(Time.get_ticks_msec() - start - paused - pending, 0, 86400000)


func _notification(what: int) -> void:
	if OS.has_feature("web") or not _can_collect():
		return
	if what == NOTIFICATION_APPLICATION_PAUSED:
		_pause_clock(Time.get_ticks_msec())
	elif what == NOTIFICATION_APPLICATION_RESUMED:
		_resume_clock(Time.get_ticks_msec())
	elif what == NOTIFICATION_WM_CLOSE_REQUEST:
		run_ended("quit")
		_record("session_end", {"duration_ms": _active_duration(_session_started, _session_paused_ms), "reason": "quit"})


static func _new_id() -> String:
	return Crypto.new().generate_random_bytes(16).hex_encode()


static func _valid_id(value: String) -> bool:
	if value.length() != 32:
		return false
	for character: String in value:
		if character not in "0123456789abcdef":
			return false
	return true
