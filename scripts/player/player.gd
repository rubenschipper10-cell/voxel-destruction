extends CharacterBody3D

## First-person controller: walk, sprint, jump, mouse look and a small blast
## shake. The SHAKE setting (0 to 100) scales it; 0 means no shake at all.

const WEAPONS := preload("res://scripts/weapon/weapon_system.gd")

@export var walk_speed := 5.0
@export var sprint_speed := 8.6
@export var jump_velocity := 5.6
@export var gravity := 20.0
@export var mouse_sensitivity := 0.0022
@export var max_pitch_deg := 89.0

## Travel is in metres at the camera, and the decay is how long a shake lasts.
## Both are about one third of the old values, and the user setting cuts again.
const SHAKE_TRAVEL := 2.0
const SHAKE_ROT := 0.0117
const TRAUMA_DECAY := 5.0
const SHAKE_FREQUENCY := 36.0

@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera

var _pitch := 0.0
var _trauma := 0.0
var _shake_time := 0.0
var _weapons: Node3D


func _ready() -> void:
	add_to_group("player")
	GameSettings.ensure_loaded()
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
	# Trauma based camera shake. One source of truth: the user setting. At 0
	# the camera offset is exactly zero, so a blast cannot move the view.
	_trauma = maxf(0.0, _trauma - delta * TRAUMA_DECAY)
	var scale := clampf(float(GameSettings.shake) / 100.0, 0.0, 1.0)
	var shake := _trauma * _trauma * scale
	if shake > 0.00001:
		_shake_time += delta * SHAKE_FREQUENCY
		var travel := shake * SHAKE_TRAVEL
		camera.h_offset = sin(_shake_time * 1.3) * travel
		camera.v_offset = cos(_shake_time * 1.7) * travel
		head.rotation.x = _pitch + sin(_shake_time * 0.9) * shake * SHAKE_ROT
		head.rotation.z = sin(_shake_time * 1.1) * shake * SHAKE_ROT
	else:
		camera.h_offset = 0.0
		camera.v_offset = 0.0
		head.rotation.x = _pitch
		head.rotation.z = 0.0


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
	global_position = origin
	rotation = Vector3(0.0, yaw, 0.0)
	velocity = Vector3.ZERO
	_pitch = 0.0
	_trauma = 0.0
	camera.h_offset = 0.0
	camera.v_offset = 0.0
	if _weapons != null and is_instance_valid(_weapons) and _weapons.has_method("reset_all"):
		_weapons.call("reset_all")
