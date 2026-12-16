extends "res://scripts/ui/customize_menu.gd"
## Finished outfit illustrations with temporary multi-slot try-on. Real
## ownership, fish confirmation and explicit Equip remain in CustomizeMenu.

var _premium_page: Control = null
const Target = preload("res://scripts/progression/cosmetic_target.gd")
const GuidanceArt = preload("res://scripts/ui/guidance_art.gd")
const OUTFIT_PREVIEW := preload("res://scripts/ui/wardrobe_outfit_preview.gd")
const OUTFIT_LIBRARY := preload("res://scripts/ui/wardrobe_outfit_library.gd")
const SELECTION_SURFACE := preload("res://scripts/ui/wardrobe_selection_surface.gd")
const CATEGORY_SURFACE := preload("res://scripts/ui/wardrobe_category_surface.gd")
const PORTRAIT_MASK := preload("res://scripts/shaders/wardrobe_card_portrait.gdshader")
const CATEGORY_ATLAS := "res://assets/art/ui/menu/wardrobe_category_icons_v3.png"
const TRY_ON_ICON_SVG := '<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64"><path d="M27 17c0-9 14-9 14-1 0 6-9 6-9 13v3L8 47c-3 2-2 6 2 6h44c4 0 5-4 2-6L32 32" fill="none" stroke="#10264a" stroke-width="5" stroke-linecap="round" stroke-linejoin="round"/></svg>'
const OWNED_CHECK_SVG := '<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64"><path d="M12 32l13 13 27-29" fill="none" stroke="#ffffff" stroke-width="10" stroke-linecap="round" stroke-linejoin="round"/></svg>'
# Tight alpha bounds retain the approved simple painted silhouettes. The
# generated atlas remains intact; AtlasTexture supplies runtime regions.
const CATEGORY_REGIONS := {
	"body": Rect2(52, 210, 348, 338),
	"hat": Rect2(489, 215, 324, 312),
	"goggles": Rect2(889, 279, 395, 214),
	"scarf": Rect2(1356, 249, 307, 293),
	"trail": Rect2(1745, 233, 382, 280),
}
var _outfit_stage: OUTFIT_PREVIEW = null
var _outfit_library: OUTFIT_LIBRARY = null
var _try_on_loadout: Dictionary = {}
var _try_on_note: Label = null
var _try_on_instruction: Label = null
const EQUIP_SLOT_NAMES := {"body": "PENGUIN", "hat": "HAT", "goggles": "EYEWEAR", "scarf": "NECKWEAR", "trail": "TRAIL"}
var _purchase_error := ""
var _reset_try_on_button: Button = null
var _currency_pill: PanelContainer = null
var _gallery_scroll: ScrollContainer = null
var _gallery_inset: MarginContainer = null
var _gallery_dots: HBoxContainer = null
var _gallery_reveal_revision := 0
var _saving_button: Button = null
var _saving_status: Label = null
static var _price_fish_texture: AtlasTexture = null
const PORTRAIT_BY_BODY := {
	"body_classic": "emperor_portrait_v1.webp",
	"body_adelie": "adelie_portrait_v1.webp",
	"body_gentoo": "gentoo_portrait_v1.webp",
	"body_chinstrap": "chinstrap_portrait_v1.webp",
	"body_snowy": "little_blue_portrait_v1.webp",
	"body_midnight": "king_portrait_v1.webp",
	"body_rockhopper": "rockhopper_portrait_v1.webp",
	"body_macaroni": "macaroni_portrait_v1.webp",
}


func _ready() -> void:
	UITheme.apply_ui_scale(self)
	ExpeditionMenuStyle.add_backdrop(self, "penguins")
	Target.sanitize()
	_try_on_loadout = Progression.equipped().duplicate(true)
	_outfit_library = OUTFIT_LIBRARY.new()
	add_child(_outfit_library)
	_outfit_library.preview_changed.connect(_on_outfit_preview_changed)
	_build_page()
	var target := Target.summary()
	if not target.is_empty():
		_select_category(String(target["category"]))
		_select_item(String(target["id"]))
	Progression.fish_changed.connect(_update_fish_label)
	Progression.cosmetics_changed.connect(_on_cosmetics_changed)
	get_viewport().size_changed.connect(_on_viewport_size_changed)
	UITheme.attach_swipe_back(self, _go_back)


func _on_viewport_size_changed() -> void:
	if _orientation_reflow_queued:
		return
	_orientation_reflow_queued = true
	_rebuild_premium_page.call_deferred()


func _rebuild_premium_page() -> void:
	_orientation_reflow_queued = false
	if is_inside_tree():
		_build_page()


func _build_page() -> void:
	var category := _current_category
	var selected := _selected_id
	if _premium_page != null:
		# Rebuild can run inside viewport.size_changed. Freeing the old tree
		# synchronously invalidates callbacks still on that signal's call stack.
		_premium_page.hide()
		_premium_page.queue_free()
	_preview_pivot = null
	_penguin = null
	_preview_trail = null
	_item_grid = null
	_loadout_box = null
	_detail_action = null
	_outfit_stage = null
	_try_on_note = null
	_try_on_instruction = null
	_reset_try_on_button = null
	_currency_pill = null
	_saving_button = null
	_saving_status = null
	_previewed_equipped.clear()
	_tab_buttons.clear()
	_profile = LayoutProfile.for_viewport(get_viewport())
	_boost = _tall_boost()
	var shell := ExpeditionSubmenuShell.build(self, "penguins", "Penguins", 0.0)
	_premium_page = shell["root"] as Control
	var content := shell["content"] as VBoxContainer
	var scroll := shell["scroll"] as ScrollContainer
	var portrait := bool(shell["portrait"])
	if portrait:
		# The reference category shelf spans the phone safe area. Its header
		# already has its own rounded cap; a second gutter shrank every row.
		for side: String in ["left", "right"]:
			_premium_page.add_theme_constant_override("margin_%s" % side, 0)
		_premium_page.add_theme_constant_override("margin_top", 8)
		_premium_page.add_theme_constant_override("margin_bottom", 8)
	else:
		_premium_page.add_theme_constant_override("margin_top", 12)
		(_premium_page.get_child(0) as VBoxContainer).add_theme_constant_override(
			"separation", roundi(_profile.safe_rect.size.y * 0.018))
		content.add_theme_constant_override("separation", 0)
		# Compact page gaps leave room for a fixed footer inside the wardrobe
		# enclosure, with only the choices using the existing scroller.
		var wardrobe_page := scroll.get_parent() as VBoxContainer
		wardrobe_page.add_theme_constant_override("separation", _gap(8))
	# Preserve scroll reachability at larger accessibility text sizes while
	# keeping the reference's clean edge instead of a permanent gray rail.
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	var header := _premium_page.find_child("ExpeditionHeader", true, false) as Control
	# The approved Penguins header is a generous ivory capsule, with a navy
	# live title and portrait roundel; it is not the floating ice-title family.
	header.custom_minimum_size.y = _profile.safe_rect.size.x * 0.145 if portrait \
		else _profile.safe_rect.size.y * 0.13
	var header_surface := header.get_node("SharedSnowHeader") as Panel
	header_surface.add_theme_stylebox_override("panel", ExpeditionMenuStyle.material_box(false, 0.0, 0.0))
	_currency_pill = ExpeditionMenuStyle.currency_pill(Progression.get_fish(), false)
	var back := shell["back"] as Button
	var back_extent := header.custom_minimum_size.y * 0.86
	back.custom_minimum_size = Vector2.ONE * back_extent
	back.position = Vector2.ONE * header.custom_minimum_size.y * 0.06
	back.size = Vector2.ONE * back_extent
	var header_height := header.custom_minimum_size.y
	var fish_icon := _currency_pill.find_child("FishSymbol", true, false) as TextureRect
	fish_icon.custom_minimum_size = Vector2(header_height * (0.48 if portrait else 0.72), header_height * (0.40 if portrait else 0.56))
	var balance := _currency_pill.find_child("FishAmount", true, false) as Label
	balance.add_theme_font_size_override("font_size", roundi(header_height * (0.28 if portrait else 0.35)))
	# The phone cap includes a compact spendable balance; its accessible name
	# retains the exact amount when thousands need abbreviation.
	balance.visible = true
	_currency_pill.tooltip_text = "%s fish" % ExpeditionMenuStyle.grouped_amount(Progression.get_fish())
	_currency_pill.accessibility_name = _currency_pill.tooltip_text
	_currency_pill.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_currency_pill.add_theme_stylebox_override("panel", ExpeditionMenuStyle.material_box(false,
		header_height * 0.15, header_height * 0.07))
	_currency_pill.offset_left = -header_height * 2.0
	_currency_pill.offset_top = header_height * 0.13
	_currency_pill.offset_right = -header_height * 0.25
	_currency_pill.offset_bottom = header_height * 0.87
	header.add_child(_currency_pill)
	var header_art := header.find_child("ApprovedTitleArtwork", true, false) as TextureRect
	if header_art != null:
		header_art.hide()
	var title_row := HBoxContainer.new()
	title_row.name = "PenguinsReferenceTitle"
	title_row.set_anchors_preset(Control.PRESET_CENTER_TOP)
	var title_width := _profile.safe_rect.size.x * (0.57 if portrait else 0.36)
	title_row.offset_left = -title_width * 0.5
	title_row.offset_right = title_width * 0.5
	title_row.offset_bottom = header_height
	title_row.alignment = BoxContainer.ALIGNMENT_CENTER
	title_row.add_theme_constant_override("separation", roundi(header_height * 0.10))
	header.add_child(title_row)
	var title_icon := TextureRect.new()
	title_icon.name = "PenguinsTitlePortrait"
	title_icon.texture = ExpeditionMenuStyle._material_texture(
		"res://assets/art/ui/menu/home_profile_icon_exact_v1.webp")
	title_icon.custom_minimum_size = Vector2.ONE * header_height * 0.82
	title_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	title_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	title_row.add_child(title_icon)
	var title_text := ExpeditionMenuStyle.label("PENGUINS", roundi(header_height * (0.49 if portrait else 0.60)))
	title_text.name = "PenguinsTitleText"
	title_text.add_theme_font_override("font", ExpeditionMenuStyle.display_font())
	title_text.add_theme_color_override("font_shadow_color", Color("06152e"))
	title_text.add_theme_constant_override("shadow_offset_y", 3)
	title_text.add_theme_constant_override("shadow_offset_x", 0)
	title_text.add_theme_color_override("font_outline_color", Color("a8c5df"))
	title_text.add_theme_constant_override("outline_size", 1)
	title_text.autowrap_mode = TextServer.AUTOWRAP_OFF
	title_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title_row.add_child(title_text)
	_position_currency_pill.call_deferred()
	var hero_host: VBoxContainer = content
	if portrait:
		# Keep the phone hero fixed; only wardrobe choices use the scroller.
		var page := scroll.get_parent() as VBoxContainer
		page.add_theme_constant_override("separation", 12)
		var fixed := VBoxContainer.new()
		fixed.name = "FixedPenguinStage"
		fixed.add_theme_constant_override("separation", 8)
		page.add_child(fixed)
		page.move_child(fixed, scroll.get_index())
		hero_host = fixed
	_fish_label = _currency_pill.find_child("FishAmount", true, false) as Label
	_outfit_stage = OUTFIT_PREVIEW.new()
	_outfit_stage.library = _outfit_library
	# Reserve card minima and their selection halo, including layout rounding
	# at the 800x1422 phone canvas, before the fixed dots and try-on footer.
	# The fuller reference footer needs 20 more logical pixels at 800x1422.
	# Recover that space from the hero reserve, preserving card/type minima.
	# Larger accessibility text can still use the wardrobe scroller.
	_outfit_stage.custom_minimum_size.y = _profile.safe_rect.size.y * 0.435
	if portrait:
		# Taller phones give extra scene height to the hero, not blue card padding.
		# Normalize the approved 800x1422 breakpoint to the logical canvas width.
		# A wider internal render size is not a taller phone: using 1422 directly
		# at 1920x3413 consumed the space reserved for cards and pagination.
		var short_phone_height := 1422.0 * _profile.viewport_size.x / 800.0
		_outfit_stage.custom_minimum_size.y = minf(_profile.safe_rect.size.y, short_phone_height) * 0.29 + maxf(0.0, _profile.safe_rect.size.y - short_phone_height) * 0.70
	_outfit_stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if portrait:
		hero_host.add_child(_outfit_stage)
	else:
		var art_stage := shell["art_stage"] as Control
		art_stage.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		art_stage.custom_minimum_size.x = _profile.safe_rect.size.x * 0.455
		_outfit_stage.custom_minimum_size = Vector2.ZERO
		_outfit_stage.set_anchors_preset(Control.PRESET_FULL_RECT)
		_outfit_stage.offset_top = -_profile.safe_rect.size.y * 0.025
		_outfit_stage.offset_bottom = -_profile.safe_rect.size.y * 0.09
		art_stage.add_child(_outfit_stage)
	_build_detail_bar(hero_host)
	var detail_card := hero_host.get_child(hero_host.get_child_count() - 1) as Control
	_compact_detail_card(detail_card, portrait)
	_build_target_choice(hero_host, portrait)
	_build_wardrobe(content, portrait)
	# The finished image is always the preview. Selecting a card does not
	# purchase or equip anything, including across multiple category tabs.
	set_process(false)
	_recolor_labels(detail_card)
	ExpeditionMenuStyle.style_button(_detail_action, true, _f(23))
	_detail_action.add_theme_font_size_override("font_size", roundi(_profile.safe_rect.size.y * (0.029 if portrait else 0.056)))
	_detail_action.resized.connect(_fit_detail_action)
	# Equipped is a real disabled state, but retains the reference's coral
	# action treatment. Ownership text remains truthful.
	_detail_action.add_theme_stylebox_override("disabled",
		ExpeditionMenuStyle.material_box(true, 10.0, 4.0))
	_detail_action.add_theme_color_override("font_disabled_color", Color.WHITE)
	_current_category = category
	_select_category(category)
	if (selected.is_empty() and category != "body") or String(CosmeticsDB.get_item(selected).get(
			"category", "")) == category:
		_select_item(selected)
	_refresh_loadout()
	_update_fish_label(Progression.get_fish())
	_refresh_preview()
	# Reapply after containers settle so the balance's real text minimum, not
	# its initial placeholder width, determines the painted header inset.
	get_tree().process_frame.connect(func() -> void:
		_position_currency_pill.call_deferred(), CONNECT_ONE_SHOT)


func _compact_detail_card(card: Control, portrait: bool) -> void:
	_detail_swatch.hide()
	_detail_desc.hide()
	var old_stack := card.get_child(0)
	var layout := Control.new()
	layout.name = "ReferenceEquipLayout"
	# The desktop name/action panel shares the first view with the saving-goal
	# row and complete item cards. Spend height on their prices/status rather
	# than an oversized heading; short windows retain a full-size action and
	# the existing outer scroller. Phone composition remains unchanged.
	var height := _profile.safe_rect.size.y * (0.105 if portrait else 0.155)
	if not portrait:
		var action_floor := 44.0 * _profile.viewport_size.y / maxf(1.0, float(get_window().size.y))
		height = maxf(height, action_floor / 0.44)
	layout.custom_minimum_size.y = height
	card.add_child(layout)
	card.name = "ReferenceEquipPanel"
	card.custom_minimum_size = Vector2(_profile.safe_rect.size.x * (0.52 if portrait else 0.43), height)
	card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER if portrait else Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", StyleBoxEmpty.new() if portrait
		else ExpeditionMenuStyle.material_card(10.0, 3.0))
	var name_plate := PanelContainer.new()
	name_plate.name = "OutfitNamePlate"
	name_plate.set_anchors_preset(Control.PRESET_TOP_WIDE)
	name_plate.offset_bottom = height * (0.59 if portrait else 0.47)
	name_plate.add_theme_stylebox_override("panel", ExpeditionMenuStyle.material_box(false, 8.0, 2.0)
		if portrait else StyleBoxEmpty.new())
	layout.add_child(name_plate)
	_detail_name.reparent(name_plate)
	_detail_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_detail_name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_detail_name.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_detail_name.add_theme_font_override("font", ExpeditionMenuStyle.display_font())
	# This inherited Label bypasses ExpeditionMenuStyle.label; retain that
	# helper's dimensional navy treatment, matching the page title above.
	_detail_name.add_theme_color_override("font_shadow_color", Color(0.02, 0.08, 0.16, 0.22))
	_detail_name.add_theme_constant_override("shadow_offset_y", 2)
	_detail_name.add_theme_font_size_override("font_size", roundi(_profile.safe_rect.size.y * (0.030 if portrait else 0.074)))
	_detail_name.resized.connect(_fit_detail_name)
	name_plate.resized.connect(_fit_detail_name)
	_detail_action.reparent(layout)
	_detail_action.name = "OutfitEquipAction"
	_detail_action.clip_text = true
	_detail_action.custom_minimum_size = Vector2(0, height * (0.54 if portrait else 0.44))
	_detail_action.anchor_left = 0.095 if portrait else 0.18
	_detail_action.anchor_right = 0.905 if portrait else 0.82
	_detail_action.anchor_top = 0.46 if portrait else 0.49
	_detail_action.anchor_bottom = 1.0 if portrait else 0.94
	_detail_action.set_offset(SIDE_LEFT, 0)
	_detail_action.set_offset(SIDE_RIGHT, 0)
	_detail_action.set_offset(SIDE_TOP, 0)
	_detail_action.set_offset(SIDE_BOTTOM, 0)
	# Base selection still updates these metadata controls.
	_detail_swatch.reparent(layout)
	_detail_desc.reparent(layout)
	old_stack.queue_free()


func _refresh_preview() -> void:
	if _outfit_stage == null:
		return
	_previewed_equipped = _preview_equipped()
	_outfit_stage.show_equipped(_previewed_equipped)
	_update_try_on_note()


func _preview_equipped() -> Dictionary:
	return _try_on_loadout.duplicate(true)


func _update_try_on_note() -> void:
	if _try_on_note == null:
		return
	var changed := 0
	for category: String in CosmeticsDB.CATEGORIES:
		changed += int(String(_try_on_loadout.get(category, "")) != Progression.get_equipped(category))
	_try_on_note.text = "YOUR OUTFIT" if changed == 0 else "TRYING ON"
	_try_on_instruction.text = ""
	_try_on_instruction.visible = not _purchase_error.is_empty()
	_try_on_note.tooltip_text = "Your saved outfit." if changed == 0 else "Temporary preview: %d unequipped %s. Use Equip to save each item." % [changed, "item" if changed == 1 else "items"]
	if not _purchase_error.is_empty():
		_try_on_instruction.text = _purchase_error
		_try_on_note.tooltip_text = _purchase_error
	_try_on_note.accessibility_name = _try_on_note.tooltip_text
	_try_on_instruction.accessibility_name = _try_on_instruction.text
	_try_on_instruction.add_theme_color_override("font_color", ExpeditionMenuStyle.INK_MUTED if _purchase_error.is_empty() else Color("962d2d"))
	_reset_try_on_button.disabled = changed == 0


func _reset_try_on() -> void:
	_purchase_error = ""
	_try_on_loadout = Progression.equipped().duplicate(true)
	_select_category(_current_category)


func _on_outfit_preview_changed(_key: String, _texture: Texture2D, _state: String) -> void:
	if _detail_action != null:
		# Re-evaluate cost/ownership only after the selected illustration is
		# ready. _select_item reuses the same key, so this does not load again.
		_update_selected_item(_selected_id, false)


func _category_icon(category: String) -> Texture2D:
	if category == "none":
		return _cached_icon(_swatch_svg(""))
	var atlas := ExpeditionMenuStyle._material_texture(CATEGORY_ATLAS)
	if atlas == null:
		return null
	var texture := AtlasTexture.new()
	texture.atlas = atlas
	var region: Rect2 = CATEGORY_REGIONS.get(category, CATEGORY_REGIONS["body"])
	var scale := atlas.get_size() / Vector2(2172, 724)
	texture.region = Rect2(region.position * scale, region.size * scale)
	texture.filter_clip = true
	return texture


func _portrait_texture(body_id: String) -> Texture2D:
	var portrait_path := String(PORTRAIT_BY_BODY.get(body_id,
		"emperor_portrait_v1.webp"))
	return ExpeditionMenuStyle._material_texture(
		"res://assets/art/ui/menu/%s" % portrait_path)


func _select_item(id: String) -> void:
	_update_selected_item(id, true)


func _update_selected_item(id: String, reveal_card: bool) -> void:
	if (id.is_empty() and _current_category == "body") or (not id.is_empty() and String(CosmeticsDB.get_item(id).get("category", "")) != _current_category):
		return
	if id != _selected_id:
		_purchase_error = ""
	_try_on_loadout[_current_category] = id
	super._select_item(id)
	if _detail_name != null:
		_detail_name.text = _detail_name.text.to_upper()
		_fit_detail_name()
		_detail_action.text = _detail_action.text.to_upper()
		if _detail_action.text == "EQUIP":
			_detail_action.text = "EQUIP %s" % EQUIP_SLOT_NAMES[_current_category]
		if id.is_empty() and not _detail_action.disabled:
			_detail_action.text = "REMOVE"
		if _outfit_library != null and _outfit_library.state != "ready":
			_detail_action.disabled = true
			_detail_action.text = "LOADING PREVIEW" if _outfit_library.state == "loading" else "PREVIEW UNAVAILABLE"
		_detail_action.accessibility_name = _detail_action.text
		var info := CosmeticsDB.get_item(id) if not id.is_empty() else {}
		if not id.is_empty() and not Progression.is_cosmetic_unlocked(id) \
				and String(info.get("unlock_source", "")) == "streak_milestone":
			_detail_action.accessibility_name = "Unlock by playing %d days in a row." % int(info.get("streak_days", 0))
		elif _detail_action.text.begins_with("EQUIP "):
			_detail_action.accessibility_name = "Equip %s. Saves this item only; equip other previewed items separately." % _detail_name.text
		_detail_action.tooltip_text = _detail_action.accessibility_name
		_fit_detail_action()
	if _item_grid != null:
		for tile: Button in _item_grid.get_children():
			_update_item_status(tile, id)
			var rim := tile.get_node_or_null("EquippedRim") as Control
			if rim != null:
				var surface := rim.get_theme_stylebox("panel") as SELECTION_SURFACE
				surface.selected = String(tile.get_meta("cosmetic_id", "")) == id
				rim.queue_redraw()
	if _detail_swatch != null and PORTRAIT_BY_BODY.has(id):
		_detail_swatch.texture = _portrait_texture(id)
	_refresh_target_choice()
	if reveal_card:
		_gallery_reveal_revision += 1
		_reveal_selected_card.call_deferred(id, _current_category, _gallery_reveal_revision)


func _reveal_selected_card(id: String, category: String, revision: int) -> void:
	# New category tiles need their container widths before paging. A newer
	# selection or explicit page arrow invalidates this pending reveal.
	for _frame: int in 2:
		if not is_inside_tree():
			return
		await get_tree().process_frame
	if revision != _gallery_reveal_revision or category != _current_category or id != _selected_id:
		return
	var tile := _tile_for_id(id)
	if tile == null or _gallery_scroll == null:
		return
	if not _gallery_scroll.get_global_rect().grow(1.0).encloses(tile.get_global_rect()):
		_set_gallery_page(tile.get_index() / 3)


func _fit_detail_name() -> void:
	if _detail_name == null or _profile == null or _detail_name.size.x <= 0.0:
		return
	# Tall phones need a width constraint as well as the authored height scale.
	# Keep the entire item name, including the widest hats/trails, inside its pill.
	var font := _detail_name.get_theme_font("font")
	var available_width := maxf(1.0, _detail_name.size.x - 16.0)
	var plate := _detail_name.get_parent() as PanelContainer
	if plate == null or plate.size.y <= 0.0:
		return
	var available_height := (plate.size.y - plate.get_theme_stylebox("panel").get_minimum_size().y) * 0.90
	var font_size := maxi(1, roundi(_profile.safe_rect.size.y * (0.030 if _profile.is_portrait() else 0.074)))
	while font_size > 1 and (font.get_string_size(_detail_name.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > available_width
			or font.get_height(font_size) > available_height):
		font_size -= 1
	_detail_name.add_theme_font_size_override("font_size", font_size)


func _fit_detail_action() -> void:
	if _detail_action == null or _profile == null or _detail_action.size.x <= 0.0:
		return
	var portrait := _profile.is_portrait()
	var short_action := _detail_action.text in ["EQUIPPED", "REMOVE"] or _detail_action.text.begins_with("EQUIP ")
	var preferred := roundi(_profile.safe_rect.size.y * (
		(0.029 if portrait else 0.056) if short_action else (0.021 if portrait else 0.033)))
	var font := _detail_action.get_theme_font("font")
	var available_width := _detail_action.size.x * 0.82
	var available_height := _detail_action.size.y * 0.68
	var font_size := maxi(1, preferred)
	while font_size > 1 and (font.get_string_size(_detail_action.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > available_width
			or font.get_height(font_size) > available_height):
		font_size -= 1
	_detail_action.add_theme_font_size_override("font_size", font_size)


func _open_buy_dialog(id: String, category: String, item_name: String, cost: int) -> void:
	super._open_buy_dialog(id, category, item_name, cost)
	_recolor_labels(_buy_dialog)
	for panel: PanelContainer in _buy_dialog.find_children("*", "PanelContainer", true, false):
		panel.add_theme_stylebox_override("panel", ExpeditionMenuStyle.material_card(20, 18))
	for button: Button in _buy_dialog.find_children("*", "Button", true, false):
		ExpeditionMenuStyle.style_button(button, button.text == "Buy", _f(22))


func _on_item_pressed(id: String) -> void:
	if _outfit_library == null or _outfit_library.state != "ready" or id != _selected_id:
		return
	super._on_item_pressed(id)


func _commit_buy(id: String, _category: String) -> void:
	# Buying grants ownership. Wearing it is a separate, clearly labelled
	# action; neither browsing nor the purchase confirmation changes loadout.
	_close_buy_dialog()
	_purchase_error = ""
	if not Progression.try_unlock_cosmetic(id):
		_purchase_error = "Not enough fish. Still trying on."
	_select_item(id)


func _update_fish_label(total: int) -> void:
	super._update_fish_label(total)
	if _fish_label != null:
		_fish_label.text = _compact_fish_amount(total) if _profile.is_portrait() else ExpeditionMenuStyle.grouped_amount(total)
	if _currency_pill != null:
		_currency_pill.tooltip_text = "%s fish" % ExpeditionMenuStyle.grouped_amount(total)
		_currency_pill.accessibility_name = _currency_pill.tooltip_text
	_position_currency_pill.call_deferred()
	_refresh_target_choice()


static func _compact_fish_amount(total: int) -> String:
	if total < 1000:
		return str(total)
	if total < 1000000:
		return "%sK" % ("%.1f" % (float(total) / 1000.0)).trim_suffix(".0")
	if total < 1000000000:
		return "%sM" % ("%.1f" % (float(total) / 1000000.0)).trim_suffix(".0")
	if total < 1000000000000:
		return "%sB" % ("%.1f" % (float(total) / 1000000000.0)).trim_suffix(".0")
	if total < 1000000000000000:
		return "%sT" % ("%.1f" % (float(total) / 1000000000000.0)).trim_suffix(".0")
	return "%sQ" % ("%.1f" % (float(total) / 1000000000000000.0)).trim_suffix(".0")


func _position_currency_pill() -> void:
	if _currency_pill == null or not is_instance_valid(_currency_pill):
		return
	var header := _currency_pill.get_parent() as Control
	var title := header.get_node("PenguinsReferenceTitle") as Control
	var back := header.get_node("Back") as Control
	var height := header.size.y
	var inset := height * 0.25
	var available := header.size.x * 0.5 - title.get_combined_minimum_size().x * 0.5 - inset - height * 0.08
	# Exact amounts remain in accessibility/tooltip text. Extremely large
	# balances must not steal the title's space or protrude through the cap.
	if _currency_pill.get_combined_minimum_size().x > available:
		_fish_label.text = _compact_fish_amount(Progression.get_fish())
	var minimum := _currency_pill.get_combined_minimum_size()
	var pill_height := maxf(minimum.y, height * 0.74)
	_currency_pill.offset_left = -inset - minimum.x
	_currency_pill.offset_right = -inset
	_currency_pill.offset_top = (height - pill_height) * 0.5
	_currency_pill.offset_bottom = (height + pill_height) * 0.5
	UtilityScreenLayout.align_header_controls(_profile, title, back, [_currency_pill])


func _build_wardrobe(parent: BoxContainer, portrait: bool) -> void:
	var choices_scroll := parent.get_parent() as ScrollContainer
	var fixed_page := choices_scroll.get_parent() as VBoxContainer
	if not portrait:
		for child: Control in parent.get_children():
			child.reparent(fixed_page)
			fixed_page.move_child(child, choices_scroll.get_index())
	# Both orientations share the reference's ivory enclosure. The expanding
	# carousel spends available height on portraits, never an empty spacer.
	var enclosure := ExpeditionMenuStyle.panel(fixed_page)
	enclosure.name = "WardrobeEnclosure"
	enclosure.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var enclosure_face := ExpeditionMenuStyle.material_card(
		_profile.safe_rect.size.x * (0.018 if portrait else 0.014), 0.0)
	enclosure_face.content_margin_top = _profile.safe_rect.size.y * (0.026 if portrait else 0.042)
	enclosure_face.content_margin_bottom = _profile.safe_rect.size.y * (0.020 if portrait else 0.030)
	enclosure.add_theme_stylebox_override("panel", enclosure_face)
	var enclosure_stack := VBoxContainer.new()
	enclosure_stack.name = "WardrobeEnclosureContent"
	# Dimensions already use the responsive viewport. Legacy touch helpers
	# would scale these gaps twice and differ from headless geometry checks.
	enclosure_stack.add_theme_constant_override("separation", 0)
	enclosure.add_child(enclosure_stack)
	choices_scroll.reparent(enclosure_stack)
	choices_scroll.resized.connect(_layout_gallery_tiles)
	parent.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var footer_parent: Control = enclosure_stack
	var wardrobe := VBoxContainer.new()
	wardrobe.name = "WardrobeChoices"
	wardrobe.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wardrobe.size_flags_vertical = Control.SIZE_EXPAND_FILL
	wardrobe.add_theme_constant_override("separation", roundi(_profile.safe_rect.size.y * 0.005))
	parent.add_child(wardrobe)
	var tab_shelf := ExpeditionMenuStyle.panel(wardrobe)
	tab_shelf.name = "WardrobeCategoryShelf"
	tab_shelf.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	var tab_stack := VBoxContainer.new()
	tab_stack.add_theme_constant_override("separation", 0)
	tab_shelf.add_child(tab_stack)
	var tab_row := HBoxContainer.new()
	tab_row.add_theme_constant_override("separation", _gap(4))
	tab_stack.add_child(tab_row)
	var category_scroll := ScrollContainer.new()
	category_scroll.name = "WardrobeCategoryScroll"
	category_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	category_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	category_scroll.custom_minimum_size.y = 0.0
	category_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	TouchScroll.attach(category_scroll)
	tab_row.add_child(category_scroll)
	var tabs := HBoxContainer.new()
	tabs.name = "WardrobeCategories"
	tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tabs.add_theme_constant_override("separation", 0)
	category_scroll.add_child(tabs)
	for category: String in ["body", "hat", "goggles", "scarf", "trail"]:
		var tab := Button.new()
		tab.name = "Category_%s" % category
		tab.custom_minimum_size.x = _profile.safe_rect.size.x * (0.17 if portrait else 0.075)
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab.toggle_mode = true
		tab.add_theme_font_override("font", UITheme.bold_font())
		UITheme.hook_sounds(tab)
		tab.pressed.connect(_select_category.bind(category))
		tabs.add_child(tab)
		var tab_content := VBoxContainer.new()
		tab_content.set_anchors_preset(Control.PRESET_FULL_RECT)
		var tab_inset := _profile.safe_rect.size.y * 0.004
		tab_content.offset_top = tab_inset
		tab_content.offset_bottom = -tab_inset
		tab_content.alignment = BoxContainer.ALIGNMENT_CENTER
		tab_content.add_theme_constant_override("separation", 3)
		tab_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tab.add_child(tab_content)
		var category_icon := TextureRect.new()
		category_icon.name = "CategoryIcon"
		category_icon.texture = _category_icon(category)
		category_icon.custom_minimum_size.y = _profile.safe_rect.size.y * (0.028 if portrait else 0.040)
		category_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		category_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		category_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tab_content.add_child(category_icon)
		var category_label := ExpeditionMenuStyle.label(String(
			"Penguin" if category == "body" and portrait else CosmeticsDB.CATEGORY_NAMES[category]).to_upper(), roundi(_profile.safe_rect.size.y * (0.015 if portrait else 0.023)), ExpeditionMenuStyle.INK)
		category_label.name = "CategoryLabel"
		category_label.autowrap_mode = TextServer.AUTOWRAP_OFF
		category_label.add_theme_font_override("font", ExpeditionMenuStyle.display_font())
		category_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		category_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tab_content.add_child(category_label)
		# Button does not derive a minimum from its manually anchored children.
		# Reserve their full icon/label stack and both insets inside the shelf.
		tab.custom_minimum_size.y = tab_content.get_combined_minimum_size().y + tab_inset * 2.0
		_tab_buttons[category] = tab
		if category != "trail":
			var divider_host := Control.new()
			divider_host.custom_minimum_size.x = 1.0
			divider_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
			tabs.add_child(divider_host)
			var divider := ColorRect.new()
			divider.name = "CategoryDivider"
			divider.color = Color("ded5c5")
			divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
			divider.anchor_top = 0.12
			divider.anchor_bottom = 0.88
			divider.offset_right = 1.0
			divider_host.add_child(divider)
	# The reference shelf has a quiet warm edge below every category, including
	# the selected one. Keep it inside the ivory face and out of the card budget.
	var divider_inset := MarginContainer.new()
	divider_inset.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side: String in ["left", "right"]:
		divider_inset.add_theme_constant_override("margin_%s" % side, roundi(_profile.safe_rect.size.x * 0.012))
	divider_inset.add_theme_constant_override("margin_top", roundi(_profile.safe_rect.size.y * (0.007 if portrait else 0.009)))
	tab_stack.add_child(divider_inset)
	var shelf_divider := ColorRect.new()
	shelf_divider.name = "WardrobeCategoryUnderline"
	shelf_divider.color = Color("ded5c5")
	shelf_divider.custom_minimum_size.y = 2.0
	shelf_divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
	divider_inset.add_child(shelf_divider)
	var gallery := HBoxContainer.new()
	gallery.name = "WardrobeCarousel"
	gallery.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gallery.add_theme_constant_override("separation", 5)
	wardrobe.add_child(gallery)
	var arrow_extent := 44.0 * _profile.viewport_size.x / maxf(1.0, float(get_window().size.x)) if portrait else _profile.viewport_size.x * 34.0 / 1280.0
	for direction: int in [-1, 1]:
		if direction == 1:
			_gallery_scroll = ScrollContainer.new()
			_gallery_scroll.name = "WardrobeGalleryScroll"
			_gallery_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
			_gallery_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
			_gallery_scroll.follow_focus = true
			_gallery_scroll.scroll_started.connect(func() -> void:
				# A pending keyboard/selection reveal must not undo a finger swipe.
				_gallery_reveal_revision += 1)
			_gallery_scroll.resized.connect(_layout_gallery_tiles)
			_gallery_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_gallery_scroll.custom_minimum_size.y = 0.0
			_gallery_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
			TouchScroll.attach(_gallery_scroll)
			gallery.add_child(_gallery_scroll)
			_gallery_inset = MarginContainer.new()
			_gallery_inset.name = "WardrobeSelectionHaloSpace"
			_gallery_inset.size_flags_vertical = Control.SIZE_EXPAND_FILL
			for side: String in ["left", "right", "top", "bottom"]:
				_gallery_inset.add_theme_constant_override("margin_%s" % side, 10)
			_gallery_scroll.add_child(_gallery_inset)
			_item_grid = GridContainer.new()
			_item_grid.name = "WardrobeItems"
			_item_grid.columns = 99
			_item_grid.add_theme_constant_override("h_separation", 8)
			_gallery_inset.add_child(_item_grid)
		var arrow := ExpeditionMenuStyle.back_button(arrow_extent)
		arrow.name = "PreviousPenguins" if direction < 0 else "NextPenguins"
		arrow.accessibility_name = "Previous wardrobe choices" if direction < 0 else "Next wardrobe choices"
		arrow.custom_minimum_size = Vector2.ONE * arrow_extent
		for state: String in ["normal", "hover", "pressed", "hover_pressed"]:
			arrow.add_theme_stylebox_override(state, StyleBoxEmpty.new())
		arrow.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		arrow.icon = null
		var arrow_art := TextureRect.new()
		arrow_art.name = "PaintedGalleryArrow"
		arrow_art.texture = ExpeditionMenuStyle.wardrobe_sprite("back")
		arrow_art.flip_h = direction > 0
		arrow_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		arrow_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		arrow_art.set_anchors_preset(Control.PRESET_FULL_RECT)
		var arrow_inset := arrow_extent * (0.16 if portrait else -0.14)
		arrow_art.offset_left = arrow_inset
		arrow_art.offset_right = -arrow_inset
		arrow_art.offset_top = arrow_inset
		arrow_art.offset_bottom = -arrow_inset
		arrow_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		arrow.add_child(arrow_art)
		arrow.pressed.connect(_page_gallery.bind(direction))
		if portrait:
			# Full touch target, smaller layout gutter: three reference-sized cards
			# should not lose their width to two oversized arrow columns.
			var arrow_host := Control.new()
			arrow_host.name = "GalleryArrowGutter"
			arrow_host.custom_minimum_size = Vector2(_profile.viewport_size.x * 30.0 / 430.0, arrow_extent)
			arrow_host.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			gallery.add_child(arrow_host)
			arrow_host.add_child(arrow)
			arrow.set_anchors_preset(Control.PRESET_CENTER)
			var inward := -float(direction) * (arrow_extent - arrow_host.custom_minimum_size.x) / 2.0
			arrow.offset_left = -arrow_extent / 2.0 + inward
			arrow.offset_right = arrow_extent / 2.0 + inward
			arrow.offset_top = -arrow_extent / 2.0
			arrow.offset_bottom = arrow_extent / 2.0
		else:
			gallery.add_child(arrow)
	_gallery_dots = HBoxContainer.new()
	_gallery_dots.name = "WardrobePages"
	_gallery_dots.alignment = BoxContainer.ALIGNMENT_CENTER
	_gallery_dots.add_theme_constant_override("separation", 8)
	wardrobe.add_child(_gallery_dots)
	_build_try_on_footer(wardrobe, portrait)
	# Both remain outside the choices scroller, but desktop keeps them inside
	# the same snowy enclosure instead of floating two detached rows below it.
	_gallery_dots.reparent(footer_parent)
	var footer := wardrobe.get_node("TryOnFooterInset")
	footer.reparent(footer_parent)
	_gallery_scroll.get_h_scroll_bar().value_changed.connect(func(_value: float) -> void:
		_update_gallery_dots())


func _build_try_on_footer(parent: Control, portrait: bool) -> void:
	var inset := MarginContainer.new()
	inset.name = "TryOnFooterInset"
	for side: String in ["left", "right"]:
		inset.add_theme_constant_override("margin_%s" % side,
			roundi(_profile.safe_rect.size.x * 0.004))
	parent.add_child(inset)
	var plate := PanelContainer.new()
	plate.name = "TryOnFooter"
	plate.custom_minimum_size.y = _profile.safe_rect.size.y * (0.058 if portrait else 0.075)
	plate.add_theme_stylebox_override("panel", ExpeditionMenuStyle.material_box(false,
		_profile.safe_rect.size.x * (0.025 if portrait else 0.018), _profile.safe_rect.size.y * (0.009 if portrait else 0.012)))
	inset.add_child(plate)
	var content := VBoxContainer.new()
	content.name = "TryOnFooterContent"
	content.add_theme_constant_override("separation", 3)
	content.alignment = BoxContainer.ALIGNMENT_CENTER
	plate.add_child(content)
	var row := HBoxContainer.new()
	row.name = "TemporaryTryOnStatus"
	row.add_theme_constant_override("separation", roundi(_profile.safe_rect.size.x * (0.018 if portrait else 0.010)))
	content.add_child(row)
	var reset_width := _profile.safe_rect.size.x * (0.15 if portrait else 0.065)
	if not portrait:
		var balance_space := Control.new()
		balance_space.name = "TryOnCenteringSpace"
		balance_space.custom_minimum_size.x = reset_width
		balance_space.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(balance_space)
	var status_group := HBoxContainer.new()
	status_group.name = "CenteredTryOnStatus"
	status_group.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_group.alignment = BoxContainer.ALIGNMENT_CENTER
	status_group.add_theme_constant_override("separation", roundi(_profile.safe_rect.size.x * (0.012 if portrait else 0.008)))
	row.add_child(status_group)
	var hanger := TextureRect.new()
	hanger.name = "TryOnHanger"
	hanger.texture = _cached_icon(TRY_ON_ICON_SVG)
	hanger.custom_minimum_size = Vector2.ONE * _profile.safe_rect.size.y * (0.036 if portrait else 0.050)
	hanger.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	hanger.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	hanger.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hanger.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	status_group.add_child(hanger)
	var status_text := VBoxContainer.new()
	status_text.name = "TryingOnText"
	status_text.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	status_text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	status_text.add_theme_constant_override("separation", 4)
	status_group.add_child(status_text)
	var heading_size := maxi(42, roundi(_profile.safe_rect.size.y * 0.025)) if portrait else roundi(_profile.safe_rect.size.y * 0.032)
	_try_on_note = ExpeditionMenuStyle.label("", heading_size)
	_try_on_note.name = "TryingOnHeading"
	_try_on_note.add_theme_font_override("font", ExpeditionMenuStyle.display_font())
	_try_on_note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_try_on_note.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_try_on_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_try_on_note.autowrap_mode = TextServer.AUTOWRAP_OFF
	status_text.add_child(_try_on_note)
	_reset_try_on_button = ExpeditionMenuStyle.button("RESET", false,
		maxi(36, roundi(_profile.safe_rect.size.y * 0.021)) if portrait else roundi(_profile.safe_rect.size.y * 0.025), 0.0)
	_reset_try_on_button.name = "ResetTryOn"
	# The old expanding Reset button took half the strip and squeezed both
	# status lines into tiny type. Keep one compact trailing action instead.
	_reset_try_on_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	_reset_try_on_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_reset_try_on_button.custom_minimum_size = Vector2(
		reset_width,
		44.0 * _profile.viewport_size.y / maxf(1.0, float(get_window().size.y)) if portrait else 32.0 * _profile.viewport_size.x / 1280.0)
	_reset_try_on_button.tooltip_text = "Return preview to your equipped outfit. No purchases or equipment changes."
	for state: String in ["normal", "hover", "pressed", "disabled"]:
		_reset_try_on_button.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	_reset_try_on_button.add_theme_color_override("font_disabled_color", ExpeditionMenuStyle.INK_MUTED)
	_reset_try_on_button.pressed.connect(_reset_try_on)
	row.add_child(_reset_try_on_button)
	_try_on_instruction = ExpeditionMenuStyle.label("", maxi(36, roundi(_profile.safe_rect.size.y * 0.020)) if portrait else roundi(_profile.safe_rect.size.y * 0.024), ExpeditionMenuStyle.INK_MUTED)
	_try_on_instruction.name = "TryingOnInstruction"
	_try_on_instruction.hide()
	_try_on_instruction.add_theme_font_override("font", ExpeditionMenuStyle.display_font())
	_try_on_instruction.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_try_on_instruction.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_text.add_child(_try_on_instruction)


func _layout_gallery_tiles() -> void:
	if _gallery_scroll == null or _item_grid == null or _gallery_inset == null:
		return
	var pad := ceili(_gallery_scroll.size.x / 3.0 * 0.055)
	var tile_width := maxf(1.0, (_gallery_scroll.size.x - float(pad * 2 + 8 * 2)) / 3.0)
	var vertical_pad := ceili(tile_width * 0.045) + 1
	for side: String in ["left", "right"]:
		_gallery_inset.add_theme_constant_override("margin_%s" % side, pad)
	for side: String in ["top", "bottom"]:
		_gallery_inset.add_theme_constant_override("margin_%s" % side, vertical_pad)
	var choices := find_child("WardrobeChoices", true, false) as VBoxContainer
	var choices_scroll := find_child("ExpeditionContentScroll", true, false) as ScrollContainer
	var shelf := find_child("WardrobeCategoryShelf", true, false) as Control
	var available := choices_scroll.size.y - shelf.size.y - choices.get_theme_constant("separation") - vertical_pad * 2
	var preferred := _profile.safe_rect.size.y * (0.165 if _profile.is_portrait() else 0.275)
	# A proportional minimum can exceed the short portrait's remaining space,
	# pushing the carousel over its fixed pagination. Use the actual budget;
	# _fit_item_contents still preserves readable labels, badges and art floors.
	var card_height := maxf(1.0, minf(available, preferred))
	if not _profile.is_portrait():
		card_height = clampf(available, _profile.safe_rect.size.y * 0.20, preferred)
	for tile: Control in _item_grid.get_children():
		tile.custom_minimum_size.x = tile_width
		tile.size_flags_vertical = Control.SIZE_EXPAND_FILL
		tile.set_meta("reference_card_height", card_height)
		_fit_item_contents(tile)


func _fit_item_contents(tile: Control) -> void:
	if not is_instance_valid(tile) or tile.size.x <= 0.0 or tile.size.y <= 0.0:
		return
	var stack := tile.get_node_or_null("ItemContent") as VBoxContainer
	if stack == null:
		return
	# A freshly built wrapped Label has not received its final column width.
	# Its cached minimum can temporarily be one character per line. Measuring
	# that VBox height and feeding it back into the card minimum permanently
	# inflated first-open cards, until a category rebuild happened to reset it.
	# Derive height from the assigned column width and real text instead.
	var width := tile.custom_minimum_size.x
	var short_side := minf(width, float(tile.get_meta("reference_card_height")))
	var inset := ceilf(short_side * 0.064)
	stack.offset_left = inset
	stack.offset_right = -inset
	stack.offset_top = inset
	stack.offset_bottom = -inset
	var card := tile.get_theme_stylebox("normal") as StyleBoxFlat
	card.set_corner_radius_all(roundi(short_side * (0.18 if _profile.is_portrait() else 0.13)))
	var portrait := tile.find_child("ItemPortrait", true, false) as TextureRect
	var reference_height := float(tile.get_meta("reference_card_height"))
	if portrait != null:
		portrait.custom_minimum_size.y = reference_height * 0.50
	var content_height := 0.0
	var visible_children := 0
	for child: Control in stack.get_children():
		if not child.visible:
			continue
		visible_children += 1
		if child is Label:
			content_height += maxf(child.custom_minimum_size.y,
				_item_name_height(child as Label, width - inset * 2.0))
		else:
			content_height += child.get_combined_minimum_size().y
	content_height += maxf(0.0, visible_children - 1) * stack.get_theme_constant("separation")
	# Reserve real wrapped names and badge height inside the card budget.
	# A long name borrows portrait space rather than pushing the whole gallery
	# below the first-view viewport. Keep labels and ownership actions full size.
	if portrait != null:
		var overflow := maxf(0.0, content_height + inset * 2.0 - reference_height)
		var old_height := portrait.custom_minimum_size.y
		var art_floor := ceilf(40.0 * _profile.viewport_size.x / (430.0 if _profile.is_portrait() else 1280.0))
		portrait.custom_minimum_size.y = maxf(art_floor, old_height - overflow)
		content_height -= old_height - portrait.custom_minimum_size.y
	tile.custom_minimum_size.y = maxf(reference_height, content_height + inset * 2.0)


static func _item_name_height(label: Label, width: float) -> float:
	if label.text.is_empty():
		return 0.0
	var font: Font = label.get_theme_font("font")
	var points: int = label.get_theme_font_size("font_size")
	# Match whole-word card wrapping. Width checks preserve species names
	# without splitting the final letter onto its own line.
	var measured: Vector2 = font.get_multiline_string_size(label.text,
		HORIZONTAL_ALIGNMENT_LEFT, maxf(floorf(width), 1.0), points, -1,
		TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND)
	var line_height: float = maxf(font.get_height(points), 1.0)
	var lines: float = maxf(ceilf(measured.y / line_height), 1.0)
	return ceilf(measured.y + (lines - 1.0) * label.get_theme_constant("line_spacing") + 2.0)


func _update_portrait_mask(icon_id: int, tile_id: int, portrait: bool) -> void:
	# A category/orientation rebuild may retire a card before deferred layout.
	# IDs avoid capturing freed Nodes in a lambda even before its body runs.
	var icon := instance_from_id(icon_id) as TextureRect
	var tile := instance_from_id(tile_id) as Control
	if icon == null or tile == null or icon.is_queued_for_deletion() or tile.is_queued_for_deletion():
		return
	var stack := icon.get_parent() as Control
	var mask := icon.material as ShaderMaterial
	if stack == null or mask == null:
		return
	mask.set_shader_parameter("card_size", icon.size)
	mask.set_shader_parameter("corner_radius", maxf(1.0, minf(tile.size.x, tile.size.y) * (0.18 if portrait else 0.13) - stack.offset_left))


func _page_gallery(direction: int) -> void:
	_gallery_reveal_revision += 1
	# Preserve the existing arrow step even after a partial touch swipe.
	_scroll_gallery_to(_gallery_scroll.scroll_horizontal + roundi(_gallery_scroll.size.x) * direction)


func _set_gallery_page(page: int) -> void:
	var pages := maxi(1, ceili(float(_item_grid.get_child_count()) / 3.0))
	_scroll_gallery_to(roundi(_gallery_scroll.size.x) * clampi(page, 0, pages - 1))


func _scroll_gallery_to(offset: int) -> void:
	_gallery_scroll.scroll_horizontal = offset


func _update_gallery_dots() -> void:
	if _gallery_dots == null or _gallery_scroll == null or _item_grid == null:
		return
	for child in _gallery_dots.get_children():
		child.queue_free()
	var pages := maxi(1, ceili(float(_item_grid.get_child_count()) / 3.0))
	# The last page may contain fewer than three cards, so its scroll anchor
	# is clamped before a full viewport step (four cards end at ~1/3 width).
	var bar := _gallery_scroll.get_h_scroll_bar()
	var end := maxf(0.0, bar.max_value - bar.page)
	var page := 0
	var nearest := INF
	for index: int in pages:
		var anchor := minf(float(index) * _gallery_scroll.size.x, end)
		var distance := absf(float(_gallery_scroll.scroll_horizontal) - anchor)
		if distance < nearest:
			nearest = distance
			page = index
	for index: int in pages:
		var dot := Panel.new()
		dot.custom_minimum_size = Vector2.ONE * _profile.safe_rect.size.y * 0.012
		dot.add_theme_stylebox_override("panel", ExpeditionMenuStyle.surface(
			ExpeditionMenuStyle.CORAL if index == page else Color("91a9c4"), 20, false))
		_gallery_dots.add_child(dot)


func _make_card(parent: Control, pad: float = 16.0) -> PanelContainer:
	var panel := ExpeditionMenuStyle.panel(parent,
		Color(ExpeditionMenuStyle.IVORY, 0.97))
	var style := panel.get_theme_stylebox("panel")
	style.content_margin_left = _u(pad)
	style.content_margin_right = _u(pad)
	style.content_margin_top = _u(pad * 0.8)
	style.content_margin_bottom = _u(pad * 0.8)
	return panel


func _select_category(category: String) -> void:
	_current_category = category
	for key: String in _tab_buttons.keys():
		(_tab_buttons[key] as Button).set_pressed_no_signal(key == category)
	_rebuild_items()
	_select_item(String(_try_on_loadout.get(category, Progression.get_equipped(category))))
	if _gallery_scroll != null:
		_gallery_scroll.scroll_horizontal = 0
		_update_gallery_dots.call_deferred()
		_layout_gallery_tiles.call_deferred()
	for key: String in _tab_buttons.keys():
		var tab := _tab_buttons[key] as Button
		_style_category_tab(tab, key == category)


func _style_category_tab(tab: Button, selected: bool) -> void:
	var portrait := _profile != null and _profile.is_portrait()
	var size := maxi(_f(18), 15 if portrait else 18)
	var height := _profile.safe_rect.size.y * (0.050 if portrait else 0.084)
	if portrait:
		# Preserve a 44 px target even on the narrowest supported phone.
		height = maxf(height, 44.0 * _profile.viewport_size.x / 360.0)
	tab.custom_minimum_size.y = maxf(height, tab.custom_minimum_size.y)
	tab.add_theme_font_size_override("font_size", size)
	for state: String in ["normal", "pressed", "hover_pressed", "hover"]:
		tab.add_theme_stylebox_override(state, _category_selected_surface(String(tab.name).trim_prefix("Category_"))
			if selected else StyleBoxEmpty.new())
	var ink := Color.WHITE if selected else ExpeditionMenuStyle.INK
	var category_label := tab.find_child("CategoryLabel", true, false) as Label
	if category_label != null:
		category_label.add_theme_color_override("font_color", ink)
	for state: String in ["font_color", "font_pressed_color",
			"font_hover_color", "font_hover_pressed_color"]:
		tab.add_theme_color_override(state, ink)
	tab.add_theme_stylebox_override("focus", StyleBoxEmpty.new() if UITheme.is_touch()
		else _category_focus())


func _category_selected_surface(category: String) -> StyleBox:
	var surface := CATEGORY_SURFACE.new()
	surface.category = category
	surface.portrait = _profile != null and _profile.is_portrait()
	return surface


func _category_focus() -> StyleBoxFlat:
	var focus := StyleBoxFlat.new()
	focus.draw_center = false
	focus.border_color = ExpeditionMenuStyle.GOLD
	focus.set_border_width_all(3)
	focus.set_corner_radius_all(24)
	return focus


func _refresh_loadout() -> void:
	Target.sanitize()
	super._refresh_loadout()
	_refresh_target_choice()
	if _loadout_box != null:
		_recolor_labels(_loadout_box)


func _make_item_tile(id: String) -> Button:
	var none := id.is_empty()
	var info := CosmeticsDB.get_item(id) if not none else {}
	var owned := none or Progression.is_cosmetic_unlocked(id)
	var is_milestone := not none and String(info.get("unlock_source", "")) == "streak_milestone"
	var equipped := Progression.get_equipped(_current_category) == id
	var portrait := _profile.is_portrait()
	var tile_width := _profile.safe_rect.size.x * (0.243 if portrait else 0.122)
	# Reserve the lower painted gutter from thumbnail height, preserving
	# readable item labels/badges and the fixed enclosure/footer sizes.
	var tile_height := _profile.safe_rect.size.y * (0.165 if portrait else 0.275)
	var tile := ExpeditionMenuStyle.button("", false, _f(18), tile_height)
	tile.custom_minimum_size.x = tile_width
	var card := StyleBoxFlat.new()
	card.bg_color = Color("fffaf0")
	card.set_corner_radius_all(roundi(tile_width * (0.18 if portrait else 0.13)))
	card.anti_aliasing = true
	for state: String in ["normal", "hover", "pressed", "hover_pressed"]:
		tile.add_theme_stylebox_override(state, card)
	tile.set_meta("cosmetic_id", id)
	tile.set_meta("reference_card_height", tile_height)
	tile.tooltip_text = "Preview no accessory" if none else "Preview %s" % String(info.get("name", id))
	tile.accessibility_name = tile.tooltip_text
	# Every card owns one reusable selection rim. Updating selection never
	# rebuilds the entire grid or accidentally highlights the None entry gold.
	var rim := Panel.new()
	rim.name = "EquippedRim"
	rim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rim.set_anchors_preset(Control.PRESET_FULL_RECT)
	var line := SELECTION_SURFACE.new()
	line.portrait = portrait
	line.selected = id == _selected_id
	rim.add_theme_stylebox_override("panel", line)
	# Added after content below, so its white/coral bands stay above the image.
	tile.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	var stack := VBoxContainer.new()
	stack.name = "ItemContent"
	stack.set_anchors_preset(Control.PRESET_FULL_RECT)
	stack.offset_left = _u(5.0)
	stack.offset_right = -_u(5.0)
	stack.offset_top = _v(6.0)
	stack.offset_bottom = -_v(6.0)
	stack.add_theme_constant_override("separation", 3 if portrait else 6)
	stack.alignment = BoxContainer.ALIGNMENT_BEGIN
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile.add_child(stack)
	var icon := TextureRect.new()
	icon.name = "ItemPortrait"
	icon.texture = _category_icon("none") if none else (
		_portrait_texture(id) if PORTRAIT_BY_BODY.has(id) \
		else ExpeditionMenuStyle.wardrobe_sprite(id))
	if String(info.get("category", "")) == "trail":
		# The card, animated preview and equipped trail share one authored design.
		icon.texture = TrailEffect._particle_texture(id)
	if icon.texture == null:
		icon.texture = _cached_icon(_swatch_svg(id))
	icon.custom_minimum_size = Vector2(0.0, tile_height * 0.50)
	icon.size_flags_vertical = Control.SIZE_EXPAND_FILL
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_SCALE if PORTRAIT_BY_BODY.has(id) else TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.clip_contents = true
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(icon)
	if PORTRAIT_BY_BODY.has(id):
		var mask := ShaderMaterial.new()
		mask.shader = PORTRAIT_MASK
		mask.set_shader_parameter("source_size", icon.texture.get_size())
		icon.material = mask
		var update_mask := _update_portrait_mask.bind(icon.get_instance_id(), tile.get_instance_id(), portrait)
		icon.resized.connect(update_mask)
		update_mask.call_deferred()
	var sky := Panel.new()
	sky.set_anchors_preset(Control.PRESET_FULL_RECT)
	sky.show_behind_parent = true
	sky.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sky_style := StyleBoxFlat.new()
	sky_style.bg_color = Color("c5e3f8")
	sky_style.set_corner_radius_all(18)
	sky.add_theme_stylebox_override("panel", sky_style)
	if not PORTRAIT_BY_BODY.has(id):
		icon.add_child(sky)
	else:
		sky.free()
	var name := ExpeditionMenuStyle.label("NONE" if none else String(info.get(
		"name", id)).to_upper(), roundi(_profile.safe_rect.size.y * 0.030), ExpeditionMenuStyle.INK)
	name.name = "ItemName"
	# Card copy is a short label; full catalog name remains in the hero detail.
	if portrait:
		if id == "hat_crown": name.text = "CROWN"
		elif id == "hat_headset": name.text = "HEADSET"
		elif String(info.get("category", "")) == "trail": name.text = name.text.trim_suffix(" TRAIL")
	name.autowrap_mode = TextServer.AUTOWRAP_WORD
	name.clip_text = false
	name.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	name.visible = true
	if portrait:
		name.add_theme_font_size_override("font_size", roundi(_profile.viewport_size.x * 12.0 / 360.0))
	name.add_theme_font_override("font", ExpeditionMenuStyle.display_font())
	name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	# The measured-width fitter reserves real wrapped lines. Do not reserve a
	# blank second line for short names: the reference spends it on the badge.
	name.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(name)
	var state := "EQUIPPED" if equipped else (
		"OWNED" if owned else (
			"DAY %d" % int(info.get("streak_days", 0)) if is_milestone else ExpeditionMenuStyle.grouped_amount(int(info.get("cost", 0)))))
	var badge := PanelContainer.new()
	badge.name = "ItemStatusBadge"
	badge.visible = true
	badge.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	badge.custom_minimum_size.y = _profile.safe_rect.size.y * (0.028 if portrait else 0.052)
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.add_theme_stylebox_override("panel", _item_status_face(owned))
	stack.add_child(badge)
	var status_row := HBoxContainer.new()
	status_row.alignment = BoxContainer.ALIGNMENT_CENTER
	status_row.add_theme_constant_override("separation", 2 if portrait else 6)
	status_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.add_child(status_row)
	if owned:
		var check := TextureRect.new()
		check.name = "ItemOwnedCheck"
		check.texture = _cached_icon(OWNED_CHECK_SVG)
		check.custom_minimum_size = Vector2.ONE * _profile.safe_rect.size.y * (0.012 if portrait else 0.028)
		check.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		check.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		check.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		check.mouse_filter = Control.MOUSE_FILTER_IGNORE
		status_row.add_child(check)
	elif not is_milestone:
		var fish := TextureRect.new()
		fish.name = "ItemPriceFish"
		fish.texture = _price_fish()
		fish.custom_minimum_size = Vector2(0.025, 0.015) * _profile.safe_rect.size.y if portrait else Vector2(0.047, 0.028) * _profile.safe_rect.size.y
		fish.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		fish.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		fish.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		fish.mouse_filter = Control.MOUSE_FILTER_IGNORE
		status_row.add_child(fish)
	var caption := ExpeditionMenuStyle.label(state, roundi(_profile.safe_rect.size.y * (0.031 if state == "OWNED" else 0.0265)),
		Color.WHITE)
	caption.name = "ItemPriceOrState"
	if portrait:
		caption.add_theme_font_size_override("font_size", roundi(_profile.viewport_size.x * 10.0 / 360.0))
	caption.add_theme_color_override("font_outline_color", Color("075026") if owned else Color("125079"))
	caption.add_theme_constant_override("outline_size", 2)
	caption.add_theme_color_override("font_shadow_color", Color("075026") if owned else Color("125079"))
	caption.add_theme_constant_override("shadow_offset_y", 2)
	caption.autowrap_mode = TextServer.AUTOWRAP_OFF
	caption.add_theme_font_override("font", ExpeditionMenuStyle.display_font())
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status_row.add_child(caption)
	# _fit_item_contents measures after column width is assigned. Do not latch
	# the unsorted wrapped-label minimum into this first-frame card.
	tile.add_child(rim)
	tile.resized.connect(_fit_item_contents.bind(tile))
	# Pointer movement must not rebuild the rig or silently change the try-on.
	# Click/tap selects; keyboard focus remains a useful accessible preview.
	tile.focus_entered.connect(func() -> void:
		# Touch focus arrives on finger-down, before a swipe can be identified.
		# Select on the eventual tap release; keyboard focus still previews.
		if not GameConfig.has_touchscreen():
			_select_item(id))
	tile.pressed.connect(func() -> void: _select_item(id))
	return tile


func _item_status_face(owned: bool) -> StyleBox:
	# Reuse the authored rounded material so ownership has the reference's
	# highlight, texture and lower bevel instead of a flat CSS-like pill.
	return ExpeditionMenuStyle.material_box(false, 6.0, 3.0,
		Color("30c860") if owned else Color("3cb1f3"))


func _update_item_status(tile: Button, selected_id: String) -> void:
	var id := String(tile.get_meta("cosmetic_id", ""))
	var owned := id.is_empty() or Progression.is_cosmetic_unlocked(id)
	if not owned:
		return # Locked items retain their exact fish price while being previewed.
	var caption := tile.find_child("ItemPriceOrState", true, false) as Label
	var badge := tile.find_child("ItemStatusBadge", true, false) as PanelContainer
	if caption == null or badge == null:
		return
	var equipped := Progression.get_equipped(_current_category) == id
	caption.text = "EQUIPPED" if equipped else ("TRYING ON" if id == selected_id else "OWNED")
	caption.add_theme_font_size_override("font_size", roundi(_profile.viewport_size.x * 10.0 / 360.0) if _profile.is_portrait() else roundi(_profile.safe_rect.size.y * (0.031 if caption.text == "OWNED" else 0.0265)))


func _rebuild_items() -> void:
	super._rebuild_items()
	# Equipping/buying rebuilds cards without switching category. Their column
	# width must use the already settled carousel, just like first navigation.
	_layout_gallery_tiles.call_deferred()


static func _price_fish() -> Texture2D:
	if _price_fish_texture == null:
		_price_fish_texture = AtlasTexture.new()
		_price_fish_texture.atlas = RunnerHUDArt.sprite("fish")
		var pixels := _price_fish_texture.atlas.get_image()
		if pixels.is_compressed(): pixels.decompress()
		_price_fish_texture.region = Rect2(pixels.get_used_rect())
		_price_fish_texture.filter_clip = true
	return _price_fish_texture


func _recolor_labels(node: Node) -> void:
	if node is Label:
		var label_node := node as Label
		label_node.add_theme_color_override("font_color", ExpeditionMenuStyle.INK)
		label_node.add_theme_color_override("font_outline_color", Color.TRANSPARENT)
		label_node.add_theme_constant_override("outline_size", 0)
	for child in node.get_children():
		_recolor_labels(child)


## Pinning is independent of the purchase/equip action and temporary try-on.
func _build_target_choice(parent: Control, portrait: bool) -> void:
	var card := ExpeditionMenuStyle.panel(parent)
	card.name = "SavingForCard"
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var unit := _profile.safe_rect.size.x / (800.0 if portrait else 1920.0)
	card.add_theme_stylebox_override("panel", preload("res://scripts/ui/menu_detail_style.gd").inset(
		20.0 * unit, 12.0 * unit, 18.0 * unit))
	var row := HBoxContainer.new()
	row.name = "SavingForChoice"
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 12)
	card.add_child(row)
	var support_size := roundi(_profile.safe_rect.size.y * (0.018 if portrait else 0.027))
	if portrait:
		support_size = maxi(support_size, ceili(_profile.viewport_size.x * 16.0 / 360.0))
	_saving_status = ExpeditionMenuStyle.label("", support_size)
	_saving_status.name = "SavingForStatus"
	_saving_status.add_theme_font_override("font", ExpeditionMenuStyle.display_font())
	preload("res://scripts/ui/menu_detail_style.gd").clean_label(_saving_status, ExpeditionMenuStyle.INK_MUTED)
	_saving_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_saving_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_saving_status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_saving_status)
	_saving_button = ExpeditionMenuStyle.button("SAVE FOR", false,
		support_size,
		maxf(44.0 * _profile.viewport_size.y / maxf(1.0, float(get_window().size.y)), _profile.safe_rect.size.y * 0.060) if portrait else _profile.safe_rect.size.y * 0.045)
	_saving_button.name = "SavingForAction"
	_saving_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	_saving_button.custom_minimum_size.x = _profile.safe_rect.size.x * (0.27 if portrait else 0.13)
	_saving_button.pressed.connect(_toggle_target)
	row.add_child(_saving_button)


func _refresh_target_choice() -> void:
	if _saving_button == null or _saving_status == null:
		return
	Target.sanitize()
	var selected := Target.model(_selected_id, Progression.get_fish(),
		Progression.unlocked_cosmetics(), Progression.equipped())
	var eligible := not selected.is_empty() and not Progression.is_cosmetic_unlocked(_selected_id)
	var current := Target.summary()
	var pinned: bool = not current.is_empty() and current["id"] == _selected_id
	_saving_button.visible = eligible
	_saving_button.text = "CLEAR GOAL" if pinned else "SAVE FOR"
	_saving_button.accessibility_name = ("Stop saving for " if pinned else "Save toward ") + String(selected.get("name", "this item"))
	_saving_button.tooltip_text = "Only saves a goal. No purchase or equipment change."
	if pinned:
		_saving_status.text = "SAVING FOR THIS\n" + Target.progress_copy(current).to_upper()
	elif eligible:
		_saving_status.text = "MAKE THIS YOUR NEXT GOAL"
	elif not current.is_empty():
		_saving_status.text = "SAVING FOR %s\n%s" % [String(current["name"]).to_upper(), Target.progress_copy(current).to_upper()]
	else:
		_saving_status.text = "CHOOSE YOUR NEXT REWARD"
	_saving_status.accessibility_name = _saving_status.text


func _toggle_target() -> void:
	var current := Target.summary()
	if not current.is_empty() and current["id"] == _selected_id:
		Target.clear()
	else:
		Target.select(_selected_id)
	_refresh_target_choice()
