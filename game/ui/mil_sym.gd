class_name MilSym
extends RefCounted
## Military map symbols and tactical graphics in the manner of NATO APP-6,
## drawn in code: the shapes real operations maps use, in place of generic
## diamonds and rings.
##
## Frames: friendly a rectangle (1.5 : 1), hostile a diamond. Marks inside:
## infantry a cross corner to corner, armour an oval, mechanised both,
## anti-armour an inverted V, artillery a dot, recon one diagonal. An HQ
## carries a staff down from its frame's lower left. Installations (bases)
## carry a small block on top. Tactical graphics: an objective's outline with
## its name, an axis of advance, a phase line, bridge and ford marks.

const FRIEND_FILL := Color(0.5, 0.72, 0.9, 0.92)     ## Muted APP-6 friendly blue.
const HOSTILE_FILL := Color(0.9, 0.5, 0.45, 0.92)    ## Muted APP-6 hostile red.
const INK := Color(0.05, 0.06, 0.06, 0.95)           ## Frame and mark lines.
const HALO := Color(0.02, 0.028, 0.032, 0.6)         ## A dark edge round a symbol, so it stands off the ground.

enum { INF, ARMOUR, MECH, ANTI_ARMOUR, ARTILLERY, RECON, HQ, SUPPLY, FORT, NONE }


## One unit or position symbol centred on c, s pixels tall.
static func unit(ci: CanvasItem, c: Vector2, s: float, hostile: bool, kind: int, installation: bool = false, staff: bool = true) -> void:
	# A headquarters is drawn a size up: it is the one that matters most.
	if kind == HQ:
		s *= 1.34
	var lw := maxf(1.4, s * 0.075)
	if hostile:
		var d := s * 0.62
		var pts := PackedVector2Array([c + Vector2(0, -d), c + Vector2(d, 0), c + Vector2(0, d), c + Vector2(-d, 0)])
		var ring := pts.duplicate()
		ring.append(pts[0])
		ci.draw_polyline(ring, HALO, lw + 2.2, true)
		ci.draw_colored_polygon(pts, HOSTILE_FILL)
		ci.draw_polyline(ring, INK, lw, true)
		_mark(ci, c, Vector2(d * 0.62, d * 0.62), kind, lw)
		if kind == HQ and staff:
			ci.draw_line(c + Vector2(-d, 0), c + Vector2(-d, d * 1.5), INK, lw, true)
		if installation:
			ci.draw_rect(Rect2(c + Vector2(-d * 0.3, -d - s * 0.16), Vector2(d * 0.6, s * 0.16)), INK)
		return
	var half := Vector2(s * 0.75, s * 0.5)
	var r := Rect2(c - half, half * 2.0)
	ci.draw_rect(r.grow(lw * 0.5 + 1.0), HALO, false, 1.6)
	ci.draw_rect(r, FRIEND_FILL)
	ci.draw_rect(r, INK, false, lw)
	_mark(ci, c, half, kind, lw)
	if kind == HQ and staff:
		ci.draw_line(r.position + Vector2(0, r.size.y), r.position + Vector2(0, r.size.y + s * 0.75), INK, lw, true)
	if installation:
		ci.draw_rect(Rect2(c + Vector2(-half.x * 0.3, -half.y - s * 0.16), Vector2(half.x * 0.6, s * 0.16)), INK)


static func _mark(ci: CanvasItem, c: Vector2, half: Vector2, kind: int, lw: float) -> void:
	match kind:
		INF:
			ci.draw_line(c - half, c + half, INK, lw, true)
			ci.draw_line(c + Vector2(-half.x, half.y), c + Vector2(half.x, -half.y), INK, lw, true)
		ARMOUR:
			_oval(ci, c, half * Vector2(0.62, 0.5), lw)
		MECH:
			ci.draw_line(c - half, c + half, INK, lw, true)
			ci.draw_line(c + Vector2(-half.x, half.y), c + Vector2(half.x, -half.y), INK, lw, true)
			_oval(ci, c, half * Vector2(0.62, 0.5), lw)
		ANTI_ARMOUR:
			ci.draw_polyline(PackedVector2Array([c + Vector2(-half.x, half.y), c + Vector2(0, -half.y), c + Vector2(half.x, half.y)]), INK, lw, true)
		ARTILLERY:
			ci.draw_circle(c, maxf(2.0, half.y * 0.28), INK, true, -1.0, true)
		RECON:
			ci.draw_line(c + Vector2(-half.x, half.y), c + Vector2(half.x, -half.y), INK, lw, true)
		SUPPLY:
			ci.draw_line(c + Vector2(-half.x, half.y * 0.45), c + Vector2(half.x, half.y * 0.45), INK, lw, true)
		FORT:
			# A strongpoint's battlements across the middle.
			var pts := PackedVector2Array()
			var n := 4
			for k in n * 2 + 1:
				var x := -half.x * 0.66 + half.x * 1.32 * float(k) / float(n * 2)
				var up := -half.y * 0.3 if k % 4 == 1 or k % 4 == 2 else half.y * 0.15
				pts.append(c + Vector2(x, up))
			ci.draw_polyline(pts, INK, lw, true)
		HQ:
			# Light on dark, so it reads at a key's size.
			var hs := int(maxf(8.0, half.y * 1.15))
			UiKit.draw_centered(ci, UiKit.caps(), "HQ", c + Vector2(0.7, 0.7), hs, Color(0, 0, 0, 0.55))
			UiKit.draw_centered(ci, UiKit.caps(), "HQ", c, hs, Color(0.06, 0.07, 0.07))


static func _oval(ci: CanvasItem, c: Vector2, rad: Vector2, lw: float) -> void:
	var pts := PackedVector2Array()
	for k in 25:
		var a := TAU * float(k) / 24.0
		pts.append(c + Vector2(cos(a) * rad.x, sin(a) * rad.y))
	ci.draw_polyline(pts, INK, lw, true)


## An objective: a closed, slightly irregular outline round c with its
## name ("OBJ HILL 412") written along its top edge.
static func objective(ci: CanvasItem, c: Vector2, rad: Vector2, name: String, col: Color, seed_value: float = 0.0, filled: bool = false, bounds: Rect2 = Rect2()) -> Rect2:
	var pts := PackedVector2Array()
	for k in 37:
		var a := TAU * float(k) / 36.0
		var wob := 1.0 + 0.025 * sin(a * 2.0 + seed_value) + 0.015 * sin(a * 3.0 + seed_value * 1.7)
		pts.append(c + Vector2(cos(a) * rad.x, sin(a) * rad.y) * wob)
	if filled:
		ci.draw_colored_polygon(pts, Color(col, 0.16))
	ci.draw_polyline(pts, Color(0, 0, 0, 0.4), 3.2, true)
	ci.draw_polyline(pts, col, 1.8, true)
	var f := UiKit.caps()
	var fs := 13
	var box := objective_plate(c, rad, name, bounds)
	ci.draw_style_box(MenuKit.soft(Color(0.04, 0.05, 0.05, 0.86), Color(col, 0.45), 2), box)
	ci.draw_string(f, box.position + Vector2(5, fs + 1), name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
	return box


## Where an objective's name plate goes: over the outline, or under it
## where there is no room over it, and inside `bounds` (when given). Known
## before anything is drawn, so other marks can be set clear of it.
static func objective_plate(c: Vector2, rad: Vector2, name: String, bounds: Rect2 = Rect2()) -> Rect2:
	var fs := 13
	var w := UiKit.caps().get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var at := Vector2(c.x - w * 0.5, c.y - rad.y - 10.0)
	if bounds.size.x > 0.0:
		if at.y - float(fs) - 3.0 < bounds.position.y:
			at.y = c.y + rad.y + float(fs) + 10.0
		at.x = clampf(at.x, bounds.position.x + 7.0, bounds.end.x - w - 7.0)
	return Rect2(at - Vector2(5, fs + 1), Vector2(w + 10, fs + 7))


## An axis of advance: a broad hollow arrow along pts (two side lines and an
## open arrowhead), the way an order shows the main effort.
static func axis(ci: CanvasItem, pts: PackedVector2Array, width: float, col: Color, fill_alpha: float = 0.12) -> void:
	if pts.size() < 2:
		return
	var l := PackedVector2Array()
	var r := PackedVector2Array()
	var head := maxf(width * 1.1, 10.0)
	var n := pts.size()
	# Stop the shaft short of the tip; the head closes it.
	var tip := pts[n - 1]
	var back := tip - (tip - pts[n - 2]).normalized() * head * 1.4
	var shaft := pts.duplicate()
	shaft[n - 1] = back
	for i in n:
		var a := shaft[maxi(i - 1, 0)]
		var b := shaft[mini(i + 1, n - 1)]
		var d := (b - a).normalized()
		var nv := Vector2(-d.y, d.x) * width * 0.5
		l.append(shaft[i] + nv)
		r.append(shaft[i] - nv)
	var dlast := (tip - back).normalized()
	var nlast := Vector2(-dlast.y, dlast.x)
	var poly := PackedVector2Array(l)
	poly.append(back + nlast * (width * 0.5 + head * 0.55))
	poly.append(tip)
	poly.append(back - nlast * (width * 0.5 + head * 0.55))
	for i in range(n - 1, -1, -1):
		poly.append(r[i])
	if fill_alpha > 0.0 and Geometry2D.triangulate_polygon(poly).size() > 0:
		ci.draw_colored_polygon(poly, Color(col, fill_alpha))
	var ring := poly.duplicate()
	ring.append(poly[0])
	ci.draw_polyline(ring, Color(0, 0, 0, 0.45), 4.0, true)
	ci.draw_polyline(ring, col, 2.0, true)


## A route: a fine line along pts with a dark edge and an open arrowhead,
## the way an order shows the way in without covering the ground.
static func route(ci: CanvasItem, pts: PackedVector2Array, col: Color, width: float = 3.0) -> void:
	if pts.size() < 2:
		return
	ci.draw_polyline(pts, Color(0.02, 0.028, 0.032, 0.45), width + 1.6, true)
	ci.draw_polyline(pts, col, width, true)
	var tip := pts[pts.size() - 1]
	var d := (tip - pts[pts.size() - 2]).normalized()
	var nv := Vector2(-d.y, d.x)
	var head := PackedVector2Array([tip - d * 10.0 + nv * 6.0, tip, tip - d * 10.0 - nv * 6.0])
	ci.draw_polyline(head, Color(0.02, 0.028, 0.032, 0.45), width + 1.6, true)
	ci.draw_polyline(head, col, width, true)


## A phase line: a line across the ground with its name at both ends.
static func phase_line(ci: CanvasItem, a: Vector2, b: Vector2, name: String, col: Color, line: bool = true, ends: int = 3) -> void:
	if line:
		MenuKit.dashed(ci, a, b, Color(col, 0.85), 1.6, 10.0)
	var f := UiKit.caps()
	var label := "PL " + name
	for k in 2:
		if ends & (1 << k) == 0:
			continue
		var p: Vector2 = [a, b][k]
		var w := f.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		# The names sit just inside the line's ends.
		# (The far end's name goes under the line, clear of marks named over it.)
		var at := Vector2(p.x + 10.0 if k == 0 else p.x - w - 10.0, p.y + 4.0)
		ci.draw_style_box(MenuKit.soft(Color(0.04, 0.05, 0.05, 0.9), Color(0, 0, 0, 0), 2, 0), Rect2(at - Vector2(5, 12), Vector2(w + 10, 16)))
		ci.draw_string(f, at, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, col)


## A bridge over water at q, its deck along `along`.
static func bridge(ci: CanvasItem, q: Vector2, along: Vector2, s: float, col: Color) -> void:
	var d := along.normalized()
	var n := Vector2(-d.y, d.x)
	for e: float in [-1.0, 1.0]:
		var side := n * s * 0.32 * e
		var line := PackedVector2Array([q - d * s * 0.6 + side + n * s * 0.18 * e, q - d * s * 0.42 + side, q + d * s * 0.42 + side, q + d * s * 0.6 + side + n * s * 0.18 * e])
		ci.draw_polyline(line, Color(0, 0, 0, 0.6), 4.0, true)
		ci.draw_polyline(line, col, 2.0, true)


## A ford at q: a row of short strokes across the current.
static func ford(ci: CanvasItem, q: Vector2, along: Vector2, s: float, col: Color) -> void:
	var d := along.normalized()
	var n := Vector2(-d.y, d.x)
	for k in 4:
		var at := q + d * (-s * 0.45 + s * 0.3 * float(k))
		ci.draw_line(at - n * s * 0.2, at + n * s * 0.2, Color(0, 0, 0, 0.6), 4.0, true)
		ci.draw_line(at - n * s * 0.2, at + n * s * 0.2, col, 2.0, true)
