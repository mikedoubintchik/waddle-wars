extends Node
## Regression for the synchronous retry handoff from a completed run to the
## live gameplay. The HUD must show the new run before another frame ticks.


class RunnerGameFixture:
	extends RunnerGame

	var lifecycle_rows: Array[Dictionary] = []
	var camera_reset_count: int = 0

	func _ready() -> void:
		pass

	func _process(_delta: float) -> void:
		pass

	func step_process(delta: float) -> void:
		super._process(delta)

	func _place_camera(delta: float, snap: bool) -> void:
		super._place_camera(delta, snap)
		if snap:
			camera_reset_count += 1

	func _emit_lifecycle(event_name: String, fields: Dictionary = {}) -> void:
		var row := {
			"name": event_name,
			"fields": fields.duplicate(true),
			"dead": _dead,
			"running": running,
			"presentation_started": _presentation_started,
			"countdown": _countdown,
			"camera_resets": camera_reset_count,
			"input_enabled": player._input_enabled if player != null else false,
			"track_processing": track.process_mode if track != null else -1,
		}
		if hud != null:
			row["distance"] = hud._distance_label.text
			row["score"] = hud._score_label.text
			row["fish"] = hud._fish_label.text
			row["hits"] = hud._shown_hits
			row["multiplier"] = hud._shown_multiplier
			row["gap"] = hud._shown_gap
			row["speed_ratio"] = hud._speed_ratio
		lifecycle_rows.append(row)


class TrackProbe:
	extends RunnerTrack

	var reset_count: int = 0

	func reset(_seed_value: int, _dressing_density: float = -1.0, _daily_context: Dictionary = {}, _guided_opening: bool = false) -> void:
		reset_count += 1
	func update_stream(_player_z: float, _difficulty: float) -> void:
		pass


class MissionProbe:
	extends RunnerMissions

	var begin_count: int = 0
	var fixture_rows: Array = [{
		"id": "retry_goal",
		"text": "Collect 5 fish",
		"progress": 0.2,
		"done": false,
	}]

	func begin_run() -> void:
		begin_count += 1

	func rows() -> Array:
		return fixture_rows
	func note_distance(metres: float) -> void:
		fixture_rows[0]["current"] = metres
		fixture_rows[0]["target"] = 700.0
		fixture_rows[0]["progress"] = metres / 700.0


const OLD_DISTANCE: float = 236.0
const OLD_FISH: int = 25
const OLD_SCORE: int = 876

var _passes: int = 0
var _failures: int = 0


func _ready() -> void:
	var saved_data := SaveManager.data.duplicate(true)
	var prompts: Variant = SettingsManager.settings["gameplay"]["tutorial_prompts"]
	SettingsManager.settings["gameplay"]["tutorial_prompts"] = true
	_test_avalanche_presentation()
	_test_retry_resets_hud_synchronously()
	_test_initial_countdown_lifecycle()
	await get_tree().process_frame
	_test_guidance_retry_continuity()
	SaveManager.data = saved_data
	SettingsManager.settings["gameplay"]["tutorial_prompts"] = prompts
	await get_tree().process_frame
	print("[runner_retry_hud] DONE: %d passed, %d failed" % [_passes, _failures])
	get_tree().quit(1 if _failures > 0 else 0)


func _test_avalanche_presentation() -> void:
	var hud := RunnerHUD.new()
	add_child(hud)
	hud.setup()
	var fish_glyph_size := RunnerHUD.FISH_FLOATER_SIZE * hud._hud_scale
	var fish_glyphs_fit := not hud._float_fish_icons.is_empty()
	for icon: TextureRect in hud._float_fish_icons:
		fish_glyphs_fit = fish_glyphs_fit and icon.size.is_equal_approx(fish_glyph_size) \
			and icon.get_combined_minimum_size().x <= fish_glyph_size.x \
			and icon.get_combined_minimum_size().y <= fish_glyph_size.y
	_check("fish_reward_glyphs_fit_compact_rendered_bounds", fish_glyphs_fit)
	_check("initial_countdown_has_safe_avalanche_state",
		hud._gauge_tag.text == "AVALANCHE DANGER"
		and hud._gauge_value.text == "SAFE"
		and is_equal_approx(hud._gauge_bar.value, 0.0))

	# Danger follows the actual world gap; it is not a countdown or distance run.
	var chaser := RunnerChaser.new()
	add_child(chaser)
	chaser.tick(1.0, 120.0, 1.0)
	_check("hit_immediately_closes_gap", chaser.gap <= \
		RunnerConfig.CHASER_BASE_GAP - RunnerConfig.CHASER_GAP_PER_HIT)
	_check("running_snow_stays_subtle_after_opening",
		chaser.chase_preview_strength(120.0) >= 0.70
		and chaser.chase_preview_strength(120.0) <= 0.90)
	_check("countdown_keeps_full_snow_presence", is_equal_approx(chaser.chase_preview_strength(0.0), 1.0))
	hud.set_stats(120.0, 0, 0, 1, RunnerConfig.MAX_HITS - 1, chaser.gap)
	_check("avalanche_readout_tracks_world_gap",
		is_equal_approx(chaser.global_position.z + 120.0, chaser.gap)
		and hud._distance_label.text == "120 m"
		and hud._gauge_value.text == RunnerHUD.avalanche_status(chaser.gap)
		and is_equal_approx(hud._gauge_bar.value, RunnerHUD.avalanche_danger(chaser.gap)))
	hud.set_stats(120.0, 0, 0, 1, 1, RunnerHUD.DANGER_GAP - 0.1)
	_check("closing_avalanche_has_explicit_danger_text",
		hud._gauge_value.text == "CRITICAL" and hud._in_danger)

	for message: String in ["3", "2", "1", "GO!"]:
		hud.show_message(message)
		_check("countdown_%s_states_chase_objective" % message,
			hud._start_label.text == message and hud._start_card.visible and hud._objective_label.visible
			and hud._objective_label.text == "Stay ahead of the avalanche")
	hud.show_message("2 left")
	_check("gameplay_callout_hides_intro_objective", not hud._objective_label.visible)
	hud.show_message("")
	_check("empty_callout_hides_intro_objective", not hud._objective_label.visible)

	# Countdown copy stays opaque until replaced. GO has a bounded hold and
	# clears both lines together; reduced motion never scales its card.
	hud._headless = false
	hud._reduced = true
	hud.show_message("3")
	_check("countdown_stays_opaque_without_timer", hud._message_tween == null
		and hud._start_card.modulate == Color.WHITE and hud._start_card.scale == Vector2.ONE)
	hud.show_message("GO!")
	var countdown_tween := hud._message_tween
	hud.show_message("GO!")
	_check("repeated_GO_reuses_timer", hud._message_tween == countdown_tween)
	countdown_tween.custom_step(1.0)
	_check("GO_objective_retains_full_contrast", hud._objective_label.visible
		and hud._objective_label.modulate.a == 1.0 and hud._start_card.modulate.a == 1.0)
	countdown_tween.custom_step(0.6)
	_check("finished_GO_clears_objective", not hud._objective_label.visible and not hud._start_card.visible)
	hud._headless = true
	hud.show_message("3")
	_check("next_countdown_restores_objective", hud._objective_label.visible and hud._start_card.visible)

	chaser.queue_free()
	hud.queue_free()
	var clean_chaser := RunnerChaser.new()
	add_child(clean_chaser)
	for index: int in 120:
		clean_chaser.tick(1.0, float(index) * 20.0, 0.0)
	_check("clean_run_has_changing_storm_gap", clean_chaser.gap < RunnerConfig.CHASER_BASE_GAP)
	_check("ambient_storm_cannot_catch_clean_runner", clean_chaser.gap >= RunnerConfig.CHASER_BASE_GAP - 10.01)
	clean_chaser.reset()
	_check("retry_resets_storm_pressure", is_equal_approx(clean_chaser.gap,
		RunnerConfig.CHASER_BASE_GAP) and is_zero_approx(clean_chaser._last_pressure))
	clean_chaser.queue_free()
	# Real wall/HUD separation must respond during a short run, not after 1km.
	for fps: int in [30, 60, 120]:
		var front := RunnerChaser.new()
		add_child(front)
		for frame: int in fps * 7:
			front.tick(1.0 / fps, float(frame + 1) / fps * 15.0, 0.0)
		_check("opening100m_gap_changes_%d" % fps, front.gap < 31.0 and front.gap > 24.0)
		var pre_hit := front.gap
		front.tick(0.0, 105.0, 1.0)
		_check("accepted_hit_moves_real_front11m_%d" % fps,
			is_equal_approx(front.gap, pre_hit - 11.0))
		front.tick(0.0, 105.0, 2.0)
		var closest := front.gap
		var farthest := front.gap
		for frame: int in fps * 60:
			front.tick(1.0 / fps, 105.0 + float(frame + 1) / fps * 15.0, 2.0)
			closest = minf(closest, front.gap)
			farthest = maxf(farthest, front.gap)
		_check("surges_recede_without_killing_live_runner_%d" % fps,
			closest >= 1.99 and farthest - closest > 3.0 and not front._caught)
		front.overrun()
		front.present_overrun(0.75)
		_check("snow_contact_reads_zero_at_catch_tableau_%d" % fps, is_zero_approx(front.gap))
		front.free()


func _test_retry_resets_hud_synchronously() -> void:
	var game := RunnerGameFixture.new()
	add_child(game)
	game.set_process(false)

	var track := TrackProbe.new()
	game.add_child(track)
	game.track = track

	var old_player := RunnerPlayer.new()
	old_player.distance = OLD_DISTANCE
	old_player.hits_left = 0
	old_player.state = RunnerPlayer.State.DEAD
	old_player.powerups[RunnerConfig.POWERUP_MAGNET] = 7.5
	game.add_child(old_player)
	game.player = old_player

	var chaser := RunnerChaser.new()
	chaser.gap = 0.1
	game.add_child(chaser)
	chaser.overrun()
	game.chaser = chaser

	var hud := RunnerHUD.new()
	game.add_child(hud)
	hud.setup()
	game.hud = hud

	hud.set_catch_progress(0.0)
	_check("catch_starts_with_readable_live_hud", is_equal_approx(hud._root.modulate.a, 1.0))
	hud.set_catch_progress(0.75)
	_check("catch_fades_live_hud_smoothly", hud._root.modulate.a > 0.0 and hud._root.modulate.a < 1.0)
	hud.set_catch_progress(0.9)
	_check("full_snow_hides_live_hud", is_zero_approx(hud._root.modulate.a))
	hud.show_game_over({"score":0,"distance":0,"fish":0,"missions":[]})
	_check("results_are_independent_of_hidden_live_hud", hud._game_over.get_parent() == hud
		and is_equal_approx(hud._game_over.modulate.a, 1.0) and is_zero_approx(hud._root.modulate.a))
	hud.hide_game_over()
	hud.set_catch_progress(1.0)

	var missions := MissionProbe.new()
	game.missions = missions
	game._rng.seed = 0x51A7E
	game._dead = true
	game._catch_elapsed = 0.65
	game._pending_results = {"score": OLD_SCORE}
	game.running = false
	game.elapsed = 12.0
	game.fish = OLD_FISH
	game.hits_taken = RunnerConfig.MAX_HITS
	game.clean_metres = 73.0
	game._score = float(OLD_SCORE)

	# Reproduce the exact covered result state seen in Chrome: completed-run
	# numbers, no lives, avalanche at the camera and a live power-up slot.
	hud.set_stats(OLD_DISTANCE, OLD_FISH, OLD_SCORE, 4, 0, chaser.gap)
	hud.set_powerups(old_player.powerups)
	hud.set_speed_ratio(0.9)
	hud._process(1.0)
	hud.show_mission_complete("OLD COMPLETE")
	_check("aggregate_banner_does_not_invent_completed_goal", hud._completed_missions.is_empty())
	# Actual goal rows, rather than the aggregate celebration channel, own the
	# completed-run list consumed by Results and cleared synchronously on Retry.
	hud.set_missions([{"id":"old_goal","text":"Collect 15 fish","done":true,
		"progress":1.0,"current":15.0,"target":15.0}])
	_check("fixture_has_stale_run_stats",
		hud._distance_label.text == "236 m"
		and hud._score_label.text == "876"
		and hud._fish_label.text == "25"
		and hud._shown_hits == 0
		and hud._shown_multiplier == 4)
	_check("fixture_has_stale_danger_and_powerup",
		hud._in_danger and hud._shown_gap == 0
		and hud._powerup_on[0] and hud._powerup_slots[0].visible)
	_check("fixture_has_completed_mission", hud._completed_missions.size() == 1)

	var saved_busy := SceneRouter._busy
	var saved_presenting := SceneRouter._presenting
	SceneRouter._busy = true
	SceneRouter._presenting = false
	game.restart()
	_check("busy_retry_emits_no_lifecycle_or_world_reset",
		game.lifecycle_rows.is_empty() and track.reset_count == 0 and game.player == old_player)
	SceneRouter._busy = false
	SceneRouter._presenting = true
	game.restart()
	_check("covered_retry_emits_no_lifecycle_or_world_reset",
		game.lifecycle_rows.is_empty() and track.reset_count == 0 and game.player == old_player)
	SceneRouter._busy = false
	SceneRouter._presenting = false
	var callback_frame := Engine.get_process_frames()
	game.restart()
	var returned_frame := Engine.get_process_frames()
	SceneRouter._busy = saved_busy
	SceneRouter._presenting = saved_presenting

	_check("retry_hud_reset_same_callback", returned_frame == callback_frame
		and hud._distance_label.text == "0 m"
		and hud._score_label.text == "0"
		and hud._fish_label.text == "0")
	_check("retry_restores_lives_and_multiplier", hud._shown_hits == RunnerConfig.MAX_HITS
		and hud._life_pips.is_empty() and hud._lives_pill == null
		and hud._shown_multiplier == 1
		and hud._multiplier_label.text == "x1")
	_check("retry_resets_avalanche_readout", not hud._in_danger
		and is_zero_approx(hud._veil_base)
		and is_equal_approx(hud._danger_gap, RunnerConfig.CHASER_BASE_GAP)
		and hud._shown_gap == int(RunnerConfig.CHASER_BASE_GAP)
		and hud._gauge_value.text == "SAFE"
		and hud._gauge_tag.text == "AVALANCHE DANGER")
	_check("retry_hides_previous_powerups", not _any_powerup_active_or_visible(hud))
	_check("retry_clears_speed_presentation", is_zero_approx(hud._speed_ratio))
	_check("retry_preserves_mission_intent", missions.begin_count == 1
		and hud._mission_ids[0] == "retry_goal"
		and hud._mission_rows[0].visible)
	_check("retry_clears_completed_run_missions", hud._completed_missions.is_empty())
	_check("retry_enters_running_same_callback", not game._dead and game.running
		and game.player._input_enabled and game._countdown <= 0.0
		and is_zero_approx(game.elapsed)
		and game.fish == 0 and game.hits_taken == 0)
	_check("retry_pause_available_immediately", hud._pause_button.visible)
	_check("retry_restores_live_hud_opacity", is_equal_approx(hud._root.modulate.a, 1.0))
	_check("retry_resets_world_once", track.reset_count == 1
		and game.player != old_player
		and game.player.hits_left == RunnerConfig.MAX_HITS
		and game.player.powerups.is_empty()
		and is_equal_approx(chaser.gap, RunnerConfig.CHASER_BASE_GAP))
	_check("retry_cancels_pending_catch", game._pending_results.is_empty()
		and is_zero_approx(game._catch_elapsed) and not chaser._overrunning)
	game._advance_catch(RunnerGame.CATCH_TIME)
	_check("cancelled_catch_cannot_reopen_results", game._pending_results.is_empty()
		and is_zero_approx(game._catch_elapsed) and hud._game_over == null)
	_check("retry_lifecycle_order", _lifecycle_names(game) == [
		"runner_retry_started", "runner_running"])
	if game.lifecycle_rows.size() == 2:
		var started: Dictionary = game.lifecycle_rows[0]
		var ready: Dictionary = game.lifecycle_rows[1]
		_check("retry_start_precedes_previous_run_reset", started["dead"]
			and started["distance"] == "236 m" and started["score"] == "876"
			and int(started["camera_resets"]) == 0)
		_check("retry_running_event_observes_zero_hud", ready["fields"].get("retry") == true
			and ready["distance"] == "0 m" and ready["score"] == "0" and ready["fish"] == "0"
			and int(ready["hits"]) == RunnerConfig.MAX_HITS and int(ready["multiplier"]) == 1
			and int(ready["gap"]) == int(RunnerConfig.CHASER_BASE_GAP)
			and is_zero_approx(float(ready["speed_ratio"])))
		_check("retry_running_follows_camera_reset", not ready["dead"]
			and ready["running"] and ready["input_enabled"]
			and int(ready["camera_resets"]) == 1
			and float(ready["countdown"]) <= 0.0)

	game.queue_free()


func _test_initial_countdown_lifecycle() -> void:
	var game := RunnerGameFixture.new()
	add_child(game)
	game.set_process(false)
	game.track = TrackProbe.new()
	game.add_child(game.track)
	game.track.process_mode = Node.PROCESS_MODE_DISABLED
	game.player = RunnerPlayer.new()
	game.add_child(game.player)
	game.player.set_input_enabled(false)
	game.missions = MissionProbe.new()
	var saved_busy := SceneRouter._busy
	var saved_presenting := SceneRouter._presenting
	SceneRouter._busy = false
	SceneRouter._presenting = true
	game.build_finished = true
	game.step_process(RunnerGame.COUNTDOWN_TIME)
	_check("covered_start_has_no_countdown_lifecycle", game.lifecycle_rows.is_empty())
	SceneRouter._presenting = false
	game.build_finished = false
	game.step_process(RunnerGame.COUNTDOWN_TIME)
	_check("unfinished_start_has_no_countdown_lifecycle", game.lifecycle_rows.is_empty())
	game.build_finished = true
	game.step_process(RunnerGame.COUNTDOWN_TIME)
	_check("initial_release_emits_only_countdown_ready",
		_lifecycle_names(game) == ["runner_countdown_ready"])
	if game.lifecycle_rows.size() == 1:
		var ready: Dictionary = game.lifecycle_rows[0]
		_check("initial_ready_observes_released_presentation", ready["fields"].get("retry") == false
			and ready["presentation_started"] and not ready["running"]
			and not ready["input_enabled"]
			and int(ready["track_processing"]) == Node.PROCESS_MODE_INHERIT
			and is_equal_approx(float(ready["countdown"]), RunnerGame.COUNTDOWN_TIME))
	game.step_process(RunnerGame.COUNTDOWN_TIME * 0.5)
	_check("partial_countdown_emits_no_running_event",
		_lifecycle_names(game) == ["runner_countdown_ready"])
	game.step_process(RunnerGame.COUNTDOWN_TIME * 0.5)
	_check("running_follows_visible_countdown", _lifecycle_names(game) == [
		"runner_countdown_ready", "runner_running"])
	if game.lifecycle_rows.size() == 2:
		var running_row: Dictionary = game.lifecycle_rows[1]
		_check("running_event_observes_active_input", running_row["running"]
			and not running_row["dead"] and running_row["input_enabled"]
			and float(running_row["countdown"]) <= 0.0)
	# Exercise the real running feed before any completion signal. A static
	# initial mission card must not remain at zero while distance increases.
	game.hud = RunnerHUD.new()
	game.add_child(game.hud)
	game.hud.setup()
	game.hud.set_missions(game.missions.rows())
	game.chaser = RunnerChaser.new()
	game.add_child(game.chaser)
	game.step_process(0.25)
	_check("running_mission_count_follows_distance_before_completion",
		game.player.distance > 1.0 and game.hud._mission_pcts[0].text == "%d / 700" % int(game.player.distance))
	game.step_process(0.25)
	game.hud._tick_missions(0.25)
	_check("running_mission_bar_updates_before_completion",
		game.hud._mission_bars[0].value > 0.0
		and is_equal_approx(game.hud._mission_target[0], game.player.distance / 700.0))
	SceneRouter._busy = saved_busy
	SceneRouter._presenting = saved_presenting
	game.queue_free()


func _test_guidance_retry_continuity() -> void:
	SaveManager.data = SaveManager.default_save()
	SaveManager.data["runner_guidance"] = {"started": true, "step": 1, "skipped": false}
	var game := RunnerGameFixture.new()
	add_child(game)
	game.set_process(false)
	game.track = TrackProbe.new()
	game.add_child(game.track)
	game.player = RunnerPlayer.new()
	game.add_child(game.player)
	game.player.state = RunnerPlayer.State.DEAD
	game.chaser = RunnerChaser.new()
	game.add_child(game.chaser)
	game.hud = RunnerHUD.new()
	game.add_child(game.hud)
	game.hud.setup()
	game.hud.guidance_skipped.connect(game._on_guidance_skipped)
	game.missions = MissionProbe.new()
	game._dead = true
	game.running = false
	game._rng.seed = 0x91234
	var saved_busy := SceneRouter._busy
	var saved_presenting := SceneRouter._presenting
	SceneRouter._busy = false
	SceneRouter._presenting = false
	var callback_frame := Engine.get_process_frames()
	game.restart()
	_check("partial_guidance_retry_still_immediate", Engine.get_process_frames() == callback_frame
		and game.running and game.player.accepts_input() and game._countdown <= 0.0)
	_check("partial_guidance_retry_shows_next_action", game._guidance.state["step"] == 1
		and game.hud._guidance_model["title"] == "Jump the low barrier"
		and game.hud._guidance_model["progress"] == "2/3")
	game.player.jump()
	_check("retry_empty_jump_does_not_complete_obstacle", game._guidance.state["step"] == 1)
	# This fixture exercises the new player's actual clear-event connection;
	# collision geometry is covered by the obstacle-clear fixture.
	game.player.obstacle_cleared.emit(&"jump")
	_check("retry_new_player_signal_advances_once", game._guidance.state["step"] == 2
		and game.hud._guidance_model["title"] == "Slide under the arch")
	game.player.jump()
	_check("retry_duplicate_airborne_jump_does_not_advance", game._guidance.state["step"] == 2)
	game._dead = true
	game.running = false
	game.player.state = RunnerPlayer.State.DEAD
	callback_frame = Engine.get_process_frames()
	game.restart()
	_check("second_retry_keeps_pending_slide", Engine.get_process_frames() == callback_frame
		and game.running and game.player.accepts_input()
		and game.hud._guidance_model["title"] == "Slide under the arch"
		and game.hud._guidance_model["confirmed"].is_empty())
	game.player.slide()
	_check("retry_empty_slide_does_not_complete_obstacle", game._guidance.state["step"] == 2)
	game.player.obstacle_cleared.emit(&"slide")
	_check("retry_successful_slide_completes", game._guidance.state["step"] == 3)
	game.restart()
	_check("complete_guidance_never_replays_on_retry", game.running
		and game._guidance.state["step"] == 3 and not game.hud._guidance_card.visible)
	SaveManager.data["runner_guidance"] = {"started": true, "step": 1, "skipped": false}
	game.restart()
	game.hud.guidance_skipped.emit()
	callback_frame = Engine.get_process_frames()
	game.restart()
	_check("skipped_guidance_retry_stays_immediate_and_hidden", Engine.get_process_frames() == callback_frame
		and game.running and game.player.accepts_input() and game._guidance.state["skipped"]
		and not game.hud._guidance_card.visible)
	SceneRouter._busy = saved_busy
	SceneRouter._presenting = saved_presenting
	game.free()


func _lifecycle_names(game: RunnerGameFixture) -> Array[String]:
	var names: Array[String] = []
	for row: Dictionary in game.lifecycle_rows:
		names.append(String(row["name"]))
	return names


func _all_life_pips_use(hud: RunnerHUD, expected: StyleBox) -> bool:
	for pip: Panel in hud._life_pips:
		if pip.get_theme_stylebox("panel") != expected:
			return false
	return true


func _any_powerup_active_or_visible(hud: RunnerHUD) -> bool:
	for i: int in hud._powerup_on.size():
		if hud._powerup_on[i] or hud._powerup_slots[i].visible:
			return true
	return false


func _check(label: String, ok: bool) -> void:
	if ok:
		_passes += 1
		print("[runner_retry_hud] PASS %s" % label)
		return
	_failures += 1
	print("[runner_retry_hud] FAIL %s" % label)
