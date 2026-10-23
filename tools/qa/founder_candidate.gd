extends RefCounted
## Isolated Founder review recipe. Caller supplies the real reviewed Emperor,
## fitted red-scarf geometry and Aurora emitter; no gameplay or ownership APIs.

const CANDIDATE_ID := "founder_candidate_v1"
const FRONT_REPRESENTATION := "Existing procedural Emperor face; Founder palette only, not authored portrait fidelity"
const APPEARANCE_ID := "founder_v1"
const META_KEY := &"ww_founder_candidate"
const LOCAL_BINDING := "res://art_src/commerce/founder_candidate_v1.json"
const PACKAGE_BINDING := "res://qa_founder/founder_candidate_v1.json"
const LOCAL_TRAIL := "res://art_src/commerce/trail_founder_particle_game_v1.webp"
const PACKAGE_TRAIL := "res://qa_founder/trail_founder_particle_game_v1.webp"
const TRAIL_SOURCE_SHA256 := "f368afa5b0b3a9eb3a936cd666ab69b350aab4eb189e85d60343bd89a571d173"
const ALBEDO_RGBA_SHA256 := "1dd979c664083ebeaf13dd9e23851eb51f0c2613b725cc56e5b1565887815cfa"
const NORMAL_RGBA_SHA256 := "16a601b53b10693f2919f159adc5c243054fb0aa6d0b998fdc60b6ebd7991a9e"
const MR_RGBA_SHA256 := "0be035c0872349b0b4ef8cfa3b78a8beb70f4e47174c447403e16a59f156cbdb"
const SOURCE_SHA256 := {
	"assets/shaders/penguin.gdshader": "c26644e55286d1d31a77120d03d051a106de5dfcaecb68c54c3701735b3da7c0",
	"assets/art/characters/runner_penguin_v1.glb": "206632fc655b49dc590caa621b01f2ce83ccd3108ff4a4c82787e0e8a016eef2",
	"scripts/characters/reviewed_runner_penguin.gd": "edaa8f11101556f9e4789d61d3b9b577ad812577b6eba19f35bde704e02a7af6",
	"scripts/characters/reviewed_penguin_gait.gd": "8b23fdff943797d6bf36561fb8d0513c3a68ac0ccfeab82ca89231f02562653c",
	"data/art/runner_penguin_waddle_v6.tres": "43c4de6c6695668b88abfe8360e2486035b8ba8b36aad9ce4625b9c8c4031a34",
	"scripts/characters/runner_surface_post_import.gd": "f291629ebc59dab033697a54e16be4a38f3585e7bb37be7e4e806cd60730518c",
	"scripts/characters/reviewed_penguin_variants.gd": "65fceaf0840558ffeb5341a29278f77a47640a1c69e169d9c306d02433a6cdcd",
	"scripts/characters/penguin_apparel.gd": "ba2197a9ac299128e9f002129f5f9d3edb79c369ed174a1e6d0da7962011f3d3",
	"scripts/characters/penguin_visual.gd": "f4868850f614f3ed7c1e46bca256f4869fe57232c517f80e849276c69735c68e",
	"scripts/characters/trail_effect.gd": "89d004bff2d6af871e8c19cccf245d9b12d9215c806bfe74719cc2666846e232",
	"scripts/art/character_look.gd": "cd73df13e4811fba6fa5a88e887524363046d0b55e4af9056cc1cdf1304a5d33",
}
const IMPORT_POLICY_PATH := "assets/art/characters/runner_penguin_v1.glb.import"
const IMPORT_POLICY_SHA256 := "efad742863aff068b10325e199d87731fc7934d637684fcfeb6529814735f454"
const IMPORT_POLICY := {
	"remap": {
		"importer": "scene",
		"importer_version": 1,
		"type": "PackedScene"
	},
	"deps": {
		"source_file": "res://assets/art/characters/runner_penguin_v1.glb"
	},
	"params": {
		"nodes/root_type": "",
		"nodes/root_name": "",
		"nodes/root_script": null,
		"mesh_library/use_node_names_as_mesh_names": false,
		"array_mesh/deduplicate_surfaces": true,
		"nodes/apply_root_scale": true,
		"nodes/root_scale": 1.0,
		"nodes/import_as_skeleton_bones": false,
		"nodes/use_name_suffixes": false,
		"nodes/use_node_type_suffixes": false,
		"meshes/ensure_tangents": true,
		"meshes/generate_lods": false,
		"meshes/create_shadow_meshes": false,
		"meshes/light_baking": 1,
		"meshes/lightmap_texel_size": 0.2,
		"meshes/force_disable_compression": false,
		"skins/use_named_skins": true,
		"animation/import": true,
		"animation/fps": 30,
		"animation/trimming": false,
		"animation/remove_immutable_tracks": false,
		"animation/import_rest_as_RESET": false,
		"import_script/path": "res://scripts/characters/runner_penguin_post_import.gd",
		"materials/extract": 0,
		"materials/extract_format": 0,
		"materials/extract_path": "",
		"_subresources": {
			"nodes": {
				"PATH:AnimationPlayer": {
					"compression/enabled": false,
					"optimizer/enabled": false
				}
			}
		},
		"gltf/naming_version": 2,
		"gltf/embedded_image_handling": 3,
		"gltf/texture_map_mode": 0
	}
}
const SEMANTIC_IDS := {"body": "body_founder", "scarf": "scarf_founder", "trail": "trail_founder"}
const RECIPE_IDS := {"species": "emperor", "scarf": "scarf_red", "trail": "trail_aurora"}
const ATLAS_SIZE := 1024
const PLUMAGE_CHARTS := [Rect2i(8, 8, 624, 1008),
	Rect2i(648, 520, 168, 496), Rect2i(832, 520, 168, 496),
	Rect2i(648, 136, 168, 112), Rect2i(832, 136, 168, 112), Rect2i(648, 8, 352, 112)]
const BLUE := Color("174f89")
const TEAL := Color("29818b")
const SILVER := Color("dce5e9")
const ICE := Color("b8e3ef")
const GOLD := Color("e7bd59")
const Apparel = preload("res://scripts/characters/penguin_apparel.gd")
static var _pigment: Dictionary = {}
static var _cloth_textures: Dictionary = {}
static var _trail_texture: Texture2D
static var _front_shader: Shader
static var _linear: PackedFloat64Array = []
static var _srgb: PackedByteArray = []

var _visual: WeakRef
var _trail: WeakRef
var _body_overrides: Array[Dictionary] = []
var _cloth_overrides: Array[Dictionary] = []
var _metadata: Array[Dictionary] = []
var _front_overrides: Array[Dictionary] = []
var _original_trail_mesh: Mesh
var _candidate_trail_mesh: Mesh
var _state: Dictionary = {"ok": false, "error": "Candidate not applied", "active": false}


func apply_to(visual: PenguinVisual, trail: TrailEffect) -> Dictionary:
	restore()
	_state = {"ok": false, "error": "", "active": false, "candidate_only": true,
		"production_ready": false, "candidate_id": CANDIDATE_ID, "appearance_id": APPEARANCE_ID,
		"semantic_ids": SEMANTIC_IDS.duplicate(), "recipe_ids": RECIPE_IDS.duplicate(),
		"front_fidelity": FRONT_REPRESENTATION,
		"front_palette": "pending", "authored_front_fidelity": false,
		"owner_visual_approval": "pending", "physical_phone_evidence": "pending"}
	if not is_instance_valid(visual) or not is_instance_valid(trail):
		return _fail("Actual PenguinVisual and TrailEffect required")
	if not _context_allowed(visual):
		return _fail("Founder candidate requires an enabled isolated offline QA context")
	var binding_path := PACKAGE_BINDING if FileAccess.file_exists(PACKAGE_BINDING) else LOCAL_BINDING
	if OS.has_feature("web") and binding_path != PACKAGE_BINDING:
		return _fail("Web candidate requires prepared source binding")
	if not FileAccess.file_exists(binding_path):
		return _fail("Founder source binding missing")
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(binding_path))
	if not parsed is Dictionary:
		return _fail("Founder source binding malformed")
	var binding: Dictionary = parsed
	var binding_error := _binding_error(binding)
	if not binding_error.is_empty():
		return _fail(binding_error)
	_state["binding_sha256"] = FileAccess.get_sha256(binding_path)
	_state["source_sha256"] = binding.source_sha256.duplicate()
	_state["source_validation"] = "Exporter-pinned source plus exact imported image bytes" if OS.has_feature("web") else "Exact local source files plus imported image bytes"
	if not visual.has_reviewed_runner_backend():
		return _fail("Reviewed runtime renderer unavailable")
	var rig := visual._runner_backend
	var baseline := rig.snapshot()
	if baseline.variant.get("species", "") != "emperor" or baseline.variant.get("recolored", true) \
			or baseline.apparel_ids != ["scarf_red"]:
		return _fail("Candidate requires unchanged Emperor with only fitted scarf_red")
	if not String(baseline.observed_source_sha256).is_empty() \
			and baseline.observed_source_sha256 != SOURCE_SHA256["assets/art/characters/runner_penguin_v1.glb"]:
		return _fail("Observed reviewed GLB does not match binding")
	var bodies := rig.model.find_children("*", "MeshInstance3D", true, false)
	if bodies.size() != 1:
		return _fail("Candidate requires the one accepted skinned mesh")
	var body := bodies[0] as MeshInstance3D
	if body.mesh == null or body.mesh.get_surface_count() != 1 or body.material_override != null \
			or body.material_overlay != null or body.get_surface_override_material(0) != null:
		return _fail("Candidate requires original source surface without other overrides")
	var source_material := body.mesh.surface_get_material(0) as StandardMaterial3D
	if source_material == null or _texture_hash(source_material.albedo_texture) != ALBEDO_RGBA_SHA256 \
			or _texture_hash(source_material.normal_texture) != NORMAL_RGBA_SHA256 \
			or _texture_hash(source_material.roughness_texture) != MR_RGBA_SHA256:
		return _fail("Imported material maps differ from accepted source")
	var scalp := _scalp_mapping(body.mesh)
	if not bool(scalp.ok):
		return _fail("Upper forward scalp UV mapping could not be verified")
	var scarf := rig.get_socket(&"neck_socket").get_node_or_null("scarf_red") as Node3D
	if scarf == null or scarf.get_child_count() != 3:
		return _fail("Fitted three-part scarf unavailable")
	var cloth_nodes: Array[MeshInstance3D] = []
	for part: Node in scarf.get_children():
		var cloth_part := part as MeshInstance3D
		if cloth_part == null or not cloth_part.material_override is StandardMaterial3D \
				or not cloth_part.name in ["ScarfCollar", "ScarfTailLeft", "ScarfTailRight"]:
			return _fail("Unexpected scarf recipe")
		cloth_nodes.append(cloth_part)
	if trail.get_meta("cosmetic_id", "") != "trail_aurora" or not trail.draw_pass_1 is QuadMesh \
			or not trail.process_material is ParticleProcessMaterial:
		return _fail("Candidate requires actual Aurora emitter recipe")
	var original_draw := (trail.draw_pass_1 as QuadMesh).material as StandardMaterial3D
	if original_draw == null or original_draw.albedo_texture != TrailEffect._particle_texture("trail_aurora"):
		return _fail("Aurora source draw material was changed")
	var texture := _load_trail_texture()
	if texture == null:
		return _fail("Bound Founder trail texture unavailable")
	var pigment := _founder_texture(source_material.albedo_texture)
	if pigment.is_empty() or int(pigment.marked_texels) < 100:
		return _fail("Founder pigment/scalp mark could not be derived")
	var front := _prepare_front(visual)
	if front.is_empty():
		return _fail("Existing procedural front materials or source shader unavailable")
	# Validate and prepare all resources before the first instance mutation.
	var colored := source_material.duplicate() as StandardMaterial3D
	colored.albedo_texture = pigment.texture
	colored.set_meta(META_KEY, APPEARANCE_ID)
	var next_cloth: Array[StandardMaterial3D] = []
	for part: MeshInstance3D in cloth_nodes:
		var cloth := part.material_override.duplicate() as StandardMaterial3D
		cloth.albedo_color = Color.WHITE
		cloth.albedo_texture = _cloth_texture(String(part.name) != "ScarfCollar")
		cloth.set_meta(META_KEY, "scarf_founder")
		next_cloth.append(cloth)
	var next_mesh := trail.draw_pass_1.duplicate() as QuadMesh
	var next_draw := original_draw.duplicate() as StandardMaterial3D
	next_draw.albedo_texture = texture
	next_draw.set_meta(META_KEY, "trail_founder")
	next_mesh.material = next_draw
	_visual = weakref(visual)
	_trail = weakref(trail)
	_body_overrides.append({"node": weakref(body), "surface": 0, "mesh": body.mesh,
		"before": body.get_surface_override_material(0), "after": colored})
	body.set_surface_override_material(0, colored)
	for index: int in cloth_nodes.size():
		var part := cloth_nodes[index]
		_cloth_overrides.append({"node": weakref(part), "mesh": part.mesh,
			"before": part.material_override, "after": next_cloth[index]})
		part.material_override = next_cloth[index]
	_original_trail_mesh = trail.draw_pass_1
	_candidate_trail_mesh = next_mesh
	trail.draw_pass_1 = next_mesh
	_front_overrides = front
	for entry: Dictionary in _front_overrides:
		(entry.node.get_ref() as MeshInstance3D).material_override = entry.after
	for node: Node in [visual, scarf, trail]:
		var had_metadata := node.has_meta(META_KEY)
		_metadata.append({"node": weakref(node), "present": had_metadata,
			"value": node.get_meta(META_KEY) if had_metadata else null})
		node.set_meta(META_KEY, CANDIDATE_ID)
	_state["front_palette"] = "instance-local palette/scarf; pending visual review"
	_state["ok"] = true
	_state["active"] = true
	_state["changed_texels"] = pigment.changed_texels
	_state["marked_texels"] = pigment.marked_texels
	_state["marking"] = {"status": "scalp_albedo_only_pending_visual_review", "location": scalp,
		"front_portrait_fidelity_proven": false, "color": SILVER.to_html(false)}
	_state["pigment_rgba_sha256"] = pigment.rgba_sha256
	_state["trail_source_sha256"] = TRAIL_SOURCE_SHA256
	_state["trail_rgba_sha256"] = _texture_hash(texture)
	_state["trail_size"] = [texture.get_width(), texture.get_height()]
	return snapshot()


func snapshot() -> Dictionary:
	var result := _state.duplicate(true)
	var visual := _visual.get_ref() as PenguinVisual if _visual != null else null
	var trail := _trail.get_ref() as TrailEffect if _trail != null else null
	result["active"] = bool(result.get("ok", false)) and visual != null and trail != null
	if result.active:
		var intact := trail.draw_pass_1 == _candidate_trail_mesh
		for entry: Dictionary in _body_overrides:
			var node := entry.node.get_ref() as MeshInstance3D
			intact = intact and node != null and node.mesh == entry.mesh \
				and node.get_surface_override_material(int(entry.surface)) == entry.after
		for entry: Dictionary in _cloth_overrides:
			var node := entry.node.get_ref() as MeshInstance3D
			# Reviewed tails have identical rest/moving meshes, verified by tests.
			intact = intact and node != null and node.mesh == entry.mesh and node.material_override == entry.after
		for entry: Dictionary in _front_overrides:
			var node := entry.node.get_ref() as MeshInstance3D
			intact = intact and node != null and node.material_override == entry.after \
				and (node.mesh == entry.mesh or (node is Apparel.ScarfTail and node.mesh in [node.rest_mesh, node.moving_mesh]))
		result["instance_resources_intact"] = intact
		result["active"] = intact
		result["reviewed_visible"] = visual.is_reviewed_runner_visible()
		result["front_fallback"] = visual._runner_front_fallback
		result["trail_emitting"] = trail.emitting
		result["trail_amount"] = trail.amount
		result["trail_lifetime"] = trail.lifetime
	return result


func restore() -> void:
	for entry: Dictionary in _front_overrides:
		var node := entry.node.get_ref() as MeshInstance3D
		if node != null and node.material_override == entry.after:
			node.material_override = entry.before
	_front_overrides.clear()
	for entry: Dictionary in _body_overrides:
		var node := entry.node.get_ref() as MeshInstance3D
		if node != null and node.mesh == entry.mesh and node.get_surface_override_material(int(entry.surface)) == entry.after:
			node.set_surface_override_material(int(entry.surface), entry.before)
	for entry: Dictionary in _cloth_overrides:
		var node := entry.node.get_ref() as MeshInstance3D
		if node != null and node.material_override == entry.after:
			node.material_override = entry.before
	var trail := _trail.get_ref() as TrailEffect if _trail != null else null
	if trail != null and trail.draw_pass_1 == _candidate_trail_mesh:
		trail.draw_pass_1 = _original_trail_mesh
	for entry: Dictionary in _metadata:
		var node := entry.node.get_ref() as Node
		if node != null and node.get_meta(META_KEY, "") == CANDIDATE_ID:
			if entry.present:
				node.set_meta(META_KEY, entry.value)
			else:
				node.remove_meta(META_KEY)
	_body_overrides.clear()
	_cloth_overrides.clear()
	_metadata.clear()
	_visual = null
	_trail = null
	_original_trail_mesh = null
	_candidate_trail_mesh = null
	_state["active"] = false
	_state["ok"] = false
	_state["restored"] = true


static func _prepare_front(visual: PenguinVisual) -> Array[Dictionary]:
	# The hidden, existing front facade has independent materials and scarf
	# fittings. Recolor only its plumage, never its eyes, bill or feet. Source
	# meshes, shader and shared caches remain exact; no new face is authored.
	var prepared: Array[Dictionary] = []
	if not is_instance_valid(visual._scale_root) or visual._body == null or visual._neck_anchor == null or visual._face_anchor == null:
		return prepared
	var body_material := visual._body.material_override as ShaderMaterial
	if body_material == null or body_material.shader == null:
		return prepared
	var shader := _front_palette_shader(body_material.shader)
	if shader == null:
		return prepared
	for raw: Node in visual._scale_root.find_children("*", "MeshInstance3D", true, false):
		var node := raw as MeshInstance3D
		if node in [visual._foot_l, visual._foot_r] or visual._face_anchor.is_ancestor_of(node):
			continue
		var original := node.material_override as ShaderMaterial
		if original == null or original.shader != body_material.shader:
			continue
		var material := original.duplicate() as ShaderMaterial
		material.shader = shader
		material.set_shader_parameter("founder_forehead", 1.0 if node == visual._body else 0.0)
		material.set_meta(META_KEY, "founder_front_palette")
		prepared.append({"node":weakref(node), "mesh":node.mesh, "before":original, "after":material})
	var scarf := visual._neck_anchor.get_node_or_null("scarf_red")
	if prepared.is_empty() or scarf == null or scarf.get_child_count() != 3:
		return []
	for raw: Node in scarf.get_children():
		var part := raw as MeshInstance3D
		if part == null or not part.material_override is StandardMaterial3D \
				or not part.name in ["ScarfCollar", "ScarfTailLeft", "ScarfTailRight"]:
			return []
		var material := part.material_override.duplicate() as StandardMaterial3D
		material.albedo_color = Color.WHITE
		material.albedo_texture = _cloth_texture(String(part.name) != "ScarfCollar")
		material.set_meta(META_KEY, "scarf_founder")
		prepared.append({"node":weakref(part), "mesh":part.mesh, "before":part.material_override, "after":material})
	return prepared


static func _front_palette_shader(source: Shader) -> Shader:
	if _front_shader != null:
		return _front_shader
	# Keep the production shader's lighting/detail program. A source-bound,
	# instance-only copy alters its albedo input; no vertex or topology change.
	var marker := "\tvec3 base = COLOR.rgb * tint.rgb;"
	if source.code.count(marker) != 1 or source.code.count("varying vec3 v_obj;") != 1:
		return null
	var recipe := """
	vec3 base = COLOR.rgb * tint.rgb;
	float founder_dark = (1.0 - smoothstep(0.32, 0.48, max(base.r, max(base.g, base.b))))
		* smoothstep(0.84, 0.96, base.b / max(base.r, 0.001));
	float founder_luma = dot(base, vec3(0.2126, 0.7152, 0.0722));
	vec3 founder_hue = mix(vec3(0.0902, 0.3098, 0.5373), vec3(0.1608, 0.5059, 0.5451),
		clamp(founder_luma * 0.9, 0.0, 0.28));
	vec3 founder_pigment = founder_hue * founder_luma * 1.10 / dot(founder_hue, vec3(0.2126, 0.7152, 0.0722));
	base = mix(base, founder_pigment, founder_dark);
	float founder_width = abs(v_obj.x) / 0.10;
	float founder_curve = 0.945 + 0.035 * founder_width * founder_width;
	float founder_mark = (1.0 - smoothstep(0.004, 0.007, abs(v_obj.y - founder_curve)))
		* (1.0 - smoothstep(0.85, 1.0, founder_width))
		* (1.0 - smoothstep(-0.10, -0.06, v_obj.z)) * founder_forehead * founder_dark;
	base = mix(base, vec3(0.8627, 0.8980, 0.9137), founder_mark);
"""
	_front_shader = Shader.new()
	_front_shader.code = source.code.replace("varying vec3 v_obj;", "uniform float founder_forehead = 0.0;\nvarying vec3 v_obj;").replace(marker, recipe)
	_front_shader.resource_name = "FounderCandidateExistingFrontPlumage"
	return _front_shader


func _fail(message: String) -> Dictionary:
	_state["ok"] = false
	_state["error"] = message
	_state["active"] = false
	return snapshot()


static func _context_allowed(visual: PenguinVisual) -> bool:
	if ProjectSettings.get_setting("qa/founder_candidate_enabled", false) != true \
			or not bool(ProjectSettings.get_setting("application/config/use_custom_user_dir", false)):
		return false
	var identity := String(ProjectSettings.get_setting("application/config/custom_user_dir_name", ""))
	if not OS.has_feature("web"):
		return identity.begins_with("waddle-wars-founder-")
	if not identity.begins_with("waddle-chrome-reference-") or not visual.is_inside_tree():
		return false
	var bridge := visual.get_node_or_null("/root/ChromeReferenceQA")
	return bridge != null and bridge.get("_enabled") == true and bool(bridge.call("_offline_fixture_ready"))


static func _binding_error(binding: Dictionary) -> String:
	if binding.get("schema") != 1 or binding.get("id") != CANDIDATE_ID \
			or binding.get("candidate_only") != true or binding.get("production_ready") != false \
			or binding.get("appearance_id") != APPEARANCE_ID:
		return "Founder binding identity/gate mismatch"
	if binding.get("semantic_ids") != SEMANTIC_IDS or binding.get("recipe_ids") != RECIPE_IDS:
		return "Founder binding recipe mismatch"
	var import_error := _import_policy_error(binding)
	if not import_error.is_empty():
		return import_error
	var hashes: Variant = binding.get("source_sha256")
	if not hashes is Dictionary:
		return "Founder binding source map missing"
	for path: String in SOURCE_SHA256:
		if hashes.get(path, "") != SOURCE_SHA256[path]:
			return "Founder bound source mismatch: " + path
	for path: Variant in hashes:
		var digest: Variant = hashes[path]
		if not path is String or String(path).is_absolute_path() or ".." in String(path).split("/") \
				or not digest is String or String(digest).length() != 64 or not String(digest).is_valid_hex_number(false):
			return "Founder binding unsafe source entry"
		# Web exports omit raw GLB/GDScript. The preparer verifies every source
		# before import; runtime independently verifies actual imported map bytes.
		if not OS.has_feature("web") and (not FileAccess.file_exists("res://" + path) \
				or FileAccess.get_sha256("res://" + path) != digest):
			return "Founder local source changed: " + path
	var trail: Variant = binding.get("trail")
	if not trail is Dictionary or trail.get("source") != LOCAL_TRAIL.trim_prefix("res://") \
			or trail.get("sha256") != TRAIL_SOURCE_SHA256:
		return "Founder binding trail mismatch"
	return ""


static func _import_policy_error(binding: Dictionary) -> String:
	var policy: Variant = binding.get("import_policy")
	if not policy is Dictionary or policy.get("path") != IMPORT_POLICY_PATH \
			or not _policy_equal(policy.get("normalized"), IMPORT_POLICY) or policy.get("sha256") != IMPORT_POLICY_SHA256:
		return "Founder binding import policy mismatch"
	# Exporter validates the same normalized policy before import and after
	# preparation. Raw .import/cache paths do not ship in the Web package.
	if OS.has_feature("web"):
		return ""
	var config := ConfigFile.new()
	if config.load("res://" + IMPORT_POLICY_PATH) != OK:
		return "Founder local import policy unavailable"
	var normalized := _normalize_import_config(config)
	if not _policy_equal(normalized, IMPORT_POLICY):
		return "Founder local import policy changed: " + _policy_difference(normalized, IMPORT_POLICY)
	return ""


static func _normalize_import_config(config: ConfigFile) -> Dictionary:
	var normalized: Dictionary = {}
	for section: String in config.get_sections():
		var values: Dictionary = {}
		for key: String in config.get_section_keys(section):
			# Only generated identity/cache destinations are immaterial. Every
			# effective importer/scene/animation/material setting stays bound.
			if (section == "remap" and key in ["uid", "path"]) \
					or (section == "deps" and key == "dest_files"):
				continue
			values[key] = config.get_value(section, key)
		normalized[section] = values
	# ConfigFile discards explicit null values. Recover only the known null
	# root-script setting; any non-null value stays present and fails policy.
	# Export preparation independently requires the exact raw import policy.
	if normalized.has("params") and not normalized.params.has("nodes/root_script"):
		normalized.params["nodes/root_script"] = null
	return normalized


static func _policy_difference(actual: Variant, expected: Variant, path: String = "policy") -> String:
	if _policy_equal(actual, expected):
		return ""
	if actual is Dictionary and expected is Dictionary:
		for key: Variant in expected:
			if not actual.has(key):
				return path + "/" + str(key) + " missing"
			if not _policy_equal(actual[key], expected[key]):
				return _policy_difference(actual[key], expected[key], path + "/" + str(key))
		for key: Variant in actual:
			if not expected.has(key):
				return path + "/" + str(key) + " unexpected=" + JSON.stringify(actual[key])
	return path + " expected=" + JSON.stringify(expected) + " (type%d)" % typeof(expected) \
		+ " actual=" + JSON.stringify(actual) + " (type%d)" % typeof(actual)


static func _policy_equal(actual: Variant, expected: Variant) -> bool:
	# JSON parses numbers as floats; ConfigFile preserves integer settings.
	# Compare numeric values exactly, retaining every other JSON type and key.
	var actual_numeric := actual is int or actual is float
	var expected_numeric := expected is int or expected is float
	if actual_numeric or expected_numeric:
		if not actual_numeric or not expected_numeric:
			return false
		if actual is int and expected is int:
			return actual == expected
		if actual is float and expected is float:
			return is_finite(actual) and is_finite(expected) and actual == expected
		var integer: int = actual if actual is int else expected
		var number: float = actual if actual is float else expected
		# Guard the conversion and avoid rounding a large int through double.
		return is_finite(number) and number >= -9223372036854775808.0 \
			and number < 9223372036854775808.0 and number == floor(number) and int(number) == integer
	if typeof(actual) != typeof(expected):
		return false
	if actual is Dictionary:
		if actual.size() != expected.size():
			return false
		for key: Variant in expected:
			if not key is String:
				return false
		for key: Variant in actual:
			if not key is String or not expected.has(key) or not _policy_equal(actual[key], expected[key]):
				return false
		return true
	if actual is Array:
		if actual.size() != expected.size():
			return false
		for index: int in actual.size():
			if not _policy_equal(actual[index], expected[index]):
				return false
		return true
	return actual == expected


static func _rgba_image(texture: Texture2D) -> Image:
	if texture == null:
		return null
	var image := texture.get_image()
	if image == null:
		return null
	image = image.duplicate()
	if image.is_compressed() and image.decompress() != OK:
		return null
	image.clear_mipmaps()
	image.convert(Image.FORMAT_RGBA8)
	return image


static func _bytes_hash(bytes: PackedByteArray) -> String:
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(bytes)
	return hash.finish().hex_encode()


static func _texture_hash(texture: Texture2D) -> String:
	var image := _rgba_image(texture)
	return _bytes_hash(image.get_data()) if image != null else ""


static func _scalp_mapping(mesh: Mesh) -> Dictionary:
	# Source uv_layout() places front at the chart seam and head height at v.
	# Check actual accepted POSITION/UV data; do not guess an atlas rectangle.
	var arrays := mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	if vertices.size() != uvs.size():
		return {"ok": false}
	var count := 0
	var located := true
	for index: int in vertices.size():
		var u := (uvs[index].x * ATLAS_SIZE - 8.0) / 624.0
		var v := ((1.0 - uvs[index].y) * ATLAS_SIZE - 8.0) / 1008.0
		if u < 0.0 or u > 1.0 or v < 0.915 or v > 0.98 or minf(u, 1.0 - u) >= 0.12:
			continue
		count += 1
		var point := vertices[index]
		located = located and absf(point.x) < 0.20 and point.y > 1.45 and point.y < 1.70 \
			and point.z < -0.35 and point.z > -0.60
	return {"ok": located and count >= 40, "sampled_vertices": count,
		"chart": [8, 8, 632, 1016], "front_u": "wrapped seam at0/1",
		"v_range": [0.915, 0.98], "scope": "Upper forward scalp only; no face geometry"}


static func _charcoal_mask(r: int, g: int, b: int) -> float:
	var high := maxi(r, maxi(g, b))
	var low := mini(r, mini(g, b))
	return clampf((112.0 - high) / 12.0, 0.0, 1.0) \
		* clampf((float(low) / maxi(high, 1) - 0.64) / 0.08, 0.0, 1.0)


static func _crescent_mask(x: int, uv_y: int) -> float:
	var u := (float(x) - 8.0) / 624.0
	var v := (float(uv_y) - 8.0) / 1008.0
	var width := minf(u, 1.0 - u) / 0.10
	if u < 0.0 or u > 1.0 or width > 1.0 or v < 0.915 or v > 0.98:
		return 0.0
	var curve := 0.928 + 0.043 * width * width
	var thickness := lerpf(0.006, 0.002, width)
	return 1.0 - smoothstep(thickness * 0.65, thickness, absf(v - curve))


static func _founder_texture(source: Texture2D) -> Dictionary:
	if not _pigment.is_empty() and _pigment.source == source:
		return _pigment
	var image := _rgba_image(source)
	if image == null or image.get_size() != Vector2i(ATLAS_SIZE, ATLAS_SIZE):
		return {}
	_prepare_color_tables()
	var bytes := image.get_data()
	var blue := BLUE.srgb_to_linear()
	var teal := TEAL.srgb_to_linear()
	var silver := SILVER.srgb_to_linear()
	var changed := 0
	var marked := 0
	for chart: Rect2i in PLUMAGE_CHARTS:
		for uv_y: int in range(chart.position.y, chart.end.y):
			for x: int in range(chart.position.x, chart.end.x):
				var offset := ((ATLAS_SIZE - 1 - uv_y) * ATLAS_SIZE + x) * 4
				var mask := _charcoal_mask(int(bytes[offset]), int(bytes[offset + 1]), int(bytes[offset + 2]))
				if mask <= 0.0:
					continue
				var luminance := _linear[bytes[offset]] * 0.2126 + _linear[bytes[offset + 1]] * 0.7152 + _linear[bytes[offset + 2]] * 0.0722
				# Existing feather highlights carry a restrained teal pigment; no
				# emissive, metallic or changing-hue shader is introduced.
				var hue := blue.lerp(teal, clampf((luminance - 0.006) / 0.04, 0.0, 0.28))
				var hue_luma := hue.r * 0.2126 + hue.g * 0.7152 + hue.b * 0.0722
				var mark := _crescent_mask(x, uv_y) if chart.position.x == 8 else 0.0
				for channel: int in 3:
					var pigment: float = luminance * float(hue[channel]) * (1.5 / hue_luma)
					pigment = lerpf(pigment, silver[channel] * clampf(0.80 + luminance * 4.0, 0.80, 1.05), mark)
					var value := lerpf(_linear[bytes[offset + channel]], pigment, mask)
					bytes[offset + channel] = _srgb[clampi(roundi(value * 4095.0), 0, 4095)]
				changed += 1
				marked += int(mark > 0.0)
	var colored := Image.create_from_data(ATLAS_SIZE, ATLAS_SIZE, false, Image.FORMAT_RGBA8, bytes)
	if colored.generate_mipmaps() != OK:
		return {}
	var texture := ImageTexture.create_from_image(colored)
	texture.resource_name = "FounderCandidatePigment"
	_pigment = {"source": source, "texture": texture, "changed_texels": changed,
		"marked_texels": marked, "rgba_sha256": _bytes_hash(bytes)}
	return _pigment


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


static func _cloth_texture(tail: bool) -> Texture2D:
	var key := "tail" if tail else "collar"
	if _cloth_textures.has(key):
		return _cloth_textures[key]
	var image := Image.create(512, 512, false, Image.FORMAT_RGB8)
	for y: int in 512:
		# Scarf recipe's longitudinal UV grows from collar0 to free end1.
		var band := tail and y >= 420 and y < 458
		for x: int in 512:
			image.set_pixel(x, y, (GOLD if band else ICE) * Apparel._knit_shade(x, y))
	image.generate_mipmaps()
	var texture := ImageTexture.create_from_image(image)
	texture.resource_name = "FounderCandidateScarf" + key.capitalize()
	_cloth_textures[key] = texture
	return texture


static func _load_trail_texture() -> Texture2D:
	if _trail_texture != null:
		return _trail_texture
	var path := PACKAGE_TRAIL if ResourceLoader.exists(PACKAGE_TRAIL) else LOCAL_TRAIL
	if OS.has_feature("web") and path != PACKAGE_TRAIL:
		return null
	if not OS.has_feature("web") and (not FileAccess.file_exists(path) or FileAccess.get_sha256(path) != TRAIL_SOURCE_SHA256):
		return null
	var texture: Texture2D
	if path == LOCAL_TRAIL and not OS.has_feature("web"):
		# art_src is deliberately .gdignored. Tests decode its exact source bytes
		# without importing or promoting a runtime asset.
		var source := Image.load_from_file(path)
		if source == null or source.generate_mipmaps() != OK:
			return null
		texture = ImageTexture.create_from_image(source)
	elif ResourceLoader.exists(path):
		texture = load(path) as Texture2D
	else:
		return null
	var image := _rgba_image(texture)
	if image == null or image.get_size() != Vector2i(256, 256) \
			or image.get_pixel(0, 0).a > 0.01 or not texture.get_image().has_mipmaps():
		return null
	_trail_texture = texture
	return texture
