extends Node
## Page controls use real settings/save state in an isolated test user directory.
## No sign-in, account deletion request, browser action, or HTTP call is exercised.

class SettingsFixture:
	extends "res://scripts/ui/settings_premium.gd"
	var analytics_available := true
	var attribution_fixture: Node
	func _mobile_attribution() -> Node:
		return attribution_fixture if attribution_fixture != null else super._mobile_attribution()
	func _platform_review_url() -> String:
		return GameConfig.IOS_REVIEW_URL
	func _analytics_available() -> bool:
		return analytics_available
	func _ready() -> void:
		_build()

class AccountFixture:
	extends "res://scripts/ui/main_menu_premium.gd"
	func _ready() -> void:
		_profile = LayoutProfile.for_viewport(get_viewport())
		_open_account_reference_overlay()

class HomeBackFixture:
	extends "res://scripts/ui/main_menu_premium.gd"
	func _ready() -> void: pass

class AttributionFixture:
	extends Node
	signal state_changed
	var ios := false
	var audience := "unknown"
	var choice := "undecided"
	var status := "needs_eligibility"
	var dialog_available := true
	var can_save := true
	var presentations := 0
	var enable_calls := 0
	var title := ""
	var message := ""
	var buttons := PackedStringArray()
	var selected := Callable()
	func present_measurement_dialog(dialog_title: String, body: String, actions: PackedStringArray, callback: Callable) -> bool:
		presentations += 1
		if not dialog_available:
			return false
		title = dialog_title
		message = body
		buttons = actions.duplicate()
		selected = callback
		return true
	func is_available() -> bool: return true
	func uses_ios_tracking_permission() -> bool: return ios
	func get_audience_eligibility() -> String: return audience
	func get_consent() -> String: return choice
	func get_status() -> String: return status
	func enable_for_adult() -> bool:
		enable_calls += 1
		if audience == "ineligible" or not can_save: return false
		audience = "eligible"
		return set_consent(true)
	func set_consent(allowed: bool) -> bool:
		if allowed and audience != "eligible": return false
		choice = "allowed" if allowed else "declined"
		status = ("waiting_for_ios" if ios else "enabled") if allowed else "declined"
		state_changed.emit()
		return true

var _checks := 0
var _failures := 0


func _ready() -> void:
	await _check_install_measurement()
	var settings_script := preload("res://scripts/ui/settings_premium.gd")
	_check(settings_script.privacy_policy_url(true) == "https://waddlewars.io/oauth-privacy.html", "Web Account links to browser policy")
	_check(settings_script.privacy_policy_url(false) == GameConfig.NATIVE_PRIVACY_URL, "Native Account retains native policy")
	_check(settings_script.review_url(true, false) == GameConfig.IOS_REVIEW_URL, "iOS Account opens App Store review destination")
	_check(settings_script.review_url(false, true) == GameConfig.ANDROID_REVIEW_URL, "Android Account opens Play listing")
	_check(settings_script.review_url(false, false).is_empty(), "Browser Account has no native review request")
	var actual_settings := preload("res://scenes/menus/settings.tscn").instantiate()
	_check(actual_settings.get_script() == preload("res://scripts/ui/settings_premium.gd"), "production settings scene uses tested premium implementation")
	actual_settings.free()
	LeaderboardClient.force_available = true
	LeaderboardClient.set_process(false)
	var saved := SaveManager.data.duplicate(true)
	for dimensions: Vector2i in [Vector2i(941, 1672), Vector2i(1672, 941), Vector2i(800, 1422), Vector2i(1920, 1080), Vector2i(1920, 1238)]:
		await _check_pages(dimensions)
	SaveManager.data = saved
	for player: AudioStreamPlayer in AudioManager._sfx_pool:
		player.stop()
		player.stream = null
	await get_tree().create_timer(0.25).timeout
	print("[settings-account-reference] DONE: %d/%d passed" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures else 0)


func _check_install_measurement() -> void:
	var prompt := preload("res://scripts/ui/settings_install_attribution.gd")
	var previous: Variant = SettingsManager.get_setting("online", prompt.OFFER_SHOWN)
	for ios: bool in [false, true]:
		var service := AttributionFixture.new()
		service.ios = ios
		var page := SettingsFixture.new()
		page._active = "online"
		page.attribution_fixture = service
		page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(page)
		var manage := page.find_child("InstallMeasurementAction", true, false) as Button
		SettingsManager.set_setting("online", prompt.OFFER_SHOWN, false)
		service.choice = "declined"
		prompt.offer_once(page, service)
		_check(service.presentations == 0 and not page.has_node("InstallMeasurementChoice"), "first launch honors a prior opt-out")
		service.choice = "undecided"
		service.dialog_available = false
		prompt.offer_once(page, service)
		await _settle()
		_check(service.choice == "undecided" and service.enable_calls == 0 and not page.has_node("InstallMeasurementChoice"), "native presentation failure keeps sharing off and releases the page")
		_check(SettingsManager.get_setting("online", prompt.OFFER_SHOWN) != true, "failed presentation does not consume the launch opportunity")
		service.dialog_available = true
		prompt.offer_once(page, service)
		await _settle()
		var first := service.selected
		_check(first.is_valid() and page.has_node("InstallMeasurementChoice"), "first launch presents a native decision with a live controller")
		if not first.is_valid():
			page.free()
			service.free()
			continue
		_check(SettingsManager.get_setting("online", prompt.OFFER_SHOWN) == true, "a successful native presentation records that the offer was shown")
		var first_title := service.title
		var first_body := service.message
		var first_buttons := service.buttons.duplicate()
		var described_data := "device IDs and game opens" if ios else "device IDs, game opens and Google Play referrals"
		_check(first_title == "Share ad analytics?" and first_body == "Our analytics partner uses %s to measure installs from ads." % described_data, "the OS prompt describes the platform’s actual ad-measurement data")
		_check(not first_body.is_empty() and not first_body.contains("Tenjin") and not first_body.contains("OpenAI"), "the first native screen has a short explanation without partner names")
		var affirmative := "I’m 18+ · Continue" if ios else "I’m 18+ · Share"
		_check(first_buttons == PackedStringArray(["Skip", affirmative]), "the only native actions are Skip and the explicit adult choice")
		var count := service.presentations
		prompt.offer_once(page, service)
		prompt.show_choice(page, service)
		page._back()
		await _settle()
		_check(service.presentations == count and page.has_node("InstallMeasurementChoice") and service.choice == "undecided", "duplicate entry and Settings Back leave the native dialog in control")
		first.call(0)
		if first.is_valid():
			first.call(1)
		await _settle()
		_check(service.choice == "declined" and service.enable_calls == 0 and service.audience == "unknown" and not page.has_node("InstallMeasurementChoice"), "Skip and a duplicate callback preserve opt-out without claiming an age")
		var privacy_toggle := page.find_child("SettingsPrivacyToggle", true, false) as Button
		privacy_toggle.button_pressed = true
		var disclosure := page.find_child("AdMeasurementDisclosure", true, false) as Control
		var copy := ""
		if disclosure != null:
			for label in disclosure.find_children("*", "Label", true, false):
				copy += label.text
		_check(disclosure != null and disclosure.is_visible_in_tree() and copy.contains("Tenjin") and copy.contains("OpenAI"), "Account privacy opens the partner disclosure without another native prompt")
		_check(copy.contains("device IDs") and copy.contains("when you open the game, even if you didn’t click an ad") and copy.contains("when a ChatGPT ad led to an install"), "Account distinguishes ordinary app opens from ad-attributed installs")
		_check(copy.contains("Google Play") == (not ios) and service.choice == "declined" and service.enable_calls == 0, "reading platform-specific referral information changes no consent")
		count = service.presentations
		prompt.offer_once(page, service)
		_check(service.presentations == count, "the launch offer is not repeated after Skip")
		manage.pressed.emit()
		await _settle()
		_check(page.has_node("InstallMeasurementChoice") and service.presentations == count + 1, "Account can reopen an explicitly skipped choice")
		var account_choice := service.selected
		account_choice.call(1)
		if account_choice.is_valid():
			account_choice.call(1)
		await _settle()
		_check(service.audience == "eligible" and service.choice == "allowed" and service.enable_calls == 1 and not page.has_node("InstallMeasurementChoice"), "only one affirmative callback can enable measurement")
		_check(service.status == ("waiting_for_ios" if ios else "enabled"), "iOS still needs tracking permission after the adult choice")
		manage.pressed.emit()
		_check(service.choice == "declined", "Account can turn sharing off")
		service.audience = "ineligible"
		service.choice = "undecided"
		service.state_changed.emit()
		SettingsManager.set_setting("online", prompt.OFFER_SHOWN, false)
		count = service.presentations
		prompt.offer_once(page, service)
		prompt.show_choice(page, service)
		_check(not manage.visible and service.presentations == count and not page.has_node("InstallMeasurementChoice"), "known underage players receive no measurement offer from Home or Account")
		service.audience = "eligible"
		prompt.offer_once(page, service)
		await _settle()
		_check(service.buttons == PackedStringArray(["Skip", "Continue" if ios else "Share"]), "known adults can decide without repeating their age")
		_check(service.choice == "undecided" and service.enable_calls == 1, "a stored adult answer never supplies consent on its own")
		service.selected.call(0)
		await _settle()
		var menu := HomeBackFixture.new()
		add_child(menu)
		prompt.show_choice(menu, service)
		await _settle()
		count = service.presentations
		menu._on_back()
		await _settle()
		_check(menu.has_node("InstallMeasurementChoice") and service.presentations == count and service.enable_calls == 1, "Home Back also defers to a displayed native choice")
		service.selected.call(0)
		await _settle()
		menu.free()
		service.audience = "unknown"
		service.choice = "undecided"
		for invalid in [-1, 2]:
			prompt.show_choice(page, service)
			service.selected.call(invalid)
			await _settle()
			_check(service.choice == "undecided" and service.audience == "unknown" and service.enable_calls == 1 and not page.has_node("InstallMeasurementChoice"), "unexpected index %s closes without making a choice" % invalid)
		service.can_save = false
		prompt.show_choice(page, service)
		var failed_choice := service.selected
		failed_choice.call(1)
		await _settle()
		failed_choice.call(1)
		_check(service.title == "Sharing is off" and service.buttons == PackedStringArray(["OK"]) and service.audience == "unknown" and service.choice == "undecided", "failed consent persistence leaves sharing off and reports the error")
		service.selected.call(0)
		await _settle()
		_check(not page.has_node("InstallMeasurementChoice") and service.enable_calls == 2, "acknowledging a failed save does not try to enable again")
		page.free()
		service.free()
	SettingsManager.set_setting("online", prompt.OFFER_SHOWN, previous)


func _check_pages(dimensions: Vector2i) -> void:
	GameConfig.force_touch = dimensions.y > dimensions.x
	LayoutProfile.forced_insets = Vector4.ONE * (24.0 if GameConfig.force_touch else 0.0)
	var viewport := SubViewport.new()
	viewport.size = dimensions
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(viewport)
	var settings := SettingsFixture.new()
	settings.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	viewport.add_child(settings)
	await _settle()
	_check(settings.find_child("ComfortHeroArtwork", true, false) != null, "comfort illustration mounted")
	var shake := settings.find_child("Settings_accessibility_camera_shake", true, false) as HBoxContainer
	_check(shake != null and shake.get_child_count() == 3, "three native camera choices")
	var low := shake.find_child("Choice_reduced", true, false) as Button
	low.button_pressed = true
	low.pressed.emit()
	_check(SettingsManager.get_setting("accessibility", "camera_shake") == "reduced", "camera choice writes existing setting key")
	var toggle := settings.find_child("Settings_accessibility_reduced_flashing", true, false) as Button
	var before := bool(SettingsManager.get_setting("accessibility", "reduced_flashing"))
	toggle.button_pressed = not before
	_check(bool(SettingsManager.get_setting("accessibility", "reduced_flashing")) != before, "native switch writes setting")
	for key: String in ["colorblind_cues", "audio_visual_cues", "pause_on_disconnect", "hud_scale", "ui_scale"]:
		_check(settings.find_child("Settings_accessibility_" + key, true, false) != null, "complete comfort setting available without a disclosure: " + key)
	var reset := settings.find_child("SettingsReset_accessibility", true, false) as Button
	reset.pressed.emit()
	_check(SettingsManager.get_setting("accessibility", "camera_shake") == "reduced", "reset first press only arms")
	reset.pressed.emit()
	_check(SettingsManager.get_setting("accessibility", "camera_shake") == SettingsManager.default_settings()["accessibility"]["camera_shake"], "second reset restores original section defaults")
	for id: String in ["gameplay", "audio", "online", "display"]:
		settings._active = id
		settings._rebuild()
		_check(settings.find_child("SettingsSection_%s" % id, true, false) != null, "category %s reachable" % id)
	settings._active = "online"
	settings._rebuild()
	await _settle()
	var review_action := settings.find_child("SettingsLeaveReview", true, false) as Button
	_check(review_action != null and review_action.text == "LEAVE A REVIEW", "native Account requests review")
	var review_scroll := settings.find_child("SettingsContentScroll", true, false) as ScrollContainer
	_check(review_scroll.is_ancestor_of(review_action), "review action remains in Account content")
	_check(review_action.size.x <= review_scroll.size.x + 1.0, "review action fits Account width")
	_check(review_action.get_parent().get_global_rect().grow(1.0).encloses(review_action.get_global_rect()), "review action stays inside link row")
	var privacy_toggle := settings.find_child("SettingsPrivacyToggle", true, false) as Button
	var privacy_details := settings.find_child("SettingsPrivacyDetails", true, false) as Control
	_check(not privacy_details.is_visible_in_tree(), "Account keeps detailed privacy controls collapsed on first view")
	privacy_toggle.button_pressed = true
	await _settle()
	_check(privacy_details.is_visible_in_tree(), "privacy details open from Account")
	var analytics := settings.find_child("RequiredAnalyticsNotice", true, false) as Label
	_check(settings.find_child("InstallMeasurementCard", true, false) == null, "unconfigured desktop does not offer mobile ad measurement")
	_check(analytics != null and "always on" in analytics.text and "random device ID" in analytics.text, "Account explicitly discloses required device analytics")
	_check(settings.find_child("Settings_online_analytics", true, false) == null, "Account has no analytics selector")
	var analytics_scroll := settings.find_child("SettingsContentScroll", true, false) as ScrollContainer
	_check(analytics_scroll.is_ancestor_of(analytics), "Required notice remains inside scrollable Account content")
	_check(analytics.size.x <= analytics_scroll.size.x, "Required analytics notice fits content width")
	settings.analytics_available = false
	settings._rebuild()
	_check(settings.find_child("SettingsAnalyticsCard", true, false) == null, "unavailable native analytics choice stays hidden")
	settings.analytics_available = true
	settings._rebuild()
	var deletion := settings._deletion
	deletion.open_confirmation()
	settings._rebuild()
	_check(settings._deletion == deletion and deletion.is_confirmation_open(), "rebuild preserves confirmation identity")
	settings._back()
	_check(not deletion.is_confirmation_open(), "back dismisses confirmation first")
	settings.free()
	var menu := AccountFixture.new()
	menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	viewport.add_child(menu)
	await _settle()
	for name: String in ["AccountExplorerPortrait", "AccountJournalStats", "AccountPrivacyCard", "OpenAccountDeletion", "AccountAuthAction", "AccountChangeName"]:
		_check(menu.find_child(name, true, false) != null, "account %s mounted" % name)
	var account_name := menu.find_child("AccountDisplayName", true, false) as Label
	_check_account_text(account_name, "display name")
	_check(account_name.text == LeaderboardClient.player_display_name(), "display name is current chosen handle")
	var name_glyph_width := account_name.get_theme_font("font").get_string_size(account_name.text, HORIZONTAL_ALIGNMENT_LEFT, -1, account_name.get_theme_font_size("font_size")).x
	_check(account_name.size.x >= name_glyph_width - 1.0, "default account name has room for actual glyphs")
	var account_scroll := menu.find_child("AccountReferenceScroll", true, false) as ScrollContainer
	_check(menu.find_child("AccountGuestFooter", true, false) == null, "removed guest footer stays absent")
	var metrics := menu.find_child("AccountMetricColumns", true, false) as HBoxContainer
	var cells: Array[Control] = []
	for child: Node in metrics.get_children():
		if child is VBoxContainer: cells.append(child)
	_check(cells.size() == 3, "three statistic columns")
	for cell: Control in cells:
		_check(absf(cell.size.x - cells[0].size.x) <= 2.0, "equal statistic widths " + cell.name)
		for item: Control in cell.get_children():
			_check(absf(item.get_global_rect().get_center().x - cell.get_global_rect().get_center().x) <= 1.0, "centered statistic " + item.name)
			_check(cell.get_global_rect().grow(1).encloses(item.get_global_rect()), "statistic stays in its column " + item.name)
			if item is Label:
				_check_account_text(item, cell.name + "/" + item.name)
				var glyph_width := item.get_theme_font("font").get_string_size(item.text, HORIZONTAL_ALIGNMENT_LEFT, -1, item.get_theme_font_size("font_size")).x
				_check(glyph_width <= item.size.x + 1, "complete statistic caption/value " + item.text)
	var before_name := LeaderboardClient.player_display_name()
	var name_action := menu.find_child("AccountChangeName", true, false) as Button
	_check(name_action.disabled and name_action.text == "GENERATED NAME" and name_action.tooltip_text.contains("Sign in"), "guest name action honestly describes generated identity")
	menu._show_name_prompt()
	_check(menu._name_prompt == null, "programmatic guest editor open refused")
	var guest_prompt := preload("res://scripts/ui/account_name_prompt.gd").new()
	viewport.add_child(guest_prompt)
	await _settle()
	var guest_saved: Array[bool] = []
	guest_prompt.name_saved.connect(func() -> void: guest_saved.append(true))
	guest_prompt._edit.text = "Ignored Guest Alias"
	guest_prompt._submit()
	_check(guest_saved.is_empty() and guest_prompt._save.disabled and not guest_prompt._edit.editable and guest_prompt._error.text.contains("generated automatically"), "shared prompt refuses guest submission without false success")
	_check(LeaderboardClient.player_display_name() == before_name, "guest refusal preserves generated identity")
	guest_prompt.free()
	LeaderboardClient.signed_in = true
	LeaderboardClient._auth_owner_id = "fixture-name-editor"
	menu._refresh_account_copy()
	_check(not name_action.disabled and name_action.text == "CHANGE NAME", "signed-in name action retained")
	before_name = LeaderboardClient.player_display_name()
	(menu.find_child("AccountChangeName", true, false) as Button).pressed.emit()
	await _settle()
	var prompt := menu._name_prompt
	_check(is_instance_valid(prompt), "account opens name editor")
	var edit := prompt.find_child("PlayerNameInput", true, false) as LineEdit
	var save := prompt.find_child("SavePlayerName", true, false) as Button
	_check(edit.max_length == 20 and edit.text == before_name, "name editor starts from chosen handle")
	_check(edit.virtual_keyboard_enabled and edit.virtual_keyboard_type == LineEdit.KEYBOARD_TYPE_DEFAULT,
		"name field requests standard touchscreen keyboard")
	edit.text = "!"
	save.pressed.emit()
	_check(not prompt._busy and LeaderboardClient.player_display_name() == before_name, "invalid name cannot mutate profile")
	var prompt_panel := prompt.find_child("AccountNamePanel", true, false) as PanelContainer
	_check(Rect2(Vector2.ZERO, Vector2(dimensions)).grow(1).encloses(prompt_panel.get_global_rect()), "name modal fits viewport")
	for id: String in ["PlayerNameInput", "SavePlayerName", "CancelPlayerName", "NameDescription", "NameStatus"]:
		var control := prompt.find_child(id, true, false) as Control
		_check(prompt_panel.get_global_rect().grow(1).encloses(control.get_global_rect()), "name field enclosed " + id)
	menu._on_back()
	await _settle()
	_check(menu._name_prompt == null and menu._premium_overlay != null, "back dismisses editor without leaving account")
	_check(LeaderboardClient.player_display_name() == before_name, "cancel leaves name unchanged")
	LeaderboardClient.signed_in = false
	LeaderboardClient._auth_owner_id = ""
	menu._refresh_account_copy()
	_check(name_action.disabled and name_action.text == "GENERATED NAME", "signout restores generated-name action")
	if dimensions.x < dimensions.y:
		var journal := menu.find_child("AccountJournalStats",true,false) as PanelContainer
		for cell: Node in journal.get_child(0).get_children():
			if cell is VBoxContainer:
				var value := cell.get_child(2) as Label
				_check(journal.get_global_rect().end.y - value.get_global_rect().end.y >= 49 * menu._account_scale(), "phone journal values clear illustrated binding")
	if dimensions.x > dimensions.y:
		var scroll := menu.find_child("AccountReferenceScroll",true,false) as ScrollContainer
		var safe := Rect2(Vector2.ZERO, Vector2(dimensions))
		_check(absf(scroll.position.x - safe.position.x - safe.size.x * 0.50) < 1.0 \
			and absf(scroll.size.x - safe.size.x * 0.44) < 1.0,"desktop account column preserves reference right inset")
		var journal := menu.find_child("AccountJournalStats",true,false) as PanelContainer
		var account_scale: float = menu._account_scale()
		_check(journal.size.y >= 275 * account_scale,"desktop journal has room for enlarged metrics")
		for cell: Node in journal.get_child(0).get_children():
			if cell is VBoxContainer:
				var value := cell.get_child(2) as Label
				_check(value.get_theme_font_size("font_size") == roundi(40 * account_scale) \
					and journal.get_global_rect().end.y - value.get_global_rect().end.y >= 40 * account_scale,"desktop journal value stays above illustrated leather binding")
		_check((menu.find_child("AccountAuthAction",true,false) as Button).find_child("IllustratedAction",true,false) != null,"desktop guest action has centered person icon and label")
	var account_deletion := menu.find_child("AccountPrivacyDeletion", true, false) as AccountDeletionPanel
	account_deletion.open_confirmation()
	var back := menu.find_child("OverlayBack", true, false) as Button
	back.pressed.emit()
	_check(menu._premium_overlay != null and not account_deletion.is_confirmation_open(), "account Back keeps page when dismissing deletion confirmation")
	menu.free()
	viewport.queue_free()
	await _settle()


func _settle() -> void:
	for index: int in 4:
		await get_tree().process_frame


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
	print("[settings-account-reference] %s %s" % ["PASS" if ok else "FAIL", label])


func _check_account_text(label: Label, role: String) -> void:
	_check(label != null and not label.text.strip_edges().is_empty(), "nonempty account text " + role)
	if label == null: return
	_check(label.is_visible_in_tree() and label.modulate.a > 0.99 and label.self_modulate.a > 0.99, "visible account text " + role)
	var line_height := label.get_theme_font("font").get_height(label.get_theme_font_size("font_size"))
	_check(label.size.x > 24.0 and label.size.y >= floorf(line_height), "noncollapsed account text rect " + role)
	_check(label.custom_minimum_size.y >= floorf(line_height), "explicit account line height survives web shaping " + role)
	_check(label.autowrap_mode == TextServer.AUTOWRAP_OFF and label.text_overrun_behavior == TextServer.OVERRUN_TRIM_ELLIPSIS, "single-line account truncation " + role)
