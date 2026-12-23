extends SceneTree

## Piece 12: measures the first and second shot of each weapon in one session:
## the frame that fires it and the worst frame until its effect has played.
## FrameProfiler buckets split script work from host wait. The second shot is
## the warm reference, so the first-minus-warm difference names any first-use
## cost (shader compile, scene load, pool warm) worth prewarming.
##
## Run: godot --headless --path . --script res://tools/first_shot_test.gd

const SPOT := Vector3(22.0, 1.3, 12.0)
const YAW := PI
const WINDOW := 2.6
const NAMES := ["hammer", "rocket", "c4", "nuke", "sonic", "cluster", "grenade", "singularity", "torpedo"]

var _main: Node
var _player: CharacterBody3D
var _weapons: Node3D
var _started := false


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	current_scene = _main
	FrameProfiler.attach_probes(_main)
	_player = _main.get_node("Player") as CharacterBody3D


func _process(delta: float) -> bool:
	FrameProfiler.on_process(delta)
	if not _started:
		_started = true
		_run()
	return false


func _teleport() -> void:
	_player.global_position = SPOT
	_player.velocity = Vector3.ZERO
	_player.rotation = Vector3(0.0, YAW, 0.0)
	_player.set("_pitch", 0.0)


func _raw(frame: Dictionary) -> String:
	var buckets: Dictionary = frame["buckets"]
	var parts: Array[String] = []
	for key in FrameProfiler.BUCKETS:
		if buckets.has(key) and int(buckets[key]) > 0:
			parts.append("%s=%.2f" % [String(key), float(buckets[key]) / 1000.0])
	return " ".join(parts)


func _shoot(w: int, shot: int) -> Dictionary:
	_main.call("reset_map")
	await create_timer(0.30).timeout
	_weapons.call("reset_all")
	_teleport()
	await create_timer(0.20).timeout
	_weapons.call("set_active", w)
	await create_timer(0.08).timeout
	var cal := FrameProfiler.calibrate(120000, 5)
	FrameProfiler.start_measure()
	await create_timer(0.05).timeout
	var fire_idx := FrameProfiler._frame_index
	_weapons.call("fire")
	var fire_idx2 := FrameProfiler._frame_index
	if w == 2:
		await create_timer(0.25).timeout
		_weapons.call("detonate_c4")
	await create_timer(WINDOW).timeout
	var frames := FrameProfiler.stop_measure()
	var fire_frame: Dictionary = {}
	var worst_script_frame: Dictionary = {}
	var worst_wall_frame: Dictionary = {}
	var worst_script := 0.0
	var worst_wall := 0.0
	var worst_delta := 0.0
	for frame in frames:
		var split := FrameProfiler.wall_split(frame)
		var script_ms := float(split["script_ms"])
		var wall_ms := float(frame["wall_ms"])
		if script_ms > worst_script:
			worst_script = script_ms
			worst_script_frame = frame
		if wall_ms > worst_wall:
			worst_wall = wall_ms
			worst_wall_frame = frame
		worst_delta = maxf(worst_delta, float(frame["ms"]))
		if int(frame["index"]) == fire_idx or int(frame["index"]) == fire_idx2:
			if fire_frame.is_empty() or script_ms > float(FrameProfiler.wall_split(fire_frame)["script_ms"]):
				fire_frame = frame
	if fire_frame.is_empty() or float(FrameProfiler.wall_split(fire_frame)["script_ms"]) <= 0.0:
		push_error("first_shot: weapon %d shot %d did not fire in the measured window" % [w + 1, shot])
	var fire_split := FrameProfiler.wall_split(fire_frame) if not fire_frame.is_empty() else {"script_ms": 0.0, "host_wait_ms": 0.0}
	var script_split := FrameProfiler.wall_split(worst_script_frame) if not worst_script_frame.is_empty() else {"host_wait_ms": 0.0}
	print("FIRST_SHOT weapon=%d name=%s shot=%d fire_wall=%.2f fire_script=%.2f fire_host=%.2f worst_script=%.2f worst_script_host=%.2f worst_wall=%.2f worst_delta=%.2f cal_min=%.2f cal_med=%.2f cal_max=%.2f" % [
		w + 1, str(NAMES[w]), shot, float(fire_frame.get("wall_ms", 0.0)), float(fire_split["script_ms"]),
		float(fire_split["host_wait_ms"]), worst_script, float(script_split["host_wait_ms"]), worst_wall, worst_delta,
		float(cal["min_ms"]), float(cal["median_ms"]), float(cal["max_ms"]),
	])
	if shot == 0 and not worst_script_frame.is_empty():
		print("FIRST_SHOT_SCRIPT_RAW weapon=%d frame=%d wall=%.2f ms=%.2f %s" % [
			w + 1, int(worst_script_frame.get("index", -1)), float(worst_script_frame["wall_ms"]),
			float(worst_script_frame["ms"]), _raw(worst_script_frame),
		])
	return {"fire_script": float(fire_split["script_ms"]), "worst_script": worst_script, "fire_wall": float(fire_frame.get("wall_ms", 0.0)), "worst_wall": worst_wall}


func _run() -> void:
	await create_timer(0.45).timeout
	_weapons = _player.get_node("Head/Camera/Weapons") as Node3D
	BlastFX.quality = 1
	for w in 9:
		var first := await _shoot(w, 0)
		var warm := await _shoot(w, 1)
		print("FIRST_SHOT_DIFF weapon=%d name=%s fire_script_delta=%.2f worst_script_delta=%.2f fire_wall_delta=%.2f worst_wall_delta=%.2f" % [
			w + 1, str(NAMES[w]), float(first["fire_script"]) - float(warm["fire_script"]),
			float(first["worst_script"]) - float(warm["worst_script"]),
			float(first["fire_wall"]) - float(warm["fire_wall"]), float(first["worst_wall"]) - float(warm["worst_wall"]),
		])
	print("FIRST_SHOT_DONE")
	quit(0)
