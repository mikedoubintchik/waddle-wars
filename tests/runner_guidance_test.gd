extends Node
## State/copy and real successful-action wiring. Run through run_tests.sh only;
## persistence checks deliberately use its isolated user directory.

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

	var jumps: int = 0
	var slides: int = 0
	var lanes: int = 0
	func begin_run() -> void:
		pass
	func note_jump() -> void:
		jumps += 1
	func note_slide() -> void:
		slides += 1
	func note_lane_change() -> void:
		lanes += 1


var _passes: int = 0
var _failures: int = 0


func _ready() -> void:
	var saved_data := SaveManager.data.duplicate(true)
	var settings := SettingsManager.settings.duplicate(true)
	var library := AudioManager._library
	var cache := AudioManager._one_shot_cache
	var missing := AudioManager._missing_reported
	AudioManager._library = {}
	AudioManager._one_shot_cache = {}
	AudioManager._missing_reported = {}
	SettingsManager.settings["gameplay"]["tutorial_prompts"] = true
	_test_helper_enrollment_and_copy()
	_test_successful_signals_and_gates()
	_test_skip_and_reload()
	_test_preference_and_live_bindings()
	SaveManager.data = saved_data
	SettingsManager.settings = settings
	AudioManager._library = library
	AudioManager._one_shot_cache = cache
	AudioManager._missing_reported = missing
	await get_tree().process_frame
	print("[runner_guidance] DONE: %d passed, %d failed" % [_passes, _failures])
	get_tree().quit(1 if _failures > 0 else 0)


func _test_helper_enrollment_and_copy() -> void:
	var guide := RunnerGuidance.new()
	_check("fresh_profile_starts_once", guide.begin({}) and guide.pending())
	_check("started_profile_does_not_restart", not guide.begin({"runner_guidance": guide.state.duplicate()}))
	var bindings := {"steer_left": "J", "steer_right": "L", "jump": "K", "slide": "H"}
	_check("keyboard_lane_uses_current_bindings", guide.model(false, bindings)["instruction"] == "Press J or L")
	_check("touch_lane_copy", guide.model(true, {})["instruction"] == "Swipe left or right")
	_check("later_actions_do_not_precomplete", not guide.observe(&"jumped") and not guide.observe(&"slid")
		and guide.state["step"] == 0)
	guide.observe(&"lane_changed")
	_check("keyboard_jump_uses_current_binding", guide.model(false, bindings)["instruction"] == "Press K to jump")
	_check("touch_jump_copy", guide.model(true, {})["instruction"] == "Swipe up"
		and guide.model(true, {})["detail"] == "Or tap to jump")
	_check("input_cues_follow_current_binding", guide.model(false, bindings)["input_cues"] == ["K"])
	_check("touch_cues_never_show_keyboard", guide.model(true, {})["input_kind"] == "touch"
		and guide.model(true, {})["input_cues"] == ["arrow:up"])
	guide.observe(&"jumped")
	_check("keyboard_slide_explains_press", guide.model(false, bindings)["instruction"] == "Press H to slide"
		and guide.model(false, bindings)["detail"] == "Short timed slide")
	_check("touch_slide_explains_swipe", guide.model(true, {})["instruction"] == "Swipe down"
		and guide.model(true, {})["detail"] == "Short timed slide")
	guide.observe(&"slid")
	_check("completion_is_terminal", not guide.pending() and not guide.observe(&"slid") and not guide.skip())
	_check("completion_feedback_is_optional", not guide.model(false, bindings)["visible"]
		and guide.model(false, bindings, guide.confirmation())["confirmed"] == "Slide confirmed")
	for profile: Dictionary in [
		{"stats": {"runner_distance_total": 1.0}},
		{"stats": {"runner_best_distance": 1.0}},
		{"runner_high_score": 1},
		{"runner_best_distance": 1.0},
	]:
		var returning := RunnerGuidance.new()
		_check("returning_profile_not_enrolled_%s" % str(profile), not returning.begin(profile) and not returning.pending())
	var interrupted := RunnerGuidance.new()
	_check("interrupted_profile_resumes_after_activity", not interrupted.begin({
		"runner_guidance": {"started": true, "step": 1, "skipped": false},
		"stats": {"runner_distance_total": 200.0},
	}) and interrupted.pending() and interrupted.state["step"] == 1)
	var race_only := RunnerGuidance.new()
	_check("race_tutorial_does_not_replace_runner_guidance", race_only.begin({"tutorial_complete": true}))


func _new_game() -> GameFixture:
	var game := GameFixture.new()
	add_child(game)
	game.player = RunnerPlayer.new()
	game.add_child(game.player)
	game.player.set_input_enabled(false)
	game.missions = MissionProbe.new()
	game._connect_player()
	return game


func _test_successful_signals_and_gates() -> void:
	SaveManager.data = SaveManager.default_save()
	var before := SaveManager.data.duplicate(true)
	var game := _new_game()
	var missions := game.missions as MissionProbe
	game.player.move_lane(1)
	game.player.jump()
	game.player.slide()
	_check("countdown_public_actions_blocked", game.player.lane == 1 and game.player.state == RunnerPlayer.State.RUN
		and missions.lanes == 0 and missions.jumps == 0 and missions.slides == 0)
	_check("countdown_has_no_guide", not game.guidance_model()["visible"])
	game._enter_running(false)
	var written: Dictionary = SaveManager._read_json(SaveManager.SAVE_PATH)
	_check("guide_started_durably_before_activity", written.get("runner_guidance", {}).get("started", false)
		and game.player.distance == 0.0 and game.elapsed == 0.0)
	_check("initial_guide_is_lane_one_of_three", game.guidance_model()["progress"] == "1/3")
	game.player.lane = 2
	game.player.move_lane(1)
	_check("edge_lane_noop_cannot_advance", game._guidance.state["step"] == 0 and missions.lanes == 0)
	game.player.jump()
	game.player.jump()
	_check("out_of_order_jump_and_duplicate_not_guidance", game._guidance.state["step"] == 0 and missions.jumps == 0)
	game.player.move_lane(-1)
	_check("successful_lane_advances_once", game._guidance.state["step"] == 1 and missions.lanes == 1
		and game.guidance_model()["confirmed"] == "Lane change confirmed")
	game.player.jump()
	_check("repeated_airborne_jump_cannot_confirm", game._guidance.state["step"] == 1 and missions.jumps == 0)
	game.player._advance_vertical(1.0)
	game.player.jump()
	_check("new_successful_jump_advances_once", game._guidance.state["step"] == 2 and missions.jumps == 0)
	game.player.slide()
	_check("fast_fall_request_waits_for_actual_slide", game._guidance.state["step"] == 2 and missions.slides == 0)
	game.player._advance_vertical(1.0)
	_check("fast_fall_landing_confirms_slide", game._guidance.state["step"] == 3 and missions.slides == 0
		and game.player.state == RunnerPlayer.State.SLIDE)
	game.player.slide()
	_check("slide_refresh_does_not_duplicate_success", missions.slides == 0 and game._guidance.state["step"] == 3)
	_check("terminal_confirmation_has_no_skip", game.guidance_model()["visible"]
		and not game.guidance_model()["can_skip"])
	game._tick_guidance_feedback(RunnerGame.GUIDANCE_CONFIRM_TIME)
	_check("completion_yields_to_mission_objective", not game.guidance_model()["visible"])
	var after := SaveManager.data.duplicate(true)
	after.erase("runner_guidance")
	before.erase("runner_guidance")
	_check("guidance_changes_no_rewards_race_flags_or_other_save_fields", after == before)
	# DEAD must remain DEAD even if an external caller erroneously enables input.
	game.player.state = RunnerPlayer.State.DEAD
	game.player.set_input_enabled(true)
	var lane := game.player.lane
	game.player.move_lane(-1)
	game.player.jump()
	game.player.slide()
	_check("dead_cannot_resurrect_or_advance_missions", game.player.state == RunnerPlayer.State.DEAD
		and game.player.lane == lane and missions.lanes == 1 and missions.jumps == 0 and missions.slides == 0)
	game.free()


func _test_skip_and_reload() -> void:
	for step: int in 3:
		SaveManager.data = SaveManager.default_save()
		SaveManager.data["runner_guidance"] = {"started": true, "step": step, "skipped": false}
		var game := _new_game()
		game._enter_running(false)
		var before := SaveManager.data.duplicate(true)
		game._on_guidance_skipped()
		game._on_guidance_skipped()
		_check("skip_hides_step_%d" % step, not game.guidance_model()["visible"]
			and game._guidance.state["skipped"] and game._guidance.state["step"] == step)
		SaveManager.load_save()
		var reloaded := RunnerGuidance.new()
		reloaded.begin(SaveManager.data)
		_check("skip_reload_never_reenrolls_step_%d" % step, reloaded.state["skipped"]
			and not reloaded.pending() and reloaded.state["step"] == step)
		var after := SaveManager.data.duplicate(true)
		after.erase("runner_guidance")
		before.erase("runner_guidance")
		_check("skip_grants_nothing_step_%d" % step, after == before)
		game.free()
	SaveManager.data = SaveManager.default_save()
	SaveManager.data["runner_guidance"] = {"started": true, "step": 1, "skipped": false}
	SaveManager.save_now()
	SaveManager.load_save()
	var resumed := _new_game()
	resumed._enter_running(false)
	_check("partial_reload_resumes_next_action", resumed.guidance_model()["title"] == "Jump")
	resumed.player.jump()
	resumed.player.slide()
	resumed.player._advance_vertical(1.0)
	resumed.free()
	SaveManager.load_save()
	var complete := _new_game()
	complete._enter_running(false)
	_check("completed_reload_never_replays", complete._guidance.state["step"] == 3
		and not complete.guidance_model()["visible"])
	complete.free()


func _test_preference_and_live_bindings() -> void:
	SaveManager.data = SaveManager.default_save()
	SettingsManager.settings["gameplay"]["tutorial_prompts"] = false
	var game := _new_game()
	game._enter_running(false)
	game.player.move_lane(1)
	_check("preference_off_enrolls_but_suspends_progress", game._guidance.state["started"]
		and game._guidance.state["step"] == 0 and not game.guidance_model()["visible"])
	SettingsManager.settings["gameplay"]["tutorial_prompts"] = true
	game._on_runner_setting_changed("gameplay/tutorial_prompts", true)
	_check("preference_on_reveals_same_pending_step", game.guidance_model()["progress"] == "1/3")
	game.player.move_lane(-1)
	var original_events := InputMap.action_get_events("jump")
	var original_controls: Dictionary = SettingsManager.settings.get("controls", {}).duplicate(true)
	var rebound := InputEventKey.new()
	rebound.physical_keycode = KEY_K
	SettingsManager.rebind_action("jump", rebound)
	game._close_runner_settings()
	_check("rebind_return_uses_current_label", game.guidance_model()["instruction"] == "Press K to jump")
	game.player.set_input_enabled(false)
	game.player.jump()
	_check("disabled_input_hides_and_preserves_step", not game.guidance_model()["visible"]
		and game._guidance.state["step"] == 1)
	game.player.set_input_enabled(true)
	get_tree().paused = true
	game._note_guidance_action(&"jumped")
	_check("paused_signal_cannot_advance", not game.guidance_model()["visible"]
		and game._guidance.state["step"] == 1)
	get_tree().paused = false
	_check("resume_uses_rebound_instruction", game.guidance_model()["instruction"] == "Press K to jump")
	InputMap.action_erase_events("jump")
	for event: InputEvent in original_events:
		InputMap.action_add_event("jump", event)
	SettingsManager._binding_labels.clear()
	SettingsManager.settings["controls"] = original_controls
	game.free()


func _check(label: String, ok: bool) -> void:
	if ok:
		_passes += 1
		print("[runner_guidance] PASS %s" % label)
	else:
		_failures += 1
		print("[runner_guidance] FAIL %s" % label)
