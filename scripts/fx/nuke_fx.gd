class_name NukeFX
extends RefCounted

## The mushroom cloud of the nuke. BlastFX.spawn(..., "nuke") makes the flash,
## the fireball, the shockwave and the heavy smoke at the point. This adds the
## parts that make it read as a nuke: a stem and a cap that rise together, a
## wide skirt at the base, a lit cap, falling ash and a long warm glow on the
## road. All of it is tweened once and freed; nothing runs per frame.

const WIND := Vector3(0.85, 0.0, 0.32)


static func spawn(parent: Node, pos: Vector3, radius: float) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	BlastFX.spawn(parent, pos, "nuke")

	var root := Node3D.new()
	root.name = "NukeFX"
	root.add_to_group("transient_fx")
	parent.add_child(root)
	root.global_position = pos
	var tree := parent.get_tree()
	var ground := -pos.y + 0.06
	var reach := clampf(radius, 6.0, 26.0)
	var height := clampf(radius * 3.4, 18.0, 48.0)
	var cap_radius := clampf(radius * 1.4, 7.0, 26.0)

	# The cloud is built in waves over about 0.16 s. All of it in one frame is
	# a 20 ms particle bill, and the nuke must never freeze the game.
	if tree != null:
		# An id, not the node: RESET MAP may free the cloud before a timer runs.
		var root_id := root.get_instance_id()
		tree.create_timer(0.04).timeout.connect(func() -> void:
			var node = instance_from_id(root_id)
			if node != null:
				_base(node, ground, reach, tree)
		)
		tree.create_timer(0.08).timeout.connect(func() -> void:
			var node = instance_from_id(root_id)
			if node != null:
				_stem_and_cap(node, height, cap_radius, reach, tree)
		)
		tree.create_timer(0.16).timeout.connect(func() -> void:
			var node = instance_from_id(root_id)
			if node != null:
				_long_glow(node, ground, reach, tree)
		)
		# Ash and embers falling out of the column, a little later again.
		tree.create_timer(0.24).timeout.connect(func() -> void:
			var node = instance_from_id(root_id)
			if node != null:
				FXUtil.embers(node, Vector3(0.0, 2.0, 0.0), Vector3.UP, 18, Color(1.0, 0.68, 0.30))
		)

	BlastFX.stats["smoke"] += 1
	BlastFX.stats["dust"] += 1
	if tree != null:
		tree.create_timer(15.5).timeout.connect(root.queue_free)


## The wide, low ring of dust that runs out from the base.
static func _base(root: Node3D, ground: float, reach: float, tree: SceneTree) -> void:
	var skirt := BlastFX.make_puffs(30, 8.2, 4.6, false)
	skirt.name = "NukeSkirt"
	var p := skirt.process_material as ParticleProcessMaterial
	p.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	p.emission_ring_axis = Vector3.UP
	p.emission_ring_radius = reach * 0.55
	p.emission_ring_inner_radius = reach * 0.12
	p.emission_ring_height = 0.5
	p.direction = Vector3(0.0, 0.55, 0.0)
	p.spread = 88.0
	p.initial_velocity_min = 5.0
	p.initial_velocity_max = 12.0
	p.gravity = Vector3(WIND.x * 1.1, 0.6, WIND.z * 1.1)
	p.damping_min = 1.4
	p.damping_max = 3.2
	p.scale_min = 1.0
	p.scale_max = 2.2
	p.turbulence_enabled = true
	p.turbulence_noise_strength = 2.4
	p.turbulence_noise_scale = 3.0
	p.turbulence_noise_speed = Vector3.ONE * 0.3
	p.color_ramp = _ramp(Color(0.58, 0.53, 0.46), 0.62)
	root.add_child(skirt)
	skirt.position = Vector3(0.0, ground + 0.5, 0.0)
	skirt.emitting = true
	if tree != null:
		tree.create_timer(8.2).timeout.connect(skirt.queue_free)

	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_texture = BlastFX.ring_texture()
	mat.albedo_color = Color(0.74, 0.68, 0.60, 0.55)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_receive_shadows = true
	var ring := MeshInstance3D.new()
	ring.name = "NukeDustRing"
	ring.mesh = quad
	ring.material_override = mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(ring)
	ring.position = Vector3(0.0, ground + 0.04, 0.0)
	ring.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	ring.scale = Vector3.ONE * reach * 0.4
	var grow := ring.create_tween()
	grow.tween_property(ring, "scale", Vector3.ONE * reach * 2.3, 1.7) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	var fade := ring.create_tween()
	fade.tween_interval(0.5)
	fade.tween_property(mat, "albedo_color:a", 0.0, 2.4)
	if tree != null:
		tree.create_timer(3.2).timeout.connect(ring.queue_free)
	BlastFX.stats["dust"] += 1


## A stem that climbs, carrying a ring of smoke that becomes the cap.
static func _stem_and_cap(root: Node3D, height: float, cap_radius: float, reach: float, tree: SceneTree) -> void:
	var stem := Node3D.new()
	stem.name = "NukeStem"
	root.add_child(stem)
	stem.position = Vector3(0.0, 0.8, 0.0)
	var stem_p := BlastFX.make_puffs(30, 5.0, 2.5, false)
	stem_p.name = "StemSmoke"
	var sp := stem_p.process_material as ParticleProcessMaterial
	sp.emission_sphere_radius = 0.9
	sp.direction = Vector3(0.0, 1.0, 0.0)
	sp.spread = 11.0
	sp.initial_velocity_min = 2.6
	sp.initial_velocity_max = 6.4
	sp.gravity = Vector3(WIND.x * 0.30, 2.4, WIND.z * 0.30)
	sp.radial_accel_min = -0.6
	sp.radial_accel_max = -0.15
	sp.damping_min = 0.2
	sp.damping_max = 0.7
	sp.scale_min = 0.9
	sp.scale_max = 1.7
	sp.turbulence_enabled = true
	sp.turbulence_noise_strength = 1.5
	sp.turbulence_noise_scale = 5.0
	sp.turbulence_noise_speed = Vector3.ONE * 0.2
	sp.color_ramp = _ramp(Color(0.38, 0.33, 0.28), 0.74)
	stem.add_child(stem_p)
	stem_p.emitting = true
	if tree != null:
		tree.create_timer(5.0).timeout.connect(stem_p.queue_free)

	var stem_tween := stem.create_tween()
	stem_tween.tween_property(stem, "position:y", height * 0.60, 3.4) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	# The column leans a little as it climbs, then the cap drags it over.
	stem_tween.parallel().tween_property(stem, "rotation_degrees:z", 3.5, 3.4)
	stem_tween.parallel().tween_property(stem, "position:x", WIND.x * 1.2, 3.4)

	var cap := Node3D.new()
	cap.name = "NukeCap"
	root.add_child(cap)
	cap.position = Vector3(0.0, 2.2, 0.0)

	var cap_p := BlastFX.make_puffs(34, 8.2, 3.6, false)
	cap_p.name = "CapSmoke"
	var cp := cap_p.process_material as ParticleProcessMaterial
	cp.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	cp.emission_ring_axis = Vector3.UP
	cp.emission_ring_radius = cap_radius * 0.52
	cp.emission_ring_inner_radius = cap_radius * 0.18
	cp.emission_ring_height = 1.6
	cp.direction = Vector3(0.0, 0.9, 0.0)
	cp.spread = 40.0
	cp.initial_velocity_min = 1.2
	cp.initial_velocity_max = 3.8
	cp.gravity = Vector3(WIND.x * 0.9, 0.9, WIND.z * 0.9)
	# The ring turns as it rises, which makes the lip curl inward.
	cp.orbit_velocity_min = 0.28
	cp.orbit_velocity_max = 0.55
	cp.radial_accel_min = -1.0
	cp.radial_accel_max = -0.35
	cp.damping_min = 0.5
	cp.damping_max = 1.5
	cp.scale_min = 1.2
	cp.scale_max = 2.5
	cp.turbulence_enabled = true
	cp.turbulence_noise_strength = 2.0
	cp.turbulence_noise_scale = 3.5
	cp.turbulence_noise_speed = Vector3.ONE * 0.18
	cp.color_ramp = _ramp(Color(0.32, 0.28, 0.25), 0.82)
	cap.add_child(cap_p)
	cap_p.emitting = true
	if tree != null:
		tree.create_timer(9.0).timeout.connect(cap_p.queue_free)

	var cap_tween := cap.create_tween()
	cap_tween.tween_property(cap, "position:y", height, 4.2) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	cap_tween.parallel().tween_property(cap, "position:x", WIND.x * 4.0, 5.0)
	cap_tween.parallel().tween_property(cap, "position:z", WIND.z * 4.0, 5.0)

	# A fast ring of fire at the base of the cap, gone in two seconds.
	var fire := BlastFX.make_puffs(10, 2.2, 2.4, true)
	fire.name = "CapFire"
	var fr := fire.process_material as ParticleProcessMaterial
	fr.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	fr.emission_ring_axis = Vector3.UP
	fr.emission_ring_radius = cap_radius * 0.42
	fr.emission_ring_inner_radius = cap_radius * 0.12
	fr.emission_ring_height = 0.8
	fr.direction = Vector3.UP
	fr.spread = 30.0
	fr.initial_velocity_min = 2.0
	fr.initial_velocity_max = 6.0
	fr.gravity = Vector3(WIND.x * 0.4, 3.0, WIND.z * 0.4)
	fr.orbit_velocity_min = 0.2
	fr.orbit_velocity_max = 0.45
	fr.radial_accel_min = -0.7
	fr.radial_accel_max = -0.2
	fr.scale_min = 0.7
	fr.scale_max = 1.4
	fr.color_ramp = _hot_ramp()
	# Both bursts ride the cap node, so they climb and curl with it instead of
	# staying near the ground where the emitter started.
	cap_p.local_coords = true
	fire.local_coords = true
	cap.add_child(fire)
	fire.emitting = true
	if tree != null:
		tree.create_timer(2.8).timeout.connect(fire.queue_free)

	# The lit underside of the cap.
	var glow := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = cap_radius * 0.62
	sphere.height = cap_radius * 1.24
	sphere.radial_segments = 20
	sphere.rings = 12
	glow.mesh = sphere
	var glow_mat := StandardMaterial3D.new()
	glow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	glow_mat.albedo_color = Color(1.0, 0.64, 0.30, 0.30)
	glow_mat.emission_enabled = true
	glow_mat.emission = Color(1.0, 0.55, 0.22)
	glow_mat.emission_energy_multiplier = 4.0
	glow_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	glow_mat.disable_receive_shadows = true
	glow.material_override = glow_mat
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cap.add_child(glow)
	glow.scale = Vector3(1.0, 0.42, 1.0)
	var glow_fade := glow.create_tween()
	glow_fade.tween_property(glow_mat, "albedo_color:a", 0.0, 4.5).set_delay(0.8)
	glow_fade.parallel().tween_property(glow_mat, "emission_energy_multiplier", 0.0, 4.5)
	if tree != null:
		tree.create_timer(6.0).timeout.connect(glow.queue_free)

	var cap_light := OmniLight3D.new()
	cap_light.light_color = Color(1.0, 0.55, 0.20)
	cap_light.light_energy = 120.0
	cap_light.omni_range = 95.0
	cap_light.omni_attenuation = 0.85
	cap_light.shadow_enabled = false
	cap_light.light_volumetric_fog_energy = 3.0
	cap.add_child(cap_light)
	var light_fade := cap_light.create_tween()
	light_fade.tween_property(cap_light, "light_energy", 0.0, 5.5).set_delay(0.4)
	if tree != null:
		tree.create_timer(6.4).timeout.connect(cap_light.queue_free)

	# The rolling lip of the cap.
	var torus := TorusMesh.new()
	torus.inner_radius = 0.86
	torus.outer_radius = 1.0
	torus.rings = 24
	torus.ring_segments = 48
	var lip := MeshInstance3D.new()
	lip.name = "CapLip"
	lip.mesh = torus
	var lip_mat := StandardMaterial3D.new()
	lip_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	lip_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lip_mat.albedo_texture = BlastFX.soft_dot()
	lip_mat.albedo_color = Color(0.40, 0.34, 0.29, 0.38)
	lip_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	lip_mat.disable_receive_shadows = true
	lip.material_override = lip_mat
	lip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cap.add_child(lip)
	lip.scale = Vector3.ONE * cap_radius * 0.55
	var lip_grow := lip.create_tween()
	lip_grow.tween_property(lip, "scale", Vector3.ONE * cap_radius * 0.92, 5.5)
	lip_grow.parallel().tween_property(lip_mat, "albedo_color:a", 0.0, 5.5).set_delay(1.2)
	if tree != null:
		tree.create_timer(7.5).timeout.connect(lip.queue_free)


## A warm pool of light on the road that cools away slowly.
static func _long_glow(root: Node3D, ground: float, reach: float, tree: SceneTree) -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_texture = BlastFX.soft_dot()
	mat.albedo_color = Color(1.0, 0.58, 0.24, 0.55)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_receive_shadows = true
	var mesh := MeshInstance3D.new()
	mesh.name = "NukeGroundGlow"
	mesh.mesh = quad
	mesh.material_override = mat
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mesh)
	mesh.position = Vector3(0.0, ground + 0.02, 0.0)
	mesh.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	mesh.scale = Vector3.ONE * reach * 0.8
	var grow := mesh.create_tween()
	grow.tween_property(mesh, "scale", Vector3.ONE * reach * 3.6, 2.4) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	var fade := mesh.create_tween()
	fade.tween_interval(0.4)
	fade.tween_property(mat, "albedo_color:a", 0.0, 8.0)
	if tree != null:
		tree.create_timer(9.0).timeout.connect(mesh.queue_free)


static func _hot_ramp() -> Texture2D:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.1, 0.32, 0.62, 0.85, 1.0])
	gradient.colors = PackedColorArray([
		Color(1.0, 0.98, 0.9, 0.0),
		Color(1.0, 0.96, 0.8, 1.0),
		Color(1.0, 0.82, 0.35, 1.0),
		Color(1.0, 0.42, 0.08, 0.9),
		Color(0.45, 0.08, 0.02, 0.5),
		Color(0.1, 0.02, 0.0, 0.0),
	])
	var texture := GradientTexture1D.new()
	texture.gradient = gradient
	texture.width = 128
	return texture


static func _ramp(tint: Color, peak: float) -> Texture2D:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.08, 0.40, 0.72, 1.0])
	gradient.colors = PackedColorArray([
		Color(tint.r * 0.8, tint.g * 0.8, tint.b * 0.8, 0.0),
		Color(tint.r, tint.g, tint.b, peak),
		Color(tint.r, tint.g, tint.b, peak * 0.82),
		Color(tint.r * 1.2, tint.g * 1.2, tint.b * 1.2, peak * 0.45),
		Color(tint.r * 1.35, tint.g * 1.35, tint.b * 1.35, 0.0),
	])
	var texture := GradientTexture1D.new()
	texture.gradient = gradient
	texture.width = 128
	return texture
