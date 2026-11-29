shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, skip_vertex_transform, shadows_disabled;
// Stateless particles: each instance stores how it was born and the
// vertex shader works out where it is now. Nothing is updated per frame.
// Instance basis: x = velocity, y = (size at birth, size at death, lift),
// z = (birth time, lifetime, drag). Colour = tint.
// Custom: x = kind, y = stretch, z = seed (0..1), w = heat.
// Kinds: 0 smoke or dust (a lit puff from smoke_tex), 1 fireball (a frame
// of fire_tex chosen by age), 2 tongue of flame (flame_tex, looping),
// 3 spark (a hot streak along its flight), 4 muzzle flash (flash_tex,
// pointing along its velocity, its base on the birth point), 5 soft glow,
// 6 clod of earth or grit, 7 star-shaped flash seen from the front.
// With stretch > 0 a particle is drawn along its direction of travel.
uniform float now = 0.0;
uniform float additive = 0.0;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D smoke_tex : filter_linear_mipmap, repeat_disable;
uniform sampler2D fire_tex : filter_linear_mipmap, repeat_disable;
uniform sampler2D flame_tex : filter_linear_mipmap, repeat_disable;
uniform sampler2D flash_tex : filter_linear_mipmap, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_linear, repeat_disable;
// Towards the sun, in world space, and the light it and the sky give.
uniform vec3 sun_dir = vec3(0.35, 0.72, 0.6);
uniform vec3 sun_col = vec3(1.15, 1.09, 0.98);
uniform vec3 sky_col = vec3(0.27, 0.32, 0.4);
uniform vec3 wind = vec3(0.16, 0.0, 0.06);
varying float age;
varying vec4 tint;
varying float seed;
varying float view_z;
varying float kind;
varying float heat;
varying vec2 rot_cs;

void vertex() {
	vec3 p0 = MODEL_MATRIX[3].xyz;
	vec3 vel = MODEL_MATRIX[0].xyz;
	vec3 prm = MODEL_MATRIX[1].xyz;
	vec3 tm = MODEL_MATRIX[2].xyz;
	vec4 cd = INSTANCE_CUSTOM;
	kind = cd.x;
	seed = cd.z;
	heat = cd.w;
	tint = COLOR;
	float t = now - tm.x;
	age = t / max(tm.y, 0.001);
	float a = clamp(age, 0.0, 1.0);
	// Smoke swells fast and then slowly; everything else eases out.
	float grow = kind < 0.5 ? sqrt(a) : 1.0 - (1.0 - a) * (1.0 - a);
	float size = mix(prm.x, prm.y, grow);
	// The puff and fireball pictures do not fill their cells.
	if (kind < 1.5) {
		size *= 1.6;
	}
	if (age < 0.0 || age >= 1.0) {
		size = 0.0;
	}
	float k = max(tm.z, 0.001);
	float tt = max(t, 0.0);
	float ek = exp(-k * tt);
	vec3 pos = p0 + vel * (1.0 - ek) / k + vec3(0.0, prm.z, 0.0) * tt * tt * 0.5;
	vec3 v_now = vel * ek + vec3(0.0, prm.z * tt, 0.0);
	if (kind < 1.5) {
		// Smoke leans downwind as it rises.
		pos += wind * tt * min(tt * 0.5, 1.0);
	}
	vec4 view = VIEW_MATRIX * vec4(pos, 1.0);
	vec2 q;
	float stretch = cd.y;
	if (stretch != 0.0) {
		// Drawn along a direction: its flight, or for flames up and
		// downwind, or for a negative stretch a fixed shape along vel.
		vec3 dir = kind > 1.5 && kind < 2.5 ? v_now + vec3(0.0, 1.2, 0.0) : v_now;
		if (kind > 3.5 && kind < 4.5 || stretch < 0.0) {
			dir = vel;
		}
		vec2 d2 = (VIEW_MATRIX * vec4(dir, 0.0)).xy;
		float l = length(d2);
		vec2 ax = l > 0.0001 ? d2 / l : vec2(0.0, 1.0);
		vec2 side = vec2(ax.y, -ax.x);
		float along = VERTEX.y;
		float len;
		if (kind > 1.5 && kind < 2.5 || kind > 3.5 && kind < 4.5) {
			// Flames and muzzle flashes keep their shape and grow from their base.
			len = size * stretch;
			along += 0.5;
		} else if (stretch < 0.0) {
			len = size * -stretch;
		} else {
			len = size * (1.0 + stretch * length((VIEW_MATRIX * vec4(v_now, 0.0)).xy));
		}
		q = side * VERTEX.x * size + ax * along * len;
		rot_cs = vec2(ax.y, -ax.x);
	} else {
		float spin = (fract(seed * 7.13) - 0.5) * (kind < 0.5 ? 0.9 : 0.3);
		float rot = seed * 6.283 + tt * spin;
		if (kind > 0.5 && kind < 1.5) {
			// Fireballs are lit from the upper left in their picture.
			rot = (seed - 0.5) * 0.5;
		}
		float c = cos(rot);
		float s = sin(rot);
		q = vec2(VERTEX.x * c - VERTEX.y * s, VERTEX.x * s + VERTEX.y * c) * size;
		rot_cs = vec2(c, s);
	}
	view.xy += q;
	VERTEX = view.xyz;
	view_z = -view.z;
	NORMAL = vec3(0.0, 0.0, 1.0);
}

// Temperature to light: dark red, orange, yellow, white hot. HDR.
vec3 fire_ramp(float t) {
	vec3 c = mix(vec3(0.12, 0.015, 0.0), vec3(1.25, 0.26, 0.03), smoothstep(0.0, 0.3, t));
	c = mix(c, vec3(2.6, 1.05, 0.22), smoothstep(0.28, 0.62, t));
	c = mix(c, vec3(4.2, 3.0, 1.5), smoothstep(0.62, 0.9, t));
	return mix(c, vec3(6.0, 5.4, 4.4), smoothstep(0.9, 1.0, t));
}

float soft_edge(vec2 screen_uv, mat4 inv_proj) {
	float depth = texture(depth_tex, screen_uv).r;
	vec4 behind = inv_proj * vec4(screen_uv * 2.0 - 1.0, depth, 1.0);
	float scene_z = -behind.z / behind.w;
	return clamp((scene_z - view_z) * 3.0, 0.0, 1.0);
}

void fragment() {
	vec3 col = vec3(0.0);
	float al = 0.0;
	vec3 L = normalize((VIEW_MATRIX * vec4(sun_dir, 0.0)).xyz);
	if (kind < 0.5) {
		// A lit puff of smoke or dust that tears into wisps as it ages.
		float cell = floor(seed * 15.999);
		vec4 s = texture(smoke_tex, (vec2(mod(cell, 4.0), floor(cell / 4.0)) + UV) * 0.25);
		float n = texture(noise_tex, UV * 0.45 + vec2(seed * 3.7, seed * 9.1 - age * 0.08)).r;
		float dens = s.a * (0.7 + 0.6 * n) - age * age * 0.9;
		al = smoothstep(0.0, 0.75, dens);
		vec2 nxy = s.rg * 2.0 - 1.0;
		nxy = vec2(nxy.x * rot_cs.x - nxy.y * rot_cs.y, nxy.x * rot_cs.y + nxy.y * rot_cs.x);
		vec3 nrm = vec3(nxy, sqrt(max(0.0, 1.0 - dot(nxy, nxy))));
		float dif = clamp(dot(nrm, L) * 0.6 + 0.4, 0.0, 1.0);
		// Thin smoke lets light through and is never as dark as a fold.
		float thin = 1.0 - al;
		dif = mix(dif, 0.75, thin * 0.6);
		vec3 lit = sky_col * (0.55 + 0.45 * s.b) + sun_col * dif * (0.55 + 0.45 * s.b);
		col = tint.rgb * lit;
		// A fire underneath lights the lower side of fresh smoke.
		float under = clamp(0.6 - nrm.y * 0.8, 0.0, 1.0);
		col += vec3(1.0, 0.3, 0.05) * heat * pow(max(1.0 - age * 2.5, 0.0), 2.0) * under * s.b;
		al *= tint.a * smoothstep(0.0, 0.05, age) * (1.0 - age);
		al *= soft_edge(SCREEN_UV, INV_PROJECTION_MATRIX);
	} else if (kind < 1.5) {
		// A fireball: it plays through its flipbook over its life.
		float f = pow(clamp(age, 0.0, 0.999), 0.85) * 63.0;
		float f0 = floor(f);
		float f1 = min(f0 + 1.0, 63.0);
		vec4 s0 = texture(fire_tex, (vec2(mod(f0, 8.0), floor(f0 / 8.0)) + UV) * 0.125);
		vec4 s1 = texture(fire_tex, (vec2(mod(f1, 8.0), floor(f1 / 8.0)) + UV) * 0.125);
		vec4 s = mix(s0, s1, fract(f));
		float temp = clamp(s.r * (0.62 + 0.42 * heat) * (1.0 + 0.45 * (1.0 - smoothstep(0.0, 0.3, age))) / max(s.a, 0.05), 0.0, 1.0);
		vec3 smoke = tint.rgb * (sky_col * 0.8 + sun_col * (0.25 + 0.75 * s.g)) * (1.0 - 0.45 * s.b);
		float burning = smoothstep(0.04, 0.22, temp);
		col = mix(smoke, fire_ramp(temp), burning);
		al = s.a * tint.a * smoothstep(1.0, 0.45, age) * mix(1.0, 0.65, s.b);
		al *= soft_edge(SCREEN_UV, INV_PROJECTION_MATRIX);
	} else if (kind < 2.5) {
		// A tongue of flame, flickering through its loop.
		float fr = floor(mod(now * 15.0 + seed * 16.0, 16.0));
		vec4 s = texture(flame_tex, (vec2(mod(fr, 4.0), floor(fr / 4.0)) + UV) * 0.25);
		float temp = clamp(s.r * (0.65 + 0.4 * heat) * (1.0 - age * 0.45) / max(s.a, 0.1), 0.0, 1.0);
		col = fire_ramp(temp);
		al = s.a * tint.a * smoothstep(0.0, 0.12, age) * smoothstep(1.0, 0.55, age);
	} else if (kind < 3.5) {
		// A spark: a thin streak, hottest at its head, cooling as it flies.
		float x = (UV.x - 0.5) * 2.0;
		float body = exp(-x * x * 5.0);
		float head = 1.0 - UV.y;
		al = body * smoothstep(0.0, 0.12, UV.y) * smoothstep(1.0, 0.35, UV.y) * tint.a * (1.0 - age * age);
		vec3 cool = mix(tint.rgb, vec3(1.0, 0.3, 0.05), age);
		col = cool * (1.5 + 2.5 * head * head);
	} else if (kind < 4.5 || kind > 6.5) {
		// Muzzle flash: from the side, or a star seen down the barrel.
		vec2 c = kind > 6.5 ? vec2(1.0) : vec2(mod(floor(seed * 2.999), 2.0), floor(floor(seed * 2.999) / 2.0));
		vec4 s = texture(flash_tex, (c + UV) * 0.5);
		col = fire_ramp(clamp(s.r / max(s.a, 0.05), 0.0, 1.0)) * tint.rgb;
		al = s.a * tint.a * (1.0 - age * age);
	} else if (kind < 5.5) {
		// A soft round glow.
		float d = length(UV - 0.5) * 2.0;
		al = exp(-d * d * 4.0) * smoothstep(1.0, 0.7, d) * tint.a * (1.0 - age) * smoothstep(0.0, 0.05, age);
		col = tint.rgb * 2.0;
	} else {
		// A clod of earth or a chip of stone, lit like a lump.
		vec2 c = UV - 0.5;
		float n = texture(noise_tex, UV * 0.3 + vec2(seed * 5.3, seed * 2.1)).r;
		float d = length(c) * 2.0 + (n - 0.5) * 1.1;
		al = smoothstep(0.8, 0.6, d) * tint.a * smoothstep(1.0, 0.8, age);
		vec3 nrm = normalize(vec3(c * 2.2, 0.55));
		float dif = clamp(dot(nrm, L) * 0.7 + 0.3, 0.0, 1.0);
		col = tint.rgb * (sky_col * 0.7 + sun_col * dif) * (0.8 + 0.4 * n);
	}
	ALBEDO = col;
	ALPHA = clamp(al, 0.0, 1.0);
}
