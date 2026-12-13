class_name SonicWave
extends Node3D

## A wave, not a bomb: a thin bright beam from the muzzle with three rings that
## run away along it. Visual only; the damage is done by VoxelWorld.destroy_lines.

const LIFE := 0.5

var _dir := Vector3.FORWARD
var _length := 10.0
var _rings: Array[MeshInstance3D] = []
var _materials: Array[StandardMaterial3D] = []
var _beam_mat: StandardMaterial3D
var _t := 0.0


func setup(_origin: Vector3, dir: Vector3, length: float) -> void:
	_dir = dir.normalized() if dir.length_squared() > 0.0001 else Vector3.FORWARD
	_length = maxf(length, 1.0)

	for i in 3:
		var mat := StandardMaterial3D.new()
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		mat.albedo_color = Color(0.55, 0.85, 1.0, 0.7)
		mat.emission_enabled = true
		mat.emission = Color(0.4, 0.8, 1.0)
		mat.emission_energy_multiplier = 2.5
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED

		var mesh := TorusMesh.new()
		mesh.inner_radius = 0.90
		mesh.outer_radius = 1.0
		mesh.rings = 26
		mesh.ring_segments = 8

		var ring := MeshInstance3D.new()
		ring.mesh = mesh
		ring.material_override = mat
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(ring)
		FXUtil.align_y_to(ring, _dir)
		_rings.append(ring)
		_materials.append(mat)

	# The beam itself: a long thin additive tube that fades as the wave runs out.
	_beam_mat = StandardMaterial3D.new()
	_beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_beam_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_beam_mat.albedo_color = Color(0.50, 0.82, 1.0, 0.32)
	_beam_mat.emission_enabled = true
	_beam_mat.emission = Color(0.45, 0.80, 1.0)
	_beam_mat.emission_energy_multiplier = 2.0
	_beam_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var tube := CylinderMesh.new()
	tube.top_radius = 0.035
	tube.bottom_radius = 0.075
	tube.height = _length
	tube.radial_segments = 6
	tube.rings = 1
	var beam := MeshInstance3D.new()
	beam.mesh = tube
	beam.material_override = _beam_mat
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(beam)
	FXUtil.align_y_to(beam, _dir)
	beam.position = _dir * _length * 0.5


func _process(delta: float) -> void:
	_t += delta
	var k := clampf(_t / LIFE, 0.0, 1.0)
	for i in _rings.size():
		var ring := _rings[i]
		var kk := clampf(k * 1.7 - i * 0.20, 0.0, 1.0)
		var s := lerpf(0.25, 1.5, kk)
		ring.scale = Vector3(s, 1.0, s)
		ring.position = _dir * kk * _length
		_materials[i].albedo_color.a = 0.65 * (1.0 - kk)
		_materials[i].emission_energy_multiplier = 2.5 * (1.0 - kk)
	if _beam_mat != null:
		_beam_mat.albedo_color.a = 0.32 * (1.0 - k)
	if k >= 1.0:
		queue_free()
