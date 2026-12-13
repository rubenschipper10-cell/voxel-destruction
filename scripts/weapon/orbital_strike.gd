class_name OrbitalStrike
extends Node3D

## Orbital laser: a ring tightens on the marked point for 1.2 s, then a beam
## comes down from the sky and cuts a narrow, deep column. Wood catches fire.

const CHARGE_TIME := 1.2
const RADIUS := 0.75
const UP := 3.0
const DOWN := 9.0

var _ring: MeshInstance3D
var _ring_mat: StandardMaterial3D
var _dot: MeshInstance3D
var _normal := Vector3.UP
var _t := 0.0
var _done := false


func setup(normal: Vector3) -> void:
	add_to_group("reset_clear")
	_normal = normal.normalized() if normal.length_squared() > 0.0001 else Vector3.UP
	if _normal.length_squared() < 0.5:
		_normal = Vector3.UP
	_build_marker()


func _process(delta: float) -> void:
	if _done:
		return
	_t += delta
	var k := clampf(_t / CHARGE_TIME, 0.0, 1.0)
	var s := lerpf(4.5, 1.0, k)
	if _ring != null:
		_ring.scale = Vector3(s, 1.0, s)
		_ring.rotation.y += delta * 1.8
		_ring_mat.emission_energy_multiplier = 2.0 + 5.0 * k + 2.0 * absf(sin(_t * 18.0))
	if _dot != null:
		_dot.scale = Vector3.ONE * lerpf(0.5, 1.4, k)
	if k >= 1.0:
		_done = true
		_strike()


func _build_marker() -> void:
	_ring_mat = StandardMaterial3D.new()
	_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_ring_mat.albedo_color = Color(0.45, 0.85, 1.0, 0.9)
	_ring_mat.emission_enabled = true
	_ring_mat.emission = Color(0.35, 0.8, 1.0)
	_ring_mat.emission_energy_multiplier = 3.0
	_ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var mesh := TorusMesh.new()
	mesh.inner_radius = 0.93
	mesh.outer_radius = 1.0
	mesh.rings = 32
	mesh.ring_segments = 6

	_ring = MeshInstance3D.new()
	_ring.mesh = mesh
	_ring.material_override = _ring_mat
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ring)
	FXUtil.align_y_to(_ring, _normal)
	_ring.position = _normal * 0.04

	var dot_mesh := SphereMesh.new()
	dot_mesh.radius = 0.09
	dot_mesh.height = 0.18
	_dot = MeshInstance3D.new()
	_dot.mesh = dot_mesh
	_dot.material_override = _ring_mat
	_dot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_dot)
	_dot.position = _normal * 0.08


func _strike() -> void:
	var world := get_tree().get_first_node_in_group("voxel_world") as VoxelWorld
	var debris := get_tree().get_first_node_in_group("debris_manager")
	var scene := get_tree().current_scene
	var result: Dictionary = {}
	if world != null:
		result = world.destroy_cylinder(global_position, RADIUS, UP, DOWN)


	var wood_points: Array[Vector3] = []
	if not result.is_empty():
		var positions: Array[Vector3] = result["positions"]
		var materials: PackedByteArray = result["materials"]
		for i in materials.size():
			if materials[i] == VoxelMaterials.WOOD:
				wood_points.append(positions[i])
				if wood_points.size() >= 4:
					break
		if debris != null and int(result["count"]) > 0:
			debris.spawn_rubble(positions, materials, global_position + Vector3.DOWN)
			debris.shockwave(global_position, 9.0, 12.0)

	_beam_fx()
	_rim_fx()
	BlastFX.spawn_hotspot(self, Vector3.UP * 0.3, 1.1, 3.5)
	Sfx.play("laser", global_position, 4.0)
	if not result.is_empty():
		Sfx.for_materials(result["materials"], global_position)
	var props := get_tree().get_first_node_in_group("props")
	if props != null:
		props.call("damage", global_position, 3.0, 0.9)
	if scene != null:
		BlastFX.spawn_smoke(scene, global_position + _normal * 0.3, 1.4)
		FXUtil.sparks(scene, global_position, _normal, 14)
	var fire := get_tree().get_first_node_in_group("fire_system")
	if fire != null and not wood_points.is_empty():
		fire.call("ignite_cells", wood_points)

	var player := get_tree().get_first_node_in_group("player")
	if player != null and player.has_method("add_trauma"):
		player.add_trauma(0.8)

	if _ring != null:
		_ring.visible = false
	if _dot != null:
		_dot.visible = false
	get_tree().create_timer(3.2).timeout.connect(queue_free)


func _beam_fx() -> void:
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_color = Color(0.9, 0.97, 1.0, 0.95)
	mat.emission_enabled = true
	mat.emission = Color(0.55, 0.85, 1.0)
	mat.emission_energy_multiplier = 12.0
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var core := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.20
	mesh.bottom_radius = 0.34
	mesh.height = 60.0
	core.mesh = mesh
	core.material_override = mat
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(core)
	core.position = Vector3(0.0, 30.0, 0.0)

	var shell_mat := mat.duplicate() as StandardMaterial3D
	shell_mat.albedo_color = Color(0.5, 0.8, 1.0, 0.18)
	shell_mat.emission_energy_multiplier = 4.0
	var shell := MeshInstance3D.new()
	var shell_mesh := CylinderMesh.new()
	shell_mesh.top_radius = 0.5
	shell_mesh.bottom_radius = 0.9
	shell_mesh.height = 60.0
	shell.mesh = shell_mesh
	shell.material_override = shell_mat
	shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(shell)
	shell.position = Vector3(0.0, 30.0, 0.0)

	var light := OmniLight3D.new()
	light.light_color = Color(0.72, 0.9, 1.0)
	light.light_energy = 22.0
	light.omni_range = 20.0
	light.shadow_enabled = false
	add_child(light)
	light.position = Vector3(0.0, 1.2, 0.0)

	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(mat, "emission_energy_multiplier", 0.0, 0.5)
	tween.tween_property(shell_mat, "emission_energy_multiplier", 0.0, 0.5)
	tween.tween_property(light, "light_energy", 0.0, 0.55)
	tween.chain().tween_callback(core.queue_free)
	tween.chain().tween_callback(shell.queue_free)
	tween.chain().tween_callback(light.queue_free)


func _rim_fx() -> void:
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_color = Color(1.0, 0.55, 0.18, 0.95)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.42, 0.08)
	mat.emission_energy_multiplier = 6.0
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var mesh := TorusMesh.new()
	mesh.inner_radius = 0.62
	mesh.outer_radius = 1.0
	mesh.rings = 32
	mesh.ring_segments = 6

	var rim := MeshInstance3D.new()
	rim.mesh = mesh
	rim.material_override = mat
	rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(rim)
	FXUtil.align_y_to(rim, _normal)
	rim.position = _normal * 0.10

	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(mat, "emission_energy_multiplier", 0.0, 2.5)
	tween.tween_property(mat, "albedo_color:a", 0.0, 2.5)
	tween.chain().tween_callback(rim.queue_free)
