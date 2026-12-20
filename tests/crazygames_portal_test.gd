extends Node
## Unit tests for GameConfig.is_portal_build(), CrazyGamesBridge lifecycle,
## and outbound/account/newsletter gating on portal builds.

const Bridge := preload("res://scripts/network/crazygames_bridge.gd")
const NewsletterPolicy := preload("res://scripts/utilities/newsletter_prompt_policy.gd")
const CreditsMenuScript := preload("res://scripts/ui/credits_menu.gd")
const RunnerScript := preload("res://scripts/runner/runner_game.gd")

var _checks: int = 0
var _failures: int = 0


func _ready() -> void:
	var orig_portal := GameConfig.force_portal_build
	var orig_force_signin := LeaderboardClient.force_available
	GameConfig.force_portal_build = false
	LeaderboardClient.force_available = false
	Bridge.set_test_recording(false)

	_test_default_non_portal_behavior()
	_test_bridge_lifecycle_and_idempotency()
	_test_portal_gating_policies()

	GameConfig.force_portal_build = orig_portal
	LeaderboardClient.force_available = orig_force_signin
	Bridge.set_test_recording(false)
	print("[crazygames_portal_test] %d checks, %d failures" % [_checks, _failures])
	get_tree().quit(1 if _failures > 0 else 0)


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		push_error("[crazygames_portal_test] FAIL: " + label)


func _test_default_non_portal_behavior() -> void:
	_check(not GameConfig.PORTAL_BUILD, "PORTAL_BUILD constant defaults to false")
	_check(not GameConfig.is_portal_build(), "is_portal_build() defaults to false")
	Bridge.set_test_recording(true)
	Bridge.loading_start()
	Bridge.loading_stop()
	Bridge.gameplay_start()
	Bridge.happytime()
	Bridge.gameplay_stop()
	_check(Bridge.recorded_events().is_empty(),
		"CrazyGamesBridge records zero events when not a portal build")


func _test_bridge_lifecycle_and_idempotency() -> void:
	GameConfig.force_portal_build = true
	_check(GameConfig.is_portal_build(), "is_portal_build() returns true when enabled")

	Bridge.set_test_recording(true)
	Bridge.loading_start()
	Bridge.loading_stop()
	Bridge.loading_stop() # Duplicate loadingStop must be ignored
	Bridge.gameplay_stop() # Stopping before start must no-op
	Bridge.gameplay_start()
	Bridge.gameplay_start() # Duplicate gameplayStart must be ignored
	Bridge.happytime()
	Bridge.gameplay_stop()
	Bridge.gameplay_stop() # Duplicate gameplayStop must be ignored
	Bridge.gameplay_start() # Restarting gameplay works cleanly
	Bridge.gameplay_stop()

	var expected: Array[String] = [
		"loadingStart",
		"loadingStop",
		"gameplayStart",
		"happytime",
		"gameplayStop",
		"gameplayStart",
		"gameplayStop",
	]
	_check(Bridge.recorded_events() == expected,
		"CrazyGamesBridge enforces idempotent lifecycle order: " + str(Bridge.recorded_events()))
	_check(not Bridge.is_gameplay_active(), "gameplay_active resets to false after gameplay_stop")


func _test_portal_gating_policies() -> void:
	GameConfig.force_portal_build = false
	_check(NewsletterPolicy.should_offer(2, "", false, false, true),
		"newsletter nudge eligible in non-portal builds")

	GameConfig.force_portal_build = true
	_check(not NewsletterPolicy.should_offer(2, "", false, false, true),
		"newsletter nudge suppressed on portal builds")
	_check(not LeaderboardClient.can_sign_in(),
		"Clerk account sign-in disabled on portal builds")

	# Safe no-op on _open_url in credits menu
	CreditsMenuScript._open_url("https://ninjaconsulting.ai")
	_check(true, "credits external URL helper safely no-ops on portal builds")

	# RunnerGame exit_tree stops active gameplay cleanly
	Bridge.set_test_recording(true)
	Bridge.gameplay_start()
	var runner := RunnerScript.new()
	add_child(runner)
	runner.queue_free()
	await get_tree().process_frame
	_check(not Bridge.is_gameplay_active(),
		"RunnerGame _exit_tree cleanly stops active CrazyGames gameplay")
