extends SceneTree

## Piece 13 reaction gate: proof for the material reaction layer.
##
## Scenarios:
##   RULES    the material table covers brick, concrete, framed concrete, wood,
##            glass, metal, plaster, tile and props; each row is distinct.
##   CRACK    a crack front in each material uses its rule: weak kinds reach
##            further and mark more cells than strong kinds; plaster/tile
##            finish layers are found on real house walls and floors.
##   DELAY    a wall cut holds, leans and gives way in stages (staged calls).
##   PROPS    fences/racks fold, hedges/litter scatter, the voxel kiosk breaks
##            apart into brick, glass and metal pieces.
##   FIRE     a wood wall fire drafts, climbs, weakens cells and breaks burnt
##            wood sooner.
##   RUBBLE   rubble breaks into smaller rubble, down to the material limit.
##   GLASS    a glass panel shatters into shards and throws them.
##   FUEL     one barrel hit sets off a fuel chain and throws neighbour barrels.
##
## Every line starts with RX_ so the before/after run against
## build/p413_baseline can be compared with the same tool.
## Run: godot --headless --path . --script res://tools/p413_reactions_test.gd
## Optional: -- --only rules|crack|delay|props|fire|rubble|glass|fuel
##           --tag-prefix base

const CELL := 0.5
const KINDS := ["concrete", "framed_concrete", "brick", "wood", "glass", "metal", "plaster", "tile"]
const STRIP_MATS := [
	["concrete", VoxelMaterials.CONCRETE],
	["brick", VoxelMaterials.BRICK],
	["wood", VoxelMaterials.WOOD],
	["glass", VoxelMaterials.GLASS],
	["metal", VoxelMaterials.METAL],
	["asphalt", VoxelMaterials.ASPHALT],
]

var _main: Node
var _player: CharacterBody3D
var _weapons: Node3D
var _world: VoxelWorld
var _debris: Node
var _props: Node
var _fire: Node
var _collapse: Node
var _rx = null
var _prefix := ""
var _only := ""
var _failed := false
var _fails: Array[String] = []
var _started := false
var _t := 0.0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		if String(args[i]) == "--tag-prefix" and i + 1 < args.size():
			_prefix = String(args[i + 1])
			i += 2
			continue
		if String(args[i]) == "--only" and i + 1 < args.size():
			_only = String(args[i + 1])
			i += 2
			continue
		i += 1
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	current_scene = _main


func _process(delta: float) -> bool:
	_t += delta
	if not _started and _t > 0.6:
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
	_collapse = _main.get_node("Collapse")
	GameSettings.shake = 0
	GameSettings.set_preset(1, self)
	if ResourceLoader.exists("res://scripts/world/reaction_rules.gd"):
		_rx = load("res://scripts/world/reaction_rules.gd")
	if _only.is_empty() or _only == "rules":
		await _scenario_rules()
	if _only.is_empty() or _only == "crack":
		await _scenario_crack()
	if _only.is_empty() or _only == "delay":
		await _scenario_delay()
	if _only.is_empty() or _only == "props":
		await _scenario_props()
	if _only.is_empty() or _only == "fire":
		await _scenario_fire()
	if _only.is_empty() or _only == "rubble":
		await _scenario_rubble()
	if _only.is_empty() or _only == "glass":
		await _scenario_glass()
	if _only.is_empty() or _only == "fuel":
		await _scenario_fuel()
	print("%sRX_SUMMARY fails=%d" % [_p(), _fails.size()])
	for f in _fails:
		print("%sRX_FAIL: %s" % [_p(), f])
	print("%sRX_RESULT: %s" % [_p(), "FAILED" if _failed else "OK"])
	quit(1 if _failed else 0)


func _p() -> String:
	return "" if _prefix.is_empty() else _prefix + " "


func _check(ok: bool, msg: String) -> void:
	if not ok:
		_failed = true
		_fails.append(msg)


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _reset() -> void:
	_main.call("reset_map")
	await _wait(0.5)


func _ride(duration: float) -> void:
	var t := 0.0
	while t < duration:
		await create_timer(0.05).timeout
		t += 0.05


func _profile(kind: String) -> Dictionary:
	if _rx == null:
		return {}
	var out = _rx.profile(kind)
	return out if out is Dictionary else {}


func _prop_profile(kind: String) -> Dictionary:
	if _rx == null:
		return {}
	var out = _rx.prop_profile(kind)
	return out if out is Dictionary else {}


# --- 1. material rules -------------------------------------------------------

func _scenario_rules() -> void:
	var fails_seen := {}
	var distinct := 0
	for kind in KINDS:
		var rule := _profile(kind)
		if rule.is_empty():
			print("%sRX_RULE kind=%s missing=1" % [_p(), kind])
			continue
		var need := ["strength", "depth", "branch", "grow_s", "break_wave", "spread_m", "throw", "fail", "shard", "hold_mul", "rubble_depth"]
		var ok := true
		for key in need:
			if not rule.has(key):
				ok = false
		var fail_name := String(rule.get("fail", ""))
		if not fails_seen.has(fail_name):
			fails_seen[fail_name] = true
			distinct += 1
		print("%sRX_RULE kind=%s strength=%.2f depth=%d branch=%d grow=%.2f spread=%.2f throw=%.2f fail=%s shard=%s hold=%.2f rubble=%d ok=%s" % [
			_p(), kind, float(rule.get("strength", 0.0)), int(rule.get("depth", 0)), int(rule.get("branch", 0)),
			float(rule.get("grow_s", 0.0)), float(rule.get("spread_m", 0.0)), float(rule.get("throw", 0.0)),
			fail_name, String(rule.get("shard", "")), float(rule.get("hold_mul", 0.0)), int(rule.get("rubble_depth", 0)), str(ok),
		])
		if not ok:
			_check(false, "rule row %s is missing a field" % kind)
	var con := _profile("concrete")
	var framed := _profile("framed_concrete")
	var brick := _profile("brick")
	var metal := _profile("metal")
	var glass := _profile("glass")
	_check(distinct >= 8, "material rules share too many failure modes (%d distinct)" % distinct)
	_check(not framed.is_empty() and int(framed.get("depth", 99)) < int(con.get("depth", 0)),
		"framed concrete crack front is not tighter than plain concrete")
	_check(not brick.is_empty() and float(brick.get("spread_m", 0.0)) > float(framed.get("spread_m", 99.0)),
		"brick cracks do not spread further than framed concrete")
	_check(not glass.is_empty() and int(glass.get("rubble_depth", 9)) < int(con.get("rubble_depth", 0)),
		"glass rubble limit is not lower than concrete")
	_check(not metal.is_empty() and int(metal.get("break_wave", 0)) > 90,
		"metal must bend and tear, not crumble from a crack front")
	_check(float(glass.get("throw", 0.0)) > float(metal.get("throw", 9.0)),
		"glass does not throw further than metal")
	_check(float(brick.get("throw", 0.0)) > float(con.get("throw", 9.0)),
		"brick does not throw further than concrete")
	var prop_checks := {"barrel": "bursts_and_throws", "fence": "folds_and_falls", "bikerack": "folds_and_falls", "hedge": "scatters", "litter": "scatters", "kiosk": "breaks_apart"}
	var props_ok := true
	for kind in prop_checks:
		var pr := _prop_profile(String(kind))
		if pr.is_empty() or String(pr.get("fail", "")) != String(prop_checks[kind]):
			props_ok = false
		var p_fold := bool(pr.get("fold", false))
		var p_scatter := bool(pr.get("scatter", false))
		print("%sRX_PROP_RULE kind=%s strength=%.2f throw=%.2f fail=%s fold=%s scatter=%s" % [
			_p(), kind, float(pr.get("strength", 0.0)), float(pr.get("throw", 0.0)),
			String(pr.get("fail", "missing")), str(p_fold), str(p_scatter),
		])
	_check(props_ok, "prop rule rows are missing or have the wrong failure mode")
	print("%sRX_RULES distinct_fails=%d kinds=%d props_ok=%s" % [_p(), distinct, KINDS.size(), str(props_ok)])


# --- 2. crack fronts per material and finish layers ---------------------------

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


func _scenario_crack() -> void:
	# Finish layers on the real map: plaster on a brick/concrete wall face and
	# tile on a masonry floor top.
	var plaster_cells := 0
	var tile_cells := 0
	if _world.has_method("finish_at_cell"):
		var grid: PackedByteArray = _world._grid
		for gz in range(8, 66):
			for gx in range(8, 70):
				for gy in range(2, 14):
					var mat := int(grid[_world._idx(gx, gy, gz)])
					if mat != VoxelMaterials.BRICK and mat != VoxelMaterials.CONCRETE:
						continue
					var finish := String(_world.call("finish_at_cell", gx, gy, gz))
					if finish == "plaster":
						plaster_cells += 1
					elif finish == "tile":
						tile_cells += 1
	print("%sRX_FINISH plaster_cells=%d tile_cells=%d" % [_p(), plaster_cells, tile_cells])
	_check(plaster_cells > 0, "no plaster wall face cells were found on the map")
	_check(tile_cells > 0, "no tile floor top cells were found on the map")

	var cells_by_kind := {}
	for item in STRIP_MATS:
		var kind := String(item[0])
		var mat := int(item[1])
		await _reset()
		var start := _find_air_strip(10)
		if start.x < 0:
			_check(false, "no air strip for the %s crack test" % kind)
			continue
		var mats: Array = []
		for _i in 9:
			mats.append(mat)
		_place_strip(start, mats)
		var removed := Vector3((start.x + 0.5) * CELL, (start.y + 0.5) * CELL, (start.z - 1 + 0.5) * CELL)
		var hit_pos: Array[Vector3] = [removed]
		var stats_before: Dictionary = _world.call("reaction_stats") if _world.has_method("reaction_stats") else {}
		_world.call("_crack_rim", hit_pos, PackedByteArray(), AABB())
		await _wait(0.95)
		var count := 0
		var max_level := 0
		for i in 9:
			var lv := _damage_at(start.x + i, start.y, start.z)
			if lv > 0:
				count += 1
				max_level = maxi(max_level, lv)
		cells_by_kind[kind] = count
		var stats_after: Dictionary = _world.call("reaction_stats") if _world.has_method("reaction_stats") else {}
		var fk: Dictionary = stats_after.get("front_kinds", {}) if not stats_after.is_empty() else {}
		var before_k := int((stats_before.get("front_kinds", {}) as Dictionary).get(kind, 0)) if not stats_before.is_empty() else 0
		var made_front := int(fk.get(kind, 0)) - before_k
		print("%sRX_CRACK kind=%s cells=%d max_level=%d front=%d" % [_p(), kind, count, max_level, made_front])
		_check(count >= 2, "%s crack front marked only %d cells" % [kind, count])
		if _world.has_method("reaction_stats"):
			_check(made_front >= 1 or kind == "asphalt" or kind == "glass", "%s did not start a named crack front" % kind)
	_check(int(cells_by_kind.get("wood", 0)) > int(cells_by_kind.get("metal", 0)),
		"wood crack front (%d) did not outrun metal (%d)" % [int(cells_by_kind.get("wood", 0)), int(cells_by_kind.get("metal", 0))])
	_check(int(cells_by_kind.get("brick", 0)) > int(cells_by_kind.get("metal", 0)),
		"brick crack front (%d) did not outrun metal (%d)" % [int(cells_by_kind.get("brick", 0)), int(cells_by_kind.get("metal", 0))])
	_check(int(cells_by_kind.get("glass", 0)) >= int(cells_by_kind.get("metal", 0)),
		"glass crack front (%d) is shorter than metal (%d)" % [int(cells_by_kind.get("glass", 0)), int(cells_by_kind.get("metal", 0))])


# --- 3. delayed and staged collapse ------------------------------------------

func _scenario_delay() -> void:
	await _reset()
	var c0: Dictionary = _collapse.call("reaction_stats") if _collapse.has_method("reaction_stats") else {}
	var held0: int = int(_debris.call("sag_held_count"))
	var dropped0: int = int(_debris.call("sag_dropped_count"))
	_player.global_position = Vector3(14.0, 1.3, 41.4)
	_player.velocity = Vector3.ZERO
	_player.rotation = Vector3(0.0, 0.0, 0.0)
	_player.set("_pitch", 0.0)
	_weapons.call("set_active", 1)
	await _wait(0.25)
	_weapons.call("fire")
	var t := 0.0
	while t < 1.6:
		await _wait(0.05)
		t += 0.05
	var c1: Dictionary = _collapse.call("reaction_stats") if _collapse.has_method("reaction_stats") else {}
	var held: int = int(_debris.call("sag_held_count")) - held0
	var dropped: int = int(_debris.call("sag_dropped_count")) - dropped0
	var staged := int(c1.get("staged_calls", 0)) - int(c0.get("staged_calls", 0))
	var edge := int(c1.get("edge_groups", 0)) - int(c0.get("edge_groups", 0))
	var core := int(c1.get("core_groups", 0)) - int(c0.get("core_groups", 0))
	print("%sRX_DELAY staged=%d edge=%d core=%d held=%d dropped=%d sag_delay=%.0f tilt=%.3f" % [
		_p(), staged, edge, core, held, dropped, float(_debris.call("last_sag_delay_ms")), float(_debris.call("max_sag_tilt")),
	])
	_check(_collapse.has_method("reaction_stats"), "collapse staged reaction stats are missing")
	_check(held > 0, "no wall piece held before dropping")
	_check(staged > 0, "no staged collapse calls were recorded")
	_check(dropped > 0, "held wall piece never dropped")
	_check(float(_debris.call("last_sag_delay_ms")) >= 180.0, "wall drop delay is under 180 ms")


# --- 4. props, hedge, litter and the voxel kiosk -----------------------------

func _first_prop(kind: String) -> PropBody:
	for node in get_nodes_in_group("prop"):
		var prop := node as PropBody
		if prop != null and is_instance_valid(prop) and not prop.dead and prop.kind == kind:
			return prop
	return null


func _scenario_props() -> void:
	await _reset()
	var before: Dictionary = _props.call("reaction_stats") if _props.has_method("reaction_stats") else {}
	var fence := _first_prop("fence")
	var rack := _first_prop("bikerack")
	var hedge := _first_prop("hedge")
	var litter := _first_prop("litter")
	var fence_start := fence.global_position if fence != null else Vector3.ZERO
	var hedge_start := hedge.global_position if hedge != null else Vector3.ZERO
	if fence != null:
		_props.call("damage", fence.global_position - Vector3(0.6, 0.0, 0.0), 1.0, 1.2)
	if rack != null:
		_props.call("damage", rack.global_position, 1.0, 1.2)
	if hedge != null:
		_props.call("damage", hedge.global_position, 1.0, 1.2)
	if litter != null:
		_props.call("damage", litter.global_position, 0.8, 1.0)
	await _wait(0.8)
	var after: Dictionary = _props.call("reaction_stats") if _props.has_method("reaction_stats") else {}
	var folded := int(after.get("folded", 0)) - int(before.get("folded", 0))
	var scattered := int(after.get("scattered", 0)) - int(before.get("scattered", 0))
	var fence_shift := fence.global_position.distance_to(fence_start) if fence != null and is_instance_valid(fence) else 0.0
	var hedge_shift := hedge.global_position.distance_to(hedge_start) if hedge != null and is_instance_valid(hedge) else 0.0
	var fence_state: Dictionary = fence.call("damage_state") if fence != null and is_instance_valid(fence) else {}
	var hedge_state: Dictionary = hedge.call("damage_state") if hedge != null and is_instance_valid(hedge) else {}
	print("%sRX_PROPS folded=%d scattered=%d fence_shift=%.2f hedge_shift=%.2f fence_folded=%s hedge_scattered=%s rack_found=%s" % [
		_p(), folded, scattered, fence_shift, hedge_shift, str(bool(fence_state.get("folded", false))),
		str(bool(hedge_state.get("scattered", false))), str(rack != null),
	])
	_check(_props.has_method("reaction_stats"), "prop reaction stats are missing")
	_check(folded >= 1, "no fence or rack folded")
	_check(scattered >= 2, "hedge and litter did not scatter (count=%d)" % scattered)
	_check(bool(fence_state.get("folded", false)), "fence did not enter the folded state")
	_check(bool(hedge_state.get("scattered", false)), "hedge did not enter the scattered state")
	_check(fence_shift > 0.05 and hedge_shift > 0.05, "folded/scattered props did not move")

	# Kiosk: brick walls, glass front, metal roof. A hit breaks all three and
	# the roof and walls come down as pieces.
	await _reset()
	var center := Vector3((95.0 + 0.5) * CELL, (4.0 + 0.5) * CELL, (196.0 + 0.5) * CELL)
	var res: Dictionary = _world.destroy_sphere(center, 2.3)
	var mats: PackedByteArray = res["materials"]
	var brick_n := 0
	var glass_n := 0
	var metal_n := 0
	for m in mats:
		if int(m) == VoxelMaterials.BRICK:
			brick_n += 1
		elif int(m) == VoxelMaterials.GLASS:
			glass_n += 1
		elif int(m) == VoxelMaterials.METAL:
			metal_n += 1
	await _wait(1.2)
	var collapsed := _world.collapsed_total
	var rx_stats: Dictionary = _world.call("reaction_stats") if _world.has_method("reaction_stats") else {}
	print("%sRX_KIOSK removed=%d brick=%d glass=%d metal=%d collapsed=%d cracked=%d" % [
		_p(), int(res["count"]), brick_n, glass_n, metal_n, collapsed, _world.cracked_count(),
	])
	_check(brick_n > 0 and glass_n > 0 and metal_n > 0, "kiosk hit did not break brick, glass and metal together")
	_check(collapsed > 0, "kiosk did not come apart into falling pieces")
	_check(not rx_stats.is_empty(), "world reaction stats are missing")


# --- 5. fire follows damage: drafts, weakening and faster breaks -------------

func _scenario_fire() -> void:
	await _reset()
	if _world.cell_material(64, 2, 24) != VoxelMaterials.WOOD:
		_check(false, "house wall cell (64,2,24) is not wood")
		return
	if not bool(_fire.call("ignite_cell", 64, 2, 24)):
		_check(false, "wood wall cell did not accept fire")
		return
	var peak_y := 2
	var t := 0.0
	var weak0 := 0
	var weakened0 := 0
	while t < 7.0:
		await _wait(0.10)
		t += 0.10
		if _fire.has_method("reaction_stats"):
			var fs: Dictionary = _fire.call("reaction_stats")
			weak0 = int(fs.get("weak_breaks", 0))
		if _world.has_method("reaction_stats"):
			var ws: Dictionary = _world.call("reaction_stats")
			weakened0 = int(ws.get("fire_weakened", 0))
		var burning: Dictionary = _fire.get("_burning")
		for key in burning.keys():
			var k := key as Vector3i
			if k.x >= 61 and k.x <= 67 and k.z == 24:
				peak_y = maxi(peak_y, k.y)
		# Piece 18 closeout: the old stop at the first weak break measured only
		# 2 breaks because the wall fell before more burnt wood had burned out.
		# Wait for a real sample of weak breaks so the gate can tell weak
		# weakening from strong.
		if peak_y >= 6 and weak0 >= 6 and weakened0 > 0:
			break
	var fstats: Dictionary = _fire.call("reaction_stats") if _fire.has_method("reaction_stats") else {}
	var wstats: Dictionary = _world.call("reaction_stats") if _world.has_method("reaction_stats") else {}
	var draft := int(fstats.get("draft_events", 0))
	var weak := int(fstats.get("weak_breaks", 0))
	var climbs := int(fstats.get("hole_climbs", 0))
	var weakened := int(wstats.get("fire_weakened", 0))
	print("%sRX_FIRE peak_y=%d draft=%d weak_breaks=%d hole_climbs=%d weakened=%d burned=%d elapsed=%.2f" % [
		_p(), peak_y, draft, weak, climbs, weakened, int(_fire.call("burned_count")), t,
	])
	_check(_fire.has_method("reaction_stats"), "fire reaction stats are missing")
	_check(peak_y >= 5, "fire did not climb the wall past y=%d" % peak_y)
	_check(draft > 0, "no fire draft events were seen around the open wall")
	_check(weakened > 0, "fire did not weaken any burnt wood cells")
	_check(weak >= 6, "only %d weakened burnt wood cells broke sooner than a sound one (need >=6)" % weak)


# --- 6. rubble from rubble down to a limit ------------------------------------

func _find_air_box(w: int, h: int, d: int) -> Vector3i:
	var grid: PackedByteArray = _world._grid
	for gy in range(42, 20, -1):
		for gz in range(60, 120):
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


func _box_group(start: Vector3i, w: int, h: int, d: int, mat: int) -> Dictionary:
	var cells: Array = []
	for dz in d:
		for dy in h:
			for dx in w:
				cells.append(Vector3i(start.x + dx, start.y + dy, start.z + dz))
	var lo := Vector3(start)
	var hi := Vector3(start.x + w - 1, start.y + h - 1, start.z + d - 1)
	var size := (hi - lo + Vector3.ONE) * CELL
	return {"cells": cells, "center": lo * CELL + size * 0.5, "size": size, "material": mat, "count": cells.size()}


func _active_with_depth(mat: int, depth: int, min_cells: int) -> RigidBody3D:
	var best: RigidBody3D = null
	var best_n := 0
	for item in _debris.get("_active"):
		var body := item as RigidBody3D
		if body == null or not is_instance_valid(body):
			continue
		if int(body.get_meta("material", 0)) != mat:
			continue
		if int(body.get_meta("split_depth", 0)) != depth:
			continue
		var n := (body.get_meta("cells", []) as Array).size()
		if n >= min_cells and n > best_n:
			best = body
			best_n = n
	return best


func _scenario_rubble() -> void:
	await _reset()
	var start := _find_air_box(4, 1, 4)
	if start.x < 0:
		_check(false, "no air box for the rubble test")
		return
	var group := _box_group(start, 4, 1, 4, VoxelMaterials.CONCRETE)
	_debris.call("spawn_chunks", [group])
	await _wait(0.20)
	var root := _active_with_depth(VoxelMaterials.CONCRETE, 0, 16)
	if root == null:
		_check(false, "could not spawn a concrete slab for the rubble test")
		return
	root.linear_velocity = Vector3(0.0, -7.5, 0.0)
	_debris.call("_split_body", root, 7.5)
	await _wait(0.30)
	var child := _active_with_depth(VoxelMaterials.CONCRETE, 1, 4)
	var split1 := child != null
	if child != null:
		child.linear_velocity = Vector3(0.0, -7.0, 0.0)
		_debris.call("_split_body", child, 7.0)
		await _wait(0.30)
	var depth2 := _active_with_depth(VoxelMaterials.CONCRETE, 2, 1)
	var rs: Dictionary = _debris.call("rubble_reaction_stats") if _debris.has_method("rubble_reaction_stats") else {}
	var rebreaks := int(rs.get("rebreaks", -1))
	var max_depth := int(rs.get("max_split_depth", -1))
	var limit_ok := false
	if depth2 != null:
		depth2.linear_velocity = Vector3(0.0, -9.0, 0.0)
		limit_ok = not bool(_debris.call("_can_split", depth2, 99.0))
	print("%sRX_RUBBLE split1=%s depth2=%s rebreaks=%d max_depth=%d limit_stops=%s children=%d" % [
		_p(), str(split1), str(depth2 != null), rebreaks, max_depth, str(limit_ok), int(rs.get("rubble_children", -1)),
	])
	_check(_debris.has_method("rubble_reaction_stats"), "rubble-from-rubble stats are missing")
	_check(split1, "first split made no concrete child piece")
	_check(depth2 != null, "a child rubble piece did not break again")
	_check(rebreaks >= 1, "no re-break of a child piece was counted")
	_check(max_depth == 2, "concrete rubble reached depth %d instead of the rule limit 2" % max_depth)
	_check(limit_ok, "a depth-limit rubble piece would still split")


# --- 7. glass shatters and throws shards -------------------------------------

func _scenario_glass() -> void:
	await _reset()
	var before: Dictionary = _debris.call("material_reaction_stats")
	var start := _find_air_box(4, 1, 4)
	if start.x < 0:
		_check(false, "no air box for the glass test")
		return
	# A 4 x 4 glass pane high over the map: hand its positions to the debris
	# layer as a glass batch, which holds, falls and shatters the shards again.
	var gpos: Array[Vector3] = []
	var gmats := PackedByteArray()
	for dz in 4:
		for dx in 4:
			var c := Vector3i(start.x + dx, start.y, start.z + dz)
			gpos.append(Vector3((c.x + 0.5) * CELL, (c.y + 0.5) * CELL, (c.z + 0.5) * CELL))
			gmats.append(VoxelMaterials.GLASS)
	var center := Vector3((start.x + 2.0) * CELL, (start.y + 0.5) * CELL, (start.z + 2.0) * CELL)
	_debris.call("spawn_rubble", gpos, gmats, center, 1.0)
	var t := 0.0
	var peak_speed := 0.0
	var peak_live := 0
	while t < 3.6:
		await _wait(0.10)
		t += 0.10
		var live := 0
		for item in _debris.get("_active"):
			var body := item as RigidBody3D
			if body != null and is_instance_valid(body) and int(body.get_meta("material", 0)) == VoxelMaterials.GLASS:
				live += 1
				peak_speed = maxf(peak_speed, body.linear_velocity.length())
		peak_live = maxi(peak_live, live)
	var after: Dictionary = _debris.call("material_reaction_stats")
	var batches := int(after.get("glass_batches", 0)) - int(before.get("glass_batches", 0))
	var pieces := int(after.get("glass_pieces", 0)) - int(before.get("glass_pieces", 0))
	var rebreaks := int(after.get("rebreaks", 0)) - int(before.get("rebreaks", 0))
	print("%sRX_GLASS cells=%d batches=%d pieces=%d live_peak=%d peak_speed=%.2f rebreaks=%d" % [
		_p(), gpos.size(), batches, pieces, peak_live, peak_speed, rebreaks,
	])
	_check(batches >= 1, "the glass panel did not shatter into a glass batch")
	_check(pieces >= 8, "too few glass shard pieces were recorded (%d)" % pieces)
	_check(peak_live >= 8, "too few glass shard bodies were in the air (%d)" % peak_live)
	_check(peak_speed >= 2.3, "glass shards were not thrown fast enough (%.2f m/s)" % peak_speed)
	print("%sRX_GLASS rebreaks=%d" % [_p(), rebreaks])


# --- 8. fuel chain: barrels burst and throw neighbours -----------------------

func _scenario_fuel() -> void:
	await _reset()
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
	if cluster.size() < 3:
		_check(false, "barrel cluster has only %d barrels" % cluster.size())
		return
	var starts: Array[Vector3] = []
	for prop in cluster:
		starts.append(prop.global_position)
	var dead0 := int(_props.call("dead_count_of", "barrel"))
	var fuel0 := int(_props.call("fuel_destroyed"))
	var moved0 := int(_props.call("moved_count"))
	_props.call("damage", cluster[0].global_position, 0.8, 1.0)
	var t := 0.0
	var chain_time := 0.0
	while t < 4.0:
		await _wait(0.1)
		t += 0.1
		if int(_props.call("dead_count_of", "barrel")) - dead0 >= 3:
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
	var chain: Dictionary = _props.call("chain_stats") if _props.has_method("chain_stats") else {}
	print("%sRX_FUEL dead=%d fuel=%d moved=%d shift=%.2f time=%.2fs chain_events=%d worst_ms=%.2f" % [
		_p(), dead, fuel, moved, max_shift, chain_time, int(chain.get("events", 0)), float(chain.get("worst_ms", 0.0)),
	])
	_check(dead >= 3, "only %d barrels exploded (need a chain of 3)" % dead)
	_check(fuel >= 3, "only %d fuel props counted" % fuel)
	_check(moved >= 2, "the blast did not throw neighbour barrels (moved=%d)" % moved)
	_check(max_shift >= 0.25, "neighbour barrels barely moved (%.2f m)" % max_shift)
