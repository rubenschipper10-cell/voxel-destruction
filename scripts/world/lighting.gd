extends Node3D

## Evening lighting with real bounce light (SDFGI), sky reflections (SSR),
## light shafts in thin haze, a strong sky and a warm low sun.

const SUN_COLOR := Color(1.0, 0.70, 0.44)
const SKY_TOP := Color(0.11, 0.23, 0.47, 1.0)
const SKY_HORIZON := Color(1.0, 0.60, 0.34, 1.0)
const SKY_GROUND := Color(0.14, 0.12, 0.11, 1.0)
const AMBIENT := Color(0.26, 0.37, 0.56, 1.0)

var _env: Environment
var _sun: DirectionalLight3D


func _ready() -> void:
	add_to_group("lighting")
	_setup_environment()
	_setup_sun()
	GameSettings.ensure_loaded()
	apply_preset(GameSettings.preset)


## Switches GI, reflections, shadows, SSAO, glow, haze and dust quality.
func apply_preset(index: int) -> void:
	if _env == null:
		return
	var p := clampi(index, 0, 3)

	_env.sdfgi_enabled = p >= 1
	_env.sdfgi_cascades = 4 if p == 1 else (6 if p == 2 else 8)
	_env.sdfgi_min_cell_size = 0.4 if p == 1 else (0.25 if p == 2 else 0.15)
	_env.sdfgi_energy = 1.15
	_env.sdfgi_bounce_feedback = 0.7
	_env.sdfgi_use_occlusion = p >= 2
	_env.sdfgi_read_sky_light = true
	_env.sdfgi_max_distance = 80.0 if p == 1 else (130.0 if p == 2 else 170.0)
	_env.sdfgi_normal_bias = 1.1
	_env.sdfgi_probe_bias = 1.1

	# Reflections option: off removes screen-space reflections and the sky
	# reflected light (the mirror sheen on wet road, glass and metal).
	_env.ssr_enabled = p >= 2 and GameSettings.reflections
	_env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY if GameSettings.reflections else Environment.REFLECTION_SOURCE_DISABLED
	_env.ssr_max_steps = 32 if p == 2 else 64
	_env.ssr_fade_in = 0.15
	_env.ssr_fade_out = 2.0
	_env.ssr_depth_tolerance = 0.25

	_env.ssao_enabled = p >= 1
	_env.ssao_radius = 1.2 if p <= 2 else 1.6
	_env.ssao_intensity = 2.0 if p <= 2 else 2.4

	_env.glow_enabled = true
	_env.glow_intensity = 0.42 + 0.08 * float(p)

	_env.volumetric_fog_enabled = p >= 1
	_env.volumetric_fog_density = 0.016 if p == 1 else (0.011 if p == 2 else 0.008)
	_env.fog_enabled = true
	_env.fog_density = 0.005 if p <= 1 else 0.0035

	if _sun != null:
		_sun.shadow_enabled = true
		_sun.directional_shadow_max_distance = 100.0 if p == 0 else (140.0 if p == 1 else 180.0)
		_sun.light_volumetric_fog_energy = 1.2 + 0.2 * float(p)

	var shadow_size: int = [1024, 2048, 4096, 4096][p]
	RenderingServer.directional_shadow_atlas_set_size(shadow_size, false)
	BlastFX.quality = p


func _setup_environment() -> void:
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = SKY_TOP
	sky_material.sky_horizon_color = SKY_HORIZON
	sky_material.sky_curve = 0.24
	sky_material.ground_horizon_color = SKY_HORIZON
	sky_material.ground_bottom_color = SKY_GROUND
	sky_material.ground_curve = 0.05
	sky_material.sun_angle_max = 9.0
	sky_material.sun_curve = 0.06

	var sky := Sky.new()
	sky.sky_material = sky_material
	sky.radiance_size = Sky.RADIANCE_SIZE_256

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.background_energy_multiplier = 1.0

	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.9
	env.ambient_light_color = AMBIENT
	env.ambient_light_energy = 0.7
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY

	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.0
	env.tonemap_white = 6.0

	# Contact shadows between voxels.
	env.ssao_enabled = true
	env.ssao_radius = 1.2
	env.ssao_intensity = 2.0
	env.ssao_power = 1.6
	env.ssao_detail = 0.6
	env.ssao_light_affect = 0.25

	# Glow for the sun, windows, fire and explosions.
	env.glow_enabled = true
	env.glow_intensity = 0.45
	env.glow_bloom = 0.06
	env.glow_hdr_threshold = 1.15
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	env.set_glow_level(1, 0.6)
	env.set_glow_level(2, 0.5)
	env.set_glow_level(3, 0.4)
	env.set_glow_level(4, 0.25)

	# Evening haze and sun shafts.
	env.fog_enabled = true
	env.fog_light_color = Color(0.80, 0.68, 0.58)
	env.fog_light_energy = 0.7
	env.fog_sun_scatter = 0.45
	env.fog_density = 0.004
	env.fog_aerial_perspective = 0.6
	env.fog_sky_affect = 0.45

	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.012
	env.volumetric_fog_albedo = Color(0.90, 0.86, 0.82)
	env.volumetric_fog_anisotropy = 0.55
	env.volumetric_fog_length = 160.0
	env.volumetric_fog_ambient_inject = 0.35
	env.volumetric_fog_gi_inject = 0.6

	env.adjustment_enabled = true
	env.adjustment_contrast = 1.07
	env.adjustment_saturation = 1.08
	env.adjustment_brightness = 1.0

	_env = env
	var world_env := WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	world_env.environment = env
	add_child(world_env)


func _setup_sun() -> void:
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.light_color = SUN_COLOR
	sun.light_energy = 2.1
	sun.light_angular_distance = 0.5
	sun.light_volumetric_fog_energy = 1.6
	sun.shadow_enabled = true
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.2
	sun.shadow_blur = 1.6
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 140.0
	sun.directional_shadow_split_1 = 0.06
	sun.directional_shadow_split_2 = 0.18
	sun.directional_shadow_split_3 = 0.45
	sun.directional_shadow_blend_splits = true
	sun.rotation_degrees = Vector3(-13.0, 118.0, 0.0)
	add_child(sun)
	_sun = sun
