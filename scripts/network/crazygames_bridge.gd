class_name CrazyGamesBridge
extends RefCounted
## Safe, idempotent CrazyGames SDK v3 lifecycle bridge.
##
## All calls no-op cleanly outside portal Web builds, in headless runs, and when
## `window.CrazyGames.SDK` is unavailable (e.g., adblockers or offline testing).

static var _loading_stopped: bool = false
static var _gameplay_active: bool = false
static var _recorded_events: Array[String] = []
static var _record_for_tests: bool = false


static func is_available() -> bool:
	return GameConfig.is_portal_build() and OS.has_feature("web") and not GameConfig.is_headless()


static func set_test_recording(enabled: bool) -> void:
	_record_for_tests = enabled
	_recorded_events.clear()
	_loading_stopped = false
	_gameplay_active = false


static func recorded_events() -> Array[String]:
	return _recorded_events.duplicate()


static func is_gameplay_active() -> bool:
	return _gameplay_active


static func loading_start() -> void:
	_dispatch_game_event("loadingStart")


static func loading_stop() -> void:
	if _loading_stopped:
		return
	_loading_stopped = true
	_dispatch_game_event("loadingStop")


static func gameplay_start() -> void:
	if _gameplay_active:
		return
	_gameplay_active = true
	_dispatch_game_event("gameplayStart")


static func gameplay_stop() -> void:
	if not _gameplay_active:
		return
	_gameplay_active = false
	_dispatch_game_event("gameplayStop")


static func happytime() -> void:
	_dispatch_game_event("happytime")


static func _dispatch_game_event(method_name: String) -> void:
	if not GameConfig.is_portal_build():
		return
	if _record_for_tests:
		_recorded_events.append(method_name)
	if not is_available():
		return
	var js := (
		"(function(){try{var g=window.CrazyGames&&window.CrazyGames.SDK&&window.CrazyGames.SDK.game;"
		+ "if(g&&typeof g[%s]==='function'){g[%s]();return true;}}catch(_e){}return false;})()"
	) % [JSON.stringify(method_name), JSON.stringify(method_name)]
	JavaScriptBridge.eval(js, true)
