shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
// Lines and areas drawn on the ground: build areas, weapon reach, sight.
// Vertex colour is the colour; UV.y runs across a line (0 to 1) and is
// 0.5 everywhere on a filled area, so lines get soft edges and fills do not.
varying vec4 col;

void vertex() {
	col = COLOR;
}

void fragment() {
	float across = abs(UV.y - 0.5) * 2.0;
	ALBEDO = col.rgb;
	ALPHA = col.a * smoothstep(1.0, 0.45, across);
}
