class_name VoxelWorld
extends Node3D

## Holds the city grid, splits it into chunks, carves shapes out of it and
## keeps a support map: every solid cell knows how far it hangs from a solid
## column that reaches the ground. Cells that hang too far fall as chunks.

const CELL := 0.5
const CHUNK_SIZE := Vector3i(64, 24, 64)
const CHUNK_COUNT := Vector2i(2, 2)
const WORLD_CELLS := Vector3i(
	CHUNK_SIZE.x * CHUNK_COUNT.x,
	CHUNK_SIZE.y,
	CHUNK_SIZE.z * CHUNK_COUNT.y
)

const GROUND_TOP := 1
const UNKNOWN := 255
const MAX_SUPPORT := 60
const BARREL_REACH := 1.4

## Horizontal bridge length each material can carry without a column below.
## Concrete floors span a room, brick walls only a small arch.
const SPAN := {
	VoxelMaterials.CONCRETE: 26,
	VoxelMaterials.BRICK: 2,
	VoxelMaterials.WOOD: 10,
	VoxelMaterials.GLASS: 2,
	VoxelMaterials.METAL: 6,
	VoxelMaterials.ASPHALT: 1,
}

signal cells_destroyed(total: int)
signal region_destroyed(box: AABB)
signal barrel_loose(pos: Vector3, impulse: Vector3)

var destroyed_total := 0
var collapsed_total := 0
var initial_cell_count := 0
## Cells that can really come down: everything above the ground plate. The
## goal percent uses this, so it can reach 100.
var destroyable_total := 0
var chunks: Array[VoxelChunk] = []

var _cells := PackedByteArray()
var _grid := PackedByteArray()
var _support := PackedByteArray()
var _initial_grid := PackedByteArray()
var _initial_support := PackedByteArray()
var _destroyed_above := 0
var _rng := RandomNumberGenerator.new()
var _gas_barrels: Array[Dictionary] = []
var _quiet := false


func _ready() -> void:
	add_to_group("voxel_world")
	_rng.randomize()
	_cells.resize(WORLD_CELLS.x * WORLD_CELLS.y * WORLD_CELLS.z)
	CityGenerator.build(self)
	_build_chunks()
	_grid = _cells
	_cells = PackedByteArray()
	_rebuild_support()
	for gz in WORLD_CELLS.z:
		for gy in WORLD_CELLS.y:
			for gx in WORLD_CELLS.x:
				if _grid[_idx(gx, gy, gz)] == 0:
					continue
				initial_cell_count += 1
				if gy > GROUND_TOP:
					destroyable_total += 1
	_initial_grid = _grid.duplicate()
	_initial_support = _support.duplicate()


# --- generation helpers ------------------------------------------------------

func in_bounds(gx: int, gy: int, gz: int) -> bool:
	return gx >= 0 and gy >= 0 and gz >= 0 and gx < WORLD_CELLS.x and gy < WORLD_CELLS.y and gz < WORLD_CELLS.z


func _idx(gx: int, gy: int, gz: int) -> int:
	return gx + WORLD_CELLS.x * (gy + WORLD_CELLS.y * gz)


func set_cell(gx: int, gy: int, gz: int, mat: int) -> void:
	if not in_bounds(gx, gy, gz):
		return
	var idx := _idx(gx, gy, gz)
	_cells[idx] = mat


func fill_box(from: Vector3i, to: Vector3i, mat: int) -> void:
	var x0 := mini(from.x, to.x)
	var x1 := maxi(from.x, to.x)
	var y0 := mini(from.y, to.y)
	var y1 := maxi(from.y, to.y)
	var z0 := mini(from.z, to.z)
	var z1 := maxi(from.z, to.z)
	for z in range(z0, z1 + 1):
		for y in range(y0, y1 + 1):
			for x in range(x0, x1 + 1):
				set_cell(x, y, z, mat)


func add_light(pos: Vector3, color: Color, energy: float, light_range: float) -> void:
	var light := OmniLight3D.new()
	light.position = pos
	light.light_color = color
	light.light_energy = energy
	light.omni_range = light_range
	light.shadow_enabled = false
	add_child(light)


func register_gas_barrel(center: Vector3, cells: Array[Vector3i]) -> void:
	_gas_barrels.append({"center": center, "cells": cells, "used": false})


func gas_barrel_total() -> int:
	return _gas_barrels.size()


func live_gas_barrels() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for barrel in _gas_barrels:
		if not bool(barrel["used"]):
			out.append(barrel["center"])
	return out


# --- chunks ------------------------------------------------------------------

func _build_chunks() -> void:
	for cz in CHUNK_COUNT.y:
		for cx in CHUNK_COUNT.x:
			var data := PackedByteArray()
			data.resize(CHUNK_SIZE.x * CHUNK_SIZE.y * CHUNK_SIZE.z)
			var dst := 0
			for z in CHUNK_SIZE.z:
				for y in CHUNK_SIZE.y:
					var src := (cx * CHUNK_SIZE.x) + WORLD_CELLS.x * (y + WORLD_CELLS.y * (cz * CHUNK_SIZE.z + z))
					for x in CHUNK_SIZE.x:
						data[dst] = _cells[src + x]
						dst += 1
			var chunk := VoxelChunk.new()
			chunk.name = "Chunk"
			add_child(chunk)
			chunk.setup(Vector2i(cx, cz), data)
			chunks.append(chunk)


func _chunk_at(gx: int, gz: int) -> VoxelChunk:
	var cx := gx / CHUNK_SIZE.x
	var cz := gz / CHUNK_SIZE.z
	if cx < 0 or cz < 0 or cx >= CHUNK_COUNT.x or cz >= CHUNK_COUNT.y:
		return null
	return chunks[cz * CHUNK_COUNT.x + cx]


# --- cell queries ------------------------------------------------------------

func cell_material(gx: int, gy: int, gz: int) -> int:
	if not in_bounds(gx, gy, gz):
		return 0
	return _grid[_idx(gx, gy, gz)]


func is_solid_at(pos: Vector3) -> bool:
	var gx := int(floor(pos.x / CELL))
	var gy := int(floor(pos.y / CELL))
	var gz := int(floor(pos.z / CELL))
	return cell_material(gx, gy, gz) != 0


func cell_material_at(pos: Vector3) -> int:
	var gx := int(floor(pos.x / CELL))
	var gy := int(floor(pos.y / CELL))
	var gz := int(floor(pos.z / CELL))
	return cell_material(gx, gy, gz)


func support_at_cell(gx: int, gy: int, gz: int) -> int:
	if not in_bounds(gx, gy, gz):
		return 0
	return _support[_idx(gx, gy, gz)]


func is_supported_cell(gx: int, gy: int, gz: int) -> bool:
	if not in_bounds(gx, gy, gz):
		return true
	var i := _idx(gx, gy, gz)
	if _grid[i] == 0:
		return true
	var value := _support[i]
	if value == UNKNOWN:
		return false
	return value <= int(SPAN.get(_grid[i], 4))


func unsupported_count() -> int:
	var count := 0
	for gz in WORLD_CELLS.z:
		for gy in WORLD_CELLS.y:
			for gx in WORLD_CELLS.x:
				if _grid[_idx(gx, gy, gz)] == 0:
					continue
				if not is_supported_cell(gx, gy, gz):
					if count < 12:
						print("floating: %s at %s support=%d" % [
							VoxelMaterials.material_name(_grid[_idx(gx, gy, gz)]),
							Vector3i(gx, gy, gz),
							_support[_idx(gx, gy, gz)],
						])
					count += 1
	return count


# --- support map -------------------------------------------------------------

func _rebuild_support() -> void:
	_support.resize(_grid.size())
	_support.fill(UNKNOWN)
	var queue: Array[int] = []
	for gz in WORLD_CELLS.z:
		for gx in WORLD_CELLS.x:
			for gy in GROUND_TOP + 1:
				var i := _idx(gx, gy, gz)
				if _grid[i] != 0:
					_support[i] = 0
					queue.append(i)
	_relax(queue)


## Recomputes support inside a cell box, seeded from the supported cells that
## surround the box and from any ground cells inside it.
func _update_support(box_min: Vector3i, box_max: Vector3i) -> void:
	var queue: Array[int] = []
	for gz in range(box_min.z, box_max.z + 1):
		for gy in range(box_min.y, box_max.y + 1):
			for gx in range(box_min.x, box_max.x + 1):
				var i := _idx(gx, gy, gz)
				if _grid[i] != 0:
					_support[i] = UNKNOWN

	for gz in range(box_min.z, box_max.z + 1):
		for gy in range(box_min.y, box_max.y + 1):
			for gx in range(box_min.x, box_max.x + 1):
				var i := _idx(gx, gy, gz)
				if _grid[i] == 0:
					continue
				if gy <= GROUND_TOP:
					_support[i] = 0
					queue.append(i)
					continue
				var best := UNKNOWN
				# A cell standing on a supported cell starts a new column.
				if gy == box_min.y and gy > 0:
					var below := i - WORLD_CELLS.x
					if _grid[below] != 0 and _support[below] < UNKNOWN:
						best = _support[below] if _grid[below] == _grid[i] else 0
				# Side cells of the box: one extra step.
				if gx == box_min.x and gx > 0:
					var west := i - 1
					if _grid[west] != 0 and _support[west] < UNKNOWN:
						best = mini(best, _support[west] + 1)
				if gx == box_max.x and gx + 1 < WORLD_CELLS.x:
					var east := i + 1
					if _grid[east] != 0 and _support[east] < UNKNOWN:
						best = mini(best, _support[east] + 1)
				if gz == box_min.z and gz > 0:
					var north := i - WORLD_CELLS.x * WORLD_CELLS.y
					if _grid[north] != 0 and _support[north] < UNKNOWN:
						best = mini(best, _support[north] + 1)
				if gz == box_max.z and gz + 1 < WORLD_CELLS.z:
					var south := i + WORLD_CELLS.x * WORLD_CELLS.y
					if _grid[south] != 0 and _support[south] < UNKNOWN:
						best = mini(best, _support[south] + 1)
				if best <= MAX_SUPPORT:
					_support[i] = best
					queue.append(i)
	_relax(queue)


func _relax(queue: Array[int]) -> void:
	var xs := WORLD_CELLS.x
	var ys := WORLD_CELLS.y
	var zs := WORLD_CELLS.z
	var layer := xs * ys
	while not queue.is_empty():
		var i: int = queue.pop_back()
		var v: int = _support[i]
		var x := i % xs
		var t := i / xs
		var y := t % ys
		var z := t / ys

		if y + 1 < ys:
			# Same material carries the span up a column; a new material starts
			# a fresh column (a metal vent on a concrete roof is supported).
			var up := i + xs
			if _grid[up] != 0:
				var up_value := v if _grid[up] == _grid[i] else 0
				if up_value < _support[up]:
					_support[up] = up_value
					queue.append(up)

		var nv := v + 1
		if nv > MAX_SUPPORT:
			continue
		if y > 0:
			var down := i - xs
			if _grid[down] != 0 and nv < _support[down]:
				_support[down] = nv
				queue.append(down)
		if x > 0:
			var west := i - 1
			if _grid[west] != 0 and nv < _support[west]:
				_support[west] = nv
				queue.append(west)
		if x + 1 < xs:
			var east := i + 1
			if _grid[east] != 0 and nv < _support[east]:
				_support[east] = nv
				queue.append(east)
		if z > 0:
			var north := i - layer
			if _grid[north] != 0 and nv < _support[north]:
				_support[north] = nv
				queue.append(north)
		if z + 1 < zs:
			var south := i + layer
			if _grid[south] != 0 and nv < _support[south]:
				_support[south] = nv
				queue.append(south)


# --- destruction -------------------------------------------------------------

## Carves a sphere out of the grid. Returns {positions, materials, count}.
func destroy_sphere(center: Vector3, radius: float) -> Dictionary:
	var positions: Array[Vector3] = []
	var materials := PackedByteArray()
	var reach := radius * 1.4
	var min_x := maxi(0, int(floor((center.x - reach) / CELL)))
	var max_x := mini(WORLD_CELLS.x - 1, int(ceil((center.x + reach) / CELL)))
	var min_y := maxi(0, int(floor((center.y - reach) / CELL)))
	var max_y := mini(WORLD_CELLS.y - 1, int(ceil((center.y + reach) / CELL)))
	var min_z := maxi(0, int(floor((center.z - reach) / CELL)))
	var max_z := mini(WORLD_CELLS.z - 1, int(ceil((center.z + reach) / CELL)))

	for gz in range(min_z, max_z + 1):
		for gy in range(min_y, max_y + 1):
			for gx in range(min_x, max_x + 1):
				var mat := cell_material(gx, gy, gz)
				if mat == 0:
					continue
				var p := _cell_pos(gx, gy, gz)
				var dist := p.distance_to(center)
				var limit := radius * VoxelMaterials.resistance(mat)
				if dist > limit * (0.86 + 0.28 * _rng.randf()):
					continue
				_take_cell(gx, gy, gz, positions, materials)

	return _result(positions, materials)


## Carves a narrow vertical column (orbital laser). Returns the same shape.
func destroy_cylinder(center: Vector3, radius: float, up: float, down: float) -> Dictionary:
	var positions: Array[Vector3] = []
	var materials := PackedByteArray()
	var reach := radius + 1.0
	var min_x := maxi(0, int(floor((center.x - reach) / CELL)))
	var max_x := mini(WORLD_CELLS.x - 1, int(ceil((center.x + reach) / CELL)))
	var min_y := maxi(0, int(floor((center.y - down) / CELL)))
	var max_y := mini(WORLD_CELLS.y - 1, int(ceil((center.y + up) / CELL)))
	var min_z := maxi(0, int(floor((center.z - reach) / CELL)))
	var max_z := mini(WORLD_CELLS.z - 1, int(ceil((center.z + reach) / CELL)))

	for gz in range(min_z, max_z + 1):
		for gy in range(min_y, max_y + 1):
			for gx in range(min_x, max_x + 1):
				var p := _cell_pos(gx, gy, gz)
				var dy := p.y - center.y
				if dy > up or dy < -down:
					continue
				var limit := radius * (0.85 + 0.30 * _rng.randf())
				var dx := p.x - center.x
				var dz := p.z - center.z
				if dx * dx + dz * dz > limit * limit:
					continue
				_take_cell(gx, gy, gz, positions, materials)
	return _result(positions, materials)


## Breaks a wide, shallow face (sonic gun) and shatters glass in a ball.
func destroy_disc(center: Vector3, normal: Vector3, radius: float, depth: float, glass_radius: float) -> Dictionary:
	var positions: Array[Vector3] = []
	var materials := PackedByteArray()
	var n := normal.normalized() if normal.length_squared() > 0.0001 else Vector3.UP
	var reach := maxf(radius + depth, glass_radius) + 1.0
	var min_x := maxi(0, int(floor((center.x - reach) / CELL)))
	var max_x := mini(WORLD_CELLS.x - 1, int(ceil((center.x + reach) / CELL)))
	var min_y := maxi(0, int(floor((center.y - reach) / CELL)))
	var max_y := mini(WORLD_CELLS.y - 1, int(ceil((center.y + reach) / CELL)))
	var min_z := maxi(0, int(floor((center.z - reach) / CELL)))
	var max_z := mini(WORLD_CELLS.z - 1, int(ceil((center.z + reach) / CELL)))
	var glass_sq := glass_radius * glass_radius

	for gz in range(min_z, max_z + 1):
		for gy in range(min_y, max_y + 1):
			for gx in range(min_x, max_x + 1):
				var mat := cell_material(gx, gy, gz)
				if mat == 0:
					continue
				var p := _cell_pos(gx, gy, gz)
				var off := p - center
				if mat == VoxelMaterials.GLASS and off.length_squared() <= glass_sq:
					_take_cell(gx, gy, gz, positions, materials)
					continue
				var along := off.dot(n)
				if along > 0.35 or along < -depth:
					continue
				var limit := radius * (0.85 + 0.30 * _rng.randf())
				if off.length_squared() > limit * limit:
					continue
				_take_cell(gx, gy, gz, positions, materials)
	return _result(positions, materials)


## Recomputes support near a box, takes the cells that now hang too far and
## returns them grouped as falling chunks. Used by the collapse manager.
func collapse_box(box: AABB, max_cells: int) -> Dictionary:
	var box_min := Vector3i(
		maxi(0, int(floor(box.position.x / CELL)) - 1),
		maxi(0, int(floor(box.position.y / CELL)) - 1),
		maxi(0, int(floor(box.position.z / CELL)) - 1)
	)
	var box_max := Vector3i(
		mini(WORLD_CELLS.x - 1, int(ceil((box.position.x + box.size.x) / CELL)) + 1),
		mini(WORLD_CELLS.y - 1, int(ceil((box.position.y + box.size.y) / CELL)) + 1),
		mini(WORLD_CELLS.z - 1, int(ceil((box.position.z + box.size.z) / CELL)) + 1)
	)
	_update_support(box_min, box_max)

	var positions: Array[Vector3] = []
	var materials := PackedByteArray()
	var cells: Array[Vector3i] = []
	for gz in range(box_min.z, box_max.z + 1):
		for gy in range(box_min.y, box_max.y + 1):
			for gx in range(box_min.x, box_max.x + 1):
				if cells.size() >= max_cells:
					break
				var mat := cell_material(gx, gy, gz)
				if mat == 0:
					continue
				if is_supported_cell(gx, gy, gz):
					continue
				cells.append(Vector3i(gx, gy, gz))
				positions.append(_cell_pos(gx, gy, gz))
				materials.append(mat)

	var groups := ChunkGrouping.group(cells, materials)
	var bounds := _bounds_of(positions)
	for cell in cells:
		_remove_cell(cell.x, cell.y, cell.z)
	collapsed_total += cells.size()
	if cells.size() > 0:
		destroyed_total += cells.size()
		cells_destroyed.emit(destroyed_total)
	return {"groups": groups, "cells": cells.size(), "positions": positions, "materials": materials, "box": bounds}


func _cell_pos(gx: int, gy: int, gz: int) -> Vector3:
	return Vector3((gx + 0.5) * CELL, (gy + 0.5) * CELL, (gz + 0.5) * CELL)


func _take_cell(gx: int, gy: int, gz: int, positions: Array[Vector3], materials: PackedByteArray) -> void:
	if not in_bounds(gx, gy, gz):
		return
	var mat := cell_material(gx, gy, gz)
	if mat == 0:
		return
	if _remove_cell(gx, gy, gz) == 0:
		return
	positions.append(_cell_pos(gx, gy, gz))
	materials.append(mat)


func _remove_cell(gx: int, gy: int, gz: int) -> int:
	var chunk := _chunk_at(gx, gz)
	if chunk == null:
		return 0
	var mat := chunk.clear_global_cell(gx, gy, gz)
	if mat == 0:
		return 0
	_grid[_idx(gx, gy, gz)] = 0
	if gy > GROUND_TOP:
		_destroyed_above += 1
	return mat


## Removes one cell without rubble (fire burn-out).
func burn_cell(gx: int, gy: int, gz: int) -> bool:
	if _remove_cell(gx, gy, gz) == 0:
		return false
	if not _quiet:
		var p := _cell_pos(gx, gy, gz)
		region_destroyed.emit(AABB(p - Vector3.ONE * CELL, Vector3.ONE * CELL * 2.0))
	return true


func tint_cell(gx: int, gy: int, gz: int, color: Color) -> void:
	var chunk := _chunk_at(gx, gz)
	if chunk != null:
		chunk.tint_global_cell(gx, gy, gz, color)


func _result(positions: Array[Vector3], materials: PackedByteArray) -> Dictionary:
	var count := positions.size()
	if count > 0:
		destroyed_total += count
		cells_destroyed.emit(destroyed_total)
		if not _quiet:
			region_destroyed.emit(_bounds_of(positions))
		_check_barrels(positions)
	return {"positions": positions, "materials": materials, "count": count}


func _bounds_of(positions: Array[Vector3]) -> AABB:
	if positions.is_empty():
		return AABB()
	var lo := positions[0]
	var hi := positions[0]
	for p in positions:
		lo = Vector3(minf(lo.x, p.x), minf(lo.y, p.y), minf(lo.z, p.z))
		hi = Vector3(maxf(hi.x, p.x), maxf(hi.y, p.y), maxf(hi.z, p.z))
	return AABB(lo - Vector3.ONE * CELL * 0.5, hi - lo + Vector3.ONE * CELL)


func _check_barrels(positions: Array[Vector3]) -> void:
	for barrel in _gas_barrels:
		if bool(barrel["used"]):
			continue
		var center: Vector3 = barrel["center"]
		var hit := false
		for p in positions:
			if p.distance_squared_to(center) < BARREL_REACH * BARREL_REACH:
				hit = true
				break
		if not hit:
			continue
		barrel["used"] = true
		_quiet = true
		for cell in barrel["cells"]:
			_remove_cell(cell.x, cell.y, cell.z)
		_quiet = false
		var direction := Vector3(_rng.randf_range(-1.0, 1.0), 0.8, _rng.randf_range(-1.0, 1.0)).normalized()
		barrel_loose.emit(center, direction * _rng.randf_range(4.0, 7.0))
		region_destroyed.emit(AABB(center - Vector3.ONE, Vector3.ONE * 2.0))


## Fire sets off the closest live gas barrel. Returns true when one blew.
func detonate_barrel_near(pos: Vector3, radius: float) -> bool:
	for barrel in _gas_barrels:
		if bool(barrel["used"]):
			continue
		var center: Vector3 = barrel["center"]
		if center.distance_squared_to(pos) > radius * radius:
			continue
		barrel["used"] = true
		_quiet = true
		for cell in barrel["cells"]:
			_remove_cell(cell.x, cell.y, cell.z)
		_quiet = false
		var direction := Vector3(_rng.randf_range(-1.0, 1.0), 0.8, _rng.randf_range(-1.0, 1.0)).normalized()
		barrel_loose.emit(center, direction * _rng.randf_range(4.0, 7.0))
		return true
	return false


## Part of the block that is gone, in percent of everything that can come
## down. Ground cells do not count, so the number can reach 100.
func destroy_percent() -> float:
	if destroyable_total <= 0:
		return 0.0
	return clampf(100.0 * float(_destroyed_above) / float(destroyable_total), 0.0, 100.0)


## Puts the whole map back: every cell, the support map and the gas barrels.
## Chunks restore in place, so the scene is not reloaded.
func reset_map() -> void:
	for chunk in chunks:
		chunk.restore_initial()
	_grid = _initial_grid.duplicate()
	_support = _initial_support.duplicate()
	destroyed_total = 0
	collapsed_total = 0
	_destroyed_above = 0
	_quiet = false
	for barrel in _gas_barrels:
		barrel["used"] = false
	cells_destroyed.emit(0)


## Cells still standing (used by the reset check).
func live_cell_count() -> int:
	var total := 0
	for chunk in chunks:
		total += chunk.live_cells()
	return total


## Test hook: reports cells that still hang too far from a column.
func floating_cells(box: AABB) -> int:
	var count := 0
	var min_x := maxi(0, int(floor(box.position.x / CELL)))
	var max_x := mini(WORLD_CELLS.x - 1, int(ceil((box.position.x + box.size.x) / CELL)))
	var min_y := maxi(0, int(floor(box.position.y / CELL)))
	var max_y := mini(WORLD_CELLS.y - 1, int(ceil((box.position.y + box.size.y) / CELL)))
	var min_z := maxi(0, int(floor(box.position.z / CELL)))
	var max_z := mini(WORLD_CELLS.z - 1, int(ceil((box.position.z + box.size.z) / CELL)))
	for gz in range(min_z, max_z + 1):
		for gy in range(min_y, max_y + 1):
			for gx in range(min_x, max_x + 1):
				if cell_material(gx, gy, gz) == 0:
					continue
				if not is_supported_cell(gx, gy, gz):
					count += 1
	return count
