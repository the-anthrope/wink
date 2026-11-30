extends Control
## The first screen: the title over the live battle and the way in as one
## column on the left (the battle in progress or the next operation folded
## into it), the right left open on the battlefield; settings and the
## version small in the top corner. Up and down (or W and S) move the
## highlight, Enter takes it.

var menu: GameMenu
var arg: String = ""

var _items: Array[MenuKit.MenuItem] = []
var _actions: Array[Callable] = []
var _hot: int = 0


func build() -> void:
	var c := menu.compact()
	var p := menu.pad()
	var keys := not MenuKit.touch_ui(menu)
	var m := MarginContainer.new()
	m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.add_theme_constant_override("margin_left", int((56 if c else 76) + p.x))
	m.add_theme_constant_override("margin_top", int((14 if c else 24) + p.y))
	m.add_theme_constant_override("margin_bottom", int((14 if c else 30) + p.w + (30 if keys else 0)))
	add_child(m)
	var v := VBoxContainer.new()
	# The title and the first line stand in the same place whether or not
	# there is a battle to continue; a shorter list leaves room below.
	v.alignment = BoxContainer.ALIGNMENT_BEGIN
	v.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	v.add_theme_constant_override("separation", 0)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.add_child(v)

	# The title, and one line under it.
	var head := VBoxContainer.new()
	head.add_theme_constant_override("separation", -12 if c else -14)
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(head)
	v.add_child(MenuKit.gap(20 if c else 48))
	var title := MenuKit.heading("War Within Us", 62 if c else 72)
	title.add_theme_font_override("font", UiKit.wordmark())
	UiKit.lift(title, 0.45)
	head.add_child(title)
	var tag := HBoxContainer.new()
	tag.add_theme_constant_override("separation", 14)
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(tag)
	var stroke := ColorRect.new()
	stroke.color = MenuKit.TICK
	stroke.custom_minimum_size = Vector2(44, 3)
	stroke.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	stroke.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tag.add_child(stroke)
	var line := UiKit.label("Inspired by The Art of War  ~  Sun Tzu", 18, Color(0.86, 0.87, 0.84))
	UiKit.lift(line, 0.8)
	tag.add_child(line)
	v.add_child(MenuKit.gap(40 if c else 30))

	# The way in.
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 0 if c else 2)
	list.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(list)
	var meta := menu.save_meta()
	if not meta.is_empty():
		_add(list, "CONTINUE", menu.continue_line(meta), menu.start_continue)
		# The briefing of the battle in progress, one step down from it.
		var saved_id := ""
		for info: Dictionary in Campaign.LEVELS:
			if menu.saved_here(String(info["id"])):
				saved_id = String(info["id"])
		if saved_id != "":
			# It belongs to CONTINUE: close under it, no chevron of its own, and
			# a rule after it before the next way in.
			var brief := MenuKit.TextAction.new("REVIEW BRIEFING", 300)
			brief.custom_minimum_size.y = 56
			brief.small = true
			brief.bare = true
			var pad := MarginContainer.new()
			pad.add_theme_constant_override("margin_top", 2)
			pad.add_theme_constant_override("margin_bottom", 2)
			pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
			pad.add_child(brief)
			list.add_child(pad)
			brief.pressed.connect(func() -> void: menu.open("campaign", ["briefing", saved_id]))
			var after := ColorRect.new()
			after.color = Color(0.94, 0.925, 0.89, 0.24)
			after.custom_minimum_size = Vector2(320, 1)
			after.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
			after.mouse_filter = Control.MOUSE_FILTER_IGNORE
			list.add_child(after)
			list.add_child(MenuKit.gap(10))
	_add(list, "CAMPAIGN", _campaign_line(), func() -> void: menu.open("campaign"))
	_add(list, "SKIRMISH", "%s  ·  1 v 1" % GameMenu.MAP_NAME, func() -> void: menu.open("skirmish"))
	if not MenuKit.touch_ui(menu):
		# Apart from the ways to play, under a short rule.
		list.add_child(MenuKit.gap(16))
		var before_quit := ColorRect.new()
		before_quit.color = Color(0.94, 0.925, 0.89, 0.2)
		before_quit.custom_minimum_size = Vector2(140, 1)
		before_quit.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		before_quit.mouse_filter = Control.MOUSE_FILTER_IGNORE
		list.add_child(before_quit)
		list.add_child(MenuKit.gap(4))
		_add(list, "QUIT", "", func() -> void: menu.quit_requested.emit(), true)
	_set_hot(0)

	_build_corner_marks(c, p)
	menu.footer(self, [["↑ ↓", "Select"], ["ENTER", "Open"], ["ESC", "Quit"]])


func _add(list: VBoxContainer, cap: String, sub: String, act: Callable, small: bool = false) -> void:
	var it := MenuKit.MenuItem.new(cap, sub, small)
	if menu.compact():
		it.custom_minimum_size.x = 500
		if not small:
			it.custom_minimum_size.y = 66 if sub != "" else 56
	var i := _items.size()
	it.hovered.connect(func() -> void: _set_hot(i))
	it.pressed.connect(func() -> void:
		_set_hot(i)
		act.call())
	list.add_child(it)
	_items.append(it)
	_actions.append(act)


func _set_hot(i: int) -> void:
	_hot = clampi(i, 0, _items.size() - 1)
	for k in _items.size():
		_items[k].hot = k == _hot


## Where the campaign stands, in one line: the next operation, or (when
## that one is the battle in progress, or all are won) the record.
func _campaign_line() -> String:
	var won := menu.won_count()
	var total := Campaign.LEVELS.size()
	var n := menu.next_level()
	if n < 0:
		return "Complete  ·  %d / %d stars" % [menu.star_count(), total * 3]
	var info: Dictionary = Campaign.LEVELS[n]
	if menu.saved_here(String(info["id"])):
		return "%d / %d won  ·  %d / %d stars" % [won, total, menu.star_count(), total * 3]
	return "%s  ·  %s" % [String(info["chapter"]), String(info["title"])]


## Settings as a cog on its own matte plate in the top right corner (the
## column on the left is kept for ways to play); the version small in the
## bottom right, clear of it.
func _build_corner_marks(c: bool, p: Vector4) -> void:
	var right := (56.0 if c else 76.0) + p.z
	var top := (16.0 if c else 24.0) + p.y
	# A little shade in the corner, so the cog reads over sunlit ground.
	var ink := Color(0.012, 0.016, 0.02)
	var shade := UiKit.gradient(PackedFloat32Array([0.0, 1.0]), PackedColorArray([Color(ink, 0.5), Color(ink, 0.0)]), Vector2(1, 0), Vector2(0.25, 0.9), true)
	shade.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	shade.offset_left = -300.0 - p.z
	shade.offset_bottom = 170.0 + p.y
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)
	var cog := MenuKit.CogButton.new()
	cog.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	cog.offset_left = -right - cog.custom_minimum_size.x
	cog.offset_right = -right
	cog.offset_top = top
	cog.offset_bottom = top + cog.custom_minimum_size.y
	cog.pressed.connect(func() -> void: menu.open("settings"))
	add_child(cog)
	# The same shade under the version, in the opposite corner.
	var low := UiKit.gradient(PackedFloat32Array([0.0, 1.0]), PackedColorArray([Color(ink, 0.5), Color(ink, 0.0)]), Vector2(1, 1), Vector2(0.3, 0.2), true)
	low.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	low.offset_left = -240.0 - p.z
	low.offset_top = -120.0 - p.w
	low.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(low)
	var ver := UiKit.label("v%s" % String(ProjectSettings.get_setting("application/config/version", "")), 14, Color(0.76, 0.765, 0.72))
	UiKit.lift(ver, 0.6)
	ver.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	ver.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	ver.grow_vertical = Control.GROW_DIRECTION_BEGIN
	ver.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ver.offset_right = -right
	ver.offset_bottom = -(14.0 if c else 24.0) - p.w
	add_child(ver)


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not is_visible_in_tree() or menu.top_name() != "main":
		return
	var k := event as InputEventKey
	if not k.pressed:
		return
	match k.keycode:
		KEY_UP, KEY_W:
			_set_hot((_hot - 1 + _items.size()) % _items.size())
			menu.click()
			get_viewport().set_input_as_handled()
		KEY_DOWN, KEY_S:
			_set_hot((_hot + 1) % _items.size())
			menu.click()
			get_viewport().set_input_as_handled()
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			if not k.echo:
				get_viewport().set_input_as_handled()
				_actions[_hot].call()
