@tool
extends EditorPlugin

var _export: EditorExportPlugin


func _enter_tree() -> void:
	_export = RevenueCatExport.new()
	add_export_plugin(_export)


func _exit_tree() -> void:
	remove_export_plugin(_export)
	_export = null


class RevenueCatExport extends EditorExportPlugin:
	func _get_name() -> String:
		return "WaddleRevenueCat"
	func _supports_platform(platform: EditorExportPlatform) -> bool:
		return platform is EditorExportPlatformAndroid
	func _get_android_libraries(_platform: EditorExportPlatform, debug: bool) -> PackedStringArray:
		var mode := "debug" if debug else "release"
		return PackedStringArray(["WaddleRevenueCat/bin/%s/WaddleRevenueCat-%s.aar" % [mode, mode]])
	func _get_android_dependencies(_platform: EditorExportPlatform, _debug: bool) -> PackedStringArray:
		return PackedStringArray(["com.revenuecat.purchases:purchases:10.27.1"])
