extends Node
## Explicit Simulator Debug accommodation. Reduces the whole render target,
## including Canvas, while leaving Window layout and input transforms unchanged.

const PROFILE := "ios-simulator-software-raster"
const SAVE_NAME := "waddle-wars-revenuecat-native-local"

var _active := false
var _settings: Node
var _activation_reported := false


func _ready() -> void:
	if not _allows_profile(_runtime_context()):
		queue_free()
		return
	_settings = get_node_or_null("/root/SettingsManager")
	if _settings == null or not _settings.has_method("get_setting") \
			or not _settings.has_method("set_setting") or not _settings.has_signal("setting_changed"):
		queue_free()
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	_active = true
	_apply_standard_settings()
	_settings.connect("setting_changed", _on_setting_changed)
	RenderingServer.frame_pre_draw.connect(_apply)
	_apply()


func _exit_tree() -> void:
	_deactivate()


func _runtime_context() -> Dictionary:
	var window := get_tree().root
	return {
		"ios": OS.has_feature("ios"), "debug": OS.is_debug_build(),
		"simulator": not OS.get_environment("SIMULATOR_UDID").is_empty(),
		"custom_save": ProjectSettings.get_setting("application/config/use_custom_user_dir", false),
		"save_name": ProjectSettings.get_setting("application/config/custom_user_dir_name", ""),
		"provider": ProjectSettings.get_setting("commerce/provider", ""),
		"test_store": ProjectSettings.get_setting("commerce/revenuecat_test_mode", false),
		"profile": ProjectSettings.get_setting("qa/ios_simulator_render_profile", ""),
		"scale": ProjectSettings.get_setting("qa/ios_simulator_raster_scale", 0.0),
		"renderer": RenderingServer.get_current_rendering_method(),
		"canvas_items": window.content_scale_mode == Window.CONTENT_SCALE_MODE_CANVAS_ITEMS,
		"expand": window.content_scale_aspect == Window.CONTENT_SCALE_ASPECT_EXPAND,
		"embedded": window.is_embedded(),
	}


static func _allows_profile(context: Dictionary) -> bool:
	return context.get("ios") == true and context.get("debug") == true \
		and context.get("simulator") == true and context.get("custom_save") == true \
		and context.get("save_name") == SAVE_NAME and context.get("provider") == "revenuecat" \
		and context.get("test_store") == true and context.get("profile") == PROFILE \
		and context.get("scale") in [0.25, 0.5] \
		and context.get("renderer") == "gl_compatibility" \
		and context.get("canvas_items") == true and context.get("expand") == true \
		and context.get("embedded") == false


static func _raster_spec(logical_size: Vector2, stretch: Transform2D,
		global_canvas: Transform2D, requested_scale: float) -> Dictionary:
	var backing_float := logical_size * stretch.get_scale()
	if not backing_float.is_finite() or not stretch.is_finite() \
			or not global_canvas.is_finite() or backing_float.x <= 0.0 or backing_float.y <= 0.0 \
			or not is_finite(requested_scale) or requested_scale <= 0.0:
		return {}
	var backing := Vector2i(maxi(1, roundi(backing_float.x)), maxi(1, roundi(backing_float.y)))
	var target := Vector2i(maxi(1, roundi(backing.x * requested_scale)),
			maxi(1, roundi(backing.y * requested_scale)))
	# Use the rounded dimensions, not the nominal factor, so odd-size edges map
	# to exactly the same presented pixels after the screen blit.
	var effective_scale := Vector2(target) / Vector2(backing)
	return {"backing_size": backing, "target_size": target,
		"canvas_transform": Transform2D().scaled(effective_scale) * stretch * global_canvas}


func _apply() -> void:
	if not _active:
		return
	var context := _runtime_context()
	if not _allows_profile(context):
		_deactivate()
		return
	var window := get_tree().root
	var spec := _raster_spec(window.get_visible_rect().size, window.get_stretch_transform(),
			window.global_canvas_transform, float(context["scale"]))
	if not spec.is_empty():
		_write_raster(spec["target_size"], spec["canvas_transform"])
		if not _activation_reported:
			_activation_reported = true
			var backing: Vector2i = spec["backing_size"]
			var target: Vector2i = spec["target_size"]
			_report_activation({"profile": PROFILE, "scale": context["scale"],
				"backing_size": [backing.x, backing.y], "target_size": [target.x, target.y],
				"settings": {"display/shadow_quality": _settings.call("get_setting", "display", "shadow_quality"),
					"display/msaa": _settings.call("get_setting", "display", "msaa")}})


func _report_activation(evidence: Dictionary) -> void:
	print("[simulator_raster] activated " + JSON.stringify(evidence))


func _write_raster(size: Vector2i, transform: Transform2D) -> void:
	var rid := get_tree().root.get_viewport_rid()
	RenderingServer.viewport_set_size(rid, size.x, size.y)
	RenderingServer.viewport_set_global_canvas_transform(rid, transform)


func _apply_standard_settings() -> void:
	# Public settings API persists only in the already-validated isolated save.
	# Do not alter the quality preset, particles, shaders, or loading deadlines.
	for key: String in ["shadow_quality", "msaa"]:
		if _settings.call("get_setting", "display", key) != "off":
			_settings.call("set_setting", "display", key, "off")


func _on_setting_changed(key: String, value: Variant) -> void:
	if _active and key in ["display/shadow_quality", "display/msaa"] and value != "off":
		if _allows_profile(_runtime_context()):
			_apply_standard_settings()
		else:
			_deactivate()


func _deactivate() -> void:
	if not _active:
		return
	_active = false
	if RenderingServer.frame_pre_draw.is_connected(_apply):
		RenderingServer.frame_pre_draw.disconnect(_apply)
	if is_instance_valid(_settings) and _settings.is_connected("setting_changed", _on_setting_changed):
		_settings.disconnect("setting_changed", _on_setting_changed)
	var window := get_tree().root
	# A change to another Window mode already makes Window restore its own RS
	# state. Only reconstruct the native size for the supported nonembedded mode.
	if window.content_scale_mode != Window.CONTENT_SCALE_MODE_CANVAS_ITEMS \
			or window.content_scale_aspect != Window.CONTENT_SCALE_ASPECT_EXPAND or window.is_embedded():
		return
	var spec := _raster_spec(window.get_visible_rect().size, window.get_stretch_transform(),
			window.global_canvas_transform, 1.0)
	if not spec.is_empty():
		_write_raster(spec["target_size"], spec["canvas_transform"])
