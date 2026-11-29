class_name SoldierKit
extends RefCounted
## Infantry: one skinned soldier mesh per class, built in code, and the baked
## poses that soldier.gdshader plays. Everything is modelled in metres on a
## 1.8 m man and scaled by S; battle_view scales the figure by FIG_SCALE.
##
## Skeleton (15 bones): hips, two legs of thigh/shin/foot, spine, chest, head,
## two arms of upper arm/forearm (the hand rides on the forearm), weapon.
## A pose is a small dictionary of targets (hips, feet, weapon, hands, trunk
## angles); legs and arms are solved from it so limbs never stretch and both
## hands stay on the weapon. Poses are baked once into a texture, one row per
## frame; the shader blends rows and lays the upper body over any lower body.

const S := 0.25
const FIG_SCALE := 1.25

const B_PELVIS := 0
const B_THIGH_L := 1
const B_SHIN_L := 2
const B_FOOT_L := 3
const B_THIGH_R := 4
const B_SHIN_R := 5
const B_FOOT_R := 6
const B_SPINE := 7
const B_CHEST := 8
const B_HEAD := 9
const B_UARM_L := 10
const B_FARM_L := 11
const B_UARM_R := 12
const B_FARM_R := 13
const B_WPN := 14
const NB := 15

const J_HIP := Vector3(0, 0.99, 0)
const J_LEG := Vector3(0.095, 0.97, 0)
const L_THIGH := 0.45
const L_SHIN := 0.43
const ANKLE := 0.09
const J_SPINE := Vector3(0, 1.09, 0)
const J_CHEST := Vector3(0, 1.25, 0)
const J_NECK := Vector3(0, 1.54, 0)
const J_SHO := Vector3(0.195, 1.48, 0)
const ARM_DIR := Vector3(0.2517, -0.9678, 0)
const L_UARM := 0.29
const L_FARM := 0.26
const L_HAND := 0.075
const W_BIND := Vector3(0, 1.3, 0.5)

## Weapon points in weapon space, per class: where it meets the shoulder,
## the two grips and the muzzle.
const BUTT: Array[Vector3] = [Vector3(0, 0.03, -0.27), Vector3(0, -0.065, -0.05), Vector3(0, 0.03, -0.3)]
const GRIP_R: Array[Vector3] = [Vector3(0, -0.045, -0.01), Vector3(0, -0.12, 0.2), Vector3(0, -0.045, -0.01)]
const GRIP_L: Array[Vector3] = [Vector3(0, -0.005, 0.24), Vector3(0, -0.115, 0.37), Vector3(0, -0.005, 0.3)]
const MUZZLE: Array[Vector3] = [Vector3(0, 0.045, 0.64), Vector3(0, 0, 0.66), Vector3(0, 0.045, 0.94)]

## Clips. Loops repeat their first frame as the last row.
const C_AIM := 0
const C_IDLE := 1
const C_KNEEL := 2
const C_RUN := 3   ## 3..10: running in eight directions, 45 degrees apart.
const C_DIE := 11  ## 11..14: four deaths.
const CLIP_N: Array[int] = [8, 24, 8, 16, 16, 16, 16, 16, 16, 16, 16, 30, 30, 30, 30]
const AIM_T := 2.6
const IDLE_T := 5.2
const DIE_T := 1.45
## Run: each foot is on the ground for RUN_ST of the cycle, from RUN_A ahead
## of the hip to RUN_B behind it. That fixes how far one cycle carries him.
const RUN_ST := 0.28
const RUN_A := 0.28
const RUN_B := 0.5
const CYCLE := (RUN_A + RUN_B) / RUN_ST * S * FIG_SCALE

static var _kits: Dictionary = {}
static var _shader: Shader
static var _noise: NoiseTexture2D
static var _starts: PackedInt32Array = []
static var _rows: int = 0


# --- Mesh builder ------------------------------------------------------------

class SM:
	var v := PackedVector3Array()
	var c := PackedColorArray()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var hard := PackedByteArray()
	var idx := PackedInt32Array()
	var col := Color.WHITE
	var rough := 0.9
	var b0 := 0
	var b1 := 0
	var w0 := 1.0
	var xf := Transform3D.IDENTITY
	var lump := 0.0
	var fat := 1.0
	var _rings: Array = []
	var _hard := false

	func bones(a: int, b: int = -1, w: float = 1.0) -> void:
		b0 = a
		b1 = a if b < 0 else b
		w0 = w

	func add(p: Vector3) -> int:
		v.append(xf * p)
		c.append(col)
		uv.append(Vector2(w0, rough))
		uv2.append(Vector2(b0, b1))
		hard.append(1 if _hard else 0)
		return v.size() - 1

	## A triangle wound to face away from `inside` (already transformed).
	func tri(i: int, j: int, k: int, inside: Vector3) -> void:
		var n := (v[k] - v[i]).cross(v[j] - v[i])
		if n.dot((v[i] + v[j] + v[k]) / 3.0 - inside) < 0.0:
			idx.append(i)
			idx.append(k)
			idx.append(j)
		else:
			idx.append(i)
			idx.append(j)
			idx.append(k)

	func rg(y: float, rx: float, rz: float, ox: float = 0.0, oz: float = 0.0) -> void:
		_rings.append([y, rx * fat, rz * fat, ox, oz, col, rough, b0, b1, w0])

	## Skins the rings added with rg() into a tube. expo < 1 squares the
	## section off (0.4 is a rounded box).
	func loft(segs: int, expo: float = 1.0, cap0: bool = true, cap1: bool = true) -> void:
		var keep := [col, rough, b0, b1, w0]
		var base := v.size()
		var centres: Array[Vector3] = []
		var nr := _rings.size()
		for j in nr:
			var r: Array = _rings[j]
			col = r[5]
			rough = r[6]
			b0 = r[7]
			b1 = r[8]
			w0 = r[9]
			centres.append(xf * Vector3(r[3], r[0], r[4]))
			for i in segs:
				var a := TAU * float(i) / float(segs)
				var cx := cos(a)
				var sz := sin(a)
				var k := 1.0
				if lump > 0.0:
					k += lump * sin(float(i) * 2.3 + float(j) * 1.9) * cos(float(i) * 1.1 - float(j) * 2.7)
				add(Vector3(float(r[3]) + signf(cx) * pow(absf(cx), expo) * float(r[1]) * k, r[0], float(r[4]) + signf(sz) * pow(absf(sz), expo) * float(r[2]) * k))
		for j in nr - 1:
			var inside := (centres[j] + centres[j + 1]) * 0.5
			for i in segs:
				var i1 := (i + 1) % segs
				var p00 := base + j * segs + i
				var p01 := base + j * segs + i1
				var p10 := base + (j + 1) * segs + i
				var p11 := base + (j + 1) * segs + i1
				tri(p00, p10, p01, inside)
				tri(p01, p10, p11, inside)
		for e in 2:
			if (e == 0 and not cap0) or (e == 1 and not cap1):
				continue
			var j := 0 if e == 0 else nr - 1
			var r: Array = _rings[j]
			col = r[5]
			rough = r[6]
			b0 = r[7]
			b1 = r[8]
			w0 = r[9]
			var ci := add(Vector3(r[3], r[0], r[4]))
			var inside := centres[1 if e == 0 else nr - 2]
			for i in segs:
				tri(ci, base + j * segs + i, base + j * segs + (i + 1) % segs, inside)
		_rings.clear()
		col = keep[0]
		rough = keep[1]
		b0 = keep[2]
		b1 = keep[3]
		w0 = keep[4]

	## An ellipsoid, or the band of one between two latitudes.
	func ball(ctr: Vector3, r: Vector3, segs: int = 10, n: int = 6, lat0: float = -PI * 0.5, lat1: float = PI * 0.5) -> void:
		for j in n + 1:
			var lat := lerpf(lat0, lat1, float(j) / float(n))
			var k := maxf(cos(lat), 0.03)
			rg(ctr.y + r.y * sin(lat), r.x * k, r.z * k, ctr.x, ctr.z)
		loft(segs)

	## A soft-cornered box: pouches, packs, pads.
	func rbox(ctr: Vector3, size: Vector3, r: float = 0.012, expo: float = 0.4, segs: int = 12) -> void:
		var hx := size.x * 0.5
		var hy := size.y * 0.5
		var hz := size.z * 0.5
		r = minf(r, minf(hx, minf(hy, hz)) * 0.8)
		rg(ctr.y - hy, hx - r, hz - r, ctr.x, ctr.z)
		rg(ctr.y - hy + r, hx, hz, ctr.x, ctr.z)
		rg(ctr.y + hy - r, hx, hz, ctr.x, ctr.z)
		rg(ctr.y + hy, hx - r, hz - r, ctr.x, ctr.z)
		loft(segs, expo)

	func _hq(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, inside: Vector3) -> void:
		_hard = true
		var i := add(p0)
		add(p1)
		add(p2)
		add(p3)
		_hard = false
		tri(i, i + 1, i + 2, inside)
		tri(i, i + 2, i + 3, inside)

	## A flat-faced box; top scales and shift slides the upper face.
	func hbox(ctr: Vector3, size: Vector3, top: Vector2 = Vector2.ONE, shift: Vector3 = Vector3.ZERO) -> void:
		var h := size * 0.5
		var p: Array[Vector3] = [
			ctr + Vector3(-h.x, -h.y, -h.z), ctr + Vector3(h.x, -h.y, -h.z), ctr + Vector3(h.x, -h.y, h.z), ctr + Vector3(-h.x, -h.y, h.z),
			ctr + shift + Vector3(-h.x * top.x, h.y, -h.z * top.y), ctr + shift + Vector3(h.x * top.x, h.y, -h.z * top.y),
			ctr + shift + Vector3(h.x * top.x, h.y, h.z * top.y), ctr + shift + Vector3(-h.x * top.x, h.y, h.z * top.y)]
		var inside := xf * (ctr + shift * 0.5)
		_hq(p[4], p[5], p[6], p[7], inside)
		_hq(p[3], p[2], p[1], p[0], inside)
		_hq(p[7], p[6], p[2], p[3], inside)
		_hq(p[5], p[4], p[0], p[1], inside)
		_hq(p[6], p[5], p[1], p[2], inside)
		_hq(p[4], p[7], p[3], p[0], inside)

	## A round bar from a to b with smooth sides and flat ends.
	func hcyl(a: Vector3, b: Vector3, r0: float, r1: float = -1.0, n: int = 10) -> void:
		if r1 < 0.0:
			r1 = r0
		var y := (b - a).normalized()
		var x := y.cross(Vector3.RIGHT if absf(y.x) < 0.9 else Vector3.BACK).normalized()
		var z := x.cross(y)
		var base := v.size()
		for e in 2:
			for i in n:
				var ang := TAU * float(i) / float(n)
				add((a if e == 0 else b) + (x * cos(ang) + z * sin(ang)) * (r0 if e == 0 else r1))
		var inside := xf * ((a + b) * 0.5)
		for i in n:
			var i1 := (i + 1) % n
			tri(base + i, base + n + i, base + i1, inside)
			tri(base + i1, base + n + i, base + n + i1, inside)
		_hard = true
		for e in 2:
			var ctr := a if e == 0 else b
			var ci := add(ctr)
			var ring := v.size()
			for i in n:
				var ang := TAU * float(i) / float(n)
				add(ctr + (x * cos(ang) + z * sin(ang)) * (r0 if e == 0 else r1))
			for i in n:
				tri(ci, ring + i, ring + (i + 1) % n, inside)
		_hard = false

	## Darkens vertices that face a nearby mass: under the helmet, between arm
	## and trunk, behind the pack. occ holds spheres as (x, y, z, radius).
	func shade(occ: Array, nrm: PackedVector3Array) -> void:
		for i in v.size():
			if int(uv2[i].x) == SoldierKit.B_WPN:
				continue
			var sum := 0.0
			for o: Array in occ:
				var d: Vector3 = (o[0] as Vector3) - v[i]
				var r: float = o[1]
				var dist := maxf(d.length(), r * 0.8)
				sum += maxf(nrm[i].dot(d) / dist, 0.0) * r * r / (dist * dist)
			var k := 1.0 - 0.5 * minf(sum * 0.9, 1.0)
			c[i] = Color(c[i].r * k, c[i].g * k, c[i].b * k, c[i].a)

	func normals() -> PackedVector3Array:
		var acc := PackedVector3Array()
		acc.resize(v.size())
		var weld: Dictionary = {}
		for t in range(0, idx.size(), 3):
			var fn := (v[idx[t + 2]] - v[idx[t]]).cross(v[idx[t + 1]] - v[idx[t]])
			for k in 3:
				var i := idx[t + k]
				if hard[i] == 1:
					acc[i] += fn
				else:
					var key := Vector3i((v[i] * 5000.0).round())
					weld[key] = (weld.get(key, Vector3.ZERO) as Vector3) + fn
		for i in v.size():
			if hard[i] == 0:
				acc[i] = weld.get(Vector3i((v[i] * 5000.0).round()), Vector3.UP)
			acc[i] = acc[i].normalized() if acc[i].length_squared() > 1e-20 else Vector3.UP
		return acc

	func build(occ: Array) -> ArrayMesh:
		var nrm := normals()
		shade(occ, nrm)
		for i in v.size():
			v[i] *= SoldierKit.S
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = v
		arr[Mesh.ARRAY_NORMAL] = nrm
		arr[Mesh.ARRAY_COLOR] = c
		arr[Mesh.ARRAY_TEX_UV] = uv
		arr[Mesh.ARRAY_TEX_UV2] = uv2
		arr[Mesh.ARRAY_INDEX] = idx
		# Lower levels of detail reuse the same vertices with fewer
		# triangles; the engine picks one by size on screen.
		var imp := ImporterMesh.new()
		imp.add_surface(Mesh.PRIMITIVE_TRIANGLES, arr)
		imp.generate_lods(25.0, 60.0, [])
		var mesh := imp.get_mesh()
		mesh.custom_aabb = AABB(Vector3(-0.55, -0.05, -0.55), Vector3(1.1, 0.62, 1.1))
		if OS.get_cmdline_user_args().has("--soldier-stats"):
			var lods := []
			for l in imp.get_surface_lod_count(0):
				lods.append(imp.get_surface_lod_indices(0, l).size() / 3)
			print("soldier mesh: ", v.size(), " vertices, ", idx.size() / 3, " triangles, lods ", lods)
		return mesh


# --- Colours -----------------------------------------------------------------

static func _camo(shade: float) -> Color:
	return Color(shade, shade, shade, 0.25)


static func _team(shade: float = 1.0) -> Color:
	return Color(shade, shade, shade, 0.0)


static func _lin(r: float, g: float, b: float, a: float) -> Color:
	return Color(Color(r, g, b).srgb_to_linear(), a)


static func _fab(r: float, g: float, b: float) -> Color:
	return _lin(r, g, b, 0.5)


static func _metal(r: float, g: float, b: float) -> Color:
	return _lin(r, g, b, 0.87)


static func _hardc(r: float, g: float, b: float) -> Color:
	return _lin(r, g, b, 1.0)


# --- The model ---------------------------------------------------------------

static func _mesh(kind: int) -> ArrayMesh:
	var m := SM.new()
	var ghillie := kind == 2
	var cloth := _camo(0.72 if not ghillie else 0.6)
	var cloth2 := _camo(0.5 if not ghillie else 0.42)
	var vest := _camo(0.42)
	var web := _fab(0.27, 0.25, 0.17)
	var web2 := _fab(0.2, 0.2, 0.14)
	var packc := _fab(0.25, 0.26, 0.17)
	var black := _fab(0.07, 0.07, 0.065)
	var boot := _hardc(0.1, 0.085, 0.065)
	var skin := _lin(0.8, 0.6, 0.47, 0.7)
	for side: float in [1.0, -1.0]:
		var mirror := Transform3D(Basis.from_scale(Vector3(side, 1, 1)), Vector3.ZERO)
		var left := side > 0.0
		var thigh := B_THIGH_L if left else B_THIGH_R
		var shin := B_SHIN_L if left else B_SHIN_R
		var foot := B_FOOT_L if left else B_FOOT_R
		var uarm := B_UARM_L if left else B_UARM_R
		var farm := B_FARM_L if left else B_FARM_R
		# Leg: baggy trousers, knee pad, cargo pocket, boot.
		m.xf = mirror * Transform3D(Basis.IDENTITY, Vector3(J_LEG.x, 0, 0))
		m.col = cloth
		m.rough = 0.92
		m.fat = 1.1
		m.bones(thigh, B_PELVIS, 0.5)
		m.rg(0.99, 0.07, 0.085, -0.01)
		m.bones(thigh, B_PELVIS, 0.7)
		m.rg(0.94, 0.09, 0.1, -0.004)
		m.bones(thigh)
		m.rg(0.86, 0.092, 0.104)
		m.rg(0.76, 0.086, 0.098, 0, 0.004)
		m.rg(0.65, 0.072, 0.082, 0, 0.003)
		m.bones(thigh, shin, 0.8)
		m.rg(0.58, 0.063, 0.07, 0, 0.002)
		m.bones(thigh, shin, 0.5)
		m.rg(0.52, 0.062, 0.068, 0, 0.006)
		m.bones(shin, thigh, 0.8)
		m.rg(0.47, 0.058, 0.064)
		m.bones(shin)
		m.rg(0.4, 0.064, 0.074, 0, -0.012)
		m.rg(0.33, 0.06, 0.068, 0, -0.011)
		m.rg(0.26, 0.05, 0.054, 0, -0.004)
		m.rg(0.225, 0.054, 0.058)
		m.rg(0.205, 0.05, 0.053)
		m.rg(0.19, 0.043, 0.046)
		m.loft(12)
		m.col = cloth2
		m.bones(thigh)
		m.rbox(Vector3(0.094, 0.71, 0.0), Vector3(0.035, 0.17, 0.125), 0.012)
		m.col = _fab(0.19, 0.19, 0.15)
		m.rough = 0.85
		m.bones(shin, thigh, 0.7)
		m.rbox(Vector3(0, 0.5, 0.068), Vector3(0.085, 0.12, 0.022), 0.01)
		m.col = boot
		m.rough = 0.6
		m.bones(shin)
		m.rg(0.21, 0.047, 0.05)
		m.bones(shin, foot, 0.5)
		m.rg(0.13, 0.046, 0.053, 0, 0.004)
		m.bones(foot)
		m.rg(0.07, 0.048, 0.062, 0, 0.008)
		m.rg(0.03, 0.05, 0.068, 0, 0.01)
		m.loft(10, 1.0, false, true)
		# Foot: a loft along the sole from heel to toe.
		m.xf = mirror * Transform3D(Basis(Vector3.RIGHT, Vector3.BACK, Vector3.DOWN), Vector3(J_LEG.x, 0, 0))
		m.rg(-0.07, 0.028, 0.03, 0, -0.05)
		m.rg(-0.055, 0.04, 0.046, 0, -0.052)
		m.rg(0.0, 0.043, 0.05, 0, -0.056)
		m.rg(0.07, 0.046, 0.036, 0, -0.044)
		m.rg(0.14, 0.046, 0.03, 0, -0.036)
		m.rg(0.175, 0.04, 0.027, 0, -0.032)
		m.rg(0.19, 0.028, 0.019, 0, -0.028)
		m.loft(10, 0.75)
		m.fat = 1.0
		m.xf = mirror
		m.col = _hardc(0.035, 0.033, 0.03)
		m.rough = 0.85
		m.hbox(Vector3(J_LEG.x, 0.012, -0.03), Vector3(0.092, 0.024, 0.09))
		m.hbox(Vector3(J_LEG.x, 0.007, 0.115), Vector3(0.094, 0.014, 0.19), Vector2(1.0, 0.95))
		# Arm: sleeve, elbow pad, shoulder patch in the side's colour, hand.
		var ax := Vector3(-ARM_DIR.y, ARM_DIR.x, 0)
		m.xf = mirror * Transform3D(Basis(ax, -ARM_DIR, Vector3.BACK), J_SHO)
		m.col = cloth
		m.rough = 0.92
		m.fat = 1.03
		m.bones(uarm, B_CHEST, 0.5)
		m.rg(0.05, 0.03, 0.04)
		m.bones(uarm, B_CHEST, 0.7)
		m.rg(0.035, 0.052, 0.058)
		m.bones(uarm)
		m.rg(0.0, 0.066, 0.07)
		m.rg(-0.08, 0.062, 0.068)
		m.rg(-0.17, 0.054, 0.058)
		m.bones(uarm, farm, 0.8)
		m.rg(-0.24, 0.048, 0.051)
		m.bones(uarm, farm, 0.5)
		m.rg(-0.29, 0.048, 0.052, 0, -0.004)
		m.bones(farm, uarm, 0.8)
		m.rg(-0.34, 0.05, 0.053)
		m.bones(farm)
		m.rg(-0.4, 0.049, 0.05)
		m.rg(-0.48, 0.04, 0.04)
		m.rg(-0.525, 0.035, 0.034)
		m.rg(-0.535, 0.038, 0.037)
		m.rg(-0.55, 0.03, 0.028)
		m.loft(10)
		m.fat = 1.0
		m.col = _fab(0.19, 0.19, 0.15)
		m.rough = 0.85
		m.bones(farm, uarm, 0.5)
		m.rbox(Vector3(0, -0.3, -0.05), Vector3(0.07, 0.1, 0.018), 0.008)
		m.col = _team(1.0)
		m.rough = 0.8
		m.bones(uarm)
		m.fat = 1.03
		m.rg(-0.035, 0.066, 0.07)
		m.rg(-0.085, 0.064, 0.069)
		m.rg(-0.135, 0.06, 0.064)
		m.loft(10, 1.0, false, false)
		m.fat = 1.0
		m.col = _fab(0.3, 0.27, 0.19)
		m.rough = 0.8
		m.bones(farm)
		m.rbox(Vector3(0, -0.6, 0.002), Vector3(0.044, 0.095, 0.07), 0.02, 0.6, 8)
		m.ball(Vector3(-0.012, -0.585, 0.042), Vector3(0.015, 0.034, 0.017), 6, 3)
	m.xf = Transform3D.IDENTITY
	# Hips and trunk in one skin, so the waist bends without a seam.
	m.col = cloth
	m.rough = 0.92
	m.bones(B_PELVIS)
	m.rg(0.85, 0.07, 0.08)
	m.rg(0.9, 0.175, 0.118)
	m.rg(0.99, 0.18, 0.126)
	m.bones(B_PELVIS, B_SPINE, 0.5)
	m.rg(1.06, 0.162, 0.116)
	m.bones(B_SPINE)
	m.rg(1.11, 0.158, 0.114)
	m.rg(1.18, 0.164, 0.12)
	m.bones(B_SPINE, B_CHEST, 0.5)
	m.rg(1.25, 0.178, 0.127)
	m.bones(B_CHEST)
	m.rg(1.34, 0.192, 0.132)
	m.rg(1.43, 0.197, 0.127, 0, -0.004)
	m.rg(1.495, 0.165, 0.105, 0, -0.004)
	m.rg(1.535, 0.085, 0.08)
	m.loft(16, 0.85)
	# Belt and what hangs on it.
	m.col = web2
	m.rough = 0.8
	m.bones(B_PELVIS)
	m.rg(1.01, 0.18, 0.13)
	m.rg(1.035, 0.184, 0.133)
	m.rg(1.06, 0.178, 0.128)
	m.loft(16, 0.85)
	m.col = web
	m.rbox(Vector3(0.175, 0.97, -0.04), Vector3(0.06, 0.13, 0.12), 0.015)
	m.rbox(Vector3(-0.1, 0.99, -0.13), Vector3(0.1, 0.1, 0.06), 0.015)
	if kind == 0:
		# Sidearm on the right thigh.
		m.bones(B_THIGH_R)
		m.col = black
		m.rbox(Vector3(-0.195, 0.78, 0.0), Vector3(0.04, 0.17, 0.085), 0.012)
		m.col = _hardc(0.05, 0.05, 0.05)
		m.rough = 0.5
		m.hbox(Vector3(-0.2, 0.885, -0.02), Vector3(0.028, 0.05, 0.04))
	# Plate carrier: a stiff shell on the chest, cummerbund, shoulder straps.
	m.bones(B_CHEST)
	m.col = vest
	m.rough = 0.85
	if not ghillie:
		m.rg(1.12, 0.165, 0.125)
		m.rg(1.14, 0.182, 0.146)
		m.rg(1.3, 0.2, 0.156)
		m.rg(1.43, 0.204, 0.15)
		m.rg(1.475, 0.165, 0.128)
		m.rg(1.49, 0.1, 0.09)
		m.loft(16, 0.6)
		for sx: float in [-1.0, 1.0]:
			m.rbox(Vector3(0.12 * sx, 1.505, -0.005), Vector3(0.065, 0.03, 0.2), 0.012)
		m.col = web
		var n_mag := 3 if kind == 0 else 2
		for k in n_mag:
			var px := (float(k) - float(n_mag - 1) * 0.5) * 0.088
			m.rbox(Vector3(px, 1.225, 0.172), Vector3(0.078, 0.15, 0.05), 0.014)
			m.col = web2
			m.rbox(Vector3(px, 1.29, 0.178), Vector3(0.08, 0.045, 0.05), 0.012)
			m.col = web
		m.rbox(Vector3(0, 1.4, 0.158), Vector3(0.17, 0.075, 0.03), 0.01)
		m.rbox(Vector3(-0.2, 1.22, 0.02), Vector3(0.05, 0.13, 0.11), 0.014)
		m.col = web2
		m.rbox(Vector3(0.2, 1.27, -0.03), Vector3(0.05, 0.19, 0.08), 0.014)
		m.col = _hardc(0.03, 0.03, 0.03)
		m.rough = 0.5
		m.hcyl(Vector3(0.2, 1.36, -0.05), Vector3(0.21, 1.74, -0.07), 0.006, 0.003, 5)
		m.col = _fab(0.16, 0.19, 0.12)
		m.rough = 0.6
		m.ball(Vector3(0.155, 1.19, 0.135), Vector3(0.032, 0.04, 0.032), 8, 4)
	else:
		# Marksman: a light chest rig only.
		m.col = web
		m.rg(1.2, 0.183, 0.135)
		m.rg(1.24, 0.19, 0.14)
		m.rg(1.36, 0.2, 0.142)
		m.rg(1.38, 0.19, 0.13)
		m.loft(16, 0.7)
		for k in 3:
			m.rbox(Vector3((float(k) - 1.0) * 0.09, 1.28, 0.15), Vector3(0.08, 0.13, 0.04), 0.012)
	# Pack.
	m.rough = 0.88
	if kind == 0:
		m.col = packc
		m.rbox(Vector3(0, 1.3, -0.215), Vector3(0.3, 0.4, 0.15), 0.035)
		m.rbox(Vector3(0, 1.49, -0.21), Vector3(0.29, 0.07, 0.16), 0.025)
		m.col = web
		for sx: float in [-1.0, 1.0]:
			m.rbox(Vector3(0.17 * sx, 1.24, -0.21), Vector3(0.065, 0.22, 0.11), 0.02)
		m.rbox(Vector3(0, 1.2, -0.3), Vector3(0.2, 0.16, 0.04), 0.018)
		# Bedroll across the top.
		m.col = _fab(0.36, 0.33, 0.23)
		m.xf = Transform3D(Basis(Vector3.DOWN, Vector3.RIGHT, Vector3.BACK), Vector3(0, 1.57, -0.2))
		m.rg(-0.18, 0.04, 0.04)
		m.rg(-0.165, 0.056, 0.056)
		m.rg(0.165, 0.056, 0.056)
		m.rg(0.18, 0.04, 0.04)
		m.loft(10)
		m.col = black
		for sx: float in [-0.09, 0.09]:
			m.rg(sx - 0.012, 0.059, 0.059)
			m.rg(sx + 0.012, 0.059, 0.059)
			m.loft(10, 1.0, false, false)
		m.xf = Transform3D.IDENTITY
		m.col = _team(1.0)
		m.rbox(Vector3(0, 1.38, -0.293), Vector3(0.2, 0.14, 0.012), 0.004)
		m.xf = Transform3D(Basis(Vector3.DOWN, Vector3.RIGHT, Vector3.BACK), Vector3(0, 1.57, -0.2))
		m.rg(-0.06, 0.059, 0.059)
		m.rg(0.06, 0.059, 0.059)
		m.loft(10, 1.0, false, false)
		m.xf = Transform3D.IDENTITY
	elif kind == 1:
		m.col = packc
		m.rbox(Vector3(0, 1.3, -0.215), Vector3(0.3, 0.36, 0.15), 0.03)
		# Two spare rounds standing in the pack.
		for sx: float in [-1.0, 1.0]:
			m.xf = Transform3D(Basis.from_euler(Vector3(-0.12, 0, -0.2 * sx)), Vector3(0.1 * sx, 1.08, -0.315))
			m.col = _hardc(0.2, 0.23, 0.15)
			m.rough = 0.55
			m.hcyl(Vector3.ZERO, Vector3(0, 0.36, 0), 0.032, 0.032, 8)
			m.col = _hardc(0.13, 0.15, 0.1)
			m.hcyl(Vector3(0, 0.36, 0), Vector3(0, 0.41, 0), 0.04, 0.04, 8)
			m.hcyl(Vector3(0, 0.41, 0), Vector3(0, 0.48, 0), 0.04, 0.01, 8)
			m.col = black
			m.rough = 0.88
			m.rg(0.16, 0.045, 0.045)
			m.rg(0.2, 0.045, 0.045)
			m.loft(8, 0.6, false, false)
		m.xf = Transform3D.IDENTITY
		m.col = _team(1.0)
		m.rbox(Vector3(0, 1.49, -0.215), Vector3(0.26, 0.016, 0.13), 0.004)
		m.rbox(Vector3(0, 1.32, -0.295), Vector3(0.1, 0.2, 0.012), 0.004)
	else:
		m.col = packc
		m.rbox(Vector3(0, 1.28, -0.19), Vector3(0.26, 0.26, 0.12), 0.03)
		m.col = _team(1.0)
		m.rbox(Vector3(0, 1.3, -0.255), Vector3(0.18, 0.16, 0.012), 0.004)
	# Scarf, neck, head.
	m.col = _fab(0.4, 0.36, 0.25)
	m.bones(B_CHEST, B_HEAD, 0.6)
	m.ball(Vector3(0, 1.535, 0.008), Vector3(0.092, 0.04, 0.09), 10, 4)
	m.col = skin
	m.rough = 0.6
	m.bones(B_HEAD, B_CHEST, 0.5)
	m.rg(1.5, 0.055, 0.058)
	m.bones(B_HEAD)
	m.rg(1.6, 0.052, 0.056)
	m.loft(8, 1.0, false, false)
	m.ball(Vector3(0, 1.672, 0.012), Vector3(0.086, 0.112, 0.098), 12, 7)
	m.ball(Vector3(0, 1.605, 0.032), Vector3(0.066, 0.05, 0.07), 10, 4)
	m.ball(Vector3(0, 1.652, 0.105), Vector3(0.014, 0.024, 0.02), 6, 3)
	# Hair cropped short under the helmet, down to the nape.
	m.col = _fab(0.12, 0.1, 0.08)
	m.rough = 0.9
	m.ball(Vector3(0, 1.675, -0.012), Vector3(0.09, 0.108, 0.094), 10, 6, -0.9, PI * 0.5)
	# Eye protection.
	m.col = _hardc(0.03, 0.035, 0.04)
	m.rough = 0.12
	m.ball(Vector3(0, 1.672, 0.014), Vector3(0.09, 0.116, 0.103), 12, 3, 0.03, 0.3)
	if not ghillie:
		# Helmet in a cloth cover, cut high over the ears, with headset cups,
		# side rails, a mount on the brow and a band in the side's colour.
		m.col = _camo(0.52)
		m.rough = 0.85
		m.ball(Vector3(0, 1.71, -0.004), Vector3(0.121, 0.118, 0.138), 14, 6, -0.3, PI * 0.5)
		m.col = _team(1.0)
		m.rough = 0.8
		var hc := Vector3(0, 1.71, -0.004)
		for j in 3:
			var lat := lerpf(0.06, 0.27, float(j) / 2.0)
			m.rg(hc.y + 0.118 * sin(lat), 0.125 * cos(lat), 0.142 * cos(lat), hc.x, hc.z)
		m.loft(14, 1.0, false, false)
		m.col = black
		m.rough = 0.6
		for sx: float in [-1.0, 1.0]:
			m.ball(Vector3(0.108 * sx, 1.66, 0.0), Vector3(0.03, 0.048, 0.042), 8, 4)
			m.hbox(Vector3(0.122 * sx, 1.705, 0.02), Vector3(0.012, 0.022, 0.12))
		m.hbox(Vector3(0, 1.762, 0.122), Vector3(0.05, 0.045, 0.024))
		m.col = _fab(0.1, 0.1, 0.09)
		m.rbox(Vector3(0.085, 1.615, 0.03), Vector3(0.012, 0.09, 0.02), 0.004)
		m.rbox(Vector3(-0.085, 1.615, 0.03), Vector3(0.012, 0.09, 0.02), 0.004)
	else:
		# Ghillie: a ragged cowl from the crown down onto the shoulders,
		# open at the face, over a cape with strips hanging from it.
		m.rough = 1.0
		m.lump = 0.14
		m.bones(B_HEAD)
		m.col = _camo(0.44)
		m.rg(1.835, 0.04, 0.05, 0, -0.02)
		m.col = _camo(0.38)
		m.rg(1.8, 0.1, 0.122, 0, -0.012)
		m.col = _camo(0.46)
		m.rg(1.74, 0.116, 0.12, 0, -0.03)
		m.col = _camo(0.36)
		m.rg(1.66, 0.114, 0.1, 0, -0.055)
		m.bones(B_HEAD, B_CHEST, 0.5)
		m.col = _camo(0.42)
		m.rg(1.58, 0.12, 0.095, 0, -0.06)
		m.bones(B_CHEST)
		m.col = _camo(0.38)
		m.rg(1.52, 0.2, 0.125, 0, -0.045)
		m.loft(12, 1.0, true, false)
		m.col = _camo(0.44)
		m.rg(1.36, 0.21, 0.11, 0, -0.075)
		m.col = _camo(0.36)
		m.rg(1.43, 0.222, 0.135, 0, -0.05)
		m.col = _camo(0.42)
		m.rg(1.5, 0.205, 0.13, 0, -0.035)
		m.rg(1.55, 0.1, 0.09, 0, -0.03)
		m.loft(14)
		m.lump = 0.0
		m.bones(B_HEAD)
		m.col = _team(1.0)
		m.rg(1.75, 0.123, 0.127, 0, -0.027)
		m.rg(1.775, 0.116, 0.129, 0, -0.02)
		m.rg(1.8, 0.106, 0.127, 0, -0.012)
		m.loft(12, 1.0, false, false)
		var rng := RandomNumberGenerator.new()
		rng.seed = 7
		for k in 18:
			var ang := rng.randf_range(0.0, TAU)
			var on_head := false
			var base_p := Vector3(cos(ang) * 0.125, rng.randf_range(1.68, 1.76), sin(ang) * 0.14 - 0.012)
			if sin(ang) > 0.5:
				base_p.y = 1.78
			if not on_head:
				ang = rng.randf_range(PI * 0.9, PI * 2.1)
				base_p = Vector3(cos(ang) * 0.21, rng.randf_range(1.36, 1.5), sin(ang) * 0.13 - 0.06)
			m.bones(B_HEAD if on_head else B_CHEST)
			m.col = _camo(rng.randf_range(0.28, 0.5))
			m.xf = Transform3D(Basis.from_euler(Vector3(rng.randf_range(-0.15, 0.15), -ang, rng.randf_range(-0.2, 0.05))), base_p)
			m.rbox(Vector3(0.008, -0.05, 0), Vector3(0.012, rng.randf_range(0.1, 0.17), rng.randf_range(0.025, 0.045)), 0.004, 0.6, 6)
		m.xf = Transform3D.IDENTITY
	_weapon(m, kind)
	var occ: Array = [[Vector3(0, 1.7, 0), 0.13], [Vector3(0, 1.36, 0), 0.17], [Vector3(0, 1.15, 0), 0.15], [Vector3(0, 0.98, 0), 0.15],
		[Vector3(0, 1.32, -0.24), 0.16 if kind != 2 else 0.1]]
	for sx: float in [-1.0, 1.0]:
		occ.append([Vector3(0.095 * sx, 0.8, 0), 0.085])
		occ.append([Vector3(0.095 * sx, 0.62, 0), 0.07])
		occ.append([Vector3(J_SHO.x * sx, J_SHO.y, 0) + Vector3(ARM_DIR.x * sx, ARM_DIR.y, 0) * 0.15, 0.06])
		occ.append([Vector3(J_SHO.x * sx, J_SHO.y, 0) + Vector3(ARM_DIR.x * sx, ARM_DIR.y, 0) * 0.4, 0.05])
	return m.build(occ)


static func _weapon(m: SM, kind: int) -> void:
	m.xf = Transform3D(Basis.from_scale(Vector3(1.15, 1.12, 1.0)), W_BIND)
	m.bones(B_WPN)
	var gun := _metal(0.17, 0.17, 0.18)
	var poly := _hardc(0.1, 0.1, 0.1)
	m.rough = 0.42
	if kind == 0:
		var furn := _hardc(0.2, 0.18, 0.12)
		m.col = gun
		m.hbox(Vector3(0, 0.038, 0.03), Vector3(0.046, 0.075, 0.25))
		m.hbox(Vector3(0, 0.082, 0.14), Vector3(0.022, 0.014, 0.46))
		m.hcyl(Vector3(0, 0.045, 0.4), Vector3(0, 0.045, 0.58), 0.012)
		m.hcyl(Vector3(0, 0.045, 0.56), Vector3(0, 0.045, 0.64), 0.018, 0.016, 8)
		m.hbox(Vector3(0, 0.085, 0.4), Vector3(0.014, 0.045, 0.02))
		m.hcyl(Vector3(0, 0.045, -0.09), Vector3(0, 0.045, -0.24), 0.016, 0.016, 8)
		m.col = furn
		m.rough = 0.6
		m.hbox(Vector3(0, 0.045, 0.28), Vector3(0.05, 0.058, 0.26))
		m.col = poly
		m.hbox(Vector3(0, 0.025, -0.21), Vector3(0.038, 0.1, 0.12), Vector2(1, 0.75))
		m.hbox(Vector3(0, 0.022, -0.275), Vector3(0.042, 0.115, 0.018))
		m.hbox(Vector3(0, -0.05, -0.022), Vector3(0.032, 0.095, 0.042), Vector2.ONE, Vector3(0, 0, 0.028))
		m.hbox(Vector3(0, -0.075, 0.105), Vector3(0.03, 0.16, 0.062), Vector2.ONE, Vector3(0, 0, -0.035))
		m.hbox(Vector3(0, -0.02, 0.33), Vector3(0.026, 0.09, 0.03))
		# Sight.
		m.col = gun
		m.rough = 0.35
		m.hbox(Vector3(0, 0.098, 0.03), Vector3(0.03, 0.02, 0.07))
		m.hcyl(Vector3(0, 0.13, -0.02), Vector3(0, 0.13, 0.085), 0.025, 0.025, 10)
		m.col = _hardc(0.25, 0.08, 0.05)
		m.rough = 0.1
		m.hcyl(Vector3(0, 0.13, 0.084), Vector3(0, 0.13, 0.088), 0.02, 0.02, 10)
	elif kind == 1:
		var tube := _hardc(0.2, 0.23, 0.15)
		m.col = tube
		m.rough = 0.55
		m.hcyl(Vector3(0, 0, -0.5), Vector3(0, 0, 0.46), 0.05, 0.05, 12)
		m.col = _hardc(0.33, 0.29, 0.2)
		m.rough = 0.8
		m.hcyl(Vector3(0, 0, -0.26), Vector3(0, 0, 0.06), 0.057, 0.057, 12)
		m.col = _metal(0.08, 0.08, 0.08)
		m.rough = 0.5
		m.hcyl(Vector3(0, 0, -0.64), Vector3(0, 0, -0.5), 0.08, 0.052, 12)
		m.hcyl(Vector3(0, 0, 0.42), Vector3(0, 0, 0.47), 0.058, 0.058, 12)
		# The round in the muzzle.
		m.col = _hardc(0.13, 0.15, 0.1)
		m.hcyl(Vector3(0, 0, 0.46), Vector3(0, 0, 0.53), 0.04, 0.058, 10)
		m.hcyl(Vector3(0, 0, 0.53), Vector3(0, 0, 0.66), 0.058, 0.012, 10)
		m.col = poly
		m.hbox(Vector3(0, -0.1, 0.2), Vector3(0.032, 0.11, 0.042))
		m.hbox(Vector3(0, -0.095, 0.37), Vector3(0.032, 0.1, 0.038))
		m.hbox(Vector3(0, -0.055, 0.28), Vector3(0.026, 0.02, 0.22))
		m.rbox(Vector3(0, -0.062, -0.05), Vector3(0.08, 0.03, 0.13), 0.01)
		m.hbox(Vector3(0.062, 0.06, 0.12), Vector3(0.035, 0.07, 0.1))
		m.col = _hardc(0.1, 0.16, 0.2)
		m.rough = 0.1
		m.hbox(Vector3(0.062, 0.065, 0.172), Vector3(0.026, 0.045, 0.006))
	else:
		var furn := _hardc(0.3, 0.28, 0.19)
		m.col = gun
		m.hbox(Vector3(0, 0.04, 0.03), Vector3(0.046, 0.07, 0.26))
		m.hcyl(Vector3(0, 0.045, 0.46), Vector3(0, 0.045, 0.74), 0.012)
		m.hcyl(Vector3(0, 0.045, 0.72), Vector3(0, 0.045, 0.94), 0.022, 0.022, 10)
		m.col = furn
		m.rough = 0.65
		m.hbox(Vector3(0, 0.04, 0.33), Vector3(0.05, 0.055, 0.36))
		m.hbox(Vector3(0, 0.025, -0.2), Vector3(0.042, 0.1, 0.22), Vector2(1, 0.8))
		m.hbox(Vector3(0, 0.088, -0.17), Vector3(0.036, 0.03, 0.12))
		m.col = poly
		m.hbox(Vector3(0, 0.02, -0.31), Vector3(0.046, 0.12, 0.02))
		m.hbox(Vector3(0, -0.05, -0.022), Vector3(0.032, 0.095, 0.042), Vector2.ONE, Vector3(0, 0, 0.028))
		m.hbox(Vector3(0, -0.04, 0.1), Vector3(0.032, 0.09, 0.075))
		m.hcyl(Vector3(0.022, 0.005, 0.46), Vector3(0.028, -0.005, 0.24), 0.007, 0.007, 5)
		m.hcyl(Vector3(-0.022, 0.005, 0.46), Vector3(-0.028, -0.005, 0.24), 0.007, 0.007, 5)
		# Telescopic sight.
		m.col = gun
		m.rough = 0.35
		m.hbox(Vector3(0, 0.09, 0.0), Vector3(0.02, 0.03, 0.03))
		m.hbox(Vector3(0, 0.09, 0.14), Vector3(0.02, 0.03, 0.03))
		m.hcyl(Vector3(0, 0.125, -0.06), Vector3(0, 0.125, 0.22), 0.02, 0.02, 10)
		m.hcyl(Vector3(0, 0.125, 0.22), Vector3(0, 0.125, 0.3), 0.02, 0.032, 10)
		m.hcyl(Vector3(0, 0.125, -0.12), Vector3(0, 0.125, -0.06), 0.027, 0.02, 10)
		m.hbox(Vector3(0, 0.155, 0.07), Vector3(0.022, 0.03, 0.022))
		m.col = _hardc(0.1, 0.16, 0.22)
		m.rough = 0.08
		m.hcyl(Vector3(0, 0.125, 0.299), Vector3(0, 0.125, 0.302), 0.028, 0.028, 10)
	m.xf = Transform3D.IDENTITY


# --- Skeleton and poses ------------------------------------------------------

static func _r(x: float, y: float, z: float) -> Basis:
	return Basis.from_euler(Vector3(deg_to_rad(x), deg_to_rad(y), deg_to_rad(z)))


## A bone frame: y along the bone, x along the hinge axis n.
static func _limb(n: Vector3, dir: Vector3) -> Basis:
	var y := dir.normalized()
	var x := n - y * n.dot(y)
	if x.length_squared() < 1e-8:
		x = y.cross(Vector3.BACK)
	x = x.normalized()
	return Basis(x, y, x.cross(y))


static func _bind() -> Array[Transform3D]:
	var b: Array[Transform3D] = []
	b.resize(NB)
	b[B_PELVIS] = Transform3D(Basis.IDENTITY, J_HIP)
	var leg := _limb(Vector3.RIGHT, Vector3.DOWN)
	for side in 2:
		var sx := 1.0 if side == 0 else -1.0
		var o := 0 if side == 0 else 3
		b[B_THIGH_L + o] = Transform3D(leg, Vector3(J_LEG.x * sx, J_LEG.y, 0))
		b[B_SHIN_L + o] = Transform3D(leg, Vector3(J_LEG.x * sx, J_LEG.y - L_THIGH, 0))
		b[B_FOOT_L + o] = Transform3D(Basis.IDENTITY, Vector3(J_LEG.x * sx, ANKLE, 0))
		var o2 := 0 if side == 0 else 2
		var dir := Vector3(ARM_DIR.x * sx, ARM_DIR.y, 0)
		var arm := _limb(Vector3.LEFT, dir)
		var sho := Vector3(J_SHO.x * sx, J_SHO.y, 0)
		b[B_UARM_L + o2] = Transform3D(arm, sho)
		b[B_FARM_L + o2] = Transform3D(arm, sho + dir * L_UARM)
	b[B_SPINE] = Transform3D(Basis.IDENTITY, J_SPINE)
	b[B_CHEST] = Transform3D(Basis.IDENTITY, J_CHEST)
	b[B_HEAD] = Transform3D(Basis.IDENTITY, J_NECK)
	b[B_WPN] = Transform3D(Basis.IDENTITY, W_BIND)
	return b


## Two-bone reach from root to target, bending towards pole.
## Returns [joint, end, hinge axis].
static func _ik(root: Vector3, target: Vector3, l1: float, l2: float, pole: Vector3) -> Array:
	var d := target - root
	var dist := clampf(d.length(), absf(l1 - l2) + 0.02, (l1 + l2) * 0.998)
	var dn := d.normalized() if d.length_squared() > 1e-8 else Vector3.DOWN
	var a := (l1 * l1 - l2 * l2 + dist * dist) / (2.0 * dist)
	var h := sqrt(maxf(l1 * l1 - a * a, 0.0))
	var pp := pole - dn * pole.dot(dn)
	if pp.length_squared() < 1e-6:
		pp = dn.cross(Vector3.RIGHT)
	pp = pp.normalized()
	return [root + dn * a + pp * h, root + dn * dist, pp.cross(dn)]


static func _base(kind: int) -> Dictionary:
	var d := {
		"hips": Vector3(0, 0.935, 0), "hips_r": Basis.IDENTITY,
		"spine": _r(2, 0, 0), "chest": _r(3, 0, 0), "head": _r(-3, 0, 0),
		"fl": Vector3(0.13, ANKLE, 0.07), "fr": Vector3(-0.125, ANKLE, -0.06), "fl_r": _r(0, 12, 0), "fr_r": _r(0, -18, 0),
		"fl_p": Vector3(0.1, -0.87, 0), "fr_p": Vector3(-0.1, -0.87, 0), "fl_pr": Basis.IDENTITY, "fr_pr": Basis.IDENTITY, "lw": 0.0,
		"kl": Vector3(0.15, 0, 1), "kr": Vector3(-0.2, 0, 1),
		"wa": Vector3(-0.13, 0.17, 0.1), "wf": Vector3(0.34, -0.6, 0.72), "wu": Vector3(-0.25, 1, 0),
		"wfree": Transform3D.IDENTITY, "ww": 0.0,
		"hl": Vector3(0.3, -0.3, 0.1), "hr": Vector3(-0.3, -0.3, 0.1), "hlw": 0.0, "hrw": 0.0,
		"el": Vector3(0.5, -1, -0.1), "er": Vector3(-0.8, -0.7, -0.4)}
	if kind == 1:
		d["wa"] = Vector3(-0.2, 0.3, 0.0)
		d["wf"] = Vector3(0.04, 0.2, 1)
		d["wu"] = Vector3(0, 1, 0)
		d["head"] = _r(-3, 0, -7)
		d["er"] = Vector3(-0.6, -1, -0.2)
		d["el"] = Vector3(0.2, -1, 0.2)
	return d


static func _ov(base: Dictionary, o: Dictionary) -> Dictionary:
	var d := base.duplicate()
	d.merge(o, true)
	return d


static func _mix(a: Dictionary, b: Dictionary, t: float) -> Dictionary:
	var d := {}
	for key: String in a:
		var x: Variant = a[key]
		var y: Variant = b[key]
		if x is float:
			d[key] = lerpf(x, y, t)
		elif x is Vector3:
			d[key] = (x as Vector3).lerp(y, t)
		elif x is Basis:
			d[key] = Basis((x as Basis).get_rotation_quaternion().slerp((y as Basis).get_rotation_quaternion(), t))
		else:
			d[key] = (x as Transform3D).interpolate_with(y, t)
	return d


## Bone transforms (model space, metres) for a pose.
static func _solve(kind: int, sp: Dictionary) -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	out.resize(NB)
	var pw := Transform3D(sp["hips_r"], sp["hips"])
	out[B_PELVIS] = pw
	var lw: float = sp["lw"]
	for side in 2:
		var sx := 1.0 if side == 0 else -1.0
		var o := 0 if side == 0 else 3
		var f := "fl" if side == 0 else "fr"
		var hip := pw * (Vector3(J_LEG.x * sx, J_LEG.y, 0) - J_HIP)
		var tgt: Vector3 = (sp[f] as Vector3).lerp(pw * (sp[f + "_p"] as Vector3), lw)
		var fm: Basis = sp[f + "_r"]
		var fp: Basis = pw.basis * (sp[f + "_pr"] as Basis)
		var fb := Basis(fm.get_rotation_quaternion().slerp(fp.get_rotation_quaternion(), lw))
		var res := _ik(hip, tgt, L_THIGH, L_SHIN, pw.basis * (sp["kl" if side == 0 else "kr"] as Vector3))
		var knee: Vector3 = res[0]
		var ank: Vector3 = res[1]
		out[B_THIGH_L + o] = Transform3D(_limb(res[2], knee - hip), hip)
		out[B_SHIN_L + o] = Transform3D(_limb(res[2], ank - knee), knee)
		out[B_FOOT_L + o] = Transform3D(fb, ank)
	var sw := pw * Transform3D(sp["spine"], J_SPINE - J_HIP)
	var cw := sw * Transform3D(sp["chest"], J_CHEST - J_SPINE)
	out[B_SPINE] = sw
	out[B_CHEST] = cw
	out[B_HEAD] = cw * Transform3D(sp["head"], J_NECK - J_CHEST)
	var wz := (sp["wf"] as Vector3).normalized()
	var wx := (sp["wu"] as Vector3).cross(wz).normalized()
	var wb := pw.basis * Basis(wx, wz.cross(wx), wz)
	var held := Transform3D(wb, cw * (sp["wa"] as Vector3) - wb * BUTT[kind])
	var ww := held.interpolate_with(sp["wfree"], sp["ww"])
	out[B_WPN] = ww
	for side in 2:
		var sx := 1.0 if side == 0 else -1.0
		var o := 0 if side == 0 else 2
		var h := "hl" if side == 0 else "hr"
		var sho := cw * (Vector3(J_SHO.x * sx, J_SHO.y, 0) - J_CHEST)
		var grip := ww * (GRIP_L[kind] if side == 0 else GRIP_R[kind])
		var tgt := grip.lerp(cw * (sp[h] as Vector3), sp[h + "w"])
		var res := _ik(sho, tgt, L_UARM, L_FARM + L_HAND, cw.basis * (sp["el" if side == 0 else "er"] as Vector3))
		var elbow: Vector3 = res[0]
		out[B_UARM_L + o] = Transform3D(_limb(res[2], elbow - sho), sho)
		out[B_FARM_L + o] = Transform3D(_limb(res[2], (res[1] as Vector3) - elbow), elbow)
	return out


static func _up_aim(kind: int, p: float) -> Dictionary:
	var s := sin(TAU * p)
	var s2 := sin(2.0 * TAU * p)
	if kind == 1:
		return {"spine": _r(3, -5, 0), "chest": _r(4 + 0.6 * s, -8, 0), "head": _r(2, 12, -9),
			"wa": Vector3(-0.2, 0.3, 0.02), "wf": Vector3(0.01 * s, 0.006 * s2, 1), "wu": Vector3(0, 1, 0),
			"el": Vector3(0.2, -1, 0.3), "er": Vector3(-0.7, -1, -0.1)}
	return {"spine": _r(8, -9, 0), "chest": _r(12 + 0.6 * s, -15, 0), "head": _r(16, 20, 14),
		"wa": Vector3(-0.095, 0.285, 0.085), "wf": Vector3(0.007 * s, 0.005 * s2, 1), "wu": Vector3(0, 1, 0),
		"el": Vector3(0.35, -1, 0.15), "er": Vector3(-1, -0.5, -0.2)}


## Standing ready (k = 0) down to one knee (k = 1).
static func _lo_kneel(k: float) -> Dictionary:
	var e := k * k * (3.0 - 2.0 * k)
	var up := {"hips": Vector3(0, 0.885, 0.01), "hips_r": Basis.IDENTITY,
		"fl": Vector3(0.12, ANKLE, 0.18), "fr": Vector3(-0.135, ANKLE, -0.17), "fl_r": _r(0, 2, 0), "fr_r": _r(0, -32, 0),
		"kl": Vector3(0.1, 0, 1), "kr": Vector3(-0.5, 0, 1)}
	var down := {"hips": Vector3(0, 0.5, -0.1), "hips_r": _r(8, 0, 0),
		"fl": Vector3(0.13, ANKLE, 0.28), "fr": Vector3(-0.13, 0.15, -0.5), "fl_r": _r(0, 2, 0), "fr_r": _r(68, -6, 0),
		"kl": Vector3(0.1, 0.3, 1), "kr": Vector3(-0.1, -0.7, 1)}
	var d := {}
	for key: String in up:
		if up[key] is Vector3:
			d[key] = (up[key] as Vector3).lerp(down[key], e)
		else:
			d[key] = Basis((up[key] as Basis).get_rotation_quaternion().slerp((down[key] as Basis).get_rotation_quaternion(), e))
	d["fr"] = (d["fr"] as Vector3) + Vector3(0, 0.05 * sin(PI * e), 0)
	return d


static func _idle(kind: int, p: float) -> Dictionary:
	var s := sin(TAU * p)
	var breath := sin(TAU * 3.0 * p)
	var look := sin(TAU * p) * 0.75 + sin(2.0 * TAU * p + 1.0) * 0.35
	var d := _base(kind)
	d["hips"] = Vector3(0.03 * s + 0.02, 0.935 - 0.004 * absf(s), 0.004 * breath)
	d["hips_r"] = _r(0, 0, -2.0 * s)
	d["spine"] = _r(2, 0, 1.5 * s)
	d["chest"] = _r(3 + 1.3 * breath, look * 5.0, 1.0 * s)
	d["head"] = _r(-3 + 2.0 * sin(2.0 * TAU * p), look * 26.0, -7.0 if kind == 1 else 0.0)
	if kind == 1:
		d["wf"] = Vector3(0.04, 0.2 + 0.015 * breath, 1)
	else:
		d["wa"] = Vector3(-0.13, 0.17 + 0.004 * breath, 0.1)
		d["wf"] = Vector3(0.34 + 0.05 * look, -0.6 + 0.02 * breath, 0.72)
	return d


static func _run(kind: int, p: float, th: float) -> Dictionary:
	var d := _base(kind)
	var dir := Vector3(sin(th), 0, cos(th))
	var fwd := cos(th)
	for side in 2:
		var sx := 1.0 if side == 0 else -1.0
		var u := fposmod(p + (0.0 if side == 0 else 0.5), 1.0)
		var s := 0.0
		var y := ANKLE
		var pitch := 0.0
		if u < RUN_ST:
			var q := u / RUN_ST
			s = lerpf(RUN_A, -RUN_B, q)
			var lift := smoothstep(0.55, 1.0, q)
			y = ANKLE + 0.1 * lift
			pitch = lerpf(-10.0, 0.0, minf(q / 0.2, 1.0)) + 40.0 * lift
		else:
			var w := (u - RUN_ST) / (1.0 - RUN_ST)
			var e := w * w * (3.0 - 2.0 * w)
			s = lerpf(-RUN_B, RUN_A, e)
			y = ANKLE + 0.1 * (1.0 - e) + 0.3 * sin(PI * pow(w, 0.8)) * (1.0 - 0.3 * w)
			pitch = lerpf(40.0, -10.0, e) + 28.0 * sin(PI * w) * (1.0 - w)
		var f := "fl" if side == 0 else "fr"
		d[f] = Vector3(sx * 0.085, y, sx * 0.07 * absf(sin(th))) + dir * s
		d[f + "_r"] = _r(pitch * (fwd if absf(fwd) > 0.5 else 0.4), sx * 4.0, 0)
	var c := cos(TAU * p)
	var lean := Basis(Vector3(dir.z, 0, -dir.x), deg_to_rad(6.0))
	d["hips"] = Vector3(0.014 * sin(TAU * (p + 0.1)), 0.885 - 0.028 * cos(2.0 * TAU * (p - RUN_ST * 0.5)), 0)
	d["hips_r"] = lean * _r(0, -4.0 * c * fwd, 2.5 * sin(TAU * (p + 0.1)))
	d["kl"] = Vector3(0.12, 0, 1)
	d["kr"] = Vector3(-0.12, 0, 1)
	var bob := cos(2.0 * TAU * (p - RUN_ST * 0.5))
	d["spine"] = _r(6, 5.0 * c, 0)
	d["chest"] = _r(6, 6.0 * c, 0)
	d["head"] = _r(-13, -7.0 * c, 0)
	if kind == 1:
		d["wa"] = Vector3(-0.2, 0.3 + 0.008 * bob, 0.0)
		d["wf"] = Vector3(0.05, 0.22 + 0.04 * bob, 1)
		d["head"] = _r(-13, -7.0 * c, -7)
	else:
		# Port arms: weapon across the chest, muzzle up and left, pumping.
		d["wa"] = Vector3(-0.15 + 0.02 * c, 0.03 + 0.02 * bob, 0.13)
		d["wf"] = Vector3(0.62, 0.52 + 0.06 * c, 0.42)
		d["wu"] = Vector3(-0.4, 1, 0.3)
		d["el"] = Vector3(0.7, -1, -0.2)
		d["er"] = Vector3(-0.7, -0.6, -0.7)
	return d


static func _gun_down(x: float, z: float, yaw: float) -> Transform3D:
	return Transform3D(_r(0, yaw, 90), Vector3(x, 0.035, z))


## Four ways to go down. Each is a short list of key poses; the limbs are
## solved again on every frame in between.
static func _die(kind: int, mode: int, t: float) -> Dictionary:
	var st := _base(kind)
	var keys: Array = []
	match mode:
		0:
			# Knocked backwards onto the pack.
			var hit := _ov(st, {"hips": Vector3(0, 0.92, -0.07), "hips_r": _r(-8, 0, 0), "spine": _r(-10, 0, 3), "chest": _r(-14, 0, 4),
				"head": _r(18, 0, 0), "hlw": 0.5, "hrw": 0.3, "hl": Vector3(0.25, 0.1, 0.3), "hr": Vector3(-0.45, -0.1, 0.25)})
			var fall := _ov(hit, {"hips": Vector3(0, 0.6, -0.36), "hips_r": _r(-44, 0, 0), "spine": _r(-4, 0, 0), "chest": _r(4, 0, 0),
				"head": _r(24, 0, 0), "hlw": 1.0, "hrw": 1.0, "hl": Vector3(0.4, -0.2, 0.25), "hr": Vector3(-0.5, -0.25, 0.15), "ww": 0.5,
				"kl": Vector3(0.25, 0, 1), "kr": Vector3(-0.3, 0, 1), "wfree": _gun_down(0.4, 0.1, 60)})
			var lie := _ov(st, {"hips": Vector3(0, 0.14, -0.66), "hips_r": _r(-90, 0, 0), "lw": 1.0,
				"fl_p": Vector3(0.2, -0.8, 0.1), "fr_p": Vector3(-0.2, -0.6, 0.22), "fl_pr": _r(-10, 25, 0), "fr_pr": _r(25, -20, 0),
				"kl": Vector3(0.4, 0, 1), "kr": Vector3(-0.5, 0, 1), "spine": _r(9, 0, 0), "chest": _r(11, 0, 4), "head": _r(-6, 15, 0),
				"hlw": 1.0, "hrw": 1.0, "hl": Vector3(0.6, 0.3, -0.02), "hr": Vector3(-0.5, 0.0, 0.0),
				"el": Vector3(0.2, -0.4, -1), "er": Vector3(-0.2, -0.4, -1), "ww": 1.0, "wfree": _gun_down(0.62, -0.1, 155)})
			var bounce := _ov(lie, {"hips": Vector3(0, 0.18, -0.67), "chest": _r(6, 0, 4), "head": _r(8, 20, 0),
				"hl": Vector3(0.6, 0.3, 0.06), "hr": Vector3(-0.5, 0.0, 0.08)})
			var rest := _ov(lie, {"fl_p": Vector3(0.22, -0.84, -0.06), "fr_p": Vector3(-0.22, -0.5, -0.04), "kr": Vector3(-0.8, 0, 1),
				"head": _r(-22, 35, 0), "hl": Vector3(0.62, 0.25, -0.1), "hr": Vector3(-0.48, -0.08, -0.08)})
			keys = [[0.0, st, 0], [0.12, hit, 2], [0.4, fall, 0], [0.62, lie, 1], [0.72, bounce, 2], [0.86, lie, 3], [1.3, rest, 3]]
		1:
			# Drops to the knees, then onto the face.
			var hit := _ov(st, {"hips": Vector3(0, 0.9, -0.03), "spine": _r(10, 0, -3), "chest": _r(16, 0, -4), "head": _r(12, 0, 0)})
			var knees := _ov(hit, {"hips": Vector3(0, 0.5, 0.24), "hips_r": _r(12, 0, 0),
				"fl": Vector3(0.11, 0.14, -0.12), "fr": Vector3(-0.11, 0.14, -0.14), "fl_r": _r(70, 8, 0), "fr_r": _r(70, -8, 0),
				"kl": Vector3(0.1, -0.3, 1), "kr": Vector3(-0.1, -0.3, 1), "spine": _r(14, 0, 0), "chest": _r(20, 0, 0), "head": _r(18, 0, 0),
				"hlw": 1.0, "hrw": 1.0, "hl": Vector3(0.3, -0.3, 0.3), "hr": Vector3(-0.3, -0.35, 0.25), "ww": 0.7, "wfree": _gun_down(-0.35, 0.4, -20)})
			var lie := _ov(st, {"hips": Vector3(0, 0.13, 0.66), "hips_r": _r(90, 0, 0), "lw": 1.0,
				"fl_p": Vector3(0.15, -0.86, 0.05), "fr_p": Vector3(-0.24, -0.8, 0.05), "fl_pr": _r(80, 10, 0), "fr_pr": _r(80, -25, 0),
				"kl": Vector3(0.3, 0, 1), "kr": Vector3(-1, 0, 0.6), "spine": _r(-5, 0, 0), "chest": _r(-7, 0, 3), "head": _r(-18, 60, 0),
				"hlw": 1.0, "hrw": 1.0, "hl": Vector3(0.28, 0.55, 0.14), "hr": Vector3(-0.42, 0.02, 0.14),
				"el": Vector3(1, -0.2, -0.4), "er": Vector3(-1, -0.6, -0.4), "ww": 1.0, "wfree": _gun_down(-0.5, 0.95, -70)})
			var bounce := _ov(lie, {"hips": Vector3(0, 0.16, 0.67), "chest": _r(-12, 0, 3), "head": _r(-24, 40, 0)})
			keys = [[0.0, st, 0], [0.12, hit, 2], [0.42, knees, 1], [0.58, knees, 0], [0.82, lie, 1], [0.91, bounce, 2], [1.05, lie, 3], [1.3, lie, 0]]
		2:
			# Spun round and down on the right side.
			var hit := _ov(st, {"hips": Vector3(-0.03, 0.92, 0), "hips_r": _r(0, -10, 6), "spine": _r(0, -12, 8), "chest": _r(4, -16, 10),
				"head": _r(5, 10, -10)})
			var fall := _ov(hit, {"hips": Vector3(-0.27, 0.6, 0.0), "hips_r": _r(0, -25, 45), "lw": 0.4, "spine": _r(0, -5, 10),
				"chest": _r(5, -10, 5), "hlw": 1.0, "hrw": 1.0, "hl": Vector3(0.3, 0.1, 0.4), "hr": Vector3(-0.5, 0.1, 0.2), "ww": 0.6,
				"wfree": _gun_down(-0.1, 0.5, 100)})
			var lie := _ov(st, {"hips": Vector3(-0.54, 0.18, 0.02), "hips_r": _r(0, -25, 90), "lw": 1.0,
				"fr_p": Vector3(-0.12, -0.82, -0.12), "fl_p": Vector3(-0.08, -0.55, 0.4), "kl": Vector3(-0.2, 0.2, 1), "kr": Vector3(0, 0, 1),
				"spine": _r(0, -10, -5), "chest": _r(0, -22, -4), "head": _r(0, -15, 8),
				"hlw": 1.0, "hrw": 1.0, "hl": Vector3(-0.15, 0.0, 0.42), "hr": Vector3(-0.2, 0.58, 0.18),
				"el": Vector3(0.3, -0.5, 0.3), "er": Vector3(-0.2, 0, -1), "ww": 1.0, "wfree": _gun_down(-0.25, 0.6, 110)})
			var bounce := _ov(lie, {"hips": Vector3(-0.55, 0.21, 0.02), "chest": _r(0, -14, -8), "head": _r(0, -5, -6)})
			keys = [[0.0, st, 0], [0.12, hit, 2], [0.42, fall, 0], [0.68, lie, 1], [0.78, bounce, 2], [0.94, lie, 3], [1.3, lie, 0]]
		_:
			# Legs give way: sits back on the heels, then slumps over.
			var hit := _ov(st, {"hips": Vector3(0, 0.9, 0), "chest": _r(-6, 0, 0), "head": _r(-12, 0, 0)})
			var sit := _ov(hit, {"hips": Vector3(0, 0.36, -0.12), "hips_r": _r(-8, 0, 0),
				"fl": Vector3(0.13, 0.13, -0.22), "fr": Vector3(-0.13, 0.13, -0.24), "fl_r": _r(75, 10, 0), "fr_r": _r(75, -10, 0),
				"kl": Vector3(0.25, -0.2, 1), "kr": Vector3(-0.25, -0.2, 1), "spine": _r(16, 0, 0), "chest": _r(22, 0, 3), "head": _r(30, 0, 5),
				"hlw": 1.0, "hrw": 1.0, "hl": Vector3(0.28, -0.42, 0.15), "hr": Vector3(-0.28, -0.42, 0.15), "ww": 0.8,
				"wfree": _gun_down(0.1, 0.45, 80)})
			var sway := _ov(sit, {"hips": Vector3(0.03, 0.35, -0.13), "hips_r": _r(-12, 5, -6), "chest": _r(12, 0, -8), "head": _r(25, -10, -10),
				"ww": 1.0})
			var lie := _ov(st, {"hips": Vector3(0.1, 0.15, -0.32), "hips_r": _r(-88, 20, 0), "lw": 1.0,
				"fl_p": Vector3(0.34, -0.4, -0.04), "kl": Vector3(1, 0, 0.5), "fr_p": Vector3(-0.18, -0.5, 0.02), "kr": Vector3(-0.3, 0, 1),
				"fl_pr": _r(60, 40, 0), "fr_pr": _r(60, -10, 0), "spine": _r(9, 0, -6), "chest": _r(10, 0, -6), "head": _r(-15, -40, 0),
				"hlw": 1.0, "hrw": 1.0, "hl": Vector3(0.42, -0.15, -0.05), "hr": Vector3(-0.52, 0.28, -0.05),
				"el": Vector3(0.2, -0.4, -1), "er": Vector3(-0.2, -0.4, -1), "ww": 1.0, "wfree": _gun_down(0.1, 0.45, 80)})
			var bounce := _ov(lie, {"hips": Vector3(0.1, 0.18, -0.33), "chest": _r(5, 0, -6), "head": _r(0, -30, 0)})
			keys = [[0.0, st, 0], [0.1, hit, 2], [0.42, sit, 1], [0.62, sway, 3], [0.95, lie, 1], [1.04, bounce, 2], [1.2, lie, 3], [1.3, lie, 0]]
	for k in range(1, keys.size()):
		if t <= float(keys[k][0]) or k == keys.size() - 1:
			var t0: float = keys[k - 1][0]
			var u := clampf((t - t0) / (float(keys[k][0]) - t0), 0.0, 1.0)
			match int(keys[k][2]):
				1: u = u * u
				2: u = 1.0 - (1.0 - u) * (1.0 - u)
				3: u = u * u * (3.0 - 2.0 * u)
			return _mix(keys[k - 1][1], keys[k][1], u)
	return st


static func _spec(kind: int, clip: int, p: float) -> Dictionary:
	if clip == C_AIM:
		return _ov(_ov(_base(kind), _lo_kneel(0.0)), _up_aim(kind, p))
	if clip == C_IDLE:
		return _idle(kind, p)
	if clip == C_KNEEL:
		return _ov(_ov(_base(kind), _lo_kneel(p)), _up_aim(kind, 0.0))
	if clip < C_DIE:
		return _run(kind, p, float(clip - C_RUN) * PI * 0.25)
	return _die(kind, clip - C_DIE, p * DIE_T)


# --- Baking ------------------------------------------------------------------

static func _layout() -> void:
	if _rows > 0:
		return
	var at := 0
	for n in CLIP_N:
		_starts.append(at)
		at += n + 1
	_rows = at


## First row of a clip in the pose texture.
static func start(clip: int) -> int:
	_layout()
	return _starts[clip]


static func _bake(kind: int, kit: Dictionary) -> ImageTexture:
	_layout()
	var bind := _bind()
	var inv: Array[Transform3D] = []
	for b in bind:
		inv.append(b.affine_inverse())
	var img := Image.create(32, _rows, false, Image.FORMAT_RGBAH)
	var pel: Array[Transform3D] = []
	var wpn: Array[Transform3D] = []
	var row := 0
	var up_hip := Transform3D(Basis.IDENTITY, J_HIP)
	for clip in CLIP_N.size():
		var n := CLIP_N[clip]
		var prev: Array[Quaternion] = []
		for f in n + 1:
			var pose := _solve(kind, _spec(kind, clip, float(f) / float(n)))
			var hips_inv := pose[B_PELVIS].affine_inverse()
			for b in NB:
				var skin := pose[b] * inv[b]
				if b >= B_SPINE:
					skin = up_hip * hips_inv * skin
				var q := skin.basis.get_rotation_quaternion()
				if f > 0 and q.dot(prev[b]) < 0.0:
					q = -q
				if f == 0:
					prev.append(q)
				else:
					prev[b] = q
				var o := skin.origin * S
				img.set_pixel(b * 2, row, Color(o.x, o.y, o.z, 0.0))
				img.set_pixel(b * 2 + 1, row, Color(q.x, q.y, q.z, q.w))
				if b == B_PELVIS:
					pel.append(Transform3D(skin.basis, o))
				elif b == B_WPN:
					wpn.append(Transform3D(skin.basis, o))
			row += 1
	kit["pel"] = pel
	kit["wpn"] = wpn
	return ImageTexture.create_from_image(img)


static func _noise_tex() -> NoiseTexture2D:
	if _noise == null:
		var fnl := FastNoiseLite.new()
		fnl.frequency = 0.022
		fnl.fractal_octaves = 4
		_noise = NoiseTexture2D.new()
		_noise.width = 256
		_noise.height = 256
		_noise.seamless = true
		_noise.generate_mipmaps = true
		_noise.noise = fnl
	return _noise


## The model dictionary for an infantry class (0 rifleman, 1 rocket soldier,
## 2 marksman), in the shape ModelKit.unit returns.
static func unit(kind: int) -> Dictionary:
	if _kits.has(kind):
		return _kits[kind]
	var kit := {"hull": null, "turret": null, "pivot": Vector3.ZERO, "kind": kind, "height": 0.42}
	if _shader == null:
		_shader = load("res://view/shaders/soldier.gdshader")
	var mat := ShaderMaterial.new()
	mat.shader = _shader
	mat.set_shader_parameter("pose_tex", _bake(kind, kit))
	mat.set_shader_parameter("noise_tex", _noise_tex())
	mat.set_shader_parameter("rows", float(_rows))
	mat.set_shader_parameter("inv_scale", 1.0 / S)
	var mesh := _mesh(kind)
	mesh.surface_set_material(0, mat)
	kit["figure"] = mesh
	kit["muzzle"] = muzzle_at(kit, 0, 0, 0.0)
	var spots: Array[Vector3] = [Vector3.ZERO]
	kit["spots"] = spots
	_kits[kind] = kit
	return kit


## Where the muzzle is, in the figure's space, for given pose rows.
static func muzzle_at(kit: Dictionary, lo_row: int, up_row: int, twist: float) -> Vector3:
	var kind: int = kit["kind"]
	var p: Vector3 = (kit["wpn"][up_row] as Transform3D) * ((W_BIND + MUZZLE[kind]) * S)
	p = p.rotated(Vector3.UP, twist)
	return (kit["pel"][lo_row] as Transform3D) * p


# --- Playing the poses ---------------------------------------------------------

## Per-soldier animation state. battle_view feeds it what the simulation says
## and it sets the figure's shader parameters.
class Anim:
	var kit: Dictionary
	var kind: int
	var kneels: bool = true
	var time: float
	var phase: float
	var lo_a: int = SoldierKit.C_IDLE
	var lo_b: int = SoldierKit.C_IDLE
	var lo_w: float = 1.0
	var up_a: int = SoldierKit.C_IDLE
	var up_b: int = SoldierKit.C_IDLE
	var up_w: float = 1.0
	var kneel: float = 0.0
	var aim_t: float = 0.0
	var aim_yaw: float = 0.0
	var leg_yaw: float = 0.0
	var twist: float = 0.0
	var still_t: float = 1.0
	var held_t: float = 0.0
	var dead: bool = false
	var dead_t: float = 0.0
	var frozen_lo: float = 0.0
	var frozen_up: float = 0.0
	var started: bool = false

	func _init(model: Dictionary, seed_value: float) -> void:
		kit = model
		kind = model["kind"]
		time = seed_value * 17.0
		phase = seed_value
		kneels = kind != 0 or fposmod(seed_value * 7.3, 1.0) < 0.6

	func row(clip: int) -> float:
		var st := float(SoldierKit.start(clip))
		var n := float(SoldierKit.CLIP_N[clip])
		if clip == SoldierKit.C_AIM:
			return st + fposmod(time / SoldierKit.AIM_T, 1.0) * n
		if clip == SoldierKit.C_IDLE:
			return st + fposmod(time / SoldierKit.IDLE_T, 1.0) * n
		if clip == SoldierKit.C_KNEEL:
			return st + kneel * n
		if clip < SoldierKit.C_DIE:
			return st + fposmod(phase, 1.0) * n
		return st + clampf(dead_t / SoldierKit.DIE_T, 0.0, 1.0) * n

	static func _ease(w: float) -> float:
		return w * w * (3.0 - 2.0 * w)

	func _push(fig: MeshInstance3D, recoil: float) -> void:
		var ra := frozen_lo if dead else row(lo_a)
		var ua := frozen_up if dead else row(up_a)
		fig.set_instance_shader_parameter("pose_lo", Vector4(ra, row(lo_b), _ease(lo_w), twist))
		fig.set_instance_shader_parameter("pose_up", Vector4(ua, row(up_b), _ease(up_w), recoil))

	## moving: walking between cells. travel: world yaw of travel. dist: world
	## distance covered this frame. target: world yaw to what he is shooting
	## at, used when engaged. root_yaw: the yaw battle_view gave the unit root.
	func tick(fig: MeshInstance3D, dt: float, root_yaw: float, moving: bool, travel: float, dist: float, engaged: bool, target: float, recoil: float) -> void:
		if not started:
			started = true
			aim_yaw = root_yaw
			leg_yaw = root_yaw
		time += dt
		still_t = 0.0 if moving else still_t + dt
		var run := moving or still_t < 0.12
		phase += dist / SoldierKit.CYCLE
		aim_t = 1.0 if engaged else aim_t - dt
		var aiming := aim_t > 0.0
		if engaged:
			aim_yaw = lerp_angle(aim_yaw, target, 1.0 - exp(-11.0 * dt))
		elif not aiming:
			aim_yaw = lerp_angle(aim_yaw, root_yaw, 1.0 - exp(-8.0 * dt))
		var lo := SoldierKit.C_IDLE
		var up := SoldierKit.C_IDLE
		var want_leg := root_yaw
		if run:
			lo = SoldierKit.C_RUN
			up = SoldierKit.C_RUN
			want_leg = travel
			if aiming:
				var k := posmod(roundi(wrapf(travel - aim_yaw, -PI, PI) / (PI * 0.25)), 8)
				lo = SoldierKit.C_RUN + k
				want_leg = travel - float(k) * PI * 0.25
		elif aiming or kneel > 0.03:
			lo = SoldierKit.C_KNEEL
			want_leg = aim_yaw
		if aiming:
			up = SoldierKit.C_AIM
		held_t = held_t + dt if (aiming and not run) else 0.0
		var kneel_to := 1.0 if (kneels and held_t > 0.35) else 0.0
		kneel = move_toward(kneel, kneel_to, dt * 3.0)
		leg_yaw = lerp_angle(leg_yaw, want_leg, 1.0 - exp(-14.0 * dt))
		var tw := clampf(wrapf(aim_yaw - leg_yaw, -PI, PI), -0.9, 0.9) if aiming else 0.0
		twist = lerpf(twist, tw, 1.0 - exp(-16.0 * dt))
		if lo != lo_b:
			if lo_w >= 0.5:
				lo_a = lo_b
			lo_b = lo
			lo_w = 0.0
		if up != up_b:
			if up_w >= 0.5:
				up_a = up_b
			up_b = up
			up_w = 0.0
		lo_w = minf(lo_w + dt / 0.2, 1.0)
		up_w = minf(up_w + dt / 0.22, 1.0)
		fig.rotation.y = wrapf(leg_yaw - root_yaw, -PI, PI)
		_push(fig, recoil)

	## Called as a shot leaves: makes sure the weapon is up and says where the
	## muzzle is in the figure's space.
	func fire() -> Vector3:
		aim_t = 1.0
		if up_b != SoldierKit.C_AIM:
			up_a = SoldierKit.C_AIM
			up_b = SoldierKit.C_AIM
			up_w = 1.0
		return SoldierKit.muzzle_at(kit, roundi(row(lo_b)), roundi(row(SoldierKit.C_AIM)), twist)

	func die(mode: int) -> void:
		frozen_lo = row(lo_b)
		frozen_up = row(up_b)
		dead = true
		dead_t = 0.0
		lo_b = SoldierKit.C_DIE + mode
		up_b = lo_b
		lo_w = 0.0
		up_w = 0.0

	func tick_dead(fig: MeshInstance3D, dt: float) -> void:
		dead_t += dt
		lo_w = minf(lo_w + dt / 0.14, 1.0)
		up_w = lo_w
		twist *= exp(-5.0 * dt)
		_push(fig, 0.0)
