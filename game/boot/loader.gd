extends CanvasLayer
## The first scene: the splash picture with an INITIALIZING bar that shows
## real progress. Every sound, texture and font under res://assets is loaded on
## worker threads, then the game's root scene; the bar is the share of that
## work done. The resources are kept, so when the game asks for them they
## come from memory at once. Then the root scene is put in place (it builds
## the battle behind the menu) and the splash fades away over it.

const NEXT := "res://boot/boot.tscn"
const FOLDER := "res://assets"
const KINDS: Array[String] = ["png", "jpg", "webp", "wav", "ogg", "mp3", "ttf", "otf", "tres", "res"]
const LOAD_SHARE := 0.9      ## Loading files fills this much of the bar; building the battlefield the rest.

## Everything the splash loaded, held so it stays in the resource cache.
static var keep: Array = []

var _paths: PackedStringArray = []
var _done: Dictionary = {}
var _stage: int = 0          ## 0 loading, 1 about to build, 2 building, 3 fading
var _frames: int = 0
var _shown: float = 0.0
var _target: float = 0.0
var _root: Control
var _fill: ColorRect
var _track: ColorRect
var _pct: Label
var _status: Label
var _shot_dir := ""          ## --loader-shot=DIR saves frames of the bar as it fills (a developer switch).
var _shot_n := 0
var _clock := 0.0


func _ready() -> void:
	layer = 100
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--loader-shot="):
			_shot_dir = arg.trim_prefix("--loader-shot=")
	_build_ui()
	_paths = _find(FOLDER)
	_paths.append(NEXT)
	for path in _paths:
		ResourceLoader.load_threaded_request(path, "", true)


func _build_ui() -> void:
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)
	var bg := ColorRect.new()
	bg.color = Color(0.055, 0.063, 0.055)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(bg)
	# The same picture the engine shows while it starts, so the change is seamless.
	var pic := TextureRect.new()
	pic.texture = load("res://assets/brand/splash.png")
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	pic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(pic)
	# The bar sits under the title's rule: a hairline track and an amber fill.
	_track = ColorRect.new()
	_track.color = Color(1, 1, 1, 0.12)
	_root.add_child(_track)
	_fill = ColorRect.new()
	_fill.color = Color(0.95, 0.70, 0.22)
	_root.add_child(_fill)
	var font: Font = UiKit.caps()
	_pct = Label.new()
	_pct.add_theme_font_override("font", font)
	_pct.add_theme_font_size_override("font_size", 20)
	_pct.add_theme_color_override("font_color", Color(0.93, 0.91, 0.86))
	_pct.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_root.add_child(_pct)
	_status = Label.new()
	_status.add_theme_font_override("font", font)
	_status.add_theme_font_size_override("font_size", 17)
	_status.add_theme_color_override("font_color", Color(0.93, 0.91, 0.86, 0.6))
	_root.add_child(_status)
	_layout()


## The bar sits on the splash picture under its tagline (83% down the
## picture), wherever the picture lands on a screen of any shape.
func _layout() -> void:
	var view := _root.get_viewport_rect().size
	var img := Vector2(1920, 1080)
	var k := maxf(view.x / img.x, view.y / img.y)
	var off := (view - img * k) * 0.5
	var w := clampf(img.x * 0.24 * k, 240.0, 560.0)
	var y := off.y + img.y * 0.83 * k
	var x := (view.x - w) * 0.5
	_track.position = Vector2(x, y)
	_track.size = Vector2(w, 3)
	_fill.position = Vector2(x, y)
	_fill.size = Vector2(w * clampf(_shown, 0.0, 1.0), 3)
	_pct.position = Vector2(x, y + 10)
	_pct.size = Vector2(w, 26)
	_status.position = Vector2(x, y + 12)
	_status.size = Vector2(w, 24)


## Every loadable file in a folder and below. An exported game lists
## imported files under their .import / .remap names; those are mapped back.
func _find(dir_path: String) -> PackedStringArray:
	var out: PackedStringArray = []
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return out
	for sub in dir.get_directories():
		out.append_array(_find(dir_path.path_join(sub)))
	for f in dir.get_files():
		var name := f.trim_suffix(".import").trim_suffix(".remap")
		if KINDS.has(name.get_extension().to_lower()):
			var path := dir_path.path_join(name)
			if not out.has(path):
				out.append(path)
	return out


func _process(dt: float) -> void:
	match _stage:
		0:
			var total := 0.0
			var sounds_left := 0
			var art_left := 0
			for path in _paths:
				if _done.has(path):
					total += 1.0
					continue
				var progress := []
				var st := ResourceLoader.load_threaded_get_status(path, progress)
				if st == ResourceLoader.THREAD_LOAD_LOADED:
					var res := ResourceLoader.load_threaded_get(path)
					if res != null:
						keep.append(res)
					_done[path] = true
					total += 1.0
				elif st == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
					total += float(progress[0]) if not progress.is_empty() else 0.0
					if path.get_extension() in ["wav", "ogg", "mp3"]:
						sounds_left += 1
					else:
						art_left += 1
				else:
					# Failed or unknown: count it, the game will report it itself.
					_done[path] = true
					total += 1.0
			_target = total / float(maxi(1, _paths.size())) * LOAD_SHARE
			_status.text = "INITIALIZING AUDIO" if sounds_left > art_left else ("INITIALIZING TERRAIN AND MODELS" if art_left > 0 else "INITIALIZING")
			if _done.size() >= _paths.size():
				_stage = 1
				_status.text = "INITIALIZING BATTLEFIELD"
		1:
			# Let the last figure and the new line show before the long build.
			_frames += 1
			if _frames >= 2:
				_stage = 2
				_frames = 0
				var scene: PackedScene = load(NEXT)
				var main := scene.instantiate()
				get_tree().root.add_child(main)
				get_tree().current_scene = main
				# Stay on top of it while it settles.
				get_parent().move_child(self, get_parent().get_child_count() - 1)
		2:
			_frames += 1
			_target = 1.0
			if _frames >= 3 and _shown >= 0.995:
				_stage = 3
				_status.text = ""
				var tw := create_tween()
				tw.tween_property(_root, "modulate:a", 0.0, 0.45)
				tw.tween_callback(queue_free)
	# The bar never runs ahead of the work; it only eases toward it.
	_shown = minf(_target, _shown + maxf(dt * 1.2, (_target - _shown) * minf(1.0, dt * 10.0)))
	_pct.text = "%d%%" % int(round(_shown * 100.0))
	_layout()
	if _shot_dir != "":
		_clock += dt
		if _clock > 0.12 * (_shot_n + 1) and _shot_n < 12:
			_shot_n += 1
			get_viewport().get_texture().get_image().save_png("%s/loader_%02d_%d.png" % [_shot_dir, _shot_n, int(round(_shown * 100.0))])
