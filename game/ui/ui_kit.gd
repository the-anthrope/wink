class_name UiKit
extends RefCounted
## The look of every screen: matte graphite plates with a hairline edge and
## barely softened corners (no cut corners: Codex, 2026-11-30, they read as
## a UI kit), amber only as the signal for what to do next, and two faces
## (Codex's type system of 2026-11-30): Oxanium, squared and chamfered, for
## the title, headings and figures (its digits share one width, so a running
## number does not jitter); Chakra Petch, square but proportional, for every
## word read. Icons are vector drawings in code sharing one stroke.

const INK := Color(0.93, 0.92, 0.87)
const DIM := Color(0.74, 0.77, 0.77)
const MUTED := Color(0.57, 0.61, 0.62)
const PANEL := Color(0.075, 0.09, 0.1, 0.94)   ## Matte graphite, about #151A1D.
const PANEL_HI := Color(0.12, 0.138, 0.148, 0.97)
const TILE := Color(0.105, 0.12, 0.13, 1.0)
const EDGE := Color(0.42, 0.48, 0.5, 0.9)
const LINE := Color(0.224, 0.259, 0.278, 0.9)   ## The hairline round a plate, about #394247.
const AMBER := Color(1.0, 0.72, 0.2)
const GREEN := Color(0.45, 0.9, 0.45)
const RED := Color(1.0, 0.34, 0.26)
const CYAN := Color(0.42, 0.84, 1.0)
const STEEL := Color(0.55, 0.76, 0.9)
const DARK_TEXT := Color(0.07, 0.055, 0.02)

static var _fonts: Dictionary = {}
static var _styles: Dictionary = {}


# --- Type -------------------------------------------------------------------

const TEXT := "ChakraPetch-Medium.ttf"
const TEXT_SEMI := "ChakraPetch-SemiBold.ttf"
const TEXT_BOLD := "ChakraPetch-Bold.ttf"
const HEAD := "Oxanium-Variable.ttf"


## A cut of one of the game's faces: extra space between letters, and for
## a variable face its weight (0 for a static file).
static func _font_file(file: String, spacing: int, weight: int = 0) -> Font:
	var key := "%s|%d|%d" % [file, spacing, weight]
	if _fonts.has(key):
		return _fonts[key]
	var f: Font
	var path := "res://assets/fonts/" + file
	if ResourceLoader.exists(path):
		var v := FontVariation.new()
		v.base_font = load(path)
		if weight > 0:
			v.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): weight}
		v.spacing_glyph = spacing
		f = v
	else:
		var s := SystemFont.new()
		s.font_names = PackedStringArray(["Chakra Petch", "Segoe UI", "Roboto", "Noto Sans", "sans-serif"])
		s.font_weight = maxi(weight, 500)
		f = s
	_fonts[key] = f
	return f


## Sentences: tutorial steps, radio lines, information on cards.
static func font() -> Font:
	return _font_file(TEXT, 0)


## Emphasised sentences and labels.
static func semi() -> Font:
	return _font_file(TEXT_SEMI, 0)


## Labels and buttons.
static func bold() -> Font:
	return _font_file(TEXT_BOLD, 0)


## Button, tab and menu captions: capitals, tracked out a little.
static func bold_wide() -> Font:
	return _font_file(TEXT_BOLD, 1)


## Small capitals over sections and figures, tracked out.
static func caps() -> Font:
	return _font_file(TEXT_SEMI, 1)


## Small labels on tiles and tabs.
static func label_font() -> Font:
	return _font_file(TEXT_SEMI, 0)


## Figures: funds, timers, counts, costs, scores. Oxanium Bold: its digits
## all share one width (a running number does not jitter) while the colon
## and comma stay narrow.
static func num() -> Font:
	return _font_file(HEAD, 0, 700)



## Big titles.
static func display() -> Font:
	return _font_file(HEAD, 0, 700)


## Headings: screen titles, mission titles, victory and defeat. Oxanium
## Bold, in capitals.
static func title_font() -> Font:
	return _font_file(HEAD, 0, 700)


## The game's name on the main menu: Oxanium ExtraBold, set a little tight.
static func wordmark() -> Font:
	return _font_file(HEAD, -1, 800)


# --- Surfaces ---------------------------------------------------------------

## A flat plate: one colour, a hairline edge, corners softened by two
## pixels. `cut` is kept for callers; any value above 0 softens.
static func flat(fill: Color, edge: Color = LINE, cut: int = 6, border: int = 1, shadow: int = 0) -> StyleBoxFlat:
	var key := "%s|%s|%d|%d|%d" % [fill.to_html(), edge.to_html(), cut, border, shadow]
	if _styles.has(key):
		return _styles[key]
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	if edge.a > 0.0 and border > 0:
		sb.border_color = edge
		sb.set_border_width_all(border)
	if cut > 0:
		sb.set_corner_radius_all(2)
		sb.corner_detail = 2
	sb.anti_aliasing = true
	sb.anti_aliasing_size = 0.7
	if shadow > 0:
		sb.shadow_color = Color(0, 0, 0, 0.45)
		sb.shadow_size = shadow
		sb.shadow_offset = Vector2(0, 3)
	sb.set_content_margin_all(8.0)
	_styles[key] = sb
	return sb


## The same plate with its own inner padding.
static func padded(sb: StyleBoxFlat, l: float, t: float, r: float, b: float) -> StyleBoxFlat:
	var c: StyleBoxFlat = sb.duplicate()
	c.content_margin_left = l
	c.content_margin_top = t
	c.content_margin_right = r
	c.content_margin_bottom = b
	return c


## Kept for older callers: a plate with the given edge.
static func plate(fill: Color, edge: Color, cut: int = 6) -> StyleBoxFlat:
	return flat(fill, edge, cut)


static func box(color: Color, _radius: int = 14, border: Color = Color(0, 0, 0, 0), _border_w: int = 0) -> StyleBoxFlat:
	return flat(color, border if border.a > 0.0 else LINE)


static func panel(color: Color = PANEL, _radius: int = 16, shadow: int = 0) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", flat(color, LINE, 8, 1, shadow))
	return p


## A short amber stroke along the top edge of a panel, after its cut corner.
## Kept for callers: the short amber tab panels once wore. Amber is now only
## the signal for the next action (Codex review, 2026-11-30), so it draws
## nothing.
static func accent(_p: CanvasItem, _col: Color = AMBER, _length: float = 28.0, _at_x: float = 10.0) -> void:
	pass


static var _sheen_tex: GradientTexture2D
const MATTE := true   ## Plates are matte: no light along the top edge (Codex review, 2026-11-30).

## A restrained surface finish over a plate: a little light at the top
## edge, a little shade toward the bottom.
static func sheen(ci: CanvasItem, r: Rect2, strength: float = 1.0) -> void:
	if MATTE:
		return
	if _sheen_tex == null:
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.08, 0.45, 1.0])
		g.colors = PackedColorArray([Color(1, 1, 1, 0.1), Color(1, 1, 1, 0.045), Color(1, 1, 1, 0.0), Color(0, 0, 0, 0.16)])
		_sheen_tex = GradientTexture2D.new()
		_sheen_tex.gradient = g
		_sheen_tex.width = 4
		_sheen_tex.height = 64
		_sheen_tex.fill_from = Vector2(0, 0)
		_sheen_tex.fill_to = Vector2(0, 1)
	var q := r.grow(-1.0)
	var c := 5.0
	# The plate's own outline, two corners cut, so nothing spills past them.
	var pts := PackedVector2Array([q.position + Vector2(c, 0), Vector2(q.end.x, q.position.y), q.end - Vector2(0, c),
		q.end - Vector2(c, 0), Vector2(q.position.x, q.end.y), q.position + Vector2(0, c)])
	var uvs := PackedVector2Array()
	for p in pts:
		uvs.append(Vector2(0.5, (p.y - q.position.y) / maxf(q.size.y, 1.0)))
	var tint := Color(1, 1, 1, strength)
	ci.draw_polygon(pts, PackedColorArray([tint, tint, tint, tint, tint, tint]), uvs, _sheen_tex)
	ci.draw_line(q.position + Vector2(c + 1.0, 0.5), Vector2(q.end.x, q.position.y + 0.5), Color(1, 1, 1, 0.09 * strength), 1.0)


static var _backdrop_shader: Shader

## A full-screen backdrop for modal screens: the picture behind is blurred,
## greyed and darkened, most strongly around `focus` so the outer field
## keeps some of its tone.
static func backdrop(dark_center: float = 0.72, dark_edge: float = 0.45, blur: float = 2.2, desat: float = 0.55, focus: Vector2 = Vector2(0.5, 0.5)) -> ColorRect:
	if _backdrop_shader == null:
		_backdrop_shader = Shader.new()
		_backdrop_shader.code = "shader_type canvas_item;\n" \
			+ "uniform sampler2D screen_tex : hint_screen_texture, repeat_disable, filter_linear_mipmap;\n" \
			+ "uniform float blur = 2.0;\nuniform float desat = 0.5;\nuniform float dark_center = 0.7;\nuniform float dark_edge = 0.4;\n" \
			+ "uniform vec2 focus = vec2(0.5, 0.5);\nuniform vec2 reach = vec2(0.6, 0.55);\n" \
			+ "void fragment() {\n" \
			+ "	vec3 c = textureLod(screen_tex, SCREEN_UV, blur).rgb;\n" \
			+ "	float g = dot(c, vec3(0.299, 0.587, 0.114));\n" \
			+ "	c = mix(c, vec3(g), desat);\n" \
			+ "	float k = smoothstep(0.0, 1.0, clamp(length((SCREEN_UV - focus) / reach), 0.0, 1.0));\n" \
			+ "	float dark = mix(dark_center, dark_edge, k);\n" \
			+ "	COLOR = vec4(mix(c, vec3(0.01, 0.014, 0.018), dark), 1.0);\n" \
			+ "}\n"
	var m := ShaderMaterial.new()
	m.shader = _backdrop_shader
	m.set_shader_parameter("blur", blur)
	m.set_shader_parameter("desat", desat)
	m.set_shader_parameter("dark_center", dark_center)
	m.set_shader_parameter("dark_edge", dark_edge)
	m.set_shader_parameter("focus", focus)
	var r := ColorRect.new()
	r.material = m
	r.color = Color.WHITE
	r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


## A texture that fades between colours, for scrims and vignettes.
static func gradient(offsets: PackedFloat32Array, colors: PackedColorArray, from: Vector2, to: Vector2, radial: bool = false) -> TextureRect:
	var g := Gradient.new()
	g.offsets = offsets
	g.colors = colors
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = 256
	t.height = 256
	t.fill_from = from
	t.fill_to = to
	if radial:
		t.fill = GradientTexture2D.FILL_RADIAL
	var r := TextureRect.new()
	r.texture = t
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_SCALE
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


# --- Text -------------------------------------------------------------------

static func label(text: String, size: int = 18, color: Color = INK, heavy: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", bold() if heavy else font())
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## Small tracked-out uppercase caption.
static func caption(text: String, size: int = 13, color: Color = DIM) -> Label:
	var l := label(text.to_upper(), size, color)
	l.add_theme_font_override("font", caps())
	return l


## A soft dark halo for text that sits straight on the battlefield.
static func lift(l: Label, strength: float = 0.6) -> Label:
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, strength * 0.4))
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", 1)
	l.add_theme_constant_override("shadow_outline_size", 6)
	return l


static func draw_centered(ci: CanvasItem, f: Font, text: String, c: Vector2, fs: int, col: Color) -> void:
	var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	ci.draw_string(f, Vector2(c.x - w * 0.5, c.y + fs * 0.34), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


static func money(v: int) -> String:
	var s := str(absi(v))
	var out := ""
	while s.length() > 3:
		out = "," + s.right(3) + out
		s = s.left(s.length() - 3)
	return ("-" if v < 0 else "") + s + out


# --- Buttons ----------------------------------------------------------------

static func button(text: String, size: int = 20, accent_col: Color = PANEL_HI, min_size: Vector2 = Vector2(120, 56)) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = min_size
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font", bold_wide())
	b.add_theme_font_size_override("font_size", size)
	style_button(b, accent_col)
	return b


## Dark plate, hairline edge; amber edge under the finger.
static func style_button(b: Button, fill: Color, edge: Color = Color(1, 1, 1, 0.13), text_col: Color = INK) -> void:
	b.add_theme_color_override("font_color", text_col)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", AMBER.lightened(0.3))
	b.add_theme_color_override("font_hover_pressed_color", AMBER.lightened(0.3))
	b.add_theme_color_override("font_disabled_color", MUTED)
	b.add_theme_stylebox_override("normal", flat(fill, edge))
	b.add_theme_stylebox_override("hover", flat(fill.lightened(0.06), Color(AMBER, 0.5)))
	b.add_theme_stylebox_override("pressed", flat(Color(0.25, 0.19, 0.06, 0.98), AMBER))
	b.add_theme_stylebox_override("hover_pressed", flat(Color(0.25, 0.19, 0.06, 0.98), AMBER))
	b.add_theme_stylebox_override("disabled", flat(Color(fill, fill.a * 0.5), Color(1, 1, 1, 0.05)))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	if not b.has_meta("sheen"):
		b.set_meta("sheen", true)
		b.draw.connect(func() -> void: sheen(b, Rect2(Vector2.ZERO, b.size), 0.8))


## The one strong action on a screen: solid amber, dark text.
static func primary(text: String, size: int = 22, min_size: Vector2 = Vector2(200, 60)) -> Button:
	var b := button(text, size, AMBER, min_size)
	b.add_theme_color_override("font_color", DARK_TEXT)
	b.add_theme_color_override("font_hover_color", DARK_TEXT)
	b.add_theme_color_override("font_pressed_color", DARK_TEXT)
	b.add_theme_color_override("font_hover_pressed_color", DARK_TEXT)
	b.add_theme_stylebox_override("normal", flat(AMBER, Color(1, 0.88, 0.6, 0.9)))
	b.add_theme_stylebox_override("hover", flat(Color(1.0, 0.79, 0.34), Color(1, 0.92, 0.7, 1.0)))
	b.add_theme_stylebox_override("pressed", flat(Color(0.86, 0.6, 0.14), Color(1, 0.88, 0.6, 0.9)))
	b.add_theme_stylebox_override("hover_pressed", flat(Color(0.86, 0.6, 0.14), Color(1, 0.88, 0.6, 0.9)))
	return b


## A quieter action: solid charcoal with a brighter edge than the rest.
static func secondary(text: String, size: int = 20, min_size: Vector2 = Vector2(180, 56)) -> Button:
	var fill := Color(0.1, 0.115, 0.125, 0.97)
	var b := button(text, size, fill, min_size)
	b.add_theme_stylebox_override("normal", flat(fill, Color(1, 1, 1, 0.3)))
	return b


## Whether buzz() vibrates at all: the player's Vibration setting.
static var haptics: bool = true


static func buzz(ms: int = 12) -> void:
	if haptics and OS.has_feature("mobile"):
		Input.vibrate_handheld(ms)


## A button that shows an icon over a short caption, or an icon alone.
## Used for the small shortcuts around the screen edges.
class IconButton:
	extends Button
	var icon_name: String = ""
	var caption: String = ""
	var tint: Color = UiKit.INK
	var badge: int = 0
	var lit: bool = false
	var cap_size: int = 14
	var inline: bool = false            ## Icon beside the caption instead of above it.
	var fill_col: Color = Color(0, 0, 0, 0)
	var edge_col: Color = Color(0, 0, 0, 0)
	var bare: bool = false              ## Part of a strip: no plate of its own until touched.

	func _init(icn: String = "", cap: String = "", min_size: Vector2 = Vector2(64, 56)) -> void:
		icon_name = icn
		caption = cap
		custom_minimum_size = min_size
		focus_mode = Control.FOCUS_NONE
		flat = true
		text = ""

	var _sig: int = 0   ## What it last drew from: it redraws only when that changes.

	func _process(_dt: float) -> void:
		var sig := [icon_name, caption, tint, badge, lit, cap_size, inline, fill_col, edge_col, bare, disabled,
			is_pressed(), is_hovered(), size].hash()
		if sig != _sig:
			_sig = sig
			queue_redraw()

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		var down := is_pressed()
		var fill := fill_col if fill_col.a > 0.0 else UiKit.PANEL
		var edge := edge_col if edge_col.a > 0.0 else Color(1, 1, 1, 0.1)
		if lit:
			fill = Color(0.2, 0.155, 0.055, 0.96)
			edge = Color(UiKit.AMBER, 0.85)
		if down:
			fill = Color(0.25, 0.19, 0.06, 0.98)
			edge = UiKit.AMBER
		elif is_hovered():
			edge = Color(UiKit.AMBER, 0.45)
		if bare:
			if down:
				draw_rect(r, Color(1.0, 0.72, 0.2, 0.18))
			elif is_hovered():
				draw_rect(r, Color(1, 1, 1, 0.05))
		else:
			draw_style_box(UiKit.flat(fill, edge, 6), r)
			UiKit.sheen(self, r, 0.8)
		var col := tint
		if disabled:
			col = UiKit.MUTED
		var c := r.get_center()
		if inline and caption != "" and icon_name != "":
			var s := minf(20.0, size.y * 0.42)
			var f := UiKit.bold_wide()
			var cw := f.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, cap_size).x
			var x0 := (size.x - (s + 9.0 + cw)) * 0.5
			UiKit.draw_icon(self, icon_name, Vector2(x0 + s * 0.5, c.y), s, col)
			draw_string(f, Vector2(x0 + s + 9.0, c.y + cap_size * 0.34), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, cap_size, Color(UiKit.INK, 0.95) if not disabled else UiKit.MUTED)
		elif caption != "" and icon_name != "":
			var s := minf(22.0, size.y * 0.4)
			UiKit.draw_icon(self, icon_name, Vector2(c.x, size.y * 0.37), s, col)
			UiKit.draw_centered(self, UiKit.label_font(), caption, Vector2(c.x, size.y - 13.0), cap_size - 1, Color(UiKit.INK, 0.92) if not disabled else UiKit.MUTED)
		elif icon_name != "":
			UiKit.draw_icon(self, icon_name, c, minf(size.x, size.y) * 0.42, col)
		elif caption != "":
			UiKit.draw_centered(self, UiKit.bold_wide(), caption, c, cap_size, col)
		if badge > 0:
			var bt := str(badge)
			var f := UiKit.bold()
			var bw := maxf(18.0, f.get_string_size(bt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x + 8.0)
			var chip := Rect2(Vector2(size.x - bw - 3.0, 3.0), Vector2(bw, 18))
			draw_style_box(UiKit.flat(UiKit.AMBER, Color(0, 0, 0, 0), 3), chip)
			UiKit.draw_centered(self, f, bt, chip.get_center(), 14, UiKit.DARK_TEXT)


# --- Icons ------------------------------------------------------------------

## Draws one icon from the set, `s` pixels across, centred on `c`. The
## shapes are laid out on a 24 unit grid.
static func draw_icon(ci: CanvasItem, kind: String, c: Vector2, s: float, col: Color) -> void:
	var k := s / 24.0
	var w := maxf(1.5, 2.2 * k)
	match kind:
		"coin":
			ci.draw_circle(c, 10.0 * k, col, true, -1.0, true)
			ci.draw_circle(c, 7.0 * k, col.darkened(0.5), true, -1.0, true)
			ci.draw_circle(c, 4.2 * k, col, true, -1.0, true)
		"bolt":
			ci.draw_colored_polygon(_pts(c, k, [3, -11, -7, 2, -1, 2, -4, 11, 7, -3, 1, -3]), col)
		"unit":
			ci.draw_circle(c + Vector2(0, -6) * k, 4.4 * k, col, true, -1.0, true)
			ci.draw_colored_polygon(_pts(c, k, [-8, 10, -7, 2, -4, 0, 4, 0, 7, 2, 8, 10]), col)
		"clock":
			ci.draw_arc(c, 9.0 * k, 0, TAU, 32, col, w, true)
			ci.draw_line(c, c + Vector2(0, -6) * k, col, w, true)
			ci.draw_line(c, c + Vector2(4.5, 1.5) * k, col, w, true)
		"zoom":
			ci.draw_arc(c + Vector2(-2.5, -2.5) * k, 6.5 * k, 0, TAU, 28, col, w, true)
			ci.draw_line(c + Vector2(2.4, 2.4) * k, c + Vector2(9, 9) * k, col, w * 1.4, true)
		"eye":
			var pts := PackedVector2Array()
			for i in 13:
				var t := float(i) / 12.0
				pts.append(c + Vector2(lerpf(-11, 11, t), -sin(t * PI) * 7.0) * k)
			for i in range(1, 12):
				var t := 1.0 - float(i) / 12.0
				pts.append(c + Vector2(lerpf(-11, 11, t), sin(t * PI) * 7.0) * k)
			pts.append(pts[0])
			ci.draw_polyline(pts, col, w, true)
			ci.draw_circle(c, 3.6 * k, col, true, -1.0, true)
		"pause":
			ci.draw_rect(Rect2(c + Vector2(-6.5, -8) * k, Vector2(4.5, 16) * k), col)
			ci.draw_rect(Rect2(c + Vector2(2, -8) * k, Vector2(4.5, 16) * k), col)
		"army":
			for y: float in [-6.0, 0.0, 6.0]:
				ci.draw_polyline(_pts(c, k, [-8, y + 3.5, 0, y - 2.5, 8, y + 3.5]), col, w * 1.25, true)
		"idle":
			# A soldier standing about, with a "z" over the shoulder.
			ci.draw_circle(c + Vector2(-3, -4) * k, 4.0 * k, col, true, -1.0, true)
			ci.draw_colored_polygon(_pts(c, k, [-10, 11, -9, 4, -6.5, 2, 0.5, 2, 3, 4, 4, 11]), col)
			ci.draw_polyline(_pts(c, k, [4, -11, 10, -11, 4, -4, 10, -4]), col, w * 0.9, true)
		"base":
			ci.draw_colored_polygon(_pts(c, k, [-10, 10, -10, 0, -3, -4, -3, -10, 3, -10, 3, -4, 10, 0, 10, 10]), col)
			ci.draw_rect(Rect2(c + Vector2(-2.2, 3) * k, Vector2(4.4, 7) * k), col.darkened(0.7))
		"box", "sel":
			var a := 9.5
			var arm := 5.0
			for sx: float in [-1.0, 1.0]:
				for sy: float in [-1.0, 1.0]:
					ci.draw_polyline(_pts(c, k, [sx * a, sy * (a - arm), sx * a, sy * a, sx * (a - arm), sy * a]), col, w * 1.1, true)
			if kind == "sel":
				ci.draw_circle(c + Vector2(0, -2.5) * k, 2.6 * k, col, true, -1.0, true)
				ci.draw_colored_polygon(_pts(c, k, [-4, 5, -3.5, 1, 3.5, 1, 4, 5]), col)
		"move":
			ci.draw_rect(Rect2(c + Vector2(-10, -2.2) * k, Vector2(12, 4.4) * k), col)
			ci.draw_colored_polygon(_pts(c, k, [1, -8, 10, 0, 1, 8]), col)
		"assault":
			ci.draw_arc(c, 7.0 * k, 0, TAU, 28, col, w, true)
			for d: Vector2 in [Vector2(0, -1), Vector2(0, 1), Vector2(-1, 0), Vector2(1, 0)]:
				ci.draw_line(c + d * 4.0 * k, c + d * 11.0 * k, col, w, true)
			ci.draw_circle(c, 1.8 * k, col, true, -1.0, true)
		"stop":
			ci.draw_style_box(flat(col, Color(0, 0, 0, 0), int(3.0 * k)), Rect2(c - Vector2(7.5, 7.5) * k, Vector2(15, 15) * k))
		"close":
			ci.draw_line(c + Vector2(-7, -7) * k, c + Vector2(7, 7) * k, col, w * 1.3, true)
			ci.draw_line(c + Vector2(7, -7) * k, c + Vector2(-7, 7) * k, col, w * 1.3, true)
		"sell":
			ci.draw_arc(c, 10.0 * k, 0, TAU, 32, col, w, true)
			draw_centered(ci, bold(), "$", c + Vector2(0, -0.5) * k, int(15.0 * k), col)
		"cycle":
			ci.draw_arc(c, 8.5 * k, -PI * 0.3, PI * 1.35, 28, col, w, true)
			var e := c + Vector2(cos(-PI * 0.3), sin(-PI * 0.3)) * 8.5 * k
			ci.draw_colored_polygon(PackedVector2Array([e + Vector2(-5, -3) * k, e + Vector2(4, -3.5) * k, e + Vector2(1.5, 5) * k]), col)
		"inf":
			var dome := PackedVector2Array()
			for i in 13:
				var a := PI + PI * float(i) / 12.0
				dome.append(c + Vector2(cos(a) * 9.0, 2.0 + sin(a) * 9.0) * k)
			ci.draw_colored_polygon(dome, col)
			ci.draw_rect(Rect2(c + Vector2(-11.5, 2) * k, Vector2(23, 3.2) * k), col)
			ci.draw_rect(Rect2(c + Vector2(-6, 6.5) * k, Vector2(2.2, 4) * k), col)
			ci.draw_rect(Rect2(c + Vector2(3.8, 6.5) * k, Vector2(2.2, 4) * k), col)
		"veh":
			ci.draw_colored_polygon(_pts(c, k, [-11, 3, 11, 3, 9, 9, -9, 9]), col)
			ci.draw_rect(Rect2(c + Vector2(-9, -1.5) * k, Vector2(18, 4) * k), col)
			ci.draw_colored_polygon(_pts(c, k, [-5, -1.5, -4, -6.5, 4, -6.5, 5, -1.5]), col)
			ci.draw_line(c + Vector2(4, -4.5) * k, c + Vector2(12, -4.5) * k, col, w, true)
		"bld":
			ci.draw_colored_polygon(_pts(c, k, [-10, 10, -10, -1, -4, -6, -4, -1, 2, -6, 2, -1, 8, -6, 8, -10, 10.5, -10, 10.5, 10]), col)
		"flask":
			ci.draw_polyline(_pts(c, k, [-3, -10, -3, -3, -9, 9, 9, 9, 3, -3, 3, -10]), col, w, true)
			ci.draw_line(c + Vector2(-5, -10) * k, c + Vector2(5, -10) * k, col, w, true)
			ci.draw_colored_polygon(_pts(c, k, [-6.2, 3.5, 6.2, 3.5, 9, 9, -9, 9]), col)
		"def":
			ci.draw_colored_polygon(_pts(c, k, [0, -11, 9, -7, 8, 2, 0, 11, -8, 2, -9, -7]), col)
		"lock":
			ci.draw_arc(c + Vector2(0, -2) * k, 4.8 * k, PI, TAU, 14, col, w, true)
			ci.draw_line(c + Vector2(-4.8, -2) * k, c + Vector2(-4.8, 0) * k, col, w, true)
			ci.draw_line(c + Vector2(4.8, -2) * k, c + Vector2(4.8, 0) * k, col, w, true)
			ci.draw_rect(Rect2(c + Vector2(-7, 0) * k, Vector2(14, 10) * k), col)
		"diamond":
			ci.draw_colored_polygon(_pts(c, k, [0, -8, 8, 0, 0, 8, -8, 0]), col)
		"alert":
			ci.draw_colored_polygon(_pts(c, k, [0, -11, 11, 9, -11, 9]), col)
			ci.draw_rect(Rect2(c + Vector2(-1.3, -4) * k, Vector2(2.6, 7) * k), Color(0, 0, 0, 0.85))
			ci.draw_rect(Rect2(c + Vector2(-1.3, 4.6) * k, Vector2(2.6, 2.4) * k), Color(0, 0, 0, 0.85))
		_:
			draw_centered(ci, bold(), kind, c, int(s * 0.8), col)


static func _pts(c: Vector2, k: float, xy: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in range(0, xy.size(), 2):
		out.append(c + Vector2(float(xy[i]), float(xy[i + 1])) * k)
	return out
