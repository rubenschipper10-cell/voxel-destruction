extends SceneTree

## Debug: why cells count as unsupported at load. Prints the first cells with
## material, hang, load above and the number of holding sides.

var _main: Node
var _t := 0.0
var _done := false


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	current_scene = _main


func _process(delta: float) -> bool:
	_t += delta
	if _done or _t < 0.5:
		return false
	_done = true
	var world := _main.get_node("VoxelWorld") as VoxelWorld
	var shown := 0
	var total := 0
	for gz in VoxelWorld.WORLD_CELLS.z:
		for gy in VoxelWorld.WORLD_CELLS.y:
			for gx in VoxelWorld.WORLD_CELLS.x:
				var mat := world.cell_material(gx, gy, gz)
				if mat == 0:
					continue
				if world.is_supported_cell(gx, gy, gz):
					continue
				total += 1
				if shown < 24:
					shown += 1
					var hang := world.support_at_cell(gx, gy, gz)
					var load := 0
					for y in range(gy + 1, VoxelWorld.WORLD_CELLS.y):
						if world.cell_material(gx, y, gz) != 0:
							load += 1
					var sides := 0
					for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
						if world.cell_material(gx + d.x, gy, gz + d.y) != 0 and world.support_at_cell(gx + d.x, gy, gz + d.y) < hang:
							sides += 1
					print("unsupported mat=%s cell=%s hang=%d load=%d sides=%d" % [
						VoxelMaterials.material_name(mat), Vector3i(gx, gy, gz), hang, load, sides,
					])
	print("SUPPORT_DEBUG: unsupported=%d" % total)
	quit(0)
	return false
