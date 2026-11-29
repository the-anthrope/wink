extends SceneTree
## Stages scenes for the store pages (Google Play and Steam) and saves
## pictures of them. The game runs as it does for a player (the root scene,
## boot/main.gd, with its developer switches); this script then sets the
## stage: armies, a fight, the camera, the interface.
##
##   godot --path game --resolution 1920x1080 --script res://tools/store_shots.gd -- \
##       --scene=NAME --out=FILE.png [--size=WxH] [--hud] [--wait=SECS] [--burst=N] \
##       [--mood=dusk] [--sun=PITCH,YAW] [--cine] [--cam=X,Z,DIST[,PITCH,YAW,FOV]] \
##       [main.gd switches: --level=ID --menu=SCREEN --fake-progress --phone-ui ...]
##
## --size makes the window that size even when it is larger than the screen
## (the picture is drawn off screen just the same). --hud keeps the game's
## interface on; without it the picture is clean, for key art, with no
## health bars or selection rings. --burst saves N pictures a fifth of a
## second apart (FILE_00.png, FILE_01.png, ...) to choose from. --cam puts
## the camera at a ground point X,Z at DIST, tilted PITCH degrees down (the
## game's is 54), turned YAW degrees, with a vertical field of view of FOV
## degrees (the game's is 32). --mood=dusk lowers and warms the sun, for key
## art; --sun sets its angle (degrees down, and its compass turn). --cine
## (key art only, never screenshots) lets wrecks burn bigger and longer and
## drops a few heavy shells among the enemy just before the picture.
##
## Scenes (the level comes from --level, as for the game):
##   menu      nothing staged: whatever --menu opened (main, campaign, briefing:<id>)
##   radio     a campaign level a few seconds in, its radio line fully typed
##   base      a skirmish base built up, the BUILD tab open and a building being placed
##   research  the same base, the RESEARCH tab open
##   bridge    Warden's Keep (m7): the army storms the river bridge
##   keep      Warden's Keep (m7): armour climbs to the Keep under its guns
##   push      Warden's Keep (m7): two armoured columns meet in open country
##   explore   frames from all over the level, fog cleared, for finding pictures
##
## tools/store_capture.sh takes every picture the store pages use.

var main: Node
var battle: Battle
var wd: World
var _scene := "menu"
var _out := "user://store.png"
var _size := Vector2i.ZERO
var _hud := false
var _cine := false
var _wait := -1.0
var _burst := 0
var _mood := ""
var _sun: PackedFloat32Array = []
var _cam_override: PackedFloat32Array = []
var _cam: Camera3D
var _cam_focus := Vector3.ZERO
var _cam_dist := 17.0
var _cam_pitch := 54.0
var _cam_yaw := 0.0
var _started := false
var _army: PackedInt32Array = []   ## The player's staged units, selected for interface shots.
var _say: Array = []               ## [speaker, line] put on the radio before the picture.


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--scene="):
			_scene = a.trim_prefix("--scene=")
		elif a.begins_with("--out="):
			_out = a.trim_prefix("--out=")
		elif a.begins_with("--size="):
			var p := a.trim_prefix("--size=").split("x")
			_size = Vector2i(int(p[0]), int(p[1]))
		elif a == "--hud":
			_hud = true
		elif a == "--cine":
			_cine = true
		elif a.begins_with("--wait="):
			_wait = float(a.trim_prefix("--wait="))
		elif a.begins_with("--burst="):
			_burst = int(a.trim_prefix("--burst="))
		elif a.begins_with("--mood="):
			_mood = a.trim_prefix("--mood=")
		elif a.begins_with("--sun="):
			for v in a.trim_prefix("--sun=").split(","):
				_sun.append(float(v))
		elif a.begins_with("--cam="):
			for v in a.trim_prefix("--cam=").split(","):
				_cam_override.append(float(v))


func _process(_dt: float) -> bool:
	if not _started:
		_started = true
		_begin()
	if _cam != null:
		_place_cam()
	return false


func _begin() -> void:
	if _size != Vector2i.ZERO:
		var win := root.get_window()
		win.max_size = Vector2i(maxi(_size.x, 8192), maxi(_size.y, 8192))
		win.size = _size
	main = (load("res://boot/boot.tscn") as PackedScene).instantiate()
	root.add_child(main)
	_run.call_deferred()


func _run() -> void:
	await _frames(2)
	battle = main.get("battle")
	wd = battle.world
	battle.autosave = false
	battle.record_results = false
	if _mood == "dusk":
		_dusk()
	if _sun.size() >= 2:
		var sun := battle.get_node_or_null("Sun") as DirectionalLight3D
		if sun != null:
			sun.rotation_degrees = Vector3(-_sun[0], _sun[1], 0.0)
	match _scene:
		"menu":
			await _secs(_wait if _wait >= 0.0 else 4.0)
		"radio":
			await _radio()
		"base", "research":
			await _base(_scene == "research")
		"bridge":
			await _bridge()
		"keep":
			await _keep()
		"push":
			await _push()
		"explore":
			await _explore()
			quit()
			return
		_:
			push_error("store_shots: no scene called '%s'" % _scene)
	if _burst > 0:
		for k in _burst:
			_unflash()
			await _snap("%s_%02d.png" % [_out.get_basename(), k])
			await _secs(0.2)
	else:
		await _snap(_out)
	quit()


# --- Scenes ------------------------------------------------------------------

## A radio line over the fight, fully typed. At Warden's Keep (m7) the
## army storms the bridge as the enemy commander comes on the air; on any
## other level, the level's own first lines play over its start.
func _radio() -> void:
	if battle.level_id == "m7":
		_hud = true
		_say = ["kade", "You've come a long way, Anvil. This is as far as it goes."]
		await _bridge()
		return
	_interface(true)
	await _secs(_wait if _wait >= 0.0 else 7.0)


## A base built up in a skirmish, workers busy, a building being placed.
func _base(research: bool) -> void:
	_interface(true)
	var s: Vector2i = wd.map.starts[0]
	wd.s_money[0] = 4850
	var lay := [[Tables.B_POWER, -6, -1], [Tables.B_POWER, -6, 2], [Tables.B_BARRACKS, 3, -2], [Tables.B_WORKS, 3, 2],
		[Tables.B_LAB, -2, 3], [Tables.B_DEPOT, -6, 5], [Tables.B_BUNKER, 1, -6], [Tables.B_TURRET, 5, -5], [Tables.B_TOWER, -4, -5]]
	for item: Array in lay:
		wd.add_building(0, int(item[0]), s.x + int(item[1]), s.y + int(item[2]), true)
	wd.order_wall_line(0, s.x - 2, s.y - 8, s.x + 6, s.y - 8)
	wd._recompute_power()
	for k in 3:
		_army.append(wd.add_unit(0, Tables.U_TANK, s.x + 2 + k * 2, s.y - 3))
	for k in 8:
		_army.append(wd.add_unit(0, Tables.U_RIFLES, s.x - 1 + k % 4, s.y - 3 - k / 4))
	await _secs(1.0)
	for b in wd.b_top:
		if wd.b_hp[b] > 0 and wd.b_side[b] == 0:
			match wd.b_type[b]:
				Tables.B_BARRACKS:
					battle.train_at(b, Tables.U_ROCKETS)
					battle.train_at(b, Tables.U_RIFLES)
				Tables.B_WORKS:
					battle.train_at(b, Tables.U_TANK)
				Tables.B_LAB:
					wd.order_research(0, b, 0)
	_reveal()
	_camera(Vector3(s.x + 0.5, 0, s.y - 0.5), 17.0)
	await _secs(_wait if _wait >= 0.0 else 3.0)
	battle.hud._tab = Hud.TAB_RES if research else Hud.TAB_BUILD
	battle.hud._card_closed = false
	battle.hud._fill()
	if not research and not OS.get_cmdline_user_args().has("--phone-ui"):
		# A second factory being placed on open ground beside the base. (Not
		# with the phone interface, where the BUILD HERE bar covers the tabs.)
		battle.begin_place(Tables.B_WORKS)
		var site := battle._nearest_site(Tables.B_WORKS, Vector2i(s.x + 8, s.y - 3))
		battle.view.ghost_cell = site
		_camera(Vector3((s.x + site.x) * 0.5 + 1.5, 0, (s.y + site.y) * 0.5), 17.0)
	await _secs(1.0)


## The river bridge at Warden's Keep, stormed under the bridgehead's guns.
func _bridge() -> void:
	_reveal()
	_interface(_hud)
	for k in 5:
		_army.append(wd.add_unit(0, Tables.U_TANK, 44 + k * 2, 57))
	for k in 3:
		_army.append(wd.add_unit(0, Tables.U_IFV, 45 + k * 3, 60))
	for k in 16:
		_army.append(wd.add_unit(0, [Tables.U_RIFLES, Tables.U_RIFLES, Tables.U_ROCKETS, Tables.U_MARKSMEN][k % 4], 45 + k % 5, 54 + k / 5))
	_army.append(wd.add_unit(0, Tables.U_ARTY, 44, 63))
	_army.append(wd.add_unit(0, Tables.U_ARTY, 52, 63))
	for k in 4:
		wd.add_unit(1, Tables.U_TANK, 42 + k * 4, 38)
	wd.add_unit(1, Tables.U_IFV, 44, 36)
	wd.add_unit(1, Tables.U_IFV, 53, 36)
	for k in 12:
		wd.add_unit(1, Tables.U_RIFLES if k % 3 != 0 else Tables.U_ROCKETS, 44 + k % 6, 40 + k / 6)
	var wrecks: Array[int] = [wd.add_unit(0, Tables.U_TANK, 50, 55), wd.add_unit(1, Tables.U_TANK, 50, 41), wd.add_unit(0, Tables.U_IFV, 43, 58)]
	_order(_army, 48, 41)
	_camera(Vector3(48.0, 0, 47.0), 15.0)
	await _story(_wait if _wait >= 0.0 else 9.0, wrecks, [Vector2i(45, 44)])


## Armour climbs the south-west ramp to the Keep under its bunkers and guns.
func _keep() -> void:
	_reveal()
	_interface(_hud)
	for k in 6:
		_army.append(wd.add_unit(0, Tables.U_TANK, 33 + k % 3 * 2, 27 + k / 3 * 2))
	for k in 3:
		_army.append(wd.add_unit(0, Tables.U_IFV, 39 + k * 2, 30))
	for k in 12:
		_army.append(wd.add_unit(0, Tables.U_RIFLES if k % 3 != 2 else Tables.U_ROCKETS, 34 + k % 4, 25 + k / 4))
	for k in 3:
		_army.append(wd.add_unit(0, Tables.U_ARTY, 35 + k * 3, 35))
	var wrecks: Array[int] = [wd.add_unit(0, Tables.U_TANK, 37, 27), wd.add_unit(0, Tables.U_IFV, 41, 28)]
	if _hud:
		_say = ["wren", "His power plants on the Keep's east side are out in the open. Cut them and half his guns go dark."]
	_order(_army, 37, 18)
	_camera(Vector3(39.0, 0, 23.0), 17.0)
	await _story(_wait if _wait >= 0.0 else 9.0, wrecks, [Vector2i(36, 19)])


## Two armoured columns meet in the open country south of the river.
func _push() -> void:
	_reveal()
	_interface(_hud)
	for k in 10:
		_army.append(wd.add_unit(0, Tables.U_TANK, 57 + k % 5 * 2, 74 + k / 5 * 2))
	for k in 4:
		_army.append(wd.add_unit(0, Tables.U_IFV, 57 + k * 3, 79))
	for k in 16:
		_army.append(wd.add_unit(0, Tables.U_RIFLES if k % 4 != 3 else Tables.U_ROCKETS, 56 + k % 8, 72 + k / 8))
	_army.append(wd.add_unit(0, Tables.U_ARTY, 60, 83))
	_army.append(wd.add_unit(0, Tables.U_ARTY, 64, 83))
	for k in 8:
		wd.add_unit(1, Tables.U_TANK, 55 + k * 2, 62 - k % 2)
	for k in 4:
		wd.add_unit(1, Tables.U_IFV, 57 + k * 3, 59)
	for k in 12:
		wd.add_unit(1, Tables.U_RIFLES if k % 3 != 0 else Tables.U_ROCKETS, 57 + k % 6, 64 + k / 6)
	var wrecks: Array[int] = [wd.add_unit(0, Tables.U_TANK, 60, 70), wd.add_unit(1, Tables.U_TANK, 64, 66),
		wd.add_unit(1, Tables.U_IFV, 57, 67), wd.add_unit(1, Tables.U_TANK, 68, 64)]
	_order(_army, 62, 62)
	var foe: PackedInt32Array = []
	for i in wd.u_top:
		if wd.u_hp[i] > 0 and wd.u_side[i] == 1:
			foe.append(i)
	wd.order_move(1, foe, 62, 76, true, Battle.ATTACK_ZONE)
	_camera(Vector3(62.0, 0, 67.5), 17.0)
	await _story(_wait if _wait >= 0.0 else 8.0, wrecks, [])


## Frames from a grid over the whole level, fog cleared, interface hidden.
func _explore() -> void:
	_reveal()
	_interface(false)
	var base := _out.get_basename()
	var step := 16
	for z in range(8, wd.h, step):
		for x in range(8, wd.w, step):
			_camera(Vector3(x, 0, z), 24.0)
			await _secs(0.6)
			await _snap("%s_%02d_%02d.png" % [base, x, z])


# --- The fight's timing ---------------------------------------------------------

## Lets the fight run for `secs`. The `wrecks` are knocked out at once, so
## they burn under full columns of smoke by the end; two more vehicles in
## the middle of the picture go halfway through, a building in `fall` comes
## down two seconds before the end, and two vehicles brew up just before the
## picture, so it catches their fireballs at two stages.
func _story(secs: float, wrecks: Array[int], fall: Array[Vector2i]) -> void:
	secs = maxf(secs, 6.0)
	await _secs(secs - 5.0)
	for i in wrecks:
		if i >= 0 and wd.u_hp[i] > 0:
			var at := battle.view.unit_pos(i)
			wd._kill_unit(i, 1 - wd.u_side[i], 0)
			if _cine:
				# Key art: the wreck burns higher and longer.
				battle.view.fx.burn(at, 30.0, 1.25, true, 45.0)
	await _secs(2.2)
	_blow(1, 0.2, 0.8)
	_blow(0, 0.2, 0.8)
	if not _say.is_empty():
		# The line takes over the radio at once and is fully typed by the end.
		battle.hud._radio_queue = [_say]
		battle.hud._radio_until = 0.0
	await _secs(1.0)
	for c in fall:
		var b := wd.occ_bld[c.y * wd.w + c.x] - 1
		if b >= 0 and wd.b_hp[b] > 0:
			wd._kill_building(b, 0)
	await _secs(1.0)
	_blow(1, 0.25, 0.75)
	await _secs(0.5)
	_blow(0, 0.3, 0.7)
	if _cine:
		_shells()
	await _secs(0.3)
	if _hud and not _army.is_empty():
		battle.select_units(_alive(_army))
		await _secs(0.12)
	_unflash()


## Key art: a few heavy shells land among the enemy just before the picture.
func _shells() -> void:
	var picked := 0
	for i in wd.u_top:
		if picked >= 3:
			return
		if wd.u_hp[i] > 0 and wd.u_side[i] == 1 and _on_screen(i, 0.15, 0.85) and (i * 7) % 3 == 0:
			var p := battle.view.unit_pos(i) + Vector3(randf_range(-0.8, 0.8), 0.0, randf_range(-0.8, 0.8))
			p.y = battle.view.terrain.ground_y(p.x, p.z)
			battle.view.fx.ground_burst(p, 1.7 + 0.3 * picked)
			picked += 1


## Knocks out a vehicle of one side that is fighting inside the middle of
## the picture (between `lo` and `hi`, as shares of the screen).
func _blow(side: int, lo: float, hi: float) -> void:
	for i in wd.u_top:
		if wd.u_hp[i] > 0 and wd.u_side[i] == side and wd.uc_kind[wd.u_cls[i]] == Tables.KIND_VEH and _on_screen(i, lo, hi):
			wd._kill_unit(i, 1 - side, 0)
			return


func _on_screen(i: int, lo: float, hi: float) -> bool:
	var cam := root.get_viewport().get_camera_3d()
	var p := battle.view.unit_pos(i)
	if cam.is_position_behind(p):
		return false
	var sp := cam.unproject_position(p)
	var r := root.get_viewport().get_visible_rect().size
	return sp.x > r.x * lo and sp.x < r.x * hi and sp.y > r.y * lo and sp.y < r.y * hi


## No unit caught white in the frame it is hit. For key art the flashes of
## light from blasts are halved too, so nearby vehicles are not washed out.
func _unflash() -> void:
	if _cine:
		for l: OmniLight3D in battle.view.fx._lights:
			l.light_energy *= 0.45
	for v: BattleView.UnitView in battle.view._uv:
		if v == null or v.flash <= 0.0:
			continue
		v.flash = 0.0
		if v.hull != null:
			v.hull.set_instance_shader_parameter("flash", 0.0)
		if v.turret != null:
			v.turret.set_instance_shader_parameter("flash", 0.0)
		for fig in v.figs:
			fig.set_instance_shader_parameter("flash", 0.0)


func _alive(ids: PackedInt32Array) -> PackedInt32Array:
	var keep: PackedInt32Array = []
	for i in ids:
		if i >= 0 and wd.u_hp[i] > 0 and wd.u_side[i] == 0:
			keep.append(i)
	return keep


# --- Helpers -------------------------------------------------------------------

func _secs(s: float) -> void:
	await create_timer(maxf(0.0, s)).timeout


func _frames(n: int) -> void:
	for k in n:
		await process_frame


func _snap(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_viewport().get_texture().get_image()
	img.save_png(path)
	print("saved ", path, " ", img.get_size())


## Fog of war off: everything is drawn as if seen.
func _reveal() -> void:
	battle.view.spectator = true
	battle.view.terrain.clear_fog()


## Shows or hides the interface, and with it the health bars over units.
func _interface(show: bool) -> void:
	if battle.hud != null:
		(battle.hud.get_parent() as CanvasLayer).visible = show
	for c in battle.view.get_children():
		if c is MultiMeshInstance3D and (c as MultiMeshInstance3D).multimesh == battle.view._bars:
			(c as MultiMeshInstance3D).visible = show


## A low, warm evening sun with long shadows, for key art.
func _dusk() -> void:
	var sun := battle.get_node_or_null("Sun") as DirectionalLight3D
	if sun != null:
		sun.rotation_degrees = Vector3(-30.0, -50.0, 0.0)
		sun.light_color = Color(1.0, 0.84, 0.66)
		sun.light_energy = 3.0
	var we := battle.get_node_or_null("Env") as WorldEnvironment
	if we != null:
		var env := we.environment
		var sky := env.sky.sky_material as ProceduralSkyMaterial
		if sky != null:
			sky.sky_top_color = Color(0.2, 0.3, 0.5)
			sky.sky_horizon_color = Color(0.82, 0.68, 0.56)
		env.ambient_light_energy = 1.0
		env.volumetric_fog_density = 0.007
		env.volumetric_fog_albedo = Color(0.95, 0.85, 0.74)


## An attack-move for the player's units, to a cell.
func _order(ids: PackedInt32Array, x: int, y: int) -> void:
	wd.order_move(0, _alive(ids), x, y, true, Battle.ATTACK_ZONE)


## Points the view at a ground point: the game's own camera, unless --cam
## (or a scene) asks for another angle, which a free camera takes.
func _camera(focus: Vector3, dist: float, pitch: float = 54.0, yaw: float = 0.0, fov: float = 32.0) -> void:
	if _cam_override.size() >= 3:
		focus = Vector3(_cam_override[0], 0, _cam_override[1])
		dist = _cam_override[2]
		if _cam_override.size() >= 4:
			pitch = _cam_override[3]
		if _cam_override.size() >= 5:
			yaw = _cam_override[4]
		if _cam_override.size() >= 6:
			fov = _cam_override[5]
	battle.rig.jump_to(focus, true)
	battle.rig.want_dist = clampf(dist, CameraRig.MIN_DIST, CameraRig.MAX_DIST)
	battle.rig.dist = battle.rig.want_dist
	var own := is_equal_approx(pitch, 54.0) and is_equal_approx(yaw, 0.0) and is_equal_approx(fov, 32.0)
	if own and dist >= CameraRig.MIN_DIST and dist <= CameraRig.MAX_DIST:
		if _cam != null:
			_cam.queue_free()
			_cam = null
		return
	if _cam == null:
		_cam = Camera3D.new()
		_cam.near = 0.3
		_cam.far = 400.0
		battle.add_child(_cam)
	_cam.fov = fov
	_cam.current = true
	_cam_focus = focus
	_cam_dist = dist
	_cam_pitch = pitch
	_cam_yaw = yaw
	_place_cam()


func _place_cam() -> void:
	var gy := maxf(0.0, battle.view.terrain.ground_y(_cam_focus.x, _cam_focus.z))
	var p := deg_to_rad(_cam_pitch)
	var y := deg_to_rad(_cam_yaw)
	var offset := Vector3(sin(y) * cos(p), sin(p), cos(y) * cos(p)) * _cam_dist
	var at := Vector3(_cam_focus.x, gy, _cam_focus.z)
	_cam.position = at + offset
	_cam.look_at(at, Vector3.UP)
