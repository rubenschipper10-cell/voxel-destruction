extends SceneTree

## Headless check for the new rubble look. A broken cell must not fall as one
## block: it must turn into several small pieces, each with its own random
## rotation, its own random scale and its own irregular mesh. The total number
## of pieces must stay under the hard cap, so a big collapse cannot blow up the
## frame.
## Run: godot --headless --path . --script res://tools/rubble_test.gd

var _main: Node3D
var _debris: Node
var _failed := false
var _started := false
var _measuring := false
var _max_delta := 0.0
var _deltas: Array[float] = []


func _initialize() -> void:
	var packed: PackedScene = load("res://scenes/main.tscn")
	if packed == null:
		push_error("rubble: could not load main.tscn")
		_failed = true
		return
	_main = packed.instantiate() as Node3D
	root.add_child(_main)
	current_scene = _main
	_debris = _main.get_node_or_null("Debris")


func _process(delta: float) -> bool:
	if _measuring:
		_max_delta = maxf(_max_delta, delta)
		_deltas.append(delta)
	if _started:
		return false
	_started = true
	_run()
	return false


func _run() -> void:
	await create_timer(0.5).timeout
	if _failed or _debris == null:
		if _debris == null:
			push_error("rubble: the main scene has no Debris node")
		_finish()
		return

	# The transform record is off in the game; the check turns it on.
	_debris.set("record_pieces", true)

	# One broken cell, four cells above the street, so it falls and is still a
	# live body when it is read.
	var cell := Vector3i(60, 20, 60)
	var one: Array[Vector3i] = [cell]
	_debris.call("spawn_chunks", [_group(one)])
	var small := _read()
	print("rubble: one cell -> pieces=%d scales=%s" % [small.size(), _scale_text(small)])
	if small.size() < 3:
		push_error("rubble: one broken cell made %d pieces, expected several" % small.size())
		_failed = true
	if small.size() > int(_debris.call("max_pieces")):
		push_error("rubble: one cell made %d pieces, over the cap" % small.size())
		_failed = true

	var flat := 0
	var max_angle := 0.0
	var max_scale := 0.0
	var min_scale := 99.0
	for xf in small:
		var scaled: Vector3 = xf.basis.get_scale()
		var longest := maxf(scaled.x, maxf(scaled.y, scaled.z))
		var shortest := minf(scaled.x, minf(scaled.y, scaled.z))
		max_scale = maxf(max_scale, longest)
		min_scale = minf(min_scale, shortest)
		# A piece is a chip, a shard or a splinter: never a full cell block.
		if longest > 0.5:
			push_error("rubble: a piece is %.3f m long, bigger than a cell" % longest)
			_failed = true
		if shortest < 0.02:
			push_error("rubble: a piece is %.3f m thin" % shortest)
			_failed = true
		if longest < 0.12:
			push_error("rubble: a piece is only %.3f m long" % longest)
			_failed = true
		var turn := xf.basis.orthonormalized().get_rotation_quaternion()
		max_angle = maxf(max_angle, absf(turn.get_angle()))
		if longest > 0.0 and shortest / longest < 0.55:
			flat += 1
	print("rubble: rotation max=%.2frad flat_pieces=%d scale=%.2f..%.2f m" % [
		max_angle, flat, min_scale, max_scale,
	])
	if max_angle < 0.15:
		push_error("rubble: no piece carries a real random rotation")
		_failed = true
	if not _scales_differ(small):
		push_error("rubble: every piece has the same scale")
		_failed = true
	if not _turns_differ(small):
		push_error("rubble: every piece has the same rotation")
		_failed = true
	if not _meshes_differ(small):
		push_error("rubble: no two pieces have a different shape")
		_failed = true

	# Glass always comes off as a flat shard, so this shape check is exact and
	# cannot flake on a random style draw.
	await process_frame
	var glass_cell := Vector3i(70, 20, 70)
	_debris.call("spawn_chunks", [_group([glass_cell], VoxelMaterials.GLASS)])
	var shards := _read()
	var glass_flat := _flat_count(shards)
	print("rubble: glass cell -> pieces=%d flat=%d" % [shards.size(), glass_flat])
	if glass_flat < 1:
		push_error("rubble: a glass piece is not a flat shard")
		_failed = true

	# The biggest body: 28 cells. Four pieces a cell would be 112, so the hard
	# cap must cut it and the count must still be several pieces a cell.
	var many: Array[Vector3i] = []
	for dy in 2:
		for dz in 2:
			for dx in 7:
				many.append(Vector3i(cell.x + dx, cell.y + dy, cell.z + dz))
	await process_frame
	_debris.call("spawn_chunks", [_group(many)])
	var big := _read()
	var cap := int(_debris.call("max_pieces"))
	print("rubble: %d cells -> pieces=%d cap=%d uncapped=%d" % [many.size(), big.size(), cap, many.size() * 4])
	if big.size() <= many.size() * 2:
		push_error("rubble: %d cells made only %d pieces" % [many.size(), big.size()])
		_failed = true
	if big.size() > cap:
		push_error("rubble: %d pieces is over the cap of %d" % [big.size(), cap])
		_failed = true
	if big.size() >= many.size() * 4:
		push_error("rubble: %d pieces means the cap did not bind" % big.size())
		_failed = true

	# And the physics is still there: the piece is a real body with a collider.
	var bodies: int = int(_debris.call("live_count"))
	print("rubble: live bodies=%d" % bodies)
	if bodies < 2:
		push_error("rubble: the new pieces are not live physics bodies")
		_failed = true

	await _physics_checks()
	_main.call("reset_map")
	await create_timer(0.2).timeout
	_finish()


## A small physics check on real loose bodies: 27 single-cell chunks fall in
## three layers onto the road and try to stack, and one 20-cell slab rests on
## the road (it is too big to merge, so it stays a live body). The test prints
## frame cost, how many pieces settle and sleep, whether any body tunnels, and
## whether any body stays awake while nearly still for half a second.
func _physics_checks() -> void:
	_main.call("reset_map")
	await create_timer(0.35).timeout
	_deltas.clear()
	_max_delta = 0.0
	_measuring = true
	var expected := 0
	# Three layers of a 3x3 pile over the north road, clear of every prop.
	for layer in 3:
		var groups: Array[Dictionary] = []
		for iz in 3:
			for ix in 3:
				var mat := VoxelMaterials.CONCRETE if (ix + iz + layer) % 2 == 0 else VoxelMaterials.WOOD
				var cell := Vector3i(70 + ix * 2, 5 + layer * 2, 8 + iz * 2)
				groups.append(_group([cell], mat))
		_debris.call("spawn_chunks", groups)
		expected += groups.size()
		await create_timer(0.10).timeout
	# One resting slab of 20 concrete cells: above MERGE_MAX_CELLS, so it must
	# remain a real body after it settles and must be asleep.
	var slab_cells: Array[Vector3i] = []
	for sx in 5:
		for sz in 4:
			slab_cells.append(Vector3i(96 + sx, 2, 6 + sz))
	_debris.call("spawn_chunks", [_group(slab_cells, VoxelMaterials.CONCRETE)])
	expected += 1

	var start := Time.get_ticks_msec()
	var calm_streak := {}
	var jitter_ids := {}
	var tunnel_ids := {}
	var settle_ms := -1.0
	var wait_ms := 0.0
	var last := {}
	while true:
		await create_timer(0.25).timeout
		var elapsed_ms := float(Time.get_ticks_msec() - start)
		last = _sample_active(calm_streak, jitter_ids, tunnel_ids)
		var spawned := int(_debris.call("spawned_count"))
		var unsettled := int(last["unsettled"])
		if settle_ms < 0.0 and spawned >= expected and unsettled == 0:
			settle_ms = elapsed_ms
		if settle_ms >= 0.0 and elapsed_ms - settle_ms >= 600.0:
			wait_ms = elapsed_ms
			break
		if elapsed_ms >= 8000.0:
			wait_ms = elapsed_ms
			break
	_measuring = false

	var sorted := _deltas.duplicate()
	sorted.sort()
	var p95 := 0.0
	if not sorted.is_empty():
		p95 = float(sorted[mini(sorted.size() - 1, int(float(sorted.size()) * 0.95))]) * 1000.0
	var spawned_final := int(_debris.call("spawned_count"))
	var live := int(_debris.call("live_count"))
	var merged := int(_debris.call("merged_count"))
	var settled := int(_debris.call("settled_count"))
	print("rubble: physics spawned=%d live=%d merged=%d heap_pieces=%d heap_shapes=%d settled=%d settled_active=%d sleeping_active=%d frozen_active=%d awake=%d moving=%d unsettled=%d settle_ms=%.0f wait_ms=%.0f" % [
		spawned_final, live, merged, int(_debris.call("heap_pieces")), int(_debris.call("heap_shapes")), settled,
		int(last["settled"]), int(last["sleeping"]), int(last["frozen"]), int(last["awake"]), int(last["moving"]),
		int(last["unsettled"]), settle_ms, wait_ms,
	])
	print("rubble: physics frames=%d worst_ms=%.2f p95_ms=%.2f jitter_bodies=%d max_calm_streak=%d max_speed=%.3f max_spin=%.3f min_y=%.3f tunneled=%d" % [
		_deltas.size(), _max_delta * 1000.0, p95, jitter_ids.size(), int(last["max_calm_streak"]),
		float(last["max_speed"]), float(last["max_spin"]), float(last["min_y"]), tunnel_ids.size(),
	])
	if spawned_final < expected:
		push_error("rubble: physics spawned only %d of %d bodies" % [spawned_final, expected])
		_failed = true
	if int(last["unsettled"]) > 0 or settle_ms < 0.0:
		push_error("rubble: %d loose bodies did not settle in 8 s" % int(last["unsettled"]))
		_failed = true
	if settled < expected:
		push_error("rubble: only %d of %d bodies settled" % [settled, expected])
		_failed = true
	if int(last["nonfinite"]) > 0:
		push_error("rubble: %d loose bodies had a non-finite position" % int(last["nonfinite"]))
		_failed = true
	if tunnel_ids.size() > 0 or float(last["min_y"]) < 0.7:
		push_error("rubble: loose bodies went through the road (min_y=%.3f, %d bodies)" % [float(last["min_y"]), tunnel_ids.size()])
		_failed = true
	if spawned_final != live + merged:
		push_error("rubble: %d spawned but %d live + %d merged (a body was lost)" % [spawned_final, live, merged])
		_failed = true
	if int(last["settled"]) < 1 or int(last["sleeping"]) < int(last["settled"]):
		push_error("rubble: the resting slab is not settled and asleep (%d settled, %d sleeping)" % [int(last["settled"]), int(last["sleeping"])])
		_failed = true


## One sample of the live debris bodies for the physics check.
func _sample_active(calm_streak: Dictionary, jitter_ids: Dictionary, tunnel_ids: Dictionary) -> Dictionary:
	var active: Array = _debris.get("_active")
	var out := {
		"settled": 0, "sleeping": 0, "frozen": 0, "awake": 0, "moving": 0,
		"unsettled": 0, "max_speed": 0.0, "max_spin": 0.0, "min_y": 999.0,
		"max_calm_streak": 0, "nonfinite": 0,
	}
	var seen_calm := {}
	for item in active:
		var body := item as RigidBody3D
		if body == null or not is_instance_valid(body) or not bool(body.get_meta("active", false)):
			continue
		var pos := body.global_position
		if not pos.is_finite():
			out["nonfinite"] = int(out["nonfinite"]) + 1
			continue
		out["min_y"] = minf(float(out["min_y"]), pos.y)
		if pos.y < 0.7:
			tunnel_ids[body.get_instance_id()] = true
		var frozen := body.freeze
		var settled := bool(body.get_meta("settled", false))
		var sleeping := body.sleeping
		if frozen:
			out["frozen"] = int(out["frozen"]) + 1
		if settled:
			out["settled"] = int(out["settled"]) + 1
		if sleeping:
			out["sleeping"] = int(out["sleeping"]) + 1
		if settled or frozen:
			continue
		out["unsettled"] = int(out["unsettled"]) + 1
		var speed := body.linear_velocity.length()
		var spin := body.angular_velocity.length()
		out["max_speed"] = maxf(float(out["max_speed"]), speed)
		out["max_spin"] = maxf(float(out["max_spin"]), spin)
		if speed > 0.05 or spin > 0.2:
			out["moving"] = int(out["moving"]) + 1
		if sleeping:
			continue
		out["awake"] = int(out["awake"]) + 1
		if speed < 0.2 and spin < 0.5:
			var id := body.get_instance_id()
			seen_calm[id] = true
			var streak := int(calm_streak.get(id, 0)) + 1
			calm_streak[id] = streak
			out["max_calm_streak"] = maxi(int(out["max_calm_streak"]), streak)
			if streak >= 3:
				jitter_ids[id] = true
	for id in calm_streak.keys():
		if not seen_calm.has(id):
			calm_streak.erase(id)
	return out


func _group(cells: Array[Vector3i], mat := VoxelMaterials.CONCRETE) -> Dictionary:
	var lo: Vector3i = cells[0]
	var hi: Vector3i = cells[0]
	for c in cells:
		lo = Vector3i(mini(lo.x, c.x), mini(lo.y, c.y), mini(lo.z, c.z))
		hi = Vector3i(maxi(hi.x, c.x), maxi(hi.y, c.y), maxi(hi.z, c.z))
	var size := Vector3(hi - lo + Vector3i.ONE) * 0.5
	var center := Vector3(lo) * 0.5 + size * 0.5
	return {
		"cells": cells,
		"material": mat,
		"count": cells.size(),
		"size": size,
		"center": center,
	}


func _read() -> Array[Transform3D]:
	return _debris.call("body_pieces")


func _flat_count(pieces: Array[Transform3D]) -> int:
	var flat := 0
	for xf in pieces:
		var scaled: Vector3 = xf.basis.get_scale()
		var longest := maxf(scaled.x, maxf(scaled.y, scaled.z))
		var shortest := minf(scaled.x, minf(scaled.y, scaled.z))
		if longest > 0.0 and shortest / longest < 0.55:
			flat += 1
	return flat


func _scales_differ(pieces: Array[Transform3D]) -> bool:
	if pieces.size() < 2:
		return false
	var first: Vector3 = pieces[0].basis.get_scale()
	for i in range(1, pieces.size()):
		if not pieces[i].basis.get_scale().is_equal_approx(first):
			return true
	return false


func _turns_differ(pieces: Array[Transform3D]) -> bool:
	if pieces.size() < 2:
		return false
	var first := pieces[0].basis.orthonormalized().get_rotation_quaternion()
	for i in range(1, pieces.size()):
		var q := pieces[i].basis.orthonormalized().get_rotation_quaternion()
		if absf(first.dot(q)) < 0.999:
			return true
	return false


func _meshes_differ(pieces: Array[Transform3D]) -> bool:
	for i in pieces.size():
		for j in range(i + 1, pieces.size()):
			if pieces[i].origin.distance_to(pieces[j].origin) > 0.001:
				return true
	return false


func _scale_text(pieces: Array[Transform3D]) -> String:
	var text := ""
	for xf in pieces:
		if not text.is_empty():
			text += ","
		var s: Vector3 = xf.basis.get_scale()
		text += "%.2fx%.2fx%.2f" % [s.x, s.y, s.z]
	return text


func _finish() -> void:
	if _failed:
		print("RUBBLE_RESULT: FAIL")
		quit(1)
	else:
		print("RUBBLE_RESULT: OK")
		quit(0)
