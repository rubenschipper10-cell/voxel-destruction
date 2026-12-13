class_name C4Charge
extends Node3D

## One sticky C4 charge: a small block, a blinking red light and a wire.
## The charge sticks to the surface behind it. When that surface is destroyed
## it falls, lands on the first surface below and sticks again.

const BLINK_SPEED := 7.0
const GRAVITY := 20.0

var _lens: MeshInstance3D
var _lens_mat: StandardMaterial3D
var _light: OmniLight3D
var _world: VoxelWorld
var _normal := Vector3.UP
var _t := 0.0
var _check := 0.0
var _falling := false
var _velocity := Vector3.ZERO


func setup(normal: Vector3) -> void:
	add_to_group("reset_clear")
	_normal = normal.normalized() if normal.length_squared() > 0.0001 else Vector3.UP
	if _normal.length_squared() < 0.5:
		_normal = Vector3.UP
	_build()
	FXUtil.align_y_to(self, _normal)
	position += _normal * 0.03


## The surface the charge is stuck to. Used for the flat, wide panel cut.
func surface_normal() -> Vector3:
	return _normal


func _process(delta: float) -> void:
	_t += delta
	var pulse := 0.22 + 0.78 * maxf(0.0, sin(_t * BLINK_SPEED))
	if _lens_mat != null:
		_lens_mat.emission_energy_multiplier = 0.3 + 6.0 * pulse
	if _light != null:
		_light.light_energy = 0.2 + 1.8 * pulse
	_fall(delta)


func _fall(delta: float) -> void:
	if _world == null:
		_world = get_tree().get_first_node_in_group("voxel_world") as VoxelWorld
		if _world == null:
			return

	if not _falling:
		_check -= delta
		if _check > 0.0:
			return
		_check = 0.1
		if not _world.is_solid_at(global_position - _normal * 0.22):
			_falling = true
			_velocity = Vector3.ZERO
		return

	_velocity.y -= GRAVITY * delta
	var from := global_position
	var to := from + _velocity * delta
	var query := PhysicsRayQueryParameters3D.create(from, to + Vector3.DOWN * 0.06, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		global_position = to
		return

	var point: Vector3 = hit["position"]
	var normal: Vector3 = hit["normal"]
	global_position = point + normal * 0.03
	_normal = normal
	FXUtil.align_y_to(self, _normal)
	_velocity = Vector3.ZERO
	_falling = false
	_check = 0.1


func _build() -> void:
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color(0.12, 0.12, 0.13)
	metal.metallic = 0.55
	metal.roughness = 0.55

	_lens_mat = StandardMaterial3D.new()
	_lens_mat.albedo_color = Color(0.9, 0.1, 0.08)
	_lens_mat.emission_enabled = true
	_lens_mat.emission = Color(1.0, 0.1, 0.06)
	_lens_mat.emission_energy_multiplier = 3.0

	var wire_mat := StandardMaterial3D.new()
	wire_mat.albedo_color = Color(0.55, 0.08, 0.06)
	wire_mat.roughness = 0.6

	_box(Vector3(0.26, 0.10, 0.20), Vector3(0.0, 0.05, 0.0), metal)
	_box(Vector3(0.28, 0.02, 0.21), Vector3(0.0, 0.08, 0.0), metal)

	var lens := SphereMesh.new()
	lens.radius = 0.035
	lens.height = 0.07
	_lens = MeshInstance3D.new()
	_lens.mesh = lens
	_lens.material_override = _lens_mat
	_lens.position = Vector3(0.03, 0.11, 0.05)
	_lens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_lens)

	var wire := CylinderMesh.new()
	wire.top_radius = 0.012
	wire.bottom_radius = 0.012
	wire.height = 0.30
	var wire_instance := MeshInstance3D.new()
	wire_instance.mesh = wire
	wire_instance.material_override = wire_mat
	wire_instance.rotation_degrees = Vector3(0.0, 0.0, 90.0)
	wire_instance.position = Vector3(0.26, 0.03, 0.02)
	wire_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(wire_instance)

	var plug := BoxMesh.new()
	plug.size = Vector3(0.05, 0.035, 0.035)
	var plug_instance := MeshInstance3D.new()
	plug_instance.mesh = plug
	plug_instance.material_override = metal
	plug_instance.position = Vector3(0.42, 0.03, 0.02)
	plug_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(plug_instance)

	_light = OmniLight3D.new()
	_light.light_color = Color(1.0, 0.12, 0.08)
	_light.light_energy = 1.2
	_light.omni_range = 1.4
	_light.shadow_enabled = false
	add_child(_light)
	_light.position = Vector3(0.03, 0.16, 0.05)


func _box(size: Vector3, pos: Vector3, mat: Material) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = mat
	instance.position = pos
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(instance)
