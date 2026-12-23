class_name AmbientFX
extends Node3D

## Light dust motes drifting in the daylight air around the player. One
## persistent emitter follows the camera; it is not transient and stays for the
## whole map. Amount and mote size follow the graphics preset. Run by the game
## root; checked by tools/vfx_test.gd.

const AMOUNTS := [10, 18, 26, 34]
const SIZES := [0.020, 0.026, 0.030, 0.034]
const WIND := Vector3(0.85, 0.0, 0.32)

var _motes: GPUParticles3D
var _quad: QuadMesh
var _applied_q := -1


func _ready() -> void:
	name = "AmbientFX"
	add_to_group("ambient_fx")
	_motes = GPUParticles3D.new()
	_motes.name = "DustMotes"
	_motes.set_meta("fx_kind", "DustMotes")
	_motes.local_coords = false
	_motes.one_shot = false
	_motes.emitting = false
	_motes.fixed_fps = 20
	_motes.lifetime = 7.0
	_motes.preprocess = 4.0
	_motes.randomness = 0.7
	_motes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_motes.visibility_aabb = AABB(Vector3(-16.0, -8.0, -16.0), Vector3(32.0, 16.0, 32.0))

	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = Vector3(10.0, 4.0, 10.0)
	process.direction = Vector3(0.35, 1.0, 0.15)
	process.spread = 95.0
	process.initial_velocity_min = 0.05
	process.initial_velocity_max = 0.24
	process.gravity = Vector3(WIND.x * 0.045, 0.012, WIND.z * 0.045)
	process.damping_min = 0.02
	process.damping_max = 0.10
	process.scale_min = 0.55
	process.scale_max = 1.25
	process.turbulence_enabled = true
	process.turbulence_noise_strength = 0.32
	process.turbulence_noise_scale = 2.4
	process.turbulence_noise_speed = Vector3.ONE * 0.12
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.18, 0.5, 0.82, 1.0])
	ramp.colors = PackedColorArray([
		Color(1.0, 0.96, 0.86, 0.0),
		Color(1.0, 0.95, 0.84, 0.40),
		Color(1.0, 0.93, 0.80, 0.46),
		Color(0.95, 0.88, 0.76, 0.28),
		Color(0.90, 0.84, 0.74, 0.0),
	])
	var ramp_texture := GradientTexture1D.new()
	ramp_texture.gradient = ramp
	process.color_ramp = ramp_texture

	_quad = QuadMesh.new()
	_quad.material = _mote_material()
	_motes.process_material = process
	_motes.draw_pass_1 = _quad
	add_child(_motes)
	_apply_quality()
	_follow()
	_motes.emitting = true


func _process(_delta: float) -> void:
	if BlastFX.quality != _applied_q:
		_apply_quality()
	_follow()


func _apply_quality() -> void:
	_applied_q = clampi(BlastFX.quality, 0, 3)
	_motes.amount = int(AMOUNTS[_applied_q])
	var s: float = float(SIZES[_applied_q])
	_quad.size = Vector2(s, s)


func _follow() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		global_position = cam.global_position - cam.global_basis.z * 4.5
		return
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player != null:
		global_position = player.global_position + Vector3.UP * 1.6


## RESET MAP: keep the same emitter, restart the drift and snap to the player.
func reset_fx() -> void:
	_apply_quality()
	_motes.restart()
	_motes.emitting = true
	_follow()


func mote_amount() -> int:
	return _motes.amount


func _mote_material() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.billboard_keep_scale = true
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = BlastFX.soft_dot()
	mat.albedo_color = Color(1.0, 1.0, 1.0, 1.0)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_receive_shadows = true
	return mat
