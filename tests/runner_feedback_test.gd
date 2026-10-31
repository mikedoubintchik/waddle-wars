extends Node
## Frozen targets and accepted collision truth. No gameplay/save-domain rewrites.

class ContactPlayer:
	extends RunnerPlayer
	var contacts: Array[Area3D] = []
	var ramps := 0
	func _overlapping_areas() -> Array[Area3D]:
		return contacts
	func launch(_power: float) -> void:
		ramps += 1

var _passes := 0
var _failures := 0

func _ready() -> void:
	_test_distance()
	_test_contact_truth()
	_test_instructions()
	print("[runner_feedback] DONE: %d passed, %d failed" % [_passes, _failures])
	get_tree().quit(0 if _failures == 0 else 1)

func _test_distance() -> void:
	var feedback := RunnerFeedback.new()
	feedback.begin_run(0)
	_check(feedback.create_distance_marker() == null and not feedback.advance(10), "fresh save has no invented target or crossing")
	_check(not feedback.result(10, {}, true).is_distance_record, "fresh distance is not a claimed broken record")
	var mode := {"id":"daily", "date":"2026-10-20", "target_distance":1200.0}
	feedback.begin_run(860, mode)
	mode.id = "endless"
	mode.target_distance = 9000.0
	_check(feedback.target_model().target_distance == 1200.0, "daily finish target frozen independently of distance best")
	_check(feedback.target_model().mode_id == "daily", "run mode frozen by value")
	var marker := feedback.create_distance_marker()
	add_child(marker)
	_check(marker.position.z == -860 and not marker.visible, "distance marker frozen in track coordinates")
	feedback.advance(800)
	_check(marker.visible, "roadside marker appears near target")
	_check(not feedback.advance(860) and not feedback.result(860, {}, false).is_distance_record, "exact tie does not cross or claim record")
	_check(feedback.advance(860.01), "strict crossing emits once")
	_check(not feedback.advance(902), "subsequent distance does not repeat celebration")
	_check(not marker.visible, "passed marker leaves approach window")
	var result := feedback.result(902, {}, false)
	_check(result.distance_delta == 42 and result.best_distance == 860 and "42 m farther" in result.distance_text,
		"result uses frozen distance delta independent of score/save updates")
	_check("Less than 1 m" in feedback.result(860.01, {}, false).distance_text, "fractional record does not display zero farther")
	_check("40 m short" in feedback.result(820, {}, true).distance_text, "loss comparison reports honest remaining metres")
	for child: Node in marker.get_children():
		if child is Node3D:
			_check(absf((child as Node3D).position.x) > RunnerConfig.DECK_HALF_WIDTH, "marker stays outside hazard corridor")
	feedback.begin_run(902)
	_check(feedback.target_model().target_distance == 0.0, "normal retry has no daily finish target")
	_check(not marker.visible and feedback.advance(903), "retry resets crossing and hides prior marker")
	marker.free()
	feedback.begin_run(NAN)
	_check(not feedback.target_model().visible and feedback.result(INF, {}, true).distance == 0,
		"invalid distances cannot invent records")

func _player() -> ContactPlayer:
	var player := ContactPlayer.new()
	add_child(player)
	player.set_process(false)
	player.set_physics_process(false)
	player.hits_left = 1
	player._area = Area3D.new()
	player.add_child(player._area)
	return player

func _hazard(kind: String) -> Area3D:
	var area := Area3D.new()
	add_child(area)
	area.add_to_group(RunnerConfig.GROUP_HAZARD)
	area.set_meta("kind", kind)
	return area

func _test_contact_truth() -> void:
	var player := _player()
	var low := _hazard("low")
	var ramp := _hazard("ramp")
	player.invulnerable_for = 1
	player.contacts = [low]
	player._resolve_overlaps()
	_check(player.hits_left == 1 and player.final_damage_context().is_empty(), "invulnerable overlap is not damage cause")
	player.invulnerable_for = 0
	player.powerups[RunnerConfig.POWERUP_SHIELD] = 10
	player._resolve_overlaps()
	_check(player.hits_left == 1 and player.final_damage_context().is_empty(), "shield overlap is not damage cause")
	player.invulnerable_for = 0
	player.contacts = [ramp]
	player._resolve_overlaps()
	_check(player.ramps == 1 and player.hits_left == 1 and player.final_damage_context().is_empty(), "ramp launch is not a loss")
	var observed: Array[Dictionary] = []
	player.died.connect(func() -> void: observed.append(player.final_damage_context()))
	player.distance = 123.5
	player.contacts = [low, ramp]
	player._resolve_overlaps()
	_check(player.state == RunnerPlayer.State.DEAD and observed.size() == 1
		and observed[0].kind == "low" and observed[0].distance == 123.5, "lethal contact is recorded before death callback")
	_check(player.ramps == 1, "later same-query ramp cannot replace death")
	var copy := player.final_damage_context()
	copy.kind = "bar"
	player.kill()
	_check(player.final_damage_context().kind == "low", "cause copy and repeated kill cannot overwrite accepted lethal contact")
	player.free()
	player = _player()
	_check(player.final_damage_context().is_empty(), "new retry player starts with no cause")
	player.hits_left = 2
	player.take_hit(0, null, "block")
	player.kill()
	_check(player.final_damage_context().is_empty(), "forced ending after nonlethal hit remains unknown")
	player.free()
	player = _player()
	player.take_hit()
	_check(not bool(player.final_damage_context().get("known", true)), "unclassified damaging contact stays unknown")
	player.free()
	low.free()
	ramp.free()

func _test_instructions() -> void:
	var keys := {"jump":"J", "slide":"K", "steer_left":"H", "steer_right":"L"}
	for kind: String in ["low", "bar", "block", "seal"]:
		var phone := RunnerFeedback.failure_model({"known":true, "kind":kind}, true, keys)
		var desktop := RunnerFeedback.failure_model({"known":true, "kind":kind}, false, keys)
		_check(phone.known and phone.instruction.begins_with("Swipe"), kind + " phone uses gestures")
		_check(desktop.known and not "Swipe" in desktop.instruction, kind + " desktop uses keys")
	_check(RunnerFeedback.failure_model({"known":true,"kind":"bar"}, false, keys).instruction == "Press K to slide", "desktop slide is timed")
	_check(RunnerFeedback.failure_model({"known":true,"kind":"low"}, false, keys).instruction == "Press J to jump", "jump uses supplied rebound key")
	var block := RunnerFeedback.failure_model({"known":true,"kind":"block"}, false, keys)
	_check(block.action == "lane" and "H or L" in block.instruction and not "jump" in block.instruction, "full boulder never gets false jump hint")
	for cause: Dictionary in [{}, {"kind":"low"}, {"known":true,"kind":"ramp"}, {"known":true,"kind":"unmapped"}]:
		var unknown := RunnerFeedback.failure_model(cause, true)
		_check(not unknown.known and unknown.instruction == "No obstacle detail recorded.", "unknown causes remain explicit")
	# Mutate only the live InputMap, then restore all original events. This
	# exercises the actual settings description path without writing preferences.
	var old_events := InputMap.action_get_events("jump")
	InputMap.action_erase_events("jump")
	var key := InputEventKey.new()
	key.physical_keycode = KEY_J
	InputMap.action_add_event("jump", key)
	SettingsManager._binding_labels.clear()
	_check("J" in RunnerFeedback.current_bindings().jump, "live binding API observes actual rebound key")
	InputMap.action_erase_events("jump")
	for event: InputEvent in old_events:
		InputMap.action_add_event("jump", event)
	SettingsManager._binding_labels.clear()

func _check(ok: bool, message: String) -> void:
	_passes += 1 if ok else 0
	_failures += 0 if ok else 1
	print("[runner_feedback] %s %s" % ["PASS" if ok else "FAIL", message])
