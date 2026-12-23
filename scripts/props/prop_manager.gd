class_name PropManager
extends Node3D

## Everything in the street that is not a voxel: cars, lamps, fences, crates,
## tables, chairs, gas barrels and one fuel tanker. A hit moves the piece, a
## fuel piece burns and explodes, and every move is counted for the goal.

var _props: Array[PropBody] = []
var _world: VoxelWorld
var _debris: Node
var _fire: Node
var _fuel_total := 0
var _fuel_destroyed := 0
var _moved := 0
var _last_push_fx_ms := 0

## Piece 19: ordered, capped chain reactions. Every chain target gets a short
## fuse (40-120 ms per step, sorted by distance) and a wall blocks the chain.
const CHAIN_BARREL_RADIUS := 6.5
const CHAIN_CAR_RADIUS := 6.0
const CHAIN_CAR_BARREL_RADIUS := 4.0
const CHAIN_GAS_LINE_RADIUS := 6.0
const CHAIN_FIRE_RADIUS := 2.6
const CHAIN_STEP_MIN_MS := 40.0
const CHAIN_STEP_MAX_MS := 120.0
const CHAIN_MAX_EVENTS := 8
const CHAIN_LIVE_CAP := 185
var _chain_events: Array[Dictionary] = []
var _chain_failures: Array[Dictionary] = []
var _chain_meta := {}
var _chain_roots: Array[Dictionary] = []
var _chain_root_events := {}
var _chain_root_serial := 0
var _chain_processing_root := 0
var _chain_worst_ms := 0.0
var _chain_last_ms := 0.0
var _chain_first_fire_ms := -1


func _ready() -> void:
	add_to_group("props")
	_world = get_tree().get_first_node_in_group("voxel_world") as VoxelWorld
	_debris = get_tree().get_first_node_in_group("debris_manager")
	_fire = get_tree().get_first_node_in_group("fire_system")
	if _world != null and not _world.barrel_loose.is_connected(_on_world_barrel_loose):
		_world.barrel_loose.connect(_on_world_barrel_loose)
	_spawn_all()
	var fuel := 0
	for prop in _props:
		if prop.fuel:
			fuel += 1
	_fuel_total = fuel + _barrels_left()


func prop_count() -> int:
	return _props.size()


func fuel_total() -> int:
	return _fuel_total


func fuel_destroyed() -> int:
	return _fuel_destroyed


func moved_count() -> int:
	return _moved


func count_of(kind: String) -> int:
	var total := 0
	for prop in _props:
		if is_instance_valid(prop) and prop.kind == kind:
			total += 1
	return total


func dead_count_of(kind: String) -> int:
	var total := 0
	for prop in _props:
		if is_instance_valid(prop) and prop.kind == kind and prop.dead:
			total += 1
	return total


## A wooden prop burned away: hidden for RESET MAP, no explosion.
func burn_out_prop(prop: PropBody) -> void:
	if not is_instance_valid(prop):
		return
	# PropBody marks dead just before it calls this, so do not gate the break
	# reaction on prop.dead: wooden props must still shed splinters and dust.
	var scene := get_tree().current_scene
	if scene != null:
		FXUtil.prop_react(scene, prop.global_position, prop.kind, 0.9, Vector3.UP, "break")
	prop.kill_for_map()
	Sfx.play("wood", prop.global_position, -2.0, 1.1)


## Blast damage: every prop within the radius takes a hit scaled by distance.
## Props a little beyond the hit radius also pick up blast scorch, strongest
## on the side facing the blast; the soot stays on the real prop mesh.
func damage(pos: Vector3, radius: float, power: float) -> void:
	FrameProfiler.enter("prop_damage")
	var scorch_radius := radius * 1.12
	var scorch_power := clampf(0.55 + power * 0.22, 0.55, 1.0)
	for prop in _props.duplicate():
		if not is_instance_valid(prop) or prop.dead:
			continue
		var dist: float = prop.global_position.distance_to(pos)
		if dist > scorch_radius:
			continue
		prop.scorch_from(pos, scorch_radius, scorch_power)
		if dist > radius:
			continue
		var falloff := clampf(1.0 - dist / maxf(radius, 0.1), 0.0, 1.0)
		prop.take_hit(pos, (0.35 + falloff) * power)
		if power >= 1.2 and falloff >= 0.3 and prop.kind in ["crate", "fence", "table", "chair"]:
			prop.catch_fire()
	FrameProfiler.leave()


## A gravity well drags props toward a point. Frozen props wake first.
func pull(pos: Vector3, radius: float, strength: float) -> int:
	if radius <= 0.0 or strength <= 0.0:
		return 0
	var radius_sq := radius * radius
	var pulled := 0
	for prop in _props:
		if not is_instance_valid(prop) or prop.dead:
			continue
		var offset: Vector3 = pos - prop.global_position
		var dist_sq := offset.length_squared()
		if dist_sq > radius_sq or dist_sq < 0.0001:
			continue
		if prop.freeze:
			prop.freeze = false
			prop.sleeping = false
			prop_moved(prop)
		prop.sleeping = false
		var falloff := 1.0 - sqrt(dist_sq) / radius
		prop.apply_central_impulse(offset.normalized() * strength * falloff * prop.mass)
		pulled += 1
	return pulled


func prop_moved(prop: Node) -> void:
	_moved += 1
	# A pushed prop sheds a little material dust and chips. One push reaction
	# every 90 ms across the whole street keeps a pile-up light.
	if not (prop is PropBody):
		return
	var body := prop as PropBody
	if body.dead:
		return
	var now := Time.get_ticks_msec()
	if now - _last_push_fx_ms < 90:
		return
	_last_push_fx_ms = now
	body.react("push", 0.35, Vector3.UP)


func explode_prop(prop: PropBody) -> void:
	if not is_instance_valid(prop):
		return
	var chain_started := Time.get_ticks_usec()
	FrameProfiler.enter("prop_damage")
	var pos := prop.global_position
	var prop_id := prop.get_instance_id()
	var root := _chain_processing_root
	var meta: Dictionary = _chain_meta.get(prop_id, {})
	if root == 0:
		root = int(meta.get("root", 0))
	if root == 0:
		root = _new_chain_root("root_" + prop.kind)
	var kind_name := prop.kind
	var radius := 2.4
	if prop.kind == "tanker":
		radius = 3.8
	elif prop.kind == "car":
		radius = 2.0
	if prop.fuel:
		_fuel_destroyed += 1
	var scene := get_tree().current_scene
	if scene != null:
		FXUtil.prop_react(scene, pos, prop.kind, 1.3, Vector3.UP, "break")
	# The prop is hidden, not freed, so RESET MAP can bring it back.
	prop.kill_for_map()

	var cells_broken := 0
	if _world != null:
		var result := _world.destroy_sphere(pos, radius)
		cells_broken = int(result["count"])
		if _debris != null and cells_broken > 0:
			_debris.call("spawn_rubble", result["positions"], result["materials"], pos, clampf(radius / 2.0, 1.0, 2.6))
	if _fire != null:
		_fire.call("ignite", pos, radius)
	BlastFX.spawn(get_tree().current_scene, pos, "tanker" if prop.kind == "tanker" else "c4", Vector3.UP, VoxelMaterials.METAL, false)
	Sfx.play("c4" if prop.kind == "tanker" else "rocket", pos, 3.0, 0.9 if prop.kind == "tanker" else 1.1)
	# A barrel, car or tanker sets off what stands next to it too. The damage
	# call lights fuses and pushes neighbour barrels, and the shockwave wakes
	# resting debris so the blast visibly throws the pile.
	damage(pos, radius * 2.2, 1.5)
	if _debris != null:
		_debris.call("shockwave", pos, radius * 4.0, 15.0, true)
	_record_explosion(prop, pos, root, meta, cells_broken, kind_name)
	if int(_chain_root_events.get(root, 0)) < CHAIN_MAX_EVENTS:
		_chain_processing_root = root
		_schedule_chains(prop, pos, kind_name, root)
		_chain_processing_root = 0
	_chain_meta.erase(prop_id)
	_chain_last_ms = float(Time.get_ticks_usec() - chain_started) / 1000.0
	_chain_worst_ms = maxf(_chain_worst_ms, _chain_last_ms)
	FrameProfiler.leave()


## Puts every prop back where it started, standing still and not burning.
func reset_all() -> void:
	for prop in _props:
		if is_instance_valid(prop):
			prop.reset_for_map()
	_fuel_destroyed = 0
	_moved = 0
	_last_push_fx_ms = 0
	_chain_events.clear()
	_chain_failures.clear()
	_chain_meta.clear()
	_chain_roots.clear()
	_chain_root_events.clear()
	_chain_root_serial = 0
	_chain_processing_root = 0
	_chain_worst_ms = 0.0
	_chain_last_ms = 0.0
	_chain_first_fire_ms = -1
	var fuel := 0
	for prop in _props:
		if is_instance_valid(prop) and prop.fuel:
			fuel += 1
	_fuel_total = fuel + _barrels_left()


func _barrels_left() -> int:
	var left := 0
	if _world != null:
		left += _world.gas_barrel_total()
	return left


# --- piece 19 chain scheduler -------------------------------------------------

func _new_chain_root(kind: String) -> int:
	_chain_root_serial += 1
	var root := _chain_root_serial
	_chain_root_events[root] = 0
	_chain_roots.append({"id": root, "kind": kind, "events": 0, "steps": 0})
	_chain_events.append({
		"id": _chain_events.size(), "root": root, "kind": kind, "source": "", "target": kind,
		"distance": 0.0, "delay_ms": 0.0, "actual_delay_ms": 0.0, "cells_broken": 0,
		"step": 0, "state": "root", "at_ms": Time.get_ticks_msec(),
		"source_pos": Vector3.ZERO, "target_pos": Vector3.ZERO, "root_pos": Vector3.ZERO,
	})
	return root


func _record_explosion(prop: PropBody, pos: Vector3, root: int, meta: Dictionary, cells: int, kind_name: String) -> void:
	var now := Time.get_ticks_msec()
	if meta.is_empty():
		# A direct fuse explosion (root). Update the root event's cell count.
		for i in range(_chain_events.size() - 1, -1, -1):
			var e: Dictionary = _chain_events[i]
			if int(e["root"]) == root and String(e["state"]) == "root":
				e["cells_broken"] = int(e["cells_broken"]) + cells
				e["at_ms"] = now
				e["target_pos"] = pos
				e["root_pos"] = pos
				break
		return
	var eid := int(meta.get("event", -1))
	var delay_actual := float(now - int(meta.get("scheduled_ms", now)))
	if eid >= 0 and eid < _chain_events.size():
		var ev: Dictionary = _chain_events[eid]
		ev["cells_broken"] = cells
		ev["actual_delay_ms"] = delay_actual
		ev["state"] = "fired"
		ev["at_ms"] = now
		if String(ev["kind"]) == "fire_barrel" and _chain_first_fire_ms >= 0:
			ev["fire_ms"] = now - _chain_first_fire_ms


func _step_ms(index: int, count: int) -> float:
	if count <= 1:
		return 60.0
	var t := float(index) / float(maxi(1, count - 1))
	return roundf(lerpf(CHAIN_STEP_MIN_MS, CHAIN_STEP_MAX_MS, clampf(t, 0.0, 1.0)))


func _live_too_high() -> bool:
	if _debris == null:
		return false
	return int(_debris.call("live_count")) >= CHAIN_LIVE_CAP


func _fail(root: int, reason: String, target: String, pos: Vector3) -> void:
	_chain_failures.append({"root": root, "reason": reason, "target": target, "pos": pos})


## A thin voxel wall between two props stops the chain. Sample the voxel grid
## at chest height, away from both ends, so the blast's own crater does not
## count as a wall for neighbours right beside it.
func _wall_between(a: Vector3, b: Vector3) -> bool:
	if _world == null:
		return false
	var flat := Vector3(b.x - a.x, 0.0, b.z - a.z)
	var dist := flat.length()
	if dist < 1.2:
		return false
	var steps := int(ceil(dist / 0.25))
	for i in range(2, steps - 1):
		var p := a.lerp(b, float(i) / float(steps))
		p.y = 1.4
		if _world.cell_material_at(p) != 0:
			return true
	return false


func _chain_root_pos(root: int, fallback: Vector3) -> Vector3:
	for e in _chain_events:
		if int(e["root"]) == root and String(e["state"]) != "scheduled" and String(e["state"]) != "fired":
			if (e.get("root_pos", Vector3.ZERO) as Vector3).length_squared() > 0.0001:
				return e["root_pos"]
		if int(e["root"]) == root:
			var rp: Vector3 = e.get("root_pos", Vector3.ZERO)
			if rp.length_squared() > 0.0001:
				return rp
	return fallback


func _schedule_one(root: int, source: String, from_pos: Vector3, target: PropBody, index: int, count: int, kind: String) -> bool:
	if target == null or not is_instance_valid(target) or target.dead:
		return false
	if target.is_chain_fused():
		return false
	var dist := from_pos.distance_to(target.global_position)
	if _wall_between(from_pos, target.global_position):
		_fail(root, "wall_blocked", kind, target.global_position)
		return false
	if _live_too_high():
		_fail(root, "live_cap", kind, target.global_position)
		return false
	if int(_chain_root_events.get(root, 0)) >= CHAIN_MAX_EVENTS:
		_fail(root, "event_cap", kind, target.global_position)
		return false
	var delay_ms := _step_ms(index, count)
	if not target.begin_chain_fuse(delay_ms / 1000.0):
		_fail(root, "fuse_refused", kind, target.global_position)
		return false
	var eid := _chain_events.size()
	var now := Time.get_ticks_msec()
	_chain_events.append({
		"id": eid, "root": root, "kind": "%s_%s" % [source, kind], "source": source, "target": kind,
		"distance": dist, "delay_ms": delay_ms, "actual_delay_ms": -1.0, "cells_broken": 0,
		"step": int(_chain_root_events.get(root, 0)) + 1, "state": "scheduled",
		"scheduled_ms": now, "at_ms": now, "fire_ms": -1,
		"source_pos": from_pos, "target_pos": target.global_position,
		"root_pos": _chain_root_pos(root, from_pos),
	})
	_chain_meta[target.get_instance_id()] = {
		"root": root, "event": eid, "scheduled_ms": now,
		"delay_ms": delay_ms, "distance": dist,
	}
	_chain_root_events[root] = int(_chain_root_events.get(root, 0)) + 1
	return true


func _schedule_chains(prop: PropBody, pos: Vector3, kind_name: String, root: int) -> void:
	var targets: Array[Dictionary] = []
	var cap_radius := 0.0
	if kind_name == "barrel":
		cap_radius = CHAIN_BARREL_RADIUS
		for other in _props:
			if other == prop or not is_instance_valid(other) or other.dead:
				continue
			if other.fuel and other.kind == "barrel":
				var d: float = pos.distance_to(other.global_position)
				if d <= cap_radius and d > 0.05:
					targets.append({"prop": other, "d": d, "kind": "barrel"})
	elif kind_name == "car":
		for other in _props:
			if other == prop or not is_instance_valid(other) or other.dead:
				continue
			var d: float = pos.distance_to(other.global_position)
			if other.kind == "car" and d <= CHAIN_CAR_RADIUS:
				targets.append({"prop": other, "d": d, "kind": "car"})
			elif other.fuel and other.kind == "barrel" and d <= CHAIN_CAR_BARREL_RADIUS:
				targets.append({"prop": other, "d": d, "kind": "barrel"})
	elif kind_name == "tanker":
		for other in _props:
			if other == prop or not is_instance_valid(other) or other.dead:
				continue
			if other.fuel and other.kind == "barrel":
				var d: float = pos.distance_to(other.global_position)
				if d <= CHAIN_BARREL_RADIUS:
					targets.append({"prop": other, "d": d, "kind": "barrel"})
	targets.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["d"]) < float(b["d"]))
	if targets.is_empty():
		return
	var budget := CHAIN_MAX_EVENTS - int(_chain_root_events.get(root, 0))
	if budget <= 0:
		_fail(root, "event_cap", String(targets[0]["kind"]), (targets[0]["prop"] as PropBody).global_position)
		return
	if targets.size() > budget:
		for j in range(budget, targets.size()):
			_fail(root, "event_cap", String(targets[j]["kind"]), (targets[j]["prop"] as PropBody).global_position)
		targets.resize(budget)
	var count := targets.size()
	for i in count:
		_schedule_one(root, kind_name, pos, targets[i]["prop"], i, count, String(targets[i]["kind"]))


## A voxel gas barrel broke. This is the broken pipe source: gas runs to the
## nearest fuel prop barrels with the same ordered step.
func _on_world_barrel_loose(pos: Vector3, _impulse: Vector3) -> void:
	var targets: Array[Dictionary] = []
	for other in _props:
		if not is_instance_valid(other) or other.dead:
			continue
		if other.fuel and other.kind == "barrel" and not other.is_chain_fused():
			var d: float = pos.distance_to(other.global_position)
			if d <= CHAIN_GAS_LINE_RADIUS:
				targets.append({"prop": other, "d": d, "kind": "barrel"})
	if targets.is_empty():
		return
	targets.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["d"]) < float(b["d"]))
	var root := _new_chain_root("pipe_break")
	var count := mini(targets.size(), CHAIN_MAX_EVENTS)
	for i in count:
		_schedule_one(root, "pipe", pos, targets[i]["prop"], i, count, "barrel")


## Fire reached a burning wood cell near a fuel barrel. Called by FireSystem.
func on_wood_fire(cells: Array[Vector3]) -> int:
	if cells.is_empty():
		return 0
	if _chain_first_fire_ms < 0:
		_chain_first_fire_ms = Time.get_ticks_msec()
	var targets: Array[Dictionary] = []
	for other in _props:
		if not is_instance_valid(other) or other.dead:
			continue
		if not (other.fuel and other.kind == "barrel"):
			continue
		if other.is_chain_fused():
			continue
		var best := 1.0e20
		var best_pos := Vector3.ZERO
		for c in cells:
			var d2 := c.distance_squared_to(other.global_position)
			if d2 < best:
				best = d2
				best_pos = c
		if best <= CHAIN_FIRE_RADIUS * CHAIN_FIRE_RADIUS:
			targets.append({"prop": other, "d": sqrt(best), "from": best_pos, "kind": "barrel"})
	if targets.is_empty():
		return 0
	var root := _new_chain_root("fire_wood")
	targets.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["d"]) < float(b["d"]))
	var count := mini(targets.size(), CHAIN_MAX_EVENTS)
	var made := 0
	for i in count:
		if _schedule_one(root, "fire", targets[i]["from"], targets[i]["prop"], i, count, "barrel"):
			made += 1
	return made


func reset_chain_log() -> void:
	_chain_events.clear()
	_chain_failures.clear()
	_chain_meta.clear()
	_chain_roots.clear()
	_chain_root_events.clear()
	_chain_worst_ms = 0.0
	_chain_last_ms = 0.0
	_chain_first_fire_ms = -1


func chain_events() -> Array[Dictionary]:
	return _chain_events


func chain_failures() -> Array[Dictionary]:
	return _chain_failures


func chain_stats() -> Dictionary:
	return {
		"events": _chain_events.size(),
		"failed": _chain_failures.size(),
		"worst_ms": _chain_worst_ms,
		"last_ms": _chain_last_ms,
	}


func _spawn_all() -> void:
	# Three cars on the road.
	_car(Vector3(7.0, 1.0, 5.4), Color(0.35, 0.13, 0.12))
	_car(Vector3(30.0, 1.0, 6.2), Color(0.16, 0.24, 0.34))
	_car(Vector3(44.0, 1.0, 6.6), Color(0.55, 0.52, 0.45))
	# The new streets.
	_car(Vector3(100.0, 1.0, 68.0), Color(0.22, 0.30, 0.26))
	_car(Vector3(3.4, 1.0, 105.0), Color(0.42, 0.30, 0.18))

	# Four street lamps.
	for pos in [
		Vector3(16.0, 2.6, 22.0),
		Vector3(54.0, 2.6, 30.0),
		Vector3(80.0, 2.6, 44.0),
		Vector3(30.0, 2.6, 78.0),
		Vector3(70.0, 2.6, 50.0),
		Vector3(70.0, 2.6, 100.0),
	]:
		_lamp(pos)

	# Two fence runs, four planks each.
	_fence(Vector3(33.0, 0.8, 30.0), 4, true)
	_fence(Vector3(58.0, 0.8, 21.0), 4, false)

	# Crates.
	for pos in [
		Vector3(14.5, 0.55, 47.0),
		Vector3(15.7, 0.55, 47.4),
		Vector3(14.5, 1.55, 47.0),
		Vector3(46.0, 0.55, 21.0),
		Vector3(47.2, 0.55, 21.2),
		Vector3(58.0, 0.55, 13.0),
	]:
		_add("crate", pos, Vector3(0.9, 0.9, 0.9), Color(0.44, 0.31, 0.18), 30.0, false)

	# A cafe table and two chairs.
	_add("table", Vector3(48.0, 0.75, 24.0), Vector3(1.4, 0.12, 0.9), Color(0.30, 0.22, 0.15), 22.0, false)
	_add("chair", Vector3(47.0, 0.45, 23.2), Vector3(0.55, 0.5, 0.55), Color(0.22, 0.17, 0.12), 8.0, false)
	_add("chair", Vector3(49.0, 0.45, 24.8), Vector3(0.55, 0.5, 0.55), Color(0.22, 0.17, 0.12), 8.0, false)

	# Eight gas barrels.
	for pos in [
		Vector3(40.0, 0.55, 12.0),
		Vector3(40.9, 0.55, 12.8),
		Vector3(42.0, 0.55, 12.2),
		Vector3(54.0, 0.55, 13.2),
		Vector3(4.5, 0.55, 54.0),
		Vector3(4.5, 0.55, 56.0),
		Vector3(4.5, 0.55, 58.0),
		Vector3(4.5, 0.55, 60.0),
	]:
		_add("barrel", pos, Vector3(0.7, 1.1, 0.7), Color(0.72, 0.28, 0.08), 18.0, true, true)

	# The fuel tanker in the side street.
	_add("tanker", Vector3(3.4, 1.4, 57.0), Vector3(2.3, 2.6, 6.6), Color(0.62, 0.62, 0.58), 2600.0, true)


func _car(pos: Vector3, color: Color) -> void:
	_add("car", pos, Vector3(4.2, 1.15, 1.9), color, 850.0, false)


func _lamp(pos: Vector3) -> void:
	_add("lamp", pos, Vector3(0.22, 5.0, 0.22), Color(0.20, 0.21, 0.22), 70.0, false)


func _fence(pos: Vector3, planks: int, along_x: bool) -> void:
	for i in planks:
		var offset := Vector3(1.7 * float(i), 0.0, 0.0) if along_x else Vector3(0.0, 0.0, 1.7 * float(i))
		_add("fence", pos + offset, Vector3(1.5, 1.2, 0.14) if along_x else Vector3(0.14, 1.2, 1.5), Color(0.46, 0.36, 0.24), 14.0, false)


## The top of the ground voxels is y = 1.0. Solid props snap their bottom to
## this surface so a prop that wakes up is not half inside the ground (Jolt
## would let it fall through). Table and chair coordinates already include
## their leg height, so they keep the authored offset.
const GROUND_TOP_Y := 1.0
const SOLID_KINDS := ["car", "lamp", "fence", "crate", "barrel", "tanker"]


func _add(kind: String, pos: Vector3, size: Vector3, color: Color, mass_kg: float, is_fuel: bool, round_shape := false) -> void:
	var prop := PropBody.new()
	prop.name = "Prop_%s" % kind
	add_child(prop)
	prop.setup(self, kind, size, color, mass_kg, is_fuel, round_shape)
	var y := pos.y + GROUND_TOP_Y
	if kind in SOLID_KINDS:
		y = GROUND_TOP_Y + size.y * 0.5 + 0.002
	prop.global_position = Vector3(pos.x, y, pos.z)
	prop.store_start()
	_props.append(prop)
