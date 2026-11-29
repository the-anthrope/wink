class_name Profile
extends RefCounted
## What the player has done, kept between sessions: which levels are open,
## the best time and score on each, and the settings. One small file,
## user://profile.cfg. Everything is static; the file is read once.

const PATH := "user://profile.cfg"

static var _cfg: ConfigFile = null


static func _file() -> ConfigFile:
	if _cfg == null:
		_cfg = ConfigFile.new()
		_cfg.load(PATH)  # A missing file is a fresh profile.
	return _cfg


static func save() -> void:
	_file().save(PATH)


## Index into Campaign.LEVELS of the furthest level the player may start.
## Level 0 is always open; winning a level opens the next; skipping the
## tutorial opens the first story mission.
static func unlocked_index() -> int:
	var top := 0
	for i in Campaign.LEVELS.size():
		if won(String(Campaign.LEVELS[i]["id"])):
			top = maxi(top, i + 1)
	if tutorial_skipped():
		top = maxi(top, Campaign.first_mission())
	return mini(top, Campaign.LEVELS.size() - 1)


static func is_unlocked(index: int) -> bool:
	return index >= 0 and index <= unlocked_index()


static func won(level_id: String) -> bool:
	return _file().has_section_key("best", level_id + "/time")


## The best result on a level: {time (seconds), score, stars, difficulty},
## or an empty dictionary if it has never been won. Best time and best
## score are kept separately: the fastest run need not score highest.
static func best(level_id: String) -> Dictionary:
	if not won(level_id):
		return {}
	var f := _file()
	return {
		"time": int(f.get_value("best", level_id + "/time", 0)),
		"score": int(f.get_value("best", level_id + "/score", 0)),
		"stars": int(f.get_value("best", level_id + "/stars", 0)),
		"difficulty": int(f.get_value("best", level_id + "/difficulty", 1)),
	}


## Records a win. Returns which records it broke: {new_time, new_score,
## first} (first: the level had never been won before).
static func record(level_id: String, seconds: int, score: int, stars: int, difficulty: int) -> Dictionary:
	var f := _file()
	var had := best(level_id)
	var out := {"first": had.is_empty(), "new_time": false, "new_score": false}
	if had.is_empty() or seconds < int(had["time"]):
		f.set_value("best", level_id + "/time", seconds)
		out["new_time"] = not had.is_empty()
	if had.is_empty() or score > int(had["score"]):
		f.set_value("best", level_id + "/score", score)
		out["new_score"] = not had.is_empty()
	if had.is_empty() or stars > int(had["stars"]):
		f.set_value("best", level_id + "/stars", stars)
	if had.is_empty() or difficulty > int(had["difficulty"]):
		f.set_value("best", level_id + "/difficulty", difficulty)
	save()
	return out


static func tutorial_skipped() -> bool:
	return bool(_file().get_value("progress", "tutorial_skipped", false))


static func skip_tutorial() -> void:
	_file().set_value("progress", "tutorial_skipped", true)
	save()


static func get_setting(key: String, default: Variant) -> Variant:
	return _file().get_value("settings", key, default)


static func set_setting(key: String, value: Variant) -> void:
	_file().set_value("settings", key, value)
	save()


## Forgets all progress and records; settings stay.
static func reset_progress() -> void:
	var f := _file()
	if f.has_section("best"):
		f.erase_section("best")
	if f.has_section("progress"):
		f.erase_section("progress")
	save()
