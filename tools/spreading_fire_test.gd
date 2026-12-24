extends SceneTree

## Piece 33 spreading-fire check. Covers: spread up a wall, a one-cell gap
## jump, spread through a fuel barrel, char and a self-collapse of the wooden
## house with the HUD warning, the per-preset burning cap, reset and preset
## change clearing every fire state, wind pushing the spread, and slow motion
## slowing the fire clock.
## Run: godot --headless --path . --script res://tools/spreading_fire_test.gd

const EXPECTED_CAPS := [56, 96, 128, 160]
const HOUSE_CORNER := Vector3(29.35, 1.6, 12.35)
const HOUSE_MIDDLE := Vector3(34.0, 3.0, 17.0)
const WAREHOUSE_WALL := Vector3(9.0, 2.6, 45.0)

var _main: Node
var _world: VoxelWorld
var _fire: Node
var _props: Node
var _debris: Node
var _hud: Node
var _weapons: Node3D
var _player: CharacterBody3D
var _fire_label: Label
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
	print("SFR: FAIL %s" % text)


func _ok(text: String) -> void:
	print("SFR: ok %s" % text)


func _wall() -> float:
	return float(Time.get_ticks_usec()) / 1000000.0


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _reset() -> void:
	Input.action_release("slow_motion")
	if paused:
		_main.call("_set_paused", false)
	_main.call("reset_map")
	await _wait(0.45)


func _wait_scale(target: float, limit := 1.5) -> float:
	var started := _wall()
	while absf(Engine.time_scale - target) > 0.002 and _wall() - started < limit:
		await process_frame
	return _wall() - started


func _burning_keys() -> Array:
	return ((_fire.get("_burning") as Dictionary).keys() as Array)


func _burning_props() -> int:
	var n := 0
	for node in get_nodes_in_group("prop"):
		var prop := node as PropBody
		if prop != null and is_instance_valid(prop) and not prop.dead and prop.burning:
			n += 1
	return n


func _light_on() -> bool:
	var light := _fire.get("_area_light") as OmniLight3D
	return light != null and light.visible and light.light_energy > 0.05


func _fire_fx_nodes() -> int:
	var n := 0
	for node in get_nodes_in_group("transient_fx"):
		if is_instance_valid(node) and bool(node.get_meta("fire_fx", false)):
			n += 1
	return n


func _fire_bed_on() -> bool:
	return Sfx.instance != null and bool(Sfx.instance.get("_fire_on"))


func _run() -> void:
	await _wait(0.7)
	_world = _main.get_node("VoxelWorld") as VoxelWorld
	_fire = _main.get_node("Fire")
	_props = _main.get_node("Props")
	_debris = _main.get_node("Debris")
	_hud = _main.get_node("HUD")
	_player = _main.get_node("Player") as CharacterBody3D
	_weapons = _player.get_node("Head/Camera/Weapons") as Node3D
	_fire_label = _hud.find_child("FireWarning", true, false) as Label
	GameSettings.set_preset(1, self)
	await _reset()
	await _test_spread_up_wall()
	await _test_gap_jump()
	await _test_fuel_barrel()
	await _test_house_fire()
	await _test_reset_and_preset()
	await _test_caps()
	await _test_wind()
	await _test_slow_motion()
	await _reset()
	GameSettings.set_preset(1, self)
	print("SFR: fails=%d results=%s" % [_fails.size(), str(_fails)])
	print("SPREADING_FIRE_RESULT: %s" % ("FAIL" if _failed else "OK"))
	quit(1 if _failed else 0)


func _test_spread_up_wall() -> void:
	await _reset()
	if _world.cell_material(64, 2, 24) != VoxelMaterials.WOOD:
		_fail("house wall cell (64,2,24) is not wood")
		return
	if not bool(_fire.call("ignite_cell", 64, 2, 24)):
		_fail("wood wall cell did not accept fire")
		return
	var peak_y := 2
	var min_charred := 0
	var started := _wall()
	while _wall() - started < 8.0:
		await _wait(0.15)
		for key in _burning_keys():
			var k := key as Vector3i
			if k.x >= 61 and k.x <= 67 and k.z == 24:
				peak_y = maxi(peak_y, k.y)
		min_charred = int(_fire.call("charred_count"))
		if peak_y >= 6 and min_charred >= 2:
			break
	if peak_y < 5:
		_fail("fire did not climb the wall (top burning cell y=%d, start y=2)" % peak_y)
	elif min_charred < 2:
		_fail("wall fire charred only %d cells" % min_charred)
	else:
		_ok("fire climbed the wood wall from y=2 to y=%d, charred=%d" % [peak_y, min_charred])
	await _reset()


func _test_gap_jump() -> void:
	await _reset()
	# Warehouse south wall wood: source (30,5,88), gap (31,5,88), target (32,5,88).
	for x in [30, 31, 32]:
		if _world.cell_material(x, 5, 88) != VoxelMaterials.WOOD:
			_fail("gap test cell (%d,5,88) is not wood" % x)
			return
	_world.burn_cell(31, 5, 88)
	await _wait(0.15)
	if not bool(_fire.call("ignite_cell", 30, 5, 88)):
		_fail("gap source cell did not accept fire")
		return
	var jumped := false
	var started := _wall()
	while _wall() - started < 6.0:
		await _wait(0.1)
		if bool(_fire.call("was_ignited", 32, 5, 88)):
			jumped = true
			break
	if not jumped:
		_fail("fire did not jump the one-cell gap to (32,5,88)")
	else:
		_ok("fire jumped the air gap to the wall cell across it")
	await _reset()


func _test_fuel_barrel() -> void:
	await _reset()
	var fuel0 := int(_props.call("fuel_destroyed"))
	var dead0 := int(_props.call("dead_count_of", "barrel"))
	# East wall corner of the wooden house, right beside the three-barrel row.
	if not bool(_fire.call("ignite_cell", 79, 2, 24)):
		_fail("house east wall cell did not accept fire")
		return
	var blew := false
	var started := _wall()
	while _wall() - started < 7.0:
		await _wait(0.15)
		if int(_props.call("dead_count_of", "barrel")) > dead0:
			blew = true
			break
	await _wait(0.3)
	var dead := int(_props.call("dead_count_of", "barrel")) - dead0
	var burning := int(_fire.call("burning_count"))
	var pending := int(_fire.call("pending_count"))
	var ignited := int(_fire.call("ignited_count"))
	if not blew:
		_fail("wood fire near the barrel row did not set a barrel off")
	elif ignited < 2 or (burning + pending) < 4:
		_fail("barrel blast did not keep the fire going (ignited=%d burning=%d pending=%d)" % [ignited, burning, pending])
	else:
		_ok("fire spread through fuel barrel(s): blown=%d fuel=%d fire still going ignited=%d" % [
			dead, int(_props.call("fuel_destroyed")) - fuel0, ignited])
	await _reset()


func _test_house_fire() -> void:
	await _reset()
	var collapsed0 := int(_world.collapsed_total)
	var burned0 := int(_fire.call("burned_count"))
	var lit: int = int(_fire.call("ignite", HOUSE_CORNER, 2.2))
	if lit < 4:
		_fail("house corner ignite only lit %d cells" % lit)
		return
	var peak_burn := 0
	var peak_y := 0
	var char_seen := 0
	var light_seen := false
	var light_off_after := false
	var bed_seen := false
	var warning_seen := false
	var warning_text := ""
	var collapsed := 0
	var burned := 0
	var started := _wall()
	while _wall() - started < 48.0:
		await _wait(0.20)
		var burning := int(_fire.call("burning_count"))
		var pending := int(_fire.call("pending_count"))
		peak_burn = maxi(peak_burn, burning + pending)
		for key in _burning_keys():
			peak_y = maxi(peak_y, (key as Vector3i).y)
		var stats: Dictionary = _world.look_stats(HOUSE_MIDDLE, 9.0)
		char_seen = maxi(char_seen, int(stats.get("char", 0)))
		if _light_on():
			light_seen = true
		if _fire_bed_on():
			bed_seen = true
		if _fire_label != null and _fire_label.visible:
			warning_seen = true
			warning_text = _fire_label.text
		collapsed = int(_world.collapsed_total) - collapsed0
		burned = int(_fire.call("burned_count")) - burned0
		if burning == 0 and pending == 0:
			break
	# Piece 7: the last glow fades over about 1.6 s instead of popping off.
	await _wait(0.25)
	var glow := _fire.get("_area_light") as OmniLight3D
	var fade_e0 := glow.light_energy if glow != null else 0.0
	var fade_seen := glow != null and glow.visible and fade_e0 > 0.02
	await _wait(0.8)
	var fade_e1 := glow.light_energy if glow != null else 0.0
	var fade_dim := fade_e1 < fade_e0
	await _wait(1.2)
	light_off_after = not _light_on()
	var bed_off := not _fire_bed_on()
	if _fire_label != null and _fire_label.visible:
		await _wait(0.3)
	print("SFR: house peak=%d peak_y=%d char=%d burned=%d collapsed=%d warning='%s' light=%s fade=%s->%s off=%s bed=%s/%s" % [
		peak_burn, peak_y, char_seen, burned, collapsed, warning_text, str(light_seen), str(fade_e0), str(fade_e1), str(light_off_after), str(bed_seen), str(bed_off)])
	if burned < 50:
		_fail("house fire burned only %d cells" % burned)
	if peak_y < 8:
		_fail("house fire only reached y=%d" % peak_y)
	if char_seen < 3:
		_fail("house fire left char on only %d cells" % char_seen)
	if collapsed < 10:
		_fail("burning house collapsed only %d cells without a weapon" % collapsed)
	if not light_seen or not light_off_after:
		_fail("fire glow light seen=%s, off after=%s" % [str(light_seen), str(light_off_after)])
	if not fade_seen or not fade_dim:
		_fail("fire glow did not fade down gracefully (%s -> %s)" % [str(fade_e0), str(fade_e1)])
	if not bed_seen or not bed_off:
		_fail("fire sound bed on=%s, off after=%s" % [str(bed_seen), str(bed_off)])
	if not warning_seen:
		_fail("HUD fire warning never showed during the house fire")
	elif _fire_label != null and _fire_label.visible:
		_fail("HUD fire warning stayed on after the fire went out")
	await _reset()
	var stats_after: Dictionary = _world.look_stats()
	if int(stats_after.get("char", 0)) != 0 or int(stats_after.get("char2", 0)) != 0:
		_fail("reset left char on %d cells" % int(stats_after.get("char", 0)))
	if int(_fire.call("charred_count")) != 0 or int(_fire.call("burned_count")) != 0:
		_fail("reset left fire counters")
	if _light_on() or int(_fire.call("burning_count")) != 0 or int(_fire.call("pending_count")) != 0:
		_fail("reset left fire or glow after the house fire")
	else:
		_ok("house burned %d cells, charred %d, collapsed %d cells, warning '%s'; reset clean" % [
			burned, char_seen, collapsed, warning_text])


func _test_reset_and_preset() -> void:
	# Reset in the middle of a live fire.
	await _reset()
	var lit: int = int(_fire.call("ignite", HOUSE_CORNER, 2.2))
	await _wait(2.2)
	if int(_fire.call("burning_count")) < 10 or lit < 4:
		_fail("could not build a live fire for the reset check (%d burning)" % int(_fire.call("burning_count")))
	_main.call("reset_map")
	await _wait(0.3)
	if int(_fire.call("burning_count")) != 0 or int(_fire.call("pending_count")) != 0:
		_fail("reset left %d burning and %d pending cells" % [int(_fire.call("burning_count")), int(_fire.call("pending_count"))])
	if _light_on() or _burning_props() > 0:
		_fail("reset left fire light or %d burning props" % _burning_props())
	if _fire_fx_nodes() != 0:
		_fail("reset left %d fire FX nodes" % _fire_fx_nodes())
	if _fire_bed_on():
		_fail("reset left the fire sound bed on")
	if _fire_label != null and _fire_label.visible:
		_fail("reset left the HUD fire warning visible")
	var st: Dictionary = _world.look_stats()
	if int(st.get("char", 0)) != 0 or int(st.get("char2", 0)) != 0:
		_fail("reset left char on %d cells" % int(st.get("char", 0)))
	await _wait(0.6)
	if int(_fire.call("burning_count")) != 0 or _fire_fx_nodes() != 0:
		_fail("fire came back after reset")
	_ok("reset during a live fire clears cells, char, props, light, sound, smoke, embers and HUD")

	# Preset change: cells burning and a burning crate prop must both stop.
	await _reset()
	_fire.call("ignite", Vector3(46.0, 1.3, 21.0), 2.0)
	_fire.call("ignite", HOUSE_CORNER, 2.2)
	await _wait(1.8)
	if int(_fire.call("burning_count")) < 5 or _burning_props() < 1:
		_fail("preset check setup: burning=%d props=%d" % [int(_fire.call("burning_count")), _burning_props()])
	GameSettings.set_preset(2, self)
	await _wait(0.4)
	if int(_fire.call("burning_count")) != 0 or int(_fire.call("pending_count")) != 0:
		_fail("preset change left %d burning and %d pending cells" % [int(_fire.call("burning_count")), int(_fire.call("pending_count"))])
	if _light_on() or _burning_props() > 0:
		_fail("preset change left fire light or %d burning props" % _burning_props())
	if _fire_fx_nodes() != 0:
		_fail("preset change left %d fire FX nodes (flames, smoke, embers, shimmer)" % _fire_fx_nodes())
	if _fire_bed_on():
		_fail("preset change left the fire sound bed on")
	GameSettings.set_preset(1, self)
	await _reset()
	# Preset change while paused (the Fire node does not process then).
	_fire.call("ignite", HOUSE_CORNER, 2.2)
	await _wait(1.8)
	_main.call("_set_paused", true)
	await _wait(0.1)
	GameSettings.set_preset(3, self)
	await _wait(0.3)
	if int(_fire.call("burning_count")) != 0 or int(_fire.call("pending_count")) != 0 or _light_on() or _fire_fx_nodes() != 0:
		_fail("paused preset change left fire burning=%d pending=%d fx=%d" % [int(_fire.call("burning_count")), int(_fire.call("pending_count")), _fire_fx_nodes()])
	_main.call("_set_paused", false)
	GameSettings.set_preset(1, self)
	await _reset()
	_ok("preset change (running and paused) leaves no burning state")


func _test_caps() -> void:
	var lines: Array[String] = []
	for q in 4:
		BlastFX.quality = q
		_fire.call("sync_preset")
		_main.call("reset_map")
		await _wait(0.45)
		var cap := int(_fire.call("burning_cap"))
		if cap != int(EXPECTED_CAPS[q]):
			_fail("preset %d cap is %d, want %d" % [q, cap, EXPECTED_CAPS[q]])
		var peak := 0
		var peak_props := 0
		var lit: int = int(_fire.call("ignite", WAREHOUSE_WALL, 6.0))
		var started := _wall()
		while _wall() - started < 5.0:
			await _wait(0.05)
			peak = maxi(peak, int(_fire.call("burning_count")) + int(_fire.call("pending_count")))
			peak_props = maxi(peak_props, _burning_props())
		lines.append("preset%d cap=%d peak=%d props=%d/%d" % [q, cap, peak, peak_props, int(_fire.call("prop_cap"))])
		if peak > cap:
			_fail("preset %d fire load %d passed the cap %d" % [q, peak, cap])
		if peak < int(float(cap) * 0.8):
			_fail("preset %d fire only reached %d of cap %d" % [q, peak, cap])
		if peak_props > int(_fire.call("prop_cap")):
			_fail("preset %d burning props %d passed cap %d" % [q, peak_props, int(_fire.call("prop_cap"))])
		_main.call("reset_map")
		await _wait(0.4)
	GameSettings.set_preset(1, self)
	await _reset()
	_ok("per-preset fire caps respected: %s" % ", ".join(lines))


func _test_wind() -> void:
	await _reset()
	if not bool(_fire.call("ignite_cell", 26, 5, 120)):
		_fail("wind test wood cell did not accept fire")
		return
	await _wait(9.0)
	var down := 0
	var up := 0
	var touched: Dictionary = _fire.get("_touched")
	for key in touched.keys():
		var k := key as Vector3i
		if k.x > 26:
			down += 1
		elif k.x < 26:
			up += 1
	print("SFR: wind downwind=%d upwind=%d" % [down, up])
	if down < 10:
		_fail("wind test fire only reached %d cells" % (down + up))
	elif float(down) < float(up) * 1.3:
		_fail("wind did not push the spread downwind (down=%d up=%d)" % [down, up])
	else:
		_ok("wind pushed the spread downwind: %d cells downwind vs %d upwind" % [down, up])
	await _reset()


func _test_slow_motion() -> void:
	await _reset()
	var normal := await _time_to_first_char()
	await _reset()
	Input.action_press("slow_motion")
	await _wait_scale(0.25)
	if absf(Engine.time_scale - 0.25) > 0.003:
		_fail("slow motion did not engage for the fire clock test")
		Input.action_release("slow_motion")
		return
	var slow := await _time_to_first_char()
	Input.action_release("slow_motion")
	await _wait_scale(1.0)
	var ratio := slow / maxf(normal, 0.001)
	print("SFR: slow fire first char normal=%.3fs slow=%.3fs ratio=%.2f" % [normal, slow, ratio])
	if normal < 0.2 or slow < 0.2:
		_fail("bad slow fire timing normal=%.3f slow=%.3f" % [normal, slow])
	elif ratio < 3.0 or ratio > 5.3:
		_fail("slow motion ratio %.2f outside 3.0..5.3" % ratio)
	else:
		_ok("fire char clock slowed %.2fx at 0.25x" % ratio)
	await _reset()
	if int(_fire.call("burning_count")) != 0 or int(_fire.call("pending_count")) != 0:
		_fail("fire state left after slow motion reset")


func _time_to_first_char() -> float:
	var charred0 := int(_fire.call("charred_count"))
	if not bool(_fire.call("ignite_cell", 30, 5, 88)):
		_fail("slow test wood cell did not accept fire")
		return 0.0
	var started := _wall()
	while _wall() - started < 8.0:
		await process_frame
		if int(_fire.call("charred_count")) > charred0:
			return _wall() - started
	_fail("slow test fire never charred a cell")
	return 0.0
