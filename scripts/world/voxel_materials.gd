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

const ROUGHNESS := [0.9, 0.90, 0.95, 0.80, 0.06, 0.32, 0.95]
const METALLIC := [0.0, 0.0, 0.0, 0.0, 0.0, 0.90, 0.0]
const EMISSION := [0.0, 0.0, 0.0, 0.0, 0.10, 0.0, 0.0]

## How much this material holds water and dirt: the road gets puddles.
const WETNESS := [0.0, 0.30, 0.15, 0.22, 0.0, 0.18, 1.0]

## Blast radius multiplier: glass shatters from further away than metal.
const RESISTANCE := [1.0, 0.90, 0.95, 1.10, 1.35, 0.55, 0.80]

## Debris mass multiplier per material.
const DENSITY := [1.0, 1.0, 0.95, 0.55, 0.45, 1.6, 0.9]


static func color_of(id: int) -> Color:
	return COLORS[id]


## The colour of one voxel instance. The alpha is not used for the picture: it
## carries the material id in the low bits and the fresh-break flag in bit 3.
## 16 steps fit exactly in an 8 bit colour, so the round trip is exact.
static func instance_color(id: int, cell_index: int, raw := false) -> Color:
	var base: Color = COLORS[id]
	var h := float((cell_index * 7919 + id * 131) % 1000) / 1000.0
	var shade := 0.92 + h * 0.16
	return Color(base.r * shade, base.g * shade, base.b * shade, alpha_of(id, raw))


## The alpha code the voxel shader reads: material id plus the raw-break bit.
static func alpha_of(id: int, raw := false) -> float:
	return (float(id) + (8.0 if raw else 0.0)) / 16.0


static func instance_params(id: int) -> Color:
	return Color(ROUGHNESS[id], METALLIC[id], WETNESS[id], EMISSION[id])



static func resistance(id: int) -> float:
	return RESISTANCE[id]


static func density(id: int) -> float:
	return DENSITY[id]


static func material_name(id: int) -> String:
	return NAMES.get(id, "unknown")
