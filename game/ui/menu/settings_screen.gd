extends Control
## Settings, as a console of ruled rows: sound, music, vibration (full
## screen on a computer) and frame rate (kept in the profile and applied at
## once); replay training and the credits; apart, starting the record again
## after a confirmation.

var menu: GameMenu
var arg: String = ""


func build() -> void:
	var c := menu.compact()
	var v := menu.frame(self)
	menu.header(v, "Settings")
	v.add_child(MenuKit.gap(14 if c else 30))
	var cols := HBoxContainer.new()
	# Both columns stand on the screen's left margin, under BACK.
	cols.add_theme_constant_override("separation", 72)
	cols.alignment = BoxContainer.ALIGNMENT_BEGIN
	cols.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(cols)
	var w := minf(480.0, (menu.inner().x - 72.0) * 0.5)
	var rh := 60.0 if c else 66.0
	var phone := OS.has_feature("mobile")

	var a := _column(cols, w)
	a.add_child(MenuKit.section("Audio"))
	a.add_child(MenuKit.gap(8))
	var audio: Array[Control] = [_toggle("Sound", "", "sound", w, rh), _toggle("Music", "", "music", w, rh)]
	a.add_child(MenuKit.ruled(audio))
	a.add_child(MenuKit.gap(22 if c else 32))
	a.add_child(MenuKit.section("Device"))
	a.add_child(MenuKit.gap(8))
	# A computer has no vibration but has a window: its first row is full screen.
	var first: MenuKit.SettingRow
	if WindowMode.available():
		first = _toggle("Full screen", "", WindowMode.KEY, w, rh, WindowMode.default_on())
	else:
		first = _toggle("Vibration", "", "vibration", w, rh)
		first.disabled = not phone
	var device: Array[Control] = [first]
	# 60 fps is a phone setting: a computer runs as fast as it can.
	if phone or not WindowMode.available():
		var smooth := _toggle("60 fps", "", "fps60", w, rh, false)
		smooth.disabled = Stage.is_high()
		device.append(smooth)
	a.add_child(MenuKit.ruled(device))

	var b := _column(cols, w)
	b.add_child(MenuKit.section("Campaign"))
	b.add_child(MenuKit.gap(8))
	var replay := MenuKit.SettingRow.new("Replay training", "", 1)
	replay.custom_minimum_size = Vector2(w, rh)
	replay.chevron_col = UiKit.STEEL
	replay.pressed.connect(func() -> void: menu.replace(["campaign", String(Campaign.LEVELS[0]["id"])]))
	var credits := MenuKit.SettingRow.new("Credits", "", 1)
	credits.custom_minimum_size = Vector2(w, rh)
	credits.chevron_col = UiKit.DIM
	credits.pressed.connect(func() -> void: menu.open("credits"))
	var camp: Array[Control] = [replay, credits]
	b.add_child(MenuKit.ruled(camp))
	# The one thing here that destroys something, in a group of its own.
	b.add_child(MenuKit.gap(22 if c else 32))
	b.add_child(MenuKit.section("Profile"))
	b.add_child(MenuKit.gap(8))
	var reset := MenuKit.SettingRow.new("Reset progress", "", 2)
	reset.custom_minimum_size = Vector2(w, rh)
	reset.pressed.connect(func() -> void:
		menu.confirm("Reset progress?",
			PackedStringArray(["Records and stars cleared  ·  Training restarts", "Permanent"]),
			"RESET PROGRESS", func() -> void:
				menu.reset_progress()
				if menu.sfx != null:
					menu.sfx.play("done")
				reset.sub = "Done"
				reset.queue_redraw()))
	var danger: Array[Control] = [reset]
	b.add_child(MenuKit.ruled(danger))
	# The version, small, in the bottom-right corner.
	var ver := UiKit.label("v%s" % String(ProjectSettings.get_setting("application/config/version", "")), 15, Color(0.56, 0.6, 0.6))
	ver.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	ver.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	ver.grow_vertical = Control.GROW_DIRECTION_BEGIN
	ver.offset_right = -48
	ver.offset_bottom = -32
	add_child(ver)
	# --menu=confirm: open on the question, for pictures.
	if menu.get_meta("confirm", false):
		menu.remove_meta("confirm")
		reset.pressed.emit()


func _column(parent: HBoxContainer, w: float) -> VBoxContainer:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 0)
	col.custom_minimum_size.x = w
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(col)
	return col


func _toggle(cap: String, sub: String, key: String, w: float, h: float, default_on: bool = true) -> MenuKit.SettingRow:
	var row := MenuKit.SettingRow.new(cap, sub, 0)
	row.custom_minimum_size = Vector2(w, h)
	row.on = bool(menu.setting(key, default_on))
	row.pressed.connect(func() -> void:
		row.on = not row.on
		menu.set_setting(key, row.on)
		menu.click()
		if key == "vibration" and row.on:
			UiKit.buzz(30)
		if key == WindowMode.KEY:
			WindowMode.set_full(row.on)
		row.queue_redraw())
	return row
