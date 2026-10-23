extends Node
## Run with the dev adapter as CommerceClient, local_test_fixture=true, and an
## isolated waddle-wars-shop-local-test-* save. No browser or provider is used.

var _checks := 0
var _failures: Array[String] = []
var _client: Node


func _ready() -> void:
	var save_name := String(ProjectSettings.get_setting("application/config/custom_user_dir_name", ""))
	if not GameConfig.is_headless() or not bool(ProjectSettings.get_setting("commerce/local_test_fixture", false)) \
		or not save_name.begins_with("waddle-wars-shop-local-test-"):
		push_error("Local commerce fixture requires dedicated headless test settings and save identity")
		get_tree().quit(2)
		return
	_client = get_node("/root/CommerceClient")
	if not _client.has_method("dev_command"):
		push_error("Local commerce fixture requires dev-only CommerceClient autoload")
		get_tree().quit(2)
		return
	await get_tree().process_frame
	_check(bool(_state().get("enabled", false)), "isolated adapter enabled")
	ProjectSettings.set_setting("commerce/local_test_mode", false)
	var guard: Node = _client.get_script().new()
	add_child(guard)
	var guard_fish := Progression.get_fish()
	guard.call("dev_command", {"action": "add_fish", "amount": 10000})
	guard.call("purchase", "cozy_expedition")
	_check(not bool(guard.call("dev_state")["enabled"]) and Progression.get_fish() == guard_fish \
		and not bool(guard.call("owns_product", "cozy_expedition")), "missing opt-in disables purchases and test mutations")
	guard.queue_free()
	ProjectSettings.set_setting("commerce/local_test_mode", true)
	_command({"action": "reset_purchases"})
	# The strict fixture-only save identity above permits a clean earned wallet.
	# A warm rerun must exercise actual unlock/audio/save work again, not succeed
	# because the previous fixture already owned its supposedly purchased item.
	SaveManager.data = SaveManager.default_save()
	SaveManager.save_now()
	_client.call("_reload_cache")
	_client.call("refresh_store")
	_command({"action": "set_account", "account": "A"})
	_check(int(_state()["grant_count"]) == 0 and _active_count() == 0, "opening local shop grants nothing")
	var fish_before := Progression.get_fish()
	_client.call("purchase", "cozy_expedition")
	_check(_state()["checkout"].is_empty() and not _owns("cozy_expedition"), "prepare checkout grants nothing and requires Continue click")
	_client.call("open_checkout", "cozy_expedition")
	var success_id := String(_state()["checkout"]["checkout_id"])
	_check(not _owns("cozy_expedition"), "opening checkout grants nothing before explicit confirmation")
	_command({"action": "complete_checkout", "checkout_id": "stale-click"})
	_check(not _owns("cozy_expedition"), "mismatched confirmation never grants")
	_command({"action": "complete_checkout", "checkout_id": success_id})
	_check(_owns("cozy_expedition") and int(_state()["grant_count"]) == 1, "success grants product once")
	_check(Progression.get_fish() == fish_before and Progression.is_cosmetic_unlocked("scarf_red"), "paid grant exposes real wardrobe ownership without spending fish")
	_check("scarf_red" not in Progression.unlocked_cosmetics(), "paid entitlement never enters earned unlock list")
	_command({"action": "complete_checkout", "checkout_id": success_id})
	_client.call("purchase", "cozy_expedition")
	_check(int(_state()["grant_count"]) == 1, "duplicate confirmation and repeated Buy cannot duplicate grant")
	var ledger_before := FileAccess.get_file_as_string("user://local-commerce-ledger-v1.json")
	_command({"action": "restore"})
	_check(_owns("cozy_expedition") and FileAccess.get_file_as_string("user://local-commerce-ledger-v1.json") == ledger_before, "restore reconstructs cache without changing ledger")
	SaveManager.load_save()
	_client.call("refresh_store")
	_check(_owns("cozy_expedition") and int(_state()["grant_count"]) == 1, "saved ownership and ledger survive real reload")
	for outcome: String in ["cancel", "failure"]:
		var checkout_id := _checkout("research_crew", outcome)
		_command({"action": "complete_checkout", "checkout_id": checkout_id})
		_check(not _owns("research_crew") and int(_state()["grant_count"]) == 1 and _state()["checkout"].is_empty(), outcome + " grants nothing and clears checkout")
		_check(bool(_client.call("can_purchase", "research_crew")), outcome + " permits safe retry")
	var cancelled_id := _checkout("research_crew", "success")
	_command({"action": "cancel_checkout", "checkout_id": cancelled_id})
	_check(not _owns("research_crew"), "Cancel button overrides selected success outcome")
	var pending_id := _checkout("research_crew", "pending")
	_command({"action": "complete_checkout", "checkout_id": pending_id})
	_check(not _owns("research_crew") and _state()["pending"].size() == 1, "pending grants nothing")
	_check(not bool(_client.call("can_purchase", "research_crew")), "pending payment prevents duplicate checkout")
	SaveManager.load_save()
	_client.call("refresh_store")
	_check(_state()["pending"].size() == 1 and not _owns("research_crew"), "pending payment survives save reload")
	_command({"action": "set_account", "account": "B"})
	_check(_active_count() == 0 and _state()["pending"].is_empty(), "account B sees neither A ownership nor pending payment")
	_command({"action": "resolve_pending", "product_id": "research_crew"})
	_check(int(_state()["grant_count"]) == 1 and not _owns("research_crew"), "B cannot resolve A pending payment")
	_command({"action": "set_account", "account": "A"})
	_command({"action": "resolve_pending", "product_id": "research_crew"})
	_check(_owns("research_crew") and int(_state()["grant_count"]) == 2, "A pending payment resolves once")
	_command({"action": "resolve_pending", "product_id": "research_crew"})
	_check(int(_state()["grant_count"]) == 2, "duplicate pending resolution cannot regrant")
	var abandoned_id := _checkout("aurora_celebration", "success")
	_command({"action": "set_account", "account": "B"})
	_command({"action": "complete_checkout", "checkout_id": abandoned_id})
	_check(not _owns("aurora_celebration") and _state()["checkout"].is_empty(), "account switch invalidates in-flight confirmation")
	var b_id := _checkout("aurora_celebration", "pending")
	_command({"action": "complete_checkout", "checkout_id": b_id})
	_command({"action": "resolve_pending", "product_id": "aurora_celebration", "account": "A"})
	_check(not _owns("aurora_celebration") and _state()["pending"].size() == 1, "stale A resolution cannot complete B pending payment")
	_command({"action": "resolve_pending", "product_id": "aurora_celebration"})
	_check(_owns("aurora_celebration") and not _owns("cozy_expedition"), "B purchase remains separate from A")
	_command({"action": "refund", "product_id": "aurora_celebration", "account": "A"})
	_check(_owns("aurora_celebration"), "stale A refund cannot revoke B purchase")
	var restore_probe: Dictionary = _client.get("_cache").duplicate(true)
	restore_probe["accounts"]["local-shop-B"]["verified_at"] = "fixture-restore-sentinel"
	_client.set("_cache", restore_probe.duplicate(true))
	_command({"action": "restore", "account": "A"})
	_check(_client.get("_cache") == restore_probe, "stale A restore cannot clear B cache")
	_client.call("dev_command", {"action": "refund", "product_id": "aurora_celebration"})
	_check(_owns("aurora_celebration"), "account-scoped control without expected account fails closed")
	_command({"action": "set_account", "account": "A"})
	_check(_owns("cozy_expedition") and not _owns("aurora_celebration"), "switching back restores A only")
	_command({"action": "refund", "product_id": "cozy_expedition"})
	_check(not _owns("cozy_expedition") and not Progression.is_cosmetic_unlocked("scarf_red"), "refund revokes paid-only items")
	_command({"action": "restore"})
	_command({"action": "complete_checkout", "checkout_id": success_id})
	_check(not _owns("cozy_expedition"), "restore and old completion cannot regrant refunded transaction")
	_command({"action": "add_fish", "amount": 10000})
	_check(Progression.get_fish() == fish_before + 10000, "Add fish uses isolated earned wallet")
	_check(Progression.try_unlock_cosmetic("hat_beanie"), "real fish purchase acquires beanie before paid bundle")
	var earned_balance := Progression.get_fish()
	var earned_items := Progression.unlocked_cosmetics().duplicate()
	var repurchase := _checkout("cozy_expedition", "success")
	_command({"action": "complete_checkout", "checkout_id": repurchase})
	_check(_owns("cozy_expedition"), "new explicit purchase can buy previously refunded product")
	_command({"action": "refund", "product_id": "cozy_expedition"})
	_check(Progression.is_cosmetic_unlocked("hat_beanie") and not Progression.is_cosmetic_unlocked("scarf_red"), "refund preserves fish-earned item while revoking paid-only item")
	_check(Progression.get_fish() == earned_balance and Progression.unlocked_cosmetics() == earned_items, "refund preserves exact earned wallet and list")
	_command({"action": "reset_purchases"})
	_check(_active_count() == 0 and int(_state()["grant_count"]) == 0, "reset clears current test purchases")
	_command({"action": "set_account", "account": "B"})
	_check(_active_count() == 0, "reset also clears other test account")
	_check(Progression.get_fish() == earned_balance and Progression.unlocked_cosmetics() == earned_items, "reset retains all earned progress")
	SaveManager.load_save()
	_client.call("refresh_store")
	_check(_active_count() == 0 and Progression.get_fish() == earned_balance, "reset and earned preservation survive reload")
	_check(String(_state()["status"]).begins_with("LOCAL TEST · NO CHARGES"), "every local status is labeled simulation")
	print("[local-commerce] %d/%d checks passed" % [_checks - _failures.size(), _checks])
	for failure: String in _failures:
		push_error("[local-commerce] " + failure)
	for player: AudioStreamPlayer in [AudioManager._music_a, AudioManager._music_b]:
		player.stop()
		player.stream = null
	for player: AudioStreamPlayer in AudioManager._sfx_pool:
		player.stop()
		player.stream = null
	for player: AudioStreamPlayer3D in AudioManager._sfx_3d_pool:
		player.stop()
		player.stream = null
	if AudioManager._fade_tween != null and AudioManager._fade_tween.is_valid():
		AudioManager._fade_tween.kill()
	AudioManager._one_shot_cache.clear()
	AudioManager._library.clear()
	await get_tree().create_timer(0.25).timeout
	get_tree().quit(0 if _failures.is_empty() else 1)


func _checkout(product_id: String, outcome: String) -> String:
	_command({"action": "set_outcome", "outcome": outcome})
	_client.call("purchase", product_id)
	_client.call("open_checkout", product_id)
	return String(_state()["checkout"].get("checkout_id", ""))


func _command(value: Dictionary) -> void:
	if String(value.get("action", "")) in ["refund", "resolve_pending", "restore"] and not value.has("account"):
		value["account"] = String(_state()["account"])
	_client.call("dev_command", value)


func _state() -> Dictionary:
	return _client.call("dev_state")


func _owns(product_id: String) -> bool:
	return bool(_client.call("owns_product", product_id))


func _active_count() -> int:
	var total := 0
	for product: Dictionary in _state().get("products", []):
		if bool(product["owned"]):
			total += 1
	return total


func _check(passed: bool, message: String) -> void:
	_checks += 1
	if not passed:
		_failures.append(message)
