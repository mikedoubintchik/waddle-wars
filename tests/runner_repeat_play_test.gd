extends Node
## Isolated real domain feeds and disk reloads. No claimed human retention test.
const Missions = preload("res://scripts/runner/runner_missions.gd")
const Pacing = preload("res://scripts/runner/runner_mission_pacing.gd")
var passed := 0
var failed := 0
var writes := 0


func _ready() -> void:
	var identity := String(ProjectSettings.get_setting("application/config/custom_user_dir_name", ""))
	if not ProjectSettings.get_setting("application/config/use_custom_user_dir", false) \
		or not identity.begins_with("waddle-wars-tests-"):
		push_error("runner-repeat-play requires isolated waddle-wars-tests-* data")
		get_tree().quit(2)
		return
	SaveManager.save_written.connect(func() -> void: writes += 1)
	_test_mission_row_comparison()
	_test_three_boards()
	_test_fallbacks_and_later_boards()
	_test_legacy_migration()
	_test_migration_boundaries()
	_test_easy_board_calibration()
	_test_reward_receipt()
	_test_fish_pickup_accounting()
	_test_jump_before_slide_order()
	print("[runner-repeat-play] %d/%d passed" % [passed, passed + failed])
	get_tree().quit(1 if failed else 0)


func _same_mission_row(actual: Variant, expected: Dictionary) -> bool:
	# Persistence stores targets/counts as floats. Require every key and exact value,
	# allowing only equivalent int/float representations of numeric fields.
	if not actual is Dictionary or actual.size() != expected.size():
		return false
	for key: Variant in expected:
		if not actual.has(key):
			return false
		var expected_value: Variant = expected[key]
		var actual_value: Variant = actual[key]
		if typeof(expected_value) in [TYPE_INT, TYPE_FLOAT]:
			if not typeof(actual_value) in [TYPE_INT, TYPE_FLOAT] or actual_value != expected_value:
				return false
		elif typeof(actual_value) != typeof(expected_value) or actual_value != expected_value:
			return false
	return true


func _test_mission_row_comparison() -> void:
	var expected := {"id": "fish_total", "target": 300, "progress": 300,
		"done": true, "param": "", "mult": 0}
	var persisted := expected.duplicate(true)
	persisted.target = 300.0
	persisted.progress = 300.0
	check("row comparison accepts exact numeric storage equivalence", _same_mission_row(persisted, expected))
	var changed := {"id": "jump_total", "target": 301, "progress": 301,
		"done": false, "param": "future", "mult": 1}
	for key: String in changed:
		var altered := persisted.duplicate(true)
		altered[key] = changed[key]
		check("row comparison detects changed " + key, not _same_mission_row(altered, expected))
	var missing := persisted.duplicate(true)
	missing.erase("id")
	check("row comparison rejects missing keys", not _same_mission_row(missing, expected))
	var extra := persisted.duplicate(true)
	extra.future = true
	check("row comparison rejects extra keys", not _same_mission_row(extra, expected))
	for invalid: Variant in ["300", true]:
		var malformed := persisted.duplicate(true)
		malformed.target = invalid
		check("row comparison rejects numeric lookalike type %d" % typeof(invalid),
			not _same_mission_row(malformed, expected))
	var future := expected.duplicate(true)
	future.future = "unchanged"
	var changed_future := future.duplicate(true)
	changed_future.future = "changed"
	check("row comparison detects unknown field changes", not _same_mission_row(changed_future, future))


func _same_mission_board(actual: Variant, expected: Array) -> bool:
	if not actual is Array or actual.size() != expected.size():
		return false
	for index: int in expected.size():
		if not _same_mission_row(actual[index], expected[index]):
			return false
	return true


func check(label: String, condition: bool) -> void:
	if condition:
		passed += 1
	else:
		failed += 1
		push_error("[runner-repeat-play] " + label)


func reset() -> void:
	SaveManager.data = SaveManager.default_save()
	SaveManager.data[Missions.SAVE_KEY_PACING] = Missions.PACING_VERSION
	SaveManager._dirty = false
	writes = 0


func load_missions() -> RunnerMissions:
	var missions := Missions.new()
	missions.load_state()
	return missions


func legacy_board() -> Array:
	return [
		{"id": "dist_total", "target": 8000, "progress": 1000.0, "done": false, "param": "", "mult": 0},
		{"id": "fish_total", "target": 300, "progress": 90.0, "done": false, "param": "", "mult": 0},
		{"id": "jump_total", "target": 40, "progress": 18.0, "done": false, "param": "", "mult": 0},
	]


func historical_starter(stars: int, action: String, version: int = 3) -> Array:
	var board := Pacing.starter_board(stars, PackedStringArray())
	board[2].id = action
	var targets := Pacing._targets(stars, action, version)
	for index: int in 3:
		board[index].target = targets[index]
	return board


func check_board(missions: RunnerMissions, ids: Array, targets: Array, label: String) -> void:
	var rows := missions.rows()
	for index: int in 3:
		check("%s slot %d goal and target" % [label, index],
			rows[index].id == ids[index] and rows[index].target == targets[index])
		check("%s slot %d cumulative" % [label, index], not rows[index].per_run)


func _test_three_boards() -> void:
	reset()
	var missions := load_missions()
	check_board(missions, ["dist_total", "fish_total", "jump_total"], [600, 80, 15], "first board")
	check("first board exposes existing reward", missions.board_summary() == {
		"completed": 0, "total": 3, "stars": 0, "fish_reward": 25, "xp_reward": 120, "pending_next_board": false})
	var snapshot := SaveManager.data.duplicate(true)
	var summary := missions.board_summary()
	summary.completed = 99
	var receipt := missions.rewards_this_run()
	receipt.fish = 9999
	check("read models detached and without save/grant side effects",
		SaveManager.data == snapshot and missions.board_summary().completed == 0
		and missions.rewards_this_run() == {"fish": 0, "xp": 0, "stars": 0} and writes == 0)
	missions.begin_run()
	missions.note_distance(300.0)
	missions.note_fish(40)
	for index: int in 8: missions.note_jump()
	missions.note_run_ended(300.0, 40, 0)
	check("short first run has no premature reward", missions.stars() == 0 and Progression.get_fish() == 0)
	SaveManager.load_save()
	missions = load_missions()
	missions.begin_run()
	check("real disk reload and retry keep cumulative progress",
		missions.rows()[0].current == 300 and missions.rows()[1].current == 40 and missions.rows()[2].current == 8)
	missions.note_distance(300.0)
	missions.note_fish(40)
	for index: int in 7: missions.note_jump()
	check("first earned board receipt exact", missions.rewards_this_run() == {"fish": 25, "xp": 120, "stars": 1})
	check("first board stays visible on completion", missions.next_set_pending() and missions.board_summary().completed == 3)
	missions.note_distance(10000.0)
	missions.note_fish(1000)
	missions.note_jump()
	check("long run cannot chain boards or grant again",
		missions.stars() == 1 and Progression.get_fish() == 25 and Progression.get_xp() == 120)
	missions.note_slide()
	missions.note_lane_change()
	missions.begin_run()
	check_board(missions, ["dist_total", "fish_total", "lane_total"], [1200, 150, 50], "second proven-action board")
	check("next run clears receipt and exposes increasing existing reward",
		missions.rewards_this_run() == {"fish": 0, "xp": 0, "stars": 0} and missions.board_summary().fish_reward == 30)
	missions.note_distance(1200.0)
	missions.note_fish(150)
	for index: int in 50: missions.note_lane_change()
	check("second board receipt excludes independent six-goal trophy XP",
		missions.rewards_this_run() == {"fish": 30, "xp": 120, "stars": 1}
		and Progression.is_achievement_unlocked("runner_missions_bronze"))
	missions.begin_run()
	check_board(missions, ["dist_total", "fish_total", "slide_total"], [1800, 250, 6], "third proven-action board")
	missions.note_distance(1800.0)
	missions.note_fish(250)
	for index: int in 6: missions.note_slide()
	check("three boards pay existing totals once", missions.stars() == 3 and Progression.get_fish() == 90
		and missions.rewards_this_run() == {"fish": 35, "xp": 120, "stars": 1})


func _test_fallbacks_and_later_boards() -> void:
	for stars: int in [1, 2]:
		reset()
		SaveManager.data[Missions.SAVE_KEY_STARS] = stars
		var missions := load_missions()
		check_board(missions, ["dist_total", "fish_total", "jump_total"],
			[1200, 150, 20] if stars == 1 else [1800, 250, 30], "unproven fallback %d" % stars)
		missions.begin_run()
		missions.note_slide()
		missions.note_lane_change()
		missions.note_run_ended(0, 0, 0)
		SaveManager.load_save()
		missions = load_missions()
		check("new feed cannot change an active fallback board %d" % stars, missions.rows()[2].id == "jump_total")
	reset()
	SaveManager.data[Missions.SAVE_KEY_STARS] = 3
	var later := load_missions()
	check_board(later, ["dist_total", "fish_total", "jump_total"], [2400, 300, 20], "first bridge board")
	check("long-term cumulative tier values untouched",
		Missions.TEMPLATES[Missions._template_index("dist_total")].tiers == [8000, 12000, 18000, 24000]
		and Missions.TEMPLATES[Missions._template_index("fish_total")].tiers == [300, 500, 750, 1000]
		and Missions.TEMPLATES[Missions._template_index("jump_total")].tiers == [40, 60, 80, 100])


func _test_legacy_migration() -> void:
	reset()
	SaveManager.data[Missions.SAVE_KEY_SET] = legacy_board()
	SaveManager.data.fish = 777
	SaveManager.data.xp = 900
	SaveManager.data.runner_high_score = 12000
	SaveManager.data.runner_biome_milestone = 2
	SaveManager.data.stats.runner_best_distance = 4100.0
	var missions := load_missions()
	check_board(missions, ["dist_total", "fish_total", "jump_total"], [600, 80, 15], "migrated starter")
	check("menu migration preserves raw progress above lowered targets",
		SaveManager.data.runner_missions[0].progress == 1000
		and SaveManager.data.runner_missions[1].progress == 90 and SaveManager.data.runner_missions[2].progress == 18)
	check("migration read grants nothing and does not complete rows", missions.stars() == 0
		and missions.board_summary().completed == 0 and Progression.get_fish() == 777 and Progression.get_xp() == 900)
	check("migration keeps historical score and discovery exactly",
		SaveManager.data.runner_high_score == 12000 and SaveManager.data.runner_biome_milestone == 2
		and SaveManager.data.stats.runner_best_distance == 4100)
	SaveManager.save_now()
	SaveManager.load_save()
	missions = load_missions()
	check("reload before starting still grants nothing", Progression.get_fish() == 777 and Progression.get_xp() == 900)
	missions.begin_run()
	check("starting settles saved real progress through normal completion", missions.stars() == 1
		and missions.completed_this_run().size() == 3 and Progression.get_fish() == 802
		and missions.rewards_this_run() == {"fish": 25, "xp": 120, "stars": 1})
	SaveManager.load_save()
	missions = load_missions()
	check("completion persisted before replay", missions.next_set_pending() and missions.stars() == 1)
	missions.begin_run()
	check("reload and retry never repeat legacy grant", Progression.get_fish() == 802
		and missions.rewards_this_run() == {"fish": 0, "xp": 0, "stars": 0})
	reset()
	var partial := legacy_board()
	partial[0].progress = 8000
	partial[0].done = true
	SaveManager.data[Missions.SAVE_KEY_SET] = partial
	SaveManager.data.stats.runner_missions_done = 1
	missions = load_missions()
	missions.begin_run()
	check("previously completed row never reannounced or recounted",
		missions.completed_this_run().size() == 2 and Progression.get_stat("runner_missions_done") == 3)


func _test_migration_boundaries() -> void:
	var cases: Array = []
	var mixed := legacy_board()
	mixed[0].target = 600
	cases.append({"board": mixed, "stars": 0, "label": "mixed targets"})
	var custom := legacy_board()
	custom[1].target = 400
	cases.append({"board": custom, "stars": 0, "label": "custom target"})
	var reordered := legacy_board()
	reordered.reverse()
	cases.append({"board": reordered, "stars": 0, "label": "different ordering"})
	var metadata := legacy_board()
	metadata[0].future = true
	cases.append({"board": metadata, "stars": 0, "label": "unknown row metadata"})
	cases.append({"board": legacy_board(), "stars": 1, "label": "earned stars"})
	var finished := legacy_board()
	for row: Dictionary in finished: row.done = true
	cases.append({"board": finished, "stars": 0, "label": "historical completed board"})
	for fixture: Dictionary in cases:
		var original: Array = fixture.board.duplicate(true)
		check("migration excludes %s" % fixture.label,
			Pacing.starter_variant(original, fixture.stars) == 0
			and Pacing.normalize_starter(original, fixture.stars) == original)
	reset()
	SaveManager.data[Missions.SAVE_KEY_SET] = legacy_board()
	SaveManager.data.runner_missions[0].progress = 250
	SaveManager.data.runner_missions[1].progress = 10
	SaveManager.data.runner_missions[2].progress = 2
	var missions := load_missions()
	missions.begin_run()
	check("incomplete legacy progress stays incomplete and intact", missions.stars() == 0
		and missions.rows()[0].current == 250 and missions.rows()[1].current == 10 and missions.rows()[2].current == 2)


func _test_reward_receipt() -> void:
	reset()
	Progression.add_fish(25, "runner_board:1")
	SaveManager.data.xp = 120
	SaveManager.data[Missions.SAVE_KEY_SET] = legacy_board()
	var missions := load_missions()
	missions.begin_run()
	check("recovered durable board identity cannot grant fish or XP twice",
		Progression.get_fish() == 25 and Progression.get_xp() == 120
		and missions.rewards_this_run() == {"fish": 0, "xp": 0, "stars": 1})
	var copied_receipt := missions.rewards_this_run()
	copied_receipt.fish = 1000
	check("receipt caller cannot alter reward state", missions.rewards_this_run().fish == 0)


func _test_easy_board_calibration() -> void:
	for stars: int in [0, 1, 2]:
		for action: String in (["jump_total"] if stars == 0 else \
				["jump_total", "slide_total" if stars == 1 else "lane_total"]):
			var fresh := historical_starter(stars, action, Pacing.CURRENT_VERSION)
			var easy := historical_starter(stars, action, 2)
			for index: int in 3:
				easy[index].progress = [230.0, 12.0, 3.0][index]
			var before := easy.duplicate(true)
			var calibrated := Pacing.normalize_starter(easy, stars)
			check("easy board calibrates exact unfinished targets %d" % stars,
				calibrated.map(func(row: Dictionary) -> Variant: return row.target)
				== fresh.map(func(row: Dictionary) -> Variant: return row.target))
			check("calibration preserves counts/input and is idempotent %d" % stars,
				calibrated.map(func(row: Dictionary) -> Variant: return row.progress) == [230.0, 12.0, 3.0]
				and easy == before and Pacing.normalize_starter(calibrated, stars) == calibrated)
			easy[1].done = true
			easy[1].progress = easy[1].target
			calibrated = Pacing.normalize_starter(easy, stars)
			check("earned row retains original goal and count %d" % stars,
				calibrated[1] == easy[1] and Pacing.starter_variant(calibrated, stars) == Pacing.CURRENT_VERSION
				and Pacing.normalize_starter(calibrated, stars) == calibrated)
	reset()
	SaveManager.data[Missions.SAVE_KEY_PACING] = 2
	SaveManager.data.runner_biome_milestone = 0
	SaveManager.data.stats.runner_best_distance = 1700.0
	SaveManager.data[Missions.SAVE_KEY_SET] = Pacing.starter_alias(Pacing.starter_board(0, PackedStringArray()), 0, 2)
	var missions := load_missions()
	missions.begin_run()
	missions.note_distance(600)
	missions.note_fish(20)
	for index: int in 5: missions.note_jump()
	check("old20fish5jumps no longer clears unearned first board",
		missions.stars() == 0 and not missions.rows()[1].done and not missions.rows()[2].done
		and Progression.get_fish() == 0 and Progression.get_xp() == 0)
	check("v2 challenge calibration cannot grant old600m map discoveries",
		SaveManager.data.runner_biome_milestone == 0 and SaveManager.data[Missions.SAVE_KEY_PACING] == Pacing.CURRENT_VERSION)

	for marker: Variant in [Pacing.CURRENT_VERSION + 1, 4.5, -1, "invalid", "3", null, true]:
		reset()
		SaveManager.data[Missions.SAVE_KEY_PACING] = marker
		var future := historical_starter(1, "slide_total")
		future[2].progress = 9.0
		SaveManager.data[Missions.SAVE_KEY_STARS] = 1
		SaveManager.data[Missions.SAVE_KEY_SET] = future.duplicate(true)
		missions = load_missions()
		missions.begin_run()
		check("unknown pacing preserves active targets/marker/count without settlement: %s" % str(marker),
			_same_mission_board(SaveManager.data[Missions.SAVE_KEY_SET], future)
			and typeof(SaveManager.data[Missions.SAVE_KEY_PACING]) == typeof(marker)
			and SaveManager.data[Missions.SAVE_KEY_PACING] == marker
			and missions.stars() == 1 and Progression.get_fish() == 0)


func _test_fish_pickup_accounting() -> void:
	reset()
	SaveManager.data[Missions.SAVE_KEY_STARS] = 1
	SaveManager.data[Missions.SAVE_KEY_SET] = historical_starter(1, "slide_total")
	var missions := load_missions()
	missions.begin_run()
	missions.note_fish(135)
	missions.note_run_ended(0, 135, 0)
	check("run-end fish total cannot replay pickup deltas", missions.rows()[1].current == 135
		and not missions.rows()[1].done)
	SaveManager.load_save()
	missions = load_missions()
	missions.begin_run()
	check("second-board fish keeps earlier pickup progress with explicit cumulative scope",
		missions.rows()[1].current == 135 and missions.rows()[1].target == 150
		and missions.rows()[1].scope == "Across runs" and not missions.rows()[1].per_run)
	Progression.add_fish(25, "runner_board:1")
	Progression.record_runner_event("runner_fish_collected", 1000)
	missions.note_fish(0)
	missions.note_fish(-9)
	check("wallet rewards, lifetime stats and nonpositive values cannot advance fish mission",
		missions.rows()[1].current == 135 and not missions.rows()[1].done)
	for index: int in 14:
		missions.note_fish(1)
	check("150-fish goal remains incomplete at149 actual pickups across runs",
		missions.rows()[1].current == 149 and not missions.rows()[1].done
		and missions.completed_this_run().is_empty())
	missions.note_fish(1)
	check("15 current-run pickups complete150 cumulative pickups exactly once",
		missions.rows()[1].current == 150 and missions.rows()[1].done
		and missions.completed_this_run() == PackedStringArray(["Collect 150 fish in total"]))
	missions.note_run_ended(0, 15, 0)
	missions.note_run_ended(0, 150, 0)
	SaveManager.load_save()
	missions = load_missions()
	missions.begin_run()
	check("end replay, reload and retry cannot announce earned fish goal again",
		missions.rows()[1].done and missions.rows()[1].current == 150
		and missions.completed_this_run().is_empty())
	missions.note_distance(1200)
	for index: int in 6:
		missions.note_slide()
	check("board bonus does not masquerade as pickups", missions.rewards_this_run().fish == 30)
	missions.note_fish(500)
	missions.begin_run()
	check("next board cannot inherit prior pickups or board-reward fish",
		missions.rows()[1].current == 0 and not missions.rows()[1].done)

	reset()
	SaveManager.data[Missions.SAVE_KEY_STARS] = 3
	SaveManager.data[Missions.SAVE_KEY_SET] = [
		{"id": "fish_run", "target": 150, "progress": 0.0, "done": false, "param": "", "mult": 0},
		{"id": "dist_total", "target": 8000, "progress": 0.0, "done": false, "param": "", "mult": 0},
		{"id": "jump_total", "target": 40, "progress": 0.0, "done": false, "param": "", "mult": 0},
	]
	missions = load_missions()
	missions.begin_run()
	missions.note_fish(149)
	missions.note_run_ended(0, 149, 0)
	missions.begin_run()
	missions.note_fish(1)
	check("single-run fish goal resets instead of claiming prior-run pickups",
		missions.rows()[0].current == 1 and not missions.rows()[0].done
		and missions.rows()[0].scope == "One run")


func _test_jump_before_slide_order() -> void:
	for seed_value: int in 8:
		reset()
		SaveManager.data[Missions.SAVE_KEY_CHANNELS] = ["slide", "lane"]
		var fresh := Missions.new()
		fresh._rng.seed = seed_value
		fresh.load_state()
		check("fresh onboarding always starts jumps even with discovered slides %d" % seed_value,
			fresh.rows()[2].id == "jump_total" and fresh.rows()[2].target == 15)
		fresh.begin_run()
		fresh.note_distance(600)
		fresh.note_fish(80)
		for index: int in 15:
			fresh.note_jump()
		fresh.begin_run()
		fresh = load_missions()
		check("new-save second-board lanes precede scarce slides after completed jumps %d" % seed_value,
			fresh.rows()[2].id == "lane_total" and fresh.rows()[2].target == 50)

	reset()
	SaveManager.data[Missions.SAVE_KEY_STARS] = 1
	var early := historical_starter(1, "slide_total")
	early[0].progress = 350
	early[1].progress = 98
	SaveManager.data[Missions.SAVE_KEY_SET] = early.duplicate(true)
	var missions := load_missions()
	check("saved stage-two slide preserves goal identity instead of resetting progression",
		missions.rows()[2].id == "slide_total" and missions.rows()[2].target == 6
		and missions.rows()[2].current == 0 and not missions.rows()[2].done)
	check("saved early board preserves distance, fish, stars and rewards",
		_same_mission_row(SaveManager.data[Missions.SAVE_KEY_SET][0], early[0])
		and _same_mission_row(SaveManager.data[Missions.SAVE_KEY_SET][1], early[1])
		and missions.stars() == 1 and Progression.get_fish() == 0 and Progression.get_xp() == 0)
	SaveManager.save_now()
	SaveManager.load_save()
	missions = load_missions()
	check("saved early board remains stable after reload",
		missions.rows()[2].id == "slide_total" and missions.rows()[1].current == 98)
	for fixture: Dictionary in [
		{"progress": 4, "done": false, "target": 15, "label": "partially completed"},
		{"progress": 15, "done": true, "target": 15, "label": "earned"},
		{"progress": 0, "done": false, "target": 99, "label": "custom target"},
	]:
		reset()
		SaveManager.data[Missions.SAVE_KEY_STARS] = 1
		var board := historical_starter(1, "slide_total")
		for key: String in ["progress", "done", "target"]:
			board[2][key] = fixture[key]
		SaveManager.data[Missions.SAVE_KEY_SET] = board.duplicate(true)
		missions = load_missions()
		var expected := board.duplicate(true)
		if not fixture.done and fixture.target == 15: expected[2].target = 6
		check("slide calibration preserves %s work, changing only recognized unfinished target" % fixture.label,
			_same_mission_board(SaveManager.data[Missions.SAVE_KEY_SET], expected))
	reset()
	SaveManager.data[Missions.SAVE_KEY_STARS] = 1
	var stored := [
		{"id": "slide_total", "target": 15, "progress": 4, "done": false, "param": "", "mult": 0},
		{"id": "fish_total", "target": 150, "progress": 98, "done": false, "param": "", "mult": 0},
		{"id": "jump_total", "target": 20, "progress": 5, "done": false, "param": "", "mult": 0},
	]
	SaveManager.data[Missions.SAVE_KEY_SET] = stored.duplicate(true)
	missions = load_missions()
	check("saved active jump is presented before slide without changing persisted slot identity",
		missions.rows()[0].id == "jump_total" and missions.rows()[2].id == "slide_total"
		and missions.rows()[0].current == 5 and missions.rows()[2].current == 4
		and _same_mission_board(SaveManager.data[Missions.SAVE_KEY_SET], stored))
	missions.begin_run()
	missions.note_jump()
	missions.note_slide()
	missions.checkpoint()
	stored[0].progress = 5
	stored[2].progress = 6
	check("reordered presentation keeps jump and slide feeds on their own saved counters",
		_same_mission_board(SaveManager.data[Missions.SAVE_KEY_SET], stored))
	SaveManager.save_now()
	SaveManager.load_save()
	missions = load_missions()
	check("saved early mixed board reload retains jump-first view and both counts",
		missions.rows()[0].id == "jump_total" and missions.rows()[0].current == 6
		and missions.rows()[2].id == "slide_total" and missions.rows()[2].current == 5)
