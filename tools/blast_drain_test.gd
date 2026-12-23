extends SceneTree

## Piece 13 leftover check: watch the heavy blast queue drain under the
## LIVE_SOFT_CAP. Uses the same MEDIUM c4 blast as frame_budget_test and prints
## pending groups, live bodies and peak live at 5 s, 8 s and 12 s.
##   godot --headless --path . --script res://tools/blast_drain_test.gd -- --runs 2

const SPOT := Vector3(34.0, 1.5, 34.0)
const SAMPLES := [5.0, 8.0, 12.0]

var _main: Node
var _world: VoxelWorld
var _debris: Node
var _reps := 2
var _rep := 0
var _running := false
var _wait_t := -0.5
var _failed := false


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		if String(args[i]) == "--runs" and i + 1 < args.size():
			_reps = maxi(1, int(String(args[i + 1])))
			i += 2
			continue
		i += 1
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	current_scene = _main
	_world = _main.get_node("VoxelWorld") as VoxelWorld
	_debris = _main.get_node("Debris")


func _process(delta: float) -> bool:
	if _running:
		return false
	if _rep >= _reps:
		print("BLAST_DRAIN_DONE failed=%s" % str(_failed))
		quit(1 if _failed else 0)
		return false
	_wait_t += delta
	if _wait_t >= 0.0:
		_wait_t = 0.0
		_running = true
		_run_rep()
	return false


func _pending_count() -> int:
	var pending = _debris.get("_pending")
	return pending.size() if pending != null else 0


func _run_rep() -> void:
	_main.call("reset_map")
	BlastFX.quality = 1
	await create_timer(0.5).timeout
	_debris.call("reset_all")
	await create_timer(0.15).timeout
	var result := _world.destroy_sphere(SPOT, 12.0)
	var cells := int(result["count"])
	if cells > 0:
		_debris.call("spawn_rubble", result["positions"], result["materials"], SPOT)
		_debris.call("shockwave", SPOT, 24.0, 30.0)
	BlastFX.spawn(_main, SPOT, "c4", Vector3.UP, VoxelMaterials.CONCRETE, false)
	var started := Time.get_ticks_msec()
	var text := ""
	var last := 0.0
	for t in SAMPLES:
		await create_timer(float(t) - last).timeout
		last = float(t)
		text += " t%.0f:pending=%d,live=%d" % [float(t), _pending_count(), int(_debris.call("live_count"))]
	print("BLAST_DRAIN rep=%d cells=%d peak_live=%d peak_pending=%d made=%d settled=%d merged=%d%s wall_ms=%d" % [
		_rep + 1, cells, int(_debris.call("peak_live_count")), int(_debris.call("peak_pending_count")),
		int(_debris.call("rubble_made")), int(_debris.call("settled_count")), int(_debris.call("merged_count")),
		text, Time.get_ticks_msec() - started,
	])
	_rep += 1
	_running = false
	_wait_t = -0.15
