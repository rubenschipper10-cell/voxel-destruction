class_name VoxelTextures
extends RefCounted

## One small texture per solid material, made in code at load time. The game
## ships no art files: each layer is built from noise, so the concrete gets
## grain and pores, the brick a real brick bond with mortar, the wood grain
## lines, the metal brushed streaks and the road a rough aggregate.
##
## The images are brightness maps, not colours. The shader multiplies them by
## the material colour, so the colour coding of the city never changes and the
## surfaces keep their place in the palette.
##
## A layer is 256 px and covers 1 m of world, so a voxel face of 0.5 m shows
## half a tile. One texture array means one binding and one sample per pixel.

## The images are 256 px and cover one metre of world: the shader projects the
## world position straight into the texture, so every face tiles at that size.
const SIZE := 256

const BRICK_W := 64
const BRICK_H := 16
const MORTAR := 2

static var _layers: Texture2DArray
static var _flat: Array[Texture2D] = []


## The shared array, built on first use. Layer 0 is a plain grey for air.
static func layers() -> Texture2DArray:
	if _layers == null:
		_build()
	return _layers


## The same layer as a normal 2D texture, for the rubble materials. That path
## uses a StandardMaterial3D with triplanar mapping, so it needs a plain image.
static func flat(id: int) -> Texture2D:
	if _flat.is_empty():
		_build()
	return _flat[clampi(id, 0, _flat.size() - 1)]


static func _build() -> void:
	var images: Array[Image] = []
	images.append(_grey())
	for id in range(1, VoxelMaterials.COUNT):
		images.append(_image_for(id))
	_layers = Texture2DArray.new()
	_layers.create_from_images(images)
	_flat.clear()
	for image in images:
		_flat.append(ImageTexture.create_from_image(image))


static func _grey() -> Image:
	var data := PackedByteArray()
	data.resize(SIZE * SIZE * 4)
	data.fill(200)
	var image := Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_RGBA8, data)
	image.generate_mipmaps()
	return image


static func _image_for(id: int) -> Image:
	var fine := _noise(11 + id * 7, 0.10, 3)
	var blotch := _noise(101 + id * 5, 0.02, 2)
	var data: PackedByteArray
	match id:
		VoxelMaterials.CONCRETE:
			data = _concrete(fine, blotch)
		VoxelMaterials.BRICK:
			data = _brick(fine, blotch)
		VoxelMaterials.WOOD:
			data = _wood(fine, blotch)
		VoxelMaterials.GLASS:
			data = _glass(fine)
		VoxelMaterials.METAL:
			data = _metal(fine)
		_:
			data = _asphalt(fine, blotch)
	var image := Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_RGBA8, data)
	image.generate_mipmaps()
	return image


## A seamless grey noise field, returned as raw RGBA bytes. Native noise keeps
## the build fast: the per-material loop below only has to combine bytes.
static func _noise(seed_value: int, frequency: float, octaves: int) -> PackedByteArray:
	var noise := FastNoiseLite.new()
	noise.seed = seed_value
	noise.frequency = frequency
	noise.fractal_octaves = octaves
	var image := noise.get_seamless_image(SIZE, SIZE, false, false, 0.1)
	image.convert(Image.FORMAT_RGBA8)
	return image.get_data()


# --- materials ---------------------------------------------------------------

## Light grey concrete: fine grain, softer darker patches and small pores.
static func _concrete(fine: PackedByteArray, blotch: PackedByteArray) -> PackedByteArray:
	var data := PackedByteArray()
	data.resize(SIZE * SIZE * 4)
	for y in SIZE:
		for x in SIZE:
			var p := (y * SIZE + x) * 4
			var f := float(fine[p]) * 0.0039215686
			var b := float(blotch[p]) * 0.0039215686
			var v := 0.97 + (f - 0.5) * 0.15 + (b - 0.5) * 0.20
			# Pores: a rare dark speck, plus a slightly wider ring around it.
			if f < 0.20:
				v -= 0.11
			elif f < 0.28:
				v -= 0.04
			# Cast lines from the form work: a few faint horizontal seams.
			if y % 128 == 3 or y % 128 == 4:
				v -= 0.05
			var c := int(clampf(v, 0.45, 1.25) * 255.0)
			data[p] = c
			data[p + 1] = c
			data[p + 2] = c
			data[p + 3] = 255
	return data


## A real brick bond: 4 bricks of 25 cm across, rows of 6.2 cm, 2 cm mortar,
## and every brick a little different from its neighbours.
static func _brick(fine: PackedByteArray, blotch: PackedByteArray) -> PackedByteArray:
	var data := PackedByteArray()
	data.resize(SIZE * SIZE * 4)
	for y in SIZE:
		var row := y / BRICK_H
		var row_off := (row % 2) * (BRICK_W / 2)
		var in_row := y % BRICK_H
		for x in SIZE:
			var p := (y * SIZE + x) * 4
			var f := float(fine[p]) * 0.0039215686
			var b := float(blotch[p]) * 0.0039215686
			var bx := (x + row_off) % BRICK_W
			var v := 0.0
			if in_row < MORTAR or in_row >= BRICK_H - 1 or bx < MORTAR:
				# Mortar is light and rough, so the bond reads at a distance.
				v = 1.20 + (f - 0.5) * 0.12
			else:
				var brick_id := row * 7 + (x + row_off) / BRICK_W
				var shade := 0.88 + float((brick_id * 37) % 11) * 0.010
				v = shade + (f - 0.5) * 0.13 + (b - 0.5) * 0.20
				# Each brick is a touch darker at its base.
				v -= 0.045 * float(BRICK_H - in_row) / float(BRICK_H)
			var c := int(clampf(v, 0.45, 1.35) * 255.0)
			data[p] = c
			data[p + 1] = c
			data[p + 2] = c
			data[p + 3] = 255
	return data


## Wood: long grain lines along one axis, bent a little by the noise, with a
## few dark streaks where the grain opens.
static func _wood(fine: PackedByteArray, blotch: PackedByteArray) -> PackedByteArray:
	var data := PackedByteArray()
	data.resize(SIZE * SIZE * 4)
	for y in SIZE:
		for x in SIZE:
			var p := (y * SIZE + x) * 4
			var f := float(fine[p]) * 0.0039215686
			var b := float(blotch[p]) * 0.0039215686
			var warp := (b - 0.5) * 7.0
			var lines := sin(float(y) * 0.62 + warp) * 0.055
			var seam := sin(float(y) * 0.14 + b * 5.0)
			var v := 0.96 + lines + (f - 0.5) * 0.09
			if seam > 0.90:
				v -= (seam - 0.90) * 0.55
			var c := int(clampf(v, 0.50, 1.25) * 255.0)
			data[p] = c
			data[p + 1] = c
			data[p + 2] = c
			data[p + 3] = 255
	return data


## Glass: almost clear, with faint long streaks and a few bright scratches.
static func _glass(fine: PackedByteArray) -> PackedByteArray:
	var data := PackedByteArray()
	data.resize(SIZE * SIZE * 4)
	for y in SIZE:
		for x in SIZE:
			var p := (y * SIZE + x) * 4
			var f := float(fine[p]) * 0.0039215686
			var streak := sin(float(x + y) * 0.09) * 0.03
			var v := 1.02 + streak + (f - 0.5) * 0.05
			if (x * 7 + y * 3) % 191 == 0:
				v += 0.16
			var c := int(clampf(v, 0.72, 1.30) * 255.0)
			data[p] = c
			data[p + 1] = c
			data[p + 2] = c
			data[p + 3] = 255
	return data


## Metal: brushed, so the brightness changes across U and stays steady along
## the brush direction, with thin random scratches.
static func _metal(fine: PackedByteArray) -> PackedByteArray:
	var data := PackedByteArray()
	data.resize(SIZE * SIZE * 4)
	for y in SIZE:
		var row := float((y * 97) % 29) / 28.0
		for x in SIZE:
			var p := (y * SIZE + x) * 4
			var f := float(fine[p]) * 0.0039215686
			var v := 0.99 + (row - 0.5) * 0.10 + (f - 0.5) * 0.07
			if (y * 13 + x / 41) % 23 == 0:
				v -= 0.06
			var c := int(clampf(v, 0.62, 1.20) * 255.0)
			data[p] = c
			data[p + 1] = c
			data[p + 2] = c
			data[p + 3] = 255
	return data


## Asphalt: a dark, coarse aggregate with small bright stones.
static func _asphalt(fine: PackedByteArray, blotch: PackedByteArray) -> PackedByteArray:
	var data := PackedByteArray()
	data.resize(SIZE * SIZE * 4)
	for y in SIZE:
		for x in SIZE:
			var p := (y * SIZE + x) * 4
			var f := float(fine[p]) * 0.0039215686
			var b := float(blotch[p]) * 0.0039215686
			var v := 0.92 + (f - 0.5) * 0.30 + (b - 0.5) * 0.14
			if f > 0.82:
				v += 0.16
			var c := int(clampf(v, 0.45, 1.30) * 255.0)
			data[p] = c
			data[p + 1] = c
			data[p + 2] = c
			data[p + 3] = 255
	return data
