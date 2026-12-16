extends Node
## End-state geometry/authority checks. No native raster or input claims.

class GameFixture:
	extends RunnerGame
	func _ready() -> void: pass
	func _process(_delta: float) -> void: pass

const END_ART = preload("res://scripts/ui/runner_end_art.gd")
var _passed := 0
var _failed := 0

func _ready() -> void:
	var original_window_size := get_window().size
	process_mode = Node.PROCESS_MODE_ALWAYS
	for key: String in ["caught_background_desktop_v5", "caught_background_portrait_v5",
		"avalanche_wordmark_v5", "avalanche_wordmark_desktop_v5", "pause_blank_card_v5"]:
		var texture := load(END_ART.ROOT + key + ".webp") as Texture2D
		_check(texture != null and texture.get_image() != null and texture.get_image().has_mipmaps(),
			"new end-state art decodes with mipmaps: " + key)
	for shape: Vector2i in [Vector2i(1920,1080), Vector2i(1080,1920), Vector2i(792,1408)]:
		var viewport := SubViewport.new()
		# These native geometry fixtures represent1:1 output. A SubViewport
		# has no physical window of its own; synchronize its host explicitly.
		get_window().size = shape
		viewport.size = shape
		await get_tree().process_frame
		_check(get_window().size == shape, "geometry fixture physical window matches logical canvas " + str(shape))
		viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		add_child(viewport)
		var bounds := Rect2(Vector2.ZERO, Vector2(shape))
		var hud := RunnerHUD.new()
		viewport.add_child(hud)
		hud.setup()
		_check(hud._compact_mission_caption("Collect 150 fish in total") == "150 FISH TOTAL"
			and hud._compact_mission_caption("Collect 90 fish in one run") == "90 FISH THIS RUN",
			"completed fish receipts preserve total versus current-run scope")
		for count: int in [1,2,3]:
			var missions := ["Collect 15 fish"]
			if count >= 2: missions.append("Run 150 m at x2 or better in one run")
			if count == 3: missions.append("Run 8,000 m in total")
			hud.show_game_over({"score":1460,"distance":245.0,"fish":32,"best":1200,
				"is_new_best":true,"missions":missions})
			for frame: int in 6: await get_tree().process_frame
			var label := str(shape) + " / " + str(count) + " completed"
			_check_result_paints(hud, label)
			var outcome := hud._results_card.find_child("ResultsOutcomeTitle", true, false) as Label
			_check(outcome != null and outcome.text == "RUN COMPLETE"
				and hud._results_detail_scroll == null, "compact normal result has one page scroll " + label)
			_check(hud._results_card.get_theme_stylebox("panel") is StyleBoxEmpty
				and outcome.get_theme_constant("outline_size") >= 4,
				"floating title stays legible without outer slab " + label)
			var score_caption := hud._results_card.find_child("ResultsScoreCaption", true, false) as Label
			var score_value := hud._results_card.find_child("ResultsScoreValue", true, false) as Label
			_check(score_caption.get_theme_color("font_color") == Color("126d9d")
				and score_value.get_theme_color("font_color") == ExpeditionMenuStyle.INK,
				"muted score caption separates from prominent navy value " + label)
			_check(bounds.encloses(hud._results_card.get_global_rect()), "results all controls fit first view " + label)
			var challenge_panel := hud._results_card.find_child("ResultsChallengePanel", true, false) as PanelContainer
			_check(challenge_panel != null and challenge_panel.accessibility_name.contains(missions.back())
				and hud._results_mission_labels.size() == mini(count, 2),
				"every completed mission retained accessibly " + label)
			var cleared_heading := challenge_panel.find_child("ResultsChallengeHeading", true, false) as Label
			_check(cleared_heading.text == "%d GOAL%s CLEARED" % [count, "" if count == 1 else "S"]
				and challenge_panel.find_child("ResultsAdditionalGoals", true, false) == null
				and challenge_panel.find_child("ResultsGoalsStatus", true, false) == null,
				"completed receipt counts all goals without redundant status rows " + label)
			for mission: Label in hud._results_mission_labels:
				_check(mission.get_visible_line_count() == mission.get_line_count()
					and bounds.encloses(mission.get_global_rect()), "full mission label visible " + label)
				var chip := mission.get_parent() as PanelContainer
				_check(chip.get_global_rect().encloses(mission.get_global_rect())
					and mission.accessibility_name.begins_with("Goal completed: "),
					"visible goal fits compact chip and retains full accessible label " + label + " " + mission.text)
			if hud._results_mission_labels.size() > 1:
				var first := hud._results_mission_labels[0]
				var second := hud._results_mission_labels[1]
				_check(first.get_theme_font_size("font_size") == second.get_theme_font_size("font_size")
					and first.get_theme_font("font") == second.get_theme_font("font")
					and first.vertical_alignment == VERTICAL_ALIGNMENT_CENTER
					and second.vertical_alignment == VERTICAL_ALIGNMENT_CENTER,
					"equal-role completed chips retain matching type and centering " + label)
			for button: Button in hud._game_over_buttons.get_children():
				_check(bounds.encloses(button.get_global_rect()) and button.get_global_rect().size.y > 70,
					"result action touch target enclosed " + label + " " + button.accessibility_name)
			print("[runner_end_fidelity] geometry ", JSON.stringify({"shape":str(shape),"missions":count,
				"card":str(hud._results_card.get_global_rect()),"summary":str(hud._results_summary.get_global_rect()),
				"actions":str(hud._game_over_buttons.get_global_rect())}))
			if count == 2:
				var card_id := hud._results_card.get_instance_id()
				var rotated := Vector2i(shape.y,shape.x)
				get_window().size = rotated
				viewport.size = rotated
				hud._relayout() # Headless setup intentionally omits resize subscriptions.
				for frame: int in 6: await get_tree().process_frame
				_check_result_paints(hud, "rotated " + str(shape))
				print("[runner_end_fidelity] rotated geometry ", JSON.stringify({"shape":str(rotated),
					"card":str(hud._results_card.get_global_rect()),"actual_view":str(hud._view_size)}))
				_check(hud._results_card.get_instance_id() == card_id and hud._results_mission_labels.size() == 2
					and Rect2(Vector2.ZERO,Vector2(rotated)).encloses(hud._results_card.get_global_rect()),
					"rotation retains results nodes/data and enclosed actions " + str(shape))
				get_window().size = shape
				viewport.size = shape
				hud._relayout()
				for frame: int in 6: await get_tree().process_frame
				_check_result_paints(hud, "round-trip " + str(shape))
				_check(bounds.encloses(hud._results_card.get_global_rect()), "round-trip result scale has no layout drift " + str(shape))
			hud.hide_game_over()
			await get_tree().process_frame
		hud.show_game_over({"score":1460,"distance":245.0,"fish":32,"missions":[],
			"mission_rows":[{"text":"Collect 300 fish in total","current":300,"target":300,"progress":1.0,"done":true},
				{"text":"Run 8,000 m in total","current":2000,"target":8000,"progress":0.25,"done":false}]})
		for frame: int in 6: await get_tree().process_frame
		_check_result_goal_inset(hud, str(shape))
		var partial_rows := hud._results_card.find_child("ResultsCompletedMissions",true,false)
		var partial_bar := partial_rows.find_children("*","ProgressBar",true,false)[0] as ProgressBar
		var amount := partial_rows.find_child("ResultMissionProgress",true,false) as Label
		_check(hud._results_mission_labels[0].text == "Run 8,000 m"
			and hud._results_mission_labels[0].accessibility_name == "Run 8,000 m in total"
			and is_equal_approx(partial_bar.value,0.25) and amount.text == "2,000 / 8,000"
			and partial_rows.find_child("CompletionCheck",true,false) == null,
			"prior-run completion excluded; unfinished goal retains real label/count/progress " + str(shape))
		print("[runner_end_fidelity] partial geometry ",JSON.stringify({"shape":str(shape),
			"card":str(hud._results_card.get_global_rect()),"amount":str(amount.get_global_rect()),
			"amount_lines":amount.get_line_count(),"title":str(hud._results_mission_labels[0].get_global_rect())}))
		_check(bounds.encloses(hud._results_card.get_global_rect())
			and amount.get_line_count() == 1
			and not amount.get_global_rect().intersects(hud._results_mission_labels[0].get_global_rect()),
			"partial goal and Results actions fit without overlap " + str(shape))
		hud.hide_game_over()
		await get_tree().process_frame
		hud.show_game_over({"score":1460,"distance":245.0,"fish":32,"missions":[],
			"mission_rows":[{"text":"Collect 300 fish in total","current":300,"target":300,"progress":1.0,"done":true},
				{"text":"Run 8,000 m in total","current":8000,"target":8000,"progress":1.0,"done":true},
				{"text":"Jump 40 times in total","current":40,"target":40,"progress":1.0,"done":true}]})
		for frame: int in 6: await get_tree().process_frame
		var status := hud._results_card.find_child("ResultsGoalsStatus",true,false) as Label
		_check(status != null and status.text == "New goals next run"
			and hud._results_mission_labels.is_empty()
			and hud._results_card.find_child("CompletionCheck",true,false) == null,
			"previously completed board shows neutral next-run status without duplicate completion " + str(shape))
		_check(bounds.encloses(hud._results_card.get_global_rect())
			and status.get_visible_line_count() == status.get_line_count(),
			"neutral next-run status and all Results controls fit " + str(shape))
		hud.hide_game_over()
		await get_tree().process_frame
		var game := GameFixture.new()
		viewport.add_child(game)
		game.build_finished = true
		game._presentation_started = true
		game.running = true
		# Match a real touch viewport's floor; raw viewport and usable width
		# differ, which previously made the painted pause plate too narrow.
		LayoutProfile.forced_insets = Vector4(24,24,24,24) if shape.y > shape.x else Vector4.ZERO
		game._toggle_pause()
		for frame: int in 6: await get_tree().process_frame
		var card := game._pause_layer.find_child("PauseCard", true, false) as Control
		_check(card != null and bounds.encloses(card.get_global_rect()), "pause panel fits " + str(shape))
		if shape.y > shape.x:
			_check(card.size.x >= shape.x * 0.735 and card.size.x <= shape.x * 0.745,
				"portrait pause backing uses reference width inside touch safe area " + str(shape))
		for button: Button in card.find_children("*", "Button", true, false):
			_check(bounds.encloses(button.get_global_rect()), "pause control enclosed " + button.accessibility_name + " " + str(shape))
		game._close_pause()
		LayoutProfile.forced_insets = Vector4(-1,-1,-1,-1)
		var chaser := RunnerChaser.new()
		game.add_child(chaser)
		game.chaser = chaser
		chaser._build_catch_spray(load(RunnerHUDArt.POWDER))
		chaser.overrun()
		for fraction: float in [0.5,0.875]:
			chaser.present_overrun(fraction)
			_check(chaser._catch_title.modulate.a >= 0.95
				and bounds.encloses(chaser._catch_title.get_global_rect()), "sustained headline fits " + str(shape))
		for fraction: float in [0.25, 0.5]:
			chaser.present_overrun(fraction)
			var crest := (chaser._catch_snow.position.y + chaser._catch_snow.size.y * RunnerHUDArt.POWDER_CREST) / shape.y
			_check(crest >= 0.68 and crest <= 0.73,
				"painted crest reaches hero foot region before lift " + str(shape) + " / " + str(fraction))
		chaser.present_overrun(0.94)
		_check(is_equal_approx(chaser._catch_mist.color.a,1.0)
			and is_zero_approx(chaser._catch_illustration.modulate.a), "full-screen snow holds before caught illustration " + str(shape))
		chaser.present_overrun(1.0)
		_check(is_zero_approx(chaser.gap) and is_zero_approx(chaser._catch_title.modulate.a)
			and is_equal_approx(chaser._catch_illustration.modulate.a,1.0), "catch ends in complete illustration " + str(shape))
		chaser.reset()
		_check(not chaser._catch_canvas.visible and is_zero_approx(chaser._catch_title.modulate.a),
			"retry clears title and powder " + str(shape))
		game.player = RunnerPlayer.new()
		game.add_child(game.player)
		game.player._visual = PenguinVisual.new()
		game.player.add_child(game.player._visual)
		game.player.state = RunnerPlayer.State.DEAD
		game.player.distance = 245.0
		game.player.set_input_enabled(false)
		game._dead = true
		game._catch_elapsed = 0.14
		game._pending_results = {"score":1460}
		game._advance_catch(0.02)
		_check(game.player._visual.pose == PenguinVisual.Pose.AIR and game.player.state == RunnerPlayer.State.DEAD
			and not game.player._input_enabled and is_equal_approx(game.player.distance,245.0),
			"catch carried pose preserves dead player authority " + str(shape))
		viewport.queue_free()
		await get_tree().process_frame
	# Focused pause controls can enqueue one UI-hover WAV. Stop it before the
	# fixture's immediate shutdown so the dummy audio thread releases playback.
	for audio_player: AudioStreamPlayer in AudioManager._sfx_pool:
		audio_player.stop()
		audio_player.stream = null
	await get_tree().create_timer(0.25).timeout
	print("[runner_end_fidelity] DONE: %d passed, %d failed" % [_passed,_failed])
	get_window().size = original_window_size
	get_tree().quit(1 if _failed > 0 else 0)

func _check_result_goal_inset(hud: RunnerHUD, detail: String) -> void:
	var panel := hud._results_card.find_child("ResultsChallengePanel", true, false) as PanelContainer
	var face := panel.get_theme_stylebox("panel")
	var position := panel.global_position + Vector2(face.get_content_margin(SIDE_LEFT), face.get_content_margin(SIDE_TOP))
	var extent := panel.size - Vector2(face.get_content_margin(SIDE_LEFT) + face.get_content_margin(SIDE_RIGHT),
		face.get_content_margin(SIDE_TOP) + face.get_content_margin(SIDE_BOTTOM))
	var inner := Rect2(position, extent).grow(1.0)
	for name: String in ["ResultsNextGoalHeading", "CompletedMissionText", "ResultsGoalScope", "ResultMissionProgress", "ResultsGoalProgressTrack"]:
		var child := panel.find_child(name, true, false) as Control
		_check(child != null and inner.encloses(child.get_global_rect()), "goal content stays inside painted cream inset " + name + " " + detail)
	_check(panel.find_child("ResultsChallengeHeading", true, false) == null
		and (panel.find_child("ResultsGoalScope", true, false) as Label).text == "ACROSS RUNS",
		"single Next Goal hierarchy keeps cumulative scope " + detail)

func _check(ok: bool, detail: String) -> void:
	if ok: _passed += 1
	else: _failed += 1
	print("[runner_end_fidelity] %s %s" % ["PASS" if ok else "FAIL",detail])

func _check_result_paints(hud: RunnerHUD, detail: String) -> void:
	var panels: Array[Node] = [hud._results_card.find_child("ResultsScorePanel", true, false)]
	panels.append_array(hud._results_card.find_child("ResultsStats", true, false).get_children())
	panels.append_array(hud._results_card.find_child("ResultsCompletedMissions", true, false).get_children())
	var intact := panels.size() == 5
	var portrait := hud._view_size.y >= hud._view_size.x
	var result_unit := hud._view_size.x / 600.0 if portrait else hud._view_size.y / 1560.0
	for panel: Node in panels:
		var face := (panel as Control).get_theme_stylebox("panel")
		if panel.name in ["ResultsScorePanel", "ResultsChallengePanel"]:
			var authored_top := 40.0 if panel.name == "ResultsScorePanel" else 66.0
			intact = intact and face is RunnerHUD.ResultsSnowFace \
				and face.get("texture") is Texture2D \
				and face.get_content_margin(SIDE_TOP) + 0.5 >= authored_top * result_unit
		else:
			intact = intact and face is StyleBoxFlat \
				and (face as StyleBoxFlat).bg_color.a > 0.99 \
				and (face as StyleBoxFlat).corner_radius_top_left <= 20
	_check(intact, "score/challenges keep small snow; stats keep moderate ivory corners " + detail)
	if portrait:
		var unit := result_unit
		var captions_safe := true
		for panel: Node in panels.slice(0, 4):
			var score := panel.name == "ResultsScorePanel"
			var caption := panel.find_child("ResultsScoreCaption" if score else "ResultsStatCaption", true, false) as Label
			var rect := (panel as Control).get_global_rect()
			captions_safe = captions_safe and caption != null
			if caption != null:
				var caption_rect := caption.get_global_rect()
				captions_safe = captions_safe and caption_rect.position.y >= rect.position.y + (12.0 if score else 8.0) * unit \
					and rect.encloses(caption_rect) and caption.get_line_count() == 1
		_check(captions_safe, "portrait SCORE and metric captions fit inset faces " + detail)
