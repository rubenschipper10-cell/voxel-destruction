extends Node3D

## Game root: mouse capture, pause handling and HUD wiring.

const AMBIENT_FX := preload("res://scripts/fx/ambient_fx.gd")

@onready var world: VoxelWorld = $VoxelWorld
@onready var hud: HUD = $HUD
@onready var player: Player = $Player
@onready var updater: Updater = $Updater
@onready var props: PropManager = $Props
@onready var debris: Node = $Debris
@onready var fire: Node = $Fire
@onready var collapse: Node = $Collapse

var _paused := false
var _goal_t := 0.0
var _start_origin := Vector3.ZERO
var _start_yaw := 0.0
var _resetting := false
var _ambient: Node3D


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	GameSettings.ensure_loaded()
	GameSettings.apply_window()
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_start_origin = player.global_position
	_start_yaw = player.global_rotation.y
	world.cells_destroyed.connect(_on_cells_destroyed)
	hud.set_destroyed(0)
	hud.set_paused(false)
	hud.reset_pressed.connect(reset_map)
	player.flying_changed.connect(hud.set_flying)
	_ambient = AMBIENT_FX.new() as Node3D
	if _ambient != null:
		_ambient.name = "AmbientFX"
		add_child(_ambient)
	_updater_wiring()
	# Build the shared particle materials and the emitter pool while the map
	# loads, so the first blast or collapse does not pay for them.
	BlastFX.warm_up(get_tree())
	FXUtil.warm_up(get_tree())
	NukeFX.warm_up()
	# Piece 10: calibrate once at load so the nuke can drop secondary FX on a
	# slow host. frame_budget_test calibrates again before every measured run.
	var cal := FrameProfiler.calibrate()
	print("HOST_CALIBRATION: min=%.2fms median=%.2fms max=%.2fms slow=%s" % [
		float(cal["min_ms"]), float(cal["median_ms"]), float(cal["max_ms"]), str(FrameProfiler.host_slow()),
	])
	_update_goal()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		_set_paused(not _paused)
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("reset_map"):
		reset_map()
		get_viewport().set_input_as_handled()
		return
	if _paused and event is InputEventMouseButton and event.pressed:
		_set_paused(false)
		get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		if not _paused:
			_set_paused(true)


func _set_paused(value: bool) -> void:
	_paused = value
	get_tree().paused = value
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if value else Input.MOUSE_MODE_CAPTURED
	hud.set_paused(value)


func _process(delta: float) -> void:
	_goal_t += delta
	if _goal_t < 0.4:
		return
	_goal_t = 0.0
	_update_goal()


func _update_goal() -> void:
	if props == null:
		return
	var done := props.fuel_destroyed()
	if debris != null:
		done += int(debris.call("barrel_explosions"))
	hud.set_goal(world.destroy_percent(), done, props.fuel_total())


func _on_cells_destroyed(total: int) -> void:
	hud.set_destroyed(total)
	hud.set_goal(world.destroy_percent(), props.fuel_destroyed() if props != null else 0, props.fuel_total() if props != null else 0)


## Puts the whole map back without a scene reload: every cell, every prop,
## no debris, no fire, the goal at 0 and the player at the start.
func reset_map() -> void:
	if _resetting:
		return
	_resetting = true
	var started := Time.get_ticks_usec()
	# Nothing that can damage the map may live through a reset: a rocket in
	# flight, a nuke still going off, a grenade or an unspent C4 charge.
	for node in get_tree().get_nodes_in_group("reset_clear"):
		if is_instance_valid(node):
			node.queue_free()
	if collapse != null:
		collapse.call("clear")
	world.reset_map()
	if debris != null:
		debris.call("reset_all")
	if props != null:
		props.call("reset_all")
	if fire != null:
		fire.call("reset")
	FXUtil.clear_transient(get_tree())
	player.reset_to(_start_origin, _start_yaw)
	if _ambient != null and _ambient.has_method("reset_fx"):
		_ambient.call("reset_fx")
	hud.set_destroyed(0)
	hud.set_goal(0.0, 0, props.fuel_total() if props != null else 0)
	_goal_t = 0.0
	_resetting = false
	print("reset: map back in %.1f ms" % (float(Time.get_ticks_usec() - started) / 1000.0))


func _updater_wiring() -> void:
	if updater == null:
		return
	updater.update_found.connect(hud.on_update_found)
	updater.update_none.connect(hud.on_update_none)
	updater.failed.connect(hud.on_update_failed)
	updater.progress.connect(hud.on_update_progress)
	hud.check_updates_pressed.connect(updater.check_manual)
	hud.update_pressed.connect(updater.start_update)
	updater.report_last_result()
