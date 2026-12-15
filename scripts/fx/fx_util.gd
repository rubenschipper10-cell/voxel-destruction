class_name FXUtil
extends RefCounted

## Small shared helpers for the weapon effects: surface alignment, sparks,
## grit that comes off a piece when it lands, and the dust trail behind a big
## piece that flies out of a blast.

static var _spark_material: StandardMaterial3D
static var _grit_material: StandardMaterial3D
static var _dust_material: StandardMaterial3D
static var _grit_mesh: BoxMesh
static var _soft_texture: Texture2D
## Live dust trails. A collapse can throw many bodies at once, and a particle
## system on each one would cost more than the dust is worth. The cap keeps
## the pieces the eye follows and drops the rest.
static var _trails_alive := 0
const MAX_TRAILS := 36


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


## A short burst of hot sparks that fly along dir. Frees itself.
static func sparks(parent: Node, pos: Vector3, dir: Vector3, amount: int, tint := Color(1.0, 0.92, 0.60)) -> void:
	if parent == null or not parent.is_inside_tree() or amount <= 0:
		return
	var burst := GPUParticles3D.new()
	burst.name = "Sparks"
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_POINT
	process.direction = dir.normalized() if dir.length_squared() > 0.0001 else Vector3.UP
	process.spread = 62.0
	process.initial_velocity_min = 3.0
	process.initial_velocity_max = 10.0
	process.gravity = Vector3(0.0, -11.0, 0.0)
	process.damping_min = 1.0
	process.damping_max = 2.5
	process.scale_min = 0.5
	process.scale_max = 1.2
	var ramp := Gradient.new()
	ramp.set_color(0, tint)
	ramp.set_color(0.55, Color(tint.r, tint.g * 0.55, 0.10, 0.85))
	ramp.set_color(1, Color(tint.r * 0.8, tint.g * 0.2, 0.04, 0.0))
	var ramp_texture := GradientTexture1D.new()
	ramp_texture.gradient = ramp
	process.color_ramp = ramp_texture

	var quad := QuadMesh.new()
	quad.size = Vector2(0.055, 0.055)
	quad.material = _spark_material_or_create()

	burst.amount = clampi(amount, 2, 48)
	burst.lifetime = 0.7
	burst.one_shot = true
	burst.explosiveness = 1.0
	burst.local_coords = false
	burst.process_material = process
	burst.draw_pass_1 = quad
	burst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	burst.visibility_aabb = AABB(Vector3(-7.0, -7.0, -7.0), Vector3(14.0, 14.0, 14.0))
	parent.add_child(burst)
	burst.global_position = pos
	burst.emitting = true
	burst.add_to_group("transient_fx")
	parent.get_tree().create_timer(1.3).timeout.connect(burst.queue_free)


## Slow, bright embers that float up out of a fire and drift with the wind.
## They live longer than sparks and flicker down to a dark red.
static func embers(parent: Node, pos: Vector3, dir: Vector3, amount: int, tint := Color(1.0, 0.62, 0.20)) -> void:
	if parent == null or not parent.is_inside_tree() or amount <= 0:
		return
	var burst := GPUParticles3D.new()
	burst.name = "Embers"
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = 0.55
	process.direction = dir.normalized() if dir.length_squared() > 0.0001 else Vector3.UP
	process.spread = 52.0
	process.initial_velocity_min = 1.2
	process.initial_velocity_max = 4.6
	process.gravity = Vector3(1.1, 0.75, 0.4)
	process.damping_min = 0.5
	process.damping_max = 1.4
	process.scale_min = 0.5
	process.scale_max = 1.4
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.12, 0.55, 1.0])
	ramp.colors = PackedColorArray([
		Color(tint.r, tint.g, tint.b, 0.0),
		tint,
		Color(tint.r * 0.95, tint.g * 0.42, 0.08, 0.9),
		Color(tint.r * 0.55, tint.g * 0.12, 0.02, 0.0),
	])
	var ramp_texture := GradientTexture1D.new()
	ramp_texture.gradient = ramp
	process.color_ramp = ramp_texture

	var quad := QuadMesh.new()
	quad.size = Vector2(0.075, 0.075)
	quad.material = _spark_material_or_create()

	burst.amount = clampi(amount, 2, 40)
	burst.lifetime = 2.3
	burst.one_shot = true
	burst.explosiveness = 0.8
	burst.local_coords = false
	burst.process_material = process
	burst.draw_pass_1 = quad
	burst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	burst.visibility_aabb = AABB(Vector3(-10.0, -4.0, -10.0), Vector3(20.0, 16.0, 20.0))
	parent.add_child(burst)
	burst.global_position = pos
	burst.emitting = true
	burst.add_to_group("transient_fx")
	parent.get_tree().create_timer(2.8).timeout.connect(burst.queue_free)


## Small dark chips of dirt and rubble that jump off an impact.
static func grit(parent: Node, pos: Vector3, amount := 8, tint := Color(0.50, 0.47, 0.43)) -> void:
	if parent == null or not parent.is_inside_tree() or amount <= 0:
		return
	var burst := GPUParticles3D.new()
	burst.name = "Grit"
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = 0.22
	process.direction = Vector3.UP
	process.spread = 78.0
	process.initial_velocity_min = 2.0
	process.initial_velocity_max = 5.5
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

	var quad := QuadMesh.new()
	quad.size = Vector2(0.09, 0.09)
	quad.material = _grit_material_or_create()

	burst.amount = clampi(amount, 3, 26)
	burst.lifetime = 1.1
	burst.one_shot = true
	burst.explosiveness = 0.95
	burst.local_coords = false
	burst.process_material = process
	burst.draw_pass_1 = quad
	burst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	burst.visibility_aabb = AABB(Vector3(-6.0, -3.0, -6.0), Vector3(12.0, 9.0, 12.0))
	parent.add_child(burst)
	burst.global_position = pos
	burst.emitting = true
	burst.add_to_group("transient_fx")
	parent.get_tree().create_timer(1.6).timeout.connect(burst.queue_free)


## A thin dust trail that hangs behind one big piece that flies out of a blast.
static func trail(body: Node3D, tint: Color) -> void:
	if body == null or not body.is_inside_tree() or _trails_alive >= MAX_TRAILS:
		return
	_trails_alive += 1
	var trail := GPUParticles3D.new()
	trail.name = "DebrisTrail"
	var process := ParticleProcessMaterial.new()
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
	ramp.set_color(0, Color(tint.r * 1.2, tint.g * 1.1, tint.b, 0.55))
	ramp.set_color(1, Color(tint.r, tint.g, tint.b, 0.0))
	var ramp_texture := GradientTexture1D.new()
	ramp_texture.gradient = ramp
	process.color_ramp = ramp_texture

	var quad := QuadMesh.new()
	quad.size = Vector2(0.7, 0.7)
	quad.material = _dust_material_or_create()

	trail.amount = 12
	trail.lifetime = 0.7
	trail.explosiveness = 0.2
	trail.local_coords = false
	trail.process_material = process
	trail.draw_pass_1 = quad
	trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	trail.visibility_aabb = AABB(Vector3(-3.0, -3.0, -3.0), Vector3(6.0, 6.0, 6.0))
	trail.emitting = false
	body.add_child(trail)
	trail.add_to_group("transient_fx")
	trail.emitting = true
	var tree := body.get_tree()
	var trail_id := trail.get_instance_id()
	tree.create_timer(0.9).timeout.connect(func() -> void:
		var node = instance_from_id(trail_id)
		if node != null:
			node.emitting = false
	)
	tree.create_timer(1.9).timeout.connect(func() -> void:
		_trails_alive = maxi(0, _trails_alive - 1)
		var node = instance_from_id(trail_id)
		if node != null:
			node.queue_free()
	)


## Removes every short-lived effect from the map (used by RESET MAP).
static func clear_transient(tree: SceneTree) -> void:
	_trails_alive = 0
	if tree == null:
		return
	for node in tree.get_nodes_in_group("transient_fx"):
		if is_instance_valid(node):
			node.queue_free()


static func _spark_material_or_create() -> StandardMaterial3D:
	if _spark_material != null:
		return _spark_material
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
	_spark_material = mat
	return _spark_material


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
