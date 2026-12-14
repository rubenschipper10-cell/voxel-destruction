extends SceneTree

## Headless check for the staged crack model and the solid rubble heap.
## Run: godot --headless --path . --script res://tools/destruction_test.gd
##
## The crack test fires twice into the same patch of road: the first hit leaves
## a cracked rim, and the second must reach further into it. The road is always
## supported, so no collapse hides the result. The heap test drops one small
## block, waits for it to merge, checks that downward rays now hit the heap
## body instead of the street, and resets to prove the heap shapes are cleared.

var _main: Node3D
var _world: VoxelWorld
var _debris: Node
var _failed := false
var _started := false


func _initialize() -> void:
	var packed: PackedScene = load("res://scenes/main.tscn")
	if packed == null:
		push_error("destruction: could not load main.tscn")
		_failed = true
		return
	_main = packed.instantiate() as Node3D
	root.add_child(_main)
	current_scene = _main
	_world = _main.get_node_or_null("VoxelWorld") as VoxelWorld
	_debris = _main.get_node_or_null("Debris")


func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true
	_run()
	return false


func _run() -> void:
	await create_timer(0.5).timeout
	if _failed or _world == null or _debris == null:
		if _world == null or _debris == null:
			push_error("destruction: main scene is missing the world or the debris")
		_finish()
		return

	var ground := _ground_at(Vector3(24.0, 8.0, 13.0))
	if ground.is_empty():
		push_error("destruction: no ground found for the crack test")
		_failed = true
		_finish()
		return
	var center: Vector3 = ground["position"] + Vector3(ground["normal"]) * -0.12
	var live_before := _world.live_cell_count()

	var first: Dictionary = _world.destroy_sphere(center, 1.0)
	await create_timer(0.15).timeout
	var first_count := int(first.get("count", 0))
	var first_max := _max_dist(first.get("positions", []), center)
	var cracked := _world.cracked_count()
	print("destruction: first hit cells=%d reach=%.2f cracked=%d" % [first_count, first_max, cracked])
	if first_count <= 0:
		push_error("destruction: the first blast removed no cells")
		_failed = true
	if cracked <= 0:
		push_error("destruction: the first blast left no cracked rim")
		_failed = true
	var damage := _max_rim_damage(first.get("positions", []))
	print("destruction: worst crack level on a solid rim cell=%d" % damage)
	if damage < 1:
		push_error("destruction: no solid rim cell carries a crack")
		_failed = true

	var second: Dictionary = _world.destroy_sphere(center, 1.0)
	await create_timer(0.15).timeout
	var second_count := int(second.get("count", 0))
	var second_max := _max_dist(second.get("positions", []), center)
	print("destruction: second hit cells=%d reach=%.2f cracked=%d" % [second_count, second_max, _world.cracked_count()])
	if second_count <= 0:
		push_error("destruction: the second blast removed no cells")
		_failed = true
	if second_max <= first_max + 0.01:
		push_error("destruction: the cracked rim did not reach further (%.2f -> %.2f)" % [first_max, second_max])
		_failed = true

	_main.call("reset_map")
	await create_timer(0.4).timeout
	var live_after := _world.live_cell_count()
	print("destruction: reset cracks=%d live=%d (before %d)" % [_world.cracked_count(), live_after, live_before])
	if _world.cracked_count() != 0:
		push_error("destruction: RESET MAP did not clear the cracks")
		_failed = true
	if live_after != live_before:
		push_error("destruction: RESET MAP did not bring every cell back")
		_failed = true

	var heap_ground := _ground_at(Vector3(30.0, 8.0, 24.0))
	if heap_ground.is_empty():
		push_error("destruction: no ground found for the heap test")
		_failed = true
		_finish()
		return
	var cell := VoxelWorld.CELL
	var base := Vector3i(
		int(floor(float(heap_ground["position"].x) / cell)),
		int(floor(float(heap_ground["position"].y) / cell)),
		int(floor(float(heap_ground["position"].z) / cell))
	)
	var cells: Array[Vector3i] = []
	for dz in 2:
		for dy in 2:
			for dx in 2:
				cells.append(Vector3i(base.x + dx, base.y + 4 + dy, base.z + dz))
	var size := Vector3(2.0, 2.0, 2.0) * cell
	var block_center := Vector3(base) * cell + Vector3(0.0, 4.0 * cell, 0.0) + size * 0.5
	var group := {
		"cells": cells,
		"material": VoxelMaterials.CONCRETE,
		"count": cells.size(),
		"size": size,
		"center": block_center,
	}
	_debris.call("spawn_chunks", [group], Vector3.ZERO, 0.0)
	var waited := 0.0
	while waited < 8.0 and int(_debris.call("merged_count")) <= 0:
		await create_timer(0.25).timeout
		waited += 0.25
	var merged := int(_debris.call("merged_count"))
	var shapes := int(_debris.call("heap_shapes"))
	var heap := _debris.get_node_or_null("RubbleHeap")
	var heap_hits := 0
	if heap != null:
		for ox in [-0.4, 0.0, 0.4]:
			for oz in [-0.4, 0.0, 0.4]:
				var probe := _ray_down(block_center + Vector3(ox, 0.0, oz), 6.0)
				if not probe.is_empty() and probe.get("collider") == heap:
					heap_hits += 1
	print("destruction: heap merged=%d shapes=%d ray_hits=%d after %.2fs" % [merged, shapes, heap_hits, waited])
	if merged <= 0:
		push_error("destruction: the test block never settled into the heap")
		_failed = true
	if shapes <= 0:
		push_error("destruction: the resting heap has no collider")
		_failed = true
	if heap_hits <= 0:
		push_error("destruction: a probe through the heap hit the street, not the heap")
		_failed = true

	_main.call("reset_map")
	await create_timer(0.4).timeout
	var shapes_after := int(_debris.call("heap_shapes"))
	print("destruction: heap shapes after reset=%d" % shapes_after)
	if shapes_after != 0:
		push_error("destruction: RESET MAP did not clear the heap colliders")
		_failed = true
	_finish()


func _ground_at(from: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(from, from - Vector3.UP * 20.0, 1)
	return _main.get_world_3d().direct_space_state.intersect_ray(query)


func _ray_down(from: Vector3, distance: float) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(from, from - Vector3.UP * distance, 1)
	return _main.get_world_3d().direct_space_state.intersect_ray(query)


func _max_dist(positions: Array, center: Vector3) -> float:
	var best := 0.0
	for p in positions:
		var v: Vector3 = p
		best = maxf(best, v.distance_to(center))
	return best


## Looks at the six neighbours of the removed cells for the highest crack on a
## cell that is still solid. Air keeps no crack.
func _max_rim_damage(positions: Array) -> int:
	var best := 0
	for p in positions:
		var v: Vector3 = p
		var cell := Vector3i(
			int(floor(v.x / VoxelWorld.CELL)),
			int(floor(v.y / VoxelWorld.CELL)),
			int(floor(v.z / VoxelWorld.CELL))
		)
		for d in VoxelWorld.NEIGHBOURS:
			var gx: int = cell.x + d.x
			var gy: int = cell.y + d.y
			var gz: int = cell.z + d.z
			if _world.cell_material(gx, gy, gz) == 0:
				continue
			best = maxi(best, _world.damage_at_cell(gx, gy, gz))
	return best


func _finish() -> void:
	if _failed:
		print("DESTRUCTION_RESULT: FAIL")
		quit(1)
	else:
		print("DESTRUCTION_RESULT: OK")
		quit(0)
