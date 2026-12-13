class_name CollapseManager
extends Node

## Watches every destroyed region, recomputes the support map there and turns
## cells that lost their support into falling pieces. A cut does not fall at
## once: the part above sags for 0.2 to 0.6 s, drops grit, leans towards the
## hole and rumbles, then goes. Only a few small boxes run per frame, so a full
## collapse cannot freeze the game. The worst pass is timed for the report.

const MAX_CELLS_PER_PASS := 120
const MAX_PASSES_PER_FRAME := 1
const FRAME_BUDGET_USEC := 4000
const QUEUE_LIMIT := 300
const SPLIT := Vector3(3.0, 2.0, 3.0) # 6 x 4 x 6 cells

const SAG_MIN := 0.20
const SAG_MAX := 0.60
const LEAN_HOLD := 0.30
const MAX_DRIPS_PER_FRAME := 2

var world: VoxelWorld
var debris: Node

var _queue: Array[Dictionary] = []
var _worst_usec := 0
var _total_fallen := 0
var _dust_cooldown := 0.0
var _drip_tick := 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	add_to_group("collapse_manager")
	_rng.randomize()
	world = get_tree().get_first_node_in_group("voxel_world") as VoxelWorld
	debris = get_tree().get_first_node_in_group("debris_manager")
	if world != null:
		world.region_destroyed.connect(_on_region_destroyed)


func _on_region_destroyed(box: AABB) -> void:
	if box.size.length_squared() < 0.0001:
		return
	var hole := box.get_center()
	for part in _split(box):
		if _queue.size() < QUEUE_LIMIT:
			_queue.append(_item(part, hole, _sag_time(part)))


func _item(box: AABB, hole: Vector3, wait: float) -> Dictionary:
	return {
		"box": box,
		"t": wait,
		"lean": _lean_dir(box, hole),
		"creaked": false,
		"dripped": 0.0,
	}


## A big part sags longer, and never longer than 0.6 s.
func _sag_time(box: AABB) -> float:
	var size := clampf(box.size.length() / 6.0, 0.0, 1.0)
	return clampf(SAG_MIN + SAG_MAX * 0.5 * size + _rng.randf_range(-0.05, 0.12), SAG_MIN, SAG_MAX)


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
	if world == null or debris == null:
		return
	_dust_cooldown = maxf(0.0, _dust_cooldown - delta)
	_drip_tick += delta
	var frame_start := Time.get_ticks_usec()
	var released := 0
	var index := 0
	while index < _queue.size():
		var item: Dictionary = _queue[index]
		item["t"] = float(item["t"]) - delta
		if float(item["t"]) > 0.0:
			index += 1
			continue
		if released >= MAX_PASSES_PER_FRAME or Time.get_ticks_usec() - frame_start > FRAME_BUDGET_USEC:
			break
		_queue.remove_at(index)
		_release(item)
		released += 1
	# Grit keeps dropping while the part still hangs there.
	if _drip_tick >= 0.08 and not _queue.is_empty():
		_drip_tick = 0.0
		_drip()


func _drip() -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return
	var drips := 0
	for item in _queue:
		if drips >= MAX_DRIPS_PER_FRAME:
			break
		var box: AABB = item["box"]
		var wait := float(item["t"])
		if wait <= 0.0 or _rng.randf() > 0.35:
			continue
		var p := Vector3(
			_rng.randf_range(box.position.x, box.position.x + box.size.x),
			box.position.y + _rng.randf_range(0.0, 0.5),
			_rng.randf_range(box.position.z, box.position.z + box.size.z)
		)
		FXUtil.grit(scene, p, 5)
		drips += 1
		if not bool(item["creaked"]):
			item["creaked"] = true
			Sfx.play("creak", box.get_center(), -7.0, _rng.randf_range(0.8, 1.1))
			_shake(0.08, p)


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
	debris.call("spawn_chunks", result["groups"], lean_dir, LEAN_HOLD)
	var taken: AABB = result["box"]
	var center := taken.get_center()
	if count >= 25:
		Sfx.play("collapse", center, -3.0 + minf(float(count) * 0.02, 5.0), 0.9)
		_shake(clampf(0.12 + float(count) * 0.003, 0.0, 0.5), center)
	if count >= 45 and _dust_cooldown <= 0.0:
		_dust_cooldown = 0.35
		BlastFX.spawn_dust_cloud(get_tree().current_scene, center, 0.7 + float(count) * 0.004)
	# Keep looking around the whole affected area, and let it grow, so the rest
	# of the structure above the break is found too.
	var next := _grow(box.merge(taken), 4.0)
	for part in _split(next):
		if _queue.size() < QUEUE_LIMIT:
			var follow := _item(part, center, 0.06 if count < 40 else 0.14)
			_queue.push_front(follow)


## A collapse rumble is felt only nearby. The player cuts it with the setting.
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
	_dust_cooldown = 0.0
	_drip_tick = 0.0


func worst_frame_ms() -> float:
	return float(_worst_usec) / 1000.0


func total_fallen() -> int:
	return _total_fallen


func pending() -> int:
	return _queue.size()
