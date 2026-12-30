extends SceneTree
## Exercise every published card without creating a match or requesting purchases.
const Armory = preload("res://logic/armory_panel.gd")
const Guns = preload("res://logic/ballistics.gd")
const SIZES := [Vector2(420, 240), Vector2(480, 270), Vector2(585, 270), Vector2(600, 270), Vector2(480, 360)]
var mobile := false
var failed := false
var checks := 0
var view := Control.new()
var panel := Armory.new()
var selected: Array[int] = []
var canceled := 0
var photos := ""

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	mobile = "--touch" in args
	if "--photos" in args:
		photos = ProjectSettings.globalize_path(args[args.find("--photos") + 1])
		DirAccess.make_dir_recursive_absolute(photos)
	_run.call_deferred()

func _check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		failed = true
		printerr("FAIL armory pages: ", why)

func _key(code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	panel.handle(event)

func _pointer(point: Vector2, down: bool, canceled_touch := false, finger := 0) -> void:
	var event: InputEvent = InputEventScreenTouch.new() if mobile else InputEventMouseButton.new()
	if mobile:
		event.index = finger
	else:
		event.button_index = MOUSE_BUTTON_LEFT
	event.position = point
	event.pressed = down
	event.canceled = canceled_touch
	panel.handle(event)

func _box(id: int) -> Rect2:
	var raw := panel.weapon_button(id) if id > 0 else panel.control(id)
	return Rect2(panel._origin + raw.position * panel._scale, raw.size * panel._scale)

func _tap(id: int) -> void:
	var box := _box(id)
	_check(box.has_area(), "missing item %d" % id)
	_pointer(box.get_center(), true)
	_pointer(box.get_center(), false)

func _geometry(ids: Array) -> void:
	var boxes: Array[Rect2] = []
	for id: int in ids:
		var box := _box(id)
		_check(Rect2(Vector2.ZERO, view.size).encloses(box), "button outside safe area")
		_check(minf(box.size.x, box.size.y) >= 31.99, "small touch zone")
		_check(panel._target(box.get_center()) == id, "tap mismatch")
		for other in boxes:
			_check(not other.intersects(box), "overlapping actions")
		boxes.append(box)

func _pages() -> void:
	panel.free_roam = true
	panel.allowed_mask = 0
	panel.single_primary = true
	var icons := {}
	for which in range(1, Guns.WEAPON_COUNT + 1):
		_check(Armory.PROFILES.size() >= which and Armory.TYPES.size() >= which, "missing profile")
		var icon: Texture2D = Armory.PROFILES[which - 1]
		_check(icon.get_width() > 0 and not icons.has(icon), "missing or duplicated weapon icon")
		icons[icon] = true
	for left in [false, true]:
		panel.left_handed = left
		for size: Vector2 in SIZES:
			view.size = size
			panel.focus_weapon(1)
			var seen: Array[int] = []
			for page in panel.pages():
				var ids := [Armory.CLOSE, Guns.LIGHT_SHIELD, Guns.HEAVY_SHIELD]
				if panel.pages() > 1:
					ids.append_array([Armory.PREV, Armory.NEXT])
				_check(panel._page == page, "wrong active page")
				for which in range(1, Guns.WEAPON_COUNT + 1):
					if not panel.weapon_button(which).has_area():
						continue
					ids.append(which)
					seen.append(which)
					_tap(which)
					_check(selected == [which] and panel._pending == Armory.NONE, "free selection blocked or replaced")
					selected.clear()
				_geometry(ids)
				if panel.pages() > 1:
					_tap(Armory.NEXT)
			_check(panel._page == 0 and seen == range(1, Guns.WEAPON_COUNT + 1), "page skipped or repeated weapon")
			_check((panel.back.get_center().x < 0) == left, "close button on wrong hand")
	view.size = root.get_visible_rect().size
	panel.allowed_mask = -1
	panel.left_handed = false
	panel.single_primary = false

func _navigation() -> void:
	panel.focus_weapon(1)
	if panel.pages() > 1:
		var last := panel.pages() - 1
		_key(KEY_BRACKETLEFT)
		_check(panel._page == last, "bracket wrap")
		_key(KEY_PAGEDOWN)
		_check(panel._page == 0, "page down wrap")
		_key(KEY_BRACKETRIGHT)
		_check(panel._page == 1, "next page")
		_key(KEY_PAGEUP)
		_check(panel._page == 0, "previous page")
		var p := _box(Armory.NEXT).get_center()
		_pointer(p, true)
		_key(KEY_BRACKETRIGHT)
		_pointer(p, false, true)
		_check(panel._page == 0, "canceled page press")
		if not mobile:
			var wheel := InputEventMouseButton.new()
			wheel.button_index = MOUSE_BUTTON_WHEEL_UP
			wheel.pressed = true
			panel.handle(wheel)
			_check(panel._page == last, "mouse wheel")
		panel.focus_weapon(Armory.PER_PAGE)
		_key(KEY_RIGHT)
		_check(panel._page == 1 and panel._focus == 7, "arrow did not cross page")
		_key(KEY_LEFT)
		_check(panel._page == 0 and panel._focus == 6, "reverse traversal")
	for which in range(1, Guns.WEAPON_COUNT + 1):
		panel.focus_weapon(which)
		_key(KEY_DOWN)
		_key(KEY_UP)
		_check(panel._focus == which and panel.weapon_button(which).has_area(), "navigation lost gun")
		_key(KEY_ENTER)
		_check(selected == [which], "wrong Enter target")
		selected.clear()
	for i in mini(9, Guns.WEAPON_COUNT):
		_key(KEY_1 + i)
		_check(selected == [i + 1], "number shortcut")
		selected.clear()
	panel.current_weapon = Guns.WEAPON_COUNT
	panel.hide()
	panel.show()
	_check(panel.weapon_button(Guns.WEAPON_COUNT).has_area(), "equipped gun hidden on open")
	panel.current_weapon = Guns.PISTOL

func _slots() -> void:
	panel.free_roam = false
	panel.single_primary = true
	panel.credits = 800
	panel.armor = 0
	var owned := (1 << (Guns.PISTOL - 1)) | 1
	panel.owned_mask = owned
	for which in range(1, Guns.WEAPON_COUNT + 1):
		panel.focus_weapon(which)
		_tap(which)
		if which in [1, Guns.PISTOL] or Guns.slot(which) == 2:
			_check(selected == [which], "owned weapon or melee needs confirmation")
		else:
			var old := Guns.PISTOL if Guns.slot(which) == 1 else 1
			_check(panel._replaced == old and panel._pending == which and selected.is_empty(), "wrong replaced slot")
			_geometry([Armory.CONFIRM, Armory.CANCEL])
			_key(KEY_1)
			_check(selected.is_empty() and panel._pending == which, "shortcut bypassed confirmation")
			_tap(Armory.CONFIRM)
			_check(selected == [which] and not panel.cancel_replacement(), "confirmation did not submit once")
		_check(panel.credits == 800 and panel.owned_mask == owned, "UI mutated authoritative gear")
		selected.clear()
	panel.focus_weapon(3)
	_tap(3)
	_key(KEY_ESCAPE)
	_check(panel._pending == Armory.NONE and canceled == 0 and selected.is_empty(), "Escape left shop")
	_tap(3)
	_key(KEY_ENTER)
	_check(selected == [3], "keyboard confirmation")
	selected.clear()
	for left in [false, true]:
		panel.left_handed = left
		_tap(3)
		_check((panel.control(Armory.CONFIRM).get_center().x < 0) == left, "confirmation side")
		_tap(Armory.CANCEL)
		_check(panel._pending == Armory.NONE and selected.is_empty(), "cancel spent credits")
		_tap(3)
		var point := _box(Armory.CONFIRM).get_center()
		_pointer(point, true)
		if mobile:
			_pointer(point, true, false, 1)
			_pointer(point, false, false, 1)
		panel.credits -= 1
		_pointer(point, false)
		_check(selected.is_empty() and panel._pending == Armory.NONE, "stale price accepted")
		_tap(3)
		panel.owned_mask = owned & ~1
		_check(panel._pending == Armory.NONE and selected.is_empty(), "stale inventory")
		panel.owned_mask = owned
		_tap(3)
		panel.allowed_mask = 0
		_check(panel._pending == Armory.NONE and selected.is_empty(), "mode change allowed purchase")
		_tap(3)
		_key(KEY_3)
		_check(panel._pending == Armory.NONE and selected.is_empty(), "forbidden weapon offered")
		_tap(1)
		_tap(Guns.LIGHT_SHIELD)
		_check(selected == [1, Guns.LIGHT_SHIELD], "purchase mask blocked owned gun or shield")
		selected.clear()
		panel.allowed_mask = -1
		_tap(3)
		panel.hide()
		panel.show()
		_check(panel._pending == Armory.NONE and selected.is_empty(), "stale confirmation after reopening")
	panel.single_primary = false
	_tap(3)
	_check(selected == [3], "classic purchase unexpectedly replaced primary")
	selected.clear()

func _capture(label: String) -> void:
	await process_frame
	await process_frame
	RenderingServer.force_draw(false)
	_check(root.get_texture().get_image().save_png(photos.path_join(label + ".png")) == OK, "screenshot")

func _pictures() -> void:
	panel.left_handed = false
	panel.single_primary = true
	panel.credits = 400
	panel.focus_weapon(1)
	for i in panel.pages():
		await _capture("store-%d" % (i + 1))
		_key(KEY_BRACKETRIGHT)
	panel.focus_weapon(3)
	_tap(3)
	await _capture("replace")
	_tap(Armory.CANCEL)
	panel.left_handed = true
	panel.focus_weapon(Guns.WEAPON_COUNT)
	await _capture("left")
	panel.allowed_mask = 0
	await _capture("blocked")
	panel.free_roam = true
	await _capture("practice")

func _run() -> void:
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	if mobile:
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	root.add_child(view)
	view.add_child(panel)
	panel.selected.connect(func(which): selected.append(which))
	panel.canceled.connect(func(): canceled += 1)
	await process_frame
	_pages()
	_navigation()
	_slots()
	if not photos.is_empty():
		await _pictures()
	if not failed:
		print("PASS: ", checks, " paged armory, handedness, slots, masks, replacement and navigation checks, count=", Guns.WEAPON_COUNT, " touch=", mobile)
	quit(1 if failed else 0)
