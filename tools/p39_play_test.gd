extends SceneTree

## Piece 9 second bug hunt: long session on the new house and shop. Walk and
## shoot inside both buildings, burn them, collapse them, reset mid-collapse,
## fire while slowed, place C4 inside a room, change preset while a building
## burns, and repeat resets. Any fault prints "play9: FAIL" and fails the gate.
## Run: godot --headless --path . --script res://tools/p39_play_test.gd

const EXPECTED_INITIAL := 249509
var _main: Node
var _world: VoxelWorld
var _fire: Node
var _collapse: Node
var _debris: Node
var _player: CharacterBody3D
var _weapons: Node3D
var _started := false
var _failed := false
var _fails: Array[String] = []


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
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
	print("play9: FAIL %s" % text)


func _ok(text: String) -> void:
	print("play9: ok %s" % text)


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _reset() -> void:
	_main.call("reset_map")
	await _wait(0.5)


func _ride(pos: Vector3, yaw := 0.0) -> void:
	_player.global_position = pos
	_player.velocity = Vector3.ZERO
	_player.rotation = Vector3(0.0, yaw, 0.0)
	_player.set("_pitch", 0.0)
	await _wait(0.15)


func _live() -> int:
	return int(_world.call("live_cell_count"))


func _solid_in(r: Rect2i, y0: int, y1: int) -> int:
	var n := 0
	for z in range(r.position.y, r.position.y + r.size.y):
		for y in range(y0, y1 + 1):
			for x in range(r.position.x, r.position.x + r.size.x):
				if _world.cell_material(x, y, z) != 0:
					n += 1
	return n


func _check_clean(label: String) -> void:
	if _live() != EXPECTED_INITIAL:
		_fail("%s: live cells %d != %d" % [label, _live(), EXPECTED_INITIAL])
	if int(_world.call("unsupported_count")) != 0:
		_fail("%s: %d unsupported cells" % [label, int(_world.call("unsupported_count"))])
	if int(_fire.call("burning_count")) != 0 or int(_fire.call("pending_count")) != 0:
		_fail("%s: fire left burning=%d pending=%d" % [label, int(_fire.call("burning_count")), int(_fire.call("pending_count"))])
	if int(_debris.call("live_count")) != 0:
		_fail("%s: %d live debris bodies" % [label, int(_debris.call("live_count"))])
	var q = _collapse.get("_queue")
	var st = _collapse.get("_staged")
	if q is Array and not (q as Array).is_empty():
		_fail("%s: collapse queue not empty" % label)
	if st is Array and not (st as Array).is_empty():
		_fail("%s: staged collapse slices not empty" % label)


func _run() -> void:
	await _wait(0.8)
	_world = _main.get_node("VoxelWorld") as VoxelWorld
	_fire = _main.get_node("Fire")
	_collapse = _main.get_node("Collapse")
	_debris = _main.get_node("Debris")
	_player = _main.get_node("Player") as CharacterBody3D
	_weapons = _player.get_node("Head/Camera/Weapons") as Node3D
	await _walk_and_shoot()
	await _burn_collapse_reset()
	await _fire_while_slowed()
	await _c4_inside_room()
	await _preset_while_burning()
	await _repeated_resets()
	print("play9: fails=%d results=%s" % [_fails.size(), str(_fails)])
	print("PLAY9_RESULT: %s" % ("FAIL" if _failed else "OK"))
	quit(1 if _failed else 0)


func _walk_and_shoot() -> void:
	await _reset()
	# Walk inside the house ground room: move forward for a moment, stay on
	# the slab, and shoot the brick partition / counter from inside.
	await _ride(Vector3(53.25, 1.2, 90.25), -PI * 0.5)
	var y0 := _player.global_position.y
	var m := InputEventKey.new()
	m.physical_keycode = KEY_W
	m.pressed = true
	Input.parse_input_event(m)
	await _wait(0.45)
	var up := InputEventKey.new()
	up.physical_keycode = KEY_W
	up.pressed = false
	Input.parse_input_event(up)
	await _wait(0.15)
	if _player.global_position.y < y0 - 0.6:
		_fail("house walk: player fell through the floor (y %.2f -> %.2f)" % [y0, _player.global_position.y])
	if _player.global_position.x <= 53.25:
		_fail("house walk: player did not move inside the room (x=%.2f)" % _player.global_position.x)
	var h0 := _solid_in(Rect2i(102, 154, 24, 40), 2, 28)
	_weapons.call("set_active", 1)
	for i in 6:
		if not bool(_weapons.call("ready_to_fire", 1)):
			await _wait(0.25)
		await _ride(Vector3(53.25, 1.2, 90.25), -PI * 0.5)
		_weapons.call("fire")
		await _wait(0.9)
	var h1 := _solid_in(Rect2i(102, 154, 24, 40), 2, 28)
	if h1 >= h0:
		_fail("house shoot: rocket inside the room removed no cells (%d -> %d)" % [h0, h1])
	await _reset()
	# Walk inside the shop and shoot from the east room.
	await _ride(Vector3(60.75, 1.2, 116.25), -PI * 0.5)
	y0 = _player.global_position.y
	m = InputEventKey.new()
	m.physical_keycode = KEY_W
	m.pressed = true
	Input.parse_input_event(m)
	await _wait(0.4)
	up = InputEventKey.new()
	up.physical_keycode = KEY_W
	up.pressed = false
	Input.parse_input_event(up)
	await _wait(0.15)
	if _player.global_position.y < y0 - 0.6:
		_fail("shop walk: player fell through the floor (y %.2f -> %.2f)" % [y0, _player.global_position.y])
	var s0 := _solid_in(Rect2i(112, 204, 14, 36), 2, 17)
	_weapons.call("set_active", 4)
	if not bool(_weapons.call("ready_to_fire", 4)):
		await _wait(0.3)
	await _ride(Vector3(60.75, 1.2, 116.25), -PI * 0.5)
	_weapons.call("fire")
	await _wait(0.8)
	var s1 := _solid_in(Rect2i(112, 204, 14, 36), 2, 17)
	if s1 >= s0:
		_fail("shop shoot: sonic shot inside the room removed no cells (%d -> %d)" % [s0, s1])
	await _reset()
	_check_clean("walk/shoot")
	_ok("walk and shoot inside house (%d cells removed) and shop (%d cells removed)" % [h0 - h1, s0 - s1])


func _burn_collapse_reset() -> void:
	await _reset()
	_fire.call("ignite_cell", 107, 1, 188)
	await _wait(4.0)
	if int(_fire.call("burning_count")) + int(_fire.call("pending_count")) <= 0:
		_fail("house burn: one seed did not sustain a fire")
	# Cut the house core and reset in the middle of the staged collapse.
	_world.destroy_sphere(Vector3(56.9, 1.6, 86.9), 2.2)
	await _wait(0.8)
	_main.call("reset_map")
	await _wait(2.2)
	_check_clean("house collapse reset mid-flight")
	# Shop: ignite the stair link, cut its core, reset mid-collapse.
	_fire.call("ignite_cell", 116, 1, 214)
	await _wait(3.0)
	_world.destroy_sphere(Vector3(59.5, 1.6, 111.0), 2.2)
	await _wait(0.8)
	_main.call("reset_map")
	await _wait(2.2)
	_check_clean("shop collapse reset mid-flight")
	_ok("fire then collapse, reset mid-collapse: map exact, no late slice, fire/debris clean")


func _fire_while_slowed() -> void:
	await _reset()
	var down := InputEventAction.new()
	down.action = "slow_motion"
	down.pressed = true
	Input.parse_input_event(down)
	await create_timer(0.45, true, false, true).timeout
	if Engine.time_scale > 0.35:
		_fail("slow: time scale did not drop (%.2f)" % Engine.time_scale)
	_fire.call("ignite_cell", 107, 1, 188)
	await create_timer(6.0, true, false, true).timeout
	if int(_fire.call("burning_count")) + int(_fire.call("pending_count")) <= 0:
		_fail("slow: fire did not stay alive while slowed")
	_main.call("reset_map")
	var up := InputEventAction.new()
	up.action = "slow_motion"
	up.pressed = false
	Input.parse_input_event(up)
	await create_timer(0.45, true, false, true).timeout
	await _wait(0.4)
	_check_clean("fire while slowed")
	_ok("fire while slowed spreads and reset clears it clean")


func _c4_inside_room() -> void:
	await _reset()
	await _ride(Vector3(61.25, 1.2, 90.25), -PI * 0.5)
	_player.set("_pitch", -0.18)
	_weapons.call("set_active", 2)
	await _wait(0.2)
	_weapons.call("fire")
	await _wait(0.25)
	var charges: Array = _weapons.get("_charges")
	if charges.size() != 1:
		_fail("c4 room: charge not placed (count=%d)" % charges.size())
		await _reset()
		return
	var p: Vector3 = (charges[0] as Node3D).global_position
	var cell := Vector3i(int(floor(p.x / 0.5)), int(floor(p.y / 0.5)), int(floor(p.z / 0.5)))
	if cell.x < 102 or cell.x > 125 or cell.z < 154 or cell.z > 193:
		_fail("c4 room: charge placed outside the house at %s" % str(p))
	await _wait(0.4)
	var before := _live()
	_weapons.call("detonate_c4")
	await _wait(1.2)
	if int((_weapons.get("_charges") as Array).size()) != 0:
		_fail("c4 room: charge list not cleared after detonation")
	var removed := before - _live()
	if removed <= 0:
		_fail("c4 room: detonation removed no cells (%d -> %d)" % [before, _live()])
	await _reset()
	_check_clean("C4 inside room")
	_ok("C4 placed and detonated inside the house room (%d cells removed)" % removed)


func _preset_while_burning() -> void:
	await _reset()
	_fire.call("ignite_cell", 107, 1, 188)
	_fire.call("ignite_cell", 116, 1, 214)
	await _wait(3.0)
	for p in [2, 0, 3, 1]:
		GameSettings.set_preset(p, self)
		await _wait(0.35)
		if int(_fire.call("burning_count")) != 0 or int(_fire.call("pending_count")) != 0:
			_fail("preset burn: fire still live after preset %d" % p)
	# A fire started after the preset changes still works and resets clean.
	_fire.call("ignite_cell", 107, 1, 188)
	await _wait(3.0)
	if int(_fire.call("ignited_count")) <= 1:
		_fail("preset burn: fire would not light after preset changes")
	_main.call("reset_map")
	await _wait(1.6)
	_check_clean("preset change while burning")
	_ok("preset changes while both buildings burn put fire out, keep cells, and reset clean")


func _repeated_resets() -> void:
	await _reset()
	var nodes0 := get_nodes_in_group("prop").size() + get_nodes_in_group("transient_fx").size()
	for i in 3:
		_fire.call("ignite_cell", 107, 1, 188)
		_fire.call("ignite_cell", 116, 1, 214)
		await _wait(1.2)
		_world.destroy_sphere(Vector3(56.9, 1.6, 86.9), 2.2)
		await _wait(0.5)
		_main.call("reset_map")
		await _wait(0.8)
		_check_clean("reset round %d" % (i + 1))
	await _wait(1.5)
	_check_clean("after repeated resets settle")
	var nodes1 := get_nodes_in_group("prop").size() + get_nodes_in_group("transient_fx").size()
	if nodes1 != nodes0:
		_fail("repeated resets: prop/FX node count drifted %d -> %d" % [nodes0, nodes1])
	_ok("three quick fire+collapse+reset rounds keep cells exact and node count steady (%d)" % nodes1)
