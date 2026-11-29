extends SceneTree
## Loads every script in the project and reports any that fail to compile.
## Run: godot --headless --path game --script res://tools/parse_check.gd


func _init() -> void:
	var bad := 0
	for path in _scripts("res://"):
		var s: Script = load(path)
		if s == null or not s.can_instantiate() and not s.is_abstract():
			print("BAD  ", path)
			bad += 1
	print("parse check: %d bad" % bad)
	quit(1 if bad > 0 else 0)


func _scripts(dir_path: String) -> PackedStringArray:
	var out: PackedStringArray = []
	var dir := DirAccess.open(dir_path)
	# A folder with a .gdignore is not part of the project, as in the editor
	# (android/build, the Gradle template, holds Android-only test scripts).
	if dir == null or dir.file_exists(".gdignore"):
		return out
	for sub in dir.get_directories():
		if sub.begins_with("."):
			continue
		out.append_array(_scripts(dir_path.path_join(sub)))
	for f in dir.get_files():
		if f.ends_with(".gd"):
			out.append(dir_path.path_join(f))
	return out
