extends SceneTree

## Piece 18 (0.18.0) collapse gate: proof for the deeper physics and material
## reactions.
##
## Scenarios:
##   CHAIN   a house core cut falls as a building in pancake waves and keeps
##           the collapse support frame and body count in bounds.
##   BLAST   a big blast beside a house weakens it without touching it: a later
##           collapse pass drops cells that the same pass leaves standing on a
##           fresh map.
##   TIP     a tall thin wall piece leans past the old 0.10 rad limit, pivots
##           at its base and falls flat, with sideways travel.
##   CRUSH   a heavy slab landing on light debris crushes it (weight on top).
##   FLAT    a heavy slab landing on a fence flattens it.
##   FIRE    fire heat adds structural strain around burnt cells.
##   DUCK    a settled slab bridging rubble leaves headroom: the player capsule
##           can stand and pass under it, and the heap shapes hold the deck.
##   PILE    when the whole house falls at once next to the player, the player
##           stays above the road, the capsule stays clear and the pile settles.
##
## Every line starts with P418_ so a rerun is easy to compare.
## Run: godot --headless --path . --script res://tools/p418_collapse_test.gd
## Optional: -- --only chain|blast|tip|crush|flat|fire|duck|pile

const CELL := 0.5
const HB_RECT := Rect2i(101, 153, 26, 42)
const SUPPORT_LIMIT_MS := 30.0

var _main: Node
var _world: VoxelWorld
var _debris: Node
var _props: Node
var _collapse: Node
var _fire: Node
var _player: CharacterBody3D
var _only := ""
var _failed := false
var _fails: Array[String] = []
var _started := false
var _t := 0.0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		if String(args[i]) == "--only" and i + 1 < args.size():
			_only = String(args[i + 1])
			i += 2
			continue
		i += 1
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	current_scene = _main
	FrameProfiler.attach_probes(_main)


func _process(delta: float) -> bool:
	FrameProfiler.on_process(delta)
	_t += delta
	if not _started and _t > 0.6:
		_started = true
		_run()
	return false


func _run() -> void:
	_world = _main.get_node("VoxelWorld") as VoxelWorld
	_debris = _main.get_node("Debris")
	_props = _main.get_node("Props")
	_collapse = _main.get_node("Collapse")
	_fire = _main.get_node("Fire")
	_player = _main.get_node("Player") as CharacterBody3D
	GameSettings.shake = 0
	if _only.is_empty() or _only == "chain":
		await _scenario_chain()
	if _only.is_empty() or _only == "blast":
		await _scenario_blast()
	if _only.is_empty() or _only == "tip":
		await _scenario_tip()
	if _only.is_empty() or _only == "crush":
		await _scenario_crush()
	if _only.is_empty() or _only == "flat":
		await _scenario_flat()
	if _only.is_empty() or _only == "fire":
		await _scenario_fire()
	if _only.is_empty() or _only == "duck":
		await _scenario_duck()
	if _only.is_empty() or _only == "pile":
		await _scenario_pile()
	print("P418_SUMMARY fails=%d" % _fails.size())
	for f in _fails:
		print("P418_FAIL: %s" % f)
	print("P418_RESULT: %s" % ("FAILED" if _failed else "OK"))
	quit(1 if _failed else 0)


func _check(ok: bool, msg: String) -> void:
	if not ok:
		_failed = true
		_fails.append(msg)


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _reset() -> void:
	_main.call("reset_map")
	await _wait(0.5)


func _pstats() -> Dictionary:
	if _debris.has_method("physics_stats"):
		return _debris.call("physics_stats") as Dictionary
	return {}


func _count_solid(rect: Rect2i, y0: int, y1: int) -> int:
	var n := 0
	for z in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			for y in range(y0, y1 + 1):
				if _world.cell_material(x, y, z) != 0:
					n += 1
	return n


func _box_group(base: Vector3i, nx: int, ny: int, nz: int, mat: int) -> Dictionary:
	var cells: Array[Vector3i] = []
	for x in nx:
		for y in ny:
			for z in nz:
				cells.append(base + Vector3i(x, y, z))
	return {
		"cells": cells,
		"center": Vector3(base.x + nx * 0.5, base.y + ny * 0.5, base.z + nz * 0.5) * CELL,
		"size": Vector3(nx, ny, nz) * CELL,
		"material": mat,
		"count": cells.size(),
	}


func _find_air_box(w: int, h: int, d: int) -> Vector3i:
	var grid: PackedByteArray = _world._grid
	for gy in range(46, 24, -1):
		for gz in range(50, 130):
			for gx in range(150, 215):
				var ok := true
				for dz in d:
					for dy in h:
						for dx in w:
							if int(grid[_world._idx(gx + dx, gy + dy, gz + dz)]) != 0:
								ok = false
								break
						if not ok:
							break
					if not ok:
						break
				if ok:
					return Vector3i(gx, gy, gz)
	return Vector3i(-1, -1, -1)


# --- 1. whole-building collapse chain ----------------------------------------

func _scenario_chain() -> void:
	await _reset()
	var h_before := _count_solid(HB_RECT, 2, 28)
	var stats0: Dictionary = _collapse.call("reaction_stats")
	_main.call("reset_map")
	await _wait(0.5)
	h_before = _count_solid(HB_RECT, 2, 28)
	stats0 = _collapse.call("reaction_stats")
	FrameProfiler.start_measure()
	_world.destroy_sphere(Vector3(56.9, 1.6, 86.9), 2.2)
	var worst_support := 0.0
	var peak_live := 0
	var t := 0.0
	while t < 6.0:
		await _wait(0.05)
		t += 0.05
		var frames: Array = FrameProfiler._frames
		for fi in range(maxi(0, frames.size() - 3), frames.size()):
			var fr: Dictionary = frames[fi]
			var b: Dictionary = fr["buckets"]
			if b.has("cb_support"):
				worst_support = maxf(worst_support, float(b["cb_support"]) / 1000.0)
		peak_live = maxi(peak_live, int(_debris.call("live_count")))
	FrameProfiler.stop_measure()
	var h_after := _count_solid(HB_RECT, 2, 28)
	var share := 100.0 * float(h_before - h_after) / float(maxi(1, h_before))
	var stats1: Dictionary = _collapse.call("reaction_stats")
	var waves := int(stats1.get("pancake_waves", 0)) - int(stats0.get("pancake_waves", 0))
	var fallen := int(_collapse.call("total_fallen"))
	print("P418_CHAIN before=%d after=%d lost=%d share=%.1f%% waves=%d fallen=%d peak_live=%d worst_support=%.2f" % [
		h_before, h_after, h_before - h_after, share, waves, fallen, peak_live, worst_support,
	])
	_check(share >= 70.0, "house core cut dropped only %.1f%% (want >=70%%)" % share)
	_check(waves >= 2, "collapse chain had only %d pancake waves (want >=2)" % waves)
	_check(peak_live <= 260, "collapse chain went past the body pool (%d live)" % peak_live)
	_check(worst_support < SUPPORT_LIMIT_MS, "collapse support frame %.2f ms (want < %.0f ms)" % [worst_support, SUPPORT_LIMIT_MS])
	await _reset()


# --- 2. stress from a nearby blast -------------------------------------------

func _scenario_blast() -> void:
	await _reset()
	var box := AABB(Vector3(55.4, 1.0, 86.0), Vector3(4.0, 6.0, 2.0))
	var control: Dictionary = _world.collapse_box(box, 140)
	var control_cells := int(control["cells"])
	await _reset()
	var added: int = _world.add_blast_stress(Vector3(56.9, 2.2, 86.9), 4.0, 6.0)
	var stressed: Dictionary = _world.collapse_box(box, 140)
	var stressed_cells := int(stressed["cells"])
	print("P418_STRESS control_cells=%d stressed_cells=%d stress_added=%d" % [control_cells, stressed_cells, added])
	_check(added > 0, "blast stress added no load to the house")
	_check(stressed_cells > control_cells, "stressed house dropped %d cells vs %d control" % [stressed_cells, control_cells])
	# A real blast beside the house must add the load by itself.
	await _reset()
	var s0: Dictionary = _world.stress_stats()
	_world.destroy_sphere(Vector3(56.9, 1.6, 86.9), 2.2)
	await _wait(0.4)
	var s1: Dictionary = _world.stress_stats()
	var real_added := int(s1.get("blast_stress_cells", 0)) - int(s0.get("blast_stress_cells", 0))
	var strain := 0.0
	for gz in range(168, 182):
		for gy in range(2, 14):
			for gx in range(108, 122):
				if _world.cell_material(gx, gy, gz) != 0:
					strain = maxf(strain, _world.strain_at_cell(gx, gy, gz))
	print("P418_BLAST real_stress_cells=%d max_strain=%.2f" % [real_added, strain])
	_check(real_added > 0, "a real blast beside the house added no stress")
	_check(strain > 0.05, "no surviving house cell carries stress after a blast (%.3f)" % strain)
	await _reset()


# --- 3. tall wall tips over and falls flat -----------------------------------

func _scenario_tip() -> void:
	await _reset()
	var tip0 := int(_pstats().get("tip_drops", 0))
	var start := _find_air_box(2, 12, 2)
	if start.x < 0:
		_check(false, "no air box for the tip test")
		return
	var group := _box_group(start, 2, 12, 2, VoxelMaterials.CONCRETE)
	var center: Vector3 = group["center"]
	_debris.call("spawn_chunks", [group], Vector3.RIGHT, 0.6, 1.0, 0.0)
	await _wait(0.02)
	# Find the held body.
	var body: RigidBody3D = null
	for item in _debris.get("_active"):
		var b := item as RigidBody3D
		if b != null and is_instance_valid(b) and bool(b.get_meta("tall", false)):
			body = b
			break
	if body == null:
		_check(false, "tip test found no tall held body")
		await _reset()
		return
	var start_pos: Vector3 = body.global_position
	var max_tilt := 0.0
	var end_tilt := 0.0
	var dropped := false
	var t := 0.0
	while t < 3.0:
		await _wait(0.03)
		t += 0.03
		if not is_instance_valid(body) or not bool(body.get_meta("active", false)):
			break
		var tilt: float = body.global_basis.y.angle_to(Vector3.UP)
		max_tilt = maxf(max_tilt, tilt)
		end_tilt = tilt
		if not bool(body.get_meta("sag", false)) and not body.freeze:
			dropped = true
		if t > 1.2 and body.freeze and bool(body.get_meta("settled", false)):
			break
	var shift: float = start_pos.distance_to(body.global_position) if is_instance_valid(body) else 0.0
	var drops := int(_pstats().get("tip_drops", 0)) - tip0
	var gate_max := float(_pstats().get("tip_max_angle", 0.0))
	print("P418_TIP max_tilt=%.3f end_tilt=%.3f shift=%.2f dropped=%s tip_drops=%d tip_max=%.3f" % [
		max_tilt, end_tilt, shift, str(dropped), drops, gate_max,
	])
	_check(dropped, "tall wall never let go")
	_check(drops >= 1, "no tip drop was counted")
	_check(max_tilt >= 0.24, "tall wall only reached %.3f rad (old limit was 0.10)" % max_tilt)
	_check(max_tilt >= 0.9 or shift >= 1.0, "tall wall did not fall flat or travel (tilt %.2f, shift %.2f)" % [max_tilt, shift])
	await _reset()


# --- 4. heavy slab crushes light debris --------------------------------------

func _scenario_crush() -> void:
	await _reset()
	var light := _box_group(Vector3i(30, 2, 12), 2, 1, 2, VoxelMaterials.BRICK)
	var heavy := _box_group(Vector3i(28, 14, 10), 6, 2, 4, VoxelMaterials.CONCRETE)
	var lpos := Vector3(15.5, 5.4, 6.5)
	var hpos := Vector3(15.5, 9.4, 6.5)
	var lb: RigidBody3D = _debris.call("_spawn_group", light, Basis.IDENTITY, lpos, 0.0,
		Vector3.ZERO, 0.0, 0.0, Vector3.ZERO, 1.0, 0.0, 0.0, 0.0, 24, 96, 0.0) as RigidBody3D
	var hb: RigidBody3D = _debris.call("_spawn_group", heavy, Basis.IDENTITY, hpos, 0.0,
		Vector3.ZERO, 0.0, 0.0, Vector3.ZERO, 1.0, 0.0, 0.0, 0.0, 24, 96, 0.0) as RigidBody3D
	if lb == null or hb == null:
		_check(false, "crush test bodies were not spawned")
		await _reset()
		return
	var mass_h := float(hb.mass)
	var mass_l := float(lb.mass)
	hb.linear_velocity = Vector3(0.0, -9.0, 0.0)
	lb.linear_velocity = Vector3(0.0, 0.0, 0.0)
	await _wait(1.2)
	var crushed := int(_pstats().get("light_crushed", 0))
	print("P418_CRUSH heavy_mass=%.0f light_mass=%.0f light_crushed=%d" % [mass_h, mass_l, crushed])
	_check(mass_h >= mass_l * 3.0, "heavy body is not heavy enough (%.0f vs %.0f)" % [mass_h, mass_l])
	_check(crushed >= 1, "heavy slab crushed no light debris")
	await _reset()


# --- 5. heavy slab flattens a fence ------------------------------------------

func _scenario_flat() -> void:
	await _reset()
	var flats0 := int((_props.call("reaction_stats") as Dictionary).get("flattened", 0))
	var planks: Array[PropBody] = []
	for node in get_nodes_in_group("prop"):
		var prop := node as PropBody
		if prop != null and is_instance_valid(prop) and prop.kind == "fence" and not prop.dead:
			if prop.global_position.distance_to(Vector3(35.5, 1.6, 30.0)) < 4.0:
				planks.append(prop)
	var group := _box_group(Vector3i(69, 12, 59), 4, 2, 2, VoxelMaterials.CONCRETE)
	_debris.call("spawn_chunks", [group], Vector3.ZERO, 0.0, 1.0, 0.0)
	await _wait(2.2)
	var flats := int((_props.call("reaction_stats") as Dictionary).get("flattened", 0)) - flats0
	var flat_planks := 0
	for prop in planks:
		if is_instance_valid(prop) and bool(prop.call("damage_state").get("flattened", false)):
			flat_planks += 1
	print("P418_FLAT flattened=%d flat_planks=%d planks=%d" % [flats, flat_planks, planks.size()])
	_check(planks.size() >= 1, "no fence planks near the flatten test spot")
	_check(flats >= 1, "heavy slab flattened no prop")
	_check(flat_planks >= 1, "no fence plank entered the flattened state")
	await _reset()


# --- 6. fire heat adds strain to the structure around it ---------------------

## True when a copy of the player capsule at pos overlaps no world or heap
## collision (collision layer 1).
func _capsule_clear(pos: Vector3) -> bool:
	var shape_node := _player.get_node_or_null("Collision") as CollisionShape3D
	if shape_node == null or shape_node.shape == null:
		return false
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape_node.shape
	query.transform = Transform3D(Basis.IDENTITY, pos + Vector3(0.0, 0.98, 0.0))
	query.collision_mask = 1
	query.exclude = [_player.get_rid()]
	return _player.get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()


# --- 7. duck-under: headroom under a bridging slab ---------------------------

func _scenario_duck() -> void:
	await _reset()
	# Two 1 m x 2.5 m x 0.5 m concrete piers on the road, a 4 m x 1 m x 0.5 m
	# slab on top. Bottom of the slab sits 2.5 m above the road, so the player
	# (1.8 m tall) can walk under it. Wait until the bodies settle into the
	# static heap (both sizes are at or under the 16-cell merge limit).
	var road_y := 1.0
	var pier_h := 2.5
	var x := 60.0
	var z := 8.0
	var made := 0
	for side in [-1.0, 1.0]:
		var pier := _box_group(Vector3i(int(round((x + side * 1.6) / CELL)) - 1, 2, int(round(z / CELL))), 2, 5, 1, VoxelMaterials.CONCRETE)
		var ppos := Vector3(x + side * 1.6, road_y + pier_h * 0.5 + 0.01, z)
		var b: RigidBody3D = _debris.call("_spawn_group", pier, Basis.IDENTITY, ppos, 0.0,
			Vector3.ZERO, 0.0, 0.0, Vector3.ZERO, 1.0, 0.0, 0.0, 0.0, 24, 96, 0.0) as RigidBody3D
		if b != null:
			made += 1
		await _wait(0.15)
	var deck := _box_group(Vector3i(int(round(x / CELL)) - 4, 10, int(round(z / CELL))), 8, 2, 1, VoxelMaterials.CONCRETE)
	var dpos := Vector3(x, road_y + pier_h + 0.5 + 0.02, z)
	var db: RigidBody3D = _debris.call("_spawn_group", deck, Basis.IDENTITY, dpos, 0.0,
		Vector3.ZERO, 0.0, 0.0, Vector3.ZERO, 1.0, 0.0, 0.0, 0.0, 24, 96, 0.0) as RigidBody3D
	if db != null:
		made += 1
	if made < 3:
		_check(false, "duck-under bridge bodies were not spawned (%d)" % made)
		await _reset()
		return
	var t := 0.0
	while t < 4.0:
		await _wait(0.15)
		t += 0.15
		if int(_debris.call("moving_count")) == 0 and int(_debris.call("live_count")) == 0:
			break
	await _wait(0.4)
	var heap_shapes := int(_debris.call("heap_shapes"))
	var stand_a := Vector3(x - 0.6, road_y, z)
	var stand_b := Vector3(x + 0.6, road_y, z)
	var clear_a := _capsule_clear(stand_a)
	var clear_b := _capsule_clear(stand_b)
	# Upward ray from head height: something must still stand above the gap,
	# so the clearance test is not just empty air where the bridge should be.
	var ray_from := Vector3(x, road_y + 0.1, z)
	var ray := PhysicsRayQueryParameters3D.create(ray_from, ray_from + Vector3.UP * 8.0, 1)
	var hit := _player.get_world_3d().direct_space_state.intersect_ray(ray)
	var clearance := float((hit["position"] as Vector3).y) - road_y if not hit.is_empty() else 0.0
	print("P418_DUCK heap_shapes=%d clear_a=%s clear_b=%s clearance=%.2f roof=%s moving=%d live=%d" % [
		heap_shapes, str(clear_a), str(clear_b), clearance, str(not hit.is_empty()),
		int(_debris.call("moving_count")), int(_debris.call("live_count")),
	])
	_check(heap_shapes > 0, "the bridge did not settle into the heap")
	_check(not hit.is_empty(), "the bridge deck is missing above the gap")
	_check(clearance >= 1.9, "headroom under the bridge is only %.2f m (need >=1.9)" % clearance)
	_check(clear_a and clear_b, "the player capsule cannot pass under the bridge (a=%s b=%s)" % [str(clear_a), str(clear_b)])
	await _reset()


# --- 8. pile next to the player when a whole house falls ---------------------

func _scenario_pile() -> void:
	await _reset()
	# The house front wall is at z = 83.4; stand 2.4 m in front of it on the road.
	var stand := Vector3(56.9, 1.05, 81.0)
	_player.global_position = stand
	_player.velocity = Vector3.ZERO
	await _wait(0.3)
	_world.destroy_sphere(Vector3(56.9, 1.6, 86.9), 2.2)
	var t := 0.0
	var peak_live := 0
	var moving6 := -1
	var pending6 := -1
	while t < 13.0:
		await _wait(0.1)
		t += 0.1
		peak_live = maxi(peak_live, int(_debris.call("live_count")))
		if moving6 < 0 and t >= 6.0:
			moving6 = int(_debris.call("moving_count"))
			pending6 = (_debris.get("_pending") as Array).size()
		if t >= 6.0 and int(_debris.call("live_count")) == 0 and (_debris.get("_pending") as Array).is_empty():
			break
	var py := _player.global_position.y
	var moved := Vector3(_player.global_position.x - stand.x, 0.0, _player.global_position.z - stand.z).length()
	# The player may be shoved along the road by falling rubble, and rubble can
	# land a few metres out. The capsule must be clear where the player stands,
	# and there must be a clear way out: some standing spot 1 to 4 m away in
	# any direction (a walk, not a climb over 0.5 m heap boxes).
	var clear_here := _capsule_clear(Vector3(_player.global_position.x, py - 0.02, _player.global_position.z))
	var escape := -1.0
	for dist in [1.0, 1.5, 2.0, 2.5, 3.0, 4.0]:
		for k in 16:
			var ang := TAU * float(k) / 16.0
			var p := Vector3(_player.global_position.x + sin(ang) * dist, 1.0, _player.global_position.z - cos(ang) * dist)
			if _capsule_clear(p):
				escape = dist
				break
		if escape > 0.0:
			break
	var clear_out := escape > 0.0
	var clear_street := escape >= 0.0
	var moving := int(_debris.call("moving_count"))
	var live := int(_debris.call("live_count"))
	var pending := (_debris.get("_pending") as Array).size()
	print("P418_PILE player_y=%.2f pushed=%.2f clear_here=%s clear_out=%s escape=%.1f moving6=%d pending6=%d at=%.1fs moving=%d live=%d pending=%d peak_live=%d heap_shapes=%d merged=%d" % [
		py, moved, str(clear_here), str(clear_out), escape, moving6, pending6, t, moving, live, pending,
		peak_live, int(_debris.call("heap_shapes")), int(_debris.call("merged_count")),
	])
	_check(py >= 0.9, "the falling house pushed the player under the road (y=%.2f)" % py)
	_check(clear_here, "the player capsule is inside the heap or world after the house fell")
	_check(clear_out, "the player is walled in by the pile (no clear spot within 4 m)")
	_check(moving <= 1, "the pile is still moving at %.1f s (%d bodies)" % [t, moving])
	_check(live <= 2, "the pile still has %d live bodies at %.1f s" % [live, t])
	_check(pending == 0, "the collapse queue still holds %d groups at %.1f s" % [pending, t])
	_check(moving6 <= 60, "the pile is stuck busy at 6 s (%d bodies moving)" % moving6)
	_check(int(_debris.call("heap_shapes")) >= 100, "the heap has too few colliders for a whole house")
	await _reset()


func _scenario_fire() -> void:
	await _reset()
	if _world.cell_material(64, 2, 24) != VoxelMaterials.WOOD:
		_check(false, "house wall cell (64,2,24) is not wood")
		return
	_fire.call("ignite_cell", 64, 2, 24)
	var strain := 0.0
	var added := 0
	var t := 0.0
	while t < 5.0:
		await _wait(0.1)
		t += 0.1
		var s: Dictionary = _world.stress_stats()
		added = int(s.get("heat_strain_cells", 0))
		if added > 0:
			break
	# Look for strain on cells next to the burning wall.
	for gz in range(20, 29):
		for gy in range(2, 9):
			for gx in range(60, 69):
				if _world.cell_material(gx, gy, gz) != 0:
					strain = maxf(strain, _world.strain_at_cell(gx, gy, gz))
	print("P418_FIRE heat_strain_cells=%d max_strain=%.2f t=%.1fs" % [added, strain, t])
	_check(added > 0, "fire added no heat strain to the structure")
	_check(strain > 0.02, "no cell near the fire carries heat strain (%.3f)" % strain)
	await _reset()
