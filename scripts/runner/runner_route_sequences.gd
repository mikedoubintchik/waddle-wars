class_name RunnerRouteSequences
extends RefCounted
## Authored choices in the existing three-lane vocabulary. No per-frame state.
## A route owns one chunk, with an untouched outer lane and three ground fish.
## Rich branches use only existing ridge, block and ramp geometry. Bars remain
## full-width elsewhere; pretending they offer an optional slide lane is unsafe.

const VERSION: int = 1
const FIRST_CHUNK: int = 12
const STRIDE: int = 4
const IDS: PackedStringArray = ["ridge_cache", "switchback_cache", "ramp_cache"]


static func for_chunk(seed_value: int, index: int, variant_id: String = "") -> Dictionary:
	if index < FIRST_CHUNK or (index - FIRST_CHUNK) % STRIDE != 0:
		return {}
	var ordinal := (index - FIRST_CHUNK) / STRIDE
	var family := posmod(ordinal + posmod(seed_value, 3), IDS.size())
	# Two separated, post-intro choices establish the daily theme. All other
	# slots retain the seeded rotation; ordinary endless passes no variant.
	if ordinal in [0, 3]:
		var themed_family := ["ridge", "switchback", "ramp"].find(variant_id)
		if themed_family >= 0:
			family = themed_family
	var safe_lane := 0 if posmod(seed_value + ordinal, 2) == 0 else 2
	var reward_lane := 2 - safe_lane
	var result := {
		"id": IDS[family], "version": VERSION, "chunk_index": index,
		"safe_lane": safe_lane, "reward_lane": reward_lane,
		"safe_fish_z": [-8.0, -18.0, -28.0],
		"hazards": [], "reward_fish_count": 0,
	}
	match family:
		0:
			result["label"] = "Ridge cache"
			result["hazards"] = [{"kind": "low", "lane": reward_lane, "z": -18.0}]
			result["reward_fish_count"] = 5
		1:
			result["label"] = "Switchback cache"
			result["hazards"] = [
				{"kind": "block", "lane": 1, "z": -12.0},
				{"kind": "block", "lane": reward_lane, "z": -26.0},
			]
			# Follow fish away from the first block, then back before the second.
			result["reward_fish"] = [
				{"lane": 1, "z": -4.0},
				{"lane": reward_lane, "z": -9.0},
				{"lane": reward_lane, "z": -13.0},
				{"lane": reward_lane, "z": -17.0},
				{"lane": 1, "z": -22.0},
				{"lane": 1, "z": -26.0},
				{"lane": 1, "z": -30.0},
			]
			result["reward_fish_count"] = 7
		2:
			result["label"] = "Ramp cache"
			result["hazards"] = [{"kind": "ramp", "lane": reward_lane, "z": -12.0}]
			result["reward_fish_count"] = 9
	return result
