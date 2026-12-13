class_name ChunkGrouping
extends RefCounted

## Joins loose cells into pieces that keep their exact shape. A wall comes down
## as flat slabs with jagged edges, a floor as thin plates and a corner as a
## corner. Glass breaks into many small shards at once and wood splits into
## long splinters. A piece that lands hard breaks again by its own weak points:
## concrete cracks into a few flat pieces, wood splits along the grain, glass
## turns into a spray of small shards.

const CELL := 0.5
## One convex body holds at most this many cells, so every piece gets a real
## convex collider with a low point count.
const MAX_CELLS := 28
const WOOD_MAX := 6
const GLASS_MAX := 2

const DIRS := [
	Vector3i(1, 0, 0), Vector3i(-1, 0, 0),
	Vector3i(0, 1, 0), Vector3i(0, -1, 0),
	Vector3i(0, 0, 1), Vector3i(0, 0, -1),
]


static func group(cells: Array[Vector3i], materials: PackedByteArray) -> Array[Dictionary]:
	var groups: Array[Dictionary] = []
	if cells.is_empty():
		return groups
	var mat_of := {}
	for i in cells.size():
		mat_of[cells[i]] = int(materials[i]) if i < materials.size() else VoxelMaterials.CONCRETE

	var used := {}
	for i in cells.size():
		var start: Vector3i = cells[i]
		if used.has(start):
			continue
		var mat: int = int(mat_of[start])
		var piece: Array[Vector3i] = []
		if mat == VoxelMaterials.GLASS:
			piece = _shard(start, mat_of, used, mat)
		elif mat == VoxelMaterials.WOOD:
			piece = _splinter(start, mat_of, used, mat)
		else:
			piece = _slab(start, mat_of, used, mat)
		if piece.is_empty():
			piece = [start]
		for cell in piece:
			used[cell] = true
		groups.append(_make(piece, mat))
	return groups


## Breaks a piece by the weak points of its material. Concrete comes apart into
## a few flat pieces, brick into blocky chunks, wood into long splinters along
## the grain, glass into a spray of small shards and metal into two or three big
## bent pieces. The cell total never changes.
static func weak_split(piece: Dictionary, parts: int) -> Array[Dictionary]:
	var cells: Array = piece.get("cells", [])
	var mat := int(piece.get("material", VoxelMaterials.CONCRETE))
	var out: Array[Dictionary] = []
	if cells.size() < 2:
		return out
	var size: Vector3 = piece.get("size", Vector3.ONE * CELL)

	match mat:
		VoxelMaterials.GLASS:
			out = _shards(cells, mat, clampi(parts + 2, 6, 12))
		VoxelMaterials.WOOD:
			out = _splinters(cells, mat, clampi(parts, 2, 4))
		VoxelMaterials.CONCRETE:
			out = _flats(cells, mat, size)
		VoxelMaterials.METAL:
			out = _slices(cells, mat, _long_axis(size), clampi(parts, 2, 3))
		_:
			out = _slices(cells, mat, _long_axis(size), clampi(parts, 3, 6))

	if out.size() < 2:
		return split(piece, maxi(2, parts))
	return out


## Splits a piece into 2 to 8 smaller pieces along the longest axis. Kept for
## callers that want a plain cut; weak_split() is the material-aware version.
static func split(piece: Dictionary, parts: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var cells: Array = piece.get("cells", [])
	if cells.size() < 4 or parts < 2:
		return out
	var size: Vector3 = piece["size"]
	var mat := int(piece.get("material", VoxelMaterials.CONCRETE))
	return _slices(cells, mat, _long_axis(size), parts)


static func _long_axis(size: Vector3) -> int:
	if size.y > size.x and size.y >= size.z:
		return 1
	return 2 if size.z > size.x else 0


static func _axis(cell: Vector3i, axis: int) -> int:
	return cell.x if axis == 0 else (cell.y if axis == 1 else cell.z)


static func _axis_size(size: Vector3, axis: int) -> float:
	return size.x if axis == 0 else (size.y if axis == 1 else size.z)


## Contiguous cuts along one axis, for blocky chunks and big metal bends.
static func _slices(cells: Array, mat: int, axis: int, count: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if cells.size() < 2:
		return out
	var sorted := cells.duplicate()
	sorted.sort_custom(func(a: Vector3i, b: Vector3i) -> bool: return _axis(a, axis) < _axis(b, axis))
	var n := clampi(count, 2, sorted.size())
	var per := int(ceil(float(sorted.size()) / float(n)))
	var i := 0
	while i < sorted.size():
		var sub: Array[Vector3i] = []
		for k in range(i, mini(i + per, sorted.size())):
			sub.append(sorted[k])
		if not sub.is_empty():
			out.append(_make(sub, mat))
		i += per
	return out


## Concrete: cut across the two widest axes, so every piece stays flat and thin.
static func _flats(cells: Array, mat: int, size: Vector3) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if cells.size() < 4:
		return out
	var order := [0, 1, 2]
	var ext := [_axis_size(size, 0), _axis_size(size, 1), _axis_size(size, 2)]
	order.sort_custom(func(a: int, b: int) -> bool: return ext[a] > ext[b])
	var first := _halves(cells, order[0])
	for half in first:
		if half.is_empty():
			continue
		var second := _halves(half, order[1])
		for sub in second:
			if sub.is_empty():
				continue
			out.append(_make(sub, mat))
	if out.size() < 2:
		return []
	return out


static func _halves(cells: Array, axis: int) -> Array:
	if cells.size() < 2:
		return [cells]
	var sorted := cells.duplicate()
	sorted.sort_custom(func(a: Vector3i, b: Vector3i) -> bool: return _axis(a, axis) < _axis(b, axis))
	var cut := int(ceil(float(sorted.size()) / 2.0))
	var low: Array[Vector3i] = []
	var high: Array[Vector3i] = []
	for i in sorted.size():
		if i < cut:
			low.append(sorted[i])
		else:
			high.append(sorted[i])
	return [low, high]


## Wood: split into lanes across the grain, so each piece keeps its full length.
static func _splinters(cells: Array, mat: int, count: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if cells.size() < 2:
		return out
	var size := _size_of(cells)
	var grain := _long_axis(size)
	var cross := 0
	var cross_ext := -1.0
	for axis in 3:
		if axis == grain:
			continue
		var e := _axis_size(size, axis)
		if e > cross_ext:
			cross_ext = e
			cross = axis
	out = _slices(cells, mat, cross, count)
	if out.size() < 2:
		var other := 3 - grain - cross
		out = _slices(cells, mat, other, count)
	if out.size() < 2:
		out = _slices(cells, mat, grain, count)
	return out


## Glass: many small shards of one or two cells each.
static func _shards(cells: Array, mat: int, count: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if cells.is_empty():
		return out
	var n := clampi(count, 2, mini(12, cells.size()))
	var per := maxi(1, int(ceil(float(cells.size()) / float(n))))
	var i := 0
	while i < cells.size():
		var sub: Array[Vector3i] = []
		for k in range(i, mini(i + per, cells.size())):
			sub.append(cells[k])
		if not sub.is_empty():
			out.append(_make(sub, mat))
		i += per
	return out


static func _size_of(cells: Array) -> Vector3:
	var lo: Vector3i = cells[0]
	var hi: Vector3i = cells[0]
	for cell in cells:
		lo = Vector3i(mini(lo.x, cell.x), mini(lo.y, cell.y), mini(lo.z, cell.z))
		hi = Vector3i(maxi(hi.x, cell.x), maxi(hi.y, cell.y), maxi(hi.z, cell.z))
	return Vector3(hi - lo + Vector3i.ONE) * CELL


static func _slab(start: Vector3i, mat_of: Dictionary, used: Dictionary, mat: int) -> Array[Vector3i]:
	var piece: Array[Vector3i] = []
	var queued := {start: true}
	var queue: Array[Vector3i] = [start]
	while not queue.is_empty() and piece.size() < MAX_CELLS:
		var cell: Vector3i = queue.pop_front()
		piece.append(cell)
		for dir in DIRS:
			var next: Vector3i = cell + dir
			if queued.has(next) or used.has(next):
				continue
			if int(mat_of.get(next, 0)) != mat:
				continue
			queued[next] = true
			queue.append(next)
	return piece


## Grows one cell thick and several cells long along the axis with the most
## neighbours, which reads as a splinter instead of a cube.
static func _splinter(start: Vector3i, mat_of: Dictionary, used: Dictionary, mat: int) -> Array[Vector3i]:
	var best_axis := 0
	var best_run := 0
	for axis in 3:
		var run := 1
		for sign in [1, -1]:
			var probe := start
			for step in 5:
				probe = _step(probe, axis, sign)
				if int(mat_of.get(probe, 0)) == mat:
					run += 1
				else:
					break
		if run > best_run:
			best_run = run
			best_axis = axis
	var piece: Array[Vector3i] = [start]
	for sign in [1, -1]:
		var cell := start
		for step in WOOD_MAX:
			cell = _step(cell, best_axis, sign)
			if int(mat_of.get(cell, 0)) == mat and not used.has(cell) and piece.size() < WOOD_MAX:
				piece.append(cell)
			else:
				break
	return piece


## Glass comes out as short shards of one or two cells, never a whole pane.
static func _shard(start: Vector3i, mat_of: Dictionary, used: Dictionary, mat: int) -> Array[Vector3i]:
	var piece: Array[Vector3i] = [start]
	for dir in DIRS:
		if piece.size() >= GLASS_MAX:
			break
		var next: Vector3i = start + dir
		if used.has(next):
			continue
		if int(mat_of.get(next, 0)) != mat:
			continue
		piece.append(next)
	return piece


static func _step(cell: Vector3i, axis: int, sign: int) -> Vector3i:
	match axis:
		0:
			return Vector3i(cell.x + sign, cell.y, cell.z)
		1:
			return Vector3i(cell.x, cell.y + sign, cell.z)
		_:
			return Vector3i(cell.x, cell.y, cell.z + sign)


static func _make(cells: Array, mat: int) -> Dictionary:
	var lo: Vector3i = cells[0]
	var hi: Vector3i = cells[0]
	for cell in cells:
		lo = Vector3i(mini(lo.x, cell.x), mini(lo.y, cell.y), mini(lo.z, cell.z))
		hi = Vector3i(maxi(hi.x, cell.x), maxi(hi.y, cell.y), maxi(hi.z, cell.z))
	var size := Vector3(hi - lo + Vector3i.ONE) * CELL
	var center := Vector3(lo) * CELL + size * 0.5
	var typed: Array[Vector3i] = []
	for cell in cells:
		typed.append(cell)
	return {
		"center": center,
		"size": size,
		"material": mat,
		"count": typed.size(),
		"cells": typed,
	}
