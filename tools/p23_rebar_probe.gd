extends SceneTree

## Piece 23 rebar probe: fires one nuke strike on the block at (52, 60) and
## prints the rolling-window rebar stats during the collapse, so the
## proportional cap (0.5 x unique rebar cells in the window) is measured.

var _main: Node
var _player: CharacterBody3D
var _weapons: Node3D
var _world: VoxelWorld
var _started := false

func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	current_scene = _main
	GameSettings.preset = 1

func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true
	_run()
	return false

func _step(n: int) -> void:
	for _i in n:
		await process_frame

func _run() -> void:
	_player = _main.get_node("Player") as CharacterBody3D
	_weapons = _player.get_node("Head/Camera/Weapons") as Node3D
	_world = _main.get_node("VoxelWorld") as VoxelWorld
	FrameProfiler.slow_host = false
	Engine.time_scale = 1.0
	GameSettings.apply_preset(self)
	root.disable_3d = true
	await _step(2)
	_main.call("reset_map")
	GameSettings.apply_preset(self)
	_player.global_position = Vector3(52.0, 1.3, 52.0)
	_player.rotation = Vector3(0.0, PI, 0.0)
	_player.set("_pitch", 0.0)
	await _step(24)
	_weapons.call("set_active", 3)
	await _step(12)
	_weapons.call("fire")
	for f in 420:
		await process_frame
		if f % 15 == 0:
			var r: Dictionary = _world.call("rebar_stats")
			print("REBAR_PROBE f=%d solid=%d rebar=%d scope_rebar=%d cap=%d pending=%d peak=%d" % [
				f, int(r.get("region_solid", 0)), int(r.get("region_rebar", 0)),
				int(r.get("scope_rebar", 0)), int(r.get("region_cap", 0)),
				int(r.get("pending", 0)), int(r.get("peak", 0))])
	quit(0)
