extends RefCounted
## Credential and best-only outbox live outside SaveManager/cloud exports.
var environment: String
var path: String
var state: Dictionary = {"guest_id": "", "name": "", "token": "", "best": 0, "posted": 0}
var busy := false
var last_reply: Dictionary = {}
var persist_enabled := true

func _init(selected: String = "staging", file_override: String = "") -> void:
	environment = "production" if selected == "production" else "staging"
	path = file_override if not file_override.is_empty() else "user://leaderboard_guest_%s.json" % environment

static func valid_identity(data: Dictionary) -> bool:
	var token := String(data.get("token", ""))
	var name := String(data.get("name", ""))
	var regex := RegEx.new()
	regex.compile("^wwg_[0-9a-f]{64}$")
	if regex.search(token) == null or String(data.get("guest_id", "")).is_empty(): return false
	regex.compile("^Penguin-[0-9A-F]{12}$")
	return regex.search(name) != null

func load_state() -> void:
	if not persist_enabled or not FileAccess.file_exists(path): return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary or parsed.get("environment") != environment: return
	state["best"] = clampi(int(parsed.get("best", 0)), 0, 1000000000)
	state["posted"] = clampi(int(parsed.get("posted", 0)), 0, int(state["best"]))
	if valid_identity(parsed):
		for key: String in ["guest_id", "name", "token"]: state[key] = parsed[key]

func save_state() -> void:
	if not persist_enabled: return
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		var payload := state.duplicate()
		payload["environment"] = environment
		file.store_string(JSON.stringify(payload))

func remember(value: int) -> bool:
	if value < 1 or value > 1000000000: return false
	state["best"] = maxi(value, int(state["best"]))
	save_state()
	return true

func status() -> String:
	if busy: return "posting"
	if int(state["best"]) > int(state["posted"]): return "pending"
	return "posted" if int(state["posted"]) > 0 else "idle"

## At most one registration and one score per trigger. Failure never polls.
func flush(request: Callable, allowed: Callable, changed: Callable, completion: Callable = Callable()) -> void:
	if busy or not allowed.call() or status() != "pending":
		if completion.is_valid(): completion.call(false, {"error": "no pending score"})
		return
	busy = true
	if changed.is_valid(): changed.call()
	if valid_identity(state):
		_post(request, allowed, changed, completion)
		return
	request.call("POST", "/api/guests", "{}", "", func(ok: bool, reply: Dictionary) -> void:
		if not allowed.call() or not ok or not valid_identity(reply):
			_finish(false, {"error": "guest_unavailable"}, changed, completion)
			return
		for key: String in ["guest_id", "name", "token"]: state[key] = reply[key]
		save_state()
		_post(request, allowed, changed, completion))

static func valid_number(value: Variant, minimum: int, maximum: int) -> bool:
	return (value is int or value is float) and is_finite(float(value)) \
		and float(value) == floor(float(value)) and float(value) >= minimum and float(value) <= maximum

func _post(request: Callable, allowed: Callable, changed: Callable, completion: Callable) -> void:
	if not allowed.call():
		_finish(false, {"error": "leaderboard_disabled"}, changed, completion)
		return
	var submitted := int(state["best"])
	request.call("POST", "/api/scores", JSON.stringify({"mode": "runner", "course": "runner", "value": submitted}),
		String(state["token"]), func(ok: bool, reply: Dictionary) -> void:
		if not allowed.call():
			_finish(false, {"error": "leaderboard_disabled"}, changed, completion)
			return
		var valid: bool = ok and reply.get("ok") == true and reply.get("improved") is bool \
			and valid_number(reply.get("best"), submitted, 1000000000) \
			and valid_number(reply.get("rank"), 1, 1000000000) and reply.get("name") == state["name"]
		if valid:
			state["posted"] = maxi(int(state["posted"]), int(reply["best"]))
			state["best"] = maxi(int(state["best"]), int(state["posted"]))
			last_reply = reply.duplicate()
		elif reply.get("error") == "guest_token_invalid":
			for key: String in ["guest_id", "name", "token"]: state[key] = ""
			state["posted"] = 0
		save_state()
		_finish(valid, reply if valid else {"error": "guest_unavailable"}, changed, completion))

func _finish(ok: bool, reply: Dictionary, changed: Callable, completion: Callable) -> void:
	busy = false
	if changed.is_valid(): changed.call()
	if completion.is_valid(): completion.call(ok, reply)
