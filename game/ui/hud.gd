class_name Hud
extends Control
## Everything on screen during a match. Built for thumbs in landscape:
## commands under the right thumb, map and army shortcuts under the left,
## money and energy always visible on top. Holds no rules.

const TAB_BUILD := 0
const TAB_INF := 1
const TAB_VEH := 2
const TAB_RES := 3
const TAB_SEL := 4
const MAP_SIDE := 220.0   ## The minimap's side; the strip over it is exactly as wide.
const TAB_NAMES: Array[String] = ["BUILD", "INFANTRY", "ARMOUR", "RESEARCH", "SELECTED"]
const TAB_ICONS: Array[String] = ["bld", "inf", "veh", "flask", "sel"]
const INF: Array[int] = [Tables.U_RIFLES, Tables.U_ROCKETS, Tables.U_MARKSMEN]
const VEH: Array[int] = [Tables.U_SCOUT, Tables.U_IFV, Tables.U_TANK, Tables.U_ARTY]
const RES_ICONS := {"inf": "@inf", "veh": "@veh", "eco": "@coin", "bld": "@bld", "def": "@def"}

const SLOT := 84.0   ## A command tile: about 48 dp on a phone.
const GAP := 4

## A small vector icon from UiKit as a control.
class Icon:
	extends Control
	var kind: String = ""
	var color: Color = UiKit.AMBER

	func _init(k: String, c: Color, s: float = 22.0) -> void:
		kind = k
		color = c
		custom_minimum_size = Vector2(s, s)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		UiKit.draw_icon(self, kind, size * 0.5, minf(size.x, size.y), color)

class Meter:
	extends Control
	var value: float = 0.0
	var color: Color = UiKit.AMBER

	func _init(h: float = 3.0) -> void:
		custom_minimum_size = Vector2(60, h)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(1, 1, 1, 0.1))
		draw_rect(Rect2(Vector2.ZERO, Vector2(size.x * clampf(value, 0.0, 1.0), size.y)), color)

## Confidence as five pips, so the level reads without colour or digits.
class Pips:
	extends Control
	var value: int = 0
	var color: Color = UiKit.STEEL

	func _init() -> void:
		custom_minimum_size = Vector2(76, 10)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var w := (size.x - 4.0 * 3.0) / 5.0
		for i in 5:
			var r := Rect2(Vector2(i * (w + 3.0), 0), Vector2(w, size.y))
			var on := value > i * 20
			draw_rect(r, color if on else Color(1, 1, 1, 0.13))

## A tab along the top of the command card: icon over a caption, an amber
## bar under the open one.
class Tab:
	extends Button
	var caption: String = ""
	var icon_name: String = ""
	var active: bool = false
	var warn: bool = false   ## Something of yours has no power: a blinking badge (BUILD).

	func _init(cap: String, icn: String) -> void:
		caption = cap
		icon_name = icn
		flat = true
		text = ""
		focus_mode = Control.FOCUS_NONE
		custom_minimum_size = Vector2(80, 54)

	var _sig: int = 0

	func _process(_dt: float) -> void:
		var blink := int(Time.get_ticks_msec() / 90) if warn else -1
		var sig := [active, is_pressed(), is_hovered(), caption, icon_name, size, blink].hash()
		if sig != _sig:
			_sig = sig
			queue_redraw()

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		var down := is_pressed()
		if active:
			draw_rect(r, Color(1.0, 0.72, 0.2, 0.07))
			draw_rect(Rect2(Vector2(6, 0), Vector2(size.x - 12, 3)), UiKit.AMBER)
		elif down:
			draw_rect(r, Color(1.0, 0.72, 0.2, 0.14))
		elif is_hovered():
			draw_rect(r, Color(1, 1, 1, 0.04))
		var col := UiKit.AMBER if active else (UiKit.INK if down or is_hovered() else UiKit.DIM)
		UiKit.draw_icon(self, icon_name, Vector2(size.x * 0.5, 20), 18.0, col)
		UiKit.draw_centered(self, UiKit.label_font(), caption, Vector2(size.x * 0.5, size.y - 13), 12, col)
		if warn:
			# The same no-power mark the buildings wear, small, at the corner.
			var t := Time.get_ticks_msec() / 1000.0
			var k := 0.55 + 0.45 * sin(t * 6.0)
			var c := Vector2(size.x * 0.5 + 20.0, 13.0)
			draw_circle(c, 10.0, Color(0.32, 0.06, 0.04, 0.92), true, -1.0, true)
			draw_arc(c, 10.0, 0.0, TAU, 24, Color(UiKit.RED, 0.5 + 0.5 * k), 1.6, true)
			UiKit.draw_icon(self, "bolt", c, 13.0, Color(1.0, 0.82, 0.3, 0.5 + 0.5 * k))
			draw_line(c + Vector2(-6, 6), c + Vector2(6, -6), Color(1.0, 0.4, 0.35, 0.95), 1.8, true)

var battle: Battle
var box_on: bool = false
var box_from: Vector2
var box_to: Vector2

var _area: Control
var _bar: Control                     ## The row of figure pills along the top.
var _pills: Dictionary = {}           ## "funds", "power", "units", "time" -> its PanelContainer
var _pill_drawn: Dictionary = {}      ## key -> how lit it was last drawn
var _tick_seen: int = -1              ## The world step the top figures were last worked out for.
var _ui_key: int = 0                  ## What the command tiles were last filled from.
var _power_dark: bool = false         ## Short of power, or a building of yours is off (worked out each step).
var _site_waiting: bool = false       ## A building site of yours is waiting for power.
var _units_full: bool = false         ## At the unit limit (each step).
var _energy_red: bool = false
var _money_pop_drawn: bool = true
var _pill_event: Dictionary = {}      ## key -> [colour, start time, seconds]: a short flash for something that happened
var _money: Label
var _income: Label
var _pay_meter: Meter
var _energy: Label
var _units: Label
var _clock: Label
var _feed: VBoxContainer
var _toasts: VBoxContainer
var _hint: Label
var _hint_panel: PanelContainer
var _hint_last: String = "-"
var _info: Label
var _info_title: Label
var _info_side: Label
var _info_meter: Meter
var _info_panel: PanelContainer
var _info_until: float = 0.0
var _tabs: Array[Button] = []
var _slots: Array[CardButton] = []
var _tab: int = TAB_BUILD
var _place_bar: Control
var _place_why: Label
var _place_ok: Button
var _minimap: Minimap
var _alert_btn: Button
var _alert_pos: Vector3
var _alert_until: float = 0.0
var _floats: Array[Dictionary] = []
var _overlay: Control
var _shown_money: float = 0.0
var _money_pop: float = 0.0
var _time: float = 0.0
var _card: Control
var _top_slots: HBoxContainer
var _low_slots: HBoxContainer
var _card_rule: ColorRect
var _card_closed: bool = false  ## Folded down to just its tabs (tap the open tab).
var _left: Control
var _group_btns: Array[CardButton] = []
var _intel_scroll: ScrollContainer
var _box_btn: CardButton
var _intel: Control
var _intel_panel: PanelContainer
var _intel_list: VBoxContainer
var _intel_next: float = 0.0
var _intel_last: Array = []
var _res_page: int = 0                ## The research page on show.
var _pick_btns: Array[CardButton] = []  ## ALL, INF, VEH over the minimap.
var _radio: PanelContainer
var _radio_bar: ColorRect
var _radio_face: Portrait
var _radio_name: Label
var _radio_text: Label
var _radio_queue: Array = []          ## [speaker, text] still to show.
var _radio_until: float = 0.0
var _radio_typed: float = -1.0        ## When the line on show began typing, or -1.
var _radio_closing: bool = false
var _radio_hidden: bool = false       ## Put out of the way by the coach, to come back.
const RADIO_CPS := 48.0               ## Characters a second the radio types.
var _obj_panel: PanelContainer
var _obj_list: VBoxContainer
var _obj_sig: String = ""
var _ctx: Control                     ## The open building menu, or null.
var _ctx_panel: PanelContainer
var _ctx_b: int = -1
var _intel_btn: Control
var _intel_div: Control
var _intel_dot: Control               ## On INTEL: something new has been learned since it was last opened.
var _intel_close: Control
var _res_btn: Control                  ## RESEARCH, beside INTEL: opens the research screen.
var _res_div: Control
var _res: Control                      ## The research screen while open.
var _res_tabs: Array[Control] = []
var _res_grid: GridContainer
var _res_detail: VBoxContainer
var _res_action: VBoxContainer
var _res_status: Label
var _res_group: int = 0
var _res_pick: int = -1
var _res_paused := false               ## The screen paused the battle (and resumes it on closing).
var _res_tick := 0.0
var _res_seen: int = 0                 ## _res_sig() when the research screen was last drawn.
var _figs: Control                     ## The figures screen (a pill's page) while open.
var _figs_key: String = "funds"        ## Its page: funds, power, units or time.
var _figs_paused := false              ## The screen paused the battle (and resumes it on closing).
var _figs_tabs: Dictionary = {}        ## Page key -> its Tab.
var _figs_title: Label
var _figs_status: Label
var _figs_list: VBoxContainer          ## The page's tiles, left.
var _figs_detail: VBoxContainer        ## The page in words and figures, right.
var _figs_action: VBoxContainer        ## Its one action, pinned at the foot.
var _pill_press: String = ""           ## The pill held down, lit until let go.
var _time_div: Control
var _intel_known: Dictionary = {}     ## What the player has been shown (keys of facts).
var _intel_scan_t: float = 0.0
var _pause_btn: Control
var _pick_strip: Control              ## The plate over the minimap: ALL | INF | VEH, or HOME | ALL | IDLE with no vehicles.
var _pick_divs: Array[Control] = []   ## The rule before each button of the strip after the first.
var _pick_order: Array[CardButton] = []  ## The strip's buttons as they stand: HOME, ALL, INF, VEH, IDLE.
var _home_btn: CardButton             ## Camera to the High Command (shown where there are no vehicles).
var _idle_btn: CardButton             ## Select every idle unit (shown where there are no vehicles).
var _picks_veh: int = -1              ## Whether the strip was last laid out for a side with vehicles (-1: not yet).
var _rail: Control                    ## The I, II, III, BOX plate.
var _rail_divs: Array[Control] = []   ## The rules after I, II and III.
# Training: the coach, and the lean interface that grows as it teaches.
const TAB_KEYS: Array[String] = ["tab_build", "tab_inf", "tab_veh", "tab_res", "card"]
var _coach: Coach
var _coach_seq: int = -1              ## The instruction last set up.
var _coach_from: float = 0.0          ## When it appeared ("next" taps count a moment later).
var _coach_k: int = -2                ## Which of its targets was pointed at last.
var _coach_pick: int = -1             ## The unit a "unit:" or "foe:" target follows...
var _coach_pick_gen: int = -1         ## ...while it is the same unit.
var _coach_helped: bool = false       ## The help for this instruction has been given.
var _lean_sig: String = ""
var _lean_on: Dictionary = {}         ## key -> on show, as last applied.
var _bursts: Array = []               ## [control, start time]: a piece just brought in.
var _shouts: Array = []               ## [unit, gen, kind, start time]: an enemy calling out (0 fall back, 1 last stand).


func setup(b: Battle) -> void:
	battle = b
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pad := _safe_margins()
	margin.add_theme_constant_override("margin_left", int(pad.x))
	margin.add_theme_constant_override("margin_top", int(pad.y))
	margin.add_theme_constant_override("margin_right", int(pad.z))
	margin.add_theme_constant_override("margin_bottom", int(pad.w))
	add_child(margin)
	_area = Control.new()
	_area.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(_area)
	_build_top()
	_build_left()
	_build_card()
	_build_place_bar()
	_build_mission()
	_shown_money = float(battle.world.s_money[battle.side])
	_intel_known = _intel_keys()
	if battle.world.mission != null:
		_coach = Coach.new()
		add_child(_coach)
		_coach.next_pressed.connect(coach_continue)
		_coach.skip_pressed.connect(func() -> void:
			if battle.world.mission != null:
				battle.world.mission.note("coach_skip")
				battle.sfx.play("click"))
		_coach.blocked.connect(func() -> void:
			battle.sfx.play("error", -14.0)
			UiKit.buzz(12))
		_apply_lean()
	_fill()


func _safe_margins() -> Vector4:
	var base := 14.0
	var out := Vector4(base, base, base, base)
	if OS.has_feature("mobile"):
		var win := Vector2(DisplayServer.window_get_size())
		var safe := DisplayServer.get_display_safe_area()
		var k := get_viewport_rect().size.x / maxf(win.x, 1.0)
		out.x += maxf(0.0, safe.position.x) * k
		out.y += maxf(0.0, safe.position.y) * k
		out.z += maxf(0.0, win.x - safe.end.x) * k
		out.w += maxf(0.0, win.y - safe.end.y) * k
	return out


func _margin(child: Control, l: int, t: int, r: int, b: int) -> MarginContainer:
	var m := MarginContainer.new()
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.add_theme_constant_override("margin_left", l)
	m.add_theme_constant_override("margin_top", t)
	m.add_theme_constant_override("margin_right", r)
	m.add_theme_constant_override("margin_bottom", b)
	if child != null:
		m.add_child(child)
	return m


## A thin upright rule between buttons; strong, between groups of them.
func _divider(h: float = 26.0, strong: bool = false) -> ColorRect:
	var d := ColorRect.new()
	d.color = Color(1, 1, 1, 0.22) if strong else Color(1, 1, 1, 0.1)
	d.custom_minimum_size = Vector2(2 if strong else 1, h)
	d.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	d.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return d


## One plate holding a row (or column) of buttons split by hairlines, so a
## group of shortcuts reads as one control instead of a pile of tiles.
func _strip(vertical: bool) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UiKit.padded(UiKit.flat(UiKit.PANEL, UiKit.LINE, 8), 0, 0, 0, 0))
	p.draw.connect(func() -> void: UiKit.sheen(p, Rect2(Vector2.ZERO, p.size), 0.6))
	var box: BoxContainer = VBoxContainer.new() if vertical else HBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	p.add_child(box)
	return p


func _hdivider(w: float) -> ColorRect:
	var d := ColorRect.new()
	d.color = Color(1, 1, 1, 0.1)
	d.custom_minimum_size = Vector2(w, 1)
	d.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	d.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return d


## One figure in the top bar: an icon, a short caption, then the value
## (added by the caller to the column returned).
func _stat(parent: Control, icon: String, icon_col: Color, caption: String) -> VBoxContainer:
	var ic := Icon.new(icon, icon_col, 19)
	ic.size_flags_vertical = Control.SIZE_SHRINK_END
	ic.custom_minimum_size = Vector2(19, 30)
	parent.add_child(ic)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", -5)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(col)
	col.add_child(UiKit.caption(caption, 11, UiKit.MUTED))
	return col


## One figure's pill in the top row (or, plateless, inside another strip);
## returns the row its icon and figure go in. A tap opens its page on the
## figures screen.
func _pill(key: String, parent: Control = null) -> HBoxContainer:
	var p := PanelContainer.new()
	var plate := parent == null
	var bg := UiKit.flat(UiKit.PANEL, UiKit.LINE, 8) if plate else UiKit.flat(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 8, 0)
	p.add_theme_stylebox_override("panel", UiKit.padded(bg, 12, 6, 14, 6))
	p.mouse_filter = Control.MOUSE_FILTER_STOP
	var host: Control = _bar if plate else parent
	host.add_child(p)
	p.draw.connect(func() -> void:
		if plate:
			UiKit.sheen(p, Rect2(Vector2.ZERO, p.size), 0.6)
		_draw_pill_light(key, p)
		if _pill_press == key:
			p.draw_style_box(UiKit.flat(Color(1, 1, 1, 0.08), Color(1, 1, 1, 0.3), 8, 1), Rect2(Vector2.ZERO, p.size)))
	p.gui_input.connect(func(e: InputEvent) -> void:
		var mb := e as InputEventMouseButton
		if mb == null or mb.button_index != MOUSE_BUTTON_LEFT:
			return
		p.accept_event()
		if mb.pressed:
			_pill_press = key
		elif _pill_press == key:
			_pill_press = ""
			if Rect2(Vector2.ZERO, p.size).has_point(mb.position):
				open_figures(key)
		p.queue_redraw())
	if key == "funds":
		UiKit.accent(p)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(h)
	_pills[key] = p
	return h


## Lights a pill for a moment: it blinks in the colour, then settles.
func flash(key: String, col: Color, seconds: float = 1.4) -> void:
	_pill_event[key] = [col, _time, seconds]


## How a pill is lit now: [colour, strength 0..1]. A flash for something
## that just happened wins over a standing condition.
func _pill_light(key: String) -> Array:
	if _pill_event.has(key):
		var ev: Array = _pill_event[key]
		var age := _time - float(ev[1])
		var dur := float(ev[2])
		if age < dur:
			var on := 1.0 if fmod(age, 0.36) < 0.2 else 0.35
			return [ev[0], on * clampf(1.4 - age / dur, 0.0, 1.0)]
		_pill_event.erase(key)
	var wd := battle.world
	var s := battle.side
	match key:
		"power":
			# Worked out once a tick in _process.
			if _power_dark:
				return [UiKit.RED, 0.55 + 0.45 * sin(_time * 6.0)]
		"units":
			if _units_full:
				return [UiKit.AMBER, 0.6]
		"time":
			var m := wd.mission
			if m != null and m.flags.has("timer_until"):
				var left := (int(m.flags["timer_until"]) - wd.tick) / Tables.TICKS_PER_SEC
				if left > 0 and left <= 30:
					return [UiKit.AMBER, 0.5 + 0.5 * sin(_time * 7.0)]
	return [Color.TRANSPARENT, 0.0]


func _draw_pill_light(key: String, p: PanelContainer) -> void:
	var lit := _pill_light(key)
	var k: float = lit[1]
	if k <= 0.01:
		return
	var col: Color = lit[0]
	p.draw_style_box(UiKit.flat(Color(col, 0.2 * k), Color(col, 0.95 * k), 8, 2), Rect2(Vector2.ZERO, p.size))


func _build_top() -> void:
	# One slim bar for every figure: money (with the countdown to the next
	# payout), energy used of supplied, units of the limit, match time.
	# Four pills, one per figure, so each can light up on its own: power
	# blinks while something has none, units flash when one is lost, funds
	# flash on a payout or when something cannot be paid for, and time
	# pulses through the last seconds of a countdown.
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 8)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_area.add_child(bar)
	_bar = bar
	var col := _stat(_pill("funds"), "coin", UiKit.AMBER, "Funds")
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(row)
	_money = UiKit.label("0", 24, UiKit.INK, true)
	_money.add_theme_font_override("font", UiKit.num())
	_money.custom_minimum_size.x = 60
	row.add_child(_money)
	_income = UiKit.label("+0", 14, UiKit.GREEN, true)
	_income.add_theme_font_override("font", UiKit.num())
	_income.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_income.custom_minimum_size.x = 70
	row.add_child(_income)
	# The countdown to the next payout runs under the figure, clear of it.
	col.add_child(_vgap(11))
	_pay_meter = Meter.new(3.0)
	_pay_meter.color = Color(UiKit.AMBER, 0.85)
	col.add_child(_pay_meter)
	_energy = UiKit.label("0 / 0", 23, UiKit.INK, true)
	_energy.add_theme_font_override("font", UiKit.num())
	_energy.custom_minimum_size.x = 50
	_stat(_pill("power"), "bolt", UiKit.CYAN, "Power").add_child(_energy)
	_units = UiKit.label("0", 22, UiKit.INK, true)
	_units.add_theme_font_override("font", UiKit.num())
	_units.custom_minimum_size.x = 52
	_stat(_pill("units"), "unit", UiKit.DIM, "Units").add_child(_units)

	# RESEARCH, INTEL, the battle clock and pause share one strip in the
	# top-right corner: the time sits by the pause it goes with.
	var strip := _strip(false)
	strip.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	strip.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_area.add_child(strip)
	var sh: BoxContainer = strip.get_child(0)
	var res_btn := UiKit.IconButton.new("flask", "RESEARCH", Vector2(150, 52))
	res_btn.inline = true
	res_btn.cap_size = 16
	res_btn.bare = true
	res_btn.pressed.connect(_toggle_research)
	res_btn.draw.connect(func() -> void:
		# The project under way, as a thin bar along the foot.
		var wd := battle.world
		for r in Tables.RESEARCH.size():
			if wd.s_research[battle.side][r] == 1:
				var k := clampf(battle.progress_of(100 + r), 0.0, 1.0)
				res_btn.draw_rect(Rect2(Vector2(10, res_btn.size.y - 4), Vector2((res_btn.size.x - 20) * k, 3)), UiKit.CYAN)
				break)
	sh.add_child(res_btn)
	_res_btn = res_btn
	_res_div = _divider(30)
	sh.add_child(_res_div)
	var intel_btn := UiKit.IconButton.new("eye", "INTEL", Vector2(118, 52))
	intel_btn.inline = true
	intel_btn.cap_size = 16
	intel_btn.bare = true
	intel_btn.pressed.connect(_toggle_intel)
	sh.add_child(intel_btn)
	_intel_btn = intel_btn
	_intel_dot = Control.new()
	_intel_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_intel_dot.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_intel_dot.position = Vector2(-22, 8)
	_intel_dot.size = Vector2(14, 14)
	_intel_dot.visible = false
	_intel_dot.draw.connect(func() -> void:
		var k := 0.5 + 0.5 * sin(_time * 5.0)
		var c := _intel_dot.size * 0.5
		_intel_dot.draw_circle(c, 5.0 + 3.0 * k, Color(UiKit.RED, 0.25 * (1.0 - k)), true, -1.0, true)
		_intel_dot.draw_circle(c, 5.0, Color(0.0, 0.0, 0.0, 0.5), true, -1.0, true)
		_intel_dot.draw_circle(c, 4.0, UiKit.RED, true, -1.0, true))
	intel_btn.add_child(_intel_dot)
	_intel_div = _divider(30)
	sh.add_child(_intel_div)
	_clock = UiKit.label("0:00", 21, UiKit.DIM, true)
	_clock.add_theme_font_override("font", UiKit.num())
	_clock.custom_minimum_size.x = 40
	_stat(_pill("time", sh), "clock", UiKit.DIM, "Time").add_child(_clock)
	_time_div = _divider(30)
	sh.add_child(_time_div)
	var pause := UiKit.IconButton.new("pause", "", Vector2(58, 52))
	pause.bare = true
	pause.pressed.connect(_show_pause)
	sh.add_child(pause)
	_pause_btn = pause

	# What to do next, under the figures: a small objective line.
	_hint_panel = PanelContainer.new()
	_hint_panel.add_theme_stylebox_override("panel", UiKit.padded(UiKit.flat(Color(0.03, 0.04, 0.045, 0.8), Color(0, 0, 0, 0), 6), 10, 5, 12, 5))
	_hint_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var hh := HBoxContainer.new()
	hh.add_theme_constant_override("separation", 9)
	hh.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint_panel.add_child(hh)
	hh.add_child(Icon.new("diamond", UiKit.AMBER, 11))
	_hint = UiKit.label("", 16, UiKit.INK)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hh.add_child(_hint)
	_area.add_child(_hint_panel)

	# Alerts and short messages, top centre.
	_feed = VBoxContainer.new()
	_feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_feed.add_theme_constant_override("separation", 6)
	_feed.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_feed.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_feed.offset_left = -230
	_feed.offset_right = 230
	_feed.offset_top = 64
	_area.add_child(_feed)
	var alert := UiKit.IconButton.new("alert", "UNDER ATTACK  ·  TAP TO VIEW", Vector2(330, 52))
	alert.inline = true
	alert.cap_size = 16
	alert.tint = Color(1, 0.86, 0.8)
	alert.fill_col = Color(0.4, 0.07, 0.05, 0.95)
	alert.edge_col = Color(UiKit.RED, 0.9)
	alert.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	alert.visible = false
	alert.pressed.connect(func() -> void:
		battle.rig.jump_to(_alert_pos)
		_alert_btn.visible = false)
	_feed.add_child(alert)
	_alert_btn = alert
	_toasts = VBoxContainer.new()
	_toasts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toasts.add_theme_constant_override("separation", 4)
	_feed.add_child(_toasts)


func _build_left() -> void:
	_left = VBoxContainer.new()
	_left.add_theme_constant_override("separation", 6)
	_left.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_left.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_area.add_child(_left)
	# Over the minimap, exactly as wide as it and never wider: select ALL,
	# every INFantry or every VEHicle. Where the side has no vehicles (and
	# can have none) INF and VEH would both mean ALL, so the strip is HOME
	# (the camera to the High Command), ALL and IDLE (every unit standing
	# with no orders) instead. Three buttons show at a time.
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_left.add_child(top)
	var tstrip := _strip(false)
	tstrip.custom_minimum_size.x = MAP_SIDE
	tstrip.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	tstrip.clip_contents = true
	top.add_child(tstrip)
	_pick_strip = tstrip
	var tbox: BoxContainer = tstrip.get_child(0)
	var picks: Array = [["@base", "HOME", -2], ["@army", "ALL", -1], ["@inf", "INF", Tables.KIND_INF], ["@veh", "VEH", Tables.KIND_VEH], ["@idle", "IDLE", -3]]
	for k in picks.size():
		var pk: Array = picks[k]
		if k > 0:
			var pd := _divider(30)
			tbox.add_child(pd)
			_pick_divs.append(pd)
		var pb := _strip_button(pk[0], pk[1])
		# A third of the map each, less the rules between: three fill it.
		pb.custom_minimum_size = Vector2(floorf((MAP_SIDE - 4.0) / 3.0), 58)
		pb.accent = UiKit.GREEN
		var kind: int = pk[2]
		if kind == -2:
			pb.pressed.connect(func() -> void:
				battle.sfx.play("click")
				battle.jump_base())
			_home_btn = pb
		elif kind == -3:
			pb.pressed.connect(func() -> void: battle.select_idle())
			_idle_btn = pb
		else:
			pb.pressed.connect(func() -> void: battle.select_kind(kind))
			_pick_btns.append(pb)
		tbox.add_child(pb)
		_pick_order.append(pb)
	# The minimap, with the control groups I, II, III and the box-select
	# toggle on a rail along its right side.
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_left.add_child(row)
	_minimap = Minimap.new()
	_minimap.custom_minimum_size = Vector2(MAP_SIDE, MAP_SIDE)
	_minimap.setup(battle)
	row.add_child(_minimap)
	var rrail := _strip(true)
	row.add_child(rrail)
	_rail = rrail
	var rcol: BoxContainer = rrail.get_child(0)
	for g in 3:
		if g > 0:
			var rd := _hdivider(50)
			rcol.add_child(rd)
			_rail_divs.append(rd)
		var gb := _strip_button(["I", "II", "III"][g], "")
		gb.custom_minimum_size = Vector2(74, 50)
		gb.size_flags_vertical = Control.SIZE_EXPAND_FILL
		gb.accent = UiKit.DIM
		gb.pressed.connect(func() -> void:
			if not gb.was_held():
				battle.recall_group(g))
		gb.held.connect(func() -> void: battle.assign_group(g))
		rcol.add_child(gb)
		_group_btns.append(gb)
	var bd := _hdivider(50)
	rcol.add_child(bd)
	_rail_divs.append(bd)
	_box_btn = _strip_button("@box", "BOX")
	_box_btn.custom_minimum_size = Vector2(74, 50)
	_box_btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_box_btn.pressed.connect(func() -> void:
		battle.box_mode = not battle.box_mode
		battle.sfx.play("click")
		if battle.box_mode:
			battle.note_ui("box_on")
		if battle.box_mode:
			toast("Drag a box around the units you want", UiKit.GREEN))
	rcol.add_child(_box_btn)


func _strip_button(glyph: String, title: String) -> CardButton:
	var b := CardButton.new()
	b.custom_minimum_size = Vector2(66, 58)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.compact = true
	b.bare = true
	b.glyph = glyph
	b.title = title
	return b


func _build_card() -> void:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	col.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	col.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	col.grow_vertical = Control.GROW_DIRECTION_BEGIN
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_area.add_child(col)
	_card = col
	# What is selected or being looked at: a name, health, a few figures.
	_info_panel = PanelContainer.new()
	_info_panel.add_theme_stylebox_override("panel", UiKit.flat(UiKit.PANEL, UiKit.LINE, 8))
	_info_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var iv := VBoxContainer.new()
	iv.add_theme_constant_override("separation", 3)
	iv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_info_panel.add_child(_margin(iv, 6, 0, 6, 0))
	var head := HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	iv.add_child(head)
	_info_title = UiKit.label("", 18, UiKit.INK, true)
	_info_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_info_title)
	_info_side = UiKit.label("", 15, UiKit.DIM, true)
	_info_side.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_info_side)
	_info_meter = Meter.new(4.0)
	iv.add_child(_info_meter)
	_info = UiKit.label("", 16, UiKit.DIM)
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	iv.add_child(_info)
	col.add_child(_info_panel)
	_info_panel.modulate.a = 0.0

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiKit.padded(UiKit.flat(UiKit.PANEL, UiKit.LINE, 8), 6, 4, 6, 6))
	col.add_child(panel)
	UiKit.accent(panel)
	# Tabs sit along the bottom edge, where the thumb rests, and never move.
	# Slots 0-4 are the row just above them; slots 5-9 a second row on top
	# that only appears when the open tab needs it.
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", GAP)
	panel.add_child(v)
	_top_slots = HBoxContainer.new()
	_top_slots.add_theme_constant_override("separation", GAP)
	var low := HBoxContainer.new()
	low.add_theme_constant_override("separation", GAP)
	_low_slots = low
	v.add_child(_top_slots)
	v.add_child(low)
	for i in 10:
		var s := CardButton.new()
		s.custom_minimum_size = Vector2(SLOT, SLOT)
		s.pressed.connect(_slot_pressed.bind(i))
		s.held.connect(_slot_held.bind(i))
		(low if i < 5 else _top_slots).add_child(s)
		_slots.append(s)
	var rule := ColorRect.new()
	rule.color = Color(1, 1, 1, 0.08)
	rule.custom_minimum_size = Vector2(0, 1)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(rule)
	_card_rule = rule
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 0)
	v.add_child(tabs)
	for t in TAB_NAMES.size():
		var tb := Tab.new(TAB_NAMES[t], TAB_ICONS[t])
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tb.pressed.connect(_set_tab.bind(t))
		tabs.add_child(tb)
		_tabs.append(tb)


func _build_place_bar() -> void:
	var v := VBoxContainer.new()
	# Placed by _place_layout() each frame it shows: between the left-hand
	# controls and the command card, or above the card on a narrow screen.
	v.set_anchors_preset(Control.PRESET_TOP_LEFT)
	v.add_theme_constant_override("separation", 8)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_area.add_child(v)
	_place_bar = v
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UiKit.padded(UiKit.flat(Color(0.04, 0.05, 0.055, 0.88), Color(0, 0, 0, 0), 6), 14, 4, 14, 5))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_place_why = UiKit.label("", 16)
	_place_why.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	p.add_child(_place_why)
	v.add_child(p)
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_theme_constant_override("separation", 10)
	v.add_child(h)
	var no := UiKit.secondary("CANCEL", 20, Vector2(140, 64))
	no.add_theme_color_override("font_color", Color(1.0, 0.62, 0.55))
	no.pressed.connect(func() -> void: battle.cancel_place())
	h.add_child(no)
	_place_ok = UiKit.primary("BUILD HERE", 20, Vector2(190, 64))
	_place_ok.pressed.connect(func() -> void: battle.confirm_place())
	h.add_child(_place_ok)
	v.visible = false


## CANCEL / BUILD HERE: centred in the free strip between the left-hand
## controls and the command card; where that strip is too narrow (a 16:9
## screen with the phone's larger interface) it sits just above the card
## instead of covering its tabs.
func _place_layout() -> void:
	var bar := _place_bar
	var sz := bar.get_combined_minimum_size()
	bar.size = sz
	var left_r := _left.position.x + _left.size.x + 12.0
	var card_l := _card.position.x - 12.0
	if card_l - left_r >= sz.x:
		bar.position = Vector2(left_r + (card_l - left_r - sz.x) * 0.5, _area.size.y - sz.y)
		return
	# The top of the card as drawn: the highest tile showing, or the tabs
	# when the card is folded.
	var grid_top := 1e9
	for sl in _slots:
		if sl.is_visible_in_tree() and not sl._empty():
			grid_top = minf(grid_top, sl.global_position.y - _area.global_position.y)
	if grid_top >= 1e9:
		grid_top = _tabs[0].global_position.y - _area.global_position.y if not _tabs.is_empty() else _card.position.y
	var x := clampf(_card.position.x + (_card.size.x - sz.x) * 0.5, 0.0, _area.size.x - sz.x)
	bar.position = Vector2(x, grid_top - sz.y - 10.0)


# --- Command card ------------------------------------------------------------

func selection_changed() -> void:
	var has := not battle.sel_units.is_empty() or battle.sel_bld >= 0 or battle.sel_ruin >= 0
	if has:
		_tab = TAB_SEL
		# A tap on a building does its job: the High Command opens the build
		# list, a barracks or factory its training, the lab its research.
		# Moving and selling are on a long hold, so they never clutter this.
		var b := battle.sel_bld
		if b >= 0 and battle.world.b_done[b] != 0 and battle.world.b_side[b] == battle.side:
			match battle.world.b_type[b]:
				Tables.B_HQ:
					if _tab_shown(TAB_BUILD):
						_tab = TAB_BUILD
				Tables.B_BARRACKS:
					_tab = TAB_INF
				Tables.B_WORKS:
					_tab = TAB_VEH
				Tables.B_LAB:
					if _research_shown():
						_open_research.call_deferred()
		_card_closed = false
	elif _tab == TAB_SEL:
		_tab = TAB_BUILD if _tab_shown(TAB_BUILD) else TAB_INF
	_fill()
	var wd := battle.world
	if battle.sel_units.size() == 1:
		var i := battle.sel_units[0]
		var cls := wd.u_cls[i]
		var wp: Dictionary = Tables.WEAPONS[wd.uc_weapon[cls]]
		_show_info("%s\nArmour %d  ·  Sight %d  ·  Range %d\n%s: %d vs infantry, %d vs armour" % [
			Parties.unit_name(battle.party, cls).to_upper(), wd.unit_armour(i), wd.unit_sight(i), wd.unit_range(i),
			wp["name"], int(wp["soft"]), int(wp["hard"])], 6.0, float(wd.u_hp[i]) / float(wd.uc_hp[cls]), "%d / %d" % [wd.u_hp[i], wd.uc_hp[cls]])
	elif battle.sel_units.size() > 1:
		var g := battle.selection_group()
		_show_info("%s%d UNITS SELECTED\nTap ground to move  ·  Hold I, II, III to save" % [
			("GROUP %s  ·  " % ["I", "II", "III"][g]) if g >= 0 else "", battle.sel_units.size()], 4.0)
	elif battle.sel_bld >= 0:
		_show_bld_status(battle.sel_bld)
	elif battle.sel_ruin >= 0:
		_show_ruin(battle.sel_ruin)


func _show_ruin(id: int) -> void:
	var wd := battle.world
	var k := wd.ruin_index(id)
	if k < 0:
		return
	var type := int(wd.ruins[k]["type"])
	var left := maxi(0, (int(wd.ruins[k]["until"]) - wd.tick) / Tables.TICKS_PER_SEC)
	_show_info("RUINED %s\nRebuild it here for %d%% of the price; it goes up a third of the way along. The ruin clears in %d s." % [
		String(Tables.BUILDINGS[type]["name"]).to_upper(), Tables.RESTORE_PCT, left], 6.0, -1.0, "COST %d" % wd.restore_cost(k))


func _set_tab(t: int) -> void:
	# The open tab, tapped again, folds the card down to its tabs and clears
	# the view; any tab opens it again.
	if t == _tab and not _card_closed:
		_card_closed = true
		battle.sfx.play("click")
		_fill()
		return
	if t == TAB_SEL and battle.sel_units.is_empty() and battle.sel_bld < 0 and battle.sel_ruin < 0:
		toast("Nothing selected. Tap a unit, or hold and drag.", UiKit.DIM)
		return
	if t == TAB_BUILD:
		battle.note_ui("tab_build")
	_card_closed = false
	_tab = t
	battle.sfx.play("click")
	_fill()


## The slot for the k-th of n items so they read top row first: with more
## than five, the first five fill the upper row (slots 5-9) and the rest the
## lower (0-4); with five or fewer they all sit in the lower row.
func _reading_slot(k: int, n: int) -> int:
	if n <= 5:
		return k
	return 5 + k if k < 5 else k - 5


func _clear(s: CardButton) -> void:
	s.icon = null
	s.title = ""
	s.glyph = ""
	s.number = 0
	s.cost = -1
	s.badge = 0
	s.progress = -1.0
	s.locked = false
	s.done = false
	s.count_text = ""
	s.count_full = false
	s.affordable = true
	s.active = false
	s.style = 0
	s.numeric = false
	s.custom_minimum_size.y = SLOT
	s.accent = UiKit.AMBER
	s.set_meta("act", [])
	s.disabled = true


func _use(i: int, act: Array) -> CardButton:
	var s := _slots[i]
	s.set_meta("act", act)
	s.disabled = false
	return s


func _unit_slot(i: int, cls: int) -> void:
	var s := _use(i, ["train", cls])
	s.title = Tables.UNITS[cls]["short"]
	s.cost = battle.world.price_unit(battle.side, cls)


## Shows which building a production tab queues at; tap to step to the next.
func _focus_slot(type: int) -> void:
	var b := battle.focus_building(type)
	if b < 0:
		return
	var s := _use(4, ["cycle", type])
	s.glyph = "@cycle"
	s.number = battle.building_number(b)
	s.title = "QUEUE %d/%d" % [battle.world.b_queue[b].size(), Tables.QUEUE_CAP]
	s.accent = UiKit.CYAN


func _fill() -> void:
	var wd := battle.world
	for s in _slots:
		_clear(s)
	# A tab this operation does not offer is never left open.
	if _tab != TAB_SEL and not _tab_shown(_tab):
		_tab = TAB_SEL
		for t in [TAB_BUILD, TAB_INF, TAB_VEH, TAB_RES]:
			if _tab_shown(t):
				_tab = t
				break
	for t in _tabs.size():
		(_tabs[t] as Tab).active = t == _tab
	match _tab:
		TAB_BUILD:
			# In the order a commander builds them, read like a page: the top
			# row left to right, then the row under it. What this operation
			# does not offer is left out altogether.
			var list: Array[int] = []
			for type in Tables.BUILD_ORDER:
				if _offered(type):
					list.append(type)
			for k in list.size():
				var type := list[k]
				var s := _use(_reading_slot(k, list.size()), ["build", type])
				s.title = Tables.BUILDINGS[type]["short"]
				s.cost = wd.price_building(battle.side, type)
		TAB_INF:
			var k := 0
			for cls in INF:
				if wd.unit_allowed(battle.side, cls):
					_unit_slot(k, cls)
					k += 1
			_focus_slot(Tables.B_BARRACKS)
		TAB_VEH:
			var k := 0
			for cls in VEH:
				if wd.unit_allowed(battle.side, cls):
					_unit_slot(k, cls)
					k += 1
			_focus_slot(Tables.B_WORKS)
		TAB_RES:
			_fill_research()
		TAB_SEL:
			_fill_selection()
	if _res_btn != null:
		_res_btn.visible = _research_shown()
		_res_div.visible = _res_btn.visible
	# Money that nothing can be bought with (a strike with no base) is not shown.
	(_pills["funds"] as Control).visible = shown("funds") and money_matters()
	(_pills["power"] as Control).visible = shown("power") and power_matters()
	var any_tab := false
	for t in _tabs.size():
		_tabs[t].visible = _tab_shown(t)
		if t != TAB_SEL and _tabs[t].visible:
			any_tab = true
	# With nothing to build or train (a strike with no base), the card only
	# appears while something is selected.
	var has_sel := not battle.sel_units.is_empty() or battle.sel_bld >= 0 or battle.sel_ruin >= 0
	_card.visible = (any_tab or has_sel) and shown("card")
	var upper := false
	for i in range(5, 10):
		if not _slots[i].get_meta("act").is_empty():
			upper = true
	_top_slots.visible = upper and not _card_closed
	_low_slots.visible = not _card_closed
	_card_rule.visible = not _card_closed
	if _card_closed:
		for t in _tabs.size():
			(_tabs[t] as Tab).active = false
	_refresh()


## Whether a tab has anything in this operation: no BUILD tab when nothing
## may be built, no ARMOUR tab without a factory, and so on.
func _tab_shown(t: int) -> bool:
	var wd := battle.world
	var s := battle.side
	if not shown(TAB_KEYS[t]):
		return false
	match t:
		TAB_BUILD:
			for type in Tables.BUILD_ORDER:
				if _offered(type):
					return true
			return false
		TAB_INF:
			return wd.building_allowed(s, Tables.B_BARRACKS) or wd.count_buildings(s, Tables.B_BARRACKS, true) > 0
		TAB_VEH:
			return wd.building_allowed(s, Tables.B_WORKS) or wd.count_buildings(s, Tables.B_WORKS, true) > 0
		TAB_RES:
			# Research has its own screen, opened from RESEARCH beside INTEL.
			return false
	return true


## Whether there is research to show: a Research Lab may be built or stands,
## and at least one project is offered in this operation.
## Whether a building is offered in this battle: allowed, and so is what
## it needs first (or one of those already stands). An Anti-Tank Gun is not
## shown where no Armour Factory can ever be had.
func _offered(type: int) -> bool:
	var wd := battle.world
	var s := battle.side
	if not wd.building_allowed(s, type):
		return false
	var t := wd.bc_needs[type]
	for k in 4:
		if t < 0:
			break
		if not wd.building_allowed(s, t) and wd.count_buildings(s, t, true) == 0:
			return false
		t = wd.bc_needs[t]
	return true


## Whether power means anything in this battle: the side has a building,
## or may build one. A strike with no base shows no power figure.
func power_matters() -> bool:
	var wd := battle.world
	for b in wd.b_top:
		if wd.b_hp[b] > 0 and wd.b_side[b] == battle.side:
			return true
	return _tab_shown(TAB_BUILD)


## Whether this battle has anything to spend money on: something to build,
## train or research. A strike with no base has not, and shows no funds.
func money_matters() -> bool:
	return _tab_shown(TAB_BUILD) or _tab_shown(TAB_INF) or _tab_shown(TAB_VEH) or _research_shown()


func _research_shown() -> bool:
	var wd := battle.world
	var s := battle.side
	if not shown("tab_res"):
		return false
	if not wd.building_allowed(s, Tables.B_LAB) and wd.count_buildings(s, Tables.B_LAB, true) == 0:
		return false
	for r in Tables.RESEARCH.size():
		if wd.research_allowed(s, r):
			return true
	return false


## For a hardware upgrade: what it re-equips now (which is what makes it
## dearer) and what it adds to the price of new ones afterwards.
func _upgrade_note(r: int) -> String:
	var wd := battle.world
	var scales := String(Tables.RESEARCH[r].get("scales", ""))
	if scales == "" or wd.s_research[battle.side][r] == 2:
		return ""
	var n := wd.upgrade_reach(battle.side, r)
	if scales == "wall":
		return "\nRe-armours your %d wall section%s (+%d each to this price). New sections then cost %d more." % [
			n, "" if n == 1 else "s", Tables.WALL_SURCHARGE / 2, Tables.WALL_SURCHARGE]
	var what: String = {"inf": "infantry", "veh": "vehicles", "arty": "rocket artillery"}.get(scales, "units")
	return "\nRe-equips your %d %s now (half their surcharge each, added to this price). New ones then cost %d%% more." % [
		n, what, Tables.UPGRADE_SURCHARGE_PCT]


## Research as pages: the pages along the upper row, the chosen page's items
## along the lower row in the order their chains run. Done items stay, with
## a tick, so the list always reads the same.
func _fill_research() -> void:
	var wd := battle.world
	var side := battle.side
	var pages: Array[int] = []
	for g in Tables.RESEARCH_GROUPS.size():
		for r in Tables.RESEARCH.size():
			if int(Tables.RESEARCH[r]["group"]) == g and wd.research_allowed(side, r):
				pages.append(g)
				break
	if pages.is_empty():
		return
	if not pages.has(_res_page):
		_res_page = pages[0]
	if pages.size() > 1:
		for k in pages.size():
			var g := pages[k]
			var ps := _use(5 + k, ["res_page", g])
			ps.glyph = String(Tables.RESEARCH_GROUPS[g]["icon"])
			ps.title = String(Tables.RESEARCH_GROUPS[g]["name"])
			ps.style = 1
			ps.accent = UiKit.STEEL
			ps.custom_minimum_size.y = 66.0
	var k2 := 0
	for r in Tables.RESEARCH.size():
		if int(Tables.RESEARCH[r]["group"]) != _res_page or not wd.research_allowed(side, r):
			continue
		var it := _use(k2, ["research", r])
		it.title = Tables.RESEARCH[r]["name"]
		it.cost = wd.research_cost(side, r)
		it.glyph = String(Tables.RESEARCH_GROUPS[_res_page]["icon"])
		it.accent = UiKit.STEEL
		k2 += 1


## The selection tab. Orders keep fixed places along the bottom row, under
## the thumb: MOVE, ATTACK, STOP, DESELECT for units; SELL, DESELECT for a
## building. What the selection is made of goes on the row above (or in the
## free first slot when it is a single kind).
func _fill_selection() -> void:
	var wd := battle.world
	if not battle.sel_units.is_empty():
		# How many are selected, under the group's name when they are one
		# (filled in by _refresh, as units fall or a group is saved).
		_use(0, ["sel_count"])
		# (A training level brings these in one at a time.)
		if shown("move"):
			var move := _use(1, ["move"])
			move.glyph = "@move"
			move.title = "MOVE"
			move.accent = UiKit.GREEN
		if shown("attack"):
			var attack := _use(2, ["attack"])
			attack.glyph = "@assault"
			attack.title = "ATTACK"
			attack.accent = UiKit.AMBER
		if shown("stop"):
			var stop := _use(3, ["stop"])
			stop.glyph = "@stop"
			stop.title = "STOP"
			stop.accent = UiKit.RED
			stop.style = 1
		if shown("deselect"):
			var none := _use(4, ["deselect"])
			none.glyph = "@close"
			none.title = "DESELECT"
			none.accent = UiKit.DIM
			none.style = 1
	elif battle.sel_bld >= 0:
		var b := battle.sel_bld
		var type := wd.b_type[b]
		var s := _use(0, ["info_bld", type])
		s.title = Tables.BUILDINGS[type]["short"]
		if wd.b_done[b] != 0:
			var list: Array[int] = []
			if type == Tables.B_BARRACKS:
				list = INF
			elif type == Tables.B_WORKS:
				list = VEH
			var k := 5
			for cls in list:
				var us := _use(k, ["train_at", cls, b])
				us.title = Tables.UNITS[cls]["short"]
				us.cost = wd.price_unit(battle.side, cls)
				k += 1
		var none := _use(4, ["deselect"])
		none.glyph = "@close"
		none.title = "DESELECT"
		none.accent = UiKit.DIM
		none.style = 1
	elif battle.sel_ruin >= 0:
		var k := wd.ruin_index(battle.sel_ruin)
		if k < 0:
			return
		var type := int(wd.ruins[k]["type"])
		var s := _use(0, ["info_ruin"])
		s.title = "RUIN"
		s.icon = Icons.buildings.get(type)
		var re := _use(2, ["restore"])
		re.glyph = "@cycle"
		re.title = "REBUILD %d%%" % Tables.RESTORE_PCT
		re.cost = wd.restore_cost(k)
		re.accent = UiKit.GREEN
		var none := _use(4, ["deselect"])
		none.glyph = "@close"
		none.title = "DESELECT"
		none.accent = UiKit.DIM
		none.style = 1


## Live numbers on the buttons: prices you can afford, queues, progress.
func _refresh() -> void:
	var wd := battle.world
	var money := wd.s_money[battle.side]
	for s in _slots:
		var act: Array = s.get_meta("act")
		if act.is_empty():
			continue
		match String(act[0]):
			"build":
				var type: int = act[1]
				s.icon = Icons.buildings.get(type)
				s.locked = not wd.building_unlocked(battle.side, type)
				s.cost = wd.price_building(battle.side, type)
				s.affordable = money >= s.cost
				s.active = battle.view.ghost_type == type
				var cap := wd.building_cap(battle.side, type)
				if cap >= 0:
					var have := wd.building_count(battle.side, type)
					s.count_text = "%d/%d" % [have, cap]
					s.count_full = have >= cap
			"train":
				var cls: int = act[1]
				s.icon = Icons.units.get(cls)
				s.locked = not wd.has_building(battle.side, wd.uc_at[cls]) or not wd.unit_unlocked(battle.side, cls)
				s.cost = wd.price_unit(battle.side, cls)
				s.affordable = money >= s.cost
				s.badge = battle.queued(cls)
				s.progress = battle.progress_of(cls)
			"train_at":
				var cls: int = act[1]
				var at: int = act[2]
				s.icon = Icons.units.get(cls)
				s.locked = not wd.unit_unlocked(battle.side, cls)
				s.cost = wd.price_unit(battle.side, cls)
				s.affordable = money >= s.cost
				s.badge = battle.queued_at(at, cls)
				s.progress = battle.progress_at(at, cls)
			"research":
				var r: int = act[1]
				var needs: int = Tables.RESEARCH[r]["needs"]
				s.done = wd.s_research[battle.side][r] == 2
				if s.done:
					s.locked = false
					s.cost = -1
					s.progress = -1.0
					s.badge = 0
				else:
					s.locked = not wd.has_building(battle.side, Tables.B_LAB) or (needs >= 0 and wd.s_research[battle.side][needs] != 2)
					s.cost = wd.research_cost(battle.side, r)
					s.affordable = money >= s.cost
					s.badge = 1 if wd.s_research[battle.side][r] == 1 else 0
					s.progress = battle.progress_of(100 + r)
			"res_page":
				s.active = int(act[1]) == _res_page
			"cycle":
				var fb := battle.focus_building(act[1])
				if fb >= 0:
					s.number = battle.building_number(fb)
					s.title = "QUEUE %d/%d" % [wd.b_queue[fb].size(), Tables.QUEUE_CAP]
			"sel_count":
				var n := battle.selected_alive()
				var g := battle.selection_group()
				s.glyph = str(n)
				s.numeric = true
				s.style = 1
				s.title = ("GROUP %s" % ["I", "II", "III"][g]) if g >= 0 else ("UNIT" if n == 1 else "UNITS")
				s.accent = UiKit.AMBER if g >= 0 else UiKit.INK
			"move":
				# MOVE is the standing default; it shows as chosen unless an
				# attack is armed.
				s.style = 1 if battle.attack_armed else 2
			"attack":
				s.active = battle.attack_armed
			"info_bld":
				s.icon = Icons.buildings.get(act[1])
			"relocate":
				if battle.sel_bld >= 0 and wd.b_hp[battle.sel_bld] > 0:
					s.affordable = money >= wd.move_cost(battle.sel_bld)
			"restore":
				var k := wd.ruin_index(battle.sel_ruin)
				if k < 0:
					battle.deselect()
				else:
					s.affordable = money >= wd.restore_cost(k)


func _unit_info(cls: int) -> String:
	var u: Dictionary = Tables.UNITS[cls]
	var wp: Dictionary = Tables.WEAPONS[int(u["weapon"])]
	return "%s\n%s\nHealth %d  ·  Armour %d  ·  Range %d  ·  %d vs infantry, %d vs armour" % [
		Parties.unit_name(battle.party, cls).to_upper(), u["role"], int(u["hp"]), int(u["armour"]), int(wp["range"]), int(wp["soft"]), int(wp["hard"])]


## What a building does, for when it is being chosen from the BUILD tab.
func _bld_info(type: int) -> String:
	var b: Dictionary = Tables.BUILDINGS[type]
	var energy := "Uses %d energy" % int(b["energy"])
	if type == Tables.B_POST:
		energy = "Uses %d energy  ·  Build area %d cells  ·  Unit limit +%d" % [int(b["energy"]), Tables.POST_BUILD_RADIUS, Tables.POST_UNIT_CAP]
	if type == Tables.B_HQ:
		energy = "Supplies %d energy" % Tables.HQ_POWER
	elif type == Tables.B_POWER:
		energy = "Supplies %d energy" % Tables.PLANT_POWER
	var text := "%s\n%s\n%s  ·  Health %d" % [String(b["name"]).to_upper(), b["role"], energy, int(b["hp"])]
	if int(b["needs"]) >= 0 and not battle.world.building_unlocked(battle.side, type):
		text += "\nNeeds a %s first" % Tables.BUILDINGS[int(b["needs"])]["name"]
	return text


## How one of your own buildings is doing: health, power, what to do with it.
func _show_bld_status(b: int) -> void:
	var wd := battle.world
	var type := wd.b_type[b]
	var max_hp := wd.bc_hp[type]
	var lines: PackedStringArray = []
	if wd.b_done[b] == 0:
		lines.append("Under construction")
	elif type == Tables.B_HQ:
		lines.append("Supplies %d energy  ·  Lose it and the battle is lost" % Tables.HQ_POWER)
	elif type == Tables.B_POWER:
		lines.append("Supplies %d energy" % Tables.PLANT_POWER)
	elif int(Tables.BUILDINGS[type]["energy"]) > 0:
		lines.append("Uses %d energy  ·  %s" % [int(Tables.BUILDINGS[type]["energy"]), "Powered" if wd.b_powered[b] != 0 else "NO POWER: build a Power Plant"])
	if wd.b_done[b] != 0 and (type == Tables.B_BARRACKS or type == Tables.B_WORKS):
		lines.append("Tap the ground to set where new units gather")
	_show_info("%s\n%s" % [String(Tables.BUILDINGS[type]["name"]).to_upper(), "\n".join(lines)], 5.0,
		float(wd.b_hp[b]) / float(max_hp), "%d / %d" % [wd.b_hp[b], max_hp])


## First line is the heading, the rest the body. A health fraction and a
## figure for the right of the heading are optional.
func _show_info(text: String, seconds: float = 4.0, health: float = -1.0, side_text: String = "") -> void:
	if not shown("info"):
		return
	var nl := text.find("\n")
	_info_title.text = text if nl < 0 else text.left(nl)
	_info.text = "" if nl < 0 else text.substr(nl + 1)
	_info.visible = _info.text != ""
	_info_side.text = side_text
	_info_meter.visible = health >= 0.0
	if health >= 0.0:
		_info_meter.value = health
		_info_meter.color = UiKit.GREEN if health > 0.6 else (UiKit.AMBER if health > 0.3 else UiKit.RED)
		_info_meter.queue_redraw()
	_info_until = _time + seconds


func _slot_pressed(i: int) -> void:
	var s := _slots[i]
	if s.was_held():
		return
	var act: Array = s.get_meta("act")
	if act.is_empty():
		return
	match String(act[0]):
		"build":
			_show_info(_bld_info(act[1]), 4.0, -1.0, "COST %d" % battle.world.bc_cost[int(act[1])])
			battle.begin_place(act[1])
		"train":
			_show_info(_unit_info(act[1]) + "\nHold the button to cancel one.", 4.0, -1.0, "COST %d" % battle.world.price_unit(battle.side, int(act[1])))
			battle.train(act[1])
		"train_at":
			_show_info(_unit_info(act[1]) + "\nQueues at this building only. Hold to cancel one.", 4.0, -1.0, "COST %d" % battle.world.price_unit(battle.side, int(act[1])))
			battle.train_at(act[2], act[1])
		"research":
			var r: int = act[1]
			var rtext := Tables.research_text(r)
			var unlock := int(Tables.RESEARCH[r]["unlock"])
			if unlock >= 0:
				rtext = ("Lets you train the %s. " % Tables.UNITS[unlock]["name"]) + rtext
			var needs: int = Tables.RESEARCH[r]["needs"]
			if needs >= 0 and battle.world.s_research[battle.side][needs] != 2:
				rtext += "\nNeeds %s first." % Tables.RESEARCH[needs]["name"]
			rtext += _upgrade_note(r)
			if battle.world.s_research[battle.side][r] == 2:
				_show_info("%s\n%s" % [String(Tables.RESEARCH[r]["name"]).to_upper(), rtext], 4.0, -1.0, "RESEARCHED")
			else:
				_show_info("%s\n%s" % [String(Tables.RESEARCH[r]["name"]).to_upper(), rtext], 5.0, -1.0, "COST %d" % battle.world.research_cost(battle.side, r))
				battle.research(r)
		"res_page":
			_res_page = int(act[1])
			battle.sfx.play("click")
			_fill()
		"cycle":
			battle.cycle_focus(act[1])
			_show_info("%s QUEUE\nEach %s has its own queue of %d. Tap to switch to the next one." % [String(Tables.BUILDINGS[int(act[1])]["name"]).to_upper(), Tables.BUILDINGS[int(act[1])]["name"], Tables.QUEUE_CAP])
			_fill()
		"sel_count":
			var g := battle.selection_group()
			var n := battle.selected_alive()
			_show_info("%s%d %s SELECTED\nTap ground to move  ·  Hold I, II, III to save" % [
				("GROUP %s  ·  " % ["I", "II", "III"][g]) if g >= 0 else "", n, "UNIT" if n == 1 else "UNITS"], 4.0)
		"move":
			battle.attack_armed = false
			battle.sfx.play("click")
			battle.note_ui("move_pressed")
			_show_info("MOVE\nUnits go where you send them and only shoot back on the way. Use it to pull out of a fight.")
		"attack":
			battle.arm_attack()
			if battle.attack_armed:
				_show_info("ATTACK\nTap a spot: your units go there and take on every enemy around it, then hold it. Tap an enemy to focus on it.", 5.0)
		"stop":
			battle.stop_units()
		"deselect":
			battle.deselect()
		"sell":
			battle.sell_selected()
		"relocate":
			_show_info("MOVE BUILDING\nPick a new site. It costs half the price and goes up half built there; its queue goes with it.", 5.0)
			battle.begin_move()
		"restore":
			battle.restore_selected()
		"info_ruin":
			if battle.sel_ruin >= 0:
				_show_ruin(battle.sel_ruin)
		"info_bld":
			if battle.sel_bld >= 0:
				_show_bld_status(battle.sel_bld)


func _slot_held(i: int) -> void:
	var act: Array = _slots[i].get_meta("act")
	if act.is_empty():
		return
	match String(act[0]):
		"train":
			battle.cancel_train(act[1])
		"train_at":
			battle.cancel_at(act[2], act[1])
		"research":
			battle.cancel_research(act[1])
		"build":
			_show_info(_bld_info(act[1]), 6.0, -1.0, "COST %d" % battle.world.bc_cost[int(act[1])])


# --- Messages ----------------------------------------------------------------

func toast(text: String, color: Color = UiKit.INK) -> void:
	if text.begins_with("Not enough money") or text.begins_with("Moving it costs"):
		flash("funds", UiKit.RED, 1.2)
	if _toasts.get_child_count() > 2:
		_toasts.get_child(0).queue_free()
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UiKit.padded(UiKit.flat(Color(0.04, 0.05, 0.055, 0.9), Color(0, 0, 0, 0), 6), 8, 5, 14, 5))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(h)
	var bar := ColorRect.new()
	bar.color = color
	bar.custom_minimum_size = Vector2(3, 18)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(bar)
	h.add_child(UiKit.label(text, 16, color.lerp(UiKit.INK, 0.35)))
	_toasts.add_child(p)
	var tw := p.create_tween()
	tw.tween_interval(2.4)
	tw.tween_property(p, "modulate:a", 0.0, 0.5)
	tw.tween_callback(p.queue_free)


func alert(pos: Vector3) -> void:
	_alert_pos = pos
	_alert_btn.visible = true
	_alert_until = _time + 6.0
	_minimap.ping(pos)


func on_payout(_amount: int) -> void:
	_money_pop = 1.0
	flash("funds", UiKit.GREEN, 0.8)


func float_text(text: String, world_pos: Vector3, color: Color) -> void:
	_floats.append({"text": text, "pos": world_pos, "color": color, "t": 0.0})


func _hint_text() -> String:
	var wd := battle.world
	var s := battle.side
	if wd.mission != null:
		# Training instructions are for the coach to show.
		if wd.mission.hint() != "" or battle.view.ghost_type < 0:
			return ""
		return ("Drag across the ground to draw a wall. Two fingers move the view." if battle.view.ghost_type == Tables.B_WALL
			else "Drag the outline or tap the ground, then BUILD HERE")
	if wd.tick > 4200:
		return ""
	if battle.view.ghost_type == Tables.B_WALL:
		return "Drag across the ground to draw a wall. Two fingers move the view."
	if battle.view.ghost_type >= 0:
		return "Drag the outline or tap the ground, then BUILD HERE"
	if wd.count_buildings(s, Tables.B_POWER, true) == 0:
		return "Build a Power Plant first. Woods, rocks and hills hide what is behind them; a Watchtower sees over"
	if wd.count_buildings(s, Tables.B_BARRACKS, true) == 0:
		return "Now a Barracks to train infantry"
	if wd.s_used[s] > wd.s_supply[s] or wd.energy_demand(s) > wd.s_supply[s]:
		if wd.count_buildings(s, Tables.B_POWER, true) == wd.count_buildings(s, Tables.B_POWER, false):
			return "Not enough energy. Build another Power Plant"
	if wd.has_building(s, Tables.B_BARRACKS) and wd.s_built[s] == 0 and battle.queued(Tables.U_RIFLES) + battle.queued(Tables.U_ROCKETS) == 0:
		return "Open INFANTRY and tap a soldier a few times to queue them"
	if wd.count_buildings(s, Tables.B_WORKS, true) == 0 and wd.s_built[s] >= 2:
		return "An Armour Factory brings tanks. Bunkers hold the line meanwhile"
	if wd.count_buildings(s, Tables.B_WORKS, true) > 0 and wd.count_buildings(s, Tables.B_WALL, true) == 0 and wd.s_units[s] < 6:
		return "Enemy eyes cannot see past your walls. Only towers and high ground look over them"
	if wd.s_units[s] >= 6 and battle.sel_units.is_empty() and wd.s_kills[s] == 0:
		return "Scout first: the enemy holds the crossings and a ring of small bases. Tap ARMY, then the ground"
	return ""


func _process(dt: float) -> void:
	if battle == null:
		return
	_time += dt
	var wd := battle.world
	var s := battle.side
	var money := float(wd.s_money[s])
	_shown_money = lerpf(_shown_money, money, 1.0 - exp(-10.0 * dt))
	if absf(_shown_money - money) < 1.0:
		_shown_money = money
	_money.text = UiKit.money(int(round(_shown_money)))
	if _money_pop > 0.0 or _money_pop_drawn:
		_money_pop = maxf(0.0, _money_pop - dt * 2.0)
		_money.add_theme_color_override("font_color", UiKit.INK.lerp(UiKit.GREEN, _money_pop))
		_money_pop_drawn = _money_pop > 0.0
	# The figures below walk every building (walls too: hundreds in a big
	# base) and only change when the world steps, ten times a second; a
	# phone felt them worked out every frame.
	if wd.tick != _tick_seen:
		_tick_seen = wd.tick
		var left := Tables.PAYOUT_TICKS - wd.tick % Tables.PAYOUT_TICKS
		_income.text = "+%d in %ds" % [wd.next_payout(s), (left + 9) / 10]
		_pay_meter.value = 1.0 - float(left) / float(Tables.PAYOUT_TICKS)
		_pay_meter.queue_redraw()
		var demand := wd.energy_demand(s)
		_energy.text = "%d / %d" % [demand, wd.s_supply[s]]
		var red := demand > wd.s_supply[s]
		if red != _energy_red:
			_energy_red = red
			_energy.add_theme_color_override("font_color", UiKit.RED if red else UiKit.INK)
		var waiting := false
		if wd.s_short[s] != 0:
			for b in wd.b_top:
				if wd.b_hp[b] > 0 and wd.b_side[b] == s and wd.waits_for_power(b):
					waiting = true
					break
		if waiting and not _site_waiting:
			battle.sfx.play("error", -6.0, 1.0)
			if shown("power"):
				toast("Low power: build a Power Plant", UiKit.AMBER)
		_site_waiting = waiting
		var cap := wd.unit_cap(s)
		_units.text = "%d/%d" % [wd.s_units[s], cap]
		_units_full = wd.s_units[s] >= cap
		_power_dark = red
		if not red:
			for b in wd.b_top:
				if wd.b_hp[b] > 0 and wd.b_side[b] == s and wd.b_done[b] != 0 and wd.b_powered[b] == 0 and wd.bc_energy[wd.b_type[b]] > 0:
					_power_dark = true
					break
		var secs := battle.elapsed_seconds()
		_clock.text = "%d:%02d" % [secs / 60, secs % 60]
	for key: String in _pills:
		# A pill is redrawn while it is lit and once more when it goes out.
		var k: float = _pill_light(key)[1]
		if k > 0.01 or float(_pill_drawn.get(key, 1.0)) > 0.01:
			_pill_drawn[key] = k
			(_pills[key] as Control).queue_redraw()
	_update_mission()
	(_tabs[TAB_BUILD] as Tab).warn = _power_dark and _tabs[TAB_BUILD].visible
	_intel_scan_t -= dt
	if _intel_scan_t <= 0.0:
		_intel_scan_t = 1.0
		_intel_scan()
	if _intel_dot.visible:
		_intel_dot.queue_redraw()
	_box_btn.active = battle.box_mode
	_box_btn.accent = UiKit.GREEN if battle.box_mode else UiKit.DIM
	if _intel != null and _intel.visible and _time >= _intel_next:
		_intel_next = _time + 0.7
		_fill_intel()
	_layout_picks()
	if _idle_btn.visible:
		_idle_btn.badge = battle.idle_count()
	for g in _group_btns.size():
		var n := battle.group_size(g)
		_group_btns[g].badge = n
		_group_btns[g].accent = UiKit.AMBER if n > 0 or battle.pending_group == g else UiKit.DIM
		_group_btns[g].active = battle.pending_group == g
	# The tiles follow the world (ten steps a second) and a few choices made
	# on screen; between those nothing on them can change.
	var ui_key := [wd.tick, battle.view.ghost_type, battle.attack_armed, _res_page, _tab, battle.sel_bld, battle.sel_ruin,
		battle.sel_units.size()].hash()
	if ui_key != _ui_key:
		_ui_key = ui_key
		_refresh()
	var placing := battle.view.ghost_type >= 0
	_place_bar.visible = placing and not battle.over
	if _place_bar.visible:
		_place_layout()
	if placing:
		var why := battle.place_reason()
		var note := battle.place_note()
		_place_why.text = why if why != "" else (note if note != "" else "Good spot")
		_place_why.add_theme_color_override("font_color", UiKit.RED if why != "" else (UiKit.AMBER if note.contains("power") else UiKit.GREEN))
		_place_ok.modulate.a = 1.0 if why == "" else 0.45
	var hint := _hint_text()
	if hint != _hint_last:
		_hint_last = hint
		_hint.text = hint
		_hint.custom_minimum_size.x = minf(UiKit.font().get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x + 2.0, 440.0)
		_hint_panel.visible = hint != ""
		_hint_panel.reset_size()
	# A wrapping label first measures itself at no width (a word a line), so
	# the panel can come out as tall as the screen; shrink it to fit once the
	# layout has settled.
	if _hint_panel.size.y > _hint_panel.get_combined_minimum_size().y + 1.0:
		_hint_panel.reset_size()
	_hint_panel.position = Vector2(0, _bar.size.y + 8.0)
	if _coach != null:
		_apply_lean()
		_update_coach()
	if _radio != null:
		var below := _bar.size.y + 8.0 + (_hint_panel.size.y + 8.0 if _hint_panel.visible else 0.0)
		_radio.position = Vector2(0, below)
		_obj_panel.size = _obj_panel.get_combined_minimum_size()
		_obj_panel.position = Vector2(_area.size.x - _obj_panel.size.x, 66.0)
		# Messages go in the clear band between the radio and the objectives.
		var band_l := (_radio.position.x + _radio.size.x if _radio.visible else _bar.size.x) + 12.0
		var band_r := (_obj_panel.position.x if _obj_panel.visible else _area.size.x) - 12.0
		if band_r - band_l > 300.0:
			_feed.offset_left = band_l - _area.size.x * 0.5
			_feed.offset_right = band_r - _area.size.x * 0.5
	_info_panel.modulate.a = move_toward(_info_panel.modulate.a, 1.0 if _time < _info_until else 0.0, dt * 6.0)
	if _alert_btn.visible and _time > _alert_until:
		_alert_btn.visible = false
	for f in _floats:
		f["t"] = float(f["t"]) + dt
	_floats = _floats.filter(func(f: Dictionary) -> bool: return float(f["t"]) < 1.4)
	queue_redraw()


func _draw() -> void:
	if battle == null:
		return
	if box_on:
		var r := Rect2(box_from, box_to - box_from).abs()
		draw_rect(r, Color(0.4, 1.0, 0.55, 0.12))
		draw_rect(r, Color(0.4, 1.0, 0.55, 0.9), false, 1.5)
	_draw_bursts()
	_draw_shouts()
	_draw_power_out()
	_draw_zones()
	var f := UiKit.bold()
	for fl in _floats:
		var t: float = fl["t"]
		var wp: Vector3 = fl["pos"]
		if battle.rig.cam.is_position_behind(wp):
			continue
		var sp := battle.rig.cam.unproject_position(wp) + Vector2(0, -40.0 * t)
		var col: Color = fl["color"]
		col.a = clampf(1.4 - t, 0.0, 1.0)
		draw_string_outline(f, sp, fl["text"], HORIZONTAL_ALIGNMENT_LEFT, -1, 20, 4, Color(0, 0, 0, col.a * 0.7))
		draw_string(f, sp, fl["text"], HORIZONTAL_ALIGNMENT_LEFT, -1, 20, col)


# --- Intel screen ------------------------------------------------------------

const INTEL_NAMES := {
	"Estimated strength in the field": "Observed force value",
	"Known gun positions": "Gun positions",
	"Known factories and barracks": "Factories",
}

func _toggle_intel() -> void:
	battle.sfx.play("click")
	if _intel == null:
		_build_intel()
	_intel.visible = not _intel.visible
	battle.note_ui("intel_open" if _intel.visible else "intel_closed")
	if _coach != null:
		move_child(_coach, get_child_count() - 1 if _intel.visible else _intel.get_index())
	if _intel.visible:
		_intel_mark_seen()
	if _intel.visible:
		_intel_last = []
		_layout_intel()
		_fill_intel()
		_layout_intel.call_deferred()


func _build_intel() -> void:
	# A modal sheet over the blurred, darkened field; tap outside to close.
	_intel = Control.new()
	_intel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_intel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_intel)
	_intel.add_child(UiKit.backdrop(0.74, 0.55, 2.4, 0.6))
	var catcher := Control.new()
	catcher.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	catcher.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and (e as InputEventMouseButton).pressed:
			_toggle_intel())
	_intel.add_child(catcher)
	_intel_panel = PanelContainer.new()
	_intel_panel.add_theme_stylebox_override("panel", UiKit.padded(UiKit.flat(Color(0.045, 0.053, 0.058, 0.99), Color(1, 1, 1, 0.1), 10, 1, 16), 24, 16, 18, 10))
	_intel.add_child(_intel_panel)
	UiKit.accent(_intel_panel, UiKit.AMBER, 40.0, 12.0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	_intel_panel.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	v.add_child(head)
	var tv := VBoxContainer.new()
	tv.add_theme_constant_override("separation", 0)
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(tv)
	var title := UiKit.label("INTELLIGENCE", 32, UiKit.AMBER)
	title.add_theme_font_override("font", UiKit.display())
	tv.add_child(title)
	tv.add_child(UiKit.label("Only what your own forces have seen. Sighting confidence fades with time.", 17, UiKit.DIM))
	var close := UiKit.IconButton.new("close", "", Vector2(56, 56))
	_intel_close = close
	close.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	close.pressed.connect(_toggle_intel)
	head.add_child(close)
	v.add_child(_vgap(12))
	var holder := Control.new()
	holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(holder)
	var scroll := ScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.scroll_deadzone = 8
	_intel_scroll = scroll
	var track := StyleBoxFlat.new()
	track.bg_color = Color(1, 1, 1, 0.06)
	track.content_margin_left = 5
	track.content_margin_right = 5
	var vbar := scroll.get_v_scroll_bar()
	vbar.add_theme_stylebox_override("scroll", track)
	vbar.add_theme_stylebox_override("grabber", UiKit.flat(Color(1, 1, 1, 0.25), Color(0, 0, 0, 0), 0))
	vbar.add_theme_stylebox_override("grabber_highlight", UiKit.flat(Color(UiKit.AMBER, 0.6), Color(0, 0, 0, 0), 0))
	vbar.add_theme_stylebox_override("grabber_pressed", UiKit.flat(UiKit.AMBER, Color(0, 0, 0, 0), 0))
	holder.add_child(scroll)
	_intel_list = VBoxContainer.new()
	_intel_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_intel_list.add_theme_constant_override("separation", 8)
	var lm := _margin(_intel_list, 0, 0, 18, 36)
	lm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(lm)
	var fade := UiKit.gradient(PackedFloat32Array([0.0, 1.0]), PackedColorArray([Color(0.045, 0.053, 0.058, 0.0), Color(0.045, 0.053, 0.058, 1.0)]), Vector2(0, 0), Vector2(0, 1))
	fade.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	fade.offset_top = -18
	fade.offset_right = -16
	holder.add_child(fade)
	_intel.visible = false


func _vgap(h: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


func _rule(a: float = 0.06) -> ColorRect:
	var r := ColorRect.new()
	r.color = Color(1, 1, 1, a)
	r.custom_minimum_size = Vector2(0, 1)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


func _layout_intel() -> void:
	var vp := get_viewport_rect().size
	var w := minf(900.0, vp.x - 60.0)
	var h := minf(656.0, vp.y - 36.0)
	_intel_panel.position = (vp - Vector2(w, h)) * 0.5
	_intel_panel.size = Vector2(w, h)
	_intel_panel.custom_minimum_size = Vector2(w, h)


## Splits a report line into what it is about, what is known, and how to
## find out more: "Defence upgrades: unknown. Find a bunker" gives
## ["Defence upgrades", "Unknown", "Find a bunker", ""]. The last field is
## a sighted count for "Battle Tank  x3".
func _intel_parts(text: String) -> Array:
	var u := text.find(": unknown. ")
	if u > 0:
		return [text.left(u), "Unknown", text.substr(u + 11), ""]
	var x := text.rfind("  x")
	if x > 0 and text.substr(x + 3).is_valid_int():
		return [text.left(x), "", "", text.substr(x + 3)]
	var c := text.find(": ")
	if c > 0:
		var val := text.substr(c + 2)
		if val.begins_with("none"):
			val = "No upgrades seen"
		return [text.left(c), val.left(1).to_upper() + val.substr(1), "", ""]
	return [text, "", "", ""]


## Roughly how long ago a fact was seen, from its confidence: confidence
## falls in a straight line over the life of a sighting.
func _intel_age(section: String, conf: int) -> String:
	var life := Tables.INTEL_TECH_LIFE
	if section.contains("FORCES") or section.contains("VEHICLES"):
		life = Tables.INTEL_UNIT_LIFE
	elif section.contains("STRUCTURES"):
		life = Tables.INTEL_BLD_LIFE
		if conf <= Tables.INTEL_BLD_FLOOR:
			return "%dm+ ago" % (life * (100 - Tables.INTEL_BLD_FLOOR) / 100 / Tables.TICKS_PER_SEC / 60)
	var secs := (100 - conf) * life / 100 / Tables.TICKS_PER_SEC
	if secs < 10:
		return "just now"
	if secs < 60:
		return "%ds ago" % secs
	return "%dm ago" % (secs / 60)


func _fill_intel() -> void:
	var wd := battle.world
	var rows: Array = wd.intel[wd.s_team[battle.side]].report(wd)
	if rows == _intel_last:
		return
	_intel_last = rows.duplicate(true)
	_clear_box(_intel_list)
	var section := ""
	var body: VBoxContainer
	var summary: HBoxContainer
	var first := true
	for row: Array in rows:
		if String(row[0]) != section:
			section = row[0]
			var card := PanelContainer.new()
			card.add_theme_stylebox_override("panel", UiKit.padded(UiKit.flat(Color(1, 1, 1, 0.028), Color(1, 1, 1, 0.05), 6), 16, 8, 16, 6))
			_intel_list.add_child(card)
			body = VBoxContainer.new()
			body.add_theme_constant_override("separation", 0)
			card.add_child(body)
			var sh := HBoxContainer.new()
			sh.custom_minimum_size.y = 34
			sh.add_theme_constant_override("separation", 18)
			body.add_child(sh)
			var cap := UiKit.caption(section, 14, UiKit.STEEL)
			cap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			cap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			sh.add_child(cap)
			summary = sh
			first = true
		var conf: int = row[2]
		if conf == -2:
			# Summary figures go to the right of the section heading.
			for part: String in String(row[1]).split(".  "):
				var p := _intel_parts(part.trim_suffix("."))
				var cell := HBoxContainer.new()
				cell.add_theme_constant_override("separation", 8)
				summary.add_child(cell)
				var cl := UiKit.caption(String(INTEL_NAMES.get(p[0], p[0])), 13, UiKit.DIM)
				cl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				cell.add_child(cl)
				var val := String(p[1])
				cell.add_child(UiKit.label(UiKit.money(int(val)) if val.is_valid_int() else val, 21, UiKit.AMBER, true))
			continue
		for part: String in String(row[1]).split(".  "):
			if not first:
				body.add_child(_rule(0.06))
			first = false
			body.add_child(_intel_row(_intel_parts(part.trim_suffix(".")), conf, section))
	# A finger dragging anywhere on the list scrolls it: nothing inside may
	# keep the touch for itself.
	_let_through(_intel_list)


func _let_through(c: Control) -> void:
	for ch in c.get_children():
		if ch is Control:
			if (ch as Control).mouse_filter == Control.MOUSE_FILTER_STOP:
				(ch as Control).mouse_filter = Control.MOUSE_FILTER_PASS
			_let_through(ch)


func _intel_row(parts: Array, conf: int, section: String) -> Control:
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 16)
	line.custom_minimum_size.y = 44
	var known := conf != -1
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 0)
	lv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lv.alignment = BoxContainer.ALIGNMENT_CENTER
	line.add_child(lv)
	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 10)
	lv.add_child(name_row)
	name_row.add_child(UiKit.label(String(parts[0]), 18, UiKit.INK if known or String(parts[2]) != "" else UiKit.DIM))
	if String(parts[3]) != "":
		var count := UiKit.label("×%s" % parts[3], 18, UiKit.AMBER, true)
		name_row.add_child(count)
	if String(parts[2]) != "":
		lv.add_child(UiKit.label(String(parts[2]), 15, UiKit.MUTED))
		line.custom_minimum_size.y = 52
	var status := HBoxContainer.new()
	status.custom_minimum_size.x = 200
	status.add_theme_constant_override("separation", 8)
	line.add_child(status)
	if String(parts[1]) == "Unknown":
		status.add_child(_status_dot(UiKit.MUTED))
		var uk := UiKit.label("Unknown", 17, UiKit.DIM)
		uk.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		status.add_child(uk)
	elif String(parts[1]) != "":
		var val := UiKit.label(String(parts[1]), 17, UiKit.INK, true)
		val.custom_minimum_size.x = 200
		val.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		val.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		status.add_child(val)
	# Sighting confidence: five pips, a word for the state, and its age.
	var cbox := HBoxContainer.new()
	cbox.custom_minimum_size.x = 236
	cbox.add_theme_constant_override("separation", 12)
	line.add_child(cbox)
	if conf >= 0:
		var state := "High" if conf >= 67 else ("Fading" if conf >= 34 else "Stale")
		var col := UiKit.STEEL if conf >= 67 else (Color(0.92, 0.72, 0.36) if conf >= 34 else Color(0.92, 0.47, 0.4))
		var pips := Pips.new()
		pips.value = conf
		pips.color = col
		cbox.add_child(pips)
		var pct := UiKit.label("%d%%" % conf, 17, col, true)
		pct.custom_minimum_size.x = 44
		pct.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		pct.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		cbox.add_child(pct)
		var sv := VBoxContainer.new()
		sv.add_theme_constant_override("separation", -4)
		sv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		cbox.add_child(sv)
		sv.add_child(UiKit.label(state, 15, col, true))
		sv.add_child(UiKit.label(_intel_age(section, conf), 14, UiKit.MUTED))
	return line


func _status_dot(col: Color) -> Control:
	var d := Icon.new("diamond", col, 10)
	return d


# --- Pause and end screens ---------------------------------------------------

func _modal(center: float, edge: float, blur: float = 2.2) -> Control:
	if _overlay != null:
		_overlay.queue_free()
	_overlay = Control.new()
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_overlay)
	_overlay.add_child(UiKit.backdrop(center, edge, blur, 0.55))
	return _overlay


func _centre(parent: Control) -> CenterContainer:
	var c := CenterContainer.new()
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(c)
	return c


## Closes the pause menu (or the research or figures screen), if open,
## and plays on.
func close_pause() -> void:
	if _figs != null and _figs.visible:
		_close_figures()
		return
	if _res != null and _res.visible:
		_close_research()
		return
	if _overlay != null and battle.paused:
		_overlay.queue_free()
		_overlay = null
		battle.set_paused(false)


func _show_pause() -> void:
	if battle.over:
		return
	battle.set_paused(true)
	battle.sfx.play("click")
	# In the front end's manner: the heading unboxed over the darkened
	# battle, one amber action, then ruled rows.
	var o := _modal(0.84, 0.72)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	v.custom_minimum_size.x = 440
	_centre(o).add_child(v)
	var secs := battle.elapsed_seconds()
	var what := "%s  ·  %s" % [battle.title().replace(" · ", "  ·  "), String(Tables.AI_LEVELS[battle.level]["name"])]
	var eyebrow := UiKit.caption("%s  ·  %d:%02d" % [what, secs / 60, secs % 60], 15, UiKit.DIM)
	eyebrow.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(eyebrow)
	var title := UiKit.label("PAUSED", 56, UiKit.INK)
	title.add_theme_font_override("font", UiKit.title_font())
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	v.add_child(_vgap(16))
	var resume := MenuKit.ActionButton.new("RESUME", 24, 66)
	resume.pressed.connect(func() -> void:
		_overlay.queue_free()
		_overlay = null
		battle.set_paused(false))
	v.add_child(resume)
	v.add_child(_vgap(18))
	# Sound and music are the same settings as on the main menu, and kept.
	var sound := MenuKit.SettingRow.new("Sound", "", 0)
	sound.custom_minimum_size = Vector2(440, 60)
	sound.on = battle.sfx.enabled
	sound.pressed.connect(func() -> void:
		battle.sfx.enabled = not battle.sfx.enabled
		Profile.set_setting("sound", battle.sfx.enabled)
		sound.on = battle.sfx.enabled
		sound.queue_redraw())
	var music := MenuKit.SettingRow.new("Music", "", 0)
	music.custom_minimum_size = Vector2(440, 60)
	music.on = bool(Profile.get_setting("music", true))
	music.pressed.connect(func() -> void:
		var on := not bool(Profile.get_setting("music", true))
		Profile.set_setting("music", on)
		battle.sfx.music(on)
		music.on = on
		music.queue_redraw())
	var again := MenuKit.SettingRow.new("Restart", "", 1)
	again.custom_minimum_size = Vector2(440, 60)
	again.chevron_col = UiKit.DIM
	again.pressed.connect(func() -> void: battle.restart())
	var quit := MenuKit.SettingRow.new("Save and quit", "", 1)
	quit.custom_minimum_size = Vector2(440, 60)
	quit.chevron_col = UiKit.DIM
	quit.pressed.connect(func() -> void: battle.quit_to_menu())
	# The settings, then apart from them the two ways out.
	var rows: Array[Control] = [sound, music]
	v.add_child(MenuKit.ruled(rows))
	v.add_child(_vgap(18))
	var ways: Array[Control] = [again, quit]
	v.add_child(MenuKit.ruled(ways))


func _end_cell(caption: String, value: String, fs: int, col: Color, width: float) -> VBoxContainer:
	var cell := VBoxContainer.new()
	cell.custom_minimum_size.x = width
	cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cell.add_theme_constant_override("separation", -2)
	var cl := UiKit.label(caption.to_upper(), 15, Color(0.74, 0.76, 0.74))
	cl.add_theme_font_override("font", UiKit.label_font())
	cl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cell.add_child(cl)
	var cv := UiKit.label(value, fs, col, true)
	cv.add_theme_font_override("font", UiKit.num())
	cv.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cell.add_child(cv)
	return cell


## The end of a battle, win or lose, on one plan: the outcome as a heading
## over the darkened field, one card (time and score or result over the
## same four counts) and one row of actions as wide as the card. Amber is
## the next action only.
func show_end(won: bool) -> void:
	var wd := battle.world
	var s := battle.side
	var rep: Dictionary = battle.report
	var campaign := bool(rep.get("campaign", false))
	# The match is over: take the playing interface away.
	if _intel != null:
		_intel.visible = false
	var fade_out := _area.create_tween()
	fade_out.tween_property(_area, "modulate:a", 0.0, 0.6)
	fade_out.tween_callback(func() -> void: _area.visible = false)
	var o := _modal(0.84, 0.5, 0.9)
	var wide := 660.0
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	v.custom_minimum_size.x = wide
	_centre(o).add_child(v)
	# What was fought, once: the heading under it says how it went.
	var kick_text := battle.title().replace(" · ", "  ·  ")
	var kicker := UiKit.caption(kick_text, 16, Color(0.8, 0.81, 0.78))
	kicker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(kicker)
	var title := UiKit.label("VICTORY" if won else "DEFEAT", 68, UiKit.INK)
	title.add_theme_font_override("font", _title_font())
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	v.add_child(_vgap(18))
	var sp := PanelContainer.new()
	sp.add_theme_stylebox_override("panel", UiKit.padded(MenuKit.soft(Color(0.05, 0.06, 0.066, 0.94), Color(0.25, 0.27, 0.285), 3), 22, 14, 22, 14))
	v.add_child(sp)
	var sv := VBoxContainer.new()
	sv.add_theme_constant_override("separation", 10)
	sp.add_child(sv)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 0)
	sv.add_child(top)
	var secs := int(rep.get("seconds", wd.tick / 10))
	var recs: Dictionary = rep.get("records", {})
	var best: Dictionary = rep.get("best_before", {})
	# Time leads: it is the measure of a win.
	var time_cell := _end_cell("Time", Campaign.clock(secs), 46, UiKit.INK, 200)
	time_cell.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if campaign and won:
		var stars := Control.new()
		stars.custom_minimum_size = Vector2(0, 40)
		stars.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var earned := int(rep.get("stars", 0))
		stars.draw.connect(func() -> void:
			for k in 3:
				MenuKit.star(stars, Vector2(stars.size.x * 0.5 + (k - 1) * 36.0, 18.0), 13.0,
					Color(0.93, 0.91, 0.84) if k < earned else Color(0.55, 0.6, 0.62), k < earned))
		time_cell.add_child(stars)
		var tnote := "Par %s" % Campaign.clock(int(rep.get("par", 0)))
		if bool(recs.get("new_time", false)):
			tnote = "New best  ·  was %s" % Campaign.clock(int(best.get("time", 0)))
		elif not best.is_empty():
			tnote = "Best %s  ·  par %s" % [Campaign.clock(int(best["time"])), Campaign.clock(int(rep.get("par", 0)))]
		var tn := UiKit.label(tnote, 15, UiKit.INK if bool(recs.get("new_time", false)) else UiKit.DIM)
		tn.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		time_cell.add_child(tn)
	top.add_child(time_cell)
	top.add_child(_divider(70))
	if campaign and won:
		var score_cell := _end_cell("Score", UiKit.money(int(rep.get("score", 0))), 46, UiKit.INK, 200)
		score_cell.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var snote := ""
		if bool(recs.get("new_score", false)):
			snote = "New best  ·  was %s" % UiKit.money(int(best.get("score", 0)))
		elif not best.is_empty():
			snote = "Best %s" % UiKit.money(int(best["score"]))
		if snote != "":
			var sn := UiKit.label(snote, 15, UiKit.INK if bool(recs.get("new_score", false)) else UiKit.DIM)
			sn.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			score_cell.add_child(sn)
		top.add_child(score_cell)
	else:
		# What decided it, said once.
		var result_cell := _end_cell("Decided by", "HIGH COMMAND", 28, UiKit.INK if won else MenuKit.CORAL, 200)
		var rn := UiKit.label("DESTROYED" if won else "LOST", 28, UiKit.INK if won else MenuKit.CORAL, true)
		rn.add_theme_font_override("font", UiKit.num())
		rn.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		result_cell.add_child(rn)
		result_cell.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		top.add_child(result_cell)
	sv.add_child(_rule(0.12))
	var low := HBoxContainer.new()
	low.add_theme_constant_override("separation", 0)
	sv.add_child(low)
	var cells := [["Destroyed", str(wd.s_kills[s])], ["Lost", str(wd.s_lost[s])], ["Units built", str(wd.s_built[s])], ["Money earned", UiKit.money(wd.s_earned[s])]]
	for k in cells.size():
		if k > 0:
			low.add_child(_divider(36))
		low.add_child(_end_cell(cells[k][0], cells[k][1], 26, Color(UiKit.INK, 0.92), 120))
	v.add_child(_vgap(18))
	# The actions, as wide as the card: the next step takes what is left.
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	v.add_child(row)
	var next_id := String(rep.get("next", ""))
	# Two actions share the width three to five; three give the next step the rest.
	var two := not (campaign and won and next_id != "")
	var quit := MenuKit.FlatButton.new("MAIN MENU", 240 if two else 170, 62)
	quit.pressed.connect(func() -> void: battle.leave.emit("menu"))
	row.add_child(quit)
	var go: MenuKit.ActionButton
	if campaign and won and next_id != "":
		var again := MenuKit.FlatButton.new("REPLAY", 170, 62)
		again.pressed.connect(func() -> void: battle.restart())
		row.add_child(again)
		go = MenuKit.ActionButton.new("NEXT MISSION", 23, 62)
		go.pressed.connect(func() -> void: battle.next_level())
	else:
		go = MenuKit.ActionButton.new("PLAY AGAIN" if won else "TRY AGAIN", 23, 62)
		go.pressed.connect(func() -> void: battle.restart())
	go.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(go)
	o.modulate.a = 0.0
	var tw := o.create_tween()
	tw.tween_interval(1.0)
	tw.tween_property(o, "modulate:a", 1.0, 0.8)


## The display face for the big words (VICTORY, DEFEAT): the game's title font.
func _title_font() -> Font:
	return UiKit.title_font()


# --- Campaign: radio, objectives, training pointers -----------------------------

func _build_mission() -> void:
	if battle.world.mission == null:
		return
	# Radio: who is speaking and what they say, under the figures on the left.
	_radio = PanelContainer.new()
	_radio.add_theme_stylebox_override("panel", UiKit.padded(UiKit.flat(Color(0.03, 0.04, 0.045, 0.9), Color(1, 1, 1, 0.08), 7), 8, 8, 14, 8))
	_radio.mouse_filter = Control.MOUSE_FILTER_STOP
	_radio.custom_minimum_size.x = 520
	_radio.gui_input.connect(func(e: InputEvent) -> void:
		if (e is InputEventMouseButton and (e as InputEventMouseButton).pressed) or (e is InputEventScreenTouch and (e as InputEventScreenTouch).pressed):
			# A tap finishes the typing; a second tap moves on.
			if _radio_text.visible_characters >= 0 and _radio_text.visible_characters < _radio_text.text.length():
				_radio_text.visible_characters = -1
				_radio_until = _time + 2.0
			else:
				_radio_until = 0.0)
	_area.add_child(_radio)
	var rh := HBoxContainer.new()
	rh.add_theme_constant_override("separation", 12)
	rh.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_radio.add_child(rh)
	_radio_face = Portrait.new()
	_radio_face.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	rh.add_child(_radio_face)
	_radio_bar = ColorRect.new()
	_radio_bar.custom_minimum_size = Vector2(3, 0)
	_radio_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rh.add_child(_radio_bar)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 2)
	rv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rh.add_child(rv)
	_radio_name = UiKit.label("", 14, UiKit.AMBER, true)
	_radio_name.add_theme_font_override("font", UiKit.label_font())
	rv.add_child(_radio_name)
	_radio_text = UiKit.label("", 17, UiKit.INK)
	_radio_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_radio_text.custom_minimum_size.x = 400
	rv.add_child(_radio_text)
	_radio.visible = false
	# Objectives, under the INTEL strip on the right.
	_obj_panel = PanelContainer.new()
	_obj_panel.add_theme_stylebox_override("panel", UiKit.padded(UiKit.flat(Color(0.03, 0.04, 0.045, 0.82), Color(1, 1, 1, 0.07), 7), 12, 8, 14, 9))
	_obj_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_obj_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_obj_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_obj_panel.offset_top = 66
	_area.add_child(_obj_panel)
	_obj_list = VBoxContainer.new()
	_obj_list.add_theme_constant_override("separation", 4)
	_obj_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_obj_panel.add_child(_obj_list)


## Queues a radio line. Lines show one after another, each long enough to
## read; a tap on the panel moves on.
func radio(speaker: String, text: String) -> void:
	_radio_queue.append([speaker, text])


## Flashes a place on the minimap.
func ping(pos: Vector3) -> void:
	_minimap.ping(pos)


func _update_mission() -> void:
	var m := battle.world.mission
	if m == null or _radio == null:
		return
	# The radio waits, out of sight, while the training points at something
	# in its corner; its line and the queue carry on afterwards.
	if _radio_held():
		var dt := get_process_delta_time()
		_radio_until += dt
		if _radio_typed >= 0.0:
			_radio_typed += dt
		if _radio.visible and not _radio_closing:
			_radio_hidden = true
			_radio.visible = false
		_update_objectives(m)
		return
	if _radio_hidden:
		_radio_hidden = false
		_radio.visible = true
	# Typing: the line appears a few letters at a time, the face talking.
	if _radio.visible and _radio_typed >= 0.0:
		var n := int((_time - _radio_typed) * RADIO_CPS)
		if n >= _radio_text.text.length() or _radio_text.visible_characters < 0:
			_radio_text.visible_characters = -1
			_radio_typed = -1.0
		else:
			_radio_text.visible_characters = maxi(0, n)
	_radio_face.talking = _radio_typed >= 0.0
	if _time >= _radio_until and not _radio_closing:
		if _radio_queue.is_empty():
			if _radio.visible:
				# Closes the way it opened: a quick shrink and fade.
				_radio_closing = true
				var tw := _radio.create_tween().set_parallel(true)
				tw.tween_property(_radio, "modulate:a", 0.0, 0.2)
				tw.tween_property(_radio, "scale", Vector2(0.94, 0.94), 0.2)
				tw.chain().tween_callback(func() -> void:
					_radio.visible = false
					_radio_closing = false)
		else:
			var line: Array = _radio_queue.pop_front()
			var who := Campaign.speaker(String(line[0]))
			var col := Campaign.speaker_colour(String(line[0]))
			var was_open := _radio.visible
			_radio_bar.color = col
			_radio_face.speaker = String(line[0])
			_radio_name.text = ("%s  ·  %s" % [who["name"], who["role"]]).to_upper()
			_radio_name.add_theme_color_override("font_color", col)
			_radio_text.text = String(line[1])
			_radio_text.visible_characters = 0
			_radio_typed = _time + (0.0 if was_open else 0.12)
			_radio.visible = true
			_radio.reset_size()
			_radio.pivot_offset = Vector2(0, _radio.size.y * 0.5)
			if not was_open:
				# Pops open from its left edge, with a little overshoot.
				_radio.modulate.a = 0.0
				_radio.scale = Vector2(0.82, 0.82)
				var tw := _radio.create_tween().set_parallel(true)
				tw.tween_property(_radio, "modulate:a", 1.0, 0.16)
				tw.tween_property(_radio, "scale", Vector2.ONE, 0.26).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			else:
				_radio.modulate.a = 1.0
				_radio.scale = Vector2.ONE
			var typing := String(line[1]).length() / RADIO_CPS
			_radio_until = _time + 0.12 + typing + 2.2 + String(line[1]).length() * 0.03
			battle.sfx.play("intel", -6.0, 0.5)
	_update_objectives(m)


## Whether the coach is spotlighting something where the radio sits.
func _radio_held() -> bool:
	if _coach == null or _coach.text == "" or not (_coach.tap_next or _coach.locked) or _coach.target.size == Vector2.ZERO:
		return false
	var r := Rect2(_radio.global_position - global_position, _radio.size)
	return Rect2(Vector2.ZERO, r.end + Vector2(24, 24)).intersects(_coach.target)


## Empties a list at once: its rows leave the tree now and are freed after.
## Freeing alone leaves the old rows standing for a frame beside the new
## ones, which the layout then shows as a flicker.
func _clear_box(box: Node) -> void:
	for ch in box.get_children():
		box.remove_child(ch)
		ch.queue_free()


func _update_objectives(m: Mission) -> void:
	# Objectives: rebuilt only when something changed.
	var timer_left := -1
	if m.flags.has("timer_until"):
		timer_left = maxi(0, (int(m.flags["timer_until"]) - battle.world.tick) / Tables.TICKS_PER_SEC)
	var sig := str(m.objectives) + str(timer_left) + _lean_sig
	if sig == _obj_sig:
		return
	_obj_sig = sig
	_clear_box(_obj_list)
	var head := UiKit.caption("Objectives", 13, UiKit.DIM)
	_obj_list.add_child(head)
	for o: Dictionary in m.objectives:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var done := bool(o["done"])
		var failed := bool(o["failed"])
		var mark := UiKit.label("✓" if done else ("✗" if failed else "◆"), 15, UiKit.GREEN if done else (UiKit.RED if failed else UiKit.AMBER), true)
		mark.custom_minimum_size.x = 14
		row.add_child(mark)
		var t := UiKit.label(String(o["text"]), 15, Color(UiKit.INK, 0.5) if done or failed else UiKit.INK)
		row.add_child(t)
		_obj_list.add_child(row)
	if timer_left > 0 and not _all_done(m):
		var tl := UiKit.label("%s %s" % [String(m.flags.get("timer_text", "")), Campaign.clock(timer_left)], 17, UiKit.AMBER, true)
		_obj_list.add_child(tl)
	_obj_panel.visible = not m.objectives.is_empty() and shown("objectives")
	_obj_panel.reset_size()


func _all_done(m: Mission) -> bool:
	for o: Dictionary in m.objectives:
		if not bool(o["done"]) and not bool(o["failed"]):
			return false
	return true


## A blinking power symbol over every building you can see that has no
## power (yours: production at half speed, guns silent; the enemy's: proof
## that cutting his power worked).
func _draw_power_out() -> void:
	var wd := battle.world
	var cam := battle.rig.cam
	var blink := 0.55 + 0.45 * sin(_time * 6.0)
	for b in wd.b_top:
		if wd.b_hp[b] <= 0 or wd.bc_energy[wd.b_type[b]] <= 0:
			continue
		if wd.b_done[b] == 0 and not wd.waits_for_power(b):
			continue
		if wd.b_done[b] != 0 and wd.b_powered[b] != 0:
			continue
		if wd.b_side[b] != battle.side and not battle.view.bld_visible(b):
			continue
		var wp := battle.view.bld_centre(b) + Vector3.UP * (0.9 + 0.25 * wd.bc_size[wd.b_type[b]])
		if cam.is_position_behind(wp):
			continue
		var sp := cam.unproject_position(wp) - global_position
		if not get_viewport_rect().grow(40.0).has_point(sp):
			continue
		var rad := 15.0 + 2.0 * blink
		draw_circle(sp, rad + 2.0, Color(0, 0, 0, 0.55), true, -1.0, true)
		draw_circle(sp, rad, Color(0.32, 0.06, 0.04, 0.85), true, -1.0, true)
		draw_arc(sp, rad, 0.0, TAU, 28, Color(UiKit.RED, 0.5 + 0.5 * blink), 2.0, true)
		UiKit.draw_icon(self, "bolt", sp, 20.0, Color(1.0, 0.82, 0.3, 0.45 + 0.55 * blink))
		# A slash through it: the power is off.
		draw_line(sp + Vector2(-9, 9), sp + Vector2(9, -9), Color(1.0, 0.4, 0.35, 0.9), 2.4, true)
		if wd.b_side[b] == battle.side:
			var lab := "NO POWER"
			var lf := UiKit.caps()
			var lw := lf.get_string_size(lab, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
			var lp := sp + Vector2(-lw * 0.5, rad + 20.0)
			draw_string(lf, lp + Vector2(1, 1), lab, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(0, 0, 0, 0.75))
			draw_string(lf, lp, lab, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1.0, 0.58, 0.5))


## The areas the selected units are clearing: a dashed red ring on the
## ground for each, gone when the area is clear.
func _draw_zones() -> void:
	var wd := battle.world
	var seen := {}
	for i in battle.sel_units:
		if wd.u_hp[i] <= 0 or wd.u_order[i] != World.O_AMOVE or wd.u_ar[i] == 0:
			continue
		var key := Vector3i(wd.u_ax[i], wd.u_ay[i], wd.u_ar[i])
		if seen.has(key):
			continue
		seen[key] = true
		var cam := battle.rig.cam
		var cx := float(key.x) + 0.5
		var cz := float(key.y) + 0.5
		var r := float(key.z)
		var pts := PackedVector2Array()
		var n := 48
		var behind := false
		for k in n + 1:
			var a := TAU * float(k) / float(n)
			var wx := cx + cos(a) * r
			var wz := cz + sin(a) * r
			var wp := Vector3(wx, battle.view.terrain.ground_y(wx, wz) + 0.05, wz)
			if cam.is_position_behind(wp):
				behind = true
				break
			pts.append(cam.unproject_position(wp) - global_position)
		if behind or pts.size() < 3:
			continue
		var pulse := 0.6 + 0.4 * sin(_time * 4.0)
		var fill := pts.duplicate()
		fill.remove_at(fill.size() - 1)
		draw_colored_polygon(fill, Color(UiKit.RED, 0.07))
		for k in range(0, n, 2):
			draw_line(pts[k], pts[k + 1], Color(1.0, 0.35, 0.3, 0.75 * pulse), 2.0, true)


# --- Building menu (long hold) ------------------------------------------------

func context_open() -> bool:
	return _ctx != null


func close_context() -> void:
	if _ctx != null:
		_ctx.queue_free()
		_ctx = null
		_ctx_b = -1


## The menu a long hold on one of your buildings opens beside it: MOVE and
## SELL (a wall: DEMOLISH, or the WHOLE LINE it belongs to). A tap
## anywhere else closes it.
func show_context(b: int) -> void:
	close_context()
	var wd := battle.world
	if b < 0 or wd.b_hp[b] <= 0:
		return
	_ctx_b = b
	var type := wd.b_type[b]
	_ctx = Control.new()
	_ctx.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ctx.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_ctx)
	_ctx.gui_input.connect(func(e: InputEvent) -> void:
		if (e is InputEventMouseButton and (e as InputEventMouseButton).pressed) or (e is InputEventScreenTouch and (e as InputEventScreenTouch).pressed):
			close_context())
	_ctx_panel = PanelContainer.new()
	_ctx_panel.add_theme_stylebox_override("panel", UiKit.padded(UiKit.flat(UiKit.PANEL, UiKit.LINE, 8), 10, 8, 10, 10))
	_ctx.add_child(_ctx_panel)
	UiKit.accent(_ctx_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	_ctx_panel.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	v.add_child(head)
	var name_l := UiKit.label(String(Tables.BUILDINGS[type]["name"]).to_upper(), 16, UiKit.INK, true)
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(name_l)
	head.add_child(UiKit.label("%d / %d" % [wd.b_hp[b], wd.bc_hp[type]], 14, UiKit.DIM, true))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", GAP)
	v.add_child(row)
	var cost := wd.price_building(battle.side, type)
	var refund := cost if wd.b_done[b] == 0 else cost * Tables.SELL_REFUND_PCT / 100
	if type == Tables.B_HQ:
		var why := UiKit.label("The High Command cannot be moved or sold.", 15, UiKit.DIM)
		v.add_child(why)
	elif type == Tables.B_WALL:
		var line := battle.wall_line(b)
		_ctx_button(row, "@sell", "DEMOLISH +%d" % refund, UiKit.RED, func() -> void: battle.sell_building(b))
		if line.size() > 1:
			_ctx_button(row, "@sell", "WHOLE LINE +%d" % (refund * line.size()), UiKit.RED, func() -> void: battle.sell_wall_line(b))
	else:
		if wd.b_done[b] != 0 and wd.movable(b):
			var mv := _ctx_button(row, "@move", "MOVE", UiKit.CYAN, func() -> void: battle.move_building(b))
			mv.cost = wd.move_cost(b)
			mv.affordable = wd.s_money[battle.side] >= wd.move_cost(b)
		_ctx_button(row, "@sell", ("SELL +%d" % refund) if wd.b_done[b] != 0 else ("CANCEL +%d" % refund), UiKit.RED, func() -> void: battle.sell_building(b))
	_ctx_panel.reset_size()
	_place_context.call_deferred()


func _ctx_button(row: HBoxContainer, glyph: String, title: String, accent: Color, act: Callable) -> CardButton:
	var cb := CardButton.new()
	cb.custom_minimum_size = Vector2(SLOT + 22.0, SLOT)
	cb.glyph = glyph
	cb.title = title
	cb.accent = accent
	cb.style = 2
	cb.pressed.connect(act)
	row.add_child(cb)
	return cb


## Puts the building menu just above the building, inside the screen.
func _place_context() -> void:
	if _ctx == null or _ctx_b < 0:
		return
	var view := get_viewport_rect().size
	var sp := battle.rig.cam.unproject_position(battle.view.bld_centre(_ctx_b)) - global_position
	var sz := _ctx_panel.get_combined_minimum_size()
	var at := sp - Vector2(sz.x * 0.5, sz.y + 48.0)
	if at.y < 70.0:
		at.y = sp.y + 48.0
	at.x = clampf(at.x, 10.0, view.x - sz.x - 10.0)
	at.y = clampf(at.y, 70.0, view.y - sz.y - 10.0)
	_ctx_panel.position = at


# --- Training: the coach and the lean interface ----------------------------------

## Whether a piece of the interface is on show (training levels bring each
## piece in as they teach it; everywhere else everything is).
func shown(key: String) -> bool:
	var m := battle.world.mission
	return m == null or m.ui_shown(key)


## Shows and hides the pieces of a lean training interface to match the
## script, popping in each one that has just been brought in.
func _apply_lean() -> void:
	var m := battle.world.mission
	if m == null:
		return
	var sig := str(m.flags.get("ui", [])) + str(m.flags.get("ui_all", false)) + str(m.flags.get("lean", false))
	if sig == _lean_sig:
		return
	var first := _lean_sig == ""
	_lean_sig = sig
	var pieces := {
		"funds": [_pills["funds"]], "power": [_pills["power"]], "units": [_pills["units"]], "time": [_pills["time"]],
		"intel": [_intel_btn], "minimap": [_minimap],
		"sel_all": [_pick_btns[0]], "sel_inf": [_pick_btns[1]], "sel_veh": [_pick_btns[2]],
		"groups": [_group_btns[0], _group_btns[1], _group_btns[2]], "box": [_box_btn],
	}
	var fresh: Array[Control] = []
	for key: String in pieces:
		var on := shown(key)
		for c: Control in pieces[key]:
			c.visible = on
		if on and not first and not bool(_lean_on.get(key, true)):
			fresh.append(pieces[key][0])
		_lean_on[key] = on
	_intel_div.visible = _intel_btn.visible
	_time_div.visible = (_pills["time"] as Control).visible
	(_pills["funds"] as Control).visible = shown("funds") and money_matters()
	(_pills["power"] as Control).visible = shown("power") and power_matters()
	_picks_veh = -1
	_layout_picks()
	var groups := shown("groups")
	_rail_divs[0].visible = groups
	_rail_divs[1].visible = groups
	_rail_divs[2].visible = groups and _box_btn.visible
	_rail.visible = groups or _box_btn.visible
	# The command card and its tabs and orders follow on the next fill.
	var later := ["card", "tab_build", "tab_inf", "tab_veh", "tab_res", "move", "attack", "stop", "deselect", "objectives"]
	var fresh_keys: Array[String] = []
	for key: String in later:
		var on := shown(key)
		if on and not first and not bool(_lean_on.get(key, true)):
			fresh_keys.append(key)
		_lean_on[key] = on
	_fill()
	for c in fresh:
		_reveal(c)
	for key in fresh_keys:
		var c: Control = null
		match key:
			"card":
				c = _card
			"objectives":
				c = _obj_panel
			"tab_res":
				c = _res_btn
			"tab_build", "tab_inf", "tab_veh":
				c = _tabs[TAB_KEYS.find(key)]
			_:
				c = _slot_for(key)
		if c != null:
			_reveal(c)


func _slot_for(act: String) -> CardButton:
	for s in _slots:
		var a: Array = s.get_meta("act")
		if not a.is_empty() and String(a[0]) == act and s.is_visible_in_tree():
			return s
	return null


## Pops a piece of the interface in, with a flare round it.
func _reveal(c: Control) -> void:
	_reveal_now.call_deferred(c)


func _reveal_now(c: Control) -> void:
	if c == null or not c.is_visible_in_tree():
		return
	c.pivot_offset = c.size * 0.5
	c.scale = Vector2(0.5, 0.5)
	c.modulate.a = 0.0
	var tw := c.create_tween().set_parallel(true)
	tw.tween_property(c, "scale", Vector2.ONE, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(c, "modulate:a", 1.0, 0.2)
	_bursts.append([c, _time])
	battle.sfx.play("done", -9.0, 0.4)


func _draw_bursts() -> void:
	var keep: Array = []
	for b: Array in _bursts:
		var c: Control = b[0]
		var age := _time - float(b[1])
		if not is_instance_valid(c) or age > 1.1:
			continue
		keep.append(b)
		var r := Rect2(c.global_position - global_position, c.size * c.scale).grow(4.0 + age * 30.0)
		var k := 1.0 - age / 1.1
		draw_rect(r, Color(UiKit.AMBER, 0.85 * k), false, 1.0 + 3.0 * k)
		draw_rect(r.grow(-6.0), Color(UiKit.AMBER, 0.12 * k))
	_bursts = keep


## A tap to go on, from the coach or the keyboard, on a "next" step.
func coach_continue() -> void:
	var m := battle.world.mission
	if m == null or _coach == null or not _coach.tap_next or not _coach.can_go:
		return
	m.note("coach_next")
	battle.sfx.play("click")


## Words for the input in use: "{Tap}" is a tap on a phone and a click with
## a mouse; "{Order}" (giving an order) a tap, or a right-click.
func _words(t: String) -> String:
	var mouse := battle.uses_mouse()
	return t.replace("{Tap}", "Click" if mouse else "Tap").replace("{tap}", "click" if mouse else "tap") \
		.replace("{Order}", "Right-click" if mouse else "Tap").replace("{order}", "right-click" if mouse else "tap")


## Works out, every frame, what the coach says and points at.
func _update_coach() -> void:
	var m := battle.world.mission
	var text := m.hint() if m != null else ""
	if battle.over or text == "":
		_coach.text = ""
		return
	var c := m.coach()
	var seq := int(m.flags.get("coach_seq", 0))
	if seq != _coach_seq:
		_coach_seq = seq
		_coach_from = _time
		_coach_k = -2
		_coach_pick = -1
		_coach_helped = false
	var help := bool(m.flags.get("coach_help", false))
	var to: Array = []
	var tv: Variant = c.get("to", c.get("ui", ""))
	if help and c.has("help_to"):
		tv = c["help_to"]
	if tv is Array:
		to = tv
	elif String(tv) != "":
		to = [String(tv)]
	var found := {}
	var k := -1
	for i in to.size():
		found = _coach_target(String(to[i]))
		if not found.is_empty():
			k = i
			break
	var mouse := battle.uses_mouse()
	var t := String(c.get("mouse", text)) if mouse and c.has("mouse") else text
	var texts: Array = c.get("help_texts", c.get("texts", [])) if help and c.has("help_to") else c.get("texts", [])
	if k >= 0 and k < texts.size():
		t = String(texts[k])
	if bool(found.get("build_here", false)):
		t = "Green means it fits. {Tap} BUILD HERE."
	var next := bool(c.get("next", false))
	var dos: Array = c.get("dos", [])
	var gesture := String(c.get("do", "tap"))
	if k >= 0 and k < dos.size():
		gesture = String(dos[k])
	if next or (k < 0 and gesture != "look" and gesture != "pinch" and gesture != "drag"):
		gesture = ""
	if bool(c.get("quiet", false)) and not help:
		# An objective the player is working on: nothing on screen until help is due.
		_coach.text = ""
		_coach_k = k
		return
	_coach.text = _words(t)
	_coach.title = String(c.get("title", "TRAINING"))
	_coach.footer = "CLICK ANYWHERE TO CONTINUE" if mouse else "TAP ANYWHERE TO CONTINUE"
	_coach.gesture = gesture
	_coach.tap_next = next
	_coach.locked = bool(c.get("lock", false))
	_coach.can_go = _time - _coach_from > 0.7
	_coach.help = help
	_coach.mouse = mouse
	_coach.open_rects = [Rect2(_pause_btn.global_position - global_position, _pause_btn.size)]
	_coach.off_edge = false
	_coach.round_target = false
	_coach.target = Rect2()
	_coach.mark = ""
	_coach.mark_poly = PackedVector2Array()
	if not found.is_empty():
		_coach.target = found["rect"]
		_coach.round_target = bool(found.get("round", false))
		_coach.mark = String(found.get("mark", "ui"))
		_coach.mark_r = float(found.get("mark_r", 0.0))
		_coach.mark_poly = found.get("poly", PackedVector2Array())
	# The card keeps off every panel on show, the one it points into too
	# (it may sit above or beside that one).
	_coach.avoid_rects.clear()
	_coach.host_rect = Rect2()
	_coach.can_skip = not bool(c.get("noskip", false))
	for panel: Control in [_radio, _obj_panel, _card, _left, _bar, _place_bar]:
		if panel == null or not panel.is_visible_in_tree():
			continue
		var pr := Rect2(panel.global_position - global_position, panel.size)
		_coach.avoid_rects.append(pr)
		if _coach.target.size != Vector2.ZERO and pr.intersects(_coach.target) and not _coach.round_target:
			_coach.host_rect = pr
	# A step can bring something into view without marking it (soldiers to
	# drag a box round).
	if c.has("frame") and not _coach_helped and _coach_k == -2:
		var fr := _coach_target(String(c["frame"]))
		if fr.has("world"):
			battle.rig.jump_to(fr["world"])
	if found.is_empty():
		_coach_k = k
		return
	if found.has("world"):
		var wp: Vector3 = found["world"]
		var vp := get_viewport_rect().size
		# Clear of the radio and figures along the top and the controls along
		# the bottom.
		var safe := Rect2(vp * Vector2(0.22, 0.27), vp * Vector2(0.56, 0.42))
		var on := bool(found.get("on", false))
		# A place the player must touch is brought into view: at once for a
		# held step, once when a pointed step first turns to it.
		if not on or not safe.has_point(found["rect"].get_center()):
			if _coach.locked or k != _coach_k or (help and not _coach_helped):
				battle.rig.jump_to(wp)
			if not on:
				_coach.off_edge = true
				_coach.off_dir = (Vector2(wp.x, wp.z) - Vector2(battle.rig.focus.x, battle.rig.focus.z))
	if help:
		_coach_helped = true
	_coach_k = k


## A target from a teach step as {"rect": on screen, "round": a field
## target, "world": its place in the field, "on": on screen}; {} when it
## does not apply now (not on show, already done, gone).
func _coach_target(spec: String) -> Dictionary:
	var colon := spec.find(":")
	var kind := spec.left(colon) if colon >= 0 else spec
	var arg := spec.substr(colon + 1) if colon >= 0 else ""
	var wd := battle.world
	var m := wd.mission
	match kind:
		"spot":
			var p := m.point(arg)
			if p.x < 0:
				return {}
			return _mark(_field_target(battle.view.cell_pos(p.x, p.y), 1.3, 34.0), "spot", 0.7, 18.0)
		"area":
			# A place to attack: the ground an ATTACK order there clears.
			var pa := m.point(arg)
			if pa.x < 0:
				return {}
			var ft := _mark(_field_target(battle.view.cell_pos(pa.x, pa.y), 1.3, 34.0), "area", 0.7, 18.0)
			if bool(ft.get("on", false)):
				ft["poly"] = _ground_ring(float(pa.x) + 0.5, float(pa.y) + 0.5, float(Battle.ATTACK_ZONE))
			return ft
		"place":
			# Placing a building at a spot: the spot until the outline is on
			# it, then BUILD HERE.
			var p2 := m.point(arg)
			if p2.x < 0 or battle.view.ghost_type < 0:
				return {}
			var g := battle.view.ghost_cell
			var sz := wd.bc_size[battle.view.ghost_type]
			if absi(g.x + sz / 2 - p2.x) <= 2 and absi(g.y + sz / 2 - p2.y) <= 2 and _place_bar.visible:
				return {"rect": Rect2(_place_ok.global_position - global_position, _place_ok.size), "mark": "ui", "build_here": true}
			return _mark(_field_target(battle.view.cell_pos(p2.x, p2.y), 1.3, 34.0), "spot", 0.7, 18.0)
		"unit", "foe":
			var i := _coach_unit(kind == "foe", arg)
			if i < 0:
				return {}
			var up := 0.22 if wd.uc_kind[wd.u_cls[i]] == Tables.KIND_INF else 0.15
			return _mark(_field_target(battle.view.unit_pos(i) + Vector3.UP * up, 0.95, 30.0), "unit", 0.3, 13.0)
		"own":
			var type := Tables.bld(arg)
			var best := -1
			for b in wd.b_top:
				if wd.b_hp[b] > 0 and wd.b_side[b] == battle.side and wd.b_type[b] == type:
					if best < 0 or (wd.b_done[b] != 0 and wd.b_done[best] == 0) or (wd.b_done[b] == wd.b_done[best] and wd.b_seq[b] < wd.b_seq[best]):
						best = b
			if best < 0:
				return {}
			var fb := _field_target(battle.view.bld_centre(best), wd.bc_size[type] * 0.5 + 0.35, 40.0)
			fb["mark"] = "bld"
			if bool(fb.get("on", false)):
				var sz2 := float(wd.bc_size[type])
				var poly := PackedVector2Array()
				for corner: Vector2 in [Vector2(0, 0), Vector2(sz2, 0), Vector2(sz2, sz2), Vector2(0, sz2)]:
					var wx := float(wd.b_x[best]) + corner.x
					var wz := float(wd.b_y[best]) + corner.y
					poly.append(battle.rig.cam.unproject_position(Vector3(wx, battle.view.terrain.ground_y(wx, wz), wz)) - global_position)
				fb["poly"] = poly
			return fb
	if kind == "minimap_troops":
		return _minimap_troops()
	if kind == "intel_close":
		if _intel == null or not _intel.visible or _intel_close == null:
			return {}
		return {"rect": Rect2(_intel_close.global_position - global_position, _intel_close.size), "mark": "ui"}
	var ctl := _coach_ui(kind, arg)
	if ctl == null or not ctl.is_visible_in_tree() or ctl.size.x < 2.0:
		return {}
	return {"rect": Rect2(ctl.global_position - global_position, ctl.size), "mark": "ui"}


## Gives a field target its marker: what kind, and how big to draw it
## (a share of a cell on screen, at least min_px).
func _mark(ft: Dictionary, kind: String, cells: float, min_px: float) -> Dictionary:
	ft["mark"] = kind
	var r: Rect2 = ft["rect"]
	ft["mark_r"] = maxf(min_px, cells * float(ft.get("ppc", 0.0)))
	if r.size == Vector2.ZERO:
		ft["mark_r"] = min_px
	return ft


## A circle on the ground, as screen points (closed, an even count of
## segments for dashing).
func _ground_ring(cx: float, cz: float, r: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var cam := battle.rig.cam
	for k in 49:
		var a := TAU * float(k) / 48.0
		var wx := cx + cos(a) * r
		var wz := cz + sin(a) * r
		var wp := Vector3(wx, battle.view.terrain.ground_y(wx, wz) + 0.05, wz)
		if cam.is_position_behind(wp):
			return PackedVector2Array()
		out.append(cam.unproject_position(wp) - global_position)
	return out


## A place in the field as a coach target: a circle of `cells` radius (at
## least min_px across on screen).
func _field_target(wp: Vector3, cells: float, min_px: float) -> Dictionary:
	var cam := battle.rig.cam
	if cam.is_position_behind(wp):
		return {"rect": Rect2(), "world": wp, "on": false}
	var sp := cam.unproject_position(wp) - global_position
	var ppc := sp.distance_to(cam.unproject_position(wp + Vector3(1, 0, 0)) - global_position)
	var r := maxf(min_px, cells * ppc)
	var on := get_viewport_rect().has_point(sp)
	return {"rect": Rect2(sp - Vector2(r, r), Vector2(r, r) * 2.0), "round": true, "world": wp, "on": on, "ppc": ppc}


## The unit a "unit:" or "foe:" target points at: the same one while it
## lives (and, for an enemy, can be seen), else the one nearest the middle
## of the screen.
func _coach_unit(foe: bool, tag: String) -> int:
	var wd := battle.world
	if _coach_pick >= 0 and wd.u_hp[_coach_pick] > 0 and wd.u_gen[_coach_pick] == _coach_pick_gen \
			and (not foe or battle.view.unit_visible(_coach_pick)):
		return _coach_pick
	var pool: PackedInt32Array = []
	if not foe and tag == "mine":
		for i in wd.u_top:
			if wd.u_hp[i] > 0 and wd.u_side[i] == battle.side:
				pool.append(i)
	else:
		pool = wd.mission.tag_units(wd, tag)
	var mid := get_viewport_rect().size * 0.5
	var best := -1
	var best_d := 1e20
	for i in pool:
		if foe and not battle.view.unit_visible(i):
			continue
		var wp := battle.view.unit_pos(i)
		if battle.rig.cam.is_position_behind(wp):
			continue
		var d := battle.rig.cam.unproject_position(wp).distance_to(mid)
		# Soldiers before vehicles: "tap a soldier" means a soldier.
		if wd.uc_kind[wd.u_cls[i]] != Tables.KIND_INF:
			d += 4000.0
		if d < best_d:
			best_d = d
			best = i
	_coach_pick = best
	_coach_pick_gen = wd.u_gen[best] if best >= 0 else -1
	return best


## A control of the interface by its training key, or null when it does not
## apply now (a tab already open, ATTACK already armed...).
## Whether the side has a vehicle or may train one: what decides between
## ALL | INF | VEH and HOME | ALL | IDLE over the minimap.
func _has_vehicles() -> bool:
	var wd := battle.world
	var s := battle.side
	for cls in Tables.UNITS.size():
		if wd.uc_kind[cls] == Tables.KIND_VEH and wd.unit_allowed(s, cls) and \
				(wd.building_allowed(s, Tables.B_WORKS) or wd.count_buildings(s, Tables.B_WORKS, true) > 0):
			return true
	for i in wd.u_top:
		if wd.u_hp[i] > 0 and wd.u_side[i] == s and wd.uc_kind[wd.u_cls[i]] == Tables.KIND_VEH:
			return true
	return false


## Which buttons of the strip over the minimap show, and the rules between
## them. Done again only when the side gains or loses its vehicles (or a
## training level brings a button in).
func _layout_picks() -> void:
	var veh := 1 if _has_vehicles() else 0
	if veh == _picks_veh:
		return
	_picks_veh = veh
	var all_on := shown("sel_all")
	_pick_btns[0].visible = all_on
	_pick_btns[1].visible = veh == 1 and shown("sel_inf")
	_pick_btns[2].visible = veh == 1 and shown("sel_veh")
	_home_btn.visible = veh == 0 and shown("sel_inf")
	_idle_btn.visible = veh == 0 and shown("sel_veh")
	# A rule only between two buttons on show.
	var any := false
	for k in _pick_order.size():
		if k > 0:
			_pick_divs[k - 1].visible = _pick_order[k].visible and any
		any = any or _pick_order[k].visible
	_pick_strip.visible = any


func _coach_ui(kind: String, arg: String) -> Control:
	match kind:
		"minimap":
			return _minimap
		"minimap_troops":
			return null
		"sel_all":
			return _pick_btns[0]
		"need_sel":
			return _pick_btns[0] if battle.sel_units.is_empty() else null
		"sel_inf":
			# With no vehicles everyone is infantry: ALL is the button.
			return _pick_btns[1] if _pick_btns[1].visible else _pick_btns[0]
		"sel_veh":
			return _pick_btns[2] if _pick_btns[2].visible else null
		"group1":
			return _group_btns[0]
		"save1":
			return _group_btns[0] if not battle.sel_units.is_empty() else null
		"box":
			return _box_btn
		"box_again":
			# BOX, when its drag has been used up (an empty box turns it off).
			return _box_btn if not battle.box_mode else null
		"intel":
			return _intel_btn
		"pause":
			return _pause_btn
		"funds", "power", "units", "time":
			return _pills[kind]
		"objectives":
			return _obj_panel
		"card":
			return _card
		"tab_res":
			return null if _res != null and _res.visible else _res_btn
		"tab_build", "tab_inf", "tab_veh":
			var t := TAB_KEYS.find(kind)
			return null if _tab == t and not _card_closed else _tabs[t]
		"place_ok":
			return _place_ok if _place_bar.visible else null
		"move", "stop", "deselect":
			_sel_tab_for_coach()
			return _slot_for(kind)
		"attack":
			_sel_tab_for_coach()
			return null if battle.attack_armed else _slot_for("attack")
		"build":
			var type := Tables.bld(arg)
			if battle.view.ghost_type == type or _card_closed:
				return null
			for s in _slots:
				var a: Array = s.get_meta("act")
				if a.size() >= 2 and String(a[0]) == "build" and int(a[1]) == type and s.is_visible_in_tree():
					return s
		"train":
			var cls := Tables.unit(arg)
			if _card_closed:
				return null
			for s in _slots:
				var a: Array = s.get_meta("act")
				if a.size() >= 2 and (String(a[0]) == "train" or String(a[0]) == "train_at") and int(a[1]) == cls and s.is_visible_in_tree():
					return s
	return null


# --- Intel: news since the sheet was last opened ---------------------------------

## The facts the team's intel holds now, as keys: each enemy upgrade, each
## enemy building, each kind of enemy unit seen.
func _intel_keys() -> Dictionary:
	var wd := battle.world
	var out := {}
	if wd.intel.is_empty():
		return out
	var it: Intel = wd.intel[wd.s_team[battle.side]]
	for k: int in it.tech:
		out["t%d" % k] = true
	for b: int in it.blds:
		out["b%d:%d" % [b, int(it.blds[b][0])]] = true
	for u: int in it.units:
		out["c%d" % int(it.units[u][1])] = true
	return out


## Lights the dot on INTEL when something has been learned that the player
## has not seen there yet. The first look counts as seen.
func _intel_scan() -> void:
	var keys := _intel_keys()
	var fresh := false
	for k: String in keys:
		if not _intel_known.has(k):
			fresh = true
			break
	var show := fresh and _intel_btn.is_visible_in_tree() and (_intel == null or not _intel.visible)
	if show and not _intel_dot.visible:
		battle.sfx.play("intel", -10.0, 0.5)
	_intel_dot.visible = show


func _intel_mark_seen() -> void:
	_intel_known = _intel_keys()
	_intel_dot.visible = false


# --- Shouts: enemy units calling out a retreat or a last stand ----------------------

const SHOUT_SECS := 2.4
## What soldiers shout, one picked at random for each: falling back, and
## making a last stand (the owner's lines).
const SHOUT_LINES: Array = [["Retreating!", "Run!", "Falling back!", "Oh no!"],
	["Until death!", "No mercy!", "No running!", "Kill them!", "I die fighting!"]]


## A unit calls out (the battle passes on what the enemy commander ordered).
func shout(unit: int, kind: int) -> void:
	var wd := battle.world
	for sh: Array in _shouts:
		if int(sh[0]) == unit and int(sh[1]) == wd.u_gen[unit]:
			return
	var lines: Array = SHOUT_LINES[clampi(kind, 0, 1)]
	_shouts.append([unit, wd.u_gen[unit], kind, _time, String(lines[randi() % lines.size()])])


## A speech balloon over each unit calling out: an oval (speech, not a
## tooltip's box) in warm white with a fine ink line and a curved tail down
## to the speaker's head, the words shouted in Oxanium capitals. It pops out
## of the speaker, leans a touch, follows them and fades. LAST STAND! is in
## red and gives a short shake. Two at most at once; one that would crowd
## another waits its turn rather than stretching its tail.
func _draw_shouts() -> void:
	if _res != null and _res.visible:
		_res_tick += get_process_delta_time()
		if _res_tick > 0.5:
			_res_tick = 0.0
			if _res_sig() != _res_seen:
				_fill_research_screen()
	if _shouts.is_empty():
		return
	var wd := battle.world
	var cam := battle.rig.cam
	var f := UiKit.semi()
	var keep: Array = []
	var taken: Array[Rect2] = []
	var shown := 0
	for sh: Array in _shouts:
		var i: int = sh[0]
		var age := _time - float(sh[3])
		if age > SHOUT_SECS or wd.u_hp[i] <= 0 or wd.u_gen[i] != int(sh[1]):
			continue
		keep.append(sh)
		if age < 0.0 or not battle.view.unit_visible(i) or shown >= 2:
			continue
		var wp := battle.view.unit_pos(i) + Vector3.UP * (0.75 if wd.uc_kind[wd.u_cls[i]] == Tables.KIND_INF else 1.0)
		if cam.is_position_behind(wp):
			continue
		var head := cam.unproject_position(wp) - global_position
		var kind := clampi(int(sh[2]), 0, 1)
		var text := String(sh[4]) if sh.size() > 4 else String(SHOUT_LINES[kind][0])
		var fs := 12
		var tw := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var rad := Vector2(tw * 0.5 + 11.0, 12.0)
		var c := head + Vector2(8.0, -rad.y - 14.0 - age * 2.0)
		var box := Rect2(c - rad, rad * 2.0)
		if _shout_hit(box.grow(6.0), taken).size != Vector2.ZERO:
			if age < 0.15:
				sh[3] = _time + 0.6
			continue
		shown += 1
		taken.append(box)
		var k := clampf(age / 0.2, 0.0, 1.0)
		var grow := 1.0 + 2.0 * pow(k - 1.0, 3.0) + 1.0 * pow(k - 1.0, 2.0)
		var alpha := clampf((SHOUT_SECS - age) / 0.35, 0.0, 1.0)
		var tilt := (0.05 if i % 2 == 0 else -0.04)
		var shake := Vector2(sin(age * 48.0) * 1.8 * maxf(0.0, 1.0 - age * 2.5), 0.0) if kind == 1 else Vector2.ZERO
		var tip := head + Vector2(0, -6)
		var pts := _balloon(c + shake, rad, tip, tilt)
		for n in pts.size():
			pts[n] = tip + (pts[n] - tip) * grow
		var shadow := PackedVector2Array()
		for q in pts:
			shadow.append(q + Vector2(0, 2.0))
		draw_colored_polygon(shadow, Color(0, 0, 0, 0.22 * alpha))
		draw_colored_polygon(pts, Color(0.93, 0.92, 0.88, alpha))
		var ring := pts.duplicate()
		ring.append(pts[0])
		draw_polyline(ring, Color(0.14, 0.15, 0.14, alpha), 1.1, true)
		if k > 0.55:
			var tc := Color(0.1, 0.11, 0.1, alpha) if kind == 0 else Color(0.651, 0.216, 0.196, alpha)
			var cc := tip + (c + shake - tip) * grow
			draw_set_transform(cc, tilt, Vector2.ONE)
			draw_string(f, Vector2(-tw * 0.5, fs * 0.36), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, tc)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	_shouts = keep


## An oval balloon round c with a curved tail to tip, leaning by tilt: one
## outline, the tail grown out of the bottom of the oval.
static func _balloon(c: Vector2, rad: Vector2, tip: Vector2, tilt: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var n := 40
	# The tail leaves the oval at its bottom, a little toward the speaker.
	var a0 := PI * 0.5 + (0.32 if tip.x < c.x else -0.32)
	var half := 0.17
	for q in n + 1:
		var a := a0 + half + (TAU - half * 2.0) * float(q) / float(n)
		pts.append(c + Vector2(cos(a) * rad.x, sin(a) * rad.y).rotated(tilt))
	# Back to the tail: a curve down to the tip and up again.
	var p_end := pts[pts.size() - 1]
	var p_start := pts[0]
	var bend := (p_end + p_start) * 0.5 + Vector2(0, 6)
	for q in range(1, 6):
		var t := float(q) / 6.0
		pts.append(p_end.lerp(bend, t).lerp(bend.lerp(tip, t), t))
	pts.append(tip)
	for q in range(1, 6):
		var t := float(q) / 6.0
		pts.append(tip.lerp(bend, t).lerp(bend.lerp(p_start, t), t))
	return pts


## The first bubble already placed that r would touch, or an empty rect.
static func _shout_hit(r: Rect2, taken: Array[Rect2]) -> Rect2:
	for o in taken:
		if o.grow(3.0).intersects(r):
			return o
	return Rect2()


## The outline of a speech bubble round r with its tail on tip: a rounded
## box, or (angular) one with its corners cut square.
static func _bubble(r: Rect2, tip: Vector2, angular: bool, _seed: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	# Where the tail leaves the bubble: the bottom edge, toward the speaker.
	var bx := clampf(tip.x, r.position.x + 12.0, r.end.x - 12.0)
	if angular:
		var k := 7.0
		pts.append_array(PackedVector2Array([Vector2(r.position.x + k, r.position.y), Vector2(r.end.x - k, r.position.y),
			Vector2(r.end.x, r.position.y + k), Vector2(r.end.x, r.end.y - k), Vector2(r.end.x - k, r.end.y),
			Vector2(bx + 6.0, r.end.y), tip, Vector2(bx - 5.0, r.end.y),
			Vector2(r.position.x + k, r.end.y), Vector2(r.position.x, r.end.y - k), Vector2(r.position.x, r.position.y + k)]))
		return pts
	var rr := minf(1.5, r.size.y * 0.5)
	var corners := [[Vector2(r.end.x - rr, r.position.y + rr), -PI * 0.5], [Vector2(r.end.x - rr, r.end.y - rr), 0.0],
		[Vector2(r.position.x + rr, r.end.y - rr), PI * 0.5], [Vector2(r.position.x + rr, r.position.y + rr), PI]]
	for ci in 4:
		var cc: Vector2 = corners[ci][0]
		var start: float = corners[ci][1]
		for q in 7:
			pts.append(cc + Vector2.from_angle(start + PI * 0.5 * float(q) / 6.0) * rr)
		if ci == 1:
			# The bottom edge, right to left, with the tail in it.
			pts.append(Vector2(bx + 4.5, r.end.y))
			pts.append(Vector2(tip.x, maxf(tip.y, r.end.y + 7.0)))
			pts.append(Vector2(bx - 4.5, r.end.y))
	return pts


## The coach points at an order of the selection: with troops selected and
## the card on another tab (it was left on BUILD), bring their orders up.
func _sel_tab_for_coach() -> void:
	if not battle.sel_units.is_empty() and (_tab != TAB_SEL or _card_closed):
		_tab = TAB_SEL
		_card_closed = false
		_fill()


## The player's troops on the minimap: a small square round where most of
## them are, as a coach target.
func _minimap_troops() -> Dictionary:
	var wd := battle.world
	if not _minimap.is_visible_in_tree():
		return {}
	var sum := Vector2.ZERO
	var n := 0
	for i in wd.u_top:
		if wd.u_hp[i] > 0 and wd.u_side[i] == battle.side:
			sum += Vector2(wd.u_x[i] + 0.5, wd.u_y[i] + 0.5)
			n += 1
	if n == 0:
		return {}
	var mr := _minimap._map_rect()
	var at := mr.position + (sum / float(n)) / Vector2(wd.w, wd.h) * mr.size
	var sp := _minimap.global_position - global_position + at
	var half := Vector2(24, 24)
	var box := Rect2(sp - half, half * 2.0)
	var whole := Rect2(_minimap.global_position - global_position, _minimap.size)
	box.position = box.position.clamp(whole.position, whole.end - box.size)
	return {"rect": box, "mark": "ui"}


# --- Figures in full: each pill's page --------------------------------------------

const FIG_PAGES := [["funds", "FUNDS", "coin"], ["power", "POWER", "bolt"], ["units", "UNITS", "unit"], ["time", "TIME", "clock"]]


## Opens the figures screen on a pill's page (funds, power, units, time).
## The battle waits while it is open, as it does for research.
func open_figures(key: String) -> void:
	if battle.over:
		return
	battle.sfx.play("click")
	if _figs == null:
		_build_figures()
	_figs_key = key
	_figs.visible = true
	if not battle.paused:
		battle.set_paused(true)
		_figs_paused = true
	if _coach != null:
		move_child(_coach, get_child_count() - 1)
	_fill_figures()


func _close_figures() -> void:
	if _figs == null or not _figs.visible:
		return
	battle.sfx.play("click")
	_figs.visible = false
	if _figs_paused:
		battle.set_paused(false)
		_figs_paused = false


func _build_figures() -> void:
	_figs = Control.new()
	_figs.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_figs.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_figs)
	_figs.add_child(UiKit.backdrop(0.78, 0.6, 2.4, 0.6))
	var m := MarginContainer.new()
	m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right"]:
		m.add_theme_constant_override("margin_" + side, 40)
	m.add_theme_constant_override("margin_top", 24)
	m.add_theme_constant_override("margin_bottom", 24)
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_figs.add_child(m)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiKit.padded(UiKit.flat(Color(0.045, 0.053, 0.058, 0.97), Color(1, 1, 1, 0.1), 10, 1, 16), 24, 18, 24, 20))
	m.add_child(panel)
	UiKit.accent(panel, UiKit.AMBER, 40.0, 12.0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	panel.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 16)
	v.add_child(head)
	_figs_title = UiKit.label("FUNDS", 30, UiKit.INK)
	_figs_title.add_theme_font_override("font", UiKit.title_font())
	head.add_child(_figs_title)
	_figs_status = UiKit.label("", 16, UiKit.DIM)
	_figs_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_figs_status.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_figs_status)
	var close := UiKit.IconButton.new("close", "", Vector2(56, 56))
	close.pressed.connect(_close_figures)
	head.add_child(close)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 0)
	v.add_child(tabs)
	_figs_tabs.clear()
	for pg: Array in FIG_PAGES:
		var key := String(pg[0])
		var tb := Tab.new(String(pg[1]), String(pg[2]))
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tb.pressed.connect(func() -> void:
			battle.sfx.play("click")
			_figs_key = key
			_fill_figures())
		tabs.add_child(tb)
		_figs_tabs[key] = tb
	var rule := ColorRect.new()
	rule.color = Color(1, 1, 1, 0.08)
	rule.custom_minimum_size = Vector2(0, 1)
	v.add_child(rule)
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 24)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(body)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(scroll)
	_figs_list = VBoxContainer.new()
	_figs_list.add_theme_constant_override("separation", 10)
	_figs_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_figs_list)
	var plate := PanelContainer.new()
	plate.add_theme_stylebox_override("panel", UiKit.padded(UiKit.flat(Color(0.03, 0.035, 0.04, 0.9), Color(1, 1, 1, 0.08), 8), 18, 16, 18, 16))
	plate.custom_minimum_size.x = 380
	body.add_child(plate)
	var dv := VBoxContainer.new()
	dv.add_theme_constant_override("separation", 10)
	plate.add_child(dv)
	var dscroll := ScrollContainer.new()
	dscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	dscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	dv.add_child(dscroll)
	_figs_detail = VBoxContainer.new()
	_figs_detail.add_theme_constant_override("separation", 10)
	_figs_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dscroll.add_child(_figs_detail)
	_figs_action = VBoxContainer.new()
	dv.add_child(_figs_action)


func _fill_figures() -> void:
	if _figs == null or not _figs.visible:
		return
	for key: String in _figs_tabs:
		var tb: Tab = _figs_tabs[key]
		tb.visible = shown(key) and (key != "funds" or money_matters()) and (key != "power" or power_matters())
		tb.active = key == _figs_key
		tb.queue_redraw()
	for box: Control in [_figs_list, _figs_detail, _figs_action]:
		_clear_box(box)
	for pg: Array in FIG_PAGES:
		if String(pg[0]) == _figs_key:
			_figs_title.text = String(pg[1])
	match _figs_key:
		"funds":
			_figs_funds()
		"power":
			_figs_power()
		"units":
			_figs_units()
		_:
			_figs_time()


func _figs_set_status(text: String, col: Color) -> void:
	_figs_status.text = text
	_figs_status.add_theme_color_override("font_color", col)


## A titled group of tiles on the page; returns its grid.
func _figs_group(title: String) -> GridContainer:
	if _figs_list.get_child_count() > 0:
		_figs_list.add_child(_vgap(6))
	_figs_list.add_child(UiKit.caption(title, 13, UiKit.DIM))
	var g := GridContainer.new()
	var room := get_viewport_rect().size.x - 80.0 - 48.0 - 380.0 - 24.0 - 14.0
	g.columns = clampi(int((room + 10.0) / 168.0), 2, 5)
	g.add_theme_constant_override("h_separation", 10)
	g.add_theme_constant_override("v_separation", 10)
	g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_figs_list.add_child(g)
	return g


func _figs_tile(g: GridContainer, title: String, value: String, sub: String, pic: Texture2D = null, glyph: String = "",
		col: Color = UiKit.INK, sub_col: Color = UiKit.DIM) -> FigTile:
	var t := FigTile.new()
	t.title = title
	t.value = value
	t.sub = sub
	t.pic = pic
	t.glyph = glyph
	t.value_col = col
	t.sub_col = sub_col
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	g.add_child(t)
	return t


## The page's headline: a caption over one big figure.
func _figs_big(cap: String, figure: String, col: Color) -> void:
	_figs_detail.add_child(UiKit.caption(cap, 13, UiKit.DIM))
	var v := UiKit.label(figure, 46, col, true)
	v.add_theme_font_override("font", UiKit.num())
	_figs_detail.add_child(v)


func _figs_meter(k: float, col: Color) -> void:
	var mt := Meter.new(6.0)
	mt.color = col
	mt.value = clampf(k, 0.0, 1.0)
	mt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_figs_detail.add_child(mt)


func _figs_text(t: String, col: Color = Color(UiKit.INK, 0.9)) -> void:
	var l := UiKit.label(t, 16, col)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 340
	_figs_detail.add_child(l)


## A row of small captioned figures: [caption, figure, colour?] each.
func _figs_facts(facts: Array) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 26)
	_figs_detail.add_child(row)
	for f: Array in facts:
		var fv := VBoxContainer.new()
		fv.add_theme_constant_override("separation", -2)
		fv.add_child(UiKit.caption(String(f[0]), 13, UiKit.DIM))
		var c: Color = f[2] if f.size() > 2 else UiKit.INK
		var val := UiKit.label(String(f[1]), 22, c, true)
		val.add_theme_font_override("font", UiKit.num())
		fv.add_child(val)
		row.add_child(fv)


## The page's one action, or the reason it cannot be taken.
func _figs_button(text: String, why: String, act: Callable) -> void:
	var go := UiKit.primary(text if why == "" else why.to_upper(), 19, Vector2(0, 62))
	go.disabled = why != ""
	go.pressed.connect(act)
	_figs_action.add_child(go)


## Closes the screen and starts placing a building from the BUILD tab.
func _figs_place(type: int) -> void:
	_close_figures()
	_tab = TAB_BUILD
	_card_closed = false
	_fill()
	battle.begin_place(type)


func _figs_funds() -> void:
	var wd := battle.world
	var s := battle.side
	var tps := Tables.TICKS_PER_SEC
	var every := Tables.PAYOUT_TICKS / tps
	var left := Tables.PAYOUT_TICKS - wd.tick % Tables.PAYOUT_TICKS
	var in_secs := (left + tps - 1) / tps
	var next := wd.next_payout(s)
	_figs_set_status("Next payout  +%d in %ds" % [next, in_secs], UiKit.GREEN)
	var g := _figs_group("INCOME  ·  EVERY %d SECONDS" % every)
	var shares := wd.payout_shares(s)
	for k in shares.size():
		_figs_tile(g, "High Command" if k == 0 else "High Command %d" % (k + 1), "+%d" % shares[k],
			"EACH PAYOUT" if k == 0 else "LESS FOR EACH MORE", Icons.buildings.get(Tables.B_HQ), "", UiKit.GREEN)
	var bonus := wd.s_mods[s][Tables.M_PAYOUT_PCT]
	if bonus > 0:
		_figs_tile(g, "Research", "+%d%%" % bonus, "ON EVERY PAYOUT", null, "flask", UiKit.GREEN)
	if shares.is_empty():
		_figs_tile(g, "No High Command", "0", "NO INCOME", null, "alert", UiKit.RED)
	var a := _figs_group("THIS BATTLE")
	_figs_tile(a, "Earned", UiKit.money(wd.s_earned[s]), "FROM PAYOUTS", null, "coin", UiKit.AMBER)
	_figs_tile(a, "Destroyed", UiKit.money(wd.s_kill_value[s]), "ENEMY VALUE", null, "def", UiKit.INK)
	_figs_tile(a, "Lost", UiKit.money(wd.s_lost_value[s]), "YOUR VALUE", null, "alert", UiKit.RED if wd.s_lost_value[s] > 0 else UiKit.INK)
	_figs_big("FUNDS", UiKit.money(wd.s_money[s]), UiKit.INK)
	_figs_meter(1.0 - float(left) / float(Tables.PAYOUT_TICKS), Color(UiKit.AMBER, 0.85))
	_figs_facts([["Next payout", "+%d" % next, UiKit.GREEN], ["In", "%ds" % in_secs], ["Most held", UiKit.money(Tables.MONEY_CAP)]])
	_figs_text("Your High Command pays every %d seconds. Funds stop growing at %s, so spend them: barracks, factories and research all wait on money." % [every, UiKit.money(Tables.MONEY_CAP)], UiKit.DIM)


func _figs_power() -> void:
	var wd := battle.world
	var s := battle.side
	var demand := wd.energy_demand(s)
	var supply := wd.s_supply[s]
	var short := demand - supply
	var n := Tables.BUILDINGS.size()
	var have := PackedInt32Array()
	var off := PackedInt32Array()
	var waiting := PackedInt32Array()
	have.resize(n)
	off.resize(n)
	waiting.resize(n)
	var plant_sites := 0
	for b in wd.b_top:
		if wd.b_hp[b] <= 0 or wd.b_side[b] != s:
			continue
		var t := wd.b_type[b]
		if t == Tables.B_POWER and wd.b_done[b] == 0:
			plant_sites += 1
			continue
		have[t] += 1
		if wd.b_done[b] != 0 and wd.bc_energy[t] > 0 and wd.b_powered[b] == 0:
			off[t] += 1
		if wd.waits_for_power(b):
			waiting[t] += 1
	if short > 0:
		_figs_set_status("Short by %d" % short, UiKit.RED)
	else:
		_figs_set_status("%d spare" % -short, UiKit.GREEN)
	var plant := Tables.PLANT_POWER + wd.s_mods[s][Tables.M_PLANT_POWER]
	var sup := _figs_group("SUPPLY")
	if have[Tables.B_HQ] > 0:
		_figs_tile(sup, "High Command", "+%d" % (Tables.HQ_POWER * have[Tables.B_HQ]), "BUILT IN", Icons.buildings.get(Tables.B_HQ), "", UiKit.CYAN)
	var psub := "%d BUILT" % have[Tables.B_POWER]
	if plant_sites > 0:
		psub += "  ·  %d GOING UP" % plant_sites
	_figs_tile(sup, "Power Plant", "+%d" % (plant * have[Tables.B_POWER]), psub, Icons.buildings.get(Tables.B_POWER), "", UiKit.CYAN)
	var use := _figs_group("DEMAND")
	var any := false
	for t in n:
		var e := wd.bc_energy[t]
		if have[t] == 0 or e <= 0:
			continue
		any = true
		var sub := "%d × %d EACH" % [have[t], e]
		var sc := UiKit.DIM
		if off[t] > 0:
			sub = "%d SWITCHED OFF" % off[t]
			sc = UiKit.RED
		elif waiting[t] > 0:
			sub = "%d SITE%s WAITING" % [waiting[t], "S" if waiting[t] > 1 else ""]
			sc = UiKit.AMBER
		_figs_tile(use, String(Tables.BUILDINGS[t].get("short", Tables.BUILDINGS[t]["name"])), "-%d" % (e * have[t]), sub,
			Icons.buildings.get(t), "", UiKit.INK, sc)
	if not any:
		use.add_child(UiKit.label("Nothing draws power yet.", 16, UiKit.DIM))
	_figs_big("USED / SUPPLIED", "%d / %d" % [demand, supply], UiKit.RED if short > 0 else UiKit.INK)
	_figs_meter(float(demand) / float(maxi(1, supply)), UiKit.RED if short > 0 else UiKit.CYAN)
	_figs_facts([["Supplied", str(supply), UiKit.CYAN], ["Used", str(demand)], ["Short" if short > 0 else "Spare", str(absi(short)), UiKit.RED if short > 0 else UiKit.GREEN]])
	if short > 0:
		_figs_text("You are short by %d. The newest buildings switch off first: their guns stop and their production slows, and building sites wait. A Power Plant gives %d." % [short, plant], UiKit.AMBER)
	else:
		_figs_text("Each Power Plant gives %d. When use passes supply, the newest buildings switch off first, so build plants ahead of barracks and guns." % plant, UiKit.DIM)
	var why := ""
	if not wd.building_allowed(s, Tables.B_POWER) or not shown("tab_build"):
		why = "Not in this operation"
	_figs_button("BUILD POWER PLANT  ·  %s" % UiKit.money(wd.price_building(s, Tables.B_POWER)), why,
		func() -> void: _figs_place(Tables.B_POWER))


func _figs_units() -> void:
	var wd := battle.world
	var s := battle.side
	var cap := wd.unit_cap(s)
	var count := wd.s_units[s]
	if count >= cap:
		_figs_set_status("Unit limit reached", UiKit.AMBER)
	else:
		_figs_set_status("Room for %d more" % (cap - count), UiKit.DIM)
	var by := PackedInt32Array()
	by.resize(Tables.UNITS.size())
	for u in wd.u_top:
		if wd.u_hp[u] > 0 and wd.u_side[u] == s:
			by[wd.u_cls[u]] += 1
	var army := _figs_group("IN THE FIELD")
	var any := false
	for c in Tables.UNITS.size():
		if by[c] == 0:
			continue
		any = true
		_figs_tile(army, String(Tables.UNITS[c]["name"]), "×%d" % by[c], "", Icons.units.get(c))
	if not any:
		army.add_child(UiKit.label("No units in the field.", 16, UiKit.DIM))
	var posts := 0
	for b in wd.b_top:
		if wd.b_hp[b] > 0 and wd.b_side[b] == s and wd.b_type[b] == Tables.B_POST and wd.b_done[b] != 0:
			posts += 1
	var post_cap := wd.building_cap(s, Tables.B_POST)
	var lim := _figs_group("UNIT LIMIT")
	_figs_tile(lim, "High Command", "%d" % Tables.UNIT_CAP, "FIELDS", Icons.buildings.get(Tables.B_HQ))
	_figs_tile(lim, "Command Post", "+%d" % Tables.POST_UNIT_CAP, "%d OF %d BUILT" % [posts, post_cap], Icons.buildings.get(Tables.B_POST), "",
		UiKit.GREEN if posts > 0 else UiKit.INK)
	var res_cap := wd.s_mods[s][Tables.M_UNIT_CAP]
	if res_cap > 0:
		_figs_tile(lim, "Research", "+%d" % res_cap, "DONE", null, "flask", UiKit.GREEN)
	var base := _figs_group("BASE LIMITS  ·  A COMMAND POST ADDS HALF AGAIN")
	for t: int in Tables.BUILD_ORDER:
		if int(Tables.BUILDINGS[t].get("per_centre", 0)) <= 0 or not _offered(t):
			continue
		var bc := wd.building_cap(s, t)
		var bh := wd.building_count(s, t)
		var full := bh >= bc
		_figs_tile(base, String(Tables.BUILDINGS[t].get("short", Tables.BUILDINGS[t]["name"])), "%d/%d" % [bh, bc],
			"FULL" if full else "%d MORE" % (bc - bh), Icons.buildings.get(t), "", UiKit.AMBER if full else UiKit.INK,
			UiKit.AMBER if full else UiKit.DIM)
	_figs_big("IN THE FIELD / LIMIT", "%d / %d" % [count, cap], UiKit.AMBER if count >= cap else UiKit.INK)
	_figs_meter(float(count) / float(maxi(1, cap)), UiKit.AMBER if count >= cap else UiKit.GREEN)
	_figs_facts([["In the field", str(count)], ["Limit", str(cap)], ["Most", str(Tables.UNIT_CAP_MAX)]])
	var per_b := int(Tables.BUILDINGS[Tables.B_BARRACKS]["per_centre"])
	var per_w := int(Tables.BUILDINGS[Tables.B_WORKS]["per_centre"])
	_figs_text("Your High Command fields %d. A Command Post adds %d, and half again of every building limit: %d barracks become %d, %d factories %d. You may hold one Command Post." % [
		Tables.UNIT_CAP, Tables.POST_UNIT_CAP, per_b, per_b + per_b / 2, per_w, per_w + per_w / 2], UiKit.DIM)
	var why := ""
	if not wd.building_allowed(s, Tables.B_POST) or not shown("tab_build"):
		why = "Not in this operation"
	elif not wd.building_unlocked(s, Tables.B_POST):
		why = "Needs a %s first" % Tables.BUILDINGS[wd.bc_needs[Tables.B_POST]]["name"]
	elif not wd.under_cap(s, Tables.B_POST):
		why = "One Command Post at most"
	_figs_button("BUILD COMMAND POST  ·  %s" % UiKit.money(wd.price_building(s, Tables.B_POST)), why,
		func() -> void: _figs_place(Tables.B_POST))


func _figs_time() -> void:
	var wd := battle.world
	var s := battle.side
	var secs := battle.elapsed_seconds()
	var m := wd.mission
	var timer_left := -1
	if m != null and m.flags.has("timer_until"):
		timer_left = maxi(0, (int(m.flags["timer_until"]) - wd.tick) / Tables.TICKS_PER_SEC)
	if timer_left > 0:
		_figs_set_status("%s %s" % [String(m.flags.get("timer_text", "Time left")), Campaign.clock(timer_left)], UiKit.AMBER)
	else:
		_figs_set_status("Battle time %s" % Campaign.clock(secs), UiKit.DIM)
	if m != null and not m.objectives.is_empty():
		_figs_list.add_child(UiKit.caption("OBJECTIVES", 13, UiKit.DIM))
		for o: Dictionary in m.objectives:
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 10)
			var done := bool(o["done"])
			var failed := bool(o["failed"])
			var mark := UiKit.label("✓" if done else ("✗" if failed else "◆"), 18, UiKit.GREEN if done else (UiKit.RED if failed else UiKit.AMBER), true)
			mark.custom_minimum_size.x = 18
			row.add_child(mark)
			var t := UiKit.label(String(o["text"]), 18, Color(UiKit.INK, 0.5) if done or failed else UiKit.INK)
			t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(t)
			_figs_list.add_child(row)
	var par := -1
	if battle.mode == "campaign" and battle.level_id != "":
		par = int(Campaign.level(battle.level_id).get("par", 600))
		var g := _figs_group("STARS FOR A WIN")
		for k in 3:
			var need := par if k == 0 else (par * 3 / 2 if k == 1 else -1)
			var tile := _figs_tile(g, ["Three stars", "Two stars", "One star"][k], Campaign.clock(need) if need > 0 else "ANY",
				("%s LEFT" % Campaign.clock(need - secs)) if need > secs else ("PASSED" if need > 0 else "ALWAYS"))
			tile.stars = 3 - k
			if need > 0 and need <= secs:
				tile.sub_col = UiKit.RED
	var rec := _figs_group("RECORD")
	_figs_tile(rec, "Trained", str(wd.s_built[s]), "UNITS", null, "army")
	_figs_tile(rec, "Destroyed", str(wd.s_kills[s]), "ENEMY", null, "def", UiKit.GREEN)
	_figs_tile(rec, "Lost", str(wd.s_lost[s]), "YOURS", null, "alert", UiKit.RED if wd.s_lost[s] > 0 else UiKit.INK)
	_figs_big("BATTLE TIME", Campaign.clock(secs), UiKit.INK)
	if timer_left > 0:
		_figs_facts([[String(m.flags.get("timer_text", "Time left")).trim_suffix(":"), Campaign.clock(timer_left), UiKit.AMBER]])
	if par > 0:
		_figs_meter(float(secs) / float(par), UiKit.GREEN if secs <= par else UiKit.AMBER)
		_figs_facts([["Par", Campaign.clock(par)], ["Two stars", Campaign.clock(par * 3 / 2)]])
		_figs_text("Win by par for three stars, within half as long again for two. Time counts most in the score.", UiKit.DIM)
	else:
		_figs_text("Destroy the enemy High Command to win.", UiKit.DIM)


## One figure on the figures screen: a picture (or a glyph, or stars), its
## name, its figure and a line under it.
class FigTile:
	extends Control
	var title: String = ""
	var value: String = ""
	var sub: String = ""
	var pic: Texture2D
	var glyph: String = ""
	var stars: int = 0
	var value_col: Color = UiKit.INK
	var sub_col: Color = UiKit.DIM

	func _init() -> void:
		custom_minimum_size = Vector2(158, 136)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var rect := Rect2(Vector2.ZERO, size)
		draw_style_box(UiKit.flat(Color(0.07, 0.085, 0.09, 0.95), Color(1, 1, 1, 0.1), 6, 1), rect)
		var well := Rect2(Vector2(8, 8), Vector2(size.x - 16, size.y - 60))
		if pic != null:
			var side := minf(well.size.x, well.size.y) + 8.0
			draw_texture_rect(pic, Rect2(well.get_center() - Vector2(side, side) * 0.5, Vector2(side, side)), false)
		elif stars > 0:
			for k in 3:
				MenuKit.star(self, well.get_center() + Vector2((k - 1) * 28.0, 0), 11.0, UiKit.AMBER if k < stars else Color(0.4, 0.44, 0.46), k < stars)
		elif glyph != "":
			UiKit.draw_icon(self, glyph, well.get_center(), 34.0, Color(value_col, 0.8))
		var nf := UiKit.num()
		var vw := nf.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, 21).x
		var base := size.y - 30.0
		draw_string(nf, Vector2(size.x - 10.0 - vw, base + 1.0), value, HORIZONTAL_ALIGNMENT_LEFT, -1, 21, value_col)
		draw_string(UiKit.semi(), Vector2(10, base), title, HORIZONTAL_ALIGNMENT_LEFT, maxf(20.0, size.x - 26.0 - vw), 15, UiKit.INK)
		if sub != "":
			draw_string(UiKit.caps(), Vector2(10, size.y - 10.0), sub, HORIZONTAL_ALIGNMENT_LEFT, size.x - 20.0, 12, sub_col)


# --- Research: a screen of its own --------------------------------------------------

## Opens or closes the research screen.
func _toggle_research() -> void:
	if _res != null and _res.visible:
		_close_research()
	else:
		_open_research()


## The research screen over the battle, which waits while it is open: tabs
## for the five groups, each project with its picture and state, and the one
## chosen explained in full with START RESEARCH under it.
func _open_research() -> void:
	if battle.over:
		return
	battle.sfx.play("click")
	if _res == null:
		_build_research()
	_res.visible = true
	if not battle.paused:
		battle.set_paused(true)
		_res_paused = true
	if _coach != null:
		move_child(_coach, get_child_count() - 1)
	battle.note_ui("research_open")
	# Open on the project under way, or the first one that can be started.
	var wd := battle.world
	_res_pick = -1
	for r in Tables.RESEARCH.size():
		if wd.research_allowed(battle.side, r) and wd.s_research[battle.side][r] == 1:
			_res_pick = r
	if _res_pick < 0:
		for r in Tables.RESEARCH.size():
			if wd.research_allowed(battle.side, r) and wd.s_research[battle.side][r] == 0:
				_res_pick = r
				break
	if _res_pick >= 0:
		_res_group = int(Tables.RESEARCH[_res_pick]["group"])
	_fill_research_screen()


func _close_research() -> void:
	if _res == null:
		return
	battle.sfx.play("click")
	_res.visible = false
	if _res_paused:
		battle.set_paused(false)
		_res_paused = false
	battle.note_ui("research_closed")


func _build_research() -> void:
	_res = Control.new()
	_res.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_res.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_res)
	_res.add_child(UiKit.backdrop(0.78, 0.6, 2.4, 0.6))
	var m := MarginContainer.new()
	m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right"]:
		m.add_theme_constant_override("margin_" + side, 40)
	m.add_theme_constant_override("margin_top", 24)
	m.add_theme_constant_override("margin_bottom", 24)
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_res.add_child(m)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiKit.padded(UiKit.flat(Color(0.045, 0.053, 0.058, 0.97), Color(1, 1, 1, 0.1), 10, 1, 16), 24, 18, 24, 20))
	m.add_child(panel)
	UiKit.accent(panel, UiKit.AMBER, 40.0, 12.0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	panel.add_child(v)
	# Head: the title, the project under way, CLOSE.
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 16)
	v.add_child(head)
	var title := UiKit.label("RESEARCH", 30, UiKit.INK)
	title.add_theme_font_override("font", UiKit.title_font())
	head.add_child(title)
	_res_status = UiKit.label("", 16, UiKit.CYAN)
	_res_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_res_status.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_res_status)
	var close := UiKit.IconButton.new("close", "", Vector2(56, 56))
	close.pressed.connect(_close_research)
	head.add_child(close)
	# The groups as tabs.
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 0)
	v.add_child(tabs)
	_res_tabs.clear()
	for g in Tables.RESEARCH_GROUPS.size():
		var gi: Dictionary = Tables.RESEARCH_GROUPS[g]
		var tb := Tab.new(String(gi["name"]).to_upper(), String(gi["icon"]).trim_prefix("@"))
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tb.pressed.connect(func() -> void:
			battle.sfx.play("click")
			_res_group = g
			_res_pick = -1
			for r in Tables.RESEARCH.size():
				if int(Tables.RESEARCH[r]["group"]) == g and battle.world.research_allowed(battle.side, r):
					_res_pick = r
					break
			_fill_research_screen())
		tabs.add_child(tb)
		_res_tabs.append(tb)
	var rule := ColorRect.new()
	rule.color = Color(1, 1, 1, 0.08)
	rule.custom_minimum_size = Vector2(0, 1)
	v.add_child(rule)
	# Body: the projects on the left, the chosen one on the right.
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 24)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(body)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(scroll)
	_res_grid = GridContainer.new()
	_res_grid.columns = 3
	_res_grid.add_theme_constant_override("h_separation", 10)
	_res_grid.add_theme_constant_override("v_separation", 10)
	_res_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_res_grid)
	var detail_plate := PanelContainer.new()
	detail_plate.add_theme_stylebox_override("panel", UiKit.padded(UiKit.flat(Color(0.03, 0.035, 0.04, 0.9), Color(1, 1, 1, 0.08), 8), 18, 16, 18, 16))
	detail_plate.custom_minimum_size.x = 380
	body.add_child(detail_plate)
	# What the project is scrolls if a short screen needs it; the action
	# stays at the foot.
	var dv := VBoxContainer.new()
	dv.add_theme_constant_override("separation", 10)
	detail_plate.add_child(dv)
	var dscroll := ScrollContainer.new()
	dscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	dscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	dv.add_child(dscroll)
	_res_detail = VBoxContainer.new()
	_res_detail.add_theme_constant_override("separation", 8)
	_res_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dscroll.add_child(_res_detail)
	_res_action = VBoxContainer.new()
	dv.add_child(_res_action)


## A project's picture: the unit it gives or improves, or the building it
## works on.
func _res_picture(r: int) -> Texture2D:
	var rr: Dictionary = Tables.RESEARCH[r]
	var unlock := int(rr["unlock"])
	if unlock >= 0:
		return Icons.units.get(unlock)
	var by_key := {
		"vests": [0, Tables.U_RIFLES], "medics": [0, Tables.U_RIFLES], "drills": [0, Tables.U_RIFLES], "ap": [0, Tables.U_ROCKETS], "optics": [0, Tables.U_MARKSMEN],
		"engines": [0, Tables.U_SCOUT], "plating": [0, Tables.U_TANK], "workshops": [0, Tables.U_IFV], "loaders": [0, Tables.U_TANK], "shells": [0, Tables.U_TANK],
		"rails": [0, Tables.U_ARTY], "signals": [1, Tables.B_POST], "prefab": [1, Tables.B_BARRACKS], "concrete": [1, Tables.B_HQ], "walls": [1, Tables.B_WALL],
		"rangefinders": [1, Tables.B_TURRET], "belts": [1, Tables.B_BUNKER], "grid": [1, Tables.B_POWER], "contracts": [1, Tables.B_HQ],
		"salvage": [1, Tables.B_WORKS], "drill": [1, Tables.B_BARRACKS], "assembly": [1, Tables.B_WORKS],
	}
	var pick: Array = by_key.get(String(rr["key"]), [])
	if pick.is_empty():
		return null
	return (Icons.units if int(pick[0]) == 0 else Icons.buildings).get(int(pick[1]))


## The Research Lab a project would run in, or -1.
func _res_lab() -> int:
	var wd := battle.world
	for b in wd.b_top:
		if wd.b_hp[b] > 0 and wd.b_side[b] == battle.side and wd.b_type[b] == Tables.B_LAB and wd.b_done[b] != 0:
			return b
	return -1


## 0 available, 1 under way, 2 done, 3 locked (no lab, or a project first).
func _res_state(r: int) -> int:
	var wd := battle.world
	var st := wd.s_research[battle.side][r]
	if st == 2 or st == 1:
		return st
	var needs := int(Tables.RESEARCH[r]["needs"])
	if _res_lab() < 0 or (needs >= 0 and wd.s_research[battle.side][needs] != 2):
		return 3
	return 0


## What the research screen shows, as one number: it is drawn again only
## when this changes.
func _res_sig() -> int:
	var wd := battle.world
	return [wd.tick, wd.s_money[battle.side], wd.s_research[battle.side], _res_group, _res_pick, _res_lab(), get_viewport_rect().size].hash()


func _fill_research_screen() -> void:
	if _res == null or not _res.visible:
		return
	_res_seen = _res_sig()
	var wd := battle.world
	var side := battle.side
	for g in _res_tabs.size():
		var any := false
		for r in Tables.RESEARCH.size():
			if int(Tables.RESEARCH[r]["group"]) == g and wd.research_allowed(side, r):
				any = true
		_res_tabs[g].visible = any
		(_res_tabs[g] as Tab).active = g == _res_group
		_res_tabs[g].queue_redraw()
	# The project under way, in the head.
	_res_status.text = ""
	for r in Tables.RESEARCH.size():
		if wd.s_research[side][r] == 1:
			_res_status.text = "In the lab: %s  ·  %d%%" % [Tables.RESEARCH[r]["name"], int(battle.progress_of(100 + r) * 100.0)]
	if _res_status.text == "" and _res_lab() < 0:
		_res_status.text = "Build a Research Lab to start research"
		_res_status.add_theme_color_override("font_color", UiKit.AMBER)
	else:
		_res_status.add_theme_color_override("font_color", UiKit.CYAN)
	_clear_box(_res_grid)
	_res_grid.columns = 3 if get_viewport_rect().size.x > 1000.0 else 2
	for r in Tables.RESEARCH.size():
		if int(Tables.RESEARCH[r]["group"]) != _res_group or not wd.research_allowed(side, r):
			continue
		var card := ResCard.new()
		card.r = r
		card.title = String(Tables.RESEARCH[r]["name"])
		card.pic = _res_picture(r)
		card.state = _res_state(r)
		card.cost = wd.research_cost(side, r)
		card.affordable = wd.s_money[side] >= card.cost
		card.progress = battle.progress_of(100 + r) if card.state == 1 else -1.0
		card.chosen = r == _res_pick
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.pressed.connect(func() -> void:
			battle.sfx.play("click")
			_res_pick = r
			_fill_research_screen())
		_res_grid.add_child(card)
	_fill_research_detail()


## The chosen project in full: picture, what it does, price, time, what it
## needs, and START RESEARCH (or why it cannot start).
func _fill_research_detail() -> void:
	_clear_box(_res_detail)
	_clear_box(_res_action)
	if _res_pick < 0:
		_res_detail.add_child(UiKit.label("Pick a project to read about it.", 17, UiKit.DIM))
		return
	var wd := battle.world
	var side := battle.side
	var r := _res_pick
	var rr: Dictionary = Tables.RESEARCH[r]
	var pic := TextureRect.new()
	pic.texture = _res_picture(r)
	pic.custom_minimum_size = Vector2(0, 150 if get_viewport_rect().size.y > 700.0 else 92)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_res_detail.add_child(pic)
	var name_l := UiKit.label(String(rr["name"]).to_upper(), 24, UiKit.INK)
	name_l.add_theme_font_override("font", UiKit.title_font())
	name_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_res_detail.add_child(name_l)
	_res_detail.add_child(UiKit.caption(String(Tables.RESEARCH_GROUPS[int(rr["group"])]["name"]), 13, UiKit.DIM))
	var text := Tables.research_text(r)
	var unlock := int(rr["unlock"])
	if unlock >= 0:
		text = ("Lets you train the %s. " % Tables.UNITS[unlock]["name"]) + text
	var note := _upgrade_note(r).strip_edges()
	var desc := UiKit.label(text.strip_edges() + (("\n" + note) if note != "" else ""), 16, Color(UiKit.INK, 0.9))
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.custom_minimum_size.x = 340
	_res_detail.add_child(desc)
	var facts := HBoxContainer.new()
	facts.add_theme_constant_override("separation", 26)
	_res_detail.add_child(facts)
	for f: Array in [["Cost", UiKit.money(wd.research_cost(side, r))], ["Time", Campaign.clock(int(rr["time"]) / Tables.TICKS_PER_SEC)]]:
		var fv := VBoxContainer.new()
		fv.add_theme_constant_override("separation", -2)
		fv.add_child(UiKit.caption(String(f[0]), 13, UiKit.DIM))
		var val := UiKit.label(String(f[1]), 22, UiKit.INK, true)
		val.add_theme_font_override("font", UiKit.num())
		fv.add_child(val)
		facts.add_child(fv)
	var needs := int(rr["needs"])
	if needs >= 0:
		var ok := wd.s_research[side][needs] == 2
		_res_detail.add_child(UiKit.label(("Needs %s" % Tables.RESEARCH[needs]["name"]) + ("  ✓" if ok else ""), 15, UiKit.GREEN if ok else UiKit.AMBER))
	# The action, or why there is none.
	var st := _res_state(r)
	var cap := "START RESEARCH"
	var why := ""
	if st == 2:
		cap = "RESEARCHED"
	elif st == 1:
		cap = "IN THE LAB  ·  %d%%" % int(battle.progress_of(100 + r) * 100.0)
	elif _res_lab() < 0:
		why = "Build a Research Lab first"
	elif needs >= 0 and wd.s_research[side][needs] != 2:
		why = "Research %s first" % Tables.RESEARCH[needs]["name"]
	else:
		why = wd.research_error(side, _res_lab(), r)
	var go := UiKit.primary(cap if why == "" else why.to_upper(), 19, Vector2(0, 62))
	go.disabled = st != 0 or why != ""
	go.pressed.connect(func() -> void:
		battle.research(r)
		# The battle stands still behind this screen: the order takes effect
		# now, as the next step would first, so the screen shows it.
		if battle.paused:
			battle.world.apply_orders()
		battle.note_ui("research_started")
		_fill_research_screen())
	_res_action.add_child(go)


## One project on the research screen: its picture, name and price, ticked
## when done, a bar while under way, a lock while it cannot start.
class ResCard:
	extends Button
	var r: int = -1
	var title: String = ""
	var pic: Texture2D
	var state: int = 0
	var cost: int = 0
	var affordable: bool = true
	var progress: float = -1.0
	var chosen: bool = false

	func _init() -> void:
		flat = true
		text = ""
		focus_mode = Control.FOCUS_NONE
		custom_minimum_size = Vector2(170, 150)
		mouse_entered.connect(queue_redraw)
		mouse_exited.connect(queue_redraw)

	func _draw() -> void:
		var rect := Rect2(Vector2.ZERO, size)
		var edge := UiKit.AMBER if chosen else (Color(1, 1, 1, 0.22) if is_hovered() else Color(1, 1, 1, 0.1))
		draw_style_box(UiKit.flat(Color(0.07, 0.085, 0.09, 0.95) if not chosen else Color(0.16, 0.125, 0.05, 0.95), edge, 6, 2 if chosen else 1), rect)
		var well := Rect2(Vector2(8, 8), Vector2(size.x - 16, size.y - 52))
		var fade := 0.35 if state == 3 else 1.0
		if pic != null:
			var side := minf(well.size.x, well.size.y) + 10.0
			draw_texture_rect(pic, Rect2(well.get_center() - Vector2(side, side) * 0.5, Vector2(side, side)), false, Color(fade, fade, fade, 0.5 + fade * 0.5))
		var f := UiKit.semi()
		draw_string(f, Vector2(10, size.y - 26), title, HORIZONTAL_ALIGNMENT_LEFT, size.x - 20, 15, Color(UiKit.INK, 0.4 + 0.6 * fade))
		var sub := ""
		var sub_col := UiKit.DIM
		match state:
			2:
				sub = "RESEARCHED"
				sub_col = UiKit.GREEN
			1:
				sub = "IN THE LAB  %d%%" % int(progress * 100.0)
				sub_col = UiKit.CYAN
			3:
				sub = "LOCKED"
			_:
				sub = UiKit.money(cost)
				sub_col = UiKit.AMBER if affordable else UiKit.RED
		draw_string(UiKit.caps(), Vector2(10, size.y - 9), sub, HORIZONTAL_ALIGNMENT_LEFT, size.x - 20, 13, sub_col)
		if state == 1 and progress >= 0.0:
			draw_rect(Rect2(Vector2(8, size.y - 44), Vector2((size.x - 16) * clampf(progress, 0.0, 1.0), 3)), UiKit.CYAN)
		if state == 2:
			var dc := Vector2(size.x - 18, 18)
			draw_circle(dc, 11.0, Color(0.05, 0.16, 0.08, 0.95), true, -1.0, true)
			draw_polyline(PackedVector2Array([dc + Vector2(-5, 0.5), dc + Vector2(-1.5, 4), dc + Vector2(5.5, -4)]), UiKit.GREEN, 2.6, true)
		elif state == 3:
			UiKit.draw_icon(self, "lock", Vector2(size.x - 18, 18), 14.0, UiKit.DIM)
