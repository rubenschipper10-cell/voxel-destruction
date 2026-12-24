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
	# Piece 34: two new detailed building types in the free SW frontage lot
	# and the street/map detail that goes with them.
	_framed_house_block(w)
	_framed_office(w)
	_map_detail(w)
	_street_polish(w)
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


## Piece 34: framed window opening on a wall plane x = const (wall runs along
## z). 4 wide, 3 tall: metal frame ring with a 2x2 glass centre.
static func _window_x(w: VoxelWorld, x: int, z0: int, y0: int) -> void:
	for dz in 4:
		for dy in 3:
			if dz == 0 or dz == 3 or dy == 2:
				w.set_cell(x, y0 + dy, z0 + dz, VoxelMaterials.METAL)
			else:
				w.set_cell(x, y0 + dy, z0 + dz, VoxelMaterials.GLASS)


## Framed window opening on a wall plane z = const (wall runs along x).
static func _window_z(w: VoxelWorld, z: int, x0: int, y0: int) -> void:
	for dx in 4:
		for dy in 3:
			if dx == 0 or dx == 3 or dy == 2:
				w.set_cell(x0 + dx, y0 + dy, z, VoxelMaterials.METAL)
			else:
				w.set_cell(x0 + dx, y0 + dy, z, VoxelMaterials.GLASS)


## Real door opening in a wall x = const: width x height air cells with a
## metal frame on both jambs and a metal lintel above.
static func _door_x(w: VoxelWorld, x: int, z0: int, y0: int, width := 2, height := 4) -> void:
	for dz in width:
		for dy in height:
			w.set_cell(x, y0 + dy, z0 + dz, 0)
	for dy in height:
		w.set_cell(x, y0 + dy, z0 - 1, VoxelMaterials.METAL)
		w.set_cell(x, y0 + dy, z0 + width, VoxelMaterials.METAL)
	for dz in range(-1, width + 1):
		w.set_cell(x, y0 + height, z0 + dz, VoxelMaterials.METAL)


## Balcony doorway: 2 wide, 4 tall air opening with metal jambs; the floor
## slab above is the lintel.
static func _balcony_door(w: VoxelWorld, x: int, z0: int, y0: int) -> void:
	for dz in 2:
		for dy in 4:
			w.set_cell(x, y0 + dy, z0 + dz, 0)
	for dy in 4:
		w.set_cell(x, y0 + dy, z0 - 1, VoxelMaterials.METAL)
		w.set_cell(x, y0 + dy, z0 + 2, VoxelMaterials.METAL)


## New building type B: a three-storey brick house block with a pitched
## concrete roof, framed windows and balconies, two staircases, interior
## partition walls, wood furniture and warm lights on every floor.
## Footprint cells x102..125, z154..193 (SW block east frontage).
static func _garden_house_block(w: VoxelWorld) -> void:
	var x0 := 102
	var x1 := 125
	var z0 := 154
	var z1 := 193
	var base := 2
	var top := 17 # roof slab at y=17, walls y=2..16
	# Brick outer walls.
	for y in range(base, top):
		for x in range(x0, x1 + 1):
			w.set_cell(x, y, z0, VoxelMaterials.BRICK)
			w.set_cell(x, y, z1, VoxelMaterials.BRICK)
		for z in range(z0, z1 + 1):
			w.set_cell(x0, y, z, VoxelMaterials.BRICK)
			w.set_cell(x1, y, z, VoxelMaterials.BRICK)
	# Concrete corner columns (2x2) and mid columns on the long walls.
	for c in [[x0, z0], [x1 - 1, z0], [x0, z1 - 1], [x1 - 1, z1 - 1]]:
		var cx: int = int(c[0])
		var cz: int = int(c[1])
		w.fill_box(Vector3i(cx, base, cz), Vector3i(cx + 1, top - 1, cz + 1), VoxelMaterials.CONCRETE)
	for z in [158, 159, 188, 189]:
		for y in range(base, top):
			w.set_cell(x0, y, z, VoxelMaterials.CONCRETE)
			w.set_cell(x1, y, z, VoxelMaterials.CONCRETE)
	# Floor slabs at y=7 (floor 2) and y=12 (floor 3), roof slab at y=17.
	w.fill_box(Vector3i(x0, 7, z0), Vector3i(x1, 7, z1), VoxelMaterials.CONCRETE)
	w.fill_box(Vector3i(x0, 12, z0), Vector3i(x1, 12, z1), VoxelMaterials.CONCRETE)
	w.fill_box(Vector3i(x0, top, z0), Vector3i(x1, top, z1), VoxelMaterials.CONCRETE)
	# Staircase 1 (ground -> floor 2): west side, steps z188 up to z184.
	for z in range(183, 189):
		for x in range(104, 107):
			w.set_cell(x, 7, z, 0)
	for i in 5:
		w.fill_box(Vector3i(104, 2, 188 - i), Vector3i(106, 2 + i, 188 - i), VoxelMaterials.CONCRETE)
	# Staircase 2 (floor 2 -> floor 3): east side, steps z158 up to z162.
	for z in range(158, 163):
		for x in range(121, 124):
			w.set_cell(x, 12, z, 0)
	for i in 5:
		w.fill_box(Vector3i(121, 8, 158 + i), Vector3i(123, 8 + i, 158 + i), VoxelMaterials.CONCRETE)
	# Front (east) door, back (west) door and balcony doors.
	_door_x(w, x1, 172, base, 2, 4)
	_door_x(w, x0, 176, base, 2, 4)
	for y0 in [8, 13]:
		for zb in [[164, 180]]:
			_balcony_door(w, x1, int(zb[0]), y0)
			_balcony_door(w, x1, int(zb[1]), y0)
	# Framed windows: east and west walls, north and south walls, 3 storeys.
	for y0 in [3, 8, 13]:
		for z in [162, 168, 178, 184]:
			if y0 > 3 and (z == 162 or z == 178):
				continue # balcony doors sit here on the upper floors
			_window_x(w, x0, z, y0)
			_window_x(w, x1, z, y0)
		for x in [106, 112, 118]:
			_window_z(w, z0, x, y0)
			_window_z(w, z1, x, y0)
	# Balconies on the street side: concrete slab, metal posts and rails.
	for lvl in [[7, 12]]:
		var sy: int = int(lvl[0])
		for zb in [[162, 169], [178, 185]]:
			var za: int = int(zb[0])
			var ze: int = int(zb[1])
			w.fill_box(Vector3i(x1 + 1, sy, za), Vector3i(x1 + 2, sy, ze), VoxelMaterials.CONCRETE)
			for z in range(za, ze + 1):
				w.set_cell(x1 + 2, sy + 3, z, VoxelMaterials.METAL)
			for z in [za, (za + ze) / 2, ze]:
				for dy in [1, 2]:
					w.set_cell(x1 + 2, sy + dy, z, VoxelMaterials.METAL)
			for dx in [1, 2]:
				for dy in [1, 2, 3]:
					w.set_cell(x1 + dx, sy + dy, za, VoxelMaterials.METAL)
					w.set_cell(x1 + dx, sy + dy, ze, VoxelMaterials.METAL)
	# Interior partition walls: ground floor along z=168, floor 2 at x=113,
	# floor 3 at x=113, each with a doorway and metal jambs.
	for y in range(base, 7):
		for x in range(x0 + 1, x1):
			if x >= 112 and x <= 113 and y <= 5:
				continue
			w.set_cell(x, y, 168, VoxelMaterials.BRICK)
	for y in range(base, 6):
		w.set_cell(111, y, 168, VoxelMaterials.METAL)
		w.set_cell(114, y, 168, VoxelMaterials.METAL)
	for y in range(8, 12):
		for z in range(z0 + 1, z1):
			if z >= 176 and z <= 177 and y <= 11:
				continue
			w.set_cell(113, y, z, VoxelMaterials.BRICK)
	for y in range(8, 12):
		w.set_cell(113, y, 175, VoxelMaterials.METAL)
		w.set_cell(113, y, 178, VoxelMaterials.METAL)
	for y in range(13, 17):
		for z in range(z0 + 1, z1):
			if z >= 170 and z <= 171:
				continue
			w.set_cell(113, y, z, VoxelMaterials.BRICK)
	for y in range(13, 17):
		w.set_cell(113, y, 169, VoxelMaterials.METAL)
		w.set_cell(113, y, 172, VoxelMaterials.METAL)
	# Interior wood furniture: shop counter and shelves downstairs, wardrobe
	# and bed frames upstairs (real wood cells that can burn).
	w.fill_box(Vector3i(117, 2, 176), Vector3i(119, 3, 183), VoxelMaterials.WOOD)
	w.fill_box(Vector3i(103, 2, 156), Vector3i(103, 5, 164), VoxelMaterials.WOOD)
	w.fill_box(Vector3i(104, 8, 160), Vector3i(105, 10, 161), VoxelMaterials.WOOD)
	w.fill_box(Vector3i(104, 8, 164), Vector3i(106, 8, 166), VoxelMaterials.WOOD)
	w.fill_box(Vector3i(116, 13, 186), Vector3i(118, 15, 188), VoxelMaterials.WOOD)
	# Pitched concrete roof: six stepped rows, 26 cells wide at the eaves down
	# to 6 cells at the ridge (y=18..23), with a metal chimney on the ridge.
	for k in 6:
		var xa := x0 - 1 + 2 * k
		var xb := x1 + 1 - 2 * k
		w.fill_box(Vector3i(xa, 18 + k, z0 - 1), Vector3i(xb, 18 + k, z1 + 1), VoxelMaterials.CONCRETE)
	w.fill_box(Vector3i(113, 24, 166), Vector3i(115, 26, 168), VoxelMaterials.METAL)


## New building type A: a two-storey concrete shop/office block with a wide
## framed glass front on the street side, an open door, interior partition
## walls, a staircase, wood counters and shelves, roof plant and a flat roof
## with a parapet. Footprint cells x112..125, z204..239 (SW frontage).
static func _glass_office(w: VoxelWorld) -> void:
	var x0 := 112
	var x1 := 125
	var z0 := 204
	var z1 := 239
	var base := 2
	var top := 14 # roof slab at y=14, walls y=2..13
	for y in range(base, top):
		for x in range(x0, x1 + 1):
			w.set_cell(x, y, z0, VoxelMaterials.CONCRETE)
			w.set_cell(x, y, z1, VoxelMaterials.CONCRETE)
		for z in range(z0, z1 + 1):
			w.set_cell(x0, y, z, VoxelMaterials.CONCRETE)
			w.set_cell(x1, y, z, VoxelMaterials.CONCRETE)
	# Floor 2 slab at y=8, flat roof slab at y=14, parapet at y=15.
	w.fill_box(Vector3i(x0, 8, z0), Vector3i(x1, 8, z1), VoxelMaterials.CONCRETE)
	w.fill_box(Vector3i(x0, top, z0), Vector3i(x1, top, z1), VoxelMaterials.CONCRETE)
	for x in range(x0, x1 + 1):
		w.set_cell(x, top + 1, z0, VoxelMaterials.CONCRETE)
		w.set_cell(x, top + 1, z1, VoxelMaterials.CONCRETE)
	for z in range(z0, z1 + 1):
		w.set_cell(x0, top + 1, z, VoxelMaterials.CONCRETE)
		w.set_cell(x1, top + 1, z, VoxelMaterials.CONCRETE)
	# Staircase (ground -> floor 2) in the west bay: steps z214..z219.
	for z in range(214, 221):
		for x in range(113, 116):
			w.set_cell(x, 8, z, 0)
	for i in 6:
		w.fill_box(Vector3i(113, 2, 214 + i), Vector3i(115, 2 + i, 214 + i), VoxelMaterials.CONCRETE)
	# Wide glass front on the east wall, z208..236, y=3..6 with metal mullions,
	# metal door frame and a metal fascia beam at y=7.
	var door_z := 220
	for z in range(208, 237):
		if z >= door_z and z <= door_z + 2:
			for y in range(2, 6):
				w.set_cell(x1, y, z, 0)
			continue
		for y in range(3, 7):
			if (z - 208) % 4 == 0 or z == 236:
				w.set_cell(x1, y, z, VoxelMaterials.METAL)
			else:
				w.set_cell(x1, y, z, VoxelMaterials.GLASS)
	for y in range(2, 6):
		w.set_cell(x1, y, door_z - 1, VoxelMaterials.METAL)
		w.set_cell(x1, y, door_z + 3, VoxelMaterials.METAL)
	for z in range(door_z - 1, door_z + 4):
		w.set_cell(x1, 6, z, VoxelMaterials.METAL)
	for z in range(208, 237):
		w.set_cell(x1, 7, z, VoxelMaterials.METAL)
	# Back door on the west wall.
	_door_x(w, x0, 226, base, 2, 4)
	# Framed windows: street-side upper floor, back wall and both ends.
	for z in [210, 218, 226, 232]:
		_window_x(w, x1, z, 9)
		_window_x(w, x0, z, 3)
		_window_x(w, x0, z, 9)
	for x in [115, 119]:
		_window_z(w, z0, x, 3)
		_window_z(w, z0, x, 9)
		_window_z(w, z1, x, 3)
		_window_z(w, z1, x, 9)
	# Interior ground partition wall at x=118 with a doorway and metal jambs.
	for y in range(base, 8):
		for z in range(z0 + 2, z1 - 1):
			if z >= 226 and z <= 228 and y <= 5:
				continue
			w.set_cell(118, y, z, VoxelMaterials.BRICK)
	for y in range(base, 6):
		w.set_cell(118, y, 225, VoxelMaterials.METAL)
		w.set_cell(118, y, 229, VoxelMaterials.METAL)
	# Upper floor partition wall at x=118, doorway z222..224.
	for y in range(9, 14):
		for z in range(z0 + 2, z1 - 1):
			if z >= 222 and z <= 224 and y <= 12:
				continue
			w.set_cell(118, y, z, VoxelMaterials.BRICK)
	for y in range(9, 13):
		w.set_cell(118, y, 221, VoxelMaterials.METAL)
		w.set_cell(118, y, 225, VoxelMaterials.METAL)
	# Interior wood fittings: retail counter, stock shelves, upper desks.
	w.fill_box(Vector3i(121, 2, 212), Vector3i(123, 3, 218), VoxelMaterials.WOOD)
	w.fill_box(Vector3i(113, 2, 230), Vector3i(114, 4, 236), VoxelMaterials.WOOD)
	w.fill_box(Vector3i(113, 2, 206), Vector3i(114, 4, 210), VoxelMaterials.WOOD)
	w.fill_box(Vector3i(120, 9, 210), Vector3i(122, 9, 212), VoxelMaterials.WOOD)
	w.fill_box(Vector3i(123, 9, 231), Vector3i(124, 11, 233), VoxelMaterials.WOOD)
	# Roof plant: stair box, two AC units, a vent stack.
	w.fill_box(Vector3i(113, 15, 214), Vector3i(115, 16, 218), VoxelMaterials.METAL)
	w.fill_box(Vector3i(118, 15, 208), Vector3i(120, 16, 210), VoxelMaterials.METAL)
	w.fill_box(Vector3i(121, 15, 230), Vector3i(123, 16, 232), VoxelMaterials.METAL)
	w.fill_box(Vector3i(123, 15, 236), Vector3i(123, 16, 237), VoxelMaterials.METAL)


## Piece 34: street and map detail made of real cells: road markings and zebra
## crossings (concrete cells set into the road top layer), wall pipelines,
## utility poles with a cable run, three bus stops with metal frames and glass
## panels, concrete road barriers, and extra roof AC and vent boxes.
static func _map_detail(w: VoxelWorld) -> void:
	_road_markings(w)
	_pipes(w)
	_utility_poles(w)
	_bus_stops(w)
	_road_barriers(w)
	_roof_ac(w)


static func _road_markings(w: VoxelWorld) -> void:
	var y := 1
	# Centre dashes on the main road (z=10) and the side street (x=7).
	for x in range(24, 120, 6):
		for dx in 2:
			w.set_cell(x + dx, y, 10, VoxelMaterials.CONCRETE)
	for x in range(148, 248, 6):
		for dx in 2:
			w.set_cell(x + dx, y, 10, VoxelMaterials.CONCRETE)
	for z in range(24, 120, 6):
		for dz in 2:
			w.set_cell(7, y, z + dz, VoxelMaterials.CONCRETE)
	for z in range(152, 246, 6):
		for dz in 2:
			w.set_cell(7, y, z + dz, VoxelMaterials.CONCRETE)
	# Cross street x=135 (road x128..141) and cross street z=137.
	for z in range(24, 120, 6):
		for dz in 2:
			w.set_cell(135, y, z + dz, VoxelMaterials.CONCRETE)
	for z in range(152, 246, 6):
		for dz in 2:
			w.set_cell(135, y, z + dz, VoxelMaterials.CONCRETE)
	for x in range(20, 120, 6):
		for dx in 2:
			w.set_cell(x + dx, y, 137, VoxelMaterials.CONCRETE)
	for x in range(148, 248, 6):
		for dx in 2:
			w.set_cell(x + dx, y, 137, VoxelMaterials.CONCRETE)
	# Zebra crossings: white concrete bars across each road.
	for x in [58, 60, 62, 64, 66]:
		for z in range(4, 18):
			w.set_cell(x, y, z, VoxelMaterials.CONCRETE)
	for x in [176, 178, 180, 182, 184]:
		for z in range(4, 18):
			w.set_cell(x, y, z, VoxelMaterials.CONCRETE)
	for z in [38, 40, 42, 44]:
		for x in range(1, 13):
			w.set_cell(x, y, z, VoxelMaterials.CONCRETE)
	for z in [160, 162, 164, 166]:
		for x in range(1, 13):
			w.set_cell(x, y, z, VoxelMaterials.CONCRETE)
	for z in [78, 80, 82, 84]:
		for x in range(129, 141):
			w.set_cell(x, y, z, VoxelMaterials.CONCRETE)
	for x in [188, 190, 192, 194]:
		for z in range(129, 147):
			w.set_cell(x, y, z, VoxelMaterials.CONCRETE)


static func _pipes(w: VoxelWorld) -> void:
	# Apartment east wall.
	for z in range(40, 71):
		w.set_cell(53, 3, z, VoxelMaterials.METAL)
	for y in range(2, 10):
		w.set_cell(53, y, 40, VoxelMaterials.METAL)
	# Warehouse south wall.
	for x in range(20, 31):
		w.set_cell(x, 3, 87, VoxelMaterials.METAL)
	for y in range(2, 9):
		w.set_cell(20, y, 87, VoxelMaterials.METAL)
	for x in range(50, 57):
		w.set_cell(x, 4, 87, VoxelMaterials.METAL)
	for y in range(2, 9):
		w.set_cell(56, y, 87, VoxelMaterials.METAL)
	# New house west wall and new office west wall.
	for z in range(160, 191):
		w.set_cell(101, 3, z, VoxelMaterials.METAL)
	for y in range(2, 11):
		w.set_cell(101, y, 160, VoxelMaterials.METAL)
	for z in range(208, 236):
		w.set_cell(111, 3, z, VoxelMaterials.METAL)
	for y in range(2, 11):
		w.set_cell(111, y, 208, VoxelMaterials.METAL)


static func _utility_poles(w: VoxelWorld) -> void:
	for x in [20, 32, 44, 56, 68, 80, 92]:
		for y in range(2, 14):
			w.set_cell(x, y, 157, VoxelMaterials.WOOD)
		for dx in range(-2, 3):
			w.set_cell(x + dx, 12, 157, VoxelMaterials.WOOD)
		for dx in [-2, 2]:
			w.set_cell(x + dx, 13, 157, VoxelMaterials.METAL)
	for x in range(20, 93):
		w.set_cell(x, 12, 157, VoxelMaterials.WOOD)


## A bus stop shelter made of real cells: four metal posts, a flat metal roof
## slab, a framed glass back wall and glass side panels.
static func _bus_stop(w: VoxelWorld, x0: int, z0: int, depth: int) -> void:
	var x1 := x0 + 7
	var z1 := z0 + depth - 1
	for x in [x0, x1]:
		for z in [z0, z1]:
			for y in range(2, 7):
				w.set_cell(x, y, z, VoxelMaterials.METAL)
	w.fill_box(Vector3i(x0 - 1, 7, z0 - 1), Vector3i(x1 + 1, 7, z1 + 1), VoxelMaterials.METAL)
	for x in range(x0 + 1, x1):
		for y in range(3, 6):
			if y == 3 or y == 5 or x == x0 + 1 or x == x1 - 1:
				w.set_cell(x, y, z1, VoxelMaterials.METAL)
			else:
				w.set_cell(x, y, z1, VoxelMaterials.GLASS)
	if depth > 2:
		for x in [x0, x1]:
			for z in range(z0 + 1, z1):
				w.set_cell(x, 4, z, VoxelMaterials.GLASS)
				w.set_cell(x, 5, z, VoxelMaterials.GLASS)


static func _bus_stops(w: VoxelWorld) -> void:
	_bus_stop(w, 104, 150, 2)
	_bus_stop(w, 158, 154, 2)
	_bus_stop(w, 84, 20, 3)


static func _road_barriers(w: VoxelWorld) -> void:
	w.fill_box(Vector3i(30, 2, 139), Vector3i(37, 3, 140), VoxelMaterials.CONCRETE)
	w.fill_box(Vector3i(180, 2, 139), Vector3i(187, 3, 140), VoxelMaterials.CONCRETE)


static func _roof_ac(w: VoxelWorld) -> void:
	# Apartment roof AC boxes and a vent stack.
	w.fill_box(Vector3i(40, 21, 60), Vector3i(43, 22, 61), VoxelMaterials.METAL)
	w.fill_box(Vector3i(44, 21, 62), Vector3i(46, 22, 63), VoxelMaterials.METAL)
	w.fill_box(Vector3i(48, 21, 70), Vector3i(48, 23, 70), VoxelMaterials.METAL)
	# Tower roof units.
	w.fill_box(Vector3i(80, 23, 112), Vector3i(83, 24, 114), VoxelMaterials.METAL)
	w.fill_box(Vector3i(92, 23, 94), Vector3i(94, 24, 96), VoxelMaterials.METAL)
	w.fill_box(Vector3i(100, 23, 90), Vector3i(100, 25, 90), VoxelMaterials.METAL)
	# Shop and old office roof units.
	w.fill_box(Vector3i(106, 11, 34), Vector3i(108, 12, 36), VoxelMaterials.METAL)
	w.fill_box(Vector3i(84, 21, 68), Vector3i(86, 22, 70), VoxelMaterials.METAL)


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
	# Piece 34: new house block (three storeys) and glass office (two floors).
	for y in [2.2, 5.2, 7.8]:
		w.add_light(Vector3(55.5, y, 86.5), warm, 1.8, 9.0)
	for y in [2.2, 5.4]:
		w.add_light(Vector3(59.5, y, 111.0), Color(1.0, 0.90, 0.74), 1.9, 10.0)


## Piece 38: framed house block. The three-storey brick shell and its interior
## walls are infill: concrete floors, balconies and the pitched roof bear on
## one concrete core column, so cutting the core base takes the whole house
## down. Wooden stairs rails, door frames, skirting and floor runners link the
## rooms and floors for fire, and the rooms get wood furniture, a clock and a
## lamp fixture.
static func _framed_house_block(w: VoxelWorld) -> void:
	var x0 := 102
	var x1 := 125
	var z0 := 154
	var z1 := 193
	var base := 2
	var top := 17
	# Brick outer walls (infill, no concrete corner columns).
	for y in range(base, top):
		for x in range(x0, x1 + 1):
			w.set_cell(x, y, z0, VoxelMaterials.BRICK)
			w.set_cell(x, y, z1, VoxelMaterials.BRICK)
		for z in range(z0, z1 + 1):
			w.set_cell(x0, y, z, VoxelMaterials.BRICK)
			w.set_cell(x1, y, z, VoxelMaterials.BRICK)
	# Concrete floor slabs at y=7 (floor 2), y=12 (floor 3), roof at y=17.
	w.fill_box(Vector3i(x0, 7, z0), Vector3i(x1, 7, z1), VoxelMaterials.CONCRETE)
	w.fill_box(Vector3i(x0, 12, z0), Vector3i(x1, 12, z1), VoxelMaterials.CONCRETE)
	w.fill_box(Vector3i(x0, top, z0), Vector3i(x1, top, z1), VoxelMaterials.CONCRETE)
	# Load-bearing concrete core column, ground to roof.
	w.fill_box(Vector3i(113, base, 173), Vector3i(114, top, 174), VoxelMaterials.CONCRETE)
	# Staircase 1 (ground -> floor 2): west side, steps z188 up to z184.
	for z in range(183, 189):
		for x in range(104, 107):
			w.set_cell(x, 7, z, 0)
	for i in 5:
		w.fill_box(Vector3i(104, 2, 188 - i), Vector3i(106, 2 + i, 188 - i), VoxelMaterials.CONCRETE)
	# Staircase 2 (floor 2 -> floor 3): east side, steps z158 up to z162.
	for z in range(158, 163):
		for x in range(121, 124):
			w.set_cell(x, 12, z, 0)
	for i in 5:
		w.fill_box(Vector3i(121, 8, 158 + i), Vector3i(123, 8 + i, 158 + i), VoxelMaterials.CONCRETE)
	# Doors and wood door frames: front, back, balcony and interior doors.
	_door_x(w, x1, 172, base, 2, 4)
	_door_x(w, x0, 176, base, 2, 4)
	_door_frame_wood_x(w, x1, 171, base, 2, 4)
	_door_frame_wood_x(w, x0, 175, base, 2, 4)
	for y0 in [8, 13]:
		for zb in [[164, 180]]:
			_balcony_door(w, x1, int(zb[0]), y0)
			_balcony_door(w, x1, int(zb[1]), y0)
	for y0 in [3, 8, 13]:
		for z in [162, 168, 178, 184]:
			if y0 > 3 and (z == 162 or z == 178):
				continue
			_window_x(w, x0, z, y0)
			_window_x(w, x1, z, y0)
		for x in [106, 112, 118]:
			_window_z(w, z0, x, y0)
			_window_z(w, z1, x, y0)
	# Balconies on the street side.
	for lvl in [[7, 12]]:
		var sy: int = int(lvl[0])
		for zb in [[162, 169], [178, 185]]:
			var za: int = int(zb[0])
			var ze: int = int(zb[1])
			w.fill_box(Vector3i(x1 + 1, sy, za), Vector3i(x1 + 2, sy, ze), VoxelMaterials.CONCRETE)
			for z in range(za, ze + 1):
				w.set_cell(x1 + 2, sy + 3, z, VoxelMaterials.METAL)
			for z in [za, (za + ze) / 2, ze]:
				for dy in [1, 2]:
					w.set_cell(x1 + 2, sy + dy, z, VoxelMaterials.METAL)
			for dx in [1, 2]:
				for dy in [1, 2, 3]:
					w.set_cell(x1 + dx, sy + dy, za, VoxelMaterials.METAL)
					w.set_cell(x1 + dx, sy + dy, ze, VoxelMaterials.METAL)
	# Interior brick partitions with wood door frames and wood skirting.
	for y in range(base, 7):
		for x in range(x0 + 1, x1):
			if x >= 112 and x <= 113 and y <= 5:
				continue
			w.set_cell(x, y, 168, VoxelMaterials.BRICK)
	w.set_cell(110, 2, 168, VoxelMaterials.WOOD)
	w.set_cell(115, 2, 168, VoxelMaterials.WOOD)
	for y in range(base, 7):
		w.set_cell(111, y, 168, VoxelMaterials.WOOD)
		w.set_cell(114, y, 168, VoxelMaterials.WOOD)
	for x in range(111, 115):
		w.set_cell(x, 6, 168, VoxelMaterials.WOOD)
	for y in range(8, 12):
		for z in range(z0 + 1, z1):
			if z >= 176 and z <= 177 and y <= 11:
				continue
			w.set_cell(113, y, z, VoxelMaterials.BRICK)
	for y in range(8, 13):
		w.set_cell(113, y, 175, VoxelMaterials.WOOD)
		w.set_cell(113, y, 178, VoxelMaterials.WOOD)
	for z in range(175, 179):
		w.set_cell(113, 12, z, VoxelMaterials.WOOD)
	for y in range(13, 17):
		for z in range(z0 + 1, z1):
			if z >= 170 and z <= 171:
				continue
			w.set_cell(113, y, z, VoxelMaterials.BRICK)
	for y in range(13, 18):
		w.set_cell(113, y, 169, VoxelMaterials.WOOD)
		w.set_cell(113, y, 172, VoxelMaterials.WOOD)
	for z in range(169, 173):
		w.set_cell(113, 17, z, VoxelMaterials.WOOD)
	# Wooden stair handrails: a continuous wood path from ground to floor 3.
	for i in 5:
		w.set_cell(107, 2 + i, 188 - i, VoxelMaterials.WOOD)
		w.set_cell(107, 3 + i, 188 - i, VoxelMaterials.WOOD)
		w.set_cell(120, 8 + i, 158 + i, VoxelMaterials.WOOD)
		w.set_cell(120, 9 + i, 158 + i, VoxelMaterials.WOOD)
	# Ground floor wood runner under a carpet strip, room to room.
	for x in range(104, 113):
		w.set_cell(x, 1, 188, VoxelMaterials.WOOD)
	for z in range(168, 189):
		w.set_cell(112, 1, z, VoxelMaterials.WOOD)
	for x in range(112, 125):
		w.set_cell(x, 1, 172, VoxelMaterials.WOOD)
	for x in range(117, 120):
		for z in range(172, 177):
			w.set_cell(x, 1, z, VoxelMaterials.WOOD)
	# Floor 2 wood runners: stair landing, doorway, both rooms, stair 2.
	for x in range(107, 114):
		w.set_cell(x, 7, 183, VoxelMaterials.WOOD)
	for z in range(176, 184):
		w.set_cell(113, 7, z, VoxelMaterials.WOOD)
	for x in range(112, 115):
		w.set_cell(x, 7, 176, VoxelMaterials.WOOD)
	for x in range(114, 120):
		w.set_cell(x, 7, 176, VoxelMaterials.WOOD)
	for z in range(162, 177):
		w.set_cell(119, 7, z, VoxelMaterials.WOOD)
	for x in range(114, 121):
		w.set_cell(x, 7, 162, VoxelMaterials.WOOD)
	# Floor 3 wood runners: stair 2 across the doorway to the east bedroom.
	for x in range(114, 121):
		w.set_cell(x, 12, 162, VoxelMaterials.WOOD)
	for z in range(162, 171):
		w.set_cell(114, 12, z, VoxelMaterials.WOOD)
	for x in range(112, 115):
		w.set_cell(x, 12, 170, VoxelMaterials.WOOD)
	for x in range(114, 118):
		w.set_cell(x, 12, 170, VoxelMaterials.WOOD)
	for z in range(170, 189):
		w.set_cell(117, 12, z, VoxelMaterials.WOOD)
	for z in range(162, 171):
		w.set_cell(112, 12, z, VoxelMaterials.WOOD)
	# Interior furniture: counter, shelves, tables, chairs, bed, wardrobe,
	# desk, clock and lamp.
	w.fill_box(Vector3i(117, 2, 176), Vector3i(119, 3, 183), VoxelMaterials.WOOD)
	w.fill_box(Vector3i(103, 2, 156), Vector3i(103, 5, 164), VoxelMaterials.WOOD)
	w.fill_box(Vector3i(104, 8, 160), Vector3i(105, 10, 161), VoxelMaterials.WOOD)
	w.fill_box(Vector3i(104, 8, 164), Vector3i(106, 8, 166), VoxelMaterials.WOOD)
	w.fill_box(Vector3i(116, 13, 186), Vector3i(118, 15, 188), VoxelMaterials.WOOD)
	# Ground floor.
	w.fill_box(Vector3i(108, 2, 158), Vector3i(110, 2, 160), VoxelMaterials.WOOD)
	w.set_cell(109, 3, 159, VoxelMaterials.WOOD)
	w.set_cell(107, 2, 159, VoxelMaterials.WOOD)
	w.set_cell(111, 2, 159, VoxelMaterials.WOOD)
	w.fill_box(Vector3i(122, 2, 156), Vector3i(124, 4, 158), VoxelMaterials.WOOD)
	w.set_cell(110, 5, 167, VoxelMaterials.METAL)
	w.set_cell(111, 5, 167, VoxelMaterials.GLASS)
	w.set_cell(118, 6, 186, VoxelMaterials.METAL)
	w.set_cell(118, 5, 186, VoxelMaterials.GLASS)
	# Floor 2: table with two chairs, shelf, bed head, clock, ceiling lamp.
	w.fill_box(Vector3i(119, 9, 165), Vector3i(121, 9, 167), VoxelMaterials.WOOD)
	w.set_cell(119, 8, 165, VoxelMaterials.WOOD)
	w.set_cell(121, 8, 167, VoxelMaterials.WOOD)
	w.set_cell(118, 8, 166, VoxelMaterials.WOOD)
	w.set_cell(122, 8, 166, VoxelMaterials.WOOD)
	w.fill_box(Vector3i(122, 8, 156), Vector3i(124, 10, 158), VoxelMaterials.WOOD)
	w.set_cell(105, 9, 160, VoxelMaterials.WOOD)
	w.set_cell(112, 10, 182, VoxelMaterials.METAL)
	w.set_cell(112, 10, 183, VoxelMaterials.GLASS)
	w.set_cell(122, 6, 172, VoxelMaterials.METAL)
	w.set_cell(122, 5, 172, VoxelMaterials.GLASS)
	# Floor 3: bed, desk with chair, shelf, clock and ceiling lamp.
	w.fill_box(Vector3i(103, 13, 160), Vector3i(105, 13, 163), VoxelMaterials.WOOD)
	w.fill_box(Vector3i(103, 14, 160), Vector3i(105, 14, 160), VoxelMaterials.WOOD)
	w.fill_box(Vector3i(119, 14, 178), Vector3i(121, 14, 180), VoxelMaterials.WOOD)
	w.set_cell(119, 13, 178, VoxelMaterials.WOOD)
	w.set_cell(121, 13, 180, VoxelMaterials.WOOD)
	w.set_cell(118, 13, 179, VoxelMaterials.WOOD)
	w.fill_box(Vector3i(122, 13, 156), Vector3i(124, 15, 158), VoxelMaterials.WOOD)
	w.set_cell(112, 14, 180, VoxelMaterials.METAL)
	w.set_cell(112, 14, 181, VoxelMaterials.GLASS)
	w.set_cell(118, 11, 172, VoxelMaterials.METAL)
	w.set_cell(118, 10, 172, VoxelMaterials.GLASS)
	# Pitched concrete roof and chimney.
	for k in 6:
		var xa := x0 - 1 + 2 * k
		var xb := x1 + 1 - 2 * k
		w.fill_box(Vector3i(xa, 18 + k, z0 - 1), Vector3i(xb, 18 + k, z1 + 1), VoxelMaterials.CONCRETE)
	w.fill_box(Vector3i(113, 24, 166), Vector3i(115, 26, 168), VoxelMaterials.METAL)
	var core_cells: Array = []
	for cy in range(base, 7):
		for cx in range(113, 115):
			for cz in range(173, 175):
				core_cells.append(Vector3i(cx, cy, cz))
	# The zone reaches one cell out so the pitched roof eaves are included.
	w.register_framed_zone(x0 - 1, base, z0 - 1, x1 + 1, 27, z1 + 1, core_cells)


## Wood frame over an existing door opening on a wall x = const.
static func _door_frame_wood_x(w: VoxelWorld, x: int, z0: int, y0: int, width := 2, height := 4) -> void:
	for dy in range(height + 1):
		w.set_cell(x, y0 + dy, z0, VoxelMaterials.WOOD)
		w.set_cell(x, y0 + dy, z0 + width + 1, VoxelMaterials.WOOD)
	for dz in range(width + 2):
		w.set_cell(x, y0 + height, z0 + dz, VoxelMaterials.WOOD)


## Piece 38: framed two-storey brick and glass office/shop. Brick/glass infill
## walls over concrete slabs and roof on one concrete core column; wooden
## stair rail, door frames and wood floor runners link the shop, stock room
## and upper floor for fire. Furniture, a clock and a lamp fixture fill rooms.
static func _framed_office(w: VoxelWorld) -> void:
	var x0 := 112
	var x1 := 125
	var z0 := 204
	var z1 := 239
	var base := 2
	var top := 14
	for y in range(base, top):
		for x in range(x0, x1 + 1):
			w.set_cell(x, y, z0, VoxelMaterials.BRICK)
			w.set_cell(x, y, z1, VoxelMaterials.BRICK)
		for z in range(z0, z1 + 1):
			w.set_cell(x0, y, z, VoxelMaterials.BRICK)
			w.set_cell(x1, y, z, VoxelMaterials.BRICK)
	w.fill_box(Vector3i(x0, 8, z0), Vector3i(x1, 8, z1), VoxelMaterials.CONCRETE)
	w.fill_box(Vector3i(x0, top, z0), Vector3i(x1, top, z1), VoxelMaterials.CONCRETE)
	for x in range(x0, x1 + 1):
		w.set_cell(x, top + 1, z0, VoxelMaterials.CONCRETE)
		w.set_cell(x, top + 1, z1, VoxelMaterials.CONCRETE)
	for z in range(z0, z1 + 1):
		w.set_cell(x0, top + 1, z, VoxelMaterials.CONCRETE)
		w.set_cell(x1, top + 1, z, VoxelMaterials.CONCRETE)
	# Load-bearing concrete core column, ground to roof.
	w.fill_box(Vector3i(118, base, 220), Vector3i(119, top, 222), VoxelMaterials.CONCRETE)
	# Staircase (ground -> floor 2): steps z214..z219.
	for z in range(214, 221):
		for x in range(113, 116):
			w.set_cell(x, 8, z, 0)
	for i in 6:
		w.fill_box(Vector3i(113, 2, 214 + i), Vector3i(115, 2 + i, 214 + i), VoxelMaterials.CONCRETE)
	# Wide glass front on the east wall.
	var door_z := 220
	for z in range(208, 237):
		if z >= door_z and z <= door_z + 2:
			for y in range(2, 6):
				w.set_cell(x1, y, z, 0)
			continue
		for y in range(3, 7):
			if (z - 208) % 4 == 0 or z == 236:
				w.set_cell(x1, y, z, VoxelMaterials.METAL)
			else:
				w.set_cell(x1, y, z, VoxelMaterials.GLASS)
	for y in range(2, 6):
		w.set_cell(x1, y, door_z - 1, VoxelMaterials.METAL)
		w.set_cell(x1, y, door_z + 3, VoxelMaterials.METAL)
	for z in range(door_z - 1, door_z + 4):
		w.set_cell(x1, 6, z, VoxelMaterials.METAL)
	for z in range(208, 237):
		w.set_cell(x1, 7, z, VoxelMaterials.METAL)
	_door_x(w, x0, 226, base, 2, 4)
	for z in [210, 218, 226, 232]:
		_window_x(w, x1, z, 9)
		_window_x(w, x0, z, 3)
		_window_x(w, x0, z, 9)
	for x in [115, 119]:
		_window_z(w, z0, x, 3)
		_window_z(w, z0, x, 9)
		_window_z(w, z1, x, 3)
		_window_z(w, z1, x, 9)
	# Interior brick partition walls with wood door frames.
	for y in range(base, 8):
		for z in range(z0 + 2, z1 - 1):
			if z >= 226 and z <= 228 and y <= 5:
				continue
			w.set_cell(118, y, z, VoxelMaterials.BRICK)
	for y in range(base, 7):
		w.set_cell(118, y, 225, VoxelMaterials.WOOD)
		w.set_cell(118, y, 229, VoxelMaterials.WOOD)
	for z in range(225, 230):
		w.set_cell(118, 6, z, VoxelMaterials.WOOD)
	for y in range(9, 14):
		for z in range(z0 + 2, z1 - 1):
			if z >= 222 and z <= 224 and y <= 12:
				continue
			w.set_cell(118, y, z, VoxelMaterials.BRICK)
	for y in range(9, 14):
		w.set_cell(118, y, 221, VoxelMaterials.WOOD)
		w.set_cell(118, y, 225, VoxelMaterials.WOOD)
	for z in range(221, 226):
		w.set_cell(118, 13, z, VoxelMaterials.WOOD)
	# Wooden stair handrail, ground to floor 2.
	for i in 6:
		w.set_cell(116, 2 + i, 214 + i, VoxelMaterials.WOOD)
		w.set_cell(116, 3 + i, 214 + i, VoxelMaterials.WOOD)
	# Ground floor wood runners under a carpet strip.
	for x in range(118, 126):
		w.set_cell(x, 1, 221, VoxelMaterials.WOOD)
	for z in range(221, 229):
		w.set_cell(118, 1, z, VoxelMaterials.WOOD)
	for z in range(214, 222):
		w.set_cell(116, 1, z, VoxelMaterials.WOOD)
	for x in range(113, 117):
		w.set_cell(x, 1, 214, VoxelMaterials.WOOD)
	for z in range(218, 222):
		w.set_cell(120, 1, z, VoxelMaterials.WOOD)
		w.set_cell(121, 1, z, VoxelMaterials.WOOD)
	for x in range(121, 124):
		w.set_cell(x, 1, 218, VoxelMaterials.WOOD)
	# Floor 2 wood runners: stair landing, doorway, both rooms and the desk.
	for z in range(220, 225):
		w.set_cell(116, 8, z, VoxelMaterials.WOOD)
	for z in range(222, 225):
		for x in range(117, 120):
			w.set_cell(x, 8, z, VoxelMaterials.WOOD)
	for z in range(212, 225):
		w.set_cell(122, 8, z, VoxelMaterials.WOOD)
	for x in range(113, 117):
		w.set_cell(x, 8, 223, VoxelMaterials.WOOD)
	# Interior wood fittings and detail.
	w.fill_box(Vector3i(121, 2, 212), Vector3i(123, 3, 218), VoxelMaterials.WOOD)
	w.fill_box(Vector3i(113, 2, 230), Vector3i(114, 4, 236), VoxelMaterials.WOOD)
	w.fill_box(Vector3i(113, 2, 206), Vector3i(114, 4, 210), VoxelMaterials.WOOD)
	w.fill_box(Vector3i(115, 3, 222), Vector3i(117, 3, 224), VoxelMaterials.WOOD)
	w.set_cell(115, 2, 222, VoxelMaterials.WOOD)
	w.set_cell(117, 2, 224, VoxelMaterials.WOOD)
	w.set_cell(114, 2, 223, VoxelMaterials.WOOD)
	w.set_cell(117, 5, 234, VoxelMaterials.METAL)
	w.set_cell(117, 5, 235, VoxelMaterials.GLASS)
	w.set_cell(116, 7, 232, VoxelMaterials.METAL)
	w.set_cell(116, 6, 232, VoxelMaterials.GLASS)
	w.fill_box(Vector3i(120, 9, 210), Vector3i(122, 9, 212), VoxelMaterials.WOOD)
	w.fill_box(Vector3i(123, 9, 231), Vector3i(124, 11, 233), VoxelMaterials.WOOD)
	w.fill_box(Vector3i(119, 10, 228), Vector3i(121, 10, 230), VoxelMaterials.WOOD)
	w.set_cell(119, 9, 228, VoxelMaterials.WOOD)
	w.set_cell(121, 9, 230, VoxelMaterials.WOOD)
	w.set_cell(122, 9, 229, VoxelMaterials.WOOD)
	w.fill_box(Vector3i(113, 9, 232), Vector3i(114, 11, 236), VoxelMaterials.WOOD)
	w.set_cell(117, 12, 218, VoxelMaterials.METAL)
	w.set_cell(117, 12, 219, VoxelMaterials.GLASS)
	w.set_cell(116, 13, 232, VoxelMaterials.METAL)
	w.set_cell(116, 12, 232, VoxelMaterials.GLASS)
	# Roof plant.
	w.fill_box(Vector3i(113, 15, 214), Vector3i(115, 16, 218), VoxelMaterials.METAL)
	w.fill_box(Vector3i(118, 15, 208), Vector3i(120, 16, 210), VoxelMaterials.METAL)
	w.fill_box(Vector3i(121, 15, 230), Vector3i(123, 16, 232), VoxelMaterials.METAL)
	w.fill_box(Vector3i(123, 15, 236), Vector3i(123, 16, 237), VoxelMaterials.METAL)
	var core_cells: Array = []
	for cy in range(base, 7):
		for cx in range(118, 120):
			for cz in range(220, 223):
				core_cells.append(Vector3i(cx, cy, cz))
	w.register_framed_zone(x0, base, z0, x1, 17, z1, core_cells)


## Piece 38: street polish. Tyre marks on the pavement, metal drain grates,
## a small brick and glass kiosk, a low wooden garden fence with a gate gap,
## and a clear route past all of it.
static func _street_polish(w: VoxelWorld) -> void:
	# Tyre marks: two dark asphalt strips across the SW frontage pavement.
	for z in range(148, 154):
		w.set_cell(115 + (z - 148) / 3, 1, z, VoxelMaterials.ASPHALT)
		w.set_cell(119 + (z - 148) / 3, 1, z, VoxelMaterials.ASPHALT)
	# Drain grates set into the road top layer at the kerbs.
	for x in range(86, 90):
		w.set_cell(x, 1, 21, VoxelMaterials.METAL)
	for x in range(60, 64):
		w.set_cell(x, 1, 127, VoxelMaterials.METAL)
	for z in range(158, 162):
		w.set_cell(127, 1, z, VoxelMaterials.METAL)
	# Small kiosk in the open plaza: brick walls, glass front, metal roof.
	for y in range(2, 6):
		for x in range(93, 98):
			w.set_cell(x, y, 194, VoxelMaterials.BRICK)
			w.set_cell(x, y, 198, VoxelMaterials.BRICK)
		for z in range(194, 199):
			w.set_cell(93, y, z, VoxelMaterials.BRICK)
			w.set_cell(97, y, z, VoxelMaterials.BRICK)
	w.fill_box(Vector3i(92, 6, 193), Vector3i(98, 6, 199), VoxelMaterials.METAL)
	for y in range(2, 5):
		w.set_cell(94, y, 194, 0)
		w.set_cell(95, y, 194, 0)
	for x in range(95, 97):
		for y in range(3, 5):
			w.set_cell(x, y, 198, VoxelMaterials.GLASS)
	w.fill_box(Vector3i(95, 3, 195), Vector3i(96, 3, 196), VoxelMaterials.WOOD)
	# Garden fence with a gate gap in the plaza, low wood cells (burnable).
	for x in range(82, 91):
		if x == 86 or x == 87:
			continue
		w.set_cell(x, 2, 187, VoxelMaterials.WOOD)
		w.set_cell(x, 3, 187, VoxelMaterials.WOOD)
		w.set_cell(x, 2, 197, VoxelMaterials.WOOD)
		w.set_cell(x, 3, 197, VoxelMaterials.WOOD)
	for z in range(188, 197):
		w.set_cell(82, 2, z, VoxelMaterials.WOOD)
		w.set_cell(82, 3, z, VoxelMaterials.WOOD)
		w.set_cell(90, 2, z, VoxelMaterials.WOOD)
		w.set_cell(90, 3, z, VoxelMaterials.WOOD)
	# Gate posts at the south gap (the gate itself is a wood prop).
	w.set_cell(85, 4, 197, VoxelMaterials.WOOD)
	w.set_cell(88, 4, 197, VoxelMaterials.WOOD)
