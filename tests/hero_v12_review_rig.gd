extends HeroPenguinRig
## QA-only material seam. All animation/state/cadence/pose code is inherited.
## The isolated wrapper is the only scene that may select this controller.

const QA_CANDIDATE := "res://qa_hero/candidate.glb"
var qa_errors: PackedStringArray = []
var _material_repairs: Array[Dictionary] = []


func _apply_materials(mesh_instance: MeshInstance3D, _palette: Dictionary,
		_identity_color: Color) -> void:
	var identity := String(ProjectSettings.get_setting("application/config/custom_user_dir_name", ""))
	if not identity.begins_with("waddle-v12-runner-review-") \
			or not bool(ProjectSettings.get_setting("application/config/use_custom_user_dir", false)) \
			or not FileAccess.file_exists("res://qa_hero/candidate_binding.json"):
		_qa_error("QA material controller requires an isolated, bound review project")
		return
	if mesh_instance.mesh == null:
		_qa_error("Candidate mesh missing")
		return
	for surface: int in mesh_instance.mesh.get_surface_count():
		var material := mesh_instance.mesh.surface_get_material(surface) as BaseMaterial3D
		if material == null:
			_qa_error("Candidate requires imported PBR material")
			continue
		if not material.vertex_color_use_as_albedo:
			var arrays := mesh_instance.mesh.surface_get_arrays(surface)
			var colors: Variant = arrays[Mesh.ARRAY_COLOR]
			if not colors is PackedColorArray or colors.is_empty():
				_qa_error("Literal-paint material has no imported COLOR_0")
				continue
			_material_repairs.append({"surface": surface, "material_id": material.get_instance_id(),
				"imported_vertex_color_use_as_albedo": false, "explicit_qa_repair": true})
			material.vertex_color_use_as_albedo = true
		# No semantic recolor or substitute shader: preserve the imported PBR.
		mesh_instance.set_surface_override_material(surface, null)


func _qa_error(message: String) -> void:
	if message not in qa_errors:
		qa_errors.append(message)
		push_error(message)


func qa_material_report() -> Dictionary:
	_ensure_runtime()
	var surfaces: Array[Dictionary] = []
	for mesh: MeshInstance3D in _meshes:
		for surface: int in mesh.mesh.get_surface_count():
			var material := mesh.mesh.surface_get_material(surface) as BaseMaterial3D
			surfaces.append({"surface": surface, "mesh": mesh.name,
				"material_class": material.get_class() if material != null else "missing",
				"material_id": material.get_instance_id() if material != null else 0,
				"override_is_null": mesh.get_surface_override_material(surface) == null,
				"literal_color_enabled": material.vertex_color_use_as_albedo if material != null else false,
				"vertex_color_is_srgb": material.vertex_color_is_srgb if material != null else false,
				"roughness": material.roughness if material != null else -1.0})
	var bound: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://qa_hero/candidate_binding.json"))
	var actual := FileAccess.get_sha256(QA_CANDIDATE)
	var hash_matches := bound is Dictionary and actual == String(bound.get("glb_sha256", ""))
	return {"candidate_sha256": actual, "binding_matches": hash_matches,
		"controller": get_script().resource_path, "inherited_controller": "res://scripts/characters/hero_penguin_rig.gd",
		"inherited_controller_sha256": FileAccess.get_sha256("res://scripts/characters/hero_penguin_rig.gd"),
		"species": _configured_species, "surfaces": surfaces,
		"errors": Array(qa_errors), "production_ready": false, "import_flag_repairs": _material_repairs,
		"passed": qa_errors.is_empty() and hash_matches and surfaces.size() == 2 and _configured_species == "emperor"}


func qa_motion_snapshot() -> Dictionary:
	var skeleton := find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var root_bone := skeleton.find_bone("root")
	var root_identity := skeleton.get_bone_pose(root_bone).is_equal_approx(skeleton.get_bone_rest(root_bone))
	var attached_feet := true
	for bone: int in skeleton.get_bone_count():
		var label := String(skeleton.get_bone_name(bone))
		if label.begins_with("foot") or label.begins_with("toe"):
			attached_feet = attached_feet and skeleton.get_bone_pose(bone).is_equal_approx(skeleton.get_bone_rest(bone))
	var soles := Vector2(INF, INF)
	for mesh: MeshInstance3D in _meshes:
		var skin := mesh.skin
		if skin == null:
			continue
		var transforms: Array[Transform3D] = []
		var foot_binds: Array[bool] = []
		for bind: int in skin.get_bind_count():
			var bone := skin.get_bind_bone(bind)
			if bone < 0:
				bone = skeleton.find_bone(skin.get_bind_name(bind))
			var label := String(skeleton.get_bone_name(bone))
			foot_binds.append(label.begins_with("foot") or label.begins_with("toe"))
			transforms.append(skeleton.get_bone_global_pose(bone) * skin.get_bind_pose(bind))
		for surface: int in mesh.mesh.get_surface_count():
			var arrays := mesh.mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			for vertex: int in vertices.size():
				if vertices[vertex].y > 0.30:
					continue
				var foot_weight := 0.0
				var deformed := Vector3.ZERO
				for influence: int in 4:
					var offset := vertex * 4 + influence
					if foot_binds[bones[offset]]:
						foot_weight += weights[offset]
					deformed += (transforms[bones[offset]] * vertices[vertex]) * weights[offset]
				if foot_weight >= 0.98:
					var side := 0 if vertices[vertex].x < 0.0 else 1
					soles[side] = minf(soles[side], (skeleton.global_transform * deformed).y)
	var rolls: Dictionary = {}
	for label: String in ["pelvis", "spine_upper", "head"]:
		var bone := skeleton.find_bone(label)
		var deformation := skeleton.get_bone_global_pose(bone) * skeleton.get_bone_global_rest(bone).affine_inverse()
		rolls[label] = rad_to_deg(atan2(-deformation.basis.y.x, deformation.basis.y.y))
	return {"clip": String(_animation_player.current_animation), "clip_time": _animation_player.current_animation_position,
		"skeleton_root_identity": root_identity, "feet_local_follow_body": attached_feet,
		"left_sole_world_y": soles.x, "right_sole_world_y": soles.y,
		"pelvis_roll": rolls.pelvis, "chest_roll": rolls.spine_upper, "head_roll": rolls.head}
