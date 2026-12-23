extends SceneTree

## Headless check for piece 8: damage on props and loose rubble.
##   - a blast scorches car, barrel, fence and lamp meshes on the real prop
##     shader, on the side facing the blast; metal props take a dent with a
##     raw metal patch; car windows and the lamp pane break and lose light,
##   - wood fence planks and crates burn brown, then black, on the real mesh,
##   - loose rubble near a real BlastFX blast gets soot in its MultiMesh
##     custom data, wood rubble in a real FireSystem.ignite fire turns brown
##     then black, and a settled piece stamps its rest time, ages with the
##     rubble clock and keeps scorch/char/rest time when merged into the heap,
##   - RESET MAP clears every prop uniform, glass, light, debris look state,
##     heap and rubble clock.
## Run: godot --headless --path . --script res://tools/damage_props_test.gd

var _main: Node3D
var _world: VoxelWorld
var _props: Node
var _debris: Node
var _fire: Node
var _failed := false


func _initialize() -> void:
	var packed: PackedScene = load("res://scenes/main.tscn")
	if packed == null:
		push_error("damage_props_test: could not load main.tscn")
		_failed = true
		quit(1)
		return
	_main = packed.instantiate() as Node3D
	root.add_child(_main)
	current_scene = _main
	_run.call_deferred()


func _finish() -> void:
	if _failed:
		print("DAMAGE_PROPS_TEST: FAIL")
		quit(1)
	else:
		print("DAMAGE_PROPS_TEST: OK")
		quit(0)


func _check(cond: bool, msg: String) -> void:
	if not cond:
		push_error("damage_props_test: " + msg)
		print("FAIL: " + msg)
		_failed = true


func _wait(sec: float) -> void:
	await create_timer(sec).timeout


func _reset() -> void:
	_main.call("reset_map")
	await create_timer(0.30).timeout


func _find_prop(kind: String, near := Vector3.INF, max_dist := 1.0e9) -> PropBody:
	var best: PropBody = null
	var best_d := 1.0e20
	for node in get_nodes_in_group("prop"):
		var prop := node as PropBody
		if prop == null or not is_instance_valid(prop) or prop.kind != kind:
			continue
		var d := prop.global_position.distance_to(near) if near.is_finite() else 0.0
		if d <= max_dist and d < best_d:
			best = prop
			best_d = d
	return best


func _mat_param(prop: PropBody, param: String) -> float:
	var mats: Array = prop.get("_materials")
	if mats.is_empty():
		return -1.0
	return float((mats[0] as ShaderMaterial).get_shader_parameter(param))


func _glass_param(prop: PropBody, param: String) -> float:
	var mat = prop.get("_glass_material") as ShaderMaterial
	if mat == null:
		return -1.0
	return float(mat.get_shader_parameter(param))


func _active_body_with(mat: int) -> RigidBody3D:
	var active: Array = _debris.get("_active")
	for item in active:
		var body := item as RigidBody3D
		if body == null or not is_instance_valid(body) or not bool(body.get_meta("active", false)):
			continue
		if int(body.get_meta("material", 0)) == mat:
			return body
	return null


## Headless has no multimesh buffer readback, so the test reads the debris
## layer's CPU mirror of the state written to the body / heap custom data.
func _body_look(body: RigidBody3D) -> Color:
	return _debris.call("body_look_data", body) as Color


func _heap_look(idx := 0) -> Color:
	return _debris.call("heap_look_data", idx) as Color


func _run() -> void:
	await _wait(0.5)
	_world = _main.get_node("VoxelWorld") as VoxelWorld
	_props = get_first_node_in_group("props")
	_debris = get_first_node_in_group("debris_manager")
	_fire = get_first_node_in_group("fire_system")
	BlastFX.quality = 2

	await _check_props_blast()
	await _check_wood_burn()
	await _check_debris_scorch()
	await _check_debris_fire_and_heap()
	await _check_heap_wood_fire()
	await _check_cleanup()
	_finish()


# --- 1. props: scorch, dent, glass, light -----------------------------------

func _check_props_blast() -> void:
	await _reset()
	var car := _find_prop("car", Vector3(30.0, 1.0, 6.2), 1.5)
	_check(car != null, "no car near the test point")
	if car == null:
		return
	var car_pos := car.global_position
	var blast := car_pos + Vector3(2.2, 0.15, 0.0)
	_props.call("damage", blast, 3.0, 0.62)
	await _wait(0.08)
	var st: Dictionary = car.damage_state()
	print("PROP car scorch=%.2f dent=%.2f glass=%.2f panes=%d burn=%s" % [
		float(st["scorch"]), float(st["dent"]), float(st["glass_broken"]),
		int(st["glass_panes"]), str(st["burning"]),
	])
	_check(float(st["scorch"]) > 0.30, "blast did not scorch the car mesh (%.2f)" % float(st["scorch"]))
	_check(absf(_mat_param(car, "scorch") - float(st["scorch"])) < 0.01, "car shader scorch uniform does not match state")
	_check(float(st["dent"]) > 0.30, "blast did not dent the car (%.2f)" % float(st["dent"]))
	_check(absf(_mat_param(car, "dent") - float(st["dent"])) < 0.01, "car shader dent uniform does not match state")
	_check(((st["dent_center"] as Vector3) - (car.global_transform.affine_inverse() * blast)).length() < 0.6,
		"car dent centre is not at the hit point on the mesh")
	var to_blast := (blast - car_pos).normalized()
	_check((st["scorch_dir"] as Vector3).dot(to_blast) > 0.5, "car scorch is not on the side facing the blast")
	var mesh := car.get("_mesh") as MeshInstance3D
	_check(mesh.scale.x < 0.99, "dented car body did not squeeze")
	_check(int(st["glass_panes"]) == 4, "car does not have four real glass panes")
	_check(float(st["glass_broken"]) > 0.30, "car windows did not crack on the blast")
	_check(absf(_glass_param(car, "broken") - float(st["glass_broken"])) < 0.01, "car glass shader uniform does not match state")
	# A direct hard hit fully breaks glass and lights the car.
	car.take_hit(car.global_position + Vector3(-1.2, 0.0, 0.0), 0.95)
	await _wait(0.05)
	st = car.damage_state()
	_check(float(st["glass_broken"]) >= 0.99, "hard car hit did not fully break the windows (%.2f)" % float(st["glass_broken"]))
	_check(_glass_param(car, "broken") >= 0.99, "glass shader does not show a full break")
	_check(bool(st["burning"]), "hard car hit did not light the car")

	var lamp := _find_prop("lamp", Vector3(16.0, 2.6, 22.0), 1.5)
	_check(lamp != null, "no lamp near the test point")
	if lamp != null:
		var light := lamp.get("_light") as OmniLight3D
		var e0 := light.light_energy if light != null else 0.0
		lamp.take_hit(lamp.global_position + Vector3(1.2, 0.1, 0.0), 0.85)
		await _wait(0.08)
		var ls: Dictionary = lamp.damage_state()
		print("PROP lamp dent=%.2f glass=%.2f panes=%d light=%.2f->%.2f" % [
			float(ls["dent"]), float(ls["glass_broken"]), int(ls["glass_panes"]),
			e0, light.light_energy if light != null else -1.0,
		])
		_check(float(ls["dent"]) > 0.35, "lamp post took no dent (%.2f)" % float(ls["dent"]))
		_check(_mat_param(lamp, "dent") > 0.35, "lamp shader dent uniform is zero")
		_check(float(ls["glass_broken"]) >= 0.99, "lamp pane did not break")
		_check(int(ls["glass_panes"]) == 1, "lamp has no real light pane")
		_check(absf(_glass_param(lamp, "broken") - 1.0) < 0.01, "lamp glass shader is not broken")
		_check(light != null and light.light_energy < e0 * 0.5, "broken lamp pane did not dim the lamp light")

	var barrel := _find_prop("barrel", Vector3(40.0, 0.55, 12.0), 1.5)
	_check(barrel != null, "no barrel near the test point")
	if barrel != null:
		barrel.take_hit(barrel.global_position + Vector3(0.8, 0.15, 0.0), 0.8)
		await _wait(0.05)
		var bs: Dictionary = barrel.damage_state()
		print("PROP barrel dent=%.2f burning=%s" % [float(bs["dent"]), str(bs["burning"])])
		_check(float(bs["dent"]) > 0.55, "barrel took no dent (%.2f)" % float(bs["dent"]))
		_check(_mat_param(barrel, "dent") > 0.55, "barrel shader dent uniform is zero")
		_check(bool(bs["burning"]), "hit barrel did not light its fuse")

	# Blast scorch on a real fence plank through the prop damage path.
	await _reset()
	var fence := _find_prop("fence", Vector3(33.0, 0.8, 30.0), 1.5)
	_check(fence != null, "no fence plank near the test point")
	if fence != null:
		var fpos := fence.global_position
		_props.call("damage", fpos + Vector3(0.0, 0.2, 0.85), 2.0, 0.70)
		await _wait(0.08)
		var fs: Dictionary = fence.damage_state()
		print("PROP fence scorch=%.2f wood=%.1f char=%.1f" % [
			float(fs["scorch"]), _mat_param(fence, "wood"), float(fs["char_stage"]),
		])
		_check(float(fs["scorch"]) > 0.40, "blast did not scorch the fence plank (%.2f)" % float(fs["scorch"]))
		_check(_mat_param(fence, "scorch") > 0.40, "fence shader scorch uniform is zero")
		_check(_mat_param(fence, "wood") > 0.5, "fence does not use the wood surface path")
		_check(float(fs["char_stage"]) == 0.0, "a blast that did not set fire charred the fence")


# --- 2. wood props catch fire: brown, then black ----------------------------

func _check_wood_burn() -> void:
	await _reset()
	# Real fire path: FireSystem.ignite catches wood props in the heat.
	var crate_centre := Vector3(46.0, 1.3, 21.0)
	_fire.call("ignite", crate_centre, 2.0)
	await _wait(0.05)
	var burning_crate: PropBody = null
	for node in get_nodes_in_group("prop"):
		var prop := node as PropBody
		if prop != null and is_instance_valid(prop) and prop.kind == "crate" and prop.burning:
			if burning_crate == null or prop.global_position.distance_to(crate_centre) < burning_crate.global_position.distance_to(crate_centre):
				burning_crate = prop
	_check(burning_crate != null, "FireSystem.ignite did not catch a nearby crate")
	if burning_crate != null:
		await _wait(0.32)
		var st: Dictionary = burning_crate.damage_state()
		print("PROP crate burn1 char_stage=%.1f uniform=%.1f burning=%s" % [
			float(st["char_stage"]), _mat_param(burning_crate, "char_stage"), str(st["burning"]),
		])
		_check(float(st["char_stage"]) == 1.0, "crate did not turn burnt brown first (%.2f)" % float(st["char_stage"]))
		_check(_mat_param(burning_crate, "char_stage") == 1.0, "crate shader char_stage is not brown (1.0)")
		await _wait(0.95)
		st = burning_crate.damage_state()
		print("PROP crate burn2 char_stage=%.1f uniform=%.1f" % [
			float(st["char_stage"]), _mat_param(burning_crate, "char_stage"),
		])
		_check(float(st["char_stage"]) == 2.0, "crate did not turn black charcoal (%.2f)" % float(st["char_stage"]))
		_check(_mat_param(burning_crate, "char_stage") == 2.0, "crate shader char_stage is not black (2.0)")

	# Fence plank through its own catch_fire path.
	await _reset()
	var fence := _find_prop("fence", Vector3(33.0, 0.8, 30.0), 1.5)
	_check(fence != null, "no fence plank for burn check")
	if fence != null:
		fence.catch_fire()
		await _wait(0.32)
		var fs1: Dictionary = fence.damage_state()
		_check(bool(fs1["burning"]), "fence did not catch fire")
		_check(float(fs1["char_stage"]) == 1.0, "fence did not turn brown first (%.2f)" % float(fs1["char_stage"]))
		_check(_mat_param(fence, "char_stage") == 1.0, "fence shader char_stage is not brown")
		await _wait(0.95)
		var fs2: Dictionary = fence.damage_state()
		print("PROP fence burn char_stage=%.1f uniform=%.1f burning=%s dead=%s" % [
			float(fs2["char_stage"]), _mat_param(fence, "char_stage"), str(fs2["burning"]), str(fs2["dead"]),
		])
		_check(float(fs2["char_stage"]) == 2.0, "fence did not turn black charcoal (%.2f)" % float(fs2["char_stage"]))
		_check(_mat_param(fence, "char_stage") == 2.0, "fence shader char_stage is not black")
		_check(not bool(fs2["dead"]), "fence burned out before its fuse")
		# RESET MAP hides and zeroes the fire light. A second fire on the same
		# prop must make that reused light shine again.
		await _reset()
		var fence_again := _find_prop("fence", Vector3(33.0, 0.8, 30.0), 1.5)
		_check(fence_again == fence, "RESET MAP swapped the fence prop")
		if fence_again != null:
			fence_again.catch_fire()
			await _wait(0.08)
			var relight := fence_again.get("_light") as OmniLight3D
			print("PROP fire relight after reset visible=%s energy=%.2f" % [
				str(relight.visible if relight != null else false), relight.light_energy if relight != null else -1.0,
			])
			_check(relight != null and relight.visible and relight.light_energy > 1.0,
				"fire light did not shine again on a re-burn after RESET MAP")


# --- 3. loose rubble: scorch from a real BlastFX blast -----------------------

func _check_debris_scorch() -> void:
	await _reset()
	var cells: Array[Vector3i] = [Vector3i(160, 4, 15), Vector3i(161, 4, 15), Vector3i(160, 4, 16), Vector3i(161, 4, 16)]
	var group := {
		"cells": cells,
		"center": Vector3(80.5, 2.25, 8.0),
		"size": Vector3(1.0, 0.5, 1.0),
		"material": VoxelMaterials.CONCRETE,
		"count": cells.size(),
	}
	_debris.call("spawn_chunks", [group])
	await _wait(0.06)
	var body := _active_body_with(VoxelMaterials.CONCRETE)
	_check(body != null, "loose concrete rubble was not spawned")
	if body == null:
		return
	var body_mesh := body.get_node("Mesh") as MultiMeshInstance3D
	_check(body_mesh != null and body_mesh.multimesh != null and body_mesh.multimesh.use_custom_data,
		"body MultiMesh has no custom data enabled for rubble look")
	# A real rocket blast beside the loose pieces, through BlastFX.spawn.
	BlastFX.spawn(_main, Vector3(79.6, 1.6, 8.0), "rocket", Vector3.UP, VoxelMaterials.CONCRETE, false)
	await _wait(0.12)
	var stats: Dictionary = _debris.call("look_stats")
	var scorch := float(body.get_meta("scorch", 0.0))
	var look := _body_look(body)
	print("DEBRIS scorch stats=%s body_scorch=%.2f custom=(%.2f,%.2f,%.2f)" % [
		str(stats), scorch, look.r, look.g, look.b,
	])
	_check(int(stats["scorched"]) >= 1, "BlastFX blast did not scorch loose rubble")
	_check(scorch > 0.20, "loose rubble near the blast got no soot (%.2f)" % scorch)
	_check(look.r > 0.20, "rubble MultiMesh custom data has no scorch (%.2f)" % look.r)
	_check(look.b < 0.0, "moving rubble should not carry a rest timestamp yet (%.2f)" % look.b)
	# Far rubble stays clean: spawn another group outside the blast reach.
	var far_cells: Array[Vector3i] = [Vector3i(190, 4, 16)]
	var far_group := {
		"cells": far_cells,
		"center": Vector3(95.25, 2.25, 8.25),
		"size": Vector3(0.5, 0.5, 0.5),
		"material": VoxelMaterials.CONCRETE,
		"count": 1,
	}
	_debris.call("spawn_chunks", [far_group])
	await _wait(0.10)
	var far_body: RigidBody3D = null
	for item in _debris.get("_active"):
		var b := item as RigidBody3D
		if b != null and is_instance_valid(b) and bool(b.get_meta("active", false)) and b.global_position.distance_to(Vector3(95.25, 2.25, 8.25)) < 2.0:
			far_body = b
			break
	_check(far_body != null, "far rubble group was not spawned")
	if far_body != null:
		_check(float(far_body.get_meta("scorch", 0.0)) == 0.0, "rubble far from the blast was scorched")


# --- 4. loose rubble: fire char, rest time, aging and heap carry-over --------

func _check_debris_fire_and_heap() -> void:
	await _reset()
	var cells: Array[Vector3i] = [Vector3i(172, 4, 16)]
	var group := {
		"cells": cells,
		"center": Vector3(86.25, 2.25, 8.25),
		"size": Vector3(0.5, 0.5, 0.5),
		"material": VoxelMaterials.WOOD,
		"count": 1,
	}
	_debris.call("spawn_chunks", [group])
	await _wait(0.06)
	var body := _active_body_with(VoxelMaterials.WOOD)
	_check(body != null, "loose wood rubble was not spawned")
	if body == null:
		return
	var ignite_centre := Vector3(86.25, 1.5, 8.25)
	_fire.call("ignite", ignite_centre, 2.0)
	await _wait(0.12)
	var stats0: Dictionary = _debris.call("look_stats")
	var char0 := float(body.get_meta("char", 0.0))
	var soot0 := float(body.get_meta("scorch", 0.0))
	var look0 := _body_look(body)
	print("DEBRIS fire1 char=%.2f soot=%.2f custom=(%.2f,%.2f,%.2f) stats=%s" % [
		char0, soot0, look0.r, look0.g, look0.b, str(stats0),
	])
	_check(int(stats0["charred"]) >= 1, "FireSystem.ignite did not char loose wood rubble")
	_check(int(stats0["burning"]) >= 1, "loose wood rubble is not in the char burn list")
	_check(char0 >= 0.49, "loose wood rubble did not turn brown first (char %.2f)" % char0)
	_check(soot0 > 0.20, "loose wood rubble in the fire got no soot (%.2f)" % soot0)
	_check(look0.g >= 0.49, "rubble custom data has no brown char (%.2f)" % look0.g)
	await _wait(1.15)
	var char1 := float(body.get_meta("char", 0.0))
	var look1 := _body_look(body)
	print("DEBRIS fire2 char=%.2f custom=(%.2f,%.2f,%.2f)" % [char1, look1.r, look1.g, look1.b])
	_check(char1 >= 0.95, "loose wood rubble did not turn black charcoal (%.2f)" % char1)
	_check(look1.g >= 0.95, "rubble custom data did not reach black char (%.2f)" % look1.g)
	_check(look1.r > 0.20, "rubble custom data lost its fire soot (%.2f)" % look1.r)

	# Let the charred piece settle and merge into the heap. It must stamp its
	# rest time, age with the rubble clock and keep scorch/char on the heap.
	var waited := 0.0
	while float(_debris.call("merged_count")) < 1.0 and waited < 6.0:
		await _wait(0.20)
		waited += 0.20
	var stats1: Dictionary = _debris.call("look_stats")
	var rubble_mat := _debris.get("_rubble_material") as ShaderMaterial
	var clock := float(rubble_mat.get_shader_parameter("game_time"))
	var rough := _debris.get("_rough_mm") as MultiMesh
	_check(rough != null and rough.use_custom_data, "heap MultiMesh has no custom data enabled")
	var heap_look := _heap_look(0)
	print("DEBRIS heap merged=%d heap_pieces=%d clock=%.2f stats=%s heap_custom=(%.2f,%.2f,%.2f)" % [
		int(_debris.call("merged_count")), int(_debris.call("heap_pieces")), clock, str(stats1),
		heap_look.r, heap_look.g, heap_look.b,
	])
	_check(int(_debris.call("merged_count")) >= 1 and int(_debris.call("heap_pieces")) >= 1, "charred rubble never merged into the heap")
	_check(clock > 0.5, "rubble game_time clock did not advance (%.2f)" % clock)
	_check(heap_look.g >= 0.95, "heap piece lost the black char from the loose piece (%.2f)" % heap_look.g)
	_check(heap_look.r > 0.20, "heap piece lost the fire soot from the loose piece (%.2f)" % heap_look.r)
	_check(heap_look.b >= 0.0, "heap piece has no rest timestamp for age darkening (%.2f)" % heap_look.b)
	_check(clock >= heap_look.b, "rubble clock is behind the rest stamp (%.2f < %.2f)" % [clock, heap_look.b])
	var names: Array[String] = []
	for u in rubble_mat.shader.get_shader_uniform_list():
		names.append(str(u["name"]))
	_check("game_time" in names, "rubble shader has no game_time uniform for still darkening")
	_check(float(stats1["still_age_seconds"]) > 0.0, "rubble still-age window is zero")
	# A later real blast must also scorch a piece that is already in the heap.
	var heap_pos := Vector3(86.25, 1.3, 8.25)
	var soot_before := heap_look.r
	BlastFX.spawn(_main, heap_pos, "rocket", Vector3.UP, VoxelMaterials.CONCRETE, false)
	await _wait(0.30)
	var heap_after_blast := _heap_look(0)
	var stats2: Dictionary = _debris.call("look_stats")
	print("DEBRIS heap blast soot=%.2f->%.2f heap_queued=%d" % [
		soot_before, heap_after_blast.r, int(stats2["heap_queued"]),
	])
	_check(heap_after_blast.r > soot_before + 0.03, "a later blast did not scorch an existing heap piece (%.2f -> %.2f)" % [soot_before, heap_after_blast.r])
	_check(heap_after_blast.g >= 0.95, "heap blast cleared the existing black char (%.2f)" % heap_after_blast.g)
	_check(int(stats2["heap_queued"]) == 0, "heap look writes did not drain from the budget queue")


# --- 4b. fresh wood heap in a later fire: brown, then black -----------------

func _check_heap_wood_fire() -> void:
	await _reset()
	var cells: Array[Vector3i] = [Vector3i(181, 4, 20)]
	var group := {
		"cells": cells,
		"center": Vector3(90.75, 2.25, 10.25),
		"size": Vector3(0.5, 0.5, 0.5),
		"material": VoxelMaterials.WOOD,
		"count": 1,
	}
	_debris.call("spawn_chunks", [group])
	var waited := 0.0
	while int(_debris.call("merged_count")) < 1 and waited < 6.0:
		await _wait(0.20)
		waited += 0.20
	_check(int(_debris.call("merged_count")) >= 1, "fresh wood piece never merged into the heap")
	if int(_debris.call("merged_count")) < 1:
		return
	var before := _heap_look(0)
	_check(before.r <= 0.01 and before.g <= 0.01, "fresh wood heap piece is not clean (%.2f, %.2f)" % [before.r, before.g])
	_check(before.b >= 0.0, "fresh heap piece has no rest timestamp")
	var centre := Vector3(90.75, 1.4, 10.25)
	_fire.call("ignite", centre, 2.0)
	await _wait(0.15)
	var brown := _heap_look(0)
	var stats_brown: Dictionary = _debris.call("look_stats")
	_check(brown.g >= 0.49 and brown.g < 0.95, "wood heap piece in a later fire did not turn brown first (%.2f)" % brown.g)
	_check(brown.r > 0.20, "wood heap piece in a later fire got no soot (%.2f)" % brown.r)
	_check(int(stats_brown["charred"]) >= 1 and int(stats_brown["heap_burning"]) >= 1, "heap wood fire is not tracked")
	await _wait(1.10)
	var black := _heap_look(0)
	var stats_black: Dictionary = _debris.call("look_stats")
	print("DEBRIS heap fire before=(%.2f,%.2f,%.2f) brown=(%.2f,%.2f) black=(%.2f,%.2f) heap_burning=%d heap_queued=%d" % [
		before.r, before.g, before.b, brown.r, brown.g, black.r, black.g,
		int(stats_black["heap_burning"]), int(stats_black["heap_queued"]),
	])
	_check(black.g >= 0.95, "wood heap piece did not reach black char (%.2f)" % black.g)
	_check(black.b >= 0.0, "wood heap piece lost its rest timestamp (%.2f)" % black.b)
	_check(int(stats_black["heap_burning"]) == 0, "heap fire entry did not finish")
	_check(int(stats_black["heap_queued"]) == 0, "heap look writes did not drain")


# --- 5. RESET MAP clears every mark -----------------------------------------

func _check_cleanup() -> void:
	await _reset()
	var left_scorch := 0
	var left_dent := 0
	var left_char := 0
	var left_glass := 0
	var bad_light := 0
	var bad_scale := 0
	for node in get_nodes_in_group("prop"):
		var prop := node as PropBody
		if prop == null or not is_instance_valid(prop):
			continue
		var st: Dictionary = prop.damage_state()
		if float(st["scorch"]) > 0.0 or _mat_param(prop, "scorch") > 0.0:
			left_scorch += 1
		if float(st["dent"]) > 0.0 or _mat_param(prop, "dent") > 0.0:
			left_dent += 1
		if float(st["char_stage"]) > 0.0 or _mat_param(prop, "char_stage") > 0.0:
			left_char += 1
		if float(st["glass_broken"]) > 0.0:
			left_glass += 1
		if prop.kind == "car":
			if _glass_param(prop, "broken") > 0.0:
				left_glass += 1
			if (prop.get("_mesh") as MeshInstance3D).scale != Vector3.ONE:
				bad_scale += 1
		if prop.kind == "lamp":
			var light := prop.get("_light") as OmniLight3D
			if light != null and light.light_energy < 2.5:
				bad_light += 1
	var stats: Dictionary = _debris.call("look_stats")
	var game_time := float((_debris.get("_rubble_material") as ShaderMaterial).get_shader_parameter("game_time"))
	print("RESET props scorch=%d dent=%d char=%d glass=%d bad_light=%d bad_scale=%d debris=%s heap=%d fire=%d" % [
		left_scorch, left_dent, left_char, left_glass, bad_light, bad_scale, str(stats),
		int(_debris.call("heap_pieces")), int(_fire.call("burning_count")),
	])
	_check(left_scorch == 0, "RESET MAP left scorch on %d props" % left_scorch)
	_check(left_dent == 0, "RESET MAP left dents on %d props" % left_dent)
	_check(left_char == 0, "RESET MAP left char on %d props" % left_char)
	_check(left_glass == 0, "RESET MAP left broken glass on %d props" % left_glass)
	_check(bad_light == 0, "RESET MAP did not restore lamp lights (%d)" % bad_light)
	_check(bad_scale == 0, "RESET MAP left a dented car body squeezed (%d)" % bad_scale)
	_check(int(stats["scorched"]) == 0 and int(stats["charred"]) == 0, "RESET MAP left debris look counters")
	_check(int(stats["queued"]) == 0 and int(stats["burning"]) == 0, "RESET MAP left debris look work queued")
	_check(int(stats["heap_queued"]) == 0 and int(stats["heap_burning"]) == 0, "RESET MAP left heap look work queued")
	_check(game_time < 1.0, "RESET MAP did not rewind the rubble clock (%.2f)" % game_time)
	_check(int(_debris.call("heap_pieces")) == 0, "RESET MAP left pieces in the heap")
	_check(int(_fire.call("burning_count")) == 0, "RESET MAP left fire burning")
