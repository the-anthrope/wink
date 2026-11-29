class_name SaveGame
extends RefCounted
## Saving and resuming a battle in progress. A save is the whole world
## state (every array of World, each opponent's memory, each team's intel,
## the mission script's progress) plus a small "meta" dictionary the battle
## fills in (mode, level, difficulty, camera...).
##
## Fields are found by reflection: every script variable of World, MapData,
## SkirmishAI, Intel and Mission is stored as it is, so a new field is saved
## without anyone remembering to add it here. Only plain values can be
## stored (numbers, strings, vectors, packed arrays, and arrays and
## dictionaries of those). The objects World holds (its map, opponents,
## intel and mission) are each built again on restore and their fields
## written back. Any other object anywhere stops the save with an error, so
## a new field that holds one cannot quietly break resuming.
##
## Not stored, because they are built again:
##   the table columns World copies from Tables (uc_*, bc_*, wp_*, tr_*)
##   pathfinders, which are scratch space (World._pf, SkirmishAI._router)
##   the sight caches (World._vis_cache, _u_seen, _b_seen): their keys are
##   cleared on restore, so the next vision update works each one out again
##   from the same state and gets the same cells.
##
## On disk: the save itself, zstd-compressed (store_var), and beside it a
## small text file (path + ".meta") with the meta dictionary, so the main
## menu can show CONTINUE without unpacking the whole battle. Both are
## written to a temporary file first and then renamed over the old one, so
## a battle killed halfway through an autosave keeps its previous save.

const AUTOSAVE := "user://autosave.save"
const VERSION := 1

## World fields that hold objects, each handled on its own (_pf is not saved).
const _WORLD_OBJECTS: Array[String] = ["map", "ais", "intel", "mission", "_pf"]
## World fields that are caches of other fields, rebuilt after restore.
const _WORLD_CACHES: Array[String] = ["_vis_cache", "_u_seen", "_b_seen", "_u_seen_key", "_b_seen_key"]
## Prefixes of the World fields copied from Tables by its constructor.
const _TABLE_PREFIXES: Array[String] = ["uc_", "bc_", "wp_", "tr_"]
## The opponent's level is a row of Tables.AI_LEVELS: its index is saved instead.
const _AI_SKIP: Array[String] = ["level"]
## How the summary file begins (ConfigFile writes its first section first).
const _META_HEAD := "[save]"


## Everything needed to rebuild `world` exactly, plus `meta` as given.
## Every value is a copy: the world can go on without changing it. Empty
## (with an error logged) if something in the world cannot be saved.
static func capture(world: World, meta: Dictionary) -> Dictionary:
	var problems: PackedStringArray = []
	var data := _capture(world, meta, problems)
	if not problems.is_empty():
		push_error("SaveGame: cannot save this battle: " + "; ".join(problems))
		return {}
	return data


## What would stop capture() from saving this world: each object or other
## value a save cannot hold, and where it is. Empty when it can be saved.
static func problems(world: World, meta: Dictionary = {}) -> PackedStringArray:
	var found: PackedStringArray = []
	_capture(world, meta, found)
	return found


## Rebuilds a World (with its opponents, intel and mission) from capture().
## Returns null if the data cannot be used.
static func restore(data: Dictionary) -> World:
	if not _usable(data):
		return null
	var map := MapData.new()
	_apply(map, data["map"])
	var fields: Dictionary = data["world"]
	var sides: Variant = fields.get("n_sides")
	var teams: Variant = fields.get("s_team")
	var parties: Variant = fields.get("s_party")
	if typeof(sides) != TYPE_INT or int(sides) <= 0 or not teams is PackedInt32Array or not parties is PackedInt32Array:
		return null
	if map.w <= 0 or map.h <= 0 or map.terrain.size() != map.w * map.h or map.height.size() != map.w * map.h:
		return null
	var world := World.new(map, sides, teams, parties)
	_apply(world, fields)
	# The sight caches were not saved: a cleared key makes the next vision
	# update work that unit's or building's view out again.
	for name: String in ["_u_seen_key", "_b_seen_key"]:
		var keys: Variant = world.get(name)
		if keys is PackedInt32Array:
			var cleared: PackedInt32Array = keys
			cleared.fill(-1)
			world.set(name, cleared)

	world.ais.clear()
	for rec: Variant in data["ais"]:
		if not rec is Dictionary or not rec.get("fields") is Dictionary:
			return null
		var ai_fields: Dictionary = rec["fields"]
		var level := clampi(int(rec.get("level", 0)), 0, Tables.AI_LEVELS.size() - 1)
		var ai := SkirmishAI.new(int(ai_fields.get("side", 0)), level, world)
		_apply(ai, ai_fields)
		if rec.get("level_row") is Dictionary:
			ai.level = (rec["level_row"] as Dictionary).duplicate(true)
		world.ais.append(ai)

	world.intel.clear()
	for rec: Variant in data["intel"]:
		if not rec is Dictionary:
			return null
		var it := Intel.new(int(rec.get("team", 0)))
		_apply(it, rec)
		world.intel.append(it)

	world.mission = null
	if data["mission"] is Dictionary:
		var m := Mission.new()
		_apply(m, data["mission"])
		world.mission = m
	return world


## Writes a capture() to disk, replacing any save there. False if nothing was
## written (an empty capture, which has already logged why, writes nothing).
static func write(data: Dictionary, path: String = AUTOSAVE) -> bool:
	if data.is_empty():
		return false
	if not _usable(data):
		push_error("SaveGame: refusing to write an unusable save to %s" % path)
		return false
	var dir := path.get_base_dir()
	if dir != "" and not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var tmp := path + ".tmp"
	var f := FileAccess.open_compressed(tmp, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		push_error("SaveGame: cannot write %s (%s)" % [tmp, error_string(FileAccess.get_open_error())])
		return false
	var stored := f.store_var(data)
	f.close()
	var size := _size_of(tmp)
	if not stored or size <= 0:
		push_error("SaveGame: writing %s failed" % tmp)
		DirAccess.remove_absolute(tmp)
		return false
	var meta_tmp := _meta_path(path) + ".tmp"
	var meta_ok := _write_meta(meta_tmp, data["meta"], size)
	if not _replace(tmp, path):
		push_error("SaveGame: cannot move %s over %s" % [tmp, path])
		return false
	# Without a summary that matches, peek() reads the meta from the save itself.
	if not meta_ok or not _replace(meta_tmp, _meta_path(path)):
		for p: String in [meta_tmp, _meta_path(path)]:
			if FileAccess.file_exists(p):
				DirAccess.remove_absolute(p)
	return true


## The whole save, or an empty dictionary if there is none or it is unusable.
static func read(path: String = AUTOSAVE) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return {}
	# store_var writes the length first. A length that does not match the
	# file is a damaged save; reading on would try to allocate whatever the
	# damage says.
	var length := f.get_length()
	if length < 8 or f.get_32() != length - 4:
		f.close()
		return {}
	f.seek(0)
	var value: Variant = f.get_var()
	f.close()
	if value is Dictionary and _usable(value):
		return value
	return {}


static func exists(path: String = AUTOSAVE) -> bool:
	return not peek(path).is_empty()


## Only the meta dictionary of a save, cheaply, for the menu's CONTINUE
## button. Empty if there is no usable save.
static func peek(path: String = AUTOSAVE) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var cfg := _read_meta(_meta_path(path))
	if cfg != null:
		var version: Variant = cfg.get_value("save", "version", -1)
		var bytes: Variant = cfg.get_value("save", "bytes", -1)
		var meta: Variant = cfg.get_value("save", "meta", null)
		if typeof(version) == TYPE_INT and version == VERSION and typeof(bytes) == TYPE_INT and bytes == _size_of(path) and meta is Dictionary:
			return meta
	# No summary, or one left from an earlier save (a write cut short between
	# its two renames): read the save itself and write the summary again.
	var data := read(path)
	if data.is_empty():
		return {}
	_write_meta(_meta_path(path), data["meta"], _size_of(path))
	return data["meta"]


static func erase(path: String = AUTOSAVE) -> void:
	for p: String in [path, _meta_path(path), path + ".tmp", _meta_path(path) + ".tmp"]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)


# --- Capture -----------------------------------------------------------------

static func _capture(world: World, meta: Dictionary, problems: PackedStringArray) -> Dictionary:
	var why := _problem(meta)
	if why != "":
		problems.append("meta" + why)
	var skip := _names(_WORLD_OBJECTS + _WORLD_CACHES)
	var have := {}
	for p: Dictionary in world.get_property_list():
		var name: String = p["name"]
		have[name] = true
		for prefix in _TABLE_PREFIXES:
			if name.begins_with(prefix):
				skip[name] = true
	# A renamed cache would otherwise be half saved: its keys without its contents.
	for name: String in skip:
		if not have.has(name):
			problems.append("World has no field %s, which SaveGame leaves out of saves: update its lists" % name)
	var data := {
		"version": VERSION,
		"meta": meta.duplicate(true),
		"map": _fields_of(world.map, "World.map", {}, problems) if _exactly(world.map, MapData, "World.map", problems) else {},
		"world": _fields_of(world, "World", skip, problems),
		"ais": [],
		"intel": [],
		"mission": null,
	}
	for k in world.ais.size():
		var ai: Variant = world.ais[k]
		if not _exactly(ai, SkirmishAI, "World.ais[%d]" % k, problems):
			continue
		var rec := {"fields": _fields_of(ai, "World.ais[%d]" % k, _names(_AI_SKIP), problems)}
		var level := (ai as SkirmishAI).level_index
		rec["level"] = clampi(level, 0, Tables.AI_LEVELS.size() - 1)
		if (ai as SkirmishAI).level != Tables.AI_LEVELS[rec["level"]]:
			# Not a row of the table (changed by a script?): keep it as it is.
			rec["level_row"] = (ai as SkirmishAI).level.duplicate(true)
		data["ais"].append(rec)
	for k in world.intel.size():
		var it: Intel = world.intel[k]
		if _exactly(it, Intel, "World.intel[%d]" % k, problems):
			data["intel"].append(_fields_of(it, "World.intel[%d]" % k, {}, problems))
	if world.mission != null and _exactly(world.mission, Mission, "World.mission", problems):
		data["mission"] = _fields_of(world.mission, "World.mission", {}, problems)
	return data


## True if `obj` is an instance of exactly `script`, the class restore()
## rebuilds it as (a subclass would come back as its parent).
static func _exactly(obj: Variant, script: Script, where: String, problems: PackedStringArray) -> bool:
	if is_instance_valid(obj) and (obj as Object).get_script() == script:
		return true
	problems.append("%s%s, which a save cannot rebuild (only %s)" % [where, _describe(obj) if obj != null else " is null", script.get_global_name()])
	return false


## The script variables of an object as {name: copy of the value}, leaving
## out those in `skip`. Pathfinders and empty object fields are left out:
## whatever builds the object makes them. Anything else that is not plain
## is added to `problems`.
static func _fields_of(obj: Object, where: String, skip: Dictionary, problems: PackedStringArray) -> Dictionary:
	var out := {}
	for p: Dictionary in obj.get_property_list():
		if int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE == 0:
			continue
		var name: String = p["name"]
		if skip.has(name):
			continue
		var value: Variant = obj.get(name)
		if typeof(value) == TYPE_OBJECT or int(p["type"]) == TYPE_OBJECT:
			if not is_instance_valid(value) or value is Pathfinder:
				continue
			problems.append("%s.%s%s" % [where, name, _describe(value)])
			continue
		var why := _problem(value)
		if why != "":
			problems.append("%s.%s%s" % [where, name, why])
			continue
		out[name] = _copy(value)
	return out


static func _names(list: Array) -> Dictionary:
	var out := {}
	for name: String in list:
		out[name] = true
	return out


## "" if the value is plain data a save can hold, else where in it the first
## thing that is not plain sits and what it is.
static func _problem(value: Variant) -> String:
	var t := typeof(value)
	# Everything up to RID, and every packed array, is plain.
	if t < TYPE_RID or t > TYPE_ARRAY:
		return ""
	if t == TYPE_ARRAY:
		var a: Array = value
		if a.is_typed():
			var et := a.get_typed_builtin()
			if et == TYPE_OBJECT:
				return ": an array of %s" % a.get_typed_class_name()
			if et < TYPE_RID or et > TYPE_ARRAY:
				return ""
		for k in a.size():
			var e: Variant = a[k]
			var te := typeof(e)
			if te >= TYPE_RID and te <= TYPE_ARRAY:
				var why := _problem(e)
				if why != "":
					return "[%d]%s" % [k, why]
		return ""
	if t == TYPE_DICTIONARY:
		var d: Dictionary = value
		for key: Variant in d:
			var tk := typeof(key)
			if tk >= TYPE_RID and tk <= TYPE_ARRAY:
				var why := _problem(key)
				if why != "":
					return " key %s%s" % [str(key), why]
			var e: Variant = d[key]
			var te := typeof(e)
			if te >= TYPE_RID and te <= TYPE_ARRAY:
				var why := _problem(e)
				if why != "":
					return "[%s]%s" % [str(key), why]
		return ""
	return _describe(value)


static func _describe(value: Variant) -> String:
	if typeof(value) == TYPE_OBJECT:
		if not is_instance_valid(value):
			return ": a freed object"
		var obj: Object = value
		var script: Script = obj.get_script()
		var kind := script.get_global_name() if script != null else StringName()
		return ": an object (%s)" % (String(kind) if kind != &"" else obj.get_class())
	return ": a %s" % type_string(typeof(value))


## A copy that shares nothing with the original. Packed arrays are shared
## by reference once inside a Variant, so they are copied too.
static func _copy(value: Variant) -> Variant:
	var t := typeof(value)
	if t == TYPE_ARRAY:
		return (value as Array).duplicate(true)
	if t == TYPE_DICTIONARY:
		return (value as Dictionary).duplicate(true)
	if t >= TYPE_PACKED_BYTE_ARRAY:
		return value.duplicate()
	return value


# --- Restore -----------------------------------------------------------------

## Writes saved fields back over a freshly built object. Fields this build no
## longer has are ignored; fields holding objects are left as the
## constructor made them. Typed arrays and dictionaries are filled in place,
## so they keep their element types.
static func _apply(obj: Object, fields: Dictionary) -> void:
	var have := {}
	for p: Dictionary in obj.get_property_list():
		if int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE != 0:
			have[p["name"]] = true
	for name: Variant in fields:
		if not have.has(name):
			continue
		var current: Variant = obj.get(name)
		if typeof(current) == TYPE_OBJECT:
			continue
		var value: Variant = fields[name]
		if current is Array and value is Array:
			(current as Array).assign((value as Array).duplicate(true))
		elif current is Dictionary and value is Dictionary and (current as Dictionary).is_typed():
			(current as Dictionary).assign((value as Dictionary).duplicate(true))
		else:
			obj.set(name, _copy(value))


static func _usable(data: Dictionary) -> bool:
	var version: Variant = data.get("version")
	return typeof(version) == TYPE_INT and version == VERSION and data.get("meta") is Dictionary \
		and data.get("map") is Dictionary and data.get("world") is Dictionary \
		and data.get("ais") is Array and data.get("intel") is Array \
		and (data.get("mission") == null or data.get("mission") is Dictionary)


# --- Files -------------------------------------------------------------------

static func _meta_path(path: String) -> String:
	return path + ".meta"


static func _write_meta(path: String, meta: Dictionary, bytes: int) -> bool:
	var cfg := ConfigFile.new()
	cfg.set_value("save", "version", VERSION)
	cfg.set_value("save", "bytes", bytes)
	cfg.set_value("save", "meta", meta)
	return cfg.save(path) == OK


## The summary file, or null. Anything not starting the way _write_meta
## starts it is not parsed at all (so a damaged file is skipped quietly).
static func _read_meta(path: String) -> ConfigFile:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	var text := ""
	if f.get_buffer(_META_HEAD.length()).get_string_from_ascii() == _META_HEAD:
		f.seek(0)
		text = f.get_as_text()
	f.close()
	var cfg := ConfigFile.new()
	if text == "" or cfg.parse(text) != OK:
		return null
	return cfg


static func _size_of(path: String) -> int:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return -1
	var n := f.get_length()
	f.close()
	return n


## Renames over an existing file; where the platform refuses, removes it first.
static func _replace(from: String, to: String) -> bool:
	if DirAccess.rename_absolute(from, to) == OK:
		return true
	if FileAccess.file_exists(to):
		DirAccess.remove_absolute(to)
	return DirAccess.rename_absolute(from, to) == OK
