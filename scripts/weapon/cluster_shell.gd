class_name ClusterShell
extends Node3D

## Cluster bomb shell: flies like a rocket, then bursts in the air into ten
## bomblets that fall over a wide area. Each bomblet is a small VoxelProjectile
## with its own blast, and their flight times differ, so they do not all
## explode on the same frame.

const SPEED := 30.0
const GRAVITY := 4.5
const FUSE := 1.25
const BOMBLETS := 12
const BOMBLET_RADIUS := 1.3
const SPREAD_MIN := 5.5
const SPREAD_MAX := 10.5

var velocity := Vector3.ZERO
var _life := FUSE
var _dead := false
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	add_to_group("reset_clear")
	_rng.randomize()
	_build()
	FXUtil.trail(self, Color(0.74, 0.72, 0.69))


func _physics_process(delta: float) -> void:
	if _dead:
		return
	_life -= delta
	velocity.y -= GRAVITY * delta
	var from := global_position
	var to := from + velocity * delta
	var query := PhysicsRayQueryParameters3D.create(from, to, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty() and _life < FUSE - 0.22:
		var point: Vector3 = hit["position"] - velocity.normalized() * 0.6
		_burst(point)
		return
	global_position = to
	rotate_z(delta * 7.0)
	rotate_x(delta * 3.0)
	if _life <= 0.0:
		_burst(global_position)


func _burst(pos: Vector3) -> void:
	if _dead:
		return
	_dead = true
	var tree := get_tree()
	var scene := tree.current_scene
	if scene == null:
		queue_free()
		return
	# The shell itself pops with the cluster blast (flash, shock, two fireballs,
	# smoke); the twelve bomblets then fall and each makes a small blast.
	BlastFX.spawn(scene, pos, "cluster", Vector3.UP, -1, true)
	Sfx.play("rocket", pos, -5.0, 1.5)
	for i in BOMBLETS:
		var dir := Vector3(
			_rng.randf_range(-1.0, 1.0),
			_rng.randf_range(-1.7, -0.35),
			_rng.randf_range(-1.0, 1.0)
		).normalized()
		var bomb := VoxelProjectile.new()
		bomb.setup(
			BOMBLET_RADIUS, "bomblet", "barrel_blast", -2.0, 1.25,
			_rng.randf_range(1.7, 2.4), 0.62
		)
		scene.add_child(bomb)
		bomb.global_position = pos + dir * _rng.randf_range(0.1, 0.7)
		bomb.velocity = dir * _rng.randf_range(SPREAD_MIN, SPREAD_MAX) + Vector3.UP * 1.4
	queue_free()


func _build() -> void:
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color(0.16, 0.15, 0.14)
	metal.metallic = 0.6
	metal.roughness = 0.45

	var band := StandardMaterial3D.new()
	band.albedo_color = Color(0.85, 0.45, 0.12)
	band.metallic = 0.3
	band.roughness = 0.45

	var shell := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.10
	mesh.bottom_radius = 0.12
	mesh.height = 0.42
	mesh.radial_segments = 10
	shell.mesh = mesh
	shell.material_override = metal
	shell.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(shell)

	var ring := MeshInstance3D.new()
	var ring_mesh := CylinderMesh.new()
	ring_mesh.top_radius = 0.125
	ring_mesh.bottom_radius = 0.125
	ring_mesh.height = 0.06
	ring_mesh.radial_segments = 10
	ring.mesh = ring_mesh
	ring.material_override = band
	ring.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	ring.position = Vector3(0.0, 0.0, -0.06)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ring)

	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.55, 0.18)
	light.light_energy = 1.2
	light.omni_range = 2.5
	light.shadow_enabled = false
	add_child(light)
