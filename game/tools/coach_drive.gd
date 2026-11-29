extends SceneTree
## Plays a training level the way a first-time player would: by doing
## exactly what the coach points at, with real touch events (taps, drags,
## a pinch, holds), so the whole guided flow is proved end to end: that
## every step can be done, that a locked step lets the target through and
## holds everything else back, and that the level can be won.
##
##   godot --path game --resolution 1600x900 --script res://tools/coach_drive.gd -- <t1|t2> <out folder> [--shots]
##
## Prints one line per instruction and PASS or FAIL at the end; with --shots
## saves a picture of every instruction to the folder.

const SPEED := 2.5          ## The game runs this much faster than real time.
const STUCK_SECS := 40.0    ## One instruction this long (game time) is a failure.

var _battle: Battle
var _id := "t1"
var _out := "user://"
var _shots := false
var _seq := -1
var _seq_t := 0.0
var _busy := false
var _t := 0.0
var _n := 0
var _free_t := 0.0
var _checked_block := false
var _failures: PackedStringArray = []
var _end_t := -1.0


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	_id = args[0] if args.size() > 0 else "t1"
	_out = args[1] if args.size() > 1 else "user://"
	_shots = args.has("--shots")
	Input.emulate_touch_from_mouse = false


func _begin() -> void:
	var sfx := Sfx.new()
	root.add_child(sfx)
	Icons.bake(root, 0)
	_battle = Battle.new()
	_battle.record_results = false
	_battle.autosave = false
	root.add_child(_battle)
	_battle.start({"mode": "campaign", "level_id": _id, "level": 1, "party": 0, "spectate": false, "sfx": sfx})
	Engine.time_scale = SPEED


func _process(dt: float) -> bool:
	if _battle == null:
		_begin()
		return false
	_t += dt
	var m := _battle.world.mission
	if _battle.over:
		if _end_t < 0.0:
			_end_t = _t
		if _t - _end_t > 2.0:
			_shot("end")
			var won := m.result == 1
			if not won:
				_failures.append("the level was lost")
			print("%s  %s in %s (game time), %d instructions" % ["PASS" if _failures.is_empty() else "FAIL", "won" if won else "lost", Campaign.clock(m.elapsed(_battle.world)), _n])
			for f in _failures:
				print("  - ", f)
			return true
		return false
	if _t > 1500.0:
		print("FAIL  out of time at: ", m.hint())
		return true
	var seq := int(m.flags.get("coach_seq", 0))
	if seq != _seq and m.hint() != "":
		_seq = seq
		_seq_t = _t
		_n += 1
		print("%3d  %-14s %s" % [_n, String(m.coach().get("title", "")), _battle.hud._coach.text if _battle.hud._coach.text != "" else m.hint()])
		_shot_later("%02d" % _n)
	# An objective the player works on alone ("quiet") may take a fight's length.
	var limit := STUCK_SECS * (6.0 if bool(m.coach().get("quiet", false)) else 1.0)
	if m.hint() != "" and _t - _seq_t > limit:
		_failures.append("stuck on: " + m.hint())
		print("FAIL  stuck on: ", m.hint())
		return true
	if not _busy:
		_busy = true
		_act()
	return false


func _shot_later(name: String) -> void:
	if not _shots:
		return
	await create_timer(1.1).timeout
	_shot(name)


func _shot(name: String) -> void:
	if not _shots:
		return
	root.get_viewport().get_texture().get_image().save_png(_out.path_join("%s_%s.png" % [_id, name]))


## One move, as a player following the coach would make it.
func _act() -> void:
	var m := _battle.world.mission
	var coach := _battle.hud._coach
	# Give each instruction a moment to be read.
	if m.hint() != "" and _t - _seq_t < 1.0:
		await _wait(0.2)
		_busy = false
		return
	if _battle.hud._intel != null and _battle.hud._intel.visible:
		await _wait(1.0)
		await _tap(_screen() * Vector2(0.03, 0.97))
		_busy = false
		return
	if m.hint() == "" or coach.text == "":
		await _free_play()
		_busy = false
		return
	if coach.locked and not _checked_block and coach.target.size != Vector2.ZERO and not coach.tap_next:
		await _check_block(coach)
	if coach.tap_next:
		await _tap(_screen() * Vector2(0.5, 0.45))
	elif coach.gesture == "look":
		await _drag(_screen() * Vector2(0.35, 0.5), _screen() * Vector2(0.65, 0.5))
	elif coach.gesture == "pinch":
		await _pinch(_screen() * 0.5)
	elif coach.gesture == "drag":
		await _box_drag()
	elif coach.target.size != Vector2.ZERO and not coach.off_edge:
		var at := coach.target.get_center()
		if coach.gesture == "hold":
			await _hold(at)
		else:
			await _tap(at)
		if OS.get_cmdline_user_args().has("--debug"):
			print("     tap at %s: pick %d, selected %d, coach has_point %s" % [at, _battle.pick(at), _battle.sel_units.size(), coach._has_point(at)])
	else:
		await _wait(0.3)
	await _wait(0.5)
	_busy = false


## Taps somewhere a locked step does not allow and checks nothing happened.
func _check_block(coach: Coach) -> void:
	_checked_block = true
	var before := _battle.sel_units.size()
	var seq := int(_battle.world.mission.flags.get("coach_seq", 0))
	var vp := _screen()
	var spot := Vector2(vp.x * 0.85, vp.y * 0.62)
	if coach.target.grow(40.0).has_point(spot):
		spot = Vector2(vp.x * 0.15, vp.y * 0.35)
	await _tap(spot)
	await _wait(0.3)
	var held := _battle.sel_units.size() == before and int(_battle.world.mission.flags.get("coach_seq", 0)) == seq
	print("     (a tap outside the spotlight %s)" % ["was held back" if held else "GOT THROUGH"])
	if not held:
		_failures.append("a locked step let a tap through outside its target")


## After the guided part: finish the level the quick way.
func _free_play() -> void:
	var wd := _battle.world
	if _t - _free_t > 8.0:
		_free_t = _t
		var goal := wd.mission.point("post") if _id == "t1" else wd.mission.point("bridge")
		var ids: PackedInt32Array = []
		for i in wd.u_top:
			if wd.u_hp[i] > 0 and wd.u_side[i] == 0:
				ids.append(i)
		if not ids.is_empty() and goal.x >= 0:
			wd.order_move(0, ids, goal.x, goal.y, true, Battle.ATTACK_ZONE)
	await _wait(0.5)


func _screen() -> Vector2:
	return root.get_visible_rect().size


func _wait(real_secs: float) -> void:
	await create_timer(real_secs, true, false, true).timeout


## Positions here are in the game's own coordinates; input arrives in the
## window's, which the window stretches.
func _win(p: Vector2) -> Vector2:
	return root.get_final_transform() * p


func _touch(i: int, pos: Vector2, down: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = i
	e.position = _win(pos)
	e.pressed = down
	Input.parse_input_event(e)


func _move(i: int, pos: Vector2, rel: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = i
	e.position = _win(pos)
	e.relative = root.get_final_transform().basis_xform(rel)
	Input.parse_input_event(e)


## Gestures run at normal speed: a fast-forwarded tap would last long
## enough in game time to count as a hold.
func _tap(pos: Vector2) -> void:
	Engine.time_scale = 1.0
	_touch(0, pos, true)
	await _wait(0.05)
	_touch(0, pos, false)
	await _wait(0.12)
	Engine.time_scale = SPEED


func _hold(pos: Vector2) -> void:
	_touch(0, pos, true)
	await _wait(1.0)
	_touch(0, pos, false)
	await _wait(0.2)


func _drag(a: Vector2, b: Vector2) -> void:
	Engine.time_scale = 1.0
	_touch(0, a, true)
	var last := a
	for k in 16:
		var p := a.lerp(b, (k + 1) / 16.0)
		_move(0, p, p - last)
		last = p
		await _wait(0.02)
	_touch(0, b, false)
	await _wait(0.15)
	Engine.time_scale = SPEED


## A box round the player's soldiers on screen (once the view has settled).
func _box_drag() -> void:
	await _wait(1.0)
	var wd := _battle.world
	var lo := Vector2(INF, INF)
	var hi := -lo
	for i in wd.u_top:
		if wd.u_hp[i] > 0 and wd.u_side[i] == 0:
			var sp := _battle.rig.cam.unproject_position(_battle.view.unit_pos(i))
			if Rect2(Vector2.ZERO, _screen()).has_point(sp):
				lo = lo.min(sp)
				hi = hi.max(sp)
	if lo.x > hi.x:
		await _wait(0.3)
		return
	await _drag(lo - Vector2(30, 30), hi + Vector2(30, 30))


func _pinch(c: Vector2) -> void:
	Engine.time_scale = 1.0
	var d := Vector2(40, -30)
	_touch(0, c - d, true)
	_touch(1, c + d, true)
	for k in 14:
		var s := 1.0 + (k + 1) * 0.18
		_move(0, c - d * s, -d * 0.18)
		_move(1, c + d * s, d * 0.18)
		await _wait(0.02)
	_touch(0, c - d * 3.5, false)
	_touch(1, c + d * 3.5, false)
	await _wait(0.15)
	Engine.time_scale = SPEED
