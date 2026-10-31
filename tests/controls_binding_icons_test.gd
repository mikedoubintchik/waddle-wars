extends Node
## Actual SVG decode, remapping and reference-keycap fit without font fallback.
var passed := 0
var failed := 0

func _ready() -> void:
	if not ProjectSettings.get_setting("application/config/use_custom_user_dir", false):
		get_tree().quit(2)
		return
	_test_arrow_migration()
	for shape: Vector2i in [Vector2i(1672, 941), Vector2i(1920, 1200), Vector2i(941, 1672), Vector2i(800, 1733), Vector2i(720, 1560)]:
		GameConfig.force_touch = shape.y > shape.x
		SettingsManager.reset_bindings()
		var viewport := SubViewport.new()
		viewport.size = shape
		add_child(viewport)
		var controls := load("res://scenes/menus/controls.tscn").instantiate() as Control
		viewport.add_child(controls)
		for frame: int in 4: await get_tree().process_frame
		var touch_guide := controls.find_child("TouchFieldGuide", true, false) as Control
		var keyboard_guide := controls.find_child("KeyboardFieldGuide", true, false) as Control
		check(touch_guide.visible == SettingsManager.touch_controls_enabled(), "touch instructions primary on touch input")
		check(keyboard_guide.visible != SettingsManager.touch_controls_enabled(), "keyboard instructions primary on keyboard input")
		if controls.runner_context():
			for direction: String in ["both", "up", "down"]:
				var art := touch_guide.find_child("GuidanceGesture_" + direction, true, false) as TextureRect
				check(art != null and art.texture is AtlasTexture
					and (art.texture as AtlasTexture).atlas.resource_path.ends_with("gesture_atlas_v2.png"),
					"touch action uses authored hand and directional artwork: " + direction)
				check(art != null and art.mouse_filter == Control.MOUSE_FILTER_IGNORE
					and art.texture.get_image().get_used_rect().has_area(),
					"gesture art decodes and passes input: " + direction)
		if SettingsManager.touch_controls_enabled():
			var instruction := controls.find_child("TouchInstruction_up", true, false) as Label
			check(instruction != null and instruction.get_theme_font_size("font_size") >= 30,
				"phone swipe copy retains readable logical font size")
			if shape == Vector2i(800, 1733) and controls.runner_context():
				var scroll_rect: Rect2 = controls._scroll.get_global_rect()
				var heading := controls.find_child("TouchGuideHeading", true, false) as Label
				var pause_help := controls.find_child("TouchPauseHelp", true, false) as Control
				check(heading.get_global_rect().position.y > scroll_rect.position.y + 8.0,
					"default phone heading has breathing room")
				check(scroll_rect.encloses(pause_help.get_global_rect()),
					"default phone pause help visible without scrolling")
				for direction: String in ["both", "up", "down"]:
					var lesson := controls.find_child("TouchLesson_" + direction, true, false) as Control
					var copy := controls.find_child("TouchInstruction_" + direction, true, false) as Label
					check(scroll_rect.encloses(lesson.get_global_rect()),
						"default phone entire gesture lesson visible without scrolling: " + direction)
					check(copy.get_visible_line_count() == copy.get_line_count()
						and copy.get_theme_font_size("font_size") * (430.0 / 800.0) >= 18.0,
						"default phone primary gesture copy remains large and unclipped: " + direction)
			for direction: String in ["both", "up", "down"]:
				var lesson := controls.find_child("TouchLesson_" + direction, true, false) as PanelContainer
				var title := controls.find_child("TouchTitle_" + direction, true, false) as Label
				var copy := controls.find_child("TouchInstruction_" + direction, true, false) as Label
				var detail := controls.find_child("TouchDetail_" + direction, true, false) as Label
				var art := controls.find_child("GuidanceGesture_" + direction, true, false) as TextureRect
				var interior := (lesson.get_child(0) as Control).get_global_rect()
				var face := lesson.get_global_rect()
				check(face.encloses(interior) and interior.grow(0.1).encloses(title.get_global_rect())
					and interior.grow(0.1).encloses(copy.get_global_rect())
					and interior.grow(0.1).encloses(detail.get_global_rect())
					and interior.grow(0.1).encloses(art.get_global_rect()),
					"lesson content stays inside real ivory inset: " + direction)
				check(title.get_global_rect().end.y <= copy.get_global_rect().position.y
					and copy.get_global_rect().end.y <= detail.get_global_rect().position.y
					and not art.get_global_rect().intersects(copy.get_global_rect()),
					"lesson title gesture and copy have separate space: " + direction)
				check(title.get_visible_line_count() == title.get_line_count()
					and copy.get_visible_line_count() == copy.get_line_count()
					and detail.get_visible_line_count() == detail.get_line_count(),
					"all lesson labels remain fully visible: " + direction)
				var pixel_ratio := 430.0 / 800.0 if shape == Vector2i(800, 1733) else 360.0 / shape.x
				check((interior.position.x - face.position.x) * pixel_ratio >= 16.0
					and (interior.position.y - face.position.y) * pixel_ratio >= 19.0
					and (face.end.y - interior.end.y) * pixel_ratio >= 14.0,
					"phone lesson padding extends beyond the painted rim: " + direction)
			var switcher := controls.find_child("ShowKeyboardFieldGuide", true, false) as Button
			check(switcher.custom_minimum_size.y >= 86.0,
				"phone guide switch has a full finger target")
			switcher.pressed.emit()
			for frame: int in 4: await get_tree().process_frame
			check(keyboard_guide.visible and not touch_guide.visible, "touch player can still inspect and rebind keyboard")
		if controls.runner_context():
			var slide_help := controls.find_child("ActionHint_slide", true, false) as Label
			check(slide_help != null and "short timed slide" in slide_help.text
				and "Hold" not in slide_help.text and "fall faster" in slide_help.text,
				"keyboard slide describes timed duration and airborne fast-fall")
		var expected_actions := PackedStringArray([
			"steer_left", "steer_right", "jump", "slide", "pause",
		])
		# Keep legacy icon checks usable when the race surface is enabled in a
		# future build; the runner-only MVP deliberately has no race override.
		if not controls.runner_context():
			expected_actions = SettingsManager.REMAPPABLE_ACTIONS
		if shape.x > shape.y and controls.runner_context():
			var output_scale := 1440.0 / float(shape.x)
			for action: String in expected_actions:
				var row := controls.find_child("BindingRow_" + action, true, false) as PanelContainer
				var title := row.find_child("ActionTitle_" + action, true, false) as Label
				var helper := row.find_child("ActionHint_" + action, true, false) as Label
				var face := row.get_global_rect()
				var interior := (row.get_child(0) as Control).get_global_rect()
				check(face.encloses(interior)
					and (interior.position.y - face.position.y) * output_scale >= 12.0
					and (face.end.y - interior.end.y) * output_scale >= 10.0,
					"desktop binding row reserves visible ivory beyond snow rim: " + action)
				check(interior.grow(0.1).encloses(title.get_global_rect())
					and interior.grow(0.1).encloses(helper.get_global_rect())
					and title.get_global_rect().end.y <= helper.get_global_rect().position.y,
					"desktop action and helper occupy separate contained space: " + action)
				check(title.get_visible_line_count() == title.get_line_count()
					and helper.get_visible_line_count() == helper.get_line_count()
					and title.get_theme_font_size("font_size") * output_scale >= 24.0
					and helper.get_theme_font_size("font_size") * output_scale >= 16.0,
					"desktop complete action and helper remain readable and visible: " + action)
				if not controls._scroll.get_global_rect().grow(1.0).encloses(face):
					print("[controls-binding-icons] geometry shape=%s action=%s row=%s scroll=%s" %
						[shape, action, face, controls._scroll.get_global_rect()])
				check(controls._scroll.get_global_rect().grow(1.0).encloses(face),
					"desktop binding row remains in first view: " + action)
				for family: String in ["key", "joy"]:
					var cap: Button = controls._binding_buttons[action + "/" + family]
					check(interior.grow(0.1).encloses(cap.get_global_rect()),
						"desktop rebound keycap stays in painted interior: " + action + "/" + family)
			var alternate := controls.find_child("ShowTouchFieldGuide", true, false) as Control
			var viewport_rect := Rect2(Vector2.ZERO, Vector2(shape))
			check(viewport_rect.encloses(alternate.get_global_rect())
				and viewport_rect.encloses(controls._back_button.get_global_rect())
				and not alternate.get_global_rect().intersects(controls._back_button.get_global_rect()),
				"desktop guide switch and Back remain separate and visible")
			check(controls._scroll.get_global_rect().grow(1.0).encloses(
				(controls.find_child("ControlsRebindHelp", true, false) as Control).get_global_rect()),
				"desktop rebinding cancellation help remains in first view")
		for action: String in ["shove", "use_item"]:
			for family: String in ["key", "joy"]:
				check(controls._binding_buttons.has(action + "/" + family) == (not controls.runner_context()),
					"race-only binding visibility follows mode: " + action + "/" + family)
		for action: String in expected_actions:
			for family: String in ["key", "joy"]:
				var cap: Button = controls._binding_buttons[action + "/" + family]
				var binding := SettingsManager.describe_action_binding(action, family)
				check(cap.tooltip_text == binding and cap.accessibility_name.ends_with(binding), "exact binding remains accessible: " + action + "/" + family)
				check(Rect2(Vector2.ZERO, Vector2(shape)).encloses(cap.get_global_rect()), "binding hitbox contained: " + action + "/" + family)
		for action: String in ["steer_left", "steer_right", "pause"]:
			var cap: Button = controls._binding_buttons[action + "/joy"]
			check(cap.icon != null and not cap.text.contains("◀") and not cap.text.contains("▶") and not cap.text.contains("≡"), "default pad symbol is texture-backed: " + action)
			check(cap.icon.get_image().get_used_rect().has_area(), "actual Godot SVG decoder yields visible symbol: " + action)
			check(cap.get_theme_constant("icon_max_width") < cap.size.y * 0.60, "pad symbol leaves interior cap padding: " + action)
		for action: String in ["steer_left", "steer_right", "jump", "slide"]:
			var cap: Button = controls._binding_buttons[action + "/key"]
			check(cap.text.is_empty() and cap.icon != null, "primary keyboard binding displays an arrow: " + action)
			check(cap.icon.get_image().get_used_rect().has_area(), "keyboard arrow decodes without font fallback: " + action)
		for direction: int in [JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT, JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN]:
			var event := InputEventJoypadButton.new()
			event.button_index = direction
			SettingsManager.rebind_action("steer_left", event)
			controls._refresh_all_bindings()
			var cap: Button = controls._binding_buttons["steer_left/joy"]
			check(cap.text.is_empty() and cap.icon != null and cap.icon.get_image().get_used_rect().has_area(), "remapped D-pad uses decoded arrow texture: %d" % direction)
			check(cap.tooltip_text == SettingsManager.describe_action_binding("steer_left", "joy"), "remapped D-pad retains authoritative description")
		var letter := InputEventJoypadButton.new()
		letter.button_index = JOY_BUTTON_A
		SettingsManager.rebind_action("steer_left", letter)
		controls._refresh_all_bindings()
		var remapped: Button = controls._binding_buttons["steer_left/joy"]
		check(remapped.text == "A" and remapped.icon == null, "letter remap clears obsolete directional icon")
		controls._begin_capture("jump", "key")
		check(controls._capture_overlay.visible, "styled cap retains capture behavior")
		controls._end_capture()
		check(not controls._capture_overlay.visible, "capture cancellation retains existing behavior")
		controls.free()
		viewport.free()
	SettingsManager.reset_bindings()
	for voice in AudioManager._sfx_pool:
		voice.stop(); voice.stream = null
	for player in [AudioManager._music_a, AudioManager._music_b]:
		player.stop(); player.stream = null
	await get_tree().create_timer(0.1).timeout
	print("[controls-binding-icons] DONE: %d passed, %d failed" % [passed, failed])
	get_tree().quit(1 if failed else 0)


func _test_arrow_migration() -> void:
	SettingsManager.reset_bindings()
	for entry: Array in [["steer_left", KEY_LEFT, "Left"], ["steer_right", KEY_RIGHT, "Right"], ["jump", KEY_UP, "Up"], ["slide", KEY_DOWN, "Down"]]:
		var event := InputEventKey.new()
		event.physical_keycode = entry[1]
		event.pressed = true
		check(InputMap.event_is_action(event, entry[0]), "real directional key resolves to action: " + entry[0])
		check(SettingsManager.describe_action_binding(entry[0], "key") == entry[2], "direction is primary displayed binding: " + entry[0])
	SettingsManager.settings["controls"] = {
		"slide": [{"type":"key", "code":KEY_CTRL}, {"type":"key", "code":KEY_S}, {"type":"joy_button", "index":JOY_BUTTON_B}],
		"steer_left": [{"type":"key", "code":KEY_J}],
	}
	SettingsManager.settings["controls_meta"] = {"version":0}
	SettingsManager._apply_control_remaps()
	check(SettingsManager.describe_action_binding("slide", "key") == "Down", "saved old defaults gain Down")
	check(SettingsManager.describe_action_binding("slide", "joy") == "B", "saved controller binding preserved")
	check(SettingsManager.describe_action_binding("steer_left", "key") == "J", "custom keyboard mapping preserved")
	SettingsManager._load_settings()
	SettingsManager._apply_control_remaps()
	check(SettingsManager.describe_action_binding("slide", "key") == "Down", "migration survives settings reload")
	var custom := InputEventKey.new()
	custom.physical_keycode = KEY_V
	SettingsManager.rebind_action("slide",custom)
	SettingsManager._load_settings()
	SettingsManager._apply_control_remaps()
	check(SettingsManager.describe_action_binding("slide", "key") == "V", "subsequent custom binding never overwritten")
	SettingsManager.reset_bindings()

func check(ok: bool, label: String) -> void:
	passed += int(ok)
	failed += int(not ok)
	print("[controls-binding-icons] %s %s" % ["PASS" if ok else "FAIL", label])
