extends SceneTree

## Piece 15 reset probe: bare reset_map twice in a row with host calibration
## before and after each pair.
var _main: Node


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	current_scene = _main
	call_deferred("_run")


func _cal() -> Dictionary:
	return FrameProfiler.calibrate(120000, 5)


func _fmt(c: Dictionary) -> String:
	return "%.2f-%.2f-%.2f" % [float(c["min_ms"]), float(c["median_ms"]), float(c["max_ms"])]


func _run() -> void:
	for _i in 4:
		await process_frame
	var world: Node = _main.get_node("VoxelWorld")
	var first := _cal()
	print("HOST_CALIBRATION: min=%.2fms median=%.2fms max=%.2fms" % [
		float(first["min_ms"]), float(first["median_ms"]), float(first["max_ms"])])
	for round_i in range(1, 5):
		var before := _cal()
		var t1 := Time.get_ticks_usec()
		world.call("reset_map")
		var ms1 := float(Time.get_ticks_usec() - t1) / 1000.0
		var t2 := Time.get_ticks_usec()
		world.call("reset_map")
		var ms2 := float(Time.get_ticks_usec() - t2) / 1000.0
		var after := _cal()
		print("RESET_ROUND rep=%d cal_before=%s reset1_ms=%.1f reset2_ms=%.1f cal_after=%s" % [
			round_i, _fmt(before), ms1, ms2, _fmt(after)])
	print("RESET_PROBE_DONE")
	quit(0)
