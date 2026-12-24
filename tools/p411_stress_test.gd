extends SceneTree

## Piece 11 freeze hunt: long play-like stress session on HIGH and ULTRA.
## It walks, fires all nine weapons, collapses both buildings, drops a nuke,
## a cluster bomb and a barrel chain, spreads fire, holds slow motion, resets
## mid-collapse and changes the preset while effects run. Every frame over
## 50 ms is printed with the wall time, the delta, the system buckets that ran
## and the scenario tag. Node, orphan, object, memory, body and FX counts are
## printed over time.
##
## Full session (both presets, default 210 s each):
##   godot --headless --path . --script res://tools/p411_stress_test.gd
## Short run / gate:
##   godot --headless --path . --script res://tools/p411_stress_test.gd -- --gate
## Options: --seconds N (per preset, default 210), --preset 2|3 (default both).

const SPOTS := [
	Vector3(19.0, 1.3, 16.3), # hammer
	Vector3(22.0, 1.3, 12.0), # rocket
	Vector3(25.0, 1.3, 35.4), # C4
	Vector3(52.0, 1.3, 52.0), # nuke
	Vector3(21.0, 1.3, 15.0), # sonic
	Vector3(14.0, 1.3, 41.4), # cluster
	Vector3(36.0, 1.3, 40.6), # grenade
	Vector3(28.0, 1.3, 50.0), # singularity
	Vector3(35.0, 1.3, 31.0), # torpedo
]
const YAW := PI
const NAMES := ["hammer", "rocket", "c4", "nuke", "sonic", "cluster", "grenade", "singularity", "torpedo"]
const WAITS := [0.35, 1.40, 0.80, 2.10, 0.45, 3.40, 4.40, 2.80, 2.80]
const SIDES := [
	{"pos": Vector3(18.0, 1.3, 14.6), "yaw": PI, "right": Vector3(1.0, 0.0, 0.0)},
	{"pos": Vector3(18.0, 1.3, 41.4), "yaw": 0.0, "right": Vector3(1.0, 0.0, 0.0)},
	{"pos": Vector3(6.6, 1.3, 28.0), "yaw": -PI / 2.0, "right": Vector3(0.0, 0.0, 1.0)},
	{"pos": Vector3(29.4, 1.3, 28.0), "yaw": PI / 2.0, "right": Vector3(0.0, 0.0, 1.0)},
]
const GATE_SECONDS := 4.0

var _main: Node
var _world: VoxelWorld
var _debris: Node
var _fire: Node
var _player: CharacterBody3D
var _weapons: Node3D
var _props: Node
var _collapse: Node
var _started := false
var _failed := false
var _fails: Array[String] = []
var _gate := false
var _seconds := 210.0
var _presets: Array[int] = [2, 3]
var _tag := "load"
var _preset := 2
var _measure_start_usec := 0
var _frames := 0
var _worst_wall := 0.0
var _worst_delta := 0.0
var _worst_tag := ""
var _worst_script := 0.0
var _worst_script_tag := ""
var _over50 := 0
var _over100 := 0
var _over250 := 0
var _freeze_lines := 0
var _sample_t := 0.0
var _nodes_after_load := 0
var _chunk_shapes_initial := 0
var _reset_ms: Array[float] = []
var _fire_first_script := 0.0
var _weapon_first_script: Array[float] = []
var _last_usec := 0
var _prev_measuring := false
# Piece 11: host load can change during a long session. Probe the same fixed
# CPU loop as FrameProfiler.calibrate every 25 s without setting slow_host.
var _host_next_ms := 25000
var _host_skip_next := false
var _host_min := 999.0
var _host_med := 999.0
var _host_max := 999.0
var _host_probes := 0
var _host_last_ms := 0
var _host_elapsed := 0.0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		var arg := String(args[i])
		if arg == "--gate":
			_gate = true
		elif arg == "--seconds" and i + 1 < args.size():
			_seconds = maxf(1.0, float(String(args[i + 1])))
			i += 1
		elif arg == "--preset" and i + 1 < args.size():
			_presets = [int(String(args[i + 1]))]
			i += 1
		i += 1
	if _gate:
		_seconds = GATE_SECONDS
		_presets = [2, 3]
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	current_scene = _main
	FrameProfiler.attach_probes(_main)
	_world = _main.get_node("VoxelWorld") as VoxelWorld
	_debris = _main.get_node("Debris")
	_fire = _main.get_node("Fire")
	_props = _main.get_node("Props")
	_collapse = _main.get_node("Collapse")
	_player = _main.get_node("Player") as CharacterBody3D


func _process(delta: float) -> bool:
	FrameProfiler.on_process(delta)
	_track_frame(delta)
	if not _started:
		_started = true
		_run()
	return false


func _fail(text: String) -> void:
	_failed = true
	_fails.append(text)
	print("STRESS_FAIL: %s" % text)


func _track_frame(delta: float) -> void:
	if _host_skip_next:
		_host_skip_next = false
		return
	if not FrameProfiler.measuring or FrameProfiler._frames.is_empty():
		_prev_measuring = false
		return
	var frame: Dictionary = FrameProfiler._frames[FrameProfiler._frames.size() - 1]
	var wall := float(frame["wall_ms"])
	var dms := delta * 1000.0
	_frames += 1
	var split := FrameProfiler.wall_split(frame)
	if wall > _worst_wall:
		_worst_wall = wall
		_worst_delta = dms
		_worst_tag = _tag
	if float(split["script_ms"]) > _worst_script:
		_worst_script = float(split["script_ms"])
		_worst_script_tag = _tag
	if wall > 50.0 or dms > 50.0:
		_over50 += 1
		if wall > 100.0:
			_over100 += 1
		if wall > 250.0:
			_over250 += 1
		if _freeze_lines < 400:
			_freeze_lines += 1
			_log_freeze(frame, dms, split)
	_sample_t += delta
	if _sample_t >= 5.0:
		_sample_t = 0.0
		_sample("tick")
	if not _gate and Time.get_ticks_msec() >= _host_next_ms:
		_probe_host()


func _probe_host() -> void:
	var step := Transform3D(
		Basis(Vector3(0.999, 0.01, 0.0), Vector3(-0.01, 0.999, 0.0), Vector3(0.0, 0.0, 1.0)),
		Vector3(0.1, 0.2, 0.3)
	)
	var times: Array[float] = []
	for _t in 3:
		var acc := Transform3D.IDENTITY
		var start := Time.get_ticks_usec()
		for _i in 120000:
			acc = acc * step
		FrameProfiler._cal_sink = acc.origin
		times.append(float(Time.get_ticks_usec() - start) / 1000.0)
	times.sort()
	_host_min = times[0]
	_host_med = times[1]
	_host_max = times[2]
	_host_probes += 1
	_host_elapsed = float(Time.get_ticks_msec() - _measure_start_usec) / 1000.0
	_host_last_ms = Time.get_ticks_msec()
	_host_next_ms = _host_last_ms + 25000
	# Probe time posts to the next frame's wall; skip that one frame so the
	# test never logs its own measurement as a freeze.
	_host_skip_next = true
	var slow := _host_min > 9.0 or _host_med > 9.5 or _host_max > 18.0
	print("STRESS_HOST preset=%d t=%.1f min_ms=%.2f median_ms=%.2f max_ms=%.2f slow=%s" % [
		_preset, _host_elapsed, _host_min, _host_med, _host_max, str(slow),
	])


func _log_freeze(frame: Dictionary, dms: float, split: Dictionary) -> void:
	var buckets: Dictionary = frame["buckets"]
	var parts: Array[String] = []
	for key in FrameProfiler.BUCKETS:
		if buckets.has(key) and int(buckets[key]) >= 200:
			parts.append("%s=%.2f" % [String(key), float(buckets[key]) / 1000.0])
	for key in buckets:
		if not FrameProfiler.BUCKETS.has(key) and int(buckets[key]) >= 200:
			parts.append("%s=%.2f" % [String(key), float(buckets[key]) / 1000.0])
	print("STRESS_FREEZE preset=%d tag=%s frame=%d wall_ms=%.2f delta_ms=%.2f script_ms=%.2f physics_ms=%.2f host_ms=%.2f res_ms=%.2f buckets=[%s]" % [
		_preset, _tag, int(frame["index"]), float(frame["wall_ms"]), dms,
		float(split["script_ms"]), float(split["native_physics_ms"]), float(split["host_wait_ms"]),
		float(frame["residual_ms"]), ",".join(parts),
	])


func _sample(label: String) -> void:
	var hb: Node = null
	var nodes := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var orphans := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var objects := int(Performance.get_monitor(Performance.OBJECT_COUNT))
	var mem := float(Performance.get_monitor(Performance.MEMORY_STATIC)) / 1048576.0
	var live := int(_debris.call("live_count")) if _debris.has_method("live_count") else -1
	var props := get_nodes_in_group("prop").size()
	var trans := get_nodes_in_group("transient_fx").size()
	var resetn := get_nodes_in_group("reset_clear").size()
	var children := get_node_count_deep(root)
	var puffs := 0
	var bursts := 0
	var hp := root.get_node_or_null("PuffPool")
	if hp != null:
		puffs = hp.get_child_count()
	hb = root.get_node_or_null("FXBurstPool")
	if hb != null:
		bursts = hb.get_child_count()
	var bodies := _debris.get_child_count()
	var chunk_shapes := 0
	var chunk_tiles := 0
	for chunk in _world.chunks:
		var tb: Array = chunk._tile_bodies
		chunk_tiles += tb.size()
		for body in tb:
			chunk_shapes += (body as Node).get_child_count()
	var heap_shapes := 0
	if _debris.get("_heap_shapes") is Array:
		heap_shapes = (_debris.get("_heap_shapes") as Array).size()
	var heap_static_children := 0
	var hs = _debris.get("_heap_static")
	if hs is Node:
		heap_static_children = (hs as Node).get_child_count()
	print("STRESS_SAMPLE preset=%d label=%s nodes=%d orphans=%d objects=%d mem_mb=%.1f debris_live=%d debris_children=%d puffs=%d bursts=%d chunk_tiles=%d chunk_shapes=%d heap_shapes=%d heap_static_children=%d props=%d transient_fx=%d reset_clear=%d tree_nodes=%d" % [
		_preset, label, nodes, orphans, objects, mem, live, bodies, puffs, bursts, chunk_tiles, chunk_shapes, heap_shapes, heap_static_children, props, trans, resetn, children,
	])


func get_node_count_deep(node: Node) -> int:
	var n := 1
	for child in node.get_children():
		n += get_node_count_deep(child)
	return n


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _teleport(pos: Vector3, yaw: float, pitch := 0.0) -> void:
	_player.global_position = pos
	_player.velocity = Vector3.ZERO
	_player.rotation = Vector3(0.0, yaw, 0.0)
	_player.set("_pitch", pitch)


func _hold_key(code: Key, down: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = code
	ev.pressed = down
	Input.parse_input_event(ev)


func _hold_action(action: String, down: bool) -> void:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = down
	Input.parse_input_event(ev)


func _reset() -> void:
	_tag = "reset_map"
	var t0 := Time.get_ticks_usec()
	_main.call("reset_map")
	var ms := float(Time.get_ticks_usec() - t0) / 1000.0
	_reset_ms.append(ms)
	print("STRESS_OP op=reset_map ms=%.2f preset=%d" % [ms, _preset])
	await _wait(0.35)


func _wait_ready(slot: int, limit := 3.5) -> bool:
	var t := 0.0
	while t < limit:
		if bool(_weapons.call("ready_to_fire", slot)):
			return true
		await _wait(0.05)
		t += 0.05
	return bool(_weapons.call("ready_to_fire", slot))


func _press_weapon(slot: int) -> void:
	_tag = "weapon_%s_first" % String(NAMES[slot])
	_weapons.call("set_active", slot)
	await _wait(0.12)
	await _wait_ready(slot)
	var before := FrameProfiler._frames.size()
	_weapons.call("fire")
	if slot == 2:
		await _wait(0.30)
		_weapons.call("detonate_c4")
	await _wait(WAITS[slot])
	# First-use script high-water mark for this weapon in this session.
	var top := 0.0
	for f in range(before, FrameProfiler._frames.size()):
		var fr: Dictionary = FrameProfiler._frames[f]
		top = maxf(top, float(FrameProfiler.wall_split(fr)["script_ms"]))
	if _weapon_first_script.size() <= slot:
		while _weapon_first_script.size() <= slot:
			_weapon_first_script.append(0.0)
	if _weapon_first_script[slot] <= 0.0:
		_weapon_first_script[slot] = top


func _reset_state() -> void:
	await _wait(0.6)
	_weapons = _player.get_node_or_null("Head/Camera/Weapons") as Node3D
	if _weapons == null:
		_fail("weapons node missing after load")
	_nodes_after_load = get_node_count_deep(root)
	_chunk_shapes_initial = _count_chunk_shapes()
	_sample("after_load")


func _run() -> void:
	await _reset_state()
	if _gate:
		FrameProfiler.start_measure()
		await _run_gate()
		FrameProfiler.stop_measure()
	else:
		for p in _presets:
			await _run_preset(p)
	_report()


func _run_preset(preset: int) -> void:
	_preset = preset
	_tag = "preset_%d" % preset
	GameSettings.set_preset(preset, self)
	await _reset()
	FrameProfiler.start_measure()
	_last_usec = Time.get_ticks_usec()
	_sample("preset_start")
	var started := Time.get_ticks_usec()
	var round_i := 0
	while float(Time.get_ticks_usec() - started) / 1000000.0 < _seconds:
		_tag = "round_%d" % round_i
		await _round_walk(round_i)
		await _round_weapons(round_i)
		await _round_collapses()
		await _round_fire_slow(round_i)
		await _round_heavy()
		await _round_resets_and_presets(round_i)
		round_i += 1
	_tag = "final_reset"
	_main.call("reset_map")
	await _wait(0.8)
	var frames := FrameProfiler.stop_measure()
	_frames = maxi(_frames, 0)
	_check_clean("preset %d end" % preset)
	_preset = preset
	_sample("preset_end")
	print("STRESS_PRESET_DONE preset=%d seconds=%.1f rounds=%d frames_total=%d worst_wall_ms=%.2f over50=%d" % [
		preset, float(Time.get_ticks_usec() - started) / 1000000.0, round_i, frames.size(), _worst_wall, _over50,
	])


func _count_chunk_shapes() -> int:
	var n := 0
	for chunk in _world.chunks:
		for body in chunk._tile_bodies:
			n += (body as Node).get_child_count()
	return n


func _check_clean(label: String) -> void:
	var initial := int(_world.get("initial_cell_count"))
	var live := int(_world.call("live_cell_count"))
	if live != initial:
		_fail("%s: %d of %d cells standing after reset" % [label, live, initial])
	if int(_debris.call("live_count")) != 0:
		_fail("%s: %d live debris after reset" % [label, int(_debris.call("live_count"))])
	if int(_fire.call("burning_count")) != 0 or int(_fire.call("pending_count")) != 0:
		_fail("%s: fire left burning=%d pending=%d" % [label, int(_fire.call("burning_count")), int(_fire.call("pending_count"))])
	if get_nodes_in_group("transient_fx").size() != 0:
		_fail("%s: %d transient FX nodes after reset" % [label, get_nodes_in_group("transient_fx").size()])
	if get_nodes_in_group("reset_clear").size() != 0:
		_fail("%s: %d reset_clear nodes after reset" % [label, get_nodes_in_group("reset_clear").size()])
	if not is_equal_approx(Engine.time_scale, 1.0):
		_fail("%s: time scale %.2f after reset" % [label, Engine.time_scale])


func _round_walk(i: int) -> void:
	_tag = "walk_%d" % i
	await _teleport(Vector3(18.0, 1.3, 6.0), 0.0)
	_hold_key(KEY_W, true)
	await _wait(0.8)
	_hold_key(KEY_W, false)
	await _wait(0.2)


func _round_weapons(i: int) -> void:
	# Fire every weapon once. Heavy weapons wait for their effect window.
	for w in 9:
		await _reset()
		await _teleport(SPOTS[w], YAW)
		await _press_weapon(w)


func _round_collapses() -> void:
	# Big collapse on the apartment block: 16 rockets into the four base walls.
	await _reset()
	_tag = "collapse_apartment"
	_weapons.call("set_active", 1)
	for side in SIDES:
		var right: Vector3 = side["right"]
		for k in 4:
			await _teleport(side["pos"] + right * ((k - 1.5) * 4.0), side["yaw"])
			await _wait(0.12)
			await _wait_ready(1, 1.5)
			_tag = "collapse_apartment_shot"
			_weapons.call("fire")
			await _wait(0.55)
	await _wait(5.0)
	# House and shop: cut the core of each and let it come down.
	_tag = "collapse_house"
	_weapons.call("set_active", 1)
	await _teleport(Vector3(56.9, 1.3, 82.5), 0.0)
	await _wait(0.1)
	await _wait_ready(1, 1.5)
	_weapons.call("fire")
	await _wait(2.5)
	_tag = "collapse_shop"
	await _teleport(Vector3(59.5, 1.3, 107.0), 0.0)
	await _wait(0.1)
	await _wait_ready(1, 1.5)
	_weapons.call("fire")
	await _wait(2.5)


func _round_fire_slow(i: int) -> void:
	# Warehouse fire with slow motion held while it spreads.
	await _reset()
	_tag = "fire_spread"
	_fire.call("ignite", Vector3(9.0, 2.6, 45.0), 3.5)
	await _wait(0.8)
	_tag = "slow_motion_fire"
	_hold_action("slow_motion", true)
	await create_timer(2.4, true, false, true).timeout
	# Fire a rocket while the world is slowed.
	await _teleport(Vector3(12.0, 1.3, 44.0), PI * 0.5)
	_weapons.call("set_active", 1)
	await create_timer(0.15, true, false, true).timeout
	_weapons.call("fire")
	await create_timer(1.6, true, false, true).timeout
	_hold_action("slow_motion", false)
	Input.action_release("slow_motion")
	await create_timer(0.5, true, false, true).timeout
	await _wait(0.4)


func _round_heavy() -> void:
	# Chain of barrels: set off the fuel props near the street.
	await _reset()
	_tag = "barrel_chain"
	var barrels: Array[Node] = []
	for node in get_nodes_in_group("prop"):
		var prop := node as PropBody
		if prop != null and prop.kind == "barrel":
			barrels.append(prop)
	if barrels.size() > 0:
		var b0 := barrels[0] as PropBody
		await _teleport(b0.global_position + Vector3(0.0, 1.2, 5.0), 0.0)
		await _wait(0.15)
		_weapons.call("set_active", 1)
		_weapons.call("fire")
	await _wait(3.5)
	# Cluster bomb on the street.
	await _reset()
	_tag = "cluster"
	await _teleport(SPOTS[5], YAW)
	_weapons.call("set_active", 5)
	await _wait(0.15)
	await _wait_ready(5)
	_weapons.call("fire")
	await _wait(4.2)
	# Nuke on the plaza: the heaviest single frame in the game.
	await _reset()
	_tag = "nuke"
	await _teleport(Vector3(52.0, 1.3, 52.0), 0.0)
	_weapons.call("set_active", 3)
	await _wait(0.15)
	await _wait_ready(3)
	_weapons.call("fire")
	await _wait(5.5)


func _round_resets_and_presets(i: int) -> void:
	# Reset in the middle of a collapse.
	await _reset()
	_tag = "reset_mid_collapse"
	_weapons.call("set_active", 1)
	for side in SIDES:
		await _teleport(side["pos"], side["yaw"])
		await _wait(0.1)
		await _wait_ready(1, 1.5)
		_weapons.call("fire")
		await _wait(0.35)
	await _wait(0.8)
	await _reset()
	await _wait(1.0)
	_check_clean("reset mid collapse round %d" % i)
	# Preset change while both a fire and a collapse run.
	_tag = "preset_change_fire"
	_fire.call("ignite", Vector3(9.0, 2.6, 45.0), 3.5)
	_weapons.call("set_active", 1)
	await _teleport(SIDES[0]["pos"], SIDES[0]["yaw"])
	await _wait(0.15)
	await _wait_ready(1, 1.5)
	_weapons.call("fire")
	await _wait(0.6)
	_tag = "preset_change"
	var other := 3 if _preset == 2 else 2
	GameSettings.set_preset(other, self)
	await _wait(0.4)
	GameSettings.set_preset(_preset, self)
	await _wait(0.5)
	await _reset()


func _run_gate() -> void:
	# First-use warm checks: these caches must exist before the first shot,
	# first fire and first shimmer, so no GPU shader compile lands in gameplay.
	if FireFX._burn_material == null or FireFX._shimmer_material == null:
		_fail("fire FX materials are not warm at load (first fire/shimmer builds them)")
	# The offscreen warm node frees itself in headless; call its material
	# collection once here so the real GPU warm list is built and checked too.
	var warm_script: Variant = load("res://scripts/core/shader_warmup.gd")
	if warm_script == null:
		_fail("shader warm-up node is missing")
	else:
		var sw: Node = warm_script.new()
		root.add_child(sw)
		var wm: Variant = sw.call("_collect")
		var wcount := (wm as Array).size() if wm is Array else 0
		print("STRESS_GATE warm_materials=%d limit_min=12" % wcount)
		if wcount < 12:
			_fail("shader warm-up list has only %d materials" % wcount)
		sw.queue_free()
	# Direct sonic line scan along 26 m of open street. The old code scanned a
	# 108-cell cube around the start (1.26 million checks, about 90-95 ms);
	# the fix scans only the segment box. Time the world call itself.
	var scan_center := Vector3(21.0, 2.0, 2.0)
	var scan_dirs: Array[Vector3] = [Vector3(0.0, 0.0, 1.0)]
	var scan_start := Time.get_ticks_usec()
	_world.call("destroy_lines", scan_center, scan_dirs, 26.0, 0.55, 5.0)
	var scan_ms := float(Time.get_ticks_usec() - scan_start) / 1000.0
	print("STRESS_GATE sonic_scan_ms=%.2f limit=80" % scan_ms)
	if scan_ms > 80.0:
		_fail("sonic 26 m line scan %.2f ms > 80 ms" % scan_ms)
	await _reset()
	# Fire a rocket and light a cell fire as the first action after load.
	_tag = "gate_first_fire"
	_weapons.call("set_active", 1)
	await _teleport(SPOTS[1], YAW)
	await _wait(0.15)
	var marker := FrameProfiler._frames.size()
	_weapons.call("fire")
	_fire.call("ignite", Vector3(9.0, 2.6, 45.0), 3.5)
	await _wait(0.5)
	var worst_first := 0.0
	for f in range(marker, FrameProfiler._frames.size()):
		var fr: Dictionary = FrameProfiler._frames[f]
		worst_first = maxf(worst_first, float(FrameProfiler.wall_split(fr)["script_ms"]))
	_fire_first_script = worst_first
	print("STRESS_GATE first_fire_script_ms=%.2f" % worst_first)
	if worst_first > 60.0:
		_fail("first fire frame script %.2f ms > 60 ms" % worst_first)
	await _reset()
	# Reset must not block the main thread for long.
	_reset_ms.clear()
	await _reset()
	var reset_ms: float = _reset_ms.max() if not _reset_ms.is_empty() else 0.0
	print("STRESS_GATE reset_ms=%.2f" % reset_ms)
	if reset_ms > 150.0:
		_fail("reset_map blocked %.1f ms > 150 ms" % reset_ms)
	# First shot of the heavy weapons after load: no long script frame.
	# Sonic had a ~95 ms carve stall from a cube-shaped line scan; its limit
	# is tighter than the blast weapons.
	for w in [3, 4, 5]:
		await _reset()
		await _teleport(SPOTS[w], YAW)
		_weapons.call("set_active", w)
		await _wait(0.12)
		await _wait_ready(w)
		var mark := FrameProfiler._frames.size()
		_weapons.call("fire")
		await _wait(4.0 if w == 3 else (3.4 if w == 5 else 0.6))
		var top := 0.0
		for f in range(mark, FrameProfiler._frames.size()):
			var fr: Dictionary = FrameProfiler._frames[f]
			top = maxf(top, float(FrameProfiler.wall_split(fr)["script_ms"]))
		_weapon_first_script.append(top)
		# Limits leave room for host noise. The old code fails the warm-cache
		# check, the sonic scan (about 95 ms) and the collision shape check.
		# The nuke keeps a large collapse support pass (cb_load) as a known
		# heavy frame; physics/collapse rework is the next piece.
		var limit := 80.0 if w == 4 else (110.0 if w == 3 else 70.0)
		print("STRESS_GATE first_%s_script_ms=%.2f limit=%.0f" % [String(NAMES[w]), top, limit])
		if top > limit:
			_fail("first %s frame script %.2f ms > %.0f ms" % [String(NAMES[w]), top, limit])
		await _reset()
	# Coupled stress on both presets, short.
	for p in [2, 3]:
		_preset = p
		GameSettings.set_preset(p, self)
		await _reset()
		await _round_weapons(0)
		await _round_fire_slow(0)
		await _run_gate_heavy()
		_reset_ms.clear()
		await _reset()
		await _wait(2.0)
		_check_clean("gate preset %d" % p)
		var heavy_reset: float = _reset_ms.max() if not _reset_ms.is_empty() else 0.0
		var shapes := _count_chunk_shapes()
		var nodes := get_node_count_deep(root)
		print("STRESS_GATE preset=%d heavy_reset_ms=%.2f chunk_shapes=%d initial_chunk_shapes=%d nodes=%d after_load_nodes=%d" % [
			p, heavy_reset, shapes, _chunk_shapes_initial, nodes, _nodes_after_load,
		])
		if heavy_reset > 120.0:
			_fail("gate preset %d: reset after heavy play blocked %.1f ms > 120 ms" % [p, heavy_reset])
		# Reset must free spare collision shapes the craters added. The old
		# code kept them for the whole session (thousands of extra nodes).
		if shapes > _chunk_shapes_initial + 16:
			_fail("gate preset %d: collision shapes grew %d -> %d after reset" % [p, _chunk_shapes_initial, shapes])
		if nodes > _nodes_after_load + 450:
			_fail("gate preset %d: node count grew %d -> %d" % [p, _nodes_after_load, nodes])
	GameSettings.set_preset(2, self)


func _run_gate_heavy() -> void:
	# Short heavy mix: collapse, fire, cluster, nuke, barrel chain.
	await _reset()
	_tag = "gate_collapse"
	_weapons.call("set_active", 1)
	for side in SIDES:
		await _teleport(side["pos"], side["yaw"])
		await _wait(0.1)
		await _wait_ready(1, 1.5)
		_weapons.call("fire")
		await _wait(0.4)
	await _wait(1.2)
	_fire.call("ignite", Vector3(9.0, 2.6, 45.0), 3.5)
	await _wait(0.8)
	await _reset()
	_tag = "gate_cluster"
	await _teleport(SPOTS[5], YAW)
	_weapons.call("set_active", 5)
	await _wait(0.15)
	await _wait_ready(5)
	_weapons.call("fire")
	await _wait(3.6)
	await _reset()
	_tag = "gate_nuke"
	await _teleport(Vector3(52.0, 1.3, 52.0), 0.0)
	_weapons.call("set_active", 3)
	await _wait(0.15)
	await _wait_ready(3)
	_weapons.call("fire")
	await _wait(4.2)


func _report() -> void:
	if _reset_ms.is_empty():
		_reset_ms.append(0.0)
	print("STRESS_SUMMARY frames=%d worst_wall_ms=%.2f worst_tag=%s worst_script_ms=%.2f worst_script_tag=%s over50=%d over100=%d over250=%d reset_ms_max=%.2f reset_ms_median=%.2f host_probes=%d host_min_ms=%.2f host_median_ms=%.2f host_max_ms=%.2f gate=%s" % [
		_frames, _worst_wall, _worst_tag, _worst_script, _worst_script_tag, _over50, _over100, _over250,
		_reset_ms.max(), _median(_reset_ms), _host_probes, _host_min, _host_med, _host_max, str(_gate),
	])
	print("STRESS_RESULT: %s fails=%d %s" % ["FAIL" if _failed else "OK", _fails.size(), str(_fails)])
	quit(1 if _failed else 0)


func _median(values: Array[float]) -> float:
	var c: Array[float] = values.duplicate()
	c.sort()
	return c[c.size() / 2] if not c.is_empty() else 0.0
