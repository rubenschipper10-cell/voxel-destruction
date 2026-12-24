extends SceneTree

## Piece 5 weapon model check. Covers: every weapon has a view model and its
## named parts and materials; no mesh or material is missing; the material set
## and node count stay capped; idle sway and walk bob stay off the aim point;
## fire animations return to idle; rocket and cluster reloads move their part
## and return; C4 place and grenade throw return; switch, reset and pause clear
## an animation; slow motion plus fire then switch leaves no jam.
## Run: godot --headless --path . --script res://tools/weapon_model_test.gd

const SPOTS := [
	Vector3(19.0, 1.3, 16.3), # hammer
	Vector3(22.0, 1.3, 12.0), # rocket
	Vector3(25.0, 1.3, 35.4), # C4
	Vector3(52.0, 1.3, 52.0), # nuke
	Vector3(21.0, 1.3, 15.0), # sonic
	Vector3(14.0, 1.3, 41.4), # cluster
	Vector3(36.0, 1.3, 40.6), # grenade
	Vector3(28.0, 1.3, 50.0), # singularity
	Vector3(35.0, 1.3, 31.0), # torpedo
]
const YAW := PI
const MAX_NODES := 150
const MAX_MATERIALS := 12
const MAX_MESHES := 60
const MAX_DRAW_CALLS := 12
const MIN_MODEL_MESHES := 4
const REST := Vector3(0.29, -0.29, -0.42)
const EXPECTED_ANIMS := [
	"IdleSway", "WalkBob", "FireKick", "Settle", "HammerSwing",
	"LauncherReload", "ClusterReload", "C4PlacePress", "GrenadeThrow",
]
const EXPECTED_MATERIALS := [
	"metal", "dark", "polymer", "wood", "tape", "glass", "hazard",
	"glow_blue", "glow_red", "glow_violet", "glow_orange",
]
const REQUIRED_PARTS := [
	["Hammer_Head", "Hammer_Face", "Hammer_Handle", "Hammer_Wrap_1", "Hammer_Palm", "Hammer_Fingers"],
	["Rocket_Tube", "Rocket_Grip", "Rocket_TriggerGuard", "Rocket_SightGlass", "Rocket_SightPost", "Rocket_Tip", "Rocket_MagBody", "Rocket_MagRound"],
	["C4_Brick_A", "C4_Brick_C", "C4_Tape_A", "C4_Timer", "C4_TimerScreen", "C4_Wire_A", "C4_Detonator", "C4_DetonatorButton", "C4_LeftHand"],
	["Nuke_Tube", "Nuke_BraceTop", "Nuke_BraceSideA", "Nuke_BraceSideB", "Nuke_Warhead", "Nuke_WarheadBand", "Nuke_MuzzleRing", "Nuke_Grip"],
	["Sonic_Body", "Sonic_Barrel", "Sonic_Ring_1", "Sonic_Ring_2", "Sonic_Ring_3", "Sonic_Ring_4", "Sonic_EmitterMouth", "Sonic_Grip"],
	["Cluster_Body", "Cluster_Collar", "Cluster_Tube_1", "Cluster_Tube_8", "Cluster_CenterLug", "Cluster_Grip"],
	["Grenade_Body", "Grenade_Band", "Grenade_Cap", "Grenade_LeverTop", "Grenade_LeverArm", "Grenade_PinRing", "Grenade_Pin", "Grenade_Palm"],
	["Sing_Core", "Sing_Coil_1", "Sing_Coil_2", "Sing_Coil_3", "Sing_Barrel", "Sing_Tank", "Sing_TankGlow", "Sing_Grip"],
	["Torp_Drill", "Torp_DrillCollar", "Torp_Fin_1", "Torp_Fin_2", "Torp_Fin_3", "Torp_Fin_4", "Torp_Nozzle", "Torp_ExhaustGlow", "Torp_Body", "Torp_Grip"],
]

var _main: Node
var _player: CharacterBody3D
var _weapons: Node3D
var _started := false
var _failed := false
var _fails: Array[String] = []


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	current_scene = _main


func _process(_delta: float) -> bool:
	if not _started:
		_started = true
		_run()
	return false


func _fail(text: String) -> void:
	_failed = true
	_fails.append(text)
	print("WM: FAIL %s" % text)


func _ok(text: String) -> void:
	print("WM: ok %s" % text)


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _teleport(pos: Vector3, yaw := YAW) -> void:
	_player.global_position = pos
	_player.velocity = Vector3.ZERO
	_player.rotation = Vector3(0.0, yaw, 0.0)
	_player.set("_pitch", 0.0)


func _reset() -> void:
	_main.call("reset_map")
	await _wait(0.5)


func _wait_idle(limit := 2.0) -> bool:
	var t := 0.0
	while t < limit:
		if String(_weapons.call("active_animation")) == "idle":
			return true
		await _wait(0.04)
		t += 0.04
	return String(_weapons.call("active_animation")) == "idle"


func _wait_ready(slot: int, limit := 3.0) -> bool:
	var t := 0.0
	while t < limit:
		if bool(_weapons.call("ready_to_fire", slot)):
			return true
		await _wait(0.05)
		t += 0.05
	return bool(_weapons.call("ready_to_fire", slot))


func _part_at_rest(part: Node3D, rest: Transform3D) -> bool:
	if part == null:
		return false
	return part.position.distance_to(rest.origin) < 0.0015 and part.rotation.distance_to(rest.basis.get_euler()) < 0.01


func _check_part_rest(part: Node3D, rest: Transform3D, label: String) -> void:
	if not _part_at_rest(part, rest):
		_fail("%s did not return to rest (%s vs %s)" % [label, str(part.transform if part != null else null), str(rest)])


func _run() -> void:
	await _wait(0.8)
	_player = _main.get_node("Player") as CharacterBody3D
	_weapons = _player.get_node("Head/Camera/Weapons") as Node3D
	_test_structure()
	_test_anim_names()
	await _test_idle_and_bob()
	await _test_projection()
	await _test_fire_returns_idle()
	await _test_reloads()
	await _test_c4_place()
	await _test_grenade_throw()
	await _test_slow_motion_switch()
	await _test_reset_and_pause()
	print("WM: fails=%d results=%s" % [_fails.size(), str(_fails)])
	print("WEAPON_MODEL_RESULT: %s" % ("FAIL" if _failed else "OK"))
	quit(1 if _failed else 0)


func _test_structure() -> void:
	var models: Array[Node] = []
	for i in 9:
		var m := _weapons.get_node_or_null("Model_%d" % (i + 1))
		if m == null:
			_fail("Model_%d is missing" % (i + 1))
		else:
			models.append(m)
	if models.size() != 9:
		return
	for i in models.size():
		var model := models[i] as Node3D
		var missing: Array[String] = []
		for part_name in REQUIRED_PARTS[i]:
			if model.find_child(part_name, true, false) == null:
				missing.append(part_name)
		if not missing.is_empty():
			_fail("Model_%d missing parts: %s" % [i + 1, str(missing)])
		var meshes := model.find_children("*", "MeshInstance3D", true, false)
		if meshes.size() < MIN_MODEL_MESHES:
			_fail("Model_%d has only %d meshes" % [i + 1, meshes.size()])
		if meshes.size() > MAX_DRAW_CALLS:
			_fail("Model_%d costs %d draw calls, above cap %d" % [i + 1, meshes.size(), MAX_DRAW_CALLS])
		print("WM: model_%d meshes=%d draw_calls=%d" % [i + 1, meshes.size(), meshes.size()])
		for node in meshes:
			var mi := node as MeshInstance3D
			if mi.mesh == null:
				_fail("Model_%d %s has no mesh" % [i + 1, mi.name])
			elif mi.mesh is ArrayMesh and (mi.mesh as ArrayMesh).get_surface_count() < 1:
				_fail("Model_%d %s has an empty ArrayMesh" % [i + 1, mi.name])
			var mat := mi.material_override
			if mat == null:
				_fail("Model_%d %s has no material" % [i + 1, mi.name])
				continue
			if not (mat is StandardMaterial3D):
				_fail("Model_%d %s material is not StandardMaterial3D" % [i + 1, mi.name])
				continue
			var sm := mat as StandardMaterial3D
			if String(sm.resource_name) == "":
				_fail("Model_%d %s material has no name" % [i + 1, mi.name])
			if sm.roughness < 0.01 or sm.roughness > 1.0:
				_fail("Model_%d %s roughness %.2f out of range" % [i + 1, mi.name, sm.roughness])
			if mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				_fail("Model_%d %s casts a shadow" % [i + 1, mi.name])
		# Visibility: only the active model shows.
		if bool(model.visible) != (i == 0):
			_fail("Model_%d visibility %s at start" % [i + 1, str(model.visible)])
	var all := _weapons.find_children("*", "", true, false)
	var mats := {}
	var meshes_total := 0
	for node in all:
		if node is MeshInstance3D:
			meshes_total += 1
			var mat := (node as MeshInstance3D).material_override as StandardMaterial3D
			if mat != null:
				mats[String(mat.resource_name)] = true
	var names: Array[String] = []
	for key in mats.keys():
		names.append(str(key))
	names.sort()
	var expected: Array[String] = []
	for entry in EXPECTED_MATERIALS:
		expected.append(str(entry))
	expected.sort()
	if names != expected:
		_fail("material set %s != %s" % [str(names), str(expected)])
	if names.size() > MAX_MATERIALS:
		_fail("material count %d above cap %d" % [names.size(), MAX_MATERIALS])
	if all.size() > MAX_NODES:
		_fail("view model node count %d above cap %d" % [all.size(), MAX_NODES])
	if meshes_total > MAX_MESHES:
		_fail("view model mesh count %d above cap %d" % [meshes_total, MAX_MESHES])
	print("WM: nodes=%d meshes=%d worst_draw_calls=%d models=9 materials=%d names=%s" % [all.size(), meshes_total, _worst_draw_calls(), names.size(), str(names)])
	_ok("nine models have named parts, real meshes and named materials; node and material caps hold")


func _worst_draw_calls() -> int:
	var worst := 0
	for i in 9:
		var model := _weapons.get_node("Model_%d" % (i + 1)) as Node3D
		if model != null:
			worst = maxi(worst, model.find_children("*", "MeshInstance3D", true, false).size())
	return worst


func _visible_ndc_bounds(aspect: float) -> Vector4:
	# x_min, x_max, y_min, y_max in NDC for all visible mesh corners.
	var camera := _player.get_node("Head/Camera") as Camera3D
	var proj := Projection.create_perspective(camera.fov, aspect, camera.near, camera.far)
	var inv := camera.global_transform.affine_inverse()
	var x_min := 99.0
	var x_max := -99.0
	var y_min := 99.0
	var y_max := -99.0
	for i in 9:
		var model := _weapons.get_node("Model_%d" % (i + 1)) as Node3D
		if model == null or not model.visible:
			continue
		for node in model.find_children("*", "MeshInstance3D", true, false):
			var mi := node as MeshInstance3D
			if not mi.is_visible_in_tree() or mi.mesh == null:
				continue
			var box := mi.get_aabb()
			var xf := inv * mi.global_transform
			for k in 8:
				var p: Vector3 = xf * box.get_endpoint(k)
				var clip := proj * Vector4(p.x, p.y, p.z, 1.0)
				if absf(clip.w) < 0.0001:
					continue
				var nx := clip.x / clip.w
				var ny := clip.y / clip.w
				x_min = minf(x_min, nx)
				x_max = maxf(x_max, nx)
				y_min = minf(y_min, ny)
				y_max = maxf(y_max, ny)
	return Vector4(x_min, x_max, y_min, y_max)


func _test_projection() -> void:
	await _reset()
	_teleport(Vector3(22.0, 1.3, 12.0))
	var aspects := {"16x9": 16.0 / 9.0, "4x3": 4.0 / 3.0, "9x16": 9.0 / 16.0}
	var worst := {}
	for key in aspects.keys():
		worst[key] = Vector4(99.0, -99.0, 99.0, -99.0)
	for i in 9:
		_weapons.call("set_active", i)
		await _wait(0.12)
		for sample in [0.0, 0.06, 0.12, 0.2, 0.3]:
			if sample > 0.0:
				await _wait(sample)
			for key in aspects.keys():
				var b := _visible_ndc_bounds(float(aspects[key]))
				var w: Vector4 = worst[key]
				worst[key] = Vector4(minf(w.x, b.x), maxf(w.y, b.y), minf(w.z, b.z), maxf(w.w, b.w))
	# Hammer swing: one full swing, sample every frame-ish.
	_weapons.call("set_active", 0)
	await _wait(0.1)
	_weapons.call("fire")
	var t := 0.0
	while String(_weapons.call("active_animation")) != "idle" and t < 1.2:
		await _wait(0.03)
		t += 0.03
		for key in aspects.keys():
			var b := _visible_ndc_bounds(float(aspects[key]))
			var w: Vector4 = worst[key]
			worst[key] = Vector4(minf(w.x, b.x), maxf(w.y, b.y), minf(w.z, b.z), maxf(w.w, b.w))
	var line := ""
	for key in aspects.keys():
		var w: Vector4 = worst[key]
		line += "%s[x=%.3f..%.3f y=%.3f..%.3f] " % [key, w.x, w.y, w.z, w.w]
		if w.x <= 0.03 or w.w >= -0.03:
			_fail("view model reached the aim point at %s (x_min=%.3f y_max=%.3f)" % [key, w.x, w.w])
	_ok("rest, fire and hammer stay clear of the aim point and crosshair: %s" % line)


func _test_anim_names() -> void:
	var got: Array[String] = []
	var raw: Variant = _weapons.call("animation_names")
	if raw is Array:
		for entry in raw:
			got.append(str(entry))
	var want: Array[String] = []
	for entry in EXPECTED_ANIMS:
		want.append(str(entry))
	if got != want:
		_fail("animation names %s != %s" % [str(got), str(want)])
	else:
		_ok("animation names %s" % str(got))


func _test_idle_and_bob() -> void:
	await _reset()
	_teleport(Vector3(22.0, 1.3, 12.0))
	_weapons.call("set_active", 0)
	await _wait(0.3)
	var x_min := 99.0
	var x_max := -99.0
	var y_min := 99.0
	var y_max := -99.0
	for i in 18:
		await _wait(0.07)
		x_min = minf(x_min, _weapons.position.x)
		x_max = maxf(x_max, _weapons.position.x)
		y_min = minf(y_min, _weapons.position.y)
		y_max = maxf(y_max, _weapons.position.y)
	if x_max - x_min < 0.001 and y_max - y_min < 0.001:
		_fail("idle sway did not move the view model")
	if x_min < 0.18 or y_max > -0.10:
		_fail("idle sway reached the aim point (x_min=%.3f y_max=%.3f)" % [x_min, y_max])
	if String(_weapons.call("active_animation")) != "idle":
		_fail("idle sway changed the animation state")
	# Walk bob: move forward with the move key and check the model moves more.
	var z_before := _weapons.position.z
	var m := InputEventKey.new()
	m.physical_keycode = KEY_W
	m.pressed = true
	Input.parse_input_event(m)
	var max_dev := 0.0
	for i in 10:
		await _wait(0.05)
		max_dev = maxf(max_dev, absf(_weapons.position.y - (REST.y)))
	var up := InputEventKey.new()
	up.physical_keycode = KEY_W
	up.pressed = false
	Input.parse_input_event(up)
	if max_dev < 0.004:
		_fail("walk bob did not move the model (dev=%.4f)" % max_dev)
	if absf(_weapons.position.z - z_before) > 0.2:
		_fail("walk bob pushed the model along z")
	_ok("idle sway and walk bob stay in the lower right (x_min=%.3f y_max=%.3f bob=%.4f)" % [x_min, y_max, max_dev])


func _test_fire_returns_idle() -> void:
	var seen: Array[String] = []
	for i in 9:
		await _reset()
		_teleport(SPOTS[i])
		_weapons.call("set_active", i)
		await _wait(0.15)
		if String(_weapons.call("active_animation")) != "idle":
			_fail("slot %d not idle before fire" % i)
		_weapons.call("fire")
		var state := String(_weapons.call("active_animation"))
		seen.append(state)
		if state == "idle":
			_fail("slot %d fire started no animation" % i)
		var x_min := _weapons.position.x
		var y_max := _weapons.position.y
		var t := 0.0
		while String(_weapons.call("active_animation")) != "idle" and t < 2.0:
			await _wait(0.03)
			t += 0.03
			x_min = minf(x_min, _weapons.position.x)
			y_max = maxf(y_max, _weapons.position.y)
			if _weapons.position.z > -0.30:
				_fail("slot %d view model crossed the near aim zone (z=%.3f)" % [i, _weapons.position.z])
		if String(_weapons.call("active_animation")) != "idle":
			_fail("slot %d fire animation stuck at %s" % [i, String(_weapons.call("active_animation"))])
		if x_min < 0.18 or y_max > -0.10:
			_fail("slot %d fire animation reached the aim point (x=%.3f y=%.3f)" % [i, x_min, y_max])
		var model := _weapons.get_node("Model_%d" % (i + 1)) as Node3D
		if model.position.length() > 0.002 or model.rotation.length() > 0.002:
			_fail("slot %d model did not return to rest after fire" % i)
	_ok("fire animations start and return to idle: %s" % str(seen))


func _test_reloads() -> void:
	# Rocket: fire one, reload, magazine part drops and returns.
	await _reset()
	_teleport(SPOTS[1])
	_weapons.call("set_active", 1)
	await _wait(0.15)
	_weapons.call("fire")
	await _wait_idle(1.2)
	await _wait_ready(1, 2.0)
	if int(_weapons.call("ammo_of", 1)) != 5:
		_fail("rocket ammo after one shot is %d, want 5" % int(_weapons.call("ammo_of", 1)))
	_weapons.call("_start_reload", 1)
	if String(_weapons.call("active_animation")) != "rocket_reload":
		_fail("rocket reload animation did not start (%s)" % String(_weapons.call("active_animation")))
	var mag := _weapons.get("_part_rocket_mag") as Node3D
	var mag_rest: Transform3D = _weapons.get("_rest_rocket_mag")
	var lowest := 0.0
	var t := 0.0
	while String(_weapons.call("active_animation")) == "rocket_reload" and t < 1.6:
		await _wait(0.04)
		t += 0.04
		if mag != null:
			lowest = minf(lowest, mag.position.y - mag_rest.origin.y)
	if String(_weapons.call("active_animation")) != "idle":
		_fail("rocket reload animation stuck at %s" % String(_weapons.call("active_animation")))
	if lowest > -0.05:
		_fail("rocket magazine did not drop on reload (lowest=%.3f)" % lowest)
	_check_part_rest(mag, mag_rest, "rocket magazine")
	await _wait(0.3)
	if int(_weapons.call("ammo_of", 1)) != 6:
		_fail("rocket ammo after reload is %d, want 6" % int(_weapons.call("ammo_of", 1)))

	# Cluster: last shell starts the pod swap, pod drops and rolls back.
	await _reset()
	_teleport(SPOTS[5])
	_weapons.call("set_active", 5)
	var ammo: Array = _weapons.get("_ammo")
	ammo[5] = 1
	var reload_t: Array = _weapons.get("_reload_t")
	reload_t[5] = 0.0
	await _wait(0.1)
	_weapons.call("fire")
	if String(_weapons.call("active_animation")) != "cluster_reload":
		_fail("cluster last shell did not start cluster_reload (%s)" % String(_weapons.call("active_animation")))
	var pod := _weapons.get("_part_cluster_pod") as Node3D
	var pod_rest: Transform3D = _weapons.get("_rest_cluster_pod")
	var pod_low := 0.0
	var pod_roll := 0.0
	t = 0.0
	while String(_weapons.call("active_animation")) == "cluster_reload" and t < 1.8:
		await _wait(0.04)
		t += 0.04
		if pod != null:
			pod_low = minf(pod_low, pod.position.y - pod_rest.origin.y)
			pod_roll = maxf(pod_roll, absf(pod.rotation.z - pod_rest.basis.get_euler().z))
	if String(_weapons.call("active_animation")) != "idle":
		_fail("cluster reload animation stuck at %s" % String(_weapons.call("active_animation")))
	if pod_low > -0.04 or pod_roll < 0.1:
		_fail("cluster pod did not swap on reload (low=%.3f roll=%.3f)" % [pod_low, pod_roll])
	_check_part_rest(pod, pod_rest, "cluster pod")
	# Switching mid reload clears the old model and leaves the new one idle.
	await _reset()
	_teleport(SPOTS[1])
	_weapons.call("set_active", 1)
	var ammo2: Array = _weapons.get("_ammo")
	ammo2[1] = 5
	_weapons.call("_start_reload", 1)
	await _wait(0.15)
	_weapons.call("set_active", 0)
	if String(_weapons.call("active_animation")) != "idle":
		_fail("switch mid reload left state %s" % String(_weapons.call("active_animation")))
	var rocket_model := _weapons.get_node("Model_2") as Node3D
	if rocket_model.visible:
		_fail("old rocket model still visible after switch")
	if rocket_model.position.length() > 0.002 or rocket_model.rotation.length() > 0.002:
		_fail("old rocket model kept its animation offset after switch")
	_check_part_rest(mag, mag_rest, "rocket magazine after switch")
	_ok("rocket and cluster reloads swap their part and return to idle (rocket drop=%.3f cluster drop=%.3f roll=%.2f)" % [lowest, pod_low, pod_roll])


func _test_c4_place() -> void:
	await _reset()
	_teleport(SPOTS[2])
	_weapons.call("set_active", 2)
	await _wait(0.15)
	var before := int(_weapons.call("charges_count"))
	_weapons.call("fire")
	if String(_weapons.call("active_animation")) != "c4_place":
		_fail("C4 place animation did not start (%s)" % String(_weapons.call("active_animation")))
	if int(_weapons.call("charges_count")) != before + 1:
		_fail("C4 charge was not placed (count %d)" % int(_weapons.call("charges_count")))
	var left := _weapons.get("_part_c4_left") as Node3D
	var button := _weapons.get("_part_c4_button") as Node3D
	var left_rest: Transform3D = _weapons.get("_rest_c4_left")
	var button_rest: Transform3D = _weapons.get("_rest_c4_button")
	var lift_max := 0.0
	var press_max := 0.0
	var t := 0.0
	while String(_weapons.call("active_animation")) == "c4_place" and t < 1.0:
		await _wait(0.03)
		t += 0.03
		if left != null:
			lift_max = maxf(lift_max, left.position.distance_to(left_rest.origin))
		if button != null:
			press_max = minf(press_max, button.position.y - button_rest.origin.y)
	if String(_weapons.call("active_animation")) != "idle":
		_fail("C4 place animation stuck at %s" % String(_weapons.call("active_animation")))
	if lift_max < 0.04:
		_fail("C4 detonator hand did not move (lift=%.3f)" % lift_max)
	if press_max > -0.006:
		_fail("C4 detonator button did not press (press=%.3f)" % press_max)
	_check_part_rest(left, left_rest, "C4 detonator hand")
	_check_part_rest(button, button_rest, "C4 detonator button")
	_ok("C4 place and press moves the detonator hand and button and returns to idle (lift=%.3f press=%.3f)" % [lift_max, press_max])


func _test_grenade_throw() -> void:
	await _reset()
	_teleport(SPOTS[6])
	_weapons.call("set_active", 6)
	await _wait(0.15)
	_weapons.call("fire")
	if String(_weapons.call("active_animation")) != "grenade_throw":
		_fail("grenade throw animation did not start (%s)" % String(_weapons.call("active_animation")))
	var gre := _weapons.get("_part_grenade") as Node3D
	var lever := _weapons.get("_part_grenade_lever") as Node3D
	var gre_rest: Transform3D = _weapons.get("_rest_grenade")
	var lever_rest: Transform3D = _weapons.get("_rest_grenade_lever")
	var hidden_in_flight := false
	var lever_moved := false
	var t := 0.0
	while String(_weapons.call("active_animation")) == "grenade_throw" and t < 1.2:
		await _wait(0.03)
		t += 0.03
		if gre != null and not gre.visible:
			hidden_in_flight = true
		if lever != null and lever.position.distance_to(lever_rest.origin) > 0.008:
			lever_moved = true
	if String(_weapons.call("active_animation")) != "idle":
		_fail("grenade throw animation stuck at %s" % String(_weapons.call("active_animation")))
	if not hidden_in_flight:
		_fail("thrown grenade did not leave the hand")
	if not lever_moved:
		_fail("grenade lever did not move on throw")
	if gre != null and not gre.visible:
		_fail("grenade stayed hidden after the throw animation")
	_check_part_rest(gre, gre_rest, "grenade")
	_check_part_rest(lever, lever_rest, "grenade lever")
	_ok("grenade throw leaves the hand, moves the lever and returns to idle")


func _test_slow_motion_switch() -> void:
	await _reset()
	_teleport(SPOTS[1])
	_weapons.call("set_active", 1)
	await _wait(0.15)
	var down := InputEventAction.new()
	down.action = "slow_motion"
	down.pressed = true
	Input.parse_input_event(down)
	await create_timer(0.4, true, false, true).timeout
	if Engine.time_scale > 0.35:
		_fail("slow motion ramp did not slow the world (scale=%.2f)" % Engine.time_scale)
	_weapons.call("fire")
	if String(_weapons.call("active_animation")) == "idle":
		_fail("slow fire started no animation")
	var before := float(_weapons.call("animation_time_left"))
	await create_timer(0.5, true, false, true).timeout
	var after := float(_weapons.call("animation_time_left"))
	var spent := before - after
	if spent < 0.04 or spent > 0.22:
		_fail("slow motion did not slow the view animation (spent=%.3f wall=0.5 at scale=%.2f)" % [spent, Engine.time_scale])
	if String(_weapons.call("active_animation")) == "idle":
		_fail("view animation finished too early in slow motion")
	# Switch mid animation while the world is slowed.
	_weapons.call("set_active", 0)
	if String(_weapons.call("active_animation")) != "idle":
		_fail("slow switch mid animation left %s" % String(_weapons.call("active_animation")))
	var rocket := _weapons.get_node("Model_2") as Node3D
	if rocket.visible or rocket.position.length() > 0.002:
		_fail("slow switch left the rocket model in a bad state")
	_weapons.call("set_active", 1)
	if String(_weapons.call("active_animation")) != "idle":
		_fail("switching back after slow motion left %s" % String(_weapons.call("active_animation")))
	var up := InputEventAction.new()
	up.action = "slow_motion"
	up.pressed = false
	Input.parse_input_event(up)
	await create_timer(0.4, true, false, true).timeout
	if Engine.time_scale < 0.99:
		_fail("slow motion did not release (scale=%.2f)" % Engine.time_scale)
	var ammo_before := int(_weapons.call("ammo_of", 1))
	if not await _wait_ready(1, 3.0):
		_fail("rocket not ready after slow motion and switch")
	else:
		_weapons.call("fire")
		var ammo_after := int(_weapons.call("ammo_of", 1))
		if ammo_after != ammo_before - 1:
			_fail("rocket jammed after slow motion and switch (ammo %d -> %d)" % [ammo_before, ammo_after])
		if not await _wait_idle(1.0):
			_fail("rocket fire after slow motion stuck at %s" % String(_weapons.call("active_animation")))
	_ok("slow motion slows the view animation; fire then switch leaves no jam (spent=%.3f of 0.5 wall)" % spent)


func _test_reset_and_pause() -> void:
	# Reset in the middle of the C4 place animation clears all state.
	await _reset()
	_teleport(SPOTS[2])
	_weapons.call("set_active", 2)
	await _wait(0.15)
	_weapons.call("fire")
	if String(_weapons.call("active_animation")) != "c4_place":
		_fail("C4 place did not start before reset test")
	_main.call("reset_map")
	await _wait(0.1)
	if String(_weapons.call("active_animation")) != "idle":
		_fail("reset left animation state %s" % String(_weapons.call("active_animation")))
	if int(_weapons.get("active")) != 0:
		_fail("reset left active slot %d" % int(_weapons.get("active")))
	var left := _weapons.get("_part_c4_left") as Node3D
	var left_rest: Transform3D = _weapons.get("_rest_c4_left")
	_check_part_rest(left, left_rest, "C4 hand after reset")
	if _weapons.position.distance_to(REST) > 0.02 or _weapons.rotation.length() > 0.06:
		_fail("reset left view model offset position=%s rotation=%s" % [str(_weapons.position), str(_weapons.rotation)])
	if absf(float(_weapons.get("_kick"))) > 0.001 or absf(float(_weapons.get("_swing"))) > 0.001:
		_fail("reset left kick/swing state")
	for i in 9:
		var model := _weapons.get_node("Model_%d" % (i + 1)) as Node3D
		if bool(model.visible) != (i == 0):
			_fail("reset left Model_%d visibility %s" % [i + 1, str(model.visible)])
	# Pause in the middle of a swing, then resume: the animation must finish.
	await _wait(0.4)
	_weapons.call("set_active", 0)
	_weapons.call("fire")
	_main.call("_set_paused", true)
	await _wait(0.2)
	_main.call("_set_paused", false)
	if not await _wait_idle(1.2):
		_fail("view animation stuck after pause (%s)" % String(_weapons.call("active_animation")))
	if not await _wait_ready(0, 1.0):
		_fail("hammer not ready after reset and pause")
	var model := _weapons.get_node("Model_1") as Node3D
	if model.position.length() > 0.002 or model.rotation.length() > 0.002:
		_fail("hammer model did not return to rest after pause")
	_ok("reset clears animation state; pause mid swing resumes and finishes clean")
