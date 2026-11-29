class_name WindowMode
extends RefCounted
## Full screen or a window, on a computer (a phone is always full screen).
## The player's choice is kept in the profile under KEY. An exported desktop
## build starts full screen (display/window/size/mode.desktop_release in
## project.godot, the feature the Windows and Linux presets carry); a run
## from the editor starts in a window. Leaving full screen gives a
## maximized window. F11 and Alt+Enter switch (boot/main.gd), and so does
## the Full screen row in the settings.

const KEY := "fullscreen"


## True where there is a window to change: a computer with a display.
static func available() -> bool:
	return OS.has_feature("pc") and DisplayServer.get_name() != "headless"


## Full screen unless the player chose a window; exported builds only.
static func default_on() -> bool:
	return OS.has_feature("template")


static func is_full() -> bool:
	var m := DisplayServer.window_get_mode()
	return m == DisplayServer.WINDOW_MODE_FULLSCREEN or m == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN


## Puts the window the way the profile says.
static func apply() -> void:
	set_full(bool(Profile.get_setting(KEY, default_on())))


static func set_full(on: bool) -> void:
	if not available() or on == is_full():
		return
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if on else DisplayServer.WINDOW_MODE_MAXIMIZED)


## Switches, and remembers the choice.
static func toggle() -> void:
	if not available():
		return
	var on := not is_full()
	Profile.set_setting(KEY, on)
	set_full(on)
