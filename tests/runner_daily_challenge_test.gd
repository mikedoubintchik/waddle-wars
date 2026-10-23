extends Node
const Daily = preload("res://scripts/runner/runner_daily_challenge.gd")
var checks := 0
var failures := 0


func _ready() -> void:
	_test_identity_and_clock()
	_test_record_isolation_and_retry()
	_test_cloud_validation_and_bounds()
	print("[runner_daily_challenge] %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("[runner_daily_challenge] " + label)


func _test_identity_and_clock() -> void:
	var today := Daily.for_day("2026-10-20")
	check(today["seed"] == 1386759206 and today["id"] == "runner-daily-v1:2026-10-20",
			"stable versioned seed fixture")
	check(Daily.is_valid_context(today) and today["target_distance"] == 1200.0
			and today["static_hazards"], "finite static rules")
	check(today == Daily.for_day("2026-10-20"), "same day same complete identity")
	check(today["seed"] != Daily.for_day("2026-10-21")["seed"], "next day changes course")
	check(not Daily.for_day("2024-02-29").is_empty(), "Gregorian leap day")
	for day: String in ["2026-02-29", "2026-04-31", "2026-13-01", "2026-00-10",
			"2026-01-00", "2026-2-01", "2026-02-1x", "1970-01-01", "2100-01-01"]:
		check(Daily.for_day(day).is_empty(), "invalid date rejected " + day)
	check(Daily.for_timestamp(-1).is_empty() and Daily.for_timestamp(0).is_empty(),
			"uninitialized/backwards epoch clock unavailable")
	var midnight := int(Time.get_unix_time_from_datetime_string("2026-10-21T00:00:00"))
	check(Daily.for_timestamp(midnight - 1) == today, "UTC second before rollover")
	check(Daily.for_timestamp(midnight) == Daily.for_day("2026-10-21"), "UTC rollover")
	var frozen := today.duplicate(true)
	Daily.for_timestamp(midnight + 86400)
	Daily.for_timestamp(midnight - 86400 * 3)
	check(frozen == today, "clock forward/back does not mutate started day")
	for key: String in ["seed", "rules_version", "route_version", "target_distance"]:
		var bad := today.duplicate(true)
		bad[key] = 99
		check(not Daily.is_valid_context(bad), "changed context rejected " + key)
	var old_version := today.duplicate(true)
	old_version["rules_version"] = 2
	check(not Daily.summary({}, old_version)["available"], "unknown version unavailable")


func _test_record_isolation_and_retry() -> void:
	var day := Daily.for_day("2026-10-20")
	var original := {"fish": 500, "runner_best_score": 8800, "daily_streak": 12,
		"nested": {"owned": ["classic"]}}
	var before := original.duplicate(true)
	var first := Daily.record_result(original, day, 640.5, 900, 9, false)
	check(original == before and not original.has(Daily.SAVE_KEY), "input never mutated")
	check(first["fish"] == 500 and first["runner_best_score"] == 8800
			and first["daily_streak"] == 12, "currency/endless/race daily isolated")
	var view := Daily.summary(first, day)
	check(view["best_distance"] == 640.5 and view["best_score"] == 900
			and view["attempts"] == 1 and not view["completed"], "first failed run recorded")
	var second := Daily.record_result(first, day, 1250.0, 2100, 20, true)
	var retry := Daily.record_result(second, day, 100.0, 50, 2, false)
	view = Daily.summary(retry, day)
	check(view["best_distance"] == 1200.0 and view["best_score"] == 2100
			and view["best_fish"] == 20 and view["completed"] and view["attempts"] == 3,
			"unlimited retries retain completed best and clamp finish distance")
	check(Daily.summary(retry, Daily.for_day("2026-10-21"))["attempts"] == 0,
			"post-midnight retry credits frozen day only")
	var partial := Daily.record_result({}, day, 1199.0, 99, 1, true)
	check(not Daily.summary(partial, day)["completed"], "finish flag alone cannot complete")
	check(Daily.record_result(first, day, NAN, 1, 1, false) == first,
			"non-finite runtime distance rejected")
	check(Daily.record_result(first, day, -1.0, 1, 1, false) == first,
			"negative runtime distance rejected")
	check(Daily.record_result(first, {}, 20.0, 1, 1, false) == first,
			"missing context cannot store current-day result by accident")


func _test_cloud_validation_and_bounds() -> void:
	var day := Daily.for_day("2026-10-20")
	var a: Dictionary = Daily.record_result({}, day, 1200.0, 100, 12, true)[Daily.SAVE_KEY]
	var b: Dictionary = Daily.record_result({}, day, 600.0, 300, 5, false)[Daily.SAVE_KEY]
	var merged := Daily.merge_records(a, b)
	var record: Dictionary = merged[day["id"]]
	check(record["best_distance"] == 1200.0 and record["best_score"] == 300
			and record["best_fish"] == 12 and record["completed"], "independent maxima and finish OR")
	check(merged == Daily.merge_records(b, a), "merge commutative")
	check(merged == Daily.merge_records(merged, merged), "merge idempotent; no attempt replay")
	check(Daily.merge_records(null, [1, 2]).is_empty(), "malformed containers rejected")
	for bad_value: Variant in ["high", true, -1, NAN, INF, 1.5]:
		var bad := a.duplicate(true)
		bad[day["id"]]["best_score"] = bad_value
		check(Daily.merge_records(bad, {}).is_empty(), "invalid/noninteger score rejected " + str(bad_value))
	for key: String in ["day", "id", "rules_version", "best_distance", "completed", "attempts"]:
		var bad := a.duplicate(true)
		bad[day["id"]].erase(key)
		check(Daily.merge_records(bad, {}).is_empty(), "missing field rejected " + key)
	var wrong_version := a.duplicate(true)
	wrong_version[day["id"]]["rules_version"] = 2
	check(Daily.merge_records(wrong_version, {}).is_empty(), "unknown saved version rejected")
	var parsed: Variant = JSON.parse_string(JSON.stringify(a))
	check(Daily.merge_records(parsed, {}) == a, "JSON numeric conversion normalized")
	var many: Dictionary = {}
	for date: int in range(1, 21):
		many = Daily.record_result(many, Daily.for_day("2026-10-%02d" % date),
				float(date), date, 0, false)
	var history: Dictionary = many[Daily.SAVE_KEY]
	check(history.size() == 14 and not history.has(Daily.for_day("2026-10-06")["id"])
			and history.has(Daily.for_day("2026-10-07")["id"]), "latest14 dates retained")
	check(Daily.merge_records(history, a).size() == 14, "cloud merge retains bound")
