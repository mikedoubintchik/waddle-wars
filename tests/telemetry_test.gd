extends Node
## No network: isolated collector overrides delivery only. Native probe uses isolated user://.
class Collector extends "res://scripts/utilities/telemetry.gd":
	var test_setting := "required"
	var settings_writes := 0
	func _settings_consent() -> String:
		return test_setting
	func _write_settings_consent(value: String) -> void:
		test_setting = value
		settings_writes += 1
	func _ready() -> void:
		pass
	func _can_collect() -> bool:
		return _consent == "required"
	func _flush() -> void:
		pass
	func _forget_install_id() -> void:
		pass

## Exercises production gates and queue; only platform/QA/HTTP are simulated.
## Run with isolated user://; required-policy identity is persisted for restart testing.
class NativeProbe extends "res://scripts/utilities/telemetry.gd":
	var platform := "android"
	var qa := false
	var submissions: Array[Dictionary] = []
	func _ready() -> void:
		pass
	func _platform_name() -> String:
		return platform
	func _is_qa() -> bool:
		return qa
	func _submit_request(payload: Dictionary) -> Error:
		submissions.append(payload.duplicate(true))
		return OK


class NativePlatformStub extends RefCounted:
	var test_lab := false
	var emulator := false
	func isTestLab() -> bool:
		return test_lab
	func isEmulator() -> bool:
		return emulator


class NativeEnvProbe extends "res://scripts/utilities/telemetry.gd":
	var platform := "android"
	var allow_emu := false
	var stub := NativePlatformStub.new()
	func _ready() -> void:
		pass
	func _platform_name() -> String:
		return platform
	func _platform_singleton() -> Object:
		return stub
	func _allow_emulator_telemetry() -> bool:
		return allow_emu


var checks := 0
var failures := 0

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(message)

func _ready() -> void:
	call_deferred("run")

func run() -> void:
	test_native_transport()
	test_policy_migration()
	var collector := Collector.new()
	collector._consent = "required"
	collector._session_id = collector._new_id()
	check(collector._valid_id(collector._session_id), "Cryptographic ID is 32 hex characters")
	check(not collector._valid_id("person@example.com"), "IDs reject personal strings")
	collector.run_started("race")
	check(collector._queue.size() == 1, "First run emits one start")
	var start: Dictionary = collector._queue[0].payload
	check(start.consent == "required" and start.has("install_id"), "Required events label publisher policy without asserting player consent")
	check(start.event == "run_start" and start.mode == "race", "Start carries mode")
	collector.run_ended("completed", 100.0, 45, 3, 1200)
	var end: Dictionary = collector._queue[1].payload
	check(end.run_id == start.run_id and end.duration_ms == 1200, "Run end pairs with start and elapsed time")
	check(end.reason == "completed" and end.distance == 100.0, "End preserves reason and metrics")
	collector.run_ended("quit")
	check(collector._queue.size() == 2, "Duplicate ends are suppressed")
	collector.run_started("tutorial")
	check(collector._queue[2].payload.event == "replay", "Next run emits replay")
	check(collector._queue[4].payload.event == "tutorial_start", "Tutorial emits start")
	collector.run_ended("completed")
	check(collector._queue.back().payload.event == "tutorial_complete", "Tutorial completion is tracked")
	collector._queue.clear()
	collector._record("app_open")
	var id: String = collector._queue[0].payload.event_id
	collector._queue[0].attempts = 1
	collector._completed(HTTPRequest.RESULT_CANT_CONNECT, 0, PackedStringArray(), PackedByteArray())
	check(collector._queue.size() == 1 and collector._queue[0].payload.event_id == id, "Transient failures retain deduplication ID")
	collector._completed(HTTPRequest.RESULT_SUCCESS, 429, PackedStringArray(), PackedByteArray())
	check(collector._queue.size() == 1, "Rate limits retain event for retry")
	collector._completed(HTTPRequest.RESULT_SUCCESS, 400, PackedStringArray(), PackedByteArray())
	check(collector._queue.is_empty(), "Invalid payload is not retried")
	collector._record("app_open")
	collector._queue[0].attempts = collector.MAX_ATTEMPTS
	collector._completed(HTTPRequest.RESULT_CANT_CONNECT, 0, PackedStringArray(), PackedByteArray())
	check(collector._queue.is_empty(), "Retries are bounded")
	for i in range(collector.MAX_QUEUE + 5):
		collector._record("app_open")
	check(collector._queue.size() == collector.MAX_QUEUE, "Memory queue is bounded")
	collector._queue.clear()
	collector._consent = "required"
	collector._install_id = collector._new_id()
	collector._record("app_open")
	check(collector._queue[0].payload.install_id == collector._install_id, "Required policy supplies random installation ID")
	collector._queue.clear()
	collector.commerce_event("purchase_verified", "founder")
	check(collector._queue.is_empty(), "Client cannot claim verified purchases")
	collector.commerce_event("purchase_attempt", "person@example.com")
	check(collector._queue.is_empty(), "Commerce product rejects arbitrary personal text")
	collector._queue.clear()
	check(collector.share_clicked("runner", "results", true), "Share Run emits schema-conformant cta_click")
	var share_payload: Dictionary = collector._queue[0].payload
	check(share_payload.event == "cta_click" and share_payload.placement == "results"
			and share_payload.destination == "other" and share_payload.medium == "social"
			and share_payload.mode == "runner" and not share_payload.has("campaign"),
		"Share Run telemetry event obeys allowlisted fields without campaign or personal data")
	collector._queue.clear()
	collector._consent = "required"
	collector.run_started("runner")
	var prior_session := collector._session_id
	var prior_run := collector._run_id
	collector._pause_clock(1000)
	collector._pause_clock(2000)
	collector._resume_clock(6000)
	check(collector._session_id == prior_session and collector._run_id == prior_run, "Background preserves session/run pairing")
	check(collector._run_paused_ms == 5000 and collector._background_started == -1, "Background time excluded once, without duplicate pauses")
	collector.set_consent("required")
	collector._queue.clear()
	collector.run_started("runner")
	var synced_session := collector._session_id
	var synced_run := collector._run_id
	collector.set_consent("off")
	check(collector._consent == "required" and collector._session_id == synced_session and collector._run_id == synced_run, "Legacy preference cannot disable policy or rotate active run")
	collector._on_web_consent_changed(["required"])
	check(collector.test_setting == "required", "Browser required policy synchronizes settings")
	collector._on_web_consent_changed(["off"])
	check(collector._consent == "required" and collector._run_id == synced_run, "Legacy browser Off is not an affirmative consent and cannot change required policy")
	collector._on_web_consent_changed(["invalid"])
	check(collector._consent == "required" and collector._run_id == synced_run, "Invalid browser mode ignored")
	collector._queue.clear()
	check(collector.commerce_event("shop_view", "cozy_expedition"), "Shop view reports accepted collection")
	check(collector.commerce_event("purchase_verification_pending", "cozy_expedition"), "Verification uncertainty has separate event")
	check(collector._queue[1].payload.event == "purchase_verification_pending", "Verification uncertainty never reports payment failure")
	collector._queue.clear()
	collector.menu_ready()
	check(collector._queue.size() == 1 and collector._queue[0].payload.has("duration_ms"), "Initial native menu readiness carries load duration")
	var count_before := collector._queue.size()
	collector.set_consent("required")
	check(collector._queue.size() == count_before, "Repeated required policy never invents startup or menu events")
	var production: Node = load("res://scripts/utilities/telemetry.gd").new()
	check(production._is_qa(), "Headless QA is excluded")
	check(not production._native_enabled(), "Native collection is gated")
	check(production._is_emulator_model_name("sdk_gphone64_arm64"), "Detects gphone emulator model")
	check(production._is_emulator_model_name("Android SDK built for x86"), "Detects x86 SDK emulator model")
	check(not production._is_emulator_model_name("Pixel 8"), "Preserves real Android device model")
	check(not production._is_emulator_model_name("iPhone16,1"), "Preserves real iPhone model")
	var env_probe := NativeEnvProbe.new()
	check(not env_probe._is_native_test_environment(), "Clean Android device is not treated as test environment")
	env_probe.stub.test_lab = true
	check(env_probe._is_native_test_environment(), "Firebase Test Lab is treated as test environment")
	env_probe.allow_emu = true
	check(env_probe._is_native_test_environment(), "Test Lab remains suppressed even with emulator override")
	env_probe.stub.test_lab = false
	env_probe.stub.emulator = true
	env_probe.allow_emu = false
	check(env_probe._is_native_test_environment(), "Android emulator is suppressed by default")
	env_probe.allow_emu = true
	check(not env_probe._is_native_test_environment(), "Android emulator override allows explicit telemetry testing")
	env_probe.free()
	production.free()
	collector.free()
	print("Telemetry: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)


func test_native_transport() -> void:
	var setting_exists := ProjectSettings.has_setting("analytics/native_enabled")
	var prior_setting: Variant = ProjectSettings.get_setting("analytics/native_enabled", false)
	var probe := NativeProbe.new()
	ProjectSettings.set_setting("analytics/native_enabled", true)
	check(probe._native_enabled(), "Android production gate accepts enabled setting")
	probe.platform = "ios"
	check(probe._native_enabled(), "iOS production gate accepts enabled setting")
	probe.platform = "unknown"
	check(not probe._native_enabled(), "Desktop cannot impersonate native collector")
	probe.platform = "android"
	probe.client_error("scene_load", "timeout", 15000)
	check(probe.submissions.is_empty() and probe._queue.is_empty(), "Uninitialized native collector never queues or submits")
	ProjectSettings.set_setting("analytics/native_enabled", false)
	probe.set_consent("required")
	check(not probe._can_collect() and probe.submissions.is_empty(), "Disabled Android release flag prevents delivery")
	probe.free()
	ProjectSettings.set_setting("analytics/native_enabled", true)
	probe = NativeProbe.new()
	probe.qa = true
	probe.set_consent("required")
	check(not probe._can_collect() and probe.submissions.is_empty() and probe._install_id.is_empty(), "QA Android prevents delivery and identifier creation")
	probe.free()
	probe = NativeProbe.new()
	probe.set_consent("required")
	probe.menu_ready()
	probe.client_error("scene_load", "timeout", 15000)
	var events: Array[String] = []
	var required_only := true
	for entry: Dictionary in probe._queue:
		events.append(String(entry.payload.event))
		required_only = required_only and entry.payload.consent == "required" and probe._valid_id(str(entry.payload.get("install_id", ""))) and entry.payload.platform == "android" and entry.payload.build == GameConfig.BUILD_ID
	check(events == ["load_start", "session_start", "app_open", "menu_ready", "client_error"], "Native required policy queues real startup/menu/error sequence")
	check(required_only, "Native required policy carries Android/build and valid installation ID without consent claim")
	var diagnostic: Dictionary = probe._queue.back().payload
	check(diagnostic.code == "scene_load" and diagnostic.reason == "timeout" and diagnostic.duration_ms == 15000, "Native scene timeout carries bounded diagnostic context")
	check(probe.submissions.size() == 1 and probe._inflight, "Native queue submits one request at a time")
	var event_id: String = probe.submissions[0].event_id
	probe._completed(HTTPRequest.RESULT_CANT_CONNECT, 0, PackedStringArray(), PackedByteArray())
	check(not probe._inflight and probe._queue.size() == 5 and probe._retry_at > Time.get_ticks_msec(), "Transport failure schedules bounded retry without dropping event")
	probe._flush()
	check(probe.submissions.size() == 1, "Retry delay prevents premature native request")
	probe._retry_at = 0
	probe._flush()
	check(probe.submissions.size() == 2 and probe.submissions[1].event_id == event_id, "Native retry submits same deduplication identity")
	probe._completed(HTTPRequest.RESULT_SUCCESS, 204, PackedStringArray(), PackedByteArray())
	check(probe._queue.size() == 4 and probe._queue[0].payload.event == "session_start", "HTTP 204 advances native queue")
	probe._flush()
	check(probe.submissions.size() == 3 and probe.submissions[2].event == "session_start", "Next native payload submits after success")
	var stable_id := probe._install_id
	var stable_session := probe._session_id
	probe.set_consent("off")
	check(probe._install_id == stable_id and probe._session_id == stable_session, "Legacy Off setter cannot reset required identity/session")
	var reopened := NativeProbe.new()
	reopened.set_consent("required")
	check(reopened._install_id == stable_id, "Required installation identity survives collector restart")
	reopened.free()
	probe.free()
	ProjectSettings.set_setting("analytics/native_enabled", prior_setting if setting_exists else null)


func test_policy_migration() -> void:
	for previous: String in ["unset", "off", "anonymous", "retention", "required"]:
		var values: Dictionary = {} if previous == "unset" else {"online": {"analytics": previous}}
		check(SettingsManager.migrate_analytics_policy(values), "Policy migration applies to " + previous)
		check(values.online.analytics == "required" and values.analytics_policy.version == 2, "Policy version and required state persisted for " + previous)
		check(values.analytics_policy.previous_choice == previous and values.analytics_policy.policy_source == "publisher_required", "Migration records previous preference without asserting consent for " + previous)
		check(not SettingsManager.migrate_analytics_policy(values), "Policy migration is idempotent for " + previous)
	check(SettingsManager.default_settings().online.analytics == "required", "Fresh settings use required publisher policy")
