extends SceneTree

## One heavy blast per graphics preset, for a before/after frame-time number.
## Run: godot --headless --path . --script res://tools/blast_bench.gd
## The same event is used for the before and after build, so the numbers are
## comparable. It is CPU-side only: the VM has no GPU.

const PRESETS := [0, 1, 2, 3]
const PRESET_NAMES := ["LOW", "MEDIUM", "HIGH", "ULTRA"]
const SPOT := Vector3(34.0, 1.5, 34.0)
const DURATION := 5.0
const SETTLE := 0.6

var _main: Node
var _t := 0.0
var _index := 0
var _state := "init"
var _measuring := false
var _worst := 0.0
var _deltas: Array[float] = []
var _cells := 0
var _carve := 0.0


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	current_scene = _main


func _process(delta: float) -> bool:
	_t += delta
	if _measuring:
		_worst = maxf(_worst, delta)
		_deltas.append(delta)
		if _t >= DURATION:
			_finish()
		return false
	if (_state == "init" or _state == "wait") and _t >= SETTLE:
		_begin()
	return false


func _begin() -> void:
	_state = "run"
	_measuring = true
	_t = 0.0
	_worst = 0.0
	_deltas.clear()
	var q := int(PRESETS[_index])
	BlastFX.quality = q
	var world := _main.get_node("VoxelWorld") as VoxelWorld
	var debris := _main.get_node("Debris")
	var started := Time.get_ticks_usec()
	var result := world.destroy_sphere(SPOT, 12.0)
	_carve = float(Time.get_ticks_usec() - started) / 1000.0
	_cells = int(result["count"])
	if _cells > 0:
		debris.call("spawn_rubble", result["positions"], result["materials"], SPOT)
		debris.call("shockwave", SPOT, 24.0, 30.0)
	BlastFX.spawn(_main, SPOT, "c4", Vector3.UP, VoxelMaterials.CONCRETE, false)


func _finish() -> void:
	_measuring = false
	_deltas.sort()
	var p95 := 0.0
	if not _deltas.is_empty():
		p95 = _deltas[mini(_deltas.size() - 1, int(float(_deltas.size()) * 0.95))]
	var total := 0.0
	for d in _deltas:
		total += d
	var mean := total / float(maxi(1, _deltas.size()))
	var debris := _main.get_node("Debris")
	print("BLAST_BENCH preset=%s cells=%d carve_ms=%.2f worst_frame=%.2fms p95=%.2fms mean=%.2fms frames=%d live=%d spawned=%d spawn=%.2fms" % [
		PRESET_NAMES[_index], _cells, _carve, _worst * 1000.0, p95 * 1000.0, mean * 1000.0,
		_deltas.size(), int(debris.call("live_count")), int(debris.call("spawned_count")),
		float(debris.call("worst_spawn_ms")),
	])
	_index += 1
	if _index >= PRESETS.size():
		print("BLAST_BENCH_DONE")
		quit(0)
		return
	# Reset the map between presets so debris and effects from one run do not
	# pollute the next one's frame times.
	_main.call("reset_map")
	_state = "wait"
	_t = 0.0
