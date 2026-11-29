class_name SkirmishAI
extends RefCounted
## A computer opponent that plays by the player's rules and knows only what
## its own side has seen through the fog of war.
##
## Every attack has a motive:
##   RECON      one fast unit looks at a place and comes home alive
##   PROBE      a small group tests a place; how it fares sets the estimate
##   DIVERSION  a few fast units hit one side just before the real attack
##   RAID       fast units hit a weakly guarded economy building
##   MAIN       the real attack, sent where the estimate says it will win
## A group that loses most of its strength pulls back, and what it lost
## raises the strength estimate for that place. Before it runs it works out
## the damage it would take on the way out: who can reach it, how hard they
## hit, how long it takes to leave their range, who can keep up. If most of
## the group would die running, it turns and makes a last stand instead.
## Recon fights what it can beat and slips away from what it cannot.
##
## Against guns it has found, a main attack lays siege: artillery shells
## the bunkers from beyond their reach while the rest wait out of range,
## and the assault goes in when the guns are down.
##
## It does not march down the obvious road. Every group is given a route
## worked out over a danger map: ground within reach of guns it knows of,
## and sectors where it has lost units, cost more to cross. So it comes by
## the ford or the narrow bridge when the highway is held, and a probe that
## dies on one route turns the next wave onto another.
##
## What it researches and builds follows what it has learned (sim/intel.gd):
## the enemy's mix of infantry and vehicles, their guns, their upgrades.
##
## Every level thinks the same way. Lower levels hit softer and attack
## less often with smaller groups (Tables.AI_LEVELS).

const SECTOR := 8
const M_RECON := 0
const M_PROBE := 1
const M_DIVERSION := 2
const M_RAID := 3
const M_MAIN := 4
const MOTIVE: Array[String] = ["recon", "probe", "diversion", "raid", "main attack"]
## The order it researches in when nothing it has seen argues otherwise,
## by research key (see Tables.RESEARCH).
const RESEARCH_ORDER: Array[String] = ["contracts", "vests", "engines", "grid", "drills", "drill", "plating", "rangefinders",
	"marksman", "salvage", "ap", "shells", "medics", "concrete", "loaders", "workshops", "artillery", "assembly",
	"optics", "belts", "walls", "prefab", "signals", "rails"]
const SIEGE_HARD := 20   ## A weapon this hard-hitting with this reach counts as siege artillery.
const SIEGE_RANGE := 9

var side: int
var level: Dictionary
var level_index: int = 1            ## Which row of Tables.AI_LEVELS `level` is.
var home: Vector2i
var rally: Vector2i
var log: PackedStringArray = []     ## What it decided and why, newest last.
var launched: PackedInt32Array = [0, 0, 0, 0, 0]  ## Missions sent, by motive.
var known: Dictionary = {}          ## Enemy buildings it has seen: index -> [x, y, type, gen].
var threat: PackedInt32Array        ## Estimated enemy strength per sector, in money.
var seen_tick: PackedInt32Array     ## When each sector was last looked at, -1 never.
var missions: Array[Dictionary] = []
var seen_inf: int = 0
var seen_veh: int = 0
var seen_defence: int = 0
var seen_long: int = 0            ## Enemy artillery and marksmen known.
var researched: PackedStringArray = []  ## What it chose to research and why.
var sieges: int = 0               ## Times a main attack shelled guns before going in.
var stands: int = 0               ## Times a group stood and fought rather than run.
var detours: int = 0              ## Routes that went a longer way round to avoid known danger.

var _sw: int
var _sh: int
var _rng: int
var _offset: int
var _next_offensive: int = 0
var _last_main: int = 0  ## Tick of the last main attack (or of the start).
## Scouts and probes lost in a row. Each one makes it wait longer before
## sending the next, so it does not feed a stronger enemy one unit at a time.
var _setbacks: int = 0
var _field: int = 0       ## The largest enemy force its scouts have run into lately.
var _field_tick: int = -100000
var _next_recon: int = 0
var _poi: int = 0
var _assigned: Dictionary = {}
var _suspects: Array[Vector2i] = []
var _router: Pathfinder
## Stretches the time between offensives, in percent (a campaign level
## sets it; 100 is the level's own pace).
var tempo_pct: int = 100


func _init(side_index: int, level_index: int, wd: World) -> void:
	side = side_index
	level = Tables.AI_LEVELS[level_index]
	self.level_index = level_index
	_rng = 977 + side * 131 + level_index * 17
	_offset = side * 3
	home = wd.map.starts[side]
	var toward := Vector2i(signi(wd.w / 2 - home.x), signi(wd.h / 2 - home.y))
	rally = home + toward * 7
	_sw = (wd.w + SECTOR - 1) / SECTOR
	_sh = (wd.h + SECTOR - 1) / SECTOR
	threat.resize(_sw * _sh)
	seen_tick.resize(_sw * _sh)
	seen_tick.fill(-1)
	# A commander has a map: the other start positions are where to look.
	for k in wd.map.starts.size():
		if k != side:
			_suspects.append(wd.map.starts[k])
	_next_offensive = _tempo()


func _rand(n: int) -> int:
	_rng = (_rng * 1103515245 + 12345) & 0x7fffffff
	return (_rng >> 8) % n


## Least ticks between offensives at this level and campaign pace.
func _tempo() -> int:
	return int(level["tempo"]) * tempo_pct / 100


func _note(wd: World, text: String) -> void:
	log.append("%d:%02d %s" % [wd.tick / 600, (wd.tick / 10) % 60, text])
	if log.size() > 80:
		log.remove_at(0)


func _sector(x: int, y: int) -> int:
	return clampi(y / SECTOR, 0, _sh - 1) * _sw + clampi(x / SECTOR, 0, _sw - 1)


func maybe_think(wd: World) -> void:
	if (wd.tick + _offset) % int(level["think"]) == 0 and wd.s_alive[side] != 0:
		_think(wd)


# --- Knowledge ---------------------------------------------------------------

func _observe(wd: World) -> void:
	var team := wd.s_team[side]
	var vis := wd.vis[team]
	# Buildings: remember what is in view, forget what is seen to be gone.
	for b in wd.b_top:
		var alive := wd.b_hp[b] > 0 and wd.s_team[wd.b_side[b]] != team and wd.b_type[b] != Tables.B_WALL
		var c := wd.b_y[b] * wd.w + wd.b_x[b]
		if alive and vis[c] & World.VIS_NOW != 0:
			if not known.has(b) or int(known[b][3]) != wd.b_gen[b]:
				_note(wd, "spotted %s at %d,%d" % [Tables.BUILDINGS[wd.b_type[b]]["name"], wd.b_x[b], wd.b_y[b]])
			known[b] = [wd.b_x[b], wd.b_y[b], wd.b_type[b], wd.b_gen[b]]
	for b: int in known.keys():
		var k: Array = known[b]
		if vis[int(k[1]) * wd.w + int(k[0])] & World.VIS_NOW != 0:
			if wd.b_hp[b] <= 0 or wd.b_gen[b] != int(k[3]):
				known.erase(b)
	# A suspected position that is in plain view with nothing there is
	# struck off the list.
	if _suspects.size() > 1:
		for k in range(_suspects.size() - 1, -1, -1):
			var sus := _suspects[k]
			if vis[sus.y * wd.w + sus.x] & World.VIS_NOW != 0 and _nearest_known(wd, sus.x, sus.y).distance_squared_to(sus) > 100:
				_note(wd, "nothing at suspected position %d,%d" % [sus.x, sus.y])
				_suspects.remove_at(k)
				if _suspects.size() == 1:
					break
	# Units in view, summed per sector.
	var now: PackedInt32Array = []
	now.resize(_sw * _sh)
	var picture := wd.intel[team]
	seen_inf = picture.army_value(wd, Tables.KIND_INF)
	seen_veh = picture.army_value(wd, Tables.KIND_VEH)
	seen_long = picture.class_seen(Tables.U_ARTY) + picture.class_seen(Tables.U_MARKSMEN)
	for e in wd.u_top:
		if wd.u_hp[e] > 0 and wd.s_team[wd.u_side[e]] != team and wd.unit_seen(team, e):
			var cost := wd.uc_cost[wd.u_cls[e]]
			now[_sector(wd.u_x[e], wd.u_y[e])] += cost
	seen_defence = 0
	var defences: PackedInt32Array = []
	defences.resize(_sw * _sh)
	for b: int in known:
		var k: Array = known[b]
		if wd.bc_weapon[int(k[2])] >= 0:
			defences[_sector(k[0], k[1])] += wd.bc_cost[int(k[2])] * 2
			seen_defence += 1
	for sy in _sh:
		for sx in _sw:
			var s := sy * _sw + sx
			var cx := mini(sx * SECTOR + SECTOR / 2, wd.w - 1)
			var cy := mini(sy * SECTOR + SECTOR / 2, wd.h - 1)
			var looked := false
			for q: Vector2i in [Vector2i(0, 0), Vector2i(-2, -2), Vector2i(2, -2), Vector2i(-2, 2), Vector2i(2, 2)]:
				var qx := clampi(cx + q.x, 0, wd.w - 1)
				var qy := clampi(cy + q.y, 0, wd.h - 1)
				if vis[qy * wd.w + qx] & World.VIS_NOW != 0:
					looked = true
					break
			if looked:
				threat[s] = now[s] + defences[s]
				seen_tick[s] = wd.tick
			elif now[s] + defences[s] > threat[s]:
				threat[s] = now[s] + defences[s]


## Best guess of the enemy strength around a cell. Unseen ground near a
## suspected base is assumed to be defended.
func estimate(wd: World, x: int, y: int) -> int:
	var total := 0
	var sx0 := clampi(x / SECTOR, 0, _sw - 1)
	var sy0 := clampi(y / SECTOR, 0, _sh - 1)
	for sy in range(maxi(0, sy0 - 1), mini(_sh, sy0 + 2)):
		for sx in range(maxi(0, sx0 - 1), mini(_sw, sx0 + 2)):
			var s := sy * _sw + sx
			var share := 2 if (sx == sx0 and sy == sy0) else 1
			var v := threat[s]
			if seen_tick[s] < 0:
				v = 60
				for sus in _suspects:
					if absi(sus.x / SECTOR - sx) <= 1 and absi(sus.y / SECTOR - sy) <= 1:
						v = 250
			total += v * share / 2
	return total


func _value(wd: World, ids: PackedInt32Array) -> int:
	var v := 0
	for i in ids:
		if wd.u_hp[i] > 0 and wd.u_side[i] == side:
			v += wd.uc_cost[wd.u_cls[i]] * wd.u_hp[i] / wd.uc_hp[wd.u_cls[i]]
	return v


# --- Thinking ----------------------------------------------------------------

func _think(wd: World) -> void:
	_observe(wd)
	var counts: PackedInt32Array = []
	counts.resize(Tables.BUILDINGS.size())
	var constructing := false
	var hq := -1
	for b in wd.b_top:
		if wd.b_hp[b] > 0 and wd.b_side[b] == side:
			if wd.b_type[b] == Tables.B_WALL:
				continue
			counts[wd.b_type[b]] += 1
			if wd.b_done[b] == 0:
				constructing = true
			elif wd.b_type[b] == Tables.B_HQ and hq < 0:
				hq = b
	var army: PackedInt32Array = []
	for i in wd.u_top:
		if wd.u_hp[i] > 0 and wd.u_side[i] == side and wd.u_script[i] == 0:
			army.append(i)
	var money := wd.s_money[side]
	var minutes := wd.tick / 600

	# Construction, one site at a time.
	var want := -1
	if not constructing:
		want = _next_building(wd, counts, money, minutes)
		if want >= 0:
			var free_power := wd.s_supply[side] - wd.energy_demand(side)
			if wd.bc_energy[want] > free_power and want != Tables.B_POWER:
				want = Tables.B_POWER
			if not wd.building_unlocked(side, want):
				want = -1
		if want >= 0 and money >= wd.bc_cost[want]:
			var spot := _find_spot(wd, want, hq)
			if spot.x >= 0:
				wd.order_build(side, want, spot.x, spot.y)
				money -= wd.bc_cost[want]
				want = -1
	var reserve := 0
	if want >= 0 and army.size() >= 4 + minutes:
		reserve = wd.bc_cost[want]

	# Production and research. Costly things are decided first; what they
	# are still saving for is held back from the barracks, so a stream of
	# cheap soldiers can never starve the tanks, the artillery or the lab.
	var hold := 0
	var thin := army.size() < 6 + minutes * 2
	for pass_i in 2:
		for b in wd.b_top:
			if wd.b_hp[b] <= 0 or wd.b_side[b] != side or wd.b_done[b] == 0:
				continue
			var type := wd.b_type[b]
			if type == Tables.B_BARRACKS or type == Tables.B_WORKS:
				if (type == Tables.B_BARRACKS) != (pass_i == 1):
					continue
				if wd.b_rx[b] != rally.x or wd.b_ry[b] != rally.y:
					wd.order_rally(side, b, rally.x, rally.y)
				if wd.b_queue[b].is_empty() and wd.b_powered[b] != 0:
					var cls := _pick_unit(wd, type)
					if cls < 0:
						continue
					var cost := wd.price_unit(side, cls)
					if type == Tables.B_WORKS:
						if money >= cost + reserve:
							wd.order_train(side, b, cls)
							money -= cost
						else:
							hold += cost
					elif money >= cost + reserve + (0 if thin else hold):
						wd.order_train(side, b, cls)
						money -= cost
			elif type == Tables.B_LAB and pass_i == 0 and wd.b_queue[b].is_empty() and wd.b_powered[b] != 0 and minutes >= 2:
				var r := _pick_research(wd, b)
				if r >= 0:
					var cost: int = wd.research_cost(side, r)
					if money >= cost + reserve:
						wd.order_research(side, b, r)
						money -= cost
					elif army.size() >= 8:
						hold += cost / 2

	_run_missions(wd)

	# Who is free: alive, not on a mission.
	var free: PackedInt32Array = []
	for i in army:
		if not _assigned.has(i):
			free.append(i)

	# Defence comes first.
	var team := wd.s_team[side]
	var danger := Vector2i(-1, -1)
	var danger_value := 0
	for e in wd.u_top:
		if wd.u_hp[e] > 0 and wd.s_team[wd.u_side[e]] != team and wd.unit_seen(team, e):
			for b in wd.b_top:
				if wd.b_hp[b] > 0 and wd.b_side[b] == side and absi(wd.u_x[e] - wd.b_x[b]) <= 9 and absi(wd.u_y[e] - wd.b_y[b]) <= 9:
					danger = Vector2i(wd.u_x[e], wd.u_y[e])
					danger_value += wd.uc_cost[wd.u_cls[e]]
					break
	if danger.x >= 0:
		var idle: PackedInt32Array = []
		for i in free:
			if wd.u_order[i] == World.O_IDLE and wd.u_target[i] == -1:
				idle.append(i)
		if not idle.is_empty():
			wd.order_move(side, idle, danger.x, danger.y, true)
		# A serious attack on the base calls the strike groups home.
		if danger_value > _value(wd, free) * 2:
			for m in missions:
				if int(m["kind"]) != M_RECON and int(m["state"]) != 9:
					_note(wd, "%s recalled to defend the base" % MOTIVE[int(m["kind"])])
					_retreat(wd, m, false)
		return

	_plan(wd, free)


## The opening: until the other side has a building of its own finished
## (beyond its High Command and walls), nothing but a stray soldier goes
## out. No vehicles, no attack in force. A ruling of the game, not
## something the opponent sees.
func _opening(wd: World) -> bool:
	var team := wd.s_team[side]
	for b in wd.b_top:
		if wd.b_hp[b] > 0 and wd.b_done[b] != 0 and wd.s_team[wd.b_side[b]] != team:
			var t := wd.b_type[b]
			if t != Tables.B_HQ and t != Tables.B_WALL:
				return false
	return true


## Decide what to send next, and why.
func _plan(wd: World, free: PackedInt32Array) -> void:
	var opening := _opening(wd)
	if opening:
		var foot: PackedInt32Array = []
		for i in free:
			if wd.uc_kind[wd.u_cls[i]] == Tables.KIND_INF:
				foot.append(i)
		free = foot
	var has_main := false
	var has_recon := false
	var has_probe := false
	for m in missions:
		match int(m["kind"]):
			M_MAIN: has_main = true
			M_RECON: has_recon = true
			M_PROBE: has_probe = true
	var force: int = level["force"]

	# 1. Eyes first. Without knowledge nothing else is worth sending.
	if not has_recon and wd.tick >= _next_recon and not free.is_empty():
		var scout := _fastest(wd, free, 1)
		var goal := _next_poi(wd)
		_launch(wd, M_RECON, scout, goal, goal, "look at %d,%d (%s)" % [goal.x, goal.y, "never seen" if seen_tick[_sector(goal.x, goal.y)] < 0 else "stale"])
		_next_recon = wd.tick + _tempo() / 2
		return
	if opening or wd.tick < _next_offensive or has_main:
		return
	var target := _weakest_target(wd)
	if target.x < 0:
		# Nothing found yet: test a suspected position with a small group.
		var guess := _suspects[_rand(_suspects.size())]
		# A field army met in the last three minutes sets the bar too.
		var field := _field if wd.tick - _field_tick <= 1800 else 0
		var blind_need := maxi(1400 * force / 100, field * 12 / 10)
		if _value(wd, free) >= blind_need and free.size() >= 8:
			# Strong and still blind: march on the likeliest position.
			_launch(wd, M_MAIN, free, guess, _approach(wd, guess, _rand(3) - 1), "no targets found, advancing in force on suspected base at %d,%d" % [guess.x, guess.y])
			_next_offensive = wd.tick + _tempo()
			_last_main = wd.tick
			_setbacks = 0
			return
		var probe := _cheapest(wd, free, 3)
		if field > _value(wd, probe) * 2 or _setbacks >= 2:
			return  # A probe would only feed them: gather instead.
		if not has_probe and free.size() >= 3:
			var sus := guess
			_launch(wd, M_PROBE, _cheapest(wd, free, 3), sus, _approach(wd, sus, _rand(3) - 1), "no targets known, testing suspected base at %d,%d" % [sus.x, sus.y])
			_next_offensive = wd.tick + _tempo()
		return
	var est := estimate(wd, target.x, target.y)
	var mine := _value(wd, free)
	var age := wd.tick - seen_tick[_sector(target.x, target.y)]
	# Waiting is not free: the defender digs in and builds. The longer since
	# the last real attack, the smaller the edge it insists on, from 1.3
	# times the estimate down to 0.9 after four rounds of its tempo.
	var waited := wd.tick - _last_main
	var edge := 13 - clampi(waited / maxi(1, _tempo()), 0, 4)
	var need := maxi(est * edge / 10, 500) * force / 100

	# 2. Enough to win where the estimate is lowest: attack for real, with
	#    a diversion on another side when there are units to spare.
	if mine >= need and free.size() >= 4:
		var flank := _best_flank(wd, target)
		var strike := free
		var feint := _fastest(wd, free, 2 + free.size() / 8)
		# A feint is a small part of the force, never the bulk of it.
		if free.size() >= 8 and _value(wd, feint) * 4 <= mine:
			var other := _other_target(wd, target)
			strike = PackedInt32Array()
			for i in free:
				if not feint.has(i):
					strike.append(i)
			_launch(wd, M_DIVERSION, feint, other, _approach(wd, other, -flank if flank != 0 else 1), "draw defenders to %d,%d before the main attack" % [other.x, other.y])
		_launch(wd, M_MAIN, strike, target, _approach(wd, target, flank),
			"estimate %d there, sending %d (%d units) from the %s%s" % [est, _value(wd, strike), strike.size(), ["left", "front", "right"][flank + 1],
			"" if edge >= 13 else "; waited %d s, time favours the defender" % (waited / 10)])
		_next_offensive = wd.tick + _tempo()
		_last_main = wd.tick
		_setbacks = 0
		return

	# 3. An economy building with little around it: raid it.
	var soft := _soft_target(wd)
	if soft.x >= 0 and free.size() >= 3 and estimate(wd, soft.x, soft.y) < 200:
		_launch(wd, M_RAID, _fastest(wd, free, mini(4, free.size())), soft, _approach(wd, soft, _rand(3) - 1), "lightly guarded economy at %d,%d" % [soft.x, soft.y])
		_next_offensive = wd.tick + _tempo()
		return

	# 4. Not strong enough and the picture is old: test it with a few
	#    units rather than guess.
	if not has_probe and free.size() >= 5 and age > 600:
		_launch(wd, M_PROBE, _cheapest(wd, free, 3), target, _approach(wd, target, _rand(3) - 1), "estimate %d at %d,%d is %d s old, testing it" % [est, target.x, target.y, age / 10])
		_next_offensive = wd.tick + _tempo() / 2


func _launch(wd: World, kind: int, ids: PackedInt32Array, target: Vector2i, stage: Vector2i, why: String) -> void:
	if ids.is_empty():
		return
	for i in ids:
		_assigned[i] = true
	var m := {"kind": kind, "ids": ids, "target": target, "stage": stage, "state": 0, "start": _value(wd, ids), "until": wd.tick + 400, "born": wd.tick}
	missions.append(m)
	launched[kind] += 1
	_note(wd, "%s: %s" % [MOTIVE[kind], why])
	# Recon runs straight there without picking fights. Everything else
	# gathers at a staging point first so it arrives together.
	if kind == M_RECON:
		wd.order_move(side, ids, target.x, target.y, false)
		m["state"] = 1
		m["until"] = wd.tick + 900
	else:
		var route := _route(wd, ids, target)
		if route.size() >= 2:
			m["route"] = route
			m["wp"] = 0
			m["stage"] = route[maxi(0, route.size() - 2)]
			m["until"] = wd.tick + 300 + route.size() * 120
			wd.order_move(side, ids, route[0].x, route[0].y, true)
		else:
			wd.order_move(side, ids, stage.x, stage.y, true)


## The way to a target that passes the least known danger. Returns a list
## of waypoints ending near the target; empty if no better than straight.
func _route(wd: World, ids: PackedInt32Array, target: Vector2i) -> Array[Vector2i]:
	if _router == null:
		_router = Pathfinder.new(wd.w, wd.h)
	var wheels := false
	var start := Vector2i.ZERO
	for i in ids:
		start += Vector2i(wd.u_x[i], wd.u_y[i])
		if wd.uc_kind[wd.u_cls[i]] == Tables.KIND_VEH:
			wheels = true
	start /= ids.size()
	var base := wd.cost_veh if wheels else wd.cost_inf
	var cost := base.duplicate()
	var blocked: PackedInt32Array = []
	blocked.resize(wd.w * wd.h)
	# Only buildings it knows of stand in the way or threaten the way.
	for b in wd.b_top:
		if wd.b_hp[b] > 0 and wd.b_side[b] == side:
			var size := wd.bc_size[wd.b_type[b]]
			for yy in range(wd.b_y[b], wd.b_y[b] + size):
				for xx in range(wd.b_x[b], wd.b_x[b] + size):
					blocked[yy * wd.w + xx] = 1
	for b: int in known:
		var k: Array = known[b]
		var type: int = k[2]
		var size := wd.bc_size[type]
		for yy in range(int(k[1]), int(k[1]) + size):
			for xx in range(int(k[0]), int(k[0]) + size):
				blocked[yy * wd.w + xx] = 1
		var wid := wd.bc_weapon[type]
		if wid < 0 or maxi(absi(int(k[0]) - target.x), absi(int(k[1]) - target.y)) <= 6:
			continue  # Guns at the target itself are the fight, not the road.
		var r := wd.wp_range[wid] + 2
		for yy in range(maxi(0, int(k[1]) - r), mini(wd.h, int(k[1]) + r + 1)):
			for xx in range(maxi(0, int(k[0]) - r), mini(wd.w, int(k[0]) + r + 1)):
				var c := yy * wd.w + xx
				if cost[c] != 0:
					cost[c] += 14
	# Sectors where units were lost or enemies stand cost more to cross.
	for sy in _sh:
		for sx in _sw:
			var extra := mini(threat[sy * _sw + sx] / 60, 12)
			if extra <= 0 or (absi(sx - target.x / SECTOR) <= 1 and absi(sy - target.y / SECTOR) <= 1):
				continue
			for yy in range(sy * SECTOR, mini(wd.h, (sy + 1) * SECTOR)):
				for xx in range(sx * SECTOR, mini(wd.w, (sx + 1) * SECTOR)):
					var c := yy * wd.w + xx
					if cost[c] != 0:
						cost[c] += extra
	var goal := wd.free_cell_near(target.x, target.y, Tables.KIND_VEH if wheels else Tables.KIND_INF, 6)
	if goal < 0:
		return []
	var empty: PackedByteArray = []
	var safe := _router.find(cost, blocked, empty, start.x, start.y, goal % wd.w, goal / wd.w)
	if safe.size() < 6:
		return []
	var direct := _router.find(base, blocked, empty, start.x, start.y, goal % wd.w, goal / wd.w)
	var out: Array[Vector2i] = []
	var k := 9
	while k < safe.size() - 5:
		out.append(Vector2i(safe[k] % wd.w, safe[k] / wd.w))
		k += 10
	out.append(Vector2i(goal % wd.w, goal / wd.w))
	if safe.size() > direct.size() + 8 and not direct.is_empty():
		detours += 1
		var mid := safe[safe.size() / 2]
		_note(wd, "route: going round by %d,%d, %d steps instead of %d, to stay out of reach of known guns" % [mid % wd.w, mid / wd.w, safe.size(), direct.size()])
	return out


func _retreat(wd: World, m: Dictionary, learned: bool) -> void:
	var ids: PackedInt32Array = m["ids"]
	var alive: PackedInt32Array = []
	for i in ids:
		if wd.u_hp[i] > 0 and wd.u_side[i] == side:
			alive.append(i)
	if learned:
		# What was lost is the measure of what is there.
		var t: Vector2i = m["target"]
		var lost := int(m["start"]) - _value(wd, alive)
		var s := _sector(t.x, t.y)
		threat[s] = maxi(threat[s], lost * 12 / 10)
		seen_tick[s] = wd.tick
	if not alive.is_empty():
		wd.order_move(side, alive, rally.x, rally.y, false)
		wd.shout(side, alive, 0)
	m["state"] = 9


func _run_missions(wd: World) -> void:
	var keep: Array[Dictionary] = []
	for m in missions:
		var ids: PackedInt32Array = m["ids"]
		var alive: PackedInt32Array = []
		for i in ids:
			if wd.u_hp[i] > 0 and wd.u_side[i] == side:
				alive.append(i)
			else:
				_assigned.erase(i)
		m["ids"] = alive
		var kind: int = m["kind"]
		var state: int = m["state"]
		var target: Vector2i = m["target"]
		var value := _value(wd, alive)
		if alive.is_empty():
			if state != 9:
				var s := _sector(target.x, target.y)
				threat[s] = maxi(threat[s], int(m["start"]) * 12 / 10)
				_note(wd, "%s wiped out, estimate there raised to %d" % [MOTIVE[kind], threat[s]])
				if kind == M_RECON or kind == M_PROBE:
					_setbacks = mini(_setbacks + 1, 4)
					var hold := wd.tick + _tempo() * _setbacks / 2
					_next_recon = maxi(_next_recon, hold)
					_next_offensive = maxi(_next_offensive, hold)
					if _setbacks >= 2:
						_note(wd, "lost %d in a row: holding back and gathering before trying again" % _setbacks)
			continue
		if state == 9:
			# Heading home: done once every survivor has stopped.
			var back := true
			for i in alive:
				if wd.u_order[i] != World.O_IDLE:
					back = false
					break
			if back:
				for i in alive:
					_assigned.erase(i)
				continue
			if _foe_near(wd, alive, 4) > 0 and not _can_escape(wd, alive):
				m["state"] = 8
				_note(wd, "%s cannot shake its pursuers: last stand" % MOTIVE[kind])
				wd.order_move(side, alive, _foe_at.x, _foe_at.y, true)
				wd.shout(side, alive, 1)
			keep.append(m)
			continue
		# Pull back when most of the group is gone. A diversion and a recon
		# give up sooner: their job is to come back.
		var floor_pct := 45
		if kind == M_RECON:
			floor_pct = 70
		elif kind == M_DIVERSION or kind == M_PROBE:
			floor_pct = 55
		if state == 8:
			# Last stand: fight where it stands. If the enemy is gone, slip away.
			if _foe_near(wd, alive, 9) == 0:
				_note(wd, "%s survived its last stand, withdrawing" % MOTIVE[kind])
				_retreat(wd, m, true)
			else:
				var idle_now: PackedInt32Array = []
				for i in alive:
					if wd.u_order[i] == World.O_IDLE and wd.u_target[i] == -1:
						idle_now.append(i)
				if not idle_now.is_empty():
					wd.order_move(side, idle_now, _foe_at.x, _foe_at.y, true)
			keep.append(m)
			continue
		if value * 100 < int(m["start"]) * floor_pct:
			_pull_back(wd, m, alive, "%d of %d left" % [value, int(m["start"])])
			keep.append(m)
			continue
		if kind == M_RECON:
			var i := alive[0]
			var foe := _foe_near(wd, alive, 8)
			var looked := seen_tick[_sector(target.x, target.y)] > int(m["born"])
			if foe > 0 and foe * 10 > value * 8:
				# Outmatched: the job is to report, not to die.
				_note(wd, "recon met %d near %d,%d" % [foe, _foe_at.x, _foe_at.y])
				if wd.tick - _field_tick > 1800:
					_field = 0
				_field = maxi(_field, foe)
				_field_tick = wd.tick
				_pull_back(wd, m, alive, "outmatched")
			elif foe > 0:
				# Something it can beat: shoot it.
				if state != 2:
					m["state"] = 2
					_note(wd, "recon engages a weaker enemy at %d,%d" % [_foe_at.x, _foe_at.y])
					wd.order_move(side, alive, _foe_at.x, _foe_at.y, true)
			elif looked or wd.tick >= int(m["until"]):
				_note(wd, "recon back from %d,%d: estimate %d" % [target.x, target.y, estimate(wd, target.x, target.y)])
				_setbacks = 0
				_retreat(wd, m, false)
			elif state == 2 or wd.u_order[i] == World.O_IDLE:
				m["state"] = 1
				wd.order_move(side, alive, target.x, target.y, false)
			keep.append(m)
			continue
		if state == 0 and m.has("route"):
			var route: Array = m["route"]
			var wp: int = m["wp"]
			if wp < route.size() - 2:
				var here: Vector2i = route[wp]
				var arrived := 0
				for i in alive:
					if absi(wd.u_x[i] - here.x) <= 5 and absi(wd.u_y[i] - here.y) <= 5:
						arrived += 1
				if arrived * 10 >= alive.size() * 6:
					m["wp"] = wp + 1
					var nxt: Vector2i = route[wp + 1]
					wd.order_move(side, alive, nxt.x, nxt.y, true)
				else:
					var stray: PackedInt32Array = []
					for i in alive:
						if wd.u_order[i] == World.O_IDLE and wd.u_target[i] == -1 and (absi(wd.u_x[i] - here.x) > 5 or absi(wd.u_y[i] - here.y) > 5):
							stray.append(i)
					if not stray.is_empty():
						wd.order_move(side, stray, here.x, here.y, true)
				if wd.tick < int(m["until"]):
					keep.append(m)
					continue
		if state == 0:
			var stage: Vector2i = m["stage"]
			var near := 0
			for i in alive:
				if absi(wd.u_x[i] - stage.x) <= 6 and absi(wd.u_y[i] - stage.y) <= 6:
					near += 1
			if near * 10 >= alive.size() * 7 or wd.tick >= int(m["until"]):
				# A last look before committing: call it off if the place
				# turned out stronger than what was sent.
				var est := estimate(wd, target.x, target.y)
				if kind == M_MAIN and est > value * 2:
					_note(wd, "main attack called off: estimate %d against %d" % [est, value])
					_retreat(wd, m, false)
				elif kind == M_MAIN and _siege(wd, m, alive):
					m["state"] = 3
					m["until"] = wd.tick + 1200
				else:
					m["state"] = 1
					m["until"] = wd.tick + 1500
					wd.order_move(side, alive, target.x, target.y, true)
			keep.append(m)
			continue
		if state == 3:
			# Besieging: keep shelling gun after gun, then go in.
			if wd.tick >= int(m["until"]) or not _siege(wd, m, alive):
				_note(wd, "main attack: the guns are down or the siege has run long, going in")
				m["state"] = 1
				m["until"] = wd.tick + 1500
				wd.order_move(side, alive, target.x, target.y, true)
			keep.append(m)
			continue
		# Pressing the attack: keep idle members moving to the next target.
		var loose: PackedInt32Array = []
		for i in alive:
			if wd.u_order[i] == World.O_IDLE and wd.u_target[i] == -1:
				loose.append(i)
		if not loose.is_empty():
			if kind == M_MAIN or kind == M_RAID:
				var next := _nearest_known(wd, wd.u_x[loose[0]], wd.u_y[loose[0]])
				if next.x >= 0:
					m["target"] = next
					wd.order_move(side, loose, next.x, next.y, true)
				elif loose.size() == alive.size():
					_note(wd, "%s finished: nothing in sight" % MOTIVE[kind])
					_retreat(wd, m, false)
			elif loose.size() == alive.size() or wd.tick >= int(m["until"]):
				# A probe or diversion that met nothing has learned that.
				_note(wd, "%s met little at %d,%d" % [MOTIVE[kind], target.x, target.y])
				_retreat(wd, m, false)
		keep.append(m)
	missions = keep


## Pull back if the group can get away. If what chases it is as fast or
## faster, running only means dying with its back turned: stand and fight.
func _pull_back(wd: World, m: Dictionary, alive: PackedInt32Array, why: String) -> void:
	var kind: int = m["kind"]
	if _can_escape(wd, alive):
		_note(wd, "%s pulls back, %s" % [MOTIVE[kind], why])
		_retreat(wd, m, true)
	else:
		m["state"] = 8
		stands += 1
		_foe_near(wd, alive, 9)
		_note(wd, "%s cannot outrun the enemy, %s: last stand" % [MOTIVE[kind], why])
		wd.order_move(side, alive, _foe_at.x, _foe_at.y, true)
		wd.shout(side, alive, 1)


var _foe_at: Vector2i


## Value of the enemy units in view within reach of the group. Leaves the
## position of the nearest one in _foe_at.
func _foe_near(wd: World, ids: PackedInt32Array, reach: int) -> int:
	var team := wd.s_team[side]
	var total := 0
	var best := 1 << 30
	for e in wd.u_top:
		if wd.u_hp[e] <= 0 or wd.s_team[wd.u_side[e]] == team or not wd.unit_seen(team, e):
			continue
		for i in ids:
			var d := maxi(absi(wd.u_x[e] - wd.u_x[i]), absi(wd.u_y[e] - wd.u_y[i]))
			if d <= reach:
				total += wd.uc_cost[wd.u_cls[e]] * wd.u_hp[e] / wd.uc_hp[wd.u_cls[e]]
				if d < best:
					best = d
					_foe_at = Vector2i(wd.u_x[e], wd.u_y[e])
				break
	return total


## Would this unit live through a run for home? Adds up, for every enemy
## that can reach it, the damage per tick that enemy does to it times the
## ticks it stays in reach: a gun in a building until the unit walks out of
## its range, a unit that is as fast or faster for the whole way back.
func _survives_run(wd: World, i: int) -> bool:
	var team := wd.s_team[side]
	var cls := wd.u_cls[i]
	var inf := wd.uc_kind[cls] == Tables.KIND_INF
	var armour := wd.unit_armour(i)
	var period := wd.uc_period[cls]
	var x := wd.u_x[i]
	var y := wd.u_y[i]
	var way_home := (absi(x - rally.x) + absi(y - rally.y)) * period / 10
	var pack := wd.u_dep[i] / 2
	var expected := 0
	for e in wd.u_top:
		if wd.u_hp[e] <= 0 or wd.s_team[wd.u_side[e]] == team or not wd.unit_seen(team, e):
			continue
		var wid := wd.uc_weapon[wd.u_cls[e]]
		var reach := wd.wp_range[wid]
		var d := maxi(absi(wd.u_x[e] - x), absi(wd.u_y[e] - y))
		if d > reach + 2:
			continue
		var hit := Tables.damage((wd.wp_soft[wid] if inf else wd.wp_hard[wid]) * wd.s_dmg_pct[wd.u_side[e]] / 100, armour) * wd.wp_salvo[wid]
		var ticks := pack + maxi(0, reach - d + 1) * period / 10
		if wd.uc_period[wd.u_cls[e]] <= period and wd.uc_deploy[wd.u_cls[e]] == 0:
			ticks = pack + mini(way_home, 150)
		expected += hit * ticks / wd.wp_reload[wid]
	for b: int in known:
		var k: Array = known[b]
		var wid := wd.bc_weapon[int(k[2])]
		if wid < 0 or wd.b_hp[b] <= 0:
			continue
		var reach := wd.wp_range[wid]
		var d := maxi(absi(int(k[0]) - x), absi(int(k[1]) - y))
		if d > reach + 1:
			continue
		var hit := Tables.damage((wd.wp_soft[wid] if inf else wd.wp_hard[wid]) * wd.s_dmg_pct[wd.b_side[b]] / 100, armour)
		expected += hit * (pack + (reach - d + 1) * period / 10) / wd.wp_reload[wid]
	return expected * 100 < wd.u_hp[i] * 85


## True when at least half the group, by value, would make it home.
func _can_escape(wd: World, ids: PackedInt32Array) -> bool:
	var total := 0
	var saved := 0
	for i in ids:
		var v := wd.uc_cost[wd.u_cls[i]] * wd.u_hp[i] / wd.uc_hp[wd.u_cls[i]]
		total += v
		if _survives_run(wd, i):
			saved += v
	return saved * 2 >= total


## Known enemy guns near a place, nearest to a point first. -1 if none.
func _gun_near(wd: World, at: Vector2i, reach: int, from: Vector2i) -> int:
	var best := -1
	var best_d := 1 << 30
	for b: int in known:
		var k: Array = known[b]
		if wd.bc_weapon[int(k[2])] < 0 or wd.b_hp[b] <= 0:
			continue
		if maxi(absi(int(k[0]) - at.x), absi(int(k[1]) - at.y)) > reach:
			continue
		var d := absi(int(k[0]) - from.x) + absi(int(k[1]) - from.y)
		if d < best_d:
			best_d = d
			best = b
	return best


func _is_siege(wd: World, i: int) -> bool:
	var wid := wd.uc_weapon[wd.u_cls[i]]
	return wd.wp_range[wid] >= SIEGE_RANGE and wd.wp_hard[wid] >= SIEGE_HARD


## Lay siege: artillery fires on the nearest known gun from beyond its
## reach, everyone else holds just outside. Returns false when there is
## nothing to besiege or nothing to do it with.
func _siege(wd: World, m: Dictionary, alive: PackedInt32Array) -> bool:
	var target: Vector2i = m["target"]
	var guns: PackedInt32Array = []
	var rest: PackedInt32Array = []
	var centre := Vector2i.ZERO
	for i in alive:
		if _is_siege(wd, i):
			guns.append(i)
		else:
			rest.append(i)
		centre += Vector2i(wd.u_x[i], wd.u_y[i])
	centre /= alive.size()
	if guns.is_empty():
		return false
	var gun := _gun_near(wd, target, 11, centre)
	if gun < 0:
		gun = _gun_near(wd, centre, 12, centre)
	if gun < 0:
		return false
	var k: Array = known[gun]
	var gun_at := Vector2i(k[0], k[1])
	if int(m.get("sieging", -1)) != gun:
		m["sieging"] = gun
		sieges += 1
		_note(wd, "main attack lays siege to the %s at %d,%d: %d guns shell it, %d units hold out of reach" % [
			Tables.BUILDINGS[int(k[2])]["name"], gun_at.x, gun_at.y, guns.size(), rest.size()])
		wd.order_attack(side, guns, World.BLD_REF + gun)
		# The rest wait a safe distance back along the way they came.
		var reach := wd.wp_range[wd.bc_weapon[int(k[2])]] + 3
		var back := Vector2(centre - gun_at)
		if back.length() < 0.5:
			back = Vector2(home - gun_at)
		var hold := gun_at + Vector2i(back.normalized() * float(reach))
		if not rest.is_empty():
			wd.order_move(side, rest, clampi(hold.x, 1, wd.w - 2), clampi(hold.y, 1, wd.h - 2), false)
	else:
		var idle_guns: PackedInt32Array = []
		for i in guns:
			if wd.u_order[i] == World.O_IDLE and wd.u_target[i] == -1:
				idle_guns.append(i)
		if not idle_guns.is_empty():
			wd.order_attack(side, idle_guns, World.BLD_REF + gun)
	return true


## What to research next, scored by what is known of the enemy.
func _pick_research(wd: World, lab: int) -> int:
	var team := wd.s_team[side]
	var picture := wd.intel[team]
	var foe := -1
	for s2 in wd.n_sides:
		if wd.s_team[s2] != team:
			foe = s2
			break
	var best := -1
	var best_score: int = -(1 << 30)
	var why := ""
	for rank in RESEARCH_ORDER.size():
		var r := Tables.res(RESEARCH_ORDER[rank])
		if r < 0 or wd.research_error(side, lab, r) != "":
			continue
		var score := 100 - rank * 3
		var reason := "next in line"
		var key: String = Tables.RESEARCH[r]["key"]
		var vs_armour := seen_veh > seen_inf and seen_veh > 0
		var vs_infantry := seen_inf >= seen_veh and seen_inf > 0
		if vs_armour and key in ["plating", "loaders", "shells"]:
			score += 60
			reason = "enemy fields mostly vehicles"
		if vs_infantry and key in ["vests", "medics", "ap", "drills", "rangefinders", "belts"]:
			score += 60
			reason = "enemy fields mostly infantry"
		if seen_long > 0 and key in ["engines", "optics"]:
			score += 45
			reason = "enemy has long-range units: close the distance faster"
		if seen_defence >= 2 and key in ["artillery", "shells", "rails"]:
			score += 50
			reason = "enemy guns found: outrange them"
		if foe >= 0:
			if picture.knows_tech(foe, Tables.res("vests")) and key == "ap":
				score += 70
				reason = "enemy infantry wear armour"
			if picture.knows_tech(foe, Tables.res("plating")) and key in ["shells", "loaders"]:
				score += 70
				reason = "enemy vehicles are up-armoured"
			if (picture.knows_tech(foe, Tables.res("optics")) or picture.knows_tech(foe, Tables.res("ap"))) and key in ["vests", "medics"]:
				score += 55
				reason = "enemy infantry shoot further and harder"
			if (picture.knows_tech(foe, Tables.res("shells")) or picture.knows_tech(foe, Tables.res("loaders"))) and key in ["plating", "concrete"]:
				score += 55
				reason = "enemy guns hit harder"
		if wd.s_lost[side] > wd.s_kills[side] + 6 and key in ["medics", "workshops"]:
			score += 35
			reason = "losing more than it kills: keep units alive"
		if score > best_score:
			best_score = score
			best = r
			why = reason
	if best >= 0:
		var line := "%s (%s)" % [Tables.RESEARCH[best]["name"], why]
		if researched.is_empty() or researched[researched.size() - 1] != line:
			researched.append(line)
			_note(wd, "research: " + line)
	return best


# --- Choosing ----------------------------------------------------------------

func _fastest(wd: World, from: PackedInt32Array, n: int) -> PackedInt32Array:
	var list: Array[int] = []
	for i in from:
		list.append(wd.uc_period[wd.u_cls[i]] * 1000 + i)
	list.sort()
	var out: PackedInt32Array = []
	for k in mini(n, list.size()):
		out.append(list[k] % 1000)
	return out


func _cheapest(wd: World, from: PackedInt32Array, n: int) -> PackedInt32Array:
	var list: Array[int] = []
	for i in from:
		list.append(wd.uc_cost[wd.u_cls[i]] * 1000 + i)
	list.sort()
	var out: PackedInt32Array = []
	for k in mini(n, list.size()):
		out.append(list[k] % 1000)
	return out


## Places worth looking at, least recently seen first.
func _next_poi(wd: World) -> Vector2i:
	var pois: Array[Vector2i] = []
	pois.append_array(_suspects)
	pois.append(Vector2i(wd.w / 2, wd.h / 2))
	for b: int in known:
		pois.append(Vector2i(known[b][0], known[b][1]))
	var best := pois[0]
	var best_t := 1 << 30
	for k in pois.size():
		var p := pois[(k + _poi) % pois.size()]
		var t := seen_tick[_sector(p.x, p.y)]
		if t < best_t:
			best_t = t
			best = p
	_poi += 1
	return best


## The known building where an attack is most likely to pay: weakly held,
## and worth more if it is a command post, a plant or a factory.
func _weakest_target(wd: World) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_score := 1 << 30
	for b: int in known:
		var k: Array = known[b]
		var type: int = k[2]
		var score := estimate(wd, k[0], k[1]) + (absi(int(k[0]) - rally.x) + absi(int(k[1]) - rally.y)) * 4
		if type == Tables.B_HQ:
			score -= 200
		elif type == Tables.B_POWER or type == Tables.B_WORKS or type == Tables.B_BARRACKS:
			score -= 120
		if score < best_score:
			best_score = score
			best = Vector2i(k[0], k[1])
	return best


func _soft_target(wd: World) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_e := 1 << 30
	for b: int in known:
		var k: Array = known[b]
		var type: int = k[2]
		if type == Tables.B_POWER or type == Tables.B_HQ or type == Tables.B_LAB:
			var e := estimate(wd, k[0], k[1])
			if e < best_e:
				best_e = e
				best = Vector2i(k[0], k[1])
	return best


## Somewhere far from the real target for the diversion to strike.
func _other_target(wd: World, target: Vector2i) -> Vector2i:
	var best := target
	var best_d := -1
	for b: int in known:
		var k: Array = known[b]
		var d := absi(int(k[0]) - target.x) + absi(int(k[1]) - target.y)
		if d > best_d:
			best_d = d
			best = Vector2i(k[0], k[1])
	if best_d < 10:
		# Everything known is in one place: feint at its far side.
		var across := Vector2i(target.y - home.y, -(target.x - home.x))
		best = Vector2i(clampi(target.x + signi(across.x) * 10, 2, wd.w - 3), clampi(target.y + signi(across.y) * 10, 2, wd.h - 3))
	return best


func _nearest_known(_wd: World, x: int, y: int) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_d := 1 << 30
	for b: int in known:
		var k: Array = known[b]
		var d := absi(int(k[0]) - x) + absi(int(k[1]) - y)
		if d < best_d:
			best_d = d
			best = Vector2i(k[0], k[1])
	return best


## A staging point short of the target, straight on (0) or off to one
## side (-1, 1), so groups arrive from different directions.
func _approach(wd: World, target: Vector2i, flank: int) -> Vector2i:
	var dx := target.x - home.x
	var dy := target.y - home.y
	var px := home.x + dx * 62 / 100 + (-dy) * flank * 28 / 100
	var py := home.y + dy * 62 / 100 + dx * flank * 28 / 100
	return Vector2i(clampi(px, 2, wd.w - 3), clampi(py, 2, wd.h - 3))


## The side whose staging ground looks least defended.
func _best_flank(wd: World, target: Vector2i) -> int:
	var best := 0
	var best_e := 1 << 30
	for f: int in [0, -1, 1]:
		var p := _approach(wd, target, f)
		var e := estimate(wd, p.x, p.y) + estimate(wd, (p.x + target.x) / 2, (p.y + target.y) / 2) + _rand(40)
		if e < best_e:
			best_e = e
			best = f
	return best


func _next_building(wd: World, n: PackedInt32Array, money: int, minutes: int) -> int:
	if _ok(wd, Tables.B_POWER) and n[Tables.B_POWER] == 0:
		return Tables.B_POWER
	if _ok(wd, Tables.B_BARRACKS) and n[Tables.B_BARRACKS] == 0:
		return Tables.B_BARRACKS
	if _ok(wd, Tables.B_WORKS) and n[Tables.B_WORKS] == 0:
		return Tables.B_WORKS
	if _ok(wd, Tables.B_BUNKER) and n[Tables.B_BUNKER] == 0:
		return Tables.B_BUNKER
	if _ok(wd, Tables.B_POST) and wd.s_units[side] >= wd.unit_cap(side) - 8 and wd.unit_cap(side) < Tables.UNIT_CAP_MAX:
		return Tables.B_POST
	if _ok(wd, Tables.B_TOWER) and n[Tables.B_TOWER] == 0:
		return Tables.B_TOWER
	if _ok(wd, Tables.B_LAB) and n[Tables.B_LAB] == 0:
		return Tables.B_LAB
	# Defences answer what has actually been seen coming.
	if _ok(wd, Tables.B_TURRET) and n[Tables.B_TURRET] == 0 and (seen_veh > 0 or minutes >= 6):
		return Tables.B_TURRET
	if _ok(wd, Tables.B_BARRACKS) and n[Tables.B_BARRACKS] < 2 and minutes >= 5:
		return Tables.B_BARRACKS
	if _ok(wd, Tables.B_WORKS) and n[Tables.B_WORKS] < 2 and money > 1200:
		return Tables.B_WORKS
	if _ok(wd, Tables.B_BUNKER) and n[Tables.B_BUNKER] + n[Tables.B_TURRET] < 5 and money > 1500:
		return Tables.B_TURRET if seen_veh > seen_inf and _ok(wd, Tables.B_TURRET) else Tables.B_BUNKER
	return -1


## Whether this battle lets it build that at all.
func _ok(wd: World, type: int) -> bool:
	return wd.building_allowed(side, type) and wd.under_cap(side, type)


## Builds what counters the enemy it has seen, with scouts for its eyes.
func _pick_unit(wd: World, type: int) -> int:
	var roll := _rand(100)
	var vs_armour := seen_veh > seen_inf
	if type == Tables.B_BARRACKS:
		if wd.unit_unlocked(side, Tables.U_MARKSMEN) and roll < 15:
			return Tables.U_MARKSMEN
		if not wd.unit_unlocked(side, Tables.U_ROCKETS):
			return Tables.U_RIFLES
		return Tables.U_ROCKETS if roll < (70 if vs_armour else 40) else Tables.U_RIFLES
	var scouts := 0
	for i in wd.u_top:
		if wd.u_hp[i] > 0 and wd.u_side[i] == side and wd.u_cls[i] == Tables.U_SCOUT:
			scouts += 1
	if scouts < 2 and wd.unit_unlocked(side, Tables.U_SCOUT):
		return Tables.U_SCOUT
	if wd.unit_unlocked(side, Tables.U_ARTY) and seen_defence >= 1:
		var arty := 0
		for i in wd.u_top:
			if wd.u_hp[i] > 0 and wd.u_side[i] == side and wd.u_cls[i] == Tables.U_ARTY:
				arty += 1
		if arty < 2 + mini(seen_defence / 2, 3):
			return Tables.U_ARTY
	if roll < (35 if vs_armour else 60) and wd.unit_unlocked(side, Tables.U_IFV):
		return Tables.U_IFV
	if wd.unit_unlocked(side, Tables.U_TANK):
		return Tables.U_TANK
	for cls: int in [Tables.U_IFV, Tables.U_SCOUT]:
		if wd.unit_unlocked(side, cls):
			return cls
	return -1


## Searches rings around the main command post for a legal site with a
## one-cell lane around it. Defences go on the side facing the middle.
func _find_spot(wd: World, type: int, hq: int) -> Vector2i:
	var origin := home
	if hq >= 0:
		origin = Vector2i(wd.b_x[hq] + 1, wd.b_y[hq] + 1)
	var size := wd.bc_size[type]
	var defence := wd.bc_weapon[type] >= 0
	var r_from := 3
	var r_to := 12
	if defence:
		r_from = 5
	var mid := Vector2i(wd.w / 2, wd.h / 2)
	for r in range(r_from, r_to + 1):
		var best := Vector2i(-1, -1)
		var best_score := 1 << 30
		for yy in range(origin.y - r, origin.y + r + 1):
			for xx in range(origin.x - r, origin.x + r + 1):
				if maxi(absi(xx - origin.x), absi(yy - origin.y)) != r:
					continue
				if not wd.lane_clear(xx, yy, size):
					continue
				if wd.place_error(side, type, xx, yy) != "":
					continue
				var score := _rand(6)
				if defence:
					score += absi(xx - mid.x) + absi(yy - mid.y)
				if score < best_score:
					best_score = score
					best = Vector2i(xx, yy)
		if best.x >= 0:
			return best
	return Vector2i(-1, -1)
