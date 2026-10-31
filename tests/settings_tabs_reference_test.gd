extends Node
## Live Settings controls, actual setting writes and responsive bounds; no network/UI.
class SettingsFixture:
	extends "res://scripts/ui/settings_premium.gd"
	func _ready() -> void:
		_build()

var _checks := 0
var _failures := 0

func _ready() -> void:
	LeaderboardClient.force_available = true
	LeaderboardClient.set_process(false)
	var saved := SettingsManager.settings.duplicate(true)
	for dimensions: Vector2i in [Vector2i(941, 1672), Vector2i(1672, 941), Vector2i(444, 792)]:
		await _check_shape(dimensions, Vector4.ONE * (24.0 if dimensions.x < dimensions.y else 0.0))
	await _check_shape(Vector2i(800,1422), Vector4.ONE * 24.0)
	await _check_shape(Vector2i(941,1672), Vector4.ONE * 64.0)
	# Final browser evidence uses800x1733 logical canvas at430/360 CSS output.
	await _check_shape(Vector2i(800,1733), Vector4(24,110,24,64))
	await _check_shape(Vector2i(430,932), Vector4(12,59,12,34))
	await _check_shape(Vector2i(360,780), Vector4(12,49,12,29))
	LayoutProfile.forced_insets = Vector4(-1,-1,-1,-1)
	SettingsManager.settings = saved
	for player: AudioStreamPlayer in [AudioManager._music_a, AudioManager._music_b] + AudioManager._sfx_pool:
		player.stop()
		player.stream = null
	await get_tree().create_timer(0.25).timeout
	print("[settings-tabs-reference] DONE: %d/%d passed" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures else 0)

func _check_shape(dimensions: Vector2i, insets: Vector4) -> void:
	GameConfig.force_touch = dimensions.x < dimensions.y
	LayoutProfile.forced_insets = insets
	var viewport := SubViewport.new()
	viewport.size = dimensions
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(viewport)
	var page := SettingsFixture.new()
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	viewport.add_child(page)
	await _settle()
	for category: String in ["accessibility", "audio", "display", "gameplay", "online"]:
		page._active = category
		page._rebuild()
		await _settle()
		var scroll := page.find_child("SettingsContentScroll", true, false) as ScrollContainer
		var card := page.find_child("SettingsReferenceCard", true, false) as Control
		_check(Rect2(Vector2.ZERO, Vector2(dimensions)).grow(1).encloses(card.get_global_rect()), "%s card within %s" % [category, dimensions])
		_check((page.find_child("SettingsCategoryHeroArtwork", true, false) != null) == (category not in ["online", "accessibility"]), "%s reference header illustration contract" % category)
		if dimensions.x < dimensions.y:
			_check(absf(card.size.x - dimensions.x * 0.96) < 1 and absf(card.position.y - dimensions.y * 0.285) < 1, "%s portrait painted card follows full-viewport reference" % category)
			_check(scroll.global_position.x >= insets.x - 1 and scroll.get_global_rect().end.x <= dimensions.x - insets.z + 1, "%s interactive content respects actual safe insets" % category)
			var footer := page.find_child("SettingsFixedFooter",true,false) as Control
			_check(footer.get_global_rect().end.y <= dimensions.y - insets.w + 1, "%s footer clears actual bottom safe inset" % category)
		if category != "online":
			var reset := page.find_child("SettingsReset_" + category,true,false) as Button
			_check(reset.size.y >= page._s(90 if dimensions.x > dimensions.y else 110) - 1, "%s reset keeps full reference-height action" % category)
			var titles := page.find_children("SettingTitle", "Label", true, false)
			for title: Label in titles:
				_check(title.get_theme_color("font_shadow_color").a == 0.0, "%s row type stays crisp without inherited shadow" % category)
			if dimensions.x < dimensions.y and not titles.is_empty():
				_check(titles[0].global_position.x >= dimensions.x * 0.19, "%s reference icon-label gutter retained" % category)
		if category == "online":
			print("[settings-tabs-reference] Account geometry viewport=%s insets=%s card=%s scroll=%s panel_min=%s" % [dimensions, insets, card.get_global_rect(), scroll.get_global_rect(), card.get_combined_minimum_size()])
			if LeaderboardClient.test_access_ui_available():
				var access := page.find_child("SettingsTestAccess", true, false) as Control
				var access_action := page.find_child("SettingsTestAccessAction", true, false) as Button
				var access_form := page.find_child("SettingsTestAccessForm", true, false) as Control
				var access_code := page.find_child("SettingsTestAccessCode", true, false) as LineEdit
				_check(access != null and access_action != null and access_form != null and access_code != null,
					"native test access row present in Account settings")
				if access != null and access_action != null and access_form != null and access_code != null:
					_check(access.global_position.x >= scroll.global_position.x - 1
						and access.get_global_rect().end.x <= scroll.get_global_rect().end.x + 1,
						"test access row respects scroll horizontal bounds")
					_check(access_code.secret and access_code.max_length == 512
						and not access_form.visible and access_action.custom_minimum_size.y >= page._s(66) - 1,
						"tester code stays masked and input collapsed until requested")
			for account_card_name: String in ["SettingsAccountIdentity", "SettingsAccountName", "SettingsAccountPrivacy"]:
				var account_card := page.find_child(account_card_name, true, false) as Control
				if account_card == null:
					print("[settings-tabs-reference] Account geometry missing=%s" % account_card_name)
					continue
				var account_rect := account_card.get_global_rect()
				print("[settings-tabs-reference] Account geometry node=%s rect=%s actual_height=%.3f min_height=%.3f custom_min_height=%.3f overflow_bottom=%.3f" % [account_card_name, account_rect, account_card.size.y, account_card.get_combined_minimum_size().y, account_card.custom_minimum_size.y, account_rect.end.y - scroll.get_global_rect().end.y])

		var note := page.find_child("SettingsSaveNote", true, false) as Label
		_check(card.get_global_rect().encloses(note.get_global_rect()), "%s autosave note stays visible" % category)
		if dimensions.x < dimensions.y:
			var output_scale := 360.0 / float(dimensions.x)
			_check(note.get_theme_font_size("font_size") * output_scale >= 16.0,
				"%s phone autosave caption readable at360px output" % category)
			_check(note.get_theme_font("font") == ExpeditionMenuStyle.display_font()
				and note.get_theme_color("font_color") == Color("126d9d"),
				"%s phone autosave uses approved blue display caption" % category)
			for label: Label in page.find_children("SettingTitle", "Label", true, false):
				_check(label.get_theme_font_size("font_size") * output_scale >= 16.0
					and label.get_visible_line_count() == label.get_line_count(),
					"%s setting label retains readable16px full text" % category)
			for choice: Button in page.find_children("Choice_*", "Button", true, false):
				_check(choice.get_theme_font_size("font_size") * output_scale >= 14.0,
					"%s setting option retains readable14px text" % category)
			for helper: Label in page.find_children("SettingsHelper*", "Label", true, false):
				_check(helper.get_theme_font_size("font_size") * output_scale >= 18.0
					and helper.get_visible_line_count() == helper.get_line_count(),
					"%s phone control explanation uses full readable wrapped text" % category)

		if category == "accessibility":
			for key: String in ["camera_shake", "reduced_flashing", "high_contrast_pickups", "colorblind_cues", "audio_visual_cues", "pause_on_disconnect", "hud_scale", "ui_scale"]:
				var control := page.find_child("Settings_accessibility_" + key,true,false) as Control
				_check(control != null and scroll.get_global_rect().grow(1).encloses(control.get_global_rect()), "all eight Comfort controls visible: " + key)
				if key in ["hud_scale", "ui_scale"]:
					var readout := page.find_child("SettingsValue_accessibility_" + key, true, false) as Label
					var max_glyph_width := readout.get_theme_font("font").get_string_size("140%", HORIZONTAL_ALIGNMENT_LEFT, -1, readout.get_theme_font_size("font_size")).x
					_check(readout.get_line_count() == 1 and readout.text.ends_with("%")
						and readout.size.x >= max_glyph_width
						and scroll.get_global_rect().grow(1).encloses(readout.get_global_rect()),
						"Comfort percent stays whole and enclosed through maximum140%: " + key)
		elif category == "audio":
			for key: String in ["master_volume", "music_volume", "sfx_volume"]:
				var slider := page.find_child("Settings_audio_" + key, true, false) as HSlider
				var readout := page.find_child("SettingsValue_audio_" + key, true, false) as Label
				_check(scroll.get_global_rect().grow(1).encloses(slider.get_global_rect()), "sound slider fully visible: " + key)
				_check(slider.min_value == 0.0 and slider.max_value == 1.0 and slider.step == 0.05, "sound numeric domain preserved: " + key)
				slider.value = 0.35
				_check(is_equal_approx(float(SettingsManager.get_setting("audio", key)), 0.35) and readout.text == "35%", "percent presentation writes normalized value: " + key)
				_check(slider.get_theme_stylebox("grabber_area").bg_color == ExpeditionMenuStyle.CORAL and slider.has_theme_icon_override("grabber"), "coral rail and illustrated ivory thumb: " + key)
			for key: String in ["muted", "mute_unfocused"]:
				var toggle := page.find_child("Settings_audio_" + key, true, false) as Button
				_check(scroll.get_global_rect().grow(1).encloses(toggle.get_global_rect()), "sound switch fully visible: " + key)
				var before := bool(SettingsManager.get_setting("audio", key))
				toggle.button_pressed = not before
				_check(bool(SettingsManager.get_setting("audio", key)) == not before, "sound switch writes value: " + key)
			var reset := page.find_child("SettingsReset_audio", true, false) as Button
			reset.pressed.emit()
			_check(is_equal_approx(float(SettingsManager.get_setting("audio", "master_volume")), 0.35), "reset first press only arms")
			reset.pressed.emit()
			_check(is_equal_approx(float(SettingsManager.get_setting("audio", "master_volume")), 0.9), "second reset restores genuine sound defaults")
		elif category == "display":
			for key: String in ["quality_preset", "shadow_quality", "particle_quality", "msaa", "fps_limit"]:
				var choices := page.find_child("Settings_display_" + key, true, false) as HBoxContainer
				_check(choices != null and choices.get_child_count() == page.OPTIONS[key].size(), "all graphics options presented: " + key)
				_check(scroll.get_global_rect().grow(1).encloses(choices.get_global_rect()), "shared Web graphics choices fully visible: " + key)
				var selected := choices.get_child(0) as Button
				selected.button_pressed = true
				selected.pressed.emit()
				_check(SettingsManager.get_setting("display", key) == page.OPTIONS[key][0][0], "choice writes exact typed value: " + key)
			var toggle := page.find_child("Settings_display_vsync", true, false) as Button
			print("[settings-tabs-reference] graphics %s scroll=%s finalcard=%s" % [dimensions,scroll.get_global_rect(),(toggle.get_parent().get_parent() as Control).get_global_rect()])
			_check(scroll.get_global_rect().grow(1).encloses(toggle.get_global_rect()), "V-Sync fits shared six-row graphics view")
			_check(scroll.get_global_rect().grow(1).encloses((toggle.get_parent().get_parent() as Control).get_global_rect()), "complete V-Sync card stays above fixed footer")
		elif category == "gameplay":
			var runner := not GameConfig.RACE_VISIBLE_IN_MVP or Game.mode == Game.Mode.RUNNER
			var expected_keys := PackedStringArray([
				"tutorial_prompts", "vibration", "touch_controls", "gamepad_deadzone",
			])
			var race_keys := PackedStringArray([
				"steer_sensitivity", "slide_toggle_mode", "touch_scale", "touch_opacity",
			])
			if not runner:
				expected_keys.append_array(race_keys)
			for key: String in race_keys:
				_check((page.find_child("Settings_gameplay_" + key, true, false) != null) == (not runner),
					"race-only Controls setting visibility follows mode: " + key)
			for key: String in expected_keys:
				var control := page.find_child("Settings_gameplay_" + key, true, false) as Control
				_check(control != null, "real Controls setting retained: " + key)
				if control == null:
					continue
				if dimensions.x > dimensions.y:
					_check(scroll.get_global_rect().grow(1).encloses(control.get_global_rect()), "desktop Controls fits two-column first view: " + key)
					if key in ["touch_scale", "touch_opacity", "gamepad_deadzone"]:
						var caption := control.get_parent().get_node("SettingTitle") as Label
						_check(caption.get_line_count() == 1, "desktop Controls slider caption remains one line: " + key)
			for key: String in ["tilt_steering", "tilt_sensitivity", "tilt_invert"]:
				_check((page.find_child("Settings_gameplay_" + key, true, false) != null) == (not runner and TiltSteering.supported()),
					"tilt controls follow mode and genuine platform availability: " + key)
			if dimensions.x > dimensions.y:
				var bindings := page.find_child("SettingsBindingsAction", true, false) as Button
				_check(scroll.get_global_rect().grow(1).encloses(bindings.get_global_rect().grow(2)), "complete desktop bindings action has clearance above fixed footer")
		elif category == "online":
			_check(_text_contains(page, "support@waddlewars.io") and not _text_contains(page, "ninjaconsultingllc@gmail.com"), "Account shows designated support address")
			for element: String in ["SettingsAccountIdentity", "SettingsAccountName", "SettingsAccountPrivacy"]:
				var block := page.find_child(element, true, false) as Control
				_check(block != null and scroll.get_global_rect().grow(1).encloses(block.get_global_rect()), "Account reference card fully visible: " + element)
			var name_action := page.find_child("SettingsAccountDisplayName", true, false) as Button
			if dimensions.x < dimensions.y:
				var output_scale := 360.0 / float(dimensions.x)
				_check(name_action.get_theme_font_size("font_size") * output_scale >= 20.0
					and name_action.size.y * output_scale >= 48.0,
					"Account Change Name keeps20px action text and48px target")
				var caption := page.find_child("SettingsAccountNameCaption", true, false) as Label
				var word_width := caption.get_theme_font("font").get_string_size("LEADERBOARD", HORIZONTAL_ALIGNMENT_LEFT, -1, caption.get_theme_font_size("font_size")).x
				_check(caption.text == "LEADERBOARD\nNAME" and caption.accessibility_name == "LEADERBOARD NAME"
					and caption.get_line_count() == 2 and caption.size.x >= word_width
					and caption.get_global_rect().end.x <= name_action.global_position.x
					and scroll.get_global_rect().grow(1).encloses(caption.get_global_rect()),
					"Account name caption keeps whole words clear of Change Name action")
				var description := page.find_child("SettingsAccountAuthStatus", true, false) as Label
				_check(description.get_theme_color("font_color") == Color("09213f"),
					"Account auth body uses readable navy ink")
			_check(name_action != null and name_action.text == "CHANGE NAME"
				and scroll.get_global_rect().grow(1).encloses(name_action.get_global_rect()),
				"Account opens explicit enclosed Change Name action")
			if dimensions.x < dimensions.y:
				var chevrons := page.find_children("AccountLinkChevron", "TextureRect", true, false)
				_check(chevrons.size() == 2, "phone privacy and support keep navigation indicators")
				for chevron: TextureRect in chevrons:
					_check(chevron.size.y > 0 and (chevron.get_parent() as Control).get_global_rect().encloses(chevron.get_global_rect()), "phone navigation chevron has positive enclosed bounds")
			var deletion_title := page._deletion.get_node("DeletionReferenceRow/DeletionReferenceCopy").get_child(0) as Label
			_check(deletion_title.get_theme_font("font") == ExpeditionMenuStyle.display_font(), "Account deletion title uses shared heading face")
			if dimensions.x > dimensions.y:
				var footer := page.find_child("SettingsFixedFooter", true, false) as Control
				_check(footer.size.y >= page._s(70) - 1 and note.get_global_rect().end.y < card.get_global_rect().end.y - page._s(25), "desktop Account footer has readable bottom breathing room")
			var guest_name := LeaderboardClient.player_display_name()
			_check(name_action.disabled, "Guest generated name does not offer an ineffective rename")
			name_action.pressed.emit()
			await _settle()
			_check(page._name_prompt == null and LeaderboardClient.player_display_name() == guest_name,
				"Guest rename guard preserves generated public name")
			var deletion := page._deletion
			deletion.open_confirmation()
			page._rebuild()
			_check(page._deletion == deletion and deletion.is_confirmation_open(), "Account rebuild preserves live deletion confirmation")
			page._back()
			_check(not deletion.is_confirmation_open(), "Account Back closes confirmation first")
	page.free()
	viewport.free()
	GameConfig.force_touch = false
	await _settle()

func _text_contains(node: Node, text: String) -> bool:
	if node is Label and text in (node as Label).text:
		return true
	for child: Node in node.get_children():
		if _text_contains(child, text):
			return true
	return false

func _settle() -> void:
	for index: int in 5:
		await get_tree().process_frame

func _check(ok: bool, message: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
	print("[settings-tabs-reference] %s %s" % ["PASS" if ok else "FAIL", message])
