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
const WOOD_MAX := 8
const GLASS_MAX := 2
const ASPHALT_SLAB_MAX := 18
const CONCRETE_PRIMARY_MAX := 14
## Large metal panels come out as two or three wide strips on the first hit.
const METAL_STRIP_MIN := 10
## Brick pieces stay small: at most two mortar-aligned bricks (four cells).
const BRICK_PACK_CELLS := 4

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
		match mat:
			VoxelMaterials.GLASS:
				piece = _shard(start, mat_of, used, mat)
			VoxelMaterials.WOOD:
				piece = _splinter(start, mat_of, used, mat)
			VoxelMaterials.BRICK:
				piece = _brick_pack(start, mat_of, used, mat)
			VoxelMaterials.ASPHALT:
				piece = _asphalt_slab(start, mat_of, used, mat)
			_:
				piece = _slab(start, mat_of, used, mat)
		if piece.is_empty():
			piece = [start]
		for cell in piece:
			used[cell] = true
		# The material must read on the first break as well: concrete comes
		# out as a few flat slabs, metal as a few wide bent strips, and a road
		# slab carries its lip straight away instead of waiting for a second
		# impact.
		if mat == VoxelMaterials.METAL and piece.size() >= METAL_STRIP_MIN:
			var strip_count := 2 if piece.size() <= 16 else 3
			var strips := _lanes(piece, mat, strip_count)
			if strips.size() >= 2:
				for sub in strips:
					groups.append(sub)
				continue
		if mat == VoxelMaterials.CONCRETE and piece.size() > CONCRETE_PRIMARY_MAX and not _flat_concrete_slab(piece):
			# Two big flat slabs on the first hit, not four small ones. This
			# keeps the flat look while cutting how many bodies a collapse makes.
			# A thin horizontal floor slab stays whole (piece 19).
			var wide_axis := _long_axis(_size_of(piece))
			var halves := _halves(piece, wide_axis)
			if halves.size() >= 2 and not (halves[0] as Array).is_empty() and not (halves[1] as Array).is_empty():
				for sub in halves:
					groups.append(_make(sub, mat))
				continue
		elif mat == VoxelMaterials.ASPHALT:
			var lips := _road_lips(piece, mat)
			if lips.size() >= 2:
				for sub in lips:
					groups.append(sub)
				continue
		elif mat == VoxelMaterials.WOOD and piece.size() >= 4:
			# Piece 19: a thin wood member snaps at the middle, and planks fall
			# as long strips along the grain instead of one square block.
			var wsize := _size_of(piece)
			var dims := [wsize.x, wsize.y, wsize.z]
			var long_a := 0
			for ax in range(1, 3):
				if dims[ax] > dims[long_a]:
					long_a = ax
			var short_d := 1.0e9
			for ax in 3:
				if ax != long_a and dims[ax] > 0.01:
					short_d = minf(short_d, dims[ax])
			if short_d < 1.0e8 and dims[long_a] >= short_d * 2.5:
				var halves := _halves(piece, long_a)
				if halves.size() >= 2 and not (halves[0] as Array).is_empty() and not (halves[1] as Array).is_empty():
					for sub in halves:
						groups.append(_make(sub, mat))
					continue
		groups.append(_make(piece, mat))
	return groups


## Breaks a piece by the weak points of its material. Concrete comes apart into
## a few flat pieces, brick into blocky chunks, wood into long splinters along
## the grain, glass into a spray of small shards and metal into two or three big
## bent pieces. The cell total never changes.
static func _flat_concrete_slab(piece: Array) -> bool:
	var s := _size_of(piece)
	return s.y <= CELL * 1.15 and s.x >= CELL * 2.5 and s.z >= CELL * 2.5


static func weak_split(piece: Dictionary, parts: int) -> Array[Dictionary]:
	var cells: Array = piece.get("cells", [])
	var mat := int(piece.get("material", VoxelMaterials.CONCRETE))
	var out: Array[Dictionary] = []
	if cells.size() < 2:
		return out
	var size: Vector3 = piece.get("size", Vector3.ONE * CELL)

	match mat:
		VoxelMaterials.GLASS:
			out = _shards(cells, mat, clampi(parts + 4, 6, 14))
		VoxelMaterials.WOOD:
			# A thin member snaps at the middle first; a thick one splinters
			# along the grain.
			var wdims := [size.x, size.y, size.z]
			var wlong := 0
			for ax in range(1, 3):
				if wdims[ax] > wdims[wlong]:
					wlong = ax
			var wshort := 1.0e9
			for ax in 3:
				if ax != wlong and wdims[ax] > 0.01:
					wshort = minf(wshort, wdims[ax])
			if wshort < 1.0e8 and wdims[wlong] >= wshort * 2.5:
				var wh: Array = _halves(cells, wlong)
				if wh.size() >= 2:
					for h in wh:
						out.append(_make(h, mat))
				else:
					out = _splinters(cells, mat, clampi(parts, 2, 4))
			else:
				out = _splinters(cells, mat, clampi(parts, 2, 4))
		VoxelMaterials.BRICK:
			out = _brick_split(cells, mat)
		VoxelMaterials.CONCRETE:
			out = _flats(cells, mat, size)
		VoxelMaterials.METAL:
			out = _lanes(cells, mat, clampi(parts, 2, 3))
		VoxelMaterials.ASPHALT:
			out = _road_lips(cells, mat)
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
	return _lanes(cells, mat, count)


## Long strips along the grain or the longest axis. Wood uses this for
## splinters and metal uses it for torn, bent strips instead of crumbs.
static func _lanes(cells: Array, mat: int, count: int) -> Array[Dictionary]:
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


## Glass: many thin shards of one or two cells each. Adjacent cells pair into
## a sliver first; when more shards are asked for, pairs split into halves.
static func _shards(cells: Array, mat: int, count: int) -> Array[Dictionary]:
	var units: Array = []
	var left := {}
	for cell in cells:
		left[cell] = true
	var order: Array = cells.duplicate()
	order.sort_custom(func(a: Vector3i, b: Vector3i) -> bool:
		return a.x * 131 + a.y * 17 + a.z < b.x * 131 + b.y * 17 + b.z)
	for cell in order:
		if not left.has(cell):
			continue
		left.erase(cell)
		var pair: Array[Vector3i] = [cell]
		for dir in DIRS:
			var next: Vector3i = cell + dir
			if left.has(next):
				left.erase(next)
				pair.append(next)
				break
		units.append(pair)
	var want := clampi(count, 2, 16)
	while units.size() < want:
		var split_at := -1
		for i in units.size():
			if (units[i] as Array).size() >= 2:
				split_at = i
				break
		if split_at < 0:
			break
		var pair: Array = units[split_at]
		units.remove_at(split_at)
		units.append([pair[0]])
		units.append([pair[1]])
	var out: Array[Dictionary] = []
	for unit in units:
		out.append(_make(unit, mat))
	if out.size() > 18:
		# Keep the count bounded for a very big pane. Merge the tail cells into
		# the last shard; the cell total stays exact.
		var tail: Array[Vector3i] = []
		for i in range(17, out.size()):
			for c in out[i]["cells"]:
				tail.append(c)
		out.resize(17)
		if not tail.is_empty():
			var last: Array[Vector3i] = out[16]["cells"].duplicate()
			last.append_array(tail)
			out[16] = _make(last, mat)
	return out


## Horizontal axis a wall or slab runs along, found from nearby cells.
static func _wall_axis(cell: Vector3i, mat_of: Dictionary, mat: int) -> int:
	var along_x := 0
	var along_z := 0
	for step in range(1, 5):
		for sign in [1, -1]:
			if int(mat_of.get(cell + Vector3i(step * sign, 0, 0), 0)) == mat:
				along_x += 1
			if int(mat_of.get(cell + Vector3i(0, 0, step * sign), 0)) == mat:
				along_z += 1
	return 0 if along_x >= along_z else 2


## One mortar-aligned brick unit: two cells long (a whole brick) or one cell
## (a half brick at a broken edge). Running bond shifts odd rows by one cell.
static func _brick_unit(q: int, row: int, cross: int, axis: int, mat_of: Dictionary, used: Dictionary, mat: int) -> Array[Vector3i]:
	var shift := row & 1
	var a0 := 2 * q - shift
	var cells: Array[Vector3i] = []
	for da in 2:
		var a := a0 + da
		var cell := Vector3i(a, row, cross) if axis == 0 else Vector3i(cross, row, a)
		if int(mat_of.get(cell, 0)) == mat and not used.has(cell):
			cells.append(cell)
	return cells


## Brick: gather up to two mortar-aligned bricks into one small piece,
## so a hit sends out two-brick clusters and half bricks instead of one big
## panel. This keeps the brick look while holding the body count down.
static func _brick_pack(start: Vector3i, mat_of: Dictionary, used: Dictionary, mat: int) -> Array[Vector3i]:
	var axis := _wall_axis(start, mat_of, mat)
	var cross_coord := start.z if axis == 0 else start.x
	var shift := start.y & 1
	var a := _axis(start, axis)
	var start_q := int(floor(float(a + shift) / 2.0))
	var start_key := Vector3i(start_q, start.y, cross_coord)
	var out: Array[Vector3i] = []
	var seen := {start_key: true}
	var queue: Array[Vector3i] = [start_key]
	while not queue.is_empty() and out.size() < BRICK_PACK_CELLS:
		var key: Vector3i = queue.pop_front()
		var unit := _brick_unit(key.x, key.y, key.z, axis, mat_of, used, mat)
		if unit.is_empty():
			continue
		if not out.is_empty() and out.size() + unit.size() > BRICK_PACK_CELLS:
			continue
		for cell in unit:
			if not out.has(cell):
				out.append(cell)
		if out.size() >= BRICK_PACK_CELLS:
			break
		# Follow the mortar lattice: next brick along the row, then the row
		# above and below at the offset that fits the running bond.
		for next in [
			Vector3i(key.x + 1, key.y, key.z), Vector3i(key.x - 1, key.y, key.z),
			Vector3i(key.x, key.y + 1, key.z), Vector3i(key.x, key.y - 1, key.z),
		]:
			if seen.has(next):
				continue
			seen[next] = true
			queue.append(next)
	if out.is_empty():
		out = [start]
	return out


## Road: a thin horizontal slab of asphalt. The crater edge stays jagged and
## the split below curls a lip strip off the edge.
static func _asphalt_slab(start: Vector3i, mat_of: Dictionary, used: Dictionary, mat: int) -> Array[Vector3i]:
	var piece: Array[Vector3i] = []
	var queued := {start: true}
	var queue: Array[Vector3i] = [start]
	while not queue.is_empty() and piece.size() < ASPHALT_SLAB_MAX:
		var cell: Vector3i = queue.pop_front()
		piece.append(cell)
		for dir in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]:
			var next: Vector3i = cell + dir
			if queued.has(next) or used.has(next):
				continue
			if next.y != start.y:
				continue
			if int(mat_of.get(next, 0)) != mat:
				continue
			queued[next] = true
			queue.append(next)
	if piece.is_empty():
		piece.append(start)
	return piece


## Brick: break the pack along its mortar joints into whole bricks and a few
## half bricks. No piece is bigger than two cells.
static func _brick_split(cells: Array, mat: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if cells.size() < 2:
		return out
	var axis := _wall_axis(cells[0], _mat_map(cells, mat), mat)
	var units := {}
	var order: Array = cells.duplicate()
	order.sort_custom(func(a: Vector3i, b: Vector3i) -> bool:
		if a.y != b.y:
			return a.y < b.y
		return _axis(a, axis) < _axis(b, axis))
	for item in order:
		var cell: Vector3i = item
		var shift: int = cell.y & 1
		var q: int = int(floor(float(_axis(cell, axis) + shift) / 2.0))
		var key := Vector3i(q, cell.y, cell.z if axis == 0 else cell.x)
		if not units.has(key):
			units[key] = []
		(units[key] as Array).append(cell)
	var keys: Array = units.keys()
	keys.sort_custom(func(a: Vector3i, b: Vector3i) -> bool:
		if a.y != b.y:
			return a.y < b.y
		return a.x < b.x)
	var pieces: Array = []
	for k in keys:
		var unit: Array = units[k]
		if unit.size() > 2:
			for i in range(0, unit.size(), 2):
				pieces.append(unit.slice(i, mini(i + 2, unit.size())))
		else:
			pieces.append(unit)
	# Make sure a broken brick pack shows whole bricks and half bricks.
	var has_half := false
	var has_whole := false
	for piece in pieces:
		if piece.size() == 1:
			has_half = true
		elif piece.size() == 2:
			has_whole = true
	if has_whole and not has_half:
		for i in pieces.size():
			if (pieces[i] as Array).size() == 2:
				var pair: Array = pieces[i]
				pieces[i] = [pair[0]]
				pieces.append([pair[1]])
				break
	for piece in pieces:
		if piece.size() > 0:
			out.append(_make(piece, mat))
	return out


## Road: keep one wide slab and peel a narrow edge strip off it as the lip.
static func _road_lips(cells: Array, mat: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if cells.size() < 4:
		return _slices(cells, mat, _long_axis(_size_of(cells)), 2)
	var size := _size_of(cells)
	var long_axis := 0 if size.x >= size.z else 2
	var cross_axis := 2 if long_axis == 0 else 0
	var sorted: Array = cells.duplicate()
	sorted.sort_custom(func(a: Vector3i, b: Vector3i) -> bool:
		return _axis(a, cross_axis) < _axis(b, cross_axis))
	var edge_value := _axis(sorted[0], cross_axis)
	# A lip is a small curled edge, never half of a small slab.
	var lip_cap := clampi(int(floor(float(cells.size()) * 0.25)), 1, 3)
	var lip: Array[Vector3i] = []
	var rest: Array[Vector3i] = []
	for cell in sorted:
		if _axis(cell, cross_axis) == edge_value and lip.size() < lip_cap:
			lip.append(cell)
		else:
			rest.append(cell)
	if lip.is_empty() or rest.is_empty():
		return _slices(cells, mat, long_axis, 2)
	out.append(_make(rest, mat))
	out.append(_make(lip, mat))
	if rest.size() >= 10:
		# A second, shorter edge break keeps the lip look from being a clean cut.
		var sorted2: Array = rest.duplicate()
		sorted2.sort_custom(func(a: Vector3i, b: Vector3i) -> bool:
			return _axis(a, long_axis) > _axis(b, long_axis))
		var corner: Array[Vector3i] = []
		while corner.size() < 2 and not sorted2.is_empty():
			corner.append(sorted2.pop_front())
		if corner.size() >= 2 and rest.size() - corner.size() >= 2:
			var main: Array[Vector3i] = []
			for c in rest:
				if not corner.has(c):
					main.append(c)
			out.clear()
			out.append(_make(main, mat))
			out.append(_make(lip, mat))
			out.append(_make(corner, mat))
	return out


static func _mat_map(cells: Array, mat: int) -> Dictionary:
	var out := {}
	for c in cells:
		out[c] = mat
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
