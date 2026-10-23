extends Node
## Exercise the real HUD tweens with a deterministic presentation clock. A
## mission banner stays opaque and still for its complete2.5s reading interval;
## replacing one cancels its old exit. GO/countdown has a separate contract.
## No window, player save, or gameplay clock used.

var _passes: int = 0
var _failures: int = 0


func _ready() -> void:
	var hud := RunnerHUD.new()
	add_child(hud)
	hud.setup()
	# Headless layout builds the same nodes. Enable only their real tween path;
	# custom_step drives it without a render or wall-time wait.
	hud._headless = false
	hud._reduced = false
	hud.show_mission_complete("Collect 60 fish")
	var normal := hud._banner_tween
	_check("normal_starts_fully_readable_without_motion", hud._banner.visible
		and is_equal_approx(hud._banner.modulate.a, 1.0) and hud._banner.scale == Vector2.ONE)
	normal.custom_step(0.24)
	_check("normal_stays_opaque_at_024", hud._banner.visible
		and is_equal_approx(hud._banner.modulate.a, 1.0) and hud._banner.scale == Vector2.ONE)
	normal.custom_step(0.31)
	_check("normal_stays_opaque_at_055", hud._banner.visible
		and is_equal_approx(hud._banner.modulate.a, 1.0) and hud._banner.scale == Vector2.ONE)
	normal.custom_step(1.50)
	_check("normal_holds_text_through_205", hud._banner.visible
		and is_equal_approx(hud._banner.modulate.a, 1.0) and hud._banner.scale == Vector2.ONE)
	normal.custom_step(0.44)
	_check("normal_holds_opaque_until_249", hud._banner.visible
		and is_equal_approx(hud._banner.modulate.a, 1.0) and hud._banner.scale == Vector2.ONE)
	normal.custom_step(0.02)
	_check("normal_hides_after_full_250_interval", not hud._banner.visible
		and is_equal_approx(hud._banner.modulate.a, 1.0) and hud._banner.scale == Vector2.ONE)

	hud.show_mission_complete("Run 500 m")
	var replaced := hud._banner_tween
	replaced.custom_step(0.55)
	hud.show_mission_complete("Collect 30 fish")
	var replacement := hud._banner_tween
	_check("replacement_cancels_previous_exit", not replaced.is_valid()
		and replacement != replaced and hud._banner_title.text == "Collect 30 fish")
	# The old banner would have expired at1.95s on this new clock. Cross that
	# boundary, then test both sides of the replacement's own2.5s deadline.
	replacement.custom_step(2.00)
	_check("replacement_survives_previous_exit_deadline", hud._banner.visible
		and is_equal_approx(hud._banner.modulate.a, 1.0) and hud._banner.scale == Vector2.ONE)
	replacement.custom_step(0.49)
	_check("replacement_gets_full_reading_interval", hud._banner.visible
		and is_equal_approx(hud._banner.modulate.a, 1.0) and hud._banner.scale == Vector2.ONE)
	replacement.custom_step(0.02)
	_check("replacement_eventually_hides", not hud._banner.visible)

	hud._reduced = true
	hud.show_mission_complete("Collect 60 fish")
	var reduced := hud._banner_tween
	_check("reduced_starts_readable_without_scale_motion", hud._banner.visible
		and is_equal_approx(hud._banner.modulate.a, 1.0) and hud._banner.scale == Vector2.ONE)
	reduced.custom_step(1.60)
	_check("reduced_holds_readable_text", hud._banner.visible
		and is_equal_approx(hud._banner.modulate.a, 1.0) and hud._banner.scale == Vector2.ONE)
	reduced.custom_step(0.89)
	_check("reduced_holds_opaque_until_249", hud._banner.visible
		and is_equal_approx(hud._banner.modulate.a, 1.0)
		and hud._banner.scale == Vector2.ONE)
	reduced.custom_step(0.02)
	_check("reduced_hides_after_full_250_interval", not hud._banner.visible
		and is_equal_approx(hud._banner.modulate.a, 1.0) and hud._banner.scale == Vector2.ONE)
	hud.queue_free()
	await get_tree().process_frame
	print("[runner_banner_timing] DONE: %d passed, %d failed" % [_passes, _failures])
	get_tree().quit(0 if _failures == 0 else 1)


func _check(label: String, passed: bool) -> void:
	if passed:
		_passes += 1
	else:
		_failures += 1
	print("[runner_banner_timing] %s %s" % ["PASS" if passed else "FAIL", label])
