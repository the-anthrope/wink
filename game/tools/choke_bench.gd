extends SceneTree
## Groups ordered through narrow passages: how many get there, how many give
## up on the way. Run: godot --headless --path game --script res://tools/choke_bench.gd


func _run(name: String, m: MapData, n_inf: int, n_veh: int, goal: Vector2i, attack: bool, blockers: Array = []) -> void:
	var wd := World.new(m, 2)
	# Friendly units already standing idle in the way (an earlier group).
	for bl: Array in blockers:
		wd.add_unit(0, int(bl[0]), int(bl[1]), int(bl[2]))
	var ids: PackedInt32Array = []
	for k in n_inf:
		ids.append(wd.add_unit(0, Tables.U_RIFLES, 10 + k % 20, 38 + (k / 20) % 6))
	for k in n_veh:
		ids.append(wd.add_unit(0, [Tables.U_IFV, Tables.U_TANK, Tables.U_SCOUT][k % 3], 10 + (k * 3) % 28, 45))
	wd.order_move(0, ids, goal.x, goal.y, attack)
	for t in 1500:
		wd.step()
	var there := 0
	var gave_up := 0
	var moving := 0
	var far: PackedStringArray = []
	for i in ids:
		var near := absi(wd.u_x[i] - goal.x) <= 6 and absi(wd.u_y[i] - goal.y) <= 6
		if near:
			there += 1
		elif wd.u_order[i] == World.O_IDLE:
			gave_up += 1
			if far.size() < 4:
				far.append("%s at %d,%d" % [Tables.UNITS[wd.u_cls[i]]["key"], wd.u_x[i], wd.u_y[i]])
		else:
			moving += 1
	print("%-28s %2d of %2d arrived, %2d gave up, %2d still moving  %s" % [name, there, ids.size(), gave_up, moving, ", ".join(far)])


## The far end of a passage held by enemies for a long fight, then cleared:
## does the queue behind still go on, or has it given up?
func _held(name: String, n_inf: int, hold_ticks: int) -> void:
	var m := MapData.blank(48, 48)
	_ridge(m, 14, 28, 23, 3)
	var wd := World.new(m, 2)
	var foes: PackedInt32Array = []
	for k in 9:
		var f := wd.add_unit(1, Tables.U_RIFLES, 23 + k % 3, 12 - k / 3)
		wd.u_hp[f] = 1000000  # they hold the exit however much they are shot
		foes.append(f)
	var ids: PackedInt32Array = []
	for k in n_inf:
		var u := wd.add_unit(0, Tables.U_ROCKETS if k % 2 == 1 else Tables.U_RIFLES, 10 + k % 20, 36 + k / 20)
		wd.u_hp[u] = 1000000  # only the movement is being measured
		ids.append(u)
	wd.order_move(0, ids, 24, 4, false)
	for t in hold_ticks:
		wd.step()
	for f in foes:
		wd._kill_unit(f, 0, 0)
	for t in 900:
		wd.step()
	var there := 0
	var gave := 0
	var going := 0
	var spots: PackedStringArray = []
	for i in ids:
		if absi(wd.u_x[i] - 24) <= 7 and absi(wd.u_y[i] - 4) <= 7:
			there += 1
		elif wd.u_order[i] == World.O_IDLE:
			gave += 1
			if spots.size() < 4:
				spots.append("%d,%d" % [wd.u_x[i], wd.u_y[i]])
		else:
			going += 1
	print("%-28s %2d of %2d arrived, %2d gave up, %2d still going  %s" % [name, there, ids.size(), gave, going, " ".join(spots)])


func _ridge(m: MapData, y0: int, y1: int, gap_x: int, gap: int) -> void:
	for y in range(y0, y1 + 1):
		for x in m.w:
			if x < gap_x or x >= gap_x + gap:
				m.terrain[y * m.w + x] = Tables.T_ROCK


func _init() -> void:
	var m := MapData.blank(48, 48)
	_ridge(m, 22, 24, 24, 2)
	_run("goal just past a gap", m, 30, 6, Vector2i(25, 18), false)
	m = MapData.blank(48, 48)
	_ridge(m, 14, 28, 24, 2)
	_run("long corridor", m, 30, 6, Vector2i(24, 7), false)
	m = MapData.blank(48, 48)
	_ridge(m, 14, 28, 24, 1)
	_run("long corridor, 1 wide", m, 40, 6, Vector2i(24, 7), false)
	m = MapData.blank(48, 48)
	_ridge(m, 22, 24, 24, 2)
	_run("big group attack-move", m, 60, 12, Vector2i(24, 6), true)
	# A zig-zag passage: offset gaps in three thin ridges.
	m = MapData.blank(48, 48)
	_ridge(m, 26, 26, 14, 2)
	_ridge(m, 22, 22, 30, 2)
	_ridge(m, 18, 18, 20, 2)
	_run("zig-zag", m, 30, 6, Vector2i(24, 8), false)
	m = MapData.blank(48, 48)
	_ridge(m, 14, 28, 24, 2)
	_run("idle tanks in the corridor", m, 30, 6, Vector2i(24, 7), false, [[Tables.U_TANK, 24, 20], [Tables.U_TANK, 25, 23]])
	m = MapData.blank(48, 48)
	_ridge(m, 22, 24, 24, 1)
	_run("idle soldiers in a 1-wide gap", m, 30, 6, Vector2i(24, 7), false, [[Tables.U_RIFLES, 24, 23], [Tables.U_RIFLES, 24, 23], [Tables.U_RIFLES, 24, 22]])
	m = MapData.blank(48, 48)
	_ridge(m, 22, 24, 24, 3)
	_run("idle squad just past a gap", m, 30, 6, Vector2i(24, 7), false, [[Tables.U_IFV, 24, 20], [Tables.U_IFV, 25, 20], [Tables.U_IFV, 26, 20], [Tables.U_RIFLES, 24, 21], [Tables.U_RIFLES, 25, 21]])
	_held("exit held 30 s", 60, 300)
	_held("exit held 90 s", 60, 900)
	# Goal inside the passage itself.
	m = MapData.blank(48, 48)
	_ridge(m, 14, 28, 24, 2)
	_run("goal inside the corridor", m, 30, 6, Vector2i(24, 20), false)
	quit(0)
