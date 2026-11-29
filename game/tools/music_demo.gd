extends SceneTree
## The adaptive score through a scripted battle, for review without ears.
##
##   godot --path game --write-movie out.avi --fixed-fps 30 --script res://tools/music_demo.gd -- curve.json [--no-sfx]
##
## Runs the game's own Sfx and MusicDirector (no world: the script feeds the
## director what a battle would) through a timeline shaped like the first
## mission, "hold the firebase until dawn", compressed into three minutes:
## a calm opening with the dawn countdown running, a first wave and a
## skirmish, an attack on the base, the lull after it, the big wave as the
## clock runs down, dawn (objective complete), the calm after, then the
## assault on the enemy camp's headquarters and the victory. Gunfire and
## explosions from the battle play under the music at the strength of the
## fighting, so the mix can be judged too. Writes the director's intensity,
## target and layer gains (every 0.25 s) and the stinger times to curve.json.

const TIMER := 125.0   ## "Dawn in": the countdown, started at 0 s.
const END := 192.0

var _t := 0.0
var _sfx: Sfx
var _dir: MusicDirector
var _rng := RandomNumberGenerator.new()
var _fired: Dictionary = {}
var _quiet := false   ## --no-sfx: the music alone.


func _initialize() -> void:
	_run.call_deferred()


func _process(dt: float) -> bool:
	_t += dt
	return false


func _once(key: String, at: float) -> bool:
	if _t >= at and not _fired.has(key):
		_fired[key] = true
		return true
	return false


## How hard the fighting is at time t: 0 none .. 1 a big fight on top of
## the camera; and how many enemies are inside the base.
func _fight(t: float) -> Vector2:
	if t < 20.0:
		return Vector2.ZERO
	if t < 30.0:
		return Vector2(0.12, 0.0)                       # first contact, out on the road
	if t < 58.0:
		return Vector2(0.55 + 0.25 * sin((t - 30.0) * 0.4), 0.45)  # the base is hit
	if t < 66.0:
		return Vector2(0.3 * (66.0 - t) / 8.0, 0.1)     # beaten off
	if t < 92.0:
		return Vector2.ZERO                             # the lull
	if t < 98.0:
		return Vector2(0.15, 0.0)
	if t < 125.0:
		return Vector2(0.85, 0.85)                      # the big wave overruns the base, clock running out
	if t < 150.0:
		return Vector2.ZERO                             # dawn, quiet
	if t < 178.0:
		return Vector2(0.7, 0.0)                        # the assault on the camp
	return Vector2.ZERO


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out := args[0] if args.size() > 0 else "user://music_curve.json"
	_quiet = args.has("--no-sfx")
	_rng.seed = 11
	_sfx = Sfx.new()
	root.add_child(_sfx)
	while not _sfx.ready_to_play():
		await process_frame
	_sfx.music(true)
	if _quiet:
		# The music alone: no battlefield air either.
		_sfx._ambience.stop()
	_dir = MusicDirector.new()
	_dir.log_curve = true
	_dir.setup(_sfx, null, null, 0)
	root.add_child(_dir)
	_t = 0.0
	var last := 0.0
	var marks: Array = []
	var focus := Vector3.ZERO
	while _t < END:
		await process_frame
		var dt := _t - last
		last = _t
		# The countdown to dawn.
		if _t < TIMER:
			_dir.push_timer(TIMER - _t, TIMER)
		elif _once("dawn", TIMER):
			_dir.push_timer(0.0, 0.0)
			_dir.push_objective()
			marks.append([_t, "dawn: objective done"])
		if _once("wave1", 16.0):
			_dir.push_wave()
		if _once("alert1", 31.0):
			_dir.push_alert()
		if _once("wave2", 92.0):
			_dir.push_wave()
		if _once("alert2", 99.0):
			_dir.push_alert()
		var f := _fight(_t)
		_dir.push_threat(f.y)
		_dir.push_danger(1.0 if f.y >= 0.8 and f.x >= 0.8 else 0.0)
		# Heat as the battle would add it: shots by the second.
		_dir.push_heat(f.x * 5.5 * dt)
		if f.x > 0.5 and _rng.randf() < 0.25 * dt:
			_dir.push_loss(0.12)
		if _t > 152.0 and _t < 178.0 and _t > 160.0:
			# The enemy headquarters under fire.
			_dir.push_climax(1.0)
		if _once("hq", 160.0):
			marks.append([_t, "enemy HQ under fire"])
		# The player pauses the game for a few seconds in the calm.
		_dir.paused = _t > 138.0 and _t < 143.0
		if _once("pause", 138.0):
			marks.append([_t, "paused 5 s"])
		_battle_sounds(f.x, dt, focus)
		if _once("won", 178.0):
			_dir.finish(true)
	var data := {"t": [], "intensity": [], "target": [], "layers": {}, "marks": _dir.marks + marks}
	var names := ["bed", "pulse", "drive", "high", "rise", "clock"]
	for n: String in names:
		data["layers"][n] = []
	for row: Array in _dir.curve:
		data["t"].append(row[0])
		data["intensity"].append(row[1])
		data["target"].append(row[2])
		for i in names.size():
			data["layers"][names[i]].append(row[3 + i])
	var file := FileAccess.open(out, FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()
	print("curve: ", out, "  marks: ", data["marks"])
	_sfx.print_stats()
	_dir.queue_free()
	_sfx._streams.clear()
	_sfx._pending.clear()
	_sfx.queue_free()
	await process_frame
	quit(0)


## Gunfire and blasts around the camera at the strength of the fight.
func _battle_sounds(k: float, dt: float, focus: Vector3) -> void:
	if k <= 0.0 or _quiet:
		return
	var at := focus + Vector3(_rng.randf_range(-14, 14), 0, _rng.randf_range(-10, 10))
	if _rng.randf() < 14.0 * k * dt:
		_sfx.play_at("rifle", at, focus)
	if _rng.randf() < 3.0 * k * dt:
		_sfx.play_at("mg", at, focus)
	if _rng.randf() < 1.2 * k * dt:
		_sfx.play_at("autocannon", at, focus)
	if _rng.randf() < 0.5 * k * dt:
		_sfx.play_at("cannon", at, focus)
	if _rng.randf() < 0.6 * k * dt:
		_sfx.play_at("boom_small", at, focus)
	if _rng.randf() < 0.5 * k * dt:
		_sfx.play_at("launcher", at, focus)
	if _rng.randf() < 0.05 * k * dt:
		_sfx.play_at("boom_veh", at, focus)
	if _rng.randf() < 5.0 * k * dt:
		_sfx.play_at(["hit_dirt", "hit_wall", "hit_metal"][_rng.randi_range(0, 2)], at, focus)
