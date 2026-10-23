extends Node
## Isolated native setup/diagnostic contract. SDK and HTTP are controlled here;
## actual native popup acceptance belongs to the separately recorded UI run.

class SDKFixture extends Node:
	var calls: Array[Dictionary] = []
	func request(operation: String, data: Dictionary, complete: Callable) -> void:
		calls.append({"operation": operation, "data": data, "complete": complete})
	func deliver(index: int, ok: bool, payload: Dictionary = {}) -> void:
		calls[index]["complete"].call(ok, payload)

class RunnerFixture extends RunnerGame:
	func _ready() -> void:
		set_process(false)
		set_physics_process(false)
	func _exit_tree() -> void:
		pass

class ContextFixture extends "res://tools/dev/revenuecat_native_context.gd":
	var http_calls: Array[Dictionary] = []
	var adapters: Array[SDKFixture] = []
	var evidence_document: Dictionary = {}
	func _ready() -> void:
		set_process(false)
		_context_enabled = true
	func _uses_revenuecat() -> bool:
		return true
	func _http(method: String, path: String, body: Dictionary, _token: String, complete: Callable) -> void:
		http_calls.append({"method": method, "path": path, "body": body, "complete": complete})
	func deliver(index: int, ok: bool, payload: Dictionary) -> void:
		http_calls[index]["complete"].call(ok, payload)
	func _new_revenuecat_adapter() -> Node:
		var sdk := SDKFixture.new()
		adapters.append(sdk)
		return sdk
	func _write_evidence(document: Dictionary) -> void:
		evidence_document = document.duplicate(true)
	func write_real_evidence() -> void:
		super._write_evidence(evidence_document)

var _passed := 0
var _failed := 0


func _ready() -> void:
	var identity := String(ProjectSettings.get_setting("application/config/custom_user_dir_name", ""))
	if not GameConfig.is_headless() or not identity.begins_with("waddle-revenuecat-native-contract-"):
		push_error("Native context contract requires an isolated headless test save")
		get_tree().quit(2)
		return
	# Finish the test scene's root insertion before exercising scene changes.
	await get_tree().process_frame
	ProjectSettings.set_setting("commerce/revenuecat_test_mode", true)
	var saved := SaveManager.data.duplicate(true)
	SaveManager.data = SaveManager.default_save()
	SaveManager.set_value("fish", 123)
	SaveManager.set_value("unlocked_cosmetics", ["body_classic", "hat_beanie"])
	_test_restore_and_cache()
	_test_account_fences()
	_test_diagnostics_and_panel()
	SaveManager.data = saved
	await get_tree().process_frame
	await get_tree().process_frame
	print("[revenuecat-native-context] %d passed, %d failed" % [_passed, _failed])
	get_tree().quit(1 if _failed else 0)


func _config(account: String) -> Dictionary:
	return {"provider": "revenuecat", "mode": "test", "account": account,
		"app_user_id": "private-account-" + account, "session_token": "private-token",
		"session_epoch": 17, "api_key": "test_private_key", "offering_id": "test_cosmetics",
		"products": {"cozy_expedition": "test.cozy_expedition"}}


func _client() -> ContextFixture:
	var client := ContextFixture.new()
	add_child(client)
	return client


func _prime(client: ContextFixture, account: String = "A") -> SDKFixture:
	var start := client.http_calls.size()
	client._switch_account(account)
	client.deliver(start, true, _config(account))
	client.deliver(start + 1, true, _config(account))
	var sdk: SDKFixture = client.adapters.back()
	sdk.deliver(0, true)
	sdk.deliver(1, true, {"prices": {"cozy_expedition": "$2.99"}})
	client.deliver(start + 2, true, {"product_ids": ["cozy_expedition"], "verified_at": "fixture"})
	return sdk


func _test_restore_and_cache() -> void:
	var client := _client()
	var sdk := _prime(client)
	client._cache["accounts"]["private-account-B"] = {"product_ids": ["research_crew"]}
	SaveManager.set_value("commerce", client._cache.duplicate(true))
	var before := SaveManager.data.duplicate(true)
	before.erase("commerce")
	client.busy = true
	client._clear_local_purchase_cache("A")
	_check(client.owns_product("cozy_expedition"), "busy purchase cache cannot be cleared")
	client.busy = false
	client._clear_local_purchase_cache("B")
	_check(client.owns_product("cozy_expedition"), "stale rendered account cannot clear current account")
	client._clear_local_purchase_cache("A")
	_check(not client.owns_product("cozy_expedition"), "clear removes current account paid overlay")
	_check(client._cache["accounts"]["private-account-B"]["product_ids"] == ["research_crew"], "clear preserves other account cache")
	var after := SaveManager.data.duplicate(true)
	after.erase("commerce")
	_check(before == after, "clear preserves every non-commerce save field including fish and earned cosmetics")
	var disk: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SaveManager.SAVE_PATH))
	_check(not disk["commerce"]["accounts"].has("private-account-A"), "clear is persisted to isolated save")
	_check(client.http_calls.size() == 3 and sdk.calls.size() == 2, "clear performs no provider operation or automatic reconciliation")
	_check(client._revenuecat_ready and client.store_available, "clear leaves SDK and real Shop ready for explicit Restore")
	client.restore_purchases()
	_check(sdk.calls.size() == 3 and sdk.calls[2]["operation"] == "restore", "real shared Restore dispatches native SDK restore after cache clear")
	sdk.deliver(2, true, {"customer_info": {"product_ids": ["cozy_expedition"]}})
	_check(not client.owns_product("cozy_expedition"), "SDK restore result alone cannot grant ownership")
	_check(client.http_calls[3]["path"] == "/commerce/revenuecat/reconcile", "restore uses shared authoritative backend reconciliation")
	client.deliver(3, true, {"product_ids": ["cozy_expedition"], "verified_at": "fixture"})
	_check(client.owns_product("cozy_expedition"), "server-verified restore recovers cleared paid overlay")
	_check(Progression.get_fish() == 123 and "hat_beanie" in Progression.unlocked_cosmetics(), "restore preserves earned state")
	client.queue_free()


func _test_account_fences() -> void:
	var client := _client()
	client._owner_id = "private-account-prior"
	client._switch_account("A")
	_check(client._owner_id.is_empty(), "bootstrap hides the previous offline account cache")
	client._switch_account("B")
	_check(client.http_calls.size() == 1 and client._switching and client.busy, "overlapping account bootstraps are blocked")
	client.deliver(0, true, _config("B"))
	_check(client._local_context.is_empty() and not client.busy, "bootstrap cannot select an account other than requested")
	client._switch_account("B")
	client.deliver(0, true, _config("A"))
	_check(client._local_context.is_empty() and client._switching, "retired bootstrap callback cannot replace pending account")
	client.deliver(1, true, _config("B"))
	client.deliver(0, true, _config("A"))
	_check(client._local_context["account"] == "B" and client._owner_id == "private-account-B", "stale callback cannot replace selected account")
	_check(not client._local_context.has("api_key"), "bootstrap retains no public API key in local identity")
	var malformed := _config("A")
	malformed["session_token"] = ""
	_check(not client._valid_bootstrap(malformed, "A"), "bootstrap rejects empty credentials")
	malformed = _config("A")
	malformed["mode"] = "production"
	_check(not client._valid_bootstrap(malformed, "A"), "bootstrap rejects production mode")
	client._context_enabled = false
	client._clear_local_purchase_cache("B")
	client._switch_account("A")
	_check(client.http_calls.size() == 3, "disabled context cannot dispatch account actions")
	client.queue_free()


func _test_diagnostics_and_panel() -> void:
	var client := _client()
	_prime(client)
	client._build_test_panel()
	_check(not client._details.visible, "native details begin collapsed")
	_check(client._toggle.text.contains("no charges"), "collapsed native label discloses Test Store no charges")
	var menu := get_tree().current_scene
	var runner := RunnerFixture.new()
	get_tree().root.add_child(runner)
	get_tree().current_scene = runner
	get_tree().scene_changed.emit()
	_check(not client._panel.visible, "gameplay scene hides debug panel without per-frame commerce work")
	get_tree().paused = true
	client._refresh_test_panel()
	_check(not client._panel.visible, "paused runner keeps debug panel hidden during state updates")
	get_tree().paused = false
	get_tree().current_scene = menu
	get_tree().scene_changed.emit()
	_check(client._panel.visible, "returning to menus restores debug controls")
	runner.queue_free()
	client._record_evidence("test_snapshot")
	var encoded := JSON.stringify(client.evidence_document)
	_check(not encoded.contains("private-account") and not encoded.contains("private-token") and not encoded.contains("test_private_key"), "diagnostics omit account IDs, credentials and keys")
	var state := client._safe_state()
	_check(state["account"] == "A" and state["owns_cozy_expedition"] and state["fish"] == 123, "safe snapshot binds account label, ownership and earned wallet")
	var scalars_only := true
	for value: Variant in state.values():
		if value is Dictionary or value is Array:
			scalars_only = false
	_check(scalars_only, "state contains scalar allowlist only")
	client.write_real_evidence()
	var stored := FileAccess.get_file_as_string(client.EVIDENCE_PATH)
	_check(stored == JSON.stringify(client.evidence_document, "\t") + "\n", "safe evidence snapshot is atomically readable from the isolated save directory")
	var stale_clear := client._clear_action
	_prime(client, "B")
	stale_clear.call()
	_check(client.owns_product("cozy_expedition"), "captured account A clear action cannot clear rendered replacement B")
	client.queue_free()


func _check(ok: bool, label: String) -> void:
	if ok:
		_passed += 1
	else:
		_failed += 1
		push_error(label)
