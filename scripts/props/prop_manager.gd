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


func _ready() -> void:
	add_to_group("props")
	_world = get_tree().get_first_node_in_group("voxel_world") as VoxelWorld
	_debris = get_tree().get_first_node_in_group("debris_manager")
	_fire = get_tree().get_first_node_in_group("fire_system")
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


## Blast damage: every prop within the radius takes a hit scaled by distance.
func damage(pos: Vector3, radius: float, power: float) -> void:
	for prop in _props.duplicate():
		if not is_instance_valid(prop) or prop.dead:
			continue
		var dist: float = prop.global_position.distance_to(pos)
		if dist > radius:
			continue
		var falloff := clampf(1.0 - dist / maxf(radius, 0.1), 0.0, 1.0)
		prop.take_hit(pos, (0.35 + falloff) * power)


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


func prop_moved(_prop: Node) -> void:
	_moved += 1


func explode_prop(prop: PropBody) -> void:
	if not is_instance_valid(prop):
		return
	var pos := prop.global_position
	var radius := 2.4
	if prop.kind == "tanker":
		radius = 3.8
	elif prop.kind == "car":
		radius = 2.0
	if prop.fuel:
		_fuel_destroyed += 1
	# The prop is hidden, not freed, so RESET MAP can bring it back.
	prop.kill_for_map()

	if _world != null:
		var result := _world.destroy_sphere(pos, radius)
		if _debris != null and int(result["count"]) > 0:
			_debris.call("spawn_rubble", result["positions"], result["materials"], pos, clampf(radius / 2.0, 1.0, 2.6))
	if _debris != null:
		_debris.call("shockwave", pos, radius * 3.0, 12.0)
	if _fire != null:
		_fire.call("ignite", pos, radius)
	BlastFX.spawn(get_tree().current_scene, pos, "tanker" if prop.kind == "tanker" else "c4")
	Sfx.play("c4" if prop.kind == "tanker" else "rocket", pos, 3.0, 0.9 if prop.kind == "tanker" else 1.1)
	# A barrel or tanker sets off what stands next to it too, so a row of
	# barrels goes up as a chain instead of one lonely hole.
	damage(pos, radius * 2.0, 1.4)


## Puts every prop back where it started, standing still and not burning.
func reset_all() -> void:
	for prop in _props:
		if is_instance_valid(prop):
			prop.reset_for_map()
	_fuel_destroyed = 0
	_moved = 0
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


func _add(kind: String, pos: Vector3, size: Vector3, color: Color, mass_kg: float, is_fuel: bool, round_shape := false) -> void:
	var prop := PropBody.new()
	prop.name = "Prop_%s" % kind
	add_child(prop)
	prop.setup(self, kind, size, color, mass_kg, is_fuel, round_shape)
	prop.global_position = pos
	prop.store_start()
	_props.append(prop)
