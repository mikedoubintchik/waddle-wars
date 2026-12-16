extends Node
const Seal = preload("res://scripts/runner/runner_reference_seal.gd")
var checks := 0
var failures := 0

func _ready() -> void:
	var mesh := Seal.mesh()
	_check(mesh == Seal.mesh() and mesh == RunnerTrack._seal_mesh(), "single cached seal shared with live track")
	_check(mesh.get_surface_count() == 1, "single draw surface")
	_check(mesh is QuadMesh and mesh.get_faces().size() == 6, "reference uses two cached triangles")
	var region: Rect2 = Seal.Art.REGIONS[&"seal"]
	_check(is_equal_approx(mesh.size.x / mesh.size.y, region.size.x / region.size.y), "seal image aspect preserved")
	var box := mesh.get_aabb()
	_check(is_equal_approx(box.position.y + Seal.Art.SEAL_FOOT_PADDING * mesh.size.y / region.size.y, -0.01) and box.end.y <= RunnerTrack.SEAL_HEIGHT + 0.08, "visible seal foot grounded despite atlas padding")
	var material := Seal.material()
	var flipped := Seal.material(true)
	_check(material == Seal.material() and flipped == Seal.material(true), "both travel facings cached")
	_check(material.albedo_texture != null and material.albedo_texture == flipped.albedo_texture
		and material.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR,
		"one reference atlas with depth-tested cutout")
	_check(material.billboard_mode == BaseMaterial3D.BILLBOARD_FIXED_Y
		and material.cull_mode == BaseMaterial3D.CULL_DISABLED, "camera-facing grounded two-sided art")
	_check(is_equal_approx(material.uv1_scale.x, -flipped.uv1_scale.x)
		and is_equal_approx(material.uv1_offset.x + material.uv1_scale.x, flipped.uv1_offset.x),
		"UV flip retains exact same seal region")
	var track := RunnerTrack.new()
	add_child(track)
	track._headless = false
	var chunk := RunnerTrack.RunnerChunk.new()
	track.add_child(chunk)
	_check(track._add_seal(chunk, -20.0, 0.4, 6.8), "live seal placement accepted")
	var seal: RunnerTrack.RunnerMover
	for child: Node in chunk.get_children():
		if child is RunnerTrack.RunnerMover: seal = child
	_check(seal != null, "live mover retained")
	if seal != null:
		var collider := (seal.get_child(0) as CollisionShape3D).shape as BoxShape3D
		_check(collider.size == Vector3(RunnerTrack.SEAL_COLLISION_WIDTH,
			RunnerTrack.SEAL_HEIGHT, RunnerTrack.SEAL_GIRTH * 2.1), "compact body has forgiving collision edges")
		var visual := seal.body as MeshInstance3D
		_check(visual.mesh == mesh and visual.material_override == material, "live visual uses exact reference mesh/material")
		_check(seal.sweep + mesh.size.x * 0.5 < RunnerConfig.DECK_HALF_WIDTH - 0.05,
			"seal stays inside deck edge at both outer lanes")
		_check(visual.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "flat seal card uses grounded contact shading only")
		_check(is_equal_approx(seal.phase, 0.4) and is_equal_approx(seal.omega, TAU / 6.8)
			and is_equal_approx(seal.sweep, RunnerTrack.SEAL_SWEEP), "crossing timing and sweep configured")
		var right_time := (PI * 0.5 - seal.phase) / seal.omega
		var middle_time := (PI - seal.phase) / seal.omega
		var left_time := (PI * 1.5 - seal.phase) / seal.omega
		seal.prime_elapsed(right_time)
		_check(absf(seal.position.x - RunnerConfig.lane_x(2)) < 0.05,
			"seal reaches right outer lane")
		_check(absf(RunnerConfig.lane_x(1) - seal.position.x) > collider.size.x * 0.5 + 0.42,
			"center lane stays clear at right edge")
		seal.prime_elapsed(middle_time)
		_check(absf(seal.position.x - RunnerConfig.lane_x(1)) < 0.05,
			"seal crosses middle lane between outer lanes")
		seal.prime_elapsed(left_time)
		_check(absf(seal.position.x - RunnerConfig.lane_x(0)) < 0.05,
			"seal reaches left outer lane")
		_check(absf(RunnerConfig.lane_x(1) - seal.position.x) > collider.size.x * 0.5 + 0.42,
			"center lane stays clear at left edge")
		seal.prime_elapsed(0.1)
		_check(visual.rotation == Vector3.ZERO and visual.material_override == flipped,
			"rightward travel flips artwork without turning card edge-on")
		seal.prime_elapsed(3.4)
		_check(visual.rotation == Vector3.ZERO and visual.material_override == material,
			"leftward travel restores original reference facing")
		_check(mesh.size.x >= 2.9 and mesh.size.x <= 3.1, "jumpable reference artwork width")
		var all_phases_safe := true
		for sample: int in 721:
			seal.prime_elapsed(0.001 + float(sample) * 6.8 / 720.0)
			var clear_lanes := 0
			for candidate_lane: int in RunnerConfig.LANE_COUNT:
				if absf(RunnerConfig.lane_x(candidate_lane) - seal.position.x) > collider.size.x * 0.5 + 0.42 + 0.15:
					clear_lanes += 1
			all_phases_safe = all_phases_safe and clear_lanes >= 1
		_check(all_phases_safe, "every crossing phase leaves capsule plus15cm escape clearance")
		_check(not track._add_seal(chunk, -25.4, 0.0, 4.2), "reject unsafe5.4m seal train gap")
		_check(not track._add_obstacle(chunk, RunnerTrack.Kind.BLOCK, 0, 1, -30.0), "reserve exit from wide seal")
		var next_chunk := RunnerTrack.RunnerChunk.new()
		next_chunk.position.z = -36.0
		track.add_child(next_chunk)
		_check(track._add_seal(next_chunk, -2.0, 0.0, 4.2), "accept18m inter-chunk encounter gap")
		_check(not track._add_seal(next_chunk, -10.0, 0.0, 4.2), "reject8m inter-group seal gap")
		# Bot must take both lane steps rather than stay in equally blocked outer/center lanes.
		var bot := RunnerPlayer.new()
		add_child(bot)
		bot._capsule = CapsuleShape3D.new()
		bot._capsule.radius = 0.42
		bot.lane = 0
		bot.position = Vector3(RunnerConfig.lane_x(0), 0.0, -10.0)
		bot.speed = 27.0
		# Mid-crossing still straddles two lanes and requires a two-step escape.
		seal.position.x = -RunnerTrack.SEAL_SWEEP * 0.5
		bot._autopilot(0.2)
		_check(bot.lane == 1, "bot begins two-step escape through center")
		bot._advance_lane(0.16)
		bot._autopilot(0.2)
		_check(bot.lane == 2, "bot reaches clear opposite outer lane")
		bot.free()
	track.free()
	print("[runner_reference_seal] %d/%d passed; triangles=2" % [checks - failures, checks])
	get_tree().quit(1 if failures else 0)

func _check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("[runner_reference_seal] " + message)
