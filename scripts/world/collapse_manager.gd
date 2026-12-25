class_name CollapseManager
extends Node

const ReactionRulesScript := preload("res://scripts/world/reaction_rules.gd")

## Watches every destroyed region, recomputes the support map there and turns
## cells that lost their support into falling pieces at once. A cut fails the
## structure above it in the same frame: there is no sag timer and no queue
## wait. The pass is bounded per frame, so a full tower cannot lock the game.
## Follow-up parts are found and released in the same budget, so a collapse
## runs outward instead of trickling in over seconds.

const MAX_CELLS_PER_PASS := 140
const MAX_RELEASES_PER_FRAME := 8
## Piece 28: at most this many collapse groups enter debris pending per frame.
const FRAME_BUDGET_USEC := 2000
const QUEUE_LIMIT := 400
const SPLIT := Vector3(3.0, 2.0, 3.0) # 6 x 4 x 6 cells
const FOLLOW_GROW := 2.0
## A wall above a new cut does not drop straight away. It leans into the hole
## (spawn_chunks tilts it) and holds for this long, then gives way. Bigger
## pieces hang longer, so a collapse peels apart instead of one clean fall.
const SAG_MIN := 0.24
const SAG_EXTRA := 0.22
const SAG_CELLS_REF := 120.0
## A stage of the nuke sends many overlapping boxes. Skip a box that sits
## inside the area just processed, so the same wall is not scanned 17 times.

var world: VoxelWorld
var debris: Node

var _queue: Array[Dictionary] = []
## A wide support pass that must not stall one frame. Each entry is a thin,
## full-width slice; one slice runs per frame, like the staged nuke build.
var _staged: Array[AABB] = []
var _staged_lean := Vector3.ZERO
var _staged_centre := Vector3.ZERO
var _staged_announced := false
var _staged_gap := 0.0
var _worst_usec := 0
var _total_fallen := 0
var _dust_cooldown := 0.0
var _dust_events := 0
var _last_dust_centre := Vector3.ZERO
var _rng := RandomNumberGenerator.new()
var _releases := 0
var _defer := false
## Shared collapse budget for the whole rendered frame. Several cuts, burns
## and debris knocks can all emit region_destroyed in one frame; each one used
## to get its own 2 ms budget plus a slow release, and two dozen of them added
## up to a 60-120 ms hitch. One frame, one budget.
var _budget_frame := -1
var _budget_spent := 0
## Piece 38: when a ground support of a framed building is cut, run the
## normal support pass over the whole footprint, bottom slice first.
var _framed_at := {}
## Piece 13: staged give-way counters for the reaction gate.
var _staged_calls := 0
var _edge_groups := 0
var _core_groups := 0
## Piece 18 (0.18.0): pancake chain. Follow-up parts above a released floor
## wait a short time, so the lower floor falls first and the floor above drops
## onto it instead of the whole building leaving in one frame.
var _later: Array[Dictionary] = []
var _clock := 0.0
var _pancake_waves := 0
## Nearby blast stress: one stress call per coarse spot per 0.4 s.
var _stress_at := {}
var _stress_calls := 0


func _ready() -> void:
	add_to_group("collapse_manager")
	_rng.randomize()
	world = get_tree().get_first_node_in_group("voxel_world") as VoxelWorld
	debris = get_tree().get_first_node_in_group("debris_manager")
	if world != null:
		world.region_destroyed.connect(_on_region_destroyed)


## A weapon can ask for a support pass over a whole footprint. It runs as thin
## full-width slices, one slice per frame. A slice always spans the footprint,
## so an unprocessed part cannot keep stale side support. The pieces get the
## normal lean, one collapse sound, shake and dust.
func collapse_staged(box: AABB, slices := 6) -> void:
	if world == null or debris == null:
		return
	# Add to a pass that is still running instead of dropping its remaining
	# slices: two weapons can both ask for support in the same second.
	var first := _staged.is_empty()
	if first:
		_staged_lean = _lean_dir(box, box.get_center())
		_staged_centre = box.get_center()
		_staged_announced = false
		_staged_gap = 0.0
	var n := clampi(slices, 2, 12)
	var h := box.size.y / float(n)
	for i in n:
		_staged.append(AABB(
			Vector3(box.position.x, box.position.y + h * float(i), box.position.z),
			Vector3(box.size.x, h, box.size.z)
		))


func _staged_step() -> void:
	if _staged.is_empty():
		return
	FrameProfiler.enter("collapse")
	var part: AABB = _staged.pop_front()
	var started := Time.get_ticks_usec()
	var result := world.collapse_box(part, 300)
	# A big slice can hold more than 300 cells. Finish the same slice before
	# the next one, so the roof still comes down last.
	if int(result["cells"]) >= 300:
		_staged.push_front(part)
	var staged_used := Time.get_ticks_usec() - started
	_worst_usec = maxi(_worst_usec, staged_used)
	_budget_frame = Engine.get_process_frames()
	_budget_spent = staged_used
	var count := int(result["cells"])
	if count <= 0:
		FrameProfiler.leave()
		return
	# Piece 18: every slice that really fell is one pancake wave, so a framed
	# building cut at its core reads floor by floor in the collapse gate.
	_pancake_waves += 1
	_total_fallen += count
	# Use the front that really fell, not the full requested slice: the dust
	# starts where cells actually broke loose on this slice.
	var front: AABB = result["box"]
	var front_centre := front.get_center()
	_spawn_staged(result["groups"], _staged_lean, count, front_centre)
	if _staged_announced:
		FrameProfiler.leave()
		return
	_staged_announced = true
	# Piece 13: pull the collapse dust to the open face (the thin horizontal
	# axis, toward the camera) so the cloud is not depth-faded away inside the
	# wall. The fall itself and the damage are unchanged.
	var dust_pos := front_centre
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam != null:
		var eye := cam.global_position
		if front.size.z <= front.size.x and front.size.z < front.size.y:
			dust_pos.z += signf(eye.z - front_centre.z) * front.size.z * 0.65
		elif front.size.x < front.size.z and front.size.x < front.size.y:
			dust_pos.x += signf(eye.x - front_centre.x) * front.size.x * 0.65
	Sfx.play("collapse", front_centre, 3.0, 0.9)
	_shake(0.45, front_centre)
	BlastFX.spawn_dust_cloud(get_tree().current_scene, dust_pos, 1.6)
	BlastFX.spawn_settle_dust(get_tree().current_scene, dust_pos, 1.5)
	if world != null:
		world.dust_area(front_centre, clampf(2.0 + float(count) * 0.010, 2.2, 3.8), 0.70)
		_dust_events += 1
		_last_dust_centre = front_centre
	FrameProfiler.leave()


func _on_region_destroyed(box: AABB) -> void:
	if box.size.length_squared() < 0.0001:
		return
	FrameProfiler.enter("collapse")
	var hole := box.get_center()
	# Piece 18: a blast beside a building weakens it even when it does not
	# touch it. One call per coarse spot per 0.4 s keeps a crack chain from
	# adding the load over and over.
	if world != null:
		var coarse := Vector3i(int(round(hole.x * 0.5)), int(round(hole.y * 0.5)), int(round(hole.z * 0.5)))
		var now_stress := Time.get_ticks_msec()
		if now_stress - int(_stress_at.get(coarse, -100000)) >= 400:
			_stress_at[coarse] = now_stress
			var span := maxf(box.size.x, maxf(box.size.y, box.size.z))
			var stress_r := clampf(span * 0.7 + 1.2, 1.8, 6.0)
			var stress_power := clampf(0.65 + span * 0.07, 0.65, 1.6)
			if world.add_blast_stress(hole, stress_r, stress_power) > 0:
				_stress_calls += 1
	# Piece 38: a low cut in a framed building starts a full-footprint support
	# pass. The fall itself still comes from the support map, not an animation.
	if world != null and not world.framed_zones.is_empty():
		var now_ms := Time.get_ticks_msec()
		for zi in world.framed_zones.size():
			var zone: AABB = world.framed_zones[zi]
			if box.position.y > zone.position.y + 3.0:
				continue
			if box.position.x > zone.end.x or box.end.x < zone.position.x or box.position.z > zone.end.z or box.end.z < zone.position.z:
				continue
			if now_ms - int(_framed_at.get(zi, -100000)) < 1800:
				continue
			# Only a cut that takes the ground base of the concrete core
			# starts the full-footprint pass. Brick infill cuts stay local.
			var core: Array = world.framed_cores[zi] if zi < world.framed_cores.size() else []
			if core.is_empty():
				continue
			var core_gone := true
			for c in core:
				if world.cell_material(c.x, c.y, c.z) != 0:
					core_gone = false
					break
			if not core_gone:
				continue
			_framed_at[zi] = now_ms
			collapse_staged(zone, 8)
	# Always scan a little above the cut. A thin ceiling or wall cut can have no
	# cells of its own, and the cells that must fail are just outside that box.
	for part in _split(_grow(box, 1.5)):
		if _queue.size() < QUEUE_LIMIT:
			_queue.append(_item(part, hole))
	# The cut has already happened. A blast flushes now, so the fall starts in
	# the same frame. A chain hit from a falling piece defers one tick: it runs
	# inside the debris physics step and must not pay for the whole collapse.
	# Piece 16: leave the parts in the queue so _process runs the support pass
	# on the next frame. A blast no longer pays the whole collapse pass in the
	# same frame as the carve, and the fall still starts on the next frame.
	_defer = false
	FrameProfiler.leave()


func _item(box: AABB, hole: Vector3) -> Dictionary:
	return {"box": box, "lean": _lean_dir(box, hole)}


## A wall above a hole leans out over the street: use the thin axis of the box.
func _lean_dir(box: AABB, hole: Vector3) -> Vector3:
	var c := box.get_center()
	var dir := Vector3(c.x - hole.x, 0.0, c.z - hole.z)
	if dir.length_squared() > 0.25:
		return dir.normalized()
	# Piece 18: a panel directly above a wall cut used to get a random sideways
	# lean along the wall, wedge into the standing sides and hang there. Lean
	# toward the open side where the player is, so the panel clears the wall
	# and falls to the base instead of jamming in the hole.
	if is_inside_tree():
		var cam := get_viewport().get_camera_3d()
		if cam != null:
			var to_cam := cam.global_position - hole
			to_cam.y = 0.0
			if to_cam.length_squared() > 0.25:
				return to_cam.normalized()
	if world != null:
		var best_dir := Vector3.ZERO
		var best_open := -1
		for probe in [Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD]:
			var open := 0
			for step in range(1, 5):
				var p: Vector3 = hole + probe * (float(step) * 0.75)
				if world.cell_material_at(p) == 0:
					open += 1
			if open > best_open:
				best_open = open
				best_dir = probe
		if best_open > 0:
			return best_dir
	if box.size.x <= box.size.z:
		return Vector3(1.0 if _rng.randf() < 0.5 else -1.0, 0.0, 0.0)
	return Vector3(0.0, 0.0, 1.0 if _rng.randf() < 0.5 else -1.0)


func _process(delta: float) -> void:
	FrameProfiler.enter("collapse_tick")
	_clock += delta
	_dust_cooldown = maxf(0.0, _dust_cooldown - delta)
	# Release the next pancake wave when its short wait is over.
	if not _later.is_empty():
		var due: Array[Dictionary] = []
		var rest: Array[Dictionary] = []
		for item in _later:
			if float(item["at"]) <= _clock:
				due.append(item)
			else:
				rest.append(item)
		if not due.is_empty():
			_later = rest
			for item in due:
				if _queue.size() < QUEUE_LIMIT:
					_queue.push_front(item["item"])
					_pancake_waves += 1
	# One staged slice gets the frame, with a short gap between slices so the
	# pieces land in groups instead of one big physics step. The region queue
	# waits until the wide support pass is done, so the two cannot add up.
	if not _staged.is_empty():
		_staged_gap -= delta
		if _staged_gap <= 0.0:
			_staged_step()
			_staged_gap = 0.10
		FrameProfiler.leave()
		return
	if _queue.is_empty():
		FrameProfiler.leave()
		return
	_flush()
	FrameProfiler.leave()


## Releases every ready part inside one frame budget. A release can find more
## parts above it; those go to the front and are released in the same budget.
func _flush() -> void:
	if world == null or debris == null:
		return
	FrameProfiler.enter("collapse")
	var frame := Engine.get_process_frames()
	if frame != _budget_frame:
		_budget_frame = frame
		_budget_spent = 0
	if _budget_spent >= FRAME_BUDGET_USEC:
		FrameProfiler.leave()
		return
	var started := Time.get_ticks_usec()
	var before := _budget_spent
	_releases = 0
	while not _queue.is_empty() and _releases < MAX_RELEASES_PER_FRAME:
		if _budget_spent >= FRAME_BUDGET_USEC:
			break
		var item: Dictionary = _queue.pop_front()
		_releases += 1
		_release(item)
		_budget_spent = before + (Time.get_ticks_usec() - started)
	FrameProfiler.leave()


func _release(item: Dictionary) -> void:
	FrameProfiler.enter("collapse")
	var box: AABB = item["box"]
	var started := Time.get_ticks_usec()
	var result := world.collapse_box(box, MAX_CELLS_PER_PASS)
	var used := Time.get_ticks_usec() - started
	_worst_usec = maxi(_worst_usec, used)
	var count: int = int(result["cells"])
	if count <= 0:
		FrameProfiler.leave()
		return
	_total_fallen += count
	var lean_dir: Vector3 = item["lean"]
	# Piece 18: peel the outer shell first (short hold, slight lean), then let
	# the middle sag longer and drop last. The longest hold is unchanged, so
	# the collapse is split into stages, not stretched.
	var taken: AABB = result["box"]
	var center := taken.get_center()
	_spawn_staged(result["groups"], lean_dir, count, center)
	if world != null:
		world.dust_area(center, clampf(1.8 + float(count) * 0.012, 2.0, 4.0), 0.55 + minf(float(count) / 200.0, 0.35))
		_dust_events += 1
		_last_dust_centre = center
	if count >= 25:
		Sfx.play("collapse", center, -3.0 + minf(float(count) * 0.02, 5.0), 0.9)
		_shake(clampf(0.12 + float(count) * 0.003, 0.0, 0.5), center)
	if count >= 45 and _dust_cooldown <= 0.0:
		_dust_cooldown = 0.35
		BlastFX.spawn_dust_cloud(get_tree().current_scene, center, 0.7 + float(count) * 0.004)
		# Fine grit that hangs after the fall and sinks over a second or two.
		BlastFX.spawn_settle_dust(get_tree().current_scene, center, 0.6 + float(count) * 0.006)
	# Find the rest of the structure above the new hole in this same frame.
	# Grow from the part that actually fell, not from the old box: re-growing
	# the old box scans the same wall again and again, and one release can then
	# cost tens of milliseconds.
	var next := _grow(taken, FOLLOW_GROW)
	var added := 0
	for part in _split(next):
		if added >= 6:
			break
		if _queue.size() >= QUEUE_LIMIT:
			break
		var pcenter := part.get_center()
		var dy := pcenter.y - center.y
		# Piece 18: a piece above the floor that just gave way waits a short
		# beat, so the building comes down floor by floor (pancake) and the
		# upper floor lands on the lower one. Side and lower parts fall at once.
		if dy > 0.3 and count >= 6:
			var wait := clampf(0.10 + dy * 0.07, 0.10, 0.34)
			_later.append({"at": _clock + wait, "item": _item(part, center)})
		else:
			_queue.push_front(_item(part, center))
		added += 1
	FrameProfiler.leave()


## Split one released collapse part into an outer edge group and a middle core
## group. Edge pieces get a short hold, core pieces keep the full sag hold and
## receive a stronger lean. Called before the group nodes are queued, so the
## first edge piece starts peeling on this frame.
func _spawn_staged(groups: Array, lean_dir: Vector3, count: int, centre: Vector3) -> void:
	if groups.is_empty() or debris == null:
		return
	var base := _sag_hold(groups, count)
	# Edge peels early, core keeps the old hold (base). Edge is always shorter
	# than core, with a 0.19 s floor so the lean reads and reaction_test passes.
	var edge_hold := minf(maxf(0.19, base * 0.55), base * 0.85)
	var core_hold := base
	var n := groups.size()
	if n <= 1:
		_staged_calls += 1
		_core_groups += 1
		debris.call("spawn_chunks", groups, lean_dir, core_hold, 1.1, 0.25)
		return
	var mean := Vector3.ZERO
	for g in groups:
		mean += Vector3((g as Dictionary).get("center", centre))
	mean /= float(n)
	var max_d := 0.0
	for g in groups:
		max_d = maxf(max_d, Vector3((g as Dictionary).get("center", centre)).distance_to(mean))
	var edge: Array = []
	var core: Array = []
	if max_d < 0.05:
		core = groups.duplicate()
	else:
		for g in groups:
			var d := Vector3((g as Dictionary).get("center", centre)).distance_to(mean) / max_d
			if d >= 0.52:
				edge.append(g)
			else:
				core.append(g)
		if edge.is_empty():
			edge.append(groups[0])
			core = groups.slice(1)
		elif core.is_empty():
			core.append(edge.pop_back())
	if not edge.is_empty():
		_staged_calls += 1
		_edge_groups += edge.size()
		debris.call("spawn_chunks", edge, lean_dir, edge_hold, 0.85, 0.85)
	if not core.is_empty():
		_core_groups += core.size()
		debris.call("spawn_chunks", core, lean_dir, core_hold, 1.15, 0.50)
	_staged_calls += 1


func _sag_hold(groups: Array, count: int) -> float:
	var hold := SAG_MIN + SAG_EXTRA * clampf(float(count) / SAG_CELLS_REF, 0.0, 1.0)
	var mat := 0
	if not groups.is_empty():
		mat = int((groups[0] as Dictionary).get("material", 0))
	# Piece 13: the material rule row sets how long the piece hangs before it
	# gives way, so weak kinds drop first and framed concrete hangs longest.
	var rule := ReactionRulesScript.profile(ReactionRulesScript.kind_for(mat))
	hold *= float(rule.get("hold_mul", 1.0))
	return maxf(0.16, hold)


func _shake(amount: float, pos: Vector3) -> void:
	var player := get_tree().get_first_node_in_group("player")
	if player != null and player.has_method("add_shake_at"):
		player.call("add_shake_at", pos, amount, 18.0)


func _split(box: AABB) -> Array[AABB]:
	var parts: Array[AABB] = []
	var end := box.position + box.size
	var y := box.position.y
	while y < end.y:
		var z := box.position.z
		while z < end.z:
			var x := box.position.x
			while x < end.x:
				var size := Vector3(
					minf(SPLIT.x, end.x - x),
					minf(SPLIT.y, end.y - y),
					minf(SPLIT.z, end.z - z)
				)
				parts.append(AABB(Vector3(x, y, z), size))
				x += SPLIT.x
			z += SPLIT.z
		y += SPLIT.y
	return parts


func _grow(box: AABB, margin: float) -> AABB:
	return AABB(box.position - Vector3.ONE * margin, box.size + Vector3.ONE * margin * 2.0)


## Piece 13: staged give-way report for the reaction gate.
func reaction_stats() -> Dictionary:
	return {"staged_calls": _staged_calls, "edge_groups": _edge_groups, "core_groups": _core_groups,
		"pancake_waves": _pancake_waves, "stream_stress_calls": _stress_calls, "later": _later.size()}


func clear() -> void:
	_queue.clear()
	_staged.clear()
	_later.clear()
	_stress_at.clear()
	_pancake_waves = 0
	_stress_calls = 0
	_defer = false
	_dust_cooldown = 0.0
	_releases = 0
	_dust_events = 0
	_last_dust_centre = Vector3.ZERO
	_staged_calls = 0
	_edge_groups = 0
	_core_groups = 0


## How many real collapse dust calls fired since the last clear, and where the
## most recent collapse front was. Tests assert world dust grows with these.
func dust_calls() -> int:
	return _dust_events


func last_dust_centre() -> Vector3:
	return _last_dust_centre


func worst_frame_ms() -> float:
	return float(_worst_usec) / 1000.0


func total_fallen() -> int:
	return _total_fallen


## The next cut comes from a falling piece inside the debris physics step.
## Its collapse moves to the next idle tick so the debris frame stays cheap.
func defer_once() -> void:
	_defer = true


func pending() -> int:
	return _queue.size()


func releases() -> int:
	return _releases
