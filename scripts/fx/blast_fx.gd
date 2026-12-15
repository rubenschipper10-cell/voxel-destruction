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
## Transparent puff fill of the last blast, for the GPU budget check.
static var last_fill := 0.0
static var last_quads := 0

## Wind that smoke and embers drift with.
const WIND := Vector3(0.85, 0.0, 0.32)

const SHOCK_SHADER := preload("res://shaders/shockwave.gdshader")
const FIRE_SHADER := preload("res://shaders/fire_puff.gdshader")
const SMOKE_SHADER := preload("res://shaders/smoke_puff.gdshader")

## scale: overall reach, core: fireball radius, light: flash energy,
## smoke / ring: size factors, shake / flash: screen effect at point blank,
## hot / deep: fireball colours, smoke_tint: smoke base colour.
const PROFILES := {
	"rocket": {
		"scale": 1.0, "core": 1.4, "light": 28.0, "smoke": 1.0, "ring": 1.0,
		"shake": 0.55, "flash": 0.10,
		"hot": Color(1.0, 0.60, 0.20), "deep": Color(0.32, 0.09, 0.03),
		"smoke_tint": Color(0.34, 0.30, 0.26), "light_color": Color(1.0, 0.66, 0.32),
	},
	"c4": {
		"scale": 1.5, "core": 2.1, "light": 42.0, "smoke": 1.25, "ring": 1.35,
		"shake": 0.65, "flash": 0.30,
		"hot": Color(1.0, 0.68, 0.24), "deep": Color(0.36, 0.10, 0.03),
		"smoke_tint": Color(0.33, 0.29, 0.25), "light_color": Color(1.0, 0.74, 0.40),
	},
	"grenade": {
		"scale": 1.0, "core": 1.3, "light": 22.0, "smoke": 0.85, "ring": 0.9,
		"shake": 0.45, "flash": 0.22,
		"hot": Color(1.0, 0.74, 0.28), "deep": Color(0.34, 0.12, 0.04),
		"smoke_tint": Color(0.36, 0.32, 0.27), "light_color": Color(1.0, 0.78, 0.45),
	},
	"cluster": {
		"scale": 1.1, "core": 1.5, "light": 24.0, "smoke": 0.9, "ring": 1.0,
		"shake": 0.40, "flash": 0.18,
		"hot": Color(1.0, 0.66, 0.22), "deep": Color(0.34, 0.10, 0.03),
		"smoke_tint": Color(0.35, 0.31, 0.26), "light_color": Color(1.0, 0.72, 0.38),
	},
	"bomblet": {
		"scale": 0.5, "core": 0.8, "light": 10.0, "smoke": 0.45, "ring": 0.45,
		"shake": 0.18, "flash": 0.08,
		"hot": Color(1.0, 0.72, 0.28), "deep": Color(0.34, 0.11, 0.03),
		"smoke_tint": Color(0.38, 0.34, 0.29), "light_color": Color(1.0, 0.76, 0.42),
	},
	"barrel": {
		"scale": 0.8, "core": 1.1, "light": 18.0, "smoke": 0.8, "ring": 0.7,
		"shake": 0.45, "flash": 0.16,
		"hot": Color(1.0, 0.56, 0.18), "deep": Color(0.28, 0.08, 0.02),
		"smoke_tint": Color(0.28, 0.25, 0.22), "light_color": Color(1.0, 0.62, 0.28),
	},
	"tanker": {
		"scale": 2.3, "core": 3.6, "light": 78.0, "smoke": 1.8, "ring": 1.9,
		"shake": 0.75, "flash": 0.40,
		"hot": Color(1.0, 0.58, 0.18), "deep": Color(0.28, 0.06, 0.02),
		"smoke_tint": Color(0.24, 0.21, 0.19), "light_color": Color(1.0, 0.60, 0.26),
	},
	"nuke": {
		"scale": 3.3, "core": 8.0, "light": 170.0, "smoke": 1.8, "ring": 2.6,
		"shake": 0.80, "flash": 0.55,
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
static var _smoke_material: ShaderMaterial
static var _fire_material: ShaderMaterial
static var _hot_material: StandardMaterial3D
static var _noise_tex: Texture2D
## Only the blast's own puffs count toward the fill budget. A collapse dust
## cloud or a landing puff must not inflate the number the gate checks.
static var _fill_on := true


static func spawn(parent: Node, pos: Vector3, profile := "rocket") -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var data: Dictionary = PROFILES.get(profile, PROFILES["rocket"])
	last_fill = 0.0
	last_quads = 0
	_fill_on = true
	var root := Node3D.new()
	root.name = "BlastFX"
	root.add_to_group("transient_fx")
	parent.add_child(root)
	root.global_position = pos

	# The first frame pays only for the flash, the fire and the wave. The
	# ground layers, smoke and sparks arrive one beat later, so a blast never
	# builds a dozen systems in one frame.
	_fireball(root, data)
	_blast_light(root, data)
	_shockwave(root, data)
	var tree := parent.get_tree()
	if tree != null:
		var root_id := root.get_instance_id()
		tree.create_timer(0.035).timeout.connect(func() -> void:
			var node = instance_from_id(root_id)
			if node != null:
				if float(data["ring"]) > 0.0:
					_dust_ring(node, data)
				_ground_glow(node, data, 0.55, 1.5)
				_smoke(node, data)
				if float(data["scale"]) >= 1.4:
					_plume(node, data)
				_sparks(node, data, profile)
		)
	_screen_and_shake(parent, pos, data, profile)

	stats["core"] += 1
	stats["smoke"] += 1
	if float(data["ring"]) > 0.0:
		stats["ring"] += 1
	stats["sparks"] += 1
	stats["dust"] += 1

	if tree != null:
		tree.create_timer(12.0).timeout.connect(root.queue_free)


## A big, slow cloud for a falling building. It grows, rises and thins out.
static func spawn_dust_cloud(parent: Node, pos: Vector3, size: float) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var grow := clampf(size, 0.6, 3.0)
	_fill_on = false
	var cloud := make_puffs(_scaled(int(52.0 + 26.0 * grow)), 8.5, 5.4 * grow, false)
	_fill_on = true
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


## The dust a landing piece throws up, sized by how hard it hit. Light pieces
## only scuff the ground: the strength comes from the speed and the mass.
static func spawn_landing_dust(parent: Node, pos: Vector3, speed: float, mass: float) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var weight := clampf(mass / 60.0, 0.25, 2.0)
	var strength := clampf(speed / 10.0, 0.3, 1.6) * weight
	_fill_on = false
	var puff := make_puffs(clampi(int(3.0 + 6.0 * strength), 3, 14), 1.35, 0.55 + 0.65 * strength, false)
	_fill_on = true
	puff.name = "LandingDust"
	puff.add_to_group("transient_fx")
	var p := puff.process_material as ParticleProcessMaterial
	p.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.16 + 0.12 * strength
	p.direction = Vector3.UP
	p.spread = 85.0
	p.initial_velocity_min = 0.5
	p.initial_velocity_max = 1.2 + 1.7 * strength
	p.gravity = Vector3(WIND.x * 0.35, 0.22, WIND.z * 0.35)
	p.damping_min = 1.2 + strength
	p.damping_max = 2.4 + strength * 1.4
	p.scale_min = 0.5
	p.scale_max = 1.2
	p.color_ramp = _smoke_ramp(Color(0.60, 0.56, 0.50), 0.30 + 0.10 * strength, 0.9)
	parent.add_child(puff)
	puff.global_position = pos
	puff.emitting = true
	parent.get_tree().create_timer(1.9).timeout.connect(puff.queue_free)
	stats["dust"] += 1


## Fine grit that hangs in the air after a collapse and sinks over a second or
## two. Wide, slow and faint, so a fall leaves a haze instead of a clean street.
static func spawn_settle_dust(parent: Node, pos: Vector3, size: float) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var grow := clampf(size, 0.5, 3.0)
	_fill_on = false
	var haze := make_puffs(clampi(int(8.0 + 8.0 * grow), 6, 30), 3.8, 2.2 + 1.2 * grow, false)
	_fill_on = true
	haze.name = "SettleDust"
	haze.add_to_group("transient_fx")
	var p := haze.process_material as ParticleProcessMaterial
	p.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	p.emission_ring_axis = Vector3.UP
	p.emission_ring_radius = 1.5 * grow
	p.emission_ring_inner_radius = 0.2
	p.emission_ring_height = 0.9
	p.direction = Vector3(0.0, 0.22, 0.0)
	p.spread = 82.0
	p.initial_velocity_min = 0.25
	p.initial_velocity_max = 1.15
	# A small downward pull: the haze settles instead of rising like smoke.
	p.gravity = Vector3(WIND.x * 0.45, -0.16, WIND.z * 0.45)
	p.damping_min = 0.55
	p.damping_max = 1.45
	p.scale_min = 0.8
	p.scale_max = 1.8
	p.color_ramp = _smoke_ramp(Color(0.62, 0.58, 0.52), 0.26, 0.92)
	parent.add_child(haze)
	haze.global_position = pos + Vector3(0.0, 0.35 + 0.25 * grow, 0.0)
	haze.emitting = true
	parent.get_tree().create_timer(4.3).timeout.connect(haze.queue_free)
	stats["dust"] += 1


## A small puff, used for a muzzle and for a barrel that tips over.
static func spawn_smoke(parent: Node, pos: Vector3, strength: float) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	_fill_on = false
	var puff := make_puffs(_scaled(int(8.0 * strength + 4.0)), 1.5, 1.1 + strength * 0.7, false)
	_fill_on = true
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

## Fire made of many small shaded pieces, not one card. They churn, the rims
## erode, and each piece cools white to yellow to orange to dark red inside
## the life of the burst. One small, very bright core does the bloom.
static func _fireball(root: Node3D, data: Dictionary) -> void:
	var scale := float(data["scale"])
	var core := float(data["core"])
	var hot: Color = data["hot"]
	var deep: Color = data["deep"]

	var heart := _sphere(root, 0.30 * core, Color(1.0, 0.97, 0.88), 30.0, 0.95)
	heart.name = "FireCore"
	heart.scale = Vector3.ONE * 0.22
	var heart_mat := heart.material_override as StandardMaterial3D
	var grow_heart := heart.create_tween()
	grow_heart.tween_property(heart, "scale", Vector3.ONE * 1.05, 0.16) \
		.set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	var cool_heart := heart.create_tween()
	cool_heart.tween_interval(0.07)
	cool_heart.tween_property(heart_mat, "albedo_color", Color(1.0, 0.42, 0.10, 0.0), 0.22)
	cool_heart.parallel().tween_property(heart_mat, "emission", Color(1.0, 0.30, 0.05), 0.22)
	cool_heart.parallel().tween_property(heart_mat, "emission_energy_multiplier", 2.0, 0.22)

	# One white card for nine frames: the very short flash the eye reads before
	# the fireball has grown. It costs a single quad.
	_flash_card(root, 1.3 + scale * 0.9)

	var count := clampi(_scaled(int(16.0 + 14.0 * scale)), 14, 54)
	var puff := clampf(0.55 + 0.42 * scale, 0.7, 2.0)
	var fire := make_puffs(count, 0.78, puff, true)
	fire.name = "FirePieces"
	var fp := fire.process_material as ParticleProcessMaterial
	fp.emission_sphere_radius = 0.42 * core
	fp.direction = Vector3(0.0, 0.8, 0.0)
	fp.spread = 180.0
	fp.initial_velocity_min = 2.0 + 1.6 * scale
	fp.initial_velocity_max = 5.0 + 4.0 * scale
	fp.gravity = Vector3(WIND.x * 0.35, 2.8 + scale, WIND.z * 0.35)
	fp.damping_min = 1.4
	fp.damping_max = 3.4
	fp.scale_min = 0.55
	fp.scale_max = 1.35
	fp.angle_min = -180.0
	fp.angle_max = 180.0
	fp.angular_velocity_min = -70.0
	fp.angular_velocity_max = 70.0
	fp.turbulence_enabled = true
	fp.turbulence_noise_strength = 2.2
	fp.turbulence_noise_scale = 3.0
	fp.turbulence_noise_speed = Vector3.ONE * 0.9
	fp.color_ramp = _fire_ramp(hot, deep)
	root.add_child(fire)
	fire.emitting = true

	var tongues := make_puffs(maxi(6, count / 3), 0.5, puff * 0.55, true)
	tongues.name = "FireTongues"
	var tp := tongues.process_material as ParticleProcessMaterial
	tp.emission_sphere_radius = 0.30 * core
	tp.direction = Vector3.UP
	tp.spread = 150.0
	tp.initial_velocity_min = 5.0 + 3.0 * scale
	tp.initial_velocity_max = 11.0 + 6.0 * scale
	tp.gravity = Vector3(WIND.x * 0.4, 4.0, WIND.z * 0.4)
	tp.damping_min = 2.0
	tp.damping_max = 4.5
	tp.scale_min = 0.35
	tp.scale_max = 0.9
	tp.turbulence_enabled = true
	tp.turbulence_noise_strength = 2.6
	tp.turbulence_noise_scale = 2.2
	tp.turbulence_noise_speed = Vector3.ONE * 1.2
	tp.color_ramp = _fire_ramp(hot, deep)
	root.add_child(tongues)
	tongues.emitting = true

	var tree := root.get_tree()
	if tree != null:
		tree.create_timer(0.34).timeout.connect(heart.queue_free)
		tree.create_timer(0.95).timeout.connect(fire.queue_free)
		tree.create_timer(0.7).timeout.connect(tongues.queue_free)

	if scale >= 1.0:
		FireFX.shimmer(root.get_parent(), root.global_position + Vector3.UP * (0.7 + 0.25 * scale),
			minf(0.6 + scale * 0.40, 1.6))
	if scale >= 1.2:
		FXUtil.embers(root, Vector3.UP * 0.5, Vector3.UP, _scaled(int(10.0 + 8.0 * scale)), hot)


## Strong orange-white light: a hard spike that lights the street and the
## walls, then a slower tail, so the eye sees the flash land on the world.
static func _blast_light(root: Node3D, data: Dictionary) -> void:
	var scale := float(data["scale"])
	var energy := float(data["light"])
	var light := OmniLight3D.new()
	light.name = "BlastLight"
	light.light_color = data["light_color"]
	light.light_energy = energy
	light.omni_range = 15.0 + 16.0 * scale
	light.omni_attenuation = 0.8
	light.shadow_enabled = false
	light.light_volumetric_fog_energy = 2.2
	root.add_child(light)
	light.position = Vector3(0.0, 0.7 + scale * 0.35, 0.0)

	# A second, shorter light at street level: the pool on the ground under
	# the ball reads even when the camera is close.
	var low := OmniLight3D.new()
	low.name = "BlastLightLow"
	low.light_color = data["light_color"]
	low.light_energy = energy * 0.45
	low.omni_range = 10.0 + 8.0 * scale
	low.omni_attenuation = 1.1
	low.shadow_enabled = false
	root.add_child(low)
	low.position = Vector3(0.0, 0.6, 0.0)

	var spike := 0.10 + 0.06 * scale
	var tail := 0.55 + 0.10 * scale
	var tween := light.create_tween()
	tween.tween_property(light, "light_energy", energy * 0.55, spike)
	tween.tween_property(light, "light_energy", 0.0, tail).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	var low_tween := low.create_tween()
	low_tween.tween_property(low, "light_energy", 0.0, tail * 0.7).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	var tree := root.get_tree()
	if tree != null:
		tree.create_timer(spike + tail + 0.1).timeout.connect(light.queue_free)
		tree.create_timer(tail * 0.7 + 0.1).timeout.connect(low.queue_free)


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

	# Fewer, bigger puffs than before: each one is soft, noise eroded and
	# depth faded, so the bank reads as volume instead of a grey card. The
	# underside is dark and warm, the top is lighter and cooler.
	var core := make_puffs(clampi(_scaled(int(8.0 * factor + 2.0)), 5, 16), 5.6,
		minf(1.9 + 0.9 * scale, 4.2), false)
	core.name = "SmokeCore"
	var p := core.process_material as ParticleProcessMaterial
	p.emission_sphere_radius = 0.55 * scale
	p.direction = Vector3.UP
	p.spread = 62.0
	p.initial_velocity_min = 1.3 * scale
	p.initial_velocity_max = 3.6 * scale
	p.gravity = Vector3(WIND.x * 0.5, 1.6, WIND.z * 0.5)
	p.damping_min = 1.0
	p.damping_max = 2.2
	p.scale_min = 0.65
	p.scale_max = 1.2
	p.turbulence_enabled = true
	p.turbulence_noise_strength = 1.6
	p.turbulence_noise_scale = 4.0
	p.turbulence_noise_speed = Vector3.ONE * 0.25
	p.color_ramp = _smoke_ramp(tint, 0.94, 0.48)
	root.add_child(core)
	core.position = Vector3(0.0, 0.4 * scale, 0.0)
	core.emitting = true

	var body := make_puffs(clampi(_scaled(int(10.0 * factor + 2.0)), 6, 20), 7.6,
		minf(2.5 + 1.0 * scale, 5.2), false)
	body.name = "SmokeBody"
	var b := body.process_material as ParticleProcessMaterial
	b.emission_sphere_radius = 1.0 * scale
	b.direction = Vector3(0.0, 0.8, 0.0)
	b.spread = 78.0
	b.initial_velocity_min = 1.6 * scale
	b.initial_velocity_max = 4.2 * scale
	b.gravity = Vector3(WIND.x * 0.95, 0.95, WIND.z * 0.95)
	b.damping_min = 0.55
	b.damping_max = 1.6
	b.scale_min = 0.75
	b.scale_max = 1.45
	b.turbulence_enabled = true
	b.turbulence_noise_strength = 2.1
	b.turbulence_noise_scale = 3.2
	b.turbulence_noise_speed = Vector3.ONE * 0.3
	b.color_ramp = _smoke_ramp(tint.darkened(0.06), 0.70, 0.45)
	root.add_child(body)
	body.position = Vector3(0.0, 0.9 * scale, 0.0)
	body.emitting = true

	var outer := make_puffs(clampi(_scaled(int(5.0 * factor + 2.0)), 4, 12), 9.4,
		minf(2.9 + 1.1 * scale, 5.8), false)
	outer.name = "SmokeOuter"
	var o := outer.process_material as ParticleProcessMaterial
	o.emission_sphere_radius = 1.6 * scale
	o.direction = Vector3(0.0, 0.5, 0.0)
	o.spread = 95.0
	o.initial_velocity_min = 2.0 * scale
	o.initial_velocity_max = 4.6 * scale
	o.gravity = Vector3(WIND.x * 1.35, 0.55, WIND.z * 1.35)
	o.damping_min = 0.4
	o.damping_max = 1.2
	o.scale_min = 0.8
	o.scale_max = 1.7
	o.turbulence_enabled = true
	o.turbulence_noise_strength = 2.4
	o.turbulence_noise_scale = 2.6
	o.turbulence_noise_speed = Vector3.ONE * 0.22
	o.color_ramp = _smoke_ramp(tint.darkened(0.15), 0.40, 0.55)
	root.add_child(outer)
	outer.position = Vector3(0.0, 1.2 * scale, 0.0)
	outer.emitting = true

	# The smoke must not sink through the road.
	if ground < 0.0:
		for node: Node3D in [core, body, outer]:
			node.position.y = maxf(node.position.y, ground + 0.3)

	var tree := root.get_tree()
	if tree != null:
		tree.create_timer(6.2).timeout.connect(core.queue_free)
		tree.create_timer(8.6).timeout.connect(body.queue_free)
		tree.create_timer(11.2).timeout.connect(outer.queue_free)


## A narrow column of smoke that keeps rising out of the fireball, growing and
## drifting with the wind. Only the big blasts get it, so the puff budget holds.
static func _plume(root: Node3D, data: Dictionary) -> void:
	var scale := float(data["scale"])
	var tint: Color = data["smoke_tint"]
	var plume := make_puffs(clampi(_scaled(int(6.0 + 3.0 * scale)), 4, 14), 7.2,
		minf(1.7 + 0.7 * scale, 3.8), false)
	plume.name = "SmokePlume"
	var p := plume.process_material as ParticleProcessMaterial
	p.emission_sphere_radius = 0.45 * scale
	# A tight cone, not a ball: the pieces climb instead of spreading flat.
	p.direction = Vector3.UP
	p.spread = 18.0
	p.initial_velocity_min = 2.6 + 1.4 * scale
	p.initial_velocity_max = 5.0 + 2.2 * scale
	p.gravity = Vector3(WIND.x * 1.15, 0.85, WIND.z * 1.15)
	p.damping_min = 0.35
	p.damping_max = 1.1
	p.scale_min = 0.55
	p.scale_max = 1.05
	p.turbulence_enabled = true
	p.turbulence_noise_strength = 1.4
	p.turbulence_noise_scale = 3.6
	p.turbulence_noise_speed = Vector3.ONE * 0.22
	p.color_ramp = _smoke_ramp(tint.darkened(0.10), 0.55, 0.55)
	root.add_child(plume)
	plume.position = Vector3(0.0, 1.2 + 0.35 * scale, 0.0)
	plume.emitting = true
	var tree := root.get_tree()
	if tree != null:
		tree.create_timer(8.4).timeout.connect(plume.queue_free)


## One additive card, there for about two frames. The blast needs a hard white
## hit before the fire and the smoke arrive, or the eye reads only a warm ball.
static func _flash_card(root: Node3D, size: float) -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.billboard_keep_scale = true
	mat.albedo_texture = _soft_dot()
	mat.albedo_color = Color(1.0, 0.97, 0.90, 0.85)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.95, 0.86)
	mat.emission_energy_multiplier = 5.0
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_receive_shadows = true
	var mesh := MeshInstance3D.new()
	mesh.name = "FlashCard"
	mesh.mesh = quad
	mesh.material_override = mat
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mesh)
	mesh.position = Vector3(0.0, 0.45, 0.0)
	mesh.scale = Vector3.ONE * size * 0.35
	var grow := mesh.create_tween()
	grow.tween_property(mesh, "scale", Vector3.ONE * size, 0.09) \
		.set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	var fade := mesh.create_tween()
	fade.tween_property(mat, "albedo_color:a", 0.0, 0.11)
	var tree := root.get_tree()
	if tree != null:
		tree.create_timer(0.14).timeout.connect(mesh.queue_free)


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
	# Fast bright grains that fly out, slow down and fall, plus a side spray
	# that cuts across the fireball like the reference pictures.
	FXUtil.sparks(root, Vector3.UP * 0.3, Vector3.UP, _scaled(int(14.0 + 26.0 * scale)), Color(1.0, 0.93, 0.66))
	if scale >= 1.0:
		var side := Vector3(cos(randf() * TAU), 0.15, sin(randf() * TAU))
		FXUtil.sparks(root, Vector3.UP * 0.4, side, _scaled(int(8.0 + 14.0 * scale)), Color(1.0, 0.78, 0.40))
	FXUtil.grit(root, Vector3.ZERO, _scaled(int(14.0 + 14.0 * scale)), Color(0.35, 0.33, 0.31))
	if profile == "rocket" or profile == "bomblet" or profile == "hammer" or profile == "sonic":
		return
	if profile == "nuke" or profile == "tanker" or profile == "c4":
		FXUtil.embers(root, Vector3.UP * 0.8, Vector3.UP, _scaled(int(12.0 + 8.0 * scale)), hot)


## Shake and the white edge on the screen. Shake falls off with a cubic curve,
## stops at 18 m (60 m for the nuke), and the player setting scales it again.
## Hammer and sonic shake from their own hit point, not from this table.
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
	if flash > 0.16:
		PostFX.exposure_dip(flash)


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
	if _fill_on:
		last_quads += particles.amount
		last_fill += float(particles.amount) * size * size
	return particles


## A soft dot billboard material, shared by every smoke puff.
static func smoke_material() -> ShaderMaterial:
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


static func _smoke_material_or_create() -> ShaderMaterial:
	if _smoke_material != null:
		return _smoke_material
	var mat := ShaderMaterial.new()
	mat.shader = SMOKE_SHADER
	mat.set_shader_parameter("noise_tex", _noise_texture())
	mat.set_shader_parameter("softness", 2.4)
	mat.set_shader_parameter("erode", 0.46)
	mat.set_shader_parameter("warm", 0.16)
	_smoke_material = mat
	return _smoke_material


static func _fire_material_or_create() -> ShaderMaterial:
	if _fire_material != null:
		return _fire_material
	var mat := ShaderMaterial.new()
	mat.shader = FIRE_SHADER
	mat.set_shader_parameter("noise_tex", _noise_texture())
	mat.set_shader_parameter("erode", 0.55)
	mat.set_shader_parameter("softness", 0.45)
	mat.set_shader_parameter("heat", 1.0)
	_fire_material = mat
	return _fire_material


## A small tileable noise field for the fire and smoke shaders. Built once,
## on the CPU, so the first blast still does not wait on a GPU texture.
static func _noise_texture() -> Texture2D:
	if _noise_tex != null:
		return _noise_tex
	var noise := FastNoiseLite.new()
	noise.seed = 7
	noise.frequency = 0.045
	noise.fractal_octaves = 3
	# Seamless, because the shaders wrap the tile at UV 1.6 and 3.1.
	var image := noise.get_seamless_image(128, 128, false, false, true)
	image.convert(Image.FORMAT_RGBA8)
	_noise_tex = ImageTexture.create_from_image(image)
	return _noise_tex


## The heat of the fireball over its life: a white flash, then orange, then a
## dark brown, then grey smoke. The last third is what makes a blast cool down
## instead of just switching off.
static func _fire_ramp(hot: Color, deep: Color) -> Texture2D:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.07, 0.24, 0.48, 0.68, 0.86, 1.0])
	gradient.colors = PackedColorArray([
		Color(1.0, 0.99, 0.95, 0.0),
		Color(1.0, 0.98, 0.90, 1.0),
		Color(1.0, 0.90, 0.55, 1.0),
		Color(hot.r, hot.g * 0.80, hot.b * 0.45, 0.95),
		Color(deep.r * 1.25, deep.g * 0.85, deep.b * 0.70, 0.72),
		Color(0.30, 0.27, 0.24, 0.34),
		Color(0.22, 0.20, 0.19, 0.0),
	])
	return _ramp_texture(gradient)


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
