class_name Singularity
extends Node3D

## Gravity well. A slow violet orb sticks to a surface, then pulls for 1.5 s:
## real debris bodies and props are dragged inward, the structure around it is
## carved away in steps and cracks run out, so a wall peels toward the point.
## The new rubble is spawned at rest and immediately dragged in; it is never
## thrown outward like a blast. It ends in a quiet inward crump and a short
## pressure pulse, with no fire. This weapon is dark and heavy on purpose.

const SPEED := 18.0
const RANGE := 25.0
const ARM_TIME := 0.35
const PULL_TIME := 1.5
const PULL_RADIUS := 12.0
const PULL_STRENGTH := 1.5
const PULL_TICK := 0.08
const CARVE_RADII := [1.0, 1.5, 2.0, 2.4, 2.8]
const CARVE_STEP := 0.28
const CRUSH_RADIUS := 3.2
const PULSE_RADIUS := 4.3

var velocity := Vector3.ZERO
var _flying := true
var _travelled := 0.0
var _pull_elapsed := 0.0
var _pull_clock := 0.0
var _carve_i := 0
var _done := false
var _t := 0.0

var _core_mat: StandardMaterial3D
var _ring: MeshInstance3D
var _ring2: MeshInstance3D
var _light: OmniLight3D
var _world: VoxelWorld
var _debris: Node
var _props: Node
var _player: Node


func _ready() -> void:
	add_to_group("reset_clear")
	add_to_group("singularity")
	_build()
	_world = get_tree().get_first_node_in_group("voxel_world") as VoxelWorld
	_debris = get_tree().get_first_node_in_group("debris_manager")
	_props = get_tree().get_first_node_in_group("props")
	_player = get_tree().get_first_node_in_group("player")


func _process(delta: float) -> void:
	if _done:
		return
	_t += delta
	if _flying:
		_fly(delta)
		return

	_pull_elapsed += delta
	if _core_mat != null:
		_core_mat.emission_energy_multiplier = 3.5 + 0.8 * sin(_t * 9.0)
	if _ring != null:
		var k := clampf(_pull_elapsed / PULL_TIME, 0.0, 1.0)
		_ring.scale = Vector3.ONE * lerpf(1.7, 0.35, k)
		_ring2.scale = Vector3.ONE * lerpf(2.2, 0.45, k)
	_pull_clock -= delta
	if _pull_clock <= 0.0:
		_pull_clock = PULL_TICK
		_pull()
	if _carve_i < CARVE_RADII.size() and _pull_elapsed >= CARVE_STEP * float(_carve_i):
		_carve()
	if _pull_elapsed >= PULL_TIME:
		_collapse()


func _fly(delta: float) -> void:
	var from := global_position
	var to := from + velocity * delta
	var query := PhysicsRayQueryParameters3D.create(from, to, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	_travelled += velocity.length() * delta
	rotate_y(delta * 4.0)
	if not hit.is_empty():
		global_position = hit["position"] + hit["normal"] * 0.25
		_start_pull()
		return
	if _travelled >= RANGE:
		# No surface in range: it stops in the air and still pulls.
		_start_pull()
		return
	global_position = to


func _start_pull() -> void:
	_flying = false
	velocity = Vector3.ZERO
	_pull_elapsed = 0.0
	_pull_clock = 0.0
	Sfx.play("singularity", global_position, 4.0, 1.0)
	_shake(0.18, 12.0)


func _pull() -> void:
	var centre := global_position
	if _debris != null and is_instance_valid(_debris):
		_debris.call("pull", centre, PULL_RADIUS, PULL_STRENGTH)
	if _props != null and is_instance_valid(_props):
		_props.call("pull", centre, PULL_RADIUS, PULL_STRENGTH)
	if _world != null and is_instance_valid(_world):
		# A real load on the support map, not only on loose bodies. Metal
		# takes much more of it, so a heavy frame is pulled out of true.
		_world.call("add_pull_strain", centre, 7.0, 0.45)
	_shake(0.05, 10.0)


func _carve() -> void:
	if _world == null or not is_instance_valid(_world):
		_carve_i += 1
		return
	var radius: float = CARVE_RADII[mini(_carve_i, CARVE_RADII.size() - 1)]
	var result := _world.destroy_sphere(global_position, radius)
	if _debris != null and int(result["count"]) > 0:
		# No outward impulse: the well must pull, not blow. The new pieces
		# start at rest and the next pull tick drags them toward the centre.
		_debris.call("spawn_rubble_fast", result["positions"], result["materials"], global_position, 0.0)
	if _carve_i == 1:
		# Cracks run out while the material is sucked away.
		var dirs: Array[Vector3] = []
		for i in 8:
			var a := TAU * float(i) / 8.0
			dirs.append(Vector3(cos(a), 0.28 * sin(float(i) * 1.7), sin(a)).normalized())
		var cracks := _world.destroy_lines(global_position, dirs, 6.0, 0.10, 0.0, 90)
		if _debris != null and int(cracks["count"]) > 0:
			_debris.call("spawn_rubble_fast", cracks["positions"], cracks["materials"], global_position, 0.0)
	_carve_i += 1
	_shake(0.16, 13.0)


func _collapse() -> void:
	if _done:
		return
	_done = true
	if _debris != null:
		_debris.call("pull", global_position, 9.0, 3.5)
		_debris.call("shockwave", global_position, 5.0, 4.0)
	if _world != null:
		var crush := _world.destroy_sphere(global_position, CRUSH_RADIUS)
		if int(crush["count"]) > 0 and _debris != null:
			_debris.call("spawn_rubble_fast", crush["positions"], crush["materials"], global_position, 0.0)
		var pulse := _world.destroy_shell(global_position, CRUSH_RADIUS, PULSE_RADIUS, 260, true)
		if int(pulse["count"]) > 0 and _debris != null:
			_debris.call("spawn_rubble_fast", pulse["positions"], pulse["materials"], global_position, 0.8)
		# Now let the load bring down the strained frame. Thin full-width
		# slices run one per frame, with the normal quiet collapse effects.
		var collapse := get_tree().get_first_node_in_group("collapse_manager")
		if collapse != null and collapse.has_method("collapse_staged"):
			var site := AABB(
				global_position - Vector3(6.0, 1.2, 6.0),
				Vector3(12.0, 12.0, 12.0)
			)
			collapse.call("collapse_staged", site, 6)
	var scene := get_tree().current_scene
	if scene != null:
		BlastFX.spawn_smoke(scene, global_position, 1.2)
		BlastFX.spawn_smoke(scene, global_position + Vector3.UP * 0.6, 0.8)
	_flash()
	Sfx.play("singularity_crump", global_position, 6.0, 0.9)
	_shake(0.55, 16.0)
	get_tree().create_timer(1.1).timeout.connect(queue_free)


func state_text() -> String:
	if _flying:
		return "Orb in flight (%.0f m)" % _travelled
	if _pull_elapsed >= PULL_TIME:
		return "Crush"
	return "Pulling %.1f s" % maxf(0.0, PULL_TIME - _pull_elapsed)


func _shake(amount: float, radius: float) -> void:
	if _player != null and is_instance_valid(_player) and _player.has_method("add_shake_at"):
		_player.call("add_shake_at", global_position, amount, radius)


func _build() -> void:
	_core_mat = StandardMaterial3D.new()
	_core_mat.albedo_color = Color(0.08, 0.03, 0.12)
	_core_mat.emission_enabled = true
	_core_mat.emission = Color(0.55, 0.18, 1.0)
	_core_mat.emission_energy_multiplier = 3.5
	_core_mat.roughness = 0.25
	_core_mat.metallic = 0.4

	var core := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.24
	sphere.height = 0.48
	sphere.radial_segments = 16
	sphere.rings = 8
	core.mesh = sphere
	core.material_override = _core_mat
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(core)

	var shell := StandardMaterial3D.new()
	shell.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shell.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shell.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	shell.albedo_color = Color(0.45, 0.18, 0.95, 0.22)
	shell.cull_mode = BaseMaterial3D.CULL_DISABLED
	var halo := MeshInstance3D.new()
	var halo_mesh := SphereMesh.new()
	halo_mesh.radius = 0.42
	halo_mesh.height = 0.84
	halo_mesh.radial_segments = 12
	halo_mesh.rings = 6
	halo.mesh = halo_mesh
	halo.material_override = shell
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(halo)

	_ring = _make_ring(0.55)
	_ring2 = _make_ring(0.85)
	_ring2.rotation = Vector3(PI * 0.5, 0.0, 0.0)

	_light = OmniLight3D.new()
	_light.light_color = Color(0.55, 0.25, 1.0)
	_light.light_energy = 2.2
	_light.omni_range = 6.0
	_light.shadow_enabled = false
	add_child(_light)


func _make_ring(radius: float) -> MeshInstance3D:
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_color = Color(0.50, 0.22, 1.0, 0.65)
	mat.emission_enabled = true
	mat.emission = Color(0.45, 0.15, 1.0)
	mat.emission_energy_multiplier = 2.5
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var mesh := TorusMesh.new()
	mesh.inner_radius = radius * 0.93
	mesh.outer_radius = radius
	mesh.rings = 30
	mesh.ring_segments = 6
	var ring := MeshInstance3D.new()
	ring.mesh = mesh
	ring.material_override = mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ring)
	return ring


func _flash() -> void:
	var flash := OmniLight3D.new()
	flash.light_color = Color(0.62, 0.35, 1.0)
	flash.light_energy = 9.0
	flash.omni_range = 12.0
	flash.shadow_enabled = false
	var scene := get_tree().current_scene
	if scene == null:
		return
	scene.add_child(flash)
	flash.global_position = global_position
	var tween := flash.create_tween()
	tween.tween_property(flash, "light_energy", 0.0, 0.18)
	tween.tween_callback(flash.queue_free)
