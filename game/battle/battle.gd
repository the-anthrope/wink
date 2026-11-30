class_name Battle
extends Node3D
## One match: owns the world, its view, the camera and the HUD, and turns
## touches into orders. Holds no rules of its own.

signal leave(action: String)

const TAP_TIME := 0.32
const ATTACK_ZONE := 3   ## Radius in cells of the area an ATTACK order clears: tight, aimed at a spot.
const HOLD_TIME := 0.36
const DRAG_PX := 14.0
const PICK_PX := 46.0

var world: World
var view: BattleView
var rig: CameraRig
var hud: Hud
var sfx: Sfx
var music: MusicDirector         ## Sets the score's tension from the fight (not when spectating).
var side: int = 0
var spectate: bool = false
var paused: bool = false
var over: bool = false
var assault: bool = false   ## Off: units go where they are told and only shoot back on the way.
var attack_armed: bool = false  ## Set by the ATTACK button or the A key: the next ground order is an attack-move.
var box_mode: bool = false  ## Touch: the next one-finger drag draws a selection box.
var sel_units: PackedInt32Array = []
var sel_bld: int = -1
var level: int = 1
var party: int = 0

var _acc: float = 0.0
var _touches: Dictionary = {}
var _mode: int = 0  # 0 none, 1 pan, 2 box, 3 pinch, 4 ghost drag, 5 drawing a wall line
var _start_pos: Vector2
var _start_time: float = 0.0
var _moved: bool = false
var _pinch_dist: float = 0.0
var _pinch_mid: Vector2
var _last_tap_time: float = -1.0
var _last_tap_cls: int = -1
var _idle_cursor: int = 0
var _action: Vector3
var _action_t: float = 0.0
var _clock: float = 0.0
var _groups: Array[PackedInt32Array] = [PackedInt32Array(), PackedInt32Array(), PackedInt32Array()]
var pending_group: int = -1   ## An empty group tapped with nothing selected: the next units selected go into it.
var _group_tap: float = -1.0
var _m_down: bool = false
var _m_box: bool = false
var _m_start: Vector2
var _mid_pan: bool = false       ## Middle mouse is dragging the map.
var _pan_anchor: Vector3         ## The ground point it grabbed.
var _mouse_real: bool = false    ## A real mouse has been used (not a finger).
var _mouse_inside: bool = true
var _edge_t: float = 0.0
const EDGE_PX := 4.0             ## Rest the pointer this close to the edge to scroll.
const EDGE_TOUCH := 56.0         ## Drag a building, wall or box this close to the edge to scroll.
var _two_t: float = -10.0        ## When the second finger came down.
var _two_moved: bool = false     ## Whether those two fingers have pinched or panned.
var moving_b: int = -1          ## The building being moved, while its new site is chosen.
var sel_ruin: int = -1           ## The selected ruin's id, or -1.
var _wall_from := Vector2i(-1, -1)  ## Where the wall line being drawn starts.
var _focus: Dictionary = {}  ## building type -> the building its tab queues at
var mode: String = "skirmish"    ## "skirmish" or "campaign" (a resumed game becomes one of these).
var level_id: String = ""        ## The campaign level, when mode is "campaign".
var report: Dictionary = {}      ## How the battle ended: time, score, stars, records (set at the end).
var record_results: bool = true  ## Off for tools: a win then writes no record to the profile.
var autosave: bool = true        ## Off for tools: they never overwrite the player's CONTINUE.
const AUTOSAVE_SECS := 30.0      ## Real seconds between autosaves.
var _save_t: float = 0.0
var _m_down_t: float = 0.0       ## When the left mouse button went down.
var _m_ctx: bool = false         ## That press opened a building's menu.
var _pan_px: float = 0.0          ## How far the player has moved the view (training: did they look around?).
var _marker_t: float = 0.0


## cfg: mode ("skirmish", "campaign" or "resume"), level (opponent level
## 0-2), party, level_id (campaign), save (resume: SaveGame.read()),
## spectate (the menu's backdrop), sfx.
func start(cfg: Dictionary) -> void:
	level = cfg.get("level", 1)
	party = cfg.get("party", 0)
	spectate = cfg.get("spectate", false)
	sfx = cfg.get("sfx")
	mode = String(cfg.get("mode", "skirmish"))
	level_id = String(cfg.get("level_id", ""))
	var meta: Dictionary = {}
	if mode == "resume":
		var data: Dictionary = cfg.get("save", {})
		world = SaveGame.restore(data) if not data.is_empty() else null
		if world != null:
			meta = data.get("meta", {})
			mode = String(meta.get("mode", "skirmish"))
			level_id = String(meta.get("level_id", ""))
			level = int(meta.get("level", 1))
			party = int(meta.get("party", 0))
			# The events of the tick it was saved on have been shown already.
			world.events.clear()
		else:
			mode = "skirmish"
	if world == null and mode == "campaign" and not Campaign.level(level_id).is_empty() and not spectate:
		world = Mission.create_world(level_id, level, party)
	if world == null:
		mode = "skirmish"
		var other := 1 - party if party < 2 else 0
		world = World.new(MapData.fortress(), 2, PackedInt32Array([0, 1]), PackedInt32Array([party, other]))
		world.setup_skirmish()
		world.setup_fortress(1)
		if spectate:
			world.add_ai(0, 2)
			world.add_ai(1, 2)
			for i in 1500:
				world.step()
		else:
			world.add_ai(1, level)
			world.set_player_level(side, level)
	Stage.add_lighting(self, 75.0)
	view = BattleView.new()
	add_child(view)
	view.setup(world, side, spectate)
	view.sfx = null if spectate else sfx
	view.sim_event.connect(_on_event)
	if not spectate and sfx != null:
		music = MusicDirector.new()
		music.setup(sfx, world, view, side)
		add_child(music)
	rig = CameraRig.new()
	rig.bounds = Vector2(world.w, world.h)
	rig.ground = view.terrain.ground_y
	add_child(rig)
	var s: Vector2i = world.map.starts[side]
	if spectate:
		_action = Vector3(world.w * 0.5, 0, world.h * 0.5)
		rig.want_dist = 26.0
		rig.dist = 26.0
		rig.jump_to(_action, true)
	else:
		# Open looking a little ahead of the base, toward the middle of the
		# map, so the base and the way forward are both in view.
		var ahead := Vector2(world.w * 0.5 - s.x, world.h * 0.5 - s.y).normalized() * 3.0
		rig.jump_to(Vector3(s.x + 0.5 + ahead.x, 0, s.y + 0.5 + ahead.y), true)
		rig.want_dist = 17.0
		rig.dist = 17.0
		var cam: Variant = meta.get("camera", null)
		if cam is Array and (cam as Array).size() >= 3:
			rig.jump_to(Vector3(float(cam[0]), 0, float(cam[1])), true)
			rig.want_dist = clampf(float(cam[2]), CameraRig.MIN_DIST, CameraRig.MAX_DIST)
			rig.dist = rig.want_dist
		var layer := CanvasLayer.new()
		add_child(layer)
		hud = Hud.new()
		layer.add_child(hud)
		hud.setup(self)
	view.sync(0.0, 0.0)


func _process(dt: float) -> void:
	_clock += dt
	var speed := sim_speed()
	if not paused:
		_acc += dt * Tables.TICKS_PER_SEC * speed
		var steps := 0
		while _acc >= 1.0 and steps < 4:
			var t0 := Time.get_ticks_usec()
			world.step()
			var t1 := Time.get_ticks_usec()
			view.consume_events()
			_perf_sim += t1 - t0
			_perf_sim_max = maxi(_perf_sim_max, t1 - t0)
			_perf_events += Time.get_ticks_usec() - t1
			_acc -= 1.0
			steps += 1
		if _acc > 1.0:
			_acc = 0.0
	_prune_selection()
	view.sel_units = sel_units
	view.sel_bld = sel_bld
	if view.ghost_type >= 0:
		view.ghost_ok = place_reason() == ""
		view.ghost_cells = wall_cells() if view.ghost_type == Tables.B_WALL else ([] as Array[Vector2i])
	if not paused:
		var tv := Time.get_ticks_usec()
		view.sync(dt * speed, clampf(_acc, 0.0, 1.0))
		_perf_view += Time.get_ticks_usec() - tv
	_perf_log(dt)
	if spectate:
		# Drift toward wherever the heaviest fighting is.
		_action_t -= dt
		if _action_t <= 0.0:
			_action_t = 1.5
			var sum := Vector3.ZERO
			var n := 0
			for i in world.u_top:
				if world.u_hp[i] > 0 and world.u_target[i] != -1:
					sum += Vector3(world.u_x[i], 0, world.u_y[i])
					n += 1
			if n >= 3:
				_action = sum / float(n)
		# The fighting sits right of centre, in the open half of the main
		# menu, clear of the column of choices on the left.
		var right := rig.cam.global_transform.basis.x if rig.cam != null else Vector3.RIGHT
		right.y = 0.0
		var want := _action - right.normalized() * rig.dist * 0.27
		rig.focus = rig.focus.lerp(want, 1.0 - exp(-0.8 * dt))
	else:
		var key := Vector2(Input.get_axis("ui_left", "ui_right"), Input.get_axis("ui_up", "ui_down"))
		if key != Vector2.ZERO:
			rig.pan_world(key * dt * rig.dist * 0.9)
			_pan_px += key.length() * dt * 500.0
		_edge_scroll(dt)
		_touch_edge_scroll(dt)
		if _mode == 0 and _touches.size() == 1 and not _moved and view.ghost_type < 0 and _clock - _start_time > HOLD_TIME:
			# Held on one of your buildings: its menu (move, sell). Held on
			# open ground: a selection box.
			var held := _own_building_at(_start_pos)
			if held >= 0:
				_mode = 6
				_open_context(held)
			else:
				_mode = 2
				UiKit.buzz(18)
				hud.box_from = _start_pos
				hud.box_to = _start_pos
				hud.box_on = true
		if _m_down and not _m_box and not _m_ctx and view.ghost_type < 0 and _clock - _m_down_t > HOLD_TIME + 0.1:
			var held_m := _own_building_at(_m_start)
			if held_m >= 0:
				_m_ctx = true
				_open_context(held_m)
		if not paused and not over:
			_save_t += dt
			if _save_t >= AUTOSAVE_SECS:
				save_now()
		_pump_mission(dt)
	rig.update(dt, _mode == 1 or _mode == 3)
	view.fx.focus = rig.focus
	if music != null:
		music.focus = rig.focus
	if view.fx.shake > 0.0:
		rig.add_shake(view.fx.shake)
		if view.fx.shake > 0.45 and not spectate:
			UiKit.buzz(25)
		view.fx.shake = 0.0


## One step back at a time: stop placing, then disarm an attack, then clear
## the selection, then pause. Esc, the Android back button and a two-finger
## tap all do this. Paused, it plays on.
func go_back() -> void:
	if over or spectate:
		return
	if hud.context_open():
		hud.close_context()
	elif paused:
		hud.close_pause()
	elif view.ghost_type >= 0:
		cancel_place()
	elif attack_armed:
		attack_armed = false
		sfx.play("click")
	elif not sel_units.is_empty() or sel_bld >= 0 or sel_ruin >= 0:
		deselect()
		sfx.play("click")
	else:
		hud._show_pause()


## A finger dragging a building, a wall line or a selection box near an edge
## of the screen scrolls the map that way, so the drag can go further.
func _touch_edge_scroll(dt: float) -> void:
	if _touches.size() != 1 or not (_mode == 2 or _mode == 4 or _mode == 5):
		return
	var pos: Vector2 = _touches.values()[0]
	var r := get_viewport().get_visible_rect()
	var d := Vector2.ZERO
	if pos.x < r.position.x + EDGE_TOUCH:
		d.x = -1.0
	elif pos.x > r.end.x - EDGE_TOUCH:
		d.x = 1.0
	if pos.y < r.position.y + EDGE_TOUCH:
		d.y = -1.0
	elif pos.y > r.end.y - EDGE_TOUCH:
		d.y = 1.0
	if d == Vector2.ZERO:
		return
	rig.pan_world(d.normalized() * dt * rig.dist * 0.8)
	if _mode == 2:
		hud.box_from -= rig.cam.unproject_position(rig.focus) - rig.cam.unproject_position(rig.focus - Vector3(d.x, 0, d.y) * dt * rig.dist * 0.8)
	else:
		_ghost_to(pos)


## Rest the mouse pointer on an edge of the window and the map scrolls that
## way. Only for a real mouse inside a focused window, never mid-drag, and
## only after a moment, so passing over the edge does not lurch the view.
func _edge_scroll(dt: float) -> void:
	if not _mouse_real or not _mouse_inside or _mid_pan or _m_down or not DisplayServer.window_is_focused():
		_edge_t = 0.0
		return
	var r := get_viewport().get_visible_rect()
	var m := get_viewport().get_mouse_position()
	var d := Vector2.ZERO
	if m.x <= r.position.x + EDGE_PX:
		d.x = -1.0
	elif m.x >= r.end.x - EDGE_PX:
		d.x = 1.0
	if m.y <= r.position.y + EDGE_PX:
		d.y = -1.0
	elif m.y >= r.end.y - EDGE_PX:
		d.y = 1.0
	if d == Vector2.ZERO or not r.grow(1.0).has_point(m):
		_edge_t = 0.0
		return
	_edge_t += dt
	if _edge_t > 0.15:
		rig.pan_world(d.normalized() * dt * rig.dist * minf(1.2, (_edge_t - 0.15) * 4.0 + 0.4))
		_pan_px += dt * 500.0


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_MOUSE_EXIT:
		_mouse_inside = false
	elif what == NOTIFICATION_WM_MOUSE_ENTER:
		_mouse_inside = true


## Middle mouse drags the map wherever the pointer is (over the interface
## too, paused or not), so it is handled before the interface sees it.
func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var e := event as InputEventMouseButton
		if e.device == InputEvent.DEVICE_ID_EMULATION:
			return
		_mouse_real = true
		if e.button_index == MOUSE_BUTTON_MIDDLE:
			_mid_pan = e.pressed
			rig.stop()
			if e.pressed:
				_pan_anchor = rig.ground_at(e.position)
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		var e := event as InputEventMouseMotion
		if e.device == InputEvent.DEVICE_ID_EMULATION:
			return
		_mouse_real = true
		if _mid_pan:
			if e.button_mask & MOUSE_BUTTON_MASK_MIDDLE == 0:
				_mid_pan = false
			else:
				rig.grab(_pan_anchor, e.position)
				_pan_px += e.relative.length()


## In debug builds (and with --perf), a line every three seconds on where the
## frame time goes, for tuning on a phone (read it with adb logcat).
var _perf_t: float = 0.0
var _perf_frames: int = 0
var _perf_sim: int = 0
var _perf_sim_max: int = 0
var _perf_events: int = 0
var _perf_view: int = 0
var _perf_worst: float = 0.0
var _perf_on: int = -1


func _perf_log(dt: float) -> void:
	if _perf_on < 0:
		_perf_on = 1 if (OS.is_debug_build() or OS.get_cmdline_user_args().has("--perf")) else 0
	if _perf_on == 0:
		return
	_perf_t += dt
	_perf_frames += 1
	_perf_worst = maxf(_perf_worst, dt)
	if _perf_t < 3.0:
		return
	var n := float(_perf_frames)
	print("PERF fps %.0f  frame %.1f ms (worst %.0f)  process %.1f ms  sim %.2f ms/frame (step max %.1f)  events %.2f  view %.2f  draws %d  objects %d  prims %dk  units %d" % [
		n / _perf_t, _perf_t * 1000.0 / n, _perf_worst * 1000.0, Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, _perf_sim / 1000.0 / n, _perf_sim_max / 1000.0, _perf_events / 1000.0 / n,
		_perf_view / 1000.0 / n, Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME), int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000.0),
		world.s_units[0] + world.s_units[1]])
	_perf_t = 0.0
	_perf_frames = 0
	_perf_sim = 0
	_perf_sim_max = 0
	_perf_events = 0
	_perf_view = 0
	_perf_worst = 0.0


func _prune_selection() -> void:
	var keep: PackedInt32Array = []
	for i in sel_units:
		if world.u_hp[i] > 0 and world.u_side[i] == side:
			keep.append(i)
	if keep.size() != sel_units.size():
		sel_units = keep
	if sel_bld >= 0 and world.b_hp[sel_bld] <= 0:
		sel_bld = -1


# --- Events ------------------------------------------------------------------

func _on_event(ev: Array) -> void:
	if spectate:
		return
	if music != null and not over:
		music.on_event(ev)
	match int(ev[0]):
		World.EV_PAYOUT:
			if int(ev[1]) == side:
				hud.on_payout(ev[2])
				sfx.play("coin", -8.0)
		World.EV_BUILT:
			if int(ev[3]) == side and int(ev[2]) != Tables.B_WALL:
				hud.toast("%s ready" % Tables.BUILDINGS[int(ev[2])]["name"], UiKit.GREEN)
				sfx.play("done")
				UiKit.buzz(15)
		World.EV_UNIT_DIED:
			if int(ev[3]) == side:
				hud.flash("units", UiKit.RED, 1.2)
		World.EV_UNIT_READY:
			if int(ev[3]) == side:
				sfx.play("ready", -3.0, 0.3)
		World.EV_RESEARCHED:
			if int(ev[1]) == side:
				hud.toast("%s researched" % Tables.RESEARCH[int(ev[2])]["name"], UiKit.CYAN)
				sfx.play("done")
		World.EV_ALERT:
			if int(ev[1]) == side:
				var p := view.cell_pos(ev[2], ev[3])
				if p.distance_to(rig.focus) > 12.0:
					hud.alert(p)
					sfx.play("alert", -4.0, 3.0)
					UiKit.buzz(40)
		World.EV_BOUNTY:
			if int(ev[1]) == side:
				if hud.money_matters():
					hud.float_text("+%d" % int(ev[2]), view.cell_pos(ev[3], ev[4], 0.6), UiKit.AMBER)
		World.EV_POWER:
			var b: int = ev[1]
			if world.b_side[b] == side and int(ev[2]) == 0 and world.b_hp[b] > 0:
				hud.toast("Low energy: %s switched off" % Tables.BUILDINGS[world.b_type[b]]["name"], UiKit.RED)
				sfx.play("error", -4.0, 1.0)
		World.EV_SHOUT:
			# An enemy group calling out a retreat or a last stand, where you can see it.
			if world.s_team[int(ev[1])] != world.s_team[side]:
				for k in range(3, ev.size()):
					var u: int = ev[k]
					if world.u_hp[u] > 0 and view.unit_visible(u):
						hud.shout(u, int(ev[2]))
		World.EV_INTEL:
			if int(ev[1]) == world.s_team[side]:
				hud.toast("INTEL: the enemy has %s" % Tables.RESEARCH[int(ev[3])]["name"], UiKit.CYAN)
				sfx.play("intel", 0.0, 1.0)
		World.EV_OVER:
			over = true
			var won := int(ev[1]) == world.s_team[side]
			if world.mission != null:
				world.mission.on_over(world, won)
			_make_report(won)
			if autosave:
				SaveGame.erase()
			if music != null:
				music.finish(won)
			else:
				sfx.play("win" if won else "lose", 2.0)
			hud.close_context()
			hud.show_end(won)


# --- Touch -------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if spectate or paused or over:
		return
	if event is InputEventScreenTouch:
		var e := event as InputEventScreenTouch
		if e.pressed:
			_touches[e.index] = e.position
			if _touches.size() == 1:
				_start_pos = e.position
				_start_time = _clock
				_moved = false
				_mode = 0
				rig.stop()
				if view.ghost_type == Tables.B_WALL:
					# One finger draws a wall line from here; two fingers move the view.
					_mode = 5
					_wall_start(e.position)
				elif view.ghost_type >= 0 and _near_ghost(e.position):
					_mode = 4
				elif box_mode and view.ghost_type < 0:
					_mode = 2
					hud.box_from = e.position
					hud.box_to = e.position
					hud.box_on = true
			elif _touches.size() == 2:
				_end_box()
				_wall_from = Vector2i(-1, -1)
				_mode = 3
				_two_t = _clock
				_two_moved = false
				var pts: Array = _touches.values()
				_pinch_dist = (pts[0] as Vector2).distance_to(pts[1])
				_pinch_mid = ((pts[0] as Vector2) + (pts[1] as Vector2)) * 0.5
		elif _touches.has(e.index):
			_touches.erase(e.index)
			if _touches.is_empty():
				if _mode == 2:
					_finish_box()
				elif _mode == 5:
					_wall_finish()
				elif _mode == 0 and not _moved and _clock - _start_time < TAP_TIME:
					_tap(e.position)
				_mode = 0
			elif _mode == 3:
				_mode = 1
				_moved = true
				# Two fingers down and up together, without pinching: one step back.
				if not _two_moved and _clock - _two_t < 0.3:
					go_back()
					_two_t = -10.0
	elif event is InputEventScreenDrag:
		var e := event as InputEventScreenDrag
		if not _touches.has(e.index):
			return
		_touches[e.index] = e.position
		if _touches.size() >= 2:
			var pts: Array = _touches.values()
			var d := (pts[0] as Vector2).distance_to(pts[1])
			var mid := ((pts[0] as Vector2) + (pts[1] as Vector2)) * 0.5
			if absf(d - _pinch_dist) > 2.0 or mid.distance_to(_pinch_mid) > 2.0:
				_two_moved = true
			if _pinch_dist > 1.0 and d > 1.0:
				# Zoom toward the point between the fingers.
				rig.zoom_at(_pinch_dist / d, rig.ground_at(mid))
				rig.dist = rig.want_dist
				if absf(d - _pinch_dist) > 0.5:
					note_ui("zoomed")
			rig.pan_pixels(mid - _pinch_mid, 0.0)
			_pan_px += mid.distance_to(_pinch_mid)
			_pinch_dist = d
			_pinch_mid = mid
		elif _mode == 2:
			hud.box_to = e.position
		elif _mode == 4:
			_ghost_to(e.position)
		elif _mode == 5:
			_ghost_to(e.position)
		else:
			if not _moved and e.position.distance_to(_start_pos) > DRAG_PX:
				_moved = true
				_mode = 1
			if _mode == 1:
				rig.pan_pixels(e.relative, get_process_delta_time())
				_pan_px += e.relative.length()
	elif event is InputEventMouseButton:
		var e := event as InputEventMouseButton
		if e.pressed and e.button_index == MOUSE_BUTTON_WHEEL_UP:
			rig.zoom_at(0.9, rig.ground_at(e.position))
			note_ui("zoomed")
		elif e.pressed and e.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			rig.zoom_at(1.1, rig.ground_at(e.position))
			note_ui("zoomed")
		elif e.device == InputEvent.DEVICE_ID_EMULATION:
			pass  # A finger, already handled as a touch.
		elif e.button_index == MOUSE_BUTTON_RIGHT and e.pressed:
			if view.ghost_type >= 0:
				cancel_place()
			elif sel_units.is_empty() and _own_building_at(e.position) >= 0:
				_open_context(_own_building_at(e.position))
			else:
				_command(e.position)
		elif e.button_index == MOUSE_BUTTON_LEFT and view.ghost_type == Tables.B_WALL:
			# Press, drag and let go to lay a wall line.
			if e.pressed:
				_m_down = true
				_wall_start(e.position)
			elif _m_down:
				_m_down = false
				_wall_finish()
		elif e.button_index == MOUSE_BUTTON_LEFT:
			if e.pressed:
				_m_down = true
				_m_box = false
				_m_ctx = false
				_m_down_t = _clock
				_m_start = e.position
			elif _m_down:
				_m_down = false
				if _m_ctx:
					_m_ctx = false
				elif _m_box:
					_finish_box(e.shift_pressed)
				else:
					_click(e.position, e.shift_pressed, e.double_click)
	elif event is InputEventMouseMotion:
		var e := event as InputEventMouseMotion
		if e.device == InputEvent.DEVICE_ID_EMULATION:
			return
		if view.ghost_type >= 0:
			_ghost_to(e.position)
		elif _m_down:
			if not _m_box and e.position.distance_to(_m_start) > 6.0:
				_m_box = true
				hud.box_from = _m_start
				hud.box_on = true
			if _m_box:
				hud.box_to = e.position
	elif event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var k := event as InputEventKey
		var key := k.keycode
		var ctrl := k.ctrl_pressed or k.meta_pressed
		if key >= KEY_1 and key <= KEY_3:
			if ctrl:
				assign_group(key - KEY_1)
			else:
				recall_group(key - KEY_1)
		elif key == KEY_A and ctrl:
			select_kind(-1)
		elif key == KEY_I and ctrl:
			select_kind(Tables.KIND_INF)
		elif key == KEY_V and ctrl:
			select_kind(Tables.KIND_VEH)
		elif key == KEY_A:
			arm_attack()
		elif key == KEY_S:
			stop_units()
		elif key == KEY_H or key == KEY_HOME:
			jump_base()
		elif key == KEY_PERIOD:
			next_idle()
		elif key == KEY_P or key == KEY_PAUSE:
			hud._show_pause()
		elif key == KEY_ESCAPE:
			go_back()
		elif key == KEY_SPACE or key == KEY_ENTER or key == KEY_KP_ENTER:
			hud.coach_continue()
	elif event is InputEventMagnifyGesture:
		rig.zoom_by(1.0 / (event as InputEventMagnifyGesture).factor)
		note_ui("zoomed")


func _end_box() -> void:
	hud.box_on = false


## Mouse: left click selects what is under it, adds with Shift, selects
## all of a class on a double click, and places a building being placed.
## A click on empty ground clears the selection. Right click gives orders.
func _click(pos: Vector2, add: bool, twice: bool) -> void:
	if view.ghost_type >= 0:
		_ghost_to(pos)
		confirm_place()
		return
	if attack_armed and not sel_units.is_empty():
		_command(pos)
		return
	var ref := pick(pos)
	if ref >= 0 and ref < World.BLD_REF and world.u_side[ref] == side:
		if twice:
			var same: PackedInt32Array = []
			var screen := get_viewport().get_visible_rect()
			for i in world.u_top:
				if world.u_hp[i] > 0 and world.u_side[i] == side and world.u_cls[i] == world.u_cls[ref]:
					if screen.has_point(rig.cam.unproject_position(view.unit_pos(i))):
						same.append(i)
			select_units(same)
			note_ui("double")
		elif add:
			var both := sel_units.duplicate()
			var at := both.find(ref)
			if at >= 0:
				both.remove_at(at)
			else:
				both.append(ref)
			select_units(both)
		else:
			select_units(PackedInt32Array([ref]))
	elif ref >= World.BLD_REF and world.b_side[ref - World.BLD_REF] == side:
		sel_units = PackedInt32Array()
		sel_bld = ref - World.BLD_REF
		sel_ruin = -1
		sfx.play("select")
		hud.selection_changed()
	elif not add and not _pick_ruin(pos):
		deselect()


func _finish_box(add: bool = false) -> void:
	hud.box_on = false
	box_mode = false
	var rect := Rect2(hud.box_from, hud.box_to - hud.box_from).abs()
	if rect.size.length() < 20.0:
		return
	var found: PackedInt32Array = []
	for i in world.u_top:
		if world.u_hp[i] > 0 and world.u_side[i] == side:
			var sp := rig.cam.unproject_position(view.unit_pos(i))
			if rect.has_point(sp):
				found.append(i)
	if add:
		for i in sel_units:
			if not found.has(i):
				found.append(i)
	if not found.is_empty():
		select_units(found)
		note_ui("box")


## What is under a screen point: a unit ref, a building ref, or -1. reach
## scales how far from the finger a unit may be and still count.
func pick(screen: Vector2, reach: float = 1.0) -> int:
	var best := -1
	var best_d := PICK_PX * clampf(22.0 / rig.dist, 0.7, 1.6) * reach
	for i in world.u_top:
		if world.u_hp[i] <= 0 or not view.unit_visible(i):
			continue
		var p := view.unit_pos(i) + Vector3.UP * 0.15
		if rig.cam.is_position_behind(p):
			continue
		var d := rig.cam.unproject_position(p).distance_to(screen)
		if d < best_d:
			best_d = d
			best = i
	if best >= 0:
		return best
	var g := rig.ground_at(screen)
	var cx := int(floor(g.x))
	var cy := int(floor(g.z))
	if cx >= 0 and cy >= 0 and cx < world.w and cy < world.h:
		var ob := world.occ_bld[cy * world.w + cx]
		if ob != 0 and view.bld_visible(ob - 1):
			return World.BLD_REF + ob - 1
	return -1


func _tap(pos: Vector2) -> void:
	if view.ghost_type >= 0:
		_ghost_to(pos)
		return
	if attack_armed and not sel_units.is_empty():
		_command(pos)
		return
	var ref := pick(pos)
	if ref >= 0 and ref < World.BLD_REF and world.u_side[ref] == side:
		var cls := world.u_cls[ref]
		if _clock - _last_tap_time < 0.4 and _last_tap_cls == cls:
			var same: PackedInt32Array = []
			var screen := get_viewport().get_visible_rect()
			for i in world.u_top:
				if world.u_hp[i] > 0 and world.u_side[i] == side and world.u_cls[i] == cls:
					if screen.has_point(rig.cam.unproject_position(view.unit_pos(i))):
						same.append(i)
			select_units(same)
			note_ui("double")
		else:
			select_units(PackedInt32Array([ref]))
		_last_tap_time = _clock
		_last_tap_cls = cls
		return
	if ref >= World.BLD_REF and world.b_side[ref - World.BLD_REF] == side:
		sel_bld = ref - World.BLD_REF
		sel_units = PackedInt32Array()
		sel_ruin = -1
		sfx.play("select")
		hud.selection_changed()
		return
	if sel_units.is_empty() and _pick_ruin(pos):
		return
	_command(pos)


## Selects your ruin under a screen point, if there is one.
func _pick_ruin(pos: Vector2) -> bool:
	var g := rig.ground_at(pos)
	var id := world.ruin_at(side, int(floor(g.x)), int(floor(g.z)))
	if id < 0:
		return false
	sel_units = PackedInt32Array()
	sel_bld = -1
	sel_ruin = id
	attack_armed = false
	sfx.play("select")
	hud.selection_changed()
	return true


## Rebuild the selected ruin where it stands.
func restore_selected() -> void:
	var k := world.ruin_index(sel_ruin)
	var why := world.restore_error(side, k) if k >= 0 else "The ruin is gone"
	if why != "":
		hud.toast(why, UiKit.RED)
		sfx.play("error")
		return
	world.order_restore(side, sel_ruin)
	sel_ruin = -1
	sfx.play("place")
	UiKit.buzz(20)
	hud.selection_changed()


## Pick up the selected building: choose its new site as when placing one.
func begin_move() -> void:
	if sel_bld < 0 or world.b_side[sel_bld] != side or not world.movable(sel_bld) or world.b_done[sel_bld] == 0:
		return
	if world.s_money[side] < world.move_cost(sel_bld):
		hud.toast("Moving it costs %d" % world.move_cost(sel_bld), UiKit.RED)
		sfx.play("error")
		return
	moving_b = sel_bld
	view.ghost_type = world.b_type[sel_bld]
	view.ghost_ignore = sel_bld
	var size := world.bc_size[view.ghost_type]
	var c := Vector2i(world.b_x[sel_bld] + size + 1, world.b_y[sel_bld])
	view.ghost_cell = _nearest_site(view.ghost_type, c)
	sfx.play("click")
	hud.toast("Choose the new site, then BUILD HERE", UiKit.AMBER)


## Why the building being placed (or moved) cannot go at x, y; empty if it can.
func _site_error(type: int, x: int, y: int) -> String:
	if moving_b >= 0:
		return world.relocate_error(side, moving_b, x, y)
	return world.place_error(side, type, x, y)


## Send the selection to a screen point: attack what is there, or go there.
## An enemy must be nearly under the finger to be attacked, so a move meant
## for the ground near a fight stays a move.
func _command(pos: Vector2) -> void:
	var ref := pick(pos, 0.55)
	var g := rig.ground_at(pos)
	var cx := clampi(int(floor(g.x)), 0, world.w - 1)
	var cy := clampi(int(floor(g.z)), 0, world.h - 1)
	if not sel_units.is_empty():
		var hostile := ref >= 0 and world.s_team[world.ref_side(ref)] != world.s_team[side]
		if hostile:
			world.order_attack(side, sel_units, ref)
			note_ui("attack_order")
			var tp := view.bld_centre(ref - World.BLD_REF) if ref >= World.BLD_REF else view.unit_pos(ref)
			view.pulse(tp, Color(1.0, 0.3, 0.25, 1.0), 2.0)
		else:
			# Attack-move when armed (ATTACK button, A key), with Ctrl held, or
			# with the standing assault mode on; otherwise a plain move.
			var attack := assault or attack_armed or Input.is_key_pressed(KEY_CTRL)
			attack_armed = false
			# ATTACK clears an area: the units go there and take on every enemy
			# in it they can hurt, then hold it. MOVE just goes.
			world.order_move(side, sel_units, cx, cy, attack, ATTACK_ZONE if attack else 0)
			note_ui("amove_order" if attack else "move_order")
			view.pulse(view.cell_pos(cx, cy), Color(1.0, 0.45, 0.2, 1.0) if attack else Color(0.4, 1.0, 0.5, 1.0), 2.2 if attack else 1.6)
		sfx.play("order")
		UiKit.buzz(10)
	elif sel_bld >= 0:
		var t := world.b_type[sel_bld]
		if ref == -1 and (t == Tables.B_BARRACKS or t == Tables.B_WORKS):
			world.order_rally(side, sel_bld, cx, cy)
			view.pulse(view.cell_pos(cx, cy), Color(0.4, 0.8, 1.0, 1.0))
			sfx.play("order")
		elif ref >= World.BLD_REF and world.b_side[ref - World.BLD_REF] == side:
			sel_bld = ref - World.BLD_REF
			sfx.play("select")
			hud.selection_changed()
		else:
			deselect()
	elif ref >= World.BLD_REF and world.b_side[ref - World.BLD_REF] == side:
		sel_bld = ref - World.BLD_REF
		sfx.play("select")
		hud.selection_changed()


# --- What the HUD calls ------------------------------------------------------

func select_units(ids: PackedInt32Array) -> void:
	sel_units = ids
	sel_bld = -1
	sel_ruin = -1
	# An empty group was tapped first: these units go into it.
	if pending_group >= 0 and not ids.is_empty():
		var g := pending_group
		pending_group = -1
		_groups[g] = ids.duplicate()
		hud.toast("Group %s saved: %d units" % [["I", "II", "III"][g], ids.size()], UiKit.AMBER)
		sfx.play("done", -6.0)
	note_ui("selected", ids.size())
	if not ids.is_empty():
		sfx.play("select")
		UiKit.buzz(8)
	hud.selection_changed()


func deselect() -> void:
	attack_armed = false
	note_ui("selected", 0)
	if not sel_units.is_empty() or sel_bld >= 0:
		note_ui("deselected")
	sel_units = PackedInt32Array()
	sel_bld = -1
	sel_ruin = -1
	hud.selection_changed()


## Control groups: hold a group button to save the selection, tap it to
## get the group back, tap again to jump the camera to it.
func assign_group(g: int) -> void:
	if sel_units.is_empty():
		hud.toast("Select units first, then hold a group button", UiKit.DIM)
		return
	_groups[g] = sel_units.duplicate()
	hud.toast("Group %s saved: %d units" % [["I", "II", "III"][g], sel_units.size()], UiKit.AMBER)
	sfx.play("done", -6.0)
	note_ui("group_saved")


func group_size(g: int) -> int:
	var n := 0
	for i in _groups[g]:
		if world.u_hp[i] > 0 and world.u_side[i] == side:
			n += 1
	return n


## How many of the selected units still stand.
func selected_alive() -> int:
	var n := 0
	for i in sel_units:
		if world.u_hp[i] > 0 and world.u_side[i] == side:
			n += 1
	return n


## The control group the selection is, unit for unit (counting only those
## still standing), or -1.
func selection_group() -> int:
	var n := selected_alive()
	if n == 0:
		return -1
	for g in _groups.size():
		if group_size(g) != n:
			continue
		var same := true
		for i in _groups[g]:
			if world.u_hp[i] > 0 and world.u_side[i] == side and not sel_units.has(i):
				same = false
				break
		if same:
			return g
	return -1


func recall_group(g: int) -> void:
	var alive: PackedInt32Array = []
	var centre := Vector3.ZERO
	for i in _groups[g]:
		if world.u_hp[i] > 0 and world.u_side[i] == side:
			alive.append(i)
			centre += view.unit_pos(i)
	_groups[g] = alive
	if alive.is_empty():
		# An empty group fills from the selection; with nothing selected it
		# waits for the next units you pick.
		if not sel_units.is_empty():
			pending_group = -1
			assign_group(g)
		elif pending_group == g:
			pending_group = -1
			hud.toast("Group %s: cancelled" % ["I", "II", "III"][g], UiKit.DIM)
		else:
			pending_group = g
			hud.toast("Group %s is empty: select units to put in it" % ["I", "II", "III"][g], UiKit.AMBER)
			sfx.play("click")
		return
	pending_group = -1
	if _clock - _group_tap < 0.5:
		rig.jump_to(centre / float(alive.size()))
	_group_tap = _clock
	select_units(alive)
	note_ui("group_recall")


func select_army() -> void:
	select_kind(-1)


## Every unit of one kind (Tables.KIND_INF, Tables.KIND_VEH), or all of
## them with -1.
func select_kind(kind: int) -> void:
	var all: PackedInt32Array = []
	for i in world.u_top:
		if world.u_hp[i] > 0 and world.u_side[i] == side and (kind < 0 or world.uc_kind[world.u_cls[i]] == kind):
			all.append(i)
	if all.is_empty():
		hud.toast("No %s" % ("units" if kind < 0 else ("infantry" if kind == Tables.KIND_INF else "vehicles")), UiKit.DIM)
	select_units(all)
	if kind >= 0:
		note_ui("kind")
	else:
		note_ui("picked_all")


func select_class(cls: int) -> void:
	var some: PackedInt32Array = []
	for i in sel_units:
		if world.u_cls[i] == cls:
			some.append(i)
	select_units(some)


## Every unit standing around with no orders, at once.
func select_idle() -> void:
	var idle: PackedInt32Array = []
	for i in world.u_top:
		if world.u_hp[i] > 0 and world.u_side[i] == side and world.u_order[i] == World.O_IDLE and world.u_target[i] == -1:
			idle.append(i)
	if idle.is_empty():
		hud.toast("No idle units", UiKit.DIM)
	select_units(idle)
	note_ui("picked_idle")


## Jumps to the next unit standing around with no orders.
func next_idle() -> void:
	for k in World.MAX_UNITS:
		var i := (_idle_cursor + 1 + k) % World.MAX_UNITS
		if i < world.u_top and world.u_hp[i] > 0 and world.u_side[i] == side and world.u_order[i] == World.O_IDLE and world.u_target[i] == -1:
			_idle_cursor = i
			select_units(PackedInt32Array([i]))
			rig.jump_to(view.unit_pos(i))
			return
	hud.toast("No idle units", UiKit.DIM)


func idle_count() -> int:
	var n := 0
	for i in world.u_top:
		if world.u_hp[i] > 0 and world.u_side[i] == side and world.u_order[i] == World.O_IDLE and world.u_target[i] == -1:
			n += 1
	return n


func jump_base() -> void:
	for b in world.b_top:
		if world.b_hp[b] > 0 and world.b_side[b] == side and world.b_type[b] == Tables.B_HQ:
			rig.jump_to(view.bld_centre(b))
			return
	# No High Command (a strike with no base): where the side set out from.
	if side < world.map.starts.size():
		var st: Vector2i = world.map.starts[side]
		rig.jump_to(view.cell_pos(st.x, st.y))


## Arm a one-off attack-move: the next tap or click on the ground sends the
## selection there to fight whatever it meets on the way.
func arm_attack() -> void:
	if sel_units.is_empty():
		hud.toast("Select units first", UiKit.DIM)
		return
	attack_armed = not attack_armed
	sfx.play("click")
	if attack_armed:
		note_ui("attack_armed")
		hud.toast("ATTACK: %s an area to clear" % ("click" if uses_mouse() else "tap"), UiKit.AMBER)


func stop_units() -> void:
	world.order_stop(side, sel_units)
	sfx.play("click")


func begin_place(type: int) -> void:
	if not world.building_unlocked(side, type):
		hud.toast("Needs a %s first" % Tables.BUILDINGS[world.bc_needs[type]]["name"], UiKit.RED)
		sfx.play("error")
		return
	if not world.under_cap(side, type):
		hud.toast(world.place_error(side, type, -1, -1, -1, -1, false), UiKit.RED)
		sfx.play("error")
		return
	view.ghost_type = type
	var size := world.bc_size[type]
	# Start at the nearest legal site to where the player is looking.
	var c := Vector2i(int(rig.focus.x) - size / 2, int(rig.focus.z) - size / 2)
	view.ghost_cell = _nearest_site(type, c)
	rig.jump_to(Vector3(view.ghost_cell.x + size * 0.5, 0, view.ghost_cell.y + size * 0.5))
	sfx.play("click")


func _nearest_site(type: int, c: Vector2i) -> Vector2i:
	var saved := world.s_money[side]
	world.s_money[side] = 1 << 20
	var best := c
	var found := false
	# First try for a site with a lane around it, then any legal site.
	for strict in [true, false]:
		for r in 24:
			for yy in range(c.y - r, c.y + r + 1):
				for xx in range(c.x - r, c.x + r + 1):
					if maxi(absi(xx - c.x), absi(yy - c.y)) != r:
						continue
					if strict and not world.lane_clear(xx, yy, world.bc_size[type]):
						continue
					if _site_error(type, xx, yy) == "":
						best = Vector2i(xx, yy)
						found = true
						break
				if found:
					break
			if found:
				break
		if found:
			break
	world.s_money[side] = saved
	return best


func place_reason() -> String:
	if view.ghost_type < 0:
		return ""
	if view.ghost_type == Tables.B_WALL:
		var cells := wall_cells()
		var first := ""
		for c in cells:
			var why := world.place_error(side, Tables.B_WALL, c.x, c.y)
			if why == "":
				return ""
			if first == "":
				first = why
		return first
	return _site_error(view.ghost_type, view.ghost_cell.x, view.ghost_cell.y)


## A line describing what the placement will do, for the placement bar.
## Empty for an ordinary building.
func place_note() -> String:
	if view.ghost_type != Tables.B_WALL:
		var parts: PackedStringArray = []
		if moving_b >= 0:
			parts.append("Move: costs %d (half price)" % world.move_cost(moving_b))
		var need := world.bc_energy[view.ghost_type]
		if moving_b < 0 and need > 0 and world.energy_demand(side) + need > world.s_supply[side]:
			parts.append("Low power: waits for a Power Plant")
		var walls := world.walls_under(side, view.ghost_type, view.ghost_cell.x, view.ghost_cell.y).size()
		if walls > 0:
			parts.append("Replaces %d wall section%s, %d back" % [walls, "" if walls == 1 else "s", world.wall_refund(side, view.ghost_type, view.ghost_cell.x, view.ghost_cell.y)])
		return "  ·  ".join(parts)
	var ok := 0
	for c in wall_cells():
		if world.place_error(side, Tables.B_WALL, c.x, c.y) == "":
			ok += 1
	var cost := world.price_building(side, Tables.B_WALL)
	var afford := mini(ok, world.s_money[side] / cost)
	if _wall_from.x < 0:
		return "Drag across the ground to draw a wall. %d each" % cost
	return "Wall: %d sections, cost %d%s" % [afford, afford * cost, "" if afford == ok else "  (money for %d of %d)" % [afford, ok]]


## The cells of the wall line being drawn, or just the cell under the
## cursor when nothing is being drawn yet.
func wall_cells() -> Array[Vector2i]:
	if _wall_from.x < 0:
		var one: Array[Vector2i] = [view.ghost_cell]
		return one
	var end := _wall_end()
	return World.line_cells(_wall_from.x, _wall_from.y, end.x, end.y)


## Where the line being drawn ends: the finger's cell, snapped so the line
## runs straight or at exactly 45 degrees. Bends come from joining lines.
func _wall_end() -> Vector2i:
	var to := view.ghost_cell
	var d := to - _wall_from
	var ax := absi(d.x)
	var ay := absi(d.y)
	if ax >= 2 * ay:
		return Vector2i(to.x, _wall_from.y)
	if ay >= 2 * ax:
		return Vector2i(_wall_from.x, to.y)
	var k := (ax + ay) / 2
	return _wall_from + Vector2i(signi(d.x) * k, signi(d.y) * k)


func _wall_start(screen: Vector2) -> void:
	_ghost_to(screen)
	_wall_from = view.ghost_cell


func _wall_finish() -> void:
	if _wall_from.x < 0:
		return
	var why := place_reason()
	if why != "":
		hud.toast(why, UiKit.RED)
		sfx.play("error")
		_wall_from = Vector2i(-1, -1)
		return
	var end := _wall_end()
	world.order_wall_line(side, _wall_from.x, _wall_from.y, end.x, end.y)
	_wall_from = Vector2i(-1, -1)
	sfx.play("place")
	UiKit.buzz(20)


func confirm_place() -> void:
	if view.ghost_type < 0:
		return
	var why := place_reason()
	if why != "":
		hud.toast(why, UiKit.RED)
		sfx.play("error")
		UiKit.buzz(30)
		return
	if view.ghost_type == Tables.B_WALL:
		# The BUILD HERE button lays the line drawn so far (or one section);
		# wall placing stays on for the next line.
		if _wall_from.x < 0:
			_wall_from = view.ghost_cell
		_wall_finish()
		return
	if moving_b >= 0:
		world.order_relocate(side, moving_b, view.ghost_cell.x, view.ghost_cell.y)
		moving_b = -1
		view.ghost_ignore = -1
		view.ghost_type = -1
		deselect()
		sfx.play("place")
		UiKit.buzz(20)
		return
	world.order_build(side, view.ghost_type, view.ghost_cell.x, view.ghost_cell.y)
	view.ghost_type = -1
	UiKit.buzz(20)


func cancel_place() -> void:
	moving_b = -1
	view.ghost_ignore = -1
	_wall_from = Vector2i(-1, -1)
	view.ghost_cells = []
	view.ghost_type = -1
	sfx.play("click")


func _near_ghost(screen: Vector2) -> bool:
	var size := float(world.bc_size[view.ghost_type])
	var g := rig.ground_at(screen)
	var c := Vector2(view.ghost_cell.x + size * 0.5, view.ghost_cell.y + size * 0.5)
	return Vector2(g.x, g.z).distance_to(c) < size * 0.5 + 1.2


func _ghost_to(screen: Vector2) -> void:
	var size := world.bc_size[view.ghost_type]
	var g := rig.ground_at(screen)
	var cell := Vector2i(int(floor(g.x - size * 0.5 + 0.5)), int(floor(g.z - size * 0.5 + 0.5)))
	cell.x = clampi(cell.x, 0, world.w - size)
	cell.y = clampi(cell.y, 0, world.h - size)
	if cell != view.ghost_cell:
		view.ghost_cell = cell
		UiKit.buzz(4)


## The building a production tab works on: the selected one if it is of
## that type, else the one last used, else the oldest you own. -1 if none.
func focus_building(type: int) -> int:
	if sel_bld >= 0 and world.b_hp[sel_bld] > 0 and world.b_side[sel_bld] == side and world.b_type[sel_bld] == type:
		_focus[type] = sel_bld
		return sel_bld
	var f: int = _focus.get(type, -1)
	if f >= 0 and world.b_hp[f] > 0 and world.b_side[f] == side and world.b_type[f] == type and world.b_done[f] != 0:
		return f
	var best := -1
	for b in world.b_top:
		if world.b_hp[b] > 0 and world.b_side[b] == side and world.b_type[b] == type and world.b_done[b] != 0:
			if best < 0 or world.b_seq[b] < world.b_seq[best]:
				best = b
	_focus[type] = best
	return best


## Which of your buildings of its type this one is, counting from 1.
func building_number(b: int) -> int:
	var n := 1
	for o in world.b_top:
		if o != b and world.b_hp[o] > 0 and world.b_side[o] == side and world.b_type[o] == world.b_type[b] and world.b_seq[o] < world.b_seq[b]:
			n += 1
	return n


## Step a production tab on to your next building of that type.
func cycle_focus(type: int) -> void:
	var cur := focus_building(type)
	var list: Array[int] = []
	for b in world.b_top:
		if world.b_hp[b] > 0 and world.b_side[b] == side and world.b_type[b] == type and world.b_done[b] != 0:
			list.append(b)
	if list.size() < 2:
		return
	list.sort_custom(func(x: int, y: int) -> bool: return world.b_seq[x] < world.b_seq[y])
	_focus[type] = list[(list.find(cur) + 1) % list.size()]
	rig.jump_to(view.bld_centre(_focus[type]))
	sfx.play("click")


## Queue a unit at the building its tab is working on.
func train(cls: int) -> void:
	var at := world.uc_at[cls]
	var best := focus_building(at)
	var why := "Build a %s first" % Tables.BUILDINGS[at]["name"]
	if best >= 0:
		why = world.train_error(side, best, cls)
	if why != "":
		hud.toast(why, UiKit.RED)
		sfx.play("error")
		return
	world.order_train(side, best, cls)
	sfx.play("click")
	UiKit.buzz(8)
	_bump("train_taps")


## Queue at one chosen building, and cancel from it.
func train_at(b: int, cls: int) -> void:
	var why := world.train_error(side, b, cls)
	if why != "":
		hud.toast(why, UiKit.RED)
		sfx.play("error")
		return
	world.order_train(side, b, cls)
	sfx.play("click")
	UiKit.buzz(8)
	_bump("train_taps")


func cancel_at(b: int, item: int) -> void:
	if world.b_queue[b].has(item):
		world.order_cancel(side, b, item)
		sfx.play("click")
		hud.toast("Cancelled", UiKit.DIM)


func queued_at(b: int, item: int) -> int:
	return world.b_queue[b].count(item)


func progress_at(b: int, item: int) -> float:
	var q := world.b_queue[b]
	if world.b_paid[b] == 0 or q.is_empty() or q[0] != item:
		return -1.0
	var need: int = int(Tables.RESEARCH[item - 100]["time"]) if item >= 100 else world.uc_time[item]
	return float(world.b_work[b]) / float(need)


func cancel_train(cls: int) -> void:
	if cls >= 100:
		for b in world.b_top:
			if world.b_hp[b] > 0 and world.b_side[b] == side and world.b_queue[b].has(cls):
				world.order_cancel(side, b, cls)
				sfx.play("click")
				hud.toast("Cancelled", UiKit.DIM)
				return
		return
	var at := focus_building(world.uc_at[cls])
	if at >= 0:
		cancel_at(at, cls)


func queued(item: int) -> int:
	if item < 100:
		var at := focus_building(world.uc_at[item])
		return world.b_queue[at].count(item) if at >= 0 else 0
	var n := 0
	for b in world.b_top:
		if world.b_hp[b] > 0 and world.b_side[b] == side:
			n += world.b_queue[b].count(item)
	return n


func progress_of(item: int) -> float:
	if item < 100:
		var at := focus_building(world.uc_at[item])
		return progress_at(at, item) if at >= 0 else -1.0
	var best := -1.0
	for b in world.b_top:
		if world.b_hp[b] > 0 and world.b_side[b] == side:
			best = maxf(best, progress_at(b, item))
	return best


func research(r: int) -> void:
	var best := -1
	var best_n := 99
	for b in world.b_top:
		if world.b_hp[b] > 0 and world.b_side[b] == side and world.b_type[b] == Tables.B_LAB and world.b_done[b] != 0:
			if world.b_queue[b].size() < best_n:
				best_n = world.b_queue[b].size()
				best = b
	var why := "Build a Research Lab first"
	if best >= 0:
		why = world.research_error(side, best, r)
	if why != "":
		hud.toast(why, UiKit.RED)
		sfx.play("error")
		return
	world.order_research(side, best, r)
	sfx.play("click")


func cancel_research(r: int) -> void:
	cancel_train(100 + r)


func sell_selected() -> void:
	if sel_bld >= 0 and world.b_side[sel_bld] == side:
		world.order_sell(side, sel_bld)
		sfx.play("place")
		sel_bld = -1
		hud.selection_changed()


func set_paused(p: bool) -> void:
	paused = p
	if music != null:
		music.paused = p
	_touches.clear()
	_mode = 0
	if p:
		save_now()


# --- Campaign, saving, the end -------------------------------------------------

## Tells the level's script what the player just did (training levels wait
## for these).
func note_ui(flag: String, value: Variant = true) -> void:
	if world != null and world.mission != null and not spectate:
		world.mission.note(flag, value)


func _bump(flag: String) -> void:
	if world != null and world.mission != null and not spectate:
		world.mission.bump(flag)


## How fast the battle runs: a training level slows it for a moment that
## needs the player to act (an ambush); 1.0 otherwise.
func sim_speed() -> float:
	if world == null or world.mission == null:
		return 1.0
	return clampf(float(world.mission.flags.get("sim_pct", 100)) / 100.0, 0.05, 1.0)


## Whether the player is on a mouse (the training then says click and
## right-click instead of tap): once a real mouse has been used, or on a
## machine with no touch screen.
func uses_mouse() -> bool:
	return _mouse_real or not DisplayServer.is_touchscreen_available()


## Seconds of play: the level's clock in a campaign, the match clock otherwise.
func elapsed_seconds() -> int:
	if world.mission != null:
		return world.mission.elapsed(world)
	return world.tick / Tables.TICKS_PER_SEC


## A short name for what is being played, for the menu's CONTINUE.
func title() -> String:
	if mode == "campaign":
		var lv := Campaign.level(level_id)
		return "%s · %s" % [lv.get("chapter", ""), lv.get("title", "")]
	return "Skirmish · %s" % world.map.name


## Writes the autosave now (also on pause, on leaving and when the app is
## sent to the background). Nothing once the battle is over.
func save_now() -> void:
	_save_t = 0.0
	if not autosave or spectate or over or world == null or world.winner_team != -1:
		return
	# A battle barely begun is not worth a CONTINUE.
	if elapsed_seconds() < 10:
		return
	var meta := {"mode": mode, "level_id": level_id, "level": level, "party": party, "tick": world.tick,
		"elapsed": elapsed_seconds(), "title": title(), "saved_at": int(Time.get_unix_time_from_system()),
		"camera": [rig.focus.x, rig.focus.z, rig.want_dist]}
	var data := SaveGame.capture(world, meta)
	if not data.is_empty():
		SaveGame.write(data)


## Back to the menu, keeping the battle to CONTINUE later.
func quit_to_menu() -> void:
	save_now()
	leave.emit("menu")


## Start this level (or skirmish) again from the beginning.
func restart() -> void:
	SaveGame.erase()
	leave.emit("restart")


## On to the next campaign level's briefing.
func next_level() -> void:
	leave.emit("next")


## The level after this one, or "" at the end of the campaign.
func next_level_id() -> String:
	if mode != "campaign":
		return ""
	var n := Campaign.next_index(Campaign.index_of(level_id))
	return String(Campaign.LEVELS[n]["id"]) if n >= 0 else ""


func _make_report(won: bool) -> void:
	var secs := elapsed_seconds()
	report = {"campaign": mode == "campaign", "won": won, "seconds": secs}
	if mode != "campaign":
		return
	var lv := Campaign.level(level_id)
	var score := Campaign.score(level_id, secs, world.s_kill_value[side], world.s_lost_value[side], level) if won else 0
	var stars := Campaign.stars(level_id, secs) if won else 0
	report["score"] = score
	report["stars"] = stars
	report["par"] = int(lv.get("par", 0))
	report["best_before"] = Profile.best(level_id)
	report["outro"] = CampaignScripts.outro(level_id) if won else CampaignScripts.defeat(level_id)
	report["next"] = next_level_id() if won else ""
	report["records"] = Profile.record(level_id, secs, score, stars, level) if won and record_results else {}


## Lines, pings, beacons and camera moves the level's script asked for.
func _pump_mission(dt: float) -> void:
	var m := world.mission
	if m == null:
		return
	while not m.said.is_empty():
		var line: Array = m.said.pop_front()
		hud.radio(String(line[0]), String(line[1]))
		# The music steps back while the radio speaks.
		sfx.duck_music(3.0, clampf(String(line[1]).length() * 0.04, 1.5, 5.0), "radio")
	while not m.pings.is_empty():
		var pt: Array = m.pings.pop_front()
		hud.ping(view.cell_pos(int(pt[0]), int(pt[1])))
	if m.camera_to.x >= 0:
		rig.jump_to(view.cell_pos(m.camera_to.x, m.camera_to.y))
		m.camera_to = Vector2i(-1, -1)
	var mk := String(m.flags.get("marker", ""))
	if mk == "":
		# A training step that points at a place gets a beacon there.
		var to: Variant = m.coach().get("to", "")
		for spec: String in (to if to is Array else [to]):
			if spec.begins_with("spot:") or spec.begins_with("place:") or spec.begins_with("area:"):
				mk = spec.get_slice(":", 1)
				break
	_marker_t -= dt
	if mk != "" and _marker_t <= 0.0:
		_marker_t = 1.1
		var p := m.point(mk)
		if p.x >= 0:
			view.pulse(view.cell_pos(p.x, p.y), Color(1.0, 0.75, 0.25, 1.0), 2.6)
	# Looking around, for the training: the player moving the view (not the
	# game moving it for them) by a fair way since the step began.
	if bool(m.flags.get("camera_moved", false)):
		_pan_px = 0.0
	elif _pan_px > 160.0:
		m.note("camera_moved")
	if bool(m.flags.get("ui_deselect", false)):
		m.flags.erase("ui_deselect")
		deselect()


## Your building under a screen point, or -1.
func _own_building_at(pos: Vector2) -> int:
	var ref := pick(pos)
	if ref >= World.BLD_REF and world.b_side[ref - World.BLD_REF] == side:
		return ref - World.BLD_REF
	return -1


## A held building opens its menu: move it, sell it (a wall: demolish it or
## its whole line). A tap on it does its job instead (train, research).
func _open_context(b: int) -> void:
	UiKit.buzz(18)
	sfx.play("select")
	hud.show_context(b)
	note_ui("hold_menu")


func move_building(b: int) -> void:
	hud.close_context()
	sel_units = PackedInt32Array()
	sel_ruin = -1
	sel_bld = b
	begin_move()


func sell_building(b: int) -> void:
	hud.close_context()
	if b < 0 or world.b_hp[b] <= 0 or world.b_side[b] != side or world.b_type[b] == Tables.B_HQ:
		return
	world.order_sell(side, b)
	sfx.play("place")
	UiKit.buzz(15)
	if sel_bld == b:
		sel_bld = -1
		hud.selection_changed()


## Every wall section joined to this one (side by side or corner to corner).
func wall_line(b: int) -> PackedInt32Array:
	var out: PackedInt32Array = []
	if b < 0 or world.b_type[b] != Tables.B_WALL:
		return out
	var seen := {b: true}
	var todo: Array[int] = [b]
	while not todo.is_empty():
		var cur: int = todo.pop_back()
		out.append(cur)
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				var x := world.b_x[cur] + dx
				var y := world.b_y[cur] + dy
				if x < 0 or y < 0 or x >= world.w or y >= world.h:
					continue
				var ob := world.occ_bld[y * world.w + x]
				if ob != 0 and not seen.has(ob - 1) and world.b_type[ob - 1] == Tables.B_WALL and world.b_side[ob - 1] == side:
					seen[ob - 1] = true
					todo.append(ob - 1)
	return out


func sell_wall_line(b: int) -> void:
	hud.close_context()
	for wb in wall_line(b):
		if world.b_hp[wb] > 0:
			world.order_sell(side, wb)
	sfx.play("place")
	UiKit.buzz(20)
