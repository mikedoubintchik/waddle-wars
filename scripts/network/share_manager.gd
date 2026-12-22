class_name ShareManager
extends RefCounted
## Static viral-sharing helpers: compose punchy share copy for race results
## and leaderboard challenges, then hand it to the best available channel.
## On web that is the native share sheet (navigator.share — must be invoked
## synchronously from a button press so the browser still sees the user
## gesture). Native apps use their system share sheets; unsupported builds
## fall back to clipboard. Every path is
## silent-safe: headless and desktop runs never error and never block.

## Which channel share() actually used, so callers know whether to toast
## "Copied!" (the native share sheet is its own feedback).
enum Method { WEB_SHARE, NATIVE_SHARE, CLIPBOARD }

const SHARE_URL: String = "https://play.waddlewars.io"
const DAILY_TRAIL_SHARE_URL: String = "https://play.waddlewars.io/?utm_source=share&utm_medium=daily_trail"
const RUNNER_SHARE_URL: String = "https://play.waddlewars.io/?utm_source=share&utm_medium=runner"
const MAX_CHALLENGE_SCORE: int = 100000000
const MAX_CHALLENGE_DIST: int = 1000000
const MAX_QUERY_LENGTH: int = 1024

static var _challenge_override_set: bool = false
static var _challenge_override: Dictionary = {}
static var _challenge_consumed: bool = false
static var _auto_launch_attempted: bool = false

## How long the confirmation toast stays fully visible (seconds).
const TOAST_HOLD: float = 1.6

## 64x64 share glyph (linked-nodes motif) in the same hand-drawn style as the
## UITheme.ICON_* set, so share buttons read as part of the menu family.
const ICON_SHARE: String = """<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64">
<path d="M22 32 L42 17 M22 32 L42 47" stroke="#9fc4e0" stroke-width="4" fill="none" stroke-linecap="round"/>
<circle cx="16" cy="32" r="9" fill="#7fd0f7" stroke="#3d6d94" stroke-width="2"/>
<circle cx="47" cy="15" r="9" fill="#7fe08f" stroke="#3f8f55" stroke-width="2"/>
<circle cx="47" cy="49" r="9" fill="#f5c542" stroke="#c98f1b" stroke-width="2"/>
</svg>"""


## Punchy one-line share copy for a finished run. `mode` is one of "race",
## "grand_prix", "time_trial", "endless"; unknown modes read as a race.
## `time_text` is already formatted (RaceHUD.format_time or a score string)
## and may be empty (DNF) — the copy simply omits the time clause then.
static func compose_race_text(mode: String, course_name: String, position: int, time_text: String) -> String:
	var feat: String
	match mode:
		"endless":
			feat = "Scored %s on the Endless Expedition" % time_text
		"time_trial":
			feat = "Clocked %s on %s" % [time_text, course_name]
		_:
			feat = "%s on %s" % [_position_tag(position), course_name]
			if not time_text.is_empty():
				feat += " in %s" % time_text
			if mode == "grand_prix":
				feat += " (Grand Prix)"
	return "🐧 %s — think you can out-waddle me? %s" % [feat, SHARE_URL]


## Leaderboard challenge copy for the "Challenge Friends" button.
## Share for a completed daily. The link carries the challenge's day number, so
## whoever opens it races that exact course and field rather than merely reading
## about it -- the difference between a link and a challenge that can be
## accepted. The day travels explicitly instead of relying on the recipient's
## own date, so a result shared near midnight still points at the race it
## describes.
static func compose_daily_text(challenge: Dictionary, time_text: String, streak: int) -> String:
	var title := DailyChallenge.title_for(challenge)
	var streak_tag := " (%d-day streak 🔥)" % streak if streak > 1 else ""
	return "🐧 Today's Waddle Wars daily — %s in %s%s. Same course, same field: %s" % [
		title, time_text, streak_tag, daily_link(int(challenge.get("day", 0))),
	]


## Deep link to a specific day's challenge.
static func daily_link(day: int) -> String:
	return "%s/?d=%d" % [SHARE_URL, day]


## Wordle-style Daily Trail share card with distance, fish, streak day, and deep-linked challenge URL.
static func compose_daily_trail_card(distance_m: float, fish: int, streak_day: int, day_str: String = "") -> String:
	var meters := maxi(roundi(maxf(distance_m, 0.0)), 0)
	var safe_fish := maxi(fish, 0)
	var day_num := maxi(streak_day, 0)
	var url := DAILY_TRAIL_SHARE_URL
	if meters > 0:
		var trimmed_day := day_str.strip_edges()
		var resolved_day := trimmed_day if _is_valid_day(trimmed_day) else Time.get_date_string_from_system(true)
		url = "%s/?challenge_dist=%d&challenge_mode=daily&challenge_day=%s&utm_source=share&utm_medium=daily_trail" % [
			SHARE_URL, meters, resolved_day,
		]
	if day_num > 0:
		return "🐧 Waddle Wars Daily Trail — %dm · %d 🐟 — Streak Day %d\nBeat my score: %s" % [
			meters, safe_fish, day_num, url,
		]
	return "🐧 Waddle Wars Daily Trail — %dm · %d 🐟\nBeat my score: %s" % [
		meters, safe_fish, url,
	]


## Wordle-style runner summary share card for Daily Trail or endless Waddle Run results.
static func compose_runner_share_card(summary: Dictionary) -> String:
	var run_mode: Dictionary = summary.get("run_mode", {})
	var streak: Dictionary = summary.get("play_streak", {})
	var distance_m := float(summary.get("distance", 0.0))
	var fish := int(summary.get("fish", 0))
	var streak_day := int(streak.get("current", 0))
	if String(run_mode.get("id", "")) == "daily":
		return compose_daily_trail_card(distance_m, fish, streak_day, String(run_mode.get("date", "")))
	var meters := maxi(roundi(maxf(distance_m, 0.0)), 0)
	var safe_fish := maxi(fish, 0)
	var safe_score := maxi(int(summary.get("score", 0)), 0)
	var url := RUNNER_SHARE_URL
	if safe_score > 0:
		url = "%s/?challenge_score=%d&challenge_mode=runner&utm_source=share&utm_medium=runner" % [
			SHARE_URL, safe_score,
		]
	if streak_day > 0:
		return "🐧 Waddle Wars — %d pts · %dm · %d 🐟 — Streak Day %d\nBeat my score: %s" % [
			safe_score, meters, safe_fish, streak_day, url,
		]
	return "🐧 Waddle Wars — %d pts · %dm · %d 🐟\nBeat my score: %s" % [
		safe_score, meters, safe_fish, url,
	]


## Pure query-string parser for playable challenge deep links.
## Returns an empty Dictionary for missing, negative, oversized, or malformed/XSS inputs.
static func parse_challenge_query(query: String) -> Dictionary:
	var clean := query.strip_edges()
	var hash_idx := clean.find("#")
	if hash_idx >= 0:
		clean = clean.substr(0, hash_idx)
	if clean.begins_with("?"):
		clean = clean.substr(1)
	if clean.is_empty() or clean.length() > MAX_QUERY_LENGTH:
		return {}

	var params: Dictionary = {}
	for pair: String in clean.split("&", false):
		var eq := pair.find("=")
		if eq <= 0:
			continue
		var k := pair.substr(0, eq).replace("+", " ").uri_decode().strip_edges()
		var v := pair.substr(eq + 1).replace("+", " ").uri_decode().strip_edges()
		if k.is_empty():
			continue
		params[k] = v

	var raw_mode := String(params.get("challenge_mode", "")).to_lower()
	if not raw_mode.is_empty() and raw_mode != "runner" and raw_mode != "daily":
		return {}

	var has_score := params.has("challenge_score")
	var has_dist := params.has("challenge_dist")
	var score := _parse_positive_bounded_int(String(params.get("challenge_score", "")), MAX_CHALLENGE_SCORE) if has_score else -1
	var dist := _parse_positive_bounded_int(String(params.get("challenge_dist", "")), MAX_CHALLENGE_DIST) if has_dist else -1

	if has_score and score <= 0:
		return {}
	if has_dist and dist <= 0:
		return {}

	var raw_day := String(params.get("challenge_day", "")).strip_edges()
	if not raw_day.is_empty() and not _is_valid_day(raw_day):
		return {}

	var resolved_mode := raw_mode
	if resolved_mode.is_empty():
		if dist > 0 and score <= 0:
			resolved_mode = "daily"
		elif score > 0:
			resolved_mode = "runner"
		else:
			return {}

	if resolved_mode == "runner":
		if score <= 0:
			return {}
		var runner_challenge := {
			"active": true,
			"mode": "runner",
			"target_score": score,
			"target_dist": 0,
			"day": "",
		}
		runner_challenge["banner_text"] = format_challenge_banner(runner_challenge)
		return runner_challenge

	# resolved_mode == "daily"
	if dist <= 0:
		return {}
	var daily_challenge := {
		"active": true,
		"mode": "daily",
		"target_score": 0,
		"target_dist": dist,
		"day": raw_day,
	}
	daily_challenge["banner_text"] = format_challenge_banner(daily_challenge)
	return daily_challenge


static func format_challenge_banner(challenge: Dictionary) -> String:
	if challenge.is_empty() or not bool(challenge.get("active", false)):
		return ""
	var challenge_mode := String(challenge.get("mode", ""))
	if challenge_mode == "runner":
		var pts := int(challenge.get("target_score", 0))
		return "Challenge: Beat %d pts!" % pts if pts > 0 else ""
	if challenge_mode == "daily":
		var dist := int(challenge.get("target_dist", 0))
		return "Challenge: Beat %dm on Daily Trail!" % dist if dist > 0 else ""
	return ""


## Reads URL query parameters on Web via JavaScriptBridge; safe no-op on native/headless.
static func read_web_challenge() -> Dictionary:
	if GameConfig.is_headless() or not OS.has_feature("web"):
		return {}
	var probe: Variant = JavaScriptBridge.eval("window.location.search || ''", true)
	var query := String(probe) if probe != null else ""
	return parse_challenge_query(query)


static func get_active_challenge(query_override: String = "") -> Dictionary:
	if not query_override.is_empty():
		return parse_challenge_query(query_override)
	if _challenge_consumed:
		return {}
	if _challenge_override_set:
		return _challenge_override.duplicate(true)
	return read_web_challenge()


static func consume_auto_launch_challenge(query_override: String = "") -> Dictionary:
	if not query_override.is_empty():
		return parse_challenge_query(query_override)
	if _auto_launch_attempted:
		return {}
	var challenge := get_active_challenge()
	_auto_launch_attempted = true
	return challenge


static func set_challenge_override(query: String) -> Dictionary:
	_challenge_override = parse_challenge_query(query)
	_challenge_override_set = not _challenge_override.is_empty()
	_challenge_consumed = false
	_auto_launch_attempted = false
	return _challenge_override.duplicate(true)


static func clear_challenge() -> void:
	_challenge_override = {}
	_challenge_override_set = false
	_challenge_consumed = true
	_auto_launch_attempted = true
	if not GameConfig.is_headless() and OS.has_feature("web"):
		JavaScriptBridge.eval(
			"try { var u = new URL(window.location.href);"
			+ " ['challenge_score','challenge_dist','challenge_mode','challenge_day'].forEach(function (k) { u.searchParams.delete(k); });"
			+ " if (window.history && window.history.replaceState) window.history.replaceState(window.history.state, '', u.href);"
			+ " } catch (_) {}",
			true,
		)


static func _parse_positive_bounded_int(raw: String, ceiling: int) -> int:
	if raw.is_empty() or raw.length() > 12:
		return -1
	for i: int in raw.length():
		var code := raw.unicode_at(i)
		if code < 48 or code > 57:
			return -1
	var parsed := raw.to_int()
	if parsed <= 0 or parsed > ceiling:
		return -1
	return parsed


static func _is_valid_day(day: String) -> bool:
	if day.length() != 10 or day.substr(4, 1) != "-" or day.substr(7, 1) != "-":
		return false
	for i: int in [0, 1, 2, 3, 5, 6, 8, 9]:
		var code := day.unicode_at(i)
		if code < 48 or code > 57:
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


static func compose_challenge_text() -> String:
	var best := Progression.runner_high_score()
	if best > 0:
		return "🐧 I scored %d in Waddle Run. Can you outrun my avalanche? %s" % [best, SHARE_URL]
	return "🐧 Think you can outrun the avalanche in Waddle Run? %s" % SHARE_URL


static func _position_tag(position: int) -> String:
	match position:
		1:
			return "🥇 P1"
		2:
			return "🥈 P2"
		3:
			return "🥉 P3"
		_:
			return "P%d" % maxi(position, 1)


## Hands `text` to the platform share channel and reports which one ran.
## Web: navigator.share when the browser offers it (called synchronously so
## the press's user gesture is still valid; the promise result is ignored),
## else navigator.clipboard plus DisplayServer as a belt-and-braces copy.
## Desktop/headless: DisplayServer clipboard (a no-op headless). Never blocks.
static func share(text: String) -> Method:
	if OS.has_feature("web") and not GameConfig.is_headless():
		var js := ("(function(){var t=%s;" +
			"if(navigator.share){navigator.share({text:t}).catch(function(){});return \"share\";}" +
			"if(navigator.clipboard&&navigator.clipboard.writeText){navigator.clipboard.writeText(t).catch(function(){});}" +
			"else if(document&&document.body&&document.createElement){var el=document.createElement(\"textarea\");el.value=t;el.setAttribute(\"readonly\",\"\");el.style.position=\"fixed\";el.style.opacity=\"0\";document.body.appendChild(el);el.select();try{document.execCommand(\"copy\");}catch(_e){}document.body.removeChild(el);}" +
			"return \"clipboard\";})()") % _js_quote(text)
		var used: Variant = JavaScriptBridge.eval(js, true)
		if used is String and String(used) == "share":
			return Method.WEB_SHARE
	if OS.has_feature("android") and _android_share(text):
		return Method.NATIVE_SHARE
	if OS.has_feature("ios") and _ios_share(text):
		return Method.NATIVE_SHARE
	DisplayServer.clipboard_set(text)
	return Method.CLIPBOARD


## The bundled Android plugin owns ACTION_SEND on the UI thread.
static func _android_share(text: String) -> bool:
	if not Engine.has_singleton("WaddlePlatform"):
		return false
	var native := Engine.get_singleton("WaddlePlatform")
	return native.has_method("shareText") and bool(native.call("shareText", text))


static func _ios_share(text: String) -> bool:
	if not Engine.has_singleton("WaddleStoreKit"):
		return false
	var native := Engine.get_singleton("WaddleStoreKit")
	if not native.has_method("share_text"):
		return false
	native.call("share_text", text)
	return true


## share() plus a "Copied!" toast on `host` when the clipboard
## path ran. The native share sheet needs no extra confirmation.
static func share_with_toast(host: Control, text: String) -> Method:
	var method := share(text)
	if method == Method.CLIPBOARD:
		show_toast(host, "Copied!")
	return method


## Small self-dismissing confirmation toast anchored bottom-center of `host`
## (a full-rect screen root). Replaces any toast it previously put there.
static func show_toast(host: Control, text: String) -> void:
	if GameConfig.is_headless() or host == null or not host.is_inside_tree():
		return
	if host.has_meta("_share_toast"):
		var old: Variant = host.get_meta("_share_toast")
		if old is PanelContainer and is_instance_valid(old):
			(old as PanelContainer).queue_free()
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel",
		UITheme.make_panel_style(Color(0.075, 0.129, 0.220, 0.96), Color(UITheme.COLOR_ACCENT, 0.6)))
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", 22)
	label.add_theme_font_override("font", UITheme.bold_font())
	label.add_theme_color_override("font_color", UITheme.COLOR_TEXT)
	panel.add_child(label)
	host.add_child(panel)
	host.set_meta("_share_toast", panel)
	panel.reset_size()
	panel.set_anchors_and_offsets_preset(
		Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_KEEP_SIZE, 72)
	panel.modulate.a = 0.0
	var tween := panel.create_tween()
	tween.tween_property(panel, "modulate:a", 1.0, 0.18)
	tween.tween_interval(TOAST_HOLD)
	tween.tween_property(panel, "modulate:a", 0.0, 0.3)
	tween.tween_callback(panel.queue_free)


## Themed button with the share glyph; falls back to the plain themed button
## when the SVG module is unavailable (headless), like make_menu_button.
static func make_share_button(text: String, size: Vector2 = Vector2(240, 56), font_size: int = 24) -> Button:
	var button := UITheme.make_button(text, size, font_size)
	var texture := UITheme.make_icon(ICON_SHARE, 1.0)
	if texture != null:
		button.icon = texture
		button.expand_icon = true
		button.add_theme_constant_override("icon_max_width", 26)
		button.add_theme_constant_override("h_separation", 10)
	return button


static func _js_quote(s: String) -> String:
	return "\"%s\"" % s.replace("\\", "\\\\").replace("\"", "\\\"").replace("\n", "\\n")
