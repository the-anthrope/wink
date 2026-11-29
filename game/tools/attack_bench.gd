extends SceneTree
## Direct attack orders: a big group told to attack one enemy beyond a
## narrow gap, with more enemies around it. Who keeps going, who stops?
## Run: godot --headless --path game --script res://tools/attack_bench.gd


func _init() -> void:
	var m := MapData.blank(48, 48)
	for y in range(22, 25):
		for x in 48:
			if x < 23 or x > 25:
				m.terrain[y * 48 + x] = Tables.T_ROCK
	var wd := World.new(m, 2)
	var foes: PackedInt32Array = []
	for k in 8:
		foes.append(wd.add_unit(1, Tables.U_RIFLES, 20 + k, 10 + k % 2))
	var ids: PackedInt32Array = []
	for k in 40:
		var u := wd.add_unit(0, Tables.U_ROCKETS if k % 3 == 0 else Tables.U_RIFLES, 10 + k % 20, 36 + k / 20)
		ids.append(u)
	# Attack the nearest enemy, as a tap on it does.
	wd.order_attack(0, ids, foes[3])
	var paths_waiting_max := 0
	for t in 1200:
		wd.step()
		var waiting := 0
		for i in ids:
			if wd.u_hp[i] > 0 and wd.u_need[i] != 0:
				waiting += 1
		paths_waiting_max = maxi(paths_waiting_max, waiting)
	var foes_left := 0
	for f in foes:
		if wd.u_hp[f] > 0:
			foes_left += 1
	var idle_behind := 0
	var through := 0
	for i in ids:
		if wd.u_hp[i] <= 0:
			continue
		if wd.u_y[i] < 22:
			through += 1
		elif wd.u_order[i] == World.O_IDLE:
			idle_behind += 1
	print("after 120 s: enemies left %d of %d, my units through the gap %d, standing idle behind it %d, most units waiting for a path at once %d" % [
		foes_left, foes.size(), through, idle_behind, paths_waiting_max])
	quit(0)
