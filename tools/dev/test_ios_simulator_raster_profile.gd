extends Node
## Isolated headless contracts. RenderingServer writes are captured; native
## pixels, touch delivery and cold-start performance require Simulator evidence.

const Profile = preload("res://tools/dev/ios_simulator_raster_profile.gd")

class SettingsProbe extends Node:
	signal setting_changed(key: String, value: Variant)
	var values := {"shadow_quality": "high", "msaa": "4x", "quality_preset": "high", "particle_quality": "high"}
	var writes: Array[Dictionary] = []
	func get_setting(_section: String, key: String) -> Variant:
		return values.get(key)
	func set_setting(section: String, key: String, value: Variant) -> void:
		values[key] = value
		writes.append({"section": section, "key": key, "value": value})
		setting_changed.emit(section + "/" + key, value)


class ProfileProbe extends "res://tools/dev/ios_simulator_raster_profile.gd":
	var context: Dictionary = {}
	var writes: Array[Dictionary] = []
	var activations: Array[Dictionary] = []
	func _runtime_context() -> Dictionary:
		return context
	func _write_raster(size: Vector2i, transform: Transform2D) -> void:
		writes.append({"size": size, "transform": transform})
	func _report_activation(evidence: Dictionary) -> void:
		activations.append(evidence)


var passed := 0
var failed := 0


func _ready() -> void:
	if DisplayServer.get_name() != "headless" or not String(ProjectSettings.get_setting(
			"application/config/custom_user_dir_name", "")).begins_with("waddle-simulator-raster-contract-"):
		push_error("Raster contracts require an isolated headless project/save")
		get_tree().quit(2)
		return
	_test_guards()
	_test_pixel_mapping()
	await _test_lifecycle()
	print("[ios-simulator-raster] %d passed, %d failed" % [passed, failed])
	get_tree().quit(1 if failed else 0)


func _context() -> Dictionary:
	return {"ios": true, "debug": true, "simulator": true, "custom_save": true,
		"save_name": Profile.SAVE_NAME, "provider": "revenuecat", "test_store": true,
		"profile": Profile.PROFILE, "scale": 0.25, "renderer": "gl_compatibility",
		"canvas_items": true, "expand": true, "embedded": false}


func _test_guards() -> void:
	_check(Profile._allows_profile(_context()), "complete quarter profile accepted")
	var half := _context()
	half["scale"] = 0.5
	_check(Profile._allows_profile(half), "explicit half profile accepted")
	for key: String in _context():
		var missing := _context()
		missing.erase(key)
		_check(not Profile._allows_profile(missing), "missing guard rejected: " + key)
		var wrong := _context()
		wrong[key] = not wrong[key] if wrong[key] is bool else "wrong"
		_check(not Profile._allows_profile(wrong), "invalid guard rejected: " + key)
	for value: float in [0.0, 0.3, 1.0, NAN, INF]:
		var context := _context()
		context["scale"] = value
		_check(not Profile._allows_profile(context), "unsupported scale rejected: " + str(value))


func _test_pixel_mapping() -> void:
	for backing: Vector2 in [Vector2(750, 1334), Vector2(1334, 750), Vector2(751, 1335)]:
		var logical := Vector2(800, 1422)
		var stretch := Transform2D().scaled(backing / logical)
		var global_canvas := Transform2D(0.15, Vector2(19, -7))
		for scale: float in [0.25, 0.5]:
			var spec := Profile._raster_spec(logical, stretch, global_canvas, scale)
			_check(spec["backing_size"] == Vector2i(backing), "backing reconstructed from logical/stretch")
			var target := Vector2i(roundi(backing.x * scale), roundi(backing.y * scale))
			_check(spec["target_size"] == target, "target uses rounded pixel dimensions")
			var effective := Vector2(target) / backing
			for point: Vector2 in [Vector2.ZERO, logical, logical * 0.5, Vector2(67, 901)]:
				var presented: Vector2 = (spec["canvas_transform"] * point) / effective
				var original: Vector2 = stretch * global_canvas * point
				_check(presented.distance_to(original) < 0.001, "presented/input coordinate preserved including translation")
			_check(spec == Profile._raster_spec(logical, stretch, global_canvas, scale), "repeat does not compound scale")
	_check(Profile._raster_spec(Vector2.ZERO, Transform2D(), Transform2D(), 0.25).is_empty(), "zero/minimized size skipped")
	_check(Profile._raster_spec(Vector2(INF, 1), Transform2D(), Transform2D(), 0.25).is_empty(), "invalid dimensions skipped")
	_check(Profile._raster_spec(Vector2.ONE, Transform2D(), Transform2D(), 0.25)["target_size"] == Vector2i.ONE,
		"positive viewport never rounds to zero")


func _test_lifecycle() -> void:
	var window := get_tree().root
	window.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	window.content_scale_size = Vector2i(800, 1422)
	window.size = Vector2i(750, 1334)
	var settings := SettingsProbe.new()
	settings.name = "SettingsManager"
	get_tree().root.add_child.call_deferred(settings)
	await get_tree().process_frame
	var rejected := ProfileProbe.new()
	rejected.context = _context()
	rejected.context["simulator"] = false
	add_child(rejected)
	_check(settings.writes.is_empty() and rejected.writes.is_empty(), "ineligible runtime changes neither settings nor raster")
	await get_tree().process_frame
	var profile := ProfileProbe.new()
	profile.context = _context()
	add_child(profile)
	_check(profile._active and RenderingServer.frame_pre_draw.is_connected(profile._apply), "eligible profile owns pre-draw callback")
	_check(profile.activations.size() == 1, "activation reported once after first valid raster write")
	var activation: Dictionary = profile.activations[0]
	_check(activation["profile"] == Profile.PROFILE and activation["scale"] == 0.25 \
		and activation["target_size"] == [profile.writes.back()["size"].x, profile.writes.back()["size"].y] \
		and activation["settings"] == {"display/shadow_quality": "off", "display/msaa": "off"},
		"activation reports actual target and applied standard settings")
	_check(settings.writes == [{"section": "display", "key": "shadow_quality", "value": "off"},
		{"section": "display", "key": "msaa", "value": "off"}], "only two standard settings forced through public API")
	_check(settings.values["quality_preset"] == "high" and settings.values["particle_quality"] == "high", "preset/particles unchanged")
	var logical := window.get_visible_rect()
	var stretch := window.get_stretch_transform()
	var original_size := window.size
	var original_scale_3d := window.scaling_3d_scale
	profile._apply()
	_check(window.get_visible_rect() == logical and window.get_stretch_transform() == stretch \
		and window.size == original_size and window.scaling_3d_scale == original_scale_3d, "profile does not mutate logical Window or 3D scale")
	var last: Dictionary = profile.writes.back()
	profile._apply()
	_check(profile.writes.back() == last, "consecutive frames preserve stable raster state")
	_check(settings.writes.size() == 2, "frames do not repeatedly save settings")
	window.size = Vector2i(1334, 750)
	profile._apply()
	_check(profile.writes.back()["size"] != last["size"], "resize recomputes backing dimensions")
	_check(profile.activations.size() == 1, "frames and resize do not spam activation logs")
	get_tree().paused = true
	profile.writes.clear()
	RenderingServer.frame_pre_draw.emit()
	_check(profile.process_mode == Node.PROCESS_MODE_ALWAYS and not profile.writes.is_empty(), "paused tree keeps raster profile applied")
	get_tree().paused = false
	settings.set_setting("display", "msaa", "4x")
	_check(settings.values["msaa"] == "off" and settings.writes.size() == 4, "profile reasserts only explicit MSAA override without recursion")
	settings.set_setting("display", "particle_quality", "medium")
	_check(settings.values["particle_quality"] == "medium", "unrelated user settings remain available")
	profile.context["test_store"] = false
	profile._apply()
	_check(not profile._active and not RenderingServer.frame_pre_draw.is_connected(profile._apply), "lost guard disconnects callback")
	var restored := Profile._raster_spec(window.get_visible_rect().size, window.get_stretch_transform(), window.global_canvas_transform, 1.0)
	_check(profile.writes.back()["size"] == restored["target_size"] and profile.writes.back()["transform"] == restored["canvas_transform"], "deactivation restores native target/transform")
	settings.set_setting("display", "msaa", "2x")
	_check(settings.values["msaa"] == "2x", "deactivated profile no longer forces settings")
	profile.free()
	settings.free()


func _check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		push_error("[ios-simulator-raster] FAIL " + label)
