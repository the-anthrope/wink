extends Node
## Checks the building conveniences in a real match, through the same calls
## the buttons make, and saves pictures: building over your own walls,
## moving a building, rebuilding a ruin, and the minimap.
## Run: godot --path game --resolution 1600x900 -- --play --qol --out=<folder>

var main: Node
var out := "user://"
var _fails := 0


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("ok    " if ok else "FAIL  ") + what)
	if not ok:
		_fails += 1


func _shot(file: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join(file))


func _ticks(n: int) -> void:
	var battle: Battle = main.get("battle")
	var until := battle.world.tick + n
	Engine.time_scale = 8.0
	while battle.world.tick < until:
		await get_tree().process_frame
	Engine.time_scale = 1.0


func _run() -> void:
	await get_tree().create_timer(2.5).timeout
	var battle: Battle = main.get("battle")
	var wd := battle.world
	var side := battle.side
	wd.s_money[side] = 5000
	var hq := -1
	for b in wd.b_top:
		if wd.b_hp[b] > 0 and wd.b_side[b] == side and wd.b_type[b] == Tables.B_HQ:
			hq = b
	var hx := wd.b_x[hq]
	var hy := wd.b_y[hq]
	var d := 1 if hx < wd.w / 2 else -1

	# 1. A wall line, then a power plant over part of it.
	# Walls need a barracks.
	wd.add_building(side, Tables.B_BARRACKS, hx - 5 * d, hy + 1, true)
	# Behind the High Command (away from the middle of the map), away from
	# where the army stands.
	var dy := 1 if hy < wd.h / 2 else -1
	var wy := hy - 3 if dy > 0 else hy + 5
	wd.order_wall_line(side, hx - 3, wy, hx + 5, wy)
	await _ticks(130)
	var walls_before := wd.count_buildings(side, Tables.B_WALL, true)
	_check(walls_before >= 8, "the wall line went up (%d sections)" % walls_before)
	battle.begin_place(Tables.B_POWER)
	battle.view.ghost_cell = Vector2i(hx + 1, wy if dy > 0 else wy - 1)
	print("      place: '%s'" % battle.place_reason())
	battle.rig.jump_to(Vector3(hx + 2, 0, wy), true)
	await get_tree().create_timer(0.5).timeout
	# A real mouse over the window moves the outline; put it back first.
	var site := Vector2i(hx + 1, wy if dy > 0 else wy - 1)
	battle.view.ghost_cell = site
	var note := battle.place_note()
	_check(note.contains("wall"), "placing over walls says so: \"%s\"" % note)
	await _shot("q1_over_walls.png")
	var money := wd.s_money[side]
	battle.view.ghost_cell = site
	battle.confirm_place()
	await _ticks(2)
	_check(wd.count_buildings(side, Tables.B_WALL, true) == walls_before - 2, "two wall sections gave way (%d -> %d)" % [walls_before, wd.count_buildings(side, Tables.B_WALL, true)])
	_check(wd.s_money[side] == money - 200 + 24, "paid 200 less 24 back (%d)" % (money - wd.s_money[side]))
	await _ticks(160)
	await _shot("q2_joined.png")

	# 2. Move a barracks.
	var bar := wd.add_building(side, Tables.B_BARRACKS, hx + 5 * d, hy, true)
	await _ticks(2)
	battle.sel_bld = bar
	battle.hud.selection_changed()
	await get_tree().create_timer(0.3).timeout
	await _shot("q3_move_card.png")
	money = wd.s_money[side]
	battle.begin_move()
	_check(battle.view.ghost_type == Tables.B_BARRACKS, "MOVE starts placing the same building")
	# MOVE opens on the nearest free site; take it.
	await get_tree().create_timer(0.3).timeout
	_check(battle.place_reason() == "", "the new site is fine: %s" % battle.place_reason())
	battle.confirm_place()
	await _ticks(2)
	_check(wd.b_hp[bar] <= 0 or wd.b_x[bar] != hx + 5 * d, "the old barracks is packed away")
	_check(money - wd.s_money[side] == wd.bc_cost[Tables.B_BARRACKS] / 2, "moving cost half (%d)" % (money - wd.s_money[side]))

	# 3. The enemy destroys a power plant; rebuild it from the ruin.
	var pp := wd.add_building(side, Tables.B_POWER, hx - 4 * d, hy - 4 * d, true)
	await _ticks(2)
	wd._kill_building(pp, 1)
	await _ticks(40)
	var g := battle.view.cell_pos(wd.b_x[pp] + 1, wd.b_y[pp] + 1)
	battle.rig.jump_to(g, true)
	await get_tree().create_timer(0.4).timeout
	battle.deselect()
	var screen := battle.rig.cam.unproject_position(g)
	_check(battle.call("_pick_ruin", screen), "clicking the rubble selects the ruin")
	await get_tree().create_timer(0.4).timeout
	await _shot("q4_ruin_card.png")
	money = wd.s_money[side]
	battle.restore_selected()
	await _ticks(2)
	_check(money - wd.s_money[side] == 140, "rebuilding cost 70%% (%d)" % (money - wd.s_money[side]))
	var ob := wd.occ_bld[(wd.b_y[pp] + 1) * wd.w + wd.b_x[pp] + 1]
	_check(ob != 0 and wd.b_type[ob - 1] == Tables.B_POWER, "a power plant is going up on the ruin")
	await _ticks(60)
	await _shot("q5_rebuilding.png")
	battle.rig.jump_to(Vector3(hx, 0, hy), true)
	await get_tree().create_timer(0.5).timeout
	await _shot("q6_minimap.png")
	# The middle bridge, never seen: it must be as dark as the ground round it.
	battle.rig.jump_to(Vector3(wd.w / 2, 0, wd.h / 2), true)
	await get_tree().create_timer(0.6).timeout
	await _shot("q7_bridge_fog.png")
	# The intel screen: technology first, no list of soldiers, and nothing in
	# the list keeps a touch from scrolling it.
	var hud: Hud = battle.hud
	hud._toggle_intel()
	await get_tree().create_timer(0.6).timeout
	var blockers := [0]
	var walk := func(c: Node, f: Callable) -> void:
		for ch in c.get_children():
			if ch is Control and (ch as Control).mouse_filter == Control.MOUSE_FILTER_STOP:
				blockers[0] += 1
			f.call(ch, f)
	walk.call(hud._intel_list, walk)
	_check(blockers[0] == 0, "nothing in the intel list holds a touch (%d did)" % blockers[0])
	var rows: Array = wd.intel[wd.s_team[side]].report(wd)
	_check(String(rows[0][0]) == "ENEMY TECHNOLOGY", "technology comes first")
	var soldiers := 0
	for r: Array in rows:
		for cls in [Tables.U_RIFLES, Tables.U_ROCKETS, Tables.U_MARKSMEN]:
			if String(r[1]).begins_with(String(Tables.UNITS[cls]["name"])):
				soldiers += 1
	_check(soldiers == 0, "no soldier kinds listed")
	await _shot("q8_intel.png")
	hud._toggle_intel()
	# The command card folds to its tabs when the open tab is tapped again.
	hud._set_tab(hud._tab)
	await get_tree().process_frame
	_check(not hud._low_slots.visible and hud._tabs[0].visible, "tapping the open tab folds the card to its tabs")
	hud._set_tab(0)
	await get_tree().process_frame
	_check(hud._low_slots.visible, "and any tab opens it again")
	print("qol check: %s" % ("OK" if _fails == 0 else "%d failed" % _fails))
	get_tree().quit(1 if _fails > 0 else 0)
