extends Node
## Shipping track/player integration, not an illustration-scale assertion.
## Coordinator executes through the serialized build wrapper after art integration.

const PickupArt = preload("res://scripts/runner/runner_pickup_reference_art.gd")

# Headless RenderingServer has no real MultiMesh storage and reads identity
# transforms. Observe production renderer submissions before that boundary,
# while still invoking the real submission implementation.
class ObservedSeaTrack:
	extends RunnerTrack
	var sea_submissions: Array[Transform3D] = []

	func _add_multimesh(parent: Node3D, mesh: Mesh, transforms: Array[Transform3D],
			material: Material, name_hint: String, range_base: float,
			colors: PackedColorArray = PackedColorArray(),
			gameplay_surface: bool = false) -> MultiMeshInstance3D:
		if name_hint.begins_with("ReferenceSeaIce_"):
			sea_submissions.append_array(transforms.duplicate())
		return super._add_multimesh(parent, mesh, transforms, material, name_hint,
			range_base, colors, gameplay_surface)

var checks: int = 0
var failures: int = 0

func _ready() -> void:
	RunnerPlayer.autopilot = false
	_test_pickup_identity()
	_test_water_ice()
	_test_ramp_motion_setting()
	for run_speed: float in [RunnerConfig.START_SPEED, RunnerConfig.MAX_SPEED]:
		for fps: int in [30, 60]:
			await _test_ramp(run_speed, fps)
			await _test_barrier(run_speed, fps, false)
			await _test_barrier(run_speed, fps, true)
	print("[runner_world_pickups] %d/%d passed" % [checks - failures, checks])
	get_tree().quit(1 if failures else 0)

func _test_ramp_motion_setting() -> void:
	var access: Dictionary = SettingsManager.settings.get("accessibility", {})
	var old: Variant = access.get("reduced_flashing", false)
	access["reduced_flashing"] = false
	var mat := RunnerExpeditionObstacles.ramp_material()
	_check(bool(mat.get_shader_parameter("animate_arrows")), "ramp arrows animate with ordinary motion")
	access["reduced_flashing"] = true
	SettingsManager.setting_changed.emit("accessibility/reduced_flashing", true)
	_check(not bool(mat.get_shader_parameter("animate_arrows")), "existing ramp material stops immediately on Reduced Motion")
	access["reduced_flashing"] = false
	SettingsManager.setting_changed.emit("accessibility/reduced_flashing", false)
	_check(bool(mat.get_shader_parameter("animate_arrows")), "existing ramp material resumes without rebuilding ramps")
	access["reduced_flashing"] = old
	SettingsManager.setting_changed.emit("accessibility/reduced_flashing", old)

func _track() -> RunnerTrack:
	var track := RunnerTrack.new()
	track._headless = false
	track._lane_jump_z = PackedFloat32Array([1.0e9, 1.0e9, 1.0e9])
	track._lane_slide_z = PackedFloat32Array([1.0e9, 1.0e9, 1.0e9])
	add_child(track)
	return track

func _hazard(chunk: Node) -> Area3D:
	for child: Node in chunk.get_children():
		if child is Area3D and child.is_in_group(RunnerConfig.GROUP_HAZARD):
			return child as Area3D
	return null

func _vertices(node: Node3D, relative: Transform3D = Transform3D.IDENTITY) -> PackedVector3Array:
	var points := PackedVector3Array()
	if node is MeshInstance3D and node.mesh != null:
		for vertex: Vector3 in node.mesh.get_faces():
			points.append(relative * vertex)
	for child: Node in node.get_children():
		if child is Node3D:
			points.append_array(_vertices(child, relative * child.transform))
	return points

func _obstacle_vertices(chunk: Node3D, hazard: Node3D, batch_prefix: String) -> PackedVector3Array:
	var points := _vertices(hazard)
	var to_hazard := hazard.transform.affine_inverse()
	for child: Node in chunk.get_children():
		if not (child is MultiMeshInstance3D) or not child.name.begins_with(batch_prefix):
			continue
		var mmi := child as MultiMeshInstance3D
		if mmi.multimesh == null or mmi.multimesh.mesh == null:
			continue
		var faces := mmi.multimesh.mesh.get_faces()
		var transforms: Array = mmi.get_meta("instance_transforms", []) as Array
		if transforms.is_empty():
			for i: int in mmi.multimesh.instance_count:
				transforms.append(mmi.multimesh.get_instance_transform(i))
		for raw_xform: Variant in transforms:
			var local := to_hazard * mmi.transform * (raw_xform as Transform3D)
			for vertex: Vector3 in faces:
				points.append(local * vertex)
	return points

func _test_ramp(run_speed: float, fps: int) -> void:
	var label := "ramp_%.0fmps_%dfps" % [run_speed, fps]
	var track := _track()
	var chunk := RunnerTrack.RunnerChunk.new()
	track.add_child(chunk)
	var obstacle_z := -run_speed * 0.32
	_check(track._add_obstacle(chunk, RunnerTrack.Kind.RAMP, 1, 1, obstacle_z), label + " production placement")
	chunk.finish(false)
	var ramp := _hazard(chunk)
	if ramp == null:
		_check(false, label + " production ramp exists")
		track.free()
		return
	var points := _obstacle_vertices(chunk, ramp, "ObstacleRamps")
	var min_x := INF
	var max_x := -INF
	for point: Vector3 in points:
		min_x = minf(min_x, point.x)
		max_x = maxf(max_x, point.x)
	_check(not points.is_empty() and min_x >= -(RunnerConfig.LANE_WIDTH - 0.16) * 0.5 and max_x <= (RunnerConfig.LANE_WIDTH - 0.16) * 0.5,
		label + " all painted ramp geometry fits one lane with side clearance")
	var ramp_shape := ramp.get_child(0) as CollisionShape3D
	_check(is_equal_approx((ramp_shape.shape as BoxShape3D).size.x, 2.55),
		label + " wider artwork preserves original launch trigger width")
	await get_tree().physics_frame
	await get_tree().physics_frame
	for lane: int in [0, 1, 2]:
		var player := RunnerPlayer.new()
		add_child(player)
		player.lane = lane
		player.setup({})
		var launches: Array[int] = [0]
		player.ramp_launched.connect(func() -> void: launches[0] += 1)
		var peak := 0.0
		for frame: int in ceili(0.8 * float(fps)):
			# Same-frame shape query bypasses stale physics-frame cache while
			# retaining actual production launch/damage resolution and movement.
			player._shape_changed_physics_frame = Engine.get_physics_frames()
			player.tick(1.0 / float(fps), run_speed)
			peak = maxf(peak, player.position.y)
		_check(launches[0] == (1 if lane == 1 else 0), label + " lane%d launch count" % lane)
		_check(player.hits_left == RunnerConfig.MAX_HITS, label + " lane%d no damage" % lane)
		_check(peak > 2.0 if lane == 1 else is_zero_approx(peak), label + " lane%d actual flight" % lane)
		player.free()
	track.free()
	await get_tree().process_frame

func _test_barrier(run_speed: float, fps: int, guided: bool) -> void:
	var label := "%s_bar_%.0fmps_%dfps" % ["guided" if guided else "full", run_speed, fps]
	var track := _track()
	var chunk := RunnerTrack.RunnerChunk.new()
	chunk.pattern = RunnerTrack.Pattern.GUIDED_OPENING if guided else RunnerTrack.Pattern.OPEN
	track.add_child(chunk)
	var obstacle_z := -run_speed * 0.32
	_check(track._add_obstacle(chunk, RunnerTrack.Kind.BAR, 1 if guided else 0,
		1 if guided else RunnerConfig.LANE_COUNT, obstacle_z), label + " production placement")
	chunk.finish(false)
	var barrier := _hazard(chunk)
	if barrier == null:
		_check(false, label + " production barrier exists")
		track.free()
		return
	# Find lowest painted geometry crossing center of the opening. Supports
	# stay outside this slice; test catches an illustration scaled too tall.
	var points := _obstacle_vertices(chunk, barrier, "ObstacleBars_")
	var painted_clearance := INF
	for triangle: int in points.size() / 3:
		for edge: int in 3:
			var a := points[triangle * 3 + edge]
			var b := points[triangle * 3 + (edge + 1) % 3]
			if is_zero_approx(a.x):
				painted_clearance = minf(painted_clearance, a.y)
			if a.x * b.x < 0.0:
				painted_clearance = minf(painted_clearance, lerpf(a.y, b.y, -a.x / (b.x - a.x)))
	_check(painted_clearance > 0.85 and painted_clearance < RunnerConfig.STAND_HEIGHT,
		label + " visible opening clears slide capsule but blocks upright height")
	var shape := barrier.get_child(0) as CollisionShape3D
	var box := shape.shape as BoxShape3D
	_check(absf(painted_clearance - (shape.position.y - box.size.y * 0.5)) < 0.06,
		label + " visible crossbar bottom matches actual collider")
	await get_tree().physics_frame
	await get_tree().physics_frame
	for should_slide: bool in [false, true]:
		var player := RunnerPlayer.new()
		add_child(player)
		player.setup({})
		if should_slide:
			player.slide()
		var sampled_band := 0
		for frame: int in ceili(0.6 * float(fps)):
			player._shape_changed_physics_frame = Engine.get_physics_frames()
			player.tick(1.0 / float(fps), run_speed)
			if absf(player.position.z - obstacle_z) < box.size.z * 0.5 + player._capsule.radius:
				sampled_band += 1
		_check(sampled_band > 0, label + " sampled contact band")
		_check(player.hits_left == RunnerConfig.MAX_HITS - (0 if should_slide else 1),
			label + (" timed slide clears real crossbar" if should_slide else " upright control takes damage"))
		if should_slide:
			player._advance_slide(RunnerConfig.SLIDE_TIME)
			_check(player.state == RunnerPlayer.State.RUN, label + " slide ends after finite window")
		player.free()
	track.free()
	await get_tree().process_frame

func _test_pickup_identity() -> void:
	var track := _track()
	var chunk := RunnerTrack.RunnerChunk.new()
	track.add_child(chunk)
	var prior_regions: Array[Rect2] = []
	var prior_materials: Array[Material] = []
	for id: StringName in RunnerConfig.POWERUP_IDS:
		track._add_powerup(chunk, 1, -20.0, id)
		var pickup := chunk.get_child(chunk.get_child_count() - 1) as RunnerTrack.RunnerPowerup
		_check(pickup != null, String(id) + " production pickup exists")
		if pickup == null:
			continue
		var visual := pickup.body.get_child(0) as MeshInstance3D
		var mat := visual.material_override as StandardMaterial3D
		var texture_size := Vector2(mat.albedo_texture.get_size())
		var region := Rect2(Vector2(mat.uv1_offset.x, mat.uv1_offset.y) * texture_size,
			Vector2(mat.uv1_scale.x, mat.uv1_scale.y) * texture_size)
		var independent := not prior_materials.has(mat)
		for other: Rect2 in prior_regions:
			independent = independent and not other.intersects(region)
		_check(independent and Rect2(Vector2.ZERO, texture_size).encloses(region),
			String(id) + " distinct valid atlas region and material")
		prior_regions.append(region)
		prior_materials.append(mat)
		var aura := pickup.body.get_node_or_null("Aura") as MeshInstance3D
		_check(aura != null and aura.position.z < visual.position.z,
			String(id) + " colored aura exists behind opaque identity")
		var access: Dictionary = SettingsManager.settings["accessibility"]
		var prior: Variant = access.get("reduced_flashing", false)
		access["reduced_flashing"] = false
		pickup._process(0.0)
		var before := pickup.body.position.y
		pickup._process(0.4)
		_check(absf(before - pickup.body.position.y) > 0.05,
			String(id) + " real presentation visibly bobs")
		var sparkle := pickup.body.get_node_or_null("Glint0") as MeshInstance3D
		var sparkle_before := sparkle.position if sparkle != null else Vector3.ZERO
		pickup._process(0.4)
		_check(sparkle != null and sparkle.position.distance_to(sparkle_before) > 0.1,
			String(id) + " production sparkle orbits")
		access["reduced_flashing"] = true
		pickup._process(0.0)
		var calm_face := visual.transform
		var calm_aura := aura.transform if aura != null else Transform3D.IDENTITY
		var calm := pickup.body.transform
		var calm_sparkle := sparkle.transform if sparkle != null else Transform3D.IDENTITY
		pickup._process(0.4)
		_check(pickup.body.transform == calm and sparkle != null and sparkle.transform == calm_sparkle,
			String(id) + " reduced motion stops bob and sparkle")
		_check(visual.transform == calm_face and aura != null and aura.transform == calm_aura,
			String(id) + " reduced motion freezes multi-axis pivot and starburst")
		access["reduced_flashing"] = false
		_check(mat.billboard_mode == BaseMaterial3D.BILLBOARD_DISABLED,
			String(id) + " billboard cannot cancel authored pivot")
		var all_facing := true
		var minimum := Vector3.ONE * INF
		var maximum := Vector3.ONE * -INF
		var minimum_pulse := INF
		var maximum_pulse := -INF
		for sample: int in 48:
			pickup._process(0.17)
			minimum = minimum.min(visual.rotation)
			maximum = maximum.max(visual.rotation)
			all_facing = all_facing and visual.basis.z.dot(Vector3.BACK) > 0.85
			if aura != null:
				minimum_pulse = minf(minimum_pulse, aura.scale.x)
				maximum_pulse = maxf(maximum_pulse, aura.scale.x)
		_check(all_facing, String(id) + " pivot never turns identity edge-on")
		_check((maximum - minimum).x > 0.35 and (maximum - minimum).y > 0.6 and (maximum - minimum).z > 0.2,
			String(id) + " actual face pivots visibly on all three axes")
		_check(maximum_pulse - minimum_pulse > 0.35,
			String(id) + " starburst visibly expands and contracts")
		_check(aura != null and aura.mesh is ArrayMesh and aura.mesh.get_faces().size() >= 288,
			String(id) + " feathered starburst geometry replaces circular texture")
		access["reduced_flashing"] = prior
		_check(pickup.collect() == id and pickup.collect() == &"",
			String(id) + " real collection awards correct power exactly once")
	track.free()

func _test_water_ice() -> void:
	for id: StringName in [&"sea_large", &"sea_small"]:
		var mesh := PickupArt.mesh(id)
		var bounds := mesh.get_aabb()
		_check(bounds.position.y < 0.0 and bounds.end.y > 0.0,
			String(id) + " authored mesh straddles waterline with submerged skirt")
	var track := ObservedSeaTrack.new()
	track._headless = false
	add_child(track)
	var placed := false
	# Bounded seeded placement exercises production scenery, including its
	# sparse art-RNG choice; no fabricated transform is used as evidence.
	for seed_value: int in range(1, 9):
		var chunk := RunnerTrack.RunnerChunk.new()
		chunk.index = 1
		track.add_child(chunk)
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_value
		track._build_bergs(chunk, rng, RunnerTrack.Biome.DAY)
		for transform: Transform3D in track.sea_submissions:
			placed = true
			_check(absf(transform.origin.y - RunnerPaintedSea.SEA_HEIGHT) < 0.06,
				"production water iceberg placed at real sea plane")
			_check(absf(transform.origin.x) > RunnerConfig.DECK_HALF_WIDTH,
				"water scenery stays outside playable course")
		if placed:
			break
	_check(placed, "production seeded scenery emits reference sea ice")
	track.free()


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("[runner_world_pickups] " + label)
