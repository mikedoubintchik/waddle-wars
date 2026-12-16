extends Node
## Actual reviewed resources and player actions. No capture, billing or live save.
const Candidate = preload("res://tools/qa/founder_candidate.gd")
const Apparel = preload("res://scripts/characters/penguin_apparel.gd")
var checks: Array[Dictionary] = []
var _before_save := ""

class RetryGame:
	extends RunnerGame
	func _ready() -> void: pass
	func _process(_delta: float) -> void: pass
	func _player_visual_config() -> Dictionary:
		return {"species": "emperor", "scarf": "scarf_red", "trail": "trail_aurora"}

class RetryTrack:
	extends RunnerTrack
	func reset(_seed: int, _density: float = -1.0, _daily_context: Dictionary = {}, _guided_opening: bool = false) -> void: pass

class RetryMissions:
	extends RunnerMissions
	func begin_run() -> void: pass


func _ready() -> void:
	if not bool(ProjectSettings.get_setting("application/config/use_custom_user_dir", false)) \
			or not String(ProjectSettings.get_setting("application/config/custom_user_dir_name", "")).begins_with("waddle-wars-founder-"):
		push_error("Founder fixture requires isolated waddle-wars-founder-* profile")
		get_tree().quit(2)
		return
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	checks.append({"passed": ok, "label": label})
	if not ok:
		push_error("[founder-candidate] " + label)


func _run() -> void:
	_before_save = JSON.stringify(SaveManager.data)
	var original_enabled: Variant = ProjectSettings.get_setting("qa/founder_candidate_enabled", null)
	var original_quality: Variant = SettingsManager.settings.display.particle_quality
	RunnerPlayer.autopilot = false
	_test_binding()
	var guarded := _player()
	var helper := Candidate.new()
	ProjectSettings.set_setting("qa/founder_candidate_enabled", false)
	_check(not helper.apply_to(guarded._visual, guarded._cosmetic_trail).ok,
		"candidate disabled outside explicit QA enablement")
	_check(not guarded._visual.has_meta(Candidate.META_KEY), "disabled candidate makes no partial changes")
	guarded.free()
	ProjectSettings.set_setting("qa/founder_candidate_enabled", true)
	_test_materials_and_isolation()
	_test_front_materials()
	_test_motion_and_gameplay()
	await _test_retry()
	for quality: String in ["high", "low"]:
		SettingsManager.settings.display.particle_quality = quality
		_test_trail_lifecycle(quality)
	SettingsManager.settings.display.particle_quality = original_quality
	ProjectSettings.set_setting("qa/founder_candidate_enabled", original_enabled)
	_check(JSON.stringify(SaveManager.data) == _before_save,
		"candidate rendering/actions/restoration never mutate saved equipment, ownership or wallet")
	_check(not CosmeticsDB.ITEMS.has("body_founder") and not CosmeticsDB.ITEMS.has("scarf_founder") \
		and not CosmeticsDB.ITEMS.has("trail_founder") and CommerceCatalog.product("founder_penguin").is_empty(),
		"candidate never activates ordinary or paid catalog entries")
	await get_tree().process_frame
	var passed := checks.filter(func(row: Dictionary) -> bool: return row.passed).size()
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("out="):
			var output := arg.trim_prefix("out=")
			DirAccess.make_dir_recursive_absolute(output)
			var file := FileAccess.open(output.path_join("founder-candidate.json"), FileAccess.WRITE)
			file.store_string(JSON.stringify({"passed": passed, "failed": checks.size() - passed,
				"total": checks.size(), "checks": checks,
				"limits": "Imported resources, instance isolation and real player/Retry semantics only. Final GPU pixels, owner motion approval and physical-phone evidence remain pending."}, "\t"))
	print("[founder-candidate] %d/%d passed" % [passed, checks.size()])
	get_tree().quit(0 if passed == checks.size() else 1)


func _test_binding() -> void:
	var binding: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Candidate.LOCAL_BINDING))
	_check(Candidate._binding_error(binding).is_empty(), "complete source binding matches actual local bytes")
	var malformed := binding.duplicate(true)
	malformed.production_ready = true
	_check(not Candidate._binding_error(malformed).is_empty(), "production-ready binding rejected")
	malformed = binding.duplicate(true)
	malformed.source_sha256["scripts/characters/reviewed_penguin_gait.gd"] = "0".repeat(64)
	_check(not Candidate._binding_error(malformed).is_empty(), "changed approved gait binding rejected")
	malformed = binding.duplicate(true)
	malformed.source_sha256["../outside"] = "0".repeat(64)
	_check(not Candidate._binding_error(malformed).is_empty(), "source path traversal rejected")
	malformed = binding.duplicate(true)
	malformed.recipe_ids.scarf = "scarf_rainbow"
	_check(not Candidate._binding_error(malformed).is_empty(), "different garment recipe rejected")
	malformed = binding.duplicate(true)
	malformed.trail.sha256 = "0".repeat(64)
	_check(not Candidate._binding_error(malformed).is_empty(), "different particle artwork rejected")
	malformed = binding.duplicate(true)
	malformed.erase("import_policy")
	_check(not Candidate._binding_error(malformed).is_empty(), "missing model import policy rejected")
	malformed = binding.duplicate(true)
	malformed.import_policy.normalized.params["nodes/root_scale"] = 2.0
	_check(not Candidate._binding_error(malformed).is_empty(), "different effective root scale rejected")
	malformed = binding.duplicate(true)
	malformed.import_policy.normalized.params["import_script/path"] = ""
	_check(not Candidate._binding_error(malformed).is_empty(), "missing model post-import script rejected")
	malformed = binding.duplicate(true)
	malformed.import_policy.normalized.params._subresources.nodes["PATH:AnimationPlayer"]["optimizer/enabled"] = true
	_check(not Candidate._binding_error(malformed).is_empty(), "changed approved animation optimizer policy rejected")
	malformed = binding.duplicate(true)
	malformed.import_policy.sha256 = "0".repeat(64)
	_check(not Candidate._binding_error(malformed).is_empty(), "different normalized import policy digest rejected")
	_check(Candidate._policy_equal(binding.import_policy.normalized, Candidate.IMPORT_POLICY),
		"JSON numeric representation matches exact nested ConfigFile policy")
	for invalid: Variant in [true, "30", 30.0000000001, INF, NAN]:
		malformed = binding.duplicate(true)
		malformed.import_policy.normalized.params["animation/fps"] = invalid
		_check(not Candidate._binding_error(malformed).is_empty(), "policy rejects non-equivalent fps " + str(invalid))
	malformed = binding.duplicate(true)
	malformed.import_policy.normalized.params["meshes/ensure_tangents"] = 1
	_check(not Candidate._binding_error(malformed).is_empty(), "policy rejects numeric replacement of boolean setting")
	malformed = binding.duplicate(true)
	malformed.import_policy.normalized.params["unknown/setting"] = false
	_check(not Candidate._binding_error(malformed).is_empty(), "policy rejects additional effective setting")
	malformed = binding.duplicate(true)
	malformed.import_policy.normalized.params.erase("animation/fps")
	_check(not Candidate._binding_error(malformed).is_empty(), "policy rejects missing effective setting")
	_check(not Candidate._policy_equal(9007199254740993, 9007199254740992.0),
		"numeric policy comparison never rounds distinct large integers into equality")
	var parsed_config := ConfigFile.new()
	for section: String in Candidate.IMPORT_POLICY:
		for key: String in Candidate.IMPORT_POLICY[section]:
			parsed_config.set_value(section, key, Candidate.IMPORT_POLICY[section][key])
	_check(not parsed_config.has_section_key("params", "nodes/root_script") \
		and Candidate._policy_equal(Candidate._normalize_import_config(parsed_config), Candidate.IMPORT_POLICY),
		"ConfigFile omitted null root-script normalizes to exact effective policy")
	parsed_config.set_value("params", "nodes/root_script", "res://changed-root.gd")
	_check(not Candidate._policy_equal(Candidate._normalize_import_config(parsed_config), Candidate.IMPORT_POLICY),
		"non-null root-script cannot be normalized away")


func _player(species: String = "emperor") -> RunnerPlayer:
	var player := RunnerPlayer.new()
	add_child(player)
	player.setup({"species": species, "scarf": "scarf_red", "trail": "trail_aurora"})
	player.set_input_enabled(false)
	# Production omits GPU effects with dummy renderer. Install exact same
	# emitter under its actual owner for lifecycle and resource assertions.
	if player._cosmetic_trail == null:
		player._cosmetic_trail = TrailEffect.create("trail_aurora")
		player.add_child(player._cosmetic_trail)
	return player


func _body(player: RunnerPlayer) -> MeshInstance3D:
	return player._visual._runner_backend.model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D


func _scarf(player: RunnerPlayer) -> Node3D:
	return player._visual._runner_backend.get_socket(&"neck_socket").get_node("scarf_red") as Node3D


func _test_materials_and_isolation() -> void:
	var first := _player()
	var ordinary := _player()
	var blue := _player("little_blue")
	var preview := _player()
	var body := _body(first)
	var original := body.get_active_material(0) as StandardMaterial3D
	var original_bytes := Candidate._rgba_image(original.albedo_texture).get_data()
	var blue_texture := (_body(blue).get_active_material(0) as StandardMaterial3D).albedo_texture
	var source_cloth: Array[Material] = []
	var source_meshes: Array[Mesh] = []
	for part: Node in _scarf(first).get_children():
		source_cloth.append((part as MeshInstance3D).material_override)
		source_meshes.append((part as MeshInstance3D).mesh)
	var original_trail_mesh := first._cosmetic_trail.draw_pass_1
	var original_trail_mat := (original_trail_mesh as QuadMesh).material as StandardMaterial3D
	var original_trail_texture := original_trail_mat.albedo_texture
	var source_process := first._cosmetic_trail.process_material
	var helper := Candidate.new()
	var applied := helper.apply_to(first._visual, first._cosmetic_trail)
	_check(bool(applied.ok), "real reviewed Emperor/scarf/Aurora accepts bound Founder recipe: " + String(applied.get("error", "")))
	if not applied.ok:
		first.free()
		ordinary.free()
		blue.free()
		preview.free()
		return
	var colored := body.get_active_material(0) as StandardMaterial3D
	_check(colored != original and body.mesh == _body(ordinary).mesh,
		"only material instance changes; shared imported body mesh stays exact")
	_check(original.albedo_texture.get_image().get_data() == (_body(ordinary).get_active_material(0) as StandardMaterial3D).albedo_texture.get_image().get_data() \
		and Candidate._rgba_image(original.albedo_texture).get_data() == original_bytes,
		"simultaneous ordinary Emperor and source atlas remain unchanged")
	_check((_body(blue).get_active_material(0) as StandardMaterial3D).albedo_texture == blue_texture,
		"simultaneous Little Blue retains its independent pigment")
	_check(colored.normal_texture == original.normal_texture and colored.roughness_texture == original.roughness_texture \
		and colored.metallic_texture == original.metallic_texture and colored.normal_scale == original.normal_scale \
		and colored.metallic_specular == original.metallic_specular,
		"original normal/MR resources, relief and specular preserved")
	var changed := Candidate._rgba_image(colored.albedo_texture)
	var source_image := Candidate._rgba_image(original.albedo_texture)
	for rect: Rect2i in [Rect2i(648, 520, 168, 240), Rect2i(832, 520, 168, 240)]:
		_check(source_image.get_region(rect).get_data() == changed.get_region(rect).get_data(),
			"entire foot atlas chart stays byte-exact " + str(rect))
	var protected_exact := true
	var protected_count := 0
	var changed_bytes := changed.get_data()
	for offset: int in range(0, original_bytes.size(), 4):
		if Candidate._charcoal_mask(original_bytes[offset], original_bytes[offset + 1], original_bytes[offset + 2]) > 0.0:
			continue
		protected_count += 1
		for channel: int in 4:
			protected_exact = protected_exact and original_bytes[offset + channel] == changed_bytes[offset + channel]
	_check(protected_count > 100000 and protected_exact, "every ivory/gold/orange/non-charcoal texel remains exact")
	_check(applied.changed_texels > 100000 and applied.marked_texels > 100 \
		and applied.marking.location.ok and not applied.marking.front_portrait_fidelity_proven,
		"blue pigment and verified scalp-only silver mask exist without front-face claim")
	_check(colored.albedo_texture.get_image().has_mipmaps(), "candidate pigment carries mipmaps")
	var index := 0
	for part: Node in _scarf(first).get_children():
		var mesh := part as MeshInstance3D
		var counterpart := _scarf(ordinary).get_child(index) as MeshInstance3D
		_check(mesh.mesh == source_meshes[index] and mesh.material_override != source_cloth[index] \
			and counterpart.material_override == source_cloth[index],
			String(part.name) + " geometry/ordinary shared material unchanged")
		index += 1
	var tail_material := (_scarf(first).get_node("ScarfTailLeft") as MeshInstance3D).material_override as StandardMaterial3D
	var tail_image := Candidate._rgba_image(tail_material.albedo_texture)
	var ice := tail_image.get_pixel(20, 250)
	var gold := tail_image.get_pixel(20, 440)
	_check(ice.b > ice.r and gold.r > gold.b, "same scarf UVs show pale-ice cloth and narrow gold end band")
	var draw := (first._cosmetic_trail.draw_pass_1 as QuadMesh).material as StandardMaterial3D
	_check(first._cosmetic_trail.draw_pass_1 != original_trail_mesh and draw != original_trail_mat \
		and original_trail_mat.albedo_texture == original_trail_texture and first._cosmetic_trail.process_material == source_process,
		"trail clones draw resources; source artwork and exact process material remain intact")
	var preview_helper := Candidate.new()
	var preview_state := preview_helper.apply_to(preview._visual, preview._cosmetic_trail)
	_check(preview_state.ok and preview_state.pigment_rgba_sha256 == applied.pigment_rgba_sha256 \
		and preview_state.trail_rgba_sha256 == applied.trail_rgba_sha256 \
		and preview_state.semantic_ids == applied.semantic_ids and preview_state.recipe_ids == applied.recipe_ids,
		"second runtime instance uses same candidate palette, gear and particle as player")
	_check((_body(preview).get_active_material(0) as StandardMaterial3D).albedo_texture == colored.albedo_texture \
		and _body(preview).get_active_material(0) != colored,
		"candidate instances share bounded texture, never writable material instance")
	var overlapping := Candidate.new()
	_check(not overlapping.apply_to(first._visual, first._cosmetic_trail).ok and helper.snapshot().active,
		"overlapping helper rejects decorated instance without disturbing first owner")
	helper.restore()
	_check(body.get_active_material(0) == original and first._cosmetic_trail.draw_pass_1 == original_trail_mesh \
		and not first._visual.has_meta(Candidate.META_KEY), "restore removes candidate and recovers exact original resources/metadata")
	helper.restore()
	_check(body.get_active_material(0) == original, "repeated restore remains harmless")
	var reapplied := helper.apply_to(first._visual, first._cosmetic_trail)
	_check(reapplied.ok and (body.get_active_material(0) as StandardMaterial3D).albedo_texture == colored.albedo_texture,
		"repeated application reuses source-bound pigment cache")
	preview_helper.restore()
	helper.restore()
	_check(Candidate._cloth_textures.size() == 2 and not Candidate._pigment.is_empty(), "bounded two-cloth/one-pigment candidate cache")
	first.free()
	ordinary.free()
	blue.free()
	preview.free()


func _test_front_materials() -> void:
	var founder := _player()
	var ordinary := _player()
	var visual := founder._visual
	var saved: Array[Dictionary] = []
	for raw: Node in visual._scale_root.find_children("*", "MeshInstance3D", true, false):
		var node := raw as MeshInstance3D
		saved.append({"node":node, "mesh":node.mesh, "material":node.material_override,
			"transform":node.transform,
			"protected":node in [visual._foot_l, visual._foot_r] or visual._face_anchor.is_ancestor_of(node)})
	var original_shader := (visual._body.material_override as ShaderMaterial).shader
	var original_code := original_shader.code
	var other_body := ordinary._visual._body.material_override
	var source_pose := visual.pose
	var helper := Candidate.new()
	var applied := helper.apply_to(visual, founder._cosmetic_trail)
	_check(applied.ok, "Founder front material fixture applies: " + String(applied.get("error", "")))
	if not applied.ok:
		founder.free()
		ordinary.free()
		return
	_check(visual.is_reviewed_runner_visible() and not visual._runner_front_fallback and visual.pose == source_pose,
		"front material preparation never selects procedural renderer or changes live pose")
	var geometry_exact := true
	var protected_exact := true
	var protected_count := 0
	for entry: Dictionary in saved:
		var node := entry.node as MeshInstance3D
		geometry_exact = geometry_exact and node.mesh == entry.mesh and node.transform == entry.transform
		if entry.protected:
			protected_count += 1
			protected_exact = protected_exact and node.material_override == entry.material
	_check(geometry_exact, "every procedural mesh and transform remains exact")
	_check(protected_count >= 8 and protected_exact, "existing eyes, brows, bill and feet keep exact source materials")
	var front_material := visual._body.material_override as ShaderMaterial
	_check(front_material.shader != original_shader and original_shader.code == original_code \
		and ordinary._visual._body.material_override == other_body \
		and (other_body as ShaderMaterial).shader == original_shader,
		"front palette uses isolated shader copy; simultaneous ordinary Emperor unchanged")
	_check(front_material.get_shader_parameter("founder_forehead") == 1.0 \
		and not applied.authored_front_fidelity and applied.front_fidelity == Candidate.FRONT_REPRESENTATION,
		"forehead mark explicitly restricted to body; no authored-face fidelity claim")
	var front_scarf := visual._neck_anchor.get_node("scarf_red")
	var normal_scarf := ordinary._visual._neck_anchor.get_node("scarf_red")
	for index: int in front_scarf.get_child_count():
		var part := front_scarf.get_child(index) as MeshInstance3D
		var normal := normal_scarf.get_child(index) as MeshInstance3D
		var cloth := part.material_override as StandardMaterial3D
		_check(part.mesh == normal.mesh and cloth != normal.material_override \
			and cloth.albedo_texture == Candidate._cloth_texture(String(part.name) != "ScarfCollar"),
			"front scarf retains existing fitted geometry and shared Founder palette: " + String(part.name))
	# Existing procedural tails switch meshes while moving. That must not look
	# like an external mutation or prevent restoration of their materials.
	visual._runner_front_fallback = true
	visual._apply_runner_visibility()
	visual.set_pose(PenguinVisual.Pose.RUN)
	visual.drive_motion(0.8, 0.0, 0.0, 0.0, true)
	visual.tick(0.12, 0.8)
	_check(helper.snapshot().active and not visual.is_reviewed_runner_visible(),
		"explicit procedural preview retains palette through existing scarf motion")
	helper.restore()
	var restored := true
	for entry: Dictionary in saved:
		restored = restored and (entry.node as MeshInstance3D).material_override == entry.material
	_check(restored and original_shader.code == original_code, "front teardown restores every exact material and leaves canonical shader untouched")
	founder.free()
	ordinary.free()


func _test_motion_and_gameplay() -> void:
	var founder := _player()
	var baseline := _player()
	var helper := Candidate.new()
	var result := helper.apply_to(founder._visual, founder._cosmetic_trail)
	_check(result.ok, "movement fixture applies candidate")
	if not result.ok:
		founder.free()
		baseline.free()
		return
	var shape := founder._shape.shape
	var shape_transform := founder._shape.transform
	for action: String in ["waddle", "left", "right", "jump", "slide"]:
		for player: RunnerPlayer in [founder, baseline]:
			player.set_input_enabled(true)
			match action:
				"left": player.move_lane(-1)
				"right": player.move_lane(1)
				"jump": player.jump()
				"slide": player.slide()
		var same := true
		for frame: int in 100:
			for player: RunnerPlayer in [founder, baseline]:
				player.tick(1.0 / 60.0, RunnerConfig.START_SPEED)
			var rig := founder._visual._runner_backend
			var other := baseline._visual._runner_backend
			rig.skeleton.force_update_all_bone_transforms()
			other.skeleton.force_update_all_bone_transforms()
			same = same and founder.transform.is_equal_approx(baseline.transform) \
				and founder.state == baseline.state and founder.speed == baseline.speed \
				and founder.distance == baseline.distance and founder.hits_left == baseline.hits_left \
				and is_equal_approx(rig.animation.speed_scale, other.animation.speed_scale)
			for bone: int in rig.skeleton.get_bone_count():
				same = same and rig.skeleton.get_bone_pose(bone).is_equal_approx(other.skeleton.get_bone_pose(bone))
		_check(same, action + " retains exact actual gameplay and approved per-bone motion")
		_check(helper.snapshot().active and founder._shape.shape == shape \
			and founder._shape.transform == baseline._shape.transform,
			action + " keeps candidate resources and matching authoritative collider")
	_check(founder._shape.transform == shape_transform, "completed action cycles restore original standing collider")
	helper.restore()
	founder.free()
	baseline.free()


func _test_trail_lifecycle(quality: String) -> void:
	var player := _player()
	var helper := Candidate.new()
	var state := helper.apply_to(player._visual, player._cosmetic_trail)
	_check(state.ok, quality + " trail applies")
	var trail := player._cosmetic_trail
	_check(not trail.emitting and trail.amount == (20 if quality == "low" else 30) \
		and trail.lifetime == TrailEffect.PARTICLE_LIFETIME, quality + " countdown preserves emitter budget/lifetime")
	player.tick(0.1, RunnerConfig.START_SPEED)
	_check(trail.emitting, quality + " actual player movement emits candidate trail")
	player.tick(0.1, 0.0)
	_check(not trail.emitting, quality + " stopped player stops candidate emission")
	player.set_input_enabled(true)
	player.jump()
	player.tick(0.1, RunnerConfig.START_SPEED)
	_check(trail.emitting and player.state == RunnerPlayer.State.JUMP, quality + " real jump retains normal trail behavior")
	player.kill()
	player.tick(0.1, RunnerConfig.START_SPEED)
	_check(not trail.emitting, quality + " death cannot retain candidate emission")
	helper.restore()
	player.free()
	_check(not helper.snapshot().active, quality + " teardown leaves no active candidate")


func _test_retry() -> void:
	# Real Retry legitimately starts Q1 guidance on an unused profile. Seed an
	# already-finished guide in this isolated fixture, assert the entire seeded
	# save remains exact, then restore the fixture's original in-memory value.
	var save_before := SaveManager.data.duplicate(true)
	SaveManager.data["runner_guidance"] = {"started": true, "step": 3, "skipped": false}
	var seeded_save := SaveManager.data.duplicate(true)
	var game := RetryGame.new()
	add_child(game)
	game.track = RetryTrack.new()
	game.add_child(game.track)
	game.missions = RetryMissions.new()
	game.chaser = RunnerChaser.new()
	game.add_child(game.chaser)
	game.player = _player()
	game.player.reparent(game)
	var helper := Candidate.new()
	_check(helper.apply_to(game.player._visual, game.player._cosmetic_trail).ok, "Retry fixture starts with actual candidate")
	var old_player: WeakRef = weakref(game.player)
	var old_trail: WeakRef = weakref(game.player._cosmetic_trail)
	var busy := SceneRouter._busy
	var presenting := SceneRouter._presenting
	SceneRouter._busy = false
	SceneRouter._presenting = false
	game.restart()
	SceneRouter._busy = busy
	SceneRouter._presenting = presenting
	_check(game.running and game.player != old_player.get_ref() and game.player.distance == 0.0,
		"production Retry creates fresh authoritative player")
	await get_tree().process_frame
	_check(old_player.get_ref() == null and old_trail.get_ref() == null, "Retry frees previous candidate player/emitter")
	_check(not helper.snapshot().active, "helper detects freed old owner")
	helper.restore()
	if game.player._cosmetic_trail == null:
		game.player._cosmetic_trail = TrailEffect.create("trail_aurora")
		game.player.add_child(game.player._cosmetic_trail)
	_check(helper.apply_to(game.player._visual, game.player._cosmetic_trail).ok,
		"host can reapply same isolated candidate after real Retry")
	_check(game.player._cosmetic_trail.get_parent() == game.player \
		and game.player.find_children("CosmeticTrail", "GPUParticles3D", false, false).size() == 1,
		"retried player owns exactly one candidate emitter")
	helper.restore()
	_check(SaveManager.data == seeded_save, "actual Retry with enrolled fixture never grants Founder or changes wallet/equipment" + _save_changes(seeded_save))
	# End the fixture without requesting production's living-run exit checkpoint.
	# That checkpoint legitimately persists its mission board; Retry above and
	# all candidate teardown must leave the complete isolated save unchanged.
	game.running = false
	game.queue_free()
	await get_tree().process_frame
	_check(SaveManager.data == seeded_save, "candidate Retry fixture teardown leaves complete save unchanged" + _save_changes(seeded_save))
	SaveManager.data = save_before


func _save_changes(before: Dictionary) -> String:
	if SaveManager.data == before:
		return ""
	var changed: Array[String] = []
	var keys := before.keys()
	for key: Variant in SaveManager.data:
		if not keys.has(key):
			keys.append(key)
	for key: Variant in keys:
		if not before.has(key) or not SaveManager.data.has(key) or before[key] != SaveManager.data[key]:
			changed.append(String(key) + ": " + JSON.stringify(before.get(key)) + " -> " + JSON.stringify(SaveManager.data.get(key)))
	return "; changed isolated fixture values: " + "; ".join(changed)
