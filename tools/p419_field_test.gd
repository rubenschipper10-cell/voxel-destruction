extends SceneTree

## Piece 19 field gate: physics and reactions after Piece 18.
##   SETTLE   a big settled piece stays live on a light field, and joins the
##            heap once a heavy field (a >130-body collapse) has been reached.
##   GLASS    fire heat cracks a glass pane first, then shatters it into glass
##            shards and lets the collapse pass check what the pane held.
##   SPREAD   a burning loose wood piece starts a fire on the road where it rests.
##   REFLECT  the Reflections option removes SSR and sky reflected light, saves
##            to settings.cfg and is wired to the GRAPHICS panel switch.
##
## Every line starts with P419_.
## Run: godot --headless --path . --script res://tools/p419_field_test.gd
## Optional: -- --only settle|glass|spread|reflect

const CELL := 0.5

var _main: Node
var _world: VoxelWorld
var _debris: Node
var _fire: Node
var _only := ""
var _failed := false
var _fails: Array[String] = []
var _started := false
var _t := 0.0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		if String(args[i]) == "--only" and i + 1 < args.size():
			_only = String(args[i + 1])
			i += 2
			continue
		i += 1
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	current_scene = _main


func _process(delta: float) -> bool:
	_t += delta
	if not _started and _t > 0.6:
		_started = true
		_run()
	return false


func _run() -> void:
	_world = _main.get_node("VoxelWorld") as VoxelWorld
	_debris = _main.get_node("Debris")
	_fire = _main.get_node("Fire")
	GameSettings.shake = 0
	GameSettings.set_preset(1, self)
	if _only.is_empty() or _only == "settle":
		await _scenario_settle()
	if _only.is_empty() or _only == "glass":
		await _scenario_glass()
	if _only.is_empty() or _only == "spread":
		await _scenario_spread()
	if _only.is_empty() or _only == "reflect":
		await _scenario_reflect()
	print("P419_SUMMARY fails=%d" % _fails.size())
	for f in _fails:
		print("P419_FAIL: %s" % f)
	print("P419_RESULT: %s" % ("FAILED" if _failed else "OK"))
	quit(1 if _failed else 0)


func _check(ok: bool, msg: String) -> void:
	if not ok:
		_failed = true
		_fails.append(msg)


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _reset() -> void:
	_main.call("reset_map")
	await _wait(0.5)


func _group(cells: Array[Vector3i], mat: int) -> Dictionary:
	var lo: Vector3i = cells[0]
	var hi: Vector3i = cells[0]
	for c in cells:
		lo = Vector3i(mini(lo.x, c.x), mini(lo.y, c.y), mini(lo.z, c.z))
		hi = Vector3i(maxi(hi.x, c.x), maxi(hi.y, c.y), maxi(hi.z, c.z))
	var size := Vector3(hi - lo + Vector3i.ONE) * CELL
	var center := Vector3(lo) * CELL + size * 0.5
	return {"cells": cells, "material": mat, "count": cells.size(), "size": size, "center": center}


## First open road block of w by d asphalt cells with three air cells above.
func _find_road_spot(w: int, d: int) -> Vector3i:
	var grid: PackedByteArray = _world._grid
	var gt := VoxelWorld.GROUND_TOP
	for gz in range(96, 248):
		for gx in range(8, 248):
			var ok := true
			for dz in d:
				for dx in w:
					if int(grid[_world._idx(gx + dx, gt, gz + dz)]) != VoxelMaterials.ASPHALT:
						ok = false
						break
					for dy in range(1, 4):
						if int(grid[_world._idx(gx + dx, gt + dy, gz + dz)]) != 0:
							ok = false
							break
					if not ok:
						break
				if not ok:
					break
			if ok:
				return Vector3i(gx, gt, gz)
	return Vector3i(-1, -1, -1)


# --- 1. a big settled piece holds its live rest, then merges -------------------

func _scenario_settle() -> void:
	await _reset()
	var spot := _find_road_spot(6, 7)
	if spot.x < 0:
		_check(false, "no open road spot for the settle test")
		return
	var cells: Array[Vector3i] = []
	for dz in 5:
		for dx in 4:
			cells.append(Vector3i(spot.x + 1 + dx, spot.y + 1, spot.z + 1 + dz))
	# 1. Light field: a 20-cell slab (over MERGE_MAX_CELLS, 16) rests as a real
	# frozen, asleep body and must NOT be merged away.
	var slab: RigidBody3D = _debris.call("_spawn_group", _group(cells, VoxelMaterials.CONCRETE), Basis.IDENTITY,
		_group(cells, VoxelMaterials.CONCRETE)["center"], 0.0, Vector3.ZERO, 0.0, 0.0, Vector3.ZERO, 1.0, 0.0, 0.0, 0.0, 20, 96, 0.0) as RigidBody3D
	await _wait(2.4)
	var slab_live := slab != null and is_instance_valid(slab) and bool(slab.get_meta("active", false))
	var slab_ok := slab_live and bool(slab.get_meta("settled", false)) and slab.freeze and slab.sleeping
	var light_stats: Dictionary = _debris.call("physics_stats")
	var live_light := int(_debris.call("live_count"))
	var light_big := int(light_stats.get("big_merges", 0))
	print("P419_SETTLE light_live=%d slab_settled=%s slab_asleep=%s big_merges=%d heavy_field=%s" % [
		live_light, str(slab_live and bool(slab.get_meta("settled", false))), str(slab_live and slab.freeze and slab.sleeping), light_big, str(light_stats.get("heavy_field", true)),
	])
	_check(slab_ok, "the lone 20-cell slab on a light field is not live, settled, frozen and asleep")
	_check(live_light == 1, "the light field did not keep exactly its big slab live (%d)" % live_light)
	_check(light_big == 0, "the big slab merged on a light field (%d big merges)" % light_big)
	# 2. Heavy field: once a collapse has filled the field past BIG_MERGE_LIVE
	# (130), a big piece that settles merges into the heap too, so the pile ends
	# with no live bodies. The flag is set by _activate in a real collapse; here
	# it is set directly so the rule is checked without a 3 s house fall.
	await _reset()
	_debris.set("_heavy_field", true)
	_debris.call("_spawn_group", _group(cells, VoxelMaterials.CONCRETE), Basis.IDENTITY,
		_group(cells, VoxelMaterials.CONCRETE)["center"], 0.0, Vector3.ZERO, 0.0, 0.0, Vector3.ZERO, 1.0, 0.0, 0.0, 0.0, 20, 96, 0.0)
	var t := 0.0
	var live_heavy := 1
	while t < 5.0:
		await _wait(0.1)
		t += 0.1
		live_heavy = int(_debris.call("live_count"))
		if live_heavy == 0:
			break
	var heavy_stats: Dictionary = _debris.call("physics_stats")
	var big_merges := int(heavy_stats.get("big_merges", 0))
	var heap := int(_debris.call("heap_shapes"))
	print("P419_SETTLE heavy_live=%d big_merges=%d heap_shapes=%d heavy_field=%s t=%.2f" % [
		live_heavy, big_merges, heap, str(heavy_stats.get("heavy_field", false)), t,
	])
	_check(live_heavy == 0, "the big slab stayed live after a heavy field (%d live)" % live_heavy)
	_check(big_merges >= 1, "the big slab did not merge under heavy-field pressure (%d)" % big_merges)
	_check(heap >= 1, "the merged slab made no heap collider (%d)" % heap)


# --- 2. fire heat cracks glass, then shatters it ------------------------------

func _scenario_glass() -> void:
	await _reset()
	# Pick an exposed glass pane cell with the most glass neighbours.
	var grid: PackedByteArray = _world._grid
	var best := Vector3i(-1, -1, -1)
	var best_score := -1
	for gz in range(8, 248):
		for gx in range(8, 248):
			for gy in range(2, 28):
				if int(grid[_world._idx(gx, gy, gz)]) != VoxelMaterials.GLASS:
					continue
				var score := 0
				var exposed := false
				for d in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 1, 0), Vector3i(0, -1, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]:
					var m := int(grid[_world._idx(gx + d.x, gy + d.y, gz + d.z)])
					if m == 0:
						exposed = true
					elif m == VoxelMaterials.GLASS:
						score += 1
				if exposed and score > best_score:
					best = Vector3i(gx, gy, gz)
					best_score = score
	if best.x < 0:
		_check(false, "no exposed glass cell found on the map")
		return
	var center := Vector3((best.x + 0.5) * CELL, (best.y + 0.5) * CELL, (best.z + 0.5) * CELL)
	var before_stats: Dictionary = _world.call("stress_stats")
	var before_rx: Dictionary = _debris.call("material_reaction_stats")
	var pulses := 0
	var crack_pulse := -1
	var break_pulse := -1
	while pulses < 8:
		_world.call("add_heat_strain", center, 1.6, 0.30)
		pulses += 1
		await _wait(0.15)
		var ws: Dictionary = _world.call("stress_stats")
		if crack_pulse < 0 and int(ws.get("heat_glass_cracked", 0)) > int(before_stats.get("heat_glass_cracked", 0)):
			crack_pulse = pulses
		if int(ws.get("heat_glass_broken", 0)) > int(before_stats.get("heat_glass_broken", 0)):
			break_pulse = pulses
			# Two more pulses heat the rest of the pane so more than one cell shatters.
			for _extra in 2:
				_world.call("add_heat_strain", center, 1.6, 0.30)
				await _wait(0.15)
			break
	await _wait(0.6)
	var after_stats: Dictionary = _world.call("stress_stats")
	var after_rx: Dictionary = _debris.call("material_reaction_stats")
	var cracked := int(after_stats.get("heat_glass_cracked", 0)) - int(before_stats.get("heat_glass_cracked", 0))
	var broken := int(after_stats.get("heat_glass_broken", 0)) - int(before_stats.get("heat_glass_broken", 0))
	var batches := int(after_rx.get("glass_batches", 0)) - int(before_rx.get("glass_batches", 0))
	var pieces := int(after_rx.get("glass_pieces", 0)) - int(before_rx.get("glass_pieces", 0))
	var removed := _world.cell_material(best.x, best.y, best.z) == 0
	print("P419_GLASS cell=%d,%d,%d neighbours=%d cracked=%d broken=%d batches=%d pieces=%d crack_pulse=%d break_pulse=%d removed=%s" % [
		best.x, best.y, best.z, maxi(best_score, 0), cracked, broken, batches, pieces, crack_pulse, break_pulse, str(removed),
	])
	_check(cracked >= 1, "fire heat did not crack any glass")
	_check(broken >= 1, "fire heat did not shatter any glass")
	_check(crack_pulse >= 1 and break_pulse > crack_pulse, "glass did not crack on an earlier pulse than it broke (crack=%d break=%d)" % [crack_pulse, break_pulse])
	_check(removed, "the shattered glass cell is still in the world")
	_check(batches >= 1 and pieces >= 1, "shattered glass made no glass shard debris (batches=%d pieces=%d)" % [batches, pieces])


# --- 3. burning loose debris starts a fire where it rests ----------------------

func _scenario_spread() -> void:
	await _reset()
	var spot := _find_road_spot(6, 7)
	if spot.x < 0:
		_check(false, "no open road spot for the spread test")
		return
	var cells: Array[Vector3i] = []
	for dz in 5:
		for dx in 4:
			cells.append(Vector3i(spot.x + 1 + dx, spot.y + 1, spot.z + 1 + dz))
	_debris.call("spawn_chunks", [_group(cells, VoxelMaterials.WOOD)])
	var center := Vector3((spot.x + 3) * CELL, (spot.y + 1.5) * CELL, (spot.z + 3.5) * CELL)
	await _wait(0.05)
	# Light the loose wood only; this does not touch the voxel grid.
	var lit: int = _debris.call("fire_area", center, 2.5, 1.0)
	var t := 0.0
	var spreads := 0
	while t < 3.0:
		await _wait(0.1)
		t += 0.1
		var ls: Dictionary = _debris.call("look_stats")
		spreads = int(ls.get("fire_spreads", 0))
		if spreads >= 1:
			break
	await _wait(0.4)
	var touched := 0
	for dz in 6:
		for dx in 5:
			for dy in 3:
				if bool(_fire.call("was_ignited", spot.x + dx, spot.y + dy, spot.z + dz)):
					touched += 1
	var burning := int(_fire.call("burning_count"))
	print("P419_SPREAD lit=%d spreads=%d touched=%d burning=%d elapsed=%.2f" % [lit, spreads, touched, burning, t])
	_check(lit >= 1, "fire_area did not light the loose wood piece (%d)" % lit)
	_check(spreads >= 1, "the burning loose debris did not start a fire where it rests")
	_check(touched >= 1, "no road cell under the burning debris was ignited")


# --- 4. the Reflections option and its GRAPHICS switch -------------------------

func _scenario_reflect() -> void:
	await _reset()
	var lighting := _main.get_node_or_null("Lighting")
	var world_env := lighting.get_node_or_null("WorldEnvironment") as WorldEnvironment if lighting != null else null
	if world_env == null or world_env.environment == null:
		_check(false, "no environment for the reflections test")
		return
	var env := world_env.environment
	GameSettings.set_reflections(true, self)
	GameSettings.set_preset(2, self)
	var toggle := _main.find_child("ReflectionsToggle", true, false) as CheckButton
	if toggle != null:
		toggle.set_pressed_no_signal(true)
	var on_ok := env.ssr_enabled and env.reflected_light_source == Environment.REFLECTION_SOURCE_SKY
	# Turn reflections off through the GRAPHICS panel switch.
	var off_ok := false
	var saved_ok := false
	var ui_ok := false
	if toggle != null:
		toggle.button_pressed = false
		off_ok = (not GameSettings.reflections) and (not env.ssr_enabled) and env.reflected_light_source == Environment.REFLECTION_SOURCE_DISABLED
		var cfg := ConfigFile.new()
		saved_ok = cfg.load(GameSettings.PATH) == OK and not bool(cfg.get_value("graphics", "reflections", true))
		toggle.button_pressed = true
		ui_ok = GameSettings.reflections and env.ssr_enabled and env.reflected_light_source == Environment.REFLECTION_SOURCE_SKY
	# Direct API path with the switch untouched.
	GameSettings.set_reflections(false, self)
	var api_off := (not env.ssr_enabled) and env.reflected_light_source == Environment.REFLECTION_SOURCE_DISABLED
	GameSettings.set_reflections(true, self)
	var api_on := env.ssr_enabled and env.reflected_light_source == Environment.REFLECTION_SOURCE_SKY
	# Reopen the pause panel: the switch must show the saved value.
	GameSettings.set_reflections(false, self)
	_main.call("_set_paused", true)
	var synced := toggle != null and not toggle.button_pressed
	_main.call("_set_paused", false)
	GameSettings.set_reflections(true, self)
	GameSettings.set_preset(1, self)
	print("P419_REFLECT on=%s off=%s api_off=%s api_on=%s saved_off=%s toggle=%s toggle_back=%s synced=%s default_on=%s" % [
		str(on_ok), str(off_ok), str(api_off), str(api_on), str(saved_ok), str(toggle != null), str(ui_ok), str(synced), str(GameSettings.default_reflections()),
	])
	_check(on_ok, "Reflections on did not turn on SSR and sky reflected light")
	_check(off_ok, "the GRAPHICS Reflections switch did not remove SSR and sky reflected light")
	_check(api_off, "Reflections off did not remove SSR and sky reflected light")
	_check(api_on, "Reflections on did not restore SSR and sky reflected light")
	_check(saved_ok, "Reflections off was not saved to settings.cfg")
	_check(toggle != null, "the GRAPHICS panel has no Reflections switch")
	_check(ui_ok, "the Reflections switch did not turn reflections back on")
	_check(synced, "the Reflections switch did not sync to the saved value when the pause panel opened")
	_check(GameSettings.default_reflections(), "Reflections must default on for desktop")
