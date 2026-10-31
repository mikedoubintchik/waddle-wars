extends "res://tests/mobile_ui_audit.gd"
## Offline menu geometry and explicit preference-only action checks.
const Target = preload("res://scripts/progression/cosmetic_target.gd")
const DailyTrail = preload("res://scripts/runner/runner_daily_challenge.gd")
var checks := 0


func _ready() -> void:
	var identity := String(ProjectSettings.get_setting("application/config/custom_user_dir_name", ""))
	if not ProjectSettings.get_setting("application/config/use_custom_user_dir", false) \
			or not identity.begins_with("waddle-wars-tests-"):
		get_tree().quit(2)
		return
	LeaderboardClient.set_script(OfflineLeaderboard)
	CommerceClient.set_script(OfflineCommerce)
	LeaderboardClient.set_process(false)
	CommerceClient.set_process(false)
	LeaderboardClient.force_available = false
	LayoutProfile.forced_insets = Vector4.ZERO
	for row: Dictionary in [
		{"logical": Vector2i(800, 1733), "pixels": Vector2(430, 932)},
		{"logical": Vector2i(720, 1560), "pixels": Vector2(360, 780)},
		{"logical": Vector2i(1920, 1200), "pixels": Vector2(1440, 900)},
	]:
		get_window().size = row["logical"]
		get_window().content_scale_size = row["logical"]
		GameConfig.force_touch = row["logical"].y > row["logical"].x
		await frames()
		await check_home(row["pixels"])
		await check_wardrobe(row["pixels"])
	for player: AudioStreamPlayer in [AudioManager._music_a, AudioManager._music_b]:
		player.stop()
		player.stream = null
	for player: AudioStreamPlayer in AudioManager._sfx_pool:
		player.stop()
		player.stream = null
	print("[cosmetic-target-ui] %d passed, %d failed" % [checks - _failures.size(), _failures.size()])
	get_tree().quit(0 if _failures.is_empty() else 1)


func seed_target() -> void:
	SaveManager.data = SaveManager.default_save()
	SaveManager.data["fish"] = 270
	Target.select("hat_beanie")


func check_home(pixels: Vector2) -> void:
	seed_target()
	var before := SaveManager.data.duplicate(true)
	var menu := load("res://scenes/menus/main_menu.tscn").instantiate() as Control
	add_child(menu)
	await frames()
	var target := menu.find_child("HomeSavingFor", true, false) as Button
	var daily := menu.find_child("DailyTrailEntry", true, false) as Button
	var run := menu.find_child("RunDeparture", true, false) as Button
	var ratio := pixels.x / get_viewport().get_visible_rect().size.x
	# A browser may display 800 logical pixels in a 360px physical viewport.
	# Judge phone typography at that stricter output scale, not only this fixture's.
	var readability_ratio := minf(ratio, 0.45) if pixels.x <= 430 else ratio
	var viewport_rect := get_viewport().get_visible_rect().grow(2)
	var dock := menu.find_child("HomeActionDock", true, false) as Control
	var stage := menu.find_child("HeroArtStage", true, false) as Control
	var dock_rows: Array[String] = []
	for item in dock.get_child(0).get_children():
		var row := item as Control
		if row != null and row.visible:
			dock_rows.append("%s min %.1f / size %.1f" % [
				row.name, row.get_combined_minimum_size().y, row.size.y])
	var logo := menu.get("_landscape_logo") as Control
	for control: Control in [target, daily, run, menu.find_child("DestinationDock", true, false)]:
		check(control != null and viewport_rect.encloses(control.get_global_rect()),
			"home action remains fully onscreen: %s %s; viewport %s; stage %s; dock %s; logo min %.1f / size %.1f; rows %s; fixture %s" % [
				control.name if control != null else "missing",
				control.get_global_rect() if control != null else Rect2(),
				viewport_rect, stage.get_global_rect(), dock.get_global_rect(),
				logo.get_combined_minimum_size().y, logo.size.y, dock_rows, pixels])
	check(not target.get_global_rect().intersects(daily.get_global_rect()), "daily and earned goal do not overlap")
	check(not daily.get_global_rect().intersects(run.get_global_rect()), "daily remains separate from main run")
	check(daily.size.y * ratio >= 44.0, "daily has full touch target")
	for name: String in ["DailyTrailTitle", "DailyTrailSummary", "DailyTrailCTA"]:
		var item := daily.find_child(name, true, false) as Control
		check(item != null and daily.get_global_rect().grow(-18).encloses(item.get_global_rect()),
			"daily %s stays inside safe card inset" % name)
	var face := daily.get_theme_stylebox("normal")
	check(face != null and face.get("texture") is Texture2D and not bool(face.get("capsule")),
		"daily card uses shipped small-corner snow surface, not a capsule")
	var daily_action := daily.find_child("DailyTrailRule", true, false) as Label
	check(daily_action != null and daily_action.text == "PLAY", "daily shows explicit play action")
	var explanation := daily.find_child("DailyTrailExplanation", true, false) as Label
	check(explanation != null and explanation.text == "Daily: fixed course · Run: endless"
		and explanation.get_visible_line_count() == explanation.get_line_count(),
		"daily entry visibly explains fixed course versus endless run")
	var daily_cta := daily.find_child("DailyTrailCTA", true, false) as Control
	var daily_title := daily.find_child("DailyTrailTitle", true, false) as Label
	var daily_target := daily.find_child("DailyTrailSummary", true, false) as Label
	check(daily.size.y * ratio >= 70.0, "daily card reads as a distinct action")
	check(daily_cta.size.x * readability_ratio >= 75.0
		and daily_cta.size.y * readability_ratio >= 40.0,
		"daily PLAY action has visible button area")
	check(daily_title.get_theme_font_size("font_size") * readability_ratio >= 17.0
		and daily_target.get_theme_font_size("font_size") * readability_ratio >= 16.0,
		"daily heading and target retain readable game display hierarchy")
	check((daily_cta.get_theme_stylebox("panel") as StyleBoxFlat).bg_color == Color("126d9d")
		and (daily_cta.get_theme_stylebox("panel") as StyleBoxFlat).corner_radius_top_left == 10,
		"daily PLAY uses clear blue moderate-corner action")
	var preview := target.find_child("SavingForPreview", true, false) as TextureRect
	check(preview.texture == Target.preview_texture(Target.summary()), "home uses matching saved-target preview")
	var copy := target.find_child("SavingForProgress", true, false) as Label
	var kicker := target.find_child("SavingForKicker", true, false) as Label
	var goal_name := target.find_child("SavingForName", true, false) as Label
	var view := target.find_child("SavingForView", true, false) as Label
	check(kicker.text == "NEXT OBJECTIVE" and goal_name.text == "COZY BEANIE"
		and view.text == "VIEW ›", "saved goal has game-display objective, item and action hierarchy")
	check(copy.text == "80 FISH TO GO", "home gap uses actual wallet")
	check(target.get_theme_stylebox("normal").get("texture") is Texture2D
		and not bool(target.get_theme_stylebox("normal").get("capsule")),
		"saved objective uses small-corner shipped snow card")
	var objective_copy := goal_name.get_parent() as VBoxContainer
	var painted_inset := target.get_global_rect().grow(-16)
	check(painted_inset.encloses(objective_copy.get_global_rect()),
		"objective text stack stays inside painted card rim")
	for item: Control in [kicker, goal_name, copy, view, preview]:
		check(painted_inset.encloses(item.get_global_rect()),
			"saved objective content clears painted card rim: %s in %s; safe %s at %s px" % [
				item.name, item.get_global_rect(), painted_inset, pixels])
	check(goal_name.get_theme_font_size("font_size") * readability_ratio >= 17.0
		and kicker.get_theme_font_size("font_size") * readability_ratio >= 12.0
		and view.get_theme_font_size("font_size") * readability_ratio >= 13.0,
		"saved objective display copy stays readable")
	var progress := target.find_child("SavingForBalanceProgress", true, false) as ProgressBar
	check(progress.max_value == 350 and progress.value == 270, "earned-target bar uses wallet and catalogue cost")
	check(painted_inset.encloses(progress.get_global_rect()),
		"earned-target track clears lower painted bevel: %s; safe %s at %s px" % [
			progress.get_global_rect(), painted_inset, pixels])
	for label: Label in [copy, target.find_child("SavingForName", true, false), daily.find_child("DailyTrailSummary", true, false)]:
		check(label.get_visible_line_count() == label.get_line_count(), "home copy not clipped")
		check(label.get_theme_font_size("font_size") * readability_ratio >= 14.0,
			"home copy readable at output pixels")
	check(run.pressed.get_connections().size() > 0 and daily.pressed.get_connections().size() > 0,
		"normal and daily entry have separate connected actions")
	# Long future catalogue names may wrap, but cannot turn the card into an
	# unbounded column or bury the destination dock below the viewport.
	goal_name.text = "EXPLORER RESEARCH HEADSET WITH EXTRA FUR-LINED EAR WARMERS"
	menu.call("_apply_safe_area")
	await frames()
	check(goal_name.get_visible_line_count() <= 2 and goal_name.max_lines_visible == 2,
		"long earned-item name remains a bounded two-line heading")
	check(viewport_rect.encloses(target.get_global_rect())
		and viewport_rect.encloses((menu.find_child("DestinationDock", true, false) as Control).get_global_rect())
		and target.get_global_rect().grow(-16).encloses(goal_name.get_global_rect()),
		"long earned-item name retains home actions and painted inset: %s / %s at %s px" % [
			target.get_global_rect(), goal_name.get_global_rect(), pixels])
	menu.call("_refresh_target_card")
	await frames()
	check(goal_name.text == "COZY BEANIE" and viewport_rect.encloses(target.get_global_rect()),
		"visible target-name refresh restores measured card height")
	check(SaveManager.data == before, "reading home never buys, equips or awards")
	var daily_context := DailyTrail.for_day()
	if not daily_context.is_empty():
		SaveManager.data = DailyTrail.record_result(SaveManager.data, daily_context, 500.0, 100, 5, false)
		menu.call("_refresh_daily_entry")
		check(daily_action.text == "RETRY" and daily_target.text == "1,200 m finish",
			"daily retry retains objective and explicit action")
		SaveManager.data = DailyTrail.record_result(SaveManager.data, daily_context, 1200.0, 300, 12, true)
		menu.call("_refresh_daily_entry")
		check(daily_action.text == "AGAIN" and daily_target.text == "1,200 m · Complete"
			and daily.accessibility_name.contains("Unlimited tries"),
			"daily completion remains replayable with full rules accessible")
		SaveManager.data = before.duplicate(true)
		menu.call("_refresh_daily_entry")
	SaveManager.data["fish"] = 400
	menu.call("_on_fish_changed", 400)
	check(copy.text == "READY · 350 FISH"
		and target.accessibility_name.contains("Ready to buy")
		and not Progression.is_cosmetic_unlocked("hat_beanie"),
		"ready objective is visible and accessible without granting ownership")
	var owned: Array = Progression.unlocked_cosmetics().duplicate()
	owned.append("hat_beanie")
	SaveManager.data["unlocked_cosmetics"] = owned
	menu.call("_refresh_target_card")
	check(not target.visible and SaveManager.get_value(Target.SAVE_KEY) == "", "owned target clears and disappears")
	menu.free()
	await frames()


func check_wardrobe(pixels: Vector2) -> void:
	seed_target()
	var menu := load("res://scenes/menus/customize.tscn").instantiate() as Control
	add_child(menu)
	await frames()
	check(menu.get("_selected_id") == "hat_beanie", "wardrobe opens on pinned earned item")
	var button := menu.find_child("SavingForAction", true, false) as Button
	var status := menu.find_child("SavingForStatus", true, false) as Label
	var ratio := pixels.x / get_viewport().get_visible_rect().size.x
	check(button != null and button.visible and button.text == "CLEAR GOAL", "pinned item exposes explicit clear")
	check(get_viewport().get_visible_rect().grow(2).encloses(button.get_global_rect()), "target selector visible")
	check(button.size.y * ratio >= 44.0, "target selector has full touch height")
	check(status.get_theme_font_size("font_size") * ratio >= 14.0, "wardrobe target copy readable")
	check_wardrobe_composition(menu, pixels)
	var before := SaveManager.data.duplicate(true)
	before.erase(Target.SAVE_KEY)
	button.pressed.emit()
	check(Target.summary().is_empty() and button.text == "SAVE FOR", "clear action only clears target")
	button.pressed.emit()
	check(Target.summary().get("id") == "hat_beanie", "save-for action persists selected item")
	var after := SaveManager.data.duplicate(true)
	after.erase(Target.SAVE_KEY)
	check(before == after, "save-for and clear do not change wallet, ownership or outfit")
	menu.call("_select_category", "trail")
	menu.call("_select_item", "trail_snowflake")
	await frames()
	button.pressed.emit()
	check(Target.summary().get("id") == "trail_snowflake", "another item replaces one goal")
	check(Target.preview_texture(Target.summary()) == TrailEffect._particle_texture("trail_snowflake"), "trail goal uses gameplay particle")
	await frames()
	check_wardrobe_composition(menu, pixels)
	menu.call("_select_category", "body")
	menu.call("_select_item", "body_classic")
	await frames()
	check_wardrobe_composition(menu, pixels)
	menu.free()
	await frames()


func check_wardrobe_composition(menu: Control, pixels: Vector2) -> void:
	var ratio := pixels.x / get_viewport().get_visible_rect().size.x
	var portrait := get_viewport().get_visible_rect().size.y > get_viewport().get_visible_rect().size.x
	var goal := menu.find_child("SavingForCard", true, false) as PanelContainer
	var status := menu.find_child("SavingForStatus", true, false) as Label
	var action := menu.find_child("SavingForAction", true, false) as Button
	check(goal != null and not goal.get_theme_stylebox("panel") is StyleBoxEmpty,
		"saving-goal copy has an opaque painted content surface")
	if goal != null:
		check(goal.get_global_rect().grow(1).encloses(status.get_global_rect()),
			"complete saving-goal copy stays within its painted card")
		if action.visible:
			check(goal.get_global_rect().grow(1).encloses(action.get_global_rect()),
				"save/clear action stays within the goal card")
	check(status.get_visible_line_count() == status.get_line_count(), "saving-goal copy shows every wrapped line")
	var viewport := get_viewport().get_visible_rect()
	var outer := menu.find_child("ExpeditionContentScroll", true, false) as ScrollContainer
	var gallery := menu.find_child("WardrobeGalleryScroll", true, false) as ScrollContainer
	var carousel := menu.find_child("WardrobeCarousel", true, false) as Control
	check(outer.get_global_rect().grow(1).encloses(carousel.get_global_rect()),
		"complete wardrobe carousel fits the first-view outer scroll viewport")
	check(viewport.grow(1).encloses(carousel.get_global_rect()), "complete wardrobe carousel stays onscreen")
	var dots := menu.find_child("WardrobePages", true, false) as Control
	var footer := menu.find_child("TryOnFooter", true, false) as Control
	check(carousel.get_global_rect().end.y <= dots.get_global_rect().position.y,
		"complete cards clear the fixed page dots")
	check(dots.get_global_rect().end.y <= footer.get_global_rect().position.y
		and viewport.grow(1).encloses(footer.get_global_rect()), "page dots and try-on footer remain separate and visible")
	var equip := menu.find_child("OutfitEquipAction", true, false) as Button
	check(equip.size.y * ratio >= 44.0, "purchase/equip action retains full touch height")
	var grid := menu.get("_item_grid") as GridContainer
	for tile: Button in grid.get_children():
		var bounds := tile.get_global_rect()
		check(bounds.position.y >= gallery.get_global_rect().position.y - 1.0
			and bounds.end.y <= gallery.get_global_rect().end.y + 1.0,
			"item card fits complete vertical gallery viewport")
		if portrait:
			continue # Phone cards deliberately use art plus the selected-item detail.
		var name_label := tile.find_child("ItemName", true, false) as Label
		var badge := tile.find_child("ItemStatusBadge", true, false) as Control
		check(badge.is_visible_in_tree() and bounds.grow(1).encloses(badge.get_global_rect()),
			"desktop full price/owned/equipped badge fits its card")
		check(badge.get_global_rect().end.y <= outer.get_global_rect().end.y + 1.0,
			"desktop price/ownership stays above the outer clipping edge")
		check(name_label.get_visible_line_count() == name_label.get_line_count()
			and name_label.get_theme_font_size("font_size") * ratio >= 14.0,
			"desktop full item name remains readable")
		for caption: Label in badge.find_children("*", "Label", true, false):
			check(caption.get_theme_font_size("font_size") * ratio >= 14.0
				and badge.get_global_rect().grow(1).encloses(caption.get_global_rect()),
				"desktop ownership and price copy retain readable contained text")


func frames() -> void:
	for frame: int in 6:
		await get_tree().process_frame


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		_failures.append(message)
		push_error("[cosmetic-target-ui] " + message)
