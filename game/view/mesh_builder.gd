class_name MeshBuilder
extends RefCounted
## Builds flat-shaded meshes from boxes, cylinders and domes. Colours go in
## vertex colour; the alpha channel tells the unit shader where the colour
## comes from (see unit.gdshader).

const FIXED := 1.0
const GLOW := 0.8
const PAINT := 0.5
const TEAM := 0.0

## Surface kinds: which photographed material the unit shader lays over the
## colour (see ModelKit.SURFACES for the matching textures). 0 is plain.
const S_NONE := 0
const S_PAINT := 1     ## Painted steel with chips: armour, machinery.
const S_RIBBED := 2    ## Box-profile cladding sheet.
const S_CONCRETE := 3  ## Cast concrete with formwork marks.
const S_ASPHALT := 4   ## Cracked asphalt: pads, flat roofs.
const S_FABRIC := 5    ## Coarse cloth: sandbags, canvas, uniforms.
const S_SHUTTER := 6   ## Roller shutter slats.
const S_TREAD := 7     ## Tread plate.
const S_PANEL := 8     ## Smooth painted panels with seams.

var metal: float = 0.0
var rough: float = 0.8
var surf: int = 0
var leg: Vector2 = Vector2.ZERO
## How much lighter the chamfered edges of bbox are than its faces.
var edge_gain: float = 1.28
var xf: Transform3D = Transform3D.IDENTITY

var _st: SurfaceTool
var _smooth: bool = false


## smooth = true shares normals between faces, for rounded things.
func _init(smooth: bool = false) -> void:
	_smooth = smooth
	_st = SurfaceTool.new()
	_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_st.set_smooth_group(0 if smooth else -1)


static func fixed(r: float, g: float, b: float) -> Color:
	return Color(Color(r, g, b).srgb_to_linear(), FIXED)


static func glow(r: float, g: float, b: float) -> Color:
	return Color(Color(r, g, b).srgb_to_linear(), GLOW)


## Party paint, shade is a brightness factor (0.625 is the party colour as is).
static func paint(shade: float = 0.625) -> Color:
	return Color(shade, shade, shade, PAINT)


static func team(shade: float = 1.0) -> Color:
	return Color(shade, shade, shade, TEAM)


func mat(metallic: float, roughness: float, surface: int = 0) -> void:
	metal = metallic
	rough = roughness
	surf = surface


func _v(p: Vector3, c: Color) -> void:
	_st.set_color(c)
	_st.set_uv(Vector2(metal, rough))
	_st.set_uv2(Vector2(leg.x, float(surf)))
	_st.add_vertex(xf * p)


func tri(a: Vector3, b: Vector3, c: Vector3, col: Color) -> void:
	_v(a, col)
	_v(b, col)
	_v(c, col)


func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	tri(a, b, c, col)
	tri(a, c, d, col)


## A box centred on c. top scales the upper face in x and z, which gives
## wedges, glacis plates and tapered turrets. shift slides the upper face.
func box(c: Vector3, size: Vector3, col: Color, top: Vector2 = Vector2.ONE, shift: Vector3 = Vector3.ZERO) -> void:
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5
	var tx := hx * top.x
	var tz := hz * top.y
	var p: Array[Vector3] = [
		c + Vector3(-hx, -hy, -hz), c + Vector3(hx, -hy, -hz), c + Vector3(hx, -hy, hz), c + Vector3(-hx, -hy, hz),
		c + shift + Vector3(-tx, hy, -tz), c + shift + Vector3(tx, hy, -tz), c + shift + Vector3(tx, hy, tz), c + shift + Vector3(-tx, hy, tz)
	]
	quad(p[4], p[5], p[6], p[7], col)
	quad(p[3], p[2], p[1], p[0], col)
	quad(p[7], p[6], p[2], p[3], col)
	quad(p[5], p[4], p[0], p[1], col)
	quad(p[6], p[5], p[1], p[2], col)
	quad(p[4], p[7], p[3], p[0], col)


func _edge_col(col: Color) -> Color:
	if col.a > 0.9:
		return Color(minf(col.r * edge_gain + 0.004, 1.0), minf(col.g * edge_gain + 0.004, 1.0), minf(col.b * edge_gain + 0.004, 1.0), col.a)
	if col.a > 0.65:
		return col
	var k := minf(col.r * (1.0 + (edge_gain - 1.0) * 0.8), 1.0)
	return Color(k, k, k, col.a)


## Adds a flat polygon (3 or 4 corners) wound so that it faces away from
## the point `inside`.
func _face(pts: Array[Vector3], inside: Vector3, col: Color) -> void:
	var nrm := (pts[1] - pts[0]).cross(pts[2] - pts[0])
	var mid := (pts[0] + pts[1] + pts[2]) / 3.0
	var flip := nrm.dot(mid - inside) > 0.0
	if pts.size() == 3:
		if flip:
			tri(pts[0], pts[2], pts[1], col)
		else:
			tri(pts[0], pts[1], pts[2], col)
	elif flip:
		quad(pts[3], pts[2], pts[1], pts[0], col)
	else:
		quad(pts[0], pts[1], pts[2], pts[3], col)


## Like box, but every edge is chamfered by `bevel` so it catches the light
## the way a real machined or cast edge does. Edges come out a little
## lighter and smoother than the faces: worn paint, rubbed concrete.
func bbox(c: Vector3, size: Vector3, col: Color, bevel: float = 0.02, top: Vector2 = Vector2.ONE, shift: Vector3 = Vector3.ZERO) -> void:
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5
	var b := minf(bevel, minf(hx, minf(hy, hz)) * 0.6)
	b = minf(b, minf(hx * top.x, hz * top.y) * 0.6)
	if b <= 0.0005:
		box(c, size, col, top, shift)
		return
	# Corner k: bit 0 = +x, bit 1 = +y, bit 2 = +z.
	var p: Array[Vector3] = []
	for k in 8:
		var sx := 1.0 if k & 1 else -1.0
		var sy := 1.0 if k & 2 else -1.0
		var sz := 1.0 if k & 4 else -1.0
		if sy > 0.0:
			p.append(c + shift + Vector3(sx * hx * top.x, hy, sz * hz * top.y))
		else:
			p.append(c + Vector3(sx * hx, -hy, sz * hz))
	var centre := c + shift * 0.5
	# f[k][a]: corner k pulled in along the two axes other than a; it is a
	# corner of the face that is perpendicular to axis a.
	var f: Array = []
	for k in 8:
		var trio: Array[Vector3] = []
		for a in 3:
			var q := p[k]
			for o in 3:
				if o != a:
					q += (p[k ^ (1 << o)] - p[k]).normalized() * b
			trio.append(q)
		f.append(trio)
	var ecol := _edge_col(col)
	var keep_rough := rough
	for a in 3:
		var o1 := (a + 1) % 3
		var o2 := (a + 2) % 3
		for s in 2:
			var k0 := s << a
			var ring: Array[Vector3] = [f[k0][a], f[k0 | (1 << o1)][a], f[k0 | (1 << o1) | (1 << o2)][a], f[k0 | (1 << o2)][a]]
			_face(ring, centre, col)
	rough = maxf(keep_rough - 0.18, 0.08)
	# Twelve edges: each runs along axis a between two corners.
	for a in 3:
		var o1 := (a + 1) % 3
		var o2 := (a + 2) % 3
		for s in 4:
			var k0 := ((s & 1) << o1) | ((s >> 1) << o2)
			var k1 := k0 | (1 << a)
			var strip: Array[Vector3] = [f[k0][o1], f[k1][o1], f[k1][o2], f[k0][o2]]
			_face(strip, centre, ecol)
	for k in 8:
		var cap: Array[Vector3] = [f[k][0], f[k][1], f[k][2]]
		_face(cap, centre, ecol)
	rough = keep_rough


## A round bar from a to b.
func rod(a: Vector3, b: Vector3, r: float, col: Color, n: int = 6, r_end: float = -1.0) -> void:
	var d := b - a
	var length := d.length()
	if length < 0.0001:
		return
	var y := d / length
	var x := y.cross(Vector3.RIGHT if absf(y.x) < 0.9 else Vector3.BACK).normalized()
	var z := x.cross(y)
	var keep := xf
	xf = keep * Transform3D(Basis(x, y, z), (a + b) * 0.5)
	cyl(Vector3.ZERO, r, r if r_end < 0.0 else r_end, length, n, col)
	xf = keep


## A prism with n sides along an axis (0 x, 1 y, 2 z), from radius r0 at
## the start to r1 at the end.
func cyl(c: Vector3, r0: float, r1: float, length: float, n: int, col: Color, axis: int = 1, squash: float = 1.0) -> void:
	var a_axis := Vector3.UP
	var u := Vector3.RIGHT
	var v := Vector3.BACK
	if axis == 0:
		a_axis = Vector3.RIGHT
		u = Vector3.UP
		v = Vector3.BACK
	elif axis == 2:
		a_axis = Vector3.BACK
		u = Vector3.RIGHT
		v = Vector3.UP
	var lo := c - a_axis * length * 0.5
	var hi := c + a_axis * length * 0.5
	var rounded := n >= 8 and not _smooth
	for i in n:
		var a0 := TAU * (float(i) + 0.5) / float(n)
		var a1 := TAU * (float(i) + 1.5) / float(n)
		var d0 := u * cos(a0) + v * sin(a0) * squash
		var d1 := u * cos(a1) + v * sin(a1) * squash
		var flip := axis != 1
		if flip:
			quad(hi + d0 * r1, hi + d1 * r1, lo + d1 * r0, lo + d0 * r0, col)
			tri(hi, hi + d1 * r1, hi + d0 * r1, col)
			tri(lo, lo + d0 * r0, lo + d1 * r0, col)
		else:
			quad(hi + d1 * r1, hi + d0 * r1, lo + d0 * r0, lo + d1 * r0, col)
			tri(hi, hi + d0 * r1, hi + d1 * r1, col)
			tri(lo, lo + d1 * r0, lo + d0 * r0, col)


## Upper half of a low-poly sphere sitting on c.
func dome(c: Vector3, r: float, col: Color, segs: int = 8, rings: int = 3, squash: float = 1.0, full: bool = false) -> void:
	var start := -rings if full else 0
	if not _smooth:
		_st.set_smooth_group(2)
	for j in range(start, rings):
		var t0 := PI * 0.5 * float(j) / float(rings)
		var t1 := PI * 0.5 * float(j + 1) / float(rings)
		for i in segs:
			var a0 := TAU * float(i) / float(segs)
			var a1 := TAU * float(i + 1) / float(segs)
			var p00 := c + Vector3(cos(a0) * cos(t0), sin(t0) * squash, sin(a0) * cos(t0)) * r
			var p10 := c + Vector3(cos(a1) * cos(t0), sin(t0) * squash, sin(a1) * cos(t0)) * r
			var p01 := c + Vector3(cos(a0) * cos(t1), sin(t1) * squash, sin(a0) * cos(t1)) * r
			var p11 := c + Vector3(cos(a1) * cos(t1), sin(t1) * squash, sin(a1) * cos(t1)) * r
			tri(p01, p00, p10, col)
			if j < rings - 1:
				tri(p01, p10, p11, col)


static func _lump(p: Vector3, k: float) -> float:
	return sin(p.x * 7.3 + k) * cos(p.y * 5.9 + k * 1.7) * sin(p.z * 6.7 - k * 0.6)


## A whole rounded lump: a sphere pushed in and out by a wobble, shaded
## from bottom to top. Used for tree crowns, bushes and boulders.
func blob(c: Vector3, r: Vector3, bottom: Color, top: Color, segs: int = 10, rings: int = 6, lump: float = 0.2, key: float = 0.0) -> void:
	var pts: Array = []
	for j in rings + 1:
		var row: Array = []
		var t := -PI * 0.5 + PI * float(j) / float(rings)
		for i in segs + 1:
			var a := TAU * float(i % segs) / float(segs)
			var d := Vector3(cos(a) * cos(t), sin(t), sin(a) * cos(t))
			var k := 1.0 + lump * _lump(d * 1.7, key) + lump * 0.5 * _lump(d * 3.9, key + 3.0)
			row.append(c + d * r * k)
		pts.append(row)
	for j in rings:
		var c0 := bottom.lerp(top, float(j) / float(rings))
		var c1 := bottom.lerp(top, float(j + 1) / float(rings))
		for i in segs:
			var p00: Vector3 = pts[j][i]
			var p10: Vector3 = pts[j][i + 1]
			var p01: Vector3 = pts[j + 1][i]
			var p11: Vector3 = pts[j + 1][i + 1]
			if j > 0:
				_v(p01, c1)
				_v(p00, c0)
				_v(p10, c0)
			if j < rings - 1:
				_v(p01, c1)
				_v(p10, c0)
				_v(p11, c1)


## A cone tier with a ragged skirt, for conifers.
func skirt(c: Vector3, r: float, height: float, bottom: Color, top: Color, segs: int = 9, key: float = 0.0) -> void:
	var tip := c + Vector3(0, height, 0)
	for i in segs:
		var a0 := TAU * float(i) / float(segs)
		var a1 := TAU * float(i + 1) / float(segs)
		var am := (a0 + a1) * 0.5
		var r0 := r * (0.82 + 0.3 * sin(float(i) * 2.4 + key))
		var r1 := r * (0.82 + 0.3 * sin(float(i + 1) * 2.4 + key))
		var p0 := c + Vector3(cos(a0) * r0, -0.05 * sin(float(i) * 3.1 + key), sin(a0) * r0)
		var p1 := c + Vector3(cos(a1) * r1, -0.05 * sin(float(i + 1) * 3.1 + key), sin(a1) * r1)
		var pm := c + Vector3(cos(am) * r * 0.55, 0.04, sin(am) * r * 0.55)
		_v(tip, top)
		_v(p0, bottom)
		_v(pm, bottom.lerp(top, 0.3))
		_v(tip, top)
		_v(pm, bottom.lerp(top, 0.3))
		_v(p1, bottom)
		_v(c, bottom.darkened(0.4))
		_v(pm, bottom.darkened(0.3))
		_v(p0, bottom.darkened(0.3))
		_v(c, bottom.darkened(0.4))
		_v(p1, bottom.darkened(0.3))
		_v(pm, bottom.darkened(0.3))


func build() -> ArrayMesh:
	_st.generate_normals()
	return _st.commit()


# --- Smooth solids, extrusions, lathes and cloth -----------------------------
# These were added later; the functions above are unchanged.

var _group_next: int = 1000


## Shading for what follows: -1 flat faces, 0 or more a smoothing group
## (faces of one group that share corners are shaded round). dome() leaves
## its own group switched on; call shading(-1) after it for crisp boxes.
func shading(group: int) -> void:
	_st.set_smooth_group(group)


func _rest_group() -> void:
	_st.set_smooth_group(0 if _smooth else -1)


func _new_group() -> int:
	_group_next += 1
	return _group_next


## One triangle, wound so that it faces `out`. Degenerate ones are skipped.
func _tri_out(a: Vector3, b: Vector3, c: Vector3, out: Vector3, col: Color) -> void:
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1e-14:
		return
	if n.dot(out) > 0.0:
		tri(a, c, b, col)
	else:
		tri(a, b, c, col)


static func _axes(axis: int) -> Array[Vector3]:
	# Returns [along, u, v] for an axis: 0 x, 1 y, 2 z.
	if axis == 0:
		return [Vector3.RIGHT, Vector3.BACK, Vector3.UP]
	if axis == 2:
		return [Vector3.BACK, Vector3.RIGHT, Vector3.UP]
	return [Vector3.UP, Vector3.RIGHT, Vector3.BACK]


## A solid of revolution. profile holds (radius, height) pairs from one end
## to the other; a radius of 0 closes that end. Each band between two
## profile points is smooth round the axis and meets the next band at a
## crisp edge, so lips, rims and steps catch the light. axis: 0 x, 1 y, 2 z.
## faceted keeps every face flat instead (octagonal concrete and the like);
## turn turns the facets round the axis. soft shades the whole profile as
## one smooth surface (domes, sacks), with no crisp steps.
func lathe(c: Vector3, profile: Array[Vector2], n: int, col: Color, axis: int = 1, edge_col: Color = Color(0, 0, 0, -1), faceted: bool = false, turn: float = 0.0, soft: bool = false) -> void:
	var ax := _axes(axis)
	var along: Vector3 = ax[0]
	var u: Vector3 = ax[1]
	var v: Vector3 = ax[2] if axis != 1 else Vector3.BACK
	var dirs: Array[Vector3] = []
	for i in n:
		var a := TAU * (float(i) + 0.5) / float(n) + turn
		dirs.append(u * cos(a) + v * sin(a))
	var whole := _new_group()
	for j in profile.size() - 1:
		var p0: Vector2 = profile[j]
		var p1: Vector2 = profile[j + 1]
		if p0.is_equal_approx(p1):
			continue
		_st.set_smooth_group(-1 if faceted else (whole if soft else _new_group()))
		var dr := p1.x - p0.x
		var dh := p1.y - p0.y
		var bc := col
		if edge_col.a >= 0.0 and absf(dh) < absf(dr) * 0.2 and minf(p0.x, p1.x) > 0.0:
			bc = edge_col
		for i in n:
			var d0: Vector3 = dirs[i]
			var d1: Vector3 = dirs[(i + 1) % n]
			var a0 := c + along * p0.y + d0 * p0.x
			var b0 := c + along * p0.y + d1 * p0.x
			var a1 := c + along * p1.y + d0 * p1.x
			var b1 := c + along * p1.y + d1 * p1.x
			var mid := (d0 + d1).normalized()
			var out := mid * dh - along * dr
			_tri_out(a0, b0, b1, out, bc)
			_tri_out(a0, b1, a1, out, bc)
	_rest_group()


## A round-sided cylinder with flat, crisp ends (see lathe).
func tube(c: Vector3, r0: float, r1: float, length: float, n: int, col: Color, axis: int = 1) -> void:
	var h := length * 0.5
	lathe(c, [Vector2(0, -h), Vector2(r0, -h), Vector2(r1, h), Vector2(0, h)] as Array[Vector2], n, col, axis)


## A round-sided bar from a to b (see tube).
func pipe(a: Vector3, b: Vector3, r: float, col: Color, n: int = 10, r_end: float = -1.0) -> void:
	var d := b - a
	var length := d.length()
	if length < 0.0001:
		return
	var y := d / length
	var x := y.cross(Vector3.RIGHT if absf(y.x) < 0.9 else Vector3.BACK).normalized()
	var z := x.cross(y)
	var keep := xf
	xf = keep * Transform3D(Basis(x, y, z), (a + b) * 0.5)
	tube(Vector3.ZERO, r, r if r_end < 0.0 else r_end, length, n, col)
	xf = keep


static func _signed_area(poly: Array[Vector2]) -> float:
	var s := 0.0
	for i in poly.size():
		var p: Vector2 = poly[i]
		var q: Vector2 = poly[(i + 1) % poly.size()]
		s += p.x * q.y - q.x * p.y
	return s * 0.5


## Cuts every corner of a polygon by b. Returns the new outline; `cut`
## receives true for each edge that is one of the new corner cuts.
static func bevel_poly(poly: Array[Vector2], b: float, cut: Array[bool] = []) -> Array[Vector2]:
	var out: Array[Vector2] = []
	cut.clear()
	var n := poly.size()
	for i in n:
		var p: Vector2 = poly[i]
		var prev: Vector2 = poly[(i + n - 1) % n]
		var next: Vector2 = poly[(i + 1) % n]
		var bp := minf(b, p.distance_to(prev) * 0.45)
		var bn := minf(b, p.distance_to(next) * 0.45)
		out.append(p + (prev - p).normalized() * bp)
		cut.append(true)
		out.append(p + (next - p).normalized() * bn)
		cut.append(false)
	return out


## Moves every edge of a polygon inwards by d (corners along their bisectors).
static func inset_poly(poly: Array[Vector2], d: float) -> Array[Vector2]:
	var out: Array[Vector2] = []
	var n := poly.size()
	var ccw := _signed_area(poly) > 0.0
	for i in n:
		var p: Vector2 = poly[i]
		var e0: Vector2 = (p - poly[(i + n - 1) % n]).normalized()
		var e1: Vector2 = (poly[(i + 1) % n] - p).normalized()
		var n0 := Vector2(-e0.y, e0.x) if ccw else Vector2(e0.y, -e0.x)
		var n1 := Vector2(-e1.y, e1.x) if ccw else Vector2(e1.y, -e1.x)
		var bis := n0 + n1
		if bis.length_squared() < 1e-8:
			bis = n0
		bis = bis.normalized()
		var k := bis.dot(n0)
		out.append(p + bis * d / maxf(k, 0.25))
	return out


## A straight prism: the outline poly (corners in order) lies across the
## axis and is swept from a0 to a1 along it. Plane coordinates: axis 0 (x)
## takes (z, y), so a side profile becomes a hull; axis 1 (y) takes (x, z),
## a plan; axis 2 (z) takes (x, y), a front profile. bevel cuts the corners
## of the outline and both end rims; the cuts come out a little lighter and
## shinier, like bbox. origin moves the whole thing.
func extrude(poly: Array[Vector2], axis: int, a0: float, a1: float, col: Color, bevel: float = 0.0, origin: Vector3 = Vector3.ZERO) -> void:
	var ax := _axes(axis)
	var along: Vector3 = ax[0]
	var u: Vector3 = ax[1]
	var v: Vector3 = ax[2]
	if axis == 1:
		v = Vector3.BACK
	var lo := minf(a0, a1)
	var hi := maxf(a0, a1)
	var b := minf(bevel, (hi - lo) * 0.3)
	var cut: Array[bool] = []
	var outline: Array[Vector2] = poly
	if b > 0.0005:
		outline = bevel_poly(poly, b, cut)
	else:
		b = 0.0
		for i in poly.size():
			cut.append(false)
	var inner := inset_poly(outline, b) if b > 0.0 else outline
	var ccw := _signed_area(outline) > 0.0
	var ecol := _edge_col(col)
	var n := outline.size()
	var pt := func(p: Vector2, a: float) -> Vector3:
		return origin + u * p.x + v * p.y + along * a
	var keep_rough := rough
	var levels: Array = [[inner, lo], [outline, lo + b], [outline, hi - b], [inner, hi]]
	for i in n:
		var p: Vector2 = outline[i]
		var q: Vector2 = outline[(i + 1) % n]
		var e := (q - p).normalized()
		var n2 := Vector2(e.y, -e.x) if ccw else Vector2(-e.y, e.x)
		var side := u * n2.x + v * n2.y
		var is_cut: bool = cut[i] if i < cut.size() else false
		rough = maxf(keep_rough - 0.18, 0.08) if is_cut else keep_rough
		var c_side := ecol if is_cut else col
		# The long face.
		var a := pt.call(p, lo + b) as Vector3
		var bb := pt.call(q, lo + b) as Vector3
		var cc := pt.call(q, hi - b) as Vector3
		var dd := pt.call(p, hi - b) as Vector3
		_tri_out(a, bb, cc, side, c_side)
		_tri_out(a, cc, dd, side, c_side)
		if b > 0.0:
			rough = maxf(keep_rough - 0.18, 0.08)
			var pi_: Vector2 = inner[i]
			var qi: Vector2 = inner[(i + 1) % n]
			for end: int in [0, 1]:
				var a_in: float = lo if end == 0 else hi
				var a_out: float = lo + b if end == 0 else hi - b
				var sgn := -1.0 if end == 0 else 1.0
				var o := side + along * sgn
				var p0 := pt.call(pi_, a_in) as Vector3
				var q0 := pt.call(qi, a_in) as Vector3
				var p1 := pt.call(p, a_out) as Vector3
				var q1 := pt.call(q, a_out) as Vector3
				_tri_out(p0, q0, q1, o, ecol)
				_tri_out(p0, q1, p1, o, ecol)
	rough = keep_rough
	# End caps.
	var packed := PackedVector2Array(inner)
	var idx := Geometry2D.triangulate_polygon(packed)
	if idx.is_empty():
		idx = PackedInt32Array()
		for i in range(1, n - 1):
			idx.append_array([0, i, i + 1])
	for end: int in [0, 1]:
		var a_end: float = lo if end == 0 else hi
		var o := along * (-1.0 if end == 0 else 1.0)
		for t in range(0, idx.size(), 3):
			_tri_out(pt.call(inner[idx[t]], a_end), pt.call(inner[idx[t + 1]], a_end), pt.call(inner[idx[t + 2]], a_end), o, col)
	levels.clear()


## A sheet of cloth or netting: a grid spanned by du and dv from origin,
## pushed in and out along its normal by amp in soft folds. Shaded round.
## Both sides are drawn when two_sided is set.
func cloth(origin: Vector3, du: Vector3, dv: Vector3, nu: int, nv: int, col: Color, amp: float, freq: float = 3.0, key: float = 0.0, two_sided: bool = true, droop: float = 0.0) -> void:
	var nrm := du.cross(dv).normalized()
	var pts: Array = []
	for j in nv + 1:
		var row: Array[Vector3] = []
		for i in nu + 1:
			var s := float(i) / float(nu)
			var t := float(j) / float(nv)
			var w := sin(s * freq * 3.1 + key) * 0.6 + sin(t * freq * 2.3 + s * 1.7 + key * 1.9) * 0.4
			var sag := -droop * sin(s * PI) * sin(t * PI)
			row.append(origin + du * s + dv * t + nrm * (amp * w) + Vector3.UP * sag)
		pts.append(row)
	var g := _new_group()
	for side in (2 if two_sided else 1):
		_st.set_smooth_group(g + side * 50000)
		var o := nrm if side == 0 else -nrm
		for j in nv:
			for i in nu:
				var p00: Vector3 = pts[j][i]
				var p10: Vector3 = pts[j][i + 1]
				var p01: Vector3 = pts[j + 1][i]
				var p11: Vector3 = pts[j + 1][i + 1]
				_tri_out(p00, p10, p11, o, col)
				_tri_out(p00, p11, p01, o, col)
	_rest_group()


## A flat outline lying on a surface, raised by thick: emblems and markings.
## poly is in the plane of du (x) and dv (y); centre c; the face looks along up.
func emblem(c: Vector3, poly: Array[Vector2], du: Vector3, dv: Vector3, thick: float, col: Color) -> void:
	var nrm := du.cross(dv).normalized()
	var top: Array[Vector3] = []
	var bot: Array[Vector3] = []
	for p in poly:
		top.append(c + du * p.x + dv * p.y + nrm * thick)
		bot.append(c + du * p.x + dv * p.y)
	var idx := Geometry2D.triangulate_polygon(PackedVector2Array(poly))
	for t in range(0, idx.size(), 3):
		_tri_out(top[idx[t]], top[idx[t + 1]], top[idx[t + 2]], nrm, col)
	for i in poly.size():
		var j := (i + 1) % poly.size()
		var mid := (top[i] + top[j]) * 0.5
		var centre := c + nrm * thick
		_tri_out(bot[i], bot[j], top[j], mid - centre, col)
		_tri_out(bot[i], top[j], top[i], mid - centre, col)


## Outline of an n-pointed star of outer radius r and inner radius ri.
static func star_poly(points: int, r: float, ri: float, turn: float = 0.0) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for i in points * 2:
		var a := turn + PI * 0.5 + PI * float(i) / float(points)
		var rr := r if i % 2 == 0 else ri
		out.append(Vector2(cos(a), sin(a)) * rr)
	return out


## Outline of a rectangle w by h centred on the origin.
static func rect_poly(w: float, h: float) -> Array[Vector2]:
	return [Vector2(-w * 0.5, -h * 0.5), Vector2(w * 0.5, -h * 0.5), Vector2(w * 0.5, h * 0.5), Vector2(-w * 0.5, h * 0.5)]
