extends SceneTree

## Headless creep check: three heavy 20-cell slabs (too big to merge) land in a
## small stack on the road. Once they rest, their positions must stay put:
## after 1 s and after 5 s at rest. Then the same stack is handed back to Jolt
## without sleeping, so weak friction or damping shows as drift or shiver.
## Run: godot --headless --path . --script res://tools/creep_test.gd

const GAP_MM := 2.0
const REST_BUDGET_S := 1.2
const SHIVER_SPEED := 0.05
const SHIVER_SPIN := 0.10

var _main: Node3D
var _debris: Node
var _failed := false
var _started := false


func _initialize() -> void:
	var packed: PackedScene = load("res://scenes/main.tscn")
	if packed == null:
		push_error("creep: could not load main.tscn")
		_failed = true
		return
	_main = packed.instantiate() as Node3D
	root.add_child(_main)
	current_scene = _main
	_debris = _main.get_node_or_null("Debris")


func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true
	_run()
	return false


func _run() -> void:
	await create_timer(0.5).timeout
	if _failed or _debris == null:
		if _debris == null:
			push_error("creep: the main scene has no Debris node")
		quit(1)
		return
	_main.call("reset_map")
	await create_timer(0.25).timeout
	_debris.call("reset_all")
	await physics_frame
	await physics_frame

	var groups: Array[Dictionary] = []
	for layer in 3:
		var cells: Array[Vector3i] = []
		var dx := 0 if layer != 1 else 1
		var dz := 0 if layer != 1 else 1
		for x in 5:
			for z in 4:
				cells.append(Vector3i(150 + x + dx, 2 + layer * 2, 6 + z + dz))
		groups.append(_group(cells))
	_debris.call("spawn_chunks", groups)

	# The spawn queue drains on idle frames, so under host load the slabs can
	# appear late. Wait for all three to be live first, then start the rest clock
	# and measure it with wall time. A physics catch-up burst must not inflate the
	# rest time after another heavy test.
	var spawn_start := Time.get_ticks_msec()
	while _bodies().size() < 3 and Time.get_ticks_msec() - spawn_start < 4000:
		await physics_frame
	if _bodies().size() < 3:
		push_error("creep: slabs did not spawn within 4 s")
		_failed = true
		quit(1)
		return
	var rest_start := Time.get_ticks_msec()
	var all_rest := false
	while Time.get_ticks_msec() - rest_start < 6000:
		await physics_frame
		var live_bodies := _bodies()
		if live_bodies.size() < 3:
			continue
		all_rest = true
		for body in live_bodies:
			if not bool(body.get_meta("settled", false)):
				all_rest = false
				break
		if all_rest:
			break
	var rest_time := float(Time.get_ticks_msec() - rest_start) / 1000.0
	await create_timer(0.25).timeout

	var bodies := _bodies()
	if bodies.size() < 3:
		push_error("creep: only %d of 3 slabs are live bodies" % bodies.size())
		_failed = true
		quit(1)
		return
	var p0: Array[Vector3] = []
	var settled := 0
	var sleeping := 0
	for body in bodies:
		p0.append(body.global_position)
		if bool(body.get_meta("settled", false)):
			settled += 1
		if body.sleeping:
			sleeping += 1

	# Manager-frozen rest check: positions 1 s and 5 s after rest.
	await create_timer(1.0).timeout
	var p1: Array[Vector3] = []
	for body in bodies:
		p1.append(body.global_position)
	await create_timer(4.0).timeout
	var p2: Array[Vector3] = []
	for body in bodies:
		p2.append(body.global_position)

	var drift_1 := 0.0
	var drift_5 := 0.0
	var drift_step := 0.0
	for i in bodies.size():
		drift_1 = maxf(drift_1, p0[i].distance_to(p1[i]))
		drift_5 = maxf(drift_5, p0[i].distance_to(p2[i]))
		drift_step = maxf(drift_step, p1[i].distance_to(p2[i]))

	# Raw Jolt check: remove the slabs from the manager, keep them awake with
	# sleeping off, and watch the same resting stack for 5 s.
	var active: Array = _debris.get("_active")
	for body in bodies:
		active.erase(body)
		body.can_sleep = false
		body.freeze = false
		body.sleeping = false
		body.linear_velocity = Vector3.ZERO
		body.angular_velocity = Vector3.ZERO
	await create_timer(0.25).timeout
	var r0: Array[Vector3] = []
	for body in bodies:
		r0.append(body.global_position)
	var raw_speed := 0.0
	var raw_spin := 0.0
	for i in 60:
		await physics_frame
		for body in bodies:
			raw_speed = maxf(raw_speed, body.linear_velocity.length())
			raw_spin = maxf(raw_spin, body.angular_velocity.length())
	var r1: Array[Vector3] = []
	for body in bodies:
		r1.append(body.global_position)
	for i in 240:
		await physics_frame
		for body in bodies:
			raw_speed = maxf(raw_speed, body.linear_velocity.length())
			raw_spin = maxf(raw_spin, body.angular_velocity.length())
	var r2: Array[Vector3] = []
	for body in bodies:
		r2.append(body.global_position)

	var raw_drift_1 := 0.0
	var raw_drift_5 := 0.0
	var raw_drift_step := 0.0
	for i in bodies.size():
		raw_drift_1 = maxf(raw_drift_1, r0[i].distance_to(r1[i]))
		raw_drift_5 = maxf(raw_drift_5, r0[i].distance_to(r2[i]))
		raw_drift_step = maxf(raw_drift_step, r1[i].distance_to(r2[i]))

	print("CREEP bodies=%d settled=%d sleeping=%d time_to_rest=%.2fs drift_1s_mm=%.3f drift_5s_mm=%.3f raw_drift_1s_mm=%.3f raw_drift_5s_mm=%.3f raw_max_speed=%.4f raw_max_spin=%.4f" % [
		bodies.size(), settled, sleeping, rest_time, drift_1 * 1000.0, drift_5 * 1000.0,
		raw_drift_1 * 1000.0, raw_drift_5 * 1000.0, raw_speed, raw_spin,
	])
	print("CREEP pos_1s=%s pos_5s=%s" % [_pos_text(p1), _pos_text(p2)])
	print("CREEP raw_pos_1s=%s raw_pos_5s=%s" % [_pos_text(r1), _pos_text(r2)])
	print("CREEP p1=%s p5=%s raw_p1=%s raw_p5=%s" % [
		"OK" if drift_1 * 1000.0 <= GAP_MM else "DRIFT",
		"OK" if drift_5 * 1000.0 <= GAP_MM else "DRIFT",
		"OK" if raw_drift_1 * 1000.0 <= GAP_MM else "DRIFT",
		"OK" if raw_drift_5 * 1000.0 <= GAP_MM else "DRIFT",
	])
	if rest_time > REST_BUDGET_S:
		push_error("creep: stack took %.2f s to rest, over %.2f s" % [rest_time, REST_BUDGET_S])
		_failed = true
	if settled < bodies.size():
		push_error("creep: only %d of %d slabs settled in %.2f s" % [settled, bodies.size(), rest_time])
		_failed = true
	if drift_step * 1000.0 > GAP_MM:
		push_error("creep: moved %.2f mm between 1 s and 5 s at rest" % (drift_step * 1000.0))
		_failed = true
	if drift_1 * 1000.0 > GAP_MM:
		push_error("creep: moved %.2f mm in the first second at rest" % (drift_1 * 1000.0))
		_failed = true
	if drift_5 * 1000.0 > GAP_MM:
		push_error("creep: moved %.2f mm over 5 s at rest" % (drift_5 * 1000.0))
		_failed = true
	if raw_drift_step * 1000.0 > GAP_MM:
		push_error("creep: awake stack moved %.2f mm between 1 s and 5 s" % (raw_drift_step * 1000.0))
		_failed = true
	if raw_drift_1 * 1000.0 > GAP_MM:
		push_error("creep: awake stack moved %.2f mm in the first second" % (raw_drift_1 * 1000.0))
		_failed = true
	if raw_drift_5 * 1000.0 > GAP_MM:
		push_error("creep: awake stack moved %.2f mm over 5 s" % (raw_drift_5 * 1000.0))
		_failed = true
	if raw_speed > SHIVER_SPEED:
		push_error("creep: awake stack shivered at %.3f m/s" % raw_speed)
		_failed = true
	if raw_spin > SHIVER_SPIN:
		push_error("creep: awake stack spun at %.3f rad/s" % raw_spin)
		_failed = true
	print("CREEP_RESULT: %s" % ("OK" if not _failed else "FAIL"))
	quit(1 if _failed else 0)


func _pos_text(points: Array[Vector3]) -> String:
	var out: Array[String] = []
	for p in points:
		out.append("%.4f,%.4f,%.4f" % [p.x, p.y, p.z])
	return "[%s]" % ";".join(out)


func _bodies() -> Array[RigidBody3D]:
	var out: Array[RigidBody3D] = []
	var active: Array = _debris.get("_active")
	for item in active:
		var body := item as RigidBody3D
		if body != null and is_instance_valid(body) and bool(body.get_meta("active", false)):
			out.append(body)
	return out


func _group(cells: Array[Vector3i]) -> Dictionary:
	var lo: Vector3i = cells[0]
	var hi: Vector3i = cells[0]
	for c in cells:
		lo = Vector3i(mini(lo.x, c.x), mini(lo.y, c.y), mini(lo.z, c.z))
		hi = Vector3i(maxi(hi.x, c.x), maxi(hi.y, c.y), maxi(hi.z, c.z))
	var size := Vector3(hi - lo + Vector3i.ONE) * 0.5
	var center := Vector3(lo) * 0.5 + size * 0.5
	return {
		"cells": cells,
		"material": VoxelMaterials.CONCRETE,
		"count": cells.size(),
		"size": size,
		"center": center,
	}
