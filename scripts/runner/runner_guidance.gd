class_name RunnerGuidance
extends RefCounted
## Optional opening-run state and copy. Only real successful lane/obstacle-clear signals
## advance it; gameplay, persistence and feedback timing belong to RunnerGame.

const SAVE_KEY: String = "runner_guidance"
const ACTIONS: Array[StringName] = [&"lane_changed", &"jump_cleared", &"slide_cleared"]
const TITLES: PackedStringArray = ["Change lanes", "Jump the low barrier", "Slide under the arch"]
const CONFIRMATIONS: PackedStringArray = ["Lane changed", "Barrier cleared", "Arch cleared"]

## Replay is session-local; cloud/save completion remains monotonic.
static var replay_requested: bool = false
var is_replay: bool = false

var state: Dictionary = {"started": false, "step": 0, "skipped": false}


## Called before ordinary runner activity, including when prompts are hidden.
## Starting while hidden keeps a fresh player eligible if they enable prompts
## later; existing activity without a started guide never enrolls retroactively.
func begin(profile: Dictionary) -> bool:
	if is_replay:
		return false
	if replay_requested:
		replay_requested = false
		is_replay = true
		state = {"started": true, "step": 0, "skipped": false}
		return true
	load_state(profile.get(SAVE_KEY))
	if bool(state["started"]) or has_runner_activity(profile):
		return false
	state["started"] = true
	return true


func load_state(value: Variant) -> void:
	if is_replay:
		return
	state = CloudSaveReconciler.normalize_runner_guidance(value)


static func has_runner_activity(profile: Dictionary) -> bool:
	var stats: Variant = profile.get("stats", {})
	if stats is Dictionary:
		for key: String in ["runner_distance_total", "runner_best_distance"]:
			if _positive_number(stats.get(key, 0)):
				return true
	return _positive_number(profile.get("runner_high_score", 0)) \
		or _positive_number(profile.get("runner_best_distance", 0))


static func _positive_number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value) > 0.0


func pending() -> bool:
	return bool(state["started"]) and not bool(state["skipped"]) and int(state["step"]) < ACTIONS.size()


func observe(action: StringName) -> bool:
	if not pending() or action != ACTIONS[int(state["step"])]:
		return false
	state["step"] = int(state["step"]) + 1
	return true


func skip() -> bool:
	if not pending():
		return false
	state["skipped"] = true
	return true


func confirmation() -> String:
	var step := int(state["step"])
	return CONFIRMATIONS[step - 1] if step > 0 else ""


## Binding labels are supplied by SettingsManager at display time. The helper
## neither guesses default keys nor caches bindings across a settings visit.
func model(touch: bool, bindings: Dictionary, confirmed: String = "") -> Dictionary:
	if not pending():
		if not bool(state["skipped"]) and int(state["step"]) == ACTIONS.size() and not confirmed.is_empty():
			return {"visible": true, "title": "Ready to run", "instruction": "Keep going!",
				"progress": "3/3", "confirmed": confirmed, "can_skip": false}
		return {"visible": false}
	var step := int(state["step"])
	var instruction := ""
	var cues: Array[String] = []
	var detail := ""
	if touch:
		instruction = ["Swipe left or right", "Swipe up", "Swipe down"][step]
		cues.assign([["arrow:both"], ["arrow:up"], ["arrow:down"]][step])
		detail = ["Follow the fish into another lane", "Middle lane · Jump over the low barrier", "Middle lane · Short timed slide"][step]
	else:
		match step:
			0:
				instruction = "Press %s or %s" % [bindings.get("steer_left", "—"), bindings.get("steer_right", "—")]
				cues = [String(bindings.get("steer_left", "—")), String(bindings.get("steer_right", "—"))]
				detail = "Follow the fish into another lane"
			1:
				instruction = "Press %s to jump" % bindings.get("jump", "—")
				cues = [String(bindings.get("jump", "—"))]
				detail = "Middle lane · Clear the low barrier"
			2:
				instruction = "Press %s to slide" % bindings.get("slide", "—")
				cues = [String(bindings.get("slide", "—"))]
				detail = "Middle lane · Short timed slide"
	return {"visible": true, "title": TITLES[step], "instruction": instruction,
		"input_kind": "touch" if touch else "keys", "input_cues": cues, "detail": detail,
		"progress": "%d/3" % (step + 1), "confirmed": confirmed, "can_skip": true,
		"practice": is_replay}
