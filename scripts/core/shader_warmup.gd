class_name ShaderWarmup
extends Node

## Piece 11: draw every shared effect material once in a tiny offscreen
## SubViewport behind the first frames. On a real GPU a shader is compiled
## when a frame first draws it. Building materials at load (BlastFX.warm_up,
## FireFX.warm_up, NukeFX.warm_up, ...) removes the script cost, but the first
## blast or fire could still compile a shader on the gameplay frame. This node
## gives the renderer one offscreen frame with each material before the player
## can shoot. It is invisible to the main view, in its own world, and frees
## itself after two frames. In headless there is no renderer, so it just ends.
##
## This cannot be checked on the Linux headless host: only a real Windows GPU
## can show that the compile moved out of gameplay.

const SIZE := 64


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		queue_free()
		return
	_warm.call_deferred()


func _warm() -> void:
	var mats := _collect()
	if mats.is_empty():
		queue_free()
		return
	var vp := SubViewport.new()
	vp.name = "ShaderWarmViewport"
	vp.size = Vector2i(SIZE, SIZE)
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	# All materials sit in one grid in front of an orthographic camera, so the
	# whole set is drawn in the same two frames instead of one material per
	# frame. The player can never reach gameplay before the warm draw is done.
	var cols := 4
	var rows := int(ceil(float(mats.size()) / float(cols)))
	var span := float(maxi(cols, rows)) * 2.2
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = span
	cam.position = Vector3(0.0, 0.0, 1.0)
	cam.current = true
	vp.add_child(cam)
	var quad := QuadMesh.new()
	quad.size = Vector2(1.8, 1.8)
	for i in mats.size():
		var mat: Material = mats[i]
		if mat == null:
			continue
		var holder := MeshInstance3D.new()
		holder.mesh = quad
		holder.material_override = mat
		holder.position = Vector3(float(i % cols) * 2.2 - float(cols - 1) * 1.1, float(cols - 1) * 1.1 - float(i / cols) * 2.2, 0.0)
		holder.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		vp.add_child(holder)
	await get_tree().process_frame
	await get_tree().process_frame
	queue_free()


func _collect() -> Array[Material]:
	var out: Array[Material] = []
	out.append_array(BlastFX.warm_materials())
	out.append_array(FireFX.warm_materials())
	out.append_array(NukeFX.warm_materials())
	out.append_array(FXUtil.warm_materials())
	# Built-in StandardMaterial3D variants that the weapon scripts build on
	# the first shot: lit metal, lit with emission (rocket, torpedo, core,
	# grenade/C4 lens), and unshaded additive with emission (sonic wave and
	# singularity halo and rings). Drawing one of each at load lets the
	# renderer compile the built-in standard shader for these combinations
	# before the player fires, instead of on the first shot.
	var lit := StandardMaterial3D.new()
	lit.albedo_color = Color(0.2, 0.2, 0.22)
	lit.metallic = 0.7
	lit.roughness = 0.35
	out.append(lit)
	var lit_em := StandardMaterial3D.new()
	lit_em.albedo_color = Color(0.18, 0.14, 0.1)
	lit_em.metallic = 0.7
	lit_em.roughness = 0.3
	lit_em.emission_enabled = true
	lit_em.emission = Color(1.0, 0.45, 0.1)
	lit_em.emission_energy_multiplier = 3.0
	out.append(lit_em)
	var glow := StandardMaterial3D.new()
	glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	glow.albedo_color = Color(0.5, 0.82, 1.0, 0.5)
	glow.emission_enabled = true
	glow.emission = Color(0.45, 0.8, 1.0)
	glow.emission_energy_multiplier = 2.5
	glow.cull_mode = BaseMaterial3D.CULL_DISABLED
	out.append(glow)
	if VoxelChunk._cube_material != null:
		out.append(VoxelChunk._cube_material)
	var debris := get_tree().get_first_node_in_group("debris_manager")
	if debris != null:
		for key in ["_rubble_material", "_glass_material", "_glow_material", "_barrel_material"]:
			var m: Variant = debris.get(key)
			if m is Material:
				out.append(m as Material)
	# One prop body material and one prop glass material are enough: every
	# prop shares the same two shaders; the colour is a uniform. Walk the
	# props until a glass pane material is found, because the first prop in
	# the group may have no glass.
	var have_prop := false
	var have_glass := false
	for node in get_tree().get_nodes_in_group("prop"):
		var prop := node as PropBody
		if prop == null:
			continue
		if not have_prop:
			var mats: Variant = prop.get("_materials")
			if mats is Array and not (mats as Array).is_empty() and (mats as Array)[0] is Material:
				out.append((mats as Array)[0] as Material)
				have_prop = true
		if not have_glass:
			var gm: Variant = prop.get("_glass_material")
			if gm is Material:
				out.append(gm as Material)
				have_glass = true
		if have_prop and have_glass:
			break
	var post := get_parent().get_node_or_null("PostFX") if get_parent() != null else null
	if post != null and post.get("_material") is Material:
		out.append(post.get("_material") as Material)
	return out
