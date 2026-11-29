extends SceneTree
## Draws every radio portrait side by side and saves the picture.
##   godot --path game --resolution 1200x320 --script res://tools/portrait_sheet.gd -- out.png

var _t := 0.0
var _out := ""


func _init() -> void:
	_out = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "user://portraits.png"


func _process(dt: float) -> bool:
	if _t == 0.0:
		var bg := ColorRect.new()
		bg.color = Color(0.08, 0.09, 0.1)
		bg.size = Vector2(1200, 320)
		root.add_child(bg)
		var keys := ["ortiz", "okafor", "wren", "voss", "kade"]
		for k in keys.size():
			var pt := Portrait.new()
			pt.position = Vector2(20 + k * 236, 40)
			pt.custom_minimum_size = Vector2(220, 220)
			pt.size = Vector2(220, 220)
			pt.speaker = keys[k]
			root.add_child(pt)
	_t += dt
	if _t > 1.5:
		root.get_viewport().get_texture().get_image().save_png(_out)
		return true
	return false
