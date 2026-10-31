extends Node
## Match user-selected Draft 6 against a golden oracle extracted directly from
## its frozen reference recipe, independently of the runtime bake. Preserve
## original clips, and verify the actual imported skin, gameplay and apparel.

const SOURCE_SHA := "206632fc655b49dc590caa621b01f2ce83ccd3108ff4a4c82787e0e8a016eef2"
const REFERENCE_SHA := "0631036064378b8bca939f30f82bfeb83393a6e6f950bf856fbbce2a97933a9d"
const ORACLE_PATH := "res://tests/fixtures/reviewed_waddle_v6/approved_poses.json"
const ORACLE_SHA := "3adf9f399ebdcae7b38360c7c861bc35a5255d5d4a9da9aaea8691e0d9ca1182"
const FLOOR := 0.022
const SKIN_TOLERANCE := 0.0006 # metres; includes interpolation between bake keys.
const FAST_BONES := ["ankle_L", "foot_L", "ankle_R", "foot_R"]
var passed := 0
var failed := 0


func _ready() -> void:
	# Capture before initialize() installs the derived library. Comparing two
	# already-initialized instances could miss a shared source mutation.
	var untouched := load(ReviewedRunnerPenguin.MODEL_PATH).instantiate() as Node3D
	var untouched_player := untouched.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	var original := _model_resource_signature(untouched, untouched_player)
	var rig := _make_rig(true)
	var source := _make_rig(false)
	if rig != null and source != null:
		_check(_resource_signature(rig) == original, "gait installation leaves original clip/material/mesh resources unchanged")
		var skin := _skin_data(rig)
		_check(FileAccess.get_sha256(ReviewedRunnerPenguin.MODEL_PATH) == SOURCE_SHA,
			"reviewed GLB bytes unchanged")
		_check(rig.scale.is_equal_approx(Vector3.ONE * ReviewedRunnerPenguin.GAME_SCALE),
			"gameplay body scale unchanged")
		_test_waddle(rig, skin)
		_test_continuous_roll(rig)
		_test_tick_cadence(rig)
		_test_slide(rig, source, skin)
		_test_jump(rig, source)
		_test_seams_and_attachments(rig, skin)
		_test_transitions(rig, skin)
		_check(_resource_signature(rig) == original and _resource_signature(source) == original,
			"sampling/derivation leaves source clip keys, mesh arrays and material resources unchanged")
		_check(FileAccess.get_sha256(ReviewedRunnerPenguin.MODEL_PATH) == SOURCE_SHA,
			"source GLB remains exact after all gait/transition sampling")
	if rig != null:
		rig.free()
	if source != null:
		source.free()
	untouched.free()
	_test_player_physics_boundary()
	print("[reviewed_penguin_gait] %d passed, %d failed" % [passed, failed])
	get_tree().quit(1 if failed else 0)


func _check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		push_error("[reviewed_penguin_gait] " + label)


func _make_rig(equipped: bool) -> ReviewedRunnerPenguin:
	var look := CharacterLook.new()
	look.species_id = "emperor"
	look.render_role = CharacterLook.RenderRole.HERO
	if equipped:
		look.hat_id = "hat_beanie"
		look.goggles_id = "goggles_ski"
	var rig := ReviewedRunnerPenguin.new()
	add_child(rig)
	if not rig.initialize(look):
		_check(false, "real imported rig initializes")
		rig.free()
		return null
	rig.set_floor_height(FLOOR)
	return rig


func _digest(value: Variant) -> String:
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(var_to_bytes(value))
	return hash.finish().hex_encode()


func _resource_signature(rig: ReviewedRunnerPenguin) -> Dictionary:
	return _model_resource_signature(rig.model, rig.animation)


func _model_resource_signature(model: Node3D, animation: AnimationPlayer) -> Dictionary:
	var result := {}
	for name: String in ["waddle", "jump", "slide"]:
		var clip := animation.get_animation(name)
		var tracks: Array = [clip.length, clip.loop_mode]
		for i: int in clip.get_track_count():
			var keys: Array = []
			for k: int in clip.track_get_key_count(i):
				keys.append([clip.track_get_key_time(i, k), clip.track_get_key_value(i, k)])
			tracks.append([clip.track_get_path(i), clip.track_get_type(i),
				clip.track_get_interpolation_type(i), keys])
		result[name] = _digest(tracks)
	var mesh := model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	result["geometry"] = _digest(mesh.mesh.surface_get_arrays(0))
	var material := mesh.get_active_material(0) as StandardMaterial3D
	result["material"] = [material.get_instance_id(), material.albedo_color,
		material.metallic_specular, material.normal_scale, material.roughness]
	for slot: int in [BaseMaterial3D.TEXTURE_ALBEDO, BaseMaterial3D.TEXTURE_NORMAL, BaseMaterial3D.TEXTURE_ROUGHNESS]:
		result[str(slot)] = material.get_texture(slot).get_instance_id()
	return result


func _sample(rig: ReviewedRunnerPenguin, clip: String, time: float, raw: bool = false) -> void:
	if raw:
		rig.animation.play(clip, 0.0)
		rig.animation.seek(time, true)
		rig.animation.advance(0.0)
		rig.skeleton.force_update_all_bone_transforms()
		return
	rig._pose = {"waddle": ReviewedRunnerPenguin.RUN, "slide": ReviewedRunnerPenguin.SLIDE,
		"jump": ReviewedRunnerPenguin.AIR}[clip]
	rig._select_action(clip, 0.0)
	rig.animation.seek(time, true)
	rig.animation.advance(0.0)
	if clip == "jump":
		rig.drive_motion(1.0, rig._launch_speed * (1.0 - 2.0 * time / rig.animation.get_animation("jump").length))
	else:
		rig.drive_motion(1.0, 0.0)
	rig.tick(0.0)
	rig.skeleton.force_update_all_bone_transforms()


func _skin_data(rig: ReviewedRunnerPenguin) -> Dictionary:
	var body := rig.model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var data := body.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var weights: PackedFloat32Array = data[Mesh.ARRAY_WEIGHTS]
	var bones: PackedInt32Array = data[Mesh.ARRAY_BONES]
	var names: Array[String] = []
	for bind: int in body.skin.get_bind_count():
		names.append(String(body.skin.get_bind_name(bind)))
	var groups := {"L": PackedInt32Array(), "R": PackedInt32Array(), "head": PackedInt32Array(),
		"torso": PackedInt32Array(), "sole_L": PackedInt32Array(), "sole_R": PackedInt32Array()}
	for i: int in vertices.size():
		for influence: int in 4:
			if weights[i * 4 + influence] < 0.999:
				continue
			var name := names[bones[i * 4 + influence]]
			if name == "foot_L" or name == "foot_R":
				groups[name.right(1)].append(i)
			elif name == "head":
				groups.head.append(i)
			elif name in ["pelvis", "torso"] and vertices[i].y * ReviewedRunnerPenguin.GAME_SCALE > 0.35 \
					and vertices[i].y * ReviewedRunnerPenguin.GAME_SCALE < 0.75:
				groups.torso.append(i)
	for side: String in ["L", "R"]:
		var bottom := INF
		for i: int in groups[side]:
			bottom = minf(bottom, vertices[i].y)
		for i: int in groups[side]:
			if vertices[i].y < bottom + 0.0001:
				groups["sole_" + side].append(i)
	_check(groups.L.size() > 100 and groups.R.size() > 100 and groups.sole_L.size() > 4
		and groups.sole_R.size() > 4 and groups.head.size() > 20 and groups.torso.size() > 20,
		"actual rigid-foot, sole, torso and head skin samples exist")
	return {"body": body, "vertices": vertices, "bones": bones, "weights": weights, "groups": groups}


func _skinned(rig: ReviewedRunnerPenguin, skin: Dictionary) -> PackedVector3Array:
	var body := skin.body as MeshInstance3D
	var matrices: Array[Transform3D] = []
	rig.skeleton.force_update_all_bone_transforms()
	for bind: int in body.skin.get_bind_count():
		var bone := rig.skeleton.find_bone(body.skin.get_bind_name(bind))
		matrices.append(rig.skeleton.global_transform * rig.skeleton.get_bone_global_pose(bone)
			* body.skin.get_bind_pose(bind))
	var result := PackedVector3Array()
	result.resize(skin.vertices.size())
	for i: int in result.size():
		var point := Vector3.ZERO
		for influence: int in 4:
			point += (matrices[skin.bones[i * 4 + influence]] * skin.vertices[i]) * skin.weights[i * 4 + influence]
		result[i] = point
	return result


func _center(points: PackedVector3Array, indices: PackedInt32Array) -> Vector3:
	var result := Vector3.ZERO
	for i: int in indices:
		result += points[i]
	return result / maxf(1.0, indices.size())


func _minimum_y(points: PackedVector3Array, indices: PackedInt32Array) -> float:
	var result := INF
	for i: int in indices:
		result = minf(result, points[i].y)
	return result


func _roll(rig: ReviewedRunnerPenguin) -> float:
	var bone := rig.skeleton.find_bone("torso")
	var deformation := rig.skeleton.get_bone_global_pose(bone) * rig.skeleton.get_bone_global_rest(bone).affine_inverse()
	var up := deformation.basis * Vector3.UP
	return atan2(-up.x, up.y)


func _reference_deformation(rows: Array) -> Transform3D:
	# Oracle stays in the original Blender author frame. Convert independently
	# here; no runtime .tres values or bake helper are used as expected results.
	var author := Transform3D(Basis(
		Vector3(rows[0][0], rows[1][0], rows[2][0]),
		Vector3(rows[0][1], rows[1][1], rows[2][1]),
		Vector3(rows[0][2], rows[1][2], rows[2][2])),
		Vector3(rows[0][3], rows[1][3], rows[2][3]))
	var axes := Transform3D(Basis(Vector3.RIGHT, Vector3.FORWARD, Vector3.UP), Vector3.ZERO)
	return axes * author * axes.affine_inverse()


func _reference_skin(rig: ReviewedRunnerPenguin, skin: Dictionary, deformations: Dictionary) -> PackedVector3Array:
	var body := skin.body as MeshInstance3D
	var matrices: Array[Transform3D] = []
	for bind: int in body.skin.get_bind_count():
		var name := String(body.skin.get_bind_name(bind))
		var bone := rig.skeleton.find_bone(name)
		matrices.append(rig.skeleton.global_transform * _reference_deformation(deformations[name])
			* rig.skeleton.get_bone_global_rest(bone) * body.skin.get_bind_pose(bind))
	var result := PackedVector3Array()
	result.resize(skin.vertices.size())
	for i: int in result.size():
		var point := Vector3.ZERO
		for influence: int in 4:
			point += (matrices[skin.bones[i * 4 + influence]] * skin.vertices[i]) * skin.weights[i * 4 + influence]
		result[i] = point
	return result


func _test_waddle(rig: ReviewedRunnerPenguin, skin: Dictionary) -> void:
	_check(FileAccess.get_sha256(ORACLE_PATH) == ORACLE_SHA, "approved Draft 6 oracle bytes are frozen")
	var oracle: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ORACLE_PATH))
	_check(oracle.get("source_model_sha256") == SOURCE_SHA and oracle.get("source_recipe_sha256") == REFERENCE_SHA
		and oracle.get("sample_count") == 36 and oracle.get("fps") == 30,
		"oracle binds exact selected B recipe and canonical model, not another draft")
	var clip := rig.animation.get_animation("gait/waddle")
	_check(is_equal_approx(clip.length, 1.2) and clip.loop_mode == Animation.LOOP_LINEAR,
		"selected Draft 6 duration and looping preserved")
	var maximum_bone_error := 0.0
	var maximum_skin_error := 0.0
	var maximum_roll := 0.0
	var maximum_lift := 0.0
	var floor_ok := true
	for row: Dictionary in oracle.frames:
		var time := float(row.phase) * 1.2
		_sample(rig, "waddle", time)
		var deformations: Dictionary = row.deformations_blender
		var bone_error := 0.0
		for bone: int in rig.skeleton.get_bone_count():
			var name := String(rig.skeleton.get_bone_name(bone))
			var actual := rig.skeleton.get_bone_global_pose(bone) * rig.skeleton.get_bone_global_rest(bone).affine_inverse()
			bone_error = maxf(bone_error, _pose_error(actual, _reference_deformation(deformations[name])))
		var actual_skin := _skinned(rig, skin)
		var skin_error := _maximum_difference(actual_skin, _reference_skin(rig, skin, deformations))
		maximum_bone_error = maxf(maximum_bone_error, bone_error)
		maximum_skin_error = maxf(maximum_skin_error, skin_error)
		maximum_roll = maxf(maximum_roll, absf(_roll(rig)))
		for side: String in ["L", "R"]:
			var bottom := _minimum_y(actual_skin, skin.groups[side])
			floor_ok = floor_ok and bottom >= FLOOR - SKIN_TOLERANCE
			maximum_lift = maxf(maximum_lift, bottom - FLOOR)
		_check(bone_error < 0.0001 and skin_error < 0.0002,
			"actual bones and skin match approved B frame %d (bone=%.7f skin_m=%.7f)" % [row.frame, bone_error, skin_error])
	_check(maximum_roll > deg_to_rad(7.95) and maximum_roll < deg_to_rad(8.01),
		"selected B keeps its approved eight-degree torso lean")
	_check(maximum_lift > 0.0435 * ReviewedRunnerPenguin.GAME_SCALE
		and maximum_lift < 0.0451 * ReviewedRunnerPenguin.GAME_SCALE,
		"selected B keeps its approved 45mm author-space swing lift")
	_check(floor_ok, "selected B rigid feet do not penetrate gameplay floor at reference samples")
	print("[gait_measurement] approved_draft=6 bone_error=%.8f skin_error_m=%.8f torso_roll_deg=%.3f peak_lift_m=%.6f" %
		[maximum_bone_error, maximum_skin_error, rad_to_deg(maximum_roll), maximum_lift])


func _test_continuous_roll(rig: ReviewedRunnerPenguin) -> void:
	# Regression for the visible 0.336-second holds rejected in Draft 3.
	# Inspect actual AnimationPlayer output, including the wraparound interval;
	# checking a helper formula alone would miss a stale or held baked clip.
	_sample(rig, "waddle", 0.0)
	var previous := _roll(rig)
	var minimum_step := INF
	var maximum_step := 0.0
	for frame: int in range(1, 37):
		_sample(rig, "waddle", frame * (1.2 / 36.0))
		var current := _roll(rig)
		var step := absf(angle_difference(previous, current))
		minimum_step = minf(minimum_step, step)
		maximum_step = maxf(maximum_step, step)
		previous = current
	_check(minimum_step > deg_to_rad(0.02),
		"actual B torso keeps moving between every 30fps sample; no held endpoints")
	_check(maximum_step < deg_to_rad(1.5),
		"continuous B roll has no fast catch-up or wraparound snap")
	print("[gait_continuity] min_frame_roll_deg=%.6f max_frame_roll_deg=%.6f" %
		[rad_to_deg(minimum_step), rad_to_deg(maximum_step)])


func _test_tick_cadence(rig: ReviewedRunnerPenguin) -> void:
	# RunnerPlayer supplies clamp(speed / MAX_SPEED, .35, 1), so real startup
	# uses 15/27, not .5. Observe elapsed AnimationPlayer time after real ticks;
	# asserting the multiplier constant alone would miss a broken advance path.
	var start_ratio := RunnerConfig.START_SPEED / RunnerConfig.MAX_SPEED
	var cases := [
		{"name": "renderer minimum", "ratio": 0.0, "rate": 1.8},
		{"name": "gameplay minimum", "ratio": 0.35, "rate": 1.975},
		{"name": "gameplay start", "ratio": start_ratio, "rate": 2.077777777777778},
		{"name": "gameplay maximum", "ratio": 1.0, "rate": 2.3},
	]
	var observed: Array[Dictionary] = []
	for row: Dictionary in cases:
		_sample(rig, "waddle", 0.0)
		var original_roll := _roll(rig)
		rig.drive_motion(row.ratio, 0.0)
		for frame: int in 12:
			rig.tick(1.0 / 120.0)
		var elapsed := rig.animation.current_animation_position
		_check(absf(elapsed - 0.1 * float(row.rate)) < 0.00001
			and absf(angle_difference(original_roll, _roll(rig))) > deg_to_rad(1.0),
			"real waddle ticks advance actual pose at twice previous cadence: " + str(row.name))
		observed.append({"name": row.name, "ratio": row.ratio, "observed_rate": elapsed / 0.1})
		if row.ratio == 0.0:
			continue
		_sample(rig, "slide", 0.0)
		rig.drive_motion(row.ratio, 0.0)
		for frame: int in 12:
			rig.tick(1.0 / 120.0)
		_check(absf(rig.animation.current_animation_position - 0.1) < 0.00001,
			"real slide ticks keep normal clip cadence at " + str(row.name))
		_sample(rig, "jump", 0.0)
		for frame: int in range(1, 13):
			var elapsed_flight := frame / 120.0
			rig.drive_motion(row.ratio, rig._launch_speed - RunnerConfig.GRAVITY * elapsed_flight)
			rig.tick(1.0 / 120.0)
		var flight_duration := 2.0 * rig._launch_speed / RunnerConfig.GRAVITY
		var expected_jump := 0.1 / flight_duration * rig.animation.get_animation("jump").length
		_check(absf(rig.animation.current_animation_position - expected_jump) < 0.00001,
			"real jump ticks retain velocity-driven flight phase at " + str(row.name))
	_sample(rig, "waddle", 1.1)
	rig.drive_motion(start_ratio, 0.0)
	for frame: int in 12:
		rig.tick(1.0 / 120.0)
	var wrapped := fposmod(1.1 + 0.1 * 2.077777777777778, 1.2)
	_check(absf(rig.animation.current_animation_position - wrapped) < 0.00001,
		"twice-speed startup cadence crosses loop endpoint without reset or pause")
	print("[gait_cadence] " + JSON.stringify(observed))


func _pose_error(a: Transform3D, b: Transform3D) -> float:
	return maxf(a.origin.distance_to(b.origin), maxf(a.basis.x.distance_to(b.basis.x),
		maxf(a.basis.y.distance_to(b.basis.y), a.basis.z.distance_to(b.basis.z))))


func _test_slide(rig: ReviewedRunnerPenguin, source: ReviewedRunnerPenguin, skin: Dictionary) -> void:
	var unchanged_error := 0.0
	var fast_error := 0.0
	var floor_ok := true
	for step: int in 37:
		var time := 1.2 * step / 36.0
		_sample(rig, "slide", time)
		_sample(source, "slide", time, true)
		for bone: int in rig.skeleton.get_bone_count():
			if rig.skeleton.get_bone_name(bone) not in FAST_BONES:
				unchanged_error = maxf(unchanged_error, _pose_error(rig.skeleton.get_bone_pose(bone), source.skeleton.get_bone_pose(bone)))
		_sample(source, "slide", fposmod(time * 3.0, 1.2), true)
		for name: String in FAST_BONES:
			var bone := rig.skeleton.find_bone(name)
			fast_error = maxf(fast_error, _pose_error(rig.skeleton.get_bone_pose(bone), source.skeleton.get_bone_pose(bone)))
		var points := _skinned(rig, skin)
		for side: String in ["L", "R"]:
			floor_ok = floor_ok and _minimum_y(points, skin.groups[side]) >= FLOOR - SKIN_TOLERANCE
	_check(unchanged_error < 0.0001, "slide body/head/hips/flippers retain source timing and pose")
	_check(fast_error < 0.0005, "only both ankles/feet reproduce source at exactly three-times phase")
	_check(floor_ok, "faster actual slide feet do not penetrate floor")
	_sample(rig, "slide", 0.05)
	var first := rig.skeleton.get_bone_pose(rig.skeleton.find_bone("foot_L"))
	# .05 and .25 are opposite phases of the derived 0.4-second cycle.
	# .05/.15 would both sample the same sine height on opposite slopes.
	_sample(rig, "slide", 0.25)
	_check(_pose_error(first, rig.skeleton.get_bone_pose(rig.skeleton.find_bone("foot_L"))) > 0.01,
		"three-times slide track contains real alternating motion, not a frozen pose")
	for time: float in [0.45, 0.85]:
		_sample(rig, "slide", time)
		_check(_pose_error(first, rig.skeleton.get_bone_pose(rig.skeleton.find_bone("foot_L"))) < 0.0005,
			"foot cycle repeats every 0.4 seconds at " + str(time))


func _test_jump(rig: ReviewedRunnerPenguin, source: ReviewedRunnerPenguin) -> void:
	for phase: float in [0.0, 0.2, 0.5, 0.8, 1.0]:
		_sample(rig, "jump", phase)
		_sample(source, "jump", phase, true)
		var error := 0.0
		for bone: int in rig.skeleton.get_bone_count():
			error = maxf(error, _pose_error(rig.skeleton.get_bone_global_pose(bone), source.skeleton.get_bone_global_pose(bone)))
		_check(error < 0.0001 and rig.animation.assigned_animation == "jump",
			"jump remains original animation at gameplay flight phase " + str(phase))


func _head_in_socket(rig: ReviewedRunnerPenguin, skin: Dictionary, points: PackedVector3Array) -> PackedVector3Array:
	var inverse := rig.get_socket(&"head_socket").global_transform.affine_inverse()
	var result := PackedVector3Array()
	for i: int in skin.groups.head:
		result.append(inverse * points[i])
	return result


func _maximum_difference(a: PackedVector3Array, b: PackedVector3Array) -> float:
	if a.size() != b.size():
		return INF
	var result := 0.0
	for i: int in a.size():
		result = maxf(result, a[i].distance_to(b[i]))
	return result


func _test_seams_and_attachments(rig: ReviewedRunnerPenguin, skin: Dictionary) -> void:
	_sample(rig, "waddle", 0.0)
	var head := _head_in_socket(rig, skin, _skinned(rig, skin))
	_check(rig.get_socket(&"head_socket").get_child_count() > 0,
		"real head apparel attached during gait checks")
	for clip: String in ["waddle", "slide"]:
		_sample(rig, clip, 0.0)
		var start := _skinned(rig, skin)
		_sample(rig, clip, 1.2 - 0.00001)
		_check(_maximum_difference(start, _skinned(rig, skin)) < 0.001,
			"actual skinned loop seam closes without a pose pop: " + clip)
		for time: float in [0.0, 0.1, 0.25, 0.5, 0.9, 1.15]:
			_sample(rig, clip, time)
			_check(_maximum_difference(head, _head_in_socket(rig, skin, _skinned(rig, skin))) < 0.0002,
				"head apparel remains rigidly attached to actual scalp: " + clip + " " + str(time))


func _test_transitions(rig: ReviewedRunnerPenguin, skin: Dictionary) -> void:
	for pair: Array in [["waddle", ReviewedRunnerPenguin.SLIDE], ["slide", ReviewedRunnerPenguin.RUN]]:
		_sample(rig, pair[0], 0.25)
		var prior := _skinned(rig, skin)
		var head := _head_in_socket(rig, skin, prior)
		rig.set_pose(pair[1])
		var maximum_step := 0.0
		var attached := true
		for frame: int in 16:
			rig.tick(1.0 / 120.0)
			var now := _skinned(rig, skin)
			maximum_step = maxf(maximum_step, _maximum_difference(prior, now))
			attached = attached and _maximum_difference(head, _head_in_socket(rig, skin, now)) < 0.0002
			prior = now
		print("[gait_transition] pair=%s max_step_m=%.8f head_attached=%s" % [str(pair), maximum_step, str(attached)])
		_check(maximum_step < 0.16 and attached,
			"native clip blend has no single-frame body teleport or detached head gear: " + str(pair))


func _test_player_physics_boundary() -> void:
	RunnerPlayer.autopilot = false
	var player := RunnerPlayer.new()
	add_child(player)
	player.setup({})
	player.set_input_enabled(false)
	var origin := player.transform
	var capsule := player._capsule.height
	var radius := player._capsule.radius
	var vertical := player._vertical
	var distance := player.distance
	for frame: int in 30:
		player._drive_visual(1.0 / 60.0)
	_check(player.transform == origin and player._capsule.height == capsule and player._capsule.radius == radius
		and player._vertical == vertical and player.distance == distance,
		"live visual gait ticks do not alter physics root, collider, velocity or distance")
	_check(RunnerConfig.JUMP_SPEED == 9.4 and RunnerConfig.GRAVITY == 27.0
		and RunnerConfig.SLIDE_TIME == 0.72 and RunnerConfig.SLIDE_HEIGHT == 0.55,
		"gameplay jump and slide physics contract unchanged")
	player.free()
