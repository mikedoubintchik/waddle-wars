class_name RunnerFeedback
extends RefCounted
## Run-local feedback only. Records, rewards and daily identity remain owned by
## the run/save domains. A target never rereads a changing save during the run.

var _best_distance := 0.0
var _crossed := false
var _mode: Dictionary = {}
var _marker: WeakRef


class DistanceMarker:
	extends Node3D

	func configure(best_distance: float, caption: String) -> void:
		name = "PersonalDistanceMarker"
		position.z = -best_distance
		# Roadside only: no collision, cross-lane ribbon or opaque central panel.
		var ink := StandardMaterial3D.new()
		ink.albedo_color = Color("29c2d6")
		ink.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		for side: float in [-1.0, 1.0]:
			var post := MeshInstance3D.new()
			var shape := CylinderMesh.new()
			shape.top_radius = 0.035
			shape.bottom_radius = 0.035
			shape.height = 1.5
			post.mesh = shape
			post.material_override = ink
			post.position = Vector3(side * (RunnerConfig.DECK_HALF_WIDTH + 0.35), 0.75, 0.0)
			add_child(post)
		var label := Label3D.new()
		label.name = "DistanceTargetLabel"
		label.text = caption
		label.font = ExpeditionMenuStyle.display_font()
		label.font_size = 48
		label.pixel_size = 0.006
		label.outline_size = 12
		label.modulate = Color("09213f")
		label.outline_modulate = Color("fff9ee")
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.position = Vector3(-RunnerConfig.DECK_HALF_WIDTH - 0.5, 1.75, 0.0)
		add_child(label)
		visible = false


func begin_run(previous_best_distance: float, run_mode: Dictionary = {}) -> void:
	_best_distance = maxf(previous_best_distance, 0.0) if is_finite(previous_best_distance) else 0.0
	_crossed = false
	_mode = run_mode.duplicate(true)
	if _marker != null and is_instance_valid(_marker.get_ref()):
		(_marker.get_ref() as Node3D).hide()
	_marker = null


func target_model() -> Dictionary:
	return {"visible": _best_distance > 0.0, "best_distance": _best_distance,
		"crossed": _crossed, "mode_id": String(_mode.get("id", "endless")),
		"target_distance": float(_mode.get("target_distance", 0.0)) if _daily() else 0.0,
		"label": "Daily distance best" if _daily() else "Distance best"}


func create_distance_marker() -> Node3D:
	if _best_distance <= 0.0:
		return null
	var marker := DistanceMarker.new()
	marker.configure(_best_distance, "%s %s m" % [
		"DAILY BEST" if _daily() else "BEST", metres(_best_distance)])
	_marker = weakref(marker)
	return marker


## Returns true exactly once, strictly beyond the frozen target. A fresh save
## has no invented record to beat. Marker has a bounded approach window.
func advance(distance: float) -> bool:
	if not is_finite(distance) or distance < 0.0:
		return false
	if _marker != null and is_instance_valid(_marker.get_ref()):
		(_marker.get_ref() as Node3D).visible = distance >= _best_distance - 70.0 \
			and distance <= _best_distance + 5.0
	if _crossed or _best_distance <= 0.0 or distance <= _best_distance:
		return false
	_crossed = true
	return true


func result(distance: float, cause: Dictionary, touch: bool,
		bindings: Dictionary = {}) -> Dictionary:
	var travelled := maxf(distance, 0.0) if is_finite(distance) else 0.0
	var delta := travelled - _best_distance
	var comparison := "First distance: %s m" % metres(travelled)
	var record := _best_distance > 0.0 and delta > 0.0
	if _best_distance > 0.0:
		var noun := "Daily distance best" if _daily() else "Distance best"
		var difference := "Matched your distance best"
		if delta > 0.0:
			difference = "%s farther" % _difference(delta)
		elif delta < 0.0:
			difference = "%s short of your best" % _difference(-delta)
		comparison = "%s: %s m · %s" % [noun, metres(_best_distance), difference]
	var failure := failure_model(cause, touch, bindings)
	return {"cause": failure, "distance_text": comparison,
		"distance": travelled, "best_distance": _best_distance,
		"distance_delta": delta if _best_distance > 0.0 else 0.0,
		"has_distance_target": _best_distance > 0.0, "is_distance_record": record,
		"mode_id": String(_mode.get("id", "endless"))}


static func current_bindings() -> Dictionary:
	var bindings := {}
	for action: String in ["steer_left", "steer_right", "jump", "slide"]:
		bindings[action] = SettingsManager.describe_action_binding(action, "key")
	return bindings


static func failure_model(cause: Dictionary, touch: bool,
		bindings: Dictionary = {}) -> Dictionary:
	var kind := String(cause.get("kind", "")) if bool(cause.get("known", false)) else ""
	var headline := "Run ended"
	var instruction := "No obstacle detail recorded."
	var action := ""
	match kind:
		"low":
			headline = "Hit a low barrier"
			action = "jump"
			instruction = "Swipe up to jump" if touch else "Press %s to jump" % _binding(bindings, "jump")
		"bar":
			headline = "Hit an overhead barrier"
			action = "slide"
			instruction = "Swipe down to slide" if touch else "Press %s to slide" % _binding(bindings, "slide")
		"block", "seal":
			headline = "Hit an ice boulder" if kind == "block" else "Hit a crossing seal"
			action = "lane"
			instruction = "Swipe left or right into a clear lane" if touch else \
				"Press %s or %s for a clear lane" % [_binding(bindings, "steer_left"), _binding(bindings, "steer_right")]
	return {"known": not action.is_empty(), "kind": kind if not action.is_empty() else "",
		"headline": headline, "instruction": instruction, "action": action,
		"input_kind": "touch" if touch else "keys"}


static func _binding(bindings: Dictionary, action: String) -> String:
	var name := String(bindings.get(action, "")).strip_edges()
	return name if not name.is_empty() else "your bound key"


static func metres(value: float) -> String:
	# One decimal prevents two fractional distances from looking like a tie.
	return str(int(value)) if is_equal_approx(value, roundf(value)) else "%.1f" % value


static func _difference(value: float) -> String:
	return "Less than 1 m" if value < 1.0 else "%s m" % metres(value)


func _daily() -> bool:
	return String(_mode.get("id", "endless")) == "daily"
