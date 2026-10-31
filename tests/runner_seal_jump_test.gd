extends Node
## Production seal collider + player jump integration. Root runs this through
## the serialized build wrapper. No mocked contacts or jump invulnerability.

var checks: int = 0
var failures: int = 0

func _ready() -> void:
	RunnerPlayer.autopilot = false
	for run_speed: float in [RunnerConfig.START_SPEED, RunnerConfig.MAX_SPEED]:
		for fps: int in [30, 60]:
			await _test_crossing(run_speed, fps)
	print("[runner_seal_jump] %d/%d passed" % [checks - failures, checks])
	get_tree().quit(1 if failures else 0)

func _test_crossing(run_speed: float, fps: int) -> void:
	var label := "%.0fmps_%dfps" % [run_speed, fps]
	var track := RunnerTrack.new()
	add_child(track)
	track._headless = false
	var chunk := RunnerTrack.RunnerChunk.new()
	track.add_child(chunk)
	var seal_z := -run_speed * 0.32
	_check(track._add_seal(chunk, seal_z, 0.0, RunnerTrack.SEAL_PERIOD_HARD), label + " production seal placed")
	var seal: RunnerTrack.RunnerMover
	for child: Node in chunk.get_children():
		if child is RunnerTrack.RunnerMover:
			seal = child
	if seal == null:
		track.free()
		return
	# Freeze lateral motion at the center of the player's lane to isolate the
	# hardest full-body jump clearance; retain real production shape/art.
	seal.set_process(false)
	var shape := seal.get_child(0) as CollisionShape3D
	var box := shape.shape as BoxShape3D
	var visual := seal.body as MeshInstance3D
	var painted_top: float = visual.mesh.get_aabb().end.y + 0.05
	await get_tree().physics_frame
	await get_tree().physics_frame
	for should_jump: bool in [false, true]:
		var player := RunnerPlayer.new()
		add_child(player)
		player.setup({})
		if should_jump:
			player.jump()
		var crossed_frames: int = 0
		var visible_clearance := INF
		var delta := 1.0 / float(fps)
		for frame: int in ceili(0.72 * float(fps)):
			player.position.z = -run_speed * float(frame + 1) * delta
			player._advance_vertical(delta)
			# Force the existing fresh-stance query path: it queries this exact
			# capsule transform against the synchronized production physics world.
			player._shape_changed_physics_frame = Engine.get_physics_frames()
			player._resolve_overlaps()
			if absf(player.position.z - seal_z) <= box.size.z * 0.5 + player._capsule.radius:
				crossed_frames += 1
				visible_clearance = minf(visible_clearance, player.position.y - painted_top)
		_check(crossed_frames > 0, label + " samples entire collision band")
		if should_jump:
			_check(player.hits_left == RunnerConfig.MAX_HITS, label + " real jump clears seal without damage")
			_check(visible_clearance > 0.0, label + " feet clear full painted height including maximum bob")
		else:
			_check(player.hits_left == RunnerConfig.MAX_HITS - 1, label + " grounded same-lane control takes damage")
		player.free()
	track.free()
	await get_tree().process_frame

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("[runner_seal_jump] " + label)
