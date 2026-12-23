class_name Grenade
extends RigidBody3D

## Thrown grenade: a real rigid body, so it bounces off walls, rolls on the
## road and settles in a corner. It blows after 3 s, or early on a hard hit.
## One small mesh and one blinking material, no light, so it is cheap.

const FUSE := 1.8
const ARM_TIME := 0.12
const BLAST_RADIUS := 2.1
const HARD_HIT_DROP := 4.5
const HARD_HIT_SPEED := 8.5

var _fuse := FUSE
var _armed := false
var _dead := false
var _last_speed := 0.0
var _lens_mat: StandardMaterial3D
var _t := 0.0


func _ready() -> void:
	add_to_group("reset_clear")
	collision_layer = 4
	collision_mask = 1 | 4
	mass = 1.2
	continuous_cd = true
	can_sleep = false
	linear_damp = 0.05
	angular_damp = 0.35
	var phys := PhysicsMaterial.new()
	phys.friction = 0.7
	phys.bounce = 0.45
	physics_material_override = phys

	var collider := CollisionShape3D.new()
	var shape := SphereShape3D.new()
	shape.radius = 0.11
	collider.shape = shape
	add_child(collider)

	var mesh := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.085
	sphere.height = 0.17
	sphere.radial_segments = 10
	sphere.rings = 6
	mesh.mesh = sphere
	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color(0.20, 0.26, 0.16)
	body_mat.metallic = 0.35
	body_mat.roughness = 0.55
	mesh.material_override = body_mat
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mesh)

	_lens_mat = StandardMaterial3D.new()
	_lens_mat.albedo_color = Color(0.85, 0.14, 0.10)
	_lens_mat.emission_enabled = true
	_lens_mat.emission = Color(1.0, 0.16, 0.08)
	_lens_mat.emission_energy_multiplier = 2.0
	var lens := MeshInstance3D.new()
	var lens_mesh := SphereMesh.new()
	lens_mesh.radius = 0.028
	lens_mesh.height = 0.056
	lens.mesh = lens_mesh
	lens.material_override = _lens_mat
	lens.position = Vector3(0.0, 0.075, 0.0)
	lens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(lens)


func _physics_process(delta: float) -> void:
	if _dead:
		return
	_t += delta
	if not _armed:
		if _t >= ARM_TIME:
			_armed = true
			_last_speed = linear_velocity.length()
		return

	var speed := linear_velocity.length()
	if _last_speed - speed > HARD_HIT_DROP and _last_speed > HARD_HIT_SPEED:
		_explode()
		return
	_last_speed = speed

	_fuse -= delta
	var pulse := 0.35 + 0.65 * maxf(0.0, sin(_t * 9.0))
	if _lens_mat != null:
		_lens_mat.emission_energy_multiplier = 0.6 + 5.0 * pulse
	if _fuse <= 0.0:
		_explode()


func _explode() -> void:
	if _dead:
		return
	_dead = true
	var pos := global_position
	var tree := get_tree()
	var world := tree.get_first_node_in_group("voxel_world") as VoxelWorld
	var mats := PackedByteArray()
	var positions: Array[Vector3] = []
	if world != null:
		var result := world.destroy_sphere(pos, BLAST_RADIUS)
		positions.append_array(result["positions"])
		mats.append_array(result["materials"])
		# Fast shrapnel cuts thin walls and glass well past the fireball.
		var dirs: Array[Vector3] = []
		for i in 10:
			var a := TAU * float(i) / 10.0
			dirs.append(Vector3(cos(a), -0.10 + 0.05 * float(i % 3), sin(a)).normalized())
		var lines := world.destroy_lines(pos, dirs, 4.2, 0.16, 1.6, 260)
		positions.append_array(lines["positions"])
		mats.append_array(lines["materials"])
		if not positions.is_empty():
			var debris_early := tree.get_first_node_in_group("debris_manager")
			if debris_early != null:
				debris_early.call("spawn_rubble", positions, mats, pos, 1.5)
	var debris := tree.get_first_node_in_group("debris_manager")
	if debris != null:
		debris.call("shockwave", pos, BLAST_RADIUS * 3.6, 15.0)
	var scene := tree.current_scene
	var gy := BlastFX.ground_height(scene, pos)
	BlastFX.spawn(scene, pos, "grenade", Vector3.UP, -1, pos.y - gy > 0.9)
	Sfx.play("barrel_blast", pos, 1.0, 1.35)
	Sfx.for_materials(mats, pos)
	FXUtil.sparks(scene, pos, Vector3.UP, 10)
	var props := tree.get_first_node_in_group("props")
	if props != null:
		props.call("damage", pos, BLAST_RADIUS * 1.5, 1.0)
	var fire := tree.get_first_node_in_group("fire_system")
	if fire != null:
		fire.call("ignite", pos, 1.8)
	queue_free()

