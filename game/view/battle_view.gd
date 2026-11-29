class_name BattleView
extends Node3D
## Draws a World. Reads the simulation, never changes it. Every motion here
## is driven by simulation state plus the fraction of the current tick.

signal sim_event(ev: Array)

const DIRV: Array[Vector2] = [Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), Vector2(-1, 1), Vector2(-1, 0), Vector2(-1, -1), Vector2(0, -1), Vector2(1, -1)]
const MARK_N := 900
const BAR_N := 220
## How far a soldier stands from the middle of its cell, along each axis, in
## the 2 x 2 block four soldiers share.
const SLOT_STEP := 0.24
## New wall shapes built per frame at most for walls that change shape.
## Composite Walls changes every wall at once; this spreads the work
## instead of stalling one frame.
const WALL_BUILDS := 4

class UnitView:
	var root: Node3D
	var hull: MeshInstance3D
	var turret: MeshInstance3D
	var figs: Array[MeshInstance3D] = []
	var model: Dictionary
	var gen: int
	var cls: int
	var kind: int
	var yaw: float
	var tyaw: float
	var recoil: float = 0.0
	var pitch: float = 0.0
	var pitch_v: float = 0.0
	var walk: float = 0.0
	var amp: float = 0.0
	var flash: float = 0.0
	var dust_t: float = 0.0
	var was_moving: bool = false
	var shown: int = -1
	var fire_i: int = 0
	var anim: SoldierKit.Anim
	var last: Vector2

class BldView:
	var root: Node3D
	var hull: MeshInstance3D
	var turret: MeshInstance3D
	var spin: MeshInstance3D
	var model: Dictionary
	var gen: int
	var type: int
	var tyaw: float = 0.0
	var recoil: float = 0.0
	var flash: float = 0.0
	var fx_t: float = 0.0
	var top: float = -1.0
	var dim: float = -1.0
	var frame: float = -1.0
	var mask: int = -1  ## For walls: which neighbours it joins (see WallKit).

var world: World
var terrain: TerrainView
var fx: Fx
var sfx: Sfx
var player_side: int = 0
var spectator: bool = false
var sel_units: PackedInt32Array = []
var sel_bld: int = -1
var ghost_type: int = -1
var ghost_cell: Vector2i
var ghost_ok: bool = false
var ghost_cells: Array[Vector2i] = []  ## A wall line being drawn, when placing walls.
var ghost_cost: int = 0

var _team: int = 0
var _uv: Array[UnitView] = []
var _bv: Array[BldView] = []
var _uv_hi: int = 0   ## One past the highest unit slot with a view.
var _bv_hi: int = 0   ## One past the highest building slot with a view.
var _frame: int = 0
var _dying: Array[Dictionary] = []
var _marks: MultiMesh
var _bars: MultiMesh
var _pulses: Array[Dictionary] = []
var _ghost: Node3D
var _ghost_mesh: MeshInstance3D
var _ghost_mat: StandardMaterial3D
var _ghost_walls: Array[MeshInstance3D] = []
var _outline: MeshInstance3D
var ghost_ignore: int = -1  ## A building being moved: its own cells count as free.
var _outline_key: String = ""
var _area_key: String = ""
var _area_cells: Dictionary = {}
var _flag: MeshInstance3D
var _rng := RandomNumberGenerator.new()
var _fog_tick: int = -1
var _time: float = 0.0
var _res_walls: int = -1  ## Composite Walls: a side that has it shows armour plates on its walls.
var _wall_builds: int = 0  ## New wall meshes built this frame (see WALL_BUILDS).


func setup(wd: World, side: int, watch_only: bool) -> void:
	world = wd
	player_side = side
	spectator = watch_only
	_team = wd.s_team[side]
	_res_walls = Tables.res("walls")
	_uv.resize(World.MAX_UNITS)
	_bv.resize(World.MAX_BLDS)
	terrain = TerrainView.new()
	add_child(terrain)
	terrain.setup(wd.map)
	fx = Fx.new()
	add_child(fx)
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE
	_marks = _marker_mesh(MARK_N, plane, 0.0)
	_bars = _marker_mesh(BAR_N, plane, 1.0)
	_ghost = Node3D.new()
	_ghost.visible = false
	add_child(_ghost)
	_ghost_mesh = MeshInstance3D.new()
	_ghost_mat = StandardMaterial3D.new()
	_ghost_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	# Lit, so the shape of what will stand there reads, with a glow so it
	# still stands out from the ground.
	_ghost_mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	_ghost_mat.emission_enabled = true
	_ghost_mat.emission = Color(0.12, 0.45, 0.18)
	_ghost_mat.roughness = 0.5
	_ghost_mat.albedo_color = Color(0.3, 1.0, 0.4, 0.45)
	_ghost_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
	_ghost_mesh.material_override = _ghost_mat
	_ghost_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ghost.add_child(_ghost_mesh)
	_outline = MeshInstance3D.new()
	var om := ShaderMaterial.new()
	om.shader = load("res://view/shaders/outline.gdshader")
	om.render_priority = 1
	_outline.material_override = om
	_outline.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_outline)
	_flag = MeshInstance3D.new()
	_flag.mesh = ModelKit.prop("flag")
	_flag.visible = false
	add_child(_flag)
	if spectator:
		terrain.clear_fog()


func _marker_mesh(count: int, mesh: Mesh, billboard: float) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = count
	mm.visible_instance_count = 0
	var mat := ShaderMaterial.new()
	mat.shader = load("res://view/shaders/marker.gdshader")
	mat.set_shader_parameter("billboard", billboard)
	mat.render_priority = 4 if billboard > 0.5 else 0
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.custom_aabb = AABB(Vector3(-40, -10, -40), Vector3(200, 60, 200))
	add_child(mmi)
	return mm


func cell_pos(x: int, y: int, lift: float = 0.0) -> Vector3:
	return Vector3(x + 0.5, terrain.ground_y(x + 0.5, y + 0.5) + lift, y + 0.5)


func cell_visible(x: int, y: int) -> bool:
	return spectator or world.vis[_team][y * world.w + x] & World.VIS_NOW != 0


func unit_visible(i: int) -> bool:
	return spectator or world.s_team[world.u_side[i]] == _team or world.unit_seen(_team, i)


func bld_visible(b: int) -> bool:
	return spectator or world.s_team[world.b_side[b]] == _team or world.bld_seen(_team, b)


func unit_pos(i: int) -> Vector3:
	var v := _uv[i]
	if v != null:
		return v.root.position
	return cell_pos(world.u_x[i], world.u_y[i])


func bld_centre(b: int) -> Vector3:
	var half := float(world.bc_size[world.b_type[b]]) * 0.5
	var x := world.b_x[b] + half
	var z := world.b_y[b] + half
	return Vector3(x, terrain.ground_y(x, z), z)


func pulse(pos: Vector3, color: Color, size: float = 1.6) -> void:
	_pulses.append({"pos": pos, "color": color, "t": 0.0, "size": size})


# --- Events ------------------------------------------------------------------

## Call right after every world.step().
func consume_events() -> void:
	for ev: Array in world.events:
		match int(ev[0]):
			World.EV_FIRE: _on_fire(ev)
			World.EV_IMPACT: _on_impact(ev)
			World.EV_HIT:
				var ref: int = ev[1]
				if ref >= World.BLD_REF:
					if _bv[ref - World.BLD_REF] != null:
						_bv[ref - World.BLD_REF].flash = 1.0
				elif _uv[ref] != null:
					_uv[ref].flash = 1.0
			World.EV_UNIT_DIED: _on_unit_died(ev)
			World.EV_BLD_DIED: _on_bld_died(ev)
			World.EV_PLACED:
				var b: int = ev[1]
				if bld_visible(b):
					var c := bld_centre(b)
					for k in 6:
						fx.dust(c + Vector3(_rng.randf_range(-1, 1), 0.1, _rng.randf_range(-1, 1)), 1.5)
					_play("place", c)
			World.EV_BUILT:
				var b: int = ev[1]
				if bld_visible(b):
					pulse(bld_centre(b), Color(1, 1, 1, 0.9), float(world.bc_size[int(ev[2])]) * 2.0)
		sim_event.emit(ev)


func _play(sound: String, pos: Vector3, volume: float = 0.0) -> void:
	if sfx != null:
		sfx.play_at(sound, pos, fx.focus, volume)


func _muzzle_of(src: int, sx: int, sy: int) -> Vector3:
	if src >= World.BLD_REF:
		var bv := _bv[src - World.BLD_REF]
		if bv != null and bv.turret != null:
			bv.recoil = 1.0
			return bv.turret.global_transform * (bv.model["muzzle"] as Vector3)
	elif src >= 0 and _uv[src] != null:
		var v := _uv[src]
		v.recoil = 1.0
		if v.turret != null:
			return v.turret.global_transform * (v.model["muzzle"] as Vector3)
		if not v.figs.is_empty():
			return v.figs[0].global_transform * v.anim.fire()
	return cell_pos(sx, sy, 0.3)


func _on_fire(ev: Array) -> void:
	var wid: int = ev[2]
	var sx: int = ev[3]
	var sy: int = ev[4]
	var tx: int = ev[5]
	var ty: int = ev[6]
	if not (cell_visible(sx, sy) or cell_visible(tx, ty)):
		return
	var dur := float(ev[7]) * 0.1
	var from := _muzzle_of(ev[1], sx, sy)
	var to := cell_pos(tx, ty, 0.2) + Vector3(_rng.randf_range(-0.2, 0.2), 0, _rng.randf_range(-0.2, 0.2))
	var dir := (to - from).normalized()
	var src: int = ev[1]
	# Rounds are thin hot streaks, a fixed length in the world, brightest at
	# the head; the heavier the round, the wider and longer its streak.
	match wid:
		Tables.W_RIFLE:
			fx.muzzle(from, dir, 0.35)
			# Only some rounds are tracers.
			if _rng.randf() < 0.55:
				fx.tracer(from, to, dur, Color(1.0, 0.68, 0.32, 0.75), 0.022, 0.2)
			_play("rifle", from)
		Tables.W_LONG_RIFLE:
			fx.muzzle(from, dir, 0.5)
			fx.tracer(from, to, dur, Color(1.0, 0.82, 0.6, 0.85), 0.024, 0.34)
			_play("sniper", from)
		Tables.W_MG, Tables.W_BUNKER_MG:
			fx.muzzle(from, dir, 0.45)
			for k in 2:
				fx.tracer(from, to + Vector3(_rng.randf_range(-0.25, 0.25), 0, _rng.randf_range(-0.25, 0.25)), dur, Color(1.0, 0.58, 0.26, 0.9), 0.026, 0.24, 0.1 * k)
			_play("bunker" if wid == Tables.W_BUNKER_MG else "mg", from)
		Tables.W_AUTOCANNON:
			fx.muzzle(from, dir, 0.7)
			fx.tracer(from, to, dur, Color(1.0, 0.5, 0.2, 1.0), 0.036, 0.3)
			fx.tracer(from, to + Vector3(_rng.randf_range(-0.12, 0.12), 0, _rng.randf_range(-0.12, 0.12)), dur, Color(1.0, 0.5, 0.2, 1.0), 0.036, 0.3, 0.18)
			_play("autocannon", from)
		Tables.W_CANNON, Tables.W_AT_GUN:
			fx.muzzle(from, dir, 1.4)
			fx.tracer(from, to, dur, Color(1.0, 0.62, 0.3, 1.0), 0.05, 0.32)
			fx.add_shake(from, 0.12)
			if src >= 0 and src < World.BLD_REF and _uv[src] != null:
				_uv[src].pitch_v -= 1.6
			_play("atgun" if wid == Tables.W_AT_GUN else "cannon", from)
		Tables.W_ROCKETS:
			# Launch: a flare at the tube and a backblast of dust and smoke.
			var up := (dir + Vector3.UP).normalized()
			fx.flash(from, up, 0.08, 2.0, 0.08, Color(1.0, 0.9, 0.7, 1.0))
			for k in 4:
				fx.puff(from - up * 0.2, -up * _rng.randf_range(1.0, 2.0) + Vector3(_rng.randf_range(-0.6, 0.6), 0.1, _rng.randf_range(-0.6, 0.6)), 0.08, 0.45, _rng.randf_range(1.0, 1.6),
					Color(0.74, 0.71, 0.66, 0.38), 0.15, 2.5)
			fx.shot("rocket", from, to, dur, maxf(1.2, from.distance_to(to) * 0.28), true)
			_play("rocket", from)
		Tables.W_LAUNCHER:
			fx.muzzle(from, dir, 0.6)
			for k in 3:
				fx.puff(from - dir * 0.2, -dir * _rng.randf_range(0.8, 1.6) + Vector3(_rng.randf_range(-0.3, 0.3), 0.15, _rng.randf_range(-0.3, 0.3)), 0.05, 0.3, 0.9,
					Color(0.76, 0.73, 0.68, 0.38), 0.15, 2.5)
			fx.shot("rocket", from, to, dur, 0.25, true)
			_play("launcher", from)


func _on_impact(ev: Array) -> void:
	var wid: int = ev[1]
	var x: int = ev[2]
	var y: int = ev[3]
	if not cell_visible(x, y):
		return
	var pos := cell_pos(x, y, 0.0)
	var c := y * world.w + x
	var ground: int = world.terrain[c]
	var o := world.occ_unit[c] - 1
	var armour := o >= 0 and world.uc_kind[world.u_cls[o]] == Tables.KIND_VEH
	var wall := not armour and world.occ_bld[c] > 0
	# A hit on armour sparks on the hull, a hit on a building chips it, and
	# anything else digs into whatever ground is there.
	var hull := (unit_pos(o) if armour else pos) + Vector3(_rng.randf_range(-0.18, 0.18), 0.26, _rng.randf_range(-0.18, 0.18))
	var jx := pos.x + _rng.randf_range(-0.35, 0.35)
	var jz := pos.z + _rng.randf_range(-0.35, 0.35)
	var spot := Vector3(jx, terrain.ground_y(jx, jz) + 0.02, jz)
	match world.wp_proj[wid]:
		Tables.P_BULLET:
			if armour:
				fx.hit_small(hull, ground, 1)
			elif wall:
				fx.hit_small(pos + Vector3(_rng.randf_range(-0.3, 0.3), _rng.randf_range(0.2, 0.5), _rng.randf_range(-0.3, 0.3)), ground, 2)
			else:
				fx.hit_small(spot, ground, 0)
			# Autocannon rounds carry a small charge: they pop where they land.
			if wid == Tables.W_AUTOCANNON:
				_play("hit_shell", pos)
			else:
				_play("hit_metal" if armour else ("hit_wall" if wall else "hit_dirt"), pos)
		Tables.P_SHELL, Tables.P_MISSILE:
			if armour:
				fx.armour_burst(hull, 0.9)
			elif wall:
				fx.armour_burst(pos + Vector3(_rng.randf_range(-0.25, 0.25), 0.4, _rng.randf_range(-0.25, 0.25)), 1.0, true)
			else:
				fx.ground_burst(pos, 0.7, ground)
			_play("boom_small" + _material(armour, wall), pos)
		Tables.P_ROCKET:
			fx.ground_burst(pos, 0.95, ground)
			_play("boom" + _material(armour, wall), pos)


## Which version of a burst: the blast is the same, what it threw differs:
## steel on armour (_m), masonry on a building (_w), earth otherwise. Each
## version has its own close and far takes, so the material carries as far
## as the blast does (round-5 and round-6 reviews).
static func _material(armour: bool, wall: bool) -> String:
	return "_m" if armour else ("_w" if wall else "")


func _on_unit_died(ev: Array) -> void:
	var i: int = ev[1]
	var v := _uv[i]
	_uv[i] = null
	if v == null:
		return
	var pos := v.root.position
	if not v.root.visible:
		v.root.queue_free()
		return
	if v.kind == Tables.KIND_VEH:
		# The vehicle brews up: a short flash and a rolling fireball, plates
		# thrown out, the turret blown off on a jet of flame as often as not,
		# ammunition cooking off for a few seconds, then a burning hulk
		# under a column of smoke that thins to a wisp. The burnt-out wreck
		# lies on the field exactly as long as it blocks its cell to other
		# vehicles (Tables.WRECK_TICKS), darkening and settling, then
		# crumbles away over its last seconds, gone as the cell reopens.
		var ground: int = world.terrain[clampi(int(pos.z), 0, world.h - 1) * world.w + clampi(int(pos.x), 0, world.w - 1)]
		var gy := terrain.ground_y(pos.x, pos.z)
		var wreck_s := float(Tables.WRECK_TICKS) / 10.0
		fx.vehicle_blast(pos, 1.0, ground, gy, wreck_s)
		var yaw := v.root.rotation.y
		var fwd := Vector3(sin(yaw), 0.0, cos(yaw))
		var spots: Array = [-fwd * 0.26 + Vector3.UP * 0.26, Vector3.UP * 0.34, -fwd * 0.1 + Vector3.UP * 0.3]
		fx.burn(pos, wreck_s * 0.4, 0.62, true, wreck_s * 0.85, spots)
		_play("boom_veh", pos)
		for part: MeshInstance3D in [v.hull, v.turret]:
			if part != null:
				Fx.make_wreck(part)
				part.set_instance_shader_parameter("heat", 0.8)
				# Soot gathers round the engine deck and the turret ring.
				part.set_instance_shader_parameter("burn_at", Vector3(0.0, 0.26, -0.24) if part == v.hull else Vector3(0.0, 0.05, -0.05))
		# Hatches and deck plates blown loose come down on the hull.
		var deck := pos.y + (float((v.model["pivot"] as Vector3).y) if v.turret != null else 0.24)
		for k in 2:
			var gp := _rng.randf_range(0.06, 0.12)
			fx.debris(pos + Vector3(_rng.randf_range(-0.15, 0.15), 0.7, _rng.randf_range(-0.2, 0.2)), Vector3(_rng.randf_range(-0.3, 0.3), 1.5, _rng.randf_range(-0.3, 0.3)),
				Vector3(_rng.randf_range(0.08, 0.14), 0.015, _rng.randf_range(0.06, 0.1)), Color(gp, gp, gp * 0.95), wreck_s, deck, 0.0, 6.0, 0.0, 0.5)
		var d := {"kind": "veh", "root": v.root, "t": 0.0, "life": wreck_s, "figs": [], "hull": v.hull, "turret": null,
			"flying": false, "tv": Vector3.ZERO, "spin": Vector3.ZERO, "cook": _rng.randf_range(0.45, 0.9), "cooks": _rng.randi_range(2, 4),
			"jolt": Vector3(_rng.randf_range(-0.12, 0.12), 0.0, _rng.randf_range(-0.12, 0.12)), "pitch": v.root.rotation.x, "roll": v.root.rotation.z,
			"y": pos.y, "gy": gy}
		if v.turret != null:
			d["turret"] = v.turret
			if _rng.randf() < 0.3:
				d["flying"] = true
				d["tv"] = Vector3(_rng.randf_range(-0.9, 0.9), _rng.randf_range(2.6, 4.2), _rng.randf_range(-0.9, 0.9))
				d["spin"] = Vector3(_rng.randf_range(-7.0, 7.0), _rng.randf_range(-4.0, 4.0), _rng.randf_range(-7.0, 7.0))
				# The open turret ring is left black and scorched.
				fx.scorch(pos + Vector3.UP * ((v.model["pivot"] as Vector3).y + 0.035), 0.4, Color(0.03, 0.025, 0.02), float(d["life"]), 1.0)
				# A jet of flame out of the turret ring as it goes.
				for k in 4:
					fx.fireball(pos + Vector3.UP * 0.32, Vector3(_rng.randf_range(-0.3, 0.3), _rng.randf_range(2.5, 4.5), _rng.randf_range(-0.3, 0.3)),
						0.14, 0.32, _rng.randf_range(0.4, 0.6), 1.0, Color(0.2, 0.19, 0.18, 1.0), 0.02 * float(k), -2.0)
			else:
				v.turret.rotation = Vector3(_rng.randf_range(-0.25, 0.1), v.turret.rotation.y + _rng.randf_range(-1.0, 1.0), _rng.randf_range(-0.2, 0.2))
				v.turret.position += Vector3(_rng.randf_range(-0.06, 0.06), 0.02, _rng.randf_range(-0.06, 0.06))
		_dying.append(d)
	else:
		# A soldier is hit and goes down one of four ways, lies where he
		# fell, darkens, and the ground takes him.
		for f in v.figs:
			f.set_instance_shader_parameter("flash", 0.0)
			var mode := _rng.randi_range(0, 3)
			v.anim.die(mode)
			var land: float = [0.62, 0.82, 0.68, 0.95][mode]
			_dying.append({"kind": "inf", "root": v.root, "t": 0.0, "life": float(Tables.BODY_SECONDS) + _rng.randf_range(-1.5, 1.5), "figs": [], "fig": f, "anim": v.anim,
				"land": land, "down": false, "owner": true})


func _on_bld_died(ev: Array) -> void:
	var b: int = ev[1]
	var v := _bv[b]
	_bv[b] = null
	if v == null:
		return
	var size := float(world.bc_size[int(ev[2])])
	var c := v.root.position
	if not v.root.visible:
		v.root.queue_free()
		return
	if ev.size() > 6 and bool(ev[6]):
		# Sold, moved or built over: packed away, not blown up.
		for k in 4:
			fx.dust(c + Vector3(_rng.randf_range(-0.5, 0.5) * size, 0.1, _rng.randf_range(-0.5, 0.5) * size), 1.0 + size * 0.3)
		v.root.queue_free()
		return
	var ruin := world.ruin_at(int(ev[3]), int(ev[4]), int(ev[5]))
	# The building does not vanish. Charges go off across it; it breaks
	# into sections that fail one after another: in each the walls give
	# way at a ragged break low down, and the roof above comes down onto
	# the stumps, tilting as it lands, crushing the walls between into the
	# rubble with lumps and dust thrown out along the crush line. What is
	# left is the stumps of its own walls with its roof slabs lying broken
	# across them over a low bed of rubble, burning, then smouldering,
	# until the ruin fades away.
	var height: float = v.model["height"]
	fx.structure_blast(c + Vector3(_rng.randf_range(-size, size) * 0.25, height * 0.5, _rng.randf_range(-size, size) * 0.25), 0.8 + size * 0.2, c.y)
	fx.add_shake(c, 0.5 + size * 0.15)
	_play("boom_big", c)
	var wm := Fx.wreck_material()
	var party: Dictionary = Parties.LIST[world.s_party[int(ev[3])]]
	var body := Fx.body_mesh(v.hull.mesh)
	var secs: Array = []
	var n := 1 if size <= 1.0 else 2
	var cell := size / float(n)
	var roof := height * 0.62
	for ix in n:
		for iz in n:
			var x0 := -size * 0.5 + cell * float(ix)
			var z0 := -size * 0.5 + cell * float(iz)
			var mid := Vector3(x0 + cell * 0.5, 0.0, z0 + cell * 0.5)
			var out := mid.normalized() if mid.length() > 0.05 else Vector3(cos(_rng.randf() * TAU), 0.0, sin(_rng.randf() * TAU))
			var keep := Vector4(-100.0 if ix == 0 else x0, -100.0 if iz == 0 else z0, 100.0 if ix == n - 1 else x0 + cell, 100.0 if iz == n - 1 else z0 + cell)
			var stump := height * _rng.randf_range(0.1, 0.24)
			var rag := 0.07 + 0.03 * size
			# The stumps lean a little on their outer foot.
			var pivot := mid + out * cell * 0.5
			var hinge := Node3D.new()
			hinge.position = pivot
			v.root.add_child(hinge)
			var lo := _section(body, wm, party, keep, -pivot)
			lo.set_instance_shader_parameter("cut", stump)
			lo.set_instance_shader_parameter("rag", rag)
			hinge.add_child(lo)
			# The roof and upper walls come down as one slab.
			var top := Vector3(mid.x, stump, mid.z)
			var drop := Node3D.new()
			drop.position = top
			v.root.add_child(drop)
			var hi := _section(body, wm, party, keep, -top)
			hi.set_instance_shader_parameter("low_cut", stump)
			hi.set_instance_shader_parameter("rag", rag)
			drop.add_child(hi)
			var ta := _rng.randf() * TAU
			secs.append({"hinge": hinge, "lo": lo, "pivot": pivot, "axis": Vector3.UP.cross(out).normalized(), "out": out, "mid": mid,
				"drop": drop, "hi": hi, "top": top, "fall": maxf(height * 0.78 - stump, 0.1) + _rng.randf_range(-0.05, 0.1), "roof": roof,
				"tilt_axis": Vector3(cos(ta), 0.0, sin(ta)), "tilt": _rng.randf_range(0.15, 0.45), "lean": _rng.randf_range(0.03, 0.1),
				"delay": _rng.randf_range(0.1, 0.7), "dur": _rng.randf_range(1.2, 1.7), "stump": stump, "next": 0.0, "dusted": false})
	Fx.hide_body(v.hull)
	for part: MeshInstance3D in [v.turret, v.spin]:
		if part != null:
			Fx.make_wreck(part)
			part.set_instance_shader_parameter("heat", 0.6)
	# The heap rises from below as the walls come down, hidden by the dust.
	var rub := MeshInstance3D.new()
	rub.mesh = ModelKit.prop("rubble")
	var hs := 0.6 + 0.16 * size
	rub.scale = Vector3(size * 1.04, hs, size * 1.04)
	rub.rotation.y = _rng.randf() * TAU
	rub.position = Vector3(0.0, -0.4 * hs, 0.0)
	rub.material_override = wm
	rub.set_instance_shader_parameter("burnt", 0.45)
	rub.set_instance_shader_parameter("char_all", 0.3)
	v.root.add_child(rub)
	# A ruin that can be rebuilt stays as long as that offer does.
	var life := float(Tables.RUIN_TICKS) / float(Tables.TICKS_PER_SEC) if ruin >= 0 else _rng.randf_range(70.0, 80.0)
	_dying.append({"kind": "bld", "root": v.root, "t": 0.0, "life": life, "ruin": ruin, "figs": [], "secs": secs, "size": size,
		"height": height, "c": c, "next": 0.3, "rub": rub, "rub_d": 0.4 * hs, "spin": v.spin, "turret": v.turret, "burning": false, "team": party["team"],
		"fall": Vector3(_rng.randf_range(-0.6, 0.6), 0.5, _rng.randf_range(-0.6, 0.6))})


## One section of a collapsing building: the building's own body, drawn
## with the wreck material and cut to the part of the plan in `keep`.
func _section(body: Mesh, wm: Material, party: Dictionary, keep: Vector4, offset: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = body
	mi.position = offset
	mi.material_override = wm
	mi.set_instance_shader_parameter("team_color", party["team"])
	mi.set_instance_shader_parameter("paint", party["paint"])
	mi.set_instance_shader_parameter("keep", keep)
	mi.set_instance_shader_parameter("char_all", 1.0)
	return mi


# --- Per-frame sync ----------------------------------------------------------

func sync(dt: float, alpha: float) -> void:
	_time += dt
	_wall_builds = 0
	if not spectator and world.tick != _fog_tick and world.tick % 3 == 0:
		_fog_tick = world.tick
		terrain.set_fog(world.vis[_team])
	_frame += 1
	# Only the slots in use: a phone feels 900 empty slots walked every frame.
	var hi := maxi(world.u_top, _uv_hi)
	_uv_hi = world.u_top
	for i in hi:
		var alive := i < world.u_top and world.u_hp[i] > 0
		var v := _uv[i]
		if v != null and (not alive or v.gen != world.u_gen[i]):
			v.root.queue_free()
			_uv[i] = null
			v = null
		if alive:
			if v == null:
				v = _make_unit(i)
				_uv[i] = v
			_update_unit(i, v, dt, alpha)
		if v != null:
			_uv_hi = maxi(_uv_hi, i + 1)
	hi = maxi(world.b_top, _bv_hi)
	_bv_hi = world.b_top
	for b in hi:
		var alive := b < world.b_top and world.b_hp[b] > 0
		var v := _bv[b]
		if v != null and (not alive or v.gen != world.b_gen[b]):
			v.root.queue_free()
			_bv[b] = null
			v = null
		if alive:
			if v == null:
				v = _make_bld(b)
				_bv[b] = v
			_update_bld(b, v, dt)
		if v != null:
			_bv_hi = maxi(_bv_hi, b + 1)
	_update_dying(dt)
	_update_markers(dt)


func _part(parent: Node3D, mesh: Mesh, side: int) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var party: Dictionary = Parties.LIST[world.s_party[side]]
	mi.set_instance_shader_parameter("team_color", party["team"])
	mi.set_instance_shader_parameter("paint", party["paint"])
	parent.add_child(mi)
	return mi


func _make_unit(i: int) -> UnitView:
	var v := UnitView.new()
	v.cls = world.u_cls[i]
	v.gen = world.u_gen[i]
	v.kind = world.uc_kind[v.cls]
	v.model = ModelKit.unit(v.cls)
	v.root = Node3D.new()
	add_child(v.root)
	var side := world.u_side[i]
	if v.model["hull"] != null:
		v.hull = _part(v.root, v.model["hull"], side)
	if v.model["turret"] != null:
		v.turret = _part(v.root, v.model["turret"], side)
		v.turret.position = v.model["pivot"]
	if v.model.get("figure") != null:
		# One unit is one soldier.
		var f := _part(v.root, v.model["figure"], side)
		f.scale = Vector3.ONE * SoldierKit.FIG_SCALE
		v.figs.append(f)
		v.anim = SoldierKit.Anim.new(v.model, _rng.randf())
		v.last = Vector2(float(world.u_x[i]) + 0.5, float(world.u_y[i]) + 0.5)
	var d := DIRV[world.u_dir[i]]
	v.yaw = atan2(d.x, d.y)
	v.tyaw = v.yaw
	v.walk = _rng.randf() * TAU
	return v


func _update_unit(i: int, v: UnitView, dt: float, alpha: float) -> void:
	var wd := world
	var seen := unit_visible(i)
	v.root.visible = seen
	var mt := wd.u_move_t[i]
	var f := 1.0
	if mt > 0:
		f = clampf(1.0 - (float(mt) - alpha) / float(wd.u_move_total[i]), 0.0, 1.0)
	var px := float(wd.u_px[i])
	var pz := float(wd.u_py[i])
	var cx := float(wd.u_x[i])
	var cz := float(wd.u_y[i])
	if v.kind == Tables.KIND_INF:
		# Soldiers share a cell in a 2 x 2 block; each stands in its place.
		px += World.SLOT_X[wd.u_pslot[i]] * SLOT_STEP
		pz += World.SLOT_Y[wd.u_pslot[i]] * SLOT_STEP
		cx += World.SLOT_X[wd.u_slot[i]] * SLOT_STEP
		cz += World.SLOT_Y[wd.u_slot[i]] * SLOT_STEP
	var x := lerpf(px, cx, f) + 0.5
	var z := lerpf(pz, cz, f) + 0.5
	var moving := mt > 0
	var y := terrain.ground_y(x, z)
	if not seen:
		v.root.position = Vector3(x, y, z)
		return
	var want := v.yaw
	if moving:
		want = atan2(cx - px, cz - pz)
	else:
		var d := DIRV[wd.u_dir[i]]
		want = atan2(d.x, d.y)
	var is_veh := v.kind == Tables.KIND_VEH
	v.yaw = lerp_angle(v.yaw, want, 1.0 - exp(-(7.0 if is_veh else 12.0) * dt))
	var fwd := Vector3(sin(v.yaw), 0, cos(v.yaw))
	var slope := 0.0
	if is_veh:
		var yf := terrain.ground_y(x + fwd.x * 0.35, z + fwd.z * 0.35)
		var yb := terrain.ground_y(x - fwd.x * 0.35, z - fwd.z * 0.35)
		slope = atan2(yb - yf, 0.7)
		if moving != v.was_moving:
			v.pitch_v += 1.3 if moving else -1.6
		v.pitch_v += (-v.pitch * 140.0 - v.pitch_v * 11.0) * dt
		v.pitch += v.pitch_v * dt
		if moving:
			# Marks and spray depend on the ground under the vehicle: one
			# mark per step of travel, something thrown up a few times a second.
			var ground: int = wd.terrain[clampi(int(z), 0, wd.h - 1) * wd.w + clampi(int(x), 0, wd.w - 1)]
			var tracked := v.cls == Tables.U_TANK
			var in_water := ground == Tables.T_WATER or ground == Tables.T_FORD
			# Marks follow a smoothed path of the tread contact, so they
			# round the corners of the route the way a turning vehicle does.
			var raw := Vector3(x, -0.155 if in_water else y, z)
			var sm: Vector3 = v.root.get_meta("smooth", raw)
			sm = sm.lerp(raw, 1.0 - exp(-dt / 0.14))
			v.root.set_meta("smooth", sm)
			var here := Vector3(sm.x, raw.y, sm.z)
			var last: Vector3 = v.root.get_meta("trail", here)
			var wet: float = 1.0 if in_water else float(v.root.get_meta("wet", 0.0))
			var step := 0.5 if in_water else 0.2
			if not v.root.has_meta("trail"):
				v.root.set_meta("trail", here)
			elif Vector2(here.x - last.x, here.z - last.z).length() >= step:
				v.root.set_meta("trail", here)
				v.root.set_meta("wet", wet if in_water else maxf(0.0, wet - 0.07))
				# One mark spans exactly the ground covered since the last one,
				# laid on the slope of the ground there, so lines run unbroken.
				var run := Vector3(here.x - last.x, 0.0, here.z - last.z)
				var mp := (here + last) * 0.5 - fwd * 0.1
				var side := Vector3(fwd.z, 0.0, -fwd.x)
				var dy_f := terrain.ground_y(mp.x + fwd.x * 0.15, mp.z + fwd.z * 0.15) - terrain.ground_y(mp.x - fwd.x * 0.15, mp.z - fwd.z * 0.15)
				var dy_s := terrain.ground_y(mp.x + side.x * 0.25, mp.z + side.z * 0.25) - terrain.ground_y(mp.x - side.x * 0.25, mp.z - side.z * 0.25)
				var nrm := (side * 0.5 + Vector3.UP * dy_s).cross(fwd * 0.3 + Vector3.UP * dy_f).normalized()
				if nrm.y < 0.0:
					nrm = -nrm
				if not in_water:
					mp.y = terrain.ground_y(mp.x, mp.z)
				fx.trail(ground, mp, run.normalized() if run.length() > 0.01 else fwd, 0.43 if tracked else 0.37, run.length() if not in_water else step, tracked, 0.0 if in_water else wet, nrm)
			# Spray and dust come off the rear of each wheel or track line,
			# as much as the speed calls for.
			var speed := Vector2(x - v.root.position.x, z - v.root.position.z).length() / maxf(dt, 0.001)
			v.dust_t -= dt
			if v.dust_t <= 0.0:
				v.dust_t = 0.09
				fx.kick_up(ground, Vector3(x, maxf(y, -0.17) + 0.05, z) - fwd * 0.36, fwd, tracked, 0.43 if tracked else 0.37, speed / 1.6)
	v.was_moving = moving
	v.root.position = Vector3(x, y, z)
	v.root.rotation = Vector3(slope + v.pitch * 0.06, v.yaw, 0.0)
	if v.recoil > 0.0:
		v.recoil = maxf(0.0, v.recoil - dt * 5.0)
	if v.turret != null:
		var aim := v.yaw
		var tgt := wd.u_target[i]
		if tgt >= 0 and wd.ref_alive(tgt):
			var tp := bld_centre(tgt - World.BLD_REF) if tgt >= World.BLD_REF else unit_pos(tgt)
			aim = atan2(tp.x - x, tp.z - z)
		v.tyaw = lerp_angle(v.tyaw, aim, 1.0 - exp(-9.0 * dt))
		v.turret.rotation.y = v.tyaw - v.yaw
		var dep := wd.uc_deploy[v.cls]
		if dep > 0:
			# Launchers travel lowered and rise as they set up to fire.
			var want_x := 0.42 * (1.0 - float(wd.u_dep[i]) / float(dep))
			v.turret.rotation.x = lerpf(v.turret.rotation.x, want_x, 1.0 - exp(-8.0 * dt))
		var pivot: Vector3 = v.model["pivot"]
		var back := Vector3(-sin(v.turret.rotation.y), 0, -cos(v.turret.rotation.y)) * 0.07 * v.recoil
		v.turret.position = pivot + back
	if not v.figs.is_empty():
		# A soldier's pose follows what the simulation says he is doing:
		# running (stride paced by the ground covered), standing, or
		# shouldering his weapon at a target in reach, on the move or not.
		var travel := atan2(cx - px, cz - pz) if moving else v.yaw
		var covered := minf(Vector2(x - v.last.x, z - v.last.y).length(), 0.5)
		v.last = Vector2(x, z)
		var engaged := false
		var bearing := v.yaw
		var foe := wd.u_target[i]
		if foe >= 0 and wd.ref_alive(foe):
			var fp := bld_centre(foe - World.BLD_REF) if foe >= World.BLD_REF else unit_pos(foe)
			if Vector2(fp.x - x, fp.z - z).length() <= float(wd.wp_range[wd.uc_weapon[v.cls]]) + 1.5:
				engaged = true
				bearing = atan2(fp.x - x, fp.z - z)
		v.anim.tick(v.figs[0], dt, v.yaw, moving, travel, covered, engaged, bearing, v.recoil)
	if v.flash > 0.0:
		v.flash = maxf(0.0, v.flash - dt * 7.0)
		if v.hull != null:
			v.hull.set_instance_shader_parameter("flash", v.flash)
		if v.turret != null:
			v.turret.set_instance_shader_parameter("flash", v.flash)
		for fig in v.figs:
			fig.set_instance_shader_parameter("flash", v.flash)


func _make_bld(b: int) -> BldView:
	var v := BldView.new()
	v.type = world.b_type[b]
	v.gen = world.b_gen[b]
	v.model = ModelKit.building(v.type)
	v.root = Node3D.new()
	v.root.position = bld_centre(b)
	add_child(v.root)
	var side := world.b_side[b]
	v.hull = _part(v.root, v.model["hull"], side)
	if v.model["turret"] != null:
		v.turret = _part(v.root, v.model["turret"], side)
		v.turret.position = v.model["pivot"]
		var mid := Vector3(world.w * 0.5, 0, world.h * 0.5) - v.root.position
		v.tyaw = atan2(mid.x, mid.z)
	if v.model.get("spin") != null:
		v.spin = _part(v.root, v.model["spin"], side)
		v.spin.position = v.model["spin_pos"]
	return v


func _update_bld(b: int, v: BldView, dt: float) -> void:
	var wd := world
	var seen := bld_visible(b)
	v.root.visible = seen
	if not seen:
		return
	if v.type == Tables.B_WALL:
		# The joined-up shape, with armour plates once the side has
		# Composite Walls: standing walls change the moment it completes.
		# A new wall gets its shape at once; one that changes shape may wait
		# a frame or two for its new mesh to be built.
		# Looked at every fifth frame, each section on its own frame: a big
		# base has hundreds of sections, and a joint that changes a frame
		# or two late does not show.
		var m := v.mask
		if v.mask < 0 or (b + _frame) % 5 == 0:
			m = _wall_mask(b) | _wall_armour(wd.b_side[b])
		if m != v.mask and (v.mask < 0 or WallKit.has_mesh(m) or _wall_builds < WALL_BUILDS):
			if not WallKit.has_mesh(m):
				_wall_builds += 1
			v.mask = m
			v.hull.mesh = WallKit.mesh(m)
		# Neighbours come and go, and with them the height the run stands at.
		if (b + wd.tick) % 10 == 0 or v.top < 0.0:
			var side_w := wd.b_side[b]
			v.root.position.y = _wall_height(Vector2i(wd.b_x[b], wd.b_y[b]), func(x: int, y: int) -> bool:
				if x < 0 or y < 0 or x >= wd.w or y >= wd.h:
					return false
				var o := wd.occ_bld[y * wd.w + x]
				return o != 0 and wd.b_type[o - 1] == Tables.B_WALL and wd.b_side[o - 1] == side_w)
	var done := wd.b_done[b] != 0
	var height: float = v.model["height"]
	var top := 100.0
	if not done:
		top = 0.06 + height * float(wd.b_prog[b]) / float(wd.bc_time[v.type])
	var powered := wd.b_powered[b] != 0
	var dim := 0.0 if (powered or not done) else 0.6
	var frame := 0.0 if done else (2.0 if wd.site_paused(b) else 1.0)
	if top != v.top or dim != v.dim or frame != v.frame:
		v.top = top
		v.dim = dim
		v.frame = frame
		for part: MeshInstance3D in [v.hull, v.turret, v.spin]:
			if part != null:
				part.set_instance_shader_parameter("build_top", top - part.position.y)
				part.set_instance_shader_parameter("dim", dim)
				part.set_instance_shader_parameter("skeleton", frame)
	var live := cell_visible(wd.b_x[b], wd.b_y[b])
	if v.spin != null and done and powered and live:
		v.spin.rotation.y += dt * float(v.model["spin_speed"])
	if v.recoil > 0.0:
		v.recoil = maxf(0.0, v.recoil - dt * 5.0)
	if v.turret != null and done:
		var tgt := wd.b_target[b]
		if tgt >= 0 and wd.ref_alive(tgt):
			var tp := bld_centre(tgt - World.BLD_REF) if tgt >= World.BLD_REF else unit_pos(tgt)
			var aim := atan2(tp.x - v.root.position.x, tp.z - v.root.position.z)
			v.tyaw = lerp_angle(v.tyaw, aim, 1.0 - exp(-9.0 * dt))
		v.turret.rotation.y = v.tyaw
		var pivot: Vector3 = v.model["pivot"]
		v.turret.position = pivot + Vector3(-sin(v.tyaw), 0, -cos(v.tyaw)) * 0.07 * v.recoil
	if v.flash > 0.0:
		v.flash = maxf(0.0, v.flash - dt * 7.0)
		v.hull.set_instance_shader_parameter("flash", v.flash * 0.6)
	if not live:
		return
	v.fx_t -= dt
	if v.fx_t <= 0.0:
		v.fx_t = 0.22
		var size := float(wd.bc_size[v.type])
		var c := v.root.position
		if not done:
			var p := c + Vector3(_rng.randf_range(-0.4, 0.4) * size, top, _rng.randf_range(-0.4, 0.4) * size)
			fx.glow(p, Vector3(_rng.randf_range(-1, 1), 1.5, _rng.randf_range(-1, 1)), 0.06, 0.01, 0.4, Color(1.0, 0.7, 0.3, 1.0), -9.0, 0.5)
			return
		if powered and v.model.has("smoke") and _rng.randf() < 0.6:
			for sp: Vector3 in v.model["smoke"]:
				fx.puff(c + sp, Vector3(0.25, 0.8, 0.05), 0.12, 0.6, 2.4, Color(0.85, 0.85, 0.85, 0.22), 0.1, 0.5)
		var hp_pct := wd.b_hp[b] * 100 / wd.bc_hp[v.type]
		if hp_pct < 55:
			var p := c + Vector3(-0.2 * size, height * 0.5, 0.15 * size)
			fx.smoke(p, 0.3 + size * 0.1)
			if hp_pct < 28:
				fx.glow(p + Vector3(0.2, -0.1, 0), Vector3(0, 0.6, 0), 0.3, 0.1, 0.4, Color(1.0, 0.5, 0.15, 0.8))
				fx.smoke(c + Vector3(0.25 * size, height * 0.6, -0.2 * size), 0.3 + size * 0.1, 0.08)


## The height a wall section stands at. A connected stretch of wall on
## gentle ground stands at one height, the highest ground under it, so its
## top is unbroken; the deep footing takes up the difference. Only where
## the ground really climbs does the wall step.
func _wall_height(cell: Vector2i, is_wall: Callable) -> float:
	var own := terrain.ground_y(cell.x + 0.5, cell.y + 0.5)
	var lo := own
	var hi := own
	var seen := {cell: true}
	var queue: Array[Vector2i] = [cell]
	var at := 0
	while at < queue.size() and queue.size() < 60:
		var c := queue[at]
		at += 1
		for d in WallKit.DIRS:
			var q: Vector2i = c + d
			if seen.has(q) or absi(q.x - cell.x) > 8 or absi(q.y - cell.y) > 8 or not is_wall.call(q.x, q.y):
				continue
			var y := terrain.ground_y(q.x + 0.5, q.y + 0.5)
			if absf(y - own) > 0.3:
				continue  # Up or down a real slope: that part steps.
			seen[q] = true
			queue.append(q)
			lo = minf(lo, y)
			hi = maxf(hi, y)
	return WallKit.level(hi + WallKit.STEP * 0.5)


## WallKit.ARMOUR when the side has finished Composite Walls, else 0.
func _wall_armour(side: int) -> int:
	if _res_walls >= 0 and world.s_research[side][_res_walls] == 2:
		return WallKit.ARMOUR
	return 0


## Which neighbours a wall joins. An enemy wall only joins what you can see.
func _wall_mask(b: int) -> int:
	var wd := world
	var side := wd.b_side[b]
	var own := side == player_side or spectator
	var is_wall := func(x: int, y: int) -> bool:
		if x < 0 or y < 0 or x >= wd.w or y >= wd.h:
			return false
		var o := wd.occ_bld[y * wd.w + x]
		return o != 0 and wd.b_type[o - 1] == Tables.B_WALL and wd.b_side[o - 1] == side and (own or bld_visible(o - 1))
	var is_friend := func(x: int, y: int) -> bool:
		if x < 0 or y < 0 or x >= wd.w or y >= wd.h:
			return false
		var o := wd.occ_bld[y * wd.w + x]
		return o != 0 and wd.b_side[o - 1] == side and (own or bld_visible(o - 1))
	return WallKit.mask_for(wd.b_x[b], wd.b_y[b], is_wall, is_friend)


func _update_dying(dt: float) -> void:
	var i := _dying.size() - 1
	while i >= 0:
		var d := _dying[i]
		var t: float = float(d["t"]) + dt
		d["t"] = t
		var root: Node3D = d["root"]
		var life: float = d["life"]
		var sinks := true
		match String(d.get("kind", "")):
			"veh":
				# Wrecks settle and fade out themselves; they never slide under.
				_dying_vehicle(d, t, dt)
				sinks = false
			"inf":
				_dying_soldier(d, t, dt)
				sinks = false
			"bld":
				_dying_building(d, t, dt)
				sinks = false
			"rubble":
				sinks = false
		if sinks and t > life - 2.0:
			root.position.y -= dt * 0.25
		if t >= life:
			if String(d.get("kind", "")) != "inf" or bool(d["owner"]):
				root.queue_free()
			_dying.remove_at(i)
		i -= 1


func _dying_vehicle(d: Dictionary, t: float, dt: float) -> void:
	var root: Node3D = d["root"]
	var hull: MeshInstance3D = d["hull"]
	var turret: MeshInstance3D = d["turret"]
	var pos := root.position
	var life: float = d["life"]
	# The blast kicks the hull, which settles askew and, as the burnt-out
	# hulk cools over the next half minute, sags a little into the ground.
	var kick := exp(-t * 5.0) * sin(t * 22.0)
	var settle := 1.0 - exp(-t * 3.0)
	var jolt: Vector3 = d["jolt"]
	root.rotation.x = float(d["pitch"]) + jolt.x * (settle + kick * 0.8)
	root.rotation.z = float(d["roll"]) + jolt.z * (settle + kick * 0.8)
	root.position.y = float(d["y"]) - 0.03 * smoothstep(life * 0.25, life * 0.8, t) - 0.04 * smoothstep(life - 3.5, life, t)
	# Paint blisters and soot takes the hull in the first seconds of the
	# fire, then the char deepens slowly; the glow in its cracks dies with
	# the fire; at the end the wreck dissolves.
	var burnt := 0.55 + 0.33 * smoothstep(0.0, 3.0, t) + 0.12 * smoothstep(3.0, life * 0.7, t)
	var heat := 0.8 * (1.0 - smoothstep(0.0, life * 0.45, t))
	var fade := smoothstep(life - 3.5, life, t)
	if fade > 0.0 and not d.has("crumbled"):
		# The burnt-out hulk gives way: a puff of ash as it crumbles away.
		d["crumbled"] = true
		fx.collapse_dust(Vector3(pos.x, float(d["gy"]), pos.z), 0.45, Color(0.3, 0.29, 0.28))
	for part: MeshInstance3D in [hull, turret]:
		if part != null:
			part.set_instance_shader_parameter("burnt", burnt)
			part.set_instance_shader_parameter("heat", heat)
			part.set_instance_shader_parameter("fade", fade)
			if fade > 0.35:
				part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if turret != null:
		if bool(d["flying"]):
			var tv: Vector3 = d["tv"]
			var spin: Vector3 = d["spin"]
			tv.y -= 9.5 * dt
			turret.position += tv * dt
			turret.rotation += spin * dt
			if _rng.randf() < dt * 30.0:
				fx.puff(root.to_global(turret.position), Vector3(0, 0.3, 0), 0.12, 0.4, 0.7, Color(0.1, 0.1, 0.1, 0.55), 0.2, 2.0)
			# It comes down on the hull or beside it, bounces once and lies.
			var over_hull := absf(turret.position.x) < 0.28 and absf(turret.position.z) < 0.42
			var floor_y := 0.24 if over_hull else 0.06
			if tv.y < 0.0 and turret.position.y <= floor_y:
				turret.position.y = floor_y
				if absf(tv.y) > 1.6:
					tv = Vector3(tv.x * 0.45, -tv.y * 0.28, tv.z * 0.45)
					spin *= 0.4
					d["spin"] = spin
				else:
					d["flying"] = false
					turret.rotation = Vector3(_rng.randf_range(0.2, 0.45) * signf(spin.x), turret.rotation.y, _rng.randf_range(0.15, 0.4) * signf(spin.z))
				var hit := root.to_global(turret.position)
				fx.collapse_dust(Vector3(hit.x, float(d["gy"]), hit.z), 0.45, Fx.soil(Tables.T_GRASS)[1])
				for k in 5:
					fx.spark(hit, Vector3(_rng.randf_range(-2.0, 2.0), _rng.randf_range(1.0, 2.5), _rng.randf_range(-2.0, 2.0)), 0.012, 0.4)
				_play("clang", hit)
			d["tv"] = tv
	# Ammunition cooks off: a jet of sparks and flame out of the hatches,
	# a short burst of fire, a thump.
	if int(d["cooks"]) > 0 and t >= float(d["cook"]):
		d["cooks"] = int(d["cooks"]) - 1
		d["cook"] = t + _rng.randf_range(0.35, 1.2)
		var at := pos + Vector3(_rng.randf_range(-0.2, 0.2), 0.3, _rng.randf_range(-0.25, 0.25))
		fx.glow(at, Vector3.ZERO, 0.3, 0.2, 0.06, Color(1.0, 0.85, 0.6, 0.7))
		fx.fireball(at, Vector3(0.0, 1.6, 0.0), 0.16, 0.38, 0.5, 1.0, Color(0.18, 0.17, 0.16, 1.0), 0.0, -1.0)
		for k in 10:
			fx.spark(at, Vector3(_rng.randf_range(-1.2, 1.2), _rng.randf_range(3.0, 6.5), _rng.randf_range(-1.2, 1.2)), 0.014, _rng.randf_range(0.5, 1.0))
		fx.light(at, 3.0, 4.0)
		fx.add_shake(at, 0.12)
		_play("boom_small", at, -3.0)


func _dying_soldier(d: Dictionary, t: float, dt: float) -> void:
	var fig: MeshInstance3D = d["fig"]
	var life: float = d["life"]
	# The fall is over in a second and a half; after that the body lies
	# still and costs nothing but a slow change of colour, then dissolves.
	if t < 2.2:
		var anim: SoldierKit.Anim = d["anim"]
		anim.tick_dead(fig, dt)
	elif t < life:
		fig.set_instance_shader_parameter("dim", clampf((t - 2.2) / maxf(life - 6.0, 1.0), 0.0, 1.0))
	if t > life - 3.5:
		var k := clampf((t - (life - 3.5)) / 3.5, 0.0, 1.0)
		fig.set_instance_shader_parameter("fade", k * k * (3.0 - 2.0 * k))
		if k > 0.6:
			fig.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if t >= float(d["land"]) and not bool(d["down"]):
		# The body meets the ground.
		d["down"] = true
		var root: Node3D = d["root"]
		_play("fall", root.position)
		fx.dust(root.position + Vector3(0, 0.05, 0), 0.7)


func _dying_building(d: Dictionary, t: float, dt: float) -> void:
	# Rebuilt (or built over): the rubble clears quickly under the new work.
	if int(d.get("ruin", -1)) >= 0 and world.ruin_index(int(d["ruin"])) < 0 and t < float(d["life"]) - 3.0 and t > 3.0:
		d["t"] = float(d["life"]) - 3.0
		t = float(d["t"])
	var root: Node3D = d["root"]
	var c: Vector3 = d["c"]
	var size: float = d["size"]
	var height: float = d["height"]
	var life: float = d["life"]
	var rub: MeshInstance3D = d["rub"]
	var down := 2.5  # seconds until the last section is down
	# Charges and secondary blasts walk across the structure while it falls.
	if t >= float(d["next"]) and t < down * 0.7:
		d["next"] = t + _rng.randf_range(0.35, 0.7)
		var at := c + Vector3(_rng.randf_range(-size, size) * 0.38, _rng.randf_range(0.25, 0.6) * height, _rng.randf_range(-size, size) * 0.38)
		fx.structure_blast(at, 0.45 + size * 0.15, c.y)
		fx.add_shake(c, 0.2 + size * 0.06)
		_play("boom_small", at, 0.0)
	root.position = c + Vector3(_rng.randf_range(-1.0, 1.0), 0.0, _rng.randf_range(-1.0, 1.0)) * 0.01 * (1.0 - smoothstep(0.0, down, t))
	# Fire and soot take it from the start; embers glow along the broken
	# edges while it burns; at the very end the whole ruin dissolves.
	var burnt := 0.45 + 0.4 * smoothstep(0.0, down + 2.0, t) + 0.15 * smoothstep(down, 40.0, t)
	var heat := 0.6 * (1.0 - smoothstep(down, 22.0, t))
	var fade := smoothstep(life - 5.0, life, t)
	for s: Dictionary in d["secs"]:
		var lo: MeshInstance3D = s["lo"]
		var hi: MeshInstance3D = s["hi"]
		var k := clampf((t - float(s["delay"])) / float(s["dur"]), 0.0, 1.0)
		# The slab falls faster and faster until it lands on the stumps.
		var f := k * k
		var fall: float = s["fall"]
		var dropped := fall * f
		var drop: Node3D = s["drop"]
		drop.position = (s["top"] as Vector3) - Vector3(0.0, dropped, 0.0)
		drop.basis = Basis(s["tilt_axis"], float(s["tilt"]) * f)
		# What has come down past the break is crushed into the heap.
		hi.set_instance_shader_parameter("low_cut", minf(float(s["stump"]) + dropped, float(s["roof"]) - 0.12))
		var hinge: Node3D = s["hinge"]
		hinge.basis = Basis(s["axis"], float(s["lean"]) * smoothstep(0.0, 1.0, k))
		for mi: MeshInstance3D in [lo, hi]:
			mi.set_instance_shader_parameter("burnt", burnt)
			mi.set_instance_shader_parameter("heat", heat)
			mi.set_instance_shader_parameter("fade", fade)
		var mid: Vector3 = s["mid"]
		var out: Vector3 = s["out"]
		var line := c + mid + Vector3(0.0, float(s["stump"]), 0.0)
		if k > 0.05 and k < 1.0 and t >= float(s["next"]):
			# Lumps, boards and sheet burst out along the crush line.
			s["next"] = t + _rng.randf_range(0.06, 0.12)
			var half := size * 0.25 if size > 1.0 else size * 0.4
			var from := line + Vector3(_rng.randf_range(-half, half), 0.05, _rng.randf_range(-half, half))
			var pick := _rng.randi() % 6
			var col: Color = [Color(0.3, 0.29, 0.27), Color(0.24, 0.23, 0.22), Color(0.2, 0.14, 0.09), Color(0.27, 0.21, 0.15), Color(0.14, 0.13, 0.12), Color(0.24, 0.22, 0.2)][pick]
			var sz := Vector3(_rng.randf_range(0.05, 0.12), _rng.randf_range(0.03, 0.06), _rng.randf_range(0.05, 0.1))
			if pick == 2 or pick == 3:
				sz = Vector3(_rng.randf_range(0.18, 0.3), 0.02, _rng.randf_range(0.04, 0.06))
			elif pick == 4:
				sz = Vector3(_rng.randf_range(0.2, 0.32), 0.025, 0.025)
			elif pick == 5:
				sz = Vector3(_rng.randf_range(0.12, 0.2), 0.012, _rng.randf_range(0.08, 0.14))
			var v := (out + Vector3(_rng.randf_range(-0.6, 0.6), 0.0, _rng.randf_range(-0.6, 0.6))).normalized() * _rng.randf_range(0.6, 1.8) + Vector3.UP * _rng.randf_range(0.2, 1.0)
			if _rng.randf() < 0.12:
				col = Color(d["team"]) * 0.7
				sz = Vector3(_rng.randf_range(0.14, 0.22), 0.015, _rng.randf_range(0.05, 0.09))
			fx.debris(from, v, sz * (0.85 + size * 0.1), col, life - t, c.y, 0.0, 7.0, 0.0, 0.4 if pick == 4 else 0.0)
			if _rng.randf() < 0.5:
				var a := _rng.randf() * TAU
				fx.puff(from, Vector3(cos(a), _rng.randf_range(0.05, 0.3), sin(a)) * _rng.randf_range(0.8, 1.6), 0.15, 0.6 + size * 0.15,
					_rng.randf_range(1.6, 2.4), Color(0.5, 0.48, 0.44, 0.3), 0.06, 2.4)
		if k >= 1.0 and not bool(s["dusted"]):
			# The slab lands: a dense low cloud rolls out from under it.
			s["dusted"] = true
			fx.collapse_dust(Vector3(line.x, c.y, line.z) + out * size * 0.15, 0.7 + size * 0.2)
			fx.add_shake(c, 0.15 + size * 0.05)
			# Small buildings come down quieter than big ones.
			_play("collapse", line, -3.0 if size <= 1.0 else 0.0)
	# Masts, dishes and gun mounts topple rather than crumble.
	var go := smoothstep(0.3, down, t)
	var tumble: Vector3 = d["fall"]
	for key: String in ["spin", "turret"]:
		var part: MeshInstance3D = d[key]
		if part != null:
			if t < down:
				part.rotation.x += tumble.x * dt * (0.5 + go * 2.0)
				part.rotation.z += tumble.z * dt * (0.5 + go * 2.0)
				part.position.y = maxf(part.position.y - dt * go * height * 0.5, 0.05)
			part.set_instance_shader_parameter("burnt", burnt)
			part.set_instance_shader_parameter("heat", heat)
			part.set_instance_shader_parameter("fade", fade)
	# The heap rises as the walls come down, hidden by the dust.
	rub.position.y = -float(d["rub_d"]) * (1.0 - smoothstep(0.2, down, t))
	rub.set_instance_shader_parameter("heat", heat)
	rub.set_instance_shader_parameter("fade", fade)
	if fade > 0.0 and not d.has("crumbled"):
		d["crumbled"] = true
		fx.collapse_dust(c, 0.6 + size * 0.2, Color(0.3, 0.29, 0.28))
	if fade > 0.35 and not d.has("unshadowed"):
		d["unshadowed"] = true
		for nd: Node in root.find_children("*", "GeometryInstance3D", true, false):
			(nd as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if not bool(d["burning"]) and t >= down * 0.8:
		# Fires settle into the rubble and burn on under a column of smoke.
		d["burning"] = true
		var spots: Array = []
		for n in 2 + int(size):
			spots.append(Vector3(_rng.randf_range(-0.32, 0.32) * size, 0.1 + 0.06 * size, _rng.randf_range(-0.32, 0.32) * size))
		fx.burn(c, 16.0, 0.42 + size * 0.14, true, 40.0, spots)


# --- Markers: rings, bars, ghost ---------------------------------------------

func _update_markers(dt: float) -> void:
	var wd := world
	var n := 0
	var nb := 0
	var ring_col := Color(0.45, 1.0, 0.55, 0.95)
	for i in sel_units:
		if i < wd.u_top and wd.u_hp[i] > 0 and _uv[i] != null and n < MARK_N:
			var p := _uv[i].root.position
			var r := 1.0 if wd.uc_kind[wd.u_cls[i]] == Tables.KIND_VEH else 0.5
			_marks.set_instance_transform(n, Transform3D(Basis.IDENTITY.scaled(Vector3(r, 1, r)), p + Vector3.UP * 0.04))
			_marks.set_instance_color(n, ring_col)
			_marks.set_instance_custom_data(n, Color(0, 0, 0, 0))
			n += 1
	if sel_bld >= 0 and wd.b_hp[sel_bld] > 0:
		var size := float(wd.bc_size[wd.b_type[sel_bld]]) + 0.15
		_marks.set_instance_transform(n, Transform3D(Basis.IDENTITY.scaled(Vector3(size, 1, size)), bld_centre(sel_bld) + Vector3.UP * 0.07))
		_marks.set_instance_color(n, ring_col if wd.b_side[sel_bld] == player_side else Color(1.0, 0.4, 0.3, 0.95))
		_marks.set_instance_custom_data(n, Color(1, 0, 1, 0))
		n += 1
	_update_outline()
	var k := _pulses.size() - 1
	while k >= 0:
		var pl := _pulses[k]
		pl["t"] = float(pl["t"]) + dt * 2.2
		if float(pl["t"]) >= 1.0:
			_pulses.remove_at(k)
		elif n < MARK_N:
			var s: float = pl["size"]
			_marks.set_instance_transform(n, Transform3D(Basis.IDENTITY.scaled(Vector3(s, 1, s)), (pl["pos"] as Vector3) + Vector3.UP * 0.06))
			_marks.set_instance_color(n, pl["color"])
			_marks.set_instance_custom_data(n, Color(3, pl["t"], 0, 0))
			n += 1
		k -= 1
	# Build ghost. A wall line shows every section, joined up as it will be.
	var line := ghost_type == Tables.B_WALL and not ghost_cells.is_empty()
	_ghost.visible = ghost_type >= 0 and not line
	n = _wall_ghosts(n, line)
	if ghost_type >= 0 and not line:
		var size := wd.bc_size[ghost_type]
		var gm: Dictionary = ModelKit.building(ghost_type)
		_ghost_mesh.mesh = gm["hull"]
		var half := float(size) * 0.5
		var gx := ghost_cell.x + half
		var gz := ghost_cell.y + half
		_ghost.position = Vector3(gx, terrain.ground_y(gx, gz), gz)
		_ghost_mat.albedo_color = Color(0.3, 1.0, 0.45, 0.5) if ghost_ok else Color(1.0, 0.25, 0.2, 0.5)
		for yy in range(ghost_cell.y, ghost_cell.y + size):
			for xx in range(ghost_cell.x, ghost_cell.x + size):
				if n >= MARK_N:
					break
				var free := wd.cell_free_for(player_side, ghost_type, xx, yy, ghost_ignore)
				_marks.set_instance_transform(n, Transform3D(Basis.IDENTITY, cell_pos(xx, yy, 0.08)))
				_marks.set_instance_color(n, Color(0.3, 1.0, 0.45, 0.9) if free and ghost_ok else (Color(1.0, 0.8, 0.2, 0.9) if free else Color(1.0, 0.25, 0.2, 0.9)))
				_marks.set_instance_custom_data(n, Color(1, 0, 0, 0))
				n += 1
	_marks.visible_instance_count = n

	# Rally flag of the selected building.
	var show_flag := false
	if sel_bld >= 0 and wd.b_hp[sel_bld] > 0 and wd.b_side[sel_bld] == player_side:
		var t := wd.b_type[sel_bld]
		if t == Tables.B_BARRACKS or t == Tables.B_WORKS:
			show_flag = true
			_flag.position = cell_pos(wd.b_rx[sel_bld], wd.b_ry[sel_bld])
			_flag.set_instance_shader_parameter("team_color", Parties.LIST[wd.s_party[player_side]]["team"])
	_flag.visible = show_flag

	# Bars.
	var sel := {}
	for i in sel_units:
		sel[i] = true
	for i in wd.u_top:
		if wd.u_hp[i] <= 0 or nb >= BAR_N:
			continue
		var v := _uv[i]
		if v == null or not v.root.visible:
			continue
		var full := wd.uc_hp[wd.u_cls[i]]
		if wd.u_hp[i] >= full and not sel.has(i):
			continue
		var frac := float(wd.u_hp[i]) / float(full)
		var bar_w := 0.62 if v.kind == Tables.KIND_VEH else 0.36
		_bars.set_instance_transform(nb, Transform3D(Basis.IDENTITY.scaled(Vector3(bar_w, 1, 0.08)), v.root.position + Vector3.UP * (float(v.model["height"]) + 0.26)))
		_bars.set_instance_color(nb, _hp_color(frac))
		_bars.set_instance_custom_data(nb, Color(2, frac, 0, 0))
		nb += 1
	for b in wd.b_top:
		if wd.b_hp[b] <= 0 or nb >= BAR_N - 2:
			continue
		var v := _bv[b]
		if v == null or not v.root.visible:
			continue
		var type := wd.b_type[b]
		var full := wd.bc_hp[type]
		var size := float(wd.bc_size[type])
		var top := v.root.position + Vector3.UP * (float(v.model["height"]) + 0.3)
		if wd.b_done[b] == 0:
			var frac := float(wd.b_prog[b]) / float(wd.bc_time[type])
			_bars.set_instance_transform(nb, Transform3D(Basis.IDENTITY.scaled(Vector3(0.5 + size * 0.3, 1, 0.12)), top))
			_bars.set_instance_color(nb, Color(1.0, 0.8, 0.25, 1.0))
			_bars.set_instance_custom_data(nb, Color(2, frac, 0, 0))
			nb += 1
		elif wd.b_hp[b] < full or b == sel_bld:
			var frac := float(wd.b_hp[b]) / float(full)
			_bars.set_instance_transform(nb, Transform3D(Basis.IDENTITY.scaled(Vector3(0.5 + size * 0.3, 1, 0.12)), top))
			_bars.set_instance_color(nb, _hp_color(frac))
			_bars.set_instance_custom_data(nb, Color(2, frac, 0, 0))
			nb += 1
		if wd.b_side[b] == player_side and wd.b_paid[b] != 0 and not wd.b_queue[b].is_empty():
			var item := wd.b_queue[b][0]
			var need: int = int(Tables.RESEARCH[item - 100]["time"]) if item >= 100 else wd.uc_time[item]
			_bars.set_instance_transform(nb, Transform3D(Basis.IDENTITY.scaled(Vector3(0.5 + size * 0.3, 1, 0.09)), top + Vector3.UP * 0.16))
			_bars.set_instance_color(nb, Color(0.35, 0.8, 1.0, 1.0))
			_bars.set_instance_custom_data(nb, Color(2, float(wd.b_work[b]) / float(need), 0, 0))
			nb += 1
	_bars.visible_instance_count = nb


## Dotted outlines on the ground: red for a weapon's reach, white for how
## far the building sees, green for a repair depot's reach, blue for the
## ground a High Command lets you build on.
# --- Lines on the ground: build area, reach, sight -------------------------

## What to outline on the ground right now. Your buildable ground shows
## while you place a building, or with a High Command or Command Post
## selected. A selected defence, or one being placed, shows its weapon
## reach (red) and how far it sees (white); a repair depot its reach
## (green). The mesh is rebuilt only when any of that changes.
func _update_outline() -> void:
	var wd := world
	var show_area := ghost_type >= 0
	var sel_type := -1
	if sel_bld >= 0 and wd.b_hp[sel_bld] > 0 and wd.b_side[sel_bld] == player_side:
		sel_type = wd.b_type[sel_bld]
		if sel_type == Tables.B_HQ or sel_type == Tables.B_POST:
			show_area = true
	var area := _area_signature() if show_area else ""
	var key := "%s|%d|%d|%d,%d|%d|%d" % [area, sel_bld if sel_type >= 0 else -1, ghost_type, ghost_cell.x, ghost_cell.y,
		wd.s_mods[player_side][Tables.M_DEF_RANGE], wd.b_gen[sel_bld] if sel_bld >= 0 else 0]
	if key == _outline_key:
		return
	_outline_key = key
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	var uvs := PackedVector2Array()
	if show_area:
		_area_mesh(verts, cols, uvs)
	if sel_type >= 0 and sel_type != Tables.B_HQ and sel_type != Tables.B_POST:
		var half := float(wd.bc_size[sel_type]) * 0.5
		_reach_lines(verts, cols, uvs, sel_type, Vector2(wd.b_x[sel_bld] + half, wd.b_y[sel_bld] + half))
	if ghost_type >= 0:
		var ghalf := float(wd.bc_size[ghost_type]) * 0.5
		_reach_lines(verts, cols, uvs, ghost_type, Vector2(ghost_cell.x + ghalf, ghost_cell.y + ghalf))
	if verts.is_empty():
		_outline.mesh = null
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_outline.mesh = mesh


## Where the player's High Command and Command Posts stand; the build area
## is worked out again only when this changes.
func _area_signature() -> String:
	var wd := world
	var parts: PackedStringArray = []
	for b in wd.b_top:
		if wd.b_hp[b] > 0 and wd.b_side[b] == player_side and wd.b_done[b] != 0 and (wd.b_type[b] == Tables.B_HQ or wd.b_type[b] == Tables.B_POST):
			parts.append("%d:%d:%d" % [wd.b_type[b], wd.b_x[b], wd.b_y[b]])
	var sig := ",".join(parts)
	if sig != _area_key:
		_area_key = sig
		_area_cells.clear()
		for b in wd.b_top:
			if wd.b_hp[b] <= 0 or wd.b_side[b] != player_side or wd.b_done[b] == 0:
				continue
			var r := 0
			if wd.b_type[b] == Tables.B_HQ:
				r = Tables.BUILD_RADIUS
			elif wd.b_type[b] == Tables.B_POST:
				r = Tables.POST_BUILD_RADIUS
			else:
				continue
			var size := wd.bc_size[wd.b_type[b]]
			for y in range(maxi(0, wd.b_y[b] - r), mini(wd.h, wd.b_y[b] + size + r)):
				for x in range(maxi(0, wd.b_x[b] - r), mini(wd.w, wd.b_x[b] + size + r)):
					_area_cells[Vector2i(x, y)] = true
	return sig


## The build area: a faint tint over every buildable cell and one outline
## round the whole of it, however many command buildings it is made of.
func _area_mesh(verts: PackedVector3Array, cols: PackedColorArray, uvs: PackedVector2Array) -> void:
	var fill := Color(0.35, 0.75, 1.0, 0.07)
	var line := Color(0.45, 0.85, 1.0, 0.85)
	for c: Vector2i in _area_cells:
		var y := terrain.ground_y(c.x + 0.5, c.y + 0.5) + 0.05
		var p0 := Vector3(c.x, y, c.y)
		var p1 := Vector3(c.x + 1, y, c.y)
		var p2 := Vector3(c.x + 1, y, c.y + 1)
		var p3 := Vector3(c.x, y, c.y + 1)
		for q: Vector3 in [p0, p1, p2, p0, p2, p3]:
			verts.append(q)
			cols.append(fill)
			uvs.append(Vector2(0, 0.5))
	var edges: Array = []
	for c: Vector2i in _area_cells:
		if not _area_cells.has(c + Vector2i(0, -1)):
			edges.append([Vector2(c.x, c.y), Vector2(c.x + 1, c.y)])
		if not _area_cells.has(c + Vector2i(0, 1)):
			edges.append([Vector2(c.x, c.y + 1), Vector2(c.x + 1, c.y + 1)])
		if not _area_cells.has(c + Vector2i(-1, 0)):
			edges.append([Vector2(c.x, c.y), Vector2(c.x, c.y + 1)])
		if not _area_cells.has(c + Vector2i(1, 0)):
			edges.append([Vector2(c.x + 1, c.y), Vector2(c.x + 1, c.y + 1)])
	for pass_i in 2:
		for e: Array in edges:
			if pass_i == 0:
				_ribbon(verts, cols, uvs, e[0], e[1], 0.2, Color(0, 0, 0, 0.3), true)
			else:
				_ribbon(verts, cols, uvs, e[0], e[1], 0.09, line, true)


func _reach_lines(verts: PackedVector3Array, cols: PackedColorArray, uvs: PackedVector2Array, type: int, centre: Vector2) -> void:
	var wd := world
	var wid := wd.bc_weapon[type]
	if wid >= 0:
		var r := float(wd.wp_range[wid] + wd.s_mods[player_side][Tables.M_DEF_RANGE])
		_circle(verts, cols, uvs, centre, sqrt(r * r + r) + 0.5, Color(1.0, 0.36, 0.26, 0.9))
	var sight := float(wd.bc_sight[type])
	if sight >= 2.0 and type != Tables.B_HQ and type != Tables.B_POST:
		_circle(verts, cols, uvs, centre, sqrt(sight * sight + sight) + 0.5, Color(1, 1, 1, 0.55))
	if type == Tables.B_DEPOT:
		var r2 := float(Tables.REPAIR_RADIUS) + 0.5
		var size := float(wd.bc_size[type])
		var c := Vector2(centre.x - size * 0.5 + 0.5, centre.y - size * 0.5 + 0.5)
		var pts: Array[Vector2] = [c + Vector2(-r2, -r2), c + Vector2(r2, -r2), c + Vector2(r2, r2), c + Vector2(-r2, r2)]
		for pass_i in 2:
			for k in 4:
				_ribbon(verts, cols, uvs, pts[k], pts[(k + 1) % 4], 0.2 if pass_i == 0 else 0.09, Color(0, 0, 0, 0.3) if pass_i == 0 else Color(0.45, 1.0, 0.55, 0.9), true)


func _circle(verts: PackedVector3Array, cols: PackedColorArray, uvs: PackedVector2Array, c: Vector2, r: float, color: Color) -> void:
	var count := clampi(int(r * 9.0), 40, 200)
	for pass_i in 2:
		for k in count:
			var a0 := TAU * float(k) / float(count)
			var a1 := TAU * float(k + 1) / float(count)
			_ribbon(verts, cols, uvs, c + Vector2(cos(a0), sin(a0)) * r, c + Vector2(cos(a1), sin(a1)) * r,
				0.2 if pass_i == 0 else 0.09, Color(0, 0, 0, 0.3) if pass_i == 0 else color, false)


## A strip of line on the ground from a to b, following the terrain. With
## extend, it reaches half its width past each end, so corners close.
func _ribbon(verts: PackedVector3Array, cols: PackedColorArray, uvs: PackedVector2Array, a: Vector2, b: Vector2, width: float, color: Color, extend: bool) -> void:
	var d := b - a
	var length := d.length()
	if length < 0.001:
		return
	var along := d / length
	if extend:
		a -= along * width * 0.5
		b += along * width * 0.5
		length += width
	var side := Vector2(-along.y, along.x) * width * 0.5
	var steps := maxi(1, int(ceil(length / 0.5)))
	for k in steps:
		var p := a.lerp(b, float(k) / float(steps))
		var q := a.lerp(b, float(k + 1) / float(steps))
		var yp := terrain.ground_y(clampf(p.x, 0.0, world.w - 0.01), clampf(p.y, 0.0, world.h - 0.01)) + 0.07
		var yq := terrain.ground_y(clampf(q.x, 0.0, world.w - 0.01), clampf(q.y, 0.0, world.h - 0.01)) + 0.07
		var v0 := Vector3(p.x - side.x, yp, p.y - side.y)
		var v1 := Vector3(p.x + side.x, yp, p.y + side.y)
		var v2 := Vector3(q.x + side.x, yq, q.y + side.y)
		var v3 := Vector3(q.x - side.x, yq, q.y - side.y)
		for item: Array in [[v0, 0.0], [v1, 1.0], [v2, 1.0], [v0, 0.0], [v2, 1.0], [v3, 0.0]]:
			verts.append(item[0])
			cols.append(color)
			uvs.append(Vector2(0, item[1]))


## The preview of a wall line: each planned section joined up as it will
## be, plus the existing walls it joins shown with their new runs, so the
## preview meets the finished wall without a gap. Only cells that cannot be
## built (red) or cannot be paid for (amber) get a marker.
func _wall_ghosts(n: int, show: bool) -> int:
	var wd := world
	var cells: Array[Vector2i] = []
	var planned := {}
	if show:
		for c in ghost_cells:
			if wd.place_error(player_side, Tables.B_WALL, c.x, c.y) == "" or wd.s_money[player_side] < wd.bc_cost[Tables.B_WALL]:
				planned[c] = true
		for c in ghost_cells:
			cells.append(c)
		# Existing walls next to the line, which will grow a run towards it.
		for c in ghost_cells:
			if not planned.has(c):
				continue
			for d in WallKit.DIRS:
				var q: Vector2i = c + d
				if q.x < 0 or q.y < 0 or q.x >= wd.w or q.y >= wd.h or planned.has(q) or cells.has(q):
					continue
				var o := wd.occ_bld[q.y * wd.w + q.x]
				if o != 0 and wd.b_type[o - 1] == Tables.B_WALL and wd.b_side[o - 1] == player_side:
					cells.append(q)
	var want := cells.size()
	while _ghost_walls.size() < want:
		var g := MeshInstance3D.new()
		g.material_override = _ghost_mat
		g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(g)
		_ghost_walls.append(g)
	for k in _ghost_walls.size():
		_ghost_walls[k].visible = k < want
	if want == 0:
		return n
	var side := player_side
	var is_wall := func(x: int, y: int) -> bool:
		if planned.has(Vector2i(x, y)):
			return true
		if x < 0 or y < 0 or x >= wd.w or y >= wd.h:
			return false
		var o := wd.occ_bld[y * wd.w + x]
		return o != 0 and wd.b_type[o - 1] == Tables.B_WALL and wd.b_side[o - 1] == side
	var is_friend := func(x: int, y: int) -> bool:
		if x < 0 or y < 0 or x >= wd.w or y >= wd.h:
			return false
		var o := wd.occ_bld[y * wd.w + x]
		return o != 0 and wd.b_side[o - 1] == side
	var money := wd.s_money[side]
	var cost := wd.bc_cost[Tables.B_WALL]
	_ghost_mat.albedo_color = Color(0.3, 1.0, 0.45, 0.42)
	for k in want:
		var c := cells[k]
		var g := _ghost_walls[k]
		var existing := k >= ghost_cells.size()
		var ok := existing or wd.place_error(side, Tables.B_WALL, c.x, c.y) == ""
		if ok and not existing:
			money -= cost
		var paid := ok and money >= 0
		g.visible = ok
		if ok:
			g.mesh = WallKit.mesh(WallKit.mask_for(c.x, c.y, is_wall, is_friend) | _wall_armour(side))
			var p := cell_pos(c.x, c.y)
			p.y = _wall_height(c, is_wall) + (0.004 if existing else 0.0)
			g.position = p
			g.scale = Vector3(1.02, 1.01, 1.02) if existing else Vector3.ONE
		if (not paid) and n < MARK_N:
			_marks.set_instance_transform(n, Transform3D(Basis.IDENTITY, cell_pos(c.x, c.y, 0.08)))
			_marks.set_instance_color(n, Color(1.0, 0.8, 0.2, 0.9) if ok else Color(1.0, 0.25, 0.2, 0.9))
			_marks.set_instance_custom_data(n, Color(1, 0, 0, 0))
			n += 1
	return n


func _hp_color(frac: float) -> Color:
	if frac > 0.6:
		return Color(0.3, 0.95, 0.35, 1.0)
	if frac > 0.3:
		return Color(1.0, 0.8, 0.2, 1.0)
	return Color(1.0, 0.25, 0.2, 1.0)
