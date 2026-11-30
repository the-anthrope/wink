extends SceneTree
## Starts a campaign level without the menu, optionally does something in
## it, and saves a screenshot. For checking levels and the campaign HUD.
##
##   godot --path game --resolution 1600x900 --script res://tools/level_shot.gd -- <level id> <out.png> [seconds] [action]
##   (add --phone-ui after the action for the phone's larger interface)
##
## Actions: research (a lab, a project under way, the research screen open), build (open the build tab),
## figures=<funds|power|units|time> (the features set-up, then that pill's page open),
## sel / selgroup (the whole force selected; selgroup saves it as group II first),
## pause (the pause menu open),
## place (the build tab with a power plant being placed),
## hold (open the long-hold menu on the High Command, or the first building),
## wall (the long-hold menu on a wall), unpower (remove your power plants),
## end (show the victory screen),
## lose (the defeat screen), fast (run the simulation 4x for the wait),
## lesson=N (a training level at its N-th lesson; lesson=N+sel with the
## force selected), features (building sites waiting for power, the BUILD
## and INTEL marks, enemies calling out).

var _t := 0.0
var _at := 4.0
var _path := ""
var _action := ""
var _done_action := false
var _burst := 0
var _burst_done := 0
var _frames: Array[Image] = []
var _skipped := 0
var _watch := 0.0
var _seen := {}      ## Control's instance id -> [last state, times it changed, times it went back to the state before, what it is]
var _watch_frames := 0
var _battle: Battle
var _id := ""


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var id := args[0] if args.size() > 0 else "t1"
	_path = args[1] if args.size() > 1 else "user://level.png"
	_at = float(args[2]) if args.size() > 2 else 4.0
	_action = args[3] if args.size() > 3 else ""
	_id = id
	for a in args:
		if a.begins_with("--burst="):
			_burst = int(a.trim_prefix("--burst="))
		if a.begins_with("--watch="):
			_watch = float(a.trim_prefix("--watch="))
	Input.emulate_touch_from_mouse = false


## The battle is made on the first frame, once the tree runs, as the game does.
func _begin() -> void:
	if OS.get_cmdline_user_args().has("--phone-ui"):
		root.content_scale_factor = 1.2   # the phone's larger interface (main.gd PHONE_UI_SCALE)
	var sfx := Sfx.new()
	root.add_child(sfx)
	Icons.bake(root, 0)
	_battle = Battle.new()
	_battle.record_results = false
	root.add_child(_battle)
	_battle.start({"mode": "campaign", "level_id": _id, "level": 1, "party": 0, "spectate": false, "sfx": sfx})


func _process(dt: float) -> bool:
	if _battle == null:
		_begin()
		return false
	_t += dt
	if _action == "fast" and not _battle.paused:
		for i in 3:
			_battle.world.step()
			_battle.view.consume_events()
	if not _done_action and _t > _at * 0.5:
		_done_action = true
		_act()
	if _t > _at and _watch > 0.0:
		# --watch=SECONDS: every control of the HUD is watched; those whose
		# place, size or visibility keeps changing are listed (a flicker).
		_watch_step()
		if _t < _at + _watch:
			return false
		_watch_report()
		return true
	if _t > _at and _burst > 0:
		# --burst=N: N frames one after another (out-00.png ...), to look
		# for anything that flickers from frame to frame.
		# Kept in memory and written at the end: writing a picture takes long
		# enough to make the next frame a late one.
		# (Every frame while something may be changing: a frame that differs
		# from the one before and the one after it is the flicker looked for.)
		_frames.append(root.get_viewport().get_texture().get_image())
		if _frames.size() > 3 and _frames[_frames.size() - 2].get_data() == _frames[_frames.size() - 3].get_data() 				and _frames[_frames.size() - 1].get_data() == _frames[_frames.size() - 2].get_data():
			# Three alike in a row: nothing is happening, keep only one of them.
			_frames.remove_at(_frames.size() - 2)
			_skipped += 1
			if _skipped < _burst * 40:
				return false
		_burst_done = _frames.size()
		if _burst_done < _burst:
			return false
		for k in _frames.size():
			_frames[k].save_png("%s-%02d.png" % [_path.trim_suffix(".png"), k])
		print("saved ", _frames.size(), " frames (", _skipped, " unchanged ones left out) over ", snappedf(_t - _at, 0.01), " s")
		return true
	if _t > _at:
		root.get_viewport().get_texture().get_image().save_png(_path)
		print("saved ", _path)
		return true
	return false


## Training: skips the main script track to its n-th lesson ("teach" step),
## bringing in the interface and objectives the lessons before it would
## have, so the coach can be pictured at any point.
func _jump_lesson(n: int) -> void:
	var wd := _battle.world
	var m := wd.mission
	var tr: Dictionary = m.tracks[0]
	var steps: Array = CampaignScripts.tracks(_id)[0]
	var seen := 0
	for i in steps.size():
		var st: Dictionary = steps[i]
		if st.has("teach"):
			if seen == n:
				tr["i"] = i
				tr["started"] = false
				return
			seen += 1
		elif st.has("show") or st.has("objective") or st.has("done") or st.has("clear") or st.has("spawn") or st.has("reveal"):
			tr["started"] = false
			m._do(wd, tr, st)
		tr["started"] = false


func _act() -> void:
	var wd := _battle.world
	if _action.begins_with("figures="):
		# A pill's page on the figures screen ("figures=power"), after the
		# "features" set-up so every page has something to show.
		var page := _action.trim_prefix("figures=")
		_action = "features"
		_act()
		for k in 30:
			wd.step()
		_battle.hud.open_figures(page)
		return
	if _action.begins_with("lesson="):
		# "lesson=15+sel": with the whole force selected.
		var arg := _action.trim_prefix("lesson=")
		_jump_lesson(int(arg.get_slice("+", 0)))
		if arg.ends_with("+sel"):
			_battle.select_army()
		return
	match _action:
		"pause":
			_battle.hud._show_pause()
		"sel", "selgroup":
			# The whole force selected (saved as group II for "selgroup").
			_battle.select_army()
			if _action == "selgroup":
				_battle.assign_group(1)
		"features":
			# Building sites waiting for power and going up, the warnings for
			# them, news on INTEL, and enemies calling out.
			var hq := -1
			for b in wd.b_top:
				if wd.b_hp[b] > 0 and wd.b_side[b] == 0 and wd.b_type[b] == Tables.B_HQ:
					hq = b
			var hx := wd.b_x[hq]
			var hy := wd.b_y[hq]
			wd.s_money[0] = 9000
			for b in wd.b_top:
				if wd.b_hp[b] > 0 and wd.b_side[b] == 0 and wd.b_type[b] == Tables.B_POWER:
					wd._kill_building(b, -1, true)
			for t: int in [Tables.B_BARRACKS, Tables.B_WORKS, Tables.B_POWER]:
				for r in range(4, 12):
					var placed := false
					for dx in range(-r, r + 1):
						var x := hx + dx
						var y := hy - r
						if wd.place_error(0, t, x, y) == "":
							var nb := wd.add_building(0, t, x, y, t == Tables.B_BARRACKS)
							if t != Tables.B_BARRACKS:
								wd.b_prog[nb] = wd.bc_time[t] / 3
							placed = true
							print("placed ", Tables.BUILDINGS[t]["name"], " at ", x, ",", y)
							break
					if placed:
						break
			var ids: PackedInt32Array = []
			for k in 4:
				ids.append(wd.add_unit(1, Tables.U_RIFLES, hx + 2 + k, hy - 7))
			wd.reveal(wd.s_team[0], hx + 3, hy - 7, 6, 400)
			_battle.rig.jump_to(_battle.view.cell_pos(hx + 1, hy - 5), true)
			_battle.hud._tab = Hud.TAB_INF
			_battle.hud._fill()
			_battle.hud._intel_known = {}
			_battle.hud._intel_dot.visible = true
			for k in 3:
				_battle.hud.shout(ids[k], 1 if k == 0 else 0)
		"research":
			# A Research Lab by the High Command, one project under way, and
			# the research screen open on it.
			wd.s_money[0] = 9000
			for b in wd.b_top:
				if wd.b_hp[b] > 0 and wd.b_side[b] == 0 and wd.b_type[b] == Tables.B_HQ:
					for r in range(4, 14):
						var done := false
						for dx in range(-r, r + 1):
							if wd.place_error(0, Tables.B_LAB, wd.b_x[b] + dx, wd.b_y[b] - r, 0, -1, false) == "":
								wd.add_building(0, Tables.B_LAB, wd.b_x[b] + dx, wd.b_y[b] - r, true)
								done = true
								break
						if done:
							break
					break
			for k in 3:
				wd.step()
			_battle.research(0)
			for k in 40:
				wd.step()
			_battle.hud._fill()
			_battle.hud._open_research()
		"build", "place":
			_battle.hud._tab = Hud.TAB_BUILD
			_battle.hud._card_closed = false
			_battle.hud._fill()
			if _action == "place":
				_battle.begin_place(Tables.B_POWER)
		"hold", "wall":
			var want := Tables.B_WALL if _action == "wall" else Tables.B_HQ
			for b in wd.b_top:
				if wd.b_hp[b] > 0 and wd.b_side[b] == 0 and wd.b_type[b] == want:
					_battle.rig.jump_to(_battle.view.bld_centre(b), true)
					_battle._open_context(b)
					return
		"area":
			# Every unit of yours on an area assault 12 cells up the map.
			var ids: PackedInt32Array = []
			for i in wd.u_top:
				if wd.u_hp[i] > 0 and wd.u_side[i] == 0:
					ids.append(i)
			var s0: Vector2i = wd.map.starts[0]
			_battle.select_units(ids)
			wd.order_move(0, ids, s0.x, s0.y - 12, true, Battle.ATTACK_ZONE)
			_battle.rig.jump_to(_battle.view.cell_pos(s0.x, s0.y - 9), true)
		"unpower":
			# Take away the power plants: the rest goes dark (power icons).
			for b in wd.b_top:
				if wd.b_hp[b] > 0 and wd.b_side[b] == 0 and wd.b_type[b] == Tables.B_POWER:
					wd._kill_building(b, -1, true)
			_battle.hud._tab = Hud.TAB_BUILD
			_battle.hud._card_closed = false
			_battle.hud._fill()
		"end", "lose":
			var won := _action == "end"
			wd.mission.on_over(wd, won)
			_battle.over = true
			_battle._make_report(won)
			_battle.hud.show_end(won)


func _watch_step() -> void:
	_watch_frames += 1
	var stack: Array[Node] = [_battle.hud]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for ch in n.get_children():
			stack.append(ch)
		var c := n as Control
		if c == null:
			continue
		var state := [c.is_visible_in_tree(), c.global_position.round(), c.size.round()]
		var key := c.get_instance_id()
		if not _seen.has(key):
			var what := c.get_class()
			if c is Label:
				what += " '" + (c as Label).text.left(24) + "'"
			_seen[key] = [state, 0, 0, what, []]
			continue
		var rec: Array = _seen[key]
		if rec[0] != state:
			rec[1] += 1
			if rec[4].size() >= 2 and rec[4][rec[4].size() - 2] == state:
				rec[2] += 1
			rec[4].append(state)
			if rec[4].size() > 6:
				rec[4].pop_front()
			rec[0] = state


func _watch_report() -> void:
	print("watched ", _seen.size(), " controls for ", _watch_frames, " frames")
	var rows: Array = []
	for key: int in _seen:
		var rec: Array = _seen[key]
		if int(rec[2]) >= 2:
			rows.append([int(rec[2]), int(rec[1]), String(rec[3]), rec[4]])
	rows.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) > int(b[0]))
	for r: Array in rows.slice(0, 25):
		print("  back-and-forth ", r[0], " (changes ", r[1], "): ", r[2], "  ", r[3].slice(-3))
	if rows.is_empty():
		print("  nothing goes back and forth")
