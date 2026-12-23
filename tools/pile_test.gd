extends SceneTree

const PileMetrics = preload("res://scripts/world/pile_metrics.gd")

## Piece 18 pile test. Measures two real rubble piles:
##   1. a wall collapse at a rocket-like cut at the wall base;
##   2. a rocket fired into that old, settled pile.
## Reports pile height at the centre and edge, slope angle, moving bodies at
## 2 s and 4 s, drift between 3.5 s and 4.0 s, pieces below the ground, and
## the body recycle counters (fell/stuck) since the last reset_map.
## Run: godot --headless --path . --script res://tools/pile_test.gd [-- --scenario wall|rocket|all]

const WALL_FROM := Vector3(14.5, 1.6, 9.0)
const WALL_DIR := Vector3(0.0, 0.0, 30.0)
const CUT_RADIUS := 2.6
const CUT_Y := 3.4
const WALL_RADIUS := 4.0
const PILE_RADIUS := 3.5

var _main: Node
var _player: CharacterBody3D
var _weapons: Node3D
var _world: VoxelWorld
var _debris: Node
var _collapse: Node
var _scenario := "all"
var _failed := false
var _started := false


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		if String(args[i]) == "--scenario" and i + 1 < args.size():
			_scenario = String(args[i + 1]).to_lower()
			i += 2
			continue
		i += 1
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	current_scene = _main
	Engine.max_physics_steps_per_frame = 8


func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true
	_run()
	return false


func _run() -> void:
	await create_timer(0.5).timeout
	_player = _main.get_node("Player") as CharacterBody3D
	_weapons = _player.get_node("Head/Camera/Weapons") as Node3D
	_world = _main.get_node("VoxelWorld") as VoxelWorld
	_debris = _main.get_node("Debris")
	_collapse = _main.get_node("Collapse")
	GameSettings.shake = 0
	if _scenario == "wall" or _scenario == "all":
		await _run_wall()
	if _scenario == "rocket" or _scenario == "all":
		await _run_rocket()
	print("PILE_RESULT: %s" % ("FAIL" if _failed else "OK"))
	quit(1 if _failed else 0)


func _wall_hit() -> Dictionary:
	var space := _player.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(WALL_FROM, WALL_FROM + WALL_DIR, 1)
	var hit: Dictionary = space.intersect_ray(query)
	if hit.is_empty():
		push_error("pile: wall ray missed")
		_failed = true
		return {"point": Vector3(14.5, 1.4, 15.5)}
	return hit


func _wall_setup() -> Vector3:
	_main.call("reset_map")
	await create_timer(0.35).timeout
	var hit := _wall_hit()
	var point: Vector3 = hit.get("position", Vector3(14.5, 1.4, 15.5))
	var out_dir := WALL_FROM - point
	out_dir.y = 0.0
	out_dir = out_dir.normalized() if out_dir.length_squared() > 0.001 else Vector3(0.0, 0.0, -1.0)
	var anchor := Vector3(point.x, 1.0, point.z) + out_dir * 0.6
	_world.destroy_sphere(Vector3(point.x, CUT_Y, point.z + 0.15), CUT_RADIUS)
	return anchor


func _run_wall() -> void:
	# Same stance as tools/p18_capture.gd so the test and the look frames use
	# the same camera-side lean direction.
	_player.global_position = Vector3(14.5, 1.3, 9.0)
	_player.velocity = Vector3.ZERO
	_player.rotation = Vector3.ZERO
	_player.set("_pitch", 0.0)
	var anchor := await _wall_setup()
	await create_timer(2.0).timeout
	var m2 := PileMetrics.measure(_debris, anchor, WALL_RADIUS)
	var mv2 := PileMetrics.moving(_debris)
	print(PileMetrics.line("wall_2s", m2, mv2))
	await create_timer(1.5).timeout
	var snap := PileMetrics.snapshot(_debris)
	await create_timer(0.5).timeout
	var m4 := PileMetrics.measure(_debris, anchor, WALL_RADIUS)
	var mv4 := PileMetrics.moving(_debris)
	var drift := PileMetrics.drift(snap, _debris)
	print(PileMetrics.line("wall_4s", m4, mv4, " drift_4s=%.4f live=%d merged=%d heap_shapes=%d fell=%d stuck=%d" % [
		drift, int(_debris.call("live_count")), int(_debris.call("merged_count")), int(_debris.call("heap_shapes")),
		int(_debris.call("fell_released_count")), int(_debris.call("stuck_released_count")),
	]))
	if int(mv4["moving"]) > 0 or drift > 0.01:
		push_error("pile: wall pile is not still at 4 s (moving=%d drift=%.3f)" % [int(mv4["moving"]), drift])
		_failed = true
	if int(m4["below"]) > 0:
		push_error("pile: %d wall pile cells are below the ground plane" % int(m4["below"]))
		_failed = true


func _aim_at(target: Vector3) -> void:
	await process_frame
	var cam := _player.get_node("Head/Camera") as Camera3D
	var eye := cam.global_position
	var dir := target - eye
	var horiz := sqrt(dir.x * dir.x + dir.z * dir.z)
	_player.rotation = Vector3(0.0, atan2(-dir.x, -dir.z), 0.0)
	_player.set("_pitch", atan2(dir.y, maxf(horiz, 0.1)))
	await process_frame
	await process_frame


func _run_rocket() -> void:
	var anchor0 := await _wall_setup()
	await create_timer(4.5).timeout
	var old_cells := PileMetrics.cells(_debris)
	var anchor := PileMetrics.centroid(old_cells)
	if Vector2(anchor.x - anchor0.x, anchor.z - anchor0.z).length() < 0.5:
		anchor = anchor0
	var old_m := PileMetrics.measure(_debris, anchor, PILE_RADIUS)
	var old_mv := PileMetrics.moving(_debris)
	print(PileMetrics.line("old_pile", old_m, old_mv, " anchor=%.2f,%.2f live=%d merged=%d" % [
		anchor.x, anchor.z, int(_debris.call("live_count")), int(_debris.call("merged_count")),
	]))
	var wake_before := int(_debris.call("woken_count")) if _debris.has_method("woken_count") else 0
	var fell0 := int(_debris.call("fell_released_count"))
	var stuck0 := int(_debris.call("stuck_released_count"))
	# This test measures the pile, not a fuel-prop chain. Hide fuel props that
	# sit on or near the rocket line so a lucky stray blast cannot add a second
	# and third shockwave to the same sample.
	var shot_from := Vector3(anchor.x, 1.3, anchor.z - 4.8)
	for node in get_nodes_in_group("prop"):
		var prop := node as PropBody
		if prop == null or not is_instance_valid(prop) or prop.dead:
			continue
		if not (prop.fuel or prop.kind == "barrel" or prop.kind == "tanker" or prop.kind == "car"):
			continue
		var pp := prop.global_position
		var ab := anchor - shot_from
		var t := clampf((pp - shot_from).dot(ab) / maxf(ab.length_squared(), 0.001), 0.0, 1.0)
		var nearest := shot_from + ab * t
		if pp.distance_to(nearest) < 2.0 or pp.distance_to(anchor) < 6.5:
			prop.kill_for_map()
	_player.global_position = shot_from
	_player.velocity = Vector3.ZERO
	_player.rotation = Vector3(0.0, PI, 0.0)
	await create_timer(0.2).timeout
	await _aim_at(anchor + Vector3(0.0, 0.8, 0.0))
	_weapons.call("set_active", 1)
	await create_timer(0.3).timeout
	await _aim_at(anchor + Vector3(0.0, 0.8, 0.0))
	_weapons.call("fire")
	# Wait for the rocket shell to explode (it frees itself after the blast).
	var guard := 0
	while guard < 120 and _projectiles_alive():
		await create_timer(0.02).timeout
		guard += 1
	await create_timer(2.0).timeout
	var m2 := PileMetrics.measure(_debris, anchor, PILE_RADIUS)
	var mv2 := PileMetrics.moving(_debris)
	var wake_after := int(_debris.call("woken_count")) if _debris.has_method("woken_count") else 0
	print(PileMetrics.line("rocket_2s", m2, mv2, " woken=%d live=%d merged=%d" % [
		wake_after - wake_before, int(_debris.call("live_count")), int(_debris.call("merged_count")),
	]))
	await create_timer(1.5).timeout
	var snap := PileMetrics.snapshot(_debris)
	await create_timer(0.5).timeout
	var m4 := PileMetrics.measure(_debris, anchor, PILE_RADIUS)
	var mv4 := PileMetrics.moving(_debris)
	var drift := PileMetrics.drift(snap, _debris)
	var wake_final := int(_debris.call("woken_count")) if _debris.has_method("woken_count") else 0
	print(PileMetrics.line("rocket_4s", m4, mv4, " drift_4s=%.4f woken=%d live=%d merged=%d heap_shapes=%d fell=%d stuck=%d" % [
		drift, wake_final - wake_before, int(_debris.call("live_count")),
		int(_debris.call("merged_count")), int(_debris.call("heap_shapes")),
		int(_debris.call("fell_released_count")) - fell0, int(_debris.call("stuck_released_count")) - stuck0,
	]))
	if int(mv4["moving"]) > 0 or drift > 0.01:
		push_error("pile: rocket pile is not still at 4 s (moving=%d drift=%.3f)" % [int(mv4["moving"]), drift])
		_failed = true
	if int(m4["below"]) > 0:
		push_error("pile: %d rocket pile cells are below the ground plane" % int(m4["below"]))
		_failed = true
	if wake_final - wake_before <= 0:
		push_error("pile: the rocket did not wake any merged pile piece")
		_failed = true


func _projectiles_alive() -> bool:
	for node in get_nodes_in_group("reset_clear"):
		if node is VoxelProjectile:
			return true
	return false
