class_name RunnerReferenceHazardArt
extends RefCounted
## Reference-derived 2.5D artwork. Gameplay retains independent 3D colliders.
## One shared atlas, cached cards/materials; seal facing flips UVs, never the card.
const ATLAS_PATH := "res://assets/art/runner/hazards/hazards_reference_atlas_v2.png"
const ATLAS_SIZE := Vector2(1981, 793)
const REGIONS := {
	&"block": Rect2(28, 126, 855, 558),
	&"ridge": Rect2(900, 347, 479, 328),
	&"seal": Rect2(1395, 415, 572, 265),
}
const ENVELOPES := {&"block": Vector2(2.3, 2.0), &"ridge": Vector2(1.0, 0.8), &"seal": Vector2(3.0, 1.4)}
# Bottom alpha padding measured at the material alpha-scissor threshold.
# Sink the visible ice foot1cm into the surface; keep the seal grounded.
const ICE_FOOT_PADDING := {&"block": 8.0, &"ridge": 10.0}
const SEAL_FOOT_PADDING: float = 14.0
static var _meshes: Dictionary = {}
static var _materials: Dictionary = {}
static var _texture: Texture2D

static func mesh(kind: StringName) -> QuadMesh:
	assert(REGIONS.has(kind))
	if not _meshes.has(kind):
		var region: Rect2 = REGIONS[kind]
		var envelope: Vector2 = ENVELOPES[kind]
		var factor := minf(envelope.x / region.size.x, envelope.y / region.size.y)
		var card := QuadMesh.new()
		card.size = region.size * factor
		card.center_offset.y = card.size.y * 0.5
		if ICE_FOOT_PADDING.has(kind):
			card.center_offset.y -= ICE_FOOT_PADDING[kind] * factor + 0.01
		if kind == &"seal":
			card.center_offset.y -= SEAL_FOOT_PADDING * factor + 0.01
		_meshes[kind] = card
	return _meshes[kind]

static func material(kind: StringName, flipped: bool = false) -> StandardMaterial3D:
	assert(REGIONS.has(kind))
	var key := String(kind) + ("_right" if flipped else "_left")
	if not _materials.has(key):
		if _texture == null:
			_texture = load(ATLAS_PATH) as Texture2D
		var region: Rect2 = REGIONS[kind]
		var mat := StandardMaterial3D.new()
		mat.albedo_texture = _texture
		# Subtle sunlit ivory warmth lifts ice hazards off the cooler glacier lane.
		if kind == &"block" or kind == &"ridge":
			mat.albedo_color = Color(1.06, 0.98, 0.90)
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		mat.alpha_scissor_threshold = 0.35
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
		mat.billboard_keep_scale = true
		mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		mat.uv1_scale = Vector3(region.size.x / ATLAS_SIZE.x, region.size.y / ATLAS_SIZE.y, 1)
		mat.uv1_offset = Vector3(region.position.x / ATLAS_SIZE.x, region.position.y / ATLAS_SIZE.y, 0)
		if flipped:
			mat.uv1_scale.x *= -1
			mat.uv1_offset.x = region.end.x / ATLAS_SIZE.x
		_materials[key] = mat
	return _materials[key]
