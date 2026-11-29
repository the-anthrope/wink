extends Node3D
## Shows the three soldiers in every pose and saves pictures, close up and
## from the game camera. Run:
##   godot --path game res://tools/soldier_view.tscn -- <out folder>

var _out := "user://"
var _cam: Camera3D


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_out = args[0]
	Stage.add_lighting(self, 30.0)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(60, 60)
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.3, 0.34, 0.2)
	gm.roughness = 1.0
	pm.material = gm
	ground.mesh = pm
	add_child(ground)
	_cam = Camera3D.new()
	_cam.fov = 32.0
	add_child(_cam)
	# Row A (z = 0): aiming, idle, running, per class.
	for kind in 3:
		var x := float(kind) * 0.8
		_put(kind, Vector3(x, 0, 0), SoldierKit.C_AIM, 0.0, SoldierKit.C_AIM, 0.0, kind % 2)
		_put(kind, Vector3(x + 2.6, 0, 0), SoldierKit.C_IDLE, 0.2, SoldierKit.C_IDLE, 0.2, kind % 2)
		_put(kind, Vector3(x + 5.2, 0, 0), SoldierKit.C_RUN, 0.05 + 0.2 * kind, SoldierKit.C_RUN, 0.05 + 0.2 * kind, kind % 2)
		_put(kind, Vector3(x + 7.8, 0, 0), SoldierKit.C_KNEEL, 1.0, SoldierKit.C_AIM, 0.0, kind % 2)
	# Row B (z = 1.5): the run cycle, then running while aiming sideways and back.
	for k in 8:
		_put(0, Vector3(float(k) * 0.8, 0, 1.5), SoldierKit.C_RUN, float(k) / 8.0, SoldierKit.C_RUN, float(k) / 8.0, 0)
	for k in 4:
		_put(0, Vector3(7.0 + float(k) * 0.8, 0, 1.5), SoldierKit.C_RUN + k * 2, 0.1, SoldierKit.C_AIM, 0.0, 1)
	# Rows C.. (z = 3, 4.2, 5.4, 6.6): the four deaths over time.
	var times: Array[float] = [0.12, 0.3, 0.45, 0.6, 0.75, 0.95, 1.45]
	for mode in 4:
		for k in times.size():
			var p := times[k] / SoldierKit.DIE_T
			_put((mode + k) % 3, Vector3(float(k) * 1.5, 0, 3.0 + float(mode) * 1.3), SoldierKit.C_DIE + mode, p, SoldierKit.C_DIE + mode, p, mode % 2, 0.0)
		# Long dead: weathered, then half dissolved.
		for k in 2:
			var body := _put(mode % 3, Vector3(10.5 + float(k) * 1.5, 0, 3.0 + float(mode) * 1.3), SoldierKit.C_DIE + mode, 1.0, SoldierKit.C_DIE + mode, 1.0, mode % 2, 0.0)
			body.set_instance_shader_parameter("dim", 1.0)
			body.set_instance_shader_parameter("fade", 0.5 * float(k))
	# A tank for scale.
	var tank := ModelKit.unit(Tables.U_TANK)
	var troot := Node3D.new()
	troot.position = Vector3(-1.2, 0, 0.2)
	troot.rotation.y = 0.6
	add_child(troot)
	for key: String in ["hull", "turret"]:
		var mi := MeshInstance3D.new()
		mi.mesh = tank[key]
		if key == "turret":
			mi.position = tank["pivot"]
		mi.set_instance_shader_parameter("team_color", Parties.LIST[0]["team"])
		mi.set_instance_shader_parameter("paint", Parties.LIST[0]["paint"])
		troot.add_child(mi)
	if args.size() > 1 and args[1] == "live":
		_live.call_deferred()
	else:
		_shots.call_deferred()


## Drives soldiers through SoldierKit.Anim as battle_view does, off the clock,
## and leaves a frozen copy every few frames: one picture shows the motion.
func _strobe(kind: int, origin: Vector3, script: Callable, total: float, every: int) -> void:
	var d := SoldierKit.unit(kind)
	var anim := SoldierKit.Anim.new(d, 0.37)
	var fig := MeshInstance3D.new()
	fig.mesh = d["figure"]
	fig.scale = Vector3.ONE * SoldierKit.FIG_SCALE
	var root := Node3D.new()
	add_child(root)
	root.add_child(fig)
	var p: Dictionary = Parties.LIST[kind % 2]
	var pos := Vector3.ZERO
	var dt := 1.0 / 60.0
	var steps := int(total / dt)
	var recoil := 0.0
	var died := false
	for k in steps:
		var t := float(k) * dt
		# st: [velocity, engaged, bearing, fire, die mode or -1]
		var st: Array = script.call(t)
		var vel: Vector3 = st[0]
		var moving := vel.length() > 0.01
		pos += vel * dt
		var yaw := atan2(vel.x, vel.z) if moving else root.rotation.y
		root.rotation.y = lerp_angle(root.rotation.y, yaw, 1.0 - exp(-12.0 * dt))
		recoil = maxf(0.0, recoil - dt * 5.0)
		if bool(st[3]):
			recoil = 1.0
			anim.fire()
		if int(st[4]) >= 0 and not died:
			died = true
			anim.die(int(st[4]))
		if died:
			anim.tick_dead(fig, dt)
		else:
			anim.tick(fig, dt, root.rotation.y, moving, yaw, vel.length() * dt, st[1], st[2], recoil)
		if k % every == 0:
			var c := MeshInstance3D.new()
			c.mesh = fig.mesh
			c.scale = fig.scale
			c.rotation.y = root.rotation.y + fig.rotation.y
			c.position = origin + pos + Vector3(t * 2.6, 0, 0)
			for key: String in ["pose_lo", "pose_up"]:
				c.set_instance_shader_parameter(key, fig.get_instance_shader_parameter(key))
			c.set_instance_shader_parameter("team_color", p["team"])
			c.set_instance_shader_parameter("paint", p["paint"])
			add_child(c)
	root.queue_free()


func _live() -> void:
	# Run north-east, stop, look about, take aim to the east, kneel, fire, die.
	for kind in 3:
		_strobe(kind, Vector3(0, 0, 20.0 + float(kind) * 2.6), func(t: float) -> Array:
			var vel := Vector3(0, 0, 1.33) if t < 0.9 else Vector3.ZERO
			var eng := t > 1.5
			var fire := absf(t - 2.6) < 0.009 or absf(t - 3.0) < 0.009
			return [vel, eng, PI * 0.5, fire, (kind + 1) if t > 3.3 else -1], 4.7, 9)
	# Running south while shooting east, then at something behind; then dies running.
	_strobe(0, Vector3(0, 0, 32.0), func(t: float) -> Array:
		return [Vector3(0, 0, -1.33), t > 0.5, PI * 0.5 if t < 1.5 else 0.2, absf(t - 1.0) < 0.009, 0 if t > 2.6 else -1], 3.6, 9)
	for k in 6:
		await get_tree().process_frame
	for kind in 3:
		await _shot("l_seq%da" % kind, Vector3(3.2, 0.2, 20.7 + float(kind) * 2.6), 6.0, 28.0, 0.0)
		await _shot("l_seq%db" % kind, Vector3(9.3, 0.2, 21.2 + float(kind) * 2.6), 6.0, 28.0, 0.0)
	await _shot("l_strafe_a", Vector3(2.6, 0.2, 30.4), 6.0, 32.0, 0.0)
	await _shot("l_strafe_b", Vector3(7.5, 0.2, 28.6), 6.0, 32.0, 0.0)
	get_tree().quit()


func _put(kind: int, pos: Vector3, lo: int, lo_p: float, up: int, up_p: float, party: int, yaw: float = 0.5) -> MeshInstance3D:
	var d := SoldierKit.unit(kind)
	var mi := MeshInstance3D.new()
	mi.mesh = d["figure"]
	mi.scale = Vector3.ONE * SoldierKit.FIG_SCALE
	mi.position = pos
	mi.rotation.y = yaw
	var p: Dictionary = Parties.LIST[party]
	mi.set_instance_shader_parameter("team_color", p["team"])
	mi.set_instance_shader_parameter("paint", p["paint"])
	var rl := float(SoldierKit.start(lo)) + lo_p * float(SoldierKit.CLIP_N[lo])
	var ru := float(SoldierKit.start(up)) + up_p * float(SoldierKit.CLIP_N[up])
	mi.set_instance_shader_parameter("pose_lo", Vector4(rl, rl, 0.0, 0.0))
	mi.set_instance_shader_parameter("pose_up", Vector4(ru, ru, 0.0, 0.0))
	add_child(mi)
	if up == SoldierKit.C_AIM and OS.get_cmdline_user_args().has("marks"):
		# A marker where shots will leave: it must sit on the muzzle.
		var dot := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.008
		sm.height = 0.016
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(1, 0.2, 1)
		sm.material = mat
		dot.mesh = sm
		dot.position = mi.transform * SoldierKit.muzzle_at(d, roundi(rl), roundi(ru), 0.0)
		add_child(dot)
	return mi


func _shot(shot_name: String, target: Vector3, dist: float, pitch: float = 54.0, yaw: float = 0.0) -> void:
	var dir := Vector3(sin(deg_to_rad(yaw)) * cos(deg_to_rad(pitch)), sin(deg_to_rad(pitch)), cos(deg_to_rad(yaw)) * cos(deg_to_rad(pitch)))
	_cam.look_at_from_position(target + dir * dist, target)
	for k in 4:
		await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_out.path_join(shot_name + ".png"))


func _shots() -> void:
	for k in 6:
		await get_tree().process_frame
	await _shot("a_aim", Vector3(0.8, 0.27, 0), 2.0, 12.0, 20.0)
	await _shot("a_aim_back", Vector3(0.8, 0.27, 0), 2.0, 25.0, 205.0)
	await _shot("a_one", Vector3(0.0, 0.3, 0), 1.05, 10.0, 35.0)
	await _shot("a_two", Vector3(0.8, 0.3, 0), 1.05, 10.0, 35.0)
	await _shot("a_three", Vector3(1.6, 0.3, 0), 1.05, 10.0, 35.0)
	await _shot("a_idle", Vector3(3.4, 0.27, 0), 2.0, 12.0, 20.0)
	await _shot("a_run", Vector3(6.0, 0.27, 0), 2.0, 12.0, 70.0)
	await _shot("a_kneel", Vector3(8.6, 0.22, 0), 2.0, 12.0, 60.0)
	await _shot("b_cycle", Vector3(2.8, 0.25, 1.5), 4.6, 8.0, 0.0)
	await _shot("b_strafe", Vector3(8.2, 0.25, 1.5), 3.0, 30.0, 20.0)
	for mode in 4:
		await _shot("c_die%d" % mode, Vector3(4.5, 0.1, 3.0 + float(mode) * 1.3), 6.6, 22.0, 0.0)
		await _shot("c_end%d" % mode, Vector3(10.5, 0.1, 3.0 + float(mode) * 1.3), 3.4, 40.0, 0.0)
	await _shot("g_game8", Vector3(1.0, 0, 0.3), 8.5)
	await _shot("g_mix", Vector3(4.3, 0, 0.7), 8.5)
	await _shot("g_game17", Vector3(4.0, 0, 2.5), 17.0)
	await _shot("g_die17", Vector3(4.5, 0, 5.0), 12.0)
	get_tree().quit()
