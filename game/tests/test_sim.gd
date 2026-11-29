extends TestCase
## Rules tests: tables, damage, economy, power, movement, combat, replays.


func _field(sides: int = 2) -> World:
	return World.new(MapData.blank(32, 32), sides)


func test_tables_valid() -> void:
	var bad := Tables.validate()
	check(bad.is_empty(), "tables: %s" % ", ".join(bad))


func test_damage_rule() -> void:
	check_eq(Tables.damage(5, 0), 5, "light hit, no armour")
	check_eq(Tables.damage(5, 4), 1, "light hit, heavy armour")
	check_eq(Tables.damage(5, 9), 1, "never below 1")
	check_eq(Tables.damage(44, 4), 26, "heavy hit loses 10% per point")
	check_eq(Tables.damage(44, 0), 44, "heavy hit, no armour")


func test_income_falls_off() -> void:
	var wd := _field()
	wd.add_building(0, Tables.B_HQ, 4, 4, true)
	check_eq(wd.next_payout(0), 100, "one post")
	wd.add_building(0, Tables.B_HQ, 10, 4, true)
	check_eq(wd.next_payout(0), 165, "two posts")
	var before := wd.s_money[0]
	for i in Tables.PAYOUT_TICKS:
		wd.step()
	check_eq(wd.s_money[0], before + 165, "payout lands on the timer")


func test_power_newest_switches_off() -> void:
	var wd := _field()
	wd.add_building(0, Tables.B_HQ, 4, 4, true)
	var a := wd.add_building(0, Tables.B_BARRACKS, 8, 4, true)
	var b := wd.add_building(0, Tables.B_WORKS, 11, 4, true)
	wd.step()
	check_eq(wd.s_supply[0], Tables.HQ_POWER, "post supplies")
	check_eq(int(wd.b_powered[a]), 1, "older building keeps power")
	check_eq(int(wd.b_powered[b]), 0, "newest building switches off")
	wd.add_building(0, Tables.B_POWER, 15, 4, true)
	wd.step()
	check_eq(int(wd.b_powered[b]), 1, "a plant brings it back")


func test_build_and_train() -> void:
	var wd := _field()
	wd.add_building(0, Tables.B_HQ, 4, 4, true)
	wd.s_money[0] = 1000
	check(wd.place_error(0, Tables.B_BARRACKS, 25, 25) != "", "too far is refused")
	wd.order_build(0, Tables.B_BARRACKS, 8, 4)
	wd.step()
	check_eq(wd.s_money[0], 750, "paid on placement")
	var b := 1
	for i in 200:
		wd.step()
	check_eq(int(wd.b_done[b]), 1, "building finishes")
	wd.order_train(0, b, Tables.U_RIFLES)
	wd.order_train(0, b, Tables.U_RIFLES)
	wd.step()
	wd.step()
	var after_first := wd.s_money[0]
	for i in 35:
		wd.step()
	check_eq(wd.s_built[0], 1, "first squad out")
	check(wd.s_money[0] <= after_first - 22 + 200, "second soldier paid only when started")
	for i in 35:
		wd.step()
	check_eq(wd.s_built[0], 2, "second squad out")
	check_eq(wd.s_units[0], 2, "unit count")


func test_movement_and_blocking() -> void:
	var wd := _field()
	for y in range(0, 20):
		wd.terrain[y * 32 + 10] = Tables.T_WATER
	wd = World.new(_walled_map(), 2)
	var i := wd.add_unit(0, Tables.U_SCOUT, 5, 5)
	var j := wd.add_unit(0, Tables.U_RIFLES, 5, 7)
	wd.order_move(0, PackedInt32Array([i, j]), 16, 5, false)
	for t in 400:
		wd.step()
	check(wd.u_x[i] >= 15, "scout walks round the water, x=%d" % wd.u_x[i])
	check(wd.u_x[j] >= 14, "infantry arrives too, x=%d" % wd.u_x[j])
	check(wd.u_x[i] != wd.u_x[j] or wd.u_y[i] != wd.u_y[j], "one unit per cell")
	check_eq(wd.u_order[i], World.O_IDLE, "idle on arrival")


func _walled_map() -> MapData:
	var m := MapData.blank(32, 32)
	for y in range(0, 20):
		m.terrain[y * 32 + 10] = Tables.T_WATER
	return m


func test_combat_kills_and_pays_bounty() -> void:
	var wd := _field()
	wd.add_building(0, Tables.B_HQ, 1, 1, true)
	wd.add_building(1, Tables.B_HQ, 28, 28, true)
	var t := wd.add_unit(0, Tables.U_TANK, 14, 14)
	var r := wd.add_unit(1, Tables.U_RIFLES, 17, 14)
	var money := wd.s_money[0]
	for i in 150:
		wd.step()
	check(wd.u_hp[r] <= 0, "tank kills the rifle squad")
	check(wd.u_hp[t] > 250, "rifles barely scratch a tank, hp=%d" % wd.u_hp[t])
	check(wd.s_money[0] >= money + 100 + 2, "bounty paid")


func test_rockets_beat_tank_for_cost() -> void:
	# Rocket soldiers costing about as much as one tank should beat it.
	var wd := _field()
	wd.add_building(0, Tables.B_HQ, 1, 1, true)
	wd.add_building(1, Tables.B_HQ, 28, 28, true)
	var t := wd.add_unit(0, Tables.U_TANK, 12, 14)
	for k in 8:
		wd.add_unit(1, Tables.U_ROCKETS, 17 + k % 2, 11 + k / 2)
	for i in 400:
		wd.step()
	check(wd.u_hp[t] <= 0, "rocket teams kill the tank")


func test_fog_hides_far_units() -> void:
	var wd := _field()
	var a := wd.add_unit(0, Tables.U_RIFLES, 3, 3)
	var b := wd.add_unit(1, Tables.U_RIFLES, 28, 28)
	for i in 4:
		wd.step()
	check(not wd.unit_seen(0, b), "far enemy is hidden")
	check(wd.unit_seen(0, a), "own unit is seen")


func _run_ai_battle(sides: int, ticks: int) -> World:
	var wd := World.new(MapData.crossing(), sides)
	wd.setup_skirmish()
	for s in sides:
		wd.add_ai(s, 1)
	for i in ticks:
		wd.step()
		if wd.winner_team != -1:
			break
	return wd


func test_two_side_battle_is_deterministic() -> void:
	var a := _run_ai_battle(2, 3000)
	var b := _run_ai_battle(2, 3000)
	check_eq(a.state_hash(), b.state_hash(), "same battle twice")
	check(a.s_built[0] > 3 and a.s_built[1] > 3, "both sides built armies: %d, %d" % [a.s_built[0], a.s_built[1]])


func test_three_side_battle_is_deterministic() -> void:
	var a := _run_ai_battle(3, 2000)
	var b := _run_ai_battle(3, 2000)
	check_eq(a.state_hash(), b.state_hash(), "same three-side battle twice")
	check(a.count_buildings(2, Tables.B_BARRACKS, true) > 0, "third side builds too")


func test_replay_from_order_log() -> void:
	var a := World.new(MapData.crossing(), 2)
	a.setup_skirmish()
	a.add_ai(1, 1)
	a.record_orders = true
	a.s_money[0] = 2000
	var c: Vector2i = a.map.starts[0]
	a.order_build(0, Tables.B_POWER, c.x + 3, c.y - 1)
	for i in 600:
		if i == 200:
			a.order_build(0, Tables.B_BARRACKS, c.x - 5, c.y + 3)
		if i == 420:
			a.order_train(0, 3, Tables.U_RIFLES)
		a.step()
	# Replay only the logged orders of side 0; the opponent thinks again.
	var b := World.new(MapData.crossing(), 2)
	b.setup_skirmish()
	b.add_ai(1, 1)
	b.s_money[0] = 2000
	var log: Array = a.orders_log.filter(func(e: Array) -> bool: return int(e[1][1]) == 0)
	var k := 0
	for i in 600:
		while k < log.size() and int(log[k][0]) == b.tick:
			b.issue(log[k][1])
			k += 1
		b.step()
	check_eq(a.state_hash(), b.state_hash(), "replay matches")
	check(a.count_buildings(0, Tables.B_BARRACKS, false) == 1, "barracks was built in the replayed game")


func test_opponent_obeys_fog_and_scouts_first() -> void:
	var wd := World.new(MapData.crossing(), 2)
	wd.setup_skirmish()
	wd.add_ai(0, 2)
	wd.add_ai(1, 2)
	var ai: SkirmishAI = wd.ais[0]
	for i in 100:
		wd.step()
	check(ai.known.is_empty(), "knows no enemy building before any unit has seen one")
	var recon_before_main := true
	for i in 10000:
		wd.step()
		if ai.launched[SkirmishAI.M_MAIN] > 0 and ai.launched[SkirmishAI.M_RECON] == 0:
			recon_before_main = false
		for b: int in ai.known:
			if wd.vis[0][int(ai.known[b][1]) * wd.w + int(ai.known[b][0])] & World.VIS_EXPLORED == 0:
				check(false, "knows a building it never saw")
				return
	check(recon_before_main, "recon goes out before any main attack")
	check(ai.launched[SkirmishAI.M_RECON] > 0, "recon was sent")
	# In a mirror match one side can be beaten before it has massed; the
	# battle must still be decided by someone attacking in force.
	var mains := ai.launched[SkirmishAI.M_MAIN] + (wd.ais[1] as SkirmishAI).launched[SkirmishAI.M_MAIN]
	check(mains > 0, "a main attack was sent within seventeen minutes")


func test_lower_levels_hit_softer() -> void:
	var wd := _field()
	wd.add_building(0, Tables.B_HQ, 1, 1, true)
	wd.add_building(1, Tables.B_HQ, 28, 28, true)
	wd.s_dmg_pct[1] = 65
	var a := wd.add_unit(0, Tables.U_TANK, 12, 14)
	var b := wd.add_unit(1, Tables.U_TANK, 16, 14)
	for i in 400:
		wd.step()
	check(wd.u_hp[b] <= 0 and wd.u_hp[a] > 0, "the full-damage tank wins the duel")


func test_artillery_must_deploy() -> void:
	var wd := _field()
	wd.add_building(0, Tables.B_HQ, 9, 12, true)
	wd.add_building(1, Tables.B_HQ, 28, 28, true)
	var a := wd.add_unit(0, Tables.U_ARTY, 6, 14)
	wd.add_unit(1, Tables.U_RIFLES, 17, 14)
	var first_shot := -1
	for i in 60:
		wd.step()
		for ev: Array in wd.events:
			if int(ev[0]) == World.EV_FIRE and int(ev[1]) == a and first_shot < 0:
				first_shot = wd.tick
	check(first_shot >= 20, "no shot before the launcher has deployed, first at %d" % first_shot)
	check(wd.u_dep[a] == 20, "it is deployed")
	wd.order_move(0, PackedInt32Array([a]), 2, 14, false)
	wd.step()
	wd.step()
	check_eq(wd.u_x[a], 6, "it packs up before driving off")


func test_tank_crushes_infantry() -> void:
	var wd := _field()
	wd.add_building(0, Tables.B_HQ, 1, 1, true)
	wd.add_building(1, Tables.B_HQ, 28, 28, true)
	var t := wd.add_unit(0, Tables.U_TANK, 10, 14)
	var r := wd.add_unit(1, Tables.U_RIFLES, 12, 14)
	wd.order_move(0, PackedInt32Array([t]), 16, 14, false)
	for i in 30:
		wd.step()
	check(wd.u_hp[r] <= 0, "the squad in its path is run over")


func test_walls_block_and_do_not_count() -> void:
	var wd := _field()
	wd.add_building(0, Tables.B_HQ, 1, 1, true)
	wd.add_building(1, Tables.B_WALL, 20, 20, true)
	for i in 12:
		wd.step()
	check_eq(wd.winner_team, 0, "a side with only walls left has lost")


func test_research_speeds_training() -> void:
	var wd := _field()
	var b := wd.add_building(0, Tables.B_BARRACKS, 4, 4, true)
	wd.add_building(0, Tables.B_POWER, 8, 4, true)
	wd.s_mods[0][Tables.M_TRAIN_PCT] = 20
	wd.order_train(0, b, Tables.U_RIFLES)
	for i in 28:
		wd.step()
	check_eq(wd.s_built[0], 1, "a 30 tick soldier is out in about 25")


func test_woods_and_hills_block_sight() -> void:
	var m := MapData.blank(32, 32)
	for y in range(8, 20):
		for x in range(14, 17):
			m.terrain[y * 32 + x] = Tables.T_WOODS
	for y in range(22, 30):
		for x in range(14, 20):
			m.height[y * 32 + x] = 1
	var wd := World.new(m, 2)
	var a := wd.add_unit(0, Tables.U_SCOUT, 9, 14)
	var hidden := wd.add_unit(1, Tables.U_TANK, 18, 14)
	var open_ground := wd.add_unit(1, Tables.U_TANK, 9, 8)
	for i in 4:
		wd.step()
	check(wd.vis[0][14 * 32 + 14] & World.VIS_NOW != 0, "the near edge of the wood is seen")
	check(wd.vis[0][14 * 32 + 17] & World.VIS_NOW == 0, "the ground behind the wood is not")
	check(not wd.unit_seen(0, hidden), "a tank behind the wood is hidden")
	check(wd.unit_seen(0, open_ground), "a tank in the open is seen")
	check_eq(wd.u_target[a], open_ground, "and is the one that gets shot at")
	# Below a hill you see its rim and no further; on it you see over trees.
	var low := wd.add_unit(0, Tables.U_SCOUT, 11, 25)
	for i in 4:
		wd.step()
	check(wd.vis[0][25 * 32 + 14] & World.VIS_NOW != 0, "the rim of the hill is seen from below")
	check(wd.vis[0][25 * 32 + 16] & World.VIS_NOW == 0, "the top of the hill is not")
	check(low >= 0, "scout placed")


func test_walls_hide_what_is_behind_them_from_the_enemy() -> void:
	var wd := World.new(MapData.blank(32, 32), 2)
	for y in range(6, 23):
		wd.add_building(1, Tables.B_WALL, 15, y, true)
	var scout := wd.add_unit(0, Tables.U_SCOUT, 10, 14)
	var hidden := wd.add_unit(1, Tables.U_TANK, 18, 14)
	var guard := wd.add_unit(1, Tables.U_SCOUT, 17, 12)
	for i in 4:
		wd.step()
	check(wd.vis[0][14 * 32 + 15] & World.VIS_NOW != 0, "the wall itself is seen")
	check(wd.vis[0][14 * 32 + 17] & World.VIS_NOW == 0, "the ground behind an enemy wall is not")
	check(not wd.unit_seen(0, hidden), "a tank behind the enemy wall is hidden")
	check(wd.unit_seen(1, scout), "its owner sees out through it")
	check(guard >= 0, "guard placed")
	# Knock a hole in it and you see through the hole.
	wd.b_hp[wd.occ_bld[14 * 32 + 15] - 1] = 0
	wd.occ_bld[14 * 32 + 15] = 0
	for i in 4:
		wd.step()
	check(wd.unit_seen(0, hidden), "through a gap the tank is seen")
	# A watchtower looks over walls.
	var wd2 := World.new(MapData.blank(32, 32), 2)
	for y in range(6, 23):
		wd2.add_building(1, Tables.B_WALL, 15, y, true)
	wd2.add_building(0, Tables.B_HQ, 1, 1, true)  # a tower needs power to see far
	wd2.add_building(0, Tables.B_TOWER, 10, 14, true)
	var behind := wd2.add_unit(1, Tables.U_TANK, 18, 14)
	for i in 4:
		wd2.step()
	check(wd2.unit_seen(0, behind), "a tower sees over the wall")
	# A diagonal wall: sight must not slip between sections that only meet
	# at their corners.
	var wd3 := World.new(MapData.blank(32, 32), 2)
	for k in 14:
		wd3.add_building(1, Tables.B_WALL, 8 + k, 8 + k, true)
	var looker := wd3.add_unit(0, Tables.U_SCOUT, 12, 19)
	var tucked := wd3.add_unit(1, Tables.U_TANK, 18, 13)
	wd3.add_unit(1, Tables.U_SCOUT, 17, 14)
	for i in 4:
		wd3.step()
	check(not wd3.unit_seen(0, tucked), "a diagonal wall hides what is behind it")
	check(wd3.unit_seen(1, looker), "and its owner still sees out")


func test_watchtower_sees_over_cover() -> void:
	var m := MapData.blank(32, 32)
	for y in range(8, 20):
		for x in range(14, 17):
			m.terrain[y * 32 + x] = Tables.T_WOODS
	var wd := World.new(m, 2)
	wd.add_building(0, Tables.B_HQ, 1, 1, true)  # a tower needs power to see far
	var tower := wd.add_building(0, Tables.B_TOWER, 11, 14, true)
	var hidden := wd.add_unit(1, Tables.U_TANK, 19, 14)
	for i in 4:
		wd.step()
	check(wd.unit_seen(0, hidden), "the tower sees the tank behind the wood")
	check(wd.vis[0][14 * 32 + 23] & World.VIS_NOW != 0, "and twelve cells out")
	# Without power it sees no further than a building site.
	wd.b_powered[tower] = 0
	wd._power_dirty = false
	for i in 4:
		wd.b_powered[tower] = 0
		wd._power_dirty = false
		wd.step()
	check(not wd.unit_seen(0, hidden), "an unpowered tower sees nothing past the wood")


func test_bunker_fires_through_woods_with_a_spotter() -> void:
	var m := MapData.blank(32, 32)
	for y in range(8, 22):
		for x in range(13, 16):
			m.terrain[y * 32 + x] = Tables.T_WOODS
	var wd := World.new(m, 2)
	wd.add_building(0, Tables.B_HQ, 1, 1, true)
	wd.add_building(1, Tables.B_HQ, 28, 28, true)
	var bunker := wd.add_building(0, Tables.B_BUNKER, 11, 14, true)
	wd.add_building(0, Tables.B_POWER, 5, 5, true)
	var foe := wd.add_unit(1, Tables.U_ARTY, 17, 14)
	for i in 30:
		wd.step()
	check_eq(wd.u_hp[foe], wd.uc_hp[Tables.U_ARTY], "alone, the bunker cannot see through the wood")
	wd.add_building(0, Tables.B_TOWER, 9, 10, true)
	for i in 30:
		wd.step()
	check(wd.u_hp[foe] < wd.uc_hp[Tables.U_ARTY], "with a tower spotting, it shoots through, target %d" % wd.b_target[bunker])


func test_move_order_pulls_units_out_of_a_fight() -> void:
	var wd := _field()
	wd.add_building(0, Tables.B_HQ, 1, 1, true)
	wd.add_building(1, Tables.B_HQ, 28, 28, true)
	var t := wd.add_unit(0, Tables.U_TANK, 14, 14)
	wd.add_unit(1, Tables.U_TANK, 18, 14)
	for i in 20:
		wd.step()
	check(wd.u_target[t] != -1, "the tanks are fighting")
	wd.order_move(0, PackedInt32Array([t]), 4, 14, false)
	for i in 60:
		wd.step()
	check(wd.u_x[t] <= 6, "a move order is obeyed in the middle of a fight, x=%d" % wd.u_x[t])


func test_intel_comes_from_sight_and_fades() -> void:
	var wd := _field()
	wd.add_building(0, Tables.B_HQ, 1, 1, true)
	wd.add_building(1, Tables.B_HQ, 28, 28, true)
	var lab := wd.add_building(1, Tables.B_LAB, 24, 24, true)
	wd.s_research[1][0] = 2
	wd.s_research[1][7] = 2
	var it := wd.intel[0]
	for i in 12:
		wd.step()
	check(it.units.is_empty() and it.blds.is_empty() and it.tech.is_empty(), "nothing is known before anything is seen")
	var foe := wd.add_unit(1, Tables.U_RIFLES, 12, 6)
	var scout := wd.add_unit(0, Tables.U_SCOUT, 8, 6)
	wd.order_stop(0, PackedInt32Array([scout]))
	for i in 12:
		wd.step()
	check_eq(it.class_seen(Tables.U_RIFLES), 1, "the squad that was seen is recorded")
	check(it.knows_tech(1, 0), "infantry seen up close show their Body Armour")
	check(not it.knows_tech(1, 7), "economy research shows on nothing in the field")
	check(wd.u_hp[foe] >= 0, "placed")
	var seen_conf: int = it.unit_counts(wd.tick)[Tables.U_RIFLES][1]
	check(seen_conf > 90, "a fresh sighting is near full confidence, %d" % seen_conf)
	wd.vis[0].fill(0)
	it.units[foe][5] = wd.tick - Tables.INTEL_UNIT_LIFE / 2
	check_eq(int(it.unit_counts(wd.tick)[Tables.U_RIFLES][1]), 50, "half its life later, half the confidence")
	# A close look at the lab gives up the rest.
	wd.add_unit(0, Tables.U_SCOUT, 22, 22)
	for i in 12:
		wd.step()
	check(it.knows_tech(1, 7), "seeing the Research Lab reveals economy research, lab %d" % lab)


func test_opponent_routes_around_known_guns() -> void:
	var wd := World.new(MapData.fortress(), 2)
	wd.setup_skirmish()
	wd.setup_fortress(1)
	wd.add_ai(0, 2)
	var ai: SkirmishAI = wd.ais[0]
	var ids: PackedInt32Array = []
	for k in 4:
		ids.append(wd.add_unit(0, Tables.U_TANK, 30, 65 - k))
	var target := Vector2i(70, 27)
	var blind := ai._route(wd, ids, target)
	check(not blind.is_empty(), "a route is found")
	# Now it learns of the guns on the road bridge.
	for b in wd.b_top:
		if wd.b_hp[b] > 0 and wd.b_side[b] == 1 and wd.bc_weapon[wd.b_type[b]] >= 0 and absi(wd.b_x[b] - 56) <= 5 and absi(wd.b_y[b] - 39) <= 5:
			ai.known[b] = [wd.b_x[b], wd.b_y[b], wd.b_type[b], wd.b_gen[b]]
	var wary := ai._route(wd, ids, target)
	var near_guns := false
	for wp in wary:
		if absi(wp.x - 56) <= 5 and absi(wp.y - 39) <= 5:
			near_guns = true
	check(not near_guns, "knowing the guns, the route keeps clear of the road bridge")
	check(ai.detours >= 1, "and it is counted as a detour")


func test_attacking_pays_more_than_defending() -> void:
	var pay: Array[int] = []
	for where in [10, 28]:
		var wd := World.new(MapData.blank(48, 48), 2)
		wd.add_building(0, Tables.B_HQ, 4, 4, true)
		wd.add_building(1, Tables.B_HQ, 44, 44, true)
		var before := wd.s_money[0]
		var foe := wd.add_unit(1, Tables.U_TANK, where, where)
		wd._kill_unit(foe, 0, Tables.W_CANNON)
		pay.append(wd.s_money[0] - before)
	check_eq(pay[0], 340 * Tables.BOUNTY_DEFEND_PCT / 100, "a kill beside your High Command pays the defending rate")
	check_eq(pay[1], 340 * Tables.BOUNTY_ATTACK_PCT / 100, "a kill out in the field pays the attacking rate")
	var wd2 := World.new(MapData.blank(48, 48), 2)
	wd2.add_building(0, Tables.B_HQ, 4, 4, true)
	wd2.add_building(1, Tables.B_HQ, 44, 44, true)
	var plant := wd2.add_building(1, Tables.B_POWER, 30, 30, true)
	var before2 := wd2.s_money[0]
	wd2._kill_building(plant, 0)
	check_eq(wd2.s_money[0] - before2, 200 * Tables.BOUNTY_BUILDING_PCT / 100, "a destroyed building pays most")


func test_economy_follows_the_level() -> void:
	var wd := World.new(MapData.blank(32, 32), 2)
	wd.add_building(0, Tables.B_HQ, 4, 4, true)
	wd.add_building(1, Tables.B_HQ, 26, 26, true)
	wd.add_ai(1, 0)
	wd.set_player_level(0, 0)
	check_eq(wd.s_money[0], 900, "more to start with against a Recruit")
	check_eq(wd.next_payout(0), 120, "and more income")
	check_eq(wd.next_payout(1), 80, "while the Recruit earns less")


func test_research_lab_has_no_queue() -> void:
	var wd := _field()
	wd.add_building(0, Tables.B_HQ, 4, 4, true)
	wd.add_building(0, Tables.B_POWER, 8, 4, true)
	var lab := wd.add_building(0, Tables.B_LAB, 11, 4, true)
	wd.s_money[0] = 5000
	wd.order_research(0, lab, 0)
	wd.step()
	wd.order_research(0, lab, 1)
	wd.step()
	check_eq(wd.b_queue[lab].size(), 1, "a second project is refused while one is running")
	check(wd.research_error(0, lab, 1) != "", "and the lab says why")
	check_eq(int(wd.s_research[0][1]), 0, "the refused project is not marked as started")


func test_large_group_arrives_together() -> void:
	var wd := World.new(MapData.fortress(), 2)
	wd.setup_skirmish()
	var ids: PackedInt32Array = []
	var kinds: Array[int] = [Tables.U_RIFLES, Tables.U_ROCKETS, Tables.U_TANK, Tables.U_IFV]
	for k in 60:
		ids.append(wd.add_unit(0, kinds[k % 4], 18 + k / 8, 77 - k % 8))
	wd.order_move(0, ids, 46, 51, false)
	for i in 12:
		wd.step()
	var under_way := 0
	for i in ids:
		if wd.u_move_t[i] > 0 or wd.u_x[i] != wd.u_px[i] or wd.u_y[i] != wd.u_py[i]:
			under_way += 1
	check(under_way >= 40, "most of sixty units are moving within a second, %d are" % under_way)
	for i in 500:
		wd.step()
	var near := 0
	for i in ids:
		if maxi(absi(wd.u_x[i] - 46), absi(wd.u_y[i] - 51)) <= 8:
			near += 1
	check(near >= 57, "nearly all of sixty reach the goal area, %d did" % near)
	# Every unit is still its own: no two soldiers in one place, no vehicle
	# sharing its cell with anyone, and the bookkeeping agrees with that.
	var places := {}
	var veh_cells := {}
	var inf_cells := {}
	for i in ids:
		var c := wd.u_y[i] * wd.w + wd.u_x[i]
		if wd.uc_kind[wd.u_cls[i]] == Tables.KIND_INF:
			places[c * World.INF_SLOTS + wd.u_slot[i]] = true
			inf_cells[c] = int(inf_cells.get(c, 0)) + 1
			check_eq(wd.inf_at[c * World.INF_SLOTS + wd.u_slot[i]], i + 1, "a soldier is where the grid says")
		else:
			places[-1 - c] = true
			veh_cells[c] = true
			check_eq(wd.occ_unit[c], i + 1, "a vehicle is where the grid says")
	check_eq(places.size(), 60, "and no two share a place")
	var mixed := 0
	for c: int in inf_cells:
		if veh_cells.has(c):
			mixed += 1
	check_eq(mixed, 0, "soldiers never share a cell with a vehicle")
	check(inf_cells.size() < 30, "thirty soldiers stand in fewer cells than thirty, %d" % inf_cells.size())


func test_command_post_extends_build_area_and_unit_limit() -> void:
	var wd := World.new(MapData.blank(64, 64), 2)
	wd.add_building(0, Tables.B_HQ, 4, 4, true)
	wd.add_building(1, Tables.B_HQ, 58, 58, true)
	wd.add_building(0, Tables.B_BARRACKS, 9, 4, true)
	wd.s_money[0] = 5000
	check_eq(wd.unit_cap(0), Tables.UNIT_CAP, "the High Command alone sets the limit")
	check(wd.place_error(0, Tables.B_POWER, 30, 6) != "", "far ground cannot be built on")
	check_eq(wd.place_error(0, Tables.B_POST, 24, 6), "", "but a Command Post may go further out")
	var post := wd.add_building(0, Tables.B_POST, 24, 6, true)
	check_eq(wd.unit_cap(0), Tables.UNIT_CAP + Tables.POST_UNIT_CAP, "a finished post raises the limit")
	check_eq(wd.place_error(0, Tables.B_POWER, 30, 6), "", "and opens the ground round it")
	wd._kill_building(post, 1)
	check_eq(wd.unit_cap(0), Tables.UNIT_CAP, "losing it takes the limit back")
	check(wd.place_error(0, Tables.B_POWER, 30, 6) != "", "and closes the ground")
	for i in 12:
		wd.step()
	check_eq(wd.winner_team, -1, "but losing a post does not lose the battle")


func test_wall_line_order() -> void:
	var wd := World.new(MapData.blank(40, 40), 2)
	wd.add_building(0, Tables.B_HQ, 4, 4, true)
	wd.add_building(1, Tables.B_HQ, 34, 34, true)
	wd.add_building(0, Tables.B_BARRACKS, 9, 4, true)
	wd.s_money[0] = 1000
	var blocker := wd.add_unit(0, Tables.U_RIFLES, 8, 12)
	wd.order_wall_line(0, 4, 12, 13, 12)
	wd.step()
	var walls := wd.count_buildings(0, Tables.B_WALL, true)
	check_eq(walls, 9, "a ten-cell line skips the one cell a soldier stands on")
	check_eq(wd.s_money[0], 1000 - 9 * wd.bc_cost[Tables.B_WALL], "each placed section is paid for")
	check(wd.u_hp[blocker] > 0, "the soldier is unharmed")
	for i in 12:
		wd.step()
	check_eq(wd.count_buildings(0, Tables.B_WALL, false), 9, "walls go up in about a second")
	var diag := World.line_cells(0, 0, 3, 2)
	check_eq(diag.size(), 4, "a slanting line steps diagonally")
	wd.s_money[0] = 60
	wd.order_wall_line(0, 4, 14, 12, 14)
	wd.step()
	check_eq(wd.count_buildings(0, Tables.B_WALL, true), 11, "the line stops when the money runs out")


func test_wrecks_block_vehicles_for_a_while() -> void:
	# A one-cell gap in a line of rock: a wreck in it stops vehicles, not soldiers.
	var m := MapData.blank(32, 32)
	for y in 32:
		if y != 16:
			m.terrain[y * 32 + 16] = Tables.T_ROCK
	var wd := World.new(m, 2)
	var dead := wd.add_unit(1, Tables.U_TANK, 16, 16)
	wd._kill_unit(dead, 0, Tables.W_CANNON)
	var tank := wd.add_unit(0, Tables.U_TANK, 10, 16)
	var man := wd.add_unit(0, Tables.U_RIFLES, 10, 14)
	wd.order_move(0, PackedInt32Array([man]), 24, 14, false)
	for i in 110:
		wd.step()
	check(wd.u_x[man] > 16, "the soldier walks past it, x=%d" % wd.u_x[man])
	wd.order_move(0, PackedInt32Array([tank]), 24, 16, false)
	for i in 60:
		wd.step()
	check(wd.u_x[tank] < 16, "the tank cannot pass the wreck, x=%d" % wd.u_x[tank])
	check(wd.wreck_at(16, 16), "the wreck is still there")
	for i in 40:
		wd.step()
	check(not wd.wreck_at(16, 16), "after %d ticks it is gone" % Tables.WRECK_TICKS)
	wd.order_move(0, PackedInt32Array([tank]), 24, 16, false)
	for i in 120:
		wd.step()
	check(wd.u_x[tank] > 16, "and the tank drives through, x=%d" % wd.u_x[tank])


func test_building_over_own_walls_pays_half_of_them_back() -> void:
	var wd := _field()
	wd.add_building(0, Tables.B_HQ, 2, 2, true)
	for x in range(8, 14):
		wd.add_building(0, Tables.B_WALL, x, 9, true)
	wd.add_building(1, Tables.B_WALL, 8, 11, true)
	wd.s_money[0] = 1000
	check_eq(wd.place_error(0, Tables.B_POWER, 9, 8), "", "a power plant may go over two of your own wall sections")
	check_eq(wd.walls_under(0, Tables.B_POWER, 9, 8).size(), 2, "and they are the two under it")
	check(wd.place_error(0, Tables.B_POWER, 8, 10) != "", "but not over an enemy wall")
	check(wd.place_error(0, Tables.B_WALL, 10, 9) != "", "and a wall does not replace a wall")
	wd.order_build(0, Tables.B_POWER, 9, 8)
	wd.step()
	var refund := 2 * (wd.bc_cost[Tables.B_WALL] * Tables.WALL_UNDER_REFUND_PCT / 100)
	check_eq(wd.s_money[0], 1000 - wd.bc_cost[Tables.B_POWER] + refund, "paid the price less half the two walls")
	var ob := wd.occ_bld[9 * wd.w + 9]
	check(ob != 0 and wd.b_type[ob - 1] == Tables.B_POWER, "the plant stands where the walls were")
	check_eq(wd.b_type[wd.occ_bld[9 * wd.w + 8] - 1], Tables.B_WALL, "the rest of the line is still there")
	check_eq(wd.b_type[wd.occ_bld[9 * wd.w + 11] - 1], Tables.B_WALL, "on both sides")


func test_moving_a_building_costs_half_and_keeps_its_queue() -> void:
	var wd := _field()
	wd.add_building(0, Tables.B_HQ, 2, 2, true)
	wd.add_building(0, Tables.B_POWER, 6, 2, true)
	var bar := wd.add_building(0, Tables.B_BARRACKS, 6, 6, true)
	wd.add_unit(0, Tables.U_RIFLES, 9, 13)   # eyes on the new site: no building in the fog
	wd.s_money[0] = 2000
	wd.order_train(0, bar, Tables.U_RIFLES)
	wd.order_train(0, bar, Tables.U_ROCKETS)
	for i in 5:
		wd.step()
	check(wd.b_paid[bar] != 0, "the first soldier is under way")
	var before := wd.s_money[0]
	check(wd.relocate_error(0, bar, 10, 10) == "", "it may move: %s" % wd.relocate_error(0, bar, 10, 10))
	check(wd.relocate_error(0, 0, 12, 12) != "", "the High Command may not")
	wd.order_relocate(0, bar, 10, 10)
	wd.step()
	check_eq(wd.b_hp[bar] <= 0 or wd.b_x[bar] != 6, true, "the old barracks is gone")
	var nb := wd.occ_bld[10 * wd.w + 10] - 1
	check(nb >= 0 and wd.b_type[nb] == Tables.B_BARRACKS, "a barracks goes up at the new site")
	check_eq(wd.s_money[0], before - wd.bc_cost[Tables.B_BARRACKS] * Tables.MOVE_PCT / 100 + wd.uc_cost[Tables.U_RIFLES], "half the price, and the soldier under way paid back")
	check(wd.b_done[nb] == 0 and wd.b_prog[nb] >= wd.bc_time[Tables.B_BARRACKS] * Tables.MOVE_HEAD_PCT / 100, "it starts half built")
	check_eq(wd.b_queue[nb].size(), 2, "and keeps its queue")
	for i in wd.bc_time[Tables.B_BARRACKS] + 80:
		wd.step()
	check(wd.s_built[0] >= 1, "and trains from it once up")


func test_a_destroyed_building_can_be_rebuilt_from_its_ruin() -> void:
	var wd := _field()
	wd.add_building(0, Tables.B_HQ, 2, 2, true)
	var pp := wd.add_building(0, Tables.B_POWER, 8, 2, true)
	var wall := wd.add_building(0, Tables.B_WALL, 8, 8, true)
	wd._kill_building(pp, 1)
	wd._kill_building(wall, 1)
	check_eq(wd.ruins.size(), 1, "the plant leaves a ruin, the wall none")
	var id := wd.ruin_at(0, 9, 3)
	check(id >= 0, "the ruin covers its footprint")
	check_eq(wd.ruin_at(1, 9, 3), -1, "and is only the owner's")
	wd.s_money[0] = 1000
	wd.order_restore(0, id)
	wd.step()
	check_eq(wd.s_money[0], 1000 - wd.bc_cost[Tables.B_POWER] * Tables.RESTORE_PCT / 100, "rebuilt for 70%")
	var nb := wd.occ_bld[2 * wd.w + 8] - 1
	check(nb >= 0 and wd.b_type[nb] == Tables.B_POWER and wd.b_done[nb] == 0, "it goes up where it stood")
	check(wd.b_prog[nb] >= wd.bc_time[Tables.B_POWER] * Tables.RESTORE_HEAD_PCT / 100, "a third of the way along")
	check(wd.ruins.is_empty(), "and the ruin is used up")
	var pp2 := wd.add_building(0, Tables.B_POWER, 14, 2, true)
	wd._kill_building(pp2, 1)
	for i in Tables.RUIN_TICKS + 12:
		wd.step()
	check(wd.ruins.is_empty(), "a ruin left alone is gone after a while")


func test_opening_sends_only_stray_soldiers_until_the_player_builds() -> void:
	var wd := World.new(MapData.fortress(), 2)
	wd.setup_skirmish()
	wd.setup_fortress(1)
	wd.add_ai(1, 2)
	var ai: SkirmishAI = wd.ais[0]
	var vehicles_out := 0
	for i in 2400:
		wd.step()
		for m in ai.missions:
			for u: int in m["ids"]:
				if wd.u_hp[u] > 0 and wd.uc_kind[wd.u_cls[u]] == Tables.KIND_VEH:
					vehicles_out += 1
	check_eq(vehicles_out, 0, "no vehicle goes out while the player has built nothing")
	check_eq(ai.launched[SkirmishAI.M_MAIN] + ai.launched[SkirmishAI.M_RAID] + ai.launched[SkirmishAI.M_PROBE], 0, "and nothing but scouting")
	check(ai.launched[SkirmishAI.M_RECON] > 0, "a stray soldier does come looking")
	var hq := -1
	for b in wd.b_top:
		if wd.b_hp[b] > 0 and wd.b_side[b] == 0 and wd.b_type[b] == Tables.B_HQ:
			hq = b
	wd.add_building(0, Tables.B_POWER, wd.b_x[hq] + 4, wd.b_y[hq], true)
	for i in 6000:
		wd.step()
		if ai.launched[SkirmishAI.M_MAIN] + ai.launched[SkirmishAI.M_PROBE] + ai.launched[SkirmishAI.M_RAID] > 0:
			break
	check(ai.launched[SkirmishAI.M_MAIN] + ai.launched[SkirmishAI.M_PROBE] + ai.launched[SkirmishAI.M_RAID] > 0, "once the player has built, the real attacks begin")


func test_vehicle_speeds_are_set_against_foot_pace() -> void:
	var wd := World.new(MapData.blank(64, 64), 2)
	var want := {Tables.U_TANK: 0.98, Tables.U_IFV: 1.12, Tables.U_SCOUT: 1.54}
	var foot := wd.add_unit(0, Tables.U_RIFLES, 2, 2)
	var t_foot := 0
	for k in 50:
		t_foot += wd.unit_period(foot, 5, false)
	for cls: int in want:
		var u := wd.add_unit(0, cls, 2, 4 + cls)
		var t := 0
		for k in 50:
			t += wd.unit_period(u, 5, false)
		var ratio := float(t_foot) / float(t)
		check(absf(ratio - float(want[cls])) < 0.06, "%s moves at %.2fx foot pace (want %.2f)" % [Tables.UNITS[cls]["name"], ratio, want[cls]])
	var fastest := 0.0
	for cls in Tables.UNITS.size():
		fastest = maxf(fastest, 70.0 / float(wd.uc_period[cls]))
	check(fastest <= 1.54 + 0.01, "nothing is faster than 1.54x foot pace (%.2f)" % fastest)


func test_each_command_centre_allows_so_many_of_a_building() -> void:
	var wd := World.new(MapData.blank(48, 48), 2)
	wd.add_building(0, Tables.B_HQ, 4, 4, true)
	wd.s_money[0] = 20000
	check_eq(wd.building_cap(0, Tables.B_BARRACKS), 4, "one centre: four barracks")
	check_eq(wd.building_cap(0, Tables.B_WORKS), 2, "two factories")
	check_eq(wd.building_cap(0, Tables.B_BUNKER), 10, "ten bunkers")
	check_eq(wd.building_cap(0, Tables.B_TURRET), 6, "six anti-tank guns")
	check_eq(wd.building_cap(0, Tables.B_POWER), -1, "power plants have no limit")
	check_eq(wd.building_cap(0, Tables.B_WALL), -1, "nor walls")
	check_eq(wd.building_cap(0, Tables.B_TOWER), -1, "nor towers")
	for k in 4:
		wd.add_building(0, Tables.B_BARRACKS, 9 + k * 3, 4, true)
	check(wd.place_error(0, Tables.B_BARRACKS, 9, 9).begins_with("Limit reached"), "a fifth barracks is refused")
	check_eq(wd.building_cap(0, Tables.B_POST), 1, "one command post")
	wd.add_building(0, Tables.B_POST, 4, 10, true)
	check_eq(wd.building_cap(0, Tables.B_BARRACKS), 6, "a command post adds half: six barracks")
	check_eq(wd.building_cap(0, Tables.B_WORKS), 3, "three factories")
	check_eq(wd.building_cap(0, Tables.B_BUNKER), 15, "fifteen bunkers")
	check_eq(wd.building_cap(0, Tables.B_LAB), 1, "half a lab rounds down")
	check_eq(wd.place_error(0, Tables.B_BARRACKS, 9, 9), "", "so a fifth may go up")
	check_eq(wd.building_cap(0, Tables.B_POST), 1, "but not a second post")
	check(wd.place_error(0, Tables.B_POST, 20, 20).begins_with("Limit reached"), "a second post is refused")


func test_without_power_guns_stop_and_production_slows() -> void:
	var a := World.new(MapData.blank(32, 32), 2)
	var b := World.new(MapData.blank(32, 32), 2)
	var bars: Array[int] = []
	for wd: World in [a, b]:
		wd.add_building(0, Tables.B_HQ, 4, 4, true)
		bars.append(wd.add_building(0, Tables.B_BARRACKS, 9, 4, true))
		wd.s_money[0] = 5000
		wd.step()
	# One world has its barracks powered, the other not.
	b.b_powered[bars[1]] = 0
	b._power_dirty = false
	a.order_train(0, bars[0], Tables.U_RIFLES)
	b.order_train(0, bars[1], Tables.U_RIFLES)
	for i in 20:
		a.step()
		b.b_powered[bars[1]] = 0
		b._power_dirty = false
		b.step()
	check(a.b_work[bars[0]] > 0, "the powered barracks works")
	check(b.b_work[bars[1]] > 0, "the unpowered one still works")
	check(b.b_work[bars[1]] * 2 <= a.b_work[bars[0]] + 2, "at half the speed (%d vs %d)" % [b.b_work[bars[1]], a.b_work[bars[0]]])


func test_hardware_upgrades_cost_more_the_more_they_reequip() -> void:
	var wd := World.new(MapData.blank(48, 48), 2)
	wd.add_building(0, Tables.B_HQ, 4, 4, true)
	var walls := Tables.res("walls")
	var vests := Tables.res("vests")
	var contracts := Tables.res("contracts")
	check_eq(wd.research_cost(0, walls), 250 - Tables.SCALED_DISCOUNT, "no walls: list price less the discount")
	for x in range(10, 20):
		wd.add_building(0, Tables.B_WALL, x, 20, true)
	check_eq(wd.research_cost(0, walls), 150 + 10 * Tables.WALL_SURCHARGE / 2, "each wall adds half its surcharge")
	check_eq(wd.price_building(0, Tables.B_WALL), 25, "walls at list price before")
	wd.grant_research(0, walls)
	check_eq(wd.price_building(0, Tables.B_WALL), 25 + Tables.WALL_SURCHARGE, "and dearer after")
	var base := wd.research_cost(0, vests)
	for k in 4:
		wd.add_unit(0, Tables.U_TANK, 30 + k, 30)  # vehicles: not re-equipped by body armour
	check_eq(wd.research_cost(0, vests), base, "tanks do not change an infantry upgrade")
	for k in 10:
		wd.add_unit(0, Tables.U_ROCKETS, 30 + k % 5, 34 + k / 5)
	check_eq(wd.research_cost(0, vests), base + 10 * wd.surcharge(Tables.U_ROCKETS) / 2, "ten rocket soldiers add half their surcharge each")
	var rocket := wd.price_unit(0, Tables.U_ROCKETS)
	wd.grant_research(0, vests)
	check_eq(wd.price_unit(0, Tables.U_ROCKETS), rocket + wd.surcharge(Tables.U_ROCKETS), "new rocket soldiers cost a little more")
	check_eq(wd.research_cost(0, contracts), int(Tables.RESEARCH[contracts]["cost"]), "a standard upgrade keeps its price")


func test_a_cancel_refunds_what_was_paid() -> void:
	var wd := World.new(MapData.blank(32, 32), 2)
	wd.add_building(0, Tables.B_HQ, 4, 4, true)
	var bar := wd.add_building(0, Tables.B_BARRACKS, 9, 4, true)
	wd.s_money[0] = 1000
	wd.step()
	wd.order_train(0, bar, Tables.U_RIFLES)
	wd.step()
	wd.step()
	var after_pay := wd.s_money[0]
	# The price rises while the soldier is in training; a cancel still pays back what was paid.
	wd.grant_research(0, Tables.res("vests"))
	wd.order_cancel(0, bar, Tables.U_RIFLES)
	wd.step()
	check_eq(wd.s_money[0], after_pay + 22, "refund is the price paid, not today's")


func test_easier_opponents_train_units_more_slowly() -> void:
	check_eq(int(Tables.AI_LEVELS[0]["production"]), 50, "Recruit: half speed")
	check_eq(int(Tables.AI_LEVELS[1]["production"]), 75, "Normal: three quarters")
	check_eq(int(Tables.AI_LEVELS[2]["production"]), 100, "Veteran: full speed")
	var works: Array[int] = []
	var worlds: Array[World] = []
	for pct: int in [100, 50]:
		var wd := World.new(MapData.blank(32, 32), 2)
		wd.add_building(1, Tables.B_HQ, 20, 20, true)
		works.append(wd.add_building(1, Tables.B_WORKS, 14, 20, true))
		wd.s_money[1] = 5000
		wd.s_prod_pct[1] = pct
		wd.step()
		wd.order_train(1, works[works.size() - 1], Tables.U_TANK)  # long enough not to finish
		worlds.append(wd)
	for i in 40:
		worlds[0].step()
		worlds[1].step()
	var full := worlds[0].b_work[works[0]]
	var half := worlds[1].b_work[works[1]]
	check(half * 2 >= full - 2 and half * 2 <= full + 2, "half the pace gives half the work (%d vs %d)" % [half, full])


func test_idle_friends_make_way_in_a_narrow_gap() -> void:
	var m := MapData.blank(48, 48)
	for y in range(22, 25):
		for x in 48:
			if x != 24:
				m.terrain[y * 48 + x] = Tables.T_ROCK
	var wd := World.new(m, 2)
	# Soldiers left standing in the one-cell gap by an earlier order.
	for p: Vector2i in [Vector2i(24, 23), Vector2i(24, 23), Vector2i(24, 22)]:
		wd.add_unit(0, Tables.U_RIFLES, p.x, p.y)
	var ids: PackedInt32Array = []
	for k in 24:
		ids.append(wd.add_unit(0, Tables.U_RIFLES, 14 + k % 12, 34 + k / 12))
	for k in 4:
		ids.append(wd.add_unit(0, Tables.U_IFV, 16 + k * 4, 39))
	wd.order_move(0, ids, 24, 7, false)
	for t in 1500:
		wd.step()
	var there := 0
	for i in ids:
		if absi(wd.u_x[i] - 24) <= 6 and absi(wd.u_y[i] - 7) <= 6:
			there += 1
	check_eq(there, ids.size(), "everyone gets through the gap the idle soldiers were blocking")


func test_a_target_across_water_does_not_hold_up_an_attack_move() -> void:
	var m := MapData.blank(48, 32)
	for x in 48:
		for y in range(14, 18):
			m.terrain[y * 48 + x] = Tables.T_WATER
	var wd := World.new(m, 2)
	# An enemy on the far bank, in sight but out of reach and out of range.
	var foe := wd.add_unit(1, Tables.U_RIFLES, 10, 12)
	wd.u_hp[foe] = 1000000
	wd.s_dmg_pct[1] = 0
	var me := wd.add_unit(0, Tables.U_RIFLES, 8, 20)
	wd.u_hp[me] = 1000000
	var ids: PackedInt32Array = [me]
	wd.order_move(0, ids, 40, 22, true)
	for t in 900:
		wd.step()
	check(absi(wd.u_x[me] - 40) <= 2 and absi(wd.u_y[me] - 22) <= 2, "it lets the unreachable enemy go and carries on (at %d,%d)" % [wd.u_x[me], wd.u_y[me]])


func test_an_unreachable_goal_brings_units_as_close_as_they_can_get() -> void:
	var m := MapData.blank(40, 40)
	for x in 40:
		for y in range(18, 22):
			m.terrain[y * 40 + x] = Tables.T_WATER
	var wd := World.new(m, 2)
	var ids: PackedInt32Array = []
	for k in 8:
		ids.append(wd.add_unit(0, Tables.U_RIFLES, 6 + k, 34))
	ids.append(wd.add_unit(0, Tables.U_TANK, 10, 37))
	# The far bank: no bridge, no ford.
	wd.order_move(0, ids, 30, 10, false)
	for t in 900:
		wd.step()
	for i in ids:
		check(wd.u_y[i] >= 22 and wd.u_y[i] <= 26, "unit %d waits on the near bank (y %d)" % [i, wd.u_y[i]])
		check(absi(wd.u_x[i] - 30) <= 6, "opposite the goal (x %d)" % wd.u_x[i])
		check_eq(wd.u_order[i], World.O_IDLE, "and has stopped there")


func test_an_attack_order_goes_on_when_its_target_is_lost() -> void:
	var m := MapData.blank(48, 48)
	for y in range(22, 25):
		for x in 48:
			if x < 23 or x > 25:
				m.terrain[y * 48 + x] = Tables.T_ROCK
	var wd := World.new(m, 2)
	var foes: PackedInt32Array = []
	for k in 6:
		foes.append(wd.add_unit(1, Tables.U_RIFLES, 21 + k, 10))
	var ids: PackedInt32Array = []
	for k in 30:
		ids.append(wd.add_unit(0, Tables.U_RIFLES, 10 + k % 15, 36 + k / 15))
	# The target is out of sight of everyone: it is lost at once.
	wd.order_attack(0, ids, foes[2])
	for t in 1200:
		wd.step()
	var idle_behind := 0
	for i in ids:
		if wd.u_hp[i] > 0 and wd.u_y[i] >= 22 and wd.u_order[i] == World.O_IDLE:
			idle_behind += 1
	var left := 0
	for f in foes:
		if wd.u_hp[f] > 0:
			left += 1
	check_eq(idle_behind, 0, "nobody stops behind the gap when the target is lost")
	check_eq(left, 0, "they go on to where it was and win the fight there")


func test_an_area_attack_clears_the_area_and_holds_it() -> void:
	var wd := World.new(MapData.blank(56, 56), 2)
	var inside: Array[int] = []
	for k in 5:
		inside.append(wd.add_unit(1, Tables.U_RIFLES, 25 + k, 13))
	wd.add_building(1, Tables.B_HQ, 44, 4, true)
	var plant := wd.add_building(1, Tables.B_POWER, 30, 11, true)
	var outside := wd.add_unit(1, Tables.U_RIFLES, 48, 20)
	var ids: PackedInt32Array = []
	for k in 12:
		ids.append(wd.add_unit(0, Tables.U_RIFLES if k % 2 == 0 else Tables.U_ROCKETS, 18 + k % 6, 44 + k / 6))
	wd.step()
	wd.order_move(0, ids, 28, 13, true, 3)
	var rifles_on_buildings := 0
	for t in 2400:
		wd.step()
		for i in ids:
			if wd.u_hp[i] > 0 and wd.u_cls[i] == Tables.U_RIFLES and wd.u_target[i] >= World.BLD_REF:
				rifles_on_buildings += 1
	var left := 0
	for e in inside:
		if wd.u_hp[e] > 0:
			left += 1
	check_eq(left, 0, "every enemy in the area is beaten")
	check(wd.b_hp[plant] <= 0, "and the building in it destroyed")
	check(wd.u_hp[outside] > 0, "the enemy outside the area is left alone")
	for i in ids:
		if wd.u_hp[i] > 0:
			check_eq(wd.u_order[i], World.O_IDLE, "unit %d holds the cleared area" % i)
			break


func test_short_of_power_building_sites_wait() -> void:
	var wd := World.new(MapData.blank(32, 32), 2)
	wd.add_building(0, Tables.B_HQ, 4, 4, true)          # supplies 2
	wd.add_building(0, Tables.B_BARRACKS, 9, 4, true)    # uses 1
	var works := wd.add_building(0, Tables.B_WORKS, 13, 4, false)  # will use 2: 3 asked for, 2 made
	var plant := wd.add_building(0, Tables.B_POWER, 18, 4, false)
	for i in 30:
		wd.step()
	check_eq(wd.b_prog[works], 0, "a site that will need power does not go up while power is short")
	check(wd.waits_for_power(works), "and says it is waiting for power")
	check(wd.b_prog[plant] > 0, "a power plant still goes up")
	for i in Tables.BUILDINGS[Tables.B_POWER]["time"] + 5:
		wd.step()
	check(wd.b_done[plant] != 0, "the plant is finished")
	for i in 10:
		wd.step()
	check(not wd.waits_for_power(works), "with its power the site goes on")
	check(wd.b_prog[works] > 0, "and is building")


func test_no_building_in_the_fog_or_near_the_enemy() -> void:
	var wd := _field()
	wd.add_building(0, Tables.B_HQ, 2, 2, true)
	wd.s_money[0] = 5000
	for i in 3:
		wd.step()
	check(wd.place_error(0, Tables.B_POWER, 12, 3).begins_with("Out of sight"), "ground in the fog cannot be built on")
	var eye := wd.add_unit(0, Tables.U_RIFLES, 12, 6)
	for i in 3:
		wd.step()
	check_eq(wd.place_error(0, Tables.B_POWER, 12, 3), "", "with eyes on it, it can")
	var foe := wd.add_unit(1, Tables.U_RIFLES, 16, 4)
	for i in 3:
		wd.step()
	check(wd.place_error(0, Tables.B_POWER, 12, 3).begins_with("Enemy nearby"), "but not with an enemy in sight close by")
	var site := wd.add_building(0, Tables.B_POWER, 11, 0, false)
	var at := wd.b_prog[site]
	for i in 6:
		wd.step()
	check(wd.site_paused(site) and wd.b_prog[site] == at, "a site already going up waits while the enemy is near")
	wd.u_hp[foe] = 0
	for i in 6:
		wd.step()
	check(not wd.site_paused(site) and wd.b_prog[site] > at, "and goes on once it is gone")
	check(wd.u_hp[eye] > 0, "the lookout is still there")


func test_a_building_site_takes_half_as_much_damage_again() -> void:
	var wd := _field()
	var done := wd.add_building(0, Tables.B_POWER, 4, 4, true)
	var site := wd.add_building(0, Tables.B_POWER, 10, 4, false)
	wd.b_hp[site] = wd.b_hp[done]
	var before := wd.b_hp[done]
	wd._hurt(World.BLD_REF + done, Tables.W_CANNON, 100, 1, -1, 0)
	wd._hurt(World.BLD_REF + site, Tables.W_CANNON, 100, 1, -1, 0)
	var on_done := before - wd.b_hp[done]
	var on_site := before - wd.b_hp[site]
	check(on_done > 0, "a shell hurts a finished building")
	check_eq(on_site, on_done * 3 / 2, "and half as much again a building site")


## Steps until every unit stands idle (or the ticks run out); returns the
## tick each one came to rest.
func _settle(wd: World, ids: PackedInt32Array, ticks: int) -> Dictionary:
	var rest := {}
	for k in ticks:
		wd.step()
		for i in ids:
			if not rest.has(i) and wd.u_order[i] == World.O_IDLE and wd.u_move_t[i] == 0:
				rest[i] = wd.tick
		if rest.size() == ids.size():
			break
	return rest


## A clump standing close round (gx, gy): units put down far apart and
## called in to the point, the usual way.
func _packed(wd: World, rifles: int, tanks: int, gx: int, gy: int) -> PackedInt32Array:
	var ring: Array[Vector2i] = [Vector2i(-9, -9), Vector2i(-4, -9), Vector2i(1, -9), Vector2i(6, -9), Vector2i(9, -4), Vector2i(9, 1),
		Vector2i(9, 6), Vector2i(4, 9), Vector2i(-1, 9), Vector2i(-6, 9), Vector2i(-9, 4), Vector2i(-9, -1)]
	var ids: PackedInt32Array = []
	for k in rifles + tanks:
		ids.append(wd.add_unit(0, Tables.U_RIFLES if k < rifles else Tables.U_TANK, gx + ring[k].x, gy + ring[k].y))
	wd.order_move(0, ids, gx, gy, false)
	check_eq(_settle(wd, ids, 600).size(), ids.size(), "the clump gathers")
	# The bundle proper: a unit left standing apart from the rest (it does
	# happen) is no part of it, and is taken away.
	var at := {}
	for i in ids:
		at[Vector2i(wd.u_x[i], wd.u_y[i])] = true
	var bundle: PackedInt32Array = []
	for i in ids:
		var touching := 0
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				if at.has(Vector2i(wd.u_x[i] + dx, wd.u_y[i] + dy)):
					touching += 1
		var shared := 0
		for j in ids:
			if j != i and wd.u_x[j] == wd.u_x[i] and wd.u_y[j] == wd.u_y[i]:
				shared += 1
		if touching > 1 or shared > 0:
			bundle.append(i)
		else:
			wd._kill_unit(i, -1, -1)
	check(bundle.size() >= ids.size() - 2, "nearly all of it stands packed")
	return bundle


## The middle of the units' bounding box, as an order aims a body.
func _middle(wd: World, ids: PackedInt32Array) -> Vector2i:
	var x0 := 999
	var x1 := -1
	var y0 := 999
	var y1 := -1
	for i in ids:
		x0 = mini(x0, wd.u_x[i])
		x1 = maxi(x1, wd.u_x[i])
		y0 = mini(y0, wd.u_y[i])
		y1 = maxi(y1, wd.u_y[i])
	return Vector2i((x0 + x1) / 2, (y0 + y1) / 2)


func test_a_gathered_group_marches_as_one() -> void:
	var wd := World.new(MapData.blank(64, 64), 2)
	var ids := _packed(wd, 10, 2, 14, 14)
	var from := {}
	for i in ids:
		from[i] = Vector3i(wd.u_x[i], wd.u_y[i], wd.u_slot[i])
	var shift := Vector2i(40, 22) - _middle(wd, ids)
	wd.order_move(0, ids, 40, 22, false)
	wd.step()
	var off := 0
	for i in ids:
		if wd.u_move_t[i] > 0:
			off += 1
	check_eq(off, ids.size(), "everyone steps off in the same tick")
	# Part of the way there the shape is the one it set out in.
	for k in 60:
		wd.step()
	var ragged := 0
	var lead: Vector2i = Vector2i(wd.u_x[ids[0]], wd.u_y[ids[0]]) - Vector2i(from[ids[0]].x, from[ids[0]].y)
	for i in ids:
		var gone := Vector2i(wd.u_x[i], wd.u_y[i]) - Vector2i(from[i].x, from[i].y)
		if gone != lead:
			ragged += 1
	check_eq(ragged, 0, "on the way every unit has come exactly as far as the rest")
	var rest := _settle(wd, ids, 900)
	check_eq(rest.size(), ids.size(), "the march arrives")
	var first := 1 << 30
	var last := 0
	var moved := 0
	for i in ids:
		first = mini(first, int(rest.get(i, 0)))
		last = maxi(last, int(rest.get(i, 0)))
		if wd.u_x[i] == from[i].x + shift.x and wd.u_y[i] == from[i].y + shift.y and wd.u_slot[i] == from[i].z:
			moved += 1
	check_eq(moved, ids.size(), "each unit stands where it stood in the group, the group moved whole")
	check_eq(last, first, "tanks and soldiers alike arrive in the same tick")
	# A second order to the place they stand on moves no one.
	wd.order_move(0, ids, 40, 22, false)
	_settle(wd, ids, 5)
	var same := 0
	for i in ids:
		if wd.u_x[i] == from[i].x + shift.x and wd.u_y[i] == from[i].y + shift.y:
			same += 1
	check_eq(same, ids.size(), "ordered to where it stands, the group stays put")


func test_a_march_goes_round_what_bars_part_of_it() -> void:
	var wd := World.new(MapData.blank(64, 64), 2)
	var ids := _packed(wd, 12, 0, 14, 14)
	var from := {}
	for i in ids:
		from[i] = Vector2i(wd.u_x[i], wd.u_y[i])
	var mid := _middle(wd, ids)
	# A building square in the way of the middle of the group.
	wd.add_building(0, Tables.B_WORKS, 24, mid.y - 1, true)
	var shift := Vector2i(40, 14) - mid
	wd.order_move(0, ids, 40, 14, false)
	check_eq(_settle(wd, ids, 1200).size(), ids.size(), "everyone arrives all the same")
	var exact := 0
	for i in ids:
		var want: Vector2i = from[i] + shift
		if Vector2i(wd.u_x[i], wd.u_y[i]) == want:
			exact += 1
		check(maxi(absi(wd.u_x[i] - want.x), absi(wd.u_y[i] - want.y)) <= 2, "a unit that went round still ends by its place")
	check(exact >= ids.size() - 2, "the group keeps its shape past the building, %d of %d in place" % [exact, ids.size()])


func test_each_clump_of_a_selection_moves_as_a_body() -> void:
	var wd := World.new(MapData.blank(64, 64), 2)
	var a := _packed(wd, 8, 0, 12, 12)
	var b := _packed(wd, 5, 1, 12, 46)
	var lone := wd.add_unit(0, Tables.U_RIFLES, 52, 6)
	var all: PackedInt32Array = []
	all.append_array(a)
	all.append_array(b)
	all.append(lone)
	var from := {}
	for i in all:
		from[i] = Vector2i(wd.u_x[i], wd.u_y[i])
	wd.order_move(0, all, 44, 30, false)
	# On the way each clump is a body of its own, whole.
	for k in 80:
		wd.step()
	var marches := {}
	for clump: PackedInt32Array in [a, b]:
		var lead: Vector2i = Vector2i(wd.u_x[clump[0]], wd.u_y[clump[0]]) - from[clump[0]]
		var whole := 0
		for i in clump:
			if Vector2i(wd.u_x[i], wd.u_y[i]) - from[i] == lead and wd.u_march[i] != 0:
				whole += 1
		check_eq(whole, clump.size(), "a clump far from the other marches whole")
		marches[wd.u_march[clump[0]]] = true
	check_eq(marches.size(), 2, "as two marches, one for each clump")
	check_eq(_settle(wd, all, 1500).size(), all.size(), "everyone arrives")
	# At the end of its march each closes up: one close group round the point.
	var st := _standing(wd, all)
	check_eq(int(st[2]), 0, "the clumps end joined, no one apart")
	check(int(st[0]) <= int(st[1]) + 1, "in the cells the whole group needs: %d for %d" % [st[0], st[1]])
	for i in all:
		check(maxi(absi(wd.u_x[i] - 44), absi(wd.u_y[i] - 30)) <= 3, "everyone ends close round the point")
	var inf_cells := {}
	var veh_cells := {}
	for i in all:
		var c := wd.u_y[i] * wd.w + wd.u_x[i]
		if wd.uc_kind[wd.u_cls[i]] == Tables.KIND_INF:
			inf_cells[c] = int(inf_cells.get(c, 0)) + 1
		else:
			veh_cells[c] = int(veh_cells.get(c, 0)) + 1
	for c: int in inf_cells:
		check(int(inf_cells[c]) <= World.INF_SLOTS and not veh_cells.has(c), "no cell holds more than it may")
	for c: int in veh_cells:
		check_eq(int(veh_cells[c]), 1, "a vehicle has its cell to itself")


func test_a_body_on_the_move_takes_a_new_order_as_one() -> void:
	var wd := World.new(MapData.blank(64, 64), 2)
	var ids := _packed(wd, 9, 2, 14, 14)
	var from := {}
	for i in ids:
		from[i] = Vector2i(wd.u_x[i], wd.u_y[i])
	wd.order_move(0, ids, 46, 14, false)
	for k in 23:
		wd.step()
	var mid_step := 0
	for i in ids:
		if wd.u_move_t[i] > 0:
			mid_step += 1
	check(mid_step > 0, "the new order comes while they are stepping")
	wd.order_move(0, ids, 30, 44, false)
	var rest := _settle(wd, ids, 1200)
	check_eq(rest.size(), ids.size(), "the body arrives")
	var lead: Vector2i = Vector2i(wd.u_x[ids[0]], wd.u_y[ids[0]]) - from[ids[0]]
	var whole := 0
	var first := 1 << 30
	var last := 0
	for i in ids:
		if Vector2i(wd.u_x[i], wd.u_y[i]) - from[i] == lead:
			whole += 1
		first = mini(first, int(rest.get(i, 0)))
		last = maxi(last, int(rest.get(i, 0)))
	check_eq(whole, ids.size(), "turned in mid-march, it keeps its shape")
	check_eq(last, first, "and still arrives in one tick")
	check_eq(_middle(wd, ids), Vector2i(30, 44), "at the new point")


## Three tanks in a one-cell cutting, sent to attack a bunker at its end;
## returns [world, the tanks front to back, the bunker].
func _cutting(front_hp_pct: int) -> Array:
	var m := MapData.blank(48, 32)
	for x in 48:
		for y in 32:
			if y != 16:
				m.terrain[y * 48 + x] = Tables.T_ROCK
	var wd := World.new(m, 2)
	var bunker := wd.add_building(1, Tables.B_HQ, 40, 15, true)
	var tanks: PackedInt32Array = []
	for k in 3:
		tanks.append(wd.add_unit(0, Tables.U_TANK, 12 - k, 16))
	wd.u_hp[tanks[0]] = wd.uc_hp[Tables.U_TANK] * front_hp_pct / 100
	wd.order_move(0, tanks, 39, 16, true)
	return [wd, tanks, bunker]


func test_in_a_fight_the_healthy_front_steps_up_so_the_rear_can_fire() -> void:
	var made := _cutting(100)
	var wd: World = made[0]
	var tanks: PackedInt32Array = made[1]
	var rng := wd.unit_range(tanks[0])
	var first_stop := -1
	wd.step()
	var sent := wd.u_dx[tanks[0]]
	for t in 600:
		wd.step()
		if first_stop < 0 and wd.u_target[tanks[0]] != -1 and wd.u_move_t[tanks[0]] == 0:
			first_stop = wd.u_x[tanks[0]]
	check(first_stop > 0, "the front tank finds the building and stops to fire")
	var stepped := wd.u_x[tanks[0]] - first_stop
	check(stepped >= 1 and stepped <= World.PRESS_CELLS, "the front tank steps up a cell or two for those behind (%d)" % stepped)
	check(wd.u_x[tanks[1]] > first_stop - 1, "and the second comes up into the room it left")
	check_eq(wd.u_order[tanks[0]], World.O_AMOVE, "its order stands: it still means to go where it was sent")
	check_eq(wd.u_dx[tanks[0]], sent, "to the same place")
	# A front tank that is badly hurt stays where it is.
	var hurt := _cutting(50)
	var wd2: World = hurt[0]
	var tanks2: PackedInt32Array = hurt[1]
	wd2.b_hp[int(hurt[2])] = 100000
	var stop2 := -1
	for t in 300:
		wd2.step()
		if stop2 < 0 and wd2.u_target[tanks2[0]] != -1 and wd2.u_move_t[tanks2[0]] == 0:
			stop2 = wd2.u_x[tanks2[0]]
	if wd2.u_hp[tanks2[0]] > 0:
		check_eq(wd2.u_x[tanks2[0]], stop2, "a hurt tank holds its ground")


func test_a_scattered_selection_gathers_before_it_marches() -> void:
	var wd := World.new(MapData.blank(64, 64), 2)
	var ids: PackedInt32Array = []
	for k in 10:
		ids.append(wd.add_unit(0, Tables.U_RIFLES, 4 + k * 6, 6 + (k % 3) * 9))
	# Two of the twelve happen to stand together; the rest are far apart.
	ids.append(wd.add_unit(0, Tables.U_RIFLES, 30, 40))
	ids.append(wd.add_unit(0, Tables.U_RIFLES, 31, 40))
	wd.order_move(0, ids, 30, 30, false)
	wd.step()
	var marching := 0
	for i in ids:
		if wd.u_march[i] != 0:
			marching += 1
	check_eq(marching, 0, "mostly scattered: no one marches, each makes its own way")
	check_eq(_settle(wd, ids, 900).size(), ids.size(), "they come together at the point")
	wd.order_move(0, ids, 44, 40, false)
	wd.step()
	marching = 0
	for i in ids:
		if wd.u_march[i] != 0:
			marching += 1
	check_eq(marching, ids.size(), "packed now, the next order is a march")


func test_a_file_of_units_is_not_a_packed_bundle() -> void:
	for diagonal: bool in [false, true]:
		var wd := World.new(MapData.blank(64, 64), 2)
		var ids: PackedInt32Array = []
		for k in 9:
			ids.append(wd.add_unit(0, Tables.U_RIFLES, 10 + k, 12 + (k if diagonal else 0)))
		wd.order_move(0, ids, 40, 30, false)
		wd.step()
		var marching := 0
		for i in ids:
			if wd.u_march[i] != 0:
				marching += 1
		check_eq(marching, 0, "units in one straight line do not march as a body")


func test_units_standing_a_cell_apart_do_not_march() -> void:
	var wd := World.new(MapData.blank(64, 64), 2)
	var ids: PackedInt32Array = []
	# A rectangle of soldiers with a gap between each and the next.
	for k in 12:
		ids.append(wd.add_unit(0, Tables.U_RIFLES, 10 + (k % 4) * 2, 12 + (k / 4) * 2))
	wd.order_move(0, ids, 40, 30, false)
	wd.step()
	var marching := 0
	for i in ids:
		if wd.u_march[i] != 0:
			marching += 1
	check_eq(marching, 0, "a spaced rectangle is not packed: each makes its own way")


## How a group stands: [cells it takes up, the cells it needs standing
## close, units not joined (cell touching cell) to its largest body].
func _standing(wd: World, ids: PackedInt32Array) -> Array:
	var cells := {}
	var inf := 0
	var veh := 0
	for i in ids:
		var c := Vector2i(wd.u_x[i], wd.u_y[i])
		cells[c] = int(cells.get(c, 0)) + 1
		if wd.uc_kind[wd.u_cls[i]] == Tables.KIND_INF:
			inf += 1
		else:
			veh += 1
	var seen := {}
	var biggest := 0
	for c: Vector2i in cells:
		if seen.has(c):
			continue
		var n := 0
		var stack: Array[Vector2i] = [c]
		seen[c] = true
		while not stack.is_empty():
			var q: Vector2i = stack.pop_back()
			n += int(cells[q])
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var r := q + Vector2i(dx, dy)
					if cells.has(r) and not seen.has(r):
						seen[r] = true
						stack.append(r)
		biggest = maxi(biggest, n)
	return [cells.size(), (inf + World.INF_SLOTS - 1) / World.INF_SLOTS + veh, ids.size() - biggest]


func test_a_group_called_to_a_point_packs_close() -> void:
	# Soldiers from a spaced block far off; a mixed group from a long column;
	# a mixed group from all round the point.
	for layout in 3:
		var wd := World.new(MapData.blank(64, 64), 2)
		var ids: PackedInt32Array = []
		var goal := Vector2i(40, 36)
		match layout:
			0:
				for k in 30:
					ids.append(wd.add_unit(0, Tables.U_RIFLES if k % 3 != 0 else Tables.U_ROCKETS, 6 + (k % 6) * 2, 6 + (k / 6) * 2))
			1:
				for k in 24:
					ids.append(wd.add_unit(0, [Tables.U_RIFLES, Tables.U_ROCKETS, Tables.U_TANK, Tables.U_IFV][k % 4], 4 + k * 2, 8))
				goal = Vector2i(30, 40)
			2:
				for k in 20:
					var a := TAU * float(k) / 20.0
					ids.append(wd.add_unit(0, [Tables.U_RIFLES, Tables.U_TANK, Tables.U_RIFLES, Tables.U_SCOUT, Tables.U_MARKSMEN][k % 5],
						32 + int(round(cos(a) * 16.0)), 32 + int(round(sin(a) * 16.0))))
				goal = Vector2i(32, 32)
		wd.order_move(0, ids, goal.x, goal.y, false)
		check_eq(_settle(wd, ids, 1500).size(), ids.size(), "everyone comes to rest (layout %d)" % layout)
		var st := _standing(wd, ids)
		check(int(st[0]) <= int(st[1]) + 1, "the group stands in the cells it needs and no more: %d for %d (layout %d)" % [st[0], st[1], layout])
		check_eq(int(st[2]), 0, "no one is left standing apart from the rest (layout %d)" % layout)
		var far := 0
		for i in ids:
			far = maxi(far, maxi(absi(wd.u_x[i] - goal.x), absi(wd.u_y[i] - goal.y)))
		check(far <= 3, "round the point, not off to one side of it (farthest %d, layout %d)" % [far, layout])


func test_a_unit_sent_to_a_standing_group_joins_it_at_its_edge() -> void:
	var wd := World.new(MapData.blank(64, 64), 2)
	var ids := _packed(wd, 8, 2, 30, 30)
	var late: PackedInt32Array = [wd.add_unit(0, Tables.U_TANK, 8, 30), wd.add_unit(0, Tables.U_RIFLES, 50, 12), wd.add_unit(0, Tables.U_RIFLES, 30, 54)]
	for i in late:
		var one: PackedInt32Array = [i]
		wd.order_move(0, one, 30, 30, false)
	check_eq(_settle(wd, late, 900).size(), late.size(), "the late ones arrive")
	var all: PackedInt32Array = []
	all.append_array(ids)
	all.append_array(late)
	var st := _standing(wd, all)
	check_eq(int(st[2]), 0, "and stand joined to the group, not short of it")
	check(int(st[0]) <= int(st[1]) + 1, "taking no more room than they need: %d cells for %d" % [st[0], st[1]])


func test_units_ordered_one_by_one_never_claim_the_same_place() -> void:
	var wd := World.new(MapData.blank(64, 64), 2)
	var ids: PackedInt32Array = []
	for k in 18:
		var a := TAU * float(k) / 18.0
		ids.append(wd.add_unit(0, Tables.U_TANK if k % 9 < 5 else Tables.U_RIFLES, 32 + int(round(cos(a) * 18.0)), 32 + int(round(sin(a) * 18.0))))
	# Each gets an order of its own, to the same point.
	for i in ids:
		var one: PackedInt32Array = [i]
		wd.order_move(0, one, 32, 32, false)
	wd.step()
	var veh := {}
	var inf := {}
	for i in ids:
		var c := wd.u_dy[i] * wd.w + wd.u_dx[i]
		if wd.uc_kind[wd.u_cls[i]] == Tables.KIND_INF:
			inf[c] = int(inf.get(c, 0)) + 1
		else:
			veh[c] = int(veh.get(c, 0)) + 1
	for c: int in veh:
		check(int(veh[c]) == 1 and not inf.has(c), "no vehicle is sent to a place another unit is bound for")
	for c: int in inf:
		check(int(inf[c]) <= World.INF_SLOTS, "no cell is promised to more soldiers than it holds")
	check_eq(_settle(wd, ids, 1500).size(), ids.size(), "everyone comes to rest")
	var st := _standing(wd, ids)
	check_eq(int(st[2]), 0, "as one close group")
	check(int(st[0]) <= int(st[1]) + 1, "in the cells they need: %d for %d" % [st[0], st[1]])
