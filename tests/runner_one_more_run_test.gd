extends Node
## Real RunnerGame integration. Requires the isolated test harness; never use
## production identity/save data. Presentation is stubbed, movement/save are real.
const Merge = preload("res://scripts/save/cloud_save_reconciler.gd")
const A := "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
const L := "cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc"
# Already frozen in cloud_save_reconcile_test before this feature existed.
const OLD_SIGNATURE := "5b2117609015407258c940e370ad4b46ffc955a8bcdb45509eff0f4e85ad9b85"

class GameFixture:
	extends RunnerGame
	var events: Array[String] = []
	func _ready() -> void: pass
	func _process(_delta: float) -> void: pass
	func step(delta: float) -> void: super._process(delta)
	func _place_camera(_delta: float, _snap: bool) -> void: pass
	func _settle_camera(_delta: float) -> void: pass
	func _update_follow_fx(_pace: float) -> void: pass
	func _emit_lifecycle(event_name: String, _fields: Dictionary = {}) -> void:
		events.append(event_name)

class TrackProbe:
	extends RunnerTrack
	var reset_context: Dictionary = {}
	var reset_count := 0
	func reset(_seed_value: int, _dressing_density: float = -1.0, context: Dictionary = {}, _guided_opening: bool = false) -> void:
		reset_context = context.duplicate(true)
		reset_count += 1

class OfflineLeaderboard:
	extends "res://scripts/network/leaderboard_client.gd"
	var submitted: Array[Dictionary] = []
	func _ready() -> void: set_process(false)
	func submit_completed_run(mode: String, course: String, value: int, _expected_environment: String = "") -> void:
		submitted.append({"mode": mode, "course": course, "value": value})
	func _dispatch_request(_method: String, _url: String, _body: String, _callback: Callable) -> void:
		push_error("runner-one-more-run unexpectedly requested network")

var passed := 0
var failed := 0
var writes := 0
var fixtures: Array[WeakRef] = []

func _ready() -> void:
	var identity := String(ProjectSettings.get_setting("application/config/custom_user_dir_name", ""))
	if not bool(ProjectSettings.get_setting("application/config/use_custom_user_dir", false)) \
			or not identity.begins_with("waddle-wars-tests-"):
		push_error("runner-one-more-run requires isolated waddle-wars-tests-* data")
		get_tree().quit(2)
		return
	_run.call_deferred()

func _run() -> void:
	var library_before := AudioManager._library
	var cache_before := AudioManager._one_shot_cache
	var missing_before := AudioManager._missing_reported
	AudioManager._library = {}
	AudioManager._one_shot_cache = {}
	AudioManager._missing_reported = {}
	LeaderboardClient.set_script(OfflineLeaderboard)
	LeaderboardClient.set_process(false)
	SaveManager.save_written.connect(_saved)
	_test_terminal_daily()
	_test_daily_settlement_and_retry()
	_test_endless_settlement()
	_test_cloud_preferences_and_daily_records()
	_test_historical_wallet_signature()
	SaveManager.save_written.disconnect(_saved)
	AudioManager._library = library_before
	AudioManager._one_shot_cache = cache_before
	AudioManager._missing_reported = missing_before
	await get_tree().process_frame
	check("all fixture nodes released", fixtures.all(func(ref: WeakRef) -> bool: return ref.get_ref() == null))
	print("[runner-one-more-run] %d passed, %d failed" % [passed, failed])
	get_tree().quit(0 if failed == 0 else 1)

func _reset_save() -> void:
	SaveManager.data = SaveManager.default_save()
	SaveManager.data[RunnerGuidance.SAVE_KEY] = {"started": true, "step": 3, "skipped": false}
	SaveManager.data["stats"]["runner_best_distance"] = 700.0
	SaveManager.data["stats"]["runner_best_clean_distance"] = 600.0
	SaveManager.data["runner_high_score"] = 500
	SaveManager.save_now()
	LeaderboardClient.submitted.clear()
	writes = 0

func _fixture(context: Dictionary, clear_board: bool = false) -> GameFixture:
	var game := GameFixture.new()
	add_child(game)
	game.set_process(false)
	game.daily_context = context.duplicate(true)
	game.player = RunnerPlayer.new()
	game.add_child(game.player)
	game.track = TrackProbe.new()
	game.add_child(game.track)
	game.chaser = RunnerChaser.new()
	game.add_child(game.chaser)
	game.missions = RunnerMissions.new()
	game.missions.load_state()
	# Keep the boundary fixture away from early mission flushes. The reward
	# fixture instead completes three real run-distance slots at settlement.
	for slot: int in RunnerMissions.SET_SIZE:
		game.missions._fill_slot(slot, RunnerMissions._template_index("dist_run"), 0, "")
		game.missions._target[slot] = 1.0 if clear_board else 100000.0
		game.missions._progress[slot] = 0.0
		game.missions._done[slot] = 0
		game.missions._announced[slot] = 0
	game.missions._stars = 0
	game.missions._pending = false
	game.missions._refresh_watch()
	game.missions._persist()
	game.missions.begin_run()
	game._presentation_started = true
	game.build_finished = true
	game.running = true
	game._connect_player()
	game._begin_distance_feedback()
	SaveManager.save_now()
	writes = 0
	fixtures.append(weakref(game))
	return game

func _dispose(game: GameFixture) -> void:
	# Exit must not manufacture an abandoned-run checkpoint for this fixture.
	game.running = false
	game.queue_free()

func _test_terminal_daily() -> void:
	_reset_save()
	var context := RunnerDailyChallenge.for_day("2026-10-20")
	var game := _fixture(context)
	game.player.distance = 1199.0
	game.clean_metres = 1199.0
	game.fish = 7
	var total_before := Progression.get_stat("runner_distance_total")
	game.step(0.25)
	var record := RunnerDailyChallenge.summary(SaveManager.data, context)
	check("real terminal movement caps at 1200 metres", is_equal_approx(game.player.distance, 1200.0))
	check("terminal tick completes daily and disables input", game._daily_completed and game._dead and not game.running
		and game.player.state == RunnerPlayer.State.DEAD and not game.player._input_enabled)
	check("terminal result is finite completed daily", record.completed and record.attempts == 1 and record.best_distance == 1200.0)
	check("daily activity still counts actual cumulative distance", is_equal_approx(Progression.get_stat("runner_distance_total") - total_before, 1.0))
	check("daily activity never contaminates ordinary best or clean best", Progression.runner_best_distance() == 700.0
		and Progression.get_stat("runner_best_clean_distance") == 600.0 and Progression.runner_high_score() == 500)
	check("successful daily earns collected fish plus Day-1 play streak bonus", Progression.get_fish() == 7 + 25
		and game._pending_results.fish_banked == 7 and game._pending_results.mission_rewards.fish == 0
		and int(game._pending_results.get("play_streak", {}).get("daily_fish", 0)) == 25)
	check("successful daily saves one terminal transaction", writes == 1 and not SaveManager._dirty)
	check("daily completion bypasses endless leaderboard", LeaderboardClient.submitted.is_empty())
	check("success starts completion lifecycle, not fabricated death", game.events == ["runner_daily_completed"])
	var saved := SaveManager.data.duplicate(true)
	var score := game._score
	game._finish_run(true)
	game.step(5.0)
	check("stalled completion frame cannot skip success hold", not game._pending_results.is_empty()
		and is_equal_approx(game._catch_elapsed, 0.05))
	for tick: int in 10:
		game.step(0.05)
	check("success exposes one result after its hold", game.events == ["runner_daily_completed", "runner_results_ready"]
		and game._pending_results.is_empty())
	game._finish_run(false)
	game.step(0.1)
	check("duplicate terminal callbacks never resettle or change score", writes == 1 and SaveManager.data == saved
		and game._score == score and game.player.distance == 1200.0
		and game.events.count("runner_results_ready") == 1)
	_dispose(game)

func _test_daily_settlement_and_retry() -> void:
	_reset_save()
	var context := RunnerDailyChallenge.for_day("2026-10-20")
	SaveManager.data = RunnerDailyChallenge.record_result(SaveManager.data, context, 200.0, 100, 1, false)
	SaveManager.data[CosmeticTarget.SAVE_KEY] = "hat_beanie"
	var game := _fixture(context, true)
	check("daily feedback snapshots same-day distance rather than endless best", game._feedback.target_model().best_distance == 200.0)
	game.player.distance = 432.5
	game.fish = 7
	game._score = 12345.0
	game._finish_run(false)
	var result := game._pending_results.duplicate(true)
	check("failed daily keeps genuine failure path", not game._daily_completed and result.run_mode.id == "daily"
		and not result.run_mode.completed and game.events == ["runner_death"])
	check("daily score compares against previous same-day score", result.best == 100 and result.is_new_best)
	check("daily receipt uses frozen previous distance", result.feedback.best_distance == 200.0
		and is_equal_approx(result.feedback.distance_delta, 232.5))
	check("daily still completes existing mission board once", result.mission_rewards.fish == RunnerMissions.STAR_FISH
		and result.mission_rewards.xp == RunnerMissions.STAR_XP and result.mission_rewards.stars == 1)
	check("actual banked reward separates mission award and play streak from collected fish", result.fish_banked == 7
		and Progression.get_fish() == RunnerMissions.STAR_FISH + 7 + 25)
	check("target gap is captured after real awards", result.cosmetic_target.id == "hat_beanie"
		and result.cosmetic_target.balance == 57 and result.cosmetic_target.remaining == 293)
	check("daily end leaves endless high score and distance intact", Progression.runner_high_score() == 500
		and Progression.runner_best_distance() == 700.0)
	check("daily board and result bank with one save", writes == 1 and not SaveManager._dirty)
	var banked := SaveManager.data.duplicate(true)
	game._finish_run(false)
	check("reentrant death cannot duplicate board or currency", writes == 1 and SaveManager.data == banked)
	SaveManager.data = {}
	SaveManager.load_save()
	var persisted := RunnerDailyChallenge.summary(SaveManager.data, context)
	check("daily record and complete reward survive disk reload", persisted.best_score == 12345
		and persisted.best_distance == 432.5 and persisted.attempts == 2 and not persisted.completed
		and Progression.get_fish() == 57 and SaveManager.data[RunnerMissions.SAVE_KEY_STARS] == 1)
	# Camp can have resolved tomorrow in the singleton while an old daily stays
	# open. Warm retry must preserve the scene's original route and record key.
	var global_context := Game.runner_daily_context.duplicate(true)
	Game.runner_daily_context = RunnerDailyChallenge.for_day("2026-10-21")
	game.restart()
	check("warm retry retains frozen daily context across date rollover", game.daily_context == context
		and (game.track as TrackProbe).reset_context == context and (game.track as TrackProbe).reset_count == 1)
	check("warm retry resumes immediately with cleared terminal state", game.running and not game._dead
		and not game._daily_completed and game._pending_results.is_empty() and game.player._input_enabled
		and game.player.distance == 0.0 and game.fish == 0 and game._score == 0.0)
	check("retry snapshots new same-day record", game._feedback.target_model().best_distance == 432.5)
	check("retry cannot reaward last board or insert tomorrow record", Progression.get_fish() == 57
		and RunnerDailyChallenge.summary(SaveManager.data, context).attempts == 2
		and RunnerDailyChallenge.summary(SaveManager.data, Game.runner_daily_context).attempts == 0)
	Game.runner_daily_context = global_context
	_dispose(game)

func _test_endless_settlement() -> void:
	_reset_save()
	var context := RunnerDailyChallenge.for_day("2026-10-20")
	SaveManager.data = RunnerDailyChallenge.record_result(SaveManager.data, context, 1200, 1000, 9, true)
	var daily_before: Dictionary = SaveManager.data[RunnerDailyChallenge.SAVE_KEY].duplicate(true)
	var game := _fixture({})
	check("endless feedback chooses ordinary prior best", game._feedback.target_model().best_distance == 700.0)
	game.player.distance = 899.0
	game.clean_metres = 300.0
	game._begin_activity_tick(0.1)
	game.player.tick(0.1, 10.0)
	game._commit_activity_tick()
	check("ordinary activity updates its distance record", Progression.runner_best_distance() == 900.0)
	game._score = 2000.0
	game.fish = 3
	game._finish_run(false)
	var result := game._pending_results
	check("ordinary result keeps start-of-run target despite live stat update", result.feedback.best_distance == 700.0
		and result.feedback.distance_delta == 200.0 and result.best == 500)
	check("ordinary settlement updates its own score only", Progression.runner_high_score() == 2000
		and SaveManager.data[RunnerDailyChallenge.SAVE_KEY] == daily_before)
	check("ordinary completed run still submits exactly one score", LeaderboardClient.submitted == [{"mode": "runner", "course": "runner", "value": 2000}])
	check("ordinary receipt banks collected fish plus Day-1 play streak bonus", result.fish_banked == 3
		and Progression.get_fish() == 3 + 25 and writes == 1)
	game._finish_run(false)
	check("ordinary duplicate ending also remains idempotent", writes == 1 and LeaderboardClient.submitted.size() == 1)
	_dispose(game)

func _state() -> Dictionary:
	var value := SaveManager.default_save()
	value["fish"] = 100
	value[Merge.WALLET_KEY] = Merge.seed_wallet(100, L)
	return value

func _test_cloud_preferences_and_daily_records() -> void:
	var left := _state()
	var right := _state()
	right[CosmeticTarget.SAVE_KEY] = "hat_beanie"
	# Real disk migration must not fabricate a local clear on old clients.
	left.erase(CosmeticTarget.SAVE_KEY)
	left = SaveManager._merge_defaults(SaveManager.default_save(), left)
	check("legacy disk load preserves absent target", not left.has(CosmeticTarget.SAVE_KEY))
	var merged := Merge.reconcile(left, right)
	check("legacy absent preference can recover cloud target", merged.ok and merged.progress.get(CosmeticTarget.SAVE_KEY) == "hat_beanie")
	left[CosmeticTarget.SAVE_KEY] = ""
	merged = Merge.reconcile(left, right)
	check("explicit local clear wins over cloud target", merged.ok and merged.progress.get(CosmeticTarget.SAVE_KEY) == "")
	left[CosmeticTarget.SAVE_KEY] = "scarf_red"
	merged = Merge.reconcile(left, right)
	check("explicit local target wins over different cloud target", merged.ok and merged.progress.get(CosmeticTarget.SAVE_KEY) == "scarf_red")
	right["unlocked_cosmetics"].append("scarf_red")
	merged = Merge.reconcile(left, right)
	check("merged ownership clears now-owned target", merged.ok and merged.progress.get(CosmeticTarget.SAVE_KEY) == "")
	for invalid: Variant in ["retired_item", "body_classic", 42, {"id": "hat_beanie"}]:
		left[CosmeticTarget.SAVE_KEY] = invalid
		merged = Merge.reconcile(left, right)
		check("invalid or free preference safely clears %s" % str(invalid), merged.ok and merged.progress.get(CosmeticTarget.SAVE_KEY) == "")
	var context := RunnerDailyChallenge.for_day("2026-10-20")
	left = RunnerDailyChallenge.record_result(_state(), context, 1200, 800, 3, true)
	right = RunnerDailyChallenge.record_result(_state(), context, 900, 1000, 8, false)
	left["runner_high_score"] = 2500
	right["runner_high_score"] = 2000
	var original_left := left.duplicate(true)
	var original_right := right.duplicate(true)
	merged = Merge.reconcile(left, right)
	var daily := RunnerDailyChallenge.summary(merged.progress, context)
	check("daily cloud merge preserves independent bests and completion", merged.ok and daily.completed
		and daily.best_distance == 1200 and daily.best_score == 1000 and daily.best_fish == 8 and daily.attempts == 1)
	check("daily sync neither pays nor replaces ordinary high score", merged.progress.fish == 100 and merged.progress.runner_high_score == 2500)
	var repeated := Merge.reconcile(merged.progress, right)
	check("repeated daily sync is idempotent and pure", repeated.ok and repeated.progress == merged.progress
		and left == original_left and right == original_right)

func _test_historical_wallet_signature() -> void:
	var legacy := {"fish": 100, "xp": 100}
	check("historical wallet signature remains byte-compatible", Merge._signature(legacy) == OLD_SIGNATURE)
	var migrated := legacy.duplicate(true)
	migrated[CosmeticTarget.SAVE_KEY] = "hat_beanie"
	migrated[RunnerGuidance.SAVE_KEY] = {"started": true, "step": 3, "skipped": false}
	migrated = RunnerDailyChallenge.record_result(migrated, RunnerDailyChallenge.for_day("2026-10-20"), 1200, 900, 5, true)
	migrated[RunnerDailyChallenge.PLAY_STREAK_SAVE_KEY] = RunnerDailyChallenge.record_play_streak(migrated, "2026-10-20")["state"]
	check("new non-economic preferences and records preserve historical hash", Merge._signature(migrated) == OLD_SIGNATURE
		and Merge._signature(JSON.parse_string(JSON.stringify(migrated))) == OLD_SIGNATURE)
	var wallet := Merge.seed_wallet(100, L)
	wallet.credits[A] = 25
	wallet.legacy_sources = [OLD_SIGNATURE]
	var earned := {"fish": 125, "xp": 100}
	earned[Merge.WALLET_KEY] = wallet
	var forward := Merge.reconcile(earned, migrated)
	var backward := Merge.reconcile(migrated, earned)
	check("pre-feature wallet ancestry remains recognized both directions", forward.ok and backward.ok
		and forward.wallet_policy == "known_legacy_ancestor" and backward.wallet_policy == "known_legacy_ancestor")
	if forward.ok and backward.ok:
		check("optional state never regrants historical earnings", forward.progress.fish == 125 and backward.progress.fish == 125
			and forward.progress[Merge.WALLET_KEY] == wallet and backward.progress[Merge.WALLET_KEY] == wallet)
		var repeated := Merge.reconcile(forward.progress, migrated)
		check("replayed migrated ancestor cannot duplicate currency", repeated.ok and repeated.progress == forward.progress)

func _saved() -> void:
	writes += 1

func check(label: String, ok: bool) -> void:
	if ok:
		passed += 1
	else:
		failed += 1
		push_error("[runner-one-more-run] " + label)
