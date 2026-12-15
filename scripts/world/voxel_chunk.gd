class_name VoxelChunk
extends Node3D

## One voxel chunk: data array + one MultiMesh for drawing + collision boxes.

const CELL := 0.5
const SIZE := Vector3i(64, 48, 64)
const TILE := 8 # XZ size of one collision tile (kept small so a rebuild is cheap)
const BAND := 8 # height of one collision tile, so a hole only rebuilds its band
static var max_rebuild_usec := 0
static var total_rebuild_usec := 0
static var rebuild_count := 0

const SHADER := preload("res://shaders/voxel.gdshader")

static var _cube_mesh: BoxMesh
static var _cube_material: ShaderMaterial

var chunk_index := Vector2i.ZERO
var cells := PackedByteArray()
## 1 when the cell sits next to a break made after the map was built. The
## shader darkens those faces, so a new hole shows raw stone instead of the
## same clean surface as the outside of the wall.
var raw := PackedByteArray()
var _initial := PackedByteArray()
## Cells waiting for their raw colour. A nuke can expose thousands at once, so
## the write is spread over frames like the collision tiles.
var _raw_queue := PackedInt32Array()

var _mm: MultiMesh
var _mmi: MultiMeshInstance3D
var _visible := 0
var _capacity := 0
var _cell_to_inst := PackedInt32Array()
var _inst_cell := PackedInt32Array()

var _tile_bodies: Array[StaticBody3D] = []
var _dirty_tiles := {}
var _damaged_tiles := {}


func setup(index: Vector2i, cell_data: PackedByteArray) -> void:
	chunk_index = index
	cells = cell_data
	_initial = cell_data.duplicate()
	raw.resize(cell_data.size())
	raw.fill(0)
	name = "Chunk_%d_%d" % [index.x, index.y]
	position = Vector3(index.x * SIZE.x * CELL, 0.0, index.y * SIZE.z * CELL)
	_build_visuals()
	_build_collision()


# --- data access -------------------------------------------------------------

func cell_index(lx: int, ly: int, lz: int) -> int:
	return lx + SIZE.x * (ly + SIZE.y * lz)


func global_cell(gx: int, gy: int, gz: int) -> int:
	var lx := gx - chunk_index.x * SIZE.x
	var lz := gz - chunk_index.y * SIZE.z
	if lx < 0 or lz < 0 or lx >= SIZE.x or lz >= SIZE.z or gy < 0 or gy >= SIZE.y:
		return 0
	return cells[cell_index(lx, gy, lz)]


## Removes one cell. Returns the removed material id, or 0 when it was air.
func clear_global_cell(gx: int, gy: int, gz: int) -> int:
	var lx := gx - chunk_index.x * SIZE.x
	var lz := gz - chunk_index.y * SIZE.z
	if lx < 0 or lz < 0 or lx >= SIZE.x or lz >= SIZE.z or gy < 0 or gy >= SIZE.y:
		return 0
	var ci := cell_index(lx, gy, lz)
	var mat := cells[ci]
	if mat == 0:
		return 0
	cells[ci] = 0
	raw[ci] = 0
	var inst := _cell_to_inst[ci]
	if inst >= 0:
		_remove_instance(inst, ci)
	_mark_raw_neighbours(lx, gy, lz)
	_mark_tile_dirty(lx, gy, lz)
	return mat


func live_cells() -> int:
	return _visible


## Colours one rendered cell (used to char burning wood).
func tint_global_cell(gx: int, gy: int, gz: int, color: Color) -> void:
	var lx := gx - chunk_index.x * SIZE.x
	var lz := gz - chunk_index.y * SIZE.z
	if lx < 0 or lz < 0 or lx >= SIZE.x or lz >= SIZE.z or gy < 0 or gy >= SIZE.y:
		return
	var ci := cell_index(lx, gy, lz)
	var inst := _cell_to_inst[ci]
	if inst >= 0 and inst < _visible:
		_mm.set_instance_color(inst, Color(color.r, color.g, color.b, VoxelMaterials.alpha_of(cells[ci], raw[ci] != 0)))


# --- visuals -----------------------------------------------------------------

func _build_visuals() -> void:
	if _cube_mesh == null:
		_cube_mesh = BoxMesh.new()
		_cube_mesh.size = Vector3.ONE * CELL * 1.001
	if _cube_material == null:
		_cube_material = ShaderMaterial.new()
		_cube_material.shader = SHADER
		_cube_material.set_shader_parameter("mat_tex", VoxelTextures.layers())

	var capacity := 0
	for i in cells.size():
		if cells[i] != 0:
			capacity += 1
	_capacity = capacity

	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.use_colors = true
	_mm.use_custom_data = true
	_mm.mesh = _cube_mesh
	_mm.instance_count = capacity
	_mm.custom_aabb = AABB(Vector3.ZERO, Vector3(SIZE) * CELL)

	_cell_to_inst.resize(cells.size())
	_cell_to_inst.fill(-1)
	_inst_cell.resize(capacity)

	var inst := 0
	for z in SIZE.z:
		for y in SIZE.y:
			for x in SIZE.x:
				var ci := cell_index(x, y, z)
				var mat := cells[ci]
				if mat == 0:
					continue
				_cell_to_inst[ci] = inst
				_inst_cell[inst] = ci
				_write_instance(inst, ci, x, y, z, mat)
				inst += 1

	_visible = capacity
	_mm.visible_instance_count = capacity

	_mmi = MultiMeshInstance3D.new()
	_mmi.name = "Voxels"
	_mmi.multimesh = _mm
	_mmi.material_override = _cube_material
	add_child(_mmi)


func _write_instance(inst: int, ci: int, x: int, y: int, z: int, mat: int) -> void:
	var b := Basis.IDENTITY
	_mm.set_instance_transform(inst, Transform3D(b, Vector3((x + 0.5) * CELL, (y + 0.5) * CELL, (z + 0.5) * CELL)))
	_mm.set_instance_color(inst, VoxelMaterials.instance_color(mat, ci, raw[ci] != 0))
	_mm.set_instance_custom_data(inst, VoxelMaterials.instance_params(mat))


func _rewrite_instance_from_cell(inst: int, ci: int) -> void:
	var layer := SIZE.x * SIZE.y
	var z := ci / layer
	var rem := ci % layer
	var y := rem / SIZE.x
	var x := rem % SIZE.x
	_write_instance(inst, ci, x, y, z, cells[ci])


## Swap-removes a rendered instance, keeping the visible range packed.
func _remove_instance(inst: int, ci: int) -> void:
	var last := _visible - 1
	if inst != last:
		var moved_cell := _inst_cell[last]
		_rewrite_instance_from_cell(inst, moved_cell)
		_inst_cell[inst] = moved_cell
		_cell_to_inst[moved_cell] = inst
	_cell_to_inst[ci] = -1
	_inst_cell[last] = -1
	_visible -= 1
	_mm.visible_instance_count = _visible


## Puts every cell of the chunk back where it was at the start of the game.
## Only the tiles that were hit are rebuilt, so a reset after a big fight is
## still cheap and the scene is never reloaded.
func restore_initial() -> void:
	cells = _initial.duplicate()
	raw.resize(cells.size())
	raw.fill(0)
	_raw_queue.clear()
	_cell_to_inst.resize(cells.size())
	_cell_to_inst.fill(-1)
	var inst := 0
	for z in SIZE.z:
		for y in SIZE.y:
			for x in SIZE.x:
				var ci := cell_index(x, y, z)
				var mat := cells[ci]
				if mat == 0:
					continue
				_cell_to_inst[ci] = inst
				if inst < _inst_cell.size():
					_inst_cell[inst] = ci
				_write_instance(inst, ci, x, y, z, mat)
				inst += 1
	_visible = mini(inst, _capacity)
	_mm.visible_instance_count = _visible
	_dirty_tiles.clear()
	for tile in _damaged_tiles.keys():
		_rebuild_tile(tile)
	_damaged_tiles.clear()


# --- collision ---------------------------------------------------------------

func _tile_count_x() -> int:
	return SIZE.x / TILE


func _build_collision() -> void:
	var tiles_x := _tile_count_x()
	var tiles_z := SIZE.z / TILE
	for i in tiles_x * tiles_z * (SIZE.y / BAND):
		var body := StaticBody3D.new()
		body.name = "Collision_%d" % i
		body.collision_layer = 1
		body.collision_mask = 0
		add_child(body)
		_tile_bodies.append(body)
	for i in _tile_bodies.size():
		_rebuild_tile(i)


## Marks the solid cells around a fresh hole, so their faces read as raw and
## dirty. Only the flag is set here; the colour write is queued.
func _mark_raw_neighbours(lx: int, ly: int, lz: int) -> void:
	if lx > 0:
		_mark_raw_cell(lx - 1, ly, lz)
	if lx + 1 < SIZE.x:
		_mark_raw_cell(lx + 1, ly, lz)
	if ly > 0:
		_mark_raw_cell(lx, ly - 1, lz)
	if ly + 1 < SIZE.y:
		_mark_raw_cell(lx, ly + 1, lz)
	if lz > 0:
		_mark_raw_cell(lx, ly, lz - 1)
	if lz + 1 < SIZE.z:
		_mark_raw_cell(lx, ly, lz + 1)


func _mark_raw_cell(lx: int, ly: int, lz: int) -> void:
	var ci := cell_index(lx, ly, lz)
	if cells[ci] == 0 or raw[ci] != 0:
		return
	raw[ci] = 1
	_raw_queue.append(ci)


func _flush_raw() -> void:
	if _raw_queue.is_empty():
		return
	var started := Time.get_ticks_usec()
	var done := 0
	while done < RAW_PER_FRAME and not _raw_queue.is_empty():
		var last := _raw_queue.size() - 1
		var ci := _raw_queue[last]
		_raw_queue.remove_at(last)
		done += 1
		if cells[ci] == 0:
			continue
		var inst := _cell_to_inst[ci]
		if inst < 0 or inst >= _visible:
			continue
		_mm.set_instance_color(inst, VoxelMaterials.instance_color(cells[ci], ci, true))
		if Time.get_ticks_usec() - started > RAW_BUDGET_USEC:
			break


func _mark_tile_dirty(lx: int, ly: int, lz: int) -> void:
	var tiles_x := _tile_count_x()
	var per_band := tiles_x * (SIZE.z / TILE)
	var band := clampi(ly / BAND, 0, SIZE.y / BAND - 1)
	var tile := band * per_band + (lz / TILE) * tiles_x + (lx / TILE)
	_dirty_tiles[tile] = true
	_damaged_tiles[tile] = true


## Rebuilds the dirty collision tiles inside a small time budget every frame.
## A nuke can dirty hundreds of tiles; at one tile every four frames the old
## colliders stayed for seconds and pieces rested on walls that were already
## gone. Now the colliders catch up with the picture in about a second.
const FLUSH_BUDGET_USEC := 250
const FLUSH_MAX_TILES := 1
## Raw-break colours per frame. Each one is a single buffer write, so this is
## cheap, but a nuke still exposes more cells than one frame should touch.
const RAW_PER_FRAME := 220
const RAW_BUDGET_USEC := 260
## A ragged crater tile can cost tens of milliseconds to merge into boxes. Do
## not build the next tile straight after one of those: the colliders catch up
## a little later, but the frame does not stutter again and again.
const FLUSH_SLOW_USEC := 3000
const FLUSH_SLOW_HOLD := 10
var _flush_hold := 0

func _process(_delta: float) -> void:
	_flush_raw()
	if _dirty_tiles.is_empty():
		return
	if _flush_hold > 0:
		_flush_hold -= 1
		return
	var started := Time.get_ticks_usec()
	var done := 0
	while not _dirty_tiles.is_empty() and done < FLUSH_MAX_TILES:
		if Time.get_ticks_usec() - started > FLUSH_BUDGET_USEC:
			break
		var tile: int = _dirty_tiles.keys()[0]
		_dirty_tiles.erase(tile)
		_rebuild_tile(tile)
		done += 1
	if Time.get_ticks_usec() - started > FLUSH_SLOW_USEC:
		_flush_hold = FLUSH_SLOW_HOLD


## Rebuilds the collision boxes of one tile with a greedy box merge.
func _rebuild_tile(tile: int) -> void:
	if tile < 0 or tile >= _tile_bodies.size():
		return
	var started := Time.get_ticks_usec()
	var body := _tile_bodies[tile]
	var used_shapes := 0
	var old_shapes := body.get_children()

	var tiles_x := _tile_count_x()
	var per_band := tiles_x * (SIZE.z / TILE)
	var band := tile / per_band
	var in_band := tile % per_band
	var ox := (in_band % tiles_x) * TILE
	var oz := (in_band / tiles_x) * TILE
	var oy := band * BAND
	var w_size := TILE
	var d_size := TILE
	var h_size := BAND
	var sx := SIZE.x
	var sxy := SIZE.x * SIZE.y

	var visited := PackedByteArray()
	visited.resize(w_size * h_size * d_size)

	for y in h_size:
		for z in d_size:
			var row_base := (oy + y) * sx + (oz + z) * sxy + ox
			for x in w_size:
				var vi := x + w_size * (y + h_size * z)
				if visited[vi] != 0:
					continue
				if cells[row_base + x] == 0:
					continue

				# extend along X
				var w := 1
				while x + w < w_size and visited[vi + w] == 0 and cells[row_base + x + w] != 0:
					w += 1

				# extend along Z
				var d := 1
				while z + d < d_size:
					var ok := true
					var b2 := row_base + d * sxy
					var v2 := vi + w_size * h_size * d
					for xx in w:
						if visited[v2 + xx] != 0 or cells[b2 + xx] == 0:
							ok = false
							break
					if not ok:
						break
					d += 1

				# extend along Y
				var h := 1
				while y + h < h_size:
					var ok2 := true
					for zz in d:
						var b3 := row_base + zz * sxy + h * sx
						var v3 := vi + w_size * (h + h_size * zz)
						for xx in w:
							if visited[v3 + xx] != 0 or cells[b3 + xx] == 0:
								ok2 = false
								break
						if not ok2:
							break
					if not ok2:
						break
					h += 1

				for yy in h:
					for zz in d:
						var v4 := vi + w_size * (yy + h_size * zz)
						for xx in w:
							visited[v4 + xx] = 1

				var box := BoxShape3D.new()
				box.size = Vector3(w, h, d) * CELL
				var shape: CollisionShape3D
				if used_shapes < old_shapes.size():
					shape = old_shapes[used_shapes] as CollisionShape3D
				else:
					shape = CollisionShape3D.new()
					body.add_child(shape)
				shape.shape = box
				shape.position = Vector3((ox + x + w * 0.5) * CELL, (oy + y + h * 0.5) * CELL, (oz + z + d * 0.5) * CELL)
				shape.disabled = false
				used_shapes += 1

	# Shapes no longer needed stay in place but switched off, so a rebuild
	# does not churn nodes every time a wall is hit.
	for i in range(used_shapes, old_shapes.size()):
		var spare := old_shapes[i] as CollisionShape3D
		if spare != null:
			spare.disabled = true

	var used := Time.get_ticks_usec() - started
	max_rebuild_usec = maxi(max_rebuild_usec, used)
	total_rebuild_usec += used
	rebuild_count += 1
