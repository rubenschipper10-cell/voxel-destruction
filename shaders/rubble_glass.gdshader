shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, blend_mix, depth_draw_opaque;

// Piece 22 broken glass material. Same MultiMesh instance data as rubble, but
// drawn with alpha blending: light clear body, bright chipped edges, a strong
// grazing rim and light cracks, so glass on the ground reads as glass.

uniform sampler2DArray mat_tex : filter_linear_mipmap, repeat_enable;
uniform float detail = 1.0;
const float STILL_AGE_SECONDS = 10.0;
uniform float game_time = 0.0;

varying vec3 local_pos;
varying vec3 local_nrm;
varying vec3 world_n;
varying vec3 inst_col;
varying float mat_code;
varying vec4 piece_state;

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
	local_nrm = NORMAL;
	inst_col = COLOR.rgb;
	mat_code = COLOR.a * 64.0;
	piece_state = INSTANCE_CUSTOM;
	world_n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float dust = float((int(floor(mat_code + 0.5)) >> 3) & 7) / 7.0;
	float scorch = clamp(piece_state.x, 0.0, 1.0);
	float char_ch = clamp(piece_state.y, 0.0, 1.0);
	float still = 0.0;
	if (piece_state.z >= 0.0) {
		still = clamp((game_time - piece_state.z) / STILL_AGE_SECONDS, 0.0, 1.0);
	}

	// Triplanar texture sample in the piece's own space.
	vec3 an = abs(normalize(local_nrm));
	vec3 w = pow(an, vec3(4.0));
	w /= max(w.x + w.y + w.z, 0.0001);
	vec3 p = local_pos + vec3(0.13, 0.27, 0.41);
	vec3 tex = texture(mat_tex, vec3(p.zy, 4.0)).rgb * w.x
		+ texture(mat_tex, vec3(p.xz, 4.0)).rgb * w.y
		+ texture(mat_tex, vec3(p.xy, 4.0)).rgb * w.z;

	float n1 = value_noise(p * 9.0);
	if (detail >= 1.0) {
		n1 = n1 * 0.62 + value_noise(p * 19.0) * 0.38;
	}
	// Light clear body instead of the brown look that came from multiplying
	// the instance tint by a dark texture.
	vec3 light_body = vec3(0.62, 0.80, 0.88) * (0.90 + 0.18 * n1);
	vec3 base = mix(light_body, inst_col * tex, 0.12);

	// Bright chipped borders along the broken slab edges.
	vec3 ap = abs(local_pos);
	float amax = max(ap.x, max(ap.y, ap.z));
	float amin = min(ap.x, min(ap.y, ap.z));
	float amid = ap.x + ap.y + ap.z - amax - amin;
	float edge = 0.5 - amid;
	float chip = smoothstep(0.055, 0.008, edge + (n1 - 0.5) * 0.045);
	vec3 chip_col = vec3(0.78, 0.91, 0.97);
	base = mix(base, chip_col * (0.92 + 0.10 * n1), chip * 0.42);

	// A little dust and soot stays so fresh shards sit in the scene.
	float top = clamp(world_n.y * 0.5 + 0.5, 0.0, 1.0);
	float dust_look = clamp(dust * (0.25 + 0.75 * top) * 0.55, 0.0, 0.36);
	base = mix(base, vec3(0.66, 0.70, 0.70), dust_look * 0.45);
	base = mix(base, base * vec3(0.55, 0.50, 0.45), scorch * 0.26);
	base = mix(base, base * vec3(0.42, 0.40, 0.38), clamp(char_ch * 1.20, 0.0, 1.0) * 0.45);
	if (still > 0.001) {
		base *= mix(1.0, 0.84, still * (0.55 + 0.45 * n1));
	}

	// Light crack lines on shards that carried a crack.
	float crack_lv = clamp(piece_state.w, 0.0, 1.0);
	float crack = 0.0;
	if (crack_lv > 0.01) {
		vec2 cr_uv;
		if (ap.y >= ap.x && ap.y >= ap.z) {
			cr_uv = local_pos.xz;
		} else if (ap.x >= ap.z) {
			cr_uv = vec2(local_pos.z, local_pos.y);
		} else {
			cr_uv = local_pos.xy;
		}
		float cwarp = value_noise(vec3(cr_uv * 1.7, 10.5));
		float cline = abs(fract((cr_uv.y + (cwarp - 0.5) * 0.42) * 2.2) - 0.5);
		crack = smoothstep(0.070, 0.018, cline) * clamp(crack_lv, 0.0, 1.0);
		base = mix(base, vec3(0.86, 0.95, 1.0), crack * 0.30);
	}

	// Strong grazing rim: bright glass edges.
	float ndv = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	float rim = pow(1.0 - ndv, 2.4);
	base = mix(base, vec3(0.80, 0.94, 1.0), rim * 0.34);

	ALBEDO = base;
	ROUGHNESS = mix(0.06, 0.42, clamp(dust_look + scorch * 0.20, 0.0, 1.0));
	METALLIC = 0.0;
	SPECULAR = 0.9;
	// Some transparency in the body, more opacity at chipped edges, rim and
	// cracks, so the ground and neighbouring shards show through the middle.
	float solid = clamp(max(max(chip * 0.55, rim * 0.58), crack * 0.42) + dust_look * 0.35, 0.0, 1.0);
	ALPHA = clamp(mix(0.28, 0.78, solid) * (0.92 + 0.08 * n1), 0.0, 0.88);
	EMISSION = vec3(0.62, 0.88, 1.0) * (rim * 0.26 + chip * 0.10 + crack * 0.14);
}
