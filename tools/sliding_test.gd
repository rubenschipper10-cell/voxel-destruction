extends SceneTree

## Headless contact check: one loose cell on the flat north road gets the same
## push (8 m/s forward) for each material. It must come to rest, and it must
## not slide too far. Run:
## godot --headless --path . --script res://tools/sliding_test.gd

const SPEED := 8.0
## Cell (120, 2, 6): centre (60.25, 1.25, 3.25), on the clear north road.
const LAUNCH_CELL := Vector3i(120, 2, 6)
## Material, name, and the longest slide allowed at an 8 m/s push. The tuned
## Jolt contact values land at 1.38-2.35 m; these limits leave a small margin.
const MATERIALS := [
	[VoxelMaterials.CONCRETE, "concrete", 1.50],
	[VoxelMaterials.BRICK, "brick", 1.50],
	[VoxelMaterials.WOOD, "wood", 1.70],
	[VoxelMaterials.GLASS, "glass", 2.55],
	[VoxelMaterials.METAL, "metal", 1.90],
	[VoxelMaterials.ASPHALT, "asphalt", 1.50],
]

var _main: Node3D
var _debris: Node
var _failed := false
var _started := false


func _initialize() -> void:
	var packed: PackedScene = load("res://scenes/main.tscn")
	if packed == null:
		push_error("slide: could not load main.tscn")
		_failed = true
		return
	_main = packed.instantiate() as Node3D
	root.add_child(_main)
	current_scene = _main
	_debris = _main.get_node_or_null("Debris")


func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true
	_run()
	return false


func _run() -> void:
	await create_timer(0.5).timeout
	if _failed or _debris == null:
		if _debris == null:
			push_error("slide: the main scene has no Debris node")
		quit(1)
		return
	_main.call("reset_map")
	await create_timer(0.25).timeout

	for entry in MATERIALS:
		var mat: int = entry[0]
		var label: String = entry[1]
		var limit: float = entry[2]
		_debris.call("reset_all")
		await physics_frame
		await physics_frame
		_debris.call("spawn_chunks", [_group([LAUNCH_CELL], mat)])
		await physics_frame
		var body := _only_body()
		if body == null:
			push_error("slide: %s did not spawn a body" % label)
			_failed = true
			continue
		body.linear_velocity = Vector3.ZERO
		body.angular_velocity = Vector3.ZERO
		body.sleeping = false
		var start_x := body.global_position.x
		body.apply_central_impulse(Vector3.RIGHT * body.mass * SPEED)
		var elapsed := 0.0
		var calm := 0.0
		var last_x := start_x
		var peak_x := start_x
		var last_speed := SPEED
		var rest_time := -1.0
		while elapsed < 6.0:
			await physics_frame
			elapsed += 1.0 / 60.0
			if not is_instance_valid(body):
				break
			if not bool(body.get_meta("active", false)):
				break
			var p := body.global_position
			last_x = p.x
			peak_x = maxf(peak_x, p.x)
			last_speed = body.linear_velocity.length()
			var settled := bool(body.get_meta("settled", false))
			var still := settled or (body.sleeping and last_speed < 0.08) or last_speed < 0.08
			if still:
				calm += 1.0 / 60.0
				if rest_time < 0.0:
					rest_time = elapsed
				if calm >= 0.35:
					break
			else:
				calm = 0.0
				rest_time = -1.0
		var distance := peak_x - start_x
		print("SLIDE %s distance=%.3f m rest_time=%.2f s final_speed=%.3f" % [
			label, distance, rest_time if rest_time >= 0.0 else elapsed, last_speed,
		])
		if rest_time < 0.0:
			push_error("slide: %s never came to rest in 6 s" % label)
			_failed = true
		if distance > limit:
			push_error("slide: %s slid %.2f m, over the %.2f m limit" % [label, distance, limit])
			_failed = true
	_debris.call("reset_all")
	print("SLIDE_RESULT: %s" % ("OK" if not _failed else "FAIL"))
	quit(1 if _failed else 0)


func _only_body() -> RigidBody3D:
	var active: Array = _debris.get("_active")
	for item in active:
		var body := item as RigidBody3D
		if body != null and is_instance_valid(body) and bool(body.get_meta("active", false)):
			return body
	return null


func _group(cells: Array[Vector3i], mat: int) -> Dictionary:
	var lo: Vector3i = cells[0]
	var hi: Vector3i = cells[0]
	for c in cells:
		lo = Vector3i(mini(lo.x, c.x), mini(lo.y, c.y), mini(lo.z, c.z))
		hi = Vector3i(maxi(hi.x, c.x), maxi(hi.y, c.y), maxi(hi.z, c.z))
	var size := Vector3(hi - lo + Vector3i.ONE) * 0.5
	var center := Vector3(lo) * 0.5 + size * 0.5
	return {
		"cells": cells,
		"material": mat,
		"count": cells.size(),
		"size": size,
		"center": center,
	}
