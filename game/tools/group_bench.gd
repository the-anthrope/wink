extends SceneTree
## Orders a large mixed group across the battlefield and reports how the
## move went: how long until everyone is under way, how long until they
## arrive, how many gave up short, and what each step cost.
## Run: godot --headless --path game --script res://tools/group_bench.gd


func _init() -> void:
	for count in [20, 60]:
		var wd := World.new(MapData.fortress(), 2)
		wd.setup_skirmish()
		var ids: PackedInt32Array = []
		for k in count:
			var kinds: Array[int] = [Tables.U_RIFLES, Tables.U_ROCKETS, Tables.U_TANK, Tables.U_IFV]
			var cls: int = kinds[k % 4]
			ids.append(wd.add_unit(0, cls, 18 + k / 8, 77 - k % 8))
		for i in 5:
			wd.step()
		var goal := Vector2i(46, 51)
		wd.order_move(0, ids, goal.x, goal.y, false)
		var worst := 0
		var total := 0
		var all_moving := -1
		var arrived_at := -1
		var ticks := 0
		while ticks < 900:
			var t0 := Time.get_ticks_usec()
			wd.step()
			var dt := Time.get_ticks_usec() - t0
			worst = maxi(worst, dt)
			total += dt
			ticks += 1
			var moved := 0
			var idle := 0
			for i in ids:
				if wd.u_x[i] > 26 or wd.u_y[i] > 26:
					moved += 1
				if wd.u_order[i] == World.O_IDLE:
					idle += 1
			if all_moving < 0 and moved == count:
				all_moving = ticks
			if idle == count:
				arrived_at = ticks
				break
		var near := 0
		var far := 0
		for i in ids:
			var d := maxi(absi(wd.u_x[i] - goal.x), absi(wd.u_y[i] - goal.y))
			if d <= 7:
				near += 1
			else:
				far += 1
		for i in ids:
			if wd.u_order[i] != World.O_IDLE:
				print("  not idle: unit %d cls %d at %d,%d dest %d,%d field %d need %d wait %d stuck %d path %d/%d move_t %d" % [i, wd.u_cls[i], wd.u_x[i], wd.u_y[i], wd.u_dx[i], wd.u_dy[i], wd.u_field[i], wd.u_need[i], wd.u_wait[i], wd.u_stuck[i], wd.u_pi[i], wd.u_path[i].size(), wd.u_move_t[i]])
		print("%d units: all clear of the start after %d ticks, all stopped after %d ticks, %d within 7 cells of the goal, %d short. step avg %d us, worst %d us" % [
			count, all_moving, arrived_at, near, far, total / ticks, worst])
	quit(0)
