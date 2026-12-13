class_name BlastFX
extends RefCounted

## Layered explosions. Each blast is built from a fast cooling fireball, a real
## shockwave sheet that bends the picture behind it, a dust ring that runs out
## along the road, three depths of smoke that rise and drift with the wind, and
## sparks, embers and grit. Everything is a tween or a one shot 3D particle
## system, so the cost stays bounded per frame. quality 0..3 comes from the
## graphics preset and only scales counts.

static var quality := 1
static var stats := {"core": 0, "smoke": 0, "ring": 0, "sparks": 0, "dust": 0}

## Wind that smoke and embers drift with.
const WIND := Vector3(0.85, 0.0, 0.32)

const SHOCK_SHADER := preload("res://shaders/shockwave.gdshader")

## scale: overall reach, core: fireball radius, light: flash energy,
## smoke / ring: size factors, shake / flash: screen effect at point blank,
## hot / deep: fireball colours, smoke_tint: smoke base colour.
const PROFILES := {
	"rocket": {
		"scale": 1.0, "core": 1.4, "light": 28.0, "smoke": 1.0, "ring": 1.0,
		"shake": 0.0, "flash": 0.10,
		"hot": Color(1.0, 0.60, 0.20), "deep": Color(0.32, 0.09, 0.03),
		"smoke_tint": Color(0.34, 0.30, 0.26), "light_color": Color(1.0, 0.66, 0.32),
	},
	"c4": {
		"scale": 1.5, "core": 2.1, "light": 42.0, "smoke": 1.25, "ring": 1.35,
		"shake": 0.22, "flash": 0.30,
		"hot": Color(1.0, 0.68, 0.24), "deep": Color(0.36, 0.10, 0.03),
		"smoke_tint": Color(0.33, 0.29, 0.25), "light_color": Color(1.0, 0.74, 0.40),
	},
	"grenade": {
		"scale": 1.0, "core": 1.3, "light": 22.0, "smoke": 0.85, "ring": 0.9,
		"shake": 0.16, "flash": 0.22,
		"hot": Color(1.0, 0.74, 0.28), "deep": Color(0.34, 0.12, 0.04),
		"smoke_tint": Color(0.36, 0.32, 0.27), "light_color": Color(1.0, 0.78, 0.45),
	},
	"cluster": {
		"scale": 1.1, "core": 1.5, "light": 24.0, "smoke": 0.9, "ring": 1.0,
		"shake": 0.12, "flash": 0.18,
		"hot": Color(1.0, 0.66, 0.22), "deep": Color(0.34, 0.10, 0.03),
		"smoke_tint": Color(0.35, 0.31, 0.26), "light_color": Color(1.0, 0.72, 0.38),
	},
	"bomblet": {
		"scale": 0.5, "core": 0.8, "light": 10.0, "smoke": 0.45, "ring": 0.45,
		"shake": 0.05, "flash": 0.08,
		"hot": Color(1.0, 0.72, 0.28), "deep": Color(0.34, 0.11, 0.03),
		"smoke_tint": Color(0.38, 0.34, 0.29), "light_color": Color(1.0, 0.76, 0.42),
	},
	"barrel": {
		"scale": 0.8, "core": 1.1, "light": 18.0, "smoke": 0.8, "ring": 0.7,
		"shake": 0.10, "flash": 0.16,
		"hot": Color(1.0, 0.56, 0.18), "deep": Color(0.28, 0.08, 0.02),
		"smoke_tint": Color(0.28, 0.25, 0.22), "light_color": Color(1.0, 0.62, 0.28),
	},
	"tanker": {
		"scale": 2.3, "core": 3.6, "light": 78.0, "smoke": 1.8, "ring": 1.9,
		"shake": 0.40, "flash": 0.40,
		"hot": Color(1.0, 0.58, 0.18), "deep": Color(0.28, 0.06, 0.02),
		"smoke_tint": Color(0.24, 0.21, 0.19), "light_color": Color(1.0, 0.60, 0.26),
	},
	"nuke": {
		"scale": 3.3, "core": 8.0, "light": 170.0, "smoke": 1.8, "ring": 2.6,
		"shake": 0.65, "flash": 0.55,
		"hot": Color(1.0, 0.82, 0.48), "deep": Color(0.30, 0.10, 0.04),
		"smoke_tint": Color(0.30, 0.27, 0.24), "light_color": Color(1.0, 0.86, 0.62),
	},
	"sonic": {
		"scale": 0.5, "core": 0.5, "light": 6.0, "smoke": 0.35, "ring": 0.9,
		"shake": 0.0, "flash": 0.08,
		"hot": Color(0.60, 0.85, 1.0), "deep": Color(0.12, 0.28, 0.42),
		"smoke_tint": Color(0.45, 0.52, 0.58), "light_color": Color(0.62, 0.86, 1.0),
	},
	"hammer": {
		"scale": 0.45, "core": 0.35, "light": 3.5, "smoke": 0.22, "ring": 0.0,
		"shake": 0.0, "flash": 0.0,
		"hot": Color(1.0, 0.86, 0.55), "deep": Color(0.40, 0.22, 0.08),
		"smoke_tint": Color(0.44, 0.40, 0.34), "light_color": Color(1.0, 0.84, 0.56),
	},
}

static var _dot_texture: Texture2D
static var _ring_tex: Texture2D
static var _smoke_material: StandardMaterial3D
static var _fire_material: StandardMaterial3D
static var _hot_material: StandardMaterial3D


static func spawn(parent: Node, pos: Vector3, profile := "rocket") -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var data: Dictionary = PROFILES.get(profile, PROFILES["rocket"])
	var root := Node3D.new()
	root.name = "BlastFX"
	root.add_to_group("transient_fx")
	parent.add_child(root)
	root.global_position = pos

	_fireball(root, data)
	_blast_light(root, data)
	_shockwave(root, data)
	# A tanker or a nuke builds its ground layers and smoke bank a few frames
	# later: the eye sees them arrive, and the frame does not pay for all of
	# it at once.
	var big := float(data["scale"]) >= 2.0
	var tree := parent.get_tree()
	if big and tree != null:
		var root_id := root.get_instance_id()
		tree.create_timer(0.05).timeout.connect(func() -> void:
			var node = instance_from_id(root_id)
			if node != null:
				if float(data["ring"]) > 0.0:
					_dust_ring(node, data)
				_ground_glow(node, data, 0.55, 1.5)
				_smoke(node, data)
				_sparks(node, data, profile)
		)
	else:
		if float(data["ring"]) > 0.0:
			_dust_ring(root, data)
		_ground_glow(root, data, 0.55, 1.5)
		_smoke(root, data)
		_sparks(root, data, profile)
	_screen_and_shake(parent, pos, data, profile)

	stats["core"] += 1
	stats["smoke"] += 1
	if float(data["ring"]) > 0.0:
		stats["ring"] += 1
	stats["sparks"] += 1
	stats["dust"] += 1

	if tree != null:
		tree.create_timer(11.0).timeout.connect(root.queue_free)


## A big, slow cloud for a falling building. It grows, rises and thins out.
static func spawn_dust_cloud(parent: Node, pos: Vector3, size: float) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var grow := clampf(size, 0.6, 3.0)
	var cloud := make_puffs(_scaled(int(52.0 + 26.0 * grow)), 8.5, 5.4 * grow, false)
	cloud.name = "CollapseDust"
	var p := cloud.process_material as ParticleProcessMaterial
	p.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	p.emission_ring_axis = Vector3.UP
	p.emission_ring_radius = 1.2 * grow
	p.emission_ring_inner_radius = 0.2
	p.emission_ring_height = 1.2
	p.direction = Vector3(0.0, 0.55, 0.0)
	p.spread = 85.0
	p.initial_velocity_min = 1.0
	p.initial_velocity_max = 3.4
	p.gravity = Vector3(WIND.x * 0.55, 0.65, WIND.z * 0.55)
	p.damping_min = 0.7
	p.damping_max = 1.8
	p.scale_min = 1.0
	p.scale_max = 2.3
	p.color_ramp = _smoke_ramp(Color(0.55, 0.51, 0.46), 0.62, 0.9)
	cloud.add_to_group("transient_fx")
	parent.add_child(cloud)
	cloud.global_position = pos
	cloud.emitting = true
	parent.get_tree().create_timer(9.5).timeout.connect(cloud.queue_free)
	stats["dust"] += 1


## Warm glow and light left on hot cells after a blast.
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
	sphere.radial_segments = 12
	sphere.rings = 6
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


## A small puff, used for a muzzle and for a barrel that tips over.
static func spawn_smoke(parent: Node, pos: Vector3, strength: float) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var puff := make_puffs(_scaled(int(8.0 * strength + 4.0)), 1.5, 1.1 + strength * 0.7, false)
	puff.name = "MuzzleSmoke"
	puff.add_to_group("transient_fx")
	var p := puff.process_material as ParticleProcessMaterial
	p.direction = Vector3(0.0, 0.45, 0.0)
	p.spread = 55.0
	p.initial_velocity_min = 0.6
	p.initial_velocity_max = 2.4
	p.gravity = Vector3(WIND.x * 0.3, 0.55, WIND.z * 0.3)
	p.damping_min = 1.4
	p.damping_max = 2.8
	p.color_ramp = _smoke_ramp(Color(0.58, 0.54, 0.48), 0.45, 0.8)
	parent.add_child(puff)
	puff.global_position = pos
	puff.emitting = true
	parent.get_tree().create_timer(2.0).timeout.connect(puff.queue_free)
	stats["dust"] += 1


## Removes every short-lived effect from the map (used by RESET MAP).
static func clear_all(tree: SceneTree) -> void:
	FXUtil.clear_transient(tree)


# --- fireball ----------------------------------------------------------------

## White hot core, a body that cools from white to orange to soot in about
## 0.30 s, a dark rolling shell and a burst of fire particles.
static func _fireball(root: Node3D, data: Dictionary) -> void:
	var core := float(data["core"])
	var hot: Color = data["hot"]
	var deep: Color = data["deep"]
	var big := core > 3.0

	var inner := _sphere(root, 0.30 * core, Color(1.0, 0.97, 0.90), 18.0, 0.98)
	inner.name = "FireInner"
	inner.scale = Vector3.ONE * 0.3
	var inner_mat := inner.material_override as StandardMaterial3D
	var grow_in := inner.create_tween()
	grow_in.tween_property(inner, "scale", Vector3.ONE * 2.0, 0.09).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	var out_in := inner.create_tween()
	out_in.tween_interval(0.02)
	out_in.tween_property(inner_mat, "albedo_color:a", 0.0, 0.10)
	out_in.parallel().tween_property(inner_mat, "emission_energy_multiplier", 0.0, 0.10)

	var body := _sphere(root, 0.46 * core, Color(1.0, 0.92, 0.76), 8.0, 0.95)
	body.name = "FireBody"
	body.scale = Vector3.ONE * 0.34
	var body_mat := body.material_override as StandardMaterial3D
	var grow := body.create_tween()
	grow.tween_property(body, "scale", Vector3.ONE * (2.15 + float(data["scale"]) * 0.10), 0.34) \
		.set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	var cool := body.create_tween()
	cool.tween_property(body_mat, "albedo_color", hot, 0.10)
	cool.parallel().tween_property(body_mat, "emission", hot, 0.10)
	cool.tween_property(body_mat, "albedo_color", deep, 0.16)
	cool.parallel().tween_property(body_mat, "emission", deep, 0.16)
	cool.tween_property(body_mat, "albedo_color:a", 0.0, 0.12).set_delay(0.02)
	var dim := body.create_tween()
	dim.tween_property(body_mat, "emission_energy_multiplier", 0.6, 0.32)

	var shell := _sphere(root, 0.62 * core, hot, 3.2, 0.45)
	shell.name = "FireShell"
	shell.scale = Vector3.ONE * 0.28
	var shell_mat := shell.material_override as StandardMaterial3D
	var shell_grow := shell.create_tween()
	shell_grow.tween_property(shell, "scale", Vector3.ONE * (2.8 + float(data["scale"]) * 0.2), 0.55) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	var shell_cool := shell.create_tween()
	shell_cool.tween_property(shell_mat, "albedo_color", deep, 0.30)
	shell_cool.tween_property(shell_mat, "albedo_color:a", 0.0, 0.30)

	var tree := root.get_tree()
	if tree != null:
		tree.create_timer(0.18).timeout.connect(inner.queue_free)
		tree.create_timer(0.50).timeout.connect(body.queue_free)
		tree.create_timer(0.70).timeout.connect(shell.queue_free)

	# Hot gas thrown out of the ball, cools with it.
	var fire := make_puffs(_scaled(int(18.0 * float(data["smoke"]) + 6.0)), 0.62, minf(1.5 + core * 0.5, 3.2), true)
	fire.name = "FireParticles"
	var fp := fire.process_material as ParticleProcessMaterial
	fp.emission_sphere_radius = 0.35 * core
	fp.direction = Vector3(0.0, 0.85, 0.0)
	fp.spread = 85.0
	fp.initial_velocity_min = 2.0 + core
	fp.initial_velocity_max = 5.0 + core * 2.4
	fp.gravity = Vector3(0.0, 2.6, 0.0)
	fp.damping_min = 2.0
	fp.damping_max = 4.5
	fp.scale_min = 0.6
	fp.scale_max = 1.5
	var fire_ramp := Gradient.new()
	fire_ramp.offsets = PackedFloat32Array([0.0, 0.12, 0.42, 0.78, 1.0])
	fire_ramp.colors = PackedColorArray([
		Color(1.0, 0.96, 0.80, 0.0),
		Color(1.0, 0.92, 0.62, 0.95),
		Color(hot.r, hot.g * 0.78, hot.b * 0.5, 0.85),
		Color(deep.r, deep.g, deep.b, 0.55),
		Color(deep.r * 0.5, deep.g * 0.4, deep.b * 0.4, 0.0),
	])
	fp.color_ramp = _ramp_texture(fire_ramp)
	root.add_child(fire)
	fire.emitting = true
	if tree != null:
		tree.create_timer(1.2).timeout.connect(fire.queue_free)

	# Burning embers inside the ball, only for the real bangs.
	if big or float(data["scale"]) >= 1.3:
		FXUtil.embers(root, Vector3.UP * 0.4, Vector3.UP, _scaled(int(12.0 * float(data["scale"]))), hot)


## One strong light for the flash. It lights the street for a moment.
static func _blast_light(root: Node3D, data: Dictionary) -> void:
	var scale := float(data["scale"])
	var light := OmniLight3D.new()
	light.name = "BlastLight"
	light.light_color = data["light_color"]
	light.light_energy = float(data["light"])
	light.omni_range = 12.0 + 12.0 * scale
	light.omni_attenuation = 0.85
	light.shadow_enabled = false
	light.light_volumetric_fog_energy = 1.6
	root.add_child(light)
	light.position = Vector3(0.0, 0.6 + scale * 0.3, 0.0)
	var duration := 0.55 if scale > 2.0 else 0.30
	var tween := light.create_tween()
	tween.tween_property(light, "light_energy", 0.0, duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	var tree := root.get_tree()
	if tree != null:
		tree.create_timer(duration + 0.1).timeout.connect(light.queue_free)


# --- shockwave and dust ------------------------------------------------------

## A camera facing sheet that pushes the picture outward, plus a fast bright
## rim. Big blasts get a second, slower wave.
static func _shockwave(root: Node3D, data: Dictionary) -> void:
	var ring := float(data["ring"]) * float(data["scale"])
	if ring <= 0.01:
		return
	var reach := 3.8 * ring
	_distort_ring(root, reach, 0.055, 0.42, 0.0, data["hot"])
	_rim_ring(root, reach * 0.92, 0.34, data["hot"])
	if ring >= 1.3:
		_distort_ring(root, reach * 1.55, 0.034, 0.66, 0.05, data["hot"])


static func _distort_ring(root: Node3D, reach: float, strength: float, duration: float, delay: float, tint: Color) -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	var mat := ShaderMaterial.new()
	mat.shader = SHOCK_SHADER
	mat.set_shader_parameter("strength", strength)
	mat.set_shader_parameter("alpha", 0.9)
	mat.set_shader_parameter("glow", 0.22)
	mat.set_shader_parameter("tint", tint)
	mat.set_shader_parameter("ring_width", 0.14)
	var mesh := MeshInstance3D.new()
	mesh.name = "ShockSheet"
	mesh.mesh = quad
	mesh.material_override = mat
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mesh)
	mesh.position = Vector3(0.0, 0.35, 0.0)
	mesh.scale = Vector3.ONE * reach * 0.08
	var grow := mesh.create_tween()
	if delay > 0.0:
		grow.tween_interval(delay)
	grow.tween_property(mesh, "scale", Vector3.ONE * reach, duration) \
		.set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	var fade := mesh.create_tween()
	if delay > 0.0:
		fade.tween_interval(delay)
	fade.tween_interval(duration * 0.30)
	fade.tween_property(mat, "shader_parameter/alpha", 0.0, duration * 0.70)
	var tree := root.get_tree()
	if tree != null:
		tree.create_timer(delay + duration + 0.12).timeout.connect(mesh.queue_free)


## A thin additive rim, so the wave still reads when the screen is smooth.
static func _rim_ring(root: Node3D, reach: float, duration: float, tint: Color) -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.billboard_keep_scale = true
	mat.albedo_texture = _ring_texture()
	mat.albedo_color = Color(tint.r, tint.g, tint.b, 0.50)
	mat.emission_enabled = true
	mat.emission = tint
	mat.emission_energy_multiplier = 3.0
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_receive_shadows = true
	var mesh := MeshInstance3D.new()
	mesh.name = "ShockRim"
	mesh.mesh = quad
	mesh.material_override = mat
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mesh)
	mesh.position = Vector3(0.0, 0.30, 0.0)
	mesh.scale = Vector3.ONE * reach * 0.1
	var grow := mesh.create_tween()
	grow.tween_property(mesh, "scale", Vector3.ONE * reach, duration) \
		.set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	var fade := mesh.create_tween()
	fade.tween_property(mat, "albedo_color:a", 0.0, duration)
	var tree := root.get_tree()
	if tree != null:
		tree.create_timer(duration + 0.1).timeout.connect(mesh.queue_free)


## A ring of dust that runs out flat along the road, plus slow low puffs.
static func _dust_ring(root: Node3D, data: Dictionary) -> void:
	var scale := float(data["scale"])
	var ground := -root.global_position.y + 0.07
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_texture = _ring_texture()
	mat.albedo_color = Color(0.72, 0.66, 0.58, 0.62)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_receive_shadows = true
	var mesh := MeshInstance3D.new()
	mesh.name = "DustRing"
	mesh.mesh = quad
	mesh.material_override = mat
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mesh)
	mesh.position = Vector3(0.0, ground, 0.0)
	mesh.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	mesh.scale = Vector3.ONE * (0.5 + 0.4 * scale)
	var grow := mesh.create_tween()
	grow.tween_property(mesh, "scale", Vector3.ONE * (5.0 + 2.4 * scale), 1.15) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	var fade := mesh.create_tween()
	fade.tween_interval(0.25)
	fade.tween_property(mat, "albedo_color:a", 0.0, 1.0)
	var tree := root.get_tree()
	if tree != null:
		tree.create_timer(1.5).timeout.connect(mesh.queue_free)

	var dust := make_puffs(_scaled(int(16.0 * float(data["smoke"]))), 3.0, minf(2.0 * scale, 4.2), false)
	dust.name = "DustPuffs"
	var p := dust.process_material as ParticleProcessMaterial
	p.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	p.emission_ring_axis = Vector3.UP
	p.emission_ring_radius = 0.8 * scale
	p.emission_ring_inner_radius = 0.15
	p.emission_ring_height = 0.2
	p.direction = Vector3(0.0, 0.30, 0.0)
	p.spread = 70.0
	p.initial_velocity_min = 3.0 * scale
	p.initial_velocity_max = 6.0 * scale
	p.gravity = Vector3(WIND.x * 0.35, 0.30, WIND.z * 0.35)
	p.damping_min = 1.6
	p.damping_max = 3.0
	p.scale_min = 0.6
	p.scale_max = 1.5
	p.color_ramp = _smoke_ramp(Color(0.62, 0.57, 0.50), 0.48, 0.85)
	root.add_child(dust)
	dust.position = Vector3(0.0, ground + 0.10, 0.0)
	dust.emitting = true
	if tree != null:
		tree.create_timer(3.6).timeout.connect(dust.queue_free)


## Warm light on the road under a blast. A nuke keeps it for much longer.
static func _ground_glow(root: Node3D, data: Dictionary, strength: float, duration: float) -> void:
	var scale := float(data["scale"])
	var ground := -root.global_position.y + 0.05
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_DISABLED
	mat.albedo_texture = _soft_dot()
	var hot: Color = data["hot"]
	mat.albedo_color = Color(hot.r, hot.g, hot.b, strength)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_receive_shadows = true
	var mesh := MeshInstance3D.new()
	mesh.name = "GroundGlow"
	mesh.mesh = quad
	mesh.material_override = mat
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mesh)
	mesh.position = Vector3(0.0, ground, 0.0)
	mesh.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	mesh.scale = Vector3.ONE * (0.8 + scale)
	var grow := mesh.create_tween()
	grow.tween_property(mesh, "scale", Vector3.ONE * (4.0 + 2.6 * scale), duration) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	var fade := mesh.create_tween()
	fade.tween_property(mat, "albedo_color:a", 0.0, duration * 1.4).set_delay(0.12)
	var tree := root.get_tree()
	if tree != null:
		tree.create_timer(duration * 1.6 + 0.2).timeout.connect(mesh.queue_free)


# --- smoke -------------------------------------------------------------------

## Three depths of smoke: a dense dark core, a wide mid body and a light outer
## layer. They rise, roll, drift with the wind and thin out over 6 to 9 s.
static func _smoke(root: Node3D, data: Dictionary) -> void:
	var scale := float(data["scale"])
	var factor := float(data["smoke"])
	var tint: Color = data["smoke_tint"]
	var ground := -root.global_position.y

	var core := make_puffs(_scaled(int(15.0 * factor)), 4.4, minf(2.5 * scale, 5.5), false)
	core.name = "SmokeCore"
	var p := core.process_material as ParticleProcessMaterial
	p.emission_sphere_radius = 0.55 * scale
	p.direction = Vector3(0.0, 1.0, 0.0)
	p.spread = 55.0
	p.initial_velocity_min = 1.6 * scale
	p.initial_velocity_max = 4.4 * scale
	p.gravity = Vector3(WIND.x * 0.45, 1.5, WIND.z * 0.45)
	p.damping_min = 1.2
	p.damping_max = 2.4
	p.scale_min = 0.55
	p.scale_max = 1.1
	p.color_ramp = _smoke_ramp(tint, 0.88, 0.55)
	root.add_child(core)
	core.position = Vector3(0.0, 0.4 * scale, 0.0)
	core.emitting = true

	var body := make_puffs(_scaled(int(17.0 * factor)), 7.0, minf(3.2 * scale, 6.0), false)
	body.name = "SmokeBody"
	var b := body.process_material as ParticleProcessMaterial
	b.emission_sphere_radius = 1.0 * scale
	b.direction = Vector3(0.0, 0.75, 0.0)
	b.spread = 80.0
	b.initial_velocity_min = 1.8 * scale
	b.initial_velocity_max = 4.0 * scale
	b.gravity = Vector3(WIND.x * 0.9, 0.95, WIND.z * 0.9)
	b.damping_min = 0.6
	b.damping_max = 1.7
	b.scale_min = 0.7
	b.scale_max = 1.5
	b.color_ramp = _smoke_ramp(tint.lightened(0.10), 0.66, 0.55)
	root.add_child(body)
	body.position = Vector3(0.0, 0.9 * scale, 0.0)
	body.emitting = true

	var outer := make_puffs(_scaled(int(11.0 * factor)), 9.0, minf(3.8 * scale, 6.5), false)
	outer.name = "SmokeOuter"
	var o := outer.process_material as ParticleProcessMaterial
	o.emission_sphere_radius = 1.6 * scale
	o.direction = Vector3(0.0, 0.45, 0.0)
	o.spread = 95.0
	o.initial_velocity_min = 2.2 * scale
	o.initial_velocity_max = 4.6 * scale
	o.gravity = Vector3(WIND.x * 1.35, 0.55, WIND.z * 1.35)
	o.damping_min = 0.4
	o.damping_max = 1.2
	o.scale_min = 0.8
	o.scale_max = 1.8
	o.color_ramp = _smoke_ramp(tint.lightened(0.22), 0.40, 0.60)
	root.add_child(outer)
	outer.position = Vector3(0.0, 1.2 * scale, 0.0)
	outer.emitting = true

	# The smoke must not sink through the road.
	if ground < 0.0:
		for node: Node3D in [core, body, outer]:
			node.position.y = maxf(node.position.y, ground + 0.3)

	var tree := root.get_tree()
	if tree != null:
		tree.create_timer(4.9).timeout.connect(core.queue_free)
		tree.create_timer(7.6).timeout.connect(body.queue_free)
		tree.create_timer(9.6).timeout.connect(outer.queue_free)


static func _smoke_ramp(tint: Color, peak: float, warm: float) -> Texture2D:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.10, 0.34, 0.68, 0.88, 1.0])
	gradient.colors = PackedColorArray([
		Color(tint.r * warm, tint.g * warm, tint.b * warm, 0.0),
		Color(tint.r * warm, tint.g * warm * 0.96, tint.b * 0.9, peak),
		Color(tint.r, tint.g, tint.b, peak * 0.86),
		Color(tint.r * 1.18, tint.g * 1.18, tint.b * 1.20, peak * 0.52),
		Color(tint.r * 1.35, tint.g * 1.35, tint.b * 1.38, peak * 0.22),
		Color(tint.r * 1.45, tint.g * 1.45, tint.b * 1.5, 0.0),
	])
	return _ramp_texture(gradient)


# --- sparks ------------------------------------------------------------------

static func _sparks(root: Node3D, data: Dictionary, profile: String) -> void:
	var scale := float(data["scale"])
	var hot: Color = data["hot"]
	var amount := _scaled(int(8.0 + 20.0 * scale))
	FXUtil.sparks(root, Vector3.ZERO, Vector3.UP, amount, Color(1.0, 0.90, 0.58))
	FXUtil.grit(root, Vector3.ZERO, _scaled(int(10.0 + 10.0 * scale)), Color(0.35, 0.33, 0.31))
	if profile == "rocket" or profile == "bomblet" or profile == "hammer" or profile == "sonic":
		return
	if profile == "nuke" or profile == "tanker" or profile == "c4":
		FXUtil.embers(root, Vector3.UP * 0.6, Vector3.UP, _scaled(int(16.0 * scale)), hot)


## Shake and the white edge on the screen. Both are cut hard: nothing past
## 18 m, a quarter of the old trauma, and hammer, rocket and sonic give none.
static func _screen_and_shake(parent: Node, pos: Vector3, data: Dictionary, profile: String) -> void:
	var cutoff := 60.0 if profile == "nuke" else 18.0
	var camera: Camera3D = null
	var viewport := parent.get_viewport()
	if viewport != null:
		camera = viewport.get_camera_3d()
	var dist := 0.0
	if camera != null:
		dist = camera.global_position.distance_to(pos)
	var falloff := 0.0
	if dist < cutoff:
		falloff = pow(clampf(1.0 - dist / cutoff, 0.0, 1.0), 3.0)
	if falloff <= 0.002:
		return
	var trauma := float(data["shake"]) * falloff
	var player := parent.get_tree().get_first_node_in_group("player")
	if player != null and player.has_method("add_trauma") and trauma > 0.0:
		player.add_trauma(trauma)
	var flash := float(data["flash"]) * falloff
	if flash > 0.02:
		PostFX.screen_flash(flash)


# --- building blocks ---------------------------------------------------------

## One soft puff system. Additive for fire, alpha for smoke and dust. The
## caller sets shape, motion and colour, then adds and starts it.
static func make_puffs(amount: int, lifetime: float, size: float, additive: bool) -> GPUParticles3D:
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = 0.4
	process.direction = Vector3(0.0, 1.0, 0.0)
	process.spread = 90.0
	process.gravity = Vector3.ZERO
	process.damping_min = 1.0
	process.damping_max = 2.4
	process.scale_min = 0.7
	process.scale_max = 1.4
	process.particle_flag_rotate_y = true
	process.angle_min = 0.0
	process.angle_max = 360.0

	var scale_curve := Curve.new()
	scale_curve.add_point(Vector2(0.0, 0.35))
	scale_curve.add_point(Vector2(0.22, 1.0))
	scale_curve.add_point(Vector2(1.0, 1.9))
	process.scale_curve = _curve_texture(scale_curve)

	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0) * size
	quad.material = _fire_material_or_create() if additive else _smoke_material_or_create()

	var particles := GPUParticles3D.new()
	particles.amount = clampi(amount, 1, 600)
	particles.lifetime = lifetime
	particles.one_shot = true
	particles.explosiveness = 0.82
	particles.randomness = 0.55
	particles.fixed_fps = 0
	particles.local_coords = false
	particles.process_material = process
	particles.draw_pass_1 = quad
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	particles.visibility_aabb = AABB(Vector3.ONE * -70.0, Vector3.ONE * 190.0)
	particles.emitting = false
	return particles


## A soft dot billboard material, shared by every smoke puff.
static func smoke_material() -> StandardMaterial3D:
	return _smoke_material_or_create()


static func soft_dot() -> Texture2D:
	return _soft_dot()


static func ring_texture() -> Texture2D:
	return _ring_texture()


static func _sphere(root: Node3D, radius: float, color: Color, energy: float, alpha: float) -> MeshInstance3D:
	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = radius * 2.0
	sphere.radial_segments = 20
	sphere.rings = 12
	var mesh := MeshInstance3D.new()
	mesh.mesh = sphere
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_color = Color(color.r, color.g, color.b, alpha)
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = energy
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_receive_shadows = true
	mesh.material_override = mat
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mesh)
	return mesh


static func _scaled(amount: int) -> int:
	return maxi(4, int(float(amount) * (0.55 + 0.30 * float(quality))))


static func _ramp_texture(gradient: Gradient) -> GradientTexture1D:
	var texture := GradientTexture1D.new()
	texture.gradient = gradient
	texture.width = 128
	return texture


static func _curve_texture(curve: Curve) -> CurveTexture:
	var texture := CurveTexture.new()
	texture.curve = curve
	return texture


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
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_smoke_material = mat
	return _smoke_material


static func _fire_material_or_create() -> StandardMaterial3D:
	if _fire_material != null:
		return _fire_material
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
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_fire_material = mat
	return _fire_material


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


static func _soft_dot() -> Texture2D:
	if _dot_texture != null:
		return _dot_texture
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.4, 0.7, 1.0])
	gradient.colors = PackedColorArray([
		Color(1.0, 1.0, 1.0, 1.0),
		Color(1.0, 1.0, 1.0, 0.82),
		Color(1.0, 1.0, 1.0, 0.36),
		Color(1.0, 1.0, 1.0, 0.0),
	])
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	texture.width = 128
	texture.height = 128
	_dot_texture = texture
	return _dot_texture


static func _ring_texture() -> Texture2D:
	if _ring_tex != null:
		return _ring_tex
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.50, 0.68, 0.84, 0.94, 1.0])
	gradient.colors = PackedColorArray([
		Color(1.0, 1.0, 1.0, 0.0),
		Color(1.0, 1.0, 1.0, 0.0),
		Color(1.0, 1.0, 1.0, 0.30),
		Color(1.0, 1.0, 1.0, 0.95),
		Color(1.0, 1.0, 1.0, 0.30),
		Color(1.0, 1.0, 1.0, 0.0),
	])
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	texture.width = 256
	texture.height = 256
	_ring_tex = texture
	return _ring_tex
