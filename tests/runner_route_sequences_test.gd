extends Node
const Routes = preload("res://scripts/runner/runner_route_sequences.gd")
const Daily = preload("res://scripts/runner/runner_daily_challenge.gd")
var checks := 0
var failures := 0


func _ready() -> void:
	_test_schedule_and_branches()
	_test_lazy_units_and_refused_rewards()
	_test_seam_guards()
	_test_daily_schedule_independence()
	_test_daily_themes()
	print("[runner_route_sequences] %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("[runner_route_sequences] " + label)


func fresh(seed_value: int) -> RunnerTrack:
	var track := RunnerTrack.new()
	track.setup(seed_value, 0.0, 0)
	track._clear()
	return track


func chunk_at(track: RunnerTrack, index: int, difficulty: float) -> RunnerTrack.RunnerChunk:
	var chunk := RunnerTrack.RunnerChunk.new()
	chunk.index = index
	chunk.difficulty = difficulty
	chunk.position.z = -float(index) * RunnerConfig.CHUNK_LENGTH
	track.add_child(chunk)
	return chunk


func _test_schedule_and_branches() -> void:
	for index: int in 12:
		check(Routes.for_chunk(42, index).is_empty(), "intro chunk%d unchanged" % index)
	var seen: Dictionary = {}
	for seed_value: int in 6:
		for difficulty: float in [0.0, 0.5, 1.0]:
			var track := fresh(seed_value)
			var plan := Routes.for_chunk(seed_value, 12)
			seen[plan["id"]] = true
			check(plan == Routes.for_chunk(seed_value, 12), "authored plan deterministic")
			var chunk := chunk_at(track, 12, difficulty)
			track._run_pattern(RunnerTrack.Pattern.AUTHORED_ROUTE, chunk,
					track._chunk_rng(12, 11), difficulty)
			check(chunk.fish_nodes.size() == 3 + int(plan["reward_fish_count"]),
					"safe/rich fish budget " + plan["id"])
			check(chunk.get_meta("route_sequence") == plan, "QA metadata matches exact plan")
			var safe_x := RunnerConfig.lane_x(int(plan["safe_lane"]))
			var clear := true
			var edge_margin := true
			var actual_hazards: Array = []
			for child: Node in chunk.get_children():
				if not child is Area3D or not child.has_meta("kind"):
					continue
				var shape := child.get_child(0) as CollisionShape3D
				var box := shape.shape as BoxShape3D
				actual_hazards.append({"kind": child.get_meta("kind"),
					"lane": child.get_meta("lane"), "z": child.position.z})
				clear = clear and absf(child.position.x - safe_x) > box.size.x * 0.5 + 0.6
				edge_margin = edge_margin and -child.position.z - box.size.z * 0.5 \
						>= RunnerTrack.CHUNK_EDGE_MARGIN \
						and -child.position.z + box.size.z * 0.5 \
						<= RunnerConfig.CHUNK_LENGTH - RunnerTrack.CHUNK_EDGE_MARGIN
			check(clear, "actual collider leaves safe lane clear " + plan["id"])
			check(actual_hazards == plan["hazards"], "placed hazards match authored metadata")
			check(edge_margin, "hazard footprint stays off seams " + plan["id"])
			chunk.free()
			track.free()
	check(seen.size() == 3, "all three authored families covered")
	check(5.0 / RunnerConfig.MAX_SPEED > RunnerConfig.LANE_CHANGE_TIME,
			"switchback fish give lane-change time at maximum speed")


func _test_lazy_units_and_refused_rewards() -> void:
	for seed_value: int in 3:
		var track := fresh(seed_value)
		var chunk := chunk_at(track, 12, 0.72)
		var work := track._create_pattern_work(RunnerTrack.Pattern.AUTHORED_ROUTE,
				chunk, track._chunk_rng(12, 11), 0.72)
		var done := false
		var units := 0
		while not done and units < 30:
			var before := chunk.get_child_count()
			done = track._advance_pattern_work(work)
			check(chunk.get_child_count() - before <= 1, "one produced node per stream work unit")
			units += 1
		check(done and units <= 16, "authored route stays within finite work budget")
		chunk.free()
		track.free()
		track = fresh(seed_value)
		chunk = chunk_at(track, 12, 0.72)
		track.set("_air_from_z", -400.0)
		track.set("_air_to_z", -600.0)
		track._run_pattern(RunnerTrack.Pattern.AUTHORED_ROUTE, chunk,
				track._chunk_rng(12, 11), 0.72)
		check(chunk.obstacles.is_empty() and chunk.fish_nodes.size() == 3,
				"prior launch refuses hazards and unreachable bonus fish")
		chunk.free()
		track.free()


func _test_seam_guards() -> void:
	var track := fresh(0) # Ridge cache.
	var previous := chunk_at(track, 11, 1.0)
	check(track._add_obstacle(previous, RunnerTrack.Kind.BAR, 0, 3, -31.0),
			"previous chunk bar fixture placed")
	var next := chunk_at(track, 12, 1.0)
	track._run_pattern(RunnerTrack.Pattern.AUTHORED_ROUTE, next,
			track._chunk_rng(12, 11), 1.0)
	# Centres23m apart: just beyond maximum22m jump/slide safety gap.
	check(next.obstacles.size() == 1, "ridge respects preceding seam recovery window")
	previous.free()
	next.free()
	track.free()
	track = fresh(2) # Ramp cache.
	var ramp := chunk_at(track, 12, 1.0)
	track._run_pattern(RunnerTrack.Pattern.AUTHORED_ROUTE, ramp,
			track._chunk_rng(12, 11), 1.0)
	var following := chunk_at(track, 13, 1.0)
	check(not track._add_obstacle(following, RunnerTrack.Kind.BAR, 0, 3, -3.0),
			"authored ramp reserves safe airborne corridor across seam")
	ramp.free()
	following.free()
	track.free()


func _test_daily_schedule_independence() -> void:
	var expected := _daily_layout(60, false)
	for fps: int in [15, 30, 144]:
		check(_daily_layout(fps, false) == expected, "daily layout identical at%d streamingHz" % fps)
	check(_daily_layout(30, true) == expected, "daily layout identical with1.2s streaming stalls")
	var context := Daily.for_day("2026-10-20")
	var track := RunnerTrack.new()
	track.setup(1, 0.0, 0, context)
	context["seed"] = 7
	check(track.get("_daily_context")["seed"] == 1470403165, "track freezes caller context")
	track.setup(1, 0.0, 0)
	check(track.get("_daily_context").is_empty(), "normal setup clears daily rules")
	track.free()


func _daily_layout(fps: int, hitch: bool, day: String = "2026-10-20") -> Dictionary:
	var track := RunnerTrack.new()
	track.setup(999, 0.0, 0, Daily.for_day(day))
	var result: Dictionary = {}
	var distance := 0.0
	var step := 0
	var no_movers := true
	var finish_clear := true
	while distance <= 1236.0:
		track.update_stream(-distance, 0.01 if step % 2 else 0.99)
		for chunk: RunnerTrack.RunnerChunk in track.get("_chunks"):
			if result.has(chunk.index):
				continue
			result[chunk.index] = _signature(chunk)
			for child: Node in chunk.get_children():
				no_movers = no_movers and not child is RunnerTrack.RunnerMover
			if chunk.index >= 32:
				finish_clear = finish_clear and chunk.obstacles.is_empty()
		step += 1
		distance += RunnerConfig.MAX_SPEED * (1.2 if hitch and step % 97 == 0 else 1.0 / float(fps))
	check(no_movers, "daily course has no spawn-time moving hazards")
	check(finish_clear, "daily finish apron has no hazards")
	# Compare the finite course only; lookahead count varies at final frame.
	for index: int in result.keys():
		if index > 33:
			result.erase(index)
	check(result.size() == 34, "complete finite-course chunk signature")
	track.free()
	return result


func _signature(chunk: RunnerTrack.RunnerChunk) -> Array:
	var result: Array = [chunk.pattern, chunk.difficulty]
	for child: Node in chunk.get_children():
		if not child is Area3D:
			continue
		var row: Array = [child.position, child.get_meta("kind", ""),
			child.get_meta("lane", -1), child.get_meta("span", -1),
			child.get_meta("powerup", ""), child.get_groups()]
		var shape := child.get_child(0) as CollisionShape3D
		if shape != null:
			row.append(shape.shape.size if shape.shape is BoxShape3D else shape.shape.radius)
		result.append(row)
	return result


func _test_daily_themes() -> void:
	var families := {"ridge": "ridge_cache", "switchback": "switchback_cache", "ramp": "ramp_cache"}
	for variant: String in families:
		for seed_value: int in range(3):
			for index: int in range(32):
				var normal := Routes.for_chunk(seed_value, index)
				var themed := Routes.for_chunk(seed_value, index, variant)
				if index in [12, 24]:
					check(themed["id"] == families[variant], "two daily slots express theme " + variant)
					check(themed["safe_fish_z"].size() == 3
							and themed["safe_lane"] != themed["reward_lane"], "daily rich branch retains safe lane")
				else:
					check(normal == themed, "other slots and intro remain unchanged")
	for date: int in range(20, 23):
		var day := "2026-10-%02d" % date
		var context := Daily.for_day(day)
		if date != 20: # Oct20 already covered by the full FPS matrix.
			check(_daily_layout(60, false, day) == _daily_layout(30, true, day),
					"daily theme layout independent of frame cadence " + day)
		var track := RunnerTrack.new()
		track.setup(0, 0.0, 0, context)
		track._clear()
		for index: int in [0, 12, 24, 32]:
			check(track._biome_for(index) == Daily.starting_biome(context), "daily biome fixed through finish")
		var chunk := chunk_at(track, 12, 0.1)
		track._run_pattern(RunnerTrack.Pattern.AUTHORED_ROUTE, chunk, track._chunk_rng(12, 11), 0.1)
		check(chunk.get_meta("route_sequence")["id"] == families[context["variant_id"]],
				"runtime places selected daily family")
		chunk.free()
		track.setup(0, 0.0, 0, Daily.for_day(context["day"], 1))
		track._clear()
		chunk = chunk_at(track, 12, 0.1)
		track._run_pattern(RunnerTrack.Pattern.AUTHORED_ROUTE, chunk, track._chunk_rng(12, 11), 0.1)
		check(chunk.get_meta("route_sequence") == Routes.for_chunk(int(Daily.for_day(context["day"], 1)["seed"]), 12), "legacy route family unchanged")
		chunk.free()
		track.setup(0, 0.0, 0)
		check(track._biome_for(50) == RunnerTrack.Biome.DUSK, "endless still changes biome by distance")
		track.free()
