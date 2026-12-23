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
var _failed := false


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
	var dust_before := int((_world.call("look_stats") as Dictionary)["dust"])
	var dust_calls_before := int(_collapse.call("dust_calls"))
	# Let the first-time launcher equip finish before the window opens. The
	# engine delta of that setup frame would otherwise show up as frame 0 and
	# read as a 40-49 ms collapse spike.
	await create_timer(0.05).timeout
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
	var reb: Dictionary = _world.call("rebar_stats")
	print("COLLAPSE_REBAR: peak=%d held=%d dropped=%d region_solid=%d cap=%d" % [
		int(reb.get("peak", 0)), int(reb.get("held", 0)), int(reb.get("dropped", 0)),
		int(reb.get("region_solid", 0)), int(reb.get("region_cap", 0)),
	])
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
	# Let the last pieces come down, then report how the real collapse debris
	# rests: live/settled/merged, engine sleep, slow awake bodies and how low
	# any body got (a body below the road would have tunnelled).
	await create_timer(3.0).timeout
	var active: Array = _debris.get("_active")
	var sleeping := 0
	var frozen := 0
	var settled_active := 0
	var moving := 0
	var unsettled := 0
	var max_speed := 0.0
	var max_spin := 0.0
	var min_y := 999.0
	var tunneled := 0
	for item in active:
		var body := item as RigidBody3D
		if body == null or not is_instance_valid(body) or not bool(body.get_meta("active", false)):
			continue
		var pos := body.global_position
		if pos.is_finite():
			min_y = minf(min_y, pos.y)
			if pos.y < float(_debris.call("lost_below_y")):
				tunneled += 1
		var settled := bool(body.get_meta("settled", false))
		if body.sleeping:
			sleeping += 1
		if body.freeze:
			frozen += 1
		if settled:
			settled_active += 1
		if settled or body.freeze:
			continue
		unsettled += 1
		var speed := body.linear_velocity.length()
		var spin := body.angular_velocity.length()
		max_speed = maxf(max_speed, speed)
		max_spin = maxf(max_spin, spin)
		if speed > 0.05 or spin > 0.2:
			moving += 1
	print("COLLAPSE_DEBRIS: live=%d spawned=%d settled_total=%d merged=%d heap_pieces=%d sleeping=%d frozen=%d settled_active=%d unsettled=%d moving=%d max_speed=%.3f max_spin=%.3f min_y=%.3f tunneled=%d released_fell=%d released_stuck=%d sleep_settled=%d wedge_settled=%d peak_speed=%.1f" % [
		int(_debris.call("live_count")), int(_debris.call("spawned_count")), int(_debris.call("settled_count")),
		int(_debris.call("merged_count")), int(_debris.call("heap_pieces")), sleeping, frozen,
		settled_active, unsettled, moving, max_speed, max_spin, min_y, tunneled,
		int(_debris.call("fell_released_count")), int(_debris.call("stuck_released_count")),
		int(_debris.call("sleep_settled_count")), int(_debris.call("wedge_settled_count")),
		float(_debris.call("peak_speed_seen")),
	])
	if unsettled > 0:
		push_error("collapse: %d live bodies are still unsettled after the tail" % unsettled)
		_failed = true
	if tunneled > 0 or min_y < float(_debris.call("lost_below_y")):
		push_error("collapse: %d bodies rest below the road (min_y=%.3f)" % [tunneled, min_y])
		_failed = true
	if float(_debris.call("peak_speed_seen")) > 60.0:
		push_error("collapse: a piece reached %.1f m/s, the speed cap is not holding" % float(_debris.call("peak_speed_seen")))
		_failed = true
	# Real collapse dust: the collapse path itself must call dust_area at the
	# front that fell, and the world must show new dust cells after the fall.
	# This is not a direct dust_area call from the test.
	var dust_calls := int(_collapse.call("dust_calls")) - dust_calls_before
	var dust_after := int((_world.call("look_stats") as Dictionary)["dust"])
	var dust_centre: Vector3 = _collapse.call("last_dust_centre")
	print("COLLAPSE_DUST: calls=%d world_dust_before=%d world_dust_after=%d centre=%.1f,%.1f,%.1f" % [
		dust_calls, dust_before, dust_after, dust_centre.x, dust_centre.y, dust_centre.z,
	])
	if dust_calls <= 0:
		push_error("collapse: the real collapse path made no dust_area call")
		_failed = true
	if dust_after <= dust_before:
		push_error("collapse: world dust cells did not grow during the collapse (%d -> %d)" % [dust_before, dust_after])
		_failed = true
	if not dust_centre.is_finite() or dust_centre.length_squared() < 0.01:
		push_error("collapse: no finite collapse front centre for the dust")
		_failed = true
	print("COLLAPSE_RESULT: %s" % ("OK" if not _failed else "FAIL"))
	quit(1 if _failed else 0)
