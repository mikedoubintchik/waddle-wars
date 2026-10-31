extends Node
## Layout/receipt contracts in isolated test data; screenshots are reviewed separately.
class CameraFixture:
	extends RunnerGame
	func _ready() -> void: pass
	func _process(_delta: float) -> void: pass

var passed := 0
var failed := 0

func check(label: String, condition: bool, detail: String = "") -> void:
	if condition: passed += 1
	else:
		failed += 1
		push_error("[repeat-play-ui] " + label + " " + detail)

func settle() -> void:
	for index: int in 5: await get_tree().process_frame

func luminance(color: Color) -> float:
	var linear := color.srgb_to_linear()
	return linear.r * 0.2126 + linear.g * 0.7152 + linear.b * 0.0722

func _ready() -> void:
	var original_window_size := get_window().size
	get_window().size = Vector2i(800, 1733)
	await get_tree().process_frame
	var viewport := SubViewport.new()
	viewport.size = Vector2i(800, 1733)
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(viewport)
	var hud := RunnerHUD.new()
	viewport.add_child(hud)
	hud.setup()
	var rows: Array = [
		{"id":"dist_total", "text":"Run 600 m in total", "current":340, "target":600, "progress":340.0/600.0, "done":false, "scope":"Across runs"},
		{"id":"fish_total", "text":"Collect 80 fish in total", "current":12, "target":80, "progress":0.15, "done":false, "scope":"Across runs"},
		{"id":"jump_total", "text":"Jump 15 times in total", "current":15, "target":15, "progress":1.0, "done":true, "scope":"Across runs"}]
	hud.set_missions(rows)
	hud.show_message("GO!")
	await settle()
	var backing := hud._start_card.get_node("StartTextBacking") as Panel
	var face := backing.get_theme_stylebox("panel") as StyleBoxFlat
	var ink := hud._objective_label.get_theme_color("font_color")
	var contrast := (luminance(face.bg_color) + 0.05) / (luminance(ink) + 0.05)
	check("start normal text contrast at least 4.5", contrast >= 4.5, str(contrast))
	check("start background fully opaque", is_equal_approx(face.bg_color.a, 1.0))
	check("start label and objective have separate layout bounds", not hud._start_label.get_global_rect().intersects(hud._objective_label.get_global_rect()))
	check("objective stays within opaque backing", backing.get_global_rect().encloses(hud._objective_label.get_global_rect()))
	check("start remains steady", hud._start_card.scale == Vector2.ONE and hud._start_card.modulate == Color.WHITE)
	var design_to_phone := 430.0 / 1080.0
	check("phone objective at least 18 CSS px at narrow360 width", hud._objective_label.get_theme_font_size("font_size") * 360.0 / 1080.0 >= 18)
	check("phone goal at least 15 CSS px", hud._mission_labels[0].get_theme_font_size("font_size") * design_to_phone >= 15)
	check("phone progress at least 14 CSS px", hud._mission_pcts[0].get_theme_font_size("font_size") * design_to_phone >= 14)
	check("phone shows all three challenges", hud._mission_rows[0].get_parent().visible and hud._mission_rows[1].get_parent().visible and hud._mission_rows[2].get_parent().visible)
	for actual_count: int in [109, 340, 599]:
		rows[0].current = actual_count
		hud.set_missions(rows)
		await settle()
		var scope := hud._mission_next_labels[0]
		var counter := hud._mission_pcts[0]
		check("phone omits redundant scope while preserving exact count %d" % actual_count,
			not scope.visible and counter.text == "%d / 600" % actual_count)

	rows[0].done = true
	hud.set_missions(rows)
	check("completion retains all board rows without a scope marker", hud._mission_rows[0].get_parent().visible and hud._mission_rows[1].get_parent().visible and not hud._mission_next_labels[1].visible)
	hud._set_danger(true)
	hud._veil_base = 0.3
	for step: int in 12:
		hud._tick_danger(0.1)
		check("urgent warning remains opaque %d" % step, hud._gauge_tag.modulate.a == 1.0)
	var warning_ink := hud._gauge_tag.get_theme_color("font_color")
	check("urgent text contrast at least 4.5", (luminance(Color("fff7e6")) + 0.05) / (luminance(warning_ink) + 0.05) >= 4.5)
	var saved := SaveManager.data.duplicate(true)
	hud.show_game_over({"score":159,"distance":340,"fish":12,"fish_banked":10,"best":159,"is_new_best":true,
		"missions":["Jump 15 times in total"],"mission_rows":rows,
		"board":{"completed":2,"total":3,"fish_reward":25,"xp_reward":120,"pending_next_board":false},
		"mission_rewards":{"fish":0,"xp":0,"stars":0}})
	await settle()
	check("results clear initial start plaque", not hud._start_card.visible)
	check("results show actual banked amount", hud._game_over.find_child("ResultsFishBanked", true, false).text == "10"
		and hud._game_over.find_child("ResultsFishBanked", true, false).accessibility_name == "10 fish banked")
	check("results show next goal with completed goal", hud._game_over.find_child("ResultsNextGoalHeading", true, false) != null and hud._results_mission_labels.size() == 2)
	check("results are read-only", SaveManager.data == saved)
	check("phone mission labels at least 15 CSS px", hud._results_mission_labels[0].get_theme_font_size("font_size") * 430.0 / 800.0 >= 15)
	check("results and retry promote same first unfinished goal", hud._results_mission_labels[1].text == String(rows[1].text).trim_suffix(" in total")
		and hud._results_mission_labels[1].accessibility_name == rows[1].text)
	for shape: Vector2i in [Vector2i(800,1733), Vector2i(1920,1200), Vector2i(1920,1080)]:
		# A SubViewport has no physical window. Synchronize its1:1 geometry
		# fixture so output-font floors never use the unrelated launcher size.
		get_window().size = shape
		await get_tree().process_frame
		check("receipt fixture physical window matches canvas %s" % shape, get_window().size == shape)
		viewport.size = shape
		hud._relayout()
		await settle()
		for child: Button in hud._game_over_buttons.get_children():
			if not Rect2(Vector2.ZERO,Vector2(shape)).encloses(child.get_global_rect()):
				print("[repeat-play-ui] receipt_geometry ", JSON.stringify({"window":str(get_window().size),
					"canvas":str(shape), "card":str(hud._results_card.get_global_rect()),
					"action":child.accessibility_name, "action_rect":str(child.get_global_rect()),
					"output_scale":hud._results_output_scale()}))
			check("dense receipt action stays firstview %s %s" % [shape,child.text], Rect2(Vector2.ZERO,Vector2(shape)).encloses(child.get_global_rect()))
	var per_run := [{"id":"fish_run","text":"Collect 30 fish in one run","current":25,"target":30,"progress":25.0/30.0,"done":false,"per_run":true}]
	hud.show_game_over({"score":10,"fish":0,"missions":[],"mission_rows":per_run})
	await settle()
	check("single-run retry target does not promise carried progress", hud._game_over.find_child("ResultMissionProgress", true, false).text == "0 / 30"
		and hud._game_over.find_child("ResultsNextGoalHeading", true, false).text == "NEXT RUN"
		and hud._game_over.find_child("ResultsGoalScope", true, false).text == "THIS RUN")
	viewport.size = Vector2i(1920, 1200)
	hud._relayout()
	await settle()
	var visible_goals := 0
	for row: Control in hud._mission_rows:
		if row.get_parent().visible: visible_goals += 1
	check("desktop retains all three challenges", visible_goals == 3)
	hud.set_guidance({"visible":true, "title":"Jump over the ridge", "instruction":"Press Space", "progress":"2/3", "can_skip":true})
	check("guidance takes priority over mission panel", not hud._mission_panel.visible)
	hud.set_missions(rows)
	check("mission refresh does not compete with guidance", not hud._mission_panel.visible)
	hud.set_guidance({"visible":false})
	check("mission returns after guidance", hud._mission_panel.visible)
	hud.hide_game_over()
	var prior_motion: Variant = SettingsManager.get_setting("accessibility", "reduced_flashing")
	SettingsManager.settings["accessibility"]["reduced_flashing"] = true
	var game := CameraFixture.new()
	add_child(game)
	game.player = RunnerPlayer.new()
	game.add_child(game.player)
	game.camera = Camera3D.new()
	game.add_child(game.camera)
	game._layout = LayoutProfile.for_view_size(Vector2(800, 1733))
	for hero_height: float in [0.0, 1.2]:
		game._camera_hero_height = hero_height
		game._intro_t = 1.0
		game._place_camera(0.0, true)
		var transform := game.camera.transform
		var fov := game.camera.fov
		game._intro_t = 0.0
		game._place_camera(0.0, true)
		check("reduced motion removes intro camera translation and FOV %s" % hero_height,
			game.camera.transform.is_equal_approx(transform) and is_equal_approx(game.camera.fov, fov))
	check("initial instruction reading window at least three seconds", RunnerGame.COUNTDOWN_TIME >= 3.0)
	SettingsManager.settings["accessibility"]["reduced_flashing"] = prior_motion
	game.queue_free()
	viewport.queue_free()
	await settle()
	get_window().size = original_window_size
	print("[repeat-play-ui] %d passed, %d failed" % [passed, failed])
	get_tree().quit(1 if failed else 0)
