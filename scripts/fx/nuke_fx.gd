class_name NukeFX
extends RefCounted

## The mushroom cloud of the nuke. BlastFX.spawn(..., "nuke") makes the flash,
## the two fireballs, the shockwave and the heavy smoke at the point. This adds
## the parts that make it read as a nuke: a stem and a cap that rise together, a
## wide skirt at the base, a lit cap, falling embers and a long warm glow on the
## road. Every layer scales with the graphics preset, sits on the real ground,
## and the whole cloud is gone inside 9.6 s. Nothing runs per frame.

const WIND := Vector3(0.85, 0.0, 0.32)


static func spawn(parent: Node, pos: Vector3, radius: float, slow_host := false) -> void:
	FrameProfiler.enter("vfx_spawn")
	if parent == null or not parent.is_inside_tree():
		FrameProfiler.leave()
		return
	var ground_y := BlastFX.ground_height(parent, pos)
	BlastFX.spawn(parent, pos, "nuke", Vector3.UP, -1, false, Vector3.INF, slow_host)
	var tint := BlastFX.material_tint(BlastFX.last_material)

	var root := Node3D.new()
	root.name = "NukeFX"
	root.add_to_group("transient_fx")
	parent.add_child(root)
	root.global_position = pos
	var tree := parent.get_tree()
	# Ground is stored in the root's local space, so every layer is placed from
	# the real surface height instead of assuming y = 0.
	var ground := ground_y - pos.y
	var sm := BlastFX.size_mul()
	var lm := BlastFX.life_mul()
	var reach := clampf(radius, 6.0, 26.0) * sm
	var height := clampf(radius * 3.4, 18.0, 48.0) * sm
	var cap_radius := clampf(radius * 1.4, 7.0, 26.0) * sm

	# The cloud is built in waves over about 0.16 s. All of it in one frame is
	# a 20 ms particle bill, and the nuke must never freeze the game.
	# Slow host: keep the mushroom stem and cap, and drop the skirt, dust ring,
	# cap fire, cap glow/lip/light, long ground glow and embers.
	if tree != null:
		# An id, not the node: RESET MAP may free the cloud before a timer runs.
		var root_id := root.get_instance_id()
		if not slow_host:
			tree.create_timer(0.04).timeout.connect(func() -> void:
				var node = instance_from_id(root_id)
				if node != null:
					_base(node as Node3D, ground, reach, tree, tint, lm)
			)
		tree.create_timer(0.08).timeout.connect(func() -> void:
			var node = instance_from_id(root_id)
			if node != null:
				_stem_and_cap(node as Node3D, ground, height, cap_radius, reach, tree, tint, lm, slow_host)
		)
		if not slow_host:
			tree.create_timer(0.16).timeout.connect(func() -> void:
				var node = instance_from_id(root_id)
				if node != null:
					_long_glow(node as Node3D, ground, reach, tree, lm)
			)
			# Embers and ash that hang in the column and fall slowly, a beat later.
			tree.create_timer(0.24).timeout.connect(func() -> void:
				var node = instance_from_id(root_id)
				if node != null and node is Node3D:
					var n := node as Node3D
					FXUtil.embers(n, n.global_position + Vector3.UP * (2.0 + height * 0.05), Vector3.UP,
						18, Color(1.0, 0.68, 0.30))
			)

	BlastFX.stats["smoke"] += 1
	BlastFX.stats["dust"] += 1
	if tree != null:
		BlastFX.free_later(tree, root, BlastFX.CLEANUP_AFTER)
	FrameProfiler.leave()


## The wide, low ring of dust that runs out from the base.
static func _base(root: Node3D, ground: float, reach: float, tree: SceneTree, tint: Color, lm: float) -> void:
	if not is_instance_valid(root):
		return
	var high := BlastFX.quality >= 2
	var cm := minf(BlastFX.count_mul(), 1.0)
	var smn := minf(BlastFX.size_mul(), 1.0)
	var dust_col := tint.darkened(0.18) if high else tint.lightened(0.14 if tint.get_luminance() > 0.32 else 0.28)
	# Piece 23: MEDIUM+ clears the base skirt sooner so the crater is visible
	# in the clip after the cloud lifts.
	var skirt_life := 4.2 if BlastFX.quality >= 1 else 8.2
	var skirt := BlastFX.make_puffs(18 if high else 20, skirt_life, 4.2, false, cm, smn)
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
	p.scale_max = 1.5 if high else 2.2
	p.turbulence_enabled = true
	p.turbulence_noise_strength = 2.4
	p.turbulence_noise_scale = 3.0
	p.turbulence_noise_speed = Vector3.ONE * 0.3
	BlastFX.apply_ramp(skirt, _ramp(dust_col, 0.32 if high else 0.62))
	root.add_child(skirt)
	skirt.position = Vector3(0.0, ground + 0.5, 0.0)
	skirt.emitting = true
	if tree != null:
		BlastFX.free_later(tree, skirt, skirt.lifetime + 0.45)

	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_texture = BlastFX.ring_texture()
	var ring_mul := 0.85 if high else 1.08
	mat.albedo_color = Color(dust_col.r * ring_mul, dust_col.g * ring_mul, dust_col.b * ring_mul, 0.22 if high else 0.55)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_receive_shadows = true
	var ring := MeshInstance3D.new()
	ring.name = "NukeDustRing"
	ring.mesh = quad
	ring.material_override = mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(ring)
	# Real ground plane, a few centimetres above the road.
	ring.position = Vector3(0.0, ground + 0.045, 0.0)
	ring.basis = Basis(Vector3.RIGHT, -PI / 2.0)
	ring.scale = Vector3.ONE * reach * 0.4
	var grow_time := 1.7 * lm
	var fade_time := 2.4 * lm
	var grow := ring.create_tween()
	grow.tween_property(ring, "scale", Vector3.ONE * reach * 2.3, grow_time) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	var fade := ring.create_tween()
	fade.tween_interval(0.5 * lm)
	fade.tween_property(mat, "albedo_color:a", 0.0, fade_time)
	if tree != null:
		BlastFX.free_later(tree, ring, 0.5 * lm + fade_time + 0.25)
	BlastFX.stats["dust"] += 1


## A stem that climbs, carrying a ring of smoke that becomes the cap.
static func _stem_and_cap(root: Node3D, ground: float, height: float, cap_radius: float, reach: float,
		tree: SceneTree, tint: Color, lm: float, slow_host := false) -> void:
	if not is_instance_valid(root):
		return
	var high := BlastFX.quality >= 2
	# Piece 23: at MEDIUM and above the cap climbs faster and its puffs fade
	# sooner, so the crater shows through before the clip ends.
	var fast_cap := BlastFX.quality >= 1
	var cm := clampf(BlastFX.count_mul(), 0.72, 1.0)
	var smn := minf(BlastFX.size_mul(), 1.0)
	var stem_col := tint.darkened(0.48 if high else 0.46)
	var cap_col := tint.darkened(0.46 if high else 0.52)
	var stem := Node3D.new()
	stem.name = "NukeStem"
	root.add_child(stem)
	stem.position = Vector3(0.0, ground + 0.8, 0.0)
	# Piece 13: puff size follows the real cap radius; a fixed 2.5-4.4 m puff
	# left the stem and cap as sparse popcorn dots at LOW and ULTRA.
	var stem_p := BlastFX.make_puffs(10 if slow_host else 12, 3.4 if fast_cap else 4.2, cap_radius * 0.30, false, cm, 1.0)
	stem_p.name = "StemSmoke"
	var sp := stem_p.process_material as ParticleProcessMaterial
	# Piece 11 ULTRA: a low burst of the stem puffs follows the climbing stem,
	# so the column reaches from the ground to the cap as one shape.
	sp.emission_sphere_radius = 0.9
	sp.direction = Vector3(0.0, 1.0, 0.0)
	sp.spread = 11.0
	sp.initial_velocity_min = 2.4
	sp.initial_velocity_max = 5.8
	sp.gravity = Vector3(WIND.x * 0.30, 1.2, WIND.z * 0.30)
	sp.radial_accel_min = -0.6
	sp.radial_accel_max = -0.15
	sp.damping_min = 0.2
	sp.damping_max = 0.7
	sp.scale_min = 1.0
	sp.scale_max = 1.7
	sp.turbulence_enabled = true
	sp.turbulence_noise_strength = 1.5
	sp.turbulence_noise_scale = 5.0
	sp.turbulence_noise_speed = Vector3.ONE * 0.2
	BlastFX.apply_ramp(stem_p, _ramp(stem_col, 0.86))
	# Emit the stem puffs along the whole climb instead of in one puff at the
	# ground, so the column stays connected from road to cap.
	var stem_time := 2.0 * lm if fast_cap else 3.4 * lm
	stem_p.lifetime = (3.4 if fast_cap else 4.2) * minf(BlastFX.life_mul(), 1.0)
	stem_p.explosiveness = 0.16
	stem.add_child(stem_p)
	stem_p.emitting = true
	if tree != null:
		BlastFX.free_later(tree, stem_p, stem_p.lifetime + 0.4)

	var stem_tween := stem.create_tween()
	stem_tween.tween_property(stem, "position:y", ground + height * 0.60, stem_time) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	# The column leans a little as it climbs, then the cap drags it over.
	stem_tween.parallel().tween_property(stem, "rotation_degrees:z", 3.5, stem_time)
	stem_tween.parallel().tween_property(stem, "position:x", WIND.x * 1.2, stem_time)

	var cap := Node3D.new()
	cap.name = "NukeCap"
	root.add_child(cap)
	cap.position = Vector3(0.0, ground + 2.2, 0.0)

	var cap_p := BlastFX.make_puffs(10 if slow_host else 12, 4.6 if fast_cap else 8.2, cap_radius * 0.44, false, cm, 1.0)
	cap_p.name = "CapSmoke"
	var cp := cap_p.process_material as ParticleProcessMaterial
	cp.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	cp.emission_ring_axis = Vector3.UP
	cp.emission_ring_radius = cap_radius * 0.34
	cp.emission_ring_inner_radius = cap_radius * 0.08
	cp.emission_ring_height = 2.2
	cp.direction = Vector3(0.0, 0.9, 0.0)
	cp.spread = 40.0
	cp.initial_velocity_min = 1.2
	cp.initial_velocity_max = 3.2
	cp.gravity = Vector3(WIND.x * 0.9, 0.30, WIND.z * 0.9)
	# The ring turns as it rises, which makes the lip curl inward.
	cp.orbit_velocity_min = 0.28
	cp.orbit_velocity_max = 0.55
	cp.radial_accel_min = -0.4
	cp.radial_accel_max = -0.10
	cp.damping_min = 0.5
	cp.damping_max = 1.5
	cp.scale_min = 0.90
	cp.scale_max = 1.5
	cp.turbulence_enabled = true
	cp.turbulence_noise_strength = 2.0
	cp.turbulence_noise_scale = 3.5
	cp.turbulence_noise_speed = Vector3.ONE * 0.18
	BlastFX.apply_ramp(cap_p, _ramp(cap_col, 0.92))
	# Both bursts ride the cap node, so they climb with it.
	cap_p.local_coords = true
	cap.add_child(cap_p)
	cap_p.emitting = true
	if tree != null:
		BlastFX.free_later(tree, cap_p, cap_p.lifetime + 0.4)
	# Piece 13: the ragged billboard cloud now covers every preset, so LOW and
	# MEDIUM get the same cap and stem silhouette as HIGH/ULTRA without adding
	# particle fill (the smoke_test budget only counts make_puffs fill).
	_mesh_cloud(root, cap, ground, height, cap_radius, tree, high)

	var cap_time := 2.4 * lm if fast_cap else 4.2 * lm
	var cap_drift := 3.0 * lm if fast_cap else 5.0 * lm
	var cap_tween := cap.create_tween()
	cap_tween.tween_property(cap, "position:y", ground + height, cap_time) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	cap_tween.parallel().tween_property(cap, "position:x", WIND.x * 4.0, cap_drift)
	cap_tween.parallel().tween_property(cap, "position:z", WIND.z * 4.0, cap_drift)

	# Slow host stops here: the cap fire, lit glow, cap light and rolling lip
	# are secondary to the cloud itself.
	if slow_host:
		return

	# A fast ring of fire at the base of the cap, gone in two seconds.
	# Piece 15: short cap embers; they are gone by 1.0 s so no specks remain
	# over the dark cap on MEDIUM, HIGH or ULTRA.
	var fire := BlastFX.make_puffs(6, 0.70, 1.9, true)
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
	fr.scale_min = 0.55
	fr.scale_max = 1.0
	BlastFX.apply_ramp(fire, _hot_ramp())
	# The cap fire also rides the cap node.
	fire.local_coords = true
	cap.add_child(fire)
	fire.emitting = true
	if tree != null:
		BlastFX.free_later(tree, fire, fire.lifetime + 0.35)

	# Piece 13: the old flattened sphere glow read as a hard-edged saucer around
	# the cap. A soft additive card gives the lit underside without any rim.
	var glow := MeshInstance3D.new()
	glow.name = "NukeGlow"
	var gquad := QuadMesh.new()
	gquad.size = Vector2(2.0, 2.0)
	var glow_mat := StandardMaterial3D.new()
	glow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	glow_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	glow_mat.billboard_keep_scale = true
	glow_mat.albedo_texture = BlastFX.soft_dot()
	# Piece 14: only LOW keeps the stronger warm card. MEDIUM/HIGH/ULTRA use a
	# thin card so it does not tint the whole sky orange.
	glow_mat.albedo_color = Color(1.0, 0.56, 0.24, 0.11 if BlastFX.quality == 0 else 0.05)
	glow_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	glow_mat.disable_receive_shadows = true
	glow.mesh = gquad
	glow.material_override = glow_mat
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cap.add_child(glow)
	glow.position = Vector3(0.0, -cap_radius * 0.10, 0.0)
	glow.scale = Vector3.ONE * cap_radius * 1.5
	var glow_fade := glow.create_tween()
	glow_fade.tween_property(glow_mat, "albedo_color:a", 0.0, 3.5 * lm).set_delay(0.8)
	if tree != null:
		BlastFX.free_later(tree, glow, 0.8 + 3.5 * lm + 0.25)

	var cap_light := OmniLight3D.new()
	cap_light.light_color = Color(1.0, 0.55, 0.20)
	# Piece 13: the cap light ceiling goes down with the blast light so ULTRA
	# keeps the sky contrast instead of washing the whole frame orange.
	cap_light.light_energy = minf(120.0 * BlastFX.light_mul(), 24.0)
	cap_light.omni_range = minf(95.0 * BlastFX.size_mul(), 70.0)
	cap_light.omni_attenuation = 0.85
	cap_light.shadow_enabled = false
	# Piece 14: no fog scatter from the cap light, so the sky stays as it was.
	cap_light.light_volumetric_fog_energy = 0.0
	cap.add_child(cap_light)
	var light_fade := cap_light.create_tween()
	light_fade.tween_property(cap_light, "light_energy", 0.0, 5.5 * lm).set_delay(0.4)
	if tree != null:
		BlastFX.free_later(tree, cap_light, 0.4 + 5.5 * lm + 0.25)



## A warm pool of light on the road that cools away slowly.
static func _long_glow(root: Node3D, ground: float, reach: float, tree: SceneTree, lm: float) -> void:
	if not is_instance_valid(root):
		return
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_texture = BlastFX.soft_dot()
	mat.albedo_color = Color(1.0, 0.58, 0.24, 0.07 if BlastFX.quality >= 2 else 0.11)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_receive_shadows = true
	var mesh := MeshInstance3D.new()
	mesh.name = "NukeGroundGlow"
	mesh.mesh = quad
	mesh.material_override = mat
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mesh)
	mesh.position = Vector3(0.0, ground + 0.04, 0.0)
	mesh.basis = Basis(Vector3.RIGHT, -PI / 2.0)
	mesh.scale = Vector3.ONE * reach * 0.8
	var grow_time := 2.4 * lm
	var fade_time := minf(5.5 * lm, 5.5)
	var grow := mesh.create_tween()
	grow.tween_property(mesh, "scale", Vector3.ONE * reach * 2.8, grow_time) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	var fade := mesh.create_tween()
	fade.tween_interval(0.4 * lm)
	fade.tween_property(mat, "albedo_color:a", 0.0, fade_time)
	if tree != null:
		BlastFX.free_later(tree, mesh, 0.4 * lm + fade_time + 0.25)


## Piece 14: cap embers start warm orange, never white, so no bright bits
## float over the dark cap at 1.0 s.
static func _hot_ramp() -> Texture2D:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.1, 0.32, 0.62, 0.85, 1.0])
	gradient.colors = PackedColorArray([
		Color(1.0, 0.48, 0.16, 0.0),
		Color(1.0, 0.42, 0.12, 0.42),
		Color(1.0, 0.34, 0.07, 0.48),
		Color(0.84, 0.24, 0.04, 0.36),
		Color(0.38, 0.08, 0.01, 0.18),
		Color(0.1, 0.02, 0.0, 0.0),
	])
	var texture := GradientTexture1D.new()
	texture.gradient = gradient
	texture.width = 128
	return texture


static var _detail_tex: ImageTexture
static var _cloud_quad_mesh: QuadMesh
## Piece 11: a small pool of cloud-card materials, built at load. The old path
## made a new StandardMaterial3D for every cloud puff on the first HIGH/ULTRA
## nuke frame (23+ new materials to upload and compile while playing).
const CLOUD_MATS_WARM := 24
static var _cloud_mat_free: Array[StandardMaterial3D] = []


## Piece 12: build the smoke detail texture, the shared cloud quad mesh and a
## cloud material at load so the first HIGH/ULTRA nuke does not pay for the
## noise image or shader compile on its blast frame.
static func warm_up() -> void:
	var tex := _smoke_detail_tex()
	if _cloud_quad_mesh == null:
		_cloud_quad_mesh = QuadMesh.new()
		_cloud_quad_mesh.size = Vector2.ONE
	while _cloud_mat_free.size() < CLOUD_MATS_WARM:
		_cloud_mat_free.append(_build_cloud_material(Color(0.5, 0.45, 0.42, 1.0), tex))


## The first pooled cloud material, for the load-time warm draw. No cloud
## puff has taken it yet, so the warm draw can hold it for two frames.
static func warm_materials() -> Array[Material]:
	var out: Array[Material] = []
	if not _cloud_mat_free.is_empty():
		out.append(_cloud_mat_free[0])
	return out


static func _hash2(ix: int, iy: int) -> float:
	var h := (ix * 374761393 + iy * 668265263) & 0x7fffffff
	h = ((h ^ (h >> 13)) * 1274126177) & 0x7fffffff
	return float(h & 0xffff) / 65535.0


static func _value_noise(x: float, y: float) -> float:
	var xi := floori(x)
	var yi := floori(y)
	var xf := x - float(xi)
	var yf := y - float(yi)
	var u := xf * xf * (3.0 - 2.0 * xf)
	var v := yf * yf * (3.0 - 2.0 * yf)
	var a := _hash2(xi, yi)
	var b := _hash2(xi + 1, yi)
	var c := _hash2(xi, yi + 1)
	var d := _hash2(xi + 1, yi + 1)
	return lerpf(lerpf(a, b, u), lerpf(c, d, u), v)


static func _fbm(x: float, y: float) -> float:
	var sum := 0.0
	var amp := 0.55
	var freq := 1.0
	for _i in 4:
		sum += amp * _value_noise(x * freq, y * freq)
		freq *= 2.07
		amp *= 0.5
	return clampf(sum, 0.0, 1.0)


## Ragged, wispy alpha texture for the HIGH/ULTRA cap and stem puffs. The
## soft_dot blob had clean edges and read as a stained circle; this one has
## torn edges, holes and inner density like smoke.
static func _smoke_detail_tex() -> ImageTexture:
	if _detail_tex != null:
		return _detail_tex
	const S := 112
	var img := Image.create(S, S, false, Image.FORMAT_RGBA8)
	for y in S:
		for x in S:
			var u := (float(x) + 0.5) / float(S) * 2.0 - 1.0
			var v := (float(y) + 0.5) / float(S) * 2.0 - 1.0
			var r := sqrt(u * u + v * v)
			var warp := _fbm(u * 1.3 + 7.4, v * 1.3 - 2.6)
			var n := _fbm(u * 2.6 + warp * 1.6 + 1.9, v * 2.6 - warp * 1.6 + 5.2)
			var edge := 1.0 - smoothstep(0.30, 0.95, r + (n - 0.5) * 0.62 + (warp - 0.5) * 0.25)
			var wisps := smoothstep(0.30, 0.72, n * 0.80 + warp * 0.35)
			var alpha := clampf(edge * (0.35 + 0.85 * wisps) * smoothstep(0.0, 0.18, edge), 0.0, 1.0)
			var shade := 0.58 + 0.42 * clampf(n * 0.75 + warp * 0.35, 0.0, 1.0)
			img.set_pixel(x, y, Color(shade, shade, shade, alpha))
	img.generate_mipmaps()
	_detail_tex = ImageTexture.create_from_image(img)
	return _detail_tex


static func _build_cloud_material(col: Color, tex: Texture2D) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.billboard_keep_scale = true
	mat.albedo_texture = tex
	mat.albedo_color = col
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_receive_shadows = true
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	return mat


static func _take_cloud_material(col: Color, tex: Texture2D) -> StandardMaterial3D:
	var mat: StandardMaterial3D = null
	if _cloud_mat_free.is_empty():
		mat = _build_cloud_material(col, tex)
	else:
		mat = _cloud_mat_free.pop_back()
		mat.albedo_color = col
	return mat


static func _release_cloud_material(mat: StandardMaterial3D) -> void:
	if mat != null and not _cloud_mat_free.has(mat) and _cloud_mat_free.size() < CLOUD_MATS_WARM * 2:
		_cloud_mat_free.append(mat)


## Piece 12: layered billboards for the HIGH/ULTRA cap and stem. Every cloud
## uses the torn smoke texture above: dark puffs build the body, lighter puffs
## on the lit side give volume, and cap/stem share the same palette so the
## cloud reads as one column. They keep contrast against the bright ULTRA sky
## where the shared smoke particles blend in.
static func _mesh_cloud(root: Node3D, cap: Node3D, ground: float, height: float, cap_radius: float, tree: SceneTree, full := true) -> void:
	var tex := _smoke_detail_tex()
	# Piece 14: pull the light cap puffs down from near white so they read as
	# ash grey on the dark cap, closer to the LOW look. HIGH/ULTRA use the
	# deeper palette because their brighter fog lowers cloud contrast.
	var cap_base := Color(0.28, 0.25, 0.23, 1.0)
	var cap_light := Color(0.54, 0.49, 0.45, 1.0)
	var stem_base := Color(0.32, 0.28, 0.26, 1.0)
	var stem_light := Color(0.46, 0.41, 0.38, 1.0)
	if full:
		cap_base = Color(0.21, 0.19, 0.18, 1.0)
		cap_light = Color(0.44, 0.40, 0.37, 1.0)
		stem_base = Color(0.24, 0.21, 0.20, 1.0)
		stem_light = Color(0.38, 0.34, 0.32, 1.0)
	# Piece 13: the cap and stem billboards scale with the real cap radius so
	# HIGH/ULTRA keep the cloud on the cap instead of a tiny blob inside it.
	var k := cap_radius / 20.0
	var cap_defs := [
		[Vector3(-8.0, 1.0, 0.0), Vector3(24.0, 16.0, 1.0), 0.74, 0.0],
		[Vector3(7.0, 2.0, 0.0), Vector3(26.0, 18.0, 1.0), 0.72, 0.05],
		[Vector3(0.0, -3.0, 0.0), Vector3(30.0, 17.0, 1.0), 0.80, 0.0],
		[Vector3(-4.0, 6.0, -1.0), Vector3(22.0, 15.0, 1.0), 0.62, 0.25],
		[Vector3(9.0, -4.0, 0.0), Vector3(18.0, 13.0, 1.0), 0.60, 0.0],
		[Vector3(-12.0, -2.0, 1.0), Vector3(16.0, 12.0, 1.0), 0.55, 0.10],
		[Vector3(3.0, 8.0, -2.0), Vector3(17.0, 12.0, 1.0), 0.50, 0.45],
		[Vector3(-6.0, 4.0, -1.0), Vector3(18.0, 12.0, 1.0), 0.48, 0.85],
		[Vector3(2.0, 3.0, 0.0), Vector3(20.0, 13.0, 1.0), 0.45, 0.75],
		[Vector3(8.0, 0.0, 0.0), Vector3(14.0, 10.0, 1.0), 0.40, 0.70],
		[Vector3(-10.0, 0.0, 0.0), Vector3(13.0, 9.0, 1.0), 0.36, 0.65],
		[Vector3(0.0, -4.0, 1.0), Vector3(16.0, 10.0, 1.0), 0.32, 0.45],
	]
	# LOW/MEDIUM use only the five big cap puffs and five stem puffs: still a
	# ragged cloud shape, with fewer mesh materials to free on RESET MAP.
	var cap_use := cap_defs.size() if full else 5
	for ci in cap_use:
		var d: Array = cap_defs[ci]
		var col := cap_base.lerp(cap_light, float(d[3]))
		col.a = float(d[2])
		var d_pos: Vector3 = d[0]
		var d_size: Vector3 = d[1]
		_cloud_quad(cap, tex, d_pos * k, d_size * k, col, tree)
	var stem_defs := [
		[0.10, 0.0, 0.0, Vector3(14.0, 11.0, 1.0), 0.62, 0.0],
		[0.20, -1.3, 0.4, Vector3(11.0, 10.0, 1.0), 0.58, 0.15],
		[0.31, 0.9, -0.3, Vector3(10.0, 9.0, 1.0), 0.56, 0.0],
		[0.42, -0.7, 0.3, Vector3(10.0, 9.0, 1.0), 0.56, 0.10],
		[0.53, 0.8, -0.2, Vector3(12.0, 10.0, 1.0), 0.58, 0.0],
		[0.63, -0.5, 0.2, Vector3(14.0, 10.0, 1.0), 0.62, 0.15],
		[0.72, 0.5, 0.0, Vector3(18.0, 12.0, 1.0), 0.66, 0.10],
		[0.18, -2.4, 0.2, Vector3(8.0, 7.0, 1.0), 0.32, 0.8],
		[0.38, 1.8, -0.2, Vector3(8.0, 7.0, 1.0), 0.32, 0.75],
		[0.58, 2.0, 0.0, Vector3(10.0, 8.0, 1.0), 0.34, 0.7],
		[0.70, -1.6, 0.2, Vector3(12.0, 9.0, 1.0), 0.36, 0.75],
	]
	for si in stem_defs.size():
		if not full and si not in [0, 1, 2, 4, 6]:
			continue
		var s: Array = stem_defs[si]
		var y := ground + height * float(s[0])
		var col := stem_base.lerp(stem_light, float(s[5]))
		col.a = float(s[4])
		var s_size: Vector3 = s[3]
		_cloud_quad(root, tex, Vector3(float(s[1]) * k, y, float(s[2]) * k), s_size * k, col, tree)


static func _cloud_quad(parent: Node3D, tex: Texture2D, pos: Vector3, size: Vector3, col: Color, tree: SceneTree) -> void:
	if _cloud_quad_mesh == null:
		_cloud_quad_mesh = QuadMesh.new()
		_cloud_quad_mesh.size = Vector2.ONE
	var mat := _take_cloud_material(col, tex)
	var mesh := MeshInstance3D.new()
	mesh.name = "CloudPuff"
	mesh.mesh = _cloud_quad_mesh
	mesh.material_override = mat
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mesh)
	mesh.position = pos
	mesh.scale = size
	# Piece 23: MEDIUM+ fades the mesh cap cloud earlier (crater reveal).
	var fast_cap := BlastFX.quality >= 1
	var delay := 1.0 if fast_cap else 4.2
	var fade_time := 1.3 if fast_cap else 3.0
	var fade := mesh.create_tween()
	fade.tween_interval(delay)
	fade.tween_property(mat, "albedo_color:a", 0.0, fade_time)
	fade.chain().tween_callback(_release_cloud_material.bind(mat))
	if tree != null:
		BlastFX.free_later(tree, mesh, delay + fade_time + 0.5)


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
