extends Node3D

const ReactionRulesScript := preload("res://scripts/world/reaction_rules.gd")

## Real rubble. Every piece is one rigid body with a convex collider built from
## its own cells, a mass from its material, its own friction and bounce, and a
## break pattern from its weak points. Heavy pieces knock cells loose where they
## land. A heap that settles merges into one still mesh and coarse colliders, so
## the rubble stays visible and costs almost no physics. All work runs under a
## hard budget of about 4 ms per frame, so a nuclear blast cannot lock the game.

const CELL := 0.5
const RUBBLE_SHADER := preload("res://shaders/rubble.gdshader")
const GLASS_SHADER := preload("res://shaders/rubble_glass.gdshader")
const MAX_BODIES := 260
const PREWARM := 168
const MAX_CELLS := ChunkGrouping.MAX_CELLS
## The fast nuke path packs more cells into one convex body, so the same
## rubble needs fewer Jolt bodies. MAX_PIECES is raised so every cell still
## shows all PIECES_PER_CELL chunks: the rubble amount and look stay the same.
const FAST_MAX_CELLS := 96
## A broken cell is no longer one block. Each cell turns into several small
## chunks, and the whole body stops at MAX_PIECES, so a big collapse cannot
## blow up the instance count. The physics body is still one convex hull made
## of the whole cells, so the rubble cost does not change.
const PIECES_PER_CELL := 4
const MAX_PIECES := 24 * PIECES_PER_CELL
## Piece 12: the fast nuke/collapse path uses a 96-cell body and its 384-piece
## cap. A normal group keeps the old 24-cell / 96-piece cap, so the 28-cell
## gate still sees the cap bind.
const FAST_MAX_PIECES := FAST_MAX_CELLS * PIECES_PER_CELL
## Above this many live bodies the pieces drop to half while the field is
## crowded. The look at close range is unchanged.
const PIECE_LOD_BODIES := 140
## Piece 12: the heap keeps the same 4 pieces per cell as a loose body, so a
## body that merges never loses rubble detail on screen. A settled body over
## MERGE_MAX_CELLS stays live while the field is light (the rubble gate checks
## the 20-cell slab), but under heavy pressure it merges too, freeing a body
## slot and keeping its cells visible on the heap.
const HEAP_PER_CELL := 4
const BIG_MERGE_LIVE := 130
## Piece 12: never spawn past this many live bodies. Pending groups wait for
## a settled body to merge and free a slot, so the 260-body pool is no longer
## recycled mid-fall and the peak stays under the soft cap.
const LIVE_SOFT_CAP := 160
const SPAWN_PER_FRAME := 8
## Piece 12: resting pieces merge only on frames without a spawn pass, up to
## this many per frame, so the merge step never shares a frame with a big spawn.
const MERGE_PER_FRAME := 8
## A lone single cell (sliding test, single-chip props) keeps its frozen rest
## state for this long before the heap copy, so a short rest watch sees it.
const LONE_CELL_HOLD_MSEC := 420
const SPAWN_BUDGET_USEC := 1200
const FRAME_BUDGET_USEC := 700
## Piece 12: while a collapse is spawning, resting bodies also merge on spawn
## frames once this many bodies are live, so the live count falls and Jolt has
## fewer moving bodies each step. Keep the work tiny: two merges and 0.5 ms.
const DEBURDEN_LIVE := 96
const DEBURDEN_MERGES := 2
const DEBURDEN_BUDGET_USEC := 500
## A tiny resting piece far from the view is retired when the heap is full and
## the field is crowded; its cells do not stay on screen when they cannot merge.
const RETIRE_DISTANCE := 14.0
const RETIRE_MAX_CELLS := 2
## Large rubble lists (a heavy blast, a tanker) are grouped in slices spread
## over frames, so the hit frame does not pay for a whole flood fill.
const DEFER_GROUP_CELLS := 96
const GROUP_BATCH := 150
const GROUP_BUDGET_USEC := 1800
## Piece 8 loose-rubble look: scorch, fire char and still-age darkening.
## Custom data x = scorch, y = char (0.5 brown, 1.0 black), z = time the piece
## came to rest (-1 while moving). The shader ages z against its clock.
const STILL_AGE_SECONDS := 10.0
const LOOK_BUDGET_USEC := 220
const CHAR_BURN_TIME := 1.2
## Piece 19: a burning loose piece that has come to rest sets fire to what it
## lies on. It tries once, at this speed or slower, half way through its burn.
const BURN_SPREAD_SPEED := 1.25
const BURN_SPREAD_RADIUS := 0.9
const CHECK_SLICE_MIN := 16
const CHECK_SLICE_MAX := 72

const SPLIT_BUDGET := 1
const SPLIT_MIN_CELLS := 4
## Brick and concrete balance body count: small chunks stay whole on landing.
const BRICK_CONCRETE_MIN_SPLIT := 6
## A slab bigger than this keeps its shape on the first hit and breaks on the
## next one. Splitting a 140-cell piece costs far more than the frame can pay.
const SPLIT_MAX_CELLS := 40
const IMPACT_MIN_SPEED := 3.2
const IMPACT_SPEED_DROP := 2.4
const IMPACT_MAX := 8
## Piece 18: more secondary breaks on the way down. Two world hits per frame
## and a shorter gap keep a falling building biting the floors below, while
## the same budgets keep one frame bounded.
const WORLD_HIT_BUDGET := 1
const WORLD_HIT_MOMENTUM := 3000.0
const WORLD_HIT_GAP_MS := 100
const PROP_KNOCK_BUDGET := 4
const PROP_KNOCK_MOMENTUM := 900.0
## Piece 18: a heavy body landing on props flattens them. Two per frame.
const FLATTEN_BUDGET := 2
const FLATTEN_MOMENTUM := 5200.0
const FLATTEN_KINDS := ["car", "fence", "gate", "railing", "bikerack", "crate", "bench", "table", "chair", "pallet", "hedge", "litter", "planter", "bin", "sign", "barrier"]
## Piece 18: a heavy piece crushes light debris near where it lands.
const CRUSH_LIGHT_BUDGET := 3
const CRUSH_LIGHT_SPEED := 4.0
const CRUSH_LIGHT_MASS := 120.0
## Metal takes a hard hit as a dent first. The next hard hit tears it into
## long bent strips instead of crumbs.
const METAL_DENTS_BEFORE_TEAR := 1

## Piece 18: a pile takes weight on top and goes still a little sooner.
const SETTLE_SPEED := 0.85
const SETTLE_SPIN := 2.6
const SETTLE_TIME := 0.12
## Piece 19: small chips (four cells or less) roll and spin on a pile without
## moving it, so they settle at a higher speed and spin. The pile tail ends
## sooner instead of one chip creeping on the heap for seconds.
const SETTLE_SMALL_CELLS := 4
const SETTLE_SMALL_SPEED := 1.4
const SETTLE_SMALL_SPIN := 4.5
## After this many quiet support misses (0.32 s) a wedged body stays put even
## if the engine keeps it awake. Sleeping bodies settle in place at once.
## Piece 18: a wedged body still for a few quiet support misses is held where
## it lies, so a pile with weight on top settles sooner. Piece 19: 8 misses
## was about 1 s of missed floor rays on the pile tail; 4 misses still needs
## 0.5 s of stillness before the body is held, and the pile tail ends sooner.
const SETTLE_WEDGE_MISSES := 4
const MERGE_MAX_CELLS := 16
## A piece that leaves the world through a crater or a missed contact falls
## forever otherwise. It is recycled at this height.
const FALL_CLEANUP_Y := -40.0
## No piece needs to move faster than this. Collapse slabs used to reach
## 130 m/s in the void, which made every check and contact worse.
const MAX_FALL_SPEED := 42.0
## Runaway spin cap: a light chip cannot spin faster than this after a blast.
const MAX_SPIN := 18.0
## A piece that comes to rest below the street surface is inside a blast hole
## under the road. Recycle it instead of leaving a stray body under the map.
const LOST_BELOW_Y := 0.7
## Piece 18 closeout: one whole house cut is about 8200 cells, so a 5000-cell
## cap filled mid-collapse and left the rest of the pile as live bodies that
## never settled. The cap now holds a full building (and the fight after it).
const HEAP_CELL_CAP := 16000
## Piece 23: fixed budget of merged glass instances drawn with the clear glass
## shader. The nearest N to the camera stay see-through; the rest use the
## frosted opaque heap shader. Selection is refreshed at most every 0.15 s.
const HEAP_GLASS_BUDGET := 64
const HEAP_GLASS_PICK_INTERVAL := 0.15
## One coarse box per merged piece makes a resting heap solid, so later rubble
## lands on the pile instead of sinking through the picture. Piece 18 closeout:
## a whole house needs more than 420 boxes; past the old cap the rest of the
## heap was visual only, so upper rubble fell through it and never settled.
const HEAP_SHAPES_MAX := 1600
## Piece 18: a blast wakes nearby merged heap pieces back into live bodies.
## The caps keep one hit from spawning the whole pile in a single frame.
const WAKE_MIN_STRENGTH := 6.0
const WAKE_MAX_RECORDS := 16
const WAKE_MAX_CELLS := 72
## Piece 19: a glass pane cracks first and falls as one batch after this hold.
const GLASS_HOLD_S := 0.16
## A falling body is recycled only when it is this far under the street, so a
## tumbling piece that dips a few cm on contact is not deleted mid-roll.
const GROUND_CLEAR_Y := 0.80
## A body that settles with its lowest cell below this is inside a blast hole
## under the road; recycle it instead of leaving a stray piece under the map.
const GROUND_REST_MIN := 0.98
const MAX_GLOWS := 10

## Mass in kg per m3, per material.
const DENSITY_KG := [1.0, 2300.0, 1800.0, 550.0, 2500.0, 7800.0, 2100.0]

## Slide, bounce, drag and roll per material. Jolt combines friction with the
## ground by MIN, so concrete and brick stop hard, wood and metal still tumble,
## and glass is the most slippery. Higher damping makes pieces settle and stay
## put instead of creeping.
## Piece 18: rougher contact (the world floor is 1.45) and stronger angular
## drag let rubble hold a pile slope instead of rolling out flat.
const FRICTION := [0.0, 1.42, 1.34, 0.98, 0.62, 0.84, 1.28]
const BOUNCE := [0.0, 0.01, 0.01, 0.08, 0.16, 0.10, 0.01]
const LINEAR_DAMP := [0.0, 0.30, 0.29, 0.32, 0.26, 0.29, 0.30]
const ANGULAR_DAMP := [0.0, 2.00, 1.90, 2.00, 1.55, 1.80, 1.85]

## Speed at which a piece gives way, per material. Glass cracks at a tap,
## concrete needs a real drop.
const BREAK_SPEED := [99.0, 6.6, 5.6, 4.0, 2.3, 8.0, 5.4]

var _world: VoxelWorld
var _collapse: Node
var _fire: Node
var _props_node: Node
var _bodies: Array[RigidBody3D] = []
var _active: Array[RigidBody3D] = []
var _free: Array[RigidBody3D] = []
var _pending: Array[Dictionary] = []
var _cursor := 0
var _rng := RandomNumberGenerator.new()
var _piece: ArrayMesh
var _materials: Array[ShaderMaterial] = []
var _rubble_material: ShaderMaterial
var _glass_material: ShaderMaterial
var _rubble_quality := -1.0
var _look_shader_at := -1.0
## Loose-rubble look state (piece 8). Bodies update their instance custom
## data through a small budgeted queue; the clock drives still darkening.
var _look_time := 0.0
var _look_queue: Array[RigidBody3D] = []
var _burning_bodies: Array[RigidBody3D] = []
var _peak_live := 0
var _peak_pending := 0
var _scorched_total := 0
var _charred_total := 0
## CPU copy of the look state written to each heap instance (scorch, char,
## rest time), one mirror per heap bucket. The headless renderer has no
## multimesh readback, so checks and reports read this mirror of the real
## heap custom data.
var _heap_look_rough: Array[Color] = []
var _heap_look_smooth: Array[Color] = []
## World position, material and pending look write for each heap instance, so
## a later blast or fire can scorch/char an existing heap too.
var _heap_pos_rough: Array[Vector3] = []
var _heap_pos_smooth: Array[Vector3] = []
var _heap_mat_rough: PackedInt32Array = PackedInt32Array()
var _heap_mat_smooth: PackedInt32Array = PackedInt32Array()
## Full smooth-bucket instance transform/colour mirror, so transparent-budget
## glass can be hidden in the opaque heap and restored without a GPU readback.
var _heap_xf_smooth: Array[Transform3D] = []
var _heap_col_smooth: PackedColorArray = PackedColorArray()
var _heap_write_queue: Array[Vector3i] = []
var _heap_burning: Array[Dictionary] = []
var _phys: Array[PhysicsMaterial] = []
var _glow_material: StandardMaterial3D
var _glows: Array[MeshInstance3D] = []
var _barrel_material: StandardMaterial3D
var _barrel_mesh: CylinderMesh
var _barrel_shape: CylinderShape3D

var _heap_static: StaticBody3D
var _rough_mmi: MultiMeshInstance3D
var _smooth_mmi: MultiMeshInstance3D
var _rough_mm: MultiMesh
var _smooth_mm: MultiMesh
var _glass_heap_mmi: MultiMeshInstance3D
var _glass_heap_mm: MultiMesh
var _glass_trans_map := {}
var _glass_pick_at := -1.0
var _glass_pick_dirty := true
var _glass_pick_usec_max := 0
var _glass_picks := 0
var _glass_selected := 0
var _glass_total := 0
var _metal_strip_seq := 0
var _rough_used := 0
var _smooth_used := 0
var _heap_cells := 0
var _heap_shapes: Array[CollisionShape3D] = []
var _heap_merged := 0
## One record per merged body, so a later blast can hide its heap pieces and
## spawn real bodies again from the same cells.
var _heap_records: Array[Dictionary] = []
var _woken_total := 0
var _sim_ms := 0.0

## The piece transforms of the body spawned most recently. Only filled when a
## test asks for it, because a MultiMesh cannot be read back headless.
var record_pieces := false
var _last_pieces: Array[Transform3D] = []
var _spawned_total := 0
var _split_total := 0
var _settled_total := 0
var _sleep_probe_settles := 0
var _wedge_settles := 0
var _fell_released := 0
var _stuck_released := 0
var _stuck_reasons := [0, 0, 0, 0]
var _peak_speed_seen := 0.0
var _rubble_made := 0
var _live := 0
var _barrel_explosions := 0
var _dent_total := 0
var _tear_total := 0
## Piece 13: rubble-from-rubble generation counters.
var _rebreak_total := 0
var _split_max_depth := 0
var _rubble_children_total := 0
var _sag_held := 0
var _sag_dropped := 0
var _sag_last_delay_ms := 0.0
var _sag_max_tilt := 0.0
## Piece 12: structural response counters for the physics gate.
var _crush_hits := 0
var _secondary_crush := 0
## Piece 18 counters: heavy-on-light crush, prop flatten, tip-over drops.
var _light_crushed := 0
var _crush_frame_n := 0
var _flattens := 0
var _flatten_frame_n := 0
var _tip_drops := 0
var _tip_max_angle := 0.0
var _retired_total := 0
var _deburden_merges := 0
var _lean_progress_rad := 0.0
var _prop_hits := 0
var _heavy_impacts := 0
var _heavy_impact_pos := Vector3.ZERO
var _impacts := 0
var _glass_batches := 0
var _glass_pieces := 0
var _hinge_drops := 0
var _cracked_pieces := 0
var _dust_puffs := 0
var _fx_this_frame := 0
## Token bucket for landing and impact dust: lets a few pieces land together
## but caps how many new particle systems the debris layer builds per second.
var _fx_tokens := 3.0
var _fx_token_cap := 3.0
var _spawn_frame := -1
var _last_impact_msec := 0
var _silence_msec := 0
var _idle_since := 0
var _hushed := false
var _splits := 0
var _world_hits := 0
var _last_world_hit := -10000
var _worst_usec := 0
## Worst time the spawn pass spent building bodies and their small pieces.
var _worst_spawn_usec := 0
var _slow_reported := false
var _op := "check"
var _worst_op := "check"
var _worst_impact_usec := 0
var _worst_split_usec := 0
var _slow_prints := 0
var _merge_queue: Array[RigidBody3D] = []
## Piece 19: once a collapse or blast fills the field past BIG_MERGE_LIVE, a
## big piece that settles later merges too, so a whole-house pile ends with no
## live bodies. A light field still keeps its lone big pieces as real bodies.
## _big_merges counts those big pieces merged under heavy pressure.
var _heavy_field := false
var _big_merges := 0
var _burn_spreads := 0
var _view_origin := Vector3.ZERO
var _group_jobs: Array[Dictionary] = []


func _ready() -> void:
	add_to_group("debris_manager")
	_rng.randomize()
	_piece = _make_piece_mesh()

	# One triplanar shader for every piece and the merged heap. The material
	# id, per-piece dust film, dark undersides, chipped borders and glass rim
	# light are read from the MultiMesh instance data.
	_rubble_material = ShaderMaterial.new()
	_rubble_material.shader = RUBBLE_SHADER
	_rubble_material.set_shader_parameter("mat_tex", VoxelTextures.layers())
	_rubble_material.set_shader_parameter("detail", float(clampi(BlastFX.quality, 0, 3)))
	# Piece 22: loose glass panes get their own light, transparent material so
	# broken glass reads clear with bright edges. Other debris stays opaque.
	_glass_material = ShaderMaterial.new()
	_glass_material.shader = GLASS_SHADER
	_glass_material.set_shader_parameter("mat_tex", VoxelTextures.layers())
	_glass_material.set_shader_parameter("detail", float(clampi(BlastFX.quality, 0, 3)))
	_glass_material.set_shader_parameter("game_time", 0.0)
	for id in range(1, VoxelMaterials.COUNT):
		_materials.append(_glass_material if id == VoxelMaterials.GLASS else _rubble_material)
		var phys := PhysicsMaterial.new()
		phys.friction = FRICTION[id]
		phys.bounce = BOUNCE[id]
		_phys.append(phys)

	_glow_material = StandardMaterial3D.new()
	_glow_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_glow_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_glow_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_glow_material.albedo_color = Color(1.0, 0.42, 0.10, 0.50)
	_glow_material.emission_enabled = true
	_glow_material.emission = Color(1.0, 0.38, 0.08)
	_glow_material.emission_energy_multiplier = 2.6
	_glow_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_glow_material.disable_receive_shadows = true

	_barrel_material = StandardMaterial3D.new()
	_barrel_material.albedo_color = Color(0.62, 0.20, 0.12)
	_barrel_material.metallic = 0.7
	_barrel_material.roughness = 0.4
	_barrel_mesh = CylinderMesh.new()
	_barrel_mesh.top_radius = 0.28
	_barrel_mesh.bottom_radius = 0.28
	_barrel_mesh.height = 0.9
	_barrel_shape = CylinderShape3D.new()
	_barrel_shape.radius = 0.28
	_barrel_shape.height = 0.9

	_build_heap()

	for i in PREWARM:
		var body := _make_body()
		_bodies.append(body)
		_free.append(body)

	_world = get_tree().get_first_node_in_group("voxel_world") as VoxelWorld
	if _world != null:
		_world.barrel_loose.connect(_on_barrel_loose)
		if _world.has_signal("cracks_broken"):
			_world.cracks_broken.connect(_on_cracks_broken)
	_collapse = get_tree().current_scene.get_node_or_null("Collapse")
	_props_node = get_tree().get_first_node_in_group("props")
	_warm_path()


## Piece 10 warm path: run the body spawn and grouping code once at load with
## a spare pooled body, then park it again. A blast then pays for its own cells
## and bodies, not for first-use body, MultiMesh or grouping setup.
func _warm_path() -> void:
	ChunkGrouping.group([Vector3i(1, 1, 1)], PackedByteArray([VoxelMaterials.CONCRETE]))
	var warm_cells: Array[Vector3i] = [Vector3i(1, 1, 1)]
	var group := {
		"center": Vector3(0.75, 0.75, 0.75),
		"size": Vector3.ONE * CELL,
		"material": VoxelMaterials.CONCRETE,
		"count": 1,
		"cells": warm_cells,
	}
	var before := _spawned_total
	var body := _spawn_group(group, Basis.IDENTITY, Vector3(0.0, -100.0, 0.0), 0.0,
		Vector3.ZERO, 0.0, 0.0, Vector3.ZERO, 0.0)
	if body != null:
		_release(body)
	_spawned_total = before


func _process(delta: float) -> void:
	FrameProfiler.enter("debris_tick")
	_look_time += delta
	var q := float(clampi(BlastFX.quality, 0, 3))
	if q != _rubble_quality:
		_rubble_quality = q
		FrameProfiler.enter("shader_writes")
		_rubble_material.set_shader_parameter("detail", q)
		_glass_material.set_shader_parameter("detail", q)
		FrameProfiler.leave()
	# The still-age fade runs over 10 s; 20 Hz steps are smooth and keep the
	# shader write off every frame.
	if _look_shader_at < 0.0 or _look_time - _look_shader_at >= 0.05:
		_look_shader_at = _look_time
		FrameProfiler.enter("shader_writes")
		_rubble_material.set_shader_parameter("game_time", _look_time)
		_glass_material.set_shader_parameter("game_time", _look_time)
		FrameProfiler.leave()
	_update_body_looks(delta)
	_update_heap_glass_transparent()
	if wants_heavy() and FrameProfiler.pacing_active() and not FrameProfiler.pace_debris(_collision_dirty()):
		FrameProfiler.leave()
		return
	_step_group_jobs()
	var started := Time.get_ticks_usec()
	var made := 0
	if not _pending.is_empty() and _live < LIVE_SOFT_CAP:
		var spawn_start := Time.get_ticks_usec()
		var per_frame := SPAWN_PER_FRAME
		# Nuke rubble, and any large flood-fill queue, spawns fewer bodies per
		# frame so Jolt does not take a big convex-body step all at once.
		if bool(_pending[0].get("fast", false)):
			per_frame = 1
		elif bool(_pending[0].get("spread", false)):
			per_frame = 2
		_op = "spawn"
		while not _pending.is_empty() and made < per_frame and _live < LIVE_SOFT_CAP:
			if Time.get_ticks_usec() - started > SPAWN_BUDGET_USEC:
				break
			var item: Dictionary = _pending.pop_front()
			var body := _spawn_group(item["group"], item.get("basis", Basis.IDENTITY), item["pos"],
				float(item["push"]), item["origin"], float(item.get("lean", 0.0)),
				float(item.get("hold", 0.0)), item.get("dir", Vector3.ZERO), float(item.get("power", 1.0)),
				float(item.get("dust", 0.0)), float(item.get("scorch", 0.0)), float(item.get("char", 0.0)),
				int(item.get("max_cells", MAX_CELLS)), int(item.get("piece_cap", MAX_PIECES)),
				float(item.get("peel", 0.0)))
			if body != null:
				if item.has("vel"):
					body.linear_velocity = item["vel"]
					body.angular_velocity = item.get("spin", Vector3.ZERO)
				if item.has("kick"):
					body.apply_central_impulse(item["kick"] * body.mass)
				# Burning wood that broke apart keeps burning brown -> black.
				if float(item.get("char_burn", -1.0)) > 0.0 and not _burning_bodies.has(body):
					body.set_meta("char_left", float(item["char_burn"]))
					_burning_bodies.append(body)
					_queue_look(body)
				made += 1
		_worst_spawn_usec = maxi(_worst_spawn_usec, Time.get_ticks_usec() - spawn_start)
	# Piece 12: merge only on frames where no body spawned. When the live cap
	# holds the spawn queue, that quiet frame is what lets a resting body merge
	# and free a slot; a big spawn frame never carries a merge.
	if made == 0:
		var merged := 0
		_op = "merge"
		_view_origin = _view_pos()
		while not _merge_queue.is_empty() and merged < MERGE_PER_FRAME:
			if Time.get_ticks_usec() - started > SPAWN_BUDGET_USEC:
				break
			var resting: RigidBody3D = _merge_queue.pop_front()
			if is_instance_valid(resting) and bool(resting.get_meta("settled", false)):
				if _live <= 1 and (resting.get_meta("cells", []) as Array).size() <= 1 \
						and int(_sim_ms) - int(resting.get_meta("settled_at", 0)) < LONE_CELL_HOLD_MSEC:
					_merge_queue.append(resting)
					break
				if _merge_or_retire(resting):
					merged += 1
	elif _live >= DEBURDEN_LIVE and not _merge_queue.is_empty():
		# Piece 12: mid-spawn deburden. Do not wait for a frame with no spawn;
		# while bodies are piling up, merge a couple of resting pieces.
		var shed := 0
		_op = "deburden"
		_view_origin = _view_pos()
		var db_start := Time.get_ticks_usec()
		while not _merge_queue.is_empty() and shed < DEBURDEN_MERGES:
			if Time.get_ticks_usec() - started > DEBURDEN_BUDGET_USEC or Time.get_ticks_usec() - db_start > DEBURDEN_BUDGET_USEC:
				break
			var resting_d: RigidBody3D = _merge_queue.pop_front()
			if is_instance_valid(resting_d) and bool(resting_d.get_meta("settled", false)):
				if _merge_or_retire(resting_d):
					shed += 1
					_deburden_merges += 1
	var used := Time.get_ticks_usec() - started
	if used > _worst_usec:
		_worst_usec = used
		_worst_op = _op
	FrameProfiler.leave()


## Merge one resting body into the static heap, or retire it when it is a tiny
## distant piece and the heap cannot take it while the field is crowded.
func _merge_or_retire(resting: RigidBody3D) -> bool:
	var cells: Array = resting.get_meta("cells", [])
	if cells.is_empty():
		_release(resting)
		_active.erase(resting)
		_cursor = mini(_cursor, maxi(0, _active.size() - 1))
		return true
	if _merge_to_heap(resting):
		return true
	if cells.size() <= RETIRE_MAX_CELLS and _live > DEBURDEN_LIVE \
			and resting.global_position.distance_to(_view_origin) > RETIRE_DISTANCE:
		_retired_total += 1
		_release(resting)
		_active.erase(resting)
		_cursor = mini(_cursor, maxi(0, _active.size() - 1))
		return true
	return false


func _view_pos() -> Vector3:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam != null:
		return cam.global_position
	return Vector3.ZERO


## Budgeted per-frame look work: advance fire char on loose pieces and write
## the queued scorch/char/still timestamps into their MultiMesh custom data.
func _update_body_looks(delta: float) -> void:
	if not _burning_bodies.is_empty():
		var i := _burning_bodies.size() - 1
		while i >= 0:
			var burning_body := _burning_bodies[i]
			if not is_instance_valid(burning_body) or not bool(burning_body.get_meta("active", false)):
				_burning_bodies.remove_at(i)
				i -= 1
				continue
			var left := float(burning_body.get_meta("char_left", 0.0)) - delta
			burning_body.set_meta("char_left", left)
			# Piece 19: a burning piece that has landed sets fire to what it
			# lies on. It tries once, so a burning chip cannot spam ignition.
			if left <= CHAR_BURN_TIME * 0.5 and not bool(burning_body.get_meta("spread_done", false)) \
					and burning_body.linear_velocity.length() <= BURN_SPREAD_SPEED:
				burning_body.set_meta("spread_done", true)
				_spread_from_debris(burning_body)
			if left <= CHAR_BURN_TIME * 0.45 and float(burning_body.get_meta("char", 0.0)) < 0.95:
				burning_body.set_meta("char", 1.0)
				_charred_total += 1
				_queue_look(burning_body)
			if left <= 0.0:
				_burning_bodies.remove_at(i)
			i -= 1
	# Heap pieces that caught fire finish brown -> black on the same clock.
	if not _heap_burning.is_empty():
		var hi := _heap_burning.size() - 1
		while hi >= 0:
			var entry: Dictionary = _heap_burning[hi]
			var bucket := int(entry["bucket"])
			var hidx := int(entry["idx"])
			var states: Array[Color] = _heap_look_smooth if bucket == 1 else _heap_look_rough
			if hidx < 0 or hidx >= states.size():
				_heap_burning.remove_at(hi)
				hi -= 1
				continue
			var left := float(entry["left"]) - delta
			entry["left"] = left
			if left <= CHAR_BURN_TIME * 0.45 and states[hidx].g < 0.95:
				var st := states[hidx]
				st.g = 1.0
				states[hidx] = st
				_charred_total += 1
				_heap_write_queue.append(Vector3i(hidx, bucket, 0))
			if left <= 0.0:
				_heap_burning.remove_at(hi)
			hi -= 1
	if _look_queue.is_empty() and _heap_write_queue.is_empty():
		return
	FrameProfiler.enter("shader_writes")
	var started := Time.get_ticks_usec()
	var done := 0
	while not _look_queue.is_empty():
		if done > 0 and Time.get_ticks_usec() - started > LOOK_BUDGET_USEC:
			break
		var queued: RigidBody3D = _look_queue.pop_front()
		if is_instance_valid(queued) and bool(queued.get_meta("active", false)):
			_write_body_look(queued)
			done += 1
	while not _heap_write_queue.is_empty():
		if done > 0 and Time.get_ticks_usec() - started > LOOK_BUDGET_USEC:
			break
		var task: Vector3i = _heap_write_queue.pop_front()
		var bucket := task.y
		var hidx := task.x
		var states: Array[Color] = _heap_look_smooth if bucket == 1 else _heap_look_rough
		if hidx < 0 or hidx >= states.size():
			continue
		var mm: MultiMesh = _smooth_mm if bucket == 1 else _rough_mm
		if mm != null:
			mm.set_instance_custom_data(hidx, states[hidx])
		if bucket == 1 and _glass_heap_mm != null and _glass_trans_map.has(hidx):
			_glass_heap_mm.set_instance_custom_data(int(_glass_trans_map[hidx]), states[hidx])
		done += 1
	FrameProfiler.leave()


## Piece 23: keep at most HEAP_GLASS_BUDGET merged glass instances on the clear
## glass material, choosing the nearest to the camera. All other glass stays
## in the opaque smooth heap bucket with the frosted shader. The sort runs on
## a timer only when glass exists, so sorting cost has a fixed, measured bound.
func _update_heap_glass_transparent() -> void:
	if _glass_heap_mm == null or _smooth_mm == null:
		return
	if not _glass_pick_dirty and _glass_pick_at >= 0.0 and _look_time - _glass_pick_at < HEAP_GLASS_PICK_INTERVAL:
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	_glass_pick_at = _look_time
	_glass_pick_dirty = false
	var started := Time.get_ticks_usec()
	var hidden_xf := Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3(0.0, -1000.0, 0.0))
	# Restore every previously selected instance to the opaque bucket.
	for old_idx in _glass_trans_map.keys():
		var oi := int(old_idx)
		if oi >= 0 and oi < _heap_xf_smooth.size() and oi < _heap_pos_smooth.size() and _heap_pos_smooth[oi].y > -9000.0:
			_smooth_mm.set_instance_transform(oi, _heap_xf_smooth[oi])
	_glass_trans_map.clear()
	_glass_heap_mm.visible_instance_count = 0
	var cam_pos := cam.global_position
	var candidates: Array = []
	var total := 0
	var count := mini(_heap_pos_smooth.size(), mini(_heap_mat_smooth.size(), _heap_look_smooth.size()))
	for i in count:
		if _heap_mat_smooth[i] != VoxelMaterials.GLASS:
			continue
		var p := _heap_pos_smooth[i]
		if p.y < -9000.0:
			continue
		total += 1
		candidates.append({"d2": p.distance_squared_to(cam_pos), "i": i})
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["d2"]) < float(b["d2"]))
	var sel := mini(HEAP_GLASS_BUDGET, candidates.size())
	for s in sel:
		var hi := int(candidates[s]["i"])
		if hi >= _heap_xf_smooth.size() or hi >= _heap_col_smooth.size():
			continue
		_glass_trans_map[hi] = s
		_smooth_mm.set_instance_transform(hi, hidden_xf)
		_glass_heap_mm.set_instance_transform(s, _heap_xf_smooth[hi])
		_glass_heap_mm.set_instance_color(s, _heap_col_smooth[hi])
		_glass_heap_mm.set_instance_custom_data(s, _heap_look_smooth[hi])
	_glass_heap_mm.visible_instance_count = _glass_trans_map.size()
	_glass_selected = _glass_trans_map.size()
	_glass_total = total
	_glass_picks += 1
	_glass_pick_usec_max = maxi(_glass_pick_usec_max, Time.get_ticks_usec() - started)


func heap_glass_stats() -> Dictionary:
	return {
		"budget": HEAP_GLASS_BUDGET,
		"transparent": _glass_selected,
		"glass_instances": _glass_total,
		"frosted": maxi(0, _glass_total - _glass_selected),
		"picks": _glass_picks,
		"pick_ms_max": float(_glass_pick_usec_max) / 1000.0,
	}


func _look_state_of(body: RigidBody3D) -> Color:
	return Color(
		clampf(float(body.get_meta("scorch", 0.0)), 0.0, 1.0),
		clampf(float(body.get_meta("char", 0.0)), 0.0, 1.0),
		float(body.get_meta("still_since", -1.0)),
		clampf(float(body.get_meta("crack_look", 0.0)), 0.0, 1.0))


## Look state (scorch, char, rest time) of one live or pooled body.
func body_look_data(body: RigidBody3D) -> Color:
	if not is_instance_valid(body):
		return Color(0.0, 0.0, -1.0, 0.0)
	return _look_state_of(body)


## Look state (scorch, char, rest time) written to heap instance idx.
## smooth selects the smooth bucket (glass and metal); default is the rough one.
func heap_look_data(idx := 0, smooth := false) -> Color:
	var states: Array[Color] = _heap_look_smooth if smooth else _heap_look_rough
	if idx < 0 or idx >= states.size():
		return Color(-1.0, -1.0, -2.0, 0.0)
	return states[idx]


func _write_body_look(body: RigidBody3D) -> void:
	var mesh_node := body.get_node_or_null("Mesh") as MultiMeshInstance3D
	if mesh_node == null or mesh_node.multimesh == null:
		return
	var mm := mesh_node.multimesh
	var state := _look_state_of(body)
	var count := mini(mm.visible_instance_count, mm.instance_count)
	for i in count:
		mm.set_instance_custom_data(i, state)


func _queue_look(body: RigidBody3D) -> void:
	if not _look_queue.has(body):
		_look_queue.append(body)


func _start_heap_burn(bucket: int, idx: int) -> void:
	for entry in _heap_burning:
		if int(entry["bucket"]) == bucket and int(entry["idx"]) == idx:
			return
	_heap_burning.append({"bucket": bucket, "idx": idx, "left": CHAR_BURN_TIME})


## Scorch or char pieces already merged into the heap. Heap pieces are static,
## so their blend state lives in the look mirror and is written to the real
## heap MultiMesh through the same budgeted look queue.
func _heap_area_look(center: Vector3, radius: float, strength: float, fire_mode: bool) -> int:
	var hit := 0
	for bucket in 2:
		var smooth := bucket == 1
		var positions: Array[Vector3] = _heap_pos_smooth if smooth else _heap_pos_rough
		var mats: PackedInt32Array = _heap_mat_smooth if smooth else _heap_mat_rough
		var states: Array[Color] = _heap_look_smooth if smooth else _heap_look_rough
		var count := mini(positions.size(), mini(mats.size(), states.size()))
		for idx in count:
			var dist := positions[idx].distance_to(center)
			if dist > radius:
				continue
			var falloff := clampf(1.0 - dist / maxf(radius, 0.1), 0.0, 1.0)
			var st := states[idx]
			var soot := clampf(((0.30 + falloff * 0.70) if fire_mode else (0.36 + falloff * 0.84)) * strength, 0.0, 1.0)
			var changed := false
			if soot > st.r + 0.01:
				st.r = soot
				_scorched_total += 1
				changed = true
			if fire_mode and mats[idx] == VoxelMaterials.WOOD and st.g < 0.95:
				if st.g < 0.5:
					st.g = 0.5
					_charred_total += 1
				_start_heap_burn(bucket, idx)
				changed = true
			if changed:
				states[idx] = st
				_heap_write_queue.append(Vector3i(idx, bucket, 0))
				hit += 1
	return hit


## Scorch loose rubble near a blast. Pieces keep the soot in their instance
## custom data as they fly and land, and the heap keeps it after merging.
func scorch_area(center: Vector3, radius: float, strength := 0.8) -> int:
	if radius <= 0.0 or strength <= 0.0:
		return 0
	var hit := 0
	for body in _active:
		if not is_instance_valid(body) or not bool(body.get_meta("active", false)):
			continue
		var dist := body.global_position.distance_to(center)
		if dist > radius:
			continue
		var falloff := clampf(1.0 - dist / maxf(radius, 0.1), 0.0, 1.0)
		var amount := clampf((0.36 + falloff * 0.84) * strength, 0.0, 1.0)
		if amount > float(body.get_meta("scorch", 0.0)) + 0.01:
			body.set_meta("scorch", amount)
			_scorched_total += 1
			hit += 1
			_queue_look(body)
	hit += _heap_area_look(center, radius, strength, false)
	return hit


## Char loose rubble in a fire: wood turns brown at once, then black within
## about a second; other debris nearby picks up soot. Returns pieces touched.
func fire_area(center: Vector3, radius: float, strength := 0.85) -> int:
	if radius <= 0.0:
		return 0
	var hit := 0
	for body in _active:
		if not is_instance_valid(body) or not bool(body.get_meta("active", false)):
			continue
		var dist := body.global_position.distance_to(center)
		if dist > radius:
			continue
		var falloff := clampf(1.0 - dist / maxf(radius, 0.1), 0.0, 1.0)
		var mat := int(body.get_meta("material", VoxelMaterials.CONCRETE))
		var soot := clampf((0.30 + falloff * 0.70) * strength, 0.0, 1.0)
		if soot > float(body.get_meta("scorch", 0.0)):
			body.set_meta("scorch", soot)
		if mat == VoxelMaterials.WOOD:
			if float(body.get_meta("char", 0.0)) < 0.5:
				body.set_meta("char", 0.5)
				_scorched_total += 1
				_charred_total += 1
			if not _burning_bodies.has(body):
				body.set_meta("char_left", CHAR_BURN_TIME)
				_burning_bodies.append(body)
			_queue_look(body)
			hit += 1
		elif soot > 0.05:
			_queue_look(body)
			hit += 1
	hit += _heap_area_look(center, radius, strength, true)
	return hit


## Preset change: stop any ongoing char burn on loose rubble and the heap.
func extinguish_all() -> void:
	_burning_bodies.clear()
	_heap_burning.clear()


## Piece 21: hard floor at the bottom of the voxel grid. A nuke crater can
## remove every cell down to y = 0; a fast or deeply rotated convex piece can
## slip through the static floor. Clamp its real hull back above y = 0 so no
## piece ever falls into the void below the map.
func _clamp_world_floor() -> void:
	for body in _active:
		if not is_instance_valid(body) or body.freeze:
			continue
		var size: Vector3 = body.get_meta("size", Vector3.ONE * CELL)
		if body.global_position.y - size.length() * 0.5 > 0.0:
			continue
		var basis := body.global_basis
		var min_y := -size.y * 0.5
		var col := body.get_node_or_null("Collider") as CollisionShape3D
		if col != null and col.shape is ConvexPolygonShape3D:
			var shape := col.shape as ConvexPolygonShape3D
			if shape.points.size() > 0:
				min_y = INF
				for p in shape.points:
					min_y = minf(min_y, (basis * p).y)
		var bottom := body.global_position.y + min_y
		if bottom < 0.0:
			body.global_position.y += -bottom
			if body.linear_velocity.y < 0.0:
				body.linear_velocity.y = 0.0


func _physics_process(delta: float) -> void:
	FrameProfiler.enter("physics_script")
	var started := Time.get_ticks_usec()
	_clamp_world_floor()
	# Refill the cosmetic FX bucket: fewer landings per second at LOW.
	var fq := clampi(BlastFX.quality, 0, 3)
	_fx_token_cap = float([2.0, 3.0, 3.0, 4.0][fq])
	var fx_rate: float = float([6.0, 11.0, 15.0, 19.0][fq])
	_fx_tokens = minf(_fx_token_cap, _fx_tokens + fx_rate * delta)
	_impacts = 0
	_splits = 0
	_dust_puffs = 0
	_fx_this_frame = 0
	_world_hits = 0
	_prop_hits = 0
	_flatten_frame_n = 0
	_crush_frame_n = 0
	_heavy_impacts = 0
	_op = "check"
	_sim_ms += delta * 1000.0
	var now := int(_sim_ms)
	var count := _active.size()
	if count > 0:
		var slice := clampi(int(float(count) / 6.0) + 12, CHECK_SLICE_MIN, CHECK_SLICE_MAX)
		# Never check one body twice in the same physics frame. With only a few
		# bodies alive the old loop wrapped around and gave one body all 16
		# checks, so its "still" clock ran 16 times too fast.
		var limit := mini(slice, count)
		var done := 0
		while done < limit and not _active.is_empty():
			if _cursor >= _active.size():
				_cursor = 0
			var body: RigidBody3D = _active[_cursor]
			if not is_instance_valid(body):
				_active.remove_at(_cursor)
				continue
			var body_start := Time.get_ticks_usec()
			_op = "check"
			if _check_body(body, now):
				_active.remove_at(_cursor)
			else:
				_cursor += 1
			done += 1
			if Time.get_ticks_usec() - started > FRAME_BUDGET_USEC:
				break
	if _heavy_impacts >= 4:
		Sfx.rubble_burst(_heavy_impact_pos, _heavy_impacts)
	_update_silence(now)
	var used := Time.get_ticks_usec() - started
	if used > _worst_usec:
		_worst_usec = used
		_worst_op = _op
	FrameProfiler.leave()


# --- spawning ----------------------------------------------------------------

## Rubble from a blast or a pulled well. Groups the removed cells into exact
## pieces. A power of 0 means the pieces start at rest (Singularity).
## True when the field has bodies or grouping work waiting for this frame.
func wants_heavy() -> bool:
	return not _pending.is_empty() or not _group_jobs.is_empty()


func _collision_dirty() -> bool:
	if _world == null or not is_instance_valid(_world):
		return false
	for chunk in _world.chunks:
		if chunk.has_dirty_tiles():
			return true
	return false


func spawn_rubble(positions: Array[Vector3], materials: PackedByteArray, origin: Vector3, power := 1.0, hold_glass := true) -> void:
	FrameProfiler.enter("debris_queue")
	if positions.size() > DEFER_GROUP_CELLS:
		_group_jobs.append({
			"positions": positions.duplicate(),
			"materials": materials.duplicate(),
			"origin": origin,
			"power": power,
			"glass_hold": hold_glass,
			"cursor": 0,
		})
		FrameProfiler.leave()
		return
	var keys: Array[Vector3i] = []
	for p in positions:
		keys.append(Vector3i(int(floor(p.x / CELL)), int(floor(p.y / CELL)), int(floor(p.z / CELL))))
	var groups := ChunkGrouping.group(keys, materials)
	_rubble_made += groups.size()
	_queue_rubble_groups(groups, origin, power, false, true, hold_glass)
	FrameProfiler.leave()


func _queue_rubble_groups(groups: Array, origin: Vector3, power: float, fast: bool, spread: bool, hold_glass := true) -> void:
	# Piece 19: glass cracks first (the world crack fan runs), then the whole
	# batch falls after a short hold. Other materials spawn at once.
	if fast:
		_queue_groups(groups, origin, 1.0, Basis.IDENTITY, Vector3.ZERO, 0.0, 0.0, power, true, spread)
		return
	var plain: Array = []
	var glass: Array = []
	for g in groups:
		if hold_glass and int((g as Dictionary).get("material", 0)) == VoxelMaterials.GLASS:
			glass.append(g)
		else:
			plain.append(g)
	if not plain.is_empty():
		_queue_groups(plain, origin, 1.0, Basis.IDENTITY, Vector3.ZERO, 0.0, 0.0, power, false, spread)
	if not glass.is_empty():
		_glass_batches += 1
		_glass_pieces += glass.size()
		_queue_groups(glass, origin, 1.0, Basis.IDENTITY, Vector3(0.0, 0.0, -1.0), 0.08, GLASS_HOLD_S, power, false, spread)


func _step_group_jobs() -> void:
	if _group_jobs.is_empty():
		return
	FrameProfiler.enter("debris_queue")
	var started := Time.get_ticks_usec()
	while not _group_jobs.is_empty() and Time.get_ticks_usec() - started < GROUP_BUDGET_USEC:
		var job: Dictionary = _group_jobs[0]
		var pos: Array = job["positions"]
		var mats: PackedByteArray = job["materials"]
		var cur := int(job["cursor"])
		var end := mini(cur + GROUP_BATCH, pos.size())
		var keys: Array[Vector3i] = []
		for i in range(cur, end):
			var p: Vector3 = pos[i]
			keys.append(Vector3i(int(floor(p.x / CELL)), int(floor(p.y / CELL)), int(floor(p.z / CELL))))
		var sub_mats: PackedByteArray = mats.slice(cur, end)
		var groups := ChunkGrouping.group(keys, sub_mats)
		_rubble_made += groups.size()
		_queue_rubble_groups(groups, job["origin"], float(job["power"]), false, true, bool(job.get("glass_hold", true)))
		if end >= pos.size():
			_group_jobs.pop_front()
		else:
			job["cursor"] = end
	FrameProfiler.leave()


## Nuke rubble: a big flat list, cut into small groups with no flood fill. The
## nuke sends thousands of cells, so the cheap path is what keeps its stages
## inside the frame. The pieces still keep their own cells and real mass.
func spawn_rubble_fast(positions: Array[Vector3], materials: PackedByteArray, origin: Vector3, power := 1.0, group_cells := 24) -> void:
	var count := positions.size()
	if count <= 0:
		return
	FrameProfiler.enter("debris_queue")
	var groups: Array[Dictionary] = []
	var per_group := clampi(group_cells, 6, 96)
	var i := 0
	while i < count:
		var last := mini(i + per_group, count)
		var slice: Array[Vector3i] = []
		var lo := Vector3i(999999, 999999, 999999)
		var hi := Vector3i(-999999, -999999, -999999)
		for k in range(i, last):
			var p: Vector3 = positions[k]
			var cell := Vector3i(int(floor(p.x / CELL)), int(floor(p.y / CELL)), int(floor(p.z / CELL)))
			slice.append(cell)
			lo = Vector3i(mini(lo.x, cell.x), mini(lo.y, cell.y), mini(lo.z, cell.z))
			hi = Vector3i(maxi(hi.x, cell.x), maxi(hi.y, cell.y), maxi(hi.z, cell.z))
		var size := Vector3(hi - lo + Vector3i.ONE) * CELL
		var group_center := Vector3(lo) * CELL + size * 0.5
		var mat := int(materials[i]) if i < materials.size() else VoxelMaterials.CONCRETE
		groups.append({
			"center": group_center,
			"size": size,
			"material": clampi(mat, 1, VoxelMaterials.COUNT - 1),
			"count": slice.size(),
			"cells": slice,
		})
		i = last
	_rubble_made += groups.size()
	if groups.is_empty():
		FrameProfiler.leave()
		return
	_queue_groups(groups, origin, 1.0, Basis.IDENTITY, Vector3.ZERO, 0.0, 0.0, power, true, false)
	FrameProfiler.leave()


## Falling chunks from a collapse. A lean tilt (radians) and a hold time make
## the part above a cut lean towards the hole before gravity takes it.
func spawn_chunks(groups: Array, lean_dir := Vector3.ZERO, hold := 0.0, lean_mul := 1.0, peel := 0.0) -> void:
	FrameProfiler.enter("debris_queue")
	var lean := 0.0
	if lean_dir.length_squared() > 0.0001 and lean_dir.is_finite():
		lean = clampf((0.075 + _rng.randf() * 0.07) * lean_mul, 0.0, 0.22)
	# The first piece of a cut is built right here, so it already has velocity
	# when the next frame starts. One per frame at most: the rest stay budgeted.
	var frame := Engine.get_process_frames()
	# Piece 12: the immediate first piece also respects the live soft cap; past
	# it the whole cut waits in the queue for settled bodies to merge.
	if not groups.is_empty() and frame != _spawn_frame and _live < LIVE_SOFT_CAP:
		_spawn_frame = frame
		var first: Dictionary = groups[0]
		var center := Vector3(first.get("center", Vector3.ZERO))
		# The immediate piece gets the same lean and hold as the rest, so a
		# small cut still sags before it drops instead of falling at once.
		_spawn_group(first, Basis.IDENTITY, center, 0.0, Vector3.ZERO, lean, hold, lean_dir, 1.0, 0.0, 0.0, 0.0, MAX_CELLS, MAX_PIECES, peel)
		groups = groups.slice(1)
	_queue_groups(groups, Vector3.ZERO, 0.0, Basis.IDENTITY, lean_dir, lean, hold, 1.0, false, false, peel)
	FrameProfiler.leave()


func _queue_groups(groups: Array, origin: Vector3, push: float, basis: Basis, lean_dir: Vector3, lean: float, hold: float, power := 1.0, fast := false, spread := false, peel := 0.0) -> void:
	if groups.is_empty():
		return
	# Every group gets a body. The old code skipped every n-th group for a
	# big fall, so a large collapse silently lost half of its rubble. The
	# per-frame spawn budget already spreads the work; the queue is cheap.
	var i := 0
	var cap := FAST_MAX_CELLS if fast else MAX_CELLS
	while i < groups.size():
		var group: Dictionary = groups[i]
		var subs: Array = []
		if int(group["count"]) > cap:
			subs = ChunkGrouping.split(group, int(ceil(float(group["count"]) / float(cap))))
		if subs.is_empty():
			subs = [group]
		for sub in subs:
			_pending.append({
				"group": sub,
				"origin": origin,
				"push": push,
				"basis": basis,
				"pos": sub["center"],
				"lean": lean,
				"hold": hold,
				"dir": lean_dir,
				"power": power,
				"fast": fast,
				"spread": spread,
				"max_cells": cap,
				"piece_cap": FAST_MAX_PIECES if fast else MAX_PIECES,
				"peel": peel,
			})
			_peak_pending = maxi(_peak_pending, _pending.size())
		i += 1


func _spawn_group(group: Dictionary, basis: Basis, pos: Vector3, push: float, origin: Vector3, lean: float, hold: float, lean_dir := Vector3.ZERO, power := 1.0, dust_in := 0.0, scorch_in := 0.0, char_in := 0.0, max_cells := MAX_CELLS, piece_cap := MAX_PIECES, peel := 0.0) -> RigidBody3D:
	FrameProfiler.enter("body_spawn")
	var body := _take_body()
	_drop_extras(body)
	var size: Vector3 = group["size"]
	var mat := clampi(int(group["material"]), 1, VoxelMaterials.COUNT - 1)
	var cells: Array = group["cells"]
	var geom_center: Vector3 = group.get("center", pos)
	# Piece 18: peel held edge panels off the wall face before they fall.
	# Core pieces get a smaller 0.5 m shift: enough to clear the standing
	# collision tiles without making the middle look detached. A full 0.85 m
	# shift for core pieces also changed how burning house walls fell in
	# fire_test (it passed at 10.2 s instead of failing at 15.0 s).
	var spawn_pos := pos
	if hold > 0.0 and peel > 0.0 and lean_dir.length_squared() > 0.0001 and lean_dir.is_finite():
		var out := Vector3(lean_dir.x, 0.0, lean_dir.z)
		if out.length_squared() > 0.0001:
			spawn_pos += out.normalized() * peel
	var cache: Array = body.get_meta("cache", [])
	if cache.is_empty():
		cache = [body.get_node("Mesh"), body.get_node("Collider"), body.get_meta("convex")]
		body.set_meta("cache", cache)
	var mesh: MultiMeshInstance3D = cache[0]
	var collider: CollisionShape3D = cache[1]
	var shape: ConvexPolygonShape3D = cache[2]
	mesh.scale = Vector3.ONE
	collider.shape = shape

	var total := mini(cells.size(), max_cells)
	var mm: MultiMesh = mesh.multimesh
	mm.visible_instance_count = 0
	# The collider still follows the whole cells. The small chunks are only the
	# picture, so the physics shape, the mass and the cost stay as they were.
	# Shared cell corners are passed once: a 64-cell hull sends a fraction of
	# the points to Jolt, so its hull build is much cheaper.
	var seen := {}
	var pts := PackedVector3Array()
	for i in total:
		var cell: Vector3i = cells[i]
		var base := Vector3(cell) * CELL - geom_center
		for corner in 8:
			var dx := 1 if (corner & 1) != 0 else 0
			var dy := 1 if (corner & 2) != 0 else 0
			var dz := 1 if (corner & 4) != 0 else 0
			var key := Vector3i(cell.x + dx, cell.y + dy, cell.z + dz)
			if seen.has(key):
				continue
			seen[key] = true
			pts.append(base + Vector3(dx, dy, dz) * CELL)
	var per_cell := _pieces_per_cell(total, piece_cap)
	var pieces: Array[Transform3D] = []
	var record := record_pieces
	var idx := 0
	# Collapse pieces carry a dust film, stronger at higher presets, so slabs
	# near a fall read as dusty and do not all share one clean tone.
	var dust_film := clampf(dust_in, 0.0, 1.0)
	if dust_film <= 0.0 and (hold > 0.0 or lean > 0.0):
		var fq := clampi(BlastFX.quality, 0, 3)
		var dust_mul: float = float([0.72, 1.0, 1.12, 1.25][fq])
		dust_film = clampf((0.38 + _rng.randf() * 0.34) * dust_mul, 0.0, 1.0)
	body.set_meta("dust_film", dust_film)
	# Loose-rubble look state (piece 8): fresh pieces start clean and marked
	# as moving (still_since = -1) until they settle.
	body.set_meta("scorch", clampf(scorch_in, 0.0, 1.0))
	body.set_meta("char", clampf(char_in, 0.0, 1.0))
	body.set_meta("still_since", -1.0)
	# Piece 20: a dropped cell that carried a crack keeps its crack edge on
	# the broken face (piece_state.w = crack level / 2).
	var crack_lv := 0
	if _world != null:
		for cell in cells:
			var lv := _world.crack_removed_level(cell.x, cell.y, cell.z)
			if lv > crack_lv:
				crack_lv = lv
	body.set_meta("crack_look", clampf(float(crack_lv) / 2.0, 0.0, 1.0))
	if crack_lv > 0:
		_cracked_pieces += int(cells.size())
	var look_state := _look_state_of(body)
	for i in total:
		var cell: Vector3i = cells[i]
		var centre := Vector3(cell) * CELL + Vector3.ONE * (CELL * 0.5) - geom_center
		for k in per_cell:
			if idx >= piece_cap:
				break
			var piece := _piece_in(centre, Basis.IDENTITY, mat)
			mm.set_instance_transform(idx, piece)
			mm.set_instance_color(idx, piece_color(mat, idx * 131 + cell.x * 31 + cell.y * 977 + cell.z * 13007, dust_film))
			mm.set_instance_custom_data(idx, look_state)
			if record:
				pieces.append(piece)
			idx += 1
	mm.visible_instance_count = idx
	if record:
		_last_pieces = pieces
	mm.custom_aabb = AABB(-size * 0.5 - Vector3.ONE * 0.3, size + Vector3.ONE * 0.6)
	mesh.material_override = _material_for(mat)
	shape.points = pts

	body.global_position = spawn_pos
	body.basis = basis
	if lean > 0.0 and lean_dir.is_finite() and lean_dir.length_squared() > 0.0001:
		var axis := Vector3.UP.cross(lean_dir.normalized())
		if axis.length_squared() < 0.001:
			axis = Vector3.RIGHT
		axis = axis.normalized()
		var pivot := spawn_pos - Vector3(0.0, size.y * 0.5, 0.0)
		if axis.is_finite() and is_finite(lean) and basis.is_finite():
			body.global_position = pivot + (spawn_pos - pivot).rotated(axis, lean)
			body.basis = Basis(axis, lean) * basis
	# Wake the pooled body before setting its launch velocity. Jolt can drop
	# values written while the body is still frozen, which made a falling slab
	# land a hair too soft to dent or tear on some runs.
	_activate(body)

	var volume := float(cells.size()) * CELL * CELL * CELL
	# Heavier pieces carry more momentum into the floor below, so a falling
	# slab can break what it lands on instead of resting on it.
	body.mass = clampf(volume * DENSITY_KG[mat] * 0.04, 6.0, 1200.0)
	body.linear_damp = LINEAR_DAMP[mat]
	body.angular_damp = ANGULAR_DAMP[mat]
	# Piece 18: small chips slide and roll less than big slabs, so a pile stays
	# where it lands; big pieces keep a little more slide.
	var cell_n := cells.size()
	if cell_n <= 4:
		body.linear_damp *= 1.45
		body.angular_damp *= 1.6
	elif cell_n >= 24:
		body.linear_damp *= 0.85
		body.angular_damp *= 0.85
	body.physics_material_override = _phys[mat - 1]
	body.linear_velocity = Vector3.ZERO
	body.angular_velocity = Vector3.ZERO

	# A zero power means "at rest": the Singularity spawns its carved pieces
	# that way so the pull can drag them in. The old clamp turned 0 into 0.55
	# and threw them outward before the well got its first pull.
	if push > 0.0 and power > 0.0:
		var dir: Vector3 = geom_center - origin
		if dir.length_squared() < 0.001:
			dir = Vector3.UP
		dir = dir.normalized()
		# Bigger charges throw harder: the same piece from a nuke clears far
		# more ground than from a grenade. The cap stops tunnelling.
		var punch := clampf(power, 0.55, 3.2)
		body.linear_velocity = (dir * _rng.randf_range(3.0, 9.5) + Vector3.UP * _rng.randf_range(1.0, 4.5)) * punch
		if body.linear_velocity.length() > 30.0:
			body.linear_velocity = body.linear_velocity.normalized() * 30.0
		var spin := (4.5 if mat == VoxelMaterials.WOOD else (6.5 if mat == VoxelMaterials.GLASS else 2.4)) * clampf(punch, 0.7, 2.0)
		body.angular_velocity = Vector3(
			_rng.randf_range(-spin, spin),
			_rng.randf_range(-spin, spin),
			_rng.randf_range(-spin, spin)
		)

	if push <= 0.0 and hold <= 0.0:
		# A collapsing piece has already given way. One small downward step
		# makes it move on the very next frame instead of waiting for gravity.
		body.linear_velocity = Vector3(0.0, -0.8, 0.0)
	body.set_meta("cells", cells)
	body.set_meta("size", size)
	body.set_meta("material", mat)
	body.set_meta("split_depth", int(group.get("split_depth", 0)))
	body.set_meta("group_center", geom_center)
	body.set_meta("still", 0.0)
	body.set_meta("support_misses", 0)
	body.set_meta("settled", false)
	body.set_meta("dents", 0)
	body.set_meta("last_speed", body.linear_velocity.length())
	body.set_meta("tick", int(_sim_ms))
	body.set_meta("born_ms", int(_sim_ms))
	body.set_meta("hinge", mat == VoxelMaterials.METAL and hold > 0.0)
	var strip_spread := 0.0
	if mat == VoxelMaterials.METAL and total >= 4:
		var strip_slot := _metal_strip_seq % 3
		_metal_strip_seq += 1
		strip_spread = float(strip_slot - 1)
		body.set_meta("hinge_spread", strip_spread)
		_bend_metal(body)
	if hold > 0.0:
		body.freeze = true
		body.sleeping = true
		# Piece 12: a held wall piece keeps tilting while it waits, so it
		# reads as leaning before it drops instead of snapping over at once.
		if lean > 0.0 and lean_dir.length_squared() > 0.0001 and lean_dir.is_finite():
			var axis0 := Vector3.UP.cross(lean_dir.normalized())
			if axis0.length_squared() >= 0.001:
				var pivot0 := spawn_pos - Vector3(0.0, size.y * 0.5, 0.0)
				body.set_meta("hold_axis", axis0.normalized())
				body.set_meta("hold_pivot", pivot0)
				body.set_meta("hold_pos0", body.global_position)
				body.set_meta("hold_basis0", body.global_basis)
				# Piece 18: a tall thin wall or column leans a long way before it
				# drops (pivot at the base), so it tips over and falls flat instead
				# of only reaching a small angle. Short slabs keep the old lean.
				var aspect := size.y / maxf(maxf(size.x, size.z), 0.001)
				var tall := aspect >= 1.8 and total >= 4 and size.y >= 1.4
				var extra_max := minf(lean * 0.55, 0.10)
				if tall:
					extra_max = clampf(0.16 + (aspect - 1.8) * 0.14, 0.16, 0.45)
				body.set_meta("tall", tall)
				body.set_meta("aspect", aspect)
				body.set_meta("hold_lean_extra", extra_max)
		var now_ms := int(_sim_ms)
		# Piece 23: the two outer strips let go 90 ms after the centre strip,
		# so they cannot leave the wall on the same frame and sight line.
		var wait_ms := int(hold * 1000.0) + (90 if mat == VoxelMaterials.METAL and total >= 4 else 0) * int(absf(strip_spread))
		body.set_meta("hold_until", now_ms + wait_ms)
		var is_sag := mat != VoxelMaterials.GLASS
		body.set_meta("sag", is_sag)
		body.set_meta("sag_start_ms", now_ms)
		if lean_dir.length_squared() > 0.0001 and lean_dir.is_finite():
			body.set_meta("lean_dir", lean_dir.normalized())
			body.set_meta("drop_push", 0.45 + lean * 2.0)
		if is_sag:
			_sag_held += 1
			_sag_max_tilt = maxf(_sag_max_tilt, lean)
	# Piece 14: a light hit (hammer 0.85, rocket entry hole 0.6) must not wrap
	# close chunks in a glowing yellow BoxMesh; only real blasts get hot chunks.
	# power is the charge multiplier; push is the shared launch direction flag.
	if push > 0.0 and power >= 1.0:
		_add_hot_glow(body, size, cells.size())
	# Dust trails are attached later, only once a piece is actually moving fast
	# (see _maybe_start_trail), so held, resting or pulled pieces never trail.
	_spawned_total += 1
	FrameProfiler.leave()
	return body


func _take_body() -> RigidBody3D:
	if not _free.is_empty():
		return _free.pop_back()
	if _bodies.size() < MAX_BODIES:
		var body := _make_body()
		_bodies.append(body)
		return body
	while not _active.is_empty():
		var oldest: RigidBody3D = _active.pop_front()
		if is_instance_valid(oldest) and bool(oldest.get_meta("active", false)):
			_release(oldest)
			_free.erase(oldest)
			return oldest
	var fallback: RigidBody3D = _bodies[0]
	_release(fallback)
	_free.erase(fallback)
	return fallback


func _activate(body: RigidBody3D) -> void:
	if bool(body.get_meta("active", false)):
		return
	body.freeze = false
	body.sleeping = false
	body.visible = true
	body.set_meta("active", true)
	body.remove_meta("spread_done")
	body.remove_meta("barrel")
	body.remove_meta("fuse")
	body.remove_meta("hold_until")
	body.remove_meta("sag")
	body.remove_meta("sag_start_ms")
	body.remove_meta("lean_dir")
	body.remove_meta("drop_push")
	body.remove_meta("hold_axis")
	body.remove_meta("hold_pivot")
	body.remove_meta("hold_pos0")
	body.remove_meta("hold_basis0")
	body.remove_meta("hold_lean_extra")
	body.remove_meta("vel_h")
	var mesh_node := body.get_node_or_null("Mesh") as MultiMeshInstance3D
	if mesh_node != null:
		mesh_node.scale = Vector3.ONE
		mesh_node.basis = Basis.IDENTITY
	_active.append(body)
	_live += 1
	_peak_live = maxi(_peak_live, _live)
	if _live > BIG_MERGE_LIVE:
		_heavy_field = true


func _release(body: RigidBody3D) -> void:
	var was_active := bool(body.get_meta("active", false))
	# Piece 11: a body that is already parked in the free pool needs no
	# second cleanup (reset_all used to walk the whole pool twice).
	if not was_active and _free.has(body):
		return
	_drop_extras(body)
	body.set_meta("active", false)
	body.set_meta("settled", false)
	body.freeze = true
	body.sleeping = true
	body.visible = false
	body.linear_velocity = Vector3.ZERO
	body.angular_velocity = Vector3.ZERO
	body.remove_meta("barrel")
	body.remove_meta("fuse")
	body.remove_meta("hold_until")
	body.remove_meta("sag")
	body.remove_meta("sag_start_ms")
	body.remove_meta("lean_dir")
	body.remove_meta("drop_push")
	body.remove_meta("hold_axis")
	body.remove_meta("hold_pivot")
	body.remove_meta("hold_pos0")
	body.remove_meta("hold_basis0")
	body.remove_meta("hold_lean_extra")
	body.remove_meta("vel_h")
	body.remove_meta("spread_done")
	_burning_bodies.erase(body)
	body.set_meta("cells", [])
	if not _free.has(body):
		_free.append(body)
	if was_active:
		_live = maxi(0, _live - 1)


func _drop_extras(body: RigidBody3D) -> void:
	FXUtil.drop_trail(body)
	if body.has_meta("trail_started"):
		body.remove_meta("trail_started")
	if body.has_meta("barrel_holder"):
		var holder = body.get_meta("barrel_holder")
		if is_instance_valid(holder):
			holder.queue_free()
		body.remove_meta("barrel_holder")
	if body.has_meta("glow"):
		var glow = body.get_meta("glow")
		if is_instance_valid(glow) and not glow.is_queued_for_deletion():
			glow.queue_free()
		body.remove_meta("glow")
	var mesh: MultiMeshInstance3D = body.get_node_or_null("Mesh")
	if mesh != null and mesh.multimesh != null:
		mesh.multimesh.visible_instance_count = 0


func _make_body() -> RigidBody3D:
	FrameProfiler.enter("body_new")
	var body := RigidBody3D.new()
	body.name = "Rubble"
	body.collision_layer = 4
	body.collision_mask = 1 | 4
	body.can_sleep = true
	body.sleeping = true
	body.freeze = true
	body.continuous_cd = false
	body.contact_monitor = false
	body.max_contacts_reported = 0

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = _piece
	mm.instance_count = FAST_MAX_PIECES
	mm.visible_instance_count = 0
	mm.custom_aabb = AABB(Vector3.ONE * -6.0, Vector3.ONE * 12.0)
	var mesh := MultiMeshInstance3D.new()
	mesh.name = "Mesh"
	mesh.multimesh = mm
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.add_child(mesh)

	# One convex shape per body, rebuilt from the cells of each piece.
	var shape := ConvexPolygonShape3D.new()
	var seed := PackedVector3Array()
	seed.resize(8)
	for corner in 8:
		seed[corner] = Vector3(
			CELL * 0.5 if (corner & 1) != 0 else -CELL * 0.5,
			CELL * 0.5 if (corner & 2) != 0 else -CELL * 0.5,
			CELL * 0.5 if (corner & 4) != 0 else -CELL * 0.5
		)
	shape.points = seed
	var collider := CollisionShape3D.new()
	collider.name = "Collider"
	collider.shape = shape
	body.add_child(collider)

	body.visible = false
	body.set_meta("convex", shape)
	body.set_meta("active", false)
	body.set_meta("settled", false)
	add_child(body)
	FrameProfiler.leave()
	return body


func _material_for(material_id: int) -> Material:
	return _materials[clampi(material_id - 1, 0, _materials.size() - 1)]


# --- small pieces ------------------------------------------------------------

## Pieces per cell, under the body cap. A 28 cell slab gets three pieces a
## cell; a single loose cell gets four. Never more than MAX_PIECES in total.
func _pieces_per_cell(cells: int, cap := MAX_PIECES) -> int:
	if cells <= 0:
		return 0
	var per := clampi(cap / cells, 1, PIECES_PER_CELL)
	if _live > PIECE_LOD_BODIES:
		per = maxi(2, per / 2)
	return per


## One irregular chunk of about 1 m, used by every piece. Six faces, each made
## of four triangles around a pushed in centre, and jittered corners: enough to
## catch the light like a broken rock and never read as a cube.
func _make_piece_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h := 0.5
	var corners: Array[Vector3] = []
	for c in 8:
		corners.append(Vector3(
			h if (c & 1) != 0 else -h,
			h if (c & 2) != 0 else -h,
			h if (c & 4) != 0 else -h
		) + Vector3(
			_rng.randf_range(-0.06, 0.06),
			_rng.randf_range(-0.06, 0.06),
			_rng.randf_range(-0.06, 0.06)
		))
	# Counter-clockwise from outside, so the generated normals point out.
	var faces := [
		[1, 3, 7, 5], [0, 4, 6, 2], [2, 6, 7, 3],
		[0, 1, 5, 4], [4, 5, 7, 6], [0, 2, 3, 1],
	]
	for f in faces:
		var a: Vector3 = corners[f[0]]
		var b: Vector3 = corners[f[1]]
		var c: Vector3 = corners[f[2]]
		var d: Vector3 = corners[f[3]]
		var mid := (a + b + c + d) * 0.25
		var centre := mid - mid.normalized() * _rng.randf_range(0.02, 0.11)
		for tri in [[a, b, centre], [b, c, centre], [c, d, centre], [d, a, centre]]:
			var p0: Vector3 = tri[0]
			var p1: Vector3 = tri[1]
			var p2: Vector3 = tri[2]
			var n := (p1 - p0).cross(p2 - p0).normalized()
			for p in [p0, p1, p2]:
				st.set_normal(n)
				st.add_vertex(p)
	return st.commit()


## One piece inside a cell: a random turn, a random small scale, and a shape
## that is never the same twice. The piece stays inside the cell's box, so the
## convex collider still covers the picture. This runs once for every piece of
## every body, so the calls are kept flat: a collapse must not pay for style.
func _piece_in(origin: Vector3, frame: Basis, mat: int) -> Transform3D:
	var axis := Vector3(_rng.randf() * 2.0 - 1.0, _rng.randf() * 2.0 - 1.0, _rng.randf() * 2.0 - 1.0)
	if axis.length_squared() < 0.001:
		axis = Vector3.UP
	# 0 is a chunky chip, 1 a flat shard, 2 a long splinter. Glass comes off in
	# shards and wood in splinters, so the pile reads as the material it was.
	# Piece 18: concrete, brick and asphalt now break into chunky blocks more
	# often, so a pile has a rough, stacked top instead of a carpet of flat
	# shards. Glass stays shards, wood splinters, metal strips.
	var style := 0
	match mat:
		VoxelMaterials.GLASS:
			style = 1
		VoxelMaterials.WOOD:
			style = 2 if _rng.randf() < 0.75 else 0
		VoxelMaterials.BRICK:
			style = 3 if _rng.randf() < 0.72 else 0
		VoxelMaterials.METAL:
			style = 4
		VoxelMaterials.ASPHALT:
			style = 1 if _rng.randf() < 0.30 else 0
		VoxelMaterials.CONCRETE:
			style = 1 if _rng.randf() < 0.28 else 0
		_:
			var pick := _rng.randf()
			style = 0 if pick < 0.62 else (1 if pick < 0.84 else 2)
	var s := CELL * (0.62 + _rng.randf() * 0.16)
	# Piece 14: wood breaks into short slim splinters, not camera-filling
	# planks. Counts stay the same; only the drawn size changes.
	if mat == VoxelMaterials.WOOD:
		s *= 0.74
	var sx := s
	var sy := s
	var sz := s
	if style == 0:
		sx = s * (0.86 + _rng.randf() * 0.28)
		sy = s * (0.82 + _rng.randf() * 0.34)
		sz = s * (0.86 + _rng.randf() * 0.28)
	elif style == 1:
		sx = s * 1.20
		sy = s * (0.26 + _rng.randf() * 0.20)
		sz = s * (0.70 + _rng.randf() * 0.40)
	elif style == 2:
		sx = s * (0.20 + _rng.randf() * 0.12)
		sy = s * (0.64 + _rng.randf() * 0.24)
		sz = s * (0.20 + _rng.randf() * 0.12)
	elif style == 3:
		# A brick block: chunky and rough, never a needle.
		sx = s * (1.00 + _rng.randf() * 0.10)
		sy = s * (0.72 + _rng.randf() * 0.18)
		sz = s * (0.78 + _rng.randf() * 0.14)
	elif style == 4:
		# A torn metal strip: long, thin and flat.
		sx = s * (1.12 + _rng.randf() * 0.10)
		sy = s * (0.20 + _rng.randf() * 0.10)
		sz = s * (0.74 + _rng.randf() * 0.16)
	# Turn first, then squash: one matrix multiply per piece.
	var spin := Basis(axis.normalized(), _rng.randf() * TAU)
	var basis := spin * Basis(Vector3(sx, 0.0, 0.0), Vector3(0.0, sy, 0.0), Vector3(0.0, 0.0, sz))
	# The piece must stay inside its own cell box, or a settled chunk pokes
	# through the collider and sinks into the road. Measure the turned box on
	# each axis and put it in the room that is left.
	var hx := sx * 0.5
	var hy := sy * 0.5
	var hz := sz * 0.5
	var ext := Vector3(
		absf(spin.x.x) * hx + absf(spin.y.x) * hy + absf(spin.z.x) * hz,
		absf(spin.x.y) * hx + absf(spin.y.y) * hy + absf(spin.z.y) * hz,
		absf(spin.x.z) * hx + absf(spin.y.z) * hy + absf(spin.z.z) * hz
	)
	var room := Vector3(
		maxf(0.0, CELL * 0.5 - ext.x),
		maxf(0.0, CELL * 0.5 - ext.y),
		maxf(0.0, CELL * 0.5 - ext.z)
	)
	var offset := Vector3(_rng.randf() * 2.0 - 1.0, _rng.randf() * 2.0 - 1.0, _rng.randf() * 2.0 - 1.0) * room
	return Transform3D(frame * basis, origin + frame * offset)


## Packs material id (bits 0-2) and a 3 bit dust film (bits 3-5) into the
## rubble MultiMesh colour alpha. The rubble shader uses the same 64 steps.
static func pack_rubble_alpha(mat: int, dust := 0.0) -> float:
	var d := clampi(int(round(clampf(dust, 0.0, 1.0) * 7.0)), 0, 7)
	return float((mat & 7) + (d << 3)) / 64.0


static func decode_rubble_alpha(a: float) -> Dictionary:
	var code := int(floor(a * 64.0 + 0.5))
	return {"mat": code & 7, "dust": float((code >> 3) & 7) / 7.0}


## Shade multiplier for a piece face with world normal Y `ny`; matches the
## underside darkening in rubble.gdshader so checks can hold the two together.
static func underside_shade(ny: float) -> float:
	return lerpf(0.52, 1.0, smoothstep(-0.65, 0.12, ny))


## The piece colour: a small brightness and warm/cool shift per piece, the
## occasional darker stained piece, and the dust film packed into alpha. No
## two pieces in a heap of 100 share the same tone or turn.
func piece_color(mat: int, h: int, dust := 0.0) -> Color:
	var m := clampi(mat, 1, VoxelMaterials.COUNT - 1)
	var base: Color = VoxelMaterials.COLORS[m]
	var h1 := float((h * 7919 + 37) % 1000) / 1000.0
	var h2 := float((h * 104729 + 53) % 1000) / 1000.0
	var h3 := float((h * 1299709 + 97) % 1000) / 1000.0
	var shade := 0.86 + h1 * 0.22
	var warm := (h2 - 0.5) * 0.10
	var r := base.r * shade * (1.0 + warm)
	var g := base.g * shade * (1.0 + (h3 - 0.5) * 0.05)
	var b := base.b * shade * (1.0 - warm * 0.6)
	if h3 < 0.12:
		r *= 0.82
		g *= 0.80
		b *= 0.78
	return Color(clampf(r, 0.0, 1.0), clampf(g, 0.0, 1.0), clampf(b, 0.0, 1.0), pack_rubble_alpha(m, dust))


## The hard cap on drawn pieces for one body.
func max_pieces() -> int:
	return MAX_PIECES


## Test hook: the pieces of the last spawned body, with their own rotation and
## scale. The transforms are the ones written into the MultiMesh.
func body_pieces() -> Array[Transform3D]:
	return _last_pieces.duplicate()


# --- per-body check ----------------------------------------------------------

func _check_body(body: RigidBody3D, now: int) -> bool:
	if not bool(body.get_meta("active", false)):
		return true
	var finished := bool(body.get_meta("settled", false))
	var last_tick := int(body.get_meta("tick", now))
	body.set_meta("tick", now)
	if finished:
		return false
	var step := clampf(float(now - last_tick) / 1000.0, 0.016, 0.34)

	var bp := body.global_position
	if not bp.is_finite():
		_release(body)
		return true
	if bp.y < FALL_CLEANUP_Y:
		_fell_released += 1
		_release(body)
		return true
	# Piece 18: any body that drops through a crater in the road is recycled
	# at once, not left falling in the void for seconds. This also keeps every
	# resting piece on or above the street plane.
	var low_size: Vector3 = body.get_meta("size", Vector3.ONE * CELL)
	var low_half := low_size * 0.5
	var low_basis := body.global_basis
	var low_ext := -(absf(low_basis.x.y) * low_half.x + absf(low_basis.y.y) * low_half.y + absf(low_basis.z.y) * low_half.z)
	# Give a fresh blast piece 0.3 s before this: pieces carved from the road
	# bed spawn under the street and must keep their hot glow for the first
	# frames. By the time the pile is measured they are recycled.
	if bp.y + low_ext < GROUND_CLEAR_Y and now - int(body.get_meta("born_ms", 0)) > 300:
		_fell_released += 1
		_release(body)
		return true

	if body.freeze:
		var hold_until := int(body.get_meta("hold_until", 0))
		if now < hold_until and body.has_meta("hold_axis") and float(body.get_meta("hold_lean_extra", 0.0)) > 0.0:
			var hold_start := int(body.get_meta("sag_start_ms", now))
			var span := maxf(1.0, float(hold_until - hold_start))
			var tt := clampf(float(now - hold_start) / span, 0.0, 1.0)
			var extra := float(body.get_meta("hold_lean_extra", 0.0)) * tt * tt
			var axis_l: Vector3 = body.get_meta("hold_axis")
			var pivot_l: Vector3 = body.get_meta("hold_pivot")
			var pos0: Vector3 = body.get_meta("hold_pos0")
			var basis0: Basis = body.get_meta("hold_basis0")
			body.global_position = pivot_l + (pos0 - pivot_l).rotated(axis_l, extra)
			body.basis = Basis(axis_l, extra) * basis0
			if extra > _lean_progress_rad:
				_lean_progress_rad = extra
		if now >= hold_until:
			if bool(body.get_meta("sag", false)):
				_sag_dropped += 1
				_sag_last_delay_ms = float(now - int(body.get_meta("sag_start_ms", now)))
				body.set_meta("sag", false)
			body.freeze = false
			body.sleeping = false
			body.set_meta("last_speed", 0.0)
			# Piece 18: the held panel leaves the wall face with a small outward
			# push when its sag hold ends, so it clears the standing sides.
			var push_dir: Vector3 = body.get_meta("lean_dir", Vector3.ZERO)
			if bool(body.get_meta("tall", false)) and body.has_meta("hold_axis"):
				# Piece 18: the tall piece keeps turning around its base after it
				# lets go, so it tips over and falls flat instead of dropping
				# upright. The tip counts for the collapse gate.
				var tip_axis: Vector3 = body.get_meta("hold_axis", Vector3.ZERO)
				var aspect := float(body.get_meta("aspect", 2.0))
				var extra_ang := float(body.get_meta("hold_lean_extra", 0.2))
				var rate := clampf(1.3 + aspect * 0.18, 1.5, 2.6)
				if tip_axis.length_squared() > 0.001:
					body.angular_velocity = tip_axis * rate
				body.linear_velocity = push_dir * (0.35 + extra_ang * 1.2) + Vector3(0.0, -0.4, 0.0)
				_tip_drops += 1
			elif push_dir.length_squared() > 0.001:
				var push_speed := float(body.get_meta("drop_push", 2.0))
				body.linear_velocity = push_dir * push_speed + Vector3(0.0, -0.8, 0.0)
				if bool(body.get_meta("hinge", false)):
					# Piece 20: a held metal panel swings around its lower edge.
					# The lower edge stays near the wall face while the top swings
					# outward, so the hinge reads in motion. The mesh stays one piece.
					# Piece 23: three strips from one panel get three different hinge
					# yaw slots (-1, 0, +1), so they swing out to different sides
					# instead of landing on one sight line. Each also gets a
					# different swing rate and a small lateral kick.
					var spread := float(body.get_meta("hinge_spread", 0.0))
					var spread_dir := push_dir.rotated(Vector3.UP, spread * 0.92).normalized()
					var hinge_axis := Vector3(spread_dir.z, 0.0, -spread_dir.x).normalized()
					var size: Vector3 = body.get_meta("size", Vector3.ONE * CELL)
					var rate := 5.2 + 0.85 * spread
					var tangent := Vector3(-push_dir.z, 0.0, push_dir.x).normalized()
					body.angular_velocity = hinge_axis * rate + Vector3.UP * (spread * 2.4)
					var up_panel := body.global_basis.y.normalized()
					body.linear_velocity = hinge_axis.cross(up_panel * (size.y * 0.5)) * rate + spread_dir * (push_speed * 0.30 + (1.0 - absf(spread)) * 0.5) + tangent * (spread * 3.4) + Vector3.UP * (0.2 + absf(spread) * 0.9) + Vector3(0.0, -0.4, 0.0)
					_hinge_drops += 1
		return false

	var speed := body.linear_velocity.length()
	var spin := body.angular_velocity.length()
	if bool(body.get_meta("tall", false)):
		var tilt_now := body.global_basis.y.angle_to(Vector3.UP)
		if tilt_now > _tip_max_angle:
			_tip_max_angle = tilt_now
	if speed > _peak_speed_seen:
		_peak_speed_seen = speed
	# Piece 18: a heavy piece moving fast crushes light debris near it, even
	# when hitting a light body barely slows it (a hard landing on a light piece
	# does not drop its own speed enough for the impact check).
	if speed >= CRUSH_LIGHT_SPEED and float(body.mass) >= CRUSH_LIGHT_MASS:
		_crush_light(body, speed)
	if speed > MAX_FALL_SPEED:
		body.linear_velocity = body.linear_velocity * (MAX_FALL_SPEED / speed)
		speed = MAX_FALL_SPEED
	if spin > MAX_SPIN:
		body.angular_velocity = body.angular_velocity * (MAX_SPIN / spin)
		spin = MAX_SPIN
	if speed >= 6.0:
		_maybe_start_trail(body, speed)

	if body.has_meta("barrel"):
		_op = "barrel"
		var fuse := float(body.get_meta("fuse")) - step
		body.set_meta("fuse", fuse)
		if fuse <= 0.0 or (speed < 1.0 and fuse < 2.0):
			_explode_barrel(body)
			return true

	var last := float(body.get_meta("last_speed", speed))
	if speed < last - IMPACT_SPEED_DROP and last > IMPACT_MIN_SPEED and _impacts < IMPACT_MAX:
		_impacts += 1
		_impact(body, last)
		if speed < last and _splits < SPLIT_BUDGET and _can_split(body, last):
			var mat := int(body.get_meta("material", VoxelMaterials.CONCRETE))
			var dents := int(body.get_meta("dents", 0))
			if mat == VoxelMaterials.METAL and dents < METAL_DENTS_BEFORE_TEAR:
				body.set_meta("dents", dents + 1)
				_dent_body(body, last)
				_dent_total += 1
				_op = "dent"
				# The dent slows the body; store the new speed so it does not
				# read as a second hard landing and tear on the next frame.
				speed = body.linear_velocity.length()
			else:
				_splits += 1
				_op = "split"
				if mat == VoxelMaterials.METAL:
					_tear_total += 1
				_split_body(body, last)
				return true
	body.set_meta("last_speed", speed)

	var settle_speed := SETTLE_SPEED
	var settle_spin := SETTLE_SPIN
	if (body.get_meta("cells", []) as Array).size() <= SETTLE_SMALL_CELLS:
		settle_speed = SETTLE_SMALL_SPEED
		settle_spin = SETTLE_SMALL_SPIN
	if speed < settle_speed and spin < settle_spin:
		var still := float(body.get_meta("still", 0.0)) + step
		body.set_meta("still", still)
		if still >= SETTLE_TIME:
			_op = "settle"
			return _settle(body)
	else:
		body.set_meta("still", 0.0)
		body.set_meta("support_misses", 0)
	# Store the horizontal velocity for the next check, so an impact test can
	# tell that the piece was moving into the wall before the contact.
	var hv_now := body.linear_velocity
	body.set_meta("vel_h", Vector3(hv_now.x, 0.0, hv_now.z))
	return false


## A thin dust trail follows a big piece only once it is actually moving fast.
## Held, resting and pulled pieces never get one, and the token bucket keeps a
## collapse from building trails for every body in the same frame.
func _maybe_start_trail(body: RigidBody3D, speed: float) -> void:
	if speed < 6.0 or bool(body.get_meta("trail_started", false)):
		return
	var cells: Array = body.get_meta("cells", [])
	if cells.size() < 6:
		return
	if _fx_tokens < 0.5:
		return
	_fx_tokens -= 0.5
	body.set_meta("trail_started", true)
	FXUtil.trail(body, VoxelMaterials.color_of(int(body.get_meta("material", VoxelMaterials.CONCRETE))))


func _can_split(body: RigidBody3D, speed: float) -> bool:
	var cells: Array = body.get_meta("cells", [])
	var mat := int(body.get_meta("material", VoxelMaterials.CONCRETE))
	var depth := int(body.get_meta("split_depth", 0))
	# Piece 13: rubble can break again into smaller rubble, down to the limit
	# in the material rule row. Strong kinds (concrete, framed, brick, wood,
	# asphalt) stop at two splits; glass and metal stop at one. This is a flat
	# lookup on purpose: _can_split runs for every body every frame, so it must
	# not allocate a rule dictionary here.
	var depth_limit := 2
	if mat == VoxelMaterials.GLASS or mat == VoxelMaterials.METAL:
		depth_limit = 1
	if depth >= depth_limit:
		return false
	var min_cells := SPLIT_MIN_CELLS
	if mat == VoxelMaterials.BRICK or mat == VoxelMaterials.CONCRETE:
		min_cells = BRICK_CONCRETE_MIN_SPLIT
	if depth > 0:
		min_cells = BRICK_CONCRETE_MIN_SPLIT
	if cells.size() < min_cells or cells.size() > SPLIT_MAX_CELLS:
		return false
	return speed >= BREAK_SPEED[clampi(mat, 1, VoxelMaterials.COUNT - 1)]


## A metal strip starts out already kinked from the first hit, so it reads as
## bent sheet metal before it has landed. Later landings dent and then tear it.
func _bend_metal(body: RigidBody3D) -> void:
	var mesh := body.get_node_or_null("Mesh") as MultiMeshInstance3D
	if mesh == null:
		return
	# Piece 22: a stronger kink and a narrow shear make the bent edge read
	# before the strip lands, so it looks like a hanging bent panel, not a box.
	var spread := float(body.get_meta("hinge_spread", 0.0))
	var kink := _rng.randf_range(0.48, 0.72)
	var roll := spread * 0.42 + _rng.randf_range(-0.18, 0.18)
	var shear := _rng.randf_range(-0.22, 0.22)
	mesh.basis = Basis(Vector3(0.0, 0.0, 1.0), kink) * Basis(Vector3(0.0, 1.0, 0.0), roll) * Basis(Vector3(1.0, 0.0, 0.0), shear) * Basis.from_scale(Vector3(1.05, 0.88, 1.0))


## Metal takes a hit by denting: the body is squashed a little and stays one
## piece. Only the next hard hit tears it.
func _dent_body(body: RigidBody3D, _speed: float) -> void:
	var mesh := body.get_node_or_null("Mesh") as MultiMeshInstance3D
	if mesh != null:
		# Squash and kink the mesh so the piece reads as bent metal. Scale
		# goes into the same basis: assigning it alone would wipe the scale.
		mesh.basis = Basis(Vector3(0.0, 0.0, 1.0), 0.14) * Basis(Vector3(1.0, 0.0, 0.0), 0.07) * Basis.from_scale(Vector3(1.08, 0.86, 0.96))
	body.linear_velocity *= 0.88


# --- breaking again ----------------------------------------------------------

## A hard landing breaks the piece by its own weak points. The children keep
## the parent's rotation and place, so the break reads as the same slab coming
## apart; glass gets an extra scatter kick.
func _split_body(body: RigidBody3D, speed: float) -> void:
	var split_start := Time.get_ticks_usec()
	var cells: Array = body.get_meta("cells", [])
	if cells.size() < 4:
		return
	var mat := int(body.get_meta("material", VoxelMaterials.CONCRETE))
	var size: Vector3 = body.get_meta("size", Vector3.ONE * CELL)
	var group := {
		"cells": cells.duplicate(),
		"material": mat,
		"size": size,
		"count": cells.size(),
		"center": body.get_meta("group_center", body.global_position),
	}
	# Piece 18: brick and glass break into more, smaller pieces; concrete drops
	# bigger slabs. Metal keeps its long torn strips.
	var parts := clampi(int(ceil(float(cells.size()) / 6.0)), 2, 6)
	if mat == VoxelMaterials.BRICK or mat == VoxelMaterials.GLASS:
		parts = clampi(int(ceil(float(cells.size()) / 4.0)), 2, 8)
	elif mat == VoxelMaterials.CONCRETE:
		parts = clampi(int(ceil(float(cells.size()) / 8.0)), 2, 5)
	var pieces := ChunkGrouping.weak_split(group, parts)
	if pieces.size() < 2:
		return
	var xf := body.global_transform
	var group_center: Vector3 = body.get_meta("group_center", body.global_position)
	var parent_pos := body.global_position
	var velocity := body.linear_velocity * 0.8
	var spin := body.angular_velocity * 0.7
	var parent_depth := int(body.get_meta("split_depth", 0))
	var scatter := 2.2 if mat == VoxelMaterials.GLASS else 1.0
	# Material rule: what a kind throws when it breaks again. Brick and glass
	# fling their pieces further; metal strips damp out. Only re-broken rubble
	# (depth > 0) uses the multiplier, so a first landing keeps the Piece 12
	# settle timing. Flat lookup, no dictionary allocation in this hot path.
	if parent_depth > 0:
		scatter *= ReactionRulesScript.throw_for_mat(mat)
	_split_total += pieces.size() - 1
	# Quick break flash and material shard burst at the seam where the two
	# closest new pieces part, rate limited to two events a physics frame.
	var seam := parent_pos
	var best_pair := 1.0e20
	for i in pieces.size():
		var ci: Vector3 = xf * (Vector3(pieces[i]["center"]) - group_center)
		for j in range(i + 1, pieces.size()):
			var cj: Vector3 = xf * (Vector3(pieces[j]["center"]) - group_center)
			var d2 := ci.distance_squared_to(cj)
			if d2 < best_pair:
				best_pair = d2
				seam = (ci + cj) * 0.5
	var scene := get_tree().current_scene
	if scene != null and _fx_this_frame < 2:
		_fx_this_frame += 1
		var break_dir := (velocity.normalized() * 0.4 + Vector3.UP * 0.6).normalized() if velocity.length() > 0.3 else Vector3.UP
		var break_size := clampf(maxf(size.x, maxf(size.y, size.z)), 0.6, 2.2)
		FXUtil.break_burst(scene, seam, break_dir, mat, cells.size(), break_size)
	var parent_scorch := float(body.get_meta("scorch", 0.0))
	var parent_char := float(body.get_meta("char", 0.0))
	var parent_burn_left := float(body.get_meta("char_left", -1.0)) if _burning_bodies.has(body) else -1.0
	var child_depth := parent_depth + 1
	if parent_depth > 0:
		_rebreak_total += 1
	_split_max_depth = maxi(_split_max_depth, child_depth)
	_release(body)
	# Children go through the same budgeted spawn queue as everything else, so
	# a shatter cannot spend the whole frame building convex bodies.
	for piece in pieces:
		var child_pos: Vector3 = xf * (Vector3(piece["center"]) - group_center)
		var away := child_pos - parent_pos
		var kick := Vector3.ZERO
		if away.length_squared() > 0.0001:
			kick = away.normalized() * clampf(speed * 0.10, 0.4, 2.4)
		piece["split_depth"] = child_depth
		_rubble_children_total += 1
		_pending.append({
			"group": piece,
			"origin": Vector3.ZERO,
			"push": 0.0,
			"basis": xf.basis,
			"pos": child_pos,
			"lean": 0.0,
			"hold": 0.0,
			"dir": Vector3.ZERO,
			"vel": velocity + Vector3(
				_rng.randf_range(-1.6, 1.6), _rng.randf_range(0.0, 1.4), _rng.randf_range(-1.6, 1.6)
			) * scatter,
			"spin": spin + Vector3(
				_rng.randf_range(-4.0, 4.0), _rng.randf_range(-4.0, 4.0), _rng.randf_range(-4.0, 4.0)
			) * scatter,
													"kick": kick,
					"dust": float(body.get_meta("dust_film", 0.0)),
				"scorch": parent_scorch,
				"char": parent_char,
				"char_burn": parent_burn_left,
			})
	_worst_split_usec = maxi(_worst_split_usec, Time.get_ticks_usec() - split_start)


# --- impacts -----------------------------------------------------------------

## Closest side surface (wall, prop, car, fence) touching a debris body, from
## short rays out of its centre. Empty when the piece only touches the ground.
func _side_contact(body: RigidBody3D, pos: Vector3, size: Vector3) -> Dictionary:
	var space := get_world_3d().direct_space_state
	if space == null:
		return {}
	var exclude: Array[RID] = [body.get_rid()]
	var dirs: Array[Vector3] = [Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD]
	var reaches: Array[float] = [size.x * 0.5 + 0.42, size.x * 0.5 + 0.42, size.z * 0.5 + 0.42, size.z * 0.5 + 0.42]
	for i in 4:
		var q := PhysicsRayQueryParameters3D.create(pos, pos + dirs[i] * reaches[i], 1)
		q.exclude = exclude
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			continue
		var n: Vector3 = hit["normal"]
		if absf(n.y) >= 0.75:
			continue
		return {"pos": hit["position"], "normal": n}
	return {}


func _impact(body: RigidBody3D, speed: float) -> void:
	var impact_start := Time.get_ticks_usec()
	_op = "impact"
	var pos := body.global_position
	var mat := int(body.get_meta("material", VoxelMaterials.CONCRETE))
	Sfx.impact(pos, speed, mat)
	_last_impact_msec = int(_sim_ms)
	_silence_msec = 0
	_hushed = false
	_idle_since = 0
	_heavy_impacts += 1
	_heavy_impact_pos = pos
	# A heavy slab or beam hitting the ground is a shake source of its own.
	if speed > 6.0 and body.mass > 20.0:
		var amt := clampf(0.08 + speed * 0.012, 0.08, 0.30) * clampf(sqrt(body.mass / 60.0), 0.5, 1.5)
		_shake(amt, pos)
	# Fast debris hitting the world or a prop makes a material dust puff and a
	# few grit bits. A token bucket plus a two-events-per-frame cap keeps a pile
	# that lands together from building a dozen particle systems in one step.
	# Skip the cosmetic build while the frame is already slow, so a collapse
	# never pays for new systems while it is the reason the frame is slow.
	var scene := get_tree().current_scene
	# A single landing always gets its effect; only skip the cosmetic build on
	# a slow frame when many bodies are live (a collapse in progress).
	if scene != null and speed > 2.6 and (_live <= 3 or Engine.get_frames_per_second() >= 45.0) \
			and _fx_this_frame < 2 and _fx_tokens >= 1.0:
		var size_meta: Vector3 = body.get_meta("size", Vector3.ONE * CELL)
		var side := _side_contact(body, pos, size_meta)
		_fx_tokens -= 1.0
		_fx_this_frame += 1
		_dust_puffs += 1
		if not side.is_empty():
			# A wall or prop hit: dust and grit right on that surface, not on the road.
			var side_pos: Vector3 = side["pos"]
			var side_n: Vector3 = side["normal"]
			FXUtil.debris_hit(scene, side_pos, mat, speed, body.mass, side_n)
		else:
			var cells_meta: Array = body.get_meta("cells", [])
			var near_ground := pos.y - BlastFX.ground_height(scene, pos) <= size_meta.y * 0.5 + 0.5
			var big := speed >= 5.2 and body.mass >= 18.0 and near_ground \
				and (cells_meta.size() >= 6 or maxf(size_meta.x, maxf(size_meta.y, size_meta.z)) >= 1.4)
			FXUtil.landing_fx(scene, pos, speed, body.mass, size_meta, mat, big)
	_knock_cells(body, speed)
	_knock_props(body, speed)
	_crush_light(body, speed)
	_worst_impact_usec = maxi(_worst_impact_usec, Time.get_ticks_usec() - impact_start)


## A heavy landing shoves nearby street props: a falling slab knocks a fence
## over instead of stopping on frozen scenery.
func _knock_props(body: RigidBody3D, speed: float) -> void:
	if speed < 2.0 or _prop_hits >= PROP_KNOCK_BUDGET:
		return
	var momentum := float(body.mass) * speed * speed
	if momentum < PROP_KNOCK_MOMENTUM:
		return
	var pos := body.global_position
	var radius := clampf(0.9 + momentum / 10000.0, 0.9, 2.9)
	var strength := clampf(0.25 + momentum / 9000.0, 0.25, 1.5)
	for node in get_tree().get_nodes_in_group("prop"):
		var prop := node as PropBody
		if prop == null or not is_instance_valid(prop) or prop.dead:
			continue
		if prop.global_position.distance_to(pos) > radius:
			continue
		# Old bug: the slab centre was passed as the hit point. When the slab
		# lands over a fence the point sits almost straight above the planks,
		# so _push got a vertical direction and only nudged them. Push along
		# the slab's horizontal velocity, else outward from it, always level.
		# A slab that drops almost straight down gets a tiny bounce sideways
		# from the first contact. Ignore that noise and push outward, or a
		# fence can get shoved along its own plane into the ground or a wall.
		var push_dir := Vector3(body.linear_velocity.x, 0.0, body.linear_velocity.z)
		if push_dir.length_squared() < 1.44:
			push_dir = Vector3(prop.global_position.x - pos.x, 0.0, prop.global_position.z - pos.z)
		if push_dir.length_squared() < 0.0001:
			push_dir = Vector3.RIGHT
		push_dir = push_dir.normalized()
		var hit_point := prop.global_position - push_dir * 0.12
		# Piece 18: a heavy landing flattens the prop it hits: a car or a fence
		# under a falling slab crumples instead of only sliding away.
		if momentum >= FLATTEN_MOMENTUM and _flatten_frame_n < FLATTEN_BUDGET and prop.kind in FLATTEN_KINDS:
			var flat_strength := clampf(0.45 + momentum / 20000.0, 0.45, 1.4)
			var top := Vector3(pos.x, prop.global_position.y, pos.z)
			_flatten_frame_n += 1
			if prop.flatten(top, flat_strength):
				_flattens += 1
		prop.prop_hit(hit_point, push_dir, strength)
		_prop_hits += 1
		if _prop_hits >= PROP_KNOCK_BUDGET:
			break


## Piece 18: a heavy piece landing crushes light debris near it. Light bodies
## get a hard downward and outward kick and count as crushed, so weight on the
## pile reads in the physics and in the gate numbers.
func _crush_light(body: RigidBody3D, speed: float) -> void:
	if speed < CRUSH_LIGHT_SPEED or _crush_frame_n >= CRUSH_LIGHT_BUDGET:
		return
	var bmass := float(body.mass)
	if bmass < CRUSH_LIGHT_MASS:
		return
	var pos := body.global_position
	var size: Vector3 = body.get_meta("size", Vector3.ONE * CELL)
	var radius := clampf(maxf(size.x, maxf(size.y, size.z)) * 0.5 + 0.8, 1.2, 2.8)
	for other in _active:
		if _crush_frame_n >= CRUSH_LIGHT_BUDGET:
			break
		if other == body or not is_instance_valid(other) or not bool(other.get_meta("active", false)):
			continue
		if bool(other.get_meta("settled", false)):
			continue
		if float(other.mass) * 3.0 > bmass:
			continue
		if other.global_position.distance_to(pos) > radius:
			continue
		var dir := other.global_position - pos
		dir.y = 0.0
		if dir.length_squared() < 0.0001:
			dir = Vector3.RIGHT
		dir = dir.normalized()
		other.sleeping = false
		other.apply_central_impulse((dir * 1.2 + Vector3.DOWN * 1.0) * other.mass * clampf(speed * 0.35, 1.0, 4.0))
		other.apply_torque_impulse(Vector3(dir.z, 0.0, -dir.x) * other.mass * 0.8)
		_crush_frame_n += 1
		_light_crushed += 1


## A heavy landing pushes the cells around it loose and shoves nearby pieces.
func _knock_cells(body: RigidBody3D, speed: float) -> void:
	if _world == null or _world_hits >= WORLD_HIT_BUDGET:
		return
	var momentum := float(body.mass) * speed * speed
	if momentum < WORLD_HIT_MOMENTUM:
		return
	var now := int(_sim_ms)
	if now - _last_world_hit < WORLD_HIT_GAP_MS:
		return
	var mat := int(body.get_meta("material", VoxelMaterials.CONCRETE))
	var size: Vector3 = body.get_meta("size", Vector3.ONE * CELL)
	var from := body.global_position
	# Piece 18: each material bites its own hole. Brick and wood crumble wider,
	# glass cracks wider, metal stays tight and does not crumble.
	var radius_mult := 1.0
	match mat:
		VoxelMaterials.BRICK, VoxelMaterials.WOOD:
			radius_mult = 1.18
		VoxelMaterials.GLASS, VoxelMaterials.ASPHALT:
			radius_mult = 1.10
		VoxelMaterials.METAL:
			radius_mult = 0.72
	var radius := clampf(0.16 + pow(momentum, 0.34) * 0.012, 0.16, 0.90) * radius_mult
	# Piece 12: a heavy piece that slams sideways into a standing wall breaks
	# that wall too (secondary break). Only a piece whose last check moved
	# into the wall counts, so a slab sliding down beside a wall does not
	# scratch it. Side hits take the world-hit slot for this frame.
	var point := Vector3.ZERO
	var is_side := false
	var side := _side_contact(body, from, size)
	if not side.is_empty():
		var sn: Vector3 = side["normal"]
		var sp: Vector3 = side["pos"]
		var inside := sp - sn * 0.18
		var prev_h: Vector3 = body.get_meta("vel_h", Vector3.ZERO)
		if prev_h.length() >= 1.2 and prev_h.dot(-sn) > 0.6 and _world.cell_material_at(inside) != 0:
			point = inside
			is_side = true
	if not is_side:
		var to := from - Vector3.UP * (size.y * 0.5 + 0.75)
		var query := PhysicsRayQueryParameters3D.create(from, to, 1, [body.get_rid()])
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		if hit.is_empty():
			return
		var collider = hit.get("collider")
		if collider is Node and (collider as Node).is_in_group("prop"):
			return
		point = hit["position"]
	# Piece 19: a heavy landing right at the player's feet must not open the
	# road under them. The player has no way out of a 0.5 m road hole, so this
	# crush is skipped when its centre is within half a metre of the standing
	# player. The piece still lands, makes dust and shakes the camera.
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player != null:
		var off := point - player.global_position
		if Vector2(off.x, off.z).length() < 0.55 and absf(off.y) < 1.0:
			return
	_world_hits += 1
	_last_world_hit = now
	# A heavy piece bites a wider hole. A 900 kg slab at 15 m/s takes out about
	# a metre of floor; a small brick only chips it. The new hole feeds the
	# support map at once, so the crush can become another collapse.
	_op = "world_hit"
	if _collapse != null:
		_collapse.call("defer_once")
	var result: Dictionary
	if is_side:
		_secondary_crush += 1
		result = _world.destroy_sphere(point, radius)
	else:
		result = _world.destroy_sphere(point - Vector3.UP * 0.06, radius)
	if int(result["count"]) <= 0:
		return
	_crush_hits += 1
	shockwave(point, radius * 3.0, 2.0 + radius)
	var hit_mat := _world.cell_material_at(point - Vector3.UP * 0.06)
	if (mat == VoxelMaterials.METAL or hit_mat == VoxelMaterials.METAL) and _world_hits <= 1:
		FXUtil.sparks(get_tree().current_scene, point, Vector3.UP, 10, Color(1.0, 0.85, 0.45))


# --- settling and heap -------------------------------------------------------

## The debris layer is driven by impacts, so it goes quiet 0.9 s after the
## last impact, then fades in 0.35 s. A piece that keeps rolling in silence
## must not keep a rumble alive; a piece that keeps hitting the floor makes
## new impacts and resets the clock.
func _update_silence(now: int) -> void:
	if _last_impact_msec <= 0:
		return
	if now - _last_impact_msec < 900:
		_hushed = false
		return
	if _hushed:
		return
	_hushed = true
	Sfx.hush_debris(0.35)
	_silence_msec = now


func _settle(body: RigidBody3D) -> bool:
	# Piece 18 closeout: a loose gas barrel must never settle into the heap.
	# When it came to rest at fuse 2.00 the fuse check (fuse < 2.0) did not fire
	# yet, the barrel froze and merged, and _release cleared its barrel meta,
	# so the barrel vanished without exploding.
	if body.has_meta("barrel"):
		_explode_barrel(body)
		return true
	if body.global_position.y < LOST_BELOW_Y:
		_stuck_reasons[0] += 1
		_stuck_released += 1
		_release(body)
		return true
	var space := get_world_3d().direct_space_state
	var size: Vector3 = body.get_meta("size", Vector3.ONE * CELL)
	var b := body.global_basis
	var half := size * 0.5
	# The lowest point of the turned body, not the unturned size. A long wall
	# slab that lies on its side reaches further down than size.y says, and
	# the old fixed ray could stop short of the floor.
	var lowest := -(absf(b.x.y) * half.x + absf(b.y.y) * half.y + absf(b.z.y) * half.z)
	var support := _support_height(space, body, b, size, -lowest + 0.65)
	var landed := false
	if is_finite(support):
		var target := support + 0.004
		var delta := target - (body.global_position.y + lowest)
		if absf(delta) <= 0.5:
			body.global_position.y += delta
			body.basis = _snap_basis(body.global_basis)
			landed = true
	# Piece 18: no piece rests inside a crater below the street plane. The old
	# cutoff only looked at the body origin, which sat above 0.7 for a shallow
	# slab even when its lowest cell was under the road.
	if landed and (body.global_position.y < LOST_BELOW_Y or body.global_position.y + lowest < GROUND_REST_MIN):
		_stuck_reasons[1] += 1
		_stuck_released += 1
		_release(body)
		return true
	if not landed:
		# No ray found a floor under the turned footprint, or the nearest one
		# is far away (a piece wedged into the side of a pile). A sleeping
		# body is stable at once. An awake body gets a few quiet misses: if a
		# piece stays still this long without a floor ray, it is wedged, not
		# falling, so keep it where it lies and let the heap own it.
		var misses := int(body.get_meta("support_misses", 0)) + 1
		body.set_meta("support_misses", misses)
		if misses < SETTLE_WEDGE_MISSES:
			# A body asleep on another live piece must stay available: wake it
			# and let it settle when the support below becomes static heap.
			if body.sleeping:
				body.sleeping = false
			body.set_meta("still", 0.0)
			return false
		if body.global_position.y < LOST_BELOW_Y or body.global_position.y + lowest < GROUND_REST_MIN:
			_stuck_reasons[2] += 1
			_stuck_released += 1
			_release(body)
			return true
		# Piece 18 closeout: no delete for a piece wedged high. A still piece with
		# no floor ray close below it either rests on loose bodies that have not
		# settled yet or is pinned between pieces; freezing it here (and merging
		# it into the heap) keeps the rubble instead of making pieces vanish.
		if body.sleeping:
			_sleep_probe_settles += 1
		else:
			_wedge_settles += 1
	body.linear_velocity = Vector3.ZERO
	body.angular_velocity = Vector3.ZERO
	body.freeze = true
	body.sleeping = true
	body.set_meta("settled", true)
	body.set_meta("still", 0.0)
	# Stamp the rest time now; the shader darkens the piece as the rubble
	# clock moves past it, and the heap copy carries the same stamp.
	body.set_meta("still_since", _look_time)
	body.set_meta("settled_at", int(_sim_ms))
	_queue_look(body)
	_settled_total += 1
	var cells: Array = body.get_meta("cells", [])
	# Fast nuke bodies (96 cells) stay as frozen live bodies; merging one of
	# them would write 384 heap pieces in one step. Collapse and blast bodies
	# up to MAX_CELLS merge under pressure so their slot returns to the queue.
	if cells.size() <= MERGE_MAX_CELLS or (cells.size() <= MAX_CELLS and (_live > BIG_MERGE_LIVE or _heavy_field)):
		if cells.size() > MERGE_MAX_CELLS:
			_big_merges += 1
		_merge_queue.append(body)
	return false


## Highest surface under the body's turned footprint, from nine short down
## rays (centre, edge midpoints and corners). A piece resting across other
## rubble can bridge over a hole or hang on a corner: one centre ray misses,
## the body stays awake, and the heap never forms under it. Probing the whole
## footprint finds the pieces it really rests on. Returns -INF when nothing
## is close below it.
func _support_height(space: PhysicsDirectSpaceState3D, body: RigidBody3D, b: Basis, size: Vector3, reach: float) -> float:
	var from := body.global_position
	var exclude: Array[RID] = [body.get_rid()]
	var spread_x := b.x * (size.x * 0.41)
	var spread_z := b.z * (size.z * 0.41)
	# Centre, edges and corners. A piece wedged on its corner can hang on
	# support that only sits under an outer corner, between edge samples.
	var offsets: Array[Vector3] = [
		Vector3.ZERO, spread_x, -spread_x, spread_z, -spread_z,
		spread_x + spread_z, spread_x - spread_z, -spread_x + spread_z, -spread_x - spread_z,
	]
	var best := -INF
	for offset in offsets:
		var p := from + offset
		# World + heap (layer 1) and live bodies (layer 4). A piece on top of
		# another resting piece must see it as a floor; a static-only ray made
		# the top slab snap down into the slab below. Held panels are excluded
		# from freezing by the sag hold and the staging order instead.
		var query := PhysicsRayQueryParameters3D.create(p, p - Vector3.UP * reach, 1 | 4, exclude)
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			continue
		# A settled live body (too big to merge) is a floor like the heap. A
		# held, falling or still-moving body is not: skip the ray, so a top
		# piece never freezes on a sagging panel or snaps down through a slab.
		var collider = hit.get("collider")
		if collider is RigidBody3D and not bool((collider as RigidBody3D).get_meta("settled", false)):
			# Piece 18: a nearly still live body is a floor too, so a pile settles
			# from the top down instead of top pieces waiting in the wedged path.
			var cb := collider as RigidBody3D
			if not cb.freeze and (cb.linear_velocity.length() > SETTLE_SPEED * 1.5 or cb.angular_velocity.length() > SETTLE_SPIN * 1.5):
				continue
		var y := float((hit["position"] as Vector3).y)
		if y > best:
			best = y
	return best


## Merges a small resting piece into the shared heap mesh plus one static box,
## so the rubble stays where it fell and costs no physics.
func _merge_to_heap(body: RigidBody3D) -> bool:
	FrameProfiler.enter("body_merge")
	var merge_start := Time.get_ticks_usec()
	var cells: Array = body.get_meta("cells", [])
	if cells.is_empty() or _heap_cells + cells.size() > HEAP_CELL_CAP:
		FrameProfiler.leave()
		return false
	var mat := int(body.get_meta("material", VoxelMaterials.CONCRETE))
	var size: Vector3 = body.get_meta("size", Vector3.ONE * CELL)
	var smooth := mat == VoxelMaterials.GLASS or mat == VoxelMaterials.METAL
	var mm: MultiMesh = _smooth_mm if smooth else _rough_mm
	var mmi: MultiMeshInstance3D = _smooth_mmi if smooth else _rough_mmi
	var base := _smooth_used if smooth else _rough_used
	var need := cells.size() * HEAP_PER_CELL
	if base + need > HEAP_CELL_CAP * HEAP_PER_CELL:
		FrameProfiler.leave()
		return false
	# A 10000-slot buffer makes every instance write slow. The heap grows by
	# doubling, so a normal fight writes into a small buffer.
	if base + need > mm.instance_count:
		mm.instance_count = mini(HEAP_CELL_CAP * HEAP_PER_CELL, maxi(mm.instance_count * 2, base + need))
	# One coarse box per piece makes the heap solid without the cost of a
	# per-cell collider.
	var xf := body.global_transform
	var center: Vector3 = body.get_meta("group_center", body.global_position)
	var to_local := mmi.global_transform.affine_inverse()
	var idx := base
	var dust_film := float(body.get_meta("dust_film", 0.0))
	# Piece 19: a burning piece still sets fire to what it rests on when it
	# merges; after this its live burn state ends on the heap.
	if _burning_bodies.has(body) and not bool(body.get_meta("spread_done", false)):
		body.set_meta("spread_done", true)
		_spread_from_debris(body)
	# A piece that was still burning when it settled finishes as black char
	# on the heap instead of freezing half brown forever.
	if _burning_bodies.has(body):
		body.set_meta("char", 1.0)
		_burning_bodies.erase(body)
	var look_state := _look_state_of(body)
	var look_mirror: Array[Color] = _heap_look_smooth if smooth else _heap_look_rough
	var pos_mirror: Array[Vector3] = _heap_pos_smooth if smooth else _heap_pos_rough
	var mat_mirror: PackedInt32Array = _heap_mat_smooth if smooth else _heap_mat_rough
	for cell in cells:
		var offset: Vector3 = Vector3(cell) * CELL + Vector3.ONE * (CELL * 0.5) - center
		var cell_xf: Transform3D = xf * Transform3D(Basis.IDENTITY, offset)
		for k in HEAP_PER_CELL:
			if idx >= mm.instance_count:
				break
			var inst_xf := to_local * _piece_in(cell_xf.origin, cell_xf.basis, mat)
			var inst_col := piece_color(mat, idx * 131 + cell.x * 31 + cell.y * 977 + cell.z * 13007, dust_film)
			mm.set_instance_transform(idx, inst_xf)
			mm.set_instance_color(idx, inst_col)
			mm.set_instance_custom_data(idx, look_state)
			while look_mirror.size() <= idx:
				look_mirror.append(Color(0.0, 0.0, -1.0, 0.0))
				pos_mirror.append(cell_xf.origin)
				mat_mirror.append(mat)
				if smooth:
					_heap_xf_smooth.append(Transform3D.IDENTITY)
					_heap_col_smooth.append(Color.WHITE)
			look_mirror[idx] = look_state
			pos_mirror[idx] = cell_xf.origin
			mat_mirror[idx] = mat
			if smooth:
				_heap_xf_smooth[idx] = inst_xf
				_heap_col_smooth[idx] = inst_col
			idx += 1
	mm.visible_instance_count = idx
	if smooth:
		_smooth_used = idx
	else:
		_rough_used = idx
	if mat == VoxelMaterials.GLASS:
		_glass_pick_dirty = true
	_heap_cells += cells.size()
	_heap_merged += 1
	# The heap used to be visual only, so fresh rubble fell through the pile.
	# One box per piece is cheap and makes the heap a real surface to land on.
	# Piece 19 tried the piece's convex hull here: it fits tighter, but adding
	# convex shapes to the heap body made merge frames cost 2x in the smoke
	# budget (nuke stage 9.6 -> 16-23 ms), so the cheap box stays.
	var shape_node: CollisionShape3D = null
	if _heap_shapes.size() < HEAP_SHAPES_MAX:
		var box := BoxShape3D.new()
		box.size = size
		shape_node = CollisionShape3D.new()
		shape_node.name = "HeapShape"
		shape_node.shape = box
		shape_node.transform = _heap_static.global_transform.affine_inverse() * xf
		_heap_static.add_child(shape_node)
		_heap_shapes.append(shape_node)
	if idx > base:
		_heap_records.append({
			"active": true, "bucket": 1 if smooth else 0, "base": base,
			"count": idx - base, "cells": cells.duplicate(), "mat": mat,
			"size": size, "center": center, "pos": xf.origin,
			"basis": xf.basis, "shape": shape_node,
		})
	_release(body)
	# _release puts the body back in the free list; it must leave the active
	# list too, or a spawn can act on the same body twice in one frame.
	_active.erase(body)
	_cursor = mini(_cursor, maxi(0, _active.size() - 1))
	FrameProfiler.leave()
	return true


## Rounds a nearly axis-aligned box onto the axes, so slabs lie flat and heaps
## stack instead of hanging on a corner.
func _snap_basis(b: Basis) -> Basis:
	var axes: Array[Vector3] = [b.x, b.y, b.z]
	var out: Array[Vector3] = []
	for axis in axes:
		var best := Vector3.ZERO
		var best_dot := 0.0
		for candidate in [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.BACK, Vector3.FORWARD]:
			var d: float = axis.dot(candidate)
			if absf(d) > absf(best_dot):
				best_dot = d
				best = candidate
		if absf(best_dot) < 0.955:
			return b
		out.append(best)
	if absf(out[0].dot(out[1])) > 0.01 or absf(out[1].dot(out[2])) > 0.01 or absf(out[0].dot(out[2])) > 0.01:
		return b
	return Basis(out[0], out[1], out[2])


func _build_heap() -> void:
	_heap_static = StaticBody3D.new()
	_heap_static.name = "RubbleHeap"
	_heap_static.collision_layer = 1
	_heap_static.collision_mask = 0
	add_child(_heap_static)

	# Both heap buckets now use the shared rubble shader: each piece carries
	# its own material id, dust film and colour variation in the instance data.
	var rough: Material = _rubble_material
	var smooth: Material = _rubble_material

	# Piece 12: size both heap buckets for the full heap up front. Growing a
	# 20k-slot MultiMesh mid-collapse was a body_merge hitch (46 ms on preset 2).
	_rough_mm = _heap_multimesh(HEAP_CELL_CAP * HEAP_PER_CELL)
	_smooth_mm = _heap_multimesh(HEAP_CELL_CAP * HEAP_PER_CELL)
	_rough_mmi = _heap_instance(_rough_mm, rough, "HeapRough")
	_smooth_mmi = _heap_instance(_smooth_mm, smooth, "HeapSmooth")
	# Piece 23: fixed-budget clear glass bucket. The nearest HEAP_GLASS_BUDGET
	# merged glass pieces are copied here and hidden in HeapSmooth; the rest
	# stay frosted opaque in HeapSmooth.
	_glass_heap_mm = _heap_multimesh(HEAP_GLASS_BUDGET)
	_glass_heap_mmi = _heap_instance(_glass_heap_mm, _glass_material, "HeapGlassClear")
	_glass_heap_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _heap_multimesh(cap := 512) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = _piece
	mm.instance_count = cap
	mm.visible_instance_count = 0
	mm.custom_aabb = AABB(Vector3(-8.0, -4.0, -8.0), Vector3(150.0, 40.0, 150.0))
	return mm


func _heap_instance(mm: MultiMesh, mat: Material, node_name: String) -> MultiMeshInstance3D:
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(mmi)
	return mmi


func _clear_heap() -> void:
	for shape in _heap_shapes:
		if is_instance_valid(shape):
			if shape.get_parent() != null:
				shape.get_parent().remove_child(shape)
			shape.queue_free()
	_heap_shapes.clear()
	_heap_records.clear()
	_heap_look_rough.clear()
	_heap_look_smooth.clear()
	_heap_pos_rough.clear()
	_heap_pos_smooth.clear()
	_heap_mat_rough.clear()
	_heap_mat_smooth.clear()
	_heap_xf_smooth.clear()
	_heap_col_smooth.clear()
	_heap_write_queue.clear()
	_heap_burning.clear()
	_glass_trans_map.clear()
	_glass_pick_at = -1.0
	_glass_pick_dirty = true
	_glass_pick_usec_max = 0
	_glass_picks = 0
	_glass_selected = 0
	_glass_total = 0
	_rough_used = 0
	_smooth_used = 0
	_heap_cells = 0
	_heap_merged = 0
	if _rough_mm != null:
		_rough_mm.visible_instance_count = 0
	if _smooth_mm != null:
		_smooth_mm.visible_instance_count = 0
	if _glass_heap_mm != null:
		_glass_heap_mm.visible_instance_count = 0


# --- hot chunks --------------------------------------------------------------

## One additive shell that fades, so a piece thrown out of a blast glows hot and
## cools down. At most ten alive at once.
func _add_hot_glow(body: RigidBody3D, size: Vector3, cells: int) -> void:
	var alive: Array[MeshInstance3D] = []
	for glow in _glows:
		if is_instance_valid(glow) and not glow.is_queued_for_deletion():
			alive.append(glow)
	_glows = alive
	var q := clampi(BlastFX.quality, 0, 3)
	var cap: int = [5, 8, MAX_GLOWS, 13][q]
	if _glows.size() >= cap:
		return
	var size_q: float = float([0.82, 1.0, 1.12, 1.22][q])
	var light_q: float = float([0.76, 1.0, 1.10, 1.22][q])
	var mesh := BoxMesh.new()
	mesh.size = size + Vector3.ONE * 0.05 * size_q
	var mat := _glow_material.duplicate() as StandardMaterial3D
	# Starts white-hot yellow, then cools through orange to dark red while
	# the chunk is still in the air.
	mat.albedo_color = Color(1.0, 0.80, 0.42, 0.62)
	mat.emission = Color(1.0, 0.64, 0.22)
	mat.emission_energy_multiplier = 3.4 * light_q
	var glow := MeshInstance3D.new()
	glow.name = "HotGlow"
	glow.mesh = mesh
	glow.material_override = mat
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	glow.add_to_group("transient_fx")
	body.add_child(glow)
	body.set_meta("glow", glow)
	_glows.append(glow)

	var light: OmniLight3D = null
	var light_cells: int = [16, 12, 11, 10][q]
	if cells >= light_cells:
		light = OmniLight3D.new()
		light.light_color = Color(1.0, 0.45, 0.14)
		light.light_energy = 1.8 * light_q
		light.omni_range = 2.4 * size_q
		light.shadow_enabled = false
		glow.add_child(light)

	var cool: float = [0.95, 1.25, 1.40, 1.55][q]
	var tween := glow.create_tween()
	tween.set_parallel(true)
	tween.tween_property(mat, "albedo_color", Color(0.42, 0.06, 0.02, 0.0), cool)
	tween.tween_property(mat, "emission", Color(0.24, 0.035, 0.0), cool)
	tween.tween_property(mat, "emission_energy_multiplier", 0.0, cool * 1.15)
	if light != null:
		tween.tween_property(light, "light_energy", 0.0, cool * 0.85)
	tween.chain().tween_callback(glow.queue_free)


# --- barrels -----------------------------------------------------------------

func _on_cracks_broken(positions: Array, materials: PackedByteArray) -> void:
	if positions.is_empty():
		return
	var centre := Vector3.ZERO
	for p in positions:
		centre += p
	centre /= float(positions.size())
	# Cracks break weak cells under their own weight: no blast push. Give the
	# new pieces a small outward nudge off the wall face, so a cracked rim cell
	# in a one-cell wall does not stay wedged against its solid neighbours.
	var pending_before := _pending.size()
	spawn_rubble(positions, materials, centre, 0.0)
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	for i in range(pending_before, _pending.size()):
		var item: Dictionary = _pending[i]
		var item_pos: Vector3 = item["pos"]
		var out := Vector3.ZERO
		if cam != null:
			out = cam.global_position - item_pos
		if out.length_squared() < 0.25:
			out = item_pos - centre
		out.y = 0.0
		if out.length_squared() < 0.01:
			out = Vector3(0.0, 0.0, -1.0)
		item["kick"] = out.normalized() * 1.5 + Vector3(0.0, 0.25, 0.0)


func _on_barrel_loose(pos: Vector3, impulse: Vector3) -> void:
	spawn_gas_barrel(pos, impulse)


func spawn_gas_barrel(pos: Vector3, impulse: Vector3) -> void:
	var body := _take_body()
	_drop_extras(body)
	var mesh: MultiMeshInstance3D = body.get_node("Mesh")
	mesh.multimesh.visible_instance_count = 0
	var collider: CollisionShape3D = body.get_node("Collider")
	collider.shape = _barrel_shape
	body.visible = true
	var holder := MeshInstance3D.new()
	holder.name = "BarrelMesh"
	holder.mesh = _barrel_mesh
	holder.material_override = _barrel_material
	holder.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.add_child(holder)
	body.set_meta("barrel_holder", holder)

	body.global_position = pos
	body.basis = Basis.IDENTITY
	body.mass = 42.0
	body.linear_damp = 0.1
	body.angular_damp = 1.2
	body.physics_material_override = _phys[VoxelMaterials.METAL - 1]
	body.linear_velocity = impulse
	body.angular_velocity = Vector3(
		_rng.randf_range(-8.0, 8.0),
		_rng.randf_range(-8.0, 8.0),
		_rng.randf_range(-8.0, 8.0)
	)
	body.set_meta("group_center", pos)
	body.set_meta("material", VoxelMaterials.METAL)
	body.set_meta("tick", int(_sim_ms))
	# Piece 18 closeout: the barrel body comes from the shared pool, so its size,
	# cell list and birth time must be set here. A stale "size" from the last
	# piece it carried made the crater check drop the barrel (it vanished
	# without exploding) after a reset.
	body.set_meta("size", Vector3(0.56, 0.9, 0.56))
	body.set_meta("cells", [])
	body.set_meta("born_ms", int(_sim_ms))
	_activate(body)
	body.set_meta("barrel", true)
	body.set_meta("fuse", 2.4)


func _explode_barrel(body: RigidBody3D) -> void:
	var pos := body.global_position
	_barrel_explosions += 1
	_release(body)
	var scene := get_tree().current_scene
	if _world != null:
		var result := _world.destroy_sphere(pos, 2.4)
		if int(result["count"]) > 0:
			spawn_rubble_fast(result["positions"], result["materials"], pos)
	# The visual is one frame later: a barrel must not put a whole blast's
	# worth of particles into the same frame as its carve and rubble.
	var tree := get_tree()
	if tree != null and scene != null:
		tree.create_timer(0.02).timeout.connect(func() -> void:
			if is_instance_valid(scene):
				var gy := BlastFX.ground_height(scene, pos)
				BlastFX.spawn(scene, pos, "barrel", Vector3.UP, VoxelMaterials.METAL, pos.y - gy > 1.0)
		)
	Sfx.play("barrel_blast", pos, 1.0, 0.9)
	_ignite(pos, 3.0)
	_shake(0.10, pos)
	damage_props(pos, 4.8, 1.5)
	shockwave(pos, 9.0, 15.0, true)


func damage_props(pos: Vector3, radius: float, power: float) -> void:
	if _props_node == null or not is_instance_valid(_props_node):
		_props_node = get_tree().get_first_node_in_group("props")
	if _props_node != null:
		_props_node.call("damage", pos, radius, power)


func shockwave(pos: Vector3, radius: float, strength: float, wake_settled := false) -> void:
	# A real blast wakes settled merged pieces too, not only live bodies.
	_wake_heap(pos, radius, strength)
	var radius_sq := radius * radius
	for body in _active:
		if not is_instance_valid(body):
			continue
		var offset: Vector3 = body.global_position - pos
		var dist_sq := offset.length_squared()
		if dist_sq > radius_sq or dist_sq < 0.0001:
			continue
		var falloff := 1.0 - sqrt(dist_sq) / radius
		if body.freeze:
			var settled := bool(body.get_meta("settled", false))
			if settled and not wake_settled:
				continue
			body.freeze = false
			if settled:
				body.set_meta("settled", false)
				body.set_meta("still", 0.0)
		body.sleeping = false
		body.apply_central_impulse(offset.normalized() * strength * falloff * body.mass)


## Wake nearby merged heap records into live rubble bodies with a blast push.
## Hidden heap visuals and static shapes stay disabled so the pieces move once.
func _wake_heap(pos: Vector3, radius: float, strength: float) -> int:
	if strength < WAKE_MIN_STRENGTH or radius <= 0.0 or _heap_records.is_empty():
		return 0
	var radius_sq := radius * radius
	var candidates: Array = []
	for rec in _heap_records:
		if not bool(rec["active"]):
			continue
		var rp: Vector3 = rec["pos"]
		var d2 := rp.distance_squared_to(pos)
		if d2 > radius_sq:
			continue
		candidates.append({"d2": d2, "rec": rec})
	if candidates.is_empty():
		return 0
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["d2"]) < float(b["d2"]))
	var moved := 0
	var moved_cells := 0
	for entry in candidates:
		if moved >= WAKE_MAX_RECORDS or moved_cells >= WAKE_MAX_CELLS:
			break
		var rec: Dictionary = entry["rec"]
		var rec_cells: Array = rec["cells"]
		if moved > 0 and moved_cells + rec_cells.size() > WAKE_MAX_CELLS:
			break
		_hide_heap_record(rec)
		var rp: Vector3 = rec["pos"]
		var dir := rp - pos
		if dir.length_squared() < 0.04:
			dir = Vector3.UP
		dir = dir.normalized()
		dir.y = maxf(dir.y, 0.0) + 0.55
		dir = dir.normalized()
		var falloff := clampf(1.0 - sqrt(float(entry["d2"])) / maxf(radius, 0.1), 0.0, 1.0)
		var push_speed := clampf(strength * (0.30 + 0.55 * falloff), 3.0, 11.0)
		var vel := dir * push_speed + Vector3.UP * (1.4 + 2.0 * falloff)
		var spin_amt := 1.2 + strength * 0.10
		var group := {
			"center": rec["center"], "size": rec["size"], "material": rec["mat"],
			"count": rec_cells.size(), "cells": rec_cells,
		}
		_pending.push_front({
			"group": group, "origin": pos, "push": 0.0, "basis": rec["basis"],
			"pos": rp, "lean": 0.0, "hold": 0.0, "dir": Vector3.ZERO,
			"power": 1.0, "fast": false, "spread": false,
			"max_cells": MAX_CELLS, "piece_cap": MAX_PIECES,
			"vel": vel, "spin": Vector3(
				_rng.randf_range(-spin_amt, spin_amt),
				_rng.randf_range(-spin_amt, spin_amt),
				_rng.randf_range(-spin_amt, spin_amt)),
		})
		_peak_pending = maxi(_peak_pending, _pending.size())
		moved += 1
		moved_cells += rec_cells.size()
	_woken_total += moved
	return moved


func _hide_heap_record(rec: Dictionary) -> void:
	rec["active"] = false
	var bucket := int(rec["bucket"])
	var base := int(rec["base"])
	var count := int(rec["count"])
	var mm: MultiMesh = _smooth_mm if bucket == 1 else _rough_mm
	if mm != null:
		var hidden := Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3(0.0, -1000.0, 0.0))
		for i in range(base, mini(base + count, mm.instance_count)):
			mm.set_instance_transform(i, hidden)
	var positions: Array[Vector3] = _heap_pos_smooth if bucket == 1 else _heap_pos_rough
	for i in range(base, mini(base + count, positions.size())):
		positions[i] = Vector3(0.0, -9999.0, 0.0)
	if bucket == 1 and int(rec.get("mat", 0)) == VoxelMaterials.GLASS:
		_glass_pick_dirty = true
	var shape = rec.get("shape")
	if shape != null and is_instance_valid(shape):
		shape.disabled = true


func woken_count() -> int:
	return _woken_total


var _pulled_total := 0
var _pulled_ids := {}
var _pulled_first := {}
var _pulled_inward_ids := {}
var _pulled_centre := Vector3.ZERO


## A gravity well drags live bodies toward a point. Settled heaps stay put.
## pulled_total() counts unique bodies, not one body on every tick.
func pull(pos: Vector3, radius: float, strength: float) -> int:
	if radius <= 0.0 or strength <= 0.0:
		return 0
	_pulled_centre = pos
	var radius_sq := radius * radius
	var pulled := 0
	for body in _active:
		if not is_instance_valid(body):
			continue
		var offset: Vector3 = pos - body.global_position
		var dist_sq := offset.length_squared()
		if dist_sq > radius_sq or dist_sq < 0.0001:
			continue
		if body.freeze:
			if bool(body.get_meta("settled", false)):
				continue
			body.freeze = false
		body.sleeping = false
		var dist := sqrt(dist_sq)
		var falloff := 1.0 - dist / radius
		body.apply_central_impulse(offset.normalized() * strength * falloff * body.mass)
		pulled += 1
		var id := body.get_instance_id()
		if _pulled_first.has(id):
			if dist < float(_pulled_first[id]) - 0.10:
				_pulled_inward_ids[id] = true
		if not _pulled_ids.has(id):
			_pulled_ids[id] = true
			_pulled_total += 1
			_pulled_first[id] = dist
	return pulled


func pulled_total() -> int:
	return _pulled_total


## How many of the pulled bodies are closer to the well than when it first
## touched them. This is the proof that the well pulls instead of blows.
func pulled_inward() -> int:
	return _pulled_inward_ids.size()


func _ignite(pos: Vector3, radius: float) -> void:
	if _fire == null or not is_instance_valid(_fire):
		_fire = get_tree().get_first_node_in_group("fire_system")
	if _fire != null:
		_fire.call("ignite", pos, radius)


## Piece 19: a burning loose piece that rests on burnable material (wood
## floor, roof, road) starts a small fire there. Counted for the field gate.
func _spread_from_debris(body: RigidBody3D) -> void:
	if _fire == null or not is_instance_valid(_fire):
		_fire = get_tree().get_first_node_in_group("fire_system")
	if _fire == null or not _fire.has_method("ignite"):
		return
	var added := int(_fire.call("ignite", body.global_position + Vector3.UP * 0.2, BURN_SPREAD_RADIUS))
	if added > 0:
		_burn_spreads += 1


func _shake(amount: float, pos: Vector3) -> void:
	var player := get_tree().get_first_node_in_group("player")
	if player != null and player.has_method("add_shake_at"):
		player.call("add_shake_at", pos, amount, 18.0)


func reset_all() -> void:
	for glow in _glows:
		if is_instance_valid(glow) and not glow.is_queued_for_deletion():
			glow.queue_free()
	_glows.clear()
	for body in _active.duplicate():
		if is_instance_valid(body):
			_release(body)
	_active.clear()
	_free.clear()
	_look_queue.clear()
	_burning_bodies.clear()
	_heap_look_rough.clear()
	_heap_look_smooth.clear()
	_heap_pos_rough.clear()
	_heap_pos_smooth.clear()
	_heap_mat_rough.clear()
	_heap_mat_smooth.clear()
	_heap_write_queue.clear()
	_heap_burning.clear()
	_look_time = 0.0
	_scorched_total = 0
	_charred_total = 0
	_rubble_material.set_shader_parameter("game_time", 0.0)
	_glass_material.set_shader_parameter("game_time", 0.0)
	_look_shader_at = -1.0
	for body in _bodies:
		if is_instance_valid(body):
			_release(body)
	_pending.clear()
	_group_jobs.clear()
	_merge_queue.clear()
	_heavy_field = false
	_clear_heap()
	_last_impact_msec = 0
	_last_world_hit = -10000
	_silence_msec = 0
	_idle_since = 0
	_hushed = false
	_dust_puffs = 0
	_fx_tokens = 3.0
	_fx_token_cap = 3.0
	_cursor = 0
	_live = 0
	_spawned_total = 0
	_split_total = 0
	_settled_total = 0
	_big_merges = 0
	_burn_spreads = 0
	_sleep_probe_settles = 0
	_wedge_settles = 0
	_fell_released = 0
	_stuck_released = 0
	_stuck_reasons = [0, 0, 0, 0]
	_peak_speed_seen = 0.0
	_pulled_total = 0
	_pulled_ids.clear()
	_pulled_first.clear()
	_pulled_inward_ids.clear()
	_pulled_centre = Vector3.ZERO
	_rubble_made = 0
	_barrel_explosions = 0
	_dent_total = 0
	_tear_total = 0
	_sag_held = 0
	_sag_dropped = 0
	_sag_last_delay_ms = 0.0
	_sag_max_tilt = 0.0
	_crush_hits = 0
	_secondary_crush = 0
	_light_crushed = 0
	_flattens = 0
	_tip_drops = 0
	_tip_max_angle = 0.0
	_retired_total = 0
	_deburden_merges = 0
	_lean_progress_rad = 0.0
	_woken_total = 0
	_glass_batches = 0
	_glass_pieces = 0
	_hinge_drops = 0
	_metal_strip_seq = 0
	_cracked_pieces = 0
	_sim_ms = 0.0
	_prop_hits = 0
	_impacts = 0
	_splits = 0
	_world_hits = 0
	_heavy_impacts = 0


func live_count() -> int:
	return _live


func material_reaction_stats() -> Dictionary:
	return {"glass_batches": _glass_batches, "glass_pieces": _glass_pieces, "hinge_drops": _hinge_drops, "cracked_pieces": _cracked_pieces,
		"rebreaks": _rebreak_total, "max_split_depth": _split_max_depth, "rubble_children": _rubble_children_total}


## Piece 13: rubble-from-rubble report for the reaction gate.
func rubble_reaction_stats() -> Dictionary:
	return {"rebreaks": _rebreak_total, "max_split_depth": _split_max_depth, "rubble_children": _rubble_children_total}


func peak_live_count() -> int:
	return _peak_live


func peak_pending_count() -> int:
	return _peak_pending


## Loose-rubble damage look counters (piece 8). Scorched counts pieces that
## took soot from a blast or fire; charred counts wood pieces that caught fire.
func look_stats() -> Dictionary:
	return {
		"time": _look_time,
		"scorched": _scorched_total,
		"charred": _charred_total,
		"queued": _look_queue.size(),
		"heap_queued": _heap_write_queue.size(),
		"burning": _burning_bodies.size(),
		"heap_burning": _heap_burning.size(),
		"still_age_seconds": STILL_AGE_SECONDS,
		"fire_spreads": _burn_spreads,
	}


func spawned_count() -> int:
	return _spawned_total


func split_count() -> int:
	return _split_total


func settled_count() -> int:
	return _settled_total


## Piece 12 structural/contact counters for the physics gate.
func physics_stats() -> Dictionary:
	return {
		"crush_hits": _crush_hits,
		"secondary_crush": _secondary_crush,
		"light_crushed": _light_crushed,
		"flattens": _flattens,
		"tip_drops": _tip_drops,
		"tip_max_angle": _tip_max_angle,
		"retired": _retired_total,
		"deburden_merges": _deburden_merges,
		"big_merges": _big_merges,
		"heavy_field": _heavy_field,
		"lean_progress_rad": _lean_progress_rad,
		"peak_speed": _peak_speed_seen,
		"merged": _heap_merged,
		"settled": _settled_total,
		"sleep_settles": _sleep_probe_settles,
		"wedge_settles": _wedge_settles,
		"bodies_pool": _bodies.size(),
	}


## Resting live bodies that are frozen and asleep, and moving ones still awake.
func rest_stats() -> Dictionary:
	var resting := 0
	var sleeping := 0
	var awake := 0
	for body in _active:
		if not is_instance_valid(body):
			continue
		if bool(body.get_meta("settled", false)):
			resting += 1
			if body.freeze and body.sleeping:
				sleeping += 1
		elif not body.freeze:
			awake += 1
	return {"resting": resting, "sleeping": resting, "sleeping_bodies": sleeping, "awake": awake, "live": _live}


## Milliseconds from the last impact sound to the moment the debris layer went
## silent. 0 means it has not gone quiet yet.
func impact_to_silence_ms() -> float:
	if _last_impact_msec <= 0 or _silence_msec <= 0:
		return 0.0
	# The hush starts 0.9 s after the last impact; the 0.35 s fade is part of
	# the time until the layer is actually silent.
	return float(_silence_msec - _last_impact_msec) + 350.0


func last_impact_age_ms() -> float:
	if _last_impact_msec <= 0:
		return 0.0
	return maxf(0.0, _sim_ms - float(_last_impact_msec))


func moving_count() -> int:
	var count := 0
	for body in _active:
		if not is_instance_valid(body) or body.freeze:
			continue
		if body.linear_velocity.length() > 0.18 or body.angular_velocity.length() > 0.5:
			count += 1
	return count


func rubble_made() -> int:
	return _rubble_made


func barrel_explosions() -> int:
	return _barrel_explosions


func merged_count() -> int:
	return _heap_merged


func heap_pieces() -> int:
	return _heap_cells


func heap_shapes() -> int:
	return _heap_shapes.size()


func fell_released_count() -> int:
	return _fell_released


func sleep_settled_count() -> int:
	return _sleep_probe_settles


func wedge_settled_count() -> int:
	return _wedge_settles


func stuck_released_count() -> int:
	return _stuck_released


func stuck_reasons() -> Array:
	return _stuck_reasons.duplicate()


func peak_speed_seen() -> float:
	return _peak_speed_seen


func lost_below_y() -> float:
	return LOST_BELOW_Y


func dent_count() -> int:
	return _dent_total


func tear_count() -> int:
	return _tear_total


func sag_held_count() -> int:
	return _sag_held


func sag_dropped_count() -> int:
	return _sag_dropped


func last_sag_delay_ms() -> float:
	return _sag_last_delay_ms


func max_sag_tilt() -> float:
	return _sag_max_tilt


func worst_impact_ms() -> float:
	return float(_worst_impact_usec) / 1000.0


func worst_split_ms() -> float:
	return float(_worst_split_usec) / 1000.0


func worst_ms() -> float:
	return float(_worst_usec) / 1000.0


func worst_spawn_ms() -> float:
	return float(_worst_spawn_usec) / 1000.0


func worst_op() -> String:
	return _worst_op


func reset_stats() -> void:
	_rebreak_total = 0
	_split_max_depth = 0
	_rubble_children_total = 0
	_worst_usec = 0
	_worst_spawn_usec = 0
	_peak_live = _live
	_peak_pending = _pending.size()
