extends Node
## Stages a fight next to the player's base and saves pictures of it.
## Run: godot --path game -- --play --fight --out=<folder>

var main: Node
var out := "user://"


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	_run.call_deferred()


func _run() -> void:
	await get_tree().create_timer(1.2).timeout
	var battle: Battle = main.get("battle")
	var wd := battle.world
	for k in 3:
		wd.add_unit(0, Tables.U_TANK, 17, 95 - (17 + k))
		wd.add_unit(0, Tables.U_RIFLES, 19, 95 - (16 + k))
		wd.add_unit(1, Tables.U_TANK, 22, 95 - (22 + k))
		wd.add_unit(1, Tables.U_ROCKETS, 19 + k, 72)
		wd.add_unit(1, Tables.U_IFV, 24, 95 - (21 + k))
	wd.add_unit(0, Tables.U_ARTY, 16, 82)
	wd.add_unit(0, Tables.U_SCOUT, 20, 80)
	_bld(wd, Tables.B_BUNKER, 18, 14)
	_bld(wd, Tables.B_POWER, 15, 8)
	battle.rig.jump_to(Vector3(20.5, 0, 76), true)
	battle.rig.want_dist = 9.5
	battle.select_army()
	for k in 5:
		await get_tree().create_timer(1.3).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(out.path_join("fight%d.png" % k))
	battle.deselect()
	for b in wd.b_top:
		if wd.b_hp[b] > 0 and wd.b_side[b] == 0 and wd.b_type[b] == Tables.B_BUNKER:
			battle.sel_bld = b
	battle.hud.selection_changed()
	battle.rig.jump_to(Vector3(15, 0, 78), true)
	battle.rig.want_dist = 17.0
	await get_tree().create_timer(1.0).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join("ring.png"))
	battle.hud._toggle_intel()
	await get_tree().create_timer(1.0).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join("intel.png"))
	battle.hud._toggle_intel()
	wd.vis[0].fill(3)
	battle.view.spectator = true
	battle.view.terrain.clear_fog()
	battle.rig.jump_to(Vector3(48, 0, 48), true)
	battle.rig.want_dist = 20.0
	await get_tree().create_timer(1.5).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join("bridge.png"))
	battle.rig.jump_to(Vector3(56, 0, 41), true)
	battle.rig.want_dist = 12.0
	await get_tree().create_timer(1.5).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join("outpost.png"))
	# Clean pictures of the land itself, with the interface hidden.
	var layer: Node = battle.hud.get_parent() if battle.hud != null else null
	if layer != null:
		layer.set("visible", false)
	var map: MapData = battle.view.terrain.map
	var shots := [["g_grass", Tables.T_GRASS, 8.5], ["g_road", Tables.T_ROAD, 9.5], ["g_forest", Tables.T_WOODS, 11.0],
		["g_shore", Tables.T_WATER, 10.0], ["g_rock", Tables.T_ROCK, 10.0], ["g_ruin", Tables.T_RUBBLE, 9.0], ["g_wide", Tables.T_GRASS, 30.0]]
	for shot: Array in shots:
		var at := _find(map, int(shot[1]), shot[0] == "g_shore")
		battle.rig.jump_to(Vector3(at.x + 0.5, 0, at.y + 0.5), true)
		battle.rig.want_dist = float(shot[2])
		battle.rig.dist = float(shot[2])
		await get_tree().create_timer(1.2).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(out.path_join("%s.png" % shot[0]))
	# A whole base, then deaths: soldiers and vehicles, then a building.
	var lay := [[Tables.B_BARRACKS, 22, 8], [Tables.B_WORKS, 25, 8], [Tables.B_LAB, 22, 11], [Tables.B_DEPOT, 25, 12],
		[Tables.B_TURRET, 21, 14], [Tables.B_TOWER, 23, 14], [Tables.B_WALL, 28, 12], [Tables.B_WALL, 28, 13], [Tables.B_BUNKER, 28, 10]]
	for item: Array in lay:
		_bld(wd, int(item[0]), int(item[1]), int(item[2]))
	for k in 3:
		wd.add_unit(0, Tables.U_TANK, 16, 95 - (24 + k))
		wd.add_unit(0, Tables.U_RIFLES + k, 16, 95 - (21 + k))
	wd.add_unit(0, Tables.U_IFV, 17, 68)
	for step: Array in [["base", Vector3(12.0, 0, 70.5), 13.5], ["base_close", Vector3(10.5, 0, 72.5), 8.5], ["units", Vector3(16.5, 0, 71.5), 8.5]]:
		battle.rig.jump_to(step[1], true)
		battle.rig.want_dist = float(step[2])
		battle.rig.dist = float(step[2])
		await get_tree().create_timer(1.2).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(out.path_join("%s.png" % step[0]))
	# Drive the vehicles off so they leave trails, then picture them.
	var movers: PackedInt32Array = []
	for u in wd.u_top:
		if wd.u_hp[u] > 0 and wd.u_side[u] == 0 and wd.u_y[u] >= 15 and wd.u_y[u] <= 18 and wd.u_x[u] >= 20:
			movers.append(u)
	wd.order_move(0, movers, 22, 68, false)
	battle.rig.jump_to(Vector3(19.0, 0, 70.5), true)
	for k in 2:
		await get_tree().create_timer(2.2).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(out.path_join("trail%d.png" % k))
	battle.rig.jump_to(Vector3(21.0, 0, 69.5), true)
	await get_tree().create_timer(0.3).timeout
	for u in movers:
		if wd.u_hp[u] > 0:
			wd._kill_unit(u, 1, 0)
	battle.view.consume_events()
	wd.events.clear()
	for k in 4:
		await get_tree().create_timer([0.25, 0.4, 0.8, 2.5][k]).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(out.path_join("die%d.png" % k))
	battle.rig.jump_to(Vector3(10.5, 0, 70.5), true)
	battle.rig.want_dist = 11.0
	battle.rig.dist = 11.0
	for b in wd.b_top:
		if wd.b_hp[b] > 0 and wd.b_side[b] == 0 and (wd.b_type[b] == Tables.B_WORKS or wd.b_type[b] == Tables.B_BARRACKS):
			wd._kill_building(b, 1)
	battle.view.consume_events()
	wd.events.clear()
	for k in 4:
		await get_tree().create_timer([0.5, 0.7, 0.9, 2.5][k]).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(out.path_join("fall%d.png" % k))
	# A wreck's whole life (Tables.WRECK_TICKS): a burnt-out hulk with a
	# thinning wisp, then crumbling away, gone as its cell reopens.
	var hulks: PackedInt32Array = []
	for k in 2:
		hulks.append(wd.add_unit(0, Tables.U_TANK if k == 0 else Tables.U_IFV, 17, 95 - (31 + k)))
	battle.rig.jump_to(Vector3(17.5, 0, 64), true)
	battle.rig.want_dist = 8.5
	battle.rig.dist = 8.5
	await get_tree().create_timer(0.6).timeout
	for u in hulks:
		if u >= 0 and wd.u_hp[u] > 0:
			wd._kill_unit(u, 1, 0)
	battle.view.consume_events()
	wd.events.clear()
	var wreck_s := float(Tables.WRECK_TICKS) / 10.0
	for k in 3:
		await get_tree().create_timer([wreck_s * 0.5, wreck_s * 0.38, wreck_s * 0.17][k]).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(out.path_join("wreck%d.png" % k))
	if layer != null:
		layer.set("visible", true)
	for b in wd.b_top:
		if wd.b_hp[b] > 0 and wd.b_side[b] == 1 and wd.b_type[b] == Tables.B_HQ:
			wd._kill_building(b, 0)
	await get_tree().create_timer(3.5).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join("end.png"))
	get_tree().quit()


## The cell of a terrain kind nearest the middle of the map. With `edge`,
## one that also touches another kind, so a shoreline is in the picture.
func _find(map: MapData, kind: int, edge: bool) -> Vector2i:
	var best := Vector2i(map.w / 2, map.h / 2)
	var best_d := 1e9
	for cy in range(2, map.h - 2):
		for cx in range(2, map.w - 2):
			if map.terrain[cy * map.w + cx] != kind:
				continue
			var same := 0
			for d: Vector2i in [Vector2i(2, 0), Vector2i(-2, 0), Vector2i(0, 2), Vector2i(0, -2)]:
				if map.terrain[(cy + d.y) * map.w + cx + d.x] == kind:
					same += 1
			if (edge and (same == 4 or same < 2)) or (not edge and same < 3 and kind != Tables.T_ROAD and kind != Tables.T_RUBBLE):
				continue
			var dd := Vector2(cx - map.w * 0.42, cy - map.h * 0.6).length()
			if dd < best_d:
				best_d = dd
				best = Vector2i(cx, cy)
	return best


## The base layout above was drawn on the map before it was turned (the
## player then started at the top left); this puts a building where that
## spot is now: cell (x, y) goes to (y, 95 - x), footprint and all.
func _bld(wd: World, type: int, x: int, y: int) -> int:
	var size := wd.bc_size[type]
	return wd.add_building(0, type, y, 95 - (x + size - 1), true)
