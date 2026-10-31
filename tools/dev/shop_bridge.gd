extends Node
## Local copied export only: narrow scalar controls, no auth or network transport.

var _remaining := 0.0
var _open_shop_on_start := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var enabled := OS.has_feature("web") and CommerceClient.has_method("dev_command")
	set_process(enabled)
	if enabled:
		JavaScriptBridge.eval("window.__wwShopCommands = []", true)
		_open_shop_on_start = not bool(JavaScriptBridge.eval("Boolean(parent.__wwDevRestoreState && parent.__wwDevRestoreState.path)", true))


func _process(delta: float) -> void:
	_remaining -= delta
	if _remaining > 0.0:
		return
	_remaining = 0.25
	# The production main menu must finish its first draw and dismiss the HTML
	# boot cover before local controls or automatic Shop navigation can run.
	if JavaScriptBridge.eval("window.__wwBootReady === null ? 'ready' : 'waiting'", true) != "ready":
		return
	var raw: Variant = JavaScriptBridge.eval("JSON.stringify((window.__wwShopCommands || []).splice(0, 32))", true)
	if raw is String:
		var commands: Variant = JSON.parse_string(raw)
		if commands is Array:
			for command: Variant in commands:
				if command is Dictionary:
					if String(command.get("action", "")) == "navigate":
						_open_shop_on_start = false
					CommerceClient.call("dev_command", command)
	if _open_shop_on_start and not SceneRouter.is_busy():
		var current := get_tree().current_scene
		if current != null and current.scene_file_path.begins_with("res://scenes/menus/"):
			_open_shop_on_start = false
			CommerceClient.call("dev_command", {"action": "navigate", "page": "shop"})
	var state: Dictionary = CommerceClient.call("dev_state")
	JavaScriptBridge.eval("window.__wwShopState = " + JSON.stringify(state), true)
