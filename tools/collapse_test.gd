extends SceneTree

## Focused check: cuts the base of the apartment with rockets and reports the
## collapse size and the worst frame.

var _main: Node
var _player: CharacterBody3D
var _weapons: Node3D
var _world: VoxelWorld
var _collapse: Node
var _debris: Node

var _started := false
var _t := 0.0
var _max_delta := 0.0
var _deltas: Array[float] = []
var _measuring := false


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	current_scene = _main


func _process(delta: float) -> bool:
	if _measuring:
		_max_delta = maxf(_max_delta, delta)
		_deltas.append(delta)
	_t += delta
	if not _started and _t > 0.4:
		_started = true
		_run()
	return false


func _run() -> void:
	_player = _main.get_node("Player")
	_weapons = _player.get_node("Head/Camera/Weapons")
	_world = _main.get_node("VoxelWorld")
	_collapse = _main.get_node("Collapse")
	_debris = _main.get_node("Debris")

	var sides := [
		{"pos": Vector3(18.0, 1.3, 14.6), "yaw": PI, "right": Vector3(1.0, 0.0, 0.0)},
		{"pos": Vector3(18.0, 1.3, 41.4), "yaw": 0.0, "right": Vector3(1.0, 0.0, 0.0)},
		{"pos": Vector3(6.6, 1.3, 28.0), "yaw": -PI / 2.0, "right": Vector3(0.0, 0.0, 1.0)},
		{"pos": Vector3(29.4, 1.3, 28.0), "yaw": PI / 2.0, "right": Vector3(0.0, 0.0, 1.0)},
	]
	_weapons.call("set_active", 1)
	var before := _world.collapsed_total
	_max_delta = 0.0
	_measuring = true
	for side in sides:
		for k in 4:
			_player.global_position = side["pos"] + side["right"] * ((k - 1.5) * 4.0)
			_player.velocity = Vector3.ZERO
			_player.rotation = Vector3(0.0, side["yaw"], 0.0)
			await create_timer(0.15).timeout
			_weapons.call("fire")
			await create_timer(1.2).timeout
	await create_timer(6.0).timeout
	_measuring = false
	_deltas.sort()
	var p95: float = _deltas[mini(_deltas.size() - 1, int(float(_deltas.size()) * 0.95))] if not _deltas.is_empty() else 0.0
	var total := 0.0
	for d in _deltas:
		total += d
	var mean: float = total / float(maxi(1, _deltas.size()))
	print("COLLAPSE: fell=%d worst_pass=%.2fms worst_frame=%.2fms p95=%.2fms mean=%.2fms frames=%d debris=%d spawned=%d tile_rebuild=%.2fms avg=%.2fms n=%d debris_script=%.2fms" % [
		_world.collapsed_total - before,
		float(_collapse.call("worst_frame_ms")),
		_max_delta * 1000.0,
		p95 * 1000.0,
		mean * 1000.0,
		_deltas.size(),
		int(_debris.call("live_count")),
		int(_debris.call("spawned_count")),
		float(VoxelChunk.max_rebuild_usec) / 1000.0,
		float(VoxelChunk.total_rebuild_usec) / float(maxi(1, VoxelChunk.rebuild_count)) / 1000.0,
		VoxelChunk.rebuild_count,
		float(_debris.call("worst_ms")),
	])
	print("COLLAPSE_BREAKDOWN: support=%.2fms collect=%.2fms group=%.2fms" % [
		float(_world.last_support_usec) / 1000.0,
		float(_world.last_collect_usec) / 1000.0,
		float(_world.last_group_usec) / 1000.0,
	])
	quit(0)
