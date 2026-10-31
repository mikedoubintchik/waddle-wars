class_name RaceManager
extends Node
## Runs a standard race: spawns racers, countdown, live positions, bounded
## rubberbanding, finish handling, and result reporting to Game.

signal countdown_tick(value: int)  # 3, 2, 1, 0 (=GO)
signal race_started
signal positions_updated(standings: Array[Racer])
signal player_finished(racer: Racer)
signal race_completed
signal message(text: String)

const FINISH_TIMEOUT: float = 18.0
const DNF_TIME_PENALTY: float = 30.0
## Racers whose visuals may be built in one frame on the staged (web) path.
## Every penguin is procedural geometry assembled at spawn — roughly 5 ms each
## natively and several times that under WASM — so building all eight inside a
## single deferred flush is a visible stall in the loading animation.
const SPAWN_PER_FRAME: int = 2

var course: CourseBase = null
var powerups: PowerupSystem = null
var racers: Array[Racer] = []
var player: Racer = null
var race_time: float = 0.0
var started: bool = false
var finished_order: Array[Racer] = []
var single_racer_mode: bool = false  # Time Trial

## Test hook: when true the "player" racer is driven by AI (headless sims).
static var autopilot_player: bool = false

var _countdown_value: int = 4
var _countdown_timer: float = 0.0
var _position_timer: float = 0.0
var _finish_countdown: float = -1.0
var _completed: bool = false
var _final_music: bool = false
var _rng := RandomNumberGenerator.new()
# Recent course pace per racer (smoothed metres/second along the guide),
# sampled on the position cadence. Feeds projected finish times when the
# post-winner window closes with racers still on course.
var _pace_speed: Dictionary = {}
var _pace_progress: Dictionary = {}
var _pace_sample_time: float = -1.0
## Pending racer setups on the staged path, drained SPAWN_PER_FRAME per frame.
## Empty (and unused) whenever spawning runs straight through.
var _spawn_queue: Array[Callable] = []
var _spawn_staged: bool = false
## Deferred spawning can have an empty queue before its callbacks run. Grid
## placement, not queue length, is the completion boundary on both paths.
var _grid_placed: bool = false
## Countdown starts only after local construction/warmup and loader dismissal.
## The first eligible tick discards the interval spent drawing the loader.
var _presentation_started: bool = false


func setup(p_course: CourseBase, p_powerups: PowerupSystem, time_trial: bool = false) -> void:
	_grid_placed = false
	_presentation_started = false
	course = p_course
	if course != null:
		course.process_mode = Node.PROCESS_MODE_DISABLED
	powerups = p_powerups
	powerups.course = course
	single_racer_mode = time_trial
	course.racer_crossed_finish.connect(_on_finish_crossed)
	_rng.randomize()
	_spawn_racers()
	_countdown_timer = 1.0
	for racer: Racer in racers:
		racer.set_physics_process(false)
		# Deferred add_child has not entered these racers yet. Godot enables a
		# scripted _physics_process while entering the tree, overriding the flag
		# above. Reapply the hold after _ready, before any real physics tick;
		# only _start_race may release it once the visible countdown reaches GO.
		if not racer.is_node_ready():
			racer.ready.connect(racer.set_physics_process.bind(false), CONNECT_ONE_SHOT)
	# Let visuals idle during countdown.
	set_physics_process(true)


## Queues one racer's setup. Off the staged path this is exactly the old
## `setup.call_deferred(...)`: one deferred flush, one frame, no pump.
func _queue_spawn(work: Callable) -> void:
	if not _spawn_staged:
		work.call_deferred()
		return
	_spawn_queue.append(work)


## Drains the spawn queue a couple of racers per frame. Runs from _process so
## it ticks while the loading overlay is still up and physics is still off.
func _process(_delta: float) -> void:
	if _spawn_queue.is_empty():
		return
	for i: int in mini(SPAWN_PER_FRAME, _spawn_queue.size()):
		var work: Callable = _spawn_queue.pop_front()
		work.call()


func _spawn_racers() -> void:
	# Same condition CourseBase uses: web and native phones avoid creating all
	# eight racer visuals in one loading frame.
	_spawn_staged = CourseBase.staged_builds_enabled()
	var difficulty := DifficultyDB.get_item(Game.difficulty_id)
	# Player.
	player = Racer.new()
	var equipped := Progression.equipped()
	var body_info := CosmeticsDB.get_item(String(equipped.get("body", "body_classic")))
	var config := {
		"body_color": body_info.get("body_color", Color(0.13, 0.16, 0.22)),
		"belly_color": body_info.get("belly_color", Color(0.95, 0.94, 0.9)),
		"hat": equipped.get("hat", ""),
		"scarf": equipped.get("scarf", ""),
		"goggles": equipped.get("goggles", ""),
		"trail": equipped.get("trail", ""),
	}
	if body_info.has("crest_color"):
		config["crest_color"] = body_info["crest_color"]
	var player_controller: RacerController
	if autopilot_player:
		var auto := AIController.new()
		player_controller = auto
	else:
		var human := PlayerController.new()
		human.input_enabled = false
		player_controller = human
	get_parent().add_child.call_deferred(player)
	_queue_spawn(player.setup.bind("player", "You", true, config, player_controller, course))
	if autopilot_player:
		(player_controller as AIController).configure(player, course, PersonalitiesDB.get_item("gus"), difficulty, _rng.randi())
	player.item_used.connect(_on_item_used)
	player.shove_landed.connect(_on_shove_landed)
	racers.append(player)

	if not single_racer_mode:
		for i: int in PersonalitiesDB.ORDER.size():
			var key := PersonalitiesDB.ORDER[i]
			var personality := PersonalitiesDB.get_item(key)
			var ai := Racer.new()
			var ai_config := {
				"body_color": personality.get("body_color", Color(0.13, 0.16, 0.22)),
				"belly_color": personality.get("belly_color", Color(0.95, 0.94, 0.9)),
			}
			var hat := String(personality.get("hat", ""))
			if hat != "":
				var cat := String(CosmeticsDB.get_item(hat).get("category", "hat"))
				ai_config[cat if cat in ["hat", "scarf", "goggles"] else "hat"] = hat
			var controller := AIController.new()
			get_parent().add_child.call_deferred(ai)
			_queue_spawn(ai.setup.bind(key, String(personality["name"]), false, ai_config, controller, course))
			ai.item_used.connect(_on_item_used)
			controller.configure(ai, course, personality, difficulty, _rng.randi())
			ai.speed_scale = float(difficulty.get("speed_scale", 0.95)) * (0.94 + 0.08 * float(personality.get("skill", 0.6)))
			racers.append(ai)

	# Place on the grid. Queued behind every setup so it always runs last,
	# whether the spawns went out in one deferred flush or over several frames.
	_queue_spawn(_place_on_grid)


func _place_on_grid() -> void:
	for i: int in racers.size():
		var racer := racers[i]
		var slot := i if not single_racer_mode else 0
		var xform := course.start_grid_transform(slot)
		racer.global_transform = xform
		var forward := -xform.basis.z
		var yaw := atan2(-forward.x, -forward.z)
		racer.rotation.y = yaw
		racer.set("_facing_yaw", yaw)
		racer.set("_velocity_yaw", yaw)
		racer.last_checkpoint_transform = xform
	# All deferred/staged actors now exist, and the orchestrator has attached
	# its camera/HUD. Create warmup before releasing the construction latch so
	# SceneRouter never observes a ready gap between spawning and preparation.
	_start_visual_warmup()
	_grid_placed = true


func _start_visual_warmup() -> void:
	# Collection is synchronous; the returned node owns the later draw work.
	# Headless warmup is deliberately a no-op, not a reason to hold the grid.
	ShaderWarmup.warm(get_parent())


func _physics_process(delta: float) -> void:
	if not _presentation_started:
		if not _grid_placed or not SceneRouter.is_gameplay_ready(get_parent()):
			return
		_presentation_started = true
		# A cold upload or the final fade can make this delta arbitrarily large.
		# Keep the entire visible countdown, including direct/headless entry.
		return
	if not started:
		_countdown_timer -= delta
		if _countdown_timer <= 0.0:
			_countdown_value -= 1
			if _countdown_value > 0:
				countdown_tick.emit(_countdown_value)
				AudioManager.play_sfx("sfx_countdown", 1.0 if _countdown_value > 1 else 1.25)
				_countdown_timer = 1.0
			else:
				countdown_tick.emit(0)
				AudioManager.play_sfx("sfx_go")
				_start_race()
		return

	race_time += delta
	_position_timer -= delta
	if _position_timer <= 0.0:
		_position_timer = 0.25
		_update_positions()
		_update_rubberband()
		_update_pace()
		# Final-stretch music escalation.
		if not _final_music and player != null and is_instance_valid(player) \
				and course.finish_offset > 0.0 and player.progress > course.finish_offset * 0.78:
			_final_music = true
			AudioManager.play_music("music_final", 0.8)

	if _finish_countdown > 0.0:
		_finish_countdown -= delta
		if _finish_countdown <= 0.0:
			_complete_race()


func _start_race() -> void:
	Telemetry.run_started(["quick_race", "grand_prix", "endless", "time_trial", "tutorial", "runner"][Game.mode])
	started = true
	if is_instance_valid(course):
		course.process_mode = Node.PROCESS_MODE_INHERIT
	for racer: Racer in racers:
		racer.set_physics_process(true)
		if racer.controller is PlayerController:
			var human := racer.controller as PlayerController
			human.clear_pending_actions()
			human.input_enabled = true
			# However the player is holding the phone as the lights go out is
			# what they mean by "straight ahead". Taking the neutral pose here
			# rather than at load means it matches the grip they actually
			# settled into, not the one they had while the menu was open.
			human.recalibrate_tilt()
	race_started.emit()


func _update_positions() -> void:
	var sorted := racers.duplicate()
	sorted.sort_custom(func(a: Racer, b: Racer) -> bool:
		if (a.state == Racer.State.FINISHED) != (b.state == Racer.State.FINISHED):
			return a.state == Racer.State.FINISHED
		if a.state == Racer.State.FINISHED and b.state == Racer.State.FINISHED:
			return a.finish_time < b.finish_time
		return a.total_progress > b.total_progress)
	var typed: Array[Racer] = []
	for i: int in sorted.size():
		var racer: Racer = sorted[i]
		racer.race_position = i + 1
		typed.append(racer)
	if player != null and player.race_position == racers.size() and racers.size() > 1 and started and race_time > 20.0:
		Game.was_last_place_this_race = true
	positions_updated.emit(typed)


## Bounded catch-up: AI far behind the leader gets a small speed bonus, the
## AI leader is slightly reined in when far ahead of the player. No teleports.
func _update_rubberband() -> void:
	if single_racer_mode:
		return
	var strength := float(DifficultyDB.get_item(Game.difficulty_id).get("rubberband", 0.12))
	# Gap in continuous course metres: total_progress jumps 10000 per
	# checkpoint, which saturated the /600 envelope at one checkpoint apart.
	var player_progress := player.progress if player != null else 0.0
	for racer: Racer in racers:
		if racer.is_player or racer.state == Racer.State.FINISHED:
			continue
		var base := float(DifficultyDB.get_item(Game.difficulty_id).get("speed_scale", 0.95))
		var personality := PersonalitiesDB.get_item(racer.racer_key)
		base *= 0.94 + 0.08 * float(personality.get("skill", 0.6))
		var gap := player_progress - racer.progress
		var adjust := clampf(gap / 600.0, -1.0, 1.0) * strength
		racer.speed_scale = clampf(base + adjust, 0.78, 1.14)


## Smoothed per-racer course pace over a ~3 s window. Runs on race_time (the
## accumulated physics delta), so browser jank and time_scale cannot skew it.
func _update_pace() -> void:
	var dt := (race_time - _pace_sample_time) if _pace_sample_time >= 0.0 else 0.0
	_pace_sample_time = race_time
	for racer: Racer in racers:
		if racer.state == Racer.State.FINISHED:
			continue
		var last := float(_pace_progress.get(racer, racer.progress))
		_pace_progress[racer] = racer.progress
		if dt <= 0.0:
			continue
		# A respawn snaps progress backward; read that as a zero-pace sample
		# rather than negative pace.
		var inst := clampf((racer.progress - last) / dt, 0.0, 22.0)
		var prev := float(_pace_speed.get(racer, inst))
		_pace_speed[racer] = lerpf(prev, inst, minf(dt / 3.0, 1.0))


func _on_finish_crossed(racer: Racer) -> void:
	if racer.state == Racer.State.FINISHED:
		return
	racer.finish_race_now(race_time)
	finished_order.append(racer)
	AudioManager.play_sfx_3d("sfx_finish", racer.global_position)
	if racer.is_player:
		player_finished.emit(racer)
		message.emit("FINISH!")
		AudioManager.play_sfx("sfx_victory" if racer.race_position <= 3 else "sfx_finish")
		if _finish_countdown < 0.0:
			_finish_countdown = FINISH_TIMEOUT
	if finished_order.size() >= racers.size():
		_finish_countdown = 0.4


func _on_item_used(racer: Racer, item_id: String) -> void:
	powerups.activate(racer, item_id)


func _on_shove_landed(_attacker: Racer, _victim: Racer) -> void:
	Progression.record_shove_landed()
	var camera := get_viewport().get_camera_3d()
	if camera != null and camera.get_parent() is ChaseCamera:
		(camera.get_parent() as ChaseCamera).add_shake(0.3)


func _complete_race() -> void:
	if _completed:
		return
	_completed = true
	_update_positions()
	var results: Array[Dictionary] = []
	var sorted := racers.duplicate()
	sorted.sort_custom(func(a: Racer, b: Racer) -> bool:
		return a.race_position < b.race_position)
	var course_length := course.finish_offset
	var last_time := 0.0
	for racer: Racer in sorted:
		var finished := racer.state == Racer.State.FINISHED
		var remaining := maxf(course_length - racer.progress, 0.0)
		# True DNF is reserved for racers stuck at near-zero progress. Everyone
		# else still on course when the window closes gets a finish projected
		# from their recent pace — a janky real-time run (low-FPS browser) must
		# never mass-DNF the field.
		var dnf := not finished and racer.progress < course_length * 0.1
		var time := racer.finish_time
		if not finished:
			if dnf:
				time = race_time + DNF_TIME_PENALTY
			else:
				var pace := clampf(float(_pace_speed.get(racer, 0.0)), 6.5, 16.0)
				# Monotonic with standings order, so a projected row can never
				# leapfrog a real finisher or an on-course racer ahead of it.
				time = maxf(race_time + remaining / pace, last_time + 0.6)
		if not dnf:
			last_time = maxf(last_time, time)
		results.append({
			"key": racer.racer_key,
			"name": racer.display_name,
			"is_player": racer.is_player,
			"position": racer.race_position,
			"time": time,
			"fish": racer.fish_count,
			"dnf": dnf,
		})
	race_completed.emit()
	if Game.mode == Game.Mode.TIME_TRIAL:
		Game.finish_time_trial(player.finish_time, player.fish_count)
	else:
		Game.finish_race(results)
