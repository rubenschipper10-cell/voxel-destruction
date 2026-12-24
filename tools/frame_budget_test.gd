extends SceneTree

## Piece 9 frame budget tool. Profiles the collapse, smoke, blast and nuke
## cases and prints a per-system breakdown of the worst frame (and the 10 worst
## frames of each run), plus a fixed-cost CPU calibration loop from the same
## run so host load can be separated from our code.
##
## Run all four cases once:
##   godot --headless --path . --script res://tools/frame_budget_test.gd
## Five runs per case (the host-load proof), one case at a time:
##   godot --headless --path . --script res://tools/frame_budget_test.gd -- --case collapse --runs 5
## Add --slow to force the slow-host path (even on a clean host) and print
## slow=true/false plus the collision/debris pacing skip counts.
## Cases: collapse, smoke, blast, nuke, all. Default: all, 5 runs.
##
## The smoke case runs the smoke_test full-collapse shot list (16 rockets at
## the four apartment walls, 6 s tail) from a clean map with the debris field
## reset, like smoke_test does before its full-collapse section.

const SIDES := [
	{"pos": Vector3(18.0, 1.3, 14.6), "yaw": PI, "right": Vector3(1.0, 0.0, 0.0)},
	{"pos": Vector3(18.0, 1.3, 41.4), "yaw": 0.0, "right": Vector3(1.0, 0.0, 0.0)},
	{"pos": Vector3(6.6, 1.3, 28.0), "yaw": -PI / 2.0, "right": Vector3(0.0, 0.0, 1.0)},
	{"pos": Vector3(29.4, 1.3, 28.0), "yaw": PI / 2.0, "right": Vector3(0.0, 0.0, 1.0)},
]
const SPOT := Vector3(34.0, 1.5, 34.0)
const COLLAPSE_TAIL := 6.0
const BLAST_DURATION := 5.0
const NUKE_DURATION := 5.0
const ALL_CASES := ["collapse", "smoke", "blast", "nuke"]
const CAL_ITERATIONS := 120000
const CAL_TRIALS := 5

var _main: Node
var _player: CharacterBody3D
var _weapons: Node3D
var _world: VoxelWorld
var _debris: Node
var _collapse: Node

var _cases: Array[String] = []
var _reps := 5
var _case_idx := 0
var _rep_idx := 0
var _running := false
var _measuring := false
var _wait_t := -0.5
var _case_results: Array[Dictionary] = []
var _failed := false
var _force_slow := false
## --fire keeps a big warehouse fire burning through the blast and collapse
## cases, so the budget includes a live fire (Piece 33).
var _with_fire := false
var _fire_case := false
var _fire_node: Node
var _fire_feed_t := 0.0


func _initialize() -> void:
	_parse_args()
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	current_scene = _main
	FrameProfiler.attach_probes(_main)
	_player = _main.get_node("Player") as CharacterBody3D
	_world = _main.get_node("VoxelWorld") as VoxelWorld
	_debris = _main.get_node("Debris")
	_collapse = _main.get_node("Collapse")


func _parse_args() -> void:
	var wanted := "all"
	var reps := 5
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		var arg := String(args[i])
		if arg == "--case" and i + 1 < args.size():
			wanted = String(args[i + 1])
			i += 2
			continue
		if arg == "--runs" and i + 1 < args.size():
			reps = maxi(1, int(String(args[i + 1])))
			i += 2
			continue
		if arg == "--slow":
			_force_slow = true
			i += 1
			continue
		if arg == "--fire":
			_with_fire = true
			i += 1
			continue
		if arg.begins_with("--case="):
			wanted = arg.substr(7)
		elif arg.begins_with("--runs="):
			reps = maxi(1, int(arg.substr(7)))
		i += 1
	_reps = reps
	if wanted == "all":
		for name in ALL_CASES:
			_cases.append(String(name))
	elif ALL_CASES.has(wanted):
		_cases.append(wanted)
	else:
		push_error("frame_budget: unknown case %s (use collapse, smoke, blast, nuke or all)" % wanted)
		_failed = true


func _process(delta: float) -> bool:
	FrameProfiler.on_process(delta)
	if _failed:
		quit(1)
		return false
	if _running:
		return false
	if _case_idx >= _cases.size():
		print("FRAME_BUDGET_DONE failed=%s" % str(_failed))
		quit(1 if _failed else 0)
		return false
	_wait_t += delta
	if _wait_t >= 0.0:
		_wait_t = 0.0
		_running = true
		_run_rep()
	return false


func _run_rep() -> void:
	var case_name: String = _cases[_case_idx]
	if _weapons == null:
		_weapons = _player.get_node("Head/Camera/Weapons") as Node3D
	# Every repetition starts from the same clean map and quality preset.
	_main.call("reset_map")
	BlastFX.quality = 1
	await create_timer(0.35).timeout
	_debris.call("reset_stats")
	VoxelChunk.max_rebuild_usec = 0
	VoxelChunk.total_rebuild_usec = 0
	VoxelChunk.rebuild_count = 0
	var cal_before := FrameProfiler.calibrate(CAL_ITERATIONS, CAL_TRIALS)
	if _force_slow:
		FrameProfiler.slow_host = true
	var extra := ""
	if case_name == "collapse" or case_name == "smoke":
		_weapons.call("set_active", 1)
		if case_name == "smoke":
			_debris.call("reset_all")
		_teleport(SIDES[0]["pos"], SIDES[0]["yaw"])
		await create_timer(0.10).timeout
	elif case_name == "blast":
		await create_timer(0.15).timeout
	elif case_name == "nuke":
		_teleport(Vector3(52.0, 1.3, 52.0), 0.0)
		_weapons.call("set_active", 3)
		await create_timer(0.30).timeout

	# Optional live fire for the blast and collapse cases: light the wooden
	# warehouse corner and keep feeding it while the case runs.
	_fire_case = _with_fire and (case_name == "blast" or case_name == "collapse")
	_fire_feed_t = 0.0
	if _fire_case:
		_fire_node = _main.get_node_or_null("Fire")
		_fire_feed()
		await create_timer(0.35).timeout
		extra += " fire=1"
	# Measure: the event and the full tail (same windows as the gate tests).
	FrameProfiler.pace_collision_skips = 0
	FrameProfiler.pace_debris_skips = 0
	FrameProfiler.start_measure()
	_measuring = true
	if case_name == "collapse":
		# The rocket impacts are the frames of interest; 16 shots at the base
		# of the four apartment walls, then a 6 s settle tail.
		for side in SIDES:
			var right: Vector3 = side["right"]
			var yaw: float = side["yaw"]
			for k in 4:
				_teleport(side["pos"] + right * ((k - 1.5) * 4.0), yaw)
				await _wait_fire(0.15)
				_weapons.call("fire")
				await _wait_fire(1.2)
		await _wait_fire(COLLAPSE_TAIL)
	elif case_name == "smoke":
		for side in SIDES:
			var right: Vector3 = side["right"]
			var yaw: float = side["yaw"]
			for k in 4:
				_teleport(side["pos"] + right * ((k - 1.5) * 4.0), yaw)
				await create_timer(0.15).timeout
				_weapons.call("fire")
				await create_timer(1.2).timeout
		await create_timer(COLLAPSE_TAIL).timeout
	elif case_name == "blast":
		# Same heavy blast as blast_bench, MEDIUM quality (preset 1).
		var started := Time.get_ticks_usec()
		var result := _world.destroy_sphere(SPOT, 12.0)
		var carve_ms := float(Time.get_ticks_usec() - started) / 1000.0
		var cells := int(result["count"])
		if cells > 0:
			_debris.call("spawn_rubble", result["positions"], result["materials"], SPOT)
			_debris.call("shockwave", SPOT, 24.0, 30.0)
		BlastFX.spawn(_main, SPOT, "c4", Vector3.UP, VoxelMaterials.CONCRETE, false)
		extra = " cells=%d carve_ms=%.2f fire=%d" % [cells, carve_ms, 1 if _fire_case else 0]
		await _wait_fire(BLAST_DURATION)
	elif case_name == "nuke":
		_weapons.call("fire")
		await create_timer(NUKE_DURATION).timeout
	var frames := FrameProfiler.stop_measure()
	# Frame 0 closes with the engine delta of the frame that started before
	# start_measure(); that delta belongs to the wait before the measurement,
	# not to any work in the measured run. Keep its wall time out of the stats.
	frames = frames.filter(func(entry: Dictionary) -> bool: return int(entry["index"]) > 0)
	_measuring = false
	var cal_after := FrameProfiler.calibrate(CAL_ITERATIONS, CAL_TRIALS)
	if _force_slow:
		FrameProfiler.slow_host = true
	_report_run(case_name, _rep_idx, frames, cal_before, cal_after, extra)
	_rep_idx += 1
	if _rep_idx >= _reps:
		_report_case(case_name)
		_case_idx += 1
		_rep_idx = 0
		_case_results.clear()
	_running = false
	_wait_t = -0.15


func _fire_feed() -> void:
	if not _fire_case or _fire_node == null:
		return
	_fire_feed_t = 0.0
	# The warehouse south-west wall corner: wood on both walls, near the cap
	# on MEDIUM and well stoked on every preset.
	_fire_node.call("ignite", Vector3(9.0, 2.6, 45.0), 3.5)


## Waits the case window; with --fire it re-feeds the fire every 1.2 s.
func _wait_fire(seconds: float) -> void:
	if not _fire_case:
		await create_timer(seconds).timeout
		return
	var left := seconds
	while left > 0.0:
		var step := minf(left, 0.4)
		await create_timer(step).timeout
		left -= step
		_fire_feed_t += step
		if _fire_feed_t >= 1.2:
			_fire_feed()


func _teleport(pos: Vector3, yaw: float) -> void:
	_player.global_position = pos
	_player.velocity = Vector3.ZERO
	_player.rotation = Vector3(0.0, yaw, 0.0)
	_player.set("_pitch", 0.0)


func _ms(frame: Dictionary, key: String) -> float:
	var buckets: Dictionary = frame["buckets"]
	return float(buckets.get(key, 0)) / 1000.0


func _groups(frame: Dictionary) -> Dictionary:
	var groups := {}
	for group_name in FrameProfiler.GROUP_BUCKETS:
		var sum := 0.0
		for bucket in FrameProfiler.GROUP_BUCKETS[group_name]:
			sum += _ms(frame, String(bucket))
		groups[group_name] = sum
	groups["residual"] = float(frame["residual_ms"])
	return groups


func _raw_text(frame: Dictionary) -> String:
	var buckets: Dictionary = frame["buckets"]
	var parts: Array[String] = []
	for key in FrameProfiler.BUCKETS:
		if buckets.has(key) and int(buckets[key]) > 0:
			parts.append("%s=%.2f" % [String(key), float(buckets[key]) / 1000.0])
	return " ".join(parts)


func _group_text(frame: Dictionary) -> String:
	var g := _groups(frame)
	return "carve_remesh=%.2f physics_step=%.2f engine_gap=%.2f physics_script=%.2f body_create=%.2f debris_queue=%.2f dust_vfx=%.2f shader_writes=%.2f script_ticks=%.2f residual=%.2f" % [
		float(g["carve_remesh"]), float(g["physics_step"]), float(g["engine_gap"]), float(g["physics_script"]),
		float(g["body_create"]), float(g["debris_queue"]), float(g["dust_vfx"]),
		float(g["shader_writes"]), float(g["script_ticks"]), float(g["residual"]),
	]


func _top_group(frame: Dictionary) -> String:
	var g := _groups(frame)
	var best_name := "residual"
	var best := float(g["residual"])
	for key in ["carve_remesh", "physics_step", "engine_gap", "physics_script", "body_create", "debris_queue", "dust_vfx", "shader_writes", "script_ticks"]:
		if float(g[key]) > best:
			best = float(g[key])
			best_name = String(key)
	return "%s=%.2f" % [best_name, best]


func _top_text(frame: Dictionary) -> String:
	var g := _groups(frame)
	return "ms=%.2f wall=%.2f carve=%.2f phys_step=%.2f engine_gap=%.2f phys_script=%.2f body=%.2f queue=%.2f vfx=%.2f shader=%.2f ticks=%.2f residual=%.2f" % [
		float(frame["ms"]), float(frame["wall_ms"]), float(g["carve_remesh"]), float(g["physics_step"]),
		float(g["engine_gap"]), float(g["physics_script"]), float(g["body_create"]), float(g["debris_queue"]),
		float(g["dust_vfx"]), float(g["shader_writes"]), float(g["script_ticks"]), float(g["residual"]),
	]


func _report_run(case_name: String, rep: int, frames: Array[Dictionary], cal_before: Dictionary, cal_after: Dictionary, extra: String) -> void:
	if frames.is_empty():
		push_error("frame_budget: %s rep %d recorded no frames" % [case_name, rep + 1])
		_failed = true
		return
	var values: Array[float] = []
	var wall_values: Array[float] = []
	var total := 0.0
	var wall_total := 0.0
	var worst_delta_frame: Dictionary = frames[0]
	var worst_wall_frame: Dictionary = frames[0]
	var phys_steps := 0
	var over16 := 0
	var over33 := 0
	var wall_over33 := 0
	for frame in frames:
		var ms := float(frame["ms"])
		var wall_ms := float(frame["wall_ms"])
		values.append(ms)
		wall_values.append(wall_ms)
		total += ms
		wall_total += wall_ms
		phys_steps += int(frame["phys_steps"])
		if ms > 16.0:
			over16 += 1
		if ms > 33.0:
			over33 += 1
		if wall_ms > 33.0:
			wall_over33 += 1
		if ms > float(worst_delta_frame["ms"]):
			worst_delta_frame = frame
		if wall_ms > float(worst_wall_frame["wall_ms"]):
			worst_wall_frame = frame
	values.sort()
	wall_values.sort()
	var p95 := values[mini(values.size() - 1, int(float(values.size()) * 0.95))]
	var mean := total / float(values.size())
	var wall_p95 := wall_values[mini(wall_values.size() - 1, int(float(wall_values.size()) * 0.95))]
	var wall_mean := wall_total / float(wall_values.size())
	var worst_ms := float(worst_delta_frame["ms"])
	var worst_wall_ms := float(worst_wall_frame["wall_ms"])
	var cal_min := minf(float(cal_before["min_ms"]), float(cal_after["min_ms"]))
	var cal_med := 0.5 * (float(cal_before["median_ms"]) + float(cal_after["median_ms"]))
	var cal_max := maxf(float(cal_before["max_ms"]), float(cal_after["max_ms"]))
	var peak_live := 0
	var peak_pending := 0
	var made := 0
	var settled := 0
	if _debris != null and _debris.has_method("peak_live_count"):
		peak_live = int(_debris.call("peak_live_count"))
		peak_pending = int(_debris.call("peak_pending_count"))
		made = int(_debris.call("rubble_made"))
		settled = int(_debris.call("settled_count"))
	var wall_split := FrameProfiler.wall_split(worst_wall_frame)
	extra = "%s made=%d settled=%d script_ms=%.2f native_physics_ms=%.2f host_wait_ms=%.2f" % [extra, made, settled,
		float(wall_split["script_ms"]), float(wall_split["native_physics_ms"]), float(wall_split["host_wait_ms"])]
	print("FRAME_BUDGET_RUN case=%s rep=%d worst_ms=%.2f worst_wall_ms=%.2f p95_ms=%.2f mean_ms=%.2f p95_wall_ms=%.2f mean_wall_ms=%.2f frames=%d over16=%d over33=%d wall_over33=%d cal_min_ms=%.2f cal_med_ms=%.2f cal_max_ms=%.2f cal_before_min_ms=%.2f cal_after_min_ms=%.2f cal_after_med_ms=%.2f cal_after_max_ms=%.2f phys_steps=%d slow=%s pace_col=%d pace_deb=%d peak_live=%d peak_pending=%d%s" % [
		case_name, rep + 1, worst_ms, worst_wall_ms, p95, mean, wall_p95, wall_mean, values.size(),
		over16, over33, wall_over33, cal_min, cal_med, cal_max,
		float(cal_before["min_ms"]), float(cal_after["min_ms"]), float(cal_after["median_ms"]), float(cal_after["max_ms"]),
		phys_steps, str(FrameProfiler.host_slow()),
		FrameProfiler.pace_collision_skips, FrameProfiler.pace_debris_skips, peak_live, peak_pending, extra,
	])
	# Every frame over 16 ms with the top system, so a cost change can be traced.
	for frame in frames:
		if float(frame["ms"]) > 16.0:
			print("FRAME_BUDGET_OVER16 case=%s rep=%d frame=%d ms=%.2f wall_ms=%.2f top=%s %s" % [
				case_name, rep + 1, int(frame["index"]), float(frame["ms"]), float(frame["wall_ms"]),
				_top_group(frame), _group_text(frame),
			])
	# Every frame over 33 ms with the system that took the time and its share.
	var over_frames: Array[Dictionary] = []
	for frame in frames:
		if float(frame["ms"]) > 33.0:
			over_frames.append(frame)
	for frame in over_frames:
		print("FRAME_BUDGET_OVER33 case=%s rep=%d frame=%d ms=%.2f wall_ms=%.2f top=%s %s" % [
			case_name, rep + 1, int(frame["index"]), float(frame["ms"]), float(frame["wall_ms"]),
			_top_group(frame), _group_text(frame),
		])
	print("FRAME_BUDGET_SPLIT case=%s rep=%d frame=%d wall_ms=%.2f script_ms=%.2f native_physics_ms=%.2f host_wait_ms=%.2f cal_min_ms=%.2f cal_med_ms=%.2f cal_max_ms=%.2f" % [
		case_name, rep + 1, int(worst_wall_frame["index"]), worst_wall_ms,
		float(wall_split["script_ms"]), float(wall_split["native_physics_ms"]), float(wall_split["host_wait_ms"]),
		cal_min, cal_med, cal_max,
	])
	# True wall worst frame: the real hitch (delta can be smoothed by the engine).
	print("FRAME_BUDGET_WORST case=%s rep=%d frame=%d ms=%.2f wall_ms=%.2f sum=%.2f residual=%.2f phys_steps=%d" % [
		case_name, rep + 1, int(worst_wall_frame["index"]), float(worst_wall_frame["ms"]), worst_wall_ms,
		float(worst_wall_frame["sum_ms"]), float(worst_wall_frame["residual_ms"]), int(worst_wall_frame["phys_steps"]),
	])
	print("FRAME_BUDGET_GROUPS case=%s rep=%d %s" % [case_name, rep + 1, _group_text(worst_wall_frame)])
	print("FRAME_BUDGET_RAW case=%s rep=%d %s" % [case_name, rep + 1, _raw_text(worst_wall_frame)])
	# Gate-style worst (largest engine delta) breakdown.
	print("FRAME_BUDGET_DELTA_WORST case=%s rep=%d frame=%d ms=%.2f wall_ms=%.2f sum=%.2f residual=%.2f" % [
		case_name, rep + 1, int(worst_delta_frame["index"]), worst_ms, float(worst_delta_frame["wall_ms"]),
		float(worst_delta_frame["sum_ms"]), float(worst_delta_frame["residual_ms"]),
	])
	print("FRAME_BUDGET_DELTA_GROUPS case=%s rep=%d %s" % [case_name, rep + 1, _group_text(worst_delta_frame)])
	print("FRAME_BUDGET_DELTA_RAW case=%s rep=%d %s" % [case_name, rep + 1, _raw_text(worst_delta_frame)])
	# 10 worst frames of this run, ranked by engine delta (the gate metric).
	var sorted_frames: Array[Dictionary] = frames.duplicate()
	sorted_frames.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["ms"]) > float(b["ms"]))
	for rank in mini(10, sorted_frames.size()):
		var frame: Dictionary = sorted_frames[rank]
		print("FRAME_BUDGET_TOP10 case=%s rep=%d rank=%d frame=%d %s" % [
			case_name, rep + 1, rank + 1, int(frame["index"]), _top_text(frame),
		])
		if rank < 3:
			print("FRAME_BUDGET_TOP10_RAW case=%s rep=%d rank=%d %s" % [
				case_name, rep + 1, rank + 1, _raw_text(frame),
			])
	var entry := {
		"case": case_name,
		"rep": rep + 1,
		"worst_ms": worst_ms,
		"worst_wall_ms": worst_wall_ms,
		"p95_ms": p95,
		"mean_ms": mean,
		"wall_p95_ms": wall_p95,
		"wall_mean_ms": wall_mean,
		"frames": values.size(),
		"cal_min_ms": cal_min,
		"cal_med_ms": cal_med,
		"cal_max_ms": cal_max,
		"wall_script_ms": float(wall_split["script_ms"]),
		"wall_native_ms": float(wall_split["native_physics_ms"]),
		"wall_host_ms": float(wall_split["host_wait_ms"]),
		"worst": worst_wall_frame,
		"worst_delta": worst_delta_frame,
		"over16": over16,
		"over33": over33,
		"wall_over33": wall_over33,
	}
	_case_results.append(entry)


func _median_of(values: Array[float]) -> float:
	if values.is_empty():
		return 0.0
	var copy: Array[float] = values.duplicate()
	copy.sort()
	return copy[copy.size() / 2]


func _report_case(case_name: String) -> void:
	if _case_results.is_empty():
		return
	var worsts: Array[float] = []
	var wall_worsts: Array[float] = []
	var p95s: Array[float] = []
	var means: Array[float] = []
	var wall_p95s: Array[float] = []
	var wall_means: Array[float] = []
	var cals: Array[float] = []
	var cal_meds: Array[float] = []
	var scripts: Array[float] = []
	var natives: Array[float] = []
	var hosts: Array[float] = []
	var worst_all: Dictionary = _case_results[0]
	var wall_worst_all: Dictionary = _case_results[0]
	var over16s: Array[float] = []
	var over33s: Array[float] = []
	var wall_over33s: Array[float] = []
	for entry in _case_results:
		over16s.append(float(entry["over16"]))
		over33s.append(float(entry["over33"]))
		wall_over33s.append(float(entry["wall_over33"]))
		worsts.append(float(entry["worst_ms"]))
		wall_worsts.append(float(entry["worst_wall_ms"]))
		p95s.append(float(entry["p95_ms"]))
		means.append(float(entry["mean_ms"]))
		wall_p95s.append(float(entry["wall_p95_ms"]))
		wall_means.append(float(entry["wall_mean_ms"]))
		cals.append(float(entry["cal_min_ms"]))
		cal_meds.append(float(entry["cal_med_ms"]))
		scripts.append(float(entry["wall_script_ms"]))
		natives.append(float(entry["wall_native_ms"]))
		hosts.append(float(entry["wall_host_ms"]))
		if float(entry["worst_ms"]) > float(worst_all["worst_ms"]):
			worst_all = entry
		if float(entry["worst_wall_ms"]) > float(wall_worst_all["worst_wall_ms"]):
			wall_worst_all = entry
	var w_text: Array[String] = []
	var ww_text: Array[String] = []
	for i in worsts.size():
		w_text.append("%.2f" % worsts[i])
		ww_text.append("%.2f" % wall_worsts[i])
	print("FRAME_BUDGET_CASE case=%s runs=%d worst_frames_ms=[%s] worst_min=%.2f worst_median=%.2f worst_max=%.2f p95_median=%.2f mean_median=%.2f" % [
		case_name, _case_results.size(), ",".join(w_text), worsts.min(), _median_of(worsts), worsts.max(),
		_median_of(p95s), _median_of(means),
	])
	print("FRAME_BUDGET_CASE_WALL case=%s runs=%d worst_wall_ms=[%s] wall_min=%.2f wall_median=%.2f wall_max=%.2f p95_wall_median=%.2f mean_wall_median=%.2f" % [
		case_name, _case_results.size(), ",".join(ww_text), wall_worsts.min(), _median_of(wall_worsts), wall_worsts.max(),
		_median_of(wall_p95s), _median_of(wall_means),
	])
	var c_text: Array[String] = []
	var script_text: Array[String] = []
	var native_text: Array[String] = []
	var host_text: Array[String] = []
	for i in cals.size():
		c_text.append("%.2f" % cals[i])
		script_text.append("%.2f" % scripts[i])
		native_text.append("%.2f" % natives[i])
		host_text.append("%.2f" % hosts[i])
	var o16_text: Array[String] = []
	var o33_text: Array[String] = []
	var wo33 = 0
	var o16_total = 0
	var o33_total = 0
	for i in over16s.size():
		o16_text.append("%d" % int(over16s[i]))
		o33_text.append("%d" % int(over33s[i]))
		o16_total += int(over16s[i])
		o33_total += int(over33s[i])
		wo33 += int(wall_over33s[i])
	print("FRAME_BUDGET_COUNTS case=%s over16=[%s] over16_median=%.1f over33=[%s] over33_median=%.1f over16_total=%d over33_total=%d wall_over33_total=%d" % [
		case_name, ",".join(o16_text), _median_of(over16s), ",".join(o33_text), _median_of(over33s),
		o16_total, o33_total, wo33,
	])
	print("FRAME_BUDGET_CAL case=%s cal_min_ms=[%s] cal_min_median=%.2f cal_med_median=%.2f cal_min_range=%.2f..%.2f" % [
		case_name, ",".join(c_text), _median_of(cals), _median_of(cal_meds), cals.min(), cals.max(),
	])
	print("FRAME_BUDGET_CASE_SPLIT case=%s script_ms=[%s] script_median=%.2f native_physics_ms=[%s] native_median=%.2f host_wait_ms=[%s] host_median=%.2f" % [
		case_name, ",".join(script_text), _median_of(scripts), ",".join(native_text), _median_of(natives),
		",".join(host_text), _median_of(hosts),
	])
	print("FRAME_BUDGET_CASE_WORST case=%s rep=%d frame=%d ms=%.2f wall_ms=%.2f" % [
		case_name, int(wall_worst_all["rep"]), int((wall_worst_all["worst"] as Dictionary)["index"]),
		float((wall_worst_all["worst"] as Dictionary)["ms"]), float(wall_worst_all["worst_wall_ms"]),
	])
	print("FRAME_BUDGET_CASE_GROUPS case=%s rep=%d %s" % [case_name, int(wall_worst_all["rep"]), _group_text(wall_worst_all["worst"])])
	print("FRAME_BUDGET_CASE_RAW case=%s rep=%d %s" % [case_name, int(wall_worst_all["rep"]), _raw_text(wall_worst_all["worst"])])
	print("FRAME_BUDGET_CASE_DELTA_WORST case=%s rep=%d frame=%d ms=%.2f wall_ms=%.2f" % [
		case_name, int(worst_all["rep"]), int((worst_all["worst_delta"] as Dictionary)["index"]),
		float(worst_all["worst_ms"]), float((worst_all["worst_delta"] as Dictionary)["wall_ms"]),
	])
	print("FRAME_BUDGET_CASE_DELTA_GROUPS case=%s rep=%d %s" % [case_name, int(worst_all["rep"]), _group_text(worst_all["worst_delta"])])
