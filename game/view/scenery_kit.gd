class_name SceneryKit
extends RefCounted
## Trees, bushes, ferns, grass, reeds, rocks and ruins, built in code.
##
## Foliage is made the way modern games make it: cards carrying a picture of
## a clump of leaves with see-through gaps, gathered into clusters around a
## dark core at the ends of real limbs, with normals that point away from
## both the cluster and the whole crown so every cluster shades as a soft
## mass and the tree as one. The leaf pictures are drawn here too, into one
## shared atlas:
##   top left      a clump of broad leaves
##   top right     a fir branch, stem along +u
##   bottom left   a denser, smaller-leaved clump
##   bottom right  a fern frond, stem along +u
## Vertex colour alpha tells prop.gdshader what a surface is: 0 leaf card,
## 0.5 leafy core, 1 solid (bark, stone, masonry).
##
## Grass and reeds are real blades (see grass.gdshader). Rocks are spheres
## cut by a few planes that share one tilt, so an outcrop has flat fracture
## faces running the same way, like bedded stone. Ruins are house shells
## built course by course: walls broken off at stepped heights, window rows,
## a collapsed floor, and the masonry heaped where the walls came down.

const CELL := 256
const SIZE := 512
const TREES: Array[String] = ["conifer", "conifer_b", "broadleaf", "broadleaf_b", "broadleaf_c"]
const KEYS: Array[String] = ["conifer", "conifer_b", "broadleaf", "broadleaf_b", "broadleaf_c", "bush", "fern", "tuft", "tuft_b",
	"tuft_tall", "reed", "rock", "rock_b", "boulder", "stone", "ruin", "ruin_b", "ruin_c", "ruin_long", "debris", "log", "garden_wall", "car"]
const BLADES: Array[String] = ["tuft", "tuft_b", "tuft_tall", "reed"]

static var _atlas: ImageTexture
static var _meshes: Dictionary = {}
static var _material: ShaderMaterial
static var _ico: Dictionary = {}


static func atlas() -> ImageTexture:
	if _atlas == null:
		_atlas = _draw_atlas()
	return _atlas


## Material for looking at a prop on its own (the preview table). The
## battlefield overrides it with one that also knows the fog of war.
static func material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = load("res://view/shaders/prop.gdshader")
		_material.set_shader_parameter("atlas", atlas())
	return _material


static func has(key: String) -> bool:
	return key in KEYS


static func mesh(key: String) -> ArrayMesh:
	if _meshes.has(key):
		return _meshes[key]
	var full := Stage.is_high()
	var m: ArrayMesh
	if key in ["rock", "rock_b", "boulder", "stone", "ruin", "ruin_b", "ruin_c", "ruin_long", "debris", "garden_wall", "car"]:
		m = _solid(key, full)
	else:
		var b := Build.new()
		match key:
			# Three kinds of broadleaf, each its own green: a mid green,
			# a darker blue-green and a lighter yellow-green.
			"broadleaf": _broadleaf(b, 11, full, 1.0, 4, _lin(0.34, 0.45, 0.22, 0.0))
			"broadleaf_b": _broadleaf(b, 29, full, 1.2, 5, _lin(0.27, 0.39, 0.22, 0.0))
			"broadleaf_c": _broadleaf(b, 47, full, 0.88, 3, _lin(0.42, 0.5, 0.24, 0.0))
			"log": _log(b, 61)
			"conifer": _conifer(b, 5, full, 1.0, 1.0)
			"conifer_b": _conifer(b, 17, full, 0.82, 1.12)
			"bush": _bush(b, 3, full)
			"fern": _fern(b, 9)
			"tuft": _tuft(b, 31, 11, 0.13, 0.055, 0.013, 2)
			"tuft_b": _tuft(b, 37, 9, 0.09, 0.05, 0.014, 2)
			"tuft_tall": _tuft(b, 41, 15, 0.21, 0.08, 0.013, 3)
			"reed": _tuft(b, 43, 7, 0.42, 0.07, 0.013, 4)
		m = b.commit()
	if key not in BLADES:
		m.surface_set_material(0, material())
	_meshes[key] = m
	return m


# --- Mesh building -----------------------------------------------------------

class Build:
	var verts: PackedVector3Array = []
	var normals: PackedVector3Array = []
	var colors: PackedColorArray = []
	var uvs: PackedVector2Array = []

	func vert(p: Vector3, n: Vector3, c: Color, uv: Vector2) -> void:
		verts.append(p)
		normals.append(n)
		colors.append(c)
		uvs.append(uv)

	func quad(p: Array[Vector3], n: Array[Vector3], c: Array[Color], uv: Rect2) -> void:
		var t: Array[Vector2] = [uv.position, Vector2(uv.end.x, uv.position.y), uv.end, Vector2(uv.position.x, uv.end.y)]
		for i: int in [0, 1, 2, 0, 2, 3]:
			vert(p[i], n[i], c[i], t[i])

	func tri(a: Vector3, b: Vector3, c: Vector3, n: Vector3, col: Color) -> void:
		vert(a, n, col, Vector2.ZERO)
		vert(b, n, col, Vector2.ZERO)
		vert(c, n, col, Vector2.ZERO)

	func commit() -> ArrayMesh:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		return m


static func _lin(r: float, g: float, b: float, a: float) -> Color:
	return Color(Color(r, g, b).srgb_to_linear(), a)


## A round tapering limb from a to b.
static func _limb(b: Build, from: Vector3, to: Vector3, r0: float, r1: float, sides: int, col: Color) -> void:
	var axis := (to - from).normalized()
	var u := axis.cross(Vector3.RIGHT if absf(axis.x) < 0.9 else Vector3.BACK).normalized()
	var v := u.cross(axis)
	var dark := Color(col.r * 0.6, col.g * 0.6, col.b * 0.6, col.a)
	for i in sides:
		var a0 := TAU * float(i) / float(sides)
		var a1 := TAU * float(i + 1) / float(sides)
		var d0 := u * cos(a0) + v * sin(a0)
		var d1 := u * cos(a1) + v * sin(a1)
		var p: Array[Vector3] = [to + d0 * r1, to + d1 * r1, from + d1 * r0, from + d0 * r0]
		var n: Array[Vector3] = [d0, d1, d1, d0]
		var c: Array[Color] = [col, col, dark, dark]
		b.quad(p, n, c, Rect2(0, 0, 0, 0))


## A lumpy ball of dark foliage that fills a cluster behind its leaf cards.
static func _core(b: Build, c: Vector3, r: Vector3, col: Color, segs: int, rings: int, key: float) -> void:
	var pts: Array = []
	var nrm: Array = []
	for j in rings + 1:
		var t := -PI * 0.5 + PI * float(j) / float(rings)
		var row: Array[Vector3] = []
		var nrow: Array[Vector3] = []
		for i in segs + 1:
			var a := TAU * float(i % segs) / float(segs)
			var d := Vector3(cos(a) * cos(t), sin(t), sin(a) * cos(t))
			var k := 1.0 + 0.16 * sin(d.x * 5.3 + key) * cos(d.y * 4.1 + key * 1.7) * sin(d.z * 4.7 - key)
			row.append(c + d * r * k)
			nrow.append((d + Vector3.UP * 0.3).normalized())
		pts.append(row)
		nrm.append(nrow)
	for j in rings:
		var c0 := Color(col.r, col.g, col.b, col.a) * (0.7 + 0.3 * float(j) / float(rings))
		var c1 := Color(col.r, col.g, col.b, col.a) * (0.7 + 0.3 * float(j + 1) / float(rings))
		c0.a = col.a
		c1.a = col.a
		for i in segs:
			var p: Array[Vector3] = [pts[j + 1][i], pts[j + 1][i + 1], pts[j][i + 1], pts[j][i]]
			var n: Array[Vector3] = [nrm[j + 1][i], nrm[j + 1][i + 1], nrm[j][i + 1], nrm[j][i]]
			var cc: Array[Color] = [c1, c1, c0, c0]
			b.quad(p, n, cc, Rect2(0.02, 0.52, 0.46, 0.46))


## Leaf cards scattered over the surface of an ellipsoid. Their normals lean
## away from the cluster and from the whole crown; shade runs from the
## bottom of the crown (low_y) to its top (high_y).
static func _leaf_shell(b: Build, rng: RandomNumberGenerator, c: Vector3, r: Vector3, count: int, card: float, col: Color,
		crown: Vector3, low_y: float, high_y: float, uv: Rect2) -> void:
	for k in count:
		var d := Vector3(rng.randfn(), rng.randfn() * 0.8 + 0.4, rng.randfn()).normalized()
		if d.y < -0.35:
			d.y = -d.y * 0.6
			d = d.normalized()
		var mid := c + d * r * rng.randf_range(0.74, 0.98)
		var face := (d + Vector3(rng.randf_range(-0.5, 0.5), rng.randf_range(-0.1, 0.7), rng.randf_range(-0.5, 0.5))).normalized()
		var u := face.cross(Vector3.UP if absf(face.y) < 0.9 else Vector3.RIGHT).normalized()
		var v := face.cross(u)
		var roll := rng.randf() * TAU
		var size := card * rng.randf_range(0.42, 0.6)
		var uu := (u * cos(roll) + v * sin(roll)) * size
		var vv := (v * cos(roll) - u * sin(roll)) * size
		var p: Array[Vector3] = [mid - uu - vv, mid + uu - vv, mid + uu + vv, mid - uu + vv]
		var n: Array[Vector3] = []
		var cc: Array[Color] = []
		var vary := rng.randf_range(0.88, 1.08)
		var warm := rng.randf_range(-0.05, 0.05)
		for q in p:
			n.append(((q - crown).normalized() * 0.55 + (q - c).normalized() * 0.45 + Vector3.UP * 0.35).normalized())
			var shade := lerpf(0.74, 1.06, clampf((q.y - low_y) / maxf(high_y - low_y, 0.01), 0.0, 1.0)) * vary
			cc.append(Color(col.r * shade * (1.0 + warm), col.g * shade, col.b * shade * (1.0 - warm), 0.0))
		b.quad(p, n, cc, uv)


# --- Trees -------------------------------------------------------------------

## A broadleaf tree: a trunk that forks, `limbs` limbs reaching up and out,
## and a cluster of foliage at the end of each and one on top. The clusters
## differ in size and leave gaps between them, and the crown sits high
## enough that the trunk shows beneath it.
static func _broadleaf(b: Build, tree_seed: int, full: bool, tall: float, limbs: int, leaf: Color) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = tree_seed
	var bark := _lin(0.26, 0.22, 0.18, 1.0)
	var core := Color(leaf.r * 0.5, leaf.g * 0.52, leaf.b * 0.48, 0.5)
	var fork := 0.27 * tall
	var top := 0.5 * tall
	var lean := Vector3(rng.randf_range(-0.04, 0.04), 0.0, rng.randf_range(-0.04, 0.04))
	_limb(b, Vector3(0, -0.04, 0), Vector3(0, fork, 0) + lean * 0.5, 0.05, 0.036, 7, bark)
	_limb(b, Vector3(0, fork, 0) + lean * 0.5, Vector3(0, top, 0) + lean, 0.036, 0.018, 6, bark)
	var clusters: Array = [[Vector3(rng.randf_range(-0.03, 0.03), top + 0.15 * tall, rng.randf_range(-0.03, 0.03)) + lean, 0.19 * tall]]
	var spin := rng.randf() * TAU
	for k in limbs:
		var a := spin + TAU * (float(k) + rng.randf_range(-0.22, 0.22)) / float(limbs)
		var out := rng.randf_range(0.17, 0.25) * tall
		var r := rng.randf_range(0.12, 0.18) * tall
		var h := lerpf(fork + 0.12 * tall, top + 0.06 * tall, rng.randf())
		var cc := Vector3(cos(a) * out, h + r * 0.4, sin(a) * out) + lean
		clusters.append([cc, r])
		var from := Vector3(0, lerpf(fork, top, rng.randf_range(0.0, 0.5)), 0) + lean * 0.6
		_limb(b, from, cc - Vector3(0, r * 0.35, 0), 0.02, 0.009, 4, bark)
	var crown := Vector3(0, top + 0.02 * tall, 0) + lean
	var low := fork + 0.05 * tall
	var high := top + 0.36 * tall
	for i in clusters.size():
		var c: Vector3 = clusters[i][0]
		var r: float = clusters[i][1]
		_core(b, c, Vector3(r, r * 0.78, r) * 0.58, core * Color(0.8, 0.8, 0.8, 1.0), 7 if full else 5, 4 if full else 3, float(i) * 2.3)
		var n := int(r * (175.0 if full else 80.0))
		var uv := Rect2(0.0, 0.0, 0.5, 0.5) if (i + tree_seed) % 3 != 0 else Rect2(0.0, 0.5, 0.5, 0.5)
		_leaf_shell(b, rng, c, Vector3(r, r * 0.8, r), n, r * (0.78 if full else 1.0), leaf, crown, low, high, uv)


static func _bush(b: Build, tree_seed: int, full: bool) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = tree_seed
	var leaf := _lin(0.33, 0.43, 0.2, 0.0)
	var core := _lin(0.13, 0.19, 0.08, 0.5)
	var crown := Vector3(0, 0.02, 0)
	for lobe: Array in [[Vector3(0, 0.07, 0), Vector3(0.16, 0.12, 0.15)], [Vector3(0.13, 0.05, 0.06), Vector3(0.11, 0.085, 0.1)], [Vector3(-0.08, 0.04, 0.1), Vector3(0.09, 0.07, 0.09)]]:
		var lc: Vector3 = lobe[0]
		var lr: Vector3 = lobe[1]
		_core(b, lc, lr * 0.74, core, 6, 3, lr.x * 9.0)
		_leaf_shell(b, rng, lc, lr, 9 if full else 5, lr.x * 1.3, leaf, crown, 0.0, 0.2, Rect2(0.0, 0.5, 0.5, 0.5))


## A conifer: a tapering leader with many short tiers of drooping branches,
## each branch a card bent down at its middle, staggered from tier to tier.
static func _conifer(b: Build, tree_seed: int, full: bool, height: float, wide: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = tree_seed
	var bark := _lin(0.22, 0.17, 0.13, 1.0)
	var leaf := _lin(0.25, 0.35, 0.22, 0.0)
	var core := _lin(0.1, 0.15, 0.09, 0.5)
	var h := 1.05 * height
	_limb(b, Vector3(0, -0.04, 0), Vector3(0, h * 0.96, 0), 0.042, 0.006, 6, bark)
	# A dark cone inside so the tree is never see-through.
	for i in 6:
		var a0 := TAU * float(i) / 6.0
		var a1 := TAU * float(i + 1) / 6.0
		var d0 := Vector3(cos(a0), 0, sin(a0))
		var d1 := Vector3(cos(a1), 0, sin(a1))
		var tip := Vector3(0, h * 0.95, 0)
		var foot := Vector3(0, h * 0.2, 0)
		var p: Array[Vector3] = [tip, tip, foot + d1 * 0.14 * wide, foot + d0 * 0.14 * wide]
		var n: Array[Vector3] = [(d0 + Vector3.UP * 0.4).normalized(), (d1 + Vector3.UP * 0.4).normalized(), (d1 + Vector3.UP * 0.2).normalized(), (d0 + Vector3.UP * 0.2).normalized()]
		var c: Array[Color] = [core, core, core * 0.7, core * 0.7]
		c[2].a = 0.5
		c[3].a = 0.5
		b.quad(p, n, c, Rect2(0, 0, 0, 0))
	var tiers := 14 if full else 7
	var uv_in := Rect2(0.5, 0.0, 0.25, 0.5)
	var uv_out := Rect2(0.75, 0.0, 0.25, 0.5)
	var spin := rng.randf() * TAU
	for t in tiers:
		var f := float(t) / float(tiers - 1)
		var y := lerpf(0.2, 0.9, f) * h + rng.randf_range(-0.02, 0.02)
		var reach := (0.28 * pow(1.0 - f, 0.85) + 0.05) * wide * (0.82 + 0.18 * smoothstep(0.0, 0.25, f))
		var count := (9 if f < 0.5 else 7) if full else (6 if f < 0.5 else 5)
		spin += 0.9 + rng.randf() * 0.6
		for k in count:
			var a := spin + TAU * (float(k) + rng.randf_range(-0.28, 0.28)) / float(count)
			if full and rng.randf() < 0.14:
				continue
			var d := Vector3(cos(a), 0, sin(a))
			var side := Vector3(-d.z, 0, d.x)
			var len_k := reach * rng.randf_range(0.65, 1.12)
			var p0 := Vector3(0, y, 0) + d * 0.015
			var droop := rng.randf_range(0.25, 0.45)
			var knee := p0 + d * len_k * 0.5 + Vector3.DOWN * len_k * droop * 0.25
			var tip := p0 + d * len_k + Vector3.DOWN * len_k * droop
			var wid := len_k * rng.randf_range(0.24, 0.32)
			var nn := (Vector3.UP * 0.8 + d * 0.6).normalized()
			var n: Array[Vector3] = [nn, nn, nn, nn]
			var shade := lerpf(0.76, 1.06, f) * rng.randf_range(0.9, 1.08)
			var inner := Color(leaf.r * shade * 0.72, leaf.g * shade * 0.72, leaf.b * shade * 0.72, 0.0)
			var middle := Color(leaf.r * shade * 0.9, leaf.g * shade * 0.9, leaf.b * shade * 0.9, 0.0)
			var outer := Color(leaf.r * shade, leaf.g * shade, leaf.b * shade, 0.0)
			var lift := Vector3.UP * rng.randf_range(-0.015, 0.015)
			var p_in: Array[Vector3] = [p0 - side * wid * 0.7 + lift, knee - side * wid, knee + side * wid, p0 + side * wid * 0.7 - lift]
			var c_in: Array[Color] = [inner, middle, middle, inner]
			b.quad(p_in, n, c_in, uv_in)
			var p_out: Array[Vector3] = [knee - side * wid, tip - side * wid * 0.55, tip + side * wid * 0.55, knee + side * wid]
			var c_out: Array[Color] = [middle, outer, outer, middle]
			b.quad(p_out, n, c_out, uv_out)
	# The leader at the very top.
	for k in 3:
		var a := PI * float(k) / 3.0
		var side := Vector3(cos(a), 0, sin(a)) * 0.05 * wide
		var p0 := Vector3(0, h * 0.84, 0)
		var tip := Vector3(0, h * 1.08, 0)
		var p: Array[Vector3] = [p0 - side, tip - side * 0.3, tip + side * 0.3, p0 + side]
		var nn := (Vector3.UP + Vector3(-sin(a), 0, cos(a)) * 0.3).normalized()
		var n: Array[Vector3] = [nn, nn, nn, nn]
		var col := Color(leaf.r * 1.05, leaf.g * 1.05, leaf.b * 1.05, 0.0)
		var c: Array[Color] = [col, col, col, col]
		b.quad(p, n, c, Rect2(0.5, 0.0, 0.5, 0.5))


## Fronds arching out from a crown low on the forest floor.
static func _fern(b: Build, tree_seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = tree_seed
	var leaf := _lin(0.36, 0.46, 0.2, 0.0)
	var fronds := 7
	for k in fronds:
		var a := TAU * (float(k) + rng.randf_range(-0.2, 0.2)) / float(fronds)
		var d := Vector3(cos(a), 0, sin(a))
		var side := Vector3(-d.z, 0, d.x)
		var length := rng.randf_range(0.17, 0.25)
		var wid := length * 0.22
		var p0 := d * 0.01
		var knee := d * length * 0.5 + Vector3.UP * length * 0.32
		var tip := d * length + Vector3.UP * length * 0.12
		var nn := (Vector3.UP + d * 0.3).normalized()
		var n: Array[Vector3] = [nn, nn, nn, nn]
		var shade := rng.randf_range(0.85, 1.08)
		var c0 := Color(leaf.r * shade * 0.7, leaf.g * shade * 0.7, leaf.b * shade * 0.7, 0.0)
		var c1 := Color(leaf.r * shade, leaf.g * shade, leaf.b * shade, 0.0)
		var p_in: Array[Vector3] = [p0 - side * wid * 0.4, knee - side * wid, knee + side * wid, p0 + side * wid * 0.4]
		var c_in: Array[Color] = [c0, c1, c1, c0]
		b.quad(p_in, n, c_in, Rect2(0.5, 0.5, 0.25, 0.5))
		var p_out: Array[Vector3] = [knee - side * wid, tip - side * wid * 0.3, tip + side * wid * 0.3, knee + side * wid]
		var c_out: Array[Color] = [c1, c1, c1, c1]
		b.quad(p_out, n, c_out, Rect2(0.75, 0.5, 0.25, 0.5))


## A fallen trunk on the forest floor with a few snapped branches.
static func _log(b: Build, tree_seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = tree_seed
	var bark := _lin(0.24, 0.2, 0.16, 1.0)
	var end := _lin(0.42, 0.34, 0.24, 1.0)
	_limb(b, Vector3(-0.26, 0.03, 0), Vector3(0.26, 0.025, 0.02), 0.035, 0.026, 7, bark)
	_limb(b, Vector3(-0.27, 0.03, 0), Vector3(-0.255, 0.03, 0), 0.034, 0.034, 7, end)
	for k in 3:
		var x := rng.randf_range(-0.15, 0.2)
		var dir := Vector3(rng.randf_range(-0.3, 0.3), rng.randf_range(0.1, 0.5), 1.0 if k % 2 == 0 else -1.0).normalized()
		_limb(b, Vector3(x, 0.035, 0), Vector3(x, 0.035, 0) + dir * rng.randf_range(0.06, 0.12), 0.012, 0.005, 4, bark)


# --- Grass ---------------------------------------------------------------------

## A clump of blades fanning from one root, each a tapered strip of `segs`
## pieces that bends over more and more towards its tip. Colour red is
## height up the blade (0 root, 1 tip), green a shade per blade.
static func _tuft(b: Build, tree_seed: int, blades: int, height: float, spread: float, width: float, segs: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = tree_seed
	for k in blades:
		var a := TAU * (float(k) + rng.randf_range(-0.35, 0.35)) / float(blades)
		var out := Vector3(cos(a), 0, sin(a))
		var h := height * rng.randf_range(0.5, 1.0)
		var reach := spread * rng.randf_range(0.3, 1.0) * (0.6 + 0.4 * h / height)
		var root := out * rng.randf_range(0.0, 0.018)
		var twist := rng.randf_range(-0.5, 0.5)
		var face := Vector3(-out.z, 0, out.x).rotated(Vector3.UP, twist)
		var w := width * rng.randf_range(0.75, 1.25)
		var shade := rng.randf()
		var pts: Array[Vector3] = []
		for s in segs + 1:
			var t := float(s) / float(segs)
			pts.append(root + out * reach * t * t + Vector3.UP * h * (t - 0.22 * t * t * reach / maxf(spread, 0.001)))
		var nrm := (Vector3.UP * 0.75 + out * 0.35).normalized()
		var n: Array[Vector3] = [nrm, nrm, nrm, nrm]
		for s in segs:
			var t0 := float(s) / float(segs)
			var t1 := float(s + 1) / float(segs)
			var w0 := w * (1.0 - t0 * 0.8)
			var w1 := w * (1.0 - t1 * 0.8) if s < segs - 1 else 0.0
			var p: Array[Vector3] = [pts[s] - face * w0, pts[s] + face * w0, pts[s + 1] + face * w1, pts[s + 1] - face * w1]
			var c: Array[Color] = [Color(t0, shade, 0, 1), Color(t0, shade, 0, 1), Color(t1, shade, 0, 1), Color(t1, shade, 0, 1)]
			b.quad(p, n, c, Rect2(0, 0, 0, 0))


# --- Rocks ---------------------------------------------------------------------

static func _ico_sphere(level: int) -> Array:
	if _ico.has(level):
		return _ico[level]
	var t := (1.0 + sqrt(5.0)) / 2.0
	var verts: Array[Vector3] = [Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0), Vector3(0, -1, t), Vector3(0, 1, t),
		Vector3(0, -1, -t), Vector3(0, 1, -t), Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1)]
	for i in verts.size():
		verts[i] = verts[i].normalized()
	var faces: Array[Vector3i] = [Vector3i(0, 11, 5), Vector3i(0, 5, 1), Vector3i(0, 1, 7), Vector3i(0, 7, 10), Vector3i(0, 10, 11),
		Vector3i(1, 5, 9), Vector3i(5, 11, 4), Vector3i(11, 10, 2), Vector3i(10, 7, 6), Vector3i(7, 1, 8), Vector3i(3, 9, 4), Vector3i(3, 4, 2),
		Vector3i(3, 2, 6), Vector3i(3, 6, 8), Vector3i(3, 8, 9), Vector3i(4, 9, 5), Vector3i(2, 4, 11), Vector3i(6, 2, 10), Vector3i(8, 6, 7), Vector3i(9, 8, 1)]
	for l in level:
		var mids := {}
		var nf: Array[Vector3i] = []
		for f in faces:
			var a := _mid(verts, mids, f.x, f.y)
			var bb := _mid(verts, mids, f.y, f.z)
			var c := _mid(verts, mids, f.z, f.x)
			nf.append(Vector3i(f.x, a, c))
			nf.append(Vector3i(f.y, bb, a))
			nf.append(Vector3i(f.z, c, bb))
			nf.append(Vector3i(a, bb, c))
		faces = nf
	_ico[level] = [verts, faces]
	return _ico[level]


static func _mid(verts: Array[Vector3], mids: Dictionary, a: int, b: int) -> int:
	var key := mini(a, b) * 100000 + maxi(a, b)
	if mids.has(key):
		return mids[key]
	verts.append(((verts[a] + verts[b]) * 0.5).normalized())
	mids[key] = verts.size() - 1
	return verts.size() - 1


## One stone: an ellipsoid cut by planes ([normal, distance from c]),
## flat-shaded so the cuts read as fracture faces.
static func _chunk(b: Build, c: Vector3, r: Vector3, planes: Array, col: Color, level: int, key: float) -> void:
	var ico: Array = _ico_sphere(level)
	var dirs: Array[Vector3] = ico[0]
	var faces: Array[Vector3i] = ico[1]
	var pts: Array[Vector3] = []
	for d in dirs:
		var e := Vector3(d.x / r.x, d.y / r.y, d.z / r.z)
		var rad := 1.0 / e.length()
		for pl: Array in planes:
			var pn: Vector3 = pl[0]
			var k := d.dot(pn)
			if k > 0.02:
				rad = minf(rad, float(pl[1]) / k)
		rad *= 1.0 + 0.06 * sin(d.x * 5.1 + key) * sin(d.y * 4.3 - key) * sin(d.z * 4.7 + key * 0.5) + 0.03 * sin(d.x * 13.0 - key) * sin(d.z * 11.0 + key)
		pts.append(c + d * rad)
	for f in faces:
		var p0 := pts[f.x]
		var p1 := pts[f.y]
		var p2 := pts[f.z]
		var n := (p1 - p0).cross(p2 - p0)
		if n.length_squared() < 1e-12:
			continue
		n = n.normalized()
		if n.dot((p0 + p1 + p2) / 3.0 - c) < 0.0:
			n = -n
		b.tri(p0, p1, p2, n, col)


## A plate of bedded rock: a ragged outline at its foot, a smaller one at
## the top (offset and tilted by `tilt`), a waist between them so the sides
## break in two, all flat-shaded.
static func _plate(b: Build, rng: RandomNumberGenerator, c: Vector3, radius: float, height: float, tilt: Vector3, col: Color) -> void:
	var sides := rng.randi_range(7, 9)
	var rings: Array = [[], [], []]
	var spin := rng.randf() * TAU
	var shift := Vector3(rng.randf_range(-0.04, 0.04), 0, rng.randf_range(-0.04, 0.04))
	for k in sides:
		var a := spin + TAU * (float(k) + rng.randf_range(-0.3, 0.3)) / float(sides)
		var d := Vector3(cos(a), 0, sin(a))
		var rr := radius * rng.randf_range(0.7, 1.12)
		var foot := c + d * rr
		var waist := c + d * rr * rng.randf_range(0.88, 1.0) + Vector3.UP * height * rng.randf_range(0.4, 0.6)
		var top := c + shift + d * rr * rng.randf_range(0.72, 0.88) + Vector3.UP * height
		top.y += (d * rr).dot(tilt)
		rings[0].append(foot)
		rings[1].append(waist)
		rings[2].append(top)
	var mid := c + shift + Vector3.UP * height
	for k in sides:
		var k2 := (k + 1) % sides
		for r in 2:
			var p0: Vector3 = rings[r][k]
			var p1: Vector3 = rings[r][k2]
			var p2: Vector3 = rings[r + 1][k2]
			var p3: Vector3 = rings[r + 1][k]
			_flat(b, p0, p1, p2, c + Vector3.UP * height * 0.5, col)
			_flat(b, p0, p2, p3, c + Vector3.UP * height * 0.5, col)
		_flat(b, rings[2][k], rings[2][k2], mid, mid - Vector3.UP, col)


static func _flat(b: Build, p0: Vector3, p1: Vector3, p2: Vector3, inside: Vector3, col: Color) -> void:
	var n := (p1 - p0).cross(p2 - p0)
	if n.length_squared() < 1e-12:
		return
	n = n.normalized()
	if n.dot((p0 + p1 + p2) / 3.0 - inside) < 0.0:
		n = -n
	b.tri(p0, p1, p2, n, col)


## Cutting planes for a stone of radius r: a top bedding plane tilted by
## `tilt`, and several near-vertical joints at the same strike.
static func _cuts(rng: RandomNumberGenerator, r: Vector3, tilt: Vector3, strike: float) -> Array:
	var planes: Array = [[(Vector3.UP + tilt).normalized(), r.y * rng.randf_range(0.5, 0.66)], [Vector3.DOWN, r.y * 0.9]]
	var reach := maxf(r.x, r.z)
	for k in 6:
		var a := strike + TAU * float(k) / 6.0 + rng.randf_range(-0.3, 0.3)
		var n := Vector3(cos(a), rng.randf_range(-0.15, 0.7), sin(a)).normalized()
		planes.append([n, reach * rng.randf_range(0.56, 0.78)])
	return planes


static func _rocks(b: Build, key: String, full: bool) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = {"rock": 3, "rock_b": 5, "boulder": 7, "stone": 11}[key]
	var lv := 2 if full else 1
	var tilt := Vector3(0.16, 0, 0.07)
	var strike := 0.4
	var grey := _lin(0.36, 0.36, 0.37, 1.0)
	match key:
		"rock", "rock_b":
			# Bedded stone: plates stacked one on another, each a ragged
			# outline with steep broken sides and a top tilted along the
			# bedding, the lowest sunk into the ground; loose blocks and
			# fragments lie at the foot.
			var plates: Array = [[Vector3(0.0, -0.1, 0.0), 0.56, 0.26], [Vector3(0.07, 0.13, -0.05), 0.42, 0.2], [Vector3(-0.06, 0.3, 0.06), 0.26, 0.15]]
			if key == "rock_b":
				plates = [[Vector3(0.02, -0.1, 0.0), 0.5, 0.3], [Vector3(-0.1, 0.17, 0.04), 0.36, 0.24]]
				tilt = Vector3(-0.12, 0, 0.16)
			for i in plates.size():
				var c: Vector3 = plates[i][0]
				var tone := rng.randf_range(0.92, 1.06) * (1.0 + 0.05 * float(i))
				_plate(b, rng, c, plates[i][1], plates[i][2], tilt, Color(grey.r * tone, grey.g * tone, grey.b * tone, 1.0))
			if key == "rock_b":
				var r := Vector3(0.14, 0.3, 0.12)
				_chunk(b, Vector3(0.32, 0.05, 0.18), r, _cuts(rng, r, tilt, strike), grey, lv, 2.2)
			for k in 5:
				var a := rng.randf() * TAU
				var c := Vector3(cos(a) * rng.randf_range(0.45, 0.62), -0.01, sin(a) * rng.randf_range(0.45, 0.62))
				var r := Vector3(rng.randf_range(0.05, 0.11), rng.randf_range(0.04, 0.07), rng.randf_range(0.05, 0.1))
				_chunk(b, c, r, _cuts(rng, r, tilt, strike + a), Color(grey.r * 0.95, grey.g * 0.95, grey.b * 0.95, 1.0), 1, float(k) * 5.7)
		"boulder":
			var r := Vector3(0.3, 0.26, 0.25)
			_chunk(b, Vector3(0, 0.05, 0), r, _cuts(rng, r, tilt, strike), grey, lv, 1.3)
			var r2 := Vector3(0.12, 0.1, 0.11)
			_chunk(b, Vector3(0.28, 0.0, 0.12), r2, _cuts(rng, r2, tilt, strike), grey, 1, 4.4)
		"stone":
			var r := Vector3(0.3, 0.22, 0.26)
			_chunk(b, Vector3(0, 0.02, 0), r, _cuts(rng, r, tilt, strike), grey, 1, 2.2)


# --- Ruins ---------------------------------------------------------------------

## Solid props: rocks, and the ruins of the town.
static func _solid(key: String, full: bool) -> ArrayMesh:
	if key in ["rock", "rock_b", "boulder", "stone"]:
		var b := Build.new()
		_rocks(b, key, full)
		return b.commit()
	var mb := MeshBuilder.new()
	mb.edge_gain = 1.35
	var rng := RandomNumberGenerator.new()
	rng.seed = {"ruin": 5, "ruin_b": 13, "ruin_c": 23, "ruin_long": 31, "debris": 41, "garden_wall": 53, "car": 59}[key]
	var r := Ruin.new(mb, rng, full)
	match key:
		"ruin":
			# The corner of a two-storey house: two walls still standing at
			# the corner, stepping down away from it; the other two mostly
			# gone, their masonry heaped where they fell.
			r.floor_slab(Vector3(0, 0, 0), Vector2(0.86, 0.86))
			r.wall(Vector3(-0.43, 0, -0.43), Vector3(0.43, 0, -0.43), 0.84, 0.24, true, -1)
			r.wall(Vector3(-0.43, 0, 0.43), Vector3(-0.43, 0, -0.43), 0.44, 0.84, true, -1)
			r.wall(Vector3(-0.43, 0, 0.43), Vector3(0.43, 0, 0.43), 0.34, 0.06, true, 1)
			r.wall(Vector3(0.43, 0, -0.43), Vector3(0.43, 0, 0.43), 0.1, 0.0, false, -1)
			r.floor_at(Vector3(-0.24, Ruin.STOREY, -0.26), Vector2(0.38, 0.34))
			r.slab(Vector3(0.05, 0.15, -0.02), Vector2(0.5, 0.36), Vector3(0.0, 0.3, 0.5))
			r.heap(Vector3(0.3, 0, 0.26), 0.3, 22)
			r.heap(Vector3(0.2, 0, -0.25), 0.18, 10)
			r.beam(Vector3(0.05, 0.12, 0.1), Vector3(0.42, 0.02, 0.36))
		"ruin_b":
			# A cottage: the gable end still up, the side walls broken at
			# the sills, the roof timbers fallen in.
			r.floor_slab(Vector3(0, 0, 0), Vector2(0.8, 0.7))
			r.gable(Vector3(-0.4, 0, -0.35), Vector3(-0.4, 0, 0.35), 0.44, 0.74)
			r.wall(Vector3(-0.4, 0, -0.35), Vector3(0.4, 0, -0.35), 0.44, 0.16, true, 2)
			r.wall(Vector3(-0.4, 0, 0.35), Vector3(0.4, 0, 0.35), 0.42, 0.26, true, -1)
			r.wall(Vector3(0.4, 0, -0.35), Vector3(0.4, 0, 0.35), 0.08, 0.16, false, -1)
			r.roof(Vector3(-0.4, 0, 0), 0.42, 0.35, 0.44, 0.74, 0.26)
			r.beam(Vector3(-0.2, 0.3, -0.3), Vector3(0.2, 0.02, 0.3))
			r.heap(Vector3(0.22, 0, 0.0), 0.26, 18)
		"ruin_c":
			# Flattened: knee-high walls, a great heap, the chimney stack
			# left standing, and a burnt-out car in the street.
			r.floor_slab(Vector3(0, 0, -0.08), Vector2(0.78, 0.64))
			r.wall(Vector3(-0.39, 0, -0.4), Vector3(0.39, 0, -0.4), 0.42, 0.08, true, -1)
			r.wall(Vector3(-0.39, 0, 0.24), Vector3(-0.39, 0, -0.4), 0.14, 0.4, true, -1)
			r.wall(Vector3(0.39, 0, 0.24), Vector3(0.39, 0, -0.4), 0.06, 0.12, false, -1)
			r.chimney(Vector3(-0.3, 0, -0.32), 0.7)
			r.heap(Vector3(0.02, 0, -0.1), 0.36, 30)
			r.car(Vector3(0.12, 0, 0.38), 0.25)
		"ruin_long":
			# Two cells: the front of a three-storey block, its far end
			# collapsed, the back wall low, a party wall between.
			r.floor_slab(Vector3(0, 0, 0), Vector2(1.84, 0.84))
			r.wall(Vector3(-0.92, 0, 0.42), Vector3(0.92, 0, 0.42), 0.92, 0.1, true, 4)
			r.wall(Vector3(-0.92, 0, -0.42), Vector3(0.92, 0, -0.42), 0.4, 0.2, true, -1)
			r.wall(Vector3(-0.92, 0, -0.42), Vector3(-0.92, 0, 0.42), 0.62, 0.9, true, -1)
			r.wall(Vector3(0.0, 0, -0.42), Vector3(0.0, 0, 0.42), 0.3, 0.55, false, -1)
			r.wall(Vector3(0.92, 0, 0.42), Vector3(0.92, 0, -0.42), 0.04, 0.14, false, -1)
			r.floor_at(Vector3(-0.56, Ruin.STOREY, 0.0), Vector2(0.7, 0.8))
			r.floor_at(Vector3(-0.7, Ruin.STOREY * 2.0, 0.12), Vector2(0.42, 0.56))
			r.slab(Vector3(-0.1, 0.18, 0.05), Vector2(0.5, 0.6), Vector3(0.0, 0.0, 0.5))
			r.slab(Vector3(0.45, 0.12, 0.0), Vector2(0.7, 0.62), Vector3(-0.05, 0.1, 0.35))
			r.heap(Vector3(0.6, 0, 0.1), 0.38, 30)
			r.heap(Vector3(-0.3, 0, -0.18), 0.2, 12)
			r.beam(Vector3(0.3, 0.15, -0.1), Vector3(0.75, 0.02, 0.25))
		"debris":
			r.brick = r.plaster2
			r.heap(Vector3(0, 0, 0), 0.3, 16, 0.22)
			r.beam(Vector3(-0.1, 0.03, 0.0), Vector3(0.26, 0.0, 0.1))
		"garden_wall":
			# A stretch of low garden wall along a street, broken in places.
			r.garden(Vector3(-0.34, 0, 0), Vector3(0.34, 0, 0))
		"car":
			r.car(Vector3.ZERO, 0.0)
	return mb.build()


## Builds ruined masonry into a MeshBuilder.
class Ruin:
	var mb: MeshBuilder
	var rng: RandomNumberGenerator
	var full: bool
	var plaster := MeshBuilder.fixed(0.68, 0.65, 0.6)
	var plaster2 := MeshBuilder.fixed(0.62, 0.59, 0.54)
	var brick := MeshBuilder.fixed(0.46, 0.38, 0.33)
	var tiles := MeshBuilder.fixed(0.5, 0.3, 0.24)
	var core_col := MeshBuilder.fixed(0.62, 0.58, 0.52)
	var lintel := MeshBuilder.fixed(0.66, 0.64, 0.6)
	var soot := MeshBuilder.fixed(0.2, 0.19, 0.18)
	var slab_col := MeshBuilder.fixed(0.44, 0.43, 0.41)
	var timber := MeshBuilder.fixed(0.17, 0.13, 0.1)
	const STOREY := 0.3
	const THICK := 0.065

	func _init(builder: MeshBuilder, r: RandomNumberGenerator, detailed: bool) -> void:
		mb = builder
		rng = r
		full = detailed

	func _block(c: Vector3, size: Vector3, col: Color, bevel: float = 0.008, top: Vector2 = Vector2.ONE, shift: Vector3 = Vector3.ZERO) -> void:
		if full and bevel > 0.0:
			mb.bbox(c, size, col, bevel, top, shift)
		else:
			mb.box(c, size, col, top, shift)

	func floor_slab(c: Vector3, size: Vector2) -> void:
		_block(c + Vector3(0, 0.012, 0), Vector3(size.x, 0.05, size.y), slab_col, 0.01)

	## A wall from a to b, broken off at heights going from h0 to h1 with
	## jagged steps. windows: rows of openings, one storey apart. door: the
	## column index of a doorway, or -1. The wall is laid in courses between
	## the sill and head lines, each course one block as long as it runs
	## unbroken, so it reads as one masonry wall; the broken top steps up and
	## down column by column and shows its brick.
	func wall(a: Vector3, b: Vector3, h0: float, h1: float, windows: bool, door: int) -> void:
		_wall(a, b, h0, h1, windows, door, false)

	## An end wall that rises to the point of its gable, broken on one slope.
	func gable(a: Vector3, b: Vector3, eave: float, ridge: float) -> void:
		_wall(a, b, eave, ridge, false, -1, true)

	func _wall(a: Vector3, b: Vector3, h0: float, h1: float, windows: bool, door: int, gabled: bool) -> void:
		var dir := b - a
		var length := dir.length()
		dir /= length
		var keep := mb.xf
		mb.xf = keep * Transform3D(Basis(dir, Vector3.UP, dir.cross(Vector3.UP)), a)
		var cols := maxi(4, int(round(length / 0.055)))
		var cw := length / float(cols)
		# The break line: falling from h0 to h1, with one breach where the wall
		# came down, and a gentle ragged wander, stepped to the brick courses.
		var breach := rng.randf_range(0.3, 0.8)
		var breach_w := rng.randf_range(0.07, 0.13)
		var breach_d := rng.randf_range(0.25, 0.5) if not gabled and maxf(h0, h1) > 0.2 else 0.0
		var wander := rng.randf() * TAU
		var heights: Array[float] = []
		var top := 0.0
		for i in cols:
			var t := (float(i) + 0.5) / float(cols)
			var h := lerpf(h0, h1, t)
			if gabled:
				h = h0 + (h1 - h0) * (1.0 - absf(t - 0.5) * 2.0)
				if t > 0.62:
					h = lerpf(h, h0 * 0.8, smoothstep(0.62, 0.9, t))
			else:
				h *= 1.0 - breach_d * exp(-pow((t - breach) / breach_w, 2.0))
				h *= 1.0 + 0.07 * sin(t * 13.0 + wander) + 0.04 * sin(t * 31.0 - wander)
			h = floorf(h / 0.03) * 0.03
			heights.append(h)
			top = maxf(top, h)
		# Openings: [column, from, to]. Windows two columns wide.
		var holes: Array = []
		if windows:
			for i in range(2, cols - 2):
				if i % 5 == 2 or i % 5 == 3:
					for f in 3:
						holes.append([i, 0.12 + STOREY * float(f), 0.26 + STOREY * float(f)])
		elif gabled:
			holes.append([cols / 2, 0.14, 0.26])
			holes.append([cols / 2 - 1, 0.14, 0.26])
		if door >= 0:
			var dc := mini(door * 2 + 1, cols - 3)
			for i in [dc, dc + 1]:
				holes.append([i, 0.0, 0.27])
		var lines: Array[float] = [0.0, 0.12, 0.26, 0.42, 0.56, 0.72, 0.86, 1.02, 1.2]
		for k in lines.size() - 1:
			var y0 := lines[k]
			var y1 := lines[k + 1]
			if y0 >= top:
				break
			var face := plaster if k % 2 == 0 else plaster2
			var i := 0
			while i < cols:
				if not _solid(heights, holes, i, y0, y1):
					i += 1
					continue
				var j := i
				while j + 1 < cols and _solid(heights, holes, j + 1, y0, y1):
					j += 1
				_block(Vector3((float(i + j + 1)) * 0.5 * cw, (y0 + y1) * 0.5, 0), Vector3(float(j - i + 1) * cw, y1 - y0, THICK), face, 0.0)
				i = j + 1
			# The broken top within this course, in runs of equal height, with
			# the rough core of the wall showing paler on top.
			var c := 0
			while c < cols:
				var h := heights[c]
				if h <= y0 + 0.012 or h >= y1 or _in_hole(holes, c, y0, h):
					c += 1
					continue
				var e := c
				while e + 1 < cols and absf(heights[e + 1] - h) < 0.001 and not _in_hole(holes, e + 1, y0, h):
					e += 1
				var xm := float(c + e + 1) * 0.5 * cw
				var wide := float(e - c + 1) * cw
				_block(Vector3(xm, (y0 + h) * 0.5, 0), Vector3(wide, h - y0, THICK), face, 0.0)
				_block(Vector3(xm, h + 0.006, 0), Vector3(wide * 0.98, 0.014, THICK * 0.8), core_col, 0.0, Vector2(0.92, 0.7))
				c = e + 1
		# Lintels over the openings and sills under the windows.
		var seen := {}
		for hole: Array in holes:
			var hc: int = hole[0]
			var y_lo: float = hole[1]
			var y_hi: float = hole[2]
			var key := int(y_lo * 100.0) * 1000 + hc - (hc % 5) if windows else int(y_lo * 100.0) * 1000
			if seen.has(key):
				continue
			seen[key] = true
			var xh := (float(hc) + (1.0 if windows or door >= 0 else 0.0)) * cw
			if heights[hc] > y_hi + 0.03:
				_block(Vector3(xh, y_hi + 0.012, 0), Vector3(cw * 2.4, 0.024, THICK * 1.25), lintel, 0.004)
				_block(Vector3(xh, y_hi + 0.05, THICK * 0.52), Vector3(cw * 1.8, 0.05, 0.004), soot, 0.0)
			if y_lo > 0.05 and heights[hc] > y_lo:
				_block(Vector3(xh, y_lo - 0.006, 0), Vector3(cw * 2.3, 0.014, THICK * 1.35), lintel, 0.003)
		mb.xf = keep
		# The masonry of the breach lies heaped on both sides of it.
		if breach_d > 0.0:
			var at := a + dir * length * breach
			var out := dir.cross(Vector3.UP)
			var size := clampf(breach_d * maxf(h0, h1) * 0.55 + 0.06, 0.08, 0.24)
			heap(at + out * 0.12, size, int(size * 70.0))
			heap(at - out * 0.1, size * 0.75, int(size * 40.0))

	func _in_hole(holes: Array, c: int, y0: float, y1: float) -> bool:
		for hole: Array in holes:
			if hole[0] == c and float(hole[1]) < y1 - 0.001 and float(hole[2]) > y0 + 0.001:
				return true
		return false

	func _solid(heights: Array[float], holes: Array, c: int, y0: float, y1: float) -> bool:
		return heights[c] >= y1 - 0.0001 and not _in_hole(holes, c, y0, y1)

	## What is left of an upper floor: a slab with a broken edge.
	func floor_at(c: Vector3, size: Vector2) -> void:
		_block(c, Vector3(size.x, 0.035, size.y), slab_col, 0.008)
		for k in 3:
			var e := Vector3(size.x * 0.5 + rng.randf_range(-0.02, 0.02), 0.0, rng.randf_range(-0.4, 0.4) * size.y)
			_block(c + e, Vector3(rng.randf_range(0.05, 0.1), 0.03, rng.randf_range(0.05, 0.12)), slab_col, 0.006)

	## One slope of a pitched roof still on, from the gable at a along +x for
	## `along`, ridge over z = 0, eave at z = -half; rafters bare beyond it.
	func roof(a: Vector3, along: float, half: float, eave: float, ridge: float, bare: float) -> void:
		var rise := ridge - eave
		var slope := sqrt(half * half + rise * rise)
		var angle := atan2(rise, half)
		var keep := mb.xf
		mb.xf = keep * Transform3D(Basis(Vector3.RIGHT, -angle), a + Vector3(along * 0.5, (ridge + eave) * 0.5 + 0.02, -half * 0.5))
		# Boarding under, then overlapping rows of tiles, the last rows
		# broken off short and ragged where the roof gave way.
		_block(Vector3(0, -0.012, 0), Vector3(along, 0.02, slope + 0.04), timber, 0.004)
		var rows := 6
		for k in rows:
			var z := -slope * 0.5 + (float(k) + 0.5) * slope / float(rows)
			var keep_len := along * (1.0 if k < 3 else rng.randf_range(0.55, 0.9))
			var shade := tiles if k % 2 == 0 else Color(tiles.r * 0.8, tiles.g * 0.8, tiles.b * 0.8, tiles.a)
			_block(Vector3(-along * 0.5 + keep_len * 0.5, 0.008 + 0.01 * float(k), z), Vector3(keep_len, 0.022, slope / float(rows) + 0.016), shade, 0.006)
		mb.xf = keep
		var x := a.x + along + 0.06
		while x < a.x + along + bare:
			mb.rod(Vector3(x, ridge, a.z), Vector3(x, eave, a.z - half), 0.012, timber, 4)
			x += 0.08
		mb.rod(Vector3(a.x, ridge, a.z), Vector3(a.x + along + bare * 0.8, ridge - 0.04, a.z), 0.016, timber, 5)

	## A slab of fallen floor, tilted by the angles in rot.
	func slab(c: Vector3, size: Vector2, rot: Vector3) -> void:
		var keep := mb.xf
		mb.xf = keep * Transform3D(Basis.from_euler(rot), c)
		_block(Vector3.ZERO, Vector3(size.x, 0.04, size.y), slab_col, 0.01)
		_block(Vector3(size.x * 0.48, 0.0, 0.0), Vector3(0.04, 0.06, size.y * 0.9), brick, 0.006)
		mb.xf = keep

	## A low rubble-stone garden wall from a to b, knocked down in places,
	## with a coping course on top.
	func garden(a: Vector3, b: Vector3) -> void:
		var dir := b - a
		var length := dir.length()
		dir /= length
		var keep := mb.xf
		mb.xf = keep * Transform3D(Basis(dir, Vector3.UP, dir.cross(Vector3.UP)), a)
		var cols := 6
		var cw := length / float(cols)
		var stone := Color(plaster2.r * 0.78, plaster2.g * 0.76, plaster2.b * 0.72, plaster2.a)
		var cope := Color(lintel.r * 0.8, lintel.g * 0.8, lintel.b * 0.78, lintel.a)
		for i in cols:
			var h := 0.12 * rng.randf_range(0.8, 1.0)
			if rng.randf() < 0.2:
				h *= 0.35
			var x := (float(i) + 0.5) * cw
			_block(Vector3(x, h * 0.5, 0), Vector3(cw * 1.01, h, 0.055), stone, 0.0)
			if h > 0.06:
				_block(Vector3(x, h + 0.008, 0), Vector3(cw * 1.02, 0.016, 0.07), cope, 0.004)
		mb.xf = keep

	## A charred timber lying from a to a + d.
	func beam(a: Vector3, d: Vector3) -> void:
		mb.rod(a, a + d, 0.016, timber, 5)

	## A heap of broken masonry: a low mound and blocks of every size
	## tumbled over it, the biggest at the bottom, partly buried.
	func heap(c: Vector3, radius: float, pieces: int, squash: float = 0.42) -> void:
		mb.dome(c + Vector3(0, -0.03, 0), radius, slab_col, 8, 3, squash)
		var n := pieces if full else pieces / 2
		for k in n:
			var a := rng.randf() * TAU
			var reach := radius * sqrt(rng.randf()) * 0.95
			var size := lerpf(0.11, 0.04, reach / radius) * rng.randf_range(0.7, 1.3)
			var lift := radius * squash * (1.0 - (reach / radius) * (reach / radius))
			var p := c + Vector3(cos(a) * reach, lift - size * 0.2, sin(a) * reach)
			var keep := mb.xf
			mb.xf = keep * Transform3D(Basis.from_euler(Vector3(rng.randf_range(-0.5, 0.5), rng.randf() * TAU, rng.randf_range(-0.5, 0.5))), p)
			var col: Color = [plaster, brick, plaster2, slab_col][rng.randi() % 4]
			_block(Vector3.ZERO, Vector3(size * rng.randf_range(1.0, 1.8), size * rng.randf_range(0.5, 0.9), size), col, 0.006)
			mb.xf = keep

	func chimney(c: Vector3, h: float) -> void:
		_block(c + Vector3(0, h * 0.5, 0), Vector3(0.12, h, 0.12), brick, 0.01)
		_block(c + Vector3(0, h - 0.02, 0), Vector3(0.14, 0.04, 0.14), soot, 0.008)

	## A burnt-out car, roof caved, wheels gone to the rims.
	func car(c: Vector3, yaw: float) -> void:
		var keep := mb.xf
		mb.xf = keep * Transform3D(Basis(Vector3.UP, yaw), c)
		var burnt := MeshBuilder.fixed(0.2, 0.15, 0.12)
		var rust := MeshBuilder.fixed(0.32, 0.19, 0.12)
		_block(Vector3(0, 0.07, 0), Vector3(0.36, 0.07, 0.16), rust, 0.012)
		_block(Vector3(-0.02, 0.13, 0), Vector3(0.18, 0.06, 0.14), burnt, 0.01, Vector2(0.75, 0.85))
		for sx: float in [-0.12, 0.12]:
			for sz: float in [-0.08, 0.08]:
				mb.cyl(Vector3(sx, 0.035, sz), 0.035, 0.035, 0.03, 8, soot, 2)
		mb.xf = keep


# --- The leaf pictures -------------------------------------------------------

static func _put(buf: PackedByteArray, x: int, y: int, cell: Vector2i, col: Color) -> void:
	if x < 3 or y < 3 or x >= CELL - 3 or y >= CELL - 3:
		return
	var i := ((cell.y * CELL + y) * SIZE + cell.x * CELL + x) * 4
	buf[i] = int(clampf(col.r, 0.0, 1.0) * 255.0)
	buf[i + 1] = int(clampf(col.g, 0.0, 1.0) * 255.0)
	buf[i + 2] = int(clampf(col.b, 0.0, 1.0) * 255.0)
	buf[i + 3] = 255


## A leaf: an ellipse pointed at both ends, shaded across its width so it
## reads as a curved blade, with a paler midrib.
static func _leaf_shape(buf: PackedByteArray, cell: Vector2i, c: Vector2, rx: float, ry: float, rot: float, col: Color) -> void:
	var reach := int(maxf(rx, ry)) + 1
	var cs := cos(rot)
	var sn := sin(rot)
	for dy in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			var lx := (dx * cs + dy * sn) / rx
			var ly := (-dx * sn + dy * cs) / ry
			# Narrower towards the tips than an ellipse.
			var lim := 1.0 - lx * lx
			if lim <= 0.0 or ly * ly > lim * lim * 1.15:
				continue
			var k := 0.86 + 0.2 * ly - 0.12 * lx * lx
			if absf(ly) < 0.12:
				k *= 1.1
			_put(buf, int(c.x) + dx, int(c.y) + dy, cell, Color(col.r * k, col.g * k, col.b * k))


## A stroke that tapers and changes colour from a to b.
static func _stroke(buf: PackedByteArray, cell: Vector2i, a: Vector2, b: Vector2, w0: float, w1: float, c0: Color, c1: Color) -> void:
	var steps := int(a.distance_to(b)) + 1
	for s in steps + 1:
		var t := float(s) / float(steps)
		var p := a.lerp(b, t)
		var w := lerpf(w0, w1, t) * 0.5
		var col := c0.lerp(c1, t)
		var reach := int(w) + 1
		for dy in range(-reach, reach + 1):
			for dx in range(-reach, reach + 1):
				if float(dx * dx + dy * dy) <= w * w + 0.3:
					_put(buf, int(p.x) + dx, int(p.y) + dy, cell, col)


## A clump of leaves seen from outside: drawn back to front, the ones at
## the back and lower right darker, so the clump has volume of its own.
static func _clump(buf: PackedByteArray, cell: Vector2i, rng: RandomNumberGenerator, count: int, size: Vector2) -> void:
	for k in count:
		var f := float(k) / float(count - 1)
		var ang := rng.randf() * TAU
		var rad := 96.0 * pow(rng.randf(), 0.55)
		var c := Vector2(128, 128) + Vector2(cos(ang), sin(ang)) * rad
		var lit := 0.5 + 0.5 * clampf(Vector2(cos(ang), sin(ang)).dot(Vector2(-0.55, -0.83)) * rad / 96.0, -1.0, 1.0)
		var bright := lerpf(0.66, 1.0, f * 0.6 + lit * 0.4) * rng.randf_range(0.92, 1.05)
		var warm := rng.randf_range(-0.05, 0.07)
		var rx := rng.randf_range(size.x * 0.8, size.x * 1.2)
		_leaf_shape(buf, cell, c, rx, rx * size.y, ang + rng.randf_range(-0.8, 0.8), Color(bright * (0.82 + warm), bright, bright * (0.64 - warm)))


static func _draw_atlas() -> ImageTexture:
	var buf: PackedByteArray = []
	buf.resize(SIZE * SIZE * 4)
	# Unseen pixels still carry a leaf colour, so edges never fringe dark.
	for i in SIZE * SIZE:
		buf[i * 4] = 150
		buf[i * 4 + 1] = 180
		buf[i * 4 + 2] = 115
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	_clump(buf, Vector2i(0, 0), rng, 120, Vector2(14.0, 0.46))
	_clump(buf, Vector2i(0, 1), rng, 170, Vector2(10.5, 0.5))
	# Fir branch: a stem with side twigs raked back along it, every twig
	# thick with short fine needles, darker towards the stem.
	var cell := Vector2i(1, 0)
	var stem_dark := Color(0.36, 0.4, 0.28)
	_stroke(buf, cell, Vector2(4, 128), Vector2(246, 128), 5.0, 1.5, stem_dark, stem_dark)
	for k in 26:
		var t := float(k) / 25.0
		var x := 8.0 + 232.0 * t
		var reach := 104.0 * pow(1.0 - t, 0.7) * (0.6 + 0.4 * minf(1.0, t * 5.0)) + 8.0
		for sgn: float in [-1.0, 1.0]:
			var ang := sgn * rng.randf_range(0.85, 1.1)
			var dir := Vector2(cos(ang) * 0.7, sin(ang))
			var base := Vector2(x, 128)
			var tip := base + dir * reach
			_stroke(buf, cell, base, tip, 2.5, 1.0, stem_dark, stem_dark)
			var steps := int(reach / 3.0)
			for n in steps:
				var u := float(n) / float(maxi(steps - 1, 1))
				var p := base.lerp(tip, u)
				var bright := rng.randf_range(0.7, 1.0) * lerpf(0.72, 1.0, u)
				for side: float in [-1.0, 1.0]:
					var nd := dir.rotated(side * rng.randf_range(0.7, 1.1))
					var length := rng.randf_range(6.0, 10.0) * (1.0 - 0.4 * u)
					_stroke(buf, cell, p, p + nd * length, 1.8, 1.0, Color(0.5, 0.64, 0.46) * bright * 0.85, Color(0.66, 0.84, 0.6) * bright)
	# Fern frond: a curving stem with paired leaflets shrinking to the tip.
	cell = Vector2i(1, 1)
	_stroke(buf, cell, Vector2(6, 128), Vector2(248, 128), 5.0, 1.5, Color(0.45, 0.55, 0.3), Color(0.55, 0.7, 0.36))
	for k in 22:
		var t := float(k) / 21.0
		var x := 12.0 + 228.0 * t
		var reach := 100.0 * (1.0 - t * 0.8) * (0.5 + 0.5 * minf(1.0, t * 6.0))
		for sgn: float in [-1.0, 1.0]:
			var bright := rng.randf_range(0.78, 1.0)
			_leaf_shape(buf, cell, Vector2(x + reach * 0.18, 128 + sgn * reach * 0.5), reach * 0.52, 0.32, sgn * 1.25, Color(0.74, 0.92, 0.56) * bright)
	var img := Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_RGBA8, buf)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)
