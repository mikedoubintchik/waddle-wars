extends Node
## Requires the usual copied _qa_local bridge and isolated QA user directory.
## Exercises fixture boundaries without enabling a browser or remote transport.
const Bridge = preload("res://_qa_local/chrome_reference_bridge.gd")
const Daily = preload("res://scripts/runner/runner_daily_challenge.gd")
const Target = preload("res://scripts/progression/cosmetic_target.gd")

class OfflineFixture:
	extends "res://_qa_local/chrome_reference_bridge.gd"
	var offline := true
	func _ready() -> void:
		set_process(false)
	func _offline_fixture_ready() -> bool:
		return offline
	func _route_to(_name: String, _ticket_value: int) -> void:
		pass

class ModeOnlyRunner:
	extends RunnerGame
	var restart_count := 0
	var context_at_restart: Dictionary = {}
	func _ready() -> void: pass
	func _process(_delta: float) -> void: pass
	func _exit_tree() -> void: pass
	func restart() -> void:
		# Observe the context passed to the actual stage restart call. The full
		# RunnerGame restart/track/save contract belongs to its integration suite.
		restart_count += 1
		context_at_restart = daily_context.duplicate(true)
		running = true

var checks := 0
var failures := 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var identity := String(ProjectSettings.get_setting("application/config/custom_user_dir_name", ""))
	if not bool(ProjectSettings.get_setting("application/config/use_custom_user_dir", false)) \
			or not identity.begins_with("waddle-chrome-reference-"):
		push_error("one_more_run_bridge requires isolated waddle-chrome-reference-* profile")
		get_tree().quit(2)
		return
	var fixture := OfflineFixture.new()
	add_child(fixture)
	var original := SaveManager.data.duplicate(true)
	var prompts: Variant = SettingsManager.get_setting("gameplay", "tutorial_prompts")
	var mode := Game.mode
	var course := Game.course_id
	var daily := Game.runner_daily_context.duplicate(true)
	_test_allowlist(fixture)
	_test_gate(fixture, identity)
	_test_restore(fixture)
	_test_wallet_restore_notification(fixture)
	_test_daily_to_normal_stage(fixture)
	check(SaveManager.data == original, "all fixture calls preserve original profile")
	check(SettingsManager.get_setting("gameplay", "tutorial_prompts") == prompts,
			"tutorial preference restored")
	check(Game.mode == mode and Game.course_id == course and Game.runner_daily_context == daily,
			"Game mode/course/frozen daily context restored")
	fixture.free()
	print("[one_more_run_bridge] %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("[one_more_run_bridge] " + label)


func _test_allowlist(fixture: Node) -> void:
	var names: Array = Bridge.ONE_MORE_MENU_STAGES.keys()
	names.append_array(Bridge.ONE_MORE_RUNNER_STAGES)
	check(names.size() == 12, "finite12 supplemental views")
	for name: String in names:
		check(fixture.valid_route(name), "supplemental named route accepted " + name)
		check(not Bridge.MENU_SCENES.has(name) and not name in Bridge.RUNNER_STAGES,
				"supplement does not rewrite existing catalogue array " + name)
	for name: String in ["home_target_extra", "runner_route_unknown", "results_daily",
			"runner_daily_hud_extra", "runner_route_../../save", "https://example.org"]:
		check(not fixture.valid_route(name), "non-whitelisted supplemental route rejected")
	var expected := {"runner_route_ridge": "ridge_cache", "runner_route_switchback": "switchback_cache",
		"runner_route_ramp": "ramp_cache"}
	for name: String in expected:
		var spec: Dictionary = Bridge._one_more_spec(name)
		check(spec["route_plan"]["id"] == expected[name] and spec["route_plan"]["chunk_index"] == 12,
				"fixture seed selects actual first post-intro authored family")
	check(Bridge.TIMEOUT_MSEC == 45000, "supplements retain45s bound")


func _test_gate(fixture: Node, identity: String) -> void:
	var original := SaveManager.data.duplicate(true)
	check(not fixture._begin_one_more_fixture("home_target"), "disabled bridge cannot seed save")
	fixture._enabled = true
	fixture.offline = false
	check(not fixture._begin_one_more_fixture("home_target"), "offline transport fence mandatory")
	fixture.offline = true
	ProjectSettings.set_setting("application/config/custom_user_dir_name", "ordinary-user")
	check(not fixture._begin_one_more_fixture("home_target"), "real profile identity rejected")
	ProjectSettings.set_setting("application/config/custom_user_dir_name", identity)
	check(not fixture._begin_one_more_fixture("runner_route_unknown"), "unknown route cannot seed save")
	check(SaveManager.data == original, "gate rejections leave save unchanged")


func _test_restore(fixture: Node) -> void:
	var original := SaveManager.data.duplicate(true)
	var names: Array = Bridge.ONE_MORE_MENU_STAGES.keys()
	names.append_array(Bridge.ONE_MORE_RUNNER_STAGES)
	for name: String in names:
		check(fixture._begin_one_more_fixture(name), "authorized fixture begins " + name)
		var target := Target.summary()
		check(not target.is_empty() and target["id"] == "hat_beanie" and target["category"] == "hat",
				"shipping target model resolves actual item")
		check(target["cost"] == 350 and target["balance"] == (350 if name == "customize_target_ready" else 270)
				and target["remaining"] == (0 if name == "customize_target_ready" else 80),
				"Beanie fixture matches saved reference balance and actual catalogue price")
		check(target["affordable"] == (name == "customize_target_ready"),
				"wallet state distinguishes saving/ready without buying")
		check(not Progression.is_cosmetic_unlocked("hat_beanie"), "target never granted/equipped")
		var is_daily: bool = Bridge._one_more_spec(name)["daily"]
		check((not Game.runner_daily_context.is_empty()) == is_daily,
				"daily selection only on explicit daily stage")
		if is_daily:
			var view := Daily.summary(SaveManager.data, Game.runner_daily_context)
			check(view["day"] == "2026-10-20" and view["best_distance"] == 900.0
					and not view["completed"], "known fixed-day prior attempt seeded")
		# Model changes that real finish/mission code owns, plus an unknown future
		# key, must all disappear on restore rather than escape a fixed key list.
		SaveManager.data["fish"] = 9999
		SaveManager.data["stats"]["runner_best_distance"] = 1200.0
		SaveManager.data["future_mission_key"] = {"reward": 999}
		SaveManager.data["achievements"]["fixture"] = true
		fixture._restore_one_more_fixture()
		check(SaveManager.data == original and fixture._one_more_original.is_empty(),
				"complete save including absent/nested keys restored " + name)
	check(fixture._begin_one_more_fixture("results_daily_success"), "failure lifecycle fixture starts")
	fixture._fail("Intentional isolated fixture failure")
	check(SaveManager.data == original and fixture._status == "error"
			and fixture._one_more_evidence.is_empty(), "failure restores profile and clears evidence")
	fixture._status = "ready"
	check(fixture._begin_one_more_fixture("runner_record_after"), "route handoff fixture starts")
	check(fixture.request_route("main_menu") and SaveManager.data == original,
			"next ordinary route restores before navigation")
	var exiting := OfflineFixture.new()
	add_child(exiting)
	exiting._enabled = true
	check(exiting._begin_one_more_fixture("customize_target_ready"), "exit fixture starts")
	exiting.free()
	check(SaveManager.data == original, "bridge exit restores entire isolated save")


func _test_wallet_restore_notification(fixture: Node) -> void:
	var original_save := SaveManager.data.duplicate(true)
	for balance: int in [0, 37]:
		SaveManager.data = SaveManager.default_save()
		SaveManager.data["fish"] = balance
		var restored_save := SaveManager.data.duplicate(true)
		check(fixture._begin_one_more_fixture("customize_target_ready"),
				"funded wardrobe fixture begins for wallet notification")
		# Keep one readout connected across the handoff, like a reused wardrobe.
		# Observe both the signal value and the model visible inside its callback.
		var readout := {"displayed": Progression.get_fish(), "events": [],
			"model_values": [], "snapshots": []}
		var on_fish_changed := func(total: int) -> void:
			readout["displayed"] = total
			readout["events"].append(total)
			readout["model_values"].append(Progression.get_fish())
			readout["snapshots"].append(SaveManager.data.duplicate(true))
		Progression.fish_changed.connect(on_fish_changed)
		check(readout["displayed"] == 350, "readout begins with actual funded fixture wallet")
		if balance == 0:
			fixture._status = "ready"
			check(fixture.request_route("equipment_hat_beanie"),
					"ordinary equipment handoff restores funded fixture")
		else:
			fixture._restore_one_more_fixture()
		check(readout["events"] == [balance], "restore emits exactly one original wallet value")
		check(readout["model_values"] == [balance], "restored wallet is readable during notification")
		check(readout["displayed"] == balance and SaveManager.data == restored_save,
				"reused readout agrees with restored wallet and complete profile")
		check(readout["snapshots"] == [restored_save],
				"notification observes restored profile rather than synthetic target state")
		fixture._restore_one_more_fixture()
		check(readout["events"] == [balance], "empty restore cannot emit a duplicate wallet event")
		Progression.fish_changed.disconnect(on_fish_changed)
	SaveManager.data = original_save


func _test_daily_to_normal_stage(fixture: Node) -> void:
	var original_scene := get_tree().current_scene
	var original_save := SaveManager.data.duplicate(true)
	var game := ModeOnlyRunner.new()
	get_tree().root.add_child(game)
	get_tree().current_scene = game
	for daily_stage: String in ["runner_daily_hud", "results_daily_success", "results_daily_failed"]:
		check(fixture._begin_one_more_fixture(daily_stage), "daily cross-stage fixture begins")
		fixture._restart_runner_for_stage(game, daily_stage)
		check(game._is_daily() and Daily.is_valid_context(game.context_at_restart),
				"explicit daily stage restarts with frozen daily context")
		fixture._restore_one_more_fixture()
		check(game.daily_context.is_empty() and not game.running and not game.is_processing(),
				"restore clears live instance daily mode and stops staged progression")
		# A just-started scene used to miss the elapsed>0.5 restart branch.
		game.elapsed = 0.0
		game._dead = false
		var restarts := game.restart_count
		fixture._restart_runner_for_stage(game, "runner_start")
		check(game.restart_count == restarts + 1 and game.context_at_restart.is_empty()
				and not game._is_daily() and game.running and game.is_processing(),
				"next normal stage really restarts with empty context even at elapsed0")
		check(SaveManager.data == original_save, "cross-stage handoff restores exact original records")
	# Also reject a stale live daily context when no fixture restore flag exists.
	game.daily_context = Daily.for_day("2026-10-20")
	var restarts := game.restart_count
	fixture._restart_runner_for_stage(game, "runner_hud")
	check(game.restart_count == restarts + 1 and game.context_at_restart.is_empty(),
			"ordinary catalogue route cannot inherit any stale daily scene")
	get_tree().current_scene = original_scene
	game.free()
