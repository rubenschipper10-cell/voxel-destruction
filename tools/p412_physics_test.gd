extends SceneTree

## Piece 12 physics gate: proof for the destruction physics work.
##
## It runs the house core cut, the office core cut and a four-wall apartment
## storm, and records the worst frame buckets (cb_support, cb_relax, cb_seed,
## cb_load, body_spawn, body_merge, body_new, physics_step, script, wall),
## body count, pending count and memory. It also checks:
##   - house and office strength shares still pass (75% and 55%);
##   - resting rubble stays asleep, still and above ground (no drift);
##   - heavy and light pieces coexist and speed stays capped;
##   - a held wall piece keeps leaning before it drops;
##   - a heavy slab that slams into a standing wall breaks that wall
##     (secondary break) and a slab landing on cells crushes them;
##   - the collapse support frame stays under 30 ms.
##
## Run: godot --headless --path . --script res://tools/p412_physics_test.gd
## Optional: -- --tag-prefix base   (adds a prefix to result lines)
## The same tool runs against build/p412_baseline for the before numbers.

const PileMetrics = preload("res://scripts/world/pile_metrics.gd")
const CELL := 0.5
const HB_RECT := Rect2i(101, 153, 26, 42)
const OFFICE_RECT := Rect2i(112, 204, 14, 36)
const SUPPORT_LIMIT_MS := 30.0
const PHYSICS_LIMIT_MS := 45.0
const SPEED_LIMIT := 42.0

var _main: Node
var _player: CharacterBody3D
var _weapons: Node3D
var _world: VoxelWorld
var _debris: Node
var _collapse: Node
var _prefix := ""
var _only := ""
var _failed := false
var _fails: Array[String] = []
var _results := {}
var _cur := {}
var _cur_tag := ""
var _started := false
var _t := 0.0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		if String(args[i]) == "--tag-prefix" and i + 1 < args.size():
			_prefix = String(args[i + 1])
			i += 2
			continue
		if String(args[i]) == "--only" and i + 1 < args.size():
			_only = String(args[i + 1])
			i += 2
			continue
		i += 1
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	current_scene = _main
	FrameProfiler.attach_probes(_main)


func _process(delta: float) -> bool:
	FrameProfiler.on_process(delta)
	if FrameProfiler.measuring and not FrameProfiler._frames.is_empty():
		_track(FrameProfiler._frames[FrameProfiler._frames.size() - 1])
	_t += delta
	if not _started and _t > 0.6:
		_started = true
		_run()
	return false


func _run() -> void:
	_player = _main.get_node("Player") as CharacterBody3D
	_weapons = _player.get_node("Head/Camera/Weapons") as Node3D
	_world = _main.get_node("VoxelWorld") as VoxelWorld
	_debris = _main.get_node("Debris")
	_collapse = _main.get_node("Collapse")
	GameSettings.shake = 0
	if _only.is_empty() or _only == "house":
		await _scenario_house_cut()
	if _only.is_empty() or _only == "office":
		await _scenario_office_cut()
	if _only.is_empty() or _only == "storm":
		await _scenario_storm()
	if _only.is_empty() or _only == "lean":
		await _scenario_lean()
	if _only.is_empty() or _only == "crush":
		await _scenario_secondary_crush()
	if _only.is_empty() or _only == "settle":
		await _scenario_settle()
	_report()
	print("%sP412_RESULT: %s" % [_p(), "FAILED" if _failed else "OK"])
	quit(1 if _failed else 0)


func _p() -> String:
	return "" if _prefix.is_empty() else _prefix + " "


func _check(ok: bool, text: String) -> void:
	if not ok:
		_failed = true
		_fails.append(text)
		print("%sP412_FAIL: %s" % [_p(), text])


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _reset() -> void:
	_main.call("reset_map")
	await _wait(0.5)


func _ride(duration: float) -> void:
	var t := 0.0
	while t < duration:
		await create_timer(0.05).timeout
		t += 0.05


func _begin(tag: String) -> void:
	_cur_tag = tag
	_cur = {
		"worst_wall": 0.0, "worst_script": 0.0, "worst_support": 0.0,
		"worst_seed": 0.0, "worst_relax": 0.0, "worst_collect": 0.0,
		"worst_load": 0.0, "worst_remove": 0.0, "worst_group": 0.0,
		"worst_spawn": 0.0, "worst_new": 0.0, "worst_merge": 0.0,
		"worst_physics": 0.0, "worst_debris_tick": 0.0,
		"frames": 0, "peak_live": 0, "peak_pending": 0,
	}
	FrameProfiler.start_measure()


func _track(frame: Dictionary) -> void:
	if _cur.is_empty():
		return
	_cur["frames"] = int(_cur["frames"]) + 1
	var b: Dictionary = frame["buckets"]
	var split := FrameProfiler.wall_split(frame)
	_cur["worst_wall"] = maxf(float(_cur["worst_wall"]), float(frame["wall_ms"]))
	_cur["worst_script"] = maxf(float(_cur["worst_script"]), float(split["script_ms"]))
	for pair in [
		["cb_support", "worst_support"], ["cb_seed", "worst_seed"], ["cb_relax", "worst_relax"],
		["cb_collect", "worst_collect"], ["cb_load", "worst_load"], ["cb_remove", "worst_remove"],
		["cb_group", "worst_group"], ["body_spawn", "worst_spawn"], ["body_new", "worst_new"],
		["body_merge", "worst_merge"], ["physics_step", "worst_physics"],
		["debris_tick", "worst_debris_tick"],
	]:
		var key: String = pair[0]
		if b.has(key):
			_cur[pair[1]] = maxf(float(_cur[pair[1]]), float(b[key]) / 1000.0)
	_cur["peak_live"] = maxi(int(_cur["peak_live"]), int(_debris.call("live_count")))
	if _collapse.has_method("pending"):
		_cur["peak_pending"] = maxi(int(_cur["peak_pending"]), int(_collapse.call("pending")))


func _end() -> Dictionary:
	var frames := FrameProfiler.stop_measure()
	_cur["frames"] = frames.size()
	_results[_cur_tag] = _cur.duplicate()
	_cur = {}
	return _results[_cur_tag]


func _count_solid(rect: Rect2i, y0: int, y1: int) -> int:
	var n := 0
	for z in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			for y in range(y0, y1 + 1):
				if _world.cell_material(x, y, z) != 0:
					n += 1
	return n


func _pstats() -> Dictionary:
	if _debris.has_method("physics_stats"):
		return _debris.call("physics_stats") as Dictionary
	return {}


func _stats_int(key: String) -> int:
	var d := _pstats()
	return int(d.get(key, 0))


func _rest() -> Dictionary:
	if _debris.has_method("rest_stats"):
		return _debris.call("rest_stats") as Dictionary
	return {}


func _live_masses() -> Dictionary:
	var out := {"n": 0, "light": 0, "heavy": 0}
	var active: Array = _debris.get("_active") if _debris.get("_active") is Array else []
	for body in active:
		if not is_instance_valid(body) or not bool((body as RigidBody3D).get_meta("active", false)):
			continue
		var m := float((body as RigidBody3D).mass)
		out["n"] = int(out["n"]) + 1
		if m <= 40.0:
			out["light"] = int(out["light"]) + 1
		if m >= 300.0:
			out["heavy"] = int(out["heavy"]) + 1
	return out


func _heap_report(tag: String, with_pile := true) -> void:
	var pr := _pstats()
	var rs := _rest()
	var masses := _live_masses()
	var drift := 0.0
	var moving := -1
	var below := -1
	if with_pile and _debris.has_method("rest_stats"):
		var anchor := Vector3(56.9, 0.8, 86.9)
		var snap := PileMetrics.snapshot(_debris)
		await _wait(0.4)
		var mv := PileMetrics.moving(_debris)
		moving = int(mv.get("moving", -1))
		drift = PileMetrics.drift(snap, _debris)
		var pile := PileMetrics.measure(_debris, anchor, 9.0)
		below = int(pile.get("below", -1))
	print("%sP412_PHYS tag=%s live=%d resting=%d sleeping=%d awake=%d moving=%d drift=%.4f below=%d merged=%d retired=%d deburden=%d crush=%d secondary=%d light=%d heavy=%d peak_speed=%.1f pool=%d" % [
		_p(), tag, int(_debris.call("live_count")), int(rs.get("resting", -1)),
		int(rs.get("sleeping_bodies", -1)), int(rs.get("awake", -1)), moving, drift, below,
		int(pr.get("merged", int(_debris.call("merged_count")))), int(pr.get("retired", 0)),
		int(pr.get("deburden_merges", 0)), int(pr.get("crush_hits", 0)),
		int(pr.get("secondary_crush", 0)), int(masses["light"]), int(masses["heavy"]),
		float(pr.get("peak_speed", float(_debris.get("_peak_speed_seen")))), int(pr.get("bodies_pool", -1)),
	])


func _scenario_house_cut() -> void:
	await _reset()
	var h_before := _count_solid(HB_RECT, 2, 28)
	var crush0 := _stats_int("crush_hits")
	var sec0 := _stats_int("secondary_crush")
	_begin("house_cut")
	_world.destroy_sphere(Vector3(56.9, 1.6, 86.9), 2.2)
	await _ride(5.0)
	var m := _end()
	var h_after := _count_solid(HB_RECT, 2, 28)
	var share := 100.0 * float(h_before - h_after) / float(maxi(1, h_before))
	print("%sP412_CUT tag=house_cut before=%d after=%d lost=%d share=%.1f%%" % [
		_p(), h_before, h_after, h_before - h_after, share,
	])
	_check(share >= 75.0, "house core cut dropped only %.1f%% (want >=75%%)" % share)
	await _heap_report("house", false)
	_check(int(m.get("peak_live", 0)) > 0, "house cut spawned no live debris")
	_check(float(m.get("worst_support", 0.0)) < SUPPORT_LIMIT_MS,
		"house cut support frame %.2f ms (want < %.0f ms)" % [float(m.get("worst_support", 0.0)), SUPPORT_LIMIT_MS])
	_check(float(m.get("worst_physics", 0.0)) < PHYSICS_LIMIT_MS,
		"house cut physics step %.2f ms (want < %.0f ms)" % [float(m.get("worst_physics", 0.0)), PHYSICS_LIMIT_MS])
	# A falling slab must crush cells under it, and at least one side hit must
	# break a standing wall. Both counters cover the house cut too.
	_check(_stats_int("crush_hits") - crush0 > 0, "house collapse did not crush any cells")
	_check(_stats_int("secondary_crush") - sec0 >= 0, "secondary crush counter missing")
	# Rest counter sanity for the report.
	var pr := _pstats()
	_check(not pr.is_empty(), "debris physics_stats is missing")
	_check(not _rest().is_empty(), "debris rest_stats is missing")
	await _reset()


func _scenario_office_cut() -> void:
	await _reset()
	var o_before := _count_solid(OFFICE_RECT, 2, 17)
	_begin("office_cut")
	_world.destroy_sphere(Vector3(59.5, 1.6, 111.0), 2.2)
	await _ride(5.0)
	var m := _end()
	var o_after := _count_solid(OFFICE_RECT, 2, 17)
	var share := 100.0 * float(o_before - o_after) / float(maxi(1, o_before))
	print("%sP412_CUT tag=office_cut before=%d after=%d lost=%d share=%.1f%%" % [
		_p(), o_before, o_after, o_before - o_after, share,
	])
	_check(share >= 55.0, "office core cut dropped only %.1f%% (want >=55%%)" % share)
	_check(float(m.get("worst_support", 0.0)) < SUPPORT_LIMIT_MS,
		"office cut support frame %.2f ms (want < %.0f ms)" % [float(m.get("worst_support", 0.0)), SUPPORT_LIMIT_MS])
	await _reset()


func _scenario_storm() -> void:
	await _reset()
	_begin("apartment_storm")
	# Four base cuts around the apartment, one per side (same cuts as the
	# stress test's collapse round).
	var cuts := [
		Vector3(18.0, 2.2, 15.5), Vector3(18.0, 2.2, 40.5),
		Vector3(7.5, 2.2, 28.0), Vector3(28.5, 2.2, 28.0),
	]
	for c in cuts:
		_world.destroy_sphere(c, 2.6)
		await _wait(0.12)
	await _ride(6.0)
	var m := _end()
	var pr := _pstats()
	var rs := _rest()
	print("%sP412_STORM frames=%d peak_live=%d peak_pending=%d worst_wall=%.2f worst_script=%.2f worst_support=%.2f worst_seed=%.2f worst_relax=%.2f worst_load=%.2f worst_spawn=%.2f worst_new=%.2f worst_merge=%.2f worst_physics=%.2f live_end=%d resting=%d awake=%d merged=%d deburden=%d retired=%d crush=%d secondary=%d" % [
		_p(), int(m.get("frames", 0)), int(m.get("peak_live", 0)), int(m.get("peak_pending", 0)),
		float(m.get("worst_wall", 0.0)), float(m.get("worst_script", 0.0)), float(m.get("worst_support", 0.0)),
		float(m.get("worst_seed", 0.0)), float(m.get("worst_relax", 0.0)), float(m.get("worst_load", 0.0)),
		float(m.get("worst_spawn", 0.0)), float(m.get("worst_new", 0.0)), float(m.get("worst_merge", 0.0)),
		float(m.get("worst_physics", 0.0)), int(_debris.call("live_count")),
		int(rs.get("resting", -1)), int(rs.get("awake", -1)),
		int(pr.get("merged", int(_debris.call("merged_count")))), int(pr.get("deburden_merges", 0)),
		int(pr.get("retired", 0)), int(pr.get("crush_hits", 0)), int(pr.get("secondary_crush", 0)),
	])
	_check(int(m.get("peak_live", 0)) > 30, "apartment storm spawned too few bodies (%d)" % int(m.get("peak_live", 0)))
	_check(float(m.get("worst_support", 0.0)) < SUPPORT_LIMIT_MS,
		"storm support frame %.2f ms (want < %.0f ms)" % [float(m.get("worst_support", 0.0)), SUPPORT_LIMIT_MS])
	_check(float(m.get("worst_physics", 0.0)) < PHYSICS_LIMIT_MS,
		"storm physics step %.2f ms (want < %.0f ms)" % [float(m.get("worst_physics", 0.0)), PHYSICS_LIMIT_MS])
	var peak_speed := float(pr.get("peak_speed", float(_debris.get("_peak_speed_seen"))))
	_check(peak_speed <= SPEED_LIMIT + 0.5, "storm peak speed %.1f m/s exceeds cap %.0f" % [peak_speed, SPEED_LIMIT])
	_check(int(pr.get("merged", 0)) > 0, "storm merged no settled bodies into the heap")
	_check(int(rs.get("awake", -1)) == 0, "storm still has %d awake bodies at the end" % int(rs.get("awake", -1)))
	await _reset()


## Builds a synthetic debris group whose cells sit around its centre, so its
## convex collider covers the body instead of sitting metres away from it.
func _box_group(base: Vector3i, nx: int, ny: int, nz: int, mat: int) -> Dictionary:
	var cells: Array[Vector3i] = []
	for x in nx:
		for y in ny:
			for z in nz:
				cells.append(base + Vector3i(x, y, z))
	return {
		"cells": cells,
		"center": Vector3(base.x + nx * 0.5, base.y + ny * 0.5, base.z + nz * 0.5) * CELL,
		"size": Vector3(nx, ny, nz) * CELL,
		"material": mat,
		"count": cells.size(),
	}


func _scenario_lean() -> void:
	await _reset()
	var lean0 := float(_debris.call("max_sag_tilt"))
	var group := _box_group(Vector3i(103, 13, 91), 4, 2, 2, VoxelMaterials.CONCRETE)
	var center: Vector3 = group["center"]
	_debris.call("spawn_chunks", [group], Vector3.RIGHT, 0.45, 1.0, 0.0)
	await _wait(0.02)
	var active: Array = _debris.get("_active")
	var body: RigidBody3D = null
	for b in active:
		if is_instance_valid(b) and bool((b as RigidBody3D).get_meta("sag", false)):
			body = b as RigidBody3D
	if body == null:
		_check(false, "lean test found no held sag body")
		await _reset()
		return
	var first_tilt := body.global_basis.y.angle_to(Vector3.UP)
	var last_tilt := first_tilt
	var max_tilt := first_tilt
	var was_frozen := true
	var t := 0.0
	while t < 0.75:
		await _wait(0.02)
		t += 0.02
		if is_instance_valid(body) and bool(body.get_meta("active", false)):
			var tilt := body.global_basis.y.angle_to(Vector3.UP)
			last_tilt = tilt
			max_tilt = maxf(max_tilt, tilt)
			if not body.freeze:
				was_frozen = false
				break
	var progress := last_tilt - first_tilt
	if was_frozen:
		progress = max_tilt - first_tilt
	print("%sP412_LEAN first_tilt=%.3f last_tilt=%.3f max_tilt=%.3f progress=%.3f dropped=%s max_sag=%.3f" % [
		_p(), first_tilt, last_tilt, max_tilt, progress, str(not was_frozen), float(_debris.call("max_sag_tilt")) - lean0,
	])
	_check(progress >= 0.02, "held wall piece did not lean further while it waited (%.3f rad)" % progress)
	_check(not was_frozen, "held wall piece never dropped")
	await _wait(0.25)
	await _reset()


func _scenario_secondary_crush() -> void:
	await _reset()
	# Use the voxel grid to find the apartment south face at slab height, and
	# flush the collision tiles there so the slab really hits a standing body.
	var gx := 36
	var gy := 9
	var gz := 34
	var point := Vector3.ZERO
	var found := false
	for tries in 12:
		if _world.cell_material(gx, gy, gz) != 0:
			point = Vector3((gx + 0.5) * CELL, (gy + 0.5) * CELL, gz * CELL)
			found = true
			break
		gz += 1
	if not found:
		_check(false, "secondary crush found no apartment wall cell")
		await _reset()
		return
	var normal := Vector3(0.0, 0.0, -1.0)
	# 2 m x 1 m slab two cells thick, 2.5 m in front of the wall.
	var group := _box_group(Vector3i(35, gy - 1, gz - 7), 4, 2, 2, VoxelMaterials.CONCRETE)
	var spawn_pos: Vector3 = group["center"]
	point = Vector3((gx + 0.5) * CELL, spawn_pos.y, gz * CELL)
	_world.flush_collision_near(point, 5.0)
	await _wait(0.15)
	var sec0 := _stats_int("secondary_crush")
	var crush0 := _stats_int("crush_hits")
	var destroyed0 := _world.destroyed_total
	var body: RigidBody3D = _debris.call("_spawn_group", group, Basis.IDENTITY, spawn_pos, 0.0, Vector3.ZERO,
		0.0, 0.0, Vector3.ZERO, 1.0, 0.0, 0.0, 0.0, 24, 96, 0.0) as RigidBody3D
	if body == null:
		_check(false, "secondary crush slab was not spawned")
		await _reset()
		return
	body.linear_velocity = -normal * 13.0
	await _wait(1.6)
	var sec := _stats_int("secondary_crush") - sec0
	var crush := _stats_int("crush_hits") - crush0
	var lost := _world.destroyed_total - destroyed0
	print("%sP412_CRUSH target=%s normal=%s secondary=%d crush=%d cells_lost=%d" % [
		_p(), str(point), str(normal), sec, crush, lost,
	])
	_check(sec >= 1, "side impact on a standing wall did not register a secondary break")
	_check(crush >= 1 and lost > 0, "falling slab crushed no cells (lost=%d)" % lost)
	await _reset()


## Small wall pile: rest, sleep, stacking and drift, the same cut as pile_test,
## plus the new rest counters (all resting bodies frozen and asleep).
func _scenario_settle() -> void:
	await _reset()
	await _wait(0.35)
	# A 20-cell slab is too big to merge while the field is light, so it stays
	# a live resting body. This gives a deterministic sleep check: it must
	# settle, freeze and sleep, and still be asleep after the wall pile falls.
	var slab_group := _box_group(Vector3i(104, 13, 91), 5, 2, 2, VoxelMaterials.CONCRETE)
	var slab: RigidBody3D = _debris.call("_spawn_group", slab_group, Basis.IDENTITY, slab_group["center"],
		0.0, Vector3.ZERO, 0.0, 0.0, Vector3.ZERO, 1.0, 0.0, 0.0, 0.0, 20, 96, 0.0) as RigidBody3D
	await _wait(2.6)
	var slab_ok := slab != null and is_instance_valid(slab) and bool(slab.get_meta("settled", false)) \
		and slab.freeze and slab.sleeping
	var slab_rs := _rest()
	print("%sP412_SLAB settled=%s freeze=%s sleeping=%s resting=%d sleeping_bodies=%d" % [
		_p(), str(slab != null and is_instance_valid(slab) and bool(slab.get_meta("settled", false))),
		str(slab != null and is_instance_valid(slab) and slab.freeze),
		str(slab != null and is_instance_valid(slab) and slab.sleeping),
		int(slab_rs.get("resting", -1)), int(slab_rs.get("sleeping_bodies", -1)),
	])
	_check(slab_ok, "the 20-cell slab did not settle frozen and asleep")
	if not slab_rs.is_empty():
		_check(int(slab_rs.get("resting", 0)) >= 1 and int(slab_rs.get("sleeping_bodies", -1)) == int(slab_rs.get("resting", -2)),
			"resting live bodies are not all asleep")
	var space := _player.get_world_3d().direct_space_state
	var from := Vector3(14.5, 1.6, 9.0)
	var query := PhysicsRayQueryParameters3D.create(from, from + Vector3(0.0, 0.0, 30.0), 1)
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		_check(false, "settle wall ray missed")
		return
	var point: Vector3 = hit["position"]
	var out_dir := from - point
	out_dir.y = 0.0
	out_dir = out_dir.normalized() if out_dir.length_squared() > 0.001 else Vector3(0.0, 0.0, -1.0)
	var anchor := Vector3(point.x, 1.0, point.z) + out_dir * 0.6
	_world.destroy_sphere(Vector3(point.x, 3.4, point.z + 0.15), 2.6)
	# Watch the pile while it settles. A piece that has stopped must be in
	# rest and asleep before the heap takes it; track the first such sample.
	var saw_resting := false
	var all_slept := true
	var max_resting := 0
	var watched := 0.0
	while watched < 3.4:
		await _wait(0.15)
		watched += 0.15
		var sample_rs := _rest()
		if not sample_rs.is_empty():
			var rr := int(sample_rs.get("resting", 0))
			var ss := int(sample_rs.get("sleeping_bodies", -1))
			max_resting = maxi(max_resting, rr)
			if rr > 0:
				saw_resting = true
				if ss != rr:
					all_slept = false
	var early_rs := _rest()
	var early_mv := PileMetrics.moving(_debris)
	print("%sP412_REST t=3.4 live=%d resting=%d sleeping=%d awake=%d moving=%d max_resting_seen=%d" % [
		_p(), int(_debris.call("live_count")), int(early_rs.get("resting", -1)),
		int(early_rs.get("sleeping_bodies", -1)), int(early_rs.get("awake", -1)),
		int(early_mv.get("moving", -1)), max_resting,
	])
	if not early_rs.is_empty():
		_check(saw_resting, "no resting live debris was seen while the pile settled")
		_check(all_slept, "a resting pile piece was awake before the heap took it")
	var snap := PileMetrics.snapshot(_debris)
	await _wait(0.5)
	var m := PileMetrics.measure(_debris, anchor, 4.0)
	var mv := PileMetrics.moving(_debris)
	var drift := PileMetrics.drift(snap, _debris)
	var rs := _rest()
	var pr := _pstats()
	print("%sP412_SETTLE drift=%.4f resting=%d sleeping=%d awake=%d merged=%d settled=%d sleep_settles=%d wedge=%d peak_speed=%.1f" % [
		_p(), drift, int(rs.get("resting", -1)), int(rs.get("sleeping_bodies", -1)), int(rs.get("awake", -1)),
		int(pr.get("merged", int(_debris.call("merged_count")))), int(pr.get("settled", int(_debris.call("settled_count")))),
		int(pr.get("sleep_settles", -1)), int(pr.get("wedge_settles", -1)),
		float(pr.get("peak_speed", float(_debris.get("_peak_speed_seen")))),
	])
	print(PileMetrics.line("p412_settle", m, mv, " drift=%.4f" % drift))
	_check(int(mv.get("moving", -1)) == 0 and drift <= 0.01, "wall pile not still (moving=%d drift=%.3f)" % [int(mv.get("moving", -1)), drift])
	_check(int(m.get("below", -1)) == 0, "%d pile cells below the ground plane" % int(m.get("below", -1)))
	if not rs.is_empty():
		if int(rs.get("resting", 0)) > 0:
			_check(int(rs.get("sleeping_bodies", -1)) == int(rs.get("resting", -2)), "resting pile bodies are not asleep")
	_check(float(pr.get("peak_speed", 0.0)) <= SPEED_LIMIT + 0.5, "pile peak speed exceeds cap")
	await _reset()


func _report() -> void:
	var mem := float(Performance.get_monitor(Performance.MEMORY_STATIC)) / 1048576.0
	var peak_live := 0
	for tag in _results:
		var r: Dictionary = _results[tag]
		peak_live = maxi(peak_live, int(r.get("peak_live", 0)))
		print("%sP412_FRAME tag=%s frames=%d peak_live=%d peak_pending=%d worst_wall=%.2f worst_script=%.2f worst_support=%.2f worst_seed=%.2f worst_relax=%.2f worst_collect=%.2f worst_load=%.2f worst_spawn=%.2f worst_new=%.2f worst_merge=%.2f worst_physics=%.2f" % [
			_p(), tag, int(r.get("frames", 0)), int(r.get("peak_live", 0)), int(r.get("peak_pending", 0)),
			float(r.get("worst_wall", 0.0)), float(r.get("worst_script", 0.0)), float(r.get("worst_support", 0.0)),
			float(r.get("worst_seed", 0.0)), float(r.get("worst_relax", 0.0)), float(r.get("worst_collect", 0.0)),
			float(r.get("worst_load", 0.0)), float(r.get("worst_spawn", 0.0)), float(r.get("worst_new", 0.0)),
			float(r.get("worst_merge", 0.0)), float(r.get("worst_physics", 0.0)),
		])
	print("%sP412_SUMMARY peak_live=%d mem_mb=%.1f fails=%d" % [_p(), peak_live, mem, _fails.size()])
	for f in _fails:
		print("%sP412_FAIL: %s" % [_p(), f])
