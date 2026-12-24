shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

// One piece of burning gas. Soft round body, eroded and lobed by noise so the
// edge breaks up and the silhouette stays uneven, and depth faded so it does
// not cut into walls. COLOR comes from the particle colour ramp: white hot to
// yellow, orange, dark red, then ash. Each piece turns its own noise field, so
// the blobs churn instead of sitting still.

uniform sampler2D noise_tex : filter_linear, repeat_enable;
uniform sampler2D depth_tex : hint_depth_texture, filter_linear;
uniform vec3 base_color : source_color = vec3(1.0, 0.30, 0.05);
uniform float base_alpha = 0.7;
uniform bool billboard = true;
uniform float erode = 0.55;
uniform float softness = 0.55;
uniform float heat = 1.0;
uniform float alpha = 1.0;
// Piece 7: burning-cell flames switch these on. Blast fire leaves them at 0
// and keeps its approved look.
uniform float core_boost = 0.0;
uniform float age_tint = 0.0;

varying vec3 particle_center;
varying float life_frac;

vec2 rot2(vec2 p, float a) {
	float c = cos(a);
	float s = sin(a);
	return vec2(p.x * c - p.y * s, p.x * s + p.y * c);
}

void vertex() {
	particle_center = MODEL_MATRIX[3].xyz;
	life_frac = clamp(INSTANCE_CUSTOM.y, 0.0, 1.0);
	if (billboard) {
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
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	// A continuous phase from the piece's world position: no fract/sin hash, so
	// spin, lobes and noise turn smoothly as the particle drifts instead of
	// jumping to a new seed every frame.
	float ph = dot(particle_center.xz, vec2(0.37, 0.71)) + particle_center.y * 0.11;
	float spin = 0.34 + 0.34 * (0.5 + 0.5 * sin(ph * 1.3));
	float ang = TIME * spin + ph;
	vec2 ruv = rot2(UV - 0.5, ang) + 0.5;
	vec2 drift = vec2(ph * 0.17, ph * 0.11);
	float n = texture(noise_tex, ruv * 1.6 + drift + vec2(TIME * 0.05, -TIME * 0.04)).r;
	float n2 = texture(noise_tex, ruv * 3.1 - drift * 0.7 - vec2(TIME * 0.08, TIME * 0.05)).r;

	// Uneven lobes that turn with the piece: never a clean round ball.
	float lobes = 0.78 + 0.22 * sin(atan(p.y, p.x) * 3.0 + ph + TIME * 0.9);
	float rn = r / max(lobes, 0.45);
	float disc = 1.0 - smoothstep(0.22, 1.0, rn);
	float cut = mix(1.0 - erode, 1.0, n * 0.72 + n2 * 0.28);
	float body = smoothstep(0.0, 0.18, cut - rn) * disc;

	// Linearise the scene depth here: the built-ins are only in scope in
	// fragment(), not in a helper function.
	float scene_raw = texture(depth_tex, SCREEN_UV).r;
	vec4 scene_pos = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, scene_raw, 1.0);
	scene_pos.xyz /= scene_pos.w;
	float fade = smoothstep(0.0, softness, -scene_pos.z - (-VERTEX.z));
	float a = body * fade * base_alpha * alpha;

	// Every piece takes its colour from the particle ramp, so the whole body
	// cools white to yellow to deep orange to dark red. The centre of each
	// blob stays a little hotter than its rim.
	// Piece 15: no white-yellow centre mix; keep the heat orange at every age.
	vec3 col = base_color * mix(1.12, 0.62, smoothstep(0.08, 0.94, rn));
	float luma = dot(base_color, vec3(0.30, 0.55, 0.15));
	col = mix(col, vec3(1.0, 0.72, 0.36) * luma, 0.012 * (1.0 - smoothstep(0.0, 0.38, rn)));
	col *= heat * (0.80 + n * 0.42);

	// Piece 7: burning-cell flames. A tight yellow-white core sits inside the
	// orange body; the outer rim and the oldest particles turn clear orange
	// and deep orange-red, so the tips read against the core.
	if (core_boost > 0.0) {
		float young = 1.0 - smoothstep(0.30, 0.95, life_frac) * age_tint;
		float core = exp(-rn * rn * 4.6) * young;
		vec3 hot_col = vec3(1.0, 0.93, 0.62);
		vec3 body_col = vec3(1.0, 0.50, 0.10);
		vec3 tip_col = vec3(0.96, 0.27, 0.035);
		vec3 grad = mix(body_col, tip_col, smoothstep(0.30, 0.95, life_frac));
		grad = mix(grad, hot_col * 1.20, clamp(core * 0.95, 0.0, 1.0));
		grad = mix(grad, tip_col * 0.92, smoothstep(0.56, 0.95, rn) * 0.75);
		col = mix(col, grad * heat * (0.86 + n * 0.34), core_boost);
		col += hot_col * core * core_boost * (0.34 + n * 0.20);
		a *= mix(1.0, 1.18, (1.0 - smoothstep(0.10, 0.70, rn)) * core_boost);
	}
	ALBEDO = col;
	ALPHA = clamp(a, 0.0, 1.0);
}
