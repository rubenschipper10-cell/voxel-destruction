class_name CollapseManager
extends Node

## Watches every destroyed region, recomputes the support map there and turns
## cells that lost their support into falling pieces at once. A cut fails the
## structure above it in the same frame: there is no sag timer and no queue
## wait. The pass is bounded per frame, so a full tower cannot lock the game.
## Follow-up parts are found and released in the same budget, so a collapse
## runs outward instead of trickling in over seconds.

const MAX_CELLS_PER_PASS := 140
const MAX_RELEASES_PER_FRAME := 8
const FRAME_BUDGET_USEC := 2000
const QUEUE_LIMIT := 400
const SPLIT := Vector3(3.0, 2.0, 3.0) # 6 x 4 x 6 cells
const FOLLOW_GROW := 2.0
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
var _rng := RandomNumberGenerator.new()
var _releases := 0
var _defer := false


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
	var part: AABB = _staged.pop_front()
	var started := Time.get_ticks_usec()
	var result := world.collapse_box(part, 300)
	_worst_usec = maxi(_worst_usec, Time.get_ticks_usec() - started)
	var count := int(result["cells"])
	if count <= 0:
		return
	debris.call("spawn_chunks", result["groups"], _staged_lean, 0.0)
	if _staged_announced:
		return
	_staged_announced = true
	Sfx.play("collapse", _staged_centre, 3.0, 0.9)
	_shake(0.45, _staged_centre)
	BlastFX.spawn_dust_cloud(get_tree().current_scene, _staged_centre, 1.6)
	BlastFX.spawn_settle_dust(get_tree().current_scene, _staged_centre, 1.5)


func _on_region_destroyed(box: AABB) -> void:
	if box.size.length_squared() < 0.0001:
		return
	var hole := box.get_center()
	# Always scan a little above the cut. A thin ceiling or wall cut can have no
	# cells of its own, and the cells that must fail are just outside that box.
	for part in _split(_grow(box, 1.5)):
		if _queue.size() < QUEUE_LIMIT:
			_queue.append(_item(part, hole))
	# The cut has already happened. A blast flushes now, so the fall starts in
	# the same frame. A chain hit from a falling piece defers one tick: it runs
	# inside the debris physics step and must not pay for the whole collapse.
	if _defer:
		_defer = false
	else:
		_flush()


func _item(box: AABB, hole: Vector3) -> Dictionary:
	return {"box": box, "lean": _lean_dir(box, hole)}


## A wall above a hole leans out over the street: use the thin axis of the box.
func _lean_dir(box: AABB, hole: Vector3) -> Vector3:
	var c := box.get_center()
	var dir := Vector3(c.x - hole.x, 0.0, c.z - hole.z)
	if dir.length_squared() > 0.25:
		return dir.normalized()
	if box.size.x <= box.size.z:
		return Vector3(1.0 if _rng.randf() < 0.5 else -1.0, 0.0, 0.0)
	return Vector3(0.0, 0.0, 1.0 if _rng.randf() < 0.5 else -1.0)


func _process(delta: float) -> void:
	_dust_cooldown = maxf(0.0, _dust_cooldown - delta)
	# One staged slice gets the frame, with a short gap between slices so the
	# pieces land in groups instead of one big physics step. The region queue
	# waits until the wide support pass is done, so the two cannot add up.
	if not _staged.is_empty():
		_staged_gap -= delta
		if _staged_gap <= 0.0:
			_staged_step()
			_staged_gap = 0.10
		return
	if _queue.is_empty():
		return
	_flush()


## Releases every ready part inside one frame budget. A release can find more
## parts above it; those go to the front and are released in the same budget.
func _flush() -> void:
	if world == null or debris == null:
		return
	var started := Time.get_ticks_usec()
	_releases = 0
	while not _queue.is_empty() and _releases < MAX_RELEASES_PER_FRAME:
		if Time.get_ticks_usec() - started > FRAME_BUDGET_USEC:
			break
		var item: Dictionary = _queue.pop_front()
		_releases += 1
		_release(item)


func _release(item: Dictionary) -> void:
	var box: AABB = item["box"]
	var started := Time.get_ticks_usec()
	var result := world.collapse_box(box, MAX_CELLS_PER_PASS)
	var used := Time.get_ticks_usec() - started
	_worst_usec = maxi(_worst_usec, used)
	var count: int = int(result["cells"])
	if count <= 0:
		return
	_total_fallen += count
	var lean_dir: Vector3 = item["lean"]
	# No hold: the piece gets gravity and its lean on the same frame.
	debris.call("spawn_chunks", result["groups"], lean_dir, 0.0)
	var taken: AABB = result["box"]
	var center := taken.get_center()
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
		if _queue.size() < QUEUE_LIMIT:
			_queue.push_front(_item(part, center))
			added += 1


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


func clear() -> void:
	_queue.clear()
	_staged.clear()
	_defer = false
	_dust_cooldown = 0.0
	_releases = 0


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
