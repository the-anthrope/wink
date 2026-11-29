extends Control
## Credits and licences: who made what, the typefaces and textures that came
## from elsewhere, and the Godot Engine's licence with its third-party
## notices (the engine's MIT licence asks for its notice to ship with the
## game). Scrolls by drag or wheel.

var menu: GameMenu
var arg: String = ""


func build() -> void:
	var c := menu.compact()
	var v := menu.frame(self)
	menu.header(v, "Credits", "Settings")
	v.add_child(MenuKit.gap(10 if c else 20))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 0)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(col)
	var w := minf(980.0, menu.inner().x - 40.0)

	col.add_child(MenuKit.section("War Within Us"))
	col.add_child(MenuKit.gap(6))
	col.add_child(MenuKit.para("Version %s. Design, code, models, effects, sound and music made for this game. Built with the Godot Engine." % String(ProjectSettings.get_setting("application/config/version", "")), 17, Color(UiKit.INK, 0.9), w))
	col.add_child(MenuKit.gap(20 if c else 28))

	col.add_child(MenuKit.section("Typefaces"))
	col.add_child(MenuKit.gap(6))
	for line: String in [
		"Oxanium, by Severin Meyer and The Oxanium Project Authors.",
		"Chakra Petch, by Cadson Demak and The Chakra Petch Project Authors.",
		"Both are used under the SIL Open Font License 1.1 (text below).",
	]:
		col.add_child(MenuKit.para(line, 16, Color(UiKit.INK, 0.86), w))
	col.add_child(MenuKit.gap(20 if c else 28))

	col.add_child(MenuKit.section("Ground and surface textures"))
	col.add_child(MenuKit.gap(6))
	col.add_child(MenuKit.para("Photographed materials from Poly Haven (polyhaven.com), released as CC0, public domain.", 16, Color(UiKit.INK, 0.86), w))
	col.add_child(MenuKit.gap(20 if c else 28))

	col.add_child(MenuKit.section("Godot Engine"))
	col.add_child(MenuKit.gap(6))
	col.add_child(_mono("This game uses Godot Engine, available under the following license:\n\n" + Engine.get_license_text(), w))
	col.add_child(MenuKit.gap(20 if c else 28))

	col.add_child(MenuKit.section("Third-party components of the engine"))
	col.add_child(MenuKit.gap(6))
	var parts := PackedStringArray()
	for info: Dictionary in Engine.get_copyright_info():
		var lines := PackedStringArray()
		for p: Dictionary in info.get("parts", []):
			var who := ", ".join(PackedStringArray(p.get("copyright", [])))
			lines.append("  %s  (%s)" % [who, String(p.get("license", ""))])
		parts.append("%s\n%s" % [String(info.get("name", "")), "\n".join(lines)])
	col.add_child(_mono("\n\n".join(parts), w))
	col.add_child(MenuKit.gap(20 if c else 28))

	col.add_child(MenuKit.section("License texts"))
	col.add_child(MenuKit.gap(6))
	var licences := Engine.get_license_info()
	var names := licences.keys()
	names.sort()
	# The OFL is among the engine's own licences when a font in the engine
	# uses it; if not, it is added here for the typefaces above.
	if not licences.has("OFL-1.1"):
		col.add_child(_mono("OFL-1.1\n\n" + _ofl(), w))
		col.add_child(MenuKit.gap(14))
	for n: Variant in names:
		col.add_child(_mono("%s\n\n%s" % [String(n), String(licences[n])], w))
		col.add_child(MenuKit.gap(14))
	col.add_child(MenuKit.gap(30))


func _mono(text: String, w: float) -> Label:
	var l := MenuKit.para(text, 13, Color(UiKit.INK, 0.72), w, 2)
	return l


## The SIL Open Font License 1.1, as shipped beside the typefaces.
func _ofl() -> String:
	var f := FileAccess.open("res://assets/fonts/OFL.txt", FileAccess.READ)
	if f != null:
		return f.get_as_text()
	return "SIL OPEN FONT LICENSE Version 1.1 - 26 February 2007. See https://openfontlicense.org"
