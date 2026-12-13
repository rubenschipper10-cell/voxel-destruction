class_name GameSettings
extends RefCounted

## Graphics settings, saved between runs in user://settings.cfg.

const PATH := "user://settings.cfg"
const PRESET_NAMES := ["LOW", "MEDIUM", "HIGH", "ULTRA"]
const RESOLUTIONS := [
	Vector2i(1280, 720),
	Vector2i(1600, 900),
	Vector2i(1920, 1080),
	Vector2i(2560, 1440),
]

static var preset := 1
static var window_mode := 0
static var resolution := Vector2i(1920, 1080)
## Screen shake strength, 0 to 100. 0 is off. 25 is the default: a hard cut
## from what the game used before, so explosions never fight the mouse.
static var shake := 25
static var loaded := false


static func ensure_loaded() -> void:
	if loaded:
		return
	load_settings()


static func load_settings() -> void:
	loaded = true
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return
	preset = clampi(int(cfg.get_value("graphics", "preset", 1)), 0, 3)
	window_mode = clampi(int(cfg.get_value("graphics", "window_mode", 0)), 0, 2)
	var res: Variant = cfg.get_value("graphics", "resolution", Vector2i(1920, 1080))
	if res is Vector2i:
		resolution = res
	shake = clampi(int(cfg.get_value("graphics", "shake", 25)), 0, 100)


static func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("graphics", "preset", preset)
	cfg.set_value("graphics", "window_mode", window_mode)
	cfg.set_value("graphics", "resolution", resolution)
	cfg.set_value("graphics", "shake", shake)
	cfg.save(PATH)


static func set_preset(value: int, tree: SceneTree) -> void:
	preset = clampi(value, 0, 3)
	save_settings()
	apply_preset(tree)


static func set_shake(value: int) -> void:
	shake = clampi(value, 0, 100)
	save_settings()


static func set_window(mode: int, res: Vector2i) -> void:
	window_mode = clampi(mode, 0, 2)
	resolution = res
	save_settings()
	apply_window()


static func apply_preset(tree: SceneTree) -> void:
	if tree == null:
		return
	for node in tree.get_nodes_in_group("lighting"):
		if node.has_method("apply_preset"):
			node.apply_preset(preset)
	BlastFX.quality = preset


static func apply_window() -> void:
	if DisplayServer.get_name() == "headless":
		return
	match window_mode:
		0:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		1:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
			DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, true)
		_:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
			DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, false)
	DisplayServer.window_set_size(resolution)
