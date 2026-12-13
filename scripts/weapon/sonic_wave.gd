class_name SonicWave
extends Node3D

## Three expanding rings of "sound" fired by the sonic gun. Visual only.

const LIFE := 0.55

var _normal := Vector3.UP
var _rings: Array[MeshInstance3D] = []
var _materials: Array[StandardMaterial3D] = []
var _t := 0.0


func setup(normal: Vector3) -> void:
	_normal = normal.normalized() if normal.length_squared() > 0.0001 else Vector3.UP
	if _normal.length_squared() < 0.5:
		_normal = Vector3.UP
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
		mesh.inner_radius = 0.94
		mesh.outer_radius = 1.0
		mesh.rings = 28
		mesh.ring_segments = 8

		var ring := MeshInstance3D.new()
		ring.mesh = mesh
		ring.material_override = mat
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(ring)
		FXUtil.align_y_to(ring, _normal)
		_rings.append(ring)
		_materials.append(mat)


func _process(delta: float) -> void:
	_t += delta
	var k := clampf(_t / LIFE, 0.0, 1.0)
	for i in _rings.size():
		var ring := _rings[i]
		var kk := clampf(k * 1.5 - i * 0.16, 0.0, 1.0)
		var s := lerpf(0.4, 3.4, kk)
		ring.scale = Vector3(s, 1.0, s)
		ring.position = _normal * kk * 1.0
		_materials[i].albedo_color.a = 0.7 * (1.0 - kk)
		_materials[i].emission_energy_multiplier = 2.5 * (1.0 - kk)
	if k >= 1.0:
		queue_free()
