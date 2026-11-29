class_name Portrait
extends Control
## The face on the radio: a head-and-shoulders video feed of whoever is
## speaking. Drawn in code: head, neck, ears, headgear and uniform are small
## lit meshes (each vertex shaded as if on a rounded form, a warm key light
## from the upper left), with eyes, brows, nose and lips drawn over them and
## a cold rim light in the channel's colour down the right side.
##
## It is drawn three times larger into its own viewport, then shown through
## a camera-feed shader that shrinks it smoothly and grades it: a little
## desaturated, shadows pulled toward the channel colour, a chromatic fringe
## toward the edges, moving grain and a vignette. So it reads as a live
## field camera, not a drawing. The head breathes, sways, nods while it
## talks, blinks and glances about.
##
## A painted portrait can replace the drawing: put
## res://assets/portraits/<speaker>.png in place and it is shown instead
## (through the same feed treatment).

const LOOKS := {
	"ortiz": {"skin": Color(0.74, 0.55, 0.42), "eye": Color(0.30, 0.18, 0.09), "hair": Color(0.10, 0.07, 0.05),
		"rx": 16.5, "ry": 21.5, "jaw": 0.40, "brow": 0.6, "lips": 1.1, "hat": "helmet", "headset": true, "es": 0.41, "nl": 0.95,
		"uniform": Color(0.29, 0.31, 0.23), "female": true},
	"okafor": {"skin": Color(0.36, 0.24, 0.17), "eye": Color(0.13, 0.08, 0.05), "hair": Color(0.05, 0.04, 0.04),
		"rx": 18.5, "ry": 22.0, "jaw": 0.28, "brow": 0.2, "lips": 1.3, "hat": "goggles", "headset": false, "es": 0.45, "nl": 0.92,
		"uniform": Color(0.28, 0.30, 0.22), "smile": 0.6},
	"wren": {"skin": Color(0.88, 0.72, 0.62), "eye": Color(0.30, 0.40, 0.30), "hair": Color(0.47, 0.23, 0.11),
		"rx": 16.0, "ry": 21.0, "jaw": 0.42, "brow": 0.5, "lips": 1.0, "hat": "boonie", "headset": true, "es": 0.39, "nl": 0.88,
		"uniform": Color(0.38, 0.36, 0.27), "female": true, "freckles": true},
	"voss": {"skin": Color(0.84, 0.65, 0.55), "eye": Color(0.36, 0.46, 0.54), "hair": Color(0.70, 0.70, 0.68),
		"rx": 19.5, "ry": 22.5, "jaw": 0.22, "brow": 0.0, "lips": 0.8, "hat": "peaked", "headset": false, "es": 0.42, "nl": 1.15,
		"uniform": Color(0.24, 0.28, 0.22), "old": true, "moustache": true, "tie": true},
	"kade": {"skin": Color(0.80, 0.67, 0.60), "eye": Color(0.56, 0.60, 0.62), "hair": Color(0.06, 0.05, 0.05),
		"rx": 17.5, "ry": 22.5, "jaw": 0.32, "brow": -0.9, "lips": 0.7, "hat": "beret", "headset": false, "es": 0.43, "nl": 1.1,
		"uniform": Color(0.15, 0.16, 0.15), "scar": true, "stubble": true, "high_collar": true},
	"you": {"skin": Color(0.70, 0.52, 0.40), "eye": Color(0.25, 0.17, 0.10), "hair": Color(0.12, 0.09, 0.06),
		"rx": 18.0, "ry": 22.0, "jaw": 0.3, "brow": 0.2, "lips": 1.0, "hat": "helmet", "headset": true,
		"uniform": Color(0.29, 0.31, 0.23)},
}
const LIGHT := Vector3(-0.58, -0.48, 0.66)
const SUPER := 3.0     ## Drawn this many times larger than shown.
const CROP := 1.32     ## How close the feed frames the head.
const PIVOT := Vector2(50, 50)

const FEED_SHADER := "shader_type canvas_item;
uniform vec3 tint = vec3(0.5, 0.7, 1.0);
uniform float time = 0.0;
uniform float glitch = 0.0;
vec3 tap(sampler2D tex, vec2 uv, vec2 px) {
	// A 3 x 3 box over the larger drawing: the shrink stays smooth.
	vec3 c = vec3(0.0);
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			c += texture(tex, uv + vec2(float(x), float(y)) * px).rgb;
		}
	}
	return c / 9.0;
}
void fragment() {
	vec2 uv = UV;
	// Now and then a line of the picture slips sideways.
	float band = step(0.9, fract(sin(floor(uv.y * 40.0) * 91.7 + floor(time * 30.0) * 13.1) * 4375.5));
	uv.x += band * glitch * 0.03;
	vec2 d = uv - 0.5;
	float r2 = dot(d, d);
	vec2 px = TEXTURE_PIXEL_SIZE;
	vec2 off = d * (0.0015 + r2 * 0.008);
	vec3 c;
	c.r = tap(TEXTURE, uv + off, px).r;
	c.g = tap(TEXTURE, uv, px).g;
	c.b = tap(TEXTURE, uv - off, px).b;
	float l = dot(c, vec3(0.299, 0.587, 0.114));
	c = mix(vec3(l), c, 0.95);
	c = mix(c, tint * l * 1.5, 0.06 * (1.0 - l));
	c = (c - 0.42) * 1.04 + 0.43;
	float n = fract(sin(dot(floor(FRAGCOORD.xy) + floor(time * 24.0) * 7.31, vec2(12.9898, 78.233))) * 43758.5453);
	c += (n - 0.5) * 0.016;
	c *= 1.0 - r2 * 0.5;
	COLOR = vec4(clamp(c, 0.0, 1.0), 1.0);
}"

var speaker: String = "":
	set(v):
		if v == speaker and not _meshes.is_empty():
			return
		speaker = v
		_tex = null
		var path := "res://assets/portraits/%s.png" % v
		if ResourceLoader.exists(path):
			_tex = load(path)
		_meshes.clear()
		if _mat != null:
			var c := Campaign.speaker_colour(v)
			_mat.set_shader_parameter("tint", Vector3(c.r, c.g, c.b))
		_switch = 1.0
var talking: bool = true   ## The mouth, the nods and the signal bars move while a line is on screen.

var _tex: Texture2D = null
var _t: float = 0.0
var _meshes: Array = []    ## [ArrayMesh] for the current speaker, built once.
var _built_for: Vector2 = Vector2.ZERO
var _vp: SubViewport
var _ci: Control           ## The large drawing, inside the viewport.
var _view: TextureRect
var _over: Control         ## Feed marks over the picture.
var _mat: ShaderMaterial
var _gaze: Vector2 = Vector2.ZERO      ## Where the eyes look (design units).
var _gaze_to: Vector2 = Vector2.ZERO
var _gaze_next: float = 0.0
var _switch: float = 0.0               ## A burst of interference when the speaker changes.

static var _blob: GradientTexture2D = null


func _init() -> void:
	custom_minimum_size = Vector2(100, 100)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	_vp = SubViewport.new()
	_vp.transparent_bg = false
	_vp.disable_3d = true
	_vp.msaa_2d = Viewport.MSAA_4X
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_vp.size = Vector2i(300, 300)
	add_child(_vp)
	_ci = Control.new()
	_ci.size = Vector2(300, 300)
	_ci.draw.connect(_paint)
	_vp.add_child(_ci)
	_view = TextureRect.new()
	_view.texture = _vp.get_texture()
	_view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_view.stretch_mode = TextureRect.STRETCH_SCALE
	_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = FEED_SHADER
	_mat = ShaderMaterial.new()
	_mat.shader = sh
	_view.material = _mat
	add_child(_view)
	_over = Control.new()
	_over.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_over.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_over.draw.connect(_draw_overlay)
	add_child(_over)
	resized.connect(_fit)


func _fit() -> void:
	var px := Vector2i(maxi(64, int(ceil(size.x * SUPER))), maxi(64, int(ceil(size.y * SUPER))))
	if px != _vp.size:
		_vp.size = px
		_ci.size = Vector2(px)
		_meshes.clear()


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and _vp != null:
		_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS if is_visible_in_tree() else SubViewport.UPDATE_DISABLED


func _process(dt: float) -> void:
	_t += dt
	if not is_visible_in_tree():
		return
	# Glances: the eyes rest, then flick somewhere else.
	if _t >= _gaze_next:
		_gaze_next = _t + randf_range(0.8, 2.6)
		_gaze_to = Vector2(randf_range(-0.7, 0.5), randf_range(-0.25, 0.25)) if randf() < 0.65 else Vector2(-0.2, 0.0)
	_gaze = _gaze.lerp(_gaze_to, 1.0 - exp(-22.0 * dt))
	_switch = maxf(0.0, _switch - dt * 2.5)
	_mat.set_shader_parameter("time", _t)
	_mat.set_shader_parameter("glitch", _switch)
	_ci.queue_redraw()
	_over.queue_redraw()


func _look() -> Dictionary:
	return LOOKS.get(speaker, LOOKS["you"])


# --- The picture ----------------------------------------------------------------

## Design space is 100 x 100; p() maps it to the large drawing.
func p(x: float, y: float) -> Vector2:
	return Vector2(x, y) * (_ci.size.x / 100.0)


func _u() -> float:
	return _ci.size.x / 100.0


## Frames what is drawn next: the feed's crop, plus a small offset and turn
## (design units, radians) for breathing and the head's movement.
func _frame(off: Vector2, turn: float) -> void:
	var c := PIVOT * _u()
	_ci.draw_set_transform_matrix(Transform2D(turn, Vector2(CROP, CROP), 0.0, c + off * _u()) * Transform2D(0.0, -c))


func _paint() -> void:
	var r := Rect2(Vector2.ZERO, _ci.size)
	var col := Campaign.speaker_colour(speaker)
	_ci.draw_set_transform_matrix(Transform2D.IDENTITY)
	# A dim room behind: out-of-focus lights, the channel's colour behind the head.
	_ci.draw_rect(r, col.darkened(0.88))
	_soft(p(60, 34), p(62, 58), Color(col.darkened(0.45), 0.6))
	_soft(p(72, 28), p(28, 28), Color(col.darkened(0.2), 0.25))
	_soft(p(14, 18), p(9, 9), Color(1.0, 0.72, 0.4, 0.10))
	_soft(p(86, 26), p(7, 7), Color(col, 0.16))
	_soft(p(78, 12), p(4, 4), Color(1.0, 0.85, 0.6, 0.12))
	_soft(p(22, 40), p(5, 5), Color(col, 0.08))
	if _tex != null:
		_ci.draw_texture_rect(_tex, r, false)
		return
	if _meshes.is_empty() or _built_for != _ci.size:
		_build()
	var lk := _look()
	var breathe := sin(_t * 1.5) * 0.45
	var nod := 0.0
	if talking:
		nod = (sin(_t * 5.3) * 0.5 + sin(_t * 3.1) * 0.35) * 0.55
	var head_off := Vector2(sin(_t * 0.63) * 0.6, sin(_t * 1.05) * 0.3 + breathe * 0.4 + nod)
	var turn := sin(_t * 0.47) * 0.018 + (sin(_t * 4.1) * 0.006 if talking else 0.0)
	_frame(Vector2(0, breathe * 0.5), 0.0)
	draw_mesh_on(0)  # uniform
	draw_mesh_on(1)  # neck
	_collar(lk)
	_rim_shoulders(lk, col)
	_frame(head_off, turn)
	_draw_head(lk, col)
	_ci.draw_set_transform_matrix(Transform2D.IDENTITY)


func draw_mesh_on(k: int) -> void:
	if k < _meshes.size():
		_ci.draw_mesh(_meshes[k], null)


func _draw_head(lk: Dictionary, col: Color) -> void:
	var skin: Color = lk["skin"]
	var rx: float = lk["rx"]
	draw_mesh_on(2)
	draw_mesh_on(3)
	_soft(p(50, 62), p(14, 5), Color(0, 0, 0, 0.55))  # shadow under the jaw
	if String(lk["hat"]) == "boonie" or bool(lk.get("female", false)):
		# Hair gathered at the back of the neck shows on either side.
		var hair: Color = lk["hair"]
		_ci.draw_colored_polygon(PackedVector2Array([p(50 - rx + 1, 34), p(50 - rx - 1.5, 50), p(50 - rx + 4, 58), p(50 - rx + 3, 36)]), hair.darkened(0.2))
		_ci.draw_colored_polygon(PackedVector2Array([p(50 + rx - 1, 34), p(50 + rx + 1.5, 50), p(50 + rx - 4, 58), p(50 + rx - 3, 36)]), hair.darkened(0.35))
	draw_mesh_on(4)  # face
	# Form: temples, eye sockets, cheekbones, the shadow side, the chin.
	var es: float = lk.get("es", 0.42)
	var shade := Color(skin.darkened(0.55), 0.3)
	_soft(p(50 - rx * es, 41), p(7, 4.4), shade)
	_soft(p(50 + rx * es, 41), p(7, 4.4), Color(skin.darkened(0.55), 0.34))
	_soft(p(50 - rx * 0.86, 36), p(4, 6), Color(skin.darkened(0.5), 0.25))
	_soft(p(50 - rx * 0.5, 46.5), p(5, 2.6), Color(skin.lightened(0.35), 0.22))  # lit cheekbone
	_soft(p(50 + rx * 0.6, 50), p(7, 10), Color(skin.darkened(0.55), 0.18))     # shadow side
	_soft(p(50 - rx * 0.55, 49), p(5, 4), Color(0.9, 0.35, 0.3, 0.08))
	_soft(p(50, 30.5), p(9, 3.0), Color(skin.lightened(0.3), 0.18))              # brow ridge light
	_soft(p(50, 63.5), p(5, 2.2), Color(skin.lightened(0.3), 0.2))
	if bool(lk.get("stubble", false)):
		_soft(p(50, 58), p(rx * 0.85, 8.5), Color(0.12, 0.10, 0.09, 0.26))
	_rim_face(lk, col)
	_nose(skin, float(lk.get("nl", 1.0)))
	_eyes(lk)
	_brows(lk)
	_mouth(lk)
	_marks(lk)
	for k in range(5, _meshes.size()):
		draw_mesh_on(k)
	_rim_hat(lk, col)
	_hat_details(lk)
	if bool(lk["headset"]):
		_headset(lk)


## A soft round blob of colour, fading to nothing at its edge.
func _soft(c: Vector2, rad: Vector2, col: Color) -> void:
	if _blob == null:
		_blob = GradientTexture2D.new()
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		g.add_point(0.45, Color(1, 1, 1, 0.55))
		_blob.gradient = g
		_blob.fill = GradientTexture2D.FILL_RADIAL
		_blob.fill_from = Vector2(0.5, 0.5)
		_blob.fill_to = Vector2(1.0, 0.5)
		_blob.width = 64
		_blob.height = 64
	_ci.draw_texture_rect(_blob, Rect2(c - rad, rad * 2.0), false, col)


# --- Rim light ---------------------------------------------------------------------

## A crescent of cold light down the right of an outline: the points of
## the outline on its right side, and the same pulled in toward the centre.
func _crescent(rim: PackedVector2Array, centre: Vector2, min_cos: float, depth: float, col: Color) -> void:
	var outer := PackedVector2Array()
	for q in rim:
		var d := q - centre
		if d.length() > 0.001 and d.normalized().x > min_cos:
			outer.append(q)
	if outer.size() < 3:
		return
	var poly := PackedVector2Array()
	for q in outer:
		poly.append(q)
	for k in range(outer.size() - 1, -1, -1):
		var q := outer[k]
		poly.append(q + (centre - q).normalized() * depth * _u() * (0.3 + 0.7 * maxf(0.0, (q - centre).normalized().x)))
	if Geometry2D.triangulate_polygon(poly).is_empty():
		return
	_ci.draw_colored_polygon(poly, col)


func _rim_face(lk: Dictionary, col: Color) -> void:
	var rim := _face_rim(50, 42, float(lk["rx"]), float(lk["ry"]), float(lk["jaw"]))
	_crescent(rim, p(50, 42), 0.25, 1.8, Color(col.lightened(0.45), 0.42))
	_crescent(rim, p(50, 42), 0.55, 0.7, Color(col.lightened(0.7), 0.55))


func _rim_hat(lk: Dictionary, col: Color) -> void:
	var rx: float = lk["rx"]
	match String(lk["hat"]):
		"helmet", "goggles":
			_crescent(_dome(p(50, 31), (rx + 5.5) * _u(), 17.0 * _u(), 0.18), p(50, 27), 0.3, 1.6, Color(col.lightened(0.5), 0.4))
		"boonie":
			_crescent(_ellipse(p(50, 29.5), (rx + 12) * _u(), 4.6 * _u()), p(50, 29.5), 0.5, 1.0, Color(col.lightened(0.5), 0.35))
		"beret", "peaked":
			_crescent(_ellipse(p(51, 24), (rx + 4) * _u(), 8.0 * _u()), p(51, 24), 0.55, 1.2, Color(col.lightened(0.5), 0.3))


func _rim_shoulders(lk: Dictionary, col: Color) -> void:
	var broad := 1.12 if speaker == "voss" else (0.92 if bool(lk.get("female", false)) else 1.0)
	var edge := PackedVector2Array([p(64, 67.5), p(50 + 36 * broad, 74), p(50 + 48 * broad, 84), p(50 + 50 * broad, 102),
		p(50 + 47 * broad, 102), p(50 + 45 * broad, 85), p(50 + 34 * broad, 76.5), p(63, 70)])
	_ci.draw_colored_polygon(edge, Color(col.lightened(0.4), 0.28))


# --- Features ------------------------------------------------------------------------

func _nose(skin: Color, nl: float = 1.0) -> void:
	var u := _u()
	var tip := 39.0 + 11.5 * nl
	# The shadow side of the bridge, the lit ridge, the tip, the nostrils.
	_ci.draw_colored_polygon(PackedVector2Array([p(51.5, 39), p(54.4, tip), p(52.8, tip + 1.4), p(50.8, 40)]), Color(skin.darkened(0.5), 0.5))
	_ci.draw_line(p(48.9, 38.5), p(48.7, tip - 1.5), Color(skin.lightened(0.4), 0.34), 1.4 * u)
	_soft(p(49.6, tip - 0.3), p(2.9, 2.2), Color(skin.lightened(0.42), 0.5))
	_soft(p(47.1, tip + 1.8), p(1.9, 1.3), Color(skin.darkened(0.72), 0.75))
	_soft(p(52.9, tip + 1.8), p(1.9, 1.3), Color(skin.darkened(0.72), 0.85))
	_soft(p(51, tip + 3.6), p(4.6, 1.5), Color(skin.darkened(0.6), 0.45))
	# The groove down to the lip.
	_ci.draw_line(p(49.3, 54.4), p(49.4, 56.6), Color(skin.darkened(0.4), 0.25), 0.6 * u)
	_ci.draw_line(p(50.9, 54.4), p(50.8, 56.6), Color(skin.lightened(0.3), 0.18), 0.6 * u)


func _eyes(lk: Dictionary) -> void:
	var u := _u()
	var rx: float = lk["rx"]
	var skin: Color = lk["skin"]
	var iris: Color = lk["eye"]
	var narrow := 0.75 if speaker == "kade" else (0.9 if bool(lk.get("old", false)) else 1.0)
	# A blink every few seconds (and a quick double now and then).
	var bt := fmod(_t + speaker.length() * 0.7, 4.3)
	var blink := bt < 0.11 or (speaker.length() % 2 == 0 and bt > 0.24 and bt < 0.33)
	var es: float = lk.get("es", 0.42)
	for side: float in [-1.0, 1.0]:
		var c := p(50 + side * rx * es, 41)
		var w := 3.1 * u
		var h := 1.32 * u * narrow
		# The socket's lid fold above the eye.
		var fold := PackedVector2Array()
		for k in 13:
			var a := PI * float(k) / 12.0
			fold.append(c + Vector2(-cos(a) * w * 1.1, -sin(a) * h * 2.1 - h * 0.2))
		_ci.draw_polyline(fold, Color(skin.darkened(0.55), 0.35), 0.7 * u, true)
		if blink:
			_ci.draw_line(c - Vector2(w, 0), c + Vector2(w, 0), skin.darkened(0.65), 1.3 * u)
			continue
		var almond := PackedVector2Array()
		for k in 13:
			var a := PI * float(k) / 12.0
			almond.append(c + Vector2(-cos(a) * w, -sin(a) * h * 1.15))
		for k in range(1, 12):
			var a := PI * float(k) / 12.0
			almond.append(c + Vector2(cos(a) * w, sin(a) * h * 0.8))
		_ci.draw_colored_polygon(almond, Color(0.68, 0.65, 0.6).lerp(skin, 0.28))
		# The white goes grey toward the corners and under the lid.
		_soft(c - Vector2(w * 0.85, 0), Vector2(w * 0.45, h * 1.2), Color(skin.darkened(0.5), 0.5))
		_soft(c + Vector2(w * 0.85, 0), Vector2(w * 0.45, h * 1.2), Color(skin.darkened(0.5), 0.5))
		var look := (Vector2(-0.35, 0.0) + _gaze) * u
		var ic := c + look
		_ci.draw_circle(ic + Vector2(0, 0.15) * u, h * 1.15, iris.darkened(0.3), true, -1.0, true)
		_ci.draw_circle(ic + Vector2(0.1, 0.35) * u, h * 0.9, iris.lightened(0.05), true, -1.0, true)
		_ci.draw_circle(ic + Vector2(0, 0.15) * u, h * 0.45, Color(0.02, 0.015, 0.015), true, -1.0, true)
		_ci.draw_circle(ic + Vector2(-0.45, -0.25) * u, 0.36 * u, Color(1, 1, 1, 0.75), true, -1.0, true)
		# The upper lid casts a shadow on the eye; a heavy lash line; a soft lower lid.
		var lid_shadow := PackedVector2Array()
		for k in 13:
			var a := PI * float(k) / 12.0
			lid_shadow.append(c + Vector2(-cos(a) * w, -sin(a) * h * 1.15))
		for k in range(11, 0, -1):
			var a := PI * float(k) / 12.0
			lid_shadow.append(c + Vector2(-cos(a) * w * 0.92, -sin(a) * h * 0.2))
		# The upper lid itself, in skin, over the top of the iris; then its shadow.
		_ci.draw_colored_polygon(lid_shadow, Color(skin.darkened(0.12), 0.85))
		_ci.draw_line(c + Vector2(-w * 0.85, -h * 0.2), c + Vector2(w * 0.85, -h * 0.2), Color(0.08, 0.05, 0.04, 0.35), 0.8 * u)
		var lid := PackedVector2Array()
		for k in 13:
			var a := PI * float(k) / 12.0
			lid.append(c + Vector2(-cos(a) * w * 1.05, -sin(a) * h * 1.2))
		_ci.draw_polyline(lid, Color(0.06, 0.04, 0.035, 0.9), 1.0 * u, true)
		_ci.draw_line(c + Vector2(-w * 0.8, h * 0.95), c + Vector2(w * 0.8, h * 0.95), Color(skin.lightened(0.2), 0.3), 0.7 * u)
		_soft(c + Vector2(0, h * 2.3), Vector2(w * 1.1, h * 0.9), Color(skin.darkened(0.45), 0.28))


func _brows(lk: Dictionary) -> void:
	var u := _u()
	var rx: float = lk["rx"]
	var hair: Color = lk["hair"]
	var tilt: float = lk["brow"]
	# Brows lift a little now and then while speaking.
	var lift := (maxf(0.0, sin(_t * 1.7)) * 0.5) if talking else 0.0
	var thick := 0.85 if bool(lk.get("female", false)) else 1.15
	for side: float in [-1.0, 1.0]:
		var inner := p(50 + side * 2.6, 37.4 + maxf(-tilt, 0.0) * 1.0 - lift)
		var mid := p(50 + side * rx * 0.42, 36.7 - tilt * 0.45 - lift)
		var outer := p(50 + side * rx * 0.82, 37.9 - tilt * 0.2 - lift * 0.5)
		var brow := PackedVector2Array([inner + Vector2(0, -1.0) * u * thick, mid + Vector2(0, -1.1) * u * thick, outer + Vector2(0, -0.4) * u,
			outer + Vector2(0, 0.3) * u, mid + Vector2(0, 0.7) * u * thick, inner + Vector2(0, 1.0) * u * thick])
		_ci.draw_colored_polygon(brow, Color(hair.darkened(0.15), 0.92))


func _mouth(lk: Dictionary) -> void:
	var u := _u()
	var skin: Color = lk["skin"]
	var full: float = lk["lips"]
	var smile: float = lk.get("smile", 0.0)
	var lip := skin.lerp(Color(0.62, 0.24, 0.22), 0.45).darkened(0.08)
	var open := 0.0
	var wide := 0.0
	if talking:
		# Syllables: the jaw opens and closes, the lips round and widen.
		open = maxf(0.0, sin(_t * 13.0) * 0.6 + sin(_t * 7.3) * 0.5) * 1.3
		wide = sin(_t * 4.7) * 0.6
	var y := 58.4
	var w := 5.6 + wide
	var cl := p(50 - w, y - smile * 0.6)
	var cr := p(50 + w, y - smile * 0.6)
	if open > 0.1:
		_ci.draw_colored_polygon(PackedVector2Array([cl, p(50, y - 0.2), cr, p(50, y + open)]), Color(0.10, 0.035, 0.035))
		if open > 0.7:
			# A glimpse of the upper teeth.
			_ci.draw_colored_polygon(PackedVector2Array([p(50 - w * 0.6, y - 0.1), p(50 + w * 0.6, y - 0.1), p(50 + w * 0.5, y + 0.45), p(50 - w * 0.5, y + 0.45)]),
				Color(0.78, 0.74, 0.68, 0.8))
	var upper := PackedVector2Array([cl, p(47.4, y - 1.45 * full), p(50, y - 0.85 * full), p(52.6, y - 1.45 * full), cr, p(50, y + 0.2)])
	_ci.draw_colored_polygon(upper, lip.darkened(0.25))
	var lower := PackedVector2Array([cl, p(50, y + 0.3 + open), cr, p(52.7, y + 2.0 * full + open), p(47.3, y + 2.0 * full + open)])
	_ci.draw_colored_polygon(lower, lip.lightened(0.06))
	_soft(p(49.3, y + 1.0 * full + open), p(2.4, 0.8), Color(1, 1, 1, 0.22))
	_ci.draw_line(cl, p(50, y + 0.25 + open * 0.5), Color(0.1, 0.04, 0.03, 0.95), 1.0 * u)
	_ci.draw_line(p(50, y + 0.25 + open * 0.5), cr, Color(0.1, 0.04, 0.03, 0.95), 1.0 * u)
	_soft(cl, p(1.2, 1.0), Color(skin.darkened(0.6), 0.4))
	_soft(cr, p(1.2, 1.0), Color(skin.darkened(0.6), 0.4))
	_soft(p(50, y + 3.6 + open), p(3.6, 1.1), Color(skin.darkened(0.55), 0.28))


## Freckles, a scar, the lines of age, a moustache.
func _marks(lk: Dictionary) -> void:
	var u := _u()
	var skin: Color = lk["skin"]
	var rx: float = lk["rx"]
	if bool(lk.get("freckles", false)):
		var spots: Array[Vector2] = [Vector2(45, 46), Vector2(46.5, 48), Vector2(44, 49), Vector2(47.5, 45.5), Vector2(53, 46), Vector2(55, 48),
			Vector2(52.5, 48.5), Vector2(56, 46.5), Vector2(49, 47), Vector2(51, 46.5), Vector2(42.5, 47.5), Vector2(57.5, 48.5)]
		for s in spots:
			_ci.draw_circle(p(s.x, s.y), 0.42 * u, Color(skin.darkened(0.35), 0.6), true, -1.0, true)
	if bool(lk.get("old", false)):
		var line_c := Color(skin.darkened(0.5), 0.45)
		for side: float in [-1.0, 1.0]:
			var ox := 50 + side * rx * 0.68
			_ci.draw_line(p(ox, 40.5), p(ox + side * 2.2, 39.6), line_c, 0.6 * u)
			_ci.draw_line(p(ox, 42), p(ox + side * 2.4, 42.6), line_c, 0.6 * u)
			_ci.draw_polyline(PackedVector2Array([p(50 + side * 3.6, 52.5), p(50 + side * 5.2, 55.5), p(50 + side * 6.0, 59.0)]), line_c, 0.7 * u, true)
			_ci.draw_line(p(50 + side * rx * 0.42 - 2.5, 44.2), p(50 + side * rx * 0.42 + 2.5, 44.4), Color(skin.darkened(0.45), 0.3), 0.6 * u)
		_ci.draw_line(p(44, 32.5), p(56, 32.3), Color(skin.darkened(0.45), 0.3), 0.6 * u)
	if bool(lk.get("moustache", false)):
		var hair: Color = lk["hair"]
		_ci.draw_colored_polygon(PackedVector2Array([p(43.5, 57.4), p(46, 54.6), p(50, 55.2), p(54, 54.6), p(56.5, 57.4), p(52, 56.6), p(50, 57.0), p(48, 56.6)]), hair.darkened(0.1))
	if bool(lk.get("scar", false)):
		_ci.draw_line(p(56.5, 43.5), p(61.0, 53.0), Color(skin.darkened(0.45), 0.6), 1.3 * u)
		_ci.draw_line(p(56.2, 43.6), p(60.7, 53.1), Color(skin.lightened(0.25), 0.65), 0.6 * u)


func _collar(lk: Dictionary) -> void:
	var uni: Color = lk["uniform"]
	if bool(lk.get("high_collar", false)):
		_ci.draw_colored_polygon(PackedVector2Array([p(37, 64), p(63, 64), p(66, 74), p(34, 74)]), uni.darkened(0.25))
		_ci.draw_colored_polygon(PackedVector2Array([p(36, 67), p(43, 67), p(43, 73), p(35.5, 73)]), Color(0.55, 0.08, 0.07))
		_ci.draw_colored_polygon(PackedVector2Array([p(57, 67), p(64, 67), p(64.5, 73), p(57, 73)]), Color(0.55, 0.08, 0.07))
		return
	if bool(lk.get("tie", false)):
		_ci.draw_colored_polygon(PackedVector2Array([p(40, 67), p(60, 67), p(50, 84)]), Color(0.70, 0.66, 0.55))
		_ci.draw_colored_polygon(PackedVector2Array([p(48.4, 68.5), p(51.6, 68.5), p(52.5, 84), p(50, 87), p(47.5, 84)]), Color(0.14, 0.15, 0.12))
	else:
		_ci.draw_colored_polygon(PackedVector2Array([p(40, 67), p(60, 67), p(50, 80)]), uni.darkened(0.5))
	_ci.draw_colored_polygon(PackedVector2Array([p(38.5, 66), p(50, 81), p(44, 92), p(30, 73)]), uni.darkened(0.12))
	_ci.draw_colored_polygon(PackedVector2Array([p(61.5, 66), p(50, 81), p(56, 92), p(70, 73)]), uni.darkened(0.25))
	# Seams and a strap across the chest, a name tape and a rank tab.
	_ci.draw_line(p(30, 73), p(14, 100), Color(0, 0, 0, 0.25), 0.8 * _u())
	_ci.draw_line(p(70, 73), p(86, 100), Color(0, 0, 0, 0.3), 0.8 * _u())
	_ci.draw_colored_polygon(PackedVector2Array([p(22, 76), p(26, 74), p(44, 100), p(39, 100)]), Color(uni.darkened(0.55), 0.85))
	_ci.draw_rect(Rect2(p(62, 86), p(15, 3.2)), Color(uni.darkened(0.5), 0.95))
	_ci.draw_rect(Rect2(p(27, 85), p(5, 3)), Color(Campaign.speaker_colour(speaker), 0.6))


func _hat_details(lk: Dictionary) -> void:
	var u := _u()
	var rx: float = lk["rx"]
	match String(lk["hat"]):
		"helmet", "goggles":
			# Chin straps down the cheeks, the brim's edge and its shadow on the brow.
			_soft(p(50, 33), p(rx + 2, 3.2), Color(0, 0, 0, 0.35))
			for side: float in [-1.0, 1.0]:
				_ci.draw_line(p(50 + side * (rx - 0.5), 31.5), p(50 + side * rx * 0.62, 59), Color(0.08, 0.08, 0.06, 0.85), 1.1 * u)
			_ci.draw_line(p(50 - rx - 5, 30.5), p(50 + rx + 5, 30.5), Color(0, 0, 0, 0.5), 1.0 * u)
			# A cover band and a scuffed highlight on the shell.
			_ci.draw_line(p(50 - rx - 3, 25.5), p(50 + rx + 3, 25.5), Color(0.1, 0.1, 0.08, 0.5), 1.4 * u)
			_soft(p(42, 19), p(6, 3), Color(1, 1, 1, 0.1))
			if String(lk["hat"]) == "goggles":
				_ci.draw_colored_polygon(PackedVector2Array([p(50 - rx - 4, 21.5), p(50 + rx + 4, 21.5), p(50 + rx + 4.5, 25.5), p(50 - rx - 4.5, 25.5)]), Color(0.08, 0.08, 0.07))
				for side: float in [-1.0, 1.0]:
					var gc := p(50 + side * 7.2, 23.5)
					_ci.draw_rect(Rect2(gc - p(5, 3.2), p(10, 6.4)), Color(0.12, 0.12, 0.11))
					_ci.draw_rect(Rect2(gc - p(4.2, 2.5), p(8.4, 5.0)), Color(0.18, 0.28, 0.30))
					_ci.draw_line(gc + p(-3, -1.5), gc + p(1, -1.5), Color(0.8, 0.95, 1.0, 0.6), 0.8 * u)
		"boonie":
			_ci.draw_colored_polygon(PackedVector2Array([p(50 - rx - 3, 25.5), p(50 + rx + 3, 25.5), p(50 + rx + 3.2, 28), p(50 - rx - 3.2, 28)]), Color(0.20, 0.19, 0.14))
			_soft(p(50, 33), p(rx + 4, 3.5), Color(0, 0, 0, 0.35))
		"peaked":
			_ci.draw_colored_polygon(PackedVector2Array([p(50 - rx + 1, 30), p(50 + rx - 1, 30), p(50 + rx - 3, 34.5), p(50 - rx + 3, 34.5)]), Color(0.04, 0.04, 0.04))
			_ci.draw_line(p(50 - rx + 4, 33.2), p(50 + rx - 4, 33.2), Color(1, 1, 1, 0.22), 0.8 * u)
			_ci.draw_line(p(50 - rx + 2, 29.8), p(50 + rx - 2, 29.8), Color(0.78, 0.62, 0.25), 1.2 * u)
			_soft(p(50, 36), p(rx, 2.5), Color(0, 0, 0, 0.35))
			_soft(p(50, 22), p(3.6, 3.6), Color(0.95, 0.78, 0.35, 0.9))
			_ci.draw_circle(p(50, 22), 1.6 * u, Color(0.85, 0.68, 0.28), true, -1.0, true)
		"beret":
			_ci.draw_line(p(50 - rx - 1, 30.5), p(50 + rx + 2, 29.2), Color(0.05, 0.03, 0.03), 1.6 * u)
			_ci.draw_circle(p(41, 25), 2.0 * u, Color(0.72, 0.72, 0.70), true, -1.0, true)
			_ci.draw_circle(p(41, 25), 1.0 * u, Color(0.45, 0.10, 0.08), true, -1.0, true)


func _headset(lk: Dictionary) -> void:
	var u := _u()
	var rx: float = lk["rx"]
	var c := p(50 - rx - 0.5, 45)
	_ci.draw_circle(c, 5.2 * u, Color(0.06, 0.06, 0.06), true, -1.0, true)
	_ci.draw_circle(c + Vector2(-0.8, -0.8) * u, 3.6 * u, Color(0.13, 0.13, 0.12), true, -1.0, true)
	_ci.draw_arc(c, 5.2 * u, PI * 1.1, PI * 1.6, 12, Color(1, 1, 1, 0.12), 0.8 * u, true)
	_ci.draw_polyline(PackedVector2Array([c + Vector2(1.5, 3.5) * u, p(41, 56), p(45.5, 58.5)]), Color(0.07, 0.07, 0.07), 1.5 * u, true)
	_ci.draw_circle(p(46, 58.6), 1.6 * u, Color(0.05, 0.05, 0.05), true, -1.0, true)


# --- Feed marks ----------------------------------------------------------------------

func _draw_overlay() -> void:
	var r := Rect2(Vector2.ZERO, size)
	var col := Campaign.speaker_colour(speaker)
	var enemy := speaker == "kade"
	for y in range(0, int(r.size.y), 3):
		_over.draw_line(Vector2(0, y), Vector2(r.size.x, y), Color(0, 0, 0, 0.05), 1.0)
	var roll := fmod(_t * 16.0, r.size.y + 30.0) - 15.0
	_over.draw_rect(Rect2(Vector2(0, roll), Vector2(r.size.x, 9.0)), Color(col, 0.04))
	if _switch > 0.0:
		_over.draw_rect(r, Color(col.lightened(0.5), 0.25 * _switch))
	var m := 5.0
	var l := 9.0
	var cc := Color(col, 0.8)
	for corner: Vector2 in [Vector2(m, m), Vector2(r.size.x - m, m), Vector2(m, r.size.y - m), Vector2(r.size.x - m, r.size.y - m)]:
		var sx := 1.0 if corner.x < r.size.x * 0.5 else -1.0
		var sy := 1.0 if corner.y < r.size.y * 0.5 else -1.0
		_over.draw_line(corner, corner + Vector2(l * sx, 0), cc, 1.5)
		_over.draw_line(corner, corner + Vector2(0, l * sy), cc, 1.5)
	for k in 4:
		var on := talking and (sin(_t * 9.0 + k * 1.3) > -0.4 or k < 2)
		var hh := 3.0 + k * 2.5
		_over.draw_rect(Rect2(Vector2(r.size.x - 26.0 + k * 5.0, 19.0 - hh), Vector2(3, hh)), Color(col, 0.95 if on else 0.25))
	if talking and fmod(_t, 1.2) < 0.8:
		_over.draw_circle(Vector2(10, r.size.y - 10), 2.6, Color(1.0, 0.3, 0.25) if enemy else Color(0.4, 1.0, 0.5), true, -1.0, true)
	_over.draw_rect(r, Color(col, 0.55), false, 1.5)


# --- Lit meshes -------------------------------------------------------------------

## Builds this speaker's meshes, in drawing order: 0 uniform, 1 neck,
## 2 and 3 ears, 4 face, 5 and on headgear.
func _build() -> void:
	_built_for = _ci.size
	_meshes.clear()
	var lk := _look()
	var skin: Color = lk["skin"]
	var uni: Color = lk["uniform"]
	var rx: float = lk["rx"]
	var ry: float = lk["ry"]
	var broad := 1.12 if speaker == "voss" else (0.92 if bool(lk.get("female", false)) else 1.0)
	var sh := PackedVector2Array([p(50 - 50 * broad, 102), p(50 - 48 * broad, 84), p(50 - 36 * broad, 74), p(36, 67.5), p(64, 67.5),
		p(50 + 36 * broad, 74), p(50 + 48 * broad, 84), p(50 + 50 * broad, 102)])
	_meshes.append(_lit(_smooth(sh, 3), p(50, 92), uni, 0.45, 0.5, 0.6, 0.04))
	_meshes.append(_lit(PackedVector2Array([p(40.0, 56), p(60.0, 56), p(62.5, 70), p(37.5, 70)]), p(50, 64), skin.darkened(0.22), 0.7, 0.45, 0.45, 0.02))
	_meshes.append(_lit(_ellipse(p(50 - rx + 1.0, 45), 2.8 * _u(), 5.6 * _u()), p(50 - rx + 1.0, 45), skin.darkened(0.08), 0.8, 0.4, 0.6, 0.05))
	_meshes.append(_lit(_ellipse(p(50 + rx - 1.0, 45), 2.8 * _u(), 5.6 * _u()), p(50 + rx - 1.0, 45), skin.darkened(0.25), 0.8, 0.3, 0.6, 0.05))
	var lum := skin.r * 0.3 + skin.g * 0.59 + skin.b * 0.11
	var fill := clampf(0.47 + (0.45 - lum) * 0.7, 0.42, 0.66)
	_meshes.append(_lit(_face_rim(50, 42, rx, ry, float(lk["jaw"])), p(47.5, 40), skin, 1.0, fill, 0.62, 0.07 + (0.45 - lum) * 0.15))
	var hair: Color = lk["hair"]
	match String(lk["hat"]):
		"helmet", "goggles":
			var shell := _dome(p(50, 31), (rx + 5.5) * _u(), 17.0 * _u(), 0.18)
			_meshes.append(_lit(shell, p(46, 22), lk["uniform"].lightened(0.06), 1.0, 0.38, 0.75, 0.12))
		"boonie":
			# Hair at the temples, the crown, then the wide floppy brim.
			_meshes.append(_lit(PackedVector2Array([p(50 - rx, 29), p(50 + rx, 29), p(50 + rx - 1, 36), p(50 - rx + 1, 36)]), p(50, 31), hair, 0.6, 0.5, 0.6, 0.12))
			_meshes.append(_lit(_dome(p(50, 28.5), (rx + 2.5) * _u(), 12.0 * _u(), 0.1), p(47, 22), Color(0.50, 0.46, 0.34), 1.0, 0.42, 0.7, 0.05))
			_meshes.append(_lit(_ellipse(p(50, 29.5), (rx + 12) * _u(), 4.6 * _u()), p(48, 28.5), Color(0.47, 0.43, 0.31), 0.5, 0.42, 0.65, 0.04))
		"peaked":
			_meshes.append(_lit(PackedVector2Array([p(50 - rx, 30), p(50 - rx - 1, 33), p(50 - rx + 2, 37), p(50 - rx + 3, 31)]), p(50 - rx + 1, 33), hair, 0.4, 0.55, 0.5, 0.1))
			_meshes.append(_lit(PackedVector2Array([p(50 + rx, 30), p(50 + rx + 1, 33), p(50 + rx - 2, 37), p(50 + rx - 3, 31)]), p(50 + rx - 1, 33), hair.darkened(0.2), 0.4, 0.55, 0.5, 0.1))
			var crown := _smooth(PackedVector2Array([p(50 - rx + 0.5, 31), p(50 - rx - 3.5, 16), p(50, 12.5), p(50 + rx + 3.5, 16), p(50 + rx - 0.5, 31)]), 2)
			_meshes.append(_lit(crown, p(48, 22), lk["uniform"].darkened(0.1), 0.7, 0.4, 0.68, 0.06))
		"beret":
			_meshes.append(_lit(PackedVector2Array([p(50 - rx, 30), p(50 + rx, 30), p(50 + rx - 1, 35), p(50 - rx + 1, 35)]), p(50, 32), hair, 0.5, 0.55, 0.5, 0.12))
			var beret := _smooth(PackedVector2Array([p(50 - rx - 1, 31), p(50 - rx + 1, 23), p(44, 17.5), p(56, 16.5), p(50 + rx + 6, 21),
				p(50 + rx + 7.5, 27.5), p(50 + rx + 2, 30)]), 3)
			_meshes.append(_lit(beret, p(52, 23), Color(0.24, 0.05, 0.06), 1.0, 0.42, 0.72, 0.07))


## A mesh filling the outline, each vertex lit as if the shape bulged
## toward the viewer from its edge to its centre.
func _lit(rim: PackedVector2Array, centre: Vector2, base: Color, bulge: float, ambient: float, diffuse: float, spec: float) -> ArrayMesh:
	var rings := 7
	var n := rim.size()
	var light := LIGHT.normalized()
	var half := (light + Vector3(0, 0, 1)).normalized()
	var verts := PackedVector2Array()
	var cols := PackedColorArray()
	verts.append(centre)
	cols.append(_shade(base, Vector3(0, 0, 1), light, half, ambient, diffuse, spec))
	for k in range(1, rings + 1):
		var t := float(k) / float(rings)
		for i in n:
			var d := rim[i] - centre
			var dir := d.normalized() if d.length() > 0.001 else Vector2.ZERO
			var s := sin(t * PI * 0.5) * bulge
			var nrm := Vector3(dir.x * s, dir.y * s, maxf(0.05, cos(t * PI * 0.5 * bulge))).normalized()
			verts.append(centre + d * t)
			cols.append(_shade(base, nrm, light, half, ambient, diffuse, spec))
	var idx := PackedInt32Array()
	for i in n:
		idx.append_array([0, 1 + i, 1 + (i + 1) % n])
	for k in range(1, rings):
		var a0 := 1 + (k - 1) * n
		var b0 := 1 + k * n
		for i in n:
			var j := (i + 1) % n
			idx.append_array([a0 + i, b0 + i, b0 + j, a0 + i, b0 + j, a0 + j])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Warm key light with a cooler, darker shadow side.
func _shade(base: Color, nrm: Vector3, light: Vector3, half: Vector3, ambient: float, diffuse: float, spec: float) -> Color:
	var d := maxf(0.0, nrm.dot(light))
	var s := pow(maxf(0.0, nrm.dot(half)), 22.0) * spec
	var k := ambient + diffuse * d
	var warm := Color(1.04, 0.98, 0.9).lerp(Color(0.86, 0.9, 1.0), 1.0 - d)
	return Color(base.r * k * warm.r + s, base.g * k * warm.g + s, base.b * k * warm.b + s, 1.0)


## A face outline: an oval whose lower half narrows to the jaw and chin.
func _face_rim(cx: float, cy: float, rx: float, ry: float, jaw: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for k in 48:
		var a := TAU * float(k) / 48.0
		var s := sin(a)
		var x := cx + rx * cos(a) * (1.0 - jaw * 0.75 * pow(maxf(0.0, s), 2.4))
		var y := cy + ry * s
		out.append(p(x, y))
	return out


func _ellipse(c: Vector2, rx: float, ry: float, n: int = 28) -> PackedVector2Array:
	var out := PackedVector2Array()
	for k in n:
		var a := TAU * float(k) / float(n)
		out.append(c + Vector2(cos(a) * rx, sin(a) * ry))
	return out


## The top of an ellipse with a slightly curved lower edge: a helmet or crown.
func _dome(c: Vector2, rx: float, ry: float, sag: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for k in 25:
		var a := PI + PI * float(k) / 24.0
		out.append(c + Vector2(cos(a) * rx, sin(a) * ry))
	for k in range(1, 12):
		var t := float(k) / 12.0
		out.append(c + Vector2(rx - 2.0 * rx * t, sin(t * PI) * ry * sag))
	return out


## Rounds a polygon's corners by cutting each one (Chaikin), `passes` times.
func _smooth(poly: PackedVector2Array, passes: int) -> PackedVector2Array:
	var cur := poly
	for k in passes:
		var nxt := PackedVector2Array()
		var n := cur.size()
		for i in n:
			var a := cur[i]
			var b := cur[(i + 1) % n]
			nxt.append(a.lerp(b, 0.25))
			nxt.append(a.lerp(b, 0.75))
		cur = nxt
	return cur
