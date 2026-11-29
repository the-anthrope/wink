class_name Coach
extends Control
## The training coach: one instruction at a time, pointed at the one thing
## to touch next. A soft spotlight lowers the rest of the screen, a marker
## shows exactly what to touch (an outline on a button, a sight on a unit,
## a pin on a spot, the edge of an area, brackets on a building), a
## fingertip shows how (tap, hold, drag, pinch), and a card beside it says
## what to do in a few words.
##
## Locked steps let only the target be touched (and pause, always), so a
## first-time player cannot get lost; a tap anywhere else nudges the card.
## "Next" steps explain a piece of the interface and wait for a tap
## anywhere. Unlocked steps only point. When a step has waited a while the
## card offers a SKIP.
##
## Holds no rules. The HUD works out every frame what to point at (from the
## level script's "teach" step) and sets the fields below; this draws it
## and reports taps. Drawn over the playing interface, under the pause menu
## and other sheets.

signal next_pressed   ## A tap to go on, on a "next" step.
signal blocked        ## A tap somewhere a locked step does not allow.
signal skip_pressed   ## The player chose to skip this step.

# --- Set by the HUD every frame ----------------------------------------------
var text: String = ""            ## The instruction; "" hides the coach.
var title: String = ""           ## The small heading over it.
var footer: String = ""          ## Under it, on "next" steps.
var gesture: String = ""         ## tap, hold, look, pinch, drag, or "" for none.
var mouse: bool = false          ## Show a pointer, not a fingertip, for "look".
var locked: bool = false
var tap_next: bool = false
var can_go: bool = true          ## A "next" tap counts (not in the first moment).
var help: bool = false           ## Waited long enough: offer a SKIP.
var can_skip: bool = true        ## Not on an objective's own step.
var target: Rect2 = Rect2()      ## Where a touch counts, on screen. Zero size: nothing.
var round_target: bool = false   ## A place in the field: the touch area is a circle.
var mark: String = ""            ## How to show it: ui, unit, spot, area, bld.
var mark_r: float = 0.0          ## Drawn size of a unit or spot marker.
var mark_poly: PackedVector2Array = []  ## An area's edge, or a building's footprint.
var off_edge: bool = false       ## The place is off screen: an arrow at the edge.
var off_dir: Vector2 = Vector2.ZERO
var open_rects: Array[Rect2] = []  ## Always touchable (the pause button).
var avoid_rects: Array[Rect2] = [] ## The card keeps off these (panels of the HUD).
var host_rect: Rect2 = Rect2()     ## The panel the target sits in: the card may go above or beside it.

const DIM_SHADER := "shader_type canvas_item;
uniform vec2 size_px = vec2(1600.0, 900.0);
uniform vec4 hole = vec4(0.0);
uniform float corner = 10.0;
uniform float strength = 0.0;
float rbox(vec2 p, vec2 b, float r) {
	vec2 q = abs(p) - b + vec2(r);
	return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - r;
}
void fragment() {
	vec2 p = UV * size_px;
	float a = strength;
	if (hole.z > 0.5) {
		float r = min(corner, min(hole.z, hole.w) * 0.5);
		float d = rbox(p - (hole.xy + hole.zw * 0.5), hole.zw * 0.5, r);
		a *= smoothstep(-4.0, 40.0, d);
	}
	vec2 v = UV - 0.5;
	COLOR = vec4(0.008, 0.012, 0.016, clamp(a * (0.9 + 0.4 * dot(v, v)), 0.0, 0.8));
}"

const CARD_W := 460.0       ## Widest the instruction runs before it wraps.
const GAP := 52.0           ## Between the card and what it points at.
const DIM_LOCK := 0.34
const DIM_NEXT := 0.28

var _dim: ColorRect
var _mat: ShaderMaterial
var _fx: Control
var _card: PanelContainer
var _cap: Label
var _body: Label
var _foot_row: HBoxContainer
var _foot: Label
var _skip: Button
var _ring: StyleBoxFlat

var _time: float = 0.0
var _vis: float = 0.0
var _dim_k: float = 0.0
var _flash: float = 0.0
var _shake: float = 0.0
var _shown: String = ""         ## The text on the card now.
var _shown_t: float = 0.0       ## When it changed.
var _hole: Rect2 = Rect2()      ## The opening, easing toward the target.
var _card_at: Vector2 = Vector2.ZERO
var _card_snap: bool = true
var _choice: int = -1           ## Which placement the card took.
var _last_press: float = -10.0
var _side: int = -1             ## Where the card sits from the target: 0 above, 1 below, 2 left, 3 right.


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_dim = ColorRect.new()
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = DIM_SHADER
	_mat = ShaderMaterial.new()
	_mat.shader = sh
	_dim.material = _mat
	add_child(_dim)
	_fx = Control.new()
	_fx.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fx.draw.connect(_draw_fx)
	add_child(_fx)
	_card = PanelContainer.new()
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.add_theme_stylebox_override("panel", UiKit.padded(UiKit.flat(Color(0.032, 0.04, 0.046, 0.96), Color(1, 1, 1, 0.12), 10, 1, 14), 22, 12, 22, 14))
	_card.draw.connect(func() -> void:
		UiKit.sheen(_card, Rect2(Vector2.ZERO, _card.size), 0.8)
		# An amber spine down the left edge, below the cut corner.
		_card.draw_rect(Rect2(Vector2(0, 12), Vector2(3, _card.size.y - 18)), UiKit.AMBER))
	add_child(_card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.add_child(v)
	_cap = UiKit.caption("", 13, UiKit.AMBER)
	v.add_child(_cap)
	_body = UiKit.label("", 23, UiKit.INK)
	_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_body)
	_foot_row = HBoxContainer.new()
	_foot_row.add_theme_constant_override("separation", 14)
	_foot_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(_foot_row)
	_foot = UiKit.caption("", 13, Color(0.86, 0.88, 0.86))
	_foot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_foot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_foot_row.add_child(_foot)
	_skip = UiKit.secondary("SKIP STEP", 15, Vector2(132, 40))
	_skip.focus_mode = Control.FOCUS_NONE
	_skip.pressed.connect(func() -> void: skip_pressed.emit())
	_foot_row.add_child(_skip)
	_ring = StyleBoxFlat.new()
	_ring.draw_center = false
	_ring.set_border_width_all(2)
	_ring.corner_radius_top_left = 9
	_ring.corner_radius_bottom_right = 9
	_ring.corner_detail = 1
	_ring.anti_aliasing = true
	visible = false


## Whether a point is the coach's to catch. Outside a locked or "next" step
## nothing is: the game underneath gets every touch.
func _has_point(p: Vector2) -> bool:
	if not visible or _vis < 0.5 or not (locked or tap_next):
		return false
	for r in open_rects:
		if r.has_point(p):
			return false
	if _skip.is_visible_in_tree() and Rect2(_skip.global_position - global_position, _skip.size).has_point(p):
		return false
	if tap_next:
		return true
	if target.size == Vector2.ZERO:
		return false  # Nothing to point at (yet): never hold the player back.
	return not _in_target(p)


func _in_target(p: Vector2) -> bool:
	if round_target:
		return p.distance_to(target.get_center()) <= target.size.x * 0.5 + 8.0
	return target.grow(6.0).has_point(p)


func _gui_input(e: InputEvent) -> void:
	var press := false
	if e is InputEventMouseButton:
		var mb := e as InputEventMouseButton
		press = mb.pressed and (mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_RIGHT)
	elif e is InputEventScreenTouch:
		press = (e as InputEventScreenTouch).pressed
	# A finger arrives as a touch and again as a mouse click: count it once.
	if press and _time - _last_press > 0.3:
		_last_press = _time
		if tap_next:
			if can_go:
				next_pressed.emit()
		else:
			_shake = 1.0
			_flash = 1.0
			blocked.emit()
	accept_event()


func _process(dt: float) -> void:
	_time += dt
	_vis = move_toward(_vis, 1.0 if text != "" else 0.0, dt * 6.0)
	visible = _vis > 0.0
	if not visible:
		_shown = ""
		_hole = Rect2()
		_card_snap = true
		_choice = -1
		return
	var has := target.size != Vector2.ZERO and not off_edge
	var want := 0.0
	if text != "" and (tap_next or (locked and has)):
		want = DIM_LOCK if locked else DIM_NEXT
	_dim_k = lerpf(_dim_k, want, 1.0 - exp(-8.0 * dt))
	# The opening glides from one target to the next.
	if has:
		_hole = target if _hole.size == Vector2.ZERO else Rect2(
			_hole.position.lerp(target.position, 1.0 - exp(-16.0 * dt)), _hole.size.lerp(target.size, 1.0 - exp(-16.0 * dt)))
	else:
		_hole = Rect2()
	var hr := _hole.grow(12.0) if not round_target else _hole.grow(8.0)
	_mat.set_shader_parameter("size_px", size)
	_mat.set_shader_parameter("hole", Vector4(hr.position.x, hr.position.y, hr.size.x, hr.size.y) if has else Vector4.ZERO)
	_mat.set_shader_parameter("corner", hr.size.x * 0.5 if round_target else 12.0)
	_mat.set_shader_parameter("strength", _dim_k * _vis)
	_flash = maxf(0.0, _flash - dt * 2.4)
	_shake = maxf(0.0, _shake - dt * 3.0)
	_update_card()
	_place_card(dt)
	modulate.a = _vis
	_fx.queue_redraw()


func _update_card() -> void:
	var cap := title if title != "" else "TRAINING"
	if help and not tap_next:
		cap = "NEED A HAND?  ·  " + cap
	if text != _shown:
		_shown = text
		_shown_t = _time
		_body.text = text
		var w := UiKit.font().get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 23).x + 4.0
		_body.custom_minimum_size.x = clampf(w, 180.0, CARD_W)
		_card_snap = true
		_choice = -1
	if _cap.text != cap.to_upper():
		_cap.text = cap.to_upper()
	_skip.visible = help and not tap_next and can_skip
	_foot.visible = (tap_next and footer != "") or _skip.visible
	if tap_next:
		_foot.text = footer
		_foot.modulate.a = 1.0 if can_go else 0.0
	elif _skip.visible:
		_foot.text = "Or skip this step"
		_foot.modulate.a = 0.75
	_card.reset_size()
	# A new instruction fades in with a short slide.
	_card.modulate.a = clampf((_time - _shown_t) / 0.22, 0.0, 1.0)


## Picks where the card goes: of a few places round the target, the one
## that covers the least of the interface and stays close to the target.
func _place_card(dt: float) -> void:
	var vp := size
	var bs := _card.get_combined_minimum_size()
	_card.size = bs
	var m := 16.0
	var t := _point_rect()
	var cands: Array[Vector2] = []
	if t.size == Vector2.ZERO:
		var y := vp.y * (0.2 if gesture == "look" or gesture == "pinch" or gesture == "drag" else 0.14)
		cands = [Vector2((vp.x - bs.x) * 0.5, y), Vector2((vp.x - bs.x) * 0.5, vp.y * 0.3), Vector2(vp.x - bs.x - m, vp.y * 0.2), Vector2(vp.x * 0.3, vp.y * 0.18)]
	else:
		var c := t.get_center()
		cands = [Vector2(c.x - bs.x * 0.5, t.position.y - GAP - bs.y), Vector2(c.x - bs.x * 0.5, t.end.y + GAP),
			Vector2(t.position.x - GAP - bs.x, c.y - bs.y * 0.5), Vector2(t.end.x + GAP, c.y - bs.y * 0.5),
			Vector2(t.position.x - bs.x * 0.2, t.position.y - GAP - bs.y), Vector2(t.end.x - bs.x * 0.8, t.position.y - GAP - bs.y)]
		if host_rect.size != Vector2.ZERO:
			cands.append(Vector2(c.x - bs.x * 0.5, host_rect.position.y - GAP - bs.y))
			cands.append(Vector2(host_rect.end.x - bs.x, host_rect.position.y - GAP - bs.y))
			cands.append(Vector2(host_rect.position.x - GAP - bs.x, c.y - bs.y * 0.5))
	var best := -1
	var best_s := INF
	var scores: Array[float] = []
	for i in cands.size():
		var at := Vector2(clampf(cands[i].x, m, maxf(m, vp.x - bs.x - m)), clampf(cands[i].y, m, maxf(m, vp.y - bs.y - m)))
		cands[i] = at
		var r := Rect2(at, bs)
		var sc := 0.0
		for a in avoid_rects:
			sc += r.intersection(a.grow(6.0)).get_area() * 4.0
		if t.size != Vector2.ZERO:
			sc += r.intersection(t.grow(14.0)).get_area() * 12.0
			sc += r.get_center().distance_to(t.get_center()) * 6.0
		scores.append(sc)
		if sc < best_s:
			best_s = sc
			best = i
	# Stay put unless another place is clearly better (a unit that moves
	# should not make the card hop about).
	if _choice >= 0 and _choice < scores.size() and scores[_choice] <= best_s * 1.3 + 600.0:
		best = _choice
	_choice = best
	var at2: Vector2 = cands[best]
	if t.size == Vector2.ZERO:
		_side = -1
	else:
		var cr := Rect2(at2, bs)
		if cr.end.y <= t.position.y + 4.0:
			_side = 0
		elif cr.position.y >= t.end.y - 4.0:
			_side = 1
		elif cr.end.x <= t.position.x + 4.0:
			_side = 2
		else:
			_side = 3
	if _card_snap:
		_card_at = at2
		_card_snap = false
	else:
		_card_at = _card_at.lerp(at2, 1.0 - exp(-12.0 * dt))
	var slide := (1.0 - clampf((_time - _shown_t) / 0.22, 0.0, 1.0)) * 10.0
	_card.position = _card_at + Vector2(sin(_time * 46.0) * 8.0 * _shake, slide)


## Where the arrow and the card point: the target, or the edge marker for
## a place off screen.
func _point_rect() -> Rect2:
	if off_edge:
		return Rect2(_edge_point() - Vector2(26, 26), Vector2(52, 52))
	return target


func _edge_point() -> Vector2:
	var r := Rect2(Vector2.ZERO, size).grow(-70.0)
	var c := r.get_center()
	var d := off_dir.normalized() if off_dir.length() > 0.01 else Vector2.UP
	var tx := INF if absf(d.x) < 0.001 else (r.size.x * 0.5) / absf(d.x)
	var ty := INF if absf(d.y) < 0.001 else (r.size.y * 0.5) / absf(d.y)
	return c + d * minf(tx, ty)


# --- Drawing -------------------------------------------------------------------

func _draw_fx() -> void:
	var pulse := 0.5 + 0.5 * sin(_time * 4.0)
	var amber := UiKit.AMBER.lerp(Color(1.0, 0.95, 0.8), _flash)
	if off_edge:
		_draw_edge_arrow(amber, pulse)
	elif target.size != Vector2.ZERO:
		match mark:
			"unit":
				_draw_sight(target.get_center(), mark_r, amber, pulse)
			"spot":
				_draw_pin(target.get_center(), mark_r, amber)
			"area":
				_draw_area(amber, pulse)
			"bld":
				_draw_brackets(_poly_rect(), amber, pulse)
			_:
				_draw_outline(amber, pulse)
		_draw_pointer(amber)
		match gesture:
			"tap":
				_draw_tap(_gesture_at())
			"hold":
				_draw_hold(_gesture_at())
	match gesture:
		"look":
			if mouse:
				_draw_edge_push()
			else:
				_draw_look()
		"pinch":
			_draw_pinch()
		"drag":
			_draw_box_drag()


## A button or panel: one thin outline, with a faint pulse outside it.
func _draw_outline(amber: Color, pulse: float) -> void:
	var rr := _hole.grow(6.0)
	_ring.border_color = Color(amber, 0.28 * (1.0 - pulse))
	_ring.set_border_width_all(2)
	_fx.draw_style_box(_ring, rr.grow(3.0 + 6.0 * pulse))
	_ring.border_color = amber
	_ring.set_border_width_all(2 + int(_flash * 2.0))
	_fx.draw_style_box(_ring, rr)


## A unit: four corner brackets close round it, like a sight.
func _draw_sight(c: Vector2, r: float, amber: Color, pulse: float) -> void:
	var s := r * (1.0 + 0.08 * pulse)
	var l := s * 0.5
	var w := 2.5 + _flash * 1.5
	for k in 4:
		var sx := -1.0 if k % 2 == 0 else 1.0
		var sy := -1.0 if k < 2 else 1.0
		var corner := c + Vector2(sx, sy) * s
		_fx.draw_line(corner, corner - Vector2(sx * l, 0), Color(0, 0, 0, 0.45), w + 2.0, true)
		_fx.draw_line(corner, corner - Vector2(0, sy * l), Color(0, 0, 0, 0.45), w + 2.0, true)
		_fx.draw_line(corner, corner - Vector2(sx * l, 0), amber, w, true)
		_fx.draw_line(corner, corner - Vector2(0, sy * l), amber, w, true)


## A spot on the ground: a flat disc with a pulse, and a pin over it.
func _draw_pin(c: Vector2, r: float, amber: Color) -> void:
	var ring := PackedVector2Array()
	for k in 41:
		var a := TAU * k / 40.0
		ring.append(c + Vector2(cos(a) * r, sin(a) * r * 0.58))
	var fill := ring.duplicate()
	fill.remove_at(fill.size() - 1)
	_fx.draw_colored_polygon(fill, Color(amber, 0.13))
	_fx.draw_polyline(ring, amber, 2.0 + _flash * 1.5, true)
	var wk := fmod(_time, 1.4) / 1.4
	var wave := PackedVector2Array()
	var wr := r * (1.0 + 0.7 * wk)
	for k in 41:
		var a := TAU * k / 40.0
		wave.append(c + Vector2(cos(a) * wr, sin(a) * wr * 0.58))
	_fx.draw_polyline(wave, Color(amber, 0.5 * (1.0 - wk)), 1.5, true)
	var tip := c - Vector2(0, r * 0.58 + 8.0)
	_fx.draw_colored_polygon(PackedVector2Array([tip + Vector2(1, 2), tip + Vector2(-9, -13), tip + Vector2(11, -13)]), Color(0, 0, 0, 0.4))
	_fx.draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(-9, -15), tip + Vector2(9, -15)]), amber)


## An area to attack: its edge on the ground, dashed.
func _draw_area(amber: Color, pulse: float) -> void:
	var n := mark_poly.size()
	if n < 4:
		_draw_pin(target.get_center(), mark_r, amber)
		return
	var fill := mark_poly.duplicate()
	fill.remove_at(fill.size() - 1)
	if not Geometry2D.triangulate_polygon(fill).is_empty():
		_fx.draw_colored_polygon(fill, Color(UiKit.RED.lerp(amber, 0.5), 0.08 + 0.04 * pulse))
	for k in range(0, n - 1, 2):
		_fx.draw_line(mark_poly[k], mark_poly[k + 1], Color(amber, 0.9), 2.2 + _flash * 1.5, true)
	_draw_pin(target.get_center(), mark_r * 0.6, amber)


## A building: brackets at the corners of its footprint.
func _draw_brackets(r: Rect2, amber: Color, pulse: float) -> void:
	var g := r.grow(6.0 + 3.0 * pulse)
	var l := minf(g.size.x, g.size.y) * 0.22
	var w := 2.5 + _flash * 1.5
	for corner: Vector2 in [g.position, Vector2(g.end.x, g.position.y), Vector2(g.position.x, g.end.y), g.end]:
		var sx := 1.0 if corner.x < g.get_center().x else -1.0
		var sy := 1.0 if corner.y < g.get_center().y else -1.0
		_fx.draw_line(corner, corner + Vector2(sx * l, 0), Color(0, 0, 0, 0.45), w + 2.0, true)
		_fx.draw_line(corner, corner + Vector2(0, sy * l), Color(0, 0, 0, 0.45), w + 2.0, true)
		_fx.draw_line(corner, corner + Vector2(sx * l, 0), amber, w, true)
		_fx.draw_line(corner, corner + Vector2(0, sy * l), amber, w, true)


func _poly_rect() -> Rect2:
	if mark_poly.is_empty():
		return target
	var r := Rect2(mark_poly[0], Vector2.ZERO)
	for q in mark_poly:
		r = r.expand(q)
	return r


## A short arrow from the card to the marker.
func _draw_pointer(amber: Color) -> void:
	if _side < 0:
		return
	var t := _marker_rect().grow(12.0)
	var cr := Rect2(_card.position, _card.size)
	var tip: Vector2
	var dir: Vector2
	match _side:
		0:
			tip = Vector2(clampf(cr.get_center().x, t.position.x + 12.0, t.end.x - 12.0), t.position.y)
			dir = Vector2.DOWN
		1:
			tip = Vector2(clampf(cr.get_center().x, t.position.x + 12.0, t.end.x - 12.0), t.end.y)
			dir = Vector2.UP
		2:
			tip = Vector2(t.position.x, clampf(cr.get_center().y, t.position.y + 12.0, t.end.y - 12.0))
			dir = Vector2.RIGHT
		_:
			tip = Vector2(t.end.x, clampf(cr.get_center().y, t.position.y + 12.0, t.end.y - 12.0))
			dir = Vector2.LEFT
	var head := tip - dir * 4.0
	var side := Vector2(-dir.y, dir.x)
	var base := head - dir * 16.0
	var card_edge := Vector2(clampf(head.x, cr.position.x, cr.end.x), clampf(head.y, cr.position.y, cr.end.y))
	if card_edge.distance_to(base) > 8.0:
		_fx.draw_line(card_edge, base, Color(amber, 0.4), 1.5, true)
	_fx.draw_colored_polygon(PackedVector2Array([head, base + side * 9.0, base + dir * 4.0, base - side * 9.0]), amber)


## What the marker covers on screen (smaller than the touch area for field targets).
func _marker_rect() -> Rect2:
	match mark:
		"unit":
			var c := target.get_center()
			return Rect2(c - Vector2(mark_r, mark_r), Vector2(mark_r, mark_r) * 2.0)
		"spot":
			var c2 := target.get_center()
			return Rect2(c2 - Vector2(mark_r, mark_r * 0.58 + 24.0), Vector2(mark_r * 2.0, mark_r * 1.16 + 24.0))
		"area", "bld":
			return _poly_rect()
	return target


## Where the fingertip goes: beside a field marker, so the unit or spot
## still shows; by the right edge of a button, above its caption.
func _gesture_at() -> Vector2:
	var c := target.get_center()
	match mark:
		"unit":
			return c + Vector2(mark_r * 0.25, mark_r * 0.3)
		"spot", "area":
			return c + Vector2(mark_r * 0.2, mark_r * 0.1)
		"bld":
			var r := _poly_rect()
			return Vector2(r.end.x - r.size.x * 0.12, r.end.y - r.size.y * 0.12)
	return Vector2(target.end.x - minf(target.size.x * 0.18, 22.0), c.y - target.size.y * 0.08)


## A fingertip pressing, then one ripple where it pressed.
func _draw_tap(c: Vector2) -> void:
	var per := 1.5
	var k := fmod(_time, per) / per
	var press := smoothstep(0.2, 0.3, k) * (1.0 - smoothstep(0.42, 0.56, k))
	var come := 1.0 - smoothstep(0.0, 0.22, k)
	var leave := smoothstep(0.62, 0.95, k)
	var off := Vector2(10.0, 14.0) * maxf(come, leave) + Vector2(1.5, 2.0) * (1.0 - press)
	if k > 0.28 and k < 0.7:
		var rk := (k - 0.28) / 0.42
		_fx.draw_arc(c, 5.0 + rk * 12.0, 0, TAU, 32, Color(UiKit.AMBER, (1.0 - rk) * 0.8), 2.0, true)
	_finger(c + off, 1.0 - 0.08 * press, 1.0 - leave)


## A fingertip held down while a ring fills, then lets go.
func _draw_hold(c: Vector2) -> void:
	var per := 2.0
	var k := fmod(_time, per) / per
	var fill := clampf((k - 0.12) / 0.55, 0.0, 1.0)
	var lift := smoothstep(0.75, 0.95, k)
	_finger(c + Vector2(14, 18) * lift, 0.84 + 0.16 * lift, 1.0 - lift)
	if fill > 0.0 and k < 0.75:
		_fx.draw_arc(c, 24.0, -PI * 0.5, -PI * 0.5 + TAU * fill, 48, Color(0, 0, 0, 0.45), 6.0, true)
		_fx.draw_arc(c, 24.0, -PI * 0.5, -PI * 0.5 + TAU * fill, 48, UiKit.AMBER, 3.5, true)


## A finger sweeping across the middle of the screen.
func _draw_look() -> void:
	var c := size * Vector2(0.5, 0.56)
	var per := 2.2
	var k := fmod(_time, per) / per
	var s := smoothstep(0.08, 0.78, k)
	var span := 130.0
	var alpha := smoothstep(0.0, 0.08, k) * (1.0 - smoothstep(0.82, 1.0, k))
	for i in 10:
		var tx := lerpf(-span, span, maxf(0.0, s - i * 0.035))
		_fx.draw_circle(c + Vector2(tx, 0), 9.0 - i * 0.6, Color(UiKit.AMBER, 0.14 * alpha * (1.0 - i / 10.0)), true, -1.0, true)
	_finger(c + Vector2(lerpf(-span, span, s), 0), 1.0, alpha)


## With a mouse: a pointer pushed against the right edge, the view sliding.
func _draw_edge_push() -> void:
	var per := 2.2
	var k := fmod(_time, per) / per
	var y := size.y * 0.5
	var x := lerpf(size.x * 0.7, size.x - 6.0, smoothstep(0.0, 0.45, k))
	var alpha := 1.0 - smoothstep(0.85, 1.0, k)
	_cursor(Vector2(x, y), alpha)
	if k > 0.45:
		for i in 3:
			var a := clampf((k - 0.45) * 3.0 - i * 0.3, 0.0, 1.0) * alpha
			var p := Vector2(size.x - 40.0 - i * 22.0, y)
			_fx.draw_colored_polygon(PackedVector2Array([p + Vector2(10, 0), p + Vector2(-4, -11), p + Vector2(-4, 11)]), Color(UiKit.AMBER, 0.75 * a))


## Two fingers spreading apart, then closing (with a mouse: the wheel).
func _draw_pinch() -> void:
	var c := size * Vector2(0.5, 0.56)
	var per := 2.4
	var k := fmod(_time, per) / per
	if mouse:
		_cursor(c, 1.0)
		var wheel := Rect2(c + Vector2(26, -6), Vector2(16, 26))
		_fx.draw_rect(wheel, Color(0.95, 0.95, 0.9, 0.85), false, 2.0)
		_fx.draw_line(wheel.get_center() + Vector2(0, -6 + 12.0 * k), wheel.get_center() + Vector2(0, -2 + 12.0 * k), UiKit.AMBER, 3.0)
		return
	var s := smoothstep(0.1, 0.45, k) * (1.0 - smoothstep(0.58, 0.92, k))
	var d := Vector2(0.72, -0.7).normalized() * lerpf(26.0, 110.0, s)
	_finger(c + d, 1.0, 1.0)
	_finger(c - d, 1.0, 1.0)


## A fingertip dragging a box across the middle of the screen.
func _draw_box_drag() -> void:
	var c := size * Vector2(0.5, 0.55)
	var per := 2.2
	var k := fmod(_time, per) / per
	var s := smoothstep(0.1, 0.7, k)
	var a := c - Vector2(90, 60)
	var b := a + Vector2(180, 120) * s
	var alpha := 1.0 - smoothstep(0.85, 1.0, k)
	_fx.draw_rect(Rect2(a, b - a), Color(0.4, 1.0, 0.55, 0.1 * alpha))
	_fx.draw_rect(Rect2(a, b - a), Color(0.4, 1.0, 0.55, 0.8 * alpha), false, 1.5)
	if mouse:
		_cursor(b, alpha)
	else:
		_finger(b, 1.0, alpha)


## A pointing hand, its fingertip at p (the hand below and to the right).
func _finger(p: Vector2, scale_k: float, alpha: float) -> void:
	if alpha <= 0.01:
		return
	var k := 1.15 * scale_k
	# Too near the bottom of the screen for the hand to hang below: it comes from above.
	var flip := Vector2(1.0, -1.0 if p.y + 46.0 * k > size.y - 4.0 else 1.0)
	var pts := PackedVector2Array()
	for q: Vector2 in [Vector2(0, 0), Vector2(5, -1), Vector2(7, 2), Vector2(7, 13), Vector2(11, 11), Vector2(15, 12), Vector2(16, 15),
			Vector2(20, 14), Vector2(22, 17), Vector2(25, 17), Vector2(27, 20), Vector2(27, 30), Vector2(23, 39), Vector2(10, 39),
			Vector2(3, 29), Vector2(-3, 21), Vector2(-3, 17), Vector2(0, 16), Vector2(2, 18), Vector2(2, 3)]:
		pts.append(p + q * flip * k)
	var shadow := PackedVector2Array()
	for q in pts:
		shadow.append(q + Vector2(2.0, 3.0))
	_fx.draw_colored_polygon(shadow, Color(0, 0, 0, 0.35 * alpha))
	_fx.draw_colored_polygon(pts, Color(0.97, 0.96, 0.92, 0.95 * alpha))
	var edge := pts.duplicate()
	edge.append(pts[0])
	_fx.draw_polyline(edge, Color(0.06, 0.06, 0.06, 0.9 * alpha), 1.5, true)
	# Knuckle lines.
	for kn: Array in [[Vector2(7, 13), Vector2(7, 19)], [Vector2(15, 15), Vector2(15, 20)], [Vector2(22, 17), Vector2(22, 22)]]:
		_fx.draw_line(p + (kn[0] as Vector2) * flip * k, p + (kn[1] as Vector2) * flip * k, Color(0.06, 0.06, 0.06, 0.6 * alpha), 1.2, true)


func _cursor(p: Vector2, alpha: float) -> void:
	if alpha <= 0.01:
		return
	var pts := PackedVector2Array([p, p + Vector2(0, 22), p + Vector2(6, 17), p + Vector2(10, 26), p + Vector2(14, 24), p + Vector2(10, 15), p + Vector2(17, 15)])
	_fx.draw_colored_polygon(pts, Color(0.97, 0.96, 0.92, alpha))
	var outline := pts.duplicate()
	outline.append(p)
	_fx.draw_polyline(outline, Color(0.05, 0.05, 0.05, alpha), 1.5, true)


## A place off screen: an arrow at the screen edge pointing to it.
func _draw_edge_arrow(amber: Color, pulse: float) -> void:
	var p := _edge_point()
	var d := off_dir.normalized() if off_dir.length() > 0.01 else Vector2.UP
	var side := Vector2(-d.y, d.x)
	_fx.draw_circle(p, 28.0, Color(0.03, 0.04, 0.045, 0.85), true, -1.0, true)
	_fx.draw_arc(p, 28.0, 0, TAU, 48, Color(amber, 0.6 + 0.4 * pulse), 2.0, true)
	var tip := p + d * 14.0
	_fx.draw_colored_polygon(PackedVector2Array([tip, tip - d * 20.0 + side * 12.0, tip - d * 13.0, tip - d * 20.0 - side * 12.0]), amber)
