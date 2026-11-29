shader_type spatial;
render_mode cull_disabled;
// Trees, bushes, rocks and ruins. Vertex colour is the base colour; its
// alpha says what the surface is: 0 a leaf card (cut out with the atlas
// picture), 0.5 the leafy core of a crown, 1 solid (bark, stone, brick).
// Leaves sway, let light through and vary in tone from tree to tree. Stone
// takes a photographed material projected from the three world axes and
// blended by the face direction, so every face of every rock has the same
// grain and nothing stretches; moss gathers only on faces that look up.
// The vertex colour tints the stone, so one material serves plaster, brick
// and soot.
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D atlas : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2DArray ground_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray ground_nrm : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D fog_a : hint_default_white, filter_linear, repeat_disable;
uniform sampler2D fog_b : hint_default_white, filter_linear, repeat_disable;
// Cells something has been built on: whatever stands there is not drawn.
uniform sampler2D clear_tex : hint_default_white, filter_nearest, repeat_disable;
uniform float fog_mix = 1.0;
// How far the ground has moved under each mesh vertex since props and grass
// were placed (a building's pad), so they stay on it.
uniform sampler2D lift_tex : hint_default_black, filter_linear, repeat_disable;
uniform vec2 grid_size = vec2(193.0, 193.0);
uniform float grid_sub = 2.0;
uniform vec2 map_size = vec2(96.0, 96.0);
uniform float sway = 0.0;
uniform vec3 tint : source_color = vec3(1.0);
uniform float solid_layer = -1.0;  // Material laid on solid parts; -1 none.
uniform float solid_scale = 0.9;
uniform vec3 solid_tint = vec3(1.0);
uniform float solid_bump = 0.0;  // Relief from the material's normal map.
uniform float moss = 0.0;  // How much moss grows on upward faces.
uniform float moss_layer = 0.0;
// Road decks: asphalt from a packed picture (normal in RG, roughness in B,
// brightness in A), laid in object space with x across the road.
uniform sampler2D paving_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float paving = 0.0;
uniform float lane = 0.9;  // Width of a lane.
uniform float carriage = 1.8;  // Half the width of the carriageway.
varying vec3 base;
varying vec3 wp;
varying vec3 wn;
varying vec3 onrm;
varying vec3 opos;
varying float leafy;

// normalize() that never returns NaN for a zero vector.
vec3 safe_normal(vec3 v, vec3 fallback) {
	float l = length(v);
	return l > 0.000001 ? v / l : fallback;
}

void vertex() {
	base = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	leafy = 1.0 - COLOR.a;
	if (textureLod(clear_tex, base.xz / map_size, 0.0).r < 0.5) {
		VERTEX = vec3(0.0);
	}
	VERTEX.y += textureLod(lift_tex, (base.xz * grid_sub + 0.5) / grid_size, 0.0).r / max(length(MODEL_MATRIX[1].xyz), 0.0001);
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = safe_normal((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz, vec3(0.0, 1.0, 0.0));
	onrm = NORMAL;
	opos = VERTEX;
	float k = VERTEX.y * VERTEX.y * sway;
	float gust = sin(TIME * 1.3 + base.x * 0.7 + base.z * 0.4) + 0.4 * sin(TIME * 3.1 + base.x * 1.9);
	VERTEX.x += gust * k;
	VERTEX.z += cos(TIME * 1.1 + base.z * 0.6) * k * 0.7;
	// Leaves flutter on their own.
	VERTEX += NORMAL * step(0.75, leafy) * sway * 0.3 * sin(TIME * 3.7 + VERTEX.y * 23.0 + VERTEX.x * 17.0 + base.x);
}

void fragment() {
	vec3 col = COLOR.rgb * tint;
	vec3 nw = safe_normal(wn, vec3(0.0, 1.0, 0.0));
	bool world_normal = false;
	float rough = 0.85;
	float tone = fract(sin(dot(base.xz, vec2(12.9898, 78.233))) * 43758.5453);
	if (leafy > 0.25) {
		if (leafy > 0.75) {
			vec4 t = texture(atlas, UV);
			if (t.a < 0.32) {
				discard;
			}
			col *= t.rgb * 1.15;
		} else {
			// The core is foliage in shadow, not a smooth ball.
			col *= mix(vec3(0.8), texture(atlas, UV).rgb, 0.85);
		}
		// Each tree its own shade: some fresh, some dark, a few turning.
		col *= mix(vec3(0.7, 0.86, 0.8), vec3(1.24, 1.08, 0.66), tone);
		col *= 0.8 + 0.34 * fract(tone * 7.31);
		rough = 0.66;
	} else if (paving > 0.5) {
		// Asphalt: fine aggregate in the relief and the shine rather than in
		// the colour, broad patches of wear, and wheel paths polished darker
		// along each lane.
		vec4 pk = texture(paving_tex, opos.xz * 0.55);
		float broad = texture(noise_tex, opos.xz * 0.11 + base.xz * 0.01).r;
		float ax = abs(opos.x);
		float xl = mod(ax, max(lane, 0.05)) - max(lane, 0.05) * 0.5;
		float wheel = smoothstep(0.12, 0.03, abs(abs(xl) - 0.19)) * (0.5 + 0.5 * broad) * step(ax, carriage);
		col = vec3(0.058, 0.059, 0.062) * (1.0 + (pk.a - 0.5) * 0.3) * (0.86 + 0.28 * broad) * (1.0 - 0.06 * wheel) * tint;
		// Use: a faint oil stain down the middle of each lane, grime along
		// the kerbs, and here and there a patched repair.
		float oil = smoothstep(0.16, 0.02, abs(xl)) * step(ax, carriage) * (0.4 + 0.6 * broad);
		float kerb = smoothstep(0.2, 0.02, carriage - ax) * step(ax, carriage + 0.05);
		vec2 cell = floor(opos.xz / vec2(0.55, 1.3) + vec2(0.37, 0.0));
		float patch_pick = fract(sin(dot(cell + base.xz, vec2(41.3, 289.1))) * 43758.5);
		float patched = step(0.88, patch_pick) * step(ax, carriage);
		col *= (1.0 - 0.07 * oil) * (1.0 - 0.1 * patched);
		col = mix(col, vec3(0.07, 0.062, 0.052), kerb * 0.45);
		// Where a ramp runs off the end of the paving it wears into dirt.
		col = mix(vec3(0.13, 0.105, 0.08) * (0.8 + 0.4 * broad), col, COLOR.r);
		vec2 tn = pk.rg * 2.0 - 1.0;
		nw = safe_normal(nw + (MODEL_MATRIX * vec4(tn.x, 0.0, tn.y, 0.0)).xyz * 0.35, nw);
		world_normal = true;
		rough = mix(0.92, mix(pk.b * 0.25 + 0.68, 0.62, wheel), COLOR.r);
	} else if (solid_layer > -0.5) {
		vec3 bw = pow(abs(nw), vec3(4.0));
		bw /= max(bw.x + bw.y + bw.z, 0.00001);
		vec3 p = wp * solid_scale;
		vec3 a = texture(ground_tex, vec3(p.zy, solid_layer)).rgb * bw.x
			+ texture(ground_tex, vec3(p.xz, solid_layer)).rgb * bw.y
			+ texture(ground_tex, vec3(p.xy, solid_layer)).rgb * bw.z;
		if (solid_bump > 0.0) {
			vec2 tx = texture(ground_nrm, vec3(p.zy, solid_layer)).rg * 2.0 - 1.0;
			vec2 ty = texture(ground_nrm, vec3(p.xz, solid_layer)).rg * 2.0 - 1.0;
			vec2 tz = texture(ground_nrm, vec3(p.xy, solid_layer)).rg * 2.0 - 1.0;
			vec3 bump = vec3(0.0, tx.y, tx.x) * bw.x + vec3(ty.x, 0.0, ty.y) * bw.y + vec3(tz.x, tz.y, 0.0) * bw.z;
			nw = safe_normal(nw + bump * solid_bump, nw);
			world_normal = true;
		}
		float n2 = texture(noise_tex, wp.xz * 0.9 + wp.y * 0.6).r;
		// Moss and lichen on what faces the sky, never on the cut faces.
		float up = smoothstep(0.62, 0.92, nw.y + (n2 - 0.5) * 0.8) * moss;
		vec3 green = texture(ground_tex, vec3(wp.xz * 0.42, moss_layer)).rgb * vec3(0.38, 0.48, 0.27);
		col = a * solid_tint * (col * 4.2) * tint;
		col = mix(col, green, up * 0.85);
		// Grime collects low down, close to the ground.
		col *= mix(0.72, 1.0, smoothstep(-0.05, 0.35, wp.y - base.y));
		rough = mix(0.82, 0.9, up);
	} else {
		float n2 = texture(noise_tex, onrm.xz * 0.5 + wp.xz * 3.0 + wp.y * vec2(4.1, 2.3)).r;
		col *= 0.75 + 0.5 * n2;
	}
	vec2 fuv = base.xz / map_size;
	float f = mix(texture(fog_a, fuv).r, texture(fog_b, fuv).r, fog_mix);
	float l = dot(col, vec3(0.3, 0.5, 0.2));
	col = mix(vec3(l) * vec3(0.5, 0.58, 0.75), col, smoothstep(0.2, 0.95, f));
	col = any(isnan(col)) || any(isinf(col)) ? vec3(0.2) : clamp(col, vec3(0.0), vec3(1.0));
	ALBEDO = col * mix(0.1, 1.0, f);
	ROUGHNESS = rough;
	SPECULAR = mix(0.3, 0.22, step(0.25, leafy));
	// The stored normals already say which way the whole crown faces, so
	// they are used as they are on both sides of a leaf card.
	if (world_normal) {
		NORMAL = safe_normal(mat3(VIEW_MATRIX) * nw, VIEW);
	} else {
		NORMAL = safe_normal(mat3(VIEW_MATRIX) * (MODEL_NORMAL_MATRIX * safe_normal(onrm, vec3(0.0, 1.0, 0.0))), VIEW);
	}
	BACKLIGHT = vec3(0.16, 0.2, 0.05) * step(0.25, leafy) * f;
}
