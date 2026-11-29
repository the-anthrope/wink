extends Node
## A fixed run of scenes for measuring what a frame costs on a device:
## the player's base, a fight in close, and the same fight at the widest
## zoom; then the fight again with one thing at a time switched off, to
## show what each costs. Each prints a BENCH line (read it with adb
## logcat), then the game quits. Shipped so it can be run on a phone: a
## debug build reads extra switches from user://dev_args.txt once:
##   adb shell run-as com.warwithinus.game sh -c "echo --play --bench > files/dev_args.txt"

var main: Node

const SETTLE := 2.0
const MEASURE := 7.0

## Marks the start and end of each frame's script work: one runs before
## every other node's _process, the other after.
class Mark:
	extends Node
	var at: int = 0
	func _process(_dt: float) -> void:
		at = Time.get_ticks_usec()

var _first: Mark
var _last: Mark


func _ready() -> void:
	_first = Mark.new()
	_first.process_priority = -100000
	_last = Mark.new()
	_last.process_priority = 100000
	get_tree().root.add_child.call_deferred(_first)
	get_tree().root.add_child.call_deferred(_last)
	_run.call_deferred()


func _run() -> void:
	var battle: Battle = main.get("battle")
	# A bench run on the player's phone must leave their saved battle alone.
	battle.autosave = false
	battle.record_results = false
	var vp := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	# Uncapped, so the chip runs flat out and times compare between runs
	# (capped, a phone or a PC lowers its clocks and every time stretches).
	var game_cap := Engine.max_fps
	Engine.max_fps = 0
	await get_tree().create_timer(1.5).timeout
	var wd := battle.world
	var home := Vector2(wd.map.starts[0])
	battle.rig.jump_to(Vector3(home.x + 0.5, 0, home.y - 3.0), true)
	battle.rig.want_dist = CameraRig.BASE_DIST
	await _measure("base", vp)
	# Twelve a side, meeting just in front of the player's base.
	var at := Vector2i(int(home.x) + 8, int(home.y) - 12)
	var kinds := [Tables.U_RIFLES, Tables.U_RIFLES, Tables.U_ROCKETS, Tables.U_TANK, Tables.U_IFV, Tables.U_RIFLES]
	for k in 12:
		wd.add_unit(0, kinds[k % kinds.size()], at.x - 4 + k % 4, at.y + 4 + k / 4)
		wd.add_unit(1, kinds[k % kinds.size()], at.x + 3 + k % 4, at.y - 5 - k / 4)
	wd.vis[0].fill(3)
	battle.view.terrain.clear_fog()
	battle.rig.jump_to(Vector3(at.x + 0.5, 0, at.y + 0.5), true)
	battle.rig.want_dist = CameraRig.BASE_DIST
	await _measure("fight", vp)
	battle.rig.want_dist = CameraRig.MAX_DIST
	await _measure("wide", vp)
	battle.rig.want_dist = CameraRig.BASE_DIST
	await _measure("fight", vp)
	# One thing at a time off, in the fight.
	var sun: DirectionalLight3D = battle.get_node_or_null("Sun")
	var we: WorldEnvironment = battle.get_node_or_null("Env")
	var terrain: Node = battle.view.terrain
	var canvas: CanvasLayer = battle.hud.get_parent() as CanvasLayer if battle.hud != null else null
	if sun != null:
		sun.shadow_enabled = false
		await _measure("-shadow", vp)
		sun.shadow_enabled = true
		var dist := sun.directional_shadow_max_distance
		var mode := sun.directional_shadow_mode
		sun.directional_shadow_max_distance = 32.0
		await _measure("sh32", vp)
		sun.directional_shadow_max_distance = dist
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
		await _measure("sh1x", vp)
		sun.directional_shadow_mode = mode
	if we != null:
		we.environment.glow_enabled = false
		await _measure("-glow", vp)
		we.environment.glow_enabled = Stage.is_high() or Stage.PHONE_GLOW
	var props: Array[Node] = terrain.find_children("*", "MultiMeshInstance3D", true, false)
	for n in props:
		(n as Node3D).visible = false
	await _measure("-props", vp)
	for n in props:
		(n as Node3D).visible = true
	var ground: Array = terrain.get("_ground_pieces")
	for n: Node3D in ground:
		n.visible = false
	await _measure("-ground", vp)
	for n: Node3D in ground:
		n.visible = true
	if canvas != null:
		canvas.visible = false
		await _measure("-hud", vp)
		canvas.visible = true
	var vpo := get_viewport()
	var scale := vpo.scaling_3d_scale
	vpo.scaling_3d_scale = 0.5
	await _measure("s0.50", vp)
	vpo.scaling_3d_scale = scale
	Engine.max_fps = 30
	await _measure("cap30", vp)
	Engine.max_fps = game_cap
	print("BENCH done")
	get_tree().quit()


func _measure(label: String, vp: RID) -> void:
	await get_tree().create_timer(SETTLE).timeout
	var t := 0.0
	var frames := 0
	var gpu := 0.0
	var cpu := 0.0
	var proc := 0.0
	var prims := 0.0
	var draws := 0.0
	var worst := 0.0
	while t < MEASURE:
		await get_tree().process_frame
		var dt := get_process_delta_time()
		t += dt
		frames += 1
		worst = maxf(worst, dt)
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(vp)
		cpu += RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu()
		proc += maxf(0.0, float(_last.at - _first.at) / 1000.0)
		prims += Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
		draws += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
	var n := float(frames)
	print("BENCH %-5s fps %.1f  frame %.1f ms (worst %.0f)  gpu %.1f ms  render-cpu %.1f ms  scripts %.1f ms  prims %dk  draws %d  cap %d" % [
		label, n / t, t * 1000.0 / n, worst * 1000.0, gpu / n, cpu / n, proc / n, int(prims / n / 1000.0), int(draws / n), Engine.max_fps])
