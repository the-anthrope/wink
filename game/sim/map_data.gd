class_name MapData
extends RefCounted
## A battlefield: terrain type and height level per cell, plus start cells.
## Built by code from a seed, mirrored through the centre so both ends are
## equal. Integer maths only, so every device builds the same map.

var name: String = ""
var w: int = 0
var h: int = 0
var terrain: PackedByteArray = []
var height: PackedByteArray = []
var starts: Array[Vector2i] = []
var outposts: Array[Dictionary] = []  ## Forward posts for the defender: x, y, tier.
var river_dir: Vector2 = Vector2(0.7071, -0.7071)  ## Which way the river runs, for the water's current.
var seed_value: int = 0

var _rng: int = 1


func idx(x: int, y: int) -> int:
	return y * w + x


func inside(x: int, y: int) -> bool:
	return x >= 0 and y >= 0 and x < w and y < h


func _rand(n: int) -> int:
	_rng = (_rng * 1103515245 + 12345) & 0x7fffffff
	return (_rng >> 8) % n


func _set_sym(x: int, y: int, t: int) -> void:
	if not inside(x, y):
		return
	terrain[idx(x, y)] = t
	terrain[idx(w - 1 - x, h - 1 - y)] = t


func _set_h_sym(x: int, y: int, v: int) -> void:
	if not inside(x, y):
		return
	height[idx(x, y)] = v
	height[idx(w - 1 - x, h - 1 - y)] = v


func _blob(cx: int, cy: int, r: int, t: int, only_on: int = -1) -> void:
	for y in range(cy - r - 1, cy + r + 2):
		for x in range(cx - r - 1, cx + r + 2):
			if not inside(x, y):
				continue
			var dx := x - cx
			var dy := y - cy
			var d := dx * dx + dy * dy
			if d <= r * r + _rand(r + 2) - 1:
				if only_on == -1 or terrain[idx(x, y)] == only_on:
					_set_sym(x, y, t)


func _hill(cx: int, cy: int, r: int) -> void:
	for y in range(cy - r - 1, cy + r + 2):
		for x in range(cx - r - 1, cx + r + 2):
			if not inside(x, y):
				continue
			var dx := x - cx
			var dy := y - cy
			if dx * dx + dy * dy <= r * r + _rand(3):
				_set_h_sym(x, y, 1)


func _line(x0: int, y0: int, x1: int, y1: int, t: int, wide: bool) -> void:
	var steps := maxi(absi(x1 - x0), absi(y1 - y0))
	for i in steps + 1:
		var x := x0 + (x1 - x0) * i / maxi(steps, 1)
		var y := y0 + (y1 - y0) * i / maxi(steps, 1)
		_road_cell(x, y, t)
		if wide:
			_road_cell(x + 1, y, t)


func _road_cell(x: int, y: int, t: int) -> void:
	if not inside(x, y):
		return
	var cur := terrain[idx(x, y)]
	if cur == Tables.T_WATER or cur == Tables.T_BRIDGE or cur == Tables.T_FORD:
		return
	_set_sym(x, y, t)


## The first skirmish map. A river cuts the field between the two bases.
## One road bridge in the middle, a ford on each flank, hills that overlook
## the crossings, woods and a ruined village to fight through.
static func crossing(map_seed: int = 7) -> MapData:
	var m := MapData.new()
	m.name = "The Crossing"
	m.w = 64
	m.h = 64
	m.seed_value = map_seed
	m._rng = map_seed * 7919 + 17
	m.terrain.resize(m.w * m.h)
	m.height.resize(m.w * m.h)
	var n := m.w - 1

	# Woods, scattered first so later features cut through them.
	for i in 16:
		m._blob(3 + m._rand(58), 3 + m._rand(40), 2 + m._rand(3), Tables.T_WOODS)
	# Hills on both shoulders of the middle, and one behind each base.
	m._hill(30, 16, 5)
	m._hill(8, 34, 5)
	m._hill(44, 30, 4)
	m._hill(24, 4, 3)
	# Rock outcrops.
	for i in 7:
		m._blob(4 + m._rand(56), 4 + m._rand(44), 1, Tables.T_ROCK)
	# Mud flats near the river.
	for i in 5:
		m._blob(6 + m._rand(52), 22 + m._rand(8), 2 + m._rand(2), Tables.T_MUD)

	# The river runs along the anti-diagonal with an odd wobble, so it is
	# its own mirror image.
	var wob: Array[int] = [0, 1, 2, 2, 3, 3, 2, 1, 0, -1, -2, -2, -1, 0, 1, 2, 3, 2, 1, 0, 0, -1, -2, -3, -2, -1, 0, 1, 1, 0, -1, -1]
	for y in m.h:
		for x in m.w:
			var along := x - y
			var a := absi(along) / 2
			var wv := wob[a % wob.size()]
			if along < 0:
				wv = -wv
			var across := x + y - n - wv
			if across >= -1 and across <= 1:
				var i := m.idx(x, y)
				m.terrain[i] = Tables.T_WATER
				m.height[i] = 0
			elif across >= -3 and across <= 3:
				var i2 := m.idx(x, y)
				m.height[i2] = 0
				if m.terrain[i2] == Tables.T_ROCK:
					m.terrain[i2] = Tables.T_GRASS

	# Crossings: a bridge at the centre, fords out on the flanks.
	for y in m.h:
		for x in m.w:
			var i := m.idx(x, y)
			if m.terrain[i] != Tables.T_WATER:
				continue
			var along := x - y
			if absi(along) <= 2:
				m.terrain[i] = Tables.T_BRIDGE
			elif absi(absi(along) - 34) <= 3:
				m.terrain[i] = Tables.T_FORD

	# Bases in opposite corners, with flat clear ground around them.
	var s0 := Vector2i(11, 11)
	m.starts = [s0, Vector2i(n - s0.x, n - s0.y), Vector2i(n - 9, 12), Vector2i(9, n - 12)]
	for s in [s0, Vector2i(n - 9, 12)]:
		for y in range(s.y - 9, s.y + 10):
			for x in range(s.x - 9, s.x + 10):
				if m.inside(x, y) and (x - s.x) * (x - s.x) + (y - s.y) * (y - s.y) <= 81:
					var t := m.terrain[m.idx(x, y)]
					if t != Tables.T_WATER and t != Tables.T_FORD and t != Tables.T_BRIDGE:
						m._set_sym(x, y, Tables.T_GRASS)
						m._set_h_sym(x, y, 0)

	# Ruined village on each bank of the bridge.
	for i in 14:
		var rx := 22 + m._rand(9)
		var ry := 22 + m._rand(9)
		if rx + ry < n - 5:
			m._set_sym(rx, ry, Tables.T_RUBBLE)
			m._set_h_sym(rx, ry, 0)
			if m._rand(3) == 0:
				m._set_sym(rx + 1, ry, Tables.T_RUBBLE)

	# Roads: base to bridge, and a spur to each flank.
	m._line(s0.x + 3, s0.y + 3, 30, 30, Tables.T_ROAD, true)
	m._line(30, 30, 31, 31, Tables.T_ROAD, true)
	m._line(s0.x + 4, s0.y, 44, 14, Tables.T_ROAD, false)
	m._line(s0.x, s0.y + 4, 13, 44, Tables.T_ROAD, false)
	m._line(44, 14, 47, 15, Tables.T_ROAD, false)

	# Roads and ruins sit on low ground so ramps never cut a road.
	for i in m.terrain.size():
		var t := m.terrain[i]
		if t == Tables.T_ROAD or t == Tables.T_BRIDGE or t == Tables.T_FORD or t == Tables.T_WATER:
			m.height[i] = 0
	return m


## Turns a square map a quarter turn anticlockwise as seen on screen: what
## was at the top left ends at the bottom left, the bottom right at the top
## right. Ground, heights, starts, posts and the river all turn together.
func turn_left() -> void:
	assert(w == h, "only square maps turn")
	var n := w - 1
	var t := PackedByteArray()
	var hh := PackedByteArray()
	t.resize(w * h)
	hh.resize(w * h)
	for y in h:
		for x in w:
			var j := (n - x) * w + y
			t[j] = terrain[y * w + x]
			hh[j] = height[y * w + x]
	terrain = t
	height = hh
	for k in starts.size():
		starts[k] = Vector2i(starts[k].y, n - starts[k].x)
	for post in outposts:
		var px: int = post["x"]
		var py: int = post["y"]
		post["x"] = py
		post["y"] = n - px
	river_dir = Vector2(river_dir.y, -river_dir.x)


## A flat-topped hill with a wall of rock around it, open only at its
## ramps. Whoever holds it sees over the woods below; whoever is below sees
## only its rim. ramps are compass directions in sixteenths of a turn.
func _plateau(cx: int, cy: int, r: int, ramps: Array[int]) -> void:
	for y in range(cy - r, cy + r + 1):
		for x in range(cx - r, cx + r + 1):
			if not inside(x, y):
				continue
			var dx := x - cx
			var dy := y - cy
			var d2 := dx * dx + dy * dy
			if d2 > r * r:
				continue
			var t := terrain[idx(x, y)]
			if t == Tables.T_WATER or t == Tables.T_FORD or t == Tables.T_BRIDGE:
				continue
			var rim := d2 > (r - 1) * (r - 1)
			var on_ramp := false
			if rim:
				var turn := int(round(atan2(float(dy), float(dx)) / TAU * 16.0))
				for ramp in ramps:
					if (turn - ramp + 16) % 16 == 0:
						on_ramp = true
			if rim and not on_ramp:
				_set_sym(x, y, Tables.T_ROCK)
				_set_h_sym(x, y, 1)
			else:
				_set_sym(x, y, Tables.T_GRASS)
				_set_h_sym(x, y, 0 if rim else 1)


## The main battlefield, 96 x 96, mirrored through its centre.
##
## Built on what makes a strategy map hold interest: more than one way in,
## each with its own price. A river divides the field. The road bridge in
## the middle is the fast way and the best defended. Two narrow bridges
## and two fords further out are slower, through woods that hide whoever
## waits there. Walled hills overlook the approaches: take one and you see
## the ground beyond, leave it and its gun sees you. Lakes and marsh close
## off the easy flanking lines, so every route passes within reach of
## something.
##
## The defender (start 1) holds a line at all five crossings, three hill
## forts, three small bases that feed and power the line, and a High
## Command in the far corner.
static func fortress(map_seed: int = 11) -> MapData:
	var m := MapData.new()
	m.name = "Black Soil"
	m.w = 96
	m.h = 96
	m.seed_value = map_seed
	m._rng = map_seed * 7919 + 17
	m.terrain.resize(m.w * m.h)
	m.height.resize(m.w * m.h)
	var n := m.w - 1
	# Woods: scattered stands, then two long belts that screen the flanks.
	for i in 30:
		m._blob(3 + m._rand(90), 3 + m._rand(62), 2 + m._rand(3), Tables.T_WOODS)
	for i in 9:
		m._blob(52 + i * 4 + m._rand(3), 30 - i * 2 + m._rand(3), 3, Tables.T_WOODS)
		m._blob(28 - i * 2 + m._rand(3), 54 + i * 4 + m._rand(3), 3, Tables.T_WOODS)
	for i in 12:
		m._blob(4 + m._rand(88), 4 + m._rand(70), 1, Tables.T_ROCK)
	# Lakes with marsh round them close the gaps between the routes.
	m._blob(34, 44, 5, Tables.T_MUD)
	m._blob(34, 44, 3, Tables.T_WATER)
	m._blob(58, 12, 4, Tables.T_MUD)
	m._blob(58, 12, 2, Tables.T_WATER)
	m._blob(8, 70, 4, Tables.T_MUD)
	m._blob(8, 70, 2, Tables.T_WATER)
	for i in 7:
		m._blob(10 + m._rand(76), 36 + m._rand(8), 2 + m._rand(2), Tables.T_MUD)
	# The river, with an odd wobble so it is its own mirror image.
	var wob: Array[int] = [0, 1, 2, 3, 3, 4, 4, 3, 2, 1, 0, -1, -2, -3, -3, -2, -1, 0, 1, 2, 3, 4, 3, 2, 1, 0, -1, -2, -3, -4, -3, -2, -1, 0, 1, 1, 0, -1, -2, -2, -1, 0]
	for y in m.h:
		for x in m.w:
			var along := x - y
			var wv := wob[(absi(along) / 2) % wob.size()]
			if along < 0:
				wv = -wv
			var across := x + y - n - wv
			var i := m.idx(x, y)
			if across >= -2 and across <= 2:
				m.terrain[i] = Tables.T_WATER
				m.height[i] = 0
			elif across >= -5 and across <= 5:
				m.height[i] = 0
				if m.terrain[i] == Tables.T_ROCK or m.terrain[i] == Tables.T_WOODS:
					m.terrain[i] = Tables.T_GRASS
	for y in m.h:
		for x in m.w:
			var i := m.idx(x, y)
			if m.terrain[i] != Tables.T_WATER:
				continue
			var along := absi(x - y)
			if absi(x + y - n) > 9:
				continue  # A lake, not the river.
			if along <= 3 or absi(along - 28) <= 1:
				m.terrain[i] = Tables.T_BRIDGE
			elif absi(along - 54) <= 3:
				m.terrain[i] = Tables.T_FORD
	# Walled hills over the approaches.
	var east: Array[int] = [4, 8]
	var south: Array[int] = [0, 12]
	var both: Array[int] = [2, 10]
	m._plateau(44, 20, 7, east)
	m._plateau(16, 52, 7, south)
	m._plateau(62, 24, 5, both)

	var s0 := Vector2i(14, 14)
	m.starts = [s0, Vector2i(n - s0.x, n - s0.y)]
	# Tiers: 1 a line at a crossing (main = the road bridge), 2 to 4 small
	# bases (plain, with barracks, with vehicle works), 5 a hill fort.
	m.outposts = [
		{"x": 56, "y": 56, "tier": 1, "main": true}, {"x": 65, "y": 37, "tier": 1}, {"x": 37, "y": 65, "tier": 1},
		{"x": 78, "y": 24, "tier": 1}, {"x": 24, "y": 78, "tier": 1},
		{"x": 68, "y": 70, "tier": 3}, {"x": 86, "y": 60, "tier": 4}, {"x": 60, "y": 86, "tier": 2},
		{"x": n - 44, "y": n - 20, "tier": 5}, {"x": n - 16, "y": n - 52, "tier": 5}, {"x": n - 62, "y": n - 24, "tier": 5}
	]
	var clear: Array[Vector3i] = [Vector3i(s0.x, s0.y, 13)]
	for post in m.outposts:
		if int(post["tier"]) != 5:
			clear.append(Vector3i(n - int(post["x"]), n - int(post["y"]), 5))
	for c in clear:
		for y in range(c.y - c.z, c.y + c.z + 1):
			for x in range(c.x - c.z, c.x + c.z + 1):
				if m.inside(x, y) and (x - c.x) * (x - c.x) + (y - c.y) * (y - c.y) <= c.z * c.z:
					var t := m.terrain[m.idx(x, y)]
					if t != Tables.T_WATER and t != Tables.T_FORD and t != Tables.T_BRIDGE:
						m._set_sym(x, y, Tables.T_GRASS)
						m._set_h_sym(x, y, 0)
	# A ruined town on each bank of the road bridge.
	for i in 30:
		var rx := 29 + m._rand(14)
		var ry := 29 + m._rand(14)
		if rx + ry < n - 8 and absi(rx - ry) > 2:
			m._set_sym(rx, ry, Tables.T_RUBBLE)
			m._set_h_sym(rx, ry, 0)
	# Roads: the highway to the road bridge, lanes to the narrow bridges
	# and tracks out to the fords.
	m._line(s0.x + 3, s0.y + 3, 47, 47, Tables.T_ROAD, true)
	m._line(s0.x + 5, s0.y + 1, 44, 30, Tables.T_ROAD, false)
	m._line(44, 30, 60, 33, Tables.T_ROAD, false)
	m._line(s0.x + 1, s0.y + 5, 30, 44, Tables.T_ROAD, false)
	m._line(30, 44, 33, 60, Tables.T_ROAD, false)
	m._line(s0.x + 6, s0.y - 2, 70, 14, Tables.T_ROAD, false)
	m._line(70, 14, 74, 20, Tables.T_ROAD, false)
	m._line(s0.x - 2, s0.y + 6, 14, 70, Tables.T_ROAD, false)
	m._line(14, 70, 20, 74, Tables.T_ROAD, false)
	for i in m.terrain.size():
		var t := m.terrain[i]
		if t == Tables.T_ROAD or t == Tables.T_BRIDGE or t == Tables.T_FORD or t == Tables.T_WATER:
			m.height[i] = 0
	# Drawn with the player's start at the top left; turned a quarter turn
	# so it is at the bottom and the enemy is ahead, up the screen, clear of
	# the controls along the bottom. (Every map: the player starts at the
	# bottom and climbs; see PLAN.md, map rules.)
	m.turn_left()
	return m


## A bare field for tests.
static func blank(width: int, height_cells: int) -> MapData:
	var m := MapData.new()
	m.name = "Test field"
	m.w = width
	m.h = height_cells
	m.terrain.resize(width * height_cells)
	m.height.resize(width * height_cells)
	m.starts = [Vector2i(6, 6), Vector2i(width - 7, height_cells - 7), Vector2i(width - 7, 6), Vector2i(6, height_cells - 7)]
	return m
