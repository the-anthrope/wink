extends Node3D
## Lays out walls in every kind of connection on a small field with a hill,
## and saves pictures. Shapes: a straight line, an L corner, a T, a cross,
## a closed square, a gap left as a gate, a lone section, 45-degree lines,
## a 45-degree corner (a V), a 45-degree run meeting a straight one, an X
## of diagonals, walls meeting a 1x1, a 2x2 and a 3x3 building, walls of
## both sides side by side, a run climbing a hill, a line still going up,
## and the green preview of a line being drawn that joins an existing wall.
## With "armour" the first side finishes Composite Walls just after its
## walls are up, so they show their armour plates (the second side's walls,
## beside them in walls_sides, stay bare), and one section of the straight
## line is blown out; walls_breach shows the gap once it has come down.
## Run: godot --path game --resolution 1600x900 res://tools/wall_view.tscn -- <out folder> [armour]

var _out := "user://"
var _wd: World
var _view: BattleView
var _cam: Camera3D
var _frames := 0
var _shots: Array = []
var _armour := false
var _start := -1  ## The frame the pictures start on.
var _blown_ms := 0


func _line(side: int, x0: int, y0: int, x1: int, y1: int, done: bool = true) -> void:
	for c in World.line_cells(x0, y0, x1, y1):
		if _wd.occ_bld[c.y * _wd.w + c.x] == 0:
			_wd.add_building(side, Tables.B_WALL, c.x, c.y, done)


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_out = args[0]
	_armour = args.size() > 1 and args[1] == "armour"
	var m := MapData.blank(64, 48)
	# A hill in the south-east for the climbing run.
	for y in range(30, 44):
		for x in range(40, 58):
			if (x - 49) * (x - 49) + (y - 37) * (y - 37) <= 36:
				m.height[y * 64 + x] = 1
	_wd = World.new(m, 2)
	_wd.add_building(0, Tables.B_HQ, 1, 1, true)
	_wd.add_building(0, Tables.B_POST, 22, 12, true)
	_wd.add_building(1, Tables.B_HQ, 60, 44, true)
	# Row 1 (north): straight, L, T, cross, closed square, gate.
	_line(0, 4, 6, 11, 6)
	_line(0, 14, 6, 19, 6)
	_line(0, 14, 7, 14, 10)
	_line(0, 22, 6, 28, 6)
	_line(0, 25, 7, 25, 10)
	_line(0, 31, 8, 37, 8)
	_line(0, 34, 5, 34, 11)
	_line(0, 40, 5, 45, 5)
	_line(0, 40, 10, 45, 10)
	_line(0, 40, 6, 40, 9)
	_line(0, 45, 6, 45, 9)
	_line(0, 48, 7, 51, 7)
	_line(0, 53, 7, 56, 7)
	# Row 2: lone section, 45-degree line, V, straight-meets-diagonal, X.
	_wd.add_building(0, Tables.B_WALL, 5, 16, true)
	_line(0, 8, 14, 13, 19)
	_line(0, 16, 14, 19, 17)
	_line(0, 20, 16, 22, 14)
	_line(0, 25, 17, 29, 17)
	_line(0, 30, 16, 32, 14)
	_line(0, 35, 14, 40, 19)
	_line(0, 35, 19, 40, 14)
	# Row 3: walls meeting buildings of one, two and three cells, and the
	# two sides' walls side by side.
	_wd.add_building(0, Tables.B_BUNKER, 8, 25, true)
	_line(0, 4, 25, 7, 25)
	_line(0, 9, 25, 12, 25)
	_wd.add_building(0, Tables.B_POWER, 18, 24, true)
	_line(0, 14, 25, 17, 25)
	_line(0, 20, 24, 23, 24)
	_wd.add_building(0, Tables.B_WORKS, 28, 23, true)
	_line(0, 25, 24, 27, 24)
	_line(0, 29, 26, 29, 29)
	_line(1, 36, 24, 44, 24)
	_line(0, 36, 25, 44, 25)
	# Row 4: a run over the hill; a line going up; a preview joining a wall.
	_line(0, 40, 37, 58, 37)
	_line(0, 4, 33, 11, 33, false)
	for b in _wd.b_top:
		if _wd.b_hp[b] > 0 and _wd.b_y[b] == 33 and _wd.b_type[b] == Tables.B_WALL:
			_wd.b_prog[b] = (_wd.b_x[b] - 4) * 1
	_line(0, 16, 36, 20, 36)
	_wd.add_building(0, Tables.B_BARRACKS, 30, 34, true)
	_wd.add_building(0, Tables.B_POST, 24, 39, true)
	_wd.vis[0].fill(7)
	_wd.vis[1].fill(7)
	Stage.add_lighting(self, 60.0)
	_view = BattleView.new()
	add_child(_view)
	_view.setup(_wd, 0, true)
	_view.ghost_type = Tables.B_WALL
	_view.ghost_cells = World.line_cells(21, 36, 27, 36)
	_cam = Camera3D.new()
	_cam.fov = 32.0
	add_child(_cam)
	_shots = [
		["walls_all.png", Vector3(30.0, 0, 21.0), 44.0],
		["walls_close.png", Vector3(17.0, 0, 8.0), 9.5],
		["walls_cross.png", Vector3(34.5, 0, 8.5), 9.5],
		["walls_square.png", Vector3(46.0, 0, 8.0), 11.0],
		["walls_diag.png", Vector3(20.0, 0, 16.5), 13.0],
		["walls_x.png", Vector3(37.5, 0, 16.5), 9.0],
		["walls_bld.png", Vector3(20.0, 0, 26.0), 15.0],
		["walls_sides.png", Vector3(40.0, 0, 25.0), 9.0],
		["walls_hill.png", Vector3(49.0, 0, 37.5), 14.0],
		["walls_build.png", Vector3(16.0, 0, 34.5), 13.0],
		["area_place.png", Vector3(14.0, 0, 14.0), 34.0],
		["area_bunker.png", Vector3(8.5, 0, 25.5), 16.0],
	]
	if _armour:
		_shots.insert(1, ["walls_breach.png", Vector3(8.0, 0, 6.5), 8.0])
	else:
		_start = 0
	_aim(_shots[0][1], _shots[0][2])


func _aim(at: Vector3, dist: float) -> void:
	var dir := Vector3(0, sin(deg_to_rad(54.0)), cos(deg_to_rad(54.0)))
	_cam.look_at_from_position(at + dir * dist, at)


func _process(dt: float) -> void:
	_frames += 1
	if _armour and _frames == 3:
		# Granted once the walls are already standing and drawn; then a
		# section of the straight line is destroyed.
		_wd.grant_research(0, Tables.res("walls"))
	if _armour and _frames == 6:
		for b in _wd.b_top:
			if _wd.b_hp[b] > 0 and _wd.b_type[b] == Tables.B_WALL and _wd.b_x[b] == 8 and _wd.b_y[b] == 6:
				_wd._kill_building(b, 1)
		_view.consume_events()
		_blown_ms = Time.get_ticks_msec()
	_view.sync(dt, 0.0)
	# With armour, wait for the breach to come down and settle.
	if _start < 0:
		if _frames < 7 or Time.get_ticks_msec() - _blown_ms < 4500:
			return
		_start = _frames
	var f := _frames - _start
	var k := f / 8 - 1
	if f % 8 == 0 and k >= 0 and k < _shots.size():
		get_viewport().get_texture().get_image().save_png(_out.path_join(_shots[k][0]))
		if k + 1 < _shots.size():
			_aim(_shots[k + 1][1], _shots[k + 1][2])
			# The last two pictures: the build area while placing a building,
			# then a selected bunker's reach.
			if _shots[k + 1][0] == "area_place.png":
				_view.ghost_cells = []
				_view.ghost_type = Tables.B_LAB
				_view.ghost_cell = Vector2i(9, 12)
			elif _shots[k + 1][0] == "area_bunker.png":
				_view.ghost_type = -1
				for b in _wd.b_top:
					if _wd.b_hp[b] > 0 and _wd.b_type[b] == Tables.B_BUNKER:
						_view.sel_bld = b
		else:
			get_tree().quit()
