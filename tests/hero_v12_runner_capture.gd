extends Node
## Real runner/camera/collision route, not a benchmark or fixed-clock replay.

var _game: RunnerGame
var _output: String
var _duration := 2.5
var _started := false
var _deadline := 0
var _play := false


func _ready() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg == "mode=play":
			_play = true
		elif arg.begins_with("output="):
			_output = arg.trim_prefix("output=")
		elif arg.begins_with("seconds="):
			_duration = float(arg.trim_prefix("seconds="))
	if GameConfig.is_headless() or (not _play and (_output.is_empty() or _duration < 0.5 or _duration > 6.0)):
		push_error("Runner candidate capture requires a window and 0.5..6 seconds")
		get_tree().quit(2)
		return
	DisplayServer.window_set_size(Vector2i(540, 960))
	DisplayServer.window_set_title("Waddle Wars — QA penguin (unapproved geometry review)")
	Engine.max_fps = 60
	RunnerPlayer.autopilot = not _play
	_game = (load(Game.SCENE_RUNNER) as PackedScene).instantiate() as RunnerGame
	_game.generation_seed = 20260907
	add_child(_game)
	_deadline = Time.get_ticks_msec() + 90_000


func _process(_delta: float) -> void:
	if _play:
		return
	if Time.get_ticks_msec() > _deadline:
		push_error("Runner candidate capture timed out")
		get_tree().quit(2)
		return
	if not _started and _game != null and _game.running:
		_started = true
		_capture()


func _capture() -> void:
	var rig := _game.player.find_child("AuthoredHeroPenguin", true, false) as HeroPenguinRig
	if rig == null or not rig.has_method("qa_material_report"):
		push_error("Actual runner did not select the QA candidate backend")
		get_tree().quit(2)
		return
	var report: Dictionary = rig.call("qa_material_report")
	var start := _game.elapsed
	var samples: Array[Dictionary] = []
	var next_sample := 0.0
	DirAccess.make_dir_recursive_absolute(_output)
	while _game.elapsed - start < _duration and _game.running:
		await get_tree().process_frame
		if _game.elapsed - start < next_sample:
			continue
		await RenderingServer.frame_post_draw
		var filename := "runner_%04d.png" % samples.size()
		var image := get_viewport().get_texture().get_image()
		if image == null or image.save_png(_output.path_join(filename)) != OK:
			push_error("Could not save real runner candidate frame")
			get_tree().quit(2)
			return
		var row: Dictionary = rig.call("qa_motion_snapshot")
		row.merge({"file": filename, "elapsed": _game.elapsed - start,
			"distance": _game.player.distance, "state": int(_game.player.state),
			"camera_transform": str(_game.camera.global_transform), "camera_fov": _game.camera.fov,
			"collider_radius": _game.player._capsule.radius, "collider_height": _game.player._capsule.height})
		samples.append(row)
		next_sample = _game.elapsed - start + 0.12
	report.merge({"clock": "real_runner_process_with_existing_autopilot", "samples": samples,
		"normal_runner_camera": true, "gameplay_code_changed": false,
		"collision_code_changed": false, "performance_measured": false,
		"duration_elapsed": _game.elapsed - start})
	report["passed"] = report.passed and samples.size() >= 5 and _game.running
	var file := FileAccess.open(_output.path_join("candidate_runner_review.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify(report, "\t"))
	print("[v12-runner] ", "PASS" if report.passed else "FAIL", " screenshots=", samples.size())
	# Let this coroutine release rig/material references before deferred scene
	# teardown, then allow queued frees to complete before shutting down Godot.
	call_deferred("_finish_capture", 0 if report.passed else 1)


func _finish_capture(code: int) -> void:
	set_process(false)
	_game.queue_free()
	_game = null
	for frame: int in 4:
		await get_tree().process_frame
	get_tree().quit(code)
