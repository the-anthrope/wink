class_name Icons
extends RefCounted
## Button pictures, rendered once from the real models so they always match
## what is on the battlefield.

static var units: Dictionary = {}
static var buildings: Dictionary = {}
static var _started: bool = false


static func bake(host: Node, party: int) -> void:
	if _started or DisplayServer.get_name() == "headless":
		return
	_started = true
	var vp := SubViewport.new()
	vp.size = Vector2i(160, 160)
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.msaa_3d = Viewport.MSAA_4X
	host.add_child(vp)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -40, 0)
	sun.light_energy = 1.6
	vp.add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-20, 140, 0)
	fill.light_energy = 0.5
	vp.add_child(fill)
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.7, 0.75, 0.85)
	env.ambient_light_energy = 0.7
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var cam := Camera3D.new()
	cam.fov = 24.0
	vp.add_child(cam)
	var p: Dictionary = Parties.LIST[party]
	for pass_i in 2:
		var count := Tables.UNITS.size() if pass_i == 0 else Tables.BUILDINGS.size()
		for idx in count:
			var d: Dictionary = ModelKit.unit(idx) if pass_i == 0 else ModelKit.building(idx)
			var root := Node3D.new()
			vp.add_child(root)
			var parts: Array[MeshInstance3D] = []
			if d.get("figure") != null:
				var mi := MeshInstance3D.new()
				mi.mesh = d["figure"]
				root.add_child(mi)
				parts.append(mi)
			for key: String in ["hull", "turret", "spin"]:
				if d.get(key) != null:
					var mi := MeshInstance3D.new()
					mi.mesh = d[key]
					if key == "turret":
						mi.position = d["pivot"]
					elif key == "spin":
						mi.position = d["spin_pos"]
					root.add_child(mi)
					parts.append(mi)
			for mi in parts:
				mi.set_instance_shader_parameter("team_color", p["team"])
				mi.set_instance_shader_parameter("paint", p["paint"])
			root.rotation.y = 0.65
			var extent := 0.75
			var look_y: float = float(d["height"]) * 0.42
			if pass_i == 1:
				extent = float(Tables.BUILDINGS[idx]["size"]) * 0.78 + 0.25
			elif d.get("figure") != null:
				extent = 0.26
			var dist := extent / tan(deg_to_rad(12.0))
			cam.look_at_from_position(Vector3(0, look_y, 0) + Vector3(0, 0.62, 0.78).normalized() * dist, Vector3(0, look_y, 0))
			await RenderingServer.frame_post_draw
			await RenderingServer.frame_post_draw
			var tex := ImageTexture.create_from_image(vp.get_texture().get_image())
			if pass_i == 0:
				units[idx] = tex
			else:
				buildings[idx] = tex
			root.queue_free()
			await host.get_tree().process_frame
	vp.queue_free()
