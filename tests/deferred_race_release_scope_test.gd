extends Node
## Runner-first releases preserve race code/saves without activating deferred
## art, routing into race scenes, or awarding progress through denied calls.

class RouteProbe extends "res://scripts/utilities/scene_router.gd":
	var observed_destination: String = ""
	func _ready() -> void:
		super._ready()
		set_process(false)
	func _change_now(scene_path: String) -> void:
		observed_destination = scene_path


var _passes: int = 0
var _failures: int = 0
const GAME_FIELDS: PackedStringArray = [
	"mode", "course_id", "difficulty_id", "gp_round", "gp_points", "gp_times",
	"gp_cup_complete", "gp_cup_place", "last_race_results", "last_endless_result",
	"last_rewards", "daily_active", "daily_result", "setup_entry_step",
]


func _ready() -> void:
	for visible: bool in [false, true]:
		for debug_build: bool in [false, true]:
			for editor: bool in [false, true]:
				for release_art_only: bool in [false, true]:
					var expected := visible or ((debug_build or editor) and not release_art_only)
					_check(GameConfig.race_content_allowed_for_build(visible, debug_build,
							editor, release_art_only) == expected, "race release/debug policy matrix")
	var setting := "application/qa/force_release_content_scope"
	var prior_setting: Variant = ProjectSettings.get_setting(setting, null)
	var runner_setting := "application/qa/release_runner_art_only"
	var prior_runner_setting: Variant = ProjectSettings.get_setting(runner_setting, null)
	ProjectSettings.set_setting(setting, false)
	ProjectSettings.set_setting(runner_setting, true)
	_check(GameConfig.race_content_allowed() == (OS.is_debug_build() or OS.has_feature("editor")),
			"runner-art QA profile does not disable existing debug/editor race fixtures")
	ProjectSettings.set_setting(runner_setting, prior_runner_setting)
	ProjectSettings.set_setting(setting, true)
	_check(not GameConfig.RACE_VISIBLE_IN_MVP and not GameConfig.race_content_allowed(),
			"current release keeps deferred race unavailable")
	_test_denied_game_calls()
	_test_navigation()
	_test_lazy_resources()
	_test_preserved_ui_resources()
	ProjectSettings.set_setting(setting, prior_setting)
	print("[deferred_race_release_scope] DONE: %d passed, %d failed" % [_passes, _failures])
	get_tree().quit(1 if _failures > 0 else 0)


func _game_state() -> Dictionary:
	var state := {}
	for field: String in GAME_FIELDS:
		state[field] = Game.get(field)
	return state.duplicate(true)


func _test_denied_game_calls() -> void:
	var before := _game_state()
	var save_before := SaveManager.data.duplicate(true)
	var dirty_before: bool = SaveManager.get("_dirty")
	var calls: Array[Callable] = [
		func() -> void: Game.start_quick_race("glacier", "competitive"),
		func() -> void: Game.start_daily_challenge(),
		func() -> void: Game.start_grand_prix("competitive"),
		func() -> void: Game.start_endless(),
		func() -> void: Game.start_time_trial("glacier"),
		func() -> void: Game.start_tutorial(),
		func() -> void: Game.award_grand_prix_round([]),
		func() -> void: Game._settle_cup(),
		func() -> void: Game.finish_race([]),
		func() -> void: Game.finish_endless(100, 100.0, 50),
		func() -> void: Game.finish_time_trial(20.0, 50),
		func() -> void: Game.finish_tutorial(),
		func() -> void: Game.quit_race_to_setup(),
		func() -> void: Game._grant_race_rewards({"position": 1, "fish": 50}),
	]
	for index: int in calls.size():
		calls[index].call()
		_check(_game_state() == before, "denied race call %d preserves game context" % index)
		_check(SaveManager.data == save_before and SaveManager.get("_dirty") == dirty_before,
				"denied race call %d preserves save/progress" % index)
	_check(not Game.advance_grand_prix() and _game_state() == before,
			"denied cup advance preserves round/context")
	_check(not SceneRouter.is_busy(), "denied game calls never start scene navigation")
	# Preserve even failed fixture state; isolated tests still own their save.
	for field: String in GAME_FIELDS:
		Game.set(field, before[field])
	SaveManager.data = save_before
	SaveManager.set("_dirty", dirty_before)


func _test_navigation() -> void:
	for path: String in [Game.SCENE_RACE, Game.SCENE_MODE_SELECT, Game.SCENE_RESULTS]:
		var router := RouteProbe.new()
		add_child(router)
		router.go_to(path)
		_check(router.observed_destination == Game.SCENE_MAIN_MENU,
				"direct deferred route returns Home")
		router.free()
		var history_router := RouteProbe.new()
		add_child(history_router)
		var history: Array[Dictionary] = [{"path": path, "state": {"step": "course"}}]
		history_router.set("_menu_history", history)
		history_router.go_back()
		_check(history_router.observed_destination == Game.SCENE_MAIN_MENU,
				"history cannot resurrect deferred race route")
		_check((history_router.get("_pending_menu_history") as Array).is_empty()
				and (history_router.get("_navigation_state") as Dictionary).is_empty(),
				"denied history loses stale race page state")
		history_router.free()
	for path: String in [Game.SCENE_MAIN_MENU, Game.SCENE_RUNNER, Game.SCENE_SETTINGS,
			Game.SCENE_CUSTOMIZE, Game.SCENE_ACHIEVEMENTS]:
		_check(SceneRouter.release_scene_destination(path) == path,
				"ordinary released route remains available")


func _test_lazy_resources() -> void:
	var old_force := CourseGlacier.force_authored_art_for_tests
	CourseGlacier.force_authored_art_for_tests = true
	var course := CourseGlacier.new()
	course._begin_authored_art_preload()
	_check(course._authored_preload_paths.is_empty() and course._authored_loaded.is_empty()
			and not course._authored_art_active, "release cannot request deferred Glacier kit even with QA force")
	course.free()
	CourseGlacier.force_authored_art_for_tests = old_force
	_check(not ItemBox.preload_authored_visual(), "release cannot request deferred item cache")


func _test_preserved_ui_resources() -> void:
	var textures_before := ExpeditionMenuStyle._textures.duplicate()
	var sprites_before := RunnerHUDArt._sprites.duplicate()
	var cached := GradientTexture2D.new()
	for path: String in ExpeditionMenuStyle.QA_ONLY_MATERIAL_PATHS:
		ExpeditionMenuStyle._textures[path] = cached
		ExpeditionMenuStyle._textures["trim:%s" % path] = cached
		_check(not ExpeditionMenuStyle.material_path_allowed(path),
				"release denies preserved UI path before loading")
		_check(ExpeditionMenuStyle._material_texture(path) == null
				and ExpeditionMenuStyle._trimmed_material(path, Rect2()) == null,
				"release denies preserved UI path even after debug cache population")
	for key: String in ["missions", "settings", "runner_results", "race_setup", "race_results"]:
		for portrait: bool in [false, true]:
			var path := ExpeditionMenuStyle.background_path(key, portrait)
			_check(not ExpeditionMenuStyle.QA_ONLY_MATERIAL_PATHS.has(path),
					"obsolete/deferred background fallback always selects shipping art")
	for key: String in RunnerHUDArt.CELLS:
		RunnerHUDArt._sprites[key] = cached
		_check(RunnerHUDArt.sprite(key) == null, "release denies obsolete HUD atlas even if cached")
	_check(ExpeditionMenuStyle.material_path_allowed(ExpeditionMenuStyle.WARDROBE_ATLAS),
			"current wardrobe remains available")
	ExpeditionMenuStyle._textures = textures_before
	RunnerHUDArt._sprites = sprites_before


func _check(ok: bool, message: String) -> void:
	if ok:
		_passes += 1
	else:
		_failures += 1
		push_error("[deferred_race_release_scope] " + message)
