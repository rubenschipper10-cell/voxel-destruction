extends SceneTree

## Headless fire check: hit the three-barrel cluster beside the wooden house, so
## the chain blast lights the wood, then follow the number of burning cells for
## up to 15 s. Fire must spread, stay under the cell cap, and burn out inside the
## window. Prints peak, burn-out time and a once-per-second burn timeline.
## Run: godot --headless --path . --script res://tools/fire_test.gd

const OBSERVE_S := 15.0
const SAMPLE_S := 0.25
const BARREL_CENTER := Vector3(40.5, 1.55, 12.3)

var _main: Node
var _props: Node
var _fire: Node

var _started := false
var _t := 0.0
var _failed := false


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	current_scene = _main


func _process(delta: float) -> bool:
	_t += delta
	if not _started and _t > 0.4:
		_started = true
		_run()
	return false


func _find_first_barrel() -> PropBody:
	var first: PropBody = null
	for node in get_nodes_in_group("prop"):
		var prop := node as PropBody
		if prop == null or not is_instance_valid(prop) or prop.kind != "barrel" or prop.dead:
			continue
		if prop.global_position.distance_to(BARREL_CENTER) >= 4.0:
			continue
		if first == null or prop.global_position.distance_squared_to(BARREL_CENTER) < first.global_position.distance_squared_to(BARREL_CENTER):
			first = prop
	return first


func _run() -> void:
	_props = _main.get_node("Props")
	_fire = _main.get_node("Fire")

	_main.call("reset_map")
	await create_timer(0.5).timeout
	var first := _find_first_barrel()
	if first == null:
		push_error("fire: no barrel at the wooden house cluster")
		print("FIRE_RESULT: FAIL")
		quit(1)
		return

	# One hit sets off the barrel chain; the explosions light the wooden house.
	var fired_ms := Time.get_ticks_msec()
	_props.call("damage", first.global_position, 0.8, 1.0)

	var peak_burn := 0
	var peak_busy := 0
	var peak_time := 0.0
	var out_time := -1.0
	var last_sec := -1
	var timeline: Array[String] = []
	var samples := 0
	var final_burn := 0
	var final_pending := 0
	var fire_light := _fire.get("_area_light") as OmniLight3D
	var light_on := false
	while true:
		await create_timer(SAMPLE_S).timeout
		var elapsed := float(Time.get_ticks_msec() - fired_ms) / 1000.0
		var burning := int(_fire.call("burning_count"))
		var pending := int(_fire.call("pending_count"))
		final_burn = burning
		final_pending = pending
		samples += 1
		if burning > peak_burn:
			peak_burn = burning
			peak_time = elapsed
		peak_busy = maxi(peak_busy, burning + pending)
		if burning > 0 and fire_light != null and fire_light.visible and fire_light.light_energy > 0.1:
			light_on = true
		var sec := int(floor(elapsed))
		if sec != last_sec and sec <= int(OBSERVE_S):
			timeline.append("%ds:%d/%d" % [sec, burning, pending])
			last_sec = sec
		if out_time < 0.0 and peak_burn > 0 and burning == 0 and pending == 0:
			out_time = elapsed
			# One more sample to confirm the fire does not come back.
			await create_timer(SAMPLE_S).timeout
			if int(_fire.call("burning_count")) == 0 and int(_fire.call("pending_count")) == 0:
				break
			out_time = -1.0
		if elapsed >= OBSERVE_S:
			break

	await create_timer(0.20).timeout
	var light_off := fire_light != null and not fire_light.visible and fire_light.light_energy <= 0.01
	var burned := int(_fire.call("burned_count"))
	var ignited := int(_fire.call("ignited_count"))
	var charred := int(_fire.call("charred_count"))
	print("FIRE blast=barrels3 peak_burn=%d peak_busy=%d peak_time=%.2fs out_time=%.2fs burned=%d ignited=%d charred=%d samples=%d cap=%d fire_light_on=%s off_after=%s timeline=%s" % [
		peak_burn, peak_busy, peak_time, out_time, burned, ignited, charred, samples,
		FireSystem.MAX_BURNING, str(light_on), str(light_off), " ".join(timeline),
	])
	if not light_on:
		push_error("fire: the fire area light never turned on")
		_failed = true
	if not light_off:
		push_error("fire: the fire area light stayed on after the fire went out")
		_failed = true
	if peak_burn < 20:
		push_error("fire: barrel blast only reached %d burning cells" % peak_burn)
		_failed = true
	if peak_busy > FireSystem.MAX_BURNING:
		push_error("fire: fire load %d passed the cap %d" % [peak_busy, FireSystem.MAX_BURNING])
		_failed = true
	if out_time < 0.0:
		push_error("fire: still %d burning and %d pending cells after %.1f s" % [final_burn, final_pending, OBSERVE_S])
		_failed = true
	elif out_time > OBSERVE_S:
		push_error("fire: took %.2f s to burn out, over %.1f s" % [out_time, OBSERVE_S])
		_failed = true
	if burned <= 0 or ignited <= 0:
		push_error("fire: no cell burned (ignited=%d burned=%d)" % [ignited, burned])
		_failed = true
	print("FIRE_RESULT: %s" % ("FAIL" if _failed else "OK"))
	quit(1 if _failed else 0)
