class_name VoxelChunk
extends Node3D

## Lowest set bit -> field index for material/damage bit masks.
const BIT_POS := {2: 1, 4: 2, 8: 3, 16: 4, 32: 5, 64: 6}

## Packed count steps and fields, indexed by material id (1..6) or damage
## level (1..2). Row words hold 7-bit material counts then 7-bit damage counts;
## block words hold 4-bit fields. Masks clear a bit only when its field hits 0.
const MAT_BIT := [0, 2, 4, 8, 16, 32, 64]
const DMG_BIT := [0, 2, 4]
const BLK_MAT_STEP := [0, 1, 16, 256, 4096, 65536, 1048576]
const BLK_MAT_FIELD := [0, 15, 240, 3840, 61440, 983040, 15728640]
const BLK_DMG_STEP := [0, 16777216, 268435456]
const BLK_DMG_FIELD := [0, 251658240, 4026531840]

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
## Damage look per cell (piece 7). Everything lives on the real cell and is
## written into the MultiMesh instance data, so there are no decals and no
## extra nodes.
##   raw_time  - game time when the break last exposed a raw face on this cell
##   raw       - 6-bit mask of which faces point into a removed cell
##               (bit 0 +X, 1 -X, 2 +Y, 3 -Y, 4 +Z, 5 -Z)
##   damage    - crack level 0..2, mirrors VoxelWorld._damage for drawing
##   scorch    - blast soot 0..255
##   wet       - extra road wetness 0..255
##   dust      - dust film 0..255
##   char      - fire char stage 0 (sound), 1 (brown), 2 (black)
var raw_time := PackedFloat32Array()
var damage := PackedByteArray()
var scorch := PackedByteArray()
var wet := PackedByteArray()
var dust := PackedByteArray()
var char_stage := PackedByteArray()
## Cells waiting for their raw colour. A nuke can expose thousands at once, so
## the write is spread over frames like the collision tiles.
var _raw_queue := PackedInt32Array()
## Shared shader clock and detail level (set once a frame by VoxelWorld).
static var look_time := 0.0
static var look_quality := 0

var _mm: MultiMesh
var _mmi: MultiMeshInstance3D
var _visible := 0
var _capacity := 0
## Piece 16: total allocated instances. Removed cells hide their instance with
## a zero transform instead of swap-removing, so live count and instance count
## differ until reset.
var _inst_total := 0
static var _hidden_xform := Transform3D(Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO), Vector3.ZERO)
var _cell_to_inst := PackedInt32Array()

var _tile_bodies: Array[StaticBody3D] = []
var _dirty_tiles := {}
var _damaged_tiles := {}
## Piece 11: tiles restored by reset_map. They go through the same one-tile
## per frame flush as gameplay tiles, and their spare collision shapes are
## freed once the tile is back to its pristine box count.
var _reset_tiles := {}
## Solid-cell count per (y, z) row and an 8-bit solid mask per 8-cell X
## block. A big sphere carve uses them to skip empty air instead of walking
## every ball cell.
var _row_counts := PackedByteArray()
var _block_masks := PackedByteArray()
## Piece 16: bit y is set when the (y, z) row still has a solid cell. The
## blast scan uses it to skip air rows without a square root or row loop.
var _solid_rows := PackedInt64Array()
var _initial_solid_rows := PackedInt64Array()
## Piece 16: material bit mask per 8-cell block (bit mat). Lets the blast
## scan reject a whole block by its largest material limit.
var _block_mats := PackedByteArray()
var _initial_block_mats := PackedByteArray()
## Piece 16: damage bits per 8-cell block (bit level). Zero means the block
## has only undamaged cells, so the blast can use the smaller damage 0 limit.
var _block_dmg := PackedByteArray()
## Piece 16: material bit mask and damage bits per (y, z) row.
var _row_mats := PackedInt32Array()
var _row_dmg := PackedByteArray()
var _initial_row_mats := PackedInt32Array()
## Piece 17: exact block counts behind the block mask bits, packed 4 bits per
## material (1..6) and 4 bits per damage level (1..2) in one 32-bit word per
## 8-cell block. Row material/damage masks clear a bit when the last block in
## the row loses it. Row material bitsets hold one 64-bit x mask per material
## and row so a blast can carve clean rows by material x range.
var _block_pack := PackedInt32Array()
var _initial_block_pack := PackedInt32Array()
var _row_bits := PackedInt64Array()
var _initial_row_bits := PackedInt64Array()
## Piece 15: pristine copies so reset_map copies instead of scanning and
## rewriting every instance.
var _initial_row_counts := PackedByteArray()
var _initial_block_masks := PackedByteArray()
var _initial_cell_to_inst := PackedInt32Array()
var _initial_mm_buffer := PackedFloat32Array()

## Piece 15 lookup tables for remove_cells_bulk: no integer divides in the
## per-cell loop.
static var _row_tile := PackedInt32Array()
static var _row_ypos := PackedFloat32Array()
static var _row_zpos := PackedFloat32Array()
static var _xpos := PackedFloat32Array()


static func _ensure_tables() -> void:
	if _row_tile.size() == 3072:
		return
	_row_tile.resize(3072)
	_row_ypos.resize(3072)
	_row_zpos.resize(3072)
	_xpos.resize(64)
	for x in 64:
		_xpos[x] = (x + 0.5) * CELL
	for z in 64:
		var zpos := (z + 0.5) * CELL
		for y in 48:
			var row := z * 48 + y
			var band := y >> 3
			if band > 5:
				band = 5
			_row_tile[row] = (band << 6) + ((z >> 3) << 3)
			_row_ypos[row] = (y + 0.5) * CELL
			_row_zpos[row] = zpos


func setup(index: Vector2i, cell_data: PackedByteArray) -> void:
	chunk_index = index
	cells = cell_data
	_initial = cell_data.duplicate()
	_ensure_tables()
	_alloc_look()
	_build_occupancy()
	name = "Chunk_%d_%d" % [index.x, index.y]
	position = Vector3(index.x * SIZE.x * CELL, 0.0, index.y * SIZE.z * CELL)
	_build_visuals()
	_build_collision()
	_initial_row_counts = _row_counts.duplicate()
	_initial_row_mats = _row_mats.duplicate()
	_initial_block_masks = _block_masks.duplicate()
	_initial_block_mats = _block_mats.duplicate()
	_initial_block_pack = _block_pack.duplicate()
	_initial_row_bits = _row_bits.duplicate()
	_initial_solid_rows = _solid_rows.duplicate()
	_initial_cell_to_inst = _cell_to_inst.duplicate()
	_initial_mm_buffer = _mm.buffer


func _build_occupancy() -> void:
	_row_counts.resize(48 * 64)
	_row_counts.fill(0)
	_row_mats.resize(48 * 64)
	_row_mats.fill(0)
	_row_dmg.resize(48 * 64)
	_row_dmg.fill(0)
	_block_masks.resize(48 * 64 * 8)
	_block_masks.fill(0)
	_block_mats.resize(48 * 64 * 8)
	_block_mats.fill(0)
	_block_dmg.resize(48 * 64 * 8)
	_block_dmg.fill(0)
	_block_pack.resize(48 * 64 * 8)
	_block_pack.fill(0)
	_row_bits.resize(7 * 48 * 64)
	_row_bits.fill(0)
	_solid_rows.resize(64)
	_solid_rows.fill(0)
	for z in 64:
		var zoff := z * 3072
		var zrow := z * 48
		var zmask := 0
		for y in 48:
			var row := zrow + y
			var base := zoff + (y << 6)
			var count := 0
			var bbase := row << 3
			var rmats := 0
			for x in 64:
				var m: int = cells[base + x]
				if m != 0:
					count += 1
					rmats = rmats | (1 << m)
					var bi := bbase + (x >> 3)
					_block_masks[bi] = _block_masks[bi] | (1 << (x & 7))
					_block_mats[bi] = _block_mats[bi] | (1 << m)
					_block_pack[bi] = _block_pack[bi] + (1 << ((m - 1) * 4))
					_row_bits[m * 3072 + row] = _row_bits[m * 3072 + row] | (1 << x)
			_row_counts[row] = count
			_row_mats[row] = rmats
			if count > 0:
				zmask |= 1 << y
		_solid_rows[z] = zmask


func _alloc_look() -> void:
	var n := cells.size()
	raw.resize(n)
	raw.fill(0)
	raw_time.resize(n)
	raw_time.fill(0.0)
	damage.resize(n)
	damage.fill(0)
	scorch.resize(n)
	scorch.fill(0)
	wet.resize(n)
	wet.fill(0)
	dust.resize(n)
	dust.fill(0)
	char_stage.resize(n)
	char_stage.fill(0)


## Fast clock write (no shader call): raw break timestamps use this every frame.
static func set_look_clock(seconds: float) -> void:
	look_time = seconds


## Shader uniform update. The world calls this about 20 times a second instead
## of every frame: the fade runs over 8 s, so 50 ms steps are smooth enough
## and MultiMesh material updates stay off the per-frame path.
static func set_look_shader(seconds: float, quality: int) -> void:
	look_time = seconds
	look_quality = quality
	if _cube_material != null:
		FrameProfiler.enter("shader_writes")
		_cube_material.set_shader_parameter("game_time", seconds)
		_cube_material.set_shader_parameter("detail", float(quality))
		FrameProfiler.leave()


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
## dmg_level is the world damage level (0-2) of the cell before removal, so
## the row and block damage masks stay exact.
func clear_global_cell(gx: int, gy: int, gz: int, dmg_level := 0) -> int:
	var lx := gx - (chunk_index.x << 6)
	var lz := gz - (chunk_index.y << 6)
	if lx < 0 or lz < 0 or lx >= 64 or lz >= 64 or gy < 0 or gy >= 48:
		return 0
	var ci := lx + (gy << 6) + lz * 3072
	var mat := cells[ci]
	if mat == 0:
		return 0
	cells[ci] = 0
	var row := gy + lz * 48
	var rc := _row_counts[row] - 1
	_row_counts[row] = rc
	_row_bits[mat * 3072 + row] = _row_bits[mat * 3072 + row] & ~(1 << lx)
	var bi := (row << 3) + (lx >> 3)
	var rh := row << 3
	var matbit: int = MAT_BIT[mat]
	if rc == 0:
		_solid_rows[lz] = _solid_rows[lz] & ~(1 << gy)
		_row_mats[row] = 0
		_row_dmg[row] = 0
	var bm := _block_masks[bi] & ~(1 << (lx & 7))
	_block_masks[bi] = bm
	if bm == 0:
		var oldm: int = _block_mats[bi]
		var oldd: int = _block_dmg[bi]
		_block_pack[bi] = 0
		_block_mats[bi] = 0
		_block_dmg[bi] = 0
		if rc > 0:
			var mm: int = oldm
			while mm != 0:
				var mb := mm & -mm
				if (_row_mats[row] & mb) != 0:
					var still := false
					for b in 8:
						if (_block_mats[rh + b] & mb) != 0:
							still = true
							break
					if not still:
						_row_mats[row] = _row_mats[row] & ~mb
				mm &= mm - 1
			var dd: int = oldd
			while dd != 0:
				var db := dd & -dd
				if (_row_dmg[row] & db) != 0:
					var still_d := false
					for b in 8:
						if (_block_dmg[rh + b] & db) != 0:
							still_d = true
							break
					if not still_d:
						_row_dmg[row] = _row_dmg[row] & ~db
				dd &= dd - 1
	else:
		var bp: int = _block_pack[bi] - int(BLK_MAT_STEP[mat])
		if dmg_level > 0 and dmg_level <= 2:
			var dmgbit: int = DMG_BIT[dmg_level]
			bp -= int(BLK_DMG_STEP[dmg_level])
			if (bp & int(BLK_DMG_FIELD[dmg_level])) == 0:
				_block_dmg[bi] = _block_dmg[bi] & ~dmgbit
				if rc > 0 and (_row_dmg[row] & dmgbit) != 0:
					var still_d2 := false
					for b in 8:
						if (_block_dmg[rh + b] & dmgbit) != 0:
							still_d2 = true
							break
					if not still_d2:
						_row_dmg[row] = _row_dmg[row] & ~dmgbit
		_block_pack[bi] = bp
		if (bp & int(BLK_MAT_FIELD[mat])) == 0:
			_block_mats[bi] = _block_mats[bi] & ~matbit
			if rc > 0 and (_row_mats[row] & matbit) != 0:
				var still_m := false
				for b in 8:
					if (_block_mats[rh + b] & matbit) != 0:
						still_m = true
						break
				if not still_m:
					_row_mats[row] = _row_mats[row] & ~matbit
	var inst := _cell_to_inst[ci]
	if inst >= 0:
		_remove_instance(inst, ci)
	_mark_tile_dirty(lx, gy, lz)
	return mat


## Removes a batch of local cell indices from the visuals and data in one
## tight pass. Piece 16: typed input, instance hiding by zero transform (no
## swap, no colour/custom writes), and tile marks collected once per tile.
func remove_cells_bulk(cis: PackedInt32Array) -> void:
	var n := cis.size()
	if n == 0:
		return
	_ensure_tables()
	var row_tile := _row_tile
	var cell_data := cells
	var c2i := _cell_to_inst
	var mm := _mm
	var hidden := _hidden_xform
	var visible := _visible
	var row_counts := _row_counts
	var block_masks := _block_masks
	var solid_rows := _solid_rows
	var row_mats := _row_mats
	var row_dmg := _row_dmg
	var block_mats := _block_mats
	var block_dmg := _block_dmg
	var block_pack := _block_pack
	var stamps := PackedInt32Array()
	stamps.resize(384)
	var touched := PackedInt32Array()
	for k in n:
		# Piece 17: the low 18 bits are the local cell index, bits 18-19 the
		# world damage level of that cell before removal. The scan already
		# cleared the row material bitset for every removed cell.
		var packed: int = cis[k]
		var ci: int = packed & 0x3FFFF
		var mat: int = cell_data[ci]
		cell_data[ci] = 0
		if mat == 0:
			continue
		var dmg_lv: int = packed >> 18
		var lx: int = ci & 63
		var row: int = ci >> 6
		var rc := row_counts[row] - 1
		row_counts[row] = rc
		if rc == 0:
			var lz: int = row / 48
			solid_rows[lz] = solid_rows[lz] & ~(1 << (row - lz * 48))
			row_mats[row] = 0
			row_dmg[row] = 0
		var bi := (row << 3) + (lx >> 3)
		var bm := block_masks[bi] & ~(1 << (lx & 7))
		block_masks[bi] = bm
		var rh := row << 3
		if bm == 0:
			var oldm: int = block_mats[bi]
			var oldd: int = block_dmg[bi]
			block_pack[bi] = 0
			block_mats[bi] = 0
			block_dmg[bi] = 0
			if rc > 0:
				if oldm != 0 and (row_mats[row] & oldm) != 0:
					var mmask: int = oldm & row_mats[row]
					while mmask != 0:
						var mb := mmask & -mmask
						var still := false
						for b in 8:
							if (block_mats[rh + b] & mb) != 0:
								still = true
								break
						if not still:
							row_mats[row] = row_mats[row] & ~mb
						mmask &= mmask - 1
				if oldd != 0 and (row_dmg[row] & oldd) != 0:
					var dmask: int = oldd & row_dmg[row]
					while dmask != 0:
						var db := dmask & -dmask
						var still_d := false
						for b in 8:
							if (block_dmg[rh + b] & db) != 0:
								still_d = true
								break
						if not still_d:
							row_dmg[row] = row_dmg[row] & ~db
						dmask &= dmask - 1
		else:
			var bp: int = block_pack[bi] - int(BLK_MAT_STEP[mat])
			if dmg_lv > 0:
				var dbit: int = DMG_BIT[dmg_lv]
				bp -= int(BLK_DMG_STEP[dmg_lv])
				if (bp & int(BLK_DMG_FIELD[dmg_lv])) == 0:
					block_dmg[bi] = block_dmg[bi] & ~dbit
					if rc > 0 and (row_dmg[row] & dbit) != 0:
						var still_d2 := false
						for b in 8:
							if (block_dmg[rh + b] & dbit) != 0:
								still_d2 = true
								break
						if not still_d2:
							row_dmg[row] = row_dmg[row] & ~dbit
			block_pack[bi] = bp
			if (bp & int(BLK_MAT_FIELD[mat])) == 0:
				var matbit: int = MAT_BIT[mat]
				block_mats[bi] = block_mats[bi] & ~matbit
				if rc > 0 and (row_mats[row] & matbit) != 0:
					var still_m := false
					for b in 8:
						if (block_mats[rh + b] & matbit) != 0:
							still_m = true
							break
					if not still_m:
						row_mats[row] = row_mats[row] & ~matbit
		# The removed cell is zero from here on: look/raw writers skip cells[ci]
		# before reading the map, and reset_map restores both maps in bulk. Only
		# hiding the rendered instance is needed on the carve path.
		var inst := c2i[ci]
		mm.set_instance_transform(inst, hidden)
		visible -= 1
		var tile := row_tile[row] + (lx >> 3)
		if stamps[tile] == 0:
			stamps[tile] = 1
			touched.append(tile)
	var dirty := _dirty_tiles
	var damaged := _damaged_tiles
	for tile in touched:
		dirty[tile] = true
		damaged[tile] = true
	cells = cell_data
	_row_counts = row_counts
	_block_masks = block_masks
	_row_mats = row_mats
	_row_dmg = row_dmg
	_block_mats = block_mats
	_block_dmg = block_dmg
	_block_pack = block_pack
	_visible = visible


func live_cells() -> int:
	return _visible


func _local_index(gx: int, gy: int, gz: int) -> int:
	var lx := gx - chunk_index.x * SIZE.x
	var lz := gz - chunk_index.y * SIZE.z
	if lx < 0 or lz < 0 or lx >= SIZE.x or lz >= SIZE.z or gy < 0 or gy >= SIZE.y:
		return -1
	return cell_index(lx, gy, lz)


func _write_color_instance(inst: int, ci: int) -> void:
	if inst < 0 or inst >= _inst_total or cells[ci] == 0:
		return
	_mm.set_instance_color(inst, VoxelMaterials.instance_color(cells[ci], ci, raw[ci] != 0, damage[ci]))


func _write_custom_instance(inst: int, ci: int) -> void:
	if inst < 0 or inst >= _inst_total or cells[ci] == 0:
		return
	_mm.set_instance_custom_data(inst, VoxelMaterials.state_data(
		raw_time[ci], int(raw[ci]), float(scorch[ci]) / 255.0, float(wet[ci]) / 255.0,
		float(dust[ci]) / 255.0, char_stage[ci]))


## Pushes the damage-look state of one cell into its rendered instance.
func _write_look_instance(inst: int, ci: int) -> void:
	if inst < 0 or inst >= _inst_total or cells[ci] == 0:
		return
	_write_color_instance(inst, ci)
	_write_custom_instance(inst, ci)


## Sets the visible crack level of a standing cell. Called from the world tint
## queue as the damage map grows, so cracks sit on the real cracked cells.
func set_damage_global(gx: int, gy: int, gz: int, level: int) -> void:
	var ci := _local_index(gx, gy, gz)
	if ci < 0 or cells[ci] == 0:
		return
	var v := clampi(level, 0, 2)
	if damage[ci] == v:
		return
	damage[ci] = v
	_write_color_instance(_cell_to_inst[ci], ci)


func set_char_global(gx: int, gy: int, gz: int, stage: int) -> void:
	var ci := _local_index(gx, gy, gz)
	if ci < 0 or cells[ci] == 0:
		return
	var v := clampi(stage, 0, 2)
	if char_stage[ci] == v:
		return
	char_stage[ci] = v
	_write_custom_instance(_cell_to_inst[ci], ci)


## Raises a per-cell scalar state (scorch, wet, dust) to at least value.
## Returns true when the cell changed.
func raise_state_global(gx: int, gy: int, gz: int, kind: String, value: int) -> bool:
	var ci := _local_index(gx, gy, gz)
	if ci < 0 or cells[ci] == 0:
		return false
	var v := clampi(value, 0, 255)
	var arr: PackedByteArray
	match kind:
		"scorch":
			arr = scorch
		"wet":
			arr = wet
		_:
			arr = dust
	if v <= arr[ci]:
		return false
	arr[ci] = v
	match kind:
		"scorch":
			scorch = arr
		"wet":
			wet = arr
		_:
			dust = arr
	_write_custom_instance(_cell_to_inst[ci], ci)
	return true


## Raw-break state and the rest of the damage look for one cell, for checks
## and for the world queries. Returns an empty dictionary for air.
func state_at_global(gx: int, gy: int, gz: int) -> Dictionary:
	var ci := _local_index(gx, gy, gz)
	if ci < 0 or cells[ci] == 0:
		return {}
	return {
		"mat": int(cells[ci]),
		"raw": raw[ci] != 0,
		"raw_mask": int(raw[ci]),
		"raw_time": raw_time[ci],
		"crack": int(damage[ci]),
		"scorch": int(scorch[ci]),
		"wet": int(wet[ci]),
		"dust": int(dust[ci]),
		"char": int(char_stage[ci]),
	}


# --- visuals -----------------------------------------------------------------

func _build_visuals() -> void:
	if _cube_mesh == null:
		_cube_mesh = BoxMesh.new()
		_cube_mesh.size = Vector3.ONE * CELL * 1.001
	if _cube_material == null:
		_cube_material = ShaderMaterial.new()
		_cube_material.shader = SHADER
		_cube_material.set_shader_parameter("mat_tex", VoxelTextures.layers())
		_cube_material.set_shader_parameter("game_time", look_time)
		_cube_material.set_shader_parameter("detail", float(look_quality))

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

	var inst := 0
	for z in SIZE.z:
		for y in SIZE.y:
			for x in SIZE.x:
				var ci := cell_index(x, y, z)
				var mat := cells[ci]
				if mat == 0:
					continue
				_cell_to_inst[ci] = inst
				_write_instance(inst, ci, x, y, z, mat)
				inst += 1

	_visible = capacity
	_inst_total = capacity
	_mm.visible_instance_count = capacity

	_mmi = MultiMeshInstance3D.new()
	_mmi.name = "Voxels"
	_mmi.multimesh = _mm
	_mmi.material_override = _cube_material
	add_child(_mmi)


## Piece 11: rebuild the reset tiles near a world point at once, so the
## player never stands on stale collision at the spawn point. Only the tiles
## that overlap the small box are touched; the rest catch up in the budget
## flush over the next frames.
func flush_collision_near(center: Vector3, radius: float) -> void:
	if _dirty_tiles.is_empty():
		return
	var ox := chunk_index.x * SIZE.x
	var oz := chunk_index.y * SIZE.z
	var lx0 := maxi(0, int(floor((center.x - radius) / CELL)) - ox)
	var lx1 := mini(SIZE.x - 1, int(ceil((center.x + radius) / CELL)) - ox)
	var ly0 := maxi(0, int(floor((center.y - radius) / CELL)))
	var ly1 := mini(SIZE.y - 1, int(ceil((center.y + radius) / CELL)))
	var lz0 := maxi(0, int(floor((center.z - radius) / CELL)) - oz)
	var lz1 := mini(SIZE.z - 1, int(ceil((center.z + radius) / CELL)) - oz)
	if lx1 < lx0 or ly1 < ly0 or lz1 < lz0:
		return
	var per_band := (SIZE.z / TILE) * _tile_count_x()
	for band in range(ly0 / BAND, ly1 / BAND + 1):
		for tz in range(lz0 / TILE, lz1 / TILE + 1):
			for tx in range(lx0 / TILE, lx1 / TILE + 1):
				var tile: int = band * per_band + tz * _tile_count_x() + tx
				if not _dirty_tiles.has(tile):
					continue
				_dirty_tiles.erase(tile)
				var prune := _reset_tiles.has(tile)
				_reset_tiles.erase(tile)
				_rebuild_tile(tile, prune)


func _write_instance(inst: int, ci: int, x: int, y: int, z: int, mat: int) -> void:
	var b := Basis.IDENTITY
	_mm.set_instance_transform(inst, Transform3D(b, Vector3((x + 0.5) * CELL, (y + 0.5) * CELL, (z + 0.5) * CELL)))
	_mm.set_instance_color(inst, VoxelMaterials.instance_color(mat, ci, raw[ci] != 0, damage[ci]))
	_mm.set_instance_custom_data(inst, VoxelMaterials.state_data(
		raw_time[ci], int(raw[ci]), float(scorch[ci]) / 255.0, float(wet[ci]) / 255.0,
		float(dust[ci]) / 255.0, char_stage[ci]))


func _rewrite_instance_from_cell(inst: int, ci: int) -> void:
	var x := ci & 63
	var rem := ci >> 6
	var z := rem / 48
	var y := rem - z * 48
	_write_instance(inst, ci, x, y, z, cells[ci])


## Piece 16: hides one rendered instance with a zero transform. No swap and
## no visible count change, so a single-cell removal stays cheap.
func _remove_instance(inst: int, ci: int) -> void:
	_cell_to_inst[ci] = -1
	_mm.set_instance_transform(inst, _hidden_xform)
	_visible -= 1


## Puts every cell of the chunk back where it was at the start of the game.
## Only the tiles that were hit are rebuilt, so a reset after a big fight is
## still cheap and the scene is never reloaded.
func restore_initial() -> void:
	# Piece 15: copy the pristine occupancy, instance map and MultiMesh buffer
	# instead of scanning every cell and rewriting every instance. A reset after
	# a big fight no longer pays 236k transform/colour/custom writes.
	cells = _initial.duplicate()
	_alloc_look()
	_raw_queue.clear()
	_row_counts = _initial_row_counts.duplicate()
	_row_mats = _initial_row_mats.duplicate()
	_row_dmg.fill(0)
	_block_masks = _initial_block_masks.duplicate()
	_block_mats = _initial_block_mats.duplicate()
	_block_dmg.fill(0)
	_block_pack = _initial_block_pack.duplicate()
	_row_bits = _initial_row_bits.duplicate()
	_solid_rows = _initial_solid_rows.duplicate()
	_cell_to_inst = _initial_cell_to_inst.duplicate()
	_visible = _capacity
	_inst_total = _capacity
	if _initial_mm_buffer.size() > 0:
		_mm.buffer = _initial_mm_buffer
	_mm.visible_instance_count = _inst_total
	# Piece 11: do not rebuild every hit collision tile in the reset call.
	# A big fight leaves dozens of ragged tiles; building them all at once
	# blocked the main thread for 40-130 ms. Queue them for the normal
	# one-tile-per-frame budget flush instead, and prune spare shapes then.
	_dirty_tiles.clear()
	_reset_tiles.clear()
	for tile in _damaged_tiles.keys():
		_dirty_tiles[tile] = true
		_reset_tiles[tile] = true
	_damaged_tiles.clear()
	_flush_hold = 0


# --- collision ---------------------------------------------------------------

func _tile_count_x() -> int:
	return SIZE.x / TILE


func _build_collision() -> void:
	var tiles_x := _tile_count_x()
	var tiles_z := SIZE.z / TILE
	# Piece 18: a rougher ground contact lets rubble hold a steeper pile slope
	# (Jolt combines contact friction by MIN, so the world side must be > 1).
	var ground_phys := PhysicsMaterial.new()
	ground_phys.friction = 1.45
	ground_phys.rough = false
	ground_phys.bounce = 0.0
	for i in tiles_x * tiles_z * (SIZE.y / BAND):
		var body := StaticBody3D.new()
		body.name = "Collision_%d" % i
		body.collision_layer = 1
		body.collision_mask = 0
		body.physics_material_override = ground_phys
		add_child(body)
		_tile_bodies.append(body)
	for i in _tile_bodies.size():
		_rebuild_tile(i)


## Marks one face of a standing cell as freshly exposed. face_bit is one of
## the six bits in raw[]; the shader turns raw material on only for that face,
## so the weathered outside of a thin wall stays weathered. The instance
## write is queued (RAW_PER_FRAME / RAW_BUDGET_USEC), so a big carve does not
## pay for thousands of MultiMesh writes in its damage frame.
func mark_raw_face_global(gx: int, gy: int, gz: int, face_bit: int) -> void:
	var ci := _local_index(gx, gy, gz)
	if ci < 0 or cells[ci] == 0:
		return
	var bit := face_bit & 63
	if bit == 0:
		return
	var old := int(raw[ci])
	if (old & bit) != 0:
		return
	raw[ci] = old | bit
	raw_time[ci] = look_time
	_raw_queue.append(ci)


## Fast path for the world's rim-mark pass: the caller has already checked
## the chunk and resolved the local cell index, so only the state write is left.
func mark_raw_face_ci(ci: int, face_bit: int) -> void:
	var bit := face_bit & 63
	if bit == 0:
		return
	var old := int(raw[ci])
	if (old & bit) != 0:
		return
	raw[ci] = old | bit
	raw_time[ci] = look_time
	_raw_queue.append(ci)


func _flush_raw() -> void:
	if _raw_queue.is_empty():
		return
	FrameProfiler.enter("shader_writes")
	var started := Time.get_ticks_usec()
	var done := 0
	while done < RAW_PER_FRAME and not _raw_queue.is_empty():
		if done > 0 and Time.get_ticks_usec() - started > RAW_BUDGET_USEC:
			break
		var last := _raw_queue.size() - 1
		var ci := _raw_queue[last]
		_raw_queue.remove_at(last)
		done += 1
		if cells[ci] == 0:
			continue
		var inst := _cell_to_inst[ci]
		if inst < 0 or inst >= _inst_total:
			continue
		_write_look_instance(inst, ci)
	FrameProfiler.leave()


func _mark_tile_dirty(lx: int, ly: int, lz: int) -> void:
	var band := (ly >> 3) if ly >= 0 else 0
	if band > 5:
		band = 5
	var tile := (band << 6) + ((lz >> 3) << 3) + (lx >> 3)
	_dirty_tiles[tile] = true
	_damaged_tiles[tile] = true


func has_dirty_tiles() -> bool:
	return not _dirty_tiles.is_empty()


## Rebuilds the dirty collision tiles inside a small time budget every frame.
## A nuke can dirty hundreds of tiles; at one tile every four frames the old
## colliders stayed for seconds and pieces rested on walls that were already
## gone. Now the colliders catch up with the picture in about a second.
const FLUSH_BUDGET_USEC := 250
const FLUSH_MAX_TILES := 1
## Raw-break colours per frame. Each one is a single buffer write, so this is
## cheap, but a nuke still exposes more cells than one frame should touch.
const RAW_PER_FRAME := 120
const RAW_BUDGET_USEC := 150
## A ragged crater tile can cost tens of milliseconds to merge into boxes. Do
## not build the next tile straight after one of those: the colliders catch up
## a little later, but the frame does not stutter again and again.
const FLUSH_SLOW_USEC := 3000
const FLUSH_SLOW_HOLD := 10
var _flush_hold := 0

func _process(_delta: float) -> void:
	FrameProfiler.enter("chunk_tick")
	_flush_raw()
	if _dirty_tiles.is_empty():
		FrameProfiler.leave()
		return
	if _flush_hold > 0:
		_flush_hold -= 1
		FrameProfiler.leave()
		return
	# Piece 11: alternate with debris only inside a heavy blast or nuke window.
	if FrameProfiler.pacing_active():
		var debris := get_tree().get_first_node_in_group("debris_manager")
		var wants_debris: bool = debris != null and debris.has_method("wants_heavy") and bool(debris.call("wants_heavy"))
		if not FrameProfiler.pace_collision(wants_debris):
			FrameProfiler.leave()
			return
	var started := Time.get_ticks_usec()
	var done := 0
	while not _dirty_tiles.is_empty() and done < FLUSH_MAX_TILES:
		if Time.get_ticks_usec() - started > FLUSH_BUDGET_USEC:
			break
		var tile: int = _dirty_tiles.keys()[0]
		_dirty_tiles.erase(tile)
		var prune := _reset_tiles.has(tile)
		if prune:
			_reset_tiles.erase(tile)
		_rebuild_tile(tile, prune)
		done += 1
	if Time.get_ticks_usec() - started > FLUSH_SLOW_USEC:
		_flush_hold = FLUSH_SLOW_HOLD
	FrameProfiler.leave()


## Rebuilds the collision boxes of one tile with a greedy box merge.
func _rebuild_tile(tile: int, prune := false) -> void:
	if tile < 0 or tile >= _tile_bodies.size():
		return
	FrameProfiler.enter("collision")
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

				# Reuse the box resource on a recycled shape node, so a mid-effect
				# tile rebuild does not allocate new collision resources.
				var shape: CollisionShape3D
				var box: BoxShape3D = null
				if used_shapes < old_shapes.size():
					shape = old_shapes[used_shapes] as CollisionShape3D
					box = shape.shape as BoxShape3D
				else:
					shape = CollisionShape3D.new()
					body.add_child(shape)
				if box == null:
					box = BoxShape3D.new()
					shape.shape = box
				box.size = Vector3(w, h, d) * CELL
				shape.position = Vector3((ox + x + w * 0.5) * CELL, (oy + y + h * 0.5) * CELL, (oz + z + d * 0.5) * CELL)
				shape.disabled = false
				used_shapes += 1

	# Shapes no longer needed stay in place but switched off during gameplay,
	# so a mid-fight rebuild does not churn nodes. A reset tile frees them:
	# otherwise every crater pattern a tile ever had stays in the tree for
	# the whole session and the node count only goes up.
	for i in range(used_shapes, old_shapes.size()):
		var spare := old_shapes[i] as CollisionShape3D
		if spare != null:
			if prune:
				spare.get_parent().remove_child(spare)
				spare.queue_free()
			else:
				spare.disabled = true

	var used := Time.get_ticks_usec() - started
	max_rebuild_usec = maxi(max_rebuild_usec, used)
	total_rebuild_usec += used
	rebuild_count += 1
	FrameProfiler.leave()
