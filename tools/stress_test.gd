extends SceneTree

## Whole-map stress check: blows up the street, sets it on fire and drops
## several thousand cells, then reports the worst frame under load.
## Run: godot --headless --path . --script res://tools/stress_test.gd

var _main: Node
var _t := 0.0
var _started := false
var _measuring := false
var _worst := 0.0
var _deltas: Array[float] = []


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	current_scene = _main


func _process(delta: float) -> bool:
	_t += delta
	if _measuring:
		_worst = maxf(_worst, delta)
		_deltas.append(delta)
	if not _started and _t > 0.6:
		_started = true
		_run()
	return false


func _run() -> void:
	var world := _main.get_node("VoxelWorld") as VoxelWorld
	var debris := _main.get_node("Debris")
	var props := _main.get_node("Props")
	var fire := _main.get_node("Fire")
	var collapse := _main.get_node("Collapse")

	_measuring = true
	var spots := [
		Vector3(12.0, 1.5, 18.0), Vector3(20.0, 1.5, 34.0), Vector3(30.0, 1.5, 12.0),
		Vector3(46.0, 1.5, 20.0), Vector3(47.0, 1.5, 32.0), Vector3(52.0, 1.5, 55.0),
		Vector3(34.0, 1.5, 50.0), Vector3(20.0, 1.5, 52.0), Vector3(58.0, 1.5, 42.0),
		Vector3(36.0, 1.5, 20.0), Vector3(56.0, 1.5, 30.0), Vector3(60.0, 1.5, 60.0),
	]
	for p in spots:
		var result := world.destroy_sphere(p, 2.4)
		if debris != null and int(result["count"]) > 0:
			debris.call("spawn_rubble", result["positions"], result["materials"], p)
			debris.call("shockwave", p, 9.0, 14.0)
		props.call("damage", p, 6.0, 1.0)
		fire.call("ignite", p, 3.0)
		await create_timer(0.20).timeout
	# Cut the bases of four buildings so a lot of structure comes down.
	for base in [Vector3(18.0, 2.0, 18.0), Vector3(26.0, 2.0, 30.0), Vector3(36.0, 2.0, 21.0), Vector3(47.0, 2.0, 37.0), Vector3(50.0, 2.0, 12.0)]:
		var cut := world.destroy_cylinder(base, 1.6, 3.0, 1.0)
		if debris != null and int(cut["count"]) > 0:
			debris.call("spawn_rubble", cut["positions"], cut["materials"], base)
		await create_timer(0.35).timeout
	# Fires and collapses get eight seconds with no new input.
	await create_timer(8.0).timeout
	_measuring = false

	_deltas.sort()
	var p95 := 0.0
	if not _deltas.is_empty():
		p95 = _deltas[mini(_deltas.size() - 1, int(float(_deltas.size()) * 0.95))]
	var total := 0.0
	for d in _deltas:
		total += d
	var mean := total / float(maxi(1, _deltas.size()))
	print("STRESS: worst_frame=%.2fms p95=%.2fms mean=%.2fms frames=%d debris_live=%d debris_spawned=%d collapsed=%d moved=%d burning=%d" % [
		_worst * 1000.0, p95 * 1000.0, mean * 1000.0, _deltas.size(),
		int(debris.call("live_count")), int(debris.call("spawned_count")),
		world.collapsed_total, int(props.call("moved_count")), int(fire.call("burning_count")),
	])
	print("STRESS: worst_collapse_pass=%.2fms" % float(collapse.call("worst_frame_ms")))
	quit(0)
