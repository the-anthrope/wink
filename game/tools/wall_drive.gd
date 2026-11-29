extends Node
## Plays the wall tool with real touch and mouse input and checks what got
## built. Run: godot --path game --resolution 1280x720 res://tools/wall_drive.tscn -- <out folder>

var _out := "user://"
var _battle: Battle


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_out = args[0]
	Input.emulate_touch_from_mouse = false
	var sfx := Sfx.new()
	add_child(sfx)
	_battle = Battle.new()
	add_child(_battle)
	_battle.start({"level": 1, "party": 0, "spectate": false, "sfx": sfx})
	_run.call_deferred()


func _touch(pos: Vector2, down: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = 0
	e.position = pos
	e.pressed = down
	Input.parse_input_event(e)
	await get_tree().process_frame
	await get_tree().process_frame


func _drag(pos: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = 0
	e.position = pos
	Input.parse_input_event(e)
	await get_tree().process_frame


func _cell_screen(cell: Vector2i) -> Vector2:
	return _battle.rig.cam.unproject_position(_battle.view.cell_pos(cell.x, cell.y))


func _run() -> void:
	await get_tree().create_timer(1.0).timeout
	var wd := _battle.world
	var c: Vector2i = wd.map.starts[0]
	wd.add_building(0, Tables.B_BARRACKS, c.x + 4, c.y - 2, true)
	wd.s_money[0] = 3000
	_battle.rig.jump_to(Vector3(c.x + 7, 0, c.y + 11), true)
	await get_tree().create_timer(0.5).timeout
	_battle.begin_place(Tables.B_WALL)
	await get_tree().create_timer(0.1).timeout
	_battle.rig.jump_to(Vector3(c.x + 7, 0, c.y + 11), true)
	await get_tree().create_timer(0.5).timeout
	# A finger drawn across eight cells, slightly crooked: it should snap straight.
	var a := Vector2i(c.x + 2, c.y + 7)
	var b := Vector2i(c.x + 9, c.y + 8)
	await _touch(_cell_screen(a), true)
	for k in 9:
		await _drag(_cell_screen(a).lerp(_cell_screen(b), float(k) / 8.0))
	await get_tree().create_timer(0.2).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_out.path_join("drive_drawing.png"))
	var preview := _battle.view.ghost_cells.size()
	await _touch(_cell_screen(b), false)
	await get_tree().create_timer(1.6).timeout
	var touch_walls := wd.count_buildings(0, Tables.B_WALL, false)
	var straight_ok := true
	var straight := true
	for bb in wd.b_top:
		if wd.b_hp[bb] > 0 and wd.b_side[bb] == 0 and wd.b_type[bb] == Tables.B_WALL and wd.b_y[bb] != a.y:
			straight = false
	# A second line by mouse, down from the first one's end, forming a corner.
	var m0 := _cell_screen(Vector2i(b.x, a.y + 1))
	var m1 := _cell_screen(Vector2i(b.x + 1, a.y + 5))
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = m0
	Input.parse_input_event(press)
	await get_tree().process_frame
	for k in 6:
		var mv := InputEventMouseMotion.new()
		mv.position = m0.lerp(m1, float(k) / 5.0)
		mv.button_mask = MOUSE_BUTTON_MASK_LEFT
		Input.parse_input_event(mv)
		await get_tree().process_frame
	var rel := InputEventMouseButton.new()
	rel.button_index = MOUSE_BUTTON_LEFT
	rel.pressed = false
	rel.position = m1
	Input.parse_input_event(rel)
	await get_tree().create_timer(1.6).timeout
	var all_walls := wd.count_buildings(0, Tables.B_WALL, false)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_out.path_join("drive_built.png"))
	var cells: Array = []
	for bb in wd.b_top:
		if wd.b_hp[bb] > 0 and wd.b_side[bb] == 0 and wd.b_type[bb] == Tables.B_WALL:
			cells.append(Vector2i(wd.b_x[bb] - c.x, wd.b_y[bb] - c.y))
	print("wall_drive: cells relative to start ", cells, " a=", a - c, " b=", b - c)
	print("wall_drive: preview=%d touch_walls=%d straight=%s after_mouse=%d money=%d" % [preview, touch_walls, straight, all_walls, wd.s_money[0]])
	get_tree().quit()
