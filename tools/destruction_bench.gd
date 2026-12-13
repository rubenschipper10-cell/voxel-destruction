extends SceneTree

## One bench for the destruction chain: time from a cut to the first piece that
## moves, then frame cost for a tanker, a nuke and a full house collapse.
## Run: godot --headless --path . --script res://tools/destruction_bench.gd
## The same events are used before and after the rework, so the numbers match.

var _main: Node
var _world: VoxelWorld
var _debris: Node
var _collapse: Node
var _props: Node
var _player: CharacterBody3D
var _weapons: Node3D

var _t := 0.0
var _started := false
var _measuring := false
var _worst := 0.0
var _deltas: Array[float] = []

var _reaction_start := 0
var _reaction_ms := -1.0
var _reaction_frames := 0
var _spawn_seen_ms := -1.0
var _react := false


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	current_scene = _main


func _process(delta: float) -> bool:
	_t += delta
	if _measuring:
		_worst = maxf(_worst, delta)
		_deltas.append(delta)
	if _react and _reaction_start > 0:
		_reaction_frames += 1
		if _spawn_seen_ms < 0.0 and int(_debris.call("spawned_count")) > 0:
			_spawn_seen_ms = _since_start()
		if _reaction_ms < 0.0 and _first_moving():
			_reaction_ms = _since_start()
	if not _started and _t > 0.8:
		_started = true
		_run()
	return false


func _since_start() -> float:
	return float(Time.get_ticks_usec() - _reaction_start) / 1000.0


func _first_moving() -> bool:
	var active: Array = _debris.get("_active")
	for body in active:
		if not is_instance_valid(body):
			continue
		if body.freeze:
			continue
		if body.linear_velocity.length() > 0.02 or body.angular_velocity.length() > 0.10:
			return true
	return false


func _run() -> void:
	_world = _main.get_node("VoxelWorld")
	_debris = _main.get_node("Debris")
	_collapse = _main.get_node("Collapse")
	_props = _main.get_node("Props")
	_player = _main.get_node("Player")
	_weapons = _player.get_node("Head/Camera/Weapons")

	await _reaction_profile()
	await _tanker_profile()
	await _nuke_profile()
	await _house_profile()
	await _wait_for_silence()

	print("DESTRUCTION_DONE")
	quit(0)


## After the last big fall, wait until the debris manager reports silence and
## print the time from the last impact to it.
func _wait_for_silence() -> void:
	for i in 100:
		if _debris.has_method("impact_to_silence_ms"):
			var ms := float(_debris.call("impact_to_silence_ms"))
			if ms > 0.0:
				print("DESTRUCTION_SILENCE: last_impact_to_silence=%.0fms voices_busy=0" % ms)
				return
		await create_timer(0.2).timeout
	print("DESTRUCTION_SILENCE: none (debris still moving after 20 s)")


func _reset() -> void:
	_main.call("reset_map")
	await create_timer(1.0).timeout


func _profile_begin() -> void:
	_deltas.clear()
	_worst = 0.0
	_measuring = true


func _profile_end(name: String) -> void:
	_measuring = false
	_deltas.sort()
	var p95 := 0.0
	if not _deltas.is_empty():
		p95 = _deltas[mini(_deltas.size() - 1, int(float(_deltas.size()) * 0.95))]
	var total := 0.0
	for d in _deltas:
		total += d
	var mean := total / float(maxi(1, _deltas.size()))
	var silence := "n/a"
	if _debris.has_method("impact_to_silence_ms"):
		silence = "%.0f" % float(_debris.call("impact_to_silence_ms"))
	print("DESTRUCTION: profile=%s worst=%.2fms p95=%.2fms mean=%.2fms frames=%d first_move=%.0fms spawn=%.0fms fell=%d made=%d live=%d rebuild=%.2fms silence=%s" % [
		name, _worst * 1000.0, p95 * 1000.0, mean * 1000.0, _deltas.size(),
		_reaction_ms, _spawn_seen_ms, _world.collapsed_total,
		int(_debris.call("spawned_count")), int(_debris.call("live_count")),
		float(VoxelChunk.max_rebuild_usec) / 1000.0, silence,
	])


func _start_reaction() -> void:
	_reaction_ms = -1.0
	_spawn_seen_ms = -1.0
	_reaction_frames = 0
	_debris.call("reset_all")
	_reaction_start = Time.get_ticks_usec()
	_react = true


func _reaction_profile() -> void:
	await _reset()
	_profile_begin()
	_start_reaction()
	# A rocket-sized hole at the base of the apartment south wall. The support
	# map must fail the wall above and rubble must move, without a timer.
	_world.destroy_sphere(Vector3(20.0, 1.2, 17.2), 2.2)
	await create_timer(2.5).timeout
	_react = false
	_reaction_start = 0
	_profile_end("reaction")
	await _reset()


func _tanker_profile() -> void:
	_profile_begin()
	var tanker := _props.get_node_or_null("Prop_tanker")
	if tanker != null:
		_props.call("explode_prop", tanker)
	await create_timer(5.0).timeout
	_profile_end("tanker")
	await _reset()


func _nuke_profile() -> void:
	_player.global_position = Vector3(52.0, 1.3, 52.0)
	_player.velocity = Vector3.ZERO
	_player.rotation = Vector3(0.0, 0.0, 0.0)
	_weapons.call("set_active", 3)
	await create_timer(0.3).timeout
	_profile_begin()
	_start_reaction()
	_weapons.call("fire")
	await create_timer(6.0).timeout
	_react = false
	_profile_end("nuke")
	await _reset()


func _house_profile() -> void:
	var sides := [
		{"pos": Vector3(18.0, 1.3, 14.6), "yaw": PI, "right": Vector3(1.0, 0.0, 0.0)},
		{"pos": Vector3(18.0, 1.3, 41.4), "yaw": 0.0, "right": Vector3(1.0, 0.0, 0.0)},
		{"pos": Vector3(6.6, 1.3, 28.0), "yaw": -PI / 2.0, "right": Vector3(0.0, 0.0, 1.0)},
		{"pos": Vector3(29.4, 1.3, 28.0), "yaw": PI / 2.0, "right": Vector3(0.0, 0.0, 1.0)},
	]
	_weapons.call("set_active", 1)
	await create_timer(0.25).timeout
	_profile_begin()
	_start_reaction()
	for side in sides:
		for k in 4:
			_player.global_position = side["pos"] + side["right"] * ((k - 1.5) * 4.0)
			_player.velocity = Vector3.ZERO
			_player.rotation = Vector3(0.0, side["yaw"], 0.0)
			await create_timer(0.15).timeout
			_weapons.call("fire")
			await create_timer(1.2).timeout
	_react = false
	await create_timer(8.0).timeout
	_profile_end("house")
