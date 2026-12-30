extends SceneTree
const Editor = preload("res://tools/forge/editor.gd")
const Doc = Editor.Doc
const Scene = preload("res://tools/forge/editor.tscn")
var editor: Editor
var failed := 0
var folder := ""
var events := 0

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if "--forge-test" not in args:
		printerr("FAIL use -- --forge-test for an isolated editor")
		quit(2)
		return
	var i := args.find("--photos")
	if i >= 0 and i + 1 < args.size():
		folder = args[i + 1]
		DirAccess.make_dir_recursive_absolute(folder)
	_run.call_deferred()

func _check(ok: bool, why: String) -> void:
	if not ok:
		failed += 1
		if failed < 10:
			printerr("FAIL forge editor ", why)

func _key(code: int, control := false) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	event.ctrl_pressed = control
	editor._input(event)
	events += 1

func _pointer(cell: Vector2i, down: bool, secondary := false) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_RIGHT if secondary else MOUSE_BUTTON_LEFT
	event.position = (Vector2(cell) + Vector2(.5,.5)) * Editor.Grid.PITCH
	event.pressed = down
	editor.grid._gui_input(event)
	events += 1

func _drag(cell: Vector2i) -> void:
	var event := InputEventMouseMotion.new()
	event.position = (Vector2(cell) + Vector2(.5,.5)) * Editor.Grid.PITCH
	editor.grid._gui_input(event)
	events += 1

func _photo(label: String) -> void:
	if folder.is_empty():
		return
	for i in 3:
		await process_frame
		RenderingServer.force_draw(false)
	var picture := root.get_texture().get_image()
	_check(picture.save_png(folder.path_join(label + ".png")) == OK, "photo " + label)

func _click(label: String) -> void:
	for button: Button in editor.overlay.find_children("*", "Button", true, false):
		if button.text == label:
			button.pressed.emit()
			events += 1
			return
	_check(false, "button missing " + label)

func _storage() -> void:
	var title := "Маяк-" + str(Time.get_ticks_usec())
	var filename := Doc.path(title)
	if FileAccess.file_exists(filename):
		_check(false, "test name already in use")
		return
	editor.name_box.text = "/"
	editor.name_box.text_changed.emit("/")
	_key(KEY_S, true)
	_check(editor.doc.dirty() and not editor.overlay.visible, "invalid name")
	editor.name_box.text = title
	editor.name_box.text_changed.emit(title)
	_key(KEY_S, true)
	_check(not editor.doc.dirty() and title in Doc.documents(), "save")
	_key(KEY_4)
	_pointer(Vector2i(12,2), true)
	_pointer(Vector2i(12,2), false)
	var saved := editor.doc.rows.duplicate()
	_key(KEY_S, true)
	_check(editor.overlay.visible, "overwrite confirmation")
	_click("Отмена")
	_check(editor.doc.dirty() and not editor.overlay.visible, "cancel")
	_key(KEY_S, true)
	_click("Продолжить")
	_check(not editor.doc.dirty() and not editor.overlay.visible, "replace")
	_key(KEY_O, true)
	_click("Новый пустой план")
	_check(editor.play_button.disabled, "empty document")
	_key(KEY_O, true)
	_click(title)
	_check(editor.routes.playable() and editor.doc.rows == saved and not editor.doc.dirty(), "load")
	_check(DirAccess.remove_absolute(filename) == OK, "cleanup")

func _shoot() -> void:
	# Leave the start and reach a target through the actual walkable lane.
	var player := editor.play.runner
	for cell in [Vector2i(1,4), Vector2i(4,4), Vector2i(4,2)]:
		var goal := Doc.center(cell)
		for frame in 125:
			var delta := Vector2(goal.x-player.position.x,goal.z-player.position.z)
			if delta.length() < .13:
				break
			var cmd := Editor.Walk.Command.new()
			cmd.look.x = wrapf(delta.angle() - player.yaw,-PI,PI)
			cmd.move.x = clampf(delta.length() * 2,.22,1.0)
			editor.play.tick(cmd)
		_check(Doc.coordinate(player.position) == cell, "reached " + str(cell))
	var marker := Vector2i(6,2)
	for frame in 15:
		var cmd := Editor.Walk.Command.new()
		var delta := Doc.center(marker) + Vector3.UP * 1.55 - player.shot_origin()
		cmd.look.x = wrapf(Vector2(delta.x,delta.z).angle()-player.yaw,-PI,PI)
		cmd.look.y = asin(delta.normalized().y)-player.pitch
		cmd.shoot = frame == 14
		editor.play.tick(cmd)
	editor.hud.queue_redraw()
	_check(editor.play.target_hits.get(marker) == 1, "live target")

func _rebuild() -> void:
	# Round-trip both layouts with mouse strokes and the public seven tools.
	# Nothing in either layout depends on geometry added outside the editor.
	for title in Doc.SAMPLES:
		editor._read("", false)
		var pattern: Array = Doc.SAMPLES[title]
		for y in Doc.HEIGHT:
			var x := 0
			while x < Doc.WIDTH:
				var symbol: String = pattern[y][x]
				var start := x
				while x < Doc.WIDTH and pattern[y][x] == symbol:
					x += 1
				if symbol == Doc.FLOOR:
					continue
				_key(KEY_1 + Editor.SELECTION.find(symbol))
				_pointer(Vector2i(start, y), true)
				if start + 1 < x:
					_drag(Vector2i(x - 1, y))
				_pointer(Vector2i(x - 1, y), false)
		_check(editor.doc.rows == PackedStringArray(pattern), "repaint " + title)
		_check(editor.routes.playable() and editor.routes.warning.is_empty(), "repaint routes " + title)

func _run() -> void:
	editor = Scene.instantiate()
	root.add_child(editor)
	await physics_frame
	_check(editor.routes.playable() and not editor.active and not editor._interactive, "initial state")
	await _photo("plan")
	_key(KEY_TAB)
	_check(editor.large and editor.large_bar.visible and not editor.chrome.visible, "3d")
	await _photo("yard")
	_key(KEY_R)
	_key(KEY_ESCAPE)
	_check(not editor.large and editor.rotation_index == 1, "orbit")
	editor.name_box.grab_focus()
	_key(KEY_F5)
	_check(editor.active and not editor.name_box.has_focus(), "start from text field")
	_shoot()
	await _photo("target")
	_key(KEY_ESCAPE)
	var initial := editor.doc.rows.duplicate()
	_key(KEY_2)
	_pointer(Vector2i(1,1),true)
	_drag(Vector2i(4,2))
	_pointer(Vector2i(4,2),false)
	_check(editor.doc.dirty() and editor.doc.tile(Vector2i(4,2)) == Doc.CRATE, "paint")
	_key(KEY_Z, true)
	_check(editor.doc.rows == initial, "single undo")
	_key(KEY_Y, true)
	_check(editor.doc.tile(Vector2i(4,2)) == Doc.CRATE, "redo")
	_pointer(Vector2i(4,2),true,true)
	_pointer(Vector2i(4,2),false,true)
	_check(editor.doc.tile(Vector2i(4,2)) == Doc.FLOOR, "erase")
	editor._open("",false)
	_check(editor.overlay.visible and not editor.doc.rows.is_empty(), "unsaved protection")
	editor._dismiss()
	editor._read("",false)
	_check(not editor.routes.playable() and editor.play_button.disabled, "empty")
	_key(KEY_5)
	_pointer(Vector2i(4,8),true)
	_pointer(Vector2i(4,8),false)
	_key(KEY_6)
	_pointer(Vector2i(18,8),true)
	_pointer(Vector2i(18,8),false)
	_check(editor.routes.playable(), "starts")
	_key(KEY_1)
	_pointer(Vector2i(11,0),true)
	_drag(Vector2i(11,16))
	_pointer(Vector2i(11,16),false)
	_key(KEY_F5)
	_check(not editor.active and editor.routes.blocked.size() == 1, "disconnected")
	await _photo("blocked")
	_key(KEY_Z, true)
	_check(editor.routes.playable(), "opening")
	editor._library()
	await _photo("library")
	editor._dismiss()
	_storage()
	editor._read(Doc.SAMPLES.keys()[1],true)
	editor._cycle(-1)
	_check(editor.routes.source in editor.routes.yellow, "select")
	var copy := editor.doc.rows.duplicate()
	await _photo("second")
	await physics_frame
	_key(KEY_F5)
	_check(editor.active and editor.play.team == 1, "test")
	for i in 16:
		var cmd := Editor.Walk.Command.new()
		cmd.move.x = 1
		cmd.shoot = i == 15
		editor.play.tick(cmd)
	_check(editor.play.runner.ammo() == 29, "gun")
	editor.hud.queue_redraw()
	await _photo("play")
	_key(KEY_TAB)
	_check(editor.play.team == 0, "spawn cycle")
	_key(KEY_ESCAPE)
	_check(not editor.active and editor.doc.rows == copy and editor.yard.view.current, "editor return")
	_rebuild()
	_check(events > 250, "coverage")
	print("FAIL " if failed else "PASS ", "forge editor events=",events," errors=",failed)
	quit(1 if failed else 0)
