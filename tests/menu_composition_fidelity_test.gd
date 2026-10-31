extends Node
## Current menu composition and truthful state, using isolated local progress.
## Native optional stills require foreground renderer and separate visual review.
var _checks := 0
var _failures: Array[String] = []
var _frames: Array[Dictionary] = []
var _out := ""
var _wardrobe_only := false
var _require_touch_scaling := false

func _ready() -> void:
	if not String(ProjectSettings.get_setting("application/config/custom_user_dir_name", "")).begins_with("waddle-wars-wardrobe-"):
		push_error("Composition fixture requires isolated wardrobe user data")
		get_tree().quit(2)
		return
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("out="): _out = arg.trim_prefix("out=")
		if arg == "wardrobe_only=1": _wardrobe_only = true
		if arg == "require_touch_scaling=1": _require_touch_scaling = true
	# UITheme deliberately suppresses touch metrics on the headless renderer.
	# A real-window run is required to cover the badge overflow and inflated
	# spacing that the portrait-only headless fixture previously missed.
	if _require_touch_scaling and GameConfig.is_headless():
		push_error("Touch-scaling composition requires a windowed renderer; force_touch alone is insufficient")
		get_tree().quit(2)
		return
	LeaderboardClient.set_process(false)
	CommerceClient.set_process(false)
	NativeAuthClient.set_process(false)
	LayoutProfile.forced_insets = Vector4.ZERO
	SaveManager.data = SaveManager.default_save()
	SaveManager.set_value("fish", 5000)
	SaveManager.set_value("stats", {"runner_fish_collected": 37})
	for shape: Vector2i in [Vector2i(540,960),Vector2i(430,932),Vector2i(960,540)]:
		GameConfig.force_touch = shape.y > shape.x
		SettingsManager.settings["display"]["window_mode"] = "windowed"
		SettingsManager.settings["display"]["resolution"] = "%dx%d" % [shape.x,shape.y]
		SettingsManager.settings["accessibility"]["reduced_flashing"] = true
		SettingsManager.apply_all()
		if GameConfig.is_headless():
			get_window().size = shape
			get_window().content_scale_size = Vector2i(800, roundi(800.0 * shape.y / shape.x)) if shape.y > shape.x else Vector2i(1920,1080)
		await _settle()
		if _require_touch_scaling:
			var portrait := shape.y > shape.x
			_check(UITheme.is_touch() == portrait,
				"%s: fixture exercises actual touch classification for orientation" % shape)
			_check(UITheme.menu_scale() > 1.0 if portrait else is_equal_approx(UITheme.menu_scale(), 1.0),
				"%s: live theme enlargement active only for forced phone input" % shape)
			var logical_size := get_viewport().get_visible_rect().size
			print("[wardrobe-touch-fixture] " + JSON.stringify({"shape":[shape.x,shape.y],
				"logical_size":[logical_size.x,logical_size.y],
				"display_server":DisplayServer.get_name(),"touch":UITheme.is_touch(),
				"menu_scale":UITheme.menu_scale()}))
		var menu := load("res://scenes/menus/customize.tscn").instantiate() as Control
		add_child(menu)
		await _settle()
		# Inspect pristine navigation before _select_category can replace the
		# first-built cards. The former fixture accidentally masked this bug.
		_check_first_open_cards(menu, shape)
		_check_wardrobe_reference_chrome(menu, shape)
		await _check_wardrobe_header_balances(menu, shape)
		var before := SaveManager.data.duplicate(true)
		menu.call("_select_category","scarf")
		menu.call("_select_item","scarf_red")
		menu.call("_select_category","body")
		await _ready_preview(menu)
		_check_first_open_cards(menu, shape)
		_check(SaveManager.data == before,"multi-slot preview leaves actual save unchanged")
		_check(_visible(menu._detail_action),"wardrobe action visible")
		_check(_visible(menu._try_on_note) and _visible(menu._reset_try_on_button),"try-on status and Reset visible inside footer")
		_check(menu.find_child("TryOnFooter",true,false).is_ancestor_of(menu._try_on_note),"temporary state integrated into wardrobe footer")
		_check(_visible(menu.find_child("WardrobeCategories",true,false)),"all five categories visible")
		_check(_visible(menu._gallery_scroll),"carousel visible")
		_check(_feet_on_baseline(menu._outfit_stage),"transparent margins do not lift preview feet")
		_check(menu.find_child("WardrobeEnclosure",true,false) != null,
			"both orientations use the same enclosing wardrobe panel")
		await _capture(menu,"wardrobe-body",shape)
		menu.call("_select_category","hat")
		menu.call("_select_item","hat_beanie")
		await _ready_preview(menu)
		_check(SaveManager.data == before,"hat preview neither purchases nor equips")
		_check(_visible(menu._try_on_note),"multi-slot draft state visible")
		_check_wardrobe_reference_chrome(menu, shape)
		_check(_feet_on_baseline(menu._outfit_stage),"hat variation keeps same grounded baseline")
		var saving := menu.find_child("SavingForCard",true,false) as PanelContainer
		var saving_copy := menu.find_child("SavingForStatus",true,false) as Label
		var saving_skin := saving.get_theme_stylebox("panel")
		_check(saving_copy.get_theme_font("font") == ExpeditionMenuStyle.display_font()
			and saving_copy.get_visible_line_count() == saving_copy.get_line_count(),
			"saving goal uses complete display copy")
		_check(saving_skin.content_margin_top >= 6.0 and saving_skin.content_margin_bottom >= 6.0
			and saving.get_global_rect().encloses(saving_copy.get_global_rect()),
			"saving goal retains real inset around all copy")
		if shape.y > shape.x:
			var saving_output_scale := 360.0 / get_viewport().get_visible_rect().size.x
			var saving_action := menu.find_child("SavingForAction",true,false) as Button
			_check(saving_copy.get_theme_font_size("font_size") * saving_output_scale >= 16.0
				and saving_action.get_theme_font_size("font_size") * saving_output_scale >= 16.0,
				"saving goal and action readable at360px output")
			_check(saving_copy.get_global_rect().end.x <= saving_action.get_global_rect().position.x
				and saving_action.size.x <= saving.size.x * 0.40,
				"goal action leaves sufficient width for complete status copy")
		if shape.x > shape.y:
			var price_fish := menu.find_children("ItemPriceFish", "TextureRect", true, false)
			_check(not price_fish.is_empty(),"locked wardrobe items retain currency artwork")
			for fish: TextureRect in price_fish:
				_check(fish.texture is AtlasTexture and fish.texture.atlas == RunnerHUDArt.sprite("fish")
					and fish.get_parent().get_global_rect().encloses(fish.get_global_rect()),
					"price fish uses trimmed collectible inside its group")
		await _capture(menu,"wardrobe-hat",shape)
		menu.queue_free()
		await _settle()
		if _wardrobe_only:
			continue
		var host := load("res://scenes/menus/cosmetic_shop.tscn").instantiate() as Control
		add_child(host)
		await _settle()
		var shop: Control
		for child in host.get_children():
			if child is PremiumCosmeticShop: shop = child
		_check(shop != null,"production Shop instantiated")
		_check(_visible(shop._currency_cap) and shop._currency_cap.tooltip_text == "5,000 fish","reference currency cap retains actual balance")
		var shop_art := host.get_node("ExpeditionMenuArt") as TextureRect
		_check(shop_art.texture.resource_path.ends_with("shop_background_%s_v3.webp" % ("portrait" if shape.y > shape.x else "desktop")), "Shop uses authored plate for current orientation")
		if shape.x > shape.y:
			_check(shop.find_child("ShopBundleEnclosure",true,false) != null,"desktop bundles share enclosing reference panel")
		for product: Dictionary in CommerceCatalog.products():
			var id := String(product["id"])
			shop.call("_select_product",id)
			await _settle()
			var panel: Control = shop._detail_cards[id]
			var action: Control = shop._fish_buttons[id]
			_check(_visible(panel),"whole selected bundle detail visible: "+id)
			_check(_visible(action) and panel.get_global_rect().encloses(action.get_global_rect()),"price CTA enclosed in selected detail and reachable: "+id)
			_check(_visible(shop._fish_prices[id]),"actual fish price visible: "+id)
			_check(shop._selected_banner.text == String(product["name"]).to_upper(),"real bundle name retained: "+id)
			var selector: Button = shop._selector_buttons[id]
			var caption := selector.find_child("BundleName",true,false) as Label
			_check(selector.get_global_rect().grow(-3.0).encloses(caption.get_global_rect()),"bundle caption has unclipped interior padding: "+id)
			for cosmetic: String in product["cosmetics"]:
				var item_icon := panel.find_child("BundleItem_" + cosmetic,true,false) as TextureRect
				_check(item_icon != null and item_icon.texture != null,"every bundle item has actual artwork: "+cosmetic)
			_check(SaveManager.data == before,"bundle browsing never purchases: "+id)
			await _capture(host,"shop-"+id,shape)
		_check(_visible(shop._status_label) and _visible(shop._refresh),"availability and sync visible")
		host.queue_free()
		await _settle()
		var achievements := load("res://scenes/menus/achievements.tscn").instantiate() as Control
		add_child(achievements)
		await _settle()
		_check(achievements._achievement_buttons.size() == AchievementsDB.RUNNER_ORDER.size(),"all32 runner trophies retained")
		_check(achievements._display_order().slice(0,3) == PackedStringArray(["runner_fish_bronze","runner_missions_bronze","runner_distance_bronze"]),"first trophy row follows reference order")
		if shape.x > shape.y:
			_check((achievements.get_node("ExpeditionMenuArt") as TextureRect).texture.resource_path.ends_with("achievement_background_desktop_v3.webp"),"desktop trophies use wide lodge plate")
		_check(_visible(achievements._detail.get_parent()),"selected trophy detail visible")
		_check(achievements._detail.find_child("AchievementReward",true,false) != null,"real XP reward represented")
		var objective := achievements._detail.find_child("AchievementDescription",true,false) as Label
		_check(objective.get_theme_font("font") == ExpeditionMenuStyle.display_font()
			and objective.get_visible_line_count() == objective.get_line_count(),
			"achievement objective retains complete readable display copy")
		if shape.y > shape.x:
			var objective_scale := 360.0 / get_viewport().get_visible_rect().size.x
			var detail_count := achievements._detail.find_child("AchievementProgressValue",true,false) as Label
			_check(objective.get_theme_font_size("font_size") * objective_scale >= 18.0
				and detail_count.get_theme_font_size("font_size") * objective_scale >= 16.0,
				"achievement objective and progress readable at360px output")
		var detail_progress := achievements._detail.find_child("AchievementDetailProgress",true,false) as ProgressBar
		var fish_goal := AchievementsDB.get_item("runner_fish_bronze")
		_check(detail_progress != null and detail_progress.max_value == fish_goal["target"]
			and detail_progress.value == 37,"Fish Finder detail shows actual pickup progress independently of wallet balance")
		for id: String in AchievementsDB.RUNNER_ORDER:
			achievements.call("_select_achievement",id)
			_check(achievements._selected_id == id,"select exact trophy: "+id)
			var badge := achievements._achievement_buttons[id] as Button
			var track := badge.find_child("AchievementTileProgress",true,false) as ProgressBar
			_check(track != null and badge.get_global_rect().grow(-8.0).encloses(track.get_global_rect()),"trophy progress track stays inset inside its card: "+id)
		achievements.call("_select_achievement","runner_fish_bronze")
		await _settle()
		await _capture(achievements,"achievements",shape)
		achievements.queue_free()
		await _settle()
	for player: AudioStreamPlayer in [AudioManager._music_a,AudioManager._music_b]:
		player.stop()
		player.stream = null
	for player: AudioStreamPlayer in AudioManager._sfx_pool:
		player.stop()
		player.stream = null
	await get_tree().create_timer(0.25).timeout
	var receipt := {"checks":_checks,"passed":_checks-_failures.size(),"failures":_failures,"frames":_frames,"limits":"Isolated real menu controls and local state. No purchases/auth/restore dispatched. Native visual evidence valid only for listed focused frames."}
	receipt["scope"] = "wardrobe-only" if _wardrobe_only else "all-menus"
	receipt["touch_scaling_required"] = _require_touch_scaling
	if not _out.is_empty():
		DirAccess.make_dir_recursive_absolute(_out)
		var report := FileAccess.open(_out.path_join("composition.json"),FileAccess.WRITE)
		report.store_string(JSON.stringify(receipt,"\t"))
	print("[menu-composition] %d/%d passed; %d frames; scope=%s; touch_scaling_required=%s" % [receipt.passed,_checks,_frames.size(),receipt.scope,_require_touch_scaling])
	get_tree().quit(0 if _failures.is_empty() else 1)

func _check_first_open_cards(menu: Control, shape: Vector2i) -> void:
	var grid := menu.get("_item_grid") as GridContainer
	for tile: Control in grid.get_children():
		var art := tile.find_child("ItemPortrait", true, false) as Control
		var height := float(tile.get_meta("reference_card_height"))
		_check(tile.size.y <= height * 1.60,
			"%s: fresh card height independent of unsorted wrapped text: %s" % [shape, tile.get_meta("cosmetic_id")])
		_check(art.get_global_rect().position.y - tile.get_global_rect().position.y <= tile.size.x * 0.09,
			"%s: first-open portrait begins inside top inset without blank spacer" % shape)
		_check(tile.get_global_rect().grow(1.0).encloses(art.get_global_rect()),
			"%s: first-open portrait remains inside card" % shape)


func _check_wardrobe_header_balances(menu: Control, shape: Vector2i) -> void:
	# Inspect first navigation before refreshing the balance: a later update
	# must not hide a bad initial header layout. Preserve the full fixture,
	# including wallet counters, for the purchase/preview checks that follow.
	var saved := SaveManager.data.duplicate(true)
	_check_wardrobe_header_balance(menu, shape, 5000, "first open")
	var maximum: int = CloudSaveReconciler.MAX_VALUE
	_check(SaveManager.set_value("fish", maximum, false)
		and Progression.get_fish() == maximum, "header fixture reaches supported wallet maximum")
	Progression.fish_changed.emit(maximum)
	await _settle()
	_check_wardrobe_header_balance(menu, shape, maximum, "maximum balance")
	SaveManager.data = saved
	Progression.fish_changed.emit(Progression.get_fish())
	await _settle()
	_check(SaveManager.data == saved, "header stress case restores original save and wallet")
	_check_wardrobe_header_balance(menu, shape, 5000, "restored balance")


func _check_wardrobe_header_balance(menu: Control, shape: Vector2i, expected: int,
		state: String) -> void:
	var header := menu.find_child("ExpeditionHeader", true, false) as Control
	var title := menu.find_child("PenguinsReferenceTitle", true, false) as Control
	var pill := menu.find_child("FishBalance", true, false) as PanelContainer
	var fish := pill.find_child("FishSymbol", true, false) as TextureRect
	var amount := pill.find_child("FishAmount", true, false) as Label
	var scale := (360.0 if shape.y > shape.x else 1280.0) / get_viewport().get_visible_rect().size.x
	var header_rect := header.get_global_rect()
	var pill_rect := pill.get_global_rect()
	var context := "%s %s" % [shape, state]
	# Eight output pixels of visible ivory beside the cap is a minimum visual
	# gutter, not a copy of the runtime's proportional positioning formula.
	var gutter := 8.0 / scale
	_check(_visible(pill) and header_rect.encloses(pill_rect)
		and pill_rect.position.x >= header_rect.position.x + gutter
		and pill_rect.end.x <= header_rect.end.x - gutter,
		context + ": fish balance has visible inner header margins")
	_check(absf(pill_rect.get_center().y - header_rect.get_center().y) * scale <= 1.0,
		context + ": fish balance vertically centered on header")
	_check(title.get_global_rect().end.x + 4.0 / scale <= pill_rect.position.x,
		context + ": balance leaves clear space beside full Penguins title")
	var inside := pill_rect.grow(-1.0 / scale)
	_check(inside.encloses(fish.get_global_rect()) and inside.encloses(amount.get_global_rect()),
		context + ": fish and amount stay inside their painted currency cap")
	var text_width := amount.get_theme_font("font").get_string_size(amount.text,
		HORIZONTAL_ALIGNMENT_LEFT, -1, amount.get_theme_font_size("font_size")).x
	_check(not amount.text.is_empty() and not amount.text.contains("%")
		and amount.get_line_count() == 1 and text_width <= amount.size.x + 0.5,
		context + ": complete valid balance label fits without clipping")
	var exact := "%s fish" % ExpeditionMenuStyle.grouped_amount(expected)
	_check(pill.tooltip_text == exact and pill.accessibility_name == exact,
		context + ": abbreviated balance retains exact accessible amount")


func _check_wardrobe_reference_chrome(menu: Control, shape: Vector2i) -> void:
	var footer := menu.find_child("TryOnFooter", true, false) as PanelContainer
	var title := menu.find_child("PenguinsTitleText", true, false) as Label
	var header := menu.find_child("ExpeditionHeader", true, false) as Control
	var header_face: StyleBox = (menu.find_child("SharedSnowHeader", true, false) as Control).get_theme_stylebox("panel")
	var note: Label = menu._try_on_note
	var instruction: Label = menu._try_on_instruction
	var reset: Button = menu._reset_try_on_button
	_check(header_face.get("capsule") == true and header.get_global_rect().grow(1.0).encloses(title.get_global_rect()),
		"Penguins uses approved ivory capsule header with enclosed navy title")
	_check(title.get_theme_font("font") == ExpeditionMenuStyle.display_font()
		and title.get_theme_color("font_color") == ExpeditionMenuStyle.INK,
		"Penguins live heading retains existing navy display family")
	_check(_visible(footer) and not instruction.is_visible_in_tree(),
		"normal outfit status uses one line; support line reserved for a purchase error")
	_check(note.text in ["YOUR OUTFIT", "TRYING ON"] and note.get_line_count() == 1
		and not note.text.contains("\n")
		and footer.get_global_rect().encloses(note.get_global_rect())
		and footer.get_global_rect().encloses(reset.get_global_rect())
		and note.get_global_rect().end.x <= reset.get_global_rect().position.x
		and reset.size.x < footer.size.x * 0.30,
		"one clear outfit status and compact Reset fit inside footer")
	if note.text == "TRYING ON":
		_check("unequipped" in note.accessibility_name and "Equip" in note.accessibility_name
			and "each item" in note.accessibility_name,
			"compact trying-on status retains per-item saving detail for accessibility")
	# Review at the actual target output widths, independently of the logical
	# canvas. These are visible spacing constraints, not runtime multipliers.
	var output_scale := (430.0 if shape.y > shape.x else 1280.0) / get_viewport().get_visible_rect().size.x
	_check(note.get_theme_font_size("font_size") * output_scale >= 20.0,
		"single footer heading retains readable reference scale")
	var enclosures := menu.find_children("WardrobeEnclosure", "PanelContainer", true, false)
	_check(enclosures.size() == 1, "one shared ivory wardrobe enclosure in either orientation")
	if enclosures.size() != 1:
		return
	var enclosure := enclosures[0] as PanelContainer
	var face := enclosure.get_theme_stylebox("panel") as ExpeditionMenuStyle.PaintedSurface
	var categories := menu.find_child("WardrobeCategories", true, false) as Control
	var underline := menu.find_child("WardrobeCategoryUnderline", true, false) as Control
	var gallery: ScrollContainer = menu._gallery_scroll
	var dots: Control = menu._gallery_dots
	var choices := menu.find_child("WardrobeChoices", true, false) as Control
	var choices_parent := choices.get_parent() as Control
	var choices_scroll := choices_parent.get_parent() as Control
	var first_cards: Array[Dictionary] = []
	for index: int in mini(3, menu._item_grid.get_child_count()):
		var tile := menu._item_grid.get_child(index) as Control
		var tile_geometry := _wardrobe_geometry(tile)
		tile_geometry["item"] = String(tile.get_meta("cosmetic_id"))
		tile_geometry["content"] = _wardrobe_geometry(tile.find_child("ItemContent", true, false) as Control)
		tile_geometry["portrait"] = _wardrobe_geometry(tile.find_child("ItemPortrait", true, false) as Control)
		first_cards.append(tile_geometry)
	print("[wardrobe-geometry] ", JSON.stringify({
		"shape": [shape.x, shape.y], "output_scale": output_scale,
		"enclosure": _wardrobe_geometry(enclosure),
		"choices_scroll": _wardrobe_geometry(choices_scroll),
		"choices_parent": _wardrobe_geometry(choices_parent),
		"wardrobe": _wardrobe_geometry(choices),
		"carousel": _wardrobe_geometry(menu.find_child("WardrobeCarousel", true, false) as Control),
		"gallery": _wardrobe_geometry(gallery),
		"first_cards": first_cards,
		"dots": _wardrobe_geometry(dots), "footer": _wardrobe_geometry(footer),
		"underline": _wardrobe_geometry(underline)}))
	_check(face != null and face.texture != null and not face.capsule,
		"phone and desktop choices retain the approved painted panel material")
	_check(_visible(enclosure) and enclosure.is_ancestor_of(categories)
		and enclosure.is_ancestor_of(gallery) and enclosure.is_ancestor_of(footer)
		and enclosure.get_global_rect().encloses(gallery.get_global_rect())
		and enclosure.get_global_rect().encloses(footer.get_global_rect()),
		"tabs, cards and footer share one fully visible enclosing background")
	_check(underline != null and _visible(underline)
		and enclosure.get_global_rect().encloses(underline.get_global_rect()),
		"full-row divider stays within the shared panel")
	if underline == null:
		return
	var last_tab_bottom := 0.0
	for tab: Button in menu._tab_buttons.values():
		var upper_gutter := (tab.get_global_rect().position.y - enclosure.get_global_rect().position.y) * output_scale
		_check(upper_gutter >= (10.0 if shape.y > shape.x else 12.0),
			"category face has upper panel gutter: " + tab.name)
		var icon := tab.find_child("CategoryIcon", true, false) as Control
		var caption := tab.find_child("CategoryLabel", true, false) as Control
		_check(_visible(tab) and tab.get_global_rect().encloses(icon.get_global_rect())
			and tab.get_global_rect().encloses(caption.get_global_rect()),
			"category icon and complete label stay inside visible target: " + tab.name)
		_check(tab.size.y * output_scale >= 44.0, "category retains touch-sized target: " + tab.name)
		last_tab_bottom = maxf(last_tab_bottom, tab.get_global_rect().end.y)
	var tab_gap := (underline.get_global_rect().position.y - last_tab_bottom) * output_scale
	_check(tab_gap >= 4.0 and tab_gap <= 7.0,
		"category faces leave a small visible gap above underline (4–6px plus rounding)")
	var lower_gutter := (enclosure.get_global_rect().end.y - footer.get_global_rect().end.y) * output_scale
	_check(lower_gutter >= (8.0 if shape.y > shape.x else 12.0),
		"footer leaves visible ivory beneath its full capsule in either orientation")
	var card_top := INF
	var card_bottom := 0.0
	var complete_cards := 0
	for tile: Control in menu._item_grid.get_children():
		_check_wardrobe_card_contents(tile, shape, output_scale)
		if gallery.get_global_rect().grow(1.0).encloses(tile.get_global_rect()):
			complete_cards += 1
			_check(_visible(tile) and enclosure.get_global_rect().encloses(tile.get_global_rect()),
				"every complete visible choice stays inside shared panel")
			card_top = minf(card_top, tile.get_global_rect().position.y)
			card_bottom = maxf(card_bottom, tile.get_global_rect().end.y)
	_check(complete_cards >= mini(3, menu._item_grid.get_child_count()),
		"first carousel page shows three complete composed choices")
	if complete_cards > 0:
		var card_gap := (card_top - underline.get_global_rect().end.y) * output_scale
		var footer_gap := (footer.get_global_rect().position.y - card_bottom) * output_scale
		_check(card_gap >= 8.0 and card_gap <= 13.0,
			"cards begin close to divider (8–12px plus rounding)")
		_check(footer_gap >= 0.0 and footer_gap <= 25.0,
			"pagination and footer follow cards without a large flexible blank area")
		_check(_visible(dots) and dots.get_global_rect().position.y >= card_bottom - 1.0
			and dots.get_global_rect().end.y <= footer.get_global_rect().position.y + 1.0,
			"pagination fits between cards and footer")
	# Paint transparency/curved corners still require final full-frame visual
	# comparison; geometry alone does not establish opaque ivory clearance.


func _wardrobe_geometry(control: Control) -> Dictionary:
	if control == null:
		return {"missing": true}
	var rect := control.get_global_rect()
	var minimum := control.get_combined_minimum_size()
	var result := {"name": String(control.name), "class": control.get_class(),
		"rect": [rect.position.x, rect.position.y, rect.size.x, rect.size.y],
		"minimum": [minimum.x, minimum.y],
		"custom_minimum": [control.custom_minimum_size.x, control.custom_minimum_size.y],
		"size_flags": [control.size_flags_horizontal, control.size_flags_vertical],
		"stretch_ratio": control.size_flags_stretch_ratio,
		"visible": control.is_visible_in_tree(), "clip_contents": control.clip_contents}
	if control is ScrollContainer:
		result["scroll"] = [control.scroll_horizontal, control.scroll_vertical]
	return result


func _check_wardrobe_card_contents(tile: Control, shape: Vector2i, output_scale: float) -> void:
	var portrait := tile.find_child("ItemPortrait", true, false) as TextureRect
	var name_label := tile.find_child("ItemName", true, false) as Label
	var badge := tile.find_child("ItemStatusBadge", true, false) as PanelContainer
	var caption := tile.find_child("ItemPriceOrState", true, false) as Label
	var context := "%s %s" % [shape, tile.get_meta("cosmetic_id")]
	_check(portrait != null and name_label != null and badge != null and caption != null,
		context + ": every card has artwork, name and ownership/price")
	if portrait == null or name_label == null or badge == null or caption == null:
		return
	var inner := tile.get_global_rect().grow(1.0)
	_check(portrait.is_visible_in_tree() and portrait.texture != null
		and name_label.is_visible_in_tree() and not name_label.text.is_empty()
		and badge.is_visible_in_tree() and not caption.text.is_empty()
		and inner.encloses(portrait.get_global_rect())
		and inner.encloses(name_label.get_global_rect())
		and inner.encloses(badge.get_global_rect()),
		context + ": complete card composition remains visible and contained on phone and desktop")
	_check(portrait.get_global_rect().end.y <= name_label.get_global_rect().position.y + 1.0
		and name_label.get_global_rect().end.y <= badge.get_global_rect().position.y + 1.0
		and name_label.get_visible_line_count() == name_label.get_line_count(),
		context + ": artwork, full name and badge occupy separate rows without overlap")
	_check(portrait.size.y * output_scale >= 40.0
		and portrait.size.y <= portrait.size.x * 1.35,
		context + ": thumbnail is useful art size without a tall empty blue field")
	var widest_word := 0.0
	for word: String in name_label.text.replace("\n", " ").split(" ", false):
		widest_word = maxf(widest_word, name_label.get_theme_font("font").get_string_size(
			word, HORIZONTAL_ALIGNMENT_LEFT, -1, name_label.get_theme_font_size("font_size")).x)
	_check(widest_word <= name_label.size.x + 0.5,
		context + ": whole words fit without clipped or orphaned final letters")
	var caption_width := caption.get_theme_font("font").get_string_size(caption.text,
		HORIZONTAL_ALIGNMENT_LEFT, -1, caption.get_theme_font_size("font_size")).x
	_check(badge.get_global_rect().grow(1.0).encloses(caption.get_global_rect())
		and caption_width <= caption.size.x + 0.5
		and caption.get_theme_font_size("font_size") * output_scale >= (11.5 if shape.y > shape.x else 16.0)
		and name_label.get_theme_font_size("font_size") * output_scale >= 14.0,
		context + ": complete ownership/price badge and name stay readable")
	var check := tile.find_child("ItemOwnedCheck", true, false) as TextureRect
	if check != null:
		var badge_face := badge.get_theme_stylebox("panel") as ExpeditionMenuStyle.PaintedSurface
		_check(badge_face != null and badge_face.texture != null
			and badge_face.modulate_color.g > badge_face.modulate_color.r * 2.0
			and badge.get_global_rect().encloses(check.get_global_rect()),
			context + ": owned item retains green dimensional check badge")


func _settle() -> void:
	for i in 8: await get_tree().process_frame

func _ready_preview(menu: Control) -> void:
	var deadline := Time.get_ticks_msec()+5000
	while menu._outfit_library.state == "loading" and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	_check(menu._outfit_library.state == "ready","exact complete outfit available")
	await _settle()

func _visible(control: Control) -> bool:
	if control == null or not control.is_visible_in_tree(): return false
	var rect := control.get_global_rect()
	if not get_viewport().get_visible_rect().grow(1.0).encloses(rect):
		print("[menu-composition] out of viewport: ",control.name," ",rect)
		return false
	var node := control.get_parent()
	while node != null:
		if node is ScrollContainer and not node.get_global_rect().grow(1.0).encloses(rect):
			print("[menu-composition] clipped: ",control.name," ",rect," by ",node.get_global_rect())
			return false
		node = node.get_parent()
	return true

func _feet_on_baseline(stage: Control) -> bool:
	var bounds: Rect2 = stage._opaque_bounds
	var sprite: TextureRect = stage.sprite
	if not bounds.has_area() or sprite.texture == null: return false
	var factor := sprite.size.y / sprite.texture.get_height()
	return absf(sprite.position.y + bounds.end.y * factor - stage.size.y * 0.96) < 1.0

func _check(ok: bool, message: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(message)
		push_error("[menu-composition] "+message)

func _capture(_page: Control, label: String,shape: Vector2i) -> void:
	if GameConfig.is_headless() or _out.is_empty(): return
	DisplayServer.window_move_to_foreground()
	await get_tree().create_timer(0.45).timeout
	DisplayServer.window_move_to_foreground()
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var valid := get_window().has_focus() and get_window().visible and image != null and image.get_size() == shape
	_check(valid,"focused frame: "+label)
	if not valid: return
	DirAccess.make_dir_recursive_absolute(_out)
	var path := _out.path_join("%s-%dx%d.png" % [label,shape.x,shape.y])
	_check(image.save_png(path) == OK,"saved frame: "+label)
	_frames.append({"page":label,"path":path,"focused":true,"visible":true})
