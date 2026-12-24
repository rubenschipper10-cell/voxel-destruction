class_name Sfx
extends Node3D

## Sound effects built from layers (a deep thump, a crack, a noise tail and
## debris rain for a blast), then played through a pool of 3D players, so many
## pieces at once add up to a rumble and never clip. Pitch and volume change per
## event. Two public-domain blast recordings sit under the generated layers;
## every other sound is made here in code.

const RATE := 22050
const NAMES := [
	"hammer", "rocket", "rocket_far", "c4", "c4_far", "barrel_blast", "barrel_blast_far",
	"sonic", "collapse", "rubble", "rubble_heavy", "glass", "wood", "metal",
	"fire", "wind", "creak", "thud", "singularity", "singularity_crump", "torpedo",
]
const MIN_GAP := {
	"rubble": 0.035, "rubble_heavy": 0.11, "collapse": 0.30, "fire": 0.70,
	"glass": 0.06, "wood": 0.07, "metal": 0.06, "rocket": 0.04, "barrel_blast": 0.05,
	"creak": 0.18, "singularity": 0.20, "singularity_crump": 0.30, "torpedo": 0.16,
}
## A blast heard from far away is duller and has a longer tail.
const FAR := {
	"rocket": "rocket_far",
	"c4": "c4_far",
	"barrel_blast": "barrel_blast_far",
}
## Two real explosion recordings, public domain, from Wikimedia Commons:
## "Explosion-LS100155.ogg" and "Explosion 10.ogg". They are mixed under the
## generated layers as the body of a close blast. No attribution is needed.
const REAL_BLASTS := [
	preload("res://audio/blast_a.wav"),
	preload("res://audio/blast_b.wav"),
]
## Debris and settle sounds share a small pool with a hard cap. A big collapse
## can never stack more than ten of them, and the oldest is cut when it is full.
const DEBRIS_NAMES := ["collapse", "rubble", "rubble_heavy", "glass", "wood", "metal"]
const DEBRIS_VOICES := 10

static var instance
static var _cache := {}
## Pitch multiplier for slow motion. 1.0 is normal; the game lowers it with the
## slow motion ramp, so sounds made while the world is slowed sound deeper.
static var pitch_mul := 1.0

var _players: Array[AudioStreamPlayer3D] = []
var _debris_players: Array[AudioStreamPlayer3D] = []
var _next := 0
var _debris_start := {}
var _last := {}
var _fire_bed: AudioStreamPlayer
var _wind: AudioStreamPlayer
var _fire_on := false
var _hush_tween: Tween


func _ready() -> void:
	add_to_group("audio")
	process_mode = Node.PROCESS_MODE_ALWAYS
	instance = self
	_install_limiter()
	for i in 28:
		_players.append(_make_player())
	for i in DEBRIS_VOICES:
		_debris_players.append(_make_player())
	# Build every sound now, so the first shot of a weapon cannot hitch.
	prepare_all()

	_wind = AudioStreamPlayer.new()
	_wind.stream = _cache["wind"]
	_wind.volume_db = -30.0
	add_child(_wind)
	_fire_bed = AudioStreamPlayer.new()
	_fire_bed.stream = _cache["fire"]
	_fire_bed.volume_db = -60.0
	add_child(_fire_bed)
	pitch_mul = 1.0
	_apply_pitch()
	if DisplayServer.get_name() != "headless":
		_wind.play()
		_fire_bed.play()


## Sets the slow motion pitch multiplier (0.55 to 1.0). Cheap: it only stores
## the value and sets the two loop players; new sounds read it when they play.
static func set_slow_pitch(value: float) -> void:
	pitch_mul = clampf(value, 0.5, 1.0)
	if instance != null and is_instance_valid(instance):
		instance._apply_pitch()


func _apply_pitch() -> void:
	if _wind != null:
		_wind.pitch_scale = pitch_mul
	if _fire_bed != null:
		_fire_bed.pitch_scale = pitch_mul


## Plays one sound at a world position. Safe to call from anywhere.
static func play(name: String, pos: Vector3, volume_db := 0.0, pitch := 1.0) -> void:
	if instance == null or not is_instance_valid(instance):
		return
	instance._play(name, pos, volume_db, pitch)


## A piece lands. The material picks the sound, the speed picks the volume.
static func impact(pos: Vector3, speed: float, material: int) -> void:
	if instance == null or not is_instance_valid(instance):
		return
	var volume := clampf(-22.0 + speed * 2.0, -22.0, 2.0)
	match material:
		VoxelMaterials.GLASS:
			instance._play("glass", pos, volume - 3.0, randf_range(0.90, 1.25))
		VoxelMaterials.WOOD:
			instance._play("wood", pos, volume, randf_range(0.80, 1.20))
		VoxelMaterials.METAL:
			instance._play("metal", pos, volume - 2.0, randf_range(0.90, 1.30))
		_:
			instance._play("rubble", pos, volume, randf_range(0.85, 1.10))


## Six or more pieces land in the same tick: one low rumble under the thuds.
static func rubble_burst(pos: Vector3, count: int) -> void:
	if instance == null or not is_instance_valid(instance):
		return
	var volume := -13.0 + minf(float(count), 12.0) * 0.6
	instance._play("rubble_heavy", pos, volume, randf_range(0.88, 1.06))


## Breaks glass and wood near a blast. Glass shatters, wood splits.
static func for_materials(materials: PackedByteArray, pos: Vector3) -> void:
	var glass := 0
	var wood := 0
	for i in mini(materials.size(), 120):
		if materials[i] == VoxelMaterials.GLASS:
			glass += 1
		elif materials[i] == VoxelMaterials.WOOD:
			wood += 1
	if glass > 0:
		play("glass", pos, -2.0, 1.0)
		if glass > 3:
			play("glass", pos + Vector3(0.3, 0.2, 0.1), -5.0, 1.22)
			play("glass", pos - Vector3(0.2, 0.1, 0.3), -6.0, 0.86)
	if wood > 0:
		play("wood", pos, -4.0, 0.9)
		if wood > 4:
			play("wood", pos + Vector3(0.2, 0.1, -0.2), -7.0, 1.18)


## The fire crackle loop is on while anything burns.
static func fire_bed(on: bool) -> void:
	if instance == null or not is_instance_valid(instance):
		return
	instance._fire_bed_on(on)


func _fire_bed_on(on: bool) -> void:
	if _fire_on == on:
		return
	_fire_on = on
	var tween := create_tween()
	tween.tween_property(_fire_bed, "volume_db", -14.0 if on else -60.0, 0.9)


## Builds every sound now. Returns how many are ready.
static func prepare_all() -> int:
	for name in NAMES:
		stream(name)
	return _cache.size()


static func stream(name: String) -> AudioStreamWAV:
	if _cache.has(name):
		return _cache[name]
	var wav := _make(name)
	_cache[name] = wav
	return wav


func _play(name: String, pos: Vector3, volume_db: float, pitch: float) -> void:
	if _players.is_empty() or DisplayServer.get_name() == "headless":
		return
	var wanted := name
	if FAR.has(name):
		var camera := get_viewport().get_camera_3d()
		if camera != null and camera.global_position.distance_to(pos) > 30.0:
			wanted = FAR[name]
	var now := Time.get_ticks_msec()
	var gap_ms := int(float(MIN_GAP.get(wanted, 0.02)) * 1000.0)
	if now - int(_last.get(wanted, -100000)) < gap_ms:
		return
	FrameProfiler.enter("audio")
	_last[wanted] = now
	var debris := DEBRIS_NAMES.has(wanted)
	if debris and _hush_tween != null and _hush_tween.is_valid():
		_hush_tween.kill()
	var player := _free_debris_player() if debris else _free_player()
	player.stream = stream(wanted)
	player.global_position = pos
	player.volume_db = volume_db + randf_range(-1.5, 1.5)
	player.pitch_scale = clampf(pitch * randf_range(0.94, 1.07) * pitch_mul, 0.45, 2.0)
	player.play()
	if debris:
		_debris_start[player] = now
	# A close blast also gets a real recording under the generated layers, so it
	# has the grit of a real explosion and never sounds the same twice.
	if (wanted == "rocket" or wanted == "c4" or wanted == "barrel_blast") and not REAL_BLASTS.is_empty():
		var real := _free_player()
		real.stream = REAL_BLASTS[randi() % REAL_BLASTS.size()]
		real.global_position = pos
		real.volume_db = volume_db - 5.0 + randf_range(-1.5, 1.0)
		real.pitch_scale = clampf(pitch * randf_range(0.80, 0.96) * pitch_mul, 0.35, 1.4)
		real.play()
	FrameProfiler.leave()


func _make_player() -> AudioStreamPlayer3D:
	var player := AudioStreamPlayer3D.new()
	player.max_distance = 180.0
	player.unit_size = 20.0
	player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	player.panning_strength = 0.8
	add_child(player)
	return player


func _free_player() -> AudioStreamPlayer3D:
	for player in _players:
		if not player.playing:
			return player
	var player := _players[_next]
	_next = (_next + 1) % _players.size()
	return player


## The hard cap for debris: a free voice first, then the oldest is stopped.
func _free_debris_player() -> AudioStreamPlayer3D:
	var oldest: AudioStreamPlayer3D = null
	var oldest_ms := 1 << 60
	for player in _debris_players:
		if not player.playing:
			return player
		var started := int(_debris_start.get(player, 0))
		if started < oldest_ms:
			oldest_ms = started
			oldest = player
	if oldest != null:
		oldest.stop()
		return oldest
	return _debris_players[0]


## Stops the debris layer: a short fade, then silence. Called when the last
## moving piece has slept, so no rumble runs on after the rubble rests.
static func hush_debris(fade := 0.35) -> void:
	if instance == null or not is_instance_valid(instance):
		return
	instance._hush_now(fade)


func _hush_now(fade: float) -> void:
	if _hush_tween != null and _hush_tween.is_valid():
		_hush_tween.kill()
	_hush_tween = create_tween()
	_hush_tween.set_parallel(true)
	var any := false
	for player in _debris_players:
		if player.playing:
			any = true
			_hush_tween.tween_property(player, "volume_db", -50.0, maxf(fade, 0.05))
	if any:
		_hush_tween.chain().tween_callback(_stop_debris)
	else:
		_hush_tween.kill()


func _stop_debris() -> void:
	for player in _debris_players:
		player.stop()


func debris_voices() -> int:
	var count := 0
	for player in _debris_players:
		if player.playing:
			count += 1
	return count


func _install_limiter() -> void:
	var bus := AudioServer.get_bus_index("Master")
	for i in AudioServer.get_bus_effect_count(bus):
		if AudioServer.get_bus_effect(bus, i) is AudioEffectLimiter:
			return
	var limiter := AudioEffectLimiter.new()
	limiter.ceiling_db = -0.6
	limiter.threshold_db = -4.0
	limiter.soft_clip_db = 1.0
	AudioServer.add_bus_effect(bus, limiter)


# --- sound making ------------------------------------------------------------

static func _make(name: String) -> AudioStreamWAV:
	match name:
		"hammer":
			return _wav(_clank(0.30, 320.0, 1.0))
		"rocket":
			return _wav(_explosion(3.0, 1.0, 1.0, 2.0))
		"rocket_far":
			return _wav(_explosion(3.8, 0.86, 0.15, 3.2))
		"c4":
			return _wav(_explosion(3.4, 0.72, 1.3, 2.8))
		"c4_far":
			return _wav(_explosion(4.2, 0.66, 0.2, 3.6))
		"barrel_blast":
			return _wav(_explosion(2.4, 1.45, 0.8, 1.6))
		"barrel_blast_far":
			return _wav(_explosion(3.2, 1.3, 0.2, 2.6))
		"sonic":
			return _wav(_sonic(0.55))
		"singularity":
			return _wav(_singularity(1.5))
		"singularity_crump":
			return _wav(_thud(46.0, 1.1, 4.5, 260.0, 0.4))
		"torpedo":
			return _wav(_bore(0.30))
		"collapse":
			return _wav(_collapse(1.3))
		"rubble":
			return _wav(_thud(120.0, 0.34, 6.0, 620.0, 0.22))
		"rubble_heavy":
			return _wav(_thud(78.0, 1.30, 3.4, 320.0, 0.5))
		"glass":
			return _wav(_glass(0.55))
		"wood":
			return _wav(_wood(0.34))
		"metal":
			return _wav(_metal(0.9))
		"fire":
			return _wav(_fire(2.8), true)
		"creak":
			return _wav(_creak(0.9))
		"thud":
			return _wav(_thud(95.0, 0.5, 5.0, 480.0, 0.3))
		_:
			return _wav(_wind_loop(6.0), true)


## Four layers: a deep thump, a sharp crack, a noise tail and debris rain that
## lands over the next two seconds. A far blast drops the crack and is duller.
static func _explosion(seconds: float, pitch: float, crack: float, tail: float) -> PackedFloat32Array:
	var out := _buf(seconds)
	_add(out, _tone(0.95, 94.0 * pitch, 30.0 * pitch, 4.2, 1.8), 1.0, 0)
	_add(out, _tone(1.45, 56.0 * pitch, 26.0 * pitch, 2.6, 1.2), 0.55, 0)
	if crack > 0.05:
		_add(out, _noise(0.085, 5200.0, 5.0, true), 0.85 * crack, 0)
		_add(out, _noise(0.45, 1150.0 * pitch, 5.2, false), 0.55 * crack, int(0.004 * RATE))
	_add(out, _noise(minf(tail, seconds - 0.05), 230.0 * pitch, 1.5, false, 0.04), 0.55, int(0.03 * RATE))
	_add(out, _debris_rain(minf(tail * 0.8, seconds - 0.1), 1.0), 0.24, int(0.06 * RATE))
	if crack < 0.3:
		_lowpass(out, 620.0)
	return _normalize(out, 0.92)


static func _thud(hz: float, seconds: float, decay: float, noise_cut: float, grit: float) -> PackedFloat32Array:
	var out := _buf(seconds)
	_add(out, _tone(seconds * 0.92, hz, hz * 0.40, decay, 1.5), 0.95, 0)
	_add(out, _noise(minf(seconds, 0.22), noise_cut, 9.0, false), 0.55, 0)
	_add(out, _noise(minf(seconds, 0.12), 2600.0, 12.0, true), 0.20, 0)
	var clicks := _clicks(seconds * 0.7, int(2.0 + grit * 7.0), grit)
	_add(out, clicks, 0.35, int(0.01 * RATE))
	return _normalize(out, 0.9)


static func _clank(seconds: float, hz: float, bright: float) -> PackedFloat32Array:
	var out := _buf(seconds)
	_add(out, _tone(seconds * 0.8, hz, hz * 0.92, 5.5, 1.0), 0.8, 0)
	_add(out, _tone(seconds * 0.7, hz * 2.47, hz * 2.42, 7.0, 1.0), 0.45 * bright, 0)
	_add(out, _tone(seconds * 0.6, hz * 4.13, hz * 4.05, 9.0, 1.0), 0.25 * bright, 0)
	_add(out, _noise(0.04, 5200.0, 7.0, true), 0.5, 0)
	return _normalize(out, 0.88)


static func _metal(seconds: float) -> PackedFloat32Array:
	var out := _buf(seconds)
	_add(out, _tone(seconds, 1240.0, 1215.0, 5.0, 1.0), 0.7, 0)
	_add(out, _tone(seconds, 2870.0, 2820.0, 7.0, 1.0), 0.35, 0)
	_add(out, _tone(seconds * 0.7, 3950.0, 3880.0, 9.5, 1.0), 0.18, 0)
	_add(out, _noise(0.045, 6200.0, 8.0, true), 0.55, 0)
	return _normalize(out, 0.85)


static func _glass(seconds: float) -> PackedFloat32Array:
	var out := _buf(seconds)
	_add(out, _noise(0.02, 3200.0, 4.0, true), 0.6, 0)
	_add(out, _noise(0.35, 4800.0, 5.0, true), 0.30, int(0.005 * RATE))
	var n := 7
	for i in n:
		var at := int(randf_range(0.0, 0.42 * (1.0 - float(i) / float(n))) * RATE)
		var hz := randf_range(2100.0, 6200.0)
		_add(out, _tone(randf_range(0.06, 0.20), hz, hz * 0.97, 9.0, 1.0), randf_range(0.10, 0.30), at)
	return _normalize(out, 0.9)


static func _wood(seconds: float) -> PackedFloat32Array:
	var out := _buf(seconds)
	_add(out, _noise(0.05, 2200.0, 6.0, true), 0.55, 0)
	_add(out, _noise(0.12, 950.0, 9.0, false), 0.55, 0)
	var n := 6
	for i in n:
		var at := int(randf_range(0.0, 0.22) * RATE)
		var hz := randf_range(160.0, 380.0)
		_add(out, _tone(0.05, hz, hz * 0.6, 11.0, 1.0), randf_range(0.2, 0.45), at)
	return _normalize(out, 0.9)


static func _creak(seconds: float) -> PackedFloat32Array:
	var out := _buf(seconds)
	var phase := 0.0
	for i in out.size():
		var k := float(i) / float(out.size())
		var hz := lerpf(210.0, 84.0, k) * (1.0 + 0.04 * sin(TAU * 7.0 * k))
		phase += TAU * hz / RATE
		out[i] = sin(phase) * sin(PI * minf(1.0, k * 1.2)) * 0.7
	var grain := _noise(seconds, 1400.0, 1.6, false, 0.1)
	for i in out.size():
		out[i] += grain[i] * 0.35
	return _normalize(out, 0.8)


static func _sonic(seconds: float) -> PackedFloat32Array:
	var out := _buf(seconds)
	var low := 0.0
	for i in out.size():
		var k := float(i) / float(out.size())
		low += (randf_range(-1.0, 1.0) - low) * lerpf(0.05, 0.5, k)
		out[i] = low * sin(PI * k) * 1.6
	return _normalize(out, 0.85)


static func _collapse(seconds: float) -> PackedFloat32Array:
	var out := _buf(seconds)
	var low := 0.0
	var n := out.size()
	for i in n:
		var k := float(i) / float(n)
		low += (randf_range(-1.0, 1.0) - low) * 0.03
		out[i] = (low * 3.2 + sin(TAU * 36.0 * float(i) / RATE) * 0.12) * minf(1.0, k * 3.0)
	# Thuds inside the rumble, so it reads as pieces, not a synth drone.
	var at := 0.15
	while at < seconds - 0.4:
		_add(out, _thud(90.0, 0.3, 7.0, 420.0, 0.1), randf_range(0.15, 0.4), int(at * RATE))
		at += randf_range(0.10, 0.45)
	for i in n:
		var k := float(i) / float(n)
		out[i] *= minf(1.0, k * 6.0) * pow(1.0 - k, 0.9)
	return _normalize(out, 0.95)


## Small ticks that fall off with age, like gravel coming back down.
static func _debris_rain(seconds: float, density: float) -> PackedFloat32Array:
	var out := _buf(seconds)
	var at := 0.05
	while at < seconds - 0.03:
		var n := int(randf_range(0.008, 0.03) * RATE)
		var start := int(at * RATE)
		var gain := randf_range(0.15, 0.6) * pow(1.0 - at / seconds, 0.8)
		for i in n:
			if start + i < out.size():
				out[start + i] += randf_range(-1.0, 1.0) * gain * (1.0 - float(i) / float(n))
		at += randf_range(0.012, 0.10) / density
	return out


static func _clicks(seconds: float, count: int, harsh: float) -> PackedFloat32Array:
	var out := _buf(seconds)
	for i in count:
		var start := int(randf_range(0.0, maxf(0.01, seconds - 0.03)) * RATE)
		var n := int(randf_range(0.008, 0.025) * RATE)
		for k in n:
			if start + k < out.size():
				out[start + k] += randf_range(-1.0, 1.0) * (1.0 - float(k) / float(n)) * (0.4 + harsh)
	return out


static func _fire(seconds: float) -> PackedFloat32Array:
	var out := _buf(seconds)
	var low := 0.0
	for i in out.size():
		var k := float(i) / float(out.size())
		low += (randf_range(-1.0, 1.0) - low) * 0.06
		out[i] = low * 0.7
	var at := 0.0
	while at < seconds - 0.05:
		var start := int(at * RATE)
		var n := int(randf_range(0.003, 0.014) * RATE)
		var gain := randf_range(0.2, 0.9)
		for i in n:
			if start + i < out.size():
				out[start + i] += randf_range(-1.0, 1.0) * gain * (1.0 - float(i) / float(n))
		at += randf_range(0.03, 0.16)
	return _seamless(_normalize(out, 0.8))


static func _wind_loop(seconds: float) -> PackedFloat32Array:
	var out := _buf(seconds)
	var low := 0.0
	for i in out.size():
		var t := float(i) / RATE
		low += (randf_range(-1.0, 1.0) - low) * 0.012
		var swell := 0.55 + 0.45 * sin(TAU * t / seconds)
		out[i] = low * 3.4 * swell
	return _seamless(_normalize(out, 0.7))


## A dark surge that falls in pitch as the well pulls. No crack, no fire.
static func _singularity(seconds: float) -> PackedFloat32Array:
	var out := _buf(seconds)
	var phase := 0.0
	var low := 0.0
	var n := out.size()
	for i in n:
		var k := float(i) / float(n)
		phase += TAU * lerpf(72.0, 31.0, k) / RATE
		low += (randf_range(-1.0, 1.0) - low) * 0.025
		var env := sin(PI * minf(1.0, k * 1.4)) * pow(1.0 - k, 0.5)
		out[i] = (sin(phase) * 0.55 + low * 0.9) * env
	for i in n:
		out[i] *= 1.0 + 0.15 * sin(TAU * 3.0 * float(i) / RATE)
	return _normalize(out, 0.86)


## A short drill grind for the tunnel torpedo.
static func _bore(seconds: float) -> PackedFloat32Array:
	var out := _buf(seconds)
	_add(out, _noise(seconds, 340.0, 2.5, false), 0.8, 0)
	_add(out, _tone(seconds, 86.0, 64.0, 3.0, 1.0), 0.5, 0)
	_add(out, _noise(0.04, 2800.0, 8.0, true), 0.25, 0)
	return _normalize(out, 0.8)


# --- building blocks ---------------------------------------------------------

static func _buf(seconds: float) -> PackedFloat32Array:
	var b := PackedFloat32Array()
	b.resize(maxi(1, int(seconds * RATE)))
	b.fill(0.0)
	return b


static func _add(dst: PackedFloat32Array, src: PackedFloat32Array, gain: float, offset: int) -> void:
	var n := dst.size()
	for i in src.size():
		var at := offset + i
		if at >= n:
			break
		if at >= 0:
			dst[at] += src[i] * gain


static func _tone(seconds: float, f0: float, f1: float, decay: float, curve := 1.0) -> PackedFloat32Array:
	var b := _buf(seconds)
	var phase := 0.0
	var n := b.size()
	for i in n:
		var k := float(i) / float(n)
		var hz := lerpf(f0, f1, pow(k, curve))
		phase += TAU * hz / RATE
		b[i] = sin(phase) * exp(-decay * k)
	return b


static func _noise(seconds: float, cutoff: float, decay: float, high := false, attack := 0.0) -> PackedFloat32Array:
	var b := _buf(seconds)
	var n := b.size()
	for i in n:
		b[i] = randf_range(-1.0, 1.0)
	if high:
		_highpass(b, cutoff)
	else:
		_lowpass(b, cutoff)
	for i in n:
		var k := float(i) / float(n)
		var env := exp(-decay * k)
		if attack > 0.0:
			env *= minf(1.0, k / attack)
		b[i] *= env
	return b


static func _lowpass(b: PackedFloat32Array, hz: float) -> void:
	var a := exp(-TAU * clampf(hz, 20.0, RATE * 0.45) / RATE)
	var y := 0.0
	for i in b.size():
		y = (1.0 - a) * b[i] + a * y
		b[i] = y


static func _highpass(b: PackedFloat32Array, hz: float) -> void:
	var a := exp(-TAU * clampf(hz, 20.0, RATE * 0.45) / RATE)
	var y := 0.0
	var prev := 0.0
	for i in b.size():
		var x: float = b[i]
		y = a * (y + x - prev)
		prev = x
		b[i] = y


static func _normalize(b: PackedFloat32Array, peak := 0.9) -> PackedFloat32Array:
	var top := 0.0001
	for value in b:
		top = maxf(top, absf(value))
	var gain := peak / top
	for i in b.size():
		b[i] = clampf(b[i] * gain, -1.0, 1.0)
	return b


## Crossfades the tail into the head, so a loop has no click.
static func _seamless(b: PackedFloat32Array) -> PackedFloat32Array:
	var fade := int(0.25 * RATE)
	var n := b.size()
	if n < fade * 2:
		return b
	for i in fade:
		var w := float(i) / float(fade)
		b[i] = b[i] * w + b[n - fade + i] * (1.0 - w)
	b.resize(n - fade)
	return b


static func _wav(samples: PackedFloat32Array, loop := false) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	wav.data = data
	if loop:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = samples.size()
	return wav
