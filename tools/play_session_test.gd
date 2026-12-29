extends SceneTree

## Piece 31 long play session: tries to break the game on purpose across all
## four graphics presets and the whole map. Fires every weapon many times in
## rotated orders, fills C4 past its limit, reloads, resets mid-collapse and
## mid-projectile, toggles fly and pause, changes presets and settings, runs
## quick repeated resets, and checks for reset drift, stuck effects and node
## leaks. Every fault prints "play: FAIL ..." and sets PLAY_SESSION_RESULT: FAIL.
## Run: godot --headless --path . --script res://tools/play_session_test.gd

const SPOTS := [
	Vector3(19.0, 1.3, 16.3), # hammer
	Vector3(22.0, 1.3, 12.0), # rocket
	Vector3(25.0, 1.3, 35.4), # C4
	Vector3(52.0, 1.3, 52.0), # nuke
	Vector3(21.0, 1.3, 15.0), # sonic
	Vector3(14.0, 1.3, 41.4), # cluster
	Vector3(36.0, 1.3, 40.6), # grenade
	Vector3(28.0, 1.3, 50.0), # singularity
	Vector3(35.0, 1.3, 31.0), # torpedo
]
const YAW := PI
const WAITS := [0.35, 1.40, 0.80, 2.10, 0.45, 3.40, 4.40, 2.80, 2.80]
const NAMES := ["hammer", "rocket", "c4", "nuke", "sonic", "cluster", "grenade", "singularity", "torpedo"]
const MAG := [-1, 6, -1, 3, -1, 3, 6, 2, 2]

var _main: Node
var _world: VoxelWorld
var _debris: Node
var _fire: Node
var _hud: Node
var _player: CharacterBody3D
var _weapons: Node3D
var _props: Node
var _collapse: Node
var _goal_fuel: Label
var _started := false
var _failed := false
var _fails: Array[String] = []


func _initialize() -> void:
	var packed: PackedScene = load("res://scenes/main.tscn")
	if packed == null:
		push_error("play: could not load main.tscn")
		_failed = true
		return
	_main = packed.instantiate()
	root.add_child(_main)
	current_scene = _main


func _process(_delta: float) -> bool:
	if not _started:
		_started = true
		_run()
	return false


func _fail(text: String) -> void:
	_failed = true
	_fails.append(text)
	print("play: FAIL %s" % text)


func _ok(text: String) -> void:
	print("play: ok %s" % text)


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _bind() -> void:
	_world = _main.get_node("VoxelWorld") as VoxelWorld
	_debris = _main.get_node("Debris")
	_fire = _main.get_node("Fire")
	_hud = _main.get_node("HUD")
	_player = _main.get_node("Player") as CharacterBody3D
	_weapons = _player.get_node("Head/Camera/Weapons") as Node3D
	_props = _main.get_node("Props")
	_collapse = _main.get_node("Collapse")
	_goal_fuel = _hud.get("_goal_fuel") as Label


func _teleport(pos: Vector3, yaw: float, pitch := 0.0) -> void:
	_player.global_position = pos
	_player.velocity = Vector3.ZERO
	_player.rotation = Vector3(0.0, yaw, 0.0)
	_player.set("_pitch", pitch)


func _press_key(code: Key) -> void:
	var down := InputEventKey.new()
	down.physical_keycode = code
	down.pressed = true
	Input.parse_input_event(down)
	var up := InputEventKey.new()
	up.physical_keycode = code
	up.pressed = false
	Input.parse_input_event(up)


func _reset() -> void:
	_main.call("reset_map")
	await _wait(0.30)


func _wait_ready(slot: int, limit := 3.0) -> bool:
	var t := 0.0
	while t < limit:
		if bool(_weapons.call("ready_to_fire", slot)):
			return true
		await _wait(0.05)
		t += 0.05
	return bool(_weapons.call("ready_to_fire", slot))


func _invariants(label: String, debris_must_be_clear := true) -> void:
	var initial := int(_world.get("initial_cell_count"))
	var live := int(_world.call("live_cell_count"))
	if live != initial:
		_fail("%s: %d of %d cells standing after reset" % [label, live, initial])
	if int(_world.destroyed_total) != 0:
		_fail("%s: destroyed_total=%d after reset" % [label, int(_world.destroyed_total)])
	if debris_must_be_clear and int(_debris.call("live_count")) != 0:
		_fail("%s: %d live debris after reset" % [label, int(_debris.call("live_count"))])
	if int(_fire.call("burning_count")) != 0:
		_fail("%s: %d burning cells after reset" % [label, int(_fire.call("burning_count"))])
	if int(_weapons.call("charges_count")) != 0:
		_fail("%s: %d C4 charges after reset" % [label, int(_weapons.call("charges_count"))])
	if int(_weapons.get("active")) != 0:
		_fail("%s: active weapon %d after reset" % [label, int(_weapons.get("active"))])
	for slot in [1, 3, 5, 6, 7, 8]:
		if int(_weapons.call("ammo_of", slot)) != int(MAG[slot]):
			_fail("%s: slot %d ammo %d/%d after reset" % [label, slot, int(_weapons.call("ammo_of", slot)), int(MAG[slot])])
		if not bool(_weapons.call("ready_to_fire", slot)):
			_fail("%s: slot %d not ready after reset" % [label, slot])
	if bool(_player.get("flying")) or _player.collision_layer != 2:
		_fail("%s: player left in fly mode after reset" % label)
	var start: Vector3 = _main.get("_start_origin")
	if _player.global_position.distance_to(start) > 0.6:
		_fail("%s: player at %s after reset" % [label, str(_player.global_position)])
	var reset_nodes := get_nodes_in_group("reset_clear").size()
	if reset_nodes > 0:
		_fail("%s: %d reset_clear nodes alive after reset" % [label, reset_nodes])
	var transient := get_nodes_in_group("transient_fx").size()
	if transient > 0:
		_fail("%s: %d transient_fx nodes alive after reset" % [label, transient])
	if int(_props.call("fuel_destroyed")) != 0 or int(_debris.call("barrel_explosions")) != 0:
		_fail("%s: fuel counters not cleared" % label)
	var total := int(_props.call("fuel_total"))
	if _goal_fuel != null and _goal_fuel.text != "Fuel tanks  0 / %d" % total:
		_fail("%s: goal label '%s' after reset" % [label, _goal_fuel.text])
	if not is_equal_approx(Engine.time_scale, 1.0):
		_fail("%s: time scale %.3f after reset" % [label, Engine.time_scale])
	var slow_label := _hud.find_child("SlowMotion", true, false) as Label
	if slow_label != null and slow_label.visible:
		_fail("%s: slow motion hint left visible after reset" % label)


func _run() -> void:
	await _wait(0.6)
	_bind()
	print("play: start live=%d total=%d props=%d fuel=%d nodes=%d" % [
		int(_world.call("live_cell_count")), int(_world.get("initial_cell_count")),
		int(_props.call("prop_count")), int(_props.call("fuel_total")),
		int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
	])
	await _section_reset_state()
	await _section_presets()
	await _section_c4_limit()
	await _section_reload()
	await _section_reset_mid_effects()
	await _section_pause_fly_settings()
	await _section_reset_cycles()
	await _section_hud_goal()
	await _reset()
	_invariants("final")
	GameSettings.set_preset(1, self)
	GameSettings.set_shake(25)
	GameSettings.set_window(0, Vector2i(1920, 1080))
	print("play: fails=%d results=%s" % [_fails.size(), str(_fails)])
	print("PLAY_SESSION_RESULT: %s" % ("FAIL" if _failed else "OK"))
	quit(1 if _failed else 0)


func _section_reset_state() -> void:
	await _reset()
	_invariants("fresh load")
	var info := String(_weapons.call("_info_text"))
	_ok("reset state clean, info='%s'" % info)


func _section_presets() -> void:
	for p in 4:
		await _reset()
		GameSettings.set_preset(p, self)
		if BlastFX.quality != p:
			_fail("preset %d: BlastFX.quality=%d" % [p, BlastFX.quality])
		for i in 9:
			var w := (i + p * 2) % 9
			# Isolate each weapon on a clean map: rubble heaps and spreading-fire
			# ruins left by earlier weapons must not block the hammer ray.
			_main.call("reset_map")
			await _wait(0.25)
			_teleport(SPOTS[w], YAW)
			_weapons.call("set_active", w)
			await _wait(0.20)
			if not await _wait_ready(w, 3.0):
				_fail("preset %d: %s not ready" % [p, NAMES[w]])
				continue
			var before := int(_world.destroyed_total)
			var ammo_before := int(_weapons.call("ammo_of", w))
			var hit_info := ""
			if w == 0:
				var cam := _player.get_node("Head/Camera") as Camera3D
				var eye := cam.global_position
				var fwd := -cam.global_basis.z
				var ray := cam.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(eye, eye + fwd * 2.9, 1))
				if ray.is_empty():
					hit_info = "ray empty"
				else:
					var col: Object = ray.get("collider")
					hit_info = "ray hit %s '%s' at %s" % [col.get_class(), str(col), str(ray.get("position"))]
			_weapons.call("fire")
			if w == 2:
				await _wait(0.30)
				if int(_weapons.call("charges_count")) != 1:
					_fail("preset %d: C4 charge not placed" % p)
				_weapons.call("detonate_c4")
			await _wait(WAITS[w])
			var made := int(_world.destroyed_total) - before
			if made <= 0:
				_fail("preset %d: %s removed no cells (%s)" % [p, NAMES[w], hit_info])
			if MAG[w] > 0 and int(_weapons.call("ammo_of", w)) >= ammo_before:
				_fail("preset %d: %s did not use ammo" % [p, NAMES[w]])
		# Change preset while a rocket is in flight and a wall is coming down.
		_teleport(SPOTS[1], YAW)
		_weapons.call("set_active", 1)
		await _wait(0.20)
		if await _wait_ready(1, 2.0):
			_weapons.call("fire")
			await _wait(0.15)
			GameSettings.set_preset((p + 1) % 4, self)
			await _wait(0.60)
			GameSettings.set_preset((p + 2) % 4, self)
			await _wait(0.80)
		_ok("preset %d weapons done" % p)
	await _reset()
	_invariants("after presets")
	GameSettings.set_preset(1, self)


func _section_c4_limit() -> void:
	await _reset()
	_teleport(SPOTS[2], YAW)
	_weapons.call("set_active", 2)
	await _wait(0.15)
	for i in 9:
		await _wait_ready(2, 1.0)
		_weapons.call("fire")
		await _wait(0.26)
	if int(_weapons.call("charges_count")) != 8:
		_fail("C4 limit: %d charges after 9 fires" % int(_weapons.call("charges_count")))
	var info := String(_weapons.call("_info_text"))
	if not info.contains("Charges 8 / 8"):
		_fail("C4 limit: HUD info '%s'" % info)
	var before := int(_world.destroyed_total)
	_weapons.call("detonate_c4")
	await _wait(0.60)
	if int(_weapons.call("charges_count")) != 0:
		_fail("C4 limit: charges left after detonate")
	if int(_world.destroyed_total) <= before:
		_fail("C4 limit: 8 charges removed no cells")
	_ok("C4 limit and detonate done")
	await _reset()
	_invariants("after C4 limit")


func _section_reload() -> void:
	await _reset()
	_teleport(SPOTS[1], YAW)
	_weapons.call("set_active", 1)
	await _wait(0.15)
	_weapons.call("fire")
	await _wait(0.15)
	if int(_weapons.call("ammo_of", 1)) != 5:
		_fail("reload: rocket ammo after shot is %d" % int(_weapons.call("ammo_of", 1)))
	_press_key(KEY_F)
	await _wait(0.15)
	if float(_weapons.call("reload_left")) <= 0.0:
		_fail("reload: F key did not start a reload")
	await _wait(1.3)
	if int(_weapons.call("ammo_of", 1)) != 6:
		_fail("reload: rocket stayed at %d of 6 after a full reload wait" % int(_weapons.call("ammo_of", 1)))
	# Every magazine weapon must refill a partial magazine when its reload ends.
	for slot in [1, 3, 5, 6, 7, 8]:
		_weapons.call("reset_all")
		var ammo: Array = _weapons.get("_ammo")
		ammo[slot] = int(MAG[slot]) - 1
		_weapons.call("set_active", slot)
		_weapons.call("_start_reload", slot)
		var timers: Array = _weapons.get("_reload_t")
		if float(timers[slot]) <= 0.0:
			_fail("reload: slot %d did not start reloading a partial magazine" % slot)
			continue
		timers[slot] = 0.05
		await _wait(0.20)
		if int(_weapons.call("ammo_of", slot)) != int(MAG[slot]):
			_fail("reload: slot %d stayed at %d of %d" % [slot, int(_weapons.call("ammo_of", slot)), int(MAG[slot])])
	if not _fails.any(func(s: String) -> bool: return s.begins_with("reload:")):
		_ok("partial and full reload refill")
	await _reset()
	_invariants("after reload")


func _section_reset_mid_effects() -> void:
	# Rocket in flight.
	_teleport(SPOTS[1], YAW)
	_weapons.call("set_active", 1)
	await _wait(0.15)
	if await _wait_ready(1, 2.0):
		_weapons.call("fire")
		await _wait(0.10)
	await _reset()
	await _wait(0.80)
	_invariants("rocket in flight reset")

	# Nuke between stages and fire rings.
	_teleport(SPOTS[3], YAW)
	_weapons.call("set_active", 3)
	await _wait(0.15)
	if await _wait_ready(3, 2.0):
		_weapons.call("fire")
		await _wait(0.55)
	await _reset()
	await _wait(2.00)
	_invariants("nuke stage reset")

	# Torpedo: reset just after the chamber starts and its pit slices are due.
	_teleport(SPOTS[8], 0.0)
	_weapons.call("set_active", 8)
	await _wait(0.15)
	if await _wait_ready(8, 2.0):
		await _reset()
		_teleport(SPOTS[8], 0.0)
		_weapons.call("set_active", 8)
		await _wait(0.15)
		_weapons.call("fire")
		var waited := 0.0
		while waited < 2.0:
			var torp: Variant = _weapons.get("_torpedo")
			if torp == null or not is_instance_valid(torp):
				break
			if String(torp.call("state_text")) == "Chamber":
				break
			await _wait(0.03)
			waited += 0.03
		await _wait(0.06)
	await _reset()
	await _wait(2.00)
	_invariants("torpedo chamber reset")

	# Torpedo underground pit.
	await _reset()
	_teleport(Vector3(18.0, 1.6, 8.0), PI, -1.0)
	_weapons.call("set_active", 8)
	await _wait(0.15)
	if await _wait_ready(8, 2.0):
		_weapons.call("fire")
		var waited := 0.0
		while waited < 2.0:
			var torp: Variant = _weapons.get("_torpedo")
			if torp == null or not is_instance_valid(torp):
				break
			if String(torp.call("state_text")) == "Chamber":
				break
			await _wait(0.03)
			waited += 0.03
		await _wait(0.05)
	await _reset()
	await _wait(2.00)
	_invariants("torpedo pit reset")

	# Singularity mid-pull.
	_teleport(SPOTS[7], YAW)
	_weapons.call("set_active", 7)
	await _wait(0.15)
	if await _wait_ready(7, 2.0):
		_weapons.call("fire")
		await _wait(0.60)
	await _reset()
	await _wait(1.50)
	_invariants("singularity pull reset")

	# Cluster shell in flight and a grenade about to blow.
	_teleport(SPOTS[5], YAW)
	_weapons.call("set_active", 5)
	await _wait(0.15)
	if await _wait_ready(5, 2.0):
		_weapons.call("fire")
		await _wait(0.35)
	await _reset()
	await _wait(2.60)
	_invariants("cluster in flight reset")

	_teleport(SPOTS[6], YAW)
	_weapons.call("set_active", 6)
	await _wait(0.15)
	if await _wait_ready(6, 2.0):
		_weapons.call("fire")
		await _wait(0.30)
	await _reset()
	await _wait(2.20)
	_invariants("grenade in flight reset")

	# Reset in the middle of a wall collapse.
	_teleport(SPOTS[5], YAW)
	_weapons.call("set_active", 1)
	await _wait(0.15)
	if await _wait_ready(1, 2.0):
		_weapons.call("fire")
		await _wait(1.40)
	await _reset()
	await _wait(0.60)
	_invariants("collapse reset")
	_ok("reset mid-effects done")


func _section_pause_fly_settings() -> void:
	await _reset()
	GameSettings.set_preset(0, self)
	await _wait(0.1)
	# Pause with the real key, reset from the pause menu, then resume.
	_press_key(KEY_ESCAPE)
	await _wait(0.25)
	if not paused:
		_fail("pause: Esc did not pause the tree")
	var pause_root := _hud.find_child("Pause", true, false) as Control
	if pause_root == null or not pause_root.visible:
		_fail("pause: pause panel not visible")
	_main.call("reset_map")
	await _wait(0.30)
	_invariants("reset while paused")
	_hud.emit_signal("reset_pressed")
	await _wait(0.20)
	_press_key(KEY_ESCAPE)
	await _wait(0.25)
	if paused:
		_fail("pause: Esc did not resume the tree")

	# Fly up, pause, resume, then reset with the real R key.
	_press_key(KEY_V)
	await _wait(0.25)
	if not bool(_player.get("flying")):
		_fail("fly: V key did not enter fly mode")
	Input.action_press("jump")
	await _wait(0.50)
	Input.action_release("jump")
	var lifted := _player.global_position.y
	if lifted < 2.2:
		_fail("fly: player did not lift (y=%.2f)" % lifted)
	_press_key(KEY_ESCAPE)
	await _wait(0.20)
	_press_key(KEY_ESCAPE)
	await _wait(0.20)
	if paused:
		_fail("fly: pause/resume stuck paused")
	_press_key(KEY_R)
	await _wait(0.35)
	_invariants("R key reset after fly")

	# Settings round trip, then back to the defaults.
	GameSettings.set_shake(0)
	GameSettings.set_window(1, Vector2i(1600, 900))
	GameSettings.set_preset(3, self)
	GameSettings.set_slow_motion(0.6)
	GameSettings.set_reflections(false, self)
	GameSettings.load_settings()
	if GameSettings.preset != 3 or GameSettings.window_mode != 1 or GameSettings.resolution != Vector2i(1600, 900) or GameSettings.shake != 0 or absf(GameSettings.slow_motion - 0.6) > 0.001 or GameSettings.reflections:
		_fail("settings: did not round trip (preset=%d mode=%d res=%s shake=%d slow=%.2f reflections=%s)" % [
			GameSettings.preset, GameSettings.window_mode, str(GameSettings.resolution), GameSettings.shake, GameSettings.slow_motion, str(GameSettings.reflections),
		])
	GameSettings.set_preset(1, self)
	GameSettings.set_shake(25)
	GameSettings.set_window(0, Vector2i(1920, 1080))
	GameSettings.set_slow_motion(GameSettings.SLOW_DEFAULT)
	GameSettings.set_reflections(true, self)
	await _reset()
	_invariants("after pause/fly/settings")
	_ok("pause, fly and settings done")


func _section_reset_cycles() -> void:
	await _reset()
	var nodes_before := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	for i in 6:
		_teleport(SPOTS[1], YAW)
		if i % 2 == 0:
			_weapons.call("set_active", 1)
			await _wait(0.10)
			_weapons.call("fire")
		else:
			_weapons.call("set_active", 2)
			await _wait(0.10)
			_weapons.call("fire")
		await _wait(0.12)
		_main.call("reset_map")
		await _wait(0.31)
		_invariants("cycle %d" % i)
	await _wait(1.50)
	_invariants("cycles settle")
	var nodes_after := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	print("play: reset cycles nodes %d -> %d" % [nodes_before, nodes_after])
	if nodes_after - nodes_before > 30:
		_fail("reset cycles leaked nodes: %d -> %d" % [nodes_before, nodes_after])
	else:
		_ok("6 quick reset cycles, node count stable")


func _section_hud_goal() -> void:
	await _reset()
	var total := int(_props.call("fuel_total"))
	var tanker := _props.get_node_or_null("Prop_tanker") as Node3D
	if tanker == null:
		_fail("hud goal: no tanker prop")
		await _reset()
		return
	# Blow two real gas barrels with rockets, away from the tanker.
	var chosen: Array[Vector3] = []
	for b in _world.live_gas_barrels():
		if b.distance_to(tanker.global_position) <= 10.0:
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
		_fail("hud goal: only %d usable gas barrels" % chosen.size())
		await _reset()
		return
	for target in chosen:
		_world.call("detonate_barrel_near", target, 1.0)
	var waited := 0.0
	while waited < 4.0 and int(_debris.call("barrel_explosions")) < 2:
		await _wait(0.05)
		waited += 0.05
	if int(_debris.call("barrel_explosions")) < 2:
		_fail("hud goal: gas barrels did not blow (%d from %s)" % [int(_debris.call("barrel_explosions")), str(chosen)])
		await _reset()
		return
	await _wait(0.60)
	var before_text := _goal_fuel.text
	_props.call("explode_prop", tanker)
	var after_text := _goal_fuel.text
	var done := int(_props.call("fuel_destroyed")) + int(_debris.call("barrel_explosions"))
	var want := "Fuel tanks  %d / %d" % [done, total]
	print("play: hud fuel '%s' -> '%s' (want '%s')" % [before_text, after_text, want])
	if after_text != want:
		_fail("hud goal: label '%s' right after a prop blast, want '%s'" % [after_text, want])
	else:
		_ok("HUD fuel count stays correct after barrel and prop blasts")
	await _reset()
	_invariants("after hud goal")
