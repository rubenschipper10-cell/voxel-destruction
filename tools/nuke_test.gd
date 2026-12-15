extends SceneTree

## One nuke on a fresh block, with the frame story around it: the worst frame,
## the p95, the stage cost, the visual build cost and the debris cost.
## Run: godot --headless --path . --script res://tools/nuke_test.gd

var _main: Node
var _player: CharacterBody3D
var _weapons: Node3D
var _world: VoxelWorld
var _debris: Node
var _t := 0.0
var _started := false
var _measuring := false
var _worst := 0.0
var _deltas: Array[float] = []
var _frame_of_worst := 0
var _frames := 0
var _worst_process := 0.0
var _worst_physics := 0.0


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	current_scene = _main


func _process(delta: float) -> bool:
	_t += delta
	if _measuring:
		_frames += 1
		if delta > _worst:
			_worst = delta
			_frame_of_worst = _frames
			_worst_process = float(Performance.get_monitor(Performance.TIME_PROCESS))
			_worst_physics = float(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS))
		_deltas.append(delta)
	if not _started and _t > 0.6:
		_started = true
		_run()
	return false


func _run() -> void:
	_player = _main.get_node("Player")
	_weapons = _player.get_node("Head/Camera/Weapons")
	_world = _main.get_node("VoxelWorld")
	_debris = _main.get_node("Debris")
	_player.global_position = Vector3(52.0, 1.3, 52.0)
	_player.velocity = Vector3.ZERO
	_player.rotation = Vector3(0.0, 0.0, 0.0)
	_weapons.call("set_active", 3)
	await create_timer(0.3).timeout
	var cells_before := _world.destroyed_total
	var dropped_before := _world.collapsed_total
	_worst = 0.0
	_frames = 0
	_measuring = true
	var started := Time.get_ticks_usec()
	_weapons.call("fire")
	var call_ms := float(Time.get_ticks_usec() - started) / 1000.0
	await create_timer(5.0).timeout
	_measuring = false
	_deltas.sort()
	var p95 := 0.0
	var p50 := 0.0
	var p90 := 0.0
	if not _deltas.is_empty():
		p50 = _deltas[int(float(_deltas.size()) * 0.5)]
		p90 = _deltas[int(float(_deltas.size()) * 0.9)]
		p95 = _deltas[mini(_deltas.size() - 1, int(float(_deltas.size()) * 0.95))]
	var total := 0.0
	for d in _deltas:
		total += d
	var mean := total / float(maxi(1, _deltas.size()))
	var strike: Node = get_first_node_in_group("nuke_strike")
	var collapse: Node = _main.get_node("Collapse")
	print("NUKE: fire_call=%.1fms worst_frame=%.1fms at_frame=%d p50=%.1fms p90=%.1fms p95=%.1fms mean=%.1fms frames=%d worst_script=%.1fms worst_physics=%.1fms" % [
		call_ms, _worst * 1000.0, _frame_of_worst, p50 * 1000.0, p90 * 1000.0, p95 * 1000.0, mean * 1000.0, _deltas.size(),
		_worst_process * 1000.0, _worst_physics * 1000.0,
	])
	print("NUKE2: cells=%d fell=%d debris_live=%d spawned=%d debris_script=%.2fms stages=%d worst_stage=%.2fms carve=%.2fms collapse_worst=%.2fms tile_rebuild=%.2fms support=%.2fms op=%s spawn=%.2fms impact=%.2fms" % [
		_world.destroyed_total - cells_before, _world.collapsed_total - dropped_before,
		int(_debris.call("live_count")), int(_debris.call("spawned_count")),
		float(_debris.call("worst_ms")),
		int(strike.call("stages_done")) if strike != null else 0,
		float(strike.call("worst_stage_ms")) if strike != null else 0.0,
		float(strike.call("worst_carve_ms")) if strike != null else 0.0,
		float(collapse.call("worst_frame_ms")),
		float(VoxelChunk.max_rebuild_usec) / 1000.0,
		float(_world.last_support_usec) / 1000.0,
		str(_debris.call("worst_op")),
		float(_debris.call("worst_spawn_ms")),
		float(_debris.call("worst_impact_ms")),
	])
	quit(0)
