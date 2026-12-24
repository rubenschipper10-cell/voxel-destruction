extends Node3D

## Game root: mouse capture, pause handling and HUD wiring.

const AMBIENT_FX := preload("res://scripts/fx/ambient_fx.gd")
const SHADER_WARMUP := preload("res://scripts/core/shader_warmup.gd")
## Wall seconds for the time scale to travel the full range from 1.0 to 0.0
## (so 1.0 to 0.25 takes about 0.135 s). Small enough to feel direct, long
## enough not to snap.
const SLOW_RAMP := 0.18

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
var _slow_active := false
var _slow_key_held := false
var _slow_last_usec := 0
var _slow_pitch := 1.0
var _fire_cue_t := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Engine.time_scale = 1.0
	_slow_last_usec = Time.get_ticks_usec()
	Sfx.set_slow_pitch(1.0)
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
	FireFX.warm_up()
	FXUtil.warm_up(get_tree())
	NukeFX.warm_up()
	# Draw the shared effect materials once offscreen behind the first frames
	# (headless skips this), so a real GPU does not compile them on the first
	# shot, fire or blast.
	var warm := SHADER_WARMUP.new() as Node
	if warm != null:
		warm.name = "ShaderWarmup"
		add_child(warm)
	# Piece 10: calibrate once at load so the nuke can drop secondary FX on a
	# slow host. frame_budget_test calibrates again before every measured run.
	var cal := FrameProfiler.calibrate()
	print("HOST_CALIBRATION: min=%.2fms median=%.2fms max=%.2fms slow=%s" % [
		float(cal["min_ms"]), float(cal["median_ms"]), float(cal["max_ms"]), str(FrameProfiler.host_slow()),
	])
	_update_goal()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("slow_motion"):
		if not _paused and not get_tree().paused:
			_slow_key_held = true
			_slow_last_usec = Time.get_ticks_usec()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_released("slow_motion"):
		_slow_key_held = false
		return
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
	if value:
		_cancel_slow()
	else:
		_slow_last_usec = Time.get_ticks_usec()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if value else Input.MOUSE_MODE_CAPTURED
	hud.set_paused(value)


func _exit_tree() -> void:
	Engine.time_scale = 1.0
	Sfx.set_slow_pitch(1.0)


func _process(delta: float) -> void:
	_update_slow_motion()
	# Street-detail props follow the graphics preset (cheap when unchanged).
	if props != null:
		props.sync_preset()
	# Fire follows the preset cap; a preset change clears live burning state,
	# even while paused (this node always processes, the Fire node does not).
	if fire != null:
		fire.call("sync_preset")
		_fire_cue_t = maxf(0.0, _fire_cue_t - delta)
		if _fire_cue_t <= 0.0:
			_fire_cue_t = 0.15
			hud.set_fire(int(fire.call("burning_count")), int(fire.call("pending_count")))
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
	_update_goal()


## Hold the slow motion key to slow the whole world through Engine.time_scale.
## Physics steps, destruction, debris, fire, particles, tweens and every
## SceneTreeTimer and weapon timer use that clock, so they all slow together.
## The ramp uses wall-clock time, so it has the same length at any time scale.
func _update_slow_motion() -> void:
	var now := Time.get_ticks_usec()
	var wall_dt := clampf(float(now - _slow_last_usec) / 1000000.0, 0.0, 0.05)
	_slow_last_usec = now
	var can_slow := not _paused and not get_tree().paused
	var held := can_slow and (_slow_key_held or Input.is_action_pressed("slow_motion"))
	if not held and not _slow_active and is_equal_approx(Engine.time_scale, 1.0):
		return
	var factor := clampf(GameSettings.slow_motion, GameSettings.SLOW_MIN, GameSettings.SLOW_MAX)
	var target := factor if held else 1.0
	var ts := move_toward(Engine.time_scale, target, wall_dt / SLOW_RAMP)
	Engine.time_scale = ts
	var active := held or ts < 0.999
	if active:
		hud.set_slow_motion(true, factor)
	elif _slow_active:
		hud.set_slow_motion(false, factor)
	_slow_active = active
	var want_pitch := 1.0 if ts >= 0.999 else clampf(0.55 + 0.45 * ts, 0.55, 1.0)
	if absf(want_pitch - _slow_pitch) > 0.001:
		_slow_pitch = want_pitch
		Sfx.set_slow_pitch(want_pitch)


## Back to normal speed at once: pause, Esc menu, focus loss, RESET MAP and
## the game root leaving the tree all call this, so nothing stays slowed.
func _cancel_slow() -> void:
	Engine.time_scale = 1.0
	_slow_active = false
	_slow_key_held = false
	_slow_last_usec = Time.get_ticks_usec()
	_slow_pitch = 1.0
	if hud != null and is_instance_valid(hud):
		hud.set_slow_motion(false, GameSettings.slow_motion)
	Sfx.set_slow_pitch(1.0)


## Puts the whole map back without a scene reload: every cell, every prop,
## no debris, no fire, the goal at 0 and the player at the start.
func reset_map() -> void:
	if _resetting:
		return
	_resetting = true
	_cancel_slow()
	var started := Time.get_ticks_usec()
	# Nothing that can damage the map may live through a reset: a rocket in
	# flight, a nuke still going off, a grenade or an unspent C4 charge.
	for node in get_tree().get_nodes_in_group("reset_clear"):
		if is_instance_valid(node):
			node.queue_free()
	if collapse != null:
		collapse.call("clear")
	var t_world := Time.get_ticks_usec()
	world.reset_map()
	# Collision for the spawn tiles is ready before the player is put back;
	# the other restored tiles rebuild through the budgeted chunk flush.
	world.flush_collision_near(_start_origin, 2.5)
	var t_debris := Time.get_ticks_usec()
	if debris != null:
		debris.call("reset_all")
	var t_props := Time.get_ticks_usec()
	if props != null:
		props.call("reset_all")
	var t_fire := Time.get_ticks_usec()
	if fire != null:
		fire.call("reset")
	var t_fx := Time.get_ticks_usec()
	FXUtil.clear_transient(get_tree())
	var t_player := Time.get_ticks_usec()
	player.reset_to(_start_origin, _start_yaw)
	if _ambient != null and _ambient.has_method("reset_fx"):
		_ambient.call("reset_fx")
	hud.set_destroyed(0)
	hud.set_fire(0, 0)
	hud.set_goal(0.0, 0, props.fuel_total() if props != null else 0)
	_goal_t = 0.0
	_resetting = false
	var t_end := Time.get_ticks_usec()
	print("reset: map back in %.1f ms (world=%.1f debris=%.1f props=%.1f fire=%.1f fx=%.1f player=%.1f)" % [
		float(t_end - started) / 1000.0, float(t_debris - t_world) / 1000.0,
		float(t_props - t_debris) / 1000.0, float(t_fire - t_props) / 1000.0,
		float(t_fx - t_fire) / 1000.0, float(t_player - t_fx) / 1000.0,
		float(t_end - t_player) / 1000.0,
	])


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
