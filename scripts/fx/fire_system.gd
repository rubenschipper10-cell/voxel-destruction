class_name FireSystem
extends Node3D

## Fire that spreads through wood. Each burning cell darkens, then burns away
## after a few seconds. Neighbouring wood catches fire and barrels can blow.

const CELL := 0.5
const MAX_BURNING := 600
const CHAR_TIME := 1.6
const BURN_TIME := 6.5
const SPREAD_INTERVAL := 0.7
const SPREAD_CHANCE := 0.55

var _world: VoxelWorld
var _burning := {}
var _ignited_total := 0
var _burned_total := 0
var _charred_total := 0
var _spread_t := 0.0
var _fx_cooldown := 0.0


func _ready() -> void:
	add_to_group("fire_system")
	_world = get_tree().get_first_node_in_group("voxel_world") as VoxelWorld


## Lights every wood cell in a ball around pos. Returns how many caught fire.
func ignite(pos: Vector3, radius: float) -> int:
	if _world == null:
		return 0
	var added := 0
	var center := Vector3i(int(floor(pos.x / CELL)), int(floor(pos.y / CELL)), int(floor(pos.z / CELL)))
	var reach := int(ceil(radius / CELL))
	for dz in range(-reach, reach + 1):
		for dy in range(-reach, reach + 1):
			for dx in range(-reach, reach + 1):
				var offset := Vector3(dx, dy, dz) * CELL
				if offset.length() > radius:
					continue
				if ignite_cell(center.x + dx, center.y + dy, center.z + dz):
					added += 1
	return added


func ignite_cells(points: Array[Vector3]) -> int:
	var added := 0
	for p in points:
		if ignite_cell(int(floor(p.x / CELL)), int(floor(p.y / CELL)), int(floor(p.z / CELL))):
			added += 1
	return added


func ignite_cell(gx: int, gy: int, gz: int) -> bool:
	if _world == null:
		return false
	if _burning.size() >= MAX_BURNING:
		return false
	if _world.cell_material(gx, gy, gz) != VoxelMaterials.WOOD:
		return false
	var key := Vector3i(gx, gy, gz)
	if _burning.has(key):
		return false
	_burning[key] = {"t": 0.0, "stage": 0}
	_ignited_total += 1
	if _burning.size() == 1:
		Sfx.fire_bed(true)
	return true


## Puts every fire out and clears the counters (RESET MAP).
func reset() -> void:
	_burning.clear()
	_ignited_total = 0
	_burned_total = 0
	_charred_total = 0
	_spread_t = 0.0
	_fx_cooldown = 0.0
	Sfx.fire_bed(false)


func burning_count() -> int:
	return _burning.size()


func ignited_count() -> int:
	return _ignited_total


func burned_count() -> int:
	return _burned_total


func charred_count() -> int:
	return _charred_total


func _process(delta: float) -> void:
	if _world == null:
		return
	_spread_t += delta
	_fx_cooldown = maxf(0.0, _fx_cooldown - delta)
	var do_spread := _spread_t >= SPREAD_INTERVAL
	if do_spread:
		_spread_t = 0.0

	for key in _burning.keys():
		if not _burning.has(key):
			continue
		var state: Dictionary = _burning[key]
		state["t"] = float(state["t"]) + delta
		var t: float = state["t"]

		if t > CHAR_TIME and int(state["stage"]) == 0:
			state["stage"] = 1
			_charred_total += 1
			_char(key, 0.55)
		elif t > CHAR_TIME * 2.0 and int(state["stage"]) == 1:
			state["stage"] = 2
			_char(key, 0.2)

		if do_spread:
			_try_spread(key)

		if t > BURN_TIME:
			_world.burn_cell(key.x, key.y, key.z)
			_burned_total += 1
			_burning.erase(key)
	if _burning.is_empty():
		Sfx.fire_bed(false)


func _try_spread(key: Vector3i) -> void:
	if _rng() > SPREAD_CHANCE:
		return
	var dirs := [
		Vector3i(1, 0, 0), Vector3i(-1, 0, 0),
		Vector3i(0, 1, 0), Vector3i(0, -1, 0),
		Vector3i(0, 0, 1), Vector3i(0, 0, -1),
	]
	var spread := false
	for dir in dirs:
		var next: Vector3i = key + dir
		if _burning.has(next):
			continue
		if _world.cell_material(next.x, next.y, next.z) == VoxelMaterials.WOOD:
			if ignite_cell(next.x, next.y, next.z):
				spread = true
	if spread and _fx_cooldown <= 0.0:
		_fx_cooldown = 0.5
		var pos := Vector3((key.x + 0.5) * CELL, (key.y + 0.6) * CELL, (key.z + 0.5) * CELL)
		var scene := get_tree().current_scene
		var quality := BlastFX.quality
		FireFX.spawn(scene, pos, 0.5, 4.0)
		Sfx.play("fire", pos, -6.0)
		FireFX.smoke(scene, pos + Vector3.UP * 0.4, 0.8)
		FireFX.embers(scene, pos, 6 + quality * 4)
		if quality >= 2 and randf() < 0.5:
			FireFX.shimmer(scene, pos + Vector3.UP * 0.2, 0.9)

	var center := Vector3((key.x + 0.5) * CELL, (key.y + 0.5) * CELL, (key.z + 0.5) * CELL)
	_world.detonate_barrel_near(center, 2.0)


func _char(key: Vector3i, factor: float) -> void:
	var mat := _world.cell_material(key.x, key.y, key.z)
	if mat == 0:
		return
	var base := VoxelMaterials.color_of(mat)
	_world.tint_cell(key.x, key.y, key.z, Color(base.r * factor, base.g * factor * 0.9, base.b * factor * 0.8))


func _rng() -> float:
	return randf()
