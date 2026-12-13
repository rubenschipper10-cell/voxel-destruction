class_name BlastFX
extends RefCounted

## A real blast, built from parts: a fast hot core with a strong light flash, a
## thin shockwave ring that races out and kicks up a dust ring on the ground,
## thick smoke that rises, rolls and drifts for several seconds, sparks and
## burning grit. Camera shake and a white screen edge fall off with distance.
## quality 0..3 comes from the graphics preset and scales the amount.

static var quality := 1
static var stats := {"core": 0, "smoke": 0, "ring": 0, "sparks": 0, "dust": 0}

## Wind that the smoke drifts with. Fire and smoke share it.
const WIND := Vector3(0.85, 0.0, 0.32)

const PROFILES := {
	"rocket": {"scale": 1.0, "core": 1.35, "light": 26.0, "smoke": 1.0, "ring": 1.0, "shake": 0.62, "flash": 0.55},
	"c4": {"scale": 1.45, "core": 1.7, "light": 34.0, "smoke": 1.2, "ring": 1.3, "shake": 0.85, "flash": 0.75},
	"barrel": {"scale": 0.8, "core": 0.95, "light": 18.0, "smoke": 0.8, "ring": 0.7, "shake": 0.38, "flash": 0.35},
	"tanker": {"scale": 2.3, "core": 2.5, "light": 62.0, "smoke": 1.8, "ring": 1.9, "shake": 1.0, "flash": 1.0},
	"sonic": {"scale": 0.5, "core": 0.4, "light": 6.0, "smoke": 0.4, "ring": 0.9, "shake": 0.12, "flash": 0.08},
	"hammer": {"scale": 0.45, "core": 0.3, "light": 4.0, "smoke": 0.25, "ring": 0.0, "shake": 0.08, "flash": 0.0},
}

static var _dot_texture: Texture2D
static var _smoke_material: StandardMaterial3D
static var _hot_material: StandardMaterial3D
static var _ring_material: StandardMaterial3D


static func spawn(parent: Node, pos: Vector3, profile := "rocket") -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var data: Dictionary = PROFILES.get(profile, PROFILES["rocket"])
	var scale: float = data["scale"]
	var root := Node3D.new()
	root.name = "BlastFX"
	root.add_to_group("transient_fx")
	parent.add_child(root)
	root.global_position = pos

	_core(root, Vector3.ZERO, data["core"], scale)
	_flash_light(root, data["light"], scale)
	if float(data["ring"]) > 0.0:
		_ring(root, float(data["ring"]) * scale)
		_ground_ring(root, float(data["ring"]) * scale)
	_smoke(root, scale, data["smoke"])
	_sparks(root, scale)
	_screen_and_shake(parent, pos, data)

	stats["core"] += 1
	stats["smoke"] += 1
	if float(data["ring"]) > 0.0:
		stats["ring"] += 1
	stats["sparks"] += 1
	stats["dust"] += 1

	var tree := parent.get_tree()
	if tree != null:
		tree.create_timer(9.5).timeout.connect(root.queue_free)


## A big, slow cloud for a falling building. It grows and settles.
static func spawn_dust_cloud(parent: Node, pos: Vector3, size: float) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var amount := _scaled(64)
	var cloud := _particles(amount, 6.5, 5.0 * clampf(size, 0.6, 3.0), false)
	cloud.name = "CollapseDust"
	cloud.add_to_group("transient_fx")
	parent.add_child(cloud)
	cloud.global_position = pos
	cloud.emitting = true
	parent.get_tree().create_timer(7.0).timeout.connect(cloud.queue_free)
	stats["dust"] += 1


## Soft glow and light left on hot cells after a blast or a laser hit.
static func spawn_hotspot(parent: Node, pos: Vector3, radius: float, duration: float) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var root := Node3D.new()
	root.name = "Hotspot"
	root.add_to_group("transient_fx")
	parent.add_child(root)
	root.global_position = pos

	var mesh := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = radius * 2.0
	mesh.mesh = sphere
	var mat := _hot_material_or_create().duplicate() as StandardMaterial3D
	mesh.material_override = mat
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mesh)

	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.45, 0.12)
	light.light_energy = 3.0
	light.omni_range = radius * 4.0
	light.shadow_enabled = false
	root.add_child(light)

	var tween := mesh.create_tween()
	tween.set_parallel(true)
	tween.tween_property(mesh, "scale", Vector3.ONE * 0.2, duration)
	tween.tween_property(mat, "albedo_color:a", 0.0, duration)
	tween.tween_property(light, "light_energy", 0.0, duration)
	root.get_tree().create_timer(duration + 0.2).timeout.connect(root.queue_free)


static func spawn_smoke(parent: Node, pos: Vector3, strength: float) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var puff := _particles(_scaled(int(8.0 * strength + 4.0)), 1.4, 0.9 + strength * 0.6, false)
	puff.name = "MuzzleSmoke"
	puff.add_to_group("transient_fx")
	parent.add_child(puff)
	puff.global_position = pos
	puff.emitting = true
	parent.get_tree().create_timer(1.8).timeout.connect(puff.queue_free)
	stats["dust"] += 1


## Removes every short-lived effect from the map (used by RESET MAP).
static func clear_all(tree: SceneTree) -> void:
	FXUtil.clear_transient(tree)


# --- parts -------------------------------------------------------------------

## The hot core: bright, expands fast and dies in about 0.15 s.
static func _core(root: Node3D, pos: Vector3, size: float, scale: float) -> void:
	var sphere := SphereMesh.new()
	sphere.radius = 0.45 * size
	sphere.height = 0.9 * size
	sphere.radial_segments = 16
	sphere.rings = 8
	var mesh := MeshInstance3D.new()
	mesh.name = "BlastCore"
	mesh.mesh = sphere
	var mat := _hot_material_or_create().duplicate() as StandardMaterial3D
	mat.emission_energy_multiplier = 6.0
	mesh.material_override = mat
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mesh)
	mesh.position = pos
	mesh.scale = Vector3.ONE * 0.35

	var inner := MeshInstance3D.new()
	var inner_sphere := SphereMesh.new()
	inner_sphere.radius = 0.26 * size
	inner_sphere.height = 0.52 * size
	inner.mesh = inner_sphere
	var white := _hot_material_or_create().duplicate() as StandardMaterial3D
	white.albedo_color = Color(1.0, 0.96, 0.86, 1.0)
	white.emission = Color(1.0, 0.93, 0.78)
	white.emission_energy_multiplier = 12.0
	inner.material_override = white
	inner.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(inner)
	inner.position = pos

	var tween := mesh.create_tween()
	tween.set_parallel(true)
	tween.tween_property(mesh, "scale", Vector3.ONE * (1.7 + scale * 0.5), 0.13)
	tween.tween_property(mat, "emission_energy_multiplier", 0.4, 0.15)
	tween.tween_property(mat, "albedo_color:a", 0.0, 0.16)
	var inner_tween := inner.create_tween()
	inner_tween.set_parallel(true)
	inner_tween.tween_property(inner, "scale", Vector3.ONE * 2.2, 0.09)
	inner_tween.tween_property(white, "albedo_color:a", 0.0, 0.11)
	inner_tween.tween_property(white, "emission_energy_multiplier", 0.0, 0.11)
	root.get_tree().create_timer(0.28).timeout.connect(mesh.queue_free)
	root.get_tree().create_timer(0.22).timeout.connect(inner.queue_free)


## Strong light flash that lights the street, gone in about 0.18 s.
static func _flash_light(root: Node3D, energy: float, scale: float) -> void:
	var light := OmniLight3D.new()
	light.name = "BlastLight"
	light.light_color = Color(1.0, 0.70, 0.40)
	light.light_energy = energy
	light.omni_range = 9.0 + 7.0 * scale
	light.omni_attenuation = 0.8
	light.shadow_enabled = false
	root.add_child(light)
	var tween := light.create_tween()
	tween.tween_property(light, "light_energy", 0.0, 0.18)
	root.get_tree().create_timer(0.3).timeout.connect(light.queue_free)


## A thin ring that races outward and fades.
static func _ring(root: Node3D, scale: float) -> void:
	var torus := TorusMesh.new()
	torus.inner_radius = 0.42
	torus.outer_radius = 0.56
	torus.rings = 16
	torus.ring_segments = 32
	var mesh := MeshInstance3D.new()
	mesh.name = "ShockRing"
	mesh.mesh = torus
	mesh.material_override = _ring_material_or_create()
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mesh)
	mesh.position = Vector3(0.0, 0.5, 0.0)
	mesh.scale = Vector3.ONE * 0.5
	var tween := mesh.create_tween()
	tween.set_parallel(true)
	tween.tween_property(mesh, "scale", Vector3(1.0, 1.4, 1.0) * (7.5 * scale), 0.34)
	tween.tween_property(mesh, "transparency", 1.0, 0.36)
	root.get_tree().create_timer(0.45).timeout.connect(mesh.queue_free)


## Low dust that kicks up around the blast and runs outward along the ground.
static func _ground_ring(root: Node3D, scale: float) -> void:
	var count := 9 if quality < 2 else 13
	for i in count:
		var angle := TAU * float(i) / float(count) + randf_range(-0.2, 0.2)
		var dir := Vector3(cos(angle), 0.0, sin(angle))
		var puff := _particles(_scaled(7), 1.7, 1.5 + scale * 0.9, false)
		puff.name = "GroundDust"
		var process: ParticleProcessMaterial = puff.process_material
		process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		process.emission_sphere_radius = 0.3
		process.direction = (dir + Vector3.UP * 0.18).normalized()
		process.spread = 16.0
		process.initial_velocity_min = 3.5 * scale + 2.0
		process.initial_velocity_max = 7.0 * scale + 3.0
		process.gravity = Vector3(0.0, -0.8, 0.0)
		process.damping_min = 1.8
		process.damping_max = 3.4
		process.scale_min = 0.7
		process.scale_max = 1.6
		root.add_child(puff)
		puff.position = dir * 0.7 * scale + Vector3(0.0, 0.12, 0.0)
		puff.emitting = true


## Thick smoke that rises, rolls and drifts with the wind for 4 to 8 s.
static func _smoke(root: Node3D, scale: float, factor: float) -> void:
	var amount := _scaled(int(16.0 * factor))
	var smoke := _particles(amount, 7.0 * clampf(0.85 + scale * 0.12, 0.8, 1.2), 4.2 * scale, true)
	smoke.name = "BlastSmoke"
	root.add_child(smoke)
	var process: ParticleProcessMaterial = smoke.process_material
	process.emission_sphere_radius = 0.55 * scale
	process.direction = Vector3(0.0, 1.0, 0.0)
	process.spread = 42.0
	process.initial_velocity_min = 2.2 * scale
	process.initial_velocity_max = 5.6 * scale
	process.gravity = Vector3(WIND.x * 0.9, 1.15, WIND.z * 0.9)
	process.damping_min = 0.5
	process.damping_max = 1.5

	var dark := Gradient.new()
	dark.set_color(0, Color(0.26, 0.23, 0.20, 0.0))
	dark.set_color(0.12, Color(0.22, 0.20, 0.18, 0.80))
	dark.set_color(0.55, Color(0.34, 0.32, 0.30, 0.55))
	dark.set_color(1, Color(0.46, 0.45, 0.44, 0.0))
	var ramp := GradientTexture1D.new()
	ramp.gradient = dark
	process.color_ramp = ramp
	smoke.emitting = true

	# A lighter, faster dust rolling out under the smoke.
	var dust := _particles(_scaled(int(14.0 * factor)), 4.6, 3.4 * scale, false)
	dust.name = "BlastDust"
	root.add_child(dust)
	var dprocess: ParticleProcessMaterial = dust.process_material
	dprocess.emission_sphere_radius = 0.9 * scale
	dprocess.direction = Vector3(0.0, 0.35, 0.0)
	dprocess.spread = 80.0
	dprocess.initial_velocity_min = 3.0 * scale
	dprocess.initial_velocity_max = 6.5 * scale
	dprocess.gravity = Vector3(WIND.x * 0.4, 0.25, WIND.z * 0.4)
	var light_ramp := Gradient.new()
	light_ramp.set_color(0, Color(0.62, 0.56, 0.48, 0.0))
	light_ramp.set_color(0.1, Color(0.66, 0.60, 0.52, 0.62))
	light_ramp.set_color(1, Color(0.60, 0.56, 0.50, 0.0))
	var lramp := GradientTexture1D.new()
	lramp.gradient = light_ramp
	dprocess.color_ramp = lramp
	dust.emitting = true


static func _sparks(root: Node3D, scale: float) -> void:
	var amount := _scaled(int(26.0 * scale))
	FXUtil.sparks(root, Vector3.ZERO, Vector3.UP, amount, Color(1.0, 0.90, 0.55))
	FXUtil.grit(root, Vector3.ZERO, _scaled(int(18.0 * scale)), Color(0.35, 0.33, 0.31))


## Camera shake and a white hot edge on the screen, both weaker with distance.
static func _screen_and_shake(parent: Node, pos: Vector3, data: Dictionary) -> void:
	var camera := parent.get_viewport().get_camera_3d() if parent.get_viewport() != null else null
	var dist := 40.0
	if camera != null:
		dist = camera.global_position.distance_to(pos)
	var falloff := clampf(1.0 - dist / 48.0, 0.0, 1.0)
	falloff *= falloff
	var player := parent.get_tree().get_first_node_in_group("player")
	if player != null and player.has_method("add_trauma"):
		player.add_trauma(float(data["shake"]) * falloff)
	if falloff > 0.02:
		PostFX.screen_flash(float(data["flash"]) * falloff)


# --- particle base -----------------------------------------------------------

static func _scaled(amount: int) -> int:
	return maxi(4, int(float(amount) * (0.55 + 0.3 * float(quality))))


static func _particles(amount: int, lifetime: float, scale: float, smoke: bool) -> GPUParticles3D:
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = 0.4 * scale
	process.direction = Vector3(0.0, 1.0, 0.0)
	process.spread = 95.0
	process.initial_velocity_min = 0.8 * scale
	process.initial_velocity_max = 3.2 * scale
	process.gravity = Vector3(0.0, 0.35 if smoke else -0.25, 0.0)
	process.damping_min = 1.2
	process.damping_max = 3.0
	process.scale_min = 0.7 * scale
	process.scale_max = 1.5 * scale
	process.particle_flag_rotate_y = true
	process.angle_min = 0.0
	process.angle_max = 360.0

	var scale_curve := Curve.new()
	scale_curve.add_point(Vector2(0.0, 0.35))
	scale_curve.add_point(Vector2(0.25, 1.0))
	scale_curve.add_point(Vector2(1.0, 2.1))
	var scale_texture := CurveTexture.new()
	scale_texture.curve = scale_curve
	process.scale_curve = scale_texture

	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.80, 0.75, 0.68, 0.0))
	ramp.set_color(0.08, Color(0.78, 0.74, 0.68, 0.78))
	ramp.set_color(1, Color(0.62, 0.60, 0.58, 0.0))
	var ramp_texture := GradientTexture1D.new()
	ramp_texture.gradient = ramp
	process.color_ramp = ramp_texture

	var quad := QuadMesh.new()
	quad.size = Vector2(1.8, 1.8) * (1.0 + scale * 0.12)
	quad.material = _smoke_material_or_create()

	var particles := GPUParticles3D.new()
	particles.amount = amount
	particles.lifetime = lifetime
	particles.one_shot = true
	particles.explosiveness = 0.75
	particles.randomness = 0.6
	particles.fixed_fps = 0
	particles.local_coords = false
	particles.process_material = process
	particles.draw_pass_1 = quad
	particles.visibility_aabb = AABB(Vector3(-24.0, -8.0, -24.0), Vector3(48.0, 30.0, 48.0))
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	particles.emitting = false
	return particles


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


static func _hot_material_or_create() -> StandardMaterial3D:
	if _hot_material != null:
		return _hot_material
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_color = Color(1.0, 0.55, 0.18, 0.95)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.48, 0.12)
	mat.emission_energy_multiplier = 4.0
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_receive_shadows = true
	_hot_material = mat
	return _hot_material


static func _ring_material_or_create() -> StandardMaterial3D:
	if _ring_material != null:
		return _ring_material
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_color = Color(1.0, 0.72, 0.42, 0.55)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.66, 0.34)
	mat.emission_energy_multiplier = 2.5
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_receive_shadows = true
	mat.no_depth_test = false
	_ring_material = mat
	return _ring_material


static func _soft_dot() -> Texture2D:
	if _dot_texture != null:
		return _dot_texture
	var gradient := Gradient.new()
	gradient.set_color(0, Color(1.0, 1.0, 1.0, 1.0))
	gradient.set_color(0.5, Color(1.0, 1.0, 1.0, 0.6))
	gradient.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	texture.width = 64
	texture.height = 64
	_dot_texture = texture
	return _dot_texture
