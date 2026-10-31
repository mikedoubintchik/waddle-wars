extends Node

const Variants = preload("res://scripts/characters/reviewed_penguin_variants.gd")
var passed := 0
var failed := 0


func _ready() -> void:
	_test_color_isolation()
	_test_crests()
	_test_feather_winding()
	_test_imported_resource()
	_test_reference_species_markings()
	print("[reviewed_penguin_variants] %d passed, %d failed" % [passed, failed])
	get_tree().quit(1 if failed else 0)


func _check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		push_error("[reviewed_penguin_variants] " + label)


func _look(species: String, hat: String = "") -> CharacterLook:
	var look := CharacterLook.new()
	look.species_id = species
	look.hat_id = hat
	return look


func _fixture(mesh: Mesh) -> Node3D:
	var model := Node3D.new()
	var body := MeshInstance3D.new()
	body.name = "Body"
	body.mesh = mesh
	model.add_child(body)
	var head := Node3D.new()
	head.name = "Head"
	model.add_child(head)
	return model


func _uv_pixel(image: Image, uv: Vector2i) -> Color:
	return image.get_pixel(uv.x, 1023 - uv.y)


func _test_color_isolation() -> void:
	for id: String in ["emperor", "adelie", "gentoo", "chinstrap", "king", "little_blue", "rockhopper", "macaroni"]:
		_check(Variants.supports_species(id), "requested species supported " + id)
	_check(not Variants.supports_species("unknown_species"), "unknown species not silently substituted")
	var source := Image.create(1024, 1024, false, Image.FORMAT_RGBA8)
	source.fill(Color("dba331"))
	var changed := [Vector2i(20, 20), Vector2i(21, 20), Vector2i(670, 540), Vector2i(680, 150)]
	var protected := [Vector2i(22, 20), Vector2i(23, 20), Vector2i(680, 300), Vector2i(2, 2)]
	for uv: Vector2i in changed + protected:
		source.set_pixel(uv.x, 1023 - uv.y, Color("404040"))
	source.set_pixel(21, 1003, Color("555555"))
	source.set_pixel(22, 1003, Color("ece9df"))
	source.set_pixel(23, 1003, Color("dba331"))
	var original_bytes := source.get_data()
	var texture := ImageTexture.create_from_image(source)
	var material := StandardMaterial3D.new()
	material.albedo_texture = texture
	material.normal_enabled = true
	material.normal_texture = texture
	material.roughness_texture = texture
	material.metallic_texture = texture
	material.normal_scale = 0.65
	material.metallic_specular = 0.15
	var mesh := BoxMesh.new()
	mesh.material = material
	var first := _fixture(mesh)
	var second := _fixture(mesh)
	var emperor := _fixture(mesh)
	var initial_transform := first.transform
	var state := Variants.apply(_look("little_blue"), first, first.get_node("Head"))
	var body := first.get_node("Body") as MeshInstance3D
	var blue := body.get_active_material(0) as StandardMaterial3D
	var actual := blue.albedo_texture.get_image()
	_check(state.ok and state.recolored and state.changed_texels == 4, "only masked chart texels recolored")
	_check(first.transform == initial_transform and body.mesh == mesh, "pigment leaves geometry and transform untouched")
	_check(texture.get_image().get_data() == original_bytes and mesh.material == material,
		"shared imported material and texture remain byte-identical")
	_check(blue != material and blue.normal_texture == material.normal_texture
		and blue.roughness_texture == material.roughness_texture and blue.metallic_texture == material.metallic_texture
		and is_equal_approx(blue.normal_scale, 0.65) and is_equal_approx(blue.metallic_specular, 0.15), "variant preserves imported PBR detail")
	_check(actual.has_mipmaps(), "generated color texture retains mipmaps")
	for uv: Vector2i in changed:
		var color := _uv_pixel(actual, uv)
		_check(color.b > color.g and color.g > color.r, "plumage reads muted blue " + str(uv))
	for uv: Vector2i in protected:
		_check(_uv_pixel(actual, uv) == _uv_pixel(source, uv), "ivory, gold, feet and padding protected " + str(uv))
	_check(_uv_pixel(actual, changed[1]).get_luminance() > _uv_pixel(actual, changed[0]).get_luminance(),
		"feather pigment contrast survives hue change")
	Variants.apply(_look("little_blue"), second, second.get_node("Head"))
	var second_material := (second.get_node("Body") as MeshInstance3D).get_active_material(0) as StandardMaterial3D
	_check(second_material != blue and second_material.albedo_texture == blue.albedo_texture,
		"instances isolate material state while reusing one pigment texture")
	Variants.apply(_look("emperor"), emperor, emperor.get_node("Head"))
	_check((emperor.get_node("Body") as MeshInstance3D).get_active_material(0) == material,
		"simultaneous Emperor keeps original imported material")
	Variants.apply(_look("emperor"), first, first.get_node("Head"))
	_check(body.get_active_material(0) == material, "reused instance can return to exact Emperor material")
	first.free()
	second.free()
	emperor.free()


func _test_crests() -> void:
	var mesh := BoxMesh.new()
	mesh.material = StandardMaterial3D.new()
	var signatures: Dictionary = {}
	for species: String in ["rockhopper", "macaroni"]:
		for hat: String in ["", "hat_beanie", "hat_earwarmers", "hat_headset", "hat_crown"]:
			var model := _fixture(mesh)
			var head := model.get_node("Head") as Node3D
			var state := Variants.apply(_look(species, hat), model, head)
			var crest := head.get_node(Variants.CREST_NAME) as MeshInstance3D
			_check(state.ok and state.crest_mesh_count == 1 and state.crest_triangles > 0,
				"crest remains visible with " + species + "/" + hat)
			_check((model.get_node("Body") as MeshInstance3D).get_active_material(0) == mesh.material,
				"crested species preserve Emperor body material " + species + "/" + hat)
			var vertices: PackedVector3Array = crest.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			_check(_connected_components(crest.mesh) == 12,
				"twelve complete rooted feathers; no detached cut tips " + species + "/" + hat)
			if hat.is_empty():
				signatures[species] = var_to_bytes(vertices)
			var initial := crest.mesh
			Variants.apply(_look(species, hat), model, head)
			_check(head.get_child_count() == 1 and (head.get_child(0) as MeshInstance3D).mesh == initial,
				"reapply reuses cached crest without duplicate attachments " + species + "/" + hat)
			model.free()
	_check(signatures.rockhopper != signatures.macaroni, "brow fans and swept crown have distinct geometry")


func _connected_components(mesh: Mesh) -> int:
	# Weld by position so flat-shading normal splits do not masquerade as
	# disconnected geometry. Removed mid-feather bands would add components.
	var vertices: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX]
	var neighbors: Dictionary = {}
	for index: int in range(0, indices.size(), 3):
		var points: Array[Vector3] = []
		for corner: int in 3:
			var key := vertices[indices[index + corner]].snapped(Vector3.ONE * 0.000001)
			points.append(key)
			if not neighbors.has(key):
				neighbors[key] = []
		for corner: int in 3:
			neighbors[points[corner]].append(points[(corner + 1) % 3])
			neighbors[points[(corner + 1) % 3]].append(points[corner])
	var seen: Dictionary = {}
	var components := 0
	for point: Vector3 in neighbors:
		if seen.has(point):
			continue
		components += 1
		var pending: Array[Vector3] = [point]
		while not pending.is_empty():
			var current: Vector3 = pending.pop_back()
			if seen.has(current):
				continue
			seen[current] = true
			for adjacent: Vector3 in neighbors[current]:
				if not seen.has(adjacent):
					pending.append(adjacent)
	return components


func _test_feather_winding() -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	Variants._feather(surface, Vector3.ZERO, Vector3(0, 0.5, 0), Vector3.UP, 0.04)
	surface.generate_normals()
	surface.index()
	var mesh := surface.commit()
	var vertices: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX]
	var checked := 0
	var outward := true
	for index: int in range(0, indices.size(), 3):
		var a := vertices[indices[index]]
		var b := vertices[indices[index + 1]]
		var c := vertices[indices[index + 2]]
		var center := (a + b + c) / 3.0
		if center.y < 0.2 or center.y > 0.8:
			continue
		checked += 1
		outward = outward and Plane(a, b, c).normal.dot(Vector3(center.x, 0, center.z)) > 0.0
	_check(checked > 0 and outward, "clockwise feather surfaces face outward under Godot Plane convention")


func _test_imported_resource() -> void:
	var model := (load("res://assets/art/characters/runner_penguin_v1.glb") as PackedScene).instantiate() as Node3D
	var body := model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var original := body.get_active_material(0) as StandardMaterial3D
	var original_image := original.albedo_texture.get_image()
	var original_bytes := original_image.get_data()
	var original_mesh := body.mesh
	var head := Node3D.new()
	model.add_child(head)
	var state := Variants.apply(_look("little_blue"), model, head)
	var blue := body.get_active_material(0) as StandardMaterial3D
	_check(state.ok and state.changed_texels > 100000, "actual reviewed atlas accepts selective pigment")
	_check(body.mesh == original_mesh and original.albedo_texture.get_image().get_data() == original_bytes,
		"actual reviewed source geometry and albedo preserved")
	_check(blue.normal_texture == original.normal_texture and blue.roughness_texture == original.roughness_texture,
		"actual reviewed normal and roughness retained")
	for rect: Rect2i in [Rect2i(648, 520, 168, 240), Rect2i(832, 520, 168, 240)]:
		var before := original_image.get_region(rect)
		before.clear_mipmaps()
		before.convert(Image.FORMAT_RGBA8)
		var after := blue.albedo_texture.get_image().get_region(rect)
		after.clear_mipmaps()
		after.convert(Image.FORMAT_RGBA8)
		_check(before.get_data() == after.get_data(), "complete original foot chart unchanged " + str(rect))
	model.free()


func _body_color(image: Image, uv: Vector2) -> Color:
	return _uv_pixel(image, Vector2i(8 + roundi(uv.x * 624.0), 8 + roundi(uv.y * 1008.0)))


func _detached_base_pixels(image: Image) -> Image:
	# The headless renderer may return its stored Image directly. Test-side
	# format conversion must never modify the source we are testing. Compare
	# identical RGBA8 base-pixel encodings, while separately checking raw source
	# bytes and variant mipmaps below.
	var pixels := image.duplicate() as Image
	if pixels.is_compressed():
		_check(pixels.decompress() == OK, "species pixel fixture decompresses copied image")
	pixels.clear_mipmaps()
	pixels.convert(Image.FORMAT_RGBA8)
	return pixels


func _test_reference_species_markings() -> void:
	var model := (load("res://assets/art/characters/runner_penguin_v1.glb") as PackedScene).instantiate() as Node3D
	var body := model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var original := body.get_active_material(0) as StandardMaterial3D
	var source_image := original.albedo_texture.get_image()
	var source_bytes := source_image.get_data()
	var source := _detached_base_pixels(source_image)
	_check(original.albedo_texture.get_image().get_data() == source_bytes,
		"pixel fixture preparation preserves original imported texture bytes")
	var mesh := body.mesh
	var head := Node3D.new()
	model.add_child(head)
	var signatures: Dictionary = {}
	for species: String in ["adelie", "gentoo", "chinstrap", "king"]:
		var state := Variants.apply(_look(species), model, head)
		var material := body.get_active_material(0) as StandardMaterial3D
		var variant_image := material.albedo_texture.get_image()
		var image := _detached_base_pixels(variant_image)
		_check(state.ok and state.recolored and state.reference == Variants.SPECIES_REFERENCES[species]
			and ResourceLoader.exists(state.reference), species + " uses existing approved wardrobe reference")
		_check(body.mesh == mesh and material.normal_texture == original.normal_texture
			and material.roughness_texture == original.roughness_texture
			and material.metallic_texture == original.metallic_texture
			and original.albedo_texture.get_image().get_data() == source_bytes,
			species + " leaves source geometry and PBR maps immutable")
		_check(variant_image.has_mipmaps() and Variants._species_textures.size() <= Variants.SPECIES_CACHE_LIMIT,
			species + " has mipmapped pigment within two-texture LRU")
		for rectangle: Rect2i in [Rect2i(648, 520, 168, 240), Rect2i(832, 520, 168, 240), Rect2i(0, 0, 8, 1024)]:
			_check(image.get_region(rectangle).get_data() == source.get_region(rectangle).get_data(),
				species + " keeps feet and atlas padding exact")
		var back := _body_color(image, Vector2(0.5, 0.82))
		_check(back.r < 0.5 and back.g < 0.5 and back.b < 0.5, species + " preserves dark dorsal plumage")
		match species:
			"adelie":
				var ear := _body_color(image, Vector2(0.318, 0.78))
				_check(ear.r < 0.35 and ear.g < 0.35 and ear.b < 0.35,
					"Adelie removes Emperor gold instead of relabeling unchanged Emperor")
			"gentoo":
				var band := _body_color(image, Vector2(0.5, 0.922))
				var crown := _body_color(image, Vector2(0.5, 0.98))
				_check(band.r > 0.75 and band.g > 0.75 and crown.r < 0.5,
					"Gentoo ivory band crosses rear crown with dark crown above")
			"chinstrap":
				var cheek := _body_color(image, Vector2(0.2, 0.82))
				var strap := _body_color(image, Vector2(0.2, 0.751))
				_check(cheek.r > 0.75 and strap.r < 0.35,
					"Chinstrap has white side-face and narrow dark strap")
			"king":
				for uv: Vector2 in [Vector2(0.318, 0.815), Vector2(0.03, 0.70)]:
					var patch := _body_color(image, uv)
					_check(patch.r > 0.75 and patch.r > patch.g and patch.g > patch.b * 2.0,
						"King has reference orange ear/throat pigment " + str(uv))
		var hash := HashingContext.new()
		hash.start(HashingContext.HASH_SHA256)
		hash.update(image.get_data())
		signatures[species] = hash.finish().hex_encode()
		# Exercise replacement on the same node: switching species must neither
		# layer marks nor mutate a sibling using the original imported material.
		Variants.apply(_look("emperor"), model, head)
		_check(body.get_active_material(0) == original, species + " can reset to exact Emperor material")
	for first: String in signatures:
		for second: String in signatures:
			if first < second:
				_check(signatures[first] != signatures[second], first + " and " + second + " retain distinct plumage")
	model.free()
