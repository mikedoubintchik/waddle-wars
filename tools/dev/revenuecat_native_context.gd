extends "res://scripts/commerce/commerce_client.gd"
## Isolated debug identity, transport and diagnostics. Purchase/restore/grants
## remain in the shared CommerceClient and real native RevenueCat SDK adapter.

var _local_context: Dictionary = {}
var _context_enabled := false
var _test_api := ""
var _bootstrap_generation := 0
var _switching := false
var _pending_account := ""
var _details: VBoxContainer
var _panel: PanelContainer
var _toggle: Button
var _account_a: Button
var _account_b: Button
var _clear_button: Button
var _state_label: Label
var _clear_action: Callable
var _evidence: Array[Dictionary] = []
var _evidence_sequence := 0
var _last_event := "starting"

const EVIDENCE_PATH := "user://revenuecat-native-test-evidence.json"


func _ready() -> void:
	var save_identity := String(ProjectSettings.get_setting("application/config/custom_user_dir_name", ""))
	_test_api = String(ProjectSettings.get_setting("commerce/revenuecat_test_api", ""))
	var is_native := OS.has_feature("ios") or OS.has_feature("android")
	var expected_host := "http://10.0.2.2:" if OS.has_feature("android") else "http://127.0.0.1:"
	var port_text := _test_api.trim_prefix(expected_host)
	_context_enabled = is_native and OS.has_feature("debug") \
		and bool(ProjectSettings.get_setting("commerce/revenuecat_test_mode", false)) \
		and String(ProjectSettings.get_setting("commerce/provider", "")) == "revenuecat" \
		and bool(ProjectSettings.get_setting("application/config/use_custom_user_dir", false)) \
		and save_identity == "waddle-wars-revenuecat-native-local" \
		and _test_api.begins_with(expected_host) and port_text.is_valid_int() \
		and int(port_text) >= 1024 and int(port_text) <= 65535
	super._ready()
	if not _context_enabled:
		_set_status("Native RevenueCat Test Store requires an isolated debug candidate.")
		return
	var account := String(ProjectSettings.get_setting("commerce/revenuecat_test_account", "A"))
	if account not in ["A", "B"]:
		_context_enabled = false
		return
	_build_test_panel()
	status_changed.connect(func(_message: String) -> void: _state_changed())
	store_changed.connect(_state_changed)
	entitlements_changed.connect(_state_changed)
	_switch_account(account)


func _exit_tree() -> void:
	_bootstrap_generation += 1
	_context_enabled = false


func _switch_account(account: String) -> void:
	if not _context_enabled or busy or _switching or account not in ["A", "B"]:
		return
	if account == String(_local_context.get("account", "")):
		return
	_bootstrap_generation += 1
	var generation := _bootstrap_generation
	_pending_account = account
	_switching = true
	# Retire the previous SDK adapter and every old callback before bootstrap.
	_local_context = {}
	_on_auth_changed()
	_owner_id = "" # Do not display the last offline cache while identity loads.
	busy = true
	_set_status("Connecting Test Store account…")
	_record_evidence("account_switch_started")
	_http("GET", "/revenuecat/config?account=" + account, {}, "", func(ok: bool, payload: Dictionary) -> void:
		if not _context_enabled or not is_inside_tree() or generation != _bootstrap_generation \
			or not _switching or _pending_account != account:
			return
		_switching = false
		_pending_account = ""
		busy = false
		if not ok or not _valid_bootstrap(payload, account):
			_set_status("Start the local RevenueCat test server, then select account A or B.")
			_record_evidence("account_switch_failed")
			return
		# Keep only identity credentials in memory. Never retain/log the key or response.
		_local_context = {"account": account, "app_user_id": payload["app_user_id"],
			"session_token": payload["session_token"], "session_epoch": payload["session_epoch"]}
		_on_auth_changed()
		_record_evidence("account_selected")
		refresh_store())


func _valid_bootstrap(payload: Dictionary, account: String) -> bool:
	return payload.get("provider") == "revenuecat" and payload.get("mode") == "test" \
		and payload.get("account") == account and payload.get("session_token") is String \
		and not String(payload["session_token"]).is_empty() and payload.get("app_user_id") is String \
		and not String(payload["app_user_id"]).is_empty() \
		and (payload.get("session_epoch") is int or payload.get("session_epoch") is float) \
		and int(payload["session_epoch"]) > 0


func _clear_local_purchase_cache(expected_account: String) -> void:
	# Bind destructive local setup to the account rendered on the button. The
	# shared owner/generation guards still fence every asynchronous SDK callback.
	if not _context_enabled or busy or _switching or not _requests.is_empty() \
		or expected_account not in ["A", "B"] \
		or expected_account != String(_local_context.get("account", "")) \
		or _owner_id.is_empty() or _owner_id != String(_local_context.get("app_user_id", "")):
		return
	var next_cache := _cache.duplicate(true)
	var raw_accounts: Variant = next_cache.get("accounts", {})
	var accounts: Dictionary = raw_accounts.duplicate(true) if raw_accounts is Dictionary else {}
	accounts.erase(_owner_id)
	next_cache["accounts"] = accounts
	if next_cache.get("last_account") == _owner_id:
		next_cache.erase("last_account")
	_cache = next_cache
	SaveManager.set_value("commerce", _cache.duplicate(true))
	SaveManager.save_now()
	entitlements_changed.emit()
	store_changed.emit()
	# Keep the SDK/prices ready; do not refresh/reconcile here. The real Shop's
	# RESTORE PURCHASES action must invoke the shared SDK restore path afterward.
	_set_status("Local purchase cache cleared. Use RESTORE PURCHASES in the Shop.")
	_record_evidence("local_purchase_cache_cleared")


func _revenuecat_request(operation: String, data: Dictionary, complete: Callable) -> void:
	var allowed := operation in ["configure", "offerings", "purchase", "restore", "customer_info"]
	if allowed:
		_record_evidence("sdk_" + operation + "_started")
	# The superclass owns SDK dispatch and rejects retired-account callbacks.
	super._revenuecat_request(operation, data, func(ok: bool, payload: Dictionary) -> void:
		if allowed:
			_record_evidence("sdk_" + operation + ("_succeeded" if ok else "_cancelled" if bool(payload.get("cancelled", false)) else "_failed"))
		complete.call(ok, payload))


func _safe_state() -> Dictionary:
	var earned: Array = Progression.unlocked_cosmetics().duplicate()
	earned.sort()
	return {"schema": 1, "sequence": _evidence_sequence, "event": _last_event,
		"unix_time_ms": int(Time.get_unix_time_from_system() * 1000.0),
		"platform": "ios" if OS.has_feature("ios") else "android" if OS.has_feature("android") else "headless",
		"debug": OS.has_feature("debug"), "test_mode": _context_enabled,
		"native_offline": GameConfig.native_offline_mvp(),
		"singleton_available": Engine.has_singleton("WaddleRevenueCat"),
		"account": String(_local_context.get("account", "")), "pending_account": _pending_account,
		"switching": _switching, "busy": busy, "sdk_ready": _revenuecat_ready,
		"store_available": store_available,
		"owns_cozy_expedition": owns_product("cozy_expedition"),
		"owns_research_crew": owns_product("research_crew"),
		"owns_aurora_celebration": owns_product("aurora_celebration"),
		"fish": Progression.get_fish(), "earned_count": earned.size(),
		"earned_sha256": JSON.stringify(earned).sha256_text()}


func _state_changed() -> void:
	_refresh_test_panel()
	_record_evidence("state_changed")


func _record_evidence(event: String) -> void:
	if not _context_enabled:
		return
	_evidence_sequence += 1
	_last_event = event
	var snapshot := _safe_state()
	_evidence.append(snapshot)
	if _evidence.size() > 128:
		_evidence.pop_front()
	# An explicit scalar allowlist: no tokens, keys, account IDs, provider
	# payloads, error descriptions or receipts enter this diagnostic channel.
	print("[ww-native-commerce] " + JSON.stringify(snapshot))
	_write_evidence({"schema": 1, "state": snapshot, "events": _evidence})
	_refresh_test_panel()


func _write_evidence(document: Dictionary) -> void:
	var file := FileAccess.open(EVIDENCE_PATH + ".tmp", FileAccess.WRITE)
	if file == null:
		return
	file.store_string(JSON.stringify(document, "\t") + "\n")
	file.close()
	DirAccess.rename_absolute(EVIDENCE_PATH + ".tmp", EVIDENCE_PATH)


func _build_test_panel() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	_panel = PanelContainer.new()
	layer.add_child(_panel)
	var style := StyleBoxFlat.new()
	style.bg_color = Color("17283bf2")
	style.set_content_margin_all(12.0)
	style.set_corner_radius_all(12)
	_panel.add_theme_stylebox_override("panel", style)
	var column := VBoxContainer.new()
	_panel.add_child(column)
	_toggle = _test_button("Test Store · no charges  +")
	column.add_child(_toggle)
	_details = VBoxContainer.new()
	_details.visible = false
	column.add_child(_details)
	_toggle.pressed.connect(func() -> void:
		_details.visible = not _details.visible
		_toggle.text = "Test Store · no charges  −" if _details.visible else "Test Store · no charges  +"
		_panel.reset_size()
		_layout_test_panel())
	var accounts := HBoxContainer.new()
	_details.add_child(accounts)
	_account_a = _test_button("Account A")
	_account_b = _test_button("Account B")
	accounts.add_child(_account_a)
	accounts.add_child(_account_b)
	_account_a.pressed.connect(_switch_account.bind("A"))
	_account_b.pressed.connect(_switch_account.bind("B"))
	_clear_button = _test_button("Clear local purchase cache")
	_details.add_child(_clear_button)
	_state_label = Label.new()
	_state_label.add_theme_font_size_override("font_size", 26)
	_state_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_details.add_child(_state_label)
	get_viewport().size_changed.connect(_layout_test_panel)
	get_tree().scene_changed.connect(_refresh_test_panel_visibility)
	_refresh_test_panel()
	_refresh_test_panel_visibility()
	_layout_test_panel()


func _refresh_test_panel_visibility() -> void:
	if is_instance_valid(_panel) and is_inside_tree():
		# Runner pause/results keep the same scene and must keep its HUD clear.
		_panel.visible = not get_tree().current_scene is RunnerGame


func _test_button(label: String) -> Button:
	var button := Button.new()
	button.text = label
	button.custom_minimum_size.y = 100
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_font_size_override("font_size", 30)
	return button


func _layout_test_panel() -> void:
	if not is_instance_valid(_panel):
		return
	var safe := LayoutProfile.for_viewport(get_viewport()).safe_rect
	var width := minf(610.0, safe.size.x - 24.0)
	_panel.custom_minimum_size.x = width
	_panel.size.x = width
	_panel.position = Vector2(safe.end.x - width - 12.0, safe.position.y + 12.0)


func _refresh_test_panel() -> void:
	if not is_instance_valid(_panel):
		return
	var account := String(_local_context.get("account", ""))
	var blocked := busy or _switching or not _context_enabled
	_account_a.disabled = blocked or account == "A"
	_account_b.disabled = blocked or account == "B"
	_clear_button.disabled = blocked or account.is_empty()
	if _clear_action.is_valid() and _clear_button.pressed.is_connected(_clear_action):
		_clear_button.pressed.disconnect(_clear_action)
	_clear_action = _clear_local_purchase_cache.bind(account)
	_clear_button.pressed.connect(_clear_action)
	var state := _safe_state()
	_state_label.text = "Account %s · %s\nSDK ready: %s · Store ready: %s\nOwned: Cozy %s · Research %s · Aurora %s\nFish: %d · Earned items: %d\nUse the game's Shop Buy and RESTORE PURCHASES, then Wardrobe.\nEvidence saved automatically; no keys or tokens." % [
		account if not account.is_empty() else "—", "busy" if blocked else "ready",
		str(_revenuecat_ready), str(store_available), str(state["owns_cozy_expedition"]),
		str(state["owns_research_crew"]), str(state["owns_aurora_celebration"]),
		int(state["fish"]), int(state["earned_count"])]


func _auth_context() -> Dictionary:
	if not _context_enabled:
		return {}
	return {"user_id": String(_local_context.get("app_user_id", "")),
		"token": String(_local_context.get("session_token", "")),
		"session_epoch": int(_local_context.get("session_epoch", 0))}


func _dispatch_request(method: String, path: String, body: Dictionary, token: String, complete: Callable) -> void:
	if not _context_enabled or token.is_empty():
		complete.call(false, {"error": "unauthorized"})
		return
	_http(method, "/commerce" + path, body, token, complete)


func _http(method: String, path: String, body: Dictionary, token: String, complete: Callable) -> void:
	var http := HTTPRequest.new()
	http.timeout = 20.0
	add_child(http)
	http.request_completed.connect(func(result: int, code: int, _headers: PackedStringArray, bytes: PackedByteArray) -> void:
		http.queue_free()
		var parsed: Variant = JSON.parse_string(bytes.get_string_from_utf8())
		complete.call(result == HTTPRequest.RESULT_SUCCESS and code >= 200 and code < 300,
			parsed if parsed is Dictionary else {"error": "invalid_response"}))
	var headers := PackedStringArray(["Content-Type: application/json"])
	if not token.is_empty():
		headers.append("Authorization: Bearer " + token)
	var error := http.request(_test_api + path, headers,
		HTTPClient.METHOD_POST if method == "POST" else HTTPClient.METHOD_GET,
		JSON.stringify(body) if method == "POST" else "")
	if error != OK:
		http.queue_free()
		complete.call(false, {"error": "network_unavailable"})
