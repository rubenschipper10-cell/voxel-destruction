extends Node3D

## Pooled rubble. Every piece keeps the exact cells it broke off with, so a
## wall comes down as flat slabs with jagged edges. A piece that lands hard
## breaks again into 3 to 8 smaller pieces, a piece that stops snaps flat onto
## what is below it and goes to sleep, and each material has its own weight,
## friction and tumble. Dust and grit come off every hit.

const CELL := 0.5
const MAX_BODIES := 320
const PREWARM := 96
const MAX_CELLS := 48
const SPAWN_PER_FRAME := 8
const CHECK_INTERVAL := 0.1

const SPLIT_BUDGET := 2
const SPLIT_MIN_CELLS := 6
const SPLIT_MIN_SPEED := 6.0

const SETTLE_SPEED := 0.65
const SETTLE_SPIN := 1.6
const SETTLE_TIME := 0.24

const IMPACT_MIN_SPEED := 4.0
const IMPACT_SPEED_DROP := 2.8
const IMPACT_MIN_ENERGY := 200.0
const IMPACT_DAMAGE_BUDGET := 2
const GRIT_BUDGET := 3

## Weight, slide and tumble per material. A concrete slab drops fast and stops
## dead; a wood plank tumbles, bounces a little and slides further.
const MASS_PER_M3 := 500.0
const FRICTION := [1.0, 0.97, 0.99, 0.44, 0.62, 0.72, 0.9]
const BOUNCE := [0.02, 0.02, 0.02, 0.16, 0.26, 0.10, 0.02]
const LINEAR_DAMP := [0.05, 0.03, 0.04, 0.16, 0.08, 0.05, 0.05]
const ANGULAR_DAMP := [0.5, 0.42, 0.5, 1.05, 0.7, 0.55, 0.5]

var _world: VoxelWorld
var _fire: Node
var _bodies: Array[RigidBody3D] = []
var _active: Array[RigidBody3D] = []
var _free: Array[RigidBody3D] = []
var _pending: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()
var _cube: BoxMesh
var _materials: Array[StandardMaterial3D] = []
var _phys: Array[PhysicsMaterial] = []
var _barrel_material: StandardMaterial3D
var _barrel_mesh: CylinderMesh
var _barrel_shape: CylinderShape3D

var _spawned_total := 0
var _split_total := 0
var _settled_total := 0
var _rubble_made := 0
var _live := 0
var _barrel_explosions := 0
var _impact_timer := 0.0
var _heavy_impacts := 0
var _heavy_impact_pos := Vector3.ZERO


func _ready() -> void:
	add_to_group("debris_manager")
	_rng.randomize()
	_cube = BoxMesh.new()
	_cube.size = Vector3.ONE * CELL * 0.98

	for id in range(1, VoxelMaterials.COUNT):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(1.0, 1.0, 1.0)
		mat.vertex_color_use_as_albedo = true
		mat.roughness = VoxelMaterials.ROUGHNESS[id]
		mat.metallic = VoxelMaterials.METALLIC[id]
		mat.uv1_triplanar = true
		_materials.append(mat)

		var phys := PhysicsMaterial.new()
		phys.friction = FRICTION[id]
		phys.bounce = BOUNCE[id]
		_phys.append(phys)

	_barrel_material = StandardMaterial3D.new()
	_barrel_material.albedo_color = Color(0.62, 0.20, 0.12)
	_barrel_material.metallic = 0.7
	_barrel_material.roughness = 0.4
	_barrel_mesh = CylinderMesh.new()
	_barrel_mesh.top_radius = 0.28
	_barrel_mesh.bottom_radius = 0.28
	_barrel_mesh.height = 0.9
	_barrel_shape = CylinderShape3D.new()
	_barrel_shape.radius = 0.28
	_barrel_shape.height = 0.9

	for i in PREWARM:
		var body := _make_body()
		_bodies.append(body)
		_free.append(body)

	_world = get_tree().get_first_node_in_group("voxel_world") as VoxelWorld
	if _world != null:
		_world.barrel_loose.connect(_on_barrel_loose)


func _process(_delta: float) -> void:
	var made := 0
	while not _pending.is_empty() and made < SPAWN_PER_FRAME:
		var item: Dictionary = _pending.pop_front()
		_spawn_group(item["group"], item.get("basis", Basis.IDENTITY), item["pos"],
			float(item["push"]), item["origin"], float(item.get("lean", 0.0)),
			float(item.get("hold", 0.0)), item.get("dir", Vector3.ZERO))
		made += 1


func _physics_process(delta: float) -> void:
	_impact_timer += delta
	if _impact_timer < CHECK_INTERVAL:
		return
	var step := _impact_timer
	_impact_timer = 0.0
	var now := Time.get_ticks_msec()
	var impacts := 0
	var damage := 0
	var splits := 0
	var grit := 0
	_heavy_impacts = 0

	var i := 0
	while i < _active.size():
		var body: RigidBody3D = _active[i]
		if not is_instance_valid(body):
			_active.remove_at(i)
			continue
		if bool(body.get_meta("settled", false)):
			i += 1
			continue
		var bp := body.global_position
		if is_nan(bp.x) or is_nan(bp.y) or is_nan(bp.z):
			_release(body)
			i += 1
			continue
		if body.freeze:
			if now >= int(body.get_meta("hold_until", 0)):
				body.freeze = false
				body.sleeping = false
				body.set_meta("last_speed", 0.0)
			i += 1
			continue

		var speed := body.linear_velocity.length()
		var spin := body.angular_velocity.length()

		if body.has_meta("barrel"):
			var fuse := float(body.get_meta("fuse")) - step
			body.set_meta("fuse", fuse)
			if fuse <= 0.0 or (speed < 1.0 and fuse < 2.0):
				_explode_barrel(body)
				continue

		var last := float(body.get_meta("last_speed", speed))
		if speed < last - IMPACT_SPEED_DROP and last > IMPACT_MIN_SPEED and impacts < 8:
			impacts += 1
			_impact(body, last)
			if damage < IMPACT_DAMAGE_BUDGET and body.mass * last * last > 900.0:
				damage += 1
				_dent_ground(body, last)
			if grit < GRIT_BUDGET:
				grit += 1
				FXUtil.grit(get_tree().current_scene, body.global_position, 5 + int(last))
			if splits < SPLIT_BUDGET and speed < last:
				var cells: Array = body.get_meta("cells", [])
				if cells.size() >= SPLIT_MIN_CELLS and last >= SPLIT_MIN_SPEED:
					splits += 1
					_split_body(body, last)
					continue
		body.set_meta("last_speed", speed)

		if speed < SETTLE_SPEED and spin < SETTLE_SPIN:
			var still := float(body.get_meta("still", 0.0)) + step
			body.set_meta("still", still)
			if still >= SETTLE_TIME:
				_settle(body)
		else:
			body.set_meta("still", 0.0)
		i += 1

	if _heavy_impacts >= 4:
		Sfx.rubble_burst(_heavy_impact_pos, _heavy_impacts)


# --- spawning ----------------------------------------------------------------

## Rubble thrown out of a blast. Groups the removed cells into exact pieces.
func spawn_rubble(positions: Array[Vector3], materials: PackedByteArray, origin: Vector3) -> void:
	var keys: Array[Vector3i] = []
	for p in positions:
		keys.append(Vector3i(int(floor(p.x / CELL)), int(floor(p.y / CELL)), int(floor(p.z / CELL))))
	var groups := ChunkGrouping.group(keys, materials)
	_rubble_made += groups.size()
	_queue_groups(groups, origin, 1.0, Basis.IDENTITY, Vector3.ZERO, 0.0, 0.0)


## Falling chunks from a collapse. A lean tilt (radians) and a hold time make
## the part above a cut lean towards the hole before gravity takes it.
func spawn_chunks(groups: Array, lean_dir := Vector3.ZERO, hold := 0.0) -> void:
	var lean := 0.0
	if lean_dir.length_squared() > 0.0001:
		lean = clampf(0.045 + _rng.randf() * 0.05, 0.0, 0.10)
	_queue_groups(groups, Vector3.ZERO, 0.0, Basis.IDENTITY, lean_dir, lean, hold)


func _queue_groups(groups: Array, origin: Vector3, push: float, basis: Basis, lean_dir: Vector3, lean: float, hold: float) -> void:
	if groups.is_empty():
		return
	var cells := 0
	for g in groups:
		cells += int(g["count"])
	var budget := clampi(int(8.0 + float(cells) / 9.0), 4, 120)
	var step := maxi(1, int(ceil(float(groups.size()) / float(budget))))
	var i := 0
	while i < groups.size():
		_pending.append({
			"group": groups[i],
			"origin": origin,
			"push": push,
			"basis": basis,
			"pos": groups[i]["center"],
			"lean": lean,
			"hold": hold,
			"dir": lean_dir,
		})
		i += step


func _spawn_group(group: Dictionary, basis: Basis, pos: Vector3, push: float, origin: Vector3, lean: float, hold: float, lean_dir := Vector3.ZERO) -> RigidBody3D:
	var body := _take_body()
	_drop_barrel_mesh(body)
	var size: Vector3 = group["size"]
	var mat := clampi(int(group["material"]), 1, VoxelMaterials.COUNT - 1)
	var cells: Array = group["cells"]
	var cache: Array = body.get_meta("cache", [])
	if cache.is_empty():
		cache = [body.get_node("Mesh"), body.get_node("Collider"), body.get_meta("box_shape")]
		body.set_meta("cache", cache)
	var mesh: MultiMeshInstance3D = cache[0]
	var mm: MultiMesh = mesh.multimesh
	var shape: BoxShape3D = cache[2]

	var total := cells.size()
	mm.visible_instance_count = 0
	for i in mini(total, MAX_CELLS):
		var cell: Vector3i = cells[i]
		var offset := Vector3(cell) * CELL + Vector3.ONE * CELL * 0.5 - pos
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, offset))
		mm.set_instance_color(i, VoxelMaterials.instance_color(mat, int(abs(cell.x * 31 + cell.y * 977 + cell.z * 13007))))
	mm.visible_instance_count = mini(total, MAX_CELLS)
	mm.custom_aabb = AABB(-size * 0.5 - Vector3.ONE * 0.2, size + Vector3.ONE * 0.4)
	mesh.material_override = _material_for(mat)

	shape.size = size + Vector3.ONE * 0.02
	body.global_position = pos
	body.basis = basis
	if lean > 0.0 and lean_dir.is_finite() and lean_dir.length_squared() > 0.0001:
		var axis := Vector3.UP.cross(lean_dir.normalized())
		if axis.length_squared() < 0.001:
			axis = Vector3.RIGHT
		axis = axis.normalized()
		var pivot := pos - Vector3(0.0, size.y * 0.5, 0.0)
		body.global_position = pivot + (pos - pivot).rotated(axis, lean)
		body.basis = Basis(axis, lean) * basis

	var volume := float(total) * CELL * CELL * CELL
	var dens: float = VoxelMaterials.density(mat)
	body.mass = clampf(volume * MASS_PER_M3 * dens, 10.0, 1400.0)
	body.linear_damp = LINEAR_DAMP[mat]
	body.angular_damp = ANGULAR_DAMP[mat]
	body.physics_material_override = _phys[mat - 1]

	var velocity := Vector3.ZERO
	if push > 0.0:
		var dir: Vector3 = pos - origin
		if dir.length_squared() < 0.001:
			dir = Vector3.UP
		dir = dir.normalized()
		velocity = dir * _rng.randf_range(3.5, 9.5) + Vector3.UP * _rng.randf_range(1.0, 4.5)
	body.linear_velocity = velocity
	var spin := 3.5 if mat == VoxelMaterials.WOOD else 2.2
	body.angular_velocity = Vector3(
		_rng.randf_range(-spin, spin),
		_rng.randf_range(-spin, spin),
		_rng.randf_range(-spin, spin)
	)

	body.set_meta("cells", cells)
	body.set_meta("size", size)
	body.set_meta("material", mat)
	body.set_meta("group_center", pos)
	body.set_meta("still", 0.0)
	body.set_meta("settled", false)
	body.set_meta("last_speed", velocity.length())
	_activate(body)
	if hold > 0.0:
		body.freeze = true
		body.sleeping = true
		body.set_meta("hold_until", Time.get_ticks_msec() + int(hold * 1000.0))
	if push > 0.0 and total >= 8 and _spawned_total % 3 == 0:
		FXUtil.trail(body, VoxelMaterials.color_of(mat))
	_spawned_total += 1
	return body


func _take_body() -> RigidBody3D:
	if not _free.is_empty():
		return _free.pop_back()
	if _bodies.size() < MAX_BODIES:
		var body := _make_body()
		_bodies.append(body)
		return body
	while not _active.is_empty():
		var oldest: RigidBody3D = _active.pop_front()
		if is_instance_valid(oldest) and bool(oldest.get_meta("active", false)):
			_release(oldest)
			_free.erase(oldest)
			return oldest
	var fallback: RigidBody3D = _bodies[0]
	_release(fallback)
	_free.erase(fallback)
	return fallback


func _activate(body: RigidBody3D) -> void:
	if bool(body.get_meta("active", false)):
		return
	body.freeze = false
	body.sleeping = false
	body.visible = true
	body.set_meta("active", true)
	body.remove_meta("barrel")
	body.remove_meta("fuse")
	_active.append(body)
	_live += 1


func _drop_barrel_mesh(body: RigidBody3D) -> void:
	if body.has_meta("barrel_holder"):
		var holder = body.get_meta("barrel_holder")
		if is_instance_valid(holder):
			holder.queue_free()
		body.remove_meta("barrel_holder")
	var mesh: MultiMeshInstance3D = body.get_node_or_null("Mesh")
	if mesh != null and mesh.multimesh != null:
		mesh.multimesh.visible_instance_count = 0


func _release(body: RigidBody3D) -> void:
	var was_active := bool(body.get_meta("active", false))
	_drop_barrel_mesh(body)
	body.set_meta("active", false)
	body.set_meta("settled", false)
	body.freeze = true
	body.sleeping = true
	body.visible = false
	body.linear_velocity = Vector3.ZERO
	body.angular_velocity = Vector3.ZERO
	body.remove_meta("barrel")
	body.remove_meta("fuse")
	body.set_meta("cells", [])
	if not _free.has(body):
		_free.append(body)
	if was_active:
		_live = maxi(0, _live - 1)


func _make_body() -> RigidBody3D:
	var body := RigidBody3D.new()
	body.name = "Rubble"
	body.collision_layer = 4
	body.collision_mask = 1 | 4
	body.can_sleep = true
	body.sleeping = true
	body.freeze = true
	body.continuous_cd = false

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _cube
	mm.instance_count = MAX_CELLS
	mm.visible_instance_count = 0
	mm.custom_aabb = AABB(Vector3.ONE * -6.0, Vector3.ONE * 12.0)
	var mesh := MultiMeshInstance3D.new()
	mesh.name = "Mesh"
	mesh.multimesh = mm
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.add_child(mesh)

	var shape := BoxShape3D.new()
	shape.size = Vector3.ONE * CELL
	var collider := CollisionShape3D.new()
	collider.name = "Collider"
	collider.shape = shape
	body.add_child(collider)

	body.visible = false
	body.set_meta("box_shape", shape)
	body.set_meta("active", false)
	body.set_meta("settled", false)
	add_child(body)
	return body


func _material_for(material_id: int) -> StandardMaterial3D:
	return _materials[clampi(material_id - 1, 0, _materials.size() - 1)]


# --- breaking again ----------------------------------------------------------

## A hard landing breaks one piece into 3 to 8 smaller pieces that keep their
## own shape. The child keeps the parent's rotation and place, so the break
## reads as the same slab coming apart.
func _split_body(body: RigidBody3D, speed: float) -> void:
	var cells: Array = body.get_meta("cells", [])
	if cells.size() < 4:
		return
	var mat := int(body.get_meta("material", VoxelMaterials.CONCRETE))
	var size: Vector3 = body.get_meta("size", Vector3.ONE * CELL)
	var group := {"cells": cells.duplicate(), "material": mat, "size": size, "count": cells.size()}
	var parts := clampi(int(ceil(float(cells.size()) / 6.0)), 3, 8)
	var pieces := ChunkGrouping.split(group, parts)
	if pieces.size() < 2:
		return
	var xf := body.global_transform
	var group_center: Vector3 = body.get_meta("group_center", body.global_position)
	var parent_pos := body.global_position
	var velocity := body.linear_velocity * 0.8
	var spin := body.angular_velocity * 0.7
	_split_total += pieces.size() - 1
	_release(body)
	for piece in pieces:
		var child_pos: Vector3 = xf * (Vector3(piece["center"]) - group_center)
		var child := _spawn_group(piece, xf.basis, child_pos, 0.0, Vector3.ZERO, 0.0, 0.0)
		if child == null:
			continue
		child.linear_velocity = velocity + Vector3(
			_rng.randf_range(-1.6, 1.6), _rng.randf_range(0.0, 1.4), _rng.randf_range(-1.6, 1.6)
		)
		child.angular_velocity = spin + Vector3(
			_rng.randf_range(-4.0, 4.0), _rng.randf_range(-4.0, 4.0), _rng.randf_range(-4.0, 4.0)
		)
		var away := child_pos - parent_pos
		if away.length_squared() > 0.0001:
			child.apply_central_impulse(away.normalized() * child.mass * clampf(speed * 0.10, 0.4, 2.4))


# --- settling ----------------------------------------------------------------

func _settle(body: RigidBody3D) -> void:
	var space := get_world_3d().direct_space_state
	var size: Vector3 = body.get_meta("size", Vector3.ONE * CELL)
	var from := body.global_position
	var query := PhysicsRayQueryParameters3D.create(
		from, from - Vector3.UP * (size.y * 0.5 + 0.8), 1 | 4, [body.get_rid()]
	)
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return
	var half := size * 0.5
	var b := body.global_basis
	var lowest := -(absf(b.x.y) * half.x + absf(b.y.y) * half.y + absf(b.z.y) * half.z)
	var target := float((hit["position"] as Vector3).y) + 0.01
	var delta := target - (body.global_position.y + lowest)
	if absf(delta) > 0.45:
		return
	body.global_position.y += delta
	body.basis = _snap_basis(body.global_basis)
	body.linear_velocity = Vector3.ZERO
	body.angular_velocity = Vector3.ZERO
	body.set_meta("settled", true)
	body.set_meta("still", 0.0)
	body.freeze = true
	body.sleeping = true
	_settled_total += 1


## Rounds a nearly axis-aligned box onto the axes, so slabs lie flat and heaps
## stack instead of hanging on a corner.
func _snap_basis(b: Basis) -> Basis:
	var axes: Array[Vector3] = [b.x, b.y, b.z]
	var out: Array[Vector3] = []
	for axis in axes:
		var best := Vector3.ZERO
		var best_dot := 0.0
		for candidate in [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.BACK, Vector3.FORWARD]:
			var d: float = axis.dot(candidate)
			if absf(d) > absf(best_dot):
				best_dot = d
				best = candidate
		if absf(best_dot) < 0.955:
			return b
		out.append(best)
	if absf(out[0].dot(out[1])) > 0.01 or absf(out[1].dot(out[2])) > 0.01 or absf(out[0].dot(out[2])) > 0.01:
		return b
	return Basis(out[0], out[1], out[2])


# --- barrels -----------------------------------------------------------------

func _on_barrel_loose(pos: Vector3, impulse: Vector3) -> void:
	spawn_gas_barrel(pos, impulse)


func spawn_gas_barrel(pos: Vector3, impulse: Vector3) -> void:
	var body := _take_body()
	var mesh: MultiMeshInstance3D = body.get_node("Mesh")
	mesh.multimesh.visible_instance_count = 0
	var collider: CollisionShape3D = body.get_node("Collider")
	collider.shape = _barrel_shape
	body.visible = true
	var holder := MeshInstance3D.new()
	holder.name = "BarrelMesh"
	holder.mesh = _barrel_mesh
	holder.material_override = _barrel_material
	holder.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.add_child(holder)
	body.set_meta("barrel_holder", holder)

	body.global_position = pos
	body.basis = Basis.IDENTITY
	body.mass = 42.0
	body.linear_damp = 0.1
	body.angular_damp = 1.2
	body.physics_material_override = _phys[VoxelMaterials.METAL - 1]
	body.linear_velocity = impulse
	body.angular_velocity = Vector3(
		_rng.randf_range(-8.0, 8.0),
		_rng.randf_range(-8.0, 8.0),
		_rng.randf_range(-8.0, 8.0)
	)
	_activate(body)
	body.set_meta("barrel", true)
	body.set_meta("fuse", 2.4)


func _explode_barrel(body: RigidBody3D) -> void:
	var pos := body.global_position
	_barrel_explosions += 1
	_release(body)
	var scene := get_tree().current_scene
	if _world != null:
		var result := _world.destroy_sphere(pos, 2.4)
		if int(result["count"]) > 0:
			spawn_rubble(result["positions"], result["materials"], pos)
	BlastFX.spawn(scene, pos, "barrel")
	Sfx.play("barrel_blast", pos, 1.0, 0.9)
	_ignite(pos, 3.0)
	_shake(0.25)


# --- impacts -----------------------------------------------------------------

func _impact(body: RigidBody3D, speed: float) -> void:
	var pos := body.global_position
	var mat := int(body.get_meta("material", VoxelMaterials.CONCRETE))
	Sfx.impact(pos, speed, mat)
	_heavy_impacts += 1
	_heavy_impact_pos = pos
	if body.mass * speed * speed > 500.0:
		BlastFX.spawn_smoke(get_tree().current_scene, pos, 0.35)


## A heavy piece digs a small crater in what it lands on.
func _dent_ground(body: RigidBody3D, speed: float) -> void:
	if _world == null:
		return
	var pos := body.global_position + Vector3.DOWN * 0.2
	var radius := clampf(0.12 + float(body.mass) * speed * 0.00002, 0.12, 0.42)
	var hit_mat := _world.cell_material_at(pos)
	var result := _world.destroy_sphere(pos, radius)
	if int(result["count"]) > 0:
		FXUtil.grit(get_tree().current_scene, pos, 8)
		if hit_mat == VoxelMaterials.METAL:
			FXUtil.sparks(get_tree().current_scene, pos, Vector3.UP, 10, Color(1.0, 0.85, 0.45))


func shockwave(pos: Vector3, radius: float, strength: float) -> void:
	var radius_sq := radius * radius
	for body in _active:
		if not is_instance_valid(body):
			continue
		var offset: Vector3 = body.global_position - pos
		var dist_sq := offset.length_squared()
		if dist_sq > radius_sq or dist_sq < 0.0001:
			continue
		var falloff := 1.0 - sqrt(dist_sq) / radius
		if body.freeze:
			body.freeze = false
			body.set_meta("settled", false)
			body.set_meta("still", 0.0)
		body.sleeping = false
		body.apply_central_impulse(offset.normalized() * strength * falloff * body.mass)


func _ignite(pos: Vector3, radius: float) -> void:
	if _fire == null or not is_instance_valid(_fire):
		_fire = get_tree().get_first_node_in_group("fire_system")
	if _fire != null:
		_fire.call("ignite", pos, radius)


func _shake(amount: float) -> void:
	var player := get_tree().get_first_node_in_group("player")
	if player != null and player.has_method("add_trauma"):
		player.add_trauma(amount)


func reset_all() -> void:
	for body in _active.duplicate():
		if is_instance_valid(body):
			_release(body)
	_active.clear()
	_free.clear()
	for body in _bodies:
		if is_instance_valid(body):
			_free.append(body)
	_pending.clear()
	_live = 0
	_spawned_total = 0
	_split_total = 0
	_settled_total = 0
	_rubble_made = 0
	_barrel_explosions = 0
	_impact_timer = 0.0


func live_count() -> int:
	return _live


func spawned_count() -> int:
	return _spawned_total


func split_count() -> int:
	return _split_total


func settled_count() -> int:
	return _settled_total


func rubble_made() -> int:
	return _rubble_made


func barrel_explosions() -> int:
	return _barrel_explosions
