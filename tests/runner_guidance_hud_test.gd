extends Node
## Presentation and pointer ownership contract. Run only through run_tests.sh,
## which isolates the project identity and user data from the player's save.

class InputProbe:
	extends Node
	var events: Array[InputEvent] = []

	func _unhandled_input(event: InputEvent) -> void:
		events.append(event)


var _passes: int = 0
var _failures: int = 0
var _skips: int = 0


func _ready() -> void:
	await _test_guidance_contract()
	await _test_countdown_first_frame()
	await _test_frozen_first_show_layout()
	await _test_guidance_optical_layout()
	print("[runner_guidance_hud] DONE: %d passed, %d failed" % [_passes, _failures])
	get_tree().quit(1 if _failures > 0 else 0)


func _model(step: int = 1) -> Dictionary:
	return {"visible": true, "title": "Change lanes" if step == 1 else "Jump",
		"instruction": "Swipe left or right" if step == 1 else "Swipe up",
		"input_kind": "touch", "input_cues": ["arrow:both"] if step == 1 else ["arrow:up"],
		"detail": "One swipe = one lane" if step == 1 else "Or tap to jump",
		"progress": "%d/3" % step, "confirmed": "" if step == 1 else "Lane change confirmed",
		"can_skip": true}


func _test_countdown_first_frame() -> void:
	for shape: Vector2i in [Vector2i(1920, 1080), Vector2i(800, 1733)]:
		var viewport := SubViewport.new()
		viewport.size = shape
		viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		add_child(viewport)
		var hud := RunnerHUD.new()
		viewport.add_child(hud)
		hud.setup()
		hud.show_message("3")
		var first := hud._start_card.get_global_rect()
		_check("countdown_first_frame_compact_" + str(shape) + " rect=" + str(first), first.size.y > 0.0
			and first.size.y < float(shape.y) * 0.35
			and Rect2(Vector2.ZERO, Vector2(shape)).encloses(first))
		await _settle()
		_check("countdown_no_first_frame_resize_" + str(shape) + " first=" + str(first.size) + " settled=" + str(hud._start_card.get_global_rect().size),
			absf(hud._start_card.get_global_rect().size.y - first.size.y) <= 2.0)
		hud.show_message("GO!")
		_check("countdown_go_same_card_" + str(shape) + " first=" + str(first.size) + " go=" + str(hud._start_card.get_global_rect().size),
			absf(hud._start_card.get_global_rect().size.y - first.size.y) <= 2.0)
		viewport.queue_free()
		await get_tree().process_frame


func _test_guidance_contract() -> void:
	var saved_insets := LayoutProfile.forced_insets
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1920, 1080)
	viewport.handle_input_locally = true
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(viewport)
	var probe := InputProbe.new()
	viewport.add_child(probe)
	var hud := RunnerHUD.new()
	viewport.add_child(hud)
	hud.setup()
	hud.set_pause_available(true)
	hud.guidance_skipped.connect(func() -> void:
		_skips += 1
		# Real core hides synchronously when it records Skip. The releasing
		# finger and emulated mouse must still belong to the retired card.
		hud.set_guidance({"visible": false}))
	_check("guidance_initially_hidden", not hud._guidance_card.visible)
	hud.set_guidance(_model())
	await _settle()
	_check("guidance_renders_current_model", hud._guidance_card.visible
		and hud._guidance_title.text == "Change lanes"
		and hud._guidance_progress.text == "1/3"
		and hud._guidance_skip.visible and not hud._guidance_confirmed.visible)
	var card_id := hud._guidance_card.get_instance_id()
	var button_id := hud._guidance_skip.get_instance_id()
	for index: int in 120:
		hud.set_guidance(_model())
	_check("repeated_model_reuses_card_and_button", card_id == hud._guidance_card.get_instance_id()
		and button_id == hud._guidance_skip.get_instance_id())
	_check("informational_card_parts_ignore_input", _information_ignores_input(hud._guidance_card, hud._guidance_skip))
	_check("touch_cue_uses_real_visible_texture", hud._guidance_cues.get_child(0) is TextureRect
		and (hud._guidance_cues.get_child(0) as TextureRect).texture.get_image().get_used_rect().has_area())
	var gesture := hud._guidance_cues.get_child(0) as TextureRect
	_check("touch_cue_uses_authored_hand_atlas", gesture.texture is AtlasTexture
		and (gesture.texture as AtlasTexture).atlas.resource_path.ends_with("gesture_atlas_v2.png"))
	_check("step_progress_matches_first_lesson", is_equal_approx(hud._guidance_bar.value, 1.0)
		and is_equal_approx(hud._guidance_bar.max_value, 3.0))
	var keyboard := _model()
	keyboard["input_kind"] = "keys"
	keyboard["input_cues"] = ["J", "L"]
	hud.set_guidance(keyboard)
	_check("keycaps_render_remapped_keys", hud._guidance_cues.get_child_count() == 2
		and hud._guidance_cues.get_child(0).get_child(0).text == "J"
		and hud._guidance_cues.get_child(1).get_child(0).text == "L")
	hud._reduced = true
	hud.set_guidance(_model(2))
	_check("reduced_motion_confirmation_is_static_text", hud._guidance_confirmed.visible
		and hud._guidance_confirmed.text == "Lane change confirmed"
		and hud._guidance_card.scale == Vector2.ONE and hud._guidance_card.modulate == Color.WHITE)
	hud.set_missions([
		{"id": "done", "text": "Jump 40 times in total", "done": true, "current": 40, "target": 40, "progress": 1.0, "scope": "Across runs"},
		{"id": "distance", "text": "Run 8000 m in total", "done": false, "current": 315, "target": 8000, "progress": 315.0/8000.0, "scope": "Across runs"},
	])
	_check("guidance_does_not_add_competing_next_objective", not hud._mission_panel.visible)
	hud.show_mission_complete("Jump 5 times in total")
	_check("reward_notice_waits_for_guidance", not hud._banner.visible and hud._banner_pending == "Jump 5 times in total")
	get_tree().paused = true
	hud.set_guidance({})
	_check("pause_keeps_reward_queued", not hud._banner.visible and not hud._banner_pending.is_empty())
	get_tree().paused = false
	hud.set_guidance(_model(2))
	_check("resume_does_not_cover_lesson_with_reward", not hud._banner.visible and not hud._banner_pending.is_empty())
	hud.set_guidance({})
	_check("queued_notice_appears_after_guidance", hud._banner.visible and hud._banner_pending.is_empty() and hud._banner_title.text == "Jump 5 times in total")
	hud.set_guidance(_model(2))
	get_tree().paused = true
	hud.set_guidance({})
	get_tree().paused = false
	hud.set_guidance({})
	_check("disabled_guidance_during_pause_delivers_notice_on_resume", hud._banner.visible and hud._banner_pending.is_empty())
	_check("empty_model_hides_guidance", not hud._guidance_card.visible)
	_check("next_objective_selects_first_unfinished_existing_mission", hud._next_mission_index == 1
		and not hud._mission_next_labels[0].visible and not hud._mission_next_labels[1].visible
		and hud._mission_scopes[1] == "Across runs"
		and hud._mission_pcts[1].text == "315 / 8,000"
		and is_equal_approx(hud._mission_goals[1], 8000.0))
	hud.show_message("3")
	_check("countdown_retains_avalanche_objective", hud._objective_label.visible
		and hud._objective_label.text == "Stay ahead of the avalanche")
	hud.show_message("")

	for row: Dictionary in [
		{"size": Vector2i(1920, 1080), "insets": Vector4(24, 20, 24, 20)},
		{"size": Vector2i(960, 540), "insets": Vector4(20, 18, 20, 18)},
		{"size": Vector2i(540, 960), "insets": Vector4(13, 29, 47, 31)},
		{"size": Vector2i(1080, 1920), "insets": Vector4(28, 52, 28, 42)},
	]:
		viewport.size = row["size"]
		LayoutProfile.forced_insets = row["insets"]
		hud._relayout()
		hud.set_guidance(_model(2))
		await _settle()
		var profile := LayoutProfile.for_view_size(Vector2(viewport.size), row["insets"])
		var rect := hud._guidance_card.get_global_rect()
		var skip_rect := hud._guidance_skip.get_global_rect()
		var tag := "%dx%d" % [viewport.size.x, viewport.size.y]
		_check("guidance_safe_%s" % tag, profile.contains_safe_rect(rect), str(rect))
		_check("skip_44px_target_%s" % tag, skip_rect.size.x >= 44.0 and skip_rect.size.y >= 44.0)
		_check("guidance_leaves_pause_clear_%s" % tag, not rect.intersects(hud._pause_button.get_global_rect()))
		_check("guidance_leaves_avalanche_clear_%s" % tag, not rect.intersects(hud._gauge_holder.get_global_rect()),
			"guidance=%s gauge=%s" % [rect, hud._gauge_holder.get_global_rect()])

	# Finger 0 is followed by emulated mouse AFTER the card has hidden.
	var at := hud._guidance_skip.get_global_rect().get_center()
	probe.events.clear()
	_push_touch(viewport, 0, at, true)
	_check("skip_finger_press_hides_card_once", _skips == 1 and not hud._guidance_card.visible)
	_push_mouse(viewport, at, true, InputEvent.DEVICE_ID_EMULATION)
	var drag := InputEventScreenDrag.new()
	drag.index = 0
	drag.position = at + Vector2(120, 0)
	drag.relative = Vector2(120, 0)
	viewport.push_input(drag, true)
	_push_touch(viewport, 0, at + Vector2(120, 0), false)
	_push_mouse(viewport, at + Vector2(120, 0), false, InputEvent.DEVICE_ID_EMULATION)
	_check("skip_consumes_entire_hidden_touch_and_emulated_stream", probe.events.is_empty()
		and not hud._guidance_skip.owns_pointer_input() and _skips == 1)

	# Secondary fingers have no emulated mouse; the owned release still stays
	# consumed, while another finger outside the now-hidden button is gameplay.
	hud.set_guidance(_model())
	await _settle()
	at = hud._guidance_skip.get_global_rect().get_center()
	probe.events.clear()
	_push_touch(viewport, 3, at, true)
	_push_touch(viewport, 3, at, false)
	_check("secondary_skip_finger_is_consumed", probe.events.is_empty() and _skips == 2)
	_push_touch(viewport, 4, Vector2(5, 5), true)
	_push_touch(viewport, 4, Vector2(5, 5), false)
	_check("hidden_skip_does_not_claim_unrelated_touch", probe.events.size() == 2 and _skips == 2)

	hud.set_guidance(_model())
	await _settle()
	at = hud._guidance_skip.get_global_rect().get_center()
	probe.events.clear()
	_push_mouse(viewport, at, true, 0)
	_push_mouse(viewport, at + Vector2(200, 0), false, 0)
	_check("mouse_skip_consumes_release_after_hiding", probe.events.is_empty() and _skips == 3
		and not hud._guidance_skip.owns_pointer_input())
	var complete := _model(3)
	complete["can_skip"] = false
	hud.set_guidance(complete)
	_check("completed_model_removes_skip_without_new_nodes", not hud._guidance_skip.visible
		and hud._guidance_skip.disabled and hud._guidance_card.get_instance_id() == card_id)
	hud.set_guidance({"visible": false})
	_check("explicit_hidden_model_hides_card", not hud._guidance_card.visible)
	LayoutProfile.forced_insets = saved_insets
	viewport.queue_free()
	await _settle()


func _test_frozen_first_show_layout() -> void:
	var saved_insets := LayoutProfile.forced_insets
	var saved_process_mode := process_mode
	process_mode = Node.PROCESS_MODE_ALWAYS
	LayoutProfile.forced_insets = Vector4.ZERO
	for row: Dictionary in [
		{"logical": Vector2i(1920, 1200), "pixels": Vector2i(1920, 1200)},
		{"logical": Vector2i(1920, 1080), "pixels": Vector2i(1920, 1080)},
		{"logical": Vector2i(800, 1733), "pixels": Vector2i(430, 932)},
	]:
		# A fresh HUD per size catches initial wrapping; rotating an already
		# settled card masked the oversized first-show allocation.
		var viewport := SubViewport.new()
		viewport.size = row["logical"]
		viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		add_child(viewport)
		var hud := RunnerHUD.new()
		viewport.add_child(hud)
		hud.setup()
		hud.set_pause_available(true)
		hud.set_stats(0.0, 0, 0, 1, RunnerConfig.MAX_HITS, RunnerConfig.CHASER_BASE_GAP)
		hud.set_missions([{"id": "distance", "text": "Run 8000 m in total", "done": false,
			"current": 0, "target": 8000, "progress": 0.0, "scope": "Across runs"}])
		hud.set_guidance(_model())
		get_tree().paused = true
		await _settle()
		var pixel_ratio := float(row["pixels"].x) / float(viewport.size.x)
		var tag := "%dx%d_frozen" % [row["pixels"].x, row["pixels"].y]
		_check("first_show_card_matches_measured_content_%s" % tag,
			hud._guidance_card.size.is_equal_approx(hud._guidance_card.get_combined_minimum_size()),
			"card=%s minimum=%s" % [hud._guidance_card.size, hud._guidance_card.get_combined_minimum_size()])
		hud.set_guidance(_model(2))
		await _settle()
		var card := hud._guidance_card.get_global_rect()
		var title := hud._guidance_title.get_global_rect()
		var progress := hud._guidance_progress.get_global_rect()
		var instruction := hud._guidance_instruction.get_global_rect()
		var confirmed := hud._guidance_confirmed.get_global_rect()
		var skip := hud._guidance_skip.get_global_rect()
		var cues := hud._guidance_cues.get_global_rect()
		var bar := hud._guidance_bar.get_global_rect()
		_check("confirmed_card_matches_measured_content_%s" % tag,
			hud._guidance_card.size.is_equal_approx(hud._guidance_card.get_combined_minimum_size()),
			"card=%s minimum=%s" % [hud._guidance_card.size, hud._guidance_card.get_combined_minimum_size()])
		_check("guidance_text_and_skip_enclosed_%s" % tag,
			card.encloses(title) and card.encloses(progress) and card.encloses(instruction)
			and card.encloses(confirmed) and card.encloses(skip)
			and card.encloses(cues) and card.encloses(bar))
		_check("guidance_rows_do_not_overlap_%s" % tag,
			not title.intersects(progress) and not title.intersects(skip) and not progress.intersects(skip)
			and instruction.position.y >= maxf(title.end.y, skip.end.y) - 0.1
			and confirmed.position.y >= instruction.end.y - 0.1
			and not cues.intersects(instruction) and not cues.intersects(skip)
			and not confirmed.intersects(progress) and not progress.intersects(bar))
		var readable := true
		for label: Label in [hud._guidance_title, hud._guidance_progress,
			hud._guidance_instruction, hud._guidance_confirmed]:
			readable = readable and label.get_visible_line_count() == label.get_line_count() \
				and label.get_theme_font_size("font_size") * hud._root.scale.x * pixel_ratio >= 14.0
		_check("guidance_copy_readable_at_rendered_pixels_%s" % tag, readable)
		_check("gesture_large_enough_to_teach_at_rendered_pixels_%s" % tag,
			cues.size.y * pixel_ratio >= 48.0)
		_check("skip_readable_and_44px_at_rendered_pixels_%s" % tag,
			skip.size.x * pixel_ratio >= 44.0 and skip.size.y * pixel_ratio >= 44.0
			and hud._guidance_skip.get_theme_font_size("font_size") * hud._root.scale.x * pixel_ratio >= 14.0)
		_check("compact_guidance_keeps_hud_clear_%s" % tag,
			not card.intersects(hud._pause_button.get_global_rect())
			and not card.intersects(hud._gauge_holder.get_global_rect())
			and not card.intersects(hud._mission_panel.get_global_rect()))
		# The central approach/player corridor stays uncovered. Portrait uses
		# the lower safe band above the gauge; desktop uses the left edge.
		var corridor := Rect2(Vector2(viewport.size) * Vector2(0.35, 0.36),
			Vector2(viewport.size) * Vector2(0.30, 0.33))
		_check("compact_guidance_keeps_hazard_corridor_clear_%s" % tag, not card.intersects(corridor), "card=%s corridor=%s gauge=%s" % [card,corridor,hud._gauge_holder.get_global_rect()])
		hud.set_guidance({"visible": false})
		_check("next_objective_appears_at_zero_metres_without_tick_%s" % tag,
			hud._mission_panel.visible and hud._shown_distance == 0
			and not hud._mission_next_labels[0].visible
			and hud._mission_scopes[0] == "Across runs"
			and hud._mission_pcts[0].text == "0 / 8,000")
		get_tree().paused = false
		viewport.queue_free()
		await _settle()
	LayoutProfile.forced_insets = saved_insets
	process_mode = saved_process_mode


func _test_guidance_optical_layout() -> void:
	var saved_insets := LayoutProfile.forced_insets
	var saved_scale: Variant = SettingsManager.settings["accessibility"]["hud_scale"]
	LayoutProfile.forced_insets = Vector4.ZERO
	# Test real copy, including the longer rebound-key instructions and success
	# footer. Rect containment alone previously passed while text touched snow.
	for row: Dictionary in [
		{"size": Vector2i(800, 1733), "pixels": Vector2(430, 932), "touch": true},
		{"size": Vector2i(720, 1560), "pixels": Vector2(360, 780), "touch": true},
		{"size": Vector2i(1920, 1080), "pixels": Vector2(1920, 1080), "touch": false},
	]:
		for selected_scale: float in [0.8, 1.0, 1.4]:
			SettingsManager.settings["accessibility"]["hud_scale"] = selected_scale
			var viewport := SubViewport.new()
			viewport.size = row["size"]
			viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
			add_child(viewport)
			var hud := RunnerHUD.new()
			viewport.add_child(hud)
			hud.setup()
			hud.set_pause_available(true)
			var guide := RunnerGuidance.new()
			guide.begin({})
			var bindings := {"steer_left": "J", "steer_right": "L", "jump": "Space", "slide": "Ctrl"}
			for step: int in 4:
				var confirmed := RunnerGuidance.CONFIRMATIONS[maxi(step - 1, 0)]
				var model := guide.model(row["touch"], bindings, confirmed)
				hud.set_guidance(model)
				await _settle()
				var tag := "%dx%d_scale_%.1f_step_%d" % [viewport.size.x, viewport.size.y, selected_scale, step]
				var card := hud._guidance_card.get_global_rect()
				var inner := hud._guidance_content.get_global_rect()
				var title := hud._guidance_title.get_global_rect()
				var instruction := hud._guidance_instruction.get_global_rect()
				var detail := hud._guidance_detail.get_global_rect()
				var progress := hud._guidance_progress.get_global_rect()
				var bar := hud._guidance_bar.get_global_rect()
				var confirmation := hud._guidance_confirmed.get_global_rect()
				var skip := hud._guidance_skip.get_global_rect()
				var cues := hud._guidance_cues.get_global_rect()
				var pixel_ratio: float = row["pixels"].x / viewport.size.x
				var safe_enclosed := card.encloses(inner)
				for part: Control in [hud._guidance_title, hud._guidance_instruction, hud._guidance_detail,
					hud._guidance_progress, hud._guidance_bar, hud._guidance_confirmed, hud._guidance_skip, hud._guidance_cues]:
					if part.visible:
						safe_enclosed = safe_enclosed and inner.grow(0.1).encloses(part.get_global_rect())
				_check("all_live_content_inside_ivory_%s" % tag, safe_enclosed,
					"card=%s inner=%s title=%s detail=%s footer=%s" % [card, inner, title, detail, confirmation])
				# Allow for the source texture's visible bevel/snow, then require
				# readable air beyond it. Values are screen-space acceptance floors,
				# independent of the card's implementation margins.
				_check("painted_rim_has_optical_air_%s" % tag,
					(inner.position.x - card.position.x) * pixel_ratio >= 17.0
					and (inner.position.y - card.position.y) * pixel_ratio >= 20.0
					and (card.end.x - inner.end.x) * pixel_ratio >= 17.0
					and (card.end.y - inner.end.y) * pixel_ratio >= 15.0)
				_check("measured_rows_separate_%s" % tag,
					instruction.position.y >= title.end.y
					and (not hud._guidance_skip.visible or instruction.position.y >= skip.end.y)
					and (not hud._guidance_detail.visible or detail.position.y >= instruction.end.y)
					and confirmation.position.y >= maxf(instruction.end.y, detail.end.y if hud._guidance_detail.visible else 0.0)
					and (not hud._guidance_cues.visible or confirmation.position.y >= cues.end.y)
					and not confirmation.intersects(progress) and not confirmation.intersects(bar)
					and not progress.intersects(bar))
				var unclipped := true
				for label: Label in [hud._guidance_title, hud._guidance_instruction, hud._guidance_detail,
					hud._guidance_progress, hud._guidance_confirmed]:
					if label.visible:
						unclipped = unclipped and label.get_visible_line_count() == label.get_line_count()
				_check("all_copy_unclipped_%s" % tag, unclipped)
				_check("supporting_hint_preserved_%s" % tag,
					hud._guidance_detail.text == String(model.get("detail", ""))
					and hud._guidance_detail.visible == model.has("detail"))
				_check("guidance_safe_and_gauge_clear_%s" % tag,
					Rect2(Vector2.ZERO, Vector2(viewport.size)).encloses(card)
					and not card.intersects(hud._gauge_holder.get_global_rect()))
				if step < 3:
					_check("skip_keeps_screen_finger_target_%s" % tag,
						skip.size.x * pixel_ratio >= 44.0 and skip.size.y * pixel_ratio >= 44.0)
					guide.observe(RunnerGuidance.ACTIONS[step])
			viewport.queue_free()
			await _settle()
	SettingsManager.settings["accessibility"]["hud_scale"] = saved_scale
	LayoutProfile.forced_insets = saved_insets


func _information_ignores_input(node: Node, skip: Button) -> bool:
	if node == skip:
		return skip.mouse_filter == Control.MOUSE_FILTER_STOP
	if node is Control and (node as Control).mouse_filter != Control.MOUSE_FILTER_IGNORE:
		return false
	for child: Node in node.get_children():
		if not _information_ignores_input(child, skip):
			return false
	return true


func _push_touch(viewport: SubViewport, index: int, at: Vector2, down: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = at
	event.pressed = down
	viewport.push_input(event, true)


func _push_mouse(viewport: SubViewport, at: Vector2, down: bool, device: int) -> void:
	var event := InputEventMouseButton.new()
	event.device = device
	event.button_index = MOUSE_BUTTON_LEFT
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	event.position = at
	event.global_position = at
	event.pressed = down
	viewport.push_input(event, true)


func _settle() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passes += 1
		print("[runner_guidance_hud] PASS %s" % label)
	else:
		_failures += 1
		print("[runner_guidance_hud] FAIL %s %s" % [label, detail])
