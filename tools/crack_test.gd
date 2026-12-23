extends SceneTree

## Piece 20 crack checks:
##   TIMING   hit fan is instant, the line grows in 0.15-0.6 s along cells
##            that lose support
##   BARRIER  a crack front stops at a material change (wood -> concrete)
##   EDGE     a cracked cell that drops keeps a cracked broken face
##   COST     crack step time stays small
## Run: godot --headless --fixed-fps 60 --path . --script res://tools/crack_test.gd

const CELL := 0.5

var _main: Node
var _player: CharacterBody3D
var _weapons: Node3D
var _world: VoxelWorld
var _debris: Node
var _started := false
var _t := 0.0
var _failed := false


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	current_scene = _main


func _process(delta: float) -> bool:
	_t += delta
	if not _started and _t > 0.4:
		_started = true
		_run()
	return false


func _run() -> void:
	_player = _main.get_node("Player") as CharacterBody3D
	_weapons = _player.get_node("Head/Camera/Weapons") as Node3D
	_world = _main.get_node("VoxelWorld") as VoxelWorld
	_debris = _main.get_node("Debris")
	await _reset()
	await _test_timing()
	await _reset()
	await _test_barrier()
	await _reset()
	await _test_edge()
	var cost: Dictionary = _world.crack_cost_stats()
	var steps := int(cost.get("steps", 0))
	var total := int(cost.get("usec_total", 0))
	var avg := float(total) / float(maxi(1, steps))
	print("CRACK_COST steps=%d avg_us=%.1f max_us=%d blocked_mat=%d removed=%d" % [
		steps, avg, int(cost.get("usec_max", 0)),
		int(cost.get("blocked_mat", 0)), int(cost.get("removed", 0)),
	])
	_check(steps > 0, "crack step never ran")
	_check(int(cost.get("usec_max", 0)) < 8000, "crack step over 8 ms")
	await _probe_real("rocket", 1, 2.2)
	await _probe_real("nuke", 3, 3.0)
	await _reset()
	print("CRACK_RESULT: %s" % ("FAILED" if _failed else "OK"))
	quit(1 if _failed else 0)


func _check(ok: bool, msg: String) -> void:
	if ok:
		return
	_failed = true
	push_error("crack_test: " + msg)
	print("CRACK_FAIL: " + msg)


func _reset() -> void:
	_main.call("reset_map")
	await _wait(0.25)


## Real weapon hit: measure crack ticks after the shot inside the normal tick.
func _probe_real(label: String, weapon: int, wait_s: float) -> void:
	await _reset()
	_weapons.call("set_active", weapon)
	if weapon == 3:
		_player.global_position = Vector3(52.0, 1.3, 52.0)
		_player.rotation = Vector3(0.0, PI, 0.0)
	else:
		_player.global_position = Vector3(22.0, 1.3, 12.0)
		_player.rotation = Vector3(0.0, PI, 0.0)
	_player.velocity = Vector3.ZERO
	await _wait(0.5)
	_weapons.call("fire")
	await _wait(wait_s)
	var c: Dictionary = _world.crack_cost_stats()
	var steps := int(c.get("steps", 0))
	var total := int(c.get("usec_total", 0))
	print("CRACK_REAL %s steps=%d avg_us=%.1f max_us=%d blocked_mat=%d removed=%d fronts=%d cracked=%d broken=%d" % [
		label, steps, float(total) / float(maxi(1, steps)), int(c.get("usec_max", 0)),
		int(c.get("blocked_mat", 0)), int(c.get("removed", 0)), _world.active_crack_fronts(),
		_world.cracked_count(), _world.crack_broken_total(),
	])


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


## Finds an empty high strip of `length` cells along +X and returns its start.
func _find_air_strip(length: int) -> Vector3i:
	var grid: PackedByteArray = _world._grid
	for gy in range(44, 20, -1):
		for gz in range(180, 240):
			for gx in range(180, 236):
				var ok := true
				for dx in range(-1, length + 1):
					if int(grid[_world._idx(gx + dx, gy, gz)]) != 0 or int(grid[_world._idx(gx + dx, gy, gz - 1)]) != 0 or int(grid[_world._idx(gx + dx, gy + 1, gz)]) != 0:
						ok = false
						break
				if ok:
					return Vector3i(gx, gy, gz)
	return Vector3i(-1, -1, -1)


func _place_strip(start: Vector3i, mats: Array) -> void:
	var grid: PackedByteArray = _world._grid
	for i in mats.size():
		grid[_world._idx(start.x + i, start.y, start.z)] = int(mats[i])
	_world._grid = grid


func _damage_at(gx: int, gy: int, gz: int) -> int:
	var c: PackedByteArray = _world._grid
	if int(c[_world._idx(gx, gy, gz)]) == 0:
		return -1
	var d: PackedByteArray = _world._damage
	return int(d[_world._idx(gx, gy, gz)])


func _test_timing() -> void:
	var start := _find_air_strip(10)
	_check(start.x >= 0, "no air strip for crack timing test")
	if start.x < 0:
		return
	var mats: Array = []
	for _i in 9:
		mats.append(VoxelMaterials.WOOD)
	_place_strip(start, mats)
	var removed := Vector3((start.x + 0.5) * CELL, (start.y + 0.5) * CELL, (start.z - 1 + 0.5) * CELL)
	var t_hit := float(_world._time)
	var hit_pos: Array[Vector3] = [removed]
	_world.call("_crack_rim", hit_pos, PackedByteArray(), AABB())
	var fan := _damage_at(start.x, start.y, start.z)
	var before := int(_world.cracked_count())
	_check(fan == 1, "hit fan did not mark the seed cell at once")
	var t_first := -1.0
	var t_last := -1.0
	var last_count := 1
	var history: Array[String] = []
	var elapsed := 0.0
	while elapsed < 0.36:
		await process_frame
		elapsed = float(_world._time) - t_hit
		var count := 0
		for i in 8:
			if _damage_at(start.x + i, start.y, start.z) > 0:
				count += 1
		if count > last_count:
			if t_first < 0.0:
				t_first = elapsed
			t_last = elapsed
			history.append("%.2f:%d" % [elapsed, count])
			last_count = count
	var grown := int(_world.cracked_count()) - before
	var span := t_last - t_first
	print("CRACK_TIMING material=wood fan_cells=1 first_growth_s=%.3f last_growth_s=%.3f span_s=%.3f cells=%d history=%s" % [
		t_first, t_last, span, last_count, ",".join(history),
	])
	_check(t_first >= 0.07, "crack growth came too early (%.3f s)" % t_first)
	_check(t_first >= 0.15 or span >= 0.15, "crack growth span under 0.15 s (first=%.3f span=%.3f)" % [t_first, span])
	_check(t_last <= 0.60, "crack growth took over 0.6 s (%.3f)" % t_last)
	_check(grown >= 2, "crack line did not grow (%d new cells)" % grown)
	_check(last_count >= 3, "crack line too short (%d cells)" % last_count)


func _test_barrier() -> void:
	var start := _find_air_strip(6)
	_check(start.x >= 0, "no air strip for crack barrier test")
	if start.x < 0:
		return
	_place_strip(start, [VoxelMaterials.WOOD, VoxelMaterials.WOOD, VoxelMaterials.CONCRETE, VoxelMaterials.CONCRETE, VoxelMaterials.CONCRETE])
	var blocked0 := int(_world.crack_cost_stats().get("blocked_mat", 0))
	var removed := Vector3((start.x + 0.5) * CELL, (start.y + 0.5) * CELL, (start.z - 1 + 0.5) * CELL)
	var hit_pos: Array[Vector3] = [removed]
	_world.call("_crack_rim", hit_pos, PackedByteArray(), AABB())
	await _wait(0.75)
	var blocked1 := int(_world.crack_cost_stats().get("blocked_mat", 0))
	var wood0 := _damage_at(start.x, start.y, start.z)
	var wood1 := _damage_at(start.x + 1, start.y, start.z)
	var concrete := 0
	for i in range(2, 5):
		if _damage_at(start.x + i, start.y, start.z) > 0:
			concrete += 1
	print("CRACK_BARRIER wood_damage=%d,%d concrete_cracked=%d blocked_mat=%d" % [
		wood0, wood1, concrete, blocked1 - blocked0,
	])
	_check(wood0 > 0, "wood seed not cracked")
	_check(concrete == 0, "crack passed from wood into concrete")
	_check(blocked1 - blocked0 > 0, "material change was not counted")


func _test_edge() -> void:
	var grid: PackedByteArray = _world._grid
	var damage: PackedByteArray = _world._damage
	var found := Vector3i(-1, -1, -1)
	# Find an exposed concrete wall cell on a building face.
	for gz in range(8, 60):
		for gx in range(8, 70):
			for gy in [6, 8, 5, 10]:
				var i := _world._idx(gx, gy, gz)
				if int(grid[i]) != VoxelMaterials.CONCRETE:
					continue
				var exposed := int(grid[_world._idx(gx, gy, gz - 1)]) == 0 or int(grid[_world._idx(gx, gy, gz + 1)]) == 0 or int(grid[_world._idx(gx - 1, gy, gz)]) == 0 or int(grid[_world._idx(gx + 1, gy, gz)]) == 0
				if exposed and int(grid[_world._idx(gx, gy + 1, gz)]) != 0:
					found = Vector3i(gx, gy, gz)
					break
			if found.x >= 0:
				break
		if found.x >= 0:
			break
	_check(found.x >= 0, "no concrete wall cell for crack edge test")
	if found.x < 0:
		return
	var hit := Vector3((found.x + 0.5) * CELL, (found.y + 0.5) * CELL, (found.z + 0.5) * CELL)
	_world.destroy_sphere(hit, 1.4)
	await _wait(0.12)
	# Find a cracked solid cell next to the hole, then drop it by hand.
	var pick := Vector3i(-1, -1, -1)
	var pick_mat := 0
	var grid2: PackedByteArray = _world._grid
	var damage2: PackedByteArray = _world._damage
	for gz in range(found.z - 6, found.z + 7):
		for gy in range(1, 10):
			for gx in range(found.x - 6, found.x + 7):
				var i := _world._idx(gx, gy, gz)
				if int(grid2[i]) != 0 and int(damage2[i]) > 0:
					pick = Vector3i(gx, gy, gz)
					pick_mat = int(grid2[i])
					break
			if pick.x >= 0:
				break
		if pick.x >= 0:
			break
	_check(pick.x >= 0, "no cracked cell found after hit")
	if pick.x < 0:
		return
	var level := _damage_at(pick.x, pick.y, pick.z)
	var p := Vector3((pick.x + 0.5) * CELL, (pick.y + 0.5) * CELL, (pick.z + 0.5) * CELL)
	var removed := _world._remove_cell(pick.x, pick.y, pick.z)
	_check(removed == pick_mat, "could not remove cracked cell")
	_check(_world.crack_removed_count() > 0, "removed cracked cell was not recorded")
	var before_pieces := int((_debris.call("material_reaction_stats") as Dictionary).get("cracked_pieces", 0))
	var p_arr: Array[Vector3] = [p]
	_debris.call("spawn_rubble", p_arr, PackedByteArray([pick_mat]), hit, 0.0)
	await _wait(0.25)
	var stats: Dictionary = _debris.call("material_reaction_stats")
	var after_pieces := int(stats.get("cracked_pieces", 0))
	var bodies: Array = _debris._active
	var tagged := 0
	var max_look := 0.0
	for b in bodies:
		if is_instance_valid(b) and float(b.get_meta("crack_look", 0.0)) > 0.0:
			tagged += 1
			max_look = maxf(max_look, float(b.get_meta("crack_look", 0.0)))
	print("CRACK_EDGE cell=%s mat=%d level=%d removed_count=%d cracked_pieces=%d->%d bodies_tagged=%d max_look=%.2f" % [
		str(pick), pick_mat, level, _world.crack_removed_count(), before_pieces, after_pieces, tagged, max_look,
	])
	_check(after_pieces > before_pieces, "dropped cracked cell did not tag a piece")
	_check(tagged > 0, "no live body carries the crack edge")
