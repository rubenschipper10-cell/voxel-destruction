class_name FXUtil
extends RefCounted

## Small shared helpers for the weapon effects: surface alignment, thin sparks,
## bouncing sparks, slow falling embers, grit that comes off a piece when it
## lands, and the dust trail behind a big piece that flies out of a blast.
## Counts, sizes and lifetimes follow the graphics preset.

const WIND := Vector3(0.85, 0.0, 0.32)

static var _spark_material: StandardMaterial3D
static var _ember_material: StandardMaterial3D
static var _grit_material: StandardMaterial3D
static var _dust_material: StandardMaterial3D
static var _soft_texture: Texture2D
static var _impact_ring_tex: ImageTexture
## Live dust trails. A collapse can throw many bodies at once, and a particle
## system on each one would cost more than the dust is worth. The cap keeps
## the pieces the eye follows and drops the rest.
static var _trails_alive := 0
## Small particle bursts are pooled too: a fresh GPUParticles3D with a new
## ParticleProcessMaterial costs about 2.4 ms on the CPU here, and one rocket
## blast throws five of them. Reused bursts only mutate cheap properties.
const BURST_PREWARM := 128
static var _burst_free: Array[GPUParticles3D] = []
static var _burst_total := 0
static var _burst_gen := 0
static var _burst_holder: Node3D


static func _q() -> int:
	return clampi(BlastFX.quality, 0, 3)


static func _q_count(amount: int, minimum := 2, maximum := 96) -> int:
	var mul: float = float([0.55, 0.85, 1.15, 1.45][_q()])
	return clampi(maxi(minimum, int(round(float(amount) * mul))), minimum, maximum)


static func _q_size() -> float:
	return float([0.82, 1.0, 1.12, 1.25][_q()])


static func _q_life() -> float:
	return float([0.74, 1.0, 1.13, 1.25][_q()])


static func _q_trail_cap() -> int:
	return int([14, 22, 28, 34][_q()])


## Small chip colour for each material. Dust puffs use BlastFX.material_tint;
## chips need a slightly cleaner, stronger colour so they read at this size.
static func material_chip_tint(mat: int) -> Color:
	match mat:
		VoxelMaterials.CONCRETE:
			return Color(0.68, 0.66, 0.62)
		VoxelMaterials.BRICK:
			return Color(0.58, 0.34, 0.28)
		VoxelMaterials.WOOD:
			return Color(0.48, 0.33, 0.20)
		VoxelMaterials.GLASS:
			return Color(0.74, 0.90, 0.98)
		VoxelMaterials.METAL:
			return Color(0.62, 0.66, 0.70)
		VoxelMaterials.ASPHALT:
			return Color(0.25, 0.24, 0.23)
	return Color(0.55, 0.52, 0.48)


static func _ensure_burst_holder(tree: SceneTree) -> Node3D:
	if _burst_holder != null and is_instance_valid(_burst_holder):
		return _burst_holder
	if tree == null or tree.root == null:
		return null
	_burst_holder = Node3D.new()
	_burst_holder.name = "FXBurstPool"
	tree.root.add_child.call_deferred(_burst_holder)
	return _burst_holder


## Builds the starter pool of small burst emitters at scene load.
static func warm_up(tree: SceneTree, count := BURST_PREWARM) -> void:
	var holder := _ensure_burst_holder(tree)
	if holder == null:
		return
	# Build the burst materials and soft dot texture now, so the first blast's
	# spark/ember/grit layer does not pay for them in its late-layer frame.
	_soft_dot()
	_impact_ring_texture()
	_spark_material_or_create()
	_ember_material_or_create()
	_grit_material_or_create()
	_dust_material_or_create()
	while _burst_total < count:
		var node := _new_burst()
		holder.add_child(node)
		_burst_free.append(node)


## Materials for the load-time warm draw in ShaderWarmup.
static func warm_materials() -> Array[Material]:
	var out: Array[Material] = []
	_soft_dot()
	out.append(_spark_material_or_create())
	out.append(_ember_material_or_create())
	out.append(_grit_material_or_create())
	out.append(_dust_material_or_create())
	return out


static func _reset_burst_process(process: ParticleProcessMaterial) -> void:
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_POINT
	process.emission_sphere_radius = 1.0
	process.emission_ring_axis = Vector3(0.0, 0.0, 1.0)
	process.emission_ring_radius = 1.0
	process.emission_ring_inner_radius = 0.0
	process.emission_ring_height = 1.0
	process.direction = Vector3(1.0, 0.0, 0.0)
	process.spread = 45.0
	process.initial_velocity_min = 0.0
	process.initial_velocity_max = 0.0
	process.gravity = Vector3(0.0, -9.8, 0.0)
	process.damping_min = 0.0
	process.damping_max = 0.0
	process.scale_min = 1.0
	process.scale_max = 1.0
	process.angle_min = 0.0
	process.angle_max = 0.0
	process.angular_velocity_min = 0.0
	process.angular_velocity_max = 0.0
	process.orbit_velocity_min = 0.0
	process.orbit_velocity_max = 0.0
	process.radial_accel_min = 0.0
	process.radial_accel_max = 0.0
	process.particle_flag_rotate_y = false
	process.turbulence_enabled = false
	process.turbulence_noise_strength = 1.0
	process.turbulence_noise_scale = 9.0
	process.turbulence_noise_speed = Vector3.ZERO
	process.color_ramp = null
	process.scale_curve = null


static func _new_burst() -> GPUParticles3D:
	var process := ParticleProcessMaterial.new()
	_reset_burst_process(process)
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var burst := GPUParticles3D.new()
	burst.process_material = process
	burst.draw_pass_1 = quad
	burst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	burst.set_meta("fx_burst_pooled", true)
	burst.set_meta("fx_burst_active", false)
	_burst_total += 1
	return burst


static func _acquire_burst() -> GPUParticles3D:
	var burst: GPUParticles3D
	if _burst_free.is_empty():
		burst = _new_burst()
	else:
		burst = _burst_free.pop_back()
		var parent := burst.get_parent()
		if parent != null:
			parent.remove_child(burst)
	_burst_gen += 1
	burst.set_meta("fx_burst_gen", _burst_gen)
	burst.set_meta("fx_burst_active", true)
	burst.set_meta("trail_live", false)
	_reset_burst_process(burst.process_material as ParticleProcessMaterial)
	burst.name = "FXBurst"
	burst.amount = 1
	burst.lifetime = 0.5
	burst.one_shot = true
	burst.explosiveness = 0.0
	burst.randomness = 0.0
	burst.fixed_fps = 0
	burst.local_coords = false
	burst.transform_align = GPUParticles3D.TRANSFORM_ALIGN_DISABLED
	burst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	burst.visibility_aabb = AABB()
	burst.emitting = false
	burst.transform = Transform3D.IDENTITY
	burst.visible = true
	burst.remove_from_group("transient_fx")
	return burst


static func release_burst(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	if not node.has_meta("fx_burst_pooled"):
		return
	if not bool(node.get_meta("fx_burst_active", false)):
		return
	node.set_meta("fx_burst_active", false)
	var burst := node as GPUParticles3D
	if burst != null:
		burst.emitting = false
	node.remove_from_group("transient_fx")
	var tree := node.get_tree()
	var parent := node.get_parent()
	if parent != null:
		parent.remove_child(node)
	var holder := _ensure_burst_holder(tree)
	if holder != null:
		node.visible = false
		holder.add_child(node)
		if not _burst_free.has(burst):
			_burst_free.append(burst)
	else:
		node.queue_free()


static func reclaim_bursts_under(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	if bool(node.get_meta("fx_burst_pooled", false)):
		release_burst(node)
		return
	for child in node.get_children():
		reclaim_bursts_under(child)


static func _free_later(tree: SceneTree, node: Node, delay: float) -> void:
	if tree == null or node == null:
		return
	var id := node.get_instance_id()
	var pooled := node.has_meta("fx_burst_pooled")
	var gen := int(node.get_meta("fx_burst_gen", -1)) if pooled else -1
	tree.create_timer(clampf(delay, 0.05, 9.7)).timeout.connect(func() -> void:
		var n = instance_from_id(id)
		if n == null:
			return
		if pooled:
			if bool(n.get_meta("fx_burst_active", false)) and int(n.get_meta("fx_burst_gen", -1)) == gen:
				release_burst(n)
		else:
			reclaim_bursts_under(n)
			BlastFX.reclaim_puffs_under(n)
			n.queue_free()
	)


## Turns local +Y of a node so that it points along the given surface normal.
static func align_y_to(node: Node3D, normal: Vector3) -> void:
	if not normal.is_finite() or normal.length_squared() < 0.0001:
		return
	var n := normal.normalized()
	if not n.is_finite() or n.length_squared() < 0.5:
		return
	if absf(n.dot(Vector3.UP)) > 0.999:
		node.basis = Basis.IDENTITY if n.y > 0.0 else Basis(Vector3.RIGHT, PI)
		return
	var axis := Vector3.UP.cross(n)
	if not axis.is_finite() or axis.length_squared() < 0.0001:
		return
	axis = axis.normalized()
	var angle := acos(clampf(Vector3.UP.dot(n), -1.0, 1.0))
	node.basis = Basis(axis, angle)


## Fast, thin sparks that fly along dir, arc down and cool out. The quad is a
## narrow streak so it reads as a spark, not a round dot. Frees itself.
static func sparks(parent: Node, pos: Vector3, dir: Vector3, amount: int, tint := Color(1.0, 0.92, 0.60)) -> void:
	if parent == null or not parent.is_inside_tree() or amount <= 0:
		return
	FrameProfiler.enter("vfx_spawn")
	var burst := _acquire_burst()
	burst.name = "Sparks"
	var process := burst.process_material as ParticleProcessMaterial
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = 0.26 * _q_size()
	process.direction = dir.normalized() if dir.length_squared() > 0.0001 else Vector3.UP
	process.spread = 72.0
	process.initial_velocity_min = 7.0
	process.initial_velocity_max = 21.0
	process.gravity = Vector3(WIND.x * 0.25, -14.0, WIND.z * 0.25)
	process.damping_min = 0.35
	process.damping_max = 1.10
	process.scale_min = 0.55
	process.scale_max = 1.25
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.12, 0.42, 0.74, 1.0])
	ramp.colors = PackedColorArray([
		Color(1.0, 0.98, 0.84, 1.0),
		tint,
		Color(tint.r, tint.g * 0.56, 0.14, 0.92),
		Color(tint.r * 0.85, tint.g * 0.22, 0.04, 0.55),
		Color(tint.r * 0.45, tint.g * 0.08, 0.01, 0.0),
	])
	var ramp_texture := GradientTexture1D.new()
	ramp_texture.gradient = ramp
	process.color_ramp = ramp_texture

	# Piece 13: a velocity-aligned streak quad blows up into a full-screen
	# vertical bar when its velocity is parallel to the view direction. Round
	# additive glints keep the spark spray readable at every camera angle.
	var quad := burst.draw_pass_1 as QuadMesh
	quad.size = Vector2(0.105, 0.105) * _q_size()
	quad.material = _ember_material_or_create()

	var life := 0.62 * _q_life()
	burst.amount = _q_count(amount, 2, 80)
	burst.lifetime = life
	burst.one_shot = true
	burst.explosiveness = 1.0
	burst.randomness = 0.45
	burst.local_coords = false
	
	burst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	burst.visibility_aabb = AABB(Vector3(-16.0, -10.0, -16.0), Vector3(32.0, 26.0, 32.0))
	parent.add_child(burst)
	burst.global_position = pos
	burst.emitting = true
	burst.add_to_group("transient_fx")
	_free_later(parent.get_tree(), burst, life + 0.35)
	FrameProfiler.leave()


## Short, low sparks that skip out of the ground after the main wave hits it.
## This is the cheap bounce: no particle collision shapes, just a fast second
## spray on the ground ring. normal is the bounce surface normal.
static func bounce_sparks(parent: Node, pos: Vector3, normal: Vector3, amount: int, tint := Color(1.0, 0.78, 0.42)) -> void:
	if parent == null or not parent.is_inside_tree() or amount <= 0:
		return
	FrameProfiler.enter("vfx_spawn")
	var n := normal.normalized() if normal.is_finite() and normal.length_squared() > 0.0001 else Vector3.UP
	var burst := _acquire_burst()
	burst.name = "BounceSparks"
	var process := burst.process_material as ParticleProcessMaterial
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	process.emission_ring_axis = n
	process.emission_ring_radius = 0.55 * _q_size()
	process.emission_ring_inner_radius = 0.20
	process.emission_ring_height = 0.05
	process.direction = n
	process.spread = 82.0
	process.initial_velocity_min = 2.2
	process.initial_velocity_max = 6.8
	process.gravity = Vector3(WIND.x * 0.15, -14.0, WIND.z * 0.15)
	process.damping_min = 0.45
	process.damping_max = 1.25
	process.scale_min = 0.45
	process.scale_max = 1.0
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.16, 0.55, 1.0])
	ramp.colors = PackedColorArray([
		Color(1.0, 0.94, 0.72, 1.0),
		tint,
		Color(tint.r, tint.g * 0.45, 0.08, 0.75),
		Color(tint.r * 0.5, tint.g * 0.10, 0.01, 0.0),
	])
	var ramp_texture := GradientTexture1D.new()
	ramp_texture.gradient = ramp
	process.color_ramp = ramp_texture

	var quad := burst.draw_pass_1 as QuadMesh
	quad.size = Vector2(0.092, 0.092) * _q_size()
	quad.material = _ember_material_or_create()

	var life := 0.46 * _q_life()
	burst.amount = _q_count(amount, 2, 40)
	burst.lifetime = life
	burst.one_shot = true
	burst.explosiveness = 0.95
	burst.randomness = 0.6
	burst.local_coords = false
	
	burst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	burst.visibility_aabb = AABB(Vector3(-10.0, -5.0, -10.0), Vector3(20.0, 12.0, 20.0))
	parent.add_child(burst)
	burst.global_position = pos
	burst.emitting = true
	burst.add_to_group("transient_fx")
	_free_later(parent.get_tree(), burst, life + 0.3)
	FrameProfiler.leave()


## Glowing embers that jump up out of the fire, float with the wind, fall slowly
## and cool from yellow to dark red. They live longer than sparks.
static func embers(parent: Node, pos: Vector3, dir: Vector3, amount: int, tint := Color(1.0, 0.62, 0.20)) -> void:
	if parent == null or not parent.is_inside_tree() or amount <= 0:
		return
	FrameProfiler.enter("vfx_spawn")
	var burst := _acquire_burst()
	burst.name = "Embers"
	var process := burst.process_material as ParticleProcessMaterial
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = 0.65 * _q_size()
	process.direction = dir.normalized() if dir.length_squared() > 0.0001 else Vector3.UP
	process.spread = 68.0
	process.initial_velocity_min = 1.1
	process.initial_velocity_max = 4.2
	# Low gravity and light damping: embers hang, then sink instead of falling
	# like stones.
	process.gravity = Vector3(WIND.x * 0.28, -1.25, WIND.z * 0.28)
	process.damping_min = 0.05
	process.damping_max = 0.28
	process.scale_min = 0.55
	process.scale_max = 1.35
	process.turbulence_enabled = true
	process.turbulence_noise_strength = 0.9
	process.turbulence_noise_scale = 3.6
	process.turbulence_noise_speed = Vector3.ONE * 0.28
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.06, 0.26, 0.58, 0.84, 1.0])
	ramp.colors = PackedColorArray([
		Color(1.0, 0.94, 0.72, 0.0),
		Color(1.0, 0.92, 0.64, 1.0),
		tint,
		Color(tint.r, tint.g * 0.36, 0.05, 0.92),
		Color(tint.r * 0.42, tint.g * 0.06, 0.01, 0.48),
		Color(0.06, 0.01, 0.0, 0.0),
	])
	var ramp_texture := GradientTexture1D.new()
	ramp_texture.gradient = ramp
	process.color_ramp = ramp_texture

	var quad := burst.draw_pass_1 as QuadMesh
	quad.size = Vector2(0.088, 0.088) * _q_size()
	quad.material = _ember_material_or_create()

	var life := minf(4.0 * _q_life(), 4.8)
	burst.amount = _q_count(amount, 2, 56)
	burst.lifetime = life
	burst.one_shot = true
	burst.explosiveness = 0.72
	burst.randomness = 0.65
	burst.local_coords = false
	
	burst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	burst.visibility_aabb = AABB(Vector3(-14.0, -9.0, -14.0), Vector3(28.0, 24.0, 28.0))
	parent.add_child(burst)
	burst.global_position = pos
	burst.emitting = true
	burst.add_to_group("transient_fx")
	_free_later(parent.get_tree(), burst, life + 0.4)
	FrameProfiler.leave()


## Small dark chips of dirt and rubble that jump off an impact. dir and speed
## let a hit throw its chips toward the camera side; the defaults keep the old
## upward burst for blasts.
static func grit(parent: Node, pos: Vector3, amount := 8, tint := Color(0.50, 0.47, 0.43), dir := Vector3.UP, speed := 1.0) -> void:
	if parent == null or not parent.is_inside_tree() or amount <= 0:
		return
	FrameProfiler.enter("vfx_spawn")
	var burst := _acquire_burst()
	burst.name = "Grit"
	var process := burst.process_material as ParticleProcessMaterial
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = 0.22
	process.direction = dir.normalized() if dir.is_finite() and dir.length_squared() > 0.0001 else Vector3.UP
	process.spread = 60.0
	process.initial_velocity_min = 2.2 * maxf(speed, 0.25)
	process.initial_velocity_max = 5.8 * maxf(speed, 0.25)
	process.gravity = Vector3(0.0, -16.0, 0.0)
	process.damping_min = 0.3
	process.damping_max = 1.0
	process.scale_min = 0.4
	process.scale_max = 1.3
	process.angular_velocity_min = -320.0
	process.angular_velocity_max = 320.0
	var ramp := Gradient.new()
	ramp.set_color(0, tint)
	ramp.set_color(1, Color(tint.r * 0.7, tint.g * 0.7, tint.b * 0.7, 1.0))
	var ramp_texture := GradientTexture1D.new()
	ramp_texture.gradient = ramp
	process.color_ramp = ramp_texture

	var quad := burst.draw_pass_1 as QuadMesh
	quad.size = Vector2(0.09, 0.09) * _q_size()
	quad.material = _grit_material_or_create()

	var life := 0.92 * _q_life()
	burst.amount = _q_count(amount, 3, 36)
	burst.lifetime = life
	burst.one_shot = true
	burst.explosiveness = 0.95
	burst.local_coords = false
	
	burst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	burst.visibility_aabb = AABB(Vector3(-6.0, -3.0, -6.0), Vector3(12.0, 9.0, 12.0))
	parent.add_child(burst)
	burst.global_position = pos
	burst.emitting = true
	burst.add_to_group("transient_fx")
	_free_later(parent.get_tree(), burst, life + 0.35)
	FrameProfiler.leave()


## A thin dust trail that hangs behind one big piece that flies out of a blast.
static func trail(body: Node3D, tint: Color) -> void:
	if body == null or not body.is_inside_tree() or _trails_alive >= _q_trail_cap():
		return
	FrameProfiler.enter("vfx_spawn")
	_trails_alive += 1
	var trail := _acquire_burst()
	trail.name = "DebrisTrail"
	var process := trail.process_material as ParticleProcessMaterial
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = 0.28
	process.direction = Vector3.UP
	process.spread = 20.0
	process.initial_velocity_min = 0.1
	process.initial_velocity_max = 0.6
	process.gravity = Vector3(0.0, 0.4, 0.0)
	process.damping_min = 1.0
	process.damping_max = 2.0
	process.scale_min = 0.5
	process.scale_max = 1.3
	var ramp := Gradient.new()
	ramp.set_color(0, Color(tint.r * 1.25, tint.g * 1.15, tint.b, 0.74))
	ramp.set_color(1, Color(tint.r, tint.g, tint.b, 0.0))
	var ramp_texture := GradientTexture1D.new()
	ramp_texture.gradient = ramp
	process.color_ramp = ramp_texture

	var quad := trail.draw_pass_1 as QuadMesh
	quad.size = Vector2(0.84, 0.84) * _q_size()
	quad.material = _dust_material_or_create()

	var life := 0.72 * _q_life()
	trail.amount = _q_count(10, 3, 20)
	trail.lifetime = life
	trail.explosiveness = 0.2
	trail.local_coords = false
	trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	trail.visibility_aabb = AABB(Vector3(-3.0, -3.0, -3.0), Vector3(6.0, 6.0, 6.0))
	trail.emitting = false
	trail.set_meta("trail_live", true)
	body.add_child(trail)
	trail.add_to_group("transient_fx")
	trail.emitting = true
	var tree := body.get_tree()
	if tree == null:
		FrameProfiler.leave()
		return
	var trail_id := trail.get_instance_id()
	var emit_s := 0.90 * _q_life()
	var free_s := emit_s + life + 0.25
	tree.create_timer(emit_s).timeout.connect(func() -> void:
		var node = instance_from_id(trail_id)
		if node != null:
			node.emitting = false
	)
	tree.create_timer(free_s).timeout.connect(func() -> void:
		var node = instance_from_id(trail_id)
		# RESET MAP or a pooled body may already have freed this trail; only a
		# live trail gives its slot back, so the count cannot drop below zero.
		if node != null and not node.is_queued_for_deletion():
			if node.has_meta("trail_live") and bool(node.get_meta("trail_live")):
				node.set_meta("trail_live", false)
				_trails_alive = maxi(0, _trails_alive - 1)
			if bool(node.get_meta("fx_burst_pooled", false)):
				release_burst(node)
			else:
				node.queue_free()
	)
	FrameProfiler.leave()


## A pooled debris body is going back to the pool or being reused: drop its
## dust trail and give the live-trail slot back exactly once.
static func drop_trail(body: Node3D) -> void:
	if body == null or not is_instance_valid(body):
		return
	var trail := body.get_node_or_null("DebrisTrail") as GPUParticles3D
	if trail == null:
		return
	if trail.has_meta("trail_live") and bool(trail.get_meta("trail_live")):
		trail.set_meta("trail_live", false)
		_trails_alive = maxi(0, _trails_alive - 1)
	if not trail.is_queued_for_deletion():
		if bool(trail.get_meta("fx_burst_pooled", false)):
			release_burst(trail)
		else:
			trail.queue_free()


## Short brown splinters or shards for wood breaks and hammer hits. The thin
## quad follows its velocity, so each chip reads as a sliver, not a dot.
static func splinters(parent: Node, pos: Vector3, dir: Vector3, amount := 8, tint := Color(0.48, 0.33, 0.20)) -> void:
	if parent == null or not parent.is_inside_tree() or amount <= 0:
		return
	FrameProfiler.enter("vfx_spawn")
	var burst := _acquire_burst()
	burst.name = "Splinters"
	var process := burst.process_material as ParticleProcessMaterial
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = 0.16 * _q_size()
	process.direction = dir.normalized() if dir.is_finite() and dir.length_squared() > 0.0001 else Vector3.UP
	process.spread = 52.0
	process.initial_velocity_min = 2.4
	process.initial_velocity_max = 6.0
	process.gravity = Vector3(WIND.x * 0.15, -12.0, WIND.z * 0.15)
	process.damping_min = 0.25
	process.damping_max = 0.9
	process.scale_min = 0.55
	process.scale_max = 1.25
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.25, 0.8, 1.0])
	ramp.colors = PackedColorArray([
		Color(tint.r * 1.20, tint.g * 1.16, tint.b * 1.10, 1.0),
		tint,
		Color(tint.r * 0.80, tint.g * 0.76, tint.b * 0.70, 1.0),
		Color(tint.r * 0.55, tint.g * 0.50, tint.b * 0.45, 1.0),
	])
	var ramp_texture := GradientTexture1D.new()
	ramp_texture.gradient = ramp
	process.color_ramp = ramp_texture

	# Piece 13: billboard slivers instead of velocity-aligned quads, for the same
	# reason as the sparks: no view-parallel blow-up into a screen-high bar.
	var quad := burst.draw_pass_1 as QuadMesh
	quad.size = Vector2(0.078, 0.155) * _q_size()
	quad.material = _dust_material_or_create()

	var life := 0.72 * _q_life()
	burst.amount = _q_count(amount, 2, 26)
	burst.lifetime = life
	burst.one_shot = true
	burst.explosiveness = 0.95
	burst.randomness = 0.55
	burst.local_coords = false
	
	burst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	burst.visibility_aabb = AABB(Vector3(-8.0, -5.0, -8.0), Vector3(16.0, 12.0, 16.0))
	parent.add_child(burst)
	burst.global_position = pos
	burst.emitting = true
	burst.add_to_group("transient_fx")
	_free_later(parent.get_tree(), burst, life + 0.35)
	FrameProfiler.leave()


## Bright, falling glass sparkles for glass hits, breaks and car impacts.
static func glitter(parent: Node, pos: Vector3, dir: Vector3, amount := 10, tint := Color(0.74, 0.90, 0.98)) -> void:
	if parent == null or not parent.is_inside_tree() or amount <= 0:
		return
	FrameProfiler.enter("vfx_spawn")
	var burst := _acquire_burst()
	burst.name = "Glitter"
	var process := burst.process_material as ParticleProcessMaterial
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = 0.16 * _q_size()
	process.direction = dir.normalized() if dir.is_finite() and dir.length_squared() > 0.0001 else Vector3.UP
	process.spread = 62.0
	process.initial_velocity_min = 2.0
	process.initial_velocity_max = 5.8
	process.gravity = Vector3(WIND.x * 0.15, -7.5, WIND.z * 0.15)
	process.damping_min = 0.55
	process.damping_max = 1.4
	process.scale_min = 0.45
	process.scale_max = 1.15
	process.turbulence_enabled = true
	process.turbulence_noise_strength = 0.6
	process.turbulence_noise_scale = 3.0
	process.turbulence_noise_speed = Vector3.ONE * 0.35
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.10, 0.45, 0.78, 1.0])
	ramp.colors = PackedColorArray([
		Color(1.0, 0.99, 0.95, 0.0),
		Color(1.0, 0.99, 0.96, 1.0),
		tint,
		Color(tint.r * 0.72, tint.g * 0.86, tint.b * 0.96, 0.80),
		Color(tint.r * 0.50, tint.g * 0.66, tint.b * 0.82, 0.0),
	])
	var ramp_texture := GradientTexture1D.new()
	ramp_texture.gradient = ramp
	process.color_ramp = ramp_texture

	var quad := burst.draw_pass_1 as QuadMesh
	quad.size = Vector2(0.070, 0.070) * _q_size()
	quad.material = _ember_material_or_create()

	var life := 0.82 * _q_life()
	burst.amount = _q_count(amount, 2, 28)
	burst.lifetime = life
	burst.one_shot = true
	burst.explosiveness = 0.95
	burst.randomness = 0.65
	burst.local_coords = false
	
	burst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	burst.visibility_aabb = AABB(Vector3(-8.0, -6.0, -8.0), Vector3(16.0, 12.0, 16.0))
	parent.add_child(burst)
	burst.global_position = pos
	burst.emitting = true
	burst.add_to_group("transient_fx")
	_free_later(parent.get_tree(), burst, life + 0.35)
	FrameProfiler.leave()


## A small material-coloured dust puff. Used by hammer hits, prop reactions,
## debris impacts and breaks, so every one of them sends the same soft shape.
static func _small_dust(root: Node3D, pos: Vector3, normal: Vector3, dir: Vector3, mat: int,
		amount_scale := 1.0, strength := 1.0, name_hint := "ImpactDust") -> void:
	if root == null or not root.is_inside_tree() or amount_scale <= 0.0:
		return
	var sm := _q_size()
	var lm := _q_life()
	var n := normal.normalized() if normal.is_finite() and normal.length_squared() > 0.0001 else Vector3.UP
	var d := (n * 0.40 + dir.normalized() * 0.65).normalized() if dir.length_squared() > 0.0001 else n
	# Piece 14: keep debris-hit dust in its material hue but thinner and less
	# chalky, so the dark blast smoke stays the main cloud.
	var tint := BlastFX.material_tint(mat).darkened(0.14)
	if mat == VoxelMaterials.GLASS:
		tint = Color(0.62, 0.74, 0.82)
	var peak := clampf(0.035 + 0.015 * strength, 0.03, 0.07) * minf(1.0, 0.55 + 0.45 * amount_scale)
	var puff := _acquire_burst()
	puff.name = name_hint
	var process := puff.process_material as ParticleProcessMaterial
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = 0.13 * sm
	process.direction = d
	process.spread = 52.0
	process.initial_velocity_min = 0.55 * maxf(strength, 0.4)
	process.initial_velocity_max = 1.9 * maxf(strength, 0.4)
	process.gravity = Vector3(WIND.x * 0.28, -0.45, WIND.z * 0.28)
	process.damping_min = 1.6
	process.damping_max = 2.9
	process.scale_min = 0.55
	process.scale_max = 1.15
	process.turbulence_enabled = true
	process.turbulence_noise_strength = 0.8
	process.turbulence_noise_scale = 2.4
	process.turbulence_noise_speed = Vector3.ONE * 0.35
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.14, 0.5, 0.82, 1.0])
	ramp.colors = PackedColorArray([
		Color(tint.r, tint.g, tint.b, 0.0),
		Color(tint.r * 1.10, tint.g * 1.08, tint.b * 1.06, peak),
		Color(tint.r, tint.g, tint.b, peak * 0.70),
		Color(tint.r * 1.12, tint.g * 1.12, tint.b * 1.14, peak * 0.28),
		Color(tint.r * 1.2, tint.g * 1.2, tint.b * 1.22, 0.0),
	])
	var ramp_texture := GradientTexture1D.new()
	ramp_texture.gradient = ramp
	var quad := puff.draw_pass_1 as QuadMesh
	quad.size = Vector2(0.62, 0.62) * sm * (0.72 + 0.34 * sqrt(clampf(amount_scale, 0.2, 2.2)))
	quad.material = BlastFX.smoke_material()
	BlastFX.apply_ramp(puff, ramp_texture)

	var life := clampf(0.72 * lm, 0.35, 1.15)
	puff.amount = _q_count(int(round((1.2 + 0.8 * strength) * amount_scale)), 1, 4)
	puff.lifetime = life
	puff.one_shot = true
	puff.explosiveness = 0.92
	puff.randomness = 0.55
	puff.local_coords = false
	puff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	puff.visibility_aabb = AABB(Vector3(-4.0, -3.0, -4.0), Vector3(8.0, 7.0, 8.0))
	root.add_child(puff)
	puff.global_position = pos
	puff.emitting = true
	_free_later(root.get_tree(), puff, life + 0.3)


## Small expanding ring laid on the hit surface. The parent root sits at the
## hit point; normal is the surface normal.
## Piece 16: ring colour keyed to the hit material. Brick is deep brick red
## on every preset, not the pale chip colour; no fog wash and no emission.
static func material_ring_tint(mat: int) -> Color:
	match mat:
		VoxelMaterials.BRICK:
			return Color(0.58, 0.17, 0.11)
		VoxelMaterials.CONCRETE:
			return Color(0.56, 0.54, 0.50)
		VoxelMaterials.WOOD:
			return Color(0.40, 0.24, 0.13)
		VoxelMaterials.GLASS:
			return Color(0.50, 0.74, 0.88)
		VoxelMaterials.METAL:
			return Color(0.54, 0.58, 0.64)
		VoxelMaterials.ASPHALT:
			return Color(0.20, 0.19, 0.18)
	return Color(0.55, 0.52, 0.48)


static func _impact_ring_texture() -> ImageTexture:
	if _impact_ring_tex != null:
		return _impact_ring_tex
	# Piece 29: thin, broken dust arc instead of a solid red donut. A little
	# angular wobble and two noise bands split the ring so it reads as kicked-up
	# wall grit in the material tint, with no additive glow or fog wash.
	var size := 128
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var px := (float(x) + 0.5) / float(size) * 2.0 - 1.0
			var py := (float(y) + 0.5) / float(size) * 2.0 - 1.0
			var r := sqrt(px * px + py * py)
			var ang := atan2(py, px)
			var wob := 0.80 + 0.055 * sin(ang * 3.0 + 0.7) + 0.030 * sin(ang * 9.0 + 2.1)
			var band := smoothstep(0.060, 0.008, absf(r - wob))
			var dust := 0.55 + 0.25 * sin(ang * 11.0 + 1.9) + 0.20 * sin(ang * 23.0 + 0.3)
			var broken := smoothstep(0.18, 0.55, dust)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, clampf(band * broken, 0.0, 1.0)))
	_impact_ring_tex = ImageTexture.create_from_image(img)
	return _impact_ring_tex


static func _add_impact_ring(root: Node3D, normal: Vector3, radius: float, duration: float, tint: Color, mat_id := -1) -> void:
	if root == null or not root.is_inside_tree():
		return
	var n := normal.normalized() if normal.is_finite() and normal.length_squared() > 0.0001 else Vector3.UP
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	var ring_tint := material_ring_tint(mat_id).darkened(0.08) if mat_id >= 0 else tint.darkened(0.20)
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	mat.albedo_texture = _impact_ring_texture()
	mat.disable_fog = true
	mat.albedo_color = Color(ring_tint.r, ring_tint.g, ring_tint.b, 0.85)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_receive_shadows = true
	var mesh := MeshInstance3D.new()
	mesh.name = "ImpactRing"
	mesh.mesh = quad
	mesh.material_override = mat
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mesh)
	# Piece 14: plane_basis puts +Z along the ring normal, so a wall hit is a
	# face-on ring. The old looking_at call still left the quad edge-on as a
	# tall white bar when the ray hit a voxel side face.
	mesh.basis = BlastFX._plane_basis(n)
	mesh.position = n * 0.025
	mesh.scale = Vector3.ONE * maxf(0.04, radius * 0.14)
	var grow := mesh.create_tween()
	grow.tween_property(mesh, "scale", Vector3.ONE * radius, maxf(0.08, duration)) \
		.set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	var fade := mesh.create_tween()
	# Hold most of the alpha, then fade in the last part so the ring stays
	# readable on LOW, where the whole effect is shorter.
	fade.tween_interval(duration * 0.45)
	fade.tween_property(mat, "albedo_color:a", 0.0, maxf(0.08, duration * 0.55))
	_free_later(root.get_tree(), mesh, duration + 0.15)


## Hammer and melee impact on the surface that was hit. The shape and colour
## follow the material: pale concrete dust and chips, red brick grit, brown
## wood splinters, white metal sparks, glass glitter. Chips fly mostly out of
## the surface and back towards the camera, so the player sees them leave.
static func impact(parent: Node, pos: Vector3, normal: Vector3, forward: Vector3, mat: int, strength := 1.0) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	FrameProfiler.enter("vfx_spawn")
	var n := normal.normalized() if normal.is_finite() and normal.length_squared() > 0.0001 else Vector3.UP
	var fwd := forward.normalized() if forward.is_finite() and forward.length_squared() > 0.0001 else -n
	# Piece 14: a hammer ray on a voxel grid line can report a thin side face.
	# Use the face the player sees (opposite forward) for the ring, dust and
	# chips, so no quad sits edge-on to the camera.
	if absf(n.dot(fwd)) < 0.35 and absf(fwd.y) < 0.6:
		n = -fwd
	var s := clampf(strength, 0.5, 1.6)
	var tint := material_chip_tint(mat)
	var root := Node3D.new()
	root.name = "ImpactFX"
	root.set_meta("fx_kind", "ImpactFX")
	root.add_to_group("transient_fx")
	parent.add_child(root)
	root.global_position = pos + n * 0.05
	var hit_pos := root.global_position
	_add_impact_ring(root, n, (0.58 + 0.30 * s) * _q_size(), 0.28 * _q_life(), tint, mat)
	# Camera-side chip direction: away from the surface and partly back along
	# the hit direction, where the player can see it.
	var chip_dir := n * 0.55 - fwd * 0.85
	if chip_dir.length_squared() < 0.01:
		chip_dir = n
	chip_dir = chip_dir.normalized()
	match mat:
		VoxelMaterials.METAL:
			sparks(root, hit_pos, (chip_dir * 0.72 + n * 0.28).normalized(), int(9.0 + 7.0 * s), Color(1.0, 0.93, 0.74))
			grit(root, hit_pos, int(4.0 + 2.0 * s), tint.darkened(0.12), chip_dir, 1.15)
			_small_dust(root, hit_pos, n, chip_dir, mat, 0.35, s, "ImpactDust")
		VoxelMaterials.GLASS:
			glitter(root, hit_pos, chip_dir, int(10.0 + 7.0 * s), tint)
			_small_dust(root, hit_pos, n, chip_dir, mat, 0.32, s, "ImpactDust")
		VoxelMaterials.WOOD:
			splinters(root, hit_pos, chip_dir, int(7.0 + 5.0 * s), tint)
			_small_dust(root, hit_pos, n, chip_dir, mat, 0.65, s, "ImpactDust")
		VoxelMaterials.CONCRETE:
			# Pale, wide dust with a few chunkier chips.
			_small_dust(root, hit_pos, n, chip_dir, mat, 1.15, s, "ImpactDust")
			grit(root, hit_pos, int(4.0 + 3.0 * s), tint, chip_dir, 1.0)
		VoxelMaterials.BRICK:
			# Thinner dust, more and faster small red grit.
			_small_dust(root, hit_pos, n, chip_dir, mat, 0.55, s, "ImpactDust")
			grit(root, hit_pos, int(10.0 + 6.0 * s), tint, chip_dir, 1.35)
		VoxelMaterials.ASPHALT:
			_small_dust(root, hit_pos, n, chip_dir, mat, 0.75, s, "ImpactDust")
			grit(root, hit_pos, int(7.0 + 5.0 * s), tint, chip_dir, 1.1)
		_:
			_small_dust(root, hit_pos, n, chip_dir, mat, 0.8, s, "ImpactDust")
			grit(root, hit_pos, int(6.0 + 5.0 * s), tint, chip_dir, 1.2)
	_free_later(parent.get_tree(), root, 1.8)
	FrameProfiler.leave()


## A burning cell at the end of its life: a few dark ash chips and a small
## low ash puff where the charred cell crumbled. Rate limited by FireSystem;
## frees itself quickly so a longer fire leaves nothing behind.
static func char_crumble(parent: Node, pos: Vector3, mat := VoxelMaterials.WOOD) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	FrameProfiler.enter("vfx_spawn")
	var root := Node3D.new()
	root.name = "CharCrumble"
	root.set_meta("fx_kind", "CharCrumble")
	root.add_to_group("transient_fx")
	parent.add_child(root)
	root.global_position = pos
	var tint := Color(0.13, 0.11, 0.10) if mat == VoxelMaterials.WOOD else Color(0.09, 0.085, 0.08)
	grit(root, pos, maxi(3, _q_count(4, 2, 10)), tint, Vector3.UP, 0.55)
	_small_dust(root, pos, Vector3.UP, Vector3.UP, VoxelMaterials.ASPHALT, 0.32, 0.45, "AshDust")
	_free_later(parent.get_tree(), root, 1.7)
	FrameProfiler.leave()


## A fast piece of rubble hitting the floor, a wall or a prop: a small material
## dust puff and a few matching chips at the contact point. normal is the
## surface normal so a wall hit throws its dust and chips out into the street.
## The debris manager rate limits these calls.
static func debris_hit(parent: Node, pos: Vector3, mat: int, speed: float, mass: float, normal := Vector3.UP) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	FrameProfiler.enter("vfx_spawn")
	var n := normal.normalized() if normal.is_finite() and normal.length_squared() > 0.0001 else Vector3.UP
	var chip_dir := (n * 0.65 + Vector3.UP * 0.35).normalized()
	var strength := clampf(speed / 8.0, 0.3, 1.55) * clampf(sqrt(maxf(mass, 1.0) / 25.0), 0.5, 1.35)
	var tint := material_chip_tint(mat)
	var root := Node3D.new()
	root.name = "DebrisHitFX"
	root.set_meta("fx_kind", "DebrisHitFX")
	root.add_to_group("transient_fx")
	parent.add_child(root)
	root.global_position = pos + n * 0.03
	var hit_pos := root.global_position
	_small_dust(root, hit_pos, n, chip_dir, mat, 0.58, strength, "HitDust")
	var bits := 3 + int(minf(speed * 0.55, 5.0))
	match mat:
		VoxelMaterials.WOOD:
			splinters(root, hit_pos, chip_dir, bits, tint)
		VoxelMaterials.GLASS:
			glitter(root, hit_pos, chip_dir, bits + 2, tint)
		VoxelMaterials.METAL:
			grit(root, hit_pos, bits, tint, chip_dir, 1.0)
			if speed > 7.5:
				sparks(root, hit_pos, chip_dir, 3 + int(minf(speed * 0.35, 5.0)), Color(1.0, 0.92, 0.72))
		_:
			grit(root, hit_pos, bits, tint, chip_dir, 1.0)
	_free_later(parent.get_tree(), root, 1.7)
	FrameProfiler.leave()


## A landing from a falling piece. Every fast landing gets a small puff sized
## by speed and mass; a big slab also kicks a low dust cloud that rolls out
## along the road. Ground height comes from the real surface below the hit.
static func landing_fx(parent: Node, pos: Vector3, speed: float, mass: float, size: Vector3, mat: int, big := false) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	FrameProfiler.enter("vfx_spawn")
	var ground_y := BlastFX.ground_height(parent, pos)
	var gp := Vector3(pos.x, ground_y + 0.05, pos.z)
	var sm := _q_size()
	var lm := _q_life()
	var strength := clampf(speed / 11.0, 0.25, 1.7) * clampf(sqrt(maxf(mass, 1.0) / 30.0), 0.45, 1.6)
	# Piece 15: landing dust is dark and thin. Many pieces land at once, so
	# light dust here buried the charcoal blast smoke in a pale cloud.
	var tint := BlastFX.material_tint(mat).darkened(0.16).lerp(Color(0.22, 0.21, 0.20), 0.65).darkened(0.30)
	if mat == VoxelMaterials.GLASS:
		tint = Color(0.32, 0.36, 0.40)
	var root := Node3D.new()
	root.name = "LandingFX"
	root.set_meta("fx_kind", "LandingFX")
	root.add_to_group("transient_fx")
	parent.add_child(root)
	root.global_position = gp

	var puff := _acquire_burst()
	puff.name = "LandingPuff"
	var p := puff.process_material as ParticleProcessMaterial
	p.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	p.emission_ring_axis = Vector3.UP
	p.emission_ring_radius = (0.22 + 0.28 * strength) * sm
	p.emission_ring_inner_radius = 0.05
	p.emission_ring_height = 0.05
	p.direction = Vector3.UP
	p.spread = 86.0
	p.initial_velocity_min = 0.7
	p.initial_velocity_max = 1.7 + 2.2 * strength
	p.gravity = Vector3(WIND.x * 0.32, 0.16, WIND.z * 0.32)
	p.damping_min = 1.7
	p.damping_max = 3.0
	p.scale_min = 0.55
	p.scale_max = 1.15
	p.turbulence_enabled = true
	p.turbulence_noise_strength = 0.9
	p.turbulence_noise_scale = 3.0
	p.turbulence_noise_speed = Vector3.ONE * 0.28
	var q := puff.draw_pass_1 as QuadMesh
	q.size = Vector2(0.52, 0.52) * sm * (0.48 + 0.38 * clampf(strength, 0.3, 1.6))
	q.material = BlastFX.smoke_material()
	BlastFX.apply_ramp(puff, _dust_ramp(tint, clampf(0.035 + 0.015 * strength, 0.03, 0.07)))
	var life := clampf(1.0 * lm, 0.5, 1.4)
	puff.amount = _q_count(int(round(1.0 + 0.5 * strength)), 1, 3)
	puff.lifetime = life
	puff.one_shot = true
	puff.explosiveness = 0.90
	puff.randomness = 0.55
	puff.local_coords = false
	puff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	puff.visibility_aabb = AABB(Vector3(-5.0, -2.0, -5.0), Vector3(10.0, 8.0, 10.0))
	root.add_child(puff)
	puff.emitting = true
	_free_later(root.get_tree(), puff, life + 0.3)
	var root_delay := life + 0.4
	# A few chips of the same material hop out with the landing puff.
	var bits := 3 + int(minf(speed * 0.45, 4.0))
	match mat:
		VoxelMaterials.WOOD:
			splinters(root, gp + Vector3.UP * 0.08, Vector3.UP, bits, material_chip_tint(mat))
		VoxelMaterials.GLASS:
			glitter(root, gp + Vector3.UP * 0.08, Vector3.UP, bits + 1, material_chip_tint(mat))
		_:
			grit(root, gp + Vector3.UP * 0.08, bits, material_chip_tint(mat), Vector3.UP, clampf(0.55 + 0.35 * strength, 0.4, 1.1))

	if big:
		# Low dust cloud that rolls outward along the road instead of rising.
		var ring := QuadMesh.new()
		ring.size = Vector2(2.0, 2.0)
		var rmat := StandardMaterial3D.new()
		rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		rmat.albedo_texture = BlastFX.ring_texture()
		rmat.albedo_color = Color(tint.r * 1.2, tint.g * 1.2, tint.b * 1.2, 0.24)
		rmat.cull_mode = BaseMaterial3D.CULL_DISABLED
		rmat.disable_receive_shadows = true
		var ring_mesh := MeshInstance3D.new()
		ring_mesh.name = "LandingRing"
		ring_mesh.mesh = ring
		ring_mesh.material_override = rmat
		ring_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(ring_mesh)
		ring_mesh.position = Vector3(0.0, 0.035, 0.0)
		ring_mesh.basis = Basis(Vector3.RIGHT, -PI / 2.0)
		var ring_from := (1.0 + 0.35 * strength) * sm
		var ring_to := (3.4 + 0.7 * strength) * sm
		ring_mesh.scale = Vector3.ONE * ring_from
		var grow := ring_mesh.create_tween()
		grow.tween_property(ring_mesh, "scale", Vector3.ONE * ring_to, 0.85 * lm) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		var fade := ring_mesh.create_tween()
		fade.tween_interval(0.16 * lm)
		fade.tween_property(rmat, "albedo_color:a", 0.0, 0.95 * lm)
		_free_later(root.get_tree(), ring_mesh, 1.25 * lm + 0.25)

		var cloud := _acquire_burst()
		cloud.name = "LandingCloud"
		var c := cloud.process_material as ParticleProcessMaterial
		c.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
		c.emission_ring_axis = Vector3.UP
		c.emission_ring_radius = (0.65 + 0.30 * strength) * sm
		c.emission_ring_inner_radius = 0.10
		c.emission_ring_height = 0.10
		c.direction = Vector3.UP
		c.spread = 88.0
		c.initial_velocity_min = 1.2
		c.initial_velocity_max = 2.4 + 2.0 * strength
		# Very low rise: the cloud hugs the road and rolls out.
		c.gravity = Vector3(WIND.x * 0.42, 0.10, WIND.z * 0.42)
		c.damping_min = 1.8
		c.damping_max = 3.1
		c.scale_min = 0.7
		c.scale_max = 1.45
		c.turbulence_enabled = true
		c.turbulence_noise_strength = 1.3
		c.turbulence_noise_scale = 3.2
		c.turbulence_noise_speed = Vector3.ONE * 0.25
		var cq := cloud.draw_pass_1 as QuadMesh
		cq.size = Vector2(0.95, 0.95) * sm * (0.85 + 0.30 * clampf(strength, 0.5, 1.6))
		cq.material = BlastFX.smoke_material()
		# Piece 15: thinner, darker landing dust so it does not hide the
		# charcoal blast heart in a pale cloud.
		BlastFX.apply_ramp(cloud, _dust_ramp(tint, clampf(0.04 + 0.012 * strength, 0.04, 0.06)))
		var cloud_life := clampf(2.7 * lm, 1.5, 3.4)
		cloud.amount = _q_count(int(round(1.0 + 0.5 * strength)), 1, 3)
		cloud.lifetime = cloud_life
		cloud.one_shot = true
		cloud.explosiveness = 0.82
		cloud.randomness = 0.6
		cloud.local_coords = false
		cloud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cloud.visibility_aabb = AABB(Vector3(-9.0, -2.0, -9.0), Vector3(18.0, 9.0, 18.0))
		root.add_child(cloud)
		cloud.position = Vector3(0.0, 0.14, 0.0)
		cloud.emitting = true
		_free_later(root.get_tree(), cloud, cloud_life + 0.4)
		root_delay = maxf(root_delay, cloud_life + 0.6)
	_free_later(parent.get_tree(), root, maxf(root_delay, 1.5) + 0.2)
	FrameProfiler.leave()


## A piece split again: a quick flash, a puff and a shard burst whose shape and
## colour match the material. Called once per split, at the break line.
static func break_burst(parent: Node, pos: Vector3, dir: Vector3, mat: int, amount := 10, size := 1.0) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	FrameProfiler.enter("vfx_spawn")
	var n := dir.normalized() if dir.is_finite() and dir.length_squared() > 0.0001 else Vector3.UP
	var sm := _q_size()
	var tint := material_chip_tint(mat)
	var root := Node3D.new()
	root.name = "BreakFX"
	root.set_meta("fx_kind", "BreakFX")
	root.add_to_group("transient_fx")
	parent.add_child(root)
	root.global_position = pos + n * 0.06
	var hit_pos := root.global_position

	# Quick flash card: there for about two frames, white with the chip tint.
	var fq := QuadMesh.new()
	fq.size = Vector2(1.0, 1.0)
	var fmat := StandardMaterial3D.new()
	fmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	fmat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	fmat.billboard_keep_scale = true
	fmat.albedo_texture = BlastFX.soft_dot()
	fmat.albedo_color = Color(tint.r * 0.55 + 0.45, tint.g * 0.55 + 0.45, tint.b * 0.55 + 0.45, 0.85)
	fmat.emission_enabled = true
	fmat.emission = Color(tint.r, tint.g, tint.b)
	fmat.emission_energy_multiplier = 2.0
	fmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	fmat.disable_receive_shadows = true
	var flash := MeshInstance3D.new()
	flash.name = "BreakFlash"
	flash.mesh = fq
	flash.material_override = fmat
	flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(flash)
	var flash_size := clampf((0.75 + 0.25 * float(amount) / 10.0) * size, 0.45, 1.7) * sm
	flash.scale = Vector3.ONE * flash_size * 0.30
	var fgrow := flash.create_tween()
	fgrow.tween_property(flash, "scale", Vector3.ONE * flash_size, 0.12 * _q_life()) \
		.set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	var ffade := flash.create_tween()
	ffade.tween_property(fmat, "albedo_color:a", 0.0, 0.14 * _q_life())
	_free_later(root.get_tree(), flash, 0.30)

	var count := clampi(int(amount), 4, 24)
	match mat:
		VoxelMaterials.GLASS:
			glitter(root, hit_pos, n, count + 6, tint)
			_small_dust(root, hit_pos, n, n, mat, 0.28, 0.8, "BreakDust")
		VoxelMaterials.WOOD:
			splinters(root, hit_pos, n, count + 2, tint)
			_small_dust(root, hit_pos, n, n, mat, 0.55, 0.9, "BreakDust")
		VoxelMaterials.METAL:
			sparks(root, hit_pos, n, count + 2, Color(1.0, 0.91, 0.70))
			grit(root, hit_pos, maxi(3, count - 2), tint, n, 1.1)
		_:
			grit(root, hit_pos, count, tint, n, 1.1)
			_small_dust(root, hit_pos, n, n, mat, 0.68, 0.9, "BreakDust")
	_free_later(parent.get_tree(), root, 1.9)
	FrameProfiler.leave()


static func _prop_material(kind: String) -> int:
	match kind:
		"barrel", "tanker", "car", "lamp", "bin", "sign", "barrier", "bollard", "railing", "ac":
			return VoxelMaterials.METAL
		"fence", "crate", "table", "chair", "bench", "pallet", "planter":
			return VoxelMaterials.WOOD
	return VoxelMaterials.WOOD


## A prop reacts to being hit, pushed or destroyed. Barrels and cars throw
## metal sparks; a car also sheds glass glitter and dark tyre dust; fences and
## wooden props throw splinters and brown dust. event is "hit", "push" or
## "break". Every layer scales with the preset and frees itself.
static func prop_react(parent: Node, pos: Vector3, kind: String, strength := 1.0, dir := Vector3.UP, event := "hit") -> void:
	if parent == null or not parent.is_inside_tree():
		return
	FrameProfiler.enter("vfx_spawn")
	var d := dir.normalized() if dir.is_finite() and dir.length_squared() > 0.0001 else Vector3.UP
	var boost := 1.3 if event == "break" else (0.55 if event == "push" else 1.0)
	var s := clampf(strength, 0.3, 1.5) * boost
	var mat := _prop_material(kind)
	var tint := material_chip_tint(mat)
	var root := Node3D.new()
	root.name = "PropReactFX"
	root.set_meta("fx_kind", "PropReactFX")
	root.add_to_group("transient_fx")
	parent.add_child(root)
	root.global_position = pos
	var chip_dir := (d * 0.55 + Vector3.UP * 0.45).normalized()
	match kind:
		"barrel", "tanker":
			sparks(root, pos, chip_dir, int(6.0 + 6.0 * s), Color(1.0, 0.90, 0.66))
			_small_dust(root, pos, d, chip_dir, mat, 0.40 + (0.25 if event == "break" else 0.0), s, "PropDust")
			if event == "break":
				grit(root, pos, int(5.0 + 4.0 * s), tint, chip_dir, 1.1)
				_add_impact_ring(root, d, (0.65 + 0.25 * s) * _q_size(), 0.20 * _q_life(), tint, mat)
		"car":
			sparks(root, pos, chip_dir, int(5.0 + 5.0 * s), Color(1.0, 0.88, 0.62))
			glitter(root, pos, chip_dir, int(6.0 + 6.0 * s), material_chip_tint(VoxelMaterials.GLASS))
			_small_dust(root, pos, d, chip_dir, VoxelMaterials.ASPHALT, 0.42 + (0.25 if event == "break" else 0.0), s, "PropDust")
			if event == "break":
				_add_impact_ring(root, d, (0.85 + 0.30 * s) * _q_size(), 0.22 * _q_life(), tint, mat)
		"fence", "crate", "table", "chair", "bench", "pallet", "planter":
			splinters(root, pos, chip_dir, int(5.0 + 5.0 * s), tint)
			_small_dust(root, pos, d, chip_dir, mat, 0.42 + (0.28 if event == "break" else 0.0), s, "PropDust")
			if event == "break":
				grit(root, pos, int(4.0 + 3.0 * s), tint, chip_dir, 0.9)
				_add_impact_ring(root, d, (0.60 + 0.25 * s) * _q_size(), 0.18 * _q_life(), tint, mat)
		_:
			sparks(root, pos, chip_dir, int(4.0 + 4.0 * s), Color(1.0, 0.90, 0.68))
			_small_dust(root, pos, d, chip_dir, mat, 0.30, s, "PropDust")
			if event != "push":
				_add_impact_ring(root, d, (0.48 + 0.20 * s) * _q_size(), 0.16 * _q_life(), tint, mat)
	_free_later(parent.get_tree(), root, 2.1)
	FrameProfiler.leave()


static func _dust_ramp(tint: Color, peak: float) -> GradientTexture1D:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.12, 0.45, 0.78, 1.0])
	gradient.colors = PackedColorArray([
		Color(tint.r * 1.08, tint.g * 1.06, tint.b * 1.04, 0.0),
		Color(tint.r * 1.10, tint.g * 1.08, tint.b * 1.06, peak),
		Color(tint.r, tint.g, tint.b, peak * 0.78),
		Color(tint.r * 1.10, tint.g * 1.10, tint.b * 1.12, peak * 0.34),
		Color(tint.r * 1.18, tint.g * 1.18, tint.b * 1.20, 0.0),
	])
	var texture := GradientTexture1D.new()
	texture.gradient = gradient
	return texture


## Removes every short-lived effect from the map (used by RESET MAP).
static func clear_transient(tree: SceneTree) -> void:
	_trails_alive = 0
	if tree == null:
		return
	for node in tree.get_nodes_in_group("transient_fx"):
		if not is_instance_valid(node):
			continue
		if bool(node.get_meta("puff_pooled", false)):
			BlastFX.release_puff(node)
		elif bool(node.get_meta("fx_burst_pooled", false)):
			release_burst(node)
		else:
			BlastFX.reclaim_puffs_under(node)
			reclaim_bursts_under(node)
			node.queue_free()


## Streak material for sparks: no material billboard, because the particle's
## transform_align faces the quad to the camera and aims Y along its velocity.
static func _spark_material_or_create() -> StandardMaterial3D:
	if _spark_material != null:
		return _spark_material
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = _soft_dot()
	mat.albedo_color = Color(1.0, 1.0, 1.0, 1.0)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_receive_shadows = true
	_spark_material = mat
	return _spark_material


## Round billboard material for slow falling embers.
static func _ember_material_or_create() -> StandardMaterial3D:
	if _ember_material != null:
		return _ember_material
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.billboard_keep_scale = true
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = _soft_dot()
	mat.albedo_color = Color(1.0, 1.0, 1.0, 1.0)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_receive_shadows = true
	_ember_material = mat
	return _ember_material


static func _grit_material_or_create() -> StandardMaterial3D:
	if _grit_material != null:
		return _grit_material
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.55, 0.52, 0.48, 1.0)
	mat.roughness = 1.0
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_receive_shadows = true
	_grit_material = mat
	return _grit_material


static func _dust_material_or_create() -> StandardMaterial3D:
	if _dust_material != null:
		return _dust_material
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.billboard_keep_scale = true
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = _soft_dot()
	mat.albedo_color = Color(1.0, 1.0, 1.0, 1.0)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_receive_shadows = true
	_dust_material = mat
	return _dust_material


static func _soft_dot() -> Texture2D:
	if _soft_texture != null:
		return _soft_texture
	var gradient := Gradient.new()
	gradient.set_color(0, Color(1.0, 1.0, 1.0, 1.0))
	gradient.set_color(0.55, Color(1.0, 1.0, 1.0, 0.55))
	gradient.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	texture.width = 64
	texture.height = 64
	_soft_texture = texture
	return _soft_texture
