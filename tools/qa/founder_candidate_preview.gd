extends SubViewportContainer
## Candidate-only actual runtime renderer inside the active wardrobe stage.
const Candidate = preload("res://tools/qa/founder_candidate.gd")
const PHYSICS_NODE_KEY := "@engine_physical_bone_simulator"
var state := "idle"
var error := ""
var visual: PenguinVisual
var trail: TrailEffect
var viewport: SubViewport
var camera: Camera3D
var _candidate: Candidate
var _source: Dictionary = {}
var _pose_parity := false
static var last_motion_error := ""

static func candidate_look() -> CharacterLook:
	return CharacterLook.from_legacy_config({"body":"body_classic", "species":"emperor",
		"hat":"", "goggles":"", "scarf":"scarf_red", "trail":"trail_aurora"}, CharacterLook.RenderRole.HERO)

func setup(reference: Dictionary) -> bool:
	if state != "idle": return false
	if not reference.has("camera_transform") or not reference.get("environment") is Environment \
			or not reference.get("camera_view", "") in ["game", "rear", "quarter", "front"] or not reference.get("motion") is Dictionary:
		state = "error"
		error = "Frozen runner camera, environment and actual motion sample required"
		return false
	if reference.get("camera_view") == "front" and reference.get("representation") != Candidate.FRONT_REPRESENTATION:
		state = "error"
		error = "Front preview requires explicit existing-procedural representation label"
		return false
	_source = reference.duplicate()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stretch = true
	viewport = SubViewport.new()
	viewport.name = "ActualFounderRuntimeViewport"
	viewport.own_world_3d = true
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.size = Vector2i(maxi(1, int(size.x)), maxi(1, int(size.y)))
	add_child(viewport)
	var world := Node3D.new()
	viewport.add_child(world)
	var environment := WorldEnvironment.new()
	environment.environment = reference.environment.duplicate(true)
	world.add_child(environment)
	for key: String in ["sun", "fill"]:
		var light_data: Dictionary = reference.get(key, {})
		if light_data.is_empty(): continue
		var light := DirectionalLight3D.new()
		light.transform = light_data.transform
		light.light_color = light_data.color
		light.light_energy = light_data.energy
		light.shadow_enabled = bool(light_data.get("shadow", false))
		world.add_child(light)
	visual = PenguinVisual.new()
	world.add_child(visual)
	visual.setup_runner_look(candidate_look())
	if not visual.is_reviewed_runner_visible():
		state = "error"
		error = "Approved reviewed runner unavailable; no substitute preview"
		return false
	trail = TrailEffect.create("trail_aurora")
	world.add_child(trail)
	_candidate = Candidate.new()
	var applied: Dictionary = _candidate.apply_to(visual, trail)
	if not applied.get("ok", false):
		state = "error"
		error = String(applied.get("error", "Founder material unavailable"))
		return false
	camera = Camera3D.new()
	camera.transform = reference.camera_transform
	camera.fov = float(reference.fov)
	camera.keep_aspect = int(reference.get("keep_aspect", Camera3D.KEEP_HEIGHT))
	camera.current = true
	world.add_child(camera)
	if reference.camera_view == "front":
		# Explicit inspection view only. Do not route the live runner or real
		# catch through this facade, and do not claim reviewed-rig pose parity.
		visual.set_pose(PenguinVisual.Pose.IDLE)
		visual.drive_motion(0.0, 0.0, 0.0, 0.0, true)
		visual._runner_front_fallback = true
		visual._apply_runner_visibility()
		visual.tick(0.0, 0.0)
	else:
		_pose_parity = restore_frozen_motion(visual, reference.motion)
	if reference.camera_view != "front" and not _pose_parity:
		state = "error"
		error = "Frozen actual reviewed pose/apparel parity failed: " + last_motion_error
		return false
	# Inset is a frozen appearance comparison, never a synthetic moving trail.
	trail.set_motion(0, RunnerConfig.MAX_SPEED, false)
	state = "ready"
	return true

func snapshot() -> Dictionary:
	var front: bool = String(_source.get("camera_view", "")) == "front"
	return {"status":state, "error":error, "actual_runtime_visual":true,
		"candidate":_candidate.snapshot() if _candidate != null else {},
		"camera_view":_source.get("camera_view", ""),
		"camera_provenance":"Explicit front inspection camera; original procedural scale and runtime lighting" if front else "Frozen real RunnerGame camera relative to player; no body rescaling",
		"representation":Candidate.FRONT_REPRESENTATION if front else "Actual reviewed rear runner",
		"motion":"Existing procedural idle pose; no authored motion parity claim" if front else "Exact frozen actual reviewed clip, blended bone poses, sockets and scarf phase; motion acceptance uses runner sequence",
		"pose_parity":_pose_parity, "clip":_source.get("motion", {}).get("clip", ""),
		"clip_time":_source.get("motion", {}).get("clip_time", 0.0),
		"apparel_clock":_source.get("motion", {}).get("apparel_clock", 0.0),
		"front_catch_fidelity":"Procedural front and actual rear catch require separate visual review",
		"authored_front_fidelity":false, "human_motion_approval":false}

static func capture_motion(source: PenguinVisual) -> Dictionary:
	if source == null or not source.is_reviewed_runner_visible(): return {}
	var rig := source._runner_backend
	var bones: Array = []
	for i: int in rig.skeleton.get_bone_count():
		bones.append({"name":rig.skeleton.get_bone_name(i), "position":rig.skeleton.get_bone_pose_position(i),
			"rotation":rig.skeleton.get_bone_pose_rotation(i), "scale":rig.skeleton.get_bone_pose_scale(i)})
	var nodes := {".":rig.transform}
	for child: Node in rig.find_children("*", "Node3D", true, false):
		# Godot creates this simulator with a globally unique @...@N name for
		# each Skeleton3D. Preserve its transform under its stable type identity.
		var key := PHYSICS_NODE_KEY if child is PhysicalBoneSimulator3D else String(rig.get_path_to(child))
		if nodes.has(key): return {} # Ambiguous topology must never silently merge.
		nodes[key] = (child as Node3D).transform
	var cloth: Dictionary = {}
	for tail in rig._apparel_tails: cloth[String(rig.get_path_to(tail))] = tail.mesh
	return {"pose":int(source.pose), "visual_transform":source.transform, "speed_ratio":source._driven_speed_ratio,
		"grounded":source._driven_grounded, "vertical_speed":source._driven_vertical_speed,
		"turn":source._driven_turn, "slope":source._driven_slope,
		"clip":String(rig.animation.assigned_animation), "clip_time":rig.animation.current_animation_position,
		"clip_speed_scale":rig.animation.speed_scale, "action":rig.action, "phase":rig.phase,
		"apparel_clock":rig._apparel_clock, "rig_pose":rig._pose, "bones":bones, "nodes":nodes, "cloth":cloth}

static func _pose_node(rig: ReviewedRunnerPenguin, path: String) -> Node3D:
	if path != PHYSICS_NODE_KEY: return rig.get_node_or_null(NodePath(path)) as Node3D
	var simulators := rig.skeleton.find_children("*", "PhysicalBoneSimulator3D", true, false)
	return simulators[0] as Node3D if simulators.size() == 1 else null

static func restore_frozen_motion(target: PenguinVisual, sample: Dictionary) -> bool:
	last_motion_error = ""
	if sample.is_empty() or not target.is_reviewed_runner_visible(): return _motion_fail("Missing sample or visible reviewed target")
	var rig := target._runner_backend
	if not sample.get("bones") is Array or sample.bones.size() != rig.skeleton.get_bone_count() \
			or not sample.get("nodes") is Dictionary or not sample.get("cloth") is Dictionary \
			or not rig.animation.has_animation(String(sample.get("clip", ""))): return _motion_fail("Sample bone/node/cloth/clip contract differs")
	for i: int in sample.bones.size():
		if sample.bones[i].name != rig.skeleton.get_bone_name(i): return _motion_fail("Bone name differs: " + str(i))
	for path: String in sample.nodes:
		if _pose_node(rig, path) == null: return _motion_fail("Missing or ambiguous pose node: " + path)
	for path: String in sample.cloth:
		if not rig.get_node_or_null(NodePath(path)) is MeshInstance3D: return _motion_fail("Missing cloth node: " + path)
	var speed := float(sample.speed_ratio)
	target.drive_motion(speed, float(sample.turn), float(sample.slope), float(sample.vertical_speed), bool(sample.grounded))
	target.set_pose(int(sample.pose) as PenguinVisual.Pose)
	target.tick(0.0, speed)
	# Replaying facade _time as elapsed seconds loses blends and scarf phase.
	# Preserve the actual sampled clip AND local bone poses from the real runner.
	rig.animation.play(String(sample.clip), 0.0)
	rig.animation.speed_scale = float(sample.clip_speed_scale)
	rig.animation.seek(float(sample.clip_time), true)
	rig.animation.advance(0.0)
	for i: int in sample.bones.size():
		var bone: Dictionary = sample.bones[i]
		rig.skeleton.set_bone_pose_position(i, bone.position)
		rig.skeleton.set_bone_pose_rotation(i, bone.rotation)
		rig.skeleton.set_bone_pose_scale(i, bone.scale)
	rig.skeleton.force_update_all_bone_transforms()
	for path: String in sample.nodes:
		_pose_node(rig, path).transform = sample.nodes[path]
	for path: String in sample.cloth:
		(rig.get_node(NodePath(path)) as MeshInstance3D).mesh = sample.cloth[path]
	rig.action = sample.action
	rig.phase = float(sample.phase)
	rig._pose = int(sample.rig_pose)
	rig._apparel_clock = float(sample.apparel_clock)
	target.transform = sample.visual_transform
	last_motion_error = motion_difference(capture_motion(target), sample)
	return last_motion_error.is_empty()

static func _motion_fail(reason: String) -> bool:
	last_motion_error = reason
	return false

static func motion_matches(actual: Dictionary, expected: Dictionary) -> bool:
	return motion_difference(actual, expected).is_empty()

static func motion_difference(actual: Dictionary, expected: Dictionary) -> String:
	if actual.is_empty() or expected.is_empty(): return "Actual or expected motion empty"
	for key: String in ["pose", "clip", "action", "rig_pose", "cloth", "grounded"]:
		if actual.get(key) != expected.get(key): return "%s differs: actual=%s expected=%s" % [key, str(actual.get(key)), str(expected.get(key))]
	for key: String in ["clip_time", "clip_speed_scale", "phase", "apparel_clock", "speed_ratio", "vertical_speed", "turn", "slope"]:
		if not is_equal_approx(float(actual.get(key, INF)), float(expected.get(key, -INF))): return "%s differs: actual=%s expected=%s" % [key, str(actual.get(key)), str(expected.get(key))]
	if not (actual.visual_transform as Transform3D).is_equal_approx(expected.visual_transform): return "Visual transform differs"
	if actual.bones.size() != expected.bones.size() or actual.nodes.size() != expected.nodes.size(): return "Bone/node count differs"
	for path: String in expected.nodes:
		if not actual.nodes.has(path) or not (actual.nodes[path] as Transform3D).is_equal_approx(expected.nodes[path]): return "Pose node transform differs: " + path
	for i: int in expected.bones.size():
		var a: Dictionary = actual.bones[i]
		var b: Dictionary = expected.bones[i]
		if a.name != b.name or not (a.position as Vector3).is_equal_approx(b.position) \
				or not (a.rotation as Quaternion).is_equal_approx(b.rotation) or not (a.scale as Vector3).is_equal_approx(b.scale): return "Bone pose differs: " + String(b.name) + "; actual=" + str(a) + "; expected=" + str(b)
	return ""

func teardown() -> void:
	if is_instance_valid(trail): trail.emitting = false
	if _candidate != null: _candidate.restore()
	_candidate = null
	state = "stopped"

func _exit_tree() -> void:
	teardown()
