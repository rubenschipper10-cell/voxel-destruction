extends RefCounted

## Piece 18: measuring helpers for rubble piles. They read real live debris
## bodies and the merged heap mirror, so the pile test and the capture tool use
## the same footprint and the same numbers.

const CELL := 0.5
const HALF := 0.25
const GROUND_Y := 1.0
const CENTRE_RADIUS := 0.75


## World-space cell centres of all rubble: live bodies plus the merged heap.
## Heap mirrors store one entry per drawn piece (four per cell), so duplicate
## positions are removed here.
static func cells(debris: Node) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var seen := {}
	if debris == null:
		return out
	var active: Array = debris.get("_active")
	for item in active:
		var body := item as RigidBody3D
		if body == null or not is_instance_valid(body) or not bool(body.get_meta("active", false)):
			continue
		var body_cells: Array = body.get_meta("cells", [])
		if body_cells.is_empty():
			continue
		var xf := body.global_transform
		var centre: Vector3 = body.get_meta("group_center", body.global_position)
		for cell in body_cells:
			var p: Vector3 = xf * (Vector3(cell) * CELL + Vector3.ONE * HALF - centre)
			out.append(p)
	for smooth in 2:
		var positions: Array = debris.get("_heap_pos_smooth") if smooth == 1 else debris.get("_heap_pos_rough")
		for p in positions:
			var pos: Vector3 = p
			if pos.y < -100.0:
				continue
			var key := Vector3i(roundi(pos.x * 100.0), roundi(pos.y * 100.0), roundi(pos.z * 100.0))
			if seen.has(key):
				continue
			seen[key] = true
			out.append(pos)
	return out


## Pile height at the centre and at the edge of a footprint, the slope angle
## between them, and the count of pieces below the ground plane.
static func measure(debris: Node, anchor: Vector3, radius: float) -> Dictionary:
	var all := cells(debris)
	var centre_top := 0.0
	var ring: Array[float] = []
	var in_footprint := 0
	var below := 0
	var min_bottom := 999.0
	for p in all:
		var bottom := p.y - HALF
		if bottom < GROUND_Y - 0.03:
			below += 1
			min_bottom = minf(min_bottom, bottom)
		var top := p.y + HALF - GROUND_Y
		if top <= 0.02:
			continue
		var d := Vector2(p.x - anchor.x, p.z - anchor.z).length()
		if d > radius:
			continue
		in_footprint += 1
		if d <= CENTRE_RADIUS:
			centre_top = maxf(centre_top, top)
		elif d >= radius * 0.65:
			ring.append(top)
	var edge_top := 0.0
	if not ring.is_empty():
		ring.sort()
		edge_top = ring[clampi(int(float(ring.size() - 1) * 0.75), 0, ring.size() - 1)]
	var rise := centre_top - edge_top
	var run := maxf(radius - CENTRE_RADIUS, 0.1)
	var slope := rad_to_deg(atan2(rise, run))
	return {
		"centre_h": centre_top,
		"edge_h": edge_top,
		"slope_deg": slope,
		"footprint_cells": in_footprint,
		"cells": all.size(),
		"below": below,
		"min_bottom": min_bottom if min_bottom < 900.0 else 0.0,
	}


static func moving(debris: Node) -> Dictionary:
	var moving := 0
	var sliding := 0
	var awake := 0
	var max_speed := 0.0
	var max_spin := 0.0
	var active: Array = debris.get("_active") if debris != null else []
	for item in active:
		var body := item as RigidBody3D
		if body == null or not is_instance_valid(body) or not bool(body.get_meta("active", false)):
			continue
		if bool(body.get_meta("settled", false)) or body.freeze:
			continue
		awake += 1
		var speed := body.linear_velocity.length()
		var spin := body.angular_velocity.length()
		max_speed = maxf(max_speed, speed)
		max_spin = maxf(max_spin, spin)
		if speed > 0.05 or spin > 0.2:
			moving += 1
		if speed > 0.015:
			sliding += 1
	return {
		"moving": moving,
		"sliding": sliding,
		"awake": awake,
		"max_speed": max_speed,
		"max_spin": max_spin,
	}


static func snapshot(debris: Node) -> Dictionary:
	var out := {}
	if debris == null:
		return out
	var active: Array = debris.get("_active")
	for item in active:
		var body := item as RigidBody3D
		if body == null or not is_instance_valid(body) or not bool(body.get_meta("active", false)):
			continue
		out[body.get_instance_id()] = body.global_position
	return out


static func drift(before: Dictionary, debris: Node) -> float:
	var most := 0.0
	if debris == null:
		return most
	var active: Array = debris.get("_active")
	for item in active:
		var body := item as RigidBody3D
		if body == null or not is_instance_valid(body) or not bool(body.get_meta("active", false)):
			continue
		var id := body.get_instance_id()
		if not before.has(id):
			continue
		most = maxf(most, body.global_position.distance_to(before[id] as Vector3))
	return most


static func centroid(cells_in: Array[Vector3], ground := GROUND_Y) -> Vector3:
	var sum := Vector3.ZERO
	var n := 0
	for p in cells_in:
		if p.y + HALF - ground <= 0.02:
			continue
		sum += p
		n += 1
	if n == 0:
		return Vector3(0.0, ground, 0.0)
	var c := sum / float(n)
	return Vector3(c.x, ground, c.z)


static func line(label: String, m: Dictionary, mv: Dictionary, extra := "") -> String:
	return "PILE %s centre_h=%.2f edge_h=%.2f slope=%.1fdeg moving=%d sliding=%d max_speed=%.3f max_spin=%.3f below_ground=%d min_bottom=%.3f cells=%d%s" % [
		label, float(m["centre_h"]), float(m["edge_h"]), float(m["slope_deg"]),
		int(mv["moving"]), int(mv["sliding"]), float(mv["max_speed"]), float(mv["max_spin"]),
		int(m["below"]), float(m["min_bottom"]), int(m["cells"]), extra,
	]
