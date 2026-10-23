extends Node
## One JSON protocol for the official RevenueCat web, Apple and Android SDKs.
## SDK responses are purchase signals only. CommerceClient obtains grants from
## its authenticated backend; CustomerInfo never changes the game's save here.

const SDK_TIMEOUT := 90.0
const PURCHASE_TIMEOUT := 600.0
var _sequence := 0
var _pending: Dictionary = {}
var _web_callback: JavaScriptObject
var _native: Object


func _ready() -> void:
	set_process(false)
	if OS.has_feature("web"):
		_web_callback = JavaScriptBridge.create_callback(_on_web_response)
	elif Engine.has_singleton("WaddleRevenueCat"):
		_native = Engine.get_singleton("WaddleRevenueCat")
		if _native.has_signal("completed"):
			_native.connect("completed", _on_response)


func _exit_tree() -> void:
	_pending.clear()
	if is_instance_valid(_native) and _native.is_connected("completed", _on_response):
		_native.disconnect("completed", _on_response)
	_native = null
	_web_callback = null


func request(operation: String, data: Dictionary, complete: Callable) -> void:
	if operation not in ["configure", "offerings", "purchase", "restore", "customer_info"]:
		complete.call(false, {"error": "invalid_operation"})
		return
	_sequence += 1
	# Object instance identity prevents a retired adapter's native callback from
	# matching the first request of the replacement account's adapter.
	var request_id := "%s:%s" % [get_instance_id(), _sequence]
	var payload := data.duplicate(true)
	payload["request_id"] = request_id
	payload["operation"] = operation
	_pending[request_id] = complete
	_dispatch(payload)
	if _pending.has(request_id) and is_inside_tree():
		var timeout := PURCHASE_TIMEOUT if operation in ["purchase", "restore"] else SDK_TIMEOUT
		get_tree().create_timer(timeout).timeout.connect(func() -> void:
			_on_response(JSON.stringify({"request_id": request_id, "ok": false, "error": "sdk_timeout"})))


func _dispatch(payload: Dictionary) -> void:
	if OS.has_feature("web"):
		var sdk := JavaScriptBridge.get_interface("WaddleRevenueCat")
		if sdk != null and _web_callback != null:
			sdk.dispatch(JSON.stringify(payload), _web_callback)
			return
	elif _native_dispatch_available():
		_native.call("dispatch", JSON.stringify(payload))
		return
	_on_response(JSON.stringify({"request_id": payload["request_id"], "ok": false, "error": "sdk_unavailable"}))


func _native_dispatch_available() -> bool:
	if not is_instance_valid(_native):
		return false
	# Android JNISingleton registers Java methods outside Object's method table.
	# Apple singletons expose ordinary Godot methods.
	return _native.has_method("dispatch") or (_native.has_method("has_java_method") \
		and bool(_native.call("has_java_method", "dispatch")))


func _on_web_response(arguments: Array) -> void:
	if arguments.size() == 1:
		_on_response(String(arguments[0]))


func _on_response(serialized: String) -> void:
	var value: Variant = JSON.parse_string(serialized)
	if not value is Dictionary or not value.get("request_id") is String or not value.get("ok") is bool:
		return
	var request_id := String(value["request_id"])
	if not _pending.has(request_id):
		return
	var callback: Callable = _pending[request_id]
	_pending.erase(request_id)
	callback.call(bool(value["ok"]), value)
