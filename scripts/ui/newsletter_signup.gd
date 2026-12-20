class_name NewsletterSignup
extends RefCounted
## Reusable compliant Penguin Club newsletter signup card and one-time nudge.
## Never prefills email, never pre-checks consent, and never awards currency.

const DetailStyle := preload("res://scripts/ui/menu_detail_style.gd")
const NewsletterTransport := preload("res://scripts/network/newsletter_client.gd")
const NewsletterPolicy := preload("res://scripts/utilities/newsletter_prompt_policy.gd")
const ROLE_BLUE := Color("126d9d")


static func privacy_url() -> String:
	return "https://waddlewars.io/oauth-privacy.html#newsletter" if OS.has_feature("web") \
			else "https://waddlewars.io/native/privacy.html#newsletter"


static func build_card(portrait: bool, ui_scale: float = 1.0, compact: bool = false) -> PanelContainer:
	var s := maxf(ui_scale, 0.45)
	var card := PanelContainer.new()
	card.name = "NewsletterSignupCard"
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", DetailStyle.inset(
		22.0 * s if compact else 28.0 * s,
		12.0 * s if compact else 14.0 * s,
		24.0 * s))

	var client := NewsletterTransport.new()
	client.name = "NewsletterClient"
	card.add_child(client)

	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", maxi(4, roundi((6.0 if compact else 8.0) * s)))
	card.add_child(stack)

	var heading_size := maxi(16, roundi((26.0 if compact else 30.0) * s)) if portrait \
			else maxi(16, roundi((22.0 if compact else 24.0) * s))
	var body_size := maxi(14, roundi((17.0 if compact else 20.0) * s)) if portrait \
			else maxi(14, roundi((18.0 if compact else 20.0) * s))

	var heading := ExpeditionMenuStyle.label("JOIN PENGUIN CLUB", heading_size, ExpeditionMenuStyle.INK)
	heading.name = "NewsletterHeading"
	heading.add_theme_font_override("font", ExpeditionMenuStyle.display_font())
	DetailStyle.clean_label(heading, ExpeditionMenuStyle.INK)
	heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stack.add_child(heading)

	var intro := ExpeditionMenuStyle.label(
		"Optional dev updates, early previews & player polls. No spam, ever—unsubscribe anytime.",
		body_size, DetailStyle.INK)
	intro.name = "NewsletterIntro"
	intro.add_theme_font_override("font", UITheme.ui_font())
	DetailStyle.clean_label(intro, DetailStyle.INK)
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stack.add_child(intro)

	var email := LineEdit.new()
	email.name = "NewsletterEmailInput"
	email.text = ""
	email.placeholder_text = "Email address (optional)"
	email.max_length = 254
	email.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_EMAIL_ADDRESS
	email.custom_minimum_size.y = maxf(46.0, 62.0 * s)
	email.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	email.add_theme_font_override("font", UITheme.ui_font())
	email.add_theme_font_size_override("font_size", body_size)
	email.add_theme_color_override("font_color", ExpeditionMenuStyle.INK)
	email.add_theme_color_override("font_placeholder_color", Color("5b6b7c"))
	email.add_theme_color_override("caret_color", ExpeditionMenuStyle.INK)
	var input_normal := ExpeditionMenuStyle.surface(Color("fffdf7"), 14, false)
	input_normal.border_color = Color("bfd0dd")
	input_normal.set_border_width_all(2)
	input_normal.content_margin_left = 14
	input_normal.content_margin_right = 14
	input_normal.content_margin_top = 8
	input_normal.content_margin_bottom = 8
	var input_focus := input_normal.duplicate() as StyleBoxFlat
	input_focus.border_color = ROLE_BLUE
	email.add_theme_stylebox_override("normal", input_normal)
	email.add_theme_stylebox_override("read_only", input_normal)
	email.add_theme_stylebox_override("focus", input_focus)
	stack.add_child(email)

	var consent := CheckBox.new()
	consent.name = "NewsletterConsentCheck"
	consent.button_pressed = false
	consent.text = "Yes, send me occasional Waddle Wars updates (no spam, unsubscribe anytime)."
	consent.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	consent.custom_minimum_size.y = 44.0
	consent.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	consent.add_theme_font_override("font", UITheme.ui_font())
	consent.add_theme_font_size_override("font_size", maxi(13, roundi(body_size * 0.90)))
	for state_color: String in ["font_color", "font_hover_color", "font_pressed_color",
			"font_hover_pressed_color", "font_focus_color"]:
		consent.add_theme_color_override(state_color, ExpeditionMenuStyle.INK)
	stack.add_child(consent)

	var status := ExpeditionMenuStyle.label("", maxi(13, roundi(body_size * 0.92)), ROLE_BLUE)
	status.name = "NewsletterStatusLabel"
	status.add_theme_font_override("font", UITheme.ui_font())
	DetailStyle.clean_label(status, ROLE_BLUE)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.visible = false
	stack.add_child(status)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", maxi(6, roundi(10.0 * s)))
	stack.add_child(actions)

	var join := ExpeditionMenuStyle.button("JOIN UPDATES", true,
		maxi(15, roundi(22.0 * s)), maxf(44.0, 58.0 * s))
	join.name = "NewsletterJoinButton"
	join.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_child(join)

	var privacy := ExpeditionMenuStyle.button("PRIVACY", false,
		maxi(14, roundi(19.0 * s)), maxf(44.0, 58.0 * s))
	privacy.name = "NewsletterPrivacyLink"
	privacy.custom_minimum_size.x = maxf(96.0, 128.0 * s)
	privacy.visible = not GameConfig.is_portal_build()
	privacy.pressed.connect(func() -> void:
		if not GameConfig.is_portal_build():
			OS.shell_open(privacy_url()))
	actions.add_child(privacy)

	if NewsletterPolicy.status() == "subscribed_pending":
		status.visible = true
		status.text = "Confirmation sent — check your inbox (or enter another email)."
		status.add_theme_color_override("font_color", Color("20724c"))

	join.pressed.connect(func() -> void:
		if client.busy:
			return
		var err := NewsletterTransport.validation_error(email.text, consent.button_pressed)
		if not err.is_empty():
			status.visible = true
			status.text = err
			status.add_theme_color_override("font_color", Color("a52b30"))
			return
		join.disabled = true
		email.editable = false
		consent.disabled = true
		status.visible = true
		status.text = "Sending confirmation…"
		status.add_theme_color_override("font_color", ROLE_BLUE)
		client.submit(email.text, consent.button_pressed))

	client.completed.connect(func(ok: bool, message: String) -> void:
		if not is_instance_valid(card):
			return
		status.visible = true
		status.text = message
		status.add_theme_color_override("font_color", Color("20724c") if ok else Color("a52b30"))
		if ok:
			NewsletterPolicy.mark_joined()
			join.text = "CONFIRMATION SENT"
			join.disabled = true
			email.editable = false
			consent.disabled = true
		else:
			join.disabled = false
			email.editable = true
			consent.disabled = false)

	return card


static func open_nudge(host: Node, on_closed: Callable = Callable()) -> CanvasLayer:
	var existing := host.get_node_or_null("NewsletterNudgeModal") as CanvasLayer
	if existing != null:
		return existing
	var layer := _ModalLayer.new()
	layer.name = "NewsletterNudgeModal"
	layer.layer = 115
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	layer.on_closed = on_closed
	layer.make_card = func(p: bool, sc: float, cmp: bool) -> PanelContainer:
		return build_card(p, sc, cmp)
	host.add_child(layer)
	layer.build()
	return layer


class _ModalLayer:
	extends CanvasLayer

	var on_closed: Callable = Callable()
	var make_card: Callable = Callable()
	var _card_slot: VBoxContainer = null
	var _joined := false

	func build() -> void:
		var root := Control.new()
		root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(root)

		var scrim := ColorRect.new()
		scrim.color = Color(0.03, 0.08, 0.14, 0.62)
		scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		scrim.gui_input.connect(func(ev: InputEvent) -> void:
			if ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed:
				_dismiss_and_close())
		root.add_child(scrim)

		var center := CenterContainer.new()
		center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		center.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.add_child(center)

		var view := get_viewport().get_visible_rect().size
		var portrait := view.y >= view.x
		var panel := PanelContainer.new()
		panel.name = "NewsletterNudgePanel"
		panel.custom_minimum_size.x = clampf(view.x * (0.90 if portrait else 0.48), 300.0, 620.0)
		panel.add_theme_stylebox_override("panel", ExpeditionMenuStyle.material_card(28, 24))
		center.add_child(panel)

		_card_slot = VBoxContainer.new()
		_card_slot.add_theme_constant_override("separation", 12)
		panel.add_child(_card_slot)
		_show_invite(portrait)

	func _show_invite(portrait: bool) -> void:
		for child: Node in _card_slot.get_children():
			child.queue_free()
		var heading := ExpeditionMenuStyle.label("JOIN PENGUIN CLUB?", 32 if portrait else 30, ExpeditionMenuStyle.INK)
		heading.add_theme_font_override("font", ExpeditionMenuStyle.display_font())
		DetailStyle.clean_label(heading, ExpeditionMenuStyle.INK)
		heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_card_slot.add_child(heading)

		var copy := ExpeditionMenuStyle.label(
			"Want occasional dev updates and to vote on what comes next? Totally optional — no spam, ever, and unsubscribe anytime.",
			20 if portrait else 19, DetailStyle.INK)
		copy.add_theme_font_override("font", UITheme.ui_font())
		DetailStyle.clean_label(copy, DetailStyle.INK)
		copy.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		copy.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_card_slot.add_child(copy)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		_card_slot.add_child(row)

		var no_thanks := ExpeditionMenuStyle.button("NO THANKS", false, 22, 58)
		no_thanks.name = "NewsletterNudgeDismiss"
		no_thanks.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		no_thanks.pressed.connect(_dismiss_and_close)
		row.add_child(no_thanks)

		var join := ExpeditionMenuStyle.button("JOIN", true, 24, 58)
		join.name = "NewsletterNudgeJoin"
		join.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		join.pressed.connect(func() -> void: _show_form(portrait))
		row.add_child(join)
		if not UITheme.is_touch():
			no_thanks.grab_focus()

	func _show_form(portrait: bool) -> void:
		for child: Node in _card_slot.get_children():
			child.queue_free()
		var signup: PanelContainer = make_card.call(portrait, 0.92, true)
		_card_slot.add_child(signup)
		var client := signup.find_child("NewsletterClient", true, false) as NewsletterTransport
		if client != null:
			client.completed.connect(func(ok: bool, _msg: String) -> void:
				if ok:
					_joined = true)
		var close := ExpeditionMenuStyle.button("CLOSE", false, 20, 48)
		close.name = "NewsletterNudgeClose"
		close.custom_minimum_size.x = 180
		close.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		close.pressed.connect(_dismiss_and_close)
		_card_slot.add_child(close)

	func _unhandled_input(event: InputEvent) -> void:
		if event.is_action_pressed("ui_cancel"):
			get_viewport().set_input_as_handled()
			_dismiss_and_close()

	func _dismiss_and_close() -> void:
		if not _joined:
			NewsletterPolicy.dismiss()
		if on_closed.is_valid():
			on_closed.call()
		queue_free()
