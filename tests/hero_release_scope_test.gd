extends Node
## Release exclusion contract: retained QA art never becomes a release backend,
## even if a caller accidentally sets the historical opt-in variable.

var _passes: int = 0
var _failures: int = 0


func _ready() -> void:
	for debug_build: bool in [false, true]:
		for editor: bool in [false, true]:
			for release_art_only: bool in [false, true]:
				var expected := (debug_build or editor) and not release_art_only
				_check(HeroPenguinRig.authored_qa_allowed_for_build(debug_build,
						editor, release_art_only) == expected,
						"build gate %s/%s/%s" % [debug_build, editor, release_art_only])
	var setting := "application/qa/release_runner_art_only"
	var prior_setting: Variant = ProjectSettings.get_setting(setting)
	var prior_opt_in := PenguinVisual.use_authored_backend_for_qa
	ProjectSettings.set_setting(setting, true)
	PenguinVisual.use_authored_backend_for_qa = true
	_check(not HeroPenguinRig.authored_qa_resources_allowed(), "release profile denies retained QA resources")
	_check(HeroPenguinRig._qa_resource(HeroPenguinRig.MATERIAL_TEMPLATE_PATH) == null,
			"release profile does not load excluded material")
	_check(HeroPenguinRig._qa_resource(HeroPenguinRig.RACER_LOD_SCENE_PATH) == null,
			"release profile does not load excluded LOD")
	var facade := PenguinVisual.new()
	_check(facade._instantiate_authored_backend() == null,
			"release facade cannot instantiate excluded scene despite opt-in")
	var look := CharacterLook.new()
	facade.setup_look(look)
	add_child(facade)
	_check(not facade.is_authored_backend_active(), "ordinary facade retains established renderer")
	facade.free()
	PenguinVisual.use_authored_backend_for_qa = prior_opt_in
	ProjectSettings.set_setting(setting, prior_setting)
	print("[hero_release_scope] DONE: %d passed, %d failed" % [_passes, _failures])
	get_tree().quit(1 if _failures > 0 else 0)


func _check(ok: bool, message: String) -> void:
	if ok:
		_passes += 1
	else:
		_failures += 1
		push_error("[hero_release_scope] " + message)
