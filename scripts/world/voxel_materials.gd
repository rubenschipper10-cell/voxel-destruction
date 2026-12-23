class_name VoxelMaterials
extends RefCounted

## Material table for every solid voxel.
## Higher RESISTANCE means the blast is less effective on that material.

const AIR := 0
const CONCRETE := 1
const BRICK := 2
const WOOD := 3
const GLASS := 4
const METAL := 5
const ASPHALT := 6

const COUNT := 7

const NAMES := {
	CONCRETE: "concrete",
	BRICK: "brick",
	WOOD: "wood",
	GLASS: "glass",
	METAL: "metal",
	ASPHALT: "asphalt",
}

const COLORS := [
	Color(0.0, 0.0, 0.0), # air
	Color(0.63, 0.62, 0.59), # concrete
	Color(0.52, 0.27, 0.21), # brick
	Color(0.45, 0.31, 0.19), # wood
	Color(0.42, 0.60, 0.68), # glass
	Color(0.53, 0.55, 0.58), # metal
	Color(0.15, 0.15, 0.16), # asphalt
]

## Look of a freshly broken face of each material (piece 7). The voxel shader
## builds the same inner face from the material id and the raw flag: pale
## granular concrete, raw red brick with mortar ends, pale splintered wood,
## bright torn metal, black stone asphalt and bright glass edges.
const RAW_COLORS := [
	Color(0.0, 0.0, 0.0),
	Color(0.80, 0.79, 0.76), # concrete: pale grey
	Color(0.66, 0.22, 0.15), # brick: raw red
	Color(0.72, 0.58, 0.38), # wood: pale splintered grain
	Color(0.74, 0.90, 0.99), # glass: bright edge
	Color(0.88, 0.90, 0.93), # metal: bright torn edge
	Color(0.075, 0.073, 0.070), # asphalt: black with pale stone
]

const ROUGHNESS := [0.9, 0.90, 0.95, 0.80, 0.06, 0.32, 0.95]
const METALLIC := [0.0, 0.0, 0.0, 0.0, 0.0, 0.90, 0.0]
const EMISSION := [0.0, 0.0, 0.0, 0.0, 0.10, 0.0, 0.0]

## How much this material holds water and dirt: the road gets puddles.
const WETNESS := [0.0, 0.30, 0.15, 0.22, 0.0, 0.18, 1.0]

## Blast radius multiplier: glass shatters from further away than metal.
const RESISTANCE := [1.0, 0.90, 0.95, 1.10, 1.35, 0.55, 0.80]

## Debris mass multiplier per material.
const DENSITY := [1.0, 1.0, 0.95, 0.55, 0.45, 1.6, 0.9]

## Fresh break faces fade slightly as dust settles on them (piece 7). This is
## the minimum share of the raw look that stays after the dust has settled.
const RAW_SETTLED := 0.62
const RAW_FADE_SECONDS := 8.0


static func color_of(id: int) -> Color:
	return COLORS[clampi(id, 0, COLORS.size() - 1)]


static func raw_color(id: int) -> Color:
	return RAW_COLORS[clampi(id, 0, RAW_COLORS.size() - 1)]


## How strong the fresh inner material look is after `age` seconds. 1.0 when
## the break is new, easing to RAW_SETTLED over about 8 s, so the difference
## fades slightly but never disappears.
static func raw_freshness(age: float) -> float:
	return lerpf(RAW_SETTLED, 1.0, exp(-maxf(age, 0.0) / RAW_FADE_SECONDS))


## The colour of one voxel instance. The alpha is not used for the picture: it
## carries the material id, the fresh-break flag and the crack level.
## 64 steps (6 bits) fit in the 8 bit colour alpha of the MultiMesh:
##   bits 0-2: material id, bit 3: raw break, bits 4-5: crack level (0..2).
static func instance_color(id: int, cell_index: int, raw := false, crack := 0) -> Color:
	var base: Color = COLORS[id]
	var h := float((cell_index * 7919 + id * 131) % 1000) / 1000.0
	var shade := 0.92 + h * 0.16
	return Color(base.r * shade, base.g * shade, base.b * shade, alpha_of(id, raw, crack))


## The alpha code the voxel shader reads: material id, raw bit and crack bits.
static func alpha_of(id: int, raw := false, crack := 0) -> float:
	var code := (id & 7) + (8 if raw else 0) + ((clampi(crack, 0, 3) & 3) << 4)
	return float(code) / 64.0


## Decodes an alpha written by alpha_of() back to its three parts. Used by
## the headless state checks; the shader does the same bit math.
static func decode_alpha(a: float) -> Dictionary:
	var code := int(floor(a * 64.0 + 0.5))
	return {"id": code & 7, "raw": (code & 8) != 0, "crack": (code >> 4) & 3}


## Per-instance custom data written by the voxel chunk:
##   x = half-second time code * 64 + 6-bit face mask
##       (bit 0 +X, 1 -X, 2 +Y, 3 -Y, 4 +Z, 5 -Z, matching VoxelWorld.NEIGHBOURS)
##       so the lower 6 bits are the mask and the upper bits are floor(time * 2)
##   y = scorch (0..1)
##   z = extra wetness from a road blast (0..1)
##   w = dust film (0..1) + 4 * char stage (0, 1 brown, 2 black)
## MultiMesh custom data is a Color in Godot, so the four numbers travel as
## r, g, b, a (x, y, z, w in the shader). The integer code stays exact in a
## 32-bit float far past a 24 h session, and 0.5 s is finer than the 8 s fade.
static func state_data(raw_time: float, raw_mask: int, scorch: float, wet: float, dust: float, char_stage := 0) -> Color:
	var tq := int(floor(maxf(raw_time, 0.0) * 2.0 + 0.0001))
	return Color(float(tq * 64 + (raw_mask & 63)), clampf(scorch, 0.0, 1.0), clampf(wet, 0.0, 1.0), clampf(dust, 0.0, 1.0) + float(clampi(char_stage, 0, 2)) * 4.0)


static func decode_state(data: Color) -> Dictionary:
	var stage_f: float = floor(data.a / 4.0 + 0.01)
	var code := int(floor(data.r + 0.5))
	var mask := code & 63
	return {
		"raw_time": float(code >> 6) * 0.5,
		"raw_mask": mask,
		"scorch": clampf(data.g, 0.0, 1.0),
		"wet": clampf(data.b, 0.0, 1.0),
		"dust": clampf(data.a - stage_f * 4.0, 0.0, 1.0),
		"char": clampi(int(stage_f), 0, 2),
	}


static func resistance(id: int) -> float:
	return RESISTANCE[id]


static func density(id: int) -> float:
	return DENSITY[id]


static func material_name(id: int) -> String:
	return NAMES.get(id, "unknown")
