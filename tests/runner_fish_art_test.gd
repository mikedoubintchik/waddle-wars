extends Node3D
## Painted pickups must stay readable without changing reward or collision rules.
var _checks := 0
var _failures := 0


func _ready() -> void:
	var mesh := RunnerTrack._fish_mesh()
	var material := RunnerTrack._fish_material()
	var texture := material.albedo_texture
	_check(texture != null and texture.resource_path == RunnerTrack.FISH_TEXTURE,
		"live fish material consumes the authored collectible image")
	if texture != null:
		var image := texture.get_image()
		_check(image != null and image.detect_alpha() != Image.ALPHA_NONE,
			"fish source retains transparent silhouette")
		if image != null:
			if image.is_compressed():
				image.decompress()
			var size := image.get_size()
			_check(image.get_pixel(0, 0).a < 0.01
				and image.get_pixel(size.x - 1, size.y - 1).a < 0.01,
				"transparent corners cannot become a visible rectangular card")
		_check(is_equal_approx(mesh.get_aabb().size.y / mesh.get_aabb().size.x,
			float(texture.get_height()) / float(texture.get_width())),
			"reference fish aspect is preserved")
	_check(mesh == RunnerTrack._fish_mesh() and material == RunnerTrack._fish_material(),
		"all streamed chunks reuse one mesh and material")
	_check(mesh.get_surface_count() == 1 and mesh.surface_get_array_len(0) == 4
		and mesh.surface_get_array_index_len(0) == 6, "fish use a single two-triangle surface")
	_check(is_equal_approx(mesh.get_aabb().size.x, 0.62), "painted width preserves pickup scale")
	_check(material.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR,
		"cutout writes normal depth so hazards occlude fish")
	_check(material.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED
		and not material.vertex_color_use_as_albedo and material.albedo_color == Color.WHITE,
		"painted colors are not replaced by procedural tint or scene lighting")
	_check(material.cull_mode == BaseMaterial3D.CULL_DISABLED and not material.texture_repeat,
		"mirrored fish stay visible without repeated edge pixels")

	var camera := Camera3D.new()
	add_child(camera)
	camera.position = Vector3(2.0, 7.0, 9.0)
	camera.look_at(Vector3(0.0, 1.0, -20.0))
	camera.make_current()
	var track := RunnerTrack.new()
	add_child(track)
	var chunk := RunnerTrack.RunnerChunk.new()
	track.add_child(chunk)
	chunk.position = Vector3(1.0, 0.0, -10.0)
	chunk.rotation.y = 0.17
	track._add_fish(chunk, Vector3(-1.0, 1.08, -4.0))
	track._add_fish(chunk, Vector3(1.0, 1.08, -7.6))
	var first := chunk.fish_nodes[0] as RunnerTrack.RunnerFish
	var second := chunk.fish_nodes[1] as RunnerTrack.RunnerFish
	var collision := first.get_child(0) as CollisionShape3D
	_check(first.value == 1 and is_equal_approx((collision.shape as SphereShape3D).radius, 0.62),
		"fish value and collection radius remain unchanged")
	_check(first.collision_layer == RunnerTrack.HAZARD_LAYER and first.collision_mask == 0
		and not first.monitoring and first.monitorable
		and first.is_in_group(RunnerConfig.GROUP_PICKUP), "pickup collision contract is preserved")
	chunk._flush_fish()
	var draw := chunk.get_node("Fish") as MultiMeshInstance3D
	_check(draw != null and draw.multimesh == chunk.fish_mm and draw.material_override == material,
		"actual streamed MultiMesh consumes reference mesh and shared material")
	_check(chunk.fish_mm.instance_count == 2 and chunk.get_child_count() == 3,
		"one visual node draws both collider-only pickups")
	_check(draw.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
		"painted cutout does not cast a rectangular shadow")
	_check(_faces_camera(chunk, camera, 0) and _faces_camera(chunk, camera, 1),
		"newly streamed fish face the camera before their first process tick")
	for time: float in [0.0, 0.8, 2.4, 4.6]:
		chunk._anim_time = time
		chunk._animate_fish(camera)
		_check(_faces_camera(chunk, camera, 0) and _faces_camera(chunk, camera, 1),
			"gentle sway and alternating mirror never turn fish edge-on at %.1fs" % time)
	first.position = Vector3(0.6, 1.4, -8.0)
	chunk._animate_fish(camera)
	var moved := chunk.fish_mm.get_instance_transform(0).origin
	_check(is_equal_approx(moved.x, first.position.x) and is_equal_approx(moved.z, first.position.z)
		and absf(moved.y - first.position.y) <= 0.131, "magnet movement keeps image on its collider")
	_check(first.collect() == 1 and first.collect() == 0, "collection awards exactly once")
	_check(chunk.fish_alive[0] == 0 and chunk.fish_alive[1] == 1,
		"collection retires only its own visual slot")
	_check(chunk.fish_mm.get_instance_transform(0).basis.x.length() == 0.0,
		"collected fish image collapses immediately")
	chunk._animate_fish(camera)
	_check(chunk.fish_mm.get_instance_transform(0).basis.x.length() == 0.0,
		"later animation cannot resurrect a collected image")
	var near_position := chunk.to_local(camera.global_position - camera.global_basis.z * 4.0)
	second.position = near_position
	chunk._animate_fish(camera)
	_check(chunk.fish_mm.get_instance_transform(1).basis.x.length() == 0.0
		and second.position.is_equal_approx(near_position),
		"near-camera visual shrink still leaves collider position unchanged")
	await get_tree().process_frame
	track.free()
	camera.free()
	print("[runner_fish_art] %d passed, %d failed, 0 skipped (%d checks)" % [_checks - _failures, _failures, _checks])
	get_tree().quit(1 if _failures else 0)


func _faces_camera(chunk: RunnerTrack.RunnerChunk, camera: Camera3D, index: int) -> bool:
	var basis := chunk.global_basis * chunk.fish_mm.get_instance_transform(index).basis
	return basis.z.normalized().dot(camera.global_basis.z.normalized()) > 0.999


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if ok:
		print("[runner_fish_art] PASS " + label)
	else:
		_failures += 1
		push_error("[runner_fish_art] " + label)
