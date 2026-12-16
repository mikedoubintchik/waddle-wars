class_name RunnerDailyChallenge
extends RefCounted
## Offline runner daily identity and record model. No SaveManager, Game, rewards
## or legacy race-daily dependencies. Callers own disk/cloud writes and finish.
## Device UTC selects a course, not trusted competitive time. A started context
## is immutable by convention; retries reuse it even after midnight/clock edits.

const RULES_VERSION: int = 2
const TARGET_DISTANCE: float = 1200.0
const SAVE_KEY: String = "runner_daily_records"
const PLAY_STREAK_SAVE_KEY: String = "runner_play_streak"
const HISTORY_LIMIT: int = 14
const RULES_TEXT: String = "1,200 m · Static hazards · Unlimited tries"
const CLOCK_NOTE: String = "Uses your device's UTC date"
const PLAY_STREAK_DAILY_FISH: Array[int] = [25, 40, 60, 80, 100, 125, 150]
const PLAY_STREAK_MILESTONES: Array[Dictionary] = [
	{"day": 7, "fish": 200, "cosmetic_id": "", "label": "7-Day Streak Bonus"},
	{"day": 14, "fish": 350, "cosmetic_id": "trail_frost_comet", "label": "Frost Comet Trail"},
	{"day": 30, "fish": 600, "cosmetic_id": "trail_royal_aurora", "label": "Starlight Crown Trail"},
]


## Historical version is explicit for record validation and frozen retries only.
## Ordinary new starts omit it and always receive the current rules.
static func for_day(utc_day: String = "", rules_version: int = RULES_VERSION) -> Dictionary:
	var day := utc_day
	if day.is_empty():
		day = Time.get_date_string_from_system(true)
	if not _valid_day(day) or rules_version not in [1, RULES_VERSION]:
		return {}
	var id := "runner-daily-v%d:%s" % [rules_version, day]
	# Defined 31-bit FNV-1a variant; never platform/process String.hash().
	var seed_value: int = 2166136261 & 0x7fffffff
	for byte: int in id.to_utf8_buffer():
		seed_value = ((seed_value ^ byte) * 16777619) & 0x7fffffff
	var context := {
		"id": id, "day": day, "rules_version": rules_version,
		"seed": seed_value, "target_distance": TARGET_DISTANCE,
		"static_hazards": true, "route_version": rules_version,
	}
	if rules_version == 2:
		# UTC epoch-day rotation guarantees three consecutive dates differ.
		var epoch_day := int(Time.get_unix_time_from_datetime_string(day + "T00:00:00") / 86400)
		var variant := posmod(epoch_day, 3)
		context["variant_id"] = ["ridge", "switchback", "ramp"][variant]
		context["biome"] = [0, 1, 3][variant] # RunnerTrack.Day, Dusk, Night.
	return context


static func starting_biome(context: Dictionary) -> int:
	return int(context.get("biome", 0)) if is_valid_context(context) else 0


static func variant_description(context: Dictionary) -> Dictionary:
	if not is_valid_context(context):
		return {"name": "", "hint": ""}
	match String(context.get("variant_id", "")):
		"ridge":
			return {"name": "Ridge Trail", "hint": "Daylight ridges · Jump for bonus fish"}
		"switchback":
			return {"name": "Switchback Trail", "hint": "Dusk turns · Follow the fish between lanes"}
		"ramp":
			return {"name": "Ramp Trail", "hint": "Aurora ramps · Launch for bonus fish"}
	return {"name": "Classic Trail", "hint": "Daylight course · Static hazards"}


static func for_timestamp(unix_seconds: int) -> Dictionary:
	if unix_seconds < 0:
		return {}
	return for_day(Time.get_date_string_from_unix_time(unix_seconds))


## Reject changed/unknown rule versions rather than silently reinterpret a run.
static func is_valid_context(value: Variant) -> bool:
	if not value is Dictionary or not value.get("day") is String:
		return false
	if not value.get("rules_version") is int:
		return false
	var canonical := for_day(value["day"], int(value["rules_version"]))
	if canonical.is_empty() or value.size() != canonical.size():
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
	var description := variant_description(selected)
	if valid:
		record = merge_records(save.get(SAVE_KEY, {}), {}).get(selected["id"], {})
	return {
		"available": valid, "title": "Daily Trail",
		"variant_name": description["name"], "variant_hint": description["hint"],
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
	ids.sort_custom(func(a: String, b: String) -> bool:
		if result[a]["day"] != result[b]["day"]:
			return result[a]["day"] < result[b]["day"]
		return int(result[a]["rules_version"]) < int(result[b]["rules_version"]))
	while ids.size() > HISTORY_LIMIT:
		result.erase(ids.pop_front())
	return result


static func _empty_record(context: Dictionary) -> Dictionary:
	return {
		"id": context["id"], "day": context["day"], "rules_version": context["rules_version"],
		"best_distance": 0.0, "best_score": 0, "best_fish": 0,
		"completed": false, "attempts": 0,
	}


static func _validated_record(key: String, value: Variant) -> Dictionary:
	if not value is Dictionary or not value.get("day") is String:
		return {}
	if not _number(value.get("rules_version"), RULES_VERSION) \
			or float(value["rules_version"]) != floorf(float(value["rules_version"])):
		return {}
	var context := for_day(value["day"], int(value["rules_version"]))
	if context.is_empty() or key != context["id"] or value.get("id") != key:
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


## --- Daily Play Streak (consecutive local calendar days played) -------------

static func local_day(unix_seconds: int = -1) -> String:
	var day := Time.get_date_string_from_system(false) if unix_seconds < 0 \
			else Time.get_date_string_from_unix_time(unix_seconds)
	return day if _valid_streak_day(day) else ""


static func daily_fish_for_streak(streak_day: int) -> int:
	if streak_day < 1:
		return 0
	return PLAY_STREAK_DAILY_FISH[mini(streak_day - 1, PLAY_STREAK_DAILY_FISH.size() - 1)]


static func normalize_play_streak(value: Variant) -> Dictionary:
	var source: Dictionary = value if value is Dictionary else {}
	var last_day := String(source.get("last_day", "")) if source.get("last_day") is String else ""
	if not _valid_streak_day(last_day):
		last_day = ""
	var last_rewarded := String(source.get("last_rewarded_day", "")) if source.get("last_rewarded_day") is String else ""
	if not _valid_streak_day(last_rewarded):
		last_rewarded = ""
	var current := 0 if last_day.is_empty() else _bounded_int(source.get("current", 0), 1000000)
	var best := maxi(_bounded_int(source.get("best", 0), 1000000), current)
	var total_days := maxi(_bounded_int(source.get("total_days", 0), 1000000), 1 if not last_day.is_empty() else 0)
	var claimed := _normalized_milestones(source.get("claimed_milestones", []))
	return {
		"current": current,
		"best": best,
		"last_day": last_day,
		"last_rewarded_day": last_rewarded,
		"claimed_milestones": claimed,
		"total_days": total_days,
	}


static func play_streak_summary(save: Dictionary, today: String = "") -> Dictionary:
	var day := local_day() if today.is_empty() else today
	var valid_today := _valid_streak_day(day)
	var state := normalize_play_streak(save.get(PLAY_STREAK_SAVE_KEY, {}))
	var current := int(state["current"])
	var best := int(state["best"])
	var last_day := String(state["last_day"])
	var played_today := false
	var clock_blocked := not valid_today
	var next_day := 1
	if valid_today:
		if last_day.is_empty():
			current = 0
			next_day = 1
		else:
			var diff := _epoch_day(day) - _epoch_day(last_day)
			if diff == 0:
				current = maxi(current, 1)
				played_today = true
				next_day = current
			elif diff == 1:
				next_day = current + 1
			elif diff < 0:
				clock_blocked = true
				next_day = current
			else:
				current = 0
				next_day = 1
	var reward_fish := 0 if (played_today or clock_blocked) else daily_fish_for_streak(next_day)
	return {
		"available": valid_today,
		"today": day if valid_today else "",
		"current": current,
		"best": best,
		"played_today": played_today,
		"clock_blocked": clock_blocked,
		"next_day": next_day,
		"today_reward_fish": reward_fish,
		"next_milestone": _next_milestone_for(current, state["claimed_milestones"]),
		"claimed_milestones": state["claimed_milestones"].duplicate(),
		"total_days": int(state["total_days"]),
	}


## Pure transition: never mutates `save`. Anti-replay guards enforce 1 reward
## per local calendar date and ignore backward clock jumps without breaking streak.
static func record_play_streak(save: Dictionary, today: String = "") -> Dictionary:
	var day := local_day() if today.is_empty() else today
	var state := normalize_play_streak(save.get(PLAY_STREAK_SAVE_KEY, {}))
	if not _valid_streak_day(day):
		return {
			"state": state, "awarded": false, "clock_blocked": true, "today": "",
			"current": int(state["current"]), "best": int(state["best"]),
			"daily_fish": 0, "milestone_fish": 0, "reward_id": "",
			"milestones_unlocked": [],
			"next_milestone": _next_milestone_for(int(state["current"]), state["claimed_milestones"]),
		}
	var last_day := String(state["last_day"])
	if last_day == day:
		return {
			"state": state, "awarded": false, "clock_blocked": false, "today": day,
			"current": int(state["current"]), "best": int(state["best"]),
			"daily_fish": 0, "milestone_fish": 0, "reward_id": "",
			"milestones_unlocked": [],
			"next_milestone": _next_milestone_for(int(state["current"]), state["claimed_milestones"]),
		}
	if not last_day.is_empty() and _epoch_day(day) < _epoch_day(last_day):
		return {
			"state": state, "awarded": false, "clock_blocked": true, "today": day,
			"current": int(state["current"]), "best": int(state["best"]),
			"daily_fish": 0, "milestone_fish": 0, "reward_id": "",
			"milestones_unlocked": [],
			"next_milestone": _next_milestone_for(int(state["current"]), state["claimed_milestones"]),
		}
	var consecutive := not last_day.is_empty() and _epoch_day(day) == _epoch_day(last_day) + 1
	var next_streak := int(state["current"]) + 1 if consecutive else 1
	var next_state := state.duplicate(true)
	next_state["current"] = next_streak
	next_state["best"] = maxi(int(state["best"]), next_streak)
	next_state["last_day"] = day
	next_state["last_rewarded_day"] = day
	next_state["total_days"] = mini(int(state["total_days"]) + 1, 1000000)
	var claimed: Array = next_state["claimed_milestones"].duplicate()
	var daily_fish := daily_fish_for_streak(next_streak)
	var milestone_fish := 0
	var unlocked: Array[Dictionary] = []
	for milestone: Dictionary in PLAY_STREAK_MILESTONES:
		var m_day := int(milestone["day"])
		if next_streak >= m_day and m_day not in claimed:
			claimed.append(m_day)
			var m_fish := int(milestone.get("fish", 0))
			milestone_fish += m_fish
			unlocked.append({
				"day": m_day,
				"fish": m_fish,
				"cosmetic_id": String(milestone.get("cosmetic_id", "")),
				"label": String(milestone.get("label", "")),
				"reward_id": "play_streak_milestone:%d" % m_day,
			})
	claimed.sort()
	next_state["claimed_milestones"] = claimed
	return {
		"state": next_state,
		"awarded": true,
		"clock_blocked": false,
		"today": day,
		"current": next_streak,
		"best": int(next_state["best"]),
		"daily_fish": daily_fish,
		"milestone_fish": milestone_fish,
		"reward_id": "play_streak:%s" % day,
		"milestones_unlocked": unlocked,
		"next_milestone": _next_milestone_for(next_streak, claimed),
	}


static func merge_play_streak(local_val: Variant, cloud_val: Variant) -> Dictionary:
	var a := normalize_play_streak(local_val)
	var b := normalize_play_streak(cloud_val)
	var day_a := _epoch_day(String(a["last_day"])) if not String(a["last_day"]).is_empty() else -1
	var day_b := _epoch_day(String(b["last_day"])) if not String(b["last_day"]).is_empty() else -1
	var last_day := String(a["last_day"])
	var current := int(a["current"])
	if day_b > day_a:
		last_day = String(b["last_day"])
		current = int(b["current"])
	elif day_b == day_a:
		current = maxi(current, int(b["current"]))
	var rew_a := _epoch_day(String(a["last_rewarded_day"])) if not String(a["last_rewarded_day"]).is_empty() else -1
	var rew_b := _epoch_day(String(b["last_rewarded_day"])) if not String(b["last_rewarded_day"]).is_empty() else -1
	var last_rewarded := String(b["last_rewarded_day"]) if rew_b > rew_a else String(a["last_rewarded_day"])
	var claimed := _normalized_milestones(a["claimed_milestones"] + b["claimed_milestones"])
	return {
		"current": current,
		"best": maxi(maxi(int(a["best"]), int(b["best"])), current),
		"last_day": last_day,
		"last_rewarded_day": last_rewarded,
		"claimed_milestones": claimed,
		"total_days": maxi(int(a["total_days"]), int(b["total_days"])),
	}


static func _valid_streak_day(day: String) -> bool:
	return _valid_day(day) and int(day.substr(0, 4)) >= 2024


static func _epoch_day(day: String) -> int:
	return int(Time.get_unix_time_from_datetime_string(day + "T00:00:00") / 86400)


static func _bounded_int(value: Variant, ceiling: int) -> int:
	if not (value is int or value is float):
		return 0
	var num := float(value)
	if not is_finite(num) or num < 0.0:
		return 0
	return mini(int(floorf(num)), ceiling)


static func _normalized_milestones(raw: Variant) -> Array[int]:
	var valid_days: Array[int] = []
	for milestone: Dictionary in PLAY_STREAK_MILESTONES:
		valid_days.append(int(milestone["day"]))
	var result: Array[int] = []
	if raw is Array:
		for entry: Variant in raw:
			if entry is int or entry is float:
				var d := int(floorf(float(entry)))
				if is_finite(float(entry)) and d in valid_days and d not in result:
					result.append(d)
	result.sort()
	return result


static func _next_milestone_for(current: int, claimed: Array) -> Dictionary:
	for milestone: Dictionary in PLAY_STREAK_MILESTONES:
		var m_day := int(milestone["day"])
		if m_day not in claimed:
			return {
				"day": m_day,
				"days_remaining": maxi(m_day - current, 0),
				"fish": int(milestone.get("fish", 0)),
				"cosmetic_id": String(milestone.get("cosmetic_id", "")),
				"label": String(milestone.get("label", "")),
			}
	return {}
