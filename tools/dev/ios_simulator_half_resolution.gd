extends Node
## Isolated iOS Simulator Debug accommodation: half-resolution 3D, native UI.

const PROFILE := "ios-simulator-half-resolution-3d"


func _ready() -> void:
	if not OS.has_feature("ios") or not OS.is_debug_build() \
			or OS.get_environment("SIMULATOR_UDID").is_empty() \
			or ProjectSettings.get_setting("application/config/custom_user_dir_name", "") \
				!= "waddle-wars-revenuecat-native-local" \
			or not bool(ProjectSettings.get_setting("commerce/revenuecat_test_mode", false)) \
			or ProjectSettings.get_setting("commerce/provider", "") != "revenuecat" \
			or ProjectSettings.get_setting("qa/ios_simulator_render_profile", "") != PROFILE:
		queue_free()
		return
	SettingsManager.setting_changed.connect(_on_setting_changed)
	_apply()


func _on_setting_changed(key: String, _value: Variant) -> void:
	if key.begins_with("display/"):
		_apply.call_deferred()


func _apply() -> void:
	var viewport := get_tree().root
	viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	viewport.scaling_3d_scale = 0.5
	var file := FileAccess.open("user://ios-simulator-render-profile.json", FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify({"profile": PROFILE, "scale_3d": viewport.scaling_3d_scale,
			"ui_scale_changed": false, "debug": true, "ios_simulator": true,
			"physical_device_graphics_or_performance_acceptance": false}))
