shader_type spatial;
// Ground from photographed materials blended by per-vertex weights.
// Weights: COLOR = grass, highland, worn verge, forest floor. UV = rock, mud.
// UV2 = rubble, wetness. More is laid by the shader itself:
//  - the river bank, by height: a damp soil band, then gravel and pebbles
//    whose width wanders along the bank and which give way here and there
//    to silt;
//  - the roads, from `road_tex`, which holds the distance to the nearest
//    road centre line, so a road keeps an even width, two wheel tracks run
//    along it with a looser crown between them, and its edge frays into
//    sparse dry grass before the turf;
//  - over the meadows, broad soft drifts of dry grass and the odd patch of
//    thin, earthy turf, at several scales, so open ground is never one wash.
// Every photograph is sampled at two scales mixed by a slow noise, so no
// tile pattern shows, and its small-scale contrast and relief are calmed so
// the ground reads as one surface from the strategy camera. Seams between
// materials are broken up by the photographs themselves and by noise, so
// they are ragged like real ground rather than soft gradients. Fog of war
// is multiplied in last.
uniform sampler2DArray albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D road_tex : hint_default_white, filter_linear, repeat_disable;
uniform sampler2D fog_a : hint_default_white, filter_linear, repeat_disable;
uniform sampler2D fog_b : hint_default_white, filter_linear, repeat_disable;
uniform float fog_mix = 1.0;
uniform vec2 map_size = vec2(96.0, 96.0);
uniform float detail = 1.0;  // 1 on desktop: second scale and relief maps.
uniform vec3 layer_avg[10];  // Each layer's average colour (its 1 x 1 mip, linear), set by the view.
uniform float water_y = -0.17;
uniform float road_half = 0.5;
uniform float road_range = 2.0;
varying vec3 wpos;
varying vec4 w_a;
varying vec4 w_b;

// Layers: grass, highland, worn verge, forest floor, rock, mud, rubble,
// river pebbles, road, dry grass.
const int N = 10;
const float SCALE[N] = float[](0.72, 0.16, 0.42, 0.85, 0.12, 0.34, 0.42, 0.8, 0.36, 0.5);
const vec3 TINT[N] = vec3[](vec3(0.38, 0.56, 0.27), vec3(0.5, 0.62, 0.36), vec3(0.56, 0.54, 0.48), vec3(0.37, 0.34, 0.28),
	vec3(0.8, 0.79, 0.76), vec3(0.86, 0.8, 0.72), vec3(0.36, 0.34, 0.31), vec3(0.62, 0.61, 0.59), vec3(0.74, 0.7, 0.63), vec3(0.66, 0.7, 0.46));
const float ROUGH[N] = float[](0.9, 0.9, 0.86, 0.92, 0.75, 0.7, 0.85, 0.6, 0.9, 0.92);
// How leafy a layer is: leafy layers take the lush / dry colour drift.
const float GREEN[N] = float[](1.0, 0.8, 0.3, 0.25, 0.2, 0.0, 0.0, 0.0, 0.0, 1.0);
// How much of each photograph's own small-scale light and dark is kept.
const float KEEP[N] = float[](0.6, 0.72, 0.7, 0.34, 0.85, 0.75, 0.72, 0.62, 0.62, 0.55);
// How much of each photograph's colour is kept (the rest goes grey).
const float SAT[N] = float[](1.0, 1.0, 0.8, 0.5, 0.9, 0.85, 0.7, 0.75, 0.72, 1.0);
// Strength of each photograph's relief.
const float BUMP[N] = float[](0.45, 0.7, 0.7, 0.55, 1.0, 0.7, 0.9, 0.85, 0.75, 0.5);

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	w_a = COLOR;
	w_b = vec4(UV, UV2);
}

vec2 turn(vec2 p) {
	return vec2(p.x * 0.819 - p.y * 0.574, p.x * 0.574 + p.y * 0.819);
}

void fragment() {
	float slow = texture(noise_tex, wpos.xz * 0.013).r;
	float mid = texture(noise_tex, wpos.xz * 0.06 + vec2(0.37, 0.11)).r;
	float fine = texture(noise_tex, wpos.xz * 0.45 + vec2(0.11, 0.53)).r;
	float broad = texture(noise_tex, wpos.xz * 0.028 + vec2(0.71, 0.29)).r;
	// Seen from far off, fine detail only adds noise.
	float far = smoothstep(16.0, 42.0, length(VERTEX));
	float wet = w_b.w;
	// The bank: pebbles in a band whose width wanders, silt in places, and
	// damp soil above them.
	float bank = wpos.y - water_y + (mid - 0.5) * 0.12 + (fine - 0.5) * 0.08;
	float reach = mix(0.03, 0.19, smoothstep(0.25, 0.75, broad + (mid - 0.5) * 0.6));
	float shore = smoothstep(0.02, 0.2, wet);
	float peb = smoothstep(reach, reach * 0.3, bank) * smoothstep(-0.5, -0.18, bank) * shore;
	float silt = smoothstep(0.55, 0.7, mid + (fine - 0.5) * 0.4) * peb;
	peb -= silt;
	float soil = smoothstep(reach + 0.14, reach + 0.02, bank) * (1.0 - peb - silt) * shore;
	// Roads: an even track, a frayed verge outside it.
	vec3 road_px = texture(road_tex, wpos.xz / map_size).rgb;
	float rd = road_px.r * road_range;
	float rdn = rd + (fine - 0.5) * 0.12 + (mid - 0.5) * 0.08;
	float road = smoothstep(road_half + 0.03, road_half - 0.07, rdn) * (1.0 - smoothstep(0.1, 0.3, wet));
	float verge = smoothstep(road_half + 0.42, road_half + 0.02, rdn + (fine - 0.5) * 0.12) * (1.0 - road);
	// The streets of the ruined town: narrow, paved, broken up, with grass
	// coming through.
	float sd = road_px.b * road_range + (fine - 0.5) * 0.16 + (mid - 0.5) * 0.12;
	float street = smoothstep(0.36, 0.24, sd) * (1.0 - road) * (1.0 - smoothstep(0.1, 0.3, wet));
	street *= 1.0 - 0.8 * smoothstep(0.55, 0.7, fine + (mid - 0.5) * 0.3);
	float w[N];
	w[0] = w_a.r;
	w[1] = w_a.g;
	w[2] = w_a.b;
	w[3] = w_a.a;
	w[4] = w_b.x;
	w[5] = w_b.y;
	w[6] = w_b.z;
	w[7] = 0.0;
	w[8] = 0.0;
	w[9] = 0.0;
	float keep = (1.0 - road) * (1.0 - (peb + silt) * 0.9) * (1.0 - soil * 0.6) * (1.0 - street * 0.85);
	for (int i = 0; i < 7; i++) {
		w[i] *= keep;
	}
	w[9] = verge * 0.7 * (1.0 - peb);
	w[2] += verge * 0.25 * (1.0 - peb) + street * 0.25;
	w[6] += street * 1.1;
	w[5] += soil * 0.7 + silt * 1.1;
	w[7] = peb * 1.2;
	w[8] = road * 1.3;
	vec3 drift = mix(vec3(1.04, 1.01, 0.88), vec3(0.78, 0.94, 0.8), smoothstep(0.3, 0.7, slow + (mid - 0.5) * 0.5));
	vec3 col = vec3(0.0);
	vec3 nrm = vec3(0.0);
	float rough = 0.0;
	float total = 0.0;
	float meadow = 0.0;
	float k2 = smoothstep(0.35, 0.65, slow + (mid - 0.5) * 0.4) * 0.6;
	float calm = mix(1.0, 0.75, far);
	for (int i = 0; i < N; i++) {
		if (w[i] < 0.03) {
			continue;
		}
		vec2 uv = wpos.xz * SCALE[i];
		vec3 a = texture(albedo_tex, vec3(uv, float(i))).rgb;
		vec3 n = vec3(0.5, 0.5, 1.0);
		if (detail > 0.5) {
			n = texture(normal_tex, vec3(uv, float(i))).rgb;
			vec2 uv2 = turn(wpos.xz) * SCALE[i] * 0.31 + vec2(0.3, 0.7);
			a = mix(a, texture(albedo_tex, vec3(uv2, float(i))).rgb, k2);
			n = mix(n, texture(normal_tex, vec3(uv2, float(i))).rgb, k2);
			n.xy = (n.xy - 0.5) * BUMP[i] + 0.5;
		}
		float lum = dot(a, vec3(0.3, 0.5, 0.2));
		vec3 avg = layer_avg[i];
		a = mix(avg, a, KEEP[i] * calm);
		a = mix(vec3(dot(a, vec3(0.3, 0.5, 0.2))), a, SAT[i]);
		a *= TINT[i] * mix(vec3(1.0), drift, GREEN[i]);
		// The photograph's own light and dark, plus noise, decide which
		// material wins near a seam: a ragged edge, not a gradient.
		float h = w[i] * (0.55 + lum * 1.6 + (fine - 0.5) * 0.9 + (mid - 0.5) * 0.5);
		float ww = h * h;
		ww *= ww;
		col += a * ww;
		nrm += n * ww;
		rough += ROUGH[i] * ww;
		total += ww;
		if (i == 0 || i == 1) {
			meadow += ww;
		}
	}
	col /= max(total, 0.00001);
	nrm /= max(total, 0.00001);
	rough /= max(total, 0.00001);
	meadow /= max(total, 0.00001);
	if (meadow > 0.05) {
		// Soft drifts across the meadow at several scales: dry grass in
		// broad sweeps, thin earthy turf in smaller patches.
		float dry = smoothstep(0.45, 0.75, broad * 0.7 + slow * 0.5 + (mid - 0.5) * 0.35) * 0.38;
		float thin = smoothstep(0.64, 0.8, mid + (broad - 0.5) * 0.4 + (fine - 0.5) * 0.15) * 0.45;
		vec3 dcol = texture(albedo_tex, vec3(wpos.xz * SCALE[9], 9.0)).rgb;
		dcol = mix(layer_avg[9], dcol, KEEP[9]) * TINT[9] * drift;
		vec3 ecol = texture(albedo_tex, vec3(wpos.xz * SCALE[2], 2.0)).rgb * vec3(0.62, 0.6, 0.5);
		col = mix(col, dcol, dry * meadow);
		col = mix(col, ecol, thin * meadow * (1.0 - dry));
	}
	if (road > 0.01) {
		// Two broad wheel tracks, packed darker and smoother, with a looser
		// crown between them and grass hanging on along the middle.
		float track = smoothstep(0.11, 0.04, abs(rd - 0.25) + (fine - 0.5) * 0.04) * road;
		float crown = smoothstep(0.12, 0.02, rd) * road * smoothstep(0.35, 0.65, fine);
		vec3 gcol = texture(albedo_tex, vec3(wpos.xz * SCALE[9], 9.0)).rgb * TINT[9];
		col = mix(col, gcol, crown * 0.45);
		col *= (1.0 - 0.06 * road) * (1.0 - 0.26 * track);
		nrm = mix(nrm, vec3(0.5, 0.5, 1.0), 0.3 * road + 0.35 * track);
		if (detail > 0.5) {
			// The tracks are shallow grooves: tilt the surface across them.
			float e = 0.25 / map_size.x;
			vec2 ruv = wpos.xz / map_size;
			vec2 g = vec2(texture(road_tex, ruv + vec2(e, 0.0)).r - texture(road_tex, ruv - vec2(e, 0.0)).r,
				texture(road_tex, ruv + vec2(0.0, e)).r - texture(road_tex, ruv - vec2(0.0, e)).r);
			float gl = length(g);
			if (gl > 0.0001) {
				vec2 across = g / gl;
				float dx = rd - 0.25;
				float slope = -dx * exp(-dx * dx / 0.006) * 6.0 * road;
				nrm.xy += vec2(across.x, -across.y) * slope * 0.5;
			}
		}
		rough = mix(rough, 0.74, track);
		// Near a bridge the road is paved, the asphalt breaking up into
		// patches and then into dirt.
		float pv = smoothstep(0.35, 0.6, road_px.g + (fine - 0.5) * 0.5 + (mid - 0.5) * 0.3) * road;
		if (pv > 0.01) {
			float grit = dot(texture(albedo_tex, vec3(wpos.xz * 0.9, 8.0)).rgb, vec3(0.3, 0.5, 0.2));
			vec3 tarmac = vec3(0.055, 0.056, 0.058) * (0.85 + 0.5 * grit) * (0.9 + 0.2 * mid);
			col = mix(col, tarmac, pv);
			nrm = mix(nrm, vec3(0.5, 0.5, 1.0), pv * 0.7);
			rough = mix(rough, 0.8, pv);
		}
	}
	col *= 0.88 + 0.24 * mid;
	// Wet ground by the water is darker and shines; a damp line sits just
	// above the waterline.
	float damp = smoothstep(0.22, 0.02, bank) * 0.5 * shore;
	wet = max(wet, damp);
	col *= mix(1.0, 0.55, wet);
	rough = mix(rough, 0.26, wet * 0.85);
	// Cloud shadows drifting over.
	float cloud = texture(noise_tex, wpos.xz * 0.008 + vec2(TIME * 0.004, TIME * 0.0025)).r;
	col *= mix(0.8, 1.0, smoothstep(0.38, 0.6, cloud));
	vec2 fuv = wpos.xz / map_size;
	float f = mix(texture(fog_a, fuv).r, texture(fog_b, fuv).r, fog_mix);
	float l = dot(col, vec3(0.3, 0.5, 0.2));
	col = mix(vec3(l) * vec3(0.5, 0.58, 0.75), col, smoothstep(0.2, 0.95, f));
	col = any(isnan(col)) || any(isinf(col)) ? vec3(0.1) : clamp(col, vec3(0.0), vec3(1.0));
	ALBEDO = col * mix(0.1, 1.0, f);
	ROUGHNESS = clamp(rough, 0.0, 1.0);
	SPECULAR = mix(0.25, 0.5, wet);
	if (detail > 0.5) {
		NORMAL_MAP = nrm;
		NORMAL_MAP_DEPTH = mix(0.9, 0.5, far);
	}
}
