shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, shadows_disabled, skip_vertex_transform;
// Marks vehicles leave on the ground, drawn from one ring-buffer MultiMesh
// and never updated after they are written. Each instance is a flat quad
// as wide as the vehicle and one step long; the two wheel or track lines
// are drawn inside it, with the ground between them left alone.
// Colour = tint and strength. Custom: x = birth time, y = lifetime,
// z = style (0 two tyre lines, 1 two track belts, 2 spreading ripple;
// plus 4 when the ground is vegetation, which is pressed flat and torn
// to the soil only in places), w = wetness (shine).
uniform float now = 0.0;
uniform float additive = 0.0;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
varying vec4 tint;
varying vec4 data;
varying float age;
varying float along;
varying vec3 wpos;

void vertex() {
	tint = COLOR;
	data = INSTANCE_CUSTOM;
	age = clamp((now - data.x) / max(data.y, 0.01), 0.0, 1.0);
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	along = dot(wpos, normalize(MODEL_MATRIX[2].xyz));
	if (mod(data.z, 4.0) > 1.5) {
		// Ripples spread as they age.
		VERTEX.xz *= 0.3 + age * 1.4;
	}
	if (now - data.x >= data.y) {
		VERTEX = vec3(0.0);
	}
	// Drawn a hair towards the eye, so small bumps in the ground never cut
	// through a mark.
	VERTEX = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX += normalize(-VERTEX) * 0.035;
	NORMAL = normalize((MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float al;
	float style = mod(data.z, 4.0);
	bool veg = data.z > 3.5;
	vec3 col = tint.rgb;
	float n = texture(noise_tex, wpos.xz * 0.9).r;
	float n2 = texture(noise_tex, wpos.xz * 3.7 + 0.31).r;
	if (style < 1.5) {
		bool belt = style > 0.5;
		// Each line's half width as a share of the half width of the quad.
		float half_w = belt ? 0.2 : 0.14;
		float centre = 1.0 - half_w * 1.15;
		float dx = abs(UV.x - 0.5) * 2.0;
		// Broken, uneven edges.
		float off = abs(dx - centre) + (n2 - 0.5) * 0.16 + (n - 0.5) * 0.06;
		float strip = smoothstep(half_w, half_w * 0.75, off);
		// Soil squeezed out along the outer edge of each line.
		float berm = smoothstep(half_w * 1.5, half_w * 1.1, off) * (1.0 - strip) * step(centre, dx + 0.02);
		// Track shoes leave fine cross bars, tyres a herringbone: faint,
		// a texture in the rut rather than a pattern on top of it.
		float freq = belt ? 19.0 : 24.0;
		float ph = belt ? fract(along * freq) : fract(along * freq + abs(dx - centre) * 4.0);
		float pat = smoothstep(0.3, 0.5, ph) * smoothstep(0.9, 0.7, ph);
		if (veg) {
			// Pressed grass, torn through to soil where the noise says so.
			float torn = smoothstep(0.55, 0.7, n * 0.7 + n2 * 0.5 + (belt ? 0.08 : -0.05));
			col = mix(tint.rgb, vec3(0.04, 0.03, 0.02), torn) * (0.92 + 0.16 * pat);
			// Grass springs back in places: the line comes and goes.
			float patchy = smoothstep(0.32, 0.6, texture(noise_tex, wpos.xz * 1.7 + 0.71).r);
			al = strip * mix(0.45, 1.0, torn) * (0.45 + 0.55 * max(patchy, torn));
		} else {
			col = tint.rgb * (0.9 + 0.2 * pat);
			al = strip * (0.85 + 0.15 * pat) * (0.8 + 0.4 * n);
			// Soil squeezed out along the outer edge: a faint lip.
			col = mix(col, tint.rgb * 1.3, berm);
			al = max(al, berm * 0.18);
		}
		// Fresh marks are sharp; old ones soften away. Steps meet end to
		// end, with only a hair of feathering, so the lines run unbroken.
		al *= (1.0 - smoothstep(0.55, 1.0, age)) * smoothstep(0.0, 0.025, UV.y) * smoothstep(1.0, 0.975, UV.y);
	} else {
		float d = length(UV - 0.5) * 2.0;
		al = smoothstep(0.62, 0.8, d) * smoothstep(1.0, 0.86, d) * (1.0 - age) * (0.6 + 0.6 * n);
	}
	ALBEDO = col;
	ALPHA = clamp(al * tint.a, 0.0, 1.0);
	ROUGHNESS = mix(0.96, 0.18, data.w);
	SPECULAR = mix(0.2, 0.6, data.w);
}
