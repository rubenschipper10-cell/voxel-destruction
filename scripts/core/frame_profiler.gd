class_name FrameProfiler
extends RefCounted

## Piece 9 frame profiler. Off by default: tools/frame_budget_test.gd turns it
## on only during the measured window, so normal play pays one boolean check per
## instrumented function. Subsystems wrap their work with enter()/leave(); nested
## calls keep a stack, so every bucket gets exclusive time and the buckets add
## up to the measured script time. The engine physics step is measured by two
## tiny probe nodes: the gap between the last physics callback of one tick and
## the start of the next tick (or the idle process phase) is native physics.
##
## Frame closing runs at the start of the test's _process(), which is the same
## point the gate tests read their frame delta. Buckets collected since the last
## close are paired with the delta passed to this _process().

const BUCKETS := [
	"carve", "cb_support", "cb_collect", "cb_group", "cb_remove",
	"raw_mark", "crack_rim", "collision", "look_jobs", "collapse",
	"bf_fireball", "bf_light", "bf_shock", "bf_screen",
	"bf_late_dust", "bf_late_smoke", "bf_late_sparks", "puff",
	"body_spawn", "body_new", "body_merge", "debris_queue",
	"physics_step", "physics_script", "debris_tick", "chunk_tick", "world_tick",
	"collapse_tick", "fire_tick", "shader_writes", "vfx_spawn", "dust_vfx",
	"weapon", "prop_damage", "audio", "engine_gap",
	"fx_fire_node", "fx_fire_burst", "fx_fire_light", "carve_scan", "carve_bulk",
	"result_bounds", "barrel_check", "region_signal", "cb_seed", "cb_relax",
]

## One source of truth for the per-system report groups.
const GROUP_BUCKETS := {
	"carve_remesh": [
		"carve", "carve_scan", "carve_bulk", "cb_support", "cb_seed", "cb_relax", "cb_collect",
		"cb_group", "cb_remove", "raw_mark", "crack_rim", "collision",
		"look_jobs", "result_bounds", "barrel_check", "region_signal",
	],
	"physics_step": ["physics_step"],
	"physics_script": ["physics_script"],
	"body_create": ["body_new", "body_spawn", "body_merge"],
	"debris_queue": ["debris_queue"],
	"dust_vfx": [
		"vfx_spawn", "dust_vfx", "bf_fireball", "bf_light", "bf_shock",
		"bf_screen", "bf_late_dust", "bf_late_smoke", "bf_late_sparks", "puff",
		"fx_fire_node", "fx_fire_burst", "fx_fire_light",
	],
	"shader_writes": ["shader_writes"],
	"engine_gap": ["engine_gap"],
	"script_ticks": [
		"world_tick", "debris_tick", "chunk_tick", "collapse_tick", "collapse",
		"fire_tick", "weapon", "prop_damage", "audio",
	],
}

static var active := false
static var measuring := false
static var _acc: Dictionary = {}
## Each entry is [bucket_name, start_usec, child_usec].
static var _stack: Array = []
static var _frames: Array[Dictionary] = []
static var _frame_index := 0
static var _phys_end_usec := 0
static var _phys_end_pframe := -1
static var _phys_steps := 0
static var _unmatched := 0
static var _last_close_usec := 0
static var _measure_start_usec := 0
static var _cal_sink := Vector3.ZERO

## Piece 10: host load state from the calibration loop. Clean runs here sit
## near 7.2 ms minimum; a slow host lifts the minimum or the median, or shows
## a long burst in the maximum. Gameplay uses this to drop secondary FX.
const SLOW_MIN_MS := 9.0
const SLOW_MED_MS := 9.5
const SLOW_MAX_MS := 18.0
static var last_cal: Dictionary = {}
static var slow_host := false

## Piece 10 frame pacing. Collision tile rebuilds and debris spawn/grouping
## are two heavy passes. When both want the same frame they take turns, so a
## blast never carries a first body spawn and a tile rebuild at once.
static var _pace_frame := -1
static var _pace_owner := ""
static var _pace_last := ""
static var _pace_until_ms := -1
static var pace_collision_skips := 0
static var pace_debris_skips := 0
static var _idle_end_usec := 0


class IdleLast extends Node:
	func _process(_delta: float) -> void:
		FrameProfiler._on_idle_last()


class PhysFirst extends Node:
	func _physics_process(_delta: float) -> void:
		FrameProfiler._on_phys_first()


class PhysLast extends Node:
	func _physics_process(_delta: float) -> void:
		FrameProfiler._on_phys_last()


static func attach_probes(parent: Node) -> void:
	if parent == null or parent.has_node("FrameProfilerPhysFirst"):
		return
	var first := PhysFirst.new()
	first.name = "FrameProfilerPhysFirst"
	first.process_physics_priority = -4096
	parent.add_child(first)
	var last := PhysLast.new()
	last.name = "FrameProfilerPhysLast"
	last.process_physics_priority = 4096
	parent.add_child(last)
	var idle_last := IdleLast.new()
	idle_last.name = "FrameProfilerIdleLast"
	idle_last.process_priority = 4096
	parent.add_child(idle_last)


static func _on_idle_last() -> void:
	if measuring:
		_idle_end_usec = Time.get_ticks_usec()


static func _on_phys_first() -> void:
	if not measuring:
		_phys_end_usec = 0
		_phys_end_pframe = -1
		_idle_end_usec = 0
		return
	var now := Time.get_ticks_usec()
	var pframe := Engine.get_process_frames()
	# Gap from the last idle callback to the first physics callback of the next
	# frame: frame finish plus the native engine/physics work before scripts.
	if _idle_end_usec > 0:
		var idle_gap := maxi(0, now - _idle_end_usec)
		_acc["engine_gap"] = int(_acc.get("engine_gap", 0)) + idle_gap
		_idle_end_usec = 0
	# A second physics tick inside the same rendered frame follows the previous
	# tick directly. The gap is the native physics step plus engine overhead.
	if _phys_end_usec > 0 and _phys_end_pframe == pframe:
		var gap := maxi(0, now - _phys_end_usec)
		_acc["physics_step"] = int(_acc.get("physics_step", 0)) + gap
	_phys_steps += 1
	_phys_end_usec = 0
	_phys_end_pframe = -1


static func _on_phys_last() -> void:
	if not measuring:
		_phys_end_usec = 0
		_phys_end_pframe = -1
		return
	_phys_end_usec = Time.get_ticks_usec()
	_phys_end_pframe = Engine.get_process_frames()


static func enter(bucket: String) -> void:
	if not active:
		return
	_stack.append([bucket, Time.get_ticks_usec(), 0])


static func leave() -> void:
	if not active or _stack.is_empty():
		return
	var top: Array = _stack.pop_back()
	var elapsed := Time.get_ticks_usec() - int(top[1])
	var own := elapsed - int(top[2])
	if own < 0:
		own = 0
	_acc[top[0]] = int(_acc.get(top[0], 0)) + own
	if not _stack.is_empty():
		var parent: Array = _stack[_stack.size() - 1]
		parent[2] = int(parent[2]) + elapsed


static func start_measure() -> void:
	_acc.clear()
	_stack.clear()
	_frames.clear()
	_frame_index = 0
	_phys_end_usec = 0
	_phys_end_pframe = -1
	_phys_steps = 0
	_unmatched = 0
	_measure_start_usec = Time.get_ticks_usec()
	_last_close_usec = _measure_start_usec
	measuring = true
	active = true


static func stop_measure() -> Array[Dictionary]:
	measuring = false
	active = false
	_acc.clear()
	_stack.clear()
	return _frames


## Called first in the test's _process(delta). Closes the frame that just ended.
static func on_process(delta: float) -> void:
	if not measuring:
		return
	var now := Time.get_ticks_usec()
	var wall_usec := maxi(0, now - _last_close_usec)
	_last_close_usec = now
	if _phys_end_usec > 0:
		# The last physics tick of this frame was followed by its native step;
		# the gap to the idle process phase belongs to this frame's physics.
		var tail := maxi(0, now - _phys_end_usec)
		_acc["physics_step"] = int(_acc.get("physics_step", 0)) + tail
		_phys_end_usec = 0
		_phys_end_pframe = -1
	var buckets := {}
	var sum := 0
	for key in _acc:
		var value := int(_acc[key])
		if value > 0:
			buckets[key] = value
			sum += value
	var wall_ms := float(wall_usec) / 1000.0
	var frame := {
		"index": _frame_index,
		"ms": delta * 1000.0,
		"wall_ms": wall_ms,
		"sum_ms": float(sum) / 1000.0,
		"residual_ms": maxf(0.0, wall_ms - float(sum) / 1000.0),
		"phys_steps": _phys_steps,
		"buckets": buckets,
	}
	_frames.append(frame)
	_frame_index += 1
	_acc.clear()
	_phys_steps = 0


## Stores a calibration result and marks the host slow when any trial window
## shows the load: raised minimum, raised median, or a long burst in the max.
static func note_calibration(cal: Dictionary) -> void:
	last_cal = cal.duplicate()
	var cal_min := float(cal.get("min_ms", 0.0))
	var cal_med := float(cal.get("median_ms", 0.0))
	var cal_max := float(cal.get("max_ms", 0.0))
	slow_host = cal_min > SLOW_MIN_MS or cal_med > SLOW_MED_MS or cal_max > SLOW_MAX_MS


static func host_slow() -> bool:
	return slow_host


## Starts a fresh frame for the pacing arbiter. Called at the start of every
## collision and debris pass, so a new process frame resets the owner.
static func _pace_begin() -> void:
	var frame := Engine.get_process_frames()
	if frame != _pace_frame:
		_pace_frame = frame
		_pace_owner = ""


## Piece 11: the handshake runs only inside a heavy blast or nuke window. A
## rocket hit and a plain building collapse take the old direct path.
static func begin_pacing(seconds := 0.75) -> void:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	if until > _pace_until_ms:
		_pace_until_ms = until


static func end_pacing() -> void:
	_pace_until_ms = -1


static func pacing_active() -> bool:
	return Time.get_ticks_msec() < _pace_until_ms


## True when collision may rebuild a tile this frame. debris_wants tells it
## whether the debris field has bodies or grouping work waiting. The pass that
## went last gives way, so two heavy passes alternate instead of stacking.
static func pace_collision(debris_wants: bool) -> bool:
	if not pacing_active():
		return true
	_pace_begin()
	if _pace_owner != "":
		return false
	if debris_wants and _pace_last == "collision":
		pace_collision_skips += 1
		return false
	_pace_owner = "collision"
	_pace_last = "collision"
	return true


## True when debris may group and spawn bodies this frame. collision_wants
## tells it whether any chunk still has a dirty collision tile.
static func pace_debris(collision_wants: bool) -> bool:
	if not pacing_active():
		return true
	_pace_begin()
	if _pace_owner != "":
		pace_debris_skips += 1
		return false
	if collision_wants and _pace_last == "debris":
		pace_debris_skips += 1
		return false
	_pace_owner = "debris"
	_pace_last = "debris"
	return true


## Fixed-cost CPU calibration loop. min-of-N filters one-off preemption; the
## median and max trial show how noisy the host was during the same run.
static func calibrate(iterations := 120000, trials := 5) -> Dictionary:
	var times: Array[float] = []
	var step := Transform3D(
		Basis(Vector3(0.999, 0.01, 0.0), Vector3(-0.01, 0.999, 0.0), Vector3(0.0, 0.0, 1.0)),
		Vector3(0.1, 0.2, 0.3)
	)
	for _t in trials:
		var acc := Transform3D.IDENTITY
		var start := Time.get_ticks_usec()
		for _i in iterations:
			acc = acc * step
		_cal_sink = acc.origin
		times.append(float(Time.get_ticks_usec() - start) / 1000.0)
	times.sort()
	var result := {
		"min_ms": times[0],
		"median_ms": times[trials / 2],
		"max_ms": times[trials - 1],
		"trials": times,
	}
	note_calibration(result)
	return result


static func totals_for(frames: Array[Dictionary], bucket: String) -> float:
	var sum := 0.0
	for frame in frames:
		var buckets: Dictionary = frame["buckets"]
		sum += float(buckets.get(bucket, 0)) / 1000.0
	return sum


## Piece 12: split one closed frame's wall time into our script work, the
## native physics step and the host/engine wait. script covers every
## instrumented bucket except the two engine probes; native_physics is the
## physics_step probe; host_wait is engine_gap (frame finish to the next
## physics tick) plus the residual outside every probe. A host burst and
## uninstrumented engine work both land in host_wait, so read it with the
## calibration numbers.
static func wall_split(frame: Dictionary) -> Dictionary:
	var buckets: Dictionary = frame.get("buckets", {})
	var script_usec := 0
	for key in buckets:
		if String(key) == "physics_step" or String(key) == "engine_gap":
			continue
		script_usec += int(buckets[key])
	var native_usec := int(buckets.get("physics_step", 0))
	var host_usec := int(buckets.get("engine_gap", 0)) + int(round(float(frame.get("residual_ms", 0.0)) * 1000.0))
	return {
		"script_ms": float(script_usec) / 1000.0,
		"native_physics_ms": float(native_usec) / 1000.0,
		"host_wait_ms": float(host_usec) / 1000.0,
	}
