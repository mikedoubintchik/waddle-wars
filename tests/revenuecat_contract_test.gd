extends Node
## Isolated shared-client contract test. Provider UI/network acceptance is
## recorded separately; this fixture deliberately supplies SDK/backend results.

const Adapter = preload("res://scripts/commerce/revenuecat_adapter.gd")

class SDKFixture extends Node:
	var calls: Array[Dictionary] = []
	func request(operation: String, data: Dictionary, complete: Callable) -> void:
		calls.append({"operation": operation, "data": data.duplicate(true), "complete": complete})
	func deliver(index: int, ok: bool, payload: Dictionary = {}) -> void:
		calls[index]["complete"].call(ok, payload)

class ClientFixture extends "res://scripts/commerce/commerce_client.gd":
	var auth: Dictionary = {}
	var backend: Array[Dictionary] = []
	var adapters: Array[SDKFixture] = []
	func _ready() -> void:
		set_process(false)
	func _uses_revenuecat() -> bool:
		return true
	func _auth_context() -> Dictionary:
		return auth.duplicate()
	func identity(user: String, epoch: int = 0) -> void:
		auth = {"user_id": user, "token": "fixture-token", "session_epoch": epoch} if not user.is_empty() else {}
		_on_auth_changed()
	func _new_revenuecat_adapter() -> Node:
		var sdk := SDKFixture.new()
		adapters.append(sdk)
		return sdk
	func _dispatch_request(method: String, path: String, body: Dictionary, _token: String, complete: Callable) -> void:
		backend.append({"method": method, "path": path, "body": body.duplicate(true), "complete": complete})
	func deliver(index: int, ok: bool, payload: Dictionary) -> void:
		backend[index]["complete"].call(ok, payload)

class TransportFixture extends Adapter:
	var sent: Dictionary = {}
	func _dispatch(payload: Dictionary) -> void:
		sent = payload.duplicate(true)

class JavaCapabilityFixture extends RefCounted:
	var available := true
	var queries: Array[String] = []
	func has_java_method(method: String) -> bool:
		queries.append(method)
		return available and method == "dispatch"

class NativeDispatchFixture extends RefCounted:
	signal completed(serialized: String)
	var sent: Dictionary = {}
	func dispatch(serialized: String) -> void:
		sent = JSON.parse_string(serialized)
		completed.emit(JSON.stringify({"request_id": sent["request_id"], "ok": true}))

var _passed := 0
var _failed := 0


func _ready() -> void:
	var identity := String(ProjectSettings.get_setting("application/config/custom_user_dir_name", ""))
	if not GameConfig.is_headless() or not identity.begins_with("waddle-revenuecat-contract-"):
		push_error("RevenueCat contract requires an isolated headless test save")
		get_tree().quit(2)
		return
	ProjectSettings.set_setting("commerce/revenuecat_test_mode", true)
	var saved := SaveManager.data.duplicate(true)
	SaveManager.data = SaveManager.default_save()
	SaveManager.set_value("fish", 123)
	SaveManager.set_value("unlocked_cosmetics", ["body_classic", "hat_beanie"])
	_test_flow()
	_test_identity_races()
	_test_config_gates()
	_test_bridge_duplicate()
	_test_native_capability()
	SaveManager.data = saved
	await get_tree().process_frame
	await get_tree().process_frame
	print("[revenuecat-contract] %d passed, %d failed" % [_passed, _failed])
	get_tree().quit(1 if _failed else 0)


func _config(owner: String = "A") -> Dictionary:
	return {"provider": "revenuecat", "mode": "test", "app_user_id": owner,
		"api_key": "test_fixture_public", "offering_id": "test_cosmetics",
		"products": {"cozy_expedition": "test.cozy_expedition"}}


func _client() -> ClientFixture:
	var client := ClientFixture.new()
	add_child(client)
	client.identity("A")
	return client


func _prime(client: ClientFixture) -> SDKFixture:
	client.refresh_store()
	client.deliver(0, true, _config())
	var sdk := client.adapters[0]
	sdk.deliver(0, true)
	sdk.deliver(1, true, {"prices": {"cozy_expedition": "$2.99", "unknown": "$0.00"}})
	client.deliver(1, true, {"product_ids": [], "verified_at": "fixture"})
	return sdk


func _test_flow() -> void:
	var client := _client()
	var sdk := _prime(client)
	_check(client.backend[0]["path"] == "/revenuecat/config", "shared client requests authenticated configuration")
	_check(sdk.calls[0]["operation"] == "configure" and sdk.calls[1]["operation"] == "offerings", "same SDK protocol configures and retrieves offerings")
	_check(client.can_purchase("cozy_expedition") and client.prices.size() == 1, "only known priced packages become purchasable")
	_check(not client.checkout_prepared_for("cozy_expedition"), "RevenueCat does not use legacy fake checkout URL")
	client.purchase("cozy_expedition")
	_check(sdk.calls[2]["operation"] == "purchase" and client.busy, "Buy directly invokes SDK purchase popup")
	sdk.deliver(2, false, {"cancelled": true})
	_check(not client.busy and not client.owns_product("cozy_expedition") and client.backend.size() == 2, "cancel grants nothing and sends no reconciliation")
	client.purchase("cozy_expedition")
	sdk.deliver(3, false, {"error": "purchase_pending"})
	_check(not client.owns_product("cozy_expedition") and client.backend.size() == 2, "SDK pending or failure grants nothing")
	client.purchase("cozy_expedition")
	sdk.deliver(4, true, {"customer_info": {"product_ids": ["cozy_expedition"]}})
	_check(client.busy and not client.owns_product("cozy_expedition"), "successful SDK CustomerInfo cannot unlock before backend")
	_check(client.backend[2]["path"] == "/revenuecat/reconcile" and client.backend[2]["body"] == {"product_id": "cozy_expedition"}, "purchase requests authoritative reconciliation")
	client.deliver(2, true, {"product_ids": ["cozy_expedition"], "verified_at": "server"})
	_check(client.owns_product("cozy_expedition") and not client.can_purchase("cozy_expedition"), "verified server ownership applies and blocks duplicate Buy")
	_check(Progression.get_fish() == 123 and "scarf_red" not in Progression.unlocked_cosmetics(), "verified purchase preserves earned wallet and unlock list")
	client.restore_purchases()
	_check(sdk.calls[5]["operation"] == "restore", "Restore invokes provider SDK")
	sdk.deliver(5, true, {"customer_info": {"product_ids": []}})
	_check(client.owns_product("cozy_expedition"), "SDK empty restore cannot revoke cached verified ownership")
	client.deliver(3, false, {"error": "network_unavailable"})
	_check(client.owns_product("cozy_expedition") and not client.busy, "backend outage preserves previous verified grants")
	client.restore_purchases()
	sdk.deliver(6, true)
	client.deliver(4, true, {"product_ids": [], "verified_at": "refund"})
	_check(not client.owns_product("cozy_expedition"), "authoritative empty snapshot revokes refunded purchase")
	_check(Progression.get_fish() == 123 and "hat_beanie" in Progression.unlocked_cosmetics(), "revoke preserves fish-earned items")
	client.queue_free()


func _test_identity_races() -> void:
	var client := _client()
	var sdk := _prime(client)
	client.purchase("cozy_expedition")
	client.identity("B")
	sdk.deliver(2, true, {"customer_info": {"product_ids": ["cozy_expedition"]}})
	_check(client.backend.size() == 2 and not client.owns_product("cozy_expedition"), "account switch ignores retired SDK completion")
	client.queue_free()
	client = _client()
	sdk = _prime(client)
	client.purchase("cozy_expedition")
	sdk.deliver(2, true)
	client.identity("B")
	client.deliver(2, true, {"product_ids": ["cozy_expedition"]})
	_check(not client.owns_product("cozy_expedition") and not client.store_available, "account switch rejects in-flight backend grant")
	client.queue_free()
	client = _client()
	client.refresh_store()
	client.identity("A", 2)
	client.deliver(0, true, _config())
	_check(client.adapters.is_empty(), "same-owner replacement session rejects old config callback")
	client.queue_free()


func _test_config_gates() -> void:
	var client := _client()
	_check(client._valid_revenuecat_config(_config()), "explicit test build accepts public Test Store config")
	_check(not client._valid_revenuecat_config(_config("B")), "configuration cannot select another account")
	ProjectSettings.set_setting("commerce/revenuecat_test_mode", false)
	_check(not client._valid_revenuecat_config(_config()), "Test Store key rejected without explicit test-build setting")
	ProjectSettings.set_setting("commerce/revenuecat_test_mode", true)
	var config := _config()
	config["api_key"] = "sk_fixture_secret"
	_check(not client._valid_revenuecat_config(config), "secret API keys rejected from client configuration")
	config = _config()
	config["products"]["all_cosmetics"] = "test.all"
	_check(not client._valid_revenuecat_config(config), "unknown product mapping rejected")
	client.queue_free()


func _test_bridge_duplicate() -> void:
	var adapter := TransportFixture.new()
	var results: Array[Dictionary] = []
	adapter.request("purchase", {"product_id": "cozy_expedition"}, func(ok: bool, payload: Dictionary) -> void:
		results.append({"ok": ok, "payload": payload}))
	var response := JSON.stringify({"request_id": adapter.sent["request_id"], "ok": true})
	adapter._on_response(response)
	adapter._on_response(response)
	_check(results.size() == 1, "bridge duplicate callback delivered once")
	adapter.free()


func _test_native_capability() -> void:
	var adapter := Adapter.new()
	var java := JavaCapabilityFixture.new()
	adapter._native = java
	_check(not java.has_method("dispatch") and adapter._native_dispatch_available(),
		"Java-only dispatch capability accepted outside Object's method table")
	_check(java.queries == ["dispatch"], "Java capability queries exact bridge method")
	java.available = false
	_check(not adapter._native_dispatch_available(), "missing Java dispatch fails closed")
	var results: Array[Dictionary] = []
	adapter.request("configure", {"config": _config()}, func(ok: bool, payload: Dictionary) -> void:
		results.append({"ok": ok, "payload": payload}))
	_check(results.size() == 1 and not results[0]["ok"] \
		and results[0]["payload"].get("error") == "sdk_unavailable", "unsupported native bridge returns unavailable once")
	var native := NativeDispatchFixture.new()
	adapter._native = native
	native.completed.connect(adapter._on_response)
	_check(adapter._native_dispatch_available(), "ordinary Apple-style native dispatch remains available")
	results.clear()
	adapter.request("configure", {"config": _config()}, func(ok: bool, payload: Dictionary) -> void:
		results.append({"ok": ok, "payload": payload}))
	_check(native.sent.get("operation") == "configure" and native.sent.get("config") == _config() \
		and results.size() == 1 and results[0]["ok"], "native dispatch preserves JSON protocol and completion")
	adapter._native = null
	_check(not adapter._native_dispatch_available(), "absent native singleton fails closed")
	adapter.free()


func _check(ok: bool, label: String) -> void:
	if ok:
		_passed += 1
	else:
		_failed += 1
		push_error(label)
