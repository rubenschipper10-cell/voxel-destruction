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

	_main.call("reset_map")
	await create_timer(0.2).timeout
	_finish()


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
