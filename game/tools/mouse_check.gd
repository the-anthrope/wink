extends Node
## Checks the PC controls with real mouse and key events, in a real match:
## middle-drag from over the interface keeps the grabbed ground under the
## pointer and does not drift after, the wheel zooms toward the pointer, the
## keyboard shortcuts act, and resting the pointer on an edge scrolls.
## Run: godot --path game --resolution 1280x720 -- --play --mouse

var main: Node
var _fails := 0


func _ready() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("ok    " if ok else "FAIL  ") + what)
	if not ok:
		_fails += 1


func _button(idx: int, pos: Vector2, pressed: bool, mask: int = 0) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = idx
	e.position = pos
	e.global_position = pos
	e.pressed = pressed
	e.button_mask = mask
	Input.parse_input_event(e)


func _move(pos: Vector2, rel: Vector2, mask: int) -> void:
	var e := InputEventMouseMotion.new()
	e.position = pos
	e.global_position = pos
	e.relative = rel
	e.button_mask = mask
	Input.parse_input_event(e)


func _key(code: Key, ctrl: bool = false) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.ctrl_pressed = ctrl
	e.pressed = true
	Input.parse_input_event(e)
	var u := e.duplicate() as InputEventKey
	u.pressed = false
	Input.parse_input_event(u)
	await get_tree().process_frame
	await get_tree().process_frame


func _touch(idx: int, pos: Vector2, down: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = idx
	e.position = pos
	e.pressed = down
	Input.parse_input_event(e)


func _drag(idx: int, pos: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = idx
	e.position = pos
	Input.parse_input_event(e)


func _frames(n: int) -> void:
	for k in n:
		await get_tree().process_frame


func _run() -> void:
	await get_tree().create_timer(3.0).timeout
	var battle: Battle = main.get("battle")
	var rig: CameraRig = battle.rig
	var hud: Hud = battle.hud

	# 1. Middle drag that starts over an interface button.
	var start: Vector2 = hud._box_btn.get_global_rect().get_center()
	var anchor := rig.ground_at(start)
	var focus0 := rig.focus
	_button(MOUSE_BUTTON_MIDDLE, start, true, MOUSE_BUTTON_MASK_MIDDLE)
	await _frames(2)
	var pos := start
	for k in 12:
		var step := Vector2(40, -22)
		pos += step
		_move(pos, step, MOUSE_BUTTON_MASK_MIDDLE)
		await _frames(1)
	var under := rig.ground_at(pos)
	var err := Vector2(under.x - anchor.x, under.z - anchor.z).length()
	_check(rig.focus.distance_to(focus0) > 2.0, "middle drag from over the interface moves the map (%.1f)" % rig.focus.distance_to(focus0))
	_check(err < 0.25, "the grabbed ground stays under the pointer (off by %.2f)" % err)
	_button(MOUSE_BUTTON_MIDDLE, pos, false, 0)
	await _frames(2)
	var rest := rig.focus
	await get_tree().create_timer(0.6).timeout
	_check(rig.focus.distance_to(rest) < 0.05, "no drift after letting go (%.3f)" % rig.focus.distance_to(rest))

	# 2. Middle drag while paused (from the middle of the map, clear of its edges).
	rig.jump_to(Vector3(battle.world.w / 2, 0, battle.world.h / 2), true)
	await _frames(2)
	battle.set_paused(true)
	var f1 := rig.focus
	_button(MOUSE_BUTTON_MIDDLE, Vector2(640, 360), true, MOUSE_BUTTON_MASK_MIDDLE)
	await _frames(1)
	_move(Vector2(540, 300), Vector2(-100, -60), MOUSE_BUTTON_MASK_MIDDLE)
	await _frames(1)
	_button(MOUSE_BUTTON_MIDDLE, Vector2(540, 300), false, 0)
	await _frames(1)
	_check(rig.focus.distance_to(f1) > 0.5, "middle drag works while paused")
	battle.set_paused(false)

	# 3. Wheel zooms toward the pointer.
	var at := Vector2(1000, 250)
	var g0 := rig.ground_at(at)
	var d0 := rig.want_dist
	for k in 3:
		_button(MOUSE_BUTTON_WHEEL_UP, at, true)
		_button(MOUSE_BUTTON_WHEEL_UP, at, false)
		await _frames(1)
	await get_tree().create_timer(0.8).timeout
	var g1 := rig.ground_at(at)
	var zerr := Vector2(g1.x - g0.x, g1.z - g0.z).length()
	_check(rig.want_dist < d0, "wheel up zooms in")
	_check(zerr < 0.9, "the ground under the pointer stays near it while zooming (off by %.2f)" % zerr)

	# 4. Keys.
	battle.select_army()
	var n := battle.sel_units.size()
	await _key(KEY_1, true)
	battle.deselect()
	await _key(KEY_1)
	_check(battle.sel_units.size() == n and n > 0, "Ctrl+1 saves a group, 1 brings it back (%d of %d)" % [battle.sel_units.size(), n])
	await _key(KEY_ESCAPE)
	_check(battle.sel_units.is_empty(), "Esc clears the selection")
	await _key(KEY_A, true)
	_check(battle.sel_units.size() == n, "Ctrl+A selects the whole army")
	rig.jump_to(Vector3(60, 0, 60), true)
	await _key(KEY_H)
	await get_tree().create_timer(1.0).timeout
	var hq := Vector3.ZERO
	for b in battle.world.b_top:
		if battle.world.b_hp[b] > 0 and battle.world.b_side[b] == battle.side and battle.world.b_type[b] == Tables.B_HQ:
			hq = battle.view.bld_centre(b)
	_check(Vector2(rig.focus.x - hq.x, rig.focus.z - hq.z).length() < 2.0, "H goes home to the High Command")
	battle.begin_place(Tables.B_POWER)
	await _frames(2)
	await _key(KEY_ESCAPE)
	_check(battle.view.ghost_type < 0, "Esc cancels placing a building")

	# 5. Edge scroll (needs the window to have focus).
	if DisplayServer.window_is_focused():
		var e0 := rig.focus
		_move(Vector2(1, 360), Vector2(-5, 0), 0)
		await get_tree().create_timer(0.8).timeout
		_check(rig.focus.x < e0.x - 0.5, "resting on the left edge scrolls left (%.2f)" % (rig.focus.x - e0.x))
		_move(Vector2(640, 360), Vector2(5, 0), 0)
	else:
		print("skip  edge scroll: the window has no focus")
	# 6. Touch: a quick two-finger tap steps back; the back button steps back,
	# then pauses, then plays on; a pinch zooms toward the fingers.
	battle.select_kind(-1)
	_touch(0, Vector2(500, 300), true)
	_touch(1, Vector2(700, 320), true)
	await _frames(2)
	_touch(0, Vector2(500, 300), false)
	_touch(1, Vector2(700, 320), false)
	await _frames(2)
	_check(battle.sel_units.is_empty(), "a two-finger tap clears the selection")
	battle.select_kind(-1)
	main.notification(NOTIFICATION_WM_GO_BACK_REQUEST)
	await _frames(2)
	_check(battle.sel_units.is_empty() and not battle.paused, "back clears the selection first")
	main.notification(NOTIFICATION_WM_GO_BACK_REQUEST)
	await _frames(2)
	_check(battle.paused, "back with nothing selected pauses")
	main.notification(NOTIFICATION_WM_GO_BACK_REQUEST)
	await _frames(2)
	_check(not battle.paused, "back again plays on")
	rig.want_dist = CameraRig.BASE_DIST
	rig.dist = rig.want_dist
	await _frames(2)
	var mid := Vector2(950, 250)
	var gm := rig.ground_at(mid)
	var a := mid - Vector2(60, 0)
	var b := mid + Vector2(60, 0)
	_touch(0, a, true)
	_touch(1, b, true)
	await _frames(1)
	for k in 8:
		a -= Vector2(10, 0)
		b += Vector2(10, 0)
		_drag(0, a)
		_drag(1, b)
		await _frames(1)
	_touch(0, a, false)
	_touch(1, b, false)
	await _frames(2)
	var gm2 := rig.ground_at(mid)
	_check(rig.want_dist < CameraRig.BASE_DIST * 0.8, "spreading two fingers zooms in")
	_check(Vector2(gm2.x - gm.x, gm2.z - gm.z).length() < 0.8, "toward the point between them (off by %.2f)" % Vector2(gm2.x - gm.x, gm2.z - gm.z).length())
	print("mouse check: %s" % ("OK" if _fails == 0 else "%d failed" % _fails))
	get_tree().quit(1 if _fails > 0 else 0)
