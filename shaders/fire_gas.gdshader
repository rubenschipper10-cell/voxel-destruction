shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

// Piece 17: wispy fire gas for the fireball lobes. Instead of a solid ball,
// the sphere carries a broken noise shell: soft uneven edges, stretched
// stringy tongues and open holes that let the hot core and the background
// show through. Colour stays in the deep orange/red range, never white.

uniform sampler2D noise_tex : filter_linear, repeat_enable;
uniform sampler2D depth_tex : hint_depth_texture, filter_linear;
uniform vec3 gas_color : source_color = vec3(1.0, 0.42, 0.10);
uniform float gas_alpha = 0.72;
uniform float seed = 0.0;
uniform float softness = 0.55;
uniform float heat = 1.0;

varying vec3 local_pos;

void vertex() {
	local_pos = VERTEX;
}

void fragment() {
	vec3 p = normalize(local_pos);
	// Longitude/latitude mapping keeps the noise continuous around the lobe.
	float lon = atan(p.z, p.x) / TAU;
	float lat = asin(clamp(p.y, -1.0, 1.0)) / PI;
	vec2 uv = vec2(lon * 2.0, lat * 2.0);
	vec2 drift = vec2(seed * 0.37, seed * 0.23);
	float n1 = texture(noise_tex, uv * 1.20 + drift + vec2(TIME * 0.035, -TIME * 0.045)).r;
	float n2 = texture(noise_tex, uv * vec2(2.6, 1.3) - drift + vec2(-TIME * 0.055, TIME * 0.030)).r;
	// Stretched along the fall line: these read as vertical tongues and wisps.
	float tongue = texture(noise_tex, uv * vec2(4.2, 0.72) + drift * 0.6 + vec2(TIME * 0.045, TIME * 0.055)).r;
	// Ridged stretched noise makes long filaments/tongues, while the smooth
	// layers carve open holes between them; the mean sits near the threshold,
	// so roughly half the shell is see-through at any moment.
	float strand = 1.0 - smoothstep(0.04, 0.36, abs(tongue - 0.5) * 2.0);
	float wisps = 1.0 - smoothstep(0.08, 0.46, abs(n2 - 0.5) * 2.0);
	float body_field = n1 * 0.42 + wisps * 0.22 + strand * 0.58;
	float body = smoothstep(0.46, 0.72, body_field);
	float holes = smoothstep(0.34, 0.56, n1 * 0.55 + n2 * 0.45);
	float silhouette = smoothstep(0.08, 0.60, abs(dot(normalize(NORMAL), normalize(VIEW))));
	float edge = mix(0.20, 1.0, silhouette);
	float scene_raw = texture(depth_tex, SCREEN_UV).r;
	vec4 scene_pos = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, scene_raw, 1.0);
	scene_pos.xyz /= scene_pos.w;
	float fade = smoothstep(0.0, softness, -scene_pos.z - (-VERTEX.z));
	float alpha = body * mix(0.16, 1.0, holes) * edge * fade * gas_alpha;

	// Darker body, hot filaments and a slightly hotter face toward the centre.
	float hot = clamp(body_field * 1.15 - 0.28, 0.0, 1.0);
	vec3 col = mix(gas_color * 0.48, gas_color * 1.28, hot);
	col = mix(col, gas_color * 1.70, smoothstep(0.45, 0.90, strand) * 0.50);
	col *= heat * (0.80 + n1 * 0.35);
	ALBEDO = col;
	ALPHA = alpha;
}
