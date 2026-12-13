class_name WeaponSystem
extends Node3D

## The five weapons on keys 1-5. Every weapon removes real voxels and spawns
## real rubble. Cooldowns, ammo and the C4 charges live here; the HUD shows
## the active weapon, its key, its cooldown and its ammo.

const PROJECTILE := preload("res://scripts/weapon/projectile.gd")
const C4_CHARGE := preload("res://scripts/weapon/c4_charge.gd")
const ORBITAL := preload("res://scripts/weapon/orbital_strike.gd")
const SONIC := preload("res://scripts/weapon/sonic_wave.gd")

const REST := Vector3(0.26, -0.20, -0.42)

const HAMMER_RANGE := 2.8
const HAMMER_RADIUS := 0.85
const HAMMER_SWING := 0.30

const ROCKET_MAG := 6
const ROCKET_INTERVAL := 0.85
const ROCKET_RELOAD := 1.1
const ROCKET_SPEED := 38.0

const C4_MAX := 8
const C4_RANGE := 6.0
const C4_RADIUS := 1.9
const C4_INTERVAL := 0.22

const ORBITAL_COOLDOWN := 16.0
const ORBITAL_RANGE := 80.0

const SONIC_COOLDOWN := 4.0
const SONIC_RANGE := 24.0
const SONIC_RADIUS := 3.2
const SONIC_DEPTH := 0.7
const SONIC_GLASS := 6.0

const WEAPONS := [
	{"name": "Hammer", "short": "Hammer", "key": "1", "cooldown": 0.0, "info": "No cooldown"},
	{"name": "Rocket Launcher", "short": "Rocket", "key": "2", "cooldown": ROCKET_INTERVAL, "info": ""},
	{"name": "C4", "short": "C4", "key": "3", "cooldown": C4_INTERVAL, "info": ""},
	{"name": "Orbital Laser", "short": "Orbital", "key": "4", "cooldown": ORBITAL_COOLDOWN, "info": "Cooldown 16 s"},
	{"name": "Sonic Gun", "short": "Sonic", "key": "5", "cooldown": SONIC_COOLDOWN, "info": "Cooldown 4 s"},
]

var active := 0

var _cooldowns: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0]
var _rockets := ROCKET_MAG
var _reload := 0.0
var _charges: Array[Node3D] = []
var _swing := 0.0
var _kick := 0.0
var _hud_tick := 0.0
var _models: Array[Node3D] = []
var _hud: HUD = null

var _metal: StandardMaterial3D
var _dark: StandardMaterial3D
var _accent: StandardMaterial3D
var _glow_blue: StandardMaterial3D
var _glow_red: StandardMaterial3D


func _ready() -> void:
	_make_materials()
	_build_models()
	position = REST
	_ensure_hud()
	_sync_hud()


func _process(delta: float) -> void:
	for i in _cooldowns.size():
		_cooldowns[i] = maxf(0.0, _cooldowns[i] - delta)
	if _reload > 0.0:
		_reload -= delta
		if _reload <= 0.0:
			_reload = 0.0
			_rockets = ROCKET_MAG
	_swing = maxf(0.0, _swing - delta)
	_kick = move_toward(_kick, 0.0, delta * 5.0)
	_animate_model()

	_hud_tick += delta
	if _hud_tick >= 0.08:
		_hud_tick = 0.0
		_ensure_hud()
		_sync_hud()


func _unhandled_input(event: InputEvent) -> void:
	for i in WEAPONS.size():
		if event.is_action_pressed("weapon_%d" % (i + 1)):
			set_active(i)
			get_viewport().set_input_as_handled()
			return
	if event.is_action_pressed("detonate"):
		detonate_c4()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("reload"):
		_start_reload()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("fire"):
		fire()
		get_viewport().set_input_as_handled()


func set_active(index: int) -> void:
	if index < 0 or index >= WEAPONS.size() or index == active:
		return
	if not _models.is_empty():
		_models[active].visible = false
		_models[active].rotation = Vector3.ZERO
		_models[active].position = Vector3.ZERO
	active = index
	if not _models.is_empty():
		_models[active].visible = true
	_swing = 0.0
	_kick = 0.0
	_sync_hud()


func fire() -> void:
	if _cooldowns[active] > 0.0:
		return
	match active:
		0:
			_fire_hammer()
		1:
			_fire_rocket()
		2:
			_fire_c4()
		3:
			_fire_orbital()
		4:
			_fire_sonic()
	_sync_hud()


## Clears placed C4, refills the rocket and drops every cooldown (RESET MAP).
func reset_all() -> void:
	for charge in _charges:
		if is_instance_valid(charge):
			charge.queue_free()
	_charges.clear()
	for i in _cooldowns.size():
		_cooldowns[i] = 0.0
	_rockets = ROCKET_MAG
	_reload = 0.0
	if active != 0:
		set_active(0)
	_sync_hud()


func charges_count() -> int:
	return _charges.size()


func charge_positions() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for charge in _charges:
		if is_instance_valid(charge):
			out.append(charge.global_position)
	return out


# --- hammer ------------------------------------------------------------------

func _fire_hammer() -> void:
	_swing = HAMMER_SWING
	_kick = 1.0
	var cam := _camera()
	if cam == null:
		return
	var eye := cam.global_position
	var forward := -cam.global_basis.z
	var hit := _ray(eye, eye + forward * HAMMER_RANGE)
	if hit.is_empty():
		return
	var point: Vector3 = hit["position"]
	var scene := get_tree().current_scene
	var collider: Object = hit.get("collider")
	if collider != null and collider.has_method("prop_hit"):
		collider.call("prop_hit", point, forward, 1.0)
		Sfx.play("hammer", point, 2.0)
		FXUtil.sparks(scene, point, forward, 8, Color(1.0, 0.9, 0.7))
		_shake(0.28)
		return
	var world := _world()
	var debris := _debris()
	var hit_mat := 0
	if world != null:
		hit_mat = world.cell_material_at(point - forward * 0.05)
	if world != null:
		var result := world.destroy_sphere(point, HAMMER_RADIUS)
		if debris != null and int(result["count"]) > 0:
			debris.spawn_rubble(result["positions"], result["materials"], point + forward)
			debris.shockwave(point, 2.4, 7.0)
	if hit_mat == VoxelMaterials.METAL:
		FXUtil.sparks(scene, point, forward, 16, Color(1.0, 0.88, 0.55))
	else:
		FXUtil.sparks(scene, point, forward, 10)
	Sfx.play("hammer", point, 1.0)
	_shake(0.28)


# --- rocket launcher ---------------------------------------------------------

func _fire_rocket() -> void:
	if _reload > 0.0:
		return
	if _rockets <= 0:
		_start_reload()
		return
	_cooldowns[1] = ROCKET_INTERVAL
	_rockets -= 1
	_kick = 1.0
	var cam := _camera()
	var scene := get_tree().current_scene
	if cam == null or scene == null:
		return
	var forward := -cam.global_basis.z
	var origin := cam.global_position + forward * 0.8 + cam.global_basis.x * 0.12 - cam.global_basis.y * 0.06
	var ball := PROJECTILE.new()
	scene.add_child(ball)
	ball.global_position = origin
	ball.velocity = forward * ROCKET_SPEED
	_shake(0.16)
	_muzzle_flash(origin, forward)
	Sfx.play("rocket", origin, -4.0, 1.3)
	if _rockets <= 0:
		_start_reload()


func _start_reload() -> void:
	if active != 1 or _reload > 0.0 or _rockets >= ROCKET_MAG:
		return
	_reload = ROCKET_RELOAD


# --- C4 ----------------------------------------------------------------------

func _fire_c4() -> void:
	if _charges.size() >= C4_MAX:
		return
	var cam := _camera()
	var scene := get_tree().current_scene
	if cam == null or scene == null:
		return
	var eye := cam.global_position
	var forward := -cam.global_basis.z
	var hit := _ray(eye, eye + forward * C4_RANGE)
	if hit.is_empty():
		return
	_cooldowns[2] = C4_INTERVAL
	var point: Vector3 = hit["position"]
	var normal: Vector3 = hit["normal"]
	var charge := C4_CHARGE.new()
	scene.add_child(charge)
	charge.global_position = point
	charge.setup(normal)
	_charges.append(charge)
	_sync_hud()


## Blows every placed charge in the same frame.
func detonate_c4() -> void:
	if _charges.is_empty():
		return
	var points: Array[Vector3] = []
	for charge in _charges:
		if is_instance_valid(charge):
			points.append(charge.global_position)
			charge.queue_free()
	_charges.clear()

	var world := _world()
	var debris := _debris()
	var scene := get_tree().current_scene
	for point in points:
		var mats := PackedByteArray()
		if world != null:
			var result := world.destroy_sphere(point, C4_RADIUS)
			mats = result["materials"]
			if debris != null and int(result["count"]) > 0:
				debris.spawn_rubble(result["positions"], result["materials"], point)
		if debris != null:
			debris.shockwave(point, C4_RADIUS * 3.5, 13.0)
		BlastFX.spawn(scene, point, "c4")
		Sfx.play("c4", point, 3.0)
		Sfx.for_materials(mats, point)
		_damage_props(point, C4_RADIUS * 1.5, 1.0)
		_ignite_wood(point, 2.5)
	_sync_hud()


# --- orbital laser -----------------------------------------------------------

func _fire_orbital() -> void:
	var cam := _camera()
	var scene := get_tree().current_scene
	if cam == null or scene == null:
		return
	var eye := cam.global_position
	var forward := -cam.global_basis.z
	var hit := _ray(eye, eye + forward * ORBITAL_RANGE)
	if hit.is_empty():
		return
	_cooldowns[3] = ORBITAL_COOLDOWN
	var strike := ORBITAL.new()
	scene.add_child(strike)
	strike.global_position = hit["position"]
	strike.setup(hit["normal"])
	_kick = 0.5
	_sync_hud()


# --- sonic gun ---------------------------------------------------------------

func _fire_sonic() -> void:
	var cam := _camera()
	var scene := get_tree().current_scene
	if cam == null or scene == null:
		return
	var eye := cam.global_position
	var forward := -cam.global_basis.z
	var hit := _ray(eye, eye + forward * SONIC_RANGE)
	if hit.is_empty():
		return
	_cooldowns[4] = SONIC_COOLDOWN
	var point: Vector3 = hit["position"]
	var normal: Vector3 = hit["normal"]
	var world := _world()
	var debris := _debris()
	if world != null:
		var result := world.destroy_disc(point, normal, SONIC_RADIUS, SONIC_DEPTH, SONIC_GLASS)
		if debris != null and int(result["count"]) > 0:
			debris.spawn_rubble(result["positions"], result["materials"], point + normal * 1.5)
			debris.shockwave(point, 5.0, 6.0)
		Sfx.for_materials(result["materials"], point)
	Sfx.play("sonic", point, 2.0)
	_damage_props(point, SONIC_RADIUS * 1.8, 0.8)
	FXUtil.sparks(scene, point, normal, 8)
	var wave := SONIC.new()
	scene.add_child(wave)
	wave.global_position = point
	wave.setup(normal)
	_shake(0.18)


# --- shared helpers ----------------------------------------------------------

func _camera() -> Camera3D:
	return get_parent() as Camera3D


func _ray(from: Vector3, to: Vector3) -> Dictionary:
	var space := get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(from, to, 1)
	return space.intersect_ray(query)


func _world() -> VoxelWorld:
	return get_tree().get_first_node_in_group("voxel_world") as VoxelWorld


func _debris() -> Node:
	return get_tree().get_first_node_in_group("debris_manager")


func _damage_props(pos: Vector3, radius: float, power: float) -> void:
	var props := get_tree().get_first_node_in_group("props")
	if props != null:
		props.call("damage", pos, radius, power)


func _shake(amount: float) -> void:
	var player := get_tree().get_first_node_in_group("player")
	if player != null and player.has_method("add_trauma"):
		player.add_trauma(amount)


func _ignite_wood(pos: Vector3, radius: float) -> void:
	var fire := get_tree().get_first_node_in_group("fire_system")
	if fire != null:
		fire.call("ignite", pos, radius)


func _muzzle_flash(origin: Vector3, forward: Vector3) -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return
	var flash := OmniLight3D.new()
	flash.light_color = Color(1.0, 0.72, 0.35)
	flash.light_energy = 4.0
	flash.omni_range = 5.0
	flash.shadow_enabled = false
	scene.add_child(flash)
	flash.global_position = origin + forward * 0.3
	var tween := flash.create_tween()
	tween.tween_property(flash, "light_energy", 0.0, 0.09)
	tween.tween_callback(flash.queue_free)
	BlastFX.spawn_smoke(scene, origin + forward * 0.4, 0.35)


func _ensure_hud() -> void:
	if _hud != null and is_instance_valid(_hud):
		return
	_hud = get_tree().get_first_node_in_group("hud") as HUD
	if _hud != null:
		_hud.setup_weapons(WEAPONS)


func _sync_hud() -> void:
	if _hud == null or not is_instance_valid(_hud):
		return
	var data: Dictionary = WEAPONS[active]
	_hud.set_weapon(active, data["name"], data["key"], _info_text())
	_hud.set_cooldown(_cooldown_fraction())


func _info_text() -> String:
	match active:
		1:
			if _reload > 0.0:
				return "Reloading %.1f s" % _reload
			return "Ammo %d / %d   (F to reload)" % [_rockets, ROCKET_MAG]
		2:
			return "Charges %d / %d   (G to detonate)" % [_charges.size(), C4_MAX]
		_:
			return WEAPONS[active]["info"]


func _cooldown_fraction() -> float:
	if active == 1 and _reload > 0.0:
		return _reload / ROCKET_RELOAD
	var cd: float = WEAPONS[active]["cooldown"]
	if cd <= 0.0:
		return 0.0
	return clampf(_cooldowns[active] / cd, 0.0, 1.0)


# --- view models -------------------------------------------------------------

func _animate_model() -> void:
	position = REST + Vector3(0.0, 0.0, _kick * 0.10)
	rotation.x = _kick * 0.16
	if _models.is_empty():
		return
	var model := _models[active]
	if active != 0:
		return
	var t := 1.0 - _swing / HAMMER_SWING
	var swing := sin(clampf(t, 0.0, 1.0) * PI)
	model.rotation.x = -swing * 0.85
	model.position.z = -swing * 0.10


func _make_materials() -> void:
	_metal = StandardMaterial3D.new()
	_metal.albedo_color = Color(0.13, 0.14, 0.16)
	_metal.metallic = 0.85
	_metal.roughness = 0.35

	_dark = StandardMaterial3D.new()
	_dark.albedo_color = Color(0.07, 0.075, 0.085)
	_dark.metallic = 0.3
	_dark.roughness = 0.65

	_accent = StandardMaterial3D.new()
	_accent.albedo_color = Color(0.85, 0.42, 0.12)
	_accent.metallic = 0.4
	_accent.roughness = 0.4
	_accent.emission_enabled = true
	_accent.emission = Color(0.9, 0.35, 0.05)
	_accent.emission_energy_multiplier = 0.6

	_glow_blue = StandardMaterial3D.new()
	_glow_blue.albedo_color = Color(0.35, 0.78, 0.95)
	_glow_blue.emission_enabled = true
	_glow_blue.emission = Color(0.30, 0.75, 1.0)
	_glow_blue.emission_energy_multiplier = 3.0
	_glow_blue.roughness = 0.2

	_glow_red = StandardMaterial3D.new()
	_glow_red.albedo_color = Color(0.85, 0.15, 0.12)
	_glow_red.emission_enabled = true
	_glow_red.emission = Color(1.0, 0.12, 0.08)
	_glow_red.emission_energy_multiplier = 2.5
	_glow_red.roughness = 0.3


func _build_models() -> void:
	for i in WEAPONS.size():
		var holder := Node3D.new()
		holder.name = "Model_%d" % (i + 1)
		holder.visible = false
		add_child(holder)
		_models.append(holder)
	_build_hammer(_models[0])
	_build_rocket(_models[1])
	_build_c4(_models[2])
	_build_designator(_models[3])
	_build_sonic(_models[4])
	_models[active].visible = true


func _build_hammer(model: Node3D) -> void:
	_cylinder(model, 0.024, 0.52, Vector3(0.0, -0.04, -0.18), _dark, Vector3(90.0, 0.0, 0.0))
	_box(model, Vector3(0.10, 0.13, 0.24), Vector3(0.0, 0.01, -0.44), _metal, Vector3(-12.0, 0.0, 0.0))
	_box(model, Vector3(0.11, 0.03, 0.05), Vector3(0.0, 0.02, -0.33), _accent)


func _build_rocket(model: Node3D) -> void:
	_box(model, Vector3(0.17, 0.15, 0.34), Vector3(0.0, 0.0, 0.02), _metal)
	_cylinder(model, 0.062, 0.36, Vector3(0.0, 0.01, -0.26), _metal, Vector3(90.0, 0.0, 0.0))
	_box(model, Vector3(0.09, 0.17, 0.11), Vector3(0.0, -0.13, 0.12), _metal, Vector3(-12.0, 0.0, 0.0))
	_cylinder(model, 0.07, 0.06, Vector3(0.0, 0.01, -0.45), _accent, Vector3(90.0, 0.0, 0.0))


func _build_c4(model: Node3D) -> void:
	_box(model, Vector3(0.26, 0.13, 0.15), Vector3(0.0, -0.02, -0.22), _dark)
	for i in 3:
		_cylinder(model, 0.026, 0.14, Vector3(-0.07 + i * 0.07, 0.07, -0.22), _glow_red, Vector3(0.0, 0.0, 0.0))
	_box(model, Vector3(0.07, 0.05, 0.07), Vector3(0.15, 0.02, -0.22), _metal)
	_box(model, Vector3(0.09, 0.03, 0.04), Vector3(0.0, 0.13, -0.22), _accent)


func _build_designator(model: Node3D) -> void:
	_box(model, Vector3(0.07, 0.09, 0.36), Vector3(0.0, -0.02, -0.20), _metal)
	_cylinder(model, 0.05, 0.05, Vector3(0.0, -0.02, -0.40), _glow_blue, Vector3(90.0, 0.0, 0.0))
	_box(model, Vector3(0.11, 0.02, 0.10), Vector3(0.0, 0.04, -0.10), _accent)
	_cylinder(model, 0.012, 0.16, Vector3(0.0, 0.10, -0.10), _dark, Vector3(0.0, 0.0, 0.0))


func _build_sonic(model: Node3D) -> void:
	_cylinder(model, 0.09, 0.30, Vector3(0.0, -0.02, -0.18), _metal, Vector3(90.0, 0.0, 0.0))
	var dish := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.17
	cone.bottom_radius = 0.07
	cone.height = 0.16
	dish.mesh = cone
	dish.material_override = _metal
	dish.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	dish.position = Vector3(0.0, -0.02, -0.36)
	dish.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	model.add_child(dish)
	_cylinder(model, 0.13, 0.02, Vector3(0.0, -0.02, -0.45), _glow_blue, Vector3(90.0, 0.0, 0.0))


func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, rot_deg := Vector3.ZERO) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = mat
	instance.position = pos
	instance.rotation_degrees = rot_deg
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
	return instance


func _cylinder(parent: Node3D, radius: float, height: float, pos: Vector3, mat: Material, rot_deg := Vector3.ZERO) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = mat
	instance.position = pos
	instance.rotation_degrees = rot_deg
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
	return instance
