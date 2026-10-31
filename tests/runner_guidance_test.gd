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
	_test_ephemeral_replay_and_daily_isolation()
	_test_guided_opening()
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
	_check("later_actions_do_not_precomplete", not guide.observe(&"jump_cleared") and not guide.observe(&"slide_cleared")
		and guide.state["step"] == 0)
	guide.observe(&"lane_changed")
	_check("keyboard_jump_uses_current_binding", guide.model(false, bindings)["instruction"] == "Press K to jump")
	_check("touch_jump_copy", guide.model(true, {})["instruction"] == "Swipe up"
		and guide.model(true, {})["detail"] == "Middle lane · Jump over the low barrier")
	_check("input_cues_follow_current_binding", guide.model(false, bindings)["input_cues"] == ["K"])
	_check("touch_cues_never_show_keyboard", guide.model(true, {})["input_kind"] == "touch"
		and guide.model(true, {})["input_cues"] == ["arrow:up"])
	guide.observe(&"jump_cleared")
	_check("keyboard_slide_explains_press", guide.model(false, bindings)["instruction"] == "Press H to slide"
		and guide.model(false, bindings)["detail"] == "Middle lane · Short timed slide")
	_check("touch_slide_explains_swipe", guide.model(true, {})["instruction"] == "Swipe down"
		and guide.model(true, {})["detail"] == "Middle lane · Short timed slide")
	guide.observe(&"slide_cleared")
	_check("completion_is_terminal", not guide.pending() and not guide.observe(&"slide_cleared") and not guide.skip())
	_check("completion_feedback_is_optional", not guide.model(false, bindings)["visible"]
		and guide.model(false, bindings, guide.confirmation())["confirmed"] == "Arch cleared")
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
		and game.guidance_model()["confirmed"] == "Lane changed")
	game.player.jump()
	_check("repeated_airborne_jump_cannot_confirm", game._guidance.state["step"] == 1 and missions.jumps == 0)
	game.player._advance_vertical(1.0)
	game.player.jump()
	_check("jump_in_empty_lane_does_not_advance", game._guidance.state["step"] == 1 and missions.jumps == 0)
	game.player.obstacle_cleared.emit(&"jump")
	_check("actual_low_clear_advances", game._guidance.state["step"] == 2 and missions.jumps == 1)
	game.player.slide()
	_check("fast_fall_request_waits_for_bar_clear", game._guidance.state["step"] == 2 and missions.slides == 0)
	game.player._advance_vertical(1.0)
	_check("sliding_without_bar_cannot_complete", game._guidance.state["step"] == 2 and missions.slides == 0
		and game.player.state == RunnerPlayer.State.SLIDE)
	game.player.obstacle_cleared.emit(&"slide")
	_check("actual_bar_clear_completes", game._guidance.state["step"] == 3 and missions.slides == 1)
	game.player.slide()
	_check("slide_refresh_does_not_duplicate_success", missions.slides == 1 and game._guidance.state["step"] == 3)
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
		and game.player.lane == lane and missions.lanes == 1 and missions.jumps == 1 and missions.slides == 1)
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
	_check("partial_reload_resumes_next_action", resumed.guidance_model()["title"] == "Jump the low barrier")
	resumed.player.obstacle_cleared.emit(&"jump")
	resumed.player.obstacle_cleared.emit(&"slide")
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
	game._note_guidance_action(&"jump_cleared")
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


func _test_ephemeral_replay_and_daily_isolation() -> void:
	SaveManager.data = SaveManager.default_save()
	SaveManager.data["runner_guidance"] = {"started": true, "step": 3, "skipped": false}
	var preserved := SaveManager.data.duplicate(true)
	RunnerGuidance.replay_requested = true
	SettingsManager.settings["gameplay"]["tutorial_prompts"] = false
	var replay := _new_game()
	replay._enter_running(false)
	_check("explicit_replay_shown_when_optional_hints_off", replay._guidance.is_replay
		and replay.guidance_model().get("progress") == "1/3" and replay._use_guided_opening())
	_check("replay_request_consumed_once", not RunnerGuidance.replay_requested)
	replay.player.move_lane(1)
	replay._on_guidance_save_loaded()
	_check("cloud_refresh_does_not_replace_replay_step", replay._guidance.state["step"] == 1)
	replay.player.obstacle_cleared.emit(&"jump")
	replay.player.obstacle_cleared.emit(&"slide")
	_check("replay_does_not_lower_saved_completion_or_grant_rewards", SaveManager.data == preserved)
	# This probe never initialized a real mission board. Do not let scene teardown
	# checkpoint its empty MissionProbe into the save between isolation assertions.
	replay.running = false
	replay.free()
	RunnerGuidance.replay_requested = true
	var daily := _new_game()
	daily.daily_context = RunnerDailyChallenge.for_day("2026-10-27")
	daily._enter_running(false)
	daily.player.move_lane(1)
	_check("daily_suppresses_guidance_and_keeps_requested_replay", not daily.guidance_model()["visible"]
		and not daily._use_guided_opening() and RunnerGuidance.replay_requested and SaveManager.data == preserved)
	_check("daily_starting_biome_uses_context", daily._starting_biome() == int(daily.daily_context["biome"]))
	daily.running = false
	daily.free()
	RunnerGuidance.replay_requested = false
	SettingsManager.settings["gameplay"]["tutorial_prompts"] = true


func _test_guided_opening() -> void:
	var guided := RunnerTrack.new()
	guided.setup(44, 0.0, 0, {}, true)
	# Include streamed opening chunks using the same public streaming API.
	guided.update_stream(-180.0, 0.0)
	var lows := 0
	var bars := 0
	var first_low := INF
	var first_bar := INF
	for chunk: RunnerTrack.RunnerChunk in guided.get("_chunks"):
		if chunk.index >= 12: continue
		_check("guided_prefix_selected_%d" % chunk.index, chunk.pattern == RunnerTrack.Pattern.GUIDED_OPENING)
		var hazards := 0
		for child: Node in chunk.get_children():
			if not child is Area3D or not child.has_meta("kind"): continue
			var kind := String(child.get_meta("kind"))
			if kind not in ["low", "bar"]: continue
			hazards += 1
			_check("guided_hazard_middle_lane_%d" % chunk.index, is_equal_approx(child.position.x, RunnerConfig.lane_x(1)))
			var shape := child.get_child(0) as CollisionShape3D
			var box := shape.shape as BoxShape3D
			_check("both_bypass_lanes_clear_%d" % chunk.index, box.size.x < RunnerConfig.LANE_WIDTH * 1.5)
			if kind == "low":
				lows += 1
				first_low = minf(first_low, -child.position.z + float(chunk.index) * RunnerConfig.CHUNK_LENGTH)
			else:
				bars += 1
				first_bar = minf(first_bar, -child.position.z + float(chunk.index) * RunnerConfig.CHUNK_LENGTH)
		_check("one_hazard_max_per_practice_chunk_%d" % chunk.index, hazards <= 1)
	_check("low_then_bar_available_in_opening", lows >= 1 and bars >= 1 and first_low < first_bar
		and first_bar - first_low >= 72.0)
	guided.free()
	for day: String in ["2026-10-26", "2026-10-27", "2026-10-28"]:
		var context := RunnerDailyChallenge.for_day(day)
		var ordinary := RunnerTrack.new()
		var attempted_guide := RunnerTrack.new()
		ordinary.setup(44, 0.0, 0, context)
		attempted_guide.setup(44, 0.0, 0, context, true)
		_check("daily_rejects_guided_override_" + day, not attempted_guide.get("_guided_opening"))
		var a: Array = ordinary.get("_chunks")
		var b: Array = attempted_guide.get("_chunks")
		for index: int in a.size():
			_check("daily_opening_unchanged_%s_%d" % [day, index], a[index].pattern == b[index].pattern
				and a[index].obstacles == b[index].obstacles and a[index].biome == b[index].biome)
		ordinary.free()
		attempted_guide.free()


func _check(label: String, ok: bool) -> void:
	if ok:
		_passes += 1
		print("[runner_guidance] PASS %s" % label)
	else:
		_failures += 1
		print("[runner_guidance] FAIL %s" % label)
