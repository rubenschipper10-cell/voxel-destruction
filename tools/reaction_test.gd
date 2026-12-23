extends SceneTree

## Headless checks for piece 3 reactions:
##   CRACK        one rocket grows a crack pattern over frames and breaks cells
##   BARREL_CHAIN one hit sets off at least 3 barrels and throws neighbours
##   LEAN_DROP    a cut wall holds, leans, then drops after its delay
##   REBREAK      a slab dropped on the road re-breaks by material; metal dents
##                first and tears on the second hard landing
##   FIRE         wood catches fast, asphalt smoulders and catches late, brick
##                does not burn
##   FENCE        a falling slab knocks a fence prop
##   METAL_FIRST  a large metal panel breaks into wide strips that start bent
##   COLLAPSE_SHARE repeated cuts measure partial versus full collapse share
## Run: godot --headless --path . --script res://tools/reaction_test.gd

const CELL := 0.5
## A cut that drops at least this many cells counts as a full collapse.
const FULL_COLLAPSE_CELLS := 400

var _main: Node
var _player: CharacterBody3D
var _weapons: Node3D
var _world: VoxelWorld
var _debris: Node
var _props: Node
var _fire: Node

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
	_props = _main.get_node("Props")
	_fire = _main.get_node("Fire")

	await _test_crack()
	await _reset()
	await _test_barrel_chain()
	await _reset()
	await _test_lean_drop()
	await _reset()
	await _test_metal_first_hit()
	await _reset()
	await _test_rebreak()
	await _reset()
	await _test_car_push()
	await _reset()
	await _test_fire_delay()
	await _reset()
	await _test_fence_knock()
	await _reset()
	await _test_collapse_share()

	print("REACTION_RESULT: %s" % ("FAILED" if _failed else "OK"))
	quit(1 if _failed else 0)


func _reset() -> void:
	_main.call("reset_map")
	await _wait(0.5)


func _teleport(pos: Vector3, yaw: float) -> void:
	_player.global_position = pos
	_player.velocity = Vector3.ZERO
	_player.rotation = Vector3(0.0, yaw, 0.0)
	_player.set("_pitch", 0.0)


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error("reaction: " + message)
		_failed = true


# --- 1. crack spreading after one rocket ------------------------------------

func _test_crack() -> void:
	_teleport(Vector3(22.0, 1.3, 12.0), PI)
	_weapons.call("set_active", 1)
	await _wait(0.25)
	var center := Vector3(22.0, 2.2, 18.0)
	var events0 := _world.crack_spread_events()
	var broken0 := _world.crack_broken_total()
	var before := _world.crack_stats(center, 14.0)
	_weapons.call("fire")
	# Wait for the hit, then for the first growing crack tick.
	var t := 0.0
	var early := before
	var early_events := events0
	while t < 1.2:
		await _wait(0.02)
		t += 0.02
		if _world.crack_spread_events() > events0 and _world.active_crack_fronts() > 0:
			early = _world.crack_stats(center, 14.0)
			early_events = _world.crack_spread_events()
			break
	var fronts_early := _world.active_crack_fronts()
	var early_reach := _world.crack_reach()
	await _wait(0.8)
	var late := _world.crack_stats(center, 14.0)
	var events := _world.crack_spread_events()
	var broken := _world.crack_broken_total() - broken0
	var fronts_late := _world.active_crack_fronts()
	var late_reach := _world.crack_reach()
	print("REACTION crack early_count=%d early_reach=%.2f late_count=%d late_reach=%.2f late_level=%d events=%d->%d fronts=%d->%d broken=%d fronts_ms=%.0f" % [
		int(early["count"]), early_reach, int(late["count"]), late_reach,
		int(late["max_level"]), early_events, events, fronts_early, fronts_late, broken, t * 1000.0,
	])
	_check(int(early["count"]) > 0, "the rocket made no crack rim")
	_check(events > early_events, "cracks did not grow after the first tick")
	_check(late_reach > early_reach + 0.25,
		"crack reach grew only %.2f m (%.2f -> %.2f)" % [late_reach - early_reach, early_reach, late_reach])
	_check(int(late["count"]) > int(early["count"]), "crack pattern did not widen over frames")
	_check(late_reach >= 1.0, "crack reached only %.2f m" % late_reach)
	_check(late_reach <= 12.0, "one rocket spread cracks %.2f m (too far)" % late_reach)
	_check(broken == 0, "crack front made %d bodies directly; cracks must only mark cells" % broken)


# --- 2. chain of at least 3 barrels -----------------------------------------

func _test_barrel_chain() -> void:
	var cluster: Array[PropBody] = []
	var center := Vector3(40.5, 1.55, 12.3)
	for node in get_nodes_in_group("prop"):
		var prop := node as PropBody
		if prop == null or not is_instance_valid(prop) or prop.kind != "barrel" or prop.dead:
			continue
		if prop.global_position.distance_to(center) < 4.0:
			cluster.append(prop)
	cluster.sort_custom(func(a: PropBody, b: PropBody) -> bool:
		return a.global_position.distance_squared_to(center) < b.global_position.distance_squared_to(center))
	_check(cluster.size() >= 3, "barrel cluster has only %d barrels" % cluster.size())
	if cluster.size() < 3:
		return
	var starts: Array[Vector3] = []
	for prop in cluster:
		starts.append(prop.global_position)
	var first := cluster[0]
	var dead0 := int(_props.call("dead_count_of", "barrel"))
	var fuel0 := int(_props.call("fuel_destroyed"))
	var moved0 := int(_props.call("moved_count"))
	# Only the first barrel is hit here. The other two must go off from the
	# blast of the first one, not from this direct damage.
	_props.call("damage", first.global_position, 0.8, 1.0)
	var dead_series: Array[int] = []
	var t := 0.0
	var chain_time := 0.0
	while t < 5.0:
		await _wait(0.1)
		t += 0.1
		var dead_now := int(_props.call("dead_count_of", "barrel")) - dead0
		if dead_series.is_empty() or dead_series[dead_series.size() - 1] != dead_now:
			dead_series.append(dead_now)
		if dead_now >= 3:
			chain_time = t
			break
	await _wait(0.4)
	var dead := int(_props.call("dead_count_of", "barrel")) - dead0
	var fuel := int(_props.call("fuel_destroyed")) - fuel0
	var moved := int(_props.call("moved_count")) - moved0
	var max_shift := 0.0
	for i in mini(cluster.size(), starts.size()):
		var prop := cluster[i]
		if is_instance_valid(prop):
			max_shift = maxf(max_shift, prop.global_position.distance_to(starts[i]))
	print("REACTION barrel_chain dead=%d fuel=%d moved=%d shift=%.2f time=%.2fs series=%s" % [
		dead, fuel, moved, max_shift, chain_time, str(dead_series),
	])
	_check(dead >= 3, "only %d barrels exploded (need a chain of 3)" % dead)
	_check(fuel >= 3, "only %d fuel props counted" % fuel)
	_check(moved >= 2, "the blast did not throw neighbour barrels (moved=%d)" % moved)
	_check(max_shift >= 0.25, "neighbour barrels barely moved (%.2f m)" % max_shift)


# --- 3. leaning wall drops after a delay ------------------------------------

func _test_lean_drop() -> void:
	_teleport(Vector3(14.0, 1.3, 41.4), 0.0)
	_weapons.call("set_active", 1)
	await _wait(0.25)
	var fell0 := _world.collapsed_total
	var held0: int = int(_debris.call("sag_held_count"))
	var dropped0: int = int(_debris.call("sag_dropped_count"))
	var tilt0: float = float(_debris.call("max_sag_tilt"))
	_weapons.call("fire")
	var t := 0.0
	var hold_seen := -1.0
	var drop_seen := -1.0
	var drop_delay := 0.0
	var tilt := tilt0
	while t < 4.0:
		await _wait(0.04)
		t += 0.04
		if hold_seen < 0.0 and int(_debris.call("sag_held_count")) > held0:
			hold_seen = t
		tilt = maxf(tilt, float(_debris.call("max_sag_tilt")))
		if drop_seen < 0.0 and int(_debris.call("sag_dropped_count")) > dropped0:
			drop_seen = t
			drop_delay = float(_debris.call("last_sag_delay_ms"))
		if drop_seen >= 0.0 and t > drop_seen + 1.0:
			break
	var held := int(_debris.call("sag_held_count")) - held0
	var dropped := int(_debris.call("sag_dropped_count")) - dropped0
	var fell := _world.collapsed_total - fell0
	var removed := _world.destroyed_total
	print("REACTION lean_drop held=%d dropped=%d delay=%.0fms tilt=%.3f hold_at=%.2fs drop_at=%.2fs fell=%d destroyed=%d" % [
		held, dropped, drop_delay, tilt, hold_seen, drop_seen, fell, removed,
	])
	_check(held > 0, "no wall piece held to sag")
	_check(drop_seen >= 0.0 and dropped > 0, "the held wall piece never dropped")
	_check(drop_seen > hold_seen and hold_seen >= 0.0, "the wall dropped before it was seen leaning")
	_check(drop_delay >= 180.0, "sag drop delay was only %.0f ms" % drop_delay)
	_check(tilt >= 0.05, "the wall did not lean enough (%.3f rad)" % tilt)
	_check(fell > 0, "the wall above the cut did not fall")
	_check(fell < 500, "the cut fell the whole building (%d cells) instead of a partial piece" % fell)


# --- 3b. metal first hit: wide strips, already bent -------------------------

func _test_metal_first_hit() -> void:
	var cells: Array[Vector3i] = []
	var mats := PackedByteArray()
	for y in 4:
		for x in 6:
			cells.append(Vector3i(150 + x, 10 + y, 60))
			mats.append(VoxelMaterials.METAL)
	var groups := ChunkGrouping.group(cells, mats)
	var total := 0
	var max_count := 0
	var sizes: Array[int] = []
	for group in groups:
		var n := int(group["count"])
		total += n
		max_count = maxi(max_count, n)
		sizes.append(n)
	_debris.call("spawn_chunks", groups)
	await _wait(0.10)
	var bent := 0
	for item in _debris.get("_active"):
		var body := item as RigidBody3D
		if body == null or not is_instance_valid(body):
			continue
		if int(body.get_meta("material", 0)) != VoxelMaterials.METAL:
			continue
		var mesh := body.get_node_or_null("Mesh") as MultiMeshInstance3D
		if mesh != null and mesh.basis.get_rotation_quaternion().get_angle() > 0.08:
			bent += 1
	print("REACTION metal_first groups=%d sizes=%s max_cells=%d total=%d bent=%d" % [
		groups.size(), str(sizes), max_count, total, bent,
	])
	_check(groups.size() >= 2, "a 24-cell metal panel did not split on the first hit")
	_check(total == cells.size(), "metal strip split changed the cell total (%d vs %d)" % [total, cells.size()])
	_check(max_count <= 12, "a metal strip still holds %d cells" % max_count)
	_check(bent >= 2, "metal strips did not start out bent (bent=%d)" % bent)


# --- 4. a landing piece breaks again by material ----------------------------

func _test_rebreak() -> void:
	var mats: Array[int] = [
		VoxelMaterials.CONCRETE, VoxelMaterials.BRICK, VoxelMaterials.WOOD,
		VoxelMaterials.GLASS, VoxelMaterials.ASPHALT, VoxelMaterials.METAL,
	]
	for mat in mats:
		var name := _mat_name(mat)
		await _reset()
		var splits0 := int(_debris.call("split_count"))
		var dents0 := int(_debris.call("dent_count"))
		var tears0 := int(_debris.call("tear_count"))
		var destroyed0 := _world.destroyed_total
		var cells: Array[Vector3i] = []
		for x in 4:
			for z in 4:
				cells.append(Vector3i(66 + x, 12, 6 + z))
		var group := {
			"cells": cells,
			"center": Vector3(34.0, 6.25, 4.0),
			"size": Vector3(2.0, 0.5, 2.0),
			"material": mat,
			"count": cells.size(),
		}
		_debris.call("spawn_chunks", [group])
		var t := 0.0
		var broke := false
		var dented := false
		var relaunched := false
		while t < 4.0:
			await _wait(0.03)
			t += 0.03
			if mat == VoxelMaterials.METAL:
				if not dented and int(_debris.call("dent_count")) > dents0:
					dented = true
					# Lift the dented piece for a second hard landing.
					for item in _debris.get("_active"):
						var body := item as RigidBody3D
						if body == null or not is_instance_valid(body):
							continue
						if int(body.get_meta("material", 0)) != VoxelMaterials.METAL:
							continue
						if int(body.get_meta("dents", 0)) < 1:
							continue
						if bool(body.get_meta("settled", false)):
							continue
						body.global_position = Vector3(body.global_position.x, 8.0, body.global_position.z)
						body.linear_velocity = Vector3.ZERO
						body.angular_velocity = Vector3.ZERO
						body.freeze = false
						body.sleeping = false
						body.set_meta("last_speed", 0.0)
						body.set_meta("still", 0.0)
						relaunched = true
						break
				if int(_debris.call("tear_count")) > tears0:
					broke = true
					break
			elif int(_debris.call("split_count")) > splits0:
				broke = true
				break
		var splits := int(_debris.call("split_count")) - splits0
		var dents := int(_debris.call("dent_count")) - dents0
		var tears := int(_debris.call("tear_count")) - tears0
		var world_hit := _world.destroyed_total - destroyed0
		print("REACTION rebreak mat=%s splits=%d dents=%d tears=%d relaunched=%s world_hit=%d time=%.2fs" % [
			name, splits, dents, tears, str(relaunched), world_hit, t,
		])
		if mat == VoxelMaterials.CONCRETE:
			_check(world_hit > 0, "a hard landing did not break any world cells")
		if mat == VoxelMaterials.METAL:
			_check(dents >= 1, "metal did not dent on the first hard landing")
			_check(relaunched, "could not lift the dented metal piece for a second hit")
			_check(tears >= 1 and splits >= 1, "metal did not tear on the second hard landing")
		else:
			_check(broke and splits >= 1, "%s slab did not re-break on landing" % name)


func _mat_name(mat: int) -> String:
	match mat:
		VoxelMaterials.CONCRETE: return "concrete"
		VoxelMaterials.BRICK: return "brick"
		VoxelMaterials.WOOD: return "wood"
		VoxelMaterials.GLASS: return "glass"
		VoxelMaterials.METAL: return "metal"
		VoxelMaterials.ASPHALT: return "asphalt"
	return "?"


# --- 5. a car blast throws nearby debris ------------------------------------

func _test_car_push() -> void:
	var cars: Array[PropBody] = []
	for node in get_nodes_in_group("prop"):
		var prop := node as PropBody
		if prop != null and is_instance_valid(prop) and prop.kind == "car" and not prop.dead:
			cars.append(prop)
	if cars.is_empty():
		_check(false, "no car to explode")
		return
	cars.sort_custom(func(a: PropBody, b: PropBody) -> bool:
		return a.global_position.distance_squared_to(Vector3(30.0, 2.0, 6.2)) < b.global_position.distance_squared_to(Vector3(30.0, 2.0, 6.2)))
	var car := cars[0]
	# A hit dents the car and lights its fuse; it must blow about 3 s later.
	var dead0 := int(_props.call("dead_count_of", "car"))
	_props.call("damage", car.global_position, 0.8, 1.0)
	await _wait(2.75)
	# A concrete slab hangs in the air beside the car: the blast must throw it.
	var cells: Array[Vector3i] = []
	for x in 4:
		for y in 2:
			cells.append(Vector3i(67 + x, 5 + y, 12))
	var group := {
		"cells": cells,
		"center": Vector3(34.5, 3.0, 6.25),
		"size": Vector3(2.0, 1.0, 0.5),
		"material": VoxelMaterials.CONCRETE,
		"count": cells.size(),
	}
	_debris.call("spawn_chunks", [group])
	await _wait(0.06)
	var before_pos := {}
	for item in _debris.get("_active"):
		var body := item as RigidBody3D
		if body != null and is_instance_valid(body):
			before_pos[body.get_instance_id()] = body.global_position
	var wait_t := 0.0
	while wait_t < 1.2 and int(_props.call("dead_count_of", "car")) - dead0 < 1:
		await _wait(0.05)
		wait_t += 0.05
	var dead := int(_props.call("dead_count_of", "car")) - dead0
	var max_shift := 0.0
	var max_speed := 0.0
	for item in _debris.get("_active"):
		var body := item as RigidBody3D
		if body == null or not is_instance_valid(body):
			continue
		var id := body.get_instance_id()
		if not before_pos.has(id):
			continue
		max_shift = maxf(max_shift, body.global_position.distance_to(before_pos[id]))
		max_speed = maxf(max_speed, body.linear_velocity.length())
	print("REACTION car_push dead=%d fuse_time=%.2fs debris=%d max_shift=%.2f max_speed=%.2f" % [
		dead, 2.75 + wait_t, before_pos.size(), max_shift, max_speed,
	])
	_check(dead >= 1, "the car did not explode after its fuse")
	_check(wait_t > 0.05, "the car exploded with no fuse delay")
	_check(before_pos.size() >= 1, "no debris piece was active near the car")
	_check(max_shift >= 0.12, "the car blast did not push neighbouring debris (%.2f m)" % max_shift)


# --- 5. fire delay by material ----------------------------------------------

func _find_material(center: Vector3, radius: float, mat: int) -> Vector3i:
	var r := int(ceil(radius / CELL))
	var c := Vector3i(int(floor(center.x / CELL)), int(floor(center.y / CELL)), int(floor(center.z / CELL)))
	for dy in range(-r, r + 1):
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var cell := Vector3i(c.x + dx, c.y + dy, c.z + dz)
				if _world.cell_material(cell.x, cell.y, cell.z) == mat:
					return cell
	return Vector3i(-1, -1, -1)


func _test_fire_delay() -> void:
	var wood_delay := FireSystem.delay_for_material(VoxelMaterials.WOOD)
	var asphalt_delay := FireSystem.delay_for_material(VoxelMaterials.ASPHALT)
	var brick_delay := FireSystem.delay_for_material(VoxelMaterials.BRICK)
	# Wood: scheduled now, catches within a few frames, then spreads.
	var wood := _find_material(Vector3(9.0, 2.0, 46.0), 3.0, VoxelMaterials.WOOD)
	_check(wood.x >= 0, "no wood near the warehouse")
	if wood.x >= 0:
		var wood_before := int(_fire.call("ignited_count"))
		_fire.call("ignite_cell", wood.x, wood.y, wood.z)
		var pending_now := int(_fire.call("pending_count"))
		var burning_now := int(_fire.call("ignited_count")) - wood_before
		await _wait(0.40)
		var wood_after := int(_fire.call("ignited_count")) - wood_before
		print("REACTION fire wood_delay=%.2f pending=%d burning0=%d burning_400ms=%d" % [
			wood_delay, pending_now, burning_now, wood_after,
		])
		_check(pending_now >= 1 and burning_now == 0, "wood caught with no delay")
		_check(wood_after >= 1, "wood did not catch after its short delay")
		_check(wood_delay <= 0.40, "wood delay too long")
	# Clear the wood fire so this checks only the asphalt cell.
	await _reset()
	# Asphalt: slow smoulder, must still be waiting at 0.5 s, burning at 1.4 s.
	var road := _find_material(Vector3(62.0, 0.8, 5.0), 3.0, VoxelMaterials.ASPHALT)
	_check(road.x >= 0, "no asphalt on the road")
	if road.x >= 0:
		var asph_before := int(_fire.call("ignited_count"))
		_fire.call("ignite_cell", road.x, road.y, road.z)
		await _wait(0.50)
		var mid_burning := int(_fire.call("ignited_count")) - asph_before
		var mid_pending := int(_fire.call("pending_count"))
		await _wait(0.90)
		var late_burning := int(_fire.call("ignited_count")) - asph_before
		print("REACTION fire asphalt_delay=%.2f mid_burning=%d mid_pending=%d late_burning=%d" % [
			asphalt_delay, mid_burning, mid_pending, late_burning,
		])
		_check(asphalt_delay >= 0.9, "asphalt delay too short")
		_check(mid_burning == 0 and mid_pending >= 1, "asphalt caught before its smoulder delay")
		_check(late_burning >= 1, "asphalt never caught after its delay")
	# Brick does not burn.
	var brick := _find_material(Vector3(22.0, 2.0, 18.0), 2.0, VoxelMaterials.BRICK)
	_check(brick_delay < 0.0, "brick has a fire delay")
	if brick.x >= 0:
		var lit: bool = bool(_fire.call("ignite_cell", brick.x, brick.y, brick.z))
		_check(not lit, "brick accepted fire")
	print("REACTION fire brick_delay=%.2f brick_lit=%s" % [brick_delay, str(brick_delay >= 0.0)])


# --- 6. falling slab knocks a fence -----------------------------------------

func _test_fence_knock() -> void:
	var planks: Array[PropBody] = []
	for node in get_nodes_in_group("prop"):
		var prop := node as PropBody
		if prop == null or not is_instance_valid(prop) or prop.kind != "fence" or prop.dead:
			continue
		if prop.global_position.distance_to(Vector3(35.5, 1.6, 30.0)) < 4.0:
			planks.append(prop)
	planks.sort_custom(func(a: PropBody, b: PropBody) -> bool:
		return a.global_position.x < b.global_position.x)
	_check(planks.size() >= 2, "no fence planks near the test spot")
	if planks.size() < 2:
		return
	var starts: Array[Vector3] = []
	for prop in planks:
		starts.append(prop.global_position)
	var moved0 := int(_props.call("moved_count"))
	var cells: Array[Vector3i] = []
	# Drop over the gap between two middle planks so both are pushed outward
	# instead of one getting pinned under the slab.
	for x in 4:
		for y in 2:
			for z in 2:
				cells.append(Vector3i(69 + x, 12 + y, 59 + z))
	var group := {
		"cells": cells,
		"center": Vector3(35.5, 6.5, 30.0),
		"size": Vector3(2.0, 1.0, 1.0),
		"material": VoxelMaterials.CONCRETE,
		"count": cells.size(),
	}
	_debris.call("spawn_chunks", [group])
	await _wait(2.2)
	var moved := int(_props.call("moved_count")) - moved0
	var max_shift := 0.0
	for i in mini(planks.size(), starts.size()):
		if is_instance_valid(planks[i]):
			max_shift = maxf(max_shift, planks[i].global_position.distance_to(starts[i]))
	print("REACTION fence_knock moved=%d shift=%.2f planks=%d" % [moved, max_shift, planks.size()])
	_check(moved >= 1, "a falling slab did not move the fence props")
	_check(max_shift >= 0.2, "fence planks barely moved (%.2f m)" % max_shift)


# --- 7. partial versus full collapse share over repeated cuts ----------------

func _fell_class(fell: int) -> String:
	if fell <= 0:
		return "none"
	return "partial" if fell < FULL_COLLAPSE_CELLS else "full"


func _test_collapse_share() -> void:
	var cuts := [
		{"name": "apt_south", "pos": Vector3(22.0, 1.3, 12.0), "yaw": PI},
		{"name": "apt_north", "pos": Vector3(14.0, 1.3, 41.4), "yaw": 0.0},
		{"name": "apt_west", "pos": Vector3(6.6, 1.3, 28.0), "yaw": -PI / 2.0},
		{"name": "apt_east", "pos": Vector3(29.4, 1.3, 28.0), "yaw": PI / 2.0},
	]
	var partial := 0
	var full := 0
	var none := 0
	var detail: Array[String] = []
	for cut in cuts:
		await _reset()
		_teleport(cut["pos"], float(cut["yaw"]))
		_weapons.call("set_active", 1)
		await _wait(0.25)
		var fell0 := _world.collapsed_total
		_weapons.call("fire")
		await _wait(3.0)
		var fell := _world.collapsed_total - fell0
		var cls := _fell_class(fell)
		if cls == "partial":
			partial += 1
		elif cls == "full":
			full += 1
		else:
			none += 1
		detail.append("%s=%d:%s" % [cut["name"], fell, cls])
		print("REACTION collapse_cut cut=%s shots=1 fell=%d class=%s" % [cut["name"], fell, cls])

	# One heavy cut around the whole base (the collapse_test pattern). It must
	# read as a full fall, so the partial share is measured against a real full
	# collapse and not a missing control.
	await _reset()
	_weapons.call("set_active", 1)
	var sides := [
		{"pos": Vector3(18.0, 1.3, 14.6), "yaw": PI, "right": Vector3(1.0, 0.0, 0.0)},
		{"pos": Vector3(18.0, 1.3, 41.4), "yaw": 0.0, "right": Vector3(1.0, 0.0, 0.0)},
		{"pos": Vector3(6.6, 1.3, 28.0), "yaw": -PI / 2.0, "right": Vector3(0.0, 0.0, 1.0)},
		{"pos": Vector3(29.4, 1.3, 28.0), "yaw": PI / 2.0, "right": Vector3(0.0, 0.0, 1.0)},
	]
	var heavy_fell0 := _world.collapsed_total
	var heavy_shots := 0
	for side in sides:
		for k in 4:
			_player.global_position = side["pos"] + side["right"] * ((k - 1.5) * 4.0)
			_player.velocity = Vector3.ZERO
			_player.rotation = Vector3(0.0, side["yaw"], 0.0)
			_player.set("_pitch", 0.0)
			await _wait(0.16)
			# Old bug: a fixed 0.40 s wait between fire() calls is shorter than
			# the 0.95 s rocket cooldown, so the real shot count changed with
			# frame timing (10 to 16 shots). Wait until the launcher is really
			# ready, so all 16 shots fire every run.
			var guard := 0
			while not bool(_weapons.call("ready_to_fire")) and guard < 200:
				await _wait(0.05)
				guard += 1
			if not bool(_weapons.call("ready_to_fire")):
				_check(false, "rocket launcher never became ready for heavy cut shot %d" % (heavy_shots + 1))
				break
			_weapons.call("fire")
			heavy_shots += 1
			await _wait(0.08)
	await _wait(4.5)
	var heavy_fell := _world.collapsed_total - heavy_fell0
	_check(heavy_shots == 16, "heavy cut fired %d of 16 rockets" % heavy_shots)
	var heavy_cls := _fell_class(heavy_fell)
	if heavy_cls == "partial":
		partial += 1
	elif heavy_cls == "full":
		full += 1
	else:
		none += 1
	detail.append("heavy16=%d:%s" % [heavy_fell, heavy_cls])
	print("REACTION collapse_cut cut=heavy16 shots=%d fell=%d class=%s" % [heavy_shots, heavy_fell, heavy_cls])

	var total := partial + full + none
	print("REACTION collapse_share partial=%d/%d (%.0f%%) full=%d/%d (%.0f%%) none=%d threshold=%d detail=%s" % [
		partial, total, 100.0 * float(partial) / float(maxi(1, total)),
		full, total, 100.0 * float(full) / float(maxi(1, total)),
		none, FULL_COLLAPSE_CELLS, " ".join(detail),
	])
	_check(partial > full, "partial cuts (%d) are not more common than full cuts (%d)" % [partial, full])
	_check(full >= 1, "the heavy cut did not cause a full collapse (fell=%d)" % heavy_fell)
	_check(none == 0, "%d cuts caused no collapse" % none)
	_check(partial + full + none == cuts.size() + 1, "collapse share lost a cut")
