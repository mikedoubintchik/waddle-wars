extends Node
## Live state regression for illustrated menus. Raster fidelity checked separately.

class OfflineShop:
	extends PremiumCosmeticShop
	func _ready() -> void:
		UITheme.apply_ui_scale(self)
		_client = null
		_build()
		_update()

class OfflineMenu extends "res://scripts/ui/main_menu_premium.gd":
	func _ready() -> void:
		_profile = LayoutProfile.for_viewport(get_viewport())

class OfflineBoard extends "res://scripts/ui/leaderboard_premium.gd":
	func _ready() -> void:
		_build()

var _passes := 0
var _failures := 0

func _ready() -> void:
	SettingsManager.set_setting("accessibility", "reduced_flashing", true)
	for viewport_size: Vector2i in [Vector2i(800, 1422), Vector2i(1920, 1080)]:
		var viewport := SubViewport.new()
		viewport.size = viewport_size
		add_child(viewport)
		var shop := OfflineShop.new()
		viewport.add_child(shop)
		await get_tree().process_frame
		_check(shop._selector_buttons.size() == CommerceCatalog.products().size(), "every real product keeps a selector")
		for product: Dictionary in CommerceCatalog.products():
			var id := String(product["id"])
			shop._select_product(id)
			var shown := 0
			for card: Control in shop._detail_cards.values():
				shown += int(card.visible)
			_check(shown == 1 and (shop._detail_cards[id] as Control).visible, "selected product owns exactly one detail")
			_check(shop._selected_banner.text == String(product["name"]).to_upper(), "banner shows actual catalogue name")
			_check((shop._buttons[id] as Button).disabled and (shop._price_labels[id] as Label).text == "Price unavailable", "unavailable provider never invents price or enables purchase")
		shop.free()
		var achievements := load("res://scenes/menus/achievements.tscn").instantiate() as Control
		viewport.add_child(achievements)
		await get_tree().process_frame
		_check(achievements._achievement_buttons.size() == AchievementsDB.RUNNER_ORDER.size() + _earned_legacy(), "every real achievement retained")
		for id: String in AchievementsDB.RUNNER_ORDER:
			achievements._select_achievement(id)
			_check(achievements._selected_id == id and _has_text(achievements._detail, String(AchievementsDB.get_item(id)["desc"])), "selected achievement shows authoritative description: " + id)
		_check(_three_columns(achievements) == (3 if _earned_legacy() > 0 else 2), "both badge groups keep three columns")
		achievements.free()
		var credits := load("res://scenes/menus/credits.tscn").instantiate() as Control
		viewport.add_child(credits)
		await get_tree().process_frame
		var back := credits.find_child("CreditsIllustratedBack", true, false) as Button
		var licenses := _button(credits, "LICENSES")
		_check(back != null and licenses != null and not _under_scroll(back) and not _under_scroll(licenses), "credits footer reachable independently of journal scroll")
		_check(_has_text(credits, "Lilita One · Juan Montoreano\nAtkinson Hyperlegible Next · Braille Institute\nSIL Open Font License 1.1"), "font attribution preserved")
		credits.free()
		var controls := load("res://scenes/menus/controls.tscn").instantiate() as Control
		viewport.add_child(controls)
		await get_tree().process_frame
		var expected_actions := PackedStringArray([
			"steer_left", "steer_right", "jump", "slide", "pause",
		])
		if not controls.runner_context():
			expected_actions = SettingsManager.REMAPPABLE_ACTIONS
		_check(controls._binding_buttons.size() == expected_actions.size() * 2,
			"every mode-relevant action remains remappable for keyboard and pad")
		for action: String in ["shove", "use_item"]:
			for family: String in ["key", "joy"]:
				_check(controls._binding_buttons.has(action + "/" + family) == (not controls.runner_context()),
					"race-only binding visibility follows mode: " + action + "/" + family)
		for action: String in expected_actions:
			_check(controls.find_child("ActionIcon_" + action, true, false) != null, "action art exists: " + action)
			for family: String in ["key", "joy"]:
				var key := "%s/%s" % [action, family]
				var cap: Button = controls._binding_buttons[key]
				_check(cap.tooltip_text == SettingsManager.describe_action_binding(action, family) and cap.accessibility_name.ends_with(SettingsManager.describe_action_binding(action, family)), "keycap shows actual binding: " + key)
		controls._begin_capture("jump", "key")
		_check(controls._capture_overlay.visible and controls._capturing_action == "jump", "styled keycap still enters capture")
		controls._end_capture()
		_check(not controls._capture_overlay.visible and controls._capturing_action.is_empty(), "capture cancel remains safe")
		controls.free()
		await _check_menu_rollout(viewport)
		viewport.free()
	# Let the audio thread retire headless focus-hover playback before exit.
	for player: AudioStreamPlayer in AudioManager._sfx_pool:
		player.stop()
		player.stream = null
	await get_tree().create_timer(0.08).timeout
	print("[menu_fidelity] DONE: %d passed, %d failed" % [_passes, _failures])
	get_tree().quit(0 if _failures == 0 else 1)

func _check_menu_rollout(viewport: SubViewport) -> void:
	var saved_progress := SaveManager.data.duplicate(true)
	var menu := OfflineMenu.new()
	menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	viewport.add_child(menu)
	menu._open_missions_reference_overlay()
	for _mission_frame in 6: await get_tree().process_frame
	var reward := menu.find_child("MissionBoardRewardText", true, false) as Label
	var reward_plate := reward.get_parent() as Control
	var goals := menu.find_child("MissionGoalsScroll", true, false) as ScrollContainer
	var frame := menu.find_child("MissionCardsScroll", true, false) as Control
	var run := menu.find_child("MissionRunNow", true, false) as Button
	_check(not goals.is_ancestor_of(reward) and reward_plate.get_parent() == frame,
		"board reward is available without scrolling goals")
	_check(frame.get_global_rect().grow(1).encloses(reward_plate.get_global_rect())
		and reward_plate.get_global_rect().encloses(reward.get_global_rect())
		and reward.get_visible_line_count() == reward.get_line_count()
		and reward_plate.get_global_rect().end.y <= run.get_global_rect().position.y,
		"complete board reward fits above departure action")
	_check(reward.text.contains("fish") and reward.text.contains("XP")
		and reward.get_theme_font("font") == ExpeditionMenuStyle.display_font(),
		"board reward retains both grants in compact display type")
	menu._open_account_reference_overlay()
	for _account_frame in 6: await get_tree().process_frame
	var metrics := menu.find_child("AccountMetricColumns", true, false) as Control
	for cell: Node in metrics.get_children():
		if not cell is VBoxContainer: continue
		var value := cell.get_node("Value") as Label
		var caption := cell.get_node("Caption") as Label
		_check(value.get_theme_font_size("font_size") > caption.get_theme_font_size("font_size"),
			"account value is more prominent than its caption")
		value.text = "9,999,999"
		for _value_frame in 2: await get_tree().process_frame
		_check(value.get_theme_font("font").get_string_size(value.text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, value.get_theme_font_size("font_size")).x <= value.size.x + 1,
			"grouped large account value fits its equal-width column")
	var fish := metrics.get_node("AccountMetricFISH").get_child(0) as TextureRect
	_check(fish.texture is AtlasTexture and fish.texture.atlas == RunnerHUDArt.sprite("fish"),
		"account uses trimmed gameplay collectible fish")
	var change_name := menu.find_child("AccountChangeName", true, false) as Button
	var account_scale := menu._account_scale()
	_check(change_name.custom_minimum_size.y >= account_scale *
		(110 if viewport.size.y > viewport.size.x else 80), "Change Name retains the full enlarged action height")
	menu.free()
	var board := OfflineBoard.new()
	board.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	viewport.add_child(board)
	var status := board.find_child("BoardPostStatus", true, false) as Label
	var surface := status.get_parent() as PanelContainer
	var skin := surface.get_theme_stylebox("panel") as StyleBoxFlat
	_check(skin != null and skin.bg_color.a == 1.0 and skin.content_margin_top > 0
		and skin.content_margin_left > 0, "board recovery message has opaque inset and readable padding")
	_check(status.get_theme_font("font") == ExpeditionMenuStyle.display_font(),
		"short board recovery message uses compact support type")
	if viewport.size.y > viewport.size.x:
		_check(status.get_theme_font_size("font_size") * 360.0 / float(viewport.size.x) >= 16.0
			and status.get_theme_color("font_shadow_color").a == 0.0,
			"recovery status is crisp and readable at360px output")
	board.free()
	SaveManager.data = saved_progress

func _check(passed: bool, label: String) -> void:
	if passed: _passes += 1
	else: _failures += 1
	print("[menu_fidelity] %s %s" % ["PASS" if passed else "FAIL", label])

func _has_text(node: Node, text: String) -> bool:
	if node is Label and node.text == text: return true
	for child: Node in node.get_children():
		if _has_text(child, text): return true
	return false

func _button(node: Node, text: String) -> Button:
	if node is Button and node.text == text: return node
	for child: Node in node.get_children():
		var found := _button(child, text)
		if found != null: return found
	return null

func _under_scroll(node: Node) -> bool:
	var parent := node.get_parent()
	while parent != null:
		if parent is ScrollContainer: return true
		parent = parent.get_parent()
	return false

func _three_columns(node: Node) -> int:
	var count := 1 if node is GridContainer and node.columns == 3 else 0
	for child: Node in node.get_children(): count += _three_columns(child)
	return count

func _earned_legacy() -> int:
	var count := 0
	for id: String in AchievementsDB.LEGACY_ORDER:
		if Progression.is_achievement_unlocked(id): count += 1
	return count
