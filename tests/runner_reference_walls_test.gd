extends Node
const Walls = preload("res://scripts/runner/runner_reference_walls.gd")
const COVERED_TRIANGLES := {
	"runner_day_deck_kerb_v1": 352,
	"runner_day_deck_kerb_b_v1": 496,
	"runner_day_deck_kerb_c_v1": 381,
}
class CameraFixture:
	extends RunnerGame
	func _ready() -> void: pass
	func _process(_delta: float) -> void: pass

var checks := 0
var failures := 0

func _ready() -> void:
	var catalog := ArtCatalog.new()
	_check(catalog.reload_manifest() == OK, "real release catalog loads")
	var art := load(RunnerGame.RUNNER_ART_SET_PATH) as RunnerArtSet
	var authored := RunnerTrack.new()
	add_child(authored)
	authored.configure_art(art, catalog)
	authored.setup_golden_slice(20260818, 1)
	var material := Walls.material()
	_check(material == Walls.material() and material.albedo_texture == null,
		"one shared cached material, no new texture")
	_check(material.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED,
		"opaque wall needs no depth/screen sampling or transparency")
	_check_cover_boundaries()
	for id: String in RunnerTrack.DAY_DECK_ASSETS:
		var source := authored._authored_day_meshes[id] as Mesh
		var source_arrays := source.surface_get_arrays(0)
		var mesh := authored._authored_day_mesh(id)
		_check(mesh == Walls.deck_mesh(source) and mesh != source, id + " derivative cached independently")
		_check(source.surface_get_arrays(0) == source_arrays, id + " imported source unchanged")
		_check(mesh.get_surface_count() == 1, id + " keeps one surface/draw family")
		_check(mesh.get_faces().size() <= source.get_faces().size(), id + " does not increase triangle budget")
		_check(mesh.get_aabb().is_equal_approx(source.get_aabb()), id + " original overall envelope preserved")
		var before := _unfiltered_reference_deck(source)
		_check(_triangle_records(mesh, false) == _triangle_records(before, true),
			id + " every retained face, normal, colour and UV matches the pre-filter derivative exactly")
		_check((before.get_faces().size() - mesh.get_faces().size()) / 3 == COVERED_TRIANGLES[id],
			id + " removes only the exact covered interior triangle count")
		_check(_triangle_records(mesh, false).size() == _triangle_records(mesh, true).size(),
			id + " no wholly covered interior face remains")
		_check(_protected_faces(mesh, false) == _protected_faces(source, false),
			id + " exposed playable deck geometry untouched")
		_check(_protected_faces(mesh, true) == _protected_faces(source, true), id + " original snow/cap geometry retained")
		_check(ShaderWarmup.has_external_probe(mesh, material, [], RunnerTrack.SHADER_WARMUP_SCOPE),
			id + " exact derived mesh/material registered for warmup")
		_check(_panel_colours(mesh), id + " blue frame and recessed dark insert present")
		print("[runner_reference_walls] %s triangles %d -> %d" % [id,
			source.get_faces().size() / 3, mesh.get_faces().size() / 3])
	var family_count := 0
	var module_count := 0
	var drawn := true
	for node: Node in authored.find_children("AuthoredDeckKerb*", "MultiMeshInstance3D", true, false):
		var instance := node as MultiMeshInstance3D
		family_count += 1
		module_count += instance.multimesh.instance_count
		drawn = drawn and instance.material_override == material \
			and bool(instance.multimesh.mesh.get_meta("runner_reference_walls", false))
		for transform: Transform3D in instance.get_meta("authored_source_transforms", []):
			drawn = drawn and transform.basis.get_scale().is_equal_approx(Vector3.ONE) \
				and is_equal_approx(transform.origin.y, RunnerTrack.AUTHORED_DAY_DECK_Y)
	_check(drawn and family_count == 30 and module_count == 60,
		"real generated DAY draws three unchanged cassette families and exact placements")
	_check_opaque_cover(authored)
	var signature := _gameplay_signature(authored)
	var fallback := RunnerTrack.new()
	add_child(fallback)
	fallback.setup_golden_slice(20260818, 1)
	_check(_gameplay_signature(fallback) == signature, "authored/fallback hazards, fish and powerups identical")
	var verge := RunnerTrack._verge_mesh()
	_check(verge.get_surface_count() == 4 and verge.get_faces().size() / 3 <= 1200,
		"fallback retains four surfaces with bounded panel geometry")
	for biome: int in RunnerTrack.BIOME_COUNT:
		var chunk := RunnerTrack.RunnerChunk.new()
		chunk.biome = biome
		fallback._build_deck(chunk, RunnerTrack.Pattern.OPEN)
		var wall := chunk.get_node("Verge") as MeshInstance3D
		_check(wall.mesh == verge and wall.get_active_material(0) == material,
			"fallback biome %d uses cached blue panel mesh/material" % biome)
		_check(chunk.find_children("*", "CollisionObject3D", true, false).is_empty(),
			"wall presentation adds no collider in biome %d" % biome)
		chunk.free()
	var count := Walls._decks.size()
	var probes := ShaderWarmup.external_probe_count(RunnerTrack.SHADER_WARMUP_SCOPE)
	for retry: int in 3:
		authored.setup_golden_slice(20260818, 1)
		_check(Walls._decks.size() == count and count == 3, "retry keeps exactly three derived cached decks")
		_check(_gameplay_signature(authored) == signature, "retry seeded collision/pickup signature preserved")
		_check(ShaderWarmup.external_probe_count(RunnerTrack.SHADER_WARMUP_SCOPE) == probes,
			"retry warmup registrations remain bounded")
		await get_tree().process_frame
	authored.free()
	fallback.free()
	await get_tree().process_frame
	# Camera fixtures yield frames and contain a physics player. Run them only
	# after the seeded course comparisons, so both courses share the same clock.
	await _check_camera_clearance()
	print("[runner_reference_walls] %d/%d passed" % [checks - failures, checks])
	get_tree().quit(1 if failures else 0)

func _protected_faces(mesh: Mesh, snow: bool) -> PackedStringArray:
	var result := PackedStringArray()
	var faces := mesh.get_faces()
	for i: int in range(0, faces.size(), 3):
		var a := faces[i]
		var b := faces[i + 1]
		var c := faces[i + 2]
		var protected := minf(a.y, minf(b.y, c.y)) >= 1.445 if snow else \
			maxf(absf(a.x), maxf(absf(b.x), absf(c.x))) <= 5.29 \
			and not _inside_cover(a, b, c)
		if protected:
			result.append("%s|%s|%s" % [a, b, c])
	result.sort()
	return result

# Independent geometric contract: strict interior only. A triangle crossing
# any edge/height survives in full; filtering never clips or moves its vertices.
func _inside_cover(a: Vector3, b: Vector3, c: Vector3) -> bool:
	return maxf(absf(a.x), maxf(absf(b.x), absf(c.x))) < 5.4 \
		and maxf(a.y, maxf(b.y, c.y)) < 0.266999 \
		and maxf(absf(a.z), maxf(absf(b.z), absf(c.z))) < 3.0

func _check_cover_boundaries() -> void:
	var a := Vector3(-1.0, 0.2, -1.0)
	var b := Vector3(1.0, 0.2, -1.0)
	_check(Walls._covered_deck_triangle(a, b, Vector3(0.0, 0.2, 1.0)),
		"wholly submerged interior triangle is removable")
	_check(Walls._covered_deck_triangle(a, b, Vector3(0.0, 0.266998, 1.0)),
		"interior below the conservative clearance remains removable")
	for edge: Vector3 in [Vector3(-5.4, 0.2, 1.0), Vector3(5.4, 0.2, 1.0),
		Vector3(-5.41, 0.2, 1.0), Vector3(5.41, 0.2, 1.0),
		Vector3(0.0, 0.2669995, 1.0), Vector3(0.0, 0.267, 1.0), Vector3(0.0, 0.268, 1.0),
		Vector3(0.0, 0.2, -3.0), Vector3(0.0, 0.2, 3.0),
		Vector3(0.0, 0.2, -3.01), Vector3(0.0, 0.2, 3.01)]:
		_check(not Walls._covered_deck_triangle(a, b, edge),
			"boundary/crossing triangle survives intact " + str(edge))

# The original derivative construction, before the covered-face filter. This
# supplies an exact attribute baseline after SurfaceTool's normal packing; raw
# imported and committed normal arrays need not share their packing format.
func _unfiltered_reference_deck(source: Mesh) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for surface: int in source.get_surface_count():
		var arrays := source.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var colours: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var count := indices.size() if not indices.is_empty() else vertices.size()
		for offset: int in range(0, count, 3):
			var ids := PackedInt32Array()
			for corner: int in 3:
				ids.append(indices[offset + corner] if not indices.is_empty() else offset + corner)
			if Walls._old_wall_triangle(vertices[ids[0]], vertices[ids[1]], vertices[ids[2]],
					colours[ids[0]], colours[ids[1]], colours[ids[2]]):
				continue
			for index: int in ids:
				st.set_color(colours[index])
				st.set_normal(normals[index])
				st.set_uv(uvs[index])
				st.add_vertex(vertices[index])
	Walls.append_bays(st, 6.0, 1.44, 3.0)
	st.index()
	return st.commit()

func _triangle_records(mesh: Mesh, omit_covered: bool) -> PackedStringArray:
	var result := PackedStringArray()
	for surface: int in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var colours: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var count := indices.size() if not indices.is_empty() else vertices.size()
		for offset: int in range(0, count, 3):
			var ids := PackedInt32Array()
			for corner: int in 3:
				ids.append(indices[offset + corner] if not indices.is_empty() else offset + corner)
			if omit_covered and _inside_cover(vertices[ids[0]], vertices[ids[1]], vertices[ids[2]]):
				continue
			var record: Array = []
			for index: int in ids:
				record.append([vertices[index], normals[index], colours[index], uvs[index]])
			result.append(var_to_bytes(record).hex_encode())
	result.sort()
	return result

func _check_opaque_cover(track: RunnerTrack) -> void:
	var shader_code := RunnerTrack.PAINTED_SURFACE_SHADER.code
	_check(shader_code.contains("depth_draw_opaque") and shader_code.contains("cull_back")
		and not shader_code.contains("ALPHA"), "actual ice shader is opaque with no alpha path")
	var covered_modules := 0
	for node: Node in track.find_children("AuthoredDeckKerb*", "MultiMeshInstance3D", true, false):
		var instance := node as MultiMeshInstance3D
		var skin := instance.get_parent().get_node_or_null("GlacialIceSkin") as MeshInstance3D
		_check(skin != null, "each authored family has its actual ice cover")
		if skin == null: continue
		var plane := skin.mesh as PlaneMesh
		_check(plane != null and plane.orientation == PlaneMesh.FACE_Y
			and plane.size.is_equal_approx(Vector2(RunnerConfig.DECK_HALF_WIDTH * 2.0, RunnerConfig.CHUNK_LENGTH))
			and is_equal_approx(skin.position.y - RunnerTrack.AUTHORED_DAY_DECK_Y, Walls.ICE_COVER_LOCAL_Y)
			and skin.material_override is ShaderMaterial
			and (skin.material_override as ShaderMaterial).shader == RunnerTrack.PAINTED_SURFACE_SHADER,
			"cover dimensions, source height and opaque material match removal contract")
		_check(instance.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
			"covered faces were never shadow casters")
		if plane == null: continue
		var source := track._authored_day_meshes[String(instance.get_meta("authored_asset_id"))] as Mesh
		var faces := source.get_faces()
		for transform: Transform3D in instance.get_meta("authored_source_transforms", []):
			var contained := true
			for i: int in range(0, faces.size(), 3):
				if not _inside_cover(faces[i], faces[i + 1], faces[i + 2]): continue
				for corner: int in 3:
					var point := transform * faces[i + corner] - skin.position
					contained = contained and absf(point.x) < plane.size.x * 0.5 \
						and absf(point.z) < plane.size.y * 0.5 and point.y < 0.0
			_check(contained, "all removed vertices lie strictly below actual rotated module cover")
			covered_modules += 1
	_check(covered_modules == 60, "coverage proved for all sixty real cassette placements")

func _check_camera_clearance() -> void:
	var access: Dictionary = SettingsManager.settings.get("accessibility", {})
	var original: Variant = access.get("reduced_flashing", false)
	for size: Vector2i in [Vector2i(1920, 1080), Vector2i(800, 1733)]:
		var viewport := SubViewport.new()
		viewport.size = size
		viewport.own_world_3d = true
		viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		add_child(viewport)
		var game := CameraFixture.new()
		viewport.add_child(game)
		game._layout = LayoutProfile.for_view_size(Vector2(size))
		game.player = RunnerPlayer.new()
		game.add_child(game.player)
		game.player.setup({"species": "emperor"})
		game.player.set_input_enabled(false)
		game.camera = Camera3D.new()
		game.add_child(game.camera)
		var actual_height := RunnerCameraComposition.authored_height(game.player._visual)
		for height: float in [0.0, 0.6, 1.2, maxf(actual_height, 1.2)]:
			game._camera_hero_height = height
			for reduced: bool in [false, true]:
				access["reduced_flashing"] = reduced
				var clear := true
				for speed: float in [RunnerConfig.START_SPEED, RunnerConfig.MAX_SPEED]:
					for jump_y: float in [0.0, 2.0]:
						game.player.speed = speed
						game.player.position = Vector3(0.0, jump_y, -265.0)
						game._intro_t = 0.0
						game._camera_shake = 1.0
						game._land_dip = 2.0
						game._place_camera(0.0, true)
						clear = clear and game.camera.position.y >= 2.95
						game._catch_camera_captured = false
						for elapsed: float in [0.0, 0.1, 0.25, 0.5, 1.05, 2.0]:
							game._catch_elapsed = elapsed
							game._settle_camera(1.0 / 60.0)
							clear = clear and game.camera.position.y > 0.022
				_check(clear, "normal/catch camera stays above opaque cover %s height=%.3f reduced=%s"
					% [size, height, reduced])
		viewport.queue_free()
		await get_tree().process_frame
	access["reduced_flashing"] = original

func _panel_colours(mesh: Mesh) -> bool:
	var arrays := mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var colours: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var blue := 0
	var dark := 0
	for i: int in vertices.size():
		var v := vertices[i]
		var c := colours[i].linear_to_srgb()
		if is_equal_approx(absf(v.x), 5.40) and v.y > 0.90 and v.y < 1.44:
			if c.b > c.r * 1.8 and c.b > 0.5: blue += 1
		if is_equal_approx(absf(v.x), 5.505) and v.y > 0.30 and v.y < 0.90:
			if c.b > c.r and c.b < 0.4: dark += 1
	return blue > 0 and dark > 0

func _gameplay_signature(root: Node) -> PackedStringArray:
	var result := PackedStringArray()
	for node: Node in root.find_children("*", "Area3D", true, false):
		var area := node as Area3D
		var family := ""
		for group: StringName in [RunnerConfig.GROUP_HAZARD, RunnerConfig.GROUP_PICKUP, RunnerConfig.GROUP_POWERUP]:
			if area.is_in_group(group): family = String(group)
		if not family.is_empty():
			result.append("%s|%s|%s|%s|%s" % [family, area.get_meta("kind", ""),
				area.get_meta("powerup", ""), area.global_position, area.get_child(0).shape])
	result.sort()
	return result

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("[runner_reference_walls] " + label)
