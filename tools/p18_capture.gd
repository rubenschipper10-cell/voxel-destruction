extends SceneTree

const PileMetrics = preload("res://scripts/world/pile_metrics.gd")

## Piece 18 look capture: MEDIUM wall collapse and a rocket into an old pile
## at about 0.5, 1, 2 and 4 s. Renders to build/look_<PRESET>_collapse_<t>.png
## and build/look_<PRESET>_pile_<t>.png, or to --outdir for the before set.
## Run: godot --fixed-fps 30 --rendering-driver vulkan --windowed \
##   --resolution 960x540 --path . --script res://tools/p18_capture.gd \
##   -- --preset medium [--outdir build/p18_before] [--shot wall|pile|all]

const FRAME_HZ := 30
const WALL_FROM := Vector3(14.5, 1.6, 9.0)
const WALL_DIR := Vector3(0.0, 0.0, 30.0)
const CUT_RADIUS := 2.6
const CUT_Y := 3.4
const TIMES := [0.5, 1.0, 2.0, 4.0]

var _main: Node
var _player: CharacterBody3D
var _weapons: Node3D
var _world: VoxelWorld
var _debris: Node
var _collapse: Node
var _tag := "MEDIUM"
var _outdir := "build"
var _shot := "all"
var _times: Array = [0.5, 1.0, 2.0, 4.0]
var _started := false


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var preset := 1
	var i := 0
	while i < args.size():
		if String(args[i]) == "--preset" and i + 1 < args.size():
			match String(args[i + 1]).to_lower():
				"low", "0": preset = 0
				"medium", "1": preset = 1
				"high", "2": preset = 2
				"ultra", "3": preset = 3
			i += 2
			continue
		if String(args[i]) == "--outdir" and i + 1 < args.size():
			_outdir = String(args[i + 1]).trim_prefix("res://").trim_suffix("/")
			i += 2
			continue
		if String(args[i]) == "--shot" and i + 1 < args.size():
			_shot = String(args[i + 1]).to_lower()
			i += 2
			continue
		if String(args[i]) == "--time" and i + 1 < args.size():
			_times = [float(args[i + 1])]
			i += 2
			continue
		i += 1
	_tag = ["LOW", "MEDIUM", "HIGH", "ULTRA"][preset]
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	current_scene = _main
	Engine.max_physics_steps_per_frame = 8
	GameSettings.preset = preset


func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true
	_run()
	return false


func _run() -> void:
	_player = _main.get_node("Player") as CharacterBody3D
	_weapons = _player.get_node("Head/Camera/Weapons") as Node3D
	_world = _main.get_node("VoxelWorld") as VoxelWorld
	_debris = _main.get_node("Debris")
	_collapse = _main.get_node("Collapse")
	GameSettings.shake = 0
	FrameProfiler.slow_host = false
	Engine.time_scale = 1.0
	GameSettings.apply_preset(self)
	var abs_dir := ProjectSettings.globalize_path("res://" + _outdir)
	DirAccess.make_dir_recursive_absolute(abs_dir)
	if _shot == "wall" or _shot == "all":
		await _shot_wall()
	if _shot == "pile" or _shot == "all":
		await _shot_pile()
	print("P18_CAPTURE_DONE")
	quit(0)


func _reset_view(pos: Vector3) -> void:
	root.disable_3d = true
	_main.call("reset_map")
	GameSettings.apply_preset(self)
	_player.global_position = pos
	_player.velocity = Vector3.ZERO
	_player.rotation = Vector3.ZERO
	_player.set("_pitch", 0.0)
	await _step(3)
	root.disable_3d = true


func _wall_hit() -> Dictionary:
	var space := _player.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(WALL_FROM, WALL_FROM + WALL_DIR, 1)
	var hit: Dictionary = space.intersect_ray(query)
	if hit.is_empty():
		print("P18_CAPTURE: WARN wall ray missed")
		return {"position": Vector3(14.5, 1.4, 15.5)}
	return hit


func _aim_at(target: Vector3) -> void:
	await _step(1)
	var cam := _player.get_node("Head/Camera") as Camera3D
	var eye := cam.global_position
	var dir := target - eye
	var horiz := sqrt(dir.x * dir.x + dir.z * dir.z)
	_player.rotation = Vector3(0.0, atan2(-dir.x, -dir.z), 0.0)
	_player.set("_pitch", atan2(dir.y, maxf(horiz, 0.1)))
	await _step(2)


func _cut_wall() -> Vector3:
	var hit := _wall_hit()
	var point: Vector3 = hit["position"]
	var out_dir := WALL_FROM - point
	out_dir.y = 0.0
	out_dir = out_dir.normalized() if out_dir.length_squared() > 0.001 else Vector3(0.0, 0.0, -1.0)
	var anchor := Vector3(point.x, 1.0, point.z) + out_dir * 0.6
	_world.destroy_sphere(Vector3(point.x, CUT_Y, point.z + 0.15), CUT_RADIUS)
	return anchor


func _clear_fuel_near_rocket(anchor: Vector3, shot_from: Vector3) -> void:
	# Same rule as tools/pile_test.gd: the capture shows the pile blast, not a
	# stray fuel-prop chain.
	var ab := anchor - shot_from
	for node in get_nodes_in_group("prop"):
		var prop := node as PropBody
		if prop == null or not is_instance_valid(prop) or prop.dead:
			continue
		if not (prop.fuel or prop.kind == "barrel" or prop.kind == "tanker" or prop.kind == "car"):
			continue
		var pp := prop.global_position
		var t := clampf((pp - shot_from).dot(ab) / maxf(ab.length_squared(), 0.001), 0.0, 1.0)
		var nearest := shot_from + ab * t
		if pp.distance_to(nearest) < 2.0 or pp.distance_to(anchor) < 6.5:
			prop.kill_for_map()


func _shot_wall() -> void:
	await _reset_view(Vector3(14.5, 1.3, 9.0))
	_weapons.call("set_active", 1)
	await _step(12)
	var anchor := _cut_wall()
	await _aim_at(anchor + Vector3(0.0, 1.6, 0.0))
	var elapsed := 0.0
	for t in _times:
		var want := int(round(float(t) * FRAME_HZ))
		var now := int(round(elapsed * FRAME_HZ))
		await _step(maxi(0, want - now))
		elapsed = float(t)
		await _capture("look_%s_collapse_%s.png" % [_tag, _fmt_time(float(t))])


func _shot_pile() -> void:
	await _reset_view(Vector3(14.5, 1.3, 9.0))
	_weapons.call("set_active", 1)
	await _step(12)
	await _cut_wall()
	# Let the old pile settle and merge before the rocket.
	await _step(int(round(4.5 * FRAME_HZ)))
	var old_cells := PileMetrics.cells(_debris)
	var anchor := PileMetrics.centroid(old_cells)
	var shot_from := Vector3(anchor.x, 1.3, anchor.z - 4.8)
	_clear_fuel_near_rocket(anchor, shot_from)
	_player.global_position = shot_from
	_player.velocity = Vector3.ZERO
	_player.rotation = Vector3(0.0, PI, 0.0)
	await _step(4)
	await _aim_at(anchor + Vector3(0.0, 0.8, 0.0))
	await _step(8)
	await _aim_at(anchor + Vector3(0.0, 0.8, 0.0))
	_weapons.call("fire")
	var guard := 0
	while guard < 120 and _projectile_alive():
		await _step(1)
		guard += 1
	var elapsed := 0.0
	for t in _times:
		var want := int(round(float(t) * FRAME_HZ))
		var now := int(round(elapsed * FRAME_HZ))
		await _step(maxi(0, want - now))
		elapsed = float(t)
		await _capture("look_%s_pile_%s.png" % [_tag, _fmt_time(float(t))])


func _fmt_time(t: float) -> String:
	if is_equal_approx(t, roundf(t)):
		return str(int(roundf(t)))
	if is_equal_approx(t * 10.0, roundf(t * 10.0)):
		return "%.1f" % t
	return "%.2f" % t


func _projectile_alive() -> bool:
	for node in get_nodes_in_group("reset_clear"):
		if node is VoxelProjectile:
			return true
	return false


func _step(count: int) -> void:
	for _i in count:
		await process_frame


func _capture(filename: String) -> void:
	# Render only the frame that is saved. Stepping with 3D off keeps the
	# fixed 30 Hz simulation identical and cuts software-render time a lot.
	Engine.time_scale = 0.0
	root.disable_3d = false
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	var texture := root.get_texture()
	if texture == null:
		print("P18_CAPTURE: FAIL no viewport texture")
		return
	var image := texture.get_image()
	if image == null or image.is_empty():
		print("P18_CAPTURE: FAIL empty image")
		return
	var path := ProjectSettings.globalize_path("res://%s/%s" % [_outdir, filename])
	var err := image.save_png(path)
	print("P18_CAPTURE: %s %dx%d -> %s (%d)" % [filename, image.get_width(), image.get_height(), path, err])
	root.disable_3d = true
	Engine.time_scale = 1.0
