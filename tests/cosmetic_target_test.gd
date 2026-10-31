extends Node
const Target = preload("res://scripts/progression/cosmetic_target.gd")
var passed := 0
var failed := 0


func _ready() -> void:
	var identity := String(ProjectSettings.get_setting("application/config/custom_user_dir_name", ""))
	if not ProjectSettings.get_setting("application/config/use_custom_user_dir", false) \
			or not identity.begins_with("waddle-wars-tests-"):
		push_error("cosmetic-target requires isolated waddle-wars-tests-* data")
		get_tree().quit(2)
		return
	_test_models()
	_test_selection()
	_test_reload()
	_test_invalid_and_owned()
	print("[cosmetic-target] %d/%d passed" % [passed, passed + failed])
	get_tree().quit(1 if failed else 0)


func check(label: String, condition: bool) -> void:
	if condition:
		passed += 1
	else:
		failed += 1
		push_error("[cosmetic-target] " + label)


func reset() -> void:
	SaveManager.data = SaveManager.default_save()
	SaveManager._dirty = false


func without_target(data: Dictionary) -> Dictionary:
	var result := data.duplicate(true)
	result.erase(Target.SAVE_KEY)
	return result


func _test_models() -> void:
	for id: Variant in [null, 5, {}, [], "missing_item", "body_classic", "body_adelie"]:
		check("invalid/free item rejected: " + str(id), Target.model(id, 300, []).is_empty())
	check("owned item rejected", Target.model("hat_beanie", 300, ["hat_beanie"]).is_empty())
	var equipped := {"body": "body_snowy", "hat": "", "scarf": "scarf_red", "trail": "trail_snowflake"}
	var before := equipped.duplicate(true)
	for wallet: int in [-10, 0, 300, 350, 900]:
		var row := Target.model("hat_beanie", wallet, [], equipped)
		check("catalogue cost retained", row["cost"] == 350 and row["name"] == "Cozy Beanie")
		check("actual wallet gap %d" % wallet, row["remaining"] == maxi(350 - maxi(wallet, 0), 0))
		check("affordability exact %d" % wallet, row["affordable"] == (wallet >= 350))
		check("preview replaces only target slot", row["preview_look"]["hat"] == "hat_beanie"
			and row["preview_look"]["body"] == "body_snowy" and row["preview_look"]["scarf"] == "scarf_red")
		row["preview_look"]["body"] = "body_midnight"
	check("preview model detached from saved look", equipped == before)
	var invalid_look := Target.model("scarf_red", 0, [], {"body": "", "hat": "trail_aurora"})
	check("bad preview slots normalized", invalid_look["preview_look"]["body"] == "body_classic"
		and invalid_look["preview_look"]["hat"] == "")
	check("ready copy is explicit purchase, not ownership", Target.progress_copy(Target.model("hat_beanie", 350, [])) == "Ready to buy · 350 fish")
	check("gap copy exact", Target.progress_copy(Target.model("hat_beanie", 300, [])) == "50 fish to go")
	check("empty model has no progress copy", Target.progress_copy({}).is_empty())


func _test_selection() -> void:
	reset()
	SaveManager.data["fish"] = 300
	var before := without_target(SaveManager.data)
	check("choose earned item", Target.select("hat_beanie"))
	check("selection changes only preference", without_target(SaveManager.data) == before)
	check("selection does not equip or grant", not Progression.is_cosmetic_unlocked("hat_beanie")
		and Progression.get_equipped("hat") == "")
	var snapshot := SaveManager.data.duplicate(true)
	var row := Target.summary()
	row["remaining"] = 999
	check("summary read-only and detached", SaveManager.data == snapshot and Target.summary()["remaining"] == 50)
	SaveManager._dirty = false
	check("repeat selection succeeds without dirtying save", Target.select("hat_beanie") and not SaveManager._dirty)
	check("invalid selection preserves current target", not Target.select("body_classic")
		and SaveManager.get_value(Target.SAVE_KEY) == "hat_beanie")
	check("real wallet spend succeeds", Progression.spend_fish(100))
	check("spending elsewhere increases gap", Target.summary()["remaining"] == 150)
	Progression.add_fish(200)
	check("becoming affordable does not buy", Target.summary()["affordable"]
		and not Progression.is_cosmetic_unlocked("hat_beanie") and Progression.get_equipped("hat") == "")
	before = without_target(SaveManager.data)
	check("clear succeeds", Target.clear())
	check("clear affects only preference", Target.summary().is_empty() and without_target(SaveManager.data) == before)
	SaveManager._dirty = false
	check("empty clear is idempotent", Target.clear() and not SaveManager._dirty)


func _test_reload() -> void:
	reset()
	Target.select("scarf_red")
	SaveManager.save_now()
	SaveManager.data[Target.SAVE_KEY] = ""
	SaveManager.load_save()
	check("target survives actual disk reload", Target.summary().get("id") == "scarf_red")
	Target.clear()
	SaveManager.save_now()
	SaveManager.data[Target.SAVE_KEY] = "scarf_red"
	SaveManager.load_save()
	check("explicit clear survives actual disk reload", Target.summary().is_empty())


func _test_invalid_and_owned() -> void:
	reset()
	for value: Variant in ["retired_item", "body_classic", {"id": "hat_beanie"}, 44]:
		SaveManager.data[Target.SAVE_KEY] = value
		var before := SaveManager.data.duplicate(true)
		check("invalid stored summary stays read-only", Target.summary().is_empty() and SaveManager.data == before)
		check("invalid stored target clears safely", Target.sanitize() and SaveManager.get_value(Target.SAVE_KEY) == "")
	Target.select("hat_beanie")
	var owned: Array = Progression.unlocked_cosmetics().duplicate()
	owned.append("hat_beanie")
	SaveManager.data["unlocked_cosmetics"] = owned
	var before := without_target(SaveManager.data)
	check("new ownership hides stale target", Target.summary().is_empty())
	check("new ownership clears preference only", Target.sanitize() and without_target(SaveManager.data) == before)
	check("cannot select owned item", not Target.select("hat_beanie"))
	SaveManager.data["unlocked_cosmetics"] = CosmeticsDB.ITEMS.keys()
	check("all-owned save has no eligible item", Target.model("hat_crown", 99999, Progression.unlocked_cosmetics()).is_empty())
