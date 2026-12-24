extends SceneTree

## Piece 32 slow motion check. Proves the hold key, the smooth ramp, the Esc
## slider range and save, the HUD hint, the audio pitch hook, that blasts,
## collapse and weapon timers span about four times the wall time at 0.25x,
## that nothing jams after slow motion, and that reset, pause, focus loss and
## the game root leaving the tree all cancel it cleanly.
## Run: godot --headless --path . --script res://tools/slow_motion_test.gd

const YAW := PI
const ROCKET_SPOT := Vector3(22.0, 1.3, 12.0)
const GRENADE_SPOT := Vector3(22.0, 1.3, 4.0)
const NUKE_SPOT := Vector3(52.0, 1.3, 52.0)
const COLLAPSE_SPOT := Vector3(14.0, 1.3, 41.4)
const COLLAPSE_YAW := 0.0
const COLLAPSE_MILESTONE := 50
const SLOW := 0.25
const RATIO_LOW := 3.0
const RATIO_HIGH := 5.3

var _main: Node
var _world: VoxelWorld
var _debris: Node
var _fire: Node
var _hud: Node
var _player: CharacterBody3D
var _weapons: Node3D
var _props: Node
var _hint: Label
var _slow_label: Label
var _started := false
var _failed := false
var _fails: Array[String] = []


func _initialize() -> void:
	var packed: PackedScene = load("res://scenes/main.tscn")
	if packed == null:
		push_error("slow: could not load main.tscn")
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
	print("slow: FAIL %s" % text)


func _ok(text: String) -> void:
	print("slow: ok %s" % text)


func _wall() -> float:
	return float(Time.get_ticks_usec()) / 1000000.0


func _wall_wait(seconds: float) -> void:
	var until := _wall() + seconds
	while _wall() < until:
		await process_frame


func _frames(count: int) -> void:
	for i in count:
		await process_frame


func _wait_scale(target: float, limit := 1.5) -> float:
	var started := _wall()
	while absf(Engine.time_scale - target) > 0.002 and _wall() - started < limit:
		await process_frame
	return _wall() - started


func _key(code: Key, down: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = code
	ev.pressed = down
	Input.parse_input_event(ev)


func _teleport(pos: Vector3, yaw: float) -> void:
	_player.global_position = pos
	_player.velocity = Vector3.ZERO
	_player.rotation = Vector3(0.0, yaw, 0.0)
	_player.set("_pitch", 0.0)


func _wait_ready(slot: int, limit := 3.0) -> bool:
	var started := _wall()
	while _wall() - started < limit:
		if bool(_weapons.call("ready_to_fire", slot)):
			return true
		await process_frame
	return bool(_weapons.call("ready_to_fire", slot))


func _wait_destroyed_above(value: int, limit: float) -> bool:
	var started := _wall()
	while _wall() - started < limit:
		if int(_world.destroyed_total) > value:
			return true
		await process_frame
	return int(_world.destroyed_total) > value


func _wait_collapsed_above(value: int, limit: float) -> bool:
	var started := _wall()
	while _wall() - started < limit:
		if int(_world.collapsed_total) > value:
			return true
		await process_frame
	return int(_world.collapsed_total) > value


func _wait_nuke_stages(stages: int, limit: float) -> bool:
	var started := _wall()
	while _wall() - started < limit:
		var nuke: Node = null
		var nodes := get_nodes_in_group("nuke_strike")
		if not nodes.is_empty():
			nuke = nodes[0]
		if nuke != null and is_instance_valid(nuke) and int(nuke.call("stages_done")) >= stages:
			return true
		await process_frame
	return false


func _reset_clean() -> void:
	Input.action_release("slow_motion")
	if paused:
		_main.call("_set_paused", false)
	_main.call("reset_map")
	await _wall_wait(0.35)
	if not is_equal_approx(Engine.time_scale, 1.0):
		_fail("reset did not return time scale to 1.0 (%.3f)" % Engine.time_scale)


func _slow_on() -> float:
	Input.action_press("slow_motion")
	return await _wait_scale(SLOW, 1.2)


func _slow_off() -> float:
	Input.action_release("slow_motion")
	return await _wait_scale(1.0, 1.2)


func _ratio(name: String, normal: float, slow: float) -> void:
	var ratio := slow / maxf(normal, 0.001)
	print("slow: %s normal=%.3fs slow=%.3fs ratio=%.2f" % [name, normal, slow, ratio])
	if normal <= 0.05 or slow <= 0.05:
		_fail("%s: bad timing normal=%.3f slow=%.3f" % [name, normal, slow])
	elif ratio < RATIO_LOW or ratio > RATIO_HIGH:
		_fail("%s: ratio %.2f outside %.1f..%.1f" % [name, ratio, RATIO_LOW, RATIO_HIGH])
	else:
		_ok("%s spans %.2fx the wall time at 0.25x" % [name, ratio])


func _run() -> void:
	await _wall_wait(0.7)
	_world = _main.get_node("VoxelWorld") as VoxelWorld
	_debris = _main.get_node("Debris")
	_fire = _main.get_node("Fire")
	_hud = _main.get_node("HUD")
	_player = _main.get_node("Player") as CharacterBody3D
	_weapons = _player.get_node("Head/Camera/Weapons") as Node3D
	_props = _main.get_node("Props")
	_hint = _hud.find_child("ControlsHint", true, false) as Label
	_slow_label = _hud.find_child("SlowMotion", true, false) as Label
	await _test_static_and_settings()
	await _test_ramp_and_hint()
	await _test_timing()
	await _test_post_slow_weapon()
	await _test_cancel_on_reset()
	await _test_cancel_on_pause_and_focus()
	await _test_preset_change()
	await _test_death_of_effect()
	print("slow: fails=%d results=%s" % [_fails.size(), str(_fails)])
	print("SLOW_MOTION_RESULT: %s" % ("FAIL" if _failed else "OK"))
	quit(1 if _failed else 0)


func _test_static_and_settings() -> void:
	if not InputMap.has_action("slow_motion"):
		_fail("no slow_motion input action")
		return
	var events := InputMap.action_get_events("slow_motion")
	var key_found := false
	for ev in events:
		if ev is InputEventKey and (ev as InputEventKey).physical_keycode == KEY_Q:
			key_found = true
	if not key_found:
		_fail("slow_motion is not bound to Q")
	var clash: Array[String] = []
	for action in InputMap.get_actions():
		if String(action) == "slow_motion":
			continue
		for ev in InputMap.action_get_events(action):
			if ev is InputEventKey and (ev as InputEventKey).physical_keycode == KEY_Q:
				clash.append(String(action))
	if not clash.is_empty():
		_fail("Q clashes with %s" % str(clash))
	if GameSettings.slow_motion != 0.25:
		_fail("default slow motion is %.2f, want 0.25" % GameSettings.slow_motion)

	var slider := _hud.find_child("SlowSlider", true, false) as HSlider
	var value_label := _hud.find_child("SlowValue", true, false) as Label
	if slider == null or value_label == null:
		_fail("Esc graphics panel has no slow motion slider or value label")
		return
	if absf(slider.min_value - 0.1) > 0.001 or absf(slider.max_value - 0.9) > 0.001:
		_fail("slider range is %.2f..%.2f, want 0.1..0.9" % [slider.min_value, slider.max_value])
	if absf(slider.value - 0.25) > 0.001:
		_fail("slider starts at %.2f, want 0.25" % slider.value)
	slider.value = 0.5
	await _frames(2)
	if absf(GameSettings.slow_motion - 0.5) > 0.001:
		_fail("slider change did not reach settings (%.2f)" % GameSettings.slow_motion)
	if value_label.text != "0.50x":
		_fail("slider value label is '%s', want '0.50x'" % value_label.text)
	# Hold at the 0.5 slider value to prove it is the speed target.
	Input.action_press("slow_motion")
	var waited := await _wait_scale(0.5, 1.2)
	if absf(Engine.time_scale - 0.5) > 0.003:
		_fail("time scale did not reach the 0.5 slider value (%.3f)" % Engine.time_scale)
	await _slow_off()
	print("slow: 0.5x slider ramp %.3fs" % waited)
	GameSettings.load_settings()
	if absf(GameSettings.slow_motion - 0.5) > 0.001:
		_fail("slow motion setting did not save/load (%.2f)" % GameSettings.slow_motion)
	GameSettings.set_slow_motion(2.0)
	if absf(GameSettings.slow_motion - 0.9) > 0.001:
		_fail("slow motion upper clamp gave %.2f" % GameSettings.slow_motion)
	GameSettings.set_slow_motion(0.01)
	if absf(GameSettings.slow_motion - 0.1) > 0.001:
		_fail("slow motion lower clamp gave %.2f" % GameSettings.slow_motion)
	slider.value = 0.25
	await _frames(2)
	GameSettings.load_settings()
	if absf(GameSettings.slow_motion - 0.25) > 0.001 or value_label.text != "0.25x":
		_fail("slider did not return to 0.25 (%.2f, '%s')" % [GameSettings.slow_motion, value_label.text])
	if _slow_label == null:
		_fail("HUD has no SlowMotion hint label")
	elif _slow_label.visible:
		_fail("slow motion hint is visible at rest")
	if _hint == null:
		_fail("HUD has no bottom controls hint")
	else:
		var f := _hint.get_theme_font("font")
		var w := f.get_string_size(_hint.text, HORIZONTAL_ALIGNMENT_LEFT, -1, _hint.get_theme_font_size("font_size")).x
		print("slow: hint width=%.1f of %.1f '%s'" % [w, _hint.size.x, _hint.text])
		if not _hint.text.contains("Q slow"):
			_fail("bottom controls hint does not name the Q slow key")
		if w > _hint.size.x:
			_fail("bottom controls hint is %.1f px in %.0f px" % [w, _hint.size.x])
	_ok("Q binding, slider 0.1..0.9, save/load and HUD labels")


func _test_ramp_and_hint() -> void:
	await _reset_clean()
	if not is_equal_approx(Engine.time_scale, 1.0):
		_fail("time scale not 1 at start of ramp test")
	_key(KEY_Q, true)
	if not is_equal_approx(Engine.time_scale, 1.0):
		_fail("time scale snapped inside the key event")
	var started := _wall()
	var saw_mid_in := false
	while Engine.time_scale > SLOW + 0.001 and _wall() - started < 1.5:
		await process_frame
		if Engine.time_scale < 0.98 and Engine.time_scale > SLOW + 0.02:
			saw_mid_in = true
	var ramp_in := _wall() - started
	if not saw_mid_in:
		_fail("ramp in had no intermediate time scale (hard snap?)")
	if ramp_in < 0.04 or ramp_in > 0.6:
		_fail("ramp in took %.3fs wall, want about 0.135s" % ramp_in)
	await _wall_wait(0.25)
	if absf(Engine.time_scale - SLOW) > 0.002:
		_fail("held time scale is %.3f, want 0.25" % Engine.time_scale)
	if _slow_label == null or not _slow_label.visible:
		_fail("HUD slow hint not visible while held")
	elif not _slow_label.text.contains("0.25x"):
		_fail("HUD slow hint text is '%s'" % _slow_label.text)
	if absf(Sfx.pitch_mul - 0.6625) > 0.02:
		_fail("audio pitch multiplier is %.3f, want about 0.6625" % Sfx.pitch_mul)
	var wind: Variant = Sfx.instance.get("_wind") if Sfx.instance != null and is_instance_valid(Sfx.instance) else null
	if wind != null and absf((wind as AudioStreamPlayer).pitch_scale - Sfx.pitch_mul) > 0.001:
		_fail("wind loop pitch %.3f does not match slow pitch %.3f" % [(wind as AudioStreamPlayer).pitch_scale, Sfx.pitch_mul])
	_key(KEY_Q, false)
	started = _wall()
	var saw_mid_out := false
	while Engine.time_scale < 0.999 and _wall() - started < 1.5:
		await process_frame
		if Engine.time_scale > SLOW + 0.02 and Engine.time_scale < 0.98:
			saw_mid_out = true
	var ramp_out := _wall() - started
	if not saw_mid_out:
		_fail("ramp out had no intermediate time scale (hard snap?)")
	if ramp_out < 0.04 or ramp_out > 0.6:
		_fail("ramp out took %.3fs wall, want about 0.135s" % ramp_out)
	await _frames(3)
	if absf(Engine.time_scale - 1.0) > 0.001:
		_fail("release left time scale at %.3f" % Engine.time_scale)
	if _slow_label != null and _slow_label.visible:
		_fail("HUD slow hint stayed visible after release")
	if absf(Sfx.pitch_mul - 1.0) > 0.001:
		_fail("audio pitch stayed at %.3f after release" % Sfx.pitch_mul)
	_ok("ramp in %.3fs, ramp out %.3fs, hint and pitch" % [ramp_in, ramp_out])


func _test_timing() -> void:
	# Normal speed reference times.
	await _reset_clean()
	_teleport(ROCKET_SPOT, YAW)
	_weapons.call("set_active", 1)
	await _wall_wait(0.25)
	await _wait_ready(1, 2.0)
	var t0 := _wall()
	_weapons.call("fire")
	await _wait_ready(1, 2.5)
	var cd_normal := _wall() - t0

	await _reset_clean()
	_teleport(GRENADE_SPOT, YAW)
	_weapons.call("set_active", 6)
	await _wall_wait(0.25)
	await _wait_ready(6, 2.0)
	var before := int(_world.destroyed_total)
	t0 = _wall()
	_weapons.call("fire")
	var gren_ok := await _wait_destroyed_above(before, 6.0)
	var gren_normal := _wall() - t0
	if not gren_ok:
		_fail("normal grenade blast did not happen")

	await _reset_clean()
	_teleport(NUKE_SPOT, YAW)
	_weapons.call("set_active", 3)
	await _wall_wait(0.25)
	await _wait_ready(3, 2.0)
	t0 = _wall()
	_weapons.call("fire")
	var nuke_ok := await _wait_nuke_stages(17, 6.0)
	var nuke_normal := _wall() - t0
	if not nuke_ok:
		_fail("normal nuke did not finish its 17 stages")

	await _reset_clean()
	_teleport(COLLAPSE_SPOT, COLLAPSE_YAW)
	_weapons.call("set_active", 1)
	await _wall_wait(0.25)
	await _wait_ready(1, 2.0)
	before = int(_world.collapsed_total)
	t0 = _wall()
	_weapons.call("fire")
	var collapse_ok := await _wait_collapsed_above(before + COLLAPSE_MILESTONE, 6.0)
	var collapse_normal := _wall() - t0
	if not collapse_ok:
		_fail("normal rocket collapse did not reach %d cells" % COLLAPSE_MILESTONE)

	# Same events while slow motion is held at 0.25x.
	await _reset_clean()
	_teleport(ROCKET_SPOT, YAW)
	_weapons.call("set_active", 1)
	await _wall_wait(0.25)
	await _wait_ready(1, 2.0)
	await _slow_on()
	t0 = _wall()
	_weapons.call("fire")
	var rocket_slow_ok := await _wait_ready(1, 8.0)
	var cd_slow := _wall() - t0
	if not rocket_slow_ok:
		_fail("rocket cooldown did not end during slow motion")
	await _slow_off()

	await _reset_clean()
	_teleport(GRENADE_SPOT, YAW)
	_weapons.call("set_active", 6)
	await _wall_wait(0.25)
	await _wait_ready(6, 2.0)
	before = int(_world.destroyed_total)
	await _slow_on()
	t0 = _wall()
	_weapons.call("fire")
	gren_ok = await _wait_destroyed_above(before, 14.0)
	var gren_slow := _wall() - t0
	if not gren_ok:
		_fail("slow grenade blast did not happen")
	await _slow_off()

	await _reset_clean()
	_teleport(NUKE_SPOT, YAW)
	_weapons.call("set_active", 3)
	await _wall_wait(0.25)
	await _wait_ready(3, 2.0)
	before = int(_world.destroyed_total)
	await _slow_on()
	t0 = _wall()
	_weapons.call("fire")
	nuke_ok = await _wait_nuke_stages(17, 14.0)
	var nuke_slow := _wall() - t0
	if not nuke_ok:
		_fail("slow nuke did not finish its 17 stages")
	# Stability under slow motion: no runaway or non-finite debris.
	await _wall_wait(0.6)
	var bad_bodies := 0
	var fastest := 0.0
	var active: Array = _debris.get("_active")
	for body in active:
		if not is_instance_valid(body):
			continue
		var rb := body as RigidBody3D
		if not rb.global_position.is_finite():
			bad_bodies += 1
		fastest = maxf(fastest, rb.linear_velocity.length())
	if bad_bodies > 0:
		_fail("slow nuke left %d non-finite debris bodies" % bad_bodies)
	if fastest > 120.0:
		_fail("slow nuke debris speed spiked to %.1f m/s" % fastest)
	if int(_debris.call("live_count")) <= 0:
		_fail("slow nuke made no live debris")
	print("slow: nuke slow debris live=%d fastest=%.1f" % [int(_debris.call("live_count")), fastest])
	await _slow_off()

	await _reset_clean()
	_teleport(COLLAPSE_SPOT, COLLAPSE_YAW)
	_weapons.call("set_active", 1)
	await _wall_wait(0.25)
	await _wait_ready(1, 2.0)
	before = int(_world.collapsed_total)
	await _slow_on()
	t0 = _wall()
	_weapons.call("fire")
	collapse_ok = await _wait_collapsed_above(before + COLLAPSE_MILESTONE, 14.0)
	var collapse_slow := _wall() - t0
	if not collapse_ok:
		_fail("slow rocket collapse did not reach %d cells" % COLLAPSE_MILESTONE)
	await _slow_off()
	await _reset_clean()

	print("slow: normal cds: rocket=%.3f grenade=%.3f nuke=%.3f collapse=%d=%.3f" % [
		cd_normal, gren_normal, nuke_normal, COLLAPSE_MILESTONE, collapse_normal,
	])
	_ratio("rocket cooldown", cd_normal, cd_slow)
	_ratio("grenade blast", gren_normal, gren_slow)
	_ratio("nuke blast stages", nuke_normal, nuke_slow)
	_ratio("collapse to %d cells" % COLLAPSE_MILESTONE, collapse_normal, collapse_slow)


func _test_post_slow_weapon() -> void:
	await _reset_clean()
	_teleport(ROCKET_SPOT, YAW)
	_weapons.call("set_active", 1)
	await _wall_wait(0.25)
	await _wait_ready(1, 2.0)
	await _slow_on()
	_weapons.call("fire")
	await _wall_wait(0.6)
	await _slow_off()
	if not await _wait_ready(1, 2.5):
		_fail("rocket not ready after slow motion released")
	if int(_weapons.call("ammo_of", 1)) != 5:
		_fail("rocket ammo after first slow shot is %d, want 5" % int(_weapons.call("ammo_of", 1)))
	var before := int(_world.destroyed_total)
	_weapons.call("fire")
	await _wall_wait(1.3)
	if int(_weapons.call("ammo_of", 1)) != 4:
		_fail("rocket jammed after slow motion: ammo %d, want 4" % int(_weapons.call("ammo_of", 1)))
	if int(_world.destroyed_total) <= before:
		_fail("rocket after slow motion removed no cells")
	if not await _wait_ready(1, 2.0):
		_fail("rocket did not recover after the second shot")
	_ok("rocket fires again normally after slow motion")


func _test_cancel_on_reset() -> void:
	await _reset_clean()
	var initial := int(_world.get("initial_cell_count"))
	_teleport(ROCKET_SPOT, YAW)
	_weapons.call("set_active", 1)
	await _wall_wait(0.25)
	await _wait_ready(1, 2.0)
	await _slow_on()
	_weapons.call("fire")
	await _wall_wait(0.5)
	_main.call("reset_map")
	if not is_equal_approx(Engine.time_scale, 1.0):
		_fail("reset while slowed left time scale at %.3f" % Engine.time_scale)
	if _slow_label != null and _slow_label.visible:
		_fail("reset while slowed left the HUD hint visible")
	if absf(Sfx.pitch_mul - 1.0) > 0.001:
		_fail("reset while slowed left audio pitch at %.3f" % Sfx.pitch_mul)
	Input.action_release("slow_motion")
	await _wall_wait(0.5)
	if not is_equal_approx(Engine.time_scale, 1.0):
		_fail("time scale changed after reset and release (%.3f)" % Engine.time_scale)
	if int(_world.destroyed_total) != 0:
		_fail("blast in slow motion damaged the map after reset (%d cells)" % int(_world.destroyed_total))
	if int(_world.call("live_cell_count")) != initial:
		_fail("reset while slowed left cells missing")
	if int(_debris.call("live_count")) != 0 or int(_fire.call("burning_count")) != 0:
		_fail("reset while slowed left debris or fire")
	if int(_weapons.call("charges_count")) != 0 or int(_weapons.get("active")) != 0:
		_fail("reset while slowed left weapon state")
	if _player.global_position.distance_to(_main.get("_start_origin")) > 0.6:
		_fail("reset while slowed did not move the player back")
	_ok("reset cancels slow motion and leaves no state")


func _test_cancel_on_pause_and_focus() -> void:
	await _reset_clean()
	await _slow_on()
	_key(KEY_ESCAPE, true)
	_key(KEY_ESCAPE, false)
	await _frames(3)
	if not paused:
		_fail("Esc did not pause while slowed")
	if not is_equal_approx(Engine.time_scale, 1.0):
		_fail("pause left time scale at %.3f" % Engine.time_scale)
	if _slow_label != null and _slow_label.visible:
		_fail("pause left the slow hint visible")
	Input.action_release("slow_motion")
	await _wall_wait(0.15)
	if not paused or not is_equal_approx(Engine.time_scale, 1.0):
		_fail("state changed while paused")
	_key(KEY_ESCAPE, true)
	_key(KEY_ESCAPE, false)
	await _frames(3)
	if paused:
		_fail("Esc did not resume after pause")
	await _wall_wait(0.15)
	if not is_equal_approx(Engine.time_scale, 1.0):
		_fail("resume restarted slow motion without the key (%.3f)" % Engine.time_scale)
	if _slow_label != null and _slow_label.visible:
		_fail("slow hint visible after resume")

	# Window focus loss also pauses and cancels slow motion.
	await _slow_on()
	_main.notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	await _frames(3)
	if not paused:
		_fail("focus loss did not pause")
	if not is_equal_approx(Engine.time_scale, 1.0):
		_fail("focus loss left time scale at %.3f" % Engine.time_scale)
	if _slow_label != null and _slow_label.visible:
		_fail("focus loss left the slow hint visible")
	Input.action_release("slow_motion")
	await _wall_wait(0.15)
	_key(KEY_ESCAPE, true)
	_key(KEY_ESCAPE, false)
	await _frames(3)
	if paused:
		_fail("Esc did not resume after focus loss")
	await _reset_clean()
	_ok("Esc pause and focus loss cancel slow motion cleanly")


func _test_preset_change() -> void:
	await _reset_clean()
	GameSettings.set_preset(0, self)
	await _slow_on()
	GameSettings.set_preset(3, self)
	await _wall_wait(0.2)
	if absf(Engine.time_scale - SLOW) > 0.002:
		_fail("preset change disturbed slow motion (%.3f)" % Engine.time_scale)
	GameSettings.set_preset(1, self)
	await _wall_wait(0.2)
	if absf(Engine.time_scale - SLOW) > 0.002:
		_fail("second preset change disturbed slow motion (%.3f)" % Engine.time_scale)
	if _slow_label == null or not _slow_label.visible:
		_fail("preset change hid the slow hint")
	await _slow_off()
	await _wall_wait(0.1)
	if not is_equal_approx(Engine.time_scale, 1.0) or (_slow_label != null and _slow_label.visible):
		_fail("preset change broke the return to normal speed")
	await _reset_clean()
	_ok("preset changes while slowed keep slow motion and return cleanly")


func _test_death_of_effect() -> void:
	await _reset_clean()
	await _slow_on()
	if absf(Engine.time_scale - SLOW) > 0.002:
		_fail("could not enter slow motion for the exit test")
	Input.action_release("slow_motion")
	Input.action_press("slow_motion")
	await _frames(2)
	_main.free()
	_input_cleanup()
	await _frames(3)
	if not is_equal_approx(Engine.time_scale, 1.0):
		_fail("freeing the game root left time scale at %.3f" % Engine.time_scale)
	if absf(Sfx.pitch_mul - 1.0) > 0.001:
		_fail("freeing the game root left audio pitch at %.3f" % Sfx.pitch_mul)
	_ok("game root leaving the tree returns time scale and pitch to normal")


func _input_cleanup() -> void:
	Input.action_release("slow_motion")
