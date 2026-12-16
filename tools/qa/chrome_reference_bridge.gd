extends Node
## Copied to an isolated export only. Never added to the production project.
## Named routing/still staging plus bounded, on-demand scalar diagnostics.

const MENU_SCENES := {
	"main_menu": "res://scenes/menus/main_menu.tscn",
	"base_camp": "res://scenes/menus/main_menu.tscn",
	"missions": "res://scenes/menus/main_menu.tscn",
	"account": "res://scenes/menus/main_menu.tscn",
	"account_name": "res://scenes/menus/main_menu.tscn",
	"feedback": "res://scenes/menus/main_menu.tscn",
	"signin": "res://scenes/menus/main_menu.tscn",
	"customize": "res://scenes/menus/customize.tscn",
	"customize_first_open": "res://scenes/menus/customize.tscn",
	"customize_trails": "res://scenes/menus/customize.tscn",
	"customize_insufficient": "res://scenes/menus/customize.tscn",
	"cosmetic_shop": "res://scenes/menus/cosmetic_shop.tscn",
	"cosmetic_shop_funded": "res://scenes/menus/cosmetic_shop.tscn",
	"achievements": "res://scenes/menus/achievements.tscn",
	"leaderboard": "res://scenes/menus/leaderboard.tscn",
	"leaderboard_populated": "res://scenes/menus/leaderboard.tscn",
	"credits": "res://scenes/menus/credits.tscn",
	"controls": "res://scenes/menus/controls.tscn",
	"mode_select": "res://scenes/menus/mode_select.tscn",
}
const SETTINGS := ["accessibility", "gameplay", "audio", "display", "online"]
const HAZARD_STAGES := ["hazard_reference", "hazard_large", "hazard_small", "hazard_seal"]
const RUNNER_STAGES := ["runner_world_ramp","runner_world_barrier","runner_world_magnet","runner_world_shield","runner_world_double","runner_world_sea","runner_distance_km", "runner_seal_jump", "runner_seal_left", "runner_seal_right", "runner_ice_grounding", "runner_seal","achievement_toast", "runner_start", "results_rewards", "runner_character_waddle", "runner_character_jump", "runner_character_slide", "runner_hud", "pause", "avalanche_catch_start", "avalanche_catch_lift", "avalanche_catch", "results", "results_completed", "runner_jump", "runner_jump_apex", "runner_slide", "runner_ice", "avalanche_pressure_one", "avalanche_pressure_two", "avalanche_pressure_expired", "avalanche_pressure_comfort"]
const GUIDANCE_STAGES := ["runner_guidance_lane", "runner_guidance_jump", "runner_guidance_slide", "runner_guidance_complete"]
## Supplemental fixtures only. Existing catalogue route names stay unchanged.
const ONE_MORE_MENU_STAGES := {
	"home_target": "res://scenes/menus/main_menu.tscn",
	"customize_target": "res://scenes/menus/customize.tscn",
	"customize_target_ready": "res://scenes/menus/customize.tscn",
}
const ONE_MORE_RUNNER_STAGES := ["results_feedback", "results_daily_success",
	"results_daily_failed", "runner_record_before", "runner_record_after",
	"runner_route_ridge", "runner_route_switchback", "runner_route_ramp", "runner_daily_hud"]
const SUPPLEMENTAL_ART_STAGES := ["leaderboard_populated", "achievement_toast"]
const OneMoreDaily = preload("res://scripts/runner/runner_daily_challenge.gd")
const OneMoreRoutes = preload("res://scripts/runner/runner_route_sequences.gd")
const OneMoreTarget = preload("res://scripts/progression/cosmetic_target.gd")
const RUNNER_OUTFITS := {
	"runner_outfit_cozy": {"body":"body_classic", "hat":"hat_beanie", "goggles":"goggles_ski", "scarf":"scarf_red", "trail":"trail_snowflake"},
	"runner_outfit_explorer": {"body":"body_classic", "hat":"hat_earwarmers", "goggles":"goggles_aviator", "scarf":"scarf_rainbow", "trail":"trail_fish"},
	"runner_outfit_research": {"body":"body_classic", "hat":"hat_headset", "goggles":"goggles_ski", "scarf":"scarf_bowtie", "trail":"trail_aurora"},
	"runner_outfit_royal": {"body":"body_classic", "hat":"hat_crown", "goggles":"goggles_aviator", "scarf":"scarf_rainbow", "trail":"trail_rainbow"},
}
const TIMEOUT_MSEC := 45000
var _enabled := false
var _status := "disabled"
var _route := ""
var _error := ""
var _synthetic := ""
var _ticket := 0
var _draws := 0
var _ready_draw := 0
var _read_callback: JavaScriptObject
var _command_callback: JavaScriptObject
var _feedback: Node
var _loader: Node
var _observed_player: RunnerPlayer
var _accepted := {"jump": 0, "slide": 0}
var _last_accepted: Dictionary = {}
var _pressure_settings: Dictionary = {}
var _equipment_evidence: Dictionary = {}
var _outfit_original: Dictionary = {}
var _outfit_route := ""
var _simulated_device := ""
var _shape_power_fixture: Dictionary = {}
var _fit_camera_original: Dictionary = {}
var _guidance_original: Dictionary = {}
var _one_more_original: Dictionary = {}
var _one_more_evidence: Dictionary = {}
var _restored_runner_restart_pending := false
var _supplemental_art_original: Dictionary = {}
var _supplemental_art_evidence: Dictionary = {}
var _supplemental_board: Node
var _supplemental_toast: Panel
var _route_redirect_evidence: Dictionary = {}

class LoaderStage:
	extends "res://scripts/utilities/scene_router.gd"
	func _request_threaded_load(_path: String) -> void:
		# Real production presentation at its resource-request boundary. Holding
		# only this fixture's backend is explicitly synthetic loader artwork QA.
		_loading_deadline_msec = -1

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)
	_gate("autoload_ready", {"web_feature": OS.has_feature("web")})
	if not OS.has_feature("web"):
		_gate("disabled_non_web")
		return
	var token := String(ProjectSettings.get_setting("qa/route_token", ""))
	var allowed: Variant = JavaScriptBridge.eval(
		"['127.0.0.1','localhost','[::1]'].includes(location.hostname) && "
		+ "new URLSearchParams(location.search).get('qa_token') === " + JSON.stringify(token), true)
	_gate("query_checked", {"token_length": token.length(), "allowed": allowed,
		"allowed_variant_type": typeof(allowed), "js_exists": FileAccess.file_exists("res://_qa_local/chrome_reference_bridge.js")})
	if token.is_empty() or not _query_gate_allowed(allowed):
		_gate("disabled_origin_or_token", {"token_length": token.length(), "allowed": allowed})
		return
	_enabled = true
	_status = "idle"
	if bool(ProjectSettings.get_setting("application/config/use_custom_user_dir", false)) \
			and String(ProjectSettings.get_setting("application/config/custom_user_dir_name", "")).begins_with("waddle-chrome-reference-"):
		SettingsManager.set_setting("online", "newsletter_status", "dismissed")
		SettingsManager.set_setting("notifications", "streak_prompt_status", "dismissed")
	var device: Variant = JavaScriptBridge.eval("new URLSearchParams(location.search).get('qa_device') || ''", true)
	if device is String and _set_simulated_device(device):
		get_viewport().size_changed.connect(_apply_simulated_safe_area)
	_read_callback = JavaScriptBridge.create_callback(_on_read)
	_command_callback = JavaScriptBridge.create_callback(_on_command)
	var js := FileAccess.get_file_as_string("res://_qa_local/chrome_reference_bridge.js")
	_gate("installing", {"js_bytes": js.length()})
	JavaScriptBridge.eval(js, true)
	var bridge := JavaScriptBridge.get_interface("__wwQA")
	if bridge == null:
		_gate("error_missing_js_interface")
		_fail("QA JS install produced no interface")
		return
	bridge.bind_callbacks(_read_callback, _command_callback)
	RenderingServer.frame_post_draw.connect(_on_draw)
	set_process(true)
	_gate("active")
	var initial: Variant = JavaScriptBridge.eval("new URLSearchParams(location.search).get('qa_route') || ''", true)
	if initial is String and not initial.is_empty():
		request_route(initial)

static func _query_gate_allowed(value: Variant) -> bool:
	# Web's JavaScriptBridge may marshal a JS boolean as Variant INT (observed
	# in Chrome), while native fixtures use BOOL. Accept only these exact true
	# representations; strings, null, floats and other integers remain denied.
	match typeof(value):
		TYPE_BOOL: return value
		TYPE_INT: return value == 1
	return false

func _set_simulated_device(name: String) -> bool:
	# Local copied QA export only, behind the origin/token gate. Never alter
	# production safe areas or claim that Chrome emulation is native evidence.
	if not _enabled or name != "iphone15promax": return false
	_simulated_device = name
	_apply_simulated_safe_area()
	return true

static func _simulated_phone_insets(size: Vector2) -> Vector4:
	var portrait := size.y >= size.x
	var raw := Vector4(0, 59, 0, 34) if portrait else Vector4(59, 0, 59, 21)
	var points := Vector2(430, 932) if portrait else Vector2(932, 430)
	var scaled := LayoutProfile.scale_safe_insets(raw, points, size)
	return Vector4(maxf(scaled.x, LayoutProfile.TOUCH_SAFE_FLOOR),
		maxf(scaled.y, LayoutProfile.TOUCH_SAFE_FLOOR),
		maxf(scaled.z, LayoutProfile.TOUCH_SAFE_FLOOR),
		maxf(scaled.w, LayoutProfile.TOUCH_SAFE_FLOOR))

func _apply_simulated_safe_area() -> void:
	if _enabled and _simulated_device == "iphone15promax":
		LayoutProfile.forced_insets = _simulated_phone_insets(get_viewport().get_visible_rect().size)

func _gate(phase: String, details: Dictionary = {}) -> void:
	var row := {"phase": phase, "engine_ms": Time.get_ticks_msec(), "details": details}
	print("[chrome-qa-gate] " + JSON.stringify(row))
	if OS.has_feature("web"):
		# One current scalar only, so failure stays diagnosable without history.
		JavaScriptBridge.eval("window.__wwQAGate = " + JSON.stringify(row), true)

func _on_draw() -> void:
	_draws += 1

func _process(_delta: float) -> void:
	var game := get_tree().current_scene as RunnerGame
	if game == null or game.player == null or game.player == _observed_player:
		return
	_observed_player = game.player
	# Production handlers connected at player creation, before this observer.
	game.player.jumped.connect(_on_accepted.bind("jump"))
	game.player.slid.connect(_on_accepted.bind("slide"))

func _on_accepted(kind: String) -> void:
	_accepted[kind] += 1
	_last_accepted = {"kind": kind, "engine_ms": Time.get_ticks_msec(), "pool": _audio_pool()}

func _on_read(_args: Array) -> void:
	JavaScriptBridge.eval("window.__wwQA._reply = " + JSON.stringify(snapshot()), true)

func _on_command(args: Array) -> void:
	if args.size() != 1 or not args[0] is String or String(args[0]).length() > 128:
		return
	var command: Variant = JSON.parse_string(args[0])
	if not command is Dictionary:
		return
	match String(command.get("op", "")):
		"route": request_route(String(command.get("name", "")))
		"release":
			if _status == "ready" and get_tree().current_scene is RunnerGame:
				_restore_fit_camera()
				_clear_supplemental_art_visuals()
				var game := get_tree().current_scene as RunnerGame
				if game._pause_layer == null: get_tree().paused = false
				_synthetic = "Released staged still; natural engine progression restored"
		"stop":
			_restore_supplemental_art_fixture()
			_restore_one_more_fixture()
			_restore_guidance_fixture()
			_restore_outfit_fixture()
			_status = "stopped"
			get_tree().quit()

func valid_route(name: String) -> bool:
	return name in HAZARD_STAGES or MENU_SCENES.has(name) or name in RUNNER_STAGES or name in GUIDANCE_STAGES or not _one_more_spec(name).is_empty() or not _outfit_look(name).is_empty() or name == "loader" \
		or not _equipment_route(name).is_empty() \
		or (name.begins_with("settings_") and name.trim_prefix("settings_") in SETTINGS)

static func _fit_route(name: String) -> Dictionary:
	var parts := name.split("_")
	if parts.size() != 5 or parts[0] != "fit" \
			or not parts[1] in ["emperor", "blue", "rockhopper", "macaroni", "adelie", "gentoo", "chinstrap", "king"] \
			or not parts[2] in ["bare", "cozy", "research", "aurora"] \
			or not parts[3] in ["waddle", "jump", "slide"] or not parts[4] in ["game", "rear", "quarter"]: return {}
	return {"body":parts[1], "outfit":parts[2], "action":parts[3], "camera":parts[4]}

static func _outfit_look(name: String) -> Dictionary:
	if RUNNER_OUTFITS.has(name): return RUNNER_OUTFITS[name].duplicate(true)
	var fit := _fit_route(name)
	if fit.is_empty(): return {}
	var look := {"body":{"emperor":"body_classic", "blue":"body_snowy", "rockhopper":"body_rockhopper", "macaroni":"body_macaroni",
		"adelie":"body_adelie", "gentoo":"body_gentoo", "chinstrap":"body_chinstrap", "king":"body_midnight"}[fit.body],
		"hat":"", "goggles":"", "scarf":"", "trail":""}
	var bundle := {"bare":[], "cozy":["hat_beanie", "scarf_red", "trail_snowflake"],
		"research":["hat_headset", "goggles_ski", "scarf_bowtie"], "aurora":["hat_crown", "scarf_rainbow", "trail_aurora"]}
	for id: String in bundle[fit.outfit]: look[String(CosmeticsDB.get_item(id).category)] = id
	return look

func _equipment_route(name: String) -> Dictionary:
	if not name.begins_with("equipment_"): return {}
	var key := name.trim_prefix("equipment_")
	if key.begins_with("category_") and key.trim_prefix("category_") in CosmeticsDB.CATEGORIES:
		return {"category":key.trim_prefix("category_"), "category_page":true}
	if key.ends_with("_none") and key.trim_suffix("_none") in ["hat","scarf","goggles","trail"]:
		return {"category":key.trim_suffix("_none"),"item_id":"", "none":true}
	var item := CosmeticsDB.get_item(key)
	if not item.is_empty(): return {"category":item["category"],"item_id":key,"none":false}
	return {}

func request_route(name: String) -> bool:
	if not _enabled or not valid_route(name) or _status == "routing":
		return false
	_restore_supplemental_art_fixture()
	_restore_one_more_fixture()
	_restore_guidance_fixture()
	_restore_outfit_fixture()
	_route_redirect_evidence.clear()
	_ticket += 1
	_route = name
	_status = "routing"
	_error = ""
	_synthetic = ""
	_equipment_evidence.clear()
	_shape_power_fixture.clear()
	_route_to.call_deferred(name, _ticket)
	return true

func _begin_supplemental_art_fixture(name: String) -> bool:
	if not _enabled or not name in SUPPLEMENTAL_ART_STAGES or not _offline_fixture_ready() \
			or not bool(ProjectSettings.get_setting("application/config/use_custom_user_dir", false)) \
			or not String(ProjectSettings.get_setting("application/config/custom_user_dir_name", "")).begins_with("waddle-chrome-reference-"):
		return false
	_restore_supplemental_art_fixture()
	var game := get_tree().current_scene as RunnerGame
	_supplemental_art_original = {"save": SaveManager.data.duplicate(true),
		"mode": Game.mode, "course_id": Game.course_id,
		"daily_context": Game.runner_daily_context.duplicate(true),
		"runner_context": game.daily_context.duplicate(true) if game != null else {}}
	Game.mode = Game.Mode.RUNNER
	Game.course_id = "runner"
	Game.runner_daily_context = {}
	_supplemental_art_evidence = {"name": name, "synthetic": true,
		"offline_profile": true, "save_restore_pending": true}
	return true

func _clear_supplemental_art_visuals() -> void:
	if is_instance_valid(_supplemental_toast):
		_supplemental_toast.free()
	_supplemental_toast = null
	if is_instance_valid(_supplemental_board) and _supplemental_board.is_inside_tree():
		# Invalidate pending responses before removing staged rows. The next
		# ordinary board uses its truthful offline state, with no request sent.
		var serial := int(_supplemental_board.get("_serial")) + 1
		_supplemental_board.set("_serial", serial)
		_supplemental_board.call("_receive", serial, false, {})
	_supplemental_board = null
	if not _supplemental_art_evidence.is_empty():
		_supplemental_art_evidence["staged_visuals_released"] = true

func _restore_supplemental_art_fixture() -> void:
	if _supplemental_art_original.is_empty():
		_clear_supplemental_art_visuals()
		return
	var game := get_tree().current_scene as RunnerGame
	if game != null:
		game.running = false
		game.set_process(false)
		game.daily_context = _supplemental_art_original["runner_context"].duplicate(true)
		_restored_runner_restart_pending = true
	SaveManager.data = _supplemental_art_original["save"].duplicate(true)
	Game.mode = _supplemental_art_original["mode"]
	Game.course_id = _supplemental_art_original["course_id"]
	Game.runner_daily_context = _supplemental_art_original["daily_context"].duplicate(true)
	# Rebuild the board's truthful local row after restoring its data.
	_clear_supplemental_art_visuals()
	_supplemental_art_original.clear()
	_supplemental_art_evidence.clear()
	SaveManager.save_now()
	Progression.fish_changed.emit(Progression.get_fish())

func _stage_populated_leaderboard(board: Node) -> bool:
	if _supplemental_art_evidence.get("name") != "leaderboard_populated" \
			or not board.has_method("_receive"):
		return false
	# Reuse the real response/render path. Offline export fencing blocks remote
	# transport; advancing the serial rejects any prior loading/error callback.
	var serial := int(board.get("_serial")) + 1
	board.set("_serial", serial)
	var entries: Array[Dictionary] = []
	for index: int in 4:
		entries.append({"rank": index + 1, "name": "QA Explorer %02d" % (index + 1),
			"value": 95000 - index * 2731, "is_me": index == 3})
	board.call("_receive", serial, true, {"entries": entries,
		"me": {"rank": 4, "value": 86807}})
	_supplemental_board = board
	var rows: Node = board.get("_rows")
	if not is_instance_valid(rows) or rows.get_child_count() != 3:
		return false
	_supplemental_art_evidence.merge({"guest_rows": rows.get_child_count(), "own_rank": 4,
		"source_asset": "res://assets/art/ui/menu/base_guest_icon_exact_v1.webp",
		"network_submission": false})
	_synthetic = "Synthetic offline leaderboard response; real guest/own row UI, no network request or submission; isolated save restored on route/error/stop/exit"
	return true

func _stage_achievement_toast(hud: RunnerHUD) -> bool:
	if _supplemental_art_evidence.get("name") != "achievement_toast" \
			or not is_instance_valid(hud) or not is_instance_valid(SceneRouter._toast_layer):
		return false
	_supplemental_toast = SceneRouter._make_achievement_toast("Power Player · Bronze")
	SceneRouter._toast_layer.add_child(_supplemental_toast)
	SceneRouter._place_achievement_toast(_supplemental_toast, hud)
	_supplemental_toast.resized.connect(SceneRouter._place_achievement_toast.bind(_supplemental_toast, hud))
	_supplemental_art_evidence.merge({"source_asset": "res://assets/art/ui/runner/inrun_v4/runner_surfaces_v4.webp",
		"achievement_granted": false, "hold_visible_still": true})
	_synthetic = "Synthetic achievement name in actual SceneRouter toast factory/placement on live runner HUD; held still without achievement grant or fade/motion claim; isolated save restored on route/error/stop/exit"
	return true

func _release_route_destination(path: String) -> String:
	var destination := SceneRouter.release_scene_destination(path)
	if destination != path:
		_route_redirect_evidence = {"requested_scene": path, "actual_scene": destination,
			"release_guard_honored": true, "deferred_race_art_rendered": false}
		_synthetic = "Deferred Race unavailable in release; redirected Home"
	return destination

static func _one_more_spec(name: String) -> Dictionary:
	if not ONE_MORE_MENU_STAGES.has(name) and not name in ONE_MORE_RUNNER_STAGES:
		return {}
	var spec := {"name": name, "daily": name in ["results_daily_success",
		"results_daily_failed", "runner_daily_hud"], "target_id": "hat_beanie",
		"ready_to_buy": name == "customize_target_ready", "best_distance": 90.0}
	var route_seeds := {"runner_route_ridge": 0, "runner_route_switchback": 1,
		"runner_route_ramp": 2}
	if route_seeds.has(name):
		spec["seed"] = route_seeds[name]
		spec["route_plan"] = OneMoreRoutes.for_chunk(int(spec["seed"]), 12)
	return spec

func _begin_one_more_fixture(name: String) -> bool:
	var spec := _one_more_spec(name)
	if not _enabled or spec.is_empty() or not _offline_fixture_ready() \
			or not bool(ProjectSettings.get_setting("application/config/use_custom_user_dir", false)) \
			or not String(ProjectSettings.get_setting("application/config/custom_user_dir_name", "")).begins_with("waddle-chrome-reference-"):
		return false
	_restore_one_more_fixture()
	# Full isolated-profile backup includes mission/achievement/activity keys that
	# shipping finish code may change. Never copy or import a real player profile.
	_one_more_original = {"save": SaveManager.data.duplicate(true),
		"prompts": SettingsManager.get_setting("gameplay", "tutorial_prompts"),
		"mode": Game.mode, "course_id": Game.course_id,
		"daily_context": Game.runner_daily_context.duplicate(true)}
	var old_game := get_tree().current_scene as RunnerGame
	_one_more_original["runner_context"] = old_game.daily_context.duplicate(true) \
			if old_game != null else {}
	if old_game != null:
		old_game.running = false
	SaveManager.data = SaveManager.default_save()
	SaveManager.data["runner_guidance"] = {"started": true, "step": 3, "skipped": false}
	SettingsManager.set_setting("gameplay", "tutorial_prompts", false)
	var cost := int(CosmeticsDB.get_item(String(spec["target_id"])).get("cost", 0))
	if cost <= 0:
		_restore_one_more_fixture()
		return false
	SaveManager.data["fish"] = cost if spec["ready_to_buy"] else 270
	SaveManager.data[OneMoreTarget.SAVE_KEY] = spec["target_id"]
	SaveManager.data["stats"]["runner_best_distance"] = spec["best_distance"]
	Game.mode = Game.Mode.RUNNER
	Game.course_id = "runner_daily" if spec["daily"] else "runner"
	Game.runner_daily_context = OneMoreDaily.for_day("2026-10-20") if spec["daily"] else {}
	if spec["daily"]:
		SaveManager.data = OneMoreDaily.record_result(SaveManager.data,
				Game.runner_daily_context, 900.0, 1600, 12, false)
	_one_more_evidence = spec.duplicate(true)
	_one_more_evidence.merge({"synthetic": true, "offline_profile": true,
		"save_restore_pending": true, "daily_context": Game.runner_daily_context.duplicate(true),
		"catalogue_unchanged": true})
	return true

func _restore_one_more_fixture() -> void:
	if _one_more_original.is_empty(): return
	# Stop fixture-owned progression before restoring keys. Otherwise the old
	# scene's next tick/exit checkpoint could write synthetic progress back.
	var game := get_tree().current_scene as RunnerGame
	if game != null:
		game.running = false
		game.set_process(false)
		game.daily_context = _one_more_original.get("runner_context", {}).duplicate(true)
	# The old player/track still belong to the staged run, even when elapsed is
	# near zero. The next runner stage must rebuild them through real restart.
	_restored_runner_restart_pending = true
	SaveManager.data = _one_more_original["save"].duplicate(true)
	Game.mode = _one_more_original["mode"]
	Game.course_id = _one_more_original["course_id"]
	Game.runner_daily_context = _one_more_original["daily_context"].duplicate(true)
	SettingsManager.set_setting("gameplay", "tutorial_prompts", _one_more_original["prompts"])
	_one_more_original.clear()
	_one_more_evidence.clear()
	SaveManager.save_now()
	# An ordinary wardrobe route may reuse the fixture's scene. Refresh its
	# wallet readout after restoring the model, just as fixture staging does.
	Progression.fish_changed.emit(Progression.get_fish())

func _offline_fixture_ready() -> bool:
	if not OS.has_feature("web"): return false
	return _query_gate_allowed(JavaScriptBridge.eval(
		"!!window.__wwQAOffline && window.__wwQAOffline.mode === 'offline_visual_qa' && "
		+ "window.__wwQAOffline.remote_connections_allowed === false && "
		+ "!!window.__ww_auth && window.__ww_auth.signedIn === false", true))

func _begin_guidance_fixture(name: String) -> bool:
	if not _enabled or not name in GUIDANCE_STAGES or not _offline_fixture_ready() \
			or not bool(ProjectSettings.get_setting("application/config/use_custom_user_dir", false)) \
			or not String(ProjectSettings.get_setting("application/config/custom_user_dir_name", "")).begins_with("waddle-chrome-reference-"):
		return false
	_restore_guidance_fixture()
	_guidance_original = {"present": SaveManager.data.has("runner_guidance"),
		"value": SaveManager.data.get("runner_guidance"),
		"prompts": SettingsManager.get_setting("gameplay", "tutorial_prompts")}.duplicate(true)
	SaveManager.data["runner_guidance"] = {"started": true, "step": 0, "skipped": false}
	SettingsManager.set_setting("gameplay", "tutorial_prompts", true)
	return true

func _restore_guidance_fixture() -> void:
	if _guidance_original.is_empty(): return
	if _guidance_original.present: SaveManager.data["runner_guidance"] = _guidance_original.value
	else: SaveManager.data.erase("runner_guidance")
	SettingsManager.set_setting("gameplay", "tutorial_prompts", _guidance_original.prompts)
	_guidance_original.clear()
	SaveManager.save_now()

func _begin_outfit_fixture(name: String) -> bool:
	# Additional protection for owned/equipped fixture mutation. The general
	# route gate already verified localhost and the exact query token.
	if not _enabled or _outfit_look(name).is_empty() or not _offline_fixture_ready() \
			or not bool(ProjectSettings.get_setting("application/config/use_custom_user_dir", false)) \
			or not String(ProjectSettings.get_setting("application/config/custom_user_dir_name", "")).begins_with("waddle-chrome-reference-"):
		return false
	if not SaveManager.data.get("equipped", {}) is Dictionary \
			or not SaveManager.data.get("unlocked_cosmetics", []) is Array:
		return false
	_restore_outfit_fixture()
	for key: String in ["equipped", "unlocked_cosmetics"]:
		_outfit_original[key] = {"present":SaveManager.data.has(key),
			"value":SaveManager.data.get(key, null)}
	_outfit_original = _outfit_original.duplicate(true)
	var owned: Array = SaveManager.data.get("unlocked_cosmetics", []).duplicate()
	var look := _outfit_look(name)
	for id: String in look.values():
		if not id.is_empty() and not id in owned: owned.append(id)
	# Do not invoke purchase/equip APIs or generate wallet events. Only this
	# copied offline QA profile is seeded, before the real player is created.
	SaveManager.data["unlocked_cosmetics"] = owned
	SaveManager.data["equipped"] = look
	_outfit_route = name
	return true

func _restore_outfit_fixture() -> void:
	_restore_fit_camera()
	if _outfit_original.is_empty(): return
	for key: String in _outfit_original:
		var original: Dictionary = _outfit_original[key]
		if original.present: SaveManager.data[key] = original.value
		else: SaveManager.data.erase(key)
	_outfit_original.clear()
	_outfit_route = ""
	# A real runner tick may have autosaved while the fixture was active.
	# Persist the restored keys before stop/exit, in this verified QA identity.
	SaveManager.save_now()

func _exit_tree() -> void:
	if is_instance_valid(SaveManager):
		_restore_supplemental_art_fixture()
		_restore_one_more_fixture()
		_restore_guidance_fixture()
		_restore_outfit_fixture()

func _route_to(name: String, ticket: int) -> void:
	var deadline := Time.get_ticks_msec() + TIMEOUT_MSEC
	for key: String in _pressure_settings:
		SettingsManager.set_setting("accessibility", key, _pressure_settings[key])
	_pressure_settings.clear()
	# Let normal boot/title finish before entering a real production route.
	while SceneRouter.is_busy() or SceneRouter.is_presenting() or get_tree().current_scene == null \
			or get_tree().current_scene.scene_file_path == "res://scenes/ui/main.tscn":
		if not _before_deadline(deadline, ticket): return
		await get_tree().process_frame
	if not await _await_startup_reveal(deadline, ticket): return
	if is_instance_valid(_feedback):
		_feedback.call("_close")
		_feedback = null
	if is_instance_valid(_loader):
		_loader.queue_free()
		_loader = null
	var old_game := get_tree().current_scene as RunnerGame
	if old_game != null and old_game._pause_layer != null: old_game._close_pause()
	get_tree().paused = false
	if name in HAZARD_STAGES:
		await _stage_hazard_reference(name, deadline, ticket)
		return
	if name.begins_with("runner_world_") or name in ["runner_distance_km", "runner_ice", "runner_ice_grounding", "runner_seal", "runner_seal_jump", "runner_seal_left", "runner_seal_right", "runner_hud"] or name.begins_with("avalanche_pressure_"):
		if not _begin_hazard_guidance_fixture():
			_fail("Hazard fixture requires isolated offline QA profile")
			return
	var runner := name in RUNNER_STAGES or name in GUIDANCE_STAGES or name in ONE_MORE_RUNNER_STAGES or not _outfit_look(name).is_empty()
	if not _one_more_spec(name).is_empty() and not _begin_one_more_fixture(name):
		_fail("One-more-run fixture requires an isolated offline QA profile")
		return
	if not _outfit_look(name).is_empty() and not _begin_outfit_fixture(name):
		_fail("Outfit fixture requires an isolated offline QA profile")
		return
	if name in GUIDANCE_STAGES and not _begin_guidance_fixture(name):
		_fail("Guidance fixture requires an isolated offline QA profile")
		return
	if name in SUPPLEMENTAL_ART_STAGES and not _begin_supplemental_art_fixture(name):
		_fail("Supplemental art fixture requires an isolated offline QA profile")
		return
	var path := Game.SCENE_RUNNER if runner else String(MENU_SCENES.get(name, Game.SCENE_SETTINGS))
	if ONE_MORE_MENU_STAGES.has(name): path = ONE_MORE_MENU_STAGES[name]
	if not _equipment_route(name).is_empty(): path = "res://scenes/menus/customize.tscn"
	if name == "loader": path = Game.SCENE_MAIN_MENU
	path = _release_route_destination(path)
	# First-entry regression: force a real new wardrobe instance when returning
	# from another wardrobe state. Never call category/selection rebuild helpers.
	if name == "customize_first_open" and get_tree().current_scene.scene_file_path == path:
		SceneRouter.go_to(Game.SCENE_MAIN_MENU)
		while get_tree().current_scene == null or get_tree().current_scene.scene_file_path != Game.SCENE_MAIN_MENU \
				or SceneRouter.is_busy() or SceneRouter.is_presenting():
			if not _before_deadline(deadline, ticket): return
			await get_tree().process_frame
	if get_tree().current_scene.scene_file_path != path:
		SceneRouter.go_to(path)
		while get_tree().current_scene == null or get_tree().current_scene.scene_file_path != path \
				or SceneRouter.is_busy() or SceneRouter.is_presenting():
			if not _before_deadline(deadline, ticket): return
			await get_tree().process_frame
	var scene := get_tree().current_scene
	if scene.has_method("_dismiss_save_prompt"): scene.call("_dismiss_save_prompt")
	if runner:
		await _stage_runner(scene as RunnerGame, name, deadline, ticket)
		if _status == "error": return
	elif name == "leaderboard_populated":
		if not _stage_populated_leaderboard(scene):
			_fail("Supplemental leaderboard state unavailable")
			return
	elif name == "mode_select" and not _route_redirect_evidence.is_empty():
		scene.call("restore_navigation_state", {"panel": "home"})
	elif ONE_MORE_MENU_STAGES.has(name):
		Progression.fish_changed.emit(Progression.get_fish())
		Progression.cosmetics_changed.emit()
		if name == "home_target":
			scene.call("restore_navigation_state", {"panel": "home"})
			scene.call("_refresh_target_card")
		else:
			scene.call("_reset_try_on")
			scene.call("_select_category", "hat")
			scene.call("_select_item", "hat_beanie")
			var library: Node = scene.get("_outfit_library")
			while library.get("state") == "loading":
				if not _before_deadline(deadline, ticket): return
				await get_tree().process_frame
			if library.get("state") != "ready":
				_fail("Target fixture artwork unavailable")
				return
		_one_more_evidence["cosmetic_target"] = OneMoreTarget.summary()
		_synthetic = "Synthetic Beanie saving target: 270 fish saved toward its 350-fish catalogue price (ready fixture uses actual full price); shipping menu/wardrobe and actual item art, no purchase/equip. All save keys restored on next route/error/stop/exit"
	elif name == "loader":
		_loader = LoaderStage.new()
		add_child(_loader)
		_loader.call("go_to", Game.SCENE_RUNNER)
		_synthetic = "Real SceneRouter loader held at resource-request boundary; no resource load/performance claim"
	elif name.begins_with("settings_"):
		scene.call("restore_navigation_state", {"category": name.trim_prefix("settings_")})
	elif name == "cosmetic_shop_funded":
		# Explicit isolated-save fixture; the origin/token gate and export's
		# offline transport fence remain mandatory. No real profile is copied.
		SaveManager.data = SaveManager.default_save()
		SaveManager.set_value("fish", 10000)
		Progression.fish_changed.emit(Progression.get_fish())
		Progression.cosmetics_changed.emit()
		_synthetic = "Isolated QA save reset with 10,000 synthetic fish; real shop UI and local unlock path, all remote transport blocked"
	elif name in ["main_menu", "base_camp", "missions", "account", "account_name", "feedback", "signin"]:
		var panel := "home" if name in ["main_menu", "feedback", "signin"] else ("account" if name == "account_name" else name)
		if scene.has_method("_dismiss_name_prompt"): scene.call("_dismiss_name_prompt")
		scene.call("restore_navigation_state", {"panel": panel})
		if name == "account_name":
			scene.call("_show_name_prompt")
			_synthetic = "Real name editor opened; no name submitted or account mutation"
		if name == "signin":
			scene.call("_show_save_prompt")
			_synthetic = "Real save reminder opened for design capture; no sign-in request sent"
		if name == "feedback":
			_feedback = preload("res://scripts/ui/feedback_form.gd").new()
			_feedback.call("open", scene)
	elif not _equipment_route(name).is_empty():
		var requested := _equipment_route(name)
		var saved_before: Dictionary = Progression.equipped().duplicate(true)
		scene.call("_reset_try_on")
		scene.call("_select_category",requested["category"])
		if requested.has("item_id"): scene.call("_select_item",requested["item_id"])
		_equipment_evidence = requested.duplicate(true)
		_equipment_evidence["item_id"] = String(scene.get("_selected_id"))
		_equipment_evidence["temporary_preview"] = true
		_equipment_evidence["saved_equipment_unchanged"] = saved_before == Progression.equipped()
		var library: Node = scene.get("_outfit_library")
		while library.get("state") == "loading":
			if not _before_deadline(deadline,ticket): return
			await get_tree().process_frame
		if library.get("state") != "ready":
			_fail("Requested equipment outfit artwork unavailable")
			return
		_equipment_evidence["outfit_state"] = library.get("state")
		_equipment_evidence["outfit_key"] = library.get("requested_key")
		_synthetic = "Real equipment category and temporary item preview; no purchase, equip or currency mutation"
	elif name == "customize_first_open":
		var library: Node = scene.get("_outfit_library")
		while library.get("state") == "loading":
			if not _before_deadline(deadline, ticket): return
			await get_tree().process_frame
		if library.get("state") != "ready":
			_fail("First-open wardrobe artwork unavailable")
			return
		_equipment_evidence = {"first_open": true, "category_rebuilt_by_fixture": false,
			"item_id": String(scene.get("_selected_id")), "outfit_state": library.get("state")}
		_synthetic = "Normal wardrobe scene entry after artwork load; no fixture category selection, rebuild, purchase or equip"
	elif name in ["customize", "customize_trails", "customize_insufficient"]:
		scene.call("_select_category", "trail" if name == "customize_trails" else "body")
		if name == "customize_insufficient":
			scene.call("_select_item", "body_chinstrap")
			_synthetic = "Unowned Chinstrap preview selected; no purchase, equip, or currency mutation"
	if _status == "error": return
	# Real submitted draws plus wall time; no readback or force_draw.
	var start_draw := _draws
	var settle_until := Time.get_ticks_msec() + 900
	while _draws - start_draw < 8 or Time.get_ticks_msec() < settle_until:
		if not _before_deadline(deadline, ticket): return
		await get_tree().process_frame
	_ready_draw = _draws
	_status = "ready"

func _restart_runner_for_stage(game: RunnerGame, name: String) -> void:
	game.set_process(true)
	if bool(ProjectSettings.get_setting("application/config/use_custom_user_dir", false)) \
			and String(ProjectSettings.get_setting("application/config/custom_user_dir_name", "")).begins_with("waddle-chrome-reference-"):
		SettingsManager.set_setting("online", "newsletter_status", "dismissed")
		SettingsManager.set_setting("notifications", "streak_prompt_status", "dismissed")
	var restart_needed := _restored_runner_restart_pending
	if name in ONE_MORE_RUNNER_STAGES:
		game.daily_context = Game.runner_daily_context.duplicate(true)
		restart_needed = true
	else:
		# Every legacy catalogue runner stage depicts normal Waddle Run. A live
		# scene retains its own context independently of the restored Game value.
		restart_needed = restart_needed or not game.daily_context.is_empty()
		game.daily_context = {}
		restart_needed = restart_needed or name in GUIDANCE_STAGES \
				or not _outfit_look(name).is_empty() or game._dead or game.elapsed > 0.5
	_restored_runner_restart_pending = false
	if restart_needed:
		if name in GUIDANCE_STAGES:
			# The isolated checkpoint must precede resident opening chunk creation.
			game._guidance.load_state(SaveManager.data["runner_guidance"])
		game.restart()

func _stage_runner(game: RunnerGame, name: String, deadline: int, ticket: int) -> void:
	# Normal production renderer and real action timing. These extra reference
	# views omit synthetic power grants; they never replace or pose the model.
	var character_review := name.begins_with("runner_character_")
	if character_review:
		name = {"runner_character_waddle": "runner_hud", "runner_character_jump": "runner_jump_apex",
			"runner_character_slide": "runner_slide"}[name]
	_restart_runner_for_stage(game, name)
	if not _guidance_original.is_empty() and not name in GUIDANCE_STAGES:
		game._guidance.load_state(SaveManager.data["runner_guidance"])
		game.hud.set_guidance({})
	while not game.running or not game._presentation_started:
		if not _before_deadline(deadline, ticket): return
		await get_tree().process_frame
	if name in ONE_MORE_RUNNER_STAGES:
		await _stage_one_more_runner(game, name, deadline, ticket)
		return
	if name == "runner_start":
		game.hud.set_guidance({})
		game.hud.show_message("GO!")
		get_tree().paused = true
		_synthetic = "Shipping GO card re-shown on isolated live run, then paused for layout review; no countdown timing or physical-device claim"
		return
	if name in GUIDANCE_STAGES:
		await _stage_guidance(game, name, deadline, ticket)
		return
	if not _outfit_look(name).is_empty():
		await _stage_outfit(game, name, deadline, ticket)
		return
	if name.begins_with("avalanche_pressure_"):
		await _stage_pressure(game, name, deadline, ticket)
		return
	if name.begins_with("runner_world_"):
		await _stage_world_props(game, name, deadline, ticket)
		return
	if name == "runner_distance_km":
		while game.elapsed < 2.0 or game.hud._start_card.visible:
			if not _before_deadline(deadline, ticket): return
			await get_tree().process_frame
		get_tree().paused = true
		game.hud.set_stats(1120.0, 15, 8430, 1, 3, 18)
		game.hud._tick_score(10.0)
		_synthetic = "QA metric fixture:1120m rendered by shipping HUD formatter, paused; no claim of actual travelled distance."
		return
	if name in ["runner_seal", "runner_seal_jump", "runner_seal_left", "runner_seal_right"]:
		await _stage_seal(game, deadline, ticket, name == "runner_seal_left", name == "runner_seal_jump")
		return
	if name in ["runner_ice", "runner_ice_grounding"]:
		await _stage_ice(game, deadline, ticket, name == "runner_ice_grounding")
		return
	if name in ["achievement_toast", "runner_hud", "runner_jump", "runner_jump_apex", "runner_slide", "pause"]:
		var shape_only: bool = character_review or name == "runner_hud" and (ProjectSettings.get_setting("qa/hero_shape_enabled", false) == true or ProjectSettings.get_setting("qa/hero_motion_enabled", false) == true)
		# Gate 1 needs an unobscured shape. Keep normal movement/camera/lighting,
		# but do not create the synthetic magnet/shield/double-fish celebration.
		# Other gallery routes retain their original power-up presentation fixture.
		if not shape_only and name != "achievement_toast":
			for id: StringName in RunnerConfig.POWERUP_IDS: game.player.grant_powerup(id)
		elif not game.player.powerups.is_empty():
			_fail("Shape review requires a fresh runner without active power-ups")
			return
		var start := game.elapsed
		while game.elapsed - start < 2.25 and not game._dead:
			if not _before_deadline(deadline, ticket): return
			await get_tree().process_frame
			if shape_only and not game.player.powerups.is_empty():
				_fail("Natural power-up pickup obscured the shape fixture; no capture accepted")
				return
		if game._dead:
			_fail("Natural collision ended run before HUD stage")
			return
		if name == "pause":
			game._toggle_pause()
		elif name in ["runner_jump", "runner_jump_apex", "runner_slide"]:
			if name.begins_with("runner_jump"): game.player.jump()
			else: game.player.slide()
			var action_elapsed := game.elapsed
			var sample_time := RunnerConfig.JUMP_SPEED / RunnerConfig.GRAVITY if name == "runner_jump_apex" else 0.16
			while game.elapsed - action_elapsed < sample_time:
				if not _before_deadline(deadline, ticket): return
				await get_tree().process_frame
			get_tree().paused = true
		else:
			get_tree().paused = true
		if name == "achievement_toast":
			if not _stage_achievement_toast(game.hud):
				_fail("Supplemental achievement toast unavailable")
			return
		if shape_only:
			var ribbon_accumulator := game.vfx._ribbon_acc if game.vfx != null else 0.0
			if not is_zero_approx(ribbon_accumulator):
				_fail("Shape review retained power-up ribbon effects")
				return
			_shape_power_fixture = {"synthetic_grants_skipped": true, "active_powerups_at_freeze": game.player.powerups.duplicate(),
				"power_ribbon_accumulator": ribbon_accumulator, "natural_powerup_seen": false,
				"effects_cleared": false, "ordinary_movement_camera_lighting_preserved": true}
			_synthetic = "Shape gate: synthetic power grants skipped; no magnet or power-up ribbons; real movement/camera/lighting preserved, then tree paused"
		else:
			_synthetic = "Three synthetic power grants; real movement/timers, then tree paused for Chrome still"
		if name in ["runner_jump", "runner_jump_apex", "runner_slide"]:
			_synthetic += "; one real player action method invoked, accepted signal observed"
	else:
		game.player.powerups.clear()
		var start := game.elapsed
		while game.elapsed - start < 2.25 and not game._dead:
			if not _before_deadline(deadline, ticket): return
			await get_tree().process_frame
		if game._dead:
			_fail("Natural collision ended run before catch stage")
			return
		for hit: int in 3:
			game.player.invulnerable_for = 0.0
			game.player.take_hit()
		var target := 0.05 if name == "avalanche_catch_start" else (0.9 if name == "avalanche_catch_lift" else (1.8 if name == "avalanche_catch" else 0.0))
		while (game._catch_elapsed < target if target > 0.0 else not game._world_covered):
			if not _before_deadline(deadline, ticket): return
			await get_tree().process_frame
		if name == "results_completed":
			game.hud.show_game_over({"score":int(game._score),"distance":game.player.distance,
				"fish":game.fish,"best":Progression.runner_high_score(),"is_new_best":true,
				"missions":["Collect 15 fish in one run","Run 150 m at x2 or better in one run"]})
		if name == "results_rewards":
			game.hud.show_game_over({"score":159,"distance":340,"fish":12,"fish_banked":12,"best":159,"is_new_best":true,
				"missions":["Jump 15 times in total"],
				"mission_rows":[{"id":"dist_total","text":"Run 600 m in total","current":340,"target":600,"progress":340.0/600.0,"done":false},
					{"id":"fish_total","text":"Collect 80 fish in total","current":12,"target":80,"progress":0.15,"done":false},
					{"id":"jump_total","text":"Jump 15 times in total","current":15,"target":15,"progress":1.0,"done":true}],
				"board":{"completed":1,"total":3,"fish_reward":25,"xp_reward":120,"pending_next_board":false},
				"mission_rewards":{"fish":0,"xp":0,"stars":0}})
		if name in ["results", "results_completed", "results_rewards"]:
			var finish_at := Time.get_ticks_msec() + 1300
			while Time.get_ticks_msec() < finish_at:
				if not _before_deadline(deadline, ticket): return
				await get_tree().process_frame
		get_tree().paused = true
		_synthetic = "Three actual take_hit calls with iframes cleared; natural catch/fade timing, paused still"
		if name == "results_completed": _synthetic += "; two synthetic completed-goal descriptions in real Results UI, no progression mutation"
		if name == "results_rewards": _synthetic += "; synthetic starter-board summary/receipt in shipping Results UI, no grant or progression mutation"

func _stage_one_more_runner(game: RunnerGame, name: String, deadline: int, ticket: int) -> void:
	var spec := _one_more_spec(name)
	game.hud.set_guidance({})
	game._begin_distance_feedback()
	if spec.has("route_plan"):
		await _stage_authored_route(game, spec, deadline, ticket)
		return
	if name in ["runner_record_before", "runner_record_after"]:
		var stop_distance := 65.0 if name == "runner_record_before" else 93.0
		while game.player.distance < stop_distance and not game._dead:
			if not _before_deadline(deadline, ticket): return
			await get_tree().process_frame
		if game._dead:
			_fail("Natural collision ended run before distance-record stage")
			return
		_one_more_evidence["distance_feedback"] = game._feedback.target_model()
		_one_more_evidence["actual_distance"] = game.player.distance
		get_tree().paused = true
		_synthetic = "Synthetic saved 90 m distance best; shipping marker/HUD and actual warmup movement to %s the threshold, then paused. No marker/camera/model pose fabricated; all isolated save keys restored" % ("before" if name.ends_with("before") else "after")
		return
	var begin := game.elapsed
	while game.elapsed - begin < 2.5 and not game._dead:
		if not _before_deadline(deadline, ticket): return
		await get_tree().process_frame
	if game._dead:
		_fail("Natural collision ended run before supplemental runner stage")
		return
	if name == "runner_daily_hud":
		game.hud.set_guidance({})
		game.hud.show_message("")
		_one_more_evidence["run_mode"] = game._run_mode()
		_one_more_evidence["actual_distance"] = game.player.distance
		get_tree().paused = true
		_synthetic = "Fixed 2026-10-20 daily context and synthetic prior daily best; shipping opening-seconds HUD/movement. Guide and GO hidden for caption readability, then paused; all isolated save keys restored"
		return
	game.player.powerups.clear()
	if name == "results_daily_success":
		# Finite-course completion exceeds a 45 s capture route. Seed an explicitly
		# synthetic result checkpoint, then use the real finish/receipt/save flow.
		game.player.distance = OneMoreDaily.TARGET_DISTANCE
		game.fish = 12
		game._score = 1950.0
		game.missions.note_distance(game.player.distance)
		game._finish_run(true)
		_synthetic = "Synthetic 1,200 m / 12 fish / 1,950 score checkpoint in isolated offline daily; actual shipping _finish_run(true), completion/mission/bank receipt and Results. Not evidence of a traversed 1,200 m course; all save keys restored"
	else:
		for hit: int in RunnerConfig.MAX_HITS:
			game.player.invulnerable_for = 0.0
			game.player.take_hit(0.0, null, "low")
		_synthetic = "Synthetic ridge contacts: actual take_hit(0,null,low) calls with iframes cleared after natural warmup movement; real lethal hazard context, catch and shipping Results. Not a collision-detection test; all isolated save keys restored"
	while not game._pending_results.is_empty():
		if not _before_deadline(deadline, ticket): return
		await get_tree().process_frame
	var settle_until := Time.get_ticks_msec() + 1300
	while Time.get_ticks_msec() < settle_until:
		if not _before_deadline(deadline, ticket): return
		await get_tree().process_frame
	_one_more_evidence["run_mode"] = game._run_mode()
	_one_more_evidence["damage_context"] = game.player.final_damage_context()
	_one_more_evidence["daily_summary"] = OneMoreDaily.summary(SaveManager.data,
			game.daily_context) if not game.daily_context.is_empty() else {}
	_one_more_evidence["cosmetic_target"] = OneMoreTarget.summary()
	get_tree().paused = true

func _stage_authored_route(game: RunnerGame, spec: Dictionary, deadline: int, ticket: int) -> void:
	game.track.reset(int(spec["seed"]), game.track._dressing_density, {})
	var plan: Dictionary = spec["route_plan"]
	var first_hazard: Dictionary = plan["hazards"][0]
	var hazard_distance := float(plan["chunk_index"]) * RunnerConfig.CHUNK_LENGTH \
			- float(first_hazard["z"])
	var approach := hazard_distance - 28.0
	var original_immunity := game.player.invulnerable_for
	while game.player.distance < approach and not game._dead:
		if not _before_deadline(deadline, ticket):
			game.player.invulnerable_for = original_immunity
			return
		game.player.invulnerable_for = 1.0
		# Actual input API avoids earlier automatic launches, so the still shows
		# the approaching choice rather than an unrelated ramp's airborne pose.
		for chunk: RunnerTrack.RunnerChunk in game.track._chunks:
			if chunk.index >= int(plan["chunk_index"]): continue
			for node: Node in chunk.get_children():
				if not node is Area3D or node.get_meta("kind", "") != "ramp": continue
				var ahead := game.player.global_position.z - (node as Node3D).global_position.z
				if ahead > 0.0 and ahead < 30.0 and int(node.get_meta("lane", -1)) == game.player.lane:
					game.player.move_lane(1 if game.player.lane < 2 else -1)
		await get_tree().process_frame
	game.player.invulnerable_for = original_immunity
	if game._dead:
		_fail("Run ended before authored-route approach")
		return
	var authored: RunnerTrack.RunnerChunk = null
	for chunk: RunnerTrack.RunnerChunk in game.track._chunks:
		if chunk.index == int(plan["chunk_index"]): authored = chunk
	if authored == null or authored.get_meta("route_sequence", {}) != plan \
			or authored.obstacles.size() != (plan["hazards"] as Array).size():
		_fail("Actual seeded track did not produce the requested authored route")
		return
	var settle_start := game.elapsed
	while not _ice_visual_ready(game.player, game.elapsed, settle_start):
		if not _before_deadline(deadline, ticket): return
		await get_tree().process_frame
	_one_more_evidence["actual_route_plan"] = authored.get_meta("route_sequence").duplicate(true)
	_one_more_evidence["first_hazard_ahead_m"] = hazard_distance - game.player.distance
	_one_more_evidence["actual_distance"] = game.player.distance
	_one_more_evidence["nearby_geometry"] = _ice_snapshot(game)
	get_tree().paused = true
	_synthetic = "Seed %d; shipping authored chunk 12 after actual movement through the introductory course to its approach. Temporary immunity and actual lane inputs avoid earlier ramps; original immunity restored and real visual tick settled. Paused about 28 m before first hazard; no inserted 3D props, model/camera override or route artwork replacement. All isolated save keys restored" % int(spec["seed"])

func _stage_guidance(game: RunnerGame, name: String, deadline: int, ticket: int) -> void:
	# Only the isolated initial checkpoint is seeded. Traverse the shipping
	# opening; collision-qualified clears, not synthetic signals, advance it.
	var target := GUIDANCE_STAGES.find(name)
	if target >= 1:
		game.player.move_lane(1)
	if target >= 2:
		# Let the actual lane movement settle before returning to the lesson lane.
		var lane_start := game.elapsed
		while game.elapsed - lane_start < 0.3 and not game._dead:
			if not _before_deadline(deadline, ticket): return
			await get_tree().process_frame
		game.player.move_lane(-1)
	var attempted: Dictionary = {}
	while int(game._guidance.state.step) < target and not game._dead:
		if not _before_deadline(deadline, ticket): return
		var step := int(game._guidance.state.step)
		var expected_kind := "low" if step == 1 else "bar"
		for node: Node in get_tree().get_nodes_in_group(RunnerConfig.GROUP_HAZARD):
			if not node is Node3D or String(node.get_meta("kind", "")) != expected_kind:
				continue
			if attempted.has(node.get_instance_id()): continue
			var hazard := node as Node3D
			var ahead := game.player.global_position.z - hazard.global_position.z
			var lead_seconds := RunnerConfig.JUMP_SPEED / RunnerConfig.GRAVITY if step == 1 else 0.22
			if ahead <= 0.0 or ahead > game.player.speed * lead_seconds: continue
			attempted[node.get_instance_id()] = true
			if step == 1: game.player.jump()
			else: game.player.slide()
			break
		await get_tree().process_frame
	if game._dead or int(game._guidance.state.step) != target or not game.guidance_model().get("visible", false):
		_fail("Real obstacle clears did not produce requested visible guidance checkpoint")
		return
	get_tree().paused = true
	_synthetic = "Isolated QA guide checkpoint reset; real lane movement and collision-qualified jump/slide clears through shipping guided opening; no synthetic clear signals, immunity or teleports; tree paused for still, original checkpoint restored on next route/stop"

func _stage_outfit(game: RunnerGame, name: String, deadline: int, ticket: int) -> void:
	var start := game.elapsed
	while game.elapsed - start < 2.25 and not game._dead:
		if not _before_deadline(deadline, ticket): return
		await get_tree().process_frame
	var fit := _fit_route(name)
	if not fit.is_empty() and fit.action != "waddle" and not game._dead:
		if fit.action == "jump": game.player.jump()
		else: game.player.slide()
		var action_start := game.elapsed
		var sample_time := RunnerConfig.JUMP_SPEED / RunnerConfig.GRAVITY if fit.action == "jump" else 0.16
		while game.elapsed - action_start < sample_time and not game._dead:
			if not _before_deadline(deadline, ticket): return
			await get_tree().process_frame
		var expected := RunnerPlayer.State.JUMP if fit.action == "jump" else RunnerPlayer.State.SLIDE
		if game.player.state != expected:
			_fail("Requested real fit action was not active at sampling time")
			return
	if game._dead or game.player == null:
		_fail("Natural collision ended run before outfit stage")
		return
	if not game.player.powerups.is_empty():
		_fail("Outfit stage encountered a power-up; clean movement still required")
		return
	if not _outfit_live_matches(game, name):
		_fail("Live player does not carry the requested outfit/trail state")
		return
	get_tree().paused = true
	_synthetic = "Temporary owned/equipped outfit in isolated offline QA profile; real RunnerGame restart and2.25s movement, no synthetic powers/hits/immunity; live scene paused for still. Original equipment/ownership restored before next route, error, stop or exit"
	if not fit.is_empty():
		_apply_fit_camera(game, fit.camera)
		_synthetic += "; fit action=" + fit.action + ", camera=" + fit.camera + (" (original game camera)" if fit.camera == "game" else " (QA close view; transform/FOV restored on next route or release)")

func _apply_fit_camera(game: RunnerGame, view: String) -> void:
	if view == "game" or game.camera == null: return
	_fit_camera_original = {"node":weakref(game.camera), "transform":game.camera.global_transform, "fov":game.camera.fov}
	game.camera.global_position = game.player.global_position + Vector3(1.8 if view == "quarter" else 0.0, 1.05, 2.8)
	game.camera.look_at(game.player.global_position + Vector3(0.0, 0.55, 0.0))
	game.camera.fov = 40.0

func _restore_fit_camera() -> void:
	if _fit_camera_original.is_empty(): return
	var camera: Camera3D = _fit_camera_original.node.get_ref()
	if is_instance_valid(camera):
		camera.global_transform = _fit_camera_original.transform
		camera.fov = _fit_camera_original.fov
	_fit_camera_original.clear()

func _outfit_live_matches(game: RunnerGame, name: String) -> bool:
	var look := _outfit_look(name)
	if look.is_empty() or game.player == null: return false
	var trail := game.player._cosmetic_trail
	var trail_matches := trail == null if String(look.trail).is_empty() else trail != null \
		and String(trail.get_meta("cosmetic_id", "")) == String(look.trail) and trail.emitting and trail.is_visible_in_tree()
	return Progression.equipped() == look and trail_matches and game.player._visual != null \
		and game.player._visual.visible and not game._world_covered

func _stage_pressure(game: RunnerGame, name: String, deadline: int, ticket: int) -> void:
	if name == "avalanche_pressure_comfort":
		_pressure_settings["camera_shake"] = SettingsManager.get_setting("accessibility", "camera_shake")
		SettingsManager.set_setting("accessibility", "camera_shake", "off")
	game.player.powerups.clear()
	var start := game.elapsed
	while game.elapsed - start < 2.25 and not game._dead:
		if not _before_deadline(deadline, ticket): return
		await get_tree().process_frame
	var hit_count := 1 if name == "avalanche_pressure_one" else 2
	for index: int in hit_count:
		game.player.invulnerable_for = 0.0
		game.player.take_hit()
	# Protect this bounded visual fixture from unrelated later collisions;
	# accepted hits and aftereffect use the real production paths and clock.
	game.player.invulnerable_for = 30.0
	var wait_seconds := 15.2 if name == "avalanche_pressure_expired" else 1.0
	var hit_time := game.elapsed
	while game.elapsed - hit_time < wait_seconds:
		if not _before_deadline(deadline, ticket): return
		await get_tree().process_frame
	# Synthetic immunity also drives the real hit-blink animation. Do not freeze
	# an arbitrary invisible blink phase into the reference comparison: let the
	# unchanged player presentation reach its next visible phase naturally.
	# Keep immunity for this isolated timing probe, never force model visibility.
	var visibility_start := game.elapsed
	while game.elapsed <= visibility_start or game.player._visual == null or not game.player._visual.visible:
		if not _before_deadline(deadline, ticket): return
		if game._dead:
			_fail("Natural collision ended run before pressure visibility settled")
			return
		await get_tree().process_frame
	get_tree().paused = true
	_synthetic = "%d real take_hit calls; %.3f seconds real active play; temporary collision immunity for isolated aftereffect observation; real blink advanced to visible phase without overriding visibility; paused still" % [hit_count, game.elapsed - hit_time]

func _stage_ice(game: RunnerGame, deadline: int, ticket: int, close: bool = false) -> void:
	# Production generator and actual world movement, with a repeatable route.
	# No prop insertion, collision changes, camera shift, or artwork override.
	game.track.reset(20261008)
	var original_invulnerability := game.player.invulnerable_for
	var found := false
	while not found:
		if not _before_deadline(deadline, ticket):
			game.player.invulnerable_for = original_invulnerability
			return
		game.player.invulnerable_for = 1.0
		for chunk: RunnerTrack.RunnerChunk in game.track._chunks:
			var blocks_mm := chunk.get_node_or_null("ObstacleBlocks") as MultiMeshInstance3D
			var batch_ice := blocks_mm != null and bool(blocks_mm.get_meta("reference_ice_block", false))
			for node: Node in chunk.get_children():
				if not node is Area3D: continue
				var ahead := game.player.global_position.z - (node as Node3D).global_position.z
				if ahead < (5.5 if close else 8.0) or ahead > (7.5 if close else 12.0): continue
				if close and int(node.get_meta("lane", -1)) != 1: continue
				if batch_ice and String(node.get_meta("kind", "")) == "block":
					found = true
				for child: Node in node.get_children():
					if child is MeshInstance3D and bool(child.get_meta("reference_ice_block", false)):
						found = true
		if not found:
			await get_tree().process_frame
	game.player.invulnerable_for = original_invulnerability
	# The real player tick owns blink visibility. Restoring the timer alone
	# does not undo a hidden blink phase; let normal presentation advance before
	# pausing, without writing visibility or changing the production model.
	var settle_start := game.elapsed
	while not _ice_visual_ready(game.player, game.elapsed, settle_start):
		if not _before_deadline(deadline, ticket): return
		if game._dead:
			_fail("Natural collision ended run before ice visibility settled")
			return
		await get_tree().process_frame
	get_tree().paused = true
	_synthetic = "Fixed production track seed20261008; actual movement past warmup with temporary invulnerability; original immunity restored and normal player tick settles blink; generated ice BLOCK with normal geometry/material/shadow; centered5.5–7.5m if close route, otherwise8–12m; paused for artwork review"

static func _ice_visual_ready(player: RunnerPlayer, elapsed: float, settle_start: float) -> bool:
	return elapsed > settle_start and player.invulnerable_for <= 0.0 \
		and player._visual != null and player._visual.visible

func _ice_snapshot(game: RunnerGame) -> Dictionary:
	var hazards: Array = []
	var sea_instances := 0
	var sea_triangles := 0
	if game.track == null or game.player == null:
		return {"nearby_hazards": hazards, "sea_instances": 0, "sea_triangles_per_instance": 0}
	for chunk: RunnerTrack.RunnerChunk in game.track._chunks:
		var blocks_mm := chunk.get_node_or_null("ObstacleBlocks") as MultiMeshInstance3D
		for node: Node in chunk.get_children():
			if node is MultiMeshInstance3D and bool(node.get_meta("reference_ice_derivative", false)):
				sea_instances += node.multimesh.instance_count
				sea_triangles = node.multimesh.mesh.get_faces().size() / 3
			if not node is Area3D or not node.is_in_group(RunnerConfig.GROUP_HAZARD): continue
			var ahead := game.player.global_position.z - (node as Node3D).global_position.z
			if ahead < 0.0 or ahead > 60.0 or hazards.size() >= 12: continue
			var mesh_node: MeshInstance3D
			var collider: CollisionShape3D
			for child: Node in node.get_children():
				if child is MeshInstance3D and not (node is RunnerTrack.RunnerMover): mesh_node = child
				if node is RunnerTrack.RunnerMover: mesh_node = node.body as MeshInstance3D
				if child is CollisionShape3D: collider = child
			if collider == null or not collider.shape is BoxShape3D: continue
			var batched_block := mesh_node == null and String(node.get_meta("kind", "")) == "block" \
				and blocks_mm != null and blocks_mm.multimesh != null and blocks_mm.multimesh.mesh != null
			if mesh_node == null and not batched_block: continue
			var bounds: AABB = blocks_mm.multimesh.mesh.get_aabb() if batched_block else mesh_node.transform * mesh_node.mesh.get_aabb()
			var size := (collider.shape as BoxShape3D).size
			var position := (node as Node3D).global_position
			var velocity_x := 0.0
			if node is RunnerTrack.RunnerMover:
				velocity_x = cos(node.phase + node._time * node.omega) * node.sweep * node.omega
			hazards.append({"kind": String(node.get_meta("kind", "")),
				"ice_block": bool(blocks_mm.get_meta("reference_ice_block", false)) if batched_block else bool(mesh_node.get_meta("reference_ice_block", false)),
				"lane": int(node.get_meta("lane", -1)), "ahead_m": ahead,
				"position": [position.x, position.y, position.z],
				"collider_size": [size.x, size.y, size.z],
				"velocity_x": velocity_x, "atlas_uv_scale_x": (mesh_node.material_override as StandardMaterial3D).uv1_scale.x if (node is RunnerTrack.RunnerMover and mesh_node != null) else 0.0,
				"visual_bounds": [bounds.position.x, bounds.position.y, bounds.position.z,
					bounds.size.x, bounds.size.y, bounds.size.z],
				"triangles": blocks_mm.multimesh.mesh.get_faces().size() / 3 if batched_block else mesh_node.mesh.get_faces().size() / 3})
	return {"nearby_hazards": hazards, "sea_instances": sea_instances,
		"sea_triangles_per_instance": sea_triangles}

func _before_deadline(deadline: int, ticket: int) -> bool:
	if ticket != _ticket: return false
	if Time.get_ticks_msec() <= deadline: return true
	_fail("Route/stage exceeded 45-second bound")
	return false

func _startup_cover_pending() -> bool:
	if not OS.has_feature("web"): return false
	return _query_gate_allowed(JavaScriptBridge.eval(
		"!!document.getElementById('ww-boot-layer') || typeof window.__wwBootReady === 'function'", true))

func _await_startup_reveal(deadline: int, ticket: int) -> bool:
	# Router idle precedes Main Menu's post-draw reveal. Do not free that scene
	# while its production coroutine still owns removal of the browser cover.
	# QA observes the real DOM state; it never hides or completes the cover.
	while true:
		if ticket != _ticket: return false
		if Time.get_ticks_msec() > deadline:
			_fail("Startup cover did not finish its production reveal before route deadline")
			return false
		if not _startup_cover_pending(): return true
		await get_tree().process_frame
	return false

func _fail(message: String) -> void:
	_restore_supplemental_art_fixture()
	_restore_one_more_fixture()
	_restore_guidance_fixture()
	_restore_outfit_fixture()
	_status = "error"
	_error = message

func _audio_pool() -> Array:
	var pool: Array = []
	for player: AudioStreamPlayer in AudioManager._sfx_pool:
		if player.playing and pool.size() < 12:
			pool.append({"path": player.stream.resource_path if player.stream != null else "",
				"pitch": player.pitch_scale, "volume_db": player.volume_db})
	return pool

func _trail_snapshot(player: RunnerPlayer) -> Dictionary:
	if player == null or player._cosmetic_trail == null: return {"present":false}
	var trail := player._cosmetic_trail
	var material := trail.process_material as ParticleProcessMaterial
	var quad := trail.draw_pass_1 as QuadMesh
	var draw := quad.material as StandardMaterial3D if quad != null else null
	var bounds := trail.visibility_aabb
	return {"present":true,"id":String(trail.get_meta("cosmetic_id", "")),
		"emitting":trail.emitting,"visible":trail.is_visible_in_tree(),
		"amount":trail.amount,"amount_ratio":trail.amount_ratio,"lifetime":trail.lifetime,
		"local_coords":trail.local_coords,
		"position":[trail.global_position.x,trail.global_position.y,trail.global_position.z],
		"visibility_aabb":[bounds.position.x,bounds.position.y,bounds.position.z,bounds.size.x,bounds.size.y,bounds.size.z],
		"quad_size":[quad.size.x,quad.size.y] if quad != null else [],
		"texture":draw.albedo_texture.resource_path if draw != null and draw.albedo_texture != null else "",
		"fade_points":(material.color_ramp as GradientTexture1D).gradient.get_point_count()
			if material != null and material.color_ramp is GradientTexture1D else 0,
		"texture_cache_entries":TrailEffect._particle_textures.size()}

func snapshot() -> Dictionary:
	var viewport := get_viewport()
	var scene := get_tree().current_scene
	var master := AudioServer.get_bus_index("Master")
	var row := {"schema_version": 1, "ticket": _ticket, "route": _route,
		"status": _status, "error": _error, "synthetic_state": _synthetic,
		"engine_ms": Time.get_ticks_msec(), "submitted_frames": _draws,
		"ready_draw": _ready_draw, "settled_frames": maxi(0, _draws - _ready_draw),
		"scene": scene.scene_file_path if scene != null else "", "tree_paused": get_tree().paused,
		"viewport_disable_3d": viewport.disable_3d,
		"logical_viewport": [viewport.get_visible_rect().size.x, viewport.get_visible_rect().size.y],
		"simulated_device_safe_area": _simulated_device,
		"safe_insets": var_to_str(LayoutProfile.safe_insets_for_viewport(viewport)),
		"draw_calls": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		"primitives": Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
		"process_frame_ms": Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		"objects": Performance.get_monitor(Performance.OBJECT_COUNT),
		"nodes": Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		"orphan_nodes": Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT),
		"texture_bytes": Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED),
		"fps": Engine.get_frames_per_second(), "scale_3d": viewport.scaling_3d_scale,
		"quality": SettingsManager.get_setting("display", "quality_preset"),
		"governor_ready": SettingsManager._governor_target_ready,
		"audio": {"master_bus_muted": AudioServer.is_bus_mute(master),
			"master_bus_db": AudioServer.get_bus_volume_db(master),
			"explicit_mute": AudioManager._muted, "master_silent": AudioManager._master_silent,
			"window_focused": AudioManager._window_focused,
			"mute_all_setting": SettingsManager.get_setting("audio", "muted"),
			"mute_unfocused_setting": SettingsManager.get_setting("audio", "mute_unfocused"),
			"accepted_actions": _accepted.duplicate(), "last_accepted": _last_accepted.duplicate(true),
			"playing_sfx": _audio_pool()}}
	if not _supplemental_art_evidence.is_empty():
		row["supplemental_art_fixture"] = _supplemental_art_evidence.duplicate(true)
	if not _route_redirect_evidence.is_empty():
		row["route_redirect"] = _route_redirect_evidence.duplicate(true)
	if not _equipment_evidence.is_empty(): row["equipment"] = _equipment_evidence.duplicate(true)
	if not _one_more_evidence.is_empty():
		row["one_more_run_fixture"] = _one_more_evidence.duplicate(true)
	if scene != null and scene.scene_file_path == "res://scenes/menus/cosmetic_shop.tscn":
		for child: Node in scene.get_children():
			if not child is PremiumCosmeticShop: continue
			var shop := child as PremiumCosmeticShop
			var id := shop._selected_product_id
			var confirm: Button = null
			if shop._purchase_info != null:
				confirm = shop._purchase_info.find_child("ConfirmFishPurchase", true, false) as Button
			row["shop"] = {"selected_product":id, "fish":Progression.get_fish(),
				"quote":shop._fish_quote(id), "confirmation_open":shop._purchase_info != null,
				"confirmation_enabled":confirm != null and not confirm.disabled,
				"action_label":(shop._fish_buttons[id] as Button).text,
				"status_label":shop._status_label.text}
	if scene is RunnerGame:
		var game := scene as RunnerGame
		if not _shape_power_fixture.is_empty():
			row["shape_power_fixture"] = _shape_power_fixture.duplicate(true)
		row["runner"] = {"running": game.running, "dead": game._dead, "covered": game._world_covered,
			"root_visible": game.visible, "elapsed": game.elapsed, "catch_elapsed": game._catch_elapsed,
			"distance": game.player.distance if game.player != null else 0.0,
			"hits_left": game.player.hits_left if game.player != null else 0,
			"invulnerable_for": game.player.invulnerable_for if game.player != null else 0.0,
			"visual_visible": game.player._visual.visible if game.player != null and game.player._visual != null else false,
			"powerups": game.player.powerups.duplicate() if game.player != null else {},
			"state": int(game.player.state) if game.player != null else -1}
		row["runner"]["equipped"] = Progression.equipped()
		if game.hud != null:
			row["danger_hud"] = {"state":game.hud._gauge_value.text, "fill":game.hud._gauge_bar.value,
				"gap":game.chaser.gap, "heart_nodes":game.hud._life_pips.size()}
		if game.player != null and game.player._visual != null:
			var visual := game.player._visual.position
			row["runner"]["visual_position"] = [visual.x, visual.y, visual.z]
		row["repeat_play"] = {"board":game.missions.board_summary(), "rewards":game.missions.rewards_this_run(),
			"start_card_visible":game.hud != null and game.hud._start_card != null and game.hud._start_card.visible,
			"start_text":game.hud._start_label.text if game.hud != null and game.hud._start_label != null else "",
			"objective":game.hud._objective_label.text if game.hud != null and game.hud._objective_label != null else "", "reduced_motion":UITheme.reduced_motion()}
		row["runner_guidance"] = {"checkpoint": game._guidance.state.duplicate(true),
			"presented_model": game.hud._guidance_model.duplicate(true) if game.hud != null else {},
			"temporary_fixture": not _guidance_original.is_empty()}
		if game.player != null and game.player._visual != null:
			row["reviewed_penguin"] = game.player._visual.reviewed_runner_snapshot()
		if game._painted_sea != null and game._painted_sea._water_material != null:
			var water := game._painted_sea._water_material
			row["reviewed_water"] = {"detail_weight":water.get_shader_parameter("day_detail_weight"),
				"shader":water.shader.resource_path, "water_tint":str(water.get_shader_parameter("water_tint")),
				"day_tile_metres":str(water.get_shader_parameter("day_tile_metres")),
				"day_lateral_reference_metres":water.get_shader_parameter("day_lateral_reference_metres")}

		row["cosmetic_trail"] = _trail_snapshot(game.player)
		if not _outfit_original.is_empty():
			row["runner_outfit"] = {"route":_outfit_route,
				"requested":_outfit_look(_outfit_route),
				"temporary_fixture":true, "restore_pending":true}
			if not _fit_route(_outfit_route).is_empty():
				row["runner_outfit"]["fit"] = _fit_route(_outfit_route)
				row["runner_outfit"]["camera_override_active"] = not _fit_camera_original.is_empty()
		if game.camera != null and game.player != null:
			row["camera"] = {"position": [game.camera.global_position.x, game.camera.global_position.y, game.camera.global_position.z],
				"player_position": [game.player.global_position.x, game.player.global_position.y, game.player.global_position.z],
				"fov": game.camera.fov, "pitch_degrees": game.camera.rotation_degrees.x,
				"follow_z": game._camera_follow_z}
		if game._hit_distortion != null:
			row["avalanche_pressure"] = {"seconds_left":game._hit_distortion.seconds_left,
				"lost_lives":game._hit_distortion.lost_lives, "active_seconds":game._hit_distortion.active_seconds,
				"strength":game._hit_distortion.strength, "motion_scale":game._hit_distortion.motion_scale,
				"haze_opacity":game._hit_distortion.haze_opacity,
				"rear_snow_alpha":game._hit_distortion.rear_snow_alpha,
				"rear_crest":game._hit_distortion.rear_crest,
				"visible":game._hit_distortion.visible}
		row["reference_ice"] = _ice_snapshot(game)
	return row


func _begin_hazard_guidance_fixture() -> bool:
	# Reuse the existing isolated-save gate and restoration path.
	if not _begin_guidance_fixture("runner_guidance_lane"): return false
	SaveManager.data["runner_guidance"] = {"started": true, "step": 3, "skipped": true}
	SettingsManager.set_setting("gameplay", "tutorial_prompts", false)
	return true

func _stage_seal(game: RunnerGame, deadline: int, ticket: int, left: bool = false, jumping: bool = false) -> void:
	# Real production RunnerMover, mesh, collision and movement; only placement
	# is synthetic so no long playthrough is required to reach its biome.
	# Let the normal GO overlay expire before placing the review subject.
	while game.elapsed < 2.0 or (game.hud != null and game.hud._start_card.visible):
		if not _before_deadline(deadline, ticket): return
		await get_tree().process_frame
	var chunk: RunnerTrack.RunnerChunk = game.track._chunks[0]
	var local_z := game.player.global_position.z - 7.0 - chunk.global_position.z
	if not game.track._add_seal(chunk, local_z, PI if left else 0.0, RunnerTrack.SEAL_PERIOD_EASY):
		_fail("Seal fixture placement rejected by production clearance")
		return
	if jumping:
		var subject: RunnerTrack.RunnerMover
		for child in chunk.get_children():
			if child is RunnerTrack.RunnerMover and is_equal_approx(child.position.z, local_z):
				subject = child
		if subject == null:
			_fail("Jump subject missing")
			return
		while game.player.global_position.z - subject.global_position.z > game.player.speed * 0.32:
			if not _before_deadline(deadline, ticket): return
			await get_tree().process_frame
		game.player.jump()
		var jump_start := game.elapsed
		while game.elapsed - jump_start < 0.27:
			if not _before_deadline(deadline, ticket): return
			await get_tree().process_frame
		_one_more_evidence["seal_jump"] = {"player_y": game.player.position.y,
			"seal_height": RunnerTrack.SEAL_HEIGHT, "state": game.player.state,
			"ahead": game.player.global_position.z - subject.global_position.z}
		get_tree().paused = true
		_synthetic = "Production seal placement only is synthetic; actual jump input, live motion, collider and artwork. Paused near jump apex. Separate collision regression verifies full crossing."
		return
	var start := game.elapsed
	while game.elapsed <= start:
		if not _before_deadline(deadline, ticket): return
		await get_tree().process_frame
	get_tree().paused = true
	_synthetic = "Production seal instantiated7m ahead after GO disappears; opposite initial phases select real left/right travel; one real mover frame; unchanged artwork/collider/motion; paused gameplay fixture"

func _stage_hazard_reference(name: String, deadline: int, ticket: int) -> void:
	# This neutral QA stage uses the exact cached production meshes/materials.
	# Never used as gameplay evidence or inserted into production exports.
	var old := get_tree().current_scene
	var stage := Node3D.new()
	stage.name = "HazardReferenceStage"
	get_tree().root.add_child(stage)
	get_tree().current_scene = stage
	old.queue_free()
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color("cdeaf5")
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color("e0efff")
	environment.environment.ambient_light_energy = 0.65
	stage.add_child(environment)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-45, -25, 0)
	light.light_energy = 1.1
	stage.add_child(light)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_WIDTH
	camera.size = 8.8 if name == "hazard_reference" else 3.4
	stage.add_child(camera)
	camera.position = Vector3(-5, 3, 8)
	camera.look_at(Vector3(0, 0.6, 0))
	camera.current = true
	var art = load("res://scripts/runner/runner_reference_hazard_art.gd")
	var meshes: Array[Mesh] = [art.mesh(&"block"), art.mesh(&"ridge"), art.mesh(&"seal")]
	var materials: Array[Material] = [art.material(&"block"), art.material(&"ridge"), art.material(&"seal")]
	# Camera's horizontal axis keeps reference subjects on a shared screen row.
	var right := camera.global_basis.x
	for index: int in 3:
		if name != "hazard_reference" and name != ["hazard_large", "hazard_small", "hazard_seal"][index]: continue
		var visual := MeshInstance3D.new()
		visual.mesh = meshes[index]
		visual.material_override = materials[index]
		visual.position = right * (float(index - 1) * 2.8) if name == "hazard_reference" else Vector3.ZERO
		visual.position.y = -visual.mesh.get_aabb().position.y
		stage.add_child(visual)
	var start_draw := _draws
	while _draws - start_draw < 8:
		if not _before_deadline(deadline, ticket): return
		await get_tree().process_frame
	_synthetic = "QA neutral orthographic stage; exact production reference-derived atlas quads/materials, shared baseline and camera; not gameplay"
	_ready_draw = _draws
	_status = "ready"


func _stage_world_props(game: RunnerGame, name: String, deadline: int, ticket: int) -> void:
	while game.elapsed < 2.0 or game.hud._start_card.visible:
		if not _before_deadline(deadline, ticket): return
		await get_tree().process_frame
	get_tree().paused = true
	# Controlled placement uses production art/player/camera at gameplay scale.
	for c in game.track._chunks:
		for child in c.get_children():
			if child is Area3D: child.hide()
	var chunk := RunnerTrack.RunnerChunk.new()
	chunk.biome = RunnerTrack.Biome.DAY
	game.track.add_child(chunk)
	game.track._chunks.append(chunk)
	game.track._air_from_z = 1.0e9
	game.track._air_to_z = 1.0e9
	game.track._lane_jump_z = PackedFloat32Array([1.0e9,1.0e9,1.0e9])
	game.track._lane_slide_z = PackedFloat32Array([1.0e9,1.0e9,1.0e9])
	var z := game.player.global_position.z - 8.0
	if name == "runner_world_ramp":
		game.track._add_obstacle(chunk, RunnerTrack.Kind.RAMP, 1, 1, z)
	elif name == "runner_world_barrier":
		game.track._add_obstacle(chunk, RunnerTrack.Kind.BAR, 1, 1, z)
	elif name == "runner_world_sea":
		for row: Array in [[&"sea_large", -15.0, -100.0], [&"sea_small", 15.0, -90.0]]:
			var visual := MeshInstance3D.new()
			visual.mesh = RunnerTrack.PickupReference.mesh(row[0])
			visual.material_override = RunnerTrack.PickupReference.material(row[0])
			visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			visual.position = Vector3(row[1], RunnerPaintedSea.SEA_HEIGHT + 0.035, game.player.global_position.z + row[2])
			chunk.add_child(visual)
	else:
		var id := StringName(name.trim_prefix("runner_world_"))
		game.track._add_powerup(chunk, 1, z, id)
		# Only pickup presentation continues. Course/player remain fixed so the
		# actual production bob/aura/sparkles can be reviewed over several seconds.
		var pickup := chunk.get_child(chunk.get_child_count() - 1) as RunnerTrack.RunnerPowerup
		pickup.process_mode = Node.PROCESS_MODE_ALWAYS
	_synthetic = "QA placement fixture: production reference assets at actual gameplay dimensions, unchanged player/camera; nearby hazards hidden. Pickup presentation runs normally while course/player are paused. Separate real movement tests verify launch/slide collision. Not a natural generated encounter."
	_one_more_evidence["world_props"] = {"ramp_width": RunnerTrack.RAMP_WIDTH,
		"lane_width": RunnerConfig.LANE_WIDTH,"bar_clearance":RunnerTrack.BAR_CLEARANCE,
		"stand_height":RunnerConfig.STAND_HEIGHT,"slide_height":RunnerConfig.SLIDE_HEIGHT}
