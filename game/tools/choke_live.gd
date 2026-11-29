extends SceneTree
## Mission 1 with the enemy live: a big infantry group sent over the bridge
## at the camp. Prints who stops short, and why (their state).
## Run: godot --headless --path game --script res://tools/choke_live.gd


func _init() -> void:
	for attack: bool in [false, true]:
		var wd := Mission.create_world("m1", 0, 0)
		wd.mission = null
		var data := CampaignMaps.build("m1")
		var s: Vector2i = data["points"]["hq"]
		var ids: PackedInt32Array = []
		for k in 57:
			var u := wd.add_unit(0, Tables.U_ROCKETS if k % 2 == 1 else Tables.U_RIFLES, s.x - 8 + k % 16, s.y - 6 - k / 16)
			if u >= 0:
				ids.append(u)
		var goal: Vector2i = data["points"]["camp"]
		wd.order_move(0, ids, goal.x, goal.y, attack)
		for t in 900:
			wd.step()
		var idle_far := 0
		var states := {}
		var samples: PackedStringArray = []
		for i in ids:
			if wd.u_hp[i] <= 0:
				states["dead"] = int(states.get("dead", 0)) + 1
				continue
			var far := maxi(absi(wd.u_x[i] - wd.u_dx[i]), absi(wd.u_y[i] - wd.u_dy[i]))
			var key: String = ["idle", "move", "amove", "attack"][wd.u_order[i]]
			if wd.u_target[i] != -1:
				key += "+target"
			if wd.u_field[i] >= 0:
				key += "+field"
			states[key] = int(states.get(key, 0)) + 1
			if wd.u_order[i] == World.O_IDLE and far > 4:
				idle_far += 1
				if samples.size() < 6:
					samples.append("%d,%d (goal %d,%d) retry %d best %d stuck %d" % [wd.u_x[i], wd.u_y[i], wd.u_dx[i], wd.u_dy[i], wd.u_retry[i], wd.u_best[i], wd.u_stuck[i]])
		print("%s: idle short of goal %d  states %s" % ["attack-move" if attack else "move", idle_far, states])
		for line in samples:
			print("   ", line)
	quit(0)
