extends Node
## Headless deadline contract, not GPU/native acceptance. Synthetic timestamps
## exist only in this fixture; native preparation copies neither this nor its scene.

const ProfileRouter = preload("res://tools/dev/ios_simulator_scene_router.gd")

class RouterProbe extends "res://tools/dev/ios_simulator_scene_router.gd":
	var clock_msec := 1000
	var allowed_context: Dictionary = {}

	func _ready() -> void:
		set_process(false)
		_fade_rect = ColorRect.new()
		add_child(_fade_rect)
		_loading_box = VBoxContainer.new()
		_fade_rect.add_child(_loading_box)
		_loading_label = Label.new()
		_loading_box.add_child(_loading_label)
		_loading_progress = ProgressBar.new()
		_loading_box.add_child(_loading_progress)
		_presenting = true
		_busy = true

	func _now_msec() -> int:
		return clock_msec

	func _simulator_budget_enabled() -> bool:
		return _allows_simulator_budget(allowed_context)


var passed := 0
var failed := 0


func _ready() -> void:
	if not GameConfig.is_headless() or not String(ProjectSettings.get_setting(
		"application/config/custom_user_dir_name", "")).begins_with("waddle-revenuecat-native-contract-"):
		push_error("Simulator router contract requires isolated headless save")
		get_tree().quit(2)
		return
	await get_tree().process_frame
	_test_guards()
	_test_inactivity()
	_test_total_budget()
	_test_default_budget()
	_test_menu_budget()
	print("[ios-simulator-router] %d passed, %d failed" % [passed, failed])
	get_tree().quit(1 if failed else 0)


func _context() -> Dictionary:
	return {"ios": true, "debug": true, "simulator": true, "custom_save": true,
		"save_name": "waddle-wars-revenuecat-native-local", "test_store": true,
		"provider": "revenuecat", "render_profile": "ios-simulator-half-resolution-3d",
		"loading_profile": "ios-simulator-software-gl-300s"}


func _probe(enabled: bool = true) -> RouterProbe:
	var probe := RouterProbe.new()
	probe.allowed_context = _context() if enabled else {}
	probe._active_scene_path = Game.SCENE_RUNNER
	add_child(probe)
	return probe


func _test_guards() -> void:
	_check(ProfileRouter._allows_simulator_budget(_context()), "complete explicit simulator profile permits bounded budget")
	for key: String in _context():
		var rejected := _context()
		rejected[key] = false if rejected[key] is bool else "wrong"
		_check(not ProfileRouter._allows_simulator_budget(rejected), "rejects invalid guard " + key)
	_check(not ProfileRouter._allows_simulator_budget({}), "missing profile cannot activate accommodation")


func _test_inactivity() -> void:
	var probe := _probe()
	probe._note_loading_work("shader:0/128")
	_check(probe._loading_deadline_msec == -1 and probe._loading_work_signature.is_empty(), "unstarted work cannot arm a deadline")
	probe._start_loading_deadline()
	_check(probe._loading_deadline_msec == 31000, "initial production inactivity budget remains 30s")
	probe.clock_msec = 2000
	probe._note_loading_work("shader:4/128")
	var deadline := probe._loading_deadline_msec
	_check(deadline == 32000, "completed work receives exactly 30s")
	probe.clock_msec = deadline - 1
	probe._note_loading_work("shader:4/128")
	_check(probe._loading_deadline_msec == deadline, "unchanged work does not renew deadline")
	probe._poll_loading_watchdog()
	_check(not probe._recovery_active, "no early inactivity recovery")
	probe.clock_msec = deadline
	probe._poll_loading_watchdog()
	_check(probe._recovery_active and get_tree().paused and probe._fade_rect.visible,
		"production watchdog enters covered recovery at 30s without progress")
	probe.free()


func _test_total_budget() -> void:
	var probe := _probe()
	probe._start_loading_deadline()
	for step: int in range(1, 15):
		probe.clock_msec = 1000 + step * 20000
		probe._note_loading_work("visual:%d/144" % step)
		probe._poll_loading_watchdog()
	_check(not probe._recovery_active and probe.clock_msec > 121000,
		"advancing completed work can pass production 120s in explicit simulator profile")
	_check(probe._loading_deadline_msec == 301000, "total budget clamps to original start plus 300s")
	probe.clock_msec = 300999
	probe._note_loading_work("visual:140/144")
	probe._poll_loading_watchdog()
	_check(not probe._recovery_active and probe._loading_deadline_msec == 301000,
		"new progress near cap cannot move total deadline")
	probe.clock_msec = 301000
	probe._note_loading_work("visual:144/144")
	probe._poll_loading_watchdog()
	_check(probe._recovery_active, "production watchdog recovers at 300s despite new completed work")
	probe.free()


func _test_default_budget() -> void:
	var probe := _probe(false)
	probe._start_loading_deadline()
	for step: int in range(1, 6):
		probe.clock_msec = 1000 + step * 20000
		probe._note_loading_work("shader:%d/128" % step)
		probe._poll_loading_watchdog()
	_check(not probe._recovery_active and probe._loading_deadline_msec == 121000,
		"ineligible profile retains exact production 120s cap")
	probe.clock_msec = 121000
	probe._note_loading_work("shader:128/128")
	probe._poll_loading_watchdog()
	_check(probe._recovery_active, "default profile recovers at 120s despite advancing work")
	probe.free()


func _test_menu_budget() -> void:
	var probe := _probe()
	probe._active_scene_path = "res://scenes/ui/cosmetic_shop.tscn"
	probe._start_loading_deadline()
	probe.clock_msec = 101000
	probe._note_loading_work("resource:shop:90")
	_check(probe._loading_deadline_msec == 121000, "eligible simulator still retains 120s for non-Runner routes")
	probe.clock_msec = 121000
	probe._note_loading_work("resource:shop:100")
	probe._poll_loading_watchdog()
	_check(probe._recovery_active, "non-Runner route retains production watchdog recovery")
	probe.free()


func _check(ok: bool, label: String) -> void:
	if ok:
		passed += 1
		print("PASS ", label)
	else:
		failed += 1
		push_error("FAIL " + label)
