class_name FireFX
extends RefCounted

## Flames, rising smoke, embers and heat shimmer. Used by the fire system.

static var _flame_material: StandardMaterial3D
static var _flame_texture: Texture2D
static var _smoke_material: StandardMaterial3D
static var _ember_material: StandardMaterial3D
static var _shimmer_material: ShaderMaterial


static func spawn(parent: Node, pos: Vector3, size: float, life: float) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var root := Node3D.new()
	root.name = "Fire"
	root.add_to_group("transient_fx")
	parent.add_child(root)
	root.global_position = pos

	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = 0.22 * size
	process.direction = Vector3.UP
	process.spread = 25.0
	process.initial_velocity_min = 0.5
	process.initial_velocity_max = 1.6
	process.gravity = Vector3(0.0, 1.6, 0.0)
	process.damping_min = 0.4
	process.damping_max = 1.0
	process.scale_min = 0.5 * size
	process.scale_max = 1.1 * size

	var ramp := Gradient.new()
	ramp.set_color(0, Color(1.0, 0.85, 0.35, 1.0))
	ramp.set_color(1, Color(0.75, 0.12, 0.02, 0.0))
	var ramp_texture := GradientTexture1D.new()
	ramp_texture.gradient = ramp
	process.color_ramp = ramp_texture

	var quad := QuadMesh.new()
	quad.size = Vector2(0.5, 0.5)
	quad.material = _flame_material_or_create()

	var flame := GPUParticles3D.new()
	flame.name = "Flame"
	flame.amount = 16
	flame.lifetime = 0.8
	flame.explosiveness = 0.2
	flame.randomness = 0.5
	flame.local_coords = false
	flame.process_material = process
	flame.draw_pass_1 = quad
	flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	flame.visibility_aabb = AABB(Vector3(-2.0, -1.0, -2.0), Vector3(4.0, 4.0, 4.0))
	root.add_child(flame)
	flame.emitting = true

	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.55, 0.18)
	light.light_energy = 1.8 * size
	light.omni_range = 3.5 * size
	light.shadow_enabled = false
	root.add_child(light)

	var tween := light.create_tween()
	tween.tween_property(light, "light_energy", 0.0, life)
	parent.get_tree().create_timer(life).timeout.connect(root.queue_free)


## Grey smoke that rises off burning wood.
static func smoke(parent: Node, pos: Vector3, size: float) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = 0.35 * size
	process.direction = Vector3.UP
	process.spread = 18.0
	process.initial_velocity_min = 0.8
	process.initial_velocity_max = 1.8
	process.gravity = Vector3(0.0, 0.5, 0.0)
	process.damping_min = 0.3
	process.damping_max = 0.8
	process.scale_min = 1.0
	process.scale_max = 2.2

	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.24, 0.22, 0.20, 0.0))
	ramp.set_color(0.25, Color(0.28, 0.26, 0.24, 0.42))
	ramp.set_color(1, Color(0.42, 0.41, 0.40, 0.0))
	var ramp_texture := GradientTexture1D.new()
	ramp_texture.gradient = ramp
	process.color_ramp = ramp_texture

	var quad := QuadMesh.new()
	quad.size = Vector2(1.4, 1.4)
	quad.material = _smoke_material_or_create()

	var smoke := GPUParticles3D.new()
	smoke.name = "Smoke"
	smoke.amount = 14
	smoke.lifetime = 4.0
	smoke.explosiveness = 0.25
	smoke.randomness = 0.6
	smoke.local_coords = false
	smoke.process_material = process
	smoke.draw_pass_1 = quad
	smoke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	smoke.visibility_aabb = AABB(Vector3(-5.0, -2.0, -5.0), Vector3(10.0, 12.0, 10.0))
	smoke.add_to_group("transient_fx")
	parent.add_child(smoke)
	smoke.global_position = pos
	smoke.emitting = true
	parent.get_tree().create_timer(5.2).timeout.connect(smoke.queue_free)


## Small orange embers that jump out of the fire.
static func embers(parent: Node, pos: Vector3, amount: int) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = 0.35
	process.direction = Vector3.UP
	process.spread = 55.0
	process.initial_velocity_min = 1.5
	process.initial_velocity_max = 4.0
	process.gravity = Vector3(0.0, 1.2, 0.0)
	process.damping_min = 0.5
	process.damping_max = 1.5
	process.scale_min = 0.4
	process.scale_max = 0.9

	var ramp := Gradient.new()
	ramp.set_color(0, Color(1.0, 0.85, 0.45, 1.0))
	ramp.set_color(1, Color(1.0, 0.20, 0.03, 0.0))
	var ramp_texture := GradientTexture1D.new()
	ramp_texture.gradient = ramp
	process.color_ramp = ramp_texture

	var quad := QuadMesh.new()
	quad.size = Vector2(0.06, 0.06)
	quad.material = _ember_material_or_create()

	var sparks := GPUParticles3D.new()
	sparks.name = "Embers"
	sparks.amount = amount
	sparks.lifetime = 1.6
	sparks.one_shot = true
	sparks.explosiveness = 0.8
	sparks.local_coords = false
	sparks.process_material = process
	sparks.draw_pass_1 = quad
	sparks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sparks.visibility_aabb = AABB(Vector3(-5.0, -3.0, -5.0), Vector3(10.0, 10.0, 10.0))
	sparks.add_to_group("transient_fx")
	parent.add_child(sparks)
	sparks.global_position = pos
	sparks.emitting = true
	parent.get_tree().create_timer(2.2).timeout.connect(sparks.queue_free)


## Two wobbling sheets that warp the view over a fire.
static func shimmer(parent: Node, pos: Vector3, size: float) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var root := Node3D.new()
	root.name = "HeatShimmer"
	root.add_to_group("transient_fx")
	parent.add_child(root)
	root.global_position = pos
	for i in 2:
		var quad := QuadMesh.new()
		quad.size = Vector2(1.6, 1.8) * size
		var mesh := MeshInstance3D.new()
		mesh.mesh = quad
		mesh.material_override = _shimmer_material_or_create()
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mesh.position = Vector3(0.0, 0.9 * size, -0.1 * float(i))
		mesh.rotation_degrees = Vector3(0.0, 18.0 * float(i), 0.0)
		root.add_child(mesh)
	parent.get_tree().create_timer(3.0).timeout.connect(root.queue_free)


static func _flame_material_or_create() -> StandardMaterial3D:
	if _flame_material != null:
		return _flame_material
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
	_flame_material = mat
	return _flame_material


static func _smoke_material_or_create() -> StandardMaterial3D:
	if _smoke_material != null:
		return _smoke_material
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
	_smoke_material = mat
	return _smoke_material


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
	mat.albedo_color = Color(1.0, 1.0, 1.0, 1.0)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_receive_shadows = true
	_ember_material = mat
	return _ember_material


static func _shimmer_material_or_create() -> ShaderMaterial:
	if _shimmer_material != null:
		return _shimmer_material
	_shimmer_material = ShaderMaterial.new()
	_shimmer_material.shader = load("res://shaders/heat_shimmer.gdshader")
	return _shimmer_material


static func _soft_dot() -> Texture2D:
	if _flame_texture != null:
		return _flame_texture
	var gradient := Gradient.new()
	gradient.set_color(0, Color(1.0, 1.0, 1.0, 1.0))
	gradient.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	texture.width = 64
	texture.height = 64
	_flame_texture = texture
	return _flame_texture
