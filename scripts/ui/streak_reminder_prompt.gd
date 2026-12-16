class_name StreakReminderPrompt
extends RefCounted
## Optional one-time post-run / Daily Streak opt-in prompt for on-device daily
## reminders. Only presented from session >= 2 after explicit gameplay (never on
## first launch) and never re-shown once enabled or dismissed.

const ReminderPolicy = preload("res://scripts/utilities/streak_reminder_policy.gd")
const DailyTrail = preload("res://scripts/runner/runner_daily_challenge.gd")


static func open_nudge(host: Node, summary: Dictionary = {}) -> CanvasLayer:
	if host == null:
		return null
	var tree := host.get_tree()
	if tree == null or tree.root == null:
		return null
	var existing := tree.root.find_child("StreakReminderPromptLayer", true, false) as CanvasLayer
	if existing != null:
		return existing

	var layer := CanvasLayer.new()
	layer.name = "StreakReminderPromptLayer"
	layer.layer = 35
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	host.add_child(layer)

	var vp := host.get_viewport().get_visible_rect().size if host.get_viewport() != null else Vector2(1280, 720)
	if vp.x <= 0.0 or vp.y <= 0.0:
		vp = Vector2(1280, 720)
	var portrait := vp.y >= vp.x
	var s := clampf(vp.x / 600.0 if portrait else vp.y / 900.0, 0.72, 1.35)

	var backdrop := ColorRect.new()
	backdrop.name = "StreakReminderPromptBackdrop"
	backdrop.color = Color(0.03, 0.08, 0.16, 0.56)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(backdrop)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_PASS
	layer.add_child(center)

	var card := PanelContainer.new()
	card.name = "StreakReminderPromptCard"
	var surface := ExpeditionMenuStyle.material_card(roundi(26 * s), roundi(22 * s))
	card.add_theme_stylebox_override("panel", surface)
	card.custom_minimum_size.x = minf(vp.x * 0.90, 560.0 * clampf(s, 0.85, 1.15))
	center.add_child(card)

	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", roundi(14 * s))
	card.add_child(stack)

	var streak_info: Dictionary = summary.get("play_streak", {})
	var streak_day := int(streak_info.get("current", 0))
	if streak_day <= 0:
		streak_day = int(DailyTrail.play_streak_summary(SaveManager.data).get("current", 0))

	var title := Label.new()
	title.name = "StreakReminderPromptTitle"
	title.text = "DAILY STREAK REMINDERS"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.add_theme_font_override("font", ExpeditionMenuStyle.display_font())
	title.add_theme_font_size_override("font_size", maxi(roundi(28 * s), 20))
	title.add_theme_color_override("font_color", ExpeditionMenuStyle.INK)
	stack.add_child(title)

	var copy := Label.new()
	copy.name = "StreakReminderPromptBody"
	if streak_day > 0:
		copy.text = "You're on Day %d! Want an optional evening reminder before midnight if you haven't played yet? Stays 100%% on this device." % streak_day
	else:
		copy.text = "Want an optional evening reminder before midnight so your daily play streak stays safe? Stays 100%% on this device."
	copy.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	copy.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	copy.add_theme_font_override("font", UITheme.ui_font())
	copy.add_theme_font_size_override("font_size", maxi(roundi(20 * s), 16))
	copy.add_theme_color_override("font_color", Color("294c65"))
	stack.add_child(copy)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", roundi(12 * s))
	stack.add_child(buttons)

	var dismiss_btn := ExpeditionMenuStyle.button("NO THANKS", false, maxi(roundi(20 * s), 16), roundi(58 * s))
	dismiss_btn.name = "StreakReminderPromptDismiss"
	dismiss_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dismiss_btn.pressed.connect(func() -> void:
		ReminderPolicy.dismiss_prompt()
		if is_instance_valid(layer):
			layer.queue_free())
	buttons.add_child(dismiss_btn)

	var enable_btn := ExpeditionMenuStyle.button("REMIND ME", true, maxi(roundi(20 * s), 16), roundi(58 * s))
	enable_btn.name = "StreakReminderPromptEnable"
	enable_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	enable_btn.pressed.connect(func() -> void:
		ReminderPolicy.opt_in_from_prompt(SaveManager.data)
		if is_instance_valid(layer):
			layer.queue_free())
	buttons.add_child(enable_btn)

	return layer
