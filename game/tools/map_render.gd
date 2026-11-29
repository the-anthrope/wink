extends SceneTree
## Renders every battlefield straight down with the game's own 3D view (its
## terrain, woods, water, roads and buildings; no units, no fog) and saves
## each as a picture for the menus: the briefing's survey, the skirmish map
## and the campaign dossier. One picture per map, north up, one cell to a
## fixed number of pixels, the map filling the picture exactly.
##
##   godot --path game --resolution 1400x1400 --script res://tools/map_render.gd [key ...]
##
## Keys are the campaign levels (t1, t2, m1...), "skirmish" (Black Soil) and
## "province" (the whole province, for the campaign screen);
## with none, all of them. Pictures go to res://assets/maps/<key>.jpg.

const OUT := "res://assets/maps/"
const LONG_SIDE := 960   ## Pixels along the map's longer side.

var _keys: PackedStringArray = []
var _i := -1
var _frames := 0
var _holder: Node3D
var _view: BattleView
var _world: World


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	_keys = PackedStringArray(args) if args.size() > 0 else PackedStringArray(Array(CampaignMaps.keys()) + ["skirmish", "province"])
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))


func _process(dt: float) -> bool:
	if _holder == null:
		_i += 1
		if _i >= _keys.size():
			return true
		_build(_keys[_i])
		_frames = 0
		return false
	_view.sync(dt, 1.0)
	_frames += 1
	if _frames == 8:
		_save(_keys[_i])
		_holder.queue_free()
		_holder = null
	return false


func _build(key: String) -> void:
	if key == "province":
		var data := CampaignMaps.province().finish()
		_world = World.new(data["map"], 2, PackedInt32Array([0, 1]), PackedInt32Array([0, 1]))
		CampaignMaps.populate(_world, data, 0, 1)
	elif key == "skirmish":
		_world = World.new(MapData.fortress(), 2, PackedInt32Array([0, 1]), PackedInt32Array([0, 1]))
		_world.setup_skirmish()
		_world.setup_fortress(1)
	else:
		_world = Mission.create_world(key, 1, 0)
	# The ground and what is built on it; no units.
	for i in _world.u_top:
		_world.u_hp[i] = 0
	_holder = Node3D.new()
	root.add_child(_holder)
	Stage.add_lighting(_holder, 160.0)
	_view = BattleView.new()
	_holder.add_child(_view)
	_view.setup(_world, 0, true)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.keep_aspect = Camera3D.KEEP_HEIGHT
	cam.size = maxf(_world.w, _world.h)
	cam.near = 1.0
	cam.far = 400.0
	cam.position = Vector3(_world.w * 0.5, 150.0, _world.h * 0.5)
	cam.rotation_degrees = Vector3(-90, 0, 0)
	_holder.add_child(cam)
	cam.current = true


func _save(key: String) -> void:
	var img := root.get_viewport().get_texture().get_image()
	var side := float(mini(img.get_width(), img.get_height()))
	var m := maxf(_world.w, _world.h)
	var ppu := side / m
	var size := Vector2(_world.w, _world.h) * ppu
	var at := (Vector2(img.get_width(), img.get_height()) - size) * 0.5
	var crop := img.get_region(Rect2i(Vector2i(at.round()), Vector2i(size.round())))
	var k := float(LONG_SIDE) / m
	crop.resize(int(round(_world.w * k)), int(round(_world.h * k)), Image.INTERPOLATE_LANCZOS)
	var path := ProjectSettings.globalize_path(OUT + key + ".jpg")
	crop.save_jpg(path, 0.86)
	print("saved ", key, " ", crop.get_width(), "x", crop.get_height(), " -> ", path)
