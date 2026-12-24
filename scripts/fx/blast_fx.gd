class_name BlastFX
extends RefCounted

## Layered explosions. Each blast is built from:
##   - a very short white core flash and a white-hot heart that cools through
##     yellow and orange to dark red,
##   - rotating, uneven fire blobs; cluster and nuke add a second smaller ball,
##   - a fast shockwave ring that lies on the ground, on a wall, or faces the
##     camera in the air, and fades while it warps the picture,
##   - a low ground dust ring, rolling smoke and wall dust, tinted by material,
##   - fast thin sparks that arc and skip off the ground, plus slow falling
##     embers,
##   - a real flash light and a cool ground glow.
## Every layer scales its count, size and lifetime with the graphics preset.
## All roots and emitters clean themselves up inside 10 s, and RESET MAP clears
## them at once through FXUtil.clear_transient().

static var quality := 1
static var stats := {"core": 0, "smoke": 0, "ring": 0, "sparks": 0, "dust": 0}
## Transparent puff fill of the last blast, for the GPU budget check.
static var last_fill := 0.0
static var last_quads := 0
## What the last blast saw, so a headless check can verify surface handling.
static var last_surface := "ground"
static var last_material := 0
static var last_ground_y := 1.0
static var last_anchor := Vector3.ZERO

const WIND := Vector3(0.85, 0.0, 0.32)
const CLEANUP_AFTER := 9.6
const MAX_PUFF_LIFE := 8.4
const GROUND_TOP := 1.0
## Piece 23: one non-additive smoke puff is a stack of 3 cards. The fill and
## quad counters use these, and the particle count is scaled down to stay in
## the smoke budget with all three cards counted.
const SMOKE_STACK_QUADS := 3
const SMOKE_STACK_AREA := 1.9336
const SMOKE_STACK_COUNT_MUL := 0.48
const SMOKE_LAYER_DEFS := [
	[0.0, 0.22, 0.94, 0.00, Vector2(0.00, 0.00)],
	[1.0, 0.00, 0.80, 0.62, Vector2(0.11, -0.06)],
	[2.0, -0.22, 0.64, -0.84, Vector2(-0.10, 0.07)],
]

const COUNT_MUL := [0.55, 0.85, 1.15, 1.45]
const SIZE_MUL := [0.82, 1.0, 1.12, 1.22]
const LIFE_MUL := [0.74, 1.0, 1.13, 1.25]
const LIGHT_MUL := [0.76, 1.0, 1.10, 1.22]

const SHOCK_SHADER := preload("res://shaders/shockwave.gdshader")
const FIRE_SHADER := preload("res://shaders/fire_puff.gdshader")
const GAS_SHADER := preload("res://shaders/fire_gas.gdshader")
const SMOKE_SHADER := preload("res://shaders/smoke_puff.gdshader")
const HALO_SHADER := preload("res://shaders/smoke_halo.gdshader")

## scale: overall reach, core: fireball radius, light: flash energy,
## smoke / ring: size factors, shake / flash: screen effect at point blank,
## hot / deep: fireball colours, smoke_tint: fallback smoke colour.
const PROFILES := {
	"rocket": {
		"scale": 1.0, "core": 1.4, "light": 2.2, "smoke": 1.0, "ring": 1.0,
		"shake": 0.55, "flash": 0.10,
		"hot": Color(1.0, 0.50, 0.13), "deep": Color(0.32, 0.09, 0.03),
		"smoke_tint": Color(0.34, 0.30, 0.26), "light_color": Color(1.0, 0.34, 0.07),
	},
	"c4": {
		"scale": 1.5, "core": 2.1, "light": 13.0, "smoke": 1.25, "ring": 1.35,
		"shake": 0.65, "flash": 0.30,
		"hot": Color(1.0, 0.68, 0.24), "deep": Color(0.36, 0.10, 0.03),
		"smoke_tint": Color(0.33, 0.29, 0.25), "light_color": Color(1.0, 0.74, 0.40),
	},
	"grenade": {
		"scale": 1.0, "core": 1.3, "light": 8.0, "smoke": 0.85, "ring": 0.9,
		"shake": 0.45, "flash": 0.22,
		"hot": Color(1.0, 0.74, 0.28), "deep": Color(0.34, 0.12, 0.04),
		"smoke_tint": Color(0.36, 0.32, 0.27), "light_color": Color(1.0, 0.78, 0.45),
	},
	"cluster": {
		"scale": 1.1, "core": 1.5, "light": 9.0, "smoke": 0.9, "ring": 1.0,
		"shake": 0.40, "flash": 0.18,
		"hot": Color(1.0, 0.66, 0.22), "deep": Color(0.34, 0.10, 0.03),
		"smoke_tint": Color(0.35, 0.31, 0.26), "light_color": Color(1.0, 0.72, 0.38),
	},
	"bomblet": {
		"scale": 0.5, "core": 0.8, "light": 4.5, "smoke": 0.45, "ring": 0.45,
		"shake": 0.18, "flash": 0.08,
		"hot": Color(1.0, 0.72, 0.28), "deep": Color(0.34, 0.11, 0.03),
		"smoke_tint": Color(0.38, 0.34, 0.29), "light_color": Color(1.0, 0.76, 0.42),
	},
	"barrel": {
		"scale": 0.8, "core": 1.1, "light": 7.0, "smoke": 0.8, "ring": 0.7,
		"shake": 0.45, "flash": 0.16,
		"hot": Color(1.0, 0.56, 0.18), "deep": Color(0.28, 0.08, 0.02),
		"smoke_tint": Color(0.28, 0.25, 0.22), "light_color": Color(1.0, 0.62, 0.28),
	},
	"tanker": {
		"scale": 2.3, "core": 3.6, "light": 22.0, "smoke": 1.8, "ring": 1.9,
		"shake": 0.75, "flash": 0.40,
		"hot": Color(1.0, 0.58, 0.18), "deep": Color(0.28, 0.06, 0.02),
		"smoke_tint": Color(0.24, 0.21, 0.19), "light_color": Color(1.0, 0.60, 0.26),
	},
	"nuke": {
		"scale": 3.3, "core": 8.0, "light": 120.0, "smoke": 1.8, "ring": 2.6,
		"shake": 0.80, "flash": 0.55,
		"hot": Color(1.0, 0.82, 0.48), "deep": Color(0.30, 0.10, 0.04),
		"smoke_tint": Color(0.30, 0.27, 0.24), "light_color": Color(1.0, 0.86, 0.62),
	},
	"sonic": {
		"scale": 0.5, "core": 0.5, "light": 3.0, "smoke": 0.35, "ring": 0.9,
		"shake": 0.0, "flash": 0.08,
		"hot": Color(0.60, 0.85, 1.0), "deep": Color(0.12, 0.28, 0.42),
		"smoke_tint": Color(0.45, 0.52, 0.58), "light_color": Color(0.62, 0.86, 1.0),
	},
	"hammer": {
		"scale": 0.45, "core": 0.35, "light": 1.8, "smoke": 0.22, "ring": 0.0,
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
## Puff emitters are pooled. Handing a fresh ParticleProcessMaterial to a
## GPUParticles3D costs about 2.4 ms on the CPU here, and one explosion builds
## several emitters. A reused emitter keeps its process material and only
## mutates cheap properties, so a blast or a collapse dust cloud pays almost
## nothing on its hit frame.
## Piece 10: 160 covers a full ULTRA C4 blast (159 puffs across core, smoke,
## dust and plume), so the blast never grows the pool on its hit or late frames.
const PUFF_PREWARM := 160
static var _puff_free: Array[GPUParticles3D] = []
static var _puff_total := 0
static var _puff_gen := 0
static var _scale_curve_tex: CurveTexture
static var _puff_holder: Node3D
## Piece 17: shared meshes and warm material templates. The fireball and the
## shockwave duplicate these instead of building meshes and materials on the
## hit frame, the same way the smoke layers reuse pooled emitters and ramps.
static var _unit_sphere: SphereMesh
static var _unit_quad: QuadMesh
## Piece 23: layered smoke mesh cache keyed by puff size (3 quads per puff).
static var _smoke_stack_meshes := {}
static var _fire_mix_tpl: StandardMaterial3D
static var _shock_sheet_tpl: ShaderMaterial
static var _shock_rim_tpl: StandardMaterial3D
static var _flash_tpl: StandardMaterial3D
static var _gas_tpl: ShaderMaterial
static var _halo_tpl: ShaderMaterial


# --- quality helpers ---------------------------------------------------------

static func _q() -> int:
	return clampi(quality, 0, 3)


static func count_mul() -> float:
	return float(COUNT_MUL[_q()])


static func size_mul() -> float:
	return float(SIZE_MUL[_q()])


static func life_mul() -> float:
	return float(LIFE_MUL[_q()])


static func light_mul() -> float:
	return float(LIGHT_MUL[_q()])


static func scaled_amount(amount: int, minimum := 1, maximum := 700) -> int:
	return clampi(maxi(minimum, int(round(float(amount) * count_mul()))), minimum, maximum)


static func free_later(tree: SceneTree, node: Node, delay: float) -> void:
	if tree == null or node == null:
		return
	var id := node.get_instance_id()
	var pooled := node.has_meta("puff_pooled")
	var pooled_burst := node.has_meta("fx_burst_pooled")
	var gen := -1
	if pooled:
		gen = int(node.get_meta("puff_gen", -1))
	elif pooled_burst:
		gen = int(node.get_meta("fx_burst_gen", -1))
	tree.create_timer(clampf(delay, 0.05, 9.7)).timeout.connect(func() -> void:
		var n = instance_from_id(id)
		if n == null:
			return
		if pooled:
			if bool(n.get_meta("puff_active", false)) and int(n.get_meta("puff_gen", -1)) == gen:
				release_puff(n)
		elif pooled_burst:
			if bool(n.get_meta("fx_burst_active", false)) and int(n.get_meta("fx_burst_gen", -1)) == gen:
				FXUtil.release_burst(n)
		else:
			reclaim_puffs_under(n)
			FXUtil.reclaim_bursts_under(n)
			n.queue_free()
	)


## Returns a pooled puff emitter to the free list. It is taken out of the
## scene tree but keeps its process material for the next puff.
static func _ensure_puff_holder(tree: SceneTree) -> Node3D:
	if _puff_holder != null and is_instance_valid(_puff_holder):
		return _puff_holder
	if tree == null or tree.root == null:
		return null
	_puff_holder = Node3D.new()
	_puff_holder.name = "PuffPool"
	tree.root.add_child.call_deferred(_puff_holder)
	return _puff_holder


static func release_puff(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	if not node.has_meta("puff_pooled"):
		return
	if not bool(node.get_meta("puff_active", false)):
		return
	node.set_meta("puff_active", false)
	var particles := node as GPUParticles3D
	if particles != null:
		particles.emitting = false
	var tree := node.get_tree()
	var parent := node.get_parent()
	if parent != null:
		parent.remove_child(node)
	node.remove_from_group("transient_fx")
	node.visible = false
	var holder := _ensure_puff_holder(tree)
	if holder != null:
		holder.add_child(node)
		if not _puff_free.has(particles):
			_puff_free.append(particles)
	else:
		node.queue_free()


## Takes every pooled puff below a transient node back into the pool before
## RESET MAP frees that node.
static func reclaim_puffs_under(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	if bool(node.get_meta("puff_pooled", false)):
		release_puff(node)
		return
	for child in node.get_children():
		reclaim_puffs_under(child)


static func _shared_sphere() -> SphereMesh:
	if _unit_sphere != null:
		return _unit_sphere
	_unit_sphere = SphereMesh.new()
	_unit_sphere.radius = 1.0
	_unit_sphere.height = 2.0
	_unit_sphere.radial_segments = 18
	_unit_sphere.rings = 10
	return _unit_sphere


static func _shared_quad() -> QuadMesh:
	if _unit_quad != null:
		return _unit_quad
	_unit_quad = QuadMesh.new()
	_unit_quad.size = Vector2(2.0, 2.0)
	return _unit_quad


## Piece 23: one real billboard stack per smoke puff: three quads at different
## local Z depths, each rotated, offset and scaled differently. UV2.x carries
## the layer id so the shader gives each layer its own noise and fade curve.
## Layers are in mesh space before the particle billboard, so local Z is a
## real view-depth offset and X/Y are real in-plane rotation and offset.
static func _smoke_stack_mesh(size: float) -> ArrayMesh:
	var key := int(round(size * 100.0))
	var template: ArrayMesh = _smoke_stack_meshes.get(key)
	if template == null:
		template = _build_smoke_stack(size)
		if _smoke_stack_meshes.size() > 512:
			_smoke_stack_meshes.clear()
		_smoke_stack_meshes[key] = template
	# Each emitter needs its own mesh so apply_ramp can bind a different cached
	# material copy per emitter (same size does not mean same tint).
	var mesh := template.duplicate() as ArrayMesh
	var base := _smoke_material_or_create()
	for si in mesh.get_surface_count():
		mesh.surface_set_material(si, base)
	return mesh


static func _build_smoke_stack(size: float) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	# layer, depth offset (x size), in-plane scale, rotation, offset xy
	for d in SMOKE_LAYER_DEFS:
		var layer := float(d[0])
		var zoff := float(d[1]) * size
		var scl := float(d[2]) * size * 0.5
		var rot := float(d[3])
		var off: Vector2 = (d[4] as Vector2) * size
		var verts := PackedVector3Array()
		var normals := PackedVector3Array()
		var uvs := PackedVector2Array()
		var uv2s := PackedVector2Array()
		var idxs := PackedInt32Array()
		# Piece 24: farthest corner of this layer from the puff centre (metres,
		# mesh space). The smoke shader uses it for the near-camera card fade.
		var card_radius := sqrt(2.0) * scl + off.length()
		var corners := [Vector2(-1.0, -1.0), Vector2(1.0, -1.0), Vector2(1.0, 1.0), Vector2(-1.0, 1.0)]
		var cuvs := [Vector2(0.0, 1.0), Vector2(1.0, 1.0), Vector2(1.0, 0.0), Vector2(0.0, 0.0)]
		for ci in 4:
			var c: Vector2 = corners[ci] * scl
			var cr := c.rotated(rot)
			verts.append(Vector3(cr.x + off.x, cr.y + off.y, zoff))
			normals.append(Vector3(0.0, 0.0, 1.0))
			uvs.append(cuvs[ci])
			uv2s.append(Vector2(layer, card_radius))
		idxs.append_array(PackedInt32Array([0, 1, 2, 0, 2, 3]))
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_TEX_UV2] = uv2s
		arrays[Mesh.ARRAY_INDEX] = idxs
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func _fire_mix_template() -> StandardMaterial3D:
	if _fire_mix_tpl != null:
		return _fire_mix_tpl
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	mat.albedo_color = Color(1.0, 0.40, 0.06, 0.95)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_receive_shadows = true
	mat.albedo_texture = _noise_texture()
	_fire_mix_tpl = mat
	return _fire_mix_tpl


static func _gas_template() -> ShaderMaterial:
	if _gas_tpl != null:
		return _gas_tpl
	var mat := ShaderMaterial.new()
	mat.shader = GAS_SHADER
	mat.set_shader_parameter("noise_tex", _noise_texture())
	mat.set_shader_parameter("gas_color", Color(1.0, 0.42, 0.10))
	mat.set_shader_parameter("gas_alpha", 0.72)
	mat.set_shader_parameter("seed", 0.0)
	mat.set_shader_parameter("softness", 0.55)
	mat.set_shader_parameter("heat", 1.0)
	_gas_tpl = mat
	return _gas_tpl


static func _halo_template() -> ShaderMaterial:
	if _halo_tpl != null:
		return _halo_tpl
	var mat := ShaderMaterial.new()
	mat.shader = HALO_SHADER
	mat.set_shader_parameter("noise_tex", _noise_texture())
	mat.set_shader_parameter("halo_color", Color(0.58, 0.55, 0.50))
	mat.set_shader_parameter("alpha", 0.0)
	mat.set_shader_parameter("seed", 0.0)
	mat.set_shader_parameter("ring_radius", 0.76)
	mat.set_shader_parameter("ring_width", 0.17)
	mat.render_priority = 3
	_halo_tpl = mat
	return _halo_tpl


static func _shock_sheet_template() -> ShaderMaterial:
	if _shock_sheet_tpl != null:
		return _shock_sheet_tpl
	var mat := ShaderMaterial.new()
	mat.shader = SHOCK_SHADER
	mat.set_shader_parameter("billboard", true)
	mat.set_shader_parameter("strength", 0.050)
	mat.set_shader_parameter("alpha", 0.95)
	mat.set_shader_parameter("glow", 0.26)
	mat.set_shader_parameter("tint", Color(1.0, 0.5, 0.13))
	mat.set_shader_parameter("ring_width", 0.18)
	_shock_sheet_tpl = mat
	return _shock_sheet_tpl


static func _shock_rim_template() -> StandardMaterial3D:
	if _shock_rim_tpl != null:
		return _shock_rim_tpl
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.billboard_keep_scale = true
	mat.albedo_texture = _ring_texture()
	mat.albedo_color = Color(1.0, 0.6, 0.3, 0.16)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.6, 0.3)
	mat.emission_energy_multiplier = 1.45
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_receive_shadows = true
	_shock_rim_tpl = mat
	return _shock_rim_tpl


static func _flash_template() -> StandardMaterial3D:
	if _flash_tpl != null:
		return _flash_tpl
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.billboard_keep_scale = true
	mat.albedo_texture = _soft_dot()
	mat.albedo_color = Color(1.0, 0.62, 0.24, 0.36)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.52, 0.18)
	mat.emission_energy_multiplier = 1.15
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_receive_shadows = true
	_flash_tpl = mat
	return _flash_tpl


## Piece 11: every shared material the effects use, for the load-time warm
## draw in ShaderWarmup. Building them is not enough on a real GPU: a shader
## is compiled the first time a frame draws it.
static func warm_materials() -> Array[Material]:
	var out: Array[Material] = []
	out.append(_smoke_material_or_create())
	out.append(_fire_material_or_create())
	out.append(_fire_mix_template())
	out.append(_shock_sheet_template())
	out.append(_shock_rim_template())
	out.append(_flash_template())
	out.append(_gas_template())
	out.append(_halo_template())
	return out


## Builds the shared materials and a starter pool of emitters at scene load,
## so the first blast does not pay for them.
static func warm_up(tree: SceneTree = null, count := PUFF_PREWARM) -> void:
	_noise_texture()
	_smoke_material_or_create()
	_fire_material_or_create()
	_scale_curve_texture()
	_shared_sphere()
	_shared_quad()
	_fire_mix_template()
	_shock_sheet_template()
	_shock_rim_template()
	_flash_template()
	_gas_template()
	_halo_template()
	var holder := _ensure_puff_holder(tree)
	while _puff_total < count:
		var node := _new_puff()
		if holder != null:
			holder.add_child(node)
		_puff_free.append(node)


static func _scale_curve_texture() -> CurveTexture:
	if _scale_curve_tex != null:
		return _scale_curve_tex
	var scale_curve := Curve.new()
	scale_curve.add_point(Vector2(0.0, 0.35))
	scale_curve.add_point(Vector2(0.22, 1.0))
	scale_curve.add_point(Vector2(0.60, 1.55))
	scale_curve.add_point(Vector2(0.86, 1.15))
	scale_curve.add_point(Vector2(1.0, 0.0))
	_scale_curve_tex = CurveTexture.new()
	_scale_curve_tex.curve = scale_curve
	return _scale_curve_tex

## Piece 14: smoke and fire plumes climb and thin. Puffs swell to a fat middle
## then shrink to wisps at the end of their life, on every preset.
static func _smoke_rise_curve() -> CurveTexture:
	var c := Curve.new()
	c.add_point(Vector2(0.0, 0.55))
	c.add_point(Vector2(0.32, 1.30))
	c.add_point(Vector2(1.0, 0.30))
	var t := CurveTexture.new()
	t.curve = c
	return t



static func _reset_puff_process(process: ParticleProcessMaterial) -> void:
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = 0.4
	process.emission_ring_axis = Vector3(0.0, 0.0, 1.0)
	process.emission_ring_radius = 1.0
	process.emission_ring_inner_radius = 0.0
	process.emission_ring_height = 1.0
	process.direction = Vector3(0.0, 1.0, 0.0)
	process.spread = 90.0
	process.initial_velocity_min = 0.0
	process.initial_velocity_max = 0.0
	process.gravity = Vector3.ZERO
	process.damping_min = 1.0
	process.damping_max = 2.4
	process.scale_min = 0.7
	process.scale_max = 1.4
	process.particle_flag_rotate_y = true
	process.angle_min = 0.0
	process.angle_max = 360.0
	process.angular_velocity_min = 0.0
	process.angular_velocity_max = 0.0
	process.orbit_velocity_min = 0.0
	process.orbit_velocity_max = 0.0
	process.radial_accel_min = 0.0
	process.radial_accel_max = 0.0
	process.turbulence_enabled = false
	process.turbulence_noise_strength = 1.0
	process.turbulence_noise_scale = 9.0
	process.turbulence_noise_speed = Vector3.ZERO
	process.color_ramp = null
	process.scale_curve = _scale_curve_texture()


static func _new_puff() -> GPUParticles3D:
	var process := ParticleProcessMaterial.new()
	_reset_puff_process(process)
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	quad.material = _smoke_material_or_create()
	var particles := GPUParticles3D.new()
	particles.process_material = process
	particles.draw_pass_1 = quad
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	particles.set_meta("puff_pooled", true)
	particles.set_meta("puff_active", false)
	_puff_total += 1
	return particles


# --- surface and material helpers --------------------------------------------

static func material_tint(mat: int) -> Color:
	match mat:
		VoxelMaterials.CONCRETE:
			return Color(0.74, 0.72, 0.68) # pale grey dust
		VoxelMaterials.BRICK:
			return Color(0.64, 0.38, 0.31) # reddish dust
		VoxelMaterials.WOOD:
			return Color(0.48, 0.34, 0.23) # brown dust
		VoxelMaterials.ASPHALT:
			return Color(0.26, 0.25, 0.24) # dark road dust
		VoxelMaterials.METAL:
			return Color(0.50, 0.53, 0.57) # cool grey with sparks
		VoxelMaterials.GLASS:
			return Color(0.58, 0.63, 0.67)
	return Color(0.55, 0.52, 0.48)


## Finds the ground plane under a blast with one cheap downward ray. The road
## and pavement top is y = 1.0; the fallback keeps effects out of the floor
## even when the ray hits nothing (headless or an open edge).
static func ground_height(parent: Node, pos: Vector3) -> float:
	var p3 := parent as Node3D
	if p3 != null and p3.is_inside_tree():
		var space := p3.get_world_3d().direct_space_state
		if space != null:
			# Layer 1 holds the voxel world and the props. Skip a car, barrel or
			# crate the blast happens to sit over: dust must sit on the road or
			# the floor under it, not on the roof of a prop.
			var exclude: Array[RID] = []
			for _attempt in 4:
				var query := PhysicsRayQueryParameters3D.create(
					pos + Vector3.UP * 0.45, pos - Vector3.UP * 18.0, 1
				)
				query.collide_with_bodies = true
				query.collide_with_areas = false
				query.exclude = exclude
				var hit := space.intersect_ray(query)
				if hit.is_empty():
					break
				var collider = hit.get("collider")
				if collider is VoxelWorld:
					var hy := float((hit["position"] as Vector3).y)
					if is_finite(hy):
						return hy
					break
				if collider is CollisionObject3D:
					exclude.append((collider as CollisionObject3D).get_rid())
				else:
					break
	if pos.y <= GROUND_TOP + 0.2:
		return GROUND_TOP
	return minf(pos.y - 0.5, GROUND_TOP) if pos.y < GROUND_TOP + 3.0 else GROUND_TOP


static func _surface_from(normal: Vector3, in_air: bool) -> String:
	if in_air:
		return "air"
	var n := normal.normalized() if normal.is_finite() and normal.length_squared() > 0.0001 else Vector3.UP
	if n.y > 0.60:
		return "ground"
	if n.y < -0.60:
		return "ceiling"
	return "wall"


static func _infer_material(world: Node, pos: Vector3, normal: Vector3, ground_y: float) -> int:
	if world == null or not is_instance_valid(world):
		return VoxelMaterials.CONCRETE
	var dirs: Array[Vector3] = [
		Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK,
		Vector3.UP * 0.8, Vector3.DOWN * 0.8, normal.normalized() * 0.9, -normal.normalized() * 0.9,
	]
	for d in dirs:
		if d.length_squared() < 0.0001:
			continue
		var m := int(world.call("cell_material_at", pos + d.normalized() * 0.9))
		if m > 0:
			return m
	for r in [0.0, 1.1, 2.2]:
		var p := Vector3(pos.x + float(r), ground_y - 0.4, pos.z)
		var m := int(world.call("cell_material_at", p))
		if m > 0:
			return m
		p = Vector3(pos.x, ground_y - 0.4, pos.z + float(r))
		m = int(world.call("cell_material_at", p))
		if m > 0:
			return m
	return VoxelMaterials.CONCRETE


## Where the ground ring and ground glow sit. For a wall hit they sit on the
## road just outside the wall foot; otherwise under the surface anchor.
static func _ground_center(data: Dictionary) -> Vector3:
	var anchor: Vector3 = data["anchor"]
	var gy := float(data["ground_y"])
	if String(data["surface"]) == "wall":
		var n: Vector3 = data["normal"]
		return Vector3(anchor.x + n.x * 0.55, gy, anchor.z + n.z * 0.55)
	return Vector3(anchor.x, gy, anchor.z)


## Camera facing quad plane whose local +Z points along normal.
static func _plane_basis(normal: Vector3) -> Basis:
	var z := normal.normalized() if normal.is_finite() and normal.length_squared() > 0.0001 else Vector3.UP
	if z.y > 0.95:
		return Basis(Vector3.RIGHT, -PI / 2.0)
	if z.y < -0.95:
		return Basis(Vector3.RIGHT, PI / 2.0)
	var x := Vector3.UP.cross(z)
	if x.length_squared() < 0.001:
		x = Vector3.RIGHT
	x = x.normalized()
	var y := z.cross(x).normalized()
	return Basis(x, y, z)


# --- main blast entry --------------------------------------------------------

## Builds one blast at pos. normal is the surface normal of the hit (UP for a
## ground blast). material is a VoxelMaterials id, or -1 to infer it around the
## blast. in_air is true for a fuse burst or air burst: the shockwave then faces
## the camera and is not laid on the ground. anchor is the surface hit point
## when the blast centre sits behind a face (a rocket pierces first). Fire and
## smoke start at the face (FireRoot) so the player sees them, while the blast
## light stays at the centre (pos). Shockwave, dust ring, ground glow and wall
## dust are also placed from anchor so they cannot sit buried in the wall.
static func spawn(parent: Node, pos: Vector3, profile := "rocket", normal := Vector3.UP, material := -1, in_air := false, anchor := Vector3.INF, lite := false) -> void:
	FrameProfiler.enter("vfx_spawn")
	if parent == null or not parent.is_inside_tree():
		FrameProfiler.leave()
		return
	var n := normal.normalized() if normal.is_finite() and normal.length_squared() > 0.0001 else Vector3.UP
	var anchor_pos := pos
	if anchor.is_finite():
		anchor_pos = anchor
	# Piece 14: a ray along a voxel grid line can hit a thin side face, so the
	# hit normal points sideways instead of out of the wall. The face point and
	# the pierced centre still show the real outward direction; use it so the
	# shock sheet and rings lie on the wall face, not edge-on.
	if anchor.is_finite() and not in_air and anchor_pos.distance_to(pos) > 0.05:
		var face_dir := anchor_pos - pos
		if face_dir.length_squared() > 0.0001:
			face_dir = face_dir.normalized()
			if absf(face_dir.y) < 0.7 and n.dot(face_dir) < 0.5:
				n = face_dir
	var surface := _surface_from(n, in_air)
	var ground_y := ground_height(parent, anchor_pos)
	var tree := parent.get_tree()
	var world := tree.get_first_node_in_group("voxel_world") if tree != null else null
	var mat := material
	if mat <= 0:
		mat = _infer_material(world, anchor_pos, n, ground_y)
	var tint := material_tint(mat)
	var base: Dictionary = PROFILES.get(profile, PROFILES["rocket"])
	var data: Dictionary = base.duplicate()
	# Piece 13: smoke carries the dark profile body, warmed a little by the
	# surface. Pure material dust read as a flat pale sheet on the bricks.
	data["smoke_tint"] = (base["smoke_tint"] as Color).darkened(0.30).lerp(tint, 0.15)
	data["dust_tint"] = tint.lerp(base["smoke_tint"], 0.35)
	data["surface"] = surface
	data["normal"] = n
	data["ground_y"] = ground_y
	data["material"] = mat
	data["pos"] = pos
	data["anchor"] = anchor_pos
	data["profile"] = profile

	# Piece 11: keep the collision/debris handshake to heavy blasts only.
	if profile == "c4" or profile == "tanker":
		FrameProfiler.begin_pacing(0.75)
	elif profile == "nuke":
		FrameProfiler.begin_pacing(2.0)
	last_fill = 0.0
	last_quads = 0
	_fill_on = true
	last_surface = surface
	last_material = mat
	last_ground_y = ground_y
	last_anchor = anchor_pos

	# Damage look (piece 7): the blast scorches the real surface around the
	# hit face and a blast on the road leaves wet asphalt. Both jobs sit on the
	# world cells and stay after the smoke is gone. Sonic and hammer hits leave
	# no soot. The world spreads the grid walk over a few frames.
	if world != null and profile != "sonic" and profile != "hammer":
		var look_reach := clampf((1.2 + float(data["scale"]) * 1.4 + float(data["core"]) * 0.35) * 1.18, 2.2, 9.8)
		var look_strength := clampf((0.55 + float(data["core"]) * 0.12) * 1.28, 0.78, 1.0)
		if world.has_method("scorch_blast"):
			world.call("scorch_blast", anchor_pos, look_reach, look_strength)
		if (surface == "ground" or (surface == "wall" and anchor_pos.y < 2.2)) and world.has_method("wet_road"):
			world.call("wet_road", anchor_pos, look_reach * 0.85, 0.72)
		# Loose rubble near the blast picks up the same soot on its pieces.
		var debris := tree.get_first_node_in_group("debris_manager") if tree != null else null
		if debris != null and debris.has_method("scorch_area"):
			debris.call("scorch_area", anchor_pos, look_reach, look_strength)

	var root := Node3D.new()
	root.name = "BlastFX"
	root.add_to_group("transient_fx")
	parent.add_child(root)
	root.global_position = pos
	# Fire visuals live on their own anchor at the hit face so a pierced wall
	# blast shows its fireball on the wall, not 1.15 m inside the cavity. The
	# light stays on root at the true blast centre.
	var fire_root := Node3D.new()
	fire_root.name = "FireRoot"
	root.add_child(fire_root)
	fire_root.global_position = anchor_pos
	# Piece 13: hold the fire a little in front of the face so depth fade does
	# not eat half the fireball on a wall hit. The FireRoot stays on the hit
	# face (tests read it); only the visual child moves toward the normal.
	var fire_vis := Node3D.new()
	fire_vis.name = "FireVisual"
	fire_root.add_child(fire_vis)
	fire_vis.global_position = anchor_pos + n * 0.25

	# First frame: flash, heart, fire blobs, light and shockwave only. The
	# ground and wall layers arrive one beat later so the first frame stays
	# light even for a nuke.
	FrameProfiler.enter("bf_fireball")
	_fireball(fire_vis, data, profile, lite)
	FrameProfiler.leave()
	FrameProfiler.enter("bf_light")
	_blast_light(root, data)
	FrameProfiler.leave()
	FrameProfiler.enter("bf_shock")
	_shockwave(root, data)
	FrameProfiler.leave()
	# Lite blast (slow host): keep the flash, heart, fire blobs, light and
	# shockwave; the late dust ring, smoke, plume and sparks are dropped.
	if tree != null and not lite:
		var root_id := root.get_instance_id()
		tree.create_timer(0.035).timeout.connect(func() -> void:
			var node = instance_from_id(root_id)
			if node is Node3D:
				_late_layers(node as Node3D, data, profile)
	)
	FrameProfiler.enter("bf_screen")
	_screen_and_shake(parent, pos, data, profile)
	FrameProfiler.leave()

	stats["core"] += 1
	stats["smoke"] += 1
	if float(data["ring"]) > 0.0:
		stats["ring"] += 1
	stats["sparks"] += 1
	stats["dust"] += 1
	if tree != null:
		free_later(tree, fire_root, CLEANUP_AFTER)
		free_later(tree, root, CLEANUP_AFTER)
	FrameProfiler.leave()


static func _late_layers(root: Node3D, data: Dictionary, profile: String) -> void:
	if not is_instance_valid(root):
		return
	FrameProfiler.enter("vfx_spawn")
	FrameProfiler.enter("bf_late_dust")
	if float(data["ring"]) > 0.0:
		_dust_ring(root, data)
	_ground_glow(root, data, 0.24, 1.4)
	if String(data["surface"]) == "wall":
		_wall_dust(root, data)
	FrameProfiler.leave()
	FrameProfiler.enter("bf_late_smoke")
	_smoke(root, data, profile)
	if float(data["scale"]) >= 1.4:
		_plume(root, data, profile)
	FrameProfiler.leave()
	FrameProfiler.enter("bf_late_sparks")
	_sparks(root, data, profile)
	FrameProfiler.leave()
	FrameProfiler.leave()


## A big, slow cloud for a falling building. It grows, rises and thins out.
static func spawn_dust_cloud(parent: Node, pos: Vector3, size: float) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	FrameProfiler.enter("dust_vfx")
	var grow := clampf(size, 0.6, 3.0)
	_fill_on = false
	var cloud := make_puffs(int(56.0 + 28.0 * grow), 7.6, 5.8 * grow, false)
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
	p.initial_velocity_min = 1.3
	p.initial_velocity_max = 4.0
	p.gravity = Vector3(WIND.x * 0.55, 0.65, WIND.z * 0.55)
	p.damping_min = 0.7
	p.damping_max = 1.8
	p.scale_min = 1.0
	p.scale_max = 2.5
	# Piece 15: collapse dust is charcoal grey, not cream. On a rocket hit a
	# fresh local collapse used to drop a pale cloud over the dark blast smoke.
	var collapse_tint := _mat_tint_or_default(VoxelMaterials.CONCRETE, 0.52, 0.48, 0.44)
	apply_ramp(cloud, _smoke_ramp(_charcoal(collapse_tint, 0.90), 0.52, 0.9, 1.15))
	cloud.add_to_group("transient_fx")
	parent.add_child(cloud)
	cloud.global_position = pos
	cloud.emitting = true
	if parent.get_tree() != null:
		free_later(parent.get_tree(), cloud, cloud.lifetime + 0.4)
	stats["dust"] += 1
	FrameProfiler.leave()


## Warm glow and light left on hot cells after a blast.
static func spawn_hotspot(parent: Node, pos: Vector3, radius: float, duration: float) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	FrameProfiler.enter("vfx_spawn")
	var root := Node3D.new()
	root.name = "Hotspot"
	root.add_to_group("transient_fx")
	parent.add_child(root)
	root.global_position = pos

	var mesh := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = radius * size_mul()
	sphere.height = radius * 2.0 * size_mul()
	sphere.radial_segments = 12
	sphere.rings = 6
	mesh.mesh = sphere
	var mat := _hot_material_or_create().duplicate() as StandardMaterial3D
	mesh.material_override = mat
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mesh)

	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.45, 0.12)
	light.light_energy = 3.0 * light_mul()
	light.omni_range = radius * 4.0 * size_mul()
	light.shadow_enabled = false
	root.add_child(light)

	var life := maxf(0.2, duration * life_mul())
	var tween := mesh.create_tween()
	tween.set_parallel(true)
	tween.tween_property(mesh, "scale", Vector3.ONE * 0.2, life)
	tween.tween_property(mat, "albedo_color:a", 0.0, life)
	tween.tween_property(light, "light_energy", 0.0, life)
	if root.get_tree() != null:
		free_later(root.get_tree(), root, life + 0.25)
	FrameProfiler.leave()


## The dust a landing piece throws up, sized by how hard it hit. Light pieces
## only scuff the ground: the strength comes from the speed and the mass.
static func spawn_landing_dust(parent: Node, pos: Vector3, speed: float, mass: float) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	FrameProfiler.enter("dust_vfx")
	var weight := clampf(mass / 60.0, 0.25, 2.0)
	var strength := clampf(speed / 10.0, 0.3, 1.6) * weight
	_fill_on = false
	var puff := make_puffs(clampi(int(2.0 + 3.0 * strength), 2, 8), 1.2, 0.45 + 0.45 * strength, false)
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
	apply_ramp(puff, _smoke_ramp(_mat_tint_or_default(VoxelMaterials.CONCRETE, 0.52, 0.48, 0.44).darkened(0.34), 0.08 + 0.03 * strength, 0.9))
	parent.add_child(puff)
	puff.global_position = pos
	puff.emitting = true
	if parent.get_tree() != null:
		free_later(parent.get_tree(), puff, puff.lifetime + 0.35)
	stats["dust"] += 1
	FrameProfiler.leave()


## Fine grit that hangs in the air after a collapse and sinks over a second or
## two. Wide, slow and faint, so a fall leaves a haze instead of a clean street.
static func spawn_settle_dust(parent: Node, pos: Vector3, size: float) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	FrameProfiler.enter("dust_vfx")
	var grow := clampf(size, 0.5, 3.0)
	_fill_on = false
	var haze := make_puffs(int(8.0 + 8.0 * grow), 3.2, 2.2 + 1.2 * grow, false)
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
	p.gravity = Vector3(WIND.x * 0.45, -0.16, WIND.z * 0.45)
	p.damping_min = 0.55
	p.damping_max = 1.45
	p.scale_min = 0.8
	p.scale_max = 1.8
	apply_ramp(haze, _smoke_ramp(_mat_tint_or_default(VoxelMaterials.CONCRETE, 0.56, 0.52, 0.48), 0.30, 0.92))
	parent.add_child(haze)
	haze.global_position = pos + Vector3(0.0, 0.35 + 0.25 * grow, 0.0)
	haze.emitting = true
	if parent.get_tree() != null:
		free_later(parent.get_tree(), haze, haze.lifetime + 0.4)
	stats["dust"] += 1
	FrameProfiler.leave()


## A small puff, used for a muzzle, smoke trail and a barrel that tips over.
static func spawn_smoke(parent: Node, pos: Vector3, strength: float) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	FrameProfiler.enter("dust_vfx")
	_fill_on = false
	var puff := make_puffs(int(4.0 * strength + 2.0), 1.35, 0.55 + strength * 0.35, false)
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
	# Piece 15: smaller, darker muzzle smoke. A fired rocket used to drop a
	# near-white (0.90) cloud between the camera and the target that hid the
	# charcoal blast heart at 0.5-1.0 s.
	var muzzle_tint := _mat_tint_or_default(VoxelMaterials.CONCRETE, 0.58, 0.54, 0.48)
	muzzle_tint = muzzle_tint.lerp(_charcoal(muzzle_tint, 0.85), 0.75)
	apply_ramp(puff, _smoke_ramp(muzzle_tint, 0.36, 0.8))
	parent.add_child(puff)
	puff.global_position = pos
	puff.emitting = true
	if parent.get_tree() != null:
		free_later(parent.get_tree(), puff, puff.lifetime + 0.35)
	stats["dust"] += 1
	FrameProfiler.leave()


## Removes every short-lived effect from the map (used by RESET MAP).
static func clear_all(tree: SceneTree) -> void:
	FXUtil.clear_transient(tree)


# --- fireball ----------------------------------------------------------------

## White-hot heart, a hard flash and a churning ball of uneven fire pieces.
## Each blob cools white to yellow to orange to dark red inside its life.
## Cluster and nuke add a second, smaller ball.
static func _fireball(root: Node3D, data: Dictionary, profile: String, lite := false) -> void:
	var scale := float(data["scale"])
	var core := float(data["core"])
	var hot: Color = data["hot"]
	var deep: Color = data["deep"]
	var sm := size_mul()
	var lm := life_mul()
	var tree := root.get_tree()

	# One bright card for a few frames: the flash the eye reads before the
	# fireball has grown.
	_flash_card(root, (0.60 + scale * 0.32) * sm)

	# Piece 15: a real bright orange fireball core that swells at once, with
	# the ring behind it. Deep orange, never white, so ULTRA 0.2 s stays hot
	# orange instead of cream.
	# Piece 15: additive layers stack, so a hot red-orange sphere with low
	# energy stays bright orange instead of clipping to cream/white.
	# Piece 15: the core uses alpha mix, not additive, so stacked fire cannot
	# clip it to cream/white. It is a solid bright orange ball that swells.
	# Piece 16: a mottled fire surface and a rotating body break the flat
	# orange disc into a ball of fire. The noise texture gives light and dark
	# lobes on the ball itself, not just at its silhouette.
	var hr := 0.56 * core * sm
	var heart := _sphere(root, hr, Color(1.0, 0.40, 0.06), 0.0, 0.95)
	heart.name = "FireCoreShell"
	heart.scale = Vector3.ONE * (hr * 0.56)
	# Piece 17: the outer fire body is also gas, so the hot solid core shows
	# through broken orange wisps instead of a clean round fireball.
	var heart_mat := _gas_template().duplicate() as ShaderMaterial
	heart_mat.set_shader_parameter("gas_color", Color(1.0, 0.46, 0.08))
	heart_mat.set_shader_parameter("gas_alpha", 0.95)
	heart_mat.set_shader_parameter("seed", 0.4)
	heart.material_override = heart_mat
	var heart_life := 0.54 * lm
	var grow_heart := heart.create_tween()
	grow_heart.tween_property(heart, "scale", Vector3.ONE * (hr * 1.08), 0.11 * lm) \
		.set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	grow_heart.parallel().tween_property(heart, "rotation", Vector3(0.8, 1.6, 0.35), heart_life) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	# Piece 16: an offset hot core and two uneven lobes give front-to-back
	# depth. The lobes sit outside the heart radius so they bulge the outline,
	# and the near hot core is pushed toward the camera (-Z) with a side offset.
	# A bright inner ball sits toward the camera (-Z in the scene), in front of
	# the darker red body, so the fireball has a hot near side and depth.
	var hot_r := hr * 0.50
	var hot_core := _sphere(root, hot_r, Color(1.0, 0.64, 0.20), 0.0, 0.94)
	hot_core.name = "FireCoreHot"
	hot_core.position = Vector3(0.20, -0.18, -0.62) * hr
	hot_core.scale = Vector3.ONE * (hot_r * 0.45)
	var hc_mat := hot_core.material_override as StandardMaterial3D
	hc_mat.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	hc_mat.emission_enabled = false
	hc_mat.albedo_color = Color(1.0, 0.64, 0.20, 0.94)
	hc_mat.albedo_texture = _noise_texture()
	hc_mat.uv1_scale = Vector3(1.4, 1.0, 1.4)
	var hc_grow := hot_core.create_tween()
	hc_grow.tween_property(hot_core, "scale", Vector3.ONE * hot_r, 0.10 * lm) \
		.set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	hc_grow.parallel().tween_property(hot_core, "rotation", Vector3(-0.5, 1.2, 0.2), heart_life) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	hc_grow.parallel().tween_property(hc_mat, "albedo_color", Color(1.0, 0.40, 0.07, 0.78), 0.12 * lm).set_delay(0.07 * lm)
	hc_grow.parallel().tween_property(hc_mat, "albedo_color", Color(0.55, 0.10, 0.015, 0.0), 0.24 * lm).set_delay(0.19 * lm)
	if tree != null:
		free_later(tree, hot_core, heart_life + 0.15)
	# Piece 17: the lobes are wispy gas shells, not solid balls. Stretched
	# ellipsoids with a broken noise shell give soft uneven edges, stringy
	# tongues and open holes around the bright hot core.
	var lobe_i := 0
	for def in [
		[Vector3(0.86, 0.60, -0.28), 0.62, Color(1.0, 0.58, 0.16), Vector3(1.55, 0.78, 0.92)],
		[Vector3(-0.92, -0.42, -0.22), 0.64, Color(1.0, 0.34, 0.065), Vector3(0.88, 1.48, 0.88)],
		[Vector3(0.20, 1.00, -0.18), 0.50, Color(1.0, 0.44, 0.10), Vector3(0.70, 1.62, 0.80)],
	]:
		var off: Vector3 = def[0]
		var lr := hr * float(def[1])
		var lc: Color = def[2]
		var elong: Vector3 = def[3]
		var lobe := _sphere(root, lr, lc, 0.0, 0.88)
		lobe.name = "FireGas%d" % lobe_i
		lobe.position = off * hr
		var base_scale := elong * lr
		lobe.scale = base_scale * 0.42
		var lobe_mat := _gas_template().duplicate() as ShaderMaterial
		lobe_mat.set_shader_parameter("gas_color", lc)
		lobe_mat.set_shader_parameter("gas_alpha", 0.80 - 0.05 * float(lobe_i))
		lobe_mat.set_shader_parameter("seed", 1.7 + 2.3 * float(lobe_i))
		lobe.material_override = lobe_mat
		var lg := lobe.create_tween()
		lg.tween_property(lobe, "scale", base_scale * (0.98 + 0.05 * float(lobe_i % 2)), (0.09 + 0.015 * float(lobe_i)) * lm) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		lg.parallel().tween_property(lobe, "rotation", Vector3(0.4 * float(lobe_i + 1), 0.9, -0.3 * float(lobe_i)), heart_life) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		var lc_d := (0.06 + 0.02 * float(lobe_i)) * lm
		lg.parallel().tween_property(lobe_mat, "shader_parameter/gas_alpha", 0.42, 0.16 * lm).set_delay(lc_d)
		lg.parallel().tween_property(lobe_mat, "shader_parameter/gas_color", Color(lc.r * 0.58, lc.g * 0.45, lc.b * 0.45), 0.16 * lm).set_delay(lc_d)
		lg.parallel().tween_property(lobe_mat, "shader_parameter/gas_alpha", 0.0, 0.26 * lm).set_delay(lc_d + 0.16 * lm)
		if tree != null:
			free_later(tree, lobe, heart_life + 0.18)
		lobe_i += 1
	grow_heart.parallel().tween_property(heart_mat, "shader_parameter/gas_alpha", 0.76, 0.09 * lm).set_delay(0.05)
	grow_heart.parallel().tween_property(heart_mat, "shader_parameter/gas_color", Color(1.0, 0.32, 0.04), 0.09 * lm).set_delay(0.05)
	grow_heart.parallel().tween_property(heart_mat, "shader_parameter/gas_alpha", 0.52, 0.16 * lm).set_delay(0.05 + 0.09 * lm)
	grow_heart.parallel().tween_property(heart_mat, "shader_parameter/gas_color", Color(1.0, 0.22, 0.025), 0.16 * lm).set_delay(0.05 + 0.09 * lm)
	grow_heart.parallel().tween_property(heart_mat, "shader_parameter/gas_alpha", 0.0, 0.21 * lm).set_delay(0.05 + 0.25 * lm)
	grow_heart.parallel().tween_property(heart_mat, "shader_parameter/gas_color", Color(0.55, 0.08, 0.01), 0.21 * lm).set_delay(0.05 + 0.25 * lm)
	if tree != null:
		free_later(tree, heart, heart_life + 0.15)

	# Rotating, uneven fire blobs. The shader turns each piece's erosion and
	# lobes, and the turbulence makes the whole ball churn.
	var count := int(14.0 + 9.0 * scale)
	var puff := clampf(0.55 + 0.42 * scale, 0.72, 2.0)
	var fire := make_puffs(count, 0.94, puff, true)
	fire.name = "FirePieces"
	var fp := fire.process_material as ParticleProcessMaterial
	fp.emission_sphere_radius = 0.42 * core * sm
	fp.direction = Vector3(0.0, 0.8, 0.0)
	fp.spread = 180.0
	fp.initial_velocity_min = 1.8 + 1.2 * scale
	fp.initial_velocity_max = 3.6 + 2.6 * scale
	fp.gravity = Vector3(WIND.x * 0.35, 2.0 + 0.7 * scale, WIND.z * 0.35)
	fp.damping_min = 1.2
	fp.damping_max = 2.6
	fp.scale_min = 0.60
	fp.scale_max = 1.40
	fp.angle_min = -180.0
	fp.angle_max = 180.0
	fp.angular_velocity_min = -90.0
	fp.angular_velocity_max = 90.0
	fp.turbulence_enabled = true
	fp.turbulence_noise_strength = 2.4
	fp.turbulence_noise_scale = 2.8
	fp.turbulence_noise_speed = Vector3.ONE * 1.0
	apply_ramp(fire, _fire_ramp(hot, deep))
	root.add_child(fire)
	fire.emitting = true
	if tree != null:
		free_later(tree, fire, fire.lifetime + 0.35)

	var tongues := make_puffs(maxi(5, count / 3), 0.62, puff * 0.52, true)
	tongues.name = "FireTongues"
	var tp := tongues.process_material as ParticleProcessMaterial
	tp.emission_sphere_radius = 0.30 * core * sm
	tp.direction = Vector3.UP
	tp.spread = 150.0
	tp.initial_velocity_min = 3.2 + 2.0 * scale
	tp.initial_velocity_max = 7.5 + 4.0 * scale
	tp.gravity = Vector3(WIND.x * 0.4, 4.2, WIND.z * 0.4)
	tp.damping_min = 2.0
	tp.damping_max = 4.5
	tp.scale_min = 0.35
	tp.scale_max = 0.9
	tp.turbulence_enabled = true
	tp.turbulence_noise_strength = 2.6
	tp.turbulence_noise_scale = 2.2
	tp.turbulence_noise_speed = Vector3.ONE * 1.2
	apply_ramp(tongues, _fire_ramp(hot, deep))
	root.add_child(tongues)
	tongues.emitting = true
	if tree != null:
		free_later(tree, tongues, tongues.lifetime + 0.3)

	if not lite and (profile == "cluster" or profile == "nuke"):
		_second_ball(root, data, profile)
	if scale >= 1.0 and _q() >= 1:
		FireFX.shimmer(root.get_parent(), root.global_position + Vector3.UP * (0.7 + 0.25 * scale),
			minf(0.6 + scale * 0.40, 1.6))


## Second, smaller fireball that follows the main one for a cluster shell or a
## nuke. It bursts from a point beside or above the main ball, so the eye sees
## two uneven fireballs instead of one clean sphere.
static func _second_ball(root: Node3D, data: Dictionary, profile: String) -> void:
	var tree := root.get_tree()
	if tree == null:
		return
	var scale := float(data["scale"])
	var hot: Color = data["hot"]
	var deep: Color = data["deep"]
	var sm := size_mul()
	var lm := life_mul()
	var factor := 0.56 if profile == "nuke" else 0.62
	var offset := Vector3(0.85 * scale, 0.75 * scale, 0.20 * scale) * sm if profile == "nuke" \
		else Vector3(-0.75 * scale, 0.38 * scale, 0.35 * scale) * sm
	var delay := (0.10 if profile == "nuke" else 0.06) * lm

	var ball := Node3D.new()
	ball.name = "NukeBall" if profile == "nuke" else "ClusterBall"
	root.add_child(ball)
	ball.position = offset
	ball.visible = false

	var ball_hr := maxf(0.07, 0.18 * float(data["core"]) * factor * sm)
	var heart := _sphere(ball, ball_hr, Color(1.0, 0.66, 0.28), 2.2, 0.76)
	heart.name = "BallCore"
	heart.scale = Vector3.ONE * (ball_hr * 0.22)
	var heart_mat := heart.material_override as StandardMaterial3D
	var grow_heart := heart.create_tween()
	grow_heart.tween_interval(delay)
	grow_heart.tween_property(heart, "scale", Vector3.ONE * (ball_hr * 0.98), 0.12 * lm) \
		.set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	var cool_heart := heart.create_tween()
	cool_heart.tween_interval(delay + 0.02)
	cool_heart.tween_property(heart_mat, "albedo_color", Color(1.0, 0.60, 0.18, 0.68), 0.08 * lm)
	cool_heart.parallel().tween_property(heart_mat, "emission", Color(1.0, 0.48, 0.10), 0.08 * lm)
	cool_heart.parallel().tween_property(heart_mat, "emission_energy_multiplier", 2.4, 0.08 * lm)
	cool_heart.tween_property(heart_mat, "albedo_color", Color(0.35, 0.04, 0.01, 0.0), 0.28 * lm)
	cool_heart.parallel().tween_property(heart_mat, "emission", Color(0.18, 0.02, 0.0), 0.28 * lm)
	cool_heart.parallel().tween_property(heart_mat, "emission_energy_multiplier", 0.0, 0.28 * lm)
	free_later(tree, heart, delay + 0.78 * lm + 0.2)

	var count := int(6.0 + 5.0 * scale)
	var puff := clampf(0.55 + 0.42 * scale, 0.7, 2.0) * factor
	var fire := make_puffs(count, 0.64, puff, true)
	fire.name = "BallPieces"
	var fp := fire.process_material as ParticleProcessMaterial
	fp.emission_sphere_radius = 0.36 * float(data["core"]) * factor * sm
	fp.direction = Vector3(0.0, 0.8, 0.0)
	fp.spread = 180.0
	fp.initial_velocity_min = 1.8 + 1.4 * scale
	fp.initial_velocity_max = 4.2 + 3.0 * scale
	fp.gravity = Vector3(WIND.x * 0.30, 2.2 + 0.8 * scale, WIND.z * 0.30)
	fp.damping_min = 1.5
	fp.damping_max = 3.6
	fp.scale_min = 0.50
	fp.scale_max = 1.35
	fp.turbulence_enabled = true
	fp.turbulence_noise_strength = 2.0
	fp.turbulence_noise_scale = 2.6
	fp.turbulence_noise_speed = Vector3.ONE * 1.1
	apply_ramp(fire, _fire_ramp(hot, deep))
	fire.emitting = false
	ball.add_child(fire)

	var tongues := make_puffs(maxi(4, count / 3), 0.40, puff * 0.50, true)
	tongues.name = "BallTongues"
	var tp := tongues.process_material as ParticleProcessMaterial
	tp.emission_sphere_radius = 0.26 * float(data["core"]) * factor * sm
	tp.direction = Vector3.UP
	tp.spread = 145.0
	tp.initial_velocity_min = 3.8 + 2.0 * scale
	tp.initial_velocity_max = 8.5 + 4.0 * scale
	tp.gravity = Vector3(WIND.x * 0.35, 3.4, WIND.z * 0.35)
	tp.damping_min = 2.0
	tp.damping_max = 4.2
	tp.scale_min = 0.35
	tp.scale_max = 0.85
	tp.turbulence_enabled = true
	tp.turbulence_noise_strength = 2.2
	tp.turbulence_noise_scale = 2.2
	tp.turbulence_noise_speed = Vector3.ONE * 1.2
	apply_ramp(tongues, _fire_ramp(hot, deep))
	tongues.emitting = false
	ball.add_child(tongues)

	var ball_id := ball.get_instance_id()
	tree.create_timer(maxf(0.02, delay)).timeout.connect(func() -> void:
		var b = instance_from_id(ball_id)
		if b == null:
			return
		(b as Node3D).visible = true
		for child in (b as Node).get_children():
			if child is GPUParticles3D:
				(child as GPUParticles3D).emitting = true
	)
	free_later(tree, fire, delay + fire.lifetime + 0.35)
	free_later(tree, tongues, delay + tongues.lifetime + 0.3)
	free_later(tree, ball, delay + maxf(fire.lifetime, tongues.lifetime) + 0.65)


## Strong orange-white light: a hard spike that lights the street, the wall and
## the props, then a slower tail, so the eye sees the flash land on the world.
static func _blast_light(root: Node3D, data: Dictionary) -> void:
	var scale := float(data["scale"])
	var sm := size_mul()
	var lm := life_mul()
	var base_energy := float(data["light"])
	var energy := base_energy * light_mul()
	# Piece 11: a nuke flash is capped and scatters less through the fog at
	# ULTRA, so it does not white out the cloud. Other blasts are unchanged.
	# Piece 14: the nuke lights scatter no fog at all. On MEDIUM/HIGH/ULTRA the
	# old 0.8 / 1.0 fog energy lit the whole sky orange during the cloud.
	var nuke_cap := String(data.get("profile", "")) == "nuke"
	if nuke_cap:
		energy = minf(energy, 48.0)
	# The light always sits at the true blast centre (root). Only the fire
	# visuals move to the wall face on a pierced hit.

	var light := OmniLight3D.new()
	light.name = "BlastLight"
	light.light_color = data["light_color"]
	light.light_energy = energy
	light.omni_range = (15.0 + 16.0 * scale) * sm
	light.omni_attenuation = 0.8
	light.light_specular = 1.15
	light.shadow_enabled = false
	light.light_volumetric_fog_energy = 0.0 if nuke_cap else (0.65 if scale <= 1.05 else 2.2)
	root.add_child(light)
	light.position = Vector3.ZERO

	var low := OmniLight3D.new()
	low.name = "BlastLightLow"
	low.light_color = data["light_color"]
	low.light_energy = energy * 0.45
	low.omni_range = (10.0 + 8.0 * scale) * sm
	low.omni_attenuation = 1.1
	low.light_specular = 0.9
	low.shadow_enabled = false
	low.light_volumetric_fog_energy = 0.0 if nuke_cap else (0.30 if scale <= 1.05 else 1.0)
	root.add_child(low)
	low.position = Vector3.ZERO

	var spike := clampf((0.07 + 0.05 * scale) * lm, 0.04, 0.22)
	var tail := clampf((0.55 + 0.10 * scale) * lm, 0.25, 1.30)
	var tween := light.create_tween()
	tween.tween_property(light, "light_energy", energy * 0.52, spike) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(light, "light_energy", 0.0, tail) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	var low_tween := low.create_tween()
	low_tween.tween_property(low, "light_energy", 0.0, tail * 0.72) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	var tree := root.get_tree()
	if tree != null:
		free_later(tree, light, spike + tail + 0.15)
		free_later(tree, low, tail * 0.72 + 0.15)


# --- shockwave and dust ------------------------------------------------------

## A fast bright ring that warps the picture. On the ground it lies flat on the
## surface; on a wall it lies on the wall; in the air it faces the camera. Big
## blasts get a second, slower wave.
static func _shockwave(root: Node3D, data: Dictionary) -> void:
	var ring := float(data["ring"]) * float(data["scale"])
	if ring <= 0.01:
		return
	var sm := size_mul()
	var lm := life_mul()
	var reach := 3.8 * ring * sm
	var tint: Color = data["dust_tint"]
	var hot: Color = data["hot"]
	_shock_sheet(root, reach, 0.080, 0.42 * lm, 0.0, hot, data)
	_shock_rim(root, reach * 0.92, 0.34 * lm, 0.04 * lm, hot, tint, data)
	if ring >= 1.3:
		_shock_sheet(root, reach * 1.55, 0.066, 0.66 * lm, 0.05, hot, data)
		_shock_rim(root, reach * 1.46, 0.62 * lm, 0.05, hot, tint, data)


static func _shock_sheet(root: Node3D, reach: float, strength: float, duration: float, delay: float, tint: Color,
		data: Dictionary) -> void:
	var quad := _shared_quad()
	var mat := _shock_sheet_template().duplicate() as ShaderMaterial
	var planar := String(data["surface"]) != "air"
	mat.set_shader_parameter("billboard", not planar)
	mat.set_shader_parameter("strength", strength)
	mat.set_shader_parameter("alpha", 0.78)
	mat.set_shader_parameter("glow", 0.16)
	mat.set_shader_parameter("tint", tint)
	mat.set_shader_parameter("ring_width", 0.14)
	var mesh := MeshInstance3D.new()
	mesh.name = "ShockSheet"
	mesh.mesh = quad
	mesh.material_override = mat
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mesh)
	_place_plane(mesh, data, root.global_position, 0.045 if String(data["surface"]) == "ground" else 0.22)
	mesh.scale = Vector3.ONE * (reach * 0.08)
	var grow := mesh.create_tween()
	if delay > 0.0:
		grow.tween_interval(delay)
	grow.tween_property(mesh, "scale", Vector3.ONE * reach, duration) \
		.set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	grow.parallel().tween_property(mat, "shader_parameter/alpha", 0.0, duration * 0.70).set_delay(delay + duration * 0.30)
	var tree := root.get_tree()
	if tree != null:
		free_later(tree, mesh, delay + duration + 0.15)


static func _shock_rim(root: Node3D, reach: float, duration: float, delay: float, tint: Color, dust_tint: Color,
		data: Dictionary) -> void:
	var surface: String = data["surface"]
	var quad := _shared_quad()
	var mat := _shock_rim_template().duplicate() as StandardMaterial3D
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED if surface == "air" else BaseMaterial3D.BILLBOARD_DISABLED
	mat.billboard_keep_scale = true
	mat.albedo_texture = _ring_texture()
	var rim_col := tint.lerp(dust_tint.lightened(0.35), 0.35) if surface != "air" else tint
	mat.albedo_color = Color(rim_col.r, rim_col.g, rim_col.b, 0.30)
	mat.emission_enabled = true
	mat.emission = rim_col
	mat.emission_energy_multiplier = 0.80
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_receive_shadows = true
	var mesh := MeshInstance3D.new()
	mesh.name = "ShockRim"
	mesh.mesh = quad
	mesh.material_override = mat
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mesh)
	_place_plane(mesh, data, root.global_position, 0.055 if surface == "ground" else 0.25)
	mesh.scale = Vector3.ONE * (reach * 0.10)
	var grow := mesh.create_tween()
	if delay > 0.0:
		grow.tween_interval(delay)
	grow.tween_property(mesh, "scale", Vector3.ONE * reach, duration) \
		.set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	grow.parallel().tween_property(mat, "albedo_color:a", 0.0, duration).set_delay(delay)
	var tree := root.get_tree()
	if tree != null:
		free_later(tree, mesh, delay + duration + 0.15)


## Sets a quad plane on the ground, on the wall or in the air, using the
## surface anchor rather than the (possibly pierced) blast centre.
static func _place_plane(mesh: MeshInstance3D, data: Dictionary, root_pos: Vector3, air_y: float) -> void:
	var surface: String = data["surface"]
	var normal: Vector3 = data["normal"]
	var anchor: Vector3 = data["anchor"]
	match surface:
		"ground":
			mesh.position = _ground_center(data) + Vector3.UP * air_y - root_pos
			mesh.basis = Basis(Vector3.RIGHT, -PI / 2.0)
		"ceiling", "wall":
			mesh.position = anchor + normal * air_y - root_pos
			mesh.basis = _plane_basis(normal)
		_:
			mesh.position = Vector3(0.0, air_y, 0.0)
			mesh.basis = Basis.IDENTITY


## A ring of dust that rolls out flat along the ground, plus low puffs. The
## ring sits on the real ground plane, not under it, and its colour comes from
## the material that broke.
static func _dust_ring(root: Node3D, data: Dictionary) -> void:
	var scale := float(data["scale"])
	var gc_local := _ground_center(data) - root.global_position
	var sm := size_mul()
	var lm := life_mul()
	var tint: Color = data["dust_tint"]
	# Piece 14: keep the dust in its concrete/brick hue but stop it going cream;
	# the dark smoke must still read through the dust cloud.
	var dust_col := tint.lerp(data["smoke_tint"], 0.78).darkened(0.42 if tint.get_luminance() > 0.32 else 0.24)
	var tree := root.get_tree()

	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_texture = _ring_texture()
	mat.albedo_color = Color(dust_col.r * 1.05, dust_col.g * 1.05, dust_col.b * 1.05, 0.60)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_receive_shadows = true
	var mesh := MeshInstance3D.new()
	mesh.name = "DustRing"
	mesh.mesh = quad
	mesh.material_override = mat
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mesh)
	mesh.position = gc_local + Vector3.UP * 0.045
	mesh.basis = Basis(Vector3.RIGHT, -PI / 2.0)
	mesh.scale = Vector3.ONE * (0.5 + 0.4 * scale) * sm
	var grow_time := 1.15 * lm
	var grow := mesh.create_tween()
	grow.tween_property(mesh, "scale", Vector3.ONE * (5.0 + 2.4 * scale) * sm, grow_time) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	var fade := mesh.create_tween()
	fade.tween_interval(0.20 * lm)
	fade.tween_property(mat, "albedo_color:a", 0.0, 1.0 * lm)
	if tree != null:
		free_later(tree, mesh, grow_time + 1.25 * lm)

	var huge := scale >= 3.0
	var dust := make_puffs(int(6.0 * float(data["smoke"])), 2.9, minf(1.6 * scale, 3.4), false,
		minf(count_mul(), 1.0) if huge else -1.0, minf(size_mul(), 1.0) if huge else -1.0)
	dust.name = "DustPuffs"
	var p := dust.process_material as ParticleProcessMaterial
	p.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	p.emission_ring_axis = Vector3.UP
	p.emission_ring_radius = 0.75 * scale * sm
	p.emission_ring_inner_radius = 0.15
	p.emission_ring_height = 0.12
	p.direction = Vector3(0.0, 0.25, 0.0)
	p.spread = 84.0
	p.initial_velocity_min = 2.6 * scale
	p.initial_velocity_max = 5.6 * scale
	# Almost flat: the cloud rolls along the road and stays low.
	p.gravity = Vector3(WIND.x * 0.35, 0.10, WIND.z * 0.35)
	p.damping_min = 1.7
	p.damping_max = 3.2
	p.scale_min = 0.55
	p.scale_max = 1.45
	p.turbulence_enabled = true
	p.turbulence_noise_strength = 1.5
	p.turbulence_noise_scale = 3.4
	p.turbulence_noise_speed = Vector3.ONE * 0.28
	apply_ramp(dust, _smoke_ramp(dust_col, 0.22, 0.88))
	root.add_child(dust)
	dust.position = gc_local + Vector3.UP * 0.12
	dust.emitting = true
	if tree != null:
		free_later(tree, dust, dust.lifetime + 0.4)


## Dust that breaks out on a wall: it peels off the face and falls, held close
## to the wall by the smoke depth fade. This is the wall-hugging layer.
static func _wall_dust(root: Node3D, data: Dictionary) -> void:
	var scale := float(data["scale"])
	var n: Vector3 = data["normal"]
	var sm := size_mul()
	var tint: Color = data["dust_tint"]
	var dust_col := tint.lerp(data["smoke_tint"], 0.78).darkened(0.40 if tint.get_luminance() > 0.32 else 0.22)
	var tree := root.get_tree()
	var dust := make_puffs(int(3.0 + 1.5 * scale), 2.2, clampf(1.25 + 0.35 * scale, 1.6, 2.7), false)
	dust.name = "WallDust"
	var p := dust.process_material as ParticleProcessMaterial
	p.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	p.emission_ring_axis = n
	p.emission_ring_radius = 0.55 * scale * sm
	p.emission_ring_inner_radius = 0.12
	p.emission_ring_height = 0.16
	p.direction = (n * 0.35 + Vector3.DOWN).normalized()
	p.spread = 58.0
	p.initial_velocity_min = 0.9
	p.initial_velocity_max = 1.2 + 0.8 * scale
	p.gravity = Vector3(WIND.x * 0.30, -1.05, WIND.z * 0.30)
	p.damping_min = 0.9
	p.damping_max = 2.0
	p.scale_min = 0.50
	p.scale_max = 1.25
	p.turbulence_enabled = true
	p.turbulence_noise_strength = 1.3
	p.turbulence_noise_scale = 3.2
	p.turbulence_noise_speed = Vector3.ONE * 0.26
	apply_ramp(dust, _smoke_ramp(dust_col, 0.21, 0.82))
	root.add_child(dust)
	# On the wall face at the surface anchor, so a pierced hit does not bury it.
	dust.position = (data["anchor"] as Vector3) - root.global_position + n * 0.08
	dust.emitting = true
	if tree != null:
		free_later(tree, dust, dust.lifetime + 0.4)


## Warm light pool on the road under a blast. Placed on the real ground plane.
static func _ground_glow(root: Node3D, data: Dictionary, strength: float, duration: float) -> void:
	var scale := float(data["scale"])
	var gc_local := _ground_center(data) - root.global_position
	var sm := size_mul()
	var lm := life_mul()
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
	mesh.position = gc_local + Vector3.UP * 0.04
	mesh.basis = Basis(Vector3.RIGHT, -PI / 2.0)
	mesh.scale = Vector3.ONE * (0.8 + scale) * sm
	var grow_time := duration * lm
	var grow := mesh.create_tween()
	grow.tween_property(mesh, "scale", Vector3.ONE * (4.0 + 2.6 * scale) * sm, grow_time) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	var fade := mesh.create_tween()
	fade.tween_property(mat, "albedo_color:a", 0.0, grow_time * 1.4).set_delay(0.10)
	var tree := root.get_tree()
	if tree != null:
		free_later(tree, mesh, grow_time * 1.6 + 0.25)


# --- smoke -------------------------------------------------------------------

## Three depths of smoke: a dense dark core, a wide mid body and a light outer
## layer. They rise, roll, drift with the wind and thin out over 4 to 8 s.
static func _smoke(root: Node3D, data: Dictionary, _profile: String) -> void:
	var scale := float(data["scale"])
	var factor := float(data["smoke"])
	var tint: Color = data["smoke_tint"]
	var sm := size_mul()
	# Piece 11: a nuke cloud gets more puffs per preset, but HIGH/ULTRA cap
	# the count and size so the cloud shows shape and detail, not a pale veil.
	var nuke := _profile == "nuke"
	var high := nuke and quality >= 2
	var cm := minf(count_mul(), 1.0) if nuke else -1.0
	var smn := minf(size_mul(), 1.0) if nuke else -1.0
	var am := 0.85 if high else 1.0
	if high:
		tint = tint.darkened(0.34)
	var root_y := root.global_position.y
	var ground_local := float(data["ground_y"]) - root_y
	var tree := root.get_tree()
	# Piece 15: big smoke needs room in front of a wall for its depth fade.
	# Push the cloud billow-side so the charcoal heart is visible, not faded
	# into the wall plane.
	var surface_name := String(data["surface"])
	var smoke_push := Vector3.ZERO
	if surface_name == "wall" or surface_name == "ceiling":
		# Piece 16: on higher presets keep the cloud clear of the wall plane.
		smoke_push = (data["normal"] as Vector3) * (1.0 + 0.28 * float(maxi(0, quality - 1)))
	elif surface_name == "ground":
		smoke_push = Vector3.UP * 0.8
	var fx_local: Vector3 = (data["anchor"] as Vector3) + smoke_push - root.global_position

	# Piece 14: charcoal smoke. Dense near the fire, mid grey at the thin rim.
	# Piece 15: a bigger, denser charcoal heart that hangs near the fire,
	# wrapped in a lighter outer layer so the cloud reads dark inside and
	# light at its edge on every preset.
	var core_tint := _charcoal(tint, 0.86 if nuke else 0.96)
	var body_tint := _charcoal(tint, 0.76 if nuke else 0.91)
	# Piece 16: the rim is a real light warm grey layer, not a faint dark
	# outline, so MEDIUM/HIGH/ULTRA show the dark heart with a light rim.
	# Piece 17: HIGH/ULTRA carry more dark puffs and more embers, so the light
	# rim needs to be brighter, wider and drawn last to read at 1.0 s.
	var rim_boost := 0.24 if _q() >= 2 else 0.21
	var rim_l := clampf(tint.get_luminance() * 0.85 + rim_boost, 0.36, 0.66)
	var outer_tint := Color(rim_l * 1.06, rim_l, rim_l * 0.90) if not nuke else _charcoal(tint, 0.42)
	# Piece 23: at MEDIUM+ the nuke base smoke fades inside the clip so the
	# crater is visible after the cloud lifts.
	var nuke_fast := nuke and quality >= 1
	var core_count := int(8.0 * factor + 3.0) if nuke else int(9.0 * factor + 4.0)
	var core_size := minf(2.0 + 1.0 * scale, 4.4) if nuke else minf(2.6 + 1.15 * scale, 5.2)
	var core_life := 3.2 if nuke_fast else (5.4 if nuke else 6.4)
	var core := make_puffs(core_count, core_life, core_size, false, cm, smn)
	core.name = "SmokeCore"
	var p := core.process_material as ParticleProcessMaterial
	p.emission_sphere_radius = 0.38 * scale * sm
	p.direction = Vector3.UP
	p.spread = 56.0
	p.initial_velocity_min = 0.9 * scale
	p.initial_velocity_max = 2.9 * scale
	p.gravity = Vector3(WIND.x * 0.45, 1.05, WIND.z * 0.45)
	p.scale_curve = _smoke_rise_curve()
	p.damping_min = 1.25
	p.damping_max = 2.4
	p.scale_min = 0.68
	p.scale_max = 1.70
	p.turbulence_enabled = true
	p.turbulence_noise_strength = 1.7
	p.turbulence_noise_scale = 4.0
	p.turbulence_noise_speed = Vector3.ONE * 0.25
	apply_ramp(core, _smoke_ramp(core_tint, 0.98 * am if nuke else 1.0 * am, 0.06, 1.08))
	root.add_child(core)
	core.position = fx_local + Vector3(0.0, 0.25 * scale * sm, 0.0)
	core.emitting = true

	var body_count := int(10.0 * factor + 3.0) if nuke else int(10.0 * factor + 4.0)
	var body_size := minf(2.7 + 1.1 * scale, 5.4) if nuke else minf(2.75 + 1.1 * scale, 5.8)
	var body_life := 3.6 if nuke_fast else (6.0 if nuke else 7.0)
	var body := make_puffs(body_count, body_life, body_size, false, cm, smn)
	body.name = "SmokeBody"
	var b := body.process_material as ParticleProcessMaterial
	b.emission_sphere_radius = 0.85 * scale * sm
	b.direction = Vector3(0.0, 0.8, 0.0)
	b.spread = 74.0
	b.initial_velocity_min = 1.2 * scale
	b.initial_velocity_max = 3.5 * scale
	b.gravity = Vector3(WIND.x * 0.95, 0.95, WIND.z * 0.95)
	b.scale_curve = _smoke_rise_curve()
	b.damping_min = 0.7
	b.damping_max = 1.8
	b.scale_min = 0.64
	b.scale_max = 1.82
	b.turbulence_enabled = true
	b.turbulence_noise_strength = 2.2
	b.turbulence_noise_scale = 3.2
	b.turbulence_noise_speed = Vector3.ONE * 0.30
	apply_ramp(body, _smoke_ramp(body_tint, 0.88 * am if nuke else 0.94 * am, 0.06, 1.38))
	root.add_child(body)
	body.position = fx_local + Vector3(0.0, 0.7 * scale * sm, 0.0)
	body.emitting = true

	var smoke_nodes: Array[Node3D] = [core, body]
	if scale >= 0.6:
		# Piece 15: few, thin outer puffs. More than this and their light
		# grey stacks into a veil that hides the charcoal heart.
		var outer_count := int(2.6 * factor + 1.0) if nuke else int(3.2 * factor + 1.0)
		var outer_size := minf(2.9 + 1.1 * scale, 5.8) if nuke else minf(1.8 + 0.62 * scale, 4.4)
		var outer_life := 4.0 if nuke_fast else (6.8 if nuke else 7.6)
		var outer := make_puffs(outer_count, outer_life, outer_size, false, cm, smn)
		outer.name = "SmokeOuter"
		var o := outer.process_material as ParticleProcessMaterial
		# Piece 16: the light rim stays with the dark heart instead of blowing
		# away on the wind, so the heart is ringed by lighter smoke at 1.0 s.
		if not nuke:
			# Piece 17: a ring of smaller light puffs sits around the dark heart
			# instead of a few large puffs buried inside it, so the rim reads
			# on every preset even with the larger HIGH/ULTRA cloud and embers.
			var ring_axis := Vector3.UP
			if surface_name == "wall" or surface_name == "ceiling":
				ring_axis = (data["normal"] as Vector3).normalized()
			o.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
			o.emission_ring_axis = ring_axis
			o.emission_ring_radius = 1.55 * scale * sm
			o.emission_ring_inner_radius = 1.05 * scale * sm
			o.emission_ring_height = 0.25 * scale * sm
			o.direction = Vector3(0.0, 0.4, 0.0)
			o.spread = 32.0
			o.initial_velocity_min = 0.25 * scale
			o.initial_velocity_max = 0.85 * scale
		else:
			o.emission_sphere_radius = 0.95 * scale * sm
			o.direction = Vector3(0.0, 0.4, 0.0)
			o.spread = 180.0
			o.initial_velocity_min = 0.5 * scale
			o.initial_velocity_max = 1.5 * scale
		o.gravity = Vector3(WIND.x * 0.45, 0.55, WIND.z * 0.45)
		o.scale_curve = _smoke_rise_curve()
		o.damping_min = 1.2
		o.damping_max = 2.4
		o.scale_min = 0.58
		o.scale_max = 1.95 if nuke else 1.72
		o.turbulence_enabled = true
		o.turbulence_noise_strength = 2.5 if nuke else 1.5
		o.turbulence_noise_scale = 2.6 if nuke else 3.0
		o.turbulence_noise_speed = Vector3.ONE * 0.22
		if nuke:
			apply_ramp(outer, _smoke_ramp(outer_tint, 0.20 * am, 0.10, 1.15))
		else:
			var rim_alpha := 0.66 if _q() >= 2 else 0.54
			apply_ramp(outer, _smoke_ramp(outer_tint, rim_alpha, 0.10, 1.30), 2)
		root.add_child(outer)
		outer.position = fx_local + Vector3(0.0, 0.45 * scale * sm, 0.0)
		outer.emitting = true
		smoke_nodes.append(outer)
		if not nuke:
			# Piece 17: the soft light rim card sits around the dark heart and
			# draws after the smoke and embers, so the light outer rim reads at
			# 1.0 s on LOW, MEDIUM, HIGH and ULTRA. It fades in during the first
			# beat and thins out while the cloud drifts away.
			var halo := MeshInstance3D.new()
			halo.name = "SmokeRimHalo"
			halo.mesh = _shared_quad()
			var hmat := _halo_template().duplicate() as ShaderMaterial
			var halo_col := outer_tint.lightened(0.12)
			hmat.set_shader_parameter("halo_color", halo_col)
			hmat.set_shader_parameter("seed", float((root.get_instance_id() & 1023)) * 0.01 + 0.7)
			hmat.set_shader_parameter("alpha", 0.0)
			hmat.render_priority = 3
			halo.material_override = hmat
			halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(halo)
			halo.position = fx_local + Vector3(0.0, (0.50 + 0.10 * scale) * sm, 0.0)
			var lm := life_mul()
			var halo_s := 2.15 * scale * sm
			halo.scale = Vector3.ONE * (halo_s * 0.72)
			var halo_peak := 0.58 if _q() >= 2 else 0.50
			var halo_tw := halo.create_tween()
			halo_tw.tween_property(halo, "scale", Vector3.ONE * halo_s, 0.55 * lm) \
				.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
			halo_tw.parallel().tween_property(hmat, "shader_parameter/alpha", halo_peak, 0.18 * lm)
			halo_tw.parallel().tween_property(hmat, "shader_parameter/alpha", 0.0, 1.0 * lm).set_delay(1.35 * lm)
			if tree != null:
				free_later(tree, halo, 2.45 * lm + 0.35)

	# The smoke must not sink through the road.
	for node in smoke_nodes:
		node.position.y = maxf(node.position.y, ground_local + 0.22)
	if tree != null:
		for node in smoke_nodes:
			free_later(tree, node, node.lifetime + 0.45)


## A narrow column of smoke that keeps rising out of the fireball, growing and
## drifting with the wind. Only the big blasts get it.
static func _plume(root: Node3D, data: Dictionary, profile := "") -> void:
	var scale := float(data["scale"])
	var sm := size_mul()
	var tint: Color = data["smoke_tint"]
	var nuke := profile == "nuke"
	var high := nuke and quality >= 2
	var cm := minf(count_mul(), 1.0) if nuke else -1.0
	var smn := minf(size_mul(), 1.0) if nuke else -1.0
	if high:
		tint = tint.darkened(0.34)
	var plume := make_puffs(int(6.0 + 2.6 * scale), 6.4, minf(1.7 + 0.7 * scale, 3.8), false, cm, smn)
	plume.name = "SmokePlume"
	var p := plume.process_material as ParticleProcessMaterial
	p.emission_sphere_radius = 0.45 * scale * sm
	p.direction = Vector3.UP
	p.spread = 18.0
	p.initial_velocity_min = 2.0 + 1.1 * scale
	p.initial_velocity_max = 4.2 + 1.8 * scale
	p.gravity = Vector3(WIND.x * 1.15, 0.70, WIND.z * 1.15)
	p.damping_min = 0.35
	p.damping_max = 1.1
	p.scale_min = 0.55
	p.scale_max = 1.05
	p.turbulence_enabled = true
	p.turbulence_noise_strength = 1.4
	p.turbulence_noise_scale = 3.6
	p.turbulence_noise_speed = Vector3.ONE * 0.22
	apply_ramp(plume, _smoke_ramp(_charcoal(tint, 0.74 if nuke else 0.86), 0.86 if high else 0.82, 0.06, 1.40))
	root.add_child(plume)
	var plume_push := Vector3.ZERO
	var plume_surface := String(data["surface"])
	if plume_surface == "wall" or plume_surface == "ceiling":
		plume_push = (data["normal"] as Vector3) * 1.5
	elif plume_surface == "ground":
		plume_push = Vector3.UP * 0.8
	var fx_local: Vector3 = (data["anchor"] as Vector3) + plume_push - root.global_position
	plume.position = fx_local + Vector3(0.0, (1.2 + 0.35 * scale) * sm, 0.0)
	plume.emitting = true
	if root.get_tree() != null:
		free_later(root.get_tree(), plume, plume.lifetime + 0.4)


## One additive card, there for a few frames. Piece 14: a short orange-white
## spark instead of a wide pale veil, so frame 0 keeps the wall readable and
## the heart reads as hot embers.
static func _flash_card(root: Node3D, size: float) -> void:
	var quad := _shared_quad()
	var mat := _flash_template().duplicate() as StandardMaterial3D
	var mesh := MeshInstance3D.new()
	mesh.name = "FlashCard"
	mesh.mesh = quad
	mesh.material_override = mat
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mesh)
	mesh.position = Vector3.UP * 0.22
	mesh.scale = Vector3.ONE * size * 0.34
	var lm := life_mul()
	var grow_time := 0.095 * lm
	var fade_time := 0.14 * lm
	var flash_tw := mesh.create_tween()
	flash_tw.tween_property(mesh, "scale", Vector3.ONE * size, grow_time) \
		.set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	flash_tw.parallel().tween_property(mat, "albedo_color:a", 0.0, fade_time)
	var tree := root.get_tree()
	if tree != null:
		free_later(tree, mesh, maxf(grow_time, fade_time) + 0.09)


## Piece 14: edge_light lets blast smoke thin out to grey at the rim while
## dust calls keep the piece 13 look (default 1.0).
static func _smoke_ramp(tint: Color, peak: float, warm: float, edge_light := 1.0) -> Texture2D:
	var gradient := Gradient.new()
	# Piece 15: hold the dark body through the middle of the life, then let
	# only the rim turn light, so a 0.5-1.0 s cloud stays dark at its heart.
	gradient.offsets = PackedFloat32Array([0.0, 0.08, 0.34, 0.62, 0.82, 1.0])
	gradient.colors = PackedColorArray([
		Color(tint.r * warm, tint.g * warm, tint.b * warm, 0.0),
		Color(tint.r * warm, tint.g * warm * 0.96, tint.b * 0.9, peak),
		Color(tint.r, tint.g, tint.b, peak * 0.96),
		Color(tint.r * 1.06 * edge_light, tint.g * 1.06 * edge_light, tint.b * 1.10 * edge_light, peak * 0.80),
		Color(tint.r * 1.22 * edge_light, tint.g * 1.22 * edge_light, tint.b * 1.30 * edge_light, peak * 0.42),
		Color(tint.r * 1.38 * edge_light, tint.g * 1.38 * edge_light, tint.b * 1.48 * edge_light, 0.0),
	])
	return _ramp_texture(gradient)


## Neutral charcoal from a tinted smoke colour: the fire side is almost black,
## while the late ramp and lower alpha let the rim fade to mid grey.
static func _charcoal(tint: Color, darken: float) -> Color:
	var l := clampf(tint.get_luminance() * (1.0 - darken), 0.02, 1.0)
	return Color(l * 1.04, l * 1.0, l * 0.95, 1.0)


# --- sparks ------------------------------------------------------------------

static func _sparks(root: Node3D, data: Dictionary, profile: String) -> void:
	var scale := float(data["scale"])
	var mat := int(data["material"])
	var surface: String = data["surface"]
	var n: Vector3 = data["normal"]
	var anchor: Vector3 = data["anchor"]
	var sm := size_mul()
	# All visual sparks start at the surface anchor (the wall face on a pierced
	# hit), not at the blast centre behind it.
	var center := anchor
	var facing := n if surface != "ground" else Vector3.UP
	# Cluster bomblets are twelve small pops, not twelve rockets: fewer spark,
	# ember and grit particles each so a full salvo stays light at MEDIUM.
	var small := 0.42 if profile == "bomblet" else 1.0
	# Fast bright streaks out of the ball and across its face.
	FXUtil.sparks(root, center + facing * 0.30 * sm + Vector3.UP * 0.15, Vector3.UP,
		int((16.0 + 28.0 * scale) * small), Color(1.0, 0.94, 0.70))
	if scale >= 1.0:
		var side := Vector3(cos(randf() * TAU), 0.15, sin(randf() * TAU))
		FXUtil.sparks(root, center + facing * 0.40 * sm, side,
			int((9.0 + 15.0 * scale) * small), Color(1.0, 0.78, 0.40))
	# Metal faces throw a hotter, whiter spray of glints.
	if mat == VoxelMaterials.METAL:
		FXUtil.sparks(root, center + facing * 0.35 * sm, facing,
			int((12.0 + 12.0 * scale) * small), Color(1.0, 0.95, 0.82))
	# Piece 11: the embers, bounce sparks and grit bursts were 15-16 ms of
	# native particle work all in this one frame. They ride one small timer
	# later so the two halves land on different frames, with the same look.
	var root_id := root.get_instance_id()
	var tree := root.get_tree()
	if tree != null:
		tree.create_timer(0.025).timeout.connect(func() -> void:
			var node = instance_from_id(root_id)
			if node is Node3D:
				_sparks_tail(node as Node3D, data, profile)
		)


static func _sparks_tail(root: Node3D, data: Dictionary, profile: String) -> void:
	FrameProfiler.enter("vfx_spawn")
	FrameProfiler.enter("bf_late_sparks")
	var scale := float(data["scale"])
	var hot: Color = data["hot"]
	var tint: Color = data["dust_tint"]
	var surface: String = data["surface"]
	var n: Vector3 = data["normal"]
	var anchor: Vector3 = data["anchor"]
	var sm := size_mul()
	var center := anchor
	var facing := n if surface != "ground" else Vector3.UP
	var small := 0.42 if profile == "bomblet" else 1.0
	# Glowing embers rise, hang and then fall slowly while they cool.
	var ember_pos := facing * 0.20 * sm + Vector3.UP * (0.45 + 0.18 * scale) * sm
	FXUtil.embers(root, center + ember_pos, Vector3.UP,
		int((10.0 + 7.0 * scale) * small), hot)
	# Low sparks skipping off the ground under the blast. This is the cheap
	# bounce: a fast second spray on the ground ring, with no collision shapes.
	var gpos := _ground_center(data) + Vector3.UP * 0.06
	FXUtil.bounce_sparks(root, gpos, Vector3.UP,
		int((8.0 + 10.0 * float(data["ring"]) * scale) * small), Color(1.0, 0.80, 0.46))
	# Dark grit and chips.
	var grit_pos := center + facing * 0.10
	FXUtil.grit(root, grit_pos, int((12.0 + 12.0 * scale) * small), tint.darkened(0.38))
	FrameProfiler.leave()
	FrameProfiler.leave()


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
## caller sets shape, motion and colour, then adds and starts it. Count, size
## and lifetime scale here with the graphics preset, so every layer follows
## LOW, MEDIUM, HIGH and ULTRA automatically.
static func make_puffs(amount: int, lifetime: float, size: float, additive: bool,
		amount_mul := -1.0, size_override := -1.0) -> GPUParticles3D:
	FrameProfiler.enter("puff")
	var cm := count_mul() if amount_mul < 0.0 else amount_mul
	var final_amount := clampi(maxi(1, int(round(float(amount) * cm))), 1, 700)
	if not additive:
		# A smoke puff draws SMOKE_STACK_QUADS cards, so the emitter count
		# drops to keep the true fill and quad counts inside the budget.
		final_amount = clampi(maxi(1, int(round(float(final_amount) * SMOKE_STACK_COUNT_MUL))), 1, 700)
	var sm := size_mul() if size_override < 0.0 else size_override
	var final_size := maxf(0.05, size * sm)
	var final_life := clampf(lifetime * life_mul(), 0.15, MAX_PUFF_LIFE)
	var particles: GPUParticles3D
	if _puff_free.is_empty():
		particles = _new_puff()
	else:
		particles = _puff_free.pop_back()
	_puff_gen += 1
	particles.set_meta("puff_gen", _puff_gen)
	particles.set_meta("puff_active", true)
	var still_parent := particles.get_parent()
	if still_parent != null:
		still_parent.remove_child(particles)
	var process := particles.process_material as ParticleProcessMaterial
	_reset_puff_process(process)
	if additive:
		var quad := particles.draw_pass_1 as QuadMesh
		if quad == null:
			quad = QuadMesh.new()
			particles.draw_pass_1 = quad
		quad.size = Vector2(1.0, 1.0) * final_size
		quad.material = _fire_material_or_create()
	else:
		particles.draw_pass_1 = _smoke_stack_mesh(final_size)
	particles.amount = final_amount
	particles.lifetime = final_life
	particles.one_shot = true
	particles.explosiveness = 0.82
	particles.randomness = 0.55
	particles.fixed_fps = 0
	particles.local_coords = false
	particles.visibility_aabb = AABB(Vector3.ONE * -70.0, Vector3.ONE * 190.0)
	particles.emitting = false
	particles.transform = Transform3D.IDENTITY
	particles.visible = true
	if _fill_on:
		if additive:
			last_quads += particles.amount
			last_fill += float(particles.amount) * final_size * final_size
		else:
			# Count all cards of the layered stack, not one billboard.
			last_quads += particles.amount * SMOKE_STACK_QUADS
			last_fill += float(particles.amount) * final_size * final_size * SMOKE_STACK_AREA
	FrameProfiler.leave()
	return particles


## Piece 15: bind a layer colour ramp to a cached material copy. Particle
## COLOR stayed white for particle quads on this renderer, so each layer takes
## the peak colour and alpha of its ramp as shader uniforms. The copy is made
## once per base material + colour + alpha and reused by every later blast, so
## there is no per-blast material setup after the first use. The shared scale
## curve shrinks every puff to zero at the end of its life for the fade out.
static var _ramp_mats := {}
static func apply_ramp(node: GPUParticles3D, ramp: Texture2D, priority := -1) -> void:
	if node == null or ramp == null:
		return
	var process := node.process_material as ParticleProcessMaterial
	if process != null:
		process.color_ramp = ramp
	var base: ShaderMaterial = null
	var quad := node.draw_pass_1 as QuadMesh
	if quad != null and quad.material is ShaderMaterial:
		base = quad.material as ShaderMaterial
	elif node.draw_pass_1 is ArrayMesh:
		var am := node.draw_pass_1 as ArrayMesh
		if am.get_surface_count() > 0 and am.surface_get_material(0) is ShaderMaterial:
			base = am.surface_get_material(0) as ShaderMaterial
	if base == null:
		return
	var peak_color := Color(0.2, 0.18, 0.16)
	var peak_alpha := 0.5
	var best_lum := -1.0
	if ramp is GradientTexture1D:
		var cols := (ramp as GradientTexture1D).gradient.colors
		if cols.size() > 0:
			peak_alpha = 0.0
			for c in cols:
				peak_alpha = maxf(peak_alpha, c.a)
			# Piece 16: pick the brightest colour near the peak alpha. A 0.35
			# cutoff picked the pale late rim colour and painted the whole
			# smoke puff light grey; 0.90 keeps the dark body colour.
			for c in cols:
				if c.a >= peak_alpha * 0.90:
					var lum := c.r * 0.3 + c.g * 0.55 + c.b * 0.15
					if lum > best_lum:
						best_lum = lum
						peak_color = Color(c.r, c.g, c.b, 1.0)
	var key := "%d:%08x:%d:%d" % [base.get_instance_id(), peak_color.to_rgba32(), int(round(peak_alpha * 1000.0)), priority]
	var cached: ShaderMaterial = _ramp_mats.get(key)
	if cached == null:
		cached = base.duplicate() as ShaderMaterial
		cached.set_shader_parameter("base_color", peak_color)
		cached.set_shader_parameter("base_alpha", peak_alpha)
		if priority >= 0:
			cached.render_priority = priority
		_ramp_mats[key] = cached
	if quad != null:
		quad.material = cached
	else:
		var am := node.draw_pass_1 as ArrayMesh
		if am != null:
			for si in am.get_surface_count():
				am.surface_set_material(si, cached)


## A soft dot billboard material, shared by every smoke puff.
static func smoke_material() -> ShaderMaterial:
	return _smoke_material_or_create()


## The fire puff material, shared by burning flames and explosion fire.
static func fire_material() -> ShaderMaterial:
	return _fire_material_or_create()


static func soft_dot() -> Texture2D:
	return _soft_dot()


static func ring_texture() -> Texture2D:
	return _ring_texture()


static func _sphere(root: Node3D, radius: float, color: Color, energy: float, alpha: float) -> MeshInstance3D:
	# Additive by default; piece 15 FireCore switches its material to mix.
	# Piece 17: one unit sphere mesh is shared; the node scale carries the radius.
	var mesh := MeshInstance3D.new()
	mesh.mesh = _shared_sphere()
	mesh.scale = Vector3.ONE * radius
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


static func _ramp_texture(gradient: Gradient) -> GradientTexture1D:
	var texture := GradientTexture1D.new()
	texture.gradient = gradient
	texture.width = 128
	return texture


static func _curve_texture(curve: Curve) -> CurveTexture:
	var texture := CurveTexture.new()
	texture.curve = curve
	return texture


static func _mat_tint_or_default(mat: int, r: float, g: float, b: float) -> Color:
	if mat > 0 and mat < VoxelMaterials.COUNT:
		return material_tint(mat)
	return Color(r, g, b)


## Piece 14: closer, more opaque charcoal smoke for blast cores. It blocks
## the bright fire behind it instead of letting light leak through as pale grey.
static func _smoke_material_or_create() -> ShaderMaterial:
	if _smoke_material != null:
		return _smoke_material
	var mat := ShaderMaterial.new()
	mat.shader = SMOKE_SHADER
	mat.set_shader_parameter("noise_tex", _noise_texture())
	# Piece 15: smoke sits a short way off the wall face; a 0.7 m depth fade
	# reaches full alpha there instead of being eaten by a 2.4 m ramp.
	mat.set_shader_parameter("softness", 0.7)
	mat.set_shader_parameter("erode", 0.58)
	mat.set_shader_parameter("warm", 0.22)
	mat.set_shader_parameter("billboard", true)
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
	mat.set_shader_parameter("heat", 0.72)
	mat.set_shader_parameter("billboard", true)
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
	var image := noise.get_seamless_image(128, 128, false, false, 0.1, true)
	image.convert(Image.FORMAT_RGBA8)
	_noise_tex = ImageTexture.create_from_image(image)
	return _noise_tex


## The heat of the fireball over its life: white flash, yellow, orange, deep
## red, then grey smoke.
static func _fire_ramp(hot: Color, deep: Color) -> Texture2D:
	var gradient := Gradient.new()
	# Piece 15: deep orange from the first frame (no pale cream start), so the
	# 0.2 s fireball stays heat orange on ULTRA.
	gradient.offsets = PackedFloat32Array([0.0, 0.06, 0.22, 0.48, 0.70, 0.88, 1.0])
	gradient.colors = PackedColorArray([
		Color(1.0, 0.38, 0.07, 0.0),
		Color(1.0, 0.52, 0.10, 0.72),
		Color(1.0, 0.40, 0.06, 0.86),
		Color(minf(1.0, hot.r * 0.96), minf(1.0, hot.g * 0.74), hot.b * 0.32, 0.88),
		Color(minf(1.0, deep.r * 1.10), minf(1.0, deep.g * 0.92), deep.b * 0.66, 0.76),
		Color(0.24, 0.20, 0.18, 0.28),
		Color(0.15, 0.13, 0.12, 0.0),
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
