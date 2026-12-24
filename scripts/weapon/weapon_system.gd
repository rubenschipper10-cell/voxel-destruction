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

const REST := Vector3(0.29, -0.29, -0.42)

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
## True while a reload must refill the magazine when it ends. The per-shot
## timers set by nuke, cluster, singularity and torpedo leave it false, so they
## stay a cooldown between shots until the magazine is empty.
var _reload_full: Array[bool] = [false, false, false, false, false, false, false, false, false]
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
var _anim := "idle"
var _anim_t := 0.0
var _anim_dur := 0.0
var _sway_t := 0.0
var _bob_t := 0.0
var _bob_amt := 0.0
var _settle_t := SETTLE_TIME
var _settle_amp := 0.0
var _anim_parts: Array[Node3D] = []
var _anim_rest: Array[Transform3D] = []
var _player: CharacterBody3D = null
var _part_rocket_mag: Node3D = null
var _part_rocket_trigger: Node3D = null
var _part_cluster_pod: Node3D = null
var _part_cluster_trigger: Node3D = null
var _part_c4_left: Node3D = null
var _part_c4_button: Node3D = null
var _part_grenade: Node3D = null
var _part_grenade_lever: Node3D = null
var _rest_rocket_mag := Transform3D.IDENTITY
var _rest_rocket_trigger := Transform3D.IDENTITY
var _rest_cluster_pod := Transform3D.IDENTITY
var _rest_cluster_trigger := Transform3D.IDENTITY
var _rest_c4_left := Transform3D.IDENTITY
var _rest_c4_button := Transform3D.IDENTITY
var _rest_grenade := Transform3D.IDENTITY
var _rest_grenade_lever := Transform3D.IDENTITY
var _hud: HUD = null

var _metal: StandardMaterial3D
var _dark: StandardMaterial3D
var _accent: StandardMaterial3D
var _polymer: StandardMaterial3D
var _wood: StandardMaterial3D
var _tape: StandardMaterial3D
var _glass: StandardMaterial3D
var _glow_blue: StandardMaterial3D
var _glow_red: StandardMaterial3D
var _glow_violet: StandardMaterial3D
var _glow_orange: StandardMaterial3D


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
			if mag > 0 and (_reload_full[i] or _ammo[i] <= 0):
				_ammo[i] = mag
			_reload_full[i] = false
			_sync_hud()
	_swing = maxf(0.0, _swing - delta)
	_kick = move_toward(_kick, 0.0, delta * 5.0)
	if _hammer_t > 0.0:
		_hammer_t = maxf(0.0, _hammer_t - delta)
		if _hammer_t <= 0.0:
			_hammer_hits = 0
	_animate_model(delta)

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
	active = index
	_reset_anim()
	if not _models.is_empty():
		_models[active].visible = true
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
		_reload_full[i] = false
	for i in _ammo.size():
		_ammo[i] = int(MAG[i])
	_hammer_hits = 0
	_hammer_t = 0.0
	_hammer_point = Vector3.ZERO
	_singularity = null
	_torpedo = null
	if active != 0:
		set_active(0)
	_reset_anim()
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
	_fire_feedback(1.0, "hammer_swing", HAMMER_SWING)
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
		var prop_mat := VoxelMaterials.METAL if (collider is PropBody and (collider as PropBody).kind in ["car", "barrel", "tanker", "lamp", "bin", "sign", "barrier", "bollard", "railing", "ac"]) else VoxelMaterials.WOOD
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
	_fire_feedback(1.0, "fire_kick", KICK_TIME)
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
		_reload_full[i] = true
		if i == 1:
			_start_anim("rocket_reload", minf(wait, RELOAD_ANIM_CAP))
		elif i == 5:
			_start_anim("cluster_reload", minf(wait, RELOAD_ANIM_CAP))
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
	_fire_feedback(0.35, "c4_place", C4_PLACE_TIME)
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
	_fire_feedback(1.0, "fire_kick", KICK_TIME)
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
	_fire_feedback(0.7, "fire_kick", KICK_TIME)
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
	_fire_feedback(1.0, "fire_kick", KICK_TIME)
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
	if _ammo[5] <= 0:
		_start_anim("cluster_reload", minf(CLUSTER_RELOAD, RELOAD_ANIM_CAP))


# --- grenade -----------------------------------------------------------------

func _fire_grenade() -> void:
	if _reload_t[6] > 0.0:
		return
	if _ammo[6] <= 0:
		_start_reload(6)
		return
	_ammo[6] -= 1
	_fire_feedback(0.6, "grenade_throw", GRENADE_THROW_TIME)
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
	_fire_feedback(1.0, "fire_kick", KICK_TIME)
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
	_fire_feedback(1.0, "fire_kick", KICK_TIME)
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

## View model animation names. IdleSway and WalkBob run all the time; FireKick
## and Settle play after a shot; the rest are the named weapon actions.
const ANIMATION_NAMES := [
	"IdleSway", "WalkBob", "FireKick", "Settle", "HammerSwing",
	"LauncherReload", "ClusterReload", "C4PlacePress", "GrenadeThrow",
]
const ANIM_IDLE := "idle"
const KICK_TIME := 0.30
const SETTLE_TIME := 0.22
const C4_PLACE_TIME := 0.42
const GRENADE_THROW_TIME := 0.42
const RELOAD_ANIM_CAP := 1.0


## Starts a short view animation. The state names are the machine values that
## active_animation() returns; ANIMATION_NAMES holds the names for the docs.
func _start_anim(anim: String, duration: float) -> void:
	_anim = anim
	_anim_t = 0.0
	_anim_dur = maxf(duration, 0.01)
	if _part_grenade != null:
		_part_grenade.visible = true


func _finish_anim() -> void:
	_anim = ANIM_IDLE
	_anim_t = 0.0
	_anim_dur = 0.0


## Visual fire feedback only: kick, settle spring and the primary animation.
func _fire_feedback(strength: float, anim: String, duration: float) -> void:
	_kick = maxf(_kick, strength)
	_settle_t = 0.0
	_settle_amp = 0.016 + 0.020 * strength
	if duration > 0.0:
		_start_anim(anim, duration)


## Clears every view animation state and puts the models back to rest.
func _reset_anim() -> void:
	_anim = ANIM_IDLE
	_anim_t = 0.0
	_anim_dur = 0.0
	_sway_t = 0.0
	_bob_t = 0.0
	_bob_amt = 0.0
	_settle_t = SETTLE_TIME
	_settle_amp = 0.0
	_swing = 0.0
	_kick = 0.0
	position = REST
	rotation = Vector3.ZERO
	for i in _anim_parts.size():
		_anim_parts[i].transform = _anim_rest[i]
	for model in _models:
		model.position = Vector3.ZERO
		model.rotation = Vector3.ZERO
	if _part_grenade != null:
		_part_grenade.visible = true


## The nine animation names, for the model test and the docs.
func animation_names() -> Array[String]:
	var out: Array[String] = []
	for entry in ANIMATION_NAMES:
		out.append(str(entry))
	return out


## Current primary view animation state: idle, hammer_swing, fire_kick,
## rocket_reload, cluster_reload, c4_place or grenade_throw.
func active_animation() -> String:
	return _anim


func animation_time_left() -> float:
	if _anim == ANIM_IDLE:
		return 0.0
	return maxf(0.0, _anim_dur - _anim_t)


func _tick_anim(delta: float) -> void:
	_sway_t += delta
	_settle_t += delta
	if _player == null or not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group("player") as CharacterBody3D
	var moving := false
	if _player != null:
		var flat := Vector2(_player.velocity.x, _player.velocity.z)
		moving = _player.is_on_floor() and flat.length() > 0.35
	_bob_amt = move_toward(_bob_amt, 1.0 if moving else 0.0, delta * 5.0)
	if moving:
		_bob_t += delta * 7.5
	if _anim != ANIM_IDLE:
		_anim_t += delta
		if _anim_t >= _anim_dur:
			_finish_anim()


func _animate_model(delta: float) -> void:
	_tick_anim(delta)
	for i in _anim_parts.size():
		_anim_parts[i].transform = _anim_rest[i]
	if _part_grenade != null:
		_part_grenade.visible = true
	if _models.is_empty():
		return
	var model := _models[active]
	model.position = Vector3.ZERO
	model.rotation = Vector3.ZERO

	# Idle sway and walk bob are small, so the weapon stays in the lower right
	# and never reaches the aim point or the crosshair.
	var sway_p := Vector3(sin(_sway_t * 1.15) * 0.004, sin(_sway_t * 0.85 + 0.7) * 0.005, 0.0)
	var sway_r := Vector3(sin(_sway_t * 0.9) * 0.012, sin(_sway_t * 1.25 + 1.1) * 0.016, sin(_sway_t * 0.7) * 0.008)
	var bob_p := Vector3(cos(_bob_t) * 0.006 * _bob_amt, absf(sin(_bob_t)) * 0.012 * _bob_amt, 0.0)
	var settle := 0.0
	if _settle_t < SETTLE_TIME:
		var fade := 1.0 - _settle_t / SETTLE_TIME
		settle = sin(_settle_t * 46.0) * _settle_amp * fade
	position = REST + sway_p + bob_p + Vector3(0.0, 0.0, _kick * 0.075 + settle * 0.3)
	rotation = Vector3(_kick * 0.14 + settle + sway_r.x, sway_r.y, sway_r.z)

	match _anim:
		"hammer_swing":
			var t := clampf(_anim_t / _anim_dur, 0.0, 1.0)
			# Small wind-up before the hit: the head lifts a little, then drives
			# down through the aim arc and comes back to rest.
			var wind := 0.0
			if t < 0.22:
				wind = sin((t / 0.22) * PI * 0.5)
				model.rotation = Vector3(0.06 * wind, 0.0, 0.03 * wind)
				model.position = Vector3(0.0, 0.006 * wind, 0.020 * wind)
			else:
				var u := (t - 0.22) / 0.78
				var s := sin(u * PI)
				var lift := 0.06 * (1.0 - s)
				model.rotation = Vector3(lift - s * 0.92, 0.0, 0.03 * (1.0 - s) - s * 0.12)
				model.position = Vector3(0.0, 0.006 * (1.0 - s) - s * 0.02, 0.020 * (1.0 - s) - s * 0.10)
		"fire_kick":
			var t := clampf(_anim_t / _anim_dur, 0.0, 1.0)
			var s := sin(t * PI)
			model.position = Vector3(0.0, 0.0, s * 0.022)
			model.rotation = Vector3(-s * 0.05, 0.0, 0.0)
			if active == 1 or active == 5:
				var press := sin(clampf(t / 0.5, 0.0, 1.0) * PI)
				if active == 1 and _part_rocket_trigger != null:
					_part_rocket_trigger.position = _rest_rocket_trigger.origin + Vector3(0.0, 0.0, -0.006 * press)
				elif active == 5 and _part_cluster_trigger != null:
					_part_cluster_trigger.position = _rest_cluster_trigger.origin + Vector3(0.0, 0.0, -0.006 * press)
		"rocket_reload":
			_animate_rocket_reload(model)
		"cluster_reload":
			_animate_cluster_reload(model)
		"c4_place":
			_animate_c4_place(model)
		"grenade_throw":
			_animate_grenade_throw(model)


func _animate_rocket_reload(model: Node3D) -> void:
	var u := clampf(_anim_t / _anim_dur, 0.0, 1.0)
	var out := sin(u * PI)
	model.position = Vector3(-0.025 * out, -0.055 * out, 0.045 * out)
	model.rotation = Vector3(0.22 * out, 0.10 * out, 0.14 * out)
	if _part_rocket_mag != null:
		var drop := sin(clampf((u - 0.18) / 0.52, 0.0, 1.0) * PI)
		_part_rocket_mag.position = _rest_rocket_mag.origin + Vector3(0.0, -0.15 * drop, 0.04 * drop)
		_part_rocket_mag.rotation = _rest_rocket_mag.basis.get_euler() + Vector3(-0.25 * drop, 0.0, 0.0)
	if _part_rocket_trigger != null:
		var pull := sin(clampf(u / 0.16, 0.0, 1.0) * PI)
		_part_rocket_trigger.position = _rest_rocket_trigger.origin + Vector3(0.0, 0.0, -0.006 * pull)


func _animate_cluster_reload(model: Node3D) -> void:
	var u := clampf(_anim_t / _anim_dur, 0.0, 1.0)
	var out := sin(u * PI)
	model.position = Vector3(-0.02 * out, -0.05 * out, 0.04 * out)
	model.rotation = Vector3(0.18 * out, 0.08 * out, 0.12 * out)
	if _part_cluster_pod != null:
		var drop := sin(clampf((u - 0.15) / 0.55, 0.0, 1.0) * PI)
		_part_cluster_pod.position = _rest_cluster_pod.origin + Vector3(0.0, -0.11 * drop, 0.03 * drop)
		_part_cluster_pod.rotation = _rest_cluster_pod.basis.get_euler() + Vector3(0.0, 0.0, 0.9 * drop)
	if _part_cluster_trigger != null:
		var pull := sin(clampf(u / 0.14, 0.0, 1.0) * PI)
		_part_cluster_trigger.position = _rest_cluster_trigger.origin + Vector3(0.0, 0.0, -0.006 * pull)


func _animate_c4_place(model: Node3D) -> void:
	var u := clampf(_anim_t / _anim_dur, 0.0, 1.0)
	var reach := sin(u * PI)
	model.position = Vector3(0.0, -0.045 * reach, -0.15 * reach)
	model.rotation = Vector3(0.12 * reach, -0.05 * reach, 0.0)
	if _part_c4_left != null:
		var lift := sin(clampf(u / 0.85, 0.0, 1.0) * PI)
		_part_c4_left.position = _rest_c4_left.origin + Vector3(0.075 * lift, 0.045 * lift, -0.055 * lift)
		_part_c4_left.rotation = _rest_c4_left.basis.get_euler() + Vector3(-0.20 * lift, 0.15 * lift, 0.0)
	if _part_c4_button != null:
		var press := clampf((u - 0.42) / 0.10, 0.0, 1.0) * clampf((0.88 - u) / 0.12, 0.0, 1.0)
		_part_c4_button.position = _rest_c4_button.origin + Vector3(0.0, -0.012 * press, 0.0)


func _animate_grenade_throw(model: Node3D) -> void:
	var u := clampf(_anim_t / _anim_dur, 0.0, 1.0)
	var wind := sin(clampf(u / 0.40, 0.0, 1.0) * PI * 0.5)
	var go := clampf((u - 0.30) / 0.40, 0.0, 1.0)
	model.position = Vector3(-0.025 * wind, 0.055 * wind - 0.10 * go, 0.07 * wind - 0.17 * go)
	model.rotation = Vector3(-0.35 * wind + 0.65 * go, 0.10 * wind, 0.0)
	if _part_grenade != null:
		_part_grenade.visible = u < 0.62
		_part_grenade.position = _rest_grenade.origin + Vector3(0.0, 0.02 * wind, -0.10 * go)
		_part_grenade.rotation = _rest_grenade.basis.get_euler() + Vector3(0.5 * go, 0.0, 0.0)
	if _part_grenade_lever != null:
		var pop := sin(clampf((u - 0.30) / 0.30, 0.0, 1.0) * PI)
		_part_grenade_lever.position = _rest_grenade_lever.origin + Vector3(0.035 * pop, 0.03 * pop, 0.0)
		_part_grenade_lever.rotation = _rest_grenade_lever.basis.get_euler() + Vector3(0.0, 0.0, -0.8 * pop)


func _make_materials() -> void:
	_metal = StandardMaterial3D.new()
	_metal.resource_name = "metal"
	_metal.albedo_color = Color(0.42, 0.45, 0.48)
	_metal.metallic = 0.85
	_metal.roughness = 0.32

	_dark = StandardMaterial3D.new()
	_dark.resource_name = "dark"
	_dark.albedo_color = Color(0.09, 0.10, 0.11)
	_dark.metallic = 0.6
	_dark.roughness = 0.5

	_polymer = StandardMaterial3D.new()
	_polymer.resource_name = "polymer"
	_polymer.albedo_color = Color(0.11, 0.13, 0.11)
	_polymer.metallic = 0.0
	_polymer.roughness = 0.82

	_wood = StandardMaterial3D.new()
	_wood.resource_name = "wood"
	_wood.albedo_color = Color(0.42, 0.24, 0.11)
	_wood.metallic = 0.0
	_wood.roughness = 0.7

	_tape = StandardMaterial3D.new()
	_tape.resource_name = "tape"
	_tape.albedo_color = Color(0.25, 0.24, 0.20)
	_tape.metallic = 0.0
	_tape.roughness = 0.95

	_glass = StandardMaterial3D.new()
	_glass.resource_name = "glass"
	_glass.albedo_color = Color(0.55, 0.75, 0.85, 0.38)
	_glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_glass.metallic = 0.1
	_glass.roughness = 0.08

	_accent = StandardMaterial3D.new()
	_accent.resource_name = "hazard"
	_accent.albedo_color = Color(0.78, 0.40, 0.13)
	_accent.metallic = 0.55
	_accent.roughness = 0.38
	_accent.emission_enabled = true
	_accent.emission = Color(0.9, 0.35, 0.05)
	_accent.emission_energy_multiplier = 0.35

	_glow_blue = StandardMaterial3D.new()
	_glow_blue.resource_name = "glow_blue"
	_glow_blue.albedo_color = Color(0.35, 0.78, 0.95)
	_glow_blue.emission_enabled = true
	_glow_blue.emission = Color(0.30, 0.75, 1.0)
	_glow_blue.emission_energy_multiplier = 3.0
	_glow_blue.roughness = 0.2

	_glow_red = StandardMaterial3D.new()
	_glow_red.resource_name = "glow_red"
	_glow_red.albedo_color = Color(0.85, 0.15, 0.12)
	_glow_red.emission_enabled = true
	_glow_red.emission = Color(1.0, 0.12, 0.08)
	_glow_red.emission_energy_multiplier = 2.5
	_glow_red.roughness = 0.3

	_glow_violet = StandardMaterial3D.new()
	_glow_violet.resource_name = "glow_violet"
	_glow_violet.albedo_color = Color(0.42, 0.20, 0.85)
	_glow_violet.emission_enabled = true
	_glow_violet.emission = Color(0.52, 0.16, 1.0)
	_glow_violet.emission_energy_multiplier = 3.2
	_glow_violet.roughness = 0.2

	_glow_orange = StandardMaterial3D.new()
	_glow_orange.resource_name = "glow_orange"
	_glow_orange.albedo_color = Color(0.95, 0.55, 0.18)
	_glow_orange.emission_enabled = true
	_glow_orange.emission = Color(1.0, 0.45, 0.10)
	_glow_orange.emission_energy_multiplier = 2.8
	_glow_orange.roughness = 0.25


func _track(node: Node3D) -> Node3D:
	_anim_parts.append(node)
	_anim_rest.append(node.transform)
	return node


func _part(parent: Node3D, part_name: String) -> Node3D:
	var node := Node3D.new()
	node.name = part_name
	parent.add_child(node)
	return node


## Named parts the weapon model test looks up. Their names stay as Node3D
## markers after the static meshes are merged per material.
const NAMED_PARTS := [
	"Hammer_Head", "Hammer_Face", "Hammer_Handle", "Hammer_Wrap_1", "Hammer_Palm", "Hammer_Fingers",
	"Rocket_Tube", "Rocket_Grip", "Rocket_TriggerGuard", "Rocket_SightGlass", "Rocket_SightPost", "Rocket_Tip", "Rocket_MagBody", "Rocket_MagRound",
	"C4_Brick_A", "C4_Brick_C", "C4_Tape_A", "C4_Timer", "C4_TimerScreen", "C4_Wire_A", "C4_Detonator", "C4_DetonatorButton", "C4_LeftHand",
	"Nuke_Tube", "Nuke_BraceTop", "Nuke_BraceSideA", "Nuke_BraceSideB", "Nuke_Warhead", "Nuke_WarheadBand", "Nuke_MuzzleRing", "Nuke_Grip",
	"Sonic_Body", "Sonic_Barrel", "Sonic_Ring_1", "Sonic_Ring_2", "Sonic_Ring_3", "Sonic_Ring_4", "Sonic_EmitterMouth", "Sonic_Grip",
	"Cluster_Body", "Cluster_Collar", "Cluster_Tube_1", "Cluster_Tube_8", "Cluster_CenterLug", "Cluster_Grip",
	"Grenade_Body", "Grenade_Band", "Grenade_Cap", "Grenade_LeverTop", "Grenade_LeverArm", "Grenade_PinRing", "Grenade_Pin", "Grenade_Palm",
	"Sing_Core", "Sing_Coil_1", "Sing_Coil_2", "Sing_Coil_3", "Sing_Barrel", "Sing_Tank", "Sing_TankGlow", "Sing_Grip",
	"Torp_Drill", "Torp_DrillCollar", "Torp_Fin_1", "Torp_Fin_2", "Torp_Fin_3", "Torp_Fin_4", "Torp_Nozzle", "Torp_ExhaustGlow", "Torp_Body", "Torp_Grip",
]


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
	_merge_models()
	_models[active].visible = true


## Bake every static part of one group into one mesh per material. Animated
## parts and their pivots keep their own nodes, so the pose code is unchanged.
func _merge_models() -> void:
	var keep_markers := {}
	for part_name in NAMED_PARTS:
		keep_markers[str(part_name)] = true
	for model in _models:
		# Static parts sit directly under the model; animated pivots are tracked
		# Node3D or MeshInstance3D nodes that stay separate.
		_merge_group(model, model, keep_markers)
		for anim in _anim_parts:
			if anim != null and anim is Node3D and anim.get_parent() == model and not (anim is MeshInstance3D):
				_merge_group(anim as Node3D, model, keep_markers)


func _merge_group(container: Node3D, model: Node3D, keep_markers: Dictionary) -> void:
	var buckets := {}
	var tracked_mesh := {}
	for anim in _anim_parts:
		if anim != null and anim is MeshInstance3D:
			tracked_mesh[anim] = true
	for child in container.get_children():
		if not (child is MeshInstance3D):
			continue
		if tracked_mesh.has(child):
			continue
		var mi := child as MeshInstance3D
		if mi.mesh == null:
			continue
		var mat := mi.material_override as Material
		var key := String(mat.resource_name) if mat != null else "none"
		if not buckets.has(key):
			buckets[key] = {"mat": mat, "parts": []}
		(buckets[key]["parts"] as Array).append(mi)
	if buckets.is_empty():
		return
	for key in buckets.keys():
		var bucket: Dictionary = buckets[key]
		var parts: Array = bucket["parts"]
		if parts.is_empty():
			continue
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for entry in parts:
			var mi := entry as MeshInstance3D
			st.append_from(mi.mesh, 0, mi.transform)
		var merged_mesh := st.commit()
		var markers: Array = []
		for entry in parts:
			var mi := entry as MeshInstance3D
			if keep_markers.has(String(mi.name)):
				var marker := Node3D.new()
				marker.name = String(mi.name)
				marker.transform = container.transform * mi.transform
				markers.append(marker)
			container.remove_child(mi)
			mi.queue_free()
		for marker in markers:
			model.add_child(marker)
		var merged := MeshInstance3D.new()
		merged.name = "Static_%s" % key
		merged.mesh = merged_mesh
		merged.material_override = bucket["mat"]
		merged.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		container.add_child(merged)


## Steel head, wood handle with tape grip and a gloved hand on the handle.
func _build_hammer(model: Node3D) -> void:
	_cylinder(model, "Hammer_Handle", 0.022, 0.46, Vector3(0.0, -0.05, -0.17), _wood, Vector3(90.0, 0.0, 0.0))
	for i in 3:
		_cylinder(model, "Hammer_Wrap_%d" % (i + 1), 0.027, 0.04, Vector3(0.0, -0.05, -0.055 * float(i)), _tape, Vector3(90.0, 0.0, 0.0))
	_box(model, "Hammer_Head", Vector3(0.10, 0.12, 0.22), Vector3(0.0, 0.005, -0.44), _metal, Vector3(-10.0, 0.0, 0.0))
	_box(model, "Hammer_Face", Vector3(0.112, 0.132, 0.035), Vector3(0.0, 0.01, -0.555), _metal, Vector3(-10.0, 0.0, 0.0))
	_prism(model, "Hammer_Claw", Vector3(0.09, 0.10, 0.12), Vector3(0.0, 0.072, -0.335), _metal, Vector3(-30.0, 0.0, 0.0), 0.2)
	_box(model, "Hammer_NeckBand", Vector3(0.075, 0.045, 0.035), Vector3(0.0, -0.01, -0.325), _accent, Vector3(-10.0, 0.0, 0.0))
	_box(model, "Hammer_Palm", Vector3(0.085, 0.10, 0.10), Vector3(0.0, -0.085, -0.035), _polymer, Vector3(-10.0, 0.0, 0.0))
	_box(model, "Hammer_Fingers", Vector3(0.095, 0.038, 0.085), Vector3(0.005, -0.13, -0.015), _polymer, Vector3(-10.0, 0.0, 8.0))
	_capsule(model, "Hammer_Thumb", 0.018, 0.075, Vector3(0.042, -0.085, -0.06), _polymer, Vector3(0.0, 0.0, -55.0))
	_capsule(model, "Hammer_Sleeve", 0.055, 0.20, Vector3(0.03, -0.16, 0.12), _polymer, Vector3(62.0, 0.0, 8.0))


## Launcher: tube, receiver, grip, trigger guard, sight glass, rocket tip and
## a magazine round that drops and returns on reload.
func _build_rocket(model: Node3D) -> void:
	_cylinder(model, "Rocket_Tube", 0.062, 0.52, Vector3(0.0, 0.01, -0.20), _dark, Vector3(90.0, 0.0, 0.0))
	_cylinder(model, "Rocket_MuzzleRing", 0.075, 0.05, Vector3(0.0, 0.01, -0.46), _metal, Vector3(90.0, 0.0, 0.0))
	_cylinder(model, "Rocket_RearRing", 0.072, 0.04, Vector3(0.0, 0.01, 0.06), _metal, Vector3(90.0, 0.0, 0.0))
	_box(model, "Rocket_Receiver", Vector3(0.15, 0.115, 0.16), Vector3(0.0, -0.005, -0.08), _polymer)
	_box(model, "Rocket_HazardBand", Vector3(0.132, 0.018, 0.045), Vector3(0.0, 0.068, -0.26), _accent)
	_box(model, "Rocket_Grip", Vector3(0.055, 0.15, 0.07), Vector3(0.0, -0.13, 0.03), _polymer, Vector3(-12.0, 0.0, 0.0))
	_torus(model, "Rocket_TriggerGuard", 0.026, 0.040, Vector3(0.0, -0.145, -0.01), _metal, Vector3(0.0, 90.0, 0.0))
	var trigger := _box(model, "Rocket_Trigger", Vector3(0.016, 0.05, 0.018), Vector3(0.0, -0.105, -0.02), _metal, Vector3(18.0, 0.0, 0.0))
	_part_rocket_trigger = _track(trigger)
	_rest_rocket_trigger = trigger.transform
	_box(model, "Rocket_SightBase", Vector3(0.055, 0.028, 0.075), Vector3(0.0, 0.085, -0.12), _dark)
	_box(model, "Rocket_SightGlass", Vector3(0.040, 0.040, 0.010), Vector3(0.0, 0.112, -0.145), _glass)
	_cylinder(model, "Rocket_SightPost", 0.005, 0.045, Vector3(0.0, 0.105, -0.055), _metal)
	_cylinder(model, "Rocket_TipBody", 0.045, 0.10, Vector3(0.0, 0.01, -0.50), _polymer, Vector3(90.0, 0.0, 0.0))
	_cylinder(model, "Rocket_Tip", 0.045, 0.11, Vector3(0.0, 0.01, -0.585), _accent, Vector3(-90.0, 0.0, 0.0), 0.0)
	_sphere(model, "Rocket_TipFuse", 0.012, Vector3(0.0, 0.01, -0.60), _glow_orange)
	_box(model, "Rocket_Palm", Vector3(0.075, 0.095, 0.095), Vector3(0.0, -0.19, 0.045), _polymer, Vector3(-12.0, 0.0, 0.0))
	_box(model, "Rocket_Fingers", Vector3(0.085, 0.038, 0.085), Vector3(0.005, -0.155, 0.005), _polymer, Vector3(-12.0, 0.0, 6.0))
	_capsule(model, "Rocket_Thumb", 0.017, 0.07, Vector3(0.04, -0.13, 0.02), _polymer, Vector3(0.0, 0.0, -55.0))
	var mag := _part(model, "Rocket_Mag")
	_part_rocket_mag = _track(mag)
	_rest_rocket_mag = mag.transform
	_cylinder(mag, "Rocket_MagBody", 0.040, 0.22, Vector3(0.0, -0.095, -0.10), _metal, Vector3(90.0, 0.0, 0.0))
	_cylinder(mag, "Rocket_MagRound", 0.032, 0.19, Vector3(0.0, -0.095, -0.115), _dark, Vector3(90.0, 0.0, 0.0))


## C4: three olive brick blocks, two tape bands, timer with glass screen and
## red LED, three wires, and a detonator with a press button in the left hand.
func _build_c4(model: Node3D) -> void:
	for i in 3:
		_box(model, "C4_Brick_%s" % ["A", "B", "C"][i], Vector3(0.07, 0.10, 0.19), Vector3(-0.075 + 0.075 * float(i), 0.0, -0.21), _polymer)
	_box(model, "C4_Tape_A", Vector3(0.235, 0.106, 0.035), Vector3(0.0, 0.0, -0.145), _tape)
	_box(model, "C4_Tape_B", Vector3(0.235, 0.106, 0.035), Vector3(0.0, 0.0, -0.275), _tape)
	_box(model, "C4_Timer", Vector3(0.085, 0.045, 0.12), Vector3(0.03, 0.075, -0.21), _dark)
	_box(model, "C4_TimerScreen", Vector3(0.050, 0.010, 0.07), Vector3(0.03, 0.100, -0.21), _glass)
	_sphere(model, "C4_TimerLed", 0.008, Vector3(0.082, 0.098, -0.17), _glow_red)
	_cylinder(model, "C4_Wire_A", 0.005, 0.11, Vector3(-0.015, 0.065, -0.23), _glow_red, Vector3(0.0, 0.0, 70.0))
	_cylinder(model, "C4_Wire_B", 0.005, 0.10, Vector3(-0.01, 0.085, -0.18), _dark, Vector3(60.0, 0.0, -30.0))
	_cylinder(model, "C4_Wire_C", 0.005, 0.09, Vector3(-0.02, 0.075, -0.26), _glow_orange, Vector3(30.0, 0.0, 60.0))
	var left := _part(model, "Hand_L")
	_part_c4_left = _track(left)
	_rest_c4_left = left.transform
	_box(left, "C4_LeftHand", Vector3(0.065, 0.08, 0.075), Vector3(-0.20, -0.14, -0.16), _polymer, Vector3(0.0, 0.0, -15.0))
	_box(left, "C4_LeftFingers", Vector3(0.075, 0.032, 0.065), Vector3(-0.185, -0.095, -0.135), _polymer, Vector3(0.0, 0.0, -15.0))
	_box(left, "C4_Detonator", Vector3(0.05, 0.09, 0.055), Vector3(-0.20, -0.09, -0.165), _dark)
	_cylinder(left, "C4_DetonatorAntenna", 0.004, 0.085, Vector3(-0.225, -0.005, -0.175), _metal)
	_sphere(left, "C4_DetonatorLed", 0.008, Vector3(-0.175, -0.045, -0.14), _glow_red)
	var button := _cylinder(left, "C4_DetonatorButton", 0.012, 0.018, Vector3(-0.20, -0.034, -0.165), _accent)
	_part_c4_button = _track(button)
	_rest_c4_button = button.transform
	_box(model, "C4_RightPalm", Vector3(0.07, 0.085, 0.09), Vector3(0.09, -0.08, -0.02), _polymer, Vector3(-14.0, 0.0, 0.0))
	_box(model, "C4_RightFingers", Vector3(0.08, 0.034, 0.08), Vector3(0.085, -0.055, -0.075), _polymer, Vector3(-14.0, 0.0, 8.0))
	_capsule(model, "C4_RightThumb", 0.016, 0.065, Vector3(0.045, -0.04, -0.06), _polymer, Vector3(0.0, 0.0, 55.0))


## Heavy nuke launcher: fat tube, three braces, warhead in the muzzle, sight,
## two red charge lights, grips and a gloved hand.
func _build_nuke(model: Node3D) -> void:
	_cylinder(model, "Nuke_Tube", 0.105, 0.50, Vector3(0.0, 0.01, -0.22), _dark, Vector3(90.0, 0.0, 0.0))
	_cylinder(model, "Nuke_MuzzleRing", 0.118, 0.06, Vector3(0.0, 0.01, -0.48), _metal, Vector3(90.0, 0.0, 0.0))
	_cylinder(model, "Nuke_RearCap", 0.112, 0.05, Vector3(0.0, 0.01, 0.04), _metal, Vector3(90.0, 0.0, 0.0))
	_box(model, "Nuke_BraceTop", Vector3(0.24, 0.028, 0.075), Vector3(0.0, 0.095, -0.14), _metal)
	_box(model, "Nuke_BraceSideA", Vector3(0.028, 0.21, 0.075), Vector3(-0.105, 0.0, -0.14), _metal)
	_box(model, "Nuke_BraceSideB", Vector3(0.028, 0.21, 0.075), Vector3(0.105, 0.0, -0.14), _metal)
	_sphere(model, "Nuke_Warhead", 0.082, Vector3(0.0, 0.01, -0.53), _metal, Vector3(1.0, 1.0, 1.35))
	_cylinder(model, "Nuke_WarheadBand", 0.086, 0.045, Vector3(0.0, 0.01, -0.555), _accent, Vector3(90.0, 0.0, 0.0))
	_sphere(model, "Nuke_WarheadFuze", 0.018, Vector3(0.0, 0.01, -0.635), _glow_red)
	_box(model, "Nuke_SightBase", Vector3(0.06, 0.032, 0.12), Vector3(0.0, 0.115, -0.05), _dark)
	_box(model, "Nuke_SightGlass", Vector3(0.044, 0.014, 0.05), Vector3(0.0, 0.132, -0.05), _glass)
	_sphere(model, "Nuke_ChargeLightA", 0.012, Vector3(-0.055, 0.10, 0.0), _glow_red)
	_sphere(model, "Nuke_ChargeLightB", 0.012, Vector3(0.055, 0.10, 0.0), _glow_red)
	_box(model, "Nuke_Grip", Vector3(0.065, 0.17, 0.075), Vector3(0.0, -0.155, 0.08), _polymer, Vector3(-12.0, 0.0, 0.0))
	_torus(model, "Nuke_TriggerGuard", 0.028, 0.042, Vector3(0.0, -0.16, 0.03), _metal, Vector3(0.0, 90.0, 0.0))
	_box(model, "Nuke_Trigger", Vector3(0.016, 0.05, 0.018), Vector3(0.0, -0.125, 0.04), _metal, Vector3(18.0, 0.0, 0.0))
	_box(model, "Nuke_Foregrip", Vector3(0.05, 0.12, 0.06), Vector3(0.0, -0.13, -0.22), _polymer, Vector3(8.0, 0.0, 0.0))
	_box(model, "Nuke_Palm", Vector3(0.08, 0.10, 0.10), Vector3(0.0, -0.215, 0.09), _polymer, Vector3(-12.0, 0.0, 0.0))
	_box(model, "Nuke_Fingers", Vector3(0.09, 0.04, 0.09), Vector3(0.004, -0.18, 0.045), _polymer, Vector3(-12.0, 0.0, 6.0))
	_capsule(model, "Nuke_Thumb", 0.018, 0.075, Vector3(0.045, -0.155, 0.06), _polymer, Vector3(0.0, 0.0, -55.0))


## Sonic gun: body, rail, barrel, four stacked emitter rings that step outward,
## a glowing mouth and cell, gauge, grip and hand.
func _build_sonic(model: Node3D) -> void:
	_box(model, "Sonic_Body", Vector3(0.14, 0.13, 0.32), Vector3(0.0, -0.01, -0.05), _dark)
	_box(model, "Sonic_Rail", Vector3(0.05, 0.024, 0.26), Vector3(0.0, 0.068, -0.08), _metal)
	_cylinder(model, "Sonic_Barrel", 0.042, 0.28, Vector3(0.0, -0.01, -0.30), _metal, Vector3(90.0, 0.0, 0.0))
	for i in 4:
		_torus(model, "Sonic_Ring_%d" % (i + 1), 0.038, 0.064 + 0.014 * float(i), Vector3(0.0, -0.01, -0.20 - 0.07 * float(i)), _metal, Vector3(90.0, 0.0, 0.0))
	_cylinder(model, "Sonic_EmitterMouth", 0.072, 0.03, Vector3(0.0, -0.01, -0.465), _glow_blue, Vector3(90.0, 0.0, 0.0))
	_box(model, "Sonic_Gauge", Vector3(0.035, 0.012, 0.075), Vector3(0.045, 0.046, -0.09), _glass)
	_cylinder(model, "Sonic_Cell", 0.022, 0.11, Vector3(0.047, 0.03, 0.06), _glow_blue, Vector3(90.0, 0.0, 0.0))
	_box(model, "Sonic_Grip", Vector3(0.055, 0.15, 0.07), Vector3(0.0, -0.115, 0.02), _polymer, Vector3(-12.0, 0.0, 0.0))
	_torus(model, "Sonic_TriggerGuard", 0.024, 0.037, Vector3(0.0, -0.12, -0.045), _metal, Vector3(0.0, 90.0, 0.0))
	_box(model, "Sonic_Trigger", Vector3(0.015, 0.045, 0.016), Vector3(0.0, -0.095, -0.035), _metal, Vector3(18.0, 0.0, 0.0))
	_box(model, "Sonic_Palm", Vector3(0.075, 0.095, 0.095), Vector3(0.0, -0.18, 0.035), _polymer, Vector3(-12.0, 0.0, 0.0))
	_box(model, "Sonic_Fingers", Vector3(0.085, 0.036, 0.08), Vector3(0.005, -0.15, 0.0), _polymer, Vector3(-12.0, 0.0, 6.0))
	_capsule(model, "Sonic_Thumb", 0.017, 0.07, Vector3(0.04, -0.12, 0.02), _polymer, Vector3(0.0, 0.0, -55.0))


## Cluster launcher: body and collar, a pod of eight tubes around a centre lug
## that drops and rolls on reload, hazard band, sight, grips and hand.
func _build_cluster(model: Node3D) -> void:
	_box(model, "Cluster_Body", Vector3(0.22, 0.19, 0.30), Vector3(0.0, 0.0, -0.08), _metal)
	_box(model, "Cluster_Collar", Vector3(0.24, 0.21, 0.05), Vector3(0.0, 0.0, -0.215), _dark)
	var pod := _part(model, "Pod")
	_part_cluster_pod = _track(pod)
	_rest_cluster_pod = pod.transform
	var tube_positions: Array[Vector2] = [
		Vector2(-0.065, -0.06), Vector2(0.0, -0.06), Vector2(0.065, -0.06),
		Vector2(-0.065, 0.0), Vector2(0.065, 0.0),
		Vector2(-0.065, 0.06), Vector2(0.0, 0.06), Vector2(0.065, 0.06),
	]
	for i in tube_positions.size():
		var p := tube_positions[i]
		_cylinder(pod, "Cluster_Tube_%d" % (i + 1), 0.033, 0.21, Vector3(p.x, p.y, -0.335), _dark, Vector3(90.0, 0.0, 0.0))
	_cylinder(pod, "Cluster_CenterLug", 0.030, 0.16, Vector3(0.0, 0.0, -0.33), _metal, Vector3(90.0, 0.0, 0.0))
	_box(model, "Cluster_HazardBand", Vector3(0.225, 0.028, 0.05), Vector3(0.0, 0.088, -0.13), _accent)
	_box(model, "Cluster_SightBase", Vector3(0.045, 0.026, 0.075), Vector3(0.0, 0.106, -0.10), _dark)
	_box(model, "Cluster_SightGlass", Vector3(0.034, 0.030, 0.010), Vector3(0.0, 0.132, -0.12), _glass)
	_box(model, "Cluster_Grip", Vector3(0.06, 0.15, 0.07), Vector3(0.0, -0.145, 0.05), _polymer, Vector3(-12.0, 0.0, 0.0))
	_torus(model, "Cluster_TriggerGuard", 0.025, 0.038, Vector3(0.0, -0.155, 0.0), _metal, Vector3(0.0, 90.0, 0.0))
	var trigger := _box(model, "Cluster_Trigger", Vector3(0.016, 0.05, 0.018), Vector3(0.0, -0.12, 0.0), _metal, Vector3(18.0, 0.0, 0.0))
	_part_cluster_trigger = _track(trigger)
	_rest_cluster_trigger = trigger.transform
	_box(model, "Cluster_Foregrip", Vector3(0.05, 0.11, 0.06), Vector3(0.0, -0.13, -0.17), _polymer, Vector3(8.0, 0.0, 0.0))
	_box(model, "Cluster_Palm", Vector3(0.078, 0.095, 0.095), Vector3(0.0, -0.205, 0.06), _polymer, Vector3(-12.0, 0.0, 0.0))
	_box(model, "Cluster_Fingers", Vector3(0.088, 0.036, 0.085), Vector3(0.004, -0.17, 0.015), _polymer, Vector3(-12.0, 0.0, 6.0))
	_capsule(model, "Cluster_Thumb", 0.017, 0.07, Vector3(0.042, -0.14, 0.035), _polymer, Vector3(0.0, 0.0, -55.0))


## Grenade: round green body with a metal band, cap, lever, pin and pin ring,
## held in a gloved hand that winds up and throws.
func _build_grenade(model: Node3D) -> void:
	var gre := _part(model, "Grenade")
	_part_grenade = _track(gre)
	_rest_grenade = gre.transform
	_sphere(gre, "Grenade_Body", 0.068, Vector3(0.0, -0.01, -0.29), _polymer, Vector3(1.0, 1.15, 1.0))
	_cylinder(gre, "Grenade_Band", 0.069, 0.018, Vector3(0.0, -0.01, -0.29), _metal)
	_cylinder(gre, "Grenade_Cap", 0.027, 0.04, Vector3(0.0, 0.068, -0.29), _metal)
	_box(gre, "Grenade_LeverTop", Vector3(0.058, 0.014, 0.03), Vector3(0.022, 0.086, -0.29), _metal)
	var lever := _box(gre, "Grenade_LeverArm", Vector3(0.016, 0.095, 0.03), Vector3(0.052, 0.035, -0.29), _metal, Vector3(0.0, 0.0, -7.0))
	_part_grenade_lever = _track(lever)
	_rest_grenade_lever = lever.transform
	_torus(gre, "Grenade_PinRing", 0.018, 0.029, Vector3(0.092, 0.086, -0.285), _metal, Vector3(90.0, 0.0, 0.0))
	_cylinder(gre, "Grenade_Pin", 0.004, 0.06, Vector3(0.063, 0.086, -0.29), _metal, Vector3(0.0, 0.0, 90.0))
	_box(model, "Grenade_Palm", Vector3(0.08, 0.095, 0.09), Vector3(0.0, -0.085, -0.205), _polymer, Vector3(-12.0, 0.0, 0.0))
	_box(model, "Grenade_Fingers", Vector3(0.095, 0.034, 0.07), Vector3(0.0, -0.052, -0.235), _polymer, Vector3(-18.0, 0.0, 6.0))
	_capsule(model, "Grenade_Thumb", 0.017, 0.07, Vector3(-0.055, -0.055, -0.25), _polymer, Vector3(0.0, 0.0, 55.0))
	_capsule(model, "Grenade_Sleeve", 0.052, 0.17, Vector3(0.025, -0.14, -0.10), _polymer, Vector3(62.0, 0.0, 8.0))


## Singularity device: body, barrel, muzzle ring, three copper coils, violet
## core in the mouth, glass tank with a glow inside, grip and hand.
func _build_singularity(model: Node3D) -> void:
	_box(model, "Sing_Body", Vector3(0.16, 0.15, 0.34), Vector3(0.0, 0.0, -0.01), _metal)
	_cylinder(model, "Sing_Barrel", 0.10, 0.22, Vector3(0.0, 0.0, -0.30), _dark, Vector3(90.0, 0.0, 0.0))
	_cylinder(model, "Sing_MuzzleRing", 0.115, 0.045, Vector3(0.0, 0.0, -0.42), _metal, Vector3(90.0, 0.0, 0.0))
	for i in 3:
		_torus(model, "Sing_Coil_%d" % (i + 1), 0.10, 0.14, Vector3(0.0, 0.0, -0.24 - 0.06 * float(i)), _accent, Vector3(90.0, 0.0, 0.0))
	_sphere(model, "Sing_Core", 0.075, Vector3(0.0, 0.0, -0.465), _glow_violet)
	_cylinder(model, "Sing_Tank", 0.032, 0.13, Vector3(0.0, 0.105, -0.08), _glass, Vector3(90.0, 0.0, 0.0))
	_cylinder(model, "Sing_TankGlow", 0.018, 0.11, Vector3(0.0, 0.105, -0.08), _glow_violet, Vector3(90.0, 0.0, 0.0))
	_box(model, "Sing_Grip", Vector3(0.055, 0.145, 0.07), Vector3(0.0, -0.13, 0.07), _polymer, Vector3(-12.0, 0.0, 0.0))
	_torus(model, "Sing_TriggerGuard", 0.024, 0.037, Vector3(0.0, -0.13, 0.0), _metal, Vector3(0.0, 90.0, 0.0))
	_box(model, "Sing_Trigger", Vector3(0.015, 0.045, 0.016), Vector3(0.0, -0.105, 0.01), _metal, Vector3(18.0, 0.0, 0.0))
	_box(model, "Sing_Palm", Vector3(0.075, 0.095, 0.095), Vector3(0.0, -0.195, 0.08), _polymer, Vector3(-12.0, 0.0, 0.0))
	_box(model, "Sing_Fingers", Vector3(0.085, 0.036, 0.08), Vector3(0.004, -0.16, 0.035), _polymer, Vector3(-12.0, 0.0, 6.0))
	_capsule(model, "Sing_Thumb", 0.017, 0.07, Vector3(0.04, -0.13, 0.05), _polymer, Vector3(0.0, 0.0, -55.0))


## Tunnel torpedo: body, fat tube with hot bands, steel drill cone with a
## collar, four custom-mesh fins, rear nozzle with exhaust glow, grips and hand.
func _build_torpedo(model: Node3D) -> void:
	_box(model, "Torp_Body", Vector3(0.16, 0.14, 0.40), Vector3(0.0, 0.0, 0.0), _metal)
	_cylinder(model, "Torp_Tube", 0.085, 0.34, Vector3(0.0, 0.0, -0.32), _dark, Vector3(90.0, 0.0, 0.0))
	_cylinder(model, "Torp_DrillCollar", 0.105, 0.045, Vector3(0.0, 0.0, -0.435), _metal, Vector3(90.0, 0.0, 0.0))
	_cylinder(model, "Torp_Drill", 0.10, 0.24, Vector3(0.0, 0.0, -0.58), _metal, Vector3(-90.0, 0.0, 0.0), 0.0)
	_cylinder(model, "Torp_HotBandA", 0.093, 0.04, Vector3(0.0, 0.0, -0.25), _glow_orange, Vector3(90.0, 0.0, 0.0))
	_cylinder(model, "Torp_HotBandB", 0.093, 0.04, Vector3(0.0, 0.0, -0.37), _glow_orange, Vector3(90.0, 0.0, 0.0))
	var fin_tris := _fin_tris(0.14, 0.075, 0.012)
	_tri_mesh(model, "Torp_Fin_1", fin_tris, Vector3(0.0, 0.055, 0.10), _metal)
	_tri_mesh(model, "Torp_Fin_2", fin_tris, Vector3(0.055, 0.0, 0.10), _metal, Vector3(0.0, 0.0, -90.0))
	_tri_mesh(model, "Torp_Fin_3", fin_tris, Vector3(0.0, -0.055, 0.10), _metal, Vector3(0.0, 0.0, 180.0))
	_tri_mesh(model, "Torp_Fin_4", fin_tris, Vector3(-0.055, 0.0, 0.10), _metal, Vector3(0.0, 0.0, 90.0))
	_cylinder(model, "Torp_Nozzle", 0.07, 0.075, Vector3(0.0, 0.0, 0.235), _dark, Vector3(90.0, 0.0, 0.0), 0.092)
	_cylinder(model, "Torp_ExhaustGlow", 0.05, 0.02, Vector3(0.0, 0.0, 0.275), _glow_orange, Vector3(90.0, 0.0, 0.0))
	_box(model, "Torp_Grip", Vector3(0.06, 0.15, 0.07), Vector3(0.0, -0.135, 0.10), _polymer, Vector3(-12.0, 0.0, 0.0))
	_torus(model, "Torp_TriggerGuard", 0.026, 0.040, Vector3(0.0, -0.14, 0.04), _metal, Vector3(0.0, 90.0, 0.0))
	_box(model, "Torp_Trigger", Vector3(0.016, 0.048, 0.018), Vector3(0.0, -0.115, 0.05), _metal, Vector3(18.0, 0.0, 0.0))
	_box(model, "Torp_Foregrip", Vector3(0.05, 0.115, 0.06), Vector3(0.0, -0.12, -0.12), _polymer, Vector3(8.0, 0.0, 0.0))
	_box(model, "Torp_Palm", Vector3(0.078, 0.095, 0.095), Vector3(0.0, -0.20, 0.11), _polymer, Vector3(-12.0, 0.0, 0.0))
	_box(model, "Torp_Fingers", Vector3(0.088, 0.036, 0.085), Vector3(0.004, -0.165, 0.065), _polymer, Vector3(-12.0, 0.0, 6.0))
	_capsule(model, "Torp_Thumb", 0.017, 0.07, Vector3(0.042, -0.13, 0.08), _polymer, Vector3(0.0, 0.0, -55.0))


func _mesh_instance(parent: Node3D, part_name: String, mesh: Mesh, pos: Vector3, mat: Material, rot_deg := Vector3.ZERO) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = part_name
	instance.mesh = mesh
	instance.material_override = mat
	instance.position = pos
	instance.rotation_degrees = rot_deg
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
	return instance


func _box(parent: Node3D, part_name: String, size: Vector3, pos: Vector3, mat: Material, rot_deg := Vector3.ZERO) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return _mesh_instance(parent, part_name, mesh, pos, mat, rot_deg)


func _cylinder(parent: Node3D, part_name: String, radius: float, height: float, pos: Vector3, mat: Material, rot_deg := Vector3.ZERO, top_radius := -1.0) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = top_radius if top_radius >= 0.0 else radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 12
	mesh.rings = 2
	return _mesh_instance(parent, part_name, mesh, pos, mat, rot_deg)


func _sphere(parent: Node3D, part_name: String, radius: float, pos: Vector3, mat: Material, scale := Vector3.ONE, rot_deg := Vector3.ZERO) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 10
	mesh.rings = 5
	var instance := _mesh_instance(parent, part_name, mesh, pos, mat, rot_deg)
	instance.scale = scale
	return instance


func _capsule(parent: Node3D, part_name: String, radius: float, height: float, pos: Vector3, mat: Material, rot_deg := Vector3.ZERO) -> MeshInstance3D:
	var mesh := CapsuleMesh.new()
	mesh.radius = radius
	mesh.height = height
	mesh.radial_segments = 8
	mesh.rings = 3
	return _mesh_instance(parent, part_name, mesh, pos, mat, rot_deg)


func _torus(parent: Node3D, part_name: String, inner: float, outer: float, pos: Vector3, mat: Material, rot_deg := Vector3.ZERO) -> MeshInstance3D:
	var mesh := TorusMesh.new()
	mesh.inner_radius = inner
	mesh.outer_radius = outer
	mesh.rings = 12
	mesh.ring_segments = 6
	return _mesh_instance(parent, part_name, mesh, pos, mat, rot_deg)


func _prism(parent: Node3D, part_name: String, size: Vector3, pos: Vector3, mat: Material, rot_deg := Vector3.ZERO, left_to_right := 0.5) -> MeshInstance3D:
	var mesh := PrismMesh.new()
	mesh.size = size
	mesh.left_to_right = left_to_right
	return _mesh_instance(parent, part_name, mesh, pos, mat, rot_deg)


## Small custom mesh arrays for the torpedo fins: a thin triangular wedge.
func _fin_tris(length: float, height: float, thick: float) -> Array[Vector3]:
	var w := thick * 0.5
	var z0 := -length * 0.5
	var z1 := length * 0.5
	var out: Array[Vector3] = []
	# Side faces (-X and +X).
	out.append(Vector3(-w, 0.0, z0))
	out.append(Vector3(-w, 0.0, z1))
	out.append(Vector3(-w, height, z1))
	out.append(Vector3(w, 0.0, z0))
	out.append(Vector3(w, height, z1))
	out.append(Vector3(w, 0.0, z1))
	# Bottom face.
	out.append(Vector3(-w, 0.0, z0))
	out.append(Vector3(w, 0.0, z0))
	out.append(Vector3(w, 0.0, z1))
	out.append(Vector3(-w, 0.0, z0))
	out.append(Vector3(w, 0.0, z1))
	out.append(Vector3(-w, 0.0, z1))
	# Rear face.
	out.append(Vector3(-w, 0.0, z1))
	out.append(Vector3(w, 0.0, z1))
	out.append(Vector3(w, height, z1))
	out.append(Vector3(-w, 0.0, z1))
	out.append(Vector3(w, height, z1))
	out.append(Vector3(-w, height, z1))
	# Sloped top face.
	out.append(Vector3(-w, 0.0, z0))
	out.append(Vector3(-w, height, z1))
	out.append(Vector3(w, height, z1))
	out.append(Vector3(-w, 0.0, z0))
	out.append(Vector3(w, height, z1))
	out.append(Vector3(w, 0.0, z0))
	return out


func _tri_mesh(parent: Node3D, part_name: String, tris: Array[Vector3], pos: Vector3, mat: Material, rot_deg := Vector3.ZERO) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(0, tris.size(), 3):
		var a: Vector3 = tris[i]
		var b: Vector3 = tris[i + 1]
		var c: Vector3 = tris[i + 2]
		var normal := (b - a).cross(c - a).normalized()
		st.set_normal(normal)
		st.add_vertex(a)
		st.set_normal(normal)
		st.add_vertex(b)
		st.set_normal(normal)
		st.add_vertex(c)
	var mesh := st.commit()
	return _mesh_instance(parent, part_name, mesh, pos, mat, rot_deg)
