shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

// Thin wobbling sheet that warps the screen behind it, to read as heat haze.

uniform sampler2D screen_texture : hint_screen_texture, filter_linear;
uniform float strength = 0.9;
uniform vec3 tint : source_color = vec3(1.0, 0.62, 0.35);

void fragment() {
	vec2 uv = SCREEN_UV;
	float wobble = sin(uv.y * 70.0 + TIME * 4.0) * 0.5 + sin(uv.x * 40.0 - TIME * 2.7) * 0.5;
	vec2 offset = vec2(wobble, abs(wobble) * 0.6) * 0.0016 * strength;
	vec3 behind = texture(screen_texture, uv + offset).rgb;
	ALBEDO = mix(behind, tint, 0.08);
	ALPHA = 0.92;
}
