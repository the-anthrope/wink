class_name Intel
extends RefCounted
## What one team knows about its enemies. Nothing gets in here except
## through that team's own eyes, and every fact ages.
##
## Three kinds of fact:
##   units      each enemy unit seen: class, where, when
##   buildings  each enemy building seen: type, where, when
##   tech       research the enemy has finished, learned by category:
##              infantry upgrades show on infantry seen up close, vehicle
##              upgrades on vehicles seen up close, defence and building
##              upgrades on those structures. Economy research shows on
##              nothing in the field: only a close look at a Research Lab
##              reveals it, and it reveals everything else as well.
##
## Confidence is 100 when a fact is seen and falls in a straight line to 0
## over its lifetime (Tables.INTEL_*). A unit sighting is dropped at 0.
## A building is kept (buildings do not walk off) but its confidence floors
## at Tables.INTEL_BLD_FLOOR. Research once learned stays true; what ages is
## how up to date the picture of that category is.

const CATS: Array[String] = ["inf", "veh", "def", "bld", "eco"]
const CAT_NAMES: Array[String] = ["Infantry upgrades", "Vehicle upgrades", "Defence upgrades", "Building upgrades", "Economy and logistics"]

var team: int
var units: Dictionary = {}     ## enemy unit index -> [gen, cls, side, x, y, tick]
var blds: Dictionary = {}      ## enemy building index -> [gen, type, side, x, y, tick]
var tech: Dictionary = {}      ## side * 100 + research -> tick learned
var checked: Dictionary = {}   ## side * 8 + category -> tick that category was last verified
var news: Array = []           ## [side, research] just learned; the world turns these into events


func _init(team_index: int) -> void:
	team = team_index


static func confidence(age: int, life: int, floor_pct: int = 0) -> int:
	return clampi(100 - age * 100 / life, floor_pct, 100)


func update(wd: World) -> void:
	var vis := wd.vis[team]
	var now := wd.tick
	for e in wd.u_top:
		if wd.u_hp[e] <= 0 or wd.s_team[wd.u_side[e]] == team or not wd.unit_seen(team, e):
			continue
		var cls := wd.u_cls[e]
		var side := wd.u_side[e]
		units[e] = [wd.u_gen[e], cls, side, wd.u_x[e], wd.u_y[e], now]
		if vis[wd.u_y[e] * wd.w + wd.u_x[e]] & World.VIS_CLOSE != 0:
			_verify(wd, side, 0 if wd.uc_kind[cls] == Tables.KIND_INF else 1)
	for b in wd.b_top:
		if wd.b_hp[b] <= 0 or wd.s_team[wd.b_side[b]] == team:
			continue
		var size := wd.bc_size[wd.b_type[b]]
		var c := (wd.b_y[b] + size / 2) * wd.w + wd.b_x[b] + size / 2
		if vis[c] & World.VIS_NOW == 0:
			continue
		var type := wd.b_type[b]
		var side := wd.b_side[b]
		blds[b] = [wd.b_gen[b], type, side, wd.b_x[b], wd.b_y[b], now]
		if wd.b_done[b] == 0:
			continue
		_verify(wd, side, 3)
		if wd.bc_weapon[type] >= 0:
			_verify(wd, side, 2)
		if type == Tables.B_LAB and vis[c] & World.VIS_CLOSE != 0:
			for cat in CATS.size():
				_verify(wd, side, cat)
	# Forget units whose sighting has gone stale, and anything seen to be gone.
	for e: int in units.keys():
		var rec: Array = units[e]
		if now - int(rec[5]) >= Tables.INTEL_UNIT_LIFE:
			units.erase(e)
		elif wd.u_hp[e] <= 0 or wd.u_gen[e] != int(rec[0]):
			if vis[int(rec[4]) * wd.w + int(rec[3])] & World.VIS_NOW != 0:
				units.erase(e)
	for b: int in blds.keys():
		var rec: Array = blds[b]
		if wd.b_hp[b] <= 0 or wd.b_gen[b] != int(rec[0]):
			if vis[int(rec[4]) * wd.w + int(rec[3])] & World.VIS_NOW != 0:
				blds.erase(b)


## The team has had a good look at one category of an enemy side: learn
## whatever research of that category it has finished.
func _verify(wd: World, side: int, cat: int) -> void:
	checked[side * 8 + cat] = wd.tick
	var res := wd.s_research[side]
	for r in Tables.RESEARCH.size():
		if res[r] == 2 and String(Tables.RESEARCH[r]["cat"]) == CATS[cat] and not tech.has(side * 100 + r):
			tech[side * 100 + r] = wd.tick
			news.append([side, r])


## The team saw this unit die (or killed it).
func unit_gone(e: int) -> void:
	units.erase(e)


func knows_tech(side: int, r: int) -> bool:
	return tech.has(side * 100 + r)


## Per unit class: [how many are known, average confidence].
func unit_counts(now: int) -> Array:
	var out: Array = []
	for cls in Tables.UNITS.size():
		out.append([0, 0])
	for e: int in units:
		var rec: Array = units[e]
		var row: Array = out[int(rec[1])]
		row[0] = int(row[0]) + 1
		row[1] = int(row[1]) + confidence(now - int(rec[5]), Tables.INTEL_UNIT_LIFE)
	for row: Array in out:
		if int(row[0]) > 0:
			row[1] = int(row[1]) / int(row[0])
	return out


## Per building type: [how many are known, average confidence].
func bld_counts(now: int) -> Array:
	var out: Array = []
	for type in Tables.BUILDINGS.size():
		out.append([0, 0])
	for b: int in blds:
		var rec: Array = blds[b]
		var row: Array = out[int(rec[1])]
		row[0] = int(row[0]) + 1
		row[1] = int(row[1]) + confidence(now - int(rec[5]), Tables.INTEL_BLD_LIFE, Tables.INTEL_BLD_FLOOR)
	for row: Array in out:
		if int(row[0]) > 0:
			row[1] = int(row[1]) / int(row[0])
	return out


## Money's worth of enemy units believed to be in the field, each sighting
## weighted by how fresh it is. kind -1 counts everything.
func army_value(wd: World, kind: int = -1) -> int:
	var total := 0
	for e: int in units:
		var rec: Array = units[e]
		var cls: int = rec[1]
		if kind >= 0 and wd.uc_kind[cls] != kind:
			continue
		total += wd.uc_cost[cls] * confidence(wd.tick - int(rec[5]), Tables.INTEL_UNIT_LIFE) / 100
	return total


func class_seen(cls: int) -> int:
	var n := 0
	for e: int in units:
		if int(units[e][1]) == cls:
			n += 1
	return n


## How current the picture of one research category is, 0 to 100.
## -1 when that category has never been checked.
func tech_confidence(side: int, cat: int, now: int) -> int:
	if not checked.has(side * 8 + cat):
		return -1
	return confidence(now - int(checked[side * 8 + cat]), Tables.INTEL_TECH_LIFE)


## Everything known, as rows for the intel screen:
## [section, text, confidence 0..100 or -1 for "unknown"].
## The intel screen, as rows: [section, text, confidence]. Technology
## comes first, since that is what decides the next fight; then structures;
## then the vehicles seen in the field. Single soldiers are not listed one
## kind at a time (they only count toward the estimated strength).
## The intel screen, as rows: [section, text, confidence]. Technology
## comes first, since that is what decides the next fight; then structures;
## then the vehicles seen in the field. Single soldiers are not listed one
## kind at a time (they only count toward the estimated strength).
func report(wd: World) -> Array:
	var rows: Array = []
	var now := wd.tick
	for side in wd.n_sides:
		if wd.s_team[side] == team:
			continue
		for cat in CATS.size():
			var conf := tech_confidence(side, cat, now)
			var names: PackedStringArray = []
			for r in Tables.RESEARCH.size():
				if tech.has(side * 100 + r) and String(Tables.RESEARCH[r]["cat"]) == CATS[cat]:
					names.append(Tables.RESEARCH[r]["name"])
			if conf < 0:
				rows.append(["ENEMY TECHNOLOGY", "%s: unknown. %s" % [CAT_NAMES[cat], _how(cat)], -1])
			elif names.is_empty():
				rows.append(["ENEMY TECHNOLOGY", "%s: none when last checked" % CAT_NAMES[cat], conf])
			else:
				rows.append(["ENEMY TECHNOLOGY", "%s: %s" % [CAT_NAMES[cat], ", ".join(names)], conf])
	var bc := bld_counts(now)
	var any := false
	var guns := 0
	var makers := 0
	for type in bc.size():
		if int(bc[type][0]) > 0 and type != Tables.B_WALL:
			any = true
			rows.append(["ENEMY STRUCTURES", "%s  x%d" % [Tables.BUILDINGS[type]["name"], int(bc[type][0])], int(bc[type][1])])
			if wd.bc_weapon[type] >= 0:
				guns += int(bc[type][0])
			if type == Tables.B_BARRACKS or type == Tables.B_WORKS:
				makers += int(bc[type][0])
	if not any:
		rows.append(["ENEMY STRUCTURES", "No enemy structures found yet", -1])
	else:
		rows.append(["ENEMY STRUCTURES", "Known gun positions: %d.  Known factories and barracks: %d" % [guns, makers], -2])
	var uc := unit_counts(now)
	any = false
	var seen_any := false
	for cls in uc.size():
		if int(uc[cls][0]) <= 0:
			continue
		seen_any = true
		if wd.uc_kind[cls] == Tables.KIND_INF:
			continue
		any = true
		rows.append(["ENEMY VEHICLES SIGHTED", "%s  x%d" % [Tables.UNITS[cls]["name"], int(uc[cls][0])], int(uc[cls][1])])
	if not any:
		rows.append(["ENEMY VEHICLES SIGHTED", "No enemy vehicles sighted recently", -1])
	if seen_any:
		rows.append(["ENEMY VEHICLES SIGHTED", "Estimated strength in the field: %d" % army_value(wd), -2])
	return rows


static func _how(cat: int) -> String:
	match cat:
		0: return "See their infantry up close"
		1: return "See their vehicles up close"
		2: return "Find a bunker or gun"
		3: return "Find any finished building"
	return "Get a close look at their Research Lab"
