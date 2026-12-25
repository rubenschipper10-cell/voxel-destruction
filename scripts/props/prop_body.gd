class_name PropBody
extends RigidBody3D

## One thing in the street that can be hit: a car, a lamp, a fence plank, a
## crate, a table, a chair, a fuel barrel or the tanker. It starts frozen, so
## it stands still like scenery, and comes loose when a weapon hits it.
##
## Piece 8 adds damage on the real prop meshes: blast scorch, metal dents with
## a raw torn-metal patch, burnt and blackened wood, and broken glass panes on
## car windows and lamp heads. Every mark is a shader uniform on the prop, so
## it moves and turns with the body and RESET MAP clears it.

const PROP_SHADER := preload("res://shaders/prop.gdshader")
const GLASS_SHADER := preload("res://shaders/prop_glass.gdshader")
const WOOD_KINDS := ["crate", "fence", "table", "chair", "bench", "pallet", "planter", "gate", "hedge"]
const METAL_KINDS := ["car", "barrel", "tanker", "lamp", "bin", "sign", "barrier", "bollard", "railing", "ac", "bikerack"]
## Burn progress (0..1 of the fuse) where wood turns brown and then black.
const CHAR_BROWN_AT := 0.08
const CHAR_BLACK_AT := 0.45

var kind := "crate"
var fuel := false
var dead := false
var burning := false

var _start_color := Color.WHITE

var _manager: Node
var _mesh: MeshInstance3D
var _material: ShaderMaterial
var _materials: Array[ShaderMaterial] = []
var _mat_offsets: Array[Vector3] = []
var _glass_material: ShaderMaterial
var _glass_meshes: Array[MeshInstance3D] = []
var _glass_anchor := Vector3.ZERO
var _light: OmniLight3D
var _burn_t := 0.0
var _fuse := 1.6
## Piece 19: true when a chain scheduler set a short fuse. The scheduler owns
## the order, so a second blast cannot reset this fuse.
var _chain_fused := false
var _fx_t := 0.0
var _react_cd := 0.0
var _start_origin := Vector3.ZERO
var _start_basis := Basis.IDENTITY
var _start_light := 0.0

var _scorch := 0.0
var _scorch_dir := Vector3.ZERO
var _dent_amt := 0.0
var _dent_local := Vector3.ZERO
var _dent_radius := 0.5
var _dent_dir := Vector3.ZERO
var _char_stage := 0.0
var _glass_broken := 0.0
var _glass_fx_done := false
var _size := Vector3.ONE
## Piece 13: prop reaction state (folded fence/rack, scattered hedge/litter).
var _folded := false
var _scattered := false
var _fold_angle := 0.0
## Piece 18: a heavy slab landed on this prop and flattened it.
var _flattened := false


func setup(manager: Node, kind_name: String, size: Vector3, color: Color, mass_kg: float, is_fuel: bool, round_shape := false) -> void:
	kind = kind_name
	fuel = is_fuel
	_manager = manager
	mass = mass_kg
	_size = size
	collision_layer = 1
	collision_mask = 1 | 4
	can_sleep = true
	freeze = true
	linear_damp = 0.15
	angular_damp = 0.9

	_mesh = MeshInstance3D.new()
	_mesh.name = "PropMesh"
	if round_shape:
		var cylinder := CylinderMesh.new()
		cylinder.top_radius = size.x * 0.5
		cylinder.bottom_radius = size.x * 0.5
		cylinder.height = size.y
		_mesh.mesh = cylinder
	else:
		var box := BoxMesh.new()
		box.size = size
		_mesh.mesh = box
	_start_color = color
	var metal := 0.15
	var rough := 0.55
	if kind in METAL_KINDS:
		metal = 0.35 if kind != "tanker" else 0.45
	if kind in WOOD_KINDS:
		rough = 0.82
	_material = _add_material(color, metal, rough, kind in WOOD_KINDS, Vector3.ZERO)
	_mesh.material_override = _material
	add_child(_mesh)
	_add_detail_meshes(size)

	var collider := CollisionShape3D.new()
	collider.name = "PropCollider"
	if round_shape:
		var shape := CylinderShape3D.new()
		shape.radius = size.x * 0.5
		shape.height = size.y
		collider.shape = shape
	else:
		var box_shape := BoxShape3D.new()
		box_shape.size = size
		collider.shape = box_shape
	add_child(collider)

	if kind == "car":
		_add_cabin(size)
	elif kind == "lamp":
		_add_lamp_head(size)
	elif kind == "tanker":
		_add_tanker_drum(size)

	if _light != null:
		_start_light = _light.light_energy
	add_to_group("prop")


## Called once the prop is in its street position.
func store_start() -> void:
	_start_origin = global_position
	_start_basis = global_basis


## Blown up: gone from the street but kept for RESET MAP.
func kill_for_map() -> void:
	dead = true
	visible = false
	freeze = true
	sleeping = true
	var collider := get_node_or_null("PropCollider") as CollisionShape3D
	if collider != null:
		collider.set_deferred("disabled", true)


## Back to the start of the game (RESET MAP).
func reset_for_map() -> void:
	dead = false
	burning = false
	_burn_t = 0.0
	_fx_t = 0.0
	_react_cd = 0.0
	_chain_fused = false
	visible = true
	freeze = true
	sleeping = true
	global_position = _start_origin
	global_basis = _start_basis
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	if _mesh != null:
		_mesh.scale = Vector3.ONE
		_mesh.rotation = Vector3.ZERO
	_folded = false
	_scattered = false
	_fold_angle = 0.0
	_flattened = false
	_scorch = 0.0
	_scorch_dir = Vector3.ZERO
	_dent_amt = 0.0
	_dent_local = Vector3.ZERO
	_dent_radius = 0.5
	_dent_dir = Vector3.ZERO
	_char_stage = 0.0
	_glass_broken = 0.0
	_glass_fx_done = false
	for i in _materials.size():
		var mat := _materials[i]
		mat.set_shader_parameter("scorch", 0.0)
		mat.set_shader_parameter("scorch_dir", Vector3.ZERO)
		mat.set_shader_parameter("dent", 0.0)
		mat.set_shader_parameter("dent_center", Vector3.ZERO)
		mat.set_shader_parameter("dent_dir", Vector3.ZERO)
		mat.set_shader_parameter("char_stage", 0.0)
	if _glass_material != null:
		_glass_material.set_shader_parameter("broken", 0.0)
		_glass_material.set_shader_parameter("scorch", 0.0)
		_glass_material.set_shader_parameter("scorch_dir", Vector3.ZERO)
	if _light != null:
		_light.light_energy = _start_light
		_light.visible = _start_light > 0.0
	var collider := get_node_or_null("PropCollider") as CollisionShape3D
	if collider != null:
		collider.set_deferred("disabled", false)


## A hit from a weapon. point is where it came from, strength 0..1.5.
## Small material reaction for this prop (hit, push or break). Rate limited
## per prop so a chain blast does not build one burst for every neighbour.
func react(event: String, strength := 0.8, dir := Vector3.UP) -> void:
	if dead or _react_cd > 0.0:
		return
	_react_cd = 0.28
	var scene := get_tree().current_scene
	if scene != null:
		FXUtil.prop_react(scene, global_position, kind, strength, dir, event)


func take_hit(point: Vector3, strength: float) -> void:
	if dead or strength < 0.12:
		return
	react("hit", strength, global_position - point)
	match kind:
		"barrel":
			_dent_metal(point, strength)
			_light_fuse()
			# A blast throws other barrels, so the row rolls and knocks about
			# without the lit barrel flying out of its own chain.
			_push(point, minf(strength, 1.0) * 0.55)
			Sfx.play("wood", global_position, -2.0, 1.4)
		"tanker":
			_dent_metal(point, strength)
			_light_fuse()
			Sfx.play("rocket", global_position, -2.0, 1.4)
		"car":
			_dent(point, strength)
			_break_glass(clampf(0.45 + strength * 0.55, 0.0, 1.0), point)
			if strength > 0.45:
				catch_fire()
			else:
				_push(point, strength)
			Sfx.play("glass", global_position, -2.0, 1.3)
		"lamp":
			_dent_metal(point, strength * 0.6, 0.3)
			_break_glass(1.0, point)
			_topple(point)
		"fence", "gate", "railing", "bikerack":
			# Piece 13: a thin fence, gate or metal rack folds at the hit and
			# falls over instead of sliding away like a box.
			_fold(point, strength)
		"hedge", "litter", "planter":
			# Piece 13: light street clutter scatters: it jumps, spins and
			# tumbles away from the hit.
			_scatter(point, strength)
		_:
			_push(point, strength)


## The hammer reaches a prop body directly.
func prop_hit(point: Vector3, _direction: Vector3, strength: float) -> void:
	take_hit(point, strength)


## Blast soot on a prop. point is the blast centre, radius the scorch reach
## and strength 0..1. Soot is strongest on the side facing the blast and stays
## on the prop mesh until RESET MAP.
func scorch_from(point: Vector3, radius: float, strength := 0.8) -> void:
	if dead:
		return
	var dist := global_position.distance_to(point)
	if dist > radius:
		return
	var falloff := clampf(1.0 - dist / maxf(radius, 0.1), 0.0, 1.0)
	var amount := clampf((0.38 + falloff * 0.82) * strength, 0.0, 1.0)
	if amount <= 0.02:
		return
	var local_dir := global_transform.basis.inverse() * (point - global_position)
	if local_dir.length_squared() < 0.0001:
		local_dir = Vector3.UP
	# A weaker later blast must not rotate the soot pattern of a stronger one.
	if amount > _scorch + 0.001 or _scorch_dir == Vector3.ZERO:
		_scorch = maxf(_scorch, amount)
		_scorch_dir = local_dir.normalized()
	for mat in _materials:
		mat.set_shader_parameter("scorch", _scorch)
		mat.set_shader_parameter("scorch_dir", _scorch_dir)
	if _glass_material != null:
		_glass_material.set_shader_parameter("scorch", _scorch)
		_glass_material.set_shader_parameter("scorch_dir", _scorch_dir)


func catch_fire() -> void:
	if dead or burning:
		return
	burning = true
	_burn_t = 0.0
	_fuse = 2.4 if kind in WOOD_KINDS else 3.0
	if kind == "car":
		_break_glass(1.0, global_position)
	if _light == null:
		_light = OmniLight3D.new()
		_light.light_color = Color(1.0, 0.55, 0.18)
		_light.light_energy = 2.0
		_light.omni_range = 7.0
		_light.shadow_enabled = false
		_light.position = Vector3(0.0, 0.6, 0.0)
		add_child(_light)
	elif kind != "lamp":
		# RESET MAP hides and zeroes a fire light made by an earlier burn.
		# Reuse the same light for the next fire and make it shine again.
		_light.light_color = Color(1.0, 0.55, 0.18)
		_light.light_energy = 2.0
		_light.visible = true


## Preset change: stop burning without exploding or hiding the prop. The char
## mark stays as a look, the fire light goes back to its normal state.
func extinguish() -> void:
	if dead or not burning:
		return
	burning = false
	_burn_t = 0.0
	_fx_t = 0.0
	_chain_fused = false
	if _light != null:
		_light.light_energy = _start_light
		_light.visible = _start_light > 0.0


func is_moving() -> bool:
	return not freeze


## Everything the damage look holds on this prop, for checks and reports.
func damage_state() -> Dictionary:
	return {
		"kind": kind,
		"scorch": _scorch,
		"scorch_dir": _scorch_dir,
		"dent": _dent_amt,
		"dent_center": _dent_local,
		"char_stage": _char_stage,
		"glass_broken": _glass_broken,
		"glass_panes": _glass_meshes.size(),
		"burning": burning,
		"dead": dead,
		"folded": _folded,
		"scattered": _scattered,
		"flattened": _flattened,
	}


## Piece 18: a heavy piece landed on this prop. The body crumples: the mesh
## squashes flat, a car loses its glass and takes a deep dent, and a fence or
## rack folds down. Returns true on the first flatten.
func flatten(point: Vector3, strength := 1.0) -> bool:
	if dead:
		return false
	var first := not _flattened
	_flattened = true
	var amount := clampf(0.45 + strength * 0.30, 0.45, 0.85)
	if _mesh != null:
		_mesh.scale = Vector3(1.0 + amount * 0.25, maxf(0.16, 1.0 - amount), 1.0 + amount * 0.16)
		if _folded:
			_mesh.rotation = Vector3(1.05, 0.0, 0.0)
	if kind in ["fence", "gate", "railing", "bikerack"]:
		_folded = true
		_fold_angle = 1.05
	elif kind == "car":
		_break_glass(1.0, point)
		_set_dent(point, 1.0)
	elif kind in ["hedge", "litter", "planter"]:
		_scattered = true
	freeze = false
	sleeping = false
	apply_central_impulse(Vector3(0.0, 0.15, 0.0) * mass)
	if _manager != null and first:
		_manager.call("prop_flattened", self)
	return first


func _push(point: Vector3, strength: float) -> void:
	freeze = false
	sleeping = false
	var dir := (global_position - point)
	dir.y = absf(dir.y) * 0.5
	if dir.length_squared() < 0.01:
		dir = Vector3.UP
	dir = dir.normalized()
	apply_central_impulse((dir + Vector3.UP * 0.35) * mass * 4.5 * strength)
	apply_torque_impulse(Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * mass * strength)
	if _manager != null:
		_manager.call("prop_moved", self)


## Piece 13: fold a thin fence/rack prop at the hit and drop it over. The mesh
## bends at once (visible fold) while the body gets a sideways kick and torque.
func _fold(point: Vector3, strength: float) -> void:
	var first := not _folded
	_folded = true
	_fold_angle = clampf(0.35 + strength * 0.45, 0.25, 1.05)
	if _mesh != null:
		_mesh.rotation = Vector3(_fold_angle, 0.0, (0.15 + 0.25 * strength) * (1.0 if global_position.x >= point.x else -1.0))
	freeze = false
	sleeping = false
	var dir := global_position - point
	dir.y = 0.0
	if dir.length_squared() < 0.01:
		dir = Vector3.RIGHT
	dir = dir.normalized()
	apply_central_impulse((dir * 1.3 + Vector3.UP * 0.35) * mass * (0.8 + strength))
	var axis := Vector3(dir.z, 0.0, -dir.x)
	apply_torque_impulse(axis * mass * (1.4 + strength))
	if _manager != null:
		_manager.call("prop_moved", self)
		if first:
			_manager.call("prop_folded", self)


## Piece 13: scatter a hedge, litter patch or planter: strong push, upward pop
## and spin away from the hit.
func _scatter(point: Vector3, strength: float) -> void:
	var first := not _scattered
	_scattered = true
	freeze = false
	sleeping = false
	var dir := global_position - point
	dir.y = 0.0
	if dir.length_squared() < 0.01:
		dir = Vector3.RIGHT
	dir = dir.normalized()
	var side := Vector3(-dir.z, 0.0, dir.x)
	var shove := dir * (2.6 + strength * 2.2) + side * randf_range(-1.0, 1.0) + Vector3.UP * (0.9 + strength * 1.2)
	apply_central_impulse(shove * mass)
	apply_torque_impulse(Vector3(randf_range(-1.0, 1.0), randf_range(-0.6, 0.6), randf_range(-1.0, 1.0)) * mass * (1.2 + strength))
	if _manager != null:
		_manager.call("prop_moved", self)
		if first:
			_manager.call("prop_scattered", self)


func _topple(point: Vector3) -> void:
	freeze = false
	sleeping = false
	var dir := global_position - point
	dir.y = 0.0
	if dir.length_squared() < 0.01:
		dir = Vector3.RIGHT
	dir = dir.normalized()
	apply_impulse(dir * mass * 1.2, Vector3(0.0, 2.2, 0.0))
	apply_torque_impulse(Vector3(dir.z, 0.0, -dir.x) * mass * 0.8)
	if _light != null:
		_light.light_energy = 0.35
	if _manager != null:
		_manager.call("prop_moved", self)
	Sfx.play("wood", global_position, -2.0, 0.7)


## Car panel dent: a real squeeze of the body plus a bright creased raw-metal
## patch at the hit point on the shader.
func _dent(point: Vector3, strength: float) -> void:
	if _mesh == null:
		return
	_set_dent(point, strength)
	var squeeze := clampf(0.05 + strength * 0.08, 0.05, 0.18)
	_mesh.scale = Vector3(1.0 - squeeze, 1.0 - squeeze * 0.6, 1.0 - squeeze * 0.4)
	_push(point, strength * 0.8)


## Metal prop dent: barrel, tanker or lamp post. No body squeeze, only the
## raw torn patch and crease on the surface that took the hit.
func _dent_metal(point: Vector3, strength: float, scale := 1.0) -> void:
	_set_dent(point, strength * scale)


func _set_dent(point: Vector3, strength: float) -> void:
	_dent_local = global_transform.affine_inverse() * point
	_dent_radius = clampf(0.35 + strength * 0.35, 0.35, 0.95)
	var off := global_position - point
	if off.length_squared() < 0.0001:
		off = Vector3.UP
	var local_dir := global_transform.basis.inverse() * off
	_dent_dir = local_dir.normalized()
	_dent_amt = clampf(maxf(_dent_amt, 0.35 + strength * 0.5), 0.0, 1.0)
	for i in _materials.size():
		var mat := _materials[i]
		mat.set_shader_parameter("dent", _dent_amt)
		mat.set_shader_parameter("dent_center", _dent_local - _mat_offsets[i])
		mat.set_shader_parameter("dent_radius", _dent_radius)
		mat.set_shader_parameter("dent_dir", _dent_dir)


## Broken glass on real pane meshes: car windows and the lamp light pane.
## Partial break shows cracks; a full break adds missing shards and bright
## edges, and sends a small glitter burst from the pane itself.
func _break_glass(amount: float, point := Vector3.ZERO) -> void:
	if _glass_material == null:
		return
	var before := _glass_broken
	_glass_broken = clampf(maxf(_glass_broken, amount), 0.0, 1.0)
	_glass_material.set_shader_parameter("broken", _glass_broken)
	if not _glass_fx_done and _glass_broken >= 0.30:
		_glass_fx_done = true
		_spawn_glass_burst(point)
	if kind == "lamp" and _light != null and _glass_broken >= 0.9:
		_light.light_energy = _start_light * 0.12
	if before < 0.3 and _glass_broken >= 0.3:
		Sfx.play("glass", global_position, -4.0, 1.2)


func _spawn_glass_burst(point: Vector3) -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return
	var pos := global_position
	if _glass_meshes.size() > 0 and is_instance_valid(_glass_meshes[0]):
		pos = _glass_meshes[0].global_position
	elif _glass_anchor != Vector3.ZERO:
		pos = to_global(_glass_anchor)
	var dir := pos - point if point != Vector3.ZERO and pos.distance_squared_to(point) > 0.0001 else Vector3.UP
	FXUtil.glitter(scene, pos, dir.normalized(), 10, Color(0.74, 0.90, 0.98))


func _set_char(stage: float) -> void:
	if absf(stage - _char_stage) < 0.01:
		return
	_char_stage = stage
	for mat in _materials:
		mat.set_shader_parameter("char_stage", _char_stage)


## Piece 19 chain step: light this prop with a short fuse in seconds. Used by
## PropManager after it sorts targets by blast distance. A barrel or car then
## explodes through the normal _process path.
func begin_chain_fuse(delay: float) -> bool:
	if dead or _chain_fused or kind in WOOD_KINDS:
		return false
	if burning and not _chain_fused and bool(get_meta("direct_fuse", false)):
		return false
	if not burning:
		catch_fire()
	_chain_fused = true
	_burn_t = 0.0
	_fuse = clampf(delay, 0.02, 0.45)
	return true


func is_chain_fused() -> bool:
	return _chain_fused


func _light_fuse() -> void:
	if burning:
		return
	burning = true
	_burn_t = 0.0
	# A small stagger makes a row of barrels go off one after another.
	_fuse = 1.25 + randf() * 0.65
	Sfx.play("fire", global_position, -4.0, 1.2)


func _process(delta: float) -> void:
	_react_cd = maxf(0.0, _react_cd - delta)
	if dead or not burning:
		return
	_burn_t += delta
	# Wood chars brown first, then black, before it burns away.
	if kind in WOOD_KINDS:
		var frac := _burn_t / maxf(_fuse, 0.1)
		if frac >= CHAR_BLACK_AT:
			_set_char(2.0)
		elif frac >= CHAR_BROWN_AT:
			_set_char(1.0)
	_fx_t -= delta
	if _fx_t <= 0.0:
		_fx_t = 1.0
		var scene := get_tree().current_scene
		if scene != null:
			FireFX.spawn(scene, global_position + Vector3.UP * 0.8, 0.9, 2.0)
			Sfx.play("fire", global_position, -6.0)
	if _burn_t >= _fuse:
		dead = true
		if _manager != null:
			if fuel or kind == "car":
				_manager.call("explode_prop", self)
			else:
				# Wood props burn out; they do not blast like a fuel barrel.
				_manager.call("burn_out_prop", self)


# --- meshes and materials ----------------------------------------------------

func _add_material(color: Color, metallic: float, roughness: float, is_wood: bool, offset: Vector3) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = PROP_SHADER
	mat.set_shader_parameter("base_color", color)
	mat.set_shader_parameter("base_metallic", metallic)
	mat.set_shader_parameter("base_roughness", roughness)
	mat.set_shader_parameter("wood", 1.0 if is_wood else 0.0)
	mat.set_shader_parameter("scorch", 0.0)
	mat.set_shader_parameter("dent", 0.0)
	mat.set_shader_parameter("char_stage", 0.0)
	_materials.append(mat)
	_mat_offsets.append(offset)
	return mat


func _glass_material_for(tint: Color, glow: float) -> ShaderMaterial:
	if _glass_material == null:
		_glass_material = ShaderMaterial.new()
		_glass_material.shader = GLASS_SHADER
		_glass_material.set_shader_parameter("broken", 0.0)
		_glass_material.set_shader_parameter("scorch", 0.0)
	_glass_material.set_shader_parameter("tint", tint)
	_glass_material.set_shader_parameter("glow", glow)
	return _glass_material


func _add_glass_pane(pane_size: Vector3, local_pos: Vector3, tint: Color, glow: float) -> MeshInstance3D:
	var pane := MeshInstance3D.new()
	pane.name = "GlassPane"
	var box := BoxMesh.new()
	box.size = pane_size
	pane.mesh = box
	pane.material_override = _glass_material_for(tint, glow)
	pane.position = local_pos
	pane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(pane)
	_glass_meshes.append(pane)
	if _glass_meshes.size() == 1:
		_glass_anchor = local_pos
	return pane


## Piece 34: small extra meshes so benches, signs, planters, AC units and
## grilles read as street detail, not plain boxes. They move and scorch with
## the body through _add_material and are cleared by RESET MAP with it.
func _add_detail_meshes(size: Vector3) -> void:
	if kind == "bench":
		var back_pos := Vector3(0.0, size.y * 0.55, -size.z * 0.38)
		var back := MeshInstance3D.new()
		back.name = "BenchBack"
		var box := BoxMesh.new()
		box.size = Vector3(size.x, size.y * 0.9, 0.07)
		back.mesh = box
		back.position = back_pos
		back.material_override = _add_material(_start_color * 0.86, 0.0, 0.82, true, back_pos)
		add_child(back)
	elif kind == "sign":
		var post_pos := Vector3(0.0, -size.y * 0.5 - 1.0, 0.0)
		var post := MeshInstance3D.new()
		post.name = "SignPost"
		var box := BoxMesh.new()
		box.size = Vector3(0.07, 2.0, 0.07)
		post.mesh = box
		post.position = post_pos
		post.material_override = _add_material(Color(0.22, 0.23, 0.24), 0.4, 0.5, false, post_pos)
		add_child(post)
	elif kind == "planter":
		var top_pos := Vector3(0.0, size.y * 0.5 + 0.05, 0.0)
		var top := MeshInstance3D.new()
		top.name = "PlanterGreen"
		var box := BoxMesh.new()
		box.size = Vector3(size.x * 0.86, 0.10, size.z * 0.70)
		top.mesh = box
		top.position = top_pos
		top.material_override = _add_material(Color(0.25, 0.40, 0.21), 0.0, 0.9, false, top_pos)
		add_child(top)
	elif kind == "ac":
		var grille_pos := Vector3(0.0, 0.0, size.z * 0.5 + 0.02)
		var grille := MeshInstance3D.new()
		grille.name = "AcGrille"
		var box := BoxMesh.new()
		box.size = Vector3(size.x * 0.72, size.y * 0.55, 0.03)
		grille.mesh = box
		grille.position = grille_pos
		grille.material_override = _add_material(Color(0.16, 0.17, 0.18), 0.5, 0.45, false, grille_pos)
		add_child(grille)
	elif kind == "pallet":
		var top_pos := Vector3(0.0, size.y * 0.5 + 0.035, 0.0)
		var slats := MeshInstance3D.new()
		slats.name = "PalletSlats"
		var box := BoxMesh.new()
		box.size = Vector3(size.x, 0.06, size.z * 0.85)
		slats.mesh = box
		slats.position = top_pos
		slats.material_override = _add_material(_start_color * 0.88, 0.0, 0.85, true, top_pos)
		add_child(slats)
	elif kind == "bikerack":
		for side in [-0.35, 0.35]:
			var hoop_pos := Vector3(size.x * side, size.y * 0.35, 0.0)
			var hoop := MeshInstance3D.new()
			hoop.name = "BikeHoop"
			var box := BoxMesh.new()
			box.size = Vector3(0.06, size.y * 0.9, 0.45)
			hoop.mesh = box
			hoop.position = hoop_pos
			hoop.material_override = _add_material(_start_color * 0.92, 0.45, 0.4, false, hoop_pos)
			add_child(hoop)
	elif kind == "gate":
		var rail_pos := Vector3(0.0, size.y * 0.2, size.z * 0.5 + 0.02)
		for dy in [-0.2, 0.2]:
			var rail := MeshInstance3D.new()
			rail.name = "GateRail"
			var box := BoxMesh.new()
			box.size = Vector3(size.x, 0.09, 0.07)
			rail.mesh = box
			rail.position = rail_pos + Vector3(0.0, dy, 0.0)
			rail.material_override = _add_material(_start_color * 0.9, 0.0, 0.82, true, rail.position)
			add_child(rail)
	elif kind == "hedge":
		var top_pos := Vector3(0.0, size.y * 0.5 + 0.04, 0.0)
		var leaves := MeshInstance3D.new()
		leaves.name = "HedgeLeaves"
		var box := BoxMesh.new()
		box.size = Vector3(size.x * 0.94, 0.18, size.z * 0.9)
		leaves.mesh = box
		leaves.position = top_pos
		leaves.material_override = _add_material(Color(0.22, 0.37, 0.20), 0.0, 0.9, false, top_pos)
		add_child(leaves)


func _add_cabin(size: Vector3) -> void:
	var cabin := MeshInstance3D.new()
	cabin.name = "Cabin"
	var box := BoxMesh.new()
	box.size = Vector3(size.x * 0.45, size.y * 0.75, size.z * 0.85)
	cabin.mesh = box
	var cabin_pos := Vector3(-0.1, size.y * 0.85, 0.0)
	cabin.position = cabin_pos
	var cabin_mat := _add_material(_start_color, 0.35, 0.50, false, cabin_pos)
	cabin.material_override = cabin_mat
	add_child(cabin)
	# Four real glass panes: both sides and the front/rear screens.
	var cw: float = box.size.x
	var ch: float = box.size.y
	var cd: float = box.size.z
	var tint := Color(0.14, 0.20, 0.26)
	var side_size := Vector3(cw * 0.64, ch * 0.38, 0.03)
	_add_glass_pane(side_size, cabin_pos + Vector3(0.0, ch * 0.06, cd * 0.5 + 0.014), tint, 0.0)
	_add_glass_pane(side_size, cabin_pos + Vector3(0.0, ch * 0.06, -cd * 0.5 - 0.014), tint, 0.0)
	var end_size := Vector3(0.03, ch * 0.38, cd * 0.60)
	_add_glass_pane(end_size, cabin_pos + Vector3(cw * 0.5 + 0.014, ch * 0.06, 0.0), tint, 0.0)
	_add_glass_pane(end_size, cabin_pos + Vector3(-cw * 0.5 - 0.014, ch * 0.06, 0.0), tint, 0.0)


func _add_lamp_head(size: Vector3) -> void:
	var head := MeshInstance3D.new()
	head.name = "LampHead"
	var box := BoxMesh.new()
	box.size = Vector3(0.55, 0.22, 0.35)
	head.mesh = box
	var head_pos := Vector3(0.22, size.y * 0.5 - 0.1, 0.0)
	head.position = head_pos
	var head_mat := _add_material(Color(0.22, 0.23, 0.24), 0.55, 0.45, false, head_pos)
	head.material_override = head_mat
	add_child(head)
	# The light pane sits under the housing; it glows warm until it breaks.
	_add_glass_pane(Vector3(0.46, 0.035, 0.28), head_pos + Vector3(0.0, -0.125, 0.0), Color(1.0, 0.86, 0.58), 1.0)
	_light = OmniLight3D.new()
	_light.light_color = Color(1.0, 0.80, 0.55)
	_light.light_energy = 3.0
	_light.omni_range = 11.0
	_light.shadow_enabled = false
	_light.position = head_pos + Vector3(0.0, 0.1, 0.0)
	add_child(_light)


func _add_tanker_drum(size: Vector3) -> void:
	var drum := MeshInstance3D.new()
	drum.name = "TankerDrum"
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = size.z * 0.34
	cylinder.bottom_radius = size.z * 0.34
	cylinder.height = size.z
	drum.mesh = cylinder
	drum.rotation = Vector3(PI * 0.5, 0.0, 0.0)
	var drum_pos := Vector3(0.0, size.y * 0.45, 0.0)
	drum.position = drum_pos
	var drum_mat := _add_material(Color(0.72, 0.73, 0.70), 0.78, 0.30, false, drum_pos)
	drum.material_override = drum_mat
	add_child(drum)
