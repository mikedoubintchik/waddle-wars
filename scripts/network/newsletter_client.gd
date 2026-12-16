class_name NewsletterClient
extends Node
## Optional Penguin Club newsletter opt-in transport.
## Sends email + explicit consent + source to the Worker double-opt-in endpoint.

signal completed(ok: bool, message: String)

const ENDPOINT := "https://waddlewars.io/api/newsletter/subscribe"
const TIMEOUT := 16.0

var busy := false
var _http: HTTPRequest
## Optional test hook: func(url: String, headers: PackedStringArray, body: String) -> Dictionary
## Returning {"code": 200, "body": {"ok": true, "message": "..."}}.
var request_override: Callable = Callable()


static func platform_source() -> String:
	if OS.has_feature("ios"):
		return "ios"
	if OS.has_feature("android"):
		return "android"
	return "web_app"


static func validation_error(email: String, consent: bool) -> String:
	var address := email.strip_edges()
	if address.is_empty():
		return "Enter your email address."
	var format := RegEx.create_from_string("^[^\\s@]+@[^\\s@]+\\.[^\\s@]+$")
	if address.length() > 254 or format.search(address) == null:
		return "Please enter a valid email address."
	if not consent:
		return "Please check the opt-in box to join updates."
	return ""


func submit(email: String, consent: bool) -> void:
	if busy:
		return
	var invalid := validation_error(email, consent)
	if not invalid.is_empty():
		completed.emit(false, invalid)
		return
	busy = true
	var headers := PackedStringArray(["Content-Type: application/json"])
	# Browsers set Origin themselves; native clients send the game origin.
	if not OS.has_feature("web"):
		headers.append("Origin: https://play.waddlewars.io")
	var payload := {
		"email": email.strip_edges(),
		"consent": true,
		"source": platform_source(),
	}
	var body_json := JSON.stringify(payload)
	if request_override.is_valid():
		var override_result: Variant = request_override.call(ENDPOINT, headers, body_json)
		var resp: Dictionary = override_result if override_result is Dictionary else {}
		var code := int(resp.get("code", 500))
		var resp_bytes := JSON.stringify(resp.get("body", {})).to_utf8_buffer()
		_received(int(resp.get("result", HTTPRequest.RESULT_SUCCESS)), code, PackedStringArray(), resp_bytes)
		return
	_http = HTTPRequest.new()
	_http.process_mode = Node.PROCESS_MODE_ALWAYS
	_http.timeout = TIMEOUT
	_http.max_redirects = 0
	add_child(_http)
	_http.request_completed.connect(_received)
	var error := _http.request(ENDPOINT, headers, HTTPClient.METHOD_POST, body_json)
	if error != OK:
		_finish(false, "Could not connect right now. Please try again.")


func _received(result: int, code: int, _headers: PackedStringArray, bytes: PackedByteArray) -> void:
	var parser := JSON.new()
	var parsed: Variant = parser.data if not bytes.is_empty() and parser.parse(bytes.get_string_from_utf8()) == OK else null
	if result == HTTPRequest.RESULT_SUCCESS and code == 200 and parsed is Dictionary \
			and parsed.get("ok", false) == true:
		var msg := String(parsed.get("message", "Check your inbox to confirm your signup."))
		_finish(true, msg)
		return
	var server_error := String(parsed.get("error", "")) if parsed is Dictionary else ""
	if code == 429:
		_finish(false, "Too many attempts. Wait a minute, then try again.")
	elif code == 400 and not server_error.is_empty():
		_finish(false, server_error)
	else:
		_finish(false, "Could not sign up right now. Please try again later.")


func _finish(ok: bool, message: String) -> void:
	if is_instance_valid(_http):
		_http.queue_free()
	_http = null
	busy = false
	completed.emit(ok, message)
