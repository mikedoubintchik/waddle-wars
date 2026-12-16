extends Node
## Draw the actual Account page with native-only controls available, without any store, auth or attribution call.
## Use an isolated test project. For persistent evidence, supply out=<approved batch destination>.

const Fixture := preload("res://tests/settings_account_reference_test.gd")

class AccountPage:
	extends "res://scripts/ui/settings_premium.gd"
	var service: Node
	func _mobile_attribution() -> Node: return service
	func _platform_review_url() -> String: return GameConfig.IOS_REVIEW_URL
	func _analytics_available() -> bool: return true

func _ready() -> void:
	var output := ""
	var port := 0
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("out="): output = arg.trim_prefix("out=")
		if arg.begins_with("preview_port="): port = arg.trim_prefix("preview_port=").to_int()
	if not output.is_empty() and OS.get_environment("WADDLE_BUILD_LEASE").is_empty():
		push_error("Persistent visual evidence requires a build batch.")
		get_tree().quit(2)
		return
	var preview := StreamPeerTCP.new()
	if output.is_empty():
		if port <= 0 or preview.connect_to_host("127.0.0.1", port) != OK:
			push_error("Expected a local preview receiver or a registered output directory.")
			get_tree().quit(2)
			return
		for frame in 120:
			preview.poll()
			if preview.get_status() == StreamPeerTCP.STATUS_CONNECTED: break
			await get_tree().process_frame
		if preview.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			get_tree().quit(2)
			return
	LeaderboardClient.force_available = true
	LeaderboardClient.set_process(false)
	for dims: Vector2i in [Vector2i(1280,720), Vector2i(360,780), Vector2i(430,932)]:
		var phone := dims.y > dims.x
		GameConfig.force_touch = phone
		LayoutProfile.forced_insets = Vector4(12, 45, 12, 29) if phone else Vector4.ZERO
		var viewport := SubViewport.new()
		viewport.size = dims
		viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		add_child(viewport)
		var page := AccountPage.new()
		var service := Fixture.AttributionFixture.new()
		page.add_child(service)
		page.service = service
		page._active = "online"
		page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		viewport.add_child(page)
		for opened in [false, true]:
			var toggle := page.find_child("SettingsPrivacyToggle", true, false) as Button
			if opened: toggle.button_pressed = true
			for frame in 6: await get_tree().process_frame
			await RenderingServer.frame_post_draw
			var picture := viewport.get_texture().get_image()
			if picture == null or picture.is_empty() or picture.get_size() != dims:
				push_error("Account scene did not draw at its requested size.")
				get_tree().quit(1)
				return
			var suffix := "privacy" if opened else "account"
			var name := "%dx%d-%s" % [dims.x, dims.y, suffix]
			if output.is_empty():
				var data := name + " " + Marshalls.raw_to_base64(picture.save_jpg_to_buffer(0.8)) + "\n"
				if preview.put_data(data.to_utf8_buffer()) != OK:
					get_tree().quit(1)
					return
			elif picture.save_png(output.path_join(name + ".png")) != OK:
				get_tree().quit(1)
				return
		viewport.free()
	GameConfig.force_touch = false
	LayoutProfile.forced_insets = Vector4.ONE * -1
	get_tree().quit()
