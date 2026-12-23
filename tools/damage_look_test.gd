extends SceneTree

## Headless check for the piece 7 damage look:
##   - fresh break faces are the exact exposed cell faces looking into a
##     removed cell (6-bit face mask), material looks differ, and the raw
##     freshness fades slightly with age (dust settling),
##   - cracks sit on real cracked cells, grow with the crack front and stay
##     after rubble lands,
##   - a rocket on a brick wall leaves soft scorch on exposed surfaces that
##     stays after the smoke is gone,
##   - a blast on the road leaves wet asphalt only on exposed road cells,
##   - collapse dust film lands on real exposed surfaces,
##   - rubble pieces vary in turn, scale and colour; undersides are darker;
##     collapse pieces carry a dust film,
##   - fire chars wood brown, then black, then crumbles with ash,
##   - scorch, wet road and dust reach scale with LOW / MEDIUM / HIGH / ULTRA,
##   - RESET MAP clears every look state and leaves no extra world nodes.
## Run: godot --headless --path . --script res://tools/damage_look_test.gd

const PRESET_NAMES := ["LOW", "MEDIUM", "HIGH", "ULTRA"]
const BARRELS := [
	Vector3(40.0, 0.55, 12.0), Vector3(40.9, 0.55, 12.8),
	Vector3(42.0, 0.55, 12.2), Vector3(54.0, 0.55, 13.2),
]

var _main: Node3D
var _world: VoxelWorld
var _debris: Node
var _fire: Node
var _failed := false
var _world_children := 0
var _live_initial := 0


func _initialize() -> void:
	var packed: PackedScene = load("res://scenes/main.tscn")
	if packed == null:
		push_error("damage_look_test: could not load main.tscn")
		_failed = true
		quit(1)
		return
	_main = packed.instantiate() as Node3D
	root.add_child(_main)
	current_scene = _main
	_run.call_deferred()


func _finish() -> void:
	if _failed:
		print("DAMAGE_LOOK_TEST: FAIL")
		quit(1)
	else:
		print("DAMAGE_LOOK_TEST: OK")
		quit(0)


func _run() -> void:
	await create_timer(0.5).timeout
	_world = _main.get_node("VoxelWorld") as VoxelWorld
	_debris = _main.get_node("Debris")
	_fire = _main.get_node("Fire")
	_world_children = _world.get_child_count()
	_live_initial = _world.live_cell_count()
	BlastFX.quality = 2

	_check_material_tables()
	await _check_wall_rocket()
	await _check_road_blast()
	await _check_dust_and_rubble()
	await _check_fire_char()
	await _check_preset_scaling()
	await _check_cleanup()
	_finish()


# --- small helpers -----------------------------------------------------------

func _reset() -> void:
	_main.call("reset_map")
	await create_timer(0.25).timeout


func _count_fx(kind: String) -> int:
	var c := 0
	for node in get_nodes_in_group("transient_fx"):
		if node.has_meta("fx_kind") and String(node.get_meta("fx_kind")) == kind:
			c += 1
	return c


func _transient_count() -> int:
	var c := 0
	for node in get_nodes_in_group("transient_fx"):
		if is_instance_valid(node) and not node.is_queued_for_deletion():
			c += 1
	return c


func _wait_look_jobs(timeout := 8.0) -> float:
	var t := 0.0
	while t < timeout and _world.pending_look_jobs() > 0:
		await create_timer(0.1).timeout
		t += 0.1
	return t


func _ground_at(x: float, z: float) -> Vector3:
	var from := Vector3(x, 12.0, z)
	var query := PhysicsRayQueryParameters3D.create(from, from - Vector3.UP * 16.0, 1)
	var hit := _main.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return Vector3.ZERO
	return hit["position"]


func _cell_of(p: Vector3) -> Vector3i:
	return Vector3i(int(floor(p.x / VoxelWorld.CELL)), int(floor(p.y / VoxelWorld.CELL)), int(floor(p.z / VoxelWorld.CELL)))


func _cell_center(c: Vector3i) -> Vector3:
	return Vector3((float(c.x) + 0.5) * VoxelWorld.CELL, (float(c.y) + 0.5) * VoxelWorld.CELL, (float(c.z) + 0.5) * VoxelWorld.CELL)


func _exposed(c: Vector3i) -> bool:
	for d in VoxelWorld.NEIGHBOURS:
		var dv: Vector3i = d
		if _world.cell_material(c.x + dv.x, c.y + dv.y, c.z + dv.z) == 0:
			return true
	return false


## Snapshot of which cells were solid before a hit, so the raw face check can
## prove no raw bit points into a cell that was already air (an outside halo).
func _solid_cells_around(center: Vector3, radius: float) -> Dictionary:
	var out := {}
	var g0 := int(floor((center.x - radius) / VoxelWorld.CELL))
	var g1 := int(ceil((center.x + radius) / VoxelWorld.CELL))
	var h0 := int(floor((center.y - radius) / VoxelWorld.CELL))
	var h1 := int(ceil((center.y + radius) / VoxelWorld.CELL))
	var z0 := int(floor((center.z - radius) / VoxelWorld.CELL))
	var z1 := int(ceil((center.z + radius) / VoxelWorld.CELL))
	var r2 := radius * radius
	for gz in range(z0, z1 + 1):
		for gy in range(h0, h1 + 1):
			for gx in range(g0, g1 + 1):
				var p := Vector3((float(gx) + 0.5) * VoxelWorld.CELL, (float(gy) + 0.5) * VoxelWorld.CELL, (float(gz) + 0.5) * VoxelWorld.CELL)
				if p.distance_squared_to(center) <= r2 and _world.cell_material(gx, gy, gz) != 0:
					out[Vector3i(gx, gy, gz)] = true
	return out


## Scans the real cells in a world sphere and returns those whose look state
## key reaches thresh. Used to prove marks sit on real solid, exposed cells.
func _look_cells(center: Vector3, radius: float, key: String, thresh := 1) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var half := VoxelWorld.CELL * 0.5
	var gx0 := int(floor((center.x - radius) / VoxelWorld.CELL))
	var gx1 := int(ceil((center.x + radius) / VoxelWorld.CELL))
	var gy0 := int(floor((center.y - radius) / VoxelWorld.CELL))
	var gy1 := int(ceil((center.y + radius) / VoxelWorld.CELL))
	var gz0 := int(floor((center.z - radius) / VoxelWorld.CELL))
	var gz1 := int(ceil((center.z + radius) / VoxelWorld.CELL))
	var r2 := radius * radius
	for gz in range(gz0, gz1 + 1):
		for gy in range(gy0, gy1 + 1):
			for gx in range(gx0, gx1 + 1):
				var g := Vector3i(gx, gy, gz)
				if _world.cell_material(gx, gy, gz) == 0:
					continue
				var p := Vector3((float(gx) + 0.5) * VoxelWorld.CELL, (float(gy) + 0.5) * VoxelWorld.CELL, (float(gz) + 0.5) * VoxelWorld.CELL)
				if p.distance_squared_to(center) > r2:
					continue
				var s := _world.look_state_at_cell(gx, gy, gz)
				if s.is_empty():
					continue
				if int(s.get(key, 0)) >= thresh:
					out.append({"cell": g, "state": s, "pos": p})
	return out


func _find_brick_face() -> Dictionary:
	# Brick apartment block: x cells 20..52, z cells 36..76. Use its south
	# wall z=36 (world z = 18.0), which faces the open street at -Z.
	for gy in range(5, 15):
		for gx in range(23, 50):
			if _world.cell_material(gx, gy, 35) != 0 or _world.cell_material(gx, gy, 36) != VoxelMaterials.BRICK:
				continue
			if _world.cell_material(gx - 2, gy, 36) != VoxelMaterials.BRICK or _world.cell_material(gx + 2, gy, 36) != VoxelMaterials.BRICK:
				continue
			if _world.cell_material(gx, gy + 2, 36) != VoxelMaterials.BRICK or _world.cell_material(gx, gy - 2, 36) != VoxelMaterials.BRICK:
				continue
			var face := Vector3((float(gx) + 0.5) * VoxelWorld.CELL, (float(gy) + 0.5) * VoxelWorld.CELL, 36.0 * VoxelWorld.CELL)
			return {"cell": Vector3i(gx, gy, 36), "face": face, "normal": Vector3(0.0, 0.0, -1.0)}
	return {}


func _raw_cell_near(center: Vector3, radius: float, want_mat := 0) -> Dictionary:
	var half := VoxelWorld.CELL
	var gx0 := maxi(0, int(floor((center.x - radius) / half)))
	var gx1 := mini(VoxelWorld.WORLD_CELLS.x - 1, int(ceil((center.x + radius) / half)))
	var gy0 := maxi(0, int(floor((center.y - radius) / half)))
	var gy1 := mini(VoxelWorld.WORLD_CELLS.y - 1, int(ceil((center.y + radius) / half)))
	var gz0 := maxi(0, int(floor((center.z - radius) / half)))
	var gz1 := mini(VoxelWorld.WORLD_CELLS.z - 1, int(ceil((center.z + radius) / half)))
	var r2 := radius * radius
	for gz in range(gz0, gz1 + 1):
		for gy in range(gy0, gy1 + 1):
			for gx in range(gx0, gx1 + 1):
				var p := Vector3((float(gx) + 0.5) * half, (float(gy) + 0.5) * half, (float(gz) + 0.5) * half)
				if p.distance_squared_to(center) > r2:
					continue
				var s := _world.look_state_at_cell(gx, gy, gz)
				if s.is_empty() or not bool(s.get("raw", false)):
					continue
				if want_mat != 0 and int(s.get("mat", 0)) != want_mat:
					continue
				return {"cell": Vector3i(gx, gy, gz), "state": s}
	return {}


## Compares the drawn crack level on every standing cell in a sphere with the
## real damage map. Both a missing crack and a crack on a sound cell count.
func _crack_mirror(center: Vector3, radius: float) -> Dictionary:
	var out := {"bad": 0, "damaged": 0, "drawn2": 0}
	var half := VoxelWorld.CELL
	var gx0 := maxi(0, int(floor((center.x - radius) / half)))
	var gx1 := mini(VoxelWorld.WORLD_CELLS.x - 1, int(ceil((center.x + radius) / half)))
	var gy0 := maxi(0, int(floor((center.y - radius) / half)))
	var gy1 := mini(VoxelWorld.WORLD_CELLS.y - 1, int(ceil((center.y + radius) / half)))
	var gz0 := maxi(0, int(floor((center.z - radius) / half)))
	var gz1 := mini(VoxelWorld.WORLD_CELLS.z - 1, int(ceil((center.z + radius) / half)))
	var r2 := radius * radius
	for gz in range(gz0, gz1 + 1):
		for gy in range(gy0, gy1 + 1):
			for gx in range(gx0, gx1 + 1):
				if _world.cell_material(gx, gy, gz) == 0:
					continue
				var p := Vector3((float(gx) + 0.5) * half, (float(gy) + 0.5) * half, (float(gz) + 0.5) * half)
				if p.distance_squared_to(center) > r2:
					continue
				var d := _world.damage_at_cell(gx, gy, gz)
				var c := int((_world.look_state_at_cell(gx, gy, gz) as Dictionary).get("crack", -1))
				if c != d:
					out["bad"] = int(out["bad"]) + 1
				if d > 0:
					out["damaged"] = int(out["damaged"]) + 1
				if c >= 2:
					out["drawn2"] = int(out["drawn2"]) + 1
	return out


func _find_wood_cell() -> Vector3i:
	var best := Vector3i(-1, -1, -1)
	var best_score := -1.0
	for gx in range(60, 101):
		for gz in range(8, 41):
			for gy in range(2, 23):
				if _world.cell_material(gx, gy, gz) != VoxelMaterials.WOOD:
					continue
				var c := Vector3i(gx, gy, gz)
				if not _exposed(c):
					continue
				var p := _cell_center(c)
				var nearest := 999.0
				for b in BARRELS:
					nearest = minf(nearest, p.distance_to(Vector3(b)))
				if nearest > best_score:
					best_score = nearest
					best = c
	return best


# --- 1. material tables and ageing ------------------------------------------

func _check_material_tables() -> void:
	# Raw inner colours differ clearly from the weathered outer colours.
	var raw_ok := true
	for id in range(1, VoxelMaterials.COUNT):
		var base: Color = VoxelMaterials.color_of(id)
		var rc: Color = VoxelMaterials.raw_color(id)
		var base_l := base.r * 0.3 + base.g * 0.59 + base.b * 0.11
		var raw_l := rc.r * 0.3 + rc.g * 0.59 + rc.b * 0.11
		var dist := Vector3(rc.r - base.r, rc.g - base.g, rc.b - base.b).length()
		if dist < 0.12:
			raw_ok = false
			push_error("damage_look_test: raw colour of %s is too close to the outside" % VoxelMaterials.material_name(id))
		if id in [VoxelMaterials.CONCRETE, VoxelMaterials.WOOD, VoxelMaterials.GLASS, VoxelMaterials.METAL] and raw_l <= base_l:
			raw_ok = false
			push_error("damage_look_test: raw %s is not paler than the outside" % VoxelMaterials.material_name(id))
		if id == VoxelMaterials.BRICK and not (rc.r > base.r and raw_l < 0.55):
			raw_ok = false
			push_error("damage_look_test: raw brick is not strong red")
		if id == VoxelMaterials.ASPHALT and raw_l >= base_l:
			raw_ok = false
			push_error("damage_look_test: raw asphalt is not darker")
	if not raw_ok:
		_failed = true

	# 64-step alpha code round trip: material, raw flag, crack level.
	var alpha_ok := true
	for id in range(1, VoxelMaterials.COUNT):
		for raw in [false, true]:
			for crack in [0, 1, 2]:
				var a := VoxelMaterials.alpha_of(id, raw, crack)
				# Simulate an 8 bit colour alpha, like the MultiMesh buffer.
				var byte := clampi(int(round(a * 255.0)), 0, 255)
				var dec := VoxelMaterials.decode_alpha(float(byte) / 255.0)
				if int(dec["id"]) != id or bool(dec["raw"]) != raw or int(dec["crack"]) != crack:
					alpha_ok = false
					push_error("damage_look_test: alpha round trip failed for mat=%d raw=%s crack=%d -> %s" % [id, str(raw), crack, str(dec)])
	# Custom state round trip, including the raw time * 64 + 6-bit face mask.
	for stage in [0, 1, 2]:
		var data := VoxelMaterials.state_data(12.5, 21, 0.60, 0.35, 0.42, stage)
		var sd := VoxelMaterials.decode_state(data)
		if absf(float(sd["raw_time"]) - 12.5) > 0.001 or int(sd["raw_mask"]) != 21 \
				or absf(float(sd["scorch"]) - 0.60) > 0.01 \
				or absf(float(sd["wet"]) - 0.35) > 0.01 or absf(float(sd["dust"]) - 0.42) > 0.01 or int(sd["char"]) != stage:
			alpha_ok = false
			push_error("damage_look_test: state round trip failed for stage=%d -> %s" % [stage, str(sd)])
	var late := VoxelMaterials.state_data(123.0, 63, 0.0, 0.0, 0.0, 0)
	var late_d := VoxelMaterials.decode_state(late)
	if absf(float(late_d["raw_time"]) - 123.0) > 0.01 or int(late_d["raw_mask"]) != 63:
		alpha_ok = false
		push_error("damage_look_test: late-session raw state round trip failed -> %s" % str(late_d))
	if not alpha_ok:
		_failed = true

	# Raw look fades slightly with age and never disappears.
	var f0 := VoxelMaterials.raw_freshness(0.0)
	var f10 := VoxelMaterials.raw_freshness(10.0)
	var f60 := VoxelMaterials.raw_freshness(60.0)
	var fade_ok := absf(f0 - 1.0) < 0.001 and f10 < f0 - 0.12 and f60 >= VoxelMaterials.RAW_SETTLED - 0.01 and f60 > 0.55
	if not fade_ok:
		push_error("damage_look_test: raw freshness curve is wrong (%.3f %.3f %.3f)" % [f0, f10, f60])
		_failed = true
	print("DAMAGE_LOOK_TEST tables=raw:%s alpha:%s freshness=%.2f/%.2f/%.2f" % [str(raw_ok), str(alpha_ok), f0, f10, f60])


# --- 2. brick wall rocket, cracks, scorch and 10 s persistence --------------

func _check_wall_rocket() -> void:
	BlastFX.quality = 2
	await _reset()
	var hit := _find_brick_face()
	if hit.is_empty():
		push_error("damage_look_test: no brick wall face found")
		_failed = true
		return
	var face: Vector3 = hit["face"]
	var normal: Vector3 = hit["normal"]
	var center := face - normal * 0.45
	var pre_solid := _solid_cells_around(center, 3.0)
	var result := _world.destroy_sphere(center, 1.0)
	var removed: Array = result["positions"]
	if removed.is_empty():
		push_error("damage_look_test: the brick wall rocket removed no cells")
		_failed = true
		return
	var crack0 := _world.crack_stats(face, 12.0)
	BlastFX.spawn(_main, center, "rocket", normal, VoxelMaterials.BRICK, false, face)
	await create_timer(0.10).timeout

	# Fresh faces: every standing neighbour of the hole must carry the raw bit
	# for the exact face that points into the hole. No raw bit may point into a
	# cell that was already air before the blast (no raw halo on the outside of
	# a thin wall), and every raw face must be on a solid, exposed cell.
	var raw_found := 0
	var raw_missing := 0
	var raw_bad_face := 0
	var raw_brick := 0
	var raw_sample := {}
	var raw_checked := {}
	for p in removed:
		var pv: Vector3 = p
		var c0 := _cell_of(pv)
		for k in 6:
			var dv: Vector3i = VoxelWorld.NEIGHBOURS[k]
			var n := Vector3i(c0.x + dv.x, c0.y + dv.y, c0.z + dv.z)
			var nmat := _world.cell_material(n.x, n.y, n.z)
			if nmat == 0:
				continue
			var s := _world.look_state_at_cell(n.x, n.y, n.z)
			var mask := int(s.get("raw_mask", 0))
			var hole_bit := 1 << (k ^ 1)
			if (mask & hole_bit) == 0:
				raw_missing += 1
				continue
			raw_found += 1
			if int(s.get("mat", 0)) != nmat:
				push_error("damage_look_test: a raw face lost its real material id")
				_failed = true
			if not bool(s.get("raw", false)):
				push_error("damage_look_test: raw face mask is set but the raw flag is off")
				_failed = true
			if nmat == VoxelMaterials.BRICK:
				raw_brick += 1
				if raw_sample.is_empty():
					raw_sample = {"cell": n, "state": s}
			if not raw_checked.has(n):
				raw_checked[n] = true
				if not _exposed(n):
					push_error("damage_look_test: a raw cell is buried, not an exposed break face")
					_failed = true
				for f in 6:
					if (mask & (1 << f)) == 0:
						continue
					var fd: Vector3i = VoxelWorld.NEIGHBOURS[f]
					var target := Vector3i(n.x + fd.x, n.y + fd.y, n.z + fd.z)
					if _world.cell_material(target.x, target.y, target.z) != 0 or not pre_solid.has(target):
						raw_bad_face += 1
	var fresh_before := 0.0
	if not raw_sample.is_empty():
		var rs0: Dictionary = raw_sample["state"]
		fresh_before = float(rs0.get("raw_freshness", 0.0))
	if raw_found < 6 or raw_missing > 0 or raw_brick <= 0 or raw_bad_face > 0:
		push_error("damage_look_test: fresh raw faces are wrong on the real hole border (raw=%d missing=%d brick=%d bad_face=%d)" % [raw_found, raw_missing, raw_brick, raw_bad_face])
		_failed = true

	# Cracks: wait for the tint queue, check the drawn crack level mirrors the
	# real damage on every standing cell, then let the crack fronts run and
	# check growth and survival after the rubble lands.
	await create_timer(0.35).timeout
	var st1 := _world.look_stats(face, 9.0)
	var m1 := _crack_mirror(face, 8.0)
	var mirror_bad := int(m1["bad"])
	var solid_ok := mirror_bad == 0 and int(m1["damaged"]) > 0 and int(st1["cracked"]) > 0
	await create_timer(2.6).timeout
	var st2 := _world.look_stats(face, 9.0)
	var m2 := _crack_mirror(face, 8.0)
	var crack2 := _world.crack_stats(face, 12.0)
	var mirror_after_bad := int(m2["bad"])
	var reach0 := float(crack0.get("max_distance", 0.0))
	var reach2 := float(crack2.get("max_distance", 0.0))
	var count0 := int(crack0.get("count", 0))
	var count2 := int(crack2.get("count", 0))
	var grew := count2 > count0 and reach2 > reach0 + 0.15
	if not solid_ok:
		push_error("damage_look_test: cracks are not drawn on the exact real damaged cells (damaged=%d mismatches=%d)" % [int(m1["damaged"]), mirror_bad])
		_failed = true
	if not grew or mirror_after_bad != 0 or int(st2["cracked"]) <= 0 or int(m2["damaged"]) <= 0:
		push_error("damage_look_test: cracks did not grow with the crack front (reach %.2f -> %.2f, count %d -> %d, max_level=%d, drawn=%d, mismatches=%d, events=%d)" % [
			reach0, reach2, count0, count2, int(crack2.get("max_level", 0)), int(st2["cracked"]), mirror_after_bad, _world.crack_spread_events(),
		])
		_failed = true
	var drawn_lvl2 := maxi(int(m1["drawn2"]), int(m2["drawn2"]))

	# Scorch job from the rocket: soft, irregular, only on exposed solid cells
	# near the hit face.
	var waited := await _wait_look_jobs(8.0)
	await create_timer(0.15).timeout
	var scorch_cells := _look_cells(face, 6.0, "scorch")
	var ss := _world.look_stats(face, 6.0)
	var scorch_ok := not scorch_cells.is_empty()
	var scorch_inside := 0
	for entry in scorch_cells:
		var sc: Vector3i = entry["cell"]
		var sp: Vector3 = entry["pos"]
		if not _exposed(sc) or _world.cell_material(sc.x, sc.y, sc.z) == 0:
			scorch_ok = false
			push_error("damage_look_test: scorch mark sits on a buried or empty cell at %s" % str(sc))
			break
		if sp.distance_to(face) > 3.1 * _world.look_reach_mul() + 0.65:
			scorch_inside += 1
	if scorch_inside > 0:
		scorch_ok = false
		push_error("damage_look_test: %d scorch cells are outside the hit reach" % scorch_inside)
	if not scorch_ok or int(ss["scorch_min"]) <= 0 or int(ss["scorch_min"]) >= int(ss["scorch_max"]):
		push_error("damage_look_test: scorch is not a soft irregular mark (cells=%d min=%d max=%d)" % [
			int(ss["scorch"]), int(ss["scorch_min"]), int(ss["scorch_max"]),
		])
		_failed = true
	var scorch_before := int(ss["scorch"])

	# Scorch and cracks stay after the smoke is gone (10 s), while the raw face
	# freshness has faded but is still clearly raw.
	await create_timer(10.2).timeout
	var extra := 0.0
	while extra < 3.0 and _transient_count() > 0:
		await create_timer(0.2).timeout
		extra += 0.2
	var ss10 := _world.look_stats(face, 6.0)
	var st10 := _world.look_stats(face, 3.5)
	var fresh_after := 0.0
	var age_after := 0.0
	var sample_after := _raw_cell_near(face, 6.0, VoxelMaterials.BRICK)
	if sample_after.is_empty():
		sample_after = _raw_cell_near(face, 6.0, 0)
	if not sample_after.is_empty():
		var rs10: Dictionary = sample_after["state"]
		fresh_after = float(rs10.get("raw_freshness", 0.0))
		age_after = float(rs10.get("raw_age", 0.0))
	if int(ss10["scorch"]) != scorch_before or int(ss10["scorch"]) <= 0:
		push_error("damage_look_test: scorch did not stay after the smoke (before %d, after %d)" % [scorch_before, int(ss10["scorch"])])
		_failed = true
	if int(st10["cracked"]) <= 0 or int(ss10["raw"]) <= 0:
		push_error("damage_look_test: cracks or raw faces vanished with the rubble (cracks=%d raw=%d)" % [int(st10["cracked"]), int(ss10["raw"])])
		_failed = true
	if fresh_after <= 0.0 or fresh_after >= fresh_before - 0.10 or fresh_after < VoxelMaterials.RAW_SETTLED - 0.02:
		push_error("damage_look_test: raw face did not fade slightly with age (start %.3f, 10 s %.3f, age %.2f)" % [fresh_before, fresh_after, age_after])
		_failed = true
	print("DAMAGE_LOOK_TEST wall raw=%d(brick=%d) cracks=%d/%d count=%d->%d reach=%.2f->%.2f max_lvl=%d drawn_lvl2=%d mirror_bad=%d scorch=%d(min=%d max=%d) fresh=%.2f->%.2f age=%.1f wait=%.1fs transient=%d" % [
		raw_found, raw_brick, int(st1["cracked"]), int(st2["cracked"]), count0, count2,
		reach0, reach2, int(crack2.get("max_level", 0)), drawn_lvl2, mirror_bad + mirror_after_bad,
		scorch_before, int(ss["scorch_min"]), int(ss["scorch_max"]),
		fresh_before, fresh_after, age_after, waited + 10.2 + extra, _transient_count(),
	])


# --- 3. road blast leaves wet asphalt ---------------------------------------

func _check_road_blast() -> void:
	BlastFX.quality = 2
	await _reset()
	var gp := _ground_at(30.0, 8.0)
	if gp == Vector3.ZERO:
		push_error("damage_look_test: no road surface found")
		_failed = true
		return
	var gc := _cell_of(gp - Vector3.UP * 0.05)
	var road_mat := _world.cell_material(gc.x, gc.y, gc.z)
	if road_mat != VoxelMaterials.ASPHALT:
		# Fall back to the top solid layer of the road.
		gc = _cell_of(gp + Vector3.UP * 0.05)
		road_mat = _world.cell_material(gc.x, gc.y, gc.z)
	_world.destroy_sphere(gp - Vector3.UP * 0.08, 1.0)
	BlastFX.spawn(_main, gp, "rocket", Vector3.UP, VoxelMaterials.ASPHALT, false)
	await _wait_look_jobs(8.0)
	await create_timer(0.15).timeout
	var wet_cells := _look_cells(gp, 6.0, "wet")
	var ws := _world.look_stats(gp, 6.0)
	var asphalt_only := true
	var wet_min := 255
	var wet_max := 0
	var road_layer_ok := true
	for entry in wet_cells:
		var wc: Vector3i = entry["cell"]
		var wstate: Dictionary = entry["state"]
		var wmat := _world.cell_material(wc.x, wc.y, wc.z)
		if wmat != VoxelMaterials.ASPHALT:
			asphalt_only = false
		if wc.y != VoxelWorld.GROUND_TOP or _world.cell_material(wc.x, wc.y + 1, wc.z) != 0:
			road_layer_ok = false
		var wv := int(wstate.get("wet", 0))
		wet_min = mini(wet_min, wv)
		wet_max = maxi(wet_max, wv)
	if wet_cells.is_empty() or not asphalt_only or not road_layer_ok or wet_max <= 0 or wet_min >= wet_max:
		push_error("damage_look_test: wet road mark is missing or wrong (cells=%d asphalt=%s layer=%s min=%d max=%d)" % [
			wet_cells.size(), str(asphalt_only), str(road_layer_ok), wet_min, wet_max,
		])
		_failed = true
	if int(ws["scorch"]) <= 0:
		push_error("damage_look_test: road blast left no scorch")
		_failed = true
	print("DAMAGE_LOOK_TEST road wet=%d(min=%d max=%d) asphalt_only=%s layer=%s scorch=%d" % [
		wet_cells.size(), wet_min, wet_max, str(asphalt_only), str(road_layer_ok), int(ws["scorch"]),
	])
	await _reset()
	_check_clear("road reset")


# --- 4. dust film and rubble variation --------------------------------------

func _check_dust_and_rubble() -> void:
	BlastFX.quality = 2
	await _reset()
	if not _debris.has_method("piece_color") or not _debris.has_method("spawn_chunks"):
		push_error("damage_look_test: debris layer is missing piece_color/spawn_chunks")
		_failed = true
		return
	# A heap of 200 candidate colours from the real piece colour function: the
	# tones vary in brightness and warmth, and 100 pieces never share one copy.
	var tones := {}
	var lums: Array[float] = []
	for i in 200:
		var col: Color = _debris.call("piece_color", VoxelMaterials.CONCRETE, i * 17 + 3, 0.0)
		var lum := col.r * 0.3 + col.g * 0.59 + col.b * 0.11
		lums.append(lum)
		tones[Vector3i(int(round(col.r * 255.0)), int(round(col.g * 255.0)), int(round(col.b * 255.0)))] = true
		var dec: Dictionary = _debris.call("decode_rubble_alpha", col.a)
		if int(dec["mat"]) != VoxelMaterials.CONCRETE:
			push_error("damage_look_test: rubble alpha lost the material id")
			_failed = true
			break
	lums.sort()
	var lum_spread := lums[lums.size() - 1] - lums[0]
	var dust_packed: Color = _debris.call("piece_color", VoxelMaterials.BRICK, 11, 0.75)
	var dust_dec: Dictionary = _debris.call("decode_rubble_alpha", dust_packed.a)
	if int(dust_dec["mat"]) != VoxelMaterials.BRICK or absf(float(dust_dec["dust"]) - 0.75) > 0.08:
		push_error("damage_look_test: rubble dust film is not packed right: %s" % str(dust_dec))
		_failed = true
	if tones.size() < 170 or lum_spread < 0.10:
		push_error("damage_look_test: rubble pieces read as copies (tones=%d spread=%.3f)" % [tones.size(), lum_spread])
		_failed = true
	var under_low: float = _debris.call("underside_shade", -0.9)
	var under_top: float = _debris.call("underside_shade", 0.6)
	var under_mid: float = _debris.call("underside_shade", -0.25)
	if not (under_low < under_mid and under_mid < under_top and absf(under_top - 1.0) < 0.001):
		push_error("damage_look_test: underside shade curve is wrong (%.2f %.2f %.2f)" % [under_low, under_mid, under_top])
		_failed = true

	# Real collapsed group with dust film and 100-piece variation.
	await _reset()
	var base := Vector3i(150, 10, 150)
	if _world.cell_material(base.x, base.y, base.z) != 0:
		base = Vector3i(100, 20, 100)
	var cells: Array[Vector3i] = []
	for dz in 4:
		for dy in 3:
			for dx in 2:
				cells.append(Vector3i(base.x + dx, base.y + dy, base.z + dz))
	var size := Vector3(2.0, 3.0, 4.0) * VoxelWorld.CELL
	var centre := Vector3(float(base.x) * VoxelWorld.CELL, float(base.y) * VoxelWorld.CELL, float(base.z) * VoxelWorld.CELL) + size * 0.5
	var group := {
		"cells": cells, "material": VoxelMaterials.CONCRETE, "count": cells.size(),
		"size": size, "center": centre,
	}
	_debris.set("record_pieces", true)
	_debris.call("spawn_chunks", [group], Vector3(1.0, 0.0, 0.0), 0.20)
	await create_timer(0.12).timeout
	var pieces: Array = _debris.call("body_pieces")
	var turns := {}
	var scales := {}
	var dust_meta := 0.0
	for node in _debris.get_children():
		if node is RigidBody3D and node.has_meta("dust_film"):
			dust_meta = maxf(dust_meta, float(node.get_meta("dust_film")))
	for xf in pieces:
		var t: Transform3D = xf
		var q := t.basis.get_rotation_quaternion()
		turns[Vector3i(int(round(q.x * 100.0)), int(round(q.y * 100.0)), int(round(q.z * 100.0)))] = true
		var sc := t.basis.get_scale()
		scales[Vector3i(int(round(sc.x * 50.0)), int(round(sc.y * 50.0)), int(round(sc.z * 50.0)))] = true
	_debris.set("record_pieces", false)
	if pieces.size() < 60 or turns.size() < 40 or scales.size() < 12:
		push_error("damage_look_test: collapsed slab pieces lack turn/scale variation (pieces=%d turns=%d scales=%d)" % [pieces.size(), turns.size(), scales.size()])
		_failed = true
	if dust_meta <= 0.0:
		push_error("damage_look_test: collapse pieces carry no dust film")
		_failed = true

	# Collapse dust film on real exposed surfaces near a fall.
	var dpos := Vector3(30.0, 1.02, 8.0)
	_world.dust_area(dpos, 2.2, 0.8)
	var extra_waited := await _wait_look_jobs(6.0)
	await create_timer(0.12).timeout
	var dust_cells := _look_cells(dpos, 4.5, "dust")
	var dust_ok := not dust_cells.is_empty()
	var dust_max := 0
	for entry in dust_cells:
		var dc: Vector3i = entry["cell"]
		dust_max = maxi(dust_max, int((entry["state"] as Dictionary).get("dust", 0)))
		if not _exposed(dc) or _world.cell_material(dc.x, dc.y, dc.z) == 0:
			dust_ok = false
			push_error("damage_look_test: dust film is on a buried or empty cell")
			break
	if not dust_ok or dust_max <= 0:
		push_error("damage_look_test: collapse dust film is missing from real surfaces")
		_failed = true
	print("DAMAGE_LOOK_TEST rubble tones=%d lum_spread=%.2f pieces=%d turns=%d scales=%d dust_meta=%.2f underside=%.2f/%.2f/%.2f; dust_cells=%d max=%d" % [
		tones.size(), lum_spread, pieces.size(), turns.size(), scales.size(), dust_meta, under_low, under_mid, under_top,
		dust_cells.size(), dust_max,
	])


# --- 5. fire chars wood brown, then black, then crumbles --------------------

func _check_fire_char() -> void:
	BlastFX.quality = 2
	await _reset()
	var wc := _find_wood_cell()
	if wc.x < 0:
		push_error("damage_look_test: no wooden voxel cell found")
		_failed = true
		return
	if not bool(_fire.call("ignite_cell", wc.x, wc.y, wc.z)):
		push_error("damage_look_test: could not ignite the wood cell")
		_failed = true
		return
	var seen := {}
	var crumble_seen := false
	var burned := false
	var t := 0.0
	var stage1_at := -1.0
	var stage2_at := -1.0
	while t < 4.2 and not burned:
		await create_timer(0.05).timeout
		t += 0.05
		if _count_fx("CharCrumble") > 0:
			crumble_seen = true
		var mat := _world.cell_material(wc.x, wc.y, wc.z)
		if mat == 0:
			burned = true
			break
		var s := _world.look_state_at_cell(wc.x, wc.y, wc.z)
		var st := int(s.get("char", 0))
		if st > 0 and not seen.has(st):
			seen[st] = true
			if st == 1:
				stage1_at = t
			elif st == 2:
				stage2_at = t
	# The crumble puff lives 1.7 s; make sure the loop saw it too.
	if not crumble_seen and _count_fx("CharCrumble") > 0:
		crumble_seen = true
	if not (seen.has(1) and seen.has(2)) or not burned or not crumble_seen:
		push_error("damage_look_test: fire char progression is incomplete (brown=%s black=%s burned=%s crumble=%s)" % [
			str(seen.has(1)), str(seen.has(2)), str(burned), str(crumble_seen),
		])
		_failed = true
	print("DAMAGE_LOOK_TEST char brown_at=%.2fs black_at=%.2fs burned_at=%.2fs crumble=%s" % [stage1_at, stage2_at, t, str(crumble_seen)])
	await _reset()
	_check_clear("char reset")


# --- 6. preset scaling -------------------------------------------------------

func _check_preset_scaling() -> void:
	var scorch_series: Array[int] = []
	var wet_series: Array[int] = []
	var dust_series: Array[int] = []
	var max_series: Array[int] = []
	var detail_ok := true
	for q in 4:
		BlastFX.quality = q
		await _reset()
		var pos := Vector3(30.0, 1.02, 8.0)
		_world.scorch_blast(pos, 3.0, 1.0)
		_world.wet_road(pos, 2.55, 0.72)
		_world.dust_area(pos, 2.2, 0.8)
		await _wait_look_jobs(8.0)
		await create_timer(0.08).timeout
		var st := _world.look_stats(pos, 9.0)
		scorch_series.append(int(st["scorch"]))
		wet_series.append(int(st["wet"]))
		dust_series.append(int(st["dust"]))
		max_series.append(int(st["scorch_max"]))
		if VoxelChunk.look_quality != q:
			detail_ok = false
		print("DAMAGE_LOOK_TEST preset=%s scorch=%d wet=%d dust=%d scorch_max=%d" % [
			PRESET_NAMES[q], int(st["scorch"]), int(st["wet"]), int(st["dust"]), int(st["scorch_max"]),
		])
		await _reset()
		_check_clear(PRESET_NAMES[q] + " reset")
	var scale_ok := detail_ok
	for i in 3:
		if scorch_series[i] > scorch_series[i + 1] or wet_series[i] > wet_series[i + 1] or dust_series[i] > dust_series[i + 1]:
			scale_ok = false
	if not (scorch_series[0] < scorch_series[3] and wet_series[0] < wet_series[3] and dust_series[0] < dust_series[3]):
		scale_ok = false
	if not scale_ok:
		push_error("damage_look_test: damage look counts do not scale with preset (scorch=%s wet=%s dust=%s detail=%s)" % [
			str(scorch_series), str(wet_series), str(dust_series), str(detail_ok),
		])
		_failed = true


func _check_clear(label: String) -> void:
	var st := _world.look_stats()
	var bad := false
	for key in ["raw", "cracked", "crack2", "scorch", "wet", "dust", "char", "char2"]:
		if int(st.get(key, 0)) != 0:
			bad = true
	if int(st.get("pending_jobs", -1)) != 0 or _world.pending_look_jobs() != 0:
		bad = true
	if _world.cracked_count() != 0 or _world.crack_spread_events() != 0:
		bad = true
	if bad:
		push_error("damage_look_test: %s did not clear the damage look: %s" % [label, str(st)])
		_failed = true
	if _count_fx("CharCrumble") > 0:
		push_error("damage_look_test: %s left char crumble effects" % label)
		_failed = true


func _check_cleanup() -> void:
	BlastFX.quality = 2
	await _reset()
	_check_clear("final reset")
	var live := _world.live_cell_count()
	if live != _live_initial:
		push_error("damage_look_test: RESET MAP lost cells (%d vs %d)" % [live, _live_initial])
		_failed = true
	if _world.get_child_count() != _world_children:
		push_error("damage_look_test: damage look added world nodes (%d vs %d)" % [_world.get_child_count(), _world_children])
		_failed = true
	# Sample a plain solid cell: all look state must be back to zero.
	var probe := _cell_of(_ground_at(30.0, 8.0) - Vector3.UP * 0.05)
	var s := _world.look_state_at_cell(probe.x, probe.y, probe.z)
	if s.is_empty() or bool(s.get("raw", true)) or int(s.get("crack", -1)) != 0 or int(s.get("scorch", -1)) != 0 \
			or int(s.get("wet", -1)) != 0 or int(s.get("dust", -1)) != 0 or int(s.get("char", -1)) != 0:
		push_error("damage_look_test: a restored cell still carries damage look: %s" % str(s))
		_failed = true
	print("DAMAGE_LOOK_TEST cleanup live=%d/%d world_children=%d/%d pending=%d" % [
		live, _live_initial, _world.get_child_count(), _world_children, _world.pending_look_jobs(),
	])
