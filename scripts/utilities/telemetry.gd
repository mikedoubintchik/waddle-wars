extends Node
## Bounded, opt-in product analytics. Never sends account IDs, names or receipts.
## Web delivery is shared with the loader; native delivery remains release-gated.
const ENDPOINT := "https://waddlewars.io/api/telemetry"
const ID_PATH := "user://analytics-install-id.txt"
const MAX_QUEUE := 64
const MAX_ATTEMPTS := 5
const MODES := ["runner", "race", "quick_race", "grand_prix", "time_trial", "tutorial", "endless", "unknown"]
const REASONS := ["completed", "death", "quit", "restart", "background", "timeout", "unknown"]

var _consent := "off"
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
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.WaddleAnalytics && window.WaddleAnalytics.setBuild(%s);" % JSON.stringify(GameConfig.BUILD_ID))
		var browser_consent: Variant = JavaScriptBridge.eval("window.WaddleAnalytics ? window.WaddleAnalytics.getContext().consent : null")
		if browser_consent is String and browser_consent in ["off", "anonymous", "retention"]:
			SettingsManager.set_setting("online", "analytics", browser_consent)
	SettingsManager.setting_changed.connect(_setting_changed)
	set_consent(String(SettingsManager.get_setting("online", "analytics")))


func _setting_changed(key: String, value: Variant) -> void:
	if key == "online/analytics":
		set_consent(String(value))


func set_consent(value: String) -> void:
	if value not in ["off", "anonymous", "retention"]:
		value = "off"
	if value == _consent and not _session_id.is_empty():
		return
	_consent = value
	_queue.clear()
	if _request != null:
		_request.cancel_request()
	_inflight = false
	_session_id = ""
	_run_id = ""
	_runs = 0
	_install_id = ""
	if value != "retention":
		if FileAccess.file_exists(ID_PATH):
			DirAccess.remove_absolute(ID_PATH)
	elif not _is_qa() and not OS.has_feature("web") and _native_enabled():
		_install_id = FileAccess.get_file_as_string(ID_PATH).strip_edges() if FileAccess.file_exists(ID_PATH) else ""
		if not _valid_id(_install_id):
			_install_id = _new_id()
			var file := FileAccess.open(ID_PATH, FileAccess.WRITE)
			if file != null:
				file.store_string(_install_id)
	if OS.has_feature("web") and not _is_qa():
		JavaScriptBridge.eval("window.WaddleAnalytics && window.WaddleAnalytics.setConsent(%s);" % JSON.stringify(value))
	if value != "off":
		_start_session()
		if _menu_seen:
			_emit_menu_ready()


func _start_session() -> void:
	if not _can_collect():
		return
	_session_id = _new_id()
	_session_started = Time.get_ticks_msec()
	# Browser collector owns app/session starts, preserving loader-to-game IDs.
	if not OS.has_feature("web"):
		_record("load_start")
		_record("session_start")
		_record("app_open")


func menu_ready() -> void:
	if _menu_seen:
		return
	_menu_seen = true
	_emit_menu_ready()


func _emit_menu_ready() -> void:
	_record("menu_ready", {} if OS.has_feature("web") else {"duration_ms": clampi(Time.get_ticks_msec() - _boot_started, 0, 86400000)})


func run_started(mode: String = "unknown") -> void:
	if not _run_id.is_empty():
		run_ended("restart")
	_run_id = _new_id()
	_run_mode = mode if mode in MODES else "unknown"
	_run_started = Time.get_ticks_msec()
	if _runs > 0:
		_record("replay", {"run_id": _run_id, "mode": _run_mode})
	_runs += 1
	_record("run_start", {"run_id": _run_id, "mode": _run_mode})
	if _run_mode == "tutorial":
		_record("tutorial_start", {"run_id": _run_id, "mode": _run_mode})


func run_ended(reason: String = "unknown", distance: float = 0.0, score: int = 0, fish: int = 0) -> void:
	if _run_id.is_empty():
		return
	var fields := {"run_id": _run_id, "mode": _run_mode,
		"reason": reason if reason in REASONS else "unknown",
		"duration_ms": clampi(Time.get_ticks_msec() - _run_started, 0, 86400000),
		"distance": clampf(distance, 0, 1000000000),
		"score": clampi(score, 0, 1000000000), "fish": clampi(fish, 0, 1000000000)}
	_record("run_end", fields)
	if _run_mode == "tutorial" and reason == "completed":
		_record("tutorial_complete", {"run_id": _run_id, "mode": "tutorial", "duration_ms": fields.duration_ms})
	_run_id = ""


func client_error(code: String) -> void:
	_record("client_error", {"code": code if code in ["loader", "scene_load", "network", "runtime", "payment", "cancelled"] else "unknown"})


## Intent/failure only. Verified purchases/refunds must come from the server.
func commerce_event(event: String, product: String) -> void:
	if event not in ["shop_view", "purchase_attempt", "purchase_cancel", "purchase_failure"]:
		return
	if product.length() > 64 or product.is_empty():
		return
	for character: String in product:
		if character not in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-":
			return
	_record(event, {"product": product})


func _can_collect() -> bool:
	return _consent != "off" and not _is_qa() and (OS.has_feature("web") or _native_enabled())


func _native_enabled() -> bool:
	return (OS.has_feature("ios") or OS.has_feature("android")) and bool(ProjectSettings.get_setting("analytics/native_enabled", false))


func _is_qa() -> bool:
	if OS.is_debug_build() or GameConfig.is_headless() or GameConfig.BUILD_ID == "dev" or OS.has_feature("editor"):
		return true
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--qa") or argument.begins_with("--test") or argument.begins_with("--capture"):
			return true
	if OS.has_feature("web"):
		return bool(JavaScriptBridge.eval("Boolean(window.WaddleAnalytics && window.WaddleAnalytics.isQA && window.WaddleAnalytics.isQA())"))
	return false


func _record(event: String, fields: Dictionary = {}) -> void:
	if not _can_collect():
		return
	if OS.has_feature("web"):
		JavaScriptBridge.eval("window.WaddleAnalytics && window.WaddleAnalytics.track(%s,%s);" % [JSON.stringify(event), JSON.stringify(fields)])
		return
	if _queue.size() >= MAX_QUEUE or _session_id.is_empty():
		return
	var payload := {"v": 1, "event": event, "event_id": _new_id(), "session_id": _session_id,
		"consent": _consent, "platform": "ios" if OS.has_feature("ios") else "android",
		"build": GameConfig.BUILD_ID, "environment": "production"}
	if _consent == "retention":
		payload["install_id"] = _install_id
	payload.merge(fields)
	_queue.append({"payload": payload, "attempts": 0})
	_flush()


func _flush() -> void:
	if _inflight or _queue.is_empty() or not _can_collect() or Time.get_ticks_msec() < _retry_at:
		return
	_inflight = true
	_queue[0].attempts += 1
	var err := _request.request(ENDPOINT, ["Content-Type: application/json"], HTTPClient.METHOD_POST, JSON.stringify(_queue[0].payload))
	if err != OK:
		_completed(HTTPRequest.RESULT_CANT_CONNECT, 0, PackedStringArray(), PackedByteArray())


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


func _notification(what: int) -> void:
	if OS.has_feature("web") or not _can_collect():
		return
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_CLOSE_REQUEST:
		_record("session_end", {"duration_ms": clampi(Time.get_ticks_msec() - _session_started, 0, 86400000), "reason": "background"})
	elif what == NOTIFICATION_APPLICATION_RESUMED:
		_start_session()


static func _new_id() -> String:
	return Crypto.new().generate_random_bytes(16).hex_encode()


static func _valid_id(value: String) -> bool:
	if value.length() != 32:
		return false
	for character: String in value:
		if character not in "0123456789abcdef":
			return false
	return true
