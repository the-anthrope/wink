extends Control
## The campaign as an operational map of the Black Soil: every level a place
## on the province, joined in play order by a route that climbs from the
## training grounds at the bottom to the Keep at the top (the map rule: you
## start low and push up). Won places are solid, the next one is ringed in
## its colour, locked ones are hollow with a lock. Tapping a place selects
## it; the dossier on the right shows its record and opens its briefing.
## Left and right (or A and D) step along the route, Enter opens.

var menu: GameMenu
var arg: String = ""   ## A level id to select, or "" for the next level.

## Labels go above an objective, or below or beside it where neighbours
## or the map's edge crowd it.
const BELOW := ["m5"]
const RIGHT := ["t1", "m1"]

var _map: OpMap
var _dossier: VBoxContainer
var _sel: int = 0
var _rail: Control
var _rail_h: float = 0.0


func build() -> void:
	var c := menu.compact()
	var v := menu.frame(self)
	var h := menu.header(v, "Campaign", "Operation Black Soil")
	# The record so far, at the right end of the header.
	var figs := HBoxContainer.new()
	figs.add_theme_constant_override("separation", 28)
	figs.size_flags_vertical = Control.SIZE_SHRINK_END
	figs.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(figs)
	figs.add_child(MenuKit.figure("Won", "%d / %d" % [menu.won_count(), Campaign.LEVELS.size()], UiKit.INK, 24))
	figs.add_child(MenuKit.figure("Stars", "%d / %d" % [menu.star_count(), Campaign.LEVELS.size() * 3], UiKit.INK, 24))
	v.add_child(MenuKit.gap(10 if c else 18))

	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 24 if c else 32)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(body)
	# The map keeps the province's shape, as wide as the height there is
	# allows; the dossier beside it takes the rest and stands as tall.
	var keys := not MenuKit.touch_ui(menu)
	var body_h := menu.inner().y - 60.0 - (10.0 if c else 18.0) - (40.0 if keys else 0.0)
	var gutter := 24.0 if c else 32.0
	var map_w := minf(body_h * 112.0 / 84.0, menu.inner().x - (400.0 if c else 430.0) - gutter)
	var fit := AspectRatioContainer.new()
	fit.ratio = 112.0 / 84.0
	fit.stretch_mode = AspectRatioContainer.STRETCH_FIT
	fit.alignment_horizontal = AspectRatioContainer.ALIGNMENT_BEGIN
	fit.alignment_vertical = AspectRatioContainer.ALIGNMENT_BEGIN
	fit.custom_minimum_size = Vector2(map_w, map_w * 84.0 / 112.0)
	fit.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	fit.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var settle := func() -> void:
		var room := body.size
		if room.y < 50.0:
			return
		var mw := floorf(minf(room.y * 112.0 / 84.0, room.x - (400.0 if c else 430.0) - gutter))
		if absf(mw - fit.custom_minimum_size.x) > 1.0 or absf(_rail_h - mw * 84.0 / 112.0) > 1.0:
			_rail_h = floorf(mw * 84.0 / 112.0)
			fit.custom_minimum_size = Vector2(mw, _rail_h)
			if _rail != null:
				_rail.custom_minimum_size.y = _rail_h
	body.resized.connect(settle)
	fit.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(fit)
	_map = OpMap.new()
	_map.chosen.connect(_select)
	_map.opened.connect(_open)
	fit.add_child(_map)
	var top := menu.unlocked_index()
	for i in Campaign.LEVELS.size():
		var id := String(Campaign.LEVELS[i]["id"])
		var st := 2 if menu.won(id) else (1 if i <= top else 0)
		_map.states.append(st)
		_map.stars.append(int(menu.best(id).get("stars", 0)) if st == 2 else 0)
	_map.next = menu.next_level()

	var rail := MenuKit.glass(24, 20 if c else 24, 24, 20 if c else 24)
	var rsb: StyleBoxFlat = rail.get_theme_stylebox("panel").duplicate()
	rsb.border_color = Color(1, 1, 1, 0.16)
	rsb.border_width_top = 1
	rsb.border_width_left = 1
	rail.add_theme_stylebox_override("panel", rsb)
	rail.custom_minimum_size.x = 400 if c else 430
	rail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rail_h = floorf(map_w * 84.0 / 112.0)
	rail.custom_minimum_size.y = _rail_h
	rail.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	body.add_child(rail)
	_rail = rail
	_dossier = VBoxContainer.new()
	_dossier.add_theme_constant_override("separation", 0)
	_dossier.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rail.add_child(_dossier)

	var want := Campaign.index_of(arg) if arg != "" else _map.next
	_select(want if want >= 0 else Campaign.LEVELS.size() - 1, false)


## Selects level i on the map and fills the dossier with it.
func _select(i: int, sound: bool = true) -> void:
	_sel = clampi(i, 0, Campaign.LEVELS.size() - 1)
	if sound:
		menu.click()
	_map.selected = _sel
	_map.queue_redraw()
	for ch in _dossier.get_children():
		_dossier.remove_child(ch)
		ch.queue_free()
	var c := menu.compact()
	var info: Dictionary = Campaign.LEVELS[_sel]
	var id := String(info["id"])
	var st: int = _map.states[_sel]
	var training := bool(info["tutorial"])
	var accent := UiKit.STEEL if training else UiKit.AMBER
	var chap := HBoxContainer.new()
	chap.add_theme_constant_override("separation", 10)
	chap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dossier.add_child(chap)
	chap.add_child(UiKit.caption(String(info["chapter"]), 16, accent if st > 0 else MenuKit.LOCK_TEXT))
	if st == 2:
		chap.add_child(_tag("COMPLETED", MenuKit.PICK_ON))
	elif _sel == _map.next:
		# What to do next is always amber, training or not.
		chap.add_child(_tag("NEXT", UiKit.AMBER))
	var title := MenuKit.heading(String(info["title"]), 28 if c else 31, UiKit.INK if st > 0 else MenuKit.LOCK_TITLE)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.custom_minimum_size.x = 330
	_dossier.add_child(title)
	var where := UiKit.caption("%s  ·  %s" % [String(info["place"]), String(info["when"])], 14, MenuKit.ROW_SUB)
	where.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	where.custom_minimum_size.x = 330
	_dossier.add_child(where)
	_dossier.add_child(MenuKit.gap(14 if c else 18))
	# The level's sketch: the same survey drawing as its briefing's art.
	# The level's own ground from above, cropped to the dossier's frame;
	# greyed while locked.
	var pic_path := "res://assets/maps/%s.jpg" % String(info.get("map", id))
	var art := Control.new()
	art.custom_minimum_size = Vector2(0, 96 if c else 150)
	art.size_flags_vertical = Control.SIZE_EXPAND_FILL
	art.clip_contents = true
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if ResourceLoader.exists(pic_path):
		var tr := TextureRect.new()
		tr.texture = load(pic_path)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tr.modulate = Color(0.9, 0.92, 0.92) if st > 0 else Color(0.45, 0.47, 0.48)
		art.add_child(tr)
		var edge := Control.new()
		edge.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		edge.draw.connect(func() -> void: edge.draw_rect(Rect2(Vector2.ZERO, edge.size), Color(1, 1, 1, 0.14), false, 1.0))
		art.add_child(edge)
	else:
		art.draw.connect(func() -> void:
			var r := Rect2(Vector2.ZERO, art.size)
			art.draw_style_box(MenuKit.soft(Color(0.141, 0.169, 0.161, 0.92), Color(1, 1, 1, 0.08), 2), r)
			MenuKit.topo(art, r.grow(-2.0), _sel + 1, Color(0.62, 0.72, 0.78, 0.09))
			var acc := Color(MenuKit.LOCK_TEXT, 0.65) if st == 0 else accent
			MenuKit.motif(art, id, r.grow(-8.0), Color(0.78, 0.84, 0.86, 0.75), acc, Color(0.85, 0.47, 0.41, 0.5 if st == 0 else 0.95)))
	_dossier.add_child(art)
	_dossier.add_child(MenuKit.gap(16 if c else 20))
	# The record on ruled lines, the same four figures whether or not the
	# level has been won: best time, score, stars, par.
	var b := menu.best(id)
	var won := st == 2
	_dossier.add_child(MenuKit.rule())
	_dossier.add_child(MenuKit.gap(8))
	var rec := GridContainer.new()
	rec.columns = 2
	rec.add_theme_constant_override("h_separation", 22)
	rec.add_theme_constant_override("v_separation", 6)
	rec.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dossier.add_child(rec)
	var fs := 24
	var quiet := Color(0.6, 0.63, 0.65)
	var cells: Array[Control] = [
		MenuKit.figure("Best time", Campaign.clock(int(b.get("time", 0))) if won else "–:––", UiKit.INK if won else quiet, fs),
		MenuKit.figure("Score", UiKit.money(int(b.get("score", 0))) if won else "– –", UiKit.INK if won else quiet, fs)]
	var stars_cell := VBoxContainer.new()
	stars_cell.add_theme_constant_override("separation", 3)
	stars_cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stars_cell.add_child(UiKit.caption("Stars", 14, UiKit.DIM))
	var stars := Control.new()
	stars.custom_minimum_size = Vector2(72, 26)
	stars.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var n := int(b.get("stars", 0)) if won else 0
	stars.draw.connect(func() -> void: MenuKit.stars(stars, Vector2(68, 13), n, 9.0))
	stars_cell.add_child(stars)
	cells.append(stars_cell)
	cells.append(MenuKit.figure("Par", Campaign.clock(int(info["par"])), Color(UiKit.INK, 0.85), fs))
	for cell in cells:
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rec.add_child(cell)
	_dossier.add_child(MenuKit.gap(8))
	_dossier.add_child(MenuKit.rule())
	_dossier.add_child(MenuKit.gap(14 if c else 20))
	if st == 0:
		var note := "Win %s first" % String(Campaign.LEVELS[_sel - 1]["chapter"]) if _sel > 0 else ""
		if _sel == Campaign.first_mission() and menu.can_skip_training():
			note = "Finish or skip training"
		var lock := HBoxContainer.new()
		lock.add_theme_constant_override("separation", 10)
		lock.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var ic := Control.new()
		ic.custom_minimum_size = Vector2(20, 28)
		ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ic.draw.connect(func() -> void: UiKit.draw_icon(ic, "lock", Vector2(10, 14), 18.0, MenuKit.LOCK_NOTE))
		lock.add_child(ic)
		lock.add_child(UiKit.label(note, 17, MenuKit.LOCK_NOTE))
		_dossier.add_child(lock)
	else:
		var cap := "OPEN BRIEFING"
		var go := MenuKit.ActionButton.new(cap, 22, 60 if c else 64)
		go.pressed.connect(_open.bind(_sel))
		_dossier.add_child(go)
	if menu.can_skip_training():
		# A quiet way past the training: words, not a second button.
		var skip := MenuKit.TextAction.new("SKIP TRAINING", 0)
		skip.small = true
		skip.col = UiKit.STEEL.lightened(0.2)
		skip.pressed.connect(func() -> void:
			menu.pick()
			menu.skip_training()
			menu.refresh())
		_dossier.add_child(skip)


func _open(i: int) -> void:
	if _map.states[i] == 0:
		if menu.sfx != null:
			menu.sfx.play("error")
		return
	menu.open(["briefing", String(Campaign.LEVELS[i]["id"])])


func _tag(text: String, col: Color) -> Control:
	var t := Control.new()
	var w := UiKit.caps().get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 16.0
	t.custom_minimum_size = Vector2(w, 22)
	t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	t.draw.connect(func() -> void: MenuKit.chip(t, text, Vector2.ZERO, col, false))
	return t


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not is_visible_in_tree() or menu.top_name() != "campaign":
		return
	var k := event as InputEventKey
	if not k.pressed:
		return
	match k.keycode:
		KEY_LEFT, KEY_A, KEY_DOWN, KEY_S:
			_select(_sel - 1)
			get_viewport().set_input_as_handled()
		KEY_RIGHT, KEY_D, KEY_UP, KEY_W:
			_select(_sel + 1)
			get_viewport().set_input_as_handled()
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			if not k.echo:
				get_viewport().set_input_as_handled()
				_open(_sel)


## The province as the game draws it, seen from above (assets/maps/
## province.jpg, rendered by tools/map_render.gd), with the operation drawn
## over it in NATO style: the main axis of advance from the firebase to the
## Keep, phase lines at the Askel and the Tarn, and every level an objective
## outline with its name and number, joined in play order.
class OpMap:
	extends Control
	signal chosen(i: int)
	signal opened(i: int)
	var states: Array[int] = []   ## Per level: 0 locked, 1 open, 2 won.
	var stars: Array[int] = []
	var next: int = -1
	var selected: int = 0
	var _t: float = 0.0
	var _down_at := Vector2.ZERO
	var _press := -1
	var _pic: Texture2D
	var _labels: Array[Rect2] = []

	const CELLS := Vector2(112, 84)
	const OFF_WHITE := Color(0.9, 0.9, 0.86)
	const LOCKED := Color(0.63, 0.655, 0.647)
	const AXIS := Color(0.86, 0.84, 0.77, 0.2)

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		clip_contents = true
		if ResourceLoader.exists("res://assets/maps/province.jpg"):
			_pic = load("res://assets/maps/province.jpg")

	func _process(dt: float) -> void:
		_t += dt
		queue_redraw()

	## Where the province picture sits: as large as fits, centred.
	func _frame() -> Rect2:
		var sc := minf(size.x / CELLS.x, size.y / CELLS.y)
		var sz := CELLS * sc
		return Rect2((size - sz) * 0.5, sz)

	## A province cell in the control.
	func cell(c: Vector2) -> Vector2:
		var f := _frame()
		return f.position + (c + Vector2(0.5, 0.5)) / CELLS * f.size

	func spot(i: int) -> Vector2:
		return cell(Vector2(CampaignMaps.PROVINCE_SPOTS.get(String(Campaign.LEVELS[i]["id"]), Vector2i(56, 42))))

	func _rad() -> float:
		return clampf(_frame().size.x * 0.034, 20.0, 27.0)

	func _hit(p: Vector2) -> int:
		for i in Campaign.LEVELS.size():
			if spot(i).distance_to(p) <= maxf(_rad() + 10.0, 30.0) or (i < _labels.size() and _labels[i].grow(6.0).has_point(p)):
				return i
		return -1

	func _gui_input(event: InputEvent) -> void:
		var down := false
		var up := false
		var at_p := Vector2.ZERO
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			at_p = event.position
			down = event.pressed
			up = not event.pressed
		elif event is InputEventScreenTouch:
			at_p = event.position
			down = event.pressed
			up = not event.pressed
		if down:
			_down_at = at_p
			_press = _hit(at_p)
			return
		if not up:
			return
		var was := _press
		_press = -1
		if at_p.distance_to(_down_at) > 24.0:
			return
		var best := _hit(at_p)
		if best < 0 or best != was:
			return
		accept_event()
		if best == selected and states[best] > 0:
			opened.emit(best)
		else:
			chosen.emit(best)

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		draw_rect(r, Color(0.07, 0.085, 0.09, 0.9))
		var f := _frame()
		if _pic != null:
			draw_texture_rect(_pic, f, false, Color(0.84, 0.87, 0.86))
		# A fine grid over the ground, as on a printed map.
		for g in range(1, 8):
			var t := float(g) / 8.0
			draw_line(Vector2(f.position.x + f.size.x * t, f.position.y), Vector2(f.position.x + f.size.x * t, f.end.y), Color(1, 1, 1, 0.05), 1.0)
			draw_line(Vector2(f.position.x, f.position.y + f.size.y * t), Vector2(f.end.x, f.position.y + f.size.y * t), Color(1, 1, 1, 0.05), 1.0)
		draw_rect(f, Color(1, 1, 1, 0.16), false, 1.0)
		var n := Campaign.LEVELS.size()
		if states.size() < n:
			return
		# Phase lines where the operation crosses the Askel and meets the Tarn.
		_phase(cell(Vector2(1, 64)), cell(Vector2(110, 60)), "ASKEL")
		_phase(cell(Vector2(1, 28)), cell(Vector2(110, 26)), "TARN")
		# The main effort, firebase to Keep.
		var axis_pts := PackedVector2Array()
		for c: Vector2 in [Vector2(16, 60), Vector2(24, 50), Vector2(31, 40), Vector2(36, 30), Vector2(41, 20), Vector2(50, 9)]:
			axis_pts.append(cell(c))
		# Quiet, under the way and the marks: it is the plan, not the next step.
		var axis_line := _smooth(axis_pts)
		draw_polyline(axis_line, AXIS, 6.0, true)
		var tip := axis_line[axis_line.size() - 1]
		var along := (tip - axis_line[axis_line.size() - 3]).normalized()
		var across := Vector2(-along.y, along.x)
		draw_colored_polygon(PackedVector2Array([tip - along * 4.0 + across * 13.0, tip + along * 18.0, tip - along * 4.0 - across * 13.0]), AXIS)
		# The way in play order: walked off-white, the next leg amber, the rest steel.
		var rad := _rad()
		for i in range(1, n):
			var a := spot(i - 1)
			var b := spot(i)
			var d := (b - a).normalized()
			a += d * (rad + 12.0)
			b -= d * (rad + 12.0)
			if states[i] == 2:
				draw_line(a, b, Color(OFF_WHITE, 0.85), 2.5, true)
			elif states[i] == 1:
				draw_line(a, b, _accent(i), 3.0, true)
			else:
				MenuKit.dashed(self, a, b, Color(LOCKED, 0.7), 2.0, 7.0)
		_labels.clear()
		for i in n:
			_labels.append(_objective(i))

	## Amber is the next thing to do, training or not; other training is steel.
	func _accent(i: int) -> Color:
		if i == next:
			return UiKit.AMBER
		return UiKit.STEEL if bool(Campaign.LEVELS[i]["tutorial"]) else UiKit.AMBER

	## One level as an objective: its outline in its state's colour, its
	## number inside, its name over (or under) it; SECURED once won.
	func _objective(i: int) -> Rect2:
		var p := spot(i)
		var st := states[i]
		var info: Dictionary = Campaign.LEVELS[i]
		var id := String(info["id"])
		var col := OFF_WHITE if st == 2 else (_accent(i) if st == 1 else LOCKED)
		var rad := _rad()
		var pulse := 0.0
		if i == next:
			pulse = 0.5 + 0.5 * sin(_t * 3.0)
			draw_arc(p, rad * (1.3 + 0.1 * pulse), 0.0, TAU, 40, Color(col, 0.45 + 0.35 * (1.0 - pulse)), 2.0, true)
		if i == _press:
			draw_circle(p, rad + 8.0, Color(1, 1, 1, 0.1))
		var pts := PackedVector2Array()
		for k in 33:
			var an := TAU * float(k) / 32.0
			var wob := 1.0 + 0.08 * sin(an * 3.0 + i) + 0.05 * sin(an * 5.0 + i * 1.7)
			pts.append(p + Vector2(cos(an), sin(an) * 0.82) * rad * wob)
		draw_colored_polygon(pts, Color(0.03, 0.04, 0.045, 0.55) if st != 2 else Color(OFF_WHITE, 0.18))
		if st == 0:
			for k in 32:
				if k % 2 == 0:
					draw_line(pts[k], pts[k + 1], Color(col, 0.9), 2.0, true)
		else:
			draw_polyline(pts, Color(0, 0, 0, 0.5), 4.0, true)
			draw_polyline(pts, col, 2.2, true)
		# The number: T1, T2 for training; 1-7 for missions.
		var code := String(info["chapter"]).replace("Training ", "T").replace("Mission ", "")
		var nf := UiKit.num()
		var fs := int(rad * 0.9)
		var cw := nf.get_string_size(code, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string(nf, p + Vector2(-cw * 0.5, fs * 0.36), code, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col if st > 0 else Color(LOCKED, 0.9))
		# The objective's name on a small plate inside the map's frame; NEXT
		# under it for the one to play. Stars, once won, sit under the mark.
		var name := String(info.get("obj", "OBJ"))
		var lf := UiKit.caps()
		var ls := 14
		var lw := lf.get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, ls).x
		var below := BELOW.has(id)
		var right := RIGHT.has(id)
		var star_h := 22.0 if st == 2 else 0.0
		var tag := "NEXT" if i == next else ""
		var bh := ls + 8.0 + ((ls + 1.0) if tag != "" else 0.0)
		var clear := rad * 1.3 + 8.0 if (i == next or i == selected) else rad * 0.82 + 10.0
		var box := Rect2(Vector2(p.x - lw * 0.5 - 6.0, p.y - clear - bh), Vector2(lw + 12.0, bh))
		if below:
			box.position.y = p.y + maxf(clear, rad * 0.82 + 10.0 + star_h)
		if right:
			box.position = Vector2(p.x + rad + 12.0, p.y - bh * 0.5)
		var fr := _frame().grow(-6.0)
		box.position.x = clampf(box.position.x, fr.position.x, fr.end.x - box.size.x)
		box.position.y = clampf(box.position.y, fr.position.y, fr.end.y - box.size.y)
		var plate_a := 0.86 if i == selected else (0.72 if st > 0 else 0.48)
		var plate_edge := Color(col, 0.6) if i == selected else (Color(1, 1, 1, 0.16) if st > 0 else Color(0, 0, 0, 0))
		draw_style_box(MenuKit.soft(Color(0.03, 0.04, 0.045, plate_a), plate_edge, 2), box)
		var ty := box.position.y + ls + 2.0
		draw_string(lf, Vector2(box.position.x + 6.0, ty), name, HORIZONTAL_ALIGNMENT_LEFT, -1, ls, Color.WHITE if i == selected else (Color(OFF_WHITE, 0.9) if st > 0 else LOCKED))
		if tag != "":
			var tw := lf.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
			draw_string(lf, Vector2(box.position.x + (box.size.x - tw) * 0.5, ty + ls + 1.0), tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, UiKit.AMBER)
		if st == 2:
			# On a small dark pill, so they read over road and grass alike.
			var sy := p.y + rad * 0.82 + 14.0
			draw_style_box(MenuKit.soft(Color(0.03, 0.04, 0.045, 0.78), Color(0, 0, 0, 0), 3, 0), Rect2(Vector2(p.x - 30.0, sy - 9.0), Vector2(60.0, 18.0)))
			for k in 3:
				MenuKit.star(self, Vector2(p.x - 18.0 + 18.0 * k, sy), 6.5, OFF_WHITE if k < stars[i] else Color(0.55, 0.6, 0.63), k < stars[i])
		if i == selected and i != next:
			draw_arc(p, rad * 1.3, 0.0, TAU, 40, Color(1, 1, 1, 0.85), 1.6, true)
		return box

	## A phase line that breaks round the objectives and their name plates
	## (as last drawn), its name at each end.
	func _phase(a: Vector2, b: Vector2, name: String) -> void:
		var col := Color(0.8, 0.85, 0.88)
		var d := b - a
		var steps := int(d.length() / 8.0)
		var rad := _rad()
		for k in steps:
			if k % 2 == 1:
				continue
			var q0 := a + d * (float(k) / float(steps))
			var q1 := a + d * (float(k + 1) / float(steps))
			var mid := (q0 + q1) * 0.5
			var hidden := false
			for i in Campaign.LEVELS.size():
				if spot(i).distance_to(mid) < rad + 14.0 or (i < _labels.size() and _labels[i].grow(7.0).has_point(mid)):
					hidden = true
					break
			if not hidden:
				draw_line(q0, q1, Color(col, 0.8), 1.6, true)
		MilSym.phase_line(self, a, b, name, col, false)

	## A polyline through the points with its corners rounded.
	static func _smooth(p: PackedVector2Array) -> PackedVector2Array:
		var out := PackedVector2Array()
		for i in p.size() - 1:
			var a := p[maxi(i - 1, 0)]
			var b := p[i]
			var c := p[i + 1]
			var d := p[mini(i + 2, p.size() - 1)]
			for k in 6:
				var t := float(k) / 6.0
				out.append(0.5 * (2.0 * b + (c - a) * t + (2.0 * a - 5.0 * b + 4.0 * c - d) * t * t + (3.0 * b - a - 3.0 * c + d) * t * t * t))
		out.append(p[p.size() - 1])
		return out
