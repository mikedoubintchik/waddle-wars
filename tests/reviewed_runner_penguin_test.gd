extends Node
## Real production player, persisted GLB and materials; no QA replacement rig.

var passed := 0
var failed := 0


func _ready() -> void:
	RunnerPlayer.autopilot = false
	_test_floor_selection()
	_test_countdown_floor()
	_test_runtime_player()
	_test_supported_looks()
	_test_equipped_reviewed_looks()
	_test_requested_species_integration()
	_test_apparel_surface_winding()
	_test_skinned_head_clearance()
	_test_skinned_crown_seating()
	print("[reviewed_runner_penguin] %d passed, %d failed" % [passed, failed])
	get_tree().quit(1 if failed else 0)


func _check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		push_error("[reviewed_runner_penguin] " + label)


func _player(config: Dictionary = {}) -> RunnerPlayer:
	var player := RunnerPlayer.new()
	add_child(player)
	player.setup(config)
	player.set_input_enabled(false)
	return player


func _visible_meshes(root: Node3D) -> int:
	var count := 0
	for raw: Node in root.find_children("*", "MeshInstance3D", true, false):
		if (raw as MeshInstance3D).is_visible_in_tree():
			count += 1
	return count


func _test_runtime_player() -> void:
	var player := _player()
	var visual := player._visual
	_check(visual.has_reviewed_runner_backend(), "default classic runner selects reviewed model")
	if not visual.has_reviewed_runner_backend():
		player.free()
		return
	var rig := visual._runner_backend
	var reviewed_height := RunnerCameraComposition.authored_height(visual)
	_check(is_equal_approx(reviewed_height, 1.05), "camera measures reviewed rest height instead of legacy fallback")
	var fallback_scale := visual._scale_root.scale
	visual._scale_root.scale *= 10.0
	_check(is_equal_approx(RunnerCameraComposition.authored_height(visual), reviewed_height),
		"hidden procedural fallback cannot inflate reviewed camera height")
	visual._scale_root.scale = fallback_scale
	_check(FileAccess.get_sha256(ReviewedRunnerPenguin.MODEL_PATH) == ReviewedRunnerPenguin.MODEL_SHA256,
		"runtime GLB equals reviewed source bytes")
	_check(rig.scale.is_equal_approx(Vector3.ONE * ReviewedRunnerPenguin.GAME_SCALE), "reviewed physical scale")
	_check(_visible_meshes(visual) == 1 and not visual._scale_root.visible,
		"one visible skinned mesh, hidden procedural fallback")
	var mesh := rig.model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var material := mesh.get_active_material(0) as StandardMaterial3D
	_check(mesh.material_override == null and mesh.material_overlay == null
		and mesh.get_surface_override_material(0) == null, "no material substitution or overlay")
	_check(material != null and is_equal_approx(material.metallic_specular, 0.15)
		and is_equal_approx(material.normal_scale, 0.65), "reviewed specular and normal scale")
	for slot: int in [BaseMaterial3D.TEXTURE_ALBEDO, BaseMaterial3D.TEXTURE_NORMAL, BaseMaterial3D.TEXTURE_ROUGHNESS]:
		var texture := material.get_texture(slot) as PortableCompressedTexture2D
		var exact := texture != null
		if exact:
			var persisted := texture.get_image()
			var regenerated: Image = persisted.duplicate()
			regenerated.clear_mipmaps()
			exact = persisted.get_size() == Vector2i(1024, 1024) and persisted.has_mipmaps() \
				and texture.get_compression_mode() == PortableCompressedTexture2D.COMPRESSION_MODE_LOSSLESS \
				and regenerated.generate_mipmaps(slot == BaseMaterial3D.TEXTURE_NORMAL) == OK \
				and regenerated.get_data() == persisted.get_data()
		_check(exact, "source-preserving normal-aware lossless mip chain, slot " + str(slot))
	var binding: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/art/characters/runner_penguin_v1.json"))
	_check(rig.skeleton.get_bone_count() == 15, "fresh fifteen-bone skeleton")
	for name: String in ReviewedRunnerPenguin.CLIPS:
		var clip := rig.animation.get_animation(name)
		var expected: Dictionary = binding.clips[name]
		var tracks_exact: bool = clip.get_track_count() == expected.tracks.size()
		for track: int in clip.get_track_count():
			var property: String = {Animation.TYPE_POSITION_3D: "translation", Animation.TYPE_ROTATION_3D: "rotation", Animation.TYPE_SCALE_3D: "scale"}.get(clip.track_get_type(track), "")
			var bone := String(clip.track_get_path(track).get_subname(0))
			for source: Dictionary in expected.tracks:
				if source.joint == bone and source.path == property and not source.constant:
					tracks_exact = tracks_exact and clip.track_get_key_count(track) == source.keys
		_check(tracks_exact and is_equal_approx(clip.length, expected.duration)
			and clip.loop_mode == (Animation.LOOP_LINEAR if expected.loop else Animation.LOOP_NONE),
			"unoptimized source keys and clip contract " + name)
	visual.set_runner_floor_height(0.022)
	var seated := rig.position
	var physics_origin := player.position
	visual.set_pose(PenguinVisual.Pose.RUN)
	for frame: int in 12:
		player._drive_visual(1.0 / 60.0)
		_check(_visible_meshes(visual) == 1, "ordinary live tick cannot reveal original, frame " + str(frame))
	_check(rig.action == "waddle" and rig.animation.current_animation_position > 0.0,
		"live player advances strong authored waddle")
	_check(player.position == physics_origin, "articulation never moves physics root")
	# Leave the input-isolated presentation segment before real action checks.
	player.set_input_enabled(true)
	player.jump()
	player._vertical = 0.0
	player.position.y = 1.0
	player._drive_visual(0.20)
	rig.skeleton.force_update_all_bone_transforms()
	var torso := rig.skeleton.find_bone("torso")
	var deformation := rig.skeleton.get_bone_global_pose(torso) * rig.skeleton.get_bone_global_rest(torso).affine_inverse()
	_check(rig.action == "jump" and is_equal_approx(rig.phase, 0.5), "jump phase follows gameplay apex velocity")
	_check(deformation.basis.get_euler().x < deg_to_rad(-20.0), "authored forward lean survives live jump adapter")
	_check(rig.position.is_equal_approx(seated) and is_equal_approx(player.position.y, 1.0),
		"jump adds no second ballistic height")
	_check(is_zero_approx(visual.rotation.x), "facade does not counter-tilt authored airborne lean")
	player.slide()
	player._drive_visual(1.0 / 60.0)
	_check(rig.phase > 0.7 and player.state == RunnerPlayer.State.JUMP, "fast-fall updates actual airborne articulation")
	player.position.y = 0.001
	player._advance_vertical(0.05)
	player._drive_visual(0.20)
	var expected_slide_capsule := maxf(RunnerConfig.SLIDE_HEIGHT, player._capsule.radius * 2.0 + 0.01)
	_check(player.state == RunnerPlayer.State.SLIDE and rig.action == "slide"
		and is_equal_approx(player._height, RunnerConfig.SLIDE_HEIGHT)
		and is_equal_approx(player._capsule.height, expected_slide_capsule), "queued slide enters with unchanged collider")
	var first_slide_time := rig.animation.current_animation_position
	player.slide()
	player._drive_visual(0.05)
	_check(rig.animation.current_animation_position > first_slide_time, "repeated slide extends state without restarting feet")
	var moving_bones: Dictionary = {}
	for bone: String in ["foot_L", "foot_R", "flipper_L", "flipper_R"]:
		moving_bones[bone] = rig.skeleton.get_bone_global_pose(rig.skeleton.find_bone(bone))
	player._drive_visual(0.30)
	rig.skeleton.force_update_all_bone_transforms()
	for bone: String in moving_bones:
		_check(not rig.skeleton.get_bone_global_pose(rig.skeleton.find_bone(bone)).is_equal_approx(moving_bones[bone]),
			"slide preserves independent moving " + bone)
	player.launch(RunnerConfig.RAMP_LAUNCH)
	_check(is_equal_approx(rig.animation.get_playing_speed(), RunnerConfig.GRAVITY / (2.0 * RunnerConfig.RAMP_LAUNCH)),
		"ramp selects actual flight playback rate once")
	player._vertical = 0.0
	player._drive_visual(0.2)
	_check(rig.action == "jump" and is_equal_approx(rig.phase, 0.5) and visual.is_reviewed_runner_visible(),
		"ramp uses same penguin and normalized actual flight")
	_check(absf(player.rotation.x) > 0.0 and rig.position.is_equal_approx(seated), "ramp roll remains player-owned")
	player._launched = false
	player.state = RunnerPlayer.State.RUN
	player.position.y = 0.0
	player._emit_presentation(RunnerPlayer.PRESENT_LANDED)
	player._drive_visual(0.12)
	_check(rig.action == "waddle", "landing returns to waddle")
	player.take_hit(1.0)
	player._drive_visual(0.05)
	_check(visual.is_reviewed_runner_visible() and rig.model.rotation.length() > 0.001,
		"ordinary impact retains model with visible response")
	_check(mesh.get_active_material(0) == material, "every live action preserves imported material identity")
	player.kill()
	player._drive_visual(0.20)
	_check(rig.action == "slide" and visual.is_reviewed_runner_visible(), "rear death remains reviewed penguin")
	visual.present_catch_face(1.0)
	visual.set_pose(PenguinVisual.Pose.SLIDE)
	player._drive_visual(0.10)
	_check(not visual.is_reviewed_runner_visible() and visual._scale_root.visible,
		"explicit front catch uses finished face fallback without duplicate")
	_check(is_zero_approx(RunnerCameraComposition.authored_height(visual)),
		"hidden reviewed model cannot claim active front fallback camera height")
	var report := visual.reviewed_runner_snapshot()
	_check(report.active and report.front_fallback and report.procedural_visible_meshes > 0
		and report.renderer.model_path == ReviewedRunnerPenguin.MODEL_PATH, "snapshot reports actual renderer and fallback")
	player.free()


func _test_supported_looks() -> void:
	for config: Dictionary in [{"hat": "unknown_hat"}]:
		var player := _player(config)
		_check(not player._visual.has_reviewed_runner_backend() and _visible_meshes(player._visual) > 0,
			"unknown accessory retains established renderer " + str(config))
		player.free()
	var race := PenguinVisual.new()
	add_child(race)
	race.setup_look(CharacterLook.from_legacy_config({}, CharacterLook.RenderRole.HERO))
	_check(not race.has_reviewed_runner_backend(), "race and podium setup does not silently change model")
	race.free()


func _test_equipped_reviewed_looks() -> void:
	# Real paid combinations plus the remaining existing catalogue apparel.
	# Purchases must change clothing, never select the previous penguin body.
	for config: Dictionary in [
		{"hat": "hat_beanie", "scarf": "scarf_red", "trail": "trail_snowflake"},
		{"hat": "hat_headset", "scarf": "scarf_bowtie", "goggles": "goggles_ski"},
		{"hat": "hat_crown", "scarf": "scarf_rainbow", "trail": "trail_aurora"},
		{"hat": "hat_earwarmers", "goggles": "goggles_aviator"},
	]:
		var player := _player(config)
		var visual := player._visual
		_check(visual.is_reviewed_runner_visible(), "equipped Emperor keeps reviewed body " + str(config))
		if not visual.has_reviewed_runner_backend():
			player.free()
			continue
		var rig := visual._runner_backend
		var body := rig.model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
		var body_material := body.get_active_material(0)
		_check(_visible_meshes(rig.model) == 1 and not visual._scale_root.visible,
			"one reviewed body with hidden fallback for " + str(config))
		var worn: Array[Node3D] = []
		var fallback: Array[Node3D] = []
		for category: String in ["hat", "scarf", "goggles"]:
			var id := String(config.get(category, ""))
			if id.is_empty():
				continue
			var socket_name := "head_socket" if category == "hat" else ("neck_socket" if category == "scarf" else "face_socket")
			var socket := visual.get_socket(StringName(socket_name))
			var apparel := socket.get_node_or_null(NodePath(id)) as Node3D
			var legacy := visual._scale_root.find_child(id, true, false) as Node3D
			_check(socket == rig.get_socket(StringName(socket_name)) and apparel != null
				and apparel.is_visible_in_tree() and legacy != null and not legacy.is_visible_in_tree(),
				id + " follows visible reviewed socket, not hidden fallback")
			if apparel == null or legacy == null:
				continue
			worn.append(apparel)
			fallback.append(legacy)
			for raw: Node in apparel.get_children():
				var part := raw as MeshInstance3D
				var existing := legacy.get_node(NodePath(String(part.name))) as MeshInstance3D
				var fitted: Dictionary = {}
				for item: Dictionary in ReviewedRunnerPenguin.Apparel.recipe(id, true):
					if item.name == part.name: fitted = item
				var research_material := (id == "hat_headset" and part.name in ["Headband", "EarCups", "EarCushions"]) \
					or (id == "goggles_ski" and part.name == "GoggleFabricStrap")
				_check(part.mesh == fitted.mesh and part.material_override == fitted.material
					and (research_material or part.material_override == existing.material_override)
					and part.transform == fitted.transform, id + "/" + String(part.name) + " uses cached reviewed fit and scoped material")
			_test_reviewed_fit(id, apparel)
		var trail := visual.get_socket(&"trail")
		_check(trail == rig.get_socket(&"trail_socket") and trail.is_visible_in_tree(),
			"semantic trail socket remains visible beside hidden fallback")
		var head := rig.get_socket(&"head_socket")
		var head_at_rest := head.transform
		var physics_origin := player.transform
		for pose: int in [PenguinVisual.Pose.RUN, PenguinVisual.Pose.AIR, PenguinVisual.Pose.SLIDE]:
			visual.set_pose(pose as PenguinVisual.Pose)
			visual.drive_motion(1.0, 0.0, 0.0, 0.0, pose != PenguinVisual.Pose.AIR)
			visual.tick(0.22, 1.0)
			var all_attached := true
			for binding: Dictionary in rig._socket_bindings:
				var socket := binding.node as Node3D
				var bone_frame := ReviewedRunnerPenguin.relative_transform(rig.skeleton, rig) \
					* rig.skeleton.get_bone_global_pose(int(binding.bone))
				var observed_rest := bone_frame.affine_inverse() * socket.transform
				var expected_rest: Transform3D = binding.rest_frame
				all_attached = all_attached and observed_rest.is_equal_approx(expected_rest) and socket.is_visible_in_tree()
			_check(all_attached and not head.transform.is_equal_approx(head_at_rest),
				"apparel follows actual authored bones in pose " + str(pose))
			_check(visual.is_reviewed_runner_visible() and _visible_meshes(rig.model) == 1
				and player.transform == physics_origin and body.get_active_material(0) == body_material
				and body.material_override == null and body.material_overlay == null,
				"equipped pose preserves body, imported material and gameplay root " + str(pose))
			for tail in rig._apparel_tails:
				_check(tail.mesh == tail.rest_mesh and (pose != PenguinVisual.Pose.SLIDE
					or tail.transform.is_equal_approx(tail.rest_transform)),
					"reviewed scarf stays rear-draped and slide resets flutter")
		visual.present_catch_face(1.0)
		var front_gear_once := not visual.is_reviewed_runner_visible()
		for index: int in worn.size():
			front_gear_once = front_gear_once and not worn[index].is_visible_in_tree() and fallback[index].is_visible_in_tree()
		_check(front_gear_once, "front catch preserves existing face and apparel without duplicates")
		player.free()


func _test_reviewed_fit(id: String, apparel: Node3D) -> void:
	var socket_name := "head_socket" if id.begins_with("hat_") else ("neck_socket" if id.begins_with("scarf_") else "face_socket")
	var recipe: Array = ReviewedRunnerPenguin.APPAREL_SOCKETS[socket_name]
	var rest := Transform3D(Basis.from_scale(recipe[2]), recipe[1])
	if id == "hat_beanie":
		var cuff := apparel.get_node("BeanieFoldedCuff") as MeshInstance3D
		var bounds := rest * cuff.transform * cuff.mesh.get_aabb()
		_check(bounds.position.y < 0.87 and bounds.end.z > 0.025,
			"reviewed beanie covers lower rear scalp with full-depth cuff")
	if id == "hat_crown":
		var crown := apparel.get_node("CrownScallopedBand") as MeshInstance3D
		var bounds := rest * crown.transform * crown.mesh.get_aabb()
		_check(bounds.position.y > 0.995 and bounds.position.y < 1.005,
			"reviewed crown lower edge matches measured scalp circumference")
	if id == "hat_headset":
		var cups := apparel.get_node("EarCups") as MeshInstance3D
		var pads := apparel.get_node("EarCushions") as MeshInstance3D
		var band := apparel.get_node("Headband") as MeshInstance3D
		var shell := cups.material_override as StandardMaterial3D
		var padding := pads.material_override as StandardMaterial3D
		var cup_bounds := cups.mesh.get_aabb()
		var pad_bounds := pads.mesh.get_aabb()
		_check(shell.albedo_color.r > 0.90 and shell.albedo_color.g > 0.45
			and shell.albedo_color.g < 0.60 and shell.albedo_color.b < 0.20
			and shell.metallic == 0.0 and band.material_override == shell,
			"reviewed Research headset uses saturated warm orange shells and headband")
		_check(padding.albedo_color.r < 0.10 and padding.albedo_color.g < 0.12
			and padding.albedo_color.b < 0.15 and padding.roughness >= 0.90,
			"reviewed Research cushions stay visibly black with soft highlights")
		_check(pad_bounds.position.y < cup_bounds.position.y - 0.01
			and pad_bounds.end.y > cup_bounds.end.y + 0.01
			and pad_bounds.position.z < cup_bounds.position.z - 0.01
			and pad_bounds.end.z > cup_bounds.end.z + 0.01
			and pad_bounds.end.x > cup_bounds.end.x + 0.002
			and pad_bounds.size.x < 0.58 and cup_bounds.size.y < 0.16
			and apparel.get_child_count() == 5,
			"black headset rim surrounds compact orange cups without increasing draw parts")
		var legacy: Array[Dictionary] = ReviewedRunnerPenguin.Apparel.recipe(id)
		_check(legacy[0].mesh == band.mesh and legacy[0].transform == band.transform
			and legacy[0].material != shell and legacy[1].material.albedo_color == CosmeticsDB.get_item(id).color,
			"reviewed Research preserves measured headband geometry and legacy catalog material")
	if id == "goggles_ski":
		var strap := apparel.get_node("GoggleFabricStrap") as MeshInstance3D
		var lens := apparel.get_node("GoggleCurvedLens") as MeshInstance3D
		var material := strap.material_override as StandardMaterial3D
		var legacy: Array[Dictionary] = ReviewedRunnerPenguin.Apparel.recipe(id)
		_check(material.albedo_color.b > 0.70 and material.albedo_color.r < 0.20
			and material.albedo_color.g < 0.50 and material.albedo_texture != null
			and material.roughness >= 0.95,
			"reviewed Research rear goggle band is blue fabric")
		_check(lens.mesh == legacy[3].mesh and lens.material_override == legacy[3].material
			and strap.material_override != legacy[0].material,
			"blue reviewed strap leaves actual ski lens and legacy strap colors unchanged")
	if id in ["scarf_red", "scarf_rainbow"]:
		var collar := apparel.get_node("ScarfCollar") as MeshInstance3D
		_check((rest * collar.transform * collar.mesh.get_aabb()).size.y >= 0.12,
			"reviewed scarf has padded fabric collar")
		for name: String in ["ScarfTailLeft", "ScarfTailRight"]:
			var tail := apparel.get_node(NodePath(name)) as MeshInstance3D
			var bounds := rest * tail.transform * tail.mesh.get_aabb()
			_check(bounds.position.y > 0.40 and bounds.end.y < 0.79
				and maxf(absf(bounds.position.x), absf(bounds.end.x)) < 0.28
				and bounds.position.z > 0.02 and bounds.end.z < 0.26,
				"reviewed " + name + " descends over back inside flipper silhouette")
	if id in ["hat_beanie", "hat_earwarmers", "scarf_red", "scarf_rainbow", "scarf_bowtie"]:
		var part := apparel.get_child(0) as MeshInstance3D
		var material := part.material_override as StandardMaterial3D
		_check(material.roughness >= 0.95 and material.metallic_specular <= 0.15
			and material.albedo_texture != null and material.albedo_texture.get_image().has_mipmaps(),
			id + " uses restrained mipmapped fabric with soft highlights")


func _test_requested_species_integration() -> void:
	# Exercise the real renderer selection together with every paid combination,
	# rather than proving the standalone pigment/crest helper alone.
	for species: String in ["emperor", "adelie", "gentoo", "chinstrap", "king", "little_blue", "rockhopper", "macaroni"]:
		for outfit: Dictionary in [
			{"hat": "hat_beanie", "scarf": "scarf_red"},
			{"hat": "hat_headset", "scarf": "scarf_bowtie", "goggles": "goggles_ski"},
			{"hat": "hat_crown", "scarf": "scarf_rainbow"},
		]:
			var config := outfit.duplicate()
			config.species = species
			var player := _player(config)
			var visual := player._visual
			_check(visual.is_reviewed_runner_visible(), species + " paid look selects common reviewed body")
			if not visual.has_reviewed_runner_backend():
				player.free()
				continue
			var rig := visual._runner_backend
			var body := rig.model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
			var imported := body.mesh.surface_get_material(0) as StandardMaterial3D
			var material := body.get_active_material(0) as StandardMaterial3D
			var state: Dictionary = rig.snapshot().variant
			_check(state.ok and state.species == species and state.geometry_unchanged
				and rig.scale.is_equal_approx(Vector3.ONE * ReviewedRunnerPenguin.GAME_SCALE)
				and material.normal_texture == imported.normal_texture
				and material.roughness_texture == imported.roughness_texture
				and (material != imported) == (species in ["little_blue", "adelie", "gentoo", "chinstrap", "king"]),
				species + " shares silhouette/scale/PBR detail with only intentional pigment override")
			for pose: int in [PenguinVisual.Pose.RUN, PenguinVisual.Pose.AIR, PenguinVisual.Pose.SLIDE]:
				visual.set_pose(pose as PenguinVisual.Pose)
				visual.drive_motion(1.0, 0.0, 0.0, 0.0, pose != PenguinVisual.Pose.AIR)
				visual.tick(0.22, 1.0)
				_check(visual.is_reviewed_runner_visible() and _visible_meshes(rig.model) == 1
					and not visual._scale_root.visible and body.get_active_material(0) == material,
					species + " outfit preserves common body/pigment throughout pose " + str(pose))
			visual.present_catch_face(1.0)
			_check(not visual.is_reviewed_runner_visible() and visual._scale_root.visible,
				species + " explicit front face remains unchanged renderer")
			player.free()


func _test_apparel_surface_winding() -> void:
	var apparel = ReviewedRunnerPenguin.Apparel
	var dome: Mesh = apparel.recipe("hat_beanie", true)[0].mesh
	var data := dome.surface_get_arrays(0)
	var vertices: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = data[Mesh.ARRAY_NORMAL]
	var outward := true
	for i: int in vertices.size():
		var radial := Vector3(vertices[i].x, 0, vertices[i].z)
		if radial.length() > 0.04:
			outward = outward and radial.dot(normals[i]) > 0.0
	_check(outward, "actual beanie outer wall normals face away from scalp")
	var tube: Mesh = apparel._tube(PackedVector3Array([Vector3.ZERO, Vector3.UP]), 0.04, 0.03, 12)
	data = tube.surface_get_arrays(0)
	vertices = data[Mesh.ARRAY_VERTEX]
	normals = data[Mesh.ARRAY_NORMAL]
	outward = true
	for i: int in vertices.size():
		var radial := Vector3(vertices[i].x, 0, vertices[i].z)
		if radial.length() > 0.01:
			outward = outward and radial.dot(normals[i]) > 0.0
		elif vertices[i].y < 0.01:
			outward = outward and normals[i].y < 0.0
		else:
			outward = outward and normals[i].y > 0.0
	_check(outward, "strap and scarf tube walls/caps face outwards")
	var crown: Mesh = apparel.recipe("hat_crown", true)[0].mesh
	data = crown.surface_get_arrays(0)
	vertices = data[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = data[Mesh.ARRAY_INDEX]
	outward = true
	for segment: int in 80:
		for band: int in [0, 2]:
			var start := (segment * 4 + band) * 6
			var a := vertices[indices[start]]
			var b := vertices[indices[start + 1]]
			var c := vertices[indices[start + 2]]
			var center := (a + b + c) / 3.0
			var radial := Vector3(center.x, 0, center.z)
			var dot := Plane(a, b, c).normal.dot(radial)
			outward = outward and (dot > 0.0 if band == 0 else dot < 0.0)
	_check(outward, "crown outer and inner walls expose the solid gold shell")


func _head_vertices_in_socket(rig: Node3D, socket: Node3D, head_only: bool = true) -> PackedVector3Array:
	var body := rig.model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var data := body.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = data[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = data[Mesh.ARRAY_WEIGHTS]
	var matrices: Array[Transform3D] = []
	rig.skeleton.force_update_all_bone_transforms()
	for bind: int in body.skin.get_bind_count():
		var bone: int = rig.skeleton.find_bone(body.skin.get_bind_name(bind))
		matrices.append(socket.global_transform.affine_inverse() * rig.skeleton.global_transform
			* rig.skeleton.get_bone_global_pose(bone) * body.skin.get_bind_pose(bind))
	var result := PackedVector3Array()
	for i: int in vertices.size():
		if head_only and vertices[i].y * ReviewedRunnerPenguin.GAME_SCALE < 0.78:
			continue
		var point := Vector3.ZERO
		for influence: int in 4:
			point += (matrices[bones[i * 4 + influence]] * vertices[i]) * weights[i * 4 + influence]
		result.append(point)
	return result


func _test_skinned_head_clearance() -> void:
	var player := _player({"hat": "hat_beanie", "goggles": "goggles_ski"})
	var rig := player._visual._runner_backend
	var head := rig.get_socket(&"head_socket")
	var face := rig.get_socket(&"face_socket")
	var dome := head.get_node("hat_beanie/BeanieDome") as MeshInstance3D
	var strap := face.get_node("goggles_ski/GoggleFabricStrap") as MeshInstance3D
	var profile: Dictionary = {}
	var vertices: PackedVector3Array = dome.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	for vertex: Vector3 in vertices:
		var radius := Vector2(vertex.x, vertex.z).length()
		profile[vertex.y] = minf(float(profile.get(vertex.y, INF)), radius)
	var levels := profile.keys()
	levels.sort()
	var strap_center := strap.mesh.get_aabb().get_center()
	var strap_inner := INF
	vertices = strap.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	for vertex: Vector3 in vertices:
		strap_inner = minf(strap_inner, Vector2(vertex.x, vertex.z - strap_center.z).length())
	var first := PackedVector3Array()
	for pose: int in [PenguinVisual.Pose.IDLE, PenguinVisual.Pose.RUN, PenguinVisual.Pose.AIR, PenguinVisual.Pose.SLIDE]:
		player._visual.set_pose(pose as PenguinVisual.Pose)
		player._visual.drive_motion(1.0, 0.0, 0.0, 0.0, pose != PenguinVisual.Pose.AIR)
		player._visual.tick(0.22, 1.0)
		var points := _head_vertices_in_socket(rig, head)
		var same_head_frame := true
		if first.is_empty(): first = points
		for i: int in points.size(): same_head_frame = same_head_frame and first[i].distance_to(points[i]) < 0.00001
		_check(same_head_frame, "CPU-skinned scalp stays in garment frame through pose " + str(pose))
		var covered := true
		var sample_count := 0
		for point: Vector3 in points:
			point = dome.transform.affine_inverse() * point
			if point.y < -0.075: continue
			var outer := 0.0
			for row: int in levels.size() - 1:
				if point.y >= levels[row] and point.y <= levels[row + 1]:
					outer = lerpf(profile[levels[row]], profile[levels[row + 1]],
						(point.y - levels[row]) / (levels[row + 1] - levels[row]))
					break
			covered = covered and Vector2(point.x, point.z).length() < outer - 0.008
			sample_count += 1
		_check(covered and sample_count > 100, "actual scalp has >=8mm cap coverage in pose " + str(pose))
		covered = true
		sample_count = 0
		for point: Vector3 in _head_vertices_in_socket(rig, face):
			if absf(point.y - strap_center.y) > 0.026: continue
			covered = covered and Vector2(point.x, point.z - strap_center.z).length() < strap_inner - 0.010
			sample_count += 1
		_check(covered and sample_count > 50, "actual goggle band clears complete skinned head by >=7mm game-space in pose " + str(pose))
	player.free()


func _test_skinned_crown_seating() -> void:
	var player := _player({"hat": "hat_crown"})
	var rig := player._visual._runner_backend
	var head := rig.get_socket(&"head_socket")
	var crown := head.get_node("hat_crown/CrownScallopedBand") as MeshInstance3D
	var body := rig.model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var arrays := body.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var head_indices := PackedInt32Array()
	for i: int in range(0, indices.size(), 3):
		if minf(vertices[indices[i]].y, minf(vertices[indices[i+1]].y, vertices[indices[i+2]].y)) \
				* ReviewedRunnerPenguin.GAME_SCALE < 0.78:
			continue
		for j: int in 3: head_indices.append(indices[i+j])
	var lower_y := crown.mesh.get_aabb().position.y
	for pose: int in [PenguinVisual.Pose.IDLE, PenguinVisual.Pose.RUN, PenguinVisual.Pose.AIR, PenguinVisual.Pose.SLIDE]:
		player._visual.set_pose(pose as PenguinVisual.Pose)
		player._visual.drive_motion(1.0, 0.0, 0.0, 0.0, pose != PenguinVisual.Pose.AIR)
		player._visual.tick(0.22, 1.0)
		var points := _head_vertices_in_socket(rig, head, false)
		var minimum_overlap := INF
		var maximum_overlap := -INF
		var hits := 0
		for radius: float in [0.122, 0.135]:
			for step: int in 80:
				var angle := TAU * float(step) / 80.0
				var rim := crown.transform * Vector3(sin(angle)*radius, lower_y, cos(angle)*radius)
				var origin := Vector3(rim.x, 1.0, rim.z)
				var scalp_y := -INF
				for triangle: int in range(0, head_indices.size(), 3):
					var hit: Variant = Geometry3D.ray_intersects_triangle(origin, Vector3.DOWN,
						points[head_indices[triangle]], points[head_indices[triangle+1]], points[head_indices[triangle+2]])
					if hit != null: scalp_y = maxf(scalp_y, hit.y)
				if is_finite(scalp_y):
					hits += 1
					minimum_overlap = minf(minimum_overlap, scalp_y - rim.y)
					maximum_overlap = maxf(maximum_overlap, scalp_y - rim.y)
		_check(hits == 160 and minimum_overlap >= 0.003 and maximum_overlap < 0.035,
			"crown inner/outer lower rim seats in actual skinned scalp throughout pose " + str(pose))
		print("[crown_seating] pose=%d samples=%d overlap_local=%.6f..%.6f" % [pose, hits, minimum_overlap, maximum_overlap])
	player.free()


func _test_floor_selection() -> void:
	var track := Node3D.new()
	var deck := MeshInstance3D.new()
	deck.name = "Deck"
	deck.mesh = PlaneMesh.new()
	track.add_child(deck)
	var ice := MeshInstance3D.new()
	ice.name = "GlacialIceSkin"
	ice.mesh = PlaneMesh.new()
	ice.position.y = 0.022
	track.add_child(ice)
	_check(is_equal_approx(ReviewedRunnerPenguin.floor_height_at(track, Vector3.ZERO), 0.022), "visible authored ice wins over collision-height deck")
	ice.visible = false
	_check(is_zero_approx(ReviewedRunnerPenguin.floor_height_at(track, Vector3.ZERO)), "procedural deck keeps actual zero height")
	ice.visible = true
	ice.position.x = 20.0
	_check(is_zero_approx(ReviewedRunnerPenguin.floor_height_at(track, Vector3.ZERO)), "nearby raised floor cannot offset player")
	track.free()


func _test_countdown_floor() -> void:
	# Detached game avoids startup/save/render work, but uses the real setup
	# order and countdown branch. Neither calls player.tick() before GO.
	for floor_y: float in [0.022, 0.0]:
		var game := RunnerGame.new()
		game.track = RunnerTrack.new()
		game.add_child(game.track)
		var floor_mesh := MeshInstance3D.new()
		floor_mesh.name = "GlacialIceSkin" if floor_y > 0.0 else "Deck"
		floor_mesh.mesh = PlaneMesh.new()
		floor_mesh.position.y = floor_y
		game.track.add_child(floor_mesh)
		game.player = RunnerPlayer.new()
		game.add_child(game.player)
		game.player.setup({})
		game.player.set_input_enabled(false)
		var rig := game.player._visual._runner_backend
		_check(rig != null, "countdown selects reviewed model at floor " + str(floor_y))
		if rig == null:
			game.free()
			continue
		var sole_y := rig.position.y + rig._rest_sole_y * rig.scale.y
		_check(is_equal_approx(sole_y, floor_y) and is_zero_approx(game.player.position.y),
			"setup seats soles before first tick without lifting physics, floor " + str(floor_y))
		var player_transform := game.player.transform
		var capsule_height := game.player._capsule.height
		var initial_rig_position := rig.position
		game._presentation_started = true
		game._countdown = RunnerGame.COUNTDOWN_TIME
		for frame: int in 3:
			game._process(0.1)
		_check(game._countdown < RunnerGame.COUNTDOWN_TIME and not game.running
			and rig.action == "idle" and is_zero_approx(rig.animation.current_animation_position)
			and rig.position == initial_rig_position and is_equal_approx(sole_y, floor_y)
			and game.player.transform == player_transform and is_equal_approx(game.player._capsule.height, capsule_height),
			"countdown preserves seated idle and unchanged physics, floor " + str(floor_y))
		game.free()
