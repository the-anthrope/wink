extends SceneTree
## A listening tour: plays every sound in order and prints what is playing,
## so a person can judge each one with their ears.
##
##   godot --path game --script res://tools/audio_demo.gd                (everything)
##   godot --path game --script res://tools/audio_demo.gd -- cannon boom (only keys starting so)
##
## Each world sound is played three times close up (centre, left, right: the
## three are different takes), then at 25 and at 45 units away. Interface
## sounds follow, then ten seconds of a staged firefight. Add --write-movie
## file.avi --fixed-fps 30 to record it without speakers; the "t=" times
## printed here are positions in that recording.

var _t := 0.0


func _initialize() -> void:
	_run.call_deferred()


func _process(dt: float) -> bool:
	_t += dt
	return false


func _wait(s: float) -> void:
	var until := _t + s
	while _t < until:
		await process_frame


func _run() -> void:
	var only := OS.get_cmdline_user_args()
	var sfx := Sfx.new()
	root.add_child(sfx)
	while not sfx.ready_to_play():
		await process_frame
	var focus := Vector3.ZERO
	await _wait(0.5)
	for key: String in Sfx.WORLD:
		if not _wanted(key, only):
			continue
		var gap: float = maxf(0.9, (sfx._streams[key][0][0] as AudioStream).get_length() * 0.75)
		print("t=%6.2f  %-11s close x3 (centre, left, right)" % [_t, key])
		for x: float in [0.0, -8.0, 8.0]:
			# No camera in this scene, so left and right are set by hand.
			sfx._start(key, sfx._pick_var(key), 0.0, float(Sfx.WORLD[key][3]), 3 + int(signf(x)) * 2, 100.0)
			await _wait(gap)
		if int(Sfx.WORLD[key][1]) > 0:
			for d: float in [25.0, 45.0]:
				if d < float(Sfx.WORLD[key][6]):
					print("t=%6.2f  %-11s from %d units away" % [_t, key, int(d)])
					sfx.play_at(key, focus + Vector3(d, 0, 0), focus)
					await _wait(gap + 0.5)
	for key: String in Sfx.UI:
		if not _wanted(key, only) and not _wanted("ui", only):
			continue
		print("t=%6.2f  %-11s (interface)" % [_t, key])
		sfx.play(key)
		await _wait(maxf(0.8, (sfx._streams[key][0][0] as AudioStream).get_length() + 0.3))
	if only.is_empty() or only.has("fight"):
		# A camera where the game's would be, so left and right are real.
		var cam := Camera3D.new()
		root.add_child(cam)
		cam.position = focus + Vector3(0, 14, 10)
		cam.look_at(focus)
		cam.current = true
		var events := _fight_events()
		print("t=%6.2f  firefight around the camera: 40 rifles, 6 machine guns, 4 fighting vehicles, 5 tanks, their impacts (%d events in 10 s)" % [_t, events.size()])
		await _play_events(sfx, events, focus, Vector3.ZERO)
		await _wait(1.5)
		# Moved straight away from the camera, so only distance changes (not
		# the side of the screen).
		print("t=%6.2f  the same fight 30 units further away" % _t)
		await _play_events(sfx, events, focus, Vector3(0, 0, -30))
		await _wait(3.0)
	print("t=%6.2f  end" % _t)
	sfx.print_stats()
	sfx._streams.clear()
	sfx._pending.clear()
	sfx.free()
	await process_frame
	quit(0)


func _wanted(key: String, only: PackedStringArray) -> bool:
	if only.is_empty():
		return true
	for o in only:
		if key.begins_with(o):
			return true
	return false


## Ten seconds of a fight as the game would fire it, every shot timed: each
## weapon fires at its reload with a little spread, its impact lands a
## moment later. [time, key, x, z] relative to the fight's centre.
func _fight_events() -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var out: Array = []
	# [how many, seconds between shots, key, impact key, impact delay]
	for w: Array in [[40, 0.6, "rifle", "hit_dirt", 0.12], [6, 0.3, "mg", "hit_wall", 0.12], [4, 0.6, "autocannon", "hit_shell", 0.15],
			[5, 2.4, "cannon", "boom_small", 0.35]]:
		for k in int(w[0]):
			var x := rng.randf_range(-12, 12)
			var z := rng.randf_range(-8, 8)
			var t := rng.randf_range(0.0, float(w[1]))
			# Cannon shells land on earth, armour and buildings in turn, as the
			# game picks the burst for what was struck (battle_view._material).
			var hit: String = w[3]
			if hit == "boom_small":
				hit = ["boom_small", "boom_small_m", "boom_small_w"][k % 3]
			while t < 10.0:
				out.append([t, w[2], x, z])
				out.append([t + float(w[4]), hit, rng.randf_range(-12, 12), rng.randf_range(-8, 8)])
				t += float(w[1]) * rng.randf_range(0.9, 1.15)
	out.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	return out


func _play_events(sfx: Sfx, events: Array, focus: Vector3, shift: Vector3) -> void:
	var start := _t
	var i := 0
	while i < events.size():
		await process_frame
		while i < events.size() and float(events[i][0]) <= _t - start:
			var e: Array = events[i]
			sfx.play_at(String(e[1]), focus + shift + Vector3(float(e[2]), 0, float(e[3])), focus)
			i += 1

