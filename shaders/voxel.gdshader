shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Per-instance data comes from the MultiMesh:
//   COLOR           = material colour with a small per-cell brightness variation.
//                     The alpha carries two things: the material id in the low
//                     bits, and +8 when the cell sits next to a fresh break.
//   INSTANCE_CUSTOM = (roughness, metallic, wetness, emission strength)
//
// The material texture array holds one brightness map per material. It is
// sampled once per pixel with the dominant axis of the face, so a wall shows
// the pattern at world scale and every material keeps its own look.

uniform sampler2DArray mat_tex : filter_linear_mipmap, repeat_enable;

varying vec3 cell_albedo;
varying vec4 cell_params;
varying vec3 world_pos;
varying vec3 world_nrm;
varying float cell_code;

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float value_noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float n000 = hash13(i);
	float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
	float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
	float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
	float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
	float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
	float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
	float n111 = hash13(i + vec3(1.0, 1.0, 1.0));
	return mix(
		mix(mix(n000, n100, f.x), mix(n010, n110, f.x), f.y),
		mix(mix(n001, n101, f.x), mix(n011, n111, f.x), f.y),
		f.z);
}

void vertex() {
	cell_albedo = COLOR.rgb;
	cell_params = INSTANCE_CUSTOM;
	cell_code = COLOR.a * 16.0;
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_nrm = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
}

void fragment() {
	vec3 base = cell_albedo;
	int mat_id = int(cell_code + 0.5) & 7;
	bool raw = cell_code >= 8.0;

	// One sample, on the face's dominant axis. Walls use (across, up) so brick
	// courses and wood grain run level; roofs and floors use (x, z).
	vec3 n = abs(normalize(world_nrm + vec3(0.0, 0.0001, 0.0)));
	vec2 uv;
	if (n.y >= n.x && n.y >= n.z) {
		uv = world_pos.xz;
	} else if (n.x >= n.z) {
		uv = vec2(world_pos.z, world_pos.y);
	} else {
		uv = vec2(world_pos.x, world_pos.y);
	}
	vec3 tex = texture(mat_tex, vec3(uv, float(mat_id))).rgb;
	base *= tex;

	// Two scales of wear on top of the material: fine grain and larger blotches.
	float fine = value_noise(world_pos * 9.0);
	float blotch = value_noise(world_pos * 1.7 + vec3(11.0, 3.0, 7.0));
	float wear = mix(fine, blotch, 0.45);
	base *= mix(0.90, 1.06, wear);

	// Darker edges on every 0.5 m cell, like worn corners.
	vec3 cell_uv = fract(world_pos * 2.0);
	float edge = min(min(cell_uv.x, 1.0 - cell_uv.x), min(cell_uv.y, 1.0 - cell_uv.y));
	edge = min(edge, min(cell_uv.z, 1.0 - cell_uv.z));
	float edge_ao = smoothstep(0.0, 0.055, edge);

	// Grime that collects near the ground.
	float grime = smoothstep(1.7, 0.0, world_pos.y) * 0.45;

	// Wet patches and puddles, strongest on the road (high wetness).
	float wet = cell_params.z;
	float puddle = smoothstep(0.42, 0.62, value_noise(world_pos * 0.5 + vec3(3.0, 7.0, 1.0)));
	float wetness = clamp(max(puddle, smoothstep(1.0, 0.1, world_pos.y)) * wet, 0.0, 1.0);

	base *= mix(0.72, 1.0, edge_ao);
	base = mix(base, base * vec3(0.36, 0.34, 0.30), grime);
	// A face that a break just exposed is raw: a little darker, and dirty in
	// the grain. It makes the inside of a new hole read as broken stone.
	if (raw) {
		base = mix(base, base * vec3(0.66, 0.62, 0.55), 0.55);
	}
	base = mix(base, base * 0.52, wetness);

	ALBEDO = base;
	float rough = clamp(cell_params.x, 0.03, 1.0);
	ROUGHNESS = clamp(mix(rough * mix(0.85, 1.12, fine), 0.05, wetness), 0.03, 1.0);
	METALLIC = clamp(cell_params.y + wetness * 0.6, 0.0, 1.0);
	SPECULAR = 0.5;
	EMISSION = base * cell_params.w;
}
