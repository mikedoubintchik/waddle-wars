extends Node
## No network or persistent IDs: isolated collector overrides delivery only.
class Collector extends "res://scripts/utilities/telemetry.gd":
	var test_setting := "off"
	var settings_writes := 0
	func _settings_consent() -> String:
		return test_setting
	func _write_settings_consent(value: String) -> void:
		test_setting = value
		settings_writes += 1
	func _ready() -> void:
		pass
	func _can_collect() -> bool:
		return _consent != "off"
	func _flush() -> void:
		pass
	func _forget_install_id() -> void:
		pass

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
	var collector := Collector.new()
	collector._consent = "anonymous"
	collector._session_id = collector._new_id()
	check(collector._valid_id(collector._session_id), "Cryptographic ID is 32 hex characters")
	check(not collector._valid_id("person@example.com"), "IDs reject personal strings")
	collector.run_started("race")
	check(collector._queue.size() == 1, "First run emits one start")
	var start: Dictionary = collector._queue[0].payload
	check(not start.has("install_id"), "Anonymous events omit persistent identity")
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
	collector._consent = "off"
	collector._record("app_open")
	check(collector._queue.is_empty(), "Off consent suppresses events")
	collector._consent = "retention"
	collector._install_id = collector._new_id()
	collector._record("app_open")
	check(collector._queue[0].payload.install_id == collector._install_id, "Retention consent supplies random installation ID")
	collector._queue.clear()
	collector.commerce_event("purchase_verified", "founder")
	check(collector._queue.is_empty(), "Client cannot claim verified purchases")
	collector.commerce_event("purchase_attempt", "person@example.com")
	check(collector._queue.is_empty(), "Commerce product rejects arbitrary personal text")
	collector._queue.clear()
	collector._consent = "anonymous"
	collector.run_started("runner")
	var prior_session := collector._session_id
	var prior_run := collector._run_id
	collector._pause_clock(1000)
	collector._pause_clock(2000)
	collector._resume_clock(6000)
	check(collector._session_id == prior_session and collector._run_id == prior_run, "Background preserves session/run pairing")
	check(collector._run_paused_ms == 5000 and collector._background_started == -1, "Background time excluded once, without duplicate pauses")
	collector.set_consent("off")
	check(collector._queue.is_empty() and collector._run_id.is_empty(), "Opt-out clears queued and active run data")
	collector.run_ended("completed")
	check(collector._queue.is_empty(), "Consent change never creates an unmatched end")
	collector.set_consent("anonymous")
	collector._queue.clear()
	collector.run_started("runner")
	check(collector._queue.size() == 1 and collector._queue[0].payload.event == "run_start", "First run after consent change does not claim replay")
	check(collector._session_id != prior_session, "Consent change rotates session identity")
	collector._on_web_consent_changed(["off"])
	check(collector._consent == "off" and collector._run_id.is_empty() and collector._queue.is_empty(), "Cross-tab Off immediately censors active run and queue")
	collector._on_web_consent_changed(["anonymous"])
	check(collector._consent == "anonymous" and collector.test_setting == "anonymous", "Cross-tab Basic repairs local collector and visible setting")
	var synced_session := collector._session_id
	var synced_writes := collector.settings_writes
	collector.run_started("runner")
	var synced_run := collector._run_id
	collector._on_web_consent_changed(["anonymous"])
	check(collector._session_id == synced_session and collector._run_id == synced_run and collector.settings_writes == synced_writes, "Repeated consent callback cannot reset session/run or recurse")
	collector._on_web_consent_changed(["invalid"])
	check(collector._consent == "anonymous" and collector._run_id == synced_run, "Invalid browser consent is ignored")
	collector._queue.clear()
	check(collector.commerce_event("shop_view", "cozy_expedition"), "Shop view reports accepted collection")
	check(collector.commerce_event("purchase_verification_pending", "cozy_expedition"), "Verification uncertainty has separate event")
	check(collector._queue[1].payload.event == "purchase_verification_pending", "Verification uncertainty never reports payment failure")
	collector.set_consent("off")
	check(not collector.commerce_event("shop_view", "cozy_expedition"), "Off shop view cannot poison dedup cache")
	collector.set_consent("anonymous")
	collector._queue.clear()
	collector.menu_ready()
	check(collector._queue.size() == 1 and collector._queue[0].payload.has("duration_ms"), "Initial native menu readiness carries load duration")
	collector.set_consent("off")
	collector.set_consent("anonymous")
	var resumed_events: Array[String] = []
	var resumed_menu: Dictionary = {}
	for entry: Dictionary in collector._queue:
		resumed_events.append(String(entry.payload.event))
		if entry.payload.event == "menu_ready":
			resumed_menu = entry.payload
	check(not resumed_events.has("load_start"), "Post-ready consent change never invents a native load start")
	check(not resumed_menu.is_empty() and not resumed_menu.has("duration_ms"), "Post-ready native menu event excludes synthetic load duration")
	var production: Node = load("res://scripts/utilities/telemetry.gd").new()
	check(production._is_qa(), "Headless QA is excluded")
	check(not production._native_enabled(), "Native collection is gated")
	production.free()
	collector.free()
	print("Telemetry: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
