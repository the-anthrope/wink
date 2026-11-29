class_name Fx
extends Node3D
## Smoke, fire, sparks, tracers, flying shells, flashes, debris, blast marks
## and the look of wrecks. Particles are stateless: a particle is written
## once into a MultiMesh slot and the shader moves it, so a big fight costs
## the CPU almost nothing. Debris flies, lands and lies the same way. The
## pictures the particles are cut from are made by assets/fx/make_fx.py.

const SMOKE_N := 2400
const FLAME_N := 640
const GLOW_N := 1024
const TRACER_N := 256
const SCORCH_N := 96
const TRACK_N := 2400
const DEBRIS_N := 1024

## Particle kinds, as particle.gdshader draws them.
const K_SMOKE := 0.0
const K_FIREBALL := 1.0
const K_FLAME := 2.0
const K_SPARK := 3.0
const K_FLASH := 4.0
const K_GLOW := 5.0
const K_CLOD := 6.0
const K_STAR := 7.0

const SPARK_COL := Color(1.0, 0.7, 0.32, 1.0)
const EMBER_COL := Color(1.0, 0.5, 0.15, 0.9)

var now: float = 0.0
var shake: float = 0.0  ## Read and cleared by the camera each frame.
var focus: Vector3 = Vector3.ZERO  ## Where the camera looks, for shake falloff.

var _smoke: MultiMesh
var _flame: MultiMesh
var _glow: MultiMesh
var _tracers: MultiMesh
var _scorch: MultiMesh
var _tracks: MultiMesh
var _debris: MultiMesh
var _smoke_i := 0
var _flame_i := 0
var _glow_i := 0
var _tracer_i := 0
var _scorch_i := 0
var _track_i := 0
var _debris_i := 0
var _mats: Array[ShaderMaterial] = []
var _pmats: Array[ShaderMaterial] = []
var _noise: NoiseTexture2D
var _puffs: Array[Dictionary] = []
var _fog_pool: Array[FogVolume] = []
var _lights: Array[OmniLight3D] = []
var _light_i := 0
var _shots: Array[Dictionary] = []
var _shot_pool: Dictionary = {"shell": [], "rocket": []}
var _emitters: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()
var _sun_found := false

static var _wreck_mat: ShaderMaterial


func _ready() -> void:
	_rng.seed = 99
	var fnl := FastNoiseLite.new()
	fnl.frequency = 0.012
	fnl.fractal_octaves = 5
	_noise = NoiseTexture2D.new()
	_noise.width = 256
	_noise.height = 256
	_noise.seamless = true
	_noise.generate_mipmaps = true
	_noise.noise = fnl
	var base: Shader = load("res://view/shaders/particle.gdshader")
	var add_shader := Shader.new()
	add_shader.code = base.code.replace("blend_mix", "blend_add")
	_smoke = _make(SMOKE_N, base, 0.0, QuadMesh.new(), 1, true)
	_flame = _make(FLAME_N, base, 0.0, QuadMesh.new(), 2, true)
	_glow = _make(GLOW_N, add_shader, 1.0, QuadMesh.new(), 3, true)
	for i in 3:
		var m := _mats[i]
		m.set_shader_parameter("smoke_tex", load("res://assets/fx/smoke.png"))
		m.set_shader_parameter("fire_tex", load("res://assets/fx/fireball.png"))
		m.set_shader_parameter("flame_tex", load("res://assets/fx/flame.png"))
		m.set_shader_parameter("flash_tex", load("res://assets/fx/flash.png"))
		_pmats.append(m)
	_tracers = _make(TRACER_N, load("res://view/shaders/tracer.gdshader"), 0.0, QuadMesh.new(), 4)
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE
	_scorch = _make(SCORCH_N, load("res://view/shaders/marker.gdshader"), 0.0, plane, 0, true)
	_mats[_mats.size() - 1].set_shader_parameter("decal_tex", load("res://assets/fx/crater.png"))
	for i in SCORCH_N:
		_scorch.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3.ZERO))
	_tracks = _make(TRACK_N, load("res://view/shaders/track.gdshader"), 0.0, plane, 0, true)
	for i in TRACK_N:
		_tracks.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3.ZERO))
		_tracks.set_instance_custom_data(i, Color(-1000.0, 1.0, 0.0, 0.0))
	var dsh := Shader.new()
	dsh.code = DEBRIS_SHADER
	_debris = _make(DEBRIS_N, dsh, 0.0, _chunk_mesh(), 0, true)
	(get_child(get_child_count() - 1) as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	for i in DEBRIS_N:
		_debris.set_instance_transform(i, Transform3D(Basis(Vector3.ZERO, Vector3.ONE * 0.01, Vector3(-100.0, 0.0, 0.0)), Vector3(0, -50, 0)))
	for i in 5:
		var l := OmniLight3D.new()
		l.light_energy = 0.0
		l.omni_range = 5.0
		l.light_color = Color(1.0, 0.7, 0.38)
		l.shadow_enabled = false
		add_child(l)
		_lights.append(l)


func _make(count: int, shader: Shader, additive: float, mesh: Mesh, priority: int, custom: bool = false) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = custom
	mm.mesh = mesh
	mm.instance_count = count
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("additive", additive)
	mat.set_shader_parameter("noise_tex", _noise)
	mat.render_priority = priority
	_mats.append(mat)
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.custom_aabb = AABB(Vector3(-40, -10, -40), Vector3(200, 60, 200))
	add_child(mmi)
	return mm


## One lump of broken stuff, a unit across; each piece of debris scales it.
func _chunk_mesh() -> ArrayMesh:
	var mb := MeshBuilder.new()
	mb.bbox(Vector3.ZERO, Vector3.ONE, MeshBuilder.fixed(1.0, 1.0, 1.0), 0.14, Vector2(0.72, 0.86), Vector3(0.12, 0.0, -0.08))
	return mb.build()


func _find_sun() -> void:
	var found := get_tree().root.find_children("*", "DirectionalLight3D", true, false)
	if found.is_empty():
		_sun_found = now > 3.0
		return
	_sun_found = true
	var sun := found[0] as DirectionalLight3D
	var to_sun := sun.global_transform.basis.z.normalized()
	var col := sun.light_color
	for m in _pmats:
		m.set_shader_parameter("sun_dir", to_sun)
		m.set_shader_parameter("sun_col", Vector3(col.r, col.g, col.b) * 1.12)


func _process(dt: float) -> void:
	now += dt
	if not _sun_found:
		_find_sun()
	for m in _mats:
		m.set_shader_parameter("now", now)
	for l in _lights:
		if l.light_energy > 0.0:
			l.light_energy = maxf(0.0, l.light_energy - dt * 22.0)
	_update_shots()
	_update_clouds(dt)
	_update_emitters()


func _update_shots() -> void:
	var i := _shots.size() - 1
	while i >= 0:
		var s := _shots[i]
		var t: float = (now - float(s["t0"])) / float(s["dur"])
		var node: MeshInstance3D = s["node"]
		if t >= 1.0:
			node.visible = false
			_shot_pool[s["key"]].append(node)
			_shots.remove_at(i)
		else:
			var from: Vector3 = s["from"]
			var to: Vector3 = s["to"]
			var arc: float = s["arc"]
			var p := from.lerp(to, t) + Vector3.UP * arc * 4.0 * t * (1.0 - t)
			var t2 := t + 0.02
			var p2 := from.lerp(to, t2) + Vector3.UP * arc * 4.0 * t2 * (1.0 - t2)
			node.position = p
			var fly := p2 - p
			if fly.length_squared() > 0.000001:
				node.look_at(p - fly, Vector3.UP if absf(fly.normalized().y) < 0.98 else Vector3.RIGHT)
			if s["trail"]:
				# Exhaust: a hot flare at the nozzle every frame, and smoke laid
				# down by distance flown (not by frame), so the trail is one
				# unbroken, swelling, tearing ribbon whatever the frame rate.
				var back := -fly.normalized()
				if now >= float(s["next"]):
					s["next"] = now + 0.03
					flash(p + back * 0.12, back, 0.06, 2.2, 0.07, Color(1.0, 0.85, 0.6, 0.9))
				var last: Vector3 = s.get("last", from)
				var gap := 0.055
				var run := last.distance_to(p)
				var n := 0
				while run >= gap and n < 16:
					last = last.move_toward(p, gap)
					run -= gap
					n += 1
					# Small soft puffs laid close along the flight, thin at the
					# rocket, swelling and thinning behind it.
					var g := _rng.randf_range(0.62, 0.78)
					_emit(_smoke, _smoke_i, last + back * 0.1, _rv(0.05, 0.07), 0.055, _rng.randf_range(0.1, 0.16), _rng.randf_range(0.8, 1.2),
						Color(g, g * 0.98, g * 0.95, _rng.randf_range(0.2, 0.28)), 0.06, 1.0, K_SMOKE, 0.0, 0.0)
					_smoke_i = (_smoke_i + 1) % SMOKE_N
				s["last"] = last
		i -= 1


func _update_clouds(dt: float) -> void:
	var i := _puffs.size() - 1
	while i >= 0:
		var pf := _puffs[i]
		var k: float = (now - float(pf["t0"])) / float(pf["life"])
		var node: FogVolume = pf["node"]
		if k >= 1.0:
			node.visible = false
			_fog_pool.append(node)
			_puffs.remove_at(i)
		else:
			var grow: float = float(pf["size"]) * (0.55 + 0.6 * sqrt(k))
			node.size = Vector3(grow, grow * float(pf["tall"]), grow)
			node.position.y += dt * 0.2
			(node.material as FogMaterial).density = float(pf["density"]) * (1.0 - k) * minf(1.0, k * 6.0)
		i -= 1


func _update_emitters() -> void:
	var i := _emitters.size() - 1
	while i >= 0:
		var e := _emitters[i]
		var age := now - float(e["t0"])
		var fire_s: float = e["fire"]
		var smoke_s: float = e["smoke"]
		if age >= smoke_s and age >= fire_s:
			_emitters.remove_at(i)
			i -= 1
			continue
		var pos: Vector3 = e["pos"]
		var size: float = e["size"]
		var spots: Array = e["spots"]
		var burning := clampf(1.0 - age / fire_s, 0.0, 1.0) if fire_s > 0.0 else 0.0
		# Fire dies down in its last third rather than going out at once.
		var blaze := minf(1.0, burning * 3.0)
		if blaze > 0.0 and now >= float(e["nflame"]):
			e["nflame"] = now + lerpf(0.16, 0.045, blaze)
			var at := pos
			if not spots.is_empty():
				at += spots[_rng.randi() % spots.size()]
			at += Vector3(_rng.randf_range(-1.0, 1.0), 0.0, _rng.randf_range(-1.0, 1.0)) * size * 0.15
			var fs := size * _rng.randf_range(0.22, 0.42) * (0.45 + 0.55 * blaze)
			var lean := Vector3(0.22 + _rng.randf_range(-0.1, 0.1), _rng.randf_range(0.15, 0.4), 0.08 + _rng.randf_range(-0.1, 0.1))
			if _rng.randf() < 0.5:
				# A broad low root of fire...
				_emit(_flame, _flame_i, at, lean * 0.5, fs * 1.0, fs * 1.2, _rng.randf_range(0.4, 0.7), Color(1, 1, 1, 0.95), 0.3, 1.5, K_FLAME, 1.2, 0.65 + 0.35 * blaze)
				_flame_i = (_flame_i + 1) % FLAME_N
			else:
				# ...and tongues licking up out of it.
				flame(at + Vector3(_rng.randf_range(-0.04, 0.04), 0.0, _rng.randf_range(-0.04, 0.04)), lean, fs * 0.45, fs * 0.7, _rng.randf_range(0.35, 0.65), 0.45 + 0.35 * blaze)
			if _rng.randf() < 0.22:
				spark(at + Vector3.UP * 0.1, Vector3(_rng.randf_range(-0.3, 0.3), _rng.randf_range(0.8, 1.6), _rng.randf_range(-0.3, 0.3)), 0.014,
					_rng.randf_range(0.9, 1.5), EMBER_COL, 0.4, 1.2, 0.6)
		var thin := clampf(age / maxf(smoke_s, 0.01), 0.0, 1.0)
		if age < smoke_s and now >= float(e["next"]):
			e["next"] = now + lerpf(0.08, 0.4, thin)
			# Smoke goes from black over the fire to a thin grey wisp.
			var dark := lerpf(0.07, 0.3, thin) + _rng.randf_range(-0.02, 0.02)
			var a := lerpf(0.5, 0.12, thin) * _rng.randf_range(0.7, 1.1)
			var at2 := pos + Vector3(_rng.randf_range(-1.0, 1.0), 0.0, _rng.randf_range(-1.0, 1.0)) * size * 0.2
			if not spots.is_empty() and _rng.randf() < 0.6:
				at2 += spots[_rng.randi() % spots.size()]
			var s1 := size * _rng.randf_range(1.2, 2.2) * lerpf(1.0, 0.7, thin)
			_emit(_smoke, _smoke_i, at2, Vector3(_rng.randf_range(-0.1, 0.12), _rng.randf_range(0.7, 1.0), _rng.randf_range(-0.1, 0.1)),
				size * 0.4, s1, _rng.randf_range(3.2, 4.4), Color(dark, dark * 0.97, dark * 0.93, a), 0.1, 0.45, K_SMOKE, 0.0, blaze)
			_smoke_i = (_smoke_i + 1) % SMOKE_N
		i -= 1


# --- Writing particles -------------------------------------------------------

func _emit(mm: MultiMesh, idx: int, pos: Vector3, vel: Vector3, size0: float, size1: float, life: float, color: Color, lift: float,
		drag: float, kind: float, stretch: float, heat: float, delay: float = 0.0) -> void:
	mm.set_instance_transform(idx, Transform3D(Basis(vel, Vector3(size0, size1, lift), Vector3(now + delay, life, drag)), pos))
	mm.set_instance_color(idx, color)
	mm.set_instance_custom_data(idx, Color(kind, stretch, _rng.randf(), heat))


## A lit puff: smoke and dust. heat lights its underside from a fire below;
## stretch draws it along its flight (spray).
func puff(pos: Vector3, vel: Vector3, size0: float, size1: float, life: float, color: Color, lift: float = 0.0, drag: float = 1.5,
		heat: float = 0.0, stretch: float = 0.0, delay: float = 0.0) -> void:
	_emit(_smoke, _smoke_i, pos, vel, size0, size1, life, color, lift, drag, K_SMOKE, stretch, heat, delay)
	_smoke_i = (_smoke_i + 1) % SMOKE_N


## A bright additive blob. Small fast ones are drawn as sparks.
func glow(pos: Vector3, vel: Vector3, size0: float, size1: float, life: float, color: Color, lift: float = 0.0, drag: float = 1.5) -> void:
	if size0 <= 0.1 and vel.length_squared() > 0.36:
		spark(pos, vel, maxf(size0 * 0.4, 0.012), life, color, lift, drag)
		return
	_emit(_glow, _glow_i, pos, vel, size0, size1, life, color, lift, drag, K_GLOW, 0.0, 0.0)
	_glow_i = (_glow_i + 1) % GLOW_N


## A hot streak along its flight.
func spark(pos: Vector3, vel: Vector3, width: float, life: float, color: Color = SPARK_COL, lift: float = -9.0, drag: float = 0.6,
		stretch: float = 1.4, delay: float = 0.0) -> void:
	_emit(_glow, _glow_i, pos, vel, width, width * 0.7, life, color, lift, drag, K_SPARK, stretch, 0.0, delay)
	_glow_i = (_glow_i + 1) % GLOW_N


## A rolling ball of burning gas that cools to smoke. tint is its smoke.
func fireball(pos: Vector3, vel: Vector3, size0: float, size1: float, life: float, heat: float = 1.0,
		tint: Color = Color(0.32, 0.3, 0.28, 1.0), delay: float = 0.0, lift: float = 0.3) -> void:
	_emit(_flame, _flame_i, pos, vel, size0, size1, life, tint, lift, 2.2, K_FIREBALL, 0.0, heat, delay)
	_flame_i = (_flame_i + 1) % FLAME_N


## A tongue of flame standing on pos, leaning with vel.
func flame(pos: Vector3, vel: Vector3, size0: float, size1: float, life: float, heat: float = 1.0) -> void:
	_emit(_flame, _flame_i, pos, vel, size0, size1, life, Color(1, 1, 1, 0.95), 0.6, 1.5, K_FLAME, 2.0, heat)
	_flame_i = (_flame_i + 1) % FLAME_N


## A muzzle flash: a cone of flame along dir, its base on pos.
func flash(pos: Vector3, dir: Vector3, width: float, length: float, life: float, color: Color = Color(1, 1, 1, 1)) -> void:
	_emit(_glow, _glow_i, pos, dir.normalized(), width, width * 1.15, life, color, 0.0, 60.0, K_FLASH, length, 0.0)
	_glow_i = (_glow_i + 1) % GLOW_N


## A clod of earth, chip of stone or drop of water, falling.
func clod(pos: Vector3, vel: Vector3, size: float, life: float, color: Color, lift: float = -9.8, drag: float = 0.4, delay: float = 0.0) -> void:
	_emit(_smoke, _smoke_i, pos, vel, size, size * 0.9, life, color, lift, drag, K_CLOD, 0.08, 0.0, delay)
	_smoke_i = (_smoke_i + 1) % SMOKE_N


## A solid piece of debris: flies, spins, lands on ground_y and lies there
## until it fades. heat makes it glow and cool; metal makes it shine.
func debris(pos: Vector3, vel: Vector3, size: Vector3, color: Color, life: float, ground_y: float, heat: float = 0.0, spin: float = 9.0,
		delay: float = 0.0, metal: float = 0.0) -> void:
	_debris.set_instance_transform(_debris_i, Transform3D(Basis(vel, size, Vector3(now + delay, life, spin)), pos))
	_debris.set_instance_color(_debris_i, color)
	_debris.set_instance_custom_data(_debris_i, Color(ground_y, _rng.randf(), heat, metal))
	_debris_i = (_debris_i + 1) % DEBRIS_N


func tracer(from: Vector3, to: Vector3, dur: float, color: Color, width: float = 0.03, streak: float = 0.6, delay: float = 0.0) -> void:
	_tracers.set_instance_transform(_tracer_i, Transform3D(Basis(to - from, Vector3(width, streak, 0), Vector3(now + delay, maxf(dur, 0.04), 0)), from))
	_tracers.set_instance_color(_tracer_i, color)
	_tracer_i = (_tracer_i + 1) % TRACER_N


func light(pos: Vector3, energy: float, radius: float) -> void:
	var l := _lights[_light_i]
	_light_i = (_light_i + 1) % _lights.size()
	l.position = pos + Vector3.UP * 0.5
	l.light_energy = energy
	l.omni_range = radius


## A blast mark: a scorched bowl with the ground's own soil thrown out
## around it. It fades back into the ground over `life` seconds.
func scorch(pos: Vector3, size: float, soil_col: Color = Color(0.27, 0.21, 0.14), life: float = 45.0, strength: float = 0.9) -> void:
	var b := Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(size, 1.0, size))
	_scorch.set_instance_transform(_scorch_i, Transform3D(b, pos + Vector3.UP * (0.055 + 0.002 * float(_scorch_i % 5))))
	_scorch.set_instance_color(_scorch_i, Color(soil_col.r, soil_col.g, soil_col.b, strength))
	_scorch.set_instance_custom_data(_scorch_i, Color(4.0, now, life, float(_rng.randi() % 2)))
	_scorch_i = (_scorch_i + 1) % SCORCH_N


func _rv(spread: float, up: float) -> Vector3:
	return Vector3(_rng.randf_range(-spread, spread), _rng.randf_range(up * 0.3, up), _rng.randf_range(-spread, spread))


## A direction in a cone around straight up; open = 0 straight up, 1 flat.
func _cone(open: float) -> Vector3:
	var a := _rng.randf() * TAU
	var r := sqrt(_rng.randf()) * open
	return Vector3(cos(a) * r, 1.0, sin(a) * r).normalized()


func add_shake(pos: Vector3, amount: float) -> void:
	var d := pos.distance_to(focus)
	shake = maxf(shake, amount * clampf(1.0 - d / 22.0, 0.0, 1.0))


## What a kind of ground throws up: [clods, dust, soil for blast marks].
static func soil(terrain: int) -> Array:
	match terrain:
		Tables.T_ROAD:
			return [Color(0.36, 0.29, 0.2), Color(0.68, 0.6, 0.47), Color(0.4, 0.33, 0.24)]
		Tables.T_MUD:
			return [Color(0.11, 0.08, 0.05), Color(0.36, 0.3, 0.22), Color(0.12, 0.09, 0.06)]
		Tables.T_WATER, Tables.T_FORD:
			return [Color(0.8, 0.86, 0.9), Color(0.85, 0.9, 0.94), Color(0.2, 0.2, 0.2)]
		Tables.T_RUBBLE, Tables.T_BRIDGE:
			return [Color(0.42, 0.41, 0.39), Color(0.64, 0.63, 0.6), Color(0.34, 0.33, 0.31)]
		Tables.T_ROCK:
			return [Color(0.4, 0.39, 0.37), Color(0.62, 0.6, 0.57), Color(0.34, 0.33, 0.31)]
		_:
			return [Color(0.2, 0.15, 0.1), Color(0.55, 0.48, 0.37), Color(0.25, 0.19, 0.12)]


# --- Weapons -----------------------------------------------------------------

## A shot leaves a barrel: a cone of flame along it, a star seen end-on,
## and for heavy guns a ring of blast smoke and dust off the ground.
func muzzle(pos: Vector3, dir: Vector3, s: float) -> void:
	var d := dir.normalized()
	flash(pos, d, (0.06 + 0.035 * s) * s, 2.6, 0.055 + 0.025 * s, Color(1.0, 0.95, 0.85, 1.0))
	if s >= 0.6:
		_emit(_glow, _glow_i, pos + d * 0.03, Vector3.ZERO, 0.13 * s, 0.18 * s, 0.05, Color(1.0, 0.9, 0.75, 0.9), 0.0, 1.0, K_STAR, 0.0, 0.0)
		_glow_i = (_glow_i + 1) % GLOW_N
	if s >= 1.0:
		# Blast smoke rolls out of the muzzle and around it.
		fireball(pos + d * 0.12, d * 1.4, 0.08 * s, 0.2 * s, 0.32, 0.65, Color(0.6, 0.58, 0.55, 0.9))
		var side := d.cross(Vector3.UP).normalized()
		for k in 5:
			var out := (d * _rng.randf_range(0.4, 1.6) + side * _rng.randf_range(-1.4, 1.4) + Vector3.UP * _rng.randf_range(0.0, 0.4))
			puff(pos + d * 0.1, out * 1.3 * s, 0.05 * s, 0.32 * s, _rng.randf_range(0.9, 1.5), Color(0.74, 0.71, 0.66, 0.32), 0.15, 3.0)
		for k in 4:
			var a := _rng.randf() * TAU
			puff(Vector3(pos.x, pos.y - 0.22, pos.z) + d * 0.2, Vector3(cos(a), 0.1, sin(a)) * 1.6 + d * 1.2, 0.08, 0.3 * s, 1.1, Color(0.6, 0.53, 0.42, 0.25), 0.05, 3.5)
		light(pos, 2.2 * s, 3.0 + s)
	elif s >= 0.6:
		puff(pos + d * 0.08, d * 0.8 + _rv(0.2, 0.2), 0.03, 0.16 * s, 0.6, Color(0.72, 0.7, 0.66, 0.22), 0.1, 3.0)


## A bullet strikes. On armour it sparks; on a wall it chips; on the
## ground it kicks a little column of grit and dust.
func hit_small(pos: Vector3, terrain: int = Tables.T_GRASS, surface: int = 0) -> void:
	if surface == 1:
		for k in 3:
			spark(pos, _rv(2.2, 2.0) + Vector3.UP * 0.5, 0.012, _rng.randf_range(0.12, 0.25), SPARK_COL, -6.0, 1.0, 1.6)
		glow(pos, Vector3.ZERO, 0.07, 0.03, 0.05, Color(1.0, 0.85, 0.6, 1.0))
		puff(pos, _rv(0.15, 0.3), 0.03, 0.12, 0.45, Color(0.45, 0.44, 0.42, 0.3), 0.1, 2.0)
		return
	var col: Array = soil(terrain)
	if surface == 2:
		col = soil(Tables.T_RUBBLE)
	var water := terrain == Tables.T_WATER or terrain == Tables.T_FORD
	var dust: Color = col[1]
	# A spurt of grit straight up off the spot, and a little low fan of dust.
	puff(pos, Vector3(_rng.randf_range(-0.1, 0.1), _rng.randf_range(0.7, 1.1), _rng.randf_range(-0.1, 0.1)), 0.025, 0.1,
		_rng.randf_range(0.3, 0.45), Color(dust.r * 0.8, dust.g * 0.78, dust.b * 0.75, 0.55 if water else 0.45), -0.8, 3.0, 0.0, 0.6)
	var a0 := _rng.randf() * TAU
	puff(pos, Vector3(cos(a0), 0.1, sin(a0)) * 0.5, 0.03, 0.12, 0.5, Color(dust.r * 0.85, dust.g * 0.82, dust.b * 0.78, 0.3), 0.0, 4.0)
	for k in 3:
		clod(pos, _rv(0.6, 1.8) + Vector3.UP * 0.4, _rng.randf_range(0.01, 0.018), 0.45, col[0])


## Kept for older callers.
func impact_small(pos: Vector3) -> void:
	hit_small(pos)


## A shell or rocket bursts on open ground: a brief white flash, a rolling
## fireball that cools to smoke, a cone of soil thrown up and falling back,
## a ring of dust rolling out low, and a fresh blast mark.
func ground_burst(pos: Vector3, s: float, terrain: int = Tables.T_GRASS) -> void:
	var col: Array = soil(terrain)
	var clod_c: Color = col[0]
	var dust_c: Color = col[1]
	if terrain == Tables.T_WATER or terrain == Tables.T_FORD:
		_water_burst(pos, s)
		return
	glow(pos + Vector3.UP * 0.12 * s, Vector3.ZERO, 0.35 * s, 0.22 * s, 0.06, Color(1.0, 0.9, 0.7, 0.85))
	fireball(pos + Vector3.UP * 0.18 * s, Vector3.UP * 0.5 * s, 0.42 * s, 0.75 * s, 0.6 + 0.2 * s, 1.0)
	for k in 2:
		fireball(pos + Vector3(_rng.randf_range(-0.15, 0.15), 0.08, _rng.randf_range(-0.15, 0.15)) * s, _rv(0.9 * s, 1.0 * s), 0.22 * s, 0.45 * s,
			0.45 + 0.1 * s, 0.85, Color(0.32, 0.3, 0.28, 1.0), 0.03 * float(k))
	# Soil thrown up in streaks, clods falling out of it.
	for k in 7:
		var v := _cone(0.55) * _rng.randf_range(2.5, 4.5) * s
		puff(pos + Vector3.UP * 0.05, v, 0.05 * s, 0.2 * s, _rng.randf_range(0.6, 0.9), Color(clod_c.r * 1.3, clod_c.g * 1.3, clod_c.b * 1.3, 0.8), -7.0, 1.2, 0.0, 0.35)
	for k in 12:
		var v := _cone(0.9) * _rng.randf_range(2.0, 5.0) * s
		clod(pos + Vector3.UP * 0.05, v, _rng.randf_range(0.018, 0.04) * s, _rng.randf_range(0.8, 1.3), clod_c)
	for k in 2:
		var v := _cone(1.0) * _rng.randf_range(1.5, 3.5) * s
		debris(pos + Vector3.UP * 0.05, v, Vector3(0.04, 0.03, 0.035) * s * _rng.randf_range(0.7, 1.3), clod_c * 0.7, _rng.randf_range(8.0, 14.0), pos.y, 0.0, 10.0)
	# Dust rolls out along the ground and a pall hangs after.
	for k in 9:
		var a := (float(k) + _rng.randf()) / 9.0 * TAU
		puff(pos + Vector3.UP * 0.06, Vector3(cos(a), 0.12, sin(a)) * _rng.randf_range(2.0, 3.0) * s, 0.1 * s, 0.5 * s, _rng.randf_range(1.0, 1.5),
			Color(dust_c.r * 0.85, dust_c.g * 0.82, dust_c.b * 0.78, 0.32), 0.1, 3.2)
	for k in 3:
		var g := _rng.randf_range(0.26, 0.36)
		puff(pos + Vector3.UP * 0.35 * s, _rv(0.35 * s, 0.7 * s), 0.3 * s, 1.0 * s, _rng.randf_range(2.2, 3.0),
			Color(g, g * 0.97, g * 0.93, 0.4), 0.12, 1.4, 0.0, 0.0, 0.25)
	for k in 6:
		spark(pos + Vector3.UP * 0.1, _cone(0.9) * _rng.randf_range(3.0, 6.0) * s, 0.012, _rng.randf_range(0.25, 0.5))
	scorch(pos, 0.95 * s, col[2], 45.0)
	light(pos, 4.0 * s, 3.0 + 2.0 * s)
	add_shake(pos, 0.25 * s)


func _water_burst(pos: Vector3, s: float) -> void:
	var white := Color(0.85, 0.9, 0.94, 0.7)
	for k in 8:
		puff(pos, _cone(0.3) * _rng.randf_range(2.5, 4.5) * s, 0.06 * s, 0.32 * s, _rng.randf_range(0.8, 1.2), white, -6.0, 0.8, 0.0, 0.4)
	for k in 16:
		clod(pos, _cone(0.7) * _rng.randf_range(2.0, 4.5) * s, _rng.randf_range(0.012, 0.025), 1.0, Color(0.8, 0.87, 0.92, 0.9))
	for k in 7:
		var a := (float(k) + _rng.randf()) / 7.0 * TAU
		puff(pos + Vector3.UP * 0.04, Vector3(cos(a), 0.05, sin(a)) * 1.8 * s, 0.1, 0.45 * s, 1.2, Color(0.88, 0.92, 0.95, 0.4), 0.0, 3.0)
	ground_mark(pos + Vector3.UP * 0.02, Vector3.FORWARD, 1.4 * s, 1.4 * s, Color(0.85, 0.92, 0.95, 0.6), 1.8, 2.0, 1.0)
	add_shake(pos, 0.15 * s)


## A shell bursts against armour or a wall: a white-hot star, a shower of
## sparks, a short fireball and a puff of dark smoke. No mark on the ground.
func armour_burst(pos: Vector3, s: float, concrete: bool = false) -> void:
	_emit(_glow, _glow_i, pos, Vector3.ZERO, 0.22 * s, 0.3 * s, 0.06, Color(1.0, 0.92, 0.8, 1.0), 0.0, 1.0, K_STAR, 0.0, 0.0)
	_glow_i = (_glow_i + 1) % GLOW_N
	fireball(pos, _rv(0.4, 0.6), 0.2 * s, 0.42 * s, 0.45, 0.9, Color(0.24, 0.23, 0.22, 1.0))
	for k in 12:
		spark(pos, (_rv(1.0, 1.0) + Vector3.UP * 0.3).normalized() * _rng.randf_range(3.0, 7.0) * s, 0.013, _rng.randf_range(0.2, 0.45))
	var g := 0.5 if concrete else 0.16
	for k in 2:
		puff(pos + Vector3.UP * 0.05, _rv(0.4, 0.6), 0.1 * s, 0.55 * s, _rng.randf_range(1.4, 2.0), Color(g, g * 0.97, g * 0.94, 0.42), 0.15, 1.6)
	if concrete:
		for k in 5:
			clod(pos, _rv(2.0, 2.5) * s, _rng.randf_range(0.015, 0.03), 0.8, Color(0.5, 0.49, 0.46))
	light(pos, 3.0 * s, 2.5 + 1.5 * s)
	add_shake(pos, 0.12 * s)


## A charge goes off inside a building: a fireball punching out of it,
## lumps of concrete and sheet thrown clear, a puff of dust and smoke.
func structure_blast(pos: Vector3, s: float, ground_y: float) -> void:
	glow(pos, Vector3.ZERO, 0.4 * s, 0.3 * s, 0.06, Color(1.0, 0.88, 0.7, 0.8))
	fireball(pos, Vector3.UP * 0.6 * s, 0.4 * s, 0.75 * s, 0.85, 1.0, Color(0.2, 0.19, 0.18, 1.0))
	for k in 6:
		# Boards, sheet and lumps of wall, thrown out from the charge.
		var pick := _rng.randi() % 3
		var col: Color = [Color(0.2, 0.14, 0.09), Color(0.24, 0.22, 0.2), Color(0.3, 0.29, 0.27)][pick]
		var sz := [Vector3(0.22, 0.02, 0.05), Vector3(0.14, 0.012, 0.1), Vector3(0.08, 0.06, 0.07)][pick] as Vector3
		debris(pos, _cone(1.0) * _rng.randf_range(1.5, 4.0) * s, sz * _rng.randf_range(0.8, 1.3) * s, col, 70.0, ground_y, 0.0, 8.0)
	for k in 8:
		spark(pos, _cone(1.0) * _rng.randf_range(2.5, 6.0) * s, 0.013, _rng.randf_range(0.3, 0.6))
	for k in 3:
		puff(pos, _rv(0.6 * s, 0.8 * s), 0.2 * s, 0.8 * s, _rng.randf_range(1.6, 2.4), Color(0.56, 0.54, 0.5, 0.42), 0.1, 2.0)
	light(pos, 3.5 * s, 4.0 + 2.0 * s)


## Kept for older callers: a burst on open grass.
func explosion(pos: Vector3, s: float) -> void:
	ground_burst(pos, s, Tables.T_GRASS)


## A vehicle blows up. The flash is brief and small; what lasts is the
## fireball rolling up off the hull, plates and parts thrown out glowing,
## a ring of dust off the ground, and a black blast mark under the wreck.
func vehicle_blast(pos: Vector3, s: float, terrain: int, ground_y: float, wreck_s: float = 20.0) -> void:
	var col: Array = soil(terrain)
	var dust_c: Color = col[1]
	glow(pos + Vector3.UP * 0.3, Vector3.ZERO, 0.45 * s, 0.3 * s, 0.06, Color(1.0, 0.85, 0.65, 0.75))
	# One dirty fireball rolls up off the hull...
	fireball(pos + Vector3.UP * 0.35, Vector3.UP * 1.0, 0.6 * s, 0.92 * s, 1.0, 1.0, Color(0.16, 0.15, 0.14, 1.0), 0.0, 0.5)
	fireball(pos + Vector3.UP * 0.3 + _rv(0.12, 0.05), _rv(0.8, 0.8), 0.35 * s, 0.7 * s, 0.75, 0.85, Color(0.16, 0.15, 0.14, 1.0), 0.08)
	# ...into black smoke.
	for k in 2:
		var g := _rng.randf_range(0.08, 0.12)
		puff(pos + Vector3.UP * 0.5 + _rv(0.15, 0.1), _rv(0.25, 0.9), 0.25 * s, 0.7 * s, _rng.randf_range(2.4, 3.0), Color(g, g * 0.97, g * 0.94, 0.42),
			0.15, 1.2, 0.7, 0.0, 0.4 + 0.15 * float(k))
	# A few recognisable plates thrown clear, two of them glowing.
	for k in 6:
		var v := _cone(1.0) * _rng.randf_range(1.5, 4.0) * s
		var sz := Vector3(_rng.randf_range(0.08, 0.16), _rng.randf_range(0.015, 0.03), _rng.randf_range(0.06, 0.12))
		var g := _rng.randf_range(0.07, 0.14)
		debris(pos + Vector3.UP * 0.3, v, sz, Color(g, g, g * 0.95), wreck_s, ground_y, 1.0 if k < 2 else 0.0, 10.0, 0.0, 0.5)
	for k in 10:
		spark(pos + Vector3.UP * 0.3, _cone(1.0) * _rng.randf_range(3.0, 7.0) * s, 0.013, _rng.randf_range(0.35, 0.8))
	for k in 12:
		var a := (float(k) + _rng.randf()) / 12.0 * TAU
		puff(Vector3(pos.x, ground_y + 0.06, pos.z), Vector3(cos(a), 0.12, sin(a)) * _rng.randf_range(2.6, 3.6) * s, 0.12 * s, 0.6 * s,
			_rng.randf_range(1.1, 1.6), Color(dust_c.r * 0.85, dust_c.g * 0.82, dust_c.b * 0.78, 0.3), 0.1, 3.0)
	for k in 4:
		clod(pos + Vector3.UP * 0.1, _cone(0.9) * _rng.randf_range(2.0, 4.0), _rng.randf_range(0.02, 0.035), 1.0, col[0])
	scorch(Vector3(pos.x, ground_y, pos.z), 2.4 * s, col[2], wreck_s * 2.0, 1.0)
	light(pos + Vector3.UP * 0.3, 4.5 * s, 6.0)
	add_shake(pos, 0.35 * s)


## A wall comes down or a roof caves in somewhere: a low burst of dust
## that rolls out along the ground and climbs.
func collapse_dust(pos: Vector3, s: float, color: Color = Color(0.5, 0.48, 0.44)) -> void:
	for k in 6:
		var a := _rng.randf() * TAU
		puff(pos + Vector3.UP * 0.08, Vector3(cos(a), _rng.randf_range(0.05, 0.35), sin(a)) * _rng.randf_range(1.0, 2.2) * s, 0.2 * s, 1.0 * s,
			_rng.randf_range(1.8, 2.8), Color(color.r, color.g, color.b, 0.34), 0.06, 2.4)


## One step of wheel or track marks: a ground quad as wide as the vehicle.
func ground_mark(pos: Vector3, fwd: Vector3, width: float, length: float, color: Color, life: float, style: float, wet: float,
		normal: Vector3 = Vector3.UP) -> void:
	# Laid on the slope of the ground, not level, so it never dips into it.
	var up := normal.normalized()
	var f := (fwd - up * fwd.dot(up)).normalized()
	var r := up.cross(f)
	_tracks.set_instance_transform(_track_i, Transform3D(Basis(r * width, up, f * length), pos + up * 0.02))
	_tracks.set_instance_color(_track_i, color)
	_tracks.set_instance_custom_data(_track_i, Color(now, life, style, wet))
	_track_i = (_track_i + 1) % TRACK_N


## What a vehicle leaves behind on each kind of ground. Called once per
## step of travel. wet is how much water it still carries out of a ford.
func trail(terrain: int, pos: Vector3, fwd: Vector3, gauge: float, step: float, tracked: bool, wet: float, normal: Vector3 = Vector3.UP) -> void:
	var heavy := 1.0 if tracked else 0.75
	var width := gauge + (0.16 if tracked else 0.09)
	var style := 1.0 if tracked else 0.0
	var length := step + 0.012
	match terrain:
		Tables.T_BRIDGE:
			return
		Tables.T_WATER, Tables.T_FORD:
			ground_mark(pos + Vector3(0, 0.02, 0), fwd, gauge * 2.4, gauge * 2.4, Color(0.85, 0.92, 0.95, 0.5), 1.6, 2.0, 1.0)
			return
		Tables.T_MUD:
			# Deep wet ruts that hold water and stay for a long time.
			ground_mark(pos, fwd, width * 1.08, length, Color(0.025, 0.018, 0.012, 0.8 * heavy), 80.0, style, 0.8, normal)
		Tables.T_ROAD:
			# Dry dirt: narrow compacted prints.
			ground_mark(pos, fwd, width * 0.94, length, Color(0.05, 0.038, 0.025, 0.42 * heavy), 40.0, style, 0.0, normal)
		Tables.T_RUBBLE:
			ground_mark(pos, fwd, width, length, Color(0.08, 0.08, 0.075, 0.45 * heavy), 30.0, style, 0.0, normal)
		Tables.T_ROCK:
			ground_mark(pos, fwd, width, length, Color(0.1, 0.1, 0.095, 0.3 * heavy), 20.0, style, 0.0, normal)
		_:
			# Grass is pressed flat and darker; tracks tear it to the soil in places.
			ground_mark(pos, fwd, width, length, Color(0.05, 0.06, 0.025, 0.42 * heavy), 35.0, style + 4.0, 0.0, normal)
	if wet > 0.05:
		ground_mark(pos + Vector3(0, 0.004, 0), fwd, width * 1.05, length, Color(0.03, 0.035, 0.04, 0.6 * wet), 9.0, style, 1.0, normal)


## What the wheels or tracks throw up, by ground: from behind each wheel or
## track line, as much as the speed calls for. Called a few times a second.
func kick_up(terrain: int, pos: Vector3, fwd: Vector3, tracked: bool, gauge: float = 0.4, speed: float = 1.0) -> void:
	var s := (1.3 if tracked else 1.0) * clampf(speed, 0.0, 1.5)
	if s <= 0.05:
		return
	var back := -Vector3(fwd.x, 0.0, fwd.z).normalized()
	var right := back.cross(Vector3.UP)
	var col: Array = soil(terrain)
	var dust: Color = col[1]
	for side: float in [-1.0, 1.0]:
		var at := pos + right * side * gauge * 0.5
		match terrain:
			Tables.T_ROAD:
				# Dry dirt: a thick, low, warm cloud that hangs behind.
				puff(at, back * 0.6 + right * side * 0.25 + _rv(0.15, 0.2), 0.06, 0.48 * s, _rng.randf_range(1.3, 1.9), Color(dust.r, dust.g, dust.b, 0.3), 0.06, 2.2)
			Tables.T_MUD:
				for k in 2:
					clod(at, back * _rng.randf_range(0.8, 1.8) + _rv(0.5, 1.9), _rng.randf_range(0.014, 0.026), _rng.randf_range(0.4, 0.7), Color(0.08, 0.058, 0.038))
				if _rng.randf() < 0.4:
					puff(at, back * 0.3 + _rv(0.2, 0.3), 0.06, 0.22 * s, 0.6, Color(0.24, 0.19, 0.14, 0.3), -0.5, 2.5)
			Tables.T_WATER, Tables.T_FORD:
				for k in 2:
					puff(at + Vector3(0, 0.05, 0), back * _rng.randf_range(0.2, 0.8) + right * side * 0.6 + _rv(0.4, 1.8), 0.04, 0.2 * s, _rng.randf_range(0.35, 0.6),
						Color(0.88, 0.93, 0.97, 0.55), -6.0, 1.2, 0.0, 0.3)
				clod(at, right * side * 0.8 + _rv(0.4, 1.6), 0.016, 0.5, Color(0.82, 0.88, 0.93, 0.85))
			Tables.T_RUBBLE:
				puff(at, back * 0.5 + _rv(0.25, 0.35), 0.1, 0.5 * s, 1.5, Color(dust.r, dust.g, dust.b, 0.34), 0.08, 2.2)
				if _rng.randf() < 0.3:
					clod(at, back * 0.8 + _rv(0.5, 1.2), 0.016, 0.45, col[0])
			Tables.T_ROCK:
				puff(at, back * 0.35 + _rv(0.2, 0.25), 0.08, 0.32 * s, 1.1, Color(dust.r, dust.g, dust.b, 0.26), 0.08, 2.2)
			Tables.T_BRIDGE:
				if _rng.randf() < 0.2:
					puff(at, _rv(0.15, 0.15), 0.06, 0.25, 0.9, Color(0.6, 0.6, 0.58, 0.14), 0.08, 2.0)
			_:
				# Grass holds its dust: a little soil and torn turf off a track.
				if tracked or _rng.randf() < 0.3:
					puff(at, back * 0.3 + _rv(0.15, 0.2), 0.05, 0.22 * s, 0.8, Color(0.45, 0.38, 0.27, 0.22), 0.04, 2.2)
				if tracked and _rng.randf() < 0.6:
					clod(at, back * _rng.randf_range(0.4, 1.0) + _rv(0.4, 1.4), 0.014, 0.45, Color(0.12, 0.11, 0.05) if _rng.randf() < 0.5 else Color(0.16, 0.12, 0.08))


func dust(pos: Vector3, amount: float = 1.0) -> void:
	puff(pos, _rv(0.25, 0.3), 0.1, 0.45 * amount, 1.3, Color(0.6, 0.54, 0.44, 0.34), 0.08, 2.0)


func smoke(pos: Vector3, size: float, dark: float = 0.15) -> void:
	puff(pos, Vector3(_rng.randf_range(-0.1, 0.25), 0.7, _rng.randf_range(-0.1, 0.1)), size * 0.4, size * 1.5, 2.8, Color(dark, dark * 0.98, dark * 0.95, 0.4), 0.12, 0.5)


## A fire that burns for `seconds` under a column of smoke that outlasts
## it (smoke_seconds, by default longer) and thins to a wisp. Flames stand
## on pos plus one of `spots`; size scales it all.
func burn(pos: Vector3, seconds: float, size: float, fire: bool, smoke_seconds: float = -1.0, spots: Array = []) -> void:
	var smoke_s := seconds * 1.8 if smoke_seconds < 0.0 else smoke_seconds
	_emitters.append({"pos": pos, "t0": now, "fire": seconds if fire else 0.0, "smoke": smoke_s, "size": size,
		"next": now, "nflame": now, "spots": spots})
	cloud(pos + Vector3.UP * (1.4 + size * 1.5), size * 3.2, minf(smoke_s * 0.6, 18.0), Color(0.32, 0.31, 0.3), 0.55, 1.8)


## A real volume of smoke that light passes through and shadows fall
## into. Only the desktop renderer has volumetric fog; elsewhere the
## particle smoke stands alone.
func cloud(pos: Vector3, size: float, seconds: float, color: Color, density: float, tall: float = 0.8) -> void:
	# A zero life or size would make the volume's size and density NaN, and
	# volumetric fog smears one bad sample across the whole screen.
	if not Stage.is_high() or _puffs.size() >= 14 or not (seconds > 0.05) or not (size > 0.01):
		return
	var v: FogVolume
	if _fog_pool.is_empty():
		v = FogVolume.new()
		v.shape = RenderingServer.FOG_VOLUME_SHAPE_ELLIPSOID
		var m := FogMaterial.new()
		m.edge_fade = 0.8
		v.material = m
		add_child(v)
	else:
		v = _fog_pool.pop_back()
	v.visible = true
	v.position = pos
	(v.material as FogMaterial).albedo = color
	(v.material as FogMaterial).density = 0.0
	_puffs.append({"node": v, "t0": now, "life": seconds, "size": size, "density": density, "tall": tall})


## A visible shell or rocket flying an arc.
func shot(key: String, from: Vector3, to: Vector3, dur: float, arc: float, trail: bool) -> void:
	var pool: Array = _shot_pool[key]
	var node: MeshInstance3D
	if pool.is_empty():
		node = MeshInstance3D.new()
		node.mesh = ModelKit.prop(key)
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)
	else:
		node = pool.pop_back()
	node.visible = true
	node.position = from
	_shots.append({"node": node, "key": key, "from": from, "to": to, "t0": now, "dur": maxf(dur, 0.05), "arc": arc, "trail": trail, "next": now})


# --- Wrecks ------------------------------------------------------------------

## The material for everything that is being destroyed or lies wrecked:
## the same paint and photographed surfaces as the unit shader, plus soot
## and blistered paint (instance `burnt`), glowing cracks and broken edges
## (`heat`), a ragged break above which nothing is drawn (`cut`, `rag`),
## a box of the model to keep (`keep`, for walls that fall in sections)
## and a screen-door fade (`fade`) so wrecks melt away without sorting.
static func wreck_material() -> ShaderMaterial:
	if _wreck_mat == null:
		_wreck_mat = ShaderMaterial.new()
		var sh := Shader.new()
		sh.code = WRECK_SHADER
		_wreck_mat.shader = sh
		var um := ModelKit.material()
		_wreck_mat.set_shader_parameter("noise_tex", um.get_shader_parameter("noise_tex"))
		_wreck_mat.set_shader_parameter("surf_tex", um.get_shader_parameter("surf_tex"))
	return _wreck_mat


## Gives the parts of a model drawn with the unit material the wreck
## material, leaving anything else on it (a ground skirt) as it was.
static func make_wreck(mi: MeshInstance3D) -> void:
	var um := ModelKit.material()
	for s in mi.mesh.get_surface_count():
		var m := mi.mesh.surface_get_material(s)
		if m == null or m == um:
			mi.set_surface_override_material(s, wreck_material())


static var _bodies: Dictionary = {}
static var _hidden_mat: ShaderMaterial


## Only the surfaces of a model drawn with the unit material: the copy a
## collapsing building is cut into sections from.
static func body_mesh(mesh: Mesh) -> ArrayMesh:
	if _bodies.has(mesh):
		return _bodies[mesh]
	var um := ModelKit.material()
	var out := ArrayMesh.new()
	for s in mesh.get_surface_count():
		var m := mesh.surface_get_material(s)
		if m == null or m == um:
			out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, mesh.surface_get_arrays(s))
	_bodies[mesh] = out
	return out


## Hides the body of a model and keeps the rest (its ground skirt).
static func hide_body(mi: MeshInstance3D) -> void:
	if _hidden_mat == null:
		_hidden_mat = ShaderMaterial.new()
		var sh := Shader.new()
		sh.code = "shader_type spatial;\nrender_mode unshaded;\nvoid vertex() {\n\tVERTEX = vec3(0.0);\n}\n"
		_hidden_mat.shader = sh
	var um := ModelKit.material()
	for s in mi.mesh.get_surface_count():
		var m := mi.mesh.surface_get_material(s)
		if m == null or m == um:
			mi.set_surface_override_material(s, _hidden_mat)


const WRECK_SHADER := """
shader_type spatial;
render_mode cull_disabled;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2DArray surf_tex : filter_linear_mipmap_anisotropic, repeat_enable;
instance uniform vec3 team_color : source_color = vec3(0.2, 0.45, 0.95);
instance uniform vec3 paint : source_color = vec3(0.45, 0.48, 0.34);
instance uniform float burnt = 0.0;
instance uniform float heat = 0.0;
instance uniform float fade = 0.0;
instance uniform float cut = 100.0;
instance uniform float low_cut = -100.0;
instance uniform float rag = 0.0;
instance uniform vec3 burn_at = vec3(0.0, -100.0, 0.0);
instance uniform float char_all = 0.0;
instance uniform vec4 keep = vec4(-100.0, -100.0, 100.0, 100.0);
varying vec3 opos;
varying vec3 onrm;
varying flat float surf;

const float S_SCALE[8] = float[](1.3, 0.75, 0.8, 0.55, 5.0, 1.1, 3.2, 0.9);
const float S_BUMP[8] = float[](0.9, 1.5, 1.0, 1.1, 1.0, 1.5, 1.3, 0.9);
const float S_TONE[8] = float[](0.75, 0.55, 0.9, 0.9, 0.6, 0.6, 0.6, 0.8);
const float S_ROUGH[8] = float[](0.5, 0.45, 0.74, 0.77, 0.58, 0.63, 0.59, 0.28);

float bayer4(vec2 p) {
	ivec2 q = ivec2(mod(p, 4.0));
	int i = q.x + q.y * 4;
	float m[16] = float[](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);
	return (m[i] + 0.5) / 16.0;
}

// A break line: uneven along the wall in coarse blocks, the way courses of
// block and panels break off, never a straight cut nor a saw edge.
float break_at(vec3 p, float h) {
	float b1 = texture(noise_tex, vec2(p.x * 0.55 + p.z * 0.45, p.z * 0.5 - p.x * 0.35)).r;
	float b2 = texture(noise_tex, vec2(p.x * 1.2 - p.z * 0.9, p.z * 1.1 + p.x * 0.7) + 0.37).r;
	return h + rag * ((b1 - 0.5) * 1.8 + (floor(b2 * 3.0) / 3.0 - 0.33) * 1.0);
}

void vertex() {
	opos = VERTEX;
	onrm = NORMAL;
	surf = UV2.y;
}

void fragment() {
	if (opos.x < keep.x || opos.z < keep.y || opos.x > keep.z || opos.z > keep.w) {
		discard;
	}
	// Roofs and floors break off whole; only walls take the ragged line.
	float flat_face = smoothstep(0.6, 0.9, abs(onrm.y));
	float brk = mix(break_at(opos, cut), cut, flat_face);
	float brk_lo = mix(break_at(opos, low_cut), low_cut, flat_face);
	if (opos.y > brk || opos.y < brk_lo) {
		discard;
	}
	if (fade > 0.0) {
		// It crumbles away in irregular patches, not a screen-door.
		float dn = (texture(noise_tex, opos.xz * 2.9 + opos.y * vec2(2.1, 1.4) + 0.11).r - 0.2) / 0.6;
		if (dn * 0.82 + bayer4(FRAGCOORD.xy) * 0.18 < fade * 1.25 - 0.1) {
			discard;
		}
	}
	float a = COLOR.a;
	vec3 col = COLOR.rgb;
	float n = texture(noise_tex, opos.xz * 0.55 + opos.y * vec2(0.31, 0.17)).r;
	float fine = texture(noise_tex, opos.xz * 2.3 + opos.y * vec2(1.7, 2.9)).r;
	float rough = UV.y;
	float metal = UV.x;
	float teamy = 0.0;
	if (a < 0.25) {
		col = team_color * COLOR.r * 0.8;
		teamy = 1.0;
	} else if (a < 0.65) {
		vec3 base = paint * COLOR.rgb * 1.3;
		vec3 second = base * vec3(0.6, 0.63, 0.56) + vec3(0.01, 0.009, 0.0);
		vec3 third = base * 0.36;
		col = mix(base, second, smoothstep(0.46, 0.51, n));
		col = mix(col, third, smoothstep(0.62, 0.67, n + (fine - 0.5) * 0.1));
	} else if (a < 0.9) {
		// Lit windows and lamps are dark and broken now.
		col = vec3(0.025, 0.024, 0.022);
	}
	vec3 nobj = normalize(onrm);
	int layer = int(surf + 0.5) - 1;
	if (layer >= 0) {
		vec3 an = abs(nobj);
		vec2 uv;
		vec3 tu;
		vec3 tv;
		if (an.y >= an.x && an.y >= an.z) {
			uv = opos.xz;
			tu = vec3(1.0, 0.0, 0.0);
			tv = vec3(0.0, 0.0, -1.0);
		} else if (an.x >= an.z) {
			uv = vec2(opos.z, -opos.y);
			tu = vec3(0.0, 0.0, 1.0);
			tv = vec3(0.0, 1.0, 0.0);
		} else {
			uv = vec2(opos.x, -opos.y);
			tu = vec3(1.0, 0.0, 0.0);
			tv = vec3(0.0, 1.0, 0.0);
		}
		vec4 s = texture(surf_tex, vec3(uv * S_SCALE[layer], float(layer)));
		vec2 bump = (s.rg * 2.0 - 1.0) * S_BUMP[layer];
		nobj = normalize(nobj + tu * bump.x + tv * bump.y);
		col *= mix(1.0, clamp(s.a * 2.0, 0.35, 1.7), S_TONE[layer]);
		rough = clamp(rough + (s.b - S_ROUGH[layer]) * 1.1, 0.06, 1.0);
	}
	float low = smoothstep(0.3, 0.0, opos.y);
	col = mix(col, vec3(0.15, 0.125, 0.095), clamp(low * 0.7 + (fine - 0.45) * 0.5 * (0.3 + low), 0.0, 1.0) * 0.55);
	col *= 0.86 + 0.26 * fine;
	col *= 0.55 + 0.45 * smoothstep(-0.6, 0.3, onrm.y);
	// Fire: paint blisters to rusty brown, then soot takes it, in small
	// uneven patches, worst along a broken edge and least on the team
	// markings; grey ash lies on what faces up.
	float sn = texture(noise_tex, opos.xz * 3.3 + opos.y * vec2(2.1, 1.3) + 0.53).r * 0.6
		+ texture(noise_tex, opos.xz * 0.9 + opos.y * vec2(0.5, 0.7) + 0.17).r * 0.4;
	float edge = rag > 0.0 ? max(smoothstep(0.045, 0.0, brk - opos.y), smoothstep(0.045, 0.0, opos.y - brk_lo)) : 0.0;
	// Soot is heaviest round where the fire was and on what faces up.
	float near = 1.0 - smoothstep(0.08, 0.6, distance(opos, burn_at));
	float up = smoothstep(0.2, 0.9, onrm.y);
	float scorch = clamp(burnt * (0.72 + 0.55 * near + 0.2 * up + 0.5 * char_all) - 0.15 + (sn - 0.5) * 0.4 + edge * 0.4 - teamy * 0.4, 0.0, 1.0);
	vec3 rust = vec3(0.05, 0.03, 0.02) * (0.7 + 0.6 * fine);
	col = mix(col, col * 0.25 + rust * 0.75, smoothstep(0.05, 0.35, scorch));
	col = mix(col, vec3(0.03, 0.027, 0.024) * (0.75 + 0.5 * fine), smoothstep(0.3, 0.8, scorch));
	float ash = smoothstep(0.6, 1.0, onrm.y) * smoothstep(0.6, 0.95, scorch) * smoothstep(0.2, 0.9, fine);
	col = mix(col, vec3(0.1, 0.098, 0.095), ash * 0.5);
	if (!FRONT_FACING) {
		col *= 0.25;
	}
	float cracks = smoothstep(0.7, 0.74, texture(noise_tex, opos.xz * 3.1 + opos.y * vec2(2.3, 1.7) + 0.21).r);
	ALBEDO = col;
	METALLIC = metal * (1.0 - smoothstep(0.2, 0.7, scorch));
	ROUGHNESS = mix(rough, 0.96, smoothstep(0.3, 0.8, scorch));
	NORMAL = normalize(mat3(VIEW_MATRIX) * (MODEL_NORMAL_MATRIX * nobj)) * (FRONT_FACING ? 1.0 : -1.0);
	EMISSION = vec3(1.0, 0.28, 0.04) * heat * (edge * 0.12 + cracks * smoothstep(0.6, 0.95, scorch) * 0.25);
}
"""


const DEBRIS_SHADER := """
shader_type spatial;
render_mode skip_vertex_transform, cull_back;
// Stateless debris. Basis x = velocity, y = size, z = (birth, life, spin).
// Custom: x = ground height, y = seed, z = heat, w = metal. It flies,
// spins, lands, skids a little, lies, and fades out at the end.
uniform float now = 0.0;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
varying vec3 opos;
varying float heat_v;
varying float fade_v;
varying float metal_v;

float bayer4(vec2 p) {
	ivec2 q = ivec2(mod(p, 4.0));
	int i = q.x + q.y * 4;
	float m[16] = float[](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);
	return (m[i] + 0.5) / 16.0;
}

mat3 turn(vec3 ax, float a) {
	float c = cos(a);
	float s = sin(a);
	float t = 1.0 - c;
	return mat3(vec3(t * ax.x * ax.x + c, t * ax.x * ax.y + s * ax.z, t * ax.x * ax.z - s * ax.y),
		vec3(t * ax.x * ax.y - s * ax.z, t * ax.y * ax.y + c, t * ax.y * ax.z + s * ax.x),
		vec3(t * ax.x * ax.z + s * ax.y, t * ax.y * ax.z - s * ax.x, t * ax.z * ax.z + c));
}

void vertex() {
	vec3 p0 = MODEL_MATRIX[3].xyz;
	vec3 vel = MODEL_MATRIX[0].xyz;
	vec3 sz = MODEL_MATRIX[1].xyz;
	vec3 tm = MODEL_MATRIX[2].xyz;
	vec4 cd = INSTANCE_CUSTOM;
	float t = now - tm.x;
	float g = 9.8;
	float rest = cd.x + min(sz.y, min(sz.x, sz.z)) * 0.3;
	float h0 = max(p0.y - rest, 0.0);
	float tl = (vel.y + sqrt(vel.y * vel.y + 2.0 * g * h0)) / g;
	float tf = clamp(t, 0.0, tl);
	vec3 pos = p0 + vel * tf - vec3(0.0, 0.5 * g * tf * tf, 0.0);
	float ts = clamp(t - tl, 0.0, 0.3);
	pos.xz += vel.xz * (ts - ts * ts / 0.6) * 0.3;
	pos.y = max(pos.y, rest);
	float seed = cd.y;
	vec3 ax = normalize(vec3(sin(seed * 12.9) + 0.01, cos(seed * 7.3), sin(seed * 3.1 + 1.0)));
	mat3 r = turn(ax, seed * 6.283 + tm.z * (tf + ts * 0.4));
	vec3 wp = pos + r * (VERTEX * sz);
	if (t < 0.0 || t > tm.y) {
		wp = p0 + vec3(0.0, -50.0, 0.0);
	}
	opos = VERTEX + seed * 7.0;
	VERTEX = (VIEW_MATRIX * vec4(wp, 1.0)).xyz;
	NORMAL = normalize((VIEW_MATRIX * vec4(r * (NORMAL / sz), 0.0)).xyz);
	heat_v = cd.z * exp(-max(t, 0.0) * 1.1);
	fade_v = clamp((t - (tm.y - 3.0)) / 3.0, 0.0, 1.0);
	metal_v = cd.w;
}

void fragment() {
	if (fade_v > 0.0) {
		float dn = (texture(noise_tex, opos.xz * 1.7 + opos.y * 1.3).r - 0.2) / 0.6;
		if (dn * 0.82 + bayer4(FRAGCOORD.xy) * 0.18 < fade_v * 1.25 - 0.1) {
			discard;
		}
	}
	float n = texture(noise_tex, opos.xy * 0.7 + opos.z * 0.45).r;
	float f = texture(noise_tex, opos.zx * 2.1 + 0.3).r;
	ALBEDO = COLOR.rgb * (0.6 + 0.5 * n) * (0.85 + 0.3 * f) * (1.0 - 0.6 * heat_v);
	ROUGHNESS = mix(0.92, 0.62, metal_v * f);
	METALLIC = metal_v * 0.3;
	EMISSION = vec3(1.0, 0.3, 0.04) * heat_v * 1.8 * smoothstep(0.42, 0.62, n);
}
"""
