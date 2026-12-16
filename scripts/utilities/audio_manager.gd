extends Node
## Music crossfade, pooled SFX playback, bus volume control.

const SFX_POOL_SIZE: int = 14
const SFX_3D_POOL_SIZE: int = 10
const AUDIO_DIR: String = "res://assets/audio/"
const SESSION_QUIET_QUERY: String = "new URLSearchParams(window.location.search).get('sound') === 'off'"

var _music_a: AudioStreamPlayer
var _music_b: AudioStreamPlayer
var _music_active_a: bool = true
var _current_music: String = ""
var _sfx_pool: Array[AudioStreamPlayer] = []
var _sfx_3d_pool: Array[AudioStreamPlayer3D] = []
var _sfx_next: int = 0
var _sfx_3d_next: int = 0
var _library: Dictionary = {}
## Non-looping copies handed to the one-shot pools; see _one_shot_stream.
var _one_shot_cache: Dictionary = {}
var _missing_reported: Dictionary = {}
var _muted: bool = false
## URL opt-in for this page lifetime only; never changes saved audio settings.
var _session_quiet: bool = false
var _master_silent: bool = false
var _window_focused: bool = true
var _web_focus_bridge: JavaScriptObject = null
var _web_focus_callback: JavaScriptObject = null
var _fade_tween: Tween


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_session_quiet = _read_session_quiet()
	if _session_quiet:
		AudioServer.set_bus_mute(0, true)
	_music_a = AudioStreamPlayer.new()
	_music_b = AudioStreamPlayer.new()
	for player: AudioStreamPlayer in [_music_a, _music_b]:
		player.bus = &"Music"
		add_child(player)
	for i: int in SFX_POOL_SIZE:
		var sfx := AudioStreamPlayer.new()
		sfx.bus = &"SFX"
		add_child(sfx)
		_sfx_pool.append(sfx)
	for i: int in SFX_3D_POOL_SIZE:
		var sfx3d := AudioStreamPlayer3D.new()
		sfx3d.bus = &"SFX"
		sfx3d.max_distance = 60.0
		add_child(sfx3d)
		_sfx_3d_pool.append(sfx3d)
	_scan_library()
	_muted = bool(SettingsManager.get_setting("audio", "muted"))
	_master_silent = float(SettingsManager.get_setting("audio", "master_volume")) <= 0.001
	_install_web_focus_bridge()
	refresh_focus_mute()


func _read_session_quiet() -> bool:
	if not OS.has_feature("web") or GameConfig.is_headless():
		return false
	return JavaScriptBridge.eval(SESSION_QUIET_QUERY, true) == true


func _install_web_focus_bridge() -> void:
	if not OS.has_feature("web") or GameConfig.is_headless():
		return
	_web_focus_bridge = JavaScriptBridge.get_interface("__ww_audio_focus")
	if _web_focus_bridge == null:
		return  # Native focus notifications remain the fallback for custom shells.
	_web_focus_callback = JavaScriptBridge.create_callback(_on_browser_focus_changed)
	_web_focus_bridge.subscribe(_web_focus_callback)


func _on_browser_focus_changed(arguments: Array) -> void:
	if not arguments.is_empty():
		_set_window_focused(bool(arguments[0]))


func _set_window_focused(focused: bool) -> void:
	_window_focused = focused
	refresh_focus_mute()


func _exit_tree() -> void:
	if _web_focus_bridge != null and _web_focus_callback != null:
		_web_focus_bridge.unsubscribe(_web_focus_callback)
	_web_focus_callback = null
	_web_focus_bridge = null


func _scan_library() -> void:
	_library.clear()
	var dir := DirAccess.open(AUDIO_DIR)
	if dir == null:
		return
	dir.list_dir_begin()
	var file_name := dir.get_next()
	while file_name != "":
		if not dir.current_is_dir():
			var base := file_name.trim_suffix(".import")
			if base.ends_with(".wav") or base.ends_with(".ogg"):
				var key := base.get_basename()
				if not _library.has(key):
					_library[key] = AUDIO_DIR + base
		file_name = dir.get_next()
	dir.list_dir_end()


func has_sound(name_key: String) -> bool:
	return _library.has(name_key)


func _get_stream(name_key: String) -> AudioStream:
	if not _library.has(name_key):
		if not _missing_reported.has(name_key):
			_missing_reported[name_key] = true
		return null
	var value: Variant = _library[name_key]
	if value is String:
		var stream: AudioStream = load(value)
		_library[name_key] = stream
		return stream
	return value


## Decodes a stream and caches it without playing anything. load() is
## synchronous and the title theme costs ~214 ms on the web build, which landed
## squarely on the title's first frame; BootWarmup calls this during the splash
## instead. Safe to call for a key that is already loaded, or a missing one.
func preload_stream(name_key: String) -> void:
	_get_stream(name_key)


## Prepare the exact non-looping resource used by both one-shot pools, without
## starting playback or advancing either pool. Scene loaders can stage these
## calls so first gameplay use does not load or duplicate the stream.
func preload_sfx(name_key: String) -> void:
	_one_shot_stream(name_key)


func has_preloaded_sfx(name_key: String) -> bool:
	return _one_shot_cache.has(name_key)


## The cached stream for a key, or null. For callers that need their own
## player rather than the shared pools -- a continuous positional loop, for
## instance, which a one-shot pool cannot hold.
##
## This is the ONE shared resource for that key. A caller that intends to
## change playback properties (loop_mode above all) must duplicate() it first,
## or every other user of the sound inherits the change.
func get_stream(name_key: String) -> AudioStream:
	return _get_stream(name_key)


## A guaranteed non-looping copy of a sound, for the one-shot pools.
##
## play_music and any caller wanting a continuous loop set loop_mode on the
## shared resource, and a looping stream in a one-shot pool player never
## finishes: the player stays busy forever, the round-robin walks over it, and
## within a minute the pool is a chorus of sounds that will not stop. Rather
## than trusting every caller to duplicate first, the pools take their streams
## from here, where looping is impossible by construction. Cached per key, so
## the copy happens once and playback stays allocation-free.
func _one_shot_stream(name_key: String) -> AudioStream:
	if _one_shot_cache.has(name_key):
		return _one_shot_cache[name_key] as AudioStream
	var stream := _get_stream(name_key)
	if stream == null:
		return null
	var looping := false
	if stream is AudioStreamWAV:
		looping = (stream as AudioStreamWAV).loop_mode != AudioStreamWAV.LOOP_DISABLED
	elif stream is AudioStreamOggVorbis:
		looping = (stream as AudioStreamOggVorbis).loop
	if looping:
		stream = stream.duplicate() as AudioStream
		if stream is AudioStreamWAV:
			(stream as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_DISABLED
		elif stream is AudioStreamOggVorbis:
			(stream as AudioStreamOggVorbis).loop = false
	_one_shot_cache[name_key] = stream
	return stream


## --- Music ----------------------------------------------------------------

func play_music(name_key: String, fade_time: float = 1.2) -> void:
	if _current_music == name_key:
		return
	var stream := _get_stream(name_key)
	if stream == null:
		return
	if stream is AudioStreamWAV:
		var wav := stream as AudioStreamWAV
		if wav.loop_mode == AudioStreamWAV.LOOP_DISABLED:
			wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
			# Frame size depends on the actual format/channel layout — the old
			# /4 assumed 16-bit stereo and mis-looped mono or 8-bit sources.
			var bytes_per_sample := 2 if wav.format == AudioStreamWAV.FORMAT_16_BITS else 1
			var channels := 2 if wav.stereo else 1
			wav.loop_end = wav.data.size() / (bytes_per_sample * channels)
	elif stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	_current_music = name_key
	var incoming := _music_b if _music_active_a else _music_a
	var outgoing := _music_a if _music_active_a else _music_b
	_music_active_a = not _music_active_a
	incoming.stream = stream
	incoming.volume_db = -40.0
	incoming.play()
	if _fade_tween != null and _fade_tween.is_valid():
		_fade_tween.kill()
	_fade_tween = create_tween().set_parallel(true)
	_fade_tween.tween_property(incoming, "volume_db", 0.0, fade_time)
	if outgoing.playing:
		_fade_tween.tween_property(outgoing, "volume_db", -40.0, fade_time)
		_fade_tween.chain().tween_callback(outgoing.stop)


func stop_music(fade_time: float = 0.8) -> void:
	_current_music = ""
	for player: AudioStreamPlayer in [_music_a, _music_b]:
		if player.playing:
			var tween := create_tween()
			tween.tween_property(player, "volume_db", -40.0, fade_time)
			tween.tween_callback(player.stop)


## --- SFX ------------------------------------------------------------------

func play_sfx(name_key: String, pitch: float = 1.0, volume_db: float = 0.0) -> void:
	var stream := _one_shot_stream(name_key)
	if stream == null:
		return
	var player := _sfx_pool[_sfx_next]
	_sfx_next = (_sfx_next + 1) % SFX_POOL_SIZE
	player.stream = stream
	player.pitch_scale = pitch
	player.volume_db = volume_db
	player.play()


func play_sfx_varied(name_key: String, volume_db: float = 0.0) -> void:
	play_sfx(name_key, randf_range(0.92, 1.08), volume_db)


func play_sfx_3d(name_key: String, position: Vector3, pitch: float = 1.0, volume_db: float = 0.0) -> void:
	var stream := _one_shot_stream(name_key)
	if stream == null:
		return
	var player := _sfx_3d_pool[_sfx_3d_next]
	_sfx_3d_next = (_sfx_3d_next + 1) % SFX_3D_POOL_SIZE
	player.global_position = position
	player.stream = stream
	player.pitch_scale = pitch
	player.volume_db = volume_db
	player.play()


func ui_hover() -> void:
	play_sfx("sfx_ui_hover", 1.0, -8.0)


func ui_click() -> void:
	ensure_unmuted()
	play_sfx("sfx_ui_select", 1.0, -4.0)


## --- Buses ----------------------------------------------------------------

func set_bus_volume(bus_name: String, linear: float) -> void:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx < 0:
		return
	AudioServer.set_bus_volume_db(idx, linear_to_db(clampf(linear, 0.0001, 1.0)))
	if bus_name == "Master":
		_master_silent = linear <= 0.001
		refresh_focus_mute()
	else:
		AudioServer.set_bus_mute(idx, linear <= 0.001)


func set_muted(muted: bool) -> void:
	_muted = muted
	refresh_focus_mute()


## Focus muting is temporary bus state, never a saved preference. Every path
## that can touch Master combines all causes so a click/slider cannot override
## session quiet, a blurred tab, explicit mute or zero Master volume.
func refresh_focus_mute() -> void:
	var focus_muted := not _window_focused and bool(SettingsManager.get_setting("audio", "mute_unfocused"))
	AudioServer.set_bus_mute(0, _session_quiet or _muted or _master_silent or focus_muted)


func _notification(what: int) -> void:
	if GameConfig.is_headless():
		return
	# The Web shell combines window focus and document visibility. Its direct
	# callback works even when hidden-tab animation frames are suspended.
	if _web_focus_bridge != null:
		return
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_set_window_focused(false)
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_set_window_focused(true)


## Re-assert the user's mute setting; safe to call from any input handler.
## On web this also doubles as an in-gesture audio poke so the browser's
## suspended AudioContext resumes with sound actually audible.
func ensure_unmuted() -> void:
	if GameConfig.is_headless():
		return
	refresh_focus_mute()
