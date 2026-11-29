extends SceneTree
## Builds every campaign map, places its layout and checks it. For each key:
## prints the map as text, lists anything populate() could not place,
## checks routes from the player's start to every enemy headquarters and
## every named point, finds separate approaches to each enemy headquarters
## (and what guards each), checks enemy power and the player's building
## room, and writes a top-down picture to build/maps/<key>.png.
##
## Run from the repo root:
##   godot --headless --path game --script res://tools/campaign_map_check.gd
##   godot --headless --path game --script res://tools/campaign_map_check.gd -- m2 m3 noascii
## Exits with 1 when any check fails.

const CELL := 12        ## Pixels per cell in the picture.
const MARGIN := 28      ## Room for the title and the grid numbers.
const ASSAULT := ["m1", "m2", "m3", "m4", "m6", "m7"]
const BAND := 3         ## Approach search: cells round an earlier route that are closed off...
const KEEP_START := 14  ## ...except this close to the start...
const KEEP_GOAL := 10   ## ...and this close to the headquarters.
## Routes through named crossings, per map and headquarters tag: each entry
## is a chain of points walked in turn before the headquarters.
const VIA := {
	"m1": {"camp": [["bridge"], ["ford"]]},
	"m2": {"mill": [["road_bridge"], ["west_ford", "west_gate"], ["east_bridge"]]},
	"m3": {"relay": [["west_path", "sw_ramp"], ["east_path", "e_ramp"]]},
	"m4": {"outpost": [["south_cut"], ["west_cut"], ["haul_road"]]},
	"m6": {"gate": [["gate"], ["track_start", "track_end"]], "main": [["gate"], ["track_start", "track_end"]]},
	"m7": {"keep": [["dam", "sw_ramp"], ["dam", "e_ramp"], ["east_ford", "e_ramp"]], "river": [["west_ford"], ["dam"]]},
}

const FONT := {
	"A": ".#. #.# ### #.# #.#", "B": "##. #.# ##. #.# ##.", "C": ".## #.. #.. #.. .##", "D": "##. #.# #.# #.# ##.",
	"E": "### #.. ##. #.. ###", "F": "### #.. ##. #.. #..", "G": ".## #.. #.# #.# .##", "H": "#.# #.# ### #.# #.#",
	"I": "### .#. .#. .#. ###", "J": "..# ..# ..# #.# .#.", "K": "#.# #.# ##. #.# #.#", "L": "#.. #.. #.. #.. ###",
	"M": "#.# ### ### #.# #.#", "N": "##. #.# #.# #.# #.#", "O": ".#. #.# #.# #.# .#.", "P": "##. #.# ##. #.. #..",
	"Q": ".#. #.# #.# ##. .##", "R": "##. #.# ##. #.# #.#", "S": ".## #.. .#. ..# ##.", "T": "### .#. .#. .#. .#.",
	"U": "#.# #.# #.# #.# ###", "V": "#.# #.# #.# #.# .#.", "W": "#.# #.# ### ### #.#", "X": "#.# #.# .#. #.# #.#",
	"Y": "#.# #.# .#. .#. .#.", "Z": "### ..# .#. #.. ###", "0": "### #.# #.# #.# ###", "1": ".#. ##. .#. .#. ###",
	"2": "##. ..# .#. #.. ###", "3": "##. ..# .#. ..# ##.", "4": "#.# #.# ### ..# ..#", "5": "### #.. ##. ..# ##.",
	"6": ".## #.. ### #.# ###", "7": "### ..# .#. .#. .#.", "8": "### #.# ### #.# ###", "9": "### #.# ### ..# ##.",
	"_": "... ... ... ... ###", "-": "... ... ### ... ...", " ": "... ... ... ... ...", ".": "... ... ... ... .#.",
	":": "... .#. ... .#. ...", "/": "..# ..# .#. #.. #..", "(": ".#. #.. #.. #.. .#.", ")": ".#. ..# ..# ..# .#.",
	",": "... ... ... .#. #..", "=": "... ### ... ### ...", "+": "... .#. ### .#. ...", "%": "#.# ..# .#. #.. #.#",
}

var _out_dir := ""
var _ascii := true


func _init() -> void:
	var keys := CampaignMaps.keys()
	var picked: PackedStringArray = []
	for a in OS.get_cmdline_user_args():
		if a == "noascii":
			_ascii = false
		else:
			picked.append(a)
	if not picked.is_empty():
		keys = picked
	_out_dir = ProjectSettings.globalize_path("res://").path_join("../build/maps").simplify_path()
	DirAccess.make_dir_recursive_absolute(_out_dir)
	var failed := 0
	for key in keys:
		var errors := _check(key)
		if errors > 0:
			failed += 1
		print("== %s: %s" % [key, "OK" if errors == 0 else "%d problem(s)" % errors])
		print("")
	print("%d map(s) checked, %d with problems. Pictures in %s" % [keys.size(), failed, _out_dir])
	quit(1 if failed > 0 else 0)


func _check(key: String) -> int:
	var errors := 0
	var data := CampaignMaps.build(key)
	if data.is_empty():
		print("unknown map key ", key)
		return 1
	var m: MapData = data["map"]
	var wd := World.new(m, 2, PackedInt32Array([0, 1]), PackedInt32Array([0, 1]))
	var problems := CampaignMaps.populate(wd, data, 0, 1)
	print("== %s  \"%s\"  %d x %d" % [key, m.name, m.w, m.h])
	if _ascii:
		_print_ascii(wd)
	for p in problems:
		print("  PLACE  ", p)
		errors += 1

	# Ground make-up.
	var counts: PackedInt32Array = []
	counts.resize(Tables.TERRAIN.size())
	var high := 0
	for i in m.w * m.h:
		counts[m.terrain[i]] += 1
		if m.height[i] > 0:
			high += 1
	var total := m.w * m.h
	var mix: PackedStringArray = []
	for t in Tables.TERRAIN.size():
		if counts[t] > 0:
			mix.append("%s %d%%" % [String(Tables.TERRAIN[t]["name"]).to_lower(), counts[t] * 100 / total])
	print("  ground: ", ", ".join(mix), "; high ground %d%%" % (high * 100 / total))
	if counts[Tables.T_WOODS] * 100 / total >= 18:
		print("  WARN   woods cover %d%% (aim under 18%%)" % (counts[Tables.T_WOODS] * 100 / total))

	# What stands where.
	for side in 2:
		var by_type: Dictionary = {}
		for b in wd.b_top:
			if wd.b_hp[b] > 0 and wd.b_side[b] == side:
				var t := wd.b_type[b]
				by_type[t] = int(by_type.get(t, 0)) + 1
		if by_type.is_empty():
			continue
		var parts: PackedStringArray = []
		for t: int in by_type:
			parts.append("%d %s" % [by_type[t], Tables.BUILDINGS[t]["key"]])
		var units := 0
		for i in wd.u_top:
			if wd.u_hp[i] > 0 and wd.u_side[i] == side:
				units += 1
		print("  %s: %s; %d units; power supply %d demand %d" % ["player" if side == 0 else "enemy", ", ".join(parts), units, wd.s_supply[side], wd.energy_demand(side)])
		if side == 1 and wd.s_supply[side] < wd.energy_demand(side):
			print("  POWER  enemy supply %d is below demand %d" % [wd.s_supply[side], wd.energy_demand(side)])
			errors += 1
	if (data["player"] as Array).is_empty() and (data["player_units"] as Array).is_empty():
		print("  NOTE   no player forces at start")

	# Room to build round the player's High Command.
	for b in wd.b_top:
		if wd.b_hp[b] > 0 and wd.b_side[b] == 0 and wd.b_type[b] == Tables.B_HQ:
			var room := _build_room(wd, b)
			print("  player HQ build room: %d free buildable cells on its level within %d" % [room, Tables.BUILD_RADIUS])
			if room < 60:
				print("  ROOM   fewer than 60 buildable cells round the player HQ")
				errors += 1

	# Units sealed in, buildings with no way round them.
	errors += _check_rings(wd)
	var start: Vector2i = m.starts[0]
	var s_cell := _near_free(wd, start, wd.cost_inf)
	if s_cell < 0:
		print("  ROUTE  no free cell at the player start ", start)
		return errors + 1
	errors += _check_pockets(wd, s_cell)

	# Routes.
	var routes: Array = []  # [colour index, PackedInt32Array]
	var hqs: Array = []
	for b in wd.b_top:
		if wd.b_hp[b] > 0 and wd.b_side[b] == 1 and wd.b_type[b] == Tables.B_HQ:
			hqs.append(b)
	for b: int in hqs:
		var tag := _tag_at(data, wd.b_x[b], wd.b_y[b])
		var rs := _approaches(wd, s_cell, b, tag, key in ASSAULT)
		errors += int(rs[0])
		for p: PackedInt32Array in rs[1]:
			routes.append(p)
		var chains: Array = VIA.get(key, {}).get(tag, [])
		for chain: Array in chains:
			errors += _via(wd, data, s_cell, b, chain)
	var points: Dictionary = data["points"]
	for name: String in points:
		var pt: Vector2i = points[name]
		for kind in 2:
			var cost := wd.cost_inf if kind == 0 else wd.cost_veh
			var res := _route_to_cells(wd, cost, s_cell, _goal_cells(wd, pt.x, pt.y, 1), false, PackedByteArray())
			if res.is_empty():
				var res2 := _route_to_cells(wd, cost, s_cell, _goal_cells(wd, pt.x, pt.y, 1), true, PackedByteArray())
				if res2.is_empty():
					print("  ROUTE  no %s route to point %s %s" % ["infantry" if kind == 0 else "vehicle", name, pt])
					errors += 1
				elif kind == 0:
					print("  note   point %s %s is behind walls (reachable by breaching)" % [name, pt])
	print("  points: ", ", ".join(_names(points)))
	var zones: Dictionary = data["zones"]
	if not zones.is_empty():
		print("  zones: ", ", ".join(_names(zones)))
	_picture(key, wd, data, routes)
	return errors


func _names(d: Dictionary) -> PackedStringArray:
	var out: PackedStringArray = []
	for k: String in d:
		out.append("%s %s" % [k, str(d[k])])
	return out


func _tag_at(data: Dictionary, x: int, y: int) -> String:
	for e: Dictionary in data["enemy"]:
		if int(e["x"]) == x and int(e["y"]) == y:
			return String(e.get("tag", ""))
	return ""


# --- Text map ------------------------------------------------------------------

func _print_ascii(wd: World) -> void:
	var glyph := ".=T~w:%#+"
	var head := "    "
	for x in wd.w:
		head += str(x / 10) if x % 10 == 0 else " "
	print(head)
	for y in wd.h:
		var line := "%3d " % y
		for x in wd.w:
			var c := y * wd.w + x
			var ch := glyph[wd.terrain[c]]
			if wd.height[c] > 0 and ch == ".":
				ch = "^"
			if wd.occ_bld[c] != 0:
				var b := wd.occ_bld[c] - 1
				ch = "HPBVLGAD|TC"[wd.b_type[b]]
				if wd.b_side[b] == 0:
					ch = ch.to_lower()
			elif wd.cell_has_unit(c):
				var u := wd.unit_in(c) - 1
				ch = "u" if wd.u_side[u] == 0 else "e"
			line += ch
		print(line)


# --- Checks --------------------------------------------------------------------

func _build_room(wd: World, hq: int) -> int:
	var x0 := wd.b_x[hq]
	var y0 := wd.b_y[hq]
	var lvl := wd.height[y0 * wd.w + x0]
	var r := Tables.BUILD_RADIUS
	var n := 0
	for y in range(y0 - r, y0 + 3 + r):
		for x in range(x0 - r, x0 + 3 + r):
			if x < 0 or y < 0 or x >= wd.w or y >= wd.h:
				continue
			var c := y * wd.w + x
			if wd.tr_build[wd.terrain[c]] != 0 and wd.occ_bld[c] == 0 and wd.height[c] == lvl:
				n += 1
	return n


func _check_rings(wd: World) -> int:
	var errors := 0
	for b in wd.b_top:
		if wd.b_hp[b] <= 0 or wd.b_type[b] == Tables.B_WALL:
			continue
		var size := wd.bc_size[wd.b_type[b]]
		var open := 0
		var touching: PackedStringArray = []
		for y in range(wd.b_y[b] - 1, wd.b_y[b] + size + 1):
			for x in range(wd.b_x[b] - 1, wd.b_x[b] + size + 1):
				if x < 0 or y < 0 or x >= wd.w or y >= wd.h:
					continue
				if x >= wd.b_x[b] and x < wd.b_x[b] + size and y >= wd.b_y[b] and y < wd.b_y[b] + size:
					continue
				var c := y * wd.w + x
				var o := wd.occ_bld[c]
				if o == 0:
					if wd.cost_inf[c] > 0:
						open += 1
				elif o - 1 != b and wd.b_type[o - 1] != Tables.B_WALL:
					var what: String = Tables.BUILDINGS[wd.b_type[o - 1]]["key"]
					if not touching.has(what):
						touching.append(what)
		var name: String = Tables.BUILDINGS[wd.b_type[b]]["key"]
		var who := "player" if wd.b_side[b] == 0 else "enemy"
		if open == 0:
			print("  SEALED %s %s at %d,%d has no open cell round it" % [who, name, wd.b_x[b], wd.b_y[b]])
			errors += 1
		if not touching.is_empty() and size > 1:
			print("  WARN   %s %s at %d,%d touches %s (leave a lane)" % [who, name, wd.b_x[b], wd.b_y[b], ", ".join(touching)])
	return errors


## Ground nobody can walk to from the start, walls counted as open (they can
## be breached). A pocket holding a unit or a building door is a fault.
func _check_pockets(wd: World, s_cell: int) -> int:
	var n := wd.w * wd.h
	var seen := PackedByteArray()
	seen.resize(n)
	var q := PackedInt32Array([s_cell])
	seen[s_cell] = 1
	var head := 0
	while head < q.size():
		var c := q[head]
		head += 1
		var cx := c % wd.w
		var cy := c / wd.w
		for d in 8:
			var nx := cx + Pathfinder.DX[d]
			var ny := cy + Pathfinder.DY[d]
			if nx < 0 or ny < 0 or nx >= wd.w or ny >= wd.h:
				continue
			var ni := ny * wd.w + nx
			if seen[ni] != 0 or not _open(wd, ni, true):
				continue
			if d & 1:
				if not _open(wd, cy * wd.w + nx, true) or not _open(wd, ny * wd.w + cx, true):
					continue
			seen[ni] = 1
			q.append(ni)
	var errors := 0
	var lost := 0
	var where: PackedStringArray = []
	for c in n:
		if seen[c] == 0 and _open(wd, c, true):
			lost += 1
			if wd.cell_has_unit(c):
				print("  POCKET a unit at %d,%d cannot reach the start" % [c % wd.w, c / wd.w])
				errors += 1
			if where.size() < 6:
				where.append("%d,%d" % [c % wd.w, c / wd.w])
	if lost > 0:
		print("  WARN   %d walkable cell(s) cut off from the start, e.g. %s" % [lost, " ".join(where)])
	return errors


func _open(wd: World, c: int, walls_open: bool) -> bool:
	if wd.cost_inf[c] == 0:
		return false
	var o := wd.occ_bld[c]
	if o == 0:
		return true
	return walls_open and wd.b_type[o - 1] == Tables.B_WALL


func _near_free(wd: World, at: Vector2i, cost: PackedInt32Array) -> int:
	for r in 6:
		for y in range(at.y - r, at.y + r + 1):
			for x in range(at.x - r, at.x + r + 1):
				if x < 0 or y < 0 or x >= wd.w or y >= wd.h or maxi(absi(x - at.x), absi(y - at.y)) != r:
					continue
				var c := y * wd.w + x
				if cost[c] > 0 and wd.occ_bld[c] == 0:
					return c
	return -1


## Cells a route may end on to reach (x, y): the cell itself when it is
## open, else the open cells round the building or obstacle there.
func _goal_cells(wd: World, x: int, y: int, size: int) -> PackedInt32Array:
	var out: PackedInt32Array = []
	if size == 1 and wd.cost_inf[y * wd.w + x] > 0 and wd.occ_bld[y * wd.w + x] == 0:
		out.append(y * wd.w + x)
		return out
	var x0 := x
	var y0 := y
	var o := wd.occ_bld[y * wd.w + x]
	if size == 1 and o != 0:
		var b := o - 1
		x0 = wd.b_x[b]
		y0 = wd.b_y[b]
		size = wd.bc_size[wd.b_type[b]]
	for r in range(1, 4):
		for yy in range(y0 - r, y0 + size + r):
			for xx in range(x0 - r, x0 + size + r):
				if xx < 0 or yy < 0 or xx >= wd.w or yy >= wd.h:
					continue
				if xx >= x0 - r + 1 and xx < x0 + size + r - 1 and yy >= y0 - r + 1 and yy < y0 + size + r - 1:
					continue
				var c := yy * wd.w + xx
				if wd.cost_inf[c] > 0 and wd.occ_bld[c] == 0:
					out.append(c)
		if not out.is_empty():
			return out
	return out


## Shortest route over the ground costs (as the game's pathfinder counts
## them) to the nearest of the goal cells. Returns [path, cost] or [].
## band: cells closed for this search (may be empty).
func _route_to_cells(wd: World, cost: PackedInt32Array, start: int, goals: PackedInt32Array, walls_open: bool, band: PackedByteArray) -> Array:
	if goals.is_empty():
		return []
	var n := wd.w * wd.h
	var dist := PackedInt32Array()
	dist.resize(n)
	dist.fill(1 << 30)
	var came := PackedInt32Array()
	came.resize(n)
	came.fill(-1)
	var is_goal := PackedByteArray()
	is_goal.resize(n)
	for g in goals:
		is_goal[g] = 1
	var heap := PackedInt64Array()
	dist[start] = 0
	heap.append(start)
	var use_band := not band.is_empty()
	var found := -1
	while not heap.is_empty():
		var top := _pop(heap)
		var c := int(top % n)
		var dc := int(top / n)
		if dc > dist[c]:
			continue
		if is_goal[c] != 0:
			found = c
			break
		var cx := c % wd.w
		var cy := c / wd.w
		for d in 8:
			var nx := cx + Pathfinder.DX[d]
			var ny := cy + Pathfinder.DY[d]
			if nx < 0 or ny < 0 or nx >= wd.w or ny >= wd.h:
				continue
			var ni := ny * wd.w + nx
			if not _passable(wd, cost, ni, walls_open) or (use_band and band[ni] != 0):
				continue
			var step := cost[ni]
			if d & 1:
				var a := cy * wd.w + nx
				var bb := ny * wd.w + cx
				if not _passable(wd, cost, a, walls_open) or not _passable(wd, cost, bb, walls_open):
					continue
				if use_band and (band[a] != 0 or band[bb] != 0):
					continue
				step *= 14
			else:
				step *= 10
			var nd := dc + step
			if nd < dist[ni]:
				dist[ni] = nd
				came[ni] = c
				_push(heap, int(nd) * n + ni)
	if found < 0:
		return []
	var path := PackedInt32Array()
	var k := found
	while k != start and k >= 0:
		path.append(k)
		k = came[k]
	path.reverse()
	return [path, dist[found]]


func _passable(wd: World, cost: PackedInt32Array, c: int, walls_open: bool) -> bool:
	if cost[c] == 0:
		return false
	var o := wd.occ_bld[c]
	if o == 0:
		return true
	return walls_open and wd.b_type[o - 1] == Tables.B_WALL


func _push(heap: PackedInt64Array, v: int) -> void:
	heap.append(v)
	var i := heap.size() - 1
	while i > 0:
		var p := (i - 1) >> 1
		if heap[p] <= v:
			break
		heap[i] = heap[p]
		i = p
	heap[i] = v


func _pop(heap: PackedInt64Array) -> int:
	var top := heap[0]
	var last := heap[heap.size() - 1]
	heap.resize(heap.size() - 1)
	var size := heap.size()
	if size > 0:
		var i := 0
		while true:
			var l := i * 2 + 1
			if l >= size:
				break
			var r := l + 1
			var mm := l
			if r < size and heap[r] < heap[l]:
				mm = r
			if heap[mm] >= last:
				break
			heap[i] = heap[mm]
			i = mm
		heap[i] = last
	return top


## Routes to one enemy headquarters, for infantry and vehicles, then up to
## two more that avoid the corridor of the routes found before. Returns
## [errors, paths to draw].
func _approaches(wd: World, s_cell: int, hq: int, tag: String, assault: bool) -> Array:
	var errors := 0
	var drawn: Array = []
	var goals := _goal_cells(wd, wd.b_x[hq], wd.b_y[hq], 3)
	var hc := Vector2i(wd.b_x[hq] + 1, wd.b_y[hq] + 1)
	var label := "enemy HQ \"%s\" at %d,%d" % [tag, hc.x, hc.y]
	var walls_open := false
	var first := _route_to_cells(wd, wd.cost_inf, s_cell, goals, false, PackedByteArray())
	if first.is_empty():
		first = _route_to_cells(wd, wd.cost_inf, s_cell, goals, true, PackedByteArray())
		if first.is_empty():
			print("  ROUTE  no infantry route to %s, even through walls" % label)
			return [1, drawn]
		walls_open = true
		print("  note   %s is walled in on purpose: reached only by breaching" % label)
	var veh := _route_to_cells(wd, wd.cost_veh, s_cell, goals, walls_open, PackedByteArray())
	if veh.is_empty():
		print("  ROUTE  no vehicle route to %s" % label)
		errors += 1
	print("  %s: infantry %s, vehicle %s" % [label, _len_text(first), _len_text(veh)])
	var paths: Array = [first[0]]
	var n := wd.w * wd.h
	var sx := s_cell % wd.w
	var sy := s_cell / wd.w
	for k in range(1, 3):
		var band := PackedByteArray()
		band.resize(n)
		for p: PackedInt32Array in paths:
			for c in p:
				var cx := c % wd.w
				var cy := c / wd.w
				for yy in range(cy - BAND, cy + BAND + 1):
					for xx in range(cx - BAND, cx + BAND + 1):
						if xx < 0 or yy < 0 or xx >= wd.w or yy >= wd.h:
							continue
						if maxi(absi(xx - sx), absi(yy - sy)) <= KEEP_START:
							continue
						if maxi(absi(xx - hc.x), absi(yy - hc.y)) <= KEEP_GOAL:
							continue
						band[yy * wd.w + xx] = 1
		var alt := _route_to_cells(wd, wd.cost_inf, s_cell, goals, walls_open, band)
		if alt.is_empty():
			break
		paths.append(alt[0])
	for i in paths.size():
		var p: PackedInt32Array = paths[i]
		var walls := 0
		for c in p:
			if wd.occ_bld[c] != 0:
				walls += 1
		print("    approach %s: %d cells%s; %s" % ["ABC"[i], p.size(), " (%d wall cells to breach)" % walls if walls > 0 else "", _guards(wd, p)])
		drawn.append(p)
	if assault and paths.size() < 2:
		print("  ROUTE  only one approach to %s" % label)
		errors += 1
	return [errors, drawn]


## The route from the start through each named point of the chain in turn
## to the headquarters, with what guards it.
func _via(wd: World, data: Dictionary, s_cell: int, hq: int, chain: Array) -> int:
	var points: Dictionary = data["points"]
	var at := s_cell
	var whole := PackedInt32Array()
	var walls_open := false
	var legs: PackedStringArray = []
	for name: String in chain:
		if not points.has(name):
			print("  ROUTE  via point %s is not defined" % name)
			return 1
		var pt: Vector2i = points[name]
		var leg := _route_to_cells(wd, wd.cost_inf, at, _goal_cells(wd, pt.x, pt.y, 1), false, PackedByteArray())
		if leg.is_empty():
			leg = _route_to_cells(wd, wd.cost_inf, at, _goal_cells(wd, pt.x, pt.y, 1), true, PackedByteArray())
			walls_open = true
		if leg.is_empty():
			print("  ROUTE  no route to via point %s" % name)
			return 1
		var lp: PackedInt32Array = leg[0]
		whole.append_array(lp)
		legs.append(str(lp.size()))
		if not lp.is_empty():
			at = lp[lp.size() - 1]
	var last := _route_to_cells(wd, wd.cost_inf, at, _goal_cells(wd, wd.b_x[hq], wd.b_y[hq], 3), false, PackedByteArray())
	if last.is_empty():
		last = _route_to_cells(wd, wd.cost_inf, at, _goal_cells(wd, wd.b_x[hq], wd.b_y[hq], 3), true, PackedByteArray())
		walls_open = true
	if last.is_empty():
		print("  ROUTE  no route from %s to the headquarters" % chain[chain.size() - 1])
		return 1
	var lp2: PackedInt32Array = last[0]
	whole.append_array(lp2)
	legs.append(str(lp2.size()))
	print("    via %s: %d cells (%s)%s; %s" % [" > ".join(PackedStringArray(chain)), whole.size(), " + ".join(legs), " through walls" if walls_open else "", _guards(wd, whole)])
	return 0


func _len_text(r: Array) -> String:
	if r.is_empty():
		return "none"
	var p: PackedInt32Array = r[0]
	return "%d cells (weighted %d)" % [p.size(), int(r[1]) / 30]


## Which enemy guns can hit a route, and which towers watch it.
func _guards(wd: World, p: PackedInt32Array) -> String:
	var bunkers := 0
	var guns := 0
	var towers := 0
	for b in wd.b_top:
		if wd.b_hp[b] <= 0 or wd.b_side[b] != 1:
			continue
		var t := wd.b_type[b]
		var r := 0
		if t == Tables.B_BUNKER:
			r = int(Tables.WEAPONS[Tables.W_BUNKER_MG]["range"])
		elif t == Tables.B_TURRET:
			r = int(Tables.WEAPONS[Tables.W_AT_GUN]["range"])
		elif t == Tables.B_TOWER:
			r = int(Tables.BUILDINGS[Tables.B_TOWER]["sight"])
		else:
			continue
		var bx := wd.b_x[b]
		var by := wd.b_y[b]
		var hb := wd.height[by * wd.w + bx]
		for c in p:
			var cx := c % wd.w
			var cy := c / wd.w
			var rr := r
			if t != Tables.B_TOWER and hb > wd.height[c]:
				rr += Tables.HIGH_GROUND_RANGE
			var d2 := (cx - bx) * (cx - bx) + (cy - by) * (cy - by)
			if d2 <= rr * rr + rr:
				if t == Tables.B_BUNKER:
					bunkers += 1
				elif t == Tables.B_TURRET:
					guns += 1
				else:
					towers += 1
				break
	return "under %d bunker(s), %d AT gun(s), seen by %d tower(s)" % [bunkers, guns, towers]


# --- Picture -------------------------------------------------------------------

func _terrain_colour(t: int, high: bool) -> Color:
	var c: Color
	match t:
		Tables.T_GRASS: c = Color8(104, 138, 70)
		Tables.T_ROAD: c = Color8(176, 156, 112)
		Tables.T_WOODS: c = Color8(34, 78, 38)
		Tables.T_MUD: c = Color8(122, 96, 62)
		Tables.T_WATER: c = Color8(44, 86, 168)
		Tables.T_FORD: c = Color8(110, 160, 210)
		Tables.T_RUBBLE: c = Color8(140, 128, 120)
		Tables.T_ROCK: c = Color8(92, 88, 84)
		Tables.T_BRIDGE: c = Color8(150, 100, 60)
		_: c = Color.MAGENTA
	if high:
		c = c.lerp(Color.WHITE, 0.28)
	return c


func _picture(key: String, wd: World, data: Dictionary, routes: Array) -> void:
	var m: MapData = data["map"]
	var iw := MARGIN + m.w * CELL + 4
	var ih := MARGIN + m.h * CELL + 4
	var img := Image.create(iw, ih, false, Image.FORMAT_RGBA8)
	img.fill(Color8(20, 22, 20))
	for y in m.h:
		for x in m.w:
			var c := y * m.w + x
			var t := m.terrain[c]
			var px := MARGIN + x * CELL
			var py := MARGIN + y * CELL
			img.fill_rect(Rect2i(px, py, CELL, CELL), _terrain_colour(t, m.height[c] > 0))
			if t == Tables.T_RUBBLE:
				img.fill_rect(Rect2i(px + 2, py + 2, CELL - 4, CELL - 4), Color8(96, 84, 78))
			elif t == Tables.T_WOODS:
				var tree := Color8(58, 112, 52) if m.height[c] == 0 else Color8(84, 140, 76)
				img.fill_rect(Rect2i(px + 2, py + 2, 3, 3), tree)
				img.fill_rect(Rect2i(px + 6, py + 5, 3, 3), tree)
			elif t == Tables.T_ROCK:
				img.fill_rect(Rect2i(px + 3, py + 3, 4, 3), Color8(150, 146, 140))
			elif t == Tables.T_FORD:
				img.fill_rect(Rect2i(px + 1, py + 4, CELL - 2, 2), Color8(190, 210, 230))
			elif t == Tables.T_BRIDGE:
				img.fill_rect(Rect2i(px, py + 1, CELL, 1), Color8(70, 50, 30))
				img.fill_rect(Rect2i(px, py + CELL - 2, CELL, 1), Color8(70, 50, 30))
	# Height steps as dark edges.
	for y in m.h:
		for x in m.w:
			var c := y * m.w + x
			var px := MARGIN + x * CELL
			var py := MARGIN + y * CELL
			if x + 1 < m.w and m.height[c] != m.height[c + 1]:
				img.fill_rect(Rect2i(px + CELL - 1, py, 2, CELL), Color8(30, 30, 25))
			if y + 1 < m.h and m.height[c] != m.height[c + m.w]:
				img.fill_rect(Rect2i(px, py + CELL - 1, CELL, 2), Color8(30, 30, 25))
	# Grid every 8 cells, numbered on the margins.
	for x in range(0, m.w, 8):
		for y in range(MARGIN, MARGIN + m.h * CELL):
			_blend(img, MARGIN + x * CELL, y, Color(0, 0, 0, 0.35))
		_text(img, MARGIN + x * CELL + 1, MARGIN - 8, str(x), Color8(200, 200, 190), 1)
	for y in range(0, m.h, 8):
		for x in range(MARGIN, MARGIN + m.w * CELL):
			_blend(img, x, MARGIN + y * CELL, Color(0, 0, 0, 0.35))
		_text(img, 2, MARGIN + y * CELL + 1, str(y), Color8(200, 200, 190), 1)
	_text(img, 2, 2, "%s  %s  %dX%d" % [key.to_upper(), m.name.to_upper(), m.w, m.h], Color8(240, 230, 200), 2)
	# Zones.
	var zones: Dictionary = data["zones"]
	for name: String in zones:
		var r: Rect2i = zones[name]
		_outline(img, Rect2i(MARGIN + r.position.x * CELL, MARGIN + r.position.y * CELL, r.size.x * CELL, r.size.y * CELL), Color8(255, 230, 60), 1)
	# Approach routes.
	var route_cols: Array[Color] = [Color8(255, 235, 80), Color8(80, 240, 255), Color8(255, 140, 220)]
	var k := 0
	for p: PackedInt32Array in routes:
		var col := route_cols[k % 3]
		k += 1
		for c in p:
			var px := MARGIN + (c % m.w) * CELL + CELL / 2 - 1
			var py := MARGIN + (c / m.w) * CELL + CELL / 2 - 1
			img.fill_rect(Rect2i(px, py, 3, 3), col)
	# Buildings.
	var team: Array[Color] = [Color8(50, 110, 240), Color8(215, 45, 35)]
	for b in wd.b_top:
		if wd.b_hp[b] <= 0:
			continue
		var size := wd.bc_size[wd.b_type[b]]
		var side := wd.b_side[b]
		var r := Rect2i(MARGIN + wd.b_x[b] * CELL, MARGIN + wd.b_y[b] * CELL, size * CELL, size * CELL)
		if wd.b_type[b] == Tables.B_WALL:
			img.fill_rect(r.grow(-1), team[side].darkened(0.45))
			continue
		img.fill_rect(r.grow(-1), team[side])
		_outline(img, r.grow(-1), Color8(255, 255, 255) if size > 1 else Color8(10, 10, 10), 1)
		var letter := "HPBVLGAD|TC"[wd.b_type[b]]
		var sc := maxi(1, size * CELL / 11)
		_text(img, r.position.x + (r.size.x - 3 * sc) / 2, r.position.y + (r.size.y - 5 * sc) / 2, letter, Color.WHITE, sc)
	# Units.
	for i in wd.u_top:
		if wd.u_hp[i] <= 0:
			continue
		var col := Color8(150, 200, 255) if wd.u_side[i] == 0 else Color8(255, 150, 60)
		var px := MARGIN + wd.u_x[i] * CELL
		var py := MARGIN + wd.u_y[i] * CELL
		if wd.uc_kind[wd.u_cls[i]] == Tables.KIND_VEH:
			img.fill_rect(Rect2i(px + 2, py + 2, 6, 6), Color.BLACK)
			img.fill_rect(Rect2i(px + 3, py + 3, 4, 4), col)
		else:
			var sx := 1 + (wd.u_slot[i] % 2) * 5
			var sy := 1 + (wd.u_slot[i] / 2) * 5
			img.fill_rect(Rect2i(px + sx, py + sy, 3, 3), col)
	# Named points.
	var points: Dictionary = data["points"]
	for name: String in points:
		var pt: Vector2i = points[name]
		var cx := MARGIN + pt.x * CELL + CELL / 2
		var cy := MARGIN + pt.y * CELL + CELL / 2
		_outline(img, Rect2i(cx - 6, cy - 6, 13, 13), Color8(255, 60, 255), 2)
		var tx := clampi(cx + 9, 0, iw - name.length() * 8 - 2)
		_text(img, tx, cy - 5, name.to_upper(), Color8(255, 210, 255), 2)
	var path := _out_dir.path_join("%s.png" % key)
	var err := img.save_png(path)
	if err != OK:
		print("  could not write ", path)
	else:
		print("  picture: ", path)


func _blend(img: Image, x: int, y: int, c: Color) -> void:
	if x < 0 or y < 0 or x >= img.get_width() or y >= img.get_height():
		return
	img.set_pixel(x, y, img.get_pixel(x, y).blend(c))


func _outline(img: Image, r: Rect2i, c: Color, t: int) -> void:
	img.fill_rect(Rect2i(r.position.x, r.position.y, r.size.x, t), c)
	img.fill_rect(Rect2i(r.position.x, r.end.y - t, r.size.x, t), c)
	img.fill_rect(Rect2i(r.position.x, r.position.y, t, r.size.y), c)
	img.fill_rect(Rect2i(r.end.x - t, r.position.y, t, r.size.y), c)


## Draws text in a 3 x 5 pixel font with a dark shadow.
func _text(img: Image, x: int, y: int, s: String, col: Color, sc: int) -> void:
	for pass_i in 2:
		var cx := x
		var c: Color = Color(0, 0, 0, 0.85) if pass_i == 0 else col
		var off := 1 if pass_i == 0 else 0
		for ch in s:
			var g: String = String(FONT.get(ch, FONT[" "])).replace(" ", "")
			for gy in 5:
				for gx in 3:
					if g[gy * 3 + gx] == "#":
						var r := Rect2i(cx + gx * sc + off, y + gy * sc + off, sc, sc)
						if r.position.x >= 0 and r.position.y >= 0 and r.end.x <= img.get_width() and r.end.y <= img.get_height():
							if pass_i == 0:
								img.fill_rect(r, Color(0, 0, 0))
							else:
								img.fill_rect(r, c)
			cx += 4 * sc
