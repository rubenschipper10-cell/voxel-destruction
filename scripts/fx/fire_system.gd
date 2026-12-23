class_name FireSystem
extends Node3D

## Fire that spreads by material. Wood catches in a few frames and spreads for
## up to two generations before it dies out; asphalt smoulders and catches after
## a longer delay. Brick, concrete, glass and metal do not burn. Each burning
## cell darkens, spreads to its neighbours after a material delay, then burns
## away and drops what it held. The global cap keeps a heavy blast from setting
## a large part of the map on fire.
##
## Run: checked by tools/smoke_test.gd, tools/reaction_test.gd and tools/fire_test.gd

const CELL := 0.5
const MAX_BURNING := 160
const MAX_PENDING := 160

var _world: VoxelWorld
## Burning cells: key -> {"t", "stage", "mat", "spread"}.
var _burning := {}
## Cells waiting to catch: key -> {"at", "mat", "gen"}. The wait depends on material.
var _pending := {}
var _time := 0.0
var _ignited_total := 0
var _burned_total := 0
var _charred_total := 0
var _fx_cooldown := 0.0
var _edge_fx_t := 0.0
var _plume_fx_t := 0.0
var _shimmer_fx_t := 0.0
## Short cooldown so a burning wall crumbles with ash and chips at a bounded
## rate instead of building one particle system for every burned cell.
var _crumble_cd := 0.0
## Piece 19: check burning wood against nearby fuel barrels every 0.2 s.
var _chain_probe_t := 0.2
## One warm light at the middle of the burning cells, so a fire lights its
## street, wall and smoke. It turns off as soon as the last cell goes out.
var _area_light: OmniLight3D


func _ready() -> void:
	add_to_group("fire_system")
	_world = get_tree().get_first_node_in_group("voxel_world") as VoxelWorld
	_area_light = OmniLight3D.new()
	_area_light.name = "FireAreaLight"
	_area_light.light_color = Color(1.0, 0.52, 0.18)
	_area_light.light_energy = 0.0
	_area_light.omni_range = 12.0
	_area_light.omni_attenuation = 1.0
	_area_light.light_specular = 0.6
	_area_light.shadow_enabled = false
	_area_light.light_volumetric_fog_energy = 1.2
	_area_light.visible = false
	add_child(_area_light)


## Per-material fire rule. Empty means the material does not burn.
static func profile(mat: int) -> Dictionary:
	match mat:
		VoxelMaterials.WOOD:
			return {"char": 0.7, "burn": 2.0, "interval": 0.80, "chance": 0.25, "delay": 0.22, "dirs": 6, "gens": 2}
		VoxelMaterials.ASPHALT:
			return {"char": 1.6, "burn": 4.0, "interval": 1.30, "chance": 0.20, "delay": 1.10, "dirs": 4, "gens": 1}
		_:
			return {}


## Delay before a cell of this material catches. -1 means it cannot burn.
static func delay_for_material(mat: int) -> float:
	var p := profile(mat)
	return float(p["delay"]) if not p.is_empty() else -1.0


## Lights every burnable cell in a ball around pos. Returns how many were
## scheduled (they catch after their material delay).
func ignite(pos: Vector3, radius: float) -> int:
	if _world == null:
		return 0
	FrameProfiler.enter("fire_tick")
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
	# Wood props near the heat catch fire too, with the same fuse delay.
	for node in get_tree().get_nodes_in_group("prop"):
		var prop := node as PropBody
		if prop == null or not is_instance_valid(prop) or prop.dead or prop.burning:
			continue
		if not (prop.kind in ["crate", "fence", "table", "chair"]):
			continue
		if prop.global_position.distance_to(pos) <= radius * 0.9:
			prop.catch_fire()
	# Loose rubble in the same heat picks up soot, and wood chars brown then
	# black. The debris layer keeps that state per piece and on the heap.
	var debris := get_tree().get_first_node_in_group("debris_manager")
	if debris != null and debris.has_method("fire_area"):
		debris.call("fire_area", pos, radius * 1.05)
	FrameProfiler.leave()
	return added


func ignite_cells(points: Array[Vector3]) -> int:
	FrameProfiler.enter("fire_tick")
	var added := 0
	for p in points:
		if ignite_cell(int(floor(p.x / CELL)), int(floor(p.y / CELL)), int(floor(p.z / CELL))):
			added += 1
	FrameProfiler.leave()
	return added


func ignite_cell(gx: int, gy: int, gz: int) -> bool:
	if _world == null:
		return false
	if _burning.size() + _pending.size() >= MAX_BURNING:
		return false
	var mat := _world.cell_material(gx, gy, gz)
	var rule := profile(mat)
	if rule.is_empty():
		return false
	var key := Vector3i(gx, gy, gz)
	if _burning.has(key) or _pending.has(key):
		return false
	if _pending.size() >= MAX_PENDING:
		return false
	_pending[key] = {"at": _time + float(rule["delay"]), "mat": mat, "gen": 0}
	return true


## Puts every fire out and clears the counters (RESET MAP).
func reset() -> void:
	_burning.clear()
	_pending.clear()
	_time = 0.0
	_ignited_total = 0
	_burned_total = 0
	_charred_total = 0
	_fx_cooldown = 0.0
	_edge_fx_t = 0.0
	_plume_fx_t = 0.0
	_shimmer_fx_t = 0.0
	_crumble_cd = 0.0
	_chain_probe_t = 0.2
	if _area_light != null:
		_area_light.light_energy = 0.0
		_area_light.visible = false
	Sfx.fire_bed(false)


func _update_area_light() -> void:
	if _area_light == null:
		return
	if _burning.is_empty():
		if _area_light.visible:
			_area_light.visible = false
			_area_light.light_energy = 0.0
		return
	var centre := Vector3.ZERO
	for key in _burning.keys():
		centre += Vector3((float(key.x) + 0.5) * CELL, (float(key.y) + 0.85) * CELL, (float(key.z) + 0.5) * CELL)
	centre /= float(_burning.size())
	var count := float(_burning.size())
	var q := clampi(BlastFX.quality, 0, 3)
	var qm: float = float([0.76, 1.0, 1.10, 1.22][q])
	var sm: float = float([0.82, 1.0, 1.12, 1.22][q])
	# A slow flicker keeps the pool of light alive without touching gameplay.
	var flicker := 0.90 + 0.10 * sin(_time * 7.3 + centre.x) * sin(_time * 3.1 + centre.z + 1.0)
	_area_light.global_position = centre
	# Piece 11: a mass fire (a nuke leaves one) makes dozens of burning cells.
	# At HIGH/ULTRA its area light scatters through the volumetric fog and
	# white-outs the cloud, so cap the light and its fog scatter there only.
	# Piece 14: a mass fire (nuke, on every preset from MEDIUM up) gets the same
	# dim light and low fog scatter, so MEDIUM no longer turns the sky orange.
	var heavy := _burning.size() >= 24
	_area_light.light_energy = (1.8 + minf(count, 60.0) * 0.12) * (0.35 if heavy else 1.0) * qm * flicker
	_area_light.omni_range = (7.5 + minf(count, 80.0) * 0.09) * sm
	_area_light.light_volumetric_fog_energy = 0.08 if heavy else 1.2
	_area_light.visible = true


func burning_count() -> int:
	return _burning.size()


## Piece 11: shared rule for the mass-fire light, fog and flame caps at
## HIGH/ULTRA. FireSystem and FireFX both ask this owner.
func mass_fire_active() -> bool:
	return _burning.size() >= 24 and BlastFX.quality >= 2


## Piece 14: MEDIUM nukes also cap cell-fire light energy and fog scatter,
## while keeping the fuller LOW-style flames.
func mass_fog_active() -> bool:
	return _burning.size() >= 24 and BlastFX.quality >= 1


func pending_count() -> int:
	return _pending.size()


func ignited_count() -> int:
	return _ignited_total


func burned_count() -> int:
	return _burned_total


func charred_count() -> int:
	return _charred_total


func _process(delta: float) -> void:
	if _world == null:
		return
	FrameProfiler.enter("fire_tick")
	_time += delta
	_fx_cooldown = maxf(0.0, _fx_cooldown - delta)
	_crumble_cd = maxf(0.0, _crumble_cd - delta)
	# Piece 19: burning wood calls a chain scheduler that checks fuel barrels
	# within reach. This turns fire climbing a wood wall into a barrel chain.
	_chain_probe_t -= delta
	if _chain_probe_t <= 0.0 and not _burning.is_empty():
		_chain_probe_t = 0.2
		var wood_pts: Array[Vector3] = []
		for key in _burning.keys():
			if int((_burning[key] as Dictionary).get("mat", 0)) == VoxelMaterials.WOOD:
				wood_pts.append(Vector3((key.x + 0.5) * CELL, (key.y + 0.5) * CELL, (key.z + 0.5) * CELL))
				if wood_pts.size() >= 24:
					break
		if not wood_pts.is_empty():
			var pm := get_tree().get_first_node_in_group("props")
			if pm != null and pm.has_method("on_wood_fire"):
				pm.call("on_wood_fire", wood_pts)
	# Pending cells catch only after the delay that belongs to their material.
	for key in _pending.keys():
		var wait: Dictionary = _pending[key]
		if _time < float(wait["at"]):
			continue
		_pending.erase(key)
		var mat := int(wait["mat"])
		if _world.cell_material(key.x, key.y, key.z) != mat:
			continue
		if _burning.has(key):
			continue
		_start_burning(key, mat, int(wait.get("gen", 0)))
	# Burn, char and spread.
	for key in _burning.keys():
		if not _burning.has(key):
			continue
		var state: Dictionary = _burning[key]
		var mat := int(state["mat"])
		var rule := profile(mat)
		state["t"] = float(state["t"]) + delta
		var t: float = state["t"]
		if t > float(rule["char"]) and int(state["stage"]) == 0:
			state["stage"] = 1
			_charred_total += 1
			_char(key, 1)
		elif t > float(rule["char"]) * 2.0 and int(state["stage"]) == 1:
			state["stage"] = 2
			_char(key, 2)
		state["spread"] = float(state["spread"]) - delta
		if float(state["spread"]) <= 0.0:
			state["spread"] = float(rule["interval"]) * (0.8 + randf() * 0.4)
			_try_spread(key, mat, rule, int(state.get("gen", 0)), t)
		if t > float(rule["burn"]):
			if _world.burn_cell(key.x, key.y, key.z):
				if _crumble_cd <= 0.0:
					_crumble_cd = 0.16
					var scene_c := get_tree().current_scene
					if scene_c != null:
						FXUtil.char_crumble(scene_c, _cell_fx_pos(key, 0.0), mat)
			_burned_total += 1
			_burning.erase(key)
	_update_area_light()
	_update_burning_fx(delta)
	if _burning.is_empty() and _pending.is_empty():
		Sfx.fire_bed(false)
	FrameProfiler.leave()


func _start_burning(key: Vector3i, mat: int, gen := 0) -> void:
	var rule := profile(mat)
	if rule.is_empty():
		return
	_burning[key] = {
		"t": 0.0,
		"stage": 0,
		"mat": mat,
		"gen": gen,
		"spread": float(rule["interval"]) * (0.6 + randf() * 0.4),
	}
	_ignited_total += 1
	if _burning.size() == 1:
		Sfx.fire_bed(true)


func _try_spread(key: Vector3i, mat: int, rule: Dictionary, gen: int, age: float) -> void:
	# Spread only while the cell is fresh and only for a few generations, so a
	# fire front dies out instead of crawling across a whole wooden block.
	if gen >= int(rule.get("gens", 2)) or age > float(rule["burn"]) * 0.6:
		_world.detonate_barrel_near(Vector3((key.x + 0.5) * CELL, (key.y + 0.5) * CELL, (key.z + 0.5) * CELL), 2.0)
		return
	if randf() > float(rule["chance"]):
		return
	var dirs: Array = [
		Vector3i(1, 0, 0), Vector3i(-1, 0, 0),
		Vector3i(0, 1, 0), Vector3i(0, -1, 0),
		Vector3i(0, 0, 1), Vector3i(0, 0, -1),
	]
	if int(rule["dirs"]) == 4:
		# Asphalt fire crawls along the road layer, not into the air.
		dirs = [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]
	var spread := false
	for dir in dirs:
		var next: Vector3i = key + dir
		if _burning.has(next) or _pending.has(next):
			continue
		var next_mat := _world.cell_material(next.x, next.y, next.z)
		var next_rule := profile(next_mat)
		if next_rule.is_empty():
			continue
		if _burning.size() + _pending.size() >= MAX_BURNING or _pending.size() >= MAX_PENDING:
			break
		# The target material sets the delay: wood catches fast, asphalt slow.
		_pending[next] = {"at": _time + float(next_rule["delay"]), "mat": next_mat, "gen": gen + 1}
		spread = true
	if spread and _fx_cooldown <= 0.0:
		_fx_cooldown = 0.5
		var pos := Vector3((key.x + 0.5) * CELL, (key.y + 0.6) * CELL, (key.z + 0.5) * CELL)
		var scene := get_tree().current_scene
		FireFX.spawn(scene, pos, 0.5, 4.0)
		Sfx.play("fire", pos, -6.0)
	var center := Vector3((key.x + 0.5) * CELL, (key.y + 0.5) * CELL, (key.z + 0.5) * CELL)
	_world.detonate_barrel_near(center, 2.0)


func _cell_fx_pos(key: Vector3i, lift: float) -> Vector3:
	return Vector3((float(key.x) + 0.5) * CELL, (float(key.y) + 0.5) * CELL + lift * CELL, (float(key.z) + 0.5) * CELL)


## Continuous fire dressing while cells burn: smoke plumes that bend with the
## wind, small flame licks and embers at the burning edge, and a subtle heat
## shimmer over the fire. All of it is rate limited and scaled by preset.
func _update_burning_fx(delta: float) -> void:
	if _burning.is_empty():
		return
	var scene := get_tree().current_scene
	if scene == null:
		return
	var q := clampi(BlastFX.quality, 0, 3)
	var rate: float = float([0.72, 1.0, 1.18, 1.32][q])
	_edge_fx_t -= delta * rate
	_plume_fx_t -= delta * rate
	_shimmer_fx_t -= delta * rate
	var edge_due := _edge_fx_t <= 0.0
	var plume_due := _plume_fx_t <= 0.0
	var shimmer_due := _shimmer_fx_t <= 0.0
	if not (edge_due or plume_due or shimmer_due):
		return
	var keys := _burning.keys()
	var edge: Array[Vector3i] = []
	var tops: Array[Vector3i] = []
	# Only scan the burning cells when a timer is actually due.
	if edge_due or plume_due:
		for key in keys:
			var k: Vector3i = key
			if edge_due:
				var is_edge := false
				for dir in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1), Vector3i(0, 1, 0), Vector3i(0, -1, 0)]:
					if not _burning.has(k + dir):
						is_edge = true
						break
				if is_edge:
					edge.append(k)
			if plume_due and not _burning.has(k + Vector3i(0, 1, 0)):
				tops.append(k)
		if edge_due and edge.is_empty():
			for key in keys:
				var k2: Vector3i = key
				edge.append(k2)
		if plume_due and tops.is_empty():
			for key in keys:
				var k3: Vector3i = key
				tops.append(k3)

	if edge_due:
		_edge_fx_t = 0.27
		var k_edge: Vector3i = edge[randi() % edge.size()]
		FireFX.lick(scene, _cell_fx_pos(k_edge, 0.52), 0.55 + randf() * 0.20)
		var k_emb: Vector3i = edge[randi() % edge.size()]
		FireFX.embers(scene, _cell_fx_pos(k_emb, 0.62), 3 + q * 2)

	if plume_due:
		_plume_fx_t = 0.46
		var k_top: Vector3i = tops[randi() % tops.size()]
		FireFX.plume(scene, _cell_fx_pos(k_top, 0.72), 0.9 + randf() * 0.25)
		if q >= 2 and _burning.size() > 14 and randf() < 0.35:
			var k_top2: Vector3i = tops[randi() % tops.size()]
			FireFX.plume(scene, _cell_fx_pos(k_top2, 0.72), 0.85 + randf() * 0.20)

	if shimmer_due:
		_shimmer_fx_t = 1.35
		var k_sh: Vector3i = keys[randi() % keys.size()]
		FireFX.shimmer(scene, _cell_fx_pos(k_sh, 0.75), 0.74 + 0.09 * float(q))


## Fire chars wood (and smoulders asphalt) in two real stages: 1 turns the
## cell brown, 2 turns it black with ragged crumbled edges. The stage stays on
## the cell until the cell burns away and crumbles.
func _char(key: Vector3i, stage: int) -> void:
	if _world.cell_material(key.x, key.y, key.z) == 0:
		return
	_world.char_cell(key.x, key.y, key.z, stage)
