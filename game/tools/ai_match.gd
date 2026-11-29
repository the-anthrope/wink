extends SceneTree
## Plays opponents against each other and prints how the match went.
## Run: godot --headless --path game --script res://tools/ai_match.gd


func _init() -> void:
	for pair in [[2, 1]]:
		var wd := World.new(MapData.fortress(), 2)
		wd.setup_skirmish()
		wd.setup_fortress(1)
		wd.add_ai(0, pair[0])
		wd.add_ai(1, pair[1])
		var t0 := Time.get_ticks_msec()
		var worst := 0
		while wd.winner_team == -1 and wd.tick < 18000:
			var t1 := Time.get_ticks_usec()
			wd.step()
			worst = maxi(worst, Time.get_ticks_usec() - t1)
			if wd.tick % 3000 == 0:
				print("  t=%ds money %s units %s built %s lost %s" % [wd.tick / 10, wd.s_money, wd.s_units, wd.s_built, wd.s_lost])
		print("levels %s: winner team %d after %d s. built %s lost %s kills %s earned %s. %d ms total, worst step %d us" % [
			pair, wd.winner_team, wd.tick / 10, wd.s_built, wd.s_lost, wd.s_kills, wd.s_earned, Time.get_ticks_msec() - t0, worst])
		for ai: SkirmishAI in wd.ais:
			print("  side %d missions sent [recon, probe, diversion, raid, main] = %s, sieges %d, last stands %d, detours %d, research %s" % [ai.side, ai.launched, ai.sieges, ai.stands, ai.detours, ai.researched.slice(0, 4)])
		if pair == [1, 1]:
			for line in wd.ais[0].log.slice(0, 40):
				print("    ", line)
	quit(0)
