shader_type spatial;
// Every unit and building. Vertex colour alpha picks the paint source:
// 1.0 fixed colour, 0.8 fixed and glowing, 0.5 party paint, 0.0 team colour.
// UV = (metallic, roughness). UV2.x marks legs for walking: 1 / -1 thigh,
// 2 / -2 shin. UV2.y picks a photographed surface (0 none, 1.. a layer of
// surf_tex) that is projected on without texture coordinates and supplies
// fine relief, uneven shine and a little staining, so nothing looks like
// flat plastic. The photos are laid on at a fixed size in the world, and
// their light and dark patches are kept faint: shape and the light describe
// a model, not blotches.
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
// Per layer: RG = normal, B = roughness, A = brightness around 0.5.
uniform sampler2DArray surf_tex : filter_linear_mipmap_anisotropic, repeat_enable;
instance uniform vec3 team_color : source_color = vec3(0.2, 0.45, 0.95);
instance uniform vec3 paint : source_color = vec3(0.45, 0.48, 0.34);
instance uniform float flash = 0.0;
instance uniform float walk = 0.0;
instance uniform float walk_amp = 0.0;
instance uniform float build_top = 100.0;
// Above the build line a site shows its frame: 0 nothing, 1 the frame,
// 2 the frame, waiting for power (it glows red).
instance uniform float skeleton = 0.0;
instance uniform float dim = 0.0;
// Structures that stay drawn under the fog of war (bridges) read the
// team's fog as the ground does; units and buildings are hidden instead.
uniform float use_fog = 0.0;
uniform sampler2D fog_a : hint_default_white, filter_linear, repeat_disable;
uniform sampler2D fog_b : hint_default_white, filter_linear, repeat_disable;
uniform float fog_mix = 1.0;
uniform vec2 map_size = vec2(64.0, 64.0);
varying float local_y;
varying vec3 opos;
varying vec3 onrm;
varying flat float surf;

const float HIP = 0.165;
const float KNEE = 0.09;
// Repeats per world unit, relief strength, how strongly the photo's light
// and dark patches show, and the photo's own mean roughness, per layer:
// painted steel, box-profile sheet, cast concrete, asphalt, cloth, shutter
// slats, tread plate, smooth panels.
const float S_SCALE[8] = float[](2.4, 1.5, 1.7, 2.2, 5.0, 1.6, 3.2, 1.8);
const float S_BUMP[8] = float[](0.6, 0.55, 0.8, 0.7, 0.9, 0.7, 0.8, 0.6);
const float S_TONE[8] = float[](0.4, 0.18, 0.55, 0.5, 0.5, 0.25, 0.28, 0.36);
const float S_ROUGH[8] = float[](0.5, 0.45, 0.74, 0.77, 0.58, 0.63, 0.59, 0.28);

vec3 turn_x(vec3 p, float pivot, float a) {
	p.y -= pivot;
	float c = cos(a);
	float s = sin(a);
	return vec3(p.x, p.y * c - p.z * s + pivot, p.y * s + p.z * c);
}

void vertex() {
	opos = VERTEX;
	surf = UV2.y;
	float leg = abs(UV2.x);
	if (leg > 0.5) {
		float side = sign(UV2.x);
		float swing = sin(walk) * side;
		vec3 p = VERTEX;
		vec3 n = NORMAL;
		if (leg > 1.5) {
			// The shin folds back as the leg comes forward.
			float fold = max(0.0, -swing) * walk_amp * 1.1 + walk_amp * 0.15;
			p = turn_x(p, KNEE, fold);
			n = turn_x(n, 0.0, fold);
		}
		VERTEX = turn_x(p, HIP, swing * walk_amp * 0.75);
		NORMAL = turn_x(n, 0.0, swing * walk_amp * 0.75);
	}
	local_y = VERTEX.y;
	onrm = NORMAL;
}

// A crisp, antialiased threshold: hard-edged paint, soft only across a pixel.
float edge_step(float t, float x) {
	float w = max(fwidth(x) * 0.8, 0.004);
	return smoothstep(t - w, t + w, x);
}

void fragment() {
	bool frame_px = false;
	if (local_y > build_top) {
		if (skeleton < 0.5) {
			discard;
		}
		// The frame: a lattice of beams on each face, the rest left open.
		vec3 an = abs(onrm);
		vec2 q = an.y > 0.7 ? opos.xz : (an.x > 0.7 ? opos.zy : opos.xy);
		vec2 g = abs(fract(q * 4.0) - 0.5);
		if (max(g.x, g.y) < 0.43) {
			discard;
		}
		frame_px = true;
	}
	float a = COLOR.a;
	vec3 col = COLOR.rgb;
	float glow = 0.0;
	// Broad, slow variation (a few patches per building) and a finer one.
	float broad = texture(noise_tex, opos.xz * 0.21 + opos.y * vec2(0.13, 0.07)).r;
	float fine = texture(noise_tex, opos.xz * 2.3 + opos.y * vec2(1.7, 2.9)).r;
	float rough = UV.y;
	float metal = UV.x;
	int layer = int(surf + 0.5) - 1;
	bool painted = false;
	if (a < 0.25) {
		// Team colour, as paint: a touch less saturated and lighter on the
		// light, so it reads as a painted band, not a lit plastic tile.
		vec3 t = team_color * COLOR.r;
		float l = dot(t, vec3(0.2126, 0.7152, 0.0722));
		col = mix(t, vec3(l), 0.22) * 0.7;
		painted = true;
		if (layer < 0) {
			layer = 0;
		}
	} else if (a < 0.65) {
		// Disruptive camouflage in the party's paint: hard-edged patches of
		// a fixed size in the world, three tones.
		vec3 base = paint * COLOR.rgb * 1.3;
		vec3 second = base * vec3(0.66, 0.62, 0.52);
		vec3 third = base * 0.38;
		// Sampled soft (a coarser mip), so patch edges are smooth curves,
		// not ragged noise.
		float n = texture(noise_tex, opos.xz * 0.95 + opos.y * vec2(0.62, 0.41), 2.5).r;
		float m = texture(noise_tex, opos.zx * 1.3 + opos.y * vec2(-0.5, 0.8) + vec2(0.37, 0.71), 2.5).r;
		col = mix(base, second, edge_step(0.53, n));
		col = mix(col, third, edge_step(0.64, m) * (1.0 - edge_step(0.53, n) * 0.6));
		painted = true;
	} else if (a < 0.9) {
		glow = 1.0;
	}
	vec3 nobj = normalize(onrm);
	if (glow < 0.5) {
		float tone = 1.0;
		if (layer >= 0) {
			// Project along whichever axis the surface faces most.
			vec3 an = abs(nobj);
			vec2 uv;
			vec2 gx;
			vec2 gy;
			vec3 tu;
			vec3 tv;
			vec3 dx = dFdx(opos);
			vec3 dy = dFdy(opos);
			if (an.y >= an.x && an.y >= an.z) {
				uv = opos.xz;
				gx = dx.xz;
				gy = dy.xz;
				tu = vec3(1.0, 0.0, 0.0);
				tv = vec3(0.0, 0.0, -1.0);
			} else if (an.x >= an.z) {
				uv = vec2(opos.z, -opos.y);
				gx = vec2(dx.z, -dx.y);
				gy = vec2(dy.z, -dy.y);
				tu = vec3(0.0, 0.0, 1.0);
				tv = vec3(0.0, 1.0, 0.0);
			} else {
				uv = vec2(opos.x, -opos.y);
				gx = vec2(dx.x, -dx.y);
				gy = vec2(dy.x, -dy.y);
				tu = vec3(1.0, 0.0, 0.0);
				tv = vec3(0.0, 1.0, 0.0);
			}
			float sc = S_SCALE[layer];
			vec4 s = textureGrad(surf_tex, vec3(uv * sc, float(layer)), gx * sc, gy * sc);
			// Relief fades out where it would only shimmer.
			float px = length(gx * sc) + length(gy * sc);
			float keep = 1.0 - smoothstep(0.004, 0.02, px) * 0.55;
			vec2 bump = (s.rg * 2.0 - 1.0) * S_BUMP[layer] * keep * (painted ? 0.7 : 1.0);
			nobj = normalize(nobj + tu * bump.x + tv * bump.y);
			float t_amt = S_TONE[layer] * (painted ? 0.6 : 1.0);
			tone = mix(1.0, clamp(s.a * 2.0, 0.55, 1.45), t_amt);
			rough = clamp(rough + (s.b - S_ROUGH[layer]) * 0.8, 0.06, 1.0);
			// Where the photo is dark (rust, chips, cracks) the metal is dull.
			metal *= smoothstep(0.25, 0.8, s.a * 2.0);
		}
		col *= tone;
		float wall = 1.0 - abs(onrm.y);
		// Mud and dust where wheels throw it and rain splashes it: the
		// lowest few hand-spans of walls, wheels and lower hulls.
		float low = smoothstep(0.13, 0.0, opos.y);
		float patchy = smoothstep(0.3, 0.75, fine * 0.7 + broad * 0.5);
		float grime = clamp(low * (0.3 + 0.7 * wall) * (0.55 + 0.6 * patchy), 0.0, 1.0);
		col = mix(col, vec3(0.16, 0.135, 0.1), grime * 0.5);
		// Faint rain streaks running down the walls.
		float run = texture(noise_tex, vec2((opos.x + opos.z) * 7.0, opos.y * 0.6)).r;
		col *= 1.0 - wall * smoothstep(0.55, 0.85, run) * 0.1;
		// A little dust settles on what faces the sky.
		float up = smoothstep(0.7, 1.0, onrm.y);
		col = mix(col, col * 0.92 + vec3(0.028, 0.025, 0.02), up * smoothstep(0.45, 0.8, broad) * 0.5);
		// Broad, gentle unevenness, so large surfaces are not dead flat.
		col *= 0.94 + 0.12 * broad;
		// Surfaces that face the ground sit in shadow.
		col *= 0.62 + 0.38 * smoothstep(-0.6, 0.3, onrm.y);
		rough = clamp(rough + (fine - 0.5) * 0.12 + grime * 0.25, 0.06, 1.0);
		metal *= 1.0 - 0.6 * low;
	} else {
		// Lit windows and lamps: panes differ, as rooms behind them do.
		vec3 cell = floor(opos * 9.0 + 0.5);
		float pane = fract(sin(dot(cell, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
		col *= 0.82 + 0.3 * pane * step(0.05, abs(onrm.y) < 0.5 ? 1.0 : 0.0) + 0.2 * step(0.5, abs(onrm.y));
		rough = 0.2;
	}
	float spec = 0.5;
	if (use_fog > 0.5) {
		vec3 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
		vec2 fuv = wp.xz / map_size;
		float f = mix(texture(fog_a, fuv).r, texture(fog_b, fuv).r, fog_mix);
		float l = dot(col, vec3(0.3, 0.5, 0.2));
		col = mix(vec3(l) * vec3(0.5, 0.58, 0.75), col, smoothstep(0.2, 0.95, f));
		col *= mix(0.1, 1.0, f);
		// No shine and no lamps out of the dark.
		glow *= f;
		metal *= f;
		rough = mix(1.0, rough, f);
		spec = 0.5 * f;
	}
	float edge = smoothstep(0.06, 0.0, build_top - local_y);
	col *= 1.0 - dim * 0.72;
	ALBEDO = mix(col, vec3(1.0, 0.9, 0.75), flash * 0.3) * (1.0 - glow * 0.6);
	METALLIC = metal;
	ROUGHNESS = rough;
	SPECULAR = spec;
	NORMAL = normalize(mat3(VIEW_MATRIX) * (MODEL_NORMAL_MATRIX * nobj)) * (FRONT_FACING ? 1.0 : -1.0);
	EMISSION = col * glow * 0.9 * (1.0 - dim) + vec3(1.0, 0.55, 0.15) * edge * 2.5 + vec3(1.0, 0.8, 0.5) * flash * 0.25;
	if (frame_px) {
		// Bare steel; a warm glow while it goes up, a red pulse while it waits for power.
		float wait = step(1.5, skeleton);
		float beat = 0.55 + 0.45 * sin(TIME * 5.0);
		ALBEDO = vec3(0.16, 0.17, 0.17);
		METALLIC = 0.7;
		ROUGHNESS = 0.5;
		EMISSION = mix(vec3(0.9, 0.55, 0.2) * 0.25, vec3(1.0, 0.18, 0.1) * 1.4 * beat, wait);
	}
}
