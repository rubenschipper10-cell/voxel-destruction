extends SceneTree

## Headless check: builds the city, walks into the door, stops at a wall,
## fires every weapon once, then checks collapse, C4 fall, fire spread and a
## full building collapse, with the worst frame time of the collapse passes.
## Run: godot --headless --path . --script res://tools/smoke_test.gd

const WEAPON_NAMES := ["hammer", "rocket", "c4", "nuke", "sonic", "cluster", "grenade", "singularity", "torpedo"]
## The running version must match project.godot config/version. Bump this with
## the version so a release check cannot pass on a stale build.
const EXPECTED_VERSION := "0.19.0"

const SPOTS := [
	Vector3(19.25, 1.3, 16.3), # hammer: 1.7 m from the apartment wall, clear of the window edge
	Vector3(22.0, 1.3, 12.0), # rocket: 6 m from the wall
	Vector3(25.0, 1.3, 35.4), # C4: 2.6 m from the north wall inside the block
	Vector3(52.0, 1.3, 52.0), # nuke: a dense block, far from the later checks
	Vector3(21.0, 1.3, 15.0), # sonic: 3 m from the wall
	Vector3(14.0, 1.3, 41.4), # cluster: over the north wall
	Vector3(36.0, 1.3, 40.6), # grenade: at the west wall of the block
	Vector3(28.0, 1.3, 50.0), # singularity: 4 m from the concrete tower
	Vector3(35.0, 1.3, 31.0), # torpedo: 5 m from the office west wall
]

const WAITS := [0.30, 1.30, 0.55, 2.60, 0.35, 3.20, 4.20, 2.60, 2.60]

var _phase := 0
var _phase_time := 0.0
var _main: Node
var _failed := false

var _player: CharacterBody3D
var _world: VoxelWorld
var _debris: Node
var _hud: Node
var _weapons: Node3D
var _collapse: Node
var _fire: Node

var _walk_start := Vector3.ZERO
var _max_delta := 0.0
var _measuring := false
var _frames: Array[float] = []
var _frame_times: Array[float] = []
var _measure_elapsed := 0.0
var _worst_support_usec := 0
var _worst_collect_usec := 0


func _initialize() -> void:
	var packed: PackedScene = load("res://scenes/main.tscn")
	if packed == null:
		push_error("smoke: could not load main.tscn")
		_failed = true
		return
	_main = packed.instantiate()
	root.add_child(_main)
	current_scene = _main


func _process(delta: float) -> bool:
	if _measuring:
		if delta >= _max_delta and _world != null:
			_worst_support_usec = int(_world.get("last_support_usec"))
			_worst_collect_usec = int(_world.get("last_collect_usec"))
		_max_delta = maxf(_max_delta, delta)
		_measure_elapsed += delta
		_frames.append(delta * 1000.0)
		_frame_times.append(_measure_elapsed)
	if _phase == 4:
		return false
	_phase_time += delta
	match _phase:
		0:
			if _phase_time > 0.2:
				_check_static()
				_walk_start = _player.global_position
				Input.action_press("move_forward")
				_phase = 1
				_phase_time = 0.0
		1:
			# Walk towards the open door of the apartment block for 2.8 s.
			if _phase_time > 2.8:
				_check_door()
				_player.global_position = Vector3(24.0, 1.3, 13.0)
				_player.velocity = Vector3.ZERO
				_player.rotation = Vector3(0.0, PI, 0.0)
				_walk_start = _player.global_position
				_phase = 2
				_phase_time = 0.0
		2:
			# Collision must stop the player at the wall (world z = 18).
			if _phase_time > 2.0:
				Input.action_release("move_forward")
				_check_wall()
				_phase = 4
				_run_tests()
	return false


func _check_static() -> void:
	for action in [
		"move_forward", "move_back", "move_left", "move_right", "jump",
		"sprint", "fire", "pause", "weapon_1", "weapon_2", "weapon_3",
		"weapon_4", "weapon_5", "weapon_6", "weapon_7", "weapon_8", "weapon_9", "detonate", "reload", "reset_map",
		"toggle_fly", "fly_down", "slow_motion",
	]:
		if not InputMap.has_action(action):
			push_error("smoke: missing input action %s" % action)
			_failed = true
		elif InputMap.action_get_events(action).is_empty():
			push_error("smoke: input action %s has no events" % action)
			_failed = true
	print("smoke: input actions ok")

	_world = _main.get_node_or_null("VoxelWorld") as VoxelWorld
	_debris = _main.get_node_or_null("Debris")
	_hud = _main.get_node_or_null("HUD")
	_player = _main.get_node_or_null("Player") as CharacterBody3D
	_collapse = _main.get_node_or_null("Collapse")
	_fire = _main.get_node_or_null("Fire")
	if _world == null or _debris == null or _hud == null or _player == null or _collapse == null or _fire == null:
		push_error("smoke: main scene is missing a core node")
		_failed = true
		return

	var total := 0
	var rendered := 0
	for chunk in _world.chunks:
		total += chunk.live_cells()
		var mmi := chunk.get_node_or_null("Voxels") as MultiMeshInstance3D
		if mmi == null or mmi.multimesh == null:
			push_error("smoke: chunk without multimesh")
			_failed = true
		else:
			rendered += mmi.multimesh.visible_instance_count
	print("smoke: chunks=%d live_cells=%d rendered=%d" % [_world.chunks.size(), total, rendered])
	if total < 10000:
		push_error("smoke: city looks empty (%d cells)" % total)
		_failed = true

	var floating := _world.unsupported_count()
	print("smoke: support map ready, unsupported cells=%d" % floating)
	if floating > 0:
		push_error("smoke: the city is not stable at load (%d floating cells)" % floating)
		_failed = true

	var lights := 0
	for child in _world.get_children():
		if child is OmniLight3D:
			lights += 1
	print("smoke: interior lights=%d" % lights)

	_weapons = _player.get_node_or_null("Head/Camera/Weapons") as Node3D
	if _weapons == null:
		push_error("smoke: weapon system not attached to the camera")
		_failed = true
	else:
		for method in ["fire", "set_active", "detonate_c4", "charges_count", "charge_positions", "weapon_count", "ammo_of", "keys"]:
			if not _weapons.has_method(method):
				push_error("smoke: weapon system misses %s" % method)
				_failed = true
		if int(_weapons.call("weapon_count")) != 9:
			push_error("smoke: expected 9 weapons, got %d" % int(_weapons.call("weapon_count")))
			_failed = true
		var keys: Array = _weapons.call("keys")
		var ammo_report: Array = []
		for i in 9:
			ammo_report.append(_weapons.call("ammo_of", i))
		print("smoke: weapon keys=%s ammo=%s" % [str(keys), str(ammo_report)])
		if keys.size() != 9 or str(keys) != str(["1", "2", "3", "4", "5", "6", "7", "8", "9"]):
			push_error("smoke: weapon keys are not 1 to 9")
			_failed = true
		for i in [3, 5, 6, 7, 8]:
			if int(_weapons.call("ammo_of", i)) < 1:
				push_error("smoke: weapon %d starts without ammo" % (i + 1))
				_failed = true
		_test_no_orbital()
		if not int(_weapons.call("charges_count")) == 0:
			push_error("smoke: C4 charges at start")
			_failed = true
		_weapons.call("set_active", 0)
		if int(_weapons.get("active")) != 0:
			push_error("smoke: weapon switch to slot 1 failed")
			_failed = true
	for method in ["setup_weapons", "set_weapon", "set_cooldown", "set_goal"]:
		if not _hud.has_method(method):
			push_error("smoke: HUD misses %s" % method)
			_failed = true
	for method in ["worst_frame_ms", "total_fallen"]:
		if not _collapse.has_method(method):
			push_error("smoke: collapse manager misses %s" % method)
			_failed = true
	for method in ["ignite", "ignited_count", "burned_count"]:
		if not _fire.has_method(method):
			push_error("smoke: fire system misses %s" % method)
			_failed = true

	# Props must spawn, with at least ten fuel objects, and a hit must move one.
	var props := _main.get_node_or_null("Props")
	if props == null:
		push_error("smoke: no props node")
		_failed = true
	else:
		var prop_total := int(props.call("prop_count"))
		var fuel := int(props.call("fuel_total"))
		print("smoke: props=%d fuel=%d cars=%d lamps=%d fences=%d crates=%d tables=%d chairs=%d barrels=%d tanker=%d" % [
			prop_total, fuel, int(props.call("count_of", "car")), int(props.call("count_of", "lamp")),
			int(props.call("count_of", "fence")), int(props.call("count_of", "crate")),
			int(props.call("count_of", "table")), int(props.call("count_of", "chair")),
			int(props.call("count_of", "barrel")), int(props.call("count_of", "tanker")),
		])
		if prop_total < 24:
			push_error("smoke: too few props (%d)" % prop_total)
			_failed = true
		if fuel < 10:
			push_error("smoke: fewer than ten fuel objects (%d)" % fuel)
			_failed = true
		for need in [["car", 1], ["lamp", 2], ["fence", 4], ["crate", 4], ["table", 1], ["chair", 2], ["barrel", 8], ["tanker", 1]]:
			if int(props.call("count_of", need[0])) < int(need[1]):
				push_error("smoke: not enough props of kind %s" % need[0])
				_failed = true
		var moved_before := int(props.call("moved_count"))
		props.call("damage", Vector3(46.0, 0.55, 21.0), 1.4, 1.0)
		if int(props.call("moved_count")) <= moved_before:
			push_error("smoke: a hit crate did not move")
			_failed = true
	_hud.call("set_goal", 12.0, 2, 12)

	# Every generated sound must have data.
	var sounds := Sfx.prepare_all()
	var missing: Array[String] = []
	for sound_name in Sfx.NAMES:
		var sound := Sfx.stream(sound_name)
		if sound == null or sound.data.is_empty():
			missing.append(sound_name)
	print("smoke: sounds=%d missing=%d rocket_bytes=%d" % [sounds, missing.size(), Sfx.stream("rocket").data.size()])
	if sounds < 11 or not missing.is_empty():
		push_error("smoke: missing generated sounds: %s" % missing)
		_failed = true
	if _main.get_node_or_null("Sfx") == null:
		push_error("smoke: no audio node in the scene")
		_failed = true

	# Graphics settings must save and load, and the shake value with them.
	GameSettings.preset = 3
	GameSettings.window_mode = 2
	GameSettings.resolution = Vector2i(1600, 900)
	GameSettings.shake = 40
	GameSettings.reflections = false
	GameSettings.save_settings()
	GameSettings.preset = 0
	GameSettings.window_mode = 0
	GameSettings.resolution = Vector2i(1280, 720)
	GameSettings.shake = 100
	GameSettings.reflections = true
	GameSettings.load_settings()
	print("smoke: settings saved/loaded preset=%d window=%d res=%s shake=%d reflections=%s" % [
		GameSettings.preset, GameSettings.window_mode, GameSettings.resolution, GameSettings.shake, str(GameSettings.reflections),
	])
	if GameSettings.preset != 3 or GameSettings.window_mode != 2 or GameSettings.resolution != Vector2i(1600, 900):
		push_error("smoke: graphics settings did not survive save and load")
		_failed = true
	if GameSettings.shake != 40:
		push_error("smoke: the shake setting did not survive save and load (%d)" % GameSettings.shake)
		_failed = true
	if GameSettings.reflections:
		push_error("smoke: the reflections setting did not survive save and load")
		_failed = true
	# Put reflections back on for the lighting checks that follow.
	GameSettings.set_reflections(true, self)

	# MEDIUM must give real bounce light; HIGH adds reflections.
	var lighting := _main.get_node_or_null("Lighting")
	if lighting == null:
		push_error("smoke: no lighting node")
		_failed = true
	else:
		lighting.call("apply_preset", 1)
		var world_env := lighting.get_node_or_null("WorldEnvironment") as WorldEnvironment
		if world_env == null or world_env.environment == null:
			push_error("smoke: no environment")
			_failed = true
		else:
			var env := world_env.environment
			print("smoke: medium sdfgi=%s ssr=%s ssao=%s" % [env.sdfgi_enabled, env.ssr_enabled, env.ssao_enabled])
			if not env.sdfgi_enabled:
				push_error("smoke: SDFGI is off at MEDIUM")
				_failed = true
			lighting.call("apply_preset", 2)
			if not world_env.environment.ssr_enabled:
				push_error("smoke: SSR is off at HIGH")
				_failed = true
			# The Reflections option must remove SSR and sky reflected light.
			GameSettings.set_reflections(false, self)
			if world_env.environment.ssr_enabled or world_env.environment.reflected_light_source != Environment.REFLECTION_SOURCE_DISABLED:
				push_error("smoke: reflections off still leaves reflected surfaces on")
				_failed = true
			GameSettings.set_reflections(true, self)
			if not world_env.environment.ssr_enabled or world_env.environment.reflected_light_source != Environment.REFLECTION_SOURCE_SKY:
				push_error("smoke: reflections on did not restore SSR and sky reflected light")
				_failed = true
			print("smoke: reflections off/on ssr=%s source=%d" % [world_env.environment.ssr_enabled, world_env.environment.reflected_light_source])
			lighting.call("apply_preset", 1)

	# Version compare: older, same, newer and a broken file.
	var older := Updater.compare_versions("0.4.0", "0.5.0")
	var same := Updater.compare_versions("0.5.0", "0.5.0")
	var newer := Updater.compare_versions("0.5.1", "0.5.0")
	var broken := Updater.parse_version_json("{ this is not json")
	var broken_version := Updater.parse_version_json('{"version": "abc", "file": "VoxelDestruction.exe", "size": 5}')
	var good := Updater.parse_version_json('{"version": "0.6.0", "file": "VoxelDestruction.exe", "size": 1234}')
	var running := Updater.running_version()
	print("smoke: versions running=%s older=%d same=%d newer=%d broken=%s good=%s" % [
		running, older, same, newer, broken.is_empty(), good.get("version", ""),
	])
	if older != -1 or same != 0 or newer != 1:
		push_error("smoke: version compare is wrong")
		_failed = true
	if not broken.is_empty() or not broken_version.is_empty():
		push_error("smoke: a broken version.json must give no update")
		_failed = true
	if good.get("version", "") != "0.6.0" or int(good.get("size", 0)) != 1234:
		push_error("smoke: a good version.json did not parse")
		_failed = true
	if running != EXPECTED_VERSION or Updater.compare_versions(EXPECTED_VERSION, running) != 0:
		push_error("smoke: running version is not %s (%s)" % [EXPECTED_VERSION, running])
		_failed = true
	if _main.get_node_or_null("Updater") == null or not _hud.has_method("on_update_found"):
		push_error("smoke: updater is not wired")
		_failed = true
	# The panel must take the update states without an error.
	_hud.call("on_update_found", "0.6.0")
	_hud.call("on_update_progress", 50, 100)
	_hud.call("on_update_failed", "Update failed. The old game still works.")
	_hud.call("on_update_none")
	print("smoke: update panel took found, progress, failed and none")

	# The swap helper must wait, stage, check and move, and stay ASCII.
	var updater := _main.get_node_or_null("Updater")
	if updater == null or not updater.has_method("report_last_result"):
		push_error("smoke: update helper support is missing")
		_failed = true
	else:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://update"))
		var helper_path := "user://update/test_helper.cmd"
		var wrote := bool(updater.call("_write_cmd", ProjectSettings.globalize_path(helper_path)))
		var text := ""
		if wrote:
			var helper := FileAccess.open(helper_path, FileAccess.READ)
			if helper != null:
				text = helper.get_as_text()
				helper.close()
		for needle in ["tasklist /FI \"PID eq", "%~dp2", "copy /Y", "move /Y", "start \"\""]:
			if not text.contains(needle):
				push_error("smoke: update helper misses %s" % needle)
				_failed = true
		for i in text.length():
			if text.unicode_at(i) > 127:
				push_error("smoke: update helper is not ASCII")
				_failed = true
				break
		DirAccess.remove_absolute(ProjectSettings.globalize_path(helper_path))
		print("smoke: update helper script ok")

	# Leave MEDIUM saved for the normal game start.
	GameSettings.preset = 1
	GameSettings.window_mode = 0
	GameSettings.resolution = Vector2i(1920, 1080)
	GameSettings.reflections = true
	GameSettings.save_settings()


func _check_door() -> void:
	var pos := _player.global_position
	var dist := pos.distance_to(_walk_start)
	print("smoke: walk start=%s end=%s moved=%.2f on_floor=%s" % [_walk_start, pos, dist, _player.is_on_floor()])
	if dist < 2.0:
		push_error("smoke: player did not walk")
		_failed = true
	if pos.y < 0.5:
		push_error("smoke: player fell through the world")
		_failed = true
	if pos.z < 19.5:
		push_error("smoke: player could not enter through the door (z=%.2f)" % pos.z)
		_failed = true


func _check_wall() -> void:
	var pos := _player.global_position
	print("smoke: wall test end=%s on_floor=%s" % [pos, _player.is_on_floor()])
	if pos.z > 18.0:
		push_error("smoke: player walked through the wall (z=%.2f)" % pos.z)
		_failed = true
	if pos.z < 13.5:
		push_error("smoke: player did not move towards the wall (z=%.2f)" % pos.z)
		_failed = true


func _press_v() -> void:
	var event := InputEventKey.new()
	event.physical_keycode = KEY_V
	event.pressed = true
	Input.parse_input_event(event)
	var release := InputEventKey.new()
	release.physical_keycode = KEY_V
	release.pressed = false
	Input.parse_input_event(release)


func _check_fly() -> void:
	var start := _player.global_position
	_press_v()
	await _wait(0.2)
	var fly_label := _hud.find_child("FlyMode", true, false) as Label
	var entered := bool(_player.get("flying"))
	var layer := _player.collision_layer
	var label_on := fly_label != null and fly_label.visible
	print("smoke: fly entered=%s layer=%d label=%s" % [str(entered), layer, str(label_on)])
	if not entered:
		push_error("smoke: the V key did not enter fly mode")
		_failed = true
	if layer != 0:
		push_error("smoke: fly mode kept the body collision")
		_failed = true
	if not label_on:
		push_error("smoke: the HUD did not show the fly label")
		_failed = true
	Input.action_press("jump")
	await _wait(0.6)
	Input.action_release("jump")
	var up := _player.global_position.y - start.y
	print("smoke: fly up=%.2f" % up)
	if up < 1.0:
		push_error("smoke: fly mode did not lift the player")
		_failed = true
	var top := _player.global_position.y
	Input.action_press("fly_down")
	await _wait(0.9)
	Input.action_release("fly_down")
	var down := top - _player.global_position.y
	print("smoke: fly down=%.2f" % down)
	if down < 0.2:
		push_error("smoke: Ctrl did not lower the player in fly mode")
		_failed = true
	Input.action_press("move_forward")
	await _wait(0.4)
	var slow := _player.velocity.length()
	Input.action_press("sprint")
	await _wait(0.4)
	var fast := _player.velocity.length()
	Input.action_release("sprint")
	Input.action_release("move_forward")
	print("smoke: fly speed slow=%.1f fast=%.1f" % [slow, fast])
	if fast < slow * 1.3:
		push_error("smoke: Shift did not speed up fly mode")
		_failed = true
	_player.global_position = Vector3(127.6, 6.0, 64.0)
	_player.velocity = Vector3.ZERO
	await _wait(0.15)
	print("smoke: fly clamp x=%.2f" % _player.global_position.x)
	if _player.global_position.x > 127.51:
		push_error("smoke: fly mode left the world (x=%.2f)" % _player.global_position.x)
		_failed = true
	# A landing inside a wall must not restore the walk body.
	_player.global_position = Vector3(24.0, 3.0, 18.0)
	_player.velocity = Vector3.ZERO
	await _wait(0.15)
	_press_v()
	await _wait(0.2)
	if not bool(_player.get("flying")):
		push_error("smoke: fly mode landed inside a wall")
		_failed = true
	# Move to a clear spot, then land for real.
	_player.global_position = start
	_player.velocity = Vector3.ZERO
	_press_v()
	await _wait(0.25)
	if bool(_player.get("flying")) or _player.collision_layer != 2:
		push_error("smoke: fly mode did not return to walking")
		_failed = true
	if fly_label != null and fly_label.visible:
		push_error("smoke: the HUD kept the fly label")
		_failed = true
	_player.global_position = start
	_player.velocity = Vector3.ZERO


func _run_tests() -> void:
	await _check_fly()
	await _test_barrel()
	await _run_weapons()
	await _test_collapse()
	await _test_c4_fall()
	await _test_fire()
	await _test_torpedo_drop()
	await _test_full_collapse()
	await _test_secondary_break()
	await _test_blast_parts()
	await _test_steel_frame()
	await _test_reset()

	_test_shake()
	_test_hud_layout()
	_check_pause()
	print("SMOKE_RESULT: %s" % ("FAIL" if _failed else "OK"))
	quit(1 if _failed else 0)


func _run_weapons() -> void:
	for i in WEAPON_NAMES.size():
		if _weapons == null:
			break
		_teleport(SPOTS[i], PI)
		_weapons.call("set_active", i)
		if int(_weapons.get("active")) != i:
			push_error("smoke: could not switch to weapon %d" % (i + 1))
			_failed = true
		await _wait(0.20)

		if i == 0 or i == 3 or i == 8:
			# The hammer, nuke and torpedo start on a clean body field, so
			# barrel debris cannot block the hammer ray or fill the body cap.
			# The Singularity keeps its field: its pull check needs loose bodies.
			_debris.call("reset_all")
		var cells_before := _world.destroyed_total
		var debris_before := int(_debris.call("spawned_count"))
		var ammo_before := int(_weapons.call("ammo_of", i))
		var pulled_before := int(_debris.call("pulled_total"))
		if i == 3 or i == 7 or i == 8:
			_max_delta = 0.0
			_frames.clear()
			_measuring = true
			_debris.call("reset_stats")
		await _fire_weapon(i)
		if i == 7:
			# Seed after the orb has stuck, so the fresh bodies meet the active
			# pull instead of settling on the street first.
			await _wait(0.30)
			var orb: Node3D = null
			for node in get_nodes_in_group("singularity"):
				orb = node as Node3D
			_seed_pull_bodies(orb.global_position if orb != null else SPOTS[i])
		await _wait(WAITS[i])
		if i == 3 or i == 7 or i == 8:
			_measuring = false

		var cells := _world.destroyed_total - cells_before
		var spawned := int(_debris.call("spawned_count")) - debris_before
		var ammo_after := int(_weapons.call("ammo_of", i))
		print("smoke: weapon %d %s cells_removed=%d debris_made=%d live_debris=%d ammo=%d->%d" % [
			i + 1, WEAPON_NAMES[i], cells, spawned, int(_debris.call("live_count")), ammo_before, ammo_after,
		])
		if cells <= 0:
			push_error("smoke: weapon %d (%s) removed no cells" % [i + 1, WEAPON_NAMES[i]])
			_failed = true
		if spawned <= 0:
			push_error("smoke: weapon %d (%s) made no debris" % [i + 1, WEAPON_NAMES[i]])
			_failed = true
		if ammo_before > 0 and ammo_after >= ammo_before:
			push_error("smoke: weapon %d (%s) did not use ammo" % [i + 1, WEAPON_NAMES[i]])
			_failed = true
		if i == 7:
			var pulled := int(_debris.call("pulled_total")) - pulled_before
			print("smoke: singularity bodies_pulled=%d" % pulled)
			if pulled < 12:
				push_error("smoke: the singularity pulled only %d bodies" % pulled)
				_failed = true
			var inward := int(_debris.call("pulled_inward"))
			print("smoke: singularity inward=%d" % inward)
			if inward < 8:
				push_error("smoke: only %d pulled bodies moved closer to the well" % inward)
				_failed = true
		if i == 7 or i == 8:
			var worst := _max_delta * 1000.0
			var p95 := _frame_p95()
			print("smoke: weapon %d frame worst_ms=%.2f p95_ms=%.2f debris_script_ms=%.2f" % [
				i + 1, worst, p95, float(_debris.call("worst_ms")),
			])
			if worst > 160.0 or p95 > 40.0:
				push_error("smoke: weapon %d is over the frame budget (worst %.2f ms, p95 %.2f ms)" % [i + 1, worst, p95])
				_failed = true
		if i == 3:
			await _check_nuke_batches()


## Puts sixteen loose cells on the street in front of the stuck orb, inside the
## Singularity's pull radius, so the inward-pull check has bodies to move.
## The old seed used spot + (0, 0, -8): behind the player and about 18 m from
## the orb, outside the 12 m radius, so it never reached the well at all.
func _seed_pull_bodies(centre: Vector3) -> void:
	var groups: Array[Dictionary] = []
	var base := centre + Vector3(-0.9, 0.0, -6.2)
	for k in 16:
		var x := base.x + float(k % 4) * 0.6
		var z := base.z + float(k / 4) * 0.6
		var cell := Vector3i(int(floor(x / 0.5)), 2, int(floor(z / 0.5)))
		groups.append({
			"center": Vector3(cell) * 0.5 + Vector3.ONE * 0.25,
			"size": Vector3.ONE * 0.5,
			"material": VoxelMaterials.CONCRETE,
			"count": 1,
			"cells": [cell],
		})
	_debris.call("spawn_chunks", groups)


func _fire_weapon(index: int) -> void:
	if index == 2:
		_weapons.call("fire")
		_player.rotation.y = PI - 0.30
		await _wait(0.26)
		await _wait_c4_ready()
		_weapons.call("fire")
		_player.rotation.y = PI + 0.30
		await _wait(0.26)
		await _wait_c4_ready()
		_weapons.call("fire")
		_player.rotation.y = PI
		await _wait(0.10)
		var charges := int(_weapons.call("charges_count"))
		print("smoke: c4 charges placed=%d" % charges)
		if charges != 3:
			push_error("smoke: expected 3 C4 charges, got %d" % charges)
			_failed = true
		_weapons.call("detonate_c4")
		if not int(_weapons.call("charges_count")) == 0:
			push_error("smoke: C4 charges were not cleared")
			_failed = true
		return
	_weapons.call("fire")


## Wait until the C4 cooldown is really over, so a slow frame cannot make the
## test place two charges instead of three.
func _wait_c4_ready() -> void:
	var guard := 0
	while not bool(_weapons.call("ready_to_fire", 2)) and guard < 120:
		await _wait(0.03)
		guard += 1


## The nuke must damage in stages, each stage small enough for the frame, and
## it must remove a very large number of cells. Also proves the laser is gone.
func _check_nuke_batches() -> void:
	var strike: Node = get_first_node_in_group("nuke_strike")
	if strike == null:
		push_error("smoke: the nuke did not start a staged strike")
		_failed = true
		return
	var stages := int(strike.call("stages_done"))
	var worst := float(strike.call("worst_stage_ms"))
	var cells := int(strike.call("cells_removed"))
	var debris_ms := float(_debris.call("worst_ms"))
	var fill := float(BlastFX.last_fill)
	var quads := int(BlastFX.last_quads)
	print("smoke: nuke stages=%d worst_stage_ms=%.2f carve_ms=%.2f cells=%d frame_ms=%.2f debris_script_ms=%.2f fill=%.0fm2 quads=%d" % [
		stages, worst, float(strike.call("worst_carve_ms")), cells, _max_delta * 1000.0, debris_ms, fill, quads,
	])
	# Puff budget for the whole nuke blast, every layer: 3200 m2 of transparent
	# fill and 260 quads (v0.8.0 was 5458 m2 and 252 quads).
	if fill > 3200.0 or quads > 260:
		push_error("smoke: nuke blast fill is over budget (%.0f m2, %d quads)" % [fill, quads])
		_failed = true
	if stages < 5:
		push_error("smoke: the nuke ran only %d stages" % stages)
		_failed = true
	if cells < 1500:
		push_error("smoke: the nuke removed only %d cells" % cells)
		_failed = true
	if worst <= 0.0 or worst > 20.0:
		push_error("smoke: one nuke stage took %.2f ms" % worst)
		_failed = true
	if _max_delta * 1000.0 > 160.0:
		push_error("smoke: the nuke frame took %.1f ms" % (_max_delta * 1000.0))
		_failed = true
	if debris_ms > 20.0:
		push_error("smoke: nuke debris script cost is %.2f ms in one frame" % debris_ms)
		_failed = true


## Nothing of the orbital laser may be left: no file, no key, no code word.
func _test_no_orbital() -> void:
	if FileAccess.file_exists("res://scripts/weapon/orbital_strike.gd"):
		push_error("smoke: orbital_strike.gd still exists")
		_failed = true
	var stack: Array[String] = ["res://scripts"]
	var hits: Array[String] = []
	while not stack.is_empty():
		var folder: String = stack.pop_back()
		for file in DirAccess.get_files_at(folder):
			var path := folder + "/" + str(file)
			if not path.ends_with(".gd"):
				continue
			var text := FileAccess.get_file_as_string(path).to_lower()
			if text.contains("orbital") or text.contains("laser"):
				hits.append(path)
		for sub in DirAccess.get_directories_at(folder):
			stack.append(folder + "/" + str(sub))
	print("smoke: orbital laser code hits=%d" % hits.size())
	if not hits.is_empty():
		push_error("smoke: orbital laser code is left in %s" % str(hits))
		_failed = true


## A gas barrel must come loose, fly and explode.
func _test_barrel() -> void:
	var barrels := _world.live_gas_barrels()
	if barrels.is_empty():
		print("smoke: no live gas barrel left")
		return
	var target: Vector3 = barrels[0]
	_teleport(Vector3(target.x, 1.3, target.z - 6.0), PI)
	_weapons.call("set_active", 1)
	await _wait(0.25)
	var before := int(_debris.call("barrel_explosions"))
	_weapons.call("fire")
	await _wait(3.0)
	var after := int(_debris.call("barrel_explosions"))
	print("smoke: gas barrel explosions=%d" % (after - before))
	if after <= before:
		push_error("smoke: the gas barrel did not explode")
		_failed = true


## One rocket at the base of the north apartment wall: the wall above the hole
## must lose support and fall, and nothing may hang over the hole afterwards.
func _test_collapse() -> void:
	_teleport(Vector3(14.0, 1.3, 41.4), 0.0)
	_weapons.call("set_active", 1)
	await _wait(0.25)

	var cells_before := _world.destroyed_total
	var fell_before := _world.collapsed_total
	var debris_before := int(_debris.call("spawned_count"))
	_weapons.call("fire")
	await _wait(2.6)

	var removed := _world.destroyed_total - cells_before
	var fell := _world.collapsed_total - fell_before
	var made := int(_debris.call("spawned_count")) - debris_before
	var floating := _world.floating_cells(AABB(Vector3(11.0, 1.0, 37.4), Vector3(6.5, 13.0, 1.2)))
	print("smoke: rocket at base cells_removed=%d cells_fell=%d debris_made=%d floating=%d" % [
		removed, fell, made, floating,
	])
	if fell <= 0:
		push_error("smoke: the wall above the hole did not fall")
		_failed = true
	if made <= 0:
		push_error("smoke: no debris from the collapse")
		_failed = true
	if floating > 0:
		push_error("smoke: %d floating cells left over the hole" % floating)
		_failed = true


## A C4 charge on a wall must fall when the wall behind it is destroyed.
func _test_c4_fall() -> void:
	_teleport(Vector3(28.0, 1.3, 38.8), PI)
	_weapons.call("set_active", 2)
	await _wait(0.25)
	var cam := _player.get_node("Head/Camera") as Camera3D
	var eye := cam.global_position
	var forward := -cam.global_basis.z
	_weapons.call("fire")
	await _wait(0.25)
	var before: Array = _weapons.call("charge_positions")
	if before.is_empty():
		push_error("smoke: C4 charge was not placed")
		_failed = true
		return
	var start_y: float = before[0].y

	_weapons.call("set_active", 1)
	await _wait(0.25)
	_weapons.call("fire")
	await _wait(2.4)

	var after: Array = _weapons.call("charge_positions")
	var end_y := -100.0
	if not after.is_empty():
		end_y = after[0].y
	print("smoke: c4 fall start_y=%.2f end_y=%.2f" % [start_y, end_y])
	if after.is_empty():
		push_error("smoke: C4 charge vanished")
		_failed = true
	elif end_y > start_y - 0.3:
		push_error("smoke: C4 charge did not fall")
		_failed = true
	_weapons.call("detonate_c4")


## Fire on the wood warehouse must spread through the wood in 5 s.
func _test_fire() -> void:
	var wood := _find_wood(Vector3(9.0, 2.0, 46.0), 3.0)
	if wood == Vector3.ZERO:
		push_error("smoke: no wood found near the warehouse")
		_failed = true
		return
	var before := int(_fire.call("ignited_count"))
	var burned_before := int(_fire.call("burned_count"))
	var charred_before := int(_fire.call("charred_count"))
	_fire.call("ignite", wood, 1.5)
	await _wait(5.0)
	var spread := int(_fire.call("ignited_count")) - before
	var burned := int(_fire.call("burned_count")) - burned_before
	var charred := int(_fire.call("charred_count")) - charred_before
	print("smoke: fire spread cells=%d burned=%d charred=%d burning=%d" % [
		spread, burned, charred, int(_fire.call("burning_count")),
	])
	if spread < 3:
		push_error("smoke: fire did not spread")
		_failed = true


## Fires the tunnel torpedo under the wooden house through the open door. The
## house must lose support and drop, the tunnel must stay open, and no cell may
## hang over the new hole.
func _test_torpedo_drop() -> void:
	var x := 34.0
	var z := 17.0
	var top_before := _column_top(x, z)
	var fell_before := _world.collapsed_total
	_teleport(Vector3(34.0, 1.3, 8.0), PI)
	_player.set("_pitch", deg_to_rad(-28.5))
	await _wait(0.35)
	_weapons.call("set_active", 8)
	await _wait(0.25)
	if int(_weapons.call("ammo_of", 8)) <= 0:
		await _wait(7.5)
	# The under-house shot gets a clean field. Leftover rubble from the earlier
	# weapons would sit on the body cap and make this frame depend on them.
	_debris.call("reset_all")
	_debris.call("reset_stats")
	_max_delta = 0.0
	_frames.clear()
	_frame_times.clear()
	_measure_elapsed = 0.0
	_worst_support_usec = 0
	_worst_collect_usec = 0
	_measuring = true
	_weapons.call("fire")
	await _wait(8.0)
	_measuring = false
	var worst_at := 0.0
	for i in _frames.size():
		if _frames[i] >= _max_delta * 1000.0 - 0.01:
			worst_at = _frame_times[i]
	print("smoke: torpedo drop frame worst_ms=%.2f at=%.2fs p95_ms=%.2f debris_script_ms=%.2f support_ms=%.2f collect_ms=%.2f" % [
		_max_delta * 1000.0, worst_at, _frame_p95(), float(_debris.call("worst_ms")),
		float(_worst_support_usec) / 1000.0, float(_worst_collect_usec) / 1000.0,
	])
	if _max_delta * 1000.0 > 50.0 or _frame_p95() > 40.0:
		push_error("smoke: the torpedo under-house shot is over the frame budget")
		_failed = true

	var fell := _world.collapsed_total - fell_before
	var top_after := _column_top(x, z)
	var entry := _world.cell_material_at(Vector3(34.0, 1.3, 11.6))
	var tunnel := _world.cell_material_at(Vector3(34.0, 0.5, 15.0))
	var chamber := _world.cell_material_at(Vector3(34.0, 0.5, 21.0))
	var floating := _world.floating_cells(AABB(Vector3(28.0, 0.0, 11.0), Vector3(12.0, 10.0, 12.0)))
	print("smoke: torpedo drop fell=%d top=%.1f->%.1f entry=%d tunnel=%d chamber=%d floating=%d" % [
		fell, top_before, top_after, entry, tunnel, chamber, floating,
	])
	if fell < 100:
		push_error("smoke: the house did not fall after the torpedo (%d cells)" % fell)
		_failed = true
	if top_after >= top_before - 0.8:
		push_error("smoke: the house roof did not drop (%.1f -> %.1f)" % [top_before, top_after])
		_failed = true
	if entry != 0 or tunnel != 0 or chamber != 0:
		push_error("smoke: the tunnel mouth or the chamber is not open (entry=%d tunnel=%d chamber=%d)" % [entry, tunnel, chamber])
		_failed = true
	if floating > 0:
		push_error("smoke: %d cells hang over the torpedo hole" % floating)
		_failed = true
	# Start the next heavy test clean: a full debris field would sit on the
	# body cap and make its frame cost depend on the weapon tests before it.
	_debris.call("reset_all")
	_player.set("_pitch", 0.0)


## A metal-framed corner building must lose support when the well loads it.
func _test_steel_frame() -> void:
	_main.call("reset_map")
	await _wait(0.45)
	var box := AABB(Vector3(55.0, 0.0, 39.0), Vector3(10.0, 14.0, 9.0))
	var before := _count_material(box, VoxelMaterials.METAL)
	_teleport(Vector3(53.5, 1.3, 43.0), -PI / 2.0)
	_player.set("_pitch", 0.0)
	_weapons.call("set_active", 7)
	await _wait(0.25)
	if int(_weapons.call("ammo_of", 7)) <= 0:
		await _wait(6.5)
	_weapons.call("fire")
	await _wait(3.2)
	var after := _count_material(box, VoxelMaterials.METAL)
	var strained := 0
	var unsupported := 0
	for gz in range(int(floor(box.position.z / 0.5)), int(ceil((box.position.z + box.size.z) / 0.5))):
		for gy in range(int(floor(box.position.y / 0.5)), int(ceil((box.position.y + box.size.y) / 0.5))):
			for gx in range(int(floor(box.position.x / 0.5)), int(ceil((box.position.x + box.size.x) / 0.5))):
				if _world.cell_material(gx, gy, gz) != VoxelMaterials.METAL:
					continue
				if _world.strain_at_cell(gx, gy, gz) > 0.0:
					strained += 1
					if not _world.is_supported_cell(gx, gy, gz):
						unsupported += 1
	print("smoke: steel frame metal=%d->%d removed=%d fell=%d strain_cells=%d unsupported=%d" % [
		before, after, before - after, _world.collapsed_total, strained, unsupported,
	])
	if before <= 0:
		push_error("smoke: the steel frame test found no metal")
		_failed = true
	elif before - after < 10:
		push_error("smoke: the singularity left the steel frame almost untouched")
		_failed = true
	if strained <= 0:
		push_error("smoke: the singularity put no strain on the steel frame")
		_failed = true


func _count_material(box: AABB, mat: int) -> int:
	var count := 0
	for gz in range(int(floor(box.position.z / 0.5)), int(ceil((box.position.z + box.size.z) / 0.5))):
		for gy in range(int(floor(box.position.y / 0.5)), int(ceil((box.position.y + box.size.y) / 0.5))):
			for gx in range(int(floor(box.position.x / 0.5)), int(ceil((box.position.x + box.size.x) / 0.5))):
				if _world.cell_material(gx, gy, gz) == mat:
					count += 1
	return count


## The nine chips must fit their own text. Checked in the 1920 canvas and the
## screen size at the smallest and largest resolution.
func _test_hud_layout() -> void:
	var labels: Array = _hud.get("_slot_labels")
	var worst_text := 0.0
	for i in labels.size():
		var label: Label = labels[i]
		var font := label.get_theme_font("font")
		var fs := label.get_theme_font_size("font_size")
		var w := font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		worst_text = maxf(worst_text, w)
		if w > label.size.x - 2.0:
			push_error("smoke: HUD slot %d text is %.1f px in %.0f px" % [i + 1, w, label.size.x])
			_failed = true
		if i > 0:
			var prev: Label = labels[i - 1]
			if prev.position.x + prev.size.x > label.position.x:
				push_error("smoke: HUD slots %d and %d overlap" % [i, i + 1])
				_failed = true
	var hint: Label = _hud.get_node_or_null("Root/NewKeys")
	if hint != null:
		var hf := hint.get_theme_font("font")
		var hs := hint.get_theme_font_size("font_size")
		var hw := hf.get_string_size(hint.text, HORIZONTAL_ALIGNMENT_LEFT, -1, hs).x
		if hw > hint.size.x:
			push_error("smoke: HUD key hint is %.1f px in %.0f px" % [hw, hint.size.x])
			_failed = true
	var chips: Control = _hud.get("_chips")
	var cr := chips.get_global_rect()
	if cr.position.x < 0.0 or cr.end.x > 1920.0:
		push_error("smoke: HUD slots leave the 1920 canvas (%s)" % str(cr))
		_failed = true
	for res in [Vector2i(1280, 720), Vector2i(2560, 1440)]:
		var scale := minf(float(res.x) / 1920.0, float(res.y) / 1080.0)
		var left := cr.position.x * scale
		var right := cr.end.x * scale
		if left < -0.5 or right > float(res.x) + 0.5:
			push_error("smoke: HUD slots leave the %s screen (%s)" % [str(res), str(cr)])
			_failed = true
		var slot_font := 0.0
		for label in labels:
			slot_font = maxf(slot_font, float(label.get_theme_font_size("font_size")) * scale)
		if slot_font < 8.0:
			push_error("smoke: HUD slot font is %.1f px at %s" % [slot_font, str(res)])
			_failed = true
		print("smoke: hud @%s scale=%.3f slot_font=%.1f screen_chips=%.0f" % [
			str(res), scale, slot_font, right,
		])
	var text_before: Array[String] = []
	for label in labels:
		text_before.append(label.text)
	GameSettings.set_preset(0, self)
	for i in labels.size():
		if labels[i].text != text_before[i]:
			push_error("smoke: HUD text changed at LOW")
			_failed = true
	GameSettings.set_preset(3, self)
	for i in labels.size():
		if labels[i].text != text_before[i]:
			push_error("smoke: HUD text changed at ULTRA")
			_failed = true
	GameSettings.set_preset(1, self)
	print("smoke: hud slots=%d max_text=%.1f px in 77 px, chips=%s, hint=%s" % [
		labels.size(), worst_text, str(cr),
		"none" if hint == null else "%.1f/%.0f" % [hint.get_theme_font("font").get_string_size(hint.text, HORIZONTAL_ALIGNMENT_LEFT, -1, hint.get_theme_font_size("font_size")).x, hint.size.x],
	])


## Highest solid cell in one column, as a world height. Used to prove a drop.
func _column_top(x: float, z: float) -> float:
	var gx := int(floor(x / 0.5))
	var gz := int(floor(z / 0.5))
	for y in range(63, -1, -1):
		if _world.cell_material(gx, y, gz) != 0:
			return (float(y) + 0.5) * 0.5
	return 0.0


func _frame_p95() -> float:
	var values: Array = _frames.duplicate()
	if values.is_empty():
		return 0.0
	values.sort()
	var index := clampi(int(ceil(float(values.size()) * 0.95)) - 1, 0, values.size() - 1)
	return float(values[index])


## Cuts the base of all four apartment walls with rockets and times the fall.
func _test_full_collapse() -> void:
	var sides := [
		{"pos": Vector3(18.0, 1.3, 14.6), "yaw": PI, "right": Vector3(1.0, 0.0, 0.0)},
		{"pos": Vector3(18.0, 1.3, 41.4), "yaw": 0.0, "right": Vector3(1.0, 0.0, 0.0)},
		{"pos": Vector3(6.6, 1.3, 28.0), "yaw": -PI / 2.0, "right": Vector3(0.0, 0.0, 1.0)},
		{"pos": Vector3(29.4, 1.3, 28.0), "yaw": PI / 2.0, "right": Vector3(0.0, 0.0, 1.0)},
	]
	_weapons.call("set_active", 1)
	var fell_before := _world.collapsed_total
	var dust_before := int((_world.call("look_stats") as Dictionary)["dust"])
	var dust_calls_before := int(_collapse.call("dust_calls"))
	_debris.call("reset_stats")
	# Let the launcher equip frame finish before the window opens, so a
	# setup frame delta is not counted as a collapse frame.
	await _wait(0.05)
	_max_delta = 0.0
	_measuring = true
	for side in sides:
		for k in 4:
			var offset: float = (k - 1.5) * 4.0
			_teleport(side["pos"] + side["right"] * offset, side["yaw"])
			await _wait(0.15)
			_weapons.call("fire")
			await _wait(1.2)
	await _wait(6.0)
	_measuring = false

	var fell := _world.collapsed_total - fell_before
	var worst := float(_collapse.call("worst_frame_ms"))
	var debris_ms := float(_debris.call("worst_ms"))
	print("smoke: full collapse cells_fell=%d worst_pass_ms=%.2f worst_frame_ms=%.2f debris_live=%d debris_spawned=%d debris_script_ms=%.2f merged=%d heap=%d op=%s impact=%.2fms split=%.2fms" % [
		fell, worst, _max_delta * 1000.0, int(_debris.call("live_count")), int(_debris.call("spawned_count")),
		debris_ms, int(_debris.call("merged_count")), int(_debris.call("heap_pieces")), String(_debris.call("worst_op")),
		float(_debris.call("worst_impact_ms")), float(_debris.call("worst_split_ms")),
	])
	if fell <= 0:
		push_error("smoke: the full collapse removed no cells")
		_failed = true
	if worst <= 0.0:
		push_error("smoke: no collapse frame time recorded")
		_failed = true
	if debris_ms > 20.0:
		push_error("smoke: debris script cost is %.2f ms in one frame (gate 20.0)" % debris_ms)
		_failed = true
	# Real collapse dust from the firing path: the collapse manager must call
	# dust_area at the fallen front and the world dust cells must grow.
	var dust_calls := int(_collapse.call("dust_calls")) - dust_calls_before
	var dust_after := int((_world.call("look_stats") as Dictionary)["dust"])
	var dust_centre: Vector3 = _collapse.call("last_dust_centre")
	print("smoke: collapse dust calls=%d world_dust_before=%d world_dust_after=%d centre=%.1f,%.1f,%.1f" % [
		dust_calls, dust_before, dust_after, dust_centre.x, dust_centre.y, dust_centre.z,
	])
	if dust_calls <= 0:
		push_error("smoke: the real full collapse made no dust_area call")
		_failed = true
	if dust_after <= dust_before:
		push_error("smoke: world dust cells did not grow in the full collapse (%d -> %d)" % [dust_before, dust_after])
		_failed = true
	if not dust_centre.is_finite() or dust_centre.length_squared() < 0.01:
		push_error("smoke: no finite collapse front centre for the dust")
		_failed = true


## One big slab dropped on the road must break into smaller pieces.
func _test_secondary_break() -> void:
	var before := int(_debris.call("split_count"))
	var cells: Array[Vector3i] = []
	for x in 4:
		for z in 4:
			cells.append(Vector3i(66 + x, 12, 6 + z))
	var group := {
		"cells": cells,
		"center": Vector3(34.0, 6.25, 4.0),
		"size": Vector3(2.0, 0.5, 2.0),
		"material": VoxelMaterials.CONCRETE,
		"count": cells.size(),
	}
	_debris.call("spawn_chunks", [group])
	await _wait(3.6)
	var splits := int(_debris.call("split_count")) - before
	var settled := int(_debris.call("settled_count"))
	var merged := int(_debris.call("merged_count"))
	var heap := int(_debris.call("heap_pieces"))
	print("smoke: secondary break pieces=%d settled=%d merged=%d heap_cells=%d" % [splits, settled, merged, heap])
	if splits < 2:
		push_error("smoke: a hard landing did not break the piece (%d new pieces)" % splits)
		_failed = true
	if merged <= 0 or heap <= 0:
		push_error("smoke: resting rubble was not merged into the still heap")
		_failed = true


## One rocket must make a hot core, smoke, a shock ring and real debris.
func _test_blast_parts() -> void:
	BlastFX.stats = {"core": 0, "smoke": 0, "ring": 0, "sparks": 0, "dust": 0}
	var rubble_before := int(_debris.call("rubble_made"))
	_teleport(Vector3(22.0, 1.3, 12.0), PI)
	_weapons.call("set_active", 1)
	await _wait(0.25)
	_weapons.call("fire")
	await _wait(1.4)
	var core := int(BlastFX.stats.get("core", 0))
	var smoke := int(BlastFX.stats.get("smoke", 0))
	var ring := int(BlastFX.stats.get("ring", 0))
	var made := int(_debris.call("rubble_made")) - rubble_before
	print("smoke: blast core=%d smoke=%d ring=%d debris_pieces=%d" % [core, smoke, ring, made])
	if core < 1 or smoke < 1 or ring < 1:
		push_error("smoke: the blast is missing a part")
		_failed = true
	if made < 1:
		push_error("smoke: the blast made no debris")
		_failed = true


## RESET MAP must put every cell and prop back, clear debris and fire, zero
## the goal and return the player to the start, in under one second.
func _test_reset() -> void:
	# RESET MAP must leave fly mode and return to the start.
	_press_v()
	await _wait(0.15)
	_player.global_position = Vector3(60.0, 10.0, 60.0)
	_player.velocity = Vector3.ZERO
	await _wait(0.1)
	var initial := int(_world.initial_cell_count)
	var destroyable := int(_world.destroyable_total)
	var props_node := _main.get_node("Props")
	var props_before := int(props_node.call("prop_count"))
	var tanker := props_node.get_node_or_null("Prop_tanker")
	if tanker != null:
		props_node.call("explode_prop", tanker)
		await _wait(0.2)
		if int(props_node.call("fuel_destroyed")) < 1 or tanker.visible:
			push_error("smoke: an exploded prop was not hidden and counted")
			_failed = true
	# A rocket in flight and an orbital strike still charging must not live
	# through the reset and damage the fresh map.
	_teleport(Vector3(22.0, 1.3, 12.0), PI)
	_weapons.call("set_active", 1)
	await _wait(0.25)
	_weapons.call("fire")
	_weapons.call("set_active", 3)
	await _wait(0.12)
	_weapons.call("fire")
	await _wait(0.08)
	var started := Time.get_ticks_usec()
	_main.call("reset_map")
	var elapsed := float(Time.get_ticks_usec() - started) / 1000.0
	await _wait(3.0)
	var late_damage := int(_world.destroyed_total)
	if late_damage != 0:
		push_error("smoke: a blast in flight damaged the map after reset (%d cells)" % late_damage)
		_failed = true
	var live := int(_world.call("live_cell_count"))
	var debris_live := int(_debris.call("live_count"))
	var burning := int(_fire.call("burning_count"))
	var props_after := int(props_node.call("prop_count"))
	var percent := float(_world.call("destroy_percent"))
	var pos := _player.global_position
	print("smoke: reset ms=%.1f live=%d initial=%d destroyable=%d debris=%d fire=%d props=%d->%d pct=%.1f player=%s" % [
		elapsed, live, initial, destroyable, debris_live, burning, props_before, props_after, percent, pos,
	])
	if elapsed >= 1000.0:
		push_error("smoke: reset took %.0f ms" % elapsed)
		_failed = true
	if live != initial:
		push_error("smoke: reset left %d of %d cells standing" % [live, initial])
		_failed = true
	if debris_live != 0 or burning != 0:
		push_error("smoke: reset left debris or fire")
		_failed = true
	if props_after != props_before:
		push_error("smoke: reset lost props")
		_failed = true
	if int(props_node.call("fuel_destroyed")) != 0:
		push_error("smoke: reset did not clear the fuel count")
		_failed = true
	if tanker != null and not (tanker as Node3D).visible:
		push_error("smoke: an exploded prop did not come back")
		_failed = true
	if percent > 0.01:
		push_error("smoke: reset did not zero the goal (%.2f%%)" % percent)
		_failed = true
	if pos.distance_to(Vector3(18.0, 1.2, 8.0)) > 0.6:
		push_error("smoke: reset did not return the player to the start")
		_failed = true
	if bool(_player.get("flying")) or _player.collision_layer != 2:
		push_error("smoke: reset did not leave fly mode")
		_failed = true
	if destroyable <= 0 or destroyable >= initial:
		push_error("smoke: the goal base is wrong (destroyable=%d initial=%d)" % [destroyable, initial])
		_failed = true


func _find_wood(center: Vector3, radius: float) -> Vector3:
	var r := int(ceil(radius / 0.5))
	var c := Vector3i(int(floor(center.x / 0.5)), int(floor(center.y / 0.5)), int(floor(center.z / 0.5)))
	for dy in range(-r, r + 1):
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var cell := Vector3i(c.x + dx, c.y + dy, c.z + dz)
				if _world.cell_material(cell.x, cell.y, cell.z) == VoxelMaterials.WOOD:
					return Vector3((cell.x + 0.5) * 0.5, (cell.y + 0.5) * 0.5, (cell.z + 0.5) * 0.5)
	return Vector3.ZERO


func _teleport(pos: Vector3, yaw: float) -> void:
	_player.global_position = pos
	_player.velocity = Vector3.ZERO
	_player.rotation = Vector3(0.0, yaw, 0.0)
	_player.set("_pitch", 0.0)


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


## The SHAKE slider: 0 to 100, saved, and exactly zero shake at 0.
func _test_shake() -> void:
	var camera := _player.get_node_or_null("Head/Camera") as Camera3D
	var head := _player.get_node_or_null("Head") as Node3D
	var slider: Node = _find_child_named(_hud, "ShakeSlider") if _hud != null else null
	print("smoke: shake slider=%s" % str(slider != null))
	if camera == null or head == null:
		push_error("smoke: no camera or head for the shake test")
		_failed = true
		return
	if slider == null or not (slider is HSlider):
		push_error("smoke: the pause panel has no SHAKE slider")
		_failed = true
		return
	var slider_node := slider as HSlider
	if absf(slider_node.max_value - 100.0) > 0.01 or absf(slider_node.min_value) > 0.01:
		push_error("smoke: the shake slider is not 0 to 100")
		_failed = true

	# Sample the peak over the whole decay. A single _process() call lands on
	# one phase of the two sine waves, and that phase can be near zero at 100
	# while 25 happens to sit near a crest.
	GameSettings.shake = 0
	_player.call("add_trauma", 1.0)
	var off0 := _shake_peak(camera, head)
	GameSettings.shake = 25
	_player.call("add_trauma", 1.0)
	var off25 := _shake_peak(camera, head)
	GameSettings.shake = 100
	_player.call("add_trauma", 1.0)
	var off100 := _shake_peak(camera, head)
	print("smoke: shake off=%.4f at25=%.4f at100=%.4f (old travel was 12.0)" % [off0, off25, off100])
	if off0 > 0.000001:
		push_error("smoke: shake is not zero at setting 0")
		_failed = true
	if off25 <= 0.0 or off100 <= off25:
		push_error("smoke: the shake setting does not scale the camera")
		_failed = true
	if off100 > 4.05:
		push_error("smoke: shake travel is above one third of the old travel (%.2f)" % off100)
		_failed = true

	GameSettings.set_shake(0)
	GameSettings.shake = 55
	GameSettings.load_settings()
	if GameSettings.shake != 0:
		push_error("smoke: shake 0 was not saved")
		_failed = true
	GameSettings.set_shake(25)
	_player.call("reset_to", _player.global_position, _player.global_rotation.y)


## Peak camera offset plus head roll over one trauma decay (14 frames at 60 Hz).
func _shake_peak(camera: Camera3D, head: Node3D) -> float:
	var peak := 0.0
	for i in 14:
		_player.call("_process", 1.0 / 60.0)
		peak = maxf(peak, absf(camera.h_offset) + absf(camera.v_offset) + absf(head.rotation.z))
	return peak


func _find_child_named(root: Node, wanted: String) -> Node:
	if root == null:
		return null
	for child in root.get_children():
		if child.name == wanted:
			return child
		var found := _find_child_named(child, wanted)
		if found != null:
			return found
	return null


func _check_pause() -> void:
	_main.call("_set_paused", true)
	var was_paused := self.paused
	_main.call("_set_paused", false)
	print("smoke: pause toggled=%s hud=%s" % [was_paused, _hud.has_method("set_paused")])
	if not was_paused:
		push_error("smoke: pause did not pause the tree")
		_failed = true
