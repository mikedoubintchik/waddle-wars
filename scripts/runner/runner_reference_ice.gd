class_name RunnerReferenceIce
extends RefCounted
## Obstacles use cached reference cards; distant sea retains its existing
## opaque geometry/material. Neither consumes gameplay randomness.

const Art = preload("res://scripts/runner/runner_reference_hazard_art.gd")
static var _sea: Dictionary = {}
static var _material: StandardMaterial3D

static func block_mesh() -> QuadMesh:
	return Art.mesh(&"block")

static func ridge_mesh() -> QuadMesh:
	return Art.mesh(&"ridge")

static func obstacle_material(low: bool = false) -> StandardMaterial3D:
	return Art.material(&"ridge" if low else &"block")

static func material() -> StandardMaterial3D:
	if _material == null:
		_material = StandardMaterial3D.new()
		_material.vertex_color_use_as_albedo = true
		_material.albedo_color = Color.WHITE
		_material.roughness = 0.40
		_material.metallic_specular = 0.22
		_material.emission_enabled = true
		_material.emission = Color("c5eaff")
		_material.emission_energy_multiplier = 0.055
	return _material

## Keep the approved five-mass imported topology and triangle budget. Broaden
## the shoreline silhouette, lower its rounded crown, and replace steel-atlas
## colours with the reference's blue fracture planes and bright snow caps.
static func sea_mesh(source: Mesh) -> ArrayMesh:
	var key := source.get_rid().get_id()
	if _sea.has(key):
		return _sea[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var faces := source.get_faces()
	var height := source.get_aabb().size.y
	for i: int in range(0, faces.size(), 3):
		var a := _sea_point(faces[i])
		var b := _sea_point(faces[i + 1])
		var c := _sea_point(faces[i + 2])
		var normal := (c - a).cross(b - a).normalized()
		var centre := (a + b + c) / 3.0
		var snowy := normal.y > 0.38 or centre.y > height * 0.72
		var tone := _face_colour(normal, i / 3, snowy)
		_emit(st, a, b, c, tone)
	var mesh := st.commit()
	_sea[key] = mesh
	return mesh

static func _sea_point(v: Vector3) -> Vector3:
	# Ground pivot and waterline stay exact; only art silhouette changes.
	return Vector3(v.x * 1.13, v.y * 0.90, v.z * 1.08)

static func _face_colour(normal: Vector3, index: int, snowy: bool) -> Color:
	if snowy:
		return Color("f5fcff").lerp(Color("c6e9ff"), 0.12 * float(posmod(index, 3))).srgb_to_linear()
	var t := clampf(0.42 + normal.x * 0.22 + normal.y * 0.20 + 0.13 * sin(float(index) * 2.3), 0.12, 0.86)
	return Color("218cd6").lerp(Color("8fdbff"), t).srgb_to_linear()

static func _emit(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, color: Color) -> void:
	var normal := (c - a).cross(b - a).normalized()
	for p: Vector3 in [a, b, c]:
		st.set_normal(normal)
		st.set_color(color)
		st.add_vertex(p)
