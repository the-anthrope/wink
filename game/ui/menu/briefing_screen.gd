extends Control
## One level's briefing: the title, where and when; under it the ground
## itself from above, your start and the enemy's buildings marked and a
## target on the objective, with the objectives beside it; in the rail on
## the right, the record to beat, your side, the difficulty and START.

var menu: GameMenu
var arg: String = ""   ## The level's id.

static var _levels: Dictionary = {}   ## Level id -> its built battlefield (CampaignMaps.build).


func build() -> void:
	var c := menu.compact()
	var i := maxi(0, Campaign.index_of(arg))
	var info: Dictionary = Campaign.LEVELS[i]
	var id := String(info["id"])
	var training := bool(info["tutorial"])
	var accent := UiKit.STEEL if training else UiKit.AMBER
	var v := menu.frame(self)
	menu.header(v, "", "Campaign  /  Briefing")
	v.add_child(MenuKit.gap(10 if c else 22))
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 36 if c else 56)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(body)

	# The orders, on the left; they scroll if a short screen needs it to.
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	body.add_child(scroll)
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 0)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scroll.add_child(left)
	var chap := HBoxContainer.new()
	chap.add_theme_constant_override("separation", 12)
	chap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_child(chap)
	chap.add_child(UiKit.caption(String(info["chapter"]), 19, UiKit.STEEL.lightened(0.2) if training else MenuKit.PICK_ON))
	if training:
		chap.add_child(_tag("TRAINING", UiKit.STEEL))
	if menu.won(id):
		chap.add_child(_tag("COMPLETED", MenuKit.PICK_ON))
	var title := MenuKit.heading(String(info["title"]), 42 if c else 56)
	UiKit.lift(title, 0.4)
	left.add_child(title)
	var where := UiKit.caption("%s  ·  %s" % [String(info["place"]), String(info["when"])], 16, MenuKit.ROW_SUB)
	left.add_child(where)
	left.add_child(MenuKit.gap(12 if c else 20))
	# The ground, and the objectives beside it.
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 24 if c else 28)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_child(row)
	# The same square viewport for every mission, as big as the screen
	# allows beside the objectives and the rail.
	var obj_w := 250.0 if c else 262.0
	var rail_w := 430.0 if c else 460.0
	var side := minf(menu.inner().x - rail_w - (36.0 if c else 56.0) - obj_w - (24.0 if c else 28.0), menu.inner().y - (215.0 if c else 250.0))
	side = clampf(side, 220.0, 470.0)
	row.add_child(_recon(id, Vector2(side, side), accent))
	var objs := VBoxContainer.new()
	objs.add_theme_constant_override("separation", 0)
	objs.custom_minimum_size.x = obj_w
	objs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	objs.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(objs)
	objs.add_child(MenuKit.section("Objectives"))
	objs.add_child(MenuKit.gap(6))
	for o: String in info["objectives"]:
		if objs.get_child_count() > 2:
			objs.add_child(MenuKit.gap(14))
		var ob := MenuKit.bullet(o, 17 if c else 18, Color(0.933, 0.929, 0.886))
		var ol := ob.get_child(1) as Label
		ol.add_theme_font_override("font", UiKit.semi())
		ol.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ol.add_theme_constant_override("line_spacing", 0)
		ol.custom_minimum_size.x = obj_w - 30.0
		ol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		objs.add_child(ob)
	objs.add_child(MenuKit.gap(18 if c else 26))
	objs.add_child(MenuKit.section("On the map"))
	objs.add_child(MenuKit.gap(4))
	objs.add_child(_key(MilSym.HQ, false, "Your HQ"))
	objs.add_child(_key(MilSym.HQ, true, "Enemy HQ"))
	objs.add_child(_key(MilSym.FORT, true, "Guns and towers"))
	var has := {}
	if _levels.has(id):
		for e: Dictionary in (_levels[id] as Dictionary).get("enemy", []):
			has[int(e["type"])] = true
	if has.has(Tables.B_BARRACKS):
		objs.add_child(_key(MilSym.INF, true, "Barracks"))
	if has.has(Tables.B_WORKS):
		objs.add_child(_key(MilSym.ARMOUR, true, "Armour factory"))

	# The record, the choices and START, on the right.
	var panel := MenuKit.glass(22, 18 if c else 22, 22, 20 if c else 22)
	panel.custom_minimum_size.x = 430 if c else 460
	panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	body.add_child(panel)
	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", 0)
	panel.add_child(pv)
	pv.add_child(_record(info, id))
	pv.add_child(MenuKit.gap(14 if c else 18))
	pv.add_child(MenuKit.rule())
	pv.add_child(MenuKit.gap(14 if c else 18))
	pv.add_child(menu.loadout("campaign_level", false, true))
	pv.add_child(MenuKit.gap(16 if c else 24))
	var cap := "START TRAINING" if training else "START MISSION"
	if menu.won(id):
		cap = "REPLAY"
	if menu.saved_here(id):
		cap = "RESTART MISSION"
	var go := MenuKit.ActionButton.new(cap, 24, 62 if c else 72)
	go.pressed.connect(func() -> void: menu.start_campaign(id))
	pv.add_child(go)


## The level's ground from above, as big as `room` allows: your start in
## your side's colour, the enemy's buildings, and a target on the objective.
func _recon(id: String, room: Vector2, accent: Color) -> Control:
	if not _levels.has(id):
		_levels[id] = CampaignMaps.build(id)
	var data: Dictionary = _levels[id]
	if data.is_empty():
		return Control.new()
	var md: MapData = data["map"]
	var m := SurveyMap.rendered(String(Campaign.level(id).get("map", id)), md, false, 0.95)
	var obj_name := String(Campaign.level(id).get("obj", "OBJ"))
	var view := SurveyMap.view(m, SurveyMap.shape(md, room.x), func(over: Control, k: Vector2) -> void:
		# The enemy's works in APP-6: its headquarters, its defences and what
		# it trains in; the rest show in the picture itself. The most telling
		# first, each later one set clear of those before it on a short leader.
		var marks: Array = []
		for e: Dictionary in data["enemy"]:
			var t := int(e["type"])
			var kind := -1
			match t:
				Tables.B_HQ, Tables.B_POST:
					kind = MilSym.HQ
				Tables.B_BUNKER, Tables.B_TURRET, Tables.B_TOWER:
					kind = MilSym.FORT
				Tables.B_BARRACKS:
					kind = MilSym.INF
				Tables.B_WORKS:
					kind = MilSym.ARMOUR
			if kind < 0:
				continue
			var bs := float(Tables.BUILDINGS[t]["size"])
			var c := (Vector2(float(e["x"]), float(e["y"])) + Vector2(bs, bs) * 0.5) * k
			var rank := 0 if kind == MilSym.HQ else (2 if kind == MilSym.FORT else 1)
			marks.append([rank, marks.size(), c, kind, t != Tables.B_BUNKER and t != Tables.B_TURRET and t != Tables.B_TOWER])
		marks.sort_custom(func(p: Array, q: Array) -> bool:
			return int(p[0]) < int(q[0]) or (int(p[0]) == int(q[0]) and int(p[1]) < int(q[1])))
		# The objective first: its outline and its name plate are ground the
		# other marks keep off.
		var has_goal := md.starts.size() >= 2
		var you := Vector2.ZERO
		var goal := Vector2.ZERO
		var r0 := 24.0
		var plate := Rect2()
		var frame := Rect2(Vector2.ZERO, over.size)
		if has_goal:
			you = (Vector2(md.starts[0]) + Vector2(0.5, 0.5)) * k
			goal = (Vector2(md.starts[1]) + Vector2(0.5, 0.5)) * k
			r0 = clampf(minf(minf(goal.x, over.size.x - goal.x), minf(goal.y, over.size.y - goal.y)) - 5.0, 14.0, 26.0)
			plate = MilSym.objective_plate(goal, Vector2(r0, r0 * 0.8), obj_name, frame)
		var keep_off := plate.grow(22.0)
		var gap := 27.0
		# The outline is the target's alone: every other mark stands outside
		# it. Each mark goes where it really is if that place is free, or
		# else to the nearest free place round it, on a fine leader.
		var ring := r0 + 21.0
		var inside := Rect2(Vector2(18, 18), over.size - Vector2(36, 36))
		var set_down: Array[Vector2] = []
		var free := func(at: Vector2) -> bool:
			if not inside.has_point(at):
				return false
			if has_goal and (at.distance_to(goal) < ring or keep_off.has_point(at) or at.distance_to(you) < 26.0):
				return false
			for q: Vector2 in set_down:
				if at.distance_to(q) < gap:
					return false
			return true
		for mk: Array in marks:
			var true_at: Vector2 = mk[2]
			var at := true_at
			var is_target := has_goal and int(mk[3]) == MilSym.HQ and true_at.distance_to(goal) < r0
			if is_target:
				at = goal
			elif not free.call(true_at):
				var found := false
				for step in range(1, 12):
					var rr := float(step) * 9.0
					var best := Vector2.ZERO
					var best_d := 1e9
					for a in 20:
						var cand := true_at + Vector2.from_angle(TAU * float(a) / 20.0) * rr
						if free.call(cand):
							# Of equals, the one farther from the objective: away from the knot.
							var score := -cand.distance_to(goal) if has_goal else 0.0
							if score < best_d:
								best_d = score
								best = cand
								found = true
					if found:
						at = best
						break
				if not found:
					continue
			if at.distance_to(true_at) > 4.0:
				over.draw_line(true_at, at, Color(0.02, 0.028, 0.032, 0.35), 2.2, true)
				over.draw_line(true_at, at, Color(0.95, 0.62, 0.57, 0.6), 1.0, true)
				over.draw_circle(true_at, 1.6, Color(0.95, 0.62, 0.57, 0.9), true, -1.0, true)
			MilSym.unit(over, at, 15.0, true, int(mk[3]), bool(mk[4]))
			set_down.append(at)
		if has_goal:
			# The way in: a fine line from the start that stops short of the
			# objective's outline and its name.
			var side_n := Vector2(-(goal - you).y, (goal - you).x).normalized()
			var best_way := PackedVector2Array()
			var best_hits := 1 << 20
			for bow: float in [0.12, -0.12, 0.26, -0.26, 0.0, 0.4, -0.4]:
				var mid := (you + goal) * 0.5 + side_n * (you.distance_to(goal) * bow)
				var way := PackedVector2Array()
				var hits := 0
				for q in 25:
					var t2 := float(q) / 24.0
					var pt := you.lerp(mid, t2).lerp(mid.lerp(goal, t2), t2)
					if not inside.grow(8.0).has_point(pt):
						hits += 4
					if pt.distance_to(you) > 20.0 and pt.distance_to(goal) > r0 + 12.0 and not plate.grow(10.0).has_point(pt):
						way.append(pt)
						for q2: Vector2 in set_down:
							if q2 != goal and pt.distance_to(q2) < 19.0:
								hits += 1
				if hits < best_hits:
					best_hits = hits
					best_way = way
			# Its head stops short of any mark that still stands at its end.
			while best_way.size() > 3:
				var tip := best_way[best_way.size() - 1]
				var blocked := false
				for q2: Vector2 in set_down:
					if q2 != goal and tip.distance_to(q2) < 22.0:
						blocked = true
				if not blocked:
					break
				best_way.remove_at(best_way.size() - 1)
			MilSym.route(over, best_way, Color(0.62, 0.8, 0.94), 2.0)
			MilSym.objective(over, goal, Vector2(r0, r0 * 0.8), obj_name, MenuKit.PICK_ON, float(id.hash() % 7), false, frame)
			MilSym.unit(over, you, 15.0, false, MilSym.HQ))
	view.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	return view


## Par time, best time and best score in a row, the stars under them.
func _record(info: Dictionary, id: String) -> Control:
	var b := menu.best(id)
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var won := not b.is_empty()
	var cells := [["Par time", Campaign.clock(int(info["par"])), UiKit.INK],
		["Best time", Campaign.clock(int(b["time"])) if won else "—", UiKit.INK if won else UiKit.MUTED],
		["Best score", UiKit.money(int(b["score"])) if won else "—", UiKit.INK if won else UiKit.MUTED]]
	for k in cells.size():
		if k > 0:
			var d := ColorRect.new()
			d.color = Color(1, 1, 1, 0.1)
			d.custom_minimum_size = Vector2(1, 44)
			d.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			d.mouse_filter = Control.MOUSE_FILTER_IGNORE
			box.add_child(d)
			box.add_child(MenuKit.gap(0, 16))
		var f := MenuKit.figure(String(cells[k][0]), String(cells[k][1]), cells[k][2], 30)
		f.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.add_child(f)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(box)
	v.add_child(MenuKit.gap(18))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.custom_minimum_size.y = 24
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(row)
	row.custom_minimum_size.y = 46
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 4)
	lv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	lv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(lv)
	lv.add_child(UiKit.caption("3 stars  ·  under %s" % Campaign.clock(int(info["par"])), 14, MenuKit.ROW_SUB))
	lv.add_child(UiKit.caption(("Best run  ·  %s" % String(Tables.AI_LEVELS[clampi(int(b.get("difficulty", 1)), 0, 2)]["name"])) if won else "Best run  ·  —", 13, UiKit.DIM if won else UiKit.MUTED))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(sp)
	var st := Control.new()
	st.custom_minimum_size = Vector2(100, 28)
	st.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	st.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var n := int(b.get("stars", 0))
	st.draw.connect(func() -> void: MenuKit.stars(st, Vector2(st.size.x, 14), n, 10.0))
	row.add_child(st)
	return v


## One line of the map's key: the symbol, then what it stands for.
func _key(kind: int, hostile: bool, text: String) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	h.custom_minimum_size.y = 30
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mark := Control.new()
	mark.custom_minimum_size = Vector2(34, 30)
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mark.draw.connect(func() -> void: MilSym.unit(mark, Vector2(17, 15), 15.0, hostile, kind, hostile and kind != MilSym.FORT and kind != MilSym.HQ, false))
	h.add_child(mark)
	var l := UiKit.label(text, 16, Color(0.76, 0.773, 0.745))
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(l)
	return h


func _tag(text: String, col: Color) -> Control:
	var t := Control.new()
	var w := UiKit.caps().get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 16.0
	t.custom_minimum_size = Vector2(w, 22)
	t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	t.draw.connect(func() -> void: MenuKit.chip(t, text, Vector2.ZERO, col, false))
	return t
