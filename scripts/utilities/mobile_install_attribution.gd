extends Node
## Optional mobile install attribution. This choice is local and independent of game telemetry.
signal state_changed

const ATT_AUTHORIZED := 3 # Tenjin 1.0.0 TrackingStatus.AUTHORIZED / Apple's ATTrackingManager.
const CHOICE_PATH := "user://mobile-install-attribution-v1.txt"

var _consent := "undecided"
var _eligibility := "unknown"
var _status := "unavailable"
var _sdk: Node
var _initialized := false
var _sending := false
var _foreground := true
# Consent changes and backgrounding invalidate any previously requested ATT answer.
var _generation := 0
var _pending_att := -1
var _checked_generation := -1
var _next_dialog := 0
var _pending_dialog := 0


func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	_consent = _read_local(_choice_path(), ["allowed", "declined"], "undecided")
	_eligibility = _read_local(_choice_path() + ".audience", ["eligible", "ineligible"], "unknown")
	# The vendor autoload is registered by the export plugin and can be later in the tree.
	_refresh.call_deferred()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED and _foreground:
		_foreground = false
		_generation += 1
		if _platform() == "ios":
			_stop_sending()
	elif what == NOTIFICATION_APPLICATION_RESUMED and not _foreground:
		_foreground = true
		if is_node_ready():
			_refresh()


func get_consent() -> String:
	return _consent


func get_status() -> String:
	return _status


func get_audience_eligibility() -> String:
	return _eligibility


func uses_ios_tracking_permission() -> bool:
	return _platform() == "ios"


func is_available() -> bool:
	if _platform_key().is_empty():
		return false
	var vendor := _vendor_node()
	return is_instance_valid(vendor) and vendor.has_method("is_available") and vendor.call("is_available") == true


func present_measurement_dialog(title: String, message: String, actions: PackedStringArray, callback: Callable) -> bool:
	if _pending_dialog != 0 or not _foreground or not callback.is_valid():
		return false
	_next_dialog += 1
	_pending_dialog = _next_dialog
	var relay := _on_native_dialog.bind(_next_dialog, callback)
	var presented := false
	if uses_ios_tracking_permission() and Engine.has_singleton("WaddleStoreKit"):
		var bridge := Engine.get_singleton("WaddleStoreKit")
		if bridge.has_method("show_measurement_dialog"):
			presented = bridge.call("show_measurement_dialog", title, message, actions, relay) == true
	elif _platform() == "android" and DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG):
		presented = DisplayServer.dialog_show(title, message, actions, relay) == OK
	if not presented:
		_pending_dialog = 0
	return presented


func _on_native_dialog(index: int, serial: int, callback: Callable) -> void:
	if _pending_dialog != serial:
		return
	_pending_dialog = 0
	if callback.is_valid():
		callback.call(index if _foreground else -1)


## Called only after the player confirms adulthood and chooses to share.
func enable_for_adult() -> bool:
	if _eligibility == "ineligible" or not is_available():
		return false
	if _eligibility == "unknown":
		if not _write_local(_choice_path() + ".audience", "eligible", false):
			return false
		_eligibility = "eligible"
	return set_consent(true)


func set_consent(allowed: bool) -> bool:
	if allowed and (_eligibility != "eligible" or not is_available()):
		return false
	var choice := "allowed" if allowed else "declined"
	var saved := _write_local(_choice_path(), choice, not allowed)
	if allowed and not saved:
		return false
	if not allowed and not saved:
		# If the opt-out cannot be written, remove the other local prerequisite when possible.
		DirAccess.remove_absolute(_choice_path() + ".audience")
	if _consent != choice:
		_generation += 1
		_consent = choice
	_refresh()
	return saved


func set_audience_eligibility(eligible: bool) -> bool:
	if eligible and not is_available():
		return false
	var choice := "eligible" if eligible else "ineligible"
	var saved := _write_local(_choice_path() + ".audience", choice, not eligible)
	if eligible and not saved:
		return false
	if _eligibility != choice:
		_generation += 1
		_eligibility = choice
	_refresh()
	return saved


func _refresh() -> void:
	if not is_available():
		_stop_sending()
		_set_status("unavailable")
		return
	if _consent == "declined":
		_stop_sending()
		_set_status("declined")
		return
	if _eligibility != "eligible":
		_stop_sending()
		_set_status("ineligible" if _eligibility == "ineligible" else "needs_eligibility")
		return
	if _consent != "allowed":
		_stop_sending()
		_set_status(_consent)
		return
	if not _foreground or _checked_generation == _generation:
		return
	if _sdk == null:
		_sdk = _vendor_node()
		if uses_ios_tracking_permission():
			_sdk.connect("tracking_authorization_received", _on_att_result)
	if uses_ios_tracking_permission():
		_set_status("waiting_for_ios")
		if _pending_att == -1:
			_pending_att = _generation
			_sdk.call("request_tracking_authorization")
		return
	_checked_generation = _generation
	_record_open()


func _on_att_result(authorization: int) -> void:
	if _pending_att == -1:
		return
	var request_generation := _pending_att
	_pending_att = -1
	if request_generation != _generation or not _foreground or _consent != "allowed" or _eligibility != "eligible" or not is_available():
		_refresh.call_deferred()
		return
	_checked_generation = _generation
	if authorization == ATT_AUTHORIZED:
		_record_open()
	else:
		_stop_sending()
		_set_status("blocked_by_ios")


func _record_open() -> void:
	if not _initialized:
		_sdk.call("initialize", _platform_key())
		_sdk.call("set_cache_event_setting", false)
		_initialized = true
	if not _sending:
		var fields := PackedStringArray(["advertising_id", "limit_ad_tracking"])
		fields.append("developer_device_id" if _platform() == "ios" else "referrer")
		_sdk.call("opt_in")
		_sdk.call("opt_in_params", fields)
		_sdk.call("opt_out_google_dma")
		_sending = true
	_sdk.call("connect_sdk")
	_set_status("enabled")


func _stop_sending() -> void:
	if _sending:
		_sdk.call("opt_out")
		_sending = false


func _set_status(value: String) -> void:
	if _status != value:
		_status = value
		state_changed.emit()


func _platform_key() -> String:
	var platform := _platform()
	if platform not in ["android", "ios"] or not _is_release_binary():
		return ""
	if ProjectSettings.get_setting("attribution/tenjin_enabled", false) != true:
		return ""
	if ProjectSettings.get_setting("leaderboard/environment", "") != "production":
		return ""
	var key: Variant = ProjectSettings.get_setting("attribution/tenjin_%s_sdk_key" % platform, "")
	return key.strip_edges() if key is String else ""


func _is_release_binary() -> bool:
	if OS.is_debug_build() or OS.has_feature("editor") or DisplayServer.get_name() == "headless":
		return false
	for argument in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if argument.begins_with("--qa") or argument.begins_with("--test") or argument.begins_with("--capture"):
			return false
	return true


func _platform() -> String:
	return OS.get_name().to_lower()


func _vendor_node() -> Node:
	return get_node_or_null("/root/Tenjin") if is_inside_tree() else null


func _choice_path() -> String:
	return CHOICE_PATH


func _read_local(path: String, recognized: Array, fallback: String) -> String:
	if FileAccess.file_exists(path):
		var choice := FileAccess.get_file_as_string(path)
		if choice in recognized:
			return choice
	return fallback


func _write_local(path: String, choice: String, revoking: bool) -> bool:
	var temporary := path + ".tmp"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file != null:
		var wrote := file.store_string(choice)
		file.flush()
		var complete := wrote and file.get_error() == OK
		file.close()
		if complete and DirAccess.rename_absolute(temporary, path) == OK:
			return true
		DirAccess.remove_absolute(temporary)
	# A failed write must not preserve an older affirmative choice if it can be removed.
	if revoking and FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	return false
