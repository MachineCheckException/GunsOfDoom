extends SceneTree
## The new slot may move, but never silently displaces a saved thumb target.
const Layout = preload("res://logic/touch_layout.gd")
const Editor = preload("res://logic/hud_editor.gd")
var failures := 0

func _check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL gear layout ", why)

func _initialize() -> void:
	var editor := Editor.new()
	root.add_child(editor)
	for size: Vector2 in [Vector2(480,270),Vector2(585,270),Vector2(600,270),Vector2(480,360)]:
		for inset in [Rect2(Vector2.ZERO,size), Rect2(Vector2(24,5),size-Vector2(42,12))]:
			var layout := Layout.new()
			layout.resize(size,inset)
			var at := layout.points.gear as Vector2
			_check(layout.enabled("gear") and layout.hit("gear", at), "missing button")
			_check(layout.fits("gear",at), "clash on %s" % size)
			var normalized := (at - layout.safe.position)/layout.safe.size
			layout.read({"positions":{"jump":normalized}})
			layout.resize(size,inset)
			_check(layout.points.jump.distance_to(at) <= 1, "displaced previous layout")
			_check(layout.fits("gear",layout.points.gear), "new button overlaps saved one")
			layout.toggle("gear")
			var copy := Layout.new()
			copy.read(layout.snapshot())
			copy.resize(size,inset)
			_check(not copy.enabled("gear") and not copy.hit("gear",copy.points.gear), "re-enabled on load")
			_check(copy.toggle("gear") and copy.fits("gear",copy.points.gear), "restore slot")
			editor._layout = copy
			editor._list = true
			_check(copy.safe.encloses(editor._card()), "list extends outside screen")
			for key: String in Layout.BUTTONS:
				var button := editor.button(key)
				_check(editor._card().encloses(button) and button.size.y >= 28, "bad list rect " + key)
				_check(editor._action_at(button.get_center()) == key, "inaccessible " + key)
	editor._layout = null
	editor.free()
	print("FAIL " if failures else "PASS ", "gear layout, errors=", failures)
	quit(1 if failures else 0)
