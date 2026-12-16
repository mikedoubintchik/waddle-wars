extends RefCounted
## Pigment and head attachments for the unchanged reviewed runner body.
## Imported meshes, materials, normal/MR maps, skeleton and clips stay immutable.

const SPECIES := ["emperor", "adelie", "gentoo", "chinstrap", "king", "little_blue", "rockhopper", "macaroni"]
const SPECIES_REFERENCES := {
	"adelie": "res://assets/art/ui/wardrobe_outfits_v1/body_adelie__none__none__none.webp",
	"gentoo": "res://assets/art/ui/wardrobe_outfits_v1/body_gentoo__none__none__none.webp",
	"chinstrap": "res://assets/art/ui/wardrobe_outfits_v1/body_chinstrap__none__none__none.webp",
	"king": "res://assets/art/ui/wardrobe_outfits_v1/body_midnight__none__none__none.webp",
}
const SPECIES_MARKINGS := {
	"adelie": "charcoal_plumage_without_emperor_gold",
	"gentoo": "white_crown_band",
	"chinstrap": "white_face_wrap_and_narrow_dark_strap",
	"king": "orange_ear_and_throat_patches",
}
const SPECIES_PIGMENTS := {
	"adelie": Color("293039"), "gentoo": Color("303b48"),
	"chinstrap": Color("28313c"), "king": Color("354455"),
}
# Two recent species atlases (~10.7 MiB including mipmaps) in addition to the
# established Little Blue atlas. Live materials retain textures after eviction.
# Browsing the wardrobe never builds these; only a runner's equipped look does.
const SPECIES_CACHE_LIMIT := 2
static var _species_textures: Dictionary = {}
static var _species_recent: Array[String] = []
const ATLAS_SIZE := 1024
# Blender bottom-left atlas coordinates from the reviewed source metadata.
# Deliberately omit both foot charts. Pale underfaces and gold are masked below.
const PLUMAGE_CHARTS := [Rect2i(8, 8, 624, 1008),
	Rect2i(648, 520, 168, 496), Rect2i(832, 520, 168, 496),
	Rect2i(648, 136, 168, 112), Rect2i(832, 136, 168, 112), Rect2i(648, 8, 352, 112)]
const BLUE_PIGMENT := Color("52759b")
const CREST_NAME := "ReviewedSpeciesCrest"
static var _blue_textures: Dictionary = {}
static var _crest_recipes: Dictionary = {}
static var _crest_material: StandardMaterial3D
static var _linear: PackedFloat64Array = []
static var _srgb: PackedByteArray = []
static var _col_forward: PackedFloat64Array = []
static var _col_gentoo_center: PackedFloat64Array = []
static var _col_gentoo_fwd: PackedFloat64Array = []
static var _col_king_side_sq: PackedFloat64Array = []
static var _col_king_throat_fwd: PackedFloat64Array = []
static var _col_chin_face_fwd: PackedFloat64Array = []
static var _col_chin_strap_fwd: PackedFloat64Array = []
static var _col_chin_strap_y: PackedFloat64Array = []


static func supports_species(id: String) -> bool:
	return id in SPECIES


static func apply(look: CharacterLook, model: Node3D, head_socket: Node3D) -> Dictionary:
	var species := look.species_id if look != null else ""
	var state := {"species": species, "species_id": species, "supported": supports_species(species), "ok": false,
		"recolored": false, "crest_style": "none", "crest_mesh_count": 0,
		"palette": "muted_blue_charcoal_v1" if species == "little_blue" else "reviewed_emperor_original",
		"geometry_unchanged": true, "source_materials_unchanged": true}
	if SPECIES_REFERENCES.has(species):
		state["palette"] = "wardrobe_species_pigment_v1"
		state["reference"] = SPECIES_REFERENCES[species]
		state["markings"] = SPECIES_MARKINGS[species]
		state["presentation_scope"] = "rear and rear-quarter; existing front presentation unchanged"
	if not state.supported or model == null or head_socket == null:
		return state
	var old_crest := head_socket.get_node_or_null(NodePath(CREST_NAME))
	if old_crest != null:
		old_crest.free()
	for raw: Node in model.find_children("*", "MeshInstance3D", true, false):
		var instance := raw as MeshInstance3D
		if instance.mesh == null:
			continue
		for surface: int in instance.mesh.get_surface_count():
			var original := instance.mesh.surface_get_material(surface) as StandardMaterial3D
			if original == null:
				state["error"] = "Reviewed variant requires imported standard PBR material"
				return state
			var previous := instance.get_surface_override_material(surface)
			if previous != null and not String(previous.get_meta("reviewed_species_variant", "")).is_empty():
				instance.set_surface_override_material(surface, null)
			if species != "little_blue" and not SPECIES_REFERENCES.has(species):
				continue
			var pigment := _little_blue_texture(original.albedo_texture) if species == "little_blue" \
				else _species_texture(original.albedo_texture, species)
			if pigment.is_empty():
				state["error"] = "Reviewed variant requires the readable 1024px source atlas"
				return state
			# Shallow duplicate keeps the exact imported normal/MR resources. Only
			# this instance's albedo changes; Emperor and siblings retain the source.
			var material := original.duplicate() as StandardMaterial3D
			material.albedo_texture = pigment.texture
			material.set_meta("reviewed_species_variant", species)
			instance.set_surface_override_material(surface, material)
			state["recolored"] = true
			state["changed_texels"] = pigment.changed_texels
			state["marked_texels"] = pigment.get("marked_texels", 0)
	if species in ["rockhopper", "macaroni"]:
		var key := species + ":" + look.hat_id
		if not _crest_recipes.has(key):
			_crest_recipes[key] = _build_crest(species, look.hat_id)
		var recipe: Dictionary = _crest_recipes[key]
		var crest := MeshInstance3D.new()
		crest.name = CREST_NAME
		crest.mesh = recipe.mesh
		crest.material_override = _yellow_material()
		crest.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		crest.set_meta("apparel_no_shadow", true)
		crest.set_meta("reviewed_species", species)
		head_socket.add_child(crest)
		state["crest_style"] = "outward_brow_fans" if species == "rockhopper" else "swept_forehead_crown"
		state["crest_mesh_count"] = 1
		state["crest_triangles"] = recipe.triangles
		state["hat_clearance"] = "continuous feather roots tucked beneath hat; no segment deletion"
	state["ok"] = true
	return state


static func _species_texture(source: Texture2D, species: String) -> Dictionary:
	if source == null or not SPECIES_REFERENCES.has(species):
		return {}
	var key := "%s:%s" % [source.get_instance_id(), species]
	if _species_textures.has(key):
		_species_recent.erase(key)
		_species_recent.append(key)
		return _species_textures[key]
	var image := source.get_image()
	if image == null or image.get_size() != Vector2i(ATLAS_SIZE, ATLAS_SIZE):
		return {}
	image = image.duplicate()
	if image.is_compressed() and image.decompress() != OK:
		return {}
	image.clear_mipmaps()
	image.convert(Image.FORMAT_RGBA8)
	var bytes := image.get_data()
	_prepare_color_tables()
	var pigment := (SPECIES_PIGMENTS[species] as Color).srgb_to_linear()
	var luma := pigment.get_luminance()
	var value_gain := 0.88 if species in ["adelie", "chinstrap"] else (1.10 if species == "king" else 1.0)
	var hue_factors := Vector3(pigment.r, pigment.g, pigment.b) * (value_gain / luma)
	var pig_r := pigment.r
	var pig_g := pigment.g
	var pig_b := pigment.b
	var hf_r := hue_factors.x
	var hf_g := hue_factors.y
	var hf_b := hue_factors.z
	var ivory := Color("e8e4d5").srgb_to_linear()
	var orange := Color("f6a020").srgb_to_linear()
	var mark_r_pos := orange.r if species == "king" else ivory.r
	var mark_g_pos := orange.g if species == "king" else ivory.g
	var mark_b_pos := orange.b if species == "king" else ivory.b
	var changed := 0
	var marked := 0
	for chart_index: int in PLUMAGE_CHARTS.size():
		var chart: Rect2i = PLUMAGE_CHARTS[chart_index]
		var main_chart := chart_index == 0
		var y_start := chart.position.y
		var y_end := chart.end.y
		var x_start := chart.position.x
		var x_end := chart.end.x
		for uv_y: int in range(y_start, y_end):
			var row_base := ((ATLAS_SIZE - 1 - uv_y) * ATLAS_SIZE) * 4
			var uv_yn := float(uv_y - 8) / 1008.0 if main_chart else 0.0
			var row_has_mark := false
			var throat_val := 0.0
			var chin_face_y := 0.0
			if main_chart:
				if species == "gentoo":
					row_has_mark = uv_yn >= 0.855 and uv_yn <= 0.951
				elif species == "chinstrap":
					row_has_mark = uv_yn >= 0.694 and uv_yn <= 0.936
					if row_has_mark:
						chin_face_y = smoothstep(0.695, 0.725, uv_yn) * (1.0 - smoothstep(0.90, 0.935, uv_yn))
				elif species == "king":
					row_has_mark = uv_yn >= 0.644 and uv_yn <= 0.936
					if row_has_mark:
						throat_val = smoothstep(0.645, 0.685, uv_yn) * (1.0 - smoothstep(0.72, 0.76, uv_yn))
			var king_y_sq := pow((uv_yn - 0.815) / 0.112, 2.0) if species == "king" and row_has_mark else 0.0
			for x: int in range(x_start, x_end):
				var offset := row_base + x * 4
				var r := int(bytes[offset])
				var g := int(bytes[offset + 1])
				var b := int(bytes[offset + 2])
				var high := maxi(r, maxi(g, b))
				if high >= 112 and (not main_chart or r <= 85) and not row_has_mark:
					continue
				var low := mini(r, mini(g, b))
				var charcoal := clampf((112.0 - high) / 12.0, 0.0, 1.0) \
					* clampf((float(low) / maxi(high, 1) - 0.64) / 0.08, 0.0, 1.0)
				var gold := _gold_mask(r, g, b) if main_chart and r > 85 else 0.0
				var mark_x := 0.0
				var mark_neg := false
				if row_has_mark:
					var ci := x - 8
					match species:
						"gentoo":
							var band := 1.0 - smoothstep(0.018, 0.028, absf(uv_yn - _col_gentoo_center[ci]))
							mark_x = band * _col_gentoo_fwd[ci]
						"chinstrap":
							var face := chin_face_y * _col_chin_face_fwd[ci]
							var strap := (1.0 - smoothstep(0.006, 0.012, absf(uv_yn - _col_chin_strap_y[ci]))) \
								* _col_chin_strap_fwd[ci]
							if strap > 0.5:
								mark_x = strap
								mark_neg = true
							else:
								mark_x = face
						"king":
							var ear := 1.0 - smoothstep(0.78, 1.13, _col_king_side_sq[ci] + king_y_sq)
							var throat := throat_val * _col_king_throat_fwd[ci]
							mark_x = maxf(ear, throat)
				if charcoal <= 0.0 and gold <= 0.0 and mark_x <= 0.0:
					continue
				var lr := _linear[r]
				var lg := _linear[g]
				var lb := _linear[b]
				var source_luma := lr * 0.2126 + lg * 0.7152 + lb * 0.0722
				# Existing feather relief remains in the normal map. Keep a modest
				# amount of its pigment variation when a dark patch becomes ivory.
				var detail := clampf(source_luma / (0.32 if gold > 0.5 else 0.035), 0.82, 1.12)
				var mr := pig_r if mark_neg else mark_r_pos
				var mg := pig_g if mark_neg else mark_g_pos
				var mb := pig_b if mark_neg else mark_b_pos
				var vr := lerpf(lerpf(lerpf(lr, source_luma * hf_r, charcoal), pig_r * detail, gold), mr * detail, mark_x)
				var vg := lerpf(lerpf(lerpf(lg, source_luma * hf_g, charcoal), pig_g * detail, gold), mg * detail, mark_x)
				var vb := lerpf(lerpf(lerpf(lb, source_luma * hf_b, charcoal), pig_b * detail, gold), mb * detail, mark_x)
				bytes[offset] = _srgb[clampi(roundi(vr * 4095.0), 0, 4095)]
				bytes[offset + 1] = _srgb[clampi(roundi(vg * 4095.0), 0, 4095)]
				bytes[offset + 2] = _srgb[clampi(roundi(vb * 4095.0), 0, 4095)]
				changed += 1
				marked += int(mark_x > 0.05)
	var colored := Image.create_from_data(ATLAS_SIZE, ATLAS_SIZE, false, Image.FORMAT_RGBA8, bytes)
	if colored.generate_mipmaps() != OK:
		return {}
	var texture := ImageTexture.create_from_image(colored)
	texture.resource_name = "ReviewedSpecies_%s" % species
	var result := {"source": source, "texture": texture, "changed_texels": changed, "marked_texels": marked}
	_species_textures[key] = result
	_species_recent.append(key)
	while _species_recent.size() > SPECIES_CACHE_LIMIT:
		_species_textures.erase(_species_recent.pop_front())
	return result


static func _gold_mask(r: int, g: int, b: int) -> float:
	return smoothstep(85.0, 135.0, float(r)) \
		* smoothstep(1.25, 1.8, float(r) / maxf(1.0, float(b))) \
		* (1.0 - smoothstep(0.85, 1.0, float(g) / maxf(1.0, float(r))))


static func _species_mark(species: String, uv: Vector2) -> Vector2:
	# Source atlas convention from build_penguin_rear_surface.py: u=0 is
	# forward (+Y in Blender); u=.5 is the back. v follows source body height.
	# These pigment boundaries follow the approved wardrobe species references,
	# not billboard decals or extra body geometry. A negative y denotes charcoal.
	var theta := TAU * (uv.x + 0.25)
	var forward := sin(theta)
	match species:
		"gentoo":
			var center := 0.922 - 0.038 * absf(cos(theta))
			var band := 1.0 - smoothstep(0.018, 0.028, absf(uv.y - center))
			return Vector2(band * (1.0 - smoothstep(0.20, 0.55, forward)), 1.0)
		"chinstrap":
			var face := smoothstep(0.695, 0.725, uv.y) * (1.0 - smoothstep(0.90, 0.935, uv.y)) \
				* smoothstep(-0.68, -0.30, forward)
			var strap := (1.0 - smoothstep(0.006, 0.012, absf(uv.y - (0.748 + forward * 0.010)))) \
				* smoothstep(-0.64, -0.25, forward)
			return Vector2(strap, -1.0) if strap > 0.5 else Vector2(face, 1.0)
		"king":
			var side := minf(absf(wrapf(theta + 0.43, -PI, PI)), absf(wrapf(theta - PI - 0.43, -PI, PI)))
			var ellipse := pow(side / 0.31, 2.0) + pow((uv.y - 0.815) / 0.112, 2.0)
			var ear := 1.0 - smoothstep(0.78, 1.13, ellipse)
			var throat := smoothstep(0.645, 0.685, uv.y) * (1.0 - smoothstep(0.72, 0.76, uv.y)) \
				* smoothstep(0.15, 0.55, forward)
			return Vector2(maxf(ear, throat), 1.0)
	return Vector2.ZERO


static func _charcoal_mask(r: int, g: int, b: int) -> float:
	# Same charcoal discriminator as tools/art/penguin_motion_surface.py.
	var high := maxi(r, maxi(g, b))
	var low := mini(r, mini(g, b))
	return clampf((112.0 - high) / 12.0, 0.0, 1.0) \
		* clampf((float(low) / maxi(high, 1) - 0.64) / 0.08, 0.0, 1.0)


static func _little_blue_texture(source: Texture2D) -> Dictionary:
	if source == null:
		return {}
	var key := source.get_instance_id()
	if _blue_textures.has(key):
		return _blue_textures[key]
	var image := source.get_image()
	if image == null or image.get_size() != Vector2i(ATLAS_SIZE, ATLAS_SIZE):
		return {}
	# get_image is not a writable reference to the source texture. Duplicate
	# nonetheless so this recipe also remains safe with custom Texture2D types.
	image = image.duplicate()
	if image.is_compressed() and image.decompress() != OK:
		return {}
	image.clear_mipmaps()
	image.convert(Image.FORMAT_RGBA8)
	var bytes := image.get_data()
	_prepare_color_tables()
	var hue := BLUE_PIGMENT.srgb_to_linear()
	var hue_luma := hue.r * 0.2126 + hue.g * 0.7152 + hue.b * 0.0722
	var factors := Vector3(hue.r, hue.g, hue.b) * (1.35 / hue_luma)
	var fr := factors.x
	var fg := factors.y
	var fb := factors.z
	var changed := 0
	for chart: Rect2i in PLUMAGE_CHARTS:
		for uv_y: int in range(chart.position.y, chart.end.y):
			var row_base := ((ATLAS_SIZE - 1 - uv_y) * ATLAS_SIZE) * 4
			for x: int in range(chart.position.x, chart.end.x):
				var offset := row_base + x * 4
				var r := int(bytes[offset])
				var g := int(bytes[offset + 1])
				var b := int(bytes[offset + 2])
				var high := maxi(r, maxi(g, b))
				if high >= 112:
					continue
				var low := mini(r, mini(g, b))
				var mask := clampf((112.0 - high) / 12.0, 0.0, 1.0) \
					* clampf((float(low) / maxi(high, 1) - 0.64) / 0.08, 0.0, 1.0)
				if mask <= 0.0:
					continue
				var lr := _linear[r]
				var lg := _linear[g]
				var lb := _linear[b]
				var luminance := lr * 0.2126 + lg * 0.7152 + lb * 0.0722
				bytes[offset] = _srgb[clampi(roundi(lerpf(lr, luminance * fr, mask) * 4095.0), 0, 4095)]
				bytes[offset + 1] = _srgb[clampi(roundi(lerpf(lg, luminance * fg, mask) * 4095.0), 0, 4095)]
				bytes[offset + 2] = _srgb[clampi(roundi(lerpf(lb, luminance * fb, mask) * 4095.0), 0, 4095)]
				changed += 1
	var colored := Image.create_from_data(ATLAS_SIZE, ATLAS_SIZE, false, Image.FORMAT_RGBA8, bytes)
	if colored.generate_mipmaps() != OK:
		return {}
	var texture := ImageTexture.create_from_image(colored)
	texture.resource_name = "ReviewedLittleBluePigment"
	# Retain source reference as well as ID: cache keys cannot alias freed RIDs.
	var result := {"source": source, "texture": texture, "changed_texels": changed}
	_blue_textures[key] = result
	return result


static func _prepare_color_tables() -> void:
	if not _linear.is_empty():
		return
	for index: int in 256:
		var value := float(index) / 255.0
		_linear.append(value / 12.92 if value <= 0.04045 else pow((value + 0.055) / 1.055, 2.4))
	for index: int in 4096:
		var value := float(index) / 4095.0
		var converted := value * 12.92 if value <= 0.0031308 else 1.055 * pow(value, 1.0 / 2.4) - 0.055
		_srgb.append(clampi(roundi(converted * 255.0), 0, 255))
	for ci: int in 624:
		var theta := TAU * (float(ci) / 624.0 + 0.25)
		var forward := sin(theta)
		_col_forward.append(forward)
		_col_gentoo_center.append(0.922 - 0.038 * absf(cos(theta)))
		_col_gentoo_fwd.append(1.0 - smoothstep(0.20, 0.55, forward))
		var side := minf(absf(wrapf(theta + 0.43, -PI, PI)), absf(wrapf(theta - PI - 0.43, -PI, PI)))
		_col_king_side_sq.append(pow(side / 0.31, 2.0))
		_col_king_throat_fwd.append(smoothstep(0.15, 0.55, forward))
		_col_chin_face_fwd.append(smoothstep(-0.68, -0.30, forward))
		_col_chin_strap_fwd.append(smoothstep(-0.64, -0.25, forward))
		_col_chin_strap_y.append(0.748 + forward * 0.010)


static func _yellow_material() -> StandardMaterial3D:
	if _crest_material == null:
		_crest_material = StandardMaterial3D.new()
		_crest_material.albedo_color = Color("efc637")
		_crest_material.roughness = 0.88
		_crest_material.metallic_specular = 0.15
		_crest_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _crest_material


static func _build_crest(species: String, hat: String) -> Dictionary:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var triangles := 0
	for side: float in [-1.0, 1.0]:
		for index: int in 6:
			var spread := float(index) / 5.0
			var start: Vector3
			var bend: Vector3
			var end: Vector3
			if species == "rockhopper":
				start = Vector3(side * (0.105 + spread * 0.030), -0.035, -0.155 + spread * 0.016)
				bend = Vector3(side * (0.230 + spread * 0.035), 0.090 + spread * 0.035, -0.135)
				end = Vector3(side * (0.330 + spread * 0.035), 0.055 + spread * 0.082, -0.050 + spread * 0.025)
			else:
				start = Vector3(side * (0.020 + spread * 0.018), 0.008 + spread * 0.006, -0.185)
				bend = Vector3(side * (0.180 + spread * 0.040), 0.085, -0.140 + spread * 0.025)
				end = Vector3(side * (0.275 + spread * 0.045), -0.050 - spread * 0.035, 0.035 + spread * 0.030)
			if hat == "hat_beanie":
				# Reviewed cuff runs y=-.106..-.020 with a .243m radius and
				# 1.18 depth stretch. Root inside its lower edge; continuous
				# feather arcs emerge at the sides. Real hat depth occludes
				# the tucked root instead of deleting broad AABB sections.
				if species == "rockhopper":
					start = Vector3(side * (0.125 + spread * 0.030), -0.110, -0.170)
				else:
					start = Vector3(side * (0.080 + spread * 0.035), -0.106, -0.210)
					bend = Vector3(side * (0.230 + spread * 0.020), 0.050, -0.150)
			triangles += _feather(surface, start, bend, end, 0.012 + spread * 0.003)
	surface.generate_normals()
	surface.index()
	return {"mesh": surface.commit(), "triangles": triangles}


static func _feather(surface: SurfaceTool, start: Vector3, bend: Vector3,
		end: Vector3, width: float) -> int:
	# Curved closed blades, not straight cones. Elliptical rings give each
	# feather a shallow ridge and a tapered silhouette from the chase camera.
	var rings: Array[PackedVector3Array] = []
	for step: int in 9:
		var t := float(step) / 8.0
		var center := (1.0 - t) * (1.0 - t) * start + 2.0 * (1.0 - t) * t * bend + t * t * end
		var tangent := (2.0 * (1.0 - t) * (bend - start) + 2.0 * t * (end - bend)).normalized()
		var across := tangent.cross(Vector3.FORWARD).normalized()
		var normal := tangent.cross(across).normalized()
		var radius := width * pow(sin(PI * t), 0.65)
		var ring := PackedVector3Array()
		for corner: int in 6:
			var angle := TAU * float(corner) / 6.0
			ring.append(center + across * cos(angle) * radius + normal * sin(angle) * radius * 0.30)
		rings.append(ring)
	var triangles := 0
	for step: int in 8:
		for corner: int in 6:
			var next := (corner + 1) % 6
			# Godot front faces use clockwise winding. Plane(a,b,c) normal
			# must point away from this feather's centerline, not into it.
			for vertex: Vector3 in [rings[step][corner], rings[step + 1][next], rings[step][next],
					rings[step][corner], rings[step + 1][corner], rings[step + 1][next]]:
				surface.add_vertex(vertex)
			triangles += 2
	return triangles
