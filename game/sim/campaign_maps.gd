class_name CampaignMaps
extends RefCounted
## The campaign's battlefields: the ground of every level, the named places
## its script uses, and the forces standing on it when the level starts.
##
## Every map is drawn for its level, with the player at the bottom climbing
## toward the enemy at the top (PLAN.md, map rules). There are no lanes
## between bases: ridges, rivers, lakes, marsh and woods make the ways, and
## each way in has its own price. Enemy bases sit behind natural barriers,
## and every way into one ends at a chokepoint under overlapping guns.
##
## build() gives a level's data; populate() puts it into a World. Each map
## uses only its own seed and integer maths, so every device builds the
## same ground. The tool game/tools/campaign_map_check.gd prints, checks and
## draws every map.

const GRASS := Tables.T_GRASS
const ROAD := Tables.T_ROAD
const WOODS := Tables.T_WOODS
const MUD := Tables.T_MUD
const WATER := Tables.T_WATER
const FORD := Tables.T_FORD
const RUBBLE := Tables.T_RUBBLE
const ROCK := Tables.T_ROCK
const BRIDGE := Tables.T_BRIDGE

const HQ := Tables.B_HQ
const POWER := Tables.B_POWER
const BARRACKS := Tables.B_BARRACKS
const WORKS := Tables.B_WORKS
const LAB := Tables.B_LAB
const BUNKER := Tables.B_BUNKER
const GUN := Tables.B_TURRET
const TOWER := Tables.B_TOWER

const RIFLES := Tables.U_RIFLES
const ROCKETS := Tables.U_ROCKETS
const MARKSMEN := Tables.U_MARKSMEN
const SCOUT := Tables.U_SCOUT
const IFV := Tables.U_IFV
const TANK := Tables.U_TANK
const ARTY := Tables.U_ARTY


static func keys() -> PackedStringArray:
	return PackedStringArray(["t1", "t2", "m1", "m2", "m3", "m4", "m5", "m6", "m7"])


## A level's battlefield and starting layout. See the class notes in
## campaign.gd for what each level is; the keys are listed by keys().
## Returns {} for an unknown key.
static func build(key: String) -> Dictionary:
	var d: Draft = null
	match key:
		"t1":
			d = _t1()
		"t2":
			d = _t2()
		"m1":
			d = _m1()
		"m2":
			d = _m2()
		"m3":
			d = _m3()
		"m4":
			d = _m4()
		"m5":
			d = _m5()
		"m6":
			d = _m6()
		"m7":
			d = _m7()
	if d == null:
		return {}
	return d.finish()


## Puts a level's buildings (finished), walls and units into the world, then
## works out power and vision. Returns one line for everything that could
## not stand exactly where build() asked; empty means all is in place.
## Nothing is moved quietly: a line here is a bug in build().
static func populate(world: World, data: Dictionary, player_side: int, enemy_side: int) -> PackedStringArray:
	var bad: PackedStringArray = []
	for e: Dictionary in data.get("player", []):
		_place(world, player_side, e, bad)
	for e: Dictionary in data.get("enemy", []):
		_place(world, enemy_side, e, bad)
	for wl: Array in data.get("player_walls", []):
		_wall(world, player_side, wl, bad)
	for wl: Array in data.get("enemy_walls", []):
		_wall(world, enemy_side, wl, bad)
	for u: Dictionary in data.get("player_units", []):
		_unit(world, player_side, u, bad)
	for u: Dictionary in data.get("enemy_units", []):
		_unit(world, enemy_side, u, bad)
	world._recompute_power()
	world._update_vision()
	return bad


static func _place(world: World, side: int, e: Dictionary, bad: PackedStringArray) -> void:
	var type := int(e["type"])
	var x := int(e["x"])
	var y := int(e["y"])
	var size := world.bc_size[type]
	var what := "%s (side %d) at %d,%d" % [Tables.BUILDINGS[type]["name"], side, x, y]
	if x < 0 or y < 0 or x + size > world.w or y + size > world.h:
		bad.append(what + " is off the map")
		return
	var h0 := world.height[y * world.w + x]
	var level := true
	for yy in range(y, y + size):
		for xx in range(x, x + size):
			var c := yy * world.w + xx
			if world.occ_bld[c] != 0:
				bad.append(what + " overlaps another building")
				return
			if world.tr_build[world.terrain[c]] == 0 or world.height[c] != h0:
				level = false
	if not level:
		bad.append(what + " stands on ground that is not open and level")
	world.add_building(side, type, x, y, true)


static func _wall(world: World, side: int, wl: Array, bad: PackedStringArray) -> void:
	var x0 := int(wl[0])
	var y0 := int(wl[1])
	var x1 := int(wl[2])
	var y1 := int(wl[3])
	var dx := absi(x1 - x0)
	var dy := absi(y1 - y0)
	if dx != 0 and dy != 0 and dx != dy:
		bad.append("wall line %d,%d to %d,%d is neither straight nor at 45 degrees" % [x0, y0, x1, y1])
	for c in World.line_cells(x0, y0, x1, y1):
		if c.x < 0 or c.y < 0 or c.x >= world.w or c.y >= world.h:
			bad.append("wall section at %d,%d is off the map" % [c.x, c.y])
			continue
		var ci := c.y * world.w + c.x
		if world.occ_bld[ci] != 0:
			bad.append("wall section at %d,%d (side %d) overlaps a building" % [c.x, c.y, side])
			continue
		if world.tr_build[world.terrain[ci]] == 0:
			bad.append("wall section at %d,%d (side %d) is on ground that cannot take it" % [c.x, c.y, side])
			continue
		world.add_building(side, Tables.B_WALL, c.x, c.y, true)


static func _unit(world: World, side: int, u: Dictionary, bad: PackedStringArray) -> void:
	var cls := int(u["cls"])
	var x := int(u["x"])
	var y := int(u["y"])
	var kind := world.uc_kind[cls]
	var what := "%s (side %d) at %d,%d" % [Tables.UNITS[cls]["name"], side, x, y]
	var ok := x >= 0 and y >= 0 and x < world.w and y < world.h
	if ok:
		var c := y * world.w + x
		var cost := world.cost_inf if kind == Tables.KIND_INF else world.cost_veh
		ok = cost[c] != 0 and world.occ_bld[c] == 0 and world.room_for(kind, c)
	var i := world.add_unit(side, cls, clampi(x, 0, world.w - 1), clampi(y, 0, world.h - 1))
	if i < 0:
		bad.append(what + " could not be placed")
	elif not ok or world.u_x[i] != x or world.u_y[i] != y:
		bad.append(what + " had no room there and stands at %d,%d" % [world.u_x[i], world.u_y[i]])


# --- Training 1: Boots on the Ground ---------------------------------------------
# A farm track winds north through a gap between two ridges, into the
# crossroads village of Kesra, over a stream by a small bridge and up to an
# enemy forward post. A path through the east woods round the head of the
# stream comes out on the post's open flank.

static func _t1() -> Draft:
	var d := Draft.new("Kesra Crossroads", 40, 48, 101)
	# Fields where the platoon stands.
	d.oval(8, 44, 4, 2, MUD, -1, true, GRASS)
	d.oval(31, 45, 3, 2, MUD, -1, true, GRASS)
	d.disc(2, 46, 2, WOODS, -1, true, GRASS)
	d.disc(37, 44, 2, WOODS, -1, true, GRASS)
	d.cells([27, 40, 28, 40, 27, 41], RUBBLE)
	# Two ridges pinch the track into a gap, woods on their slopes.
	d.ridge([0, 38, 5, 35, 10, 32, 15, 29], 1)
	d.ridge([39, 38, 34, 35, 29, 32, 25, 29], 1)
	d.stroke([0, 41, 6, 38, 11, 35], 1, WOODS, -1, true, GRASS)
	d.stroke([39, 41, 33, 38, 28, 35], 1, WOODS, -1, true, GRASS)
	d.disc(7, 27, 2, WOODS, -1, true, GRASS)
	d.disc(33, 27, 2, WOODS, -1, true, GRASS)
	d.disc(4, 22, 1, ROCK, 1, false)
	d.scatter(1, 18, 10, 25, 3, 1, 2, WOODS)
	# Hedgerows on the east farms.
	d.trail([29, 24, 37, 24], WOODS)
	d.trail([31, 19, 31, 23], WOODS)
	# Kesra: four lanes of ruined houses round a crossroads.
	d.cells([17, 19, 17, 20, 18, 20, 23, 20, 24, 20, 24, 19, 14, 21, 15, 23, 16, 24, 17, 24, 23, 24, 24, 24, 23, 25, 26, 21, 26, 23, 22, 19], RUBBLE)
	d.trail([12, 22, 28, 22], ROAD)
	# The stream, rising from a pond in the east woods.
	d.band([0, 17, 5, 16, 10, 17, 16, 16, 21, 15, 26, 16, 29, 15], 2, WATER)
	d.disc(31, 15, 3, MUD, 0, true, GRASS)
	d.disc(31, 15, 2, WATER, 0, false)
	d.cross(20, 10, 21, 20, BRIDGE)
	# East woods and the side path through them.
	d.oval(34, 8, 4, 6, WOODS, -1, true, GRASS)
	d.oval(36, 17, 3, 4, WOODS, -1, true, GRASS)
	d.disc(37, 11, 1, ROCK, 1, false)
	d.trail([30, 21, 35, 19, 36, 14, 33, 10, 29, 7, 26, 7], GRASS)
	# The rocky hill west of the post, woods along the top.
	d.ridge([0, 12, 4, 8, 8, 4], 1)
	d.disc(3, 3, 2, WOODS, -1, true, GRASS)
	d.disc(10, 10, 2, WOODS, -1, true, GRASS)
	d.trail([11, 1, 29, 1], WOODS)
	d.disc(14, 2, 1, WOODS, -1, true, GRASS)
	d.disc(27, 2, 1, WOODS, -1, true, GRASS)
	# The farm track.
	d.trail([20, 47, 21, 42, 19, 37, 20, 32, 21, 28, 20, 24, 20, 20, 21, 17, 21, 13, 20, 11], ROAD)

	# The forward post: a gap in a wall across the track, a tower and its
	# generator, and a few riflemen. No bunker: training 1 must be winnable
	# by sending everyone in at once (bunkers come in training 2).
	d.eb(POWER, 22, 4, "post")
	d.eb(TOWER, 16, 6, "post")
	d.ewall(16, 11, 18, 11)
	d.ewall(22, 11, 25, 11)
	d.eu(RIFLES, 19, 8, "post", 2)
	d.eu(RIFLES, 22, 8, "post")
	d.eu(RIFLES, 17, 20, "scouts", 2)
	d.eu(RIFLES, 23, 24, "scouts", 2)

	d.pu(RIFLES, 19, 43, 2)
	d.pu(RIFLES, 20, 43, 2)
	d.pu(RIFLES, 21, 43, 2)
	d.pu(ROCKETS, 20, 44, 2)
	d.pu(IFV, 20, 45)
	d.start = Vector2i(20, 43)
	d.objective = Vector2i(20, 8)
	d.point("start", 20, 43)
	d.point("walk", 20, 38)
	d.point("rally", 20, 34)
	d.point("ambush", 20, 26)
	d.point("regroup", 20, 28)
	d.point("village", 20, 22)
	d.point("post", 20, 8)
	d.point("side_path", 33, 18)
	d.zone("rally_zone", 18, 32, 22, 36)
	d.zone("village_zone", 14, 18, 26, 26)
	d.zone("post_zone", 13, 2, 28, 12)
	return d


# --- Training 2: Firebase Kilo ----------------------------------------------------
# An open meadow for a first base. A stream across the top third with a
# bridge and a ford; woods along the top edge where the patrol comes from.

## The whole Black Soil province, for the campaign screen: not a level, a
## picture of where the levels are (tools/map_render.gd renders it). Kesra at
## the bottom left, Hollow Field, Velno on the Askel, the Marek valley, the
## Brenn quarry, the Iron Gate in the Tarn gorge and the Keep on the heights.
## PROVINCE_SPOTS gives each level's place on it, in cells.
const PROVINCE_SPOTS := {
	"t1": Vector2i(13, 73), "t2": Vector2i(29, 66), "m1": Vector2i(50, 74), "m2": Vector2i(47, 57),
	"m3": Vector2i(63, 38), "m4": Vector2i(91, 33), "m5": Vector2i(84, 46), "m6": Vector2i(50, 18), "m7": Vector2i(66, 11),
}


static func province() -> Draft:
	var d := Draft.new("Black Soil", 112, 84, 2031)
	# Heights first, water and roads over them.
	d.rise(64, 8, 20, 7)
	d.rise(30, 40, 11, 8)
	d.rise(96, 66, 9, 6)
	d.rise(16, 18, 10, 7)
	d.ridge([56, 50, 59, 41, 57, 32], 2)
	d.ridge([73, 50, 71, 41, 67, 32], 2)
	d.ridge([41, 27, 46, 19, 50, 11], 2)
	d.ridge([57, 27, 59, 19, 61, 11], 2)
	d.disc(71, 5, 3, ROCK, -1, true)
	d.disc(54, 4, 2, ROCK, -1, true)
	# The Brenn quarry: a worked floor in a rock rim.
	d.oval(91, 31, 8, 6, ROCK, -1, true)
	d.oval(91, 31, 6, 4, RUBBLE, -1, true)
	# Woods.
	d.scatter(2, 60, 30, 83, 9, 2, 4, WOODS)
	d.scatter(78, 58, 110, 83, 9, 2, 4, WOODS)
	d.scatter(3, 4, 36, 46, 12, 2, 5, WOODS)
	d.scatter(78, 2, 110, 24, 7, 2, 4, WOODS)
	d.scatter(36, 30, 50, 48, 4, 2, 3, WOODS)
	# The Askel, a tributary from the north-east and a stream from the west.
	d.band([0, 58, 24, 55, 46, 57, 64, 53, 80, 53, 98, 52, 111, 47], 3, WATER)
	d.band([101, 0, 99, 14, 96, 28, 92, 41, 88, 52], 2, WATER)
	d.band([0, 31, 8, 37, 14, 46, 21, 55], 1, WATER)
	# Villages.
	d.houses(12, 74, 6, 3, 9)
	d.houses(45, 62, 6, 3, 11)
	d.houses(64, 44, 4, 3, 6)
	d.houses(84, 38, 4, 3, 5)
	# The road the campaign follows, with a bridge at Velno and a ford east.
	d.trail([8, 83, 14, 76, 24, 71, 32, 69, 40, 72, 45, 63, 45, 52, 52, 46, 62, 40, 74, 36, 86, 34, 78, 28, 64, 24, 52, 21, 58, 13, 63, 8], ROAD)
	d.trail([40, 72, 60, 76, 80, 78, 111, 76], ROAD)
	d.cross(43, 54, 47, 59, BRIDGE)
	d.cross(78, 51, 82, 55, FORD)
	# Who holds what on the first day: our firebase, Kade's gate and keep.
	d.pb(HQ, 29, 66)
	d.pb(POWER, 33, 66)
	d.pb(BARRACKS, 29, 70)
	d.eb(HQ, 61, 5)
	d.eb(BUNKER, 58, 10)
	d.eb(BUNKER, 66, 10)
	d.eb(TOWER, 64, 12)
	d.eb(BUNKER, 49, 22)
	d.eb(BUNKER, 53, 22)
	d.ewall(47, 24, 55, 24)
	d.start = Vector2i(14, 76)
	d.objective = Vector2i(63, 8)
	return d


static func _t2() -> Draft:
	var d := Draft.new("Hollow Field", 48, 48, 202)
	d.stroke([0, 2, 9, 3, 18, 1, 28, 3, 38, 2, 47, 3], 1, WOODS, -1, true, GRASS)
	d.scatter(2, 4, 45, 10, 5, 1, 2, WOODS)
	d.rise(39, 8, 4, 3)
	d.disc(40, 7, 1, ROCK, 1, false)
	d.band([0, 15, 8, 14, 16, 15, 24, 14, 32, 13, 40, 14, 47, 13], 2, WATER)
	d.cross(26, 10, 27, 18, BRIDGE)
	d.cross(7, 10, 9, 18, FORD)
	d.disc(8, 17, 2, MUD, -1, true, GRASS)
	d.disc(4, 22, 3, WOODS, -1, true, GRASS)
	d.disc(44, 21, 3, WOODS, -1, true, GRASS)
	d.disc(16, 20, 2, WOODS, -1, true, GRASS)
	d.oval(12, 22, 3, 1, MUD, -1, true, GRASS)
	d.cells([35, 19, 36, 19, 37, 21, 35, 22, 38, 20], RUBBLE)
	d.disc(3, 40, 2, WOODS, -1, true, GRASS)
	d.disc(45, 42, 2, WOODS, -1, true, GRASS)
	d.disc(44, 31, 2, WOODS, -1, true, GRASS)
	d.disc(4, 31, 1, WOODS, -1, true, GRASS)
	d.trail([22, 0, 24, 6, 26, 11, 26, 17, 25, 21, 24, 26], ROAD)
	d.pb(HQ, 23, 38)
	d.start = Vector2i(24, 39)
	d.objective = Vector2i(22, 0)
	d.point("hq", 24, 39)
	d.point("patrol_spawn", 22, 0)
	d.point("power_spot", 19, 38)
	d.point("bunker_spot", 25, 26)
	d.point("bunker_watch", 24, 28)
	d.point("bridge", 26, 19)
	return d


# --- Mission 1: The Blackout -------------------------------------------------------
# The firebase on a low rise at the bottom. A rock ridge crosses the field
# with three gaps: a narrow wooded one in the west, wide farmland in the
# centre, marsh and a ford in the east. Kade's staging camp sits in the top
# right behind a stream with two crossings: a bridge at its west end and the
# ford in the east gap.

static func _m1() -> Draft:
	var d := Draft.new("Hollow Field by Night", 64, 72, 303)
	# The ridge first, so the stream can cut through it.
	d.ridge([0, 43, 3, 42, 6, 41], 1)
	d.ridge([13, 40, 18, 42, 24, 43], 1)
	d.ridge([39, 43, 44, 40, 48, 41], 1)
	d.ridge([58, 43, 61, 42, 63, 40], 1)
	d.disc(9, 42, 3, WOODS, -1, true, GRASS)
	d.disc(10, 46, 2, WOODS, -1, true, GRASS)
	# West: woods and knolls the west way winds through.
	d.stroke([3, 37, 6, 30, 4, 22, 8, 14, 6, 6], 2, WOODS, -1, true, GRASS)
	d.stroke([15, 34, 18, 27, 16, 19, 20, 11], 1, WOODS, -1, true, GRASS)
	d.ridge([10, 31, 12, 25], 1)
	d.ridge([23, 21, 25, 17], 1)
	d.cells([12, 12, 13, 12, 12, 14, 14, 14, 15, 13, 11, 16], RUBBLE)
	# Farmland in the middle, hedged.
	d.oval(30, 31, 4, 2, MUD, -1, true, GRASS)
	d.oval(42, 35, 3, 2, MUD, -1, true, GRASS)
	d.trail([25, 26, 33, 26], WOODS)
	d.trail([37, 22, 37, 30], WOODS)
	d.disc(28, 19, 2, WOODS, -1, true, GRASS)
	d.cells([33, 34, 34, 34, 33, 35], RUBBLE)
	d.rise(32, 21, 3, 2)
	d.cells([33, 20, 34, 20], ROCK, 1)
	d.disc(45, 31, 2, WOODS, -1, true, GRASS)
	d.disc(24, 35, 1, WOODS, -1, true, GRASS)
	d.cells([40, 26, 41, 26, 40, 27, 26, 17, 27, 17], RUBBLE)
	d.oval(58, 31, 2, 4, MUD, -1, true, GRASS)
	# The stream round the camp, draining into a pond below the east gap.
	d.band([29, 0, 30, 6, 33, 11, 39, 12, 42, 17, 46, 24, 50, 29, 53, 34, 53, 46], 2, WATER)
	d.oval(53, 41, 4, 4, MUD, -1, true, GRASS)
	d.disc(55, 47, 4, MUD, 0, true, GRASS)
	d.disc(55, 47, 3, WATER, 0, false)
	d.cells([57, 44, 58, 44], ROCK)
	d.cross(35, 8, 36, 14, BRIDGE)
	d.cross(51, 40, 54, 43, FORD)
	d.stroke([31, 2, 33, 8], 1, WOODS, -1, true, GRASS)
	d.stroke([56, 22, 60, 28, 57, 34], 2, WOODS, -1, true, GRASS)
	d.disc(61, 36, 1, WOODS, -1, true, GRASS)
	# South of the ridge: fields before the firebase.
	d.disc(18, 50, 2, WOODS, -1, true, GRASS)
	d.disc(46, 52, 2, WOODS, -1, true, GRASS)
	d.oval(8, 58, 4, 3, MUD, -1, true, GRASS)
	d.disc(4, 66, 3, WOODS, -1, true, GRASS)
	d.disc(59, 64, 3, WOODS, -1, true, GRASS)
	d.cells([60, 55, 61, 55, 60, 56], RUBBLE)
	# The rise the firebase stands on.
	d.rise(32, 62, 12, 8)

	d.pb(HQ, 31, 61)
	d.pb(POWER, 26, 62)
	d.pb(BARRACKS, 36, 62)
	d.pb(BUNKER, 28, 53)
	d.pb(BUNKER, 36, 53)

	# The staging camp: walled on its west and south, a gate in each, the
	# bridge watched by a bunker and the tower.
	d.eb(HQ, 52, 7, "camp")
	d.eb(POWER, 58, 2)
	d.eb(BARRACKS, 46, 3)
	d.eb(TOWER, 46, 10)
	d.eb(BUNKER, 38, 6)
	d.eb(BUNKER, 44, 11)
	d.eb(BUNKER, 55, 15)
	d.wall_col(true, 42, 0, 16, [7, 8, 9])
	d.wall_row(true, 17, 43, 63, [55, 56])
	d.eu(RIFLES, 49, 9, "camp_guard", 2)
	d.eu(RIFLES, 50, 12, "camp_guard", 2)
	d.eu(ROCKETS, 57, 12, "camp_guard", 2)

	d.start = Vector2i(32, 62)
	d.objective = Vector2i(53, 8)
	d.point("hq", 32, 62)
	d.point("spawn_w", 5, 0)
	d.point("spawn_n", 20, 0)
	d.point("spawn_e", 50, 0)
	d.point("wren", 63, 48)
	d.point("wren_goal", 40, 58)
	d.point("camp", 53, 8)
	d.point("bridge", 35, 12)
	d.point("ford", 52, 41)
	d.zone("gap_w", 7, 39, 12, 45)
	d.zone("gap_c", 25, 39, 38, 45)
	d.zone("gap_e", 49, 38, 56, 45)
	return d


# --- Mission 2: Mill Town -----------------------------------------------------------
# The Askel crosses the upper half, rising toward the east. Three crossings:
# the road bridge straight into Kade's mill base (the strongest point), a
# ford far upstream in the west (a long way round through woods, lightly
# watched), and a narrow bridge by the east edge under a gun on a hill. The
# ruined town of Velno stands on the near bank. A rock ridge closes the
# base's west side but for one gate, where a power plant stands exposed.

static func _m2() -> Draft:
	var d := Draft.new("Velno on the Askel", 72, 72, 404)
	# North bank, west: woods, a lake and knolls the ford way winds through.
	d.oval(22, 20, 6, 4, MUD, -1, true, GRASS)
	d.ridge([26, 42, 25, 34, 23, 28, 22, 22], 1)
	d.oval(22, 20, 4, 3, WATER, 0, false)
	d.stroke([3, 36, 7, 29, 12, 22, 11, 12, 16, 5], 2, WOODS, -1, true, GRASS)
	d.stroke([29, 33, 32, 25, 30, 15, 34, 7], 2, WOODS, -1, true, GRASS)
	d.ridge([17, 29, 21, 27], 1)
	d.ridge([4, 8, 6, 3], 1)
	d.ridge([33, 38, 36, 35], 1)
	d.rise(16, 36, 3, 2)
	d.scatter(14, 4, 38, 14, 4, 1, 2, WOODS)
	# The base's west wall of rock, open at one gate.
	d.ridge([40, 0, 41, 7], 1)
	d.ridge([41, 12, 39, 20, 42, 26, 43, 32], 1)
	d.rise(63, 19, 2, 2)
	# The river.
	d.band([0, 47, 10, 45, 20, 43, 30, 40, 40, 36, 48, 32, 56, 29, 64, 26, 71, 23], 3, WATER)
	d.cross(7, 38, 11, 52, FORD)
	d.cross(46, 26, 48, 38, BRIDGE)
	d.cross(66, 18, 67, 30, BRIDGE)
	d.cells([42, 33, 43, 33, 43, 32], ROCK)
	# South bank: the player's fields, the ruined town, rough country east.
	d.disc(4, 51, 2, WOODS, -1, true, GRASS)
	d.trail([2, 47, 2, 55], WOODS)
	d.oval(20, 46, 3, 1, MUD, -1, true, GRASS)
	d.ridge([36, 71, 40, 64, 44, 58], 1)
	d.disc(30, 62, 3, WOODS, -1, true, GRASS)
	d.disc(26, 68, 2, WOODS, -1, true, GRASS)
	d.stroke([52, 50, 58, 46, 64, 44], 2, WOODS, -1, true, GRASS)
	d.stroke([55, 62, 60, 56], 2, WOODS, -1, true, GRASS)
	d.rise(56, 38, 4, 3)
	d.disc(64, 60, 3, MUD, 0, true, GRASS)
	d.disc(64, 60, 2, WATER, 0, false)
	d.oval(48, 48, 3, 2, MUD, -1, true, GRASS)
	d.cells([68, 50, 69, 50, 68, 51, 50, 64, 51, 64], RUBBLE)
	d.ridge([67, 66, 70, 62], 1)
	# Velno, a ruined town on the near bank.
	d.houses(33, 47, 8, 5, 26)
	d.trail([22, 53, 30, 49, 38, 45, 44, 39, 47, 35], ROAD)
	d.trail([47, 31, 48, 26, 50, 23], ROAD)
	d.trail([32, 43, 34, 52], ROAD)

	d.pb(HQ, 11, 61)
	d.pb(POWER, 6, 62)
	d.pu(RIFLES, 16, 57, 3)
	d.pu(RIFLES, 17, 57, 3)
	d.pu(ROCKETS, 18, 58, 2)
	d.pu(IFV, 16, 60)
	d.pu(IFV, 18, 60)
	d.pu(TANK, 17, 62)

	# Velno mill. Listed oldest first: when power runs short the last ones
	# go dark, so losing the west plant silences the bridge guns.
	d.eb(HQ, 58, 7, "mill")
	d.eb(POWER, 64, 2)
	d.eb(POWER, 68, 2)
	d.eb(POWER, 68, 6)
	d.eb(POWER, 45, 13)
	d.eb(BARRACKS, 52, 4)
	d.eb(BARRACKS, 53, 13)
	d.eb(WORKS, 62, 13)
	d.eb(TOWER, 16, 36)
	d.eb(TOWER, 51, 20)
	d.eb(BUNKER, 11, 41)
	d.eb(BUNKER, 44, 9)
	d.eb(BUNKER, 56, 11)
	d.eb(BUNKER, 62, 6)
	d.eb(BUNKER, 57, 3)
	d.eb(BUNKER, 60, 19)
	d.eb(BUNKER, 69, 19)
	d.eb(GUN, 63, 19)
	d.eb(BUNKER, 44, 27, "bridgehead")
	d.eb(BUNKER, 52, 26, "bridgehead")
	d.eb(BUNKER, 49, 24, "bridgehead")
	d.eb(GUN, 46, 25, "bridgehead")
	d.eb(GUN, 50, 27, "bridgehead")
	d.wall_col(true, 42, 4, 15, [9, 10])
	d.ewall(44, 29, 46, 29)
	d.wall_row(true, 29, 49, 56, [])
	d.wall_row(true, 22, 61, 71, [66, 67])
	d.wall_col(true, 65, 23, 24, [])
	d.eu(RIFLES, 55, 9, "mill_guard", 2)
	d.eu(RIFLES, 61, 11, "mill_guard", 2)
	d.eu(ROCKETS, 57, 17, "mill_guard", 2)
	d.eu(IFV, 59, 16, "mill_guard")
	d.eu(IFV, 66, 10, "mill_guard")

	d.start = Vector2i(12, 62)
	d.objective = Vector2i(59, 8)
	d.point("hq", 12, 62)
	d.point("enemy_hq", 59, 8)
	d.point("road_bridge", 47, 33)
	d.point("west_ford", 9, 45)
	d.point("east_bridge", 66, 25)
	d.point("west_gate", 41, 9)
	d.point("town", 33, 47)
	return d


# --- Mission 3: The Dry Valley ----------------------------------------------------
# A long valley between rock walls, a dry riverbed winding up its floor.
# Halfway up it parts round a block of rock: a narrow wooded path under the
# west cliff, a wider east path under a tower on a ledge. A wall belt with
# bunkers closes both near their north ends. At the head of the valley,
# Hill 412: a rock-rimmed plateau with ramps to the south-west and east.

static func _m3() -> Draft:
	var d := Draft.new("Marek Valley", 48, 96, 505)
	d.rect(0, 0, 47, 95, ROCK, 1)
	# The valley floor, up to where it parts.
	d.stroke([24, 95, 24, 84], 16, GRASS, 0)
	d.stroke([24, 84, 22, 74], 13, GRASS, 0)
	d.stroke([22, 74, 23, 69], 11, GRASS, 0)
	# The narrow west path under the cliff, the wider east path.
	d.stroke([22, 62, 14, 57, 11, 49, 12, 41, 16, 35], 3, GRASS, 0)
	d.stroke([26, 62, 34, 56, 36, 48, 35, 40, 30, 35], 5, GRASS, 0)
	# Where they meet again, below the hill.
	d.oval(24, 29, 12, 7, GRASS, 0)
	d.stroke([20, 30, 17, 24, 17, 21], 2, GRASS, 0)
	d.stroke([34, 28, 38, 22, 39, 13], 2, GRASS, 0)
	# Pockets off the valley floor.
	d.stroke([10, 76, 6, 70], 2, GRASS, 0)
	d.stroke([33, 63, 38, 62, 42, 59], 2, GRASS, 0)
	# Hill 412: ramps to the south-west and the east.
	d.plateau(24, 12, 12, 9, [16, 19, 18, 21, 34, 11, 37, 13], true)
	# The tower's ledge over the east path, its ramp to the north.
	d.rect(37, 46, 42, 55, ROCK, 1)
	d.rect(38, 47, 41, 53, GRASS, 1)
	d.rect(38, 46, 41, 46, GRASS, 0)
	# The dry riverbed, woods under the west cliff, scrub elsewhere.
	d.stroke([26, 95, 22, 86, 27, 76, 23, 66, 31, 59, 34, 50, 33, 42, 28, 34, 22, 27, 19, 23], 1, MUD, -1, false, GRASS)
	d.stroke([10, 56, 8, 48, 9, 43], 1, WOODS, -1, true, GRASS)
	d.disc(14, 52, 1, WOODS, -1, true, GRASS)
	d.disc(14, 45, 1, WOODS, -1, true, GRASS)
	d.scatter(8, 64, 40, 78, 5, 1, 2, WOODS)
	d.disc(14, 31, 2, WOODS, -1, true, GRASS)
	d.disc(31, 25, 2, WOODS, -1, true, GRASS)
	d.disc(6, 70, 1, WOODS, -1, true, GRASS)
	d.disc(41, 60, 1, WOODS, -1, true, GRASS)
	d.disc(10, 90, 2, WOODS, -1, true, GRASS)
	d.disc(38, 92, 2, WOODS, -1, true, GRASS)
	d.cells([29, 30, 30, 30, 29, 31, 33, 32], RUBBLE)
	d.cells([12, 66, 13, 66, 12, 67, 35, 79, 36, 79, 36, 80], ROCK, 1)
	d.rise(33, 70, 3, 2)
	d.rise(13, 79, 2, 2)

	d.pb(HQ, 23, 86)
	d.pb(POWER, 18, 87)
	d.pu(RIFLES, 22, 81, 4)
	d.pu(RIFLES, 24, 81, 4)
	d.pu(ROCKETS, 23, 82, 4)
	d.pu(MARKSMEN, 26, 82, 2)

	# Hill 412 first (oldest, powered first), then the belt and its own
	# plant. Lose that plant, exposed behind the west wall, and the two
	# bunkers on the east path (listed last) go dark.
	d.eb(HQ, 23, 9, "relay")
	d.eb(POWER, 16, 7)
	d.eb(POWER, 30, 7)
	d.eb(BARRACKS, 28, 14)
	d.eb(LAB, 18, 10)
	d.eb(TOWER, 15, 10)
	d.eb(TOWER, 27, 6)
	d.eb(TOWER, 24, 17)
	d.eb(BUNKER, 15, 13)
	d.eb(BUNKER, 21, 15)
	d.eb(BUNKER, 31, 10)
	d.eb(BUNKER, 31, 14)
	d.wall_row(true, 15, 14, 19, [17])
	d.wall_col(true, 19, 16, 18, [])
	d.wall_col(true, 33, 9, 15, [12])
	d.eb(POWER, 13, 36, "belt")
	d.eb(TOWER, 40, 50, "belt")
	d.eb(BUNKER, 10, 38, "belt")
	d.eb(BUNKER, 32, 41, "belt")
	d.eb(BUNKER, 37, 41, "belt")
	d.wall_row(true, 41, 3, 21, [12, 13])
	d.wall_row(true, 43, 25, 44, [34, 35])
	d.eu(RIFLES, 22, 13, "relay_guard", 3)
	d.eu(RIFLES, 26, 13, "relay_guard", 3)
	d.eu(ROCKETS, 24, 13, "relay_guard", 2)
	d.eu(MARKSMEN, 21, 17, "relay_guard", 2)

	d.start = Vector2i(24, 87)
	d.objective = Vector2i(24, 10)
	d.point("hq", 24, 87)
	d.point("enemy_hq", 24, 10)
	d.point("split", 24, 62)
	d.point("west_path", 11, 49)
	d.point("east_path", 34, 49)
	d.point("sw_ramp", 17, 21)
	d.point("e_ramp", 37, 12)
	return d


# --- Missions 4 and 5: Brenn quarry --------------------------------------------------
# A rock-walled bowl cut into a hill, with three ways in: a south cutting
# straight from the road (the strongest point), a west cutting reached by a
# long way through woods, and a haul road out of its north-east corner,
# reached round the east side past a lake. Ridges run south from the bowl
# so each way in has its own country.

static func _quarry(seed_value: int, title: String) -> Draft:
	var d := Draft.new(title, 80, 80, seed_value)
	# The west woods, the central plain, the east lake.
	d.stroke([10, 70, 6, 58, 10, 46, 14, 36, 18, 28], 3, WOODS, -1, true, GRASS)
	d.stroke([18, 64, 16, 52, 19, 42], 2, WOODS, -1, true, GRASS)
	d.scatter(3, 20, 20, 60, 6, 1, 3, WOODS)
	d.oval(66, 50, 6, 5, MUD, -1, true, GRASS)
	d.oval(66, 50, 4, 3, WATER, 0, false)
	d.disc(34, 56, 2, WOODS, -1, true, GRASS)
	d.disc(46, 62, 2, WOODS, -1, true, GRASS)
	d.rise(33, 64, 3, 2)
	d.rise(47, 52, 3, 2)
	d.cells([40, 48, 41, 48, 40, 49, 34, 44, 46, 58, 47, 58], ROCK, 1)
	d.stroke([66, 36, 71, 28, 70, 18], 2, WOODS, -1, true, GRASS)
	d.stroke([74, 46, 76, 38], 1, WOODS, -1, true, GRASS)
	d.disc(64, 70, 3, WOODS, -1, true, GRASS)
	d.disc(10, 8, 3, WOODS, -1, true, GRASS)
	d.stroke([20, 4, 30, 3], 1, WOODS, -1, true, GRASS)
	d.disc(70, 6, 2, WOODS, -1, true, GRASS)
	# The hill, the quarry wall and the floor.
	d.oval(40, 26, 20, 16, -1, 1, true)
	d.squircle(40, 26, 15, 12, ROCK, 1, true)
	d.squircle(40, 26, 12, 9, GRASS, 0, false)
	d.scatter(30, 19, 50, 33, 4, 1, 2, MUD)
	# Ridges run south from the quarry wall, so each way in has its own country.
	d.ridge([25, 72, 23, 62, 24, 50, 27, 42, 30, 35], 1)
	d.ridge([55, 72, 57, 62, 56, 50, 53, 42, 50, 35], 1)
	d.stroke([21, 70, 20, 60, 21, 50, 23, 41], 2, WOODS, -1, true, GRASS)
	d.stroke([60, 30, 59, 22], 1, WOODS, -1, true, GRASS)
	# The cuttings.
	d.rect(38, 34, 41, 44, GRASS, 0)
	d.rect(18, 24, 28, 26, GRASS, 0)
	d.stroke([49, 20, 55, 14, 61, 8], 1, GRASS, 0, false)
	d.trail([47, 23, 49, 20, 55, 14, 61, 8, 66, 4], ROAD)
	# The overrun battery, south-east of the bowl.
	d.cells([62, 38, 63, 38, 64, 39, 62, 40, 61, 39], RUBBLE)
	return d


static func _m4() -> Draft:
	var d := _quarry(808, "Brenn Quarry")
	d.pu(RIFLES, 38, 74, 4)
	d.pu(RIFLES, 39, 74, 4)
	d.pu(ROCKETS, 40, 74, 4)
	d.pu(MARKSMEN, 41, 74, 2)
	d.pu(SCOUT, 36, 76)
	d.pu(SCOUT, 44, 76)
	d.pu(IFV, 38, 76)
	d.pu(IFV, 40, 76)
	d.pu(IFV, 42, 76)
	d.pu(TANK, 38, 78)
	d.pu(TANK, 40, 78)
	d.pu(TANK, 42, 78)
	# The owner's ruling (2026-11-30): the strike group was too thin for the
	# quarry. Ten more soldiers and six more vehicles, four of them rocket
	# artillery to break the cutting's guns from out of their reach.
	d.pu(RIFLES, 37, 74, 4)
	d.pu(ROCKETS, 42, 74, 4)
	d.pu(MARKSMEN, 43, 74, 2)
	d.pu(TANK, 36, 78)
	d.pu(TANK, 44, 78)
	d.pu(ARTY, 37, 79)
	d.pu(ARTY, 39, 79)
	d.pu(ARTY, 41, 79)
	d.pu(ARTY, 43, 79)
	# The outpost. The plant outside the west cutting is its weak point:
	# lose it and the guns in the south cutting (listed last) go dark.
	d.eb(HQ, 39, 22, "outpost")
	d.eb(POWER, 31, 19)
	d.eb(POWER, 34, 18)
	d.eb(POWER, 20, 20)
	d.eb(BARRACKS, 31, 29)
	d.eb(WORKS, 46, 28)
	d.eb(TOWER, 30, 32)
	d.eb(TOWER, 40, 18)
	d.eb(TOWER, 51, 26)
	d.eb(BUNKER, 30, 23)
	d.eb(BUNKER, 49, 21)
	d.eb(GUN, 47, 19)
	d.eb(BUNKER, 36, 26)
	d.eb(BUNKER, 36, 33)
	d.eb(BUNKER, 43, 33)
	d.eb(GUN, 38, 31)
	d.eb(GUN, 41, 31)
	d.ewall(38, 36, 38, 36)
	d.ewall(41, 36, 41, 36)
	d.ewall(28, 24, 28, 24)
	d.ewall(28, 26, 28, 26)
	d.ewall(51, 20, 51, 21)
	d.eu(RIFLES, 38, 27, "outpost_guard", 2)
	d.eu(RIFLES, 42, 27, "outpost_guard", 2)
	d.eu(ROCKETS, 40, 28, "outpost_guard", 2)
	d.eu(IFV, 35, 29, "outpost_guard")
	d.eu(IFV, 44, 25, "outpost_guard")
	d.eu(TANK, 40, 30, "outpost_guard")
	d.start = Vector2i(40, 75)
	d.objective = Vector2i(40, 23)
	d.point("start", 40, 75)
	d.point("enemy_hq", 40, 23)
	d.point("battery", 62, 39)
	d.point("south_cut", 39, 39)
	d.point("west_cut", 22, 25)
	d.point("haul_road", 60, 9)
	return d


static func _m5() -> Draft:
	var d := _quarry(808, "Brenn Quarry")
	d.pb(HQ, 39, 22)
	d.pb(POWER, 31, 19)
	d.pb(POWER, 34, 18)
	d.pb(BARRACKS, 31, 29)
	d.pb(BUNKER, 36, 33)
	d.pb(BUNKER, 43, 33)
	d.pu(RIFLES, 38, 27, 4)
	d.pu(RIFLES, 42, 27, 4)
	d.pu(ROCKETS, 40, 28, 4)
	d.pu(MARKSMEN, 40, 27, 2)
	d.pu(IFV, 36, 26)
	d.pu(IFV, 44, 26)
	d.pu(TANK, 38, 30)
	d.pu(TANK, 42, 30)
	d.start = Vector2i(40, 23)
	d.objective = Vector2i(40, 0)
	d.point("hq", 40, 23)
	d.point("spawn_n", 40, 0)
	d.point("spawn_nw", 3, 0)
	d.point("spawn_ne", 76, 0)
	d.point("spawn_w", 0, 30)
	d.point("spawn_e", 79, 30)
	d.point("relief", 40, 79)
	return d


# --- Mission 6: The Iron Gate --------------------------------------------------------
# A broad valley mouth narrows into a gorge between rock walls. The
# gatehouse corks it: a wall with a narrow gate under bunkers and guns, a
# tower on a ledge. A goat track winds through the east hills and comes out
# behind the gatehouse. Beyond, the valley widens to the main camp, which a
# lake splits into a south-west and a south-east approach.

static func _m6() -> Draft:
	var d := Draft.new("The Iron Gate", 64, 96, 606)
	d.rect(0, 0, 63, 95, ROCK, 1)
	d.funnel(32, 57, 6, 32, 80, 24, 2)
	d.funnel(32, 80, 24, 32, 95, 25, 2)
	d.rect(27, 44, 36, 57, GRASS, 0)
	d.oval(32, 39, 11, 5, GRASS, 0, false)
	d.funnel(32, 34, 12, 32, 25, 24, 3)
	d.funnel(32, 25, 24, 32, 1, 25, 3)
	d.disc(7, 27, 2, ROCK, 1)
	d.disc(57, 29, 2, ROCK, 1)
	d.disc(8, 4, 2, ROCK, 1)
	d.disc(56, 5, 2, ROCK, 1)
	# A dead-end ravine in the west hills.
	d.stroke([14, 70, 10, 64, 9, 59], 2, GRASS, 0)
	d.disc(10, 62, 2, WOODS, -1, true, GRASS)
	# The goat track.
	d.trail([44, 68, 49, 63, 53, 57, 50, 52, 53, 47, 48, 42, 42, 38], GRASS, 1, 2)
	d.cells([50, 62, 52, 58, 51, 53, 52, 48, 49, 43], WOODS)
	# The gate tower's ledge on the east gorge wall.
	d.rect(37, 44, 38, 48, GRASS, 1)
	# The valley mouth: woods, rocks, a ruined farm.
	d.disc(18, 76, 3, WOODS, -1, true, GRASS)
	d.disc(46, 78, 2, WOODS, -1, true, GRASS)
	d.disc(40, 68, 2, WOODS, -1, true, GRASS)
	d.disc(24, 66, 1, ROCK, 1, false)
	d.rise(22, 70, 4, 3)
	d.cells([14, 82, 15, 82, 14, 83], RUBBLE)
	# The camp's natural wall: rock spurs from both sides, a lake between.
	d.ridge([6, 18, 12, 17, 18, 18], 1)
	d.ridge([46, 18, 52, 17, 58, 18], 1)
	d.squircle(32, 21, 11, 5, MUD, -1, true)
	d.squircle(32, 20, 9, 4, WATER, 0, false)
	# No man's land: woods, a ruined village, rocks.
	d.houses(15, 28, 4, 3, 9)
	d.disc(48, 29, 3, WOODS, -1, true, GRASS)
	d.disc(21, 33, 2, WOODS, -1, true, GRASS)
	d.disc(52, 23, 2, WOODS, -1, true, GRASS)
	d.disc(11, 23, 2, WOODS, -1, true, GRASS)
	d.cells([41, 30, 42, 30, 41, 31], ROCK, 1)

	d.pb(HQ, 31, 86)
	d.pb(POWER, 25, 87)
	d.pb(BARRACKS, 37, 87)
	d.pu(RIFLES, 29, 81, 4)
	d.pu(RIFLES, 31, 81, 4)
	d.pu(ROCKETS, 33, 81, 4)
	d.pu(MARKSMEN, 35, 81, 2)
	d.pu(IFV, 28, 83)
	d.pu(IFV, 32, 83)
	d.pu(IFV, 36, 83)
	d.pu(TANK, 30, 84)
	d.pu(TANK, 34, 84)
	d.pu(TANK, 26, 84)

	# The main camp, behind the spurs and the lake; walls close the two gaps.
	d.eb(HQ, 31, 5, "main")
	d.eb(POWER, 12, 3)
	d.eb(POWER, 22, 2)
	d.eb(POWER, 47, 2)
	d.eb(BARRACKS, 24, 8)
	d.eb(BARRACKS, 39, 8)
	d.eb(WORKS, 13, 8)
	d.eb(WORKS, 48, 8)
	d.eb(LAB, 36, 2)
	d.eb(TOWER, 10, 14)
	d.eb(TOWER, 54, 14)
	d.eb(BUNKER, 18, 14)
	d.eb(BUNKER, 26, 14)
	d.eb(BUNKER, 38, 14)
	d.eb(BUNKER, 46, 14)
	d.eb(BUNKER, 28, 10)
	d.eb(BUNKER, 36, 10)
	d.eb(GUN, 22, 12)
	d.eb(GUN, 42, 12)
	d.eb(GUN, 32, 11)
	d.wall_row(true, 17, 19, 26, [21, 22])
	d.wall_row(true, 17, 38, 46, [42, 43])
	# The gatehouse, listed after the camp: its two plants carry part of the
	# camp's load, so losing one darkens the gate's guns (listed last).
	d.eb(HQ, 31, 37, "gate")
	d.eb(POWER, 24, 38)
	d.eb(POWER, 37, 35)
	d.eb(BARRACKS, 26, 41)
	d.eb(TOWER, 37, 46)
	d.eb(BUNKER, 28, 48)
	d.eb(BUNKER, 35, 48)
	d.eb(BUNKER, 30, 45)
	d.eb(BUNKER, 40, 40)
	d.eb(GUN, 29, 46)
	d.eb(GUN, 34, 46)
	d.eb(GUN, 33, 43)
	d.wall_row(true, 50, 27, 36, [31, 32])
	d.eu(RIFLES, 31, 44, "gate_guard", 2)
	d.eu(RIFLES, 32, 44, "gate_guard", 2)
	d.eu(ROCKETS, 32, 41, "gate_guard", 2)
	d.eu(RIFLES, 30, 12, "main_guard", 2)
	d.eu(RIFLES, 34, 12, "main_guard", 2)
	d.eu(ROCKETS, 32, 13, "main_guard", 2)
	d.eu(IFV, 27, 13, "main_guard")
	d.eu(IFV, 37, 13, "main_guard")
	d.eu(TANK, 32, 14, "main_guard")

	d.start = Vector2i(32, 87)
	d.objective = Vector2i(32, 6)
	d.point("hq", 32, 87)
	d.point("gate_hq", 32, 38)
	d.point("main_hq", 32, 6)
	d.point("track_start", 44, 68)
	d.point("track_end", 42, 38)
	d.point("gate", 31, 50)
	return d


# --- Mission 7: Warden's Keep -------------------------------------------------------
# The river meanders across the middle. A dam in the centre is the direct
# way, covered by a bridgehead. A ford in the west is held by the river
# base; a ford in the east is a long way through woods under a tower, and
# leads to the Keep's east ramp past its power plants. The Keep fills a
# rock-rimmed plateau on the Tarn heights with ramps south-west and east.

static func _m7() -> Draft:
	var d := Draft.new("Warden's Keep", 96, 96, 707)
	# The Tarn heights behind the Keep.
	d.rect(0, 0, 95, 1, ROCK, 1)
	d.stroke([0, 3, 10, 5, 20, 3, 30, 4, 34, 2], 2, ROCK, 1)
	d.stroke([62, 2, 72, 4, 84, 3, 95, 5], 2, ROCK, 1)
	d.rect(33, 0, 63, 3, ROCK, 1)
	# The Keep's plateau, its ramps cut as walled corridors.
	d.plateau(48, 14, 17, 11, [35, 21, 38, 25, 63, 13, 66, 15], true)
	d.rect(35, 22, 38, 25, GRASS, 0)
	d.rect(34, 21, 34, 25, ROCK, 1)
	d.rect(39, 21, 39, 25, ROCK, 1)
	d.rect(63, 13, 67, 15, GRASS, 0)
	d.rect(62, 12, 67, 12, ROCK, 1)
	d.rect(62, 16, 67, 16, ROCK, 1)
	# The river base's country: rock to its east and north, a gap in each.
	d.ridge([24, 24, 30, 27, 29, 34, 30, 37], 1)
	d.ridge([30, 42, 31, 47, 31, 53], 1)
	d.ridge([0, 23, 4, 24, 12, 22, 18, 24], 1)
	d.stroke([2, 17, 10, 13, 20, 15, 26, 11], 2, WOODS, -1, true, GRASS)
	d.disc(24, 20, 2, WOODS, -1, true, GRASS)
	# East woods the east ford way climbs through.
	d.stroke([90, 40, 84, 32, 80, 24, 74, 18], 3, WOODS, -1, true, GRASS)
	d.stroke([76, 42, 72, 34], 2, WOODS, -1, true, GRASS)
	d.ridge([88, 26, 92, 18], 1)
	d.rise(80, 40, 3, 2)
	# Between the Keep and the river.
	d.disc(42, 35, 2, WOODS, -1, true, GRASS)
	d.disc(57, 33, 2, WOODS, -1, true, GRASS)
	d.ridge([36, 40, 39, 38], 1)
	d.ridge([60, 41, 64, 38], 1)
	d.oval(68, 29, 3, 2, MUD, -1, true, GRASS)
	d.cells([52, 38, 53, 38, 52, 39], ROCK, 1)
	d.houses(66, 40, 3, 2, 6)
	# The river.
	d.band([0, 53, 8, 50, 16, 52, 24, 55, 32, 54, 40, 51, 48, 50, 56, 47, 64, 49, 72, 51, 80, 48, 88, 45, 95, 46], 3, WATER)
	d.cross(47, 40, 49, 60, BRIDGE)
	d.cross(11, 40, 14, 60, FORD)
	d.cross(84, 36, 87, 56, FORD)
	d.oval(13, 56, 3, 2, MUD, -1, true, GRASS)
	d.oval(86, 49, 3, 2, MUD, -1, true, GRASS)
	# South: the player's country.
	d.oval(20, 76, 5, 4, MUD, -1, true, GRASS)
	d.oval(20, 76, 3, 2, WATER, 0, false)
	d.stroke([4, 62, 10, 68, 8, 84], 2, WOODS, -1, true, GRASS)
	d.stroke([70, 64, 78, 70, 86, 66, 92, 74], 2, WOODS, -1, true, GRASS)
	d.ridge([30, 66, 34, 62], 1)
	d.ridge([64, 62, 68, 58], 1)
	d.houses(41, 60, 4, 3, 10)
	d.trail([48, 53, 48, 58], ROAD)
	d.trail([48, 47, 48, 45], ROAD)
	d.disc(28, 88, 2, WOODS, -1, true, GRASS)
	d.disc(70, 88, 2, WOODS, -1, true, GRASS)
	d.rise(76, 80, 4, 3)
	d.disc(84, 58, 2, WOODS, -1, true, GRASS)
	d.disc(56, 66, 2, WOODS, -1, true, GRASS)
	d.cells([24, 64, 25, 64, 24, 65], ROCK, 1)

	d.pb(HQ, 47, 85)
	d.pb(POWER, 41, 86)
	d.pb(POWER, 53, 86)
	d.pb(BARRACKS, 42, 81)
	d.pb(WORKS, 52, 80)
	d.pu(RIFLES, 44, 77, 4)
	d.pu(RIFLES, 46, 77, 4)
	d.pu(ROCKETS, 48, 77, 4)
	d.pu(MARKSMEN, 50, 77, 2)
	d.pu(SCOUT, 40, 78)
	d.pu(SCOUT, 56, 78)
	d.pu(IFV, 44, 79)
	d.pu(IFV, 47, 79)
	d.pu(IFV, 50, 79)
	d.pu(TANK, 45, 81)
	d.pu(TANK, 48, 81)
	d.pu(TANK, 50, 83)
	d.pu(ARTY, 45, 89)
	d.pu(ARTY, 51, 89)

	# The river base: walls across its three gaps, a gun on each.
	d.eb(HQ, 16, 34, "river")
	d.eb(POWER, 8, 29)
	d.eb(POWER, 12, 28)
	d.eb(BARRACKS, 22, 31)
	d.eb(WORKS, 7, 36)
	d.eb(TOWER, 20, 40)
	d.eb(BUNKER, 11, 44)
	d.eb(BUNKER, 17, 44)
	d.eb(BUNKER, 27, 37)
	d.eb(BUNKER, 23, 28)
	d.eb(GUN, 14, 43)
	d.eb(GUN, 27, 41)
	d.wall_row(true, 47, 0, 29, [13, 14])
	d.wall_col(true, 30, 36, 43, [39, 40])
	d.wall_row(true, 24, 17, 24, [20, 21])
	# The Keep. Listed oldest first: when power runs short the last ones go
	# dark. The east plants are the weak point: losing the one outside the
	# east ramp darkens a south-west ramp gun, losing the one inside as well
	# silences the whole south-west ramp (listed last).
	d.eb(HQ, 47, 11, "keep")
	d.eb(POWER, 38, 7)
	d.eb(POWER, 42, 6)
	d.eb(POWER, 53, 6)
	d.eb(POWER, 59, 9)
	d.eb(POWER, 69, 19)
	d.eb(BARRACKS, 37, 12)
	d.eb(BARRACKS, 55, 13)
	d.eb(WORKS, 41, 15)
	d.eb(WORKS, 51, 17)
	d.eb(LAB, 45, 6)
	d.eb(TOWER, 35, 13)
	d.eb(TOWER, 48, 21)
	d.eb(TOWER, 61, 7)
	d.eb(TOWER, 80, 40)
	d.eb(BUNKER, 45, 44, "bridgehead")
	d.eb(BUNKER, 51, 44, "bridgehead")
	d.eb(GUN, 48, 42, "bridgehead")
	d.eb(BUNKER, 60, 12)
	d.eb(BUNKER, 60, 16)
	d.eb(GUN, 58, 14)
	d.eb(BUNKER, 45, 16)
	d.eb(GUN, 51, 15)
	d.eb(BUNKER, 35, 17)
	d.eb(BUNKER, 36, 19)
	d.eb(BUNKER, 40, 20)
	d.eb(GUN, 38, 18)
	d.eb(GUN, 44, 21)
	d.wall_row(true, 24, 35, 38, [35])
	d.wall_row(true, 22, 35, 38, [38])
	d.wall_col(true, 66, 13, 15, [15])
	d.wall_col(true, 64, 13, 15, [13])
	d.wall_row(true, 46, 42, 54, [47, 48, 49])
	d.eu(RIFLES, 15, 39, "river_guard", 2)
	d.eu(RIFLES, 19, 38, "river_guard", 2)
	d.eu(ROCKETS, 17, 40, "river_guard", 2)
	d.eu(IFV, 13, 39, "river_guard")
	d.eu(IFV, 22, 36, "river_guard")
	d.eu(RIFLES, 44, 10, "keep_guard", 3)
	d.eu(RIFLES, 52, 10, "keep_guard", 3)
	d.eu(ROCKETS, 46, 9, "keep_guard", 2)
	d.eu(MARKSMEN, 50, 9, "keep_guard", 2)
	d.eu(IFV, 44, 13, "keep_guard")
	d.eu(IFV, 53, 13, "keep_guard")
	d.eu(IFV, 48, 16, "keep_guard")
	d.eu(TANK, 46, 19, "keep_guard")
	d.eu(TANK, 50, 20, "keep_guard")

	d.start = Vector2i(48, 86)
	d.objective = Vector2i(48, 12)
	d.point("hq", 48, 86)
	d.point("river_hq", 17, 35)
	d.point("keep_hq", 48, 12)
	d.point("dam", 48, 50)
	d.point("west_ford", 12, 51)
	d.point("east_ford", 85, 46)
	d.point("sw_ramp", 36, 25)
	d.point("e_ramp", 67, 14)
	return d


# --- Drawing -------------------------------------------------------------------

## A map being drawn, and the layout that goes on it. The painters take
## cells and polylines as flat lists of numbers: [x0, y0, x1, y1, ...].
class Draft:
	extends RefCounted

	var m: MapData
	var start := Vector2i.ZERO
	var objective := Vector2i.ZERO
	var points: Dictionary = {}
	var zones: Dictionary = {}
	var player: Array[Dictionary] = []
	var enemy: Array[Dictionary] = []
	var player_walls: Array = []
	var enemy_walls: Array = []
	var player_units: Array[Dictionary] = []
	var enemy_units: Array[Dictionary] = []

	func _init(map_name: String, width: int, tall: int, map_seed: int) -> void:
		m = MapData.new()
		m.name = map_name
		m.w = width
		m.h = tall
		m.seed_value = map_seed
		m._rng = map_seed * 7919 + 17
		m.terrain.resize(width * tall)
		m.height.resize(width * tall)
		m.river_dir = Vector2(1, 0)

	func rnd(n: int) -> int:
		return m._rand(maxi(n, 1))

	func t_at(x: int, y: int) -> int:
		return m.terrain[m.idx(x, y)] if m.inside(x, y) else -1

	func put(x: int, y: int, t: int, hgt: int = -1, only_on: int = -1) -> void:
		if not m.inside(x, y):
			return
		var i := m.idx(x, y)
		if only_on >= 0 and m.terrain[i] != only_on:
			return
		if t >= 0:
			m.terrain[i] = t
		if hgt >= 0:
			m.height[i] = hgt

	func cells(xy: Array, t: int, hgt: int = -1) -> void:
		for k in range(0, xy.size() - 1, 2):
			put(int(xy[k]), int(xy[k + 1]), t, hgt)

	func rect(x0: int, y0: int, x1: int, y1: int, t: int, hgt: int = -1, only_on: int = -1) -> void:
		for y in range(mini(y0, y1), maxi(y0, y1) + 1):
			for x in range(mini(x0, x1), maxi(x0, x1) + 1):
				put(x, y, t, hgt, only_on)

	## A rough-edged round patch.
	func disc(cx: int, cy: int, r: int, t: int, hgt: int = -1, rough: bool = true, only_on: int = -1) -> void:
		for y in range(cy - r - 1, cy + r + 2):
			for x in range(cx - r - 1, cx + r + 2):
				var d2 := (x - cx) * (x - cx) + (y - cy) * (y - cy)
				var lim := r * r + (rnd(r + 2) - 1 if rough else 0)
				if d2 <= lim:
					put(x, y, t, hgt, only_on)

	func oval(cx: int, cy: int, rx: int, ry: int, t: int, hgt: int = -1, rough: bool = true, only_on: int = -1) -> void:
		for y in range(cy - ry - 1, cy + ry + 2):
			for x in range(cx - rx - 1, cx + rx + 2):
				var q := (x - cx) * (x - cx) * 100 / maxi(rx * rx, 1) + (y - cy) * (y - cy) * 100 / maxi(ry * ry, 1)
				var lim := 100 + (rnd(25) - 12 if rough else 0)
				if q <= lim:
					put(x, y, t, hgt, only_on)

	## A box with rounded corners: a quarry floor or its wall.
	func squircle(cx: int, cy: int, rx: int, ry: int, t: int, hgt: int = -1, rough: bool = true) -> void:
		var rx4 := rx * rx * rx * rx
		var ry4 := ry * ry * ry * ry
		for y in range(cy - ry - 1, cy + ry + 2):
			for x in range(cx - rx - 1, cx + rx + 2):
				var dx := x - cx
				var dy := y - cy
				var q := dx * dx * dx * dx * 100 / rx4 + dy * dy * dy * dy * 100 / ry4
				var lim := 100 + (rnd(31) - 15 if rough else 0)
				if q <= lim:
					put(x, y, t, hgt)

	## A thick line: a ridge, a belt of woods, a valley floor.
	func stroke(pts: Array, r: int, t: int, hgt: int = -1, rough: bool = true, only_on: int = -1) -> void:
		for k in range(0, pts.size() - 3, 2):
			var ax := int(pts[k])
			var ay := int(pts[k + 1])
			var bx := int(pts[k + 2])
			var by := int(pts[k + 3])
			var steps := maxi(maxi(absi(bx - ax), absi(by - ay)), 1)
			for i in steps + 1:
				disc(ax + (bx - ax) * i / steps, ay + (by - ay) * i / steps, r, t, hgt, rough, only_on)

	## A path one or two cells wide that can always be walked: where it steps
	## diagonally it takes the cell beside it too. Roads skip water.
	func trail(pts: Array, t: int, hgt: int = -1, wide: int = 1) -> void:
		var px := int(pts[0])
		var py := int(pts[1])
		for k in range(0, pts.size() - 3, 2):
			var ax := int(pts[k])
			var ay := int(pts[k + 1])
			var bx := int(pts[k + 2])
			var by := int(pts[k + 3])
			var steps := maxi(maxi(absi(bx - ax), absi(by - ay)), 1)
			for i in steps + 1:
				var x := ax + (bx - ax) * i / steps
				var y := ay + (by - ay) * i / steps
				if x != px and y != py:
					_trail_cell(x, py, t, hgt, wide)
				_trail_cell(x, y, t, hgt, wide)
				px = x
				py = y

	func _trail_cell(x: int, y: int, t: int, hgt: int, wide: int) -> void:
		for dy in wide:
			for dx in wide:
				var cur := t_at(x + dx, y + dy)
				if cur == WATER or cur == FORD or cur == BRIDGE:
					continue
				put(x + dx, y + dy, t, hgt)

	## A band of even width along a line: a river or a stream.
	func band(pts: Array, wide: int, t: int, hgt: int = 0) -> void:
		for k in range(0, pts.size() - 3, 2):
			var ax := int(pts[k])
			var ay := int(pts[k + 1])
			var bx := int(pts[k + 2])
			var by := int(pts[k + 3])
			var flat := absi(bx - ax) >= absi(by - ay)
			var steps := maxi(maxi(absi(bx - ax), absi(by - ay)), 1)
			for i in steps + 1:
				var x := ax + (bx - ax) * i / steps
				var y := ay + (by - ay) * i / steps
				for j in wide:
					if flat:
						put(x, y + j - wide / 2, t, hgt)
					else:
						put(x + j - wide / 2, y, t, hgt)

	## Turns the water in a box into a crossing (bridge or ford).
	func cross(x0: int, y0: int, x1: int, y1: int, t: int) -> void:
		for y in range(y0, y1 + 1):
			for x in range(x0, x1 + 1):
				if t_at(x, y) == WATER:
					put(x, y, t, 0)

	## A rock ridge on a raised shoulder.
	func ridge(pts: Array, r: int) -> void:
		stroke(pts, r + 1, -1, 1, true)
		stroke(pts, r, ROCK, 1, true)

	## Raised ground.
	func rise(cx: int, cy: int, rx: int, ry: int) -> void:
		oval(cx, cy, rx, ry, -1, 1, true)

	func scatter(x0: int, y0: int, x1: int, y1: int, n: int, rmin: int, rmax: int, t: int, only_on: int = GRASS) -> void:
		for i in n:
			var cx := x0 + rnd(x1 - x0 + 1)
			var cy := y0 + rnd(y1 - y0 + 1)
			disc(cx, cy, rmin + rnd(rmax - rmin + 1), t, -1, true, only_on)

	## Ruined houses scattered through an oval: one or two cells each, on
	## open ground only, never touching another house end to end.
	func houses(cx: int, cy: int, rx: int, ry: int, n: int) -> void:
		var placed := 0
		var tries := 0
		while placed < n and tries < n * 12:
			tries += 1
			var x := cx - rx + rnd(rx * 2 + 1)
			var y := cy - ry + rnd(ry * 2 + 1)
			var q := (x - cx) * (x - cx) * 100 / maxi(rx * rx, 1) + (y - cy) * (y - cy) * 100 / maxi(ry * ry, 1)
			if q > 100 or t_at(x, y) != GRASS:
				continue
			var crowded := false
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					if (dx != 0 or dy != 0) and absi(dx) + absi(dy) == 1 and t_at(x + dx, y + dy) == RUBBLE:
						crowded = true
			if crowded:
				continue
			put(x, y, RUBBLE, 0)
			placed += 1

	## Rows of open ground whose half-width and centre change steadily from
	## one row to another: a valley funnelling into a gorge.
	func funnel(cx0: int, y0: int, hw0: int, cx1: int, y1: int, hw1: int, jitter: int) -> void:
		var span := maxi(absi(y1 - y0), 1)
		var dir := 1 if y1 >= y0 else -1
		for k in span + 1:
			var y := y0 + k * dir
			var cx := cx0 + (cx1 - cx0) * k / span
			var hw := hw0 + (hw1 - hw0) * k / span
			var left := cx - hw - rnd(jitter + 1)
			var right := cx + hw + rnd(jitter + 1)
			for x in range(left, right + 1):
				put(x, y, GRASS, 0)

	## A flat top at height 1 inside a rim of rock two cells thick, open where
	## the ramp boxes [x0, y0, x1, y1, ...] cross the rim. boxy gives a box
	## with rounded corners instead of an oval.
	func plateau(cx: int, cy: int, rx: int, ry: int, ramps: Array, boxy: bool = false) -> void:
		for y in range(cy - ry - 1, cy + ry + 2):
			for x in range(cx - rx - 1, cx + rx + 2):
				var dx := x - cx
				var dy := y - cy
				if _shape(dx, dy, rx, ry, boxy) > 100:
					continue
				if _shape(dx, dy, maxi(rx - 2, 1), maxi(ry - 2, 1), boxy) <= 100:
					put(x, y, GRASS, 1)
					continue
				var ramp := false
				for k in range(0, ramps.size() - 3, 4):
					if x >= int(ramps[k]) and x <= int(ramps[k + 2]) and y >= int(ramps[k + 1]) and y <= int(ramps[k + 3]):
						ramp = true
				if ramp:
					put(x, y, GRASS, 0)
				else:
					put(x, y, ROCK, 1)

	func _shape(dx: int, dy: int, rx: int, ry: int, boxy: bool) -> int:
		if boxy:
			return dx * dx * dx * dx * 100 / (rx * rx * rx * rx) + dy * dy * dy * dy * 100 / (ry * ry * ry * ry)
		return dx * dx * 100 / (rx * rx) + dy * dy * 100 / (ry * ry)

	# --- Layout ------------------------------------------------------------------

	func pb(type: int, x: int, y: int) -> void:
		player.append({"type": type, "x": x, "y": y})

	func eb(type: int, x: int, y: int, tag: String = "") -> void:
		enemy.append({"type": type, "x": x, "y": y, "tag": tag})

	func pwall(x0: int, y0: int, x1: int, y1: int) -> void:
		player_walls.append([x0, y0, x1, y1])

	func ewall(x0: int, y0: int, x1: int, y1: int) -> void:
		enemy_walls.append([x0, y0, x1, y1])

	func pu(cls: int, x: int, y: int, n: int = 1) -> void:
		for i in n:
			player_units.append({"cls": cls, "x": x, "y": y})

	func eu(cls: int, x: int, y: int, tag: String = "", n: int = 1) -> void:
		for i in n:
			enemy_units.append({"cls": cls, "x": x, "y": y, "tag": tag})

	func point(name: String, x: int, y: int) -> void:
		points[name] = Vector2i(x, y)

	func zone(name: String, x0: int, y0: int, x1: int, y1: int) -> void:
		zones[name] = Rect2i(x0, y0, x1 - x0 + 1, y1 - y0 + 1)

	func _wallable(x: int, y: int) -> bool:
		var t := t_at(x, y)
		return t == GRASS or t == ROAD or t == MUD or t == WOODS or t == RUBBLE

	## A wall along row y from x0 to x1, open at the gap columns and wherever
	## the ground cannot take a wall: one wall line for each run.
	func wall_row(enemy_side: bool, y: int, x0: int, x1: int, gaps: Array) -> void:
		var run := -1
		for x in range(x0, x1 + 2):
			var ok := x <= x1 and not gaps.has(x) and _wallable(x, y)
			if ok and run < 0:
				run = x
			elif not ok and run >= 0:
				if enemy_side:
					ewall(run, y, x - 1, y)
				else:
					pwall(run, y, x - 1, y)
				run = -1

	func wall_col(enemy_side: bool, x: int, y0: int, y1: int, gaps: Array) -> void:
		var run := -1
		for y in range(y0, y1 + 2):
			var ok := y <= y1 and not gaps.has(y) and _wallable(x, y)
			if ok and run < 0:
				run = y
			elif not ok and run >= 0:
				if enemy_side:
					ewall(x, run, x, y - 1)
				else:
					pwall(x, run, x, y - 1)
				run = -1

	# --- Finishing -----------------------------------------------------------------

	## Water, crossings and roads lie low; rock stands high.
	func _settle() -> void:
		for i in m.terrain.size():
			var t := m.terrain[i]
			if t == WATER or t == FORD or t == BRIDGE or t == ROAD:
				m.height[i] = 0
			elif t == ROCK:
				m.height[i] = 1

	## Clears and levels a building's footprint: woods and ruins under it go,
	## and it takes the height most of it already has. Rock and water are
	## left alone, so a building put on them is reported by populate().
	func _pad(type: int, x: int, y: int) -> void:
		var size: int = Tables.BUILDINGS[type]["size"]
		var hi := 0
		var lo := 0
		for yy in range(y, y + size):
			for xx in range(x, x + size):
				var t := t_at(xx, yy)
				if t == GRASS or t == ROAD or t == MUD or t == WOODS or t == RUBBLE:
					if m.height[m.idx(xx, yy)] > 0:
						hi += 1
					else:
						lo += 1
		var level := 1 if hi > 0 and hi >= lo else 0
		for yy in range(y, y + size):
			for xx in range(x, x + size):
				var t := t_at(xx, yy)
				if t == WOODS or t == RUBBLE:
					put(xx, yy, GRASS)
					t = GRASS
				if t == GRASS or t == MUD or (t == ROAD and level == 0):
					put(xx, yy, -1, level)

	## Closes off scraps of open ground that nothing can walk to from the
	## start (a cell or two caught between rocks): they become rock.
	func _fill_pockets(limit: int) -> void:
		var n := m.w * m.h
		var seen := PackedByteArray()
		seen.resize(n)
		var s0 := m.idx(clampi(start.x, 0, m.w - 1), clampi(start.y, 0, m.h - 1))
		_flood(s0, seen, 1)
		for c in n:
			if seen[c] != 0 or not _walkable(c):
				continue
			var part := _flood(c, seen, 2)
			if part.size() <= limit:
				for k in part:
					m.terrain[k] = ROCK
					m.height[k] = 1

	func _walkable(c: int) -> bool:
		var t := m.terrain[c]
		return t != WATER and t != ROCK

	func _flood(c0: int, seen: PackedByteArray, mark: int) -> PackedInt32Array:
		var q := PackedInt32Array([c0])
		seen[c0] = mark
		var head := 0
		while head < q.size():
			var c := q[head]
			head += 1
			var cx := c % m.w
			var cy := c / m.w
			for d in 8:
				var nx := cx + Pathfinder.DX[d]
				var ny := cy + Pathfinder.DY[d]
				if not m.inside(nx, ny):
					continue
				var ni := ny * m.w + nx
				if seen[ni] != 0 or not _walkable(ni):
					continue
				if d & 1 and (not _walkable(cy * m.w + nx) or not _walkable(ny * m.w + cx)):
					continue
				seen[ni] = mark
				q.append(ni)
		return q

	func finish() -> Dictionary:
		_settle()
		_fill_pockets(24)
		for b: Dictionary in player:
			_pad(int(b["type"]), int(b["x"]), int(b["y"]))
		for b: Dictionary in enemy:
			_pad(int(b["type"]), int(b["x"]), int(b["y"]))
		for list: Array in [player_walls, enemy_walls]:
			for wl: Array in list:
				for c in World.line_cells(int(wl[0]), int(wl[1]), int(wl[2]), int(wl[3])):
					var t := t_at(c.x, c.y)
					if t == WOODS or t == RUBBLE:
						put(c.x, c.y, GRASS)
		_settle()
		m.starts = [start, objective]
		return {
			"map": m,
			"points": points,
			"zones": zones,
			"player": player,
			"enemy": enemy,
			"player_walls": player_walls,
			"enemy_walls": enemy_walls,
			"player_units": player_units,
			"enemy_units": enemy_units,
		}
