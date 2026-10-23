extends Node
## Copied, isolated native iOS Debug candidate only. Never changes quality.

const PREFIX := "[native_ios_perf] "
const SAVE_NAME := "waddle-wars-revenuecat-native-local"
const WARMUP_FRAMES := 30
const SAMPLE_FRAMES := 120
const MAX_ROWS := 600
var _rows := 0
var _last_report_us := 0
var _last_draw_us := 0
var _warm := 0
var _samples: Array[float] = []
var _sample_start_us := 0
var _sample_start_wall_us := 0
var _sample_distance := 0.0
var _sample_quality := true
var _menu_seen := false
var _auto_started := false
var _last_state := ""
var _last_quality := ""
var _file: FileAccess
var _capture_queued := false


func _ready() -> void:
	if not OS.is_debug_build() or not OS.has_feature("ios") \
			or not bool(ProjectSettings.get_setting("application/config/use_custom_user_dir", false)) \
			or ProjectSettings.get_setting("application/config/custom_user_dir_name", "") != SAVE_NAME \
			or not bool(ProjectSettings.get_setting("commerce/revenuecat_test_mode", false)) \
			or not bool(ProjectSettings.get_setting("qa/native_ios_performance_observer", false)):
		queue_free()
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 10000
	_file = FileAccess.open("user://native-ios-performance.jsonl", FileAccess.WRITE)
	var start := OS.get_environment("WADDLE_QA_PROCESS_START_UNIX_US")
	_emit({"event": "boot", "process_start_us": int(start) if start.is_valid_int() else 0,
		"simulator": not OS.get_environment("SIMULATOR_UDID").is_empty(),
		"renderer": RenderingServer.get_current_rendering_method(),
		"driver": RenderingServer.get_current_rendering_driver_name(),
		"adapter": RenderingServer.get_video_adapter_name().left(80),
		"vendor": RenderingServer.get_video_adapter_vendor().left(40),
		"api": RenderingServer.get_video_adapter_api_version().left(80),
		"warmup_frames": WARMUP_FRAMES, "sample_frames": SAMPLE_FRAMES,
		"autorun_requested": OS.get_environment("WADDLE_QA_COLD_RUN") == "1"})
	RenderingServer.frame_post_draw.connect(_after_draw)
	if SceneRouter.has_signal("loading_recovery_started"):
		SceneRouter.loading_recovery_started.connect(_recovery)


func _exit_tree() -> void:
	if RenderingServer.frame_post_draw.is_connected(_after_draw):
		RenderingServer.frame_post_draw.disconnect(_after_draw)
	if _file != null:
		_file.close()


func _recovery() -> void:
	_emit({"event": "fault", "reason": "loading_recovery"})


func _process(_delta: float) -> void:
	var scene := get_tree().current_scene
	if scene != null and scene.scene_file_path == Game.SCENE_MAIN_MENU \
			and not SceneRouter.is_busy() and BootWarmup.is_finished() and not get_tree().paused:
		if not _menu_seen:
			_menu_seen = true
			_emit({"event": "menu_ready"})
		if not _auto_started and OS.get_environment("WADDLE_QA_COLD_RUN") == "1":
			_auto_started = true
			_emit({"event": "route", "basis": "Game.start_runner"})
			Game.start_runner()
	var now := Time.get_ticks_usec()
	var state := _state()
	var signature := JSON.stringify([state["scene"], state["paused"], state["cover"],
		state["recovery"], state["build"], state["running"], state["live"]])
	if signature != _last_state or now - _last_report_us >= 1000000:
		_last_state = signature
		_last_report_us = now
		state["event"] = "state"
		_emit(state)
		var quality := _quality()
		var quality_signature := JSON.stringify(quality)
		if quality_signature != _last_quality:
			_last_quality = quality_signature
			quality["event"] = "quality"
			_emit(quality)


func _state() -> Dictionary:
	var scene := get_tree().current_scene
	var runner := scene as RunnerGame
	var paused := get_tree().paused
	var cover := SceneRouter.is_busy() or SceneRouter.is_presenting()
	var recovery := SceneRouter.is_loading_recovery_active()
	var built := runner != null and runner.build_finished
	var running := runner != null and runner.running
	var distance := 0.0
	if runner != null and is_instance_valid(runner.player):
		distance = runner.player.distance
	return {"scene": "runner" if runner != null else "menu" if scene != null and scene.scene_file_path == Game.SCENE_MAIN_MENU else "other",
		"paused": paused, "cover": cover, "opaque_cover": scene != null and SceneRouter.has_opaque_loading_cover(scene),
		"recovery": recovery, "build": built, "running": running, "distance": snappedf(distance, 0.001),
		"live": running and built and not paused and not cover and not recovery and distance > 0.0}


func _quality() -> Dictionary:
	var window := get_tree().root
	var logical := window.get_visible_rect().size
	var backing := Vector2i((logical * window.get_stretch_transform().get_scale()).round())
	var actual := Vector2i.ZERO
	var rd := RenderingServer.get_rendering_device()
	if rd != null:
		var texture := RenderingServer.texture_get_rd_texture(window.get_texture().get_rid())
		if texture.is_valid():
			var format := rd.texture_get_format(texture)
			if format != null:
				actual = Vector2i(format.width, format.height)
	return {"window": [window.size.x, window.size.y], "backing": [backing.x, backing.y],
		"logical": [logical.x, logical.y], "target": [actual.x, actual.y],
		"scale_3d": window.scaling_3d_scale, "msaa_actual": int(window.msaa_3d),
		"quality": str(SettingsManager.get_setting("display", "quality_preset")),
		"shadow": str(SettingsManager.get_setting("display", "shadow_quality")),
		"msaa": str(SettingsManager.get_setting("display", "msaa")),
		"particles": str(SettingsManager.get_setting("display", "particle_quality"))}


func _quality_ok(q: Dictionary) -> bool:
	return q["scale_3d"] == 1.0 and q["quality"] == "high" and q["shadow"] == "high" \
		and q["msaa"] == "4x" and q["particles"] == "high" and q["msaa_actual"] == Viewport.MSAA_4X \
		and q["window"] == q["backing"] and q["target"] == q["backing"] and q["target"][0] > 0


func _after_draw() -> void:
	if _capture_queued:
		return # The optional final image readback is outside measured frame batches.
	var now := Time.get_ticks_usec()
	var state := _state()
	if not state["live"]:
		_last_draw_us = 0
		_warm = 0
		_samples.clear()
		return
	if _last_draw_us == 0:
		_last_draw_us = now
		return
	var interval := float(now - _last_draw_us) / 1000.0
	_last_draw_us = now
	if _warm < WARMUP_FRAMES:
		_warm += 1
		return
	if _samples.is_empty():
		_sample_start_us = now - roundi(interval * 1000.0)
		_sample_start_wall_us = _wall_us() - roundi(interval * 1000.0)
		_sample_distance = state["distance"]
		_sample_quality = true
	_sample_quality = _sample_quality and _quality_ok(_quality())
	_samples.append(interval)
	if _samples.size() >= SAMPLE_FRAMES:
		var sorted := _samples.duplicate()
		sorted.sort()
		var sum_ms := 0.0
		for sample: float in _samples:
			sum_ms += sample
		_emit({"event": "perf", "metric": "frame_post_draw_interval_ms", "n": _samples.size(),
			"warmup": _warm, "start_tick_us": _sample_start_us, "end_tick_us": now,
			"start_wall_us": _sample_start_wall_us, "sum_ms": snappedf(sum_ms, 0.001),
			"p50_ms": sorted[ceili(sorted.size() * 0.5) - 1],
			"p95_ms": sorted[ceili(sorted.size() * 0.95) - 1], "max_ms": sorted.back(),
			"distance_start": _sample_distance, "distance_end": state["distance"],
			"quality_ok": _sample_quality, "live_only": true})
		_samples.clear()
		if OS.get_environment("WADDLE_QA_CAPTURE_FRAME") == "1":
			_capture_queued = true
			_capture_final.call_deferred()


func _capture_final() -> void:
	await RenderingServer.frame_post_draw
	if not _state()["live"]:
		_emit({"event": "fault", "reason": "final_capture_not_live"})
		return
	var image := get_tree().root.get_texture().get_image()
	if image == null or image.is_empty():
		_emit({"event": "fault", "reason": "final_capture_empty"})
		return
	var result := image.save_png("user://native-ios-final.png")
	if result != OK:
		_emit({"event": "fault", "reason": "final_capture_write_failed"})
		return
	_emit({"event": "capture_saved", "pixels": [image.get_width(), image.get_height()],
		"after_measured_batch": true})


func _wall_us() -> int:
	return roundi(Time.get_unix_time_from_system() * 1000000.0)


func _emit(row: Dictionary) -> void:
	if _rows >= MAX_ROWS:
		return
	row["v"] = 1
	row["seq"] = _rows
	row["tick_us"] = Time.get_ticks_usec()
	row["wall_us"] = _wall_us()
	var line := PREFIX + JSON.stringify(row)
	if line.to_utf8_buffer().size() >= 900:
		line = PREFIX + JSON.stringify({"v": 1, "seq": _rows, "event": "fault", "reason": "oversize_record",
			"tick_us": Time.get_ticks_usec(), "wall_us": _wall_us()})
	_rows += 1
	print(line)
	if _file != null:
		_file.store_line(line)
		_file.flush()
