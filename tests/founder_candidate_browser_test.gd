extends Node
## Run only in the coordinator's isolated native QA profile. No captures.
const Host = preload("res://tools/qa/founder_candidate_browser.gd")
const Preview = preload("res://tools/qa/founder_candidate_preview.gd")
const Candidate = preload("res://tools/qa/founder_candidate.gd")
const Wardrobe = preload("res://scripts/ui/wardrobe_outfit_preview.gd")
class CatchFixture:
	extends RunnerGame
	func _ready() -> void: pass
	func _process(_delta: float) -> void: pass

class FrozenLibrary:
	extends "res://scripts/ui/wardrobe_outfit_library.gd"
	func _ready() -> void: pass
	func _process(_delta: float) -> void: pass
var passed := 0
var failed := 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var host := Host.new()
	add_child(host)
	_check(not host._enabled and host.snapshot().status == "disabled", "native host cannot activate browser controls")
	_check(not host.request_route("founder_run:rear"), "disabled host rejects routes")
	_check(not host.action("retry"), "disabled host rejects lifecycle changes")
	var good := [true, true, "token", true, true, true, "waddle-chrome-reference-fixture", true]
	_check(_gate(good), "complete isolated gate allowed")
	for i: int in good.size():
		var changed := good.duplicate()
		changed[i] = "" if i == 2 or i == 6 else false
		_check(not _gate(changed), "each missing gate rejects: %d" % i)
	for invalid: Variant in [false, 0, 2, -1, 1.0, "true", "1", null, {}, []]:
		_check(not Host.exact_true(invalid), "strict query/offline true rejects " + str(invalid))
	_check(Host.exact_true(true) and Host.exact_true(1), "Chrome true marshalling supported")
	for view: String in ["game", "rear", "quarter"]:
		for route: String in ["founder_run", "founder_jump", "founder_slide", "founder_lean_left", "founder_lean_right", "founder_wardrobe"]:
			_check(not Host.parse_route(route + ":" + view).is_empty(), "bounded route accepted: " + route + ":" + view)
	_check(not Host.parse_route("founder_front:front").is_empty(), "explicit procedural front inspection accepted")
	_check(not Host.parse_route("founder_catch:game").is_empty(), "actual rear-facing catch route accepted")
	for route: String in ["founder_front:game", "founder_catch:front", "founder_catch:quarter", "founder_run:front", "founder_run:side", "founder_run", "founder_run:rear:extra", "founder_run:../", "runner_hud:rear"]:
		_check(Host.parse_route(route).is_empty(), "unknown/front route denied: " + route)
	var bad_preview := Preview.new()
	add_child(bad_preview)
	_check(not bad_preview.setup({}), "missing frozen camera/environment rejects preview")
	_check(bad_preview.snapshot().status == "error" and not bad_preview.error.is_empty(), "unavailable preview gives truthful error")
	bad_preview.queue_free()
	var profile := String(ProjectSettings.get_setting("application/config/custom_user_dir_name", ""))
	if not bool(ProjectSettings.get_setting("application/config/use_custom_user_dir", false)) or not profile.begins_with("waddle-wars-founder-"):
		_check(false, "positive appearance fixture requires isolated waddle-wars-founder-* profile")
		get_tree().quit(1)
		return
	var had_opt_in := ProjectSettings.has_setting("qa/founder_candidate_enabled")
	var original_opt_in: Variant = ProjectSettings.get_setting("qa/founder_candidate_enabled", false)
	ProjectSettings.set_setting("qa/founder_candidate_enabled", true)
	var before := SaveManager.data.duplicate(true)
	var player := RunnerPlayer.new()
	add_child(player)
	player.setup({"species":"emperor", "hat":"", "goggles":"", "scarf":"", "trail":""})
	var original_look := player._visual._look.to_legacy_config()
	var original_transform := player.transform
	var original_radius := player._capsule.radius
	var original_height := player._capsule.height
	var player_bound := host._bind_player(player)
	_check(player_bound, "candidate attaches to actual RunnerPlayer visual: " + host._error)
	if not player_bound:
		_abort_fixture(host, [player], had_opt_in, original_opt_in, before)
		return
	_check(player._visual.is_reviewed_runner_visible(), "actual approved runner remains visible")
	_check(host.snapshot().apply_save_unchanged and SaveManager.data == before, "presentation apply leaves complete save unchanged")
	_check(host.snapshot().apply_physics_unchanged and player.transform == original_transform and player._capsule.radius == original_radius and player._capsule.height == original_height, "apply preserves actual collider and player transform")
	var installed := player._cosmetic_trail
	_check(installed != null and not installed.emitting, "candidate countdown trail starts stopped")
	_check(host._bind_player(player) and player._cosmetic_trail == installed, "same player binding idempotent; no duplicate emitter")
	player._visual._time = 123.0 # Facade clock must never be replayed as elapsed seconds.
	player._visual.set_pose(PenguinVisual.Pose.RUN)
	player._visual.drive_motion(0.52, 0, 0, 0, true)
	player._visual.tick(0.12, 0.52)
	player._visual.drive_motion(0.81, 0, 0, 0, true)
	player._visual.tick(0.08, 0.81)
	var library := FrozenLibrary.new()
	add_child(library)
	library.set_process(true)
	var pixels := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	pixels.fill(Color.WHITE)
	var texture := ImageTexture.create_from_image(pixels)
	library.requested_key = "before"
	library.current_texture = texture
	library.state = "ready"
	var stage := Wardrobe.new()
	stage.library = library
	stage.size = Vector2(400, 400)
	add_child(stage)
	stage.set_process(true)
	stage.set_physics_process(true)
	stage._show_trail("trail_aurora")
	var old_image := stage.sprite
	var old_trail := stage.trail
	old_trail.emitting = false
	var original_connections := library.get_signal_connection_list("preview_changed")
	host._stage = stage
	var camera := Camera3D.new()
	add_child(camera)
	camera.position = Vector3(1.8, 1.05, 2.8)
	camera.look_at(Vector3(0, 0.55, 0))
	var reference := {"camera_transform":camera.transform, "fov":40.0, "camera_view":"quarter",
		"environment":Environment.new(), "motion":Preview.capture_motion(player._visual)}
	_check(reference.motion.nodes.size() == player._visual._runner_backend.find_children("*", "Node3D", true, false).size() + 1, "frozen pose retains every runtime transform including engine-generated simulator")
	host._mount_preview(reference)
	var preview_ready: bool = host._preview != null and host._preview.state == "ready"
	_check(preview_ready, "active stage mounts real runtime preview: " + host._error)
	if not preview_ready:
		_abort_fixture(host, [player, stage, library, camera], had_opt_in, original_opt_in, before)
		return
	_check(not old_image.visible and not old_trail.visible and not old_trail.emitting, "ordinary illustration and ambient trail suppressed only in candidate inset")
	_check(not stage.is_processing() and not stage.is_physics_processing() and not library.is_processing(), "stage/library processing suspended during inset")
	library.preview_changed.emit("late", texture, "ready")
	_check(not old_image.visible and not stage.message.visible and not old_trail.visible and not old_trail.emitting and stage.displayed_key == "before", "late original-library callback cannot re-show illustration or trail")
	if host._preview != null and host._preview.state == "ready":
		_check(host._preview.visual.is_reviewed_runner_visible(), "wardrobe uses actual approved reviewed visual")
		_check(host._preview.camera.transform == camera.transform and is_equal_approx(host._preview.camera.fov, 40.0), "preview preserves frozen camera coordinates/FOV without body scaling")
		_check(host._preview._candidate.snapshot().get("appearance_id") == host._candidate.snapshot().get("appearance_id"), "run and wardrobe share exact candidate helper appearance")
		_check(host._preview.visual._look.to_legacy_config() == player._visual._look.to_legacy_config(), "run and wardrobe share Emperor/scarf/Aurora geometry recipe")
		_check(not host._preview.trail.emitting, "frozen wardrobe never fabricates moving trail")
		_check(host._preview.snapshot().pose_parity and Preview.motion_matches(Preview.capture_motion(host._preview.visual), reference.motion), "variable-speed actual reviewed bones/socket/scarf sample exactly matches run")
		for pose: int in [PenguinVisual.Pose.AIR, PenguinVisual.Pose.SLIDE, PenguinVisual.Pose.RUN]:
			player._visual.set_pose(pose as PenguinVisual.Pose)
			player._visual.drive_motion(0.67, 0.3, 0, 4.0, pose != PenguinVisual.Pose.AIR)
			player._visual.tick(0.09, 0.67)
			var sample := Preview.capture_motion(player._visual)
			_check(Preview.restore_frozen_motion(host._preview.visual, sample) and Preview.motion_matches(Preview.capture_motion(host._preview.visual), sample), "actual blended pose and scarf phase retained: %d; %s" % [pose, Preview.last_motion_error])
			_check(host._preview.visual.pose == pose and host._preview.visual._driven_grounded == (pose != PenguinVisual.Pose.AIR) and is_equal_approx(host._preview.visual._driven_vertical_speed, 4.0), "frozen pose preserves airborne/grounded context: %d" % pose)
	var front_reference := reference.duplicate()
	front_reference.camera_view = "front"
	var unlabeled_front := Preview.new()
	add_child(unlabeled_front)
	_check(not unlabeled_front.setup(front_reference), "front preview refuses missing procedural representation label")
	unlabeled_front.free()
	front_reference.representation = Candidate.FRONT_REPRESENTATION
	front_reference.camera_transform = Transform3D(Basis.IDENTITY, Vector3(0.0, 0.70, -2.5)).looking_at(Vector3(0.0, 0.55, 0.0))
	front_reference.fov = 34.0
	var front_preview := Preview.new()
	add_child(front_preview)
	_check(front_preview.setup(front_reference), "explicit procedural front preview builds: " + front_preview.error)
	if front_preview.state == "ready":
		_check(not front_preview.visual.is_reviewed_runner_visible() and front_preview.visual._runner_front_fallback \
			and front_preview.visual._scale_root.visible, "front view selects existing procedural face, never rotates faceless reviewed mesh")
		_check(front_preview.snapshot().representation == Candidate.FRONT_REPRESENTATION \
			and not front_preview.snapshot().pose_parity and not front_preview.snapshot().authored_front_fidelity,
			"front snapshot discloses representation and excludes authored pose/fidelity claims")
		_check(not front_preview.trail.emitting and SaveManager.data == before, "front inspection does not emit trail or change save")
	front_preview.free()
	var catch_game := CatchFixture.new()
	add_child(catch_game)
	catch_game.player = player
	catch_game._dead = true
	catch_game._pending_results = {"score":1460}
	player.state = RunnerPlayer.State.DEAD
	player.set_input_enabled(false)
	var catch_root := player.transform
	var catch_shape := player._shape.transform
	for frame: int in 36:
		player.tick(0.05, RunnerConfig.START_SPEED)
		catch_game._advance_catch(0.05)
	_check(Host.catch_is_reviewed(catch_game), "actual catch code retains reviewed Founder and rear-facing orientation")
	_check(player.transform == catch_root and player._shape.transform == catch_shape \
		and host._candidate != null and host._candidate.snapshot().active,
		"Founder catch keeps authoritative root/collider and instance resources")
	player._visual._runner_front_fallback = true
	_check(not Host.catch_is_reviewed(catch_game), "catch guard rejects accidental front-fallback presentation")
	player._visual._runner_front_fallback = false
	catch_game.player = null
	catch_game.free()
	host.cleanup()
	_check(old_image.visible and old_trail.visible and not old_trail.emitting, "cleanup restores original stage child state")
	_check(stage.is_processing() and stage.is_physics_processing() and library.is_processing(), "cleanup restores exact original processing flags")
	_check(library.get_signal_connection_list("preview_changed") == original_connections, "cleanup restores exact original preview signal connection/flags")
	library.preview_changed.emit("after", texture, "ready")
	_check(stage.displayed_key == "after" and old_image.visible and old_trail.visible, "original callback resumes after inset teardown")
	_check(host.snapshot().restored and player._cosmetic_trail == null and player._visual._look.to_legacy_config() == original_look, "cleanup restores exact original appearance and trail ownership")
	_check(SaveManager.data == before, "preview and cleanup leave complete save unchanged")
	host.cleanup()
	_check(host.snapshot().restored, "repeat cleanup safe")
	_check(host._bind_player(player), "restored player can receive candidate again")
	player.free()
	host.cleanup()
	_check(host.snapshot().restored, "freed Retry predecessor cleanup safe")
	host.free()
	stage.free()
	library.free()
	camera.free()
	await get_tree().process_frame
	ProjectSettings.set_setting("qa/founder_candidate_enabled", original_opt_in if had_opt_in else null)
	print("Founder candidate browser: %d PASS, %d FAIL" % [passed, failed])
	get_tree().quit(1 if failed else 0)

func _abort_fixture(host: Host, fixtures: Array, had_opt_in: bool,
		original_opt_in: Variant, before: Dictionary) -> void:
	# A rejected source binding or preview is a failed test, not permission to
	# dereference resources that setup deliberately removed. Restore first,
	# then terminate truthfully instead of hanging until the harness timeout.
	host.cleanup()
	_check(host.snapshot().restored, "failed fixture cleanup restores candidate state")
	_check(SaveManager.data == before, "failed fixture cleanup leaves complete save unchanged")
	host.free()
	for fixture: Node in fixtures:
		if is_instance_valid(fixture):
			fixture.free()
	ProjectSettings.set_setting("qa/founder_candidate_enabled", original_opt_in if had_opt_in else null)
	print("Founder candidate browser: %d PASS, %d FAIL (setup rejected)" % [passed, failed])
	get_tree().quit(1)

func _gate(values: Array) -> bool:
	return Host.gate_allowed(values[0], values[1], values[2], values[3], values[4], values[5], values[6], values[7])

func _check(ok: bool, message: String) -> void:
	if ok: passed += 1
	else:
		failed += 1
		push_error("FAIL: " + message)
