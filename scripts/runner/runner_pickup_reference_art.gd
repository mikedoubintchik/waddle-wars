class_name RunnerPickupReferenceArt
extends RefCounted
## Approved October28 reference-derived cards for fixed runner camera.
## Pickup faces pivot gently; sea cards remain camera-facing.
const PICKUP_ATLAS := "res://assets/art/runner/world_pickups/powerups_v1.png"
const SEA_ATLAS := "res://assets/art/runner/world_pickups/sea_ice_v1.png"
const REGIONS := {
	&"magnet": Rect2(65, 120, 580, 600),
	&"shield": Rect2(710, 55, 615, 675),
	&"double": Rect2(1340, 85, 675, 650),
	&"sea_large": Rect2(0, 70, 1115, 840),
	&"sea_small": Rect2(1115, 580, 556, 337),
}
static var _meshes: Dictionary = {}
static var _materials: Dictionary = {}

static func mesh(id: StringName) -> QuadMesh:
	if not _meshes.has(id):
		var region: Rect2 = REGIONS[id]
		var card := QuadMesh.new()
		if id == &"sea_large" or id == &"sea_small":
			var width := 18.0 if id == &"sea_large" else 7.0
			card.size = Vector2(width, width * region.size.y / region.size.x)
			# Put painted foam at the physical water plane. Submerged skirt is
			# below water, not a floating blue pedestal above its surface.
			var waterline := 700.0 if id == &"sea_large" else 225.0
			card.center_offset.y = (waterline / region.size.y - 0.5) * card.size.y
		else:
			card.size = region.size * (1.5 / maxf(region.size.x, region.size.y))
		_meshes[id] = card
	return _meshes[id]

static func material(id: StringName) -> StandardMaterial3D:
	if not _materials.has(id):
		var sea := id == &"sea_large" or id == &"sea_small"
		var atlas_size := Vector2(1671, 941) if sea else Vector2(2048, 768)
		var region: Rect2 = REGIONS[id]
		var mat := StandardMaterial3D.new()
		mat.albedo_texture = load(SEA_ATLAS if sea else PICKUP_ATLAS)
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		mat.alpha_scissor_threshold = 0.5
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y if sea else BaseMaterial3D.BILLBOARD_DISABLED
		mat.billboard_keep_scale = true
		mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		mat.uv1_scale = Vector3(region.size.x / atlas_size.x, region.size.y / atlas_size.y, 1)
		mat.uv1_offset = Vector3(region.position.x / atlas_size.x, region.position.y / atlas_size.y, 0)
		_materials[id] = mat
	return _materials[id]

## Twelve soft rays form a starburst, rather than an enclosing round halo.
## Vertex alpha feathers the rays; additive blending works without HDR bloom.
static var _auras: Dictionary = {}
static var _burst: ArrayMesh
static func aura_mesh() -> ArrayMesh:
	if _burst == null:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for i: int in 96:
			var a := float(i) * TAU / 96.0
			var b := float(i + 1) * TAU / 96.0
			var ra := 0.74 + 1.0 * pow(maxf(0.0, cos(a * 12.0)), 4.0)
			var rb := 0.74 + 1.0 * pow(maxf(0.0, cos(b * 12.0)), 4.0)
			var inner_a := Vector2.from_angle(a) * 0.40
			var inner_b := Vector2.from_angle(b) * 0.40
			var outer_a := Vector2.from_angle(a) * ra
			var outer_b := Vector2.from_angle(b) * rb
			for vertex: Array in [[Vector2.ZERO, 1.0], [inner_a, 0.95], [inner_b, 0.95],
				[inner_a, 0.95], [outer_a, 0.0], [outer_b, 0.0],
				[inner_a, 0.95], [outer_b, 0.0], [inner_b, 0.95]]:
				var p: Vector2 = vertex[0]
				st.set_normal(Vector3.BACK)
				st.set_color(Color(1, 1, 1, vertex[1]))
				st.add_vertex(Vector3(p.x, p.y, 0))
		_burst = st.commit()
	return _burst

static func aura_material(id: StringName) -> StandardMaterial3D:
	if not _auras.has(id):
		var mat := StandardMaterial3D.new()
		# Alpha blending preserves gold over the bright blue course; additive washes it white.
		mat.albedo_color = Color("ffc13d")
		mat.vertex_color_use_as_albedo = true
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_auras[id] = mat
	return _auras[id]

static var _glint: ArrayMesh
static var _glint_material: StandardMaterial3D
static func glint_mesh() -> ArrayMesh:
	if _glint == null:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for i: int in 8:
			for p: Vector2 in [Vector2.ZERO, Vector2.from_angle(i * PI / 4.0) * (0.12 if i % 2 == 0 else 0.028),
				Vector2.from_angle((i + 1) * PI / 4.0) * (0.12 if (i + 1) % 2 == 0 else 0.028)]:
				st.set_normal(Vector3.BACK)
				st.add_vertex(Vector3(p.x, p.y, 0))
		_glint = st.commit()
	return _glint

static func glint_material() -> StandardMaterial3D:
	if _glint_material == null:
		_glint_material = StandardMaterial3D.new()
		_glint_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_glint_material.albedo_color = Color("fff6cb")
		_glint_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _glint_material
