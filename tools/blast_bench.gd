extends SceneTree

## One heavy blast in one step, for a before/after frame-time number.
## Run: godot --headless --path . --script res://tools/blast_bench.gd
## The same event is used for the before and after build, so the number is
## comparable. It is CPU-side only: the VM has no GPU.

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
	var started := Time.get_ticks_usec()
	var result := world.destroy_sphere(Vector3(34.0, 1.5, 34.0), 12.0)
	var carve := float(Time.get_ticks_usec() - started) / 1000.0
	if int(result["count"]) > 0:
		debris.call("spawn_rubble", result["positions"], result["materials"], Vector3(34.0, 1.5, 34.0))
		debris.call("shockwave", Vector3(34.0, 1.5, 34.0), 24.0, 30.0)
	BlastFX.spawn(_main, Vector3(34.0, 1.5, 34.0), "c4")
	_measuring = true
	await create_timer(5.0).timeout
	_measuring = false
	_deltas.sort()
	var p95 := 0.0
	if not _deltas.is_empty():
		p95 = _deltas[mini(_deltas.size() - 1, int(float(_deltas.size()) * 0.95))]
	var total := 0.0
	for d in _deltas:
		total += d
	var mean := total / float(maxi(1, _deltas.size()))
	print("BLAST_BENCH: cells=%d carve_ms=%.2f worst_frame=%.2fms p95=%.2fms mean=%.2fms frames=%d live=%d spawned=%d spawn=%.2fms" % [
		int(result["count"]), carve, _worst * 1000.0, p95 * 1000.0, mean * 1000.0,
		_deltas.size(), int(debris.call("live_count")), int(debris.call("spawned_count")),
		float(debris.call("worst_spawn_ms")),
	])
	quit(0)
