class_name ChunkGrouping
extends RefCounted

## Joins loose cells into pieces that keep their exact shape. A wall comes down
## as flat slabs with jagged edges, a floor as thin plates and a corner as a
## corner. Glass breaks into many small shards at once and wood splits into
## long splinters.

const CELL := 0.5
const MAX_CELLS := 44
const WOOD_MAX := 6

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
			piece = [start]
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


## Splits a piece into 3 to 8 smaller pieces that keep their own shape. The cut
## runs along the longest axis, so a slab breaks into smaller slabs.
static func split(piece: Dictionary, parts: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var cells: Array = piece.get("cells", [])
	if cells.size() < 4 or parts < 2:
		return out
	var size: Vector3 = piece["size"]
	var axis := 0
	if size.y > size.x and size.y >= size.z:
		axis = 1
	elif size.z > size.x:
		axis = 2
	var sorted := cells.duplicate()
	sorted.sort_custom(func(a: Vector3i, b: Vector3i) -> bool: return _axis(a, axis) < _axis(b, axis))
	var per := int(ceil(float(sorted.size()) / float(parts)))
	var mat := int(piece.get("material", VoxelMaterials.CONCRETE))
	var i := 0
	while i < sorted.size():
		var sub: Array[Vector3i] = []
		for k in range(i, mini(i + per, sorted.size())):
			sub.append(sorted[k])
		if not sub.is_empty():
			out.append(_make(sub, mat))
		i += per
	return out


static func _axis(cell: Vector3i, axis: int) -> int:
	return cell.x if axis == 0 else (cell.y if axis == 1 else cell.z)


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


static func _step(cell: Vector3i, axis: int, sign: int) -> Vector3i:
	match axis:
		0:
			return Vector3i(cell.x + sign, cell.y, cell.z)
		1:
			return Vector3i(cell.x, cell.y + sign, cell.z)
		_:
			return Vector3i(cell.x, cell.y, cell.z + sign)


static func _make(piece: Array[Vector3i], mat: int) -> Dictionary:
	var lo: Vector3i = piece[0]
	var hi: Vector3i = piece[0]
	for cell in piece:
		lo = Vector3i(mini(lo.x, cell.x), mini(lo.y, cell.y), mini(lo.z, cell.z))
		hi = Vector3i(maxi(hi.x, cell.x), maxi(hi.y, cell.y), maxi(hi.z, cell.z))
	var size := Vector3(hi - lo + Vector3i.ONE) * CELL
	var center := Vector3(lo) * CELL + size * 0.5
	return {
		"center": center,
		"size": size,
		"material": mat,
		"count": piece.size(),
		"cells": piece,
	}
