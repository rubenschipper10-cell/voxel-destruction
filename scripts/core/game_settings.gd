class_name GameSettings
extends RefCounted

## Graphics settings, saved between runs in user://settings.cfg.

const PATH := "user://settings.cfg"
const PRESET_NAMES := ["LOW", "MEDIUM", "HIGH", "ULTRA"]
const SLOW_MIN := 0.1
const SLOW_MAX := 0.9
const SLOW_DEFAULT := 0.25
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
## World speed while the slow motion key is held: 1.0 is normal, 0.25 is a
## quarter speed. Saved between runs with the other settings.
static var slow_motion := SLOW_DEFAULT
## Reflections: screen-space reflections and sky reflected light on wet road,
## glass and metal. Off removes reflected surfaces (the Android port starts
## with it off). Saved between runs with the other settings.
static var reflections := true
static var loaded := false


static func ensure_loaded() -> void:
	if loaded:
		return
	load_settings()


## Default for the Reflections option: off on Android and other mobile builds,
## on for desktop.
static func default_reflections() -> bool:
	return not OS.has_feature("mobile") and not OS.has_feature("android")


static func load_settings() -> void:
	loaded = true
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		slow_motion = SLOW_DEFAULT
		reflections = default_reflections()
		return
	preset = clampi(int(cfg.get_value("graphics", "preset", 1)), 0, 3)
	window_mode = clampi(int(cfg.get_value("graphics", "window_mode", 0)), 0, 2)
	var res: Variant = cfg.get_value("graphics", "resolution", Vector2i(1920, 1080))
	if res is Vector2i:
		resolution = res
	shake = clampi(int(cfg.get_value("graphics", "shake", 25)), 0, 100)
	var refl: Variant = cfg.get_value("graphics", "reflections", default_reflections())
	reflections = bool(refl) if refl is bool or refl is int else default_reflections()
	var slow: Variant = cfg.get_value("gameplay", "slow_motion", SLOW_DEFAULT)
	if slow is float or slow is int:
		slow_motion = clampf(float(slow), SLOW_MIN, SLOW_MAX)
	else:
		slow_motion = SLOW_DEFAULT


static func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("graphics", "preset", preset)
	cfg.set_value("graphics", "window_mode", window_mode)
	cfg.set_value("graphics", "resolution", resolution)
	cfg.set_value("graphics", "shake", shake)
	cfg.set_value("graphics", "reflections", reflections)
	cfg.set_value("gameplay", "slow_motion", slow_motion)
	cfg.save(PATH)


static func set_preset(value: int, tree: SceneTree) -> void:
	preset = clampi(value, 0, 3)
	save_settings()
	apply_preset(tree)


static func set_shake(value: int) -> void:
	shake = clampi(value, 0, 100)
	save_settings()


## Turns reflected surfaces on or off and applies the current preset at once.
static func set_reflections(value: bool, tree: SceneTree) -> void:
	reflections = value
	save_settings()
	apply_preset(tree)


static func set_slow_motion(value: float) -> void:
	slow_motion = clampf(value, SLOW_MIN, SLOW_MAX)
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
