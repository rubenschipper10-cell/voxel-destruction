shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Street prop surface (piece 8). One shader for painted car metal, barrels,
// tanks, lamp posts and wooden planks/crates. Damage lives in shader uniforms
// on the real prop mesh, so nothing floats or needs a decal:
//   dent       0..1 real hit dent with a bright torn raw metal patch
//   scorch     0..1 soot from the blast side (scorch_dir points at the blast)
//   char_stage 0 clean, 1 brown burnt wood, 2 black charcoal wood

uniform vec4 base_color : source_color = vec4(0.5, 0.5, 0.5, 1.0);
uniform float base_metallic = 0.15;
uniform float base_roughness = 0.55;
uniform float wood = 0.0;
uniform float scorch = 0.0;
uniform vec3 scorch_dir = vec3(0.0, 0.0, 1.0);
uniform float dent = 0.0;
uniform vec3 dent_center = vec3(0.0);
uniform float dent_radius = 0.5;
uniform vec3 dent_dir = vec3(0.0, 0.0, 1.0);
uniform float char_stage = 0.0;

varying vec3 local_pos;
varying vec3 local_nrm;
varying vec3 world_pos;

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
	local_pos = VERTEX;
	local_nrm = normalize(NORMAL);
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 base = base_color.rgb;
	vec3 ln = normalize(local_nrm);
	float coarse = value_noise(local_pos * 2.6 + vec3(3.0, 7.0, 5.0));
	float fine = value_noise(local_pos * 11.0 + vec3(1.0));
	float rough = base_roughness;
	float metallic = base_metallic;
	float emit = 0.0;
	vec3 emit_col = base;

	// Weathered first pass: paint/pigment and wood grain variation.
	base *= mix(0.88, 1.07, coarse);
	base *= mix(0.94, 1.04, fine);
	if (wood > 0.5) {
		// Wood grain runs along the long local axis, with faint dark knots.
		float g1 = 0.5 + 0.5 * sin(local_pos.y * 24.0 + coarse * 5.0 + local_pos.x * 6.0);
		float g2 = value_noise(vec3(local_pos.x * 3.0, local_pos.y * 22.0, local_pos.z * 3.0));
		base *= mix(0.78, 1.08, g1 * 0.55 + g2 * 0.45);
		rough = 0.86;
		metallic = 0.0;
	}

	// Dented metal: a raw bright patch with creases where the skin buckled.
	if (dent > 0.001) {
		float dd = length(local_pos - dent_center);
		float dm = smoothstep(dent_radius, dent_radius * 0.12, dd) * dent;
		float ring = smoothstep(0.55, 0.15, abs(fract(dd * 7.5 + coarse * 0.6) - 0.5));
		vec3 raw_metal = vec3(0.78, 0.80, 0.83) * (0.86 + 0.26 * fine);
		vec3 crease = base * 0.42;
		base = mix(base, mix(crease, raw_metal, smoothstep(0.25, 0.75, ring)), dm * 0.88);
		rough = mix(rough, 0.24, dm * 0.85);
		metallic = mix(metallic, 1.0, dm * 0.90);
		emit += dm * 0.06;
		emit_col = raw_metal;
	}

	// Blast scorch: soft irregular soot, strongest on the side facing the blast.
	if (scorch > 0.001) {
		vec3 sd = normalize(scorch_dir);
		float facing = clamp(dot(ln, sd) * 0.5 + 0.5, 0.0, 1.0);
		float sn = value_noise(local_pos * 5.5 + vec3(21.0, 4.0, 13.0)) * 0.65
			+ value_noise(local_pos * 12.0 + vec3(2.0)) * 0.35;
		float sa = clamp(scorch * (0.30 + 0.95 * facing) * (0.45 + 0.95 * sn), 0.0, 1.0);
		sa = smoothstep(0.06, 0.86, sa);
		vec3 soot = base * vec3(0.24, 0.22, 0.20) + vec3(0.012, 0.010, 0.008);
		base = mix(base, soot, sa * 0.90);
		rough = mix(rough, 0.97, sa * 0.75);
		metallic *= 1.0 - sa * 0.65;
	}

	// Fire char on wood: brown, then black charcoal with pale ash cracks.
	if (char_stage > 0.01 && wood > 0.5) {
		vec3 grain = base;
		float gv = 0.85 + 0.30 * fine;
		vec3 brown = mix(grain * vec3(0.58, 0.40, 0.27), vec3(0.20, 0.12, 0.06), 0.38) * gv;
		vec3 black = vec3(0.042, 0.038, 0.035) * (0.62 + 0.60 * fine);
		float cleft = smoothstep(0.075, 0.015, abs(value_noise(local_pos * 9.0 + vec3(3.0, 1.0, 8.0)) - 0.5));
		black += vec3(0.15, 0.13, 0.11) * cleft * 0.60;
		vec3 char_col = char_stage < 1.5 ? brown : black;
		float cm = char_stage < 1.5 ? clamp((char_stage - 0.5) * 1.6, 0.0, 1.0) : clamp(0.72 + (char_stage - 1.0) * 0.28, 0.0, 1.0);
		base = mix(base, char_col, cm);
		rough = mix(rough, 0.98, cm);
		metallic = mix(metallic, 0.0, cm);
		emit = 0.0;
	}

	ALBEDO = clamp(base, 0.0, 1.0);
	ROUGHNESS = clamp(rough, 0.03, 1.0);
	METALLIC = clamp(metallic, 0.0, 1.0);
	SPECULAR = 0.5;
	EMISSION = emit_col * emit;
}
