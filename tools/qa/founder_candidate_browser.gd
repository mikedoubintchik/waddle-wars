extends Node
## Candidate-only host. Installed beside the existing offline/token QA bridge.
const Candidate = preload("res://tools/qa/founder_candidate.gd")
const Preview = preload("res://tools/qa/founder_candidate_preview.gd")
const SEQUENCE := [[0.0,"release"], [0.7,"jump"], [2.0,"slide"], [3.3,"left"],
	[4.0,"right"], [4.7,"pause"], [5.3,"resume"], [6.0,"death"], [7.8,"retry"], [10.0,"freeze"]]
var _enabled := false
var _status := "disabled"
var _error := ""
var _route := ""
var _camera_view := "game"
var _ticket := 0
var _bridge: Variant
var _candidate: Candidate
var _player: RunnerPlayer
var _original_look: CharacterLook
var _original_trail: TrailEffect
var _installed_trail: TrailEffect
var _preview: Preview
var _stage: Control
var _stage_children: Array = []
var _stage_updates: Dictionary = {}
var _read_callback: JavaScriptObject
var _command_callback: JavaScriptObject
var _apply_save_unchanged := false
var _apply_physics_unchanged := false
var _restored := true
var _sequence_started := -1
var _sequence_index := 0
var _events: Array = []
var _ready_draws := 0
var _draws := 0

static func gate_allowed(web: bool, opt_in: bool, token: String, query_ok: Variant,
		offline_ok: Variant, custom_profile: bool, identity: String, bridge_enabled: bool) -> bool:
	return web and opt_in and not token.is_empty() and exact_true(query_ok) and exact_true(offline_ok) \
		and custom_profile and identity.begins_with("waddle-chrome-reference-") and bridge_enabled

static func exact_true(value: Variant) -> bool:
	return (typeof(value) == TYPE_BOOL and value == true) or (typeof(value) == TYPE_INT and value == 1)

static func parse_route(value: String) -> Dictionary:
	var parts := value.split(":")
	if parts.size() != 2: return {}
	if parts[0] == "founder_front":
		return {"name":parts[0], "camera":"front", "fit_action":"waddle"} if parts[1] == "front" else {}
	if parts[0] == "founder_catch":
		return {"name":parts[0], "camera":"game", "fit_action":"waddle"} if parts[1] == "game" else {}
	if not parts[0] in ["founder_wardrobe", "founder_run", "founder_jump", "founder_slide", "founder_lean_left", "founder_lean_right"] \
			or not parts[1] in ["game", "rear", "quarter"]: return {}
	return {"name":parts[0], "camera":parts[1], "fit_action":"jump" if parts[0] == "founder_jump" else "slide" if parts[0] == "founder_slide" else "waddle"}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)
	if not OS.has_feature("web"): return
	_bridge = get_node_or_null("/root/ChromeReferenceQA")
	var token := String(ProjectSettings.get_setting("qa/route_token", ""))
	var query: Variant = JavaScriptBridge.eval("['localhost','127.0.0.1','[::1]'].includes(location.hostname) && new URLSearchParams(location.search).get('qa_token') === " + JSON.stringify(token), true)
	var offline: Variant = JavaScriptBridge.eval("!!window.__wwQAOffline && window.__wwQAOffline.mode === 'offline_visual_qa' && window.__wwQAOffline.remote_connections_allowed === false && !!window.__ww_auth && window.__ww_auth.signedIn === false && window.__wwQABuild?.founder_candidate?.gallery_eligible === false", true)
	_enabled = gate_allowed(true, ProjectSettings.get_setting("qa/founder_candidate_enabled", false) == true,
		token, query, offline, bool(ProjectSettings.get_setting("application/config/use_custom_user_dir", false)),
		String(ProjectSettings.get_setting("application/config/custom_user_dir_name", "")), _bridge != null and _bridge.get("_enabled") == true)
	if not _enabled: return
	_status = "idle"
	_read_callback = JavaScriptBridge.create_callback(_on_read)
	_command_callback = JavaScriptBridge.create_callback(_on_command)
	JavaScriptBridge.eval("""
	(() => {
	 let read, command;
	 window.__wwFounder = {
	   _reply:null, bind(r,c){read=r;command=c;},
	   read(){read();return {...this._reply,capture_utc:new Date().toISOString(),build:window.__wwQABuild,qa:window.__wwQA.read()};},
	   route(name,camera='game'){command(JSON.stringify({op:'route',name:name+':'+camera}));return this.read();},
	   action(name){command(JSON.stringify({op:name}));return this.read();},
	   sequence(){return this.action('sequence');}, stop(){return this.action('stop');}
	 };
	})();
	""", true)
	JavaScriptBridge.get_interface("__wwFounder").bind(_read_callback, _command_callback)
	RenderingServer.frame_post_draw.connect(_on_draw)
	set_process(true)

func _on_draw() -> void:
	_draws += 1

func _on_read(_args: Array) -> void:
	JavaScriptBridge.eval("window.__wwFounder._reply = " + JSON.stringify(snapshot()), true)

func _on_command(args: Array) -> void:
	if not _enabled or args.size() != 1 or not args[0] is String or String(args[0]).length() > 192: return
	var data: Variant = JSON.parse_string(args[0])
	if not data is Dictionary: return
	if data.get("op") == "route": request_route(String(data.get("name", "")))
	else: action(String(data.get("op", "")))

func request_route(value: String) -> bool:
	var parsed := parse_route(value)
	if not _enabled or parsed.is_empty() or _status == "routing": return false
	cleanup()
	_ticket += 1
	_route = parsed.name
	_camera_view = parsed.camera
	_error = ""
	_status = "routing"
	_stage_route.call_deferred(parsed, _ticket)
	return true

func _stage_route(parsed: Dictionary, ticket: int) -> void:
	var fit := "fit_emperor_bare_waddle_" + ("game" if parsed.camera == "front" else String(parsed.camera))
	if not _bridge.request_route(fit):
		fail("Reference fit route rejected")
		return
	var deadline := Time.get_ticks_msec() + 90000
	while _bridge.get("_status") != "ready":
		if ticket != _ticket: return
		if _bridge.get("_status") == "error" or Time.get_ticks_msec() > deadline:
			fail("Reference fit stage failed: " + String(_bridge.get("_error")))
			return
		await get_tree().process_frame
	if _status == "error" or ticket != _ticket: return
	var game := get_tree().current_scene as RunnerGame
	if game == null or not _bind_player(game.player): return
	# The ordinary fit verifier must finish against its untouched bare fixture.
	# Then apply the candidate before sampling real player motion, never a pose swap.
	get_tree().paused = false
	if parsed.name == "founder_catch":
		# Use the real death/catch clock and camera. Reviewed Emperor remains
		# rear-facing; this is not the separate procedural-front inspection.
		_bridge._restore_fit_camera()
		game.player.kill()
		while game._catch_elapsed < 1.8 and not game._world_covered:
			if ticket != _ticket or _status == "error": return
			if Time.get_ticks_msec() > deadline:
				fail("Actual Founder catch sample timed out")
				return
			await get_tree().process_frame
		get_tree().paused = true
		_installed_trail.emitting = false
		if not catch_is_reviewed(game):
			fail("Founder catch lost actual reviewed rear-facing presentation")
			return
		_status = "ready"
		_ready_draws = _draws
		return
	if parsed.name == "founder_jump": game.player.jump()
	elif parsed.name == "founder_slide": game.player.slide()
	elif parsed.name in ["founder_lean_left", "founder_lean_right"]:
		game.player.move_lane(-1 if parsed.name == "founder_lean_left" else 1)
	var duration := RunnerConfig.JUMP_SPEED / RunnerConfig.GRAVITY if parsed.name == "founder_jump" else 0.16 if parsed.name == "founder_slide" else 0.10 if String(parsed.name).begins_with("founder_lean") else 0.25
	var sample_end := game.elapsed + duration
	while game.elapsed < sample_end and not game._dead:
		if ticket != _ticket or _status == "error": return
		if Time.get_ticks_msec() > deadline:
			fail("Actual Founder motion sample timed out")
			return
		await get_tree().process_frame
	get_tree().paused = true
	if game._dead:
		fail("Natural collision interrupted Founder sample")
		return
	if (parsed.name == "founder_jump" and game.player.state != RunnerPlayer.State.JUMP) or (parsed.name == "founder_slide" and game.player.state != RunnerPlayer.State.SLIDE):
		fail("Requested actual Founder action unavailable")
		return
	_bridge._restore_fit_camera()
	_bridge._apply_fit_camera(game, "game" if parsed.camera == "front" else parsed.camera)
	if parsed.name in ["founder_wardrobe", "founder_front"]:
		var reference := _reference(game)
		_restore_player()
		if not _bridge.request_route("customize"):
			fail("Active wardrobe route rejected")
			return
		while _bridge.get("_status") != "ready":
			if ticket != _ticket: return
			if _bridge.get("_status") == "error" or Time.get_ticks_msec() > deadline:
				fail("Active wardrobe failed")
				return
			await get_tree().process_frame
		_stage = get_tree().current_scene.get("_outfit_stage") as Control
		if _stage == null:
			fail("Active wardrobe_outfit_preview not found")
			return
		_mount_preview(reference)
		if _status == "error": return
	_status = "ready"
	_ready_draws = _draws

func _process(_delta: float) -> void:
	if not _enabled: return
	if not _route.is_empty() and _status in ["routing", "ready", "running", "paused"]:
		var game := get_tree().current_scene as RunnerGame
		if _status != "routing" and game != null and game.player != null and game.player._visual != null \
				and not (_route in ["founder_wardrobe", "founder_front"] and _bridge.get("_route") == "customize"):
			if not _bind_player(game.player): return
			if get_tree().paused or game._dead or not game.running:
				if is_instance_valid(_installed_trail): _installed_trail.emitting = false
		elif _status != "routing" and is_instance_valid(_player):
			_restore_player()
		if _status != "routing" and _bridge.get("_route") != ("customize" if _route in ["founder_wardrobe", "founder_front"] else _expected_fit()):
			cleanup()
			_status = "stopped"
	if _sequence_started >= 0:
		var elapsed := (Time.get_ticks_msec() - _sequence_started) / 1000.0
		if _sequence_index < SEQUENCE.size() and elapsed >= float(SEQUENCE[_sequence_index][0]):
			var op := String(SEQUENCE[_sequence_index][1])
			_sequence_index += 1
			if not action(op):
				fail("Motion sequence could not perform " + op)
				return
		if _sequence_index >= SEQUENCE.size(): _sequence_started = -1

func _expected_fit() -> String:
	return "fit_emperor_bare_waddle_" + ("game" if _camera_view == "front" else _camera_view)

func _bind_player(player: RunnerPlayer) -> bool:
	if player == _player and _candidate != null: return true
	_restore_player()
	if player == null or player._visual == null: return false
	var save_before := SaveManager.data.duplicate(true)
	var physics_before := _physics(player)
	_player = player
	_original_look = player._visual._look.duplicate(true)
	_original_trail = player._cosmetic_trail
	player._visual.setup_runner_look(Preview.candidate_look())
	_installed_trail = TrailEffect.create("trail_aurora")
	player.add_child(_installed_trail)
	player._cosmetic_trail = _installed_trail
	if is_instance_valid(_original_trail):
		_original_trail.emitting = false
		_original_trail.visible = false
	_candidate = Candidate.new()
	var result: Dictionary = _candidate.apply_to(player._visual, _installed_trail)
	_apply_save_unchanged = SaveManager.data == save_before
	_apply_physics_unchanged = _physics(player) == physics_before
	_restored = false
	if not result.get("ok", false) or not _apply_save_unchanged or not _apply_physics_unchanged:
		fail(String(result.get("error", "Candidate altered protected state")))
		return false
	return true

func _physics(player: RunnerPlayer) -> Dictionary:
	return {"transform":player.transform, "lane":player.lane, "state":player.state,
		"hits":player.hits_left, "capsule_radius":player._capsule.radius, "capsule_height":player._capsule.height,
		"area_mask":player._area.collision_mask, "distance":player.distance}

func _restore_player() -> void:
	if _candidate != null: _candidate.restore()
	_candidate = null
	if is_instance_valid(_installed_trail):
		_installed_trail.emitting = false
		_installed_trail.queue_free()
	if is_instance_valid(_player):
		_player._cosmetic_trail = _original_trail if is_instance_valid(_original_trail) else null
		if is_instance_valid(_original_trail): _original_trail.visible = true
		if _original_look != null and is_instance_valid(_player._visual):
			_player._visual.setup_runner_look(_original_look)
	_player = null
	_original_look = null
	_original_trail = null
	_installed_trail = null
	_restored = true

func _reference(game: RunnerGame) -> Dictionary:
	var transform := game.camera.global_transform
	transform.origin -= game.player.global_position
	var result := {"camera_transform":transform, "fov":game.camera.fov, "keep_aspect":game.camera.keep_aspect,
		"camera_view":_camera_view, "environment":game._world_env.environment.duplicate(true),
		"motion":Preview.capture_motion(game.player._visual)}
	# Preserve the real player's lean/rotation while relocating only its origin.
	var player_frame := game.player.global_transform
	player_frame.origin = Vector3.ZERO
	result.motion.visual_transform = player_frame * game.player._visual.transform
	for key: String in ["sun", "fill"]:
		var light: DirectionalLight3D = game.get("_" + key)
		if light != null:
			result[key] = {"transform":light.global_transform, "color":light.light_color,
				"energy":light.light_energy, "shadow":light.shadow_enabled}
	if _camera_view == "front":
		var front_camera := Transform3D(Basis.IDENTITY, Vector3(0.0, 0.70, -2.5))
		result.camera_transform = front_camera.looking_at(Vector3(0.0, 0.55, 0.0))
		result.fov = 34.0
		result.representation = Candidate.FRONT_REPRESENTATION
	return result

static func catch_is_reviewed(game: RunnerGame) -> bool:
	return game != null and game.player != null and game.player._visual != null \
		and game._dead and game.player.state == RunnerPlayer.State.DEAD \
		and game.player._visual.is_reviewed_runner_visible() \
		and not game.player._visual._runner_front_fallback \
		and is_zero_approx(game.player._visual.rotation.y) \
		and game.player._visual.pose == PenguinVisual.Pose.SLIDE \
		and game._catch_elapsed >= 1.8 and not game._world_covered

func _mount_preview(reference: Dictionary) -> void:
	_suspend_stage_updates()
	for child: Node in _stage.get_children():
		if child is CanvasItem:
			_stage_children.append({"node":weakref(child), "visible":child.visible,
				"emitting":child.emitting if child is CPUParticles2D else false})
			child.hide()
			if child is CPUParticles2D: child.emitting = false
	_preview = Preview.new()
	_stage.add_child(_preview)
	if not _preview.setup(reference): fail(_preview.error)

func _suspend_stage_updates() -> void:
	_stage_updates = {"stage":weakref(_stage), "processing":_stage.is_processing(),
		"physics_processing":_stage.is_physics_processing(), "connections":[]}
	_stage.set_process(false)
	_stage.set_physics_process(false)
	var library: Variant = _stage.get("library")
	if not library is Node or not library.has_signal("preview_changed"): return
	_stage_updates["library"] = weakref(library)
	_stage_updates["library_processing"] = library.is_processing()
	library.set_process(false)
	for connection: Dictionary in library.get_signal_connection_list("preview_changed"):
		var callback: Callable = connection.callable
		if callback.get_object() != _stage: continue
		_stage_updates.connections.append({"callable":callback, "flags":connection.flags})
		library.disconnect("preview_changed", callback)

func _restore_stage_updates() -> void:
	if _stage_updates.is_empty(): return
	var library: Node = _stage_updates.library.get_ref() if _stage_updates.has("library") else null
	if is_instance_valid(library):
		for connection: Dictionary in _stage_updates.connections:
			var callback: Callable = connection.callable
			if callback.is_valid() and not library.is_connected("preview_changed", callback):
				library.connect("preview_changed", callback, int(connection.flags))
		library.set_process(bool(_stage_updates.library_processing))
	var stage: Node = _stage_updates.stage.get_ref()
	if is_instance_valid(stage):
		stage.set_process(bool(_stage_updates.processing))
		stage.set_physics_process(bool(_stage_updates.physics_processing))
	_stage_updates.clear()

func action(op: String) -> bool:
	if not _enabled: return false
	if op == "stop":
		cleanup()
		_ticket += 1
		if _bridge != null:
			_bridge._restore_outfit_fixture()
			_bridge._restore_guidance_fixture()
		_status = "stopped"
		return true
	if op == "sequence":
		if _status != "ready" or _route != "founder_run" or _sequence_started >= 0: return false
		_sequence_started = Time.get_ticks_msec()
		_sequence_index = 0
		_events.clear()
		return true
	var game := get_tree().current_scene as RunnerGame
	if game == null or _candidate == null or not _status in ["ready", "running", "paused"]: return false
	match op:
		"release", "resume":
			if game._pause_layer != null: game._close_pause()
			_bridge._restore_fit_camera()
			get_tree().paused = false
			_status = "running"
		"freeze":
			get_tree().paused = true
			_installed_trail.emitting = false
			_status = "ready"
			_ready_draws = _draws
		"pause":
			if get_tree().paused or game._dead: return false
			game._toggle_pause()
			_installed_trail.emitting = false
			_status = "paused"
		"jump", "slide", "left", "right":
			if get_tree().paused or not game.running or game._dead: return false
			if op == "jump": game.player.jump()
			elif op == "slide": game.player.slide()
			else: game.player.move_lane(-1 if op == "left" else 1)
		"death":
			if get_tree().paused or game._dead: return false
			game.player.kill()
		"retry":
			if game._pause_layer != null: game._close_pause()
			get_tree().paused = false
			_restore_player()
			game.restart()
			if not _bind_player(game.player): return false
			_status = "running"
		_: return false
	_events.append({"op":op, "time_msec":Time.get_ticks_msec(), "player_id":game.player.get_instance_id(),
		"dead":game._dead, "paused":get_tree().paused, "state":game.player.state})
	return true

func cleanup() -> void:
	_sequence_started = -1
	_restore_player()
	if is_instance_valid(_preview):
		_preview.teardown()
		_preview.queue_free()
	_preview = null
	for entry: Dictionary in _stage_children:
		var child: Node = entry.node.get_ref()
		if is_instance_valid(child):
			child.visible = entry.visible
			if child is CPUParticles2D: child.emitting = entry.emitting
	_stage_children.clear()
	_restore_stage_updates()
	_stage = null

func fail(message: String) -> void:
	cleanup()
	if get_tree().current_scene is RunnerGame: get_tree().paused = true
	_error = message
	_status = "error"
	if _bridge != null: _bridge._restore_outfit_fixture()

func snapshot() -> Dictionary:
	return {"schema":1, "status":_status, "error":_error, "route":_route, "camera":_camera_view,
		"settled_frames":maxi(0, _draws - _ready_draws), "enabled":_enabled,
		"candidate":_candidate.snapshot() if _candidate != null else {},
		"wardrobe":_preview.snapshot() if is_instance_valid(_preview) else {},
		"apply_save_unchanged":_apply_save_unchanged, "apply_physics_unchanged":_apply_physics_unchanged,
		"restored":_restored, "sequence_running":_sequence_started >= 0, "events":_events.duplicate(true),
		"gallery_eligible":false, "front_catch_fidelity":"Existing procedural front / actual reviewed rear catch; visual approval pending",
		"front_representation":Candidate.FRONT_REPRESENTATION, "authored_front_fidelity":false, "human_motion_approval":false,
		"physical_phone_evidence":false, "save_scope":"Presentation apply is read-only; ordinary isolated runner lifecycle may save gameplay progress"}

func _exit_tree() -> void:
	cleanup()
