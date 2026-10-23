extends RefCounted
## Local calibration, not measured retention. Exact historical starter shapes
## may raise unfinished targets; earned rows and every recorded count survive.

const STARTER_IDS: Array[String] = ["dist_total", "fish_total", "jump_total"]
const LEGACY_TARGETS: Array[int] = [8000, 300, 40]
const EASY_TARGETS: Array[int] = [600, 20, 5]
const STARTER_TARGETS: Array[int] = [600, 80, 15]
const ROW_KEYS: Array[String] = ["id", "target", "progress", "done", "param", "mult"]


static func _targets(stars: int, action: String, version: int) -> Array:
	if stars < 0 or stars > 2 or version < 1 or version > 3:
		return []
	if version == 1:
		return LEGACY_TARGETS.duplicate() if stars == 0 else []
	if stars == 0:
		return (EASY_TARGETS if version == 2 else STARTER_TARGETS).duplicate()
	if stars == 1:
		return [1200, 40, 6 if action == "slide_total" else 8] if version == 2 \
				else [1200, 150, 15 if action == "slide_total" else 20]
	return [1800, 60, 18 if action == "lane_total" else 12] if version == 2 \
			else [1800, 250, 50 if action == "lane_total" else 30]


static func starter_board(stars: int, channels: PackedStringArray) -> Array:
	if stars < 0 or stars > 2:
		return []
	var ids: Array[String] = STARTER_IDS.duplicate()
	if stars == 1 and channels.has("slide"):
		ids[2] = "slide_total"
	elif stars == 2 and channels.has("lane"):
		ids[2] = "lane_total"
	var targets := _targets(stars, ids[2], 3)
	var board: Array = []
	for index: int in 3:
		board.append({"id": ids[index], "target": targets[index], "progress": 0.0,
			"done": false, "param": "", "mult": 0})
	return board


## 0: unrelated/all earned; 1: original heavy board; 2: easy; 3: current.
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
			if row.id != "jump_total" and not (stars == 1 and row.id == "slide_total") \
					and not (stars == 2 and row.id == "lane_total"):
				return 0
			action = String(row.id)
		all_done = all_done and row.done
	if all_done:
		return 0
	for version: int in [3, 2, 1]:
		var targets := _targets(stars, action, version)
		if targets.is_empty(): continue
		var matches := true
		for index: int in 3:
			if board[index].done:
				var known := false
				for historic: int in [1, 2, 3]:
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
	return starter_alias(board, stars, 3)


## Comparison only. Never persist this view over earned row targets.
static func canonical_starter(board: Array, stars: int) -> Array:
	return starter_alias(board, stars, 3, false)


static func legacy_starter_alias(board: Array, stars: int) -> Array:
	return starter_alias(board, stars, 1)
