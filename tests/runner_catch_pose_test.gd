extends Node
## Real visual facade and catch clock; browser captures verify final composition.
class GameFixture:
	extends RunnerGame
	func _ready() -> void: pass
	func _process(_delta: float) -> void: pass

var passed := 0
var failed := 0
func _ready() -> void:
	var access: Dictionary = SettingsManager.settings.get("accessibility", {})
	var original: Variant = access.get("reduced_flashing", false)
	for shape: Vector2i in [Vector2i(1672,941),Vector2i(941,1672)]:
		for reduced: bool in [false,true]:
			access["reduced_flashing"] = reduced
			var viewport := SubViewport.new()
			viewport.size = shape
			viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
			add_child(viewport)
			var game := GameFixture.new()
			viewport.add_child(game)
			game.player = RunnerPlayer.new()
			game.add_child(game.player)
			game.player.setup({"hat":"hat_beanie"})
			game.player.position = Vector3(0,0,-245)
			game.player.distance = 245.0
			game.player.hits_left = 0
			game.player.state = RunnerPlayer.State.DEAD
			game.player.set_input_enabled(false)
			game._camera_hero_height = RunnerCameraComposition.authored_height(game.player._visual)
			game.camera = Camera3D.new()
			game.add_child(game.camera)
			game.camera.position = Vector3(0,3,-239)
			game.camera.look_at(Vector3(0,0.65,-256))
			game.camera.fov = 74.0
			game.camera.make_current()
			game.chaser = RunnerChaser.new()
			game.add_child(game.chaser)
			game.chaser._build_intro_wave()
			game.chaser.overrun(reduced)
			var camera_start := game.camera.transform
			var root_start := game.player.transform
			var shape_start := game.player._shape.transform
			var rng_start := game._rng.state
			game._dead = true
			game._pending_results = {"score":1460}
			var visual_start := game.player._visual.position
			var carry_positions: Array[Vector3] = []
			var early_lift := 0.0
			var contact_crest := 1.0
			var crest_foot_distances: Array[float] = []
			for frame: int in 36:
				game.player.tick(0.05,15.0)
				game._settle_camera(0.05)
				game._advance_catch(0.05)
				if frame == 7:
					early_lift = game.player._visual.position.y - visual_start.y
				if frame == 11:
					var snow := game.chaser._catch_snow
					contact_crest = (snow.position.y + snow.size.y * RunnerHUDArt.POWDER_CREST) / float(shape.y)
				for sample: int in [11, 23]:
					if frame == sample:
						var snow := game.chaser._catch_snow
						var crest_y := snow.position.y + snow.size.y * RunnerHUDArt.POWDER_CREST
						var hero_foot_y := game.camera.unproject_position(game.player._visual.global_position).y
						crest_foot_distances.append(hero_foot_y - crest_y)
				if frame in [11,23,35]:
					carry_positions.append(game.player._visual.position)
			var tag := str(shape) + (" reduced" if reduced else " normal")
			_check(game.player.state == RunnerPlayer.State.DEAD and not game.player._input_enabled
				and game.player.hits_left == 0 and game.player.distance == 245.0, "dead authority " + tag)
			_check(game.player.transform.is_equal_approx(root_start)
				and game.player._shape.transform.is_equal_approx(shape_start), "collision/root unchanged " + tag)
			_check(game._rng.state == rng_start and is_equal_approx(game._catch_elapsed,1.8)
				and not game._pending_results.is_empty(), "timing/RNG/result boundary " + tag)
			_check(game.player._visual.visible and game.player._visual.pose == PenguinVisual.Pose.AIR,
				"real upright lifted visual visible " + tag)
			_check(game.chaser._catch_canvas.layer > 0,
				"painted snow composites in front of live penguin " + tag)
			_check(game.player._visual.is_reviewed_runner_visible()
				and not game.player._visual.reviewed_runner_snapshot().front_fallback,
				"catch keeps Emperor instead of legacy front fallback " + tag)
			_check(is_zero_approx(game.chaser.gap), "contact reads zero metres at1.8s " + tag)
			if reduced:
				_check(game.camera.transform.is_equal_approx(camera_start) and game.camera.fov == 74.0,
					"reduced camera fixed " + tag)
				_check(game.player._visual.rotation.is_zero_approx()
					and game.player._visual.position.is_equal_approx(visual_start),
					"reduced no turn, tip or carried translation " + tag)
			else:
				_check(early_lift < 0.10 and contact_crest < 0.80,
					"snow reaches hero before visible lift " + tag)
				_check(crest_foot_distances.size() == 2
				and crest_foot_distances[0] > shape.y * 0.04
				and crest_foot_distances[1] > shape.y * 0.04,
				"full-width powder front overlaps hero feet through lift " + tag)
				_check(carry_positions[0].y > visual_start.y + 0.5
					and carry_positions[1].y > visual_start.y + 1.2
					and carry_positions[2].y > visual_start.y + 1.0,
					"snow visibly lifts equipped model and holds it above ground " + tag)
				_check(carry_positions[2].z > visual_start.z - 1.5,
					"lift remains near camera instead of disappearing down-course " + tag)

				_check(absf(game.player._visual.rotation.y) < 0.01,
					"catch keeps approved rear model without old front rig " + tag)
			var surround := game.chaser._catch_surround
			_check(surround.texture == RunnerHUDArt.catch_surround(shape.y > shape.x)
				and surround.modulate.a > 0.95, "orientation-specific curling snow surrounds catch " + tag)
			var fixed_position := surround.position
			for frame: int in 10:
				game._advance_catch(0.05)
			_check(not game._pending_results.is_empty() and is_equal_approx(game._catch_elapsed,2.3),
				"results wait through the full snow hold " + tag)
			_check(is_equal_approx(game.chaser._catch_mist.color.a,1.0)
				and is_zero_approx(game.chaser._catch_illustration.modulate.a),
				"opaque full-screen powder precedes static caught art " + tag)
			if reduced:
				_check(surround.position.is_equal_approx(fixed_position),
					"reduced curling snow dissolves in a fixed position " + tag)
			for frame: int in 3:
				game._advance_catch(0.05)
			_check(game._pending_results.is_empty() and is_equal_approx(game._catch_elapsed,RunnerGame.CATCH_TIME)
				and game.player.transform.is_equal_approx(root_start)
				and game.player.distance == 245.0, "results follow catch without gameplay drift " + tag)
			game.chaser.reset()
			_check(is_zero_approx(surround.modulate.a) and not game.chaser._catch_canvas.visible,
				"retry clears curling snow " + tag)
			viewport.queue_free()
			await get_tree().process_frame
	await _test_shoulder_weather(access)
	access["reduced_flashing"] = original
	print("[catch-pose] %d/%d passed" % [passed,passed+failed])
	get_tree().quit(1 if failed else 0)

func _test_shoulder_weather(access: Dictionary) -> void:
	var display: Dictionary = SettingsManager.settings.get("display", {})
	var old_quality: Variant = display.get("particle_quality", "high")
	display["particle_quality"] = "high"
	var game := GameFixture.new()
	add_child(game)
	game.player = RunnerPlayer.new()
	game.add_child(game.player)
	game.player.position = Vector3(2.5, 0.0, -245.0)
	game._add_weather()
	var drift := game._spindrift.process_material as ParticleProcessMaterial
	var points := drift.emission_point_texture.get_image()
	var normals := drift.emission_normal_texture.get_image()
	var shoulders := true
	for i: int in 32:
		var point := points.get_pixel(i, 0)
		var normal := normals.get_pixel(i, 0)
		shoulders = shoulders and absf(point.r) > RunnerConfig.DECK_HALF_WIDTH \
			and point.r * normal.r > 0.0
	_check(shoulders, "all spindrift emission points outside deck and directed outward")
	_check(game._near_snow.amount == 54 and game._spindrift.amount == 46,
		"weather retains original high-quality particle budgets")
	access["reduced_flashing"] = false
	game._presentation_time = 0.0
	game._update_follow_fx(1.0)
	var quiet_strength := game._spindrift.amount_ratio
	game._presentation_time = PI / 1.5
	game._update_follow_fx(1.0)
	_check(game._spindrift.amount_ratio > quiet_strength,
		"shoulder gust increases gently with presentation clock")
	_check(is_zero_approx(game._spindrift.global_position.x),
		"lane changes do not drag shoulder emission over playable lanes")
	access["reduced_flashing"] = true
	game._update_follow_fx(1.0)
	var calm_strength := game._spindrift.amount_ratio
	var flakes := game._near_snow.process_material as ParticleProcessMaterial
	_check(game._near_snow.amount_ratio < 0.25 and flakes.initial_velocity_max <= 1.0,
		"Reduced Motion immediately reduces near flakes and speed")
	game._presentation_time += 4.0
	game._update_follow_fx(1.0)
	_check(is_equal_approx(calm_strength, game._spindrift.amount_ratio)
		and drift.initial_velocity_max <= 2.0,
		"Reduced Motion keeps shoulder gusts quiet and steady")
	game.queue_free()
	await get_tree().process_frame
	display["particle_quality"] = old_quality


func _check(ok: bool,label: String) -> void:
	if ok: passed += 1
	else: failed += 1
	print("[catch-pose] %s %s" % ["PASS" if ok else "FAIL",label])
