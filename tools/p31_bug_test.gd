extends SceneTree

## Piece 31 focused bug proofs. Each check names one real bug fixed in this
## piece and fails on the pre-fix tree, then passes on the fixed tree.
##   hammer_reset   - RESET MAP did not clear the hammer's same-spot streak.
##   partial_reload - F reload on a partial magazine ran the timer and refilled nothing.
##   hud_fuel       - HUD fuel count dropped during a prop blast after gas barrels blew.
## Run: godot --headless --path . --script res://tools/p31_bug_test.gd

const SPOTS := [
	Vector3(19.0, 1.3, 16.3), # hammer
	Vector3(22.0, 1.3, 12.0), # rocket
]
const YAW := PI
const MAG := {1: 6, 3: 3, 5: 3, 6: 6, 7: 2, 8: 2}

var _main: Node
var _world: VoxelWorld
var _debris: Node
var _hud: Node
var _player: CharacterBody3D
var _weapons: Node3D
var _props: Node
var _goal_fuel: Label
var _started := false
var _failed := false


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	current_scene = _main


func _process(_delta: float) -> bool:
	if not _started:
		_started = true
		_run()
	return false


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _teleport(pos: Vector3, yaw: float) -> void:
	_player.global_position = pos
	_player.velocity = Vector3.ZERO
	_player.rotation = Vector3(0.0, yaw, 0.0)
	_player.set("_pitch", 0.0)


func _reset() -> void:
	_main.call("reset_map")
	await _wait(0.35)


func _wait_ready(slot: int, limit := 3.0) -> bool:
	var t := 0.0
	while t < limit:
		if bool(_weapons.call("ready_to_fire", slot)):
			return true
		await _wait(0.05)
		t += 0.05
	return bool(_weapons.call("ready_to_fire", slot))


func _press_key(code: Key) -> void:
	var down := InputEventKey.new()
	down.physical_keycode = code
	down.pressed = true
	Input.parse_input_event(down)
	var up := InputEventKey.new()
	up.physical_keycode = code
	up.pressed = false
	Input.parse_input_event(up)


func _report(name: String, ok: bool, detail: String) -> void:
	if not ok:
		_failed = true
	print("BUGTEST %s: %s  (%s)" % [name, "PASS" if ok else "FAIL", detail])


func _run() -> void:
	await _wait(0.6)
	_world = _main.get_node("VoxelWorld") as VoxelWorld
	_debris = _main.get_node("Debris")
	_hud = _main.get_node("HUD")
	_player = _main.get_node("Player") as CharacterBody3D
	_weapons = _player.get_node("Head/Camera/Weapons") as Node3D
	_props = _main.get_node("Props")
	_goal_fuel = _hud.get("_goal_fuel") as Label
	await _test_hammer_reset()
	await _test_partial_reload()
	await _test_hud_fuel()
	print("BUGTEST_RESULT: %s" % ("FAIL" if _failed else "OK"))
	quit(1 if _failed else 0)


## RESET MAP must put the hammer back to a fresh first hit on the same spot,
## not carry the old streak into the new map.
func _test_hammer_reset() -> void:
	await _reset()
	_teleport(SPOTS[0], YAW)
	_weapons.call("set_active", 0)
	await _wait(0.25)

	var base := int(_world.destroyed_total)
	_weapons.call("fire")
	await _wait(0.45)
	var first := int(_world.destroyed_total) - base

	_weapons.call("fire")
	await _wait(0.45)
	var second := int(_world.destroyed_total) - base - first

	await _reset()
	var info := String(_weapons.call("_info_text"))
	_teleport(SPOTS[0], YAW)
	_weapons.call("set_active", 0)
	await _wait(0.25)
	var base2 := int(_world.destroyed_total)
	_weapons.call("fire")
	await _wait(0.45)
	var after_reset := int(_world.destroyed_total) - base2
	var ok := after_reset == first and not info.contains("Same spot hit")
	_report("hammer_reset", ok, "fresh=%d second=%d after_reset=%d info='%s'" % [first, second, after_reset, info])


## F on a partial magazine must refill it when the reload ends, with no jam.
func _test_partial_reload() -> void:
	await _reset()
	_teleport(SPOTS[1], YAW)
	_weapons.call("set_active", 1)
	await _wait(0.25)
	_weapons.call("fire")
	await _wait(0.20)
	var ammo_shot := int(_weapons.call("ammo_of", 1))
	_press_key(KEY_F)
	await _wait(0.20)
	var started := float(_weapons.call("reload_left")) > 0.0
	await _wait(1.30)
	var ammo_done := int(_weapons.call("ammo_of", 1))
	var ready := bool(_weapons.call("ready_to_fire", 1))

	var bad: Array[String] = []
	if ammo_shot != 5 or not started or ammo_done != 6 or not ready:
		bad.append("rocket %d->%d started=%s ready=%s" % [ammo_shot, ammo_done, str(started), str(ready)])
	for slot in MAG:
		_weapons.call("reset_all")
		var ammo: Array = _weapons.get("_ammo")
		ammo[slot] = int(MAG[slot]) - 1
		_weapons.call("set_active", slot)
		_weapons.call("_start_reload", slot)
		var timers: Array = _weapons.get("_reload_t")
		if float(timers[slot]) <= 0.0:
			bad.append("slot %d no timer" % slot)
			continue
		timers[slot] = 0.05
		await _wait(0.20)
		if int(_weapons.call("ammo_of", slot)) != int(MAG[slot]):
			bad.append("slot %d stuck at %d/%d" % [slot, int(_weapons.call("ammo_of", slot)), int(MAG[slot])])
	_report("partial_reload", bad.is_empty(), "rocket %d->%d; problems=%s" % [ammo_shot, ammo_done, str(bad)])
	await _reset()


## A prop blast must not make the HUD fuel count drop after gas barrels blew.
func _test_hud_fuel() -> void:
	await _reset()
	var total := int(_props.call("fuel_total"))
	var tanker := _props.get_node_or_null("Prop_tanker") as Node3D
	if tanker == null:
		_report("hud_fuel", false, "no tanker prop")
		return
	var tanker_pos := tanker.global_position
	var barrels := _world.live_gas_barrels()
	var chosen: Array[Vector3] = []
	for b in barrels:
		if b.distance_to(tanker_pos) <= 10.0:
			continue
		var far := true
		for c in chosen:
			if b.distance_to(c) < 8.0:
				far = false
		if far:
			chosen.append(b)
		if chosen.size() >= 2:
			break
	if chosen.size() < 2:
		_report("hud_fuel", false, "only %d usable gas barrels" % chosen.size())
		return
	for target in chosen:
		_world.call("detonate_barrel_near", target, 1.0)
	var waited := 0.0
	while waited < 4.0 and int(_debris.call("barrel_explosions")) < 2:
		await _wait(0.05)
		waited += 0.05
	if int(_debris.call("barrel_explosions")) < 2:
		_report("hud_fuel", false, "only %d barrels blew from %s" % [int(_debris.call("barrel_explosions")), str(chosen)])
		await _reset()
		return
	await _wait(0.60)
	var before_text := _goal_fuel.text
	_props.call("explode_prop", tanker)
	var after_text := _goal_fuel.text
	var done := int(_props.call("fuel_destroyed")) + int(_debris.call("barrel_explosions"))
	var want := "Fuel tanks  %d / %d" % [done, total]
	_report("hud_fuel", after_text == want, "'%s' -> '%s', want '%s'" % [before_text, after_text, want])
	await _reset()
