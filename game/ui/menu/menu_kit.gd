class_name MenuKit
extends RefCounted
## The pieces the front-end menus are built from: the big list on the main
## screen, the back button, key prompts, segmented pickers, settings rows,
## mission cards and the plates they sit on. Everything is drawn in code
## in the same language as UiKit (charcoal plates, two cut corners, one
## amber accent), flatter than the in-game HUD, with the title face for
## headings.

const GLASS := Color(0.06, 0.072, 0.08, 0.22)
const TICK := Color(0.55, 0.62, 0.65, 0.7)        ## Section strokes and map corners: muted steel.
const PICK_ON := Color(0.945, 0.941, 0.898)       ## A chosen option's lettering.
const PICK_OFF := Color(0.725, 0.737, 0.714)       ## An enabled option not chosen (not dim: it is not disabled).
const GLASS_EDGE := Color(1, 1, 1, 0.1)
const CARD := Color(0.058, 0.068, 0.074, 0.94)
const CARD_NEXT := Color(0.1, 0.098, 0.088, 0.96)
const CARD_LOCKED := Color(0.066, 0.082, 0.086, 0.9)
const SEG_FILL := Color(0.09, 0.106, 0.11, 0.96)
const SEG_EDGE := Color(0.27, 0.294, 0.302)
const CORAL := Color(1.0, 0.5, 0.42)
## Text on locked cards: quieter than open ones, still easy to read.
const LOCK_TITLE := Color(0.84, 0.84, 0.79)
const LOCK_TEXT := Color(0.67, 0.69, 0.66)
const LOCK_NOTE := Color(0.72, 0.75, 0.74)
const ROW_TEXT := Color(0.84, 0.84, 0.79)
const ROW_SUB := Color(0.72, 0.74, 0.72)

static var _hot_tex: GradientTexture2D


## The glow behind the chosen line of a list: amber at the left edge,
## fading out to the right.
static func hot_texture() -> GradientTexture2D:
	if _hot_tex == null:
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.6, 1.0])
		g.colors = PackedColorArray([Color(1.0, 0.72, 0.2, 0.3), Color(1.0, 0.72, 0.2, 0.1), Color(1.0, 0.72, 0.2, 0.02)])
		_hot_tex = GradientTexture2D.new()
		_hot_tex.gradient = g
		_hot_tex.width = 256
		_hot_tex.height = 4
		_hot_tex.fill_from = Vector2(0, 0)
		_hot_tex.fill_to = Vector2(1, 0)
	return _hot_tex


## True when the interface is laid out for fingers: on a phone, or with
## the phone's larger scale on a computer.
static func touch_ui(n: Node) -> bool:
	return OS.has_feature("mobile") or (n.is_inside_tree() and n.get_window().content_scale_factor > 1.01)


## A heading in the title face, in capitals.
static func heading(text: String, size: int, col: Color = UiKit.INK) -> Label:
	var l := UiKit.label(text.to_upper(), size, col)
	l.add_theme_font_override("font", UiKit.title_font())
	return l


## A body paragraph that wraps to the width it is given.
static func para(text: String, size: int = 17, col: Color = Color(UiKit.INK, 0.88), width: float = 600.0, spacing: int = 4) -> Label:
	var l := UiKit.label(text, size, col)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = width
	l.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	l.add_theme_constant_override("line_spacing", spacing)
	return l


static func gap(h: float, w: float = 0.0) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(w, h)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


static var _soft: Dictionary = {}


## The front end's plate: one matte colour, a hairline edge, corners barely
## softened and never cut (the cut-corner plate is the battle HUD's own).
static func soft(fill: Color, edge: Color = Color(1, 1, 1, 0.1), radius: int = 3, border: int = 1, shadow: int = 0) -> StyleBoxFlat:
	var key := "%s|%s|%d|%d|%d" % [fill.to_html(), edge.to_html(), radius, border, shadow]
	if _soft.has(key):
		return _soft[key]
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	if edge.a > 0.0 and border > 0:
		sb.border_color = edge
		sb.set_border_width_all(border)
	if radius > 0:
		sb.set_corner_radius_all(mini(radius, 3))
		sb.corner_detail = 4
	sb.anti_aliasing = true
	sb.anti_aliasing_size = 0.7
	if shadow > 0:
		sb.shadow_color = Color(0, 0, 0, 0.4)
		sb.shadow_size = shadow
		sb.shadow_offset = Vector2(0, 3)
	sb.set_content_margin_all(8.0)
	_soft[key] = sb
	return sb


## A plate for a group of controls, with the amber stroke on top.
static func glass(l: float = 22, t: float = 20, r: float = 22, b: float = 22, col: Color = UiKit.AMBER) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := UiKit.padded(MenuKit.soft(GLASS, Color(0, 0, 0, 0), 2, 0), l, t, r, b)
	p.add_theme_stylebox_override("panel", sb)
	return p


## A 1 px muted rule across a rail, between its groups.
static func rule() -> ColorRect:
	var d := ColorRect.new()
	d.color = Color(1, 1, 1, 0.1)
	d.custom_minimum_size = Vector2(0, 1)
	d.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return d


## A short steel stroke and a caption: the title of a group.
static func section(text: String, col: Color = UiKit.DIM, tick_col: Color = TICK) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tick := ColorRect.new()
	tick.color = tick_col
	tick.custom_minimum_size = Vector2(14, 2)
	tick.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tick.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(tick)
	h.add_child(UiKit.caption(text, 16, col))
	return h


## A list of plain rows on one plate, with hairlines between them.
static func group(rows: Array[Control]) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UiKit.padded(MenuKit.soft(Color(0.045, 0.053, 0.058, 0.88), Color(1, 1, 1, 0.1), 8), 0, 0, 0, 0))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	p.add_child(v)
	for i in rows.size():
		if i > 0:
			var m := MarginContainer.new()
			m.add_theme_constant_override("margin_left", 22)
			m.add_theme_constant_override("margin_right", 22)
			m.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var d := ColorRect.new()
			d.color = Color(1, 1, 1, 0.08)
			d.custom_minimum_size = Vector2(0, 1)
			d.mouse_filter = Control.MOUSE_FILTER_IGNORE
			m.add_child(d)
			v.add_child(m)
		v.add_child(rows[i])
	return p


## Rows on ruled lines and no plate: a hairline over each row and under
## the last, for consoles of settings and records over the battlefield.
static func ruled(rows: Array[Control], closed: bool = true) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for i in rows.size() + (1 if closed else 0):
		var d := ColorRect.new()
		d.color = Color(1, 1, 1, 0.15)
		d.custom_minimum_size = Vector2(0, 1)
		d.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(d)
		if i < rows.size():
			v.add_child(rows[i])
	return v


## Key prompts for a keyboard, console style: [ESC] BACK. Drawn only for a
## mouse and keyboard; a phone gets nothing.
static func prompts(items: Array) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 22)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for it: Array in items:
		var one := HBoxContainer.new()
		one.add_theme_constant_override("separation", 8)
		one.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_child(one)
		var cap := String(it[0])
		var kc := Control.new()
		var kw := maxf(28.0, UiKit.caps().get_string_size(cap, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 14.0)
		kc.custom_minimum_size = Vector2(kw, 24)
		kc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		kc.mouse_filter = Control.MOUSE_FILTER_IGNORE
		kc.draw.connect(func() -> void:
			kc.draw_style_box(MenuKit.soft(Color(0.07, 0.086, 0.094, 0.7), Color(0.92, 0.91, 0.88, 0.3), 2), Rect2(Vector2.ZERO, kc.size))
			UiKit.draw_centered(kc, UiKit.num(), cap, kc.size * 0.5, 13, Color(UiKit.INK, 0.9)))
		one.add_child(kc)
		var l := UiKit.caption(String(it[1]), 15, Color(UiKit.DIM, 0.85))
		l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		UiKit.lift(l, 0.5)
		one.add_child(l)
	return h


## Shortens text with an ellipsis until it fits the width.
static func fit(text: String, f: Font, fs: int, width: float) -> String:
	if f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x <= width:
		return text
	var t := text
	while t.length() > 1 and f.get_string_size(t + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > width:
		t = t.left(t.length() - 1)
	return t.strip_edges() + "…"


## Splits text into lines that fit the width, breaking between words.
static func wrap(text: String, f: Font, fs: int, width: float) -> PackedStringArray:
	var out: PackedStringArray = []
	var line := ""
	for word in text.split(" ", false):
		var t := word if line == "" else line + " " + word
		if line != "" and f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > width:
			out.append(line)
			line = word
		else:
			line = t
	if line != "":
		out.append(line)
	return out


## A five-pointed star, filled or as a dim outline.
static func star(ci: CanvasItem, c: Vector2, r: float, col: Color, filled: bool) -> void:
	var pts := PackedVector2Array()
	for i in 10:
		var a := -PI * 0.5 + PI * float(i) / 5.0
		pts.append(c + Vector2(cos(a), sin(a)) * (r if i % 2 == 0 else r * 0.45))
	if filled:
		ci.draw_colored_polygon(pts, col)
	pts.append(pts[0])
	ci.draw_polyline(pts, col, 2.0, true)


## Three stars, `n` of them earned, laid out leftwards from `right`.
static func stars(ci: CanvasItem, right: Vector2, n: int, r: float = 8.0) -> void:
	for i in 3:
		var c := right - Vector2((2 - i) * (r * 2.0 + 6.0) + r, 0)
		if i < n:
			star(ci, c, r, Color(0.93, 0.91, 0.84), true)
		else:
			star(ci, c, r, Color(0.55, 0.6, 0.62), false)


## A side's insignia: a flat roundel in a muted team colour with a fine
## off-white ring and star, like a vehicle marking. No gloss.
static func emblem(ci: CanvasItem, c: Vector2, rad: float, party: int, lit: bool) -> void:
	var team: Color = Parties.LIST[party]["team"]
	var disc := team.lerp(Color(0.3, 0.32, 0.33), 0.3).darkened(0.15)
	var mark := UiKit.INK
	if not lit:
		disc = disc.lerp(Color(0.26, 0.28, 0.29), 0.35)
		mark = Color(UiKit.INK, 0.78)
	ci.draw_circle(c, rad, disc, true, -1.0, true)
	ci.draw_arc(c, rad - 2.2, 0.0, TAU, 40, Color(mark, mark.a * 0.75), 1.2, true)
	var points := 4 if party == 0 else 5
	var pts := PackedVector2Array()
	for i in points * 2:
		var a := -PI * 0.5 + PI * float(i) / float(points)
		var rr := rad * 0.56 if i % 2 == 0 else rad * (0.17 if points == 4 else 0.23)
		pts.append(c + Vector2(cos(a), sin(a)) * rr)
	ci.draw_colored_polygon(pts, mark)


## Faint contour lines, like a survey map, inside `r`: the art of a card
## that has no picture. The same seed always draws the same ground. Returns
## the hill top, where a card puts its objective mark.
static func topo(ci: CanvasItem, r: Rect2, seed_value: int, col: Color) -> Vector2:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value * 7919 + 3
	var centre := r.position + Vector2(r.size.x * rng.randf_range(0.3, 0.75), r.size.y * rng.randf_range(0.3, 0.6))
	var ph := Vector3(rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU)
	var stretch := rng.randf_range(1.1, 1.6)
	var rings := 6 + rng.randi() % 5
	for ring in rings:
		var base := 10.0 + ring * 15.0
		var run := PackedVector2Array()
		for k in 97:
			var a := TAU * float(k) / 96.0
			var rad := base * (1.0 + 0.2 * sin(a * 2.0 + ph.x) + 0.09 * sin(a * 3.0 + ph.y + ring * 0.4) + 0.05 * sin(a * 5.0 + ph.z - ring * 0.25))
			var q := centre + Vector2(cos(a) * rad * stretch, sin(a) * rad * 0.74)
			if r.has_point(q):
				run.append(q)
			else:
				if run.size() >= 2:
					ci.draw_polyline(run, col, 1.0, true)
				run.clear()
		if run.size() >= 2:
			ci.draw_polyline(run, col, 1.0, true)
	return centre


## An objective mark: a ring with four ticks.
static func target(ci: CanvasItem, c: Vector2, s: float, col: Color) -> void:
	s *= 0.8
	ci.draw_arc(c, s, 0.0, TAU, 32, col, 1.6, true)
	for d: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		ci.draw_line(c + d * (s - 3.0), c + d * (s + 4.0), col, 1.6, true)
	ci.draw_circle(c, 2.2, col, true, -1.0, true)


## A dashed line.
static func dashed(ci: CanvasItem, a: Vector2, b: Vector2, col: Color, w: float = 1.5, dash: float = 6.0) -> void:
	var n := maxi(1, int(a.distance_to(b) / (dash * 2.0)))
	for i in n:
		var t0 := float(i) / float(n)
		var t1 := t0 + 0.5 / float(n)
		ci.draw_line(a.lerp(b, t0), a.lerp(b, t1), col, w, true)


## An arrow along a list of points: the line of an advance.
static func arrow(ci: CanvasItem, pts: PackedVector2Array, col: Color, w: float = 2.0) -> void:
	ci.draw_polyline(pts, col, w, true)
	var e := pts[pts.size() - 1]
	var d := (e - pts[pts.size() - 2]).normalized()
	var n := Vector2(-d.y, d.x)
	ci.draw_colored_polygon(PackedVector2Array([e + d * 5.0, e - d * 6.0 + n * 5.0, e - d * 6.0 - n * 5.0]), col)


## A map symbol for a unit, in the manner of military maps: a frame with
## a cross for infantry, an oval for armour, a dot for artillery.
static func unit_mark(ci: CanvasItem, c: Vector2, kind: String, col: Color) -> void:
	var r := Rect2(c - Vector2(9, 6), Vector2(18, 12))
	ci.draw_rect(r, Color(0.04, 0.05, 0.055, 0.85))
	ci.draw_rect(r, col, false, 1.4)
	match kind:
		"inf":
			ci.draw_line(r.position, r.end, col, 1.2, true)
			ci.draw_line(Vector2(r.position.x, r.end.y), Vector2(r.end.x, r.position.y), col, 1.2, true)
		"arm":
			ci.draw_arc(c, 4.0, 0.0, TAU, 20, col, 1.2, true)
		"art":
			ci.draw_circle(c, 2.4, col, true, -1.0, true)


## Ridge lines with short hachures on the downhill side.
static func ridge(ci: CanvasItem, pts: PackedVector2Array, col: Color, side: float = 1.0) -> void:
	ci.draw_polyline(pts, col, 1.5, true)
	for i in pts.size() - 1:
		var a := pts[i]
		var b := pts[i + 1]
		var n := Vector2(-(b - a).normalized().y, (b - a).normalized().x) * side
		var steps := maxi(1, int(a.distance_to(b) / 7.0))
		for k in steps:
			var q := a.lerp(b, (float(k) + 0.5) / float(steps))
			ci.draw_line(q, q + n * 5.0, col, 1.0, true)


## A band of slope along a ridge line, on its downhill side.
static func slope(ci: CanvasItem, pts: PackedVector2Array, side: float, w: float, col: Color) -> void:
	var poly := PackedVector2Array(pts)
	for i in range(pts.size() - 1, -1, -1):
		var a := pts[maxi(0, i - 1)]
		var b := pts[mini(pts.size() - 1, i + 1)]
		var d := (b - a).normalized()
		poly.append(pts[i] + Vector2(-d.y, d.x) * side * w)
	ci.draw_colored_polygon(poly, col)


## A river: two banks following one wavy line.
static func river(ci: CanvasItem, a: Vector2, b: Vector2, col: Color, width: float = 8.0, wave: float = 6.0) -> PackedVector2Array:
	var mid := PackedVector2Array()
	var d := (b - a)
	var n := Vector2(-d.normalized().y, d.normalized().x)
	for k in 25:
		var t := float(k) / 24.0
		mid.append(a + d * t + n * sin(t * TAU * 1.3) * wave)
	var l := PackedVector2Array()
	var r := PackedVector2Array()
	for q in mid:
		l.append(q + n * width * 0.5)
		r.append(q - n * width * 0.5)
	var fill := PackedVector2Array(l)
	for k in range(r.size() - 1, -1, -1):
		fill.append(r[k])
	ci.draw_colored_polygon(fill, Color(0.24, 0.44, 0.58, minf(0.85, col.a * 1.4)))
	ci.draw_polyline(l, col, 1.2, true)
	ci.draw_polyline(r, col, 1.2, true)
	return mid


## A fieldwork: a square with a bastion at each corner.
static func fort(ci: CanvasItem, c: Vector2, s: float, col: Color) -> void:
	var r := Rect2(c - Vector2(s, s), Vector2(s, s) * 2.0)
	ci.draw_rect(r, Color(0.282, 0.322, 0.29))
	ci.draw_rect(r, col, false, 1.5)
	for q: Vector2 in [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]:
		ci.draw_rect(Rect2(q - Vector2(3, 3), Vector2(6, 6)), col, false, 1.2)


## The ground of one campaign level as a briefing sketch: roads, rivers,
## ridges, works, unit marks and lines of advance, all thin lines in `col`,
## with the objective marked in `acc` and the enemy in `enemy`.
static func motif(ci: CanvasItem, id: String, r: Rect2, col: Color, acc: Color, enemy: Color) -> void:
	var P := func(u: float, v: float) -> Vector2: return r.position + Vector2(u * r.size.x, v * r.size.y)
	var k := clampf(r.size.y / 115.0, 0.7, 1.4)
	var land := Color(0.204, 0.239, 0.22)
	var high := Color(0.282, 0.322, 0.29)
	match id:
		"t1":
			ci.draw_line(P.call(0.0, 0.72), P.call(1.0, 0.38), land, 6.0, true)
			ci.draw_line(P.call(0.42, 0.0), P.call(0.58, 1.0), land, 6.0, true)
			for o: float in [-3.0, 3.0]:
				ci.draw_line(P.call(0.0, 0.72) + Vector2(0, o), P.call(1.0, 0.38) + Vector2(0, o), col, 1.2, true)
				ci.draw_line(P.call(0.42 + o / r.size.x, 0.0), P.call(0.58 + o / r.size.x, 1.0), col, 1.2, true)
			unit_mark(ci, P.call(0.24, 0.82), "inf", acc)
			arrow(ci, PackedVector2Array([P.call(0.3, 0.74), P.call(0.48, 0.58), P.call(0.64, 0.42)]), Color(acc, 0.8), 1.6)
			unit_mark(ci, P.call(0.8, 0.22), "inf", enemy)
			target(ci, P.call(0.8, 0.22), 13.0 * k, acc)
		"t2":
			fort(ci, P.call(0.42, 0.56), 26.0 * k, col)
			for q: Vector2 in [Vector2(-10, -8), Vector2(6, -8), Vector2(-2, 8)]:
				ci.draw_rect(Rect2(P.call(0.42, 0.56) + q * k - Vector2(4, 3), Vector2(8, 6)), col)
			dashed(ci, P.call(0.95, 0.08), P.call(0.62, 0.38), Color(enemy, 0.85), 1.6)
			unit_mark(ci, P.call(0.86, 0.16), "inf", enemy)
			target(ci, P.call(0.42, 0.56), 9.0 * k, acc)
		"m1":
			fort(ci, P.call(0.3, 0.66), 22.0 * k, col)
			unit_mark(ci, P.call(0.3, 0.66), "inf", acc)
			arrow(ci, PackedVector2Array([P.call(0.78, 0.12), P.call(0.6, 0.36), P.call(0.42, 0.52)]), Color(enemy, 0.85), 1.6)
			arrow(ci, PackedVector2Array([P.call(0.98, 0.42), P.call(0.72, 0.56), P.call(0.48, 0.64)]), Color(enemy, 0.85), 1.6)
			unit_mark(ci, P.call(0.86, 0.18), "arm", enemy)
			target(ci, P.call(0.86, 0.18), 13.0 * k, acc)
		"m2":
			var mid := river(ci, P.call(0.0, 0.25), P.call(1.0, 0.75), col, 9.0 * k, 5.0 * k)
			var b := mid[12]
			ci.draw_line(b + Vector2(-9, -9) * k, b + Vector2(9, 9) * k, col, 3.0, true)
			for q: Vector2 in [Vector2(0.66, 0.2), Vector2(0.78, 0.26), Vector2(0.72, 0.36)]:
				ci.draw_rect(Rect2(P.call(q.x, q.y) - Vector2(7, 5) * k, Vector2(14, 10) * k), high)
				ci.draw_rect(Rect2(P.call(q.x, q.y) - Vector2(7, 5) * k, Vector2(14, 10) * k), col, false, 1.4)
			unit_mark(ci, P.call(0.26, 0.82), "arm", acc)
			target(ci, P.call(0.72, 0.28), 14.0 * k, acc)
		"m3":
			var lr := PackedVector2Array([P.call(0.06, 1.0), P.call(0.13, 0.84), P.call(0.2, 0.74), P.call(0.24, 0.58), P.call(0.31, 0.47), P.call(0.33, 0.34), P.call(0.4, 0.22), P.call(0.42, 0.08)])
			var rr := PackedVector2Array([P.call(0.94, 1.0), P.call(0.86, 0.86), P.call(0.82, 0.7), P.call(0.75, 0.6), P.call(0.72, 0.45), P.call(0.66, 0.36), P.call(0.64, 0.2), P.call(0.6, 0.08)])
			slope(ci, lr, 1.0, 18.0 * k, land)
			slope(ci, rr, -1.0, 18.0 * k, land)
			ridge(ci, lr, col, -1.0)
			ridge(ci, rr, col, 1.0)
			dashed(ci, P.call(0.5, 0.96), P.call(0.51, 0.2), Color(col, col.a), 1.2)
			ci.draw_line(P.call(0.4, 0.9), P.call(0.47, 0.9), col, 3.0, true)
			ci.draw_line(P.call(0.54, 0.9), P.call(0.6, 0.9), col, 3.0, true)
			unit_mark(ci, P.call(0.5, 0.78), "inf", acc)
			target(ci, P.call(0.51, 0.16), 12.0 * k, acc)
		"m4", "m5":
			var c: Vector2 = P.call(0.56 if id == "m4" else 0.5, 0.5)
			# The quarry: an irregular pit stepped down in three benches.
			for i in 3:
				var s := (36.0 - i * 11.0) * k
				var pit := PackedVector2Array()
				for a in 14:
					var t := TAU * float(a) / 14.0
					var wob := 1.0 + 0.12 * sin(t * 3.0 + 1.3) + 0.07 * sin(t * 5.0)
					pit.append(c + Vector2(cos(t) * s * 1.5, sin(t) * s) * wob)
				ci.draw_colored_polygon(pit, [Color(0.282, 0.322, 0.29), Color(0.204, 0.239, 0.22), Color(0.15, 0.176, 0.168)][i])
				pit.append(pit[0])
				ci.draw_polyline(pit, col, 1.2 if i > 0 else 1.6, true)
			if id == "m4":
				# The road in from the south-west.
				ci.draw_line(P.call(0.0, 0.98), c + Vector2(-34, 22) * k, land, 6.0, true)
				for o: float in [-3.0, 3.0]:
					ci.draw_line(P.call(0.0, 0.98) + Vector2(0, o), c + Vector2(-34, 22) * k + Vector2(0, o), col, 1.0, true)
				# The battery: three gun pits on the north rim.
				for q: Vector2 in [Vector2(-22, -36), Vector2(0, -40), Vector2(22, -36)]:
					var g := c + q * k
					ci.draw_arc(g, 6.0, PI * 0.15, PI * 1.85, 16, enemy, 2.0, true)
					ci.draw_circle(g, 2.0, enemy, true, -1.0, true)
				arrow(ci, PackedVector2Array([P.call(0.08, 0.86), P.call(0.2, 0.76), P.call(0.32, 0.66)]), Color(acc, 0.85), 1.6)
				unit_mark(ci, P.call(0.1, 0.72), "arm", acc)
			else:
				for st: Array in [[Vector2(0.5, 0.0), Vector2(0.5, 0.2)], [Vector2(0.0, 0.5), Vector2(0.22, 0.5)], [Vector2(1.0, 0.45), Vector2(0.78, 0.47)]]:
					var a: Vector2 = st[0]
					var e: Vector2 = st[1]
					arrow(ci, PackedVector2Array([P.call(a.x, a.y), P.call(e.x, e.y)]), Color(enemy, 0.9), 1.8)
				unit_mark(ci, c, "inf", acc)
			target(ci, c, 10.0 * k, acc)
		"m6":
			slope(ci, PackedVector2Array([P.call(0.0, 0.2), P.call(0.25, 0.3), P.call(0.42, 0.55), P.call(0.35, 1.0)]), 1.0, 24.0 * k, land)
			slope(ci, PackedVector2Array([P.call(1.0, 0.25), P.call(0.75, 0.32), P.call(0.58, 0.55), P.call(0.66, 1.0)]), -1.0, 24.0 * k, land)
			ridge(ci, PackedVector2Array([P.call(0.0, 0.2), P.call(0.25, 0.3), P.call(0.42, 0.55), P.call(0.35, 1.0)]), col, -1.0)
			ridge(ci, PackedVector2Array([P.call(1.0, 0.25), P.call(0.75, 0.32), P.call(0.58, 0.55), P.call(0.66, 1.0)]), col, 1.0)
			ci.draw_line(P.call(0.43, 0.56), P.call(0.57, 0.56), enemy, 3.0, true)
			fort(ci, P.call(0.5, 0.16), 12.0 * k, col)
			unit_mark(ci, P.call(0.5, 0.86), "art", acc)
			dashed(ci, P.call(0.5, 0.8), P.call(0.5, 0.6), Color(acc, 0.8), 1.4)
			target(ci, P.call(0.5, 0.56), 10.0 * k, acc)
			target(ci, P.call(0.5, 0.16), 9.0 * k, acc)
		"m7":
			var c: Vector2 = P.call(0.58, 0.32)
			var star := PackedVector2Array()
			for i in 10:
				var a := -PI * 0.5 + PI * float(i) / 5.0
				star.append(c + Vector2(cos(a), sin(a)) * (26.0 if i % 2 == 0 else 15.0) * k)
			ci.draw_colored_polygon(star, high)
			star.append(star[0])
			ci.draw_polyline(star, col, 1.5, true)
			river(ci, P.call(0.0, 0.88), P.call(1.0, 0.7), col, 8.0 * k, 3.0 * k)
			ci.draw_rect(Rect2(P.call(0.24, 0.66) - Vector2(8, 6) * k, Vector2(16, 12) * k), col, false, 1.4)
			target(ci, c, 10.0 * k, acc)
			target(ci, P.call(0.24, 0.66), 9.0 * k, acc)
		_:
			target(ci, P.call(0.5, 0.5), 10.0 * k, acc)


## A chevron pointing left (-1) or right (1).
static func chevron(ci: CanvasItem, c: Vector2, s: float, col: Color, dir: float = 1.0, w: float = 2.4) -> void:
	var pts := PackedVector2Array([c + Vector2(-s * 0.3 * dir, -s * 0.5), c + Vector2(s * 0.3 * dir, 0), c + Vector2(-s * 0.3 * dir, s * 0.5)])
	ci.draw_polyline(pts, col, w, true)


## Text with its cap height centred on y.
static func text_mid(ci: CanvasItem, f: Font, s: String, x: float, y: float, fs: int, col: Color, width: float = -1.0) -> void:
	ci.draw_string(f, Vector2(x, y + fs * 0.35), s, HORIZONTAL_ALIGNMENT_LEFT, width, fs, col)


## A small chip of text: filled (dark text on the colour) or outlined.
static func chip(ci: CanvasItem, text: String, at: Vector2, col: Color, filled: bool, right_align: bool = false) -> float:
	var f := UiKit.caps()
	var fs := 13
	var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 16.0
	var r := Rect2(at - Vector2(w if right_align else 0.0, 0), Vector2(w, 22))
	if filled:
		ci.draw_style_box(MenuKit.soft(col, Color(0, 0, 0, 0), 3), r)
		text_mid(ci, f, text, r.position.x + 8, r.get_center().y, fs, UiKit.DARK_TEXT)
	else:
		ci.draw_style_box(MenuKit.soft(Color(col, 0.1), Color(col, 0.7), 3), r)
		text_mid(ci, f, text, r.position.x + 8, r.get_center().y, fs, col)
	return w


## A labelled figure: small caption over a big number.
static func figure(caption_text: String, value: String, col: Color = UiKit.INK, fs: int = 30) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", -3)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(UiKit.caption(caption_text, 14, UiKit.DIM))
	var l := UiKit.label(value, fs, col, true)
	l.add_theme_font_override("font", UiKit.num())
	v.add_child(l)
	return v


## A diamond bullet for objectives and rules.
static func bullet(text: String, fs: int = 18, col: Color = UiKit.INK) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mark := Control.new()
	mark.custom_minimum_size = Vector2(16, fs + 10)
	mark.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mark.draw.connect(func() -> void:
		var c := Vector2(8, mark.size.y * 0.5)
		mark.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -6), c + Vector2(6, 0), c + Vector2(0, 6), c + Vector2(-6, 0)]), Color(UiKit.INK, 0.6))
		mark.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -2.6), c + Vector2(2.6, 0), c + Vector2(0, 2.6), c + Vector2(-2.6, 0)]), Color(0.05, 0.05, 0.05)))
	h.add_child(mark)
	var l := UiKit.label(text, fs, col)
	l.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	l.add_theme_constant_override("line_spacing", 6)
	h.add_child(l)
	return h


# --- Widgets ----------------------------------------------------------------

## One line of the main menu: a big caption over a short line of what it
## leads to. The chosen line sits on a dark band that glows amber from the
## left, with a chevron at its end; the glow slides between lines.
class MenuItem:
	extends Button
	signal hovered
	var caption: String = ""
	var sub: String = ""
	var hot: bool = false
	var quiet: bool = false
	var _t: float = 0.0

	func _init(cap: String, sub_text: String = "", small: bool = false) -> void:
		caption = cap
		sub = sub_text
		quiet = small
		flat = true
		text = ""
		focus_mode = Control.FOCUS_NONE
		custom_minimum_size = Vector2(540, 52 if small else (74 if sub_text != "" else 60))
		mouse_entered.connect(func() -> void: hovered.emit())
		button_down.connect(queue_redraw)
		button_up.connect(queue_redraw)

	func _process(dt: float) -> void:
		var want := 1.0 if hot else 0.0
		if _t != want:
			_t = move_toward(_t, want, dt * 8.0)
			queue_redraw()

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		var e := ease(_t, -2.2)
		# The caption stands on the title's left edge; the chosen line's bar
		# hangs in the gutter beside it.
		if e > 0.002:
			var rh := size.y * 0.5 * (0.5 + 0.5 * e)
			draw_rect(Rect2(Vector2(-20, size.y * 0.5 - rh * 0.5), Vector2(4, rh)), Color(UiKit.AMBER, e))
		if is_pressed():
			draw_rect(Rect2(Vector2(-20, size.y * 0.5 - size.y * 0.25), Vector2(4, size.y * 0.5)), UiKit.AMBER.lightened(0.3))
		var x := 0.0
		var f := UiKit.bold_wide()
		var fs := 21 if quiet else int(round(lerpf(28.0, 33.0, e)))
		var col := Color(0.82, 0.815, 0.775).lerp(Color(0.957, 0.945, 0.918), e)
		if quiet:
			col = Color(0.72, 0.725, 0.69).lerp(Color(0.957, 0.945, 0.918), e)
		var cap_h := fs * 0.7
		if sub != "":
			var block := cap_h + 24.0
			var top := (size.y - block) * 0.5
			draw_string(f, Vector2(x, top + cap_h), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
			var sf := UiKit.font()
			var sc := Color(0.722, 0.737, 0.71).lerp(Color(0.85, 0.85, 0.82), e)
			draw_string(sf, Vector2(x + 1, top + cap_h + 24.0), MenuKit.fit(sub, sf, 17, size.x - x - 64), HORIZONTAL_ALIGNMENT_LEFT, -1, 17, sc)
		else:
			draw_string(f, Vector2(x, size.y * 0.5 + cap_h * 0.5), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
		if e > 0.002:
			# The chevron follows the caption, as the rule leads into it.
			var cw := f.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			var cy := (size.y - (cap_h + 24.0)) * 0.5 + cap_h * 0.5 if sub != "" else size.y * 0.5
			MenuKit.chevron(self, Vector2(x + cw + 18.0 + 4.0 * e, cy), 12.0, Color(UiKit.AMBER, e), 1.0, 2.4)


## A square arrow button: BACK in the top-left corner of every screen after
## the first (pointing left), and the strip arrows on the campaign.
class BackButton:
	extends Button
	var dir: float = -1.0

	func _init(d: float = -1.0) -> void:
		dir = d
		flat = true
		text = ""
		focus_mode = Control.FOCUS_NONE
		tooltip_text = "Back"
		custom_minimum_size = Vector2(104, 60)
		mouse_entered.connect(queue_redraw)
		mouse_exited.connect(queue_redraw)
		button_down.connect(queue_redraw)
		button_up.connect(queue_redraw)

	func _draw() -> void:
		var r := Rect2(Vector2(-10, 0), size + Vector2(10, 0))
		var col := UiKit.INK
		if disabled:
			col = Color(UiKit.MUTED, 0.5)
		elif is_pressed():
			draw_style_box(MenuKit.soft(Color(1, 1, 1, 0.1), Color(0, 0, 0, 0), 3, 0), r)
			col = UiKit.AMBER
		elif is_hovered():
			draw_style_box(MenuKit.soft(Color(1, 1, 1, 0.05), Color(0, 0, 0, 0), 3, 0), r)
			col = UiKit.AMBER
		# The arrow stands on the screen's left margin, the word beside it.
		MenuKit.chevron(self, Vector2(9, size.y * 0.5), 18.0, col, dir, 2.8)
		MenuKit.text_mid(self, UiKit.caps(), "BACK", 30, size.y * 0.5, 15, Color(col, 0.9) if col != UiKit.INK else Color(0.78, 0.8, 0.78))


## Settings as a cog in a square, the same plate as the back button.
class CogButton:
	extends Button

	func _init() -> void:
		flat = true
		text = ""
		focus_mode = Control.FOCUS_NONE
		tooltip_text = "Settings"
		custom_minimum_size = Vector2(60, 60)
		mouse_entered.connect(queue_redraw)
		mouse_exited.connect(queue_redraw)
		button_down.connect(queue_redraw)
		button_up.connect(queue_redraw)

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		var col := UiKit.INK
		var fill := Color(0.07, 0.086, 0.094, 0.42)
		var edge := Color(0.92, 0.91, 0.88, 0.13)
		if is_pressed():
			fill = Color(0.16, 0.14, 0.09, 0.9)
			col = UiKit.AMBER
		elif is_hovered():
			edge = Color(0.92, 0.91, 0.88, 0.4)
			col = UiKit.AMBER
		draw_style_box(MenuKit.soft(fill, edge, 3), r)
		# A ring with eight short teeth, drawn as strokes.
		var c := size * 0.5
		draw_arc(c, 8.5, 0.0, TAU, 40, col, 1.8, true)
		draw_arc(c, 3.4, 0.0, TAU, 20, col, 1.6, true)
		for k in 8:
			var d := Vector2.from_angle(TAU * float(k) / 8.0)
			draw_line(c + d * 9.4, c + d * 12.6, col, 2.6, true)


## The one strong action on a screen: solid amber with dark text, a fine
## highlight along the top edge and nothing more.
class ActionButton:
	extends Button
	var caption: String = ""
	var fs: int = 24

	func _init(cap: String, font_size: int = 24, h: float = 64.0) -> void:
		caption = cap
		fs = font_size
		flat = true
		text = ""
		focus_mode = Control.FOCUS_NONE
		custom_minimum_size = Vector2(0, h)
		mouse_entered.connect(queue_redraw)
		mouse_exited.connect(queue_redraw)
		button_down.connect(queue_redraw)
		button_up.connect(queue_redraw)

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		var fill := Color(1.0, 0.725, 0.18)
		if is_pressed():
			fill = Color(0.88, 0.61, 0.13)
		elif is_hovered():
			fill = Color(1.0, 0.79, 0.33)
		draw_style_box(MenuKit.soft(fill, Color(0, 0, 0, 0), 3), r)
		draw_line(Vector2(3, 1), Vector2(size.x - 3, 1), Color(1, 1, 1, 0.28), 1.0)
		var f := UiKit.bold_wide()
		var w := f.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var x := (size.x - w) * 0.5 - 10.0
		MenuKit.text_mid(self, f, caption, x, size.y * 0.5, fs, UiKit.DARK_TEXT)
		MenuKit.chevron(self, Vector2(x + w + 20.0, size.y * 0.5), fs * 0.6, UiKit.DARK_TEXT, 1.0, 2.8)


## A plain matte button: one fill, a hairline edge, a caption. For
## secondary actions and dialogs.
class FlatButton:
	extends Button
	var caption: String = ""
	var fill: Color = Color(0.125, 0.145, 0.15, 0.98)
	var edge: Color = Color(0.376, 0.404, 0.4)
	var text_col: Color = UiKit.INK
	var fs: int = 19

	func _init(cap: String, w: float = 0.0, h: float = 58.0, font_size: int = 19) -> void:
		caption = cap
		fs = font_size
		flat = true
		text = ""
		focus_mode = Control.FOCUS_NONE
		custom_minimum_size = Vector2(w, h)
		mouse_entered.connect(queue_redraw)
		mouse_exited.connect(queue_redraw)
		button_down.connect(queue_redraw)
		button_up.connect(queue_redraw)

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		var f := fill
		var e := edge
		if is_pressed():
			f = fill.darkened(0.2)
			e = UiKit.AMBER
		elif is_hovered():
			f = fill.lightened(0.06)
			e = edge.lightened(0.25)
		draw_style_box(MenuKit.soft(f, e, 3), r)
		UiKit.draw_centered(self, UiKit.bold_wide(), caption, r.get_center(), fs, text_col)


## A quiet action: a caption and a chevron, no plate; underlined under the
## pointer. The touch target is the whole row, at least 56 px tall.
class TextAction:
	extends Button
	var caption: String = ""
	var col: Color = UiKit.INK
	var small: bool = false   ## A subordinate action: smaller, quieter.
	var bare: bool = false    ## No chevron: the chevron is kept for the line that is chosen.

	func _init(cap: String, w: float = 0.0) -> void:
		caption = cap
		flat = true
		text = ""
		focus_mode = Control.FOCUS_NONE
		custom_minimum_size = Vector2(w, 56)
		mouse_entered.connect(queue_redraw)
		mouse_exited.connect(queue_redraw)
		button_down.connect(queue_redraw)
		button_up.connect(queue_redraw)

	func _draw() -> void:
		var f := UiKit.bold_wide()
		var fs := 17 if small else 18
		var c := UiKit.AMBER if is_pressed() else (Color(0.86, 0.85, 0.815) if small and not is_hovered() else col)
		if small and (is_hovered() or is_pressed()):
			draw_rect(Rect2(Vector2(-8, 4), Vector2(size.x + 8, size.y - 8)), Color(1, 1, 1, 0.05))
		var w := f.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		MenuKit.text_mid(self, f, caption, 0, size.y * 0.5, fs, c)
		var cc := UiKit.AMBER if not small or is_hovered() or is_pressed() else Color(0.722, 0.737, 0.71)
		if not bare:
			MenuKit.chevron(self, Vector2(w + 12, size.y * 0.5), 12.0, cc, 1.0, 2.2)
		if is_hovered() or is_pressed():
			draw_line(Vector2(0, size.y * 0.5 + fs * 0.65), Vector2(w, size.y * 0.5 + fs * 0.65), Color(UiKit.AMBER, 0.7), 1.0)


## One part of a segmented picker; the chosen part is lit with an amber
## bar. With a party set it shows that side's insignia before the caption.
class Segment:
	extends Button
	var caption: String = ""
	var chosen: bool = false
	var party: int = -1

	func _init(cap: String, p: int = -1, w: float = 150.0) -> void:
		caption = cap
		party = p
		flat = true
		text = ""
		focus_mode = Control.FOCUS_NONE
		custom_minimum_size = Vector2(w, 58)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_entered.connect(queue_redraw)
		mouse_exited.connect(queue_redraw)
		button_down.connect(queue_redraw)
		button_up.connect(queue_redraw)

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		if chosen:
			# The chosen part: a faint lift, full lettering and a fine line under it.
			draw_rect(r.grow(-2.0), Color(1, 1, 1, 0.06))
			draw_rect(Rect2(Vector2(16, size.y - 5.0), Vector2(size.x - 32, 2)), MenuKit.PICK_ON)
		elif is_pressed():
			draw_rect(r.grow(-1.0), Color(1.0, 0.72, 0.2, 0.18))
		elif is_hovered():
			draw_rect(r.grow(-1.0), Color(1, 1, 1, 0.05))
		var col := MenuKit.PICK_ON if chosen else MenuKit.PICK_OFF
		var f := UiKit.bold_wide()
		var fs := 19
		if party >= 0:
			var tw := f.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			var x0 := (size.x - (tw + 34.0)) * 0.5
			MenuKit.emblem(self, Vector2(x0 + 12, size.y * 0.5), 12.0, party, chosen)
			MenuKit.text_mid(self, f, caption, x0 + 34, size.y * 0.5, fs, col)
		else:
			UiKit.draw_centered(self, f, caption, r.get_center(), fs, col)


## A row of the settings screen, on a group plate: a caption and a short
## note, then a switch (kind 0), a chevron to another screen (1) or a coral
## chevron for an action that destroys something (2). The whole row is the
## touch target.
class SettingRow:
	extends Button
	var caption: String = ""
	var sub: String = ""
	var kind: int = 0
	var on: bool = false
	var chevron_col: Color = UiKit.AMBER
	var _k: float = -1.0

	func _init(cap: String, sub_text: String, k: int = 0) -> void:
		caption = cap
		sub = sub_text
		kind = k
		flat = true
		text = ""
		focus_mode = Control.FOCUS_NONE
		custom_minimum_size = Vector2(520, 74)
		mouse_entered.connect(queue_redraw)
		mouse_exited.connect(queue_redraw)
		button_down.connect(queue_redraw)
		button_up.connect(queue_redraw)

	func _process(dt: float) -> void:
		var want := 1.0 if on else 0.0
		if _k < 0.0:
			_k = want
			queue_redraw()
		if _k != want:
			_k = move_toward(_k, want, dt * 9.0)
			queue_redraw()

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		if is_pressed():
			draw_rect(r.grow(-1.0), Color(1.0, 0.72, 0.2, 0.12))
		elif is_hovered():
			draw_rect(r.grow(-1.0), Color(1, 1, 1, 0.04))
		var right := 170.0 if kind == 0 else 70.0
		if sub == "":
			MenuKit.text_mid(self, UiKit.semi(), caption, 4, size.y * 0.5, 21, UiKit.INK if kind != 2 else MenuKit.CORAL.lightened(0.25))
		else:
			draw_string(UiKit.bold(), Vector2(22, size.y * 0.5 - 4), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 23, UiKit.INK)
			draw_string(UiKit.font(), Vector2(22, size.y * 0.5 + 20), MenuKit.fit(sub, UiKit.font(), 17, size.x - 22 - right), HORIZONTAL_ALIGNMENT_LEFT, -1, 17, MenuKit.ROW_SUB)
		if kind == 0 and disabled:
			var na := "PHONE ONLY"
			var nw := UiKit.caps().get_string_size(na, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
			MenuKit.text_mid(self, UiKit.caps(), na, size.x - 4 - nw, size.y * 0.5, 15, UiKit.DIM)
		elif kind == 0:
			# A two-part switch, OFF and ON: the part in force is a lit key that
			# slides across; the other stays readable beside it.
			# In the pickers' manner, the same for OFF and for ON: a recessed
			# track, the part in force lifted on a graphite key with a fine
			# line under it, the other left readable beside it.
			var k := ease(clampf(_k, 0.0, 1.0), -2.0)
			var th := minf(52.0, size.y - 8.0)
			var tr := Rect2(Vector2(size.x - 4 - 132, (size.y - th) * 0.5), Vector2(132, th))
			draw_style_box(MenuKit.soft(Color(0.07, 0.08, 0.09, 0.92), Color(0.19, 0.21, 0.225), 3), tr)
			var half := (tr.size.x - 6.0) * 0.5
			var key := Rect2(Vector2(tr.position.x + 3.0 + half * k, tr.position.y + 3.0), Vector2(half, tr.size.y - 6.0))
			draw_style_box(MenuKit.soft(Color(0.17, 0.19, 0.205), Color(0, 0, 0, 0), 2, 0), key)
			draw_rect(Rect2(Vector2(key.position.x + 10.0, key.end.y - 8.0), Vector2(key.size.x - 20.0, 2.0)), MenuKit.PICK_ON)
			var cf := UiKit.caps()
			for part in 2:
				var word := "OFF" if part == 0 else "ON"
				var lit := (part == 1) == on
				var ww := cf.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
				var cx := tr.position.x + 3.0 + half * (float(part) + 0.5)
				MenuKit.text_mid(self, cf, word, cx - ww * 0.5, size.y * 0.5, 16, MenuKit.PICK_ON if lit else Color(0.6, 0.62, 0.61))
		else:
			MenuKit.chevron(self, Vector2(size.x - 12, size.y * 0.5), 12.0, MenuKit.CORAL if kind == 2 else chevron_col, 1.0, 2.4)


## One level of the campaign on the mission strip. Its art is a survey map
## with the objective marked and the level's number stencilled behind; then
## the title, place and time; at the foot, once won, the best time as the
## big figure with the stars and the best score, and while locked, what
## opens it. The level to
## play next is lit amber. Touch scrolls the strip it sits in, so a drag is
## never taken for a tap.
class LevelCard:
	extends Button
	signal chosen(index: int)
	var index: int = 0
	var info: Dictionary = {}
	var state: int = 0       ## 0 locked, 1 open, 2 won.
	var next: bool = false   ## The level to play next.
	var best: Dictionary = {}
	var lock_note: String = ""
	var big: bool = false    ## Phone: two cards to a view, larger type.
	var slot_lines: int = 2  ## Title lines every card on the strip makes room for.
	var _down_at := Vector2.ZERO

	func _init(i: int, level_info: Dictionary) -> void:
		index = i
		info = level_info
		flat = true
		text = ""
		focus_mode = Control.FOCUS_NONE
		mouse_filter = Control.MOUSE_FILTER_PASS
		custom_minimum_size = Vector2(240, 300)
		mouse_entered.connect(queue_redraw)
		mouse_exited.connect(queue_redraw)
		button_down.connect(func() -> void:
			_down_at = get_global_mouse_position()
			queue_redraw())
		button_up.connect(queue_redraw)
		pressed.connect(func() -> void:
			if get_global_mouse_position().distance_to(_down_at) < 18.0:
				chosen.emit(index))

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		var locked := state == 0
		var training := bool(info.get("tutorial", false))
		var fill := MenuKit.CARD_LOCKED if locked else (MenuKit.CARD_NEXT if next else MenuKit.CARD)
		var edge := Color(1, 1, 1, 0.1 if locked else 0.15)
		var bw := 1
		var accent := UiKit.STEEL if training else UiKit.AMBER
		if next:
			edge = Color(accent, 0.95)
			bw = 2
		if is_pressed() and not locked:
			fill = Color(0.16, 0.125, 0.05, 0.97)
			edge = UiKit.AMBER
		elif is_hovered():
			edge = Color(UiKit.AMBER, 0.6) if not next else UiKit.AMBER.lightened(0.2)
		draw_style_box(MenuKit.soft(fill, edge, 10, bw, 8), r)
		if not locked:
			UiKit.sheen(self, r, 0.5)
		var pad := 20.0
		var w := size.x - pad * 2.0
		var band := 50.0 if next else 0.0       # The action band at the foot of the next card.
		var foot := size.y - (112.0 if not next else 64.0 + band)
		var tf := UiKit.title_font()
		var bf := UiKit.font()
		# Shared rows, so neighbours line up: the art; a two-line title slot
		# (the title sits on its last line); place and time; the record at
		# the foot.
		var tfs := 30 if big else 27
		var tlh := 33.0 if big else 30.0
		var ms := 18 if big else 16           # Place.
		var ss := 17 if big else 15           # Time.
		var lh := 22.0 if big else 19.0
		var tlines := MenuKit.wrap(String(info.get("title", "")).to_upper(), tf, tfs, w)
		var wlines := MenuKit.wrap(String(info.get("when", "")), bf, ss, w)
		var slot := float(clampi(slot_lines, 1, 2))
		var block := slot * tlh - 2.0 + 24.0 + lh
		var extra := (mini(wlines.size(), 2) - 1) * 19.0
		extra = (mini(wlines.size(), 2) - 1) * lh
		# The text block stands on the same line on every card, whatever its foot.
		var ty := size.y - 114.0 - 16.0 - block
		var top := 46.0 if not next else 46.0
		var art := Rect2(Vector2(pad - 6.0, top), Vector2(size.x - pad * 2.0 + 12.0, maxf(0.0, ty - top - 16.0)))
		if art.size.y > 44.0:
			# The art is a small map inset: dark ground, faint contours, the
			# level's sketch in mid and light ground values on top.
			draw_style_box(MenuKit.soft(Color(0.141, 0.169, 0.161, 0.92), Color(1, 1, 1, 0.08), 4), art)
			MenuKit.topo(self, art.grow(-2.0), index + 1, Color(0.62, 0.72, 0.78, 0.09))
			var sketch := Color(0.78, 0.84, 0.86, 0.75)
			var acc := Color(MenuKit.LOCK_TEXT, 0.65) if locked else accent
			var foe := Color(0.85, 0.47, 0.41, 0.5 if locked else 0.95)
			MenuKit.motif(self, String(info.get("id", "")), art.grow(-8.0), sketch, acc, foe)
		# The chapter along the top, or the NEXT band.
		var chap := String(info.get("chapter", "")).to_upper()
		if next:
			var bandp := PackedVector2Array([Vector2(10, 0), Vector2(size.x, 0), Vector2(size.x, 34), Vector2(0, 34), Vector2(0, 10)])
			draw_colored_polygon(bandp, accent)
			MenuKit.text_mid(self, UiKit.caps(), "NEXT TRAINING" if training else "NEXT MISSION", pad, 17, 14, UiKit.DARK_TEXT)
			var cw := UiKit.caps().get_string_size(chap, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
			MenuKit.text_mid(self, UiKit.caps(), chap, size.x - pad - cw, 17, 14, UiKit.DARK_TEXT)
		else:
			draw_rect(Rect2(Vector2(pad, 26), Vector2(16, 2)), Color(accent, 0.55) if locked else accent)
			MenuKit.text_mid(self, UiKit.caps(), chap, pad + 24, 27, 15, accent.lerp(MenuKit.LOCK_TEXT, 0.35) if locked else accent)
			if locked:
				UiKit.draw_icon(self, "lock", Vector2(size.x - pad - 8, 27), 16.0, MenuKit.LOCK_NOTE)
			elif state == 2:
				MenuKit.chip(self, "WON", Vector2(size.x - pad + 4, 16), UiKit.GREEN, false, true)
		var y := ty
		for k in mini(tlines.size(), 2):
			draw_string(tf, Vector2(pad, y + tfs * 0.72), tlines[k], HORIZONTAL_ALIGNMENT_LEFT, -1, tfs, MenuKit.LOCK_TITLE if locked else UiKit.INK)
			y += tlh
		y = ty + slot * tlh - 2.0
		draw_string(bf, Vector2(pad, y + ms - 2), MenuKit.fit(String(info.get("place", "")), bf, ms, w), HORIZONTAL_ALIGNMENT_LEFT, -1, ms, MenuKit.LOCK_TEXT if locked else UiKit.DIM)
		y += lh + 3.0
		for k in mini(wlines.size(), 2):
			draw_string(bf, Vector2(pad, y + ss - 1), wlines[k], HORIZONTAL_ALIGNMENT_LEFT, -1, ss, MenuKit.LOCK_TEXT if locked else MenuKit.ROW_SUB)
			y += lh
		# The record block at the foot.
		draw_line(Vector2(pad, foot), Vector2(size.x - pad, foot), Color(1, 1, 1, 0.1), 1.0)
		var cf := UiKit.caps()
		var nf := UiKit.num()
		if locked:
			UiKit.draw_icon(self, "lock", Vector2(pad + 9, foot + 32), 18.0, MenuKit.LOCK_NOTE)
			draw_multiline_string(bf, Vector2(pad + 30, foot + 37), lock_note, HORIZONTAL_ALIGNMENT_LEFT, w - 30, ms, 3, MenuKit.LOCK_NOTE)
		elif state == 2:
			draw_string(cf, Vector2(pad, foot + 25), "BEST TIME", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, UiKit.DIM)
			MenuKit.stars(self, Vector2(size.x - pad, foot + 20), int(best.get("stars", 0)), 8.0)
			draw_string(nf, Vector2(pad, foot + 60), Campaign.clock(int(best.get("time", 0))), HORIZONTAL_ALIGNMENT_LEFT, -1, 36, UiKit.INK)
			var sc := "Score %s" % UiKit.money(int(best.get("score", 0)))
			draw_string(bf, Vector2(pad, foot + 88), sc, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, MenuKit.ROW_SUB)
			var par := "Par %s" % Campaign.clock(int(info.get("par", 0)))
			var pw := bf.get_string_size(par, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
			draw_string(bf, Vector2(size.x - pad - pw, foot + 88), par, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, MenuKit.ROW_SUB)
		elif next:
			draw_string(cf, Vector2(pad, foot + 25), "PAR TIME", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, UiKit.DIM)
			draw_string(nf, Vector2(pad, foot + 54), Campaign.clock(int(info.get("par", 0))), HORIZONTAL_ALIGNMENT_LEFT, -1, 30, UiKit.INK)
			var br := Rect2(Vector2(0, size.y - band), Vector2(size.x, band))
			draw_rect(Rect2(br.position + Vector2(2, 0), Vector2(br.size.x - 4, br.size.y - 2)), Color(accent, 0.16))
			draw_line(br.position + Vector2(2, 0), Vector2(br.end.x - 2, br.position.y), Color(accent, 0.6), 1.0)
			var lab := "OPEN BRIEFING"
			var sf := UiKit.bold_wide()
			var lw := sf.get_string_size(lab, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
			MenuKit.text_mid(self, sf, lab, pad, br.get_center().y, 18, accent.lightened(0.15))
			MenuKit.chevron(self, Vector2(pad + lw + 14, br.get_center().y), 13.0, accent, 1.0, 2.4)
		else:
			draw_string(cf, Vector2(pad, foot + 25), "PAR TIME", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, UiKit.DIM)
			draw_string(nf, Vector2(pad, foot + 60), Campaign.clock(int(info.get("par", 0))), HORIZONTAL_ALIGNMENT_LEFT, -1, 36, Color(UiKit.INK, 0.8))


## The shortcut card on the main screen: the next operation of the
## campaign, one tap from its briefing.
class OperationCard:
	extends Button
	var head: String = "NEXT OPERATION"
	var chapter: String = ""
	var title: String = ""
	var place: String = ""
	var accent: Color = UiKit.AMBER
	var action: String = "OPEN BRIEFING"
	var note: String = ""      ## A line over the action band, when it needs one.
	var quiet: bool = false    ## A charcoal action band: the main action is elsewhere.
	var _tl: PackedStringArray = []
	var _pl: PackedStringArray = []

	func _init() -> void:
		flat = true
		text = ""
		focus_mode = Control.FOCUS_NONE
		custom_minimum_size = Vector2(380, 150)
		mouse_entered.connect(queue_redraw)
		mouse_exited.connect(queue_redraw)
		button_down.connect(queue_redraw)
		button_up.connect(queue_redraw)

	## Sets the width and grows the card to fit its title and place.
	func layout(w: float) -> void:
		var inner := w - 40.0
		_tl = MenuKit.wrap(title.to_upper(), UiKit.title_font(), 28, inner)
		_pl = PackedStringArray()
		for part in place.split("\n"):
			_pl.append_array(MenuKit.wrap(part, UiKit.font(), 16, inner))
		var h := 24.0 + 18.0 + 10.0 + 18.0 + 8.0 + _tl.size() * 31.0 + 4.0 + mini(_pl.size(), 2) * 21.0 + 12.0 + 56.0
		if note != "":
			h += 26.0
		custom_minimum_size = Vector2(w, h)

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		var fill := Color(0.032, 0.039, 0.044, 0.86)
		var edge := Color(1, 1, 1, 0.14)
		if is_pressed():
			fill = Color(0.16, 0.125, 0.05, 0.95)
			edge = UiKit.AMBER
		elif is_hovered():
			edge = Color(UiKit.AMBER, 0.6)
		var sb := MenuKit.soft(fill, edge, 10, 1, 8)
		draw_style_box(sb, r)
		draw_rect(Rect2(Vector2(12, 0), Vector2(40, 2)), accent)
		var pad := 20.0
		var y := 24.0
		MenuKit.text_mid(self, UiKit.caps(), head, pad, y + 2, 14, accent)
		y += 26.0
		MenuKit.text_mid(self, UiKit.caps(), chapter.to_upper(), pad, y + 2, 14, UiKit.DIM)
		y += 22.0
		var tf := UiKit.title_font()
		for line in _tl:
			draw_string(tf, Vector2(pad, y + 22), line, HORIZONTAL_ALIGNMENT_LEFT, -1, 28, UiKit.INK)
			y += 31.0
		y += 4.0
		for k in mini(_pl.size(), 2):
			draw_string(UiKit.font(), Vector2(pad, y + 14), _pl[k], HORIZONTAL_ALIGNMENT_LEFT, -1, 16, MenuKit.ROW_SUB)
			y += 21.0
		if note != "":
			draw_string(UiKit.semi(), Vector2(pad, y + 20), note, HORIZONTAL_ALIGNMENT_LEFT, size.x - pad * 2, 17, UiKit.INK)
		var br := Rect2(Vector2(0, size.y - 56.0), Vector2(size.x, 56.0))
		var lit := not quiet or is_hovered() or is_pressed()
		draw_rect(Rect2(br.position + Vector2(1, 0), br.size - Vector2(2, 1)), Color(accent, 0.13) if lit else Color(1, 1, 1, 0.04))
		draw_line(br.position + Vector2(1, 0), Vector2(br.end.x - 1, br.position.y), Color(accent, 0.5) if lit else Color(1, 1, 1, 0.12), 1.0)
		var sf := UiKit.bold_wide()
		var lw := sf.get_string_size(action, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
		MenuKit.text_mid(self, sf, action, pad, br.get_center().y, 18, accent.lightened(0.15) if lit else UiKit.INK)
		MenuKit.chevron(self, Vector2(pad + lw + 14, br.get_center().y), 13.0, accent if lit else UiKit.DIM, 1.0, 2.4)
