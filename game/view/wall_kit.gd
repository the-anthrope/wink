class_name WallKit
extends RefCounted
## Walls that join up. A wall cell is drawn as a run of precast blast-wall
## panel from its middle out to each neighbour it connects to; two
## neighbours' runs meet exactly at the shared cell edge, so a line of
## walls reads as one continuous wall. Posts stand only at ends, corners
## and junctions. One mesh is built per pattern of neighbours and kept.
##
## The pattern is an 8-bit mask in the simulation's direction order
## (World.dir_of): bit 0 = +x, 1 = +x+y, 2 = +y, 3 = -x+y, 4 = -x, 5 = -x-y,
## 6 = -y, 7 = +x-y, where simulation y is world z. Bit 8 marks the pier
## where two diagonal lines cross; ARMOUR (bit 9) is not a neighbour but
## the side's Composite Walls research, which bolts a dark armour plate on
## both faces of every precast section.
##
## Walls are set on the ground at heights rounded to STEP (see level()), so
## a run on gentle ground is perfectly level and a run up a slope climbs in
## clean steps; the footing reaches DEEP below to meet the ground anywhere.

const DIRS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1), Vector2i(-1, 1), Vector2i(-1, 0), Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1)]
const HEIGHT := 0.6
const THICK := 0.13
const FOOT := 0.34
const STEP := 0.12
const DEEP := 0.34
const ARMOUR := 512
## The armour plate: its middle height and height, the bare concrete left
## between the plates of neighbouring sections, and how far it stands off
## each face.
const PLATE_Y := 0.28
const PLATE_H := 0.24
const PLATE_GAP := 0.1
const PLATE_PROUD := 0.024

static var _meshes: Dictionary = {}


## The dictionary ModelKit.building() hands out for a wall. Its hull is the
## free-standing piece; the view swaps in the joined-up mesh (see mesh()).
static func model() -> Dictionary:
	return {"hull": mesh(0), "turret": null, "pivot": Vector3.ZERO, "muzzle": Vector3.ZERO, "height": HEIGHT + 0.12}


## The height a wall section stands at, for ground at height y: rounded so
## neighbours on gentle ground agree exactly.
static func level(y: float) -> float:
	return round(y / STEP) * STEP


## Which neighbours a wall at (x, y) joins: walls of its own side in any of
## the eight directions, and its side's other buildings straight ahead. A
## diagonal is dropped when a straight neighbour beside it already closes
## the corner, so filled corners do not sprout extra panels.
## is_wall(x, y) and is_friend(x, y) answer for a cell.
static func mask_for(x: int, y: int, is_wall: Callable, is_friend: Callable) -> int:
	var m := 0
	for d in 8:
		var nx := x + DIRS[d].x
		var ny := y + DIRS[d].y
		if is_wall.call(nx, ny) or (d % 2 == 0 and is_friend.call(nx, ny)):
			m |= 1 << d
	var straight := 0
	for d: int in [0, 2, 4, 6]:
		if m & (1 << d) != 0:
			straight += 1
	for d: int in [1, 3, 5, 7]:
		if m & (1 << d) == 0:
			continue
		var a := (d + 7) % 8
		var b := (d + 1) % 8
		var has_a := m & (1 << a) != 0
		var has_b := m & (1 << b) != 0
		if has_a and has_b and straight == 2:
			# Two diagonal lines crossing fill a 2 x 2 block. Each of its
			# cells runs to the shared corner instead of round the block, so
			# the lines cross in one point.
			m &= ~(1 << a)
			m &= ~(1 << b)
			if d == 1:
				m |= 256  # This cell carries the pier where the lines cross.
		elif has_a or has_b:
			m &= ~(1 << d)
	return m


## Whether the mesh for a mask is built already (building one takes about
## a millisecond, so the view spreads new ones over several frames).
static func has_mesh(mask: int) -> bool:
	return _meshes.has(mask)


static func mesh(mask: int) -> ArrayMesh:
	if _meshes.has(mask):
		return _meshes[mask]
	var mb := MeshBuilder.new()
	var armour := mask & ARMOUR != 0
	var dirs: Array[int] = []
	for d in 8:
		if mask & (1 << d) != 0:
			dirs.append(d)
	if mask & 256 != 0:
		_post(mb, Vector2(0.5, 0.5), 0.2)
	if dirs.is_empty():
		# On its own: one free-standing panel across the cell, posts at both ends.
		_run(mb, Vector2(-1, 0), 0.4, false, 0, armour)
		_run(mb, Vector2(1, 0), 0.4, false, 1, armour)
		_post(mb, Vector2(-0.4, 0.0), 0.18)
		_post(mb, Vector2(0.4, 0.0), 0.18)
	else:
		for k in dirs.size():
			var d := dirs[k]
			var dir := Vector2(DIRS[d])
			_run(mb, dir.normalized(), dir.length() * 0.5, true, d, armour)
		# A run straight through the cell needs no post: the panels just carry
		# on. A gentle bend (135 degrees) gets a slim one; ends, corners and
		# junctions a full one.
		var straight := dirs.size() == 2 and (dirs[1] - dirs[0]) == 4
		var bend := dirs.size() == 2 and ((dirs[1] - dirs[0]) == 3 or (dirs[1] - dirs[0]) == 5)
		if not straight:
			_post(mb, Vector2.ZERO, 0.17 if bend else (0.2 if dirs.size() == 1 else 0.24))
	var m := mb.build()
	m.surface_set_material(0, ModelKit.material())
	_meshes[mask] = m
	return m


## One run of wall from the middle of the cell outward along dir, length
## long. Built along +Z and turned into place. key varies the panels' tone;
## armour adds the Composite Walls plate.
static func _run(mb: MeshBuilder, dir: Vector2, length: float, to_edge: bool, key: int, armour: bool = false) -> void:
	mb.xf = Transform3D(Basis(Vector3.UP, atan2(dir.x, dir.y)), Vector3.ZERO)
	var mid := length * 0.5
	var tone := 0.585 + 0.025 * sin(float(key) * 2.7)
	var conc := MeshBuilder.fixed(tone, tone - 0.012, tone - 0.04)
	var dark := MeshBuilder.fixed(0.42, 0.41, 0.39)
	var joint := MeshBuilder.fixed(0.2, 0.2, 0.19)
	# Trodden earth along the foot, then a footing that runs down into the
	# ground so a wall on uneven ground never floats.
	mb.mat(0.0, 1.0)
	mb.box(Vector3(0, 0.004, mid), Vector3(FOOT + 0.16, 0.008, length), MeshBuilder.fixed(0.19, 0.16, 0.12))
	mb.mat(0.0, 0.92, MeshBuilder.S_CONCRETE)
	mb.bbox(Vector3(0, (0.08 - DEEP) * 0.5, mid), Vector3(FOOT, 0.08 + DEEP, length), dark, 0.015)
	# The panel: thick at the foot, tapering to the top.
	var body := HEIGHT - 0.08
	mb.bbox(Vector3(0, 0.08 + body * 0.5, mid), Vector3(THICK, body, length), conc, 0.012, Vector2(0.72, 1.0))
	# A cast rib along the top edge, and a recessed band below it on both
	# faces carrying the painted unit stripe, unbroken along the run.
	mb.bbox(Vector3(0, HEIGHT + 0.02, mid), Vector3(THICK * 0.9, 0.04, length), dark, 0.01)
	var face := THICK * 0.72 * 0.5
	for sgn: float in [-1.0, 1.0]:
		var x := sgn * (face + 0.004)
		mb.mat(0.0, 0.9, MeshBuilder.S_CONCRETE)
		mb.box(Vector3(x, HEIGHT - 0.045, mid), Vector3(0.006, 0.012, length), joint)
		mb.mat(0.15, 0.7)
		mb.box(Vector3(x + sgn * 0.001, HEIGHT - 0.085, mid), Vector3(0.006, 0.05, length), MeshBuilder.team(0.7))
		mb.mat(0.0, 0.9, MeshBuilder.S_CONCRETE)
		mb.box(Vector3(x, HEIGHT - 0.125, mid), Vector3(0.006, 0.012, length), joint)
	# Recessed joints between precast sections, every half cell.
	var sections := maxi(1, int(round(length / 0.5)))
	for k in sections + 1:
		var z := length * float(k) / float(sections)
		if k == 0 or (k == sections and to_edge):
			continue
		mb.box(Vector3(0, 0.08 + body * 0.5, z), Vector3(THICK * 0.95 + 0.012, body - 0.02, 0.016), joint)
	# Lifting slots on top of each section.
	for k in sections:
		var z := length * (float(k) + 0.5) / float(sections)
		mb.box(Vector3(0, HEIGHT + 0.041, z), Vector3(0.05, 0.004, 0.03), joint)
	# Wire on top: thin stakes with two strands, clean at any distance.
	mb.mat(0.8, 0.35, MeshBuilder.S_PAINT)
	var steel := MeshBuilder.fixed(0.36, 0.37, 0.38)
	for k in sections:
		var z := length * (float(k) + 0.5) / float(sections)
		mb.rod(Vector3(0, HEIGHT + 0.04, z), Vector3(0, HEIGHT + 0.12, z), 0.008, steel, 4)
	mb.rod(Vector3(0, HEIGHT + 0.115, 0.0), Vector3(0, HEIGHT + 0.115, length), 0.007, steel, 4)
	if armour:
		_plate(mb, length)
	mb.xf = Transform3D.IDENTITY


## The Composite Walls plate: one dark, near-black armour panel bolted over
## the middle of the run's precast section, on both faces, below the unit
## stripe. Each section has its own, with bare concrete between, so a run
## reads as a wall carrying plates, not a wall painted black. Built as one
## slab through the wall that follows the taper of the faces and stands
## proud of them.
static func _plate(mb: MeshBuilder, length: float) -> void:
	var span := length - PLATE_GAP
	var z := length * 0.5
	var y0 := PLATE_Y - PLATE_H * 0.5
	var y1 := PLATE_Y + PLATE_H * 0.5
	var taper := (THICK - THICK * 0.72) * 0.5 / (HEIGHT - 0.08)
	var hw0 := THICK * 0.5 - taper * (y0 - 0.08) + PLATE_PROUD
	var hw1 := THICK * 0.5 - taper * (y1 - 0.08) + PLATE_PROUD
	mb.mat(0.35, 0.5, MeshBuilder.S_PANEL)
	mb.bbox(Vector3(0, PLATE_Y, z), Vector3(hw0 * 2.0, PLATE_H, span), MeshBuilder.fixed(0.085, 0.09, 0.098), 0.008, Vector2(hw1 / hw0, 1.0))
	# Bolt heads in the corners, catching a little light up close.
	mb.mat(0.7, 0.4)
	var bolt := MeshBuilder.fixed(0.3, 0.3, 0.29)
	for sy: float in [-1.0, 1.0]:
		var by := PLATE_Y + sy * (PLATE_H * 0.5 - 0.035)
		var bx := lerpf(hw0, hw1, (by - y0) / PLATE_H) + 0.002
		for sz: float in [-1.0, 1.0]:
			mb.box(Vector3(0, by, z + sz * (span * 0.5 - 0.035)), Vector3(bx * 2.0, 0.016, 0.016), bolt)


## A cast post where runs meet: base block, shaft, cap, and the unit
## stripe carried round it.
static func _post(mb: MeshBuilder, at: Vector2, w: float) -> void:
	mb.xf = Transform3D.IDENTITY
	var p := Vector3(at.x, 0.0, at.y)
	mb.mat(0.0, 0.92, MeshBuilder.S_CONCRETE)
	mb.bbox(p + Vector3(0, (0.1 - DEEP) * 0.5, 0), Vector3(w + 0.1, 0.1 + DEEP, w + 0.1), MeshBuilder.fixed(0.42, 0.41, 0.39), 0.02)
	mb.bbox(p + Vector3(0, 0.1 + (HEIGHT - 0.02) * 0.5, 0), Vector3(w, HEIGHT - 0.02, w), MeshBuilder.fixed(0.62, 0.605, 0.57), 0.018)
	# A low cap that carries on the wall's coping rather than a hat.
	mb.bbox(p + Vector3(0, HEIGHT + 0.095, 0), Vector3(w + 0.012, 0.03, w + 0.012), MeshBuilder.fixed(0.44, 0.43, 0.4), 0.012, Vector2(0.8, 0.8))
	mb.mat(0.15, 0.7)
	mb.box(p + Vector3(0, HEIGHT - 0.085, 0), Vector3(w + 0.008, 0.05, w + 0.008), MeshBuilder.team(0.7))
