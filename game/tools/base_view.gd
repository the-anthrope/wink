extends Node3D
## Two small bases, one per side, every kind of building mixed in as a
## player would build them, seen from the game camera at the zooms the game
## allows (70%, 100%, 150%). For checking that each building can be told
## apart at a glance, above all the barracks and the factory, which are
## clicked most. With "armour" the first side has Composite Walls.
## Run: godot --path game --resolution 1600x740 res://tools/base_view.tscn -- <out folder> [armour]

const BASE_DIST := 17.0  ## The camera's distance at 100% (see CameraRig).

var _out := "user://"
var _wd: World
var _view: BattleView
var _cam: Camera3D
var _frames := 0
var _shots: Array = []


func _base(side: int, ox: int, oy: int) -> void:
	var at := func(type: int, x: int, y: int) -> void:
		var b := _wd.add_building(side, type, ox + x, oy + y, true)
		_wd.b_powered[b] = 1
	at.call(Tables.B_HQ, 6, 3)
	at.call(Tables.B_POWER, 10, 2)
	at.call(Tables.B_POWER, 10, 5)
	at.call(Tables.B_BARRACKS, 3, 7)
	at.call(Tables.B_WORKS, 6, 7)
	at.call(Tables.B_LAB, 13, 3)
	at.call(Tables.B_POST, 10, 8)
	at.call(Tables.B_BARRACKS, 13, 7)
	at.call(Tables.B_POWER, 2, 3)
	at.call(Tables.B_BUNKER, 1, 7)
	at.call(Tables.B_TURRET, 16, 9)
	at.call(Tables.B_TOWER, 2, 1)
	at.call(Tables.B_BUNKER, 16, 6)
	for x in range(1, 17):
		if x != 9 and x != 10:
			_wd.add_building(side, Tables.B_WALL, ox + x, oy + 11, true)
	for y in range(8, 11):
		_wd.add_building(side, Tables.B_WALL, ox + 0, oy + y, true)
	_wd.add_building(side, Tables.B_WALL, ox + 0, oy + 11, true)


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_out = args[0]
	var m := MapData.blank(64, 40)
	_wd = World.new(m, 2)
	_base(0, 9, 8)
	_base(1, 39, 8)
	if args.size() > 1 and args[1] == "armour":
		_wd.grant_research(0, Tables.res("walls"))
	_wd.vis[0].fill(7)
	_wd.vis[1].fill(7)
	Stage.add_lighting(self, 60.0)
	_view = BattleView.new()
	add_child(_view)
	_view.setup(_wd, 0, true)
	_cam = Camera3D.new()
	_cam.fov = 32.0
	add_child(_cam)
	_shots = [
		["base_100.png", Vector3(18.5, 0, 15.0), 100.0],
		["base_70.png", Vector3(18.5, 0, 15.0), 70.0],
		["base_150.png", Vector3(16.0, 0, 16.0), 150.0],
		["base_red_100.png", Vector3(48.5, 0, 15.0), 100.0],
		["base_red_70.png", Vector3(48.5, 0, 15.0), 70.0],
		["walls_100.png", Vector3(14.0, 0, 18.0), 100.0],
		["walls_150.png", Vector3(12.0, 0, 18.5), 150.0],
	]
	_aim(_shots[0][1], _shots[0][2])


func _aim(at: Vector3, zoom: float) -> void:
	var dir := Vector3(0, sin(deg_to_rad(54.0)), cos(deg_to_rad(54.0)))
	_cam.look_at_from_position(at + dir * BASE_DIST * 100.0 / zoom, at)


func _process(dt: float) -> void:
	_frames += 1
	_view.sync(dt, 0.0)
	var k := _frames / 8 - 1
	if _frames % 8 == 0 and k >= 0 and k < _shots.size():
		get_viewport().get_texture().get_image().save_png(_out.path_join(_shots[k][0]))
		if k + 1 < _shots.size():
			_aim(_shots[k + 1][1], _shots[k + 1][2])
		else:
			get_tree().quit()
