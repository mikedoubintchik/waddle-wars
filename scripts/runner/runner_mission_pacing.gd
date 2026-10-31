extends RefCounted
## Authored-opportunity calibration, not measured retention. Exact historical
## starter shapes may change unfinished targets; earned rows/counts survive.

const CURRENT_VERSION: int = 4
const STARTER_IDS: Array[String] = ["dist_total", "fish_total", "jump_total"]
const LEGACY_TARGETS: Array[int] = [8000, 300, 40]
const EASY_TARGETS: Array[int] = [600, 20, 5]
const STARTER_TARGETS: Array[int] = [600, 80, 15]
const ROW_KEYS: Array[String] = ["id", "target", "progress", "done", "param", "mult"]


static func known_marker(marker: Variant) -> bool:
	if not (marker is int or marker is float) or not is_finite(float(marker)):
		return false
	return float(marker) >= 0.0 and float(marker) <= CURRENT_VERSION \
			and float(marker) == floorf(float(marker))


static func _targets(stars: int, action: String, version: int) -> Array:
	if stars < 0 or stars > 2 or version < 1 or version > CURRENT_VERSION:
		return []
	if action != "jump_total":
		if stars == 0 or action not in ["slide_total", "lane_total"]:
			return []
		if version < 4 and not ((stars == 1 and action == "slide_total") \
				or (stars == 2 and action == "lane_total")):
			return []
	if version == 1:
		return LEGACY_TARGETS.duplicate() if stars == 0 else []
	if stars == 0:
		return (EASY_TARGETS if version == 2 else STARTER_TARGETS).duplicate()
	if version == 4:
		# Lane changes are available from the opening; slide bars are absent
		# from the first 12 chunks and scarce among Day's remaining patterns.
		# Six clears is three easy two-bar gallery bursts, not 15 raw inputs.
		# Keep old action identities valid: never turn saved slides into lanes.
		var action_target := 6 if action == "slide_total" else 50
		if action == "jump_total": action_target = 20 if stars == 1 else 30
		return [1200, 150, action_target] if stars == 1 else [1800, 250, action_target]
	if stars == 1:
		return [1200, 40, 6 if action == "slide_total" else 8] if version == 2 \
				else [1200, 150, 15 if action == "slide_total" else 20]
	return [1800, 60, 18 if action == "lane_total" else 12] if version == 2 \
			else [1800, 250, 50 if action == "lane_total" else 30]


static func starter_board(stars: int, channels: PackedStringArray) -> Array:
	if stars < 0 or stars > 2:
		return []
	var ids: Array[String] = STARTER_IDS.duplicate()
	if stars == 1 and channels.has("lane"):
		ids[2] = "lane_total"
	elif stars == 2 and channels.has("slide"):
		ids[2] = "slide_total"
	var targets := _targets(stars, ids[2], CURRENT_VERSION)
	var board: Array = []
	for index: int in 3:
		board.append({"id": ids[index], "target": targets[index], "progress": 0.0,
			"done": false, "param": "", "mult": 0})
	return board


## Boards 4–8 bridge starter totals into the later random pool. Only the caller's
## fresh-roll path uses this; active saved boards are never reinterpreted.
## Targets reflect authored opportunities, not measured player completion rates.
## Eight/ten slides need about four/five easy two-bar galleries when all rows
## place and are cleared. No guaranteed completion distance is implied.
static func bridge_board(stars: int, channels: PackedStringArray) -> Array:
	if stars < 3 or stars > 7:
		return []
	var stages := [
		[2400, 300, "jump_total", 20, 20],
		[2800, 350, "slide_total", 8, 25],
		[3200, 400, "lane_total", 75, 25],
		[3600, 450, "jump_total", 25, 25],
		[4000, 500, "slide_total", 10, 30],
	]
	var stage: Array = stages[stars - 3]
	var action := String(stage[2])
	var action_target := int(stage[3])
	if (action == "slide_total" and not channels.has("slide")) \
			or (action == "lane_total" and not channels.has("lane")):
		action = "jump_total"
		action_target = int(stage[4])
	var ids := ["dist_total", "fish_total", action]
	var targets := [int(stage[0]), int(stage[1]), action_target]
	var board: Array = []
	for index: int in 3:
		board.append({"id": ids[index], "target": targets[index], "progress": 0.0,
			"done": false, "param": "", "mult": 0})
	return board


## 0: unrelated/all earned; 1: original heavy; 2: easy; 3: input-era;
## 4: opportunity-calibrated. Distances/fish accumulate on the active board,
## not over a lifetime and not as proof of reaching a biome in one run.
## Unfinished rows must belong to one exact version. Only earned rows can retain
## an earlier known target after calibration. Custom/mixed unfinished goals,
## extra metadata, changed ordering and unknown action feeds remain untouched.
static func starter_variant(board: Variant, stars: int) -> int:
	if stars < 0 or stars > 2 or not board is Array or board.size() != 3:
		return 0
	var action := ""
	var all_done := true
	for index: int in 3:
		var row: Variant = board[index]
		if not row is Dictionary or row.size() != ROW_KEYS.size():
			return 0
		for key: String in ROW_KEYS:
			if not row.has(key): return 0
		if row.param != "" or not row.done is bool:
			return 0
		for key: String in ["target", "progress", "mult"]:
			if not (row[key] is int or row[key] is float) or not is_finite(float(row[key])):
				return 0
		if float(row.mult) != 0.0 or float(row.progress) < 0.0:
			return 0
		if index < 2 and row.id != STARTER_IDS[index]:
			return 0
		if index == 2:
			if _targets(stars, String(row.id), CURRENT_VERSION).is_empty():
				return 0
			action = String(row.id)
		all_done = all_done and row.done
	if all_done:
		return 0
	for version: int in [4, 3, 2, 1]:
		var targets := _targets(stars, action, version)
		if targets.is_empty(): continue
		var matches := true
		for index: int in 3:
			if board[index].done:
				var known := false
				for historic: int in [1, 2, 3, 4]:
					var prior := _targets(stars, action, historic)
					known = known or (not prior.is_empty() and float(board[index].target) == float(prior[index]))
				matches = matches and known
			else:
				matches = matches and float(board[index].target) == float(targets[index])
		if matches: return version
	return 0


static func starter_alias(board: Array, stars: int, version: int, preserve_done: bool = true) -> Array:
	var result := board.duplicate(true)
	if starter_variant(board, stars) == 0:
		return result
	var targets := _targets(stars, String(board[2].id), version)
	if targets.is_empty(): return result
	for index: int in 3:
		if not preserve_done or not bool(result[index].done):
			result[index]["target"] = targets[index]
	return result


static func normalize_starter(board: Array, stars: int) -> Array:
	return starter_alias(board, stars, CURRENT_VERSION)


## Comparison only. Never persist this view over earned row targets.
static func canonical_starter(board: Array, stars: int) -> Array:
	return starter_alias(board, stars, CURRENT_VERSION, false)


static func legacy_starter_alias(board: Array, stars: int) -> Array:
	return starter_alias(board, stars, 1)
