class_name VoxelProjectile
extends Node3D

## Explosive ball: flies with a slight arc, raycasts forward, then carves.

const GRAVITY := 7.0
const BLAST_RADIUS := 2.4

var velocity := Vector3.ZERO
var lifetime := 7.0
var _dead := false


func _ready() -> void:
	add_to_group("reset_clear")
	_build_visual()


func _physics_process(delta: float) -> void:
	if _dead:
		return
	lifetime -= delta
	if lifetime <= 0.0:
		_explode(global_position)
		return

	velocity.y -= GRAVITY * delta
	var from := global_position
	var to := from + velocity * delta
	var query := PhysicsRayQueryParameters3D.create(from, to, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		global_position = to
		rotate_x(delta * 9.0)
	else:
		_explode(hit["position"])


func _explode(pos: Vector3) -> void:
	if _dead:
		return
	_dead = true
	var tree := get_tree()
	var world := tree.get_first_node_in_group("voxel_world") as VoxelWorld
	var result := {"count": 0}
	var hit_mat := 0
	if world != null:
		hit_mat = world.cell_material_at(pos)
		result = world.destroy_sphere(pos, BLAST_RADIUS)

	var debris := tree.get_first_node_in_group("debris_manager")
	if debris != null:
		if int(result["count"]) > 0:
			debris.spawn_rubble(result["positions"], result["materials"], pos)
		debris.shockwave(pos, BLAST_RADIUS * 3.5, 14.0)

	BlastFX.spawn(tree.current_scene, pos, "rocket")
	Sfx.play("rocket", pos, 3.0, 0.95)
	var mats: PackedByteArray = result.get("materials", PackedByteArray())
	Sfx.for_materials(mats, pos)
	var props := tree.get_first_node_in_group("props")
	if props != null:
		props.call("damage", pos, BLAST_RADIUS * 1.5, 1.0)
	if hit_mat == VoxelMaterials.METAL:
		FXUtil.sparks(tree.current_scene, pos, Vector3.UP, 18, Color(1.0, 0.88, 0.55))
	var fire := tree.get_first_node_in_group("fire_system")
	if fire != null:
		fire.call("ignite", pos, 2.2)
	queue_free()


func _build_visual() -> void:
	var mesh := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.16
	sphere.height = 0.32
	mesh.mesh = sphere
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.15, 0.12, 0.10)
	mat.metallic = 0.7
	mat.roughness = 0.3
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.45, 0.10)
	mat.emission_energy_multiplier = 3.0
	mesh.material_override = mat
	add_child(mesh)

	var glow := OmniLight3D.new()
	glow.light_color = Color(1.0, 0.55, 0.2)
	glow.light_energy = 2.0
	glow.omni_range = 4.0
	glow.shadow_enabled = false
	add_child(glow)
