extends Node

var checks := 0
var failures := 0
const DAY := 86400


func _ready() -> void:
	var policy := preload("res://scripts/utilities/review_prompt_policy.gd")
	var state: Dictionary = {}
	for run in range(1, 4):
		var result: Dictionary = policy.advance(state, 100 * DAY, true, true)
		state = result.state
		_check(bool(result.request) == (run == 3), "first request after third earned run")
	_check(int(state.attempts) == 1, "first attempt persisted")
	for run in range(4, 13):
		var result: Dictionary = policy.advance(state, 110 * DAY, true, true)
		state = result.state
		_check(not bool(result.request), "two-week cooldown holds through run %d" % run)
	var result: Dictionary = policy.advance(state, 114 * DAY, true, true)
	state = result.state
	_check(bool(result.request) and int(state.attempts) == 2, "second request after twelve runs and fourteen days")
	while int(state.runs) < 30:
		state = policy.advance(state, 159 * DAY, false, true).state
	result = policy.advance(state, 159 * DAY, true, true)
	state = result.state
	_check(bool(result.request) and int(state.attempts) == 3, "third request after thirty runs and forty-five days")
	_check(not bool(policy.advance(state, 300 * DAY, true, true).request), "lifetime cap prevents nagging")
	_check(not bool(policy.advance({}, 100 * DAY, true, false).request), "missing native bridge cannot consume request")
	_check(not bool(policy.advance({"runs": 2}, 100 * DAY, false, true).request), "unearned milestone never requests")
	_check(not policy.good_moment({"run_mode": {"id": "daily", "completed": false}, "is_new_best": true}), "failed Daily Trail does not qualify")
	_check(policy.good_moment({"run_mode": {"id": "daily", "completed": true}}), "completed Daily Trail qualifies")
	_check(policy.good_moment({"run_mode": {"id": "endless"}, "is_new_best": true, "distance": 250.0}), "meaningful new best qualifies")
	_check(not policy.good_moment({"run_mode": {"id": "endless"}, "is_new_best": true, "distance": 50.0}), "short accidental run does not qualify")
	print("[review-prompt-policy] DONE: %d/%d passed" % [checks - failures, checks])
	get_tree().quit(1 if failures else 0)


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("[review-prompt-policy] FAIL " + label)
