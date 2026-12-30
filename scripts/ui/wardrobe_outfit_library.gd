extends Node
## One preview load at a time, with a bounded texture cache. Web releases
## keep the bare outfits local and fetch other images when selected.
## Complete images are keyed by species/hat/eyewear/neckwear; trails are separate.

signal preview_changed(key: String, texture: Texture2D, state: String)

const MANIFEST_PATH := "res://data/wardrobe/outfits_v1.json"
const ASSET_PREFIX := "res://assets/art/ui/wardrobe_outfits_v1/"
const CACHE_LIMIT := 4
const EXPECTED_OUTFITS := 480
const REQUEST_DRAIN = preload("res://scripts/utilities/threaded_resource_drain.gd")
const WEB_PREVIEW_MAX_BYTES := 200_000

var entries: Dictionary = {}
var requested_key := ""
var state := "unavailable"
var current_texture: Texture2D = null
var _cache: Dictionary = {}
var _recent: Array[String] = []
var _pending_key := ""
var _pending_path := ""
var _web_request: HTTPRequest = null
static var _shared_entries: Dictionary = {}


static func shared_entries() -> Dictionary:
	if _shared_entries.is_empty() and FileAccess.file_exists(MANIFEST_PATH):
		var manifest: Variant = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST_PATH))
		if manifest is Dictionary and manifest.get("entries") is Dictionary:
			_shared_entries = manifest["entries"]
	return _shared_entries


func _ready() -> void:
	name = "WardrobeOutfitLibrary"
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)
	entries = shared_entries()


static func outfit_key(look: Dictionary) -> String:
	var ids: Array[String] = []
	for slot: String in ["body", "hat", "goggles", "scarf"]:
		var id := String(look.get(slot, "body_classic" if slot == "body" else ""))
		ids.append("none" if id.is_empty() else id)
	return "__".join(ids)


func select_outfit(look: Dictionary) -> void:
	var key := outfit_key(look)
	if requested_key == key and (state != "unavailable" or not OS.has_feature("web")):
		return
	requested_key = key
	current_texture = null
	if _cache.has(key):
		_touch(key)
		_publish(_cache[key] as Texture2D, "ready")
		return
	if _asset_path(key).is_empty():
		_publish(null, "unavailable")
		return
	_publish(null, "loading")
	if _pending_path.is_empty():
		_start_requested_load()


func _asset_path(key: String) -> String:
	var entry: Variant = entries.get(key)
	if not entry is Dictionary:
		return ""
	var path := String(entry.get("runtime", ""))
	if path != ASSET_PREFIX + key + ".webp":
		return ""
	if not ResourceLoader.exists(path) and _web_asset_url(key, String(entry.get("runtime_sha256", ""))).is_empty():
		return ""
	return path


func _start_requested_load() -> void:
	var path := _asset_path(requested_key)
	if path.is_empty():
		_publish(null, "unavailable")
		return
	_pending_key = requested_key
	if not ResourceLoader.exists(path):
		_pending_path = ""
		_start_web_load()
		return
	_pending_path = path
	REQUEST_DRAIN.watch_shutdown()
	# IGNORE keeps browsing hundreds of outfits out of the shared resource
	# cache. Only this wardrobe's four explicitly retained textures persist.
	var error := ResourceLoader.load_threaded_request(path, "Texture2D", false, ResourceLoader.CACHE_MODE_IGNORE)
	if error != OK:
		_pending_key = ""
		_pending_path = ""
		_publish(null, "unavailable")
		return
	set_process(true)


static func _web_asset_url(key: String, expected_sha: String = "") -> String:
	if not OS.has_feature("web") or not GameConfig.BUILD_ID.begins_with("web-"):
		return ""
	# Only manifest-approved keys reach this point. The content SHA-256 pins
	# the immutable shared outfit image URL and the current page supplies the origin.
	var digest := expected_sha
	if digest.is_empty():
		var entry: Variant = shared_entries().get(key)
		if not entry is Dictionary:
			return ""
		digest = String(entry.get("runtime_sha256", ""))
	if not _is_sha256_hex(digest):
		return ""
	var origin := String(JavaScriptBridge.eval("window.location.origin", true))
	return origin + "/shared/outfits/" + digest + ".webp"


static func _is_sha256_hex(value: String) -> bool:
	if value.length() != 64:
		return false
	for i: int in value.length():
		var code := value.unicode_at(i)
		if not ((code >= 48 and code <= 57) or (code >= 97 and code <= 102)):
			return false
	return true


func _start_web_load() -> void:
	if _web_request == null:
		_web_request = HTTPRequest.new()
		_web_request.timeout = 6.0
		_web_request.body_size_limit = WEB_PREVIEW_MAX_BYTES
		_web_request.max_redirects = 0
		_web_request.request_completed.connect(_on_web_load_completed)
		add_child(_web_request)
	var entry: Variant = entries.get(_pending_key)
	var expected_sha := String(entry.get("runtime_sha256", "")) if entry is Dictionary else ""
	var url := _web_asset_url(_pending_key, expected_sha)
	if url.is_empty() or _web_request.request(url) != OK:
		_finish_load(null)


func _on_web_load_completed(result: int, status: int, _headers: PackedStringArray,
		bytes: PackedByteArray) -> void:
	var texture: Texture2D = null
	if result == HTTPRequest.RESULT_SUCCESS and status == 200:
		var entry: Dictionary = entries.get(_pending_key, {})
		texture = _web_preview_texture(bytes, String(entry.get("runtime_sha256", "")))
	_finish_load(texture)


static func _web_preview_texture(bytes: PackedByteArray, expected_sha: String) -> Texture2D:
	if bytes.is_empty() or bytes.size() > WEB_PREVIEW_MAX_BYTES or expected_sha.length() != 64:
		return null
	var hash := HashingContext.new()
	if hash.start(HashingContext.HASH_SHA256) != OK or hash.update(bytes) != OK \
			or hash.finish().hex_encode() != expected_sha:
		return null
	var image := Image.new()
	if image.load_webp_from_buffer(bytes) != OK:
		return null
	return ImageTexture.create_from_image(image)


func _process(_delta: float) -> void:
	var status := ResourceLoader.load_threaded_get_status(_pending_path)
	if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		return
	var texture: Texture2D = null
	if status == ResourceLoader.THREAD_LOAD_LOADED:
		texture = ResourceLoader.load_threaded_get(_pending_path) as Texture2D
	elif status == ResourceLoader.THREAD_LOAD_FAILED:
		ResourceLoader.load_threaded_get(_pending_path)
	_finish_load(texture)


func _finish_load(texture: Texture2D) -> void:
	var completed_key := _pending_key
	_pending_key = ""
	_pending_path = ""
	set_process(false)
	if texture != null:
		_cache[completed_key] = texture
		_touch(completed_key)
		while _recent.size() > CACHE_LIMIT:
			_cache.erase(_recent.pop_front())
	if completed_key == requested_key:
		_publish(texture, "ready" if texture != null else "unavailable")
	elif state == "loading":
		# A rapid later selection owns the preview. Never flash the earlier
		# outfit or enqueue a second simultaneous texture load.
		_start_requested_load()


func _touch(key: String) -> void:
	_recent.erase(key)
	_recent.append(key)


func _publish(texture: Texture2D, next_state: String) -> void:
	current_texture = texture
	state = next_state
	preview_changed.emit(requested_key, current_texture, state)


func _exit_tree() -> void:
	if _web_request != null:
		_web_request.cancel_request()
	if not _pending_path.is_empty():
		REQUEST_DRAIN.abandon(_pending_path)
	_pending_key = ""
	_pending_path = ""
	current_texture = null
	_cache.clear()
	_recent.clear()
