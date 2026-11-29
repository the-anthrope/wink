extends SceneTree
## Attack orders that used to freeze units. "Frozen": still on an attack
## order, and neither moved nor fired in 10 s.
## Run: godot --headless --path game --script res://tools/freeze_bench.gd


func _frozen(wd: World, ids: PackedInt32Array) -> Array:
	var pos := {}
	var fired := {}
	for t in 100:
		for i in ids:
			if wd.u_hp[i] > 0:
				if not pos.has(i):
					pos[i] = []
				pos[i].append(Vector2i(wd.u_x[i], wd.u_y[i]))
		wd.step()
		for i in ids:
			if wd.u_hp[i] > 0 and wd.u_cool[i] == wd.wp_reload[wd.uc_weapon[wd.u_cls[i]]]:
				fired[i] = true
	var frozen := 0
	var on_order := 0
	var alive := 0
	for i in ids:
		if wd.u_hp[i] <= 0:
			continue
		alive += 1
		var o := wd.u_order[i]
		if o == World.O_AMOVE or o == World.O_ATTACK:
			on_order += 1
			var moved := false
			for p: Vector2i in pos.get(i, []):
				if p != Vector2i(wd.u_x[i], wd.u_y[i]):
					moved = true
			if not moved and not fired.has(i):
				frozen += 1
	return [alive, on_order, frozen]


func _report(name: String, wd: World, ids: PackedInt32Array, extra: String) -> void:
	var r := _frozen(wd, ids)
	print("%-34s alive %2d of %2d, still on the order %2d, FROZEN %2d  %s" % [name, r[0], ids.size(), r[1], r[2], extra])


func _init() -> void:
	# A: riflemen told to clear a zone holding nothing but a bunker.
	var wd := World.new(MapData.blank(48, 48), 2)
	wd.add_building(1, Tables.B_HQ, 40, 2, true)
	var bunker := wd.add_building(1, Tables.B_BUNKER, 24, 14, true)
	var ids: PackedInt32Array = []
	for k in 12:
		ids.append(wd.add_unit(0, Tables.U_RIFLES, 18 + k % 6, 38 + k / 6))
	wd.step()
	wd.order_move(0, ids, 24, 14, true, 3)
	for t in 900:
		wd.step()
	var in_reach := 0
	for i in ids:
		if wd.u_hp[i] > 0 and maxi(absi(wd.u_x[i] - 24), absi(wd.u_y[i] - 14)) <= 7:
			in_reach += 1
	_report("A rifles vs a lone bunker", wd, ids, "standing in its reach %d, bunker %s" % [in_reach, "up" if wd.b_hp[bunker] > 0 else "down"])

	# B: a zone whose only enemy is on an island, out of reach and range.
	var m := MapData.blank(48, 48)
	for y in range(6, 23):
		for x in range(14, 34):
			var d := maxi(absi(x - 24), absi(y - 14))
			if d >= 2 and d <= 7:
				m.terrain[y * 48 + x] = Tables.T_WATER
	wd = World.new(m, 2)
	var foe := wd.add_unit(1, Tables.U_RIFLES, 24, 14)
	wd.s_dmg_pct[1] = 0
	ids = PackedInt32Array()
	for k in 12:
		ids.append(wd.add_unit(0, Tables.U_RIFLES if k % 2 == 0 else Tables.U_ROCKETS, 18 + k % 6, 38 + k / 6))
	wd.step()
	wd.order_move(0, ids, 24, 14, true, 3)
	for t in 900:
		wd.step()
	_report("B enemy on an unreachable island", wd, ids, "island soldier %s" % ("alive" if wd.u_hp[foe] > 0 else "dead"))

	# C: tap on an enemy tank with riflemen and rocket soldiers selected.
	wd = World.new(MapData.blank(48, 48), 2)
	var tank := wd.add_unit(1, Tables.U_TANK, 24, 14)
	var guard: Array[int] = []
	for k in 4:
		guard.append(wd.add_unit(1, Tables.U_RIFLES, 22 + k, 12))
	ids = PackedInt32Array()
	for k in 16:
		ids.append(wd.add_unit(0, Tables.U_RIFLES if k % 2 == 0 else Tables.U_ROCKETS, 16 + k % 8, 30 + k / 8))
	wd.step()
	wd.order_attack(0, ids, tank)
	for t in 900:
		wd.step()
	var guards := 0
	for g in guard:
		if wd.u_hp[g] > 0:
			guards += 1
	_report("C focus on a tank, mixed group", wd, ids, "tank %s, its guards left %d of 4" % ["alive" if wd.u_hp[tank] > 0 else "dead", guards])
	quit(0)
