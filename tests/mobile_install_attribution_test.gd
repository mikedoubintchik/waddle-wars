extends SceneTree
## Offline tests. The production adapter uses a fake native SDK and an isolated consent file.

class RecordingSDK extends Node:
	signal tracking_authorization_received(status: int)
	var initialized: Array[String] = []
	var opted_in := false
	var cache_enabled := true
	var dma_enabled := true
	var requests := 0
	var opens := 0
	var fields := PackedStringArray()

	func is_available() -> bool: return true
	func initialize(key: String) -> void: initialized.append(key)
	func set_cache_event_setting(value: bool) -> void: cache_enabled = value
	func opt_out_google_dma() -> void: dma_enabled = false
	func opt_in() -> void: opted_in = true
	func opt_out() -> void: opted_in = false
	func opt_in_params(values: PackedStringArray) -> void: fields = values
	func request_tracking_authorization() -> void: requests += 1
	func connect_sdk() -> void: opens += 1


class Fixture extends "res://scripts/utilities/mobile_install_attribution.gd":
	var platform_name := "android"
	var release_binary := true
	var storage_path: String
	var vendor := RecordingSDK.new()

	func _platform() -> String: return platform_name
	func _is_release_binary() -> bool: return release_binary
	func _choice_path() -> String: return storage_path
	func _vendor_node() -> Node: return vendor

var _passed := 0
var _failed := 0
var _directory: String


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_directory = OS.get_temp_dir().path_join("ww-attribution-%s-%s" % [OS.get_process_id(), Time.get_ticks_usec()])
	if DirAccess.make_dir_recursive_absolute(_directory) != OK:
		push_error("Could not create an isolated consent directory")
		quit(1)
		return
	var previous := {}
	var config := {
		"attribution/tenjin_enabled": true, "leaderboard/environment": "production",
		"attribution/tenjin_android_sdk_key": "android-fixture", "attribution/tenjin_ios_sdk_key": "ios-fixture",
	}
	for setting: String in config:
		previous[setting] = ProjectSettings.get_setting(setting)
		ProjectSettings.set_setting(setting, config[setting])
	_test_release_gates()
	_test_audience()
	_test_android_consent()
	_test_first_launch_choice()
	await _test_ios_authorization()
	_test_storage_failure()
	for setting: String in previous:
		ProjectSettings.set_setting(setting, previous[setting])
	for filename in DirAccess.get_files_at(_directory):
		DirAccess.remove_absolute(_directory.path_join(filename))
	DirAccess.remove_absolute(_directory)
	print("Mobile install attribution: %d passed, %d failed." % [_passed, _failed])
	quit(1 if _failed else 0)


func _new_fixture(platform_name: String, filename: String) -> Fixture:
	var service := Fixture.new()
	service.platform_name = platform_name
	service.storage_path = _directory.path_join(filename)
	service.add_child(service.vendor)
	root.add_child(service)
	service._refresh()
	return service


func _test_release_gates() -> void:
	var service := _new_fixture("android", "gates")
	for pair: Array in [
		["attribution/tenjin_enabled", false], ["leaderboard/environment", "staging"],
		["attribution/tenjin_android_sdk_key", ""],
	]:
		var setting: String = pair[0]
		var value: Variant = ProjectSettings.get_setting(setting)
		ProjectSettings.set_setting(setting, pair[1])
		_check(not service.is_available() and not service.set_audience_eligibility(true) and not service.set_consent(true), "disabled release gate " + setting)
		ProjectSettings.set_setting(setting, value)
	service.release_binary = false
	_check(not service.set_consent(true), "debug or QA build is unavailable")
	service.platform_name = "web"
	service.release_binary = true
	_check(not service.set_consent(true), "web is excluded")
	_check(service.vendor.initialized.is_empty() and not FileAccess.file_exists(service.storage_path), "ineligible build never enrolls")
	service.free()


func _test_audience() -> void:
	for platform: String in ["ios", "android"]:
		var file_label := platform + "-age"
		var service := _new_fixture(platform, file_label)
		_check(service.get_status() == "needs_eligibility" and not service.set_consent(true), "unknown audience cannot enroll on " + platform)
		_check(service.set_audience_eligibility(false) and service.get_status() == "ineligible" and not service.set_consent(true), "ineligible audience cannot enroll on " + platform)
		service.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
		service.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
		_check(service.vendor.requests == 0 and service.vendor.initialized.is_empty(), "no prompt or partner initialization for ineligible " + platform)
		service.free()
		service = _new_fixture(platform, file_label)
		_check(service.get_audience_eligibility() == "ineligible" and service.vendor.requests == 0 and service.vendor.opens == 0, "ineligible state persists on " + platform)
		service.free()
	var previous_decliner := _new_fixture("ios", "previous-decline")
	previous_decliner.set_consent(false)
	previous_decliner.free()
	previous_decliner = _new_fixture("ios", "previous-decline")
	_check(previous_decliner.set_audience_eligibility(true) and previous_decliner.vendor.requests == 0 and previous_decliner.get_status() == "declined", "prior in-game decision overrides automatic iOS prompt")
	previous_decliner.free()


func _test_android_consent() -> void:
	var service := _new_fixture("android", "android")
	var sdk := service.vendor
	_check(service.set_audience_eligibility(true) and service.get_status() == "undecided" and sdk.initialized.is_empty(), "eligible Android still waits for permission")
	_check(service.set_consent(false) and sdk.initialized.is_empty(), "decline leaves vendor uninitialized")
	_check(service.set_consent(true) and sdk.initialized == ["android-fixture"] and sdk.opens == 1, "affirmative consent starts one open")
	_check(not sdk.cache_enabled and not sdk.dma_enabled and sdk.fields == PackedStringArray(["advertising_id", "limit_ad_tracking", "referrer"]), "Android uses only the selected device fields")
	service._refresh()
	service.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	_check(sdk.opens == 1, "duplicate startup or resume does not send twice")
	service.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	service.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	_check(sdk.opens == 2 and sdk.initialized.size() == 1, "one new open on next foreground")
	_check(service.set_consent(false) and not sdk.opted_in, "revocation opts the running SDK out")
	service.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	service.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	_check(sdk.opens == 2, "no later opens after revocation")
	service.free()
	service = _new_fixture("android", "android")
	_check(service.get_consent() == "declined" and service.vendor.initialized.is_empty(), "withdrawal survives restart")
	DirAccess.remove_absolute(service.storage_path)
	service.free()


func _test_ios_authorization() -> void:
	var service := _new_fixture("ios", "ios")
	var sdk := service.vendor
	_check(service.enable_for_adult() and sdk.requests == 1 and sdk.initialized.is_empty() and sdk.opens == 0, "confirming the first-use choice asks only Apple and waits before initializing")
	service.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	service.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	_check(sdk.requests == 1, "overlapping ATT prompts are coalesced")
	sdk.tracking_authorization_received.emit(3)
	_check(sdk.opens == 0, "old foreground authorization cannot send")
	await process_frame
	_check(sdk.requests == 2, "recheck OS permission in the new foreground")
	sdk.tracking_authorization_received.emit(2)
	_check(service.get_status() == "blocked_by_ios" and sdk.initialized.is_empty() and not sdk.opted_in and sdk.opens == 0, "denied permission stops attribution")
	service.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	service.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	sdk.tracking_authorization_received.emit(3)
	sdk.tracking_authorization_received.emit(3)
	_check(sdk.opens == 1 and service.get_status() == "enabled" and service.get_consent() == "allowed" and sdk.initialized == ["ios-fixture"], "one authorized iOS open without a duplicate app consent prompt")
	_check(sdk.fields == PackedStringArray(["advertising_id", "limit_ad_tracking", "developer_device_id"]), "iOS uses only the selected device fields")
	service.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	_check(not sdk.opted_in, "suspend until fresh OS permission is known")
	service.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	sdk.tracking_authorization_received.emit(1)
	_check(sdk.opens == 1 and not sdk.opted_in, "withdrawal in iOS settings blocks the next open")
	service.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	service.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	service.set_consent(false)
	sdk.tracking_authorization_received.emit(3)
	await process_frame
	_check(service.get_status() == "declined" and sdk.opens == 1, "late ATT grant cannot undo a player withdrawal")
	service.set_consent(true)
	service.set_audience_eligibility(false)
	sdk.tracking_authorization_received.emit(3)
	await process_frame
	_check(service.get_status() == "ineligible" and sdk.opens == 1 and not sdk.opted_in, "late ATT grant cannot override local age restriction")
	DirAccess.remove_absolute(service.storage_path)
	service.free()


func _test_storage_failure() -> void:
	var service := _new_fixture("android", "missing-parent/choice")
	_check(not service.set_audience_eligibility(true) and not service.set_consent(true) and service.vendor.initialized.is_empty(), "failed eligibility write cannot enable the SDK")
	service.free()
	service = _new_fixture("ios", "failed-withdrawal")
	service.enable_for_adult()
	service.vendor.tracking_authorization_received.emit(3)
	var blocked_write := service.storage_path + ".tmp"
	DirAccess.make_dir_absolute(blocked_write)
	_check(not service.set_consent(false) and not service.vendor.opted_in, "failed withdrawal write stops sharing immediately")
	service.free()
	service = _new_fixture("ios", "failed-withdrawal")
	_check(service.get_status() == "needs_eligibility" and service.vendor.requests == 0, "failed withdrawal write removes the prerequisite for automatic consent after restart")
	service.free()
	DirAccess.remove_absolute(blocked_write)


func _test_first_launch_choice() -> void:
	for platform: String in ["ios", "android"]:
		var filename := "one-choice-" + platform
		var service := _new_fixture(platform, filename)
		# Build 55 could save this state before the player made a tracking choice.
		service.set_audience_eligibility(true)
		service.free()
		service = _new_fixture(platform, filename)
		_check(service.vendor.requests == 0 and service.vendor.opens == 0 and
			service.get_consent() == "undecided", "saved eligibility alone never requests or shares on " + platform)
		service.set_consent(false)
		service.free()
		service = _new_fixture(platform, filename)
		_check(service.get_consent() == "declined" and service.vendor.initialized.is_empty(),
			"skipping stays off across launches on " + platform)
		_check(service.enable_for_adult() and service.enable_for_adult() and
			service.vendor.requests + service.vendor.opens == 1, "one deliberate choice starts one permission request or open on " + platform)
		service.free()

		service = _new_fixture(platform, "restricted-" + platform)
		service.set_audience_eligibility(false)
		_check(not service.enable_for_adult() and service.vendor.requests == 0 and service.vendor.opens == 0,
			"the combined choice cannot override a stored underage decision on " + platform)
		service.free()

		var partial_file := "incomplete-" + platform
		service = _new_fixture(platform, partial_file)
		var blocked_write := service.storage_path + ".tmp"
		DirAccess.make_dir_absolute(blocked_write)
		_check(not service.enable_for_adult() and service.vendor.requests == 0 and service.vendor.opens == 0,
			"a partial write does not authorize sharing on " + platform)
		service.free()
		DirAccess.remove_absolute(blocked_write)
		service = _new_fixture(platform, partial_file)
		_check(service.get_consent() == "undecided" and service.vendor.requests == 0 and service.vendor.opens == 0,
			"an interrupted decision stays off after restart on " + platform)
		service.free()


func _check(ok: bool, label_text: String) -> void:
	if ok:
		_passed += 1
	else:
		_failed += 1
		push_error(label_text)
