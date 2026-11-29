extends Control
## The root of the game. Shows the menu (ui/menu/) over a live battle
## between two computer opponents, then swaps in the player's match, and
## back again when the match is left.
##
## A match starts from a config (see _start): campaign, skirmish or
## resume. The battle ends with leave(action): "menu" returns to the main
## screen, "restart" plays the same level again from scratch, "next" opens
## the briefing of the next campaign level.
##
## Developer switches, after `--` on the command line:
##   --play                 skip the menu: a skirmish on Normal
##   --level=ID[,DIFF]      skip the menu: that campaign level (difficulty
##                          0-2, Normal if left out), e.g. --level=m2,2
##   --drive --fight --mouse --qol --probe   with --play, run that tool
##   --bench                with --play, time a fixed run of scenes and quit (boot/bench.gd)
##   --demo                 the menu's battle alone, closer, no menu
##   --menu=SCREEN          open on main, campaign, briefing:<id>,
##                          skirmish, settings, credits or confirm (reset question)
##   --fake-progress        pretend the first levels are won (nothing saved)
##   --fake-save            pretend there is a battle to continue
##   --fresh                pretend a new profile: nothing won, no save
##   --phone-ui             the phone's larger interface on a computer
##   --shot=file.png,secs   save a picture after that long, then quit

const PHONE_UI_SCALE := 1.2

var sfx: Sfx
var battle: Battle
var menu: GameMenu
var _cfg: Dictionary = {}    ## The running match's config, without sfx.
var _fake: bool = false
var _fake_save: bool = false
var _fresh: bool = false
var _menu_path: Array = [["main", ""]]
var _confirm: bool = false
var _shot_path: String = ""
var _shot_at: float = 0.0
var _elapsed: float = 0.0
var _saved_ms: int = -100000


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# A real mouse is handled as a mouse, with its own controls.
	Input.emulate_touch_from_mouse = false
	# Closing the window saves the match first (see _notification).
	get_tree().auto_accept_quit = false
	var args := OS.get_cmdline_user_args()
	# A debug build on a phone takes developer switches from a file, once
	# (Android drops a launch intent's extras on the way in).
	if OS.is_debug_build() and FileAccess.file_exists("user://dev_args.txt"):
		args.append_array(FileAccess.get_file_as_string("user://dev_args.txt").strip_edges().split(" ", false))
		DirAccess.remove_absolute("user://dev_args.txt")
	# On a phone the whole interface is drawn larger, so every button is a
	# comfortable target for a thumb. --phone-ui tries it on a desktop.
	if OS.has_feature("mobile") or args.has("--phone-ui"):
		get_window().content_scale_factor = PHONE_UI_SCALE
	sfx = Sfx.new()
	add_child(sfx)
	GameMenu.apply_settings(sfx)
	Icons.bake(self, 0)
	for a in args:
		if a.begins_with("--shot="):
			var parts := a.trim_prefix("--shot=").split(",")
			_shot_path = parts[0]
			_shot_at = float(parts[1]) if parts.size() > 1 else 3.0
		elif a.begins_with("--menu="):
			_menu_path = _path_for(a.trim_prefix("--menu="))
	# Full screen or a window, as the player last chose (boot/window_mode.gd).
	# A picture keeps the window it was asked for.
	if _shot_path == "":
		WindowMode.apply()
	_fake = args.has("--fake-progress")
	_fake_save = args.has("--fake-save")
	_fresh = args.has("--fresh")
	var level_cfg := {}
	for a in args:
		if a.begins_with("--level="):
			var parts := a.trim_prefix("--level=").split(",")
			var id := parts[0]
			if Campaign.index_of(id) < 0:
				push_warning("--level: no level called '%s'" % id)
				id = String(Campaign.LEVELS[0]["id"])
			var diff := clampi(int(parts[1]), 0, Tables.AI_LEVELS.size() - 1) if parts.size() > 1 else 1
			level_cfg = {"mode": "campaign", "level_id": id, "level": diff, "party": 0, "spectate": false}
	if not level_cfg.is_empty():
		_start(level_cfg)
	elif args.has("--play"):
		_start({"mode": "skirmish", "level": 1, "party": 0, "spectate": false})
		if args.has("--bench"):
			var bench: Node = load("res://boot/bench.gd").new()
			bench.set("main", self)
			add_child(bench)
		var tools := {"--drive": "driver", "--fight": "fight", "--mouse": "mouse_check", "--qol": "qol_check", "--probe": "perf_probe"}
		for flag: String in tools:
			if args.has(flag):
				var d: Node = load("res://tools/%s.gd" % tools[flag]).new()
				d.set("main", self)
				add_child(d)
				break
	else:
		_show_menu(_menu_path)
		if args.has("--demo"):
			menu.visible = false
			battle.rig.want_dist = 13.0


## --menu=... as a path of screens, so BACK works from the one shown.
func _path_for(want: String) -> Array:
	if want.begins_with("briefing"):
		var id := want.trim_prefix("briefing").trim_prefix(":")
		if Campaign.index_of(id) < 0:
			id = String(Campaign.LEVELS[Campaign.first_mission()]["id"])
		return [["main", ""], ["campaign", ""], ["briefing", id]]
	match want:
		"campaign", "skirmish", "settings":
			return [["main", ""], [want, ""]]
		"confirm":
			_confirm = true
			return [["main", ""], ["settings", ""]]
		"credits":
			return [["main", ""], ["settings", ""], ["credits", ""]]
	return [["main", ""]]


## F11 or Alt+Enter: full screen or a window, on a computer. Taken before the
## interface sees it, so Enter does not also press a button.
func _input(event: InputEvent) -> void:
	if event is InputEventKey:
		var k := event as InputEventKey
		if k.pressed and not k.echo and (k.keycode == KEY_F11 or (k.alt_pressed and (k.keycode == KEY_ENTER or k.keycode == KEY_KP_ENTER))):
			if WindowMode.available():
				get_viewport().set_input_as_handled()
				WindowMode.toggle()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_GO_BACK_REQUEST:
			# The Android back button: one step back. In a match the battle
			# decides; on the main screen it leaves the game.
			if menu != null and menu.visible:
				menu.back()
			elif battle != null and not battle.spectate:
				battle.go_back()
			else:
				get_tree().quit()
		NOTIFICATION_WM_CLOSE_REQUEST:
			_save_match(true)
			get_tree().quit()
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT:
			_save_match(false)


## Saves the player's match, if one is being played: when the window
## closes, the app goes to the background or loses focus.
func _save_match(force: bool) -> void:
	if battle == null or not is_instance_valid(battle) or battle.spectate or battle.over:
		return
	if not battle.has_method("save_now"):
		return
	var now := Time.get_ticks_msec()
	if not force and now - _saved_ms < 3000:
		return
	_saved_ms = now
	battle.call("save_now")


func _clear_battle() -> void:
	if battle != null:
		battle.queue_free()
		battle = null


## The menu, with the computer-against-computer battle running behind it.
func _show_menu(path: Array = [["main", ""]]) -> void:
	_clear_battle()
	_cfg = {}
	battle = Battle.new()
	add_child(battle)
	battle.start({"spectate": true, "sfx": sfx})
	GameMenu.play_music(sfx)
	if menu != null:
		menu.queue_free()
	menu = GameMenu.new()
	menu.sfx = sfx
	menu.fake = _fake
	menu.fake_save = _fake_save
	if _fresh:
		menu.pretend_fresh()
	add_child(menu)
	menu.start_requested.connect(_start)
	menu.quit_requested.connect(func() -> void: get_tree().quit())
	if _confirm:
		_confirm = false
		menu.set_meta("confirm", true)
	menu.open_path(path)


## Starts the player's match. cfg is one of
##   {"mode": "campaign", "level_id": id, "level": difficulty, "party": p, "spectate": false}
##   {"mode": "skirmish", "level": difficulty, "party": p, "spectate": false}
##   {"mode": "resume", "save": SaveGame.read(), "spectate": false}
func _start(cfg: Dictionary) -> void:
	if menu != null:
		menu.queue_free()
		menu = null
	_clear_battle()
	_cfg = cfg.duplicate()
	_cfg.erase("sfx")
	var run := cfg.duplicate()
	run["sfx"] = sfx
	battle = Battle.new()
	add_child(battle)
	battle.start(run)
	battle.leave.connect(_on_leave)
	GameMenu.play_music(sfx)


func _on_leave(action: String) -> void:
	match action:
		"restart":
			_start.call_deferred(_fresh_cfg())
		"next":
			var nid := ""
			if battle != null and battle.has_method("next_level_id"):
				nid = String(battle.call("next_level_id"))
			_show_menu.call_deferred(_next_path(nid))
		_:
			_show_menu.call_deferred([["main", ""]])


## The running match as a new start: a resumed match becomes the campaign
## level or skirmish it was saved from.
func _fresh_cfg() -> Dictionary:
	if String(_cfg.get("mode", "")) != "resume":
		return _cfg.duplicate()
	var meta := _save_meta()
	var mode := "campaign" if String(meta.get("mode", "")) == "campaign" else "skirmish"
	var out := {"mode": mode, "level": int(meta.get("level", 1)), "party": int(meta.get("party", 0)), "spectate": false}
	if mode == "campaign":
		out["level_id"] = String(meta.get("level_id", ""))
	return out


func _save_meta() -> Dictionary:
	var save: Variant = _cfg.get("save", {})
	if save is Dictionary:
		var meta: Variant = (save as Dictionary).get("meta", {})
		if meta is Dictionary:
			return meta
	return {}


## The campaign level being played, or "" for a skirmish.
func _level_id() -> String:
	match String(_cfg.get("mode", "")):
		"campaign":
			return String(_cfg.get("level_id", ""))
		"resume":
			var meta := _save_meta()
			if String(meta.get("mode", "")) == "campaign":
				return String(meta.get("level_id", ""))
	return ""


## After a win: the next level's briefing, or the campaign at its end.
## `next_id` is the battle's own answer when it gives one.
func _next_path(next_id: String = "") -> Array:
	if next_id != "" and Campaign.index_of(next_id) >= 0:
		return [["main", ""], ["campaign", ""], ["briefing", next_id]]
	var id := _level_id()
	if id == "":
		return [["main", ""]]
	var n := Campaign.next_index(Campaign.index_of(id))
	if n < 0:
		return [["main", ""], ["campaign", ""]]
	return [["main", ""], ["campaign", ""], ["briefing", String(Campaign.LEVELS[n]["id"])]]


func _process(dt: float) -> void:
	if _shot_path == "":
		return
	_elapsed += dt
	if _elapsed >= _shot_at:
		get_viewport().get_texture().get_image().save_png(_shot_path)
		get_tree().quit()
