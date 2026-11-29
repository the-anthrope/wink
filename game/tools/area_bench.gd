extends SceneTree
## An area assault on a defended zone. Run:
## godot --headless --path game --script res://tools/area_bench.gd


func _init() -> void:
	var wd := World.new(MapData.blank(56, 56), 2)
	var zone := Vector2i(28, 14)
	# Inside the zone.
	var inside: Array[int] = []
	for k in 6:
		inside.append(wd.add_unit(1, Tables.U_RIFLES, 25 + k, 13 + k % 2))
	for k in 2:
		inside.append(wd.add_unit(1, Tables.U_IFV, 26 + k * 4, 16))
	var hq := wd.add_building(1, Tables.B_HQ, 44, 4, true)  # outside the zone, powers the guns
	var plant := wd.add_building(1, Tables.B_POWER, 30, 11, true)
	var bunker := wd.add_building(1, Tables.B_BUNKER, 27, 17, true)
	# Outside it, off to the side.
	var outside: Array[int] = []
	for k in 4:
		outside.append(wd.add_unit(1, Tables.U_RIFLES, 46 + k, 18))
	var ids: PackedInt32Array = []
	for k in 15:
		ids.append(wd.add_unit(0, Tables.U_RIFLES, 16 + k % 8, 44 + k / 8))
	for k in 10:
		ids.append(wd.add_unit(0, Tables.U_ROCKETS, 24 + k % 8, 46 + k / 8))
	for k in 3:
		ids.append(wd.add_unit(0, Tables.U_TANK, 20 + k * 4, 50))
	wd.step()
	wd.order_move(0, ids, zone.x, zone.y, true, 3)
	var wasted := 0
	var t := 0
	while t < 2400:
		wd.step()
		t += 1
		for i in ids:
			if wd.u_hp[i] > 0 and wd.u_cls[i] == Tables.U_RIFLES and wd.u_target[i] >= World.BLD_REF:
				wasted += 1
		var left := 0
		for e in inside:
			if wd.u_hp[e] > 0:
				left += 1
		if left == 0 and wd.b_hp[plant] <= 0 and wd.b_hp[bunker] <= 0:
			break
	var left_in := 0
	for e in inside:
		if wd.u_hp[e] > 0:
			left_in += 1
	var left_out := 0
	for e in outside:
		if wd.u_hp[e] > 0:
			left_out += 1
	var alive := 0
	var idle_near := 0
	var still_amove := 0
	for i in ids:
		if wd.u_hp[i] > 0:
			alive += 1
			if wd.u_order[i] == World.O_IDLE and absi(wd.u_x[i] - zone.x) <= 9 and absi(wd.u_y[i] - zone.y) <= 9:
				idle_near += 1
			elif wd.u_order[i] == World.O_AMOVE:
				still_amove += 1
	print("zone cleared in %d s: enemy units left inside %d of %d, plant %s, bunker %s; squad outside left %d of %d; HQ %s" % [
		t / 10, left_in, inside.size(), "destroyed" if wd.b_hp[plant] <= 0 else "standing", "destroyed" if wd.b_hp[bunker] <= 0 else "standing",
		left_out, outside.size(), "standing" if wd.b_hp[hq] > 0 else "destroyed"])
	for t2 in 300:
		wd.step()
	idle_near = 0
	still_amove = 0
	alive = 0
	for i in ids:
		if wd.u_hp[i] > 0:
			alive += 1
			if wd.u_order[i] == World.O_IDLE and absi(wd.u_x[i] - zone.x) <= 9 and absi(wd.u_y[i] - zone.y) <= 9:
				idle_near += 1
			elif wd.u_order[i] == World.O_AMOVE:
				still_amove += 1
	print("30 s later: my units alive %d of %d, holding the zone %d, still on the order %d; rifle-ticks spent aiming at buildings %d" % [alive, ids.size(), idle_near, still_amove, wasted])
	quit(0)
