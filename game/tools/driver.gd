extends Node
## Plays the first minute with real touch events and saves pictures, to
## check the whole touch flow without a phone.
## Run: godot --path game -- --play --drive --out=<folder>

var main: Node
var out := "user://"


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.trim_prefix("--out=")
	_run.call_deferred()


func _tap(pos: Vector2) -> void:
	var e := InputEventScreenTouch.new()
	e.index = 0
	e.position = pos
	e.pressed = true
	Input.parse_input_event(e)
	await get_tree().create_timer(0.08, true, false, true).timeout
	var u := InputEventScreenTouch.new()
	u.index = 0
	u.position = pos
	u.pressed = false
	Input.parse_input_event(u)
	await get_tree().create_timer(0.15, true, false, true).timeout


func _centre(c: Control) -> Vector2:
	return c.get_global_rect().get_center()


func _shot(file: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join(file))


func _wait(sim_seconds: float) -> void:
	Engine.time_scale = 6.0
	await get_tree().create_timer(sim_seconds).timeout
	Engine.time_scale = 1.0
	await get_tree().create_timer(0.3).timeout


func _run() -> void:
	await get_tree().create_timer(3.0).timeout
	var battle: Battle = main.get("battle")
	var hud: Hud = battle.hud
	battle.world.s_money[0] = 4000
	await _shot("1_start.png")
	await _tap(_centre(hud._slots[0]))
	await get_tree().create_timer(0.6).timeout
	await _shot("2_placing.png")
	await _tap(_centre(hud._place_ok))
	await _tap(_centre(hud._slots[1]))
	await get_tree().create_timer(0.5).timeout
	await _tap(_centre(hud._place_ok))
	await _wait(10.0)
	await _shot("3_building.png")
	await _wait(12.0)
	await _tap(_centre(hud._tabs[0]))
	await _tap(_centre(hud._slots[2]))
	await get_tree().create_timer(0.5).timeout
	await _tap(_centre(hud._place_ok))
	await _tap(_centre(hud._tabs[1]))
	for k in 4:
		await _tap(_centre(hud._slots[0]))
	await _tap(_centre(hud._slots[1]))
	await _shot("4_queue.png")
	await _wait(40.0)
	await _tap(_centre(hud._tabs[2]))
	await _tap(_centre(hud._slots[2]))
	await _tap(_centre(hud._slots[1]))
	await _wait(35.0)
	battle.select_kind(-1)
	await get_tree().create_timer(0.2).timeout
	await _shot("5_army.png")
	await _tap(Vector2(900, 300))
	await _wait(4.0)
	await _shot("6_moving.png")
	print("driver: units=%d built=%d blds=%d sel=%d" % [battle.world.s_units[0], battle.world.s_built[0], battle.world.count_buildings(0, 2, true), battle.sel_units.size()])
	get_tree().quit()
