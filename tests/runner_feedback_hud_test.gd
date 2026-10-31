extends Node
## Results keep retry prominent, receipts accurate, and only one page scroll.

var _passes := 0
var _failures := 0
var _review_signals := 0
var _retry_signals := 0

func _ready() -> void:
	var was_touch := GameConfig.force_touch
	var original_window_size := get_window().size
	var original_safe_insets := LayoutProfile.forced_insets
	var viewport := SubViewport.new()
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(viewport)
	var feedback := RunnerFeedback.new()
	feedback.begin_run(380)
	var summary := {"distance":340.0, "fish":12, "fish_banked":42, "score":159, "best":200,
		"missions":["Run 250 m at x2 or better in one run", "Collect 60 fish in one run", "Slide under 8 barriers"],
		"mission_rewards":{"fish":30,"xp":60}, "board":{"pending_next_board":true},
		"feedback":feedback.result(340, {"known":true,"kind":"low"}, true),
		"cosmetic_target":CosmeticTarget.model("hat_beanie", 40, [], {"body":"body_classic"}),
		"run_mode":{"id":"endless"}}
	for shape: Vector2i in [Vector2i(792,1408), Vector2i(800,1733), Vector2i(941,1672), Vector2i(1672,941), Vector2i(1920,1200)]:
		# Geometry-only cases use1:1 physical output; the explicit mapping
		# cases below separately test a smaller window over a larger canvas.
		get_window().size = shape
		viewport.size = shape
		await get_tree().process_frame
		_check(get_window().size == shape, "native fixture physical window matches logical canvas " + str(shape))
		GameConfig.force_touch = shape.y > shape.x
		var hud := RunnerHUD.new()
		viewport.add_child(hud)
		hud.setup()
		hud.set_stats(340, 12, 159, 1, 3, 18)
		hud.set_personal_target({"visible":false,"mode_id":"daily","target_distance":1200.0})
		# Real runs populate/show the challenge panel before layout. Hidden empty
		# containers retain unsorted rectangles; those cannot prove visible overlap.
		hud.set_missions([
			{"id":"distance", "text":"Run 600 m", "current":340, "target":600},
			{"id":"fish", "text":"Collect 80 fish in total", "current":12, "target":80},
			{"id":"jump", "text":"Jump over 15 obstacles", "current":0, "target":15}])
		for frame: int in 3:
			await get_tree().process_frame
		var daily_caption := hud._distance_caption
		_check(daily_caption.text == "DAILY · 1,200 m" and hud._distance_label.text == "340 m",
			"daily caption gives finish while current distance remains live")
		_check(daily_caption.get_visible_line_count() == 1 and daily_caption.get_line_count() == 1
			# Compare parent/child in the same local coordinate space. A941px
			# portrait root introduces fractional scaling, whose separately
			# transformed endpoints can differ by a subpixel roundoff.
			and Rect2(Vector2.ZERO, (daily_caption.get_parent() as Control).size).encloses(daily_caption.get_rect()),
			"daily target caption fully readable inside existing headline")
		_check(hud._mission_panel.is_visible_in_tree() and not hud._headline_column.get_global_rect().intersects(hud._mission_panel.get_global_rect()),
			"daily target does not overlap mission panel")
		await _check_headline_values(hud, "daily " + str(shape))
		hud.set_personal_target({"visible":false,"mode_id":"endless"})
		_check(daily_caption.text == "DISTANCE" and hud._distance_label.text == "340 m",
			"normal run restores original caption without changing current distance")
		hud.cosmetic_target_pressed.connect(func() -> void: _review_signals += 1)
		hud.show_game_over(summary)
		for frame: int in 8:
			await get_tree().process_frame
		var tag := "%dx%d " % [shape.x, shape.y]
		var rect := Rect2(Vector2.ZERO, Vector2(shape))
		_check(hud._results_detail_scroll == null, tag + "no nested results scroll")
		var page_scrolls := hud._game_over.find_children("*", "ScrollContainer", true, false)
		_check(page_scrolls.size() == 1, tag + "only whole-page fallback scroll exists")
		for child: Node in hud._game_over_buttons.get_children():
			_check(rect.encloses((child as Control).get_global_rect()), tag + "action remains in first view: " + (child as Button).text)
		var score_panel := hud._game_over.find_child("ResultsScorePanel", true, false) as Control
		var stats := hud._game_over.find_child("ResultsStats", true, false) as Control
		_check(score_panel.get_global_rect().end.y <= hud._game_over_buttons.get_global_rect().position.y
			and hud._game_over_buttons.get_global_rect().end.y <= stats.get_global_rect().position.y,
			tag + "retry follows score before secondary details")
		var hint := hud._game_over.find_child("ResultsFailureInstruction", true, false) as Label
		_check(hint.text == "Swipe up to jump", tag + "concise action uses accepted game typography")
		_check(hud._game_over.find_child("ResultsDistanceComparison", true, false) == null
			and hud._game_over.find_child("ResultsDailyDate", true, false) == null,
			tag + "repeated date and comparison removed")
		for label: Label in [hint]:
			_check(label.get_line_count() == label.get_visible_line_count()
				and label.get_theme_font_size("font_size") >= 18, tag + "full readable feedback " + String(label.name))
			var card := hud._game_over.find_child("ResultsRunRecap", true, false) as PanelContainer
			_check(card.get_global_rect().encloses(label.get_global_rect()), tag + "feedback within painted card " + String(label.name))
		var receipt := hud._game_over.find_child("ResultsFishBanked", true, false) as Label
		_check(receipt.text == "42" and receipt.accessibility_name == "42 fish banked" and hud._results_mission_labels.size() == 2
			and (hud._game_over.find_child("ResultsChallengePanel", true, false) as Control).accessibility_name.contains("; ".join(summary.missions)), tag + "actual banked rewards and all goals preserved")
		var recap := hud._game_over.find_child("ResultsRunRecap", true, false) as PanelContainer
		_check(hud._game_over.find_child("ResultsRewardReceipt", true, false) == null
			and recap.is_ancestor_of(hint) and recap.is_ancestor_of(receipt), tag + "hint and banked amount share one recap")
		_check(hint.get_theme_font("font") == ExpeditionMenuStyle.display_font()
			and receipt.get_theme_font("font") == ExpeditionMenuStyle.display_font(), tag + "recap uses rounded game type")
		_check_reward_alignment(hud, tag)
		var review := hud._game_over.find_child("ResultsTargetReview", true, false) as Button
		_check(review != null, tag + "target offers explicit wardrobe review")
		if review != null:
			var before := _review_signals
			review.pressed.emit()
			_check(_review_signals == before + 1, tag + "review emits routing only")
		if float(shape.y) / float(shape.x) >= 2.0:
			_check(rect.encloses(hud._results_card.get_global_rect()), tag + "complete results fit portrait page")
			if page_scrolls.size() == 1:
				var page_bar := (page_scrolls[0] as ScrollContainer).get_v_scroll_bar()
				_check(page_bar.max_value <= page_bar.page + 2.0,
					tag + "portrait page needs no scrolling at common size")
		hud.hide_game_over()
		_check(hud._results_detail_scroll == null and hud._results_mode_header == null, tag + "retry clears extended result references")
		hud.free()
		await get_tree().process_frame
	# Output-pixel checks at actual phone widths. The prior 1080-unit scale
	# passed logical geometry while rendering secondary copy around 10-13px.
	for mapping: Dictionary in [
		{"logical": Vector2i(720,1560), "output": Vector2i(360,780)},
		{"logical": Vector2i(800,1733), "output": Vector2i(430,932)},
	]:
		var phone: Vector2i = mapping.output
		get_window().size = phone
		viewport.size = mapping.logical
		var output_ratio := float(phone.x) / float(viewport.size.x)
		GameConfig.force_touch = true
		var phone_hud := RunnerHUD.new()
		viewport.add_child(phone_hud)
		phone_hud.setup()
		phone_hud.set_personal_target({"mode_id":"daily","target_distance":1200.0})
		await _check_headline_values(phone_hud, "phone " + str(phone))
		for completed: bool in [false, true]:
			var rich := summary.duplicate(true)
			rich.run_mode = {"id":"daily", "date":"2026-10-22", "completed":completed}
			rich.feedback = feedback.result(340, {"known":true,"kind":"low"}, true)
			phone_hud.show_game_over(rich)
			for frame: int in 6: await get_tree().process_frame
			var tag := "%dx%d daily %s" % [phone.x, phone.y, "complete" if completed else "failed"]
			var title := phone_hud._game_over.find_child("ResultsOutcomeTitle", true, false) as Label
			var body := phone_hud._game_over.find_child("ResultsFishBanked", true, false) as Label
			var caption := phone_hud._game_over.find_child("ResultsStatCaption", true, false) as Label
			var score := phone_hud._game_over.find_child("ResultsScorePanel", true, false) as Control
			var score_number := score.find_children("*", "Label", true, false)[1] as Label
			_check(title.get_theme_font_size("font_size") * output_ratio >= 26 and title.get_theme_font_size("font_size") * output_ratio <= 36
				and body.get_theme_font_size("font_size") * output_ratio >= 18
				and caption.get_theme_font_size("font_size") * output_ratio >= 16
				and score_number.get_theme_font_size("font_size") * output_ratio >= 55,
				tag + " readable output-pixel title/body/metrics/score")
			var page := phone_hud._game_over.find_children("*", "ScrollContainer", true, false)
			var bounds := Rect2(Vector2.ZERO, Vector2(viewport.size))
			_check(page.size() == 1 and bounds.encloses(phone_hud._results_card.get_global_rect())
				and bounds.encloses(phone_hud._game_over_buttons.get_global_rect()),
				tag + " whole results and retry fit without nested scroll")
			if page.size() == 1:
				var page_bar := (page[0] as ScrollContainer).get_v_scroll_bar()
				_check(page_bar.max_value <= page_bar.page + 2.0, tag + " no page scroll")
			_check_daily_ice_heading(phone_hud, output_ratio, tag)
			_check_reward_alignment(phone_hud, tag)
			phone_hud.hide_game_over()
		# Match the shipping Daily-success capture: one completed chip plus an
		# unfinished goal, record badge, and iPhone15ProMax simulated safe area.
		# Three completed chips without that next-goal row missed this overflow.
		var device_insets := LayoutProfile.scale_safe_insets(Vector4(0,59,0,34),
			Vector2(430,932), Vector2(viewport.size))
		LayoutProfile.forced_insets = Vector4(24, maxf(device_insets.y,24), 24, maxf(device_insets.w,24))
		phone_hud.show_game_over({"distance":1200.0,"fish":12,"fish_banked":12,
			"score":1950,"best":1600,"is_new_best":true,"missions":["Run 600 m in total"],
			"mission_rows":[
				{"text":"Run 600 m in total","current":600,"target":600,"progress":1.0,"done":true},
				{"text":"Collect 80 fish in total","current":18,"target":80,"progress":18.0/80.0,"done":false},
				{"text":"Jump over 15 obstacles in total","current":0,"target":15,"progress":0.0,"done":false}],
			"mission_rewards":{"fish":0,"xp":0},"board":{"completed":1,"total":3,"pending_next_board":false},
			"run_mode":{"id":"daily","date":"2026-10-22","completed":true}})
		for frame: int in 8: await get_tree().process_frame
		var success_page := phone_hud._game_over.find_children("*", "ScrollContainer", true, false)[0] as ScrollContainer
		var success_bar := success_page.get_v_scroll_bar()
		_check(not success_bar.is_visible_in_tree() and success_bar.max_value <= success_bar.page + 0.1,
			"daily record plus completed chip and next goal needs no scrollbar with simulated phone safe area " + str(phone))
		_check(phone_hud._results_card.get_global_rect().end.y <=
			viewport.size.y - LayoutProfile.forced_insets.w - 16.0,
			"full Daily success card clears reserved bottom safe area " + str(phone))
		_check_daily_ice_heading(phone_hud, output_ratio, "safe-area success " + str(phone))
		phone_hud.free()
		LayoutProfile.forced_insets = original_safe_insets
		await get_tree().process_frame
	viewport.size = Vector2i(1920,1080)
	GameConfig.force_touch = false
	get_window().size = Vector2i(1280,720)
	await get_tree().process_frame
	var desktop_hud := RunnerHUD.new()
	viewport.add_child(desktop_hud)
	desktop_hud.setup()
	var rebound := summary.duplicate(true)
	rebound.feedback = {"cause":RunnerFeedback.failure_model({"known":true,"kind":"low"}, false, {"jump":"J"})}
	desktop_hud.show_game_over(rebound)
	for frame: int in 6: await get_tree().process_frame
	_check((desktop_hud._game_over.find_child("ResultsFailureInstruction", true, false) as Label).text == "Press J to jump"
		and desktop_hud._game_over.find_child("ResultsFailureGesture", true, false) == null,
		"desktop recap preserves actual rebound label and does not show swipe art")
	_check_desktop_reference_type(desktop_hud, "endless completed")
	for mode: Dictionary in [{"id":"daily", "completed":false}, {"id":"daily", "completed":true}, {"id":"endless"}]:
		desktop_hud.hide_game_over()
		var next_goal := rebound.duplicate(true)
		next_goal.run_mode = mode
		next_goal.missions = []
		next_goal.mission_rows = [{"text":"Run 600 m in total", "current":37, "target":600, "progress":37.0/600.0, "done":false}]
		desktop_hud.show_game_over(next_goal)
		for frame: int in 6: await get_tree().process_frame
		_check_desktop_reference_type(desktop_hud, str(mode))
		if mode.id == "daily":
			_check_daily_ice_heading(desktop_hud, 1280.0 / 1920.0, str(mode))
		else:
			_check(desktop_hud._game_over.find_child("ResultsDailyIceTitle", true, false) == null,
				"endless keeps original live heading without Daily Trail art")
	desktop_hud.free()
	get_window().size = Vector2i(430,932)
	await get_tree().process_frame
	viewport.size = Vector2i(800,1733)
	GameConfig.force_touch = true
	var daily_hud := RunnerHUD.new()
	viewport.add_child(daily_hud)
	daily_hud.setup()
	daily_hud.restart_pressed.connect(func() -> void: _retry_signals += 1)
	feedback.begin_run(1200, {"id":"daily"})
	summary.feedback = feedback.result(1200, {}, true)
	summary.run_mode = {"id":"daily", "date":"2026-10-20", "completed":true}
	summary.distance = 1200.0
	summary.is_new_best = true
	daily_hud.show_game_over(summary)
	for frame: int in 8:
		await get_tree().process_frame
	var title := daily_hud._game_over.find_child("ResultsOutcomeTitle", true, false) as Label
	_check(title.text == "DAILY TRAIL" and not daily_hud._results_title.visible, "daily result has compact live heading")
	_check(daily_hud._game_over.find_child("ResultsFailureHeading", true, false) == null,
		"daily finish never invents a collision cause or repeats distance")
	_check((daily_hud._game_over.find_child("ResultsScoreCaption", true, false) as Label).text == "DAILY SCORE",
		"daily score clearly separate from endless record")
	var retry := daily_hud._game_over_buttons.get_child(0) as Button
	var retry_copy := retry.get_node("IllustratedAction").get_child(1) as Label
	_check(retry_copy.text == "RETRY TRAIL" and retry.accessibility_name == "RETRY TRAIL",
		"daily retry visible and accessible captions keep trail intent")
	retry.pressed.emit()
	_check(_retry_signals == 1, "daily retry invokes the run restart signal")
	var labels := daily_hud._game_over.find_children("*", "Label", true, false)
	var has_daily_best := false
	var has_normal_pb := false
	for node: Node in labels:
		has_daily_best = has_daily_best or (node as Label).text == "DAILY BEST"
		has_normal_pb = has_normal_pb or (node as Label).text == "New Personal Best"
	_check(has_daily_best and not has_normal_pb, "daily result does not claim normal personal best")
	summary.run_mode.completed = false
	daily_hud.show_game_over(summary)
	_check((daily_hud._game_over.find_child("ResultsOutcomeTitle", true, false) as Label).text == "DAILY TRAIL"
		and daily_hud._game_over.find_child("ResultsDailyHeadingPanel", true, false) == null,
		"daily failure has compact title without giant retry banner")
	daily_hud.set_personal_target({"visible":true,"best_distance":380,"label":"Distance best"})
	_check("380 metres" in daily_hud._distance_label.accessibility_name, "existing distance readout exposes target accessibly")
	daily_hud.set_personal_target({"visible":false})
	_check(not "380" in daily_hud._distance_label.accessibility_name, "fresh run clears prior accessible target")
	viewport.free()
	GameConfig.force_touch = was_touch
	get_window().size = original_window_size
	await get_tree().process_frame
	print("[runner_feedback_hud] DONE: %d passed, %d failed" % [_passes, _failures])
	get_tree().quit(0 if _failures == 0 else 1)


func _check_headline_values(hud: RunnerHUD, tag: String) -> void:
	# Actual owner case plus long live values. This checks painted content,
	# glyph width and both stat-group centres, not merely parent enclosure.
	for values: Array in [[60,433], [1200,99999], [999999,999999999], [1000000000,1000000000]]:
		hud.set_stats(float(values[0]), 15, int(values[1]), 1, 3, 18)
		hud._tick_score(10.0)
		for frame: int in 3: await get_tree().process_frame
		var panel := hud._top_box.get_parent() as PanelContainer
		var style := panel.get_theme_stylebox("panel")
		var painted := panel.get_global_rect()
		var ratio := panel.get_global_transform().get_scale()
		var ink := Rect2(painted.position + Vector2(style.get_content_margin(SIDE_LEFT), style.get_content_margin(SIDE_TOP)) * ratio,
			painted.size - Vector2(style.get_content_margin(SIDE_LEFT) + style.get_content_margin(SIDE_RIGHT),
			style.get_content_margin(SIDE_TOP) + style.get_content_margin(SIDE_BOTTOM)) * ratio)
		for label: Label in [hud._distance_label, hud._score_label, hud._distance_caption]:
			var text_width := label.get_theme_font("font").get_string_size(label.text,
				HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("font_size")).x
			_check(text_width <= label.size.x + 1.0 and label.get_line_count() == 1,
				tag + " complete headline text fits without clipping: " + label.text)
			_check(ink.grow(1.0).encloses(label.get_global_rect()),
				tag + " headline ink stays inside paint-safe margins: " + label.text)
		if not hud._top_box.vertical:
			var distance_stack := hud._distance_label.get_parent() as Control
			var score_stack := hud._score_label.get_parent() as Control
			_check(absf(distance_stack.get_global_rect().get_center().y - score_stack.get_global_rect().get_center().y) <= 1.0,
				tag + " distance and score groups vertically centred together")
		_check(hud._score_label.accessibility_description == RunnerHUD.group_digits(int(values[1])) + " points"
			and hud._distance_label.accessibility_description == RunnerHUD.group_digits(int(values[0])) + " m travelled",
			tag + " compact values retain exact accessible amounts")
		_check(hud._score_label.get_theme_font_size("font_size") == maxi(int(66 * hud._hud_scale), 1),
			tag + " extreme score keeps reference type size")
		hud.set_stats(340, 12, 159, 1, 3, 18)
		hud._tick_score(10.0)
	var rows := [{"id":"fish_total","kind":RunnerMissions.Kind.FISH_TOTAL,
		"text":"Collect 150 fish in total","target":150,"current":150,"progress":1.0,"done":true,"scope":"Across runs"}]
	hud.set_missions(rows)
	_check(hud._mission_labels[0].text == "150 fish total" and hud._mission_marks[0].visible,
		tag + " completed cumulative fish row cannot be mistaken for current-run count")
	for frame: int in 4: await get_tree().process_frame
	_check(not hud._mission_footers[0].visible,
		tag + " completed challenge removes empty scope and count footer")
	hud.set_missions([])

func _check_daily_ice_heading(hud: RunnerHUD, output_ratio: float, tag: String) -> void:
	var label := hud._game_over.find_child("ResultsOutcomeTitle", true, false) as Label
	var art := hud._game_over.find_child("ResultsDailyIceTitle", true, false) as TextureRect
	_check(art != null and art.is_visible_in_tree() and art.texture is AtlasTexture,
		"daily icy title uses native transparent artwork " + tag)
	if art == null or not art.texture is AtlasTexture: return
	var title := art.texture as AtlasTexture
	_check(title.atlas.resource_path == "res://assets/art/ui/runner/daily_trail_title_v3.png"
		and title.region == Rect2(40,80,2115,595) and title.atlas.get_size() == Vector2(2172,724),
		"daily title preserves original and trims only transparent canvas " + tag)
	_check(label.text == "DAILY TRAIL" and label.accessibility_name == "Daily Trail"
		and is_zero_approx(label.self_modulate.a) and is_equal_approx(art.modulate.a, 1.0),
		"daily title retains native semantics without duplicate plain lettering " + tag)
	var fit := minf(art.size.x / title.get_width(), art.size.y / title.get_height())
	var painted := title.get_size() * fit * output_ratio
	var portrait := hud._view_size.y >= hud._view_size.x
	_check(painted.y >= (60.0 if portrait else 65.0)
		and painted.x >= (240.0 if portrait else 260.0)
		and is_equal_approx(painted.x / painted.y, 2115.0 / 595.0)
		and label.get_global_rect().encloses(art.get_global_rect())
		and Rect2(Vector2.ZERO,hud._view_size).encloses(label.get_global_rect()),
		"daily ice lettering remains readable and inset at physical size %s (painted%s)" % [tag, painted])


func _check_desktop_reference_type(hud: RunnerHUD, tag: String) -> void:
	var ratio := float(get_window().size.x) / hud._view_size.x
	_check(get_window().size == Vector2i(1280,720), "desktop reference physical window1280x720 " + tag)
	for name: String in ["ResultsFailureHeading", "ResultsRecapHeading", "ResultsBankedCaption",
			"ResultsNextGoalHeading", "ResultsChallengeHeading", "ResultsGoalScope", "ResultsFailureInstruction",
			"ResultMissionProgress", "ResultsFishBanked"]:
		var label := hud._results_card.find_child(name, true, false) as Label
		if label == null: continue
		var floor_px := 28.0 if name == "ResultsFishBanked" else (18.0 if name in ["ResultsFailureInstruction", "ResultMissionProgress"] else 12.0)
		_check(label.get_theme_font_size("font_size") * ratio >= floor_px,
			"desktop output-pixel reference floor " + name + " " + tag)
		_check(label.get_visible_line_count() == label.get_line_count(), "desktop full reference text " + name + " " + tag)
	for label: Label in hud._results_mission_labels:
		_check(label.get_theme_font_size("font_size") * ratio >= 18.0,
			"desktop goal/chip matches18px reference " + tag)
	var bounds := Rect2(Vector2.ZERO, hud._view_size)
	var page := hud._game_over.find_children("*", "ScrollContainer", true, false)
	_check(bounds.encloses(hud._results_card.get_global_rect()) and page.size() == 1
		and (page[0] as ScrollContainer).get_v_scroll_bar().max_value <= (page[0] as ScrollContainer).get_v_scroll_bar().page + 2.0,
		"desktop reference type retains complete first-view Results without scrolling " + tag)
	_check_reward_alignment(hud, "desktop reference " + tag)


func _check_reward_alignment(hud: RunnerHUD, tag: String) -> void:
	var optical := hud._game_over.find_child("ResultsBankedOpticalRow", true, false) as Control
	var fish: Rect2 = optical.get_meta("fish_ink_rect", Rect2())
	var count: Rect2 = optical.get_meta("number_ink_rect", Rect2())
	var caption := hud._game_over.find_child("ResultsBankedCaption", true, false) as Label
	_check(fish.has_area() and count.has_area() and absf(fish.get_center().y - count.get_center().y) <= 1.0
		and fish.end.x + 1.0 < count.position.x, tag + "visible fish and numeral share optical center without overlap")
	var pair := fish.merge(count)
	_check(absf(pair.get_center().x - optical.size.x * 0.5) <= 1.0
		and absf(caption.get_global_rect().get_center().x - optical.get_global_rect().get_center().x) <= 1.0,
		tag + "BANKED centered under complete fish/count unit")
	var recap := hud._game_over.find_child("ResultsRunRecap", true, false) as Control
	_check(recap.get_global_rect().encloses(Rect2(optical.global_position + pair.position, pair.size)),
		tag + "actual reward ink stays within recap")

func _check(ok: bool, message: String) -> void:
	_passes += 1 if ok else 0
	_failures += 0 if ok else 1
	print("[runner_feedback_hud] %s %s" % ["PASS" if ok else "FAIL", message])
