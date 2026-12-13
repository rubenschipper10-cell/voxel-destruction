shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;

// One piece of burning gas. Soft round body, eroded by noise so the edge
// breaks up as it burns, and depth faded so it does not cut into walls.
// COLOR comes from the particle colour ramp: white hot to dark red.

uniform sampler2D noise_tex : filter_linear, repeat_enable;
uniform sampler2D depth_tex : hint_depth_texture, filter_linear;
uniform float erode = 0.55;
uniform float softness = 0.55;
uniform float heat = 1.0;
uniform float alpha = 1.0;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float n = texture(noise_tex, UV * 1.6 + vec2(TIME * 0.06, -TIME * 0.04)).r;
	float n2 = texture(noise_tex, UV * 3.1 - vec2(TIME * 0.09, TIME * 0.05)).r;

	// The body is a soft disc; the noise eats into the rim.
	float disc = 1.0 - smoothstep(0.25, 1.0, r);
	float cut = mix(1.0 - erode, 1.0, n * 0.75 + n2 * 0.25);
	float body = smoothstep(0.0, 0.18, cut - r) * disc;

	// Linearise the scene depth here: the built-ins are only in scope in
	// fragment(), not in a helper function.
	float scene_raw = texture(depth_tex, SCREEN_UV).r;
	vec4 scene_pos = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, scene_raw, 1.0);
	scene_pos.xyz /= scene_pos.w;
	float fade = smoothstep(0.0, softness, -scene_pos.z - (-VERTEX.z));
	float a = body * fade * COLOR.a * alpha;

	// Every piece takes its colour from the particle ramp, so the whole body
	// cools white to yellow to deep orange to dark red. No fixed white core
	// that would keep it looking hot after the ramp has gone dark.
	vec3 col = COLOR.rgb * mix(1.30, 0.70, smoothstep(0.10, 0.95, r));
	col *= heat * (0.80 + n * 0.40);
	ALBEDO = col;
	ALPHA = a;
}
