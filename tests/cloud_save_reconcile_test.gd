extends Node
## Isolated offline fixture: no live identity, provider or cloud requests.
const Merge = preload("res://scripts/save/cloud_save_reconciler.gd")
const Online = preload("res://scripts/network/leaderboard_client.gd")
var passed := 0
var failed := 0
const A := "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
const B := "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
const L := "cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc"

class SaveFailure extends "res://scripts/save/save_manager.gd":
	func _ready() -> void: pass
	func _write_cloud_state(_owner_hash: String, _value: Dictionary) -> bool: return false

class Client extends "res://scripts/network/leaderboard_client.gd":
	var requests: Array[Dictionary] = []
	func _ready() -> void: set_process(false)
	func can_sign_in() -> bool: return true
	func _dispatch_request(method: String, url: String, body: String, cb: Callable) -> void:
		requests.append({"method": method, "body": body, "callback": cb})

func _same_mission_row(actual: Variant, expected: Dictionary) -> bool:
	# Persistence stores targets/counts as floats. Require every key and exact value,
	# allowing only equivalent int/float representations of numeric fields.
	if not actual is Dictionary or actual.size() != expected.size():
		return false
	for key: Variant in expected:
		if not actual.has(key):
			return false
		var expected_value: Variant = expected[key]
		var actual_value: Variant = actual[key]
		if typeof(expected_value) in [TYPE_INT, TYPE_FLOAT]:
			if not typeof(actual_value) in [TYPE_INT, TYPE_FLOAT] or actual_value != expected_value:
				return false
		elif typeof(actual_value) != typeof(expected_value) or actual_value != expected_value:
			return false
	return true


func _same_wallet_ledger(actual: Dictionary, expected: Dictionary) -> bool:
	# Counter max-merge normalizes integers to floats. Preserve every ledger
	# field/key/value while allowing only equivalent numeric representations.
	var normalized := actual.duplicate(true)
	for field: String in ["credits", "debits", "purchases", "rewards"]:
		if not actual.get(field) is Dictionary or not expected.get(field) is Dictionary:
			return false
		if not _same_mission_row(actual[field], expected[field]):
			return false
		normalized[field] = expected[field]
	return _same_mission_row(normalized, expected)


func _test_wallet_ledger_comparison() -> void:
	var expected := Merge.seed_wallet(100, L)
	expected.credits[A] = 25
	var normalized := expected.duplicate(true)
	normalized.credits[A] = 25.0
	check("ledger comparison accepts identical int/float counter values",
		_same_wallet_ledger(normalized, expected))
	for field: String in ["credits", "debits", "purchases", "rewards", "lineage", "legacy_sources", "extra"]:
		var changed := normalized.duplicate(true)
		match field:
			"credits": changed.credits[A] = 26.0
			"debits": changed.debits[A] = 1.0
			"purchases": changed.purchases.hat_beanie = 1.0
			"rewards": changed.rewards["runner_board:2"] = 30.0
			"lineage": changed.lineage = A
			"legacy_sources": changed.legacy_sources.append(B)
			"extra": changed.future = true
		check("ledger comparison rejects changed " + field, not _same_wallet_ledger(changed, expected))
	var offset := normalized.duplicate(true)
	offset.credits[A] = 26.0
	offset.debits[A] = 1.0
	check("same wallet balance cannot hide changed economic counters",
		Merge.wallet_balance(offset) == Merge.wallet_balance(expected)
		and not _same_wallet_ledger(offset, expected))
	for invalid: Variant in ["25", true]:
		var changed := normalized.duplicate(true)
		changed.credits[A] = invalid
		check("ledger comparison rejects numeric lookalike type %d" % typeof(invalid),
			not _same_wallet_ledger(changed, expected))


func _test_mission_row_comparison() -> void:
	var expected := {"id": "fish_total", "target": 300, "progress": 300,
		"done": true, "param": "", "mult": 0}
	var persisted := expected.duplicate(true)
	persisted.target = 300.0
	persisted.progress = 300.0
	check("row comparison accepts exact numeric storage equivalence", _same_mission_row(persisted, expected))
	var changed := {"id": "jump_total", "target": 301, "progress": 301,
		"done": false, "param": "future", "mult": 1}
	for key: String in changed:
		var altered := persisted.duplicate(true)
		altered[key] = changed[key]
		check("row comparison detects changed " + key, not _same_mission_row(altered, expected))
	var missing := persisted.duplicate(true)
	missing.erase("id")
	check("row comparison rejects missing keys", not _same_mission_row(missing, expected))
	var extra := persisted.duplicate(true)
	extra.future = true
	check("row comparison rejects extra keys", not _same_mission_row(extra, expected))
	for invalid: Variant in ["300", true]:
		var malformed := persisted.duplicate(true)
		malformed.target = invalid
		check("row comparison rejects numeric lookalike type %d" % typeof(invalid),
			not _same_mission_row(malformed, expected))
	var future := expected.duplicate(true)
	future.future = "unchanged"
	var changed_future := future.duplicate(true)
	changed_future.future = "changed"
	check("row comparison detects unknown field changes", not _same_mission_row(changed_future, future))


func check(label: String, condition: bool) -> void:
	if condition: passed += 1
	else:
		failed += 1
		push_error("[cloud-reconcile] " + label)

func state(fish: int = 100) -> Dictionary:
	var s := SaveManager.default_save()
	s.fish = fish
	s[Merge.WALLET_KEY] = Merge.seed_wallet(fish, L)
	return s

func delta(s: Dictionary, amount: int, replica: String) -> Dictionary:
	var result := s.duplicate(true)
	result[Merge.WALLET_KEY] = Merge.change_wallet(result, amount, replica)
	result.fish = Merge.wallet_balance(result[Merge.WALLET_KEY])
	return result

func purchase(s: Dictionary, costs: Dictionary, replica: String) -> Dictionary:
	var result := s.duplicate(true)
	result[Merge.WALLET_KEY] = Merge.purchase_wallet(result, costs, replica)
	result.fish = Merge.wallet_balance(result[Merge.WALLET_KEY])
	result.unlocked_cosmetics.append_array(costs.keys())
	return result

func _ready() -> void:
	var identity := String(ProjectSettings.get_setting("application/config/custom_user_dir_name", ""))
	if not bool(ProjectSettings.get_setting("application/config/use_custom_user_dir", false)) or not identity.begins_with("waddle-wars-tests-"):
		push_error("cloud-reconcile requires isolated waddle-wars-tests-* user data")
		get_tree().quit(2)
		return
	_test_mission_row_comparison()
	_test_wallet_ledger_comparison()
	var saved := SaveManager.data.duplicate(true)
	var settings := SettingsManager.settings.duplicate(true)
	var left := delta(state(), 30, A)
	var right := delta(state(), 20, B)
	var merged := Merge.reconcile(left, right)
	check("concurrent credits retained once", merged.ok and merged.progress.fish == 150)
	for i in 20:
		merged = Merge.reconcile(merged.progress, right)
		check("repeat sync does not duplicate credits %d" % i, merged.progress.fish == 150)
	var spent := Merge.reconcile(delta(state(), -30, A), delta(state(), -20, B))
	check("concurrent distinct spends retained once", spent.progress.fish == 50)
	var same_item := Merge.reconcile(purchase(state(), {"hat_beanie": 40}, A), purchase(state(), {"hat_beanie": 40}, B))
	check("same item paid once across devices", same_item.progress.fish == 60 and same_item.progress.unlocked_cosmetics.count("hat_beanie") == 1)
	var debt: Dictionary = Merge.reconcile(delta(state(), -80, A), delta(state(), -70, B)).progress
	check("offline debt not minted into fish", debt.fish == 0)
	debt = delta(debt, 30, A)
	check("new income first repays debt", debt.fish == 0)
	debt = delta(debt, 30, A)
	check("only excess over debt spendable", debt.fish == 10)
	var old_a := {"fish": 100, "xp": 100, "unlocked_cosmetics": ["body_classic", "hat_a"], "achievements": {"one": true}, "stats": {"fish_total": 600}, "best_times": {"race": 70.0}}
	var old_b := {"fish": 9000, "xp": 200, "unlocked_cosmetics": ["body_classic", "hat_b"], "achievements": {"two": true}, "stats": {"fish_total": 9000}, "best_times": {"race": 60.0}}
	var ambiguous := Merge.reconcile(old_a, old_b)
	check("unrelated legacy histories defer without losing either balance", not ambiguous.ok and ambiguous.error == "ambiguous_legacy_wallet")
	old_b.unlocked_cosmetics.append("hat_a")
	old_b.achievements.one = true
	var original_a := old_a.duplicate(true)
	var original_b := old_b.duplicate(true)
	var legacy := Merge.reconcile(old_a, old_b)
	check("dominant legacy snapshot keeps its coherent wallet", legacy.progress.fish == 9000 and legacy.wallet_policy == "legacy_dominant")
	check("earned unlock union", legacy.progress.unlocked_cosmetics == ["body_classic", "hat_a", "hat_b"])
	check("earned achievements retained without reward emission", legacy.progress.achievements.one and legacy.progress.achievements.two and legacy.progress.xp == 200)
	check("best time min and monotonic statistic max", legacy.progress.best_times.race == 60 and legacy.progress.stats.fish_total == 9000)
	check("merge leaves inputs untouched", old_a == original_a and old_b == original_b)
	var earned_after_merge := delta(legacy.progress, 10, A)
	var lineage: String = earned_after_merge[Merge.WALLET_KEY].lineage
	for i in 20:
		earned_after_merge = Merge.reconcile(earned_after_merge, JSON.parse_string(JSON.stringify(original_b))).progress
		check("legacy replay preserves lineage and subsequent earned fish %d" % i, earned_after_merge.fish == 9010 and earned_after_merge[Merge.WALLET_KEY].lineage == lineage)
	var adopted: Dictionary = Merge.reconcile(SaveManager.default_save(), old_b).progress
	check("pristine adopts played balance", adopted.fish == 9000)
	adopted = delta(adopted, 25, A)
	check("failed first PUT followed by earnings preserves adopted ancestor", Merge.reconcile(adopted, old_b).progress.fish == 9025)
	var reward_a := state()
	reward_a[Merge.WALLET_KEY] = Merge.reward_wallet(reward_a, "runner_board:1", 120, A)
	reward_a.fish = 220
	var reward_b := state()
	reward_b[Merge.WALLET_KEY] = Merge.reward_wallet(reward_b, "runner_board:1", 120, B)
	reward_b.fish = 220
	check("same offline board reward credited once", Merge.reconcile(reward_a, reward_b).progress.fish == 220)
	var malformed := state()
	malformed[Merge.WALLET_KEY].credits[A] = -1
	check("negative ledger component rejected", not Merge.wallet_valid(malformed))
	malformed[Merge.WALLET_KEY].credits[A] = 1.5
	check("fractional ledger component rejected", not Merge.wallet_valid(malformed))
	var board_a := state()
	board_a.runner_mission_stars = 1
	board_a.runner_missions = [{"id": "jump_total", "target": 40, "progress": 10, "done": false, "param": "", "mult": 0}]
	var board_b := board_a.duplicate(true)
	board_b.runner_missions[0].progress = 25
	check("matching board progress retained not summed", Merge.reconcile(board_a, board_b).progress.runner_missions[0].progress == 25)
	board_b.runner_mission_stars = 2
	board_b.runner_missions[0].target = 60
	board_b.runner_missions[0].progress = 3
	check("higher-star board stays coherent", Merge.reconcile(board_a, board_b).progress.runner_missions[0].progress == 3)
	var split_a := state()
	split_a.runner_missions = [{"id": "a", "target": 1, "progress": 1, "done": true}, {"id": "b", "target": 1, "progress": 0, "done": false}]
	var split_b := state()
	split_b.runner_missions = [{"id": "a", "target": 1, "progress": 0, "done": false}, {"id": "b", "target": 1, "progress": 1, "done": true}]
	var split := Merge.reconcile(split_a, split_b)
	check("complementary partial board cannot skip star and reward", not split.ok and split.error == "ambiguous_mission_board")
	var seeded := delta(original_a, 5, A)
	check("first local wallet conversion records old snapshot ancestry", Merge.reconcile(seeded, original_a).progress.fish == 105)
	SaveManager.data = state()
	Progression.add_fish(40, "runner_board:4")
	Progression.add_fish(40, "runner_board:4")
	check("actual progression milestone hook grants once", SaveManager.data.fish == 140 and Progression.get_stat("fish_total") == 40)
	SaveManager.data = state()
	var daily_a := DailyChallenge.record_completion(65.0)
	var daily_left := SaveManager.data.duplicate(true)
	SaveManager.data = state()
	DailyChallenge.record_completion(60.0)
	check("actual daily reward reconciles once across saved replicas", Merge.reconcile(daily_left, SaveManager.data).progress.fish == 100 + daily_a.fish)
	_test_guidance_normalization()
	_test_guidance_reconciliation()
	_test_guidance_wallet_compatibility()
	_test_starter_pacing_reconciliation()
	_test_balanced_starter_ancestry()
	_test_guidance_storage()
	_test_storage(original_a, original_b)
	_test_client()
	_test_retry_and_pending()
	SaveManager.data = saved
	SettingsManager.settings = settings
	SaveManager.save_now()
	print("[cloud-reconcile] %d/%d passed" % [passed, passed + failed])
	get_tree().quit(1 if failed else 0)

func _without_guidance(value: Dictionary) -> Dictionary:
	var result := value.duplicate(true)
	result.erase("runner_guidance")
	return result

func _starter_fixture(legacy: bool) -> Array:
	return [
		{"id": "dist_total", "target": 8000 if legacy else 600, "progress": 1000.0, "done": false, "param": "", "mult": 0},
		{"id": "fish_total", "target": 300 if legacy else 20, "progress": 30.0, "done": false, "param": "", "mult": 0},
		{"id": "jump_total", "target": 40 if legacy else 5, "progress": 8.0, "done": false, "param": "", "mult": 0},
	]


func _test_starter_pacing_reconciliation() -> void:
	var old := state()
	old.runner_mission_stars = 0
	old.runner_missions = _starter_fixture(true)
	old.runner_high_score = 18000
	old.runner_biome_milestone = 2
	old.stats.runner_best_distance = 4100.0
	var current := old.duplicate(true)
	current.runner_missions = _starter_fixture(false)
	current.runner_missions[0].progress = 1400.0
	var old_before := old.duplicate(true)
	var current_before := current.duplicate(true)
	for reverse: bool in [false, true]:
		var result := Merge.reconcile(current if reverse else old, old if reverse else current)
		check("starter old/new merge succeeds in either direction %s" % reverse, result.ok)
		if not result.ok: continue
		check("starter merge preserves historical raw progress and calibrates exact targets %s" % reverse,
			result.progress.runner_missions[0].target == 600 and result.progress.runner_missions[0].progress == 1400
			and result.progress.runner_missions[1].target == 80 and result.progress.runner_missions[1].progress == 30
			and result.progress.runner_missions[2].target == 15 and result.progress.runner_missions[2].progress == 8)
		check("starter merge does not mark completion or grant rewards %s" % reverse,
			result.progress.runner_mission_stars == 0 and result.progress.fish == 100 and result.progress.xp == 0
			and not result.progress.runner_missions_next_run
			and result.progress.runner_missions.all(func(row: Dictionary) -> bool: return not row.done)
			and result.progress[Merge.WALLET_KEY] == old[Merge.WALLET_KEY])
		check("starter merge does not lower score or discover extra regions %s" % reverse,
			result.progress.runner_high_score == 18000 and result.progress.runner_biome_milestone == 2
			and result.progress.stats.runner_best_distance == 4100)
		var repeat := Merge.reconcile(result.progress, old)
		check("old starter replay idempotent %s" % reverse, repeat.ok and repeat.progress == result.progress)
	check("starter merge leaves inputs unchanged", old == old_before and current == current_before)
	var legacy := {"fish": 100, "xp": 100, "runner_mission_stars": 0, "runner_missions": _starter_fixture(true)}
	var migrated := legacy.duplicate(true)
	migrated.runner_missions = _starter_fixture(false)
	var legacy_signature := JSON.stringify(JSON.parse_string(JSON.stringify(legacy))).sha256_text()
	check("raw wallet signature remains pre-calibration compatible", Merge._signature(legacy) == legacy_signature)
	var forward := Merge.reconcile(legacy, migrated)
	var backward := Merge.reconcile(migrated, legacy)
	check("target-only migration of identical legacy snapshots is not ambiguous",
		forward.ok and backward.ok and forward.progress.fish == 100 and backward.progress.fish == 100)
	if forward.ok and backward.ok:
		check("target-only migration retains deterministic wallet lineage",
			forward.progress[Merge.WALLET_KEY] == backward.progress[Merge.WALLET_KEY])
	var earned := delta(legacy, 25, A)
	for ancestor: Dictionary in [legacy, migrated]:
		for reverse: bool in [false, true]:
			var joined := Merge.reconcile(ancestor if reverse else earned, earned if reverse else ancestor)
			check("old wallet ancestry accepts exact starter alias %s reverse %s" % [ancestor.runner_missions[0].target, reverse],
				joined.ok and joined.wallet_policy == "known_legacy_ancestor" and joined.progress.fish == 125
				and joined.progress[Merge.WALLET_KEY] == earned[Merge.WALLET_KEY])
	var unequal_wallet := migrated.duplicate(true)
	unequal_wallet.fish = 80
	var ambiguous := Merge.reconcile(legacy, unequal_wallet)
	check("calibration cannot resolve unrelated wallet ambiguity",
		not ambiguous.ok and ambiguous.error == "ambiguous_legacy_wallet")
	var split_old := old.duplicate(true)
	split_old.runner_missions[0].done = true
	split_old.runner_missions[1].done = true
	var split_new := current.duplicate(true)
	split_new.runner_missions[2].done = true
	ambiguous = Merge.reconcile(split_old, split_new)
	check("calibrated complementary rows retain completion ambiguity guard",
		not ambiguous.ok and ambiguous.error == "ambiguous_mission_board")
	var earned_board := old.duplicate(true)
	earned_board.runner_mission_stars = 1
	var higher := Merge.reconcile(current, earned_board)
	check("earned higher-star board retains exact historical targets",
		higher.ok and higher.progress.runner_mission_stars == 1 and higher.progress.runner_missions == earned_board.runner_missions)
	var mixed := old.duplicate(true)
	mixed.runner_missions[0].target = 600
	var mixed_result := Merge.reconcile(mixed, current)
	check("mixed target board is never normalized",
		mixed_result.ok and mixed_result.progress.runner_missions == mixed.runner_missions)
	var custom := old.duplicate(true)
	custom.runner_missions[1].target = 400
	var custom_result := Merge.reconcile(custom, current)
	check("custom target board is never normalized",
		custom_result.ok and custom_result.progress.runner_missions == custom.runner_missions)
	var all_done := old.duplicate(true)
	for row: Dictionary in all_done.runner_missions: row.done = true
	var historical := Merge.reconcile(all_done, current)
	check("all-done historical board is never rewritten",
		historical.ok and historical.progress.runner_missions == all_done.runner_missions)

	var earned_overflow := old.duplicate(true)
	for row: Dictionary in earned_overflow.runner_missions:
		row.done = true
		row.progress = float(row.target) + 123.0
	var overflow_join := Merge.reconcile(earned_overflow, earned_overflow.duplicate(true))
	check("all-earned historical rows keep original targets and raw counts",
		overflow_join.ok and overflow_join.progress.runner_missions == earned_overflow.runner_missions)


func _test_guidance_normalization() -> void:
	var empty := {"started": false, "step": 0, "skipped": false}
	check("runner defaults remain separate from race tutorial", SaveManager.default_save().runner_guidance == empty and not SaveManager.default_save().tutorial_complete)
	for value: Variant in [null, false, 3, "complete", [], {}]:
		check("invalid or absent guidance becomes unstarted %s" % str(value), Merge.normalize_runner_guidance(value) == empty)
	var step_cases: Array = [
		["JSON integer", 2.0, 2], ["fractional", 1.75, 1],
		["negative", -4, 0], ["too large", 99, 3], ["huge", 1.0e100, 3],
		["numeric string", "3", 0], ["boolean", true, 0], ["array", [3], 0],
		["dictionary", {"step": 3}, 0], ["not a number", NAN, 0],
		["infinity", INF, 0], ["negative infinity", -INF, 0],
	]
	for row: Array in step_cases:
		var normalized := Merge.normalize_runner_guidance({"step": row[1], "started": false, "skipped": false})
		check("guidance step sanitizes %s" % row[0], normalized.step is int and normalized.step == row[2] and normalized.started == (row[2] > 0) and not normalized.skipped)
		var loaded := SaveManager._merge_defaults(SaveManager.default_save(), {"runner_guidance": {"step": row[1]}})
		check("default migration safely sanitizes %s before numeric conversion" % row[0], loaded.runner_guidance == normalized)
	for value: Variant in [0, 1, "true", "false", [], {}]:
		check("guidance flags require booleans %s" % str(value), Merge.normalize_runner_guidance({"started": value, "skipped": value}) == empty)
	check("explicit started persists at first action", Merge.normalize_runner_guidance({"started": true}) == {"started": true, "step": 0, "skipped": false})
	check("skip implies enrollment without completion", Merge.normalize_runner_guidance({"started": false, "skipped": true}) == {"started": true, "step": 0, "skipped": true})
	var future := {"step": 2, "future": {"items": ["kept"]}}
	var normalized := Merge.normalize_runner_guidance(future)
	normalized.future.items.append("new")
	check("normalization preserves and deep-copies unknown fields", future == {"step": 2, "future": {"items": ["kept"]}} and normalized.future.items == ["kept", "new"])

func _test_guidance_reconciliation() -> void:
	var left := delta(state(), 30, A)
	left.xp = 40
	left.tutorial_complete = true
	left.unlocked_cosmetics.append("hat_a")
	left.achievements = {"earned_a": true}
	left.stats.fish_total = 700
	left.runner_missions = [{"id": "jump_total", "target": 40, "progress": 10, "done": false, "param": "", "mult": 0}]
	left.commerce = {"accounts": {"synthetic-guidance": {"entitlements": ["founder"]}}}
	left.future_progress = {"choice": "local"}
	var right := delta(state(), 20, B)
	right.xp = 80
	right.unlocked_cosmetics.append("hat_b")
	right.achievements = {"earned_b": true}
	right.stats.fish_total = 900
	right.runner_missions = [{"id": "jump_total", "target": 40, "progress": 25, "done": false, "param": "", "mult": 0}]
	right.commerce = {"accounts": {"other-account": {"entitlements": ["other"]}}}
	right.future_progress = {"choice": "cloud"}
	right.cloud_only = {"recover": true}
	var guide_pairs: Array = [
		[{"started": true, "step": 0, "skipped": false}, {"started": false, "step": 0, "skipped": false}, {"started": true, "step": 0, "skipped": false}],
		[{"started": true, "step": 1, "skipped": false}, {"started": true, "step": 2, "skipped": false}, {"started": true, "step": 2, "skipped": false}],
		[{"started": true, "step": 1, "skipped": false}, {"started": true, "step": 3, "skipped": false}, {"started": true, "step": 3, "skipped": false}],
		[{"started": true, "step": 2, "skipped": false}, {"started": true, "step": 0, "skipped": true}, {"started": true, "step": 2, "skipped": true}],
		[{"started": true, "step": 3, "skipped": false}, {"started": true, "step": 1, "skipped": true}, {"started": true, "step": 3, "skipped": true}],
		[{"started": "true", "step": "3", "skipped": 1}, {"started": false, "step": 2.75, "skipped": false}, {"started": true, "step": 2, "skipped": false}],
	]
	for index: int in guide_pairs.size():
		left.runner_guidance = guide_pairs[index][0]
		right.runner_guidance = guide_pairs[index][1]
		var left_original := left.duplicate(true)
		var right_original := right.duplicate(true)
		for reverse: bool in [false, true]:
			var a := right if reverse else left
			var b := left if reverse else right
			var baseline := Merge.reconcile(_without_guidance(a), _without_guidance(b))
			var result := Merge.reconcile(a, b)
			var label := "pair %d reverse %s" % [index, str(reverse)]
			check("guidance join succeeds " + label, result.ok)
			if not result.ok:
				continue
			check("guidance terminal and partial states never regress " + label, result.progress.runner_guidance == guide_pairs[index][2])
			check("guidance leaves wallet rewards cosmetics race missions and unknown data unchanged " + label, baseline.ok and _without_guidance(result.progress) == _without_guidance(baseline.progress) and result.progress.fish == 150 and result.progress.xp == 80)
			check("guidance does not upload entitlement caches " + label, not result.progress.has("commerce"))
			var repeat := Merge.reconcile(result.progress, b)
			check("guidance reconciliation is idempotent " + label, repeat.ok and repeat.progress == result.progress)
		check("guidance reconciliation leaves both inputs untouched %d" % index, left == left_original and right == right_original)
	left.runner_guidance = {"step": 1, "future_choice": "local", "future_local": {"value": 1}}
	right.runner_guidance = {"step": 2, "future_choice": "cloud", "future_cloud": {"value": 2}}
	var future_result := Merge.reconcile(left, right)
	check("guidance unknown fields retain local choice and absent cloud fields", future_result.ok and future_result.progress.runner_guidance == {"started": true, "step": 2, "skipped": false, "future_choice": "local", "future_local": {"value": 1}, "future_cloud": {"value": 2}})
	# Every guidance field remains independent of economic history: it cannot
	# resolve an ambiguous wallet or veto otherwise established XP dominance.
	for guide: Dictionary in [{"started": true}, {"step": 1}, {"step": 3}, {"skipped": true}]:
		var older := {"fish": 100, "xp": 100}
		var guided := {"fish": 80, "xp": 100, "runner_guidance": guide}
		var forward := Merge.reconcile(older, guided)
		var backward := Merge.reconcile(guided, older)
		check("guidance alone cannot choose an ambiguous wallet %s in either direction" % str(guide), not forward.ok and forward.error == "ambiguous_legacy_wallet" and not backward.ok and backward.error == "ambiguous_legacy_wallet")
		older.xp = 200
		forward = Merge.reconcile(older, guided)
		backward = Merge.reconcile(guided, older)
		check("guidance cannot override established wallet dominance %s in either direction" % str(guide), forward.ok and backward.ok and forward.progress.fish == 100 and backward.progress.fish == 100)
		if forward.ok and backward.ok:
			check("independent guidance still merges monotonically with dominant wallet %s" % str(guide), forward.progress.runner_guidance == Merge.normalize_runner_guidance(guide) and backward.progress.runner_guidance == Merge.normalize_runner_guidance(guide))

func _test_guidance_wallet_compatibility() -> void:
	# Frozen pre-feature ancestry fixture: Godot's JSON parse/stringify round trip
	# yields {"fish":100.0,"xp":100.0}, including the integral float suffixes.
	# The stored hash must keep matching when a migrated/new client adds guidance.
	var ancestor := {"fish": 100, "xp": 100}
	var ancestor_hash := "5b2117609015407258c940e370ad4b46ffc955a8bcdb45509eff0f4e85ad9b85"
	var previous_signature_json := JSON.stringify(JSON.parse_string(JSON.stringify(ancestor)))
	check("frozen ancestry fixture matches exact pre-feature signature algorithm", previous_signature_json.sha256_text() == ancestor_hash)
	check("pre-feature signature fixture remains compatible", Merge._signature(ancestor) == ancestor_hash)
	var seeded_before_feature := Merge.seed_wallet(100, L)
	seeded_before_feature.credits[A] = 25
	seeded_before_feature.legacy_sources = [ancestor_hash]
	var earned := {"fish": 125, "xp": 100, "runner_guidance": {"started": true, "step": 2, "skipped": false}}
	earned[Merge.WALLET_KEY] = seeded_before_feature
	var earned_original := earned.duplicate(true)
	for guide: Variant in [null, {"started": false, "step": 0, "skipped": false}, {"skipped": true}, {"step": 3}]:
		var migrated_ancestor := ancestor.duplicate(true)
		if guide != null:
			migrated_ancestor.runner_guidance = guide
		check("guidance state preserves old signature %s" % str(guide), Merge._signature(migrated_ancestor) == ancestor_hash)
		var forward := Merge.reconcile(earned, migrated_ancestor)
		var backward := Merge.reconcile(migrated_ancestor, earned)
		check("pre-existing ancestor is recognized in both directions %s" % str(guide), forward.ok and backward.ok and forward.wallet_policy == "known_legacy_ancestor" and backward.wallet_policy == "known_legacy_ancestor")
		if forward.ok and backward.ok:
			check("pre-existing ancestry preserves earned balance and exact wallet %s" % str(guide), forward.progress.fish == 125 and backward.progress.fish == 125 and forward.progress[Merge.WALLET_KEY] == seeded_before_feature and backward.progress[Merge.WALLET_KEY] == seeded_before_feature)
			var repeat := Merge.reconcile(forward.progress, migrated_ancestor)
			check("migrated ancestor replay remains idempotent %s" % str(guide), repeat.ok and repeat.progress == forward.progress)
	check("ancestry compatibility leaves original ledger untouched", earned == earned_original and ancestor == {"fish": 100, "xp": 100})

func _test_guidance_storage() -> void:
	var previous := SaveManager.data.duplicate(true)
	var legacy := state(470)
	legacy.erase("runner_guidance")
	legacy.erase(Merge.WALLET_KEY)
	legacy.tutorial_complete = true
	legacy.runner_high_score = 750
	legacy.stats.runner_distance_total = 2000.0
	legacy.stats.runner_best_distance = 900.0
	legacy.commerce = {"accounts": {"synthetic-guidance": {"entitlements": ["founder"]}}}
	legacy.future_progress = {"preserve": ["unknown"]}
	var expected_disk := legacy.duplicate(true)
	# This optional key has no integer default. The pre-feature loader already
	# retained its JSON float type, unlike defaulted integer keys such as fish.
	expected_disk.runner_high_score = 750.0
	SaveManager.data = legacy.duplicate(true)
	SaveManager.save_now()
	SaveManager.load_save()
	check("current pre-guidance save gains unstarted state without enrolling returning runner", SaveManager.data.runner_guidance == {"started": false, "step": 0, "skipped": false})
	check("current-save migration preserves every non-guidance field", _without_guidance(SaveManager.data) == expected_disk)
	var migrated_forward := Merge.reconcile(SaveManager.data, legacy)
	var migrated_backward := Merge.reconcile(legacy, SaveManager.data)
	check("migrated local and unchanged legacy cloud reconcile in both directions", migrated_forward.ok and migrated_backward.ok and migrated_forward.progress.fish == 470 and migrated_backward.progress.fish == 470)
	if migrated_forward.ok and migrated_backward.ok:
		check("default guidance migration preserves deterministic wallet lineage", migrated_forward.progress[Merge.WALLET_KEY] == migrated_backward.progress[Merge.WALLET_KEY] and migrated_forward.wallet_policy == "legacy_dominant" and migrated_backward.wallet_policy == "legacy_dominant")
	var malformed := legacy.duplicate(true)
	malformed.runner_guidance = {"started": "false", "step": 2.75, "skipped": "true", "future": {"preserved": true}}
	SaveManager.data = malformed.duplicate(true)
	SaveManager.save_now()
	SaveManager.load_save()
	check("disk load sanitizes guidance types and retains unknown fields", SaveManager.data.runner_guidance == {"started": true, "step": 2, "skipped": false, "future": {"preserved": true}})
	check("disk sanitization does not change race flag wallet entitlement or unknown data", _without_guidance(SaveManager.data) == expected_disk)
	SaveManager.data.runner_guidance = {"started": true, "step": 3, "skipped": true}
	SaveManager.save_now()
	SaveManager.load_save()
	check("completed and skipped state survives real save reload", SaveManager.data.runner_guidance == {"started": true, "step": 3, "skipped": true})
	var remote := state(510)
	remote.runner_guidance = {"started": false, "step": -10, "skipped": "true"}
	remote.commerce = {"accounts": {"foreign-account": {"entitlements": ["wrong"]}}}
	SaveManager.adopt_cloud_save(remote)
	check("legacy cloud adoption cannot regress completed or skipped local guidance", SaveManager.data.runner_guidance == {"started": true, "step": 3, "skipped": true})
	check("guidance adoption preserves existing wallet and entitlement adoption policies", SaveManager.data.fish == 510 and SaveManager.data[Merge.WALLET_KEY] == remote[Merge.WALLET_KEY] and SaveManager.data.commerce == legacy.commerce and not SaveManager.data.tutorial_complete)
	SaveManager.data = SaveManager.default_save()
	remote.runner_guidance = {"started": false, "step": 2.75, "skipped": false}
	SaveManager.adopt_cloud_save(remote)
	check("fresh cloud adoption sanitizes partial guidance", SaveManager.data.runner_guidance == {"started": true, "step": 2, "skipped": false})
	SaveManager.load_save()
	check("adopted partial guidance survives reload", SaveManager.data.runner_guidance == {"started": true, "step": 2, "skipped": false})
	SaveManager.data = previous
	SaveManager.save_now()

func _test_storage(local: Dictionary, remote: Dictionary) -> void:
	SaveManager.data = local.duplicate(true)
	check("first account claims unbound guest only", SaveManager.bind_cloud_owner("synthetic-cloud-a"))
	var result := SaveManager.reconcile_cloud_save("synthetic-cloud-a", remote, A)
	check("automatic local reconcile succeeds", result.ok and SaveManager.data.fish == 9000)
	var recovery := SaveManager._cloud_state("synthetic-cloud-a".sha256_text())
	check("both originals durable before replacement", recovery.originals.local.fish == 100 and recovery.originals.cloud.fish == 9000)
	check("originals exclude owner and commerce", not recovery.originals.local.has("_cloud_owner") and not recovery.originals.local.has("commerce"))
	check("different account cannot reconcile", not SaveManager.reconcile_cloud_save("synthetic-cloud-b", remote, A).ok)
	check("account switch creates independent local slot", SaveManager.bind_cloud_owner("synthetic-cloud-b") and SaveManager.data.fish == 0 and not SaveManager.data.achievements.has("one"))
	check("returning account restores its own working save", SaveManager.bind_cloud_owner("synthetic-cloud-a") and SaveManager.data.fish == 9000 and SaveManager.data.achievements.one)
	var failing := SaveFailure.new()
	add_child(failing)
	failing.data = SaveManager.data.duplicate(true)
	var unchanged := failing.data.duplicate(true)
	var blocked := failing.reconcile_cloud_save("synthetic-cloud-a", remote, A)
	check("failed backup cannot replace local progress", not blocked.ok and blocked.error == "backup_failed" and failing.data == unchanged)
	failing.free()
	check("owner marker never uploaded", not SaveManager.cloud_progress_snapshot(SaveManager.data).has("_cloud_owner"))

func _test_client() -> void:
	var client := Client.new()
	add_child(client)
	SettingsManager.set_setting("online", "display_name", "Legacy Guest")
	SettingsManager.set_setting("online", "public_handles", {})
	check("legacy guest handle survives empty scope map", client.custom_player_name() == "Legacy Guest")
	var guest_result: Array = []
	client.set_display_name("Snow Friend", func(ok: bool, body: Dictionary) -> void: guest_result.append([ok, body]))
	check("guest name stores locally without request", guest_result[0][0] and client.custom_player_name() == "Snow Friend" and client.requests.is_empty())
	client.signed_in = true
	client._token = "synthetic-token"
	client._auth_owner_id = "synthetic-name-a"
	check("guest handle not inherited by signed-in account", client.player_display_name() == "Penguin")
	var name_reply: Array = []
	client.set_display_name("Account A", func(ok: bool, body: Dictionary) -> void: name_reply.append([ok, body]))
	var old: Callable = client.requests[0].callback
	client._auth_generation += 1
	client._auth_owner_id = "synthetic-name-b"
	old.call(true, {"name": "Account A"})
	check("late name success cannot write another account", not name_reply[0][0] and client.custom_player_name().is_empty())
	client.requests.clear()
	client._load_public_name()
	check("new device fetches custom public profile", client.requests.size() == 1 and client.requests[0].method == "GET")
	client.requests[0].callback.call(true, {"name": "Cross Device"})
	check("profile fetch restores only explicit custom handle", client.player_display_name() == "Cross Device")
	client._profile_requested_generation = -1
	client.requests.clear()
	client._load_public_name()
	var stale_get: Callable = client.requests[0].callback
	client.set_display_name("Fresh Name", func(_ok: bool, _body: Dictionary) -> void: pass)
	client.requests[1].callback.call(true, {"name": "Fresh Name"})
	stale_get.call(true, {"name": "Stale Name"})
	check("older profile read cannot undo a new chosen name", client.player_display_name() == "Fresh Name")
	client.requests.clear()
	client._synced_this_session = false
	client.cloud_sync_error = false
	var before := SaveManager.data.duplicate(true)
	client._on_auth_changed_sync()
	check("sync begins with revision-capable pull", client.requests.size() == 1 and client.requests[0].method == "GET")
	client.requests[0].callback.call(true, {"exists": false})
	check("unsupported server never mutates active save or uploads", SaveManager.data == before and client.requests.size() == 1 and client.cloud_sync_status() == "unavailable")
	check("chooser permanently inactive", not client.has_cloud_save_conflict() and not client.resolve_cloud_save_conflict(true))
	client.free()

func _test_retry_and_pending() -> void:
	SaveManager.data = SaveManager.default_save()
	var client := Client.new()
	add_child(client)
	client.signed_in = true
	client._token = "synthetic-token"
	client._auth_owner_id = "synthetic-retry-owner"
	client._on_auth_changed_sync()
	var reply := {"exists": true, "sync_protocol": 2, "revision": A, "data": JSON.stringify({"fish": 500, "xp": 20})}
	client.requests[0].callback.call(true, reply)
	check("pristine first pull starts conditional PUT", client.requests.size() == 2 and SaveManager.data.fish == 500)
	client.requests[1].callback.call(false, {"error": "network"})
	SaveManager.set_value("fish", 525)
	client.cloud_sync_error = false
	client._on_auth_changed_sync()
	client.requests[2].callback.call(true, reply)
	check("failed PUT retry preserves real local earnings", client.requests.size() == 4 and JSON.parse_string(client.requests[3].body).progress.fish == 525)
	client.requests[3].callback.call(true, {"sync_protocol": 2, "revision": B})
	check("only revision acknowledgement marks cloud saved", client.cloud_sync_status() == "saved")
	client.free()
	SaveManager.data = SaveManager.default_save()
	SaveManager.data.fish = 100
	client = Client.new()
	add_child(client)
	client.signed_in = true
	client._token = "synthetic-token"
	client._auth_owner_id = "synthetic-ambiguous-owner"
	client._on_auth_changed_sync()
	client.requests[0].callback.call(true, {"exists": true, "sync_protocol": 2, "revision": A, "data": JSON.stringify({"fish": 9000})})
	check("ambiguous legacy does not upload or reduce active fish", client.requests.size() == 1 and SaveManager.data.fish == 100 and client.cloud_sync_status() == "pending")
	var recovery := SaveManager._cloud_state(client._auth_owner_id.sha256_text())
	check("ambiguous originals both durable", recovery.originals.local.fish == 100 and recovery.originals.cloud.fish == 9000)
	client._on_auth_changed_sync()
	check("ambiguous state does not poll-loop", client.requests.size() == 1 and client._cloud_retry_timer < 0)
	client.notify_save_written()
	check("meaningful local save permits bounded retry", not client.cloud_sync_error)
	client.free()


func _test_balanced_starter_ancestry() -> void:
	var pacing = load("res://scripts/runner/runner_mission_pacing.gd")
	for stars: int in [0, 1, 2]:
		for action: String in (["jump_total"] if stars == 0 else ["jump_total", "slide_total", "lane_total"]):
			var balanced: Array = pacing.starter_board(stars, PackedStringArray())
			balanced[2].id = action
			var targets: Array = pacing._targets(stars, action, pacing.CURRENT_VERSION)
			for index: int in 3: balanced[index].target = targets[index]
			for version: int in [1, 2, 3, 4]:
				if pacing._targets(stars, action, version).is_empty(): continue
				var ancestor := {"fish": 100, "xp": 100, "runner_mission_stars": stars,
					"runner_missions": pacing.starter_alias(balanced, stars, version),
					"runner_progression_pacing_version": version}
				ancestor.runner_missions[0].progress = 230.0
				ancestor.runner_missions[1].progress = ancestor.runner_missions[1].target
				ancestor.runner_missions[1].done = true
				ancestor.runner_missions[2].progress = 3.0
				var migrated := ancestor.duplicate(true)
				migrated.runner_missions = pacing.normalize_starter(ancestor.runner_missions, stars)
				migrated.runner_progression_pacing_version = pacing.CURRENT_VERSION
				for seed_after: bool in [false, true]:
					var ledger_owner := delta(migrated if seed_after else ancestor, 25, A)
					for reverse: bool in [false, true]:
						var older := ancestor if seed_after else migrated
						var joined := Merge.reconcile(older if reverse else ledger_owner,
							ledger_owner if reverse else older)
						check("four-version ancestry retains wallet %d/%s/%d/%s/%s" % [stars, action, version, seed_after, reverse],
							joined.ok and joined.wallet_policy == "known_legacy_ancestor"
							and joined.progress.fish == 125
							and joined.progress[Merge.WALLET_KEY] == ledger_owner[Merge.WALLET_KEY])
						if joined.ok:
							check("cloud calibration preserves earned row original target and counts",
								_same_mission_row(joined.progress.runner_missions[1], ancestor.runner_missions[1])
								and joined.progress.runner_missions[0].progress == 230
								and joined.progress.runner_missions[2].progress == 3)
				var ledger_owner := delta(ancestor, 25, A)
				for mutation: String in ["fish", "xp", "unknown_marker", "custom_goal", "extra_field"]:
					var unrelated := migrated.duplicate(true)
					match mutation:
						"fish": unrelated.fish = 99
						"xp": unrelated.xp = 101
						"unknown_marker": unrelated.runner_progression_pacing_version = pacing.CURRENT_VERSION + 1
						"custom_goal": unrelated.runner_missions[2].target = 999
						"extra_field": unrelated.runner_missions[2].future = true
					check("starter alias never discards unrelated field " + mutation,
						not Merge._known_ancestor(ledger_owner[Merge.WALLET_KEY], unrelated))
	_test_slide_calibration_cloud_progress()


func _test_slide_calibration_cloud_progress() -> void:
	var old := {"fish": 100, "xp": 120, "runner_mission_stars": 1,
		"runner_progression_pacing_version": 3, "runner_missions": [
			{"id": "dist_total", "target": 1200, "progress": 1200, "done": true, "param": "", "mult": 0},
			{"id": "fish_total", "target": 150, "progress": 150, "done": true, "param": "", "mult": 0},
			{"id": "slide_total", "target": 15, "progress": 9, "done": false, "param": "", "mult": 0},
		]}
	for marker: Variant in [5, 4.5, -1, "invalid", "3", null, true]:
		var unknown := old.duplicate(true)
		unknown.runner_progression_pacing_version = marker
		check("cloud calibration rejects unknown pacing marker %s" % str(marker),
			not Merge._known_pacing_marker(unknown)
			and Merge._starter_board(unknown) == old.runner_missions)
	var left := delta(old, 25, A)
	var right := left.duplicate(true)
	right.runner_progression_pacing_version = 4
	right.runner_missions[2].target = 6
	right.runner_missions[2].progress = 4
	for reverse: bool in [false, true]:
		var joined := Merge.reconcile(right if reverse else left, left if reverse else right)
		if joined.ok:
			print("[cloud-reconcile] slide calibration reverse=%s target=%s progress=%s done=%s stars=%s fish=%s xp=%s credit_type=%s expected_credit_type=%s raw_wallet_equal=%s semantic_wallet_equal=%s" % [
				reverse, joined.progress.runner_missions[2].target, joined.progress.runner_missions[2].progress,
				joined.progress.runner_missions[2].done, joined.progress.runner_mission_stars,
				joined.progress.fish, joined.progress.xp, typeof(joined.progress[Merge.WALLET_KEY].credits[A]),
				typeof(left[Merge.WALLET_KEY].credits[A]), joined.progress[Merge.WALLET_KEY] == left[Merge.WALLET_KEY],
				_same_wallet_ledger(joined.progress[Merge.WALLET_KEY], left[Merge.WALLET_KEY])])
		check("v3/v4 slide merge retains raw clears above lowered target, never grants rewards",
			joined.ok and joined.progress.runner_missions[2].id == "slide_total"
			and joined.progress.runner_missions[2].target == 6
			and joined.progress.runner_missions[2].progress == 9
			and not joined.progress.runner_missions[2].done
			and joined.progress.runner_mission_stars == 1 and joined.progress.fish == 125
			and joined.progress.xp == 120 and Merge.wallet_valid(joined.progress)
			and _same_wallet_ledger(joined.progress[Merge.WALLET_KEY], left[Merge.WALLET_KEY]))
	# Keep another row unfinished so this remains a recognized active board;
	# already-earned15 slides must never be rewritten to six.
	left.runner_missions[0].done = false
	left.runner_missions[0].progress = 500
	right.runner_missions[0] = left.runner_missions[0].duplicate(true)
	left.runner_missions[2].done = true
	left.runner_missions[2].progress = 15
	for reverse: bool in [false, true]:
		var joined := Merge.reconcile(right if reverse else left, left if reverse else right)
		check("v3 earned slide target/count survive v4 merge in either direction",
			joined.ok and joined.progress.runner_missions[2].target == 15
			and joined.progress.runner_missions[2].progress == 15
			and joined.progress.runner_missions[2].done and joined.progress.fish == 125)
	# Distinct actions are distinct boards, even with the same star count.
	var lanes := right.duplicate(true)
	lanes.runner_missions[2].id = "lane_total"
	lanes.runner_missions[2].target = 50
	lanes.runner_missions[2].progress = 40
	var joined := Merge.reconcile(right, lanes)
	check("new lane board cannot donate lane progress to a retained slide board",
		joined.ok and joined.progress.runner_missions[2].id == "slide_total"
		and joined.progress.runner_missions[2].progress == 4)
