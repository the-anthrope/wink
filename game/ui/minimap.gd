class_name Minimap
extends Control
## The whole field at a glance. Tap or drag on it to move the camera. The
## land is always drawn (it is known ground; fog of war only greys it), lit
## from the north-west so hills read; what your forces see now is full
## colour, what they saw before is dimmer, the rest is dim and grey.
##
## Cheap to keep up: the three looks of the land are made once, and the GPU
## picks between them per cell from the team's visibility bytes, so no
## per-cell work runs in script. Unit marks redraw ten times a second; only
## the camera frame redraws every frame.

var battle: Battle
var _map: TextureRect
var _fog: ImageTexture
var _marks: Control   ## Buildings and units, redrawn at 10 Hz.
var _view: Control    ## Camera frame, pings, zoom readout, every frame.
var _next_fog: float = 0.0
var _next_marks: float = 0.0
var _pings: Array[Dictionary] = []

const PAD := 3.0
## A flat map palette: open ground, road, woods, mud, water, ford, ruins,
## rock, bridge. Close in value so units and buildings stand out on it.
const COLORS: Array[Color] = [
	Color(0.47, 0.52, 0.35), Color(0.74, 0.67, 0.5), Color(0.2, 0.3, 0.18), Color(0.5, 0.44, 0.32), Color(0.18, 0.36, 0.5),
	Color(0.34, 0.5, 0.55), Color(0.42, 0.4, 0.37), Color(0.36, 0.36, 0.35), Color(0.78, 0.74, 0.64)
]
const UNSEEN := Color(0.12, 0.135, 0.14)

const FOG_SHADER := "shader_type canvas_item;
uniform sampler2D past_tex : filter_linear;
uniform sampler2D dark_tex : filter_linear;
uniform sampler2D fog_tex : filter_nearest;
void fragment() {
	int v = int(round(texture(fog_tex, UV).r * 255.0));
	vec3 c = texture(dark_tex, UV).rgb;
	if ((v & 2) != 0) {
		c = texture(TEXTURE, UV).rgb;
	} else if (v != 0) {
		c = texture(past_tex, UV).rgb;
	}
	COLOR = vec4(c, 1.0);
}
"


func setup(b: Battle) -> void:
	battle = b
	var wd := b.world
	var n := wd.w * wd.h
	var lit := PackedByteArray()
	var past := PackedByteArray()
	var dark := PackedByteArray()
	lit.resize(n * 3)
	past.resize(n * 3)
	dark.resize(n * 3)
	for y in wd.h:
		for x in wd.w:
			var i := y * wd.w + x
			var c := COLORS[wd.terrain[i]]
			if wd.height[i] > 0:
				c = c.lightened(0.12)
			# Hill shading: brighter on slopes facing the north-west light.
			var nw := float(wd.height[maxi(0, y - 1) * wd.w + maxi(0, x - 1)])
			var se := float(wd.height[mini(wd.h - 1, y + 1) * wd.w + mini(wd.w - 1, x + 1)])
			var shade := clampf(1.0 + (nw - se) * -0.14, 0.82, 1.18)
			c = Color(c.r * shade, c.g * shade, c.b * shade)
			var grey := c.get_luminance()
			var seen := c.lerp(Color(grey, grey, grey), 0.3) * 0.74
			# Never seen: the land's shape only, faint, on an even slate.
			var unseen := UNSEEN.lerp(c.lerp(Color(grey, grey, grey), 0.5), 0.38)
			for ch in 3:
				lit[i * 3 + ch] = int(clampf(c[ch], 0.0, 1.0) * 255.0)
				past[i * 3 + ch] = int(clampf(seen[ch], 0.0, 1.0) * 255.0)
				dark[i * 3 + ch] = int(clampf(unseen[ch], 0.0, 1.0) * 255.0)
	var shader := Shader.new()
	shader.code = FOG_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("past_tex", ImageTexture.create_from_image(Image.create_from_data(wd.w, wd.h, false, Image.FORMAT_RGB8, past)))
	mat.set_shader_parameter("dark_tex", ImageTexture.create_from_image(Image.create_from_data(wd.w, wd.h, false, Image.FORMAT_RGB8, dark)))
	_fog = ImageTexture.create_from_image(Image.create_from_data(wd.w, wd.h, false, Image.FORMAT_L8, wd.vis[wd.s_team[battle.side]]))
	mat.set_shader_parameter("fog_tex", _fog)
	_map = TextureRect.new()
	_map.texture = ImageTexture.create_from_image(Image.create_from_data(wd.w, wd.h, false, Image.FORMAT_RGB8, lit))
	_map.material = mat
	_map.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_map.stretch_mode = TextureRect.STRETCH_SCALE
	_map.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_map.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_map.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_map.offset_left = PAD
	_map.offset_top = PAD
	_map.offset_right = -PAD
	_map.offset_bottom = -PAD
	add_child(_map)
	_marks = _layer(_draw_marks)
	_view = _layer(_draw_view)


func _layer(painter: Callable) -> Control:
	var c := Control.new()
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.draw.connect(painter)
	add_child(c)
	return c


func ping(world_pos: Vector3) -> void:
	_pings.append({"p": Vector2(world_pos.x, world_pos.z), "t": 0.0})


func _process(dt: float) -> void:
	if battle == null:
		return
	var wd := battle.world
	_next_fog -= dt
	if _next_fog <= 0.0:
		_next_fog = 0.25
		_fog.update(Image.create_from_data(wd.w, wd.h, false, Image.FORMAT_L8, wd.vis[wd.s_team[battle.side]]))
	_next_marks -= dt
	if _next_marks <= 0.0:
		_next_marks = 0.1
		_marks.queue_redraw()
	for p in _pings:
		p["t"] = float(p["t"]) + dt
	_pings = _pings.filter(func(p: Dictionary) -> bool: return float(p["t"]) < 3.0)
	_view.queue_redraw()


## The map area inside the frame.
func _map_rect() -> Rect2:
	return Rect2(Vector2(PAD, PAD), size - Vector2(PAD, PAD) * 2.0)


func _draw() -> void:
	draw_style_box(UiKit.flat(Color(0.03, 0.035, 0.04, 0.96), Color(1, 1, 1, 0.12), 8), Rect2(Vector2.ZERO, size))


## Structures as their footprint in pale stone, outlined and only tinted
## toward the team, so they never read as units; walls as small grey
## blocks; command buildings with a team-coloured mark in the middle. Units are solid team colour: a soldier one
## pixel, a vehicle a 4 x 4 square.
func _draw_marks() -> void:
	if battle == null:
		return
	var wd := battle.world
	var r := _map_rect()
	var s := r.size / Vector2(wd.w, wd.h)
	var o := r.position
	var outline := Color(0.02, 0.02, 0.02, 0.9)
	var stone := Color(0.86, 0.87, 0.85)
	for b in wd.b_top:
		if wd.b_hp[b] <= 0 or not battle.view.bld_visible(b):
			continue
		var t := wd.b_type[b]
		var team: Color = Parties.LIST[wd.s_party[wd.b_side[b]]]["team"]
		var bs := float(wd.bc_size[t])
		var br := Rect2(o + Vector2(wd.b_x[b], wd.b_y[b]) * s, Vector2(bs, bs) * s)
		if t == Tables.B_WALL:
			_marks.draw_rect(br.grow(-0.2), Color(0.62, 0.62, 0.6).lerp(team, 0.25))
			continue
		# Pale and outlined, only tinted toward the team: a block, not a unit.
		_marks.draw_rect(br.grow(1.0), outline)
		var fill := stone.lerp(team, 0.28)
		if wd.b_done[b] == 0:
			fill = fill.darkened(0.35)
		_marks.draw_rect(br, fill)
		if t == Tables.B_HQ or t == Tables.B_POST:
			var c := br.get_center().floor()
			_marks.draw_rect(Rect2(c - Vector2(1, 1), Vector2(2, 2)), team.darkened(0.25))
	for i in wd.u_top:
		if wd.u_hp[i] <= 0 or not battle.view.unit_visible(i):
			continue
		# Deep and saturated, not pale: a soldier is one pixel, and has to
		# stand out from the ground and from the pale blocks of buildings.
		var team: Color = Parties.LIST[wd.s_party[wd.u_side[i]]]["team"]
		var col := Color.from_hsv(team.h, minf(1.0, team.s * 1.25 + 0.3), clampf(team.v * 1.05, 0.0, 1.0))
		var p := (o + Vector2(wd.u_x[i] + 0.5, wd.u_y[i] + 0.5) * s).floor()
		if wd.uc_kind[wd.u_cls[i]] == Tables.KIND_INF:
			_marks.draw_rect(Rect2(p, Vector2(1, 1)), col)
		else:
			_marks.draw_rect(Rect2(p - Vector2(2, 2), Vector2(4, 4)), col)


func _draw_view() -> void:
	if battle == null:
		return
	var wd := battle.world
	var r := _map_rect()
	var s := r.size / Vector2(wd.w, wd.h)
	var o := r.position
	# The part of the field on screen, as a plain rectangle (the owner's
	# ruling: "the minimap rendered section must be a rect not a trapezium").
	var vr := get_viewport().get_visible_rect().size
	var lo := Vector2(1e9, 1e9)
	var hi := Vector2(-1e9, -1e9)
	for corner: Vector2 in [Vector2(0, 0), Vector2(vr.x, 0), vr, Vector2(0, vr.y)]:
		var g := battle.rig.ground_at(corner)
		var q := o + Vector2(clampf(g.x, 0, wd.w), clampf(g.z, 0, wd.h)) * s
		lo = lo.min(q)
		hi = hi.max(q)
	_view.draw_rect(Rect2(lo, hi - lo), Color(0, 0, 0, 0.55), false, 3.5)
	_view.draw_rect(Rect2(lo, hi - lo), Color(1, 1, 1, 0.95), false, 1.6)
	for p in _pings:
		var t: float = p["t"]
		var k := fmod(t, 1.0)
		_view.draw_arc(o + (p["p"] as Vector2) * s, 4.0 + k * 22.0, 0, TAU, 24, Color(1.0, 0.3, 0.25, 1.0 - k), 3.0, true)
	# Zoom readout in the top corner, so the figure has a meaning beside it.
	var f := UiKit.bold()
	var txt := "%d%%" % battle.rig.zoom_pct()
	var tw := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	var chip := Rect2(Vector2(r.end.x - tw - 30.0, r.position.y + 3.0), Vector2(tw + 27.0, 20))
	_view.draw_style_box(UiKit.flat(Color(0, 0, 0, 0.62), Color(0, 0, 0, 0), 4), chip)
	UiKit.draw_icon(_view, "zoom", chip.position + Vector2(11, 10), 13.0, UiKit.DIM)
	_view.draw_string(f, chip.position + Vector2(21, 15), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, UiKit.INK)


func _gui_input(event: InputEvent) -> void:
	var pos := Vector2(-1, -1)
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		pos = (event as InputEventMouseButton).position
	elif event is InputEventMouseMotion and (event as InputEventMouseMotion).button_mask & MOUSE_BUTTON_MASK_LEFT != 0:
		pos = (event as InputEventMouseMotion).position
	if pos.x >= 0.0:
		var wd := battle.world
		var r := _map_rect()
		var wp := ((pos - r.position) / r.size).clamp(Vector2.ZERO, Vector2.ONE) * Vector2(wd.w, wd.h)
		battle.rig.jump_to(Vector3(wp.x, 0, wp.y), event is InputEventMouseMotion)
		battle.note_ui("minimap")
		accept_event()
