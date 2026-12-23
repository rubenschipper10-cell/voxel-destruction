class_name WeaponSystem
extends Node3D

## The nine weapons on keys 1-9. Every weapon removes real voxels and spawns
## real rubble. Cooldowns, ammo and the C4 charges live here; the HUD shows
## the active weapon, its key, its ammo, its cooldown and the nine slots.
## 1 hammer, 2 rocket, 3 C4, 4 nuke, 5 sonic, 6 cluster bomb, 7 grenade,
## 8 singularity, 9 tunnel torpedo.

const PROJECTILE := preload("res://scripts/weapon/projectile.gd")
const C4_CHARGE := preload("res://scripts/weapon/c4_charge.gd")
const SONIC := preload("res://scripts/weapon/sonic_wave.gd")
const NUKE_STRIKE := preload("res://scripts/weapon/nuke_strike.gd")
const CLUSTER_SHELL := preload("res://scripts/weapon/cluster_shell.gd")
const GRENADE := preload("res://scripts/weapon/grenade.gd")
const SINGULARITY := preload("res://scripts/weapon/singularity.gd")
const TORPEDO := preload("res://scripts/weapon/tunnel_torpedo.gd")

const REST := Vector3(0.26, -0.20, -0.42)

const HAMMER_RANGE := 2.9
const HAMMER_RADIUS := 0.75
const HAMMER_DEPTH := 0.70
const HAMMER_DEPTH_STEP := 0.25
const HAMMER_MAX_DEPTH := 1.50
const HAMMER_SWING := 0.32
const HAMMER_INTERVAL := 0.36

const ROCKET_MAG := 6
const ROCKET_INTERVAL := 0.95
const ROCKET_RELOAD := 1.1
const ROCKET_SPEED := 42.0
const ROCKET_BLAST := 2.6
const ROCKET_PIERCE := 1.15

const C4_MAX := 8
const C4_RANGE := 6.0
const C4_RADIUS := 3.2
const C4_DEPTH := 0.55
const C4_INTERVAL := 0.22

const NUKE_MAG := 3
const NUKE_RELOAD := 8.0
const NUKE_RANGE := 120.0

const SONIC_COOLDOWN := 3.5
const SONIC_RANGE := 26.0
const SONIC_RADIUS := 0.55
const SONIC_BAND := 2.6
const SONIC_DEPTH := 0.40
const SONIC_GLASS := 5.0

const CLUSTER_MAG := 3
const CLUSTER_RELOAD := 5.0
const CLUSTER_SPEED := 30.0

const GRENADE_MAG := 6
const GRENADE_RELOAD := 9.0
const GRENADE_SPEED := 22.0

const SING_MAG := 2
const SING_RELOAD := 6.0
const SING_SPEED := 18.0
const SING_INTERVAL := 0.9

const TORP_MAG := 2
const TORP_RELOAD := 7.0
const TORP_SPEED := 46.0
const TORP_INTERVAL := 1.0

const WEAPONS := [
	{"name": "Hammer", "short": "HAMR", "key": "1", "cooldown": HAMMER_INTERVAL, "info": "Deep crush, no blast"},
	{"name": "Rocket Launcher", "short": "RCKT", "key": "2", "cooldown": ROCKET_INTERVAL, "info": "Pierces, then blows out"},
	{"name": "C4", "short": "C4", "key": "3", "cooldown": C4_INTERVAL, "info": "Flat panel cut"},
	{"name": "Nuke", "short": "Nuke", "key": "4", "cooldown": NUKE_RELOAD, "info": "3 shells, staged blast"},
	{"name": "Sonic Gun", "short": "SONC", "key": "5", "cooldown": SONIC_COOLDOWN, "info": "Line of force"},
	{"name": "Cluster Bomb", "short": "CLST", "key": "6", "cooldown": CLUSTER_RELOAD, "info": "12 bomblets"},
	{"name": "Grenade", "short": "GREN", "key": "7", "cooldown": GRENADE_RELOAD, "info": "Bounces, 1.8 s fuse"},
	{"name": "Singularity", "short": "SING", "key": "8", "cooldown": SING_INTERVAL, "info": "Pulls, then crushes"},
	{"name": "Tunnel Torpedo", "short": "TORP", "key": "9", "cooldown": TORP_INTERVAL, "info": "Bores, then chambers"},
]

const MAG := [-1, ROCKET_MAG, -1, NUKE_MAG, -1, CLUSTER_MAG, GRENADE_MAG, SING_MAG, TORP_MAG]
const RELOAD_TIME := [0.0, ROCKET_RELOAD, 0.0, NUKE_RELOAD, 0.0, CLUSTER_RELOAD, GRENADE_RELOAD, SING_RELOAD, TORP_RELOAD]

var active := 0

var _cooldowns: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
var _reload_t: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
var _ammo: Array[int] = [-1, ROCKET_MAG, -1, NUKE_MAG, -1, CLUSTER_MAG, GRENADE_MAG, SING_MAG, TORP_MAG]
var _charges: Array[Node3D] = []
var _swing := 0.0
var _kick := 0.0
var _hammer_point := Vector3.ZERO
var _hammer_hits := 0
var _hammer_t := 0.0
var _singularity: Node3D = null
var _torpedo: Node3D = null
var _hud_tick := 0.0
var _models: Array[Node3D] = []
var _hud: HUD = null

var _metal: StandardMaterial3D
var _dark: StandardMaterial3D
var _accent: StandardMaterial3D
var _glow_blue: StandardMaterial3D
var _glow_red: StandardMaterial3D
var _glow_violet: StandardMaterial3D


func _ready() -> void:
	_make_materials()
	_build_models()
	position = REST
	_ensure_hud()
	_sync_hud()


func _process(delta: float) -> void:
	for i in _cooldowns.size():
		_cooldowns[i] = maxf(0.0, _cooldowns[i] - delta)
	for i in _reload_t.size():
		if _reload_t[i] <= 0.0:
			continue
		_reload_t[i] = maxf(0.0, _reload_t[i] - delta)
		if _reload_t[i] <= 0.0:
			var mag := int(MAG[i])
			if mag > 0 and _ammo[i] <= 0:
				_ammo[i] = mag
			_sync_hud()
	_swing = maxf(0.0, _swing - delta)
	_kick = move_toward(_kick, 0.0, delta * 5.0)
	if _hammer_t > 0.0:
		_hammer_t = maxf(0.0, _hammer_t - delta)
		if _hammer_t <= 0.0:
			_hammer_hits = 0
	_animate_model()

	_hud_tick += delta
	if _hud_tick >= 0.08:
		_hud_tick = 0.0
		_ensure_hud()
		_sync_hud()


func _unhandled_input(event: InputEvent) -> void:
	for i in WEAPONS.size():
		var action := "weapon_%d" % (i + 1)
		if not InputMap.has_action(action):
			continue
		if event.is_action_pressed(action):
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
	if _cooldowns[active] > 0.0 or _reload_t[active] > 0.0:
		return
	match active:
		0:
			_fire_hammer()
		1:
			_fire_rocket()
		2:
			_fire_c4()
		3:
			_fire_nuke()
		4:
			_fire_sonic()
		5:
			_fire_cluster()
		6:
			_fire_grenade()
		7:
			_fire_singularity()
		8:
			_fire_torpedo()
	_sync_hud()


## Clears placed C4, refills every magazine and drops every cooldown (RESET MAP).
func reset_all() -> void:
	for charge in _charges:
		if is_instance_valid(charge):
			charge.queue_free()
	_charges.clear()
	for i in _cooldowns.size():
		_cooldowns[i] = 0.0
		_reload_t[i] = 0.0
	for i in _ammo.size():
		_ammo[i] = int(MAG[i])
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


func weapon_count() -> int:
	return WEAPONS.size()


func ammo_of(index: int) -> int:
	if index < 0 or index >= _ammo.size():
		return -1
	return _ammo[index]


## True when fire() would really shoot now: no cooldown, no reload and ammo
## in the magazine. Tests wait on this instead of guessing a delay.
func ready_to_fire(index := -1) -> bool:
	var i := active if index < 0 else index
	if i < 0 or i >= _cooldowns.size():
		return false
	if _cooldowns[i] > 0.0 or _reload_t[i] > 0.0:
		return false
	if int(MAG[i]) > 0 and _ammo[i] <= 0:
		return false
	return true


func keys() -> Array[String]:
	var out: Array[String] = []
	for entry in WEAPONS:
		out.append(str(entry["key"]))
	return out


func reload_left() -> float:
	if _reload_t[active] > 0.0:
		return _reload_t[active]
	var longest := 0.0
	for value in _reload_t:
		longest = maxf(longest, value)
	return longest


# --- hammer ------------------------------------------------------------------

func _fire_hammer() -> void:
	_swing = HAMMER_SWING
	_kick = 1.0
	_cooldowns[0] = HAMMER_INTERVAL
	_recoil(0.028)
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
		var hit_normal: Vector3 = hit.get("normal", -forward)
		var prop_mat := VoxelMaterials.METAL if (collider is PropBody and (collider as PropBody).kind in ["car", "barrel", "tanker", "lamp"]) else VoxelMaterials.WOOD
		if scene != null:
			FXUtil.impact(scene, point, hit_normal, forward, prop_mat, 0.85)
		_shake_at(point, 0.30, 6.0)
		return

	# The same spot keeps digging: each repeat hit is deeper and wider, and the
	# third one breaks the piece behind the face loose. A new spot starts over.
	if _hammer_hits > 0 and _hammer_t > 0.0 and point.distance_to(_hammer_point) <= 0.8:
		_hammer_hits = mini(_hammer_hits + 1, 6)
	else:
		_hammer_hits = 1
	_hammer_point = point
	_hammer_t = 2.5
	var depth := minf(HAMMER_DEPTH + HAMMER_DEPTH_STEP * float(_hammer_hits - 1), HAMMER_MAX_DEPTH)
	var radius := HAMMER_RADIUS + 0.06 * float(_hammer_hits - 1)

	var world := _world()
	var debris := _debris()
	var hit_mat := 0
	if world != null:
		# Piece 16 look fix: sample the solid just inside the hit face, so the
		# impact ring follows the real hit material instead of the concrete
		# fallback on every preset.
		hit_mat = world.cell_material_at(point + forward * 0.08)
		if hit_mat <= 0:
			hit_mat = world.cell_material_at(point - forward * 0.05)
		var result := world.destroy_impact(point, forward, radius, depth, 5)
		if int(result["count"]) == 0:
			# A recessed window or a door trim can sit in front of the voxels.
			var fallback := world.destroy_sphere(point + forward * 0.45, radius * 0.85)
			result["positions"].append_array(fallback["positions"])
			result["materials"].append_array(fallback["materials"])
			result["count"] = int(fallback["count"])
		if _hammer_hits >= 3:
			var deep := world.destroy_sphere(point - forward * minf(depth + 0.25, 1.6), 0.8)
			result["positions"].append_array(deep["positions"])
			result["materials"].append_array(deep["materials"])
			result["count"] = int(result["count"]) + int(deep["count"])
		if debris != null and int(result["count"]) > 0:
			debris.call("spawn_rubble", result["positions"], result["materials"], point + forward, 0.7 + 0.15 * float(_hammer_hits))
			debris.call("shockwave", point, 3.0 + float(_hammer_hits) * 0.4, 7.0 + 2.0 * float(_hammer_hits))
	if scene != null:
		var hit_normal: Vector3 = hit.get("normal", -forward)
		var surface_mat := hit_mat if hit_mat > 0 else VoxelMaterials.CONCRETE
		FXUtil.impact(scene, point, hit_normal, forward, surface_mat, 1.0 + 0.14 * float(_hammer_hits - 1))
		BlastFX.spawn_smoke(scene, point + forward * 0.12, 0.18 + 0.04 * float(_hammer_hits))
	Sfx.play("hammer", point, 1.0, 1.0 + 0.04 * float(_hammer_hits))
	_shake_at(point, 0.35 + 0.06 * float(_hammer_hits - 1), 7.0)


# --- rocket launcher ---------------------------------------------------------

func _fire_rocket() -> void:
	if _reload_t[1] > 0.0:
		return
	if _ammo[1] <= 0:
		_start_reload(1)
		return
	_cooldowns[1] = ROCKET_INTERVAL
	_ammo[1] -= 1
	_kick = 1.0
	var cam := _camera()
	var scene := get_tree().current_scene
	if cam == null or scene == null:
		return
	var forward := -cam.global_basis.z
	var origin := cam.global_position + forward * 0.8 + cam.global_basis.x * 0.12 - cam.global_basis.y * 0.06
	var ball := PROJECTILE.new()
	ball.setup(ROCKET_BLAST, "rocket", "rocket", 3.0, 0.95, 7.0, 1.0, ROCKET_PIERCE)
	scene.add_child(ball)
	ball.global_position = origin
	ball.velocity = forward * ROCKET_SPEED
	_muzzle_flash(origin, forward)
	_recoil(0.045, randf_range(-0.004, 0.004))
	Sfx.play("rocket", origin, -4.0, 1.3)
	if _ammo[1] <= 0:
		_start_reload(1)


func _start_reload(slot := -1) -> void:
	var i := active if slot < 0 else slot
	if i < 0 or i >= MAG.size():
		return
	var mag := int(MAG[i])
	if mag <= 0 or _reload_t[i] > 0.0 or _ammo[i] >= mag:
		return
	var wait := float(RELOAD_TIME[i])
	if wait <= 0.0:
		_ammo[i] = mag
	else:
		_reload_t[i] = wait
	_sync_hud()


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
	var normals: Array[Vector3] = []
	for charge in _charges:
		if is_instance_valid(charge):
			points.append(charge.global_position)
			var n: Vector3 = charge.call("surface_normal") if charge.has_method("surface_normal") else Vector3.UP
			normals.append(n)
			charge.queue_free()
	_charges.clear()

	var world := _world()
	var debris := _debris()
	var scene := get_tree().current_scene
	for i in points.size():
		var point := points[i]
		var normal := normals[i] if i < normals.size() else Vector3.UP
		var mats := PackedByteArray()
		var count := 0
		var hit_mat := -1
		if world != null:
			hit_mat = world.cell_material_at(point - normal * 0.05)
			# Wide and shallow: the wall falls as a panel, not a ball-shaped hole.
			var result := world.destroy_disc(point, normal, C4_RADIUS, C4_DEPTH, 0.0)
			mats = result["materials"]
			count = int(result["count"])
			if debris != null and count > 0:
				debris.call("spawn_rubble", result["positions"], result["materials"], point, 1.6)
		if debris != null:
			debris.call("shockwave", point, C4_RADIUS * 3.0, 12.0)
		BlastFX.spawn(scene, point, "c4", normal, hit_mat, false)
		Sfx.play("c4", point, 3.0)
		Sfx.for_materials(mats, point)
		_damage_props(point, C4_RADIUS * 1.4, 1.0)
		_ignite_wood(point, 2.5)
	_sync_hud()


# --- nuke --------------------------------------------------------------------

func _fire_nuke() -> void:
	if _reload_t[3] > 0.0:
		return
	if _ammo[3] <= 0:
		_start_reload(3)
		return
	var cam := _camera()
	var scene := get_tree().current_scene
	if cam == null or scene == null:
		return
	var eye := cam.global_position
	var forward := -cam.global_basis.z
	var hit := _ray(eye, eye + forward * NUKE_RANGE)
	if hit.is_empty():
		return
	_ammo[3] -= 1
	_reload_t[3] = NUKE_RELOAD
	_kick = 1.0
	var point: Vector3 = hit["position"]
	var strike := NUKE_STRIKE.new()
	scene.add_child(strike)
	strike.global_position = point
	strike.setup(point)
	_muzzle_flash(eye + forward * 0.9, forward)
	_recoil(0.075)
	Sfx.play("rocket", eye + forward, -3.0, 0.55)


# --- sonic gun ---------------------------------------------------------------

func _fire_sonic() -> void:
	var cam := _camera()
	var scene := get_tree().current_scene
	if cam == null or scene == null:
		return
	var eye := cam.global_position
	var forward := -cam.global_basis.z
	var origin := eye + forward * 0.6
	var hit := _ray(origin, eye + forward * SONIC_RANGE)
	_cooldowns[4] = SONIC_COOLDOWN
	_recoil(0.02, randf_range(-0.002, 0.002))
	var point := eye + forward * SONIC_RANGE
	var normal := -forward
	var length := SONIC_RANGE - 0.6
	if not hit.is_empty():
		point = hit["position"]
		normal = hit["normal"]
		length = maxf(origin.distance_to(point), 0.5)

	var world := _world()
	var debris := _debris()
	var positions: Array[Vector3] = []
	var mats := PackedByteArray()
	if world != null:
		# A tight line of force through everything in front, then a wide crack
		# band on the face; glass shatters along the whole path.
		var dirs: Array[Vector3] = [forward]
		var line := world.destroy_lines(origin, dirs, length, SONIC_RADIUS, SONIC_GLASS, 700)
		var band := world.destroy_disc(point, normal, SONIC_BAND, SONIC_DEPTH, 0.0)
		positions.append_array(line["positions"])
		positions.append_array(band["positions"])
		mats.append_array(line["materials"])
		mats.append_array(band["materials"])
		if debris != null and not positions.is_empty():
			debris.call("spawn_rubble", positions, mats, point + normal * 1.2, 1.1)
			debris.call("shockwave", point, 8.0, 9.0)
		Sfx.for_materials(mats, point)
	Sfx.play("sonic", origin, 0.0, 1.0)
	Sfx.play("sonic", point, -1.0, 1.35)
	_damage_props(point, 3.0, 0.9)
	FXUtil.sparks(scene, point, normal, 8)
	_shake_at(point, 0.14, 14.0)
	_shake_at(origin, 0.05, 7.0)
	var wave := SONIC.new()
	scene.add_child(wave)
	wave.global_position = origin
	wave.setup(origin, forward, maxf(length, 1.0))


# --- cluster bomb ------------------------------------------------------------

func _fire_cluster() -> void:
	if _reload_t[5] > 0.0:
		return
	if _ammo[5] <= 0:
		_start_reload(5)
		return
	_ammo[5] -= 1
	_reload_t[5] = CLUSTER_RELOAD
	_kick = 1.0
	var cam := _camera()
	var scene := get_tree().current_scene
	if cam == null or scene == null:
		return
	var forward := -cam.global_basis.z
	var origin := cam.global_position + forward * 0.7 + cam.global_basis.x * 0.10 - cam.global_basis.y * 0.05
	var shell := CLUSTER_SHELL.new()
	scene.add_child(shell)
	shell.global_position = origin
	# It climbs as it flies, so it opens in the air above the street.
	shell.velocity = forward * CLUSTER_SPEED + Vector3.UP * 8.5
	_muzzle_flash(origin, forward)
	_recoil(0.035)
	Sfx.play("rocket", origin, -6.0, 1.2)


# --- grenade -----------------------------------------------------------------

func _fire_grenade() -> void:
	if _reload_t[6] > 0.0:
		return
	if _ammo[6] <= 0:
		_start_reload(6)
		return
	_ammo[6] -= 1
	_kick = 0.6
	var cam := _camera()
	var scene := get_tree().current_scene
	if cam == null or scene == null:
		return
	var forward := -cam.global_basis.z
	var origin := cam.global_position + forward * 0.55 + cam.global_basis.x * 0.08
	var grenade := GRENADE.new()
	scene.add_child(grenade)
	grenade.global_position = origin
	grenade.linear_velocity = forward * GRENADE_SPEED + Vector3.UP * 3.0
	grenade.angular_velocity = Vector3(6.0, 2.0, 4.0)
	_recoil(0.012, randf_range(-0.002, 0.002))
	Sfx.play("thud", origin, -5.0, 1.5)
	if _ammo[6] <= 0:
		_start_reload(6)


# --- singularity -------------------------------------------------------------

func _fire_singularity() -> void:
	if _reload_t[7] > 0.0:
		return
	if _ammo[7] <= 0:
		_start_reload(7)
		return
	var cam := _camera()
	var scene := get_tree().current_scene
	if cam == null or scene == null:
		return
	_ammo[7] -= 1
	if _ammo[7] <= 0:
		_reload_t[7] = SING_RELOAD
	_kick = 1.0
	var forward := -cam.global_basis.z
	var origin := cam.global_position + forward * 0.75 + cam.global_basis.x * 0.08
	var orb := SINGULARITY.new()
	scene.add_child(orb)
	orb.global_position = origin
	orb.velocity = forward * SING_SPEED
	_singularity = orb
	_muzzle_flash(origin, forward, Color(0.62, 0.32, 1.0), 3.5)
	_recoil(0.05)
	Sfx.play("singularity", origin, 0.0, 0.9)


# --- tunnel torpedo ----------------------------------------------------------

func _fire_torpedo() -> void:
	if _reload_t[8] > 0.0:
		return
	if _ammo[8] <= 0:
		_start_reload(8)
		return
	var cam := _camera()
	var scene := get_tree().current_scene
	if cam == null or scene == null:
		return
	_ammo[8] -= 1
	if _ammo[8] <= 0:
		_reload_t[8] = TORP_RELOAD
	_kick = 1.0
	var forward := -cam.global_basis.z
	var origin := cam.global_position + forward * 0.8 + cam.global_basis.x * 0.10
	var shell := TORPEDO.new()
	scene.add_child(shell)
	shell.global_position = origin
	shell.velocity = forward * TORP_SPEED
	_torpedo = shell
	_muzzle_flash(origin, forward, Color(1.0, 0.70, 0.30), 3.0)
	_recoil(0.06, randf_range(-0.003, 0.003))
	Sfx.play("thud", origin, -2.0, 0.8)
	Sfx.play("torpedo", origin, -6.0, 1.1)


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


func _ignite_wood(pos: Vector3, radius: float) -> void:
	var fire := get_tree().get_first_node_in_group("fire_system")
	if fire != null:
		fire.call("ignite", pos, radius)


func _shake_at(pos: Vector3, amount: float, radius: float) -> void:
	var player := get_tree().get_first_node_in_group("player")
	if player != null and player.has_method("add_shake_at"):
		player.call("add_shake_at", pos, amount, radius)


## A small aim kick that returns to the true aim. Separate from screen shake.
func _recoil(up: float, side := 0.0) -> void:
	var player := get_tree().get_first_node_in_group("player")
	if player != null and player.has_method("add_recoil"):
		player.call("add_recoil", up, side)


func _muzzle_flash(origin: Vector3, forward: Vector3, color := Color(1.0, 0.72, 0.35), energy := 4.0) -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return
	var flash := OmniLight3D.new()
	flash.light_color = color
	flash.light_energy = energy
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
	if _hud.has_method("set_ammo_list"):
		_hud.call("set_ammo_list", _ammo_texts())


func _ammo_texts() -> Array[String]:
	var out: Array[String] = []
	for i in WEAPONS.size():
		match i:
			1, 3, 5, 6:
				out.append("%d / %d" % [_ammo[i], int(MAG[i])])
			2:
				out.append("%d / %d" % [_charges.size(), C4_MAX])
			7, 8:
				out.append("%d / %d" % [_ammo[i], int(MAG[i])])
			_:
				out.append("-")
	return out


func _info_text() -> String:
	match active:
		0:
			if _cooldowns[0] > 0.0:
				return "Swinging   (deep crush, no blast)"
			if _hammer_hits > 0 and _hammer_t > 0.0:
				return "Same spot hit %d   (digs deeper)" % _hammer_hits
			return "Ready   (hit the same spot to dig in)"
		1:
			if _reload_t[1] > 0.0:
				return "Reloading %.1f s" % _reload_t[1]
			return "Ammo %d / %d   (F to reload)" % [_ammo[1], ROCKET_MAG]
		2:
			return "Charges %d / %d   (G to detonate, flat cut)" % [_charges.size(), C4_MAX]
		3:
			if _reload_t[3] > 0.0:
				return "Reloading %.1f s" % _reload_t[3]
			return "Shells %d / %d   (crush, wave, heat)" % [_ammo[3], NUKE_MAG]
		4:
			if _cooldowns[4] > 0.0:
				return "Charging %.1f s   (line of force)" % _cooldowns[4]
			return "Ready   (beam cracks, shatters glass far)"
		5:
			if _reload_t[5] > 0.0:
				return "Reloading %.1f s" % _reload_t[5]
			return "Shells %d / %d   (airburst, 12 bomblets)" % [_ammo[5], CLUSTER_MAG]
		6:
			if _reload_t[6] > 0.0:
				return "Reloading %.1f s" % _reload_t[6]
			return "Grenades %d / %d   (bounces, 1.8 s fuse)" % [_ammo[6], GRENADE_MAG]
		7:
			if _reload_t[7] > 0.0:
				return "Reloading %.1f s" % _reload_t[7]
			if _singularity != null and is_instance_valid(_singularity) and _singularity.has_method("state_text"):
				return str(_singularity.call("state_text"))
			return "Charges %d / %d   (pulls, then crushes)" % [_ammo[7], SING_MAG]
		8:
			if _reload_t[8] > 0.0:
				return "Reloading %.1f s" % _reload_t[8]
			if _torpedo != null and is_instance_valid(_torpedo) and _torpedo.has_method("state_text"):
				return str(_torpedo.call("state_text"))
			return "Rounds %d / %d   (bores, then chambers)" % [_ammo[8], TORP_MAG]
		_:
			return str(WEAPONS[active]["info"])


func _cooldown_fraction() -> float:
	if _reload_t[active] > 0.0:
		var wait := float(RELOAD_TIME[active])
		if wait > 0.0:
			return clampf(_reload_t[active] / wait, 0.0, 1.0)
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
	if active != 0:
		return
	var model := _models[active]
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

	_glow_violet = StandardMaterial3D.new()
	_glow_violet.albedo_color = Color(0.42, 0.20, 0.85)
	_glow_violet.emission_enabled = true
	_glow_violet.emission = Color(0.52, 0.16, 1.0)
	_glow_violet.emission_energy_multiplier = 3.2
	_glow_violet.roughness = 0.2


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
	_build_nuke(_models[3])
	_build_sonic(_models[4])
	_build_cluster(_models[5])
	_build_grenade(_models[6])
	_build_singularity(_models[7])
	_build_torpedo(_models[8])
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


## A fat launcher with a hazard band and a wide muzzle.
func _build_nuke(model: Node3D) -> void:
	_box(model, Vector3(0.22, 0.20, 0.46), Vector3(0.0, -0.01, -0.05), _metal)
	_cylinder(model, 0.115, 0.34, Vector3(0.0, 0.01, -0.36), _dark, Vector3(90.0, 0.0, 0.0))
	_cylinder(model, 0.125, 0.07, Vector3(0.0, 0.01, -0.54), _accent, Vector3(90.0, 0.0, 0.0))
	_box(model, Vector3(0.08, 0.05, 0.22), Vector3(0.14, 0.07, -0.02), _accent, Vector3(0.0, 0.0, 12.0))
	for i in 3:
		_cylinder(model, 0.016, 0.12, Vector3(-0.06 + i * 0.06, 0.12, -0.30), _glow_red, Vector3(0.0, 0.0, 0.0))
	_box(model, Vector3(0.10, 0.16, 0.12), Vector3(0.0, -0.16, 0.14), _metal, Vector3(-12.0, 0.0, 0.0))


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


## A fat multi-tube pod for the cluster shells.
func _build_cluster(model: Node3D) -> void:
	_box(model, Vector3(0.24, 0.20, 0.30), Vector3(0.0, -0.01, -0.12), _metal)
	for i in 3:
		for j in 3:
			if i == 1 and j == 1:
				continue
			_cylinder(model, 0.035, 0.20, Vector3(-0.07 + i * 0.07, -0.06 + j * 0.06, -0.34), _dark, Vector3(90.0, 0.0, 0.0))
	_box(model, Vector3(0.20, 0.03, 0.06), Vector3(0.0, 0.09, -0.24), _accent)
	_box(model, Vector3(0.08, 0.14, 0.11), Vector3(0.0, -0.15, 0.04), _metal, Vector3(-12.0, 0.0, 0.0))


## A small round grenade held in the hand, with a bright pin ring.
func _build_grenade(model: Node3D) -> void:
	var shell := SphereMesh.new()
	shell.radius = 0.075
	shell.height = 0.15
	shell.radial_segments = 12
	shell.rings = 6
	var ball := MeshInstance3D.new()
	ball.mesh = shell
	ball.material_override = _dark
	ball.position = Vector3(0.0, -0.01, -0.30)
	ball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	model.add_child(ball)
	_box(model, Vector3(0.045, 0.03, 0.045), Vector3(0.0, 0.07, -0.30), _metal)
	_cylinder(model, 0.045, 0.012, Vector3(0.0, 0.095, -0.30), _accent, Vector3(0.0, 0.0, 0.0))
	_box(model, Vector3(0.06, 0.05, 0.10), Vector3(0.0, -0.09, -0.22), _metal, Vector3(-18.0, 0.0, 0.0))


## A dark ring launcher with a violet orb floating in the mouth.
func _build_singularity(model: Node3D) -> void:
	_box(model, Vector3(0.18, 0.16, 0.34), Vector3(0.0, -0.01, 0.0), _metal)
	_cylinder(model, 0.12, 0.22, Vector3(0.0, 0.0, -0.30), _dark, Vector3(90.0, 0.0, 0.0))
	for i in 3:
		var a := TAU * float(i) / 3.0
		_box(model, Vector3(0.035, 0.20, 0.035), Vector3(cos(a) * 0.13, sin(a) * 0.13, -0.40), _metal, Vector3(0.0, 0.0, rad_to_deg(a)))
	var orb := SphereMesh.new()
	orb.radius = 0.085
	orb.height = 0.17
	orb.radial_segments = 12
	orb.rings = 6
	var ball := MeshInstance3D.new()
	ball.mesh = orb
	ball.material_override = _glow_violet
	ball.position = Vector3(0.0, 0.0, -0.46)
	ball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	model.add_child(ball)
	_box(model, Vector3(0.08, 0.03, 0.10), Vector3(0.0, 0.11, -0.22), _glow_violet)


## A fat drill tube with a hot band, so it reads as a boring tool.
func _build_torpedo(model: Node3D) -> void:
	_box(model, Vector3(0.18, 0.16, 0.42), Vector3(0.0, -0.01, 0.0), _metal)
	_cylinder(model, 0.095, 0.34, Vector3(0.0, 0.0, -0.32), _dark, Vector3(90.0, 0.0, 0.0))
	var drill := CylinderMesh.new()
	drill.top_radius = 0.0
	drill.bottom_radius = 0.12
	drill.height = 0.24
	drill.radial_segments = 10
	var cone := MeshInstance3D.new()
	cone.mesh = drill
	cone.material_override = _metal
	cone.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	cone.position = Vector3(0.0, 0.0, -0.56)
	cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	model.add_child(cone)
	_cylinder(model, 0.105, 0.05, Vector3(0.0, 0.0, -0.14), _accent, Vector3(90.0, 0.0, 0.0))
	_cylinder(model, 0.105, 0.05, Vector3(0.0, 0.0, -0.44), _accent, Vector3(90.0, 0.0, 0.0))
	_box(model, Vector3(0.09, 0.14, 0.12), Vector3(0.0, -0.14, 0.14), _metal, Vector3(-12.0, 0.0, 0.0))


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
