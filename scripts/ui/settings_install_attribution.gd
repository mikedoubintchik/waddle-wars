extends Node
## Owns one native measurement dialog at a time for the current menu.

const OFFER_SHOWN := "install_measurement_first_choice_v2"
const TITLE := "Share ad analytics?"

var _attribution: Node
var _dialog_number := 0


static func offer_once(menu: Control, attribution: Node) -> void:
	if attribution.get_consent() != "undecided" or SettingsManager.get_setting("online", OFFER_SHOWN) == true:
		return
	if _open(menu, attribution):
		SettingsManager.set_setting("online", OFFER_SHOWN, true)


static func show_choice(parent: Control, attribution: Node) -> void:
	_open(parent, attribution)


static func disclosure(ios: bool) -> String:
	var text := "If you share, Tenjin sees your device IDs and when you open the game, even if you didn’t click an ad."
	if not ios:
		text += " It also sees which link brought you to Google Play."
	return text + " We may tell OpenAI when a ChatGPT ad led to an install. You can play either way."


static func _open(parent: Control, attribution: Node) -> bool:
	if not attribution.is_available() or attribution.get_audience_eligibility() == "ineligible" or parent.has_node("InstallMeasurementChoice"):
		return false
	var choice := new()
	choice.name = "InstallMeasurementChoice"
	choice._attribution = attribution
	parent.add_child(choice)
	return choice._present_choice()


func _present_choice() -> bool:
	var ios: bool = _attribution.uses_ios_tracking_permission()
	var data := "device IDs and game opens" if ios else "device IDs, game opens and Google Play referrals"
	var message := "Our analytics partner uses %s to measure installs from ads." % data
	var accept := "Continue" if ios else "Share"
	if _attribution.get_audience_eligibility() != "eligible":
		accept = "I’m 18+ · " + accept
	return _present(TITLE, message, PackedStringArray(["Skip", accept]), _choose)


func _present(title: String, message: String, actions: PackedStringArray, respond: Callable) -> bool:
	_dialog_number += 1
	var callback := _on_response.bind(_dialog_number, respond)
	if _attribution.present_measurement_dialog(title, message, actions, callback):
		return true
	_close()
	return false


func _on_response(index: int, number: int, respond: Callable) -> void:
	if number != _dialog_number or not is_inside_tree() or is_queued_for_deletion():
		return
	_dialog_number += 1
	respond.call(index)


func _choose(index: int) -> void:
	match index:
		0:
			_attribution.set_consent(false)
		1:
			if not _attribution.enable_for_adult():
				_present("Sharing is off", "Your choice couldn’t be saved. You can try again in Account.", PackedStringArray(["OK"]), _acknowledge)
				return
	_close()


func _acknowledge(_index: int) -> void:
	_close()


func _close() -> void:
	_dialog_number += 1
	queue_free()
	if get_parent() != null:
		get_parent().remove_child(self)
