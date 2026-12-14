class_name Player
extends CharacterBody3D

## First-person controller: walk, sprint, jump, mouse look, a small blast
## shake and a flying mode for the bigger city. The SHAKE setting (0 to 100)
## scales it; 0 means no shake at all.

signal flying_changed(value: bool)

const WEAPONS := preload("res://scripts/weapon/weapon_system.gd")

@export var walk_speed := 5.0
@export var sprint_speed := 8.6
@export var jump_velocity := 5.6
@export var gravity := 20.0
@export var mouse_sensitivity := 0.0022
@export var max_pitch_deg := 89.0
@export var fly_speed := 12.0
@export var fly_sprint_speed := 24.0

## Travel is in metres at the camera for a full trauma. The user setting cuts
## it again: at 0 the camera is exactly still, at 25 a big blast is a soft kick
## and at 100 it is strong but still readable. Rotation is capped hard.
const SHAKE_TRAVEL := 0.45
const SHAKE_ROT := 0.030
const SHAKE_ROT_CAP := 0.012
const TRAUMA_DECAY := 7.0
const SHAKE_FREQUENCY := 42.0
const RECOIL_RETURN := 12.0

@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera

var flying := false
var _walk_layer := 2
var _walk_mask := 1
var _pitch := 0.0
var _trauma := 0.0
var _shake_time := 0.0
var _recoil_pitch := 0.0
var _recoil_yaw := 0.0
var _weapons: Node3D


func _ready() -> void:
	add_to_group("player")
	GameSettings.ensure_loaded()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_walk_layer = collision_layer
	_walk_mask = collision_mask
	_weapons = WEAPONS.new()
	_weapons.name = "Weapons"
	camera.add_child(_weapons)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_fly"):
		_set_flying(not flying)
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var motion := event as InputEventMouseMotion
		rotate_y(-motion.relative.x * mouse_sensitivity)
		_pitch = clampf(_pitch - motion.relative.y * mouse_sensitivity, deg_to_rad(-max_pitch_deg), deg_to_rad(max_pitch_deg))


func _process(delta: float) -> void:
	# Trauma based camera shake. One source of truth: the user setting. At 0
	# the camera offset is exactly zero, so a blast cannot move the view.
	_trauma = maxf(0.0, _trauma - delta * TRAUMA_DECAY)
	var scale := clampf(float(GameSettings.shake) / 100.0, 0.0, 1.0)
	var shake := _trauma * _trauma * scale
	var rot := 0.0
	if shake > 0.00001:
		_shake_time += delta * SHAKE_FREQUENCY
		var travel := shake * SHAKE_TRAVEL
		camera.h_offset = sin(_shake_time * 1.3) * travel
		camera.v_offset = cos(_shake_time * 1.7) * travel
		rot = clampf(shake * SHAKE_ROT, -SHAKE_ROT_CAP, SHAKE_ROT_CAP)
	else:
		camera.h_offset = 0.0
		camera.v_offset = 0.0

	# Recoil is its own kick and comes back fast. It works at SHAKE 0 too, so a
	# weapon still feels like it fires with the camera shake switched off.
	_recoil_pitch = lerpf(_recoil_pitch, 0.0, clampf(delta * RECOIL_RETURN, 0.0, 1.0))
	_recoil_yaw = lerpf(_recoil_yaw, 0.0, clampf(delta * RECOIL_RETURN, 0.0, 1.0))
	head.rotation.x = _pitch + sin(_shake_time * 0.9) * rot - _recoil_pitch
	head.rotation.z = sin(_shake_time * 1.1) * rot
	head.rotation.y = _recoil_yaw


func _physics_process(delta: float) -> void:
	if flying:
		_fly(delta)
		return

	if not is_on_floor():
		velocity.y -= gravity * delta

	if Input.is_action_just_pressed("jump") and is_on_floor():
		velocity.y = jump_velocity

	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var direction := (transform.basis * Vector3(input.x, 0.0, input.y))
	if direction.length_squared() > 1.0:
		direction = direction.normalized()

	var speed := sprint_speed if Input.is_action_pressed("sprint") else walk_speed
	var target := direction * speed
	var accel := 40.0 if direction.length_squared() > 0.0 else 55.0
	velocity.x = move_toward(velocity.x, target.x, accel * delta)
	velocity.z = move_toward(velocity.z, target.z, accel * delta)

	move_and_slide()


## Flying: the move keys go where the camera looks, Space and Ctrl add height.
## The body keeps no collision while flying, so a low pass through a wall is
## clean. V again restores the walk body and gravity takes over.
func _fly(delta: float) -> void:
	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var look := camera.global_transform.basis
	var direction := look * Vector3(input.x, 0.0, input.y)
	if Input.is_action_pressed("jump"):
		direction.y += 1.0
	if Input.is_action_pressed("fly_down"):
		direction.y -= 1.0
	if direction.length_squared() > 1.0:
		direction = direction.normalized()
	var speed := fly_sprint_speed if Input.is_action_pressed("sprint") else fly_speed
	var target := direction * speed
	var accel := 28.0 if direction.length_squared() > 0.0 else 36.0
	velocity.x = move_toward(velocity.x, target.x, accel * delta)
	velocity.y = move_toward(velocity.y, target.y, accel * delta)
	velocity.z = move_toward(velocity.z, target.z, accel * delta)
	global_position += velocity * delta

	var limit := Vector3(VoxelWorld.WORLD_CELLS.x, VoxelWorld.WORLD_CELLS.y, VoxelWorld.WORLD_CELLS.z) * VoxelWorld.CELL
	global_position.x = clampf(global_position.x, 0.5, limit.x - 0.5)
	global_position.z = clampf(global_position.z, 0.5, limit.z - 0.5)
	global_position.y = clampf(global_position.y, 0.8, limit.y - 0.8)


## True when the walk capsule does not overlap the world, so a landing is safe.
func _can_stand_here() -> bool:
	var shape_node := get_node_or_null("Collision") as CollisionShape3D
	if shape_node == null or shape_node.shape == null:
		return true
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape_node.shape
	query.transform = shape_node.global_transform
	query.collision_mask = _walk_mask
	query.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()


func _set_flying(value: bool, force := false) -> void:
	if flying == value:
		return
	if not value and not force and not _can_stand_here():
		return
	flying = value
	velocity = Vector3.ZERO
	if flying:
		collision_layer = 0
		collision_mask = 0
	else:
		collision_layer = _walk_layer
		collision_mask = _walk_mask
	flying_changed.emit(flying)


func add_trauma(amount: float) -> void:
	_trauma = clampf(_trauma + amount, 0.0, 1.0)


## A small aim kick from one shot, separate from screen shake. Up is radians
## towards the sky; side is a tiny yaw. It decays back to the true aim.
func add_recoil(up: float, side := 0.0) -> void:
	_recoil_pitch = clampf(_recoil_pitch + up, 0.0, 0.14)
	_recoil_yaw = clampf(_recoil_yaw + side, -0.02, 0.02)


## Shake from a world point: cubic falloff, and nothing past the radius. Used
## by falling rubble, collapsing walls and barrels, so a distant event is still.
func add_shake_at(pos: Vector3, amount: float, radius := 18.0) -> void:
	if GameSettings.shake <= 0 or amount <= 0.0 or radius <= 0.0:
		return
	var dist := camera.global_position.distance_to(pos)
	if dist >= radius:
		return
	var falloff := 1.0 - dist / radius
	add_trauma(amount * falloff * falloff * falloff)


## Back to the start point for RESET MAP, with a clean weapon state.
func reset_to(origin: Vector3, yaw: float) -> void:
	_set_flying(false, true)
	global_position = origin
	rotation = Vector3(0.0, yaw, 0.0)
	velocity = Vector3.ZERO
	_pitch = 0.0
	_trauma = 0.0
	_recoil_pitch = 0.0
	_recoil_yaw = 0.0
	camera.h_offset = 0.0
	camera.v_offset = 0.0
	head.rotation = Vector3.ZERO
	if _weapons != null and is_instance_valid(_weapons) and _weapons.has_method("reset_all"):
		_weapons.call("reset_all")
