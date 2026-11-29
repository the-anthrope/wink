class_name ModelKit
extends RefCounted
## Every model in the game, built in code. Models face +Z and stand on
## y = 0. One cell is one unit across. Each model is a dictionary:
##   hull     mesh that sits on the ground
##   turret   mesh that turns on its own, or null
##   pivot    where the turret sits on the hull
##   muzzle   where shots leave, relative to the turret (or hull)
##   figure   for infantry, the mesh of one soldier
##   spots    for infantry, where each soldier stands in the cell
##   spin     for buildings, a part that rotates steadily, with spin_pos
##   height   top of the model, for bars and construction

static var _units: Dictionary = {}
static var _blds: Dictionary = {}
static var _misc: Dictionary = {}
static var _material: ShaderMaterial
static var _skirt_mat: ShaderMaterial


static func material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = load("res://view/shaders/unit.gdshader")
		var fnl := FastNoiseLite.new()
		fnl.frequency = 0.02
		fnl.fractal_octaves = 4
		var tex := NoiseTexture2D.new()
		tex.width = 256
		tex.height = 256
		tex.seamless = true
		tex.generate_mipmaps = true
		tex.noise = fnl
		_material.set_shader_parameter("noise_tex", tex)
		_material.set_shader_parameter("surf_tex", _surface_array(1024 if Stage.is_high() else 512))
	return _material


## The photographed surfaces, in the order of MeshBuilder.S_PAINT onwards.
const SURFACES: Array[String] = ["green_metal_rust", "box_profile_metal_sheet", "concrete_wall_008", "asphalt_02",
	"hessian_230", "painted_metal_shutter", "metal_plate", "blue_metal_plate"]


static func _surface_array(size: int) -> Texture2DArray:
	var images: Array[Image] = []
	for id in SURFACES:
		var tex: Texture2D = load("res://assets/surface/%s_pack.webp" % id)
		var img := tex.get_image()
		if img.is_compressed():
			img.decompress()
		img.convert(Image.FORMAT_RGBA8)
		if img.get_width() != size or img.get_height() != size:
			img.resize(size, size, Image.INTERPOLATE_LANCZOS)
		img.generate_mipmaps()
		images.append(img)
	var arr := Texture2DArray.new()
	arr.create_from_images(images)
	return arr


static func _c(r: float, g: float, b: float) -> Color:
	return MeshBuilder.fixed(r, g, b)


static func _finish(mb: MeshBuilder) -> ArrayMesh:
	var m := mb.build()
	m.surface_set_material(0, material())
	return m


static func unit(cls: int) -> Dictionary:
	if _units.has(cls):
		return _units[cls]
	var d: Dictionary
	match cls:
		Tables.U_RIFLES: d = SoldierKit.unit(0)
		Tables.U_ROCKETS: d = SoldierKit.unit(1)
		Tables.U_MARKSMEN: d = SoldierKit.unit(2)
		Tables.U_SCOUT: d = _scout()
		Tables.U_IFV: d = _ifv()
		Tables.U_TANK: d = _tank()
		_: d = _arty()
	_units[cls] = d
	return d


## A road wheel with a rounded tyre, a steel rim and a painted hub.
static func _wheel(mb: MeshBuilder, x: float, z: float, r: float, wd: float) -> void:
	var sx := signf(x)
	var tyre := _c(0.045, 0.045, 0.05)
	mb.mat(0.0, 0.92)
	mb.cyl(Vector3(x, r, z), r, r, wd * 0.6, 14, tyre, 0)
	mb.cyl(Vector3(x + wd * 0.4, r, z), r, r * 0.86, wd * 0.2, 14, tyre, 0)
	mb.cyl(Vector3(x - wd * 0.4, r, z), r * 0.86, r, wd * 0.2, 14, tyre, 0)
	# Tread blocks.
	for k in 14:
		var a := TAU * float(k) / 14.0
		mb.box(Vector3(x, r + sin(a) * r, z + cos(a) * r), Vector3(wd * 0.62, 0.012, 0.012), _c(0.03, 0.03, 0.032))
	mb.mat(0.7, 0.4)
	mb.cyl(Vector3(x + sx * wd * 0.5, r, z), r * 0.58, r * 0.5, 0.006, 10, _c(0.1, 0.1, 0.105), 0)
	mb.mat(0.3, 0.55, MeshBuilder.S_PAINT)
	mb.cyl(Vector3(x + sx * (wd * 0.5 + 0.004), r, z), r * 0.34, r * 0.24, 0.014, 8, MeshBuilder.paint(0.42), 0)


static func _lamp(mb: MeshBuilder, pos: Vector3, red: bool = false) -> void:
	mb.mat(0.5, 0.5)
	mb.box(pos, Vector3(0.05, 0.036, 0.016), _c(0.08, 0.08, 0.085))
	mb.mat(0.0, 0.3)
	var g := MeshBuilder.glow(1.0, 0.12, 0.08) if red else MeshBuilder.glow(1.0, 0.95, 0.75)
	mb.box(pos + Vector3(0, 0, -0.006 if red else 0.006), Vector3(0.038, 0.024, 0.012), g)


static func _whip(mb: MeshBuilder, base: Vector3, h: float, lean: Vector3 = Vector3.ZERO) -> void:
	mb.mat(0.6, 0.4)
	mb.cyl(base + Vector3(0, 0.012, 0), 0.008, 0.006, 0.024, 6, _c(0.06, 0.06, 0.06))
	mb.rod(base + Vector3(0, 0.02, 0), base + Vector3(0, h, 0) + lean, 0.0028, _c(0.05, 0.05, 0.05), 4, 0.0015)


static func _jerrycan(mb: MeshBuilder, c: Vector3, yaw: float = 0.0) -> void:
	var keep := mb.xf
	mb.xf = keep * Transform3D(Basis(Vector3.UP, yaw), c)
	mb.mat(0.3, 0.55, MeshBuilder.S_PAINT)
	mb.bbox(Vector3.ZERO, Vector3(0.028, 0.06, 0.045), _c(0.2, 0.24, 0.16), 0.006)
	mb.box(Vector3(0, 0.034, 0.008), Vector3(0.012, 0.01, 0.012), _c(0.1, 0.1, 0.1))
	mb.xf = keep


static func _scout() -> Dictionary:
	var mb := _mb()
	var black := _c(0.1, 0.1, 0.105)
	var glass := _c(0.14, 0.18, 0.21)
	for z: float in [-0.2, 0.22]:
		for sx: float in [-1.0, 1.0]:
			_tyre(mb, Vector3(sx * 0.17, 0.085, z), 0.085, 0.075)
	mb.mat(0.4, 0.6)
	mb.bbox(Vector3(0, 0.105, 0.0), Vector3(0.2, 0.05, 0.62), black, 0.01)
	mb.tube(Vector3(0, 0.085, -0.2), 0.016, 0.016, 0.3, 8, black, 0)
	mb.tube(Vector3(0, 0.085, 0.22), 0.016, 0.016, 0.3, 8, black, 0)
	# Armoured body: bonnet, raked screen, flat roof, sloped tail.
	mb.mat(0.35, 0.5, MeshBuilder.S_PAINT)
	mb.extrude([Vector2(-0.35, 0.13), Vector2(0.31, 0.13), Vector2(0.37, 0.19), Vector2(0.36, 0.235), Vector2(0.15, 0.255), Vector2(0.075, 0.35), Vector2(-0.3, 0.35), Vector2(-0.35, 0.31)] as Array[Vector2], 0, -0.155, 0.155, MeshBuilder.paint(0.58), 0.014)
	# Flared fenders over the wheels.
	for z: float in [-0.2, 0.22]:
		for sx: float in [-1.0, 1.0]:
			mb.extrude([Vector2(z - 0.13, 0.17), Vector2(z + 0.13, 0.17), Vector2(z + 0.1, 0.2), Vector2(z - 0.1, 0.2)] as Array[Vector2], 0, sx * 0.15, sx * 0.215, MeshBuilder.paint(0.5), 0.006)
	# Glass: two screen panes, side windows; a grille and lamps.
	var n := Vector3(0, 0.075, 0.1).normalized()
	var r := Vector3.RIGHT
	var keep := mb.xf
	mb.xf = keep * Transform3D(Basis(r, n.cross(r), n), Vector3(0, 0.302, 0.112))
	for sx: float in [-1.0, 1.0]:
		mb.mat(0.5, 0.08)
		mb.box(Vector3(sx * 0.066, 0, 0.002), Vector3(0.115, 0.085, 0.006), glass)
	mb.mat(0.4, 0.5)
	mb.box(Vector3(0, 0, 0.004), Vector3(0.016, 0.1, 0.008), black)
	mb.xf = keep
	for sx: float in [-1.0, 1.0]:
		mb.mat(0.5, 0.08)
		mb.box(Vector3(sx * 0.1555, 0.295, -0.03), Vector3(0.004, 0.06, 0.2), glass, Vector2(1.0, 0.9))
		_mark(mb, Vector3(sx * 0.155, 0.2, -0.14), Vector3.RIGHT * sx, 0.08, 0.045)
	mb.mat(0.5, 0.5, MeshBuilder.S_SHUTTER)
	mb.box(Vector3(0, 0.2, 0.366), Vector3(0.18, 0.05, 0.006), _c(0.12, 0.12, 0.125))
	_lamp(mb, Vector3(0.12, 0.215, 0.368))
	_lamp(mb, Vector3(-0.12, 0.215, 0.368))
	_lamp(mb, Vector3(0.13, 0.27, -0.352), true)
	_lamp(mb, Vector3(-0.13, 0.27, -0.352), true)
	# Chunky bull bar, spare wheel on the tail, team panel on the bonnet.
	mb.mat(0.5, 0.5, MeshBuilder.S_PAINT)
	mb.bbox(Vector3(0, 0.15, 0.39), Vector3(0.34, 0.035, 0.03), black, 0.008)
	for sx: float in [-1.0, 1.0]:
		mb.bbox(Vector3(sx * 0.1, 0.2, 0.388), Vector3(0.025, 0.09, 0.025), black, 0.006)
	_tyre(mb, Vector3(0, 0.24, -0.37), 0.07, 0.045)
	mb.mat(0.15, 0.6, MeshBuilder.S_PAINT)
	mb.box(Vector3(0, 0.2455, 0.25), Vector3(0.14, 0.003, 0.08), MeshBuilder.team(0.85), Vector2.ONE, Vector3(0, 0, 0))
	# Ring mount with a shielded machine gun.
	var tb := _mb()
	tb.mat(0.6, 0.45, MeshBuilder.S_PAINT)
	tb.lathe(Vector3.ZERO, [Vector2(0.0, 0.0), Vector2(0.095, 0.0), Vector2(0.095, 0.022), Vector2(0.075, 0.03), Vector2(0.0, 0.03)] as Array[Vector2], 18, MeshBuilder.paint(0.44))
	tb.mat(0.45, 0.5, MeshBuilder.S_PAINT)
	tb.extrude([Vector2(-0.075, 0.03), Vector2(0.075, 0.03), Vector2(0.075, 0.1), Vector2(0.05, 0.12), Vector2(-0.05, 0.12), Vector2(-0.075, 0.1)] as Array[Vector2], 2, 0.05, 0.065, MeshBuilder.paint(0.55), 0.005)
	for sx: float in [-1.0, 1.0]:
		var k2 := tb.xf
		tb.xf = k2 * Transform3D(Basis(Vector3.UP, sx * 0.45), Vector3(sx * 0.075, 0, 0.058))
		tb.extrude([Vector2(-0.007, 0.03), Vector2(0.007, 0.03), Vector2(0.007, 0.1), Vector2(-0.007, 0.1)] as Array[Vector2], 2, -0.07, 0.0, MeshBuilder.paint(0.5), 0.004)
		tb.xf = k2
	tb.mat(0.7, 0.4)
	tb.bbox(Vector3(0, 0.075, 0.0), Vector3(0.035, 0.04, 0.12), _c(0.16, 0.17, 0.17), 0.006)
	tb.lathe(Vector3(0, 0.075, 0), [Vector2(0.0, 0.06), Vector2(0.013, 0.06), Vector2(0.011, 0.24), Vector2(0.014, 0.245), Vector2(0.014, 0.27), Vector2(0.007, 0.27), Vector2(0.007, 0.255), Vector2(0.0, 0.255)] as Array[Vector2], 10, _c(0.2, 0.21, 0.21), 2)
	tb.mat(0.3, 0.6, MeshBuilder.S_PAINT)
	tb.bbox(Vector3(-0.04, 0.065, -0.005), Vector3(0.035, 0.04, 0.06), _c(0.3, 0.33, 0.26), 0.005)
	return {"hull": _finish(mb), "turret": _finish(tb), "pivot": Vector3(0, 0.35, -0.08), "muzzle": Vector3(0, 0.075, 0.27), "height": 0.48}


static func _ifv() -> Dictionary:
	var mb := _mb()
	var black := _c(0.1, 0.1, 0.105)
	for z: float in [-0.33, -0.12, 0.12, 0.33]:
		for sx: float in [-1.0, 1.0]:
			_tyre(mb, Vector3(sx * 0.2, 0.08, z), 0.08, 0.07)
			mb.mat(0.0, 1.0)
			mb.box(Vector3(sx * 0.17, 0.175, z), Vector3(0.06, 0.02, 0.18), _c(0.05, 0.05, 0.055))
	# V-shaped belly between the wheels, the upper hull above them with a
	# long sloped glacis, square sides and a sloped tail.
	mb.mat(0.4, 0.55, MeshBuilder.S_PAINT)
	mb.extrude([Vector2(-0.1, 0.055), Vector2(0.1, 0.055), Vector2(0.16, 0.13), Vector2(0.16, 0.175), Vector2(-0.16, 0.175), Vector2(-0.16, 0.13)] as Array[Vector2], 2, -0.43, 0.4, MeshBuilder.paint(0.42), 0.01)
	mb.mat(0.4, 0.5, MeshBuilder.S_PAINT)
	mb.extrude([Vector2(-0.45, 0.185), Vector2(0.33, 0.185), Vector2(0.47, 0.22), Vector2(0.47, 0.235), Vector2(0.29, 0.33), Vector2(-0.41, 0.33), Vector2(-0.455, 0.3)] as Array[Vector2], 0, -0.215, 0.215, MeshBuilder.paint(0.6), 0.014)
	# Stowage lockers on the flanks, paired team markings on them.
	for sx: float in [-1.0, 1.0]:
		for lz: float in [-0.23, 0.0]:
			mb.bbox(Vector3(sx * 0.225, 0.262, lz), Vector3(0.022, 0.06, 0.17), MeshBuilder.paint(0.52), 0.006)
		_mark(mb, Vector3(sx * 0.2362, 0.262, -0.23), Vector3.RIGHT * sx, 0.08, 0.035)
	# Trim vane on the glacis, driver's hatch, engine grille, troop hatches.
	var keep := mb.xf
	mb.xf = keep * Transform3D(Basis(Vector3.RIGHT, -1.06), Vector3(0, 0.27, 0.39))
	mb.bbox(Vector3.ZERO, Vector3(0.38, 0.1, 0.014), MeshBuilder.paint(0.55), 0.005)
	mb.xf = keep
	mb.mat(0.45, 0.5, MeshBuilder.S_PAINT)
	mb.lathe(Vector3(-0.1, 0.33, 0.2), [Vector2(0.0, 0.0), Vector2(0.045, 0.0), Vector2(0.045, 0.01), Vector2(0.038, 0.016), Vector2(0.0, 0.016)] as Array[Vector2], 14, MeshBuilder.paint(0.5))
	mb.mat(0.0, 0.2)
	for k in 3:
		mb.box(Vector3(-0.13 + 0.03 * float(k), 0.336, 0.255), Vector3(0.022, 0.014, 0.012), glass_c())
	mb.mat(0.5, 0.5, MeshBuilder.S_SHUTTER)
	mb.bbox(Vector3(0.1, 0.332, 0.19), Vector3(0.14, 0.006, 0.14), _c(0.14, 0.14, 0.145), 0.002)
	mb.mat(0.45, 0.5, MeshBuilder.S_PAINT)
	for sx: float in [-1.0, 1.0]:
		mb.bbox(Vector3(sx * 0.08, 0.333, -0.3), Vector3(0.12, 0.01, 0.16), MeshBuilder.paint(0.5), 0.004)
	mb.mat(0.15, 0.6, MeshBuilder.S_PAINT)
	mb.box(Vector3(0, 0.3315, -0.12), Vector3(0.13, 0.003, 0.08), MeshBuilder.team(0.85))
	# Rear door, lamps, exhaust shield.
	_lamp(mb, Vector3(0.14, 0.235, 0.474))
	_lamp(mb, Vector3(-0.14, 0.235, 0.474))
	_lamp(mb, Vector3(0.16, 0.25, -0.45), true)
	_lamp(mb, Vector3(-0.16, 0.25, -0.45), true)
	mb.mat(0.45, 0.5, MeshBuilder.S_PAINT)
	mb.bbox(Vector3(0, 0.25, -0.455), Vector3(0.2, 0.13, 0.012), MeshBuilder.paint(0.5), 0.004)
	mb.mat(0.6, 0.5)
	mb.bbox(Vector3(0.215, 0.3, 0.16), Vector3(0.016, 0.03, 0.2), black, 0.004)
	var tb := _mb()
	tb.mat(0.0, 0.9)
	tb.lathe(Vector3.ZERO, [Vector2(0.0, -0.004), Vector2(0.125, -0.004), Vector2(0.125, 0.012), Vector2(0.0, 0.012)] as Array[Vector2], 20, _c(0.06, 0.06, 0.065))
	tb.mat(0.4, 0.5, MeshBuilder.S_PAINT)
	tb.extrude([Vector2(-0.11, -0.13), Vector2(0.11, -0.13), Vector2(0.125, 0.04), Vector2(0.07, 0.12), Vector2(-0.07, 0.12), Vector2(-0.125, 0.04)] as Array[Vector2], 1, 0.012, 0.1, MeshBuilder.paint(0.62), 0.018)
	tb.bbox(Vector3(0, 0.055, 0.13), Vector3(0.07, 0.055, 0.045), MeshBuilder.paint(0.46), 0.01)
	tb.mat(0.7, 0.36)
	var gun := _c(0.22, 0.23, 0.22)
	tb.lathe(Vector3(0, 0.055, 0), [Vector2(0.0, 0.15), Vector2(0.018, 0.15), Vector2(0.018, 0.22), Vector2(0.011, 0.23), Vector2(0.0095, 0.43), Vector2(0.014, 0.435), Vector2(0.014, 0.475), Vector2(0.007, 0.475), Vector2(0.007, 0.46), Vector2(0.0, 0.46)] as Array[Vector2], 12, gun, 2)
	tb.tube(Vector3(0.05, 0.05, 0.2), 0.007, 0.007, 0.08, 8, gun, 2)
	# Missile launcher on the left, sight on the right, smoke dischargers.
	tb.mat(0.4, 0.5, MeshBuilder.S_PAINT)
	tb.bbox(Vector3(-0.155, 0.08, -0.01), Vector3(0.05, 0.065, 0.18), MeshBuilder.paint(0.52), 0.008)
	tb.mat(0.0, 1.0)
	for k in 2:
		tb.tube(Vector3(-0.155, 0.064 + 0.032 * float(k), 0.08), 0.012, 0.012, 0.006, 10, _c(0.03, 0.03, 0.03), 2)
	_mark(tb, Vector3(-0.1805, 0.08, -0.04), Vector3.LEFT, 0.08, 0.035)
	tb.mat(0.5, 0.5)
	tb.bbox(Vector3(0.07, 0.125, 0.0), Vector3(0.05, 0.045, 0.06), _c(0.18, 0.19, 0.19), 0.006)
	tb.mat(0.5, 0.1)
	tb.box(Vector3(0.07, 0.128, 0.031), Vector3(0.034, 0.024, 0.004), glass_c())
	_smoke_pack(tb, Vector3(0.11, 0.07, 0.06), 0.6)
	tb.mat(0.45, 0.5, MeshBuilder.S_PAINT)
	tb.lathe(Vector3(-0.03, 0.1, -0.06), [Vector2(0.0, 0.0), Vector2(0.042, 0.0), Vector2(0.042, 0.01), Vector2(0.035, 0.016), Vector2(0.0, 0.016)] as Array[Vector2], 14, MeshBuilder.paint(0.5))
	tb.mat(0.15, 0.6, MeshBuilder.S_PAINT)
	tb.box(Vector3(0.06, 0.1015, -0.09), Vector3(0.08, 0.003, 0.06), MeshBuilder.team(0.85))
	return {"hull": _finish(mb), "turret": _finish(tb), "pivot": Vector3(0, 0.33, 0.0), "muzzle": Vector3(0, 0.055, 0.475), "height": 0.54}


## One side's running gear: belt, road wheels, sprocket, idler, cleats.
static func _track(mb: MeshBuilder, sx: float) -> void:
	var x := 0.215 * sx
	var belt := _c(0.06, 0.058, 0.055)
	mb.mat(0.5, 0.6, MeshBuilder.S_TREAD)
	mb.box(Vector3(x, 0.08, 0), Vector3(0.13, 0.16, 0.76), belt, Vector2(1.0, 1.2))
	mb.mat(0.6, 0.5)
	for k in 19:
		mb.box(Vector3(x, 0.163, -0.44 + 0.049 * float(k)), Vector3(0.136, 0.008, 0.022), _c(0.1, 0.095, 0.09))
	for k in 4:
		mb.box(Vector3(x, 0.035 + 0.035 * float(k), 0.385 + 0.02 * float(k)), Vector3(0.136, 0.02, 0.01), _c(0.1, 0.095, 0.09))
	var ox := x + sx * 0.062
	for k in 6:
		var z := -0.3 + 0.12 * float(k)
		mb.mat(0.0, 0.9)
		mb.cyl(Vector3(ox, 0.062, z), 0.054, 0.054, 0.014, 12, _c(0.05, 0.05, 0.052), 0)
		mb.mat(0.4, 0.5, MeshBuilder.S_PAINT)
		mb.cyl(Vector3(ox + sx * 0.006, 0.062, z), 0.04, 0.036, 0.012, 10, MeshBuilder.paint(0.4), 0)
		mb.mat(0.7, 0.4)
		mb.cyl(Vector3(ox + sx * 0.012, 0.062, z), 0.014, 0.012, 0.01, 6, _c(0.2, 0.2, 0.2), 0)
	mb.mat(0.6, 0.5)
	mb.cyl(Vector3(ox, 0.105, -0.41), 0.045, 0.045, 0.014, 10, _c(0.14, 0.14, 0.14), 0)
	mb.cyl(Vector3(ox, 0.105, 0.41), 0.042, 0.042, 0.014, 10, _c(0.14, 0.14, 0.14), 0)


static func _tank() -> Dictionary:
	var mb := _mb()
	var black := _c(0.1, 0.1, 0.105)
	for sx: float in [-1.0, 1.0]:
		_tracks(mb, sx * 0.215, 0.13, -0.46, 0.44)
	# Lower hull between the tracks, the upper hull over them: a flat deck,
	# a steep upper glacis, a sloped tail.
	mb.mat(0.4, 0.55, MeshBuilder.S_PAINT)
	mb.extrude([Vector2(-0.44, 0.06), Vector2(0.38, 0.06), Vector2(0.47, 0.15), Vector2(-0.47, 0.15)] as Array[Vector2], 0, -0.13, 0.13, MeshBuilder.paint(0.42), 0.01)
	mb.mat(0.4, 0.5, MeshBuilder.S_PAINT)
	mb.extrude([Vector2(-0.47, 0.16), Vector2(0.47, 0.16), Vector2(0.5, 0.18), Vector2(0.26, 0.255), Vector2(-0.42, 0.255), Vector2(-0.47, 0.22)] as Array[Vector2], 0, -0.225, 0.225, MeshBuilder.paint(0.6), 0.014)
	# Short mudguards over the ends of the tracks, the runs left open.
	for sx: float in [-1.0, 1.0]:
		for ez: float in [-0.44, 0.42]:
			mb.extrude([Vector2(ez - 0.05, 0.172), Vector2(ez + 0.05, 0.172), Vector2(ez + 0.05, 0.18), Vector2(ez - 0.05, 0.18)] as Array[Vector2], 0, sx * 0.15, sx * 0.282, MeshBuilder.paint(0.5), 0.003)
	# Driver's hatch and vision blocks, engine deck grilles, exhausts.
	mb.mat(0.45, 0.5, MeshBuilder.S_PAINT)
	mb.lathe(Vector3(0, 0.255, 0.2), [Vector2(0.0, 0.0), Vector2(0.045, 0.0), Vector2(0.045, 0.01), Vector2(0.036, 0.016), Vector2(0.0, 0.016)] as Array[Vector2], 14, MeshBuilder.paint(0.5))
	mb.mat(0.0, 0.2)
	for k in 3:
		mb.box(Vector3(-0.03 + 0.03 * float(k), 0.262, 0.253), Vector3(0.022, 0.014, 0.012), glass_c())
	mb.mat(0.5, 0.5, MeshBuilder.S_SHUTTER)
	for sx: float in [-1.0, 1.0]:
		mb.bbox(Vector3(sx * 0.1, 0.256, -0.29), Vector3(0.15, 0.006, 0.2), _c(0.13, 0.13, 0.135), 0.002)
	mb.mat(0.5, 0.5)
	for sx: float in [-1.0, 1.0]:
		mb.bbox(Vector3(sx * 0.15, 0.2, -0.475), Vector3(0.1, 0.04, 0.012), black, 0.004)
	_lamp(mb, Vector3(0.17, 0.215, 0.43))
	_lamp(mb, Vector3(-0.17, 0.215, 0.43))
	_lamp(mb, Vector3(0.2, 0.22, -0.465), true)
	_lamp(mb, Vector3(-0.2, 0.22, -0.465), true)
	# Stowage bins along the deck edges.
	mb.mat(0.4, 0.5, MeshBuilder.S_PAINT)
	for sx: float in [-1.0, 1.0]:
		mb.bbox(Vector3(sx * 0.19, 0.272, -0.2), Vector3(0.06, 0.035, 0.24), MeshBuilder.paint(0.5), 0.006)
	# Turret: a low, wedge-fronted armoured box with a long bustle, sitting
	# on a dark ring; mantlet, gun with thermal sleeve and fume extractor.
	var tb := _mb()
	tb.mat(0.0, 0.9)
	tb.lathe(Vector3.ZERO, [Vector2(0.0, -0.004), Vector2(0.165, -0.004), Vector2(0.165, 0.014), Vector2(0.0, 0.014)] as Array[Vector2], 24, _c(0.05, 0.05, 0.055))
	tb.mat(0.4, 0.5, MeshBuilder.S_PAINT)
	tb.extrude([Vector2(-0.17, -0.32), Vector2(0.17, -0.32), Vector2(0.2, -0.14), Vector2(0.21, 0.05), Vector2(0.12, 0.21), Vector2(-0.12, 0.21), Vector2(-0.21, 0.05), Vector2(-0.2, -0.14)] as Array[Vector2], 1, 0.012, 0.112, MeshBuilder.paint(0.64), 0.022)
	tb.bbox(Vector3(0, 0.064, 0.225), Vector3(0.13, 0.08, 0.06), MeshBuilder.paint(0.46), 0.016)
	tb.mat(0.7, 0.36, MeshBuilder.S_PAINT)
	var gun := _c(0.27, 0.29, 0.24)
	tb.lathe(Vector3(0, 0.064, 0), [Vector2(0.0, 0.24), Vector2(0.032, 0.24), Vector2(0.032, 0.32), Vector2(0.024, 0.33), Vector2(0.023, 0.5), Vector2(0.032, 0.51), Vector2(0.032, 0.6), Vector2(0.023, 0.61), Vector2(0.02, 0.87), Vector2(0.024, 0.875), Vector2(0.024, 0.91), Vector2(0.012, 0.91), Vector2(0.012, 0.88), Vector2(0.0, 0.88)] as Array[Vector2], 20, gun, 2)
	tb.mat(0.6, 0.45)
	tb.tube(Vector3(0.05, 0.07, 0.25), 0.008, 0.008, 0.06, 8, black, 2)
	# Commander's cupola with vision blocks, loader's hatch, gunner's sight.
	tb.mat(0.45, 0.5, MeshBuilder.S_PAINT)
	tb.lathe(Vector3(0.085, 0.112, -0.09), [Vector2(0.0, 0.0), Vector2(0.06, 0.0), Vector2(0.058, 0.032), Vector2(0.046, 0.042), Vector2(0.0, 0.042)] as Array[Vector2], 16, MeshBuilder.paint(0.52))
	tb.mat(0.0, 0.2)
	for k in 5:
		var a := -PI * 0.5 + PI * float(k) / 4.0 + PI * 0.5
		tb.box(Vector3(0.085 + sin(a) * 0.057, 0.13, -0.09 + cos(a) * 0.057), Vector3(0.018, 0.012, 0.012), glass_c())
	tb.mat(0.45, 0.5, MeshBuilder.S_PAINT)
	tb.lathe(Vector3(-0.085, 0.112, -0.11), [Vector2(0.0, 0.0), Vector2(0.048, 0.0), Vector2(0.048, 0.008), Vector2(0.04, 0.014), Vector2(0.0, 0.014)] as Array[Vector2], 14, MeshBuilder.paint(0.5))
	tb.mat(0.5, 0.5)
	tb.bbox(Vector3(-0.1, 0.135, 0.08), Vector3(0.065, 0.05, 0.065), _c(0.18, 0.19, 0.19), 0.008)
	tb.mat(0.5, 0.1)
	tb.box(Vector3(-0.1, 0.138, 0.114), Vector3(0.045, 0.026, 0.004), glass_c())
	_smoke_pack(tb, Vector3(0.19, 0.08, 0.04), 0.9)
	_smoke_pack(tb, Vector3(-0.19, 0.08, 0.04), -0.9)
	# Bustle rack with rolled tarpaulin and a box, ID panel and markings.
	tb.mat(0.5, 0.5, MeshBuilder.S_PAINT)
	tb.bbox(Vector3(0, 0.03, -0.355), Vector3(0.34, 0.012, 0.07), MeshBuilder.paint(0.4), 0.003)
	for sx: float in [-1.0, 1.0]:
		tb.bbox(Vector3(sx * 0.17, 0.055, -0.355), Vector3(0.014, 0.05, 0.07), MeshBuilder.paint(0.4), 0.003)
	tb.mat(0.0, 0.95, MeshBuilder.S_FABRIC)
	tb.tube(Vector3(0.05, 0.06, -0.35), 0.026, 0.026, 0.2, 10, _c(0.36, 0.34, 0.24), 0)
	tb.mat(0.3, 0.6, MeshBuilder.S_PAINT)
	tb.bbox(Vector3(-0.11, 0.055, -0.35), Vector3(0.07, 0.045, 0.05), _c(0.3, 0.33, 0.25), 0.006)
	tb.mat(0.15, 0.6, MeshBuilder.S_PAINT)
	tb.box(Vector3(-0.02, 0.1135, -0.2), Vector3(0.16, 0.003, 0.11), MeshBuilder.team(0.85))
	for sx: float in [-1.0, 1.0]:
		_mark(tb, Vector3(sx * 0.2005, 0.065, -0.2), Vector3.RIGHT * sx, 0.09, 0.04)
	return {"hull": _finish(mb), "turret": _finish(tb), "pivot": Vector3(0, 0.255, -0.04), "muzzle": Vector3(0, 0.064, 0.91), "height": 0.5}


static func _arty() -> Dictionary:
	var mb := _mb()
	var black := _c(0.1, 0.1, 0.105)
	var steel := _c(0.24, 0.25, 0.25)
	for z: float in [-0.33, -0.15, 0.29]:
		for sx: float in [-1.0, 1.0]:
			_tyre(mb, Vector3(sx * 0.19, 0.085, z), 0.085, 0.075)
	# Ladder chassis: two rails, cross-members, axles with differentials.
	mb.mat(0.5, 0.6)
	for sx: float in [-1.0, 1.0]:
		mb.bbox(Vector3(sx * 0.085, 0.14, -0.02), Vector3(0.035, 0.05, 0.92), black, 0.006)
	for z: float in [-0.33, -0.15, 0.29]:
		mb.tube(Vector3(0, 0.085, z), 0.016, 0.016, 0.34, 8, black, 0)
		mb.bbox(Vector3(0, 0.085, z), Vector3(0.07, 0.06, 0.06), steel, 0.01)
	mb.mat(0.6, 0.4)
	mb.tube(Vector3(0.15, 0.13, 0.07), 0.045, 0.045, 0.14, 14, _c(0.3, 0.31, 0.3), 2)
	# Mudguards and a tread-plate bed behind the cab.
	mb.mat(0.35, 0.5, MeshBuilder.S_PAINT)
	for sx: float in [-1.0, 1.0]:
		mb.bbox(Vector3(sx * 0.19, 0.188, -0.24), Vector3(0.09, 0.012, 0.36), MeshBuilder.paint(0.44), 0.004)
		mb.extrude([Vector2(0.18, 0.175), Vector2(0.4, 0.175), Vector2(0.38, 0.2), Vector2(0.2, 0.2)] as Array[Vector2], 0, sx * 0.15, sx * 0.235, MeshBuilder.paint(0.5), 0.005)
	mb.mat(0.5, 0.5, MeshBuilder.S_TREAD)
	mb.bbox(Vector3(0, 0.185, -0.17), Vector3(0.36, 0.022, 0.6), _c(0.3, 0.31, 0.3), 0.004)
	# Cab: raked screen, low roof, doors with team markings.
	mb.mat(0.35, 0.5, MeshBuilder.S_PAINT)
	mb.extrude([Vector2(0.17, 0.165), Vector2(0.46, 0.165), Vector2(0.465, 0.29), Vector2(0.415, 0.4), Vector2(0.19, 0.405), Vector2(0.17, 0.38)] as Array[Vector2], 0, -0.19, 0.19, MeshBuilder.paint(0.6), 0.014)
	var n := Vector3(0, 0.05, 0.11).normalized()
	var keep := mb.xf
	mb.xf = keep * Transform3D(Basis(Vector3.RIGHT, n.cross(Vector3.RIGHT), n), Vector3(0, 0.345, 0.441))
	for sx: float in [-1.0, 1.0]:
		mb.mat(0.5, 0.08)
		mb.box(Vector3(sx * 0.08, 0, 0.002), Vector3(0.14, 0.085, 0.006), glass_c())
	mb.xf = keep
	for sx: float in [-1.0, 1.0]:
		mb.mat(0.5, 0.08)
		mb.box(Vector3(sx * 0.1905, 0.33, 0.33), Vector3(0.004, 0.07, 0.14), glass_c())
		_mark(mb, Vector3(sx * 0.1905, 0.235, 0.33), Vector3.RIGHT * sx, 0.08, 0.04)
	mb.mat(0.5, 0.5, MeshBuilder.S_SHUTTER)
	mb.box(Vector3(0, 0.22, 0.466), Vector3(0.22, 0.07, 0.006), _c(0.12, 0.12, 0.125))
	mb.mat(0.5, 0.5, MeshBuilder.S_PAINT)
	mb.bbox(Vector3(0, 0.155, 0.475), Vector3(0.4, 0.04, 0.035), black, 0.008)
	_lamp(mb, Vector3(0.15, 0.2, 0.468))
	_lamp(mb, Vector3(-0.15, 0.2, 0.468))
	_lamp(mb, Vector3(0.16, 0.2, -0.49), true)
	_lamp(mb, Vector3(-0.16, 0.2, -0.49), true)
	mb.mat(0.15, 0.6, MeshBuilder.S_PAINT)
	mb.box(Vector3(0, 0.4065, 0.29), Vector3(0.14, 0.003, 0.1), MeshBuilder.team(0.85))
	# Stabiliser jacks at the tail.
	mb.mat(0.6, 0.45, MeshBuilder.S_PAINT)
	for sx: float in [-1.0, 1.0]:
		mb.bbox(Vector3(sx * 0.17, 0.12, -0.45), Vector3(0.04, 0.12, 0.04), steel, 0.006)
		mb.tube(Vector3(sx * 0.17, 0.03, -0.45), 0.035, 0.035, 0.016, 12, black)
	# The launcher: a turntable, paired elevation arms and rams, and a
	# framed pack of tubes with dark mouths.
	var tb := _mb()
	tb.mat(0.6, 0.45, MeshBuilder.S_PAINT)
	tb.lathe(Vector3.ZERO, [Vector2(0.0, 0.0), Vector2(0.13, 0.0), Vector2(0.13, 0.022), Vector2(0.11, 0.032), Vector2(0.0, 0.032)] as Array[Vector2], 24, MeshBuilder.paint(0.42))
	var pack := Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-24.0)), Vector3(0, 0.12, -0.12))
	tb.mat(0.4, 0.5, MeshBuilder.S_PAINT)
	for sx: float in [-1.0, 1.0]:
		tb.extrude([Vector2(-0.07, 0.03), Vector2(0.05, 0.03), Vector2(0.015, 0.135), Vector2(-0.035, 0.135)] as Array[Vector2], 0, sx * 0.15, sx * 0.175, MeshBuilder.paint(0.5), 0.006, Vector3(0, 0, -0.12))
		tb.mat(0.6, 0.4)
		tb.tube(Vector3(sx * 0.165, 0.12, -0.12), 0.03, 0.03, 0.05, 14, steel, 0)
		tb.mat(0.85, 0.25)
		tb.pipe(Vector3(sx * 0.09, 0.035, 0.08), pack * Vector3(sx * 0.09, -0.01, 0.26), 0.011, _c(0.7, 0.71, 0.72), 8)
		tb.mat(0.5, 0.5, MeshBuilder.S_PAINT)
		tb.pipe(Vector3(sx * 0.09, 0.03, 0.06), Vector3(sx * 0.09, 0.07, 0.11), 0.018, steel, 8)
		tb.mat(0.4, 0.5, MeshBuilder.S_PAINT)
	var kp := tb.xf
	tb.xf = kp * pack
	tb.mat(0.45, 0.5, MeshBuilder.S_PAINT)
	tb.bbox(Vector3(0, 0.0, 0.24), Vector3(0.36, 0.016, 0.54), MeshBuilder.paint(0.46), 0.004)
	for ix in 5:
		for iy in 2:
			var tc := Vector3(-0.128 + 0.064 * float(ix), 0.039 + 0.062 * float(iy), 0.0)
			tb.mat(0.4, 0.5, MeshBuilder.S_PAINT)
			tb.lathe(tc, [Vector2(0.0, -0.02), Vector2(0.029, -0.02), Vector2(0.029, 0.5), Vector2(0.02, 0.5), Vector2(0.02, 0.485), Vector2(0.0, 0.485)] as Array[Vector2], 12, MeshBuilder.paint(0.56), 2)
			tb.mat(0.0, 1.0)
			tb.lathe(tc, [Vector2(0.0195, 0.501), Vector2(0.0195, 0.44), Vector2(0.0, 0.44)] as Array[Vector2], 12, _c(0.025, 0.025, 0.025), 2)
	# End plates round the tube mouths front and back, rails along the
	# corners, a box cradle under the pack, team panels on its sides.
	tb.mat(0.45, 0.5, MeshBuilder.S_PAINT)
	for ez: float in [-0.012, 0.478]:
		tb.bbox(Vector3(0, 0.068, ez), Vector3(0.33, 0.128, 0.016), MeshBuilder.paint(0.42), 0.004)
	for sx: float in [-1.0, 1.0]:
		for sy: float in [0.0, 0.135]:
			tb.bbox(Vector3(sx * 0.168, sy + 0.004, 0.24), Vector3(0.024, 0.024, 0.52), MeshBuilder.paint(0.44), 0.005)
		tb.bbox(Vector3(sx * 0.168, 0.068, 0.24), Vector3(0.008, 0.11, 0.46), MeshBuilder.paint(0.48), 0.003)
		_mark(tb, Vector3(sx * 0.1725, 0.068, 0.3), Vector3.RIGHT * sx, 0.16, 0.07, 0.8)
	tb.bbox(Vector3(0, -0.03, 0.16), Vector3(0.16, 0.05, 0.34), MeshBuilder.paint(0.4), 0.008)
	tb.xf = kp
	return {"hull": _finish(mb), "turret": _finish(tb), "pivot": Vector3(0, 0.196, -0.17), "muzzle": pack * Vector3(0, 0.07, 0.5), "height": 0.62}


# --- Buildings ---------------------------------------------------------------

static func building(type: int) -> Dictionary:
	if _blds.has(type):
		return _blds[type]
	var d: Dictionary
	match type:
		Tables.B_HQ: d = _hq()
		Tables.B_POWER: d = _power()
		Tables.B_BARRACKS: d = _barracks()
		Tables.B_WORKS: d = _works()
		Tables.B_LAB: d = _lab()
		Tables.B_BUNKER: d = _bunker()
		Tables.B_TURRET: d = _at_gun()
		Tables.B_WALL: d = WallKit.model()
		Tables.B_TOWER: d = _tower()
		Tables.B_POST: d = _post()
		_: d = _depot()
	_blds[type] = d
	return d


const PAD_Y := 0.05  ## Top of the concrete pad every large building stands on.


static func _skirt_material() -> ShaderMaterial:
	if _skirt_mat == null:
		_skirt_mat = ShaderMaterial.new()
		_skirt_mat.shader = load("res://view/shaders/skirt.gdshader")
		_skirt_mat.render_priority = -1
	return _skirt_mat


## Finishes a building hull. skirt > 0 adds a second surface: a ring of
## trodden, darkened earth sloping from the edge of a footprint that many
## cells wide down into the ground, so the building sits in the terrain
## instead of on it.
static func _finish_building(mb: MeshBuilder, skirt: float = 0.0, round_skirt: bool = false) -> ArrayMesh:
	var m := _finish(mb)
	if skirt <= 0.0:
		return m
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 48 if round_skirt else 72
	var inner: Array[Vector3] = []
	var outer: Array[Vector3] = []
	var h := skirt * 0.5
	for i in n:
		var t := float(i) / float(n)
		var p: Vector3
		if round_skirt:
			p = Vector3(cos(t * TAU), 0, sin(t * TAU)) * h
		else:
			# Walk round the square with slightly rounded corners.
			var a := t * TAU
			var c := cos(a)
			var s := sin(a)
			var k := 1.0 / maxf(absf(c), absf(s))
			p = Vector3(c, 0, s) * h * lerpf(k, 1.0, 0.06)
		# A narrow band of gently varying width; the shader breaks its edge.
		var a2 := t * TAU
		var wob := 1.0 + 0.25 * sin(a2 * 3.0 + 0.7) + 0.15 * sin(a2 * 7.0 + 2.1)
		inner.append(p * 0.985 + Vector3(0, 0.03, 0))
		outer.append(p + p.normalized() * (0.13 + 0.05 * skirt) * wob + Vector3(0, -0.04, 0))
	for i in n:
		var j := (i + 1) % n
		for v: Array in [[inner[i], 1.0], [inner[j], 1.0], [outer[j], 0.0], [inner[i], 1.0], [outer[j], 0.0], [outer[i], 0.0]]:
			st.set_color(Color(1, 1, 1, v[1]))
			st.set_normal(Vector3.UP)
			st.add_vertex(v[0])
	st.set_material(_skirt_material())
	st.commit(m)
	return m


## Points the builder at a wall: x runs along it, y is up, z comes out of
## it. Returns the transform to put back afterwards.
static func _on_wall(mb: MeshBuilder, pos: Vector3, out: Vector3) -> Transform3D:
	var keep := mb.xf
	var r := Vector3.UP.cross(out).normalized()
	mb.xf = keep * Transform3D(Basis(r, Vector3.UP, out), pos)
	return keep


static func _pad(mb: MeshBuilder, size: float, shade: float = 0.36) -> void:
	var s := size - 0.1
	mb.mat(0.0, 0.88, MeshBuilder.S_ASPHALT)
	mb.bbox(Vector3(0, PAD_Y * 0.5, 0), Vector3(s, PAD_Y, s), _c(shade, shade, shade * 0.98), 0.012)
	# A low kerb round the slab, only a little paler, flush with it.
	mb.mat(0.0, 0.85, MeshBuilder.S_CONCRETE)
	var kerb := _c(shade + 0.06, shade + 0.06, shade + 0.05)
	for sgn: float in [-1.0, 1.0]:
		mb.bbox(Vector3(0, PAD_Y * 0.5 + 0.002, sgn * (s * 0.5 - 0.02)), Vector3(s, PAD_Y + 0.004, 0.04), kerb, 0.006)
		mb.bbox(Vector3(sgn * (s * 0.5 - 0.02), PAD_Y * 0.5 + 0.002, 0), Vector3(0.04, PAD_Y + 0.004, s - 0.08), kerb, 0.006)
	# Expansion joints across the slab.
	mb.mat(0.0, 0.9, MeshBuilder.S_ASPHALT)
	var nj := int(s / 0.5)
	for k in range(1, nj):
		var t := -s * 0.5 + s * float(k) / float(nj)
		mb.box(Vector3(t, PAD_Y + 0.0006, 0), Vector3(0.008, 0.0012, s - 0.1), _c(shade * 0.7, shade * 0.7, shade * 0.69))
		mb.box(Vector3(0, PAD_Y + 0.0006, t), Vector3(s - 0.1, 0.0012, 0.008), _c(shade * 0.7, shade * 0.7, shade * 0.69))


## A painted line on a pad, from a to b.
static func _line(mb: MeshBuilder, a: Vector3, b: Vector3, width: float, col: Color) -> void:
	mb.mat(0.0, 0.7, MeshBuilder.S_ASPHALT)
	var mid := (a + b) * 0.5
	var d := b - a
	var keep := mb.xf
	mb.xf = keep * Transform3D(Basis(Vector3.UP, atan2(d.x, d.z)), mid)
	mb.box(Vector3(0, 0.003, 0), Vector3(width, 0.006, d.length()), col)
	mb.xf = keep


static func _hazard(mb: MeshBuilder, a: Vector3, b: Vector3, width: float, height: float) -> void:
	mb.mat(0.0, 0.6, MeshBuilder.S_PAINT)
	var d := b - a
	var n := maxi(2, int(d.length() / 0.07))
	var keep := mb.xf
	mb.xf = keep * Transform3D(Basis(Vector3.UP, atan2(d.x, d.z)), a)
	for i in n:
		var col := _c(0.92, 0.7, 0.08) if i % 2 == 0 else _c(0.07, 0.07, 0.07)
		mb.box(Vector3(0, 0, (float(i) + 0.5) * d.length() / float(n)), Vector3(width, height, d.length() / float(n)), col)
	mb.xf = keep


## A window standing proud of the wall: dark frame, sill, mullions and a
## pane that is either lit from inside or dark, reflecting the sky.
static func _window(mb: MeshBuilder, pos: Vector3, out: Vector3, w: float, h: float, lit: bool = false, panes: int = 1, warm: bool = false) -> void:
	var keep := _on_wall(mb, pos, out)
	var fr := _c(0.1, 0.105, 0.115)
	var t := 0.018
	var d := 0.034
	mb.mat(0.5, 0.45)
	mb.box(Vector3(0, h * 0.5 + t * 0.5, d * 0.5), Vector3(w + t * 2.0, t, d), fr)
	mb.box(Vector3(0, -h * 0.5 - t * 0.5, d * 0.65), Vector3(w + t * 3.0, t, d * 1.3), _c(0.5, 0.5, 0.48))
	for sx: float in [-1.0, 1.0]:
		mb.box(Vector3(sx * (w * 0.5 + t * 0.5), 0, d * 0.5), Vector3(t, h, d), fr)
	for k in range(1, panes):
		mb.box(Vector3(-w * 0.5 + w * float(k) / float(panes), 0, d * 0.35), Vector3(t * 0.6, h, d * 0.7), fr)
	if lit:
		mb.mat(0.0, 0.2)
		var g := MeshBuilder.glow(1.0, 0.8, 0.5) if warm else MeshBuilder.glow(0.62, 0.8, 0.95)
		mb.box(Vector3(0, 0, 0.005), Vector3(w, h, 0.01), g)
	else:
		mb.mat(0.75, 0.07)
		mb.box(Vector3(0, 0, 0.005), Vector3(w, h, 0.01), _c(0.06, 0.09, 0.12))
	mb.xf = keep


## A personnel door: pos is the middle of the threshold.
static func _door(mb: MeshBuilder, pos: Vector3, out: Vector3, col: Color, w: float = 0.15, h: float = 0.29, lamp: bool = true) -> void:
	var keep := _on_wall(mb, pos, out)
	var fr := _c(0.1, 0.105, 0.115)
	mb.mat(0.5, 0.45)
	mb.box(Vector3(0, h + 0.01, 0.018), Vector3(w + 0.05, 0.022, 0.036), fr)
	for sx: float in [-1.0, 1.0]:
		mb.box(Vector3(sx * (w * 0.5 + 0.012), h * 0.5, 0.018), Vector3(0.022, h, 0.036), fr)
	mb.mat(0.3, 0.5, MeshBuilder.S_PANEL)
	mb.box(Vector3(0, h * 0.5, 0.008), Vector3(w, h, 0.016), col)
	mb.mat(0.75, 0.07)
	mb.box(Vector3(0, h * 0.72, 0.018), Vector3(w * 0.5, h * 0.2, 0.006), _c(0.06, 0.09, 0.12))
	mb.mat(0.8, 0.3)
	mb.box(Vector3(w * 0.36, h * 0.46, 0.022), Vector3(0.012, 0.03, 0.012), _c(0.6, 0.6, 0.6))
	mb.mat(0.0, 0.85, MeshBuilder.S_CONCRETE)
	mb.bbox(Vector3(0, 0.012, 0.07), Vector3(w + 0.1, 0.024, 0.14), _c(0.55, 0.55, 0.53), 0.006)
	if lamp:
		mb.mat(0.4, 0.5)
		mb.box(Vector3(0, h + 0.05, 0.03), Vector3(0.06, 0.02, 0.05), fr)
		mb.mat(0.0, 0.3)
		mb.box(Vector3(0, h + 0.037, 0.035), Vector3(0.045, 0.008, 0.035), MeshBuilder.glow(1.0, 0.85, 0.55))
	mb.xf = keep


## A roller-shutter vehicle door with a steel frame, hazard stripes on the
## jambs and bollards. pos is the middle of the threshold.
static func _shutter(mb: MeshBuilder, pos: Vector3, out: Vector3, w: float, h: float, open: float = 0.0) -> void:
	var keep := _on_wall(mb, pos, out)
	var steel := _c(0.16, 0.17, 0.18)
	mb.mat(0.6, 0.45, MeshBuilder.S_PAINT)
	mb.bbox(Vector3(0, h + 0.035, 0.03), Vector3(w + 0.14, 0.07, 0.07), steel, 0.01)
	for sx: float in [-1.0, 1.0]:
		mb.bbox(Vector3(sx * (w * 0.5 + 0.035), h * 0.5, 0.03), Vector3(0.07, h, 0.06), steel, 0.008)
		for k in 4:
			var col := _c(0.92, 0.7, 0.08) if k % 2 == 0 else _c(0.07, 0.07, 0.07)
			mb.mat(0.0, 0.6, MeshBuilder.S_PAINT)
			mb.box(Vector3(sx * (w * 0.5 + 0.035), 0.03 + 0.06 * float(k), 0.062), Vector3(0.072, 0.06, 0.006), col)
		# Bollard guarding the jamb.
		mb.mat(0.3, 0.5, MeshBuilder.S_PAINT)
		mb.cyl(Vector3(sx * (w * 0.5 + 0.06), 0.06, 0.2), 0.022, 0.022, 0.12, 8, _c(0.9, 0.68, 0.08))
		mb.cyl(Vector3(sx * (w * 0.5 + 0.06), 0.125, 0.2), 0.024, 0.018, 0.012, 8, _c(0.08, 0.08, 0.08))
	var shut_h := h * (1.0 - open)
	mb.mat(0.35, 0.5, MeshBuilder.S_SHUTTER)
	mb.box(Vector3(0, h - shut_h * 0.5, 0.012), Vector3(w, shut_h, 0.02), _c(0.42, 0.44, 0.46))
	mb.mat(0.4, 0.5)
	mb.box(Vector3(0, h - shut_h + 0.012, 0.02), Vector3(w, 0.024, 0.03), _c(0.9, 0.68, 0.08))
	if open > 0.0:
		mb.mat(0.0, 1.0)
		mb.box(Vector3(0, (h - shut_h) * 0.5, 0.004), Vector3(w, h - shut_h, 0.008), _c(0.015, 0.015, 0.018))
	mb.xf = keep


## A rooftop air-handling unit with a fan grille on top.
static func _ac(mb: MeshBuilder, base: Vector3, s: float = 1.0, yaw: float = 0.0) -> void:
	var keep := mb.xf
	mb.xf = keep * Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(s, s, s)), base)
	mb.mat(0.4, 0.45, MeshBuilder.S_PANEL)
	mb.bbox(Vector3(0, 0.07, 0), Vector3(0.24, 0.11, 0.16), _c(0.58, 0.59, 0.59), 0.008)
	mb.mat(0.5, 0.5)
	for sx: float in [-1.0, 1.0]:
		mb.box(Vector3(sx * 0.09, 0.008, 0), Vector3(0.03, 0.016, 0.17), _c(0.22, 0.22, 0.23))
	# Coil louvres down the front.
	mb.mat(0.5, 0.5, MeshBuilder.S_SHUTTER)
	mb.box(Vector3(0, 0.07, 0.0805), Vector3(0.2, 0.07, 0.003), _c(0.3, 0.31, 0.32))
	# Two fans recessed in raised collars, blades under a sparse guard.
	for sx: float in [-0.055, 0.055]:
		var c := Vector3(sx, 0.125, 0)
		mb.mat(0.4, 0.45)
		mb.lathe(c, [Vector2(0.036, 0.0), Vector2(0.05, 0.0), Vector2(0.05, 0.014), Vector2(0.042, 0.014), Vector2(0.042, 0.003), Vector2(0.0, 0.003)] as Array[Vector2], 14, _c(0.5, 0.51, 0.51))
		mb.mat(0.5, 0.5)
		for k in 4:
			var a := TAU * float(k) / 4.0 + 0.4
			var keep2 := mb.xf
			mb.xf = mb.xf * Transform3D(Basis(Vector3.UP, a) * Basis(Vector3.RIGHT, 0.35), c + Vector3(cos(a), 0, -sin(a)) * 0.0 + Vector3(0, 0.007, 0))
			mb.box(Vector3(0.02, 0, 0), Vector3(0.034, 0.003, 0.014), _c(0.2, 0.2, 0.21))
			mb.xf = keep2
		mb.tube(c + Vector3(0, 0.008, 0), 0.009, 0.009, 0.008, 8, _c(0.3, 0.3, 0.31))
		mb.mat(0.7, 0.4)
		for gz: float in [-0.018, 0.018]:
			mb.box(c + Vector3(0, 0.013, gz), Vector3(0.088, 0.003, 0.003), _c(0.42, 0.42, 0.43))
	mb.xf = keep


static func _vent(mb: MeshBuilder, base: Vector3, r: float = 0.03, h: float = 0.08) -> void:
	mb.mat(0.8, 0.35)
	mb.cyl(base + Vector3(0, h * 0.5, 0), r, r, h, 8, _c(0.55, 0.56, 0.57))
	mb.cyl(base + Vector3(0, h + 0.012, 0), r * 1.6, r * 0.6, 0.024, 8, _c(0.42, 0.43, 0.44))


static func _pipe(mb: MeshBuilder, pts: Array[Vector3], r: float, col: Color) -> void:
	mb.mat(0.75, 0.35)
	for i in pts.size() - 1:
		mb.rod(pts[i], pts[i + 1], r, col, 6)


## Rails and rungs up a wall. base is the foot, out is away from the wall.
static func _ladder(mb: MeshBuilder, base: Vector3, out: Vector3, h: float) -> void:
	var keep := _on_wall(mb, base, out)
	var steel := _c(0.32, 0.33, 0.34)
	mb.mat(0.7, 0.4)
	for sx: float in [-1.0, 1.0]:
		mb.box(Vector3(sx * 0.032, h * 0.5, 0.02), Vector3(0.009, h, 0.009), steel)
	var n := int(h / 0.055)
	for k in n:
		mb.box(Vector3(0, 0.04 + 0.055 * float(k), 0.02), Vector3(0.064, 0.006, 0.006), steel)
	mb.xf = keep


static func _rail(mb: MeshBuilder, a: Vector3, b: Vector3, h: float = 0.085, col: Color = Color(0, 0, 0, 0)) -> void:
	if col.a == 0.0:
		col = _c(0.2, 0.21, 0.22)
	mb.mat(0.7, 0.4)
	var n := maxi(1, int(a.distance_to(b) / 0.18))
	for k in n + 1:
		var p := a.lerp(b, float(k) / float(n))
		mb.box(p + Vector3(0, h * 0.5, 0), Vector3(0.01, h, 0.01), col)
	mb.rod(a + Vector3(0, h, 0), b + Vector3(0, h, 0), 0.006, col, 4)
	mb.rod(a + Vector3(0, h * 0.5, 0), b + Vector3(0, h * 0.5, 0), 0.004, col, 4)


## A low wall round the edge of a flat roof. c is the middle of the roof.
static func _parapet(mb: MeshBuilder, c: Vector3, sx: float, sz: float, col: Color, h: float = 0.05, t: float = 0.035) -> void:
	for sgn: float in [-1.0, 1.0]:
		mb.bbox(c + Vector3(0, h * 0.5, sgn * (sz * 0.5 - t * 0.5)), Vector3(sx, h, t), col, 0.008)
		mb.bbox(c + Vector3(sgn * (sx * 0.5 - t * 0.5), h * 0.5, 0), Vector3(t, h, sz - t * 2.0), col, 0.008)


## A whip aerial or lattice mast with a red lamp at the tip.
static func _mast(mb: MeshBuilder, base: Vector3, h: float, bars: int = 2) -> void:
	var steel := _c(0.18, 0.19, 0.2)
	mb.mat(0.7, 0.4)
	mb.cyl(base + Vector3(0, 0.015, 0), 0.02, 0.016, 0.03, 6, steel)
	mb.rod(base, base + Vector3(0, h, 0), 0.008, steel, 5, 0.004)
	for k in bars:
		var y := h * (0.55 + 0.25 * float(k))
		mb.box(base + Vector3(0, y, 0), Vector3(0.12 - 0.03 * float(k), 0.006, 0.006), steel)
		mb.box(base + Vector3(0, y + 0.02, 0), Vector3(0.006, 0.006, 0.09 - 0.02 * float(k)), steel)
	mb.mat(0.0, 0.3)
	mb.box(base + Vector3(0, h + 0.008, 0), Vector3(0.016, 0.016, 0.016), MeshBuilder.glow(1.0, 0.2, 0.12))


static func _dish(mb: MeshBuilder, base: Vector3, r: float, yaw: float) -> void:
	var keep := mb.xf
	mb.xf = keep * Transform3D(Basis(Vector3.UP, yaw), base)
	mb.mat(0.6, 0.4)
	mb.cyl(Vector3(0, r * 0.5, 0), 0.012, 0.012, r, 6, _c(0.2, 0.2, 0.21))
	mb.xf = mb.xf * Transform3D(Basis(Vector3.RIGHT, -0.9), Vector3(0, r * 1.05, 0))
	mb.mat(0.3, 0.4)
	mb.cyl(Vector3(0, 0.0, 0), r * 0.25, r, r * 0.3, 12, _c(0.8, 0.81, 0.8))
	mb.cyl(Vector3(0, r * 0.14, 0), r * 0.94, r * 0.96, 0.006, 12, _c(0.5, 0.5, 0.5))
	mb.rod(Vector3(0, r * 0.1, 0), Vector3(0, r * 0.75, 0), 0.006, _c(0.2, 0.2, 0.2), 4)
	mb.box(Vector3(0, r * 0.75, 0), Vector3(0.03, 0.03, 0.03), _c(0.25, 0.25, 0.25))
	mb.xf = keep


static func _sandbags(mb: MeshBuilder, from: Vector3, to: Vector3, n: int, rows: int = 2) -> void:
	mb.mat(0.0, 1.0, MeshBuilder.S_FABRIC)
	var along := (to - from).normalized()
	var yaw := atan2(along.x, along.z)
	var keep := mb.xf
	var step := from.distance_to(to) / float(n)
	for row in rows:
		var count := n - (row % 2)
		for i in count:
			var t := (float(i) + 0.5 + 0.5 * float(row % 2)) * step
			var j := sin(float(i * 7 + row * 13) * 1.7)
			var shade := 0.35 + 0.035 * j
			mb.xf = keep
			_sack(mb, from + along * t + Vector3(0, 0.024 + 0.042 * float(row), 0), yaw + j * 0.12, step * 1.08, 0.088, 0.05, _c(shade + 0.04, shade, shade - 0.1))
	mb.xf = keep


## One filled sandbag: a soft, flattened sack, long axis along yaw.
static func _sack(mb: MeshBuilder, c: Vector3, yaw: float, length: float, w: float, h: float, col: Color) -> void:
	var keep := mb.xf
	mb.xf = keep * Transform3D(Basis(Vector3.UP, yaw) * Basis.from_scale(Vector3(1.0, h / w, 1.0)), c)
	mb.mat(0.0, 1.0, MeshBuilder.S_FABRIC)
	var r := w * 0.5
	var l := length * 0.5
	mb.lathe(Vector3.ZERO, [Vector2(0.0, -l), Vector2(r * 0.55, -l), Vector2(r * 0.9, -l * 0.8), Vector2(r, -l * 0.45), Vector2(r, l * 0.45), Vector2(r * 0.9, l * 0.8), Vector2(r * 0.55, l), Vector2(0.0, l)] as Array[Vector2], 8, col, 2, Color(0, 0, 0, -1), false, 0.0, true)
	mb.xf = keep


static func _crate(mb: MeshBuilder, c: Vector3, size: Vector3, col: Color, yaw: float = 0.0) -> void:
	var keep := mb.xf
	mb.xf = keep * Transform3D(Basis(Vector3.UP, yaw), c)
	mb.mat(0.2, 0.6, MeshBuilder.S_PAINT)
	mb.bbox(Vector3.ZERO, size, col, 0.01)
	mb.mat(0.5, 0.5)
	var dark := _c(0.08, 0.08, 0.08)
	mb.box(Vector3(0, size.y * 0.22, 0), Vector3(size.x + 0.006, 0.008, size.z + 0.006), dark)
	for sx: float in [-0.3, 0.3]:
		mb.box(Vector3(sx * size.x, 0, 0), Vector3(0.012, size.y + 0.006, size.z + 0.006), dark)
	mb.xf = keep


static func _drum(mb: MeshBuilder, base: Vector3, col: Color, r: float = 0.045, h: float = 0.13) -> void:
	mb.mat(0.4, 0.45, MeshBuilder.S_PAINT)
	mb.cyl(base + Vector3(0, h * 0.5, 0), r, r, h, 10, col)
	mb.mat(0.6, 0.4)
	for y: float in [0.02, h * 0.5, h - 0.01]:
		mb.cyl(base + Vector3(0, y, 0), r + 0.004, r + 0.004, 0.008, 10, col.darkened(0.25))


static func _tyres(mb: MeshBuilder, base: Vector3, n: int, r: float = 0.07) -> void:
	for k in n:
		mb.mat(0.0, 0.95)
		var off := Vector3(0.008 * sin(float(k) * 2.1), 0.025 + 0.05 * float(k), 0.008 * cos(float(k) * 1.3))
		mb.cyl(base + off, r, r, 0.046, 10, _c(0.055, 0.055, 0.06))
		mb.cyl(base + off + Vector3(0, 0.02, 0), r * 0.55, r * 0.55, 0.012, 8, _c(0.015, 0.015, 0.015))


static func _barrier(mb: MeshBuilder, c: Vector3, length: float, yaw: float = 0.0) -> void:
	var keep := mb.xf
	mb.xf = keep * Transform3D(Basis(Vector3.UP, yaw), c)
	mb.mat(0.0, 0.85, MeshBuilder.S_CONCRETE)
	mb.bbox(Vector3(0, 0.025, 0), Vector3(length, 0.05, 0.11), _c(0.6, 0.6, 0.58), 0.008)
	mb.bbox(Vector3(0, 0.1, 0), Vector3(length, 0.11, 0.085), _c(0.64, 0.64, 0.62), 0.01, Vector2(1.0, 0.45))
	mb.xf = keep


static func _flood(mb: MeshBuilder, pos: Vector3, out: Vector3) -> void:
	var keep := _on_wall(mb, pos, out)
	mb.mat(0.5, 0.5)
	mb.box(Vector3(0, 0, 0.025), Vector3(0.012, 0.012, 0.05), _c(0.15, 0.15, 0.16))
	mb.box(Vector3(0, -0.005, 0.06), Vector3(0.07, 0.04, 0.03), _c(0.13, 0.135, 0.14))
	mb.mat(0.0, 0.3)
	mb.box(Vector3(0, -0.028, 0.06), Vector3(0.056, 0.006, 0.022), MeshBuilder.glow(1.0, 0.9, 0.65))
	mb.xf = keep


static func _flag(mb: MeshBuilder, base: Vector3, h: float, w: float = 0.34) -> void:
	mb.mat(0.0, 0.85, MeshBuilder.S_CONCRETE)
	mb.bbox(base + Vector3(0, 0.025, 0), Vector3(0.1, 0.05, 0.1), _c(0.5, 0.5, 0.48), 0.01)
	mb.mat(0.8, 0.3)
	mb.pipe(base, base + Vector3(0, h, 0), 0.012, _c(0.7, 0.7, 0.7), 8, 0.009)
	mb.tube(base + Vector3(0, h + 0.012, 0), 0.016, 0.016, 0.024, 8, _c(0.75, 0.66, 0.3))
	# A cloth flag stirring in a light wind.
	mb.mat(0.0, 0.85, MeshBuilder.S_FABRIC)
	mb.cloth(base + Vector3(0.012, h - w * 0.62, 0), Vector3(w, -0.03, 0.02), Vector3(0, w * 0.6, 0), 10, 4, MeshBuilder.team(0.92), 0.016, 2.2, 0.6)


## A builder for buildings and vehicles: edges catch a little light, not a
## lot, so models do not look outlined.
static func _mb() -> MeshBuilder:
	var mb := MeshBuilder.new()
	mb.edge_gain = 1.12
	return mb


## A broad band of team paint on a wall; c is its middle on the wall face.
static func _band(mb: MeshBuilder, c: Vector3, out: Vector3, w: float, h: float, shade: float = 0.92) -> void:
	var keep := _on_wall(mb, c, out)
	mb.mat(0.2, 0.55, MeshBuilder.S_PAINT)
	mb.bbox(Vector3(0, 0, 0.007), Vector3(w, h, 0.014), MeshBuilder.team(shade), 0.004)
	mb.xf = keep


## A team-coloured panel painted flat on a roof or deck, with a pale
## insignia: kind 0 a star (command), 1 chevrons (infantry), 2 a wrench
## (repair), 3 a star over two bars (forward command).
static func _roof_mark(mb: MeshBuilder, c: Vector3, size: float, kind: int, yaw: float = 0.0) -> void:
	var keep := mb.xf
	mb.xf = keep * Transform3D(Basis(Vector3.UP, yaw), c)
	mb.mat(0.1, 0.7, MeshBuilder.S_PAINT)
	mb.box(Vector3(0, 0.004, 0), Vector3(size, 0.008, size), MeshBuilder.team(0.72))
	var pale := _c(0.66, 0.66, 0.62)
	var top := Vector3(0, 0.008, 0)
	var du := Vector3.RIGHT
	var dv := Vector3.FORWARD
	mb.mat(0.05, 0.7, MeshBuilder.S_PAINT)
	match kind:
		0:
			mb.emblem(top, MeshBuilder.star_poly(5, size * 0.33, size * 0.13), du, dv, 0.004, pale)
		1:
			for k in 2:
				var y := size * (0.12 - 0.2 * float(k))
				var cw := size * 0.3
				var ch := size * 0.16
				var th := size * 0.085
				var chev: Array[Vector2] = [Vector2(-cw, y - ch), Vector2(0, y), Vector2(cw, y - ch), Vector2(cw, y - ch + th), Vector2(0, y + th), Vector2(-cw, y - ch + th)]
				mb.emblem(top, chev, du, dv, 0.004, pale)
		2:
			var r := size * 0.15
			var nw := r * 0.42
			var head: Array[Vector2] = []
			var a0 := PI * 0.5 + asin(nw / r)
			var a1 := PI * 0.5 - asin(nw / r) + TAU
			for k in 13:
				var a := lerpf(a0, a1, float(k) / 12.0)
				head.append(Vector2(cos(a), sin(a)) * r)
			head.append(Vector2(nw, r * 0.1))
			head.append(Vector2(-nw, r * 0.1))
			var rot := Basis(Vector3.UP, -PI * 0.25)
			var hu := rot * du
			var hv := rot * dv
			mb.emblem(top + hv * size * 0.16, head, hu, hv, 0.004, pale)
			mb.emblem(top - hv * size * 0.08, MeshBuilder.rect_poly(r * 0.62, size * 0.36), hu, hv, 0.004, pale)
		3:
			mb.emblem(top + dv * size * 0.08, MeshBuilder.star_poly(5, size * 0.22, size * 0.088), du, dv, 0.004, pale)
			for k in 2:
				mb.emblem(top - dv * size * (0.18 + 0.1 * float(k)), MeshBuilder.rect_poly(size * 0.44, size * 0.05), du, dv, 0.004, pale)
	mb.xf = keep


## Rank chevrons, the infantry's mark: n team-coloured stripes, point
## down, set in a pale band so they read on any roof in any team colour.
## Drawn flat in the builder's xz plane, the point towards +z (down a roof
## slope), centred on the origin. cw is the half width, ch how far the arms
## rise from the point, th each stripe's depth, gap the pale line between
## stripes, m the pale border.
static func _chevrons(mb: MeshBuilder, cw: float, ch: float, n: int, th: float, gap: float, m: float) -> void:
	var s := ch / cw
	var mv := m * sqrt(1.0 + s * s)
	var span := float(n) * th + float(n - 1) * gap
	# Laid out point up and centred, arms included, on the origin, then
	# turned point down.
	var top := (span + s * (cw + m)) * 0.5
	var bot := top - span
	var band := func(y_top: float, y_bot: float, w: float) -> Array[Vector2]:
		return [Vector2(-w, s * w - y_top), Vector2(0, -y_top), Vector2(w, s * w - y_top), Vector2(w, s * w - y_bot), Vector2(0, -y_bot), Vector2(-w, s * w - y_bot)] as Array[Vector2]
	# Painted on: the roof's ribs show through.
	mb.mat(0.05, 0.7, MeshBuilder.S_RIBBED)
	mb.emblem(Vector3(0, 0.001, 0), band.call(top + mv, bot - mv, cw + m), Vector3.RIGHT, Vector3.FORWARD, 0.004, _c(0.62, 0.62, 0.58))
	mb.mat(0.1, 0.65, MeshBuilder.S_RIBBED)
	for k in n:
		var yt := top - float(k) * (th + gap)
		mb.emblem(Vector3(0, 0.005, 0), band.call(yt, yt - th, cw), Vector3.RIGHT, Vector3.FORWARD, 0.003, MeshBuilder.team(0.9))


## The factory's mark: a team-coloured cog of outer radius r in a pale rim
## m wide, with a pale hub, flat in the builder's xz plane. Painted on, so
## the roof's ribs show through.
static func _cog(mb: MeshBuilder, r: float, m: float) -> void:
	var gear := func(ro: float, ri: float) -> Array[Vector2]:
		var pts: Array[Vector2] = []
		var teeth := 10
		var pitch := TAU / float(teeth)
		for i in teeth:
			var a := pitch * (float(i) + 0.25)
			for e: Vector2 in [Vector2(-0.3, ri), Vector2(-0.18, ro), Vector2(0.18, ro), Vector2(0.3, ri)]:
				var aa := a + pitch * e.x
				pts.append(Vector2(cos(aa), sin(aa)) * e.y)
		return pts
	var pale := _c(0.62, 0.62, 0.58)
	mb.mat(0.05, 0.7, MeshBuilder.S_RIBBED)
	mb.emblem(Vector3(0, 0.001, 0), gear.call(r + m, r * 0.8 + m), Vector3.RIGHT, Vector3.FORWARD, 0.004, pale)
	mb.mat(0.1, 0.65, MeshBuilder.S_RIBBED)
	mb.emblem(Vector3(0, 0.005, 0), gear.call(r, r * 0.8), Vector3.RIGHT, Vector3.FORWARD, 0.003, MeshBuilder.team(0.9))
	mb.mat(0.05, 0.7, MeshBuilder.S_RIBBED)
	mb.emblem(Vector3(0, 0.008, 0), MeshBuilder.star_poly(12, r * 0.34, r * 0.34), Vector3.RIGHT, Vector3.FORWARD, 0.002, pale)


## A run of windows set into a wall: a precast surround, glass in bays
## split by slim mullions, a sill. `lit` panes show a dim room behind.
static func _glazing(mb: MeshBuilder, pos: Vector3, out: Vector3, w: float, h: float, bays: int, lit: int = 0, surround: Color = Color(0, 0, 0, 0)) -> void:
	var keep := _on_wall(mb, pos, out)
	if surround.a == 0.0:
		surround = _c(0.52, 0.515, 0.49)
	var t := 0.026
	var d := 0.03
	mb.mat(0.0, 0.8, MeshBuilder.S_CONCRETE)
	mb.bbox(Vector3(0, h * 0.5 + t * 0.5, d * 0.5), Vector3(w + t * 2.0, t, d), surround, 0.005)
	mb.bbox(Vector3(0, -h * 0.5 - t * 0.4, d * 0.7), Vector3(w + t * 2.6, t * 0.8, d * 1.4), surround, 0.005)
	for sx: float in [-1.0, 1.0]:
		mb.bbox(Vector3(sx * (w * 0.5 + t * 0.5), 0, d * 0.5), Vector3(t, h, d), surround, 0.005)
	var bw := w / float(bays)
	for k in bays:
		var x := -w * 0.5 + bw * (float(k) + 0.5)
		if lit > 0 and (k * 7 + 3) % bays < lit:
			mb.mat(0.0, 0.3)
			mb.box(Vector3(x, 0, 0.004), Vector3(bw, h, 0.008), MeshBuilder.glow(0.5, 0.42, 0.3))
		else:
			mb.mat(0.3, 0.16)
			mb.box(Vector3(x, 0, 0.004), Vector3(bw, h, 0.008), _c(0.25, 0.31, 0.35))
	mb.mat(0.6, 0.45)
	var fr := _c(0.2, 0.21, 0.22)
	for k in range(1, bays):
		mb.box(Vector3(-w * 0.5 + bw * float(k), 0, 0.012), Vector3(0.014, h, 0.016), fr)
	mb.box(Vector3(0, h * 0.18, 0.011), Vector3(w, 0.01, 0.014), fr)
	mb.xf = keep


## A comms mast: a tapering three-legged lattice, thick enough to read from
## the strategy camera, with a red lamp on top.
static func _lattice(mb: MeshBuilder, base: Vector3, h: float, w: float = 0.09) -> void:
	var steel := _c(0.3, 0.31, 0.32)
	mb.mat(0.7, 0.4)
	var legs: Array[Vector3] = []
	var tops: Array[Vector3] = []
	for k in 3:
		var a := TAU * float(k) / 3.0 + 0.3
		legs.append(base + Vector3(cos(a), 0, sin(a)) * w)
		tops.append(base + Vector3(cos(a), 0, sin(a)) * w * 0.35 + Vector3(0, h, 0))
	for k in 3:
		mb.pipe(legs[k], tops[k], 0.009, steel, 6)
	var bays := int(h / 0.14)
	for j in bays:
		var t0 := float(j) / float(bays)
		var t1 := float(j + 1) / float(bays)
		for k in 3:
			var p0: Vector3 = legs[k].lerp(tops[k], t0)
			var q1: Vector3 = legs[(k + 1) % 3].lerp(tops[(k + 1) % 3], t1)
			var q0: Vector3 = legs[(k + 1) % 3].lerp(tops[(k + 1) % 3], t0)
			mb.rod(p0, q1, 0.0045, steel, 4)
			mb.rod(p0, q0, 0.005, steel, 4)
	mb.pipe(base + Vector3(0, h * 0.9, 0), base + Vector3(0, h * 1.18, 0), 0.008, steel, 6)
	mb.mat(0.0, 0.3)
	mb.box(base + Vector3(0, h * 1.18 + 0.01, 0), Vector3(0.022, 0.022, 0.022), MeshBuilder.glow(1.0, 0.2, 0.12))


## A slab of rooftop plant: units grouped on one shared curb.
static func _plant(mb: MeshBuilder, c: Vector3, n: int, yaw: float = 0.0, s: float = 1.0) -> void:
	var keep := mb.xf
	mb.xf = keep * Transform3D(Basis(Vector3.UP, yaw), c)
	mb.mat(0.0, 0.85, MeshBuilder.S_CONCRETE)
	mb.bbox(Vector3(0, 0.015, 0), Vector3(0.3 * s * float(n) + 0.04, 0.03, 0.22 * s), _c(0.5, 0.5, 0.48), 0.006)
	for k in n:
		_ac(mb, Vector3((float(k) - float(n - 1) * 0.5) * 0.3 * s, 0.03, 0), s)
	mb.xf = keep


static func _hq() -> Dictionary:
	var mb := _mb()
	var y0 := PAD_Y
	_pad(mb, 3.0, 0.34)
	var conc := _c(0.5, 0.495, 0.47)
	var conc_dk := _c(0.37, 0.37, 0.36)
	var clad := _c(0.3, 0.32, 0.35)
	var roof := _c(0.23, 0.23, 0.235)
	var steel := _c(0.26, 0.27, 0.28)
	# The command block: two heavy storeys of cast concrete on a plinth,
	# walls leaning in a little, a coping round the roof.
	var bz := -0.45
	var bw := 2.4
	var bd := 1.6
	var bh := 0.5
	var front := bz + bd * 0.5
	mb.mat(0.0, 0.84, MeshBuilder.S_CONCRETE)
	mb.bbox(Vector3(0, y0 + 0.035, bz), Vector3(bw + 0.08, 0.07, bd + 0.08), conc_dk, 0.012)
	mb.bbox(Vector3(0, y0 + bh * 0.5, bz), Vector3(bw, bh, bd), conc, 0.02, Vector2(0.988, 0.985))
	_parapet(mb, Vector3(0, y0 + bh - 0.004, bz), bw * 0.988, bd * 0.985, conc, 0.05, 0.045)
	_membrane(mb, Vector3(0, y0 + bh, bz), bw - 0.12, bd - 0.12, roof)
	# Corner piers and two storeys of windows between them.
	mb.mat(0.0, 0.84, MeshBuilder.S_CONCRETE)
	for sx: float in [-1.0, 1.0]:
		mb.bbox(Vector3(sx * (bw * 0.5 - 0.06), y0 + bh * 0.5, front + 0.012), Vector3(0.14, bh, 0.05), conc_dk, 0.01)
		mb.bbox(Vector3(sx * 0.42, y0 + bh * 0.5, front + 0.012), Vector3(0.1, bh, 0.05), conc_dk, 0.01)
	for row in 2:
		var wy := y0 + 0.15 + 0.2 * float(row)
		for sx: float in [-1.0, 1.0]:
			_glazing(mb, Vector3(sx * 0.8, wy, front), Vector3.BACK, 0.56, 0.11, 3, 1 if row == 0 and sx > 0.0 else 0)
		for sx: float in [-1.0, 1.0]:
			_glazing(mb, Vector3(sx * bw * 0.5, wy, bz), Vector3.RIGHT * sx, 1.2, 0.11, 6, 1 if row == 1 and sx < 0.0 else 0)
	# Entrance: a projecting lobby, a recessed double door behind a dark
	# reveal, a slim steel canopy, three shallow steps.
	mb.mat(0.0, 0.84, MeshBuilder.S_CONCRETE)
	mb.bbox(Vector3(0, y0 + 0.2, front + 0.11), Vector3(0.74, 0.4, 0.22), conc_dk, 0.014)
	var ef := front + 0.22
	var keep := _on_wall(mb, Vector3(0, y0, ef), Vector3.BACK)
	mb.mat(0.0, 0.84, MeshBuilder.S_CONCRETE)
	mb.bbox(Vector3(0, 0.27, 0.012), Vector3(0.38, 0.04, 0.024), conc, 0.006)
	for sx: float in [-1.0, 1.0]:
		mb.bbox(Vector3(sx * 0.17, 0.13, 0.012), Vector3(0.04, 0.26, 0.024), conc, 0.006)
	mb.mat(0.0, 1.0)
	mb.box(Vector3(0, 0.125, 0.002), Vector3(0.3, 0.25, 0.004), _c(0.04, 0.045, 0.05))
	mb.mat(0.3, 0.2)
	for sx: float in [-1.0, 1.0]:
		mb.box(Vector3(sx * 0.072, 0.12, 0.005), Vector3(0.13, 0.22, 0.006), _c(0.22, 0.27, 0.3))
	mb.mat(0.0, 0.3)
	mb.box(Vector3(0, 0.2, 0.0085), Vector3(0.22, 0.03, 0.003), MeshBuilder.glow(0.5, 0.45, 0.36))
	mb.mat(0.6, 0.4, MeshBuilder.S_PAINT)
	mb.bbox(Vector3(0, 0.33, 0.08), Vector3(0.6, 0.022, 0.16), steel, 0.006)
	mb.mat(0.0, 0.85, MeshBuilder.S_CONCRETE)
	for k in 3:
		mb.bbox(Vector3(0, 0.008 + 0.0, 0.05 + 0.055 * float(k)), Vector3(0.56 + 0.06 * float(k), 0.016 * float(3 - k), 0.06), _c(0.5, 0.495, 0.48), 0.004)
	mb.xf = keep
	# The command floor: one dark-clad storey over most of the block, with
	# raked control-room glass across the front.
	var yu := y0 + bh + 0.36
	var uz := -0.5
	var ud := 1.24
	var uw := 2.04
	var ufront := uz + ud * 0.5
	mb.mat(0.3, 0.45, MeshBuilder.S_PANEL)
	mb.bbox(Vector3(0, y0 + bh + 0.18, uz), Vector3(uw, 0.36, ud), clad, 0.016)
	keep = _on_wall(mb, Vector3(0, y0 + bh + 0.18, ufront), Vector3.BACK)
	mb.mat(0.45, 0.1)
	mb.box(Vector3(0, 0, 0.012), Vector3(uw - 0.16, 0.21, 0.012), _c(0.2, 0.26, 0.31), Vector2.ONE, Vector3(0, 0, 0.05))
	mb.mat(0.6, 0.45, MeshBuilder.S_PAINT)
	for k in 7:
		var x := -(uw - 0.16) * 0.5 + (uw - 0.16) * float(k) / 6.0
		mb.extrude([Vector2(x - 0.012, -0.105), Vector2(x + 0.012, -0.105), Vector2(x + 0.012, 0.105), Vector2(x - 0.012, 0.105)] as Array[Vector2], 2, 0.012, 0.03, steel, 0.003, Vector3(0, 0, 0))
	mb.mat(0.3, 0.5, MeshBuilder.S_PANEL)
	mb.bbox(Vector3(0, 0.12, 0.045), Vector3(uw - 0.1, 0.03, 0.1), _c(0.27, 0.28, 0.3), 0.006)
	mb.bbox(Vector3(0, -0.12, 0.02), Vector3(uw - 0.1, 0.03, 0.05), _c(0.27, 0.28, 0.3), 0.006)
	mb.xf = keep
	for sx: float in [-1.0, 1.0]:
		_glazing(mb, Vector3(sx * uw * 0.5, y0 + bh + 0.17, uz), Vector3.RIGHT * sx, 0.9, 0.12, 5, 0, _c(0.36, 0.37, 0.39))
	mb.mat(0.3, 0.5, MeshBuilder.S_PANEL)
	_parapet(mb, Vector3(0, yu, uz), uw, ud, _c(0.3, 0.31, 0.33), 0.04, 0.03)
	_membrane(mb, Vector3(0, yu, uz), uw - 0.08, ud - 0.08, roof)
	# The tower: a broad core rising out of the command floor, the lookout
	# room on it barely wider, glazed all round over a dark interior.
	var tx := 0.34
	var tz := -0.62
	var core_h := 0.6
	mb.mat(0.0, 0.84, MeshBuilder.S_CONCRETE)
	mb.bbox(Vector3(tx, yu + core_h * 0.5, tz), Vector3(0.62, core_h, 0.58), conc, 0.02)
	for sx: float in [-1.0, 1.0]:
		mb.bbox(Vector3(tx + sx * 0.27, yu + core_h * 0.5, tz + 0.292), Vector3(0.08, core_h, 0.03), conc_dk, 0.008)
	_glazing(mb, Vector3(tx, yu + core_h * 0.55, tz + 0.29), Vector3.BACK, 0.3, 0.36, 3, 0, conc_dk)
	var yc := yu + core_h
	mb.mat(0.0, 0.84, MeshBuilder.S_CONCRETE)
	mb.bbox(Vector3(tx, yc + 0.025, tz), Vector3(0.82, 0.05, 0.78), conc_dk, 0.012)
	mb.mat(0.0, 1.0)
	mb.box(Vector3(tx, yc + 0.17, tz), Vector3(0.7, 0.24, 0.66), _c(0.06, 0.07, 0.08))
	mb.mat(0.0, 0.3)
	mb.box(Vector3(tx, yc + 0.287, tz), Vector3(0.6, 0.006, 0.56), MeshBuilder.glow(0.4, 0.5, 0.55))
	for k in 4:
		var a := PI * 0.5 * float(k)
		var out := Vector3(sin(a), 0, cos(a))
		var half := 0.38 if k % 2 == 0 else 0.4
		keep = _on_wall(mb, Vector3(tx, yc + 0.17, tz) + out * half, out)
		var w := 0.76 if k % 2 == 0 else 0.72
		mb.mat(0.5, 0.08)
		mb.box(Vector3(0, 0, -0.01), Vector3(w, 0.24, 0.008), _c(0.22, 0.29, 0.34), Vector2.ONE, Vector3(0, 0, 0.022))
		mb.mat(0.6, 0.45, MeshBuilder.S_PAINT)
		for m in 2:
			var x := w * (-0.17 + 0.34 * float(m))
			mb.box(Vector3(x, 0, 0.0), Vector3(0.022, 0.24, 0.02), steel, Vector2.ONE, Vector3(0, 0, 0.022))
		mb.xf = keep
	mb.mat(0.6, 0.45, MeshBuilder.S_PAINT)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			mb.bbox(Vector3(tx + sx * 0.39, yc + 0.17, tz + sz * 0.37), Vector3(0.04, 0.25, 0.04), steel, 0.006, Vector2.ONE, Vector3(sx * 0.012, 0, sz * 0.012))
	mb.mat(0.3, 0.5, MeshBuilder.S_PANEL)
	mb.bbox(Vector3(tx, yc + 0.315, tz), Vector3(0.78, 0.06, 0.74), _c(0.24, 0.25, 0.27), 0.01, Vector2(0.94, 0.94))
	_band(mb, Vector3(tx, yc + 0.31, tz + 0.37), Vector3.BACK, 0.78, 0.05)
	for sx: float in [-1.0, 1.0]:
		_band(mb, Vector3(tx + sx * 0.39, yc + 0.31, tz), Vector3.RIGHT * sx, 0.74, 0.05)
	_band(mb, Vector3(tx, yc + 0.31, tz - 0.37), Vector3.FORWARD, 0.78, 0.05)
	mb.mat(0.6, 0.4)
	mb.tube(Vector3(tx, yc + 0.4, tz), 0.06, 0.05, 0.1, 14, steel)
	# Command-floor roof: the command mark, one comms mast with two panel
	# antennas, a dish, plant grouped by the core.
	_roof_mark(mb, Vector3(-0.5, yu + 0.008, -0.38), 0.4, 0)
	var mp := Vector3(-0.72, yu + 0.008, -0.92)
	mb.mat(0.0, 0.84, MeshBuilder.S_CONCRETE)
	mb.bbox(mp + Vector3(0, 0.02, 0), Vector3(0.14, 0.04, 0.14), conc_dk, 0.008)
	mb.mat(0.6, 0.4, MeshBuilder.S_PAINT)
	mb.tube(mp + Vector3(0, 0.4, 0), 0.03, 0.018, 0.76, 12, _c(0.5, 0.51, 0.52))
	for k in 2:
		var ky := 0.45 + 0.2 * float(k)
		var ka := 0.6 + 2.2 * float(k)
		mb.bbox(mp + Vector3(cos(ka) * 0.045, ky, sin(ka) * 0.045), Vector3(0.05, 0.12, 0.05), _c(0.6, 0.61, 0.61), 0.008)
	mb.mat(0.0, 0.3)
	mb.box(mp + Vector3(0, 0.79, 0), Vector3(0.024, 0.024, 0.024), MeshBuilder.glow(1.0, 0.2, 0.12))
	_dish(mb, Vector3(-0.2, yu + 0.008, -0.92), 0.15, 0.7)
	_plant(mb, Vector3(0.88, yu + 0.008, -0.62), 1, PI * 0.5, 1.2)
	_plant(mb, Vector3(-1.08, y0 + bh + 0.008, -0.5), 1, PI * 0.5, 1.2)
	_plant(mb, Vector3(1.08, y0 + bh + 0.008, -0.5), 1, PI * 0.5, 1.2)
	# Forecourt: a clear approach between barriers, the flag, and a tidy
	# service corner with the generator and its fuel tank.
	_line(mb, Vector3(-0.33, y0, front + 0.48), Vector3(-0.33, y0, 1.4), 0.02, _c(0.72, 0.72, 0.68))
	_line(mb, Vector3(0.33, y0, front + 0.48), Vector3(0.33, y0, 1.4), 0.02, _c(0.72, 0.72, 0.68))
	for sx: float in [-1.0, 1.0]:
		_barrier(mb, Vector3(sx * 0.72, y0, 1.33), 0.5)
		_barrier(mb, Vector3(sx * 1.22, y0, 1.33), 0.4)
	_flag(mb, Vector3(1.02, y0, 0.98), 1.05, 0.34)
	for sx: float in [-1.0, 1.0]:
		var pc := Vector3(sx * 0.62, y0, front + 0.36)
		mb.mat(0.0, 0.85, MeshBuilder.S_CONCRETE)
		mb.bbox(pc + Vector3(0, 0.035, 0), Vector3(0.34, 0.07, 0.16), conc_dk, 0.008)
		mb.mat(0.0, 0.95, MeshBuilder.S_ASPHALT)
		mb.box(pc + Vector3(0, 0.066, 0), Vector3(0.3, 0.008, 0.12), _c(0.22, 0.18, 0.13))
		mb.mat(0.0, 0.9)
		mb.shading(_shrub_group())
		for k in 3:
			var off := Vector3(-0.09 + 0.09 * float(k), 0.085, 0.01 * sin(float(k) * 2.1))
			mb.blob(pc + off, Vector3(0.055, 0.04, 0.05), _c(0.14, 0.2, 0.1), _c(0.24, 0.32, 0.15), 8, 4, 0.18, float(k) * 1.7 + sx)
		mb.shading(-1)
	mb.mat(0.3, 0.55, MeshBuilder.S_PAINT)
	mb.bbox(Vector3(-1.08, y0 + 0.1, 0.92), Vector3(0.26, 0.2, 0.4), _c(0.34, 0.37, 0.29), 0.012)
	mb.mat(0.5, 0.5, MeshBuilder.S_SHUTTER)
	mb.box(Vector3(-0.947, y0 + 0.11, 0.92), Vector3(0.004, 0.12, 0.3), _c(0.2, 0.21, 0.2))
	_vent(mb, Vector3(-1.12, y0 + 0.2, 0.82), 0.02, 0.08)
	mb.mat(0.5, 0.4, MeshBuilder.S_PANEL)
	mb.lathe(Vector3(-1.08, y0 + 0.08, 0.62), [Vector2(0, -0.13), Vector2(0.07, -0.13), Vector2(0.08, -0.11), Vector2(0.08, 0.11), Vector2(0.07, 0.13), Vector2(0, 0.13)] as Array[Vector2], 16, _c(0.56, 0.57, 0.56), 0)
	mb.mat(0.0, 0.85, MeshBuilder.S_CONCRETE)
	for sx: float in [-1.0, 1.0]:
		mb.bbox(Vector3(-1.08 + sx * 0.08, y0 + 0.02, 0.62), Vector3(0.04, 0.04, 0.16), conc_dk, 0.006)
	var sb := _mb()
	sb.mat(0.6, 0.4)
	sb.tube(Vector3(0, 0.03, 0), 0.06, 0.05, 0.06, 14, _c(0.3, 0.31, 0.32))
	sb.bbox(Vector3(0, 0.09, 0), Vector3(0.08, 0.07, 0.1), _c(0.3, 0.31, 0.32), 0.01)
	var keep2 := sb.xf
	sb.xf = Transform3D(Basis(Vector3.RIGHT, -0.18), Vector3(0, 0.17, 0))
	sb.mat(0.4, 0.45, MeshBuilder.S_PANEL)
	sb.bbox(Vector3(0, 0, -0.01), Vector3(0.6, 0.17, 0.04), _c(0.5, 0.51, 0.51), 0.01)
	sb.mat(0.5, 0.5, MeshBuilder.S_SHUTTER)
	sb.box(Vector3(0, 0, 0.012), Vector3(0.54, 0.13, 0.008), _c(0.3, 0.31, 0.32))
	sb.xf = keep2
	return {"hull": _finish_building(mb, 3.0), "turret": null, "pivot": Vector3.ZERO, "muzzle": Vector3.ZERO,
		"spin": _finish(sb), "spin_pos": Vector3(tx, yc + 0.45, tz), "spin_speed": 1.0, "height": 2.2}


static func _power() -> Dictionary:
	var mb := _mb()
	var y0 := PAD_Y
	_pad(mb, 2.0, 0.34)
	var conc := _c(0.5, 0.495, 0.47)
	var conc_dk := _c(0.38, 0.38, 0.37)
	var clad := _c(0.42, 0.46, 0.5)
	var roofc := _c(0.3, 0.31, 0.33)
	var steel := _c(0.3, 0.31, 0.32)
	var galv := _c(0.56, 0.57, 0.57)
	# Turbine hall: a pitched-roof shed of ribbed cladding on a concrete base.
	var x0 := -0.94
	var x1 := 0.22
	var zb := -0.12
	var zf := 0.72
	var base := y0 + 0.12
	var wall := y0 + 0.46
	var ridge := wall + 0.13
	var zr := (zb + zf) * 0.5
	mb.mat(0.0, 0.84, MeshBuilder.S_CONCRETE)
	mb.bbox(Vector3((x0 + x1) * 0.5, y0 + 0.06, zr), Vector3(x1 - x0 + 0.04, 0.12, zf - zb + 0.04), conc, 0.012)
	mb.mat(0.4, 0.45, MeshBuilder.S_RIBBED)
	mb.extrude([Vector2(zb, base), Vector2(zf, base), Vector2(zf, wall), Vector2(zr, ridge), Vector2(zb, wall)] as Array[Vector2], 0, x0, x1, clad, 0.01)
	# Roof sheets with a slight overhang, and a ridge ventilator.
	mb.mat(0.4, 0.5, MeshBuilder.S_RIBBED)
	mb.extrude([Vector2(zf + 0.05, wall - 0.012), Vector2(zf + 0.05, wall + 0.014), Vector2(zr, ridge + 0.03), Vector2(zb - 0.05, wall + 0.014), Vector2(zb - 0.05, wall - 0.012), Vector2(zr, ridge + 0.004)] as Array[Vector2], 0, x0 - 0.04, x1 + 0.04, roofc, 0.006)
	mb.mat(0.4, 0.5, MeshBuilder.S_SHUTTER)
	mb.bbox(Vector3((x0 + x1) * 0.5, ridge + 0.07, zr), Vector3(0.84, 0.08, 0.14), _c(0.36, 0.38, 0.4), 0.006)
	mb.mat(0.4, 0.5, MeshBuilder.S_PANEL)
	mb.extrude([Vector2(zr + 0.1, ridge + 0.105), Vector2(zr + 0.1, ridge + 0.12), Vector2(zr, ridge + 0.15), Vector2(zr - 0.1, ridge + 0.12), Vector2(zr - 0.1, ridge + 0.105)] as Array[Vector2], 0, (x0 + x1) * 0.5 - 0.46, (x0 + x1) * 0.5 + 0.46, roofc, 0.004)
	for ex: float in [-1.0, 1.0]:
		mb.bbox(Vector3((x0 + x1) * 0.5 + ex * 0.43, ridge + 0.07, zr), Vector3(0.025, 0.09, 0.15), roofc, 0.004)
	# Front: the turbine door, a man door, high windows, team band at the eaves.
	_shutter(mb, Vector3(-0.66, base - 0.0, zf), Vector3.BACK, 0.34, 0.27)
	_door(mb, Vector3(-0.3, base, zf), Vector3.BACK, _c(0.3, 0.33, 0.36), 0.12, 0.22, true)
	_glazing(mb, Vector3(-0.02, base + 0.22, zf), Vector3.BACK, 0.34, 0.09, 3, 1)
	_eave(mb, Vector3(x0 - 0.04, wall + 0.001, zf + 0.052), Vector3(x1 + 0.04, wall + 0.001, zf + 0.052))
	_eave(mb, Vector3(x1 + 0.042, wall + 0.003, zf + 0.05), Vector3(x1 + 0.042, ridge + 0.03, zr))
	_eave(mb, Vector3(x1 + 0.042, wall + 0.003, zb - 0.05), Vector3(x1 + 0.042, ridge + 0.03, zr))
	_glazing(mb, Vector3(x1, base + 0.2, zr), Vector3.RIGHT, 0.5, 0.09, 4)
	# Two exhaust stacks behind the hall, each on a concrete foot, fed by a
	# breeching duct, with a service platform and team bands near the top.
	for sx: float in [-0.7, -0.22]:
		var sz := -0.56
		mb.mat(0.0, 0.84, MeshBuilder.S_CONCRETE)
		mb.bbox(Vector3(sx, y0 + 0.11, sz), Vector3(0.38, 0.22, 0.38), conc_dk, 0.02, Vector2(0.9, 0.9))
		mb.mat(0.5, 0.45, MeshBuilder.S_PANEL)
		mb.bbox(Vector3(sx, y0 + 0.3, (sz + zb) * 0.5 + 0.03), Vector3(0.17, 0.15, -sz + zb + 0.06), galv, 0.02)
		mb.mat(0.45, 0.42, MeshBuilder.S_PANEL)
		var c := Vector3(sx, y0 + 0.22, sz)
		mb.lathe(c, [Vector2(0.0, 0.0), Vector2(0.12, 0.0), Vector2(0.12, 0.04), Vector2(0.106, 0.06), Vector2(0.088, 0.98), Vector2(0.097, 0.985), Vector2(0.097, 1.02), Vector2(0.078, 1.02)] as Array[Vector2], 28, galv)
		mb.mat(0.6, 0.4)
		for ry: float in [0.3, 0.62]:
			var r := lerpf(0.106, 0.088, ry / 0.98) + 0.005
			mb.lathe(c + Vector3(0, ry, 0), [Vector2(r - 0.008, -0.009), Vector2(r, -0.009), Vector2(r, 0.009), Vector2(r - 0.008, 0.009)] as Array[Vector2], 28, _c(0.42, 0.43, 0.43))
		mb.mat(0.2, 0.55, MeshBuilder.S_PAINT)
		mb.lathe(c + Vector3(0, 0.84, 0), [Vector2(0.088, -0.045), Vector2(0.0935, -0.045), Vector2(0.0925, 0.045), Vector2(0.088, 0.045)] as Array[Vector2], 28, MeshBuilder.team(0.9))
		mb.mat(0.2, 0.85)
		mb.lathe(c + Vector3(0, 0.93, 0), [Vector2(0.086, 0.0), Vector2(0.0925, 0.0), Vector2(0.091, 0.09), Vector2(0.085, 0.09)] as Array[Vector2], 28, _c(0.16, 0.15, 0.14))
		mb.mat(0.0, 1.0)
		mb.lathe(c, [Vector2(0.078, 1.02), Vector2(0.078, 0.66), Vector2(0.0, 0.66)] as Array[Vector2], 24, _c(0.035, 0.03, 0.028))
		# Service platform: a grating ring on brackets, a stout guard rail.
		var py := y0 + 0.22 + 0.5
		mb.mat(0.6, 0.5, MeshBuilder.S_TREAD)
		mb.lathe(Vector3(sx, py, sz), [Vector2(0.095, -0.008), Vector2(0.165, -0.008), Vector2(0.165, 0.008), Vector2(0.095, 0.008)] as Array[Vector2], 24, _c(0.34, 0.35, 0.36))
		mb.mat(0.6, 0.45, MeshBuilder.S_PAINT)
		mb.lathe(Vector3(sx, py + 0.075, sz), [Vector2(0.158, -0.007), Vector2(0.169, -0.007), Vector2(0.169, 0.007), Vector2(0.158, 0.007)] as Array[Vector2], 24, _c(0.72, 0.56, 0.12))
		for k in 6:
			var a := TAU * (float(k) + 0.5) / 6.0
			var p := Vector3(sx + cos(a) * 0.163, py, sz + sin(a) * 0.163)
			mb.pipe(p, p + Vector3(0, 0.075, 0), 0.006, _c(0.72, 0.56, 0.12), 5)
		_ladder(mb, Vector3(sx, y0 + 0.22, sz + 0.1), Vector3.BACK, 0.5)
	# Transformer yard down the right: two separate transformers on plinths,
	# fed through a few thick conduits; switchgear cabinet; a low fence.
	mb.mat(0.0, 0.95, MeshBuilder.S_ASPHALT)
	mb.box(Vector3(0.62, y0 + 0.004, 0.18), Vector3(0.62, 0.008, 1.42), _c(0.3, 0.3, 0.29))
	for tz: float in [0.5, -0.02]:
		mb.mat(0.0, 0.84, MeshBuilder.S_CONCRETE)
		mb.bbox(Vector3(0.62, y0 + 0.025, tz), Vector3(0.4, 0.05, 0.34), conc, 0.008)
		mb.mat(0.35, 0.5, MeshBuilder.S_PAINT)
		mb.bbox(Vector3(0.62, y0 + 0.16, tz), Vector3(0.24, 0.22, 0.2), _c(0.38, 0.43, 0.41), 0.012)
		for sx: float in [-1.0, 1.0]:
			for k in 4:
				mb.bbox(Vector3(0.62 + sx * 0.135, y0 + 0.15, tz - 0.075 + 0.05 * float(k)), Vector3(0.03, 0.17, 0.018), _c(0.33, 0.38, 0.36), 0.004)
		mb.bbox(Vector3(0.62, y0 + 0.285, tz), Vector3(0.26, 0.03, 0.22), _c(0.34, 0.39, 0.37), 0.008)
		for k in 3:
			var bx := 0.55 + 0.07 * float(k)
			mb.mat(0.1, 0.35)
			mb.lathe(Vector3(bx, y0 + 0.3, tz + 0.04), [Vector2(0.0, 0.0), Vector2(0.024, 0.0), Vector2(0.024, 0.012), Vector2(0.017, 0.02), Vector2(0.023, 0.03), Vector2(0.016, 0.04), Vector2(0.021, 0.05), Vector2(0.012, 0.065), Vector2(0.0, 0.065)] as Array[Vector2], 10, _c(0.46, 0.3, 0.22))
		mb.mat(0.6, 0.45)
		mb.pipe(Vector3(0.44, y0 + 0.22, tz), Vector3(x1 + 0.01, y0 + 0.22, tz), 0.022, _c(0.22, 0.23, 0.24), 8)
	mb.mat(0.4, 0.5, MeshBuilder.S_PANEL)
	mb.bbox(Vector3(0.82, y0 + 0.15, 0.24), Vector3(0.12, 0.3, 0.2), _c(0.52, 0.54, 0.54), 0.01)
	mb.mat(0.5, 0.5)
	mb.box(Vector3(0.758, y0 + 0.17, 0.24), Vector3(0.004, 0.22, 0.004), _c(0.2, 0.2, 0.21))
	mb.mat(0.6, 0.45, MeshBuilder.S_PAINT)
	for k in 5:
		var p := Vector3(0.36, y0, 0.86 - 0.3 * float(k))
		mb.pipe(p, p + Vector3(0, 0.14, 0), 0.01, _c(0.72, 0.56, 0.12), 6)
		mb.tube(p + Vector3(0, 0.145, 0), 0.012, 0.012, 0.012, 6, _c(0.12, 0.12, 0.12))
	# Fuel tank on saddles at the back right, piped along a low rack.
	mb.mat(0.45, 0.4, MeshBuilder.S_PANEL)
	mb.lathe(Vector3(0.62, y0 + 0.17, -0.66), [Vector2(0.0, -0.26), Vector2(0.06, -0.255), Vector2(0.1, -0.235), Vector2(0.115, -0.2), Vector2(0.115, 0.2), Vector2(0.1, 0.235), Vector2(0.06, 0.255), Vector2(0.0, 0.26)] as Array[Vector2], 24, _c(0.58, 0.59, 0.58), 0, Color(0, 0, 0, -1), false, 0.0, true)
	mb.mat(0.3, 0.6, MeshBuilder.S_PAINT)
	for sxx: float in [-0.12, 0.12]:
		mb.lathe(Vector3(0.62 + sxx, y0 + 0.17, -0.66), [Vector2(0.112, -0.012), Vector2(0.119, -0.012), Vector2(0.119, 0.012), Vector2(0.112, 0.012)] as Array[Vector2], 24, _c(0.3, 0.31, 0.32), 0)
	mb.mat(0.0, 0.85, MeshBuilder.S_CONCRETE)
	for sx: float in [0.47, 0.77]:
		mb.bbox(Vector3(sx, y0 + 0.045, -0.66), Vector3(0.06, 0.09, 0.22), conc_dk, 0.008)
	mb.mat(0.6, 0.4)
	mb.pipe(Vector3(0.62, y0 + 0.28, -0.66), Vector3(0.62, y0 + 0.34, -0.66), 0.018, steel, 8)
	mb.pipe(Vector3(0.62, y0 + 0.34, -0.66), Vector3(0.3, y0 + 0.34, -0.66), 0.018, steel, 8)
	mb.pipe(Vector3(0.3, y0 + 0.34, -0.66), Vector3(0.3, y0 + 0.34, -0.12), 0.018, steel, 8)
	for k in 3:
		var p := Vector3(0.3, y0, -0.6 + 0.22 * float(k))
		mb.pipe(p, p + Vector3(0, 0.33, 0), 0.01, steel, 6)
	_line(mb, Vector3(-0.84, y0, 0.84), Vector3(-0.46, y0, 0.84), 0.024, _c(0.82, 0.66, 0.12))
	return {"hull": _finish_building(mb, 2.0), "turret": null, "pivot": Vector3.ZERO, "muzzle": Vector3.ZERO, "height": 1.32,
		"smoke": [Vector3(-0.7, y0 + 1.25, -0.56), Vector3(-0.22, y0 + 1.25, -0.56)]}


static func _barracks() -> Dictionary:
	var mb := _mb()
	var y0 := PAD_Y
	_pad(mb, 2.0, 0.34)
	var wallc := _c(0.54, 0.51, 0.44)
	var conc := _c(0.5, 0.495, 0.47)
	var conc_dk := _c(0.38, 0.38, 0.37)
	var roofc := _c(0.25, 0.3, 0.24)
	var steel := _c(0.26, 0.27, 0.28)
	# The bunkhouse: one long block across the back of the plot, rendered
	# block walls under a steep pitched roof of green steel. It is the one
	# steep green roof in a base, and its front slope, turned square to the
	# camera, carries the infantry's rank chevrons, big enough to pick out
	# at any zoom.
	var x0 := -0.9
	var x1 := 0.9
	var zb := -0.88
	var zf := -0.14
	var zr := (zb + zf) * 0.5
	var wall := y0 + 0.3
	var ridge := wall + 0.27
	var rise := (ridge - wall) / (zf - zr)
	var o := 0.06
	var t := 0.024
	var ye := wall - rise * o
	mb.mat(0.0, 0.84, MeshBuilder.S_CONCRETE)
	mb.bbox(Vector3(0, y0 + 0.03, zr), Vector3(x1 - x0 + 0.04, 0.06, zf - zb + 0.04), conc_dk, 0.01)
	mb.mat(0.0, 0.86, MeshBuilder.S_CONCRETE)
	mb.extrude([Vector2(zb, y0 + 0.06), Vector2(zf, y0 + 0.06), Vector2(zf, wall), Vector2(zr, ridge), Vector2(zb, wall)] as Array[Vector2], 0, x0, x1, wallc, 0.01)
	mb.mat(0.4, 0.5, MeshBuilder.S_RIBBED)
	mb.extrude([Vector2(zf + o, ye - t * 0.5), Vector2(zf + o, ye + t * 0.5), Vector2(zr, ridge + t * 0.5 + 0.004), Vector2(zb - o, ye + t * 0.5), Vector2(zb - o, ye - t * 0.5), Vector2(zr, ridge - t * 0.5 + 0.004)] as Array[Vector2], 0, x0 - 0.04, x1 + 0.04, roofc, 0.006)
	# Ridge cap, and two framed vents on the ridge towards the ends.
	mb.mat(0.4, 0.5, MeshBuilder.S_PANEL)
	mb.bbox(Vector3(0, ridge + t * 0.5 + 0.012, zr), Vector3(x1 - x0 + 0.09, 0.02, 0.07), roofc.darkened(0.25), 0.006)
	for vx: float in [-0.66, 0.66]:
		mb.mat(0.4, 0.5, MeshBuilder.S_SHUTTER)
		mb.bbox(Vector3(vx, ridge + 0.05, zr), Vector3(0.16, 0.06, 0.1), _c(0.34, 0.36, 0.34), 0.006)
		mb.mat(0.4, 0.5, MeshBuilder.S_PANEL)
		mb.bbox(Vector3(vx, ridge + 0.088, zr), Vector3(0.2, 0.016, 0.14), roofc, 0.004)
	# The chevrons on the front slope.
	var slope := atan(rise)
	var keep := mb.xf
	mb.xf = keep * Transform3D(Basis(Vector3.RIGHT, slope), Vector3(0, (ye + ridge) * 0.5 + t * 0.5 + 0.003, (zf + o + zr) * 0.5))
	_chevrons(mb, 0.4, 0.15, 2, 0.075, 0.045, 0.03)
	mb.xf = keep
	# Even rhythm of bunkroom windows either side of the entrance.
	for sx: float in [-1.0, 1.0]:
		for k in 3:
			var wx := sx * (0.36 + 0.19 * float(k))
			_glazing(mb, Vector3(wx, y0 + 0.19, zf), Vector3.BACK, 0.12, 0.11, 2, 1 if k == 1 and sx > 0.0 else 0, conc)
	for sx: float in [-1.0, 1.0]:
		_glazing(mb, Vector3(sx * x1, y0 + 0.19, zr), Vector3.RIGHT * sx, 0.3, 0.11, 2, 0, conc)
	_eave(mb, Vector3(x0 - 0.04, ye - t * 0.5 - 0.004, zf + o + 0.004), Vector3(x1 + 0.04, ye - t * 0.5 - 0.004, zf + o + 0.004))
	# The entrance: a flat-roofed porch under the eave, double doors, the
	# infantry insignia on its fascia, a lamp.
	var pf := zf + 0.16
	var ph := y0 + 0.25
	mb.mat(0.0, 0.84, MeshBuilder.S_CONCRETE)
	mb.bbox(Vector3(0, (y0 + ph) * 0.5, (zf + pf) * 0.5 - 0.01), Vector3(0.4, ph - y0, pf - zf + 0.02), conc, 0.01)
	mb.mat(0.4, 0.5, MeshBuilder.S_PANEL)
	mb.bbox(Vector3(0, ph + 0.012, (zf + pf) * 0.5 + 0.005), Vector3(0.46, 0.024, pf - zf + 0.06), roofc, 0.005)
	_door(mb, Vector3(-0.055, y0, pf), Vector3.BACK, _c(0.42, 0.45, 0.4), 0.1, 0.17, false)
	_door(mb, Vector3(0.055, y0, pf), Vector3.BACK, _c(0.42, 0.45, 0.4), 0.1, 0.17, false)
	var kp := _on_wall(mb, Vector3(0, ph - 0.03, pf), Vector3.BACK)
	mb.mat(0.15, 0.6, MeshBuilder.S_PAINT)
	mb.emblem(Vector3(0, 0, 0.002), MeshBuilder.rect_poly(0.3, 0.05), Vector3.RIGHT, Vector3.UP, 0.006, MeshBuilder.team(0.8))
	var pale := _c(0.72, 0.72, 0.68)
	for k in 2:
		var x := -0.035 + 0.07 * float(k)
		var chev: Array[Vector2] = [Vector2(x - 0.025, 0.016), Vector2(x, -0.012), Vector2(x + 0.025, 0.016), Vector2(x + 0.025, 0.004), Vector2(x, -0.022), Vector2(x - 0.025, 0.004)]
		mb.emblem(Vector3(0, 0, 0.008), chev, Vector3.RIGHT, Vector3.UP, 0.003, pale)
	mb.xf = kp
	mb.mat(0.4, 0.5)
	mb.box(Vector3(0, y0 + 0.2, pf + 0.03), Vector3(0.06, 0.016, 0.04), steel)
	mb.mat(0.0, 0.3)
	mb.box(Vector3(0, y0 + 0.191, pf + 0.035), Vector3(0.045, 0.004, 0.03), MeshBuilder.glow(1.0, 0.85, 0.55))
	# A paved approach from the front edge to three shallow steps.
	mb.mat(0.0, 0.85, MeshBuilder.S_CONCRETE)
	mb.bbox(Vector3(0, y0 + 0.003, (pf + 0.17 + 0.95) * 0.5), Vector3(0.28, 0.006, 0.95 - pf - 0.17), _c(0.46, 0.455, 0.44), 0.003)
	for k in 3:
		mb.bbox(Vector3(0, y0 + 0.008 * float(3 - k), pf + 0.03 + 0.045 * float(k)), Vector3(0.3, 0.016 * float(3 - k), 0.05), _c(0.5, 0.495, 0.48), 0.003)
	for k in 4:
		mb.mat(0.0, 0.9, MeshBuilder.S_ASPHALT)
		mb.box(Vector3(0, y0 + 0.0065, pf + 0.32 + 0.14 * float(k)), Vector3(0.27, 0.001, 0.006), _c(0.34, 0.34, 0.33))
	# Parade square on the left, marked out in white, with the flag.
	var w := _c(0.62, 0.62, 0.58)
	mb.mat(0.0, 0.95, MeshBuilder.S_ASPHALT)
	mb.box(Vector3(-0.55, y0 + 0.002, 0.41), Vector3(0.62, 0.004, 0.82), _c(0.27, 0.27, 0.27))
	_line(mb, Vector3(-0.86, y0 + 0.001, 0.0), Vector3(-0.24, y0 + 0.001, 0.0), 0.012, w)
	_line(mb, Vector3(-0.86, y0 + 0.001, 0.82), Vector3(-0.24, y0 + 0.001, 0.82), 0.012, w)
	_line(mb, Vector3(-0.86, y0 + 0.001, 0.0), Vector3(-0.86, y0 + 0.001, 0.82), 0.012, w)
	_line(mb, Vector3(-0.24, y0 + 0.001, 0.0), Vector3(-0.24, y0 + 0.001, 0.82), 0.012, w)
	for k in 3:
		_line(mb, Vector3(-0.72 + 0.17 * float(k), y0 + 0.001, 0.16), Vector3(-0.72 + 0.17 * float(k), y0 + 0.001, 0.22), 0.012, w)
	_flag(mb, Vector3(-0.86, y0, 0.86), 0.95, 0.3)
	# Stores and training, together on the right: a short lean-to with
	# crates, then a little range of figure targets against an earth bank,
	# and a sandbagged firing point at the corner.
	var sx0 := 0.56
	mb.mat(0.6, 0.45, MeshBuilder.S_PAINT)
	for p: Vector3 in [Vector3(sx0, y0, 0.0), Vector3(0.9, y0, 0.0), Vector3(sx0, y0, 0.17), Vector3(0.9, y0, 0.17)]:
		mb.pipe(p, p + Vector3(0, 0.25 if p.x > 0.8 else 0.21, 0), 0.012, steel, 6)
	mb.mat(0.4, 0.5, MeshBuilder.S_RIBBED)
	mb.extrude([Vector2(sx0 - 0.04, y0 + 0.2), Vector2(0.94, y0 + 0.245), Vector2(0.94, y0 + 0.265), Vector2(sx0 - 0.04, y0 + 0.22)] as Array[Vector2], 2, -0.04, 0.21, roofc, 0.005)
	_crate(mb, Vector3(0.8, y0 + 0.06, 0.08), Vector3(0.14, 0.12, 0.14), _c(0.3, 0.34, 0.24), 0.0)
	mb.mat(0.0, 0.95, MeshBuilder.S_ASPHALT)
	mb.extrude([Vector2(0.86, y0), Vector2(0.95, y0), Vector2(0.95, y0 + 0.13), Vector2(0.91, y0 + 0.15)] as Array[Vector2], 2, 0.25, 0.58, _c(0.34, 0.3, 0.24), 0.02)
	for k in 3:
		var tz := 0.31 + 0.11 * float(k)
		var fig: Array[Vector2] = [Vector2(-0.04, 0.0), Vector2(0.04, 0.0), Vector2(0.04, 0.08), Vector2(0.027, 0.1), Vector2(0.012, 0.104), Vector2(0.018, 0.122), Vector2(0.011, 0.14), Vector2(-0.011, 0.14), Vector2(-0.018, 0.122), Vector2(-0.012, 0.104), Vector2(-0.027, 0.1), Vector2(-0.04, 0.08)]
		mb.mat(0.6, 0.45)
		mb.pipe(Vector3(0.84, y0, tz), Vector3(0.84, y0 + 0.04, tz), 0.006, steel, 6)
		mb.mat(0.0, 0.9, MeshBuilder.S_PANEL)
		mb.emblem(Vector3(0.84, y0 + 0.035, tz), fig, Vector3.BACK, Vector3.UP, 0.008, _c(0.52, 0.46, 0.34))
		mb.mat(0.0, 0.8)
		mb.emblem(Vector3(0.8355, y0 + 0.035 + 0.06, tz), MeshBuilder.star_poly(8, 0.02, 0.02), Vector3.BACK, Vector3.UP, 0.002, _c(0.15, 0.14, 0.12))
	_sandbags(mb, Vector3(0.48, y0, 0.86), Vector3(0.9, y0, 0.86), 5, 3)
	_sandbags(mb, Vector3(0.9, y0, 0.84), Vector3(0.9, y0, 0.56), 3, 3)
	_sandbags(mb, Vector3(0.48, y0, 0.84), Vector3(0.48, y0, 0.62), 3, 2)
	return {"hull": _finish_building(mb, 2.0), "turret": null, "pivot": Vector3.ZERO, "muzzle": Vector3.ZERO, "height": 1.0}


static func _works() -> Dictionary:
	var mb := _mb()
	var y0 := PAD_Y
	_pad(mb, 3.0, 0.32)
	var conc := _c(0.5, 0.495, 0.47)
	var conc_dk := _c(0.38, 0.38, 0.37)
	var clad := _c(0.36, 0.39, 0.42)
	var roofc := _c(0.3, 0.31, 0.32)
	var steel := _c(0.24, 0.25, 0.26)
	var yellow := _c(0.74, 0.57, 0.12)
	# Assembly hall: ribbed cladding on a concrete base, under a sawtooth
	# roof whose glazed faces look away, to the north.
	var x0 := -1.34
	var x1 := 1.0
	var zb := -1.34
	var zf := 0.34
	var wall := y0 + 0.64
	var tooth := 0.2
	# The hall is built round a real bay cut into its front: walls either
	# side, a lintel over it, a dark interior behind.
	var dx := -0.42
	var dw := 0.86
	var yt := y0 + 0.54
	var nz := zf - 0.32
	var bay_l := dx - dw * 0.5
	var bay_r := dx + dw * 0.5
	mb.mat(0.0, 0.84, MeshBuilder.S_CONCRETE)
	mb.bbox(Vector3((x0 + x1) * 0.5, y0 + 0.07, (zb + nz) * 0.5), Vector3(x1 - x0 + 0.04, 0.14, nz - zb + 0.02), conc, 0.014)
	mb.bbox(Vector3((x0 + bay_l) * 0.5, y0 + 0.07, (nz + zf) * 0.5 + 0.01), Vector3(bay_l - x0 + 0.04, 0.14, zf - nz + 0.02), conc, 0.014)
	mb.bbox(Vector3((bay_r + x1) * 0.5, y0 + 0.07, (nz + zf) * 0.5 + 0.01), Vector3(x1 - bay_r + 0.04, 0.14, zf - nz + 0.02), conc, 0.014)
	mb.mat(0.4, 0.45, MeshBuilder.S_RIBBED)
	mb.bbox(Vector3((x0 + x1) * 0.5, (y0 + 0.14 + wall) * 0.5, (zb + nz) * 0.5), Vector3(x1 - x0, wall - y0 - 0.14, nz - zb), clad, 0.016)
	mb.bbox(Vector3((x0 + bay_l) * 0.5, (y0 + 0.14 + wall) * 0.5, (nz + zf) * 0.5), Vector3(bay_l - x0, wall - y0 - 0.14, zf - nz + 0.01), clad, 0.016)
	mb.bbox(Vector3((bay_r + x1) * 0.5, (y0 + 0.14 + wall) * 0.5, (nz + zf) * 0.5), Vector3(x1 - bay_r, wall - y0 - 0.14, zf - nz + 0.01), clad, 0.016)
	mb.bbox(Vector3(dx, (yt + wall) * 0.5, (nz + zf) * 0.5), Vector3(dw + 0.02, wall - yt, zf - nz + 0.01), clad, 0.012)
	# Inside the bay: a worn concrete floor running out to the apron, dark
	# lined walls, the hall's lights glimpsed at the back.
	mb.mat(0.0, 0.85, MeshBuilder.S_CONCRETE)
	mb.box(Vector3(dx, y0 + 0.006, (nz + zf) * 0.5), Vector3(dw, 0.012, zf - nz), _c(0.4, 0.4, 0.39))
	mb.mat(0.2, 0.7, MeshBuilder.S_PANEL)
	mb.box(Vector3(dx, (y0 + yt) * 0.5, nz + 0.004), Vector3(dw, yt - y0, 0.008), _c(0.1, 0.1, 0.11))
	for sx: float in [-1.0, 1.0]:
		mb.box(Vector3(dx + sx * (dw * 0.5 - 0.004), (y0 + yt) * 0.5, (nz + zf) * 0.5), Vector3(0.008, yt - y0, zf - nz), _c(0.13, 0.13, 0.14))
	mb.mat(0.0, 0.3)
	mb.box(Vector3(dx, yt - 0.04, nz + 0.01), Vector3(dw * 0.7, 0.012, 0.01), MeshBuilder.glow(0.7, 0.68, 0.6))
	mb.mat(0.5, 0.5, MeshBuilder.S_PAINT)
	mb.bbox(Vector3(dx, y0 + 0.07, nz + 0.1), Vector3(0.36, 0.1, 0.12), MeshBuilder.paint(0.42), 0.01)
	_line(mb, Vector3(dx - 0.25, y0 + 0.012, nz + 0.02), Vector3(dx - 0.25, y0 + 0.012, zf), 0.02, yellow)
	_line(mb, Vector3(dx + 0.25, y0 + 0.012, nz + 0.02), Vector3(dx + 0.25, y0 + 0.012, zf), 0.02, yellow)
	# The front tooth is the deepest, to carry the factory's mark.
	var tw := 0.68
	var teeth: Array[float] = [tw, (zf - zb - tw) * 0.5, (zf - zb - tw) * 0.5]
	var zback := zf
	for k in 3:
		var zfront := zback
		zback = zfront - teeth[k]
		mb.mat(0.4, 0.5, MeshBuilder.S_RIBBED)
		mb.extrude([Vector2(zfront + 0.03, wall - 0.01), Vector2(zback + 0.012, wall + tooth), Vector2(zback - 0.01, wall + tooth), Vector2(zback - 0.01, wall - 0.01)] as Array[Vector2], 0, x0 - 0.03, x1 + 0.03, roofc, 0.006)
		mb.mat(0.35, 0.12)
		mb.box(Vector3((x0 + x1) * 0.5, wall + tooth * 0.5, zback - 0.014), Vector3(x1 - x0 - 0.1, tooth * 0.7, 0.006), _c(0.2, 0.26, 0.3))
	_eave(mb, Vector3(x0 - 0.03, wall - 0.005, zf + 0.04), Vector3(x1 + 0.03, wall - 0.005, zf + 0.04), 0.04)
	# The factory's mark on the front roof slope, square over the vehicle
	# bay: a big team-coloured cog in a pale rim. A cog, not a square patch,
	# so it is not taken for the command buildings' or the lab's marks.
	var slope := atan2(tooth, tw)
	var keep := mb.xf
	mb.xf = keep * Transform3D(Basis(Vector3.RIGHT, slope), Vector3(dx, wall + tooth * 0.5 + 0.006, zf - tw * 0.5 + 0.02))
	_cog(mb, 0.29, 0.028)
	mb.xf = keep
	# Roof plant on the back tooth: two units and a round duct with an elbow.
	_plant(mb, Vector3(0.45, wall + 0.012, zb + 0.32), 2, 0.0, 1.0)
	mb.mat(0.6, 0.35, MeshBuilder.S_PANEL)
	mb.tube(Vector3(-0.1, wall + 0.12, zb + 0.2), 0.045, 0.045, 0.9, 14, _c(0.55, 0.56, 0.57), 0)
	mb.pipe(Vector3(0.35, wall + 0.12, zb + 0.2), Vector3(0.35, wall + 0.0, zb + 0.2), 0.045, _c(0.55, 0.56, 0.57), 14)
	# Furnace stack at the back corner.
	mb.mat(0.45, 0.42, MeshBuilder.S_PANEL)
	var sc := Vector3(-1.12, y0, -1.12)
	mb.lathe(sc, [Vector2(0.0, 0.0), Vector2(0.1, 0.0), Vector2(0.09, 1.55), Vector2(0.1, 1.56), Vector2(0.1, 1.6), Vector2(0.075, 1.6), Vector2(0.075, 1.4), Vector2(0.0, 1.4)] as Array[Vector2], 20, _c(0.5, 0.5, 0.5))
	mb.mat(0.2, 0.55, MeshBuilder.S_PAINT)
	mb.lathe(sc + Vector3(0, 1.36, 0), [Vector2(0.089, -0.04), Vector2(0.098, -0.04), Vector2(0.097, 0.04), Vector2(0.089, 0.04)] as Array[Vector2], 20, MeshBuilder.team(0.9))
	mb.mat(0.2, 0.85)
	mb.lathe(sc + Vector3(0, 1.46, 0), [Vector2(0.088, 0.0), Vector2(0.096, 0.0), Vector2(0.096, 0.1), Vector2(0.088, 0.1)] as Array[Vector2], 20, _c(0.14, 0.13, 0.12))
	# The main bay's frame: jambs banded in hazard paint, the shutter rolled
	# up in its drum under a lintel carrying the team band, floodlights,
	# bollards. The big striped doorway under the cog, the gantry and the
	# hull on its stand say "vehicles are made here".
	mb.mat(0.5, 0.5, MeshBuilder.S_PAINT)
	var bands := 8
	for sx: float in [-1.0, 1.0]:
		var jx := dx + sx * (dw * 0.5 + 0.045)
		var bh := (yt - y0) / float(bands)
		for k in bands:
			var bc := yellow if k % 2 == 0 else _c(0.08, 0.08, 0.08)
			mb.box(Vector3(jx, y0 + bh * (float(k) + 0.5), zf + 0.035), Vector3(0.09, bh, 0.08), bc)
		mb.cyl(Vector3(dx + sx * (dw * 0.5 + 0.06), y0 + 0.06, zf + 0.16), 0.022, 0.022, 0.12, 10, yellow)
		mb.cyl(Vector3(dx + sx * (dw * 0.5 + 0.06), y0 + 0.125, zf + 0.16), 0.024, 0.02, 0.012, 10, _c(0.1, 0.1, 0.1))
	mb.mat(0.35, 0.5, MeshBuilder.S_SHUTTER)
	mb.tube(Vector3(dx, yt - 0.03, zf + 0.03), 0.035, 0.035, dw, 14, _c(0.44, 0.46, 0.48), 0)
	mb.mat(0.5, 0.5, MeshBuilder.S_PAINT)
	mb.bbox(Vector3(dx, yt + 0.035, zf + 0.04), Vector3(dw + 0.2, 0.07, 0.09), steel, 0.01)
	_band(mb, Vector3(dx, yt + 0.035, zf + 0.085), Vector3.BACK, dw + 0.16, 0.05)
	_flood(mb, Vector3(dx - 0.3, yt + 0.0, zf + 0.085), Vector3.BACK)
	_flood(mb, Vector3(dx + 0.3, yt + 0.0, zf + 0.085), Vector3.BACK)
	_shutter(mb, Vector3(0.52, y0 + 0.14, zf), Vector3.BACK, 0.42, 0.4)
	_door(mb, Vector3(0.88, y0 + 0.14, zf), Vector3.BACK, _c(0.42, 0.44, 0.38), 0.11, 0.24, true)
	_glazing(mb, Vector3(0.52, wall - 0.08, zf), Vector3.BACK, 0.7, 0.08, 5, 1)
	for wz: float in [-0.95, -0.45]:
		_glazing(mb, Vector3(x1, wall - 0.12, wz), Vector3.RIGHT, 0.36, 0.1, 3)
	# Apron: the assembly stand with a hull on it, the gantry lowering its
	# turret, lanes marked in yellow.
	var ax := dx
	var az := 0.88
	_line(mb, Vector3(ax - 0.5, y0, zf + 0.26), Vector3(ax - 0.5, y0, 1.44), 0.026, yellow)
	_line(mb, Vector3(ax + 0.5, y0, zf + 0.26), Vector3(ax + 0.5, y0, 1.44), 0.026, yellow)
	mb.mat(0.4, 0.5, MeshBuilder.S_TREAD)
	mb.bbox(Vector3(ax, y0 + 0.02, az), Vector3(0.62, 0.04, 0.9), _c(0.34, 0.35, 0.36), 0.008)
	mb.mat(0.4, 0.5, MeshBuilder.S_PAINT)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			mb.bbox(Vector3(ax + sx * 0.12, y0 + 0.08, az + sz * 0.26), Vector3(0.06, 0.08, 0.06), yellow, 0.008)
	mb.mat(0.4, 0.5, MeshBuilder.S_PAINT)
	mb.bbox(Vector3(ax, y0 + 0.17, az), Vector3(0.34, 0.1, 0.78), MeshBuilder.paint(0.5), 0.014)
	mb.bbox(Vector3(ax, y0 + 0.235, az - 0.06), Vector3(0.4, 0.05, 0.62), MeshBuilder.paint(0.6), 0.012)
	mb.bbox(Vector3(ax, y0 + 0.2, az + 0.34), Vector3(0.4, 0.09, 0.16), MeshBuilder.paint(0.66), 0.01, Vector2(1.0, 0.2), Vector3(0, 0, -0.05))
	for sx: float in [-1.0, 1.0]:
		mb.mat(0.5, 0.6, MeshBuilder.S_TREAD)
		mb.bbox(Vector3(ax + sx * 0.235, y0 + 0.155, az), Vector3(0.1, 0.11, 0.8), _c(0.12, 0.12, 0.12), 0.02)
		for k in 5:
			mb.mat(0.4, 0.5, MeshBuilder.S_PAINT)
			mb.tube(Vector3(ax + sx * 0.29, y0 + 0.15, az - 0.28 + 0.14 * float(k)), 0.045, 0.045, 0.02, 14, MeshBuilder.paint(0.42), 0)
	var gz := az - 0.04
	var gx0 := -1.18
	var gx1 := 0.34
	# Tall enough to stand clear above the hall's eaves: the crane is the
	# factory's outline from any distance.
	var gtop := y0 + 1.0
	for gx: float in [gx0, gx1]:
		mb.mat(0.5, 0.5, MeshBuilder.S_PAINT)
		mb.bbox(Vector3(gx, y0 + 0.012, gz), Vector3(0.14, 0.024, 0.46), steel, 0.006)
		mb.mat(0.4, 0.5, MeshBuilder.S_PAINT)
		_strut(mb, Vector3(gx, y0 + 0.02, gz - 0.2), Vector3(gx, gtop - 0.04, gz - 0.02), 0.056, yellow)
		_strut(mb, Vector3(gx, y0 + 0.02, gz + 0.2), Vector3(gx, gtop - 0.04, gz + 0.02), 0.056, yellow)
		_strut(mb, Vector3(gx, y0 + 0.4, gz - 0.12), Vector3(gx, y0 + 0.4, gz + 0.12), 0.03, yellow)
		var inward := 1.0 if gx < ax else -1.0
		_strut(mb, Vector3(gx, gtop - 0.2, gz), Vector3(gx + inward * 0.16, gtop - 0.04, gz), 0.03, yellow)
	mb.mat(0.4, 0.5, MeshBuilder.S_PAINT)
	var bl := gx1 - gx0 + 0.12
	var bx := (gx0 + gx1) * 0.5
	mb.bbox(Vector3(bx, gtop, gz), Vector3(bl, 0.016, 0.09), yellow, 0.004)
	mb.bbox(Vector3(bx, gtop - 0.045, gz), Vector3(bl, 0.075, 0.018), yellow, 0.004)
	mb.bbox(Vector3(bx, gtop - 0.09, gz), Vector3(bl, 0.016, 0.09), yellow, 0.004)
	_hazard(mb, Vector3(gx0 - 0.06, gtop + 0.009, gz + 0.03), Vector3(gx1 + 0.06, gtop + 0.009, gz + 0.03), 0.02, 0.003)
	mb.mat(0.5, 0.5, MeshBuilder.S_PAINT)
	mb.bbox(Vector3(ax, gtop - 0.075, gz), Vector3(0.2, 0.03, 0.15), _c(0.3, 0.31, 0.3), 0.006)
	mb.mat(0.6, 0.4)
	for wx: float in [-0.07, 0.07]:
		for wz: float in [-1.0, 1.0]:
			mb.tube(Vector3(ax + wx, gtop - 0.08, gz + wz * 0.05), 0.016, 0.016, 0.014, 10, steel, 2)
	mb.mat(0.5, 0.5, MeshBuilder.S_PAINT)
	mb.bbox(Vector3(ax, gtop - 0.14, gz), Vector3(0.16, 0.08, 0.12), yellow.darkened(0.15), 0.01)
	mb.mat(0.6, 0.4)
	mb.tube(Vector3(ax, gtop - 0.14, gz + 0.075), 0.034, 0.034, 0.03, 14, steel, 2)
	var hook := Vector3(ax, y0 + 0.5, gz + 0.02)
	for cx: float in [-0.03, 0.03]:
		mb.pipe(Vector3(ax + cx, gtop - 0.18, gz + 0.02), hook + Vector3(cx, 0.03, 0), 0.006, _c(0.18, 0.18, 0.18), 6)
	mb.mat(0.4, 0.5, MeshBuilder.S_PAINT)
	mb.bbox(hook, Vector3(0.07, 0.06, 0.04), yellow, 0.008)
	mb.mat(0.6, 0.4)
	# The turret on its slings.
	var tc := Vector3(ax, y0 + 0.36, az - 0.02)
	for k in 4:
		var c := tc + Vector3(-0.11 if k % 2 == 0 else 0.11, 0.06, -0.12 if k < 2 else 0.1)
		mb.rod(hook - Vector3(0, 0.03, 0), c, 0.0035, _c(0.15, 0.15, 0.15), 4)
	mb.mat(0.4, 0.5, MeshBuilder.S_PAINT)
	mb.extrude([Vector2(-0.16, -0.17), Vector2(0.16, -0.17), Vector2(0.17, 0.06), Vector2(0.07, 0.18), Vector2(-0.07, 0.18), Vector2(-0.17, 0.06)] as Array[Vector2], 1, tc.y, tc.y + 0.08, MeshBuilder.paint(0.6), 0.012, Vector3(tc.x, 0, tc.z))
	mb.mat(0.8, 0.32)
	mb.tube(Vector3(tc.x, tc.y + 0.04, tc.z + 0.36), 0.022, 0.018, 0.38, 12, _c(0.2, 0.21, 0.2), 2)
	# Stores down the right side: a parts container, tyres, drums.
	mb.mat(0.4, 0.5, MeshBuilder.S_RIBBED)
	mb.bbox(Vector3(1.24, y0 + 0.16, -0.75), Vector3(0.36, 0.32, 1.0), _c(0.34, 0.38, 0.29), 0.012)
	_band(mb, Vector3(1.24, y0 + 0.22, -0.25), Vector3.BACK, 0.36, 0.05)
	_tyres(mb, Vector3(1.22, y0, 0.08), 4)
	_tyres(mb, Vector3(1.22, y0, 0.26), 3)
	_drum(mb, Vector3(1.2, y0, 0.55), _c(0.26, 0.32, 0.38))
	_drum(mb, Vector3(1.32, y0, 0.6), _c(0.26, 0.32, 0.38))
	_drum(mb, Vector3(1.22, y0, 0.68), _c(0.32, 0.34, 0.28))
	return {"hull": _finish_building(mb, 3.0), "turret": null, "pivot": Vector3.ZERO, "muzzle": Vector3.ZERO, "height": 1.7,
		"smoke": [sc + Vector3(0, 1.62, 0)]}


static func _lab() -> Dictionary:
	var mb := _mb()
	var y0 := PAD_Y
	_pad(mb, 2.0, 0.34)
	var pale := _c(0.64, 0.65, 0.64)
	var trim := _c(0.27, 0.28, 0.3)
	var conc_dk := _c(0.38, 0.38, 0.37)
	var steel := _c(0.3, 0.31, 0.32)
	# The laboratory block: pale panels between dark pilasters on a heavy
	# plinth; a dark fascia carries the team band round the roof.
	var x0 := -0.86
	var x1 := 0.56
	var zb := -0.84
	var zf := 0.5
	var top := y0 + 0.44
	var cx := (x0 + x1) * 0.5
	var cz := (zb + zf) * 0.5
	mb.mat(0.0, 0.84, MeshBuilder.S_CONCRETE)
	mb.bbox(Vector3(cx, y0 + 0.04, cz), Vector3(x1 - x0 + 0.06, 0.08, zf - zb + 0.06), conc_dk, 0.012)
	mb.mat(0.25, 0.4, MeshBuilder.S_PANEL)
	mb.bbox(Vector3(cx, y0 + 0.26, cz), Vector3(x1 - x0, 0.36, zf - zb), pale, 0.016)
	mb.mat(0.3, 0.5, MeshBuilder.S_PANEL)
	mb.bbox(Vector3(cx, top - 0.02, cz), Vector3(x1 - x0 + 0.04, 0.07, zf - zb + 0.04), trim, 0.01)
	_band(mb, Vector3(cx, top - 0.02, zf + 0.02), Vector3.BACK, x1 - x0 + 0.04, 0.05)
	_band(mb, Vector3(x1 + 0.02, top - 0.02, cz), Vector3.RIGHT, zf - zb + 0.04, 0.05)
	_membrane(mb, Vector3(cx, top + 0.015, cz), x1 - x0 - 0.04, zf - zb - 0.04, _c(0.3, 0.3, 0.31))
	# Pilasters at the corners and between the bays.
	mb.mat(0.3, 0.5, MeshBuilder.S_PANEL)
	for px: float in [x0, x0 + 0.94, x1]:
		mb.bbox(Vector3(px, y0 + 0.22, zf + 0.015), Vector3(0.06, 0.36, 0.05), trim, 0.008)
	for pz: float in [zb, zf]:
		mb.bbox(Vector3(x1 + 0.015, y0 + 0.22, pz), Vector3(0.05, 0.36, 0.06), trim, 0.008)
	# Broad glazed bays: two on the front, the entrance in the third.
	_glazing(mb, Vector3(x0 + 0.47, y0 + 0.25, zf), Vector3.BACK, 0.82, 0.2, 4, 1, trim)
	_glazing(mb, Vector3(x1, y0 + 0.25, cz), Vector3.RIGHT, 1.14, 0.16, 5, 0, trim)
	var ex := x0 + 1.175
	mb.mat(0.3, 0.5, MeshBuilder.S_PANEL)
	mb.bbox(Vector3(ex, y0 + 0.36, zf + 0.06), Vector3(0.44, 0.03, 0.12), trim, 0.008)
	_glazing(mb, Vector3(ex, y0 + 0.17, zf + 0.002), Vector3.BACK, 0.28, 0.24, 2, 2, trim)
	mb.mat(0.0, 0.3)
	mb.box(Vector3(ex, y0 + 0.343, zf + 0.09), Vector3(0.3, 0.004, 0.02), MeshBuilder.glow(0.55, 0.9, 0.95))
	mb.mat(0.0, 0.85, MeshBuilder.S_CONCRETE)
	mb.bbox(Vector3(ex, y0 + 0.012, zf + 0.12), Vector3(0.42, 0.024, 0.22), _c(0.52, 0.515, 0.5), 0.006)
	# The radome: a low dome of ribbed panels seated in a heavy dark collar
	# with a team band.
	var dc := Vector3(-0.4, top + 0.03, -0.32)
	mb.mat(0.3, 0.5, MeshBuilder.S_PANEL)
	mb.lathe(dc, [Vector2(0.0, 0.0), Vector2(0.39, 0.0), Vector2(0.39, 0.05), Vector2(0.365, 0.06), Vector2(0.0, 0.06)] as Array[Vector2], 40, trim)
	mb.mat(0.2, 0.55, MeshBuilder.S_PAINT)
	mb.lathe(dc + Vector3(0, 0.025, 0), [Vector2(0.391, -0.02), Vector2(0.395, -0.02), Vector2(0.395, 0.02), Vector2(0.391, 0.02)] as Array[Vector2], 40, MeshBuilder.team(0.85))
	var prof: Array[Vector2] = []
	var r := 0.35
	for k in 17:
		var t := PI * 0.5 * float(k) / 16.0
		prof.append(Vector2(cos(t) * r, sin(t) * r * 0.74))
	mb.mat(0.12, 0.42, MeshBuilder.S_PANEL)
	var dome_top := dc + Vector3(0, 0.06, 0)
	var keep_s := mb.xf
	mb.lathe(dome_top, prof, 48, _c(0.7, 0.71, 0.7), 1, Color(0, 0, 0, -1), false, 0.0, true)
	mb.mat(0.3, 0.45)
	for m in 8:
		var a := TAU * float(m) / 8.0
		var d := Vector3(cos(a), 0, sin(a))
		for k in 7:
			var t0 := PI * 0.5 * float(k) / 8.0
			var t1 := PI * 0.5 * float(k + 1) / 8.0
			mb.rod(dome_top + d * cos(t0) * (r + 0.002) + Vector3(0, sin(t0) * r * 0.74 + 0.002, 0), dome_top + d * cos(t1) * (r + 0.002) + Vector3(0, sin(t1) * r * 0.74 + 0.002, 0), 0.004, _c(0.6, 0.61, 0.6), 4)
	mb.xf = keep_s
	# One service strip along the right of the roof: chillers on a shared
	# curb, pipework with elbows down to the gas tanks.
	_plant(mb, Vector3(0.34, top + 0.03, -0.55), 2, PI * 0.5, 0.8)
	# The research mark: an atom on team paint, by the entrance side.
	var am := Vector3(-0.44, top + 0.032, 0.26)
	mb.mat(0.1, 0.7, MeshBuilder.S_PAINT)
	mb.box(am + Vector3(0, 0.004, 0), Vector3(0.36, 0.008, 0.36), MeshBuilder.team(0.72))
	mb.mat(0.05, 0.7, MeshBuilder.S_PAINT)
	for e in 3:
		var rot := PI * float(e) / 3.0
		for k in 28:
			var a0 := TAU * float(k) / 28.0
			var a1 := TAU * float(k + 1) / 28.0
			var p0 := Vector2(cos(a0) * 0.14, sin(a0) * 0.055).rotated(rot)
			var p1 := Vector2(cos(a1) * 0.14, sin(a1) * 0.055).rotated(rot)
			mb.rod(am + Vector3(p0.x, 0.011, -p0.y), am + Vector3(p1.x, 0.011, -p1.y), 0.006, _c(0.66, 0.66, 0.62), 4)
	mb.emblem(am + Vector3(0, 0.008, 0), MeshBuilder.star_poly(10, 0.026, 0.026), Vector3.RIGHT, Vector3.FORWARD, 0.005, _c(0.66, 0.66, 0.62))
	var pipe_c := _c(0.6, 0.61, 0.62)
	mb.mat(0.6, 0.35)
	for k in 2:
		var pz := -0.18 - 0.06 * float(k)
		var py := top + 0.06 + 0.0 * float(k)
		mb.pipe(Vector3(0.32, py, pz), Vector3(x1 + 0.06, py, pz), 0.014, pipe_c, 8)
		mb.pipe(Vector3(x1 + 0.06, py, pz), Vector3(x1 + 0.06, y0 + 0.24, pz), 0.014, pipe_c, 8)
		mb.tube(Vector3(x1 + 0.06, py, pz), 0.02, 0.02, 0.03, 8, steel)
	# Liquid-gas tanks on a plinth by the side wall, behind a low rail.
	mb.mat(0.0, 0.84, MeshBuilder.S_CONCRETE)
	mb.bbox(Vector3(0.74, y0 + 0.02, -0.42), Vector3(0.26, 0.04, 0.62), conc_dk, 0.008)
	for tz: float in [-0.58, -0.28]:
		var tc := Vector3(0.73, y0 + 0.04, tz)
		mb.mat(0.35, 0.32, MeshBuilder.S_PANEL)
		mb.lathe(tc, [Vector2(0.0, 0.0), Vector2(0.085, 0.0), Vector2(0.085, 0.27), Vector2(0.075, 0.31), Vector2(0.045, 0.335), Vector2(0.0, 0.34)] as Array[Vector2], 24, _c(0.66, 0.67, 0.66), 1, Color(0, 0, 0, -1), false, 0.0, true)
		mb.mat(0.4, 0.5)
		for ry: float in [0.09, 0.2]:
			mb.lathe(tc + Vector3(0, ry, 0), [Vector2(0.084, -0.008), Vector2(0.089, -0.008), Vector2(0.089, 0.008), Vector2(0.084, 0.008)] as Array[Vector2], 20, _c(0.5, 0.51, 0.52))
		mb.mat(0.2, 0.55, MeshBuilder.S_PAINT)
		mb.lathe(tc + Vector3(0, 0.245, 0), [Vector2(0.084, -0.018), Vector2(0.088, -0.018), Vector2(0.088, 0.018), Vector2(0.084, 0.018)] as Array[Vector2], 20, MeshBuilder.team(0.85))
	mb.mat(0.6, 0.45, MeshBuilder.S_PAINT)
	for k in 3:
		var p := Vector3(0.88, y0, -0.72 + 0.3 * float(k))
		mb.pipe(p, p + Vector3(0, 0.14, 0), 0.008, steel, 6)
	mb.pipe(Vector3(0.88, y0 + 0.14, -0.72), Vector3(0.88, y0 + 0.14, -0.12), 0.007, steel, 6)
	# Forecourt: one walkway to the door, two bollards with light caps.
	mb.mat(0.0, 0.85, MeshBuilder.S_CONCRETE)
	mb.bbox(Vector3(ex, y0 + 0.006, zf + 0.33), Vector3(0.3, 0.012, 0.22), _c(0.52, 0.515, 0.5), 0.004)
	for sx: float in [-1.0, 1.0]:
		var bp := Vector3(ex + sx * 0.23, y0, zf + 0.3)
		mb.mat(0.5, 0.45)
		mb.tube(bp + Vector3(0, 0.04, 0), 0.022, 0.022, 0.08, 10, trim)
		mb.mat(0.0, 0.3)
		mb.tube(bp + Vector3(0, 0.085, 0), 0.02, 0.02, 0.01, 10, MeshBuilder.glow(0.55, 0.9, 0.95))
	_line(mb, Vector3(-0.82, y0, zf + 0.2), Vector3(0.1, y0, zf + 0.2), 0.02, _c(0.82, 0.82, 0.78))
	var sb := _mb()
	sb.mat(0.6, 0.4)
	sb.tube(Vector3(0, 0.06, 0), 0.016, 0.016, 0.12, 8, steel)
	_dish(sb, Vector3(0, 0.08, 0), 0.12, 0.0)
	mb.mat(0.4, 0.5, MeshBuilder.S_PANEL)
	mb.bbox(Vector3(0.22, top + 0.06, 0.22), Vector3(0.16, 0.06, 0.16), _c(0.5, 0.51, 0.52), 0.008)
	return {"hull": _finish_building(mb, 2.0), "turret": null, "pivot": Vector3.ZERO, "muzzle": Vector3.ZERO,
		"spin": _finish(sb), "spin_pos": Vector3(0.22, top + 0.09, 0.22), "spin_speed": 0.8, "height": 1.15}


## A machine-gun pillbox: an eight-sided cast-concrete body with battered
## walls on a buried footing, four broad, shallow buttresses, firing slits
## under steel lintels, and a low parapet round a recessed bearing collar
## in which a squat armoured gun housing turns.
static func _bunker() -> Dictionary:
	var mb := _mb()
	var conc := _c(0.46, 0.455, 0.43)
	var conc_dk := _c(0.36, 0.36, 0.35)
	var steel := _c(0.24, 0.25, 0.26)
	var none := Color(0, 0, 0, -1)
	mb.mat(0.0, 0.9, MeshBuilder.S_CONCRETE)
	mb.lathe(Vector3(0, -0.04, 0), [Vector2(0.0, 0.0), Vector2(0.47, 0.0), Vector2(0.47, 0.06), Vector2(0.45, 0.075), Vector2(0.0, 0.075)] as Array[Vector2], 8, conc_dk, 1, none, true)
	mb.mat(0.0, 0.86, MeshBuilder.S_CONCRETE)
	mb.lathe(Vector3(0, 0.03, 0), [Vector2(0.0, 0.0), Vector2(0.43, 0.0), Vector2(0.395, 0.22), Vector2(0.0, 0.22)] as Array[Vector2], 8, conc, 1, none, true)
	for k in 4:
		var keep := mb.xf
		mb.xf = keep * Transform3D(Basis(Vector3.UP, PI * 0.25 + PI * 0.5 * float(k)), Vector3.ZERO)
		mb.extrude([Vector2(0.32, -0.01), Vector2(0.48, -0.01), Vector2(0.48, 0.03), Vector2(0.36, 0.17)] as Array[Vector2], 2, -0.13, 0.13, conc, 0.016)
		mb.xf = keep
	# Roof slab and a low chamfered parapet round the recessed collar.
	mb.mat(0.0, 0.86, MeshBuilder.S_CONCRETE)
	mb.lathe(Vector3.ZERO, [Vector2(0.0, 0.25), Vector2(0.41, 0.25), Vector2(0.41, 0.29), Vector2(0.39, 0.305), Vector2(0.33, 0.305), Vector2(0.315, 0.295), Vector2(0.315, 0.27), Vector2(0.0, 0.27)] as Array[Vector2], 8, conc, 1, none, true)
	mb.mat(0.0, 1.0)
	mb.lathe(Vector3.ZERO, [Vector2(0.0, 0.271), Vector2(0.21, 0.271)] as Array[Vector2], 24, _c(0.03, 0.03, 0.035))
	mb.mat(0.6, 0.45, MeshBuilder.S_PAINT)
	mb.lathe(Vector3.ZERO, [Vector2(0.215, 0.27), Vector2(0.25, 0.27), Vector2(0.25, 0.285), Vector2(0.215, 0.285)] as Array[Vector2], 24, steel)
	# Firing slits on the five faces toward the front, door at the back.
	for k in 5:
		var a := PI * 0.25 * float(k)
		var out := Vector3(cos(a), 0, sin(a))
		var keep := _on_wall(mb, out * 0.372 + Vector3(0, 0.17, 0), out)
		mb.mat(0.0, 1.0)
		mb.box(Vector3(0, 0, 0.006), Vector3(0.17, 0.04, 0.012), _c(0.02, 0.02, 0.022))
		mb.mat(0.6, 0.45, MeshBuilder.S_PAINT)
		mb.bbox(Vector3(0, 0.032, 0.012), Vector3(0.22, 0.02, 0.03), steel, 0.004)
		mb.bbox(Vector3(0, -0.03, 0.016), Vector3(0.2, 0.012, 0.035), conc_dk, 0.004)
		mb.xf = keep
	_door(mb, Vector3(0, 0.03, -0.38), Vector3.FORWARD, _c(0.3, 0.32, 0.3), 0.13, 0.18, false)
	mb.mat(0.0, 0.86, MeshBuilder.S_CONCRETE)
	mb.bbox(Vector3(0, 0.015, -0.47), Vector3(0.2, 0.03, 0.08), conc_dk, 0.006)
	# The gun housing: low, flat-roofed, chamfered; a compact receiver and
	# one machine gun with a slotted cooling jacket.
	var tb := _mb()
	var arm := _c(0.3, 0.32, 0.28)
	tb.mat(0.6, 0.45, MeshBuilder.S_PAINT)
	tb.tube(Vector3(0, 0.012, 0), 0.2, 0.2, 0.024, 24, steel)
	tb.mat(0.45, 0.5, MeshBuilder.S_PAINT)
	tb.extrude([Vector2(-0.15, -0.13), Vector2(0.15, -0.13), Vector2(0.17, 0.02), Vector2(0.1, 0.14), Vector2(-0.1, 0.14), Vector2(-0.17, 0.02)] as Array[Vector2], 1, 0.024, 0.11, arm, 0.022)
	tb.bbox(Vector3(0, 0.07, 0.15), Vector3(0.1, 0.06, 0.05), arm.darkened(0.1), 0.012)
	tb.mat(0.2, 0.6, MeshBuilder.S_PAINT)
	tb.box(Vector3(0.0, 0.1115, -0.03), Vector3(0.13, 0.003, 0.1), MeshBuilder.team(0.8))
	for sx: float in [-1.0, 1.0]:
		_mark(tb, Vector3(sx * 0.1605, 0.065, -0.06), Vector3.RIGHT * sx, 0.11, 0.045, 0.8)
	tb.mat(0.6, 0.45)
	var gun := _c(0.2, 0.21, 0.21)
	tb.bbox(Vector3(0, 0.07, 0.2), Vector3(0.045, 0.04, 0.07), gun, 0.006)
	tb.tube(Vector3(0, 0.072, 0.3), 0.02, 0.02, 0.14, 12, _c(0.25, 0.26, 0.26), 2)
	tb.mat(0.0, 1.0)
	for k in 3:
		for sx: float in [-1.0, 1.0]:
			tb.box(Vector3(sx * 0.0195, 0.072, 0.255 + 0.045 * float(k)), Vector3(0.004, 0.012, 0.022), _c(0.03, 0.03, 0.03))
	tb.mat(0.7, 0.38)
	tb.lathe(Vector3(0, 0.072, 0), [Vector2(0.0, 0.37), Vector2(0.011, 0.37), Vector2(0.01, 0.45), Vector2(0.015, 0.455), Vector2(0.015, 0.48), Vector2(0.007, 0.48), Vector2(0.007, 0.465), Vector2(0.0, 0.465)] as Array[Vector2], 10, gun, 2)
	return {"hull": _finish_building(mb, 0.95, true), "turret": _finish(tb), "pivot": Vector3(0, 0.272, 0), "muzzle": Vector3(0, 0.072, 0.48), "height": 0.5}


## An anti-tank gun in a dug-in emplacement: a low earth bank, a sunken
## concrete floor with a dark steel race, sandbags behind; the gun turns on
## a pedestal behind one bevelled, clipped shield braced to its cradle.
static func _at_gun() -> Dictionary:
	var mb := _mb()
	var conc := _c(0.34, 0.335, 0.32)
	var earth := _c(0.33, 0.31, 0.25)
	var steel := _c(0.22, 0.23, 0.24)
	mb.mat(0.0, 0.95, MeshBuilder.S_ASPHALT)
	mb.lathe(Vector3.ZERO, [Vector2(0.26, -0.03), Vector2(0.47, -0.03), Vector2(0.44, 0.015), Vector2(0.39, 0.05), Vector2(0.34, 0.06), Vector2(0.3, 0.052), Vector2(0.27, 0.035), Vector2(0.26, 0.02), Vector2(0.26, -0.03)] as Array[Vector2], 32, earth, 1, Color(0, 0, 0, -1), false, 0.0, true)
	mb.mat(0.0, 0.86, MeshBuilder.S_CONCRETE)
	mb.lathe(Vector3.ZERO, [Vector2(0.0, 0.0), Vector2(0.265, 0.0), Vector2(0.265, 0.02), Vector2(0.0, 0.02)] as Array[Vector2], 28, conc)
	mb.mat(0.6, 0.45, MeshBuilder.S_PAINT)
	mb.lathe(Vector3.ZERO, [Vector2(0.18, 0.02), Vector2(0.22, 0.02), Vector2(0.22, 0.03), Vector2(0.18, 0.03)] as Array[Vector2], 28, steel)
	# A blast wall of sandbags round the back half of the bank.
	for row in 2:
		var n := 9 - row
		for i in n:
			var a := PI * (1.08 + 0.84 * (float(i) + 0.5 + 0.5 * float(row)) / 9.0)
			var j := sin(float(i * 7 + row * 3) * 1.7)
			_sack(mb, Vector3(cos(a) * 0.37, 0.07 + 0.04 * float(row), sin(a) * 0.37), -a + PI, 0.15, 0.085, 0.048, _c(0.36 + 0.03 * j, 0.33 + 0.03 * j, 0.24))
	_crate(mb, Vector3(-0.15, 0.06, -0.18), Vector3(0.12, 0.07, 0.08), _c(0.3, 0.34, 0.24), 0.6)
	_crate(mb, Vector3(0.16, 0.06, -0.17), Vector3(0.12, 0.07, 0.08), _c(0.3, 0.34, 0.24), -0.6)
	var tb := _mb()
	var arm := _c(0.33, 0.35, 0.29)
	var gm := _c(0.33, 0.34, 0.35)
	tb.mat(0.6, 0.45, MeshBuilder.S_PAINT)
	tb.tube(Vector3(0, 0.01, 0), 0.17, 0.17, 0.02, 24, steel)
	tb.mat(0.45, 0.5, MeshBuilder.S_PAINT)
	tb.lathe(Vector3(0, 0.02, 0), [Vector2(0.0, 0.0), Vector2(0.09, 0.0), Vector2(0.075, 0.09), Vector2(0.0, 0.09)] as Array[Vector2], 16, arm)
	# Cradle, trunnion plates and pins, the breech block behind.
	tb.bbox(Vector3(0, 0.14, -0.02), Vector3(0.1, 0.05, 0.26), arm.darkened(0.1), 0.012)
	for sx: float in [-1.0, 1.0]:
		tb.extrude([Vector2(-0.08, 0.1), Vector2(0.06, 0.1), Vector2(0.03, 0.22), Vector2(-0.04, 0.22)] as Array[Vector2], 0, sx * 0.06, sx * 0.08, arm, 0.006)
		tb.mat(0.6, 0.4)
		tb.tube(Vector3(sx * 0.085, 0.2, 0.0), 0.022, 0.022, 0.02, 12, steel, 0)
		tb.mat(0.45, 0.5, MeshBuilder.S_PAINT)
	# One shield: thin plates with clipped corners and a collared opening,
	# angled wings, two braces back to the cradle.
	var keep := tb.xf
	tb.xf = keep * Transform3D(Basis(Vector3.RIGHT, -0.14), Vector3(0, 0.0, 0.12))
	tb.extrude([Vector2(-0.21, 0.07), Vector2(0.21, 0.07), Vector2(0.21, 0.24), Vector2(0.15, 0.3), Vector2(0.03, 0.3), Vector2(0.03, 0.25), Vector2(-0.03, 0.25), Vector2(-0.03, 0.3), Vector2(-0.15, 0.3), Vector2(-0.21, 0.24)] as Array[Vector2], 2, 0.0, 0.014, arm, 0.005)
	tb.mat(0.2, 0.6, MeshBuilder.S_PAINT)
	tb.box(Vector3(-0.12, 0.19, 0.0155), Vector3(0.12, 0.075, 0.003), MeshBuilder.team(0.8))
	tb.xf = keep
	tb.mat(0.45, 0.5, MeshBuilder.S_PAINT)
	for sx: float in [-1.0, 1.0]:
		keep = tb.xf
		tb.xf = keep * Transform3D(Basis(Vector3.UP, sx * 0.55), Vector3(sx * 0.21, 0.0, 0.115))
		tb.extrude([Vector2(-0.007, 0.08), Vector2(0.007, 0.08), Vector2(0.007, 0.23), Vector2(-0.007, 0.21)] as Array[Vector2], 2, -0.11, 0.0, arm, 0.004)
		tb.xf = keep
		_strut(tb, Vector3(sx * 0.12, 0.14, 0.1), Vector3(sx * 0.05, 0.14, -0.02), 0.018, arm)
	tb.mat(0.6, 0.4)
	tb.lathe(Vector3(0, 0.2, 0.0), [Vector2(0.03, 0.09), Vector2(0.046, 0.09), Vector2(0.046, 0.15), Vector2(0.03, 0.15)] as Array[Vector2], 16, arm.darkened(0.15), 2)
	# Barrel: breech, sleeve, tapered tube, a two-baffle muzzle brake with
	# open sides and a dark bore.
	tb.mat(0.7, 0.36)
	var bc := Vector3(0, 0.2, 0)
	tb.bbox(bc + Vector3(0, -0.005, -0.2), Vector3(0.08, 0.07, 0.1), steel, 0.01)
	tb.lathe(bc, [Vector2(0.0, -0.15), Vector2(0.042, -0.15), Vector2(0.042, 0.14), Vector2(0.032, 0.16), Vector2(0.03, 0.2), Vector2(0.025, 0.6), Vector2(0.0, 0.6)] as Array[Vector2], 16, gm, 2)
	tb.tube(bc + Vector3(0, 0.052, -0.02), 0.018, 0.018, 0.3, 10, gm.darkened(0.2), 2)
	for bz: float in [0.61, 0.69]:
		tb.lathe(bc, [Vector2(0.017, bz), Vector2(0.044, bz), Vector2(0.044, bz + 0.035), Vector2(0.017, bz + 0.035)] as Array[Vector2], 16, gm, 2)
	for sx: float in [-1.0, 1.0]:
		tb.box(bc + Vector3(sx * 0.03, 0, 0.665), Vector3(0.012, 0.03, 0.045), gm)
	tb.mat(0.0, 1.0)
	tb.lathe(bc, [Vector2(0.0, 0.6), Vector2(0.017, 0.6), Vector2(0.017, 0.725), Vector2(0.0, 0.725)] as Array[Vector2], 12, _c(0.03, 0.03, 0.03), 2)
	return {"hull": _finish_building(mb, 0.0), "turret": _finish(tb), "pivot": Vector3(0, 0.03, 0), "muzzle": Vector3(0, 0.2, 0.725), "height": 0.55}


static func _wall() -> Dictionary:
	var mb := MeshBuilder.new()
	# Four earth-filled gabion cells: fabric liner in a welded mesh cage.
	for ix: float in [-1.0, 1.0]:
		for iz: float in [-1.0, 1.0]:
			var c := Vector3(ix * 0.24, 0.0, iz * 0.24)
			var j := sin(ix * 2.3 + iz * 4.1)
			mb.mat(0.0, 1.0, MeshBuilder.S_FABRIC)
			mb.bbox(c + Vector3(0, 0.215, 0), Vector3(0.45, 0.43, 0.45), _c(0.56 + 0.03 * j, 0.52 + 0.03 * j, 0.41), 0.03)
			mb.mat(0.0, 1.0, MeshBuilder.S_ASPHALT)
			mb.bbox(c + Vector3(0, 0.44, 0), Vector3(0.37, 0.05, 0.37), _c(0.3, 0.25, 0.19), 0.02, Vector2(0.7, 0.7))
			mb.mat(0.8, 0.35)
			var steel := _c(0.42, 0.43, 0.44)
			for sx: float in [-1.0, 1.0]:
				for sz: float in [-1.0, 1.0]:
					mb.box(c + Vector3(sx * 0.222, 0.22, sz * 0.222), Vector3(0.008, 0.45, 0.008), steel)
			for y: float in [0.15, 0.3, 0.445]:
				for sgn: float in [-1.0, 1.0]:
					mb.box(c + Vector3(0, y, sgn * 0.227), Vector3(0.45, 0.006, 0.006), steel)
					mb.box(c + Vector3(sgn * 0.227, y, 0), Vector3(0.006, 0.006, 0.45), steel)
	mb.mat(0.2, 0.6)
	mb.box(Vector3(0.24, 0.34, 0.47), Vector3(0.12, 0.07, 0.006), MeshBuilder.team())
	mb.box(Vector3(-0.24, 0.34, -0.47), Vector3(0.12, 0.07, 0.006), MeshBuilder.team())
	mb.box(Vector3(0, 0.471, 0), Vector3(0.16, 0.006, 0.16), MeshBuilder.team(0.9))
	return {"hull": _finish_building(mb, 0.9), "turret": null, "pivot": Vector3.ZERO, "muzzle": Vector3.ZERO, "height": 0.5}


static func _tower() -> Dictionary:
	var mb := _mb()
	var steel := _c(0.28, 0.29, 0.3)
	var conc := _c(0.47, 0.465, 0.44)
	var conc_dk := _c(0.37, 0.37, 0.36)
	var shell := _c(0.44, 0.46, 0.42)
	var roofc := _c(0.22, 0.225, 0.23)
	mb.mat(0.0, 0.88, MeshBuilder.S_CONCRETE)
	mb.bbox(Vector3(0, 0.02, 0), Vector3(0.84, 0.04, 0.84), conc_dk, 0.01)
	# Four stout legs on concrete piers, leaning in, one X-brace per face
	# in each of three bays, a ring beam at every level.
	var deck := 1.2
	var levels: Array[float] = [0.1, 0.65, deck]
	var half := func(y: float) -> float: return lerpf(0.32, 0.21, (y - 0.1) / (deck - 0.1))
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			mb.mat(0.0, 0.88, MeshBuilder.S_CONCRETE)
			mb.bbox(Vector3(sx * 0.32, 0.07, sz * 0.32), Vector3(0.15, 0.1, 0.15), conc, 0.015)
			mb.mat(0.5, 0.45, MeshBuilder.S_PAINT)
			_strut(mb, Vector3(sx * 0.32, 0.1, sz * 0.32), Vector3(sx * 0.21, deck, sz * 0.21), 0.05, steel)
	mb.mat(0.5, 0.45, MeshBuilder.S_PAINT)
	for li in levels.size():
		var y: float = levels[li]
		var h: float = half.call(y)
		if li > 0:
			for sgn: float in [-1.0, 1.0]:
				_strut(mb, Vector3(-h, y, sgn * h), Vector3(h, y, sgn * h), 0.036, steel)
				_strut(mb, Vector3(sgn * h, y, -h), Vector3(sgn * h, y, h), 0.036, steel)
		if li < levels.size() - 1:
			var y1: float = levels[li + 1]
			var h1: float = half.call(y1)
			for sgn: float in [-1.0, 1.0]:
				_strut(mb, Vector3(-h, y, sgn * h), Vector3(h1, y1, sgn * h1), 0.032, steel)
				_strut(mb, Vector3(h, y, sgn * h), Vector3(-h1, y1, sgn * h1), 0.032, steel)
				_strut(mb, Vector3(sgn * h, y, -h), Vector3(sgn * h1, y1, h1), 0.032, steel)
				_strut(mb, Vector3(sgn * h, y, h), Vector3(sgn * h1, y1, -h1), 0.032, steel)
	# Ladder up the right side, clear of the front.
	_ladder(mb, Vector3(0.3, 0.04, 0.0), Vector3.RIGHT, deck)
	# Deck of tread plate with a solid steel apron and a stout rail.
	mb.mat(0.6, 0.5, MeshBuilder.S_TREAD)
	mb.bbox(Vector3(0, deck + 0.02, 0), Vector3(0.7, 0.04, 0.7), _c(0.32, 0.33, 0.34), 0.008)
	mb.mat(0.4, 0.5, MeshBuilder.S_PANEL)
	for sgn: float in [-1.0, 1.0]:
		mb.bbox(Vector3(0, deck + 0.075, sgn * 0.345), Vector3(0.7, 0.07, 0.014), steel, 0.004)
		mb.bbox(Vector3(sgn * 0.345, deck + 0.075, 0), Vector3(0.014, 0.07, 0.68), steel, 0.004)
	mb.mat(0.6, 0.45)
	for sgn: float in [-1.0, 1.0]:
		mb.pipe(Vector3(-0.35, deck + 0.13, sgn * 0.345), Vector3(0.35, deck + 0.13, sgn * 0.345), 0.009, steel, 6)
		mb.pipe(Vector3(sgn * 0.345, deck + 0.13, -0.35), Vector3(sgn * 0.345, deck + 0.13, 0.35), 0.009, steel, 6)
		for k in 3:
			mb.pipe(Vector3(-0.345 + 0.345 * float(k), deck + 0.04, sgn * 0.345), Vector3(-0.345 + 0.345 * float(k), deck + 0.13, sgn * 0.345), 0.008, steel, 6)
	# The lookout: a light shell below, broad windows all round between
	# corner posts, the room lit faintly behind; a thin roof.
	var cy := deck + 0.04
	mb.mat(0.3, 0.5, MeshBuilder.S_PANEL)
	mb.bbox(Vector3(0, cy + 0.04, 0), Vector3(0.5, 0.08, 0.5), shell, 0.01)
	mb.mat(0.0, 1.0)
	mb.box(Vector3(0, cy + 0.2, 0), Vector3(0.44, 0.24, 0.44), _c(0.07, 0.075, 0.08))
	mb.mat(0.0, 0.3)
	mb.box(Vector3(0, cy + 0.315, 0), Vector3(0.36, 0.006, 0.36), MeshBuilder.glow(0.42, 0.46, 0.46))
	mb.mat(0.35, 0.1)
	for k in 4:
		var a := PI * 0.5 * float(k)
		var out := Vector3(sin(a), 0, cos(a))
		var keep := _on_wall(mb, out * 0.235 + Vector3(0, cy + 0.2, 0), out)
		mb.mat(0.55, 0.06)
		mb.box(Vector3(0, 0, 0.004), Vector3(0.44, 0.22, 0.006), _c(0.2, 0.26, 0.3), Vector2.ONE, Vector3(0, 0, 0.02))
		mb.mat(0.6, 0.45)
		mb.box(Vector3(0, 0, 0.01), Vector3(0.016, 0.22, 0.012), _c(0.2, 0.21, 0.22), Vector2.ONE, Vector3(0, 0, 0.02))
		mb.mat(0.35, 0.1)
		mb.xf = keep
	mb.mat(0.5, 0.45, MeshBuilder.S_PAINT)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			mb.bbox(Vector3(sx * 0.235, cy + 0.2, sz * 0.235), Vector3(0.04, 0.25, 0.04), shell.darkened(0.25), 0.006, Vector2.ONE, Vector3(sx * 0.02, 0, sz * 0.02))
	mb.mat(0.3, 0.5, MeshBuilder.S_PANEL)
	mb.bbox(Vector3(0, cy + 0.335, 0), Vector3(0.54, 0.04, 0.54), shell, 0.008)
	for k in 4:
		var a := PI * 0.5 * float(k)
		_band(mb, Vector3(sin(a), 0, cos(a)) * 0.27 + Vector3(0, cy + 0.335, 0), Vector3(sin(a), 0, cos(a)), 0.54, 0.04)
	mb.mat(0.0, 0.85, MeshBuilder.S_ASPHALT)
	mb.bbox(Vector3(0, cy + 0.362, 0), Vector3(0.5, 0.02, 0.5), roofc, 0.004)
	mb.mat(0.3, 0.5, MeshBuilder.S_PANEL)
	_parapet(mb, Vector3(0, cy + 0.358, 0), 0.54, 0.54, shell.darkened(0.1), 0.03, 0.025)
	mb.mat(0.1, 0.7, MeshBuilder.S_PAINT)
	mb.box(Vector3(0.1, cy + 0.376, 0.1), Vector3(0.15, 0.005, 0.15), MeshBuilder.team(0.72))
	# A searchlight on a turning yoke on the roof.
	var sb := _mb()
	sb.mat(0.6, 0.4)
	sb.tube(Vector3(0, 0.015, 0), 0.045, 0.045, 0.03, 14, steel)
	for sx: float in [-1.0, 1.0]:
		sb.bbox(Vector3(sx * 0.055, 0.07, 0), Vector3(0.014, 0.09, 0.03), steel, 0.004)
	var lk := sb.xf
	sb.xf = Transform3D(Basis(Vector3.RIGHT, 0.25), Vector3(0, 0.085, 0))
	sb.mat(0.5, 0.45)
	sb.lathe(Vector3.ZERO, [Vector2(0.0, -0.06), Vector2(0.035, -0.06), Vector2(0.048, 0.02), Vector2(0.05, 0.05), Vector2(0.04, 0.05)] as Array[Vector2], 16, _c(0.26, 0.27, 0.28), 2)
	sb.mat(0.0, 0.3)
	sb.tube(Vector3(0, 0, 0.046), 0.041, 0.041, 0.004, 16, MeshBuilder.glow(0.95, 0.92, 0.8), 2)
	sb.xf = lk
	return {"hull": _finish_building(mb, 0.9), "turret": null, "pivot": Vector3.ZERO, "muzzle": Vector3.ZERO,
		"spin": _finish(sb), "spin_pos": Vector3(-0.1, cy + 0.372, -0.1), "spin_speed": 0.9, "height": 1.85}


static func _depot() -> Dictionary:
	var mb := _mb()
	var y0 := PAD_Y
	_pad(mb, 2.0, 0.32)
	var steel := _c(0.26, 0.27, 0.28)
	var yellow := _c(0.74, 0.57, 0.12)
	var conc := _c(0.5, 0.495, 0.47)
	var roofc := _c(0.34, 0.37, 0.4)
	# Service bay: two raised rails a vehicle drives onto, marked out in
	# yellow, a drain between them.
	var bx := -0.38
	_line(mb, Vector3(bx - 0.5, y0, -0.88), Vector3(bx - 0.5, y0, 0.9), 0.026, yellow)
	_line(mb, Vector3(bx + 0.5, y0, -0.88), Vector3(bx + 0.5, y0, 0.9), 0.026, yellow)
	for sx: float in [-1.0, 1.0]:
		var rx := bx + sx * 0.2
		mb.mat(0.5, 0.5, MeshBuilder.S_TREAD)
		mb.extrude([Vector2(-0.7, 0.0), Vector2(-0.52, 0.09), Vector2(0.42, 0.09), Vector2(0.6, 0.0)] as Array[Vector2], 0, rx - 0.07, rx + 0.07, _c(0.36, 0.37, 0.38), 0.008, Vector3(0, y0, 0))
		_hazard(mb, Vector3(rx - 0.072, y0 + 0.08, -0.52), Vector3(rx - 0.072, y0 + 0.08, 0.42), 0.006, 0.02)
		_hazard(mb, Vector3(rx + 0.072, y0 + 0.08, -0.52), Vector3(rx + 0.072, y0 + 0.08, 0.42), 0.006, 0.02)
	# The rails ride on a four-post lift: posts at the corners, a
	# crossmember at each end, a hydraulic unit at the back post.
	mb.mat(0.5, 0.5, MeshBuilder.S_PAINT)
	for sz: float in [-0.5, 0.4]:
		mb.bbox(Vector3(bx, y0 + 0.07, sz), Vector3(0.6, 0.04, 0.06), _c(0.3, 0.31, 0.32), 0.006)
		for sx: float in [-1.0, 1.0]:
			mb.bbox(Vector3(bx + sx * 0.32, y0 + 0.16, sz), Vector3(0.06, 0.32, 0.06), yellow, 0.008)
			mb.bbox(Vector3(bx + sx * 0.32, y0 + 0.012, sz), Vector3(0.1, 0.024, 0.1), steel, 0.004)
	mb.bbox(Vector3(bx + 0.4, y0 + 0.08, -0.5), Vector3(0.08, 0.16, 0.08), _c(0.3, 0.31, 0.32), 0.008)
	mb.mat(0.0, 1.0)
	mb.box(Vector3(bx, y0 + 0.003, -0.05), Vector3(0.22, 0.006, 0.8), _c(0.08, 0.08, 0.085))
	# A short canopy over the back of the bay on four columns, the wrench
	# painted on its roof, a team fascia along its front edge.
	var cz0 := -0.92
	var cz1 := -0.22
	mb.mat(0.6, 0.45, MeshBuilder.S_PAINT)
	for sx: float in [-1.0, 1.0]:
		for cz: float in [cz0 + 0.04, cz1 - 0.04]:
			mb.bbox(Vector3(bx + sx * 0.55, y0 + 0.3, cz), Vector3(0.05, 0.6, 0.05), steel, 0.008)
			mb.mat(0.0, 0.85, MeshBuilder.S_CONCRETE)
			mb.bbox(Vector3(bx + sx * 0.55, y0 + 0.02, cz), Vector3(0.1, 0.04, 0.1), conc, 0.008)
			mb.mat(0.6, 0.45, MeshBuilder.S_PAINT)
	mb.bbox(Vector3(bx, y0 + 0.6, cz1 - 0.04), Vector3(1.16, 0.05, 0.04), steel, 0.008)
	mb.bbox(Vector3(bx, y0 + 0.6, cz0 + 0.04), Vector3(1.16, 0.05, 0.04), steel, 0.008)
	var keep := mb.xf
	mb.xf = keep * Transform3D(Basis(Vector3.RIGHT, 0.08), Vector3(bx, y0 + 0.65, (cz0 + cz1) * 0.5))
	mb.mat(0.4, 0.45, MeshBuilder.S_RIBBED)
	mb.bbox(Vector3.ZERO, Vector3(1.24, 0.03, cz1 - cz0 + 0.12), roofc, 0.008)
	_roof_mark(mb, Vector3(-0.28, 0.016, 0.0), 0.3, 2)
	mb.xf = keep
	_eave(mb, Vector3(bx - 0.62, y0 + 0.625, cz1 + 0.07), Vector3(bx + 0.62, y0 + 0.625, cz1 + 0.07), 0.04)
	mb.mat(0.0, 0.3)
	mb.box(Vector3(bx, y0 + 0.595, (cz0 + cz1) * 0.5), Vector3(0.5, 0.01, 0.04), MeshBuilder.glow(0.9, 0.88, 0.8))
	# Under the canopy: the repair cabinet with a hose reel, a tool trolley.
	mb.mat(0.4, 0.5, MeshBuilder.S_PANEL)
	mb.bbox(Vector3(bx - 0.1, y0 + 0.14, cz0 + 0.12), Vector3(0.62, 0.28, 0.16), _c(0.3, 0.32, 0.34), 0.012)
	mb.mat(0.5, 0.5)
	for k in 4:
		mb.box(Vector3(bx - 0.34 + 0.155 * float(k), y0 + 0.15, cz0 + 0.202), Vector3(0.13, 0.22, 0.006), _c(0.38, 0.4, 0.42))
	_band(mb, Vector3(bx - 0.1, y0 + 0.26, cz0 + 0.2), Vector3.BACK, 0.62, 0.035)
	mb.mat(0.4, 0.5, MeshBuilder.S_PAINT)
	mb.tube(Vector3(bx + 0.34, y0 + 0.2, cz0 + 0.13), 0.07, 0.07, 0.05, 16, _c(0.6, 0.18, 0.12), 2)
	mb.mat(0.0, 0.9)
	mb.tube(Vector3(bx + 0.34, y0 + 0.2, cz0 + 0.16), 0.055, 0.055, 0.02, 16, _c(0.08, 0.08, 0.08), 2)
	# An articulated repair arm by the rails, reaching over the bay.
	var ap := Vector3(bx + 0.46, y0, 0.2)
	var j1 := ap + Vector3(0, 0.16, 0)
	var j2 := ap + Vector3(-0.06, 0.4, 0.0)
	var j3 := ap + Vector3(-0.26, 0.34, 0.0)
	mb.mat(0.5, 0.5, MeshBuilder.S_PAINT)
	mb.tube(ap + Vector3(0, 0.025, 0), 0.075, 0.07, 0.05, 18, steel)
	mb.tube(ap + Vector3(0, 0.09, 0), 0.045, 0.045, 0.08, 14, _c(0.3, 0.31, 0.32))
	mb.mat(0.4, 0.5, MeshBuilder.S_PAINT)
	_strut(mb, j1, j2, 0.045, yellow)
	_strut(mb, j2, j3, 0.036, yellow)
	mb.mat(0.6, 0.4)
	for jp: Vector3 in [j1, j2, j3]:
		mb.tube(jp, 0.03, 0.03, 0.065, 12, steel, 2)
	mb.mat(0.85, 0.25)
	mb.pipe(ap + Vector3(0.03, 0.12, 0.03), j2 + Vector3(0.04, -0.08, 0.03), 0.012, _c(0.72, 0.73, 0.74), 8)
	mb.mat(0.5, 0.5, MeshBuilder.S_PAINT)
	mb.pipe(ap + Vector3(0.03, 0.12, 0.03), ap + Vector3(0.025, 0.22, 0.03), 0.02, steel, 8)
	mb.bbox(j3 + Vector3(-0.02, -0.04, 0), Vector3(0.05, 0.07, 0.06), _c(0.3, 0.31, 0.32), 0.008)
	mb.mat(0.7, 0.35)
	mb.pipe(j3 + Vector3(-0.02, -0.075, 0), j3 + Vector3(-0.02, -0.13, 0), 0.01, _c(0.55, 0.55, 0.56), 8)
	# Workshop container down the right, stores beside it.
	mb.mat(0.4, 0.5, MeshBuilder.S_RIBBED)
	mb.bbox(Vector3(0.66, y0 + 0.16, -0.5), Vector3(0.42, 0.32, 0.86), _c(0.34, 0.38, 0.29), 0.012)
	_band(mb, Vector3(0.66, y0 + 0.27, -0.07), Vector3.BACK, 0.42, 0.06)
	_door(mb, Vector3(0.66, y0, -0.07), Vector3.BACK, _c(0.4, 0.42, 0.36), 0.14, 0.2, true)
	_glazing(mb, Vector3(0.45, y0 + 0.2, -0.5), Vector3.LEFT, 0.3, 0.1, 2, 1)
	_ac(mb, Vector3(0.66, y0 + 0.32, -0.72), 0.85)
	_tyres(mb, Vector3(0.84, y0, 0.06), 3, 0.06)
	_drum(mb, Vector3(0.6, y0, 0.06), _c(0.26, 0.32, 0.38))
	_drum(mb, Vector3(0.7, y0, 0.14), _c(0.32, 0.34, 0.28))
	# Crane footing at the front right; the crane itself slews.
	mb.mat(0.0, 0.85, MeshBuilder.S_CONCRETE)
	mb.bbox(Vector3(0.62, y0 + 0.04, 0.6), Vector3(0.3, 0.08, 0.3), conc, 0.015)
	var sb := _mb()
	sb.mat(0.5, 0.5, MeshBuilder.S_PAINT)
	sb.tube(Vector3(0, 0.02, 0), 0.12, 0.12, 0.04, 20, steel)
	sb.bbox(Vector3(0.03, 0.07, 0), Vector3(0.2, 0.06, 0.16), _c(0.3, 0.31, 0.32), 0.012)
	sb.mat(0.4, 0.5, MeshBuilder.S_PAINT)
	sb.bbox(Vector3(0, 0.24, 0), Vector3(0.09, 0.3, 0.09), yellow, 0.012, Vector2(0.8, 0.8))
	sb.mat(0.6, 0.4)
	sb.tube(Vector3(0, 0.4, 0), 0.03, 0.03, 0.13, 12, steel, 2)
	for sz: float in [-1.0, 1.0]:
		sb.bbox(Vector3(0, 0.39, sz * 0.05), Vector3(0.07, 0.06, 0.012), _c(0.3, 0.31, 0.32), 0.004)
	# Tapered box boom reaching in over the bay, a thick ram under it.
	var tip := Vector3(-0.46, 0.52, 0)
	sb.mat(0.4, 0.5, MeshBuilder.S_PAINT)
	sb.extrude([Vector2(0.06, 0.37), Vector2(0.06, 0.43), Vector2(tip.x, tip.y + 0.02), Vector2(tip.x, tip.y - 0.02)] as Array[Vector2], 2, -0.03, 0.03, yellow, 0.008)
	sb.mat(0.85, 0.25)
	sb.pipe(Vector3(-0.03, 0.2, 0), Vector3(-0.2, 0.41, 0), 0.016, _c(0.72, 0.73, 0.74), 10)
	sb.mat(0.5, 0.5, MeshBuilder.S_PAINT)
	sb.pipe(Vector3(-0.02, 0.17, 0), Vector3(-0.1, 0.29, 0), 0.026, _c(0.3, 0.31, 0.32), 10)
	sb.mat(0.6, 0.4)
	sb.tube(tip, 0.022, 0.022, 0.07, 10, steel, 2)
	sb.pipe(tip + Vector3(0, -0.02, 0), tip + Vector3(0, -0.24, 0), 0.006, _c(0.16, 0.16, 0.16), 6)
	sb.mat(0.4, 0.5, MeshBuilder.S_PAINT)
	sb.bbox(tip + Vector3(0, -0.27, 0), Vector3(0.06, 0.06, 0.04), yellow, 0.01)
	sb.mat(0.6, 0.4)
	sb.lathe(tip + Vector3(0, -0.32, 0), [Vector2(0.012, -0.018), Vector2(0.026, -0.018), Vector2(0.026, 0.018), Vector2(0.012, 0.018)] as Array[Vector2], 12, steel, 2)
	return {"hull": _finish_building(mb, 2.0), "turret": null, "pivot": Vector3.ZERO, "muzzle": Vector3.ZERO,
		"spin": _finish(sb), "spin_pos": Vector3(0.62, y0 + 0.08, 0.6), "spin_speed": 0.3, "height": 1.0}


## A flat roof's membrane: sheets lapped in strips, the laps a hair proud.
static func _membrane(mb: MeshBuilder, c: Vector3, w: float, d: float, col: Color) -> void:
	mb.mat(0.0, 0.9, MeshBuilder.S_ASPHALT)
	mb.box(c + Vector3(0, 0.004, 0), Vector3(w, 0.008, d), col)
	mb.mat(0.0, 0.8, MeshBuilder.S_ASPHALT)
	var n := int(d / 0.32)
	var lap := col.darkened(0.06)
	for k in range(1, n + 1):
		var z := -d * 0.5 + d * float(k) / float(n + 1)
		mb.box(c + Vector3(0, 0.0095, z), Vector3(w - 0.02, 0.003, 0.012), lap)


## The forward command post: not a scaled-down headquarters but a field
## position thrown up at the front. A sandbagged, earth-banked command
## bunker, a signals container under camouflage netting, a tall lattice
## mast with a turning radar, a satellite dish on a trailer and a generator,
## all on a pad of rolled gravel.
static func _post() -> Dictionary:
	var mb := _mb()
	var gy := 0.035
	var olive := _c(0.36, 0.38, 0.29)
	var olive_dk := _c(0.27, 0.29, 0.22)
	var earth := _c(0.4, 0.34, 0.26)
	var steel := _c(0.26, 0.27, 0.28)
	var conc := _c(0.48, 0.475, 0.45)
	# Rolled gravel pad, edged with a low kerb of timber.
	mb.mat(0.0, 0.95, MeshBuilder.S_ASPHALT)
	mb.bbox(Vector3(0, gy * 0.5, 0), Vector3(1.88, gy, 1.88), _c(0.38, 0.36, 0.32), 0.01)
	mb.mat(0.0, 0.9, MeshBuilder.S_FABRIC)
	for s: float in [-1.0, 1.0]:
		mb.bbox(Vector3(0, gy + 0.008, s * 0.93), Vector3(1.88, 0.03, 0.035), _c(0.32, 0.26, 0.2), 0.006)
		mb.bbox(Vector3(s * 0.93, gy + 0.008, 0), Vector3(0.035, 0.03, 1.8), _c(0.32, 0.26, 0.2), 0.006)
	# Earth bank along the left and back of the bunker.
	mb.mat(0.0, 0.95, MeshBuilder.S_ASPHALT)
	mb.extrude([Vector2(-0.98, gy), Vector2(-0.76, gy), Vector2(-0.8, gy + 0.2), Vector2(-0.93, gy + 0.18)] as Array[Vector2], 2, -0.9, 0.3, earth, 0.03)
	mb.extrude([Vector2(-0.92, gy), Vector2(-0.92, gy + 0.18), Vector2(-0.84, gy + 0.2), Vector2(-0.7, gy)] as Array[Vector2], 0, -0.9, 0.2, earth, 0.03)
	# The bunker: precast walls in olive paint under a thick roof slab.
	var bx := -0.28
	var bz := -0.36
	mb.mat(0.1, 0.7, MeshBuilder.S_CONCRETE)
	mb.bbox(Vector3(bx, gy + 0.17, bz), Vector3(0.96, 0.34, 0.8), olive, 0.016, Vector2(0.96, 0.95))
	mb.mat(0.1, 0.75, MeshBuilder.S_CONCRETE)
	mb.bbox(Vector3(bx, gy + 0.36, bz), Vector3(1.0, 0.04, 0.84), olive_dk, 0.01)
	# A steel flashing round the slab edge, roof panel seams, corner posts.
	mb.mat(0.5, 0.5, MeshBuilder.S_PAINT)
	_parapet(mb, Vector3(bx, gy + 0.375, bz), 1.02, 0.86, steel, 0.022, 0.016)
	for k in range(1, 4):
		mb.box(Vector3(bx - 0.5 + 0.25 * float(k), gy + 0.382, bz), Vector3(0.012, 0.004, 0.82), olive_dk.darkened(0.15))
	for sx: float in [-1.0, 1.0]:
		mb.bbox(Vector3(bx + sx * 0.46, gy + 0.17, bz + 0.38), Vector3(0.05, 0.34, 0.05), olive_dk, 0.008)
	_roof_mark(mb, Vector3(bx + 0.14, gy + 0.382, bz + 0.08), 0.3, 3)
	# Vision slits and the door, with sandbag wings either side.
	var fz := bz + 0.4
	for sx: float in [-0.32, 0.26]:
		var keep := _on_wall(mb, Vector3(bx + sx, gy + 0.27, fz - 0.008), Vector3.BACK)
		mb.mat(0.0, 1.0)
		mb.box(Vector3(0, 0, 0.004), Vector3(0.2, 0.035, 0.008), _c(0.03, 0.03, 0.035))
		mb.mat(0.5, 0.5, MeshBuilder.S_PAINT)
		mb.bbox(Vector3(0, 0.03, 0.018), Vector3(0.26, 0.022, 0.04), steel, 0.005)
		mb.xf = keep
	_door(mb, Vector3(bx - 0.02, gy, fz - 0.005), Vector3.BACK, _c(0.3, 0.32, 0.26), 0.15, 0.24, true)
	_sandbags(mb, Vector3(bx - 0.47, gy, fz + 0.08), Vector3(bx - 0.14, gy, fz + 0.08), 4, 3)
	_sandbags(mb, Vector3(bx + 0.11, gy, fz + 0.08), Vector3(bx + 0.47, gy, fz + 0.08), 4, 3)
	_band(mb, Vector3(bx, gy + 0.365, fz + 0.04), Vector3.BACK, 1.04, 0.04)
	# Signals container on the right, under a sagging camouflage net.
	var cx := 0.55
	mb.mat(0.35, 0.5, MeshBuilder.S_RIBBED)
	mb.bbox(Vector3(cx, gy + 0.15, -0.42), Vector3(0.44, 0.3, 0.86), olive, 0.012)
	mb.mat(0.4, 0.5, MeshBuilder.S_PANEL)
	mb.bbox(Vector3(cx, gy + 0.15, 0.02), Vector3(0.44, 0.3, 0.02), olive_dk, 0.004)
	_band(mb, Vector3(cx, gy + 0.24, 0.035), Vector3.BACK, 0.44, 0.05)
	_ac(mb, Vector3(cx - 0.08, gy + 0.3, -0.72), 0.8)
	mb.mat(0.7, 0.4)
	for k in 4:
		var p := Vector3(cx + (0.3 if k % 2 == 0 else -0.3), gy, 0.34 if k < 2 else -0.2)
		mb.pipe(p, p + Vector3(0, 0.42, 0), 0.01, steel, 6)
	mb.mat(0.0, 0.95, MeshBuilder.S_FABRIC)
	mb.cloth(Vector3(cx - 0.36, gy + 0.43, 0.42), Vector3(0.72, 0.0, 0.0), Vector3(0, 0.0, -0.72), 20, 20, MeshBuilder.paint(0.46), 0.007, 7.0, 1.3, true, 0.12)
	mb.mat(0.5, 0.5)
	for k in 4:
		var p := Vector3(cx + (0.3 if k % 2 == 0 else -0.3), gy + 0.425, 0.34 if k < 2 else -0.2)
		mb.bbox(p, Vector3(0.03, 0.02, 0.03), steel, 0.004)
	# Under the net: the map table and two folding chairs.
	mb.mat(0.2, 0.7, MeshBuilder.S_PANEL)
	mb.bbox(Vector3(cx, gy + 0.1, 0.2), Vector3(0.3, 0.02, 0.18), _c(0.6, 0.58, 0.5), 0.004)
	mb.mat(0.6, 0.5)
	for sx: float in [-0.13, 0.13]:
		for sz: float in [0.13, 0.27]:
			mb.box(Vector3(cx + sx, gy + 0.045, sz), Vector3(0.012, 0.09, 0.012), steel)
	# Lattice mast at the back corner of the bunker, radar on top.
	var mast := Vector3(-0.68, gy + 0.395, -0.68)
	_lattice(mb, mast, 0.8, 0.07)
	# Satellite dish on a two-wheeled trailer, front right.
	var tx := 0.6
	var tz := 0.66
	mb.mat(0.3, 0.55, MeshBuilder.S_PAINT)
	mb.bbox(Vector3(tx, gy + 0.09, tz), Vector3(0.3, 0.05, 0.3), olive_dk, 0.008)
	for sx: float in [-1.0, 1.0]:
		mb.mat(0.0, 0.92)
		mb.tube(Vector3(tx + sx * 0.17, gy + 0.055, tz), 0.055, 0.055, 0.04, 14, _c(0.08, 0.08, 0.085), 0)
		mb.mat(0.5, 0.5)
		mb.tube(Vector3(tx + sx * 0.192, gy + 0.055, tz), 0.03, 0.03, 0.006, 10, _c(0.3, 0.31, 0.3), 0)
	mb.mat(0.6, 0.45)
	mb.pipe(Vector3(tx, gy + 0.08, tz - 0.15), Vector3(tx, gy + 0.03, tz - 0.32), 0.01, steel, 6)
	var keep2 := mb.xf
	mb.xf = keep2 * Transform3D(Basis(Vector3.UP, 0.5) * Basis(Vector3.RIGHT, -0.75), Vector3(tx, gy + 0.22, tz))
	mb.mat(0.6, 0.45)
	mb.tube(Vector3(0, -0.05, 0), 0.03, 0.03, 0.1, 8, steel)
	mb.mat(0.25, 0.45, MeshBuilder.S_PANEL)
	mb.lathe(Vector3(0, 0.02, 0), [Vector2(0.0, -0.004), Vector2(0.06, -0.001), Vector2(0.2, 0.055), Vector2(0.222, 0.07), Vector2(0.222, 0.078), Vector2(0.206, 0.076), Vector2(0.06, 0.02), Vector2(0.0, 0.018)] as Array[Vector2], 36, _c(0.6, 0.6, 0.58))
	mb.mat(0.5, 0.5, MeshBuilder.S_PAINT)
	mb.bbox(Vector3(0, -0.02, 0), Vector3(0.1, 0.03, 0.1), steel, 0.006)
	mb.mat(0.6, 0.45)
	for k in 3:
		var a := TAU * float(k) / 3.0
		mb.rod(Vector3(cos(a) * 0.19, 0.07, sin(a) * 0.19), Vector3(0, 0.2, 0), 0.0035, steel, 4)
	mb.box(Vector3(0, 0.205, 0), Vector3(0.035, 0.035, 0.035), steel)
	mb.xf = keep2
	# Generator and fuel at the front left, by the flag.
	mb.mat(0.3, 0.55, MeshBuilder.S_PAINT)
	mb.bbox(Vector3(-0.62, gy + 0.09, 0.52), Vector3(0.34, 0.16, 0.22), olive, 0.012)
	mb.mat(0.5, 0.5, MeshBuilder.S_SHUTTER)
	mb.box(Vector3(-0.62, gy + 0.1, 0.632), Vector3(0.26, 0.1, 0.004), _c(0.2, 0.21, 0.2))
	_vent(mb, Vector3(-0.72, gy + 0.17, 0.46), 0.018, 0.07)
	mb.mat(0.0, 0.85, MeshBuilder.S_CONCRETE)
	mb.bbox(Vector3(-0.62, gy + 0.006, 0.52), Vector3(0.4, 0.012, 0.28), conc, 0.004)
	_drum(mb, Vector3(-0.32, gy, 0.6), _c(0.3, 0.34, 0.26))
	_drum(mb, Vector3(-0.22, gy, 0.66), _c(0.3, 0.34, 0.26))
	_flag(mb, Vector3(-0.84, gy, 0.82), 0.86, 0.3)
	_sandbags(mb, Vector3(-0.1, gy, 0.86), Vector3(0.36, gy, 0.86), 5, 2)
	var sb := _mb()
	sb.mat(0.6, 0.4)
	sb.tube(Vector3(0, 0.02, 0), 0.03, 0.025, 0.04, 10, steel)
	sb.mat(0.5, 0.5, MeshBuilder.S_PAINT)
	sb.bbox(Vector3(0, 0.05, 0), Vector3(0.05, 0.03, 0.05), steel, 0.006)
	for sx: float in [-1.0, 1.0]:
		sb.bbox(Vector3(sx * 0.03, 0.08, 0), Vector3(0.01, 0.05, 0.03), steel, 0.003)
	var rk := sb.xf
	sb.xf = Transform3D(Basis(Vector3.RIGHT, -0.25), Vector3(0, 0.09, 0))
	sb.mat(0.4, 0.45, MeshBuilder.S_PANEL)
	sb.lathe(Vector3.ZERO, [Vector2(0.0, -0.012), Vector2(0.11, -0.004), Vector2(0.12, 0.008), Vector2(0.0, 0.004)] as Array[Vector2], 20, _c(0.5, 0.51, 0.5), 2)
	sb.xf = rk
	return {"hull": _finish_building(mb, 2.0), "turret": null, "pivot": Vector3.ZERO, "muzzle": Vector3.ZERO,
		"spin": _finish(sb), "spin_pos": mast + Vector3(0, 0.8 * 1.18 + 0.03, 0), "spin_speed": 1.4, "height": 1.45}


## A fascia board in team paint along a roof edge, from a to b.
static func _eave(mb: MeshBuilder, a: Vector3, b: Vector3, h: float = 0.032) -> void:
	var d := b - a
	var keep := mb.xf
	var x := d.normalized()
	var out := x.cross(Vector3.UP).normalized()
	var y := out.cross(x).normalized()
	if y.y < 0.0:
		y = -y
		out = -out
	mb.xf = keep * Transform3D(Basis(x, y, out), (a + b) * 0.5)
	mb.mat(0.2, 0.55, MeshBuilder.S_PAINT)
	mb.bbox(Vector3(0, 0, 0), Vector3(d.length(), h, 0.016), MeshBuilder.team(0.9), 0.004)
	mb.xf = keep


## A square-section member from a to b, w across.
static func _strut(mb: MeshBuilder, a: Vector3, b: Vector3, w: float, col: Color, d: float = -1.0) -> void:
	var dir := b - a
	var length := dir.length()
	if length < 0.0001:
		return
	var y := dir / length
	var x := y.cross(Vector3.BACK if absf(y.z) < 0.9 else Vector3.RIGHT).normalized()
	var z := x.cross(y)
	var keep := mb.xf
	mb.xf = keep * Transform3D(Basis(x, y, z), (a + b) * 0.5)
	mb.bbox(Vector3.ZERO, Vector3(w, length, w if d < 0.0 else d), col, minf(w, length) * 0.12)
	mb.xf = keep


## A tyre on a dished rim, axle along x: rounded rubber shoulders, the rim
## set in from the sidewall, a hub boss on both faces.
static func _tyre(mb: MeshBuilder, c: Vector3, r: float, w: float) -> void:
	var h := w * 0.5
	mb.mat(0.0, 0.9)
	mb.lathe(c, [Vector2(r * 0.6, -h), Vector2(r * 0.86, -h), Vector2(r, -h * 0.62), Vector2(r, h * 0.62), Vector2(r * 0.86, h), Vector2(r * 0.6, h)] as Array[Vector2], 18, _c(0.075, 0.075, 0.08), 0)
	mb.mat(0.45, 0.5, MeshBuilder.S_PAINT)
	mb.lathe(c, [Vector2(0.0, -h * 0.92), Vector2(r * 0.26, -h * 0.92), Vector2(r * 0.3, -h * 0.74), Vector2(r * 0.62, -h * 0.74), Vector2(r * 0.62, h * 0.74), Vector2(r * 0.3, h * 0.74), Vector2(r * 0.26, h * 0.92), Vector2(0.0, h * 0.92)] as Array[Vector2], 14, MeshBuilder.paint(0.42), 0)
	mb.mat(0.0, 0.92)
	for k in 10:
		var a := TAU * float(k) / 10.0
		mb.box(c + Vector3(0, sin(a) * r * 1.002, cos(a) * r * 1.002), Vector3(w * 0.7, 0.008, 0.008), _c(0.06, 0.06, 0.065))


## One side's running gear of a tracked vehicle, centred on x: the belt
## wrapped round a sprocket at the back and an idler at the front, six
## road wheels between the runs, cleats on the top run.
static func _tracks(mb: MeshBuilder, x: float, w: float, z0: float, z1: float) -> void:
	var belt := _c(0.1, 0.098, 0.095)
	var rubber := _c(0.07, 0.07, 0.075)
	var steel := _c(0.24, 0.25, 0.25)
	mb.mat(0.55, 0.6, MeshBuilder.S_TREAD)
	mb.box(Vector3(x, 0.011, (z0 + z1) * 0.5 + 0.0), Vector3(w, 0.022, z1 - z0 - 0.1), belt)
	mb.box(Vector3(x, 0.146, (z0 + z1) * 0.5), Vector3(w, 0.02, z1 - z0 - 0.12), belt)
	for end: float in [z0 + 0.065, z1 - 0.06]:
		mb.lathe(Vector3(x, 0.083, end), [Vector2(0.05, -w * 0.5), Vector2(0.072, -w * 0.5), Vector2(0.072, w * 0.5), Vector2(0.05, w * 0.5)] as Array[Vector2], 16, belt, 0)
	mb.mat(0.6, 0.5)
	var n := int((z1 - z0 - 0.12) / 0.042)
	for k in n:
		mb.box(Vector3(x, 0.159, z0 + 0.08 + 0.042 * float(k)), Vector3(w + 0.004, 0.008, 0.016), _c(0.16, 0.155, 0.15))
	# Sprocket and idler.
	for end: float in [z0 + 0.065, z1 - 0.06]:
		mb.mat(0.5, 0.5, MeshBuilder.S_PAINT)
		mb.lathe(Vector3(x, 0.083, end), [Vector2(0.0, -w * 0.42), Vector2(0.05, -w * 0.42), Vector2(0.05, w * 0.42), Vector2(0.02, w * 0.42), Vector2(0.018, w * 0.5), Vector2(0.0, w * 0.5)] as Array[Vector2], 14, MeshBuilder.paint(0.4), 0)
	# Road wheels: rubber tyres on painted discs with dark hubs.
	var span := z1 - z0 - 0.3
	for k in 6:
		var z := z0 + 0.15 + span * float(k) / 5.0
		var c := Vector3(x, 0.062, z)
		mb.mat(0.0, 0.9)
		mb.lathe(c, [Vector2(0.044, -w * 0.46), Vector2(0.056, -w * 0.46), Vector2(0.056, w * 0.46), Vector2(0.044, w * 0.46)] as Array[Vector2], 16, rubber, 0)
		mb.mat(0.45, 0.5, MeshBuilder.S_PAINT)
		mb.lathe(c, [Vector2(0.0, -w * 0.4), Vector2(0.045, -w * 0.4), Vector2(0.045, w * 0.4), Vector2(0.016, w * 0.4), Vector2(0.014, w * 0.48), Vector2(0.0, w * 0.48)] as Array[Vector2], 14, MeshBuilder.paint(0.46), 0)
		mb.mat(0.6, 0.45)
		mb.tube(c + Vector3(signf(x) * w * 0.48, 0, 0), 0.012, 0.012, 0.01, 8, steel, 0)


## A flush painted marking on a face: c on the face, out along its normal.
static func _mark(mb: MeshBuilder, c: Vector3, out: Vector3, w: float, h: float, shade: float = 0.85) -> void:
	var keep := _on_wall(mb, c, out)
	mb.mat(0.15, 0.6, MeshBuilder.S_PAINT)
	mb.box(Vector3(0, 0, 0.0015), Vector3(w, h, 0.003), MeshBuilder.team(shade))
	mb.xf = keep


## A cluster of smoke-grenade launchers: one chunky block with dark mouths.
static func _smoke_pack(mb: MeshBuilder, c: Vector3, yaw: float) -> void:
	var keep := mb.xf
	mb.xf = keep * Transform3D(Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, -0.5), c)
	mb.mat(0.45, 0.5, MeshBuilder.S_PAINT)
	mb.bbox(Vector3.ZERO, Vector3(0.05, 0.035, 0.05), MeshBuilder.paint(0.42), 0.008)
	mb.mat(0.0, 1.0)
	for k in 2:
		mb.tube(Vector3(-0.012 + 0.024 * float(k), 0.0, 0.026), 0.009, 0.009, 0.004, 8, _c(0.03, 0.03, 0.03), 2)
	mb.xf = keep


static func glass_c() -> Color:
	return _c(0.12, 0.16, 0.19)


static var _shrub_n: int = 50000


static func _shrub_group() -> int:
	_shrub_n += 1
	return _shrub_n


# --- Scenery -----------------------------------------------------------------

## Leaf colour: alpha 0 tells the prop shader the surface is foliage.
static func _leaf(r: float, g: float, b: float) -> Color:
	return Color(Color(r, g, b).srgb_to_linear(), 0.0)


static func prop(key: String) -> ArrayMesh:
	if _misc.has(key):
		return _misc[key]
	# Trees and bushes are leaf cards around a core, built by SceneryKit.
	if key in ["conifer", "broadleaf", "broadleaf_b", "bush"]:
		_misc[key] = SceneryKit.mesh(key)
		return _misc[key]
	var round_keys := ["rock", "boulder"]
	var mb := MeshBuilder.new(key in round_keys)
	match key:
		"conifer":
			mb.cyl(Vector3(0, 0.2, 0), 0.04, 0.025, 0.4, 6, _c(0.2, 0.15, 0.11))
			var lo := _leaf(0.045, 0.1, 0.06)
			var hi := _leaf(0.1, 0.19, 0.1)
			mb.skirt(Vector3(0, 0.22, 0), 0.3, 0.34, lo, hi, 9, 0.0)
			mb.skirt(Vector3(0, 0.42, 0), 0.24, 0.32, lo, hi, 8, 1.7)
			mb.skirt(Vector3(0, 0.61, 0), 0.18, 0.3, lo.lightened(0.05), hi, 7, 3.1)
			mb.skirt(Vector3(0, 0.79, 0), 0.12, 0.3, hi.darkened(0.2), hi.lightened(0.08), 6, 4.4)
		"broadleaf":
			mb.cyl(Vector3(0, 0.19, 0), 0.05, 0.03, 0.4, 6, _c(0.22, 0.17, 0.12))
			mb.cyl(Vector3(0.05, 0.42, 0.02), 0.03, 0.015, 0.2, 5, _c(0.22, 0.17, 0.12))
			var lo2 := _leaf(0.06, 0.12, 0.045)
			var hi2 := _leaf(0.17, 0.27, 0.09)
			mb.blob(Vector3(0, 0.58, 0), Vector3(0.3, 0.22, 0.3), lo2, hi2, 10, 6, 0.28, 0.0)
			mb.blob(Vector3(0.17, 0.5, 0.1), Vector3(0.19, 0.15, 0.19), lo2, hi2, 8, 5, 0.3, 2.0)
			mb.blob(Vector3(-0.15, 0.52, -0.12), Vector3(0.2, 0.16, 0.18), lo2, hi2.darkened(0.1), 8, 5, 0.3, 4.0)
			mb.blob(Vector3(-0.04, 0.72, 0.08), Vector3(0.17, 0.13, 0.17), lo2.lightened(0.05), hi2.lightened(0.06), 8, 5, 0.3, 6.0)
		"bush":
			var lo3 := _leaf(0.07, 0.12, 0.05)
			var hi3 := _leaf(0.17, 0.24, 0.1)
			mb.blob(Vector3(0, 0.07, 0), Vector3(0.17, 0.12, 0.16), lo3, hi3, 8, 5, 0.35, 1.0)
			mb.blob(Vector3(0.12, 0.05, 0.06), Vector3(0.11, 0.08, 0.1), lo3, hi3, 7, 4, 0.35, 5.0)
		"rock", "boulder", "ruin":
			# Rock outcrops and ruined houses are built by SceneryKit.
			_misc[key] = SceneryKit.mesh(key)
			return _misc[key]
		"rubble":
			# A low bed of broken building inside a one-cell footprint (it is
			# scaled to the building): an uneven base of crushed concrete,
			# floor slabs lying at angles, lumps of every size filling the
			# gaps, bent roof sheets and steel beams and rebar sticking out.
			var rr := RandomNumberGenerator.new()
			rr.seed = 7719
			var conc := [_c(0.42, 0.4, 0.38), _c(0.34, 0.33, 0.31), _c(0.27, 0.26, 0.25), _c(0.33, 0.27, 0.22), _c(0.17, 0.16, 0.15)]
			# Piled highest off-centre, where the roof came down hardest.
			var heap := func(r: float) -> float: return 0.42 * pow(clampf(1.0 - r / 0.5, 0.0, 1.0), 1.1)
			mb.mat(0.0, 0.9, MeshBuilder.S_CONCRETE)
			for k in 8:
				var a := rr.randf() * TAU
				var r := rr.randf_range(0.0, 0.22)
				mb.xf = Transform3D(Basis(Vector3.UP, rr.randf() * TAU) * Basis(Vector3.RIGHT, rr.randf_range(-0.12, 0.12)), Vector3(cos(a) * r, 0.0, sin(a) * r))
				mb.bbox(Vector3(0, 0.04, 0), Vector3(rr.randf_range(0.32, 0.5), rr.randf_range(0.08, 0.16) + heap.call(r) * 0.6, rr.randf_range(0.28, 0.46)), conc[2 + k % 3], 0.03, Vector2(0.7, 0.75))
			for k in 5:
				var a := rr.randf() * TAU
				var r := rr.randf_range(0.04, 0.4)
				mb.xf = Transform3D(Basis(Vector3.UP, rr.randf() * TAU) * Basis(Vector3.RIGHT, rr.randf_range(0.2, 0.65)) * Basis(Vector3.BACK, rr.randf_range(-0.3, 0.3)),
					Vector3(cos(a) * r, heap.call(r) * 0.85, sin(a) * r))
				mb.bbox(Vector3.ZERO, Vector3(rr.randf_range(0.14, 0.24), rr.randf_range(0.04, 0.07), rr.randf_range(0.1, 0.18)), conc[k % 3], 0.012)
			for k in 64:
				var a := rr.randf() * TAU
				var r := sqrt(rr.randf()) * 0.5
				var s := rr.randf_range(0.035, 0.11) * (1.3 - r)
				mb.xf = Transform3D(Basis(Vector3(rr.randf() - 0.5, rr.randf(), rr.randf() - 0.5).normalized(), rr.randf() * TAU), Vector3(cos(a) * r, heap.call(r) + s * 0.2, sin(a) * r))
				mb.bbox(Vector3.ZERO, Vector3(s * rr.randf_range(0.8, 1.6), s * rr.randf_range(0.5, 0.9), s), conc[rr.randi() % 5], s * 0.15, Vector2(rr.randf_range(0.6, 1.0), rr.randf_range(0.6, 1.0)))
			mb.mat(0.4, 0.6, MeshBuilder.S_RIBBED)
			for k in 4:
				# A roof sheet folded where it broke over something.
				var a := rr.randf() * TAU
				var r := rr.randf_range(0.1, 0.36)
				var base := Transform3D(Basis(Vector3.UP, rr.randf() * TAU), Vector3(cos(a) * r, heap.call(r) + 0.02, sin(a) * r))
				var bend := rr.randf_range(0.35, 0.8)
				mb.xf = base * Transform3D(Basis(Vector3.BACK, bend * 0.5), Vector3(-0.09, 0.0, 0.0))
				mb.box(Vector3.ZERO, Vector3(0.19, 0.012, 0.12), conc[1])
				mb.xf = base * Transform3D(Basis(Vector3.BACK, -bend * 0.5), Vector3(0.09, 0.0, 0.0))
				mb.box(Vector3.ZERO, Vector3(0.19, 0.012, 0.12), conc[1])
			mb.mat(0.6, 0.45, MeshBuilder.S_PAINT)
			for k in 5:
				# Steel beams, one end buried in the heap.
				var a := rr.randf() * TAU
				var r := rr.randf_range(0.05, 0.3)
				mb.xf = Transform3D(Basis(Vector3.UP, rr.randf() * TAU) * Basis(Vector3.BACK, rr.randf_range(0.15, 0.6)), Vector3(cos(a) * r, heap.call(r) * 0.7, sin(a) * r))
				mb.box(Vector3(0.14, 0, 0), Vector3(0.36, 0.035, 0.022), _c(0.17, 0.16, 0.15))
				mb.box(Vector3(0.14, 0, 0), Vector3(0.36, 0.008, 0.045), _c(0.17, 0.16, 0.15))
			for k in 8:
				var a := rr.randf() * TAU
				var r := rr.randf_range(0.05, 0.38)
				var p := Vector3(cos(a) * r, heap.call(r) * 0.8, sin(a) * r)
				mb.rod(p, p + Vector3(rr.randf_range(-0.12, 0.12), rr.randf_range(0.06, 0.16), rr.randf_range(-0.12, 0.12)), 0.006, _c(0.22, 0.14, 0.1), 4)
			mb.xf = Transform3D.IDENTITY
		"flag":
			mb.box(Vector3(0, 0.3, 0), Vector3(0.025, 0.6, 0.025), _c(0.85, 0.85, 0.85))
			mb.box(Vector3(0.12, 0.5, 0), Vector3(0.22, 0.14, 0.012), MeshBuilder.team())
		"shell":
			mb.cyl(Vector3(0, 0, 0), 0.03, 0.012, 0.16, 6, MeshBuilder.glow(1.0, 0.8, 0.4), 2)
		"rocket":
			# A slim olive rocket: nose forward (+z), four fins, a hot nozzle.
			mb.mat(0.3, 0.5, MeshBuilder.S_PAINT)
			mb.cyl(Vector3(0, 0, 0), 0.02, 0.02, 0.22, 8, _c(0.34, 0.36, 0.3), 2)
			mb.cyl(Vector3(0, 0, 0.14), 0.02, 0.0, 0.06, 8, _c(0.22, 0.22, 0.2), 2)
			for k in 4:
				var a := float(k) * PI * 0.5
				mb.xf = Transform3D(Basis(Vector3.BACK, a), Vector3.ZERO)
				mb.box(Vector3(0.03, 0, -0.09), Vector3(0.028, 0.004, 0.05), _c(0.3, 0.31, 0.27), Vector2(1.0, 0.5))
			mb.xf = Transform3D.IDENTITY
			mb.cyl(Vector3(0, 0, -0.118), 0.014, 0.019, 0.016, 8, MeshBuilder.glow(1.0, 0.75, 0.4), 2)
	var m := mb.build()
	if key in ["flag", "shell", "rocket", "rubble"]:
		m.surface_set_material(0, material())
	_misc[key] = m
	return m


## A copy of a model at another size: every mesh and anchor point scaled.
static func _scaled(d: Dictionary, k: float) -> Dictionary:
	var out := d.duplicate()
	for key: String in ["hull", "turret", "spin"]:
		var src: ArrayMesh = d.get(key)
		if src == null:
			continue
		var mesh := ArrayMesh.new()
		for si in src.get_surface_count():
			var arrays := src.surface_get_arrays(si)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			for vi in verts.size():
				verts[vi] *= k
			arrays[Mesh.ARRAY_VERTEX] = verts
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			mesh.surface_set_material(si, src.surface_get_material(si))
		out[key] = mesh
	for key: String in ["pivot", "muzzle", "spin_pos"]:
		if d.has(key):
			out[key] = (d[key] as Vector3) * k
	out["height"] = float(d["height"]) * k
	if d.has("smoke"):
		var pts: Array = []
		for p: Vector3 in d["smoke"]:
			pts.append(p * k)
		out["smoke"] = pts
	return out
