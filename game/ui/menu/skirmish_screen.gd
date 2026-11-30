extends Control
## A single battle against the computer: the battlefield as a large survey
## map with the enemy's positions, and beside it how to win and the key;
## your side, the difficulty with its numbers, and PLAY in the rail on the
## right.

var menu: GameMenu
var arg: String = ""

## Outpost tiers on the map (see MapData.fortress): 1 a defended crossing,
## 2 to 4 a supply base, 5 a hill fort.
const CROSSING := 1
const FORT := 5
const FOE := Color(0.847, 0.475, 0.408)
const CROSS := Color(0.86, 0.85, 0.79)   ## Bridges and fords: ground, not enemy.

static var _map: Dictionary = {}
static var _map_starts: Array[Vector2] = []
static var _map_posts: Array[Vector3] = []   ## x, y, tier (the crossings' garrisons are left out).
static var _map_cross: Array[Vector4] = []   ## A bridge or ford: x, y, the river's way there (x, y).
static var _map_ford: Array[bool] = []       ## ...whether it is a ford.
var _placed: Array[Vector2] = []             ## Where the map's marks stand, as last drawn.


func build() -> void:
	var c := menu.compact()
	var v := menu.frame(self)
	menu.header(v, "Skirmish", "Versus the computer")
	v.add_child(MenuKit.gap(10 if c else 22))
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 36 if c else 56)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(body)

	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 0)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(left)
	var where := UiKit.caption("%s  ·  River province" % GameMenu.MAP_NAME, 20, MenuKit.PICK_ON)
	UiKit.lift(where, 0.4)
	left.add_child(where)
	left.add_child(MenuKit.gap(10 if c else 16))
	# The ground itself, beside what is on it.
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 24 if c else 32)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_child(row)
	# The map as big as the screen allows beside the key and the rail.
	var rail := 430.0 if c else 460.0
	var side := clampf(menu.inner().y - (150.0 if c else 190.0), 280.0, 640.0)
	side = minf(side, menu.inner().x - rail - (36.0 if c else 56.0) - (24.0 if c else 32.0) - (250.0 if c else 226.0))
	row.add_child(_map_view(side))
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 0)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(col)
	col.add_child(MenuKit.section("To win"))
	col.add_child(MenuKit.gap(2))
	col.add_child(MenuKit.bullet("Destroy the enemy HQ", 19))
	col.add_child(MenuKit.bullet("Protect your HQ", 19))
	col.add_child(MenuKit.gap(18 if c else 24))
	col.add_child(MenuKit.section("On the map"))
	col.add_child(MenuKit.gap(4))
	col.add_child(_legend("you", "Your HQ"))
	var n := {"crossing": 0, "ford": 0, "fort": 0, "base": 0}
	for q: Vector3 in _map_posts:
		n[_kind(int(q.z))] += 1
	for f: bool in _map_ford:
		n["ford" if f else "crossing"] += 1
	col.add_child(_legend("hq", "Enemy HQ"))
	col.add_child(_legend("crossing", "Bridges ×%d" % n["crossing"]))
	if n["ford"] > 0:
		col.add_child(_legend("ford", "Fords ×%d" % n["ford"]))
	col.add_child(_legend("fort", "Hill forts ×%d" % n["fort"]))
	col.add_child(_legend("base", "Supply bases ×%d" % n["base"]))

	var panel := MenuKit.glass(22, 18 if c else 22, 22, 20 if c else 22)
	panel.custom_minimum_size.x = 430 if c else 460
	panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	body.add_child(panel)
	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", 0)
	panel.add_child(pv)
	pv.add_child(menu.loadout("skirmish_level", true, false))
	pv.add_child(MenuKit.gap(16 if c else 24))
	var go := MenuKit.ActionButton.new("PLAY", 26, 62 if c else 72)
	go.pressed.connect(menu.start_skirmish)
	pv.add_child(go)


static func _kind(tier: int) -> String:
	return "crossing" if tier == CROSSING else ("fort" if tier == FORT else "base")


## One line of the map's key: its mark, then what it is.
func _legend(kind: String, text: String) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	h.custom_minimum_size.y = 32
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mark := Control.new()
	mark.custom_minimum_size = Vector2(34, 32)
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mark.draw.connect(func() -> void:
		if kind == "you":
			MilSym.unit(mark, Vector2(17, 16), 15.0, false, MilSym.HQ, false, false)
		elif kind == "hq":
			MilSym.unit(mark, Vector2(17, 16), 15.0, true, MilSym.HQ, false, false)
		else:
			_symbol(mark, kind, Vector2(17, 16), CROSS if kind == "crossing" or kind == "ford" else FOE, Vector2.DOWN, 0.86))
	h.add_child(mark)
	var l := UiKit.label(text, 16, Color(0.76, 0.773, 0.745))
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(l)
	return h


## The map's marks, shared with its key.
static func _symbol(ci: CanvasItem, kind: String, q: Vector2, col: Color = FOE, along: Vector2 = Vector2.RIGHT.rotated(PI * 0.5), scale: float = 1.0) -> void:
	# The marks of a military map (APP-6): hostile positions as diamonds,
	# crossings as bridge and ford signs.
	match kind:
		"hq":
			MilSym.unit(ci, q, 18.0 * scale, true, MilSym.HQ)
		"you":
			MilSym.unit(ci, q, 18.0 * scale, false, MilSym.HQ)
		"crossing":
			MilSym.bridge(ci, q, along, 24.0 * scale * scale, col)
		"ford":
			MilSym.ford(ci, q, along, 24.0 * scale * scale, col)
		"fort":
			MilSym.unit(ci, q, 16.0 * scale, true, MilSym.FORT)
		"base":
			MilSym.unit(ci, q, 16.0 * scale, true, MilSym.SUPPLY, true)


## Black Soil from above as a survey map, on a fine grid, with both
## headquarters and every enemy position marked.
func _map_view(side: float) -> Control:
	if _map.is_empty():
		var md := MapData.fortress()
		_map = SurveyMap.rendered("skirmish", md, true, 0.3)
		_map_starts.clear()
		for st in md.starts:
			_map_starts.append(Vector2(st) + Vector2(0.5, 0.5))
		_map_posts.clear()
		for o: Dictionary in md.outposts:
			if int(o.get("tier", 2)) != CROSSING:
				_map_posts.append(Vector3(float(o.get("x", 0)) + 0.5, float(o.get("y", 0)) + 0.5, float(o.get("tier", 2))))
		_find_crossings(md)
	var box := SurveyMap.view(_map, Vector2(side, side), func(over: Control, k: Vector2) -> void:
		for c in _map_cross.size():
			var q := _map_cross[c]
			_symbol(over, "ford" if _map_ford[c] else "crossing", Vector2(q.x, q.y) * k, CROSS, Vector2(q.z, q.w))
		_placed.clear()
		for c in _map_cross.size():
			_placed.append(Vector2(_map_cross[c].x, _map_cross[c].y) * k)
		for p: Vector3 in _map_posts:
			var at := Vector2(p.x, p.y) * k
			for q: Vector2 in _placed:
				if at.distance_to(q) < 26.0:
					at = q + ((at - q).normalized() if at.distance_to(q) > 0.5 else Vector2.UP) * 26.0
			_symbol(over, _kind(int(p.z)), at, FOE)
			_placed.append(at)
		if _map_starts.size() >= 2:
			_hq(over, _map_starts[0] * k, Parties.LIST[menu.party()]["team"], "YOUR HQ", false)
			_hq(over, _map_starts[1] * k, FOE, "ENEMY HQ", true))
	box.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	return box


## Every bridge and ford on the map, where it really is, each turned to the
## river where it crosses: the deck lies along the road over it (or, with no
## road, square to the water round it).
static func _find_crossings(md: MapData) -> void:
	_map_cross.clear()
	_map_ford.clear()
	var seen := PackedByteArray()
	seen.resize(md.w * md.h)
	for start in md.w * md.h:
		var kind := md.terrain[start]
		if seen[start] != 0 or (kind != Tables.T_BRIDGE and kind != Tables.T_FORD):
			continue
		var cells: Array[Vector2i] = []
		var stack: Array[Vector2i] = [Vector2i(start % md.w, start / md.w)]
		seen[start] = 1
		while not stack.is_empty():
			var c: Vector2i = stack.pop_back()
			cells.append(c)
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var nx := c.x + dx
					var ny := c.y + dy
					if nx < 0 or ny < 0 or nx >= md.w or ny >= md.h:
						continue
					var ni := md.idx(nx, ny)
					if seen[ni] == 0 and md.terrain[ni] == kind:
						seen[ni] = 1
						stack.append(Vector2i(nx, ny))
		var mid := Vector2.ZERO
		for c in cells:
			mid += Vector2(c)
		mid /= float(cells.size())
		# The road on to it, a few cells either side.
		var road: Array[Vector2] = []
		var near := {}
		for c in cells:
			for dy in range(-3, 4):
				for dx in range(-3, 4):
					var nx := c.x + dx
					var ny := c.y + dy
					if nx < 0 or ny < 0 or nx >= md.w or ny >= md.h or near.has(Vector2i(nx, ny)):
						continue
					near[Vector2i(nx, ny)] = true
					if md.terrain[md.idx(nx, ny)] == Tables.T_ROAD:
						road.append(Vector2(nx, ny))
		var deck := Vector2.ZERO
		if road.size() >= 2:
			deck = _axis(road)
		else:
			var water: Array[Vector2] = []
			for dy in range(-6, 7):
				for dx in range(-6, 7):
					var nx := int(mid.x) + dx
					var ny := int(mid.y) + dy
					if nx >= 0 and ny >= 0 and nx < md.w and ny < md.h and md.terrain[md.idx(nx, ny)] == Tables.T_WATER:
						water.append(Vector2(nx, ny))
			var flow := _axis(water) if water.size() >= 2 else md.river_dir.normalized()
			deck = Vector2(-flow.y, flow.x)
		_map_cross.append(Vector4(mid.x + 0.5, mid.y + 0.5, deck.y, -deck.x))
		_map_ford.append(kind == Tables.T_FORD)


## The long axis of a scatter of points, as a unit vector.
static func _axis(pts: Array[Vector2]) -> Vector2:
	var m := Vector2.ZERO
	for p in pts:
		m += p
	m /= float(pts.size())
	var sxx := 0.0
	var syy := 0.0
	var sxy := 0.0
	for p in pts:
		var d := p - m
		sxx += d.x * d.x
		syy += d.y * d.y
		sxy += d.x * d.y
	var a := 0.5 * atan2(2.0 * sxy, sxx - syy)
	return Vector2(cos(a), sin(a))


## A headquarters and its name, the name set at the nearer top or bottom
## edge of the map on a leader line, clear of the marks around it.
func _hq(ci: Control, q: Vector2, col: Color, label: String, hostile: bool = true) -> void:
	# The name stands beside its symbol, on the side with the room, and
	# inside the map's frame.
	var f := UiKit.caps()
	var w := f.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	var bw := w + 14.0
	var y := clampf(q.y - 11.0, 10.0, ci.size.y - 32.0)
	# Right of the symbol, or left of it: whichever has no other mark on it.
	var right_box := Rect2(Vector2(q.x + 26.0, y), Vector2(bw, 22))
	var left_box := Rect2(Vector2(q.x - 26.0 - bw, y), Vector2(bw, 22))
	# Inside the frame comes first; then clear of other marks; failing both,
	# under the symbol.
	var right_out := right_box.end.x > ci.size.x - 10.0
	var left_out := left_box.position.x < 10.0
	var right_near := false
	var left_near := false
	for other: Vector2 in _placed:
		if right_box.grow(16.0).has_point(other):
			right_near = true
		if left_box.grow(16.0).has_point(other):
			left_near = true
	var box := right_box
	if right_out or (right_near and not left_out and not left_near):
		box = left_box
	if (box == right_box and right_out) or (box == left_box and left_out):
		box = Rect2(Vector2(clampf(q.x - bw * 0.5, 10.0, ci.size.x - bw - 10.0), clampf(q.y + 26.0, 10.0, ci.size.y - 32.0)), Vector2(bw, 22))
	var x := box.position.x
	ci.draw_style_box(MenuKit.soft(Color(0.02, 0.025, 0.03, 0.88), Color(col.lightened(0.2), 0.8), 3), box)
	ci.draw_string(f, Vector2(x + 7.0, box.get_center().y + 5), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, UiKit.INK)
	_symbol(ci, "hq" if hostile else "you", q, col.lightened(0.1))
