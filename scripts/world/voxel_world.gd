class_name VoxelWorld
extends Node3D

## Holds the city grid, splits it into chunks, carves shapes out of it and
## keeps a support map: every solid cell knows how far it hangs from a solid
## column that reaches the ground. Cells that hang too far fall as chunks.

const CELL := 0.5
const CHUNK_SIZE := Vector3i(64, 48, 64)
const CHUNK_COUNT := Vector2i(4, 4)
const WORLD_CELLS := Vector3i(
	CHUNK_SIZE.x * CHUNK_COUNT.x,
	CHUNK_SIZE.y,
	CHUNK_SIZE.z * CHUNK_COUNT.y
)

const ReactionRulesScript := preload("res://scripts/world/reaction_rules.gd")
const GROUND_TOP := 1
const UNKNOWN := 255
const MAX_SUPPORT := 60
const BARREL_REACH := 1.4

## A hit leaves a damaged rim, not a clean cut. Damage runs from 0 to 2: a
## cracked cell is easier to remove on the next hit, and badly cracked concrete
## and wood carry less span. The level is stored on the cell and drawn as
## cracks by the voxel shader; RESET MAP clears the damage and the drawing.
const MAX_DAMAGE := 2
const DAMAGE_BLAST := [0.0, 0.18, 0.30]
const DAMAGE_SPAN := [1.0, 0.94, 0.82]
## A blast can remove thousands of cells. Crack a spread sample of the rim,
## not every neighbour, so the pass stays inside the frame budget.
const RIM_CRACK_MAX := 900
const RIM_DUST_MIN := 24
const RIM_DUST_COOLDOWN := 0.4
## A crack level is cheap to write but not free. Push a slice of the queue
## into the chunk instance data each frame, so a nuke stage never pays for the
## whole rim in its damage frame.
const TINT_PER_FRAME := 240
const TINT_BUDGET_USEC := 220
const TINT_QUEUE_MAX := 8000
## Damage look (piece 7): fresh face age, crack drawing, scorch, wet road and
## dust film are stored on the real cells and drawn in the voxel shader. The
## area jobs below walk the grid over a few frames inside a small budget, so a
## rocket scorch lands at once and a nuke never pays for it all in one frame.
const LOOK_REACH_MUL := [0.78, 1.0, 1.10, 1.20]
const LOOK_STRENGTH_MUL := [0.80, 1.0, 1.08, 1.15]
const LOOK_CELLS_PER_FRAME := 220
const LOOK_BUDGET_USEC := 240
const LOOK_JOB_LIMIT := 96
## Rim raw-face marking for a huge carve runs in slices: a small first slice
## keeps the damage frame in budget, then the rest drains over the next frames.
const RAW_MARK_PER_FRAME := 500
## Crack growth: a hit leaves cracked rim cells at once, then short crack
## fronts run outward one wave every few physics frames. The footprint, depth
## and branch count depend on the material. Only weak or badly cracked cells
## break off; metal darkens and bends but does not crumble from a crack.
const CRACK_TICK_FRAMES := 3
const CRACK_STEPS_PER_TICK := 90
const CRACK_SEEDS_MAX := 28
const CRACK_FRONT_BUDGET := 44
const CRACK_FRONTS_MAX := 12
const CRACK_DEPTH := [0, 4, 4, 5, 3, 2, 4]
const CRACK_BREAK_WAVE := [0, 4, 4, 5, 3, 99, 3]
const CRACK_BRANCH := [0, 2, 2, 1, 3, 1, 3]
## Piece 20: target time for each crack front, from the hit fan to its last
## wave. Every step is timed from the clock, so growth is staged over
## 0.15-0.6 s instead of finishing in a few fixed ticks.
const CRACK_GROW_S := [0.0, 0.36, 0.30, 0.40, 0.24, 0.30, 0.40]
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
## Same span table by material id, for the hot collapse path.
const SPAN_BY_ID := [0.0, 20.0, 2.0, 10.0, 2.0, 6.0, 1.0]
## Piece 38: load rank for the framed buildings. A heavier material can rest
## on a lighter one only through a real frame: concrete floors take support
## from concrete columns, not from brick infill, wood or glass. Rank 0 is air.
const MAT_RANK := [0, 3, 2, 2, 1, 1, 1]
const FRAMED_CONCRETE_SPAN := 40.0

signal cells_destroyed(total: int)
signal region_destroyed(box: AABB)
signal barrel_loose(pos: Vector3, impulse: Vector3)
signal cracks_broken(positions: Array, materials: PackedByteArray)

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
## Pending crack levels: x, y, z and the crack level. The world pushes them
## into the chunk's instance data so the shader draws the crack on that cell.
var _tint_queue: Array[Vector4] = []
var _tint_cursor := 0
## Damage-look clock (raw face age) and queued surface jobs.
var _time := 0.0
var _look_shader_at := -1.0
var _look_jobs: Array[Dictionary] = []
## Removed cell indices waiting for their surviving neighbours' raw faces to
## be marked. Bulk carves mark only the rim after the pass, so interior cells
## that are also removed cost nothing.
var _raw_pending := PackedInt32Array()
## Piece 17: squared limit tables per blast radius (read-only after build).
## Lowest set bit -> bit position, for iterating 64-bit row cell masks.
const BIT_INDEX := {1: 0, 2: 1, 4: 2, 8: 3, 16: 4, 32: 5, 64: 6, 128: 7, 256: 8, 512: 9, 1024: 10, 2048: 11, 4096: 12, 8192: 13, 16384: 14, 32768: 15, 65536: 16, 131072: 17, 262144: 18, 524288: 19, 1048576: 20, 2097152: 21, 4194304: 22, 8388608: 23, 16777216: 24, 33554432: 25, 67108864: 26, 134217728: 27, 268435456: 28, 536870912: 29, 1073741824: 30, 2147483648: 31, 4294967296: 32, 8589934592: 33, 17179869184: 34, 34359738368: 35, 68719476736: 36, 137438953472: 37, 274877906944: 38, 549755813888: 39, 1099511627776: 40, 2199023255552: 41, 4398046511104: 42, 8796093022208: 43, 17592186044416: 44, 35184372088832: 45, 70368744177664: 46, 140737488355328: 47, 281474976710656: 48, 562949953421312: 49, 1125899906842624: 50, 2251799813685248: 51, 4503599627370496: 52, 9007199254740992: 53, 18014398509481984: 54, 36028797018963968: 55, 72057594037927936: 56, 144115188075855872: 57, 288230376151711744: 58, 576460752303423488: 59, 1152921504606846976: 60, 2305843009213693952: 61, 4611686018427387904: 62, -9223372036854775808: 63}
static var _blast_tables := {}
var _raw_mark_frame := -1
var _raw_mark_done := 0
var _look_noise: FastNoiseLite
var _initial_grid := PackedByteArray()
var _initial_support := PackedByteArray()
## Piece 38: framed building footprints, in cells (bit set) and in world
## space for the whole-building support pass.
var _framed := PackedByteArray()
var framed_zones: Array[AABB] = []
var framed_cores: Array = []
## Piece 12: framed concrete support is cached per zone. The old pass ran a
## full-zone breadth-first search on every collapse pass and built a new
## Vector3i array for every concrete cell; it was 49-68 ms inside the support
## bucket. The cache is rebuilt only when a concrete cell is removed, and a
## cached pass writes only the cells the current support pass could touch.
var _framed_cache: Array[PackedInt32Array] = []
var _framed_cache_ver: PackedInt32Array = PackedInt32Array()
var _framed_version := 1
## Parallel lists of the global cell index and cache index for every framed
## concrete cell in a zone, so a rebuilt cache writes only concrete cells
## instead of walking the whole zone footprint again.
var _framed_apply_gi: Array[PackedInt32Array] = []
var _framed_apply_li: Array[PackedInt32Array] = []
var _destroyed_above := 0
var _cracks: Array[Dictionary] = []
## Piece 16: big blasts defer the rim crack pass so the blast frame does
## not pay for it; it runs two frames later, after the collapse pass.
var _crack_pending: Array[Dictionary] = []
var _crack_hold := 0
var _crack_clock := 0
var _crack_events := 0
var _crack_broken := 0
## Farthest crack cell or broken cell reached from its hit centre (metres).
var _crack_reach := 0.0
## Piece 19 material reactions.
const REBAR_PER_PASS := 3
## Piece 20/23: active holds scale with the affected region's rebar volume
## (concrete and brick cells above ground). A tiny wall gets a small cap; a
## building pass gets a proportional cap instead of a flat 512 ceiling.
const REBAR_REGION_MIN := 6
const REBAR_SCOPE_FRACTION := 0.5
const REBAR_MIN_S := 0.14
const REBAR_STEP_S := 0.03
const RIM_RING_MAX := 24
var _rim_jobs: Array[Dictionary] = []
var _rim_dropped_total := 0
var _rim_last_delay_ms := 0.0
var _rebar_holds := {}
var _rebar_jobs: Array[Dictionary] = []
var _rebar_held_total := 0
var _rebar_dropped_total := 0
var _rebar_region_solid := 0
var _rebar_region_rebar := 0
var _rebar_region_cap := REBAR_REGION_MIN
var _rebar_active_peak := 0
## Piece 24: rebar cells collected since the last 10 Hz sweep. At each sweep
## the window is reset to the cells of the latest pass, so a large region
## cannot hold a high cap into a small follow-up box.
var _rebar_window := {}
var _rebar_window_sweep_at := -1.0
var _crack_removed := {}
var _crack_blocked_mat := 0
var _crack_usec_total := 0
var _crack_usec_max := 0
var _crack_steps := 0
var _load_last_usec := 0
var _load_last := {"base_lost": 0, "both_ends": 0, "sagging": 0}
var _load_base_total := 0
var _load_both_total := 0
var _load_sag_total := 0
var _load_usec_total := 0
var _load_usec_max := 0
var _load_passes := 0
var _glass_last_carve := 0
## Piece 18 (0.18.0): structural stress from nearby blasts and fire heat.
## It adds to the load a cell carries, so a later hit drops more than the
## hole it makes.
const STRESS_MAX := 4.0
var _blast_stress_added := 0
var _heat_strain_added := 0
## Piece 19: fire heat cracks glass first (GLASS_HEAT_CRACK) and then
## shatters it into shards (GLASS_HEAT_BREAK). Heat per cell index is kept
## here and cleared on RESET MAP.
const GLASS_HEAT_CRACK := 0.24
const GLASS_HEAT_BREAK := 0.55
const HEAT_GLASS_BREAK_MAX := 4
var _glass_heat := {}
var _heat_glass_cracked := 0
var _heat_glass_broken := 0
## Piece 13: reaction counters for the material gate.
var _finish_plaster := 0
var _finish_tile := 0
var _framed_fronts := 0
var _fire_weakened := 0
## Cell indices already counted as fire weakened, so repeat heat pulses do
## not count the same cell again.
var _fire_weakened_seen := {}
var _front_kinds := {}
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
	_look_noise = FastNoiseLite.new()
	_look_noise.seed = 7331
	_look_noise.frequency = 0.7
	_look_noise.fractal_octaves = 2
	_cells.resize(WORLD_CELLS.x * WORLD_CELLS.y * WORLD_CELLS.z)
	_framed.resize(WORLD_CELLS.x * WORLD_CELLS.y * WORLD_CELLS.z)
	_framed.fill(0)
	_damage.resize(WORLD_CELLS.x * WORLD_CELLS.y * WORLD_CELLS.z)
	_damage.fill(0)
	CityGenerator.build(self)
	_build_chunks()
	_build_base_floor()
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


## Piece 21: solid floor at the bottom of the voxel grid. A nuke crater can
## remove every ground cell, so without this plane debris fell into the void
## below y = 0 and was cleaned up far under the road.
func _build_base_floor() -> void:
	var floor_body := StaticBody3D.new()
	floor_body.name = "BaseFloor"
	floor_body.collision_layer = 1
	floor_body.collision_mask = 0
	var phys := PhysicsMaterial.new()
	phys.friction = 1.45
	phys.rough = false
	phys.bounce = 0.0
	floor_body.physics_material_override = phys
	var shape := CollisionShape3D.new()
	# A thick box, not an endless thin plane: a nuke shock can push a fast
	# body more than a plane thickness in one physics step.
	var box := BoxShape3D.new()
	box.size = Vector3(140.0, 4.0, 140.0)
	shape.shape = box
	floor_body.position = Vector3(64.0, -2.0, 64.0)
	floor_body.add_child(shape)
	add_child(floor_body)


func _process(delta: float) -> void:
	FrameProfiler.enter("world_tick")
	_time += delta
	_step_reactions()
	VoxelChunk.set_look_clock(_time)
	if _look_shader_at < 0.0 or _time - _look_shader_at >= 0.05:
		_look_shader_at = _time
		VoxelChunk.set_look_shader(_time, look_quality())
	if _rim_dust_cooldown > 0.0:
		_rim_dust_cooldown = maxf(0.0, _rim_dust_cooldown - delta)
	if not _tint_queue.is_empty():
		var tint_started := Time.get_ticks_usec()
		var end := mini(_tint_queue.size(), _tint_cursor + TINT_PER_FRAME)
		var tint_first := _tint_cursor
		while _tint_cursor < end:
			if _tint_cursor > tint_first and Time.get_ticks_usec() - tint_started > TINT_BUDGET_USEC:
				break
			var job := _tint_queue[_tint_cursor]
			_tint_cursor += 1
			var gx := int(job.x)
			var gy := int(job.y)
			var gz := int(job.z)
			if _grid[_idx(gx, gy, gz)] == 0:
				continue
			var chunk := _chunk_at(gx, gz)
			if chunk != null:
				chunk.set_damage_global(gx, gy, gz, int(job.w))
		if _tint_cursor >= _tint_queue.size():
			_tint_queue.clear()
			_tint_cursor = 0
	if not _crack_pending.is_empty():
		if _crack_hold > 0:
			_crack_hold -= 1
		else:
			# One big rim pass per frame: two blasts in quick succession split
			# their crack work over two frames instead of one spike.
			var item: Dictionary = _crack_pending.pop_front()
			_crack_rim(item["positions"], item["materials"], item["bounds"], bool(item.get("fronts", true)), float(item.get("front_r", 0.0)), int(item.get("mark_cap", MAX_DAMAGE)), bool(item.get("final_max", true)), bool(item.get("front_signal", true)))
			if not _crack_pending.is_empty():
				_crack_hold = 1
	_process_look_jobs()
	_mark_pending_raw(RAW_MARK_PER_FRAME)
	FrameProfiler.leave()


## Piece 19: delayed material reactions run on the world tick, never inside
## a physics callback.
func _step_reactions() -> void:
	if not _rim_jobs.is_empty():
		var due: Array[Dictionary] = []
		var rest: Array[Dictionary] = []
		for job in _rim_jobs:
			if float(job["at"]) <= _time:
				due.append(job)
			else:
				rest.append(job)
		_rim_jobs = rest
		for job in due:
			_drop_rim_job(job)
	if not _rebar_jobs.is_empty():
		var rdue: Array[Dictionary] = []
		var rrest: Array[Dictionary] = []
		for job in _rebar_jobs:
			if float(job["at"]) <= _time:
				rdue.append(job)
			else:
				rrest.append(job)
		_rebar_jobs = rrest
		for job in rdue:
			_drop_rebar_job(job)


## Asphalt rim: mark the road edge around a ground-level hole as cracked and
## queue two short drop steps at 0.22 s and 0.34 s (inside 0.2-0.4 s).
func _queue_asphalt_rim(center: Vector3, radius: float) -> void:
	# Small and medium hits make the ring. A huge blast or nuke already clears
	# the whole road, so it skips the extra rim debris (keeps blast/nuke cost flat).
	if center.y > 1.8 or radius <= 0.0 or radius > 3.5:
		return
	var reach := int(ceil(radius * 1.45 / CELL)) + 1
	var cx := int(floor(center.x / CELL))
	var cz := int(floor(center.z / CELL))
	var cells: Array[Vector3i] = []
	var gy := GROUND_TOP
	for dz in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			var gx := cx + dx
			var gz := cz + dz
			if not in_bounds(gx, gy, gz) or _grid[_idx(gx, gy, gz)] != VoxelMaterials.ASPHALT:
				continue
			var d := Vector2(float(dx), float(dz)).length() * CELL
			if d < radius * 0.72 or d > radius * 1.42:
				continue
			# Only cells that now touch air, so this is the hole rim.
			var edge := cell_material(gx + 1, gy, gz) == 0 or cell_material(gx - 1, gy, gz) == 0 or cell_material(gx, gy, gz + 1) == 0 or cell_material(gx, gy, gz - 1) == 0
			if not edge:
				continue
			cells.append(Vector3i(gx, gy, gz))
			if cells.size() >= RIM_RING_MAX:
				break
		if cells.size() > 24:
			break
	if cells.is_empty():
		return
	var a: Array[Vector3i] = []
	var b: Array[Vector3i] = []
	for i in cells.size():
		var cell := cells[i]
		var ci := _idx(cell.x, cell.y, cell.z)
		if int(_damage[ci]) == 0:
			_damage[ci] = 1
			_cracked_total += 1
			if _tint_queue.size() < TINT_QUEUE_MAX:
				_tint_queue.append(Vector4(cell.x, cell.y, cell.z, 1))
		if i % 2 == 0:
			a.append(cell)
		else:
			b.append(cell)
	_rim_last_delay_ms = 280.0
	_rim_jobs.append({"at": _time + 0.22, "cells": a})
	if not b.is_empty():
		_rim_jobs.append({"at": _time + 0.34, "cells": b})


## Rebar hold ends: only the held cell lets go and falls as a small piece.
## It does not ask for a new collapse box, so a few held cells cannot start a
## second collapse wave through the building.
func _drop_rebar_job(job: Dictionary) -> void:
	var cell: Vector3i = job["cell"]
	var mat := int(job.get("mat", 0))
	if not in_bounds(cell.x, cell.y, cell.z):
		return
	if cell_material(cell.x, cell.y, cell.z) != mat:
		return
	var p := _cell_pos(cell.x, cell.y, cell.z)
	var idx := _idx(cell.x, cell.y, cell.z)
	_rebar_holds.erase(idx)
	if _remove_cell(cell.x, cell.y, cell.z) == 0:
		return
	_rebar_dropped_total += 1
	_mark_pending_raw()
	destroyed_total += 1
	cells_destroyed.emit(destroyed_total)
	var positions: Array[Vector3] = [p]
	var mats := PackedByteArray([mat])
	cracks_broken.emit(positions, mats)
	if not _quiet:
		_check_barrels(positions)


func _drop_rim_job(job: Dictionary) -> void:
	var positions: Array[Vector3] = []
	var mats := PackedByteArray()
	for cell in job["cells"]:
		var c: Vector3i = cell
		if _grid[_idx(c.x, c.y, c.z)] != VoxelMaterials.ASPHALT:
			continue
		var p := _cell_pos(c.x, c.y, c.z)
		if _remove_cell(c.x, c.y, c.z) != 0:
			positions.append(p)
			mats.append(VoxelMaterials.ASPHALT)
	if positions.is_empty():
		return
	_rim_dropped_total += positions.size()
	_mark_pending_raw()
	destroyed_total += positions.size()
	cells_destroyed.emit(destroyed_total)
	cracks_broken.emit(positions, mats)
	if not _quiet:
		region_destroyed.emit(_bounds_of(positions))
	_check_barrels(positions)


func rim_stats() -> Dictionary:
	return {"dropped": _rim_dropped_total, "last_delay_ms": _rim_last_delay_ms, "jobs": _rim_jobs.size()}


func rebar_stats() -> Dictionary:
	return {
		"held": _rebar_held_total,
		"dropped": _rebar_dropped_total,
		"pending": _rebar_holds.size(),
		"region_solid": _rebar_region_solid,
		"region_rebar": _rebar_region_rebar,
		"region_cap": _rebar_region_cap,
		"peak": _rebar_active_peak,
		"scope_rebar": _rebar_window.size(),
	}


func crack_cost_stats() -> Dictionary:
	return {
		"steps": _crack_steps,
		"usec_total": _crack_usec_total,
		"usec_max": _crack_usec_max,
		"blocked_mat": _crack_blocked_mat,
		"removed": _crack_removed.size(),
	}


func load_stats() -> Dictionary:
	var out := _load_last.duplicate()
	out["usec"] = _load_last_usec
	out["usec_total"] = _load_usec_total
	out["usec_max"] = _load_usec_max
	out["passes"] = _load_passes
	out["total_base_lost"] = _load_base_total
	out["total_both_ends"] = _load_both_total
	out["total_sagging"] = _load_sag_total
	return out


func glass_last_carve() -> int:
	return _glass_last_carve


func _physics_process(_delta: float) -> void:
	if _cracks.is_empty():
		return
	_crack_clock += 1
	if _crack_clock % CRACK_TICK_FRAMES != 0:
		return
	FrameProfiler.enter("physics_script")
	_crack_step()
	FrameProfiler.leave()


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
	var cx := gx >> 6
	var cz := gz >> 6
	if cx < 0 or cz < 0 or cx >= CHUNK_COUNT.x or cz >= CHUNK_COUNT.y:
		return null
	return chunks[(cz << 2) + cx]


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


## Piece 38: register a framed building. Inside it concrete floors take
## support only from concrete (columns, core) and never from brick infill,
## wood or glass. The world box is used for the full-building support pass
## when a ground support is cut.
func register_framed_zone(x0: int, y0: int, z0: int, x1: int, y1: int, z1: int, core: Array = []) -> void:
	if _framed.size() != WORLD_CELLS.x * WORLD_CELLS.y * WORLD_CELLS.z:
		_framed.resize(WORLD_CELLS.x * WORLD_CELLS.y * WORLD_CELLS.z)
		_framed.fill(0)
	for gz in range(maxi(0, z0), mini(WORLD_CELLS.z - 1, z1) + 1):
		for gy in range(maxi(0, y0), mini(WORLD_CELLS.y - 1, y1) + 1):
			for gx in range(maxi(0, x0), mini(WORLD_CELLS.x - 1, x1) + 1):
				_framed[_idx(gx, gy, gz)] = 1
	var lo := Vector3(float(x0) * CELL, float(y0) * CELL, float(z0) * CELL)
	var hi := Vector3(float(x1 + 1) * CELL, float(y1 + 1) * CELL, float(z1 + 1) * CELL)
	framed_zones.append(AABB(lo, hi - lo))
	framed_cores.append(core.duplicate())
	_framed_cache.append(PackedInt32Array())
	_framed_cache_ver.append(0)
	_framed_apply_gi.append(PackedInt32Array())
	_framed_apply_li.append(PackedInt32Array())
	_framed_version += 1


## Support path step inside a framed building: support may flow from a
## stronger material to a weaker one, never from brick/wood/glass up into
## concrete.
func _framed_bear(from_i: int, to_i: int) -> bool:
	if _framed.is_empty():
		return true
	if _framed[from_i] == 0 and _framed[to_i] == 0:
		return true
	return MAT_RANK[_grid[to_i]] <= MAT_RANK[_grid[from_i]]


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
	var span: float = SPAN_BY_ID[mat] if mat >= 0 and mat < SPAN_BY_ID.size() else 4.0
	if not _framed.is_empty() and _framed[i] != 0:
		if mat == VoxelMaterials.CONCRETE or mat == VoxelMaterials.WOOD:
			span = FRAMED_CONCRETE_SPAN
		elif mat == VoxelMaterials.BRICK:
			span = 6.0
	var dmg := int(_damage[i])
	if dmg > 0 and (mat == VoxelMaterials.CONCRETE or mat == VoxelMaterials.WOOD or mat == VoxelMaterials.BRICK or mat == VoxelMaterials.ASPHALT):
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
	FrameProfiler.enter("cb_seed")
	var queue: Array[int] = []
	var xs := WORLD_CELLS.x
	var layer := xs * WORLD_CELLS.y
	# Piece 16: one pass over the box resets solid cells and seeds boundary
	# cells. Seed reads only look outside the box, so merging the old reset pass
	# and seed pass gives the same support values in half the loops.
	for gz in range(box_min.z, box_max.z + 1):
		for gy in range(box_min.y, box_max.y + 1):
			for gx in range(box_min.x, box_max.x + 1):
				var i := gx + xs * (gy + WORLD_CELLS.y * gz)
				if _grid[i] == 0:
					continue
				_support[i] = UNKNOWN
				if gy <= GROUND_TOP:
					_support[i] = 0
					queue.append(i)
					continue
				var best := UNKNOWN
				# A cell standing on a supported cell starts a new column.
				if gy == box_min.y and gy > 0:
					var below := i - xs
					if _grid[below] != 0 and _support[below] < UNKNOWN and _framed_bear(below, i):
						best = _support[below] if _grid[below] == _grid[i] else 0
				# Side cells of the box: one extra step.
				if gx == box_min.x and gx > 0:
					var west := i - 1
					if _grid[west] != 0 and _support[west] < UNKNOWN and _framed_bear(west, i):
						best = mini(best, _support[west] + 1)
				if gx == box_max.x and gx + 1 < xs:
					var east := i + 1
					if _grid[east] != 0 and _support[east] < UNKNOWN and _framed_bear(east, i):
						best = mini(best, _support[east] + 1)
				if gz == box_min.z and gz > 0:
					var north := i - layer
					if _grid[north] != 0 and _support[north] < UNKNOWN and _framed_bear(north, i):
						best = mini(best, _support[north] + 1)
				if gz == box_max.z and gz + 1 < WORLD_CELLS.z:
					var south := i + layer
					if _grid[south] != 0 and _support[south] < UNKNOWN and _framed_bear(south, i):
						best = mini(best, _support[south] + 1)
				if best <= MAX_SUPPORT:
					_support[i] = best
					queue.append(i)
	FrameProfiler.leave()
	# The wave must reach sideways into the walls, but not flood the whole
	# block: a few metres around the box is enough to carry the span.
	FrameProfiler.enter("cb_relax")
	_relax(queue, Vector3i(maxi(0, box_min.x - 6), maxi(0, box_min.y - 6), maxi(0, box_min.z - 6)),
		Vector3i(mini(WORLD_CELLS.x - 1, box_max.x + 6), mini(WORLD_CELLS.y - 1, box_max.y + 6), mini(WORLD_CELLS.z - 1, box_max.z + 6)))
	FrameProfiler.leave()
	_apply_framed_concrete_support(box_min, box_max)


## Piece 38: concrete floors and roofs inside a framed building take support
## only through concrete from a grounded concrete cell (the core column and
## the stair feet). Brick infill, wood runners and glass never carry them.
## This runs over the whole footprint, so a slice pass still sees the core.
##
## Piece 12: the breadth-first result is cached per zone for the current
## concrete layout. A pass rebuilds it only after a concrete cell was removed;
## later passes copy the cached values for the band the support pass can touch.
func _apply_framed_concrete_support(box_min: Vector3i, box_max: Vector3i) -> void:
	if framed_zones.is_empty():
		return
	var xs := WORLD_CELLS.x
	var ys := WORLD_CELLS.y
	while _framed_cache.size() < framed_zones.size():
		_framed_cache.append(PackedInt32Array())
	while _framed_cache_ver.size() < framed_zones.size():
		_framed_cache_ver.append(0)
	while _framed_apply_gi.size() < framed_zones.size():
		_framed_apply_gi.append(PackedInt32Array())
		_framed_apply_li.append(PackedInt32Array())
	for zi in framed_zones.size():
		var zone: AABB = framed_zones[zi]
		var zx0 := int(round(zone.position.x / CELL))
		var zy0 := int(round(zone.position.y / CELL))
		var zz0 := int(round(zone.position.z / CELL))
		var zx1 := int(round(zone.end.x / CELL)) - 1
		var zy1 := int(round(zone.end.y / CELL)) - 1
		var zz1 := int(round(zone.end.z / CELL)) - 1
		if box_max.x < zx0 or box_min.x > zx1 or box_max.y < zy0 or box_min.y > zy1 or box_max.z < zz0 or box_min.z > zz1:
			continue
		var bw := zx1 - zx0 + 1
		var bh := zy1 - zy0 + 1
		var bd := zz1 - zz0 + 1
		var cache := _framed_cache[zi]
		var recompute := cache.size() != bw * bh * bd or int(_framed_cache_ver[zi]) != _framed_version
		if recompute:
			cache = PackedInt32Array()
			cache.resize(bw * bh * bd)
			# -2 = not concrete, -1 = concrete not reached from the ground.
			cache.fill(-2)
			var queue: Array[int] = []
			var apply_gi := PackedInt32Array()
			var apply_li := PackedInt32Array()
			for lz in bd:
				var gz_base := xs * ys * (zz0 + lz)
				for ly in bh:
					var row_base := gz_base + xs * (zy0 + ly)
					var li_row := bw * (ly + bh * lz)
					for lx in bw:
						var gi := row_base + zx0 + lx
						if _grid[gi] != VoxelMaterials.CONCRETE:
							continue
						var li := lx + li_row
						if ly == 0:
							cache[li] = 0
							queue.append(li)
						else:
							cache[li] = -1
						if _framed[gi] != 0:
							apply_gi.append(gi)
							apply_li.append(li)
			var head := 0
			while head < queue.size():
				var li: int = queue[head]
				head += 1
				var lx := li % bw
				var t := li / bw
				var ly := t % bh
				var lz := t / bh
				var d := cache[li] + 1
				if lx > 0:
					var ni := li - 1
					if cache[ni] == -1:
						cache[ni] = d
						queue.append(ni)
				if lx + 1 < bw:
					var ni := li + 1
					if cache[ni] == -1:
						cache[ni] = d
						queue.append(ni)
				if ly > 0:
					var ni := li - bw
					if cache[ni] == -1:
						cache[ni] = d
						queue.append(ni)
				if ly + 1 < bh:
					var ni := li + bw
					if cache[ni] == -1:
						cache[ni] = d
						queue.append(ni)
				if lz > 0:
					var ni := li - bw * bh
					if cache[ni] == -1:
						cache[ni] = d
						queue.append(ni)
				if lz + 1 < bd:
					var ni := li + bw * bh
					if cache[ni] == -1:
						cache[ni] = d
						queue.append(ni)
			_framed_cache[zi] = cache
			_framed_cache_ver[zi] = _framed_version
			_framed_apply_gi[zi] = apply_gi
			_framed_apply_li[zi] = apply_li
		if recompute:
			# A rebuilt cache writes the framed concrete cells it holds.
			var agi: PackedInt32Array = _framed_apply_gi[zi]
			var ali: PackedInt32Array = _framed_apply_li[zi]
			for k in agi.size():
				var dvw: int = cache[ali[k]]
				_support[agi[k]] = UNKNOWN if dvw < 0 else mini(dvw, MAX_SUPPORT)
			continue
		# The support pass and its six-cell relax ring are the only places that
		# can change support inside this zone. A cached pass writes only the
		# band it could have changed.
		var lx0 := maxi(0, box_min.x - 6 - zx0)
		var lx1 := mini(bw - 1, box_max.x + 6 - zx0)
		var ly0 := maxi(0, box_min.y - 6 - zy0)
		var ly1 := mini(bh - 1, box_max.y + 6 - zy0)
		var lz0 := maxi(0, box_min.z - 6 - zz0)
		var lz1 := mini(bd - 1, box_max.z + 6 - zz0)
		for lz in range(lz0, lz1 + 1):
			var gz_base := xs * ys * (zz0 + lz)
			for ly in range(ly0, ly1 + 1):
				var row_base := gz_base + xs * (zy0 + ly)
				var li_base := bw * (ly + bh * lz) + lx0
				for lx in range(lx0, lx1 + 1):
					var gi := row_base + zx0 + lx
					if _framed[gi] == 0:
						continue
					var dv := cache[li_base + (lx - lx0)]
					if dv == -2:
						continue
					_support[gi] = UNKNOWN if dv < 0 else mini(dv, MAX_SUPPORT)

func _relax(queue: Array[int], low := Vector3i(-1, -1, -1), high := Vector3i(-1, -1, -1)) -> void:
	# Piece 12: the old relax pass was a stack worklist that popped a cell
	# every time a neighbour lowered its support, and called _framed_bear for
	# every edge. A slice pass around a 6 x 4 x 6 cell box could push tens of
	# thousands of pops; make that 50-60 ms under a slow host. This is the same
	# least-fixpoint relaxation with a bucket queue over the 0..MAX_SUPPORT
	# range: each cell is processed at its final value, and _framed_bear is
	# inlined. Edge rules and bound checks match the old pass exactly.
	var xs := WORLD_CELLS.x
	var ys := WORLD_CELLS.y
	var zs := WORLD_CELLS.z
	var layer := xs * ys
	var bounded := low.x >= 0
	var lowx := low.x
	var lowy := low.y
	var lowz := low.z
	var highx := high.x
	var highy := high.y
	var highz := high.z
	var grid := _grid
	var support := _support
	var framed_on := not _framed.is_empty()
	var framed := _framed
	var buckets: Array = []
	for _b in MAX_SUPPORT + 1:
		buckets.append([])
	for idx in queue:
		var sv: int = support[idx]
		if sv <= MAX_SUPPORT:
			(buckets[sv] as Array).append(idx)
	var d := 0
	while d <= MAX_SUPPORT:
		var bucket: Array = buckets[d]
		if bucket.is_empty():
			d += 1
			continue
		var i: int = bucket.pop_back()
		if int(support[i]) != d:
			continue
		var cur := d
		var mat_i: int = grid[i]
		var rank_i: int = MAT_RANK[mat_i]
		var fr_i: int = framed[i] if framed_on else 0
		var x := i % xs
		var t := i / xs
		var y := t % ys
		var z := t / ys
		if y + 1 < ys:
			# Same material carries the span up a column; a new material starts
			# a fresh column (a metal vent on a concrete roof is supported).
			var up := i + xs
			var gup: int = grid[up]
			if gup != 0 and (not bounded or (x >= lowx and x <= highx and y + 1 <= highy and z >= lowz and z <= highz)):
				var bear: bool = (not framed_on) or (fr_i == 0 and framed[up] == 0) or MAT_RANK[gup] <= rank_i
				if bear:
					var up_value := cur if gup == mat_i else 0
					if up_value < int(support[up]):
						support[up] = up_value
						(buckets[up_value] as Array).append(up)
						if up_value < cur:
							d = up_value
		var nv := cur + 1
		if nv > MAX_SUPPORT:
			continue
		if y > 0:
			var down := i - xs
			var gd: int = grid[down]
			if gd != 0 and (not bounded or (x >= lowx and x <= highx and y - 1 >= lowy and z >= lowz and z <= highz)) \
					and nv < int(support[down]) \
					and ((not framed_on) or (fr_i == 0 and framed[down] == 0) or MAT_RANK[gd] <= rank_i):
				support[down] = nv
				(buckets[nv] as Array).append(down)
		if x > 0:
			var west := i - 1
			var gw: int = grid[west]
			if gw != 0 and (not bounded or (x - 1 >= lowx and z >= lowz and z <= highz)) \
					and nv < int(support[west]) \
					and ((not framed_on) or (fr_i == 0 and framed[west] == 0) or MAT_RANK[gw] <= rank_i):
				support[west] = nv
				(buckets[nv] as Array).append(west)
		if x + 1 < xs:
			var east := i + 1
			var ge: int = grid[east]
			if ge != 0 and (not bounded or (x + 1 <= highx and z >= lowz and z <= highz)) \
					and nv < int(support[east]) \
					and ((not framed_on) or (fr_i == 0 and framed[east] == 0) or MAT_RANK[ge] <= rank_i):
				support[east] = nv
				(buckets[nv] as Array).append(east)
		if z > 0:
			var north := i - layer
			var gn: int = grid[north]
			if gn != 0 and (not bounded or (x >= lowx and x <= highx and z - 1 >= lowz)) \
					and nv < int(support[north]) \
					and ((not framed_on) or (fr_i == 0 and framed[north] == 0) or MAT_RANK[gn] <= rank_i):
				support[north] = nv
				(buckets[nv] as Array).append(north)
		if z + 1 < zs:
			var south := i + layer
			var gs: int = grid[south]
			if gs != 0 and (not bounded or (x >= lowx and x <= highx and z + 1 <= highz)) \
					and nv < int(support[south]) \
					and ((not framed_on) or (fr_i == 0 and framed[south] == 0) or MAT_RANK[gs] <= rank_i):
				support[south] = nv
				(buckets[nv] as Array).append(south)

# --- destruction -------------------------------------------------------------

## Piece 16: scans the blast ball chunk by chunk and writes its removed cells
## into the world grid. Whole chunks outside the ball are skipped, each solid
## row bit mask skips air rows without a square root, and a cheap cell multiply
## makes the ragged edge instead of an RNG call per solid cell.
## Piece 17: the sphere row range is computed once per (z, y) layer and shared
## by the chunks in that row; chunks outside the x chord are not visited, a row
## is rejected by its nearest chunk cell before the square root, and the exact
## row/block masks keep the limits tight. List entries pack the local cell
## index with the cell damage level in bits 18-19.
func _scan_slice(center: Vector3, reach: float, gz_begin: int, gz_end: int,
		limit_sq: PackedFloat32Array, limit_hi: PackedFloat32Array,
		limit_core: PackedFloat32Array, mask_lim_sq: PackedFloat32Array,
		mask_lim0_sq: PackedFloat32Array, mat_min_each: PackedFloat32Array) -> Dictionary:
	var positions: Array[Vector3] = []
	var materials := PackedByteArray()
	var raw_pending := _raw_pending
	var lists: Array = []
	var n_chunks := chunks.size()
	lists.resize(n_chunks)
	var center_x := center.x
	var center_y := center.y
	var center_z := center.z
	var reach_sq := reach * reach
	var min_y := maxi(0, int(floor((center.y - reach) / CELL)))
	var max_y := mini(WORLD_CELLS.y - 1, int(ceil((center.y + reach) / CELL)))
	var layer := WORLD_CELLS.x * WORLD_CELLS.y
	var above := 0
	var cell_size := CELL
	var half_cell := cell_size * 0.5
	var grid := _grid
	var damage := _damage
	var cw := CHUNK_COUNT.x
	var min_cx := clampi(int(floor((center_x - reach) / (64.0 * cell_size))), 0, cw - 1)
	var max_cx := clampi(int(floor((center_x + reach) / (64.0 * cell_size))), 0, cw - 1)
	var min_cz := gz_begin >> 6
	var max_cz := gz_end >> 6
	# Piece 17: clean rows carve by material x-range from 64-bit row bitsets:
	# a cell goes for sure inside the worst-case roll radius, and only the thin
	# fringe ring needs the distance and hash roll test. Rows that already hold
	# damaged cells use the exact per-cell path so damage limits stay exact.
	for cz in range(min_cz, max_cz + 1):
		var z0c := cz << 6
		var lz_lo := maxi(gz_begin - z0c, 0)
		var lz_hi := mini(gz_end - z0c, 63)
		for cx in range(min_cx, max_cx + 1):
			var cidx := cz * cw + cx
			var chunk = chunks[cidx]
			var solid_rows: PackedInt64Array = chunk._solid_rows
			var row_mats: PackedInt32Array = chunk._row_mats
			var row_dmg: PackedByteArray = chunk._row_dmg
			var row_bits: PackedInt64Array = chunk._row_bits
			var x0c := cx << 6
			var x_world := (x0c + 0.5) * cell_size - center_x
			var xbase := x0c * cell_size + half_cell
			var xchunk_lo := (x0c + 0.5) * cell_size
			var xchunk_hi := (x0c + 63.5) * cell_size
			var nx := center_x
			if nx < xchunk_lo:
				nx = xchunk_lo
			elif nx > xchunk_hi:
				nx = xchunk_hi
			var dx_chunk := nx - center_x
			var dx_chunk_sq := dx_chunk * dx_chunk
			for lz in range(lz_lo, lz_hi + 1):
				var srow: int = solid_rows[lz]
				if srow == 0:
					continue
				var gz := z0c + lz
				var dz := (gz + 0.5) * cell_size - center_z
				var left_z := reach_sq - dz * dz
				if left_z <= 0.0:
					continue
				var yspan := sqrt(left_z)
				var ly_lo := maxi(min_y, int(floor((center_y - yspan) * 2.0)))
				var ly_hi := mini(max_y, int(ceil((center_y + yspan) * 2.0)))
				var lz_row := lz * 48
				var zpos := (gz + 0.5) * cell_size
				var z_layer := layer * gz
				var row_base_z := lz * 3072
				for ly in range(ly_lo, ly_hi + 1):
					if (srow & (1 << ly)) == 0:
						continue
					var dy := (ly + 0.5) * cell_size - center_y
					var dyz := dy * dy + dz * dz
					var half_sq := reach_sq - dyz
					if half_sq <= 0.0 or dx_chunk_sq > half_sq:
						continue
					var row := ly + lz_row
					var rm: int = row_mats[row]
					if rm == 0:
						continue
					var rdmg: int = row_dmg[row]
					var rlim: float = mask_lim0_sq[rm] if rdmg == 0 else mask_lim_sq[rm]
					if rlim - dyz <= 0.0:
						continue
					var ypos := (ly + 0.5) * cell_size
					var over_ground := ly > GROUND_TOP
					var grid_base := x0c + (ly << 8) + z_layer
					var row_base := (ly << 6) + row_base_z
					var list = lists[cidx]
					var row_removed := 0
					if rdmg == 0:
						var mmask := rm
						while mmask != 0:
							var mbit := mmask & -mmask
							var m: int = VoxelChunk.BIT_POS[mbit]
							mmask &= mmask - 1
							var hi_sq: float = limit_hi[m * 3]
							if dyz > hi_sq:
								continue
							var bidx := m * 3072 + row
							var bits: int = row_bits[bidx]
							if bits == 0:
								continue
							var hi_half := sqrt(hi_sq - dyz) + 0.000001
							var ha := int(ceil((center_x - hi_half) * 2.0 - 0.5)) - x0c
							var hb := int(floor((center_x + hi_half) * 2.0 - 0.5)) - x0c
							if ha < 0:
								ha = 0
							if hb > 63:
								hb = 63
							if ha > hb:
								continue
							var hi_hi := -1 if hb >= 63 else (1 << (hb + 1)) - 1
							var hi_mask := hi_hi & ~((1 << ha) - 1)
							var cand: int = bits & hi_mask
							if cand == 0:
								continue
							var removed := 0
							var core_sq: float = mat_min_each[m]
							if dyz <= core_sq:
								var ch := sqrt(core_sq - dyz) - 0.000001
								var ca := int(ceil((center_x - ch) * 2.0 - 0.5)) - x0c
								var cb := int(floor((center_x + ch) * 2.0 - 0.5)) - x0c
								if ca < 0:
									ca = 0
								if cb > 63:
									cb = 63
								if ca <= cb:
									var c_hi := -1 if cb >= 63 else (1 << (cb + 1)) - 1
									removed = cand & c_hi & ~((1 << ca) - 1)
									cand &= ~removed
							if cand != 0:
								var l2: float = limit_sq[m * 3]
								while cand != 0:
									var lb := cand & -cand
									var lx: int = BIT_INDEX[lb]
									cand &= cand - 1
									var dx := x_world + lx * cell_size
									var d2 := dx * dx + dyz
									if d2 <= core_sq:
										removed |= lb
									elif d2 <= hi_sq:
										var widx := grid_base + lx
										var roll := 0.85 + 0.30 * float((widx * 2654435761) & 4095) * 0.000244140625
										if d2 <= l2 * roll * roll:
											removed |= lb
							if removed == 0:
								continue
							row_bits[bidx] = bits & ~removed
							if list == null:
								list = PackedInt32Array()
								lists[cidx] = list
							var rbits := removed
							while rbits != 0:
								var lb := rbits & -rbits
								var lx: int = BIT_INDEX[lb]
								rbits &= rbits - 1
								var widx := grid_base + lx
								grid[widx] = 0
								damage[widx] = 0
								if m == VoxelMaterials.CONCRETE and not framed_zones.is_empty():
									_framed_version += 1
								raw_pending.append(widx)
								positions.append(Vector3(xbase + lx * cell_size, ypos, zpos))
								materials.append(m)
								list.append(lx + row_base)
								row_removed += 1
					else:
						# Row with damaged cells: exact per-cell test on the row chord.
						var left := rlim - dyz
						if left > half_sq:
							left = half_sq
						if dx_chunk_sq > left:
							continue
						var half := sqrt(left)
						var lo := maxi(x0c, int(floor((center_x - half) * 2.0)))
						var hi := mini(x0c + 63, int(ceil((center_x + half) * 2.0)))
						if lo > hi:
							continue
						var lx := lo & 63
						var lx_end := hi & 63
						var widx := grid_base + lx
						var px := (x0c + lx) * cell_size + half_cell
						while lx <= lx_end:
							var mat: int = grid[widx]
							if mat != 0:
								var dlvl := int(damage[widx])
								var dx := x_world + lx * cell_size
								var d2 := dx * dx + dyz
								var lmi := mat * 3 + dlvl
								if d2 <= limit_hi[lmi]:
									var breaks := d2 <= limit_core[lmi]
									if not breaks:
										var l2v: float = limit_sq[lmi]
										var roll := 0.85 + 0.30 * float((widx * 2654435761) & 4095) * 0.000244140625
										breaks = d2 <= l2v * roll * roll
									if breaks:
										if list == null:
											list = PackedInt32Array()
											lists[cidx] = list
										grid[widx] = 0
										damage[widx] = 0
										if mat == VoxelMaterials.CONCRETE and not framed_zones.is_empty():
											_framed_version += 1
										raw_pending.append(widx)
										var bmat := mat * 3072 + row
										row_bits[bmat] = row_bits[bmat] & ~(1 << lx)
										positions.append(Vector3(px, ypos, zpos))
										materials.append(mat)
										list.append(lx + row_base + (dlvl << 18))
										row_removed += 1
							lx += 1
							widx += 1
							px += cell_size
					if over_ground:
						above += row_removed
			chunk._row_bits = row_bits
	return {"positions": positions, "materials": materials, "lists": lists, "above": above}


## Carves a sphere out of the grid. Returns {positions, materials, count}.
func destroy_sphere(center: Vector3, radius: float) -> Dictionary:
	var reach := radius * 1.4
	var min_z := maxi(0, int(floor((center.z - reach) / CELL)))
	var max_z := mini(WORLD_CELLS.z - 1, int(ceil((center.z + reach) / CELL)))

	# Piece 15: the ball scan reads solid blocks directly, writes removals in
	# place (no shared PackedByteArray copy) and clears chunks in one bulk pass.
	# FX setup is warmed at load, so nothing per blast lives in this path.
	FrameProfiler.enter("carve")
	FrameProfiler.enter("carve_scan")
	# Piece 17: the limit tables depend only on the radius, so a repeated blast
	# of the same size (rockets, C4, the bench case) reuses them.
	var table_key := int(round(radius * 1000.0))
	var tables: Dictionary = _blast_tables.get(table_key, {})
	if tables.is_empty():
		var limit_sq := PackedFloat32Array()
		limit_sq.resize(VoxelMaterials.COUNT * 3)
		var mat_max := PackedFloat32Array()
		mat_max.resize(VoxelMaterials.COUNT)
		for mat_i in range(1, VoxelMaterials.COUNT):
			var mat_r := radius * float(VoxelMaterials.RESISTANCE[mat_i])
			var best := 0.0
			for dmg_i in 3:
				var lim := mat_r * (1.0 + float(DAMAGE_BLAST[dmg_i]))
				var l2 := lim * lim
				limit_sq[mat_i * 3 + dmg_i] = l2
				if l2 > best:
					best = l2
			mat_max[mat_i] = best
		var mat_min := PackedFloat32Array()
		mat_min.resize(VoxelMaterials.COUNT)
		var limit_hi := PackedFloat32Array()
		var limit_core := PackedFloat32Array()
		limit_hi.resize(VoxelMaterials.COUNT * 3)
		limit_core.resize(VoxelMaterials.COUNT * 3)
		var mat_min_each := PackedFloat32Array()
		mat_min_each.resize(VoxelMaterials.COUNT)
		for mat_i in range(1, VoxelMaterials.COUNT):
			var lo_lim := limit_sq[mat_i * 3]
			for dmg_i in range(1, 3):
				lo_lim = minf(lo_lim, limit_sq[mat_i * 3 + dmg_i])
			mat_min[mat_i] = lo_lim * 0.7225
			mat_min_each[mat_i] = lo_lim * 0.7225
			for dmg_i in 3:
				limit_hi[mat_i * 3 + dmg_i] = limit_sq[mat_i * 3 + dmg_i] * 1.3225
				limit_core[mat_i * 3 + dmg_i] = limit_sq[mat_i * 3 + dmg_i] * 0.7225
		var mat_d0 := PackedFloat32Array()
		mat_d0.resize(VoxelMaterials.COUNT)
		for mat_i in range(1, VoxelMaterials.COUNT):
			mat_d0[mat_i] = limit_sq[mat_i * 3]
		var mask_lim_sq := PackedFloat32Array()
		var mask_lim0_sq := PackedFloat32Array()
		mask_lim_sq.resize(128)
		mask_lim0_sq.resize(128)
		for mask_i in range(1, 128):
			var best := 0.0
			var best0 := 0.0
			for mat_i in range(1, VoxelMaterials.COUNT):
				if (mask_i & (1 << mat_i)) != 0:
					if mat_max[mat_i] > best:
						best = mat_max[mat_i]
					if mat_d0[mat_i] > best0:
						best0 = mat_d0[mat_i]
			mask_lim_sq[mask_i] = best * 1.3225
			mask_lim0_sq[mask_i] = best0 * 1.3225
		tables = {
			"limit": limit_sq, "mask_lim": mask_lim_sq, "mask_lim0": mask_lim0_sq,
			"limit_hi": limit_hi, "limit_core": limit_core, "mat_min": mat_min_each,
		}
		_blast_tables[table_key] = tables
	var limit_sq: PackedFloat32Array = tables["limit"]
	var mask_lim_sq: PackedFloat32Array = tables["mask_lim"]
	var mask_lim0_sq: PackedFloat32Array = tables["mask_lim0"]
	var limit_hi: PackedFloat32Array = tables["limit_hi"]
	var limit_core: PackedFloat32Array = tables["limit_core"]
	var mat_min_each: PackedFloat32Array = tables["mat_min"]
	var res: Dictionary = _scan_slice(center, reach, min_z, max_z, limit_sq, limit_hi, limit_core, mask_lim_sq, mask_lim0_sq, mat_min_each)
	var positions: Array[Vector3] = res["positions"]
	var materials: PackedByteArray = res["materials"]
	var lists: Array = res["lists"]
	_destroyed_above += int(res["above"])
	_glass_last_carve = 0
	for mat_i in materials:
		if int(mat_i) == VoxelMaterials.GLASS:
			_glass_last_carve += 1
	FrameProfiler.leave()
	FrameProfiler.enter("carve_bulk")
	for ci in chunks.size():
		var list = lists[ci]
		if list != null and not (list as PackedInt32Array).is_empty():
			chunks[ci].remove_cells_bulk(list)
	FrameProfiler.leave()
	FrameProfiler.leave()
	_queue_asphalt_rim(center, radius)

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
	FrameProfiler.enter("carve")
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
	FrameProfiler.leave()
	return _result(positions, materials, true)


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
	FrameProfiler.enter("carve")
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
	FrameProfiler.leave()
	return _result(positions, materials, true)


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

	FrameProfiler.enter("carve")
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
	FrameProfiler.leave()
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

	FrameProfiler.enter("carve")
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
	FrameProfiler.leave()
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
	FrameProfiler.enter("carve")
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
	FrameProfiler.leave()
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
	# Piece 11: bound the scan by the line segment itself, not a cube around
	# its start. The old reach box around center was 108 cells on every axis
	# for the 26 m sonic line: 1.26 million cell checks and a ~95 ms main
	# thread stall on every sonic shot. The segment box is the same set of
	# cells to test, just without the empty space beside and behind the line.
	var reach := maxf(radius, glass_radius) + 1.0
	var lo := center
	var hi := center
	for d in dirs:
		var end := center + d * length
		lo = Vector3(minf(lo.x, end.x), minf(lo.y, end.y), minf(lo.z, end.z))
		hi = Vector3(maxf(hi.x, end.x), maxf(hi.y, end.y), maxf(hi.z, end.z))
	var min_x := maxi(0, int(floor((lo.x - reach) / CELL)))
	var max_x := mini(WORLD_CELLS.x - 1, int(ceil((hi.x + reach) / CELL)))
	var min_y := maxi(0, int(floor((lo.y - reach) / CELL)))
	var max_y := mini(WORLD_CELLS.y - 1, int(ceil((hi.y + reach) / CELL)))
	var min_z := maxi(0, int(floor((lo.z - reach) / CELL)))
	var max_z := mini(WORLD_CELLS.z - 1, int(ceil((hi.z + reach) / CELL)))
	var radius_sq := radius * radius
	var glass_sq := glass_radius * glass_radius

	FrameProfiler.enter("carve")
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
	FrameProfiler.leave()
	return _result(positions, materials)


## Recomputes support near a box, takes the cells that now hang too far and
## returns them grouped as falling chunks. Used by the collapse manager.
func collapse_box(box: AABB, max_cells: int) -> Dictionary:
	FrameProfiler.enter("carve")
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
	FrameProfiler.enter("cb_support")
	_update_support(box_min, box_max)
	last_support_usec = Time.get_ticks_usec() - pass_start
	FrameProfiler.leave()

	# Take the worst cells first: the heaviest, longest hang goes before the
	# edges do. A floor with a hole in the middle sags from the middle out, so
	# the rest of it is still hanging when the first batch falls. Severity goes
	# into eight buckets, because a sort of thousands of cells costs more than
	# the whole collapse pass should.
	FrameProfiler.enter("cb_collect")
	# Piece 12: the collect pass walks the whole box for every collapse release.
	# Keep the arrays local, precompute the solid load above each column once,
	# inline the support test and store only the grid index per bucket. The old
	# path called is_supported_cell, _load_above, _support_sides and built a
	# Vector3i/Vector/dictionary for every unsupported cell.
	var grid := _grid
	var support := _support
	var strain := _strain
	var framed := _framed
	var dmg_arr := _damage
	var xs := WORLD_CELLS.x
	var ys := WORLD_CELLS.y
	var layer := xs * ys
	var bw := box_max.x - box_min.x + 1
	var bh := box_max.y - box_min.y + 1
	var bd := box_max.z - box_min.z + 1
	# Piece 19: cheap load pass on the same affected box only. It counts the
	# solid load above each cell and how the column is carried, then the collect
	# pass below reads these numbers. Timed as its own step for the reports.
	var load_started := Time.get_ticks_usec()
	FrameProfiler.enter("cb_load")
	var loads := PackedInt32Array()
	loads.resize(bw * bh * bd)
	var region_solid := 0
	var region_rebar := 0
	var rebar_cells := PackedInt32Array()
	for gz in range(box_min.z, box_max.z + 1):
		for gx in range(box_min.x, box_max.x + 1):
			var above := 0
			var col := ((gz - box_min.z) * bw + (gx - box_min.x)) * bh
			for gy in range(ys - 1, box_min.y - 1, -1):
				var i := gx + xs * (gy + ys * gz)
				var ly := gy - box_min.y
				if ly < bh:
					loads[col + ly] = above
					var cell_mat := int(grid[i])
					if cell_mat != 0:
						region_solid += 1
						if gy > GROUND_TOP and (cell_mat == VoxelMaterials.CONCRETE or cell_mat == VoxelMaterials.BRICK):
							region_rebar += 1
							rebar_cells.append(i)
				if grid[i] != 0:
					above += 1
	_load_last_usec = Time.get_ticks_usec() - load_started
	FrameProfiler.leave()
	# Piece 20/23/24: the rebar hold limit scales with the affected region's
	# rebar volume (half the unique rebar cells in the rolling window, minimum
	# 6). At the 10 Hz sweep the window is reset to the cells of the latest
	# pass (old region cells drop at once), so the cap follows the current
	# region instead of holding a big region's high cap into a small box.
	if _rebar_window_sweep_at < 0.0 or _time - _rebar_window_sweep_at >= 0.10:
		# Reset the window to the cells of the latest pass: older regions drop
		# at once, so a big region cannot leave a high cap into a small box.
		_rebar_window_sweep_at = _time
		_rebar_window.clear()
	for ri in rebar_cells:
		_rebar_window[ri] = true
	_rebar_region_solid = region_solid
	_rebar_region_rebar = region_rebar
	_rebar_region_cap = maxi(REBAR_REGION_MIN, int(round(float(_rebar_window.size()) * REBAR_SCOPE_FRACTION)))
	var load_base_lost := 0
	var load_both_ends := 0
	var load_sagging := 0
	var load_supported_span := 0
	var rebar_this_pass := 0
	var buckets := []
	for _i in 8:
		buckets.append([])
	for lz in bd:
		var gz := box_min.z + lz
		for ly in bh:
			var gy := box_min.y + ly
			var row := layer * gz + xs * gy
			for lx in bw:
				var gx := box_min.x + lx
				var i := row + gx
				var mat := int(grid[i])
				if mat == 0:
					continue
				var raw := int(support[i])
				var unsupported := false
				var overloaded := false
				var dmg := int(dmg_arr[i])
				# Piece 21: a badly cracked cell gives way in the normal collapse
				# decision. Crack fronts only mark; this pass makes the body.
				if dmg >= MAX_DAMAGE and mat != VoxelMaterials.METAL and mat != VoxelMaterials.ASPHALT:
					unsupported = true
				if unsupported:
					overloaded = true
				elif raw == UNKNOWN:
					unsupported = true
					overloaded = true
				else:
					var value := float(raw) + float(strain[i])
					var span: float = SPAN_BY_ID[mat] if mat < SPAN_BY_ID.size() else 4.0
					if not framed.is_empty() and framed[i] != 0:
						if mat == VoxelMaterials.CONCRETE or mat == VoxelMaterials.WOOD:
							span = FRAMED_CONCRETE_SPAN
						elif mat == VoxelMaterials.BRICK:
							span = 6.0
					if dmg > 0 and (mat == VoxelMaterials.CONCRETE or mat == VoxelMaterials.WOOD or mat == VoxelMaterials.BRICK or mat == VoxelMaterials.ASPHALT):
						span *= float(DAMAGE_SPAN[dmg])
					if value > span:
						unsupported = true
						overloaded = true
					elif value > span * 0.55 and (mat == VoxelMaterials.CONCRETE or mat == VoxelMaterials.WOOD):
						overloaded = true
						load_sagging += 1
						var load_v := loads[((lz * bw + lx) * bh) + ly]
						var cap := span * (1.0 - minf(0.45, float(load_v) / (span * 4.0)))
						if value > cap:
							unsupported = true
						elif value > span * 0.9:
							var near_sides := 0
							if gx > 0 and grid[i - 1] != 0 and int(support[i - 1]) < raw:
								near_sides += 1
							if gx + 1 < xs and grid[i + 1] != 0 and int(support[i + 1]) < raw:
								near_sides += 1
							if gz > 0 and grid[i - layer] != 0 and int(support[i - layer]) < raw:
								near_sides += 1
							if gz + 1 < WORLD_CELLS.z and grid[i + layer] != 0 and int(support[i + layer]) < raw:
								near_sides += 1
							if near_sides <= 1:
								unsupported = true
				# Load pass rules, applied only to cells that already bend or
				# hang (or lost the support below). A sound thin wall stays up.
				if overloaded:
					# Only a cell with no support at all, or already over 90% of its
					# span, is forced down by the load pass. Cells that only bend
					# are counted and left to the normal sag rule.
					var force_load: bool = raw == UNKNOWN
					if not force_load:
						var span_lim: float = SPAN_BY_ID[mat] if mat < SPAN_BY_ID.size() else 4.0
						if not framed.is_empty() and framed[i] != 0:
							if mat == VoxelMaterials.CONCRETE or mat == VoxelMaterials.WOOD:
								span_lim = FRAMED_CONCRETE_SPAN
							elif mat == VoxelMaterials.BRICK:
								span_lim = 6.0
						force_load = float(raw) + float(strain[i]) > span_lim * 0.90
					# 1. A column that lost its base drops.
					if gy > GROUND_TOP and grid[i - xs] == 0:
						load_base_lost += 1
						# A column-like cell (solid above, solid on both horizontal
						# axes) with air below has lost its base and must drop. A
						# one-cell wall or a horizontal slab does not match.
						if gy + 1 < WORLD_CELLS.y and grid[i + xs] != 0:
							var solid_n := 0
							if gx > 0 and grid[i - 1] != 0:
								solid_n += 1
							if gx + 1 < xs and grid[i + 1] != 0:
								solid_n += 1
							if gz > 0 and grid[i - layer] != 0:
								solid_n += 1
							if gz + 1 < WORLD_CELLS.z and grid[i + layer] != 0:
								solid_n += 1
							if solid_n >= 3:
								force_load = true
						if force_load:
							unsupported = true
					# 2. A span with both opposite ends open drops whole. Only a
					# thin horizontal slab or beam (air above and below), never a
					# vertical wall face.
					var slab_like: bool = gy > 0 and gy + 1 < WORLD_CELLS.y and grid[i + xs] == 0 and grid[i - xs] == 0
					if slab_like and (mat == VoxelMaterials.CONCRETE or mat == VoxelMaterials.WOOD or mat == VoxelMaterials.BRICK):
						var both_x: bool = gx > 0 and gx + 1 < xs and (grid[i - 1] == 0 or int(support[i - 1]) == UNKNOWN) and (grid[i + 1] == 0 or int(support[i + 1]) == UNKNOWN)
						var both_z: bool = gz > 0 and gz + 1 < WORLD_CELLS.z and (grid[i - layer] == 0 or int(support[i - layer]) == UNKNOWN) and (grid[i + layer] == 0 or int(support[i + layer]) == UNKNOWN)
						if both_x or both_z:
							load_both_ends += 1
							if force_load:
								unsupported = true
				if not unsupported:
					continue
				# 3. Concrete and brick keep a few rebar cells hanging. They stay
				# for 0.14-0.20 s, then a reaction job asks for a new collapse pass.
				if (mat == VoxelMaterials.CONCRETE or mat == VoxelMaterials.BRICK) and gy > GROUND_TOP and rebar_this_pass < REBAR_PER_PASS and _rebar_holds.size() < _rebar_region_cap:
					if _rebar_holds.has(i):
						if _time < float(_rebar_holds[i]):
							continue
						_rebar_holds.erase(i)
						_rebar_dropped_total += 1
					else:
						var until_t := _time + REBAR_MIN_S + REBAR_STEP_S * float(rebar_this_pass)
						_rebar_holds[i] = until_t
						_rebar_jobs.append({"at": until_t, "cell": Vector3i(gx, gy, gz), "mat": mat})
						_rebar_held_total += 1
						_rebar_active_peak = maxi(_rebar_active_peak, _rebar_holds.size())
						rebar_this_pass += 1
						continue
				var hang := raw
				if hang == UNKNOWN:
					hang = MAX_SUPPORT
				var sides := 0
				if raw != UNKNOWN:
					if gx > 0 and grid[i - 1] != 0 and int(support[i - 1]) < raw:
						sides += 1
					if gx + 1 < xs and grid[i + 1] != 0 and int(support[i + 1]) < raw:
						sides += 1
					if gz > 0 and grid[i - layer] != 0 and int(support[i - layer]) < raw:
						sides += 1
					if gz + 1 < WORLD_CELLS.z and grid[i + layer] != 0 and int(support[i + layer]) < raw:
						sides += 1
				var load := loads[((lz * bw + lx) * bh) + ly]
				var severity := hang * 2 + load * 3 + (0 if sides >= 2 else 18) + dmg * 26
				var slot := clampi(severity / 12, 0, 7)
				(buckets[slot] as Array).append(i)
	var positions: Array[Vector3] = []
	var materials := PackedByteArray()
	var cells: Array[Vector3i] = []
	for bucket in range(7, -1, -1):
		var list: Array = buckets[bucket]
		for item in list:
			if cells.size() >= max_cells:
				break
			var idx: int = int(item)
			var gx: int = idx % xs
			var t: int = idx / xs
			var gy: int = t % ys
			var gz: int = t / ys
			cells.append(Vector3i(gx, gy, gz))
			positions.append(_cell_pos(gx, gy, gz))
			materials.append(int(grid[idx]))
		if cells.size() >= max_cells:
			break

	FrameProfiler.leave()
	_load_last = {"base_lost": load_base_lost, "both_ends": load_both_ends, "sagging": load_sagging}
	_load_base_total += load_base_lost
	_load_both_total += load_both_ends
	_load_sag_total += load_sagging
	_load_usec_total += _load_last_usec
	_load_usec_max = maxi(_load_usec_max, _load_last_usec)
	_load_passes += 1
	last_collect_usec = Time.get_ticks_usec() - pass_start - last_support_usec
	FrameProfiler.enter("cb_group")
	var group_start := Time.get_ticks_usec()
	var groups := ChunkGrouping.group(cells, materials)
	last_group_usec = Time.get_ticks_usec() - group_start
	FrameProfiler.leave()
	FrameProfiler.enter("cb_remove")
	var bounds := _bounds_of(positions)
	for cell in cells:
		_remove_cell(cell.x, cell.y, cell.z)
	_mark_pending_raw()
	FrameProfiler.leave()
	collapsed_total += cells.size()
	if cells.size() > 0:
		destroyed_total += cells.size()
		cells_destroyed.emit(destroyed_total)
	FrameProfiler.leave()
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


## Piece 18: a big blast beside a building weakens it even when it does not
## touch it. Adds load to solid cells in a ball, strongest next to the hole.
## Brick, wood and glass take more than concrete; framed concrete and metal
## take little. The load stays until RESET MAP.
func add_blast_stress(centre: Vector3, radius: float, strength: float) -> int:
	if radius <= 0.0 or strength <= 0.0:
		return 0
	var min_x := maxi(0, int(floor((centre.x - radius) / CELL)))
	var max_x := mini(WORLD_CELLS.x - 1, int(ceil((centre.x + radius) / CELL)))
	var min_y := maxi(GROUND_TOP + 1, int(floor((centre.y - radius) / CELL)))
	var max_y := mini(WORLD_CELLS.y - 1, int(ceil((centre.y + radius) / CELL)))
	var min_z := maxi(0, int(floor((centre.z - radius) / CELL)))
	var max_z := mini(WORLD_CELLS.z - 1, int(ceil((centre.z + radius) / CELL)))
	var radius_sq := radius * radius
	var count := 0
	for gz in range(min_z, max_z + 1):
		for gy in range(min_y, max_y + 1):
			for gx in range(min_x, max_x + 1):
				var i := _idx(gx, gy, gz)
				var mat := int(_grid[i])
				if mat == 0 or mat == VoxelMaterials.ASPHALT:
					continue
				var factor := 0.0
				if mat == VoxelMaterials.CONCRETE:
					factor = 0.12 if _framed[i] != 0 else 0.30
				elif mat == VoxelMaterials.BRICK:
					factor = 0.48
				elif mat == VoxelMaterials.WOOD:
					factor = 0.55
				elif mat == VoxelMaterials.GLASS:
					factor = 0.38
				elif mat == VoxelMaterials.METAL:
					factor = 0.14
				if factor <= 0.0:
					continue
				var off := _cell_pos(gx, gy, gz) - centre
				var dist_sq := off.length_squared()
				if dist_sq > radius_sq:
					continue
				var falloff := 1.0 - sqrt(dist_sq) / radius
				var add := strength * falloff * factor
				if add <= 0.001:
					continue
				var next := minf(STRESS_MAX, _strain[i] + add)
				if next > _strain[i]:
					_strain[i] = next
					count += 1
	_blast_stress_added += count
	return count


## Piece 18: fire heat weakens the structure around burning cells. Small load
## on concrete, brick and wood near the heat, so a burning floor sags and
## drops sooner. Piece 19: the same heat cracks glass, then shatters the pane
## into glass shards (cracks_broken) and lets the collapse pass check what it
## held. Up to HEAT_GLASS_BREAK_MAX panes break per pulse, so the work stays
## bounded when a whole glass front faces a fire.
func add_heat_strain(centre: Vector3, radius: float, amount: float) -> int:
	if radius <= 0.0 or amount <= 0.0:
		return 0
	var min_x := maxi(0, int(floor((centre.x - radius) / CELL)))
	var max_x := mini(WORLD_CELLS.x - 1, int(ceil((centre.x + radius) / CELL)))
	var min_y := maxi(GROUND_TOP + 1, int(floor((centre.y - radius) / CELL)))
	var max_y := mini(WORLD_CELLS.y - 1, int(ceil((centre.y + radius) / CELL)))
	var min_z := maxi(0, int(floor((centre.z - radius) / CELL)))
	var max_z := mini(WORLD_CELLS.z - 1, int(ceil((centre.z + radius) / CELL)))
	var radius_sq := radius * radius
	var count := 0
	var glass_broken: Array[Vector3i] = []
	for gz in range(min_z, max_z + 1):
		for gy in range(min_y, max_y + 1):
			for gx in range(min_x, max_x + 1):
				var i := _idx(gx, gy, gz)
				var mat := int(_grid[i])
				if mat == VoxelMaterials.GLASS:
					if glass_broken.size() >= HEAT_GLASS_BREAK_MAX:
						continue
					var goff := _cell_pos(gx, gy, gz) - centre
					var gdist_sq := goff.length_squared()
					if gdist_sq > radius_sq:
						continue
					var gfall := 1.0 - sqrt(gdist_sq) / radius
					var heat := float(_glass_heat.get(i, 0.0)) + amount * gfall
					_glass_heat[i] = heat
					if int(_damage[i]) == 0 and heat >= GLASS_HEAT_CRACK:
						_damage[i] = 1
						_mark_block_damage(gx, gy, gz, 0, 1)
						_cracked_total += 1
						_heat_glass_cracked += 1
						if _tint_queue.size() < TINT_QUEUE_MAX:
							_tint_queue.append(Vector4(gx, gy, gz, 1))
					if heat >= GLASS_HEAT_BREAK:
						glass_broken.append(Vector3i(gx, gy, gz))
					continue
				if mat != VoxelMaterials.CONCRETE and mat != VoxelMaterials.BRICK and mat != VoxelMaterials.WOOD:
					continue
				var off := _cell_pos(gx, gy, gz) - centre
				var dist_sq := off.length_squared()
				if dist_sq > radius_sq:
					continue
				var falloff := 1.0 - sqrt(dist_sq) / radius
				var factor := 1.0
				if mat == VoxelMaterials.CONCRETE:
					factor = 0.45 if _framed[i] != 0 else 0.75
				elif mat == VoxelMaterials.BRICK:
					factor = 0.85
				var add := amount * falloff * factor
				if add <= 0.001:
					continue
				var next := minf(STRESS_MAX, _strain[i] + add)
				if next > _strain[i]:
					_strain[i] = next
					count += 1
	_heat_strain_added += count
	if not glass_broken.is_empty():
		var gpos: Array[Vector3] = []
		var gmats := PackedByteArray()
		for c in glass_broken:
			var gi := _idx(c.x, c.y, c.z)
			_glass_heat.erase(gi)
			if int(_grid[gi]) != VoxelMaterials.GLASS:
				continue
			var gp := _cell_pos(c.x, c.y, c.z)
			if _remove_cell(c.x, c.y, c.z) == 0:
				continue
			gpos.append(gp)
			gmats.append(VoxelMaterials.GLASS)
		if not gpos.is_empty():
			_mark_pending_raw()
			_heat_glass_broken += gpos.size()
			destroyed_total += gpos.size()
			cells_destroyed.emit(destroyed_total)
			cracks_broken.emit(gpos, gmats)
			if not _quiet:
				var gbox := _bounds_of(gpos)
				region_destroyed.emit(gbox)
				_check_barrels(gpos, gbox)
	# Fire heat that adds new load to the structure around it counts as a fire
	# weakened cell in the reaction report (each cell once).
	for gz2 in range(min_z, max_z + 1):
		for gy2 in range(min_y, max_y + 1):
			for gx2 in range(min_x, max_x + 1):
				var j := _idx(gx2, gy2, gz2)
				if not _fire_weakened_seen.has(j) and _strain[j] > 0.0:
					var m2 := int(_grid[j])
					if m2 != VoxelMaterials.CONCRETE and m2 != VoxelMaterials.BRICK and m2 != VoxelMaterials.WOOD:
						continue
					var o2 := _cell_pos(gx2, gy2, gz2) - centre
					if o2.length_squared() <= radius_sq:
						_fire_weakened_seen[j] = true
						_fire_weakened += 1
	return count


## Piece 18: stress report for the collapse gate. Piece 19 adds the glass
## heat counters (cracked panes, shattered panes).
func stress_stats() -> Dictionary:
	return {"blast_stress_cells": _blast_stress_added, "heat_strain_cells": _heat_strain_added,
		"heat_glass_cracked": _heat_glass_cracked, "heat_glass_broken": _heat_glass_broken}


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


func crack_spread_events() -> int:
	return _crack_events


func crack_broken_total() -> int:
	return _crack_broken


func active_crack_fronts() -> int:
	return _cracks.size()


## Widest crack spreading distance after a hit, rim and grown cells included.
func crack_reach() -> float:
	return _crack_reach


## Piece 20: crack level of a removed cell, so a dropped cracked cell keeps
## its crack edge on the broken face.
func crack_removed_level(gx: int, gy: int, gz: int) -> int:
	if not in_bounds(gx, gy, gz):
		return 0
	return int(_crack_removed.get(_idx(gx, gy, gz), 0))


func crack_removed_count() -> int:
	return _crack_removed.size()


## Piece 20: does this cell still lose support after the damage? Exposed
## faces, cells whose support path got worse than at load, and cells the
## support pass marked unsupported all qualify.
## Piece 13: true when a concrete cell sits in a framed building zone.
func _is_framed_cell(gx: int, gy: int, gz: int) -> bool:
	if framed_zones.is_empty() or not in_bounds(gx, gy, gz):
		return false
	if _grid[_idx(gx, gy, gz)] != VoxelMaterials.CONCRETE:
		return false
	return int(_framed[_idx(gx, gy, gz)]) != 0


## Piece 13: finish layer of a solid cell. A masonry floor top carries tile; a
## masonry wall face carries plaster. The voxel material stays the same.
func finish_at_cell(gx: int, gy: int, gz: int) -> String:
	var mat := cell_material(gx, gy, gz)
	if mat != VoxelMaterials.BRICK and mat != VoxelMaterials.CONCRETE:
		return ""
	if gy <= GROUND_TOP:
		return ""
	var above_air := cell_material(gx, gy + 1, gz) == 0
	var below_solid := cell_material(gx, gy - 1, gz) != 0
	var floor_top := above_air and below_solid
	if _is_framed_cell(gx, gy, gz):
		floor_top = false
	var wall_face := cell_material(gx + 1, gy, gz) == 0 or cell_material(gx - 1, gy, gz) == 0 or cell_material(gx, gy, gz + 1) == 0 or cell_material(gx, gy, gz - 1) == 0
	return ReactionRulesScript.finish_of(mat, wall_face, floor_top)


## Piece 13: fire chars wood and weakens it at the same time. Stage 1 marks it
## cracked, stage 2 badly cracked, so burnt wood breaks sooner.
func weaken_cell(gx: int, gy: int, gz: int, level: int) -> bool:
	if not in_bounds(gx, gy, gz):
		return false
	var i := _idx(gx, gy, gz)
	if _grid[i] != VoxelMaterials.WOOD:
		return false
	var old := int(_damage[i])
	var new_level := clampi(level, 0, MAX_DAMAGE)
	if new_level <= old:
		return false
	_damage[i] = new_level
	_mark_block_damage(gx, gy, gz, old, new_level)
	if old == 0:
		_cracked_total += 1
	if _tint_queue.size() < TINT_QUEUE_MAX:
		_tint_queue.append(Vector4(gx, gy, gz, new_level))
	if not _fire_weakened_seen.has(i):
		_fire_weakened_seen[i] = true
		_fire_weakened += 1
	return true


## Piece 13: report for the reaction gate.
func reaction_stats() -> Dictionary:
	return {
		"plaster": _finish_plaster, "tile": _finish_tile,
		"framed_fronts": _framed_fronts, "fire_weakened": _fire_weakened,
		"front_kinds": _front_kinds.duplicate(), "active_fronts": _cracks.size(),
	}


func _crack_losing_support(gx: int, gy: int, gz: int) -> bool:
	if _is_exposed_cell(gx, gy, gz):
		return true
	var i := _idx(gx, gy, gz)
	var raw := int(_support[i])
	if raw == UNKNOWN:
		return true
	if raw > int(_initial_support[i]):
		return true
	return not is_supported_cell(gx, gy, gz)


## Crack report around a point for the headless reaction check.
func crack_stats(center: Vector3, radius: float) -> Dictionary:
	var count := 0
	var max_distance := 0.0
	var max_level := 0
	var r2 := radius * radius
	var min_x := maxi(0, int(floor((center.x - radius) / CELL)))
	var max_x := mini(WORLD_CELLS.x - 1, int(ceil((center.x + radius) / CELL)))
	var min_y := maxi(0, int(floor((center.y - radius) / CELL)))
	var max_y := mini(WORLD_CELLS.y - 1, int(ceil((center.y + radius) / CELL)))
	var min_z := maxi(0, int(floor((center.z - radius) / CELL)))
	var max_z := mini(WORLD_CELLS.z - 1, int(ceil((center.z + radius) / CELL)))
	for gz in range(min_z, max_z + 1):
		for gy in range(min_y, max_y + 1):
			for gx in range(min_x, max_x + 1):
				var i := _idx(gx, gy, gz)
				if _grid[i] == 0 or int(_damage[i]) <= 0:
					continue
				var off := _cell_pos(gx, gy, gz) - center
				var d2 := off.length_squared()
				if d2 > r2:
					continue
				count += 1
				max_distance = maxf(max_distance, sqrt(d2))
				max_level = maxi(max_level, int(_damage[i]))
	return {"count": count, "max_distance": max_distance, "max_level": max_level}


func _cell_pos(gx: int, gy: int, gz: int) -> Vector3:
	return Vector3((gx + 0.5) * CELL, (gy + 0.5) * CELL, (gz + 0.5) * CELL)


func _take_cell(gx: int, gy: int, gz: int, positions: Array[Vector3], materials: PackedByteArray) -> void:
	var chunk := _chunk_at(gx, gz)
	if chunk == null:
		return
	var i := gx + (gy << 8) + gz * 12288
	var old_dmg := int(_damage[i])
	if old_dmg > 0:
		_crack_removed[i] = old_dmg
	var mat := chunk.clear_global_cell(gx, gy, gz, old_dmg)
	if mat == 0:
		return
	if mat == VoxelMaterials.CONCRETE and not framed_zones.is_empty():
		_framed_version += 1
	_grid[i] = 0
	_damage[i] = 0
	_raw_pending.append(i)
	if gy > GROUND_TOP:
		_destroyed_above += 1
	positions.append(Vector3((gx + 0.5) * CELL, (gy + 0.5) * CELL, (gz + 0.5) * CELL))
	materials.append(mat)


func _remove_cell(gx: int, gy: int, gz: int) -> int:
	var chunk := _chunk_at(gx, gz)
	if chunk == null:
		return 0
	var i := _idx(gx, gy, gz)
	var old_dmg := int(_damage[i])
	if old_dmg > 0:
		_crack_removed[i] = old_dmg
	var mat := chunk.clear_global_cell(gx, gy, gz, old_dmg)
	if mat == 0:
		return 0
	if mat == VoxelMaterials.CONCRETE and not framed_zones.is_empty():
		_framed_version += 1
	_grid[i] = 0
	_damage[i] = 0
	_raw_pending.append(i)
	if gy > GROUND_TOP:
		_destroyed_above += 1
	return mat


## Marks the real faces now looking into removed cells, including neighbours
## in the next chunk. NEIGHBOURS[k] is the removed cell's offset, so a solid
## neighbour's exposed face points along k ^ 1. Runs once after a bulk carve
## or one small removal, never per cell in a big carve.
func _mark_pending_raw(limit := -1) -> void:
	var pending := _raw_pending
	if pending.is_empty():
		return
	var frame := Engine.get_process_frames()
	if frame != _raw_mark_frame:
		_raw_mark_frame = frame
		_raw_mark_done = 0
	var budget := RAW_MARK_PER_FRAME - _raw_mark_done
	if limit >= 0 and limit < budget:
		budget = limit
	if budget <= 0:
		return
	var count := mini(pending.size(), budget)
	_raw_mark_done += count
	FrameProfiler.enter("raw_mark")
	var xs := WORLD_CELLS.x
	var zs := WORLD_CELLS.z
	var layer := xs * WORLD_CELLS.y
	for _step in count:
		var last := pending.size() - 1
		var i: int = pending[last]
		pending.resize(last)
		# Integer divide avoids a float rounding error at exact layer boundaries
		# (a cell index of gz * layer decoded to gz - 1 and gy = 48).
		var gz := i / layer
		var rem := i - gz * layer
		var gy := rem >> 8
		var gx := rem & 255
		var cx := gx >> 6
		var cz := gz >> 6
		if cx < 0 or cz < 0 or cx >= CHUNK_COUNT.x or cz >= CHUNK_COUNT.y:
			continue
		var chunk: VoxelChunk = chunks[(cz << 2) + cx]
		var ox := chunk.chunk_index.x << 6
		var oz := chunk.chunk_index.y << 6
		var lx := gx - ox
		var lz := gz - oz
		var ci0 := lx + (gy << 6) + lz * 3072
		if gx + 1 < xs and _grid[i + 1] != 0:
			if lx < 63:
				chunk.mark_raw_face_ci(ci0 + 1, 2)
			else:
				var c := _chunk_at(gx + 1, gz)
				if c != null:
					c.mark_raw_face_ci((gy << 6) + lz * 3072, 2)
		if gx > 0 and _grid[i - 1] != 0:
			if lx > 0:
				chunk.mark_raw_face_ci(ci0 - 1, 1)
			else:
				var c := _chunk_at(gx - 1, gz)
				if c != null:
					c.mark_raw_face_ci(63 + (gy << 6) + lz * 3072, 1)
		if gy + 1 < 48 and _grid[i + xs] != 0:
			chunk.mark_raw_face_ci(ci0 + 64, 8)
		if gy > 0 and _grid[i - xs] != 0:
			chunk.mark_raw_face_ci(ci0 - 64, 4)
		if gz + 1 < zs and _grid[i + layer] != 0:
			if lz < 63:
				chunk.mark_raw_face_ci(ci0 + 3072, 32)
			else:
				var c := _chunk_at(gx, gz + 1)
				if c != null:
					c.mark_raw_face_ci(lx + (gy << 6), 32)
		if gz > 0 and _grid[i - layer] != 0:
			if lz > 0:
				chunk.mark_raw_face_ci(ci0 - 3072, 16)
			else:
				var c := _chunk_at(gx, gz - 1)
				if c != null:
					c.mark_raw_face_ci(lx + (gy << 6) + 63 * 3072, 16)
	_raw_pending = pending
	FrameProfiler.leave()


## Removes one cell without rubble (fire burn-out).
func burn_cell(gx: int, gy: int, gz: int) -> bool:
	if _remove_cell(gx, gy, gz) == 0:
		return false
	_mark_pending_raw()
	if not _quiet:
		var p := _cell_pos(gx, gy, gz)
		region_destroyed.emit(AABB(p - Vector3.ONE * CELL, Vector3.ONE * CELL * 2.0))
	return true


## Fire char stage of one standing cell: 1 turns it brown, 2 turns it black
## and crumbles its edges. The stage is stored on the cell and drawn by the
## voxel shader, so it stays with the wall as the fire moves on.
func char_cell(gx: int, gy: int, gz: int, stage: int) -> void:
	var chunk := _chunk_at(gx, gz)
	if chunk != null:
		chunk.set_char_global(gx, gy, gz, stage)


# --- damage look --------------------------------------------------------------

func look_quality() -> int:
	return clampi(BlastFX.quality, 0, 3)


func look_reach_mul() -> float:
	return float(LOOK_REACH_MUL[look_quality()])


func look_strength_mul() -> float:
	return float(LOOK_STRENGTH_MUL[look_quality()])


## Queues blast scorch around a real hit point. Returns the reach actually
## used after the preset scale.
func scorch_blast(center: Vector3, radius: float, strength := 1.0) -> float:
	var r := clampf(radius * look_reach_mul(), 0.5, 20.0)
	_queue_look_job("scorch", center, r, clampf(strength * look_strength_mul(), 0.0, 1.0))
	return r


## Queues wet sheen on the exposed road cells inside the radius. Only asphalt
## top cells (cell layer GROUND_TOP with air above) are marked.
func wet_road(center: Vector3, radius: float, strength := 0.75) -> float:
	var r := clampf(radius * look_reach_mul(), 0.4, 14.0)
	_queue_look_job("wet", center, r, clampf(strength * look_strength_mul(), 0.0, 1.0))
	return r


## Queues a pale dust film on exposed surfaces around a collapse.
func dust_area(center: Vector3, radius: float, strength := 0.7) -> float:
	var r := clampf(radius * look_reach_mul(), 0.4, 10.0)
	_queue_look_job("dust", center, r, clampf(strength * look_strength_mul(), 0.0, 1.0))
	return r


func _queue_look_job(kind: String, center: Vector3, r: float, strength: float) -> void:
	if not center.is_finite():
		return
	# A big collapse queues many nearby dust patches. When the queue gets busy,
	# fold a new dust patch into a nearby dust job instead of dropping it, so a
	# heap of slabs under one collapse keeps its dust film.
	if kind == "dust" and _look_jobs.size() >= 40:
		for j in _look_jobs:
			if String(j["kind"]) != "dust":
				continue
			var jc: Vector3 = j["c"]
			var jr := float(j["r"])
			var gap := center.distance_to(jc)
			if gap > 2.5:
				continue
			var nc := (jc + center) * 0.5
			var nr := clampf(maxf(jr, r) + gap * 0.5, 0.4, 10.0)
			var ns := maxf(float(j["s"]), strength)
			_fill_look_job(j, nc, nr, ns)
			return
	if _look_jobs.size() >= LOOK_JOB_LIMIT:
		# Scorch and wet road are core marks; dust is cosmetic. Make room from
		# dust first, and only skip if the queue is all core jobs.
		if kind != "dust":
			for idx in _look_jobs.size():
				if String(_look_jobs[idx]["kind"]) == "dust":
					_look_jobs.remove_at(idx)
					break
		if _look_jobs.size() >= LOOK_JOB_LIMIT:
			return
	var job := {"kind": kind}
	_fill_look_job(job, center, r, strength)
	if int(job["min_x"]) > int(job["max_x"]) or int(job["min_y"]) > int(job["max_y"]) or int(job["min_z"]) > int(job["max_z"]):
		return
	_look_jobs.append(job)


func _fill_look_job(job: Dictionary, center: Vector3, r: float, strength: float) -> void:
	job["kind"] = String(job.get("kind", "scorch"))
	job["c"] = center
	job["r"] = r
	job["r2"] = r * r
	job["s"] = strength
	var kind := String(job["kind"])
	var min_x := maxi(0, int(floor((center.x - r) / CELL)))
	var max_x := mini(WORLD_CELLS.x - 1, int(ceil((center.x + r) / CELL)))
	var min_y := maxi(0, int(floor((center.y - r) / CELL)))
	var max_y := mini(WORLD_CELLS.y - 1, int(ceil((center.y + r) / CELL)))
	var min_z := maxi(0, int(floor((center.z - r) / CELL)))
	var max_z := mini(WORLD_CELLS.z - 1, int(ceil((center.z + r) / CELL)))
	if kind == "wet":
		# The road surface is the top ground layer; nothing above may cover it.
		min_y = GROUND_TOP
		max_y = GROUND_TOP
	job["min_x"] = min_x
	job["max_x"] = max_x
	job["min_y"] = min_y
	job["max_y"] = max_y
	job["min_z"] = min_z
	job["max_z"] = max_z
	job["x"] = min_x
	job["y"] = min_y
	job["z"] = min_z


func _process_look_jobs() -> void:
	if _look_jobs.is_empty():
		return
	FrameProfiler.enter("look_jobs")
	var started := Time.get_ticks_usec()
	var done := 0
	while not _look_jobs.is_empty() and done < LOOK_CELLS_PER_FRAME:
		if done > 0 and Time.get_ticks_usec() - started > LOOK_BUDGET_USEC:
			break
		var job: Dictionary = _look_jobs[0]
		var gx := int(job["x"])
		var gy := int(job["y"])
		var gz := int(job["z"])
		_apply_look_cell(job, gx, gy, gz)
		done += 1
		gx += 1
		if gx > int(job["max_x"]):
			gx = int(job["min_x"])
			gz += 1
			if gz > int(job["max_z"]):
				gz = int(job["min_z"])
				gy += 1
				if gy > int(job["max_y"]):
					_look_jobs.pop_front()
					continue
			job["y"] = gy
			job["z"] = gz
		job["x"] = gx
	FrameProfiler.leave()


func _apply_look_cell(job: Dictionary, gx: int, gy: int, gz: int) -> void:
	var i := _idx(gx, gy, gz)
	var mat := _grid[i]
	if mat == 0:
		return
	var kind := String(job["kind"])
	var c: Vector3 = job["c"]
	var r := float(job["r"])
	var strength := float(job["s"])
	var chunk := _chunk_at(gx, gz)
	if chunk == null:
		return
	if kind == "wet":
		if mat != VoxelMaterials.ASPHALT:
			return
		if cell_material(gx, gy + 1, gz) != 0:
			return
		var px := (gx + 0.5) * CELL
		var pz := (gz + 0.5) * CELL
		var dx := px - c.x
		var dz := pz - c.z
		var d := sqrt(dx * dx + dz * dz)
		if d > r:
			return
		var fall := 1.0 - d / r
		var n := _look_noise.get_noise_3d(px * 0.9, 3.1, pz * 0.9) * 0.5 + 0.5
		var val := clampf(fall * (0.55 + 0.65 * n) * strength * 1.20, 0.0, 1.0)
		if val >= 0.05:
			chunk.raise_state_global(gx, gy, gz, "wet", int(round(val * 255.0)))
		return
	# Scorch and dust film only land on exposed solid surfaces (a cell with at
	# least one air neighbour), so no mark is hidden inside a wall.
	var p := Vector3((gx + 0.5) * CELL, (gy + 0.5) * CELL, (gz + 0.5) * CELL)
	var off := p - c
	var d2 := off.length_squared()
	var r2 := float(job["r2"])
	if d2 > r2 or not _is_exposed_cell(gx, gy, gz):
		return
	var d3 := sqrt(d2)
	var fall3 := 1.0 - d3 / r
	var n3 := _look_noise.get_noise_3d(p.x * 0.75, p.y * 0.75, p.z * 0.75) * 0.5 + 0.5
	var val3 := fall3 * (0.50 + 0.75 * n3) * strength
	if kind == "scorch":
		val3 *= 1.25
	else:
		val3 *= 0.95
	val3 = clampf(val3, 0.0, 1.0)
	if val3 >= 0.06:
		chunk.raise_state_global(gx, gy, gz, kind, int(round(val3 * 255.0)))


func _is_exposed_cell(gx: int, gy: int, gz: int) -> bool:
	return cell_material(gx + 1, gy, gz) == 0 or cell_material(gx - 1, gy, gz) == 0 \
		or cell_material(gx, gy + 1, gz) == 0 or cell_material(gx, gy - 1, gz) == 0 \
		or cell_material(gx, gy, gz + 1) == 0 or cell_material(gx, gy, gz - 1) == 0


## Everything the damage look holds on one cell, including the age and the
## remaining freshness of its raw faces. Empty for air or out of bounds.
func look_state_at_cell(gx: int, gy: int, gz: int) -> Dictionary:
	var chunk := _chunk_at(gx, gz)
	if chunk == null:
		return {}
	var s := chunk.state_at_global(gx, gy, gz)
	if s.is_empty():
		return s
	var age := maxf(0.0, _time - float(s["raw_time"]))
	s["raw_age"] = age if bool(s["raw"]) else 0.0
	s["raw_freshness"] = VoxelMaterials.raw_freshness(age) if bool(s["raw"]) else 0.0
	return s


func look_time() -> float:
	return _time


func pending_look_jobs() -> int:
	return _look_jobs.size()


## Counts the damage-look state on standing cells. With center and radius it
## only scans the chunk cells inside that world sphere (tests use it around a
## hit); without them it scans the whole map (RESET MAP check).
func look_stats(center := Vector3.INF, radius := 0.0) -> Dictionary:
	var out := {
		"raw": 0, "cracked": 0, "crack2": 0,
		"scorch": 0, "scorch_max": 0, "scorch_min": 0,
		"wet": 0, "wet_max": 0, "dust": 0, "dust_max": 0,
		"char": 0, "char2": 0, "pending_jobs": _look_jobs.size(),
	}
	var boxed := center.is_finite() and radius > 0.0
	var r2 := radius * radius
	var min_gx := 0
	var max_gx := WORLD_CELLS.x - 1
	var min_gy := 0
	var max_gy := WORLD_CELLS.y - 1
	var min_gz := 0
	var max_gz := WORLD_CELLS.z - 1
	if boxed:
		min_gx = maxi(0, int(floor((center.x - radius) / CELL)))
		max_gx = mini(WORLD_CELLS.x - 1, int(ceil((center.x + radius) / CELL)))
		min_gy = maxi(0, int(floor((center.y - radius) / CELL)))
		max_gy = mini(WORLD_CELLS.y - 1, int(ceil((center.y + radius) / CELL)))
		min_gz = maxi(0, int(floor((center.z - radius) / CELL)))
		max_gz = mini(WORLD_CELLS.z - 1, int(ceil((center.z + radius) / CELL)))
	var first_scorch := true
	for chunk in chunks:
		var ox := chunk.chunk_index.x * VoxelChunk.SIZE.x
		var oz := chunk.chunk_index.y * VoxelChunk.SIZE.z
		var lx0 := maxi(0, min_gx - ox)
		var lx1 := mini(VoxelChunk.SIZE.x - 1, max_gx - ox)
		var lz0 := maxi(0, min_gz - oz)
		var lz1 := mini(VoxelChunk.SIZE.z - 1, max_gz - oz)
		if lx0 > lx1 or lz0 > lz1:
			continue
		var cells := chunk.cells
		var raw_arr := chunk.raw
		var dmg_arr := chunk.damage
		var scorch_arr := chunk.scorch
		var wet_arr := chunk.wet
		var dust_arr := chunk.dust
		var char_arr := chunk.char_stage
		for lz in range(lz0, lz1 + 1):
			var gz := oz + lz
			for ly in range(min_gy, max_gy + 1):
				var row := VoxelChunk.SIZE.x * (ly + VoxelChunk.SIZE.y * lz)
				for lx in range(lx0, lx1 + 1):
					var ci := row + lx
					if cells[ci] == 0:
						continue
					if boxed:
						var gx := ox + lx
						var dx := (gx + 0.5) * CELL - center.x
						var dy := (ly + 0.5) * CELL - center.y
						var dz := (gz + 0.5) * CELL - center.z
						if dx * dx + dy * dy + dz * dz > r2:
							continue
					if raw_arr[ci] != 0:
						out["raw"] = int(out["raw"]) + 1
					var d := int(dmg_arr[ci])
					if d > 0:
						out["cracked"] = int(out["cracked"]) + 1
						if d >= 2:
							out["crack2"] = int(out["crack2"]) + 1
					var sc := int(scorch_arr[ci])
					if sc > 0:
						out["scorch"] = int(out["scorch"]) + 1
						out["scorch_max"] = maxi(int(out["scorch_max"]), sc)
						if first_scorch or sc < int(out["scorch_min"]):
							out["scorch_min"] = sc
						first_scorch = false
					var w := int(wet_arr[ci])
					if w > 0:
						out["wet"] = int(out["wet"]) + 1
						out["wet_max"] = maxi(int(out["wet_max"]), w)
					var du := int(dust_arr[ci])
					if du > 0:
						out["dust"] = int(out["dust"]) + 1
						out["dust_max"] = maxi(int(out["dust_max"]), du)
					var ch := int(char_arr[ci])
					if ch > 0:
						out["char"] = int(out["char"]) + 1
						if ch >= 2:
							out["char2"] = int(out["char2"]) + 1
	return out


## Every cut leaves a cracked rim. The rim darkens at once and weakens at
## once; a few short crack fronts then grow outward over the next frames and
## break weak or pre-damaged cells they reach. Each material grows its crack
## in its own way: brick follows mortar courses, wood follows the grain,
## asphalt stays on its layer, glass shatters wide, metal only marks.
## Piece 16: notes a damage bit on the 8-cell block that holds this cell.
## Piece 17: keeps the row/block damage masks exact through per-level counts.
func _mark_block_damage(gx: int, gy: int, gz: int, old_level: int, new_level: int) -> void:
	if old_level == new_level:
		return
	var chunk := _chunk_at(gx, gz)
	if chunk == null:
		return
	var lx := gx - (chunk.chunk_index.x << 6)
	var lz := gz - (chunk.chunk_index.y << 6)
	if lx < 0 or lx > 63 or lz < 0 or lz > 63 or gy < 0 or gy > 47:
		return
	var row := gy + lz * 48
	var bi := (row << 3) + (lx >> 3)
	var rh := row << 3
	var bp := chunk._block_pack[bi]
	var bdm := chunk._block_dmg[bi]
	var rdm := chunk._row_dmg[row]
	if old_level > 0 and old_level <= MAX_DAMAGE:
		var old_bit: int = VoxelChunk.DMG_BIT[old_level]
		bp -= VoxelChunk.BLK_DMG_STEP[old_level]
		if (bp & VoxelChunk.BLK_DMG_FIELD[old_level]) == 0:
			bdm &= ~old_bit
			if (rdm & old_bit) != 0:
				var cur_block := lx >> 3
				var still := false
				for b in 8:
					if b != cur_block and (chunk._block_dmg[rh + b] & old_bit) != 0:
						still = true
						break
				if not still:
					rdm &= ~old_bit
	if new_level > 0 and new_level <= MAX_DAMAGE:
		var new_bit: int = VoxelChunk.DMG_BIT[new_level]
		if (bp & VoxelChunk.BLK_DMG_FIELD[new_level]) == 0:
			bdm |= new_bit
		bp += VoxelChunk.BLK_DMG_STEP[new_level]
		rdm |= new_bit
	chunk._block_pack[bi] = bp
	chunk._block_dmg[bi] = bdm
	chunk._row_dmg[row] = rdm


func _crack_rim(positions: Array[Vector3], materials := PackedByteArray(), bounds := AABB(), allow_fronts := true, front_radius := 0.0, mark_cap := MAX_DAMAGE, front_final_max := true, front_signal := true) -> void:
	if positions.is_empty():
		return
	FrameProfiler.enter("crack_rim")
	var samples := mini(positions.size(), 300)
	var step := maxi(1, int(ceil(float(positions.size()) / float(samples))))
	var fresh := {}
	var grid := _grid
	var damage := _damage
	var max_x := WORLD_CELLS.x
	var max_y := WORLD_CELLS.y
	var max_z := WORLD_CELLS.z
	for pi in range(0, positions.size(), step):
		var p: Vector3 = positions[pi]
		var gx0 := int(floor(p.x / CELL))
		var gy0 := int(floor(p.y / CELL))
		var gz0 := int(floor(p.z / CELL))
		for d in NEIGHBOURS:
			var gx: int = gx0 + d.x
			var gy: int = gy0 + d.y
			var gz: int = gz0 + d.z
			if gx < 0 or gy < 0 or gz < 0 or gx >= max_x or gy >= max_y or gz >= max_z:
				continue
			var i := gx + max_x * (gy + max_y * gz)
			if grid[i] == 0 or int(damage[i]) >= MAX_DAMAGE or fresh.has(i):
				continue
			fresh[i] = Vector3i(gx, gy, gz)
			if fresh.size() >= RIM_CRACK_MAX:
				break
		if fresh.size() >= RIM_CRACK_MAX:
			break
	if fresh.is_empty():
		FrameProfiler.leave()
		return
	var sum := Vector3.ZERO
	var marked_pos: Array[Vector3] = []
	for i in fresh:
		var c: Vector3i = fresh[i]
		var prev_level := int(_damage[i])
		var level := mini(mark_cap, prev_level + 1)
		_damage[i] = level
		_mark_block_damage(c.x, c.y, c.z, prev_level, level)
		if prev_level == 0:
			match finish_at_cell(c.x, c.y, c.z):
				"plaster":
					_finish_plaster += 1
				"tile":
					_finish_tile += 1
		if level == 1:
			_cracked_total += 1
		if _tint_queue.size() < TINT_QUEUE_MAX:
			_tint_queue.append(Vector4(c.x, c.y, c.z, level))
		marked_pos.append(_cell_pos(c.x, c.y, c.z))
		sum += _cell_pos(c.x, c.y, c.z)
	var center := bounds.get_center() if bounds.size != Vector3.ZERO else Vector3.ZERO
	if center == Vector3.ZERO:
		for p in positions:
			center += p
		center /= float(maxi(1, positions.size()))
	for i in fresh:
		var c: Vector3i = fresh[i]
		_crack_reach = maxf(_crack_reach, _cell_pos(c.x, c.y, c.z).distance_to(center))
	if fresh.size() >= RIM_DUST_MIN and _rim_dust_cooldown <= 0.0:
		_rim_dust_cooldown = RIM_DUST_COOLDOWN
		var scene := get_tree().current_scene
		if scene != null:
			BlastFX.spawn_dust_cloud(scene, sum / float(fresh.size()), clampf(0.4 + float(fresh.size()) * 0.0015, 0.4, 1.2))
	# Piece 21: a huge blast (a nuke stage) marks rim cells but starts no
	# growth fronts. That keeps its debris and pending bodies near the base
	# carve instead of spreading staged crack work across the whole crater.
	if not allow_fronts:
		# Large blast rim: let the normal collapse decision test the freshly
		# damaged cells. The rim itself still starts no growth front.
		if not _quiet:
			call_deferred("_emit_region_destroyed", _bounds_of(marked_pos))
		FrameProfiler.leave()
		return
	# Spread the seed cells around the hole, not only on one side. Sort native
	# ints (hash in the high bits, grid index in the low 24 bits) instead of a
	# compare callback.
	var keys: Array[int] = []
	for i in fresh:
		var kc: Vector3i = fresh[i]
		keys.append(((kc.x * 131 + kc.y * 17 + kc.z) << 24) + i)
	keys.sort()
	var stride := maxi(1, int(ceil(float(keys.size()) / float(CRACK_SEEDS_MAX))))
	var seeds_by_kind := {}
	var seed_total := 0
	for idx in range(0, keys.size(), stride):
		if seed_total >= CRACK_SEEDS_MAX:
			break
		var cell: Vector3i = fresh[keys[idx] & 0xFFFFFF]
		var mat := cell_material(cell.x, cell.y, cell.z)
		if mat <= 0 or mat >= VoxelMaterials.COUNT:
			continue
		# Piece 13: the crack front uses the material rule row. Framed concrete
		# gets the tight profile; plaster/tile are finish layers on the rim and
		# the front still travels in the real wall material.
		var kind := ReactionRulesScript.kind_for(mat, _is_framed_cell(cell.x, cell.y, cell.z))
		var rule := ReactionRulesScript.profile(kind)
		if int(rule["depth"]) <= 0:
			continue
		if not seeds_by_kind.has(kind):
			seeds_by_kind[kind] = []
		(seeds_by_kind[kind] as Array).append(cell)
		seed_total += 1
	for kind in seeds_by_kind:
		var seeds: Array = seeds_by_kind[kind]
		var first: Vector3i = seeds[0]
		var mat_id := ReactionRulesScript.material_for(String(kind))
		var rule := ReactionRulesScript.profile(String(kind))
		var depth := int(rule["depth"])
		var step_s := float(rule["grow_s"]) / float(maxi(1, depth))
		step_s = maxf(step_s, 0.05)
		var max_r := front_radius
		if max_r <= 0.0:
			max_r = float(rule["spread_m"])
		if String(kind) == "framed_concrete":
			_framed_fronts += 1
		_front_kinds[String(kind)] = int(_front_kinds.get(String(kind), 0)) + 1
		var front := {
			"mat": mat_id,
			"kind": String(kind),
			"axis": _crack_axis(first, mat_id),
			"origin": center,
			"depth": depth,
			"break_wave": int(rule["break_wave"]),
			"branch": int(rule["branch"]),
			"budget": CRACK_FRONT_BUDGET,
			"visited": {},
			"entries": [],
			"max_r": max_r,
			"final_max": front_final_max,
			"signal_marks": front_signal,
			"next_at": _time + step_s,
			"step_s": step_s,
		}
		for s in seeds:
			var sc: Vector3i = s
			(front["visited"] as Dictionary)[sc] = true
			(front["entries"] as Array).append({"cell": sc, "wave": 1})
		if _cracks.size() >= CRACK_FRONTS_MAX:
			_cracks.pop_front()
		_cracks.append(front)
	FrameProfiler.leave()


func _crack_axis(cell: Vector3i, mat: int) -> int:
	if mat == VoxelMaterials.WOOD:
		var best_axis := 0
		var best_run := -1
		for axis in 3:
			var run := 0
			for sign in [1, -1]:
				for step in range(1, 7):
					var probe := cell
					match axis:
						0:
							probe.x += sign * step
						1:
							probe.y += sign * step
						_:
							probe.z += sign * step
					if cell_material(probe.x, probe.y, probe.z) == mat:
						run += 1
					else:
						break
			if run > best_run:
				best_run = run
				best_axis = axis
		return best_axis
	if mat == VoxelMaterials.BRICK:
		var along_x := 0
		var along_z := 0
		for step in range(1, 5):
			for sign in [1, -1]:
				if cell_material(cell.x + sign * step, cell.y, cell.z) == mat:
					along_x += 1
				if cell_material(cell.x, cell.y, cell.z + sign * step) == mat:
					along_z += 1
		return 0 if along_x >= along_z else 2
	if mat == VoxelMaterials.ASPHALT:
		return 1
	return 0


func _crack_dirs(cell: Vector3i, front: Dictionary, _wave: int) -> Array[Vector3i]:
	var mat := int(front["mat"])
	var dirs: Array[Vector3i] = []
	match mat:
		VoxelMaterials.WOOD:
			var axis := int(front["axis"])
			if axis == 0:
				dirs = [Vector3i(1, 0, 0), Vector3i(-1, 0, 0)]
			elif axis == 1:
				dirs = [Vector3i(0, 1, 0), Vector3i(0, -1, 0)]
			else:
				dirs = [Vector3i(0, 0, 1), Vector3i(0, 0, -1)]
		VoxelMaterials.BRICK:
			var wall := int(front["axis"])
			if wall == 0:
				dirs = [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]
			else:
				dirs = [Vector3i(0, 0, 1), Vector3i(0, 0, -1), Vector3i(1, 0, 0), Vector3i(-1, 0, 0)]
			# A crack mostly follows a bed joint, with a small step up a course.
			if (cell.x * 3 + cell.y * 5 + cell.z * 7) % 4 == 0:
				dirs.append(Vector3i(0, 1, 0))
		VoxelMaterials.ASPHALT:
			dirs = [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]
		_:
			dirs = [
				Vector3i(1, 0, 0), Vector3i(-1, 0, 0),
				Vector3i(0, 1, 0), Vector3i(0, -1, 0),
				Vector3i(0, 0, 1), Vector3i(0, 0, -1),
			]
	var origin: Vector3 = front["origin"]
	var away := _cell_pos(cell.x, cell.y, cell.z) - origin
	dirs.sort_custom(func(a: Vector3i, b: Vector3i) -> bool:
		return Vector3(a).dot(away) > Vector3(b).dot(away))
	return dirs


func _crack_step() -> void:
	var step_started := Time.get_ticks_usec()
	var budget := CRACK_STEPS_PER_TICK
	var still: Array[Dictionary] = []
	var marked_bounds: Array[AABB] = []
	var changed := false
	for front in _cracks:
		var mat := int(front["mat"])
		var entries: Array = front["entries"]
		var marked_pos: Array[Vector3] = []
		var visited: Dictionary = front["visited"]
		var next_entries: Array = []
		var fb := int(front["budget"])
		var depth := int(front["depth"])
		var break_wave := int(front["break_wave"])
		var branch := int(front["branch"])
		# Staged growth: each front waits for its clock before the next wave.
		if _time + 0.0001 < float(front.get("next_at", 0.0)):
			still.append(front)
			continue
		while not entries.is_empty() and budget > 0 and fb > 0:
			var entry: Dictionary = entries.pop_front()
			budget -= 1
			var cell: Vector3i = entry["cell"]
			var wave := int(entry["wave"])
			if wave > depth:
				continue
			if cell_material(cell.x, cell.y, cell.z) != mat:
				continue
			var made := 0
			for dir in _crack_dirs(cell, front, wave):
				if made >= branch or fb <= 0:
					break
				var n: Vector3i = cell + dir
				if visited.has(n):
					continue
				var nmat := cell_material(n.x, n.y, n.z)
				if nmat != mat:
					if nmat != 0:
						_crack_blocked_mat += 1
					continue
				if not _crack_losing_support(n.x, n.y, n.z):
					continue
				visited[n] = true
				var max_r := float(front.get("max_r", 0.0))
				if max_r > 0.0 and _cell_pos(n.x, n.y, n.z).distance_to(Vector3(front["origin"])) > max_r:
					continue
				var ni := _idx(n.x, n.y, n.z)
				_crack_reach = maxf(_crack_reach, _cell_pos(n.x, n.y, n.z).distance_to(Vector3(front["origin"])))
				# Piece 21: a crack front only marks cells. The carve and collapse
				# paths are the only places that remove cells and make bodies. The
				# last wave reaches MAX_DAMAGE so the normal collapse pass can let
				# that outer line drop, as the old crack break rule did.
				var dmg_now := int(_damage[ni])
				var new_level := MAX_DAMAGE if (bool(front.get("final_max", true)) and wave >= break_wave) else mini(MAX_DAMAGE, dmg_now + 1)
				if new_level > dmg_now:
					_damage[ni] = new_level
					_mark_block_damage(n.x, n.y, n.z, dmg_now, new_level)
					if dmg_now == 0:
						_cracked_total += 1
					if _tint_queue.size() < TINT_QUEUE_MAX:
						_tint_queue.append(Vector4(n.x, n.y, n.z, new_level))
					marked_pos.append(_cell_pos(n.x, n.y, n.z))
					changed = true
				fb -= 1
				made += 1
				if wave < depth and wave < break_wave:
					next_entries.append({"cell": n, "wave": wave + 1})
		if not entries.is_empty():
			next_entries.append_array(entries)
		if not next_entries.is_empty() and fb > 0:
			front["entries"] = next_entries
			front["budget"] = CRACK_FRONT_BUDGET
			front["next_at"] = _time + float(front.get("step_s", 0.1))
			still.append(front)
		if not marked_pos.is_empty() and not _quiet and bool(front.get("signal_marks", true)):
			marked_bounds.append(_bounds_of(marked_pos))
	_cracks = still
	_mark_pending_raw()
	if changed:
		_crack_events += 1
	# Marks can weaken a cell enough for the normal collapse decision to drop
	# it. Only the collapse pass removes it and makes the body. One small box
	# per front keeps that work from landing as one wide burst.
	for box in marked_bounds:
		call_deferred("_emit_region_destroyed", box)
	var step_usec := Time.get_ticks_usec() - step_started
	_crack_usec_total += step_usec
	_crack_usec_max = maxi(_crack_usec_max, step_usec)
	_crack_steps += 1


func _emit_region_destroyed(box: AABB) -> void:
	region_destroyed.emit(box)


func _result(positions: Array[Vector3], materials: PackedByteArray, blast_cracks := false) -> Dictionary:
	var count := positions.size()
	if count >= 600 and not _quiet:
		# Piece 17: a big carve does not run the raw face pass on the hit frame.
		# Marking starts on the next frame at RAW_MARK_PER_FRAME, the same rate
		# as before, so frame 0 pays none of the 4-5k face marks.
		_raw_mark_frame = Engine.get_process_frames()
		_raw_mark_done = RAW_MARK_PER_FRAME
	else:
		_mark_pending_raw()
	if count > 0:
		var bounds := AABB()
		if not _quiet:
			FrameProfiler.enter("result_bounds")
			bounds = _bounds_of(positions)
			FrameProfiler.leave()
		# Piece 21: nuke stages cap cracks at level 1 on the rim and limit front
		# growth to 5 m, with no max-damage line and no collapse signal. Far
		# crack cells are marked but do not feed more bodies into the nuke.
		var front_r := 4.85 if blast_cracks else 0.0
		var mark_cap := 1 if blast_cracks else MAX_DAMAGE
		var final_max := not blast_cracks
		var front_signal := not blast_cracks
		if count >= 600 and not _quiet:
			_crack_pending.append({"positions": positions.duplicate(), "materials": materials.duplicate(), "bounds": bounds, "fronts": true, "front_r": front_r, "mark_cap": mark_cap, "final_max": final_max, "front_signal": front_signal})
			if _crack_pending.size() == 1:
				_crack_hold = 1
		else:
			_crack_rim(positions, materials, bounds, true, front_r, mark_cap, final_max, front_signal)
		destroyed_total += count
		cells_destroyed.emit(destroyed_total)
		if not _quiet:
			FrameProfiler.enter("region_signal")
			region_destroyed.emit(bounds)
			FrameProfiler.leave()
		FrameProfiler.enter("barrel_check")
		_check_barrels(positions, bounds)
		FrameProfiler.leave()
	return {"positions": positions, "materials": materials, "count": count}


func _bounds_of(positions: Array[Vector3]) -> AABB:
	if positions.is_empty():
		return AABB()
	var lo := positions[0]
	var hi := lo
	for p in positions:
		lo = lo.min(p)
		hi = hi.max(p)
	return AABB(lo - Vector3.ONE * CELL * 0.5, hi - lo + Vector3.ONE * CELL)


func _check_barrels(positions: Array[Vector3], bounds := AABB()) -> void:
	var reach_sq := BARREL_REACH * BARREL_REACH
	var has_bounds := bounds.size != Vector3.ZERO
	var bmin := bounds.position
	var bmax := bounds.position + bounds.size
	for barrel in _gas_barrels:
		if bool(barrel["used"]):
			continue
		var center: Vector3 = barrel["center"]
		if has_bounds and positions.size() > 24:
			var closest := Vector3(
				clampf(center.x, bmin.x, bmax.x),
				clampf(center.y, bmin.y, bmax.y),
				clampf(center.z, bmin.z, bmax.z))
			if closest.distance_squared_to(center) > reach_sq:
				continue
		var hit := false
		for p in positions:
			if p.distance_squared_to(center) < reach_sq:
				hit = true
				break
		if not hit:
			continue
		barrel["used"] = true
		_quiet = true
		for cell in barrel["cells"]:
			_remove_cell(cell.x, cell.y, cell.z)
		_mark_pending_raw()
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
		_mark_pending_raw()
		_quiet = false
		var direction := Vector3(_rng.randf_range(-1.0, 1.0), 0.8, _rng.randf_range(-1.0, 1.0)).normalized()
		barrel_loose.emit(center, direction * _rng.randf_range(4.0, 7.0))
		return true
	return false


## Part of the city that is gone, in percent of everything that can come
## down. Ground cells do not count, so the number can reach 100.
func destroy_percent() -> float:
	if destroyable_total <= 0:
		return 0.0
	return clampf(100.0 * float(_destroyed_above) / float(destroyable_total), 0.0, 100.0)


## Rebuilds the collision tiles near a point right away (spawn safety after
## reset). The other restored tiles catch up in the budgeted chunk flush.
func flush_collision_near(pos: Vector3, radius := 2.5) -> void:
	for chunk in chunks:
		chunk.flush_collision_near(pos, radius)


## Puts the whole map back: every cell, the support map and the gas barrels.
## Chunks restore in place, so the scene is not reloaded.
func reset_map() -> void:
	_crack_pending.clear()
	_crack_hold = 0
	_crack_removed.clear()
	_crack_blocked_mat = 0
	_crack_usec_total = 0
	_crack_usec_max = 0
	_crack_steps = 0
	_rim_jobs.clear()
	_rebar_jobs.clear()
	_rebar_holds.clear()
	_rebar_region_solid = 0
	_rebar_region_rebar = 0
	_rebar_region_cap = REBAR_REGION_MIN
	_rebar_active_peak = 0
	_rebar_window.clear()
	_rebar_window_sweep_at = -1.0
	_rim_dropped_total = 0
	_rebar_held_total = 0
	_rebar_dropped_total = 0
	_load_last = {"base_lost": 0, "both_ends": 0, "sagging": 0}
	_load_base_total = 0
	_load_both_total = 0
	_load_sag_total = 0
	_load_usec_total = 0
	_load_usec_max = 0
	_load_passes = 0
	_glass_last_carve = 0
	_finish_plaster = 0
	_finish_tile = 0
	_framed_fronts = 0
	_fire_weakened = 0
	_fire_weakened_seen.clear()
	_blast_stress_added = 0
	_heat_strain_added = 0
	_glass_heat.clear()
	_heat_glass_cracked = 0
	_heat_glass_broken = 0
	_front_kinds.clear()
	_framed_version += 1
	for chunk in chunks:
		chunk.restore_initial()
	_grid = _initial_grid.duplicate()
	_support = _initial_support.duplicate()
	_strain.fill(0.0)
	_damage.fill(0)
	_cracked_total = 0
	_rim_dust_cooldown = 0.0
	_time = 0.0
	_look_shader_at = -1.0
	_look_jobs.clear()
	_raw_pending.clear()
	VoxelChunk.set_look_shader(0.0, look_quality())
	_cracks.clear()
	_crack_clock = 0
	_crack_events = 0
	_crack_broken = 0
	_crack_reach = 0.0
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
