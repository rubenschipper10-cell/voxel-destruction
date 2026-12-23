class_name TunnelTorpedo
extends Node3D

## Tunnel torpedo. It flies fast, enters a wall or the ground and keeps going
## for 7 m under the surface, carving a tunnel 1.7 m wide behind it. A floor
## hit makes it level out, so it runs just below the surface instead of diving
## out of the world. Dust, a rumble and thin cracks above the path show where
## it is. It ends with a 4.4 m chamber. The tunnel stays open.

const SPEED := 46.0
const BORE_SPEED := 11.0
const BORE_LENGTH := 7.0
const TUNNEL_RADIUS := 0.85
const CHAMBER_RADIUS := 4.4
const FLIGHT_TIME := 2.2
const CARVE_TICK := 0.10
const CRACK_EVERY := 1.8

var velocity := Vector3.ZERO
var _flying := true
var _boring := false
var _done := false
var _life := FLIGHT_TIME
var _dir := Vector3.FORWARD
var _dist := 0.0
var _carve_clock := 0.0
var _rumble_clock := 0.0
var _last_crack := 0.0
var _carve_pos := Vector3.ZERO
var _start := Vector3.ZERO
var _under_ground := false

var _model: Node3D
var _world: VoxelWorld
var _debris: Node
var _props: Node
var _player: Node


func _ready() -> void:
	add_to_group("reset_clear")
	add_to_group("torpedo")
	_build()
	_world = get_tree().get_first_node_in_group("voxel_world") as VoxelWorld
	_debris = get_tree().get_first_node_in_group("debris_manager")
	_props = get_tree().get_first_node_in_group("props")
	_player = get_tree().get_first_node_in_group("player")
	_aim()
	FXUtil.trail(self, Color(0.62, 0.56, 0.50))


func _process(delta: float) -> void:
	if _done:
		return
	if _flying:
		_fly(delta)
		return
	if _boring:
		_bore(delta)


func _fly(delta: float) -> void:
	_life -= delta
	var from := global_position
	var to := from + velocity * delta
	var query := PhysicsRayQueryParameters3D.create(from, to, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		_enter(hit["position"], hit["normal"])
		return
	if _life <= 0.0:
		# A shot into open sky must not become an underground shot and cut a
		# pit under nothing. It fizzles out in the air.
		_fizzle()
		return
	global_position = to
	_aim()


func _fizzle() -> void:
	_done = true
	_flying = false
	var scene := get_tree().current_scene
	if scene != null:
		BlastFX.spawn_smoke(scene, global_position, 0.25)
	queue_free()


func _enter(point: Vector3, normal: Vector3) -> void:
	_flying = false
	_boring = true
	var hit_mat := 0
	if _world != null:
		hit_mat = _world.cell_material_at(point)
	if normal.y > 0.45 and hit_mat != VoxelMaterials.GLASS:
		# A floor or the ground: level out and run under the surface.
		_under_ground = true
		var flat := Vector3(velocity.x, 0.0, velocity.z)
		if flat.length_squared() < 0.01:
			flat = -global_basis.z
		_dir = flat.normalized()
		_start = point - Vector3(0.0, 0.48, 0.0) + _dir * 0.30
	else:
		_dir = velocity.normalized() if velocity.length_squared() > 0.01 else Vector3.FORWARD
		_start = point + _dir * 0.35
	global_position = _start
	_carve_pos = _start
	_carve_clock = 0.0
	_rumble_clock = 0.0
	_aim()
	Sfx.play("torpedo", global_position, 4.0, 0.75)
	var scene := get_tree().current_scene
	if scene != null:
		BlastFX.spawn_smoke(scene, point, 0.35)
		FXUtil.sparks(scene, point, normal, 10, Color(1.0, 0.75, 0.35))
	_shake(0.18, 10.0)


func _bore(delta: float) -> void:
	_dist += BORE_SPEED * delta
	if _dist >= BORE_LENGTH:
		global_position = _start + _dir * BORE_LENGTH
		_chamber()
		return
	global_position = _start + _dir * _dist
	rotate_z(delta * 14.0)
	_carve_clock -= delta
	if _carve_clock <= 0.0:
		_carve_clock = CARVE_TICK
		_carve_segment()
	_rumble_clock -= delta
	if _rumble_clock <= 0.0:
		_rumble_clock = 0.26
		Sfx.play("torpedo", global_position, 2.0, 1.0)
		_shake(0.10, 7.0)
	if _dist - _last_crack >= CRACK_EVERY:
		_last_crack = _dist
		_crack_surface()


func _carve_segment() -> void:
	if _world == null or not is_instance_valid(_world):
		return
	var target := _start + _dir * _dist
	var span := _carve_pos.distance_to(target)
	if span < 0.01:
		return
	var dirs: Array[Vector3] = [_dir]
	var result := _world.destroy_lines(_carve_pos, dirs, span + 0.30, TUNNEL_RADIUS, 0.0, 320)
	_carve_pos = target
	if _debris != null and int(result["count"]) > 0:
		_debris.call("spawn_rubble_fast", result["positions"], result["materials"], target, 1.0)


## A thin crack from the tunnel roof to the surface, plus a little dust there.
func _crack_surface() -> void:
	if _world == null:
		return
	var from := global_position
	var to := from + Vector3.UP * 3.2
	var query := PhysicsRayQueryParameters3D.create(from, to, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var surface: Vector3 = hit["position"] if not hit.is_empty() else to
	var up: Array[Vector3] = [Vector3.UP]
	var crack := _world.destroy_lines(from, up, from.distance_to(surface) + 0.4, 0.07, 0.0, 24)
	if _debris != null and int(crack["count"]) > 0:
		_debris.call("spawn_rubble_fast", crack["positions"], crack["materials"], from, 0.4)
	var scene := get_tree().current_scene
	if scene != null and not hit.is_empty():
		BlastFX.spawn_smoke(scene, surface + Vector3.UP * 0.1, 0.14)


func _chamber() -> void:
	if _done:
		return
	_done = true
	_boring = false
	var end := global_position
	if _world != null:
		var result := _world.destroy_sphere(end, CHAMBER_RADIUS)
		if int(result["count"]) > 0 and _debris != null:
			_debris.call("spawn_rubble_fast", result["positions"], result["materials"], end, 2.0)
		if _under_ground:
			# A rectangular pit under the whole footprint. Six thin slices spread
			# the cut over six frames, so no one frame pays for the whole pit.
			for i in 6:
				var y0 := float(i) * 0.40
				var tile := AABB(
					Vector3(end.x - 6.5, y0, end.z - 6.5),
					Vector3(13.0, 0.50, 13.0)
				)
				get_tree().create_timer(0.03 + 0.06 * float(i)).timeout.connect(_cut_pit.bind(tile, end))
			get_tree().create_timer(0.55).timeout.connect(_drop_site.bind(end))
		else:
			var rim := _world.destroy_shell(end, CHAMBER_RADIUS, CHAMBER_RADIUS + 0.9, 220, true)
			if int(rim["count"]) > 0 and _debris != null:
				_debris.call("spawn_rubble_fast", rim["positions"], rim["materials"], end, 1.0)
	if _props != null:
		_props.call("damage", end, 5.5, 1.3)
	var surface: Vector3 = end
	var hit := get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(end, end + Vector3.UP * 8.0, 1)
	)
	if not hit.is_empty():
		surface = hit["position"]
		if _world != null:
			_world.destroy_sphere(surface, 0.9)
	var scene := get_tree().current_scene
	if scene != null:
		BlastFX.spawn(scene, surface + Vector3.UP * 0.2, "barrel", Vector3.UP, -1, false)
	Sfx.play("c4", surface, 5.0, 0.72)
	_shake(0.50, 20.0)
	get_tree().create_timer(2.0).timeout.connect(queue_free)


func _cut_pit(tile: AABB, centre: Vector3) -> void:
	if _world == null or not is_instance_valid(_world):
		return
	var cut := _world.destroy_box(tile, 1600)
	if int(cut["count"]) > 0 and _debris != null:
		_debris.call("spawn_rubble_fast", cut["positions"], cut["materials"], centre, 1.4)


## The pit leaves a flat gap that the collapse queue can take a long time to
## walk. Check the whole undermined footprint once with the normal support
## rule, so the building above it falls now. Only unsupported cells come down.
func _drop_site(centre: Vector3) -> void:
	if _world == null or not is_instance_valid(_world):
		return
	var site := AABB(
		Vector3(centre.x - 6.6, 2.4, centre.z - 6.6),
		Vector3(13.2, 6.0, 13.2)
	)
	# One support pass over the whole undermined footprint, as thin full-width
	# slices over a few frames. The slices avoid stale side support; one slice
	# per frame keeps the fall from stalling a single frame.
	var collapse := get_tree().get_first_node_in_group("collapse_manager")
	if collapse != null and collapse.has_method("collapse_staged"):
		collapse.call("collapse_staged", site, 6)
		# The first pass drops the house. A wider, quiet pass at 1.3 s clears the
		# rim cells that lose support after the pieces hit the pit edge.
		get_tree().create_timer(1.30).timeout.connect(_drop_rim.bind(centre))
		return
	var fall := _world.collapse_box(site, 900)
	if int(fall["cells"]) > 0 and _debris != null:
		_debris.call("spawn_chunks", fall["groups"], Vector3.ZERO, 0.0)


func state_text() -> String:
	if _flying:
		return "In flight"
	if _boring:
		return "Boring %.1f / %.0f m" % [_dist, BORE_LENGTH]
	return "Chamber"


func distance() -> float:
	return _dist


func _aim() -> void:
	if _model == null:
		return
	var target := global_position + _dir
	if _flying and velocity.length_squared() > 0.01:
		target = global_position + velocity.normalized()
	if not global_position.is_equal_approx(target):
		var aim := (target - global_position).normalized()
		var up := Vector3.UP
		if absf(aim.dot(up)) > 0.999:
			up = Vector3.RIGHT
		look_at(target, up)


func _shake(amount: float, radius: float) -> void:
	if _player != null and is_instance_valid(_player) and _player.has_method("add_shake_at"):
		_player.call("add_shake_at", global_position, amount, radius)


func _build() -> void:
	_model = Node3D.new()
	add_child(_model)

	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color(0.20, 0.21, 0.22)
	body_mat.metallic = 0.75
	body_mat.roughness = 0.35

	var hot := StandardMaterial3D.new()
	hot.albedo_color = Color(1.0, 0.55, 0.15)
	hot.emission_enabled = true
	hot.emission = Color(1.0, 0.42, 0.08)
	hot.emission_energy_multiplier = 4.0

	var tube := MeshInstance3D.new()
	var tube_mesh := CylinderMesh.new()
	tube_mesh.top_radius = 0.10
	tube_mesh.bottom_radius = 0.10
	tube_mesh.height = 0.52
	tube_mesh.radial_segments = 10
	tube.mesh = tube_mesh
	tube.material_override = body_mat
	tube.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	tube.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_model.add_child(tube)

	var drill := MeshInstance3D.new()
	var drill_mesh := CylinderMesh.new()
	drill_mesh.top_radius = 0.0
	drill_mesh.bottom_radius = 0.13
	drill_mesh.height = 0.30
	drill_mesh.radial_segments = 10
	drill.mesh = drill_mesh
	drill.material_override = body_mat
	drill.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	drill.position = Vector3(0.0, 0.0, -0.40)
	drill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_model.add_child(drill)

	var band := MeshInstance3D.new()
	var band_mesh := CylinderMesh.new()
	band_mesh.top_radius = 0.115
	band_mesh.bottom_radius = 0.115
	band_mesh.height = 0.07
	band_mesh.radial_segments = 10
	band.mesh = band_mesh
	band.material_override = hot
	band.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	band.position = Vector3(0.0, 0.0, -0.18)
	band.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_model.add_child(band)

	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.55, 0.2)
	light.light_energy = 1.5
	light.omni_range = 3.0
	light.shadow_enabled = false
	light.position = Vector3(0.0, 0.0, -0.2)
	_model.add_child(light)


func _drop_rim(centre: Vector3) -> void:
	if _world == null or not is_instance_valid(_world):
		return
	var collapse := get_tree().get_first_node_in_group("collapse_manager")
	if collapse == null or not collapse.has_method("collapse_staged"):
		return
	var rim := AABB(
		Vector3(centre.x - 7.5, 2.0, centre.z - 7.5),
		Vector3(15.0, 8.0, 15.0)
	)
	collapse.call("collapse_staged", rim, 6)
