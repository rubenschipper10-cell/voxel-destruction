class_name FireFX
extends RefCounted

## Flames, rising smoke, embers and heat shimmer for burning cells and props.
## Counts, sizes and lifetimes follow the graphics preset. Flames and smoke
## reuse the blast shaders, so they churn and fade into walls the same way.

const WIND := Vector3(0.85, 0.0, 0.32)
const SHIMMER_SHADER := preload("res://shaders/heat_shimmer.gdshader")

static var _shimmer_material: ShaderMaterial
static var _burn_material: ShaderMaterial
static var _ember_material: StandardMaterial3D


## Piece 11: build the fire, shimmer and ember materials at scene load, so the
## first cell fire, the first burning-cell ember burst and the first heat
## shimmer do not build or load a material on their frame (and on a real GPU,
## do not compile the heat shimmer shader on that frame).
static func warm_up() -> void:
	burn_material()
	_shimmer_material_or_create()
	_ember_material_or_create()


## Materials for the load-time warm draw in ShaderWarmup.
static func warm_materials() -> Array[Material]:
	var out: Array[Material] = []
	out.append(burn_material())
	out.append(_shimmer_material_or_create())
	out.append(_ember_material_or_create())
	return out


## Piece 7: the shared fire shader with the burning-cell look switched on: a
## hotter, tighter core, orange tips and an age tint. Blast fire keeps the
## plain shared material, so the blast fireball look does not change.
static func burn_material() -> ShaderMaterial:
	if _burn_material != null:
		return _burn_material
	_burn_material = BlastFX.fire_material().duplicate() as ShaderMaterial
	_burn_material.set_shader_parameter("heat", 1.12)
	_burn_material.set_shader_parameter("erode", 0.46)
	_burn_material.set_shader_parameter("softness", 0.50)
	_burn_material.set_shader_parameter("base_color", Color(1.0, 0.36, 0.06))
	_burn_material.set_shader_parameter("base_alpha", 0.90)
	_burn_material.set_shader_parameter("core_boost", 1.0)
	_burn_material.set_shader_parameter("age_tint", 1.0)
	return _burn_material


## Removes every live fire effect (flames, smoke column, embers, heat shimmer)
## and returns all pooled bursts. Used by RESET MAP and preset change so no
## fire, smoke or ember node lives on after the fire is cleared.
static func clear_fire(tree: SceneTree) -> void:
	if tree == null:
		return
	for node in tree.get_nodes_in_group("transient_fx"):
		if not is_instance_valid(node):
			continue
		if not bool(node.get_meta("fire_fx", false)):
			continue
		if bool(node.get_meta("fx_burst_pooled", false)):
			FXUtil.release_burst(node)
		else:
			BlastFX.reclaim_puffs_under(node)
			FXUtil.reclaim_bursts_under(node)
			node.remove_from_group("transient_fx")
			node.queue_free()


static func _light_mul() -> float:
	return float([0.76, 1.0, 1.10, 1.22][clampi(BlastFX.quality, 0, 3)])


## True during a mass fire (a nuke leaves one) at HIGH/ULTRA. There the
## dozens of flame lights and additive puffs otherwise bloom the whole frame.
static func _mass_fire(tree: SceneTree) -> bool:
	if BlastFX.quality < 2:
		return false
	var fs := tree.get_first_node_in_group("fire_system")
	return fs != null and fs.has_method("mass_fire_active") and bool(fs.call("mass_fire_active"))


## Piece 14: from MEDIUM up, cap each cell-fire light and its fog scatter
## during a mass fire; LOW keeps its original fire look.
static func _mass_fog(tree: SceneTree) -> bool:
	if BlastFX.quality < 1:
		return false
	var fs := tree.get_first_node_in_group("fire_system")
	return fs != null and fs.has_method("mass_fog_active") and bool(fs.call("mass_fog_active"))


## A small flame with a local warm light. It burns for the cell's life.
static func spawn(parent: Node, pos: Vector3, size: float, life: float) -> void:
	FrameProfiler.enter("vfx_spawn")
	if parent == null or not parent.is_inside_tree():
		FrameProfiler.leave()
		return
	var tree := parent.get_tree()
	if tree == null:
		FrameProfiler.leave()
		return
	var sm := BlastFX.size_mul()
	var lm := BlastFX.life_mul()
	var mass := _mass_fire(tree)
	var fog_cap := _mass_fog(tree)
	var am := 0.45 if mass else 1.0
	FrameProfiler.enter("fx_fire_node")
	var root := Node3D.new()
	root.name = "Fire"
	root.set_meta("fx_kind", "Fire")
	root.set_meta("fire_fx", true)
	root.add_to_group("transient_fx")
	parent.add_child(root)
	root.global_position = pos
	FrameProfiler.leave()

	FrameProfiler.enter("fx_fire_burst")
	var flame := FXUtil._acquire_burst()
	flame.name = "Flame"
	var process := flame.process_material as ParticleProcessMaterial
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = 0.22 * size * sm
	process.direction = Vector3.UP
	process.spread = 23.0
	process.initial_velocity_min = 1.15
	process.initial_velocity_max = 2.9
	process.gravity = Vector3(WIND.x * 0.08, 2.8, WIND.z * 0.08)
	process.scale_curve = _rise_curve()
	process.damping_min = 0.4
	process.damping_max = 1.0
	process.scale_min = 0.60 * size * sm
	process.scale_max = 1.20 * size * sm
	process.turbulence_enabled = true
	process.turbulence_noise_strength = 0.6
	process.turbulence_noise_scale = 1.8
	process.turbulence_noise_speed = Vector3.ONE * 0.6

	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.14, 0.42, 0.74, 1.0])
	ramp.colors = PackedColorArray([
		Color(1.0, 0.99, 0.86, 0.0),
		Color(1.0, 0.93, 0.60, 0.95 * am),
		Color(1.0, 0.58, 0.14, 0.90 * am),
		Color(0.90, 0.26, 0.04, 0.62 * am),
		Color(0.28, 0.05, 0.01, 0.0),
	])
	var ramp_texture := GradientTexture1D.new()
	ramp_texture.gradient = ramp
	process.color_ramp = ramp_texture

	var quad := flame.draw_pass_1 as QuadMesh
	quad.size = Vector2(0.98, 0.98) * size * sm
	quad.material = burn_material()
	flame.amount = BlastFX.scaled_amount(4 if mass else 16, 4, 34)
	flame.lifetime = clampf(0.88 * lm, 0.45, 1.3)
	flame.one_shot = false
	flame.explosiveness = 0.2
	flame.randomness = 0.5
	flame.local_coords = false
	flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	flame.visibility_aabb = AABB(Vector3.ONE * -6.0, Vector3.ONE * 14.0)
	root.add_child(flame)
	flame.emitting = true
	FrameProfiler.leave()

	FrameProfiler.enter("fx_fire_light")
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.55, 0.18)
	light.light_energy = (0.55 if fog_cap else 1.8) * size * _light_mul()
	light.omni_range = 3.5 * size * sm
	light.shadow_enabled = false
	light.light_volumetric_fog_energy = 0.08 if fog_cap else 1.0
	root.add_child(light)
	var tween := light.create_tween()
	tween.tween_property(light, "light_energy", 0.0, maxf(0.1, life))
	BlastFX.free_later(tree, root, maxf(life, flame.lifetime + 0.4) + 0.25)
	FrameProfiler.leave()
	FrameProfiler.leave()


## Piece 14: fire and smoke plumes grow to a full middle and thin to wisps at
## the top, so plumes climb and break up instead of sitting in place.
static func _rise_curve() -> Texture2D:
	var c := Curve.new()
	c.add_point(Vector2(0.0, 0.50))
	c.add_point(Vector2(0.30, 1.25))
	c.add_point(Vector2(1.0, 0.22))
	var t := CurveTexture.new()
	t.curve = c
	return t


## Thick grey smoke that rises off burning wood, thins out and drifts away.
static func smoke(parent: Node, pos: Vector3, size: float) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var tree := parent.get_tree()
	if tree == null:
		return
	var sm := BlastFX.size_mul()
	var lm := BlastFX.life_mul()
	var smoke := FXUtil._acquire_burst()
	smoke.name = "Smoke"
	var process := smoke.process_material as ParticleProcessMaterial
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = 0.35 * size * sm
	process.direction = Vector3.UP
	process.spread = 18.0
	process.initial_velocity_min = 1.4
	process.initial_velocity_max = 2.8
	process.gravity = Vector3(WIND.x * 0.25, 1.05, WIND.z * 0.25)
	process.scale_curve = _rise_curve()
	process.damping_min = 0.3
	process.damping_max = 0.8
	process.scale_min = 1.0
	process.scale_max = 2.2
	process.turbulence_enabled = true
	process.turbulence_noise_strength = 0.9
	process.turbulence_noise_scale = 3.0
	process.turbulence_noise_speed = Vector3.ONE * 0.25

	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.16, 0.45, 0.78, 1.0])
	ramp.colors = PackedColorArray([
		Color(0.06, 0.055, 0.05, 0.0),
		Color(0.10, 0.095, 0.09, 0.44),
		Color(0.14, 0.135, 0.13, 0.32),
		Color(0.28, 0.27, 0.265, 0.14),
		Color(0.42, 0.41, 0.40, 0.0),
	])
	var ramp_texture := GradientTexture1D.new()
	ramp_texture.gradient = ramp

	var quad := smoke.draw_pass_1 as QuadMesh
	quad.size = Vector2(1.85, 1.85) * size * sm
	quad.material = BlastFX.smoke_material()
	BlastFX.apply_ramp(smoke, ramp_texture)
	smoke.set_meta("fx_kind", "Smoke")
	smoke.set_meta("fire_fx", true)
	smoke.amount = BlastFX.scaled_amount(10, 3, 24)
	smoke.lifetime = minf(4.6 * lm, 6.6)
	smoke.one_shot = false
	smoke.explosiveness = 0.25
	smoke.randomness = 0.6
	smoke.local_coords = false
	smoke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	smoke.visibility_aabb = AABB(Vector3.ONE * -10.0, Vector3.ONE * 22.0)
	smoke.add_to_group("transient_fx")
	parent.add_child(smoke)
	smoke.global_position = pos
	smoke.emitting = true
	BlastFX.free_later(tree, smoke, smoke.lifetime + 0.45)


## Glowing embers that lift off the burning edge, rise with the hot air and
## wind drift, then cool and fade out on the way up.
static func embers(parent: Node, pos: Vector3, amount: int) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var tree := parent.get_tree()
	if tree == null:
		return
	var sparks := FXUtil._acquire_burst()
	sparks.name = "Embers"
	var process := sparks.process_material as ParticleProcessMaterial
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = 0.35
	process.direction = Vector3.UP
	process.spread = 50.0
	process.initial_velocity_min = 2.6
	process.initial_velocity_max = 5.8
	process.gravity = Vector3(WIND.x * 0.55, 0.45, WIND.z * 0.55)
	process.damping_min = 0.10
	process.damping_max = 0.42
	process.scale_min = 0.45
	process.scale_max = 1.05
	process.turbulence_enabled = true
	process.turbulence_noise_strength = 0.7
	process.turbulence_noise_scale = 3.0
	process.turbulence_noise_speed = Vector3.ONE * 0.3

	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.10, 0.36, 0.68, 1.0])
	ramp.colors = PackedColorArray([
		Color(1.0, 0.94, 0.72, 0.0),
		Color(1.0, 0.84, 0.42, 1.0),
		Color(1.0, 0.48, 0.12, 0.92),
		Color(0.62, 0.14, 0.03, 0.62),
		Color(0.15, 0.02, 0.0, 0.0),
	])
	var ramp_texture := GradientTexture1D.new()
	ramp_texture.gradient = ramp
	process.color_ramp = ramp_texture

	var quad := sparks.draw_pass_1 as QuadMesh
	quad.size = Vector2(0.105, 0.105) * BlastFX.size_mul()
	quad.material = _ember_material_or_create()
	sparks.set_meta("fx_kind", "Embers")
	sparks.set_meta("fire_fx", true)
	sparks.amount = BlastFX.scaled_amount(amount, 2, 20)
	sparks.lifetime = minf(2.4 * BlastFX.life_mul(), 3.1)
	sparks.one_shot = true
	sparks.explosiveness = 0.7
	sparks.local_coords = false
	sparks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sparks.visibility_aabb = AABB(Vector3.ONE * -8.0, Vector3.ONE * 16.0)
	sparks.add_to_group("transient_fx")
	parent.add_child(sparks)
	sparks.global_position = pos
	sparks.emitting = true
	BlastFX.free_later(tree, sparks, sparks.lifetime + 0.4)


## Small flame tongue at the edge of a burning cell. No light: the fire system
## keeps one warm light for the whole fire, so licks stay cheap.
static func lick(parent: Node, pos: Vector3, size := 0.6) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var tree := parent.get_tree()
	if tree == null:
		return
	var sm := BlastFX.size_mul()
	var lm := BlastFX.life_mul()
	var flame := FXUtil._acquire_burst()
	flame.name = "FlameLick"
	var process := flame.process_material as ParticleProcessMaterial
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = 0.20 * size * sm
	process.direction = Vector3.UP
	process.spread = 23.0
	process.initial_velocity_min = 0.70
	process.initial_velocity_max = 1.95
	process.gravity = Vector3(WIND.x * 0.12, 2.15, WIND.z * 0.12)
	process.damping_min = 0.45
	process.damping_max = 1.05
	process.scale_min = 0.55
	process.scale_max = 1.25
	process.turbulence_enabled = true
	process.turbulence_noise_strength = 0.8
	process.turbulence_noise_scale = 2.0
	process.turbulence_noise_speed = Vector3.ONE * 0.7
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.14, 0.42, 0.72, 1.0])
	ramp.colors = PackedColorArray([
		Color(1.0, 0.99, 0.85, 0.0),
		Color(1.0, 0.92, 0.56, 0.95),
		Color(1.0, 0.56, 0.13, 0.90),
		Color(0.90, 0.25, 0.04, 0.58),
		Color(0.28, 0.05, 0.01, 0.0),
	])
	var ramp_texture := GradientTexture1D.new()
	ramp_texture.gradient = ramp
	process.color_ramp = ramp_texture
	var quad := flame.draw_pass_1 as QuadMesh
	quad.size = Vector2(0.56, 0.56) * size * sm
	quad.material = burn_material()
	flame.set_meta("fx_kind", "FlameLick")
	flame.set_meta("fire_fx", true)
	flame.amount = BlastFX.scaled_amount(7, 3, 12)
	flame.lifetime = clampf(0.64 * lm, 0.34, 0.95)
	flame.one_shot = true
	flame.explosiveness = 0.22
	flame.randomness = 0.55
	flame.local_coords = false
	flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	flame.visibility_aabb = AABB(Vector3.ONE * -4.0, Vector3.ONE * 9.0)
	flame.add_to_group("transient_fx")
	parent.add_child(flame)
	flame.global_position = pos
	flame.emitting = true
	BlastFX.free_later(tree, flame, flame.lifetime + 0.3)


## A column of smoke above burning cells. It rises with a slight lean and the
## wind pushes it sideways, so the top of the plume bends away with the drift.
static func plume(parent: Node, pos: Vector3, size := 1.0) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var tree := parent.get_tree()
	if tree == null:
		return
	var sm := BlastFX.size_mul()
	var lm := BlastFX.life_mul()
	var smoke := FXUtil._acquire_burst()
	smoke.name = "SmokePlume"
	var process := smoke.process_material as ParticleProcessMaterial
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = 0.10 * size * sm
	process.direction = (Vector3.UP + Vector3(WIND.x * 0.18, 0.0, WIND.z * 0.18)).normalized()
	process.spread = 10.0
	process.initial_velocity_min = 1.30
	process.initial_velocity_max = 2.80
	process.gravity = Vector3(WIND.x * 1.55, 0.25, WIND.z * 1.55)
	process.damping_min = 0.10
	process.damping_max = 0.45
	process.scale_min = 0.55
	process.scale_max = 1.05
	process.turbulence_enabled = true
	process.turbulence_noise_strength = 0.9
	process.turbulence_noise_scale = 2.8
	process.turbulence_noise_speed = Vector3.ONE * 0.22
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.14, 0.45, 0.78, 1.0])
	ramp.colors = PackedColorArray([
		Color(0.04, 0.04, 0.04, 0.0),
		Color(0.085, 0.08, 0.075, 0.30),
		Color(0.13, 0.12, 0.115, 0.21),
		Color(0.27, 0.26, 0.255, 0.08),
		Color(0.44, 0.44, 0.45, 0.0),
	])
	var ramp_texture := GradientTexture1D.new()
	ramp_texture.gradient = ramp
	var quad := smoke.draw_pass_1 as QuadMesh
	quad.size = Vector2(1.05, 1.05) * size * sm
	quad.material = BlastFX.smoke_material()
	BlastFX.apply_ramp(smoke, ramp_texture)
	smoke.set_meta("fx_kind", "SmokePlume")
	smoke.set_meta("fire_fx", true)
	smoke.amount = BlastFX.scaled_amount(8, 2, 12)
	smoke.lifetime = minf(5.2 * lm, 6.2)
	smoke.one_shot = true
	smoke.explosiveness = 0.25
	smoke.randomness = 0.6
	smoke.local_coords = false
	smoke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	smoke.visibility_aabb = AABB(Vector3.ONE * -10.0, Vector3.ONE * 22.0)
	smoke.add_to_group("transient_fx")
	parent.add_child(smoke)
	smoke.global_position = pos
	smoke.emitting = true
	BlastFX.free_later(tree, smoke, smoke.lifetime + 0.4)


## Two wobbling sheets that warp the view over a fire. Size and life follow the
## preset; LOW quality skips the second sheet.
static func shimmer(parent: Node, pos: Vector3, size: float) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var tree := parent.get_tree()
	if tree == null:
		return
	var sm := BlastFX.size_mul()
	var life := minf(3.0 * BlastFX.life_mul(), 4.2)
	var root := Node3D.new()
	root.name = "HeatShimmer"
	root.set_meta("fx_kind", "HeatShimmer")
	root.set_meta("fire_fx", true)
	root.add_to_group("transient_fx")
	parent.add_child(root)
	root.global_position = pos
	var count := 1 if BlastFX.quality <= 0 else 2
	for i in count:
		var quad := QuadMesh.new()
		quad.size = Vector2(1.6, 1.8) * size * sm
		var mesh := MeshInstance3D.new()
		mesh.mesh = quad
		mesh.material_override = _shimmer_material_or_create()
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mesh.position = Vector3(0.0, 0.9 * size * sm, -0.1 * float(i))
		mesh.rotation_degrees = Vector3(0.0, 18.0 * float(i), 0.0)
		root.add_child(mesh)
	BlastFX.free_later(tree, root, life)


static func _ember_material_or_create() -> StandardMaterial3D:
	# Piece 11: one shared ember material. The old function made a new
	# StandardMaterial3D for every ember burst (hundreds in one fire).
	if _ember_material != null:
		return _ember_material
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.billboard_keep_scale = true
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = BlastFX.soft_dot()
	mat.albedo_color = Color(1.0, 1.0, 1.0, 1.0)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_receive_shadows = true
	_ember_material = mat
	return _ember_material


static func _shimmer_material_or_create() -> ShaderMaterial:
	if _shimmer_material != null:
		return _shimmer_material
	_shimmer_material = ShaderMaterial.new()
	_shimmer_material.shader = SHIMMER_SHADER
	return _shimmer_material
