shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_disabled, specular_schlick_ggx;

// Prop glass panes (piece 8): car windows and lamp light panes.
// Unbroken: dark tinted glass with a grazing rim highlight, plus warm lamp
// glow when glow > 0. Broken: bright fracture web and missing shards (holes
// cut out of the real pane mesh), with raw bright glass edges. Scorched panes
// pick up soot on the blast side like the prop body.

uniform vec4 tint : source_color = vec4(0.16, 0.24, 0.30, 1.0);
uniform float glow = 0.0;
uniform float broken = 0.0;
uniform float scorch = 0.0;
uniform vec3 scorch_dir = vec3(0.0, 0.0, 1.0);

varying vec3 local_pos;
varying vec3 local_nrm;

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
}

void fragment() {
	vec3 p = local_pos;
	float ndv = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	float rim = pow(1.0 - ndv, 3.0);
	vec3 base = tint.rgb;
	// Use the two largest local axes so cracks run on the pane face.
	vec2 u2 = abs(local_nrm.x) > 0.6 ? p.zy : (abs(local_nrm.y) > 0.6 ? p.xz : p.xy);
	vec3 seed = vec3(3.0, 7.0, 11.0) + tint.rgb * 5.0;
	float grain = value_noise(vec3(u2 * 23.0, 1.0 + seed.x));

	float scorch_a = 0.0;
	if (scorch > 0.001) {
		float facing = clamp(dot(normalize(local_nrm), normalize(scorch_dir)) * 0.5 + 0.5, 0.0, 1.0);
		float sn = value_noise(vec3(u2 * 5.0, seed.y));
		scorch_a = smoothstep(0.08, 0.85, clamp(scorch * (0.35 + 0.9 * facing) * (0.45 + 0.9 * sn), 0.0, 1.0));
	}

	vec3 albedo = base * (0.72 + 0.20 * grain);
	float alpha = 0.62;
	float rough = 0.06;
	float metal = 0.10;
	vec3 emission = base * glow * 2.2 * (0.85 + 0.15 * grain);

	if (broken > 0.05) {
		// Cracks radiate from a fixed impact point on the pane (the corner
		// nearest the hit side in local space) with a warped web.
		vec2 hp = u2 * 8.5 + vec2(4.7, 2.3);
		vec2 warp = vec2(value_noise(vec3(u2 * 9.0, seed.x)), value_noise(vec3(u2 * 9.0 + 5.0, seed.z))) - 0.5;
		float r = length(u2 * 6.0 + warp * 0.5);
		float spokes = abs(fract(atan(u2.y + warp.y, u2.x + warp.x) / 6.2831853 * 9.0 + r * 0.35) - 0.5);
		float ring = abs(fract(r * 2.4 + warp.x * 0.5) - 0.5);
		float web = max(smoothstep(0.085, 0.015, spokes), smoothstep(0.070, 0.012, ring));
		float shard = value_noise(vec3(floor(hp * 1.6 + warp * 2.0), seed.z));
		float shard_edge = smoothstep(0.03, 0.12, abs(fract(hp.x + shard * 1.4) - 0.5))
			* smoothstep(0.03, 0.12, abs(fract(hp.y + shard * 1.1) - 0.5));
		web = max(web, (1.0 - shard_edge) * 0.75);
		float hole = smoothstep(0.58, 0.42, shard) * step(0.5, broken);
		// Ragged missing shards appear as broken progresses, never whole blank.
		if (broken > 0.75 && hole > 0.75 && web < 0.45) {
			discard;
		}
		vec3 glass_edge = vec3(0.86, 0.94, 1.0) * (0.80 + 0.28 * grain);
		albedo = mix(base * 0.55, glass_edge, web * 0.85);
		alpha = mix(0.30, 0.88, web);
		rough = mix(0.05, 0.18, web);
		metal = 0.15;
		emission = vec3(0.70, 0.88, 1.0) * web * 0.28 * broken;
		emission += base * glow * (1.0 - broken) * 1.2;
	}

	if (scorch_a > 0.001) {
		albedo = mix(albedo, albedo * vec3(0.26, 0.24, 0.22) + vec3(0.010, 0.009, 0.008), scorch_a * 0.88);
		rough = mix(rough, 0.85, scorch_a * 0.7);
		emission *= 1.0 - scorch_a * 0.8;
		alpha = max(alpha, 0.55);
	}

	// Glass edges catch light at grazing angles.
	albedo = mix(albedo, vec3(0.74, 0.92, 1.0), rim * 0.32);
	emission += vec3(0.55, 0.82, 1.0) * rim * 0.40;

	ALBEDO = clamp(albedo, 0.0, 1.0);
	ALPHA = clamp(alpha, 0.0, 1.0);
	ROUGHNESS = clamp(rough, 0.03, 1.0);
	METALLIC = clamp(metal, 0.0, 1.0);
	SPECULAR = 0.85;
	EMISSION = emission;
}
