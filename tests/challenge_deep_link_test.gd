extends Node
## Unit tests for Playable Challenge Deep Links (ShareManager + RunnerGame).

const ShareCard := preload("res://scripts/network/share_manager.gd")
const RunnerScript := preload("res://scripts/runner/runner_game.gd")
const DailyTrail := preload("res://scripts/runner/runner_daily_challenge.gd")
const MainMenuPremiumScript := preload("res://scripts/ui/main_menu_premium.gd")

var _checks: int = 0
var _failures: int = 0


func _ready() -> void:
	ShareCard.clear_challenge()
	_test_share_card_composition()
	_test_parse_challenge_query_valid()
	_test_parse_challenge_query_adversarial()
	_test_runner_mode_selection_and_banner_state()
	_test_challenge_banner_responsive_layout()
	_test_auto_launch_challenge_decision()
	await _test_runner_game_banner_ui()
	ShareCard.clear_challenge()
	print("[challenge_deep_link_test] %d checks, %d failures" % [_checks, _failures])
	get_tree().quit(1 if _failures > 0 else 0)


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		push_error("[challenge_deep_link_test] FAIL: " + label)


func _test_share_card_composition() -> void:
	var runner_card := ShareCard.compose_runner_share_card({
		"score": 4250,
		"distance": 812.6,
		"fish": 27,
		"run_mode": {"id": "endless"},
		"play_streak": {"current": 4},
	})
	_check(runner_card == "🐧 Waddle Wars — 4250 pts · 813m · 27 🐟 — Streak Day 4\nBeat my score: https://play.waddlewars.io/?challenge_score=4250&challenge_mode=runner&utm_source=share&utm_medium=runner",
		"runner share card encodes score challenge deep link")

	var runner_zero := ShareCard.compose_runner_share_card({
		"score": 0,
		"distance": 0.0,
		"fish": 0,
		"run_mode": {"id": "endless"},
		"play_streak": {"current": 0},
	})
	_check(runner_zero == "🐧 Waddle Wars — 0 pts · 0m · 0 🐟\nBeat my score: https://play.waddlewars.io/?utm_source=share&utm_medium=runner",
		"runner share card keeps base UTM URL when score is 0")

	var daily_card := ShareCard.compose_daily_trail_card(1200.4, 38, 7, "2026-12-17")
	_check(daily_card == "🐧 Waddle Wars Daily Trail — 1200m · 38 🐟 — Streak Day 7\nBeat my score: https://play.waddlewars.io/?challenge_dist=1200&challenge_mode=daily&challenge_day=2026-12-17&utm_source=share&utm_medium=daily_trail",
		"daily trail card encodes distance, mode, and day deep link")

	var daily_via_summary := ShareCard.compose_runner_share_card({
		"score": 2500,
		"distance": 980.2,
		"fish": 19,
		"run_mode": {"id": "daily", "date": "2026-12-15"},
		"play_streak": {"current": 0},
	})
	_check(daily_via_summary == "🐧 Waddle Wars Daily Trail — 980m · 19 🐟\nBeat my score: https://play.waddlewars.io/?challenge_dist=980&challenge_mode=daily&challenge_day=2026-12-15&utm_source=share&utm_medium=daily_trail",
		"compose_runner_share_card routes daily summary with run_mode.date")

	var daily_zero := ShareCard.compose_daily_trail_card(0.0, 0, 0, "2026-12-17")
	_check(daily_zero == "🐧 Waddle Wars Daily Trail — 0m · 0 🐟\nBeat my score: https://play.waddlewars.io/?utm_source=share&utm_medium=daily_trail",
		"daily trail card falls back to base UTM URL when distance is 0")


func _test_parse_challenge_query_valid() -> void:
	var runner := ShareCard.parse_challenge_query("?challenge_score=1038&challenge_mode=runner&utm_source=share&utm_medium=runner")
	_check(bool(runner.get("active", false)) == true
		and runner.get("mode") == "runner"
		and int(runner.get("target_score", 0)) == 1038
		and int(runner.get("target_dist", -1)) == 0
		and runner.get("banner_text") == "Challenge: Beat 1038 pts!",
		"parses valid runner challenge query")

	var daily := ShareCard.parse_challenge_query("challenge_dist=1240&challenge_mode=daily&challenge_day=2026-12-17&utm_source=share")
	_check(bool(daily.get("active", false)) == true
		and daily.get("mode") == "daily"
		and int(daily.get("target_dist", 0)) == 1240
		and daily.get("day") == "2026-12-17"
		and daily.get("banner_text") == "Challenge: Beat 1240m on Daily Trail!",
		"parses valid daily trail challenge query without leading question mark")

	var inferred_runner := ShareCard.parse_challenge_query("?challenge_score=500#frag")
	_check(bool(inferred_runner.get("active", false)) and inferred_runner.get("mode") == "runner"
		and int(inferred_runner.get("target_score", 0)) == 500,
		"infers runner mode and strips URL fragment")

	var inferred_daily := ShareCard.parse_challenge_query("?challenge_dist=800")
	_check(bool(inferred_daily.get("active", false)) and inferred_daily.get("mode") == "daily"
		and int(inferred_daily.get("target_dist", 0)) == 800 and inferred_daily.get("day") == "",
		"infers daily mode without explicit challenge_day")


func _test_parse_challenge_query_adversarial() -> void:
	_check(ShareCard.parse_challenge_query("").is_empty(), "empty query returns empty")
	_check(ShareCard.parse_challenge_query("?utm_source=share&utm_medium=runner").is_empty(),
		"tracking-only query returns empty")
	_check(ShareCard.parse_challenge_query("?challenge_score=0&challenge_mode=runner").is_empty(),
		"zero score rejected")
	_check(ShareCard.parse_challenge_query("?challenge_score=-500&challenge_mode=runner").is_empty(),
		"negative score rejected")
	_check(ShareCard.parse_challenge_query("?challenge_dist=-100&challenge_mode=daily").is_empty(),
		"negative distance rejected")
	_check(ShareCard.parse_challenge_query("?challenge_score=999999999999&challenge_mode=runner").is_empty(),
		"oversized score above ceiling rejected")
	_check(ShareCard.parse_challenge_query("?challenge_dist=99999999&challenge_mode=daily").is_empty(),
		"oversized distance above ceiling rejected")
	_check(ShareCard.parse_challenge_query("?challenge_score=<script>alert(1)</script>&challenge_mode=runner").is_empty(),
		"XSS in challenge_score rejected")
	_check(ShareCard.parse_challenge_query("?challenge_score=100&challenge_mode=runner%22%3E%3Cimg%20src=x%3E").is_empty(),
		"XSS in challenge_mode rejected")
	_check(ShareCard.parse_challenge_query("?challenge_dist=500&challenge_mode=daily&challenge_day=2026-12-17<script>").is_empty(),
		"XSS in challenge_day rejected")
	_check(ShareCard.parse_challenge_query("?challenge_dist=500&challenge_mode=daily&challenge_day=2026-02-30").is_empty(),
		"impossible calendar date rejected")
	_check(ShareCard.parse_challenge_query("?challenge_score=100&challenge_mode=daily").is_empty(),
		"mode/param mismatch rejected")

	var huge := "?challenge_score=100&challenge_mode=runner&pad=" + "a".repeat(1100)
	_check(ShareCard.parse_challenge_query(huge).is_empty(),
		"oversized query string (>1024 chars) rejected")


func _test_runner_mode_selection_and_banner_state() -> void:
	var daily_challenge := ShareCard.parse_challenge_query("?challenge_dist=900&challenge_mode=daily&challenge_day=2026-12-17")
	var daily_entry := RunnerScript.resolve_challenge_for_entry({}, daily_challenge)
	_check(daily_entry["mode"] == "daily"
		and DailyTrail.is_valid_context(daily_entry["daily_context"])
		and daily_entry["daily_context"]["day"] == "2026-12-17"
		and daily_entry["challenge"]["target_dist"] == 900,
		"daily challenge deep link selects matching Daily Trail day context")

	var runner_challenge := ShareCard.parse_challenge_query("?challenge_score=1500&challenge_mode=runner")
	var runner_entry := RunnerScript.resolve_challenge_for_entry({}, runner_challenge)
	_check(runner_entry["mode"] == "runner"
		and runner_entry["daily_context"].is_empty()
		and runner_entry["challenge"]["target_score"] == 1500,
		"runner challenge deep link selects endless runner mode")

	var explicit_daily := DailyTrail.for_day("2026-12-16")
	var preserved := RunnerScript.resolve_challenge_for_entry(explicit_daily, runner_challenge)
	_check(preserved["mode"] == "daily"
		and preserved["daily_context"]["day"] == "2026-12-16"
		and preserved["challenge"].is_empty(),
		"explicit menu Daily Trail entry is preserved and does not mix runner challenge")

	var mismatched_day := RunnerScript.resolve_challenge_for_entry(explicit_daily, daily_challenge)
	_check(mismatched_day["mode"] == "daily"
		and mismatched_day["daily_context"]["day"] == "2026-12-16"
		and mismatched_day["challenge"].is_empty(),
		"explicit Daily Trail rejects mismatched challenge_day")

	var matched_day := RunnerScript.resolve_challenge_for_entry(DailyTrail.for_day("2026-12-17"), daily_challenge)
	_check(matched_day["mode"] == "daily"
		and matched_day["daily_context"]["day"] == "2026-12-17"
		and matched_day["challenge"]["target_dist"] == 900,
		"explicit Daily Trail attaches matching challenge_day")

	var pre_beat := RunnerScript.challenge_banner_state(runner_challenge, 900.0, 200.0)
	_check(bool(pre_beat["visible"]) and not bool(pre_beat["beaten"])
		and pre_beat["text"] == "Challenge: Beat 1500 pts!",
		"runner challenge banner shows target before beating score")

	var post_beat := RunnerScript.challenge_banner_state(runner_challenge, 1620.0, 450.0)
	_check(bool(post_beat["visible"]) and bool(post_beat["beaten"])
		and post_beat["text"] == "Challenge Beat! (1620 pts)",
		"runner challenge banner flips to beaten state when target surpassed")

	var daily_pre := RunnerScript.challenge_banner_state(daily_challenge, 500.0, 450.0)
	_check(bool(daily_pre["visible"]) and not bool(daily_pre["beaten"])
		and daily_pre["text"] == "Challenge: Beat 900m on Daily Trail!",
		"daily challenge banner shows distance target before beating")

	var daily_post := RunnerScript.challenge_banner_state(daily_challenge, 1100.0, 950.4)
	_check(bool(daily_post["visible"]) and bool(daily_post["beaten"])
		and daily_post["text"] == "Challenge Beat! (950m / 900m)",
		"daily challenge banner flips to beaten state when distance surpassed")

	var inactive := RunnerScript.challenge_banner_state({}, 1000.0, 500.0)
	_check(not bool(inactive["visible"]) and inactive["text"] == "",
		"inactive challenge hides banner cleanly")


func _test_runner_game_banner_ui() -> void:
	var vp := SubViewport.new()
	vp.size = Vector2i(1280, 720)
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(vp)

	var runner_challenge := ShareCard.set_challenge_override("?challenge_score=2200&challenge_mode=runner")
	_check(ShareCard.get_active_challenge()["target_score"] == 2200,
		"ShareManager override supplies active challenge to RunnerGame")

	var banner := RunnerScript.build_challenge_banner_control(runner_challenge, 0.0, 0.0)
	vp.add_child(banner)
	await get_tree().process_frame
	var label := banner.find_child("RunnerChallengeBannerLabel", true, false) as Label
	_check(banner.visible and label != null and label.text == "Challenge: Beat 2200 pts!"
		and banner.mouse_filter == Control.MOUSE_FILTER_IGNORE,
		"RunnerChallengeBanner UI control mounts cleanly with non-blocking mouse filter")

	# Verify live RunnerGame entry in headless mode selects daily mode & mounts banner layer
	ShareCard.set_challenge_override("?challenge_dist=750&challenge_mode=daily&challenge_day=2026-12-17")
	var game_node := RunnerScript.new()
	game_node.generation_seed = 42
	vp.add_child(game_node)
	await get_tree().process_frame
	_check(game_node.daily_context.get("day", "") == "2026-12-17"
		and game_node.active_challenge.get("target_dist", 0) == 750,
		"RunnerGame _ready adopts deep-linked Daily Trail mode and day")
	var mounted_label := game_node.find_child("RunnerChallengeBannerLabel", true, false) as Label
	_check(mounted_label != null and mounted_label.text == "Challenge: Beat 750m on Daily Trail!",
		"RunnerGame _ready mounts Challenge banner with Daily Trail target")
	game_node.queue_free()
	vp.queue_free()
	await get_tree().process_frame
	_check(ShareCard.get_active_challenge().is_empty(),
		"exiting RunnerGame clears active deep-linked challenge")


func _test_challenge_banner_responsive_layout() -> void:
	var land := RunnerScript.challenge_banner_layout(Vector2(1920.0, 1080.0))
	_check(not bool(land["portrait"])
		and is_equal_approx(float(land["anchor_x"]), 0.5)
		and is_equal_approx(float(land["offset_top"]), 18.0)
		and int(land["font_size"]) == 22,
		"landscape challenge banner sits centered at top edge")

	var land_notch := RunnerScript.challenge_banner_layout(Vector2(1920.0, 1080.0), Vector4(0.0, 40.0, 0.0, 0.0))
	_check(is_equal_approx(float(land_notch["offset_top"]), 48.0),
		"landscape challenge banner respects top safe inset")

	var portrait := RunnerScript.challenge_banner_layout(Vector2(800.0, 1730.0))
	_check(bool(portrait["portrait"])
		and is_equal_approx(float(portrait["anchor_x"]), 0.605)
		and float(portrait["offset_top"]) > 250.0
		and int(portrait["font_size"]) >= 15
		and int(portrait["font_size"]) < 22
		and float(portrait["margin_x"]) < 18.0,
		"portrait challenge banner shifts under headline column with compact sizing")

	var portrait_notch := RunnerScript.challenge_banner_layout(Vector2(800.0, 1730.0), Vector4(0.0, 90.0, 0.0, 0.0))
	_check(float(portrait_notch["offset_top"]) > 290.0
		and float(portrait_notch["offset_top"]) > float(portrait["offset_top"]),
		"portrait challenge banner clears top notch safe inset")

	var runner_challenge := ShareCard.parse_challenge_query("?challenge_dist=900&challenge_mode=daily")
	var banner := RunnerScript.build_challenge_banner_control(runner_challenge, 0.0, 0.0, portrait)
	var label := banner.find_child("RunnerChallengeBannerLabel", true, false) as Label
	_check(is_equal_approx(banner.anchor_left, float(portrait["anchor_x"]))
		and is_equal_approx(banner.offset_top, float(portrait["offset_top"]))
		and label != null
		and label.get_theme_font_size("font_size") == int(portrait["font_size"]),
		"apply_challenge_banner_layout writes anchor, top offset, and font size")
	banner.free()


func _test_auto_launch_challenge_decision() -> void:
	var daily_target := MainMenuPremiumScript.resolve_auto_launch_target(
		ShareCard.parse_challenge_query("?challenge_dist=900&challenge_mode=daily&challenge_day=2026-12-15")
	)
	_check(daily_target.get("mode", "") == "daily" and daily_target.get("day", "") == "2026-12-15",
		"auto-launch resolves daily challenge with explicit past day")

	var runner_target := MainMenuPremiumScript.resolve_auto_launch_target(
		ShareCard.parse_challenge_query("?challenge_score=1800&challenge_mode=runner")
	)
	_check(runner_target.get("mode", "") == "runner" and runner_target.get("day", "") == "",
		"auto-launch resolves endless runner challenge")

	_check(MainMenuPremiumScript.resolve_auto_launch_target({}).is_empty(),
		"empty challenge does not auto-launch")
	_check(MainMenuPremiumScript.resolve_auto_launch_target({"active": false, "mode": "daily", "target_dist": 500}).is_empty(),
		"inactive challenge does not auto-launch")

	ShareCard.set_challenge_override("?challenge_dist=650&challenge_mode=daily&challenge_day=2026-12-22")
	var first := ShareCard.consume_auto_launch_challenge()
	var second := ShareCard.consume_auto_launch_challenge()
	var still_active := ShareCard.get_active_challenge()
	_check(bool(first.get("active", false)) and int(first.get("target_dist", 0)) == 650,
		"consume_auto_launch_challenge returns active challenge on first call")
	_check(second.is_empty(),
		"consume_auto_launch_challenge returns empty on subsequent calls")
	_check(int(still_active.get("target_dist", 0)) == 650,
		"consume_auto_launch_challenge keeps challenge active for RunnerGame handoff")
	ShareCard.clear_challenge()
