extends SceneTree

## Piece 34 map detail and building check. Covers: the two new building types
## (brick house block with pitched roof and balconies, glass-fronted office /
## shop with framed windows, interior walls, staircase and flat roof), street
## detail cells (road markings, pipes, poles and cable, bus stops, barriers,
## roof plant), the props per graphics preset, a rocket hit on the glass front,
## a support loss collapsing the house block, wood fire inside the new house,
## and exact reset with no leaks.
## Run: godot --headless --path . --script res://tools/map_detail_test.gd

const EXPECTED_INITIAL := 249509
const EXPECTED_DESTROYABLE := 118437
const BASE_PROPS := 39
const DETAIL_BASE := 47
const DETAIL_STEP := 14
const HOUSE := Rect2i(102, 154, 24, 40)
const OFFICE := Rect2i(112, 204, 14, 36)
const GLASS_FRONT := Rect2i(125, 208, 1, 29)

var _main: Node
var _world: VoxelWorld
var _fire: Node
var _props: Node
var _player: CharacterBody3D
var _weapons: Node3D
var _started := false
var _failed := false
var _fails: Array[String] = []


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	current_scene = _main


func _process(_delta: float) -> bool:
	if not _started:
		_started = true
		_run()
	return false


func _fail(text: String) -> void:
	_failed = true
	_fails.append(text)
	print("MD: FAIL %s" % text)


func _ok(text: String) -> void:
	print("MD: ok %s" % text)


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _reset() -> void:
	_main.call("reset_map")
	await _wait(0.45)


func _run() -> void:
	await _wait(0.8)
	_world = _main.get_node("VoxelWorld") as VoxelWorld
	_fire = _main.get_node("Fire")
	_props = _main.get_node("Props")
	_player = _main.get_node("Player") as CharacterBody3D
	_weapons = _player.get_node("Head/Camera/Weapons") as Node3D
	await _test_buildings()
	await _test_counts()
	await _test_break()
	await _test_collapse()
	await _test_fire()
	await _test_reset_leaks()
	await _reset()
	GameSettings.set_preset(1, self)
	print("MD: fails=%d results=%s" % [_fails.size(), str(_fails)])
	print("MAP_DETAIL_RESULT: %s" % ("FAIL" if _failed else "OK"))
	quit(1 if _failed else 0)


func _box_air(x0: int, y0: int, z0: int, dx: int, dy: int, dz: int) -> bool:
	for z in range(z0, z0 + dz):
		for y in range(y0, y0 + dy):
			for x in range(x0, x0 + dx):
				if _world.cell_material(x, y, z) != 0:
					return false
	return true


func _count_mat(r: Rect2i, y0: int, y1: int, mat: int) -> int:
	var n := 0
	for z in range(r.position.y, r.position.y + r.size.y):
		for y in range(y0, y1):
			for x in range(r.position.x, r.position.x + r.size.x):
				if _world.cell_material(x, y, z) == mat:
					n += 1
	return n


func _count_solid(r: Rect2i, y0: int, y1: int) -> int:
	var n := 0
	for z in range(r.position.y, r.position.y + r.size.y):
		for y in range(y0, y1):
			for x in range(r.position.x, r.position.x + r.size.x):
				if _world.cell_material(x, y, z) != 0:
					n += 1
	return n


func _find_prop(kind: String, pos: Vector3, radius := 1.2) -> PropBody:
	var best: PropBody = null
	var best_d := radius
	for node in get_nodes_in_group("prop"):
		var prop := node as PropBody
		if prop == null or not is_instance_valid(prop) or prop.dead or prop.kind != kind:
			continue
		var d := prop.global_position.distance_to(pos)
		if d <= best_d:
			best_d = d
			best = prop
	return best


func _burning_props() -> int:
	var n := 0
	for node in get_nodes_in_group("prop"):
		var prop := node as PropBody
		if prop != null and is_instance_valid(prop) and not prop.dead and prop.burning:
			n += 1
	return n


func _test_buildings() -> void:
	var checks: Array = [
		["house corner brick pier", _world.cell_material(102, 2, 154) == VoxelMaterials.BRICK],
		["house core column concrete", _world.cell_material(114, 3, 173) == VoxelMaterials.CONCRETE],
		["house stair wood handrail", _world.cell_material(107, 3, 187) == VoxelMaterials.WOOD],
		["house wood door frame", _world.cell_material(111, 4, 168) == VoxelMaterials.WOOD],
		["house floor wood runner", _world.cell_material(113, 7, 178) == VoxelMaterials.WOOD],
		["house wall clock metal", _world.cell_material(112, 10, 182) == VoxelMaterials.METAL],
		["house lamp fixture glass", _world.cell_material(122, 5, 172) == VoxelMaterials.GLASS],
		["house brick wall", _world.cell_material(102, 4, 172) == VoxelMaterials.BRICK],
		["house framed glass window", _world.cell_material(102, 4, 163) == VoxelMaterials.GLASS],
		["house window metal frame", _world.cell_material(102, 4, 162) == VoxelMaterials.METAL],
		["house front door open", _world.cell_material(125, 3, 172) == 0],
		["house floor 2 slab", _world.cell_material(110, 7, 175) == VoxelMaterials.CONCRETE],
		["house floor 3 slab", _world.cell_material(110, 12, 175) == VoxelMaterials.CONCRETE],
		["house stair step", _world.cell_material(105, 3, 187) == VoxelMaterials.CONCRETE],
		["house interior partition", _world.cell_material(110, 4, 168) == VoxelMaterials.BRICK],
		["house wood counter", _world.cell_material(118, 2, 180) == VoxelMaterials.WOOD],
		["house balcony slab", _world.cell_material(126, 7, 165) == VoxelMaterials.CONCRETE],
		["house balcony rail", _world.cell_material(127, 10, 165) == VoxelMaterials.METAL],
		["house pitched roof eave", _world.cell_material(101, 18, 160) == VoxelMaterials.CONCRETE],
		["house pitched roof ridge", _world.cell_material(113, 23, 170) == VoxelMaterials.CONCRETE],
		["house roof chimney", _world.cell_material(114, 25, 167) == VoxelMaterials.METAL],
		["office brick wall", _world.cell_material(112, 4, 215) == VoxelMaterials.BRICK],
		["office core column concrete", _world.cell_material(119, 3, 221) == VoxelMaterials.CONCRETE],
		["office stair wood handrail", _world.cell_material(116, 4, 216) == VoxelMaterials.WOOD],
		["office wood door frame", _world.cell_material(118, 4, 225) == VoxelMaterials.WOOD],
		["office floor wood runner", _world.cell_material(119, 8, 222) == VoxelMaterials.WOOD],
		["office glass front", _world.cell_material(125, 4, 210) == VoxelMaterials.GLASS],
		["office front metal mullion", _world.cell_material(125, 4, 212) == VoxelMaterials.METAL],
		["office front door open", _world.cell_material(125, 3, 221) == 0],
		["office floor 2 slab", _world.cell_material(118, 8, 214) == VoxelMaterials.CONCRETE],
		["office stair step", _world.cell_material(114, 3, 215) == VoxelMaterials.CONCRETE],
		["office interior partition", _world.cell_material(118, 4, 210) == VoxelMaterials.BRICK],
		["office wood counter", _world.cell_material(122, 2, 215) == VoxelMaterials.WOOD],
		["office flat roof slab", _world.cell_material(118, 14, 220) == VoxelMaterials.CONCRETE],
		["office roof parapet", _world.cell_material(112, 15, 220) == VoxelMaterials.CONCRETE],
		["office roof plant", _world.cell_material(119, 15, 209) == VoxelMaterials.METAL],
		["house doorway is 2x4 air", _box_air(125, 2, 172, 1, 4, 2)],
		["office doorway is 2x4 air", _box_air(125, 2, 220, 1, 4, 2)],
		["house interior doorway 2x4 air", _box_air(111, 2, 169, 4, 4, 1)],
		["house window glass larger than a cell", _count_mat(Rect2i(102, 162, 1, 4), 3, 5, VoxelMaterials.GLASS) >= 4],
		["office window glass larger than a cell", _count_mat(Rect2i(112, 210, 1, 4), 3, 5, VoxelMaterials.GLASS) >= 4],
		["spawn cell clear", _world.cell_material(18, 2, 8) == 0 and _world.cell_material(18, 3, 8) == 0 and _world.cell_material(17, 2, 8) == 0 and _world.cell_material(19, 2, 8) == 0 and _world.cell_material(18, 2, 7) == 0 and _world.cell_material(18, 2, 9) == 0],
		["street lanes clear", _box_air(60, 2, 8, 1, 4, 1) and _box_air(6, 2, 60, 1, 4, 1) and _box_air(60, 2, 138, 1, 4, 1) and _box_air(134, 2, 60, 1, 4, 1)],
		["bus stop metal post", _world.cell_material(104, 4, 150) == VoxelMaterials.METAL],
		["bus stop roof slab", _world.cell_material(107, 7, 150) == VoxelMaterials.METAL],
		["bus stop glass back", _world.cell_material(108, 4, 151) == VoxelMaterials.GLASS],
		["road zebra marking", _world.cell_material(58, 1, 8) == VoxelMaterials.CONCRETE],
		["road centre dash", _world.cell_material(24, 1, 10) == VoxelMaterials.CONCRETE],
		["wall pipeline", _world.cell_material(53, 3, 50) == VoxelMaterials.METAL],
		["utility pole", _world.cell_material(20, 7, 157) == VoxelMaterials.WOOD],
		["overhead cable", _world.cell_material(26, 12, 157) == VoxelMaterials.WOOD],
		["road barrier", _world.cell_material(33, 2, 139) == VoxelMaterials.CONCRETE],
		["roof AC box", _world.cell_material(41, 21, 60) == VoxelMaterials.METAL],
		["tyre mark asphalt", _world.cell_material(115, 1, 148) == VoxelMaterials.ASPHALT],
		["drain metal grate", _world.cell_material(86, 1, 21) == VoxelMaterials.METAL],
		["kiosk brick wall", _world.cell_material(93, 3, 196) == VoxelMaterials.BRICK],
		["kiosk glass window", _world.cell_material(95, 3, 198) == VoxelMaterials.GLASS],
		["garden fence wood", _world.cell_material(82, 2, 190) == VoxelMaterials.WOOD],
		["house room table wood", _world.cell_material(109, 2, 159) == VoxelMaterials.WOOD],
		["house bed frame wood", _world.cell_material(104, 13, 161) == VoxelMaterials.WOOD],
		["office room table wood", _world.cell_material(116, 3, 223) == VoxelMaterials.WOOD],
	]
	var bad := 0
	for item in checks:
		if not bool(item[1]):
			_fail("missing detail: %s" % String(item[0]))
			bad += 1
	var house_glass := _count_mat(HOUSE, 2, 30, VoxelMaterials.GLASS)
	var house_wood := _count_mat(HOUSE, 2, 30, VoxelMaterials.WOOD)
	var office_glass := _count_mat(OFFICE, 2, 20, VoxelMaterials.GLASS)
	var office_wood := _count_mat(OFFICE, 2, 20, VoxelMaterials.WOOD)
	var lights := 0
	for child in _world.get_children():
		if child is OmniLight3D:
			lights += 1
	print("MD: cells house_glass=%d house_wood=%d office_glass=%d office_wood=%d lights=%d" % [
		house_glass, house_wood, office_glass, office_wood, lights])
	if house_glass < 50 or office_glass < 50:
		_fail("too little glass in the new buildings (%d / %d)" % [house_glass, office_glass])
	if house_wood < 60 or office_wood < 60:
		_fail("too little interior wood in the new buildings (%d / %d)" % [house_wood, office_wood])
	if lights < 25:
		_fail("new interior lights missing (%d world omni lights)" % lights)
	var house_table := _find_prop("table", Vector3(60.25, 4.75, 92.25), 0.8)
	var office_table := _find_prop("table", Vector3(61.0, 5.25, 106.0), 0.8)
	var bench := _find_prop("bench", Vector3(54.0, 1.3, 75.6), 0.8)
	var pallet := _find_prop("pallet", Vector3(21.0, 1.1, 43.0), 0.8)
	var gate := _find_prop("gate", Vector3(43.25, 1.0, 98.75), 0.8)
	var hedge := _find_prop("hedge", Vector3(46.75, 1.0, 101.25), 0.8)
	var rack := _find_prop("bikerack", Vector3(45.0, 1.0, 99.6), 0.8)
	var litter := _find_prop("litter", Vector3(50.2, 1.0, 100.6), 0.8)
	if gate == null or hedge == null or rack == null or litter == null:
		_fail("street polish props missing (gate=%s hedge=%s rack=%s litter=%s)" % [str(gate), str(hedge), str(rack), str(litter)])
	if house_table == null or office_table == null:
		_fail("interior tables missing (house=%s office=%s)" % [str(house_table), str(office_table)])
	if bench == null or pallet == null:
		_fail("street detail props missing (bench=%s pallet=%s)" % [str(bench), str(pallet)])
	if bad == 0:
		_ok("both new buildings and street detail cells present (%d checks)" % checks.size())


func _test_counts() -> void:
	if _world.initial_cell_count != EXPECTED_INITIAL:
		_fail("initial cells %d, want %d" % [_world.initial_cell_count, EXPECTED_INITIAL])
	if _world.destroyable_total != EXPECTED_DESTROYABLE:
		_fail("destroyable cells %d, want %d" % [_world.destroyable_total, EXPECTED_DESTROYABLE])
	if _world.unsupported_count() != 0:
		_fail("%d cells are unsupported at load" % _world.unsupported_count())
	var lines: Array[String] = []
	for q in 4:
		GameSettings.set_preset(q, self)
		await _wait(0.4)
		var total := int(_props.call("prop_count"))
		var detail := int(_props.call("detail_count"))
		var want_total := BASE_PROPS + DETAIL_BASE + DETAIL_STEP * q
		var want_detail := DETAIL_BASE + DETAIL_STEP * q
		var fuel := int(_props.call("fuel_total"))
		lines.append("preset%d props=%d detail=%d fuel=%d" % [q, total, detail, fuel])
		if total != want_total:
			_fail("preset %d prop count %d, want %d" % [q, total, want_total])
		if detail != want_detail or detail != int(_props.detail_count_for_preset(q)):
			_fail("preset %d detail count %d, want %d" % [q, detail, want_detail])
		if fuel != 14:
			_fail("preset %d fuel total changed to %d" % [q, fuel])
		if int(_props.call("detail_level")) != q:
			_fail("preset %d detail level is %d" % [q, int(_props.call("detail_level"))])
		if _world.initial_cell_count != EXPECTED_INITIAL or int(_world.call("live_cell_count")) != EXPECTED_INITIAL:
			_fail("preset %d changed the cell count" % q)
		if _world.cell_material(114, 3, 173) != VoxelMaterials.CONCRETE or _world.cell_material(125, 4, 210) != VoxelMaterials.GLASS:
			_fail("preset %d lost the new buildings" % q)
	GameSettings.set_preset(1, self)
	await _wait(0.4)
	_ok("new cells %d (all presets, +%d); props per preset: %s" % [
		EXPECTED_INITIAL, EXPECTED_INITIAL - 236446, ", ".join(lines)])


func _test_break() -> void:
	await _reset()
	var glass0 := _count_mat(GLASS_FRONT, 3, 7, VoxelMaterials.GLASS)
	_player.global_position = Vector3(67.0, 1.3, 110.0)
	_player.velocity = Vector3.ZERO
	_player.rotation = Vector3(0.0, PI / 2.0, 0.0)
	_player.set("_pitch", 0.0)
	await _wait(0.4)
	_weapons.call("set_active", 1)
	await _wait(0.3)
	var destroyed0 := int(_world.destroyed_total)
	_weapons.call("fire")
	await _wait(1.3)
	var glass1 := _count_mat(GLASS_FRONT, 3, 7, VoxelMaterials.GLASS)
	var destroyed := int(_world.destroyed_total) - destroyed0
	print("MD: rocket glass %d -> %d, destroyed=%d" % [glass0, glass1, destroyed])
	if glass0 < 40 or glass1 >= glass0 - 3:
		_fail("rocket did not shatter the office glass front (%d -> %d)" % [glass0, glass1])
	if destroyed < 30:
		_fail("rocket on the office front removed only %d cells" % destroyed)
	await _reset()
	if _count_mat(GLASS_FRONT, 3, 7, VoxelMaterials.GLASS) != glass0:
		_fail("reset did not restore the glass front")
	if int(_world.destroyed_total) != 0 or int(_world.call("live_cell_count")) != EXPECTED_INITIAL:
		_fail("reset did not restore the map after the rocket")
	_ok("rocket shattered the glass front (%d -> %d cells, %d removed) and reset restored it" % [glass0, glass1, destroyed])


func _test_collapse() -> void:
	await _reset()
	var h_before := _count_solid(Rect2i(101, 153, 26, 42), 2, 28)
	var o_before := _count_solid(Rect2i(112, 204, 14, 36), 2, 17)
	var collapsed0 := int(_world.collapsed_total)
	_world.destroy_sphere(Vector3(56.9, 1.6, 86.9), 2.2)
	await _wait(4.5)
	var h_after := _count_solid(Rect2i(101, 153, 26, 42), 2, 28)
	var h_lost := h_before - h_after
	var h_share := float(h_lost) / float(maxi(1, h_before))
	print("MD: collapse house core solid %d -> %d lost=%d (%.0f%%)" % [h_before, h_after, h_lost, h_share * 100.0])
	if h_share < 0.75:
		_fail("house core cut dropped only %d of %d cells (%.0f%%)" % [h_lost, h_before, h_share * 100.0])
	await _reset()
	if _count_solid(Rect2i(101, 153, 26, 42), 2, 28) != h_before:
		_fail("reset did not restore the collapsed house cells")
	if int(_world.call("live_cell_count")) != EXPECTED_INITIAL:
		_fail("reset left %d of %d cells after house collapse" % [int(_world.call("live_cell_count")), EXPECTED_INITIAL])
	await _reset()
	_world.destroy_sphere(Vector3(59.5, 1.6, 111.0), 2.2)
	await _wait(4.5)
	var o_after := _count_solid(Rect2i(112, 204, 14, 36), 2, 17)
	var o_lost := o_before - o_after
	var o_share := float(o_lost) / float(maxi(1, o_before))
	print("MD: collapse office core solid %d -> %d lost=%d (%.0f%%)" % [o_before, o_after, o_lost, o_share * 100.0])
	if o_share < 0.55:
		_fail("office core cut dropped only %d of %d cells (%.0f%%)" % [o_lost, o_before, o_share * 100.0])
	await _reset()
	if _count_solid(Rect2i(112, 204, 14, 36), 2, 17) != o_before:
		_fail("reset did not restore the collapsed office cells")
	if int(_world.call("live_cell_count")) != EXPECTED_INITIAL:
		_fail("reset left %d of %d cells after office collapse" % [int(_world.call("live_cell_count")), EXPECTED_INITIAL])
	var collapsed := int(_world.collapsed_total) - collapsed0
	_ok("house core cut dropped %d of %d cells (%.0f%%), office core cut dropped %d of %d (%.0f%%); reset restored both" % [h_lost, h_before, h_share * 100.0, o_lost, o_before, o_share * 100.0])


func _test_fire() -> void:
	await _reset()
	var bench := _find_prop("bench", Vector3(54.0, 1.3, 75.6), 0.8)
	_fire.call("ignite", Vector3(54.0, 1.5, 75.6), 1.0)
	await _wait(0.5)
	if bench == null or not bench.burning:
		_fail("bench by the bus stop did not catch fire")
	var lit: int = int(_fire.call("ignite", Vector3(59.0, 2.0, 90.0), 1.3))
	var prop_burn := 0
	for i in 12:
		await _wait(0.25)
		prop_burn = maxi(prop_burn, _burning_props())
	var burning := int(_fire.call("burning_count"))
	var burned := int(_fire.call("burned_count"))
	var charred := int(_fire.call("charred_count"))
	var touched := bool(_fire.call("was_ignited", 118, 3, 180))
	print("MD: fire in house lit=%d burning=%d burned=%d charred=%d counter=%s burning_props=%d" % [
		lit, burning, burned, charred, str(touched), prop_burn])
	if lit < 8 or not touched:
		_fail("house wood counter did not catch fire (lit=%d counter=%s)" % [lit, str(touched)])
	if burned < 5 or charred < 5:
		_fail("new house wood did not char and burn (burned=%d charred=%d)" % [burned, charred])
	if prop_burn < 1:
		_fail("no wood prop inside or beside the new house caught fire")
	await _reset()
	if int(_fire.call("burning_count")) != 0 or int(_fire.call("burned_count")) != 0 or int(_fire.call("charred_count")) != 0:
		_fail("reset left fire counters after the house fire")
	var st: Dictionary = _world.look_stats()
	if int(st.get("char", 0)) != 0:
		_fail("reset left char on %d cells" % int(st.get("char", 0)))
	if bench == null or bench.dead or bench.burning:
		_fail("reset did not restore the burnt bench")
	_ok("wood cells and props in the new house burn; reset cleared the fire")


func _test_reset_leaks() -> void:
	var counts: Array[int] = []
	for q in [0, 2, 3, 1]:
		GameSettings.set_preset(q, self)
		await _wait(0.4)
		_main.call("reset_map")
		await _wait(0.5)
		var total := int(_props.call("prop_count"))
		var detail := int(_props.call("detail_count"))
		if total != BASE_PROPS + DETAIL_BASE + DETAIL_STEP * q or detail != DETAIL_BASE + DETAIL_STEP * q:
			_fail("preset %d after reset props=%d detail=%d" % [q, total, detail])
		if int(_world.call("live_cell_count")) != EXPECTED_INITIAL:
			_fail("preset %d after reset live=%d" % [q, int(_world.call("live_cell_count"))])
		if get_nodes_in_group("reset_clear").size() > 0 or get_nodes_in_group("transient_fx").size() > 0:
			_fail("preset %d reset left transient nodes" % q)
		if _count_mat(GLASS_FRONT, 3, 7, VoxelMaterials.GLASS) < 40:
			_fail("preset %d reset lost the office glass" % q)
		if int(_props.call("fuel_total")) != 14:
			_fail("preset %d fuel total %d after reset" % [q, int(_props.call("fuel_total"))])
	# Node count over repeated resets at MEDIUM must be stable.
	await _reset()
	await _wait(0.4)
	counts.append(int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)))
	for i in 3:
		_main.call("reset_map")
		await _wait(0.5)
		counts.append(int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)))
	print("MD: reset node counts=%s props=%d" % [str(counts), int(_props.call("prop_count"))])
	if counts[counts.size() - 1] != counts[0]:
		_fail("reset leaked nodes: %s" % str(counts))
	_ok("reset after preset changes restores cells and props with no node leak (nodes=%d)" % counts[0])
