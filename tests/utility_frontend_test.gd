extends Node
## Structural and runtime contract for premium utility screens.

const SCREEN_SCENES: Dictionary = {
	"achievements": "res://scenes/menus/achievements.tscn",
	"settings": "res://scenes/menus/settings.tscn",
	"leaderboard": "res://scenes/menus/leaderboard.tscn",
	"controls": "res://scenes/menus/controls.tscn",
	"credits": "res://scenes/menus/credits.tscn",
}
const OWNED_SCRIPTS: PackedStringArray = [
	"res://scripts/ui/achievements_premium.gd",
	"res://scripts/ui/settings_premium.gd",
	"res://scripts/ui/leaderboard_premium.gd",
	"res://scripts/ui/controls_menu.gd",
	"res://scripts/ui/credits_premium.gd",
	"res://scripts/ui/pause_menu.gd",
	"res://scripts/ui/utility_screen_layout.gd",
]
const FORBIDDEN_RENDER_NODES: PackedStringArray = [
	"SubViewport", "Node3D", "GPUParticles", "CPUParticles",
]

var _checks: int = 0
var _failures: int = 0


func _ready() -> void:
	_check_geometry_contract()
	_check_source_contract()
	await _check_retired_safe_rect_callback()
	await _check_live_rotation_contract()
	await _check_runtime_screens()
	await _check_runner_controls()
	await _check_phone_utility_readability()
	await _check_pause_overlay()
	# Pause toggles and hover checks start real UI sounds even with Dummy audio.
	# Let their playback references retire before the headless test quits.
	for player: AudioStreamPlayer in AudioManager._sfx_pool:
		player.stop()
		player.stream = null
	for player: AudioStreamPlayer in [AudioManager._music_a, AudioManager._music_b]:
		player.stop()
		player.stream = null
	await get_tree().create_timer(0.1).timeout
	print("[utility-frontend] DONE: %d/%d checks passed" % [
		_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


func _check_retired_safe_rect_callback() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(960, 540)
	add_child(viewport)
	var host := Control.new()
	viewport.add_child(host)
	var before := viewport.size_changed.get_connections().size()
	var page := Control.new()
	host.add_child(page)
	UtilityScreenLayout.bind_safe_rect(host, page)
	var listeners := viewport.size_changed.get_connections()
	_check(listeners.size() == before + 1, "safe rectangle installs one resize listener")
	var dispatched: Callable = listeners.back()["callable"]
	page.free()
	_check(viewport.size_changed.get_connections().size() == before,
		"retired page disconnects resize listener immediately")
	# Signal delivery may already have retained this Callable when another
	# listener rebuilt the page. Calling it must remain safe after retirement.
	dispatched.call()
	host.free()
	dispatched.call()
	var replacement := Control.new()
	viewport.add_child(replacement)
	UtilityScreenLayout.bind_safe_rect(replacement, replacement)
	viewport.size = Vector2i(540, 960)
	await get_tree().process_frame
	var profile := LayoutProfile.for_viewport(viewport)
	_check(is_equal_approx(replacement.offset_left, profile.safe_insets.x)
		and is_equal_approx(replacement.offset_bottom, -profile.safe_insets.w),
		"replacement page continues receiving live safe insets")
	viewport.queue_free()
	await get_tree().process_frame


func _check_geometry_contract() -> void:
	var matrix: Array[Dictionary] = [
		{"size": Vector2(540, 960), "insets": Vector4(24, 36, 24, 34), "portrait": true},
		{"size": Vector2(1080, 1920), "insets": Vector4(28, 52, 28, 42), "portrait": true},
		{"size": Vector2(960, 540), "insets": Vector4(20, 18, 20, 18), "portrait": false},
		{"size": Vector2(1920, 1080), "insets": Vector4.ZERO, "portrait": false},
		{"size": Vector2(2400, 1080), "insets": Vector4(44, 18, 44, 18), "portrait": false},
		{"size": Vector2(1600, 1200), "insets": Vector4.ZERO, "portrait": false},
	]
	for item: Dictionary in matrix:
		var size: Vector2 = item["size"]
		var profile := LayoutProfile.for_view_size(size, item["insets"])
		var width := UtilityScreenLayout.page_width(profile, 1180.0, 300.0)
		_check(width <= profile.safe_rect.size.x + 0.001,
			"page stays inside safe width at %dx%d" % [size.x, size.y])
		_check(width >= minf(300.0, profile.safe_rect.size.x) - 0.001,
			"page keeps usable minimum at %dx%d" % [size.x, size.y])
		_check(UtilityScreenLayout.uses_stacked_rows(profile) == bool(item["portrait"]),
			"row composition matches orientation at %dx%d" % [size.x, size.y])
	var target := Button.new()
	UtilityScreenLayout.enforce_target(target)
	_check(target.custom_minimum_size.y >= UtilityScreenLayout.MIN_TOUCH_TARGET,
		"shared target floor is at least 44px")
	target.free()
	var wide := LayoutProfile.for_view_size(Vector2(1700, 900))
	var inset_compact := LayoutProfile.for_view_size(
		Vector2(1700, 900), Vector4(160, 70, 160, 70))
	_check(wide.view_class == LayoutProfile.ViewClass.LANDSCAPE_WIDE \
		and inset_compact.view_class == LayoutProfile.ViewClass.LANDSCAPE_COMPACT,
		"extreme safe insets downgrade wide landscape composition")
	var tablet := LayoutProfile.for_view_size(Vector2(1000, 1400))
	var inset_phone := LayoutProfile.for_view_size(
		Vector2(1000, 1400), Vector4(70, 20, 70, 20))
	_check(tablet.view_class == LayoutProfile.ViewClass.PORTRAIT_TABLET \
		and inset_phone.view_class == LayoutProfile.ViewClass.PORTRAIT_NARROW,
		"extreme safe insets downgrade portrait tablet composition")


func _check_live_rotation_contract() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(960, 540)
	add_child(viewport)
	var host := Control.new()
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	viewport.add_child(host)
	var compositions: Array[bool] = []
	var initial := UtilityScreenLayout.bind_view_class(host,
		func(profile: LayoutProfile) -> void:
			compositions.append(UtilityScreenLayout.uses_stacked_rows(profile)))
	_check(not UtilityScreenLayout.uses_stacked_rows(initial),
		"live reflow starts in landscape composition")
	viewport.size = Vector2i(540, 960)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(compositions.size() == 1 and compositions[0],
		"landscape-to-portrait rotation rebuilds stacked composition once")
	viewport.size = Vector2i(960, 540)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(compositions.size() == 2 and not compositions[1],
		"portrait-to-landscape rotation rebuilds split composition once")
	viewport.queue_free()
	await get_tree().process_frame


func _check_source_contract() -> void:
	for path: String in OWNED_SCRIPTS:
		_check(FileAccess.file_exists(path), "%s exists" % path.get_file())
		var file := FileAccess.open(path, FileAccess.READ)
		if file == null:
			continue
		var source := file.get_as_text()
		_check("UtilityScreenLayout" in source or "LayoutProfile" in source or "ExpeditionSubmenuShell" in source,
			"%s consumes shared utility contract" % path.get_file())
		if not path.ends_with("utility_screen_layout.gd"):
			_check("bind_view_class" in source or "size_changed.connect" in source,
				"%s rebuilds on live orientation class change" % path.get_file())
		for token: String in FORBIDDEN_RENDER_NODES:
			var executable := false
			for line: String in source.split("\n"):
				var trimmed := line.strip_edges()
				if not trimmed.begins_with("#") and token in trimmed:
					executable = true
					break
			_check(not executable, "%s has no executable %s" % [path.get_file(), token])
	var settings := FileAccess.get_file_as_string(
		"res://scripts/ui/settings_premium.gd")
	_check("canvas %d" not in settings and "3D %d%%" not in settings,
		"settings omits renderer diagnostics from player UI")
	var credits := FileAccess.get_file_as_string(
		"res://scripts/ui/credits_premium.gd")
	_check("OpenAI ImageGen" in credits and "Blender" in credits \
		and "_show_licenses" in credits \
		and "All art, audio and code are original" not in credits,
		"credits carries accurate authored/generated-art disclosure")


func _check_runtime_screens() -> void:
	var old_reduced := bool(SettingsManager.get_setting(
		"accessibility", "reduced_flashing"))
	SettingsManager.set_setting("accessibility", "reduced_flashing", true)
	for label: String in SCREEN_SCENES:
		var packed := load(String(SCREEN_SCENES[label])) as PackedScene
		_check(packed != null, "%s scene loads" % label)
		if packed == null:
			continue
		var viewport := SubViewport.new()
		viewport.size = Vector2i(1920, 1080)
		add_child(viewport)
		var screen := packed.instantiate()
		viewport.add_child(screen)
		await get_tree().process_frame
		await get_tree().process_frame
		_check(_count_backdrops(screen) == 1,
			"%s owns one authored backdrop" % label)
		_check(_find_first_kind(screen, &"scroll") != null,
			"%s owns scroll-safe content" % label)
		_check(_find_first_kind(screen, &"panel") != null,
			"%s owns expedition card hierarchy" % label)
		_check(_visible_fullscreen_passes(screen) <= 3,
			"%s uses <=3 visible full-screen passes" % label)
		_check(_first_short_button(screen) == null,
			"%s visible buttons meet 44px floor%s" % [label,
			"" if _first_short_button(screen) == null else \
				" (%s)" % _first_short_button(screen).name])
		_check(_screen_composition(screen, label) == "split",
			"%s starts with landscape-specific split composition" % label)
		viewport.size = Vector2i(540, 960)
		await get_tree().process_frame
		await get_tree().process_frame
		_check(_screen_composition(screen, label) == "stacked",
			"%s reflows live to portrait stacked composition" % label)
		_check(_count_backdrops(screen) == 1,
			"%s rotation does not duplicate backdrop" % label)
		_check(_first_short_button(screen) == null,
			"%s portrait reflow keeps 44px buttons%s" % [label, "" if _first_short_button(screen) == null else " (%s %.1fpx)" % [_first_short_button(screen).name,_first_short_button(screen).get_global_rect().size.y]])
		viewport.size = Vector2i(1920, 1080)
		await get_tree().process_frame
		await get_tree().process_frame
		_check(_screen_composition(screen, label) == "split",
			"%s reflows live back to landscape split composition" % label)
		viewport.queue_free()
		await get_tree().process_frame
		await get_tree().process_frame
	SettingsManager.set_setting("accessibility", "reduced_flashing", old_reduced)


func _check_runner_controls() -> void:
	var saved_mode := Game.mode
	Game.mode = Game.Mode.QUICK_RACE
	var saved_controls: Dictionary = SettingsManager.settings.get("controls", {}).duplicate(true)
	var saved_events: Dictionary = {}
	for action: String in SettingsManager.REMAPPABLE_ACTIONS:
		saved_events[action] = InputMap.action_get_events(action)
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1920, 1080)
	add_child(viewport)
	var controls = load(SCREEN_SCENES["controls"]).instantiate()
	viewport.add_child(controls)
	await get_tree().process_frame
	_check(controls.runner_context(), "runner-only MVP help ignores initial QUICK_RACE mode")
	var buttons: Dictionary = controls._binding_buttons
	_check(buttons.size() == 10 and buttons.has("steer_left/key") and buttons.has("pause/joy"),
		"runner shows exactly five keyboard and gamepad actions")
	_check(not buttons.has("shove/key") and not buttons.has("use_item/key") and not buttons.has("aim_back/key"),
		"runner binding rows exclude race-only actions")
	var copy := _all_label_text(controls)
	_check("CHANGE LANE LEFT" in copy and "CHANGE LANE RIGHT" in copy,
		"runner calls steering discrete lane changes")
	_check("Swipe left or right" in copy and "Swipe up" in copy and "Or tap to jump" in copy and "Swipe down" in copy,
		"runner touch field guide describes actual gestures")
	_check("JUMP button" not in copy and "screen halves" not in copy and "SHOVE button" not in copy,
		"runner touch field guide has no race pad instructions")
	_check("short timed slide" in copy and "A quick timed slide" in copy and "Hold to stay low" not in copy and "fall faster" in copy,
		"runner explains timed key/swipe slide and fast-fall")
	await get_tree().process_frame
	var slide_hint := controls.find_child("ActionHint_slide", true, false) as Label
	_check(slide_hint != null and slide_hint.is_visible_in_tree()
		and "short timed slide" in slide_hint.text and "In the air" in slide_hint.text
		and controls._scroll.get_global_rect().grow(1.0).encloses(slide_hint.get_global_rect())
		and slide_hint.get_visible_line_count() == slide_hint.get_line_count(),
		"timed-slide and fast-fall hint renders fully in visible binding rows")
	var key := InputEventKey.new()
	key.keycode = KEY_J
	key.pressed = true
	controls._begin_capture("jump", "key")
	controls._capture_started_at = 0
	controls._input(key)
	_check(controls._capturing_action.is_empty() and not controls._capture_overlay.visible,
		"runner rebind exits capture using existing input path")
	_check(buttons["jump/key"].tooltip_text == SettingsManager.describe_action_binding("jump", "key")
		and "J" in buttons["jump/key"].accessibility_name,
		"runner labels reflect rebound keyboard action")
	controls._begin_capture("steer_left", "key")
	_check(controls._capture_title.text == "Change Lane Left", "rebind overlay uses runner action name")
	controls._capture_started_at = 0
	controls._input(key)
	_check(controls._conflict_note.visible and "Change Lane Left" in controls._conflict_note.text
		and "Jump" in controls._conflict_note.text, "runner preserves duplicate-binding warning")
	controls._on_reset_pressed()
	_check(controls._reset_armed, "binding reset still requires its confirmation press")
	controls._on_reset_pressed()
	_check(not controls._reset_armed and buttons["jump/key"].tooltip_text == SettingsManager.describe_action_binding("jump", "key"),
		"confirmed reset refreshes runner binding labels")
	controls.free()
	for path: String in ["res://scripts/ui/settings_premium.gd", "res://scripts/ui/settings_menu.gd"]:
		var settings = load(path).new()
		viewport.add_child(settings)
		if path.ends_with("settings_premium.gd"):
			settings.restore_navigation_state({"category": "gameplay"})
		await get_tree().process_frame
		copy = _all_label_text(settings)
		_check("opening run" in copy.to_lower() and "swipes" in copy and "tap-to-jump" in copy,
			"%s explains runner guidance and touch enablement" % path.get_file())
		_check("steer sensitivity" not in copy.to_lower() and "slide: toggle" not in copy.to_lower()
			and "touch button" not in copy.to_lower() and "tilt steering" not in copy.to_lower(),
			"%s hides race-only settings" % path.get_file())
		settings.free()
	for action: String in saved_events:
		InputMap.action_erase_events(action)
		for event: InputEvent in saved_events[action]:
			InputMap.action_add_event(action, event)
	SettingsManager._binding_labels.clear()
	SettingsManager.settings["controls"] = saved_controls
	SettingsManager._save_settings()
	Game.mode = saved_mode
	viewport.queue_free()
	await get_tree().process_frame


func _all_label_text(node: Node) -> String:
	var result := (node as Label).text + "\n" if node is Label else ""
	for child: Node in node.get_children():
		result += _all_label_text(child)
	return result


func _check_pause_overlay() -> void:
	var restore_mode := process_mode
	process_mode = Node.PROCESS_MODE_ALWAYS
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1920, 1080)
	add_child(viewport)
	var menu := PauseMenu.new()
	viewport.add_child(menu)
	await get_tree().process_frame
	menu.toggle()
	await get_tree().process_frame
	await get_tree().process_frame
	_check(menu._panel != null and get_tree().paused,
		"pause overlay opens over frozen gameplay")
	_check(_find_named(menu, &"PauseExpeditionCard") != null,
		"pause owns expedition card")
	_check(_find_first_kind(menu, &"scroll") != null,
		"pause is short-screen scroll safe")
	_check(_visible_fullscreen_passes(menu) <= 3,
		"pause uses <=3 visible full-screen passes")
	_check(_first_short_button(menu) == null,
		"pause visible buttons meet 44px floor")
	viewport.size = Vector2i(540, 960)
	await get_tree().process_frame
	await get_tree().process_frame
	var portrait_profile := menu.get("_profile") as LayoutProfile
	_check(portrait_profile != null and portrait_profile.is_portrait(),
		"pause rebuilds live into portrait composition")
	_check(_find_named(menu, &"PauseExpeditionCard") != null,
		"pause rotation preserves expedition card")
	menu.toggle()
	await get_tree().process_frame
	viewport.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	process_mode = restore_mode


func _screen_composition(screen: Node, label: String) -> String:
	match label:
		"achievements":
			return "stacked" if bool(screen.get("_portrait_page")) else "split"
		"leaderboard", "settings":
			return "stacked" if bool(screen.get("_portrait")) else "split"
		"controls":
			var profile := screen.get("_profile") as LayoutProfile
			return "unknown" if profile == null else ("stacked" if profile.is_portrait() else "split")
		"credits":
			var journal := screen.find_child("CreditsJournal",true,false) as Control
			if journal == null: return "unknown"
			var view := screen.get_viewport().get_visible_rect().size
			return "stacked" if absf(journal.get_global_rect().get_center().x/view.x-0.5) < 0.10 else "split"
	return "unknown"

func _count_backdrops(node: Node) -> int:
	var count := 1 if node is TextureRect and node.name in ["ExpeditionMenuArt","SettingsCabin","ReferenceSceneArtwork"] and (node as TextureRect).texture != null else 0
	for child: Node in node.get_children(): count += _count_backdrops(child)
	return count


func _first_short_button(node: Node) -> BaseButton:
	if node is BaseButton:
		var button := node as BaseButton
		if button.is_visible_in_tree() and button.get_global_rect().size.y + 0.5 \
				< UtilityScreenLayout.MIN_TOUCH_TARGET:
			return button
	for child: Node in node.get_children():
		var found := _first_short_button(child)
		if found != null:
			return found
	return null


func _visible_fullscreen_passes(node: Node) -> int:
	var count := 0
	if node is FrontEndBackdrop and (node as CanvasItem).is_visible_in_tree():
		count += 1
	elif (node is ColorRect or node is TextureRect) and (node as Control).is_visible_in_tree():
		var rect := node as Control
		var view := rect.get_viewport().get_visible_rect().size
		if rect.size.x >= view.x * 0.95 and rect.size.y >= view.y * 0.95:
			count += 1
	for child: Node in node.get_children():
		count += _visible_fullscreen_passes(child)
	return count


func _count_type(node: Node, class_text: String) -> int:
	var count := 1 if (node.get_class() == class_text \
		or (class_text == "FrontEndBackdrop" and node is FrontEndBackdrop)) else 0
	for child: Node in node.get_children():
		count += _count_type(child, class_text)
	return count


func _find_first_kind(node: Node, kind: StringName) -> Node:
	if (kind == &"scroll" and node is ScrollContainer) \
			or (kind == &"panel" and node is PanelContainer):
		return node
	for child: Node in node.get_children():
		var found := _find_first_kind(child, kind)
		if found != null:
			return found
	return null


func _find_named(node: Node, wanted: StringName) -> Node:
	if node.name == wanted:
		return node
	for child: Node in node.get_children():
		var found := _find_named(child, wanted)
		if found != null:
			return found
	return null


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if condition:
		print("[utility-frontend] PASS %s" % message)
	else:
		_failures += 1
		print("[utility-frontend] FAIL %s" % message)


func _check_phone_utility_readability() -> void:
	var old_touch := GameConfig.force_touch
	var old_insets := LayoutProfile.forced_insets
	GameConfig.force_touch = true
	for shape: Vector2i in [Vector2i(360,780), Vector2i(430,932), Vector2i(800,1733)]:
		var viewport := SubViewport.new()
		viewport.size = shape
		viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		add_child(viewport)
		var phone_unit := float(shape.x) / 360.0
		var output_scale := 1.0 / phone_unit
		LayoutProfile.forced_insets = Vector4.ONE * 12.0 * phone_unit
		var bounds := Rect2(Vector2.ZERO, Vector2(shape))
		var name_prompt := preload("res://scripts/ui/account_name_prompt.gd").new()
		viewport.add_child(name_prompt)
		for frame in 6: await get_tree().process_frame
		var name_card := name_prompt.find_child("AccountNamePanel", true, false) as Control
		_check(bounds.encloses(name_card.get_global_rect()), "name form stays on normal phone: %s" % shape)
		for entry: Array in [["NameDescription",18.0],["NameStatus",16.0]]:
			var label := name_prompt.find_child(entry[0],true,false) as Label
			_check(label.get_theme_font_size("font_size") * output_scale >= entry[1]
				and name_card.get_global_rect().encloses(label.get_global_rect())
				and label.get_visible_line_count() == label.get_line_count(), "name helper fully readable: %s/%s" % [shape,entry[0]])
		for id: String in ["PlayerNameInput","SavePlayerName","CancelPlayerName"]:
			var action := name_prompt.find_child(id,true,false) as Control
			_check(action.size.y * output_scale >= 47.9, "name field/action finger target: %s/%s" % [shape,id])
		var name_status := name_prompt.find_child("NameStatus",true,false) as Label
		_check(name_status.get_theme_font("font") == ExpeditionMenuStyle.display_font()
			and name_status.get_theme_color("font_color") == Color("126d9d"), "name validation uses approved blue caption")
		name_prompt.queue_free()
		await get_tree().process_frame
		var save_prompt := preload("res://scripts/ui/save_progress_prompt.gd").new()
		viewport.add_child(save_prompt)
		for frame in 6: await get_tree().process_frame
		var save_card := save_prompt.find_child("SaveProgressPanel",true,false) as Control
		_check(bounds.encloses(save_card.get_global_rect()), "save reminder stays on normal phone: %s" % shape)
		var previous_end := save_card.global_position.y
		for entry: Array in [["SaveProgressTitle",28.0],["SaveProgressDescription",18.0],["SaveProgressNotice",16.0],["SaveProgressSignIn",24.0],["SaveProgressDismiss",22.0]]:
			var control := save_prompt.find_child(entry[0],true,false) as Control
			_check(control.get_theme_font_size("font_size") * output_scale >= entry[1]
				and save_card.get_global_rect().encloses(control.get_global_rect())
				and control.global_position.y >= previous_end, "save reminder roles fit without overlap: %s/%s" % [shape,entry[0]])
			previous_end = control.get_global_rect().end.y
		var notice := save_prompt.find_child("SaveProgressNotice",true,false) as Label
		_check(notice.get_theme_font("font") == ExpeditionMenuStyle.display_font()
			and notice.get_theme_color("font_color") == Color("126d9d"), "save warning uses approved blue caption")
		save_prompt.queue_free()
		await get_tree().process_frame
		var feedback := preload("res://scripts/ui/feedback_form.gd").new()
		feedback.open(viewport)
		for frame in 6: await get_tree().process_frame
		for id: String in ["FeedbackMessage","FeedbackEmail"]:
			var field := feedback.find_child(id,true,false) as Control
			_check(field.get_theme_font_size("font_size") * output_scale >= 18.0,
				"feedback input readable atphone output: %s/%s" % [shape,id])
		var disclosure := feedback.find_child("FeedbackStatus",true,false) as Label
		_check(disclosure.get_theme_font("font") == ExpeditionMenuStyle.display_font()
			and disclosure.get_theme_color("font_color") == Color("126d9d"), "feedback disclosure uses approved blue caption")
		_check(disclosure.get_theme_font_size("font_size") * output_scale >= 16.0
			and "game version and platform" in disclosure.text
			and disclosure.get_visible_line_count() == disclosure.get_line_count(), "feedback keeps readable complete metadata disclosure: %s" % shape)
		feedback.queue_free()
		await get_tree().process_frame
		var credits := preload("res://scripts/ui/credits_premium.gd").new()
		viewport.add_child(credits)
		for frame in 6: await get_tree().process_frame
		for section: Control in credits.find_children("CreditsSection_*", "VBoxContainer", true, false):
			var body := section.get_child(section.get_child_count()-1) as Label
			_check(body.get_theme_color("font_color") == ExpeditionMenuStyle.INK, "credits body uses readable navy ink")
			_check(body.get_theme_font_size("font_size") * output_scale >= 18.0
				and body.get_visible_line_count() == body.get_line_count(), "credits real copy readable without truncation: %s/%s" % [shape,section.name])
		viewport.queue_free()
		await get_tree().process_frame
	LayoutProfile.forced_insets = old_insets
	GameConfig.force_touch = old_touch
