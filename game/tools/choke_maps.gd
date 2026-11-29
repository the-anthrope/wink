extends SceneTree
## A group sent across each campaign map (enemies removed): how many give up.
## Run: godot --headless --path game --script res://tools/choke_maps.gd


func _init() -> void:
	var goals := {"t1": ["post"], "m1": ["camp", "spawn_w"], "m2": ["enemy_hq", "west_gate"], "m3": ["enemy_hq", "west_path", "east_path"],
		"m4": ["enemy_hq", "west_cut"], "m6": ["gate_hq", "track_end"], "m7": ["keep_hq", "river_hq"]}
	for id: String in goals:
		for pname: String in goals[id]:
			var wd := Mission.create_world(id, 1, 0)
			wd.mission = null
			wd.ais.clear()
			for b in wd.b_top:
				if wd.b_hp[b] > 0 and wd.b_side[b] == 1:
					wd._kill_building(b, -1, true)
			for i in wd.u_top:
				if wd.u_hp[i] > 0:
					wd._kill_unit(i, -1, 0)
			var s: Vector2i = wd.map.starts[0]
			var ids: PackedInt32Array = []
			for k in 30:
				var u := wd.add_unit(0, Tables.U_RIFLES, s.x + k % 6 - 3, s.y - 4 - k / 6)
				if u >= 0:
					ids.append(u)
			for k in 6:
				var u2 := wd.add_unit(0, [Tables.U_IFV, Tables.U_TANK][k % 2], s.x - 6 + k * 2, s.y - 9)
				if u2 >= 0:
					ids.append(u2)
			var data := CampaignMaps.build(String(Campaign.level(id)["map"]))
			var goal: Vector2i = data["points"][pname]
			wd.order_move(0, ids, goal.x, goal.y, false)
			for t in 3000:
				wd.step()
			var there := 0
			var gave := 0
			var moving := 0
			var where: PackedStringArray = []
			for i in ids:
				if absi(wd.u_x[i] - goal.x) <= 6 and absi(wd.u_y[i] - goal.y) <= 6:
					there += 1
				elif wd.u_order[i] == World.O_IDLE:
					gave += 1
					if where.size() < 5:
						where.append("%s %d,%d (%d away)" % [Tables.UNITS[wd.u_cls[i]]["key"], wd.u_x[i], wd.u_y[i], maxi(absi(wd.u_x[i] - goal.x), absi(wd.u_y[i] - goal.y))])
				else:
					moving += 1
			print("%-3s to %-10s %2d/%2d arrived, %2d gave up, %2d moving   %s" % [id, pname, there, ids.size(), gave, moving, "; ".join(where)])
	quit(0)
