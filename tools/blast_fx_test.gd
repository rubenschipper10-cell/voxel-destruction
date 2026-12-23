extends SceneTree

## Headless check for the blast effects:
##   - node, emitter, particle and light counts after a blast for every preset,
##   - surface placement (ground height, wall and air profiles),
##   - RESET MAP returns the transient counts to the idle count,
##   - nothing transient is left 10 s after an ULTRA nuke batch.
## Run: godot --headless --path . --script res://tools/blast_fx_test.gd

const PRESETS := [0, 1, 2, 3]
const PRESET_NAMES := ["LOW", "MEDIUM", "HIGH", "ULTRA"]
const PROFILES := ["rocket", "c4", "tanker", "nuke", "cluster", "bomblet"]
const SPOT := Vector3(34.0, 1.5, 34.0)

var _main: Node
var _failed := false
var _idle := {}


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
	var ok := int(now["nodes"]) == int(_idle.get("nodes", 0)) \
		and int(now["emitters"]) == int(_idle.get("emitters", 0)) \
		and int(now["particles"]) == int(_idle.get("particles", 0)) \
		and int(now["lights"]) == int(_idle.get("lights", 0))
	if not ok:
		push_error("blast_fx_test: %s did not return to idle: now=%s idle=%s" % [label, str(now), str(_idle)])
		_failed = true
	return ok


func _run() -> void:
	await create_timer(0.5).timeout
	_idle = _scan()
	print("BLAST_FX_TEST idle: nodes=%d emitters=%d particles=%d lights=%d" % [
		int(_idle["nodes"]), int(_idle["emitters"]), int(_idle["particles"]), int(_idle["lights"]),
	])
	if int(_idle["nodes"]) != 0:
		push_error("blast_fx_test: idle transient count is not zero: %s" % str(_idle))
		_failed = true

	# Effect counts per preset and per blast profile, with RESET MAP between
	# each run. Nuke is given a little longer so its staged base, stem, cap and
	# fire have been built before the count is read.
	for q in PRESETS:
		BlastFX.quality = int(q)
		for profile in PROFILES:
			BlastFX.last_fill = 0.0
			BlastFX.last_quads = 0
			BlastFX.stats = {"core": 0, "smoke": 0, "ring": 0, "sparks": 0, "dust": 0}
			if profile == "nuke":
				NukeFX.spawn(_main, SPOT, 13.5)
				await create_timer(0.24).timeout
			else:
				BlastFX.spawn(_main, SPOT, profile, Vector3.UP, VoxelMaterials.CONCRETE, false)
				await create_timer(0.14).timeout
			var now := _scan()
			var nodes := int(now["nodes"]) - int(_idle["nodes"])
			var emitters := int(now["emitters"]) - int(_idle["emitters"])
			var particles := int(now["particles"]) - int(_idle["particles"])
			var lights := int(now["lights"]) - int(_idle["lights"])
			var smoke_txt := ""
			if profile == "c4":
				var sc := _main.find_child("SmokeCore", true, false) as GPUParticles3D
				var sb := _main.find_child("SmokeBody", true, false) as GPUParticles3D
				var so := _main.find_child("SmokeOuter", true, false) as GPUParticles3D
				if sc == null or sb == null or so == null:
					push_error("blast_fx_test: %s c4 smoke layers are missing" % PRESET_NAMES[q])
					_failed = true
				else:
					smoke_txt = " smoke_life=%.2f/%.2f/%.2f" % [sc.lifetime, sb.lifetime, so.lifetime]
					if sc.lifetime < 3.98 or so.lifetime > 8.42:
						push_error("blast_fx_test: %s smoke life is outside 4-8 s (%.2f..%.2f)" % [PRESET_NAMES[q], sc.lifetime, so.lifetime])
						_failed = true
			var ball_name := "NukeBall" if profile == "nuke" else ("ClusterBall" if profile == "cluster" else "")
			var has_ball := ball_name != "" and _main.find_child(ball_name, true, false) != null
			if ball_name != "" and not has_ball:
				push_error("blast_fx_test: %s %s has no second fireball" % [PRESET_NAMES[q], profile])
				_failed = true
			if (profile == "rocket" or profile == "bomblet") and (_main.find_child("ClusterBall", true, false) != null or _main.find_child("NukeBall", true, false) != null):
				push_error("blast_fx_test: %s %s must not have a second fireball" % [PRESET_NAMES[q], profile])
				_failed = true
			print("BLAST_FX_TEST preset=%s profile=%s nodes=%d emitters=%d particles=%d lights=%d fill=%.0fm2 quads=%d surface=%s ground_y=%.2f material=%d second_ball=%s%s" % [
				PRESET_NAMES[q], profile, nodes, emitters, particles, lights,
				BlastFX.last_fill, BlastFX.last_quads, BlastFX.last_surface, BlastFX.last_ground_y, BlastFX.last_material,
				"yes" if has_ball else "no", smoke_txt,
			])
			if profile != "nuke" and (BlastFX.last_anchor.distance_to(SPOT) > 0.01):
				push_error("blast_fx_test: %s %s anchor is wrong" % [PRESET_NAMES[q], profile])
				_failed = true
			if nodes <= 0 or emitters < 1 or particles < 1 or lights < 1:
				push_error("blast_fx_test: %s %s made no live effects (nodes=%d emitters=%d particles=%d lights=%d)" % [
					PRESET_NAMES[q], profile, nodes, emitters, particles, lights,
				])
				_failed = true
			if profile != "nuke" and (BlastFX.last_surface != "ground" or absf(BlastFX.last_ground_y - 1.0) > 0.6):
				push_error("blast_fx_test: %s %s ground placement is wrong (surface=%s ground_y=%.2f)" % [
					PRESET_NAMES[q], profile, BlastFX.last_surface, BlastFX.last_ground_y,
				])
				_failed = true
			if profile == "nuke":
				var stem := _main.find_child("NukeFX", true, false)
				if stem == null:
					push_error("blast_fx_test: nuke cloud root is missing")
					_failed = true
			_main.call("reset_map")
			await create_timer(0.30).timeout
			_check_idle("%s %s reset" % [PRESET_NAMES[q], profile])

	# Surface handling: a pierced wall hit puts fire at the inner centre but
	# keeps the shock sheet on the wall face and the dust ring on the road at
	# the wall foot. An air burst must be tagged as air.
	BlastFX.quality = 1
	var anchor := Vector3(34.0, 3.0, 34.0)
	var wall_normal := Vector3(1.0, 0.0, 0.0)
	var pierced_center := anchor - wall_normal * 1.15
	BlastFX.spawn(_main, pierced_center, "c4", wall_normal, VoxelMaterials.BRICK, false, anchor)
	await create_timer(0.14).timeout
	var wall_surface := BlastFX.last_surface
	var wall_ground := BlastFX.last_ground_y
	var wall_mat := BlastFX.last_material
	var sheet := _main.find_child("ShockSheet", true, false) as MeshInstance3D
	var wall_ring := _main.find_child("DustRing", true, false) as MeshInstance3D
	var sheet_x := sheet.global_position.x if sheet != null else -999.0
	var ring_x := wall_ring.global_position.x if wall_ring != null else -999.0
	var ring_y := wall_ring.global_position.y if wall_ring != null else -999.0
	var fire_root := _main.find_child("FireRoot", true, false) as Node3D
	var blast_light := _main.find_child("BlastLight", true, false) as OmniLight3D
	var blast_low := _main.find_child("BlastLightLow", true, false) as OmniLight3D
	var fire_x := fire_root.global_position.x if fire_root != null else -999.0
	var light_x := blast_light.global_position.x if blast_light != null else -999.0
	var low_x := blast_low.global_position.x if blast_low != null else -999.0
	print("BLAST_FX_TEST surface=wall tagged=%s anchor=(%.2f,%.2f,%.2f) ground_y=%.2f material=%d (want brick=%d) sheet_x=%.2f (want %.2f) ring_x=%.2f (want %.2f) ring_y=%.2f fire_x=%.2f (want %.2f) light_x=%.2f low_x=%.2f (want centre %.2f)" % [
		wall_surface, BlastFX.last_anchor.x, BlastFX.last_anchor.y, BlastFX.last_anchor.z,
		wall_ground, wall_mat, VoxelMaterials.BRICK, sheet_x, anchor.x + 0.22, ring_x, anchor.x + 0.55, ring_y,
		fire_x, anchor.x, light_x, low_x, pierced_center.x,
	])
	if wall_surface != "wall" or wall_mat != VoxelMaterials.BRICK or absf(wall_ground - 1.0) > 0.6:
		push_error("blast_fx_test: wall blast placement is wrong")
		_failed = true
	if BlastFX.last_anchor.distance_to(anchor) > 0.01:
		push_error("blast_fx_test: wall blast anchor did not keep the hit face point")
		_failed = true
	if sheet == null or absf(sheet_x - (anchor.x + 0.22)) > 0.06:
		push_error("blast_fx_test: wall shock sheet is not on the hit face (x=%.2f)" % sheet_x)
		_failed = true
	if wall_ring == null or absf(ring_x - (anchor.x + 0.55)) > 0.10 or absf(ring_y - 1.045) > 0.06:
		push_error("blast_fx_test: wall dust ring is not on the road at the wall foot (x=%.2f y=%.2f)" % [ring_x, ring_y])
		_failed = true
	# Piece 6 weak point fix: fire visuals start at the wall face, light stays
	# at the true blast centre behind the face.
	if fire_root == null or fire_root.global_position.distance_to(anchor) > 0.02:
		push_error("blast_fx_test: wall fireball root is not at the hit face (x=%.2f want %.2f)" % [fire_x, anchor.x])
		_failed = true
	if fire_root != null and fire_root.get_child_count() < 2:
		push_error("blast_fx_test: wall fireball has no fire visuals under FireRoot")
		_failed = true
	if blast_light == null or blast_light.global_position.distance_to(pierced_center) > 0.02:
		push_error("blast_fx_test: wall blast light left the centre (x=%.2f want %.2f)" % [light_x, pierced_center.x])
		_failed = true
	if blast_low == null or blast_low.global_position.distance_to(pierced_center) > 0.02:
		push_error("blast_fx_test: wall low blast light left the centre (x=%.2f want %.2f)" % [low_x, pierced_center.x])
		_failed = true
	_main.call("reset_map")
	await create_timer(0.30).timeout
	_check_idle("wall reset")

	BlastFX.spawn(_main, Vector3(30.0, 6.0, 34.0), "grenade", Vector3.UP, -1, true)
	await create_timer(0.14).timeout
	print("BLAST_FX_TEST surface=air tagged=%s ground_y=%.2f material=%d" % [
		BlastFX.last_surface, BlastFX.last_ground_y, BlastFX.last_material,
	])
	if BlastFX.last_surface != "air" or absf(BlastFX.last_ground_y - 1.0) > 0.6 or BlastFX.last_anchor.distance_to(Vector3(30.0, 6.0, 34.0)) > 0.01:
		push_error("blast_fx_test: air blast placement is wrong")
		_failed = true
	_main.call("reset_map")
	await create_timer(0.30).timeout
	_check_idle("air reset")

	# Material palette: concrete pale, brick reddish, wood brown, asphalt dark,
	# metal cool grey. Distinct values prove the material reaches the smoke/dust
	# tint and that dark road dust is lighter than raw asphalt.
	var c_con := BlastFX.material_tint(VoxelMaterials.CONCRETE)
	var c_brick := BlastFX.material_tint(VoxelMaterials.BRICK)
	var c_wood := BlastFX.material_tint(VoxelMaterials.WOOD)
	var c_asph := BlastFX.material_tint(VoxelMaterials.ASPHALT)
	var c_metal := BlastFX.material_tint(VoxelMaterials.METAL)
	print("BLAST_FX_TEST materials: concrete=%s brick=%s wood=%s asphalt=%s metal=%s" % [
		str(c_con), str(c_brick), str(c_wood), str(c_asph), str(c_metal),
	])
	if not (c_con.get_luminance() > c_asph.get_luminance() and c_brick.r > c_brick.g and c_wood.r > c_wood.g and c_wood.g > c_wood.b):
		push_error("blast_fx_test: material dust tints do not match the palette")
		_failed = true

	# Thrown chunks must glow hot, and RESET MAP must clear those glows.
	BlastFX.quality = 1
	var world := _main.get_node("VoxelWorld") as VoxelWorld
	var debris := _main.get_node("Debris")
	var carved := world.destroy_sphere(Vector3(30.0, 1.5, 38.0), 3.0)
	if int(carved["count"]) > 0:
		debris.call("spawn_rubble", carved["positions"], carved["materials"], Vector3(30.0, 1.5, 38.0), 2.5)
	await create_timer(0.20).timeout
	var glows := _main.find_children("HotGlow", "MeshInstance3D", true, false)
	print("BLAST_FX_TEST hot_glow: count=%d" % glows.size())
	if glows.is_empty():
		push_error("blast_fx_test: thrown chunks made no hot glow")
		_failed = true
	_main.call("reset_map")
	await create_timer(0.35).timeout
	var glow_left := _main.find_children("HotGlow", "MeshInstance3D", true, false)
	if not glow_left.is_empty():
		push_error("blast_fx_test: %d hot glows survived RESET MAP" % glow_left.size())
		_failed = true
	_check_idle("hot glow reset")

	# Cleanup: the worst case the presets allow. One ULTRA nuke plus two other
	# blasts at different spots, then wait past the 10 s limit.
	BlastFX.quality = 3
	NukeFX.spawn(_main, SPOT, 13.5)
	await create_timer(0.10).timeout
	BlastFX.spawn(_main, Vector3(30.0, 1.5, 30.0), "c4", Vector3.UP, VoxelMaterials.ASPHALT, false)
	BlastFX.spawn(_main, Vector3(38.0, 1.5, 38.0), "tanker", Vector3.UP, VoxelMaterials.METAL, false)
	await create_timer(0.25).timeout
	var mid := _scan()
	print("BLAST_FX_TEST cleanup_mid: nodes=%d emitters=%d particles=%d lights=%d" % [
		int(mid["nodes"]), int(mid["emitters"]), int(mid["particles"]), int(mid["lights"]),
	])
	if int(mid["nodes"]) <= 0 or int(mid["emitters"]) <= 0:
		push_error("blast_fx_test: cleanup batch spawned no effects")
		_failed = true
	await create_timer(10.20).timeout
	var end := _scan()
	print("BLAST_FX_TEST cleanup_10s: nodes=%d emitters=%d particles=%d lights=%d idle_nodes=%d" % [
		int(end["nodes"]), int(end["emitters"]), int(end["particles"]), int(end["lights"]), int(_idle["nodes"]),
	])
	if int(end["nodes"]) != int(_idle["nodes"]) or int(end["emitters"]) != 0 \
			or int(end["particles"]) != 0 or int(end["lights"]) != 0:
		push_error("blast_fx_test: effects were still alive after 10 s: %s" % str(end))
		_failed = true
	# RESET MAP after the wait must also leave the idle count.
	_main.call("reset_map")
	await create_timer(0.30).timeout
	_check_idle("final reset")

	print("BLAST_FX_TEST %s" % ("FAILED" if _failed else "OK"))
	quit(1 if _failed else 0)
