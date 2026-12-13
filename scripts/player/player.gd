extends CharacterBody3D

## First-person controller: walk, sprint, jump, mouse look and blast shake.

const WEAPONS := preload("res://scripts/weapon/weapon_system.gd")

@export var walk_speed := 5.0
@export var sprint_speed := 8.6
@export var jump_velocity := 5.6
@export var gravity := 20.0
@export var mouse_sensitivity := 0.0022
@export var max_pitch_deg := 89.0

@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera

var _pitch := 0.0
var _trauma := 0.0
var _shake_time := 0.0
var _weapons: Node3D


func _ready() -> void:
	add_to_group("player")
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_weapons = WEAPONS.new()
	_weapons.name = "Weapons"
	camera.add_child(_weapons)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var motion := event as InputEventMouseMotion
		rotate_y(-motion.relative.x * mouse_sensitivity)
		_pitch = clampf(_pitch - motion.relative.y * mouse_sensitivity, deg_to_rad(-max_pitch_deg), deg_to_rad(max_pitch_deg))


func _process(delta: float) -> void:
	# Trauma based camera shake (used by explosions).
	_trauma = maxf(0.0, _trauma - delta * 1.7)
	var shake := _trauma * _trauma
	_shake_time += delta * 36.0
	camera.h_offset = sin(_shake_time * 1.3) * shake * 6.0
	camera.v_offset = cos(_shake_time * 1.7) * shake * 6.0
	head.rotation.x = _pitch + sin(_shake_time * 0.9) * shake * 0.035
	head.rotation.z = sin(_shake_time * 1.1) * shake * 0.04


func _physics_process(delta: float) -> void:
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


func add_trauma(amount: float) -> void:
	_trauma = clampf(_trauma + amount, 0.0, 1.0)


## Back to the start point for RESET MAP, with a clean weapon state.
func reset_to(origin: Vector3, yaw: float) -> void:
	global_position = origin
	rotation = Vector3(0.0, yaw, 0.0)
	velocity = Vector3.ZERO
	_pitch = 0.0
	_trauma = 0.0
	if _weapons != null and is_instance_valid(_weapons) and _weapons.has_method("reset_all"):
		_weapons.call("reset_all")
