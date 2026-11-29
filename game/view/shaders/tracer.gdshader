shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, skip_vertex_transform, shadows_disabled;
// A streak flying from origin to origin + basis.x. basis.y = (width, streak
// length in world units, head size), basis.z = (start, flight time, -).
// The streak is a thin hot line: brightest at its head, fading out along
// its tail, so a burst of fire reads as fast, thin, separate rounds.
uniform float now = 0.0;
varying vec4 tint;
varying float live;
varying float fade;

void vertex() {
	vec3 p0 = MODEL_MATRIX[3].xyz;
	vec3 path = MODEL_MATRIX[0].xyz;
	vec3 tm = MODEL_MATRIX[2].xyz;
	float width = MODEL_MATRIX[1].x;
	float plen = max(length(path), 0.001);
	float share = MODEL_MATRIX[1].y / plen;
	float t = (now - tm.x) / max(tm.y, 0.001);
	live = (t >= 0.0 && t <= 1.0 + share) ? 1.0 : 0.0;
	float head = clamp(t, 0.0, 1.0);
	float tail = clamp(t - share, 0.0, 1.0);
	// The tail catches up with the head when it lands.
	fade = clamp((head - tail) / max(share, 0.001), 0.0, 1.0);
	float s = mix(tail, head, VERTEX.x + 0.5);
	vec3 pos = p0 + path * s;
	vec4 view = VIEW_MATRIX * vec4(pos, 1.0);
	vec3 dir_v = (VIEW_MATRIX * vec4(path, 0.0)).xyz;
	vec2 side = normalize(vec2(-dir_v.y, dir_v.x) + vec2(0.00001));
	view.xy += side * VERTEX.y * width * live;
	VERTEX = view.xyz;
	NORMAL = vec3(0.0, 0.0, 1.0);
	tint = COLOR;
}

void fragment() {
	// A thin white-hot core inside a soft warm halo, tapered at the tail.
	float across = abs(UV.y - 0.5) * 2.0;
	float core = exp(-across * across * 12.0);
	float halo = exp(-across * across * 2.5) * 0.3;
	float along = UV.x;
	float hot = along * along * along;
	vec3 col = mix(tint.rgb * 0.8, vec3(2.6, 2.1, 1.5), hot * core);
	ALBEDO = col;
	ALPHA = (core + halo) * smoothstep(0.0, 0.7, along) * live * tint.a * (0.35 + 0.65 * fade);
}
