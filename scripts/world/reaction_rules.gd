class_name ReactionRules
extends RefCounted

## Piece 13 reaction table: how each material answers a hit.
## One row per kind: brick, concrete, framed concrete, wood, glass, metal,
## plaster, tile, asphalt, plus the street props.
##
## strength   blast/crack resistance scale (higher = holds longer)
## depth      crack-front waves through the material
## branch     crack branches per wave (raggedness)
## grow_s     time for a full crack front (seconds)
## break_wave crack wave that reaches MAX_DAMAGE and lets the cell drop
## spread_m   farthest crack run from the hit centre (metres)
## throw      launch multiplier for loose pieces of this kind
## fail       the failure mode the debris layer reads
## shard      piece shape style in the rubble mesh
## hold_mul   collapse lean hold multiplier (staged give-way timing)
## rubble_depth  how many times a piece may break into smaller pieces
## fire_draft extra fire spread chance next to open air / holes
## fire_break fire burn-out multiplier (burnt wood breaks sooner)
## finish     surface finish layer, when the geometry has one

const KINDS := {
	"concrete": {
		"strength": 1.0, "depth": 5, "branch": 3, "grow_s": 0.45, "break_wave": 4,
		"spread_m": 8.0, "throw": 1.0, "fail": "cracks_drop_slabs", "shard": "chunk",
		"hold_mul": 1.0, "rubble_depth": 2, "fire_draft": 0.0, "fire_break": 1.0,
	},
	"framed_concrete": {
		"strength": 1.35, "depth": 4, "branch": 1, "grow_s": 0.24, "break_wave": 3,
		"spread_m": 3.2, "throw": 0.85, "fail": "tight_cracks_drop_slabs", "shard": "slab",
		"hold_mul": 1.25, "rubble_depth": 2, "fire_draft": 0.0, "fire_break": 1.0,
	},
	"brick": {
		"strength": 0.85, "depth": 5, "branch": 3, "grow_s": 0.375, "break_wave": 4,
		"spread_m": 8.0, "throw": 1.15, "fail": "crumbles_in_chunks", "shard": "brick",
		"hold_mul": 0.92, "rubble_depth": 2, "fire_draft": 0.05, "fire_break": 0.92,
	},
	"wood": {
		"strength": 1.1, "depth": 6, "branch": 2, "grow_s": 0.48, "break_wave": 5,
		"spread_m": 7.0, "throw": 1.0, "fail": "chars_and_splits_along_grain", "shard": "splinter",
		"hold_mul": 0.90, "rubble_depth": 2, "fire_draft": 0.08, "fire_break": 1.0,
	},
	"glass": {
		"strength": 1.35, "depth": 4, "branch": 4, "grow_s": 0.32, "break_wave": 3,
		"spread_m": 5.0, "throw": 1.30, "fail": "shatters_in_shards", "shard": "shard",
		"hold_mul": 0.70, "rubble_depth": 1, "fire_draft": 0.0, "fire_break": 1.0,
	},
	"metal": {
		"strength": 0.55, "depth": 3, "branch": 1, "grow_s": 0.42, "break_wave": 99,
		"spread_m": 3.4, "throw": 0.75, "fail": "bends_then_tears", "shard": "strip",
		"hold_mul": 1.20, "rubble_depth": 1, "fire_draft": 0.0, "fire_break": 1.0,
	},
	"plaster": {
		"strength": 0.85, "depth": 2, "branch": 4, "grow_s": 0.18, "break_wave": 2,
		"spread_m": 1.3, "throw": 1.25, "fail": "flakes_and_dusts", "shard": "flake",
		"hold_mul": 0.68, "rubble_depth": 1, "fire_draft": 0.06, "fire_break": 0.84,
	},
	"tile": {
		"strength": 1.05, "depth": 3, "branch": 4, "grow_s": 0.20, "break_wave": 2,
		"spread_m": 2.0, "throw": 1.20, "fail": "pops_in_shards", "shard": "shard",
		"hold_mul": 0.85, "rubble_depth": 1, "fire_draft": 0.04, "fire_break": 0.92,
	},
	"asphalt": {
		"strength": 0.80, "depth": 4, "branch": 3, "grow_s": 0.40, "break_wave": 3,
		"spread_m": 6.0, "throw": 1.0, "fail": "rim_cracks_drop", "shard": "flat",
		"hold_mul": 1.0, "rubble_depth": 2, "fire_draft": 0.0, "fire_break": 1.0,
	},
}

## Street prop rules. kiosk is the voxel plaza kiosk; the entry documents the
## way it breaks apart (brick walls, glass front, metal roof).
const PROPS := {
	"barrel": {"strength": 0.35, "throw": 1.40, "fail": "bursts_and_throws", "fold": false, "scatter": false},
	"tanker": {"strength": 0.30, "throw": 1.70, "fail": "bursts_and_throws", "fold": false, "scatter": false},
	"car": {"strength": 0.75, "throw": 1.0, "fail": "dents_shatters_glass", "fold": false, "scatter": false},
	"fence": {"strength": 0.65, "throw": 1.10, "fail": "folds_and_falls", "fold": true, "scatter": false},
	"gate": {"strength": 0.60, "throw": 1.10, "fail": "folds_and_falls", "fold": true, "scatter": false},
	"railing": {"strength": 0.60, "throw": 0.95, "fail": "folds_and_falls", "fold": true, "scatter": false},
	"bikerack": {"strength": 0.58, "throw": 0.95, "fail": "folds_and_falls", "fold": true, "scatter": false},
	"hedge": {"strength": 0.45, "throw": 1.30, "fail": "scatters", "fold": false, "scatter": true},
	"litter": {"strength": 0.20, "throw": 1.60, "fail": "scatters", "fold": false, "scatter": true},
	"planter": {"strength": 0.70, "throw": 1.15, "fail": "scatters_and_drops", "fold": false, "scatter": true},
	"kiosk": {"strength": 0.80, "throw": 1.1, "fail": "breaks_apart", "fold": false, "scatter": false},
}

const DEFAULT_PROP := {"strength": 0.80, "throw": 1.0, "fail": "is_pushed", "fold": false, "scatter": false}
const DEFAULT_KIND := "concrete"
const MAT_KIND := ["", "concrete", "brick", "wood", "glass", "metal", "asphalt"]


const THROW_BY_MAT := [1.0, 1.0, 1.15, 1.0, 1.3, 0.75, 1.0]


## Flat throw factor by voxel material ID, for hot debris paths that must not
## allocate a rule dictionary. Mirrors the "throw" column in KINDS.
static func throw_for_mat(mat: int) -> float:
	if mat < 0 or mat >= THROW_BY_MAT.size():
		return 1.0
	return float(THROW_BY_MAT[mat])


static func kind_for(mat: int, framed := false) -> String:
	if mat == VoxelMaterials.CONCRETE and framed:
		return "framed_concrete"
	if mat >= 0 and mat < MAT_KIND.size():
		return MAT_KIND[mat]
	return DEFAULT_KIND


static func profile(kind: String) -> Dictionary:
	return KINDS.get(kind, KINDS[DEFAULT_KIND])


static func material_for(kind: String) -> int:
	match kind:
		"framed_concrete", "concrete":
			return VoxelMaterials.CONCRETE
		"brick":
			return VoxelMaterials.BRICK
		"wood":
			return VoxelMaterials.WOOD
		"glass":
			return VoxelMaterials.GLASS
		"metal":
			return VoxelMaterials.METAL
		"asphalt":
			return VoxelMaterials.ASPHALT
	return VoxelMaterials.CONCRETE


## A finish layer on a solid cell: plaster on a masonry wall face, tile on a
## masonry floor top. These are reactions of the finish, not new voxel types.
static func finish_of(mat: int, wall_face: bool, floor_top: bool) -> String:
	if mat != VoxelMaterials.BRICK and mat != VoxelMaterials.CONCRETE:
		return ""
	if floor_top:
		return "tile"
	if wall_face:
		return "plaster"
	return ""


static func prop_profile(kind: String) -> Dictionary:
	return PROPS.get(kind, DEFAULT_PROP)
