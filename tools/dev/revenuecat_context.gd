extends "res://scripts/commerce/commerce_client.gd"
## Local identity/transport only. Purchase, restore and ownership use the shared
## production CommerceClient and official RevenueCat SDK. No grant simulator.

var _local_context: Dictionary = {}
var _context_enabled := false

func _ready() -> void:
	_context_enabled = OS.has_feature("web") and bool(ProjectSettings.get_setting("commerce/revenuecat_test_mode", false)) \
		and String(ProjectSettings.get_setting("application/config/custom_user_dir_name", "")) == "waddle-wars-revenuecat-local"
	if _context_enabled:
		var raw: Variant = JavaScriptBridge.eval("JSON.stringify(window.__wwRevenueCatSession || {})", true)
		var parsed: Variant = JSON.parse_string(String(raw))
		if parsed is Dictionary:
			_local_context = parsed
	super._ready()
	if _context_enabled:
		refresh_store()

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
	var origin := String(JavaScriptBridge.eval("location.origin", true))
	if not origin.begins_with("http://127.0.0.1:"):
		complete.call(false, {"error": "unauthorized"})
		return
	var http := HTTPRequest.new()
	http.timeout = 20.0
	add_child(http)
	http.request_completed.connect(func(result: int, code: int, _headers: PackedStringArray, bytes: PackedByteArray) -> void:
		http.queue_free()
		var parsed: Variant = JSON.parse_string(bytes.get_string_from_utf8())
		var payload: Dictionary = parsed if parsed is Dictionary else {"error": "invalid_response"}
		complete.call(result == HTTPRequest.RESULT_SUCCESS and code >= 200 and code < 300, payload))
	var error := http.request(origin + "/commerce" + path,
		PackedStringArray(["Authorization: Bearer " + token, "Content-Type: application/json"]),
		HTTPClient.METHOD_POST if method == "POST" else HTTPClient.METHOD_GET,
		JSON.stringify(body) if method == "POST" else "")
	if error != OK:
		http.queue_free()
		complete.call(false, {"error": "network_unavailable"})

func dev_command(command: Dictionary) -> void:
	if not _context_enabled:
		return
	match String(command.get("action", "")):
		"navigate":
			var page := String(command.get("page", ""))
			if page == "shop":
				SceneRouter.go_to("res://scenes/menus/cosmetic_shop.tscn")
			elif page == "wardrobe":
				SceneRouter.go_to("res://scenes/menus/customize.tscn")
		"restore":
			restore_purchases()
		"refresh":
			refresh_store()
		"clear_purchase_cache":
			if not busy:
				_cache.clear()
				SaveManager.set_value("commerce", {})
				entitlements_changed.emit()
				store_changed.emit()
				_set_status("Local purchase cache cleared. Restore reads RevenueCat ownership.")

func dev_state() -> Dictionary:
	var owned: Array[String] = []
	for product: Dictionary in CommerceCatalog.products():
		if owns_product(String(product["id"])):
			owned.append(String(product["id"]))
	return {"enabled": _context_enabled, "provider": "revenuecat", "account": _local_context.get("account", ""),
		"app_user_id": _local_context.get("app_user_id", ""), "busy": busy, "store_available": store_available,
		"owned_products": owned, "status": status, "prices": prices.duplicate()}
