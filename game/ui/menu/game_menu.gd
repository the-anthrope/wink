class_name GameMenu
extends Control
## The front end: a stack of screens (main, campaign, briefing, skirmish,
## settings) over the live battle the root keeps running behind it. Owns
## the way between screens (short slides and fades, Esc and the Android back
## button go back one step), the shared look (scrims, margins, header) and
## the player's choices. It never starts a battle itself: it asks the root
## with start_requested(cfg).

signal start_requested(cfg: Dictionary)
signal quit_requested

const SCREEN_PATH := "res://ui/menu/%s_screen.gd"
const MAP_NAME := "Black Soil"

## --fake-progress: a believable record for pictures of the menu. Nothing
## is written to the profile.
const FAKE_BEST := {
	"t1": {"time": 196, "score": 3140, "stars": 3, "difficulty": 1},
	"t2": {"time": 371, "score": 2290, "stars": 2, "difficulty": 1},
	"m1": {"time": 1012, "score": 5480, "stars": 2, "difficulty": 2},
	"m2": {"time": 1137, "score": 12740, "stars": 3, "difficulty": 1},
}
const FAKE_SAVE := {"mode": "campaign", "level_id": "m3", "level": 1, "party": 0, "tick": 7610, "title": "The Dry Valley"}

var sfx: Sfx
var fake: bool = false        ## Pretend progress (see FAKE_BEST).
var fake_save: bool = false   ## Pretend there is a battle to continue.
var no_save: bool = false     ## Pretend there is none.
var stack: Array = []         ## [[screen, argument], ...], the top is shown.
var current: Control

var _scrim_main: Control
var _scrim_sub: Control
var _layer: Control
var _blocker: Control
var _modal: Control
var _fake_best: Dictionary = {}
var _fake_skipped: bool = false


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fake_best = FAKE_BEST.duplicate(true)
	_scrim_main = _make_main_scrim()
	add_child(_scrim_main)
	_scrim_sub = _make_sub_scrim()
	_scrim_sub.modulate.a = 0.0
	add_child(_scrim_sub)
	_layer = _full(Control.new())
	add_child(_layer)
	_blocker = _full(Control.new())
	_blocker.mouse_filter = Control.MOUSE_FILTER_STOP
	_blocker.visible = false
	add_child(_blocker)


# --- Settings ---------------------------------------------------------------

## Sound, music and vibration from the profile, applied at once.
static func apply_settings(fx: Sfx) -> void:
	UiKit.haptics = bool(Profile.get_setting("vibration", true))
	Stage.apply_frame_cap()
	if fx != null:
		fx.enabled = bool(Profile.get_setting("sound", true))
		fx.music(bool(Profile.get_setting("music", true)))


## Music on, if the player wants it.
static func play_music(fx: Sfx) -> void:
	if fx != null:
		fx.music(bool(Profile.get_setting("music", true)))


func setting(key: String, default: Variant) -> Variant:
	return Profile.get_setting(key, default)


func set_setting(key: String, value: Variant) -> void:
	Profile.set_setting(key, value)
	apply_settings(sfx)


func party() -> int:
	return clampi(int(Profile.get_setting("party", 0)), 0, 1)


func difficulty(key: String) -> int:
	return clampi(int(Profile.get_setting(key, 1)), 0, Tables.AI_LEVELS.size() - 1)


# --- Progress (through here, so --fake-progress can stand in) ---------------

func won(id: String) -> bool:
	return _fake_best.has(id) if fake else Profile.won(id)


func best(id: String) -> Dictionary:
	if fake:
		return _fake_best.get(id, {})
	return Profile.best(id)


func unlocked_index() -> int:
	if not fake:
		return Profile.unlocked_index()
	var top := 0
	for i in Campaign.LEVELS.size():
		if won(String(Campaign.LEVELS[i]["id"])):
			top = maxi(top, i + 1)
	if _fake_skipped:
		top = maxi(top, Campaign.first_mission())
	return mini(top, Campaign.LEVELS.size() - 1)


func is_unlocked(i: int) -> bool:
	return i >= 0 and i <= unlocked_index()


## The level to play next: the first open level not yet won, or -1 when
## every level is won.
func next_level() -> int:
	for i in unlocked_index() + 1:
		if not won(String(Campaign.LEVELS[i]["id"])):
			return i
	return -1


## True when the saved battle is this campaign level.
func saved_here(id: String) -> bool:
	var meta := save_meta()
	return String(meta.get("mode", "")) == "campaign" and String(meta.get("level_id", "")) == id


func won_count() -> int:
	var n := 0
	for l: Dictionary in Campaign.LEVELS:
		if won(String(l["id"])):
			n += 1
	return n


func star_count() -> int:
	var n := 0
	for l: Dictionary in Campaign.LEVELS:
		n += int(best(String(l["id"])).get("stars", 0))
	return n


## Skipping training is offered until the first story mission is open.
func can_skip_training() -> bool:
	return unlocked_index() < Campaign.first_mission()


func skip_training() -> void:
	if fake:
		_fake_skipped = true
	else:
		Profile.skip_tutorial()


func reset_progress() -> void:
	if fake:
		_fake_best.clear()
		_fake_skipped = false
	else:
		Profile.reset_progress()


## --fresh: a new player's menu, whatever this device has recorded.
func pretend_fresh() -> void:
	fake = true
	_fake_best.clear()
	_fake_skipped = false
	no_save = true


func save_meta() -> Dictionary:
	if no_save or (fake and not fake_save):
		return {}
	if fake_save:
		var m: Dictionary = FAKE_SAVE.duplicate()
		m["saved_at"] = int(Time.get_unix_time_from_system()) - 2400
		return m
	return SaveGame.peek()


## What CONTINUE resumes, in one line: "Mission 3 · The Dry Valley · 12:41".
func continue_line(meta: Dictionary) -> String:
	var secs := int(meta.get("elapsed", int(meta.get("tick", 0)) / Tables.TICKS_PER_SEC))
	var t := Campaign.clock(secs)
	if String(meta.get("mode", "")) == "campaign":
		var info := Campaign.level(String(meta.get("level_id", "")))
		if not info.is_empty():
			return "%s  ·  %s  ·  %s" % [String(info["chapter"]), String(info["title"]), t]
	var lv := clampi(int(meta.get("level", 1)), 0, Tables.AI_LEVELS.size() - 1)
	var title := String(meta.get("title", ""))
	if title == "":
		title = "Skirmish  ·  " + MAP_NAME
	return "%s  ·  %s  ·  %s" % [title, String(Tables.AI_LEVELS[lv]["name"]), t]


# --- Starting play ----------------------------------------------------------

func start_campaign(id: String) -> void:
	go()
	start_requested.emit({"mode": "campaign", "level_id": id, "level": difficulty("campaign_level"), "party": party(), "spectate": false})


func start_skirmish() -> void:
	go()
	start_requested.emit({"mode": "skirmish", "level": difficulty("skirmish_level"), "party": party(), "spectate": false})


func start_continue() -> void:
	go()
	start_requested.emit({"mode": "resume", "save": SaveGame.read(), "spectate": false})


# --- Sounds -----------------------------------------------------------------

func click() -> void:
	if sfx != null:
		sfx.play("click")


func pick() -> void:
	if sfx != null:
		sfx.play("select")
	UiKit.buzz(10)


func go() -> void:
	if sfx != null:
		sfx.play("done")
	UiKit.buzz(20)


# --- Moving between screens -------------------------------------------------

## Shows the last screen of `path` with the others behind it, at once.
## Each step is a screen name, or [name, argument].
func open_path(path: Array) -> void:
	stack.clear()
	for step: Variant in path:
		stack.append(_step(step))
	if stack.is_empty():
		stack.append(["main", ""])
	_show(false, 1.0)


## Goes forward to a screen (or several, showing the last).
func open(step: Variant, then: Variant = null) -> void:
	click()
	stack.append(_step(step))
	if then != null:
		stack.append(_step(then))
	_show(true, 1.0)


## Swaps the screen on top for another, as a step forward.
func replace(step: Variant) -> void:
	click()
	stack.pop_back()
	stack.append(_step(step))
	_show(true, 1.0)


## Builds the screen on top again, keeping its place.
func refresh() -> void:
	_show(false, 1.0)


## One step back: closes a dialog, then the screen; on the main screen,
## leaves the game.
func back() -> void:
	if _modal != null:
		close_modal()
		return
	if stack.size() <= 1:
		quit_requested.emit()
		return
	click()
	stack.pop_back()
	_show(true, -1.0)


func top_name() -> String:
	return String(stack[-1][0]) if not stack.is_empty() else ""


func _step(step: Variant) -> Array:
	if step is Array:
		return [String(step[0]), String(step[1])]
	return [String(step), ""]


func _show(animate: bool, dir: float) -> void:
	var top: Array = stack[-1]
	var old := current
	current = _make_screen(String(top[0]), String(top[1]))
	var main := String(top[0]) == "main"
	if not animate:
		_scrim_main.modulate.a = 1.0 if main else 0.0
		_scrim_sub.modulate.a = 0.0 if main else 1.0
		if old != null:
			old.queue_free()
		return
	_blocker.visible = true
	var s := current
	s.modulate.a = 0.0
	s.position.x = 34.0 * dir
	var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(s, "modulate:a", 1.0, 0.2).set_delay(0.05)
	tw.tween_property(s, "position:x", 0.0, 0.28).set_delay(0.05)
	if old != null:
		old.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tw.tween_property(old, "modulate:a", 0.0, 0.12)
		tw.tween_property(old, "position:x", -24.0 * dir, 0.14)
	tw.tween_property(_scrim_main, "modulate:a", 1.0 if main else 0.0, 0.25)
	tw.tween_property(_scrim_sub, "modulate:a", 0.0 if main else 1.0, 0.25)
	tw.chain().tween_callback(func() -> void:
		if old != null and is_instance_valid(old):
			old.queue_free()
		_blocker.visible = false)


func _make_screen(screen: String, arg: String) -> Control:
	var script: GDScript = load(SCREEN_PATH % screen)
	var s: Control = script.new()
	_full(s)
	s.set("menu", self)
	s.set("arg", arg)
	_layer.add_child(s)
	s.call("build")
	return s


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey:
		var k := event as InputEventKey
		if k.pressed and not k.echo and k.keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			back()


# --- Shared layout ----------------------------------------------------------

## Insets of the display's safe area (notch, rounded corners), in interface
## pixels. Zero on a computer.
func pad() -> Vector4:
	var out := Vector4.ZERO
	if OS.has_feature("mobile"):
		var win := Vector2(DisplayServer.window_get_size())
		var safe := DisplayServer.get_display_safe_area()
		var k := get_viewport_rect().size.x / maxf(win.x, 1.0)
		out = Vector4(maxf(0.0, safe.position.x) * k, maxf(0.0, safe.position.y) * k,
			maxf(0.0, win.x - safe.end.x) * k, maxf(0.0, win.y - safe.end.y) * k)
	return out


## True on a short screen (a phone in landscape with the larger interface).
func compact() -> bool:
	return get_viewport_rect().size.y < 660.0


## The usable size of a screen inside the margins.
func inner() -> Vector2:
	var p := pad()
	var c := compact()
	var vs := get_viewport_rect().size
	return Vector2(vs.x - (44.0 if c else 60.0) - (40.0 if c else 56.0) - p.x - p.z,
		vs.y - (16.0 if c else 28.0) - (14.0 if c else 26.0) - p.y - p.w)


## The standard frame of a screen after the first: margins inside the safe
## area and a column to fill. With a keyboard, the Esc prompt sits under it.
func frame(parent: Control) -> VBoxContainer:
	var p := pad()
	var c := compact()
	var keys := not MenuKit.touch_ui(self)
	var bottom := (14 if c else 26) + p.w
	var m := MarginContainer.new()
	_full(m)
	m.add_theme_constant_override("margin_left", int((44 if c else 60) + p.x))
	m.add_theme_constant_override("margin_top", int((16 if c else 28) + p.y))
	m.add_theme_constant_override("margin_right", int((40 if c else 56) + p.z))
	m.add_theme_constant_override("margin_bottom", int(bottom + (40 if keys else 0)))
	parent.add_child(m)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.add_child(v)
	if keys:
		footer(parent, [["ESC", "Back"]])
	return v


## Key prompts along the foot of a screen, left, for a keyboard only.
func footer(parent: Control, items: Array) -> void:
	if MenuKit.touch_ui(self):
		return
	var p := pad()
	var c := compact()
	var bar := MenuKit.prompts(items)
	bar.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	var bottom := (14.0 if c else 24.0) + p.w
	bar.offset_left = (44.0 if c else 60.0) + p.x
	bar.offset_top = -bottom - 26.0
	bar.offset_bottom = -bottom
	bar.offset_right = bar.offset_left + 600.0
	parent.add_child(bar)


## The header of a screen: BACK, the screen's title under a small line
## of where it sits, and room on the right.
func header(v: VBoxContainer, title: String, crumb: String = "") -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 20)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(h)
	var b := MenuKit.BackButton.new()
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.pressed.connect(back)
	h.add_child(b)
	var tv := VBoxContainer.new()
	tv.add_theme_constant_override("separation", -4)
	tv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(tv)
	if crumb != "":
		var cl := UiKit.caption(crumb, 14 if title != "" else 19, UiKit.DIM if title != "" else MenuKit.PICK_OFF)
		UiKit.lift(cl, 0.4)
		tv.add_child(cl)
	if title != "":
		var t := MenuKit.heading(title, 36 if compact() else 40)
		UiKit.lift(t, 0.4)
		tv.add_child(t)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(sp)
	return h


## The side and opponent pickers, shared by the briefing and the skirmish
## screen. The choices are kept in the profile (`level_key` for the
## opponent). With `figures`, the four numbers that tell the levels apart;
## with `score`, what the level does to a campaign score.
func loadout(level_key: String, figures: bool, score: bool) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var c := compact()
	var sides: Array[MenuKit.Segment] = []
	var levels: Array[MenuKit.Segment] = []
	var note := UiKit.label("", 16, MenuKit.ROW_SUB)
	var values: Array[Label] = []
	var restyle := func() -> void:
		var p := party()
		var l := difficulty(level_key)
		for i in sides.size():
			sides[i].chosen = i == p
			sides[i].queue_redraw()
		for i in levels.size():
			levels[i].chosen = i == l
			levels[i].queue_redraw()
		var lv: Dictionary = Tables.AI_LEVELS[l]
		note.text = "SCORE ×%s" % _pct(Campaign.DIFFICULTY_SCORE_PCT[l]) if score else ""
		note.visible = score
		var nums := ["%d%%" % int(lv.get("damage", 100)), "%d%%" % int(lv.get("income", 100)),
			"%d%%" % int(lv.get("player_income", 100)), UiKit.money(int(lv.get("player_start", 0)))]
		for k in values.size():
			values[k].text = nums[k]
	v.add_child(MenuKit.section("Your side"))
	v.add_child(MenuKit.gap(8))
	var sbar := _segment_bar()
	v.add_child(sbar)
	for p in 2:
		if p > 0:
			sbar.get_child(0).add_child(_divider())
		var s := MenuKit.Segment.new(String(Parties.LIST[p]["name"]).to_upper(), p, 180)
		s.pressed.connect(func() -> void:
			pick()
			Profile.set_setting("party", p)
			restyle.call())
		sbar.get_child(0).add_child(s)
		sides.append(s)
	v.add_child(MenuKit.gap(16 if c else 20))
	v.add_child(MenuKit.rule())
	v.add_child(MenuKit.gap(16 if c else 20))
	var dhead := MenuKit.section("Difficulty")
	var dsp := Control.new()
	dsp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dsp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dhead.add_child(dsp)
	note.add_theme_font_override("font", UiKit.num())
	dhead.add_child(note)
	v.add_child(dhead)
	v.add_child(MenuKit.gap(8))
	var lbar := _segment_bar()
	v.add_child(lbar)
	for l in Tables.AI_LEVELS.size():
		if l > 0:
			lbar.get_child(0).add_child(_divider())
		var s := MenuKit.Segment.new(String(Tables.AI_LEVELS[l]["name"]).to_upper(), -1, 120)
		s.pressed.connect(func() -> void:
			pick()
			Profile.set_setting(level_key, l)
			restyle.call())
		lbar.get_child(0).add_child(s)
		levels.append(s)
	if figures:
		# What the level changes, on ruled lines: the name left, the figure right.
		v.add_child(MenuKit.gap(10 if c else 14))
		var heads := ["Enemy damage", "Enemy income", "Your income", "Starting funds"]
		var rows: Array[Control] = []
		for k in heads.size():
			var line := HBoxContainer.new()
			line.custom_minimum_size.y = 30 if c else 34
			line.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var cap := UiKit.label(heads[k], 16, Color(0.76, 0.773, 0.745))
			cap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			cap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			line.add_child(cap)
			var val := UiKit.label("", 20, UiKit.INK, true)
			val.add_theme_font_override("font", UiKit.num())
			val.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			line.add_child(val)
			values.append(val)
			rows.append(line)
		v.add_child(MenuKit.ruled(rows))
	restyle.call()
	return v


func _segment_bar() -> PanelContainer:
	var seg := PanelContainer.new()
	# A recessed track: the parts read as one control, each with its edge.
	var sb: StyleBoxFlat = MenuKit.soft(Color(0.04, 0.047, 0.053, 0.78), Color(0, 0, 0, 0), 3, 0).duplicate()
	sb.set_content_margin_all(0.0)
	seg.add_theme_stylebox_override("panel", sb)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 0)
	seg.add_child(row)
	return seg


func _divider() -> ColorRect:
	var d := ColorRect.new()
	d.color = Color(1, 1, 1, 0.1)
	d.custom_minimum_size = Vector2(1, 30)
	d.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	d.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return d


static func _pct(p: int) -> String:
	return "%.1f" % (p / 100.0)


# --- Dialogs ----------------------------------------------------------------

## A question that needs a yes: a title, what it does, CANCEL and the
## action. `lines` are short statements; the last one is set apart.
func confirm(title: String, lines: PackedStringArray, ok: String, on_ok: Callable) -> void:
	_open_modal()
	var centre := _full(CenterContainer.new())
	_modal.add_child(centre)
	var p := MenuKit.glass(34, 30, 34, 30, MenuKit.CORAL)
	var sb := UiKit.padded(MenuKit.soft(Color(0.055, 0.063, 0.07, 0.98), Color(0.24, 0.26, 0.275), 3, 1, 10), 34, 28, 34, 30)
	sb.shadow_color = Color(0, 0, 0, 0.35)
	p.add_theme_stylebox_override("panel", sb)
	centre.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	p.add_child(v)
	v.add_child(MenuKit.heading(title, 32))
	v.add_child(MenuKit.gap(14))
	for i in lines.size():
		var last := i == lines.size() - 1 and lines.size() > 1
		if last:
			v.add_child(MenuKit.gap(10))
		var l := MenuKit.para(lines[i], 21, MenuKit.CORAL.lightened(0.2) if last else Color(UiKit.INK, 0.9), 520, 10)
		v.add_child(l)
		v.add_child(MenuKit.gap(4))
	v.add_child(MenuKit.gap(24))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	v.add_child(row)
	var cancel := MenuKit.FlatButton.new("CANCEL", 200, 60)
	cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cancel.size_flags_stretch_ratio = 5.0
	cancel.fill = Color(0.15, 0.165, 0.18, 0.98)
	cancel.edge = Color(0, 0, 0, 0)
	cancel.pressed.connect(func() -> void:
		click()
		close_modal())
	row.add_child(cancel)
	var yes := MenuKit.FlatButton.new(ok, 260, 60)
	yes.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	yes.size_flags_stretch_ratio = 4.0
	yes.fill = Color(0.13, 0.085, 0.085, 0.98)
	yes.edge = Color(0.796, 0.412, 0.357, 0.7)
	yes.text_col = MenuKit.CORAL.lightened(0.25)
	yes.pressed.connect(func() -> void:
		close_modal()
		on_ok.call())
	row.add_child(yes)
	_pop(p)


## The dimmed, blurred layer every dialog sits on; a tap outside closes it.
func _open_modal() -> void:
	close_modal()
	click()
	_modal = _full(Control.new())
	add_child(_modal)
	# A fresh copy of the screen, so the blur shows the screen under it.
	var copy := BackBufferCopy.new()
	copy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
	_modal.add_child(copy)
	_modal.add_child(UiKit.backdrop(0.78, 0.7, 1.8, 0.4))
	var catcher := _full(Control.new())
	catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	catcher.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and (e as InputEventMouseButton).pressed:
			close_modal())
	_modal.add_child(catcher)


## A dialog arrives with a short fade and settle.
func _pop(p: Control) -> void:
	_modal.modulate.a = 0.0
	p.pivot_offset = p.get_combined_minimum_size() * 0.5
	p.scale = Vector2(0.97, 0.97)
	var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(_modal, "modulate:a", 1.0, 0.16)
	tw.tween_property(p, "scale", Vector2.ONE, 0.2)


func close_modal() -> void:
	if _modal != null:
		_modal.queue_free()
		_modal = null


# --- Backgrounds ------------------------------------------------------------

func _full(c: Control) -> Control:
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


## The main screen keeps the battle clear on the right: a dark fall-off
## from the left edge behind the title and the list, a little shade along
## the top and the foot, and a soft vignette.
func _make_main_scrim() -> Control:
	var root := _full(Control.new())
	var ink := Color(0.012, 0.016, 0.02)
	var side := UiKit.gradient(PackedFloat32Array([0.0, 0.26, 0.42, 0.58, 1.0]),
		PackedColorArray([Color(ink, 0.86), Color(ink, 0.78), Color(ink, 0.55), Color(ink, 0.0), Color(ink, 0.0)]), Vector2(0, 0), Vector2(1, 0))
	root.add_child(_full(side))
	var top := UiKit.gradient(PackedFloat32Array([0.0, 1.0]), PackedColorArray([Color(ink, 0.35), Color(ink, 0.0)]), Vector2(0, 0), Vector2(0, 1))
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_bottom = 120
	root.add_child(top)
	var foot := UiKit.gradient(PackedFloat32Array([0.0, 1.0]), PackedColorArray([Color(ink, 0.0), Color(ink, 0.2)]), Vector2(0, 0), Vector2(0, 1))
	foot.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	foot.offset_top = -150
	root.add_child(foot)
	var vig := UiKit.gradient(PackedFloat32Array([0.7, 1.0]), PackedColorArray([Color(ink, 0.0), Color(ink, 0.25)]), Vector2(0.5, 0.5), Vector2(1.05, 1.05), true)
	root.add_child(_full(vig))
	return root


## Every other screen sits on the battle seen through frosted glass:
## blurred, greyed and darkened, darkest behind the reading column.
func _make_sub_scrim() -> Control:
	var root := _full(Control.new())
	root.add_child(UiKit.backdrop(0.75, 0.62, 2.6, 0.5, Vector2(0.35, 0.5)))
	var ink := Color(0.012, 0.016, 0.02)
	var side := UiKit.gradient(PackedFloat32Array([0.0, 0.6, 1.0]),
		PackedColorArray([Color(ink, 0.45), Color(ink, 0.15), Color(ink, 0.3)]), Vector2(0, 0), Vector2(1, 0))
	root.add_child(_full(side))
	return root
