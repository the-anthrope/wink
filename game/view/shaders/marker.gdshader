shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
// Flat ground markers and floating bars, drawn from one MultiMesh.
// custom.x: 0 ring, 1 square, 2 bar (custom.y = fill), 3 pulse ring
// (custom.y = age 0..1), 4 blast mark (custom.y = birth time, custom.z =
// lifetime or 0 for ever, custom.w = picture in decal_tex; colour = the
// soil it throws out, alpha = strength).
uniform float billboard = 0.0;
uniform float now = 0.0;
uniform sampler2D decal_tex : filter_linear_mipmap, repeat_disable;
varying vec4 tint;
varying vec4 data;

void vertex() {
	tint = COLOR;
	data = INSTANCE_CUSTOM;
	if (billboard > 0.5) {
		float sx = length(MODEL_MATRIX[0].xyz);
		float sy = length(MODEL_MATRIX[2].xyz);
		vec3 centre = MODEL_MATRIX[3].xyz;
		vec3 right = INV_VIEW_MATRIX[0].xyz;
		vec3 up = INV_VIEW_MATRIX[1].xyz;
		vec3 world = centre + right * VERTEX.x * sx - up * VERTEX.z * sy;
		VERTEX = (inverse(MODEL_MATRIX) * vec4(world, 1.0)).xyz;
	}
}

void fragment() {
	vec2 c = UV - 0.5;
	float d = length(c) * 2.0;
	vec3 col = tint.rgb;
	float al = tint.a;
	if (data.x < 0.5) {
		// A fine line with a soft glow outside it and a faint wash inside:
		// it marks the unit without sitting on the ground like a hoop.
		float aa = max(fwidth(d), 0.002);
		float line = 1.0 - smoothstep(0.035, 0.035 + aa * 1.5, abs(d - 0.84));
		float glow = (1.0 - smoothstep(0.84, 1.0, d)) * step(0.84, d) * 0.35;
		float wash = smoothstep(0.2, 0.84, d) * step(d, 0.84) * 0.1;
		col = mix(col, vec3(1.0), line * 0.25);
		al *= max(line, max(glow, wash));
	} else if (data.x < 1.5) {
		float box = max(abs(c.x), abs(c.y)) * 2.0;
		float aa = max(fwidth(box), 0.002);
		float edge = smoothstep(0.9 - aa, 0.9, box) * (1.0 - smoothstep(0.96, 0.96 + aa, box));
		if (data.z > 0.5) {
			// A selected building: corner brackets, not a filled tile.
			float corner = step(0.28, min(abs(c.x), abs(c.y)) * 2.0);
			al *= edge * corner;
		} else {
			al *= max(edge * 0.95, 0.16 * step(box, 0.9));
		}
	} else if (data.x < 2.5) {
		// Health: a slim bar in a fine dark frame, the empty part see-through,
		// ticks every tenth so damage reads at a glance.
		float fw = max(fwidth(UV.y), 0.001) * 1.5;
		float inner = step(abs(c.y), 0.5 - fw * 1.2) * step(abs(c.x), 0.49);
		float fill = step(UV.x, 0.01 + data.y * 0.98);
		float tick = step(0.9, fract(UV.x * 10.0 + 0.05)) * 0.35;
		vec3 lit = col * (1.12 - 0.35 * (UV.y));
		col = mix(vec3(0.03), mix(lit, lit * 0.55, tick), inner * fill);
		al *= mix(0.78, 0.95, inner * fill);
		al *= mix(1.0, 0.55, inner * (1.0 - fill));
	} else if (data.x < 3.5) {
		float r = data.y;
		al *= smoothstep(r - 0.16, r - 0.05, d) * smoothstep(r + 0.03, r - 0.05, d) * (1.0 - r);
	} else {
		// A scorched bowl, soil thrown out around it in rays and clods,
		// fading back into the ground over its lifetime.
		vec4 s = texture(decal_tex, vec2((UV.x + mod(floor(data.w), 2.0)) * 0.5, UV.y));
		float k = data.z > 0.0 ? clamp((now - data.y) / data.z, 0.0, 1.0) : 0.0;
		col = tint.rgb * (0.6 + 0.8 * s.b);
		col = mix(col, vec3(0.03, 0.027, 0.024), s.r * 0.88);
		al *= s.a * (1.0 - smoothstep(0.55, 1.0, k));
	}
	ALBEDO = col;
	ALPHA = al;
}
