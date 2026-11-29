class_name CardButton
extends BaseButton
## A command tile: picture, name, price, a count of what is queued and a
## clock wipe that clears as the work is done. Tap to act; hold to do the
## opposite (cancel) or read. An unused tile draws nothing at all.

signal held

var icon: Texture2D
var title: String = ""
var glyph: String = ""   ## Text, or "@name" for a vector icon from UiKit.
var number: int = 0      ## A figure drawn inside the icon (the building number on "cycle").
var cost: int = -1
var badge: int = 0
var progress: float = -1.0
var locked: bool = false
var done: bool = false   ## Finished for good (research): a tick in the corner.
var count_text: String = ""  ## "2/2": how many you have of what you may have, top right.
var sym: int = -1            ## A unit's APP-6 symbol (MilSym kind), drawn in the corner; -1 none.
var count_full: bool = false ## At the limit: the count turns red and the tile dims.
var affordable: bool = true
var accent: Color = UiKit.AMBER
var active: bool = false
var compact: bool = false  ## Small shortcut tile: glyph only, larger.
var bare: bool = false     ## Part of a strip: no plate of its own until touched or lit.
var style: int = 0         ## 0 a unit or building tile, 1 a quiet order, 2 the main order (tinted).

var _down_at: float = -1.0
var _held_fired: bool = false
var _press: float = 0.0
var _sig: int = 0   ## What the tile last drew from: it redraws only when that changes.


func _init() -> void:
	custom_minimum_size = Vector2(84, 84)
	focus_mode = Control.FOCUS_NONE
	button_down.connect(func() -> void:
		_down_at = Time.get_ticks_msec() / 1000.0
		_held_fired = false)
	button_up.connect(func() -> void: _down_at = -1.0)


func _process(dt: float) -> void:
	if _down_at >= 0.0 and not _held_fired and Time.get_ticks_msec() / 1000.0 - _down_at > 0.45:
		_held_fired = true
		UiKit.buzz(20)
		held.emit()
	_press = move_toward(_press, 1.0 if is_pressed() else 0.0, dt * 12.0)
	# Twenty-odd tiles redrawn every frame cost a phone real time; most
	# frames nothing on a tile has changed.
	var sig := [icon, title, glyph, number, cost, badge, int(progress * 300.0), locked, done, count_text, count_full,
		affordable, accent, active, compact, bare, style, disabled, is_hovered(), is_pressed(), _press, size].hash()
	if sig != _sig:
		_sig = sig
		queue_redraw()


## True when the press that is ending was a hold, so the tap is skipped.
func was_held() -> bool:
	return _held_fired


func _empty() -> bool:
	return icon == null and title == "" and glyph == ""


func _draw() -> void:
	if _empty():
		return
	var inset := 1.0 + _press * 1.5
	var r := Rect2(Vector2(inset, inset), size - Vector2(inset, inset) * 2.0)
	var fill := UiKit.TILE
	var edge := Color(1, 1, 1, 0.07)
	var border := 1
	if style == 1:
		fill = Color(1, 1, 1, 0.025)
		edge = Color(1, 1, 1, 0.09)
	elif style == 2:
		fill = UiKit.TILE.lerp(accent, 0.16)
		edge = Color(accent, 0.45)
	if active:
		fill = Color(0.2, 0.155, 0.05, 1.0)
		edge = UiKit.AMBER
		border = 2
	elif _press > 0.01:
		fill = fill.lerp(Color(0.25, 0.19, 0.06, 1.0), _press)
		edge = edge.lerp(UiKit.AMBER, _press)
	elif is_hovered() and not disabled:
		edge = Color(UiKit.AMBER, 0.45)
	if bare:
		if active:
			draw_rect(r, Color(UiKit.STEEL, 0.12))
			draw_rect(Rect2(Vector2(r.position.x + 8, r.end.y - 3), Vector2(r.size.x - 16, 3)), UiKit.STEEL)
		elif _press > 0.01:
			draw_rect(r, Color(1.0, 0.72, 0.2, 0.18 * _press))
		elif is_hovered():
			draw_rect(r, Color(1, 1, 1, 0.05))
	else:
		draw_style_box(UiKit.flat(fill, edge, 6, border), r)
		if style != 1:
			UiKit.sheen(self, r, 0.7)
	var fade := 0.32 if locked else (0.5 if count_full else 1.0)
	var f := UiKit.bold()
	var name_h := 0.0 if title == "" else (14.0 if compact else 22.0)
	var cost_h := 20.0 if cost >= 0 else 0.0
	var well := Rect2(r.position + Vector2(4, 4 + cost_h), r.size - Vector2(8, 8 + name_h + cost_h))
	if icon != null:
		var side := minf(well.size.x, well.size.y) * 1.2 + 10.0
		var at := well.position + (well.size - Vector2(side, side)) * 0.5 + Vector2(0, 2)
		draw_texture_rect(icon, Rect2(at, Vector2(side, side)), false, Color(fade, fade, fade, fade * 0.5 + 0.5))
	elif glyph.begins_with("@"):
		var s := minf(well.size.x, well.size.y) * (0.62 if compact else 0.56)
		UiKit.draw_icon(self, glyph.substr(1), well.get_center(), s, Color(accent, fade))
		if number > 0:
			UiKit.draw_centered(self, f, str(number), well.get_center(), int(s * 0.5), Color(UiKit.INK, fade))
	elif glyph != "":
		var gs := int(minf(well.size.y * 0.52, 22.0))
		UiKit.draw_centered(self, f, glyph, well.get_center(), gs, Color(accent, fade))
	# Clock wipe: the dark part is the work still to do.
	if progress >= 0.0:
		var c := well.get_center()
		var rad := well.size.length() * 0.5
		var pts := PackedVector2Array([c])
		var from := -PI * 0.5 + TAU * clampf(progress, 0.0, 1.0)
		var steps := 24
		for k in steps + 1:
			var a := lerpf(from, PI * 1.5, float(k) / float(steps))
			var p := c + Vector2(cos(a), sin(a)) * rad
			pts.append(Vector2(clampf(p.x, well.position.x, well.end.x), clampf(p.y, well.position.y, well.end.y)))
		if pts.size() >= 3 and progress < 0.995:
			draw_colored_polygon(pts, Color(0, 0, 0, 0.55))
		draw_rect(Rect2(Vector2(well.position.x, well.end.y - 3), Vector2(well.size.x, 3)), Color(0, 0, 0, 0.5))
		draw_rect(Rect2(Vector2(well.position.x, well.end.y - 3), Vector2(well.size.x * clampf(progress, 0.0, 1.0), 3)), UiKit.CYAN)
	if title != "" and not compact:
		_draw_title(r, UiKit.label_font(), fade)
	elif title != "":
		UiKit.draw_centered(self, UiKit.label_font(), title, Vector2(r.get_center().x, r.end.y - 11.0), 14, Color(UiKit.INK, 0.85))
	if cost >= 0:
		var txt := str(cost)
		var cf := UiKit.num()
		var tag := Rect2(r.position + Vector2(1, 1), Vector2(r.size.x - 2, 20))
		draw_rect(tag, Color(0, 0, 0, 0.45))
		UiKit.draw_icon(self, "coin", tag.position + Vector2(12, 10), 11.0, Color(0.86, 0.84, 0.76) if affordable else UiKit.RED)
		draw_string(cf, tag.position + Vector2(22, 15), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(0.93, 0.92, 0.87) if affordable else UiKit.RED)
	if sym >= 0 and not locked:
		MilSym.unit(self, Vector2(r.end.x - 17.0, r.position.y + (20.0 if cost >= 0 else 0.0) + 14.0), 13.0, false, sym)
	if badge > 0:
		var bt := str(badge)
		var bw := maxf(20.0, f.get_string_size(bt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x + 8.0)
		var chip := Rect2(Vector2(r.end.x - bw - 3.0, r.position.y + 3.0), Vector2(bw, 20))
		draw_style_box(UiKit.flat(UiKit.CYAN, Color(0, 0, 0, 0), 3), chip)
		UiKit.draw_centered(self, f, bt, chip.get_center(), 15, Color(0.02, 0.06, 0.09))
	if count_text != "" and not locked:
		var cf2 := UiKit.num()
		var cw2 := cf2.get_string_size(count_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
		var tag2 := Rect2(Vector2(r.end.x - cw2 - 13.0, r.position.y + 3.0), Vector2(cw2 + 10.0, 18.0))
		draw_style_box(UiKit.flat(Color(0.35, 0.05, 0.04, 0.85) if count_full else Color(0, 0, 0, 0.6), Color(0, 0, 0, 0), 4), tag2)
		draw_string(cf2, tag2.position + Vector2(5, 14), count_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1.0, 0.55, 0.5) if count_full else Color(UiKit.INK, 0.8))
	if done:
		var dc := Vector2(r.end.x - 14.0, r.position.y + 14.0)
		draw_circle(dc, 11.0, Color(0.05, 0.16, 0.08, 0.95), true, -1.0, true)
		draw_arc(dc, 11.0, 0.0, TAU, 24, UiKit.GREEN, 1.5, true)
		draw_polyline(PackedVector2Array([dc + Vector2(-5.0, 0.5), dc + Vector2(-1.5, 4.0), dc + Vector2(5.5, -4.0)]), UiKit.GREEN, 2.6, true)
	if locked:
		var lc := Vector2(r.end.x - 13.0, r.position.y + 13.0) if badge == 0 else well.get_center()
		draw_circle(lc, 10.0, Color(0, 0, 0, 0.65), true, -1.0, true)
		UiKit.draw_icon(self, "lock", lc, 13.0, UiKit.DIM)


## The name along the bottom, shrunk to fit, or split over two lines.
func _draw_title(r: Rect2, f: Font, fade: float) -> void:
	var text := title.to_upper()
	var col := Color(UiKit.INK, 0.35 + 0.6 * fade)
	var room := r.size.x - 8.0
	var ts := 15
	var tw := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, ts).x
	while tw > room and ts > 12:
		ts -= 1
		tw = f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, ts).x
	if tw <= room or text.find(" ") < 0:
		draw_string(f, Vector2(r.position.x + (r.size.x - minf(tw, room)) * 0.5, r.end.y - 7.0), text, HORIZONTAL_ALIGNMENT_LEFT, room, ts, col)
		return
	# Two lines, broken at the space nearest the middle.
	var best := -1
	for i in text.length():
		if text[i] == " " and (best < 0 or absi(i - text.length() / 2) < absi(best - text.length() / 2)):
			best = i
	var a := text.left(best)
	var b := text.substr(best + 1)
	ts = 11
	var y := r.end.y - 6.0
	for line: String in [b, a]:
		var lw := f.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, ts).x
		draw_string(f, Vector2(r.position.x + (r.size.x - minf(lw, room)) * 0.5, y), line, HORIZONTAL_ALIGNMENT_LEFT, room, ts, col)
		y -= 12.0
