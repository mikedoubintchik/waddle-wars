extends "res://tests/mobile_ui_audit.gd"
## Real menu geometry/state, isolated save and offline transports. No captures,
## purchases, run start, or simulated reward grants occur in this presentation test.

var _repeat_checks := 0


func _ready() -> void:
	if not ProjectSettings.get_setting("application/config/use_custom_user_dir", false):
		get_tree().quit(2)
		return
	LeaderboardClient.set_script(OfflineLeaderboard)
	CommerceClient.set_script(OfflineCommerce)
	LeaderboardClient.set_process(false)
	CommerceClient.set_process(false)
	LeaderboardClient.force_available = false
	LayoutProfile.forced_insets = Vector4.ZERO
	SettingsManager.settings["accessibility"]["reduced_flashing"] = true
	for row: Dictionary in [
		{"logical": Vector2i(800, 1733), "pixels": Vector2(430, 932)},
		{"logical": Vector2i(720, 1560), "pixels": Vector2(360, 780)},
		{"logical": Vector2i(800, 1733), "pixels": Vector2(430, 932),
			"insets": Vector4(24.0, 109.707085, 24.0, 63.22103)},
		{"logical": Vector2i(1920, 1200), "pixels": Vector2(1440, 900)},
	]:
		LayoutProfile.forced_insets = row.get("insets", Vector4.ZERO)
		get_window().size = row["logical"]
		get_window().content_scale_size = row["logical"]
		GameConfig.force_touch = row["logical"].y > row["logical"].x
		await _wait_layout()
		await _daily_entry(row["pixels"])
		await _mission_board(row["pixels"])
		await _shop_names(row["pixels"])
		if not GameConfig.force_touch:
			await _wardrobe_names()
	for player: AudioStreamPlayer in [AudioManager._music_a, AudioManager._music_b]:
		player.stop()
		player.stream = null
	for player: AudioStreamPlayer in AudioManager._sfx_pool:
		player.stop()
		player.stream = null
	print("[runner-repeat-menu] DONE: %d passed, %d failed" % [_repeat_checks - _failures.size(), _failures.size()])
	get_tree().quit(0 if _failures.is_empty() else 1)



func _daily_entry(pixels: Vector2) -> void:
	SaveManager.data = SaveManager.default_save()
	var menu := load("res://scenes/menus/main_menu.tscn").instantiate() as Control
	add_child(menu)
	await _wait_layout()
	var daily := menu.find_child("DailyTrailEntry", true, false) as Button
	var explanation := daily.find_child("DailyTrailExplanation", true, false) as Label
	var summary := daily.find_child("DailyTrailSummary", true, false) as Label
	var action := daily.find_child("DailyTrailRule", true, false) as Label
	var run := menu.find_child("RunDeparture", true, false) as Button
	var ratio := pixels.x / get_viewport().get_visible_rect().size.x
	_expect(summary.text == "1,200 m finish" and explanation.text == String(RunnerDailyChallenge.summary(SaveManager.data).variant_name) + " · Fixed course",
		"daily entry explains fixed daily course and finish versus endless run")
	_expect(daily.tooltip_text.contains("Unlimited tries") and run.accessibility_name.contains("endless"),
		"mode details preserve retry rules and ordinary endless identity")
	for label: Label in [summary, explanation, action]:
		_expect(daily.get_global_rect().grow(1.0).encloses(label.get_global_rect())
			and label.get_visible_line_count() == label.get_line_count(), "daily entry full copy stays in snow card: " + label.text)
		_expect(label.get_theme_font_size("font_size") * ratio >= 14.0,
			"daily mode explanation/action readable at output size: " + label.text)
	_expect(explanation.get_global_rect().position.y >= summary.get_global_rect().end.y,
		"daily mode explanation has dedicated compact line below main row")
	var snapshot := SaveManager.data.duplicate(true)
	menu.call("_refresh_daily_entry")
	_expect(SaveManager.data == snapshot, "reading daily definition never starts a run or changes progress")
	menu.free()
	await _wait_layout()

func _mission_board(pixels: Vector2) -> void:
	SaveManager.data = SaveManager.default_save()
	SaveManager.set_value(RunnerMissions.SAVE_KEY_PACING, RunnerMissions.PACING_VERSION)
	var model := RunnerMissions.new()
	model.load_state()
	var stored: Array = SaveManager.get_value(RunnerMissions.SAVE_KEY_SET, []).duplicate(true)
	for index: int in stored.size():
		stored[index]["progress"] = minf(float(stored[index]["target"]), [340.0, 12.0, 3.0][index])
	SaveManager.set_value(RunnerMissions.SAVE_KEY_SET, stored)
	model.load_state()
	var snapshot := SaveManager.data.duplicate(true)
	var menu := load("res://scenes/menus/main_menu.tscn").instantiate() as Control
	add_child(menu)
	await _wait_layout()
	menu.call("_show_missions")
	await _wait_layout()
	var overlay := menu.get("_premium_overlay") as Control
	var frame := overlay.find_child("MissionCardsScroll", true, false) as Control
	var scroll := overlay.find_child("MissionGoalsScroll", true, false) as ScrollContainer
	var pixel_ratio := pixels.x / get_viewport().get_visible_rect().size.x
	var rows := model.rows()
	for index: int in rows.size():
		var card := overlay.find_child("MissionStrip%d" % index, true, false) as Control
		var title := card.find_child("MissionDescription", true, false) as Label
		var count := card.find_child("MissionProgressCount", true, false) as Label
		var progress := card.find_child("MissionProgress", true, false) as ProgressBar
		_expect(title.text == String(rows[index]["text"]).to_upper(), "full mission wording preserved")
		_expect(count.text.begins_with("%s / %s" % [RunnerMissions._group(int(rows[index]["current"])), RunnerMissions._group(int(rows[index]["target"]))]), "numeric progress comes from actual mission model")
		_expect(is_equal_approx(progress.value, float(rows[index]["progress"])), "bar matches actual mission progress")
		_expect(card.get_global_rect().encloses(title.get_global_rect())
			and card.get_global_rect().encloses(count.get_global_rect())
			and card.get_global_rect().encloses(progress.get_global_rect()), "mission title count and bar fit inside painting")
		_expect(title.get_global_rect().end.y <= count.get_global_rect().position.y
			and count.get_global_rect().end.y <= progress.get_global_rect().position.y, "mission information has separate rows")
		_expect(title.get_theme_font_size("font_size") * pixel_ratio >= 17.0
			and count.get_theme_font_size("font_size") * pixel_ratio >= 16.0, "mission title and count readable at output size")
		_expect(title.get_visible_line_count() == title.get_line_count()
			and count.get_visible_line_count() == count.get_line_count(), "mission labels show all lines")
		if not scroll.get_global_rect().grow(1.0).encloses(card.get_global_rect()):
			_print_mission_enclosure_diagnostic(overlay, pixels, index, card, scroll, frame)
		_expect(scroll.get_global_rect().grow(1.0).encloses(card.get_global_rect()), "all three mission cards visible in first view")
	var reward := overlay.find_child("MissionBoardRewardText", true, false) as Label
	var summary := model.board_summary()
	_expect(reward.text.contains("+%d fish" % summary["fish_reward"])
		and reward.text.contains("+%d XP" % summary["xp_reward"]), "board reward displayed from summary API")
	_expect(reward.get_visible_line_count() == reward.get_line_count(), "reward summary fully visible")
	_expect(reward.get_theme_font_size("font_size") * pixel_ratio >= 16.0,
		"board reward readable at output size")
	_expect(reward.get_theme_color("font_shadow_color").a == 0.0,
		"compact board reward uses crisp unshadowed lettering")
	var run := overlay.find_child("MissionRunNow", true, false) as Button
	_expect(frame.get_global_rect().grow(1.0).encloses(run.get_global_rect())
		and run.pressed.get_connections().size() > 0, "Run Now remains visible and connected")
	_expect(run.get_parent() == frame and not scroll.is_ancestor_of(run), "Run Now is pinned outside scrolling goals")
	_expect(run.size.y * pixel_ratio >= 44.0, "Run Now keeps full finger target")
	_expect(SaveManager.data == snapshot, "opening mission page never awards or changes progress")
	var pending := summary.duplicate()
	pending["pending_next_board"] = true
	var pending_copy: String = menu.call("_mission_board_copy", pending)
	_expect(pending_copy.contains("Next board on your next run") and not pending_copy.contains("earned"), "pending board does not claim ungranted next reward")
	menu.free()
	await _wait_layout()


func _print_mission_enclosure_diagnostic(overlay: Control, pixels: Vector2,
		index: int, card: Control, scroll: ScrollContainer, frame: Control) -> void:
	var cards := overlay.find_child("MissionCards", true, false) as Control
	var reward := overlay.find_child("MissionBoardReward", true, false) as Control
	var reward_text := overlay.find_child("MissionBoardRewardText", true, false) as Label
	var run := overlay.find_child("MissionRunNow", true, false) as Control
	var row_geometry: Array[Dictionary] = []
	for child: Node in cards.get_children():
		if child is Control:
			var geometry := _mission_control_geometry(child as Control)
			var title := child.find_child("MissionDescription", true, false) as Label
			var count := child.find_child("MissionProgressCount", true, false) as Label
			geometry["title"] = _mission_control_geometry(title)
			geometry["title_lines"] = title.get_line_count()
			geometry["title_unwrapped_width"] = title.get_theme_font("font").get_string_size(
				title.text, HORIZONTAL_ALIGNMENT_LEFT, -1, title.get_theme_font_size("font_size")).x
			geometry["count"] = _mission_control_geometry(count)
			row_geometry.append(geometry)
	var viewport_size := get_viewport().get_visible_rect().size
	print("[runner-repeat-menu] MISSION_ENCLOSURE_DIAGNOSTIC ", JSON.stringify({
		"viewport": [viewport_size.x, viewport_size.y],
		"output_pixels": [pixels.x, pixels.y],
		"window_size": [get_window().size.x, get_window().size.y],
		"content_scale_size": [get_window().content_scale_size.x, get_window().content_scale_size.y],
		"safe_insets": str(LayoutProfile.forced_insets),
		"card_index": index,
		"scroll": _mission_control_geometry(scroll),
		"scroll_vertical": scroll.scroll_vertical,
		"card": _mission_control_geometry(card),
		"all_cards": row_geometry,
		"cards_stack": _mission_control_geometry(cards),
		"frame": _mission_control_geometry(frame),
		"reward": _mission_control_geometry(reward),
		"reward_text": _mission_control_geometry(reward_text),
		"reward_line_count": reward_text.get_line_count(),
		"run": _mission_control_geometry(run),
		"bottom_overflow": card.get_global_rect().end.y - scroll.get_global_rect().end.y,
	}))


func _mission_control_geometry(control: Control) -> Dictionary:
	var rect := control.get_global_rect()
	var minimum := control.get_combined_minimum_size()
	return {
		"name": String(control.name),
		"rect": [rect.position.x, rect.position.y, rect.size.x, rect.size.y],
		"minimum": [minimum.x, minimum.y],
		"custom_minimum": [control.custom_minimum_size.x, control.custom_minimum_size.y],
	}


func _shop_names(pixels: Vector2) -> void:
	var before := SaveManager.data.duplicate(true)
	var menu := load("res://scenes/menus/cosmetic_shop.tscn").instantiate() as Control
	add_child(menu)
	await _wait_layout()
	var pixel_ratio := pixels.x / get_viewport().get_visible_rect().size.x
	for label: Node in menu.find_children("BundleName", "Label", true, false):
		var caption := label as Label
		var stack := caption.get_parent() as Control
		var button := stack.get_parent() as Button
		_expect(button.get_global_rect().grow(1.0).encloses(caption.get_global_rect()), "bundle name fits complete selector")
		_expect(caption.get_theme_font_size("font_size") * pixel_ratio >= 14.0, "bundle name never shrinks below readable floor")
		_expect(caption.get_visible_line_count() == caption.get_line_count()
			and caption.get_line_count() <= 2, "full bundle name fits reserved two-line band")
	var backing := menu.find_child("ShopStatusBacking", true, false) as PanelContainer
	_expect(backing != null and (backing.get_theme_stylebox("panel") as StyleBoxFlat).bg_color.a == 1.0, "shop status has opaque quiet backing")
	var status: Label = null
	for child: Node in menu.get_children():
		if child is PremiumCosmeticShop:
			status = child.get("_status_label") as Label
			break
	_expect(status != null and status.get_theme_font_size("font_size") * pixel_ratio >= 14.0, "shop status copy readable at output size")
	_expect(SaveManager.data == before, "reading shop does not buy or equip")
	menu.free()
	await _wait_layout()


func _wardrobe_names() -> void:
	var menu := load("res://scenes/menus/customize.tscn").instantiate() as Control
	add_child(menu)
	await _wait_layout()
	var expected := ["hat_earwarmers", "hat_headset", "hat_crown", "scarf_rainbow", "trail_rainbow", "trail_snowflake"]
	var checked: Dictionary = {}
	for category: String in ["hat", "scarf", "trail"]:
		menu.call("_select_category", category)
		await _wait_layout()
		for tile: Node in (menu.get("_item_grid") as GridContainer).get_children():
			var id := String(tile.get_meta("cosmetic_id", ""))
			var label := tile.find_child("ItemName", true, false) as Label
			if not id in expected:
				continue
			_expect(label != null, "wardrobe item has its visible name: " + id)
			if label == null:
				continue
			checked[id] = true
			_expect(label.text == String(CosmeticsDB.get_item(id).get("name", "")).to_upper(), "wardrobe name matches uppercase catalogue label: " + id)
			_expect(label.text_overrun_behavior == TextServer.OVERRUN_NO_TRIMMING and not label.clip_text, "wardrobe name never silently ellipsized: " + label.text)
			_expect(label.get_line_count() <= 2 and label.get_visible_line_count() == label.get_line_count(), "wardrobe name fits two readable lines: " + label.text)
			_expect((tile as Control).get_global_rect().grow(1.0).encloses(label.get_global_rect()), "wardrobe name inside its card: " + label.text)
	_expect(checked.size() == expected.size(), "all six previously truncated names checked by cosmetic identity")
	menu.free()
	await _wait_layout()


func _wait_layout() -> void:
	for frame: int in 6:
		await get_tree().process_frame


func _expect(ok: bool, message: String) -> void:
	_repeat_checks += 1
	if not ok:
		_failures.append(message)
		push_error("[runner-repeat-menu] " + message)
