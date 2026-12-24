shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

// Thick smoke and dust. Soft billboard puffs with a noise-eroded rim, uneven
// rolling lobes, a darker underside and a warm lower glow from the fire. Each
// puff turns its own noise field and turns its own card, with a softer edge
// and stronger brightness variation so no pale square or flat card reads.
// Piece 23: each puff is a stack of three quads at different view depths
// (UV2.x = layer). They turn and offset differently, and fade at different
// points of INSTANCE_CUSTOM.y (particle lifetime fraction), so one puff has
// depth at MEDIUM. Depth fade keeps the cloud close to walls.
// Piece 24: UV2.y carries each layer's outer corner radius (metres). The
// vertex stage measures the camera to the puff centre and fades the card out
// when that corner sphere reaches near_clear, fully gone at near_clear plus
// near_fade. A card therefore never shows its quad edge inside near range.

uniform sampler2D noise_tex : filter_linear, repeat_enable;
uniform sampler2D depth_tex : hint_depth_texture, filter_linear;
// Piece 15: colour comes from per-emitter uniforms. Particle COLOR stayed
// white for these quads on this renderer, so each layer binds the peak colour
// and alpha of its ramp once. The shared scale curve shrinks puffs away.
uniform vec3 base_color : source_color = vec3(0.10, 0.095, 0.09);
uniform float base_alpha = 1.0;
uniform bool billboard = true;
uniform float softness = 2.4;
uniform float erode = 0.42;
uniform float warm = 0.22;
uniform vec3 warm_col : source_color = vec3(1.0, 0.55, 0.22);
uniform float density = 1.0;
// Piece 24: chosen near-camera fade: a card is fully gone before its outer
// corner is within 1.0 m of the camera and reaches full alpha 2.0 m farther.
uniform float near_clear = 1.0;
uniform float near_fade = 2.0;

varying vec3 particle_center;
varying float layer_id;
varying float life_frac;
varying float near_keep;

vec2 rot2(vec2 p, float a) {
	float c = cos(a);
	float s = sin(a);
	return vec2(p.x * c - p.y * s, p.x * s + p.y * c);
}

void vertex() {
	particle_center = MODEL_MATRIX[3].xyz;
	layer_id = UV2.x;
	life_frac = clamp(INSTANCE_CUSTOM.y, 0.0, 1.0);
	float card_radius = UV2.y * max(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz));
	float center_dist = length((VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0)).xyz);
	near_keep = smoothstep(card_radius + near_clear, card_radius + near_clear + near_fade, center_dist);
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
	// Layer 0 is the wide back card, layer 1 the middle body, layer 2 the
	// smaller front wisp. Each turns its own way and uses its own slice of
	// the noise field, so the three silhouettes never line up.
	float layer_ang = (layer_id - 1.0) * 0.92 + layer_id * 0.37;
	vec2 layer_uv = UV - 0.5;
	layer_uv = rot2(layer_uv, layer_ang);
	layer_uv += vec2(layer_id - 1.0, 1.0 - layer_id) * 0.085;
	vec2 p_l = rot2(p, layer_ang);
	float lr = length(layer_uv * 2.0);
	// A continuous phase from the piece's world position: no fract/sin hash, so
	// the slow roll and noise drift stay smooth while the puff rises.
	float ph = dot(particle_center.xz, vec2(0.23, 0.41)) + particle_center.y * 0.07 + layer_id * 1.73;
	// A smooth phase only: no hash of the moving position, so the card angle,
	// tone and alpha never jump between frames while the puff rises.
	float card = 0.5 + 0.5 * sin(ph * 0.90 + 1.70);
	float spin = 0.10 + 0.08 * card + layer_id * 0.031;
	float ang = TIME * spin + ph + card * 6.2831853;
	vec2 ruv = rot2(UV - 0.5, ang) + 0.5;
	ruv = rot2(ruv - 0.5, layer_id * 0.7) + 0.5;
	vec2 drift = vec2(ph * 0.13, ph * 0.09);
	float n = texture(noise_tex, ruv * 1.20 + drift + vec2(TIME * 0.018, -TIME * 0.010)).r;
	float n2 = texture(noise_tex, ruv * 2.35 - drift * 0.6 + vec2(-TIME * 0.030, TIME * 0.018)).r;

	// The lobes and the noise both move the rim, so the outline stays round
	// and ragged instead of reading as the underlying quad.
	float lobes = 0.70 + 0.30 * sin(atan(p_l.y, p_l.x) * (3.0 + layer_id) + card * 6.2831853 + TIME * 0.35);
	float rn = lr / max(lobes, 0.40);
	float disc = 1.0 - smoothstep(0.02, 0.88, rn);
	float layer_erode = clamp(erode + (layer_id - 1.0) * 0.035, 0.10, 0.80);
	float cut = mix(1.0 - layer_erode, 1.0, n * 0.72 + n2 * 0.28);
	float rim_band = smoothstep(0.0, 0.08, cut - rn) * (1.0 - smoothstep(0.08, 0.30, cut - rn));
	float body = smoothstep(0.0, 0.62, cut - rn) * disc;

	// Brightness changes across the card and between cards: less uniform than
	// one flat fill, with the charcoal body and its light rim kept. The back
	// card sits a touch darker than the front wisp for depth.
	// Piece 14: fake volume light. A bright top-lit crown, a darker underbelly
	// and a ragged soft edge make each card read as a lit cloud, not a flat
	// sheet, while the noise roll keeps the silhouette turning with the view.
	float shade = clamp(UV.y * 0.82 + 0.18 + (n - 0.5) * 0.26, 0.0, 1.0);
	float belly = 1.0 - smoothstep(0.0, 0.75, cut - rn);
	float tone = mix(0.52, 1.00, card) * mix(0.86, 1.08, layer_id * 0.5);
	float billow = mix(0.50, 1.12, n * 0.62 + n2 * 0.38);
	vec3 col = base_color * mix(0.38, 1.22, shade) * tone * billow;
	col = mix(col, warm_col, warm * (1.0 - shade) * 0.42);
	col *= 0.82 + n * 0.26;
	col = mix(col, col * 1.26 + vec3(0.040, 0.037, 0.032), rim_band * 0.70);
	col *= mix(1.14, 0.80, belly);

	// Each layer fades on its own curve across the puff lifetime: the back
	// card starts fading first, the middle holds longest, the front wisp goes
	// early. The alpha weights keep the stacked density near a single card.
	float back_fade = 1.0 - smoothstep(0.42, 0.92, life_frac);
	float mid_fade = 1.0 - smoothstep(0.58, 0.98, life_frac);
	float front_fade = 1.0 - smoothstep(0.20, 0.78, life_frac);
	float layer_fade = layer_id < 0.5 ? back_fade : (layer_id < 1.5 ? mid_fade : front_fade);
	float layer_alpha = layer_id < 0.5 ? 0.66 : (layer_id < 1.5 ? 0.78 : 0.58);

	float scene_raw = texture(depth_tex, SCREEN_UV).r;
	vec4 scene_pos = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, scene_raw, 1.0);
	scene_pos.xyz /= scene_pos.w;
	float fade = smoothstep(0.0, softness, -scene_pos.z - (-VERTEX.z));
	float alpha_var = mix(0.72, 1.0, card);
	ALBEDO = col;
	ALPHA = clamp(body * fade * near_keep * base_alpha * density * alpha_var * layer_alpha * layer_fade, 0.0, 1.0);
}
