shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
// The narrow band of trodden earth and gravel round a building's footing.
// Vertex alpha is 1 at the wall and 0 at the outer edge; the edge is broken
// up by noise so it fades into the ground instead of drawing an outline.
varying vec3 opos;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	opos = VERTEX;
}

void fragment() {
	float n = vnoise(opos.xz * 6.0) * 0.55 + vnoise(opos.xz * 17.0) * 0.3 + vnoise(opos.xz * 41.0) * 0.15;
	// Fade from the footing outwards; the noise eats into the outer half.
	float a = smoothstep(0.0, 1.0, COLOR.a);
	a = clamp(a * 1.25 - (1.0 - a) * (n - 0.35) * 1.2, 0.0, 1.0);
	a *= a;
	// Grit: specks of lighter gravel in darker, damp earth.
	float grit = step(0.72, vnoise(opos.xz * 90.0));
	ALBEDO = mix(vec3(0.13, 0.115, 0.09), vec3(0.22, 0.2, 0.165), n) + grit * 0.04;
	ROUGHNESS = 0.95;
	SPECULAR = 0.2;
	ALPHA = a * 0.62;
}
