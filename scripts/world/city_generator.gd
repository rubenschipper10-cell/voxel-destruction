class_name CityGenerator
extends RefCounted

## Builds a four-block city out of voxels: ground, two new streets, twenty-two
## structures of different sizes and materials, and voxel props. Every cell it
## writes is destructible. The original block stays in the north-west corner;
## the other three blocks extend the city east and south.

const GROUND_TOP := 1 # last solid ground layer (cell y = 0 and 1)


static func build(w: VoxelWorld) -> void:
	_ground(w)
	# Brick apartment block, 3 storeys, door towards the road.
	_building(w, Rect2i(20, 36, 33, 41), 18, 6, VoxelMaterials.BRICK, VoxelMaterials.CONCRETE, 3, 5)
	# Concrete tower, 4 storeys, larger windows.
	_building(w, Rect2i(64, 88, 45, 33), 20, 5, VoxelMaterials.CONCRETE, VoxelMaterials.CONCRETE, 4, 6)
	# Wood and metal warehouse with a big loading door.
	_building(w, Rect2i(16, 88, 41, 33), 9, 9, VoxelMaterials.WOOD, VoxelMaterials.CONCRETE, 6, 7)
	# Two-floor wooden house.
	_building(w, Rect2i(58, 24, 22, 20), 8, 4, VoxelMaterials.WOOD, VoxelMaterials.CONCRETE, 4, 4)
	# Shop with a glass front on the street side.
	_building(w, Rect2i(88, 24, 24, 18), 8, 8, VoxelMaterials.CONCRETE, VoxelMaterials.CONCRETE, 4, 5)
	_shop_front(w, Rect2i(88, 24, 24, 18), 5)
	# Concrete office block, 4 floors.
	_building(w, Rect2i(80, 50, 30, 26), 18, 4, VoxelMaterials.CONCRETE, VoxelMaterials.CONCRETE, 4, 6)
	# Metal garage at the east edge.
	_building(w, Rect2i(112, 80, 14, 12), 6, 6, VoxelMaterials.METAL, VoxelMaterials.CONCRETE, 4, 4)
	# Brick kiosk / cafe on the pavement.
	_building(w, Rect2i(112, 50, 14, 22), 6, 6, VoxelMaterials.BRICK, VoxelMaterials.CONCRETE, 3, 4)
	_kiosk_window(w, Rect2i(112, 50, 14, 22))
	# The city grew east and south: three more blocks and twelve buildings.
	# North-east block.
	_building(w, Rect2i(150, 28, 32, 30), 16, 5, VoxelMaterials.BRICK, VoxelMaterials.CONCRETE, 4, 5)
	_building(w, Rect2i(196, 30, 40, 30), 12, 6, VoxelMaterials.CONCRETE, VoxelMaterials.CONCRETE, 5, 6)
	_building(w, Rect2i(150, 76, 26, 40), 9, 4, VoxelMaterials.WOOD, VoxelMaterials.CONCRETE, 4, 4)
	_building(w, Rect2i(190, 78, 46, 38), 20, 5, VoxelMaterials.CONCRETE, VoxelMaterials.CONCRETE, 6, 6, true)
	# South-west block.
	_building(w, Rect2i(24, 164, 34, 32), 14, 5, VoxelMaterials.CONCRETE, VoxelMaterials.CONCRETE, 4, 5)
	_building(w, Rect2i(72, 160, 28, 26), 8, 4, VoxelMaterials.WOOD, VoxelMaterials.CONCRETE, 4, 4)
	_building(w, Rect2i(20, 210, 40, 30), 10, 5, VoxelMaterials.BRICK, VoxelMaterials.CONCRETE, 4, 5)
	_building(w, Rect2i(76, 204, 36, 36), 18, 6, VoxelMaterials.CONCRETE, VoxelMaterials.CONCRETE, 5, 6)
	# South-east block.
	_building(w, Rect2i(150, 160, 30, 34), 16, 5, VoxelMaterials.BRICK, VoxelMaterials.CONCRETE, 4, 5)
	_building(w, Rect2i(196, 164, 40, 30), 20, 5, VoxelMaterials.CONCRETE, VoxelMaterials.CONCRETE, 6, 6)
	_building(w, Rect2i(152, 210, 36, 36), 9, 4, VoxelMaterials.WOOD, VoxelMaterials.CONCRETE, 4, 4)
	_building(w, Rect2i(202, 210, 40, 40), 12, 6, VoxelMaterials.METAL, VoxelMaterials.CONCRETE, 5, 5, true)
	# A low garden wall and an overpass over the side street.
	_low_wall(w, Rect2i(112, 42, 15, 2))
	_overpass(w)
	_roof_details(w)
	_props(w)
	_lights(w)


static func _ground(w: VoxelWorld) -> void:
	var max_x := VoxelWorld.WORLD_CELLS.x - 1
	var max_z := VoxelWorld.WORLD_CELLS.z - 1
	# Two solid layers everywhere so blasts can dig craters.
	w.fill_box(Vector3i(0, 0, 0), Vector3i(max_x, 0, max_z), VoxelMaterials.ASPHALT)
	w.fill_box(Vector3i(0, 1, 0), Vector3i(max_x, 1, max_z), VoxelMaterials.CONCRETE)
	# Main road along the north edge and a side street along the west edge.
	w.fill_box(Vector3i(0, 1, 0), Vector3i(max_x, 1, 19), VoxelMaterials.ASPHALT)
	w.fill_box(Vector3i(0, 1, 0), Vector3i(13, 1, max_z), VoxelMaterials.ASPHALT)
	# Two more streets divide the city into four blocks.
	w.fill_box(Vector3i(128, 1, 0), Vector3i(141, 1, max_z), VoxelMaterials.ASPHALT)
	w.fill_box(Vector3i(0, 1, 128), Vector3i(max_x, 1, 147), VoxelMaterials.ASPHALT)
	# Kerb lines, kept out of the junctions.
	w.fill_box(Vector3i(14, 1, 20), Vector3i(14, 1, 127), VoxelMaterials.CONCRETE)
	w.fill_box(Vector3i(14, 1, 148), Vector3i(14, 1, max_z), VoxelMaterials.CONCRETE)
	w.fill_box(Vector3i(127, 1, 20), Vector3i(127, 1, 127), VoxelMaterials.CONCRETE)
	w.fill_box(Vector3i(127, 1, 148), Vector3i(127, 1, max_z), VoxelMaterials.CONCRETE)
	w.fill_box(Vector3i(142, 1, 20), Vector3i(142, 1, 127), VoxelMaterials.CONCRETE)
	w.fill_box(Vector3i(142, 1, 148), Vector3i(142, 1, max_z), VoxelMaterials.CONCRETE)
	w.fill_box(Vector3i(14, 1, 20), Vector3i(127, 1, 20), VoxelMaterials.CONCRETE)
	w.fill_box(Vector3i(142, 1, 20), Vector3i(max_x, 1, 20), VoxelMaterials.CONCRETE)
	w.fill_box(Vector3i(14, 1, 127), Vector3i(127, 1, 127), VoxelMaterials.CONCRETE)
	w.fill_box(Vector3i(142, 1, 127), Vector3i(max_x, 1, 127), VoxelMaterials.CONCRETE)
	w.fill_box(Vector3i(14, 1, 148), Vector3i(127, 1, 148), VoxelMaterials.CONCRETE)
	w.fill_box(Vector3i(142, 1, 148), Vector3i(max_x, 1, 148), VoxelMaterials.CONCRETE)


## A concrete pillar from the ground to the roof, for the widest new floors.
static func _column(w: VoxelWorld, cx: int, cz: int, top: int) -> void:
	for y in range(GROUND_TOP + 1, top + 1):
		for dx in range(-1, 2):
			for dz in range(-1, 2):
				w.set_cell(cx + dx, y, cz + dz, VoxelMaterials.CONCRETE)


static func _building(w: VoxelWorld, rect: Rect2i, height: int, floor_h: int, wall_mat: int, floor_mat: int, door_w: int, door_h: int, with_column := false) -> void:
	var x0 := rect.position.x
	var x1 := rect.position.x + rect.size.x - 1
	var z0 := rect.position.y
	var z1 := rect.position.y + rect.size.y - 1
	var base := GROUND_TOP + 1 # first wall layer, flush with the pavement
	var top := base + height
	if with_column:
		_column(w, (x0 + x1) / 2, (z0 + z1) / 2, top)

	# Ground floor is flush with the pavement, so the player can walk in.
	w.fill_box(Vector3i(x0, GROUND_TOP, z0), Vector3i(x1, GROUND_TOP, z1), floor_mat)
	# Interior floors.
	var floor_y := GROUND_TOP + floor_h
	while floor_y < top:
		w.fill_box(Vector3i(x0, floor_y, z0), Vector3i(x1, floor_y, z1), floor_mat)
		floor_y += floor_h

	# Walls.
	for y in range(base, top):
		for x in range(x0, x1 + 1):
			w.set_cell(x, y, z0, wall_mat)
			w.set_cell(x, y, z1, wall_mat)
		for z in range(z0, z1 + 1):
			w.set_cell(x0, y, z, wall_mat)
			w.set_cell(x1, y, z, wall_mat)

	# Roof slab, inside the walls.
	w.fill_box(Vector3i(x0, top, z0), Vector3i(x1, top, z1), VoxelMaterials.CONCRETE)
	# Thin parapet on the roof.
	for x in range(x0, x1 + 1):
		w.set_cell(x, top + 1, z0, VoxelMaterials.CONCRETE)
		w.set_cell(x, top + 1, z1, VoxelMaterials.CONCRETE)
	for z in range(z0, z1 + 1):
		w.set_cell(x0, top + 1, z, VoxelMaterials.CONCRETE)
		w.set_cell(x1, top + 1, z, VoxelMaterials.CONCRETE)

	_windows(w, x0, x1, z0, z1, base, top, floor_h)

	# Door opening in the south wall (towards the road).
	var cx := (x0 + x1) / 2
	for y in range(base, mini(base + door_h, top)):
		for x in range(cx - door_w / 2, cx + door_w / 2 + 1):
			w.set_cell(x, y, z0, 0)


static func _windows(w: VoxelWorld, x0: int, x1: int, z0: int, z1: int, base: int, top: int, floor_h: int) -> void:
	var level := base
	while level + 3 < top:
		var y_a := level + 1
		var y_b := level + 2
		if y_b < top - 1:
			# Windows along the west and east walls.
			var z := z0 + 3
			while z + 1 < z1 - 1:
				w.set_cell(x0, y_a, z, VoxelMaterials.GLASS)
				w.set_cell(x0, y_b, z, VoxelMaterials.GLASS)
				w.set_cell(x0, y_a, z + 1, VoxelMaterials.GLASS)
				w.set_cell(x0, y_b, z + 1, VoxelMaterials.GLASS)
				w.set_cell(x1, y_a, z, VoxelMaterials.GLASS)
				w.set_cell(x1, y_b, z, VoxelMaterials.GLASS)
				w.set_cell(x1, y_a, z + 1, VoxelMaterials.GLASS)
				w.set_cell(x1, y_b, z + 1, VoxelMaterials.GLASS)
				z += 5
			# Windows along the north and south walls.
			var x := x0 + 3
			while x + 1 < x1 - 1:
				w.set_cell(x, y_a, z0, VoxelMaterials.GLASS)
				w.set_cell(x, y_b, z0, VoxelMaterials.GLASS)
				w.set_cell(x + 1, y_a, z0, VoxelMaterials.GLASS)
				w.set_cell(x + 1, y_b, z0, VoxelMaterials.GLASS)
				w.set_cell(x, y_a, z1, VoxelMaterials.GLASS)
				w.set_cell(x, y_b, z1, VoxelMaterials.GLASS)
				w.set_cell(x + 1, y_a, z1, VoxelMaterials.GLASS)
				w.set_cell(x + 1, y_b, z1, VoxelMaterials.GLASS)
				x += 5
		level += floor_h


## A wide shop window with metal frames on the street side, beside the door.
static func _shop_front(w: VoxelWorld, rect: Rect2i, height: int) -> void:
	var x0 := rect.position.x
	var x1 := rect.position.x + rect.size.x - 1
	var z0 := rect.position.y
	var base := GROUND_TOP + 1
	var cx := (x0 + x1) / 2
	for x in range(x0 + 2, x1 - 1):
		if absi(x - cx) <= 2:
			continue
		for y in range(base + 1, base + height):
			w.set_cell(x, y, z0, VoxelMaterials.GLASS)
	for x in range(x0 + 2, x1 - 1, 4):
		for y in range(base + 1, base + height + 1):
			w.set_cell(x, y, z0, VoxelMaterials.METAL)


static func _kiosk_window(w: VoxelWorld, rect: Rect2i) -> void:
	var x0 := rect.position.x
	var z0 := rect.position.y
	var base := GROUND_TOP + 1
	for x in range(x0 + 3, x0 + 10):
		for y in range(base + 1, base + 3):
			w.set_cell(x, y, z0, VoxelMaterials.GLASS)


static func _low_wall(w: VoxelWorld, rect: Rect2i) -> void:
	w.fill_box(
		Vector3i(rect.position.x, 2, rect.position.y),
		Vector3i(rect.position.x + rect.size.x - 1, 3, rect.position.y + rect.size.y - 1),
		VoxelMaterials.BRICK
	)


## Concrete overpass over the side street: a deck at 6 m on four legs.
static func _overpass(w: VoxelWorld) -> void:
	w.fill_box(Vector3i(0, 12, 50), Vector3i(14, 13, 66), VoxelMaterials.CONCRETE)
	for z in [50, 65]:
		w.fill_box(Vector3i(1, 2, z), Vector3i(2, 11, z + 1), VoxelMaterials.CONCRETE)
		w.fill_box(Vector3i(11, 2, z), Vector3i(12, 11, z + 1), VoxelMaterials.CONCRETE)
	for x in range(0, 15):
		w.set_cell(x, 14, 50, VoxelMaterials.METAL)
		w.set_cell(x, 14, 66, VoxelMaterials.METAL)


static func _roof_details(w: VoxelWorld) -> void:
	# Metal vents and a stair box on the roofs.
	w.fill_box(Vector3i(30, 21, 50), Vector3i(33, 23, 53), VoxelMaterials.METAL)
	w.fill_box(Vector3i(72, 23, 100), Vector3i(75, 23, 103), VoxelMaterials.METAL)
	w.fill_box(Vector3i(100, 23, 96), Vector3i(104, 23, 100), VoxelMaterials.METAL)
	w.fill_box(Vector3i(30, 12, 100), Vector3i(34, 12, 104), VoxelMaterials.METAL)
	# House chimney, shop sign frame and office stair box.
	w.fill_box(Vector3i(66, 11, 30), Vector3i(69, 12, 33), VoxelMaterials.METAL)
	w.fill_box(Vector3i(94, 11, 27), Vector3i(104, 11, 28), VoxelMaterials.METAL)
	w.fill_box(Vector3i(90, 21, 56), Vector3i(95, 22, 60), VoxelMaterials.METAL)


static func _props(w: VoxelWorld) -> void:
	# Wooden crates in front of the warehouse.
	_crate(w, 24, 80, 4)
	_crate(w, 28, 82, 3)
	_crate(w, 24, 84, 2)
	_crate(w, 40, 30, 3)
	# Gas barrels near the apartment block: they come loose and explode.
	_gas_barrel(w, 22, 32)
	_gas_barrel(w, 25, 31)
	_barrel(w, 24, 34)
	# Concrete blocks along the pavement.
	w.fill_box(Vector3i(52, 2, 22), Vector3i(56, 3, 24), VoxelMaterials.CONCRETE)
	w.fill_box(Vector3i(44, 2, 22), Vector3i(47, 2, 23), VoxelMaterials.CONCRETE)
	# The new blocks: crates near the corners and a few more gas barrels.
	_crate(w, 148, 24, 3)
	_crate(w, 146, 150, 3)
	_crate(w, 238, 150, 3)
	_gas_barrel(w, 156, 120)
	_gas_barrel(w, 60, 200)
	_gas_barrel(w, 244, 200)


static func _crate(w: VoxelWorld, x0: int, z0: int, size_cells: int) -> void:
	w.fill_box(Vector3i(x0, 2, z0), Vector3i(x0 + size_cells - 1, 1 + size_cells, z0 + size_cells - 1), VoxelMaterials.WOOD)


static func _barrel(w: VoxelWorld, cx: int, cz: int) -> void:
	for y in range(2, 6):
		for dx in range(-1, 2):
			for dz in range(-1, 2):
				if absi(dx) + absi(dz) > 1:
					continue
				w.set_cell(cx + dx, y, cz + dz, VoxelMaterials.METAL)


static func _gas_barrel(w: VoxelWorld, cx: int, cz: int) -> void:
	_barrel(w, cx, cz)
	var cells: Array[Vector3i] = []
	for y in range(2, 6):
		for dx in range(-1, 2):
			for dz in range(-1, 2):
				if absi(dx) + absi(dz) > 1:
					continue
				cells.append(Vector3i(cx + dx, y, cz + dz))
	w.register_gas_barrel(Vector3((cx + 0.5) * 0.5, 4.0 * 0.5, (cz + 0.5) * 0.5), cells)


static func _lights(w: VoxelWorld) -> void:
	var warm := Color(1.0, 0.83, 0.62)
	# Apartment block: one light per storey.
	for y in [4, 10, 16]:
		w.add_light(Vector3(36 * 0.5, (y + 0.5) * 0.5, 56 * 0.5), warm, 1.6, 8.0)
	# Tower.
	for y in [4, 9, 14, 19]:
		w.add_light(Vector3(86 * 0.5, (y + 0.5) * 0.5, 104 * 0.5), warm, 2.0, 10.0)
	# Warehouse.
	w.add_light(Vector3(30 * 0.5, 5.0, 104 * 0.5), Color(1.0, 0.88, 0.7), 2.4, 12.0)
	w.add_light(Vector3(44 * 0.5, 5.0, 104 * 0.5), Color(1.0, 0.88, 0.7), 2.4, 12.0)
	# House, shop, office and kiosk.
	w.add_light(Vector3(34.0, 3.2, 14.0), warm, 1.6, 8.0)
	w.add_light(Vector3(50.0, 3.2, 16.0), Color(1.0, 0.90, 0.75), 1.8, 9.0)
	w.add_light(Vector3(47.0, 4.0, 30.0), warm, 2.2, 12.0)
	w.add_light(Vector3(59.0, 4.0, 30.0), warm, 1.2, 8.0)
	# The new blocks.
	w.add_light(Vector3(160 * 0.5, 4.0, 40 * 0.5), warm, 1.8, 9.0)
	w.add_light(Vector3(212 * 0.5, 4.0, 44 * 0.5), warm, 2.0, 10.0)
	w.add_light(Vector3(168 * 0.5, 4.0, 90 * 0.5), warm, 1.6, 8.0)
	w.add_light(Vector3(40 * 0.5, 4.0, 178 * 0.5), warm, 1.8, 9.0)
	w.add_light(Vector3(88 * 0.5, 4.0, 220 * 0.5), warm, 2.0, 10.0)
	w.add_light(Vector3(170 * 0.5, 4.0, 178 * 0.5), warm, 1.8, 9.0)
	w.add_light(Vector3(220 * 0.5, 4.0, 230 * 0.5), warm, 2.0, 10.0)
