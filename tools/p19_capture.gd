extends SceneTree

## Piece 19 look capture: barrel chain at 0.2/0.6/1.5 s, car chain, fire to
## barrel, plus the piece 18 wall collapse camera for pixel comparison.
## Run: godot --fixed-fps 30 --rendering-driver vulkan --windowed \
##   --resolution 960x540 --path . --script res://tools/p19_capture.gd \
##   -- --preset medium [--outdir build/p19_look] [--shot barrel|car|fire|wall|all]

const FRAME_HZ := 30
const BARREL_Y := 1.552
const CAR_Y := 1.577
const WALL_FROM := Vector3(14.5, 1.6, 9.0)
const WALL_DIR := Vector3(0.0, 0.0, 30.0)
const CUT_RADIUS := 2.6
const CUT_Y := 3.4
const CHAIN_TIMES := [0.2, 0.6, 1.5]
const WALL_TIMES := [0.5, 1.0, 2.0, 4.0]

var _main: Node
var _player: CharacterBody3D
var _weapons: Node3D
var _world: VoxelWorld
var _debris: Node
var _props: PropManager
var _fire: Node
var _tag := "MEDIUM"
var _outdir := "build/p19_look"
var _shot := "all"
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
	_props = _main.get_node("Props") as PropManager
	_fire = _main.get_node("Fire")
	GameSettings.shake = 0
	FrameProfiler.slow_host = false
	Engine.time_scale = 1.0
	GameSettings.apply_preset(self)
	var abs_dir := ProjectSettings.globalize_path("res://" + _outdir)
	DirAccess.make_dir_recursive_absolute(abs_dir)
	if _shot == "barrel" or _shot == "all":
		await _shot_barrel()
	if _shot == "car" or _shot == "all":
		await _shot_car()
	if _shot == "fire" or _shot == "all":
		await _shot_fire()
	if _shot == "wall" or _shot == "all":
		await _shot_wall()
	print("P19_CAPTURE_DONE")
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


func _aim_at(target: Vector3) -> void:
	await _step(1)
	var cam := _player.get_node("Head/Camera") as Camera3D
	var eye := cam.global_position
	var dir := target - eye
	var horiz := sqrt(dir.x * dir.x + dir.z * dir.z)
	_player.rotation = Vector3(0.0, atan2(-dir.x, -dir.z), 0.0)
	_player.set("_pitch", atan2(dir.y, maxf(horiz, 0.1)))
	await _step(2)


func _props_of(kind: String) -> Array[PropBody]:
	var out: Array[PropBody] = []
	for node in get_nodes_in_group("prop"):
		var prop := node as PropBody
		if prop != null and is_instance_valid(prop) and not prop.dead and prop.kind == kind:
			out.append(prop)
	out.sort_custom(func(a: PropBody, b: PropBody) -> bool:
		if absf(a.global_position.x - b.global_position.x) > 0.01:
			return a.global_position.x < b.global_position.x
		return a.global_position.z < b.global_position.z)
	return out


func _move_prop(prop: PropBody, pos: Vector3) -> void:
	prop.global_position = pos
	prop.linear_velocity = Vector3.ZERO
	prop.angular_velocity = Vector3.ZERO
	prop.freeze = true
	prop.sleeping = true


func _spot_clear(xz: Vector2, y := 1.4) -> bool:
	if _world.cell_material_at(Vector3(xz.x, y, xz.y)) != 0:
		return false
	return _world.cell_material_at(Vector3(xz.x, y - 0.55, xz.y)) != 0


func _line_clear(a: Vector2, b: Vector2) -> bool:
	var d := b - a
	var dist := d.length()
	if dist < 0.5:
		return true
	var steps := int(ceil(dist / 0.25))
	for i in range(2, steps - 1):
		var p := a.lerp(b, float(i) / float(steps))
		if _world.cell_material_at(Vector3(p.x, 1.4, p.y)) != 0:
			return false
	return true


func _find_material(center: Vector3, radius: float, mat: int) -> Vector3i:
	var r := int(ceil(radius / 0.5))
	var c := Vector3i(int(floor(center.x / 0.5)), int(floor(center.y / 0.5)), int(floor(center.z / 0.5)))
	for dy in range(-r, r + 1):
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var cell := Vector3i(c.x + dx, c.y + dy, c.z + dz)
				if _world.cell_material(cell.x, cell.y, cell.z) == mat:
					return cell
	return Vector3i(-1, -1, -1)


func _wait_dead(kind: String, max_frames: int) -> int:
	for f in max_frames:
		await _step(1)
		if int(_props.call("dead_count_of", kind)) >= 1:
			return f
	return max_frames


func _chain_captures(prefix: String) -> void:
	var elapsed := 0
	for t in CHAIN_TIMES:
		var want := int(round(float(t) * FRAME_HZ))
		await _step(maxi(0, want - elapsed))
		elapsed = want
		await _capture("%s_%s.png" % [prefix, _fmt_time(float(t))])


func _shot_barrel() -> void:
	await _reset_view(Vector3(67.0, 1.3, 0.2))
	var barrels := _props_of("barrel")
	if barrels.size() < 5:
		return
	for i in 5:
		_move_prop(barrels[i], Vector3(63.0 + float(i) * 2.0, BARREL_Y, 6.0))
	await _aim_at(Vector3(67.0, 1.5, 6.0))
	await _step(6)
	await _capture("ref_%s_barrel.png" % _tag)
	_props.call("damage", barrels[0].global_position, 0.8, 1.0)
	await _wait_dead("barrel", 180)
	await _chain_captures("%s_barrel" % _tag)


func _shot_car() -> void:
	await _reset_view(Vector3(65.5, 1.3, 0.2))
	var cars := _props_of("car")
	var barrels := _props_of("barrel")
	if cars.size() < 2 or barrels.size() < 1:
		return
	_move_prop(cars[0], Vector3(64.0, CAR_Y, 6.0))
	_move_prop(cars[1], Vector3(68.5, CAR_Y, 6.0))
	_move_prop(barrels[0], Vector3(63.0, BARREL_Y, 9.0))
	await _aim_at(Vector3(65.5, 1.4, 6.8))
	await _step(6)
	await _capture("ref_%s_car.png" % _tag)
	_props.call("damage", cars[0].global_position, 0.8, 1.0)
	await _wait_dead("car", 200)
	await _chain_captures("%s_car" % _tag)


func _shot_fire() -> void:
	await _reset_view(Vector3(13.5, 1.3, 46.0))
	var wood := _find_material(Vector3(9.0, 2.0, 46.0), 4.0, VoxelMaterials.WOOD)
	var barrels := _props_of("barrel")
	if wood.x < 0 or barrels.is_empty():
		return
	var wc := Vector3((wood.x + 0.5) * 0.5, (wood.y + 0.5) * 0.5, (wood.z + 0.5) * 0.5)
	var spot := Vector2(wc.x, wc.z)
	var found := false
	for k in 16:
		var ang := TAU * float(k) / 16.0
		var cand := Vector2(wc.x + cos(ang) * 1.7, wc.z + sin(ang) * 1.7)
		if _spot_clear(cand) and _line_clear(Vector2(wc.x, wc.z), cand):
			spot = cand
			found = true
			break
	if not found:
		return
	_move_prop(barrels[0], Vector3(spot.x, BARREL_Y, spot.y))
	# Piece 20: put the camera where the wall no longer blocks the line to
	# both the burning wood and the barrel. Try a ring of clear street spots.
	var cam_spot := Vector2(wc.x + 4.2, wc.z - 1.0)
	var cam_found := false
	for radius in [4.6, 5.8, 3.8, 6.8]:
		for k in 24:
			var ang := TAU * float(k) / 24.0
			var cand := Vector2(wc.x + cos(ang) * float(radius), wc.z + sin(ang) * float(radius))
			if _spot_clear(cand) and _line_clear(cand, Vector2(wc.x, wc.z)) and _line_clear(cand, spot):
				cam_spot = cand
				cam_found = true
				break
		if cam_found:
			break
	_player.global_position = Vector3(cam_spot.x, 1.3, cam_spot.y)
	_player.velocity = Vector3.ZERO
	_player.rotation = Vector3.ZERO
	_player.set("_pitch", 0.0)
	# Frame the wood and the barrel together so both read in the still.
	await _aim_at((wc + Vector3(spot.x, BARREL_Y, spot.y)) * 0.5 + Vector3(0.0, 0.4, 0.0))
	await _step(6)
	await _capture("ref_%s_fire.png" % _tag)
	_fire.call("ignite_cell", wood.x, wood.y, wood.z)
	# The fire takes a probe tick, then the barrel fuse, then the blast.
	for _f in 240:
		await _step(1)
		if int(_props.call("dead_count_of", "barrel")) >= 1:
			break
	await _chain_captures("%s_fire" % _tag)


func _wall_hit() -> Dictionary:
	var space := _player.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(WALL_FROM, WALL_FROM + WALL_DIR, 1)
	var hit: Dictionary = space.intersect_ray(query)
	if hit.is_empty():
		return {"position": Vector3(14.5, 1.4, 15.5)}
	return hit


func _shot_wall() -> void:
	await _reset_view(Vector3(14.5, 1.3, 9.0))
	_weapons.call("set_active", 1)
	await _step(12)
	var hit := _wall_hit()
	var point: Vector3 = hit["position"]
	var out_dir := WALL_FROM - point
	out_dir.y = 0.0
	out_dir = out_dir.normalized() if out_dir.length_squared() > 0.001 else Vector3(0.0, 0.0, -1.0)
	var anchor := Vector3(point.x, 1.0, point.z) + out_dir * 0.6
	_world.destroy_sphere(Vector3(point.x, CUT_Y, point.z + 0.15), CUT_RADIUS)
	await _aim_at(anchor + Vector3(0.0, 1.6, 0.0))
	var elapsed := 0
	for t in WALL_TIMES:
		var want := int(round(float(t) * FRAME_HZ))
		await _step(maxi(0, want - elapsed))
		elapsed = want
		await _capture("%s_wall_%s.png" % [_tag, _fmt_time(float(t))])


func _fmt_time(t: float) -> String:
	if is_equal_approx(t, roundf(t)):
		return str(int(roundf(t)))
	if is_equal_approx(t * 10.0, roundf(t * 10.0)):
		return "%.1f" % t
	return "%.2f" % t


func _step(count: int) -> void:
	for _i in count:
		await process_frame


func _capture(filename: String) -> void:
	Engine.time_scale = 0.0
	root.disable_3d = false
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	var texture := root.get_texture()
	if texture == null:
		print("P19_CAPTURE: FAIL no viewport texture")
		return
	var image := texture.get_image()
	if image == null or image.is_empty():
		print("P19_CAPTURE: FAIL empty image")
		return
	var path := ProjectSettings.globalize_path("res://%s/%s" % [_outdir, filename])
	var err := image.save_png(path)
	print("P19_CAPTURE: %s %dx%d -> %s (%d)" % [filename, image.get_width(), image.get_height(), path, err])
	root.disable_3d = true
	Engine.time_scale = 1.0
