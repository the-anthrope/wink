extends Node3D
## Lays every model out on a table and saves a picture, for checking looks.
## Run: godot --path game res://tools/preview.tscn -- out.png [close]

var _frames := 0
var _out := "user://preview.png"
var _close := false


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_out = args[0]
	_close = args.size() > 1 and args[1] == "close"
	if args.size() > 1 and args[1].begins_with("b"):
		_buildings(args[1])
		return
	Stage.add_lighting(self, 30.0)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(40, 40)
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.3, 0.36, 0.2)
	gm.roughness = 1.0
	pm.material = gm
	ground.mesh = pm
	add_child(ground)
	var x := -4.5 if not _close else -3.4
	for cls in Tables.UNITS.size():
		var d := ModelKit.unit(cls)
		var root := Node3D.new()
		root.position = Vector3(x, 0, 2.2 if not _close else 0.6)
		root.rotation.y = 0.6
		add_child(root)
		_spawn(root, d, cls % 2)
		x += 1.3 if not _close else (0.55 if cls < 3 else 1.05)
	if not _close:
		x = -7.0
		for type in Tables.BUILDINGS.size():
			var d := ModelKit.building(type)
			var size: int = Tables.BUILDINGS[type]["size"]
			x += float(size) * 0.5
			var root := Node3D.new()
			root.position = Vector3(x, 0, -1.5)
			add_child(root)
			_spawn(root, d, type % 2)
			x += float(size) * 0.5 + 0.5
		var px := -5.0
		for key in ["conifer", "broadleaf", "rock", "boulder", "ruin", "bush", "rubble", "flag"]:
			var mi := MeshInstance3D.new()
			mi.mesh = ModelKit.prop(key)
			if mi.mesh.surface_get_material(0) == null:
				var sm := StandardMaterial3D.new()
				sm.vertex_color_use_as_albedo = true
				mi.material_override = sm
			mi.position = Vector3(px, 0, 4.2)
			add_child(mi)
			px += 1.2
	var cam := Camera3D.new()
	cam.fov = 30.0
	add_child(cam)
	if _close:
		# Frame the four vehicles (the soldiers have their own view tool).
		cam.look_at_from_position(Vector3(-0.2, 3.5, 3.75), Vector3(-0.2, 0.1, 0.55))
	else:
		cam.look_at_from_position(Vector3(0.5, 13.0, 15.0), Vector3(0.5, 0.0, 0.6))


## Close views of buildings from the game camera's angle.
## "bA" = the four large ones, "bB" = the small ones, "b<n>" = one, very close.
func _buildings(mode: String) -> void:
	Stage.add_lighting(self, 30.0)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(60, 60)
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.2, 0.25, 0.12)
	gm.roughness = 1.0
	pm.material = gm
	ground.mesh = pm
	add_child(ground)
	var set_a: Array[int] = [Tables.B_HQ, Tables.B_BARRACKS, Tables.B_WORKS, Tables.B_POWER]
	var set_b: Array[int] = [Tables.B_LAB, Tables.B_DEPOT, Tables.B_BUNKER, Tables.B_TURRET, Tables.B_WALL, Tables.B_TOWER]
	var types: Array[int] = set_a if mode == "bA" else set_b
	if mode != "bA" and mode != "bB":
		types = [int(mode.trim_prefix("b"))]
	var total := 0.0
	for t in types:
		total += float(Tables.BUILDINGS[t]["size"]) + 0.5
	var x := -total * 0.5
	for t in types:
		var size: float = float(Tables.BUILDINGS[t]["size"])
		x += size * 0.5 + 0.25
		var root := Node3D.new()
		root.position = Vector3(x, 0, 0)
		add_child(root)
		_spawn(root, ModelKit.building(t), 0 if types.size() == 1 else t % 2)
		x += size * 0.5 + 0.25
	var cam := Camera3D.new()
	cam.fov = 32.0
	add_child(cam)
	var dist := maxf(total * 1.05, 6.0)
	var aim := Vector3(0, 0.3, 0.2)
	if types.size() == 1:
		# One building: frame all of it, however tall, a little closer.
		var h: float = float(ModelKit.building(types[0])["height"])
		aim = Vector3(0, h * 0.38, 0.0)
		dist = maxf(total * 1.25 + h * 0.9, 3.6)
	var dir := Vector3(0, sin(deg_to_rad(54.0)), cos(deg_to_rad(54.0)))
	cam.look_at_from_position(aim + dir * dist, aim)


func _spawn(root: Node3D, d: Dictionary, party: int) -> void:
	var p: Dictionary = Parties.LIST[party]
	var parts: Array[MeshInstance3D] = []
	if d.get("figure") != null:
		var fig := MeshInstance3D.new()
		fig.mesh = d["figure"]
		fig.scale = Vector3.ONE * 1.25
		root.add_child(fig)
		parts.append(fig)
	if d.get("hull") != null:
		var mi := MeshInstance3D.new()
		mi.mesh = d["hull"]
		root.add_child(mi)
		parts.append(mi)
	if d.get("turret") != null:
		var mi := MeshInstance3D.new()
		mi.mesh = d["turret"]
		mi.position = d["pivot"]
		mi.rotation.y = 0.5
		root.add_child(mi)
		parts.append(mi)
	if d.get("spin") != null:
		var mi := MeshInstance3D.new()
		mi.mesh = d["spin"]
		mi.position = d["spin_pos"]
		root.add_child(mi)
		parts.append(mi)
	for mi in parts:
		mi.set_instance_shader_parameter("team_color", p["team"])
		mi.set_instance_shader_parameter("paint", p["paint"])


func _process(_dt: float) -> void:
	_frames += 1
	if _frames == 8:
		get_viewport().get_texture().get_image().save_png(_out)
		get_tree().quit()
