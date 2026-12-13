shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

// Thick smoke and dust. Several soft layers at different depths with a noise
// edge, a darker underside and a warm top from the fire below. COLOR carries
// the particle colour and alpha. Depth fade keeps the cloud off hard walls.

uniform sampler2D noise_tex : filter_linear, repeat_enable;
uniform sampler2D depth_tex : hint_depth_texture, filter_linear;
uniform float softness = 2.4;
uniform float erode = 0.42;
uniform float warm = 0.22;
uniform vec3 warm_col : source_color = vec3(1.0, 0.55, 0.22);
uniform float density = 1.0;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float n = texture(noise_tex, UV * 1.25 + vec2(TIME * 0.018, -TIME * 0.010)).r;
	float n2 = texture(noise_tex, UV * 2.4 + vec2(-TIME * 0.032, TIME * 0.02)).r;

	float disc = 1.0 - smoothstep(0.15, 1.0, r);
	float cut = mix(1.0 - erode, 1.0, n * 0.8 + n2 * 0.2);
	float body = smoothstep(0.0, 0.22, cut - r) * disc;

	// The underside sits in shadow, the top catches the blast light.
	float shade = clamp(UV.y * 0.9 + 0.12, 0.0, 1.0);
	vec3 col = COLOR.rgb * mix(0.42, 1.10, shade);
	col = mix(col, warm_col, warm * (1.0 - shade) * 0.5);
	col *= 0.75 + n * 0.4;

	float scene_raw = texture(depth_tex, SCREEN_UV).r;
	vec4 scene_pos = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, scene_raw, 1.0);
	scene_pos.xyz /= scene_pos.w;
	float fade = smoothstep(0.0, softness, -scene_pos.z - (-VERTEX.z));
	ALBEDO = col;
	ALPHA = clamp(body * fade * COLOR.a * density, 0.0, 1.0);
}
