extends Node
## Compact completion receipts preserve full accessible objectives and reachable actions.

var _passes := 0
var _failures := 0

func _ready() -> void:
	var original_window_size := get_window().size
	var original_touch := GameConfig.force_touch
	# Headless OS windows report a 64x64 placeholder, not a supported game
	# output. Start at the shipped 1600x900 desktop window before creating UI;
	# the explicit 1280x720 case below preserves smaller-window coverage.
	get_window().size = Vector2i(1600, 900)
	GameConfig.force_touch = false
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1920, 1080)
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(viewport)
	var hud := RunnerHUD.new()
	viewport.add_child(hud)
	hud.setup()
	var missions := PackedStringArray(["Run 250 m at x2 or better in one run", "Collect 60 fish in one run", "Slide under 8 barriers"])
	var captions := PackedStringArray(["RUN 250 m", "60 FISH THIS RUN"])
	hud.show_game_over({"distance":363.0, "fish":27, "score":1038,
		"best":6692, "missions":missions})
	var original: Array[Label] = hud._results_mission_labels.duplicate()
	for mapping: Dictionary in [
		{"logical":Vector2i(1920,1080), "output":Vector2i(1600,900)},
		{"logical":Vector2i(1920,1080), "output":Vector2i(1280,720)},
		{"logical":Vector2i(1080,1920), "output":Vector2i(540,960)},
		{"logical":Vector2i(792,1408), "output":Vector2i(360,640)},
	]:
		var shape: Vector2i = mapping.logical
		get_window().size = mapping.output
		viewport.size = shape
		GameConfig.force_touch = shape.y > shape.x
		hud._relayout()
		for frame: int in 6:
			await get_tree().process_frame
		var tag := "%s at %s " % [shape, mapping.output]
		var ratio := float(mapping.output.x) / float(shape.x)
		_check(hud._results_mission_labels == original, tag + "rotation preserves receipt nodes")
		_check(hud._results_mission_labels.size() == 2, tag + "completed board uses two compact visible chips")
		var panel := hud._game_over.find_child("ResultsChallengePanel", true, false) as Control
		_check(panel.accessibility_name == "Completed goals: " + "; ".join(missions),
			tag + "all three full completed objectives retained accessibly")
		var heading := panel.find_child("ResultsChallengeHeading", true, false) as Label
		_check(heading != null and heading.text == "3 GOALS CLEARED",
			tag + "completion count includes the third condensed objective")
		for i: int in 2:
			var label := hud._results_mission_labels[i]
			_check(label.text == captions[i] and label.accessibility_name == "Goal completed: " + missions[i],
				tag + "compact caption retains objective identity and complete accessible wording %d" % i)
			_check(label.get_theme_font_size("font_size") >= 20
				and label.get_theme_font_size("font_size") * ratio >= (14.0 if shape.y > shape.x else 18.0),
				tag + "completion chip remains readable at displayed output %d" % i)
			_check(label.get_visible_line_count() == label.get_line_count()
				and label.text_overrun_behavior == TextServer.OVERRUN_NO_TRIMMING,
				tag + "all compact caption lines visible %d" % i)
			var chip := label.get_parent() as Control
			_check(chip.get_global_rect().encloses(label.get_global_rect())
				and panel.get_global_rect().encloses(chip.get_global_rect()),
				tag + "chip and full caption stay inside painted completion panel %d" % i)
		_check(panel.find_children("*", "ProgressBar", true, false).is_empty(),
			tag + "completed receipt cannot imply remaining challenge progress")
		_check_actions(hud, shape, tag)
	var share_btn := hud._game_over.find_child("ResultsShareButton", true, false) as Button
	_check(share_btn != null and share_btn.visible and share_btn.pressed.get_connections().size() > 0,
		"results card mounts connected Share Run button")
	if share_btn != null:
		var recap := hud._game_over.find_child("ResultsRunRecap", true, false) as Control
		_check(recap != null and recap.get_global_rect().encloses(share_btn.get_global_rect()),
			"Share Run button stays cleanly enclosed inside ResultsRunRecap")
		share_btn.pressed.emit()
	# Progress belongs to an unfinished objective. A completed chip must never
	# borrow the next goal's counter or imply that a per-run attempt carries over.
	hud.show_game_over({"score":100, "missions":[], "mission_rows":[{
		"text":"Jump over 15 obstacles in total", "current":9, "target":15,
		"progress":0.6, "done":false, "per_run":false}]})
	for frame: int in 6: await get_tree().process_frame
	var next_panel := hud._game_over.find_child("ResultsChallengePanel", true, false) as Control
	var next_heading := next_panel.find_child("ResultsNextGoalHeading", true, false) as Label
	var next_count := next_panel.find_child("ResultMissionProgress", true, false) as Label
	var bars := next_panel.find_children("*", "ProgressBar", true, false)
	_check(next_heading.text == "NEXT GOAL" and next_count.text == "9 / 15"
		and bars.size() == 1 and is_equal_approx((bars[0] as ProgressBar).value, 0.6),
		"unfinished objective alone retains truthful carried progress")
	_check(hud._results_mission_labels.size() == 1
		and hud._results_mission_labels[0].accessibility_name == "Jump over 15 obstacles in total",
		"unfinished objective retains full accessible scope")
	hud.show_game_over({"score":100, "missions":[]})
	_check(hud._results_mission_labels.is_empty(), "empty summary has no false completed receipt")
	hud.hide_game_over()
	_check(hud._results_mission_labels.is_empty(), "retry clears result label references")
	viewport.free()
	get_window().size = original_window_size
	GameConfig.force_touch = original_touch
	await get_tree().process_frame
	print("[runner_results_rows] DONE: %d passed, %d failed" % [_passes, _failures])
	get_tree().quit(0 if _failures == 0 else 1)

func _check_actions(hud: RunnerHUD, shape: Vector2i, tag: String) -> void:
	var bounds := Rect2(Vector2.ZERO, Vector2(shape))
	var score := hud._game_over.find_child("ResultsScorePanel", true, false) as Control
	var stats := hud._game_over.find_child("ResultsStats", true, false) as Control
	_check(score.get_global_rect().end.y <= hud._game_over_buttons.get_global_rect().position.y
		and hud._game_over_buttons.get_global_rect().end.y <= stats.get_global_rect().position.y,
		tag + "retry follows score before secondary detail")
	for child: Node in hud._game_over_buttons.get_children():
		var button := child as Button
		var fits := bounds.encloses(button.get_global_rect())
		if not fits:
			print("[runner_results_rows] action geometry " + JSON.stringify({
				"case":tag, "action":button.accessibility_name, "button":str(button.get_global_rect()),
				"buttons":str(hud._game_over_buttons.get_global_rect()),
				"card":str(hud._results_card.get_global_rect()),
				"card_minimum":str(hud._results_card.get_combined_minimum_size()),
				"window":str(get_window().size), "viewport":str(shape)}))
		_check(fits, tag + "action fully visible " + button.accessibility_name)
		_check(button.pressed.get_connections().size() > 0,
			tag + "visible action remains connected " + button.accessibility_name)

func _check(ok: bool, message: String) -> void:
	if ok:
		_passes += 1
	else:
		_failures += 1
	print("[runner_results_rows] %s %s" % ["PASS" if ok else "FAIL", message])
