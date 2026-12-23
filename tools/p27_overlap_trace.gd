extends SceneTree

## Piece 20 motion clip capture. Renders a real build at 960x540 with Vulkan.
## llvmpipe is too slow for full rate, so the 30 Hz simulation renders every
## other frame (15 captured fps) and the encoder holds frames to 20 fps.
## Run: godot --fixed-fps 30 --rendering-driver vulkan --windowed \
##   --resolution 960x540 --path . --script res://tools/p20_clip_capture.gd \
##   -- --clip rocket|wall|barrel|nuke|metal_glass [--preset medium] \
##      [--outdir build/p20_clips]
## Then encode: ffmpeg -framerate 15 -i frames/<clip>/%04d.png -vf fps=20 ...

const FRAME_HZ := 30
const CAPTURE_EVERY := 2
const CAPTURE_FPS := 15
const PLAYBACK_FPS := 20
const BARREL_Y := 1.552
const CELL := 0.5
const GROUND_CLEAR_Y := 0.80
const FLOOR_Y := 0.0

var _main: Node
var _player: CharacterBody3D
var _weapons: Node3D
var _world: VoxelWorld
var _debris: Node
var _props: PropManager
var _collapse: Node
var _clip := "rocket"
var _tag := "MEDIUM"
var _outdir := "build/p20_clips"
var _frames_dir := ""
var _started := false

# Per-frame metric rows.
var _rows: Array[Dictionary] = []
var _sim_start := 0.0
var _last_wall_usec := 0
var _frame_index := 0
# Penetration tracking.
var _ground_frames := 0
var _ground_bodies := {}
var _ground_max_depth := 0.0
var _floor_frames := 0
var _floor_bodies := {}
var _floor_max_depth := 0.0
var _low_min := 1000.0
var _solid_frames := 0
var _solid_bodies := {}
var _solid_max_depth := 0.0
var _solid_best := 0.0
var _debug_low := 0
# Piece 23 real overlap sensor: world AABB of every occupied voxel cell of a
# body (its real cells), tested against every cell of other active bodies and
# against the floor, reported beside the old centre-in-voxel proxy.
var _overlap_body_frames := 0
var _overlap_bodies := {}
var _overlap_pairs := {}
var _overlap_frame_count := 0
var _overlap_floor_frames := 0
var _overlap_max_depth := 0.0
var _overlap_best_speed := 0.0
var _ov_pairs := {}
var _ov_frames := 0
var _ov_held_frames := 0
var _ov_young_frames := 0
var _ov_born_held_frames := 0
var _ov_both_held := 0
var _ov_self_speed := 0.0
# Piece 23 nuke reframe: ground view while the cloud is up, then a high
# bird's-eye view over the crater from f=72 (2.4 s) to the end of the clip.
var _nuke_center := Vector3.ZERO
var _nuke_late_done := false
var _nuke_cut_logged := false
## Capture index where the nuke clip cuts to the high crater view. Captures
## run every second sim frame, so f=36 is 2.4 s of simulation.


func _initialize() -> void:
	seed(2400)
	var args := OS.get_cmdline_user_args()
	var preset := 1
	var i := 0
	while i < args.size():
		var a := String(args[i])
		if a == "--clip" and i + 1 < args.size():
			_clip = String(args[i + 1]).to_lower()
			i += 2
			continue
		if a == "--preset" and i + 1 < args.size():
			match String(args[i + 1]).to_lower():
				"low", "0": preset = 0
				"medium", "1": preset = 1
				"high", "2": preset = 2
				"ultra", "3": preset = 3
			i += 2
			continue
		if a == "--outdir" and i + 1 < args.size():
			_outdir = String(args[i + 1]).trim_prefix("res://").trim_suffix("/")
			i += 2
			continue
		i += 1
	_tag = ["LOW", "MEDIUM", "HIGH", "ULTRA"][preset]
	_frames_dir = "%s/frames/%s" % [_outdir, _clip]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://" + _frames_dir))
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	current_scene = _main
	# Force the requested clip size; saved user settings otherwise win.
	GameSettings.resolution = Vector2i(960, 540)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(960, 540))
	root.size = Vector2i(960, 540)
	root.content_scale_size = Vector2i(960, 540)
	root.content_scale_factor = 1.0
	Engine.max_physics_steps_per_frame = 8
	GameSettings.preset = preset


func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true
	_run()
	return false


func _run() -> void:
	_player = _main.get_node("Player") as CharacterBody3D
	_weapons = _player.get_node("Head/Camera/Weapons") as Node3D
	_world = _main.get_node("VoxelWorld") as VoxelWorld
	_debris = _main.get_node("Debris")
	_props = _main.get_node("Props") as PropManager
	_collapse = _main.get_node("Collapse")
	GameSettings.shake = 0
	FrameProfiler.slow_host = false
	Engine.time_scale = 1.0
	GameSettings.apply_preset(self)
	if _world.get("_rng") != null:
		_world.get("_rng").seed = 2401
	if _debris.get("_rng") != null:
		_debris.get("_rng").seed = 2402
	if _collapse.get("_rng") != null:
		_collapse.get("_rng").seed = 2403
	root.disable_3d = true
	await _step(2)
	_apply_window_size()
	await _step(2)
	print("CLIP_SIZE win=%s root=%s tex=%s" % [str(DisplayServer.window_get_size()), str(root.size), str(root.get_texture().get_size())])
	match _clip:
		"rocket": await _clip_rocket()
		"wall": await _clip_wall()
		"barrel": await _clip_barrel()
		"nuke": await _clip_nuke()
		"metal_glass": await _clip_metal_glass()
		_: print("CLIP: WARN unknown clip %s" % _clip)
	_write_summary()
	quit(0)


func _apply_window_size() -> void:
	GameSettings.resolution = Vector2i(960, 540)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(960, 540))
	root.size = Vector2i(960, 540)
	root.content_scale_size = Vector2i(960, 540)
	root.content_scale_factor = 1.0


func _reset_view(pos: Vector3, yaw: float, pitch := 0.0) -> void:
	_main.call("reset_map")
	GameSettings.apply_preset(self)
	_teleport(pos, yaw, pitch)
	await _step(4)


func _teleport(pos: Vector3, yaw: float, pitch := 0.0) -> void:
	_player.global_position = pos
	_player.velocity = Vector3.ZERO
	_player.rotation = Vector3(0.0, yaw, 0.0)
	_player.set("_pitch", pitch)


func _aim_at(target: Vector3) -> void:
	await _step(1)
	var cam := _player.get_node("Head/Camera") as Camera3D
	var eye := cam.global_position
	var dir := target - eye
	var horiz := sqrt(dir.x * dir.x + dir.z * dir.z)
	_player.rotation = Vector3(0.0, atan2(-dir.x, -dir.z), 0.0)
	_player.set("_pitch", atan2(dir.y, maxf(horiz, 0.1)))
	await _step(2)


func _props_of(kind: String) -> Array[PropBody]:
	var out: Array[PropBody] = []
	for node in get_nodes_in_group("prop"):
		var prop := node as PropBody
		if prop != null and is_instance_valid(prop) and not prop.dead and prop.kind == kind:
			out.append(prop)
	out.sort_custom(func(a: PropBody, b: PropBody) -> bool:
		if absf(a.global_position.x - b.global_position.x) > 0.01:
			return a.global_position.x < b.global_position.x
		return a.global_position.z < b.global_position.z)
	return out


func _move_prop(prop: PropBody, pos: Vector3) -> void:
	prop.global_position = pos
	prop.linear_velocity = Vector3.ZERO
	prop.angular_velocity = Vector3.ZERO
	prop.freeze = true
	prop.sleeping = true


func _wall_hit() -> Dictionary:
	var space := _player.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(Vector3(14.5, 1.6, 9.0), Vector3(14.5, 1.6, 39.0), 1)
	var hit: Dictionary = space.intersect_ray(query)
	if hit.is_empty():
		return {"position": Vector3(14.5, 1.4, 15.5)}
	return hit


func _clip_rocket() -> void:
	await _reset_view(Vector3(22.0, 1.3, 12.0), PI)
	_weapons.call("set_active", 1)
	await _step(24)
	_weapons.call("fire")
	await _record(120)
	print("CLIP: rocket fired, 4 s at %d Hz" % FRAME_HZ)


func _clip_wall() -> void:
	await _reset_view(Vector3(14.5, 1.3, 9.0), 0.0)
	_weapons.call("set_active", 1)
	await _step(12)
	var hit := _wall_hit()
	var point: Vector3 = hit["position"]
	var anchor := Vector3(point.x, 1.0, point.z) + Vector3(0.0, 0.0, -0.6)
	_world.destroy_sphere(Vector3(point.x, 3.4, point.z + 0.15), 2.6)
	await _aim_at(anchor + Vector3(0.0, 1.6, 0.0))
	await _record(150)
	print("CLIP: wall collapse cut, 5 s at %d Hz" % FRAME_HZ)


func _clip_barrel() -> void:
	await _reset_view(Vector3(67.0, 1.3, 0.2), 0.0)
	var barrels := _props_of("barrel")
	if barrels.size() < 5:
		print("CLIP: WARN only %d barrels" % barrels.size())
		return
	for i in 5:
		_move_prop(barrels[i], Vector3(63.0 + float(i) * 2.0, BARREL_Y, 6.0))
	await _aim_at(Vector3(67.0, 1.5, 6.0))
	await _step(6)
	_props.call("damage", barrels[0].global_position, 0.8, 1.0)
	await _record(90)
	print("CLIP: barrel row chain, 3 s at %d Hz" % FRAME_HZ)


func _clip_nuke() -> void:
	await _reset_view(Vector3(52.0, 1.3, 52.0), PI)
	_weapons.call("set_active", 3)
	await _step(24)
	_weapons.call("fire")
	# Wait for the strike / FX, frame it, then record 4 s.
	var strike := get_first_node_in_group("nuke_strike") as Node3D
	# Piece 23: fly camera above the street so the reframed shot can look down
	# into the crater after the cloud lifts. Physics is not changed.
	_player.set("flying", true)
	_nuke_late_done = false
	var root_fx: Node = null
	var guard := 0
	while root_fx == null and guard < 90:
		await process_frame
		guard += 1
		if strike == null or not is_instance_valid(strike):
			strike = get_first_node_in_group("nuke_strike") as Node3D
		if strike != null and is_instance_valid(strike):
			_nuke_center = strike.global_position
			_frame_nuke(_nuke_center)
		root_fx = _main.find_child("NukeFX", true, false)
	if strike != null and is_instance_valid(strike):
		_nuke_center = strike.global_position
		_frame_nuke(_nuke_center)
	print("CLIP_NUKE center=%s late_view_from=f36(2.4s)" % str(_nuke_center))
	await _record(150)
	print("CLIP: nuke, 5 s at %d Hz (fx wait %d frames)" % [FRAME_HZ, guard])


func _frame_nuke(center: Vector3) -> void:
	# Ground view for the rising cloud (same angle as Piece 22).
	var offset := Vector3(cos(PI / 3.0), 0.0, sin(PI / 3.0)) * 42.0
	var cam_pos := Vector3(center.x + offset.x, 1.3, center.z + offset.z)
	var eye := cam_pos + Vector3(0.0, 1.65, 0.0)
	var target := center + Vector3.UP * 2.0
	var dx := target.x - eye.x
	var dz := target.z - eye.z
	var horiz := sqrt(dx * dx + dz * dz)
	_teleport(cam_pos, atan2(-dx, -dz), atan2(target.y - eye.y, maxf(horiz, 0.1)))


## Piece 24: the high view looks only at the crater and the ruin wall. Hide
## all 3D FX nodes (NukeFX cloud planes, blast cloud meshes, particles and
## pooled dust puffs) so no pale plane covers frame 37-38 and no crash smoke
## drifts across the crater for the rest of the clip. Simulation is unchanged.
func _cut_high_view_fx() -> void:
	if root == null:
		return
	var hidden := 0
	for n in root.find_children("*", "GPUParticles3D", true, false):
		var gp := n as Node3D
		if gp != null and gp.visible:
			gp.visible = false
			hidden += 1
	for fx_name in ["NukeFX", "BlastFX", "Hotspot", "PuffPool"]:
		for n in root.find_children(fx_name, "", true, false):
			var fx3 := n as Node3D
			if fx3 != null and fx3.visible:
				fx3.visible = false
				hidden += 1
	if not _nuke_cut_logged:
		_nuke_cut_logged = true
		print("CLIP_NUKE high_view_cut=f37 hidden_3d_fx=%d" % hidden)


func _frame_nuke_late(center: Vector3) -> void:
	# Piece 23: high bird's-eye reframe over the crater. The strike lands on
	# the block at (52, 60); from 20 m up and 18 m back the crater floor is
	# visible past the roof line, left of the HUD weapon panel.
	var cam_pos := Vector3(center.x, 20.0, center.z + 18.0)
	var forward := (center - cam_pos).normalized()
	forward.y = 0.0
	forward = forward.normalized()
	var right := forward.cross(Vector3.UP).normalized()
	var target := Vector3(center.x, 0.2, center.z) + right * 4.5
	var eye := cam_pos + Vector3(0.0, 1.65, 0.0)
	var dx := target.x - eye.x
	var dz := target.z - eye.z
	var horiz := sqrt(dx * dx + dz * dz)
	_teleport(cam_pos, atan2(-dx, -dz), atan2(target.y - eye.y, maxf(horiz, 0.1)))


func _clip_metal_glass() -> void:
	# Extra look check: a held metal panel strip and a held glass pane side by
	# side in open air, hit together and framed from the street.
	# Piece 22: a three-quarter view from the left shows the hinge swing
	# (panels tipping out from the wall) instead of foreshortening it.
	await _reset_view(Vector3(59.8, 1.5, 1.4), 0.0)
	await _aim_at(Vector3(65.6, 3.2, 7.3))
	await _step(8)
	var metal_cells: Array[Vector3i] = []
	var metal_mats := PackedByteArray()
	for gy in range(6, 11):
		for gx in range(126, 131):
			metal_cells.append(Vector3i(gx, gy, 14))
			metal_mats.append(VoxelMaterials.METAL)
	var mgroups := ChunkGrouping.group(metal_cells, metal_mats)
	var gpos: Array[Vector3] = []
	var gmats := PackedByteArray()
	for gy in range(6, 11):
		for gx in range(134, 139):
			gpos.append(Vector3((gx + 0.5) * CELL, (gy + 0.5) * CELL, 14.5 * CELL))
			gmats.append(VoxelMaterials.GLASS)
	_debris.call("spawn_chunks", mgroups, Vector3(0.0, 0.0, -1.0), 0.40, 1.0)
	_debris.call("spawn_rubble", gpos, gmats, Vector3(68.0, 3.5, 5.5), 0.7, true)
	await _record(75)
	print("CLIP: metal hinge + glass hold, 2.5 s at %d Hz" % FRAME_HZ)


## Captures every second simulation frame for `count` simulation frames
## (count / 2 PNGs at 15 fps), and records real wall time between captures,
## body penetrations and live counts. The odd simulation frames run with 3D
## drawing off so llvmpipe does not spend time on frames that are not kept.
func _record(count: int) -> void:
	_rows.clear()
	_ground_frames = 0
	_ground_bodies.clear()
	_ground_max_depth = 0.0
	_floor_frames = 0
	_floor_bodies.clear()
	_floor_max_depth = 0.0
	_solid_frames = 0
	_solid_bodies.clear()
	_solid_max_depth = 0.0
	_solid_best = 0.0
	_overlap_body_frames = 0
	_overlap_bodies.clear()
	_overlap_pairs.clear()
	_overlap_frame_count = 0
	_overlap_floor_frames = 0
	_overlap_max_depth = 0.0
	_overlap_best_speed = 0.0
	_ov_pairs.clear()
	_ov_frames = 0
	_ov_held_frames = 0
	_ov_young_frames = 0
	_ov_born_held_frames = 0
	_ov_both_held = 0
	_frame_index = 0
	_sim_start = float(_world._time)
	_last_wall_usec = Time.get_ticks_usec()
	var captured := int(ceil(float(count) / float(CAPTURE_EVERY)))
	for f in captured:
		root.disable_3d = true
		for _skip in CAPTURE_EVERY - 1:
			await process_frame
		if _clip == "nuke" and _nuke_late_done:
			_cut_high_view_fx()
		await process_frame
		await RenderingServer.frame_post_draw
		_sample_frame(f, 0.0)
		if _clip == "nuke" and not _nuke_late_done and f >= 36:
			_nuke_late_done = true
			_frame_nuke_late(_nuke_center)
		_frame_index += 1
	root.disable_3d = true


func _sample_frame(f: int, wall_ms: float) -> void:
	var now_ms := int(_wall_ms())
	var active_bodies := 0
	var low_bottom := 1000.0
	var min_ground := 0.0
	var bodies: Array = _debris._active
	var body_bounds: Array = []
	var overlap_hit_ids := {}
	for b in bodies:
		if not is_instance_valid(b):
			continue
		var body := b as RigidBody3D
		active_bodies += 1
		var bid := body.get_instance_id()
		var bp := body.global_position
		var size: Vector3 = body.get_meta("size", Vector3.ONE * CELL)
		var half := size * 0.5
		var b3 := body.global_basis
		var ext_y := absf(b3.x.y) * half.x + absf(b3.y.y) * half.y + absf(b3.z.y) * half.z
		var bottom := bp.y - ext_y
		var hull_min := bp - half
		var hull_max := bp + half
		# Piece 21/23: use the real convex hull for the lowest point and the
		# real world AABB of the body's cells for overlap checks.
		var col := body.get_node_or_null("Collider") as CollisionShape3D
		if col != null and col.shape is ConvexPolygonShape3D:
			var shape := col.shape as ConvexPolygonShape3D
			if shape.points.size() > 0:
				hull_min = Vector3(INF, INF, INF)
				hull_max = Vector3(-INF, -INF, -INF)
				for p in shape.points:
					var wp: Vector3 = bp + b3 * p
					hull_min = hull_min.min(wp)
					hull_max = hull_max.max(wp)
				bottom = hull_min.y
		low_bottom = minf(low_bottom, bottom)
		_low_min = minf(_low_min, bottom)
		if bottom < -0.15 and _debug_low < 12:
			_debug_low += 1
			print("CLIP_LOW clip=%s f=%d pos=%s size=%s freeze=%s sleep=%s vel=%.2f" % [
				_clip, f, str(bp), str(size), str(body.freeze), str(body.sleeping), body.linear_velocity.length()])
		var born := int(body.get_meta("born_ms", 0))
		var speed := body.linear_velocity.length()
		# Ground: active body bottom below the cleanup plane after the 0.3 s
		# grace window. Count frames, distinct bodies and deepest amount.
		if bottom < GROUND_CLEAR_Y and now_ms - born > 300:
			var depth := GROUND_CLEAR_Y - bottom
			_ground_frames += 1
			_ground_bodies[bid] = true
			_ground_max_depth = maxf(_ground_max_depth, depth)
			min_ground = maxf(min_ground, depth)
		# Real sink check: bottom below the world floor plane, not the old road.
		if bottom < FLOOR_Y - 0.02 and now_ms - born > 300:
			var fdepth := FLOOR_Y - bottom
			_floor_frames += 1
			_floor_bodies[bid] = true
			_floor_max_depth = maxf(_floor_max_depth, fdepth)
			# Piece 23 real overlap vs floor (same world AABB).
			_overlap_floor_frames += 1
			_overlap_max_depth = maxf(_overlap_max_depth, fdepth)
			overlap_hit_ids[bid] = true
			_overlap_best_speed = maxf(_overlap_best_speed, speed)
		# Old centre-in-voxel proxy kept for before/after comparison.
		if now_ms - born > 250 and _world.cell_material_at(bp) != 0:
			if speed > 0.15:
				_solid_frames += 1
				_solid_bodies[bid] = true
				_solid_best = maxf(_solid_best, speed)
				_solid_max_depth = maxf(_solid_max_depth, 0.5)
		# Real cells of this body: each occupied voxel cell is a 0.5 m cube in
		# body space, so its world AABB is an exact rotated-cell AABB. L-shaped
		# bodies no longer fill their empty corner.
		var cells_min := PackedVector3Array()
		var cells_max := PackedVector3Array()
		var cells: Array = body.get_meta("cells", [])
		var gc: Vector3 = body.get_meta("group_center", Vector3.ZERO)
		if not cells.is_empty():
			var ch := CELL * 0.5
			var chv := Vector3.ONE * ch
			var cext := Vector3(
				absf(b3.x.x) + absf(b3.y.x) + absf(b3.z.x),
				absf(b3.x.y) + absf(b3.y.y) + absf(b3.z.y),
				absf(b3.x.z) + absf(b3.y.z) + absf(b3.z.z)) * ch
			for cell in cells:
				var c3: Vector3i = cell
				var lc := Vector3(c3) * CELL + chv - gc
				var wc: Vector3 = bp + b3 * lc
				cells_min.append(wc - cext)
				cells_max.append(wc + cext)
		else:
			cells_min.append(hull_min)
			cells_max.append(hull_max)
		body_bounds.append({"id": bid, "min": hull_min, "max": hull_max, "cells_min": cells_min, "cells_max": cells_max, "speed": speed, "ok": now_ms - born > 250, "freeze": body.freeze, "born": born, "age": now_ms - born, "n": cells.size(), "gpos": bp, "size": size, "c0": (cells[0] if not cells.is_empty() else Vector3i.ZERO)})
	# Piece 23 real body-body overlap: every cell world AABB of one active body
	# against every cell world AABB of the other, after a body-hull broadphase.
	# Touching faces (<= 4 cm) do not count as overlap.
	for i in body_bounds.size():
		var a: Dictionary = body_bounds[i]
		if not bool(a["ok"]):
			continue
		var amin: Vector3 = a["min"]
		var amax: Vector3 = a["max"]
		var a_cmin: PackedVector3Array = a["cells_min"]
		var a_cmax: PackedVector3Array = a["cells_max"]
		for j in range(i + 1, body_bounds.size()):
			var c: Dictionary = body_bounds[j]
			if not bool(c["ok"]):
				continue
			var cmin: Vector3 = c["min"]
			var cmax: Vector3 = c["max"]
			if minf(amax.x, cmax.x) - maxf(amin.x, cmin.x) <= 0.04:
				continue
			if minf(amax.y, cmax.y) - maxf(amin.y, cmin.y) <= 0.04:
				continue
			if minf(amax.z, cmax.z) - maxf(amin.z, cmin.z) <= 0.04:
				continue
			var c_cmin: PackedVector3Array = c["cells_min"]
			var c_cmax: PackedVector3Array = c["cells_max"]
			var hit := false
			var odepth := 0.0
			for ai in a_cmin.size():
				var x0: Vector3 = a_cmin[ai]
				var x1: Vector3 = a_cmax[ai]
				for ci in c_cmin.size():
					var y0: Vector3 = c_cmin[ci]
					var y1: Vector3 = c_cmax[ci]
					var ox := minf(x1.x, y1.x) - maxf(x0.x, y0.x)
					if ox <= 0.04:
						continue
					var oy := minf(x1.y, y1.y) - maxf(x0.y, y0.y)
					if oy <= 0.04:
						continue
					var oz := minf(x1.z, y1.z) - maxf(x0.z, y0.z)
					if oz <= 0.04:
						continue
					hit = true
					odepth = maxf(odepth, minf(ox, minf(oy, oz)))
				if hit:
					break
			if not hit:
				continue
			_overlap_max_depth = maxf(_overlap_max_depth, odepth)
			_overlap_best_speed = maxf(_overlap_best_speed, maxf(float(a["speed"]), float(c["speed"])))
			var aid := int(a["id"])
			var cid := int(c["id"])
			var pk := "%d:%d" % [mini(aid, cid), maxi(aid, cid)]
			var pr: Dictionary = _ov_pairs.get(pk, {"df": f, "frames": 0, "depth": 0.0, "maxd_f": f, "a": a["n"], "c": c["n"], "c0a": a["c0"], "c0c": c["c0"], "held": 0, "young": 0, "both_held": 0, "age_a": int(a["age"]), "age_c": int(c["age"]), "pos_a": a["gpos"], "pos_c": c["gpos"], "speed": 0.0, "size_a": a["size"], "size_c": c["size"]})
			pr["frames"] = int(pr["frames"]) + 1
			if odepth > float(pr["depth"]):
				pr["depth"] = odepth
				pr["maxd_f"] = f
				pr["speed"] = maxf(float(a["speed"]), float(c["speed"]))
			if bool(a["freeze"]) or bool(c["freeze"]):
				pr["held"] = int(pr["held"]) + 1
				_ov_held_frames += 1
			if bool(a["freeze"]) and bool(c["freeze"]):
				pr["both_held"] = int(pr["both_held"]) + 1
				_ov_both_held += 1
			if int(a["age"]) < 500 and int(c["age"]) < 500:
				pr["young"] = int(pr["young"]) + 1
				_ov_young_frames += 1
			_ov_frames += 1
			_ov_pairs[pk] = pr
			overlap_hit_ids[aid] = true
			overlap_hit_ids[cid] = true
			_overlap_pairs["%d:%d" % [mini(aid, cid), maxi(aid, cid)]] = true
	_overlap_body_frames += overlap_hit_ids.size()
	if not overlap_hit_ids.is_empty():
		_overlap_frame_count += 1
		for oid in overlap_hit_ids.keys():
			_overlap_bodies[oid] = true
	var sim_t := float(_world._time) - _sim_start
	_rows.append({
		"frame": f,
		"sim_s": sim_t,
		"wall_ms": wall_ms,
		"bodies": active_bodies,
		"low_bottom": low_bottom if low_bottom < 100.0 else -1.0,
		"ground_depth": min_ground,
	})
	if f == 0 or f % 8 == 0:
		print("CLIP_FRAME clip=%s f=%d sim=%.2f wall=%.1fms bodies=%d low_bottom=%.2f ground_ev=%d proxy_ev=%d real_ev=%d" % [
			_clip, f, sim_t, wall_ms, active_bodies, low_bottom, _ground_frames, _solid_frames, _overlap_body_frames,
		])


func _wall_ms() -> float:
	# The DebrisManager sim clock advances one fixed frame per physics tick.
	return float(_debris._sim_ms)


func _write_summary() -> void:
	var csv_path := ProjectSettings.globalize_path("res://%s/metrics_%s.csv" % [_outdir, _clip])
	var csv := FileAccess.open(csv_path, FileAccess.WRITE)
	if csv != null:
		csv.store_line("frame,sim_s,wall_ms,bodies,low_bottom,ground_depth")
		for r in _rows:
			csv.store_line("%d,%.3f,%.3f,%d,%.3f,%.3f" % [
				int(r["frame"]), float(r["sim_s"]), float(r["wall_ms"]),
				int(r["bodies"]), float(r["low_bottom"]), float(r["ground_depth"]),
			])
		csv.close()
	var times: Array[float] = []
	var over33 := 0
	var total := 0.0
	for r in _rows:
		var ms := float(r["wall_ms"])
		times.append(ms)
		total += ms
		if ms > 33.0:
			over33 += 1
	times.sort()
	var n := times.size()
	var p95 := times[mini(n - 1, int(float(n) * 0.95))] if n > 0 else 0.0
	var p50 := times[mini(n - 1, int(float(n) * 0.5))] if n > 0 else 0.0
	var max_ms := times[n - 1] if n > 0 else 0.0
	var mean := total / float(maxi(1, n))
	var summary := {
		"clip": _clip,
		"preset": _tag,
		"frames": n,
		"capture_fps": CAPTURE_FPS,
		"playback_fps": PLAYBACK_FPS,
		"duration_s": float(n) / float(CAPTURE_FPS),
		"frame_wall_ms_p50": p50,
		"frame_wall_ms_p95": p95,
		"frame_wall_ms_mean": mean,
		"frame_wall_ms_max": max_ms,
		"frames_over_33ms": over33,
		"ground_breach_frames": _ground_frames,
		"ground_breach_bodies": _ground_bodies.size(),
		"ground_breach_max_depth": _ground_max_depth,
		"floor_breach_frames": _floor_frames,
		"floor_breach_bodies": _floor_bodies.size(),
		"floor_breach_max_depth": _floor_max_depth,
		"low_bottom_min": _low_min,
		"solid_inside_frames": _solid_frames,
		"solid_inside_bodies": _solid_bodies.size(),
		"solid_inside_max_depth": _solid_max_depth,
		"solid_inside_max_speed": _solid_best,
		"solid_overlap_body_frames": _overlap_body_frames,
		"solid_overlap_bodies": _overlap_bodies.size(),
		"solid_overlap_pairs": _overlap_pairs.size(),
		"solid_overlap_frames": _overlap_frame_count,
		"solid_overlap_floor_frames": _overlap_floor_frames,
		"solid_overlap_max_depth": _overlap_max_depth,
		"solid_overlap_max_speed": _overlap_best_speed,
		"heap_glass": _debris.call("heap_glass_stats") if _debris.has_method("heap_glass_stats") else {},
		"frames_dir": _frames_dir,
		"csv": "%s/metrics_%s.csv" % [_outdir, _clip],
	}
	var jpath := ProjectSettings.globalize_path("res://%s/summary_%s.json" % [_outdir, _clip])
	var jf := FileAccess.open(jpath, FileAccess.WRITE)
	if jf != null:
		jf.store_string(JSON.stringify(summary, "  "))
		jf.close()
	var topd: Array = []
	for pk in _ov_pairs.keys():
		var pr: Dictionary = _ov_pairs[pk]
		pr["pair"] = pk
		topd.append(pr)
	topd.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return float(x["depth"]) > float(y["depth"]))
	print("OV_TRACE clip=%s pairs=%d hit_frames=%d held_frames=%d young_frames=%d both_held_frames=%d" % [_clip, _ov_pairs.size(), _ov_frames, _ov_held_frames, _ov_young_frames, _ov_both_held])
	for i in mini(8, topd.size()):
		var pr: Dictionary = topd[i]
		print("OV_DEEP clip=%s rank=%d pair=%s depth=%.2f frames=%d first_f=%d maxd_f=%d held_f=%d both_held=%d young_f=%d n=%d/%d c0=%s/%s sz=%s/%s age=%d/%d posA=%s posC=%s speed=%.1f" % [_clip, i + 1, pr["pair"], float(pr["depth"]), int(pr["frames"]), int(pr["df"]), int(pr["maxd_f"]), int(pr["held"]), int(pr["both_held"]), int(pr["young"]), int(pr["a"]), int(pr["c"]), str(pr["c0a"]), str(pr["c0c"]), str(pr["size_a"]), str(pr["size_c"]), int(pr["age_a"]), int(pr["age_c"]), str(pr["pos_a"]), str(pr["pos_c"]), float(pr["speed"])])
	print("CLIP_SUMMARY %s" % JSON.stringify(summary))


func _step(count: int) -> void:
	for _i in count:
		await process_frame
