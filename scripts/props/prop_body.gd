class_name PropBody
extends RigidBody3D

## One thing in the street that can be hit: a car, a lamp, a fence plank, a
## crate, a table, a chair, a fuel barrel or the tanker. It starts frozen, so
## it stands still like scenery, and comes loose when a weapon hits it.

var kind := "crate"
var fuel := false
var dead := false
var burning := false

var _start_color := Color.WHITE

var _manager: Node
var _mesh: MeshInstance3D
var _material: StandardMaterial3D
var _light: OmniLight3D
var _burn_t := 0.0
var _fuse := 1.6
var _fx_t := 0.0
var _start_origin := Vector3.ZERO
var _start_basis := Basis.IDENTITY
var _start_light := 0.0


func setup(manager: Node, kind_name: String, size: Vector3, color: Color, mass_kg: float, is_fuel: bool, round_shape := false) -> void:
	kind = kind_name
	fuel = is_fuel
	_manager = manager
	mass = mass_kg
	collision_layer = 1
	collision_mask = 1 | 4
	can_sleep = true
	freeze = true
	linear_damp = 0.15
	angular_damp = 0.9

	_mesh = MeshInstance3D.new()
	_mesh.name = "PropMesh"
	if round_shape:
		var cylinder := CylinderMesh.new()
		cylinder.top_radius = size.x * 0.5
		cylinder.bottom_radius = size.x * 0.5
		cylinder.height = size.y
		_mesh.mesh = cylinder
	else:
		var box := BoxMesh.new()
		box.size = size
		_mesh.mesh = box
	_material = StandardMaterial3D.new()
	_material.albedo_color = color
	_material.roughness = 0.55
	_material.metallic = 0.15 if kind in ["car", "tanker", "lamp", "barrel"] else 0.0
	_start_color = color
	_mesh.material_override = _material
	add_child(_mesh)

	var collider := CollisionShape3D.new()
	collider.name = "PropCollider"
	if round_shape:
		var shape := CylinderShape3D.new()
		shape.radius = size.x * 0.5
		shape.height = size.y
		collider.shape = shape
	else:
		var box_shape := BoxShape3D.new()
		box_shape.size = size
		collider.shape = box_shape
	add_child(collider)

	if kind == "car":
		_add_cabin(size)
	elif kind == "lamp":
		_add_lamp_head(size)
	elif kind == "tanker":
		_add_tanker_drum(size)

	if _light != null:
		_start_light = _light.light_energy
	add_to_group("prop")


## Called once the prop is in its street position.
func store_start() -> void:
	_start_origin = global_position
	_start_basis = global_basis


## Blown up: gone from the street but kept for RESET MAP.
func kill_for_map() -> void:
	dead = true
	visible = false
	freeze = true
	sleeping = true
	var collider := get_node_or_null("PropCollider") as CollisionShape3D
	if collider != null:
		collider.set_deferred("disabled", true)


## Back to the start of the game (RESET MAP).
func reset_for_map() -> void:
	dead = false
	burning = false
	_burn_t = 0.0
	_fx_t = 0.0
	visible = true
	freeze = true
	sleeping = true
	global_position = _start_origin
	global_basis = _start_basis
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	if _mesh != null:
		_mesh.scale = Vector3.ONE
	if _material != null:
		_material.albedo_color = _start_color
	if _light != null:
		_light.light_energy = _start_light
		_light.visible = _start_light > 0.0
	var collider := get_node_or_null("PropCollider") as CollisionShape3D
	if collider != null:
		collider.set_deferred("disabled", false)


## A hit from a weapon. point is where it came from, strength 0..1.5.
func take_hit(point: Vector3, strength: float) -> void:
	if dead or strength < 0.12:
		return
	match kind:
		"barrel", "tanker":
			_light_fuse()
			Sfx.play("wood" if kind == "barrel" else "rocket", global_position, -2.0, 1.4)
		"car":
			_dent(point, strength)
			if strength > 0.45:
				catch_fire()
			else:
				_push(point, strength)
			Sfx.play("glass", global_position, -2.0, 1.3)
		"lamp":
			_topple(point)
		_:
			_push(point, strength)


## The hammer reaches a prop body directly.
func prop_hit(point: Vector3, _direction: Vector3, strength: float) -> void:
	take_hit(point, strength)


func catch_fire() -> void:
	if dead or burning:
		return
	burning = true
	_burn_t = 0.0
	_fuse = 3.0
	if _light == null:
		_light = OmniLight3D.new()
		_light.light_color = Color(1.0, 0.55, 0.18)
		_light.light_energy = 2.0
		_light.omni_range = 7.0
		_light.shadow_enabled = false
		_light.position = Vector3(0.0, 0.6, 0.0)
		add_child(_light)


func is_moving() -> bool:
	return not freeze


func _push(point: Vector3, strength: float) -> void:
	freeze = false
	sleeping = false
	var dir := (global_position - point)
	dir.y = absf(dir.y) * 0.5
	if dir.length_squared() < 0.01:
		dir = Vector3.UP
	dir = dir.normalized()
	apply_central_impulse((dir + Vector3.UP * 0.35) * mass * 4.5 * strength)
	apply_torque_impulse(Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * mass * strength)
	if _manager != null:
		_manager.call("prop_moved", self)


func _topple(point: Vector3) -> void:
	freeze = false
	sleeping = false
	var dir := global_position - point
	dir.y = 0.0
	if dir.length_squared() < 0.01:
		dir = Vector3.RIGHT
	dir = dir.normalized()
	apply_impulse(dir * mass * 1.2, Vector3(0.0, 2.2, 0.0))
	apply_torque_impulse(Vector3(dir.z, 0.0, -dir.x) * mass * 0.8)
	if _light != null:
		_light.light_energy = 0.35
	if _manager != null:
		_manager.call("prop_moved", self)
	Sfx.play("wood", global_position, -2.0, 0.7)


func _dent(point: Vector3, strength: float) -> void:
	if _mesh == null:
		return
	var squeeze := clampf(0.05 + strength * 0.08, 0.05, 0.18)
	_mesh.scale = Vector3(1.0 - squeeze, 1.0 - squeeze * 0.6, 1.0 - squeeze * 0.4)
	if _material != null:
		_material.albedo_color = _material.albedo_color.darkened(0.18)
	_push(point, strength * 0.8)


func _light_fuse() -> void:
	if burning:
		return
	burning = true
	_burn_t = 0.0
	_fuse = 1.6
	Sfx.play("fire", global_position, -4.0, 1.2)


func _process(delta: float) -> void:
	if dead or not burning:
		return
	_burn_t += delta
	_fx_t -= delta
	if _fx_t <= 0.0:
		_fx_t = 1.0
		var scene := get_tree().current_scene
		if scene != null:
			FireFX.spawn(scene, global_position + Vector3.UP * 0.8, 0.9, 2.0)
			Sfx.play("fire", global_position, -6.0)
	if _burn_t >= _fuse:
		dead = true
		if _manager != null:
			_manager.call("explode_prop", self)


func _add_cabin(size: Vector3) -> void:
	var cabin := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(size.x * 0.45, size.y * 0.75, size.z * 0.85)
	cabin.mesh = box
	cabin.material_override = _material
	cabin.position = Vector3(-0.1, size.y * 0.85, 0.0)
	add_child(cabin)


func _add_lamp_head(size: Vector3) -> void:
	var head := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.55, 0.22, 0.35)
	head.mesh = box
	var head_mat := StandardMaterial3D.new()
	head_mat.albedo_color = Color(0.85, 0.83, 0.72)
	head_mat.emission_enabled = true
	head_mat.emission = Color(1.0, 0.82, 0.55)
	head_mat.emission_energy_multiplier = 2.0
	head.material_override = head_mat
	head.position = Vector3(0.22, size.y * 0.5 - 0.1, 0.0)
	add_child(head)
	_light = OmniLight3D.new()
	_light.light_color = Color(1.0, 0.80, 0.55)
	_light.light_energy = 3.0
	_light.omni_range = 11.0
	_light.shadow_enabled = false
	_light.position = Vector3(0.22, size.y * 0.5 + 0.1, 0.0)
	add_child(_light)


func _add_tanker_drum(size: Vector3) -> void:
	var drum := MeshInstance3D.new()
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = size.z * 0.34
	cylinder.bottom_radius = size.z * 0.34
	cylinder.height = size.z
	drum.mesh = cylinder
	drum.rotation = Vector3(PI * 0.5, 0.0, 0.0)
	drum.position = Vector3(0.0, size.y * 0.45, 0.0)
	var drum_mat := StandardMaterial3D.new()
	drum_mat.albedo_color = Color(0.72, 0.73, 0.70)
	drum_mat.metallic = 0.75
	drum_mat.roughness = 0.30
	drum.material_override = drum_mat
	add_child(drum)
