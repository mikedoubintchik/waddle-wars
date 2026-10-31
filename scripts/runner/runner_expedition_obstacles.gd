class_name RunnerExpeditionObstacles
extends RefCounted
## Reference-derived object artwork for the runner's fixed approach camera.
## Art geometry is independent of the unchanged collision/launch geometry.
const ART := "res://assets/art/runner/world_pickups/obstacle_objects_v3.png"
const ATLAS := Vector2(1774, 887)
static var _cache: Dictionary = {}
static var _material: StandardMaterial3D

static func material() -> StandardMaterial3D:
	if _material == null:
		_material = StandardMaterial3D.new()
		_material.albedo_texture = load(ART) as Texture2D
		_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		_material.alpha_scissor_threshold = 0.35
		_material.cull_mode = BaseMaterial3D.CULL_DISABLED
		_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	return _material

static var _ramp_material: ShaderMaterial

static func ramp_material() -> ShaderMaterial:
	if _ramp_material == null:
		_ramp_material = ShaderMaterial.new()
		_ramp_material.shader = load("res://assets/art/runner/materials/runner_ramp_arrows_v1.gdshader") as Shader
		_ramp_material.set_shader_parameter("art", load(ART))
		if not SettingsManager.setting_changed.is_connected(_on_ramp_setting_changed):
			SettingsManager.setting_changed.connect(_on_ramp_setting_changed)
	_ramp_material.set_shader_parameter("animate_arrows", not UITheme.reduced_motion())
	return _ramp_material

static func _on_ramp_setting_changed(key: String, _value: Variant) -> void:
	if key == "accessibility/reduced_flashing" and _ramp_material != null:
		_ramp_material.set_shader_parameter("animate_arrows", not UITheme.reduced_motion())

static func ramp_mesh(width: float, height: float, depth: float) -> ArrayMesh:
	var key := "ramp:%f:%f:%f" % [width, height, depth]
	if _cache.has(key):
		return _cache[key]
	var st := _begin()
	# Crop the irregular atlas silhouette without including the neighboring beam.
	# Foot sits at the real launch edge; the far snowy posts rise at the far edge.
	var pixels: Array[Vector2] = [Vector2(40, 65), Vector2(925, 65),
		Vector2(925, 450), Vector2(1112, 850), Vector2(40, 850)]
	for i: int in range(1, pixels.size() - 1):
		for pixel: Vector2 in [pixels[0], pixels[i], pixels[i + 1]]:
			var t := (850.0 - pixel.y) / 785.0
			st.set_normal(Vector3.BACK)
			st.set_uv(pixel / ATLAS)
			# Fill the lane visually without growing the gameplay trigger. Correct
			# the reference's baked perspective before the camera applies its own.
			var art_width := minf(width * 1.15, RunnerConfig.LANE_WIDTH - 0.16)
			var x := ((pixel.x - 40.0) / 1072.0 - 0.5) * art_width * (1.0 + 0.25 * t)
			st.add_vertex(Vector3(clampf(x, -art_width * 0.5, art_width * 0.5),
				0.015 + t * (height + 0.65), depth * (0.5 - t)))
	_cache[key] = st.commit()
	return _cache[key]

static func barrier_mesh(width: float, clearance: float, thickness: float, depth: float) -> ArrayMesh:
	var key := "bar:%f:%f:%f:%f" % [width, clearance, thickness, depth]
	if _cache.has(key):
		return _cache[key]
	var st := _begin()
	var post_width := minf(0.82, width * 0.20)
	var top := clearance + thickness + 0.85
	for side: float in [-1.0, 1.0]:
		_card(st, Rect2(1240, 390, 260, 464),
			side * (width - post_width) * 0.5, 0.0, post_width, top, 0.0)
	# Preserve a compact central arrow instead of stretching it across three lanes.
	# Plain painted regions absorb extra beam width; snow and stripe edges stay intact.
	var beam_width := width - post_width * 0.65
	var center_width := minf(1.12, beam_width * 0.40)
	var outer_width := (beam_width - center_width) * 0.5
	var z := minf(depth * 0.38, 0.4)
	_card(st, Rect2(980, 126, 278, 217), -(center_width + outer_width) * 0.5,
		clearance, outer_width, thickness + 0.12, z)
	_card(st, Rect2(1258, 126, 180, 217), 0.0,
		clearance, center_width, thickness + 0.12, z)
	_card(st, Rect2(1438, 126, 283, 217), (center_width + outer_width) * 0.5,
		clearance, outer_width, thickness + 0.12, z)
	_cache[key] = st.commit()
	return _cache[key]

static func _begin() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st

static func _card(st: SurfaceTool, crop: Rect2, x: float, bottom: float,
		width: float, height: float, z: float) -> void:
	var points: Array[Vector2] = [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0),
		Vector2(0, 1), Vector2(1, 0), Vector2(0, 0)]
	for p: Vector2 in points:
		st.set_normal(Vector3.BACK)
		st.set_uv((crop.position + p * crop.size) / ATLAS)
		st.add_vertex(Vector3(x + (p.x - 0.5) * width, bottom + (1.0 - p.y) * height, z))
