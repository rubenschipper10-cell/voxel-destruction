extends SceneTree

## Piece 13 look check. Renders real frames (X11 + Vulkan/llvmpipe) at all four
## presets into build/look_<PRESET>_<shot>.png.
##
## Run under a display with a fixed 30 Hz step so each rendered frame is
## exactly 1/30 s of simulation, even when llvmpipe is slow:
##   godot --fixed-fps 30 --rendering-driver vulkan --windowed \
##     --resolution 960x540 --path . --script res://tools/capture.gd \
##     -- --preset low|medium|high|ultra|all [--shot <name>]
##
## Shots: rocket_0, rocket_02, rocket_05, rocket_10 (rocket wall hit at 0, 0.2,
## 0.5 and 1.0 s), hammer (hit + 0.05 s), collapse (wall collapse dust cloud),
## nuke_03, nuke_10, nuke_25 (nuke cloud at 0.3, 1.0 and 2.5 s).
## --shot accepts one shot or a comma list; the default is all nine.

const START_POS := Vector3(18.0, 1.3, 8.0)
const START_YAW := PI
const HAMMER_SPOT := Vector3(19.0, 1.3, 16.3)
const ROCKET_SPOT := Vector3(22.0, 1.3, 12.0)
const NUKE_SPOT := Vector3(52.0, 1.3, 52.0)
const P13_SHOTS := ["rocket_0", "rocket_02", "rocket_05", "rocket_10", "hammer",
	"collapse", "nuke_03", "nuke_10", "nuke_25"]
const FRAME_HZ := 30

var _main: Node
var _player: CharacterBody3D
var _weapons: Node3D
var _world: VoxelWorld
var _debris: Node
var _collapse: Node
var _started := false
var _presets: Array[int] = [0, 1, 2, 3]
var _wanted: Array[String] = []
var _prefix := "look"
var _res := Vector2i(960, 540)


func _initialize() -> void:
	_parse_args()
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	current_scene = _main
	GameSettings.resolution = _res
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(_res)
	root.size = _res
	root.content_scale_size = _res
	root.content_scale_factor = 1.0
	Engine.max_physics_steps_per_frame = 8


func _parse_args() -> void:
	var wanted := "all"
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		if String(args[i]) == "--preset" and i + 1 < args.size():
			wanted = String(args[i + 1]).to_lower()
			i += 2
			continue
		if String(args[i]) == "--prefix" and i + 1 < args.size():
			_prefix = String(args[i + 1])
			i += 2
			continue
		if String(args[i]) == "--res" and i + 1 < args.size():
			var wh := String(args[i + 1]).to_lower().split("x")
			if wh.size() == 2:
				_res = Vector2i(int(wh[0]), int(wh[1]))
			i += 2
			continue
		if String(args[i]) == "--shot" and i + 1 < args.size():
			for name in String(args[i + 1]).to_lower().split(","):
				if not name.strip_edges().is_empty():
					_wanted.append(name.strip_edges())
			i += 2
			continue
		i += 1
	if _wanted.is_empty() or _wanted.has("all"):
		for name in P13_SHOTS:
			_wanted.append(String(name))
	if wanted == "low" or wanted == "0":
		_presets = [0]
	elif wanted == "medium" or wanted == "1":
		_presets = [1]
	elif wanted == "high" or wanted == "2":
		_presets = [2]
	elif wanted == "ultra" or wanted == "3":
		_presets = [3]


func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true
	_run()
	return false


func _tag(preset: int) -> String:
	return ["LOW", "MEDIUM", "HIGH", "ULTRA"][clampi(preset, 0, 3)]


func _has(shot: String) -> bool:
	return _wanted.has(shot)


func _run() -> void:
	_player = _main.get_node("Player") as CharacterBody3D
	_weapons = _player.get_node("Head/Camera/Weapons") as Node3D
	_world = _main.get_node("VoxelWorld") as VoxelWorld
	_debris = _main.get_node("Debris")
	_collapse = _main.get_node("Collapse")
	root.disable_3d = true
	await _step(2)
	_apply_window_size()
	await _step(2)
	print("CAPTURE: display=%s renderer=%s size=%s tex=%s" % [
		DisplayServer.get_name(), RenderingServer.get_video_adapter_name(),
		str(DisplayServer.window_get_size()), str(root.get_texture().get_size()),
	])
	var texture := root.get_texture()
	if DisplayServer.get_name() == "headless" or texture == null:
		print("CAPTURE: FAIL no viewport texture (headless renderer)")
		quit(0)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://build"))
	GameSettings.shake = 0
	FrameProfiler.slow_host = false
	Engine.time_scale = 1.0
	for preset in _presets:
		var tag := _tag(preset)
		GameSettings.preset = preset
		GameSettings.apply_preset(self)
		_main.call("reset_map")
		await _step(4)
		if _has("hammer"):
			await _shot_hammer(tag)
		if _has("rocket_0") or _has("rocket_02") or _has("rocket_05") or _has("rocket_10"):
			await _shot_rocket(tag)
		if _has("collapse"):
			await _shot_collapse(tag)
		if _has("nuke_03") or _has("nuke_10") or _has("nuke_25"):
			await _shot_nuke(tag)
	print("CAPTURE_DONE")
	quit(0)


func _apply_window_size() -> void:
	GameSettings.resolution = _res
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(_res)
	root.size = _res
	root.content_scale_size = _res
	root.content_scale_factor = 1.0


func _reset_view(pos: Vector3, yaw: float, pitch := 0.0) -> void:
	_main.call("reset_map")
	GameSettings.apply_preset(self)
	_teleport(pos, yaw, pitch)
	await _step(3)


func _shot_hammer(tag: String) -> void:
	await _reset_view(HAMMER_SPOT, PI)
	_weapons.call("set_active", 0)
	await _step(20)
	var before := _world.destroyed_total
	_weapons.call("fire")
	var guard := 0
	while _world.destroyed_total <= before and guard < 30:
		await _step(1)
		guard += 1
	await _step(2)
	await _capture(tag, "hammer")


func _shot_rocket(tag: String) -> void:
	await _reset_view(ROCKET_SPOT, PI)
	_weapons.call("set_active", 1)
	await _step(24)
	var before := _world.destroyed_total
	_weapons.call("fire")
	var guard := 0
	while _world.destroyed_total <= before and guard < 180:
		await _step(1)
		guard += 1
	if guard >= 180:
		print("CAPTURE: WARN %s rocket did not hit" % tag)
	if _has("rocket_0"):
		await _capture(tag, "rocket_0")
	if _has("rocket_02"):
		await _step(int(round(0.2 * FRAME_HZ)))
		await _capture(tag, "rocket_02")
	if _has("rocket_05"):
		await _step(int(round(0.3 * FRAME_HZ)))
		await _capture(tag, "rocket_05")
	if _has("rocket_10"):
		await _step(int(round(0.5 * FRAME_HZ)))
		await _capture(tag, "rocket_10")


func _shot_collapse(tag: String) -> void:
	await _reset_view(START_POS, START_YAW)
	_weapons.call("set_active", 1)
	await _step(12)
	var space: PhysicsDirectSpaceState3D = _player.get_world_3d().direct_space_state
	# Aim at a solid wall bay left of the door, so the cut fails the wall above.
	var from := Vector3(14.5, 1.6, 9.0)
	var query := PhysicsRayQueryParameters3D.create(from, from + Vector3(0.0, 0.0, 30.0), 1)
	var hit: Dictionary = space.intersect_ray(query)
	if hit.is_empty():
		print("CAPTURE: WARN %s collapse wall ray missed" % tag)
		return
	var point: Vector3 = hit["position"]
	var dust_before := int(_collapse.call("dust_calls"))
	_world.destroy_sphere(Vector3(point.x, 1.5, point.z + 0.15), 2.6)
	var guard := 0
	while int(_collapse.call("dust_calls")) <= dust_before and guard < 120:
		await _step(1)
		guard += 1
	await _step(int(round(0.8 * FRAME_HZ)))
	await _capture(tag, "collapse")


func _shot_nuke(tag: String) -> void:
	await _reset_view(NUKE_SPOT, PI)
	_weapons.call("set_active", 3)
	await _step(24)
	_weapons.call("fire")
	var strike := get_first_node_in_group("nuke_strike") as Node3D
	var root_fx: Node = null
	var guard := 0
	while root_fx == null and guard < 60:
		await _step(1)
		guard += 1
		if strike == null:
			strike = get_first_node_in_group("nuke_strike") as Node3D
		if strike != null:
			_frame_nuke(strike.global_position, PI)
		root_fx = _main.find_child("NukeFX", true, false)
	if strike != null:
		_frame_nuke(strike.global_position, PI)
	if root_fx == null:
		print("CAPTURE: WARN %s nuke fx not found" % tag)
		return
	if _has("nuke_03"):
		await _step(8)
		await _capture(tag, "nuke_03")
	if _has("nuke_10"):
		await _step(21)
		await _capture(tag, "nuke_10")
	if _has("nuke_25"):
		await _step(45)
		await _capture(tag, "nuke_25")


## Places the player 42 m south-east of the nuke centre and pitches the camera
## up to hold the whole stem and cap in frame.
func _frame_nuke(center: Vector3, _yaw: float) -> void:
	var offset := Vector3(cos(PI / 3.0), 0.0, sin(PI / 3.0)) * 42.0
	var cam_pos := Vector3(center.x + offset.x, 1.3, center.z + offset.z)
	var eye := cam_pos + Vector3(0.0, 1.65, 0.0)
	var target := center + Vector3.UP * 24.0
	var dx := target.x - eye.x
	var dz := target.z - eye.z
	var horiz := sqrt(dx * dx + dz * dz)
	var new_yaw := atan2(-dx, -dz)
	var pitch := atan2(target.y - eye.y, maxf(horiz, 0.1))
	_teleport(cam_pos, new_yaw, pitch)


func _teleport(pos: Vector3, yaw: float, pitch: float) -> void:
	_player.global_position = pos
	_player.velocity = Vector3.ZERO
	_player.rotation = Vector3(0.0, yaw, 0.0)
	_player.set("_pitch", pitch)


func _step(count: int) -> void:
	# Piece 20: skip 3D drawing during simulation waits. llvmpipe spent most of
	# the capture time on frames that are never saved.
	root.disable_3d = true
	for _i in count:
		await process_frame


func _capture(tag: String, shot: String) -> void:
	Engine.time_scale = 0.0
	root.disable_3d = false
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	var texture := root.get_texture()
	if texture == null:
		print("CAPTURE: FAIL %s %s no viewport texture" % [tag, shot])
		root.disable_3d = true
		Engine.time_scale = 1.0
		return
	var image := texture.get_image()
	if image == null or image.is_empty():
		print("CAPTURE: FAIL %s %s empty image" % [tag, shot])
		root.disable_3d = true
		Engine.time_scale = 1.0
		return
	var path := "res://build/%s_%s_%s.png" % [_prefix, tag, shot]
	var err := image.save_png(path)
	print("CAPTURE: shot=%s preset=%s %dx%d -> %s (%d)" % [
		shot, tag, image.get_width(), image.get_height(), path, err,
	])
	root.disable_3d = true
	Engine.time_scale = 1.0
