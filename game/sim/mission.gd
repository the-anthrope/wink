class_name Mission
extends RefCounted
## Runs one campaign level's script against the world: timed and
## triggered steps that spawn forces, send waves, speak, set objectives
## and decide victory. Plain data only (no object references), so a save
## can store it field by field; the world is passed in on every step. The
## script itself is read again from CampaignScripts by level id, so a save
## keeps only where each track has got to.
##
## A script is a few tracks that run side by side (the story, the waves).
## Each track is a list of steps, run in order; a step that waits ("wait",
## "until") holds its track until it is satisfied. See CampaignScripts for
## every step and condition.

const HUNT_TICKS := 20
## Size of scripted waves by opponent level (Recruit, Normal, Veteran), in percent.
const WAVE_PCT: Array[int] = [70, 100, 135]

var level_id: String = ""
var player_side: int = 0
var enemy_side: int = 1
var difficulty: int = 1
var start_tick: int = 0
var tracks: Array = []         ## One entry per script track: {i, wait_until, started, base_built, base_kills}.
var flags: Dictionary = {}     ## Named facts the script and the battle set ("hint", "marker", "timer_until", UI events).
var objectives: Array = []     ## [{id, text, done, failed}]
var waves: Array = []          ## Scripted groups: {tag, ids, gens, target, hunt}.
var said: Array = []           ## Radio lines waiting for the interface: [speaker, text].
var pings: Array = []          ## Points the interface should flash on the minimap: [x, y].
var camera_to: Vector2i = Vector2i(-1, -1)  ## Where the interface should look next, or (-1, -1).
var points: Dictionary = {}    ## Named cells from the map.
var zones: Dictionary = {}     ## Named areas from the map.
var tags: Dictionary = {}      ## tag -> {"b": building ids, "bg": gens, "u": unit ids, "ug": gens}
var result: int = 0            ## 1 won, -1 lost, 0 still going.
var end_tick: int = -1


func _init() -> void:
	pass


# --- Setup -------------------------------------------------------------------

## A world ready to play a campaign level: its map and starting forces,
## the level's rules and script, and the opponent if the level has one.
## The player is side 0, the enemy side 1. problems (if given) collects
## anything the map could not place.
static func create_world(id: String, level_index: int, party: int, problems: PackedStringArray = PackedStringArray()) -> World:
	var lv := Campaign.level(id)
	if lv.is_empty():
		return null
	var data := CampaignMaps.build(String(lv["map"]))
	var other := 1 - party if party < 2 else 0
	var wd := World.new(data["map"], 2, PackedInt32Array([0, 1]), PackedInt32Array([party, other]))
	problems.append_array(CampaignMaps.populate(wd, data, 0, 1))
	var m := Mission.new()
	m.setup(wd, id, data, level_index)
	wd.mission = m
	if bool(lv.get("ai", false)):
		wd.add_ai(1, clampi(level_index, 0, 2))
		var ai: SkirmishAI = wd.ais[wd.ais.size() - 1]
		ai.tempo_pct = int(lv.get("ai_tempo_pct", 100))
		# The level set the enemy's money; add_ai only set its income.
		wd.s_money[1] = int(lv.get("enemy_money", 1200))
	wd._recompute_power()
	wd._update_vision()
	return wd


## Prepares a freshly populated world for this level: what each side may
## use, what it starts with, how it is beaten, and the named places and
## tagged forces the script refers to.
func setup(wd: World, id: String, data: Dictionary, level_index: int) -> void:
	level_id = id
	difficulty = clampi(level_index, 0, 2)
	start_tick = wd.tick
	var lv := Campaign.level(id)
	points = (data.get("points", {}) as Dictionary).duplicate(true)
	zones = (data.get("zones", {}) as Dictionary).duplicate(true)
	for s: int in [player_side, enemy_side]:
		_allow(wd.s_allow_bld[s], lv.get("build", "all"), Tables.BUILDINGS)
		_allow(wd.s_allow_unit[s], lv.get("units", "all"), Tables.UNITS)
		_allow(wd.s_allow_res[s], lv.get("research", "all"), Tables.RESEARCH)
	for key: String in lv.get("granted", []):
		var r := Tables.res(key)
		if r >= 0:
			wd.grant_research(player_side, r)
	for key: String in lv.get("enemy_granted", []):
		var r := Tables.res(key)
		if r >= 0:
			wd.grant_research(enemy_side, r)
	wd.s_life[player_side] = World.LIFE_ANY if String(lv.get("player_life", "hq")) == "all" else World.LIFE_HQ
	wd.s_life[enemy_side] = World.LIFE_SCRIPT if String(lv.get("enemy_life", "hq")) == "script" else World.LIFE_HQ
	# Money: the level's sum on Normal, scaled as the opponent level scales
	# a skirmish start. Income follows the level as in a skirmish.
	var ai_lv: Dictionary = Tables.AI_LEVELS[difficulty]
	wd.s_income_pct[player_side] = int(ai_lv["player_income"])
	var money := int(lv.get("money", 600)) * int(ai_lv["player_start"]) / Tables.START_MONEY
	if bool(lv.get("tutorial", false)):
		# Training pays for every step it asks for, at any opponent level.
		money = maxi(money, int(lv.get("money", 600)))
	wd.s_money[player_side] = money
	wd.s_money[enemy_side] = int(lv.get("enemy_money", 1200))
	# A lean level starts with a bare interface; the script brings in each
	# piece as it teaches it ("show" steps).
	if bool(lv.get("lean", false)):
		flags["lean"] = true
		flags["ui"] = (lv.get("ui", []) as Array).duplicate()
	_tag_forces(wd, data)
	var script := CampaignScripts.tracks(id)
	tracks.clear()
	for k in script.size():
		tracks.append({"i": 0, "wait_until": -1, "started": false, "base_built": 0, "base_kills": 0, "base_tick": 0})


## Fills an allow row from a list of keys, or allows everything for "all".
func _allow(row: PackedByteArray, keys: Variant, table: Array) -> void:
	if keys is String and String(keys) == "all":
		row.fill(1)
		return
	row.fill(0)
	for key: String in keys:
		for i in table.size():
			if String(table[i]["key"]) == key:
				row[i] = 1


## Remembers which buildings and units the map tagged ("camp", "gate"...),
## so the script can ask whether they still stand.
func _tag_forces(wd: World, data: Dictionary) -> void:
	tags.clear()
	for e: Dictionary in data.get("enemy", []):
		var tag := String(e.get("tag", ""))
		if tag == "":
			continue
		var x := int(e["x"])
		var y := int(e["y"])
		var ob := wd.occ_bld[y * wd.w + x]
		if ob != 0 and wd.b_side[ob - 1] == enemy_side:
			_tag_add(tag, "b", ob - 1, wd.b_gen[ob - 1])
	var taken := {}
	for u: Dictionary in data.get("enemy_units", []):
		var tag := String(u.get("tag", ""))
		if tag == "":
			continue
		# The unit was put on the nearest free cell: find it again.
		var best := -1
		var best_d := 1 << 20
		for i in wd.u_top:
			if wd.u_hp[i] > 0 and wd.u_side[i] == enemy_side and wd.u_cls[i] == int(u["cls"]) and not taken.has(i):
				var d := absi(wd.u_x[i] - int(u["x"])) + absi(wd.u_y[i] - int(u["y"]))
				if d < best_d:
					best_d = d
					best = i
		if best >= 0 and best_d <= 6:
			taken[best] = true
			_tag_add(tag, "u", best, wd.u_gen[best])


func _tag_add(tag: String, kind: String, id: int, gen: int) -> void:
	if not tags.has(tag):
		tags[tag] = {"b": PackedInt32Array(), "bg": PackedInt32Array(), "u": PackedInt32Array(), "ug": PackedInt32Array()}
	var t: Dictionary = tags[tag]
	var ids: PackedInt32Array = t[kind]
	var gens: PackedInt32Array = t[kind + "g"]
	ids.append(id)
	gens.append(gen)
	t[kind] = ids
	t[kind + "g"] = gens


# --- What the interface asks --------------------------------------------------

## Seconds since the level began (the measure of a win).
func elapsed(wd: World) -> int:
	var to := end_tick if end_tick >= 0 else wd.tick
	return maxi(0, to - start_tick) / Tables.TICKS_PER_SEC


func point(name: String) -> Vector2i:
	return points.get(name, Vector2i(-1, -1))


## The interface reports what the player did (for the training levels).
func note(flag: String, value: Variant = true) -> void:
	flags[flag] = value


## Counts something the player did ("train_taps").
func bump(flag: String) -> void:
	flags[flag] = int(flags.get(flag, 0)) + 1


## The objectives still open, then the done ones, as shown in the panel.
func objective_list() -> Array:
	return objectives


func hint() -> String:
	return String(flags.get("hint", ""))


## The standing training instruction: the step that set it, so the
## interface can read where it points ("to"), whether it holds everything
## else back ("lock"), whether it waits for a tap ("next")... Empty when
## there is none.
func coach() -> Dictionary:
	return flags.get("coach", {})


## Whether a piece of the interface is on show. Everything is, except in a
## lean training level, where each piece appears when the script teaches it.
func ui_shown(key: String) -> bool:
	if not bool(flags.get("lean", false)) or bool(flags.get("ui_all", false)):
		return true
	return (flags.get("ui", []) as Array).has(key)


## The living units of a tag (from the map or a spawned group).
func tag_units(wd: World, tag: String) -> PackedInt32Array:
	var out: PackedInt32Array = []
	if tags.has(tag):
		var t: Dictionary = tags[tag]
		var u: PackedInt32Array = t["u"]
		var ug: PackedInt32Array = t["ug"]
		for k in u.size():
			if wd.u_hp[u[k]] > 0 and wd.u_gen[u[k]] == ug[k]:
				out.append(u[k])
	for wv: Dictionary in waves:
		if String(wv["tag"]) == tag:
			out.append_array(_wave_alive(wd, wv))
	return out


# --- Running -----------------------------------------------------------------

func step(wd: World) -> void:
	if result != 0:
		return
	var script := CampaignScripts.tracks(level_id)
	for k in mini(tracks.size(), script.size()):
		_run_track(wd, k, script[k])
		if result != 0 or wd.winner_team >= 0:
			return
	if wd.tick % HUNT_TICKS == 0:
		_hunt(wd)


func _run_track(wd: World, k: int, steps: Array) -> void:
	var tr: Dictionary = tracks[k]
	var guard := 0
	while int(tr["i"]) < steps.size() and guard < 32:
		guard += 1
		var st: Dictionary = steps[int(tr["i"])]
		if not _do(wd, tr, st):
			return
		tr["i"] = int(tr["i"]) + 1
		tr["wait_until"] = -1
		tr["started"] = false


## Runs one step. False while it is still waiting.
func _do(wd: World, tr: Dictionary, st: Dictionary) -> bool:
	var first := not bool(tr["started"])
	if first:
		tr["started"] = true
		tr["base_built"] = wd.s_built[player_side]
		tr["base_kills"] = wd.s_kills[player_side]
		tr["base_tick"] = wd.tick
	if st.has("teach"):
		return _teach(wd, tr, st, first)
	if st.has("wait"):
		if int(tr["wait_until"]) < 0:
			tr["wait_until"] = wd.tick + int(float(st["wait"]) * Tables.TICKS_PER_SEC)
		return wd.tick >= int(tr["wait_until"])
	if st.has("until"):
		return _test(wd, tr, st["until"]) or _timed_out(wd, tr, st)
	if st.has("say"):
		said.append([String(st["say"]), String(st["text"])])
	elif st.has("done_if"):
		# (checked before "objective": these steps name the objective they settle)
		if _test(wd, tr, st["done_if"]):
			_mark(String(st["objective"]), true)
	elif st.has("fail_if"):
		if _test(wd, tr, st["fail_if"]):
			_mark(String(st["objective"]), false)
	elif st.has("objective"):
		objectives.append({"id": String(st["objective"]), "text": String(st["text"]), "done": false, "failed": false})
	elif st.has("done"):
		_mark(String(st["done"]), true)
	elif st.has("hint"):
		# A standing hint (no waiting). "" clears it.
		if String(st["hint"]) == "":
			_coach_off()
		else:
			_coach_on(st, String(st["hint"]))
	elif st.has("show"):
		if st["show"] is String and String(st["show"]) == "all":
			flags["ui_all"] = true
		else:
			var ui: Array = flags.get("ui", [])
			for key: String in st["show"]:
				if not ui.has(key):
					ui.append(key)
			flags["ui"] = ui
	elif st.has("slow"):
		flags["sim_pct"] = clampi(int(st["slow"]), 5, 100)
	elif st.has("deselect"):
		flags["selected"] = 0
		flags["ui_deselect"] = true
	elif st.has("clear"):
		for f: String in st["clear"]:
			flags[f] = false
	elif st.has("marker"):
		flags["marker"] = String(st["marker"])
	elif st.has("timer"):
		flags["timer_until"] = wd.tick + int(st["timer"]) * Tables.TICKS_PER_SEC
		flags["timer_text"] = String(st.get("text", ""))
	elif st.has("spawn"):
		_spawn(wd, st)
	elif st.has("reveal"):
		var p := point(String(st["reveal"]))
		if p.x >= 0:
			wd.reveal(wd.s_team[player_side], p.x, p.y, int(st.get("r", 6)), int(float(st.get("secs", 8)) * Tables.TICKS_PER_SEC))
			pings.append([p.x, p.y])
	elif st.has("camera"):
		camera_to = point(String(st["camera"]))
	elif st.has("ping"):
		var p2 := point(String(st["ping"]))
		if p2.x >= 0:
			pings.append([p2.x, p2.y])
	elif st.has("allow"):
		var al: Dictionary = st["allow"]
		for key: String in al.get("build", []):
			var b := Tables.bld(key)
			if b >= 0:
				wd.s_allow_bld[player_side][b] = 1
		for key: String in al.get("units", []):
			var u := Tables.unit(key)
			if u >= 0:
				wd.s_allow_unit[player_side][u] = 1
	elif st.has("money"):
		wd.s_money[player_side] = mini(wd.s_money[player_side] + int(st["money"]), Tables.MONEY_CAP)
	elif st.has("set"):
		flags[String(st["set"])] = st.get("value", true)
	elif st.has("win"):
		_finish(wd, true)
	elif st.has("lose"):
		_finish(wd, false)
	return true


## A training instruction: shown when the step starts, held until the
## player does the thing ("until") or taps to go on ("next"); then taken
## down (unless "keep"). A step waiting on the world may give up after
## "timeout" seconds. A step waiting on the player never does: after "help"
## seconds the coach offers more help (it points again, or points at
## "help_to") and a SKIP, and the step ends only when the player does the
## thing or skips it.
func _teach(wd: World, tr: Dictionary, st: Dictionary, first: bool) -> bool:
	if first:
		_coach_on(st, String(st["teach"]))
	var done := true
	if bool(st.get("next", false)):
		done = bool(flags.get("coach_next", false))
	elif st.has("until"):
		done = _test(wd, tr, st["until"])
	if not done and bool(flags.get("coach_skip", false)) and not bool(st.get("noskip", false)):
		done = true
		bump("skipped")
	if not done and st.has("help") and not bool(flags.get("coach_help", false)):
		if wd.tick - int(tr.get("base_tick", wd.tick)) >= int(float(st["help"]) * Tables.TICKS_PER_SEC):
			flags["coach_help"] = true
	if not done and not _timed_out(wd, tr, st):
		return false
	if not bool(st.get("keep", false)):
		_coach_off()
	return true


func _timed_out(wd: World, tr: Dictionary, st: Dictionary) -> bool:
	return st.has("timeout") and wd.tick - int(tr.get("base_tick", wd.tick)) >= int(float(st["timeout"]) * Tables.TICKS_PER_SEC)


func _coach_on(st: Dictionary, text: String) -> void:
	var c := st.duplicate(true)
	c.erase("until")
	flags["coach"] = c
	flags["hint"] = text
	flags["coach_next"] = false
	flags["coach_help"] = false
	flags["coach_skip"] = false
	flags["coach_seq"] = int(flags.get("coach_seq", 0)) + 1


func _coach_off() -> void:
	flags["coach"] = {}
	flags["hint"] = ""


func _mark(id: String, ok: bool) -> void:
	for o: Dictionary in objectives:
		if String(o["id"]) == id:
			o["done"] = ok
			o["failed"] = not ok


func _finish(wd: World, won: bool) -> void:
	for o: Dictionary in objectives:
		if won and not bool(o["failed"]):
			o["done"] = true
	end_tick = wd.tick
	result = 1 if won else -1
	wd.finish(wd.s_team[player_side if won else enemy_side])


## Called by the battle when the world ends the fight by its own rules.
func on_over(wd: World, won: bool) -> void:
	if result != 0:
		return
	end_tick = wd.tick
	result = 1 if won else -1
	if won:
		for o: Dictionary in objectives:
			if not bool(o["failed"]):
				o["done"] = true


# --- Conditions ----------------------------------------------------------------

func _test(wd: World, tr: Dictionary, c: Dictionary) -> bool:
	if c.has("any"):
		for sub: Dictionary in c["any"]:
			if _test(wd, tr, sub):
				return true
		return false
	if c.has("all"):
		for sub: Dictionary in c["all"]:
			if not _test(wd, tr, sub):
				return false
		return true
	if c.has("flag"):
		return bool(flags.get(String(c["flag"]), false))
	if c.has("selected"):
		return int(flags.get("selected", 0)) >= int(c["selected"])
	if c.has("tally"):
		return int(flags.get(String(c["tally"]), 0)) >= int(c.get("n", 1))
	if c.has("time"):
		return wd.tick - start_tick >= int(c["time"]) * Tables.TICKS_PER_SEC
	if c.has("secs"):
		return wd.tick - int(tr.get("base_tick", wd.tick)) >= int(float(c["secs"]) * Tables.TICKS_PER_SEC)
	if c.has("zone"):
		var side := player_side if String(c.get("who", "player")) == "player" else enemy_side
		return _units_in(wd, String(c["zone"]), side) >= int(c.get("count", 1))
	if c.has("zone_clear"):
		return _zone_clear(wd, String(c["zone_clear"]))
	if c.has("built"):
		return wd.count_buildings(player_side, Tables.bld(String(c["built"])), false) >= int(c.get("count", 1))
	if c.has("placed"):
		return wd.count_buildings(player_side, Tables.bld(String(c["placed"])), true) >= int(c.get("count", 1))
	if c.has("trained"):
		return wd.s_built[player_side] - int(tr["base_built"]) >= int(c["trained"])
	if c.has("kills"):
		return wd.s_kills[player_side] - int(tr["base_kills"]) >= int(c["kills"])
	if c.has("units"):
		return wd.s_units[player_side] >= int(c["units"])
	if c.has("tag_dead"):
		return _tag_alive(wd, String(c["tag_dead"])) == 0
	if c.has("hq_dead"):
		return _hq_alive(wd, String(c["hq_dead"])) == 0
	if c.has("tag_arrived"):
		return _tag_near(wd, String(c["tag_arrived"]), point(String(c["point"])), int(c.get("r", 6)))
	if c.has("sees"):
		# The player's side has eyes on the point now.
		var at := point(String(c["sees"]))
		var team := wd.s_team[player_side]
		return wd.vis[team][at.y * wd.w + at.x] & World.VIS_NOW != 0
	if c.has("enemy_left"):
		var n := 0
		for i in wd.u_top:
			if wd.u_hp[i] > 0 and wd.u_side[i] == enemy_side:
				n += 1
		return n <= int(c["enemy_left"])
	push_error("Mission %s: unknown condition %s" % [level_id, c])
	return true


func _units_in(wd: World, zone: String, side: int) -> int:
	if not zones.has(zone):
		return 0
	var r: Rect2i = zones[zone]
	var n := 0
	for i in wd.u_top:
		if wd.u_hp[i] > 0 and wd.u_side[i] == side and r.has_point(Vector2i(wd.u_x[i], wd.u_y[i])):
			n += 1
	return n


## No enemy unit and no enemy building but walls left in a zone.
func _zone_clear(wd: World, zone: String) -> bool:
	if not zones.has(zone):
		return true
	var r: Rect2i = zones[zone]
	if _units_in(wd, zone, enemy_side) > 0:
		return false
	for b in wd.b_top:
		if wd.b_hp[b] > 0 and wd.b_side[b] == enemy_side and wd.b_type[b] != Tables.B_WALL:
			if r.intersects(Rect2i(wd.b_x[b], wd.b_y[b], wd.bc_size[wd.b_type[b]], wd.bc_size[wd.b_type[b]])):
				return false
	return true


## How many of a tag's buildings and units still stand (waves included).
func _tag_alive(wd: World, tag: String) -> int:
	var n := 0
	if tags.has(tag):
		var t: Dictionary = tags[tag]
		var b: PackedInt32Array = t["b"]
		var bg: PackedInt32Array = t["bg"]
		for k in b.size():
			if wd.b_hp[b[k]] > 0 and wd.b_gen[b[k]] == bg[k]:
				n += 1
		var u: PackedInt32Array = t["u"]
		var ug: PackedInt32Array = t["ug"]
		for k in u.size():
			if wd.u_hp[u[k]] > 0 and wd.u_gen[u[k]] == ug[k]:
				n += 1
	for wv: Dictionary in waves:
		if String(wv["tag"]) == tag:
			n += _wave_alive(wd, wv).size()
	return n


## How many headquarters carrying a tag still stand.
func _hq_alive(wd: World, tag: String) -> int:
	var n := 0
	if tags.has(tag):
		var t: Dictionary = tags[tag]
		var b: PackedInt32Array = t["b"]
		var bg: PackedInt32Array = t["bg"]
		for k in b.size():
			if wd.b_hp[b[k]] > 0 and wd.b_gen[b[k]] == bg[k] and wd.b_type[b[k]] == Tables.B_HQ:
				n += 1
	return n


func _tag_near(wd: World, tag: String, p: Vector2i, r: int) -> bool:
	for wv: Dictionary in waves:
		if String(wv["tag"]) != tag:
			continue
		for i in _wave_alive(wd, wv):
			if absi(wd.u_x[i] - p.x) <= r and absi(wd.u_y[i] - p.y) <= r:
				return true
	return false


# --- Forces --------------------------------------------------------------------

## {"spawn": "enemy" | "player", "at": point, "units": [[unit key, count], ...],
##  "tag": name, "attack": point (attack-move there, then hunt), "move": point
##  (plain move), "hunt": false to stop it hunting once it arrives}
func _spawn(wd: World, st: Dictionary) -> void:
	var enemy := String(st["spawn"]) == "enemy"
	var side := enemy_side if enemy else player_side
	var at := point(String(st["at"]))
	if at.x < 0:
		push_error("Mission %s: no point %s" % [level_id, st["at"]])
		return
	var ids: PackedInt32Array = []
	var gens: PackedInt32Array = []
	for entry: Array in st["units"]:
		var cls := Tables.unit(String(entry[0]))
		var n := int(entry[1])
		if enemy:
			n = maxi(1, n * WAVE_PCT[difficulty] / 100)
		for k in n:
			var i := wd.add_unit(side, cls, at.x, at.y)
			if i < 0:
				break
			wd.u_script[i] = 1 if enemy else 0
			ids.append(i)
			gens.append(wd.u_gen[i])
	if ids.is_empty():
		return
	var target := Vector2i(-1, -1)
	if st.has("attack"):
		target = point(String(st["attack"]))
		if target.x >= 0:
			wd.order_move(side, ids, target.x, target.y, true)
	elif st.has("move"):
		target = point(String(st["move"]))
		if target.x >= 0:
			wd.order_move(side, ids, target.x, target.y, false)
	waves.append({"tag": String(st.get("tag", "")), "ids": ids, "gens": gens, "target": target,
		"hunt": enemy and bool(st.get("hunt", true))})


func _wave_alive(wd: World, wv: Dictionary) -> PackedInt32Array:
	var out: PackedInt32Array = []
	var ids: PackedInt32Array = wv["ids"]
	var gens: PackedInt32Array = wv["gens"]
	for k in ids.size():
		var i := ids[k]
		if wd.u_hp[i] > 0 and wd.u_gen[i] == gens[k]:
			out.append(i)
	return out


## Enemy waves that have arrived and stand idle go after the nearest thing
## of the player's they know of, so a wave never stands about in a field.
func _hunt(wd: World) -> void:
	var k := waves.size() - 1
	while k >= 0:
		var wv: Dictionary = waves[k]
		var alive := _wave_alive(wd, wv)
		if alive.is_empty():
			if String(wv["tag"]) == "":
				waves.remove_at(k)
			k -= 1
			continue
		if bool(wv["hunt"]):
			var idle: PackedInt32Array = []
			var cx := 0
			var cy := 0
			for i in alive:
				cx += wd.u_x[i]
				cy += wd.u_y[i]
				if wd.u_order[i] == World.O_IDLE and wd.u_target[i] == -1:
					idle.append(i)
			if not idle.is_empty():
				var goal := _prey(wd, cx / alive.size(), cy / alive.size())
				if goal.x >= 0:
					wd.order_move(enemy_side, idle, goal.x, goal.y, true)
		k -= 1


## The nearest building of the player's (not a wall), else the nearest unit.
func _prey(wd: World, x: int, y: int) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_d := 1 << 30
	for b in wd.b_top:
		if wd.b_hp[b] > 0 and wd.b_side[b] == player_side and wd.b_type[b] != Tables.B_WALL:
			var d := absi(wd.b_x[b] - x) + absi(wd.b_y[b] - y)
			if d < best_d:
				best_d = d
				best = Vector2i(wd.b_x[b], wd.b_y[b])
	if best.x >= 0:
		return best
	for i in wd.u_top:
		if wd.u_hp[i] > 0 and wd.u_side[i] == player_side:
			var d := absi(wd.u_x[i] - x) + absi(wd.u_y[i] - y)
			if d < best_d:
				best_d = d
				best = Vector2i(wd.u_x[i], wd.u_y[i])
	return best
