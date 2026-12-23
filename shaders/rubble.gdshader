shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Piece rubble and heap shader (piece 7).
// MultiMesh COLOR.rgb is the per-piece colour variation (slight tint, scale
// with the material base, lighter for dusty collapse slabs). COLOR.a holds 6
// bits (64 steps): material id in bits 0-2 and a quantized dust film (0..7)
// in bits 3-5. That lets loose pieces and the merged heap share one material
// and still draw every material, dust film, dark undersides, chipped borders
// and glass rim light.

uniform sampler2DArray mat_tex : filter_linear_mipmap, repeat_enable;
// 0 LOW, 1 MEDIUM, 2 HIGH, 3 ULTRA (set by DebrisManager). Scales the grain,
// chip border width and dust film detail; the base variation and dark
// undersides stay on every preset.
uniform float detail = 1.0;
// Seconds clock for rubble that has lain still (piece 8). Instance custom data:
//   x = blast scorch 0..1, y = char 0..1 (0.5 brown, 1.0 black charcoal),
//   z = time the piece came to rest (negative while it is still moving).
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

float mat_rough(int id) {
	if (id == 1) { return 0.90; }
	if (id == 2) { return 0.95; }
	if (id == 3) { return 0.80; }
	if (id == 4) { return 0.48; }
	if (id == 5) { return 0.42; }
	return 0.95;
}

float mat_metal(int id) {
	if (id == 5) { return 0.55; }
	return 0.0;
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
	int code = int(floor(mat_code + 0.5));
	int mat = clamp(code & 7, 1, 6);
	float dust = float((code >> 3) & 7) / 7.0;
	float scorch = clamp(piece_state.x, 0.0, 1.0);
	float char_ch = clamp(piece_state.y, 0.0, 1.0);
	float still = 0.0;
	if (piece_state.z >= 0.0) {
		still = clamp((game_time - piece_state.z) / STILL_AGE_SECONDS, 0.0, 1.0);
	}

	// Triplanar brightness sample in the piece's own space, so the material
	// pattern turns with the piece.
	vec3 an = abs(normalize(local_nrm));
	vec3 w = pow(an, vec3(4.0));
	w /= max(w.x + w.y + w.z, 0.0001);
	vec3 p = local_pos + vec3(0.13, 0.27, 0.41);
	vec3 tex = texture(mat_tex, vec3(p.zy, float(mat))).rgb * w.x
		+ texture(mat_tex, vec3(p.xz, float(mat))).rgb * w.y
		+ texture(mat_tex, vec3(p.xy, float(mat))).rgb * w.z;

	vec3 base = inst_col * tex;
	float detail_n = clamp(detail / 3.0, 0.0, 1.0);
	float n1 = value_noise(p * 9.0);
	if (detail >= 1.0) {
		n1 = n1 * 0.62 + value_noise(p * 19.0) * 0.38;
	}
	float n2 = value_noise(p * 3.1 + vec3(7.0, 2.0, 5.0));
	// Piece 24: broken metal is a dark warm bronze/steel, clearly darker and
	// warmer than pale blue glass under the orange sun. Warm edge highlights
	// keep the bent strips readable in shade and against dark smoke. Opaque
	// heap glass stays pale frosted; nearest shards use the clear glass shader
	// through the fixed transparent budget.
	if (mat == 5) {
		vec3 steel = vec3(0.20, 0.145, 0.095) * (0.82 + 0.30 * n1);
		base = mix(base, steel, 0.88);
	} else if (mat == 4) {
		vec3 frost = vec3(0.63, 0.75, 0.81) * (0.84 + 0.24 * n1);
		base = mix(base, frost, 0.80);
	}

	// Chipped edges on the broken slab borders: bright raw material along the
	// thin border, broken up so no two pieces share a clean outline. Measure
	// only the two in-plane axes (the median of the three absolute local
	// coordinates), so the face centre stays clean and the border chips.
	vec3 ap = abs(local_pos);
	float amax = max(ap.x, max(ap.y, ap.z));
	float amin = min(ap.x, min(ap.y, ap.z));
	float amid = ap.x + ap.y + ap.z - amax - amin;
	float edge = 0.5 - amid;
	float chip = smoothstep(mix(0.075, 0.12, detail_n), 0.01, edge + (n1 - 0.5) * mix(0.025, 0.07, detail_n));
	vec3 chip_col = vec3(0.72, 0.70, 0.66);
	if (mat == 2) {
		chip_col = vec3(0.70, 0.36, 0.28);
	} else if (mat == 3) {
		chip_col = vec3(0.72, 0.58, 0.38);
	} else if (mat == 4) {
		chip_col = vec3(0.78, 0.92, 1.0);
	} else if (mat == 5) {
		chip_col = vec3(0.56, 0.39, 0.22);
	} else if (mat == 6) {
		chip_col = vec3(0.30, 0.29, 0.27);
	}
	base = mix(base, chip_col * (0.90 + 0.20 * n1), chip * mix(0.40, 0.62, detail_n));

	// Darker undersides where a piece rests on or touches another piece.
	float under = 1.0 - smoothstep(-0.65, 0.12, world_n.y);
	base *= mix(1.0, 0.52, under);

	// Dust film on slabs near a collapse: pale film strongest on top faces.
	float top = clamp(world_n.y * 0.5 + 0.5, 0.0, 1.0);
	float dust_look = clamp(dust * mix(0.86, 1.0, detail_n) * (0.25 + 0.75 * top) * (0.50 + 0.65 * n2), 0.0, 0.80);
	base = mix(base, vec3(0.63, 0.61, 0.57) * (0.90 + 0.20 * n1), dust_look);

	// Rubble that has lain still darkens and looks older/dustier, so a heap
	// never reads as only clean fresh pieces. Fresh pieces have negative z.
	if (still > 0.001) {
		base *= mix(1.0, 0.66, still * (0.58 + 0.42 * n2));
		float old_dust = clamp(still * (0.10 + 0.16 * top) * (0.55 + 0.55 * n2), 0.0, 0.24);
		base = mix(base, vec3(0.46, 0.44, 0.40) * (0.85 + 0.25 * n1), old_dust);
	}

	// Blast scorch on loose pieces near a blast: soft irregular soot.
	if (scorch > 0.001) {
		float sn = value_noise(p * 5.2 + vec3(19.0, 3.0, 11.0));
		float sa = clamp(scorch * 1.12 * (0.38 + 0.92 * sn), 0.0, 1.0);
		sa = smoothstep(0.06, 0.86, sa);
		base = mix(base, base * vec3(0.25, 0.23, 0.21) + vec3(0.012, 0.010, 0.008), sa * 0.86);
	}

	// Char on loose pieces in a fire: brown first, then black charcoal.
	float char_amt = 0.0;
	if (char_ch > 0.01) {
		char_amt = clamp(char_ch * 1.35, 0.0, 1.0);
		vec3 brown = mix(base * vec3(0.58, 0.40, 0.27), vec3(0.20, 0.12, 0.06), 0.36);
		vec3 black = vec3(0.040, 0.037, 0.035) * (0.62 + 0.62 * n1);
		float cleft = smoothstep(0.075, 0.015, abs(value_noise(p * 8.5 + vec3(3.0, 1.0, 8.0)) - 0.5));
		black += vec3(0.15, 0.13, 0.11) * cleft * 0.55;
		vec3 ccol = mix(brown, black, smoothstep(0.42, 0.92, char_ch));
		base = mix(base, ccol, char_amt * 0.92);
	}

	// Piece 20: a broken face that carried a crack keeps the same crack look
	// as the standing cell shader. Drawn after dust and scorch so it stays read.
	float crack_lv = clamp(piece_state.w, 0.0, 1.0);
	if (crack_lv > 0.01) {
		vec3 cap = abs(local_pos);
		vec2 cr_uv;
		if (ap.y >= ap.x && ap.y >= ap.z) {
			cr_uv = local_pos.xz;
		} else if (ap.x >= ap.z) {
			cr_uv = vec2(local_pos.z, local_pos.y);
		} else {
			cr_uv = local_pos.xy;
		}
		float cf = 2.4;
		if (mat == 1) { cf = 2.1; }
		else if (mat == 2) { cf = 4.0; }
		else if (mat == 3) { cf = 5.0; }
		else if (mat == 4) { cf = 3.0; }
		else if (mat == 5) { cf = 3.2; }
		float cwarp = value_noise(vec3(cr_uv * 1.9, 7.3 + float(mat)));
		float cline = abs(fract((cr_uv.y + (cwarp - 0.5) * 0.42) * cf) - 0.5);
		float caw = crack_lv >= 0.75 ? 0.105 : 0.080;
		float ca = smoothstep(caw, 0.020, cline);
		float cb = 0.0;
		if (crack_lv >= 0.75) {
			float cwarp2 = value_noise(vec3(cr_uv * 2.6 + vec2(4.7, 9.1), 2.9 + float(mat)));
			float cline2 = abs(fract((cr_uv.x * 0.72 + cr_uv.y * 0.92 + (cwarp2 - 0.5) * 0.55) * cf * 1.25) - 0.5);
			cb = smoothstep(0.070, 0.016, cline2);
		}
		float cm = clamp(max(ca * 0.78, cb), 0.0, 1.0);
		if (mat == 4) {
			base = mix(base, vec3(0.86, 0.96, 1.0), cm * 0.75);
		} else if (mat == 5) {
			base *= 1.0 - cm * 0.55;
			base += vec3(0.24, 0.165, 0.095) * smoothstep(0.12, 0.07, cline) * cm * 0.45;
		} else {
			base *= 1.0 - cm * 0.80;
			base += vec3(0.11, 0.10, 0.09) * smoothstep(0.12, 0.06, cline) * cm * 0.35;
			base *= mix(1.0, 0.93, crack_lv);
		}
	}

	// Glass edges catch the light at grazing angles. Metal gets a bright
	// grazing rim and chipped-edge highlight so the bent strip shape reads.
	float rim = 0.0;
	float metal_rim = 0.0;
	float ndv = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	if (mat == 4) {
		rim = pow(1.0 - ndv, 3.0);
		base = mix(base, vec3(0.78, 0.94, 1.0), rim * 0.34);
	} else if (mat == 5) {
		metal_rim = pow(1.0 - ndv, 2.2);
		float metal_edge = smoothstep(0.10, 0.02, edge + (n1 - 0.5) * 0.05);
		base = mix(base, vec3(0.74, 0.46, 0.21), clamp(metal_rim * 0.30 + metal_edge * 0.20, 0.0, 0.46));
	}

	float rough = mat_rough(mat);
	float metallic = mat_metal(mat);
	rough = mix(rough, 0.97, dust_look * 0.80);
	metallic *= 1.0 - dust_look * 0.70;
	rough = mix(rough, 1.0, under * 0.25);
	rough = mix(rough, 0.98, char_amt * 0.90);
	metallic *= 1.0 - char_amt * 0.90;
	rough = clamp(rough + still * 0.08, 0.0, 1.0);

	ALBEDO = base;
	ROUGHNESS = clamp(rough, 0.03, 1.0);
	METALLIC = clamp(metallic, 0.0, 1.0);
	SPECULAR = mat == 4 ? 0.85 : 0.5;
	vec3 emit = vec3(0.0);
	if (mat == 4) {
		emit = vec3(0.55, 0.82, 1.0) * (rim * 0.45 + 0.06);
	} else if (mat == 5) {
		float metal_edge = smoothstep(0.10, 0.02, edge + (n1 - 0.5) * 0.05);
		emit = vec3(0.56, 0.32, 0.13) * (metal_rim * 0.20 + metal_edge * 0.16) * (1.0 - char_amt * 0.85);
	}
	EMISSION = emit;
}
