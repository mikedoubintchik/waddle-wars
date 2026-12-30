class_name CosmeticTarget
extends RefCounted
## One earned-item preference. Reading progress never spends, grants or equips.

const SAVE_KEY := "cosmetic_target"
const OutfitLibrary = preload("res://scripts/ui/wardrobe_outfit_library.gd")


static func model(id: Variant, wallet: int, owned: Array, equipped: Dictionary = {}) -> Dictionary:
	if not id is String or not CosmeticsDB.ITEMS.has(id) or id in owned:
		return {}
	var info := CosmeticsDB.get_item(id)
	var category := String(info.get("category", ""))
	var cost := int(info.get("cost", 0))
	if cost <= 0 or not String(info.get("unlock_source", "")).is_empty() or not category in CosmeticsDB.CATEGORIES:
		return {}
	var look := {}
	for slot: String in CosmeticsDB.CATEGORIES:
		var item := String(equipped.get(slot, "body_classic" if slot == "body" else ""))
		if not item.is_empty() and String(CosmeticsDB.get_item(item).get("category", "")) != slot:
			item = "body_classic" if slot == "body" else ""
		if slot == "body" and item.is_empty():
			item = "body_classic"
		look[slot] = item
	look[category] = id
	var balance := maxi(wallet, 0)
	return {"id": id, "name": String(info.get("name", id)), "category": category,
		"cost": cost, "balance": balance, "remaining": maxi(cost - balance, 0),
		"affordable": balance >= cost, "preview_look": look}


static func summary() -> Dictionary:
	var id: Variant = SaveManager.get_value(SAVE_KEY, "")
	if not id is String or Progression.is_cosmetic_unlocked(id):
		return {}
	return model(id, Progression.get_fish(), Progression.unlocked_cosmetics(), Progression.equipped())


static func select(id: String) -> bool:
	if Progression.is_cosmetic_unlocked(id) or model(id, Progression.get_fish(),
			Progression.unlocked_cosmetics()).is_empty():
		return false
	var current: Variant = SaveManager.get_value(SAVE_KEY, "")
	if current is String and current == id:
		return true
	return SaveManager.set_value(SAVE_KEY, id)


static func clear() -> bool:
	var current: Variant = SaveManager.get_value(SAVE_KEY, "")
	if current is String and current.is_empty():
		return true
	return SaveManager.set_value(SAVE_KEY, "")


static func sanitize() -> bool:
	var stored: Variant = SaveManager.get_value(SAVE_KEY, "")
	if (stored is String and stored.is_empty()) or not summary().is_empty():
		return false
	return clear()


static func progress_copy(target: Dictionary) -> String:
	if target.is_empty():
		return ""
	return "Ready to buy · %d fish" % int(target["cost"]) if bool(target["affordable"]) \
		else "%d fish to go" % int(target["remaining"])


static func preview_texture(target: Dictionary) -> Texture2D:
	if target.is_empty():
		return null
	# Revalidate the item before forming an asset path; callers may hold old UI
	# models after a catalogue update. Never substitute an unrelated picture.
	var item := model(target.get("id"), int(target.get("balance", 0)), [],
		target.get("preview_look", {}))
	if item.is_empty():
		return null
	if item["category"] == "trail":
		var trail_script: Variant = load("res://scripts/characters/trail_effect.gd")
		return trail_script._particle_texture(String(item["id"])) if trail_script != null else null
	var key := OutfitLibrary.outfit_key(item["preview_look"])
	var path := OutfitLibrary.ASSET_PREFIX + key + ".webp"
	return ResourceLoader.load(path, "Texture2D") as Texture2D if ResourceLoader.exists(path) else null


static func bind_preview(art: TextureRect, target: Dictionary) -> void:
	var previous := art.get_node_or_null("WardrobeOutfitLibrary")
	if previous != null:
		art.remove_child(previous)
		previous.queue_free()
	art.texture = preview_texture(target)
	if art.texture != null or target.is_empty() or not OS.has_feature("web"):
		return
	art.texture = ExpeditionMenuStyle.wardrobe_sprite(String(target["id"]))
	var library := OutfitLibrary.new()
	art.add_child(library)
	library.preview_changed.connect(func(_key: String, texture: Texture2D, state: String) -> void:
		if state == "ready":
			art.texture = texture
	)
	library.select_outfit(target["preview_look"])
