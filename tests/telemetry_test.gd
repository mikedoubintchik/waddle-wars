extends Node
## No network or persistent IDs: isolated collector overrides delivery only.
class Collector extends "res://scripts/utilities/telemetry.gd":
	func _ready() -> void:
		pass
	func _can_collect() -> bool:
		return _consent != "off"
	func _flush() -> void:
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
	collector.run_ended("completed", 100.0, 45, 3)
	var end: Dictionary = collector._queue[1].payload
	check(end.run_id == start.run_id and end.duration_ms >= 0, "Run end pairs with start and elapsed time")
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
	var production: Node = load("res://scripts/utilities/telemetry.gd").new()
	check(production._is_qa(), "Headless QA is excluded")
	check(not production._native_enabled(), "Native collection is gated")
	production.free()
	collector.free()
	print("Telemetry: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
