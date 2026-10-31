extends Node
var checks := 0
var failures := 0
func _ready() -> void:
 var hud := RunnerHUD.new()
 add_child(hud)
 for width: float in [212.0, 218.0]:
  var label := Label.new()
  label.add_theme_font_override("font", ExpeditionMenuStyle.display_font())
  label.add_theme_font_size_override("font_size", 66)
  label.custom_minimum_size.x = width
  add_child(label)
  var stable := true
  var fits := true
  var exact := true
  var last_unit := "m"
  var transitions := 0
  for amount: int in range(0, 20001):
   hud._set_headline_value(label, amount, true)
   var unit := "km" if label.text.ends_with("km") else "m"
   if unit != last_unit: transitions += 1
   last_unit = unit
   stable = stable and unit == ("m" if amount < 1000 else "km")
   fits = fits and label.get_theme_font("font").get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 66).x <= width
   exact = exact and label.accessibility_description == RunnerHUD.group_digits(amount) + " m travelled"
  _check(stable and transitions == 1, "units switch once at1000m independent of digit width (%s)" % width)
  _check(fits, "all values0–20000 fit reference column (%s)" % width)
  _check(exact, "accessible values retain exact metres (%s)" % width)
  for amount: int in [999999, 1000000000]:
   hud._set_headline_value(label, amount, true)
   _check(label.text.ends_with("km") and label.get_theme_font("font").get_string_size(label.text,HORIZONTAL_ALIGNMENT_LEFT,-1,66).x <= width, "extreme values stay km and fit")
  label.free()
 hud.free()
 print("[runner_distance_units] %d/%d passed" % [checks-failures,checks])
 get_tree().quit(1 if failures else 0)
func _check(ok: bool, text: String) -> void:
 checks += 1
 if not ok:
  failures += 1
  push_error(text)
