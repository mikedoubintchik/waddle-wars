extends Node
const Guest = preload("res://scripts/network/guest_leaderboard.gd")
const BoardEnvironment = preload("res://scripts/network/leaderboard_environment.gd")

class ClientFixture extends "res://scripts/network/leaderboard_client.gd":
	var automatic_allowed := true
	func can_sign_in() -> bool:
		return false
	var requests: Array[Dictionary] = []
	func _ready() -> void:
		set_process(false)
	func local_board_value(_mode: String, _course: String) -> int:
		return 98765
	func _automatic_leaderboard_allowed() -> bool:
		return automatic_allowed and leaderboard_enabled()
	func _guest_request(method: String, suffix: String, body: String, token: String, cb: Callable) -> void:
		requests.append({"method": method, "suffix": suffix, "body": body, "token": token, "callback": cb})

var passed := 0
var failed := 0
var requests: Array[Dictionary] = []
var allowed := true
var notices := 0

func check(label: String, value: bool) -> void:
	if value:
		passed += 1
	else:
		failed += 1
		push_error("[guest-leaderboard] " + label)

func identity() -> Dictionary:
	return {"guest_id": "test-only-guest", "name": "Penguin-ABCDEF123456", "token": "wwg_" + "a".repeat(64)}

func request(method: String, suffix: String, body: String, token: String, cb: Callable) -> void:
	requests.append({"method": method, "suffix": suffix, "body": body, "token": token, "callback": cb})

func changed() -> void:
	notices += 1

func _ready() -> void:
	check("default staging", BoardEnvironment.select("", false, false, "play.waddlewars.io") == "staging")
	check("production requires explicit release setting", BoardEnvironment.select("production", false, false, "play.waddlewars.io") == "production")
	check("editor forces staging", BoardEnvironment.select("production", true, false, "") == "staging")
	check("debug forces staging", BoardEnvironment.select("production", false, true, "") == "staging")
	check("localhost forces staging", BoardEnvironment.select("production", false, false, "localhost") == "staging")
	check("loopback forces staging", BoardEnvironment.select("production", false, false, "127.0.0.1") == "staging")
	check("unknown configuration fails staging", BoardEnvironment.select("prod", false, false, "") == "staging")
	var native_view := ClientFixture._native_board_view({"entries": [
		{"rank": 1, "value": 500, "name": "Penguin-ABCDEF123456", "is_me": true},
		{"rank": 2, "value": 400, "name": "Private legacy handle"},
		{"rank": 3, "value": 300, "name": "Penguin-abcdef123456"}], "me": {"rank": 1, "value": 500}})
	check("native generated guest name preserved", native_view["entries"][0]["name"] == "Penguin-ABCDEF123456")
	check("native guest self marker preserved", native_view["entries"][0]["is_me"] == true and native_view["me"]["rank"] == 1)
	check("native legacy names remain anonymous", native_view["entries"][1]["name"] == "Penguin #2")
	check("native only strict generated names preserved", native_view["entries"][2]["name"] == "Penguin #3")
	var guest := Guest.new("staging")
	guest.persist_enabled = false
	var prod := Guest.new("production")
	prod.persist_enabled = false
	check("environment files separate", guest.path != prod.path)
	var persistence_path := "user://guest_leaderboard_fixture_staging.json"
	var persisted := Guest.new("staging", persistence_path)
	persisted.state.merge(identity(), true)
	persisted.remember(321)
	var restored := Guest.new("staging", persistence_path)
	restored.load_state()
	check("credential and outbox survive relaunch", restored.state["best"] == 321 and restored.state["token"] == identity()["token"])
	var wrong_env := Guest.new("production", persistence_path)
	wrong_env.load_state()
	check("cross environment credential rejected", wrong_env.state["token"] == "" and wrong_env.state["best"] == 0)
	DirAccess.remove_absolute(persistence_path)
	check("valid server credential", Guest.valid_identity(identity()))
	check("Clerk token rejected as guest", not Guest.valid_identity({"guest_id": "x", "name": "Penguin-ABCDEF123456", "token": "a.b.c"}))
	check("arbitrary public name rejected", not Guest.valid_identity({"guest_id": "x", "name": "Custom", "token": identity()["token"]}))
	check("invalid score rejected", not guest.remember(-1) and not guest.remember(1000000001))
	guest.remember(125)
	guest.remember(70)
	check("best only outbox", guest.state["best"] == 125 and guest.status() == "pending")
	allowed = false
	guest.flush(request, func() -> bool: return allowed, changed)
	check("disabled prevents registration", requests.is_empty() and guest.status() == "pending")
	allowed = true
	guest.flush(request, func() -> bool: return allowed, changed)
	check("one registration without Clerk token", requests.size() == 1 and requests[0]["suffix"] == "/api/guests" and requests[0]["token"] == "")
	guest.flush(request, func() -> bool: return allowed, changed)
	check("inflight deduplicated", requests.size() == 1)
	requests[0]["callback"].call(true, identity())
	check("one score after registration", requests.size() == 2 and requests[1]["suffix"] == "/api/scores")
	var payload: Dictionary = JSON.parse_string(requests[1]["body"])
	check("only runner and no claimed environment/name", payload == {"mode": "runner", "course": "runner", "value": 125.0})
	check("guest token separate", requests[1]["token"] == identity()["token"])
	guest.remember(200)
	requests[1]["callback"].call(true, {"ok": true, "improved": true, "best": 125.0, "rank": 2.0, "name": identity()["name"]})
	check("integral JSON floats accepted", guest.state["posted"] == 125)
	check("stronger inflight best remains pending without loop", guest.status() == "pending" and requests.size() == 2)
	guest.flush(request, func() -> bool: return allowed, changed)
	check("retry reuses identity", requests.size() == 3 and requests[2]["suffix"] == "/api/scores")
	requests[2]["callback"].call(false, {"error": "network_unavailable"})
	check("offline preserves best no polling", guest.state["best"] == 200 and guest.status() == "pending" and requests.size() == 3)
	guest.flush(request, func() -> bool: return allowed, changed)
	requests[3]["callback"].call(false, {"error": "guest_token_invalid"})
	check("invalid token retires only credential", guest.state["token"] == "" and guest.state["best"] == 200 and guest.state["posted"] == 0)
	check("token failure no immediate reregister", requests.size() == 4)
	guest.flush(request, func() -> bool: return allowed, changed)
	allowed = false
	requests[4]["callback"].call(true, identity())
	check("toggle off during registration stops score", requests.size() == 5 and guest.state["token"] == "" and not guest.busy)
	check("fractional score rejected", not Guest.valid_number(125.5, 1, 1000))
	var client := ClientFixture.new()
	add_child(client)
	client._guest = Guest.new("staging")
	client._guest.persist_enabled = false
	client._guest_launch_flush()
	check("launch never seeds private historical best", client.requests.is_empty() and client._guest.state["best"] == 0 and client._guest.status() == "idle")
	check("empty launch creates no guest credential", client._guest.state["token"] == "")
	var pending_launch := ClientFixture.new()
	add_child(pending_launch)
	pending_launch._guest = Guest.new("staging")
	pending_launch._guest.persist_enabled = false
	pending_launch._guest.remember(275)
	pending_launch._guest_launch_flush()
	check("existing new-run outbox retries at launch", pending_launch.requests.size() == 1 and pending_launch._guest.state["best"] == 275)
	pending_launch.requests[0]["callback"].call(false, {"error": "network_unavailable"})
	pending_launch._guest_launch_flush()
	check("launch flush bounded to one attempt", pending_launch.requests.size() == 1 and pending_launch._guest.status() == "pending")
	pending_launch.queue_free()
	client.automatic_allowed = false
	client.submit_completed_run("runner", "runner", 150)
	check("synthetic automatic suppression", client.requests.is_empty())
	client.automatic_allowed = true
	client.submit_completed_run("daily", "daily", 150)
	client.submit_completed_run("time", "glacier", 15000)
	check("DailyTrail and races excluded", client.requests.is_empty())
	client.submit_completed_run("runner", "runner", 150)
	check("signedout native eligible without can_signin", client.requests.size() == 1)
	check("guest credential never overwrites account token", client._token == "" and not client.signed_in)
	client.requests[0]["callback"].call(true, identity())
	check("generated local display", client.player_display_name() == identity()["name"])
	client.requests[1]["callback"].call(true, {"ok": true, "improved": true, "best": 150, "rank": 1, "name": identity()["name"]})
	check("existing status API supports guest", client.score_submission_status("runner", "runner") == "posted" and client.posted_score_value("runner", "runner") == 150)
	client.queue_free()
	print("[guest-leaderboard] %d passed, %d failed" % [passed, failed])
	get_tree().quit(1 if failed else 0)
