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

## A hit leaves a damaged rim, not a clean cut. Damage runs from 0 to 2: a
## cracked cell is easier to remove on the next hit, and badly cracked concrete
## and wood carry less span. The darker colour makes the crack visible, and
## RESET MAP clears both the damage and the colour.
const MAX_DAMAGE := 2
const DAMAGE_TINT := [1.0, 0.78, 0.58]
const DAMAGE_BLAST := [0.0, 0.18, 0.30]
const DAMAGE_SPAN := [1.0, 0.94, 0.82]
## A blast can remove thousands of cells. Crack a spread sample of the rim,
## not every neighbour, so the pass stays inside the frame budget.
const RIM_CRACK_MAX := 900
const RIM_DUST_MIN := 24
const RIM_DUST_COOLDOWN := 0.4
## A dark crack is cheap to draw but not free. Tint a slice of the queue each
## frame, so a nuke stage never pays for the whole rim in its damage frame.
const TINT_PER_FRAME := 240
const TINT_QUEUE_MAX := 8000
const NEIGHBOURS := [
	Vector3i(1, 0, 0), Vector3i(-1, 0, 0),
	Vector3i(0, 1, 0), Vector3i(0, -1, 0),
	Vector3i(0, 0, 1), Vector3i(0, 0, -1),
]

## Horizontal bridge length each material can carry without a column below.
## Concrete floors span a room, brick walls only a small arch.
const SPAN := {
	VoxelMaterials.CONCRETE: 20,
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
## Extra load a gravity well puts on the support map. It stays until reset, so
## a heavy metal frame that loses its base really comes down.
var _strain := PackedFloat32Array()
## Crack level per cell. 0 is sound, 1 is cracked, 2 is badly cracked.
var _damage := PackedByteArray()
var _cracked_total := 0
var _rim_dust_cooldown := 0.0
## Pending crack colours: x, y, z and the crack level.
var _tint_queue: Array[Vector4] = []
var _tint_cursor := 0
var _initial_grid := PackedByteArray()
var _initial_support := PackedByteArray()
var _destroyed_above := 0
var _rng := RandomNumberGenerator.new()
var _gas_barrels: Array[Dictionary] = []
var _quiet := false
## Timing of the last collapse pass, in microseconds, for the frame report.
var last_support_usec := 0
var last_collect_usec := 0
var last_group_usec := 0


func _ready() -> void:
	add_to_group("voxel_world")
	_rng.randomize()
	_cells.resize(WORLD_CELLS.x * WORLD_CELLS.y * WORLD_CELLS.z)
	_damage.resize(WORLD_CELLS.x * WORLD_CELLS.y * WORLD_CELLS.z)
	_damage.fill(0)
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


func _process(delta: float) -> void:
	if _rim_dust_cooldown > 0.0:
		_rim_dust_cooldown = maxf(0.0, _rim_dust_cooldown - delta)
	if _tint_queue.is_empty():
		return
	var end := mini(_tint_queue.size(), _tint_cursor + TINT_PER_FRAME)
	while _tint_cursor < end:
		var job := _tint_queue[_tint_cursor]
		_tint_cursor += 1
		var gx := int(job.x)
		var gy := int(job.y)
		var gz := int(job.z)
		var mat := cell_material(gx, gy, gz)
		if mat == 0:
			continue
		var base := VoxelMaterials.color_of(mat)
		var factor := float(DAMAGE_TINT[mini(MAX_DAMAGE, int(job.w))])
		tint_cell(gx, gy, gz, Color(base.r * factor, base.g * factor, base.b * factor))
	if _tint_cursor >= _tint_queue.size():
		_tint_queue.clear()
		_tint_cursor = 0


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


## Support is not one column. A cell hangs from every side that is connected to
## the ground, so a floor holds on its edges after its middle is gone. Its own
## weight above cuts the reach, and a single-side bridge cuts it more: a long
## span bends, then breaks, instead of dropping at once.
func is_supported_cell(gx: int, gy: int, gz: int) -> bool:
	if not in_bounds(gx, gy, gz):
		return true
	var i := _idx(gx, gy, gz)
	var mat := _grid[i]
	if mat == 0:
		return true
	var raw := _support[i]
	if raw == UNKNOWN:
		return false
	var value := float(raw) + _strain[i]
	var span := float(SPAN.get(mat, 4))
	var dmg := int(_damage[i])
	if dmg > 0 and (mat == VoxelMaterials.CONCRETE or mat == VoxelMaterials.WOOD):
		span *= float(DAMAGE_SPAN[dmg])
	if float(value) > span:
		return false
	if float(value) <= span * 0.55:
		return true
	# Only floors and beams bend under weight. Brick, glass and metal panels
	# keep the old rule, so the city stands exactly as it did at load.
	if mat != VoxelMaterials.CONCRETE and mat != VoxelMaterials.WOOD:
		return true
	var load := _load_above(gx, gy, gz)
	var cap := span * (1.0 - minf(0.45, float(load) / (span * 4.0)))
	if float(value) > cap:
		return false
	# A long arm held from one side only is a thin bridge: it lets go sooner.
	if _support_sides(gx, gy, gz) <= 1 and float(value) > span * 0.9:
		return false
	return true


## Solid cells above this one in its own column: the mass it carries.
func _load_above(gx: int, gy: int, gz: int) -> int:
	var load := 0
	var i := _idx(gx, gy, gz)
	for _y in range(gy + 1, WORLD_CELLS.y):
		i += WORLD_CELLS.x
		if _grid[i] != 0:
			load += 1
	return load


## How many sides give this cell a shorter path to the ground. One side is a
## cantilever or a thin bridge; two or more is a real span that can hang.
func _support_sides(gx: int, gy: int, gz: int) -> int:
	var value := support_at_cell(gx, gy, gz)
	if value == UNKNOWN:
		return 0
	var sides := 0
	if cell_material(gx - 1, gy, gz) != 0 and support_at_cell(gx - 1, gy, gz) < value:
		sides += 1
	if cell_material(gx + 1, gy, gz) != 0 and support_at_cell(gx + 1, gy, gz) < value:
		sides += 1
	if cell_material(gx, gy, gz - 1) != 0 and support_at_cell(gx, gy, gz - 1) < value:
		sides += 1
	if cell_material(gx, gy, gz + 1) != 0 and support_at_cell(gx, gy, gz + 1) < value:
		sides += 1
	return sides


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
	_strain.resize(_grid.size())
	_strain.fill(0.0)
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
	# The wave must reach sideways into the walls, but not flood the whole
	# block: a few metres around the box is enough to carry the span.
	_relax(queue, Vector3i(maxi(0, box_min.x - 6), maxi(0, box_min.y - 6), maxi(0, box_min.z - 6)),
		Vector3i(mini(WORLD_CELLS.x - 1, box_max.x + 6), mini(WORLD_CELLS.y - 1, box_max.y + 6), mini(WORLD_CELLS.z - 1, box_max.z + 6)))


func _relax(queue: Array[int], low := Vector3i(-1, -1, -1), high := Vector3i(-1, -1, -1)) -> void:
	var xs := WORLD_CELLS.x
	var ys := WORLD_CELLS.y
	var zs := WORLD_CELLS.z
	var layer := xs * ys
	var bounded := low.x >= 0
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
			if _grid[up] != 0 and (not bounded or (x >= low.x and x <= high.x and y + 1 <= high.y and z >= low.z and z <= high.z)):
				var up_value := v if _grid[up] == _grid[i] else 0
				if up_value < _support[up]:
					_support[up] = up_value
					queue.append(up)

		var nv := v + 1
		if nv > MAX_SUPPORT:
			continue
		if y > 0:
			var down := i - xs
			if _grid[down] != 0 and (not bounded or (x >= low.x and x <= high.x and y - 1 >= low.y and z >= low.z and z <= high.z)) and nv < _support[down]:
				_support[down] = nv
				queue.append(down)
		if x > 0:
			var west := i - 1
			if _grid[west] != 0 and (not bounded or (x - 1 >= low.x and z >= low.z and z <= high.z)) and nv < _support[west]:
				_support[west] = nv
				queue.append(west)
		if x + 1 < xs:
			var east := i + 1
			if _grid[east] != 0 and (not bounded or (x + 1 <= high.x and z >= low.z and z <= high.z)) and nv < _support[east]:
				_support[east] = nv
				queue.append(east)
		if z > 0:
			var north := i - layer
			if _grid[north] != 0 and (not bounded or (x >= low.x and x <= high.x and z - 1 >= low.z)) and nv < _support[north]:
				_support[north] = nv
				queue.append(north)
		if z + 1 < zs:
			var south := i + layer
			if _grid[south] != 0 and (not bounded or (x >= low.x and x <= high.x and z + 1 <= high.z)) and nv < _support[south]:
				_support[south] = nv
				queue.append(south)


# --- destruction -------------------------------------------------------------

## Carves a sphere out of the grid. Returns {positions, materials, count}.
func destroy_sphere(center: Vector3, radius: float) -> Dictionary:
	var positions: Array[Vector3] = []
	var materials := PackedByteArray()
	var reach := radius * 1.4
	var min_y := maxi(0, int(floor((center.y - reach) / CELL)))
	var max_y := mini(WORLD_CELLS.y - 1, int(ceil((center.y + reach) / CELL)))
	var min_z := maxi(0, int(floor((center.z - reach) / CELL)))
	var max_z := mini(WORLD_CELLS.z - 1, int(ceil((center.z + reach) / CELL)))
	var xs := WORLD_CELLS.x
	var layer := xs * WORLD_CELLS.y

	# Only the cells inside the ball are scanned (the row width comes from the
	# radius), and the grid is read directly. A big blast has to stay cheap.
	for gz in range(min_z, max_z + 1):
		var dz := (gz + 0.5) * CELL - center.z
		for gy in range(min_y, max_y + 1):
			var dy := (gy + 0.5) * CELL - center.y
			var left := reach * reach - dy * dy - dz * dz
			if left <= 0.0:
				continue
			var half := sqrt(left)
			var lo := maxi(0, int(floor((center.x - half) / CELL)))
			var hi := mini(xs - 1, int(ceil((center.x + half) / CELL)))
			var idx := lo + xs * gy + layer * gz
			for gx in range(lo, hi + 1):
				var mat := _grid[idx]
				var dmg := int(_damage[idx])
				idx += 1
				if mat == 0:
					continue
				var dist := Vector3((gx + 0.5) * CELL, (gy + 0.5) * CELL, (gz + 0.5) * CELL).distance_to(center)
				var limit := radius * VoxelMaterials.resistance(mat) * _damage_factor(dmg)
				if dist > limit * (0.86 + 0.28 * _rng.randf()):
					continue
				_take_cell(gx, gy, gz, positions, materials)

	return _result(positions, materials)


## Removes every cell inside a ball, whatever the material. The nuke uses this
## for the middle, where nothing may be left standing.
func destroy_sphere_hard(center: Vector3, radius: float, budget := 4000) -> Dictionary:
	var positions: Array[Vector3] = []
	var materials := PackedByteArray()
	if budget <= 0 or radius <= 0.0:
		return _result(positions, materials)
	var radius_sq := radius * radius
	var min_y := maxi(0, int(floor((center.y - radius) / CELL)))
	var max_y := mini(WORLD_CELLS.y - 1, int(ceil((center.y + radius) / CELL)))
	var min_z := maxi(0, int(floor((center.z - radius) / CELL)))
	var max_z := mini(WORLD_CELLS.z - 1, int(ceil((center.z + radius) / CELL)))
	var xs := WORLD_CELLS.x
	var layer := xs * WORLD_CELLS.y
	for gz in range(min_z, max_z + 1):
		if positions.size() >= budget:
			break
		var dz := (gz + 0.5) * CELL - center.z
		for gy in range(min_y, max_y + 1):
			if positions.size() >= budget:
				break
			var dy := (gy + 0.5) * CELL - center.y
			var left := radius_sq - dy * dy - dz * dz
			if left <= 0.0:
				continue
			var half := sqrt(left)
			var lo := maxi(0, int(floor((center.x - half) / CELL)))
			var hi := mini(xs - 1, int(ceil((center.x + half) / CELL)))
			var idx := lo + xs * gy + layer * gz
			for gx in range(lo, hi + 1):
				if positions.size() >= budget:
					break
				var mat := _grid[idx]
				idx += 1
				if mat == 0:
					continue
				var px := (gx + 0.5) * CELL - center.x
				var py := (gy + 0.5) * CELL - center.y
				var pz := (gz + 0.5) * CELL - center.z
				if px * px + py * py + pz * pz > radius_sq:
					continue
				_take_cell(gx, gy, gz, positions, materials)
	return _result(positions, materials)


## Removes a ring of cells between two radii. The nuke sends its shock out in
## shells over about 1.5 s; each call is one small batch, so the frame holds.
func destroy_shell(center: Vector3, inner: float, outer: float, budget := 700, ignore_resistance := false) -> Dictionary:
	var positions: Array[Vector3] = []
	var materials := PackedByteArray()
	if budget <= 0 or outer <= inner:
		return _result(positions, materials)
	var inner_sq := maxf(0.0, inner) * maxf(0.0, inner)
	var min_y := maxi(0, int(floor((center.y - outer) / CELL)))
	var max_y := mini(WORLD_CELLS.y - 1, int(ceil((center.y + outer) / CELL)))
	var min_z := maxi(0, int(floor((center.z - outer) / CELL)))
	var max_z := mini(WORLD_CELLS.z - 1, int(ceil((center.z + outer) / CELL)))
	var xs := WORLD_CELLS.x
	var layer := xs * WORLD_CELLS.y
	for gz in range(min_z, max_z + 1):
		if positions.size() >= budget:
			break
		var dz := (gz + 0.5) * CELL - center.z
		for gy in range(min_y, max_y + 1):
			if positions.size() >= budget:
				break
			var dy := (gy + 0.5) * CELL - center.y
			var left := outer * outer - dy * dy - dz * dz
			if left <= 0.0:
				continue
			var half := sqrt(left)
			var lo := maxi(0, int(floor((center.x - half) / CELL)))
			var hi := mini(xs - 1, int(ceil((center.x + half) / CELL)))
			var idx := lo + xs * gy + layer * gz
			for gx in range(lo, hi + 1):
				if positions.size() >= budget:
					break
				var mat := _grid[idx]
				var dmg := int(_damage[idx])
				idx += 1
				if mat == 0:
					continue
				var px := (gx + 0.5) * CELL - center.x
				var py := (gy + 0.5) * CELL - center.y
				var pz := (gz + 0.5) * CELL - center.z
				var dist_sq := px * px + py * py + pz * pz
				if dist_sq < inner_sq:
					continue
				var limit := outer
				if not ignore_resistance:
					limit *= VoxelMaterials.resistance(mat) * _damage_factor(dmg)
				if dist_sq > limit * limit:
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
				var dmg := damage_at_cell(gx, gy, gz)
				var p := _cell_pos(gx, gy, gz)
				var off := p - center
				if mat == VoxelMaterials.GLASS and off.length_squared() <= glass_sq:
					_take_cell(gx, gy, gz, positions, materials)
					continue
				var along := off.dot(n)
				if along > 0.35 or along < -depth:
					continue
				var limit := radius * _damage_factor(dmg) * (0.85 + 0.30 * _rng.randf())
				if off.length_squared() > limit * limit:
					continue
				_take_cell(gx, gy, gz, positions, materials)
	return _result(positions, materials)


## One hammer hit: a short cone that digs into the surface, plus thin cracks
## that run out from the contact point. All in one pass, so one hit is one
## small region and the cracks never become a wide bowl.
func destroy_impact(center: Vector3, normal: Vector3, radius: float, depth: float, chips := 5) -> Dictionary:
	var positions: Array[Vector3] = []
	var materials := PackedByteArray()
	var n := normal.normalized() if normal.length_squared() > 0.0001 else Vector3.UP
	var reach := radius * 2.3 + maxf(depth, 0.0) + 1.0
	var min_x := maxi(0, int(floor((center.x - reach) / CELL)))
	var max_x := mini(WORLD_CELLS.x - 1, int(ceil((center.x + reach) / CELL)))
	var min_y := maxi(0, int(floor((center.y - reach) / CELL)))
	var max_y := mini(WORLD_CELLS.y - 1, int(ceil((center.y + reach) / CELL)))
	var min_z := maxi(0, int(floor((center.z - reach) / CELL)))
	var max_z := mini(WORLD_CELLS.z - 1, int(ceil((center.z + reach) / CELL)))
	var tangent := n.cross(Vector3.UP)
	if tangent.length_squared() < 0.001:
		tangent = n.cross(Vector3.RIGHT)
	tangent = tangent.normalized()
	var bitangent := n.cross(tangent).normalized()
	var crack_root := maxf(radius * 1.05, 0.01)
	var crack_tip := radius * 2.1

	for gz in range(min_z, max_z + 1):
		for gy in range(min_y, max_y + 1):
			for gx in range(min_x, max_x + 1):
				var mat := cell_material(gx, gy, gz)
				if mat == 0:
					continue
				var dmg := damage_at_cell(gx, gy, gz)
				var off := _cell_pos(gx, gy, gz) - center
				var along := off.dot(n)
				if along > 0.25 or along < -depth:
					continue
				var perp_sq := maxf(0.0, off.length_squared() - along * along)
				var take := false
				if along >= -depth:
					var t := clampf((along + depth) / maxf(depth, 0.01), 0.0, 1.0)
					var cone := radius * _damage_factor(dmg) * (0.30 + 0.70 * t)
					if perp_sq <= cone * cone:
						take = true
				if not take and absf(along) <= 0.22 and perp_sq >= crack_root * crack_root and perp_sq <= crack_tip * crack_tip:
					var ang := atan2(off.dot(bitangent), off.dot(tangent))
					for i in chips:
						var target := TAU * float(i) / float(maxi(chips, 1))
						if absf(wrapf(ang - target, -PI, PI)) < 0.11:
							take = true
							break
				if take:
					_take_cell(gx, gy, gz, positions, materials)
	return _result(positions, materials)


## Removes every cell inside an axis-aligned box. The tunnel torpedo uses this
## for the wide chamber under a building, where a round hole would leave a rim
## that the support map can still bridge.
func destroy_box(box: AABB, budget := 4000) -> Dictionary:
	var positions: Array[Vector3] = []
	var materials := PackedByteArray()
	if budget <= 0 or box.size.x <= 0.0 or box.size.y <= 0.0 or box.size.z <= 0.0:
		return _result(positions, materials)
	var min_x := maxi(0, int(floor(box.position.x / CELL)))
	var max_x := mini(WORLD_CELLS.x - 1, int(floor((box.position.x + box.size.x) / CELL)))
	var min_y := maxi(0, int(floor(box.position.y / CELL)))
	var max_y := mini(WORLD_CELLS.y - 1, int(floor((box.position.y + box.size.y) / CELL)))
	var min_z := maxi(0, int(floor(box.position.z / CELL)))
	var max_z := mini(WORLD_CELLS.z - 1, int(floor((box.position.z + box.size.z) / CELL)))
	var xs := WORLD_CELLS.x
	var layer := xs * WORLD_CELLS.y
	for gz in range(min_z, max_z + 1):
		if positions.size() >= budget:
			break
		for gy in range(min_y, max_y + 1):
			if positions.size() >= budget:
				break
			var idx := xs * gy + layer * gz + min_x
			for gx in range(min_x, max_x + 1):
				if positions.size() >= budget:
					break
				if _grid[idx] != 0:
					_take_cell(gx, gy, gz, positions, materials)
				idx += 1
	return _result(positions, materials)


## Thin lines of force. The sonic gun sends one long line and the grenade
## sends a ring of short shrapnel lines. Glass near any line shatters even if
## the line itself goes past it.
func destroy_lines(center: Vector3, directions: Array[Vector3], length: float, radius: float, glass_radius: float, budget := 700) -> Dictionary:
	var positions: Array[Vector3] = []
	var materials := PackedByteArray()
	var dirs: Array[Vector3] = []
	for d in directions:
		if d.length_squared() > 0.0001:
			dirs.append(d.normalized())
	if dirs.is_empty() or length <= 0.0 or radius <= 0.0:
		return _result(positions, materials)
	var reach := maxf(length, glass_radius) + 1.0
	var min_x := maxi(0, int(floor((center.x - reach) / CELL)))
	var max_x := mini(WORLD_CELLS.x - 1, int(ceil((center.x + reach) / CELL)))
	var min_y := maxi(0, int(floor((center.y - reach) / CELL)))
	var max_y := mini(WORLD_CELLS.y - 1, int(ceil((center.y + reach) / CELL)))
	var min_z := maxi(0, int(floor((center.z - reach) / CELL)))
	var max_z := mini(WORLD_CELLS.z - 1, int(ceil((center.z + reach) / CELL)))
	var radius_sq := radius * radius
	var glass_sq := glass_radius * glass_radius

	for gz in range(min_z, max_z + 1):
		if positions.size() >= budget:
			break
		for gy in range(min_y, max_y + 1):
			if positions.size() >= budget:
				break
			for gx in range(min_x, max_x + 1):
				if positions.size() >= budget:
					break
				var mat := cell_material(gx, gy, gz)
				if mat == 0:
					continue
				var off := _cell_pos(gx, gy, gz) - center
				var take := false
				for d in dirs:
					var along := off.dot(d)
					if along < -radius or along > length:
						continue
					var perp_sq := maxf(0.0, off.length_squared() - along * along)
					if perp_sq <= radius_sq:
						take = true
						break
					if mat == VoxelMaterials.GLASS and perp_sq <= glass_sq:
						take = true
						break
				if take:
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
	var pass_start := Time.get_ticks_usec()
	_update_support(box_min, box_max)
	last_support_usec = Time.get_ticks_usec() - pass_start

	# Take the worst cells first: the heaviest, longest hang goes before the
	# edges do. A floor with a hole in the middle sags from the middle out, so
	# the rest of it is still hanging when the first batch falls. Severity goes
	# into eight buckets, because a sort of thousands of cells costs more than
	# the whole collapse pass should.
	var buckets: Array = []
	for _i in 8:
		buckets.append([])
	for gz in range(box_min.z, box_max.z + 1):
		for gy in range(box_min.y, box_max.y + 1):
			for gx in range(box_min.x, box_max.x + 1):
				var mat := cell_material(gx, gy, gz)
				if mat == 0:
					continue
				if is_supported_cell(gx, gy, gz):
					continue
				var hang := support_at_cell(gx, gy, gz)
				if hang == UNKNOWN:
					hang = MAX_SUPPORT
				var load := _load_above(gx, gy, gz)
				var sides := _support_sides(gx, gy, gz)
				var severity := hang * 2 + load * 3 + (0 if sides >= 2 else 18)
				var slot := clampi(severity / 12, 0, 7)
				buckets[slot].append({
					"cell": Vector3i(gx, gy, gz),
					"pos": _cell_pos(gx, gy, gz),
					"mat": mat,
				})
	var positions: Array[Vector3] = []
	var materials := PackedByteArray()
	var cells: Array[Vector3i] = []
	for bucket in range(7, -1, -1):
		for candidate in buckets[bucket]:
			if cells.size() >= max_cells:
				break
			cells.append(candidate["cell"])
			positions.append(candidate["pos"])
			materials.append(int(candidate["mat"]))
		if cells.size() >= max_cells:
			break

	last_collect_usec = Time.get_ticks_usec() - pass_start - last_support_usec
	var group_start := Time.get_ticks_usec()
	var groups := ChunkGrouping.group(cells, materials)
	last_group_usec = Time.get_ticks_usec() - group_start
	var bounds := _bounds_of(positions)
	for cell in cells:
		_remove_cell(cell.x, cell.y, cell.z)
	collapsed_total += cells.size()
	if cells.size() > 0:
		destroyed_total += cells.size()
		cells_destroyed.emit(destroyed_total)
	return {"groups": groups, "cells": cells.size(), "positions": positions, "materials": materials, "box": bounds}


## Adds a pull load to every solid cell in a sphere. Metal takes much more of
## it than concrete. The load is read by is_supported_cell(), so the normal
## collapse pass releases a frame that has been pulled too far from its base.
func add_pull_strain(centre: Vector3, radius: float, amount: float) -> int:
	if radius <= 0.0 or amount <= 0.0:
		return 0
	var min_x := maxi(0, int(floor((centre.x - radius) / CELL)))
	var max_x := mini(WORLD_CELLS.x - 1, int(ceil((centre.x + radius) / CELL)))
	var min_y := maxi(0, int(floor((centre.y - radius) / CELL)))
	var max_y := mini(WORLD_CELLS.y - 1, int(ceil((centre.y + radius) / CELL)))
	var min_z := maxi(0, int(floor((centre.z - radius) / CELL)))
	var max_z := mini(WORLD_CELLS.z - 1, int(ceil((centre.z + radius) / CELL)))
	var radius_sq := radius * radius
	var count := 0
	for gz in range(min_z, max_z + 1):
		for gy in range(min_y, max_y + 1):
			for gx in range(min_x, max_x + 1):
				var i := _idx(gx, gy, gz)
				if _grid[i] == 0:
					continue
				var off := _cell_pos(gx, gy, gz) - centre
				var dist_sq := off.length_squared()
				if dist_sq > radius_sq:
					continue
				var falloff := 1.0 - sqrt(dist_sq) / radius
				var factor := 2.2 if _grid[i] == VoxelMaterials.METAL else 0.35
				_strain[i] += amount * falloff * factor
				count += 1
	return count


func strain_at_cell(gx: int, gy: int, gz: int) -> float:
	if not in_bounds(gx, gy, gz):
		return 0.0
	return _strain[_idx(gx, gy, gz)]


## Crack level of one cell: 0 sound, 1 cracked, 2 badly cracked.
func damage_at_cell(gx: int, gy: int, gz: int) -> int:
	if not in_bounds(gx, gy, gz):
		return 0
	return int(_damage[_idx(gx, gy, gz)])


func damage_at(pos: Vector3) -> int:
	return damage_at_cell(int(floor(pos.x / CELL)), int(floor(pos.y / CELL)), int(floor(pos.z / CELL)))


## How much a crack widens the next blast: 1.0 for a sound cell, up to 1.3
## for a badly cracked one. Kept in one place so every carve path agrees.
func _damage_factor(level: int) -> float:
	return 1.0 + float(DAMAGE_BLAST[mini(MAX_DAMAGE, maxi(0, level))])


## Cells that carry a crack. The number only grows until RESET MAP.
func cracked_count() -> int:
	return _cracked_total


func _cell_pos(gx: int, gy: int, gz: int) -> Vector3:
	return Vector3((gx + 0.5) * CELL, (gy + 0.5) * CELL, (gz + 0.5) * CELL)


func _take_cell(gx: int, gy: int, gz: int, positions: Array[Vector3], materials: PackedByteArray) -> void:
	var mat := _remove_cell(gx, gy, gz)
	if mat == 0:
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
	var i := _idx(gx, gy, gz)
	_grid[i] = 0
	_damage[i] = 0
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


## Every cut leaves a cracked rim. The rim darkens, gives way sooner on the
## next hit and, when badly cracked, carries less span. The samples are spread
## over the removed cells, so a wide blast cracks its whole rim for a bounded
## cost instead of scanning every removed cell six times.
func _crack_rim(positions: Array[Vector3]) -> void:
	if positions.is_empty():
		return
	var samples := mini(positions.size(), 480)
	var step := maxi(1, int(ceil(float(positions.size()) / float(samples))))
	var fresh := {}
	for pi in range(0, positions.size(), step):
		var p: Vector3 = positions[pi]
		var gx0 := int(floor(p.x / CELL))
		var gy0 := int(floor(p.y / CELL))
		var gz0 := int(floor(p.z / CELL))
		for d in NEIGHBOURS:
			var gx: int = gx0 + d.x
			var gy: int = gy0 + d.y
			var gz: int = gz0 + d.z
			if not in_bounds(gx, gy, gz):
				continue
			var i := _idx(gx, gy, gz)
			if _grid[i] == 0 or int(_damage[i]) >= MAX_DAMAGE or fresh.has(i):
				continue
			fresh[i] = Vector3i(gx, gy, gz)
			if fresh.size() >= RIM_CRACK_MAX:
				break
		if fresh.size() >= RIM_CRACK_MAX:
			break
	if fresh.is_empty():
		return
	var sum := Vector3.ZERO
	for i in fresh:
		var c: Vector3i = fresh[i]
		var level := mini(MAX_DAMAGE, int(_damage[i]) + 1)
		_damage[i] = level
		if level == 1:
			_cracked_total += 1
		if _tint_queue.size() < TINT_QUEUE_MAX:
			_tint_queue.append(Vector4(c.x, c.y, c.z, level))
		sum += _cell_pos(c.x, c.y, c.z)
	if fresh.size() < RIM_DUST_MIN or _rim_dust_cooldown > 0.0:
		return
	_rim_dust_cooldown = RIM_DUST_COOLDOWN
	var scene := get_tree().current_scene
	if scene != null:
		BlastFX.spawn_dust_cloud(scene, sum / float(fresh.size()), clampf(0.4 + float(fresh.size()) * 0.0015, 0.4, 1.2))


func _result(positions: Array[Vector3], materials: PackedByteArray) -> Dictionary:
	var count := positions.size()
	if count > 0:
		_crack_rim(positions)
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
	_strain.fill(0.0)
	_damage.fill(0)
	_cracked_total = 0
	_rim_dust_cooldown = 0.0
	_tint_queue.clear()
	_tint_cursor = 0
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
