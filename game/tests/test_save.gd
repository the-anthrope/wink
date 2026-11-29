extends TestCase
## Save and resume: a restored battle goes on exactly as the original would.

const TMP := "user://test_save_tmp.save"


func _battle(ticks: int) -> World:
	var wd := World.new(MapData.fortress(), 2)
	wd.setup_skirmish()
	wd.setup_fortress(1)
	wd.add_ai(0, 1)
	wd.add_ai(1, 1)
	for i in ticks:
		wd.step()
	return wd


## What state_hash leaves out but a resumed battle still needs.
func _extras(wd: World) -> Array:
	var ai_state: Array = []
	for ai: SkirmishAI in wd.ais:
		ai_state.append([ai.side, ai.missions.size(), ai.known, ai.threat, ai.seen_tick, ai.launched, ai.log.size(), ai.level])
	var intel_state: Array = []
	for it in wd.intel:
		intel_state.append([it.team, it.units, it.blds, it.tech, it.checked])
	return [wd.s_money, wd.s_research, wd.s_mods, wd.ruins, wd._wall_cells, wd.wrecks, wd.vis, wd.u_path, wd.b_queue,
		wd._fields.size(), wd.fields_made, ai_state, intel_state]


func test_round_trip_is_deterministic() -> void:
	var a := _battle(800)
	check(SaveGame.problems(a).is_empty(), "nothing unsaveable: %s" % "; ".join(SaveGame.problems(a)))
	var data := SaveGame.capture(a, {"mode": "skirmish"})
	check(not data.is_empty(), "capture worked")
	var b := SaveGame.restore(data)
	check(b != null, "restore worked")
	if b == null:
		return
	var saved_hash := a.state_hash()
	check_eq(b.state_hash(), saved_hash, "same state after restore")
	check(_extras(b) == _extras(a), "money, research, ruins, walls, paths, fields, AI memory and intel restored")
	check_eq(b.ais.size(), 2, "both opponents back")
	check_eq(b.intel.size(), a.intel.size(), "intel for every team")
	check(b.wrecks.is_typed() and b.ruins.is_typed() and b.u_path.is_typed() and b.vis.is_typed(), "typed arrays keep their type")
	check((b.ais[0] as SkirmishAI).missions.is_typed(), "opponent's typed arrays keep their type")
	check((b.ais[0] as SkirmishAI).level == Tables.AI_LEVELS[1] and (b.ais[0] as SkirmishAI).level_index == 1, "opponent level comes from the table")
	check(b.map.starts == a.map.starts and b.map.terrain == a.map.terrain, "map restored")
	# The saved copy is a snapshot: the battle going on does not change it.
	for i in 600:
		a.step()
		b.step()
	check_eq(b.state_hash(), a.state_hash(), "same battle 600 ticks after restore")
	check(_extras(b) == _extras(a), "opponents and intel still agree 600 ticks on")
	var c := SaveGame.restore(data)
	check(c != null and c.state_hash() == saved_hash, "the captured data was not changed by either battle")


func test_file_round_trip() -> void:
	SaveGame.erase(TMP)
	var a := _battle(120)
	var meta := {"mode": "skirmish", "level": 1, "camera": Vector3(12.5, 0, 30), "party": "blue"}
	check(SaveGame.write(SaveGame.capture(a, meta), TMP), "written")
	check(SaveGame.exists(TMP), "exists")
	check_eq(SaveGame.peek(TMP), meta, "peek gives the meta")
	var back := SaveGame.read(TMP)
	check_eq(back.get("meta"), meta, "read gives the meta")
	var b := SaveGame.restore(back)
	check(b != null and b.state_hash() == a.state_hash(), "state survives the file")
	# Saving again replaces the old save.
	a.step()
	check(SaveGame.write(SaveGame.capture(a, {"mode": "again"}), TMP), "written over")
	check_eq(SaveGame.peek(TMP), {"mode": "again"}, "peek sees the new save")
	var again := SaveGame.restore(SaveGame.read(TMP))
	check(again != null and again.tick == a.tick, "read sees the new save")
	check(not FileAccess.file_exists(TMP + ".tmp"), "no temporary file left behind")
	# Without its summary file the save is still found, and the summary comes back.
	DirAccess.remove_absolute(TMP + ".meta")
	check_eq(SaveGame.peek(TMP), {"mode": "again"}, "peek without the summary")
	check(FileAccess.file_exists(TMP + ".meta"), "summary written again")
	SaveGame.erase(TMP)
	check(not FileAccess.file_exists(TMP) and not FileAccess.file_exists(TMP + ".meta"), "erase removes both files")
	check(not SaveGame.exists(TMP), "gone after erase")
	check_eq(SaveGame.read(TMP), {}, "read of a missing save")
	check_eq(SaveGame.peek(TMP), {}, "peek of a missing save")
	check(SaveGame.restore({}) == null, "restore of nothing")
	check(not SaveGame.write({}, TMP), "an empty capture is not written")
	check(not FileAccess.file_exists(TMP), "and leaves no file")


func test_mission_round_trip() -> void:
	var a := World.new(MapData.blank(32, 32), 2)
	a.setup_skirmish()
	var m := Mission.new()
	m.level_id = "c03"
	m.flags = {"bridge_down": true, "waves": 3}
	m.objectives = [{"id": "hold", "text": "Hold the bridge", "done": false, "failed": false}]
	m.tracks = [{"i": 4, "wait_until": 900, "done": false}]
	m.waves = [{"ids": PackedInt32Array([1, 2, 3]), "gens": PackedInt32Array([1, 1, 2]), "target": Vector2i(10, 12), "hunt": true}]
	m.result = 0
	m.end_tick = -1
	a.mission = m
	var b := SaveGame.restore(SaveGame.capture(a, {}))
	check(b != null and b.mission != null, "mission restored")
	if b == null or b.mission == null:
		return
	check(b.mission != m, "a new mission object")
	check_eq(b.mission.level_id, "c03", "level id")
	check_eq(b.mission.flags, m.flags, "flags")
	check_eq(b.mission.objectives, m.objectives, "objectives")
	check_eq(b.mission.tracks, m.tracks, "tracks")
	check_eq(b.mission.waves, m.waves, "waves")
	a.mission = null
	var c := SaveGame.restore(SaveGame.capture(a, {}))
	check(c != null and c.mission == null, "no mission stays none")


func test_corrupt_file_is_ignored() -> void:
	SaveGame.erase(TMP)
	var junk := PackedByteArray()
	for i in 4096:
		junk.append((i * 7919 + 13) % 251)
	for path in [TMP, TMP + ".meta"]:
		var f := FileAccess.open(path, FileAccess.WRITE)
		f.store_buffer(junk)
		f.close()
	check_eq(SaveGame.read(TMP), {}, "read of garbage")
	check_eq(SaveGame.peek(TMP), {}, "peek of garbage")
	check(not SaveGame.exists(TMP), "garbage is not a save")
	# A real save, then its body damaged: the summary no longer matches it.
	SaveGame.write(SaveGame.capture(World.new(MapData.blank(16, 16), 2), {"mode": "x"}), TMP)
	var f := FileAccess.open(TMP, FileAccess.WRITE)
	f.store_buffer(junk.slice(0, 100))
	f.close()
	check_eq(SaveGame.read(TMP), {}, "read of a damaged save")
	check_eq(SaveGame.peek(TMP), {}, "peek of a damaged save")
	SaveGame.erase(TMP)


func test_objects_are_refused() -> void:
	# Anything holding an object would be lost on the way to disk: capture
	# names it instead of dropping it.
	var wd := World.new(MapData.blank(16, 16), 2)
	check(SaveGame.problems(wd).is_empty(), "a plain world saves")
	check_eq(SaveGame._problem([1, {"a": PackedInt32Array([2])}, Vector2i(3, 4)]), "", "plain data passes")
	check(SaveGame._problem([1, {"a": [RefCounted.new()]}]) != "", "an object deep inside is found")
	check(SaveGame._problem({"cb": func() -> void: pass}) != "", "a callable is found")
	wd.events.append([World.EV_ALERT, RefCounted.new()])
	var found := SaveGame.problems(wd)
	check(found.size() == 1 and found[0].begins_with("World.events[0][1]"), "where the object is: %s" % "; ".join(found))
	check(SaveGame.problems(wd, {"node": RefCounted.new()}).size() == 2, "meta is checked too")
