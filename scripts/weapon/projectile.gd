class_name VoxelProjectile
extends Node3D

## Explosive ball: flies with a slight arc, raycasts forward, then carves.
## The same node is the rocket shell and a cluster bomblet. setup() changes the
## blast radius, the effect profile, the sound, the flight time and the size,
## so a bomblet costs one small sphere and one short-lived spot light.

const GRAVITY := 7.0
const BLAST_RADIUS := 2.4

var velocity := Vector3.ZERO
var lifetime := 7.0
var radius := BLAST_RADIUS
var profile := "rocket"
var sound := "rocket"
var sound_db := 3.0
var sound_pitch := 0.95
var size := 1.0
var spin := 9.0
var pierce_depth := 0.0
var trail := false
var _dead := false


## Call before add_child so the visual is built at the right size.
func setup(
	blast_radius: float,
	fx_profile: String,
	sound_name := "rocket",
	volume_db := 3.0,
	pitch := 0.95,
	flight := 7.0,
	visual := 1.0,
	pierce := 0.0
) -> void:
	pierce_depth = maxf(pierce, 0.0)
	radius = maxf(blast_radius, 0.3)
	profile = fx_profile
	sound = sound_name
	sound_db = volume_db
	sound_pitch = pitch
	lifetime = flight
	size = clampf(visual, 0.25, 2.0)


func _ready() -> void:
	add_to_group("reset_clear")
	_build_visual()
	if profile == "rocket":
		trail = true
		FXUtil.trail(self, Color(0.72, 0.70, 0.67))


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
		rotate_x(delta * spin)
	else:
		_explode(hit["position"], hit.get("normal", Vector3.UP), hit.get("collider"))


func _explode(pos: Vector3, normal := Vector3.UP, collider: Object = null) -> void:
	if _dead:
		return
	_dead = true
	FrameProfiler.enter("weapon")
	var tree := get_tree()
	var world := tree.get_first_node_in_group("voxel_world") as VoxelWorld
	var result := {"count": 0}
	var hit_mat := 0
	var entry := {"count": 0}
	var pierced := false
	var scene := tree.current_scene
	var inward := velocity.normalized() if velocity.length_squared() > 0.001 else -normal
	# The visible face that was hit. A piercing rocket moves the carve point
	# behind this face; the FX needs both points so shockwave and dust stay on
	# the face and the road instead of sitting inside the wall.
	var surface_pos := pos
	if world != null:
		# Sample just inside the face so a hit point on the surface still names
		# the material that broke, not the air in front of it.
		var into := -normal.normalized() * 0.06 if normal.length_squared() > 0.25 else Vector3.ZERO
		hit_mat = world.cell_material_at(pos + into)
		if hit_mat <= 0:
			hit_mat = world.cell_material_at(pos)
		# The rocket punches a narrow hole in the face first, then the blast
		# sits behind that face, so the far side of a wall breaks outward.
		if pierce_depth > 0.0 and collider is VoxelWorld and normal.length_squared() > 0.5:
			entry = world.destroy_sphere(pos, 0.65)
			if scene != null:
				BlastFX.spawn_smoke(scene, pos - inward * 0.15, 0.28)
				FXUtil.sparks(scene, pos, normal, 10, Color(1.0, 0.86, 0.60))
			pos += inward * pierce_depth
			pierced = true
		result = world.destroy_sphere(pos, radius)

	var debris := tree.get_first_node_in_group("debris_manager")
	if debris != null:
		if int(entry["count"]) > 0:
			debris.call("spawn_rubble", entry["positions"], entry["materials"], pos, 0.6)
		if int(result["count"]) > 0:
			debris.call("spawn_rubble", result["positions"], result["materials"], pos, clampf(radius / 2.4, 0.6, 3.2))
		debris.call("shockwave", pos, radius * 3.5, 14.0)
	if pierced and scene != null:
		BlastFX.spawn_smoke(scene, pos - inward * 0.4, 0.5)

	BlastFX.spawn(scene, pos, profile, normal, hit_mat, collider == null, surface_pos)
	Sfx.play(sound, pos, sound_db, sound_pitch)
	var mats: PackedByteArray = result.get("materials", PackedByteArray())
	Sfx.for_materials(mats, pos)
	var props := tree.get_first_node_in_group("props")
	if props != null:
		props.call("damage", pos, radius * 1.5, 1.0)
	if hit_mat == VoxelMaterials.METAL:
		FXUtil.sparks(scene, pos, Vector3.UP, 18, Color(1.0, 0.88, 0.55))
	var fire := tree.get_first_node_in_group("fire_system")
	if fire != null:
		fire.call("ignite", pos, radius * 0.95)
	FrameProfiler.leave()
	queue_free()


func _build_visual() -> void:
	var mesh := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.16 * size
	sphere.height = 0.32 * size
	sphere.radial_segments = 10
	sphere.rings = 5
	mesh.mesh = sphere
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.15, 0.12, 0.10)
	mat.metallic = 0.7
	mat.roughness = 0.3
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.45, 0.10)
	mat.emission_energy_multiplier = 3.0
	mesh.material_override = mat
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mesh)

	var glow := OmniLight3D.new()
	glow.light_color = Color(1.0, 0.55, 0.2)
	glow.light_energy = 2.0 * size
	glow.omni_range = 4.0 * size
	glow.shadow_enabled = false
	add_child(glow)
