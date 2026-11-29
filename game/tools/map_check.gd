extends SceneTree
## Prints the battlefield as text and checks every start can reach every
## crossing and the enemy High Command. Run:
## godot --headless --path game --script res://tools/map_check.gd


func _init() -> void:
	var wd := World.new(MapData.fortress(), 2)
	wd.setup_skirmish()
	wd.setup_fortress(1)
	var glyph := ".=T~w:%#H"
	for y in wd.h:
		var line := ""
		for x in wd.w:
			var c := y * wd.w + x
			var ch := glyph[wd.terrain[c]]
			if wd.height[c] > 0 and ch == ".":
				ch = "^"
			if wd.occ_bld[c] != 0:
				ch = "BPKVLGAR|OC"[wd.b_type[wd.occ_bld[c] - 1]]
			line += ch
		print(line)
	var pf := Pathfinder.new(wd.w, wd.h)
	var s: Vector2i = wd.map.starts[0]
	var e: Vector2i = wd.map.starts[1]
	var empty: PackedByteArray = []
	for goal: Vector2i in [e + Vector2i(-3, 3), Vector2i(53, 39), Vector2i(34, 30), Vector2i(65, 61), Vector2i(21, 17), Vector2i(78, 74), Vector2i(20, 51), Vector2i(75, 44)]:
		var path := pf.find(wd.cost_veh, wd.occ_bld, empty, s.x + 3, s.y + 3, goal.x, goal.y)
		var end := path[path.size() - 1] if not path.is_empty() else -1
		print("vehicle path to %s: %d steps, ends at %d,%d" % [goal, path.size(), end % wd.w, end / wd.w])
	print("supply ", wd.s_supply, " used ", wd.s_used, " demand ", wd.energy_demand(1))
	var n := 0
	for b in wd.b_top:
		if wd.b_hp[b] > 0 and wd.b_side[b] == 1:
			n += 1
	print("defender buildings: ", n)
	quit(0)
