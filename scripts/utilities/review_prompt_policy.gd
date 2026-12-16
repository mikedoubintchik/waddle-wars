class_name ReviewPromptPolicy
extends RefCounted
## Device-local, bounded requests for the platform's own review sheet.
## Store policy may suppress a sheet; attempts are not treated as reviews.

const SETTING_SECTION := "engagement"
const SETTING_KEY := "review_prompt"
const RUN_THRESHOLDS := [3, 12, 30]
const COOLDOWNS := [0, 14 * 86400, 45 * 86400]


static func good_moment(summary: Dictionary) -> bool:
	var mode: Dictionary = summary.get("run_mode", {})
	if String(mode.get("id", "")) == "daily":
		return bool(mode.get("completed", false))
	var missions: Array = summary.get("missions", [])
	return not missions.is_empty() or (bool(summary.get("is_new_best", false))
		and float(summary.get("distance", 0.0)) >= 250.0)


static func advance(previous: Dictionary, now: int, earned: bool, native_ready: bool) -> Dictionary:
	var state := previous.duplicate(true)
	var runs := maxi(0, int(state.get("runs", 0))) + 1
	var attempts := clampi(int(state.get("attempts", 0)), 0, RUN_THRESHOLDS.size())
	state["runs"] = runs
	if not earned or not native_ready or now <= 0 or attempts >= RUN_THRESHOLDS.size():
		return {"state": state, "request": false}
	if runs < RUN_THRESHOLDS[attempts]:
		return {"state": state, "request": false}
	var last_at := maxi(0, int(state.get("last_at", 0)))
	if attempts > 0 and (last_at <= 0 or now - last_at < COOLDOWNS[attempts]):
		return {"state": state, "request": false}
	state["attempts"] = attempts + 1
	state["last_at"] = now
	return {"state": state, "request": true}


static func after_results(summary: Dictionary) -> bool:
	if GameConfig.is_headless():
		return false
	var native: Object = null
	var method := ""
	var availability := ""
	if OS.has_feature("ios") and Engine.has_singleton("WaddleStoreKit"):
		native = Engine.get_singleton("WaddleStoreKit")
		method = "request_review"
		availability = "review_available"
	elif OS.has_feature("android") and Engine.has_singleton("WaddlePlatform"):
		native = Engine.get_singleton("WaddlePlatform")
		method = "requestReview"
		availability = "reviewAvailable"
	if method.is_empty():
		return false
	var ready := native != null and native.has_method(method) and native.has_method(availability) \
		and bool(native.call(availability))
	var stored: Variant = SettingsManager.get_setting(SETTING_SECTION, SETTING_KEY)
	var state: Dictionary = stored if stored is Dictionary else {}
	var decision := advance(state, int(Time.get_unix_time_from_system()), good_moment(summary), ready)
	SettingsManager.set_setting(SETTING_SECTION, SETTING_KEY, decision["state"])
	if bool(decision["request"]):
		native.call(method)
		return true
	return false
