shader_type canvas_item;

// Film grade: a little contrast, a vignette and fine grain. Drawn under the HUD.

uniform sampler2D screen_texture : hint_screen_texture, filter_linear;
uniform float vignette_strength = 0.5;
uniform float grain_amount = 0.032;
uniform float saturation = 1.07;
uniform float contrast = 1.04;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void fragment() {
	vec3 color = texture(screen_texture, SCREEN_UV).rgb;

	// Filmic grade.
	float luma = dot(color, vec3(0.299, 0.587, 0.114));
	color = mix(vec3(luma), color, saturation);
	color = (color - 0.5) * contrast + 0.5;

	// Warm lift in the shadows, cool the highlights a little.
	color += vec3(0.012, 0.004, -0.006) * (1.0 - smoothstep(0.0, 0.5, luma));

	// Vignette.
	vec2 uv = SCREEN_UV - 0.5;
	float radius = length(uv * vec2(1.0, 0.85));
	float vig = smoothstep(0.78, 0.25, radius);
	color *= mix(1.0, vig, vignette_strength);

	// Fine grain.
	float grain = hash12(SCREEN_UV * vec2(1920.0, 1080.0) + fract(TIME) * 100.0);
	color += (grain - 0.5) * grain_amount;

	COLOR = vec4(color, 1.0);
}
