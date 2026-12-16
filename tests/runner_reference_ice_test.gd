extends Node
const Ice = preload("res://scripts/runner/runner_reference_ice.gd")
var checks := 0
var failures := 0

func _ready() -> void:
	var block := Ice.block_mesh()
	var ridge := Ice.ridge_mesh()
	_check(block == Ice.block_mesh() and ridge == Ice.ridge_mesh(), "obstacle caches stable")
	for item: Array in [[block, Vector2(2.3, 2.0), &"block"], [ridge, Vector2(1.0, 0.8), &"ridge"]]:
		var card := item[0] as QuadMesh
		var envelope: Vector2 = item[1]
		var region: Rect2 = Ice.Art.REGIONS[item[2]]
		_check(card.size.x <= envelope.x and card.size.y <= envelope.y, "art fits hazard presentation envelope")
		_check(is_equal_approx(card.size.x / card.size.y, region.size.x / region.size.y), "reference aspect preserved")
		var alpha_foot: float = card.get_aabb().position.y + Ice.Art.ICE_FOOT_PADDING[item[2]] * card.size.y / region.size.y
		_check(is_equal_approx(alpha_foot, -0.01), "visible alpha foot embedded1cm; transparent padding excluded")
		_check(card.get_surface_count() == 1 and card.get_faces().size() == 6, "single two-triangle card")
	var source_scene := load("res://assets/art/runner/day/runner_day_iceberg_cluster_v1.tscn") as PackedScene
	var source_node := source_scene.instantiate()
	var source := RunnerTrack._first_scene_mesh(source_node)
	var sea := Ice.sea_mesh(source)
	_check(sea == Ice.sea_mesh(source), "sea derivative cached across chunks and retries")
	_check(sea.get_faces().size() == source.get_faces().size(), "sea triangle count unchanged")
	_check(sea.get_surface_count() == 1, "sea remains single draw surface")
	_check(sea.get_aabb().size.x > source.get_aabb().size.x and sea.get_aabb().size.y < source.get_aabb().size.y,
		"reference sea silhouette broader and lower than old rounded mass")
	_check(absf(sea.get_aabb().position.y) < 0.02, "sea waterline unchanged")
	_mesh_integrity(sea)
	source_node.free()
	var material := Ice.obstacle_material()
	_check(material == Ice.obstacle_material(), "cached obstacle material")
	_check(material.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR, "cutout depth without blended transparency")
	_check(material.albedo_texture != null and material.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED, "reference atlas retains approved lighting/colors")
	_check(Ice.material().albedo_texture == null and Ice.material().transparency == BaseMaterial3D.TRANSPARENCY_DISABLED, "distant sea material remains opaque untextured")
	_check(RunnerTrack._block_mesh() == block, "BLOCK cache resolves only to reference ice")
	for biome: int in RunnerTrack.BIOME_COUNT:
		for index: int in 6:
			var track := RunnerTrack.new()
			add_child(track)
			track._headless = false
			track._runner_art_set = load(RunnerGame.RUNNER_ART_SET_PATH)
			var chunk := RunnerTrack.RunnerChunk.new()
			chunk.index = index
			chunk.biome = biome
			track.add_child(chunk)
			_check(track._add_obstacle(chunk, RunnerTrack.Kind.BLOCK, 0, 1, -20.0), "live BLOCK placement accepted")
			chunk.finish(false)
			var area := chunk.get_child(0) as Area3D
			var visual := chunk.get_node_or_null("ObstacleBlocks") as MultiMeshInstance3D
			var collider := (area.get_child(0) as CollisionShape3D).shape as BoxShape3D
			_check(collider.size == Vector3(2.3, 2.0, 1.5), "BLOCK collider untouched in every biome")
			_check(visual != null and bool(visual.get_meta("reference_ice_block", false))
				and visual.multimesh.mesh == block and visual.material_override == material,
				"every BLOCK uses ice geometry/material, never a wooden crate")
			var block_transforms: Array = visual.get_meta("instance_transforms") if visual != null and visual.has_meta("instance_transforms") else []
			var block_xform := block_transforms[0] as Transform3D if not block_transforms.is_empty() else (visual.multimesh.get_instance_transform(0) if visual != null else Transform3D())
			_check(visual != null and block_xform.basis == Basis.IDENTITY, "ice follows collision axes")
			_check(visual != null and visual.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "flat ice card cannot cast detached sun silhouette")
			_check(track._add_obstacle(chunk, RunnerTrack.Kind.BLOCK, 1, 1, -20.0)
				and not track._add_obstacle(chunk, RunnerTrack.Kind.BLOCK, 2, 1, -20.0),
				"ice replacement preserves mandatory free lane")
			track.free()
	_test_generated_patterns(block, material)
	_test_powerup_pickups()
	_test_ridge_span()
	_test_contact_grounding()
	await get_tree().process_frame
	print("[runner_reference_ice] %d/%d passed; sea triangles=%d; obstacle triangles=%d" %
		[checks - failures, checks, sea.get_faces().size() / 3, block.get_faces().size() / 3])
	get_tree().quit(1 if failures else 0)

## Exercise the real incremental action builder, not a hand-placed showcase.
## Visuals must not change seeded hazards, fish, row admission or the RNG cursor.
func _test_generated_patterns(block: Mesh, material: Material) -> void:
	for biome: int in RunnerTrack.BIOME_COUNT:
		for pattern: int in [RunnerTrack.Pattern.LANE_WEAVE,
			RunnerTrack.Pattern.MIXED_GAUNTLET, RunnerTrack.Pattern.PINCH]:
			for seed_value: int in [419, 909177]:
				var signatures: Array[PackedStringArray] = []
				var rng_states: Array[int] = []
				for rendered: bool in [false, true]:
					var track := RunnerTrack.new()
					add_child(track)
					track._clear()
					track._headless = not rendered
					var chunk := RunnerTrack.RunnerChunk.new()
					chunk.biome = biome
					chunk.index = 20 + biome
					chunk.difficulty = 0.8
					track.add_child(chunk)
					var rng := RandomNumberGenerator.new()
					rng.seed = seed_value
					track._run_pattern(pattern, chunk, rng, 0.8)
					chunk.finish(not rendered)
					var signature := PackedStringArray()
					var ice_count := 0
					var only_ice := true
					for child: Node in chunk.get_children():
						if child is not Area3D:
							continue
						var area := child as Area3D
						signature.append("%s|%d|%d|%s" % [area.get_meta("kind", "fish"),
							area.get_meta("lane", -1), area.get_meta("span", 1), area.position])
						if rendered and area.get_meta("kind", "") == "block":
							ice_count += 1
					if rendered and ice_count > 0:
						var blocks := chunk.get_node_or_null("ObstacleBlocks") as MultiMeshInstance3D
						only_ice = blocks != null and blocks.multimesh.mesh == block \
							and blocks.material_override == material \
							and blocks.multimesh.instance_count == ice_count
					if rendered:
						# MIXED may legitimately roll only jump/slide rows. Weave and
						# pinch guarantee full-height obstacles in this difficulty range.
						_check(only_ice and (ice_count > 0 or pattern == RunnerTrack.Pattern.MIXED_GAUNTLET),
							"generated biome %d pattern %d seed %d has ice-only blocks" % [biome, pattern, seed_value])
						var safe_rows := true
						for blocked: int in chunk.rows.values():
							safe_rows = safe_rows and blocked < RunnerConfig.LANE_COUNT
						_check(safe_rows, "generated ice patterns retain a free lane in every row")
					signatures.append(signature)
					rng_states.append(rng.state)
					track.free()
				_check(signatures[0] == signatures[1] and rng_states[0] == rng_states[1],
					"ice presentation preserves seeded hazard/fish layout and RNG cursor")

func _test_powerup_pickups() -> void:
	var track := RunnerTrack.new()
	add_child(track)
	track._headless = false
	var chunk := RunnerTrack.RunnerChunk.new()
	track.add_child(chunk)
	for id: StringName in RunnerConfig.POWERUP_IDS:
		track._add_powerup(chunk, 1, -20.0, id)
		var pickup := chunk.get_child(chunk.get_child_count() - 1) as RunnerTrack.RunnerPowerup
		_check(pickup.is_in_group(RunnerConfig.GROUP_POWERUP)
			and not pickup.is_in_group(RunnerConfig.GROUP_HAZARD), "powerup remains a collectible, never an ice hazard")
		var visual := pickup.body.get_child(0) as MeshInstance3D
		_check(visual.mesh == RunnerTrack.PickupReference.mesh(id)
			and visual.mesh != Ice.block_mesh(), "powerup keeps its distinct icon solid")
		_check(pickup.collect() == id and pickup.collect() == &"", "powerup awards original id exactly once")
	track.free()

func _test_ridge_span() -> void:
	var track := RunnerTrack.new()
	add_child(track)
	track._clear()
	track._headless = false
	var chunk := RunnerTrack.RunnerChunk.new()
	track.add_child(chunk)
	var placed := track._add_obstacle(chunk, RunnerTrack.Kind.LOW, 1, 1, -20.0)
	_check(placed, "live ridge placement")
	if not placed:
		track.free()
		return
	chunk.finish(false)
	var area := chunk.get_child(0) as Area3D
	var collider := (area.get_child(0) as CollisionShape3D).shape as BoxShape3D
	var ridges := chunk.get_node_or_null("ObstacleRidges") as MultiMeshInstance3D
	var left := INF
	var right := -INF
	var correct := ridges != null and ridges.multimesh.mesh == Ice.ridge_mesh() and ridges.scale == Vector3.ONE
	if ridges != null:
		var ridge_transforms: Array = ridges.get_meta("instance_transforms") if ridges.has_meta("instance_transforms") else []
		for index: int in ridges.multimesh.instance_count:
			var t: Transform3D = ridge_transforms[index] if index < ridge_transforms.size() else ridges.multimesh.get_instance_transform(index)
			left = minf(left, t.origin.x - 0.5)
			right = maxf(right, t.origin.x + 0.5)
			correct = correct and t.basis.get_scale().is_equal_approx(Vector3.ONE)
	_check(correct, "wide ridge uses cached aspect-correct copies")
	_check(is_equal_approx(right - left, collider.size.x), "ridge artwork spans exact collision width")
	_check(is_equal_approx(collider.size.y, RunnerTrack.LOW_HEIGHT) and is_equal_approx(collider.size.z, RunnerTrack.LOW_DEPTH),
		"jump obstacle height/depth unchanged")
	track.free()

## Exercise actual authored floor and every pooled obstacle contact path.
## Looking only at mesh pivots missed a decal hidden below the ice skin.
func _test_contact_grounding() -> void:
	var track := RunnerTrack.new()
	add_child(track)
	track._clear()
	track._headless = false
	var catalog := ArtCatalog.new()
	catalog.manifest_path = "res://tests/fixtures/art/runner_day_kit_catalog.json"
	_check(catalog.reload_manifest() == OK, "grounding fixture catalog loads")
	track.configure_art(load("res://data/art/runner_art_set_foundation.tres") as RunnerArtSet, catalog)
	track._prime_authored_day_cache()
	var chunk := RunnerTrack.RunnerChunk.new()
	chunk.biome = RunnerTrack.Biome.DAY
	track.add_child(chunk)
	track._build_deck_stage(chunk, RunnerTrack.Pattern.OPEN, 3)
	var surface := chunk.get_node_or_null("GlacialIceSkin") as MeshInstance3D
	_check(surface != null, "actual authored ice surface exists")
	if surface == null:
		track.free()
		return
	var surface_y := (surface.transform * surface.mesh.get_aabb()).end.y
	var row := 0
	for kind: int in [RunnerTrack.Kind.BLOCK, RunnerTrack.Kind.LOW, RunnerTrack.Kind.BAR, RunnerTrack.Kind.RAMP]:
		var before := chunk.contact_patches.size()
		var placed := track._add_obstacle(chunk, kind, 1, 1, -20.0 - float(row) * 40.0)
		_check(placed, "grounding hazard %d placed" % kind)
		if placed:
			_check(chunk.contact_patches.size() > before, "hazard has a pooled contact patch")
			for i: int in range(before, chunk.contact_patches.size()):
				var patch_y := chunk.contact_patches[i].origin.y
				if kind == RunnerTrack.Kind.BLOCK or kind == RunnerTrack.Kind.LOW:
					_check(chunk.contact_patches[i].basis.get_scale().z <= 0.18 + 0.0001, "flat artwork gets contact band, not detached collider-depth oval")
				_check(patch_y > surface_y and is_equal_approx(patch_y - surface_y, 0.008),
					"contact patch clears actual ice surface by8mm")
		row += 1
	_check(is_zero_approx(track.floor_y_at(0.0)), "gameplay floor unchanged")
	track.free()

func _mesh_integrity(mesh: ArrayMesh) -> void:
	var arrays := mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var colours: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var valid := true
	var blue := 0
	var snow := 0
	for i: int in range(0, vertices.size(), 3):
		var winding := (vertices[i + 2] - vertices[i]).cross(vertices[i + 1] - vertices[i])
		valid = valid and winding.dot(normals[i]) > 0.0
	for i: int in vertices.size():
		valid = valid and vertices[i].is_finite() and normals[i].is_normalized()
		var c := colours[i].linear_to_srgb()
		if c.b > 0.75 and c.r < 0.85: blue += 1
		if c.r > 0.8 and c.g > 0.9: snow += 1
	_check(valid, "finite geometry and valid outward face normals")
	_check(blue > vertices.size() / 5 and snow > vertices.size() / 8, "distinct saturated blue fractures and white snow planes")

func _check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("[runner_reference_ice] " + message)
