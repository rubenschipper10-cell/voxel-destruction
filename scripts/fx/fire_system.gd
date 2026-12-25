class_name FireSystem
extends Node3D

## Spreading fire (Piece 3). Fire climbs up and sideways through wood, jumps a
## one-cell air gap to a close wall, prop or upper floor, and is pushed downwind
## (the same wind that bends the smoke in FireFX). Fuel props (barrels, cars,
## the tanker) and voxel gas barrels catch quickly and blow, which starts more
## fire. Asphalt smoulders slowly along the road. Concrete, brick, metal and
## glass cannot burn and stop the spread.
##
## A cell that burns long enough browns, turns black, then breaks off on its
## own through VoxelWorld.burn_cell, so the support system drops what it held.
## Each preset caps how many cells may burn at once and how many cells one
## fire may consume, and the spread work is limited per frame.
##
## Run: checked by tools/fire_test.gd, tools/spreading_fire_test.gd and others.

const CELL := 0.5
## Piece 13 shared material rules: fire draft weight and burn-out factor.
const ReactionRulesScript := preload("res://scripts/world/reaction_rules.gd")
## Hard ceiling (ULTRA). Per-preset caps are in CAP_BY_QUALITY.
const MAX_BURNING := 160
const MAX_PENDING := 160
## Burning cells allowed at once: LOW, MEDIUM, HIGH, ULTRA. Piece 7 raised the
## lower presets so a default MEDIUM fire has a fuller body.
const CAP_BY_QUALITY := [56, 96, 128, 160]
## Burning props allowed at once (wood props, cars, fuel props).
const PROP_CAP_BY_QUALITY := [6, 10, 14, 18]
## A fire stops lighting new cells after this many cells times the cap, so it
## always burns out instead of crawling across the whole block. Piece 7 raised
## this from 2 to 4 so a wooden building can burn down in one fire.
const EVENT_BUDGET_MUL := 4
## Spread attempts per frame (each attempt checks the neighbours of one cell).
const SPREAD_BUDGET := 8
## Same wind as FireFX.WIND, normalised here for spread weighting.
const WIND_DIR := Vector3(0.936, 0.0, 0.352)
const UP_WEIGHT := 1.9
const DOWN_WEIGHT := 0.35
## Adding a new burning cell is spread over frames too: at most this many
## pending cells catch and start burning in one frame.
const CATCH_BUDGET := 10
## Graceful die-down: when the last cell goes out, the one fire light keeps
## its place and fades out over this many seconds instead of popping off.
const AFTERGLOW_S := 1.6

var _world: VoxelWorld
## Burning cells: key -> {"t", "stage", "mat", "spread", "gen"}.
var _burning := {}
## Cells waiting to catch: key -> {"at", "mat", "gen"}. The wait depends on material.
var _pending := {}
var _time := 0.0
var _ignited_total := 0
var _burned_total := 0
var _charred_total := 0
## New cells scheduled since the last time the fire was fully out.
var _event_ignited := 0
## Every cell this fire has scheduled since RESET MAP; tests ask was_ignited.
var _touched := {}
var _spread_left := 0
var _fx_cooldown := 0.0
var _edge_fx_t := 0.0
var _plume_fx_t := 0.0
var _shimmer_fx_t := 0.0
## Short cooldown so a burning wall crumbles with ash and chips at a bounded
## rate instead of building one particle system for every burned cell.
var _crumble_cd := 0.0
var _ash_cd := 0.0
## Check burning cells against fuel props and gas barrels every 0.2 s.
var _chain_probe_t := 0.2
var _rng := RandomNumberGenerator.new()
var _last_quality := -1
## One warm light at the middle of the burning cells, so a fire lights its
## street, wall and smoke. When the last cell goes out it fades over AFTERGLOW_S.
var _area_light: OmniLight3D
var _was_burning := false
var _last_light_e := 0.0
var _last_light_pos := Vector3.ZERO
var _afterglow_t := 0.0
var _afterglow_e := 0.0
## Piece 18: heat strain pulse timer, so fire weakens structure around it.
var _heat_t := 0.0
## Piece 13: fire-follows-damage counters for the reaction gate.
var _draft_events := 0
var _weak_breaks := 0
var _hole_climbs := 0


func _ready() -> void:
	add_to_group("fire_system")
	_world = get_tree().get_first_node_in_group("voxel_world") as VoxelWorld
	_rng.seed = 0x5F1E32
	_last_quality = clampi(BlastFX.quality, 0, 3)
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


static func cap_for_quality(q: int) -> int:
	return int(CAP_BY_QUALITY[clampi(q, 0, 3)])


static func prop_cap_for_quality(q: int) -> int:
	return int(PROP_CAP_BY_QUALITY[clampi(q, 0, 3)])


## Per-material fire rule. Empty means the material does not burn.
## char: seconds to brown, break: seconds until the cell breaks off and burns
## away, interval: seconds between spread attempts, chance: base chance per
## neighbour, delay: seconds before a neighbouring cell catches, gens: how many
## cells a fire front may travel, gap: chance to jump a one-cell air gap.
static func profile(mat: int) -> Dictionary:
	match mat:
		VoxelMaterials.WOOD:
			return {
				"char": 0.50, "break": 2.6, "burn": 2.6,
				"interval": 0.34, "chance": 0.58, "delay": 0.10,
				"gens": 48, "gap": 0.55, "dirs": 6,
			}
		VoxelMaterials.ASPHALT:
			return {
				"char": 1.3, "break": 4.5, "burn": 4.5,
				"interval": 1.0, "chance": 0.20, "delay": 1.0,
				"gens": 3, "gap": 0.0, "dirs": 4,
			}
		_:
			return {}


## Delay before a cell of this material catches. -1 means it cannot burn.
static func delay_for_material(mat: int) -> float:
	var p := profile(mat)
	return float(p["delay"]) if not p.is_empty() else -1.0


## Burning cells allowed at once at the current graphics preset.
func burning_cap() -> int:
	return cap_for_quality(int(BlastFX.quality))


## Burning props allowed at once at the current graphics preset.
func prop_cap() -> int:
	return prop_cap_for_quality(int(BlastFX.quality))


func _event_budget() -> int:
	return burning_cap() * EVENT_BUDGET_MUL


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
	var prop_room := prop_cap() - _burning_prop_count()
	for node in get_tree().get_nodes_in_group("prop"):
		if prop_room <= 0:
			break
		var prop := node as PropBody
		if prop == null or not is_instance_valid(prop) or prop.dead or prop.burning:
			continue
		if not (prop.kind in ["crate", "fence", "table", "chair", "bench", "pallet", "planter"]):
			continue
		if prop.global_position.distance_to(pos) <= radius * 0.9:
			prop.catch_fire()
			prop_room -= 1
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


func _can_add() -> bool:
	if _burning.size() + _pending.size() >= burning_cap():
		return false
	if _pending.size() >= MAX_PENDING:
		return false
	if _event_ignited >= _event_budget():
		return false
	return true


func _schedule(key: Vector3i, mat: int, rule: Dictionary, delay: float, gen: int) -> bool:
	if rule.is_empty() or _burning.has(key) or _pending.has(key):
		return false
	if not _can_add():
		return false
	_pending[key] = {"at": _time + maxf(delay, 0.0), "mat": mat, "gen": gen}
	_touched[key] = true
	_event_ignited += 1
	return true


## True when this fire has lit (or scheduled) this cell since RESET MAP.
func was_ignited(gx: int, gy: int, gz: int) -> bool:
	return _touched.has(Vector3i(gx, gy, gz))


func ignite_cell(gx: int, gy: int, gz: int) -> bool:
	if _world == null:
		return false
	var mat := _world.cell_material(gx, gy, gz)
	var rule := profile(mat)
	if rule.is_empty():
		return false
	return _schedule(Vector3i(gx, gy, gz), mat, rule, float(rule["delay"]), 0)


func _burning_prop_count() -> int:
	var count := 0
	for node in get_tree().get_nodes_in_group("prop"):
		var prop := node as PropBody
		if prop != null and is_instance_valid(prop) and not prop.dead and prop.burning:
			count += 1
	return count


## Piece 13: fire-follows-damage report for the reaction gate.
func reaction_stats() -> Dictionary:
	return {"draft_events": _draft_events, "weak_breaks": _weak_breaks, "hole_climbs": _hole_climbs}


## Puts every fire out and clears the counters (RESET MAP).
func reset() -> void:
	_burning.clear()
	_pending.clear()
	_touched.clear()
	_time = 0.0
	_ignited_total = 0
	_burned_total = 0
	_charred_total = 0
	_event_ignited = 0
	_spread_left = 0
	_fx_cooldown = 0.0
	_edge_fx_t = 0.0
	_plume_fx_t = 0.0
	_shimmer_fx_t = 0.0
	_crumble_cd = 0.0
	_ash_cd = 0.0
	_chain_probe_t = 0.2
	_heat_t = 0.0
	_draft_events = 0
	_weak_breaks = 0
	_hole_climbs = 0
	_was_burning = false
	_last_light_e = 0.0
	_afterglow_t = 0.0
	_afterglow_e = 0.0
	_rng.seed = 0x5F1E32
	if _area_light != null:
		_area_light.light_energy = 0.0
		_area_light.visible = false
	FireFX.clear_fire(get_tree())
	Sfx.fire_bed(false)


## Clears only the live burning state (cells, props, loose rubble, light and
## sound) but keeps the char marks. Used when the graphics preset changes.
func extinguish_all() -> void:
	_burning.clear()
	_pending.clear()
	_event_ignited = 0
	_spread_left = 0
	_chain_probe_t = 0.2
	_was_burning = false
	_last_light_e = 0.0
	_afterglow_t = 0.0
	_afterglow_e = 0.0
	if _area_light != null:
		_area_light.light_energy = 0.0
		_area_light.visible = false
	var props := get_tree().get_first_node_in_group("props")
	if props != null and props.has_method("extinguish_all"):
		props.call("extinguish_all")
	var debris := get_tree().get_first_node_in_group("debris_manager")
	if debris != null and debris.has_method("extinguish_all"):
		debris.call("extinguish_all")
	# Preset change keeps the char marks but stops all live fire FX: flames,
	# smoke columns, embers and heat shimmer. No pooled burst leaks.
	FireFX.clear_fire(get_tree())
	Sfx.fire_bed(false)


## A preset change must not leave fire running past the new cap or with stale
## FX. FireSystem checks this every frame; the game root also calls it while
## paused because the Fire node stops processing then.
func sync_preset() -> bool:
	var q := clampi(BlastFX.quality, 0, 3)
	if q == _last_quality:
		return false
	_last_quality = q
	var had_fire := not _burning.is_empty() or not _pending.is_empty()
	if had_fire:
		extinguish_all()
	return had_fire


func _update_area_light(delta := 0.0) -> void:
	if _area_light == null:
		return
	if _burning.is_empty():
		if _was_burning:
			# The fuel ran out: hold the last glow and let it die down.
			_was_burning = false
			_afterglow_t = AFTERGLOW_S
			_afterglow_e = _last_light_e
		if _afterglow_t > 0.0 and _afterglow_e > 0.0:
			_afterglow_t = maxf(0.0, _afterglow_t - delta)
			var k := _afterglow_t / AFTERGLOW_S
			_area_light.global_position = _last_light_pos
			_area_light.omni_range = 7.5
			_area_light.light_volumetric_fog_energy = 1.2
			_area_light.light_energy = _afterglow_e * k * k
			_area_light.visible = k > 0.02
			if k <= 0.02:
				_afterglow_t = 0.0
				_afterglow_e = 0.0
				_area_light.light_energy = 0.0
				_area_light.visible = false
			return
		if _area_light.visible:
			_area_light.visible = false
			_area_light.light_energy = 0.0
		return
	_was_burning = true
	_afterglow_t = 0.0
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
	_last_light_e = _area_light.light_energy
	_last_light_pos = centre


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
	sync_preset()
	_time += delta
	_fx_cooldown = maxf(0.0, _fx_cooldown - delta)
	_crumble_cd = maxf(0.0, _crumble_cd - delta)
	_ash_cd = maxf(0.0, _ash_cd - delta)
	_spread_left = SPREAD_BUDGET
	# Every 0.2 s: heat reaches fuel props and voxel gas barrels near burning
	# cells. This turns a wood wall fire into a barrel, car or gas line blast.
	_chain_probe_t -= delta
	if _chain_probe_t <= 0.0:
		_chain_probe_t = 0.2
		var prop_burn := _burning_prop_count()
		# Prop fires are heat sources too: a fence line chain needs the same
		# probe even when no voxel cell is burning.
		if not _burning.is_empty() or prop_burn > 0:
			_probe_fuel()
		# One sound hook covers cell fire and burning props; it stops when
		# the last cell and the last burning prop are out.
		Sfx.fire_bed(not _burning.is_empty() or prop_burn > 0)
	# Pending cells catch only after the delay that belongs to their material.
	var caught := 0
	for key in _pending.keys():
		if caught >= CATCH_BUDGET:
			break
		var wait: Dictionary = _pending[key]
		if _time < float(wait["at"]):
			continue
		_pending.erase(key)
		var mat := int(wait["mat"])
		if _world.cell_material(key.x, key.y, key.z) != mat:
			continue
		if _burning.has(key):
			continue
		if _burning.size() >= burning_cap():
			continue
		_start_burning(key, mat, int(wait.get("gen", 0)))
		caught += 1
	# Burn, char, spread and break.
	for key in _burning.keys():
		if not _burning.has(key):
			continue
		var state: Dictionary = _burning[key]
		var mat := int(state["mat"])
		var rule := profile(mat)
		if rule.is_empty():
			_burning.erase(key)
			continue
		state["t"] = float(state["t"]) + delta
		var t: float = state["t"]
		if t > float(rule["char"]) and int(state["stage"]) == 0:
			state["stage"] = 1
			_charred_total += 1
			_char(key, 1)
		if t > float(rule["char"]) * 1.8 and int(state["stage"]) == 1:
			state["stage"] = 2
			_char(key, 2)
		state["spread"] = float(state["spread"]) - delta
		if float(state["spread"]) <= 0.0 and _spread_left > 0 and t <= float(rule["break"]) * 0.8:
			_spread_left -= 1
			state["spread"] = float(rule["interval"]) * (0.8 + _rng.randf() * 0.4)
			_try_spread(key, mat, rule, int(state.get("gen", 0)), t)
		# Piece 13: burnt wood gets weaker and breaks sooner; a cracked cell
		# (from a blast or from its own char) gives way first, and open air
		# around a hole burns hotter.
		var break_t := float(rule["break"]) * float(ReactionRulesScript.profile(ReactionRulesScript.kind_for(mat, false)).get("fire_break", 1.0))
		if mat == VoxelMaterials.WOOD:
			var dmg_lv := _world.damage_at_cell(key.x, key.y, key.z)
			if dmg_lv >= 2:
				break_t *= 0.62
			elif dmg_lv >= 1:
				break_t *= 0.86
			if _open_neighbors(key) >= 2:
				break_t *= 0.94
		if t >= break_t:
			_break_cell(key, mat, rule, int(state.get("gen", 0)))
			_burning.erase(key)
	# Piece 18: burned cells send a slow heat pulse into the structure around
	# them. Concrete, brick and wood floors near a fire take load, so a
	# burning floor sags and drops sooner.
	_heat_t = maxf(0.0, _heat_t - delta)
	if _heat_t <= 0.0 and not _burning.is_empty():
		_heat_t = 0.35
		var pulsed := 0
		for hkey in _burning.keys():
			var hstate: Dictionary = _burning[hkey]
			if int(hstate.get("stage", 0)) < 2:
				continue
			_world.call("add_heat_strain", _cell_fx_pos(hkey, 0.0), 1.6, 0.30)
			pulsed += 1
			if pulsed >= 6:
				break
	_update_area_light(delta)
	_update_burning_fx(delta)
	if _burning.is_empty() and _pending.is_empty():
		_event_ignited = 0
	FrameProfiler.leave()


## Sends burning cell points to the prop manager (fuel barrels, cars, the
## tanker and wooden props) and sets off voxel gas barrels that the fire
## touches, so gas lines burst and feed the fire.
func _probe_fuel() -> void:
	var cell_points: Array[Vector3] = []
	for key in _burning.keys():
		cell_points.append(Vector3((key.x + 0.5) * CELL, (key.y + 0.5) * CELL, (key.z + 0.5) * CELL))
		if cell_points.size() >= 32:
			break
	# Burning props are heat sources too: fire runs along a fence, from crate
	# to crate, and from a burning wall to a car or barrel next to it. Fuel
	# barrels are only set off by burning cells, so a barrel still on its fuse
	# cannot preempt the blast chain or jump across a wall.
	var prop_points: Array[Vector3] = []
	for node in get_tree().get_nodes_in_group("prop"):
		var prop := node as PropBody
		if prop != null and is_instance_valid(prop) and not prop.dead and prop.burning:
			prop_points.append(prop.global_position + Vector3.UP * 0.3)
			if prop_points.size() >= 12:
				break
	if cell_points.is_empty() and prop_points.is_empty():
		return
	var pm := get_tree().get_first_node_in_group("props")
	if pm != null and pm.has_method("on_wood_fire"):
		var room := maxi(0, prop_cap() - _burning_prop_count())
		pm.call("on_wood_fire", cell_points, room, prop_points)
	# Voxel gas barrels: a barrel within reach of a burning cell bursts loose.
	for center in _world.live_gas_barrels():
		for p in cell_points:
			if p.distance_squared_to(center) <= 1.7 * 1.7:
				if _world.detonate_barrel_near(center, 0.9):
					ignite(center, 1.6)
				break


func _start_burning(key: Vector3i, mat: int, gen := 0) -> void:
	var rule := profile(mat)
	if rule.is_empty():
		return
	_burning[key] = {
		"t": 0.0,
		"stage": 0,
		"mat": mat,
		"gen": gen,
		"spread": float(rule["interval"]) * (0.6 + _rng.randf() * 0.4),
	}
	_ignited_total += 1
	if _burning.size() == 1:
		Sfx.fire_bed(true)
	# The sound also hooks here at the very start, before the first tick.
	if not _burning.is_empty():
		Sfx.fire_bed(true)


func _dir_weight(dir: Vector3i) -> float:
	if dir.y > 0:
		return UP_WEIGHT
	if dir.y < 0:
		return DOWN_WEIGHT
	return clampf(1.0 + 2.2 * (WIND_DIR.x * float(dir.x) + WIND_DIR.z * float(dir.z)), 0.2, 3.1)


## Count air faces around a cell. A cell with two or more open faces sits on a
## hole or a broken wall, so fire drafts through it faster.
func _open_neighbors(key: Vector3i) -> int:
	var open := 0
	for d in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 1, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]:
		if _world.cell_material(key.x + d.x, key.y + d.y, key.z + d.z) == 0:
			open += 1
	return open


func _try_spread(key: Vector3i, mat: int, rule: Dictionary, gen: int, age: float) -> void:
	var center := Vector3((key.x + 0.5) * CELL, (key.y + 0.5) * CELL, (key.z + 0.5) * CELL)
	# Fire also sets off any voxel gas barrel right next to a burning cell.
	if _world.detonate_barrel_near(center, 2.0):
		ignite(center, 1.6)
	if gen >= int(rule.get("gens", 2)) or age > float(rule["break"]) * 0.8:
		return
	var dirs: Array[Vector3i] = [
		Vector3i(1, 0, 0), Vector3i(-1, 0, 0),
		Vector3i(0, 1, 0), Vector3i(0, -1, 0),
		Vector3i(0, 0, 1), Vector3i(0, 0, -1),
	]
	if int(rule["dirs"]) == 4:
		# Asphalt fire crawls along the road layer, not into the air.
		dirs = [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]
	# Piece 13: cracks and holes make drafts. A cracked or open burning cell
	# spreads a little stronger, and a wall that already broke open lets the
	# fire climb through the gap. Caps and the per-frame spread budget are
	# unchanged; this is only a chance weight on the same attempts.
	var open_n := _open_neighbors(key)
	var draft_air := open_n >= 2
	var damaged := _world.damage_at_cell(key.x, key.y, key.z) > 0
	var rx_rule: Dictionary = ReactionRulesScript.profile(ReactionRulesScript.kind_for(mat, false))
	var chance := float(rule["chance"]) + float(rx_rule.get("fire_draft", 0.0)) * (1.0 if (draft_air or damaged) else 0.0)
	if draft_air or damaged:
		_draft_events += 1
	var spread := false
	for dir in dirs:
		if not _can_add():
			break
		var next: Vector3i = key + dir
		if _burning.has(next) or _pending.has(next):
			continue
		var next_mat := _world.cell_material(next.x, next.y, next.z)
		var next_rule := profile(next_mat)
		if next_rule.is_empty():
			continue
		# The windward and upward sides catch far more often than the rest.
		if _rng.randf() > chance * _dir_weight(dir) / 3.1:
			continue
		if _schedule(next, next_mat, next_rule, float(next_rule["delay"]), gen + 1):
			spread = true
			if draft_air and dir.y > 0:
				_hole_climbs += 1
	# Jump a one-cell air gap to a close wooden wall or upper floor. Solid
	# concrete, brick, metal or glass in the gap stops the jump.
	var gap := float(rule.get("gap", 0.0))
	if gap > 0.0 and draft_air:
		gap = minf(1.0, gap + 0.05)
	if gap > 0.0 and _can_add():
		for gap_dir in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1), Vector3i(0, 1, 0)]:
			if not _can_add():
				break
			var mid: Vector3i = key + gap_dir
			if _world.cell_material(mid.x, mid.y, mid.z) != VoxelMaterials.AIR:
				continue
			var target: Vector3i = key + gap_dir * 2
			var tmat := _world.cell_material(target.x, target.y, target.z)
			var trule := profile(tmat)
			if trule.is_empty():
				continue
			if _rng.randf() > gap * _dir_weight(gap_dir) / 3.1:
				continue
			if _schedule(target, tmat, trule, float(trule["delay"]) * 1.4, gen + 1):
				spread = true
	if spread and _fx_cooldown <= 0.0:
		_fx_cooldown = 0.5
		FireFX.spawn(get_tree().current_scene, center, 0.5, 4.0)
		Sfx.play("fire", center, -6.0)


## A cell that burned long enough breaks off on its own. burn_cell removes it
## and emits region_destroyed, so the collapse system drops what it held. The
## fire passes on as embers: close burnable neighbours catch, a one-cell gap
## downwind or above is bridged, and nearby wood rubble is charred.
func _break_cell(key: Vector3i, mat: int, rule: Dictionary, gen: int) -> void:
	if _world.cell_material(key.x, key.y, key.z) != mat:
		return
	var pos := _cell_fx_pos(key, 0.0)
	var was_damaged := _world.damage_at_cell(key.x, key.y, key.z) > 0
	if not _world.burn_cell(key.x, key.y, key.z):
		return
	_burned_total += 1
	if was_damaged:
		_weak_breaks += 1
	if _crumble_cd <= 0.0:
		_crumble_cd = 0.16
		var scene := get_tree().current_scene
		if scene != null:
			FXUtil.char_crumble(scene, pos, mat)
	if _ash_cd <= 0.0:
		_ash_cd = 0.22
		var scene2 := get_tree().current_scene
		if scene2 != null:
			FireFX.embers(scene2, pos + Vector3.UP * 0.15, 3)
		var debris := get_tree().get_first_node_in_group("debris_manager")
		if debris != null and debris.has_method("fire_area"):
			debris.call("fire_area", pos, 1.15, 0.8)
	var center := Vector3((key.x + 0.5) * CELL, (key.y + 0.5) * CELL, (key.z + 0.5) * CELL)
	if _world.detonate_barrel_near(center, 1.8):
		ignite(center, 1.5)
	_spread_after_break(key, mat, rule, gen)


## Embers keep the front alive when a burning cell breaks: the windward and
## upward burnable neighbours catch without a roll, and one gap downwind or
## straight above is bridged when that cell is burnable too.
func _spread_after_break(key: Vector3i, mat: int, rule: Dictionary, gen: int) -> void:
	if gen >= int(rule.get("gens", 2)) + 2:
		return
	var candidates: Array[Vector3i] = [Vector3i(0, 1, 0), Vector3i(1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, -1, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, -1)]
	if int(rule["dirs"]) == 4:
		candidates = [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]
	var added := 0
	for dir in candidates:
		if added >= 2 or not _can_add():
			break
		var next: Vector3i = key + dir
		if _burning.has(next) or _pending.has(next):
			continue
		var nmat := _world.cell_material(next.x, next.y, next.z)
		var nrule := profile(nmat)
		if nrule.is_empty():
			continue
		if _schedule(next, nmat, nrule, float(nrule["delay"]) * 0.9, gen + 1):
			added += 1
	var gap := float(rule.get("gap", 0.0))
	if gap <= 0.0:
		return
	for gap_dir in [Vector3i(1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 1, 0)]:
		if not _can_add():
			break
		var mid: Vector3i = key + gap_dir
		if _world.cell_material(mid.x, mid.y, mid.z) != VoxelMaterials.AIR:
			continue
		var target: Vector3i = key + gap_dir * 2
		var tmat := _world.cell_material(target.x, target.y, target.z)
		var trule := profile(tmat)
		if trule.is_empty():
			continue
		_schedule(target, tmat, trule, float(trule["delay"]) * 1.6, gen + 1)
		break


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
	var rate: float = float([0.78, 1.0, 1.15, 1.28][q])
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
	var top_best := Vector3i(0, -9999, 0)
	var have_top := false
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
			# The smoke column starts from the highest burning cell, so one
			# thin plume reads above the flame body instead of scattered puffs.
			if plume_due and not _burning.has(k + Vector3i(0, 1, 0)):
				if not have_top or k.y > top_best.y:
					top_best = k
					have_top = true
		if edge_due and edge.is_empty():
			for key in keys:
				edge.append(key as Vector3i)
		if plume_due and not have_top:
			top_best = keys[_rng.randi() % keys.size()]

	if edge_due:
		_edge_fx_t = 0.20
		# A fuller flame body: one lick is sparse, so larger fires get two or
		# three at different edge cells. Still the same pooled flame emitter.
		var licks := 1
		if _burning.size() > 8:
			licks = 2
		if _burning.size() > 32:
			licks = 3
		var last_i := -1
		for i in licks:
			var pick := _rng.randi() % edge.size()
			if pick == last_i and edge.size() > 1:
				pick = (pick + 1) % edge.size()
			last_i = pick
			var k_edge: Vector3i = edge[pick]
			FireFX.lick(scene, _cell_fx_pos(k_edge, 0.52), 0.60 + _rng.randf() * 0.24)
		var k_emb: Vector3i = edge[_rng.randi() % edge.size()]
		FireFX.embers(scene, _cell_fx_pos(k_emb, 0.62), 2 + q)

	if plume_due:
		_plume_fx_t = 0.34
		FireFX.plume(scene, _cell_fx_pos(top_best, 0.72), 0.95 + _rng.randf() * 0.20)
		if q >= 2 and _burning.size() > 24 and _rng.randf() < 0.30:
			FireFX.plume(scene, _cell_fx_pos(top_best, 0.80), 0.85 + _rng.randf() * 0.15)

	if shimmer_due:
		_shimmer_fx_t = 1.35
		var k_sh: Vector3i = keys[_rng.randi() % keys.size()]
		FireFX.shimmer(scene, _cell_fx_pos(k_sh, 0.75), 0.74 + 0.09 * float(q))


## Fire chars wood (and smoulders asphalt) in two real stages: 1 turns the
## cell brown, 2 turns it black with ragged crumbled edges. The stage stays on
## the cell until the cell burns away and crumbles.
func _char(key: Vector3i, stage: int) -> void:
	if _world.cell_material(key.x, key.y, key.z) == 0:
		return
	_world.char_cell(key.x, key.y, key.z, stage)
	# Piece 13: black char (stage 2) makes wood weaker, so it breaks sooner
	# under its own fire and under load. Stage 1 only browns it, so a fire still
	# has the same time to spread through a room as before. (Piece 18 closeout
	# tried weakening at stage 1 too: a seeded house fire dropped its ground
	# floor before it could climb, so stage 1 stays a look-only stage.)
	if stage >= 2:
		_world.call("weaken_cell", key.x, key.y, key.z, 1)
