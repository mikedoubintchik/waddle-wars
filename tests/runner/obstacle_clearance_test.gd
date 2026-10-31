extends Node
## Real obstacle footprints and player capsule; input alone earns nothing.

var _checks := 0
var _failures := 0


func _ready() -> void:
	_test_input_alone()
	_test_pass("low_jump", "low", RunnerPlayer.State.JUMP, 1.5, 0.0, 0.8,
			&"jump")
	_test_pass("bar_slide", "bar", RunnerPlayer.State.SLIDE, 0.0, 0.95, 2.0,
			&"slide")
	_test_pass("low_no_jump", "low", RunnerPlayer.State.RUN, 0.0, 0.0, 0.8,
			&"")
	_test_pass("bar_no_slide", "bar", RunnerPlayer.State.RUN, 0.0, 0.95, 2.0,
			&"")
	_test_pass("wrong_hazard", "block", RunnerPlayer.State.JUMP, 1.5, 0.0, 0.8,
			&"")
	_test_pass("ramp_flight_not_jump_input", "low", RunnerPlayer.State.JUMP,
			1.5, 0.0, 0.8, &"", true)
	_test_off_lane()
	_test_protected_pass()
	_test_stance_ends_mid_bar()
	print("[obstacle_clearance] DONE: %d checks, %d failures" % [_checks, _failures])
	get_tree().quit(1 if _failures > 0 else 0)


func _check(label: String, success: bool) -> void:
	_checks += 1
	if not success:
		_failures += 1
		push_error("[obstacle_clearance] FAIL " + label)


func _fixture(kind: String, bottom: float, top: float, x: float = 0.0) -> Dictionary:
	var root := Node3D.new()
	add_child(root)
	var player := RunnerPlayer.new()
	root.add_child(player)
	# The scanner uses the real capsule geometry; no art/import dependency.
	var hitbox := Area3D.new()
	player.add_child(hitbox)
	player._area = hitbox
	var collision := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.42
	capsule.height = RunnerConfig.STAND_HEIGHT
	collision.shape = capsule
	collision.position.y = RunnerConfig.STAND_HEIGHT * 0.5
	hitbox.add_child(collision)
	player._shape = collision
	player._capsule = capsule
	var hazard := Area3D.new()
	root.add_child(hazard)
	hazard.position.x = x
	hazard.add_to_group(RunnerConfig.GROUP_HAZARD)
	hazard.set_meta("kind", kind)
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(2.3, top - bottom, 1.6)
	collider.shape = shape
	collider.position.y = (bottom + top) * 0.5
	hazard.add_child(collider)
	return {"root": root, "player": player, "hazard": hazard}


func _watch(player: RunnerPlayer) -> Array[StringName]:
	var actions: Array[StringName] = []
	player.obstacle_cleared.connect(func(action: StringName) -> void:
		actions.append(action))
	return actions


func _pass(player: RunnerPlayer, actions: Array[StringName], label: String) -> void:
	player.position.z = 2.0
	player._scan_near_miss(0.01)
	player.position.z = 0.0
	player._scan_near_miss(0.01)
	_check(label + "_not_awarded_while_overlapping", actions.is_empty())
	player.position.z = -1.4
	player._scan_near_miss(0.01)


func _test_input_alone() -> void:
	var fixture := _fixture("low", 0.0, 0.8)
	var player := fixture.player as RunnerPlayer
	var actions := _watch(player)
	player.jump()
	player.slide()
	_check("input_without_obstacle_no_credit", actions.is_empty())
	fixture.root.free()


func _test_pass(label: String, kind: String, stance: RunnerPlayer.State,
		y: float, bottom: float, top: float, expected: StringName,
		launched: bool = false) -> void:
	var fixture := _fixture(kind, bottom, top)
	var player := fixture.player as RunnerPlayer
	var actions := _watch(player)
	player.state = stance
	player._launched = launched
	player.position.y = y
	if stance == RunnerPlayer.State.SLIDE:
		player._set_height(RunnerConfig.SLIDE_HEIGHT)
	_pass(player, actions, label)
	_check(label + "_counted_only_after_complete_clear", actions == ([] if expected == &"" else [expected]))
	player._scan_near_miss(0.01)
	_check(label + "_never_duplicate", actions.size() <= 1)
	fixture.root.free()


func _test_off_lane() -> void:
	var fixture := _fixture("low", 0.0, 0.8, RunnerConfig.LANE_WIDTH)
	var player := fixture.player as RunnerPlayer
	var actions := _watch(player)
	player.state = RunnerPlayer.State.JUMP
	player.position.y = 1.5
	_pass(player, actions, "adjacent_lane_jump")
	_check("adjacent_lane_jump_no_credit", actions.is_empty())
	fixture.root.free()


func _test_protected_pass() -> void:
	var fixture := _fixture("bar", 0.95, 2.0)
	var player := fixture.player as RunnerPlayer
	var actions := _watch(player)
	player.state = RunnerPlayer.State.SLIDE
	player._set_height(RunnerConfig.SLIDE_HEIGHT)
	player.position.z = 0.0
	player.invulnerable_for = 1.0
	player._scan_near_miss(0.01)
	player.invulnerable_for = 0.0
	player.position.z = -1.4
	player._scan_near_miss(0.01)
	_check("iframe_pass_no_credit", actions.is_empty())
	fixture.root.free()


func _test_stance_ends_mid_bar() -> void:
	var fixture := _fixture("bar", 0.95, 2.0)
	var player := fixture.player as RunnerPlayer
	var actions := _watch(player)
	player.state = RunnerPlayer.State.SLIDE
	player._set_height(RunnerConfig.SLIDE_HEIGHT)
	player.position.z = 0.0
	player._scan_near_miss(0.01)
	player.state = RunnerPlayer.State.RUN
	player._set_height(RunnerConfig.STAND_HEIGHT)
	player._scan_near_miss(0.01)
	player.position.z = -1.4
	player._scan_near_miss(0.01)
	_check("early_slide_exit_no_credit", actions.is_empty())
	fixture.root.free()
