class_name NukeStrike
extends Node3D

## One nuke. The damage goes out in small batches over about 1.5 s: four hits
## in the middle, then four rings that grow to the full radius. Each batch has
## a cell budget, and its rubble takes the fast path, so no single stage can
## take the frame down with it.

const NUKE_FX := preload("res://scripts/fx/nuke_fx.gd")
const INNER_RADIUS := 4.0
const SHELLS := [
	Vector2(4.0, 6.5),
	Vector2(4.0, 6.5),
	Vector2(6.5, 9.0),
	Vector2(6.5, 9.0),
	Vector2(9.0, 11.5),
	Vector2(9.0, 11.5),
	Vector2(11.5, 13.5),
	Vector2(11.5, 13.5),
]
const INNER_STAGES := 9
const INNER_BUDGET := 260
const SHELL_BUDGET := 300
const STEP := 0.11
const KEEP_AFTER := 3.0
const FIRE_RADIUS := 4.0

var _center := Vector3.ZERO
var _stage := 0
var _inner_stage := 0
var _t := 0.0
var _started := false
var _done := false
var _worst_usec := 0
var _worst_carve_usec := 0
var _worst_debris_usec := 0
var _cells := 0
var _stages := 0
var _world: Node = null
var _debris: Node = null


func setup(center: Vector3) -> void:
	FrameProfiler.enter("weapon")
	_center = center
	global_position = center
	add_to_group("reset_clear")
	add_to_group("nuke_strike")
	_world = get_tree().get_first_node_in_group("voxel_world")
	_debris = get_tree().get_first_node_in_group("debris_manager")
	_started = true
	# The middle goes at once; the rest follows in small stages.
	_run_stage()

	_spawn_visual(get_tree().current_scene)
	Sfx.play("c4", _center, 6.0, 0.55)
	# Chained props, fire and the rubble push are spread over the next frames:
	# a tanker that goes up in the same frame as the cloud is a frame spike.
	var tree := get_tree()
	if tree != null:
		tree.create_timer(0.05).timeout.connect(func() -> void:
			if _debris != null and is_instance_valid(_debris):
				_debris.call("shockwave", _center, 20.0, 26.0)
		)
		tree.create_timer(0.12).timeout.connect(func() -> void:
			var props := get_tree().get_first_node_in_group("props")
			if props != null:
				props.call("damage", _center, 22.0, 2.5)
		)
		tree.create_timer(0.20).timeout.connect(func() -> void:
			var fire := get_tree().get_first_node_in_group("fire_system")
			if fire != null:
				fire.call("ignite", _center, FIRE_RADIUS)
		)
		# Heat follows the crush and the wave: fires start farther out in rings,
		# so the nuke leaves a burning block behind it, not one hot spot.
		for ring in [[0.45, 7.0, 5, 2.2], [0.80, 10.5, 7, 1.8], [1.20, 13.0, 9, 1.4]]:
			var delay: float = ring[0]
			var radius: float = ring[1]
			var count: int = ring[2]
			var fire_radius: float = ring[3]
			tree.create_timer(delay).timeout.connect(func() -> void:
				_ignite_ring(radius, count, fire_radius)
			)
	FrameProfiler.leave()


## Starts fires at points around a ring, so the heat reaches real buildings
## and not only the crater floor.
func _ignite_ring(radius: float, count: int, fire_radius: float) -> void:
	var fire := get_tree().get_first_node_in_group("fire_system")
	if fire == null:
		return
	for i in count:
		var a := TAU * float(i) / float(maxi(count, 1)) + 0.31
		var p := _center + Vector3(cos(a) * radius, 0.2, sin(a) * radius)
		fire.call("ignite", p, fire_radius)


## The nuke visuals live in scripts/fx/nuke_fx.gd, preloaded with the weapon
## so the first shot does not compile the script on its blast frame.
func _spawn_visual(scene: Node) -> void:
	if scene == null:
		return
	NUKE_FX.spawn(scene, _center, 13.5, FrameProfiler.host_slow())


func _process(delta: float) -> void:
	if not _started or _done:
		return
	_t += delta
	if _stage >= INNER_STAGES + SHELLS.size():
		if _t >= 0.3:
			_done = true
			get_tree().create_timer(KEEP_AFTER).timeout.connect(queue_free)
		return
	if _t < STEP:
		return
	_t = 0.0
	_run_stage()


## One small batch. The last inner bit may already be empty, so the stage still
## counts but costs almost nothing.
func _run_stage() -> void:
	if _world == null or not is_instance_valid(_world):
		return
	FrameProfiler.enter("weapon")
	_stage += 1
	var started := Time.get_ticks_usec()
	var result: Dictionary = {}
	if _stage <= INNER_STAGES:
		if _world.has_method("destroy_sphere_hard"):
			result = _world.call("destroy_sphere_hard", _center, INNER_RADIUS, INNER_BUDGET)
		else:
			result = _world.call("destroy_sphere", _center, INNER_RADIUS)
		_inner_stage += 1
	else:
		var shell: Vector2 = SHELLS[_stage - INNER_STAGES - 1]
		if _world.has_method("destroy_shell"):
			result = _world.call("destroy_shell", _center, shell.x, shell.y, SHELL_BUDGET, false)
		else:
			result = _world.call("destroy_sphere", _center, shell.y)
	var carve := Time.get_ticks_usec() - started
	_worst_carve_usec = maxi(_worst_carve_usec, carve)
	var count := int(result.get("count", 0))
	_cells += count
	_stages += 1
	if count <= 0:
		_worst_usec = maxi(_worst_usec, Time.get_ticks_usec() - started)
		FrameProfiler.leave()
		return
	if _debris != null and is_instance_valid(_debris):
		var power := 2.6
		if _stage > INNER_STAGES:
			var shell_size: Vector2 = SHELLS[_stage - INNER_STAGES - 1]
			power = clampf(shell_size.y / 2.4, 1.0, 3.4)
		if _debris.has_method("spawn_rubble_fast"):
			# Piece 12: pack 96 cells per body so the nuke pushes far fewer convex
			# bodies through Jolt while keeping all removed cells and 4 pieces
			# per cell (fast piece cap 384).
			FrameProfiler.begin_pacing(1.0)
			_debris.call("spawn_rubble_fast", result["positions"], result["materials"], _center, power, 96)
		else:
			_debris.call("spawn_rubble", result["positions"], result["materials"], _center, power)
	var mats: PackedByteArray = result.get("materials", PackedByteArray())
	Sfx.for_materials(mats, _center)
	var total := Time.get_ticks_usec() - started
	_worst_debris_usec = maxi(_worst_debris_usec, total - carve)
	_worst_usec = maxi(_worst_usec, total)
	FrameProfiler.leave()


func worst_stage_ms() -> float:
	return float(_worst_usec) / 1000.0


func worst_carve_ms() -> float:
	return float(_worst_carve_usec) / 1000.0


func stages_done() -> int:
	return _stages


func cells_removed() -> int:
	return _cells
