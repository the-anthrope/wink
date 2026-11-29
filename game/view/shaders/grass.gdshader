shader_type spatial;
render_mode cull_disabled;
// Grass clumps and reeds built from real blades. Vertex colour red is height
// up the blade (0 root, 1 tip), green a per-blade shade. A clump takes its
// colour from the ground it grows in (the same photograph, tint and lush /
// dry drift the ground shader uses), dark at the root where it meets the
// soil and paler towards the sunlit tips. Blades bend in the wind, darken
// with the fog of war and vanish where `clear_tex` says something is built.
uniform sampler2DArray albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D fog_a : hint_default_white, filter_linear, repeat_disable;
uniform sampler2D fog_b : hint_default_white, filter_linear, repeat_disable;
uniform sampler2D clear_tex : hint_default_white, filter_nearest, repeat_disable;
uniform float fog_mix = 1.0;
// How far the ground has moved under each mesh vertex since props and grass
// were placed (a building's pad), so they stay on it.
uniform sampler2D lift_tex : hint_default_black, filter_linear, repeat_disable;
uniform vec2 grid_size = vec2(193.0, 193.0);
uniform float grid_sub = 2.0;
uniform vec2 map_size = vec2(96.0, 96.0);
uniform float reed = 0.0;  // 1 for reeds: their own greens, not the meadow's.
uniform float wind = 1.0;
varying vec3 root_col;
varying vec3 tip_col;
varying float fogv;
varying float hgt;
varying float shade;
varying vec2 bxz;

void vertex() {
	vec3 base = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	hgt = COLOR.r;
	bxz = base.xz;
	shade = COLOR.g;
	vec2 fuv = base.xz / map_size;
	fogv = mix(textureLod(fog_a, fuv, 0.0).r, textureLod(fog_b, fuv, 0.0).r, fog_mix);
	float open = textureLod(clear_tex, fuv, 0.0).r;
	float slow = textureLod(noise_tex, base.xz * 0.013, 0.0).r;
	float mid = textureLod(noise_tex, base.xz * 0.06 + vec2(0.37, 0.11), 0.0).r;
	float fine = textureLod(noise_tex, base.xz * 0.45 + vec2(0.11, 0.53), 0.0).r;
	vec3 drift = mix(vec3(1.04, 1.01, 0.88), vec3(0.78, 0.94, 0.8), smoothstep(0.3, 0.7, slow + (mid - 0.5) * 0.5));
	vec3 ground = textureLod(albedo_tex, vec3(base.xz * 0.72, 0.0), 6.0).rgb * vec3(0.38, 0.56, 0.27) * drift * (0.88 + 0.24 * mid);
	float own = fract(base.x * 7.31 + base.z * 3.77);
	if (reed > 0.5) {
		ground = mix(vec3(0.07, 0.11, 0.035), vec3(0.11, 0.13, 0.05), own);
	}
	root_col = ground * 0.4;
	tip_col = ground * vec3(1.08, 1.2, 1.0) * (1.05 + 0.2 * own) * mix(vec3(1.0), vec3(1.15, 1.08, 0.75), step(0.85, own));
	float gust = sin(TIME * 1.6 + base.x * 0.9 + base.z * 0.6) + 0.5 * sin(TIME * 3.7 + base.x * 2.3 + base.z * 1.1);
	VERTEX.xz += vec2(0.7, 0.45) * gust * 0.02 * wind * hgt * hgt;
	VERTEX.y += textureLod(lift_tex, (base.xz * grid_sub + 0.5) / grid_size, 0.0).r / max(length(MODEL_MATRIX[1].xyz), 0.0001);
	if (open < 0.5) {
		VERTEX = vec3(0.0);
	}
}

void fragment() {
	vec3 col = mix(root_col, tip_col, smoothstep(0.0, 0.85, hgt)) * (0.82 + 0.36 * shade);
	float cloud = texture(noise_tex, bxz * 0.008 + vec2(TIME * 0.004, TIME * 0.0025)).r;
	col *= mix(0.78, 1.0, smoothstep(0.38, 0.6, cloud));
	float l = dot(col, vec3(0.3, 0.5, 0.2));
	col = mix(vec3(l) * vec3(0.5, 0.58, 0.75), col, smoothstep(0.2, 0.95, fogv));
	ALBEDO = col * mix(0.1, 1.0, fogv);
	ROUGHNESS = 0.78;
	SPECULAR = 0.25;
	NORMAL = normalize(mat3(VIEW_MATRIX) * vec3(0.0, 1.0, 0.0));
	BACKLIGHT = vec3(0.09, 0.12, 0.03) * fogv * hgt;
}
