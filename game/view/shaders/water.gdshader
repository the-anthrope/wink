shader_type spatial;
render_mode cull_back, depth_draw_never;
// River water. What lies behind it is seen through it and bent a little by
// the ripples; light is absorbed on the way, red first, so the shallows show
// their stones and the channel turns a deep green. The surface carries a
// restrained reflection of the sky that grows towards grazing angles, two
// layers of ripples running with the current (the fine one fades with
// distance so far water does not glitter), and only a few loose flecks of
// foam where the water laps the bank.
uniform sampler2D depth_tex : hint_depth_texture, filter_linear, repeat_disable;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform sampler2D ripple_a : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D ripple_b : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D fog_a : hint_default_white, filter_linear, repeat_disable;
uniform sampler2D fog_b : hint_default_white, filter_linear, repeat_disable;
uniform float fog_mix = 1.0;
uniform vec2 map_size = vec2(96.0, 96.0);
uniform float detail = 1.0;
uniform vec2 flow_dir = vec2(0.7071, -0.7071);  // which way the river runs (the map says)
varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 flow = normalize(flow_dir);
	float far = smoothstep(12.0, 38.0, length(VERTEX));
	// Long low swells along the current, finer ripples across them.
	vec2 uv1 = vec2(dot(wpos.xz, flow) * 0.05, dot(wpos.xz, flow.yx * vec2(-1.0, 1.0)) * 0.11) + vec2(TIME * 0.016, 0.0);
	vec2 uv2 = wpos.xz * 0.21 - flow * TIME * 0.022 + vec2(0.3, 0.1);
	vec3 n1 = texture(ripple_a, uv1).rgb * 2.0 - 1.0;
	vec3 n2 = texture(ripple_b, uv2).rgb * 2.0 - 1.0;
	vec2 slope = n1.xy * 0.8 + n2.xy * mix(0.28, 0.08, far);
	vec3 nm = normalize(vec3(slope, 2.4));

	float depth = texture(depth_tex, SCREEN_UV).r;
	vec4 behind = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	behind.xyz /= abs(behind.w) > 0.000001 ? behind.w : 0.000001;
	float thick = clamp(-behind.z + VERTEX.z, 0.0, 50.0);

	vec2 bent = SCREEN_UV + nm.xy * 0.01 * clamp(thick * 2.5, 0.0, 1.0);
	float depth2 = texture(depth_tex, bent).r;
	vec4 behind2 = INV_PROJECTION_MATRIX * vec4(bent * 2.0 - 1.0, depth2, 1.0);
	behind2.xyz /= abs(behind2.w) > 0.000001 ? behind2.w : 0.000001;
	if (-behind2.z + VERTEX.z < 0.0) {
		bent = SCREEN_UV;
	}
	float thick2 = clamp(-behind2.z + VERTEX.z, 0.0, 50.0);
	float path = mix(thick, thick2, 0.5) * 2.0;
	// The deeper the bed, the softer and greyer it looks through the water.
	vec3 bed = textureLod(screen_tex, bent, clamp(path * 5.0, 0.0, 3.5)).rgb;
	// Whatever is behind the water, never let a bad pixel through: glow
	// would spread it across the screen.
	bed = any(isnan(bed)) || any(isinf(bed)) ? vec3(0.02, 0.05, 0.05) : clamp(bed, vec3(0.0), vec3(16.0));
	bed = mix(bed, vec3(dot(bed, vec3(0.3, 0.5, 0.2))), clamp(path * 0.5, 0.0, 0.35));
	// Beer-Lambert absorption, and the green-blue light the water scatters
	// back up in place of what it absorbed.
	vec2 fuv = wpos.xz / map_size;
	float f = mix(texture(fog_a, fuv).r, texture(fog_b, fuv).r, fog_mix);
	float lit = mix(0.1, 1.0, f);
	vec3 trans = exp(-path * vec3(4.2, 1.9, 1.55));
	vec3 inscatter = vec3(0.016, 0.052, 0.052);
	vec3 body = bed * trans * vec3(0.92, 0.98, 0.96) + inscatter * (1.0 - trans) * lit;

	// Reflection of the sky: little looking straight down, more at a slant.
	vec3 nview = NORMAL + (TANGENT * nm.x + BINORMAL * nm.y) * 0.5;
	nview = length(nview) > 0.000001 ? normalize(nview) : NORMAL;
	float fres = pow(1.0 - clamp(dot(nview, VIEW), 0.0, 1.0), 4.0);
	float edge = smoothstep(0.0, 0.07, thick);
	// The sky in the water: brighter and darker where the swells tilt it,
	// in long streaks running with the current.
	float streak = texture(noise_tex, vec2(dot(wpos.xz, flow) * 0.04 - TIME * 0.01, dot(wpos.xz, vec2(flow.y, -flow.x)) * 0.5)).r;
	float tilt = clamp(dot(slope, vec2(0.6, 0.8)) * 1.6 + (streak - 0.5) * 0.9, -1.0, 1.0);
	float refl = mix(0.11, 0.55, fres) * edge * (1.0 - far * 0.3);
	vec3 sky = mix(vec3(0.12, 0.2, 0.3), vec3(0.42, 0.52, 0.62), tilt * 0.5 + 0.5);

	// A few flecks of foam where the water laps the bank, and nowhere else.
	float fn1 = texture(noise_tex, wpos.xz * 0.6 + flow * TIME * 0.02).r;
	float fn2 = texture(noise_tex, wpos.xz * 2.1 - flow * TIME * 0.035).r;
	float lap = smoothstep(0.035, 0.005, thick) * smoothstep(0.003, 0.01, thick);
	float foam = lap * smoothstep(0.7, 0.8, fn1) * smoothstep(0.5, 0.7, fn2) * 0.35 * detail;

	ALBEDO = vec3(0.78, 0.8, 0.78) * foam * lit;
	vec3 glow = (body * (1.0 - refl) + sky * refl * lit) * (1.0 - foam);
	EMISSION = any(isnan(glow)) || any(isinf(glow)) ? vec3(0.0) : clamp(glow, vec3(0.0), vec3(16.0));
	ROUGHNESS = mix(mix(0.1, 0.16, far), 0.7, foam);
	METALLIC = 0.0;
	SPECULAR = 0.5 * lit * edge;
	NORMAL_MAP = nm * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 1.0;
}
