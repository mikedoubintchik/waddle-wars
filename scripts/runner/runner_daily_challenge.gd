class_name RunnerDailyChallenge
extends RefCounted
## Offline runner daily identity and record model. No SaveManager, Game, rewards
## or legacy race-daily dependencies. Callers own disk/cloud writes and finish.
## Device UTC selects a course, not trusted competitive time. A started context
## is immutable by convention; retries reuse it even after midnight/clock edits.

const RULES_VERSION: int = 1
const TARGET_DISTANCE: float = 1200.0
const SAVE_KEY: String = "runner_daily_records"
const HISTORY_LIMIT: int = 14
const RULES_TEXT: String = "1,200 m · Static hazards · Unlimited tries"
const CLOCK_NOTE: String = "Uses your device's UTC date"


static func for_day(utc_day: String = "") -> Dictionary:
	var day := utc_day
	if day.is_empty():
		day = Time.get_date_string_from_system(true)
	if not _valid_day(day):
		return {}
	var id := "runner-daily-v%d:%s" % [RULES_VERSION, day]
	# Defined 31-bit FNV-1a variant; never platform/process String.hash().
	var seed_value: int = 2166136261 & 0x7fffffff
	for byte: int in id.to_utf8_buffer():
		seed_value = ((seed_value ^ byte) * 16777619) & 0x7fffffff
	return {
		"id": id, "day": day, "rules_version": RULES_VERSION,
		"seed": seed_value, "target_distance": TARGET_DISTANCE,
		"static_hazards": true, "route_version": 1,
	}


static func for_timestamp(unix_seconds: int) -> Dictionary:
	if unix_seconds < 0:
		return {}
	return for_day(Time.get_date_string_from_unix_time(unix_seconds))


## Reject changed/unknown rule versions rather than silently reinterpret a run.
static func is_valid_context(value: Variant) -> bool:
	if not value is Dictionary or not value.get("day") is String:
		return false
	var canonical := for_day(value["day"])
	if canonical.is_empty():
		return false
	for key: String in canonical:
		if not value.has(key) or typeof(value[key]) != typeof(canonical[key]) \
				or value[key] != canonical[key]:
			return false
	return true


static func summary(save: Dictionary, context: Dictionary = {}) -> Dictionary:
	var selected := for_day() if context.is_empty() else context.duplicate(true)
	var valid := is_valid_context(selected)
	var record: Dictionary = {}
	if valid:
		record = merge_records(save.get(SAVE_KEY, {}), {}).get(selected["id"], {})
	return {
		"available": valid, "title": "Daily Trail",
		"id": selected.get("id", "") if valid else "",
		"day": selected.get("day", "") if valid else "",
		"target_distance": TARGET_DISTANCE,
		"best_distance": float(record.get("best_distance", 0.0)),
		"best_score": int(record.get("best_score", 0)),
		"best_fish": int(record.get("best_fish", 0)),
		"completed": bool(record.get("completed", false)),
		"attempts": int(record.get("attempts", 0)),
		"rules_text": RULES_TEXT,
		"clock_note": CLOCK_NOTE if valid else "Check your device date to play",
	}


## Returns a deep copy; does not award currency or alter ordinary-run records.
## Each best is an independent maximum, not metrics from a fabricated single run.
static func record_result(save: Dictionary, context: Dictionary, distance: float,
		score: int, fish: int, completed: bool) -> Dictionary:
	var result := save.duplicate(true)
	if not is_valid_context(context) or not is_finite(distance) or distance < 0.0 \
			or score < 0 or score > 1000000000 or fish < 0 or fish > 1000000:
		return result
	var records := merge_records(save.get(SAVE_KEY, {}), {})
	var id := String(context["id"])
	var record: Dictionary = records.get(id, _empty_record(context))
	record["best_distance"] = maxf(float(record["best_distance"]),
			minf(distance, TARGET_DISTANCE))
	record["best_score"] = maxi(int(record["best_score"]), score)
	record["best_fish"] = maxi(int(record["best_fish"]), fish)
	record["completed"] = bool(record["completed"]) or (completed and distance >= TARGET_DISTANCE)
	record["attempts"] = mini(int(record["attempts"]) + 1, 1000000)
	records[id] = record
	result[SAVE_KEY] = merge_records(records, {})
	return result


## Idempotent, commutative cloud reconciliation. Attempts use max (device count,
## not an additive cross-device total); no payout/streak can be replayed by merge.
static func merge_records(local: Variant, cloud: Variant) -> Dictionary:
	var result: Dictionary = {}
	for source: Variant in [local, cloud]:
		if not source is Dictionary:
			continue
		for key: Variant in source:
			if not key is String:
				continue
			var candidate := _validated_record(key, source[key])
			if candidate.is_empty():
				continue
			if not result.has(key):
				result[key] = candidate
				continue
			var previous: Dictionary = result[key]
			for field: String in ["best_distance", "best_score", "best_fish", "attempts"]:
				previous[field] = max(previous[field], candidate[field])
			previous["completed"] = bool(previous["completed"]) or bool(candidate["completed"])
	var ids: Array = result.keys()
	ids.sort()
	while ids.size() > HISTORY_LIMIT:
		result.erase(ids.pop_front())
	return result


static func _empty_record(context: Dictionary) -> Dictionary:
	return {
		"id": context["id"], "day": context["day"], "rules_version": RULES_VERSION,
		"best_distance": 0.0, "best_score": 0, "best_fish": 0,
		"completed": false, "attempts": 0,
	}


static func _validated_record(key: String, value: Variant) -> Dictionary:
	if not value is Dictionary or not value.get("day") is String:
		return {}
	var context := for_day(value["day"])
	if context.is_empty() or key != context["id"] or value.get("id") != key \
			or not _number(value.get("rules_version"), RULES_VERSION) \
			or int(value["rules_version"]) != RULES_VERSION:
		return {}
	for field: String in ["best_distance", "best_score", "best_fish", "attempts"]:
		var ceiling := TARGET_DISTANCE if field == "best_distance" else 1000000000.0
		if field == "best_fish" or field == "attempts":
			ceiling = 1000000.0
		if not _number(value.get(field), ceiling):
			return {}
		if field != "best_distance" and float(value[field]) != floorf(float(value[field])):
			return {}
	if not value.get("completed") is bool \
			or (value["completed"] and float(value["best_distance"]) < TARGET_DISTANCE):
		return {}
	var result := _empty_record(context)
	result["best_distance"] = float(value["best_distance"])
	for field: String in ["best_score", "best_fish", "attempts"]:
		result[field] = int(value[field])
	result["completed"] = value["completed"]
	return result


static func _number(value: Variant, ceiling: float) -> bool:
	return (value is int or value is float) and is_finite(float(value)) \
			and float(value) >= 0.0 and float(value) <= ceiling


static func _valid_day(day: String) -> bool:
	if day.length() != 10 or day.substr(4, 1) != "-" or day.substr(7, 1) != "-":
		return false
	for i: int in [0, 1, 2, 3, 5, 6, 8, 9]:
		if day.unicode_at(i) < 48 or day.unicode_at(i) > 57:
			return false
	var year := int(day.substr(0, 4))
	var month := int(day.substr(5, 2))
	var date := int(day.substr(8, 2))
	if year < 2020 or year > 2099 or month < 1 or month > 12:
		return false
	var days := [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
	if year % 4 == 0 and (year % 100 != 0 or year % 400 == 0):
		days[1] = 29
	return date >= 1 and date <= int(days[month - 1])
