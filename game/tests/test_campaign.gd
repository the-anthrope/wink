extends TestCase
## Campaign tests: every level builds and runs, the tech of a level is
## locked as the level says, research unlocks units, the scripts advance,
## and progress and scoring behave.


func _hq_count(wd: World, side: int) -> int:
	return wd.count_buildings(side, Tables.B_HQ, true)


func test_every_level_builds_and_runs() -> void:
	for lv: Dictionary in Campaign.LEVELS:
		var id := String(lv["id"])
		var problems := PackedStringArray()
		var wd := Mission.create_world(id, 1, 0, problems)
		check(wd != null, "%s: world built" % id)
		if wd == null:
			continue
		check(problems.is_empty(), "%s: map placed cleanly: %s" % [id, "; ".join(problems)])
		if String(lv["player_life"]) == "hq":
			check(_hq_count(wd, 0) >= 1, "%s: player has a High Command" % id)
		else:
			check(wd.s_units[0] > 0, "%s: player starts with forces" % id)
		for i in 900:
			wd.step()
		check(wd.mission.objectives.size() > 0 or wd.mission.hint() != "", "%s: the script set objectives or a hint" % id)
		check(wd.winner_team < 0 or id == "t1", "%s: not decided in the first 90 s (winner %d)" % [id, wd.winner_team])


func test_level_locks_what_it_does_not_offer() -> void:
	var wd := Mission.create_world("t2", 1, 0)
	check(wd.building_allowed(0, Tables.B_POWER), "t2 offers power")
	check(not wd.building_allowed(0, Tables.B_WORKS), "t2 hides the factory")
	check(not wd.building_allowed(0, Tables.B_LAB), "t2 hides the lab")
	check(not wd.unit_allowed(0, Tables.U_TANK), "t2 hides tanks")
	var hq := -1
	for b in wd.b_top:
		if wd.b_hp[b] > 0 and wd.b_side[b] == 0 and wd.b_type[b] == Tables.B_HQ:
			hq = b
	check(hq >= 0, "t2 has a High Command")
	check_eq(wd.place_error(0, Tables.B_WORKS, wd.b_x[hq] + 5, wd.b_y[hq]), "Not available in this operation", "a hidden building cannot be placed")
	var m7 := Mission.create_world("m7", 1, 0)
	check(m7.building_allowed(0, Tables.B_WORKS) and m7.building_allowed(0, Tables.B_POST), "m7 offers everything")
	check(not m7.building_allowed(0, Tables.B_DEPOT), "the repair depot is retired")
	check_eq(int(m7.s_research[0][Tables.res("artillery")]), 2, "m7 starts with artillery researched")
	check(m7.unit_unlocked(0, Tables.U_ARTY), "so artillery can be built there")


func test_research_unlocks_units() -> void:
	var wd := World.new(MapData.blank(32, 32), 2)
	wd.add_building(0, Tables.B_HQ, 4, 4, true)
	var bar := wd.add_building(0, Tables.B_BARRACKS, 9, 4, true)
	wd.add_building(0, Tables.B_POWER, 12, 4, true)
	wd.step()
	check(not wd.unit_unlocked(0, Tables.U_MARKSMEN), "marksmen need research")
	check_eq(wd.train_error(0, bar, Tables.U_MARKSMEN), "Research Marksman School first", "and say so")
	wd.grant_research(0, Tables.res("marksman"))
	check(wd.unit_unlocked(0, Tables.U_MARKSMEN), "research unlocks them")
	check_eq(wd.train_error(0, bar, Tables.U_MARKSMEN), "", "now trainable")
	var before := wd.s_mods[0][Tables.M_INF_ARMOUR]
	wd.grant_research(0, Tables.res("vests"))
	check_eq(wd.s_mods[0][Tables.M_INF_ARMOUR], before + 2, "body armour gives +2")


## Steps the world until the coach shows a new instruction, or n steps go
## by. Returns the instruction's number.
func _next_coach(wd: World, seq: int, n: int = 600) -> int:
	for i in n:
		if int(wd.mission.flags.get("coach_seq", 0)) != seq and wd.mission.hint() != "":
			break
		wd.step()
	return int(wd.mission.flags.get("coach_seq", 0))


func _to(m: Mission) -> String:
	return str(m.coach().get("to", ""))


func _own_units(wd: World) -> PackedInt32Array:
	var ids: PackedInt32Array = []
	for i in wd.u_top:
		if wd.u_hp[i] > 0 and wd.u_side[i] == 0:
			ids.append(i)
	return ids


func test_training_one_teaches_one_thing_at_a_time() -> void:
	var wd := Mission.create_world("t1", 1, 0)
	var m := wd.mission
	check(not m.ui_shown("minimap") and not m.ui_shown("sel_all") and not m.ui_shown("card") and not m.ui_shown("funds"),
		"training 1 starts with a bare interface")
	var seq := _next_coach(wd, 0)
	check(_to(m) == "unit:mine" and bool(m.coach().get("lock", false)), "first: tap one soldier, and only that: %s" % m.coach())
	for i in 60:
		wd.step()
	check_eq(int(m.flags["coach_seq"]), seq, "it waits for the player")
	m.note("selected", 1)
	seq = _next_coach(wd, seq)
	check_eq(_to(m), "spot:walk", "then where to send him")
	m.note("move_order")
	seq = _next_coach(wd, seq)
	seq = _next_coach(wd, seq)
	check_eq(String(m.coach().get("do", "")), "look", "then looking around")
	check(not bool(m.flags.get("camera_moved", true)), "which a look before this step does not count for")
	m.note("camera_moved")
	seq = _next_coach(wd, seq)
	check_eq(String(m.coach().get("do", "")), "pinch", "then zooming")
	m.note("zoomed")
	seq = _next_coach(wd, seq)
	check(m.ui_shown("minimap"), "the map appears when it is taught")
	check(_to(m) == "minimap" and bool(m.coach().get("next", false)), "and is explained, waiting for a tap")
	for i in 60:
		wd.step()
	check_eq(int(m.flags["coach_seq"]), seq, "the explanation waits for the tap")
	m.note("coach_next")
	seq = _next_coach(wd, seq)
	check(_to(m) == "minimap_troops" and bool(m.coach().get("lock", false)), "then: tap your troops on the map")
	m.note("minimap")
	seq = _next_coach(wd, seq)
	check(m.ui_shown("units") and _to(m) == "units", "the troop count is shown and explained")
	m.note("coach_next")
	seq = _next_coach(wd, seq)
	check(m.ui_shown("sel_all") and _to(m) == "sel_all", "then ALL")
	check(not m.ui_shown("sel_inf"), "INF waits for its own turn")
	m.note("selected", 9)
	m.note("picked_all")
	seq = _next_coach(wd, seq)
	check(m.ui_shown("objectives") and _to(m) == "objectives", "orders appear with the first objective")
	m.note("coach_next")
	seq = _next_coach(wd, seq)
	check_eq(_to(m), "spot:rally", "then send everyone up the road")
	m.note("move_order")
	var r := m.point("rally")
	wd.order_move(0, _own_units(wd), r.x, r.y, false)
	seq = _next_coach(wd, seq)
	seq = _next_coach(wd, seq, 900)
	check(m.objectives.size() >= 1 and bool(m.objectives[0]["done"]), "getting there completes the first objective")
	check_eq(_to(m), "sel_all", "then the ambush: grab everyone")
	check_eq(int(m.flags.get("sim_pct", 100)), 12, "with the action all but stopped")
	check(bool(m.flags.get("ui_deselect", false)) and int(m.flags.get("selected", -1)) == 0, "starting from nothing selected")
	check(m.tag_units(wd, "ambush").size() > 0, "the ambush is coming")
	m.note("selected", 9)
	m.note("picked_all")
	seq = _next_coach(wd, seq)
	check_eq(_to(m), "foe:ambush", "then hit back")
	m.note("attack_order")
	seq = _next_coach(wd, seq)
	check_eq(int(m.flags.get("sim_pct", 100)), 100, "full speed again once the order is given")


func test_training_two_walks_through_the_first_building() -> void:
	var wd := Mission.create_world("t2", 2, 0)
	var m := wd.mission
	check(wd.s_money[0] >= 900, "training pays for its steps even against a Veteran (%d)" % wd.s_money[0])
	check(m.ui_shown("minimap") and m.ui_shown("sel_all"), "training 2 starts with what training 1 taught")
	check(not m.ui_shown("funds") and not m.ui_shown("tab_build") and not m.ui_shown("power"), "but not money, power or building")
	var seq := _next_coach(wd, 0)
	check_eq(_to(m), "own:hq", "first the High Command")
	m.note("coach_next")
	seq = _next_coach(wd, seq)
	check(m.ui_shown("funds") and _to(m) == "funds", "then money")
	m.note("coach_next")
	seq = _next_coach(wd, seq)
	check(m.ui_shown("tab_build"), "BUILD appears")
	check_eq(_to(m), str(["place:power_spot", "build:power", "tab_build"]), "and the power plant is walked through tap by tap, placing included")
	check(bool(m.coach().get("lock", false)), "with nothing else to touch")
	var hq := -1
	for b in wd.b_top:
		if wd.b_hp[b] > 0 and wd.b_side[b] == 0 and wd.b_type[b] == Tables.B_HQ:
			hq = b
	var site := Vector2i(-1, -1)
	for dy in range(-6, 7):
		for dx in range(-6, 7):
			if site.x < 0 and wd.place_error(0, Tables.B_POWER, wd.b_x[hq] + dx, wd.b_y[hq] + dy) == "":
				site = Vector2i(wd.b_x[hq] + dx, wd.b_y[hq] + dy)
	check(site.x >= 0, "there is room for a plant")
	wd.order_build(0, Tables.B_POWER, site.x, site.y)
	seq = _next_coach(wd, seq)
	seq = _next_coach(wd, seq, 900)
	check(m.ui_shown("power") and _to(m) == "power", "power is shown once the plant stands")
	m.note("coach_next")
	seq = _next_coach(wd, seq)
	check(not bool(m.coach().get("lock", false)), "the barracks is only pointed at: %s" % m.coach())


func test_a_training_step_never_sticks() -> void:
	var wd := Mission.create_world("t2", 1, 0)
	var m := wd.mission
	var seq := _next_coach(wd, 0)
	m.note("coach_next")
	seq = _next_coach(wd, seq)
	m.note("coach_next")
	seq = _next_coach(wd, seq)
	# Jump to the squad step, then do nothing: help comes, then a skip.
	var steps: Array = CampaignScripts.tracks("t2")[0]
	var k := -1
	for i in steps.size():
		if String(steps[i].get("teach", "")).begins_with("Save your soldiers"):
			k = i
	check(k >= 0, "the squad step is there")
	m.tracks[0]["i"] = k
	m.tracks[0]["started"] = false
	wd.step()
	check(_to(m).contains("save1"), "on the squad step")
	for i in 25 * Tables.TICKS_PER_SEC:
		wd.step()
	check(not bool(m.flags.get("coach_help", false)), "no help offered yet")
	for i in 6 * Tables.TICKS_PER_SEC:
		wd.step()
	check(bool(m.flags.get("coach_help", false)), "help is offered after a while")
	for i in 60 * Tables.TICKS_PER_SEC:
		wd.step()
	check(_to(m).contains("save1"), "but the lesson is not skipped for the player")
	m.note("coach_skip")
	wd.step()
	check(not _to(m).contains("save1"), "the player can skip it")
	check_eq(int(m.flags.get("skipped", 0)), 1, "and the skip is counted")


func test_missions_show_the_whole_interface() -> void:
	for id: String in ["m1", "m4", "m7"]:
		var wd := Mission.create_world(id, 1, 0)
		var all := true
		for key: String in ["funds", "power", "minimap", "sel_all", "groups", "box", "intel", "card", "tab_build", "attack", "info"]:
			all = all and wd.mission.ui_shown(key)
		check(all, "%s shows everything" % id)


func test_a_training_level_resumes_mid_lesson() -> void:
	var a := Mission.create_world("t1", 1, 0)
	var seq := _next_coach(a, 0)
	a.mission.note("selected", 1)
	seq = _next_coach(a, seq)
	var data := SaveGame.capture(a, {"mode": "campaign", "level_id": "t1"})
	check(not data.is_empty(), "a lesson can be saved: %s" % ", ".join(SaveGame.problems(a)))
	var b := SaveGame.restore(data)
	check(b != null and b.mission != null, "and restored")
	if b == null or b.mission == null:
		return
	check_eq(str(b.mission.coach()), str(a.mission.coach()), "on the same instruction")
	check_eq(str(b.mission.flags.get("ui", [])), str(a.mission.flags.get("ui", [])), "with the same interface on show")


func test_losing_everything_loses_a_level_without_a_base() -> void:
	var wd := Mission.create_world("m4", 1, 0)
	check_eq(wd.s_life[0], World.LIFE_ANY, "m4 player is beaten when nothing is left")
	for i in wd.u_top:
		if wd.u_hp[i] > 0 and wd.u_side[i] == 0:
			wd._kill_unit(i, 1, 0)
	for i in 20:
		wd.step()
	check_eq(wd.winner_team, 1, "the enemy wins when the strike group is gone")


func test_killing_the_tagged_headquarters_wins() -> void:
	var wd := Mission.create_world("m2", 1, 0)
	var tag: Dictionary = wd.mission.tags.get("mill", {})
	var b := -1
	for id in tag.get("b", PackedInt32Array()):
		if wd.b_type[id] == Tables.B_HQ:
			b = id
	check(b >= 0, "the mill headquarters is tagged")
	if b < 0:
		return
	wd._kill_building(b, 0)
	for i in 20:
		wd.step()
	check_eq(wd.winner_team, 0, "destroying it wins")
	check(wd.s_kill_value[0] >= Tables.BUILDINGS[Tables.B_HQ]["cost"], "its price counts toward the score")


func test_score_and_stars_put_time_first() -> void:
	var par := int(Campaign.level("m2")["par"])
	check_eq(Campaign.stars("m2", par), 3, "par is three stars")
	check_eq(Campaign.stars("m2", par * 3 / 2), 2, "half as long again is two")
	check_eq(Campaign.stars("m2", par * 2), 1, "slower is one")
	var fast := Campaign.score("m2", par / 2, 1000, 0, 1)
	var slow := Campaign.score("m2", par * 3 / 2, 1000, 0, 1)
	check(fast > slow, "faster scores more")
	check(Campaign.score("m2", par, 1000, 0, 2) > Campaign.score("m2", par, 1000, 0, 0), "a harder opponent scores more")


func test_a_saved_level_resumes_exactly() -> void:
	var a := Mission.create_world("m1", 1, 0)
	for i in 700:
		a.step()
	var data := SaveGame.capture(a, {"mode": "campaign", "level_id": "m1"})
	check(not data.is_empty(), "the level can be saved: %s" % ", ".join(SaveGame.problems(a)))
	var b := SaveGame.restore(data)
	check(b != null and b.mission != null, "and restored with its script")
	if b == null or b.mission == null:
		return
	check_eq(b.state_hash(), a.state_hash(), "same state")
	for i in 900:
		a.step()
		b.step()
	check_eq(b.state_hash(), a.state_hash(), "and the same 90 s later")
	check_eq(str(b.mission.objectives), str(a.mission.objectives), "objectives carried on")
	check_eq(b.mission.elapsed(b), a.mission.elapsed(a), "the level clock carried on")
	check_eq(b.mission.waves.size(), a.mission.waves.size(), "scripted waves carried on")
