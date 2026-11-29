extends SceneTree
## Loads Sfx, checks that every sound file is there, plays every key near,
## far and to both sides, then floods the mixer the way a 200-unit fight
## does and reports what was played, dropped and stolen.
##
## Run: godot --headless --path game --script res://tools/audio_check.gd
## Exits 1 if anything is missing or a low sound displaced a high one.

var _bad := 0


func _initialize() -> void:
	_run.call_deferred()


func _fail(msg: String) -> void:
	_bad += 1
	printerr("FAIL  ", msg)


func _run() -> void:
	var sfx := Sfx.new()
	root.add_child(sfx)
	var t0 := Time.get_ticks_msec()
	while not sfx.ready_to_play():
		await process_frame
		if Time.get_ticks_msec() - t0 > 20000:
			_fail("sounds did not load in 20 s")
			quit(1)
			return
	print("loaded in %d ms" % (Time.get_ticks_msec() - t0))
	var files := 0
	var secs := 0.0
	for key: String in sfx._streams:
		for tier: Array in sfx._streams[key]:
			for s: AudioStream in tier:
				if s == null:
					_fail("missing stream for %s" % key)
				else:
					files += 1
					secs += s.get_length()
	print("%d streams, %.0f s of audio" % [files, secs])
	for bus: String in ["World", "UI", "Music", "WorldPan0", "WorldPan6"]:
		if AudioServer.get_bus_index(bus) < 0:
			_fail("bus %s missing" % bus)
	print("buses: %d; master effects: %d" % [AudioServer.bus_count, AudioServer.get_bus_effect_count(0)])
	# Every key the game has ever asked for must still answer.
	var legacy: PackedStringArray = ["rifle", "mg", "sniper", "autocannon", "cannon", "rocket", "boom_small", "boom", "boom_big", "fall", "place",
		"click", "select", "order", "coin", "error", "done", "alert", "win", "lose"]
	for key in legacy:
		if not sfx._streams.has(key):
			_fail("old key %s is gone" % key)
	var focus := Vector3(20, 0, 20)
	for key in sfx.keys():
		sfx.play(key)
		await create_timer(0.03).timeout
		if Sfx.WORLD.has(key):
			for d: float in [3.0, 12.0, 25.0, 60.0]:
				for side: float in [-1.0, 1.0]:
					sfx.play_at(key, focus + Vector3(d * side, 0, 1), focus)
					await create_timer(float(Sfx.WORLD[key][4]) + 0.02).timeout
	sfx.music(true)
	await create_timer(0.7).timeout
	for key in sfx.keys():
		if int(sfx.stats.get(key, [0])[Sfx.PLAYED]) == 0:
			_fail("%s never played" % key)
	sfx.print_stats()
	# A big fight: 120 rifles, 30 machine guns, 20 tanks and shells landing,
	# for three seconds. The tanks must all be heard.
	sfx.stats.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	var asked_cannon := 0
	var t := 0.0
	var last := Time.get_ticks_usec()
	while t < 3.0:
		await process_frame
		var dt := (Time.get_ticks_usec() - last) / 1000000.0
		last = Time.get_ticks_usec()
		t += dt
		for k in 4:
			if rng.randf() < 120.0 / 0.6 * dt / 4.0:
				sfx.play_at("rifle", focus + Vector3(rng.randf_range(-12, 12), 0, rng.randf_range(-8, 8)), focus)
		if rng.randf() < 30.0 / 0.3 * dt:
			sfx.play_at("mg", focus + Vector3(rng.randf_range(-12, 12), 0, rng.randf_range(-8, 8)), focus)
		if rng.randf() < 40.0 * dt:
			sfx.play_at("hit_dirt", focus + Vector3(rng.randf_range(-12, 12), 0, rng.randf_range(-8, 8)), focus)
		if rng.randf() < 20.0 / 2.4 * dt:
			sfx.play_at("cannon", focus + Vector3(rng.randf_range(-9, 9), 0, rng.randf_range(-6, 6)), focus)
			asked_cannon += 1
			sfx.play_at("boom_small", focus + Vector3(rng.randf_range(-12, 12), 0, rng.randf_range(-8, 8)), focus)
	sfx.print_stats()
	var cannon: Array = sfx.stats.get("cannon", [0, 0, 0, 0])
	print("cannon: asked %d, played %d, merged by the rate limit %d, lost for want of a voice %d" % [asked_cannon, cannon[Sfx.PLAYED], cannon[Sfx.TOO_SOON], cannon[Sfx.NO_VOICE]])
	var busy := 0
	for p in sfx._voices:
		if p.playing:
			busy += 1
	print("voices busy at the end: %d of %d" % [busy, Sfx.WORLD_VOICES])
	if int(cannon[Sfx.NO_VOICE]) > 0 or int(cannon[Sfx.PLAYED]) == 0:
		_fail("tank shots were lost in the crowd")
	sfx.enabled = false
	for p in sfx._voices:
		if p.playing:
			_fail("a voice kept playing after sound was switched off")
	print("audio check: %s" % ("OK" if _bad == 0 else "%d problems" % _bad))
	sfx._streams.clear()
	sfx._pending.clear()
	sfx.free()
	await process_frame
	quit(1 if _bad > 0 else 0)
