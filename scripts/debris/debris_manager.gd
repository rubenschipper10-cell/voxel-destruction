extends Node3D

## Real rubble. Every piece is one rigid body with a convex collider built from
## its own cells, a mass from its material, its own friction and bounce, and a
## break pattern from its weak points. Heavy pieces knock cells loose where they
## land. A heap that settles merges into one still mesh and coarse colliders, so
## the rubble stays visible and costs almost no physics. All work runs under a
## hard budget of about 4 ms per frame, so a nuclear blast cannot lock the game.

const CELL := 0.5
const MAX_BODIES := 260
const PREWARM := 96
const MAX_CELLS := ChunkGrouping.MAX_CELLS
## A broken cell is no longer one block. Each cell turns into several small
## chunks, and the whole body stops at MAX_PIECES, so a big collapse cannot
## blow up the instance count. The physics body is still one convex hull made
## of the whole cells, so the rubble cost does not change.
const PIECES_PER_CELL := 4
const MAX_PIECES := 96
## Above this many live bodies the pieces drop to half. A nuke keeps all 260
## bodies alive at once, and that is the one time the extra pieces would show
## up in the frame. The look at close range is unchanged.
const PIECE_LOD_BODIES := 140
const HEAP_PER_CELL := 2
const SPAWN_PER_FRAME := 10
const SPAWN_BUDGET_USEC := 1200
const FRAME_BUDGET_USEC := 700
const CHECK_SLICE_MIN := 16
const CHECK_SLICE_MAX := 72

const SPLIT_BUDGET := 1
const SPLIT_MIN_CELLS := 4
## A slab bigger than this keeps its shape on the first hit and breaks on the
## next one. Splitting a 140-cell piece costs far more than the frame can pay.
const SPLIT_MAX_CELLS := 40
const IMPACT_MIN_SPEED := 3.2
const IMPACT_SPEED_DROP := 2.4
const IMPACT_MAX := 8
const GRIT_BUDGET := 1
const WORLD_HIT_BUDGET := 1
const WORLD_HIT_MOMENTUM := 3500.0
const WORLD_HIT_GAP_MS := 150

const SETTLE_SPEED := 0.55
const SETTLE_SPIN := 1.4
const SETTLE_TIME := 0.24
const MERGE_MAX_CELLS := 16
const HEAP_CELL_CAP := 5000
## One coarse box per merged piece makes a resting heap solid, so later rubble
## lands on the pile instead of sinking through the picture. The cap keeps the
## static heap body small; after it, pieces stay visual only.
const HEAP_SHAPES_MAX := 420
const MAX_GLOWS := 10

## Mass in kg per m3, per material.
const DENSITY_KG := [1.0, 2300.0, 1800.0, 550.0, 2500.0, 7800.0, 2100.0]

## Slide, bounce, drag and roll per material. Concrete grips and stops dead;
## wood slides and tumbles; glass skitters; metal lands with a clang and rolls.
const FRICTION := [1.0, 1.0, 0.94, 0.60, 0.26, 0.52, 0.90]
const BOUNCE := [0.0, 0.02, 0.02, 0.18, 0.34, 0.22, 0.02]
const LINEAR_DAMP := [0.0, 0.06, 0.05, 0.14, 0.10, 0.06, 0.06]
const ANGULAR_DAMP := [0.0, 0.55, 0.5, 0.85, 1.05, 0.6, 0.5]

## Speed at which a piece gives way, per material. Glass cracks at a tap,
## concrete needs a real drop.
const BREAK_SPEED := [99.0, 6.6, 5.6, 4.0, 2.3, 8.0, 5.4]

var _world: VoxelWorld
var _collapse: Node
var _fire: Node
var _bodies: Array[RigidBody3D] = []
var _active: Array[RigidBody3D] = []
var _free: Array[RigidBody3D] = []
var _pending: Array[Dictionary] = []
var _cursor := 0
var _rng := RandomNumberGenerator.new()
var _piece: ArrayMesh
var _materials: Array[StandardMaterial3D] = []
var _phys: Array[PhysicsMaterial] = []
var _glow_material: StandardMaterial3D
var _glows: Array[MeshInstance3D] = []
var _barrel_material: StandardMaterial3D
var _barrel_mesh: CylinderMesh
var _barrel_shape: CylinderShape3D

var _heap_static: StaticBody3D
var _rough_mmi: MultiMeshInstance3D
var _smooth_mmi: MultiMeshInstance3D
var _rough_mm: MultiMesh
var _smooth_mm: MultiMesh
var _rough_used := 0
var _smooth_used := 0
var _heap_cells := 0
var _heap_shapes: Array[CollisionShape3D] = []
var _heap_merged := 0

## The piece transforms of the body spawned most recently. Only filled when a
## test asks for it, because a MultiMesh cannot be read back headless.
var record_pieces := false
var _last_pieces: Array[Transform3D] = []
var _spawned_total := 0
var _split_total := 0
var _settled_total := 0
var _rubble_made := 0
var _live := 0
var _barrel_explosions := 0
var _heavy_impacts := 0
var _heavy_impact_pos := Vector3.ZERO
var _impacts := 0
var _dust_puffs := 0
var _fx_this_frame := 0
var _spawn_frame := -1
var _last_impact_msec := 0
var _silence_msec := 0
var _idle_since := 0
var _hushed := false
var _splits := 0
var _grit := 0
var _world_hits := 0
var _last_world_hit := -10000
var _worst_usec := 0
## Worst time the spawn pass spent building bodies and their small pieces.
var _worst_spawn_usec := 0
var _slow_reported := false
var _op := "check"
var _worst_op := "check"
var _worst_impact_usec := 0
var _worst_split_usec := 0
var _slow_prints := 0
var _merge_queue: Array[RigidBody3D] = []


func _ready() -> void:
	add_to_group("debris_manager")
	_rng.randomize()
	_piece = _make_piece_mesh()

	for id in range(1, VoxelMaterials.COUNT):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(1.0, 1.0, 1.0)
		mat.vertex_color_use_as_albedo = true
		mat.roughness = VoxelMaterials.ROUGHNESS[id]
		mat.metallic = VoxelMaterials.METALLIC[id]
		mat.uv1_triplanar = true
		mat.albedo_texture = VoxelTextures.flat(id)
		_materials.append(mat)

		var phys := PhysicsMaterial.new()
		phys.friction = FRICTION[id]
		phys.bounce = BOUNCE[id]
		_phys.append(phys)

	_glow_material = StandardMaterial3D.new()
	_glow_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_glow_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_glow_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_glow_material.albedo_color = Color(1.0, 0.42, 0.10, 0.50)
	_glow_material.emission_enabled = true
	_glow_material.emission = Color(1.0, 0.38, 0.08)
	_glow_material.emission_energy_multiplier = 2.6
	_glow_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_glow_material.disable_receive_shadows = true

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

	_build_heap()

	for i in PREWARM:
		var body := _make_body()
		_bodies.append(body)
		_free.append(body)

	_world = get_tree().get_first_node_in_group("voxel_world") as VoxelWorld
	if _world != null:
		_world.barrel_loose.connect(_on_barrel_loose)
	_collapse = get_tree().current_scene.get_node_or_null("Collapse")


func _process(_delta: float) -> void:
	var started := Time.get_ticks_usec()
	# Merging a resting piece is the one heavy step left. It runs here, at most
	# two pieces a frame, so the physics loop never pays for it.
	var merged := 0
	_op = "merge"
	while not _merge_queue.is_empty() and merged < 1:
		if Time.get_ticks_usec() - started > SPAWN_BUDGET_USEC:
			break
		var resting: RigidBody3D = _merge_queue.pop_front()
		if is_instance_valid(resting) and bool(resting.get_meta("settled", false)):
			_merge_to_heap(resting)
		merged += 1
	if _pending.is_empty():
		var only_merge := Time.get_ticks_usec() - started
		if only_merge > _worst_usec:
			_worst_usec = only_merge
		return
	var spawn_start := Time.get_ticks_usec()
	var made := 0
	_op = "spawn"
	while not _pending.is_empty() and made < SPAWN_PER_FRAME:
		if Time.get_ticks_usec() - started > SPAWN_BUDGET_USEC:
			break
		var item: Dictionary = _pending.pop_front()
		var body := _spawn_group(item["group"], item.get("basis", Basis.IDENTITY), item["pos"],
			float(item["push"]), item["origin"], float(item.get("lean", 0.0)),
			float(item.get("hold", 0.0)), item.get("dir", Vector3.ZERO), float(item.get("power", 1.0)))
		if body != null:
			if item.has("vel"):
				body.linear_velocity = item["vel"]
				body.angular_velocity = item.get("spin", Vector3.ZERO)
			if item.has("kick"):
				body.apply_central_impulse(item["kick"] * body.mass)
		made += 1
	_worst_spawn_usec = maxi(_worst_spawn_usec, Time.get_ticks_usec() - spawn_start)
	var used := Time.get_ticks_usec() - started
	if used > _worst_usec:
		_worst_usec = used
		_worst_op = _op


func _physics_process(_delta: float) -> void:
	var started := Time.get_ticks_usec()
	_impacts = 0
	_splits = 0
	_grit = 0
	_dust_puffs = 0
	_fx_this_frame = 0
	_world_hits = 0
	_heavy_impacts = 0
	_op = "check"
	var now := Time.get_ticks_msec()
	var count := _active.size()
	if count > 0:
		var slice := clampi(int(float(count) / 6.0) + 12, CHECK_SLICE_MIN, CHECK_SLICE_MAX)
		var done := 0
		while done < slice and not _active.is_empty():
			if _cursor >= _active.size():
				_cursor = 0
			var body: RigidBody3D = _active[_cursor]
			if not is_instance_valid(body):
				_active.remove_at(_cursor)
				continue
			var body_start := Time.get_ticks_usec()
			_op = "check"
			if _check_body(body, now):
				_active.remove_at(_cursor)
			else:
				_cursor += 1
			done += 1
			if Time.get_ticks_usec() - started > FRAME_BUDGET_USEC:
				break
	if _heavy_impacts >= 4:
		Sfx.rubble_burst(_heavy_impact_pos, _heavy_impacts)
	_update_silence(now)
	var used := Time.get_ticks_usec() - started
	if used > _worst_usec:
		_worst_usec = used
		_worst_op = _op


# --- spawning ----------------------------------------------------------------

## Rubble thrown out of a blast. Groups the removed cells into exact pieces.
func spawn_rubble(positions: Array[Vector3], materials: PackedByteArray, origin: Vector3, power := 1.0) -> void:
	var keys: Array[Vector3i] = []
	for p in positions:
		keys.append(Vector3i(int(floor(p.x / CELL)), int(floor(p.y / CELL)), int(floor(p.z / CELL))))
	var groups := ChunkGrouping.group(keys, materials)
	_rubble_made += groups.size()
	_queue_groups(groups, origin, 1.0, Basis.IDENTITY, Vector3.ZERO, 0.0, 0.0, power)


## Nuke rubble: a big flat list, cut into small groups with no flood fill. The
## nuke sends thousands of cells, so the cheap path is what keeps its stages
## inside the frame. The pieces still keep their own cells and real mass.
func spawn_rubble_fast(positions: Array[Vector3], materials: PackedByteArray, origin: Vector3, power := 1.0) -> void:
	var count := positions.size()
	if count <= 0:
		return
	var groups: Array[Dictionary] = []
	var i := 0
	while i < count:
		var last := mini(i + 24, count)
		var slice: Array[Vector3i] = []
		var lo := Vector3i(999999, 999999, 999999)
		var hi := Vector3i(-999999, -999999, -999999)
		for k in range(i, last):
			var p: Vector3 = positions[k]
			var cell := Vector3i(int(floor(p.x / CELL)), int(floor(p.y / CELL)), int(floor(p.z / CELL)))
			slice.append(cell)
			lo = Vector3i(mini(lo.x, cell.x), mini(lo.y, cell.y), mini(lo.z, cell.z))
			hi = Vector3i(maxi(hi.x, cell.x), maxi(hi.y, cell.y), maxi(hi.z, cell.z))
		var size := Vector3(hi - lo + Vector3i.ONE) * CELL
		var group_center := Vector3(lo) * CELL + size * 0.5
		var mat := int(materials[i]) if i < materials.size() else VoxelMaterials.CONCRETE
		groups.append({
			"center": group_center,
			"size": size,
			"material": clampi(mat, 1, VoxelMaterials.COUNT - 1),
			"count": slice.size(),
			"cells": slice,
		})
		i = last
	_rubble_made += groups.size()
	_queue_groups(groups, origin, 1.0, Basis.IDENTITY, Vector3.ZERO, 0.0, 0.0, power)


## Falling chunks from a collapse. A lean tilt (radians) and a hold time make
## the part above a cut lean towards the hole before gravity takes it.
func spawn_chunks(groups: Array, lean_dir := Vector3.ZERO, hold := 0.0) -> void:
	var lean := 0.0
	if lean_dir.length_squared() > 0.0001 and lean_dir.is_finite():
		lean = clampf(0.045 + _rng.randf() * 0.05, 0.0, 0.10)
	# The first piece of a cut is built right here, so it already has velocity
	# when the next frame starts. One per frame at most: the rest stay budgeted.
	var frame := Engine.get_process_frames()
	if not groups.is_empty() and frame != _spawn_frame:
		_spawn_frame = frame
		var first: Dictionary = groups[0]
		var center := Vector3(first.get("center", Vector3.ZERO))
		_spawn_group(first, Basis.IDENTITY, center, 0.0, Vector3.ZERO, lean, 0.0, lean_dir)
		groups = groups.slice(1)
	_queue_groups(groups, Vector3.ZERO, 0.0, Basis.IDENTITY, lean_dir, lean, hold)


func _queue_groups(groups: Array, origin: Vector3, push: float, basis: Basis, lean_dir: Vector3, lean: float, hold: float, power := 1.0) -> void:
	if groups.is_empty():
		return
	# Every group gets a body. The old code skipped every n-th group for a
	# big fall, so a large collapse silently lost half of its rubble. The
	# per-frame spawn budget already spreads the work; the queue is cheap.
	var i := 0
	while i < groups.size():
		var group: Dictionary = groups[i]
		var subs: Array = []
		if int(group["count"]) > MAX_CELLS:
			subs = ChunkGrouping.split(group, int(ceil(float(group["count"]) / float(MAX_CELLS))))
		if subs.is_empty():
			subs = [group]
		for sub in subs:
			_pending.append({
				"group": sub,
				"origin": origin,
				"push": push,
				"basis": basis,
				"pos": sub["center"],
				"lean": lean,
				"hold": hold,
				"dir": lean_dir,
				"power": power,
			})
		i += 1


func _spawn_group(group: Dictionary, basis: Basis, pos: Vector3, push: float, origin: Vector3, lean: float, hold: float, lean_dir := Vector3.ZERO, power := 1.0) -> RigidBody3D:
	var body := _take_body()
	_drop_extras(body)
	var size: Vector3 = group["size"]
	var mat := clampi(int(group["material"]), 1, VoxelMaterials.COUNT - 1)
	var cells: Array = group["cells"]
	var geom_center: Vector3 = group.get("center", pos)
	var cache: Array = body.get_meta("cache", [])
	if cache.is_empty():
		cache = [body.get_node("Mesh"), body.get_node("Collider"), body.get_meta("convex")]
		body.set_meta("cache", cache)
	var mesh: MultiMeshInstance3D = cache[0]
	var collider: CollisionShape3D = cache[1]
	var shape: ConvexPolygonShape3D = cache[2]
	collider.shape = shape

	var total := mini(cells.size(), MAX_CELLS)
	var mm: MultiMesh = mesh.multimesh
	mm.visible_instance_count = 0
	# The collider still follows the whole cells. The small chunks are only the
	# picture, so the physics shape, the mass and the cost stay as they were.
	var pts := PackedVector3Array()
	pts.resize(total * 8)
	var pi := 0
	for i in total:
		var cell: Vector3i = cells[i]
		var offset := Vector3(cell) * CELL + Vector3.ONE * (CELL * 0.5) - geom_center
		var hx := CELL * 0.5 - 0.004
		for corner in 8:
			pts[pi] = offset + Vector3(
				hx if (corner & 1) != 0 else -hx,
				hx if (corner & 2) != 0 else -hx,
				hx if (corner & 4) != 0 else -hx
			)
			pi += 1
	var per_cell := _pieces_per_cell(total)
	var pieces: Array[Transform3D] = []
	var record := record_pieces
	var idx := 0
	for i in total:
		var cell: Vector3i = cells[i]
		var centre := Vector3(cell) * CELL + Vector3.ONE * (CELL * 0.5) - geom_center
		for k in per_cell:
			if idx >= MAX_PIECES:
				break
			var piece := _piece_in(centre, Basis.IDENTITY, mat)
			mm.set_instance_transform(idx, piece)
			mm.set_instance_color(idx, _piece_color(mat, idx * 131 + cell.x * 31 + cell.y * 977 + cell.z * 13007))
			if record:
				pieces.append(piece)
			idx += 1
	mm.visible_instance_count = idx
	if record:
		_last_pieces = pieces
	mm.custom_aabb = AABB(-size * 0.5 - Vector3.ONE * 0.3, size + Vector3.ONE * 0.6)
	mesh.material_override = _material_for(mat)
	shape.points = pts

	body.global_position = pos
	body.basis = basis
	if lean > 0.0 and lean_dir.is_finite() and lean_dir.length_squared() > 0.0001:
		var axis := Vector3.UP.cross(lean_dir.normalized())
		if axis.length_squared() < 0.001:
			axis = Vector3.RIGHT
		axis = axis.normalized()
		var pivot := pos - Vector3(0.0, size.y * 0.5, 0.0)
		if axis.is_finite() and is_finite(lean) and basis.is_finite():
			body.global_position = pivot + (pos - pivot).rotated(axis, lean)
			body.basis = Basis(axis, lean) * basis

	var volume := float(cells.size()) * CELL * CELL * CELL
	# Heavier pieces carry more momentum into the floor below, so a falling
	# slab can break what it lands on instead of resting on it.
	body.mass = clampf(volume * DENSITY_KG[mat] * 0.04, 6.0, 1200.0)
	body.linear_damp = LINEAR_DAMP[mat]
	body.angular_damp = ANGULAR_DAMP[mat]
	body.physics_material_override = _phys[mat - 1]
	body.linear_velocity = Vector3.ZERO
	body.angular_velocity = Vector3.ZERO

	if push > 0.0:
		var dir: Vector3 = geom_center - origin
		if dir.length_squared() < 0.001:
			dir = Vector3.UP
		dir = dir.normalized()
		# Bigger charges throw harder: the same piece from a nuke clears far
		# more ground than from a grenade. The cap stops tunnelling.
		var punch := clampf(power, 0.55, 3.2)
		body.linear_velocity = (dir * _rng.randf_range(3.0, 9.5) + Vector3.UP * _rng.randf_range(1.0, 4.5)) * punch
		if body.linear_velocity.length() > 30.0:
			body.linear_velocity = body.linear_velocity.normalized() * 30.0
		var spin := (4.5 if mat == VoxelMaterials.WOOD else (6.5 if mat == VoxelMaterials.GLASS else 2.4)) * clampf(punch, 0.7, 2.0)
		body.angular_velocity = Vector3(
			_rng.randf_range(-spin, spin),
			_rng.randf_range(-spin, spin),
			_rng.randf_range(-spin, spin)
		)

	if push <= 0.0 and hold <= 0.0:
		# A collapsing piece has already given way. One small downward step
		# makes it move on the very next frame instead of waiting for gravity.
		body.linear_velocity = Vector3(0.0, -0.8, 0.0)
	body.set_meta("cells", cells)
	body.set_meta("size", size)
	body.set_meta("material", mat)
	body.set_meta("group_center", geom_center)
	body.set_meta("still", 0.0)
	body.set_meta("settled", false)
	body.set_meta("last_speed", body.linear_velocity.length())
	body.set_meta("tick", Time.get_ticks_msec())
	_activate(body)
	if hold > 0.0:
		body.freeze = true
		body.sleeping = true
		body.set_meta("hold_until", Time.get_ticks_msec() + int(hold * 1000.0))
	if push > 0.0:
		_add_hot_glow(body, size, cells.size())
	# A trail on the big pieces only: a particle system per body is not free,
	# and the dust that matters is the one on the pieces the eye follows. A
	# collapsing slab gets one too, because that is what the eye follows next.
	if total >= 8 and _spawned_total % 3 == 0:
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
	body.remove_meta("hold_until")
	_active.append(body)
	_live += 1


func _release(body: RigidBody3D) -> void:
	var was_active := bool(body.get_meta("active", false))
	_drop_extras(body)
	body.set_meta("active", false)
	body.set_meta("settled", false)
	body.freeze = true
	body.sleeping = true
	body.visible = false
	body.linear_velocity = Vector3.ZERO
	body.angular_velocity = Vector3.ZERO
	body.remove_meta("barrel")
	body.remove_meta("fuse")
	body.remove_meta("hold_until")
	body.set_meta("cells", [])
	if not _free.has(body):
		_free.append(body)
	if was_active:
		_live = maxi(0, _live - 1)


func _drop_extras(body: RigidBody3D) -> void:
	if body.has_meta("barrel_holder"):
		var holder = body.get_meta("barrel_holder")
		if is_instance_valid(holder):
			holder.queue_free()
		body.remove_meta("barrel_holder")
	if body.has_meta("glow"):
		var glow = body.get_meta("glow")
		if is_instance_valid(glow):
			glow.queue_free()
		body.remove_meta("glow")
	var mesh: MultiMeshInstance3D = body.get_node_or_null("Mesh")
	if mesh != null and mesh.multimesh != null:
		mesh.multimesh.visible_instance_count = 0


func _make_body() -> RigidBody3D:
	var body := RigidBody3D.new()
	body.name = "Rubble"
	body.collision_layer = 4
	body.collision_mask = 1 | 4
	body.can_sleep = true
	body.sleeping = true
	body.freeze = true
	body.continuous_cd = false
	body.contact_monitor = false
	body.max_contacts_reported = 0

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _piece
	mm.instance_count = MAX_PIECES
	mm.visible_instance_count = 0
	mm.custom_aabb = AABB(Vector3.ONE * -6.0, Vector3.ONE * 12.0)
	var mesh := MultiMeshInstance3D.new()
	mesh.name = "Mesh"
	mesh.multimesh = mm
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.add_child(mesh)

	# One convex shape per body, rebuilt from the cells of each piece.
	var shape := ConvexPolygonShape3D.new()
	var seed := PackedVector3Array()
	seed.resize(8)
	for corner in 8:
		seed[corner] = Vector3(
			CELL * 0.5 if (corner & 1) != 0 else -CELL * 0.5,
			CELL * 0.5 if (corner & 2) != 0 else -CELL * 0.5,
			CELL * 0.5 if (corner & 4) != 0 else -CELL * 0.5
		)
	shape.points = seed
	var collider := CollisionShape3D.new()
	collider.name = "Collider"
	collider.shape = shape
	body.add_child(collider)

	body.visible = false
	body.set_meta("convex", shape)
	body.set_meta("active", false)
	body.set_meta("settled", false)
	add_child(body)
	return body


func _material_for(material_id: int) -> StandardMaterial3D:
	return _materials[clampi(material_id - 1, 0, _materials.size() - 1)]


# --- small pieces ------------------------------------------------------------

## Pieces per cell, under the body cap. A 28 cell slab gets three pieces a
## cell; a single loose cell gets four. Never more than MAX_PIECES in total.
func _pieces_per_cell(cells: int) -> int:
	if cells <= 0:
		return 0
	var per := clampi(MAX_PIECES / cells, 1, PIECES_PER_CELL)
	if _live > PIECE_LOD_BODIES:
		per = maxi(2, per / 2)
	return per


## One irregular chunk of about 1 m, used by every piece. Six faces, each made
## of four triangles around a pushed in centre, and jittered corners: enough to
## catch the light like a broken rock and never read as a cube.
func _make_piece_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h := 0.5
	var corners: Array[Vector3] = []
	for c in 8:
		corners.append(Vector3(
			h if (c & 1) != 0 else -h,
			h if (c & 2) != 0 else -h,
			h if (c & 4) != 0 else -h
		) + Vector3(
			_rng.randf_range(-0.06, 0.06),
			_rng.randf_range(-0.06, 0.06),
			_rng.randf_range(-0.06, 0.06)
		))
	# Counter-clockwise from outside, so the generated normals point out.
	var faces := [
		[1, 3, 7, 5], [0, 4, 6, 2], [2, 6, 7, 3],
		[0, 1, 5, 4], [4, 5, 7, 6], [0, 2, 3, 1],
	]
	for f in faces:
		var a: Vector3 = corners[f[0]]
		var b: Vector3 = corners[f[1]]
		var c: Vector3 = corners[f[2]]
		var d: Vector3 = corners[f[3]]
		var mid := (a + b + c + d) * 0.25
		var centre := mid - mid.normalized() * _rng.randf_range(0.02, 0.11)
		for tri in [[a, b, centre], [b, c, centre], [c, d, centre], [d, a, centre]]:
			var p0: Vector3 = tri[0]
			var p1: Vector3 = tri[1]
			var p2: Vector3 = tri[2]
			var n := (p1 - p0).cross(p2 - p0).normalized()
			for p in [p0, p1, p2]:
				st.set_normal(n)
				st.add_vertex(p)
	return st.commit()


## One piece inside a cell: a random turn, a random small scale, and a shape
## that is never the same twice. The piece stays inside the cell's box, so the
## convex collider still covers the picture. This runs once for every piece of
## every body, so the calls are kept flat: a collapse must not pay for style.
func _piece_in(origin: Vector3, frame: Basis, mat: int) -> Transform3D:
	var axis := Vector3(_rng.randf() * 2.0 - 1.0, _rng.randf() * 2.0 - 1.0, _rng.randf() * 2.0 - 1.0)
	if axis.length_squared() < 0.001:
		axis = Vector3.UP
	# 0 is a chunky chip, 1 a flat shard, 2 a long splinter. Glass comes off in
	# shards and wood in splinters, so the pile reads as the material it was.
	var style := 0
	if mat == VoxelMaterials.GLASS:
		style = 1
	elif mat == VoxelMaterials.WOOD:
		style = 2 if _rng.randf() < 0.65 else 0
	else:
		var pick := _rng.randf()
		style = 0 if pick < 0.55 else (1 if pick < 0.80 else 2)
	var s := CELL * (0.58 + _rng.randf() * 0.16)
	var sx := s
	var sy := s
	var sz := s
	if style == 1:
		sx = s * 1.20
		sy = s * (0.20 + _rng.randf() * 0.18)
		sz = s * (0.70 + _rng.randf() * 0.40)
	elif style == 2:
		sx = s * (0.30 + _rng.randf() * 0.18)
		sy = s * (0.95 + _rng.randf() * 0.30)
		sz = s * (0.30 + _rng.randf() * 0.18)
	# Turn first, then squash: one matrix multiply per piece.
	var spin := Basis(axis.normalized(), _rng.randf() * TAU)
	var basis := spin * Basis(Vector3(sx, 0.0, 0.0), Vector3(0.0, sy, 0.0), Vector3(0.0, 0.0, sz))
	# The piece must stay inside its own cell box, or a settled chunk pokes
	# through the collider and sinks into the road. Measure the turned box on
	# each axis and put it in the room that is left.
	var hx := sx * 0.5
	var hy := sy * 0.5
	var hz := sz * 0.5
	var ext := Vector3(
		absf(spin.x.x) * hx + absf(spin.y.x) * hy + absf(spin.z.x) * hz,
		absf(spin.x.y) * hx + absf(spin.y.y) * hy + absf(spin.z.y) * hz,
		absf(spin.x.z) * hx + absf(spin.y.z) * hy + absf(spin.z.z) * hz
	)
	var room := Vector3(
		maxf(0.0, CELL * 0.5 - ext.x),
		maxf(0.0, CELL * 0.5 - ext.y),
		maxf(0.0, CELL * 0.5 - ext.z)
	)
	var offset := Vector3(_rng.randf() * 2.0 - 1.0, _rng.randf() * 2.0 - 1.0, _rng.randf() * 2.0 - 1.0) * room
	return Transform3D(frame * basis, origin + frame * offset)


## The piece colour with a solid alpha. The alpha channel of the voxel cells
## holds the material code; the rubble material is opaque, so keep it at 1.
func _piece_color(mat: int, h: int) -> Color:
	var c := VoxelMaterials.instance_color(mat, h)
	c.a = 1.0
	return c


## The hard cap on drawn pieces for one body.
func max_pieces() -> int:
	return MAX_PIECES


## Test hook: the pieces of the last spawned body, with their own rotation and
## scale. The transforms are the ones written into the MultiMesh.
func body_pieces() -> Array[Transform3D]:
	return _last_pieces.duplicate()


# --- per-body check ----------------------------------------------------------

func _check_body(body: RigidBody3D, now: int) -> bool:
	if not bool(body.get_meta("active", false)):
		return true
	var finished := bool(body.get_meta("settled", false))
	var last_tick := int(body.get_meta("tick", now))
	body.set_meta("tick", now)
	if finished:
		return false
	var step := clampf(float(now - last_tick) / 1000.0, 0.016, 0.34)

	var bp := body.global_position
	if not bp.is_finite():
		_release(body)
		return true

	if body.freeze:
		if now >= int(body.get_meta("hold_until", 0)):
			body.freeze = false
			body.sleeping = false
			body.set_meta("last_speed", 0.0)
		return false

	var speed := body.linear_velocity.length()
	var spin := body.angular_velocity.length()

	if body.has_meta("barrel"):
		_op = "barrel"
		var fuse := float(body.get_meta("fuse")) - step
		body.set_meta("fuse", fuse)
		if fuse <= 0.0 or (speed < 1.0 and fuse < 2.0):
			_explode_barrel(body)
			return true

	var last := float(body.get_meta("last_speed", speed))
	if speed < last - IMPACT_SPEED_DROP and last > IMPACT_MIN_SPEED and _impacts < IMPACT_MAX:
		_impacts += 1
		_impact(body, last)
		if speed < last and _splits < SPLIT_BUDGET and _can_split(body, last):
			_splits += 1
			_op = "split"
			_split_body(body, last)
			return true
	body.set_meta("last_speed", speed)

	if speed < SETTLE_SPEED and spin < SETTLE_SPIN:
		var still := float(body.get_meta("still", 0.0)) + step
		body.set_meta("still", still)
		if still >= SETTLE_TIME:
			_op = "settle"
			return _settle(body)
	else:
		body.set_meta("still", 0.0)
	return false


func _can_split(body: RigidBody3D, speed: float) -> bool:
	var cells: Array = body.get_meta("cells", [])
	if cells.size() < SPLIT_MIN_CELLS or cells.size() > SPLIT_MAX_CELLS:
		return false
	var mat := int(body.get_meta("material", VoxelMaterials.CONCRETE))
	return speed >= BREAK_SPEED[clampi(mat, 1, VoxelMaterials.COUNT - 1)]


# --- breaking again ----------------------------------------------------------

## A hard landing breaks the piece by its own weak points. The children keep
## the parent's rotation and place, so the break reads as the same slab coming
## apart; glass gets an extra scatter kick.
func _split_body(body: RigidBody3D, speed: float) -> void:
	var split_start := Time.get_ticks_usec()
	var cells: Array = body.get_meta("cells", [])
	if cells.size() < 4:
		return
	var mat := int(body.get_meta("material", VoxelMaterials.CONCRETE))
	var size: Vector3 = body.get_meta("size", Vector3.ONE * CELL)
	var group := {
		"cells": cells.duplicate(),
		"material": mat,
		"size": size,
		"count": cells.size(),
		"center": body.get_meta("group_center", body.global_position),
	}
	var parts := clampi(int(ceil(float(cells.size()) / 6.0)), 2, 6)
	var pieces := ChunkGrouping.weak_split(group, parts)
	if pieces.size() < 2:
		return
	var xf := body.global_transform
	var group_center: Vector3 = body.get_meta("group_center", body.global_position)
	var parent_pos := body.global_position
	var velocity := body.linear_velocity * 0.8
	var spin := body.angular_velocity * 0.7
	var scatter := 2.2 if mat == VoxelMaterials.GLASS else 1.0
	_split_total += pieces.size() - 1
	_release(body)
	# Children go through the same budgeted spawn queue as everything else, so
	# a shatter cannot spend the whole frame building convex bodies.
	for piece in pieces:
		var child_pos: Vector3 = xf * (Vector3(piece["center"]) - group_center)
		var away := child_pos - parent_pos
		var kick := Vector3.ZERO
		if away.length_squared() > 0.0001:
			kick = away.normalized() * clampf(speed * 0.10, 0.4, 2.4)
		_pending.append({
			"group": piece,
			"origin": Vector3.ZERO,
			"push": 0.0,
			"basis": xf.basis,
			"pos": child_pos,
			"lean": 0.0,
			"hold": 0.0,
			"dir": Vector3.ZERO,
			"vel": velocity + Vector3(
				_rng.randf_range(-1.6, 1.6), _rng.randf_range(0.0, 1.4), _rng.randf_range(-1.6, 1.6)
			) * scatter,
			"spin": spin + Vector3(
				_rng.randf_range(-4.0, 4.0), _rng.randf_range(-4.0, 4.0), _rng.randf_range(-4.0, 4.0)
			) * scatter,
			"kick": kick,
		})
	_worst_split_usec = maxi(_worst_split_usec, Time.get_ticks_usec() - split_start)


# --- impacts -----------------------------------------------------------------

func _impact(body: RigidBody3D, speed: float) -> void:
	var impact_start := Time.get_ticks_usec()
	_op = "impact"
	var pos := body.global_position
	var mat := int(body.get_meta("material", VoxelMaterials.CONCRETE))
	Sfx.impact(pos, speed, mat)
	_last_impact_msec = Time.get_ticks_msec()
	_silence_msec = 0
	_hushed = false
	_idle_since = 0
	_heavy_impacts += 1
	_heavy_impact_pos = pos
	# A heavy slab or beam hitting the ground is a shake source of its own.
	if speed > 6.0 and body.mass > 20.0:
		var amt := clampf(0.08 + speed * 0.012, 0.08, 0.30) * clampf(sqrt(body.mass / 60.0), 0.5, 1.5)
		_shake(amt, pos)
	# One landing effect a frame at most: a pile that lands together must not
	# build a dozen particle systems in one physics step. Skip the cosmetic
	# build while the frame is already slow, so a collapse never pays for new
	# systems while it is the reason the frame is slow.
	if Engine.get_frames_per_second() >= 45.0 and _fx_this_frame < 1:
		if mat == VoxelMaterials.METAL and speed > 5.5:
			_fx_this_frame += 1
			FXUtil.sparks(get_tree().current_scene, pos, Vector3.UP, 6 + int(minf(speed, 10.0)), Color(1.0, 0.86, 0.50))
		elif speed > 6.0 and body.mass > 12.0:
			_fx_this_frame += 1
			_dust_puffs += 1
			BlastFX.spawn_landing_dust(get_tree().current_scene, pos, speed, body.mass)
		elif speed > 4.2 and _grit < GRIT_BUDGET:
			_fx_this_frame += 1
			_grit += 1
			FXUtil.grit(get_tree().current_scene, pos, 2 + int(minf(speed, 9.0)), VoxelMaterials.color_of(mat))
	_knock_cells(body, speed)
	_worst_impact_usec = maxi(_worst_impact_usec, Time.get_ticks_usec() - impact_start)


## A heavy landing pushes the cells around it loose and shoves nearby pieces.
func _knock_cells(body: RigidBody3D, speed: float) -> void:
	if _world == null or _world_hits >= WORLD_HIT_BUDGET:
		return
	var momentum := float(body.mass) * speed * speed
	if momentum < WORLD_HIT_MOMENTUM:
		return
	var now := Time.get_ticks_msec()
	if now - _last_world_hit < WORLD_HIT_GAP_MS:
		return
	var mat := int(body.get_meta("material", VoxelMaterials.CONCRETE))
	var size: Vector3 = body.get_meta("size", Vector3.ONE * CELL)
	var from := body.global_position
	var to := from - Vector3.UP * (size.y * 0.5 + 0.75)
	var query := PhysicsRayQueryParameters3D.create(from, to, 1, [body.get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return
	_world_hits += 1
	_last_world_hit = now
	var point: Vector3 = hit["position"]
	# A heavy piece bites a wider hole. A 900 kg slab at 15 m/s takes out about
	# a metre of floor; a small brick only chips it. The new hole feeds the
	# support map at once, so the crush can become another collapse.
	var radius := clampf(0.16 + pow(momentum, 0.34) * 0.012, 0.16, 0.90)
	_op = "world_hit"
	if _collapse != null:
		_collapse.call("defer_once")
	var result := _world.destroy_sphere(point - Vector3.UP * 0.06, radius)
	if int(result["count"]) <= 0:
		return
	shockwave(point, radius * 3.0, 2.0 + radius)
	var hit_mat := _world.cell_material_at(point - Vector3.UP * 0.06)
	if (mat == VoxelMaterials.METAL or hit_mat == VoxelMaterials.METAL) and _world_hits <= 1:
		FXUtil.sparks(get_tree().current_scene, point, Vector3.UP, 10, Color(1.0, 0.85, 0.45))


# --- settling and heap -------------------------------------------------------

## The debris layer is driven by impacts, so it goes quiet 0.9 s after the
## last impact, then fades in 0.35 s. A piece that keeps rolling in silence
## must not keep a rumble alive; a piece that keeps hitting the floor makes
## new impacts and resets the clock.
func _update_silence(now: int) -> void:
	if _last_impact_msec <= 0:
		return
	if now - _last_impact_msec < 900:
		_hushed = false
		return
	if _hushed:
		return
	_hushed = true
	Sfx.hush_debris(0.35)
	_silence_msec = now


func _settle(body: RigidBody3D) -> bool:
	var space := get_world_3d().direct_space_state
	var size: Vector3 = body.get_meta("size", Vector3.ONE * CELL)
	var from := body.global_position
	var query := PhysicsRayQueryParameters3D.create(
		from, from - Vector3.UP * (size.y * 0.5 + 0.6), 1 | 4, [body.get_rid()]
	)
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		body.set_meta("still", 0.0)
		return false
	var half := size * 0.5
	var b := body.global_basis
	var lowest := -(absf(b.x.y) * half.x + absf(b.y.y) * half.y + absf(b.z.y) * half.z)
	var target := float((hit["position"] as Vector3).y) + 0.004
	var delta := target - (body.global_position.y + lowest)
	if absf(delta) > 0.5:
		body.set_meta("still", 0.0)
		return false
	body.global_position.y += delta
	body.basis = _snap_basis(body.global_basis)
	body.linear_velocity = Vector3.ZERO
	body.angular_velocity = Vector3.ZERO
	body.freeze = true
	body.sleeping = true
	body.set_meta("settled", true)
	body.set_meta("still", 0.0)
	_settled_total += 1
	var cells: Array = body.get_meta("cells", [])
	if cells.size() <= MERGE_MAX_CELLS:
		_merge_queue.append(body)
	return false


## Merges a small resting piece into the shared heap mesh plus one static box,
## so the rubble stays where it fell and costs no physics.
func _merge_to_heap(body: RigidBody3D) -> bool:
	var merge_start := Time.get_ticks_usec()
	var cells: Array = body.get_meta("cells", [])
	if cells.is_empty() or _heap_cells + cells.size() > HEAP_CELL_CAP:
		return false
	var mat := int(body.get_meta("material", VoxelMaterials.CONCRETE))
	var size: Vector3 = body.get_meta("size", Vector3.ONE * CELL)
	var smooth := mat == VoxelMaterials.GLASS or mat == VoxelMaterials.METAL
	var mm: MultiMesh = _smooth_mm if smooth else _rough_mm
	var mmi: MultiMeshInstance3D = _smooth_mmi if smooth else _rough_mmi
	var base := _smooth_used if smooth else _rough_used
	var need := cells.size() * HEAP_PER_CELL
	if base + need > HEAP_CELL_CAP * HEAP_PER_CELL:
		return false
	# A 10000-slot buffer makes every instance write slow. The heap grows by
	# doubling, so a normal fight writes into a small buffer.
	if base + need > mm.instance_count:
		mm.instance_count = mini(HEAP_CELL_CAP * HEAP_PER_CELL, maxi(mm.instance_count * 2, base + need))
	# One coarse box per piece makes the heap solid without the cost of a
	# per-cell collider.
	var xf := body.global_transform
	var center: Vector3 = body.get_meta("group_center", body.global_position)
	var to_local := mmi.global_transform.affine_inverse()
	var idx := base
	for cell in cells:
		var offset: Vector3 = Vector3(cell) * CELL + Vector3.ONE * (CELL * 0.5) - center
		var cell_xf: Transform3D = xf * Transform3D(Basis.IDENTITY, offset)
		for k in HEAP_PER_CELL:
			if idx >= mm.instance_count:
				break
			mm.set_instance_transform(idx, to_local * _piece_in(cell_xf.origin, cell_xf.basis, mat))
			mm.set_instance_color(idx, _piece_color(mat, idx * 131 + cell.x * 31 + cell.y * 977 + cell.z * 13007))
			idx += 1
	mm.visible_instance_count = idx
	if smooth:
		_smooth_used = idx
	else:
		_rough_used = idx
	_heap_cells += cells.size()
	_heap_merged += 1
	# The heap used to be visual only, so fresh rubble fell through the pile.
	# One box per piece is cheap and makes the heap a real surface to land on.
	if _heap_shapes.size() < HEAP_SHAPES_MAX:
		var box := BoxShape3D.new()
		box.size = size
		var shape := CollisionShape3D.new()
		shape.name = "HeapShape"
		shape.shape = box
		shape.transform = _heap_static.global_transform.affine_inverse() * xf
		_heap_static.add_child(shape)
		_heap_shapes.append(shape)
	_release(body)
	# _release puts the body back in the free list; it must leave the active
	# list too, or a spawn can act on the same body twice in one frame.
	_active.erase(body)
	_cursor = mini(_cursor, maxi(0, _active.size() - 1))
	return true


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


func _build_heap() -> void:
	_heap_static = StaticBody3D.new()
	_heap_static.name = "RubbleHeap"
	_heap_static.collision_layer = 1
	_heap_static.collision_mask = 0
	add_child(_heap_static)

	var rough := StandardMaterial3D.new()
	rough.albedo_color = Color(1.0, 1.0, 1.0)
	rough.vertex_color_use_as_albedo = true
	rough.roughness = 0.88
	rough.metallic = 0.0
	rough.uv1_triplanar = true
	rough.albedo_texture = VoxelTextures.flat(VoxelMaterials.CONCRETE)
	var smooth := StandardMaterial3D.new()
	smooth.albedo_color = Color(1.0, 1.0, 1.0)
	smooth.vertex_color_use_as_albedo = true
	smooth.roughness = 0.32
	smooth.metallic = 0.65
	smooth.uv1_triplanar = true
	smooth.albedo_texture = VoxelTextures.flat(VoxelMaterials.METAL)

	_rough_mm = _heap_multimesh()
	_smooth_mm = _heap_multimesh()
	_rough_mmi = _heap_instance(_rough_mm, rough, "HeapRough")
	_smooth_mmi = _heap_instance(_smooth_mm, smooth, "HeapSmooth")


func _heap_multimesh() -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _piece
	mm.instance_count = 512
	mm.visible_instance_count = 0
	mm.custom_aabb = AABB(Vector3(-8.0, -4.0, -8.0), Vector3(150.0, 40.0, 150.0))
	return mm


func _heap_instance(mm: MultiMesh, mat: Material, node_name: String) -> MultiMeshInstance3D:
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(mmi)
	return mmi


func _clear_heap() -> void:
	for shape in _heap_shapes:
		if is_instance_valid(shape):
			if shape.get_parent() != null:
				shape.get_parent().remove_child(shape)
			shape.queue_free()
	_heap_shapes.clear()
	_rough_used = 0
	_smooth_used = 0
	_heap_cells = 0
	_heap_merged = 0
	if _rough_mm != null:
		_rough_mm.visible_instance_count = 0
	if _smooth_mm != null:
		_smooth_mm.visible_instance_count = 0


# --- hot chunks --------------------------------------------------------------

## One additive shell that fades, so a piece thrown out of a blast glows hot and
## cools down. At most ten alive at once.
func _add_hot_glow(body: RigidBody3D, size: Vector3, cells: int) -> void:
	var alive: Array[MeshInstance3D] = []
	for glow in _glows:
		if is_instance_valid(glow):
			alive.append(glow)
	_glows = alive
	if _glows.size() >= MAX_GLOWS:
		return
	var mesh := BoxMesh.new()
	mesh.size = size + Vector3.ONE * 0.05
	var mat := _glow_material.duplicate() as StandardMaterial3D
	var glow := MeshInstance3D.new()
	glow.name = "HotGlow"
	glow.mesh = mesh
	glow.material_override = mat
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	glow.add_to_group("transient_fx")
	body.add_child(glow)
	body.set_meta("glow", glow)
	_glows.append(glow)

	var light: OmniLight3D = null
	if cells >= 12:
		light = OmniLight3D.new()
		light.light_color = Color(1.0, 0.45, 0.14)
		light.light_energy = 1.6
		light.omni_range = 2.4
		light.shadow_enabled = false
		glow.add_child(light)

	var tween := glow.create_tween()
	tween.set_parallel(true)
	tween.tween_property(mat, "albedo_color:a", 0.0, 1.2)
	tween.tween_property(mat, "emission_energy_multiplier", 0.0, 1.4)
	if light != null:
		tween.tween_property(light, "light_energy", 0.0, 1.1)
	tween.chain().tween_callback(glow.queue_free)


# --- barrels -----------------------------------------------------------------

func _on_barrel_loose(pos: Vector3, impulse: Vector3) -> void:
	spawn_gas_barrel(pos, impulse)


func spawn_gas_barrel(pos: Vector3, impulse: Vector3) -> void:
	var body := _take_body()
	_drop_extras(body)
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
	body.set_meta("group_center", pos)
	body.set_meta("material", VoxelMaterials.METAL)
	body.set_meta("tick", Time.get_ticks_msec())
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
			spawn_rubble_fast(result["positions"], result["materials"], pos)
	# The visual is one frame later: a barrel must not put a whole blast's
	# worth of particles into the same frame as its carve and rubble.
	var tree := get_tree()
	if tree != null and scene != null:
		tree.create_timer(0.02).timeout.connect(func() -> void:
			if is_instance_valid(scene):
				BlastFX.spawn(scene, pos, "barrel")
		)
	Sfx.play("barrel_blast", pos, 1.0, 0.9)
	_ignite(pos, 3.0)
	_shake(0.10, pos)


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
			if bool(body.get_meta("settled", false)):
				continue
			body.freeze = false
		body.sleeping = false
		body.apply_central_impulse(offset.normalized() * strength * falloff * body.mass)


var _pulled_total := 0
var _pulled_ids := {}
var _pulled_first := {}
var _pulled_inward_ids := {}
var _pulled_centre := Vector3.ZERO


## A gravity well drags live bodies toward a point. Settled heaps stay put.
## pulled_total() counts unique bodies, not one body on every tick.
func pull(pos: Vector3, radius: float, strength: float) -> int:
	if radius <= 0.0 or strength <= 0.0:
		return 0
	_pulled_centre = pos
	var radius_sq := radius * radius
	var pulled := 0
	for body in _active:
		if not is_instance_valid(body):
			continue
		var offset: Vector3 = pos - body.global_position
		var dist_sq := offset.length_squared()
		if dist_sq > radius_sq or dist_sq < 0.0001:
			continue
		if body.freeze:
			if bool(body.get_meta("settled", false)):
				continue
			body.freeze = false
		body.sleeping = false
		var dist := sqrt(dist_sq)
		var falloff := 1.0 - dist / radius
		body.apply_central_impulse(offset.normalized() * strength * falloff * body.mass)
		pulled += 1
		var id := body.get_instance_id()
		if _pulled_first.has(id):
			if dist < float(_pulled_first[id]) - 0.10:
				_pulled_inward_ids[id] = true
		if not _pulled_ids.has(id):
			_pulled_ids[id] = true
			_pulled_total += 1
			_pulled_first[id] = dist
	return pulled


func pulled_total() -> int:
	return _pulled_total


## How many of the pulled bodies are closer to the well than when it first
## touched them. This is the proof that the well pulls instead of blows.
func pulled_inward() -> int:
	return _pulled_inward_ids.size()


func _ignite(pos: Vector3, radius: float) -> void:
	if _fire == null or not is_instance_valid(_fire):
		_fire = get_tree().get_first_node_in_group("fire_system")
	if _fire != null:
		_fire.call("ignite", pos, radius)


func _shake(amount: float, pos: Vector3) -> void:
	var player := get_tree().get_first_node_in_group("player")
	if player != null and player.has_method("add_shake_at"):
		player.call("add_shake_at", pos, amount, 18.0)


func reset_all() -> void:
	for body in _active.duplicate():
		if is_instance_valid(body):
			_release(body)
	_active.clear()
	_free.clear()
	for body in _bodies:
		if is_instance_valid(body):
			_release(body)
	_pending.clear()
	_merge_queue.clear()
	_clear_heap()
	_last_impact_msec = 0
	_silence_msec = 0
	_idle_since = 0
	_hushed = false
	_dust_puffs = 0
	_cursor = 0
	_live = 0
	_spawned_total = 0
	_split_total = 0
	_settled_total = 0
	_pulled_total = 0
	_pulled_ids.clear()
	_pulled_first.clear()
	_pulled_inward_ids.clear()
	_pulled_centre = Vector3.ZERO
	_rubble_made = 0
	_barrel_explosions = 0
	_impacts = 0
	_splits = 0
	_grit = 0
	_world_hits = 0
	_heavy_impacts = 0


func live_count() -> int:
	return _live


func spawned_count() -> int:
	return _spawned_total


func split_count() -> int:
	return _split_total


func settled_count() -> int:
	return _settled_total


## Milliseconds from the last impact sound to the moment the debris layer went
## silent. 0 means it has not gone quiet yet.
func impact_to_silence_ms() -> float:
	if _last_impact_msec <= 0 or _silence_msec <= 0:
		return 0.0
	# The hush starts 0.9 s after the last impact; the 0.35 s fade is part of
	# the time until the layer is actually silent.
	return float(_silence_msec - _last_impact_msec) + 350.0


func last_impact_age_ms() -> float:
	if _last_impact_msec <= 0:
		return 0.0
	return float(Time.get_ticks_msec() - _last_impact_msec)


func moving_count() -> int:
	var count := 0
	for body in _active:
		if not is_instance_valid(body) or body.freeze:
			continue
		if body.linear_velocity.length() > 0.18 or body.angular_velocity.length() > 0.5:
			count += 1
	return count


func rubble_made() -> int:
	return _rubble_made


func barrel_explosions() -> int:
	return _barrel_explosions


func merged_count() -> int:
	return _heap_merged


func heap_pieces() -> int:
	return _heap_cells


func heap_shapes() -> int:
	return _heap_shapes.size()


func worst_impact_ms() -> float:
	return float(_worst_impact_usec) / 1000.0


func worst_split_ms() -> float:
	return float(_worst_split_usec) / 1000.0


func worst_ms() -> float:
	return float(_worst_usec) / 1000.0


func worst_spawn_ms() -> float:
	return float(_worst_spawn_usec) / 1000.0


func worst_op() -> String:
	return _worst_op


func reset_stats() -> void:
	_worst_usec = 0
	_worst_spawn_usec = 0
