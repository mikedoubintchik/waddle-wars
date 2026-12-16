@tool
extends EditorPlugin

var _export: EditorExportPlugin


func _enter_tree() -> void:
	_export = WaddlePlatformExport.new()
	add_export_plugin(_export)


func _exit_tree() -> void:
	remove_export_plugin(_export)
	_export = null


class WaddlePlatformExport extends EditorExportPlugin:
	func _get_name() -> String:
		return "WaddlePlatform"
	func _supports_platform(platform: EditorExportPlatform) -> bool:
		return platform is EditorExportPlatformAndroid
	func _get_android_libraries(_platform: EditorExportPlatform, debug: bool) -> PackedStringArray:
		var mode := "debug" if debug else "release"
		return PackedStringArray(["WaddlePlatform/bin/%s/WaddlePlatform-%s.aar" % [mode, mode]])
	func _get_android_dependencies(_platform: EditorExportPlatform, _debug: bool) -> PackedStringArray:
		return PackedStringArray(["com.google.android.play:review:2.0.2"])
