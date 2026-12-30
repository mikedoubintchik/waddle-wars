extends Node
## Unit tests for Deliverable B: subtle first-run desktop keyboard control hints.


class GameFixture:
	extends RunnerGame

	func _ready() -> void:
		pass
	func _process(_delta: float) -> void:
		pass
	func _emit_lifecycle(_event_name: String, _fields: Dictionary = {}) -> void:
		pass


class MissionProbe:
	extends RunnerMissions

	func begin_run() -> void:
		pass
	func note_jump() -> void:
		pass
	func note_slide() -> void:
		pass
	func note_lane_change() -> void:
		pass


var _passes: int = 0
var _failures: int = 0


func _ready() -> void:
	var saved_data := SaveManager.data.duplicate(true)
	var saved_settings := SettingsManager.settings.duplicate(true)
	var saved_mode := RunnerGame.force_desktop_key_hint_mode
	var saved_session := RunnerGame._desktop_key_hint_session_done
	_test_gating_matrix()
	await _test_hud_pill_and_layout()
	await _test_game_dismissal_and_timeout()
	RunnerGame.force_desktop_key_hint_mode = saved_mode
	RunnerGame._desktop_key_hint_session_done = saved_session
	SaveManager.data = saved_data
	SettingsManager.settings = saved_settings
	await get_tree().process_frame
	print("[desktop_key_hint] DONE: %d passed, %d failed" % [_passes, _failures])
	get_tree().quit(1 if _failures > 0 else 0)


func _test_gating_matrix() -> void:
	var desktop := Vector2(1280, 720)
	var phone_portrait := Vector2(390, 844)
	var narrow_land := Vector2(640, 360)
	_check("web_desktop_shows",
		RunnerGame.should_show_desktop_key_hint(true, false, desktop, false, false, false, false))
	_check("native_desktop_hidden_by_default",
		not RunnerGame.should_show_desktop_key_hint(false, false, desktop, false, false, false, false))
	_check("touch_device_hidden",
		not RunnerGame.should_show_desktop_key_hint(true, true, desktop, false, false, false, false))
	_check("touch_event_seen_hidden",
		not RunnerGame.should_show_desktop_key_hint(true, false, desktop, false, false, false, true))
	_check("portrait_hidden",
		not RunnerGame.should_show_desktop_key_hint(true, false, phone_portrait, false, false, false, false))
	_check("narrow_landscape_hidden",
		not RunnerGame.should_show_desktop_key_hint(true, false, narrow_land, false, false, false, false))
	_check("already_done_hidden",
		not RunnerGame.should_show_desktop_key_hint(true, false, desktop, true, false, false, false))
	_check("guidance_visible_hidden",
		not RunnerGame.should_show_desktop_key_hint(true, false, desktop, false, true, false, false))
	_check("guidance_skipped_hidden",
		not RunnerGame.should_show_desktop_key_hint(true, false, desktop, false, false, true, false))
	_check("force_off_hidden",
		not RunnerGame.should_show_desktop_key_hint(true, false, desktop, false, false, false, false, 0))
	_check("force_on_shows_on_desktop",
		RunnerGame.should_show_desktop_key_hint(false, false, desktop, false, false, false, false, 1))


func _test_hud_pill_and_layout() -> void:
	for shape: Vector2i in [Vector2i(1280, 720), Vector2i(1920, 1080)]:
		var viewport := SubViewport.new()
		viewport.size = shape
		viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		add_child(viewport)
		var hud := RunnerHUD.new()
		viewport.add_child(hud)
		hud.setup()
		var pill := hud._key_hint_pill
		_check("pill_exists_%dx%d" % [shape.x, shape.y], pill != null)
		_check("pill_initially_hidden_%dx%d" % [shape.x, shape.y], not pill.visible)
		_check("pill_ignores_pointer_%dx%d" % [shape.x, shape.y], _all_ignore_input(pill))
		hud._reduced = true
		hud.set_desktop_key_hint_visible(true, false)
		await get_tree().process_frame
		_check("pill_visible_when_shown_%dx%d" % [shape.x, shape.y], pill.visible and pill.modulate.a > 0.9)
		_check("default_hint_copy_%dx%d" % [shape.x, shape.y],
			hud.get_desktop_key_hint_text() == "A / D or ← / → to switch lanes · Space or ↑ to jump")
		var safe := LayoutProfile.for_view_size(Vector2(shape)).safe_rect
		var pill_rect := pill.get_global_rect()
		var gauge_rect := hud._gauge_holder.get_global_rect()
		_check("pill_inside_safe_rect_%dx%d" % [shape.x, shape.y], safe.encloses(pill_rect), str(pill_rect))
		_check("pill_above_gauge_%dx%d" % [shape.x, shape.y],
			pill_rect.end.y <= gauge_rect.position.y + 1.0,
			"pill=" + str(pill_rect) + " gauge=" + str(gauge_rect))
		hud.set_desktop_key_hint_visible(false, false)
		_check("pill_hidden_when_dismissed_%dx%d" % [shape.x, shape.y], not pill.visible)
		viewport.queue_free()
		await get_tree().process_frame
	# Verify live rebind updates text away from hardcoded defaults.
	var original_events := InputMap.action_get_events("jump")
	var original_controls: Dictionary = SettingsManager.settings.get("controls", {}).duplicate(true)
	var rebound := InputEventKey.new()
	rebound.physical_keycode = KEY_K
	SettingsManager.rebind_action("jump", rebound)
	var rebound_text := RunnerHUD.desktop_key_hint_text()
	_check("rebound_hint_uses_live_binding", rebound_text.contains("K") and rebound_text.contains("to jump"), rebound_text)
	InputMap.action_erase_events("jump")
	for event: InputEvent in original_events:
		InputMap.action_add_event("jump", event)
	SettingsManager._binding_labels.clear()
	SettingsManager.settings["controls"] = original_controls


func _test_game_dismissal_and_timeout() -> void:
	SaveManager.data = SaveManager.default_save()
	RunnerGame.force_desktop_key_hint_mode = 1
	RunnerGame._desktop_key_hint_session_done = false
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(viewport)
	var game := GameFixture.new()
	game.daily_context = RunnerDailyChallenge.for_day("2026-12-29")
	game._layout = LayoutProfile.for_view_size(Vector2(1280, 720))
	viewport.add_child(game)
	game.player = RunnerPlayer.new()
	game.add_child(game.player)
	game.missions = MissionProbe.new()
	game.hud = RunnerHUD.new()
	game.hud._reduced = true
	game.add_child(game.hud)
	game.hud.setup()
	game._connect_player()
	# Run 1: lane only stays visible, then jump dismisses & marks session done.
	game._enter_running(false)
	_check("activates_on_daily_desktop_run", game._key_hint_active and game.hud._key_hint_pill.visible)
	game._on_player_lane_changed()
	_check("lane_alone_keeps_hint_active", game._key_hint_active)
	game._on_player_jumped()
	_check("lane_plus_jump_dismisses_and_marks_done",
		not game._key_hint_active and RunnerGame._desktop_key_hint_session_done)
	# Subsequent run stays suppressed after both actions used.
	game._enter_running(true)
	_check("suppressed_after_completion", not game._key_hint_active)
	# Fresh session: timeout after ~6 seconds dismisses without marking permanent done.
	RunnerGame._desktop_key_hint_session_done = false
	game._enter_running(true)
	_check("reactivates_fresh_session", game._key_hint_active)
	game._tick_desktop_key_hint(5.9)
	_check("active_before_6s_timeout", game._key_hint_active)
	game._tick_desktop_key_hint(0.2)
	_check("dismisses_at_6s_timeout",
		not game._key_hint_active and not RunnerGame._desktop_key_hint_session_done)
	# Fresh run: touch input dismisses immediately and suppresses re-show.
	game._enter_running(true)
	_check("reactivates_before_touch", game._key_hint_active)
	var touch := InputEventScreenTouch.new()
	touch.pressed = true
	game._input(touch)
	_check("touch_dismisses_immediately", not game._key_hint_active and game._key_hint_touch_seen)
	game._enter_running(true)
	_check("touch_seen_stays_suppressed", not game._key_hint_active)
	viewport.queue_free()
	await get_tree().process_frame


func _all_ignore_input(node: Node) -> bool:
	if node is Control and (node as Control).mouse_filter != Control.MOUSE_FILTER_IGNORE:
		return false
	for child: Node in node.get_children():
		if not _all_ignore_input(child):
			return false
	return true


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passes += 1
		print("[desktop_key_hint] PASS %s" % label)
	else:
		_failures += 1
		print("[desktop_key_hint] FAIL %s %s" % [label, detail])
