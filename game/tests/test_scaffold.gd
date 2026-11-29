extends TestCase
## Checks that the project scaffold is wired up. No game rules are tested
## here because none exist yet.

const FOLDERS: PackedStringArray = ["boot", "sim", "view", "ui", "data", "parties", "tests"]


func test_project_name() -> void:
	check_eq(ProjectSettings.get_setting("application/config/name"), "War Within Us", "project name")


func test_landscape_orientation() -> void:
	check_eq(
		ProjectSettings.get_setting("display/window/handheld/orientation"),
		DisplayServer.SCREEN_SENSOR_LANDSCAPE,
		"handheld orientation",
	)


func test_folders_exist() -> void:
	for folder in FOLDERS:
		check(DirAccess.dir_exists_absolute("res://" + folder), "missing folder res://" + folder)


## The first scene is the splash loader; it hands over to the game's root,
## a Control.
func test_main_scene_loads() -> void:
	var path: String = ProjectSettings.get_setting("application/run/main_scene")
	var scene: PackedScene = load(path)
	check(scene != null, "main scene did not load: " + path)
	if scene != null:
		var first := scene.instantiate()
		check(first is CanvasLayer, "the first scene is the splash loader")
		first.free()
	# Every script the game runs must compile: a scene can still load with a
	# broken script behind it, so check the scripts themselves.
	for sp: String in ["res://boot/main.gd", "res://battle/battle.gd", "res://ui/hud.gd", "res://ui/menu/game_menu.gd"]:
		var sc: GDScript = load(sp)
		check(sc != null and sc.can_instantiate(), "%s compiles" % sp)
	var game: PackedScene = load("res://boot/boot.tscn")
	check(game != null, "the game's root scene loads")
	if game != null:
		var root := game.instantiate()
		check(root is Control, "the game's root should be a Control")
		root.free()
