extends SceneTree

## Piece 23 smoke cost probe. Renders 200 smoke puffs in a clean 960x540
## Vulkan frame twice: the layered 3-quad stack (current make_puffs) and a
## single-card quad with the same material and particle count. Reports the
## measured draw calls, primitives and frame wall time for each.

var _cam: Camera3D
var _holder: Node3D
var _started := false

func _initialize() -> void:
	GameSettings.preset = 1
	GameSettings.resolution = Vector2i(960, 540)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(960, 540))
	root.size = Vector2i(960, 540)
	root.content_scale_size = Vector2i(960, 540)
	root.content_scale_factor = 1.0
	BlastFX.quality = 1
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.02, 0.02, 0.025)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.05, 0.05, 0.05)
	var we := WorldEnvironment.new()
	we.environment = env
	root.add_child(we)
	_cam = Camera3D.new()
	_cam.fov = 70.0
	root.add_child(_cam)
	_cam.position = Vector3(0.0, 4.0, 10.0)
	_cam.look_at(Vector3(0.0, 4.0, 0.0), Vector3.UP)
	_cam.current = true
	_holder = Node3D.new()
	root.add_child(_holder)

func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true
	_run()
	return false

func _frames(n: int) -> void:
	for _i in n:
		await process_frame

func _measure(label: String, mode: String, amount: int) -> void:
	var em := BlastFX.make_puffs(amount, 8.0, 1.25, false, 1.0, 1.0)
	var p := em.process_material as ParticleProcessMaterial
	p.emission_sphere_radius = 3.2
	p.direction = Vector3.UP
	p.spread = 180.0
	p.initial_velocity_min = 0.05
	p.initial_velocity_max = 0.25
	p.gravity = Vector3.ZERO
	p.scale_min = 1.0
	p.scale_max = 1.0
	if mode == "single":
		var quad := QuadMesh.new()
		quad.size = Vector2.ONE * 1.25
		quad.material = BlastFX.smoke_material()
		em.draw_pass_1 = quad
	BlastFX.apply_ramp(em, _ramp())
	em.one_shot = false
	em.explosiveness = 0.0
	em.preprocess = 6.0
	em.lifetime = 30.0
	em.amount = amount
	_holder.add_child(em)
	em.position = Vector3(0.0, 4.0, 0.0)
	em.emitting = true
	await _frames(8)
	await RenderingServer.frame_post_draw
	var t0 := Time.get_ticks_usec()
	var draws := 8
	for _i in draws:
		await RenderingServer.frame_post_draw
	var ms := float(Time.get_ticks_usec() - t0) / 1000.0 / float(draws)
	var dc := int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	var prim := int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
	var obj := int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME))
	print("SMOKE_COST mode=%s label=%s amount=%d draw_calls=%d primitives=%d objects=%d frame_ms=%.3f" % [mode, label, amount, dc, prim, obj, ms])
	_holder.remove_child(em)
	em.queue_free()
	await _frames(3)

func _ramp() -> Texture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.08, 0.5, 0.85, 1.0])
	g.colors = PackedColorArray([
		Color(0.05, 0.05, 0.05, 0.0),
		Color(0.08, 0.075, 0.07, 0.9),
		Color(0.09, 0.085, 0.08, 0.82),
		Color(0.14, 0.13, 0.12, 0.42),
		Color(0.3, 0.28, 0.25, 0.0),
	])
	var tex := GradientTexture1D.new()
	tex.gradient = g
	tex.width = 128
	return tex

func _run() -> void:
	await _frames(5)
	await RenderingServer.frame_post_draw
	var base_dc := int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	print("SMOKE_COST baseline draw_calls=%d" % base_dc)
	await _measure("layered_200", "layered", 200)
	await _measure("single_200", "single", 200)
	await _measure("layered_1", "layered", 1)
	await _measure("single_1", "single", 1)
	quit(0)
