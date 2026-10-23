extends RefCounted
## Derived bone-only locomotion. The imported clips and model remain immutable.
## Draft 6 waddle was selected in the standalone reference review. Its exact
## sampled poses are baked offline; AnimationPlayer still owns all blending.

const LIBRARY := &"gait"
const REVISION := "approved-draft-6-v1"
const WADDLE_REFERENCE = preload("res://data/art/runner_penguin_waddle_v6.tres")
const BAKE_FPS := 30.0
const SLIDE_LEG_CYCLES := 3
const SLIDE_LEGS := ["ankle_L", "ankle_R", "foot_L", "foot_R"]

static var _cache: Dictionary = {}


static func install(player: AnimationPlayer, skeleton: Skeleton3D) -> Dictionary:
	var waddle := player.get_animation(&"waddle")
	var slide := player.get_animation(&"slide")
	if waddle == null or slide == null or player.has_animation_library(LIBRARY):
		return {"ok": false}
	var context := _context(skeleton, waddle)
	if context.is_empty():
		return {"ok": false}
	var key := str(waddle.get_instance_id()) + ":" + str(slide.get_instance_id()) \
		+ ":" + str(hash(context.rests))
	var library: AnimationLibrary = _cache.get(key) as AnimationLibrary
	if library == null:
		library = AnimationLibrary.new()
		var derived_waddle := _waddle(waddle, context)
		if derived_waddle == null:
			return {"ok": false}
		library.add_animation(&"waddle", derived_waddle)
		library.add_animation(&"slide", _slide(slide))
		_cache[key] = library
	if player.add_animation_library(LIBRARY, library) != OK:
		return {"ok": false}
	return {"ok": true, "revision": REVISION, "source_immutable": true,
		"waddle_clip": "gait/waddle", "slide_clip": "gait/slide",
		"waddle_roll_degrees": 8.0, "slide_leg_cycles": SLIDE_LEG_CYCLES,
		"body_clip_rate": 1.0, "bake_fps": BAKE_FPS}


static func _context(skeleton: Skeleton3D, source: Animation) -> Dictionary:
	var names: Dictionary = {}
	var rests: Array[Transform3D] = []
	var global_rests: Array[Transform3D] = []
	var parents: Array[int] = []
	for index: int in skeleton.get_bone_count():
		names[String(skeleton.get_bone_name(index))] = index
		rests.append(skeleton.get_bone_rest(index))
		global_rests.append(skeleton.get_bone_global_rest(index))
		parents.append(skeleton.get_bone_parent(index))
	for required: String in ["motion_root", "pelvis", "torso", "head", "tail",
			"hip_L", "hip_R", "ankle_L", "ankle_R", "foot_L", "foot_R",
			"flipper_L", "flipper_R", "flipper_tip_L", "flipper_tip_R"]:
		if not names.has(required):
			return {}
	var tracks: Array[int] = []
	for track: int in source.get_track_count():
		var path := source.track_get_path(track)
		if path.get_subname_count() != 1 or not names.has(String(path.get_subname(0))):
			return {}
		tracks.append(int(names[String(path.get_subname(0))]))
	return {"names": names, "rests": rests, "global_rests": global_rests,
		"parents": parents, "tracks": tracks}


static func _waddle(source: Animation, context: Dictionary) -> Animation:
	# These global deformations are the exact 36 approved Blender frames,
	# converted once to Godot axes, followed by a duplicate loop endpoint.
	# Rest multiplication retargets the unchanged source skeleton without
	# relying on the importer’s choice of local bone orientation.
	var bone_names: PackedStringArray = WADDLE_REFERENCE.get_meta("bone_names", PackedStringArray())
	var frames: Array = WADDLE_REFERENCE.get_meta("frames", [])
	if WADDLE_REFERENCE.get_meta("revision", "") != REVISION \
			or not is_equal_approx(source.length, float(WADDLE_REFERENCE.get_meta("duration", 0.0))) \
			or frames.size() != 37 or bone_names.size() != context.names.size():
		return null
	var poses: Array = []
	for row: Array in frames:
		if row.size() != bone_names.size():
			return null
		var globals: Array[Transform3D] = []
		globals.resize(bone_names.size())
		for index: int in bone_names.size():
			if not context.names.has(bone_names[index]) or not row[index] is Transform3D:
				return null
			var bone: int = context.names[bone_names[index]]
			globals[bone] = (row[index] as Transform3D) * (context.global_rests[bone] as Transform3D)
		poses.append(globals)
	var result := source.duplicate(true) as Animation
	result.resource_name = "User-selected Draft 6 waddle"
	for track: int in source.get_track_count():
		var bone: int = context.tracks[track]
		for key: int in range(result.track_get_key_count(track) - 1, -1, -1):
			result.track_remove_key(track, key)
		result.track_set_interpolation_type(track, Animation.INTERPOLATION_LINEAR)
		for frame: int in frames.size():
			var globals: Array = poses[frame]
			var local: Transform3D = globals[bone]
			var parent: int = context.parents[bone]
			if parent >= 0:
				local = (globals[parent] as Transform3D).affine_inverse() * local
			var time := float(frame) / BAKE_FPS
			match result.track_get_type(track):
				Animation.TYPE_POSITION_3D:
					result.position_track_insert_key(track, time, local.origin)
				Animation.TYPE_ROTATION_3D:
					result.rotation_track_insert_key(track, time, local.basis.get_rotation_quaternion())
				Animation.TYPE_SCALE_3D:
					result.scale_track_insert_key(track, time, local.basis.get_scale())
	return result


static func _slide(source: Animation) -> Animation:
	var result := source.duplicate(true) as Animation
	result.resource_name = "Slide with alternating three-cycle feet"
	for track: int in source.get_track_count():
		var path := source.track_get_path(track)
		if path.get_subname_count() != 1 or not String(path.get_subname(0)) in SLIDE_LEGS:
			continue
		for key: int in range(result.track_get_key_count(track) - 1, -1, -1):
			result.track_remove_key(track, key)
		for cycle: int in SLIDE_LEG_CYCLES:
			for key: int in source.track_get_key_count(track):
				var source_time := source.track_get_key_time(track, key)
				if cycle < SLIDE_LEG_CYCLES - 1 and is_equal_approx(source_time, source.length):
					continue
				var time := (source_time + float(cycle) * source.length) / float(SLIDE_LEG_CYCLES)
				result.track_insert_key(track, time, source.track_get_key_value(track, key),
					source.track_get_key_transition(track, key))
	return result
