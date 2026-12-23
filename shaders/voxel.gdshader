shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Per-instance data comes from the MultiMesh:
//   COLOR           = material colour with a small per-cell brightness variation.
//                     The alpha holds 6 bits (64 steps): material id in bits 0-2,
//                     +8 when the cell sits next to a fresh break, and the crack
//                     level (0..2) in bits 4-5.
//   INSTANCE_CUSTOM = (raw break time, scorch 0..1, extra road wetness 0..1,
//                     dust film 0..1 + 4 * char stage)
//
// The material texture array holds one brightness map per material. It is
// sampled once per pixel with the dominant axis of the face, so a wall shows
// the pattern at world scale and every material keeps its own look.
//
// Piece 7 damage look: fresh break faces, cracks on the real cracked cells,
// soft blast scorch, char, collapse dust, wet road patches and glass edges are
// all drawn here from the cell state. There are no decals and no extra nodes.

uniform sampler2DArray mat_tex : filter_linear_mipmap, repeat_enable;
uniform float game_time = 0.0;
uniform float detail = 1.0;

varying vec3 cell_albedo;
varying vec4 cell_state;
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

float mat_rough(int id) {
	if (id == 1) { return 0.90; }
	if (id == 2) { return 0.95; }
	if (id == 3) { return 0.80; }
	if (id == 4) { return 0.06; }
	if (id == 5) { return 0.32; }
	return 0.95;
}

float mat_metal(int id) {
	if (id == 5) { return 0.90; }
	return 0.0;
}

float mat_wet(int id) {
	if (id == 1) { return 0.30; }
	if (id == 2) { return 0.15; }
	if (id == 3) { return 0.22; }
	if (id == 4) { return 0.0; }
	if (id == 5) { return 0.18; }
	return 1.0;
}

float mat_emit(int id) {
	if (id == 4) { return 0.10; }
	return 0.0;
}

float crack_freq(int id) {
	if (id == 1) { return 2.1; }
	if (id == 2) { return 4.0; }
	if (id == 3) { return 5.0; }
	if (id == 4) { return 3.0; }
	if (id == 5) { return 3.2; }
	return 2.4;
}

void vertex() {
	cell_albedo = COLOR.rgb;
	cell_state = INSTANCE_CUSTOM;
	cell_code = COLOR.a * 64.0;
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_nrm = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
}

void fragment() {
	vec3 base = cell_albedo;
	int code = int(floor(cell_code + 0.5));
	int mat_id = clamp(code & 7, 1, 6);
	int crack = (code >> 4) & 3;

	// Raw detail is packed into x: floor(time * 2) * 64 + 6-bit face mask.
	int raw_pack = int(max(cell_state.x, 0.0) + 0.5);
	int raw_mask = raw_pack & 63;
	float raw_time = float(raw_pack >> 6) * 0.5;
	float detail_n = clamp(detail / 3.0, 0.0, 1.0);

	float scorch = clamp(cell_state.y, 0.0, 1.0);
	float wet_extra = clamp(cell_state.z, 0.0, 1.0);
	float stage_f = floor(cell_state.w / 4.0 + 0.01);
	int char_stage = int(clamp(stage_f, 0.0, 2.0));
	float dust_amt = clamp(cell_state.w - stage_f * 4.0, 0.0, 1.0);

	// One sample, on the face's dominant axis. Walls use (across, up) so brick
	// courses and wood grain run level; roofs and floors use (x, z).
	vec3 wn = normalize(world_nrm + vec3(0.0, 0.0001, 0.0));
	vec3 an = abs(wn);
	vec2 uv;
	if (an.y >= an.x && an.y >= an.z) {
		uv = world_pos.xz;
	} else if (an.x >= an.z) {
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

	base *= mix(0.72, 1.0, edge_ao);
	base = mix(base, base * vec3(0.36, 0.34, 0.30), grime);

	float grain = value_noise(world_pos * 17.0);
	float coarse = value_noise(world_pos * 4.5 + vec3(5.0));
	// In-face border distance: covers only the two axes in the face plane,
	// so chipped borders and crumbled corners stay at the cell edges.
	vec2 face_uv = fract(uv * 2.0);
	float face_edge = min(min(face_uv.x, 1.0 - face_uv.x), min(face_uv.y, 1.0 - face_uv.y));
	float chip = smoothstep(0.10, 0.0, face_edge + (coarse - 0.5) * mix(0.03, 0.06, detail_n));
	// Which cube face is this fragment on? Bit order matches VoxelWorld.NEIGHBOURS:
	// 0 +X, 1 -X, 2 +Y, 3 -Y, 4 +Z, 5 -Z. Raw material shows only on faces
	// that point into a removed cell; the weathered outside stays weathered.
	vec3 fwn = normalize(world_nrm);
	int face_dir = 5;
	if (fwn.x > 0.6) {
		face_dir = 0;
	} else if (fwn.x < -0.6) {
		face_dir = 1;
	} else if (fwn.y > 0.6) {
		face_dir = 2;
	} else if (fwn.y < -0.6) {
		face_dir = 3;
	} else if (fwn.z > 0.6) {
		face_dir = 4;
	}
	bool raw = (raw_mask & (1 << face_dir)) != 0;
	float raw_age = max(game_time - raw_time, 0.0);
	float raw_fresh = mix(0.62, 1.0, exp(-raw_age / 8.0));
	float settle = 1.0 - exp(-raw_age / 10.0);
	float raw_strength = 0.86 * raw_fresh * mix(0.88, 1.0, detail_n);

	float raw_rough = 0.90;
	float raw_metal = 0.0;
	float raw_glow = 0.0;

	// Fresh break faces (piece 7). Every material shows its raw inner face,
	// clearly different from the weathered outside. Dust settles over the first
	// seconds, so the raw look fades slightly but never disappears.
	if (raw) {
		vec3 rc = vec3(0.70);
		if (mat_id == 1) {
			// Concrete: pale grey granular.
			rc = vec3(0.80, 0.79, 0.76) * (0.86 + 0.30 * grain);
			rc += vec3(0.07) * chip;
			raw_rough = 0.98;
		} else if (mat_id == 2) {
			// Brick: raw red with pale mortar ends along the broken border.
			vec3 red = vec3(0.66, 0.21, 0.14) * (0.84 + 0.28 * grain);
			float seam = min(fract(uv.y * 4.0 + coarse * 0.25), 1.0 - fract(uv.y * 4.0 + coarse * 0.25));
			float mortar = max(chip, smoothstep(0.10, 0.025, seam) * 0.55);
			rc = mix(red, vec3(0.75, 0.71, 0.65) * (0.84 + 0.26 * grain), mortar * 0.84);
			rc += vec3(0.04) * chip;
			raw_rough = 0.96;
		} else if (mat_id == 3) {
			// Wood: pale splintered grain.
			float streak = 0.5 + 0.5 * sin(uv.y * 52.0 + coarse * 6.0 + uv.x * 3.0);
			rc = mix(vec3(0.60, 0.45, 0.27), vec3(0.86, 0.72, 0.48), streak) * (0.88 + 0.20 * grain);
			rc += vec3(0.08, 0.07, 0.05) * chip;
			raw_rough = 0.88;
		} else if (mat_id == 4) {
			// Glass: bright broken edge.
			rc = vec3(0.66, 0.86, 0.97) * (0.84 + 0.32 * grain);
			raw_glow = 0.65;
			raw_rough = 0.05;
		} else if (mat_id == 5) {
			// Metal: bright torn edge with fine scratches.
			float scratch = 0.5 + 0.5 * sin((uv.x + uv.y) * 110.0 + coarse * 5.0);
			rc = mix(vec3(0.70, 0.74, 0.78), vec3(0.99, 1.0, 1.0), clamp(0.35 + 0.45 * grain + 0.25 * scratch, 0.0, 1.0));
			rc += vec3(0.10) * chip;
			raw_metal = 1.0;
			raw_rough = 0.20;
		} else {
			// Asphalt: black bitumen with pale stone aggregate.
			float stone = step(0.78, grain) + step(0.64, grain) * 0.45;
			rc = vec3(0.065, 0.062, 0.060) + vec3(0.46, 0.43, 0.39) * stone * (0.70 + 0.50 * coarse);
			raw_rough = 0.96;
		}
		// Dust settles into the raw face: slightly paler and softer.
		rc = mix(rc, rc * 0.88 + vec3(0.055, 0.050, 0.044), settle * 0.35);
		base = mix(base, rc, raw_strength);
		base *= mix(0.86, 1.0, smoothstep(0.0, 0.055, face_edge));
	}

	// Blast scorch: soft irregular soot that stays after the smoke is gone.
	if (scorch > 0.001) {
		float sn = value_noise(world_pos * 1.35 + vec3(21.0, 4.0, 13.0));
		if (detail >= 1.5) {
			sn = sn * 0.62 + value_noise(world_pos * 4.1 + vec3(2.0)) * 0.38;
		}
		float sa = clamp(scorch * 1.15 * (0.35 + 1.05 * sn), 0.0, 1.0);
		sa = smoothstep(0.08, 0.88, sa);
		vec3 soot = base * vec3(0.25, 0.22, 0.19) + vec3(0.012, 0.010, 0.008);
		base = mix(base, soot, sa * 0.88);
	}

	// Fire char: stage 1 brown, stage 2 black charcoal with ragged corners.
	if (char_stage == 1) {
		vec3 brown = mix(base * vec3(0.60, 0.40, 0.26), vec3(0.20, 0.12, 0.06), 0.35);
		base = mix(base, brown, 0.78);
	} else if (char_stage >= 2) {
		float cgrain = value_noise(world_pos * 11.0);
		float cleft = 0.0;
		if (detail >= 1.5) {
			cleft = smoothstep(0.075, 0.015, abs(value_noise(world_pos * 7.0 + vec3(3.0, 1.0, 8.0)) - 0.5));
		}
		vec3 black = vec3(0.040, 0.037, 0.035) * (0.65 + 0.55 * cgrain);
		black += vec3(0.085, 0.062, 0.045) * cleft * 0.55;
		base = mix(base, black, 0.94);
		if (face_edge < 0.035 + 0.06 * coarse && grain > 0.48) {
			discard;
		}
	}

	// Collapse dust film: pale film strongest on upward faces.
	float dust_look = 0.0;
	if (dust_amt > 0.001) {
		float topness = clamp(wn.y * 0.5 + 0.5, 0.0, 1.0);
		float dn = value_noise(world_pos * 2.4 + vec3(13.0, 2.0, 5.0));
		dust_look = clamp(dust_amt * (0.28 + 0.72 * topness) * (0.50 + 0.65 * dn), 0.0, 0.78);
		vec3 dcol = vec3(0.63, 0.61, 0.57) * (0.88 + 0.22 * grain);
		base = mix(base, dcol, dust_look);
	}

	// Cracks on the remaining surface. They are drawn from world position and
	// only on cells that really carry damage, so crack fronts grow across the
	// real cracked cells and the cracks stay after the rubble lands. Drawn
	// after scorch, char and dust so soot never hides them; the pale lip keeps
	// them readable on a dark scorched rim.
	if (crack > 0) {
		float cf = crack_freq(mat_id);
		float warp = value_noise(vec3(uv * 1.9, 7.3 + float(mat_id)));
		float line_a = abs(fract((uv.y + (warp - 0.5) * 0.42) * cf) - 0.5);
		float ca_w = crack >= 2 ? 0.105 : 0.080;
		float ca = smoothstep(ca_w, 0.020, line_a);
		float cb = 0.0;
		if (crack >= 2 && detail >= 1.0) {
			float warp2 = value_noise(vec3(uv * 2.6 + vec2(4.7, 9.1), 2.9 + float(mat_id)));
			float line_b = abs(fract((uv.x * 0.72 + uv.y * 0.92 + (warp2 - 0.5) * 0.55) * cf * 1.25) - 0.5);
			cb = smoothstep(0.070, 0.016, line_b);
		}
		float cc = 0.0;
		if (crack >= 2 && detail >= 2.5) {
			float line_c = abs(fract((uv.x * 1.7 - uv.y * 0.35 + (warp - 0.5) * 0.8) * cf * 0.8) - 0.5);
			cc = smoothstep(0.040, 0.012, line_c) * 0.55;
		}
		float cm = clamp(max(max(ca * 0.78, cb), cc), 0.0, 1.0);
		if (mat_id == 4) {
			// Glass cracks show as bright web lines.
			base = mix(base, vec3(0.86, 0.96, 1.0), cm * 0.75);
			raw_glow = max(raw_glow, cm * 0.85);
		} else if (mat_id == 5) {
			// Metal: dark crease with a torn bright lip.
			base *= 1.0 - cm * 0.55;
			base += vec3(0.18, 0.20, 0.22) * smoothstep(0.12, 0.07, line_a) * cm * 0.45;
		} else {
			base *= 1.0 - cm * 0.80;
			base += vec3(0.11, 0.10, 0.09) * smoothstep(0.12, 0.06, line_a) * cm * 0.35;
			base *= mix(1.0, 0.93, float(crack) * 0.5);
		}
	}

	// Wet patches and puddles, strongest on the road (high wetness). A blast
	// on the road adds wet_extra, so nearby asphalt turns dark and glossy.
	float base_wet = mat_wet(mat_id);
	float puddle = smoothstep(0.42, 0.62, value_noise(world_pos * 0.5 + vec3(3.0, 7.0, 1.0)));
	float ground_wet = smoothstep(1.0, 0.1, world_pos.y);
	float wetness = clamp(max(puddle, ground_wet) * base_wet + wet_extra * (0.72 + 0.28 * puddle), 0.0, 1.0);
	base = mix(base, base * 0.52, wetness);

	float rough = mat_rough(mat_id);
	float metallic = mat_metal(mat_id);
	float emit_base = mat_emit(mat_id);
	if (raw) {
		rough = mix(rough, raw_rough, raw_strength);
		metallic = mix(metallic, raw_metal, raw_strength);
	}
	if (char_stage >= 2) {
		rough = mix(rough, 1.0, 0.95);
		metallic = mix(metallic, 0.0, 0.95);
	} else if (char_stage == 1) {
		rough = mix(rough, 0.95, 0.55);
		metallic = mix(metallic, 0.0, 0.55);
	}
	rough = mix(rough, 0.97, dust_look * 0.80);
	metallic *= 1.0 - dust_look * 0.70;

	// Glass edges catch the light: a grazing sheen plus the crack and raw glow.
	float rim = 0.0;
	if (mat_id == 4) {
		float ndv = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
		rim = pow(1.0 - ndv, 3.0);
		base = mix(base, vec3(0.72, 0.92, 1.0), rim * 0.30);
	}

	vec3 emit = base * emit_base;
	if (mat_id == 4) {
		emit += vec3(0.55, 0.82, 1.0) * rim * 0.42;
		emit += vec3(0.55, 0.82, 1.0) * raw_glow * (0.35 + 0.35 * grain);
	} else if (mat_id == 5 && raw) {
		emit += vec3(0.35, 0.38, 0.42) * raw_fresh * chip * mix(0.15, 0.25, detail_n);
	}

	ALBEDO = base;
	ROUGHNESS = clamp(mix(rough * mix(0.85, 1.12, fine), 0.045, wetness), 0.03, 1.0);
	METALLIC = clamp(metallic + wetness * 0.6, 0.0, 1.0);
	SPECULAR = mat_id == 4 ? 0.85 : 0.5;
	EMISSION = emit;
}
