class_name SurveyMap
extends RefCounted
## A battlefield from above as a survey map, for the menus (the skirmish
## setup and a mission's briefing). The GPU draws it from two small images:
## the ground's colour (soft) and four masks (water, woods, roads, height).
## Each mask is cut at its middle value, so rivers, woods and roads keep
## crisp, smooth edges at any size, and the heights give contour lines.
## Maps are made once per key and kept.

const SHADER := "shader_type canvas_item;
uniform sampler2D ground : filter_linear;
uniform sampler2D mask : filter_linear;
uniform vec2 cells = vec2(96.0);
uniform vec2 near_n = vec2(-0.7, 0.7);
uniform float near_tint = 0.16;
uniform float rim_k = 0.7;
float cut(float v, float t) { float w = max(fwidth(v), 1e-4) * 0.8; return smoothstep(t - w, t + w, v); }
void fragment() {
	vec4 m = texture(mask, UV);
	vec4 g = texture(ground, UV);
	vec3 c = g.rgb;
	vec2 px = 1.0 / cells;
	float hl = texture(mask, UV - px).a;
	float hr = texture(mask, UV + px).a;
	c *= clamp(1.0 + (hl - hr) * 2.4 + m.a * 0.3, 0.8, 1.35);
	float wood = cut(m.g, 0.5);
	c = mix(c, vec3(0.2, 0.24, 0.17), wood * 0.6);
	float h = m.a * 4.0;
	float f = abs(fract(h + 0.5) - 0.5) / max(fwidth(h), 1e-4);
	float contour = (1.0 - clamp(f - 0.4, 0.0, 1.0)) * step(0.06, m.a);
	c = mix(c, vec3(0.3, 0.34, 0.31), contour * 0.55);
	float road = cut(m.b, 0.5);
	float core = cut(m.b, 0.7);
	c = mix(c, vec3(0.3, 0.31, 0.28), road * 0.9);
	c = mix(c, vec3(0.56, 0.56, 0.5), core * 0.9);
	// The edge of the open ground, where rock begins.
	float rim = 1.0 - smoothstep(0.0, max(fwidth(g.a), 1e-4) * 1.6, abs(g.a - 0.5));
	c = mix(c, vec3(0.47, 0.518, 0.486), rim * rim_k);
	float water = cut(m.r, 0.5);
	c = mix(c, vec3(0.13, 0.3, 0.42), water);
	float bank = 1.0 - smoothstep(0.0, max(fwidth(m.r), 1e-4) * 1.8, abs(m.r - 0.5));
	c = mix(c, vec3(0.62, 0.82, 0.95), bank * 0.9);
	float near = smoothstep(0.0, 0.02, dot(UV - vec2(0.5), near_n) - 0.04) * (1.0 - water);
	c = mix(c, vec3(0.2, 0.36, 0.62), near * near_tint);
	COLOR = vec4(c, 1.0);
}
"

## The game's own picture of a battlefield from above, finished as a
## survey: its fine detail softened and greyed a little (so repeated trees
## and rocks stop reading as a tiled texture), rock held back and open
## ground lifted, and the lines that matter drawn crisp over it from the
## same masks as the drawn survey: road, water's edge, the foot of the
## rock, contours.
const PHOTO_SHADER := "shader_type canvas_item;
uniform sampler2D photo : filter_linear_mipmap;
uniform sampler2D ground : filter_linear;
uniform sampler2D mask : filter_linear;
float cut(float v, float t) { float w = max(fwidth(v), 1e-4) * 0.8; return smoothstep(t - w, t + w, v); }
void fragment() {
	vec4 m = texture(mask, UV);
	vec4 g = texture(ground, UV);
	vec2 t = 1.6 / vec2(textureSize(photo, 0));
	vec3 p = (texture(photo, UV).rgb * 2.0 + texture(photo, UV + vec2(t.x, 0.0)).rgb + texture(photo, UV - vec2(t.x, 0.0)).rgb
		+ texture(photo, UV + vec2(0.0, t.y)).rgb + texture(photo, UV - vec2(0.0, t.y)).rgb
		+ texture(photo, UV + t).rgb + texture(photo, UV - t).rgb) / 8.0;
	float l = dot(p, vec3(0.299, 0.587, 0.114));
	p = mix(vec3(l), p, 0.74);
	p = mix(vec3(0.33, 0.36, 0.34), p, 0.82);
	float rock = smoothstep(0.3, 0.7, g.a);
	p = mix(p, vec3(l * 0.5 + 0.07, l * 0.5 + 0.085, l * 0.5 + 0.085), rock * 0.72);
	p *= 1.0 + (1.0 - rock) * 0.1;
	float wood = cut(m.g, 0.5) * (1.0 - rock);
	p = mix(p, vec3(0.13, 0.19, 0.13), wood * 0.38);
	float h = m.a * 4.0;
	float f = abs(fract(h + 0.5) - 0.5) / max(fwidth(h), 1e-4);
	float contour = (1.0 - clamp(f - 0.4, 0.0, 1.0)) * step(0.06, m.a);
	p = mix(p, vec3(0.62, 0.66, 0.62), contour * 0.16);
	float road = cut(m.b, 0.5);
	float core = cut(m.b, 0.72);
	p = mix(p, vec3(0.3, 0.29, 0.26), road * 0.5);
	p = mix(p, vec3(0.86, 0.84, 0.76), core * 0.78);
	float rim = 1.0 - smoothstep(0.0, max(fwidth(g.a), 1e-4) * 1.6, abs(g.a - 0.5));
	p = mix(p, vec3(0.74, 0.77, 0.72), rim * 0.5);
	float water = cut(m.r, 0.5);
	p = mix(p, vec3(0.15, 0.31, 0.43), water * 0.7);
	float bank = 1.0 - smoothstep(0.0, max(fwidth(m.r), 1e-4) * 1.8, abs(m.r - 0.5));
	p = mix(p, vec3(0.62, 0.82, 0.95), bank * 0.75);
	COLOR = vec4(p, 1.0);
}
"

static var _made: Dictionary = {}   ## key -> {"mat", "tex", "cells"}


## The battlefield as the game itself draws it, seen straight down
## (res://assets/maps/<map>.jpg, made by tools/map_render.gd): {"tex",
## "mat": null, "cells"}; the drawn survey when there is no picture.
static func rendered(map_key: String, md: MapData, near_side: bool = true, rim: float = 0.7) -> Dictionary:
	var path := "res://assets/maps/%s.jpg" % map_key
	if not ResourceLoader.exists(path):
		return make(map_key, md, near_side, rim)
	var key := map_key + "|photo"
	if not _made.has(key):
		# The picture, finished as a survey with the drawn survey's own masks.
		var base := make(map_key, md, near_side, rim)
		var drawn: ShaderMaterial = base["mat"]
		var sh := Shader.new()
		sh.code = PHOTO_SHADER
		var mat := ShaderMaterial.new()
		mat.shader = sh
		mat.set_shader_parameter("photo", load(path))
		mat.set_shader_parameter("ground", drawn.get_shader_parameter("ground"))
		mat.set_shader_parameter("mask", drawn.get_shader_parameter("mask"))
		_made[key] = {"tex": load(path), "mat": mat, "cells": Vector2(md.w, md.h)}
	return _made[key]


## The size a map of `md`'s shape takes inside a square `side` across: its
## own proportions, the longer way filling the square. (A valley twice as
## long as it is wide is shown so, not pulled out to a square.)
static func shape(md: MapData, side: float) -> Vector2:
	var longest := float(maxi(md.w, md.h))
	return Vector2(floorf(side * float(md.w) / longest), floorf(side * float(md.h) / longest))


## The map for `key`, made from `md` the first time: {"mat": ShaderMaterial,
## "tex": Texture2D, "cells": Vector2}. With `near_side`, the half of the
## map nearer the first start is tinted blue (your side of the line).
static func make(key: String, md: MapData, near_side: bool = true, rim: float = 0.7) -> Dictionary:
	if _made.has(key):
		return _made[key]
	var grass := Color(0.172, 0.206, 0.196)
	var wood := PackedFloat32Array()
	var wet := PackedFloat32Array()
	wood.resize(md.w * md.h)
	wet.resize(md.w * md.h)
	for i in md.w * md.h:
		var tt := md.terrain[i]
		wood[i] = 1.0 if tt == Tables.T_WOODS else 0.0
		wet[i] = 1.0 if (tt == Tables.T_WATER or tt == Tables.T_FORD or tt == Tables.T_BRIDGE) else 0.0
	# Woods as coherent masses: the cells are averaged three times, so lone
	# trees drop out and stands merge before the shader cuts the edge.
	wood = soften(md, soften(md, soften(md, wood)))
	wet = soften(md, wet)
	var road := PackedFloat32Array()
	road.resize(md.w * md.h)
	for i in md.w * md.h:
		var t2 := md.terrain[i]
		road[i] = 1.0 if (t2 == Tables.T_ROAD or t2 == Tables.T_BRIDGE) else 0.0
	road = soften(md, soften(md, road))
	var hgt := PackedFloat32Array()
	hgt.resize(md.w * md.h)
	for i in md.w * md.h:
		hgt[i] = float(md.height[i])
	hgt = soften(md, soften(md, hgt))
	var gpx := PackedByteArray()
	var mpx := PackedByteArray()
	gpx.resize(md.w * md.h * 4)
	mpx.resize(md.w * md.h * 4)
	for y in md.h:
		for x in md.w:
			var i := md.idx(x, y)
			var t := md.terrain[i]
			var gc := grass
			if t == Tables.T_ROCK:
				gc = Color(0.085, 0.1, 0.095)
			elif t == Tables.T_MUD:
				gc = Color(0.17, 0.17, 0.14)
			elif t == Tables.T_RUBBLE:
				gc = Color(0.2, 0.2, 0.19)
			for ch in 3:
				gpx[i * 4 + ch] = int(gc[ch] * 255.0)
			gpx[i * 4 + 3] = 255 if t == Tables.T_ROCK else 0
			mpx[i * 4] = int(clampf(wet[i] * 1.1, 0.0, 1.0) * 255.0)
			mpx[i * 4 + 1] = int(clampf(wood[i] * 1.25, 0.0, 1.0) * 255.0)
			mpx[i * 4 + 2] = int(clampf(road[i] * 1.2, 0.0, 1.0) * 255.0)
			mpx[i * 4 + 3] = clampi(int(hgt[i] * 64.0), 0, 255)
	var sh := Shader.new()
	sh.code = SHADER
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("ground", ImageTexture.create_from_image(Image.create_from_data(md.w, md.h, false, Image.FORMAT_RGBA8, gpx)))
	var mask := ImageTexture.create_from_image(Image.create_from_data(md.w, md.h, false, Image.FORMAT_RGBA8, mpx))
	mat.set_shader_parameter("mask", mask)
	mat.set_shader_parameter("cells", Vector2(md.w, md.h))
	if md.starts.size() > 0:
		mat.set_shader_parameter("near_n", (Vector2(md.starts[0]) / Vector2(md.w, md.h) - Vector2(0.5, 0.5)).normalized())
	mat.set_shader_parameter("near_tint", 0.16 if near_side else 0.0)
	mat.set_shader_parameter("rim_k", rim)
	var out := {"mat": mat, "tex": mask, "cells": Vector2(md.w, md.h)}
	_made[key] = out
	return out


## A box showing the map at `size`, with a fine grid, a hairline frame and
## amber corner ticks; `overlay` (a Callable taking the overlay Control and
## the cell-to-pixel scale) draws the marks on top.
static func view(m: Dictionary, size: Vector2, overlay: Callable, fit: bool = false) -> Control:
	var box := Control.new()
	box.custom_minimum_size = size
	box.clip_contents = true
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var cells0: Vector2 = m["cells"]
	var inner := Rect2(Vector2.ZERO, size)
	if fit:
		# The whole battlefield in proportion, centred; survey grid round it.
		var sc := minf(size.x / cells0.x, size.y / cells0.y)
		inner = Rect2(((size - cells0 * sc) * 0.5).floor(), (cells0 * sc).floor())
		var bg := Control.new()
		bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bg.draw.connect(func() -> void:
			bg.draw_rect(Rect2(Vector2.ZERO, bg.size), Color(0.07, 0.085, 0.09, 0.85))
			for g in range(1, 10):
				var t := float(g) / 10.0
				bg.draw_line(Vector2(bg.size.x * t, 0), Vector2(bg.size.x * t, bg.size.y), Color(1, 1, 1, 0.013), 1.0)
				bg.draw_line(Vector2(0, bg.size.y * t), Vector2(bg.size.x, bg.size.y * t), Color(1, 1, 1, 0.013), 1.0))
		box.add_child(bg)
	var tr := TextureRect.new()
	tr.texture = m["tex"]
	tr.material = m["mat"]
	if m["mat"] == null:
		tr.modulate = Color(0.9, 0.92, 0.92)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_SCALE
	tr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr.position = inner.position
	tr.size = inner.size
	if not fit:
		tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.add_child(tr)
	var over := Control.new()
	over.mouse_filter = Control.MOUSE_FILTER_IGNORE
	over.position = inner.position
	over.size = inner.size
	if not fit:
		over.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.add_child(over)
	var frame := Control.new()
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(frame)
	frame.draw.connect(func() -> void:
		var fz := frame.size
		frame.draw_rect(Rect2(Vector2.ZERO, fz), Color(1, 1, 1, 0.24), false, 1.0)
		for e: Vector2 in [Vector2(0, 0), Vector2(fz.x, 0), Vector2(0, fz.y), fz]:
			var dx := 14.0 if e.x == 0.0 else -14.0
			var dy := 14.0 if e.y == 0.0 else -14.0
			frame.draw_line(e, e + Vector2(dx, 0), MenuKit.TICK, 2.0)
			frame.draw_line(e, e + Vector2(0, dy), MenuKit.TICK, 2.0))
	var cells: Vector2 = m["cells"]
	over.draw.connect(func() -> void:
		var sz := over.size
		for g in range(1, 4):
			var t := float(g) / 4.0
			over.draw_line(Vector2(sz.x * t, 0), Vector2(sz.x * t, sz.y), Color(1, 1, 1, 0.07), 1.0)
			over.draw_line(Vector2(0, sz.y * t), Vector2(sz.x, sz.y * t), Color(1, 1, 1, 0.07), 1.0)
			# Ticks on the frame where the lines meet it.
			for e: float in [0.0, 1.0]:
				over.draw_line(Vector2(sz.x * t, sz.y * e), Vector2(sz.x * t, sz.y * e + (6.0 if e == 0.0 else -6.0)), Color(1, 1, 1, 0.4), 1.0)
				over.draw_line(Vector2(sz.x * e, sz.y * t), Vector2(sz.x * e + (6.0 if e == 0.0 else -6.0), sz.y * t), Color(1, 1, 1, 0.4), 1.0)
		overlay.call(over, sz / cells))
	return box


## A 3 x 3 average of a cell field, to round off stepped edges.
static func soften(md: MapData, f: PackedFloat32Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(f.size())
	for y in md.h:
		for x in md.w:
			var sum := 0.0
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					sum += f[md.idx(clampi(x + dx, 0, md.w - 1), clampi(y + dy, 0, md.h - 1))]
			out[md.idx(x, y)] = sum / 9.0
	return out
