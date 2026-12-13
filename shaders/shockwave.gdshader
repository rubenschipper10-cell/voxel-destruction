shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

// Shockwave sheet: a camera facing quad that copies the screen behind it and
// pushes the pixels out along a ring, so a blast really bends what is behind
// it. The node scale grows, the ring stays at a fixed radius of the quad.

uniform sampler2D screen_texture : hint_screen_texture, filter_linear;
uniform float strength = 0.05;
uniform float ring_radius = 0.84;
uniform float ring_width = 0.13;
uniform float alpha = 0.9;
uniform float glow = 0.25;
uniform vec3 tint : source_color = vec3(1.0, 0.82, 0.62);

void vertex() {
	// Billboard, but keep the world scale of the node.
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
	vec2 dir = p / max(r, 0.0001);

	// A soft band that peaks on ring_radius and leaves the corners clear.
	float band = 1.0 - smoothstep(0.0, ring_width, abs(r - ring_radius));
	band *= 1.0 - smoothstep(0.90, 1.0, r);
	band *= smoothstep(0.0, 0.12, r);

	vec2 push = dir * band * strength;
	float fringe = 0.02 * band + 0.004;

	vec3 behind;
	behind.r = texture(screen_texture, SCREEN_UV + push * (1.0 + fringe)).r;
	behind.g = texture(screen_texture, SCREEN_UV + push).g;
	behind.b = texture(screen_texture, SCREEN_UV + push * (1.0 - fringe)).b;

	ALBEDO = behind + tint * glow * band;
	ALPHA = clamp(band * alpha, 0.0, 1.0);
}
