extends RefCounted
## Shared authored gesture art and snow-card treatment for control help and the
## optional in-run lesson. Native labels, keycaps and hit targets stay live.

const GESTURE_ATLAS: String = "res://assets/art/ui/guidance/gesture_atlas_v2.png"
# Alpha >= 16 bounds plus eight pixels of breathing room, measured from the
# authored 2172x724 PNG. Regions never borrow a neighboring gesture.
const GESTURE_REGIONS: Dictionary = {
	"both": Rect2(74, 193, 781, 459),
	"up": Rect2(921, 54, 425, 612),
	"down": Rect2(1585, 64, 502, 541),
}
# This scoped face preserves the shared painting but reports real layout
# margins. The base painted surface intentionally reports zero minimum size;
# teaching cards need PanelContainer to reserve both sides of their ivory inset.
class TeachingCard:
	extends "res://scripts/ui/painted_menu_surface.gd"

	func _get_minimum_size() -> Vector2:
		return Vector2(get_content_margin(SIDE_LEFT) + get_content_margin(SIDE_RIGHT),
			get_content_margin(SIDE_TOP) + get_content_margin(SIDE_BOTTOM))


static var _textures: Dictionary = {}


static func gesture_texture(direction: String) -> Texture2D:
	if not GESTURE_REGIONS.has(direction):
		return null
	if not _textures.has(direction):
		var texture := AtlasTexture.new()
		texture.atlas = load(GESTURE_ATLAS) as Texture2D
		texture.region = GESTURE_REGIONS[direction]
		texture.filter_clip = true
		_textures[direction] = texture
	return _textures[direction] as Texture2D


static func gesture(direction: String, extent: Vector2) -> TextureRect:
	var art := TextureRect.new()
	art.name = "GuidanceGesture_" + direction
	art.texture = gesture_texture(direction)
	art.custom_minimum_size = extent
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.accessibility_name = "Swipe " + ("left or right" if direction == "both" else direction)
	return art


static func card_face(pad_h: float, pad_top: float, pad_bottom: float = -1.0) -> StyleBox:
	var face := TeachingCard.new()
	face.texture = ExpeditionMenuStyle._material_texture("res://assets/art/ui/menu/ivory_card_v4.webp")
	face.region = Rect2(15, 32, 1420, 1025)
	face.capsule = false
	face.content_margin_left = pad_h
	face.content_margin_right = pad_h
	face.content_margin_top = pad_top
	face.content_margin_bottom = pad_top if pad_bottom < 0.0 else pad_bottom
	return face


static func safe_content_rect(card: PanelContainer) -> Rect2:
	var face := card.get_theme_stylebox("panel")
	var inset := Vector2(face.get_content_margin(SIDE_LEFT), face.get_content_margin(SIDE_TOP))
	return Rect2(inset, card.size - face.get_minimum_size())


static func text_height(label: Label, width: float) -> float:
	if label.text.is_empty():
		return 0.0
	var font := label.get_theme_font("font")
	var points := label.get_theme_font_size("font_size")
	var measured := font.get_multiline_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT,
		maxf(width, 1.0), points)
	var line_height := maxf(font.get_height(points), 1.0)
	var lines := maxf(ceilf(measured.y / line_height), 1.0)
	return ceilf(measured.y + (lines - 1.0) * label.get_theme_constant("line_spacing") + 2.0)


static func quiet_button_face() -> StyleBox:
	# Full button hitbox remains available; the visual is a quiet text action.
	return StyleBoxEmpty.new()


static func progress_face(fill: bool) -> StyleBoxFlat:
	var face := StyleBoxFlat.new()
	face.bg_color = Color("26c2d4") if fill else Color("c5d3de")
	face.border_color = Color("1499b0") if fill else Color("a2b7c8")
	face.set_border_width_all(1)
	face.set_corner_radius_all(8)
	return face
