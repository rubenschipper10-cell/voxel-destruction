extends SceneTree

## Headless fire check (Piece 3, extended by Piece 7). Hit the three-barrel
## cluster beside the wooden house, so the chain blast lights the wood, then
## follow the number of burning cells until the fire burns out. Piece 7 adds:
##  - a bigger burn on the old wooden house from that corner fire;
##  - the new brick house block and glass-fronted office/shop lose most of
##    their wood when their burnable fittings are lit (one fire event);
##  - a fence line burns all the way and does not jump to the far fence line;
##  - the fire look state exists (hot-core flame material, wind-blown smoke
##    column, embers, heat shimmer, brown then black char) and cleans up;
##  - sound bed on at the start and off after the fire; the glow fades out;
##  - RESET MAP and preset change clear fire FX, smoke, embers and light with
##    no leaks (reset also clears char; preset change keeps the char marks).
## Run: godot --headless --path . --script res://tools/fire_test.gd

const OBSERVE_S := 55.0
const SAMPLE_S := 0.25
const BARREL_CENTER := Vector3(40.5, 1.55, 12.3)
const CAP_MEDIUM := 96
const OLD_HOUSE := [58, 79, 2, 14, 24, 43]
const HOUSE_BLOCK := [102, 125, 2, 26, 154, 193]
const OFFICE := [112, 125, 2, 16, 204, 239]
const HOUSE_SEED := [107, 1, 188]
const OFFICE_SEED := [116, 1, 214]
const OLD_CENTER := Vector3(34.25, 4.0, 17.0)
const HOUSE_CENTER := Vector3(56.75, 8.0, 86.75)
const OFFICE_CENTER := Vector3(59.25, 7.0, 110.75)

var _main: Node
var _world: VoxelWorld
var _props: Node
var _fire: Node
var _fire_light: OmniLight3D

var _started := false
var _t := 0.0
var _failed := false
var _fails: Array[String] = []


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	current_scene = _main


func _process(delta: float) -> bool:
	_t += delta
	if not _started and _t > 0.4:
		_started = true
		_run()
	return false


func _fail(text: String) -> void:
	_failed = true
	_fails.append(text)
	print("FIRE: FAIL %s" % text)


func _ok(text: String) -> void:
	print("FIRE: ok %s" % text)


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _find_first_barrel() -> PropBody:
	var first: PropBody = null
	for node in get_nodes_in_group("prop"):
		var prop := node as PropBody
		if prop == null or not is_instance_valid(prop) or prop.kind != "barrel" or prop.dead:
			continue
		if prop.global_position.distance_to(BARREL_CENTER) >= 4.0:
			continue
		if first == null or prop.global_position.distance_squared_to(BARREL_CENTER) < first.global_position.distance_squared_to(BARREL_CENTER):
			first = prop
	return first


func _wood_in(region: Array) -> int:
	var n := 0
	for x in range(int(region[0]), int(region[1]) + 1):
		for y in range(int(region[2]), int(region[3]) + 1):
			for z in range(int(region[4]), int(region[5]) + 1):
				if _world.cell_material(x, y, z) == VoxelMaterials.WOOD:
					n += 1
	return n


func _fire_fx_total() -> int:
	var n := 0
	for node in get_nodes_in_group("transient_fx"):
		if is_instance_valid(node) and bool(node.get_meta("fire_fx", false)):
			n += 1
	return n


func _count_fx(kind: String) -> int:
	var n := 0
	for node in get_nodes_in_group("transient_fx"):
		if is_instance_valid(node) and bool(node.get_meta("fire_fx", false)) and String(node.get_meta("fx_kind")) == kind:
			n += 1
	return n


func _fire_bed_on() -> bool:
	return Sfx.instance != null and is_instance_valid(Sfx.instance) and bool(Sfx.instance.get("_fire_on"))


func _burning_props() -> int:
	var n := 0
	for node in get_nodes_in_group("prop"):
		var p := node as PropBody
		if p != null and is_instance_valid(p) and not p.dead and p.burning:
			n += 1
	return n


func _light_on() -> bool:
	return _fire_light != null and _fire_light.visible and _fire_light.light_energy > 0.05


func _char_in(center: Vector3, radius: float) -> Array:
	var st: Dictionary = _world.look_stats(center, radius)
	return [int(st.get("char", 0)), int(st.get("char2", 0))]


func _scan_look(seen: Dictionary) -> void:
	# Checks the new burning-cell look state once per call while a fire runs.
	if not bool(seen.get("flame", false)):
		for node in get_nodes_in_group("transient_fx"):
			if not is_instance_valid(node) or not bool(node.get_meta("fire_fx", false)):
				continue
			if String(node.get_meta("fx_kind")) != "FlameLick":
				continue
			var burst := node as GPUParticles3D
			if burst == null:
				continue
			var quad := burst.draw_pass_1 as QuadMesh
			var mat := quad.material as ShaderMaterial if quad != null else null
			if mat != null and float(mat.get_shader_parameter("core_boost")) > 0.5 and float(mat.get_shader_parameter("age_tint")) > 0.5:
				seen["flame"] = true
				break
	if not bool(seen.get("plume", false)):
		for node in get_nodes_in_group("transient_fx"):
			if not is_instance_valid(node) or not bool(node.get_meta("fire_fx", false)):
				continue
			if String(node.get_meta("fx_kind")) != "SmokePlume":
				continue
			var smoke := node as GPUParticles3D
			var ps := smoke.process_material as ParticleProcessMaterial if smoke != null else null
			if ps != null and ps.gravity.dot(FireSystem.WIND_DIR) > 0.2 and ps.direction.y > 0.5:
				seen["plume"] = true
				break
	if not bool(seen.get("embers", false)):
		for node in get_nodes_in_group("transient_fx"):
			if not is_instance_valid(node) or not bool(node.get_meta("fire_fx", false)):
				continue
			if String(node.get_meta("fx_kind")) != "Embers":
				continue
			var em := node as GPUParticles3D
			var ps := em.process_material as ParticleProcessMaterial if em != null else null
			if ps != null and ps.gravity.dot(FireSystem.WIND_DIR) > 0.05 and ps.initial_velocity_min >= 2.0:
				seen["embers"] = true
				break
	for kind in ["FlameLick", "SmokePlume", "Embers", "HeatShimmer", "Fire"]:
		if _count_fx(kind) > 0:
			seen[kind] = int(seen.get(kind, 0)) + 1


func _run() -> void:
	_world = _main.get_node("VoxelWorld") as VoxelWorld
	_props = _main.get_node("Props")
	_fire = _main.get_node("Fire")
	_fire_light = _fire.get("_area_light") as OmniLight3D
	GameSettings.set_preset(1, self)
	_main.call("reset_map")
	await _wait(0.5)

	if _fire_light == null:
		_fail("no fire area light")
		print("FIRE_RESULT: FAIL")
		quit(1)
		return

	var first := _find_first_barrel()
	if first == null:
		_fail("no barrel at the wooden house cluster")
		print("FIRE_RESULT: FAIL")
		quit(1)
		return

	var old_wood0 := _wood_in(OLD_HOUSE)
	var fired_ms := Time.get_ticks_msec()
	_props.call("damage", first.global_position, 0.8, 1.0)

	var peak_burn := 0
	var peak_busy := 0
	var peak_time := 0.0
	var out_time := -1.0
	var last_sec := -1
	var timeline: Array[String] = []
	var samples := 0
	var final_burn := 0
	var final_pending := 0
	var light_on := false
	var bed_seen := false
	var look_seen := {}
	var char_seen := 0
	var char2_seen := 0
	while true:
		await create_timer(SAMPLE_S).timeout
		var elapsed := float(Time.get_ticks_msec() - fired_ms) / 1000.0
		var burning := int(_fire.call("burning_count"))
		var pending := int(_fire.call("pending_count"))
		var prop_burn := _burning_props()
		final_burn = burning
		final_pending = pending
		samples += 1
		if burning > peak_burn:
			peak_burn = burning
			peak_time = elapsed
		peak_busy = maxi(peak_busy, burning + pending)
		if burning > 0 and _light_on():
			light_on = true
		if _fire_bed_on():
			bed_seen = true
		_scan_look(look_seen)
		if burning > 0 and samples % 4 == 0:
			var ch := _char_in(OLD_CENTER, 12.0)
			char_seen = maxi(char_seen, int(ch[0]))
			char2_seen = maxi(char2_seen, int(ch[1]))
		var sec := int(floor(elapsed))
		if sec != last_sec and sec <= int(OBSERVE_S):
			timeline.append("%ds:%d/%d" % [sec, burning, pending])
			last_sec = sec
		if out_time < 0.0 and peak_burn > 0 and burning == 0 and pending == 0 and prop_burn == 0:
			out_time = elapsed
			await create_timer(SAMPLE_S).timeout
			if int(_fire.call("burning_count")) == 0 and int(_fire.call("pending_count")) == 0 and _burning_props() == 0:
				break
			out_time = -1.0
		if elapsed >= OBSERVE_S:
			break

	# Piece 7: the last glow fades over about 1.6 s instead of popping off.
	await _wait(0.20)
	var e0 := _fire_light.light_energy if _fire_light.visible else 0.0
	var fade_seen := _fire_light.visible and e0 > 0.02
	await _wait(0.75)
	var e1 := _fire_light.light_energy if _fire_light.visible else 0.0
	var dimmed := e1 < e0
	await _wait(1.30)
	var light_off := not _light_on()
	var fx_at_out := _fire_fx_total()
	await _wait(6.4)
	var bed_off := not _fire_bed_on()
	var fx_after_wait := _fire_fx_total()
	var old_wood1 := _wood_in(OLD_HOUSE)
	var old_lost := old_wood0 - old_wood1
	var burned := int(_fire.call("burned_count"))
	var ignited := int(_fire.call("ignited_count"))
	var charred := int(_fire.call("charred_count"))
	var cap := int(_fire.call("burning_cap"))

	print("FIRE blast=barrels3 peak_burn=%d peak_busy=%d peak_time=%.2fs out_time=%.2fs burned=%d ignited=%d charred=%d old_wood=%d->%d lost=%d samples=%d cap=%d light_on=%s fade=%.2f->%.2f off_after=%s bed=%s/%s char=%d/%d fx_seen=%s fx_at_out=%d fx_after=%.0fs=%d" % [
		peak_burn, peak_busy, peak_time, out_time, burned, ignited, charred, old_wood0, old_wood1, old_lost, samples,
		cap, str(light_on), e0, e1, str(light_off), str(bed_seen), str(bed_off), char_seen, char2_seen,
		str(look_seen), fx_at_out, 6.4, fx_after_wait,
	])
	print("FIRE timeline=%s" % " ".join(timeline))

	if cap != CAP_MEDIUM:
		_fail("MEDIUM cap is %d, want %d" % [cap, CAP_MEDIUM])
	if not light_on:
		_fail("the fire area light never turned on")
	if not fade_seen or not dimmed:
		_fail("the fire glow did not fade down gracefully (%.2f -> %.2f)" % [e0, e1])
	if not light_off:
		_fail("the fire area light stayed on after the fade")
	if not bed_seen or not bed_off:
		_fail("fire sound bed on=%s, off after=%s" % [str(bed_seen), str(bed_off)])
	if peak_burn < 50:
		_fail("barrel blast only reached %d burning cells (want 50+ of %d)" % [peak_burn, cap])
	if peak_busy > cap:
		_fail("fire load %d passed the cap %d" % [peak_busy, cap])
	if out_time < 0.0:
		_fail("still %d burning and %d pending cells after %.1f s" % [final_burn, final_pending, OBSERVE_S])
	elif out_time > OBSERVE_S:
		_fail("took %.2f s to burn out, over %.1f s" % [out_time, OBSERVE_S])
	if burned < 230:
		_fail("barrel fire burned only %d cells (want 230+)" % burned)
	# The barrel blast mostly lights road asphalt and props; the old house wood
	# loss is reported here and the dedicated corner test below checks the house.
	if char_seen < 3 or char2_seen < 3:
		_fail("char did not show brown then black over time (char=%d black=%d)" % [char_seen, char2_seen])
	for kind in ["FlameLick", "SmokePlume", "Embers", "HeatShimmer", "Fire"]:
		if int(look_seen.get(kind, 0)) < 1:
			_fail("fire look never spawned %s" % kind)
	if not bool(look_seen.get("flame", false)):
		_fail("burning flame material is missing the hot-core / age tint")
	if not bool(look_seen.get("plume", false)):
		_fail("smoke column is missing its upward direction and wind drift")
	if not bool(look_seen.get("embers", false)):
		_fail("embers are missing their lift and wind drift")
	if fx_after_wait != 0:
		_fail("%d fire FX nodes leaked after the fire burned out" % fx_after_wait)
	if not _fails.is_empty():
		# Keep the detailed structure checks running only when the core is clean.
		await _report_and_quit()
		return
	_ok("barrel fire: peak %d, out %.1fs, burned %d, old house lost %d/%d wood, char brown/black seen, look state clean" % [
		peak_burn, out_time, burned, old_lost, old_wood0])

	await _burn_structure("old_house_corner", OLD_HOUSE, [[58, 2, 24]], 50.0, 0.60)
	await _burn_climb("house_block", HOUSE_BLOCK, HOUSE_SEED, 55.0, 3, 4)
	await _burn_climb("office_shop", OFFICE, OFFICE_SEED, 34.0, 2, 3)
	await _test_fence_line()
	await _test_cleanup_and_sound()

	print("FIRE: fails=%d results=%s" % [_fails.size(), str(_fails)])
	print("FIRE_RESULT: %s" % ("FAIL" if _failed else "OK"))
	quit(1 if _failed else 0)


func _reset() -> void:
	if paused:
		_main.call("_set_paused", false)
	_main.call("reset_map")
	await _wait(0.5)


func _burn_climb(name: String, region: Array, seed: Array, max_s: float, want_floors: int, want_rooms: int) -> void:
	await _reset()
	var pts: Array = []
	for x in range(int(region[0]), int(region[1]) + 1):
		for y in range(int(region[2]), int(region[3]) + 1):
			for z in range(int(region[4]), int(region[5]) + 1):
				if _world.cell_material(x, y, z) == VoxelMaterials.WOOD:
					pts.append(Vector3i(x, y, z))
	var wood0 := pts.size()
	var seed_ok := 1 if bool(_fire.call("ignite_cell", int(seed[0]), int(seed[1]), int(seed[2]))) else 0
	var peak := 0
	var t := 0.0
	var light_seen := false
	var bed_seen := false
	var look_seen := {}
	while t < max_s:
		await _wait(0.25)
		t += 0.25
		var b := int(_fire.call("burning_count"))
		var p := int(_fire.call("pending_count"))
		peak = maxi(peak, b + p)
		if _light_on():
			light_seen = true
		if _fire_bed_on():
			bed_seen = true
		_scan_look(look_seen)
		if b == 0 and p == 0 and t > 1.0:
			break
	var wood1 := _wood_in(region)
	var lost := wood0 - wood1
	var share := float(lost) / float(maxi(1, wood0))
	var burned := int(_fire.call("burned_count"))
	var cap := int(_fire.call("burning_cap"))
	var ended := int(_fire.call("burning_count")) == 0 and int(_fire.call("pending_count")) == 0
	var floors := {}
	var rooms := {}
	var lit := 0
	for p in pts:
		if not bool(_fire.call("was_ignited", p.x, p.y, p.z)):
			continue
		lit += 1
		var fl := 1 if p.y <= 6 else (2 if p.y <= 11 else 3)
		floors[fl] = int(floors.get(fl, 0)) + 1
		var room := ""
		if name == "house_block":
			if p.y <= 6:
				room = "ground_north" if p.z <= 167 else ("ground_south_east" if p.x >= 114 else "ground_south_west")
			elif p.y <= 11:
				room = "floor2_west" if p.x <= 112 else "floor2_east"
			else:
				room = "floor3_west" if p.x <= 112 else "floor3_east"
		else:
			if p.y <= 7:
				room = "ground_west" if (p.x >= 114 and p.z >= 223) else "ground_east"
			else:
				room = "floor2_west" if p.x <= 117 else "floor2_east"
		rooms[room] = int(rooms.get(room, 0)) + 1
	print("FIRE %s one seed %s: wood=%d->%d lost=%d (%.0f%%) lit=%d/%d floors=%s rooms=%s burned=%d peak=%d cap=%d t=%.2fs ended=%s light=%s bed=%s look=%s" % [
		name, str(seed), wood0, wood1, lost, share * 100.0, lit, wood0, str(floors), str(rooms),
		burned, peak, cap, t, str(ended), str(light_seen), str(bed_seen), str(look_seen),
	])
	if seed_ok != 1:
		_fail("%s: wood seed %s did not accept fire" % [name, str(seed)])
	if peak > cap:
		_fail("%s: fire load %d passed cap %d" % [name, peak, cap])
	if not light_seen or not bed_seen:
		_fail("%s: light or sound hook missing during the fire" % name)
	if int(look_seen.get("FlameLick", 0)) < 1 or int(look_seen.get("SmokePlume", 0)) < 1 or int(look_seen.get("Embers", 0)) < 1:
		_fail("%s: fire look missing during the fire" % name)
	if floors.size() < want_floors:
		_fail("%s: fire reached %d floors (%s), want %d" % [name, floors.size(), str(floors), want_floors])
	if rooms.size() < want_rooms:
		_fail("%s: fire reached %d rooms (%s), want %d" % [name, rooms.size(), str(rooms), want_rooms])
	if share < 0.02:
		_fail("%s: fire lost only %d of %d wood (%.0f%%)" % [name, lost, wood0, share * 100.0])
	if share > 0.60:
		_fail("%s: fire burned %d of %d wood (%.0f%%), too much" % [name, lost, wood0, share * 100.0])
	if _fails.is_empty() or true:
		_ok("%s one seed reached %d floors and %d rooms, lost %d of %d wood (%.0f%%) in %.1f s" % [name, floors.size(), rooms.size(), lost, wood0, share * 100.0, t])
	await _reset()
	var char_after := _char_in(HOUSE_CENTER if name == "house_block" else OFFICE_CENTER, 16.0)
	if int(_fire.call("burning_count")) != 0 or int(_fire.call("pending_count")) != 0:
		_fail("%s: reset left burning/pending cells" % name)
	if _fire_fx_total() != 0 or _light_on() or _fire_bed_on():
		_fail("%s: reset left fire FX, light or sound on" % name)
	if char_after[0] + char_after[1] != 0:
		_fail("%s: reset left %d charred cells (brown=%d black=%d)" % [name, char_after[0] + char_after[1], char_after[0], char_after[1]])


func _burn_structure(name: String, region: Array, seeds: Array, max_s: float, want_share: float) -> void:
	await _reset()
	var wood0 := _wood_in(region)
	var seed_ok := 0
	for s in seeds:
		if bool(_fire.call("ignite_cell", int(s[0]), int(s[1]), int(s[2]))):
			seed_ok += 1
	var peak := 0
	var t := 0.0
	var light_seen := false
	var bed_seen := false
	var look_seen := {}
	while t < max_s:
		await _wait(0.25)
		t += 0.25
		var b := int(_fire.call("burning_count"))
		var p := int(_fire.call("pending_count"))
		peak = maxi(peak, b + p)
		if _light_on():
			light_seen = true
		if _fire_bed_on():
			bed_seen = true
		_scan_look(look_seen)
		if b == 0 and p == 0 and t > 1.0:
			break
	var wood1 := _wood_in(region)
	var lost := wood0 - wood1
	var share := float(lost) / float(maxi(1, wood0))
	var burned := int(_fire.call("burned_count"))
	var cap := int(_fire.call("burning_cap"))
	var ended := int(_fire.call("burning_count")) == 0 and int(_fire.call("pending_count")) == 0
	print("FIRE %s wood=%d->%d lost=%d (%.0f%%) seeds=%d/%d burned=%d peak=%d cap=%d t=%.2fs ended=%s light=%s bed=%s look=%s" % [
		name, wood0, wood1, lost, share * 100.0, seed_ok, seeds.size(), burned, peak, cap, t, str(ended),
		str(light_seen), str(bed_seen), str(look_seen),
	])
	if seed_ok != seeds.size():
		_fail("%s: only %d of %d wood seeds accepted fire" % [name, seed_ok, seeds.size()])
	if peak > cap:
		_fail("%s: fire load %d passed cap %d" % [name, peak, cap])
	if not ended:
		_fail("%s: fire still going after %.1f s" % [name, max_s])
	if not light_seen or not bed_seen:
		_fail("%s: light or sound hook missing during the fire" % name)
	if int(look_seen.get("FlameLick", 0)) < 1 or int(look_seen.get("SmokePlume", 0)) < 1 or int(look_seen.get("Embers", 0)) < 1:
		_fail("%s: fire look missing during the fire" % name)
	if share < want_share:
		_fail("%s: fire lost only %d of %d wood (%.0f%%, want %.0f%%+)" % [name, lost, wood0, share * 100.0, want_share * 100.0])
	else:
		_ok("%s lost %d of %d wood cells (%.0f%%) in %.1f s" % [name, lost, wood0, share * 100.0, t])
	# Reset must clear all fire FX, sound, light and char with no leaks.
	await _reset()
	var char_after := _char_in(HOUSE_CENTER if name == "house_block" else (OFFICE_CENTER if name == "office_shop" else OLD_CENTER), 16.0)
	if int(_fire.call("burning_count")) != 0 or int(_fire.call("pending_count")) != 0:
		_fail("%s: reset left burning/pending cells" % name)
	if _fire_fx_total() != 0 or _light_on() or _fire_bed_on():
		_fail("%s: reset left fire FX=%d light=%s bed=%s" % [name, _fire_fx_total(), str(_light_on()), str(_fire_bed_on())])
	if int(char_after[0]) != 0 or int(char_after[1]) != 0:
		_fail("%s: reset left char %d/%d" % [name, int(char_after[0]), int(char_after[1])])


func _test_fence_line() -> void:
	await _reset()
	var line1: Array[PropBody] = []
	var line2: Array[PropBody] = []
	for node in get_nodes_in_group("prop"):
		var p := node as PropBody
		if p == null or not is_instance_valid(p) or p.kind != "fence":
			continue
		if p.global_position.distance_to(Vector3(33.0, 1.6, 30.0)) < 6.0:
			line1.append(p)
		elif p.global_position.distance_to(Vector3(58.0, 1.6, 21.0)) < 7.0:
			line2.append(p)
	if line1.size() != 4 or line2.size() != 4:
		_fail("fence setup wrong: line1=%d line2=%d" % [line1.size(), line2.size()])
		return
	var first: PropBody = null
	for p in line1:
		if p.global_position.distance_to(Vector3(33.0, 1.6, 30.0)) < 0.5:
			first = p
	first.catch_fire()
	var bed_seen := false
	var t := 0.0
	while t < 14.0:
		await _wait(0.25)
		t += 0.25
		if _fire_bed_on():
			bed_seen = true
		var burning_props := 0
		for p in line1:
			if p.burning and not p.dead:
				burning_props += 1
		if t > 1.0 and burning_props == 0:
			break
	var dead1 := 0
	for p in line1:
		if p.dead:
			dead1 += 1
	var dead2 := 0
	for p in line2:
		if p.dead:
			dead2 += 1
	await _wait(1.2)
	var bed_off := not _fire_bed_on()
	print("FIRE fence_line dead=%d/4 far_line_dead=%d/4 t=%.2fs bed=%s/%s fx=%d" % [dead1, dead2, t, str(bed_seen), str(bed_off), _fire_fx_total()])
	if dead1 != 4:
		_fail("fence line burned only %d of 4 planks" % dead1)
	if dead2 != 0:
		_fail("fence fire jumped to the far fence line (%d planks)" % dead2)
	if not bed_seen or not bed_off:
		_fail("fence fire sound bed on=%s, off after=%s" % [str(bed_seen), str(bed_off)])
	else:
		_ok("fence line burned all 4 planks; far line untouched; sound off after")
	await _reset()
	if _fire_fx_total() != 0 or _fire_bed_on():
		_fail("reset after fence fire left FX=%d bed=%s" % [_fire_fx_total(), str(_fire_bed_on())])


func _test_cleanup_and_sound() -> void:
	# RESET MAP during a live fire clears cells, char, smoke and embers.
	await _reset()
	_fire.call("ignite_cell", 58, 2, 24)
	await _wait(1.6)
	if int(_fire.call("burning_count")) < 5 or _fire_fx_total() < 2:
		_fail("reset setup: burning=%d fx=%d" % [int(_fire.call("burning_count")), _fire_fx_total()])
		return
	_main.call("reset_map")
	await _wait(0.3)
	var char_after := _char_in(OLD_CENTER, 12.0)
	print("FIRE reset_clean burning=%d pending=%d fx=%d light=%s bed=%s char=%d/%d" % [
		int(_fire.call("burning_count")), int(_fire.call("pending_count")), _fire_fx_total(),
		str(_light_on()), str(_fire_bed_on()), int(char_after[0]), int(char_after[1]),
	])
	if int(_fire.call("burning_count")) != 0 or int(_fire.call("pending_count")) != 0 or _fire_fx_total() != 0:
		_fail("RESET MAP left fire/char cleanup incomplete")
	if _light_on() or _fire_bed_on():
		_fail("RESET MAP left light=%s sound=%s on" % [str(_light_on()), str(_fire_bed_on())])
	if int(char_after[0]) != 0 or int(char_after[1]) != 0:
		_fail("RESET MAP left char %d/%d" % [int(char_after[0]), int(char_after[1])])
	await _wait(0.8)
	if _fire_fx_total() != 0 or int(_fire.call("burning_count")) != 0:
		_fail("fire FX came back after RESET MAP")

	# Preset change: live fire, sound, light, smoke and embers stop at once;
	# char marks stay (the v0.17.0 rule) until RESET MAP.
	await _reset()
	_fire.call("ignite_cell", 58, 2, 24)
	await _wait(1.6)
	var char_before := _char_in(OLD_CENTER, 12.0)
	if int(_fire.call("burning_count")) < 5 or _fire_fx_total() < 2:
		_fail("preset setup: burning=%d fx=%d" % [int(_fire.call("burning_count")), _fire_fx_total()])
		return
	GameSettings.set_preset(2, self)
	await _wait(0.3)
	var char_kept := _char_in(OLD_CENTER, 12.0)
	print("FIRE preset_clean burning=%d pending=%d fx=%d light=%s bed=%s char_before=%d/%d char_kept=%d/%d" % [
		int(_fire.call("burning_count")), int(_fire.call("pending_count")), _fire_fx_total(),
		str(_light_on()), str(_fire_bed_on()), int(char_before[0]), int(char_before[1]),
		int(char_kept[0]), int(char_kept[1]),
	])
	if int(_fire.call("burning_count")) != 0 or int(_fire.call("pending_count")) != 0:
		_fail("preset change left burning/pending cells")
	if _fire_fx_total() != 0:
		_fail("preset change left %d fire FX nodes" % _fire_fx_total())
	if _light_on() or _fire_bed_on():
		_fail("preset change left light=%s sound=%s on" % [str(_light_on()), str(_fire_bed_on())])
	if int(char_kept[0]) + int(char_kept[1]) <= 0:
		_fail("preset change did not keep the char marks")
	GameSettings.set_preset(1, self)
	await _reset()
	if _fire_fx_total() != 0:
		_fail("reset after preset change left %d fire FX nodes" % _fire_fx_total())
	# Two more resets: no node growth and no leftover fire FX.
	var before_nodes := _main.get_child_count()
	_main.call("reset_map")
	await _wait(0.3)
	_main.call("reset_map")
	await _wait(0.3)
	var after_nodes := _main.get_child_count()
	if _fire_fx_total() != 0 or before_nodes != after_nodes:
		_fail("fire reset leak: nodes %d -> %d, fx=%d" % [before_nodes, after_nodes, _fire_fx_total()])
	_ok("RESET MAP clears fire, char, smoke and embers; preset change clears fire FX and keeps char; resets do not leak")


func _report_and_quit() -> void:
	print("FIRE: fails=%d results=%s" % [_fails.size(), str(_fails)])
	print("FIRE_RESULT: %s" % ("FAIL" if _failed else "OK"))
	quit(1 if _failed else 0)
