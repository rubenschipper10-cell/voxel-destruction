extends SceneTree

## Headless check for the piece 6 effects (everything that is not a blast):
##   - hammer impact, break, debris impact, landing cloud, prop and fire counts
##     for every preset (LOW, MEDIUM, HIGH, ULTRA),
##   - material shapes (metal sparks, wood splinters, glass glitter, dust, ring),
##   - prop reaction rate limit and real debris landings,
##   - ambient motes stay persistent and scale with the preset,
##   - RESET MAP returns transient effects to zero,
##   - nothing transient is left 10 s after an ULTRA batch (with one burning
##     wood cell included).
## Run: godot --headless --path . --script res://tools/vfx_test.gd

const PRESETS := [0, 1, 2, 3]
const PRESET_NAMES := ["LOW", "MEDIUM", "HIGH", "ULTRA"]
const AMOUNTS := [10, 18, 26, 34]
const SPOTS := [
	Vector3(31.0, 1.25, 34.0),
	Vector3(32.5, 1.25, 34.0),
	Vector3(34.0, 1.25, 34.0),
	Vector3(35.5, 1.25, 34.0),
	Vector3(37.0, 1.25, 34.0),
	Vector3(32.0, 1.25, 37.0),
	Vector3(34.0, 1.25, 37.0),
	Vector3(36.0, 1.25, 37.0),
]
const BARRELS := [
	Vector3(40.0, 0.55, 12.0), Vector3(40.9, 0.55, 12.8),
	Vector3(42.0, 0.55, 12.2), Vector3(54.0, 0.55, 13.2),
]

var _main: Node
var _world: VoxelWorld
var _debris: Node
var _fire: Node
var _props: Node
var _failed := false
var _wood_cell := Vector3i(-1, -1, -1)


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	current_scene = _main
	_run.call_deferred()


func _scan() -> Dictionary:
	var out := {"nodes": 0, "emitters": 0, "particles": 0, "lights": 0, "meshes": 0}
	_scan_children(_main, false, out)
	return out


func _scan_children(node: Node, parent_transient: bool, out: Dictionary) -> void:
	for child in node.get_children():
		var in_fx: bool = parent_transient or child.is_in_group("transient_fx")
		if in_fx:
			out["nodes"] = int(out["nodes"]) + 1
			if child is GPUParticles3D:
				out["emitters"] = int(out["emitters"]) + 1
				out["particles"] = int(out["particles"]) + int((child as GPUParticles3D).amount)
			elif child is OmniLight3D:
				out["lights"] = int(out["lights"]) + 1
			elif child is MeshInstance3D:
				out["meshes"] = int(out["meshes"]) + 1
		_scan_children(child, in_fx, out)


func _check_idle(label: String) -> bool:
	var now := _scan()
	var ok := int(now["nodes"]) == 0 and int(now["emitters"]) == 0 \
		and int(now["particles"]) == 0 and int(now["lights"]) == 0 and int(now["meshes"]) == 0
	if not ok:
		push_error("vfx_test: %s did not return to idle: %s" % [label, str(now)])
		_failed = true
	return ok


func _reset() -> void:
	_main.call("reset_map")
	await create_timer(0.22).timeout


func _count_named(name: String, type_name := "GPUParticles3D") -> int:
	# Godot renames duplicate child nodes (PropReactFX2, DebrisHitFX3, ...),
	# so match the base name with a trailing wildcard.
	return _main.find_children(name + "*", type_name, true, false).size()


func _count_fx(kind: String) -> int:
	# Sibling nodes with the same name are auto-renamed (@Node3D@2), so count
	# by the fx_kind metadata every effect root carries instead of by name.
	var c := 0
	for node in get_nodes_in_group("transient_fx"):
		if node.has_meta("fx_kind") and String(node.get_meta("fx_kind")) == kind:
			c += 1
	return c


func _find_prop(kind: String) -> PropBody:
	for node in get_nodes_in_group("prop"):
		var prop := node as PropBody
		if prop != null and is_instance_valid(prop) and not prop.dead and prop.kind == kind:
			return prop
	return null


## Pick a wooden voxel cell far enough from the fuel barrels that a small test
## fire cannot chain into a barrel blast during the cleanup window.
func _find_wood_cell() -> Vector3i:
	var best := Vector3i(-1, -1, -1)
	var best_score := -1.0
	for gx in range(60, 101):
		for gz in range(8, 41):
			for gy in range(2, 23):
				if _world.cell_material(gx, gy, gz) != VoxelMaterials.WOOD:
					continue
				var p := Vector3((float(gx) + 0.5) * 0.5, (float(gy) + 0.5) * 0.5, (float(gz) + 0.5) * 0.5)
				var nearest := 999.0
				for b in BARRELS:
					nearest = minf(nearest, p.distance_to(Vector3(b)))
				if nearest > best_score:
					best_score = nearest
					best = Vector3i(gx, gy, gz)
	return best


func _run() -> void:
	await create_timer(0.5).timeout
	_world = _main.get_node("VoxelWorld") as VoxelWorld
	_debris = _main.get_node("Debris")
	_fire = _main.get_node("Fire")
	_props = _main.get_node("Props")
	_wood_cell = _find_wood_cell()
	if _wood_cell.x < 0:
		push_error("vfx_test: no wooden voxel cell found near the house")
		_failed = true
	else:
		var wp := Vector3((float(_wood_cell.x) + 0.5) * 0.5, (float(_wood_cell.y) + 0.5) * 0.5, (float(_wood_cell.z) + 0.5) * 0.5)
		print("VFX_TEST wood_cell=(%d,%d,%d) at=(%.2f,%.2f,%.2f)" % [_wood_cell.x, _wood_cell.y, _wood_cell.z, wp.x, wp.y, wp.z])

	_check_idle("initial idle")
	var series := {
		"ambient": [0, 0, 0, 0], "impact": [0, 0, 0, 0], "break": [0, 0, 0, 0],
		"debris": [0, 0, 0, 0], "landing": [0, 0, 0, 0], "prop": [0, 0, 0, 0], "fire": [0, 0, 0, 0],
	}
	for q in PRESETS:
		var preset: int = int(PRESETS[q])
		BlastFX.quality = preset
		await _reset()
		await create_timer(0.06).timeout
		var ambient := _main.find_child("AmbientFX", true, false) as Node3D
		var motes: GPUParticles3D = null
		if ambient != null:
			motes = ambient.find_child("DustMotes", true, false) as GPUParticles3D
		var want_amount: int = int(AMOUNTS[preset])
		var ambient_ok := ambient != null and motes != null and motes.amount == want_amount \
			and not ambient.is_in_group("transient_fx") and ambient.get_parent() == _main
		series["ambient"][preset] = motes.amount if motes != null else 0
		print("VFX_TEST preset=%s ambient_motes=%d want=%d persistent=%s" % [
			PRESET_NAMES[preset], motes.amount if motes != null else -1, want_amount, str(ambient_ok),
		])
		if not ambient_ok:
			push_error("vfx_test: %s ambient motes are missing, transient or wrong amount" % PRESET_NAMES[preset])
			_failed = true
		if _count_named("DustMotes") != 1:
			push_error("vfx_test: %s expected exactly one persistent dust mote emitter" % PRESET_NAMES[preset])
			_failed = true

		# 1. Hammer impact on metal.
		var fwd := Vector3(0.0, -0.35, -0.94).normalized()
		FXUtil.impact(_main, SPOTS[0], Vector3.UP, fwd, VoxelMaterials.METAL, 1.0)
		await create_timer(0.10).timeout
		var im := _scan()
		series["impact"][preset] = int(im["particles"])
		print("VFX_TEST preset=%s impact_metal nodes=%d emitters=%d particles=%d meshes=%d lights=%d" % [
			PRESET_NAMES[preset], int(im["nodes"]), int(im["emitters"]), int(im["particles"]), int(im["meshes"]), int(im["lights"]),
		])
		if _count_named("Sparks") < 1 or _count_named("ImpactRing", "MeshInstance3D") < 1 or _count_named("ImpactDust") < 1:
			push_error("vfx_test: %s metal hammer impact is missing sparks, ring or dust" % PRESET_NAMES[preset])
			_failed = true
		if int(im["emitters"]) < 2 or int(im["meshes"]) < 1:
			push_error("vfx_test: %s metal hammer impact built too little" % PRESET_NAMES[preset])
			_failed = true
		await _reset()
		_check_idle("%s impact reset" % PRESET_NAMES[preset])

		# 4. Break burst on brick.
		FXUtil.break_burst(_main, SPOTS[1], Vector3.UP, VoxelMaterials.BRICK, 10, 1.2)
		await create_timer(0.10).timeout
		var bk := _scan()
		series["break"][preset] = int(bk["particles"])
		print("VFX_TEST preset=%s break_brick nodes=%d emitters=%d particles=%d meshes=%d lights=%d" % [
			PRESET_NAMES[preset], int(bk["nodes"]), int(bk["emitters"]), int(bk["particles"]), int(bk["meshes"]), int(bk["lights"]),
		])
		if _count_named("BreakFlash", "MeshInstance3D") < 1 or _count_named("Grit") < 1 or _count_named("BreakDust") < 1:
			push_error("vfx_test: %s break burst is missing flash, grit or dust" % PRESET_NAMES[preset])
			_failed = true
		await _reset()
		_check_idle("%s break reset" % PRESET_NAMES[preset])

		# 2. Fast debris impact on concrete.
		FXUtil.debris_hit(_main, SPOTS[2], VoxelMaterials.CONCRETE, 9.0, 30.0)
		await create_timer(0.10).timeout
		var dh := _scan()
		series["debris"][preset] = int(dh["particles"])
		print("VFX_TEST preset=%s debris_hit nodes=%d emitters=%d particles=%d meshes=%d lights=%d" % [
			PRESET_NAMES[preset], int(dh["nodes"]), int(dh["emitters"]), int(dh["particles"]), int(dh["meshes"]), int(dh["lights"]),
		])
		if _count_named("DebrisHitFX", "Node3D") < 1 or _count_named("HitDust") < 1 or _count_named("Grit") < 1:
			push_error("vfx_test: %s debris impact is missing puff or grit" % PRESET_NAMES[preset])
			_failed = true
		await _reset()

		# 3. Big slab landing.
		FXUtil.landing_fx(_main, SPOTS[3], 9.0, 55.0, Vector3(1.6, 0.5, 1.4), VoxelMaterials.CONCRETE, true)
		await create_timer(0.12).timeout
		var ld := _scan()
		series["landing"][preset] = int(ld["particles"])
		print("VFX_TEST preset=%s landing_big nodes=%d emitters=%d particles=%d meshes=%d lights=%d" % [
			PRESET_NAMES[preset], int(ld["nodes"]), int(ld["emitters"]), int(ld["particles"]), int(ld["meshes"]), int(ld["lights"]),
		])
		if _count_named("LandingCloud", "GPUParticles3D") < 1 or _count_named("LandingRing", "MeshInstance3D") < 1 \
				or _count_named("LandingPuff", "GPUParticles3D") < 1:
			push_error("vfx_test: %s big slab landing is missing its low cloud, ring or puff" % PRESET_NAMES[preset])
			_failed = true
		await _reset()

		# 6. Prop destroyed reaction (car).
		FXUtil.prop_react(_main, SPOTS[4], "car", 1.2, Vector3.UP, "break")
		await create_timer(0.10).timeout
		var pr := _scan()
		series["prop"][preset] = int(pr["particles"])
		print("VFX_TEST preset=%s prop_car_break nodes=%d emitters=%d particles=%d meshes=%d lights=%d" % [
			PRESET_NAMES[preset], int(pr["nodes"]), int(pr["emitters"]), int(pr["particles"]), int(pr["meshes"]), int(pr["lights"]),
		])
		if _count_named("PropDust") < 1 or _count_named("Glitter") < 1 or _count_named("Sparks") < 1:
			push_error("vfx_test: %s car break reaction is missing metal, glass or dust" % PRESET_NAMES[preset])
			_failed = true
		await _reset()

		# 5 + 7. Burning cell: plume, edge licks, rising embers and heat haze.
		var lit := false
		if _wood_cell.x >= 0:
			lit = bool(_fire.call("ignite_cell", _wood_cell.x, _wood_cell.y, _wood_cell.z))
		if not lit:
			push_error("vfx_test: %s could not ignite the test wood cell" % PRESET_NAMES[preset])
			_failed = true
		else:
			await create_timer(0.68).timeout
			var ff := _scan()
			series["fire"][preset] = int(ff["particles"])
			var burning := int(_fire.call("burning_count"))
			var light := _fire.get("_area_light") as OmniLight3D
			var light_on := light != null and light.visible and light.light_energy > 0.1
			var plumes := _count_fx("SmokePlume")
			var licks := _count_fx("FlameLick")
			var embers := _count_fx("Embers")
			var shimmers := _count_fx("HeatShimmer")
			print("VFX_TEST preset=%s fire burning=%d light=%s nodes=%d emitters=%d particles=%d meshes=%d lights=%d plume=%d lick=%d embers=%d shimmer=%d" % [
				PRESET_NAMES[preset], burning, str(light_on), int(ff["nodes"]), int(ff["emitters"]),
				int(ff["particles"]), int(ff["meshes"]), int(ff["lights"]), plumes, licks, embers, shimmers,
			])
			if burning < 1 or not light_on:
				push_error("vfx_test: %s fire test cell is not burning with its light on" % PRESET_NAMES[preset])
				_failed = true
			if plumes < 1 or licks < 1 or embers < 1 or shimmers < 1:
				push_error("vfx_test: %s fire dressing is missing (plume=%d lick=%d embers=%d shimmer=%d)" % [
					PRESET_NAMES[preset], plumes, licks, embers, shimmers,
				])
				_failed = true
		await _reset()
		_check_idle("%s fire reset" % PRESET_NAMES[preset])
		var light_after := _fire.get("_area_light") as OmniLight3D
		if int(_fire.call("burning_count")) != 0 or (light_after != null and light_after.visible):
			push_error("vfx_test: %s fire or light survived RESET MAP" % PRESET_NAMES[preset])
			_failed = true
		var ambient_after := _main.find_child("AmbientFX", true, false) as Node3D
		if ambient_after == null or _count_named("DustMotes") != 1:
			push_error("vfx_test: %s RESET MAP removed or duplicated the ambient motes" % PRESET_NAMES[preset])
			_failed = true

		# Material shapes and prop rate limit once, at MEDIUM.
		if preset == 1:
			await _shape_checks()

	_check_scaling(series)
	await _cleanup_check()
	print("VFX_TEST %s" % ("FAIL" if _failed else "OK"))
	quit(1 if _failed else 0)


func _check_scaling(series: Dictionary) -> void:
	var ok := true
	var parts: Array[String] = []
	for key in series.keys():
		var arr: Array = series[key]
		var good := int(arr[3]) > int(arr[0])
		for i in range(1, 4):
			if int(arr[i]) < int(arr[i - 1]):
				good = false
		if not good:
			ok = false
		parts.append("%s=%s" % [key, str(arr)])
	print("VFX_TEST scaling=%s %s" % ["ok" if ok else "bad", " ".join(parts)])
	if not ok:
		push_error("vfx_test: effect counts do not scale with the preset: %s" % str(series))
		_failed = true


func _shape_checks() -> void:
	var fwd := Vector3(0.0, -0.35, -0.94).normalized()
	var mats := [VoxelMaterials.CONCRETE, VoxelMaterials.BRICK, VoxelMaterials.WOOD, VoxelMaterials.GLASS, VoxelMaterials.METAL]
	for i in mats.size():
		FXUtil.impact(_main, SPOTS[i], Vector3.UP, fwd, int(mats[i]), 1.0)
	FXUtil.break_burst(_main, SPOTS[5], Vector3.UP, VoxelMaterials.WOOD, 10, 1.1)
	FXUtil.break_burst(_main, SPOTS[6], Vector3.UP, VoxelMaterials.GLASS, 10, 1.1)
	FXUtil.debris_hit(_main, SPOTS[7], VoxelMaterials.WOOD, 8.0, 20.0)
	FXUtil.debris_hit(_main, SPOTS[7] + Vector3(0.4, 0.0, 0.0), VoxelMaterials.GLASS, 8.0, 20.0)
	FXUtil.landing_fx(_main, Vector3(39.0, 1.25, 34.0), 6.0, 24.0, Vector3(1.2, 0.5, 1.2), VoxelMaterials.BRICK, false)
	FXUtil.prop_react(_main, Vector3(39.5, 1.25, 36.0), "barrel", 1.0, Vector3.UP, "hit")
	FXUtil.prop_react(_main, Vector3(40.0, 1.25, 36.0), "fence", 1.0, Vector3.UP, "hit")
	var dummy := Node3D.new()
	_main.add_child(dummy)
	dummy.global_position = Vector3(31.0, 2.0, 38.0)
	FXUtil.trail(dummy, VoxelMaterials.color_of(VoxelMaterials.CONCRETE))
	# Camera-side chips: wall faces +Z, the camera looks toward -Z, so the wood
	# splinters must come out toward +Z (back toward the camera).
	FXUtil.impact(_main, Vector3(31.0, 2.0, 38.0), Vector3(0.0, 0.0, 1.0), Vector3(0.0, 0.0, -1.0), VoxelMaterials.WOOD, 1.0)
	FXUtil.debris_hit(_main, Vector3(31.2, 2.0, 38.2), VoxelMaterials.BRICK, 8.0, 20.0, Vector3(0.0, 0.0, 1.0))
	await create_timer(0.12).timeout
	var chip_dot := -1.0
	for node in _main.find_children("Splinters", "GPUParticles3D", true, false):
		var sp := node as GPUParticles3D
		var sp_pm := sp.process_material as ParticleProcessMaterial
		if sp_pm != null:
			chip_dot = maxf(chip_dot, sp_pm.direction.dot(Vector3(0.0, 0.0, 1.0)))
	var wall_hit_ok := false
	for node in get_nodes_in_group("transient_fx"):
		if not node.has_meta("fx_kind") or String(node.get_meta("fx_kind")) != "DebrisHitFX" or not (node is Node3D):
			continue
		var wh := node as Node3D
		if wh.global_position.distance_to(Vector3(31.2, 2.0, 38.2)) >= 0.08:
			continue
		var wd := wh.find_child("HitDust", true, false) as GPUParticles3D
		if wd != null:
			var wpm := wd.process_material as ParticleProcessMaterial
			wall_hit_ok = wpm != null and wpm.direction.dot(Vector3(0.0, 0.0, 1.0)) > 0.25
	print("VFX_TEST camera_chip dot=%.2f wall_debris_hit=%s" % [chip_dot, str(wall_hit_ok)])
	if chip_dot < 0.90:
		push_error("vfx_test: hammer chips did not point toward the camera side (dot=%.2f)" % chip_dot)
		_failed = true
	if not wall_hit_ok:
		push_error("vfx_test: debris wall hit is not placed on the wall with outward dust")
		_failed = true
	var rings := _count_named("ImpactRing", "MeshInstance3D")
	var dusts := _count_named("ImpactDust")
	var grits := _count_named("Grit")
	var sparks := _count_named("Sparks")
	var splinters := _count_named("Splinters")
	var glitter := _count_named("Glitter")
	var flashes := _count_named("BreakFlash", "MeshInstance3D")
	var prop_dust := _count_named("PropDust")
	var landing_puffs := _count_named("LandingPuff")
	var landing_clouds := _count_named("LandingCloud")
	var trails := _count_named("DebrisTrail")
	print("VFX_TEST shapes ring=%d dust=%d grit=%d sparks=%d splinters=%d glitter=%d flash=%d prop_dust=%d landing_puff=%d landing_cloud=%d trail=%d" % [
		rings, dusts, grits, sparks, splinters, glitter, flashes, prop_dust, landing_puffs, landing_clouds, trails,
	])
	if rings < 5 or dusts < 5 or grits < 3 or sparks < 2 or splinters < 4 or glitter < 3 or flashes < 2 or prop_dust < 2:
		push_error("vfx_test: material shapes are incomplete")
		_failed = true
	if landing_puffs < 1 or landing_clouds != 0:
		push_error("vfx_test: small landing should puff without a low cloud (puff=%d cloud=%d)" % [landing_puffs, landing_clouds])
		_failed = true
	if trails != 1:
		push_error("vfx_test: debris trail was not attached (trails=%d)" % trails)
		_failed = true
	await _reset()
	# The dummy is not transient and was not freed by RESET MAP.
	if is_instance_valid(dummy):
		dummy.queue_free()
	await create_timer(0.05).timeout

	# Prop reaction rate limit on a real barrel.
	var barrel := _find_prop("barrel")
	if barrel == null:
		push_error("vfx_test: no barrel prop for the reaction rate test")
		_failed = true
	else:
		barrel.react("hit", 0.8, Vector3.UP)
		await create_timer(0.05).timeout
		var first := _scan()
		barrel.react("hit", 0.8, Vector3.UP)
		barrel.react("push", 0.35, Vector3.UP)
		await create_timer(0.05).timeout
		var second := _scan()
		var limited := int(second["nodes"]) == int(first["nodes"]) and int(first["nodes"]) > 0
		print("VFX_TEST prop_rate_limit first_nodes=%d second_nodes=%d limited=%s" % [
			int(first["nodes"]), int(second["nodes"]), str(limited),
		])
		if not limited:
			push_error("vfx_test: prop reaction rate limit did not hold")
			_failed = true
	await _reset()
	_check_idle("shape reset")

	# Real prop reactions through the props: hit, push after cooldown, and the
	# wooden burn-out manager path (the prop is already marked dead there).
	var fence := _find_prop("fence")
	var hit_react := 0
	var push_react := 0
	var burn_react := 0
	if fence == null:
		push_error("vfx_test: no fence prop for the real reaction checks")
		_failed = true
	else:
		var base_react := _count_fx("PropReactFX")
		fence.take_hit(fence.global_position + Vector3(0.0, 0.0, 1.5), 0.5)
		await create_timer(0.06).timeout
		hit_react = _count_fx("PropReactFX") - base_react
		await create_timer(0.30).timeout
		var pre_push := _count_fx("PropReactFX")
		_props.call("prop_moved", fence)
		await create_timer(0.06).timeout
		var post_push := _count_fx("PropReactFX")
		push_react = post_push - pre_push
		var pre_burn := post_push
		_props.call("burn_out_prop", fence)
		await create_timer(0.06).timeout
		var post_burn := _count_fx("PropReactFX")
		burn_react = post_burn - pre_burn
		print("VFX_TEST real_props hit=%d push=%d burn_out=%d" % [hit_react, push_react, burn_react])
	if hit_react < 1 or push_react < 1 or burn_react < 1:
		push_error("vfx_test: real prop reactions are missing (hit=%d push=%d burn_out=%d)" % [hit_react, push_react, burn_react])
		_failed = true
	await _reset()
	_check_idle("real prop reset")

	# Real slab landing through DebrisManager: a 9-cell slab is dropped onto the
	# open road and must build its landing/hit effect, confirming the game hook.
	var cells: Array[Vector3i] = []
	for x in 3:
		for z in 3:
			cells.append(Vector3i(60 + x, 3, 76 + z))
	var slab := {
		"cells": cells, "center": Vector3(30.0, 5.5, 38.0), "size": Vector3(1.5, 0.5, 1.5),
		"material": VoxelMaterials.CONCRETE, "count": cells.size(),
	}
	_debris.call("spawn_chunks", [slab])
	var saw_hit := false
	var saw_break := false
	for step in 50:
		await create_timer(0.05).timeout
		if _count_fx("LandingFX") > 0 or _count_fx("DebrisHitFX") > 0:
			saw_hit = true
		if _count_fx("BreakFX") > 0:
			saw_break = true
		if saw_hit and step >= 10:
			break
	print("VFX_TEST real_debris cells=%d hit_fx=%s break_fx=%s" % [cells.size(), str(saw_hit), str(saw_break)])
	if not saw_hit:
		push_error("vfx_test: real slab landing did not build a hit/landing effect")
		_failed = true
	await _reset()
	_check_idle("real debris reset")


func _cleanup_check() -> void:
	BlastFX.quality = 3
	await _reset()
	var fwd := Vector3(0.0, -0.35, -0.94).normalized()
	var mats := [VoxelMaterials.CONCRETE, VoxelMaterials.BRICK, VoxelMaterials.WOOD, VoxelMaterials.GLASS, VoxelMaterials.METAL]
	for i in mats.size():
		FXUtil.impact(_main, SPOTS[i], Vector3.UP, fwd, int(mats[i]), 1.0)
	FXUtil.debris_hit(_main, Vector3(39.0, 1.25, 34.0), VoxelMaterials.WOOD, 10.0, 30.0)
	FXUtil.debris_hit(_main, Vector3(39.4, 1.25, 34.0), VoxelMaterials.METAL, 10.0, 30.0)
	FXUtil.landing_fx(_main, Vector3(40.0, 1.25, 34.0), 10.0, 60.0, Vector3(1.8, 0.5, 1.5), VoxelMaterials.CONCRETE, true)
	FXUtil.break_burst(_main, Vector3(41.0, 1.25, 34.0), Vector3.UP, VoxelMaterials.GLASS, 14, 1.3)
	FXUtil.break_burst(_main, Vector3(41.5, 1.25, 34.0), Vector3.UP, VoxelMaterials.WOOD, 14, 1.3)
	FXUtil.prop_react(_main, Vector3(42.0, 1.25, 34.0), "car", 1.3, Vector3.UP, "break")
	FXUtil.prop_react(_main, Vector3(42.5, 1.25, 34.0), "barrel", 1.3, Vector3.UP, "break")
	FXUtil.prop_react(_main, Vector3(43.0, 1.25, 34.0), "fence", 1.3, Vector3.UP, "break")
	var dummy := Node3D.new()
	_main.add_child(dummy)
	dummy.global_position = Vector3(34.0, 2.0, 39.0)
	FXUtil.trail(dummy, VoxelMaterials.color_of(VoxelMaterials.CONCRETE))
	var burning := 0
	if _wood_cell.x >= 0 and bool(_fire.call("ignite_cell", _wood_cell.x, _wood_cell.y, _wood_cell.z)):
		burning = 1
	await create_timer(0.25).timeout
	var mid := _scan()
	print("VFX_TEST cleanup_mid nodes=%d emitters=%d particles=%d meshes=%d lights=%d burning=%d" % [
		int(mid["nodes"]), int(mid["emitters"]), int(mid["particles"]), int(mid["meshes"]), int(mid["lights"]), int(_fire.call("burning_count")),
	])
	if int(mid["nodes"]) <= 0:
		push_error("vfx_test: cleanup batch built no effects")
		_failed = true
	# Piece 33: spreading fire keeps burning and lighting new cells well past
	# 10 s, so put the test fire out now and let its transient effects drain.
	_fire.call("reset")
	await create_timer(10.2).timeout
	var fin := _scan()
	var ambient := _main.find_child("AmbientFX", true, false) as Node3D
	var motes: GPUParticles3D = ambient.find_child("DustMotes", true, false) as GPUParticles3D if ambient != null else null
	print("VFX_TEST cleanup_10s nodes=%d emitters=%d particles=%d meshes=%d lights=%d burning=%d ambient_motes=%d want=34" % [
		int(fin["nodes"]), int(fin["emitters"]), int(fin["particles"]), int(fin["meshes"]), int(fin["lights"]),
		int(_fire.call("burning_count")), motes.amount if motes != null else -1,
	])
	if int(fin["nodes"]) != 0 or int(fin["emitters"]) != 0 or int(fin["particles"]) != 0 or int(fin["lights"]) != 0 or int(fin["meshes"]) != 0:
		push_error("vfx_test: transient effects remain 10 s after the ULTRA batch: %s" % str(fin))
		_failed = true
	if int(_fire.call("burning_count")) != 0:
		push_error("vfx_test: test fire is still burning after 10 s")
		_failed = true
	if motes == null or motes.amount != 34 or _count_named("DustMotes") != 1:
		push_error("vfx_test: ambient motes did not survive the cleanup window")
		_failed = true
	if is_instance_valid(dummy):
		dummy.queue_free()
	await _reset()
	_check_idle("cleanup reset")
	if burning == 0:
		push_error("vfx_test: cleanup fire could not be started")
		_failed = true
