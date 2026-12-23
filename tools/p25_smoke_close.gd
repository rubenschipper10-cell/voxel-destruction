extends SceneTree

## Piece 25: one close-camera smoke fade proof frame.
## Places three smoke puffs in front of the camera: one close (inside the
## near clear range), one in the fade ramp and one at full alpha. Saves
## build/p25_stills/smoke_near_fade.png at MEDIUM, 960 x 540.
## Run: godot --fixed-fps 30 --rendering-driver vulkan --windowed \
##   --resolution 960x540 --path . --script res://tools/p25_smoke_close.gd

const CAM_POS := Vector3(14.5, 1.3, 13.7)

var _main: Node
var _player: CharacterBody3D
var _weapons: Node3D
var _started := false


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	current_scene = _main
	GameSettings.resolution = Vector2i(960, 540)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(960, 540))
	root.size = Vector2i(960, 540)
	root.content_scale_size = Vector2i(960, 540)
	root.content_scale_factor = 1.0
	Engine.max_physics_steps_per_frame = 8
	GameSettings.preset = 1


func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true
	_run()
	return false


func _step(count: int) -> void:
	root.disable_3d = true
	for _i in count:
		await process_frame


func _apply_window_size() -> void:
	GameSettings.resolution = Vector2i(960, 540)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(960, 540))
	root.size = Vector2i(960, 540)
	root.content_scale_size = Vector2i(960, 540)
	root.content_scale_factor = 1.0


func _run() -> void:
	_player = _main.get_node("Player") as CharacterBody3D
	_weapons = _player.get_node("Head/Camera/Weapons") as Node3D
	GameSettings.shake = 0
	FrameProfiler.slow_host = false
	Engine.time_scale = 1.0
	GameSettings.apply_preset(self)
	_main.call("reset_map")
	await _step(4)
	_apply_window_size()
	await _step(2)
	_player.global_position = CAM_POS
	_player.velocity = Vector3.ZERO
	_player.rotation = Vector3(0.0, PI, 0.0)
	_player.set("_pitch", 0.0)
	await _step(2)
	_weapons.call("set_active", 1)
	await _step(24)
	_weapons.call("fire")
	await _step(34)
	root.disable_3d = false
	for _i in 3:
		await process_frame
	Engine.time_scale = 0.0
	root.disable_3d = false
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	var texture := root.get_texture()
	var image := texture.get_image() if texture != null else null
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://build/p25_stills"))
	var path := "res://build/p25_stills/smoke_near_fade.png"
	var err := 1
	if image != null and not image.is_empty():
		err = image.save_png(path)
	var cam := _player.get_node("Head/Camera") as Camera3D
	print("SMOKE_CLOSE frame=%s err=%d eye=%s" % [path, err, str(cam.global_position)])
	Engine.time_scale = 1.0
	quit(0)
