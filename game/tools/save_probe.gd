extends SceneTree
## Loads a save and reports what the player's units are doing, then runs it
## on and reports who has not moved. Run:
## godot --headless --path game --script res://tools/save_probe.gd -- <save path>


func _init() -> void:
	var path: String = OS.get_cmdline_user_args()[0]
	var data := SaveGame.read(path)
	var wd := SaveGame.restore(data)
	if wd == null:
		print("cannot restore ", path)
		quit(1)
		return
	var orders := ["idle", "move", "amove", "attack"]
	var counts := {}
	var start := {}
	for i in wd.u_top:
		if wd.u_hp[i] > 0 and wd.u_side[i] == 0:
			var far := maxi(absi(wd.u_x[i] - wd.u_dx[i]), absi(wd.u_y[i] - wd.u_dy[i]))
			var key: String = "%s %s" % [orders[wd.u_order[i]], "far" if far > 4 else "near"]
			counts[key] = int(counts.get(key, 0)) + 1
			start[i] = Vector2i(wd.u_x[i], wd.u_y[i])
	print("at load: ", counts)
	for t in 300:
		wd.step()
	var mid := {}
	for i: int in start:
		mid[i] = Vector2i(wd.u_x[i], wd.u_y[i])
	for t in 300:
		wd.step()
	var slow := 0
	for i: int in start:
		if wd.u_hp[i] <= 0 or wd.u_order[i] == World.O_IDLE:
			continue
		var p0: Vector2i = mid[i]
		var gone := maxi(absi(wd.u_x[i] - p0.x), absi(wd.u_y[i] - p0.y))
		if gone <= 1:
			slow += 1
			var tg := wd.u_target[i]
			var tdesc := "none"
			if tg >= 0 and tg < World.BLD_REF:
				tdesc = "unit at %d,%d (%d away)" % [wd.u_x[tg], wd.u_y[tg], maxi(absi(wd.u_x[tg] - wd.u_x[i]), absi(wd.u_y[tg] - wd.u_y[i]))]
			elif tg >= World.BLD_REF:
				tdesc = "building %d" % (tg - World.BLD_REF)
			print("  barely moved: u%d %s at %d,%d dest %d,%d target %s need %d field %d path %d/%d chase %d" % [i, ["idle", "move", "amove", "attack"][wd.u_order[i]], wd.u_x[i], wd.u_y[i], wd.u_dx[i], wd.u_dy[i], tdesc, wd.u_need[i], wd.u_field[i], wd.u_pi[i], wd.u_path[i].size(), wd.u_chase[i]])
	print("in the last 30 s, %d units with an order moved at most one cell" % slow)
	var still := 0
	var lines: PackedStringArray = []
	for i: int in start:
		if wd.u_hp[i] <= 0:
			continue
		var moved: bool = Vector2i(wd.u_x[i], wd.u_y[i]) != start[i]
		var far := maxi(absi(wd.u_x[i] - wd.u_dx[i]), absi(wd.u_y[i] - wd.u_dy[i]))
		if wd.u_order[i] != World.O_IDLE and not moved:
			still += 1
		if (wd.u_order[i] != World.O_IDLE and not moved) or (wd.u_order[i] == World.O_IDLE and far > 4):
			if lines.size() < 14:
				lines.append("u%d %s at %d,%d dest %d,%d far %d tgt %d need %d field %d path %d/%d wait %d stuck %d retry %d best %d at %d" % [
					i, orders[wd.u_order[i]], wd.u_x[i], wd.u_y[i], wd.u_dx[i], wd.u_dy[i], far, wd.u_target[i], wd.u_need[i], wd.u_field[i],
					wd.u_pi[i], wd.u_path[i].size(), wd.u_wait[i], wd.u_stuck[i], wd.u_retry[i], wd.u_best[i], wd.u_retry_at[i] - wd.tick])
	print("after 60 s: %d units with an order have not moved a cell" % still)
	for l in lines:
		print("  ", l)
	quit(0)
