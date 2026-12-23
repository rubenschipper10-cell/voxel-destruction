extends SceneTree

const PileMetrics = preload("res://scripts/world/pile_metrics.gd")

## Piece 19 chain and material reaction tool.
## Cases: barrel row, car plus barrel, gas pipe to barrel, fire to barrel,
## chain beside an old pile, and a wall that must block the chain. It also
## prints per-material reaction numbers from ChunkGrouping and the live world.
## Run: godot --headless --path . --script res://tools/chain_test.gd

const BARREL_Y := 1.552
const CAR_Y := 1.577
const WALL_FROM := Vector3(14.5, 1.6, 9.0)
const WALL_DIR := Vector3(0.0, 0.0, 30.0)
const CUT_RADIUS := 2.6
const CUT_Y := 3.4

var _main: Node
var _player: CharacterBody3D
var _world: VoxelWorld
var _debris: Node
var _props: PropManager
var _fire: Node
var _failed := false
var _started := false
var _t := 0.0
var _idle_frame_ms := 6.94
var _chain_frame_peak_ms := 0.0


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	current_scene = _main
	Engine.max_physics_steps_per_frame = 8


func _process(delta: float) -> bool:
	_t += delta
	if not _started and _t > 0.4:
		_started = true
		_run()
	return false


func _run() -> void:
	await _wait(0.5)
	_player = _main.get_node("Player") as CharacterBody3D
	_world = _main.get_node("VoxelWorld") as VoxelWorld
	_debris = _main.get_node("Debris")
	_props = _main.get_node("Props") as PropManager
	_fire = _main.get_node("Fire")
	GameSettings.shake = 0
	await _reset()
	var idle: Array[float] = []
	var last_idle := Time.get_ticks_usec()
	for _i in 20:
		await process_frame
		var now_idle := Time.get_ticks_usec()
		idle.append(float(now_idle - last_idle) / 1000.0)
		last_idle = now_idle
	idle.sort()
	_idle_frame_ms = idle[idle.size() / 2]
	await _case_barrel_row()
	await _reset()
	await _case_car()
	await _reset()
	await _case_pipe()
	await _reset()
	await _case_fire()
	await _reset()
	await _case_wall()
	await _reset()
	await _case_pile()
	await _reset()
	await _materials()
	print("CHAIN_RESULT: %s" % ("FAIL" if _failed else "OK"))
	quit(1 if _failed else 0)


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _reset() -> void:
	_main.call("reset_map")
	_props.call("reset_chain_log")
	await _wait(0.45)


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error("chain: " + message)
		_failed = true


func _props_of(kind: String) -> Array[PropBody]:
	var out: Array[PropBody] = []
	for node in get_nodes_in_group("prop"):
		var prop := node as PropBody
		if prop != null and is_instance_valid(prop) and not prop.dead and prop.kind == kind:
			out.append(prop)
	out.sort_custom(func(a: PropBody, b: PropBody) -> bool:
		if absf(a.global_position.x - b.global_position.x) > 0.01:
			return a.global_position.x < b.global_position.x
		return a.global_position.z < b.global_position.z)
	return out


func _move_prop(prop: PropBody, pos: Vector3) -> void:
	prop.global_position = pos
	prop.linear_velocity = Vector3.ZERO
	prop.angular_velocity = Vector3.ZERO
	prop.freeze = true
	prop.sleeping = true


func _spot_clear(xz: Vector2, y := 1.4) -> bool:
	var p := Vector3(xz.x, y, xz.y)
	if _world.cell_material_at(p) != 0:
		return false
	if _world.cell_material_at(Vector3(xz.x, y - 0.55, xz.y)) == 0:
		return false
	return true


func _line_clear(a: Vector2, b: Vector2) -> bool:
	var d := b - a
	var dist := d.length()
	if dist < 0.5:
		return true
	var steps := int(ceil(dist / 0.25))
	for i in range(2, steps - 1):
		var p := a.lerp(b, float(i) / float(steps))
		if _world.cell_material_at(Vector3(p.x, 1.4, p.y)) != 0:
			return false
	return true


func _pick_spot(center: Vector3, stations: Array, radius: float) -> Vector2:
	var best := Vector2(center.x + radius, center.z)
	var best_score := 1.0e9
	for s in stations:
		var base: Vector2 = s
		var dir := Vector2(center.x, center.z) - base
		if dir.length_squared() < 0.0001:
			dir = Vector2(1.0, 0.0)
		dir = dir.normalized()
		var cand := base + dir * radius
		if not _spot_clear(cand) or not _line_clear(Vector2(center.x, center.z), cand):
			var perp := Vector2(-dir.y, dir.x)
			var found := false
			for off in [-perp, perp, -dir, dir]:
				var alt: Vector2 = cand + (off as Vector2) * radius * 0.45
				if _spot_clear(alt) and _line_clear(Vector2(center.x, center.z), alt):
					cand = alt
					found = true
					break
			if not found:
				continue
		var score := cand.distance_squared_to(Vector2(center.x, center.z))
		if score < best_score:
			best_score = score
			best = cand
	return best


func _wait_fired(timeout: float) -> void:
	var t := 0.0
	_chain_frame_peak_ms = 0.0
	var last := Time.get_ticks_usec()
	while t < timeout:
		await process_frame
		var now := Time.get_ticks_usec()
		var frame_ms := float(now - last) / 1000.0
		last = now
		_chain_frame_peak_ms = maxf(_chain_frame_peak_ms, frame_ms)
		t += frame_ms / 1000.0
		var evs: Array = _props.call("chain_events")
		var any := false
		var pending := false
		for e in evs:
			any = true
			if String(e["state"]) == "scheduled":
				pending = true
		if any and not pending:
			await _wait(0.25)
			return
	await _wait(0.25)


func _report(name: String) -> Dictionary:
	var evs: Array = _props.call("chain_events")
	var fails: Array = _props.call("chain_failures")
	var stats: Dictionary = _props.call("chain_stats")
	var load: Dictionary = _world.call("load_stats")
	var delays: Array = []
	var actual: Array = []
	var dists: Array = []
	var cells: Array = []
	var kinds: Array = []
	var spread := 0.0
	var fired := 0
	for e in evs:
		var st := String(e["state"])
		kinds.append(String(e["kind"]))
		if st == "root" or st == "fired":
			fired += 1
		if st == "scheduled" or st == "fired":
			delays.append(int(e["delay_ms"]))
			actual.append(snappedf(float(e["actual_delay_ms"]), 0.1))
			dists.append(snappedf(float(e["distance"]), 0.01))
		cells.append(int(e["cells_broken"]))
		var rp: Vector3 = e.get("root_pos", Vector3.ZERO)
		var tp: Vector3 = e.get("target_pos", Vector3.ZERO)
		if rp.length_squared() > 0.0001 and tp.length_squared() > 0.0001 and (st == "fired" or st == "root"):
			spread = maxf(spread, rp.distance_to(tp))
	var fail_txt: Array = []
	for f in fails:
		fail_txt.append("%s:%s" % [String(f["reason"]), String(f["target"])])
	var peak := int(_debris.call("peak_live_count"))
	var live := int(_debris.call("live_count"))
	var extra_frame_ms := maxf(0.0, _chain_frame_peak_ms - _idle_frame_ms)
	print("CHAIN %s events=%d fired=%d spread=%.2fm delays_ms=%s actual_ms=%s distances_m=%s cells=%s kinds=%s peak_live=%d live=%d extra_ms=%.2f frame_peak_ms=%.2f idle_ms=%.2f worst_chain_ms=%.2f load_usec=%d failed=%s" % [
		name, evs.size(), fired, spread, str(delays), str(actual), str(dists), str(cells), str(kinds),
		peak, live, extra_frame_ms, _chain_frame_peak_ms, _idle_frame_ms, float(stats.get("worst_ms", 0.0)),
		int(load.get("usec", 0)), str(fail_txt),
	])
	return {"events": evs.size(), "fired": fired, "fails": fails, "kinds": kinds, "delays": delays,
		"actual": actual, "spread": spread, "peak": peak, "live": live, "cells": cells}


func _case_barrel_row() -> void:
	var barrels := _props_of("barrel")
	_check(barrels.size() >= 5, "need 5 barrels for the row, found %d" % barrels.size())
	if barrels.size() < 5:
		return
	for i in 5:
		_move_prop(barrels[i], Vector3(63.0 + float(i) * 2.0, BARREL_Y, 6.0))
	await _wait(0.2)
	_props.call("damage", barrels[0].global_position, 0.8, 1.0)
	await _wait_fired(6.5)
	var r := _report("barrel_row")
	_check(r["fired"] >= 5, "barrel row fired only %d of 5" % r["fired"])
	_check(r["spread"] >= 6.0, "barrel row spread only %.2f m" % r["spread"])
	_check(int(r["peak"]) < 200, "barrel row peak live %d >= 200" % int(r["peak"]))
	var fired_steps := 0
	for e in _props.call("chain_events"):
		if String(e["state"]) == "fired" and String(e["target"]) == "barrel":
			fired_steps += 1
			var d := float(e["delay_ms"])
			_check(d >= 39.0 and d <= 121.0, "barrel row step delay %.0f ms outside 40-120" % d)
	_check(fired_steps >= 4, "barrel row chain targets only %d" % fired_steps)
	# Firing order must follow blast distance from the first barrel. A barrel
	# reached by a second hop fires after the ones the first blast reached.
	var fired_list: Array = []
	for e in _props.call("chain_events"):
		if String(e["state"]) != "fired" and String(e["state"]) != "root":
			continue
		var rp: Vector3 = e.get("root_pos", Vector3.ZERO)
		var tp: Vector3 = e.get("target_pos", Vector3.ZERO)
		if rp.length_squared() < 0.0001 or tp.length_squared() < 0.0001:
			continue
		fired_list.append({"at": int(e.get("at_ms", 0)), "d": rp.distance_to(tp)})
	fired_list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["at"]) < int(b["at"]))
	var last_d := -1.0
	for item in fired_list:
		var d := float(item["d"])
		_check(d + 0.05 >= last_d, "barrel row fired out of blast-distance order (%.2f after %.2f)" % [d, last_d])
		last_d = maxf(last_d, d)


func _case_car() -> void:
	var cars := _props_of("car")
	var barrels := _props_of("barrel")
	_check(cars.size() >= 2 and barrels.size() >= 1, "car case needs 2 cars and a barrel")
	if cars.size() < 2 or barrels.size() < 1:
		return
	_move_prop(cars[0], Vector3(64.0, CAR_Y, 6.0))
	_move_prop(cars[1], Vector3(68.5, CAR_Y, 6.0))
	_move_prop(barrels[0], Vector3(63.0, BARREL_Y, 9.0))
	await _wait(0.2)
	_props.call("damage", cars[0].global_position, 0.8, 1.0)
	await _wait_fired(7.5)
	var r := _report("car_barrel")
	var has_car := false
	var has_barrel := false
	for e in _props.call("chain_events"):
		if String(e["state"]) == "fired" and String(e["kind"]) == "car_car":
			has_car = true
		if String(e["state"]) == "fired" and String(e["kind"]) == "car_barrel":
			has_barrel = true
	_check(has_car, "car fuse did not reach the second car")
	_check(has_barrel, "car fuse did not reach the fuel barrel")
	_check(int(r["peak"]) < 200, "car chain peak live %d >= 200" % int(r["peak"]))


func _case_pipe() -> void:
	var gas := _world.live_gas_barrels()
	_check(gas.size() > 0, "no live gas barrel in the map")
	if gas.is_empty():
		return
	var gc: Vector3 = gas[0]
	var barrels := _props_of("barrel")
	if barrels.size() < 2:
		_check(false, "pipe case needs 2 prop barrels")
		return
	var offs := [Vector3(2.6, 0, 0), Vector3(-2.6, 0, 0), Vector3(0, 0, 2.6), Vector3(0, 0, -2.6),
		Vector3(1.9, 0, 1.9), Vector3(-1.9, 0, 1.9), Vector3(1.9, 0, -1.9), Vector3(-1.9, 0, -1.9)]
	var chosen: Array[Vector3] = []
	for off in offs:
		var p: Vector3 = gc + (off as Vector3)
		var xz := Vector2(p.x, p.z)
		if not _spot_clear(xz):
			continue
		if not _line_clear(Vector2(gc.x, gc.z), xz):
			continue
		var too_close := false
		for c in chosen:
			if Vector2(c.x, c.z).distance_to(xz) < 1.2:
				too_close = true
		if too_close:
			continue
		chosen.append(p)
		if chosen.size() >= 2:
			break
	_check(chosen.size() >= 1, "no clear spot for a barrel beside the gas pipe")
	if chosen.is_empty():
		return
	for i in chosen.size():
		_move_prop(barrels[i], Vector3(chosen[i].x, BARREL_Y, chosen[i].z))
	await _wait(0.2)
	_world.destroy_sphere(Vector3(gc.x, 2.0, gc.z), 1.2)
	await _wait_fired(4.5)
	var r := _report("pipe_barrel")
	var has_pipe := false
	for e in _props.call("chain_events"):
		if String(e["state"]) == "fired" and String(e["kind"]) == "pipe_barrel":
			has_pipe = true
	_check(has_pipe, "broken pipe did not light its fuel barrel")
	_check(int(r["peak"]) < 200, "pipe chain peak live %d >= 200" % int(r["peak"]))


func _find_material(center: Vector3, radius: float, mat: int) -> Vector3i:
	var r := int(ceil(radius / 0.5))
	var c := Vector3i(int(floor(center.x / 0.5)), int(floor(center.y / 0.5)), int(floor(center.z / 0.5)))
	for dy in range(-r, r + 1):
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var cell := Vector3i(c.x + dx, c.y + dy, c.z + dz)
				if _world.cell_material(cell.x, cell.y, cell.z) == mat:
					return cell
	return Vector3i(-1, -1, -1)


func _case_fire() -> void:
	var wood := _find_material(Vector3(9.0, 2.0, 46.0), 4.0, VoxelMaterials.WOOD)
	_check(wood.x >= 0, "no wood near the warehouse for the fire chain")
	if wood.x < 0:
		return
	var wc := Vector3((wood.x + 0.5) * 0.5, (wood.y + 0.5) * 0.5, (wood.z + 0.5) * 0.5)
	var barrels := _props_of("barrel")
	if barrels.is_empty():
		_check(false, "fire case needs a barrel")
		return
	var spot := Vector2(wc.x + 1.7, wc.z)
	var found := false
	for k in 16:
		var ang := TAU * float(k) / 16.0
		var cand := Vector2(wc.x + cos(ang) * 1.7, wc.z + sin(ang) * 1.7)
		if _spot_clear(cand) and _line_clear(Vector2(wc.x, wc.z), cand):
			spot = cand
			found = true
			break
	_check(found, "no clear barrel spot beside the wood cell")
	if not found:
		return
	_move_prop(barrels[0], Vector3(spot.x, BARREL_Y, spot.y))
	await _wait(0.2)
	var lit: bool = bool(_fire.call("ignite_cell", wood.x, wood.y, wood.z))
	_check(lit, "wood cell did not accept fire")
	await _wait(4.2)
	var r := _report("fire_barrel")
	var has_fire := false
	var fire_ms := -1.0
	for e in _props.call("chain_events"):
		if String(e["kind"]) == "fire_barrel" and String(e["state"]) == "fired":
			has_fire = true
			fire_ms = float(e.get("fire_ms", -1.0))
	_check(has_fire, "fire in the wood did not reach the barrel")
	_check(fire_ms >= 0.0, "fire chain has no time stamp")
	print("CHAIN fire_latency fire_to_barrel_ms=%.0f" % fire_ms)
	_check(int(r["peak"]) < 200, "fire chain peak live %d >= 200" % int(r["peak"]))


func _wall_hit() -> Dictionary:
	var space := _player.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(WALL_FROM, WALL_FROM + WALL_DIR, 1)
	return space.intersect_ray(query)


func _case_wall() -> void:
	var hit := _wall_hit()
	_check(not hit.is_empty(), "wall ray missed")
	if hit.is_empty():
		return
	var point: Vector3 = hit["position"]
	var wall_z := point.z
	var barrels := _props_of("barrel")
	if barrels.size() < 2:
		_check(false, "wall case needs 2 barrels")
		return
	var root_pos := Vector3(14.5, BARREL_Y, wall_z - 4.1)
	var target_pos := Vector3(14.5, BARREL_Y, wall_z + 1.5)
	_move_prop(barrels[0], root_pos)
	_move_prop(barrels[1], target_pos)
	await _wait(0.2)
	var blocked: bool = bool(_props.call("_wall_between", root_pos, target_pos))
	_props.call("damage", root_pos, 0.8, 1.0)
	await _wait_fired(5.5)
	var r := _report("wall_block")
	var wall_fail := false
	for f in _props.call("chain_failures"):
		if String(f["reason"]) == "wall_blocked":
			wall_fail = true
	var chain_fired := 0
	for e in _props.call("chain_events"):
		if String(e["state"]) == "fired" and String(e["source"]) != "":
			chain_fired += 1
	print("CHAIN wall_block_extra ray_blocked=%s wall_fail=%s target_alive=%s dist=%.2fm" % [
		str(blocked), str(wall_fail), str(not barrels[1].dead), root_pos.distance_to(target_pos),
	])
	_check(blocked, "wall ray between the two barrels did not find the wall")
	_check(wall_fail, "blocked target was not reported as a failed chain")
	_check(chain_fired == 0, "chain fired %d target(s) through the wall" % chain_fired)
	_check(not barrels[1].dead, "the barrel behind the wall still exploded")
	_check(int(r["peak"]) < 200, "wall case peak live %d >= 200" % int(r["peak"]))


func _case_pile() -> void:
	var hit := _wall_hit()
	_check(not hit.is_empty(), "pile wall ray missed")
	if hit.is_empty():
		return
	var point: Vector3 = hit["position"]
	_world.destroy_sphere(Vector3(point.x, CUT_Y, point.z + 0.15), CUT_RADIUS)
	await _wait(5.2)
	var old_cells := PileMetrics.cells(_debris)
	var anchor := PileMetrics.centroid(old_cells)
	if Vector2(anchor.x - point.x, anchor.z - point.z).length() < 0.5:
		anchor = Vector3(point.x, 1.0, point.z)
	var merged0 := int(_debris.call("merged_count"))
	var heap0 := int(_debris.call("heap_pieces"))
	var woken0 := int(_debris.call("woken_count"))
	var live0 := int(_debris.call("live_count"))
	var peak0 := int(_debris.call("peak_live_count"))
	var barrels := _props_of("barrel")
	if barrels.size() < 2:
		_check(false, "pile case needs 2 barrels")
		return
	var root_xz := _pick_spot(anchor, [Vector2(anchor.x, anchor.z), Vector2(anchor.x + 2.0, anchor.z),
		Vector2(anchor.x - 2.0, anchor.z), Vector2(anchor.x, anchor.z + 2.0)], 3.2)
	var root_pos := Vector3(root_xz.x, BARREL_Y, root_xz.y)
	var second_xz := Vector2(root_xz.x + 2.0, root_xz.y)
	if not _spot_clear(second_xz) or not _line_clear(root_xz, second_xz):
		second_xz = Vector2(root_xz.x - 2.0, root_xz.y)
	if not _spot_clear(second_xz) or not _line_clear(root_xz, second_xz):
		second_xz = Vector2(root_xz.x, root_xz.y - 2.0)
	_move_prop(barrels[0], root_pos)
	_move_prop(barrels[1], Vector3(second_xz.x, BARREL_Y, second_xz.y))
	await _wait(0.2)
	_props.call("damage", root_pos, 0.8, 1.0)
	await _wait_fired(6.5)
	var r := _report("pile_chain")
	var woken := int(_debris.call("woken_count")) - woken0
	var heap1 := int(_debris.call("heap_pieces"))
	var merged1 := int(_debris.call("merged_count"))
	var live1 := int(_debris.call("live_count"))
	var peak1 := int(_debris.call("peak_live_count"))
	print("CHAIN pile_effect anchor=%.2f,%.2f merged=%d->%d heap_pieces=%d->%d woken=+%d live_at_chain=%d live_now=%d peak_before=%d peak_after=%d root_dist=%.2fm" % [
		anchor.x, anchor.z, merged0, merged1, heap0, heap1, woken, live0, live1, peak0, peak1,
		root_pos.distance_to(anchor),
	])
	_check(merged0 > 0, "old pile had no merged heap records before the chain")
	_check(woken > 0, "chain beside the old pile woke no heap record")
	_check(heap0 - heap1 <= 100, "old heap lost %d cells (exploded)" % (heap0 - heap1))
	_check(heap1 - heap0 <= 100, "old heap grew by %d cells into live bodies" % (heap1 - heap0))
	_check(peak1 < 200, "pile chain peak live %d >= 200" % peak1)
	_check(int(r["fired"]) >= 2, "pile chain fired only %d events" % int(r["fired"]))


func _sample_piece(cells: Array[Vector3i], mat: int) -> Dictionary:
	var mats := PackedByteArray()
	for i in cells.size():
		mats.append(mat)
	return {"cells": cells, "material": mat, "size": ChunkGrouping._size_of(cells), "count": cells.size(), "center": Vector3.ZERO}


func _group_sizes(groups: Array) -> Array:
	var out: Array = []
	for g in groups:
		out.append(int((g as Dictionary).get("count", ((g as Dictionary).get("cells", []) as Array).size())))
	return out


func _synthetic_mat(label: String, mat: int, dims: Vector3i) -> int:
	var cells: Array[Vector3i] = []
	var mats := PackedByteArray()
	for z in dims.z:
		for y in dims.y:
			for x in dims.x:
				cells.append(Vector3i(x, y, z))
				mats.append(mat)
	var groups := ChunkGrouping.group(cells, mats)
	var first: Dictionary = groups[0] if not groups.is_empty() else _sample_piece(cells, mat)
	var weak := ChunkGrouping.weak_split(first, 3)
	var piece := _sample_piece(cells, mat)
	var weak_all := ChunkGrouping.weak_split(piece, 3)
	var gs := _group_sizes(groups)
	var ws := _group_sizes(weak_all)
	print("MATERIAL %s mat=%d cells=%d group_pieces=%d group_sizes=%s weak_from_group=%d weak_from_piece=%d weak_sizes=%s" % [
		label, mat, cells.size(), groups.size(), str(gs), weak.size(), weak_all.size(), str(ws),
	])
	return groups.size()


func _materials() -> void:
	var slab_pieces := _synthetic_mat("concrete_slab_5x1x5", VoxelMaterials.CONCRETE, Vector3i(5, 1, 5))
	_check(slab_pieces == 1, "a 25-cell concrete slab did not stay one piece (%d pieces)" % slab_pieces)
	_synthetic_mat("concrete_slab_6x1x6", VoxelMaterials.CONCRETE, Vector3i(6, 1, 6))
	_synthetic_mat("concrete_small_3x1x3", VoxelMaterials.CONCRETE, Vector3i(3, 1, 3))
	_synthetic_mat("brick_block_3x4x3", VoxelMaterials.BRICK, Vector3i(3, 4, 3))
	_synthetic_mat("wood_thin_1x1x8", VoxelMaterials.WOOD, Vector3i(1, 1, 8))
	_synthetic_mat("wood_thick_4x4x4", VoxelMaterials.WOOD, Vector3i(4, 4, 4))
	_synthetic_mat("wood_plank_8x1x2", VoxelMaterials.WOOD, Vector3i(8, 1, 2))
	_synthetic_mat("metal_panel_1x6x6", VoxelMaterials.METAL, Vector3i(1, 6, 6))
	_synthetic_mat("glass_pane_1x5x5", VoxelMaterials.GLASS, Vector3i(1, 5, 5))
	_synthetic_mat("asphalt_slab_6x1x6", VoxelMaterials.ASPHALT, Vector3i(6, 1, 6))

	# Real collapse stats: brick apartment wall cut, rebar holds, load pass.
	await _reset()
	var hit := _wall_hit()
	if not hit.is_empty():
		var point: Vector3 = hit["position"]
		_world.destroy_sphere(Vector3(point.x, CUT_Y, point.z + 0.15), CUT_RADIUS)
		await _wait(1.6)
		var reb: Dictionary = _world.call("rebar_stats")
		var lod: Dictionary = _world.call("load_stats")
		print("MATERIAL concrete_brick_live rebar_held=%d rebar_dropped=%d rebar_pending=%d rebar_peak=%d rebar_region_solid=%d rebar_region_rebar=%d rebar_region_cap=%d rebar_scope=%d load_base_lost=%d load_both_ends=%d load_sagging=%d load_passes=%d load_usec_max=%d load_usec_total=%d collect_usec=%d support_usec=%d" % [
			int(reb.get("held", 0)), int(reb.get("dropped", 0)), int(reb.get("pending", 0)),
			int(reb.get("peak", 0)), int(reb.get("region_solid", 0)), int(reb.get("region_rebar", 0)), int(reb.get("region_cap", 0)), int(reb.get("scope_rebar", 0)),
			int(lod.get("total_base_lost", 0)), int(lod.get("total_both_ends", 0)), int(lod.get("total_sagging", 0)),
			int(lod.get("passes", 0)), int(lod.get("usec_max", 0)), int(lod.get("usec_total", 0)),
			_world.last_collect_usec, _world.last_support_usec,
		])
		_check(int(reb.get("held", 0)) > 0, "no rebar cells held on the brick wall cut")
		_check(int(reb.get("pending", 0)) <= 64, "tiny wall active rebar holds above 64")
		_check(int(reb.get("peak", 0)) <= 64, "tiny wall peak rebar holds above 64")
		var rebar_cap := int(reb.get("region_cap", 0))
		var window_rebar := int(reb.get("scope_rebar", 0))
		_check(rebar_cap >= 6 and rebar_cap == maxi(6, int(round(float(window_rebar) * 0.5))), "rebar cap does not follow the swept window rebar volume")
		_check(int(lod.get("usec_max", 0)) > 0, "load pass script time was not measured")

	# Real asphalt rim ring on the road.
	await _reset()
	_world.destroy_sphere(Vector3(66.0, 1.1, 6.0), 1.4)
	await _wait(0.9)
	var rim: Dictionary = _world.call("rim_stats")
	print("MATERIAL asphalt_live rim_dropped=%d rim_delay_ms=%.0f rim_jobs_pending=%d" % [
		int(rim.get("dropped", 0)), float(rim.get("last_delay_ms", 0.0)), int(rim.get("jobs", 0)),
	])
	_check(int(rim.get("dropped", 0)) > 0, "asphalt rim dropped no cells")
	_check(float(rim.get("last_delay_ms", 0.0)) >= 180.0 and float(rim.get("last_delay_ms", 0.0)) <= 430.0,
		"asphalt rim delay %.0f ms outside 0.2-0.4 s" % float(rim.get("last_delay_ms", 0.0)))

	# Real glass pane: crack fan spreads, then the held batch falls.
	await _reset()
	var glass := _find_material(Vector3(47.0, 2.0, 12.2), 3.5, VoxelMaterials.GLASS)
	_check(glass.x >= 0, "no glass pane found near the shop front")
	if glass.x >= 0:
		var gp := Vector3((glass.x + 0.5) * 0.5, (glass.y + 0.5) * 0.5, (glass.z + 0.5) * 0.5)
		var before_fronts := int(_world.crack_spread_events())
		var res: Dictionary = _world.destroy_sphere(gp, 1.1)
		var mats: PackedByteArray = res["materials"]
		var positions: Array[Vector3] = res["positions"]
		var carved_glass := 0
		for m in mats:
			if int(m) == VoxelMaterials.GLASS:
				carved_glass += 1
		_debris.call("spawn_rubble", positions, mats, gp, 1.2)
		await _wait(0.25)
		var mid: Dictionary = _debris.call("material_reaction_stats")
		var mid_live := int(_debris.call("live_count"))
		await _wait(0.6)
		var late: Dictionary = _debris.call("material_reaction_stats")
		var after_fronts := int(_world.crack_spread_events())
		print("MATERIAL glass_live carved=%d carved_glass=%d mats=%d batches=%d pieces=%d live_025s=%d live_085s=%d crack_fronts=%d->%d hold_ms=160" % [
			int(res["count"]), carved_glass, mats.size(), int(late.get("glass_batches", 0)),
			int(late.get("glass_pieces", 0)), mid_live, int(_debris.call("live_count")),
			before_fronts, after_fronts,
		])
		_check(carved_glass > 0, "glass carve removed no glass cells")
		_check(int(late.get("glass_batches", 0)) > 0, "glass did not use the held batch path")
		_check(int(late.get("glass_pieces", 0)) > 0, "glass batch has no pieces")
		_check(after_fronts >= before_fronts, "crack fronts went backwards")

	# Real metal hinge: held metal panel strips drop with an angular kick.
	await _reset()
	var metal_cells: Array[Vector3i] = []
	var metal_mats := PackedByteArray()
	for y in 5:
		for z in 5:
			metal_cells.append(Vector3i(120, 4 + y, 110 + z))
			metal_mats.append(VoxelMaterials.METAL)
	var mgroups := ChunkGrouping.group(metal_cells, metal_mats)
	var h0 := int((_debris.call("material_reaction_stats") as Dictionary).get("hinge_drops", 0))
	_debris.call("spawn_chunks", mgroups, Vector3(0.0, 0.0, -1.0), 0.2, 1.0)
	await _wait(0.8)
	var h1 := int((_debris.call("material_reaction_stats") as Dictionary).get("hinge_drops", 0))
	print("MATERIAL metal_live groups=%d held_hinge_drop=%d hold_ms=200 peak_live=%d" % [
		mgroups.size(), h1 - h0, int(_debris.call("peak_live_count")),
	])
	_check(mgroups.size() >= 2, "metal panel did not come out as strips")
	_check(h1 - h0 > 0, "held metal panel did not hinge on release")

	# Real load pass: cut the base of a concrete tower column. The column
	# above loses its base, the floor slab over it sags, and a local collapse
	# follows. Counters and script time come from the same box pass.
	await _reset()
	var col_mat := _world.cell_material(212, 3, 96)
	var col_before := _world.collapsed_total
	var dest_before := _world.destroyed_total
	var res_col: Dictionary = _world.destroy_sphere(Vector3(106.25, 1.4, 48.25), 1.5)
	await _wait(1.8)
	var lod3: Dictionary = _world.call("load_stats")
	var reb3: Dictionary = _world.call("rebar_stats")
	var dest_delta := _world.destroyed_total - dest_before
	print("MATERIAL load_column_live column_mat=%d base_lost=%d both_ends=%d sagging=%d passes=%d load_usec_max=%d load_usec_total=%d collect_usec=%d carved=%d destroyed_after=+%d rebar_held=%d rebar_dropped=%d collapsed=+%d peak_live=%d" % [
		col_mat, int(lod3.get("total_base_lost", 0)), int(lod3.get("total_both_ends", 0)), int(lod3.get("total_sagging", 0)),
		int(lod3.get("passes", 0)), int(lod3.get("usec_max", 0)), int(lod3.get("usec_total", 0)),
		_world.last_collect_usec, int(res_col["count"]), dest_delta,
		int(reb3.get("held", 0)), int(reb3.get("dropped", 0)),
		_world.collapsed_total - col_before, int(_debris.call("peak_live_count")),
	])
	_check(col_mat == VoxelMaterials.CONCRETE, "tower column cell was not concrete (%d)" % col_mat)
	_check(int(lod3.get("total_base_lost", 0)) + int(lod3.get("total_both_ends", 0)) + int(lod3.get("total_sagging", 0)) > 0,
		"load pass counters stayed zero on a column base cut")
	_check(int(lod3.get("usec_max", 0)) > 0, "load pass script time was zero on the column cut")
	_check(dest_delta > int(res_col["count"]) or _world.collapsed_total - col_before > 0,
		"column base cut dropped no held or unsupported cells (destroyed +%d, carved %d)" % [dest_delta, int(res_col["count"])])
