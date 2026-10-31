extends "res://scripts/utilities/scene_router.gd"
## Explicit software-GL Simulator accommodation, never production performance
## acceptance. Covered Waddle Run retains production recovery, work signatures,
## drawing, real clock and 30s inactivity policy; only its total budget differs.
## Other routes retain the production total budget even in this copied candidate.

const SIMULATOR_LOADING_PROFILE := "ios-simulator-software-gl-300s"
const SIMULATOR_MAX_TOTAL_MSEC := 300000


func _note_loading_work(signature: String) -> void:
	if signature == _loading_work_signature or _loading_started_msec < 0:
		return
	super._note_loading_work(signature)
	if _active_scene_path == Game.SCENE_RUNNER and _simulator_budget_enabled():
		_loading_deadline_msec = mini(_loading_started_msec + SIMULATOR_MAX_TOTAL_MSEC,
			_now_msec() + WARMUP_TIMEOUT_MSEC)


func _simulator_budget_enabled() -> bool:
	return _allows_simulator_budget({
		"ios": OS.has_feature("ios"), "debug": OS.is_debug_build(),
		"simulator": not OS.get_environment("SIMULATOR_UDID").is_empty(),
		"custom_save": ProjectSettings.get_setting("application/config/use_custom_user_dir", false),
		"save_name": ProjectSettings.get_setting("application/config/custom_user_dir_name", ""),
		"test_store": ProjectSettings.get_setting("commerce/revenuecat_test_mode", false),
		"provider": ProjectSettings.get_setting("commerce/provider", ""),
		"render_profile": ProjectSettings.get_setting("qa/ios_simulator_render_profile", ""),
		"loading_profile": ProjectSettings.get_setting("qa/ios_simulator_loading_profile", ""),
	})


static func _allows_simulator_budget(context: Dictionary) -> bool:
	return context.get("ios") == true and context.get("debug") == true \
		and context.get("simulator") == true and context.get("custom_save") == true \
		and context.get("save_name") == "waddle-wars-revenuecat-native-local" \
		and context.get("test_store") == true and context.get("provider") == "revenuecat" \
		and context.get("render_profile") == "ios-simulator-half-resolution-3d" \
		and context.get("loading_profile") == SIMULATOR_LOADING_PROFILE
