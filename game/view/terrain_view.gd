class_name TerrainView
extends Node3D
## The ground, water, trees, rocks, ruins and bridges, built from a MapData.
## Also owns the fog-of-war textures every ground shader reads.

const SUB := 2  ## Mesh vertices per cell edge.
## Photographed ground materials, one texture-array layer each. The first ten
## are blended on the ground (see terrain.gdshader); the last two only dress
## stone props.
const LAYERS: Array[String] = ["forrest_ground_01", "aerial_grass_rock", "grass_path_2", "leaves_forest_ground", "aerial_rocks_02",
	"brown_mud_03", "rubble", "ganges_river_pebbles", "park_dirt", "sparse_grass", "gravel_concrete_03", "rock_08"]
const L_GRASS := 0
const L_HIGH := 1
const L_DIRT := 2
const L_FOREST := 3
const L_ROCK := 4
const L_MUD := 5
const L_RUBBLE := 6
const L_PEBBLE := 7
const L_ROAD := 8
const L_DRY := 9
const L_CONCRETE := 10
const L_STONE := 11
const L_WET := 7  ## Slot in the weight scratch array, not a texture layer.
const CHUNK := 16  ## Grass is batched in squares this many cells wide.
const DECK_Y := 0.12
const ROAD_RES := 4  ## Road mask texels per cell edge.
const ROAD_HALF := 0.5  ## Half the width of a one-lane road, in cells.
const ROAD_RANGE := 2.0  ## The road mask holds distances up to this far.
const DECK_RAMP := 0.9  ## Length of the ramp from a bridge deck down to the ground.
const GROUND_CHUNK := 16  ## Cells per side of one piece of the ground mesh.
const PAD_APRON := 0.9  ## Width of the slope that eases the ground onto a building's pad.

var map: MapData
var _hgrid: PackedFloat32Array
var _gw: int
var _gh: int
var _mats: Array[ShaderMaterial] = []
var _fog_mix_set: float = -1.0   ## The fog_mix last given to the materials.
var _fog_a: ImageTexture
var _fog_b: ImageTexture
var _fog_mix: float = 1.0
var _fog_bytes: PackedByteArray
var _noise: NoiseTexture2D
var _high: bool = false
var _albedo: Texture2DArray
var _layer_avg: PackedVector3Array = []   ## Each ground layer's average colour, linear.
var _normal: Texture2DArray
var _clear_tex: ImageTexture
var _clear_bytes: PackedByteArray
var _clear_wait: float = 0.0
var _clear_sum: int = -1
var _water_dist: PackedInt32Array  ## Per cell: steps from water to dry land.
var _edge_wood: PackedFloat32Array  ## Per cell: how much wood is right next to it.
var _town: PackedFloat32Array  ## Per cell: how much ruined town is around it.
var _decks: Array[Dictionary] = []
var _road_dist: PackedFloat32Array  ## Distance to the nearest road centre line.
var _road_tex: ImageTexture
var _lanes := PackedVector2Array()  ## Centre lines of the ruined town's streets.
var _ground_mat: ShaderMaterial
var _ground_pieces: Array[MeshInstance3D] = []
var _base_w: PackedFloat32Array  ## Ground weights per mesh vertex, before slope.
var _padded := {}  ## Footprints already levelled, by Vector3i(x, y, size).
var _locked: PackedByteArray  ## Mesh vertices under a pad: other aprons leave them.
var _lift: PackedFloat32Array  ## How far the ground moved after grass and props were placed.
var _lift_img: Image
var _lift_tex: ImageTexture


## A well-mixed hash of a cell and a key in [0, 1): neighbouring keys give
## unrelated values, so things placed with them never fall into rows.
static func _hash(x: int, y: int, k: int = 0) -> float:
	var n := (x * 374761393 + y * 668265263 + k * 1103515245 + 12345) & 0xffffffff
	n = ((n ^ (n >> 15)) * 2246822519) & 0xffffffff
	n = ((n ^ (n >> 13)) * 3266489917) & 0xffffffff
	n = n ^ (n >> 16)
	return float(n & 0xffffff) / 16777216.0


func setup(map_data: MapData) -> void:
	map = map_data
	_high = Stage.is_high()
	_gw = map.w * SUB + 1
	_gh = map.h * SUB + 1
	_measure_cells()
	_build_heights()
	_locked.resize(_gw * _gh)
	_lift.resize(_gw * _gh)
	_lift_img = Image.create(_gw, _gh, false, Image.FORMAT_RH)
	_lift_tex = ImageTexture.create_from_image(_lift_img)
	# Buildings already standing at the start get their pads before the
	# ground, grass and props are made, so nothing has to move afterwards.
	_pad_buildings(false)
	_fog_bytes.resize(map.w * map.h)
	_fog_bytes.fill(255)
	var img := Image.create_from_data(map.w, map.h, false, Image.FORMAT_L8, _fog_bytes)
	_fog_a = ImageTexture.create_from_image(img)
	_fog_b = ImageTexture.create_from_image(img)
	var fnl := FastNoiseLite.new()
	fnl.frequency = 0.018
	fnl.fractal_octaves = 5
	_noise = NoiseTexture2D.new()
	_noise.width = 512
	_noise.height = 512
	_noise.seamless = true
	_noise.generate_mipmaps = true
	_noise.noise = fnl
	_plan_bridges()
	_build_road_mask()

	var ground_mat := _material("res://view/shaders/terrain.gdshader")
	var tex_size := 1024 if _high else 512
	_albedo = _texture_array("diff", tex_size)
	ground_mat.set_shader_parameter("albedo_tex", _albedo)
	ground_mat.set_shader_parameter("layer_avg", _layer_avg)
	if _high:
		# The phone renderer shades the ground without relief maps.
		_normal = _texture_array("nor", tex_size)
		ground_mat.set_shader_parameter("normal_tex", _normal)
	ground_mat.set_shader_parameter("detail", 1.0 if _high else 0.0)
	ground_mat.set_shader_parameter("road_tex", _road_tex)
	ground_mat.set_shader_parameter("road_half", ROAD_HALF)
	ground_mat.set_shader_parameter("road_range", ROAD_RANGE)
	_build_ground(ground_mat)

	var water_mat := _material("res://view/shaders/water.gdshader")
	water_mat.set_shader_parameter("ripple_a", _ripples(0.03, 3, 4.0))
	water_mat.set_shader_parameter("ripple_b", _ripples(0.06, 9, 3.0))
	water_mat.set_shader_parameter("detail", 1.0 if _high else 0.0)
	water_mat.set_shader_parameter("flow_dir", map.river_dir)
	var water := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(map.w, map.h)
	water.mesh = pm
	water.material_override = water_mat
	water.position = Vector3(map.w * 0.5, -0.17, map.h * 0.5)
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(water)
	_build_props()
	_build_dressing()
	_build_bridges()
	if _high:
		_build_mist()


func _material(path: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(path)
	if _clear_tex != null:
		m.set_shader_parameter("clear_tex", _clear_tex)
	m.set_shader_parameter("lift_tex", _lift_tex)
	m.set_shader_parameter("grid_size", Vector2(_gw, _gh))
	m.set_shader_parameter("grid_sub", float(SUB))
	m.set_shader_parameter("fog_a", _fog_a)
	m.set_shader_parameter("fog_b", _fog_b)
	m.set_shader_parameter("fog_mix", 1.0)
	m.set_shader_parameter("map_size", Vector2(map.w, map.h))
	m.set_shader_parameter("noise_tex", _noise)
	_mats.append(m)
	return m


func _texture_array(suffix: String, size: int) -> Texture2DArray:
	var images: Array[Image] = []
	for id in LAYERS:
		var tex: Texture2D = load("res://assets/ground/%s_%s.jpg" % [id, suffix])
		var img := tex.get_image()
		if img.is_compressed():
			img.decompress()
		img.convert(Image.FORMAT_RGBA8)
		if img.get_width() != size or img.get_height() != size:
			img.resize(size, size, Image.INTERPOLATE_LANCZOS)
		img.generate_mipmaps()
		images.append(img)
		if suffix == "diff":
			# The last mip is one pixel: the layer's average, which the
			# ground shader would otherwise read back for every pixel.
			var o := img.get_mipmap_offset(img.get_mipmap_count())
			var d := img.get_data()
			var c := Color8(d[o], d[o + 1], d[o + 2]).srgb_to_linear()
			_layer_avg.append(Vector3(c.r, c.g, c.b))
	var arr := Texture2DArray.new()
	arr.create_from_images(images)
	return arr


func _ripples(freq: float, noise_seed: int, bump: float) -> NoiseTexture2D:
	var fnl := FastNoiseLite.new()
	fnl.frequency = freq
	fnl.seed = noise_seed
	fnl.fractal_octaves = 4
	var t := NoiseTexture2D.new()
	t.width = 256
	t.height = 256
	t.seamless = true
	t.as_normal_map = true
	t.bump_strength = bump
	t.generate_mipmaps = true
	t.noise = fnl
	return t


# --- What each cell is near ----------------------------------------------------

func _wet_kind(t: int) -> bool:
	return t == Tables.T_WATER or t == Tables.T_BRIDGE or t == Tables.T_FORD


## Steps from each water cell to dry land, so the river bed can shelve; and
## how much wood and ruined town surrounds each cell, so the forest floor and
## the rubble-strewn streets spill a little past their own cells.
func _measure_cells() -> void:
	var n := map.w * map.h
	_water_dist.resize(n)
	_edge_wood.resize(n)
	_town.resize(n)
	var queue: Array[int] = []
	for i in n:
		if _wet_kind(map.terrain[i]):
			_water_dist[i] = 99
		else:
			_water_dist[i] = 0
			queue.append(i)
	var head := 0
	while head < queue.size():
		var i := queue[head]
		head += 1
		var x := i % map.w
		var y := i / map.w
		for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if not map.inside(x + d.x, y + d.y):
				continue
			var j := (y + d.y) * map.w + x + d.x
			if _water_dist[j] > _water_dist[i] + 1:
				_water_dist[j] = _water_dist[i] + 1
				queue.append(j)
	for cy in map.h:
		for cx in map.w:
			var woods := 0
			var rubble := 0
			for dy in range(-2, 3):
				for dx in range(-2, 3):
					if not map.inside(cx + dx, cy + dy):
						continue
					var t := map.terrain[(cy + dy) * map.w + cx + dx]
					var close := absi(dx) <= 1 and absi(dy) <= 1
					if t == Tables.T_WOODS and close:
						woods += 1
					elif t == Tables.T_RUBBLE:
						rubble += 2 if close else 1
			_edge_wood[cy * map.w + cx] = clampf(float(woods) / 4.0, 0.0, 1.0)
			_town[cy * map.w + cx] = clampf(float(rubble) / 5.0, 0.0, 1.0)


# --- Height --------------------------------------------------------------------

func _cell_base(cx: int, cy: int) -> float:
	cx = clampi(cx, 0, map.w - 1)
	cy = clampi(cy, 0, map.h - 1)
	var i := cy * map.w + cx
	var t := map.terrain[i]
	if t == Tables.T_WATER or t == Tables.T_BRIDGE:
		# A shallow shelf along the bank, then the channel.
		var d := _water_dist[i]
		var lumpy := (_hash(cx, cy, 13) - 0.5) * 0.16
		if d <= 1:
			return -0.42 + lumpy * 0.6
		if d == 2:
			return -0.7 + lumpy
		return -0.86 + lumpy
	if t == Tables.T_FORD:
		return -0.3
	if t == Tables.T_ROCK:
		return float(map.height[i]) * 1.1 + 0.12
	return float(map.height[i]) * 1.1


func _build_heights() -> void:
	var raw: PackedFloat32Array = []
	raw.resize(_gw * _gh)
	for gy in _gh:
		for gx in _gw:
			var x0 := (gx - 1) / SUB if gx > 0 else 0
			var x1 := gx / SUB
			var y0 := (gy - 1) / SUB if gy > 0 else 0
			var y1 := gy / SUB
			raw[gy * _gw + gx] = (_cell_base(x0, y0) + _cell_base(x1, y0) + _cell_base(x0, y1) + _cell_base(x1, y1)) * 0.25
	for pass_i in 2:
		var out: PackedFloat32Array = []
		out.resize(_gw * _gh)
		for gy in _gh:
			for gx in _gw:
				var sum := 0.0
				var n := 0
				for dy in range(-1, 2):
					var yy := gy + dy
					if yy < 0 or yy >= _gh:
						continue
					for dx in range(-1, 2):
						var xx := gx + dx
						if xx < 0 or xx >= _gw:
							continue
						sum += raw[yy * _gw + xx]
						n += 1
				out[gy * _gw + gx] = sum / float(n)
		raw = out
	# Banks are never a clean line: lumps of earth push out and the water
	# bites in.
	var bank := FastNoiseLite.new()
	bank.seed = 5
	bank.frequency = 0.5
	bank.fractal_octaves = 2
	for gy in _gh:
		for gx in _gw:
			var x := float(gx) / SUB
			var z := float(gy) / SUB
			var i := gy * _gw + gx
			var h := raw[i]
			var on_bank := clampf(1.0 - absf((h + 0.22) / 0.4), 0.0, 1.0)
			raw[i] = h + 0.06 * sin(x * 0.83 + z * 0.41) * cos(z * 0.67 - x * 0.29) + 0.03 * sin(x * 2.1 - z * 1.7) + bank.get_noise_2d(x, z) * 0.1 * on_bank
	_hgrid = raw


## Height of the ground under a point, in world units.
func ground_y(x: float, z: float) -> float:
	var y := _grid_y(x, z)
	var cx := clampi(int(x), 0, map.w - 1)
	var cz := clampi(int(z), 0, map.h - 1)
	if map.terrain[cz * map.w + cx] == Tables.T_BRIDGE:
		return maxf(y, DECK_Y)
	return y


## Height of the ground mesh under a point, bridges aside.
func _grid_y(x: float, z: float) -> float:
	var fx := clampf(x * SUB, 0.0, float(_gw - 1) - 0.001)
	var fz := clampf(z * SUB, 0.0, float(_gh - 1) - 0.001)
	var ix := int(fx)
	var iz := int(fz)
	var tx := fx - float(ix)
	var tz := fz - float(iz)
	var i := iz * _gw + ix
	var a := lerpf(_hgrid[i], _hgrid[i + 1], tx)
	var b := lerpf(_hgrid[i + _gw], _hgrid[i + _gw + 1], tx)
	return lerpf(a, b, tz)


# --- Roads -----------------------------------------------------------------------

## Roads are drawn from a distance field, not from the cells: every road cell
## is joined to its road neighbours by a centre line, and the ground shader
## lays the road, its wheel ruts and its worn shoulders by distance to the
## nearest line. Diagonal roads come out straight and even instead of as
## a staircase of patches. Bridge decks get a paved apron that wears out into
## the dirt, and a lead-in to the road they carry. The mask holds the
## distance in red and how paved the road is in green.
func _build_road_mask() -> void:
	var steps: Array[Vector2i] = [Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(-1, 0), Vector2i(0, -1), Vector2i(-1, -1), Vector2i(1, -1)]
	# Each road cell becomes a node at a weighted average of the road cells
	# around it, so a line of cells with jogs in it runs smooth and straight;
	# where the road is two cells wide the node sits between them with a
	# wider track. The end of a road keeps its place.
	var nodes := {}
	var axes := {}
	for cy in map.h:
		for cx in map.w:
			if map.terrain[cy * map.w + cx] != Tables.T_ROAD:
				continue
			var links := 0
			for d in steps:
				if map.inside(cx + d.x, cy + d.y) and map.terrain[(cy + d.y) * map.w + cx + d.x] == Tables.T_ROAD:
					links += 1
			var pts: Array[Vector2] = []
			var sum := Vector2.ZERO
			var wsum := Vector2.ZERO
			var wtot := 0.0
			# Only the road this cell is part of: cells reached from it
			# through road within the window, not a road that merely
			# passes close by.
			var reach := {Vector2i(0, 0): true}
			var open: Array[Vector2i] = [Vector2i(0, 0)]
			while not open.is_empty():
				var o: Vector2i = open.pop_back()
				for d in steps:
					var q := o + d
					if absi(q.x) > 3 or absi(q.y) > 3 or reach.has(q):
						continue
					if not map.inside(cx + q.x, cy + q.y) or map.terrain[(cy + q.y) * map.w + cx + q.x] != Tables.T_ROAD:
						continue
					reach[q] = true
					open.append(q)
			for cell: Vector2i in reach:
				var dx := cell.x
				var dy := cell.y
				var wgt := exp(-float(dx * dx + dy * dy) / 3.4)
				wsum += Vector2(dx, dy) * wgt
				wtot += wgt
				if absi(dx) <= 2 and absi(dy) <= 2:
					pts.append(Vector2(dx, dy))
					sum += Vector2(dx, dy)
			var m := sum / float(pts.size())
			# The spread of the road across its own direction says how wide
			# it is; a bend spreads both ways and stays narrow.
			var cxx := 0.0
			var cxy := 0.0
			var cyy := 0.0
			for q in pts:
				cxx += (q.x - m.x) * (q.x - m.x)
				cxy += (q.x - m.x) * (q.y - m.y)
				cyy += (q.y - m.y) * (q.y - m.y)
			cxx /= float(pts.size())
			cxy /= float(pts.size())
			cyy /= float(pts.size())
			var tr := (cxx + cyy) * 0.5
			var disc := sqrt(maxf(tr * tr - (cxx * cyy - cxy * cxy), 0.0))
			var major := sqrt(maxf(tr + disc, 0.0))
			var minor := sqrt(maxf(tr - disc, 0.0))
			var extra := clampf((minor - 0.1) * 1.1, 0.0, 0.36) if minor > 0.22 and major > 2.2 * minor else 0.0
			var shift := wsum / wtot if links > 1 else Vector2.ZERO
			if extra > 0.0:
				shift = m
			nodes[cy * map.w + cx] = Vector3(cx + 0.5 + shift.x, cy + 0.5 + shift.y, extra)
			# Which way the road runs here, when it clearly runs one way.
			var angle := 0.5 * atan2(2.0 * cxy, cxx - cyy)
			axes[cy * map.w + cx] = Vector2(cos(angle), sin(angle)) if major > 1.8 * maxf(minor, 0.05) else Vector2.ZERO
	# Where a road ends at the river beside a bridge rather than on it, the
	# last stretch to the water is dropped: the road turns onto the bridge.
	for deck in _decks:
		var c: Vector2 = deck["centre"]
		var dir: Vector2 = deck["dir"]
		var reach: float = deck["half_len"] + DECK_RAMP + 4.0
		for key: int in nodes.keys():
			var p: Vector3 = nodes[key]
			var rel := Vector2(p.x, p.y) - c
			if absf(rel.dot(dir)) > reach or absf(rel.dot(Vector2(dir.y, -dir.x))) > float(deck["half_wid"]) + 4.0:
				continue
			if _water_dist[key] == 0 and _near_water(key % map.w, key / map.w, 1):
				nodes.erase(key)
	var segs := PackedVector2Array()
	var wide := PackedFloat32Array()
	var paved := PackedFloat32Array()
	for key: int in nodes:
		var cx := key % map.w
		var cy := key / map.w
		var p: Vector3 = nodes[key]
		var linked := false
		for k in steps.size():
			var q := Vector2i(cx, cy) + steps[k]
			if not map.inside(q.x, q.y) or not nodes.has(q.y * map.w + q.x):
				continue
			linked = true
			if k < 4:
				# Two roads running side by side are not joined across.
				var step := Vector2(steps[k]).normalized()
				var ax: Vector2 = axes.get(key, Vector2.ZERO)
				var aq: Vector2 = axes.get(q.y * map.w + q.x, Vector2.ZERO)
				if (ax != Vector2.ZERO and absf(step.dot(ax)) < 0.4) or (aq != Vector2.ZERO and absf(step.dot(aq)) < 0.4):
					continue
				var o: Vector3 = nodes[q.y * map.w + q.x]
				segs.append(Vector2(p.x, p.y))
				segs.append(Vector2(o.x, o.y))
				wide.append(p.z)
				wide.append(o.z)
				paved.append(0.0)
				paved.append(0.0)
		if not linked:
			segs.append(Vector2(p.x, p.y))
			segs.append(Vector2(p.x, p.y))
			wide.append(p.z)
			wide.append(p.z)
			paved.append(0.0)
			paved.append(0.0)
	# Roads that set out from beside a base all start at its centre, so they
	# meet there instead of stopping short in the field.
	for start: Vector2i in map.starts:
		var hub := Vector2(start.x + 0.5, start.y + 0.5)
		for key: int in nodes:
			var cx := key % map.w
			var cy := key / map.w
			if Vector2(cx + 0.5, cy + 0.5).distance_to(hub) > 8.0:
				continue
			# Only the end of each road nearest the base: no road neighbour
			# of it is closer to the centre.
			var here := Vector2(cx + 0.5, cy + 0.5).distance_to(hub)
			var nearest := true
			for d in steps:
				if map.inside(cx + d.x, cy + d.y) and nodes.has((cy + d.y) * map.w + cx + d.x) and Vector2(cx + d.x + 0.5, cy + d.y + 0.5).distance_to(hub) < here:
					nearest = false
			if not nearest:
				continue
			var p: Vector3 = nodes[key]
			if not _lane_clear(Vector2(p.x, p.y), hub):
				continue
			segs.append(Vector2(p.x, p.y))
			segs.append(hub)
			wide.append(p.z)
			wide.append(0.0)
			paved.append(0.0)
			paved.append(0.0)
	for deck in _decks:
		var c: Vector2 = deck["centre"]
		var dir: Vector2 = deck["dir"]
		var side: Vector2 = deck["side"]
		var hl: float = deck["half_len"]
		var ew: float = deck["end_half"]
		for sgn: float in [-1.0, 1.0]:
			var out := dir * sgn
			var end := c + out * (hl + DECK_RAMP)
			# The paving runs on past the ramp, as wide as the ramp's foot,
			# breaking up and wearing into the dirt.
			for k in 3:
				var off := side * (ew - 0.45) * (float(k) - 1.0)
				segs.append(end - out * 0.4 + off)
				segs.append(end + out * 2.0 + off * 0.35)
				wide.append(0.0)
				wide.append(0.0)
				paved.append(1.0)
				paved.append(0.0)
			var best := Vector3.ZERO
			var best_d := 1e9
			for cy in range(int(end.y) - 5, int(end.y) + 6):
				for cx in range(int(end.x) - 5, int(end.x) + 6):
					if not map.inside(cx, cy) or not nodes.has(cy * map.w + cx):
						continue
					var p: Vector3 = nodes[cy * map.w + cx]
					if (Vector2(p.x, p.y) - c).dot(out) < hl - 0.6:
						continue
					var dd := Vector2(p.x, p.y).distance_to(end + out * 1.0)
					if dd < best_d:
						best_d = dd
						best = p
			if best_d < 4.5:
				segs.append(end + out * 0.8)
				segs.append(Vector2(best.x, best.y))
				wide.append(best.z)
				wide.append(best.z)
				paved.append(0.4)
				paved.append(0.0)
	var n := map.w * ROAD_RES
	_road_dist.resize(n * n)
	_road_dist.fill(ROAD_RANGE)
	var pave := PackedFloat32Array()
	pave.resize(n * n)
	pave.fill(0.0)
	var inv := 1.0 / float(ROAD_RES)
	for s in range(0, segs.size(), 2):
		var a := segs[s]
		var ab := segs[s + 1] - a
		var e0 := wide[s]
		var e1 := wide[s + 1]
		var p0 := paved[s]
		var p1 := paved[s + 1]
		var len2 := maxf(ab.length_squared(), 0.000001)
		var x0 := maxi(0, int((minf(a.x, a.x + ab.x) - ROAD_RANGE) * ROAD_RES))
		var x1 := mini(n - 1, int((maxf(a.x, a.x + ab.x) + ROAD_RANGE) * ROAD_RES))
		var y0 := maxi(0, int((minf(a.y, a.y + ab.y) - ROAD_RANGE) * ROAD_RES))
		var y1 := mini(n - 1, int((maxf(a.y, a.y + ab.y) + ROAD_RANGE) * ROAD_RES))
		for py in range(y0, y1 + 1):
			var row := py * n
			var pz := (float(py) + 0.5) * inv - a.y
			for px in range(x0, x1 + 1):
				var pxw := (float(px) + 0.5) * inv - a.x
				var t := clampf((pxw * ab.x + pz * ab.y) / len2, 0.0, 1.0)
				var dx := pxw - ab.x * t
				var dz := pz - ab.y * t
				var d := sqrt(dx * dx + dz * dz) - lerpf(e0, e1, t)
				if d < _road_dist[row + px]:
					_road_dist[row + px] = d
				if p0 + p1 > 0.0 and d < ROAD_HALF + 0.3:
					pave[row + px] = maxf(pave[row + px], lerpf(p0, p1, t))
	# The lanes of the ruined town: each ruin joined to its nearest
	# neighbours, and the town to the road, by narrow paved streets.
	var street := PackedFloat32Array()
	street.resize(n * n)
	street.fill(ROAD_RANGE)
	var lanes := _town_lanes(nodes)
	_lanes = lanes
	for s in range(0, lanes.size(), 2):
		var a := lanes[s]
		var ab := lanes[s + 1] - a
		var len2 := maxf(ab.length_squared(), 0.000001)
		var x0 := maxi(0, int((minf(a.x, a.x + ab.x) - 1.0) * ROAD_RES))
		var x1 := mini(n - 1, int((maxf(a.x, a.x + ab.x) + 1.0) * ROAD_RES))
		var y0 := maxi(0, int((minf(a.y, a.y + ab.y) - 1.0) * ROAD_RES))
		var y1 := mini(n - 1, int((maxf(a.y, a.y + ab.y) + 1.0) * ROAD_RES))
		for py in range(y0, y1 + 1):
			var row := py * n
			var pz := (float(py) + 0.5) * inv - a.y
			for px in range(x0, x1 + 1):
				var pxw := (float(px) + 0.5) * inv - a.x
				var t := clampf((pxw * ab.x + pz * ab.y) / len2, 0.0, 1.0)
				var dx := pxw - ab.x * t
				var dz := pz - ab.y * t
				street[row + px] = minf(street[row + px], sqrt(dx * dx + dz * dz))
	var bytes := PackedByteArray()
	bytes.resize(n * n * 3)
	for i in n * n:
		bytes[i * 3] = int(clampf(_road_dist[i] / ROAD_RANGE, 0.0, 1.0) * 255.0)
		bytes[i * 3 + 1] = int(clampf(pave[i], 0.0, 1.0) * 255.0)
		bytes[i * 3 + 2] = int(clampf(street[i] / ROAD_RANGE, 0.0, 1.0) * 255.0)
	_road_tex = ImageTexture.create_from_image(Image.create_from_data(n, n, false, Image.FORMAT_RGB8, bytes))


## Centre lines of the town's streets: every ruined house to its nearest
## one or two neighbours, and the nearest house of each cluster to the road.
## A street never crosses water, rock or a wood.
func _town_lanes(nodes: Dictionary) -> PackedVector2Array:
	var houses: Array[Vector2] = []
	for cy in map.h:
		for cx in map.w:
			if map.terrain[cy * map.w + cx] == Tables.T_RUBBLE:
				houses.append(Vector2(cx + 0.5, cy + 0.5))
	var out := PackedVector2Array()
	var done := {}
	for i in houses.size():
		var near: Array = []
		for j in houses.size():
			if i == j:
				continue
			var d := houses[i].distance_to(houses[j])
			if d > 1.2 and d < 5.5:
				near.append([d, j])
		near.sort_custom(func(x: Array, y: Array) -> bool: return x[0] < y[0])
		for k in mini(2, near.size()):
			var j: int = near[k][1]
			var key := mini(i, j) * 10000 + maxi(i, j)
			if done.has(key) or not _lane_clear(houses[i], houses[j]):
				continue
			done[key] = true
			out.append(houses[i])
			out.append(houses[j])
		# A house near the road gets a lane out to it.
		var best := Vector2.ZERO
		var best_d := 3.6
		for key2: int in nodes:
			var p: Vector3 = nodes[key2]
			var d2 := houses[i].distance_to(Vector2(p.x, p.y))
			if d2 < best_d:
				best_d = d2
				best = Vector2(p.x, p.y)
		if best_d < 3.6 and _lane_clear(houses[i], best):
			out.append(houses[i])
			out.append(best)
	return out


func _lane_clear(a: Vector2, b: Vector2) -> bool:
	var steps := int(a.distance_to(b) * 3.0) + 1
	for k in steps + 1:
		var p := a.lerp(b, float(k) / float(steps))
		var t := map.terrain[clampi(int(p.y), 0, map.h - 1) * map.w + clampi(int(p.x), 0, map.w - 1)]
		if t == Tables.T_WATER or t == Tables.T_BRIDGE or t == Tables.T_ROCK or t == Tables.T_WOODS or t == Tables.T_FORD:
			return false
	return true


## Distance from a point to the nearest road centre line, in cells.
func _road_at(x: float, z: float) -> float:
	var n := map.w * ROAD_RES
	var fx := clampf(x * ROAD_RES - 0.5, 0.0, float(n) - 1.001)
	var fz := clampf(z * ROAD_RES - 0.5, 0.0, float(n) - 1.001)
	var ix := int(fx)
	var iz := int(fz)
	var tx := fx - float(ix)
	var tz := fz - float(iz)
	var i := iz * n + ix
	var a := lerpf(_road_dist[i], _road_dist[i + 1], tx)
	var b := lerpf(_road_dist[i + n], _road_dist[i + n + 1], tx)
	return lerpf(a, b, tz)


# --- Ground ------------------------------------------------------------------------

## How much of each ground material a cell shows, plus wetness.
func _cell_weights(cx: int, cy: int, out: PackedFloat32Array) -> void:
	cx = clampi(cx, 0, map.w - 1)
	cy = clampi(cy, 0, map.h - 1)
	var i := cy * map.w + cx
	var r := _hash(cx, cy)
	var t := map.terrain[i]
	match t:
		Tables.T_ROAD:
			# The road mask paints the road itself; this is what its
			# shoulders fade into.
			out[L_GRASS] += 0.7
			out[L_DIRT] += 0.3
		Tables.T_WOODS:
			out[L_FOREST] += 1.0
		Tables.T_MUD:
			out[L_MUD] += 0.8
			out[L_GRASS] += 0.2
			out[L_WET] += 0.12
		Tables.T_WATER, Tables.T_BRIDGE:
			out[L_MUD] += 0.65
			out[L_ROCK] += 0.35
			out[L_WET] += 1.0
		Tables.T_FORD:
			out[L_ROCK] += 0.6
			out[L_DIRT] += 0.4
			out[L_WET] += 0.8
		Tables.T_RUBBLE:
			out[L_RUBBLE] += 0.85
			out[L_DIRT] += 0.15
		Tables.T_ROCK:
			out[L_ROCK] += 1.0
		_:
			if map.height[i] > 0:
				out[L_HIGH] += 0.75
				out[L_GRASS] += 0.25
			else:
				out[L_GRASS] += 0.82 + r * 0.18
				out[L_HIGH] += 0.18 - r * 0.18
	if t == Tables.T_GRASS or t == Tables.T_ROAD or t == Tables.T_MUD:
		# Leaf litter spills out from under the trees, and broken masonry
		# lies in the streets between the ruins.
		out[L_FOREST] += _edge_wood[i] * 0.6
		out[L_RUBBLE] += _town[i] * 0.22
		out[L_DIRT] += _town[i] * 0.3


## The ground mesh is made in square pieces, so that when a building's pad
## reshapes the ground only the pieces it touches are made again.
func _build_ground(mat: ShaderMaterial) -> void:
	_ground_mat = mat
	# What each vertex is made of does not change; only its slope does.
	_base_w.resize(_gw * _gh * 8)
	var wts: PackedFloat32Array = []
	wts.resize(8)
	for gy in _gh:
		for gx in _gw:
			wts.fill(0.0)
			var x0 := (gx - 1) / SUB if gx > 0 else 0
			var x1 := gx / SUB
			var y0 := (gy - 1) / SUB if gy > 0 else 0
			var y1 := gy / SUB
			_cell_weights(x0, y0, wts)
			_cell_weights(x1, y0, wts)
			_cell_weights(x0, y1, wts)
			_cell_weights(x1, y1, wts)
			var o := (gy * _gw + gx) * 8
			for k in 8:
				_base_w[o + k] = wts[k] * 0.25
	# Pieces across and down: a tall map has more rows than columns.
	for cj in _pieces_y():
		for ci in _pieces_x():
			var mi := MeshInstance3D.new()
			mi.mesh = _ground_piece(ci, cj)
			# On a phone the ground does not shadow itself: its coarser shadow
			# map turns that into stripes across every field (shadow acne).
			# Everything standing on the ground still casts onto it.
			if not _high:
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mi)
			_ground_pieces.append(mi)
	# Dark ground beyond the map edge, so the camera never sees a void.
	var skirt_mesh := PlaneMesh.new()
	skirt_mesh.size = Vector2(map.w + 120, map.h + 120)
	var skirt := MeshInstance3D.new()
	skirt.mesh = skirt_mesh
	var sm := StandardMaterial3D.new()
	sm.albedo_color = Color(0.012, 0.016, 0.014)
	sm.roughness = 1.0
	skirt.material_override = sm
	skirt.position = Vector3(map.w * 0.5, -0.9, map.h * 0.5)
	skirt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(skirt)


# --- Trees, rocks and ruins ------------------------------------------------------------

func _pieces_x() -> int:
	return int(ceil(float(map.w) / float(GROUND_CHUNK)))


func _pieces_y() -> int:
	return int(ceil(float(map.h) / float(GROUND_CHUNK)))


func _ground_piece(ci: int, cj: int) -> ArrayMesh:
	var span := GROUND_CHUNK * SUB
	var gx0 := ci * span
	var gy0 := cj * span
	var gx1 := mini(gx0 + span, _gw - 1)
	var gy1 := mini(gy0 + span, _gh - 1)
	var w := gx1 - gx0 + 1
	var h := gy1 - gy0 + 1
	var count := w * h
	var verts: PackedVector3Array = []
	var normals: PackedVector3Array = []
	var tangents: PackedFloat32Array = []
	var colors: PackedColorArray = []
	var uvs: PackedVector2Array = []
	var uv2s: PackedVector2Array = []
	var indices: PackedInt32Array = []
	verts.resize(count)
	normals.resize(count)
	tangents.resize(count * 4)
	colors.resize(count)
	uvs.resize(count)
	uv2s.resize(count)
	var step := 1.0 / SUB
	var wts: PackedFloat32Array = []
	wts.resize(8)
	for gy in range(gy0, gy1 + 1):
		for gx in range(gx0, gx1 + 1):
			var i := gy * _gw + gx
			var j := (gy - gy0) * w + (gx - gx0)
			var y := _hgrid[i]
			verts[j] = Vector3(gx * step, y, gy * step)
			var hl := _hgrid[i - 1] if gx > 0 else y
			var hr := _hgrid[i + 1] if gx < _gw - 1 else y
			var hu := _hgrid[i - _gw] if gy > 0 else y
			var hd := _hgrid[i + _gw] if gy < _gh - 1 else y
			var nrm := Vector3(hl - hr, 2.0 * step, hu - hd).normalized()
			normals[j] = nrm
			tangents[j * 4] = 1.0
			tangents[j * 4 + 3] = 1.0
			var o := i * 8
			for k in 8:
				wts[k] = _base_w[o + k]
			# Steep slopes show bare ground: rock on the hills, soil and
			# gravel on the river banks.
			var steep := clampf((1.0 - nrm.y) * 7.0, 0.0, 1.0)
			if y < 0.06:
				wts[L_MUD] += steep * 0.45
				wts[L_DIRT] += steep * 0.35
			else:
				wts[L_ROCK] += steep * 0.8
				wts[L_DIRT] += steep * 0.4
			if y < -0.1:
				wts[L_WET] = maxf(wts[L_WET], clampf((-0.1 - y) * 4.0, 0.0, 1.0))
			colors[j] = Color(wts[L_GRASS], wts[L_HIGH], wts[L_DIRT], wts[L_FOREST])
			uvs[j] = Vector2(wts[L_ROCK], wts[L_MUD])
			uv2s[j] = Vector2(wts[L_RUBBLE], clampf(wts[L_WET], 0.0, 1.0))
	for ly in h - 1:
		for lx in w - 1:
			var i := ly * w + lx
			indices.append(i)
			indices.append(i + 1)
			indices.append(i + w)
			indices.append(i + 1)
			indices.append(i + w + 1)
			indices.append(i + w)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TANGENT] = tangents
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, _ground_mat)
	return mesh


# --- Building pads -------------------------------------------------------------

## The world the parent view shows, if it has one with buildings.
func _world_object() -> Object:
	var owner_view := get_parent()
	if owner_view == null or not ("world" in owner_view):
		return null
	var wd: Object = owner_view.get("world")
	if wd == null or not ("b_top" in wd and "b_hp" in wd and "b_x" in wd and "b_y" in wd and "b_type" in wd and "bc_size" in wd):
		return null
	return wd


## Every standing building gets a level pad once. record: remember how far
## the ground moved, for grass and props that were placed before. Returns
## the mesh vertices touched (size 0 if none).
func _pad_buildings(record: bool) -> Rect2i:
	var wd := _world_object()
	var area := Rect2i()
	if wd == null:
		return area
	var top: int = wd.get("b_top")
	var hp: PackedInt32Array = wd.get("b_hp")
	var bx: PackedInt32Array = wd.get("b_x")
	var bz: PackedInt32Array = wd.get("b_y")
	var bt: PackedInt32Array = wd.get("b_type")
	var sizes: Variant = wd.get("bc_size")
	for b in top:
		if hp[b] <= 0:
			continue
		var size := int(sizes[bt[b]])
		var key := Vector3i(bx[b], bz[b], size)
		if _padded.has(key):
			continue
		_padded[key] = true
		var r := _pad(bx[b], bz[b], size, record)
		if r.size.x > 0:
			area = r if area.size.x == 0 else area.merge(r)
	return area


## Brings the ground under a footprint to the height the building stands
## at (the ground at its centre, which is where the view puts it) and eases
## it back to the natural slope over an apron, longer where the ground had
## further to move. The apron leaves the river bed alone.
func _pad(x0: int, y0: int, size: int, record: bool) -> Rect2i:
	for y in range(y0, y0 + size):
		for x in range(x0, x0 + size):
			if not map.inside(x, y) or _wet_kind(map.terrain[y * map.w + x]):
				return Rect2i()
	var level := _grid_y(x0 + size * 0.5, y0 + size * 0.5)
	var lo := Vector2(x0 - 0.08, y0 - 0.08)
	var hi := Vector2(x0 + size + 0.08, y0 + size + 0.08)
	# The further the ground has to move, the longer the slope back to it.
	var shift := 0.0
	for gy in range(int(ceil(lo.y * SUB)), int(floor(hi.y * SUB)) + 1):
		for gx in range(int(ceil(lo.x * SUB)), int(floor(hi.x * SUB)) + 1):
			if gx >= 0 and gy >= 0 and gx < _gw and gy < _gh:
				shift = maxf(shift, absf(_hgrid[gy * _gw + gx] - level))
	var apron := clampf(PAD_APRON + shift * 0.8, PAD_APRON, 1.7)
	var gx0 := maxi(0, int(floor((lo.x - apron) * SUB)))
	var gx1 := mini(_gw - 1, int(ceil((hi.x + apron) * SUB)))
	var gy0 := maxi(0, int(floor((lo.y - apron) * SUB)))
	var gy1 := mini(_gh - 1, int(ceil((hi.y + apron) * SUB)))
	for gy in range(gy0, gy1 + 1):
		var pz := float(gy) / SUB
		var dz := maxf(maxf(lo.y - pz, pz - hi.y), 0.0)
		for gx in range(gx0, gx1 + 1):
			var px := float(gx) / SUB
			var dx := maxf(maxf(lo.x - px, px - hi.x), 0.0)
			var d := sqrt(dx * dx + dz * dz)
			if d >= apron:
				continue
			var i := gy * _gw + gx
			var h := _hgrid[i]
			var nh := level
			if d > 0.0:
				# The apron eases onto the pad, but leaves the river bed alone.
				if _locked[i] != 0 or h < -0.15:
					continue
				nh = lerpf(level, h, smoothstep(0.0, apron, d))
			else:
				_locked[i] = 1
			if record:
				_lift[i] += nh - h
			_hgrid[i] = nh
	return Rect2i(gx0, gy0, gx1 - gx0 + 1, gy1 - gy0 + 1)


## Remakes the ground pieces a pad touched, and tells grass and props how
## far the ground under them moved.
func _refresh_ground(area: Rect2i) -> void:
	var span := GROUND_CHUNK * SUB
	var nx := _pieces_x()
	var ny := _pieces_y()
	var ci0 := clampi((area.position.x - 1) / span, 0, nx - 1)
	var ci1 := clampi((area.end.x + 1) / span, 0, nx - 1)
	var cj0 := clampi((area.position.y - 1) / span, 0, ny - 1)
	var cj1 := clampi((area.end.y + 1) / span, 0, ny - 1)
	for cj in range(cj0, cj1 + 1):
		for ci in range(ci0, ci1 + 1):
			_ground_pieces[cj * nx + ci].mesh = _ground_piece(ci, cj)
	for gy in range(area.position.y, area.end.y):
		for gx in range(area.position.x, area.end.x):
			_lift_img.set_pixel(gx, gy, Color(_lift[gy * _gw + gx], 0.0, 0.0))
	_lift_tex.update(_lift_img)


func _build_props() -> void:
	# Where something gets built, the clutter and grass on its cells go.
	_clear_bytes.resize(map.w * map.h)
	_clear_bytes.fill(255)
	_clear_tex = ImageTexture.create_from_image(Image.create_from_data(map.w, map.h, false, Image.FORMAT_L8, _clear_bytes))
	var lists := {}
	for key: String in SceneryKit.TREES + ["rock", "rock_b", "boulder", "stone", "ruin", "ruin_b", "ruin_c", "ruin_long", "debris", "bush", "fern", "log", "garden_wall", "car"]:
		lists[key] = []
	var per_cell := 2.7 if _high else 1.5
	var used := {}
	for cy in map.h:
		for cx in map.w:
			var t := map.terrain[cy * map.w + cx]
			var r := _hash(cx, cy, 3)
			match t:
				Tables.T_WOODS:
					var n := int(per_cell + r)
					var patch := sin(cx * 0.21) + cos(cy * 0.17) > 0.1
					for k in n:
						var px := cx + 0.15 + _hash(cx, cy, 10 + k) * 0.7
						var pz := cy + 0.15 + _hash(cx, cy, 20 + k) * 0.7
						if _road_at(px, pz) < ROAD_HALF + 0.45 or _off_decks(Vector2(px, pz), false) == Vector2.INF:
							continue
						var s := 0.9 + _hash(cx, cy, 30 + k) * 0.8
						var pick := _hash(cx, cy, 60 + k)
						var key: String
						if (patch and _hash(cx, cy, 40 + k) > 0.2) or _hash(cx, cy, 41 + k) > 0.9:
							key = "conifer" if pick < 0.55 else "conifer_b"
						else:
							key = "broadleaf" if pick < 0.4 else ("broadleaf_b" if pick < 0.75 else "broadleaf_c")
						lists[key].append(_xf(px, pz, s, _hash(cx, cy, 50 + k) * TAU))
					if r > 0.6 and _off_decks(Vector2(cx + r, cy + 1.0 - r), false) != Vector2.INF:
						lists["bush"].append(_xf(cx + r, cy + 1.0 - r, 0.8 + r, r * 40.0))
					if _high and _hash(cx, cy, 77) > 0.45:
						lists["fern"].append(_xf(cx + _hash(cx, cy, 78), cy + _hash(cx, cy, 79), 0.8 + r * 0.6, r * 21.0))
					if _hash(cx, cy, 81) > 0.88 and _road_at(cx + 0.5, cy + 0.5) > ROAD_HALF + 0.6:
						lists["log"].append(_xf(cx + 0.3 + _hash(cx, cy, 82) * 0.4, cy + 0.3 + _hash(cx, cy, 83) * 0.4, 0.8 + r * 0.4, _hash(cx, cy, 84) * TAU, false))
				Tables.T_ROCK:
					var at := _off_decks(Vector2(cx + 0.5, cy + 0.5), true)
					lists["rock" if _hash(cx, cy, 9) < 0.5 else "rock_b"].append(_xf(at.x, at.y, 0.95 + r * 0.45, r * TAU))
					var bp := Vector2(cx + 0.2 + r * 0.5, cy + 0.8 - r * 0.4)
					if r > 0.5 and _off_decks(bp, false) != Vector2.INF and _road_at(bp.x, bp.y) > ROAD_HALF + 0.3:
						lists["boulder"].append(_xf(bp.x, bp.y, 0.5 + r * 0.5, r * 31.0))
				Tables.T_RUBBLE:
					if used.has(cy * map.w + cx):
						continue
					# Two ruined cells side by side make one longer house.
					var right := map.inside(cx + 1, cy) and map.terrain[cy * map.w + cx + 1] == Tables.T_RUBBLE and not used.has(cy * map.w + cx + 1)
					var down := map.inside(cx, cy + 1) and map.terrain[(cy + 1) * map.w + cx] == Tables.T_RUBBLE and not used.has((cy + 1) * map.w + cx)
					if right:
						used[cy * map.w + cx + 1] = true
						lists["ruin_long"].append(_xf(cx + 1.0, cy + 0.5, 1.08, PI if r > 0.5 else 0.0, false))
					elif down:
						used[(cy + 1) * map.w + cx] = true
						lists["ruin_long"].append(_xf(cx + 0.5, cy + 1.0, 1.08, PI * 0.5 if r > 0.5 else PI * 1.5, false))
					else:
						var key := "ruin" if r < 0.45 else ("ruin_b" if r < 0.85 else "ruin_c")
						lists[key].append(_xf(cx + 0.5, cy + 0.5, 1.12 + r * 0.1, float(int(r * 37.0) % 4) * PI * 0.5, false))
				Tables.T_GRASS, Tables.T_MUD:
					var tw := _town[cy * map.w + cx]
					if tw > 0.2 and r < tw * 0.4:
						# Masonry thrown into the street.
						lists["debris"].append(_xf(cx + 0.2 + r * 0.6, cy + 0.3 + _hash(cx, cy, 5) * 0.5, 0.7 + r * 0.5, r * 61.0, false))
					elif r < 0.05:
						lists["bush"].append(_xf(cx + 0.3 + r * 6.0, cy + 0.5, 0.6 + r * 9.0, r * 90.0))
					elif r > 0.985 and _road_at(cx + 0.5, cy + 0.5) > ROAD_HALF + 0.7:
						lists["broadleaf_c"].append(_xf(cx + 0.5, cy + 0.5, 1.1, r * 50.0))
					elif r > 0.972 and _road_at(cx + 0.5, cy + 0.5) > ROAD_HALF + 0.6 and _off_decks(Vector2(cx + 0.5, cy + 0.5), false) != Vector2.INF:
						lists["boulder"].append(_xf(cx + 0.5, cy + 0.5, 0.35 + r * 0.3, r * 77.0))
					# Shrubs and saplings straggle out from the edge of a wood.
					var edge := _edge_wood[cy * map.w + cx]
					if edge > 0.0 and t == Tables.T_GRASS:
						var ex := cx + 0.2 + _hash(cx, cy, 61) * 0.6
						var ez := cy + 0.2 + _hash(cx, cy, 62) * 0.6
						var e1 := _hash(cx, cy, 63)
						if _road_at(ex, ez) > ROAD_HALF + 0.4 and _off_decks(Vector2(ex, ez), false) != Vector2.INF:
							if e1 < edge * 0.3:
								lists["broadleaf_c" if _hash(cx, cy, 64) < 0.6 else "conifer_b"].append(_xf(ex, ez, 0.45 + _hash(cx, cy, 65) * 0.25, e1 * 40.0))
							elif e1 < edge * 0.7:
								lists["bush"].append(_xf(ex, ez, 0.6 + _hash(cx, cy, 66) * 0.5, e1 * 70.0))
					# Loose stones lying in the grass, more of them by water.
					var r2 := _hash(cx, cy, 71)
					var stony := 0.4 if _near(cx, cy, Tables.T_WATER) else 0.05
					if r2 < stony:
						for k in 1 + int(r2 * 40.0) % 3:
							var sx := cx + _hash(cx, cy, 80 + k)
							var sz := cy + _hash(cx, cy, 90 + k)
							if _road_at(sx, sz) < ROAD_HALF + 0.2 or _off_decks(Vector2(sx, sz), false) == Vector2.INF:
								continue
							lists["stone"].append(_xf(sx, sz, 0.12 + _hash(cx, cy, 95 + k) * 0.16, _hash(cx, cy, 99 + k) * TAU))
					# Now and then a bigger stone half sunk at the water's edge.
					for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
						if not map.inside(cx + d.x, cy + d.y) or map.terrain[(cy + d.y) * map.w + cx + d.x] != Tables.T_WATER:
							continue
						if _hash(cx, cy, 300 + d.x * 3 + d.y * 5) > 0.14:
							continue
						var w := Vector2(cx + 0.5 + d.x * 0.62, cy + 0.5 + d.y * 0.62) + Vector2(d.y, d.x) * (_hash(cx, cy, 310) - 0.5) * 0.6
						if _off_decks(w, false) == Vector2.INF:
							continue
						var big := _xf(w.x, w.y, 0.4 + _hash(cx, cy, 320) * 0.35, _hash(cx, cy, 330) * TAU)
						big.origin.y -= 0.06
						lists["stone"].append(big)
					# Small stones kicked to the side of a road.
					var rv := _road_at(cx + 0.5, cy + 0.5)
					if rv < ROAD_HALF + 1.0 and _hash(cx, cy, 340) < 0.35:
						for k in 2:
							var vx := cx + _hash(cx, cy, 350 + k)
							var vz := cy + _hash(cx, cy, 360 + k)
							var vd := _road_at(vx, vz)
							if vd > ROAD_HALF + 0.05 and vd < ROAD_HALF + 0.35 and _off_decks(Vector2(vx, vz), false) != Vector2.INF:
								lists["stone"].append(_xf(vx, vz, 0.07 + _hash(cx, cy, 370 + k) * 0.06, _hash(cx, cy, 380 + k) * TAU))
				Tables.T_FORD:
					if r > 0.45:
						lists["stone"].append(_xf(cx + r, cy + 1.0 - r, 0.3 + r * 0.3, r * 60.0))
	# Garden walls line the town's streets, set back from them, with gaps;
	# now and then a burnt-out car stands at the kerb.
	for li in range(0, _lanes.size(), 2):
		var a := _lanes[li]
		var d := _lanes[li + 1] - a
		var length := d.length()
		if length < 1.5:
			continue
		var along := d / length
		var side := Vector2(-along.y, along.x)
		var yaw := -atan2(along.y, along.x)
		var t := 0.7
		var k := 0
		while t < length - 0.7:
			k += 1
			var h := _hash(int(a.x * 7.0), int(a.y * 7.0), 400 + k)
			for sgn: float in [-1.0, 1.0]:
				var p := a + along * t + side * sgn * 0.42
				var cell := map.terrain[clampi(int(p.y), 0, map.h - 1) * map.w + clampi(int(p.x), 0, map.w - 1)]
				if cell != Tables.T_GRASS or h < 0.12 or _road_at(p.x, p.y) < ROAD_HALF + 0.3:
					continue
				lists["garden_wall"].append(_xf(p.x, p.y, 1.0, yaw, false))
			if h > 0.9:
				var q := a + along * t + side * 0.18
				lists["car"].append(_xf(q.x, q.y, 1.0, yaw + (h - 0.95) * 4.0, false))
			t += 0.62
	var tree_mat := _material("res://view/shaders/prop.gdshader")
	tree_mat.set_shader_parameter("sway", 0.03)
	tree_mat.set_shader_parameter("atlas", SceneryKit.atlas())
	var rock_mat := _stone_material(L_STONE, 0.6, Vector3(0.74, 0.78, 0.83), 0.4)
	var ruin_mat := _stone_material(L_CONCRETE, 0.9, Vector3(1.08, 1.04, 0.98), 0.0)
	for key: String in lists:
		var xfs: Array = lists[key]
		if not (key.begins_with("ruin") or key.begins_with("rock")):
			# Nothing grows or lies on a bridge deck or its ramps.
			xfs = xfs.filter(func(x: Transform3D) -> bool: return _off_decks(Vector2(x.origin.x, x.origin.z), false) != Vector2.INF)
		if xfs.is_empty():
			continue
		var mesh: Mesh = SceneryKit.mesh(key) if SceneryKit.has(key) else ModelKit.prop(key)
		var mat: Material = tree_mat
		if key.begins_with("ruin") or key == "debris" or key == "garden_wall" or key == "car":
			mat = ruin_mat
		elif key in ["rock", "rock_b", "boulder", "stone"]:
			mat = rock_mat
		var shadow := not (key == "stone" or key == "fern" or key == "debris" or key == "log")
		# On a phone, low things (bushes, ferns, stones) cast no shadow: each
		# shadow layer draws every caster again, and theirs barely show.
		if not _high and mesh.get_aabb().size.y < 0.5:
			shadow = false
		var buf := PackedFloat32Array()
		for xf: Transform3D in xfs:
			_put_xf(buf, xf.basis, xf.origin)
		_tiled(buf, mesh, mat, shadow, 0.0)


## Stone props wear one of the photographed ground materials, projected on
## from the world so every face has the same grain. moss > 0 lets moss
## grow on their tops.
func _stone_material(layer: int, scale: float, tint: Vector3, moss: float) -> ShaderMaterial:
	var m := _material("res://view/shaders/prop.gdshader")
	m.set_shader_parameter("ground_tex", _albedo)
	m.set_shader_parameter("solid_layer", float(layer))
	m.set_shader_parameter("solid_scale", scale)
	m.set_shader_parameter("solid_tint", tint)
	m.set_shader_parameter("moss", moss)
	m.set_shader_parameter("moss_layer", float(L_GRASS))
	if _high:
		m.set_shader_parameter("ground_nrm", _normal)
		m.set_shader_parameter("solid_bump", 1.0)
	return m


## Where a prop at p may stand: pushed sideways off any bridge deck or its
## ramps. Returns p unchanged when it is clear, or Vector2.INF for things
## that should simply not be there (trees, bushes).
func _off_decks(p: Vector2, movable: bool) -> Vector2:
	for deck in _decks:
		var c: Vector2 = deck["centre"]
		var dir: Vector2 = deck["dir"]
		var across := Vector2(dir.y, -dir.x)
		var lz := (p - c).dot(dir)
		var lx := (p - c).dot(across)
		var hw: float = deck["half_wid"] + 0.85
		if absf(lz) < float(deck["half_len"]) + DECK_RAMP + 1.2 and absf(lx) < hw:
			if not movable:
				return Vector2.INF
			return c + dir * lz + across * signf(lx) * hw
	return p


func _near_water(cx: int, cy: int, r: int) -> bool:
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			if map.inside(cx + dx, cy + dy) and _wet_kind(map.terrain[(cy + dy) * map.w + cx + dx]):
				return true
	return false


func _near(cx: int, cy: int, kind: int) -> bool:
	for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		if map.inside(cx + d.x, cy + d.y) and map.terrain[(cy + d.y) * map.w + cx + d.x] == kind:
			return true
	return false


# --- Grass ----------------------------------------------------------------------------

## Grass clumps over the open ground and reeds along the water, built from
## real blades. Desktop only: the phone renderer keeps the bare ground.
## Batched in squares so that whatever is off screen or far away is not
## drawn. Clumps gather in meadows and thin out between them, keep off the
## wheel tracks, and take their colour from the ground they grow from.
func _build_dressing() -> void:
	if not _high:
		return
	var mat := _material("res://view/shaders/grass.gdshader")
	mat.set_shader_parameter("clear_tex", _clear_tex)
	mat.set_shader_parameter("albedo_tex", _albedo)
	var reed_mat := _material("res://view/shaders/grass.gdshader")
	reed_mat.set_shader_parameter("clear_tex", _clear_tex)
	reed_mat.set_shader_parameter("albedo_tex", _albedo)
	reed_mat.set_shader_parameter("reed", 1.0)
	reed_mat.set_shader_parameter("wind", 1.8)
	var patch := FastNoiseLite.new()
	patch.seed = 21
	patch.frequency = 0.09
	patch.fractal_octaves = 3
	# How thick the grass is at each cell corner; a clump in between takes
	# the blend of its four corners.
	var dens_grid := PackedFloat32Array()
	dens_grid.resize((map.w + 1) * (map.h + 1))
	for gy in map.h + 1:
		for gx in map.w + 1:
			dens_grid[gy * (map.w + 1) + gx] = clampf(patch.get_noise_2d(gx, gy) * 1.1 + 0.5, 0.0, 1.0)
	var tuft_meshes: Array[Mesh] = [SceneryKit.mesh("tuft"), SceneryKit.mesh("tuft_b"), SceneryKit.mesh("tuft_tall")]
	var rng := RandomNumberGenerator.new()
	for by in range(0, map.h, CHUNK):
		for bx in range(0, map.w, CHUNK):
			var tufts: Array[PackedFloat32Array] = [PackedFloat32Array(), PackedFloat32Array(), PackedFloat32Array()]
			var reeds: Array[Transform3D] = []
			for cy in range(by, mini(by + CHUNK, map.h)):
				for cx in range(bx, mini(bx + CHUNK, map.w)):
					var t := map.terrain[cy * map.w + cx]
					var tries := 0
					if t == Tables.T_GRASS:
						tries = 64
					elif t == Tables.T_ROAD:
						tries = 20
					elif t == Tables.T_WOODS:
						tries = 5
					elif t == Tables.T_MUD:
						tries = 4
					elif t == Tables.T_RUBBLE:
						tries = 6
					if tries > 0:
						rng.seed = cy * 7919 + cx * 104729 + 17
						var i0 := cy * (map.w + 1) + cx
						var d00 := dens_grid[i0]
						var d10 := dens_grid[i0 + 1]
						var d01 := dens_grid[i0 + map.w + 1]
						var d11 := dens_grid[i0 + map.w + 2]
						var dmax := maxf(maxf(d00, d10), maxf(d01, d11))
						var scale_d := 1.0 if t == Tables.T_GRASS else 0.45
						var accept_max := (dmax * scale_d) * (dmax * scale_d) * 0.9 + 0.07
						var count := int(float(tries) * accept_max + rng.randf())
						var near_road := _road_at(cx + 0.5, cy + 0.5) < ROAD_HALF + 1.3
						var near_deck := _off_decks(Vector2(cx + 0.5, cy + 0.5), false) == Vector2.INF or _off_decks(Vector2(cx + 0.5, cy + 0.5), true).distance_to(Vector2(cx + 0.5, cy + 0.5)) < 1.5
						for k in count:
							var fx := rng.randf()
							var fz := rng.randf()
							var px := cx + fx
							var pz := cy + fz
							var dens := lerpf(lerpf(d00, d10, fx), lerpf(d01, d11, fx), fz) * scale_d
							var roll := rng.randf()
							if roll * accept_max > dens * dens * 0.9 + 0.07:
								continue
							if near_road:
								# Clear of the wheel tracks, thin on the verge,
								# a few along the crown of a lane.
								var rd := _road_at(px, pz)
								if rd < ROAD_HALF + 0.05:
									if rd > 0.12 or roll > 0.3 or t == Tables.T_GRASS:
										continue
								elif rd < ROAD_HALF + 0.4 and roll > 0.5:
									continue
							if near_deck and _off_decks(Vector2(px, pz), false) == Vector2.INF:
								continue
							var gy := ground_y(px, pz)
							if gy < -0.05 or (gy < 0.03 and roll > (gy + 0.05) * 12.0):
								continue
							var sc := 0.6 + rng.randf() * 0.55
							var kind := 0 if rng.randf() < 0.4 else 1
							if dens > 0.7 and rng.randf() > 0.8:
								kind = 2
							var lean := Basis(Vector3(cos(roll * TAU), 0.0, sin(roll * TAU)), (rng.randf() - 0.5) * 0.25)
							var bs := lean * Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(sc, sc * (0.8 + rng.randf() * 0.45), sc))
							_put_xf(tufts[kind], bs, Vector3(px, gy - 0.015, pz))
					if t != Tables.T_GRASS and t != Tables.T_MUD and t != Tables.T_WOODS:
						continue
					# Reeds in uneven clumps on the shallow shelf.
					for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
						if not map.inside(cx + d.x, cy + d.y) or map.terrain[(cy + d.y) * map.w + cx + d.x] != Tables.T_WATER:
							continue
						if _hash(cx + d.x, cy + d.y, 7) < 0.5:
							continue
						var clump := 2 + int(_hash(cx, cy, 205 + d.x * 3 + d.y * 7) * 4.0)
						var along0 := _hash(cx, cy, 207 + d.x + d.y * 5) - 0.5
						for k in clump:
							var along := along0 + (_hash(cx, cy, 210 + k + d.x * 3 + d.y * 7) - 0.5) * 0.35
							var out := 0.5 + _hash(cx, cy, 230 + k) * 0.35
							var px := cx + 0.5 + d.x * out + absf(float(d.y)) * along
							var pz := cy + 0.5 + d.y * out + absf(float(d.x)) * along
							var gy := ground_y(px, pz)
							if gy < -0.36 or gy > 0.02:
								continue
							var s := 0.55 + _hash(cx, cy, 250 + k) * 0.6
							var tilt := Basis(Vector3(1, 0, 0).rotated(Vector3.UP, along * 9.0), (_hash(cx, cy, 260 + k) - 0.5) * 0.3)
							reeds.append(Transform3D(tilt * Basis(Vector3.UP, along * 20.0 + k).scaled(Vector3(s, s * (0.8 + _hash(cx, cy, 270 + k) * 0.5), s)), Vector3(px, gy - 0.06, pz)))
			for kind in 3:
				_dress_buffer(tufts[kind], tuft_meshes[kind], mat, 46.0)
			_dress(reeds, SceneryKit.mesh("reed"), reed_mat, 60.0)


## Appends one instance transform to a multimesh buffer (3 x 4, row-major).
static func _put_xf(buf: PackedFloat32Array, b: Basis, o: Vector3) -> void:
	buf.append_array([b.x.x, b.y.x, b.z.x, o.x, b.x.y, b.y.y, b.z.y, o.y, b.x.z, b.y.z, b.z.z, o.z])


func _dress_buffer(buf: PackedFloat32Array, mesh: Mesh, mat: Material, far: float) -> void:
	_tiled(buf, mesh, mat, false, far)


func _dress(xfs: Array[Transform3D], mesh: Mesh, mat: Material, far: float) -> void:
	var buf := PackedFloat32Array()
	for xf in xfs:
		_put_xf(buf, xf.basis, xf.origin)
	_tiled(buf, mesh, mat, false, far)


## Size, in cells, of the tiles scenery is drawn in.
const PROP_TILE := 16


## Many copies of one mesh (buf: 12 floats per copy, as _put_xf writes),
## drawn as one batch per PROP_TILE square of the map rather than one batch
## across all of it: a batch is only skipped when it is wholly off screen
## (or out of a shadow's reach), so with one batch for the map every copy
## was drawn every frame. far > 0 fades copies out beyond that distance.
func _tiled(buf: PackedFloat32Array, mesh: Mesh, mat: Material, shadow: bool, far: float) -> void:
	if buf.is_empty():
		return
	var cols := int(ceil(float(map.w) / PROP_TILE))
	var rows := int(ceil(float(map.h) / PROP_TILE))
	var parts: Array[PackedFloat32Array] = []
	parts.resize(cols * rows)
	for k in buf.size() / 12:
		var o := k * 12
		var tx := clampi(int(buf[o + 3] / PROP_TILE), 0, cols - 1)
		var tz := clampi(int(buf[o + 11] / PROP_TILE), 0, rows - 1)
		parts[tz * cols + tx].append_array(buf.slice(o, o + 12))
	for part in parts:
		if part.is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = part.size() / 12
		mm.buffer = part
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = mat
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if far > 0.0:
			mmi.visibility_range_end = far
			mmi.visibility_range_end_margin = 8.0
			mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		add_child(mmi)


## Take the grass off a square of cells (something was built there), or
## put it back. The view may call this; when it does not, the ground under
## the buildings of the world this view belongs to is cleared by itself.
func clear_dressing(cx: int, cy: int, size: int, cleared: bool = true) -> void:
	for y in range(maxi(cy, 0), mini(cy + size, map.h)):
		for x in range(maxi(cx, 0), mini(cx + size, map.w)):
			_clear_bytes[y * map.w + x] = 0 if cleared else 255
	_clear_tex.update(Image.create_from_data(map.w, map.h, false, Image.FORMAT_L8, _clear_bytes))


func _clear_under_buildings() -> void:
	var wd := _world_object()
	if wd == null:
		return
	var top: int = wd.get("b_top")
	var hp: PackedInt32Array = wd.get("b_hp")
	var sum := 0
	for b in top:
		if hp[b] > 0:
			sum += (b + 1) * 31
	if sum == _clear_sum:
		return
	_clear_sum = sum
	var bx: PackedInt32Array = wd.get("b_x")
	var bz: PackedInt32Array = wd.get("b_y")
	var bt: PackedInt32Array = wd.get("b_type")
	var sizes: Variant = wd.get("bc_size")
	_clear_bytes.fill(255)
	for b in top:
		if hp[b] <= 0:
			continue
		var size := int(sizes[bt[b]])
		for y in range(maxi(bz[b], 0), mini(bz[b] + size, map.h)):
			for x in range(maxi(bx[b], 0), mini(bx[b] + size, map.w)):
				_clear_bytes[y * map.w + x] = 0
	_clear_tex.update(Image.create_from_data(map.w, map.h, false, Image.FORMAT_L8, _clear_bytes))
	# A new building gets its pad.
	var area := _pad_buildings(true)
	if area.size.x > 0:
		_refresh_ground(area)


func _xf(x: float, z: float, s: float, yaw: float, stretch: bool = true) -> Transform3D:
	var tall := (0.9 + 0.25 * fposmod(yaw, 1.0)) if stretch else 1.0
	var b := Basis(Vector3.UP, yaw).scaled(Vector3(s, s * tall, s))
	return Transform3D(b, Vector3(x, ground_y(x, z) - 0.03, z))


# --- Bridges -----------------------------------------------------------------------------

## Each group of bridge cells becomes one straight deck across the water.
## Worked out before the road mask, which leads the roads onto the decks.
func _plan_bridges() -> void:
	var seen := {}
	for cy in map.h:
		for cx in map.w:
			var c := cy * map.w + cx
			if map.terrain[c] != Tables.T_BRIDGE or seen.has(c):
				continue
			var cells: Array[Vector2i] = []
			var stack: Array[Vector2i] = [Vector2i(cx, cy)]
			seen[c] = true
			while not stack.is_empty():
				var p: Vector2i = stack.pop_back()
				cells.append(p)
				for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1)]:
					var q := p + d
					if map.inside(q.x, q.y) and map.terrain[q.y * map.w + q.x] == Tables.T_BRIDGE and not seen.has(q.y * map.w + q.x):
						seen[q.y * map.w + q.x] = true
						stack.append(q)
			_decks.append(_plan_deck(cells))


func _plan_deck(cells: Array[Vector2i]) -> Dictionary:
	var centre := Vector2.ZERO
	for p in cells:
		centre += Vector2(p.x + 0.5, p.y + 0.5)
	centre /= float(cells.size())
	# The deck runs along whichever direction reaches dry land soonest.
	var best_dir := Vector2(1, 0)
	var best_len := 1e9
	for d: Vector2 in [Vector2(1, 0), Vector2(0, 1), Vector2(1, 1).normalized(), Vector2(1, -1).normalized()]:
		var total := 0.0
		for sgn: float in [-1.0, 1.0]:
			var t := 0.0
			while t < 30.0:
				var q := centre + d * sgn * t
				var tt := map.terrain[clampi(int(q.y), 0, map.h - 1) * map.w + clampi(int(q.x), 0, map.w - 1)]
				if tt != Tables.T_BRIDGE and tt != Tables.T_WATER:
					break
				t += 0.25
			total += t
		if total < best_len:
			best_len = total
			best_dir = d
	var side := Vector2(-best_dir.y, best_dir.x)
	var half_len := 0.0
	var half_wid := 0.0
	for p in cells:
		var rel := Vector2(p.x + 0.5, p.y + 0.5) - centre
		half_len = maxf(half_len, absf(rel.dot(best_dir)))
		half_wid = maxf(half_wid, absf(rel.dot(side)))
	var hw := maxf(half_wid + 0.2, 1.0)
	var ch := hw - (0.4 if hw > 1.8 else 0.26)
	return {"centre": centre, "dir": best_dir, "side": side, "half_len": half_len + 1.6, "half_wid": hw, "end_half": clampf(ch * 0.62, 0.75, 1.2)}


## The model material, for a structure that is always drawn (a bridge):
## dark where the ground is dark, like the ground.
func _fogged_model_material() -> ShaderMaterial:
	var m := ModelKit.material().duplicate() as ShaderMaterial
	m.set_shader_parameter("use_fog", 1.0)
	m.set_shader_parameter("fog_a", _fog_a)
	m.set_shader_parameter("fog_b", _fog_b)
	m.set_shader_parameter("fog_mix", 1.0)
	m.set_shader_parameter("map_size", Vector2(map.w, map.h))
	_mats.append(m)
	return m


func _build_bridges() -> void:
	for deck in _decks:
		_build_deck(deck)


func _build_deck(deck: Dictionary) -> void:
	var centre: Vector2 = deck["centre"]
	var dir: Vector2 = deck["dir"]
	var half_len: float = deck["half_len"]
	var half_wid: float = deck["half_wid"]
	var across := Vector2(dir.y, -dir.x)
	var mb := MeshBuilder.new()
	var concrete := MeshBuilder.fixed(0.6, 0.59, 0.56)
	var fascia := MeshBuilder.fixed(0.68, 0.67, 0.64)
	var dark := MeshBuilder.fixed(0.3, 0.3, 0.29)
	var paint := MeshBuilder.fixed(0.84, 0.83, 0.76)
	var amber := MeshBuilder.fixed(0.85, 0.62, 0.1)
	var steel := MeshBuilder.fixed(0.6, 0.62, 0.63)
	var length := half_len * 2.0
	var width := half_wid * 2.0
	# Deck slab with a deep edge beam along each side; the girders under
	# it sit back in its shadow.
	mb.mat(0.0, 0.85, MeshBuilder.S_CONCRETE)
	mb.bbox(Vector3(0, DECK_Y - 0.1, 0), Vector3(width + 0.4, 0.18, length), concrete, 0.02)
	for sx: float in [-1.0, 1.0]:
		mb.bbox(Vector3(sx * (half_wid + 0.27), DECK_Y - 0.1, 0), Vector3(0.14, 0.34, length + 0.02), fascia, 0.025)
	for gx: float in [-0.3, 0.0, 0.3]:
		mb.bbox(Vector3(gx * width, DECK_Y - 0.34, 0), Vector3(0.18, 0.3, length - 0.6), dark, 0.02)
	# Abutments stepping down the bank at each end, and wing walls that
	# hold the embankment back on either side of them.
	for sz: float in [-1.0, 1.0]:
		mb.bbox(Vector3(0, DECK_Y - 0.6, sz * (half_len - 0.9)), Vector3(width + 0.7, 1.1, 1.5), concrete, 0.04)
		mb.bbox(Vector3(0, DECK_Y - 0.62, sz * (half_len - 1.72)), Vector3(width + 0.9, 0.9, 0.22), dark, 0.03)
		for sx: float in [-1.0, 1.0]:
			var keep := mb.xf
			mb.xf = Transform3D(Basis(Vector3.UP, -sx * sz * 0.55), Vector3(sx * (half_wid + 0.36), 0, sz * (half_len - 1.6)))
			mb.bbox(Vector3(sx * 0.4, DECK_Y - 0.5, 0), Vector3(0.8, 0.84, 0.14), dark, 0.03, Vector2(0.55, 1.0), Vector3(-sx * 0.18, 0, 0))
			mb.xf = keep
	# Footways along both sides behind a kerb, a galvanised barrier on
	# evenly spaced posts at the outer edge, and lamp posts for scale.
	var sw := 0.4 if half_wid > 1.8 else 0.26
	var ch := half_wid - sw
	var per_side := 2 if ch > 1.6 else 1
	var lw := ch / float(per_side)
	for sx: float in [-1.0, 1.0]:
		mb.mat(0.0, 0.85, MeshBuilder.S_CONCRETE)
		mb.bbox(Vector3(sx * (ch + sw * 0.5), DECK_Y + 0.03, 0), Vector3(sw, 0.07, length), concrete, 0.015)
		mb.bbox(Vector3(sx * (ch + 0.02), DECK_Y + 0.035, 0), Vector3(0.05, 0.08, length), fascia, 0.01)
		mb.mat(0.6, 0.5)
		mb.bbox(Vector3(sx * (half_wid + 0.06), DECK_Y + 0.27, 0), Vector3(0.04, 0.08, length - 0.1), steel, 0.012)
		mb.bbox(Vector3(sx * (half_wid + 0.06), DECK_Y + 0.16, 0), Vector3(0.025, 0.03, length - 0.1), steel, 0.008)
		var pz := -half_len + 0.25
		while pz <= half_len - 0.2:
			mb.bbox(Vector3(sx * (half_wid + 0.08), DECK_Y + 0.17, pz), Vector3(0.045, 0.22, 0.045), steel, 0.01)
			pz += 0.6
		var lz := -half_len + 1.2 + (0.0 if sx > 0.0 else 1.2)
		while lz < half_len - 0.8:
			mb.rod(Vector3(sx * (half_wid - 0.08), DECK_Y + 0.06, lz), Vector3(sx * (half_wid - 0.08), DECK_Y + 0.62, lz), 0.016, steel, 6)
			mb.rod(Vector3(sx * (half_wid - 0.08), DECK_Y + 0.62, lz), Vector3(sx * (half_wid - 0.3), DECK_Y + 0.6, lz), 0.01, steel, 4)
			mb.bbox(Vector3(sx * (half_wid - 0.32), DECK_Y + 0.585, lz), Vector3(0.09, 0.025, 0.05), dark, 0.006)
			lz += 2.4
		mb.mat(0.1, 0.6)
		for sz: float in [-1.0, 1.0]:
			mb.bbox(Vector3(sx * (half_wid + 0.06), DECK_Y + 0.27, sz * (half_len - 0.1)), Vector3(0.06, 0.18, 0.18), amber, 0.01)
	# Piers standing in the river, on wider footings.
	mb.mat(0.0, 0.9, MeshBuilder.S_CONCRETE)
	var piers := maxi(1, int((length - 3.6) / 2.4))
	for k in piers:
		var pz2 := -half_len + 1.8 + (length - 3.6) * (float(k) + 0.5) / float(piers)
		mb.bbox(Vector3(0, -0.56, pz2), Vector3(width * 0.78, 0.9, 0.36), concrete, 0.04, Vector2(0.92, 0.85))
		mb.bbox(Vector3(0, -0.15, pz2), Vector3(width + 0.4, 0.14, 0.5), dark, 0.03)
		mb.bbox(Vector3(0, -0.8, pz2), Vector3(width * 0.88, 0.3, 0.72), dark, 0.05)
	# The road surface: the deck, and a ramp at each end that comes down to
	# the ground, narrows to the width of the road it meets and wears into
	# packed dirt (vertex colour red: 1 asphalt, 0 dirt).
	var sb := SceneryKit.Build.new()
	var up: Array[Vector3] = [Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP]
	var white: Array[Color] = [Color.WHITE, Color.WHITE, Color.WHITE, Color.WHITE]
	var top: Array[Vector3] = [Vector3(-half_wid, DECK_Y, -half_len), Vector3(half_wid, DECK_Y, -half_len), Vector3(half_wid, DECK_Y, half_len), Vector3(-half_wid, DECK_Y, half_len)]
	sb.quad(top, up, white, Rect2())
	var ramp := DECK_RAMP
	var end_w: float = deck["end_half"]
	for sz: float in [-1.0, 1.0]:
		var steps := 6
		var prev_l := Vector3.ZERO
		var prev_r := Vector3.ZERO
		var prev_c := Color.WHITE
		for k in steps + 1:
			var t := float(k) / float(steps)
			var z := sz * (half_len + ramp * t)
			var w := lerpf(ch + 0.04, end_w, smoothstep(0.0, 1.0, t))
			# Level across, never below the ground anywhere under it.
			var gy := maxf(_deck_ground(centre, dir, across, -w, z), maxf(_deck_ground(centre, dir, across, 0.0, z), _deck_ground(centre, dir, across, w, z)))
			var ease := smoothstep(0.0, 1.0, t)
			var l := Vector3(-w, lerpf(DECK_Y, gy + 0.025, ease), z)
			var r := Vector3(w, lerpf(DECK_Y, gy + 0.025, ease), z)
			var c := Color.WHITE
			if k > 0:
				var q: Array[Vector3] = [prev_l, prev_r, r, l]
				var qc: Array[Color] = [prev_c, prev_c, c, c]
				sb.quad(q, up, qc, Rect2())
				mb.mat(0.0, 0.85, MeshBuilder.S_CONCRETE)
				mb.quad(prev_l, l, l - Vector3(0, 0.3, 0), prev_l - Vector3(0, 0.3, 0), dark)
				mb.quad(r, prev_r, prev_r - Vector3(0, 0.3, 0), r - Vector3(0, 0.3, 0), dark)
				if t <= 0.5:
					# The centre line carries on a little way down the ramp.
					mb.mat(0.0, 0.6)
					var my := (prev_l.y + prev_r.y + l.y + r.y) * 0.25
					mb.box(Vector3(0, my + 0.004, (prev_l.z + l.z) * 0.5), Vector3(0.05, 0.006, 0.16), paint)
			prev_l = l
			prev_r = r
			prev_c = c
	# Lines on the deck: a double line down the middle of a four-lane deck
	# with dashed lanes either side, a dashed centre on a two-lane one,
	# edge lines, and dark rubber-sealed expansion joints.
	mb.mat(0.0, 0.6)
	if per_side == 2:
		for sx: float in [-1.0, 1.0]:
			mb.box(Vector3(sx * 0.05, DECK_Y + 0.004, 0), Vector3(0.035, 0.006, length - 0.1), paint)
	var z := -half_len + 0.45
	while z < half_len - 0.4:
		if per_side == 2:
			for sx: float in [-1.0, 1.0]:
				mb.box(Vector3(sx * lw, DECK_Y + 0.004, z), Vector3(0.04, 0.006, 0.36), paint)
		else:
			mb.box(Vector3(0, DECK_Y + 0.004, z), Vector3(0.05, 0.006, 0.4), paint)
		z += 0.85
	for sx: float in [-1.0, 1.0]:
		mb.box(Vector3(sx * (ch - 0.09), DECK_Y + 0.004, 0), Vector3(0.035, 0.006, length - 0.05), paint)
	mb.mat(0.1, 0.7)
	for sz: float in [-1.0, 1.0]:
		mb.box(Vector3(0, DECK_Y + 0.002, sz * (half_len - 1.7)), Vector3(ch * 2.0, 0.006, 0.05), MeshBuilder.fixed(0.12, 0.12, 0.12))
	var mesh := mb.build()
	mesh.surface_set_material(0, _fogged_model_material())
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = Vector3(centre.x, 0.0, centre.y)
	mi.rotation.y = atan2(dir.x, dir.y)
	add_child(mi)
	var road := MeshInstance3D.new()
	road.mesh = sb.commit()
	road.material_override = _paving_material(lw, ch)
	road.position = mi.position
	road.rotation = mi.rotation
	add_child(road)


## Ground height under a point given in a deck's own frame.
func _deck_ground(centre: Vector2, dir: Vector2, across: Vector2, x: float, z: float) -> float:
	var p := centre + dir * z + across * x
	return ground_y(p.x, p.y)


func _paving_material(lane: float, carriage: float) -> ShaderMaterial:
	var m := _material("res://view/shaders/prop.gdshader")
	var tex: Texture2D = load("res://assets/surface/asphalt_02_pack.webp")
	var img := tex.get_image()
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	if not _high:
		img.resize(512, 512, Image.INTERPOLATE_LANCZOS)
	img.generate_mipmaps()
	m.set_shader_parameter("paving_tex", ImageTexture.create_from_image(img))
	m.set_shader_parameter("paving", 1.0)
	# A building standing on the deck must not take the road away with it.
	m.set_shader_parameter("clear_tex", null)
	m.set_shader_parameter("lift_tex", null)
	m.set_shader_parameter("lane", lane)
	m.set_shader_parameter("carriage", carriage)
	return m


## Low mist lying on the river, for the renderer that has volumetric fog.
func _build_mist() -> void:
	var fnl := FastNoiseLite.new()
	fnl.frequency = 0.05
	var tex := NoiseTexture3D.new()
	tex.width = 32
	tex.height = 32
	tex.depth = 32
	tex.seamless = true
	tex.noise = fnl
	var mat := FogMaterial.new()
	mat.density = 0.22
	mat.albedo = Color(0.82, 0.86, 0.9)
	mat.density_texture = tex
	mat.edge_fade = 0.5
	mat.height_falloff = 2.0
	var k := 0
	for cy in range(0, map.h, 5):
		for cx in range(0, map.w, 5):
			if map.terrain[cy * map.w + cx] != Tables.T_WATER:
				continue
			k += 1
			if k % 2 == 0:
				continue
			var v := FogVolume.new()
			v.shape = RenderingServer.FOG_VOLUME_SHAPE_ELLIPSOID
			v.size = Vector3(11, 1.6, 11)
			v.material = mat
			v.position = Vector3(cx + 0.5, 0.25, cy + 0.5)
			add_child(v)


# --- Fog of war --------------------------------------------------------------

## Feed the team's vision grid; the shaders blend to it over a moment.
func set_fog(vis: PackedByteArray) -> void:
	_fog_a.update(Image.create_from_data(map.w, map.h, false, Image.FORMAT_L8, _fog_bytes))
	var n := vis.size()
	for i in n:
		var v := vis[i]
		_fog_bytes[i] = 255 if v & 2 != 0 else (105 if v != 0 else 0)
	_fog_b.update(Image.create_from_data(map.w, map.h, false, Image.FORMAT_L8, _fog_bytes))
	_fog_mix = 0.0


func clear_fog() -> void:
	_fog_bytes.fill(255)
	var img := Image.create_from_data(map.w, map.h, false, Image.FORMAT_L8, _fog_bytes)
	_fog_a.update(img)
	_fog_b.update(img)
	_fog_mix = 1.0


func _process(dt: float) -> void:
	_clear_wait -= dt
	if _clear_wait <= 0.0:
		_clear_wait = 0.15
		_clear_under_buildings()
	if _fog_mix < 1.0:
		_fog_mix = minf(1.0, _fog_mix + dt * 3.4)
	# Only while the fog is fading: setting a parameter re-uploads every
	# material, which a phone paid for every frame.
	if _fog_mix != _fog_mix_set:
		_fog_mix_set = _fog_mix
		for m in _mats:
			m.set_shader_parameter("fog_mix", _fog_mix)
