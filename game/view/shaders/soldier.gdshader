shader_type spatial;
// Infantry. The mesh is skinned here, in the vertex stage, from a baked pose
// texture: one row per animation frame, two texels per bone (offset, then
// rotation as a quaternion). Rows are filtered, so a fractional row is a
// pose between two frames.
//   UV2  = (first bone, second bone)      UV.x = weight of the first bone
//   UV.y = roughness
//   COLOR.a picks the paint: 0.0 team colour, 0.25 camouflage in the party's
//   paint, 0.5 webbing and canvas, 0.7 skin, 0.87 gun metal, 1.0 hard parts.
// Bones 0..6 are the hips and legs (the lower layer), 7..14 the trunk, head,
// arms and weapon (the upper layer, stored relative to the hips so that any
// upper pose can ride on any lower pose).
uniform sampler2D pose_tex : filter_linear, repeat_disable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform float rows = 300.0;
uniform float inv_scale = 4.386;
uniform float relief = 1.0;
instance uniform vec3 team_color : source_color = vec3(0.2, 0.45, 0.95);
instance uniform vec3 paint : source_color = vec3(0.45, 0.48, 0.34);
instance uniform float flash = 0.0;
instance uniform float dim = 0.0;
// 0 solid, 1 gone: a body dissolves through a screen-door pattern.
instance uniform float fade = 0.0;
// Lower layer: row A, row B, weight of B, twist of the upper body (radians).
instance uniform vec4 pose_lo = vec4(0.0, 0.0, 0.0, 0.0);
// Upper layer: row A, row B, weight of B, recoil 0..1.
instance uniform vec4 pose_up = vec4(0.0, 0.0, 0.0, 0.0);

varying vec3 opos;
varying vec3 onrm;

const float KICK[8] = float[](0.12, 0.4, 0.3, 0.6, 0.9, 0.75, 1.0, 1.0);

vec3 qrot(vec4 q, vec3 v) {
	return v + 2.0 * cross(q.xyz, cross(q.xyz, v) + q.w * v);
}

void bone(float b, float row, vec3 v, vec3 n, out vec3 pv, out vec3 pn) {
	float vv = (row + 0.5) / rows;
	vec3 t = textureLod(pose_tex, vec2((b * 2.0 + 0.5) / 32.0, vv), 0.0).xyz;
	vec4 q = normalize(textureLod(pose_tex, vec2((b * 2.0 + 1.5) / 32.0, vv), 0.0));
	pv = qrot(q, v) + t;
	pn = qrot(q, n);
}

void layer(float b, vec3 rw, vec3 v, vec3 n, out vec3 pv, out vec3 pn) {
	bone(b, rw.x, v, n, pv, pn);
	if (rw.z > 0.002) {
		vec3 v2;
		vec3 n2;
		bone(b, rw.y, v, n, v2, n2);
		pv = mix(pv, v2, rw.z);
		pn = mix(pn, n2, rw.z);
	}
}

void skin(float b, vec3 v, vec3 n, out vec3 pv, out vec3 pn) {
	if (b < 6.5) {
		layer(b, pose_lo.xyz, v, n, pv, pn);
	} else {
		vec3 uv;
		vec3 un;
		layer(b, pose_up.xyz, v, n, uv, un);
		// Recoil shoves the weapon, arms and shoulders back and lifts the
		// muzzle; a hit rocks the trunk.
		float k = KICK[int(b + 0.5) - 7];
		float rc = pose_up.w;
		uv.z -= rc * k * 0.014;
		if (b > 13.5) {
			uv.y += rc * 0.07 * max(uv.z, 0.0);
		}
		float up = max(uv.y - 0.22, 0.0);
		uv.z -= (rc * 0.02 + flash * 0.05) * up;
		uv.x += flash * 0.02 * up;
		float tw = pose_lo.w * (b < 7.5 ? 0.5 : 1.0);
		float c = cos(tw);
		float s = sin(tw);
		uv = vec3(uv.x * c + uv.z * s, uv.y, uv.z * c - uv.x * s);
		un = vec3(un.x * c + un.z * s, un.y, un.z * c - un.x * s);
		layer(0.0, pose_lo.xyz, uv, un, pv, pn);
	}
}

void vertex() {
	opos = VERTEX;
	onrm = NORMAL;
	vec3 p;
	vec3 n;
	skin(UV2.x, VERTEX, NORMAL, p, n);
	if (UV.x < 0.995) {
		vec3 p2;
		vec3 n2;
		skin(UV2.y, VERTEX, NORMAL, p2, n2);
		p = mix(p2, p, UV.x);
		n = mix(n2, n, UV.x);
	}
	VERTEX = p;
	NORMAL = normalize(n);
}

void fragment() {
	if (fade > 0.0) {
		float door = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
		if (door < fade) {
			discard;
		}
	}
	float a = COLOR.a;
	vec3 col = COLOR.rgb;
	vec3 p = opos * inv_scale;
	vec3 an = abs(normalize(onrm));
	// Pattern that stays on the body: a front and a side projection, mixed.
	float side = smoothstep(0.4, 0.8, an.x);
	vec2 pa = p.xy + p.z * vec2(0.23, 0.31);
	vec2 pb = p.zy + vec2(0.37, 0.11);
	float n1 = mix(texture(noise_tex, pa * 0.55).r, texture(noise_tex, pb * 0.55).r, side);
	float n2 = mix(texture(noise_tex, pa * 0.9 + vec2(0.31, 0.67)).r, texture(noise_tex, pb * 0.9 + vec2(0.31, 0.67)).r, side);
	vec2 pc = p.xy + p.z * vec2(0.83, 0.57);
	float fine = texture(noise_tex, pc * 7.0).r;
	float weave = texture(noise_tex, pc * 29.0).r;
	float fold = texture(noise_tex, pc * 2.6 + vec2(0.5, 0.2)).r;
	float rough = UV.y;
	float metal = 0.0;
	float cloth = 0.0;
	if (a < 0.125) {
		col = team_color * COLOR.r * (0.52 + 0.14 * fine);
		cloth = 0.6;
	} else if (a < 0.375) {
		// Four-tone camouflage in the party's paint.
		vec3 base = paint * COLOR.r * 1.45;
		vec3 shade = base * vec3(0.6, 0.65, 0.56);
		vec3 earth = base * vec3(0.88, 0.78, 0.62);
		vec3 light = base * 1.1 + vec3(0.006, 0.006, 0.003);
		col = mix(base, shade, smoothstep(0.5, 0.53, n1));
		col = mix(col, earth, smoothstep(0.55, 0.58, n2) * (1.0 - smoothstep(0.6, 0.63, n1)));
		col = mix(col, light, smoothstep(0.36, 0.33, n2) * smoothstep(0.44, 0.47, n1));
		cloth = 1.0;
	} else if (a < 0.6) {
		// Webbing: rows of stitched straps.
		col *= 0.85 + 0.3 * n2;
		col *= 1.0 - 0.22 * smoothstep(0.35, 0.5, abs(fract(p.y * 26.0) - 0.5));
		cloth = 1.0;
	} else if (a < 0.8) {
		col *= 0.92 + 0.16 * fine;
	} else if (a < 0.93) {
		metal = 0.75;
		rough += (fine - 0.5) * 0.3;
	}
	// Woven cloth: fine light and dark, never an even shine.
	col *= 1.0 - cloth * 0.1 * (weave - 0.5);
	rough = clamp(rough + cloth * (weave - 0.5) * 0.25, 0.05, 1.0);
	// Dust and mud from the ground up.
	float low = smoothstep(0.55, 0.0, p.y);
	float grime = clamp(low * 0.75 + (fine - 0.5) * 0.9 * low, 0.0, 1.0);
	col = mix(col, vec3(0.05, 0.04, 0.028), grime * (0.25 + 0.3 * cloth));
	rough = mix(rough, 0.95, grime * 0.6);
	metal *= 1.0 - grime;
	// Folds and creases in the cloth, as relief on the surface.
	vec3 nrm = normalize(NORMAL);
	float h = (fold + fine * 0.15) * cloth;
	vec3 dpx = dFdx(VERTEX);
	vec3 dpy = dFdy(VERTEX);
	vec3 r1 = cross(dpy, nrm);
	vec3 r2 = cross(nrm, dpx);
	float det = dot(dpx, r1);
	vec3 grad = sign(det) * (dFdx(h) * r1 + dFdy(h) * r2);
	nrm = normalize(abs(det) * nrm - grad * 0.0022 * relief);
	NORMAL = nrm;
	// Cloth catches light at grazing angles.
	float rim = pow(1.0 - clamp(dot(nrm, VIEW), 0.0, 1.0), 3.0);
	col += col * rim * (0.5 * cloth + (a > 0.6 && a < 0.8 ? 0.35 : 0.0));
	// A body left lying takes on the colour of the ground and darkens.
	col = mix(col, vec3(0.1, 0.085, 0.06) * (0.7 + 0.6 * fine), dim * 0.55) * (1.0 - dim * 0.4);
	ALBEDO = mix(col, vec3(1.0, 0.9, 0.75), flash * 0.12);
	METALLIC = metal;
	ROUGHNESS = rough;
	SPECULAR = metal > 0.1 ? 0.5 : 0.3 - 0.1 * cloth;
	// A little light of its own and a pale edge keep the figure apart from
	// the ground it stands on.
	EMISSION = vec3(1.0, 0.8, 0.5) * flash * 0.03 + (col * 0.13 + vec3(0.5, 0.56, 0.62) * rim * 0.1) * (1.0 - dim);
}
