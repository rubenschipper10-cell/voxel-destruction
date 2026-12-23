shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

// Piece 17: a soft, uneven light halo card behind/around the dark smoke heart.
// It reads as the light warm-grey outer rim of the cloud on every preset and
// is not covered by the smoke body or the embers because it draws last with a
// hollow centre and a wobbly, broken band.

uniform sampler2D noise_tex : filter_linear, repeat_enable;
uniform vec3 halo_color : source_color = vec3(0.58, 0.55, 0.50);
uniform float alpha = 0.0;
uniform float seed = 0.0;
uniform float ring_radius = 0.76;
uniform float ring_width = 0.17;

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]
	);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(
		vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
		vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0),
		vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
		vec4(0.0, 0.0, 0.0, 1.0)
	);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float ang = atan(p.y, p.x) / TAU;
	float wob = (texture(noise_tex, vec2(ang * 2.4 + seed, 0.37)).r - 0.5) * 0.22;
	float band = 1.0 - smoothstep(ring_width * 0.35, ring_width, abs(r - ring_radius - wob));
	float n = texture(noise_tex, p * 0.85 + vec2(seed * 0.7, seed * 0.3) + vec2(TIME * 0.012, TIME * 0.020)).r;
	float breakup = smoothstep(0.26, 0.58, n * 0.75 + texture(noise_tex, p * 1.7 - vec2(seed, TIME * 0.03)).r * 0.45);
	float a = band * mix(0.35, 1.0, breakup) * alpha;
	ALBEDO = halo_color * (0.86 + 0.26 * n);
	ALPHA = a;
}
