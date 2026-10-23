extends "res://scripts/commerce/commerce_client.gd"
## Copied into the opt-in local preview only. No HTTP, auth SDK, native billing,
## or external checkout. The independent ledger simulates provider ownership.

const LOCAL_SAVE := "waddle-wars-shop-local"
const LEDGER_PATH := "user://local-commerce-ledger-v1.json"
const LEDGER_TEMP := "user://local-commerce-ledger-v1.tmp"
const WEB_LEDGER_KEY := "waddle-wars-shop-local/ledger-v1"
const LOCAL_NOTICE := "LOCAL TEST · NO CHARGES · "
const OUTCOMES := ["success", "cancel", "pending", "failure"]
const ORDER_STATES := ["prepared", "pending", "active", "cancelled", "failed", "refunded"]

var _local_enabled := false
var _local_account := "A"
var _local_epoch := 0
var _outcome := "success"
var _ledger: Dictionary = {"version": 1, "account": "A", "orders": [], "grant_count": 0}
var _confirmation: Dictionary = {}


func _ready() -> void:
	var save_name := String(ProjectSettings.get_setting("application/config/custom_user_dir_name", ""))
	var fixture := bool(ProjectSettings.get_setting("commerce/local_test_fixture", false)) \
		and GameConfig.is_headless() and save_name.begins_with("waddle-wars-shop-local-test-")
	_local_enabled = bool(ProjectSettings.get_setting("commerce/local_test_mode", false)) \
		and bool(ProjectSettings.get_setting("application/config/use_custom_user_dir", false)) \
		and (save_name == LOCAL_SAVE or fixture)
	if not _local_enabled:
		set_process(false)
		_set_status("Local test adapter disabled: isolated preview configuration required.")
		return
	super._ready()
	refresh_store()


func _reload_cache() -> void:
	if _local_enabled:
		_load_ledger()
	super._reload_cache()


func _auth_context() -> Dictionary:
	if not _local_enabled:
		return {}
	return {"user_id": "local-shop-" + _local_account, "token": "local-test-only-never-transmitted", "session_epoch": _local_epoch}


func payment_platform_supported() -> bool:
	return _local_enabled


func can_purchase(product_id: String) -> bool:
	return _local_enabled and not busy and store_available and signed_in() \
		and not CommerceCatalog.product(product_id).is_empty() and not owns_product(product_id) \
		and _pending_order(product_id).is_empty() and not localized_price(product_id).is_empty()


func refresh_store() -> void:
	if not _local_enabled or busy:
		return
	signed_in()
	busy = true
	store_available = false
	prices.clear()
	_request("GET", "/catalog", {}, func(ok: bool, payload: Dictionary) -> void:
		if not ok:
			busy = false
			_set_status("Local catalog unavailable.")
			store_changed.emit()
			return
		mode = "local_test"
		for product: Dictionary in payload.get("products", []):
			prices[String(product["id"])] = "$%.2f TEST" % (float(product.get("price_minor", 0)) / 100.0)
		_refresh_entitlements(func(accepted: bool) -> void:
			busy = false
			store_available = accepted
			_set_status("Account %s · simulated purchases only." % _local_account if accepted else "Local ownership could not be restored.")
			store_changed.emit()))


func purchase(product_id: String) -> void:
	if not can_purchase(product_id):
		_set_status("Purchase unavailable. Check ownership or resolve the pending test payment.")
		return
	busy = true
	if _checkout_request_id.is_empty() or _last_checkout_product != product_id:
		_checkout_request_id = _uuid_v4()
		_last_checkout_product = product_id
	_request("POST", "/local-checkout", {"product_id": product_id, "request_id": _checkout_request_id},
		func(ok: bool, payload: Dictionary) -> void:
			busy = false
			if ok:
				_checkout_product = product_id
				_checkout_url = "local-test://" + String(payload.get("checkout_id", ""))
				_set_status("Test checkout ready. Continue to payment, then confirm in the local test panel.")
				checkout_ready.emit(_checkout_url, product_id)
			else:
				_set_status("Local checkout could not be prepared. Nothing charged or granted.")
			store_changed.emit())


func open_checkout(product_id: String) -> void:
	if not _local_enabled or not checkout_prepared_for(product_id):
		return
	var order := _order(_checkout_request_id)
	if order.is_empty() or String(order["account"]) != _local_account or String(order["state"]) != "prepared":
		_clear_checkout()
		return
	_confirmation = {"checkout_id": String(order["id"]), "product_id": product_id,
		"account": _local_account, "name": String(CommerceCatalog.product(product_id).get("name", product_id)),
		"price": localized_price(product_id), "stage": "confirm"}
	_set_status("Confirm or cancel in the local test panel. No real payment will occur.")
	store_changed.emit()


func restore_purchases() -> void:
	if not _local_enabled:
		return
	# This is deliberately stronger than refresh: exercise a missing client cache
	# while retaining the independent simulated provider ledger on disk.
	var accounts: Dictionary = _cache.get("accounts", {})
	accounts.erase("local-shop-" + _local_account)
	_cache["accounts"] = accounts
	SaveManager.set_value("commerce", _cache.duplicate(true))
	entitlements_changed.emit()
	refresh_store()
	SaveManager.save_now()
	_set_status("Test purchases restored from the local ledger for account %s." % _local_account)


func _dispatch_request(method: String, path: String, body: Dictionary, _token: String, complete: Callable) -> void:
	if not _local_enabled:
		complete.call(false, {"error": "local_test_disabled"})
		return
	match path:
		"/catalog":
			complete.call(method == "GET", {"products": CommerceCatalog.products(), "mode": "local_test"})
		"/entitlements":
			complete.call(method == "GET", {"product_ids": _active_products(), "verified_at": "local-simulation"})
		"/local-checkout":
			var product_id := String(body.get("product_id", ""))
			var request_id := String(body.get("request_id", ""))
			if method != "POST" or CommerceCatalog.product(product_id).is_empty() or request_id.is_empty():
				complete.call(false, {"error": "invalid_local_checkout"})
				return
			var existing := _order(request_id)
			if not existing.is_empty():
				complete.call(String(existing["account"]) == _local_account and String(existing["product_id"]) == product_id \
					and String(existing["state"]) == "prepared", {"checkout_id": request_id})
				return
			if product_id in _active_products() or not _pending_order(product_id).is_empty():
				complete.call(false, {"error": "already_owned_or_pending"})
				return
			var next := _ledger.duplicate(true)
			next["orders"].append({"id": request_id, "account": _local_account, "product_id": product_id, "state": "prepared"})
			complete.call(_persist_ledger(next), {"checkout_id": request_id})
		_:
			# Fail closed. This adapter never delegates to the production transport.
			complete.call(false, {"error": "local_route_unavailable"})


func dev_command(command: Dictionary) -> void:
	if not _local_enabled:
		return
	var action := String(command.get("action", ""))
	# The wrapper can queue a click while an earlier account-switch command is
	# still waiting. Bind account-scoped controls to the account the user saw.
	if action in ["refund", "resolve_pending", "restore"] and String(command.get("account", "")) != _local_account:
		_set_status("Test account changed. Review the current account before trying that action again.")
		return
	match action:
		"set_outcome":
			var requested := String(command.get("outcome", ""))
			if requested in OUTCOMES:
				_outcome = requested
		"set_account":
			var requested := String(command.get("account", ""))
			if requested in ["A", "B"] and requested != _local_account:
				var next := _ledger.duplicate(true)
				next["account"] = requested
				if _persist_ledger(next):
					_local_account = requested
					_local_epoch += 1
					_clear_checkout()
					_on_auth_changed()
					refresh_store()
		"complete_checkout":
			_finish_checkout(String(command.get("checkout_id", "")), _outcome)
		"cancel_checkout":
			_finish_checkout(String(command.get("checkout_id", "")), "cancel")
		"resolve_pending":
			var pending := _pending_order(String(command.get("product_id", "")))
			if not pending.is_empty() and _transition(String(pending["id"]), "pending", "active"):
				refresh_store()
				SaveManager.save_now()
				_set_status("Pending test payment completed once. Local items unlocked.")
		"restore":
			restore_purchases()
		"refund":
			_refund(String(command.get("product_id", "")))
		"reset_purchases":
			var clean := {"version": 1, "account": _local_account, "orders": [], "grant_count": 0}
			if _persist_ledger(clean):
				_clear_checkout()
				_cache = {}
				SaveManager.set_value("commerce", {})
				refresh_store()
				SaveManager.save_now()
				_set_status("Test purchases reset for both accounts. Earned fish and earned items preserved.")
		"add_fish":
			Progression.add_fish(clampi(int(command.get("amount", 10000)), 1, 100000))
			SaveManager.save_now()
			_set_status("Test fish added to this isolated save. Spend fish in the normal Shop flow.")
		"navigate":
			var page := String(command.get("page", ""))
			if not SceneRouter.is_busy() and page in ["shop", "wardrobe"]:
				SceneRouter.go_to("res://scenes/menus/cosmetic_shop.tscn" if page == "shop" else "res://scenes/menus/customize.tscn")
	store_changed.emit()


func dev_state() -> Dictionary:
	var products: Array[Dictionary] = []
	var pending: Array[Dictionary] = []
	if _local_enabled:
		for product: Dictionary in CommerceCatalog.products():
			var id := String(product["id"])
			var waiting := _pending_order(id)
			if not waiting.is_empty():
				pending.append({"checkout_id": String(waiting["id"]), "product_id": id, "name": String(product["name"])})
			products.append({"id": id, "name": String(product["name"]), "price": localized_price(id),
				"owned": owns_product(id), "ledger_state": "pending" if not waiting.is_empty() else "active" if id in _active_products() else "unowned"})
	return {"enabled": _local_enabled, "mode": "local_test", "status": status, "account": _local_account,
		"outcome": _outcome, "fish": Progression.get_fish(), "products": products,
		"checkout": _confirmation.duplicate(true), "pending": pending, "grant_count": int(_ledger.get("grant_count", 0))}


func _finish_checkout(checkout_id: String, outcome: String) -> void:
	if checkout_id.is_empty() or checkout_id != String(_confirmation.get("checkout_id", "")) \
		or String(_confirmation.get("account", "")) != _local_account:
		return
	var target := {"success": "active", "cancel": "cancelled", "pending": "pending", "failure": "failed"}
	if not target.has(outcome) or not _transition(checkout_id, "prepared", String(target[outcome])):
		return
	_clear_checkout()
	refresh_store()
	SaveManager.save_now()
	var messages := {"success": "Test purchase completed once. Local items unlocked.",
		"cancel": "Test payment cancelled. No items granted.", "pending": "Test payment pending. No items granted; resolve it from the test panel.",
		"failure": "Test payment failed. No items granted; you can retry."}
	_set_status(String(messages[outcome]))


func _transition(checkout_id: String, expected: String, target: String) -> bool:
	var next := _ledger.duplicate(true)
	for order: Dictionary in next["orders"]:
		if String(order["id"]) == checkout_id and String(order["account"]) == _local_account and String(order["state"]) == expected:
			order["state"] = target
			if target == "active":
				next["grant_count"] = int(next.get("grant_count", 0)) + 1
			return _persist_ledger(next)
	return false


func _refund(product_id: String) -> void:
	if CommerceCatalog.product(product_id).is_empty():
		return
	var next := _ledger.duplicate(true)
	var changed := false
	for order: Dictionary in next["orders"]:
		if String(order["account"]) == _local_account and String(order["product_id"]) == product_id \
			and String(order["state"]) in ["active", "pending"]:
			order["state"] = "refunded"
			changed = true
	if changed and _persist_ledger(next):
		_clear_checkout()
		refresh_store()
		SaveManager.save_now()
		_set_status("Test purchase refunded. Paid-only items revoked; fish-earned items preserved.")


func _clear_checkout() -> void:
	_confirmation.clear()
	_checkout_url = ""
	_checkout_product = ""
	_checkout_request_id = ""
	_last_checkout_product = ""


func _order(checkout_id: String) -> Dictionary:
	for order: Dictionary in _ledger.get("orders", []):
		if String(order["id"]) == checkout_id:
			return order.duplicate(true)
	return {}


func _pending_order(product_id: String) -> Dictionary:
	for order: Dictionary in _ledger.get("orders", []):
		if String(order["account"]) == _local_account and String(order["product_id"]) == product_id and String(order["state"]) == "pending":
			return order.duplicate(true)
	return {}


func _active_products() -> Array[String]:
	var result: Array[String] = []
	for order: Dictionary in _ledger.get("orders", []):
		if String(order["account"]) == _local_account and String(order["state"]) == "active" and not result.has(String(order["product_id"])):
			result.append(String(order["product_id"]))
	result.sort()
	return result


func _persist_ledger(next: Dictionary) -> bool:
	if not _local_enabled:
		return false
	var saved := false
	if OS.has_feature("web"):
		# Synchronous browser storage is the local provider ledger. It survives an
		# immediate reload without depending on Godot's asynchronous IDBFS sync.
		# eval() can represent JavaScript booleans numerically. Use an exact
		# string receipt after readback, so a saved order is not reported failed.
		var result: Variant = JavaScriptBridge.eval("(function(){try{const key=" \
			+ JSON.stringify(WEB_LEDGER_KEY) + ",value=" + JSON.stringify(JSON.stringify(next)) \
			+ ";localStorage.setItem(key,value);return localStorage.getItem(key)===value?'saved':'failed';" \
			+ "}catch(error){return 'failed';}})()", true)
		saved = result is String and result == "saved"
	else:
		saved = SaveManager._write_json_atomically(LEDGER_PATH, LEDGER_TEMP, next)
	if not saved:
		_set_status("Could not save the local test ledger. Purchase unchanged.")
		return false
	_ledger = next.duplicate(true)
	return true


func _load_ledger() -> void:
	var source := ""
	if OS.has_feature("web"):
		var result: Variant = JavaScriptBridge.eval("(function(){try{return localStorage.getItem(" \
			+ JSON.stringify(WEB_LEDGER_KEY) + ") || '';}catch(error){return 'storage_unavailable';}})()", true)
		source = String(result) if result is String else "storage_unavailable"
		if source.is_empty():
			return
	else:
		if not FileAccess.file_exists(LEDGER_PATH):
			return
		source = FileAccess.get_file_as_string(LEDGER_PATH)
	var parsed: Variant = JSON.parse_string(source)
	var valid := parsed is Dictionary and int(parsed.get("version", 0)) == 1 \
		and String(parsed.get("account", "")) in ["A", "B"] and parsed.get("orders") is Array
	if valid:
		var ids: Array[String] = []
		for value: Variant in parsed["orders"]:
			if not value is Dictionary or String(value.get("id", "")).is_empty() or String(value.get("id", "")) in ids \
				or String(value.get("account", "")) not in ["A", "B"] or CommerceCatalog.product(String(value.get("product_id", ""))).is_empty() \
				or String(value.get("state", "")) not in ORDER_STATES:
				valid = false
				break
			ids.append(String(value["id"]))
	if not valid:
		_local_enabled = false
		_set_status("Local ledger is unreadable; testing disabled to preserve saved data.")
		return
	_ledger = parsed.duplicate(true)
	_local_account = String(_ledger["account"])


func _set_status(message: String) -> void:
	super._set_status(LOCAL_NOTICE + message)
